//! Pure Rust TMDB v3/v4 Cinema Catalog, Titled Backdrop & PNG Logo Cache,
//! Concurrent Streaming Provider Latency Prober, and OpenSubtitles v3/v2 Auto-Subtitle Cascade.

use crate::error::{BackendError, BackendResult};
use crate::storage;
use futures_util::future::join_all;
use reqwest::Client;
use savero_core::config::AppConfig;
use savero_core::embed_providers::provider_origin_url;
use savero_core::media_segments::{MediaSkipSegments, parse_aniskip_json, parse_theintrodb_json};
use savero_core::models::{
    CinemaCardArtwork, CinemaCastMember, CinemaCatalogItem, CinemaEpisodeGroupSummary,
    CinemaEpisodeItem, CinemaMediaType, CinemaMultiSearchResult, CinemaOrgDetail, CinemaOrgRef,
    CinemaPersonDetail, CinemaPersonRef, CinemaPlaybackItem, CinemaSearchPerson, CinemaTitleDetail,
    EmbedProviderId, ProviderHealth, resolve_tmdb_image,
};
use savero_core::recommendation::CinemaMoodPreset;
use savero_core::seasonal::SeasonalThemeKind;
use savero_core::subtitles::{
    CinemaExternalSubtitleTrack, CinemaSubtitleCue, auto_sync_full_timelines,
    build_cross_episode_scan_order, match_transcript_to_cues_with_offset, parse_subtitles,
    score_subtitle_episode_match,
};
use serde::Deserialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use std::time::Instant;
use tokio::sync::{RwLock, Semaphore};

#[derive(Debug, Deserialize)]
struct StremioSubResponse {
    subtitles: Option<Vec<StremioSubEntry>>,
}

#[derive(Debug, Deserialize)]
struct StremioSubEntry {
    id: Option<String>,
    url: Option<String>,
    lang: Option<String>,
    #[serde(rename = "subtitleFileName")]
    subtitle_file_name: Option<String>,
    #[serde(rename = "movieReleaseName")]
    movie_release_name: Option<String>,
}

type SeasonEpisodesCache = Arc<RwLock<HashMap<(i64, i32), Vec<CinemaEpisodeItem>>>>;
type EpisodeGroupSeasons = Vec<(i32, String, Vec<CinemaEpisodeItem>)>;
type EpisodeGroupCache = Arc<RwLock<HashMap<String, EpisodeGroupSeasons>>>;
type CollectionCache = Arc<RwLock<HashMap<i64, Vec<CinemaCatalogItem>>>>;
type ExternalSubsCache = Arc<RwLock<HashMap<String, Vec<CinemaExternalSubtitleTrack>>>>;

/// Result of automatically scanning sibling episodes in the same season against a live
/// Whisper speech transcript (solves paired 22m vs 11m cartoon episode numbering collisions!).
#[derive(Debug, Clone)]
pub struct CrossEpisodeSubtitleMatch {
    pub track: CinemaExternalSubtitleTrack,
    pub cues: Vec<CinemaSubtitleCue>,
    pub source_episode: i32,
    pub score: f64,
    pub matched_words: usize,
    pub estimated_offset_sec: f64,
    pub is_indonesian: bool,
}

#[derive(Clone)]
pub struct TmdbCinemaClient {
    http: Client,
    probe_http: Client,
    api_key: String,
    artwork_cache: Arc<RwLock<HashMap<(CinemaMediaType, i64), CinemaCardArtwork>>>,
    skip_segments_cache: Arc<RwLock<HashMap<String, MediaSkipSegments>>>,
    mal_id_cache: Arc<RwLock<HashMap<i64, i64>>>,
    season_episodes_cache: SeasonEpisodesCache,
    episode_group_cache: EpisodeGroupCache,
    collection_cache: CollectionCache,
    external_subs_cache: ExternalSubsCache,
    person_cache: Arc<RwLock<HashMap<i64, CinemaPersonDetail>>>,
    org_cache: Arc<RwLock<HashMap<(bool, i64), CinemaOrgDetail>>>,
}

impl TmdbCinemaClient {
    #[must_use]
    pub fn new(config: &AppConfig) -> Self {
        Self {
            http: crate::http_pool::shared_http_client(),
            probe_http: crate::http_pool::shared_probe_client(),
            api_key: config
                .tmdb_api_key
                .trim()
                .trim_matches('"')
                .trim_matches('\'')
                .to_owned(),
            artwork_cache: Arc::new(RwLock::new(HashMap::new())),
            skip_segments_cache: Arc::new(RwLock::new(storage::load_skip_segments_cache())),
            mal_id_cache: Arc::new(RwLock::new(HashMap::new())),
            season_episodes_cache: Arc::new(RwLock::new(HashMap::new())),
            episode_group_cache: Arc::new(RwLock::new(HashMap::new())),
            collection_cache: Arc::new(RwLock::new(HashMap::new())),
            external_subs_cache: Arc::new(RwLock::new(HashMap::new())),
            person_cache: Arc::new(RwLock::new(HashMap::new())),
            org_cache: Arc::new(RwLock::new(HashMap::new())),
        }
    }

    async fn get_tmdb(&self, path: &str, extra_params: &[(&str, &str)]) -> BackendResult<Value> {
        if self.api_key.is_empty() {
            return Err(BackendError::Media(
                "TMDB API key belum dikonfigurasi".into(),
            ));
        }
        let is_v4_bearer = self.api_key.starts_with("eyJ") && self.api_key.len() > 64;
        let mut url = if is_v4_bearer {
            format!("https://api.themoviedb.org/3/{path}?language=en-US")
        } else {
            format!(
                "https://api.themoviedb.org/3/{path}?api_key={}&language=en-US",
                urlencoding::encode(&self.api_key)
            )
        };
        for (k, v) in extra_params {
            url.push_str(&format!("&{k}={}", urlencoding::encode(v)));
        }
        let mut req = self.http.get(&url).header("Accept", "application/json");
        if is_v4_bearer {
            req = req.header("Authorization", format!("Bearer {}", self.api_key));
        }
        let resp = req.send().await?;
        if !resp.status().is_success() {
            return Err(BackendError::ApiStatus {
                status: resp.status().as_u16(),
                body: resp.text().await.unwrap_or_default(),
            });
        }
        Ok(resp.json().await?)
    }

    pub async fn fetch_trending(
        &self,
        media_type: CinemaMediaType,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        let path = match media_type {
            CinemaMediaType::Movie => "trending/movie/week",
            CinemaMediaType::Tv => "trending/tv/week",
            CinemaMediaType::Anime => return self.fetch_popular_anime().await,
        };
        let json = self.get_tmdb(path, &[]).await?;
        Ok(parse_tmdb_list(&json, Some(media_type)))
    }

    pub async fn fetch_popular_anime(&self) -> BackendResult<Vec<CinemaCatalogItem>> {
        let json = self
            .get_tmdb(
                "discover/tv",
                &[
                    ("with_genres", "16"),
                    ("with_original_language", "ja"),
                    ("sort_by", "popularity.desc"),
                ],
            )
            .await?;
        Ok(parse_tmdb_list(&json, Some(CinemaMediaType::Anime)))
    }

    pub async fn discover_by_provider(
        &self,
        provider_id: i32,
        media_type: CinemaMediaType,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        let kind = if media_type == CinemaMediaType::Movie {
            "movie"
        } else {
            "tv"
        };
        let pid = provider_id.to_string();
        let json = self
            .get_tmdb(
                &format!("discover/{kind}"),
                &[
                    ("with_watch_providers", &pid),
                    ("watch_region", "ID"),
                    ("sort_by", "popularity.desc"),
                ],
            )
            .await?;
        Ok(parse_tmdb_list(&json, Some(media_type)))
    }

    /// Fetches personalized TMDB recommendations for a recently watched title
    /// ("Karena kalian baru nonton [Judul]").
    pub async fn fetch_recommendations_for(
        &self,
        media_type: CinemaMediaType,
        tmdb_id: i64,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        if tmdb_id <= 0 {
            return Ok(Vec::new());
        }
        let kind = if media_type == CinemaMediaType::Movie {
            "movie"
        } else {
            "tv"
        };
        let json = self
            .get_tmdb(&format!("{kind}/{tmdb_id}/recommendations"), &[])
            .await?;
        let mut items = parse_tmdb_list(&json, Some(media_type));
        if items.is_empty()
            && let Ok(sim_json) = self
                .get_tmdb(&format!("{kind}/{tmdb_id}/similar"), &[])
                .await
        {
            items = parse_tmdb_list(&sim_json, Some(media_type));
        }
        Ok(items)
    }

    /// Discovers high-rated titles curated for a specific emotional `CinemaMoodPreset`.
    pub async fn discover_by_mood(
        &self,
        mood: CinemaMoodPreset,
        media_filter: Option<CinemaMediaType>,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        match media_filter {
            Some(CinemaMediaType::Movie) => {
                let json = self
                    .get_tmdb(
                        "discover/movie",
                        &[
                            ("with_genres", mood.tmdb_movie_discover_genres()),
                            ("sort_by", "popularity.desc"),
                            ("vote_count.gte", "150"),
                            ("vote_average.gte", "6.6"),
                        ],
                    )
                    .await?;
                Ok(parse_tmdb_list(&json, Some(CinemaMediaType::Movie)))
            }
            Some(CinemaMediaType::Tv) => {
                let json = self
                    .get_tmdb(
                        "discover/tv",
                        &[
                            ("with_genres", mood.tmdb_tv_discover_genres()),
                            ("sort_by", "popularity.desc"),
                            ("vote_count.gte", "100"),
                            ("vote_average.gte", "6.8"),
                        ],
                    )
                    .await?;
                Ok(parse_tmdb_list(&json, Some(CinemaMediaType::Tv)))
            }
            Some(CinemaMediaType::Anime) => {
                let json = self
                    .get_tmdb(
                        "discover/tv",
                        &[
                            ("with_genres", "16"),
                            ("with_original_language", "ja"),
                            ("sort_by", "vote_average.desc"),
                            ("vote_count.gte", "120"),
                        ],
                    )
                    .await?;
                Ok(parse_tmdb_list(&json, Some(CinemaMediaType::Anime)))
            }
            None => {
                let mv_params = [
                    ("with_genres", mood.tmdb_movie_discover_genres()),
                    ("sort_by", "popularity.desc"),
                    ("vote_count.gte", "150"),
                    ("vote_average.gte", "6.8"),
                ];
                let tv_params = [
                    ("with_genres", mood.tmdb_tv_discover_genres()),
                    ("sort_by", "popularity.desc"),
                    ("vote_count.gte", "100"),
                    ("vote_average.gte", "7.0"),
                ];
                let (mv_res, tv_res) = tokio::join!(
                    self.get_tmdb("discover/movie", &mv_params),
                    self.get_tmdb("discover/tv", &tv_params),
                );
                let mv = mv_res
                    .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Movie)))
                    .unwrap_or_default();
                let tv = tv_res
                    .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Tv)))
                    .unwrap_or_default();
                let mut mixed = Vec::with_capacity(18);
                for idx in 0..9 {
                    if let Some(m) = mv.get(idx) {
                        mixed.push(m.clone());
                    }
                    if let Some(t) = tv.get(idx) {
                        mixed.push(t.clone());
                    }
                }
                Ok(mixed)
            }
        }
    }

    /// Discovers curated holiday Movies & TV Series matching an active `SeasonalThemeKind`
    /// (e.g. Christmas keyword `207317` for festive Hero & `"Spesial Natal Berdua"` shelf).
    pub async fn fetch_seasonal_catalog(
        &self,
        season: SeasonalThemeKind,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        if season == SeasonalThemeKind::None {
            return Ok(Vec::new());
        }
        let mut mv_params: Vec<(&str, &str)> = vec![
            ("sort_by", "popularity.desc"),
            ("vote_count.gte", "50"),
            ("vote_average.gte", "6.2"),
        ];
        let mut tv_params: Vec<(&str, &str)> = vec![
            ("sort_by", "popularity.desc"),
            ("vote_count.gte", "35"),
            ("vote_average.gte", "6.4"),
        ];
        if let Some(kw) = season.tmdb_keyword_id() {
            mv_params.push(("with_keywords", kw));
            tv_params.push(("with_keywords", kw));
        } else {
            mv_params.push(("with_genres", season.tmdb_genre_fallback()));
            tv_params.push(("with_genres", season.tmdb_genre_fallback()));
        }
        if let Some(lang) = season.tmdb_original_language() {
            mv_params.push(("with_original_language", lang));
            tv_params.push(("with_original_language", lang));
        }

        let (mv_res, tv_res) = tokio::join!(
            self.get_tmdb("discover/movie", &mv_params),
            self.get_tmdb("discover/tv", &tv_params),
        );
        let mv = mv_res
            .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Movie)))
            .unwrap_or_default();
        let tv = tv_res
            .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Tv)))
            .unwrap_or_default();

        let mut mixed = Vec::with_capacity(18);
        for idx in 0..10 {
            if let Some(m) = mv.get(idx) {
                mixed.push(m.clone());
            }
            if let Some(t) = tv.get(idx) {
                mixed.push(t.clone());
            }
        }
        // Fallback to broad holiday genres if keyword query returned too few results
        if mixed.len() < 4 && season.tmdb_keyword_id().is_some() {
            let fallback_params = [
                ("with_genres", season.tmdb_genre_fallback()),
                ("sort_by", "popularity.desc"),
                ("vote_count.gte", "100"),
                ("vote_average.gte", "6.8"),
            ];
            if let Ok(j) = self.get_tmdb("discover/movie", &fallback_params).await {
                for item in parse_tmdb_list(&j, Some(CinemaMediaType::Movie)) {
                    if !mixed.iter().any(|x| x.tmdb_id == item.tmdb_id) {
                        mixed.push(item);
                    }
                }
            }
        }
        mixed.truncate(16);
        Ok(mixed)
    }

    pub async fn search_multi(&self, query: &str) -> BackendResult<Vec<CinemaCatalogItem>> {
        let q = query.trim();
        if q.is_empty() {
            return Ok(Vec::new());
        }
        let json = self.get_tmdb("search/multi", &[("query", q)]).await?;
        Ok(parse_tmdb_list(&json, None))
    }

    /// GogoFlix-style rich TMDB multi-search returning Movies, Series, Anime (auto-classified
    /// from Japanese Animation genre `16` + `original_language == "ja"`), AND People (Actors/Directors
    /// with portraits + known-for titles).
    pub async fn search_multi_rich(&self, query: &str) -> BackendResult<CinemaMultiSearchResult> {
        let q = query.trim();
        if q.is_empty() {
            return Ok(CinemaMultiSearchResult::default());
        }
        let json = self
            .get_tmdb("search/multi", &[("query", q), ("include_adult", "false")])
            .await?;
        let Some(results) = json.get("results").and_then(|v| v.as_array()) else {
            return Ok(CinemaMultiSearchResult::default());
        };

        let mut items = Vec::with_capacity(results.len());
        let mut people = Vec::new();

        for entry in results {
            let Some(id) = entry.get("id").and_then(|v| v.as_i64()) else {
                continue;
            };
            let mtype = entry
                .get("media_type")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            if mtype == "person" {
                let name = entry
                    .get("name")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim()
                    .to_owned();
                if name.is_empty() {
                    continue;
                }
                let dept = entry
                    .get("known_for_department")
                    .and_then(|v| v.as_str())
                    .unwrap_or("Acting")
                    .to_owned();
                let profile_url =
                    resolve_tmdb_image(entry.get("profile_path").and_then(|v| v.as_str()), "w185");
                let known_for_titles: Vec<String> = entry
                    .get("known_for")
                    .and_then(|v| v.as_array())
                    .map(|arr| {
                        arr.iter()
                            .filter_map(|k| {
                                k.get("title")
                                    .or_else(|| k.get("name"))
                                    .and_then(|s| s.as_str())
                                    .map(str::to_owned)
                            })
                            .take(3)
                            .collect()
                    })
                    .unwrap_or_default();
                people.push(CinemaSearchPerson {
                    id,
                    name,
                    known_for_department: dept,
                    profile_url,
                    known_for_titles,
                });
                continue;
            }

            let mut mt = match mtype {
                "movie" => CinemaMediaType::Movie,
                "tv" => CinemaMediaType::Tv,
                _ => continue,
            };
            let genre_ids: Vec<i32> = entry
                .get("genre_ids")
                .and_then(|a| a.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|g| g.as_i64().map(|x| x as i32))
                        .collect()
                })
                .unwrap_or_default();
            let orig_lang = entry
                .get("original_language")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            if mt == CinemaMediaType::Tv && genre_ids.contains(&16) && orig_lang == "ja" {
                mt = CinemaMediaType::Anime;
            }
            let title = entry
                .get("title")
                .or_else(|| entry.get("name"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .trim()
                .to_owned();
            if title.is_empty() {
                continue;
            }
            let release_year = entry
                .get("release_date")
                .or_else(|| entry.get("first_air_date"))
                .and_then(|v| v.as_str())
                .and_then(|d| d.get(..4))
                .and_then(|y| y.parse::<i32>().ok());
            items.push(CinemaCatalogItem {
                tmdb_id: id,
                media_type: mt,
                title,
                overview: entry
                    .get("overview")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_owned(),
                poster_path: entry
                    .get("poster_path")
                    .and_then(|v| v.as_str())
                    .map(str::to_owned),
                backdrop_path: entry
                    .get("backdrop_path")
                    .and_then(|v| v.as_str())
                    .map(str::to_owned),
                release_year,
                vote_average: entry
                    .get("vote_average")
                    .and_then(|v| v.as_f64())
                    .unwrap_or(0.0),
                genre_ids,
                reason_tag: None,
                titled_backdrop_url: None,
                logo_url: None,
                trailer_youtube_key: None,
            });
        }

        Ok(CinemaMultiSearchResult { items, people })
    }

    /// Fetches all films belonging to a TMDB Franchise Collection (e.g. *Jumanji*, *Spider-Man*,
    /// *Harry Potter*), sorted chronologically by release date (GogoFlix CollectionPanel parity).
    pub async fn fetch_collection_parts(
        &self,
        collection_id: i64,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        if collection_id <= 0 {
            return Ok(Vec::new());
        }
        if let Some(hit) = self
            .collection_cache
            .read()
            .await
            .get(&collection_id)
            .cloned()
        {
            return Ok(hit);
        }
        let json = self
            .get_tmdb(&format!("collection/{collection_id}"), &[])
            .await?;
        let mut parts: Vec<(i32, CinemaCatalogItem)> = json
            .get("parts")
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|p| {
                        let id = p.get("id").and_then(|v| v.as_i64())?;
                        let title = p
                            .get("title")
                            .or_else(|| p.get("name"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .trim()
                            .to_owned();
                        if title.is_empty() {
                            return None;
                        }
                        let year = p
                            .get("release_date")
                            .and_then(|v| v.as_str())
                            .and_then(|d| d.get(..4))
                            .and_then(|y| y.parse::<i32>().ok());
                        let sort_key = year.unwrap_or(9999);
                        Some((
                            sort_key,
                            CinemaCatalogItem {
                                tmdb_id: id,
                                media_type: CinemaMediaType::Movie,
                                title,
                                overview: p
                                    .get("overview")
                                    .and_then(|v| v.as_str())
                                    .unwrap_or("")
                                    .to_owned(),
                                poster_path: p
                                    .get("poster_path")
                                    .and_then(|v| v.as_str())
                                    .map(str::to_owned),
                                backdrop_path: p
                                    .get("backdrop_path")
                                    .and_then(|v| v.as_str())
                                    .map(str::to_owned),
                                release_year: year,
                                vote_average: p
                                    .get("vote_average")
                                    .and_then(|v| v.as_f64())
                                    .unwrap_or(0.0),
                                genre_ids: p
                                    .get("genre_ids")
                                    .and_then(|a| a.as_array())
                                    .map(|ga| {
                                        ga.iter()
                                            .filter_map(|g| g.as_i64().map(|x| x as i32))
                                            .collect()
                                    })
                                    .unwrap_or_default(),
                                reason_tag: None,
                                titled_backdrop_url: None,
                                logo_url: None,
                                trailer_youtube_key: None,
                            },
                        ))
                    })
                    .collect()
            })
            .unwrap_or_default();
        parts.sort_by_key(|(yr, _)| *yr);
        let items: Vec<CinemaCatalogItem> = parts.into_iter().map(|(_, m)| m).collect();
        self.collection_cache
            .write()
            .await
            .insert(collection_id, items.clone());
        Ok(items)
    }

    /// Fetches TMDB titled 16:9 backdrop (`iso_639_1 == "en"`), transparent PNG title logo,
    /// and YouTube trailer key (cached in memory for instant re-renders).
    pub async fn fetch_card_artwork(
        &self,
        media_type: CinemaMediaType,
        tmdb_id: i64,
    ) -> Option<CinemaCardArtwork> {
        if tmdb_id <= 0 {
            return None;
        }
        let cache_key = (media_type, tmdb_id);
        if let Some(hit) = self.artwork_cache.read().await.get(&cache_key).cloned() {
            return Some(hit);
        }

        let kind = if media_type == CinemaMediaType::Movie {
            "movie"
        } else {
            "tv"
        };
        let append = if media_type == CinemaMediaType::Movie {
            "images,videos,release_dates"
        } else {
            "images,videos,content_ratings"
        };
        let json = self
            .get_tmdb(
                &format!("{kind}/{tmdb_id}"),
                &[
                    ("append_to_response", append),
                    ("include_image_language", "en,id,null"),
                ],
            )
            .await
            .ok()?;

        let runtime_minutes = json
            .get("runtime")
            .and_then(|v| v.as_i64())
            .map(|r| r as i32)
            .or_else(|| {
                json.get("episode_run_time")
                    .and_then(|a| a.as_array())
                    .and_then(|a| a.first())
                    .and_then(|v| v.as_i64())
                    .map(|r| r as i32)
            });
        let seasons_count = json
            .get("number_of_seasons")
            .and_then(|v| v.as_i64())
            .map(|n| n as i32);
        let genres = json
            .get("genres")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|g| g.get("name").and_then(|n| n.as_str()).map(str::to_owned))
                    .take(4)
                    .collect()
            })
            .unwrap_or_default();

        let art = CinemaCardArtwork {
            titled_backdrop_url: extract_titled_backdrop(&json),
            logo_url: extract_best_logo(&json),
            trailer_youtube_key: extract_youtube_trailer_key(&json),
            certification: extract_certification(&json, media_type),
            runtime_minutes,
            seasons_count,
            genres,
        };
        self.artwork_cache
            .write()
            .await
            .insert(cache_key, art.clone());
        Some(art)
    }

    /// Concurrently enriches a batch of catalog cards with TMDB titled backdrops, PNG logos & trailers.
    pub async fn enrich_catalog_artworks(
        &self,
        items: &[CinemaCatalogItem],
        max_items: usize,
    ) -> HashMap<(CinemaMediaType, i64), CinemaCardArtwork> {
        let mut unique = Vec::new();
        let mut seen = HashSet::new();
        for item in items.iter().take(max_items) {
            if item.tmdb_id > 0 && seen.insert((item.media_type, item.tmdb_id)) {
                unique.push((item.media_type, item.tmdb_id));
            }
        }
        let futs = unique.into_iter().map(|(mt, id)| async move {
            let art = self.fetch_card_artwork(mt, id).await;
            ((mt, id), art)
        });
        let results = join_all(futs).await;
        let mut map = HashMap::with_capacity(results.len());
        for (k, v) in results {
            if let Some(art) = v {
                map.insert(k, art);
            }
        }
        map
    }

    /// Concurrently probes all 8 streaming providers for RTT latency (ms) and reachability.
    pub async fn probe_all_providers(&self) -> Vec<ProviderHealth> {
        let futs = EmbedProviderId::ALL.into_iter().map(|prov| {
            let client = self.probe_http.clone();
            async move {
                let url = provider_origin_url(prov);
                let start = Instant::now();
                let res = client.head(url).send().await;
                let elapsed_ms = start.elapsed().as_millis().min(9999) as u32;
                match res {
                    Ok(resp) if resp.status().as_u16() < 500 => ProviderHealth {
                        provider: prov,
                        ping_ms: Some(elapsed_ms),
                        ok: true,
                    },
                    _ => ProviderHealth {
                        provider: prov,
                        ping_ms: None,
                        ok: false,
                    },
                }
            }
        });
        join_all(futs).await
    }

    pub async fn fetch_title_detail(
        &self,
        media_type: CinemaMediaType,
        tmdb_id: i64,
    ) -> BackendResult<(CinemaTitleDetail, Vec<CinemaCatalogItem>)> {
        if tmdb_id <= 0 {
            return Err(BackendError::Media(
                "ID katalog lokal tidak memiliki halaman TMDB".into(),
            ));
        }

        let primary_kind = if media_type == CinemaMediaType::Movie {
            "movie"
        } else {
            "tv"
        };
        let fallback_kind = if primary_kind == "movie" {
            "tv"
        } else {
            "movie"
        };

        let primary_append = if primary_kind == "movie" {
            "credits,videos,external_ids,recommendations,similar,images,release_dates"
        } else {
            "credits,videos,external_ids,recommendations,similar,images,content_ratings,episode_groups"
        };
        let fallback_append = if fallback_kind == "movie" {
            "credits,videos,external_ids,recommendations,similar,images,release_dates"
        } else {
            "credits,videos,external_ids,recommendations,similar,images,content_ratings,episode_groups"
        };
        let params = [
            ("append_to_response", primary_append),
            ("include_image_language", "en,id,null"),
        ];

        let (resolved_type, json) = match self
            .get_tmdb(&format!("{primary_kind}/{tmdb_id}"), &params)
            .await
        {
            Ok(j) => (media_type, j),
            Err(BackendError::ApiStatus { status: 404, .. }) => {
                let alt_type = if fallback_kind == "movie" {
                    CinemaMediaType::Movie
                } else {
                    CinemaMediaType::Tv
                };
                let alt_params = [
                    ("append_to_response", fallback_append),
                    ("include_image_language", "en,id,null"),
                ];
                let alt_json = self
                    .get_tmdb(&format!("{fallback_kind}/{tmdb_id}"), &alt_params)
                    .await?;
                (alt_type, alt_json)
            }
            Err(e) => return Err(e),
        };

        let title = json
            .get("title")
            .or_else(|| json.get("name"))
            .and_then(|v| v.as_str())
            .unwrap_or("Untitled")
            .to_owned();
        let tagline = json
            .get("tagline")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(str::to_owned);
        let overview = json
            .get("overview")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_owned();
        let poster_url =
            resolve_tmdb_image(json.get("poster_path").and_then(|v| v.as_str()), "w500");
        let backdrop_url =
            resolve_tmdb_image(json.get("backdrop_path").and_then(|v| v.as_str()), "w1280");
        let logo_url = extract_best_logo(&json);
        let titled_backdrop_url = extract_titled_backdrop(&json);
        let original_language = json
            .get("original_language")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .map(str::to_owned);
        let release_year = json
            .get("release_date")
            .or_else(|| json.get("first_air_date"))
            .and_then(|v| v.as_str())
            .and_then(|d| d.get(..4))
            .and_then(|y| y.parse::<i32>().ok());
        let vote_average = json
            .get("vote_average")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let runtime_minutes = json
            .get("runtime")
            .and_then(|v| v.as_i64())
            .map(|r| r as i32)
            .or_else(|| {
                json.get("episode_run_time")
                    .and_then(|a| a.as_array())
                    .and_then(|a| a.first())
                    .and_then(|v| v.as_i64())
                    .map(|r| r as i32)
            });
        let genres: Vec<String> = json
            .get("genres")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|g| g.get("name").and_then(|n| n.as_str()).map(str::to_owned))
                    .collect()
            })
            .unwrap_or_default();
        let imdb_id = json
            .get("external_ids")
            .and_then(|e| e.get("imdb_id"))
            .and_then(|v| v.as_str())
            .filter(|s| s.starts_with("tt"))
            .map(str::to_owned);

        let cast: Vec<CinemaCastMember> = json
            .get("credits")
            .and_then(|c| c.get("cast"))
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .take(14)
                    .filter_map(|m| {
                        let id = m.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
                        let name = m.get("name")?.as_str()?.to_owned();
                        let character = m
                            .get("character")
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_owned();
                        let profile_url = resolve_tmdb_image(
                            m.get("profile_path").and_then(|v| v.as_str()),
                            "w185",
                        );
                        Some(CinemaCastMember {
                            id,
                            name,
                            character,
                            profile_url,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();

        // Directors (Movie/TV crew `job == "Director"`) + TV Series Creators (`created_by`)
        let mut directors: Vec<CinemaPersonRef> = Vec::new();
        let mut seen_dir_ids: HashSet<i64> = HashSet::new();
        if let Some(creators) = json.get("created_by").and_then(|v| v.as_array()) {
            for cr in creators.iter().take(6) {
                let id = cr.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
                let Some(name) = cr.get("name").and_then(|v| v.as_str()) else {
                    continue;
                };
                if id > 0 && seen_dir_ids.insert(id) {
                    directors.push(CinemaPersonRef {
                        id,
                        name: name.to_owned(),
                        role: "Kreator".to_owned(),
                        profile_url: resolve_tmdb_image(
                            cr.get("profile_path").and_then(|v| v.as_str()),
                            "w185",
                        ),
                    });
                }
            }
        }
        if let Some(crew) = json
            .get("credits")
            .and_then(|c| c.get("crew"))
            .and_then(|a| a.as_array())
        {
            for member in crew {
                let job = member.get("job").and_then(|v| v.as_str()).unwrap_or("");
                if !job.eq_ignore_ascii_case("Director")
                    && !job.eq_ignore_ascii_case("Series Director")
                {
                    continue;
                }
                let id = member.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
                let Some(name) = member.get("name").and_then(|v| v.as_str()) else {
                    continue;
                };
                if id > 0 && seen_dir_ids.insert(id) {
                    directors.push(CinemaPersonRef {
                        id,
                        name: name.to_owned(),
                        role: "Sutradara".to_owned(),
                        profile_url: resolve_tmdb_image(
                            member.get("profile_path").and_then(|v| v.as_str()),
                            "w185",
                        ),
                    });
                    if directors.len() >= 6 {
                        break;
                    }
                }
            }
        }

        // Production Studios (`production_companies`, distinct from TV Networks!)
        let studios: Vec<CinemaOrgRef> = json
            .get("production_companies")
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .take(8)
                    .filter_map(|co| {
                        let id = co.get("id")?.as_i64()?;
                        let name = co.get("name")?.as_str()?.trim().to_owned();
                        if id <= 0 || name.is_empty() {
                            return None;
                        }
                        Some(CinemaOrgRef {
                            id,
                            name,
                            logo_url: resolve_tmdb_image(
                                co.get("logo_path").and_then(|v| v.as_str()),
                                "w185",
                            ),
                            origin_country: co
                                .get("origin_country")
                                .and_then(|v| v.as_str())
                                .filter(|s| !s.is_empty())
                                .map(str::to_owned),
                            is_network: false,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();

        // TV Broadcast / Streaming Networks (`networks`, TV series only!)
        let networks: Vec<CinemaOrgRef> = json
            .get("networks")
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .take(6)
                    .filter_map(|nw| {
                        let id = nw.get("id")?.as_i64()?;
                        let name = nw.get("name")?.as_str()?.trim().to_owned();
                        if id <= 0 || name.is_empty() {
                            return None;
                        }
                        Some(CinemaOrgRef {
                            id,
                            name,
                            logo_url: resolve_tmdb_image(
                                nw.get("logo_path").and_then(|v| v.as_str()),
                                "w185",
                            ),
                            origin_country: nw
                                .get("origin_country")
                                .and_then(|v| v.as_str())
                                .filter(|s| !s.is_empty())
                                .map(str::to_owned),
                            is_network: true,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();

        let trailer_youtube_key = extract_youtube_trailer_key(&json);
        let certification = extract_certification(&json, resolved_type);
        let total_seasons = json
            .get("number_of_seasons")
            .and_then(|v| v.as_i64())
            .map(|n| n as i32);

        // Cache artwork & Hover Step 2 metadata immediately for reuse across rows & Pause Screen
        self.artwork_cache.write().await.insert(
            (resolved_type, tmdb_id),
            CinemaCardArtwork {
                titled_backdrop_url,
                logo_url: logo_url.clone(),
                trailer_youtube_key: trailer_youtube_key.clone(),
                certification: certification.clone(),
                runtime_minutes,
                seasons_count: total_seasons,
                genres: genres.clone(),
            },
        );

        let total_episodes = json
            .get("number_of_episodes")
            .and_then(|v| v.as_i64())
            .map(|n| n as i32);
        let seasons: Vec<i32> = json
            .get("seasons")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|s| {
                        s.get("season_number")
                            .and_then(|n| n.as_i64())
                            .map(|n| n as i32)
                    })
                    .filter(|n| *n >= 1)
                    .collect()
            })
            .unwrap_or_default();

        let episodes = if resolved_type != CinemaMediaType::Movie {
            let first_s = seasons.first().copied().unwrap_or(1);
            self.fetch_season_episodes(tmdb_id, first_s)
                .await
                .unwrap_or_default()
        } else {
            Vec::new()
        };

        let mut related = Vec::new();
        if let Some(recs) = json.get("recommendations") {
            related.extend(parse_tmdb_list(recs, Some(resolved_type)));
        }
        if let Some(sim) = json.get("similar") {
            for item in parse_tmdb_list(sim, Some(resolved_type)) {
                if !related.iter().any(|r| r.tmdb_id == item.tmdb_id) {
                    related.push(item);
                }
            }
        }
        related.truncate(16);

        let episode_groups: Vec<CinemaEpisodeGroupSummary> = json
            .get("episode_groups")
            .and_then(|g| g.get("results"))
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|g| {
                        let id = g.get("id").and_then(|v| v.as_str())?.trim().to_owned();
                        let name = g.get("name").and_then(|v| v.as_str())?.trim().to_owned();
                        if id.is_empty() || name.is_empty() {
                            return None;
                        }
                        let ep_cnt =
                            g.get("episode_count").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
                        let grp_cnt =
                            g.get("group_count").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
                        let gtype = g.get("type").and_then(|v| v.as_u64()).unwrap_or(0) as u8;
                        if ep_cnt < 6 || grp_cnt < 1 {
                            return None;
                        }
                        Some(CinemaEpisodeGroupSummary {
                            id,
                            name,
                            group_type: gtype,
                            group_count: grp_cnt,
                            episode_count: ep_cnt,
                        })
                    })
                    .take(8)
                    .collect()
            })
            .unwrap_or_default();

        let collection_id = json
            .get("belongs_to_collection")
            .and_then(|c| c.get("id"))
            .and_then(|v| v.as_i64())
            .filter(|id| *id > 0);
        let collection_name = json
            .get("belongs_to_collection")
            .and_then(|c| c.get("name"))
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .map(str::to_owned);

        Ok((
            CinemaTitleDetail {
                tmdb_id,
                imdb_id,
                media_type: resolved_type,
                title,
                tagline,
                overview,
                poster_url,
                backdrop_url,
                logo_url,
                original_language,
                certification,
                release_year,
                vote_average,
                runtime_minutes,
                genres,
                cast,
                directors,
                studios,
                networks,
                episode_groups,
                collection_id,
                collection_name,
                trailer_youtube_key,
                total_seasons,
                total_episodes,
                seasons,
                episodes,
            },
            related,
        ))
    }

    /// Fetches all season groups & reordered episodes for a TMDB Episode Group
    /// (e.g. `Max (US)`, `DVD Order (PAL)`, `iTunes (US)`).
    pub async fn fetch_episode_group_seasons(
        &self,
        group_id: &str,
    ) -> BackendResult<EpisodeGroupSeasons> {
        let gid = group_id.trim();
        if gid.is_empty() {
            return Ok(Vec::new());
        }
        if let Some(hit) = self.episode_group_cache.read().await.get(gid).cloned() {
            return Ok(hit);
        }
        let json = self
            .get_tmdb(&format!("tv/episode_group/{gid}"), &[])
            .await?;
        let mut out: EpisodeGroupSeasons = Vec::new();
        if let Some(groups) = json.get("groups").and_then(|v| v.as_array()) {
            let mut next_season_num = 1i32;
            for grp in groups {
                let gname = grp
                    .get("name")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim()
                    .to_owned();
                if gname.to_ascii_lowercase().contains("special") {
                    continue;
                }
                let eps: Vec<CinemaEpisodeItem> = grp
                    .get("episodes")
                    .and_then(|v| v.as_array())
                    .map(|arr| {
                        arr.iter()
                            .enumerate()
                            .filter_map(|(idx, e)| {
                                let id = e.get("id").and_then(|v| v.as_i64())?;
                                let ep_num = (idx as i32) + 1;
                                let name = e
                                    .get("name")
                                    .and_then(|v| v.as_str())
                                    .unwrap_or("Episode")
                                    .to_owned();
                                let overview = e
                                    .get("overview")
                                    .and_then(|v| v.as_str())
                                    .unwrap_or("")
                                    .to_owned();
                                let still_url = resolve_tmdb_image(
                                    e.get("still_path").and_then(|v| v.as_str()),
                                    "w300",
                                );
                                let runtime =
                                    e.get("runtime").and_then(|v| v.as_i64()).map(|n| n as i32);
                                Some(CinemaEpisodeItem {
                                    id,
                                    season_number: next_season_num,
                                    episode_number: ep_num,
                                    name,
                                    overview,
                                    still_url,
                                    runtime,
                                })
                            })
                            .collect()
                    })
                    .unwrap_or_default();
                if !eps.is_empty() {
                    out.push((next_season_num, gname, eps));
                    next_season_num += 1;
                }
            }
        }
        self.episode_group_cache
            .write()
            .await
            .insert(gid.to_owned(), out.clone());
        Ok(out)
    }

    pub async fn fetch_season_episodes(
        &self,
        tmdb_id: i64,
        season_number: i32,
    ) -> BackendResult<Vec<CinemaEpisodeItem>> {
        if let Some(hit) = self
            .season_episodes_cache
            .read()
            .await
            .get(&(tmdb_id, season_number))
            .cloned()
        {
            return Ok(hit);
        }
        let json = self
            .get_tmdb(&format!("tv/{tmdb_id}/season/{season_number}"), &[])
            .await?;
        let eps: Vec<CinemaEpisodeItem> = json
            .get("episodes")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|e| {
                        Some(CinemaEpisodeItem {
                            id: e.get("id")?.as_i64()?,
                            season_number: e
                                .get("season_number")
                                .and_then(|v| v.as_i64())
                                .unwrap_or(i64::from(season_number))
                                as i32,
                            episode_number: e.get("episode_number")?.as_i64()? as i32,
                            name: e
                                .get("name")
                                .and_then(|v| v.as_str())
                                .unwrap_or("Episode")
                                .to_owned(),
                            overview: e
                                .get("overview")
                                .and_then(|v| v.as_str())
                                .unwrap_or("")
                                .to_owned(),
                            still_url: resolve_tmdb_image(
                                e.get("still_path").and_then(|v| v.as_str()),
                                "w300",
                            ),
                            runtime: e.get("runtime").and_then(|v| v.as_i64()).map(|r| r as i32),
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        if !eps.is_empty() {
            self.season_episodes_cache
                .write()
                .await
                .insert((tmdb_id, season_number), eps.clone());
        }
        Ok(eps)
    }

    /// Fetches an Actor or Director/Creator profile + combined movie & TV filmography (`/person/{id}`).
    pub async fn fetch_person_detail(&self, person_id: i64) -> BackendResult<CinemaPersonDetail> {
        if person_id <= 0 {
            return Err(BackendError::Media("ID person TMDB tidak valid".into()));
        }
        if let Some(hit) = self.person_cache.read().await.get(&person_id).cloned() {
            return Ok(hit);
        }
        let json = self
            .get_tmdb(
                &format!("person/{person_id}"),
                &[("append_to_response", "combined_credits")],
            )
            .await?;
        let name = json
            .get("name")
            .and_then(|v| v.as_str())
            .unwrap_or("Unknown")
            .to_owned();
        let biography = json
            .get("biography")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_owned();
        let known_for_department = json
            .get("known_for_department")
            .and_then(|v| v.as_str())
            .unwrap_or("Acting")
            .to_owned();
        let birthday = json
            .get("birthday")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(str::to_owned);
        let deathday = json
            .get("deathday")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(str::to_owned);
        let place_of_birth = json
            .get("place_of_birth")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(str::to_owned);
        let profile_url =
            resolve_tmdb_image(json.get("profile_path").and_then(|v| v.as_str()), "w342");

        let acting_credits = parse_person_credits_array(
            json.get("combined_credits")
                .and_then(|cc| cc.get("cast"))
                .and_then(|v| v.as_array()),
            false,
        );
        let directing_credits = parse_person_credits_array(
            json.get("combined_credits")
                .and_then(|cc| cc.get("crew"))
                .and_then(|v| v.as_array()),
            true,
        );

        let mut known_for = if known_for_department.eq_ignore_ascii_case("Directing")
            && !directing_credits.is_empty()
        {
            directing_credits.clone()
        } else if !acting_credits.is_empty() {
            acting_credits.clone()
        } else {
            directing_credits.clone()
        };
        known_for.truncate(12);

        let detail = CinemaPersonDetail {
            id: person_id,
            name,
            biography,
            known_for_department,
            birthday,
            deathday,
            place_of_birth,
            profile_url,
            known_for,
            acting_credits,
            directing_credits,
        };
        self.person_cache
            .write()
            .await
            .insert(person_id, detail.clone());
        Ok(detail)
    }

    /// Fetches a Production Studio (`/company/{id}`) + its produced Movies & TV Series (`with_companies`).
    pub async fn fetch_studio_detail(&self, company_id: i64) -> BackendResult<CinemaOrgDetail> {
        if company_id <= 0 {
            return Err(BackendError::Media("ID studio TMDB tidak valid".into()));
        }
        if let Some(hit) = self
            .org_cache
            .read()
            .await
            .get(&(false, company_id))
            .cloned()
        {
            return Ok(hit);
        }
        let cid_str = company_id.to_string();
        let meta_path = format!("company/{company_id}");
        let mv_params = [
            ("with_companies", cid_str.as_str()),
            ("sort_by", "popularity.desc"),
        ];
        let tv_params = [
            ("with_companies", cid_str.as_str()),
            ("sort_by", "popularity.desc"),
        ];
        let (meta_res, mv_res, tv_res) = tokio::join!(
            self.get_tmdb(&meta_path, &[]),
            self.get_tmdb("discover/movie", &mv_params),
            self.get_tmdb("discover/tv", &tv_params),
        );
        let meta = meta_res?;
        let movies = mv_res
            .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Movie)))
            .unwrap_or_default();
        let tv_shows = tv_res
            .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Tv)))
            .unwrap_or_default();

        let detail = CinemaOrgDetail {
            id: company_id,
            name: meta
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("Studio")
                .to_owned(),
            is_network: false,
            description: meta
                .get("description")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .trim()
                .to_owned(),
            headquarters: meta
                .get("headquarters")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
            origin_country: meta
                .get("origin_country")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
            homepage: meta
                .get("homepage")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
            logo_url: resolve_tmdb_image(meta.get("logo_path").and_then(|v| v.as_str()), "w300"),
            movies,
            tv_shows,
        };
        self.org_cache
            .write()
            .await
            .insert((false, company_id), detail.clone());
        Ok(detail)
    }

    /// Fetches a Broadcast / Streaming TV Network (`/network/{id}`) + its aired TV Series (`with_networks`).
    pub async fn fetch_network_detail(&self, network_id: i64) -> BackendResult<CinemaOrgDetail> {
        if network_id <= 0 {
            return Err(BackendError::Media("ID network TMDB tidak valid".into()));
        }
        if let Some(hit) = self
            .org_cache
            .read()
            .await
            .get(&(true, network_id))
            .cloned()
        {
            return Ok(hit);
        }
        let nid_str = network_id.to_string();
        let meta_path = format!("network/{network_id}");
        let tv_params = [
            ("with_networks", nid_str.as_str()),
            ("sort_by", "popularity.desc"),
        ];
        let (meta_res, tv_res) = tokio::join!(
            self.get_tmdb(&meta_path, &[]),
            self.get_tmdb("discover/tv", &tv_params),
        );
        let meta = meta_res?;
        let tv_shows = tv_res
            .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Tv)))
            .unwrap_or_default();

        let detail = CinemaOrgDetail {
            id: network_id,
            name: meta
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("Network")
                .to_owned(),
            is_network: true,
            description: String::new(),
            headquarters: meta
                .get("headquarters")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
            origin_country: meta
                .get("origin_country")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
            homepage: meta
                .get("homepage")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
            logo_url: resolve_tmdb_image(meta.get("logo_path").and_then(|v| v.as_str()), "w300"),
            movies: Vec::new(),
            tv_shows,
        };
        self.org_cache
            .write()
            .await
            .insert((true, network_id), detail.clone());
        Ok(detail)
    }

    /// Free OpenSubtitles v3 -> v2 Stremio external subtitle fallback (ID -> EN priority, cached).
    pub async fn fetch_external_subtitles(
        &self,
        item: &CinemaPlaybackItem,
    ) -> Vec<CinemaExternalSubtitleTrack> {
        self.fetch_external_subtitles_for_episode(item, None).await
    }

    /// Episode-title-aware OpenSubtitles fetcher that ranks tracks matching the active TMDB
    /// episode name (preventing split-segment episode numbering collisions like Gumball S1!).
    pub async fn fetch_external_subtitles_for_episode(
        &self,
        item: &CinemaPlaybackItem,
        episode_title: Option<&str>,
    ) -> Vec<CinemaExternalSubtitleTrack> {
        self.fetch_external_subtitles_for_slot(item, None, episode_title)
            .await
    }

    /// Fetches OpenSubtitles either for the item's own episode (`episode_override = None`)
    /// OR explicitly borrowed from another episode slot in the same season (`Some(slot)`).
    pub async fn fetch_external_subtitles_for_slot(
        &self,
        item: &CinemaPlaybackItem,
        episode_override: Option<i32>,
        episode_title: Option<&str>,
    ) -> Vec<CinemaExternalSubtitleTrack> {
        let target_ep = episode_override.unwrap_or(item.episode).max(1);
        let cache_key = format!(
            "{}:{}:s{}e{}:{}:ov{}",
            item.media_type.as_str(),
            item.external_id(),
            item.season.max(1),
            target_ep,
            episode_title.unwrap_or(""),
            episode_override.unwrap_or(0),
        );
        if let Some(hit) = self
            .external_subs_cache
            .read()
            .await
            .get(&cache_key)
            .cloned()
        {
            return hit;
        }

        let imdb = if let Some(existing) = item.imdb_id.as_deref()
            && existing.starts_with("tt")
        {
            Some(existing.to_owned())
        } else if let Some(tmdb) = item.tmdb_id.filter(|id| *id > 0) {
            let kind = if item.media_type == CinemaMediaType::Movie {
                "movie"
            } else {
                "tv"
            };
            self.get_tmdb(&format!("{kind}/{tmdb}/external_ids"), &[])
                .await
                .ok()
                .and_then(|j| {
                    j.get("imdb_id")
                        .and_then(|v| v.as_str())
                        .filter(|s| s.starts_with("tt"))
                        .map(str::to_owned)
                })
        } else {
            None
        };

        let Some(imdb_id) = imdb else {
            return Vec::new();
        };

        let suffix = if item.media_type == CinemaMediaType::Movie {
            format!("subtitles/movie/{imdb_id}.json")
        } else {
            format!(
                "subtitles/series/{imdb_id}:{}:{target_ep}.json",
                item.season.max(1),
            )
        };

        for (prefix, host) in [
            ("os3", "https://opensubtitles-v3.strem.io"),
            ("os2", "https://opensubtitles.strem.io"),
        ] {
            let url = format!("{host}/{suffix}");
            let Ok(resp) = self.http.get(&url).send().await else {
                continue;
            };
            if !resp.status().is_success() {
                continue;
            }
            let Ok(decoded) = resp.json::<StremioSubResponse>().await else {
                continue;
            };
            let Some(entries) = decoded.subtitles else {
                continue;
            };
            let curated = curate_subtitle_tracks(prefix, entries, episode_title, episode_override);
            if !curated.is_empty() {
                self.external_subs_cache
                    .write()
                    .await
                    .insert(cache_key, curated.clone());
                return curated;
            }
        }
        Vec::new()
    }

    /// Fast ~150ms single-snippet translator (used to bridge English Whisper audio transcripts
    /// against Indonesian OpenSubtitles candidates during Cross-Episode Auto-Discovery).
    pub async fn translate_short_text_to_id(&self, text: &str) -> Option<String> {
        let trimmed = text.trim();
        if trimmed.is_empty() {
            return None;
        }
        let url = format!(
            "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=id&dt=t&q={}",
            urlencoding::encode(trimmed)
        );
        let resp = self.http.get(&url).send().await.ok()?;
        if !resp.status().is_success() {
            return None;
        }
        let json: Value = resp.json().await.ok()?;
        let mut combined = String::new();
        if let Some(arr) = json.get(0).and_then(|v| v.as_array()) {
            for seg in arr {
                if let Some(part) = seg.get(0).and_then(|v| v.as_str()) {
                    combined.push_str(part);
                }
            }
        }
        let out = combined.trim().to_owned();
        (!out.is_empty()).then_some(out)
    }

    /// **Smart Cross-Episode Subtitle Discovery (Whisper-Guided, Duration-Aware):**
    /// Scans sibling episodes in the same season in parallel (bounded semaphore = 6), scoring
    /// Indonesian tracks against the translated Whisper transcript AND English tracks against
    /// the raw English transcript, with paired-duration preference (22m video -> 22m sub!).
    #[allow(clippy::too_many_arguments)]
    pub async fn scan_season_subtitles_for_transcript(
        &self,
        item: &CinemaPlaybackItem,
        total_episodes_hint: i32,
        video_duration_sec: f64,
        center_sec: f64,
        transcript_raw: &str,
    ) -> Option<CrossEpisodeSubtitleMatch> {
        if item.media_type == CinemaMediaType::Movie
            || transcript_raw.split_whitespace().count() < 4
        {
            return None;
        }

        // Translate the short 1-3 sentence Whisper transcript into Indonesian in ~150ms so
        // English audio can match Indonesian OpenSubtitles directly with high precision!
        let transcript_id = self
            .translate_short_text_to_id(transcript_raw)
            .await
            .unwrap_or_else(|| transcript_raw.to_owned());

        // Scan current episode's alternate tracks (e.g. EN tracks) + prioritized sibling episode slots
        let mut slots = vec![item.episode.max(1)];
        slots.extend(build_cross_episode_scan_order(
            item.episode.max(1),
            total_episodes_hint,
        ));

        let is_paired_video = video_duration_sec > 1050.0;
        let sem = Arc::new(Semaphore::new(6));

        let futs = slots.into_iter().map(|slot_ep| {
            let client = self.clone();
            let it = item.clone();
            let tr_raw = transcript_raw.to_owned();
            let tr_id = transcript_id.clone();
            let sem = sem.clone();
            async move {
                let _permit = sem.acquire_owned().await.ok()?;
                let override_opt = (slot_ep != it.episode.max(1)).then_some(slot_ep);
                let tracks = client
                    .fetch_external_subtitles_for_slot(&it, override_opt, None)
                    .await;
                if tracks.is_empty() {
                    return None;
                }

                // Inspect up to top 2 ID tracks and top 2 EN tracks per episode slot
                let mut inspect: Vec<CinemaExternalSubtitleTrack> = Vec::with_capacity(4);
                inspect.extend(
                    tracks
                        .iter()
                        .filter(|t| t.language_code.eq_ignore_ascii_case("id"))
                        .take(2)
                        .cloned(),
                );
                inspect.extend(
                    tracks
                        .iter()
                        .filter(|t| t.language_code.eq_ignore_ascii_case("en"))
                        .take(2)
                        .cloned(),
                );

                let mut best_ind: Option<(f64, CrossEpisodeSubtitleMatch)> = None;
                let mut best_eng: Option<(f64, CrossEpisodeSubtitleMatch)> = None;
                let mut downloaded_ind: Vec<(
                    i32,
                    CinemaExternalSubtitleTrack,
                    Vec<CinemaSubtitleCue>,
                )> = Vec::new();
                for tr in inspect {
                    let cues = client.download_subtitle_cues(&tr.url).await;
                    if cues.len() < 12 {
                        continue;
                    }
                    let is_id = tr.language_code.eq_ignore_ascii_case("id");
                    if is_id {
                        downloaded_ind.push((slot_ep, tr.clone(), cues.clone()));
                    }
                    let probe_text = if is_id { &tr_id } else { &tr_raw };
                    let cue_end = cues.last().map(|c| c.end).unwrap_or(0.0);
                    // Allow full-file scan when watching a 22m paired video against an 11m single-segment sub!
                    let allow_full = is_paired_video && cue_end < 920.0 && center_sec > 520.0;
                    let Some(m) = match_transcript_to_cues_with_offset(
                        probe_text, &cues, center_sec, 130.0, allow_full,
                    ) else {
                        continue;
                    };

                    // Rank bonus for matching 22m paired duration and rich multi-word confirmation
                    let mut rank = m.score;
                    if is_paired_video && m.cue_span_end_sec > 1050.0 {
                        rank += 0.15;
                    }
                    if m.matched_words >= 4 {
                        rank += 0.05;
                    }

                    let cand = CrossEpisodeSubtitleMatch {
                        track: tr,
                        cues,
                        source_episode: slot_ep,
                        score: m.score,
                        matched_words: m.matched_words,
                        estimated_offset_sec: m.estimated_offset_sec,
                        is_indonesian: is_id,
                    };
                    let bucket = if is_id { &mut best_ind } else { &mut best_eng };
                    if bucket.as_ref().is_none_or(|(prev_r, _)| rank > *prev_r) {
                        *bucket = Some((rank, cand));
                    }
                }
                Some((best_ind, best_eng, downloaded_ind))
            }
        });

        let mut global_ind: Option<(f64, CrossEpisodeSubtitleMatch)> = None;
        let mut global_eng: Option<(f64, CrossEpisodeSubtitleMatch)> = None;
        let mut all_ind_pool: Vec<(i32, CinemaExternalSubtitleTrack, Vec<CinemaSubtitleCue>)> =
            Vec::new();
        for (slot_ind, slot_eng, ind_list) in join_all(futs).await.into_iter().flatten() {
            all_ind_pool.extend(ind_list);
            if let Some((r, m)) = slot_ind
                && global_ind.as_ref().is_none_or(|(pr, _)| r > *pr)
            {
                global_ind = Some((r, m));
            }
            if let Some((r, m)) = slot_eng
                && global_eng.as_ref().is_none_or(|(pr, _)| r > *pr)
            {
                global_eng = Some((r, m));
            }
        }

        // Stage 1 Winner: Verified direct native Indonesian match (e.g. when translation worked or Indonesian audio)
        if let Some((_, ind_hit)) = global_ind
            && ind_hit.matched_words >= 3
            && ind_hit.score >= 0.42
        {
            return Some(ind_hit);
        }

        // Stage 2 (ZERO-TRANSLATION `alass` SPEECH-CADENCE FINGERPRINT BRIDGE!):
        // Even if translation endpoints return HTTP 429 on VPN/WARP, our matched English subtitle
        // carries 150-500 exact speech onset timestamps! Match those timestamps offline (<3ms) against
        // every downloaded Indonesian subtitle across the season (both 1st half and 2nd half of 22m
        // paired files!) to locate the EXACT native human Indonesian subtitle with zero API calls!
        if let Some((_, ref eng_hit)) = global_eng {
            let eng_end = eng_hit.cues.last().map(|c| c.end).unwrap_or(0.0);
            let mut best_cadence: Option<(f64, CrossEpisodeSubtitleMatch)> = None;

            for (slot_ep, tr, ind_cues) in all_ind_pool {
                let ind_end = ind_cues.last().map(|c| c.end).unwrap_or(0.0);
                // 2a. Direct alignment (covers full episodes & 1st half of 22m paired files!)
                let direct = auto_sync_full_timelines(&ind_cues, &eng_hit.cues)
                    .map(|r| (r.confidence, r.offset_sec));

                // 2b. 2nd-half alignment for 22m paired Indonesian files matched against an 11m English segment!
                let second_half = if ind_end > 1050.0 && eng_end < 920.0 {
                    let shift_base = 660.0_f64;
                    let sliced: Vec<CinemaSubtitleCue> = ind_cues
                        .iter()
                        .filter(|c| c.start >= 580.0)
                        .map(|c| CinemaSubtitleCue {
                            start: (c.start - shift_base).max(0.0),
                            end: (c.end - shift_base).max(0.0),
                            text: c.text.clone(),
                        })
                        .collect();
                    auto_sync_full_timelines(&sliced, &eng_hit.cues)
                        .map(|r| (r.confidence, r.offset_sec + shift_base))
                } else {
                    None
                };

                let picked = match (direct, second_half) {
                    (Some(a), Some(b)) => Some(if a.0 >= b.0 { a } else { b }),
                    (Some(a), None) => Some(a),
                    (None, Some(b)) => Some(b),
                    (None, None) => None,
                };

                if let Some((conf, rel_off)) = picked
                    && conf >= 0.62
                {
                    let mut rank = conf;
                    if is_paired_video && ind_end > 1050.0 {
                        rank += 0.12;
                    }
                    let total_off =
                        ((eng_hit.estimated_offset_sec + rel_off) * 10.0).round() / 10.0;
                    let cand = CrossEpisodeSubtitleMatch {
                        track: tr,
                        cues: ind_cues,
                        source_episode: slot_ep,
                        score: conf,
                        matched_words: eng_hit.matched_words,
                        estimated_offset_sec: total_off,
                        is_indonesian: true,
                    };
                    if best_cadence.as_ref().is_none_or(|(pr, _)| rank > *pr) {
                        best_cadence = Some((rank, cand));
                    }
                }
            }

            if let Some((_, cadence_ind)) = best_cadence {
                return Some(cadence_ind);
            }
        }

        global_eng.map(|(_, m)| m)
    }

    /// Translates matched English/original subtitle cues cleanly into Indonesian in parallel batches
    /// while preserving exact cue timing (ideal fallback when community Indonesian SRTs are misnumbered!).
    pub async fn translate_subtitle_cues_to_id(
        &self,
        cues: &[CinemaSubtitleCue],
    ) -> BackendResult<Vec<CinemaSubtitleCue>> {
        if cues.is_empty() {
            return Ok(Vec::new());
        }
        let mut out = cues.to_vec();
        let chunk_size = 24usize;
        let chunks: Vec<(usize, Vec<String>)> = out
            .chunks(chunk_size)
            .enumerate()
            .map(|(ci, slice)| {
                let texts = slice
                    .iter()
                    .map(|c| c.text.replace('\n', " ⏎ "))
                    .collect::<Vec<_>>();
                (ci * chunk_size, texts)
            })
            .collect();

        // Process 4 batches concurrently to finish an entire episode in ~1-2 seconds cleanly
        for group in chunks.chunks(4) {
            let futs = group.iter().map(|(offset, texts)| {
                let offset = *offset;
                let joined = texts.join("\n@@@\n");
                let expected = texts.len();
                let http = self.http.clone();
                async move {
                    let url = format!(
                        "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=id&dt=t&q={}",
                        urlencoding::encode(&joined)
                    );
                    let resp = http.get(&url).send().await.ok()?;
                    if !resp.status().is_success() {
                        return None;
                    }
                    let json: Value = resp.json().await.ok()?;
                    let mut combined = String::new();
                    if let Some(arr) = json.get(0).and_then(|v| v.as_array()) {
                        for seg in arr {
                            if let Some(part) = seg.get(0).and_then(|v| v.as_str()) {
                                combined.push_str(part);
                            }
                        }
                    }
                    let parts: Vec<String> = combined
                        .split("@@@")
                        .map(|s| s.trim().replace(" ⏎ ", "\n").replace("⏎", "\n"))
                        .collect();
                    if parts.len() == expected {
                        Some((offset, parts))
                    } else {
                        None
                    }
                }
            });
            let results = join_all(futs).await;
            for res in results.into_iter().flatten() {
                let (offset, translated) = res;
                for (i, txt) in translated.into_iter().enumerate() {
                    if let Some(cue) = out.get_mut(offset + i)
                        && !txt.is_empty()
                    {
                        cue.text = txt;
                    }
                }
            }
        }
        Ok(out)
    }

    pub async fn download_subtitle_cues(&self, url: &str) -> Vec<CinemaSubtitleCue> {
        let Ok(resp) = self.http.get(url).send().await else {
            return Vec::new();
        };
        if !resp.status().is_success() {
            return Vec::new();
        }
        let Ok(text) = resp.text().await else {
            return Vec::new();
        };
        parse_subtitles(&text)
    }

    /// Fetches exact millisecond skip segments (recap, intro, credits, preview) via a
    /// disk-cached 2-API cascade:
    /// 1. **TheIntroDB v4** (`api.theintrodb.org/v4/media?tmdb_id=...`) — TV, K-Drama, Anime, Movies.
    /// 2. **ARM + AniSkip v2** (`api.aniskip.com/v2/skip-times/{mal_id}/{ep}`) — Anime fallback.
    pub async fn fetch_media_segments(&self, item: &CinemaPlaybackItem) -> MediaSkipSegments {
        let Some(tmdb_id) = item.tmdb_id.filter(|&id| id > 0) else {
            return MediaSkipSegments::default();
        };
        let cache_key = if item.media_type == CinemaMediaType::Movie {
            format!("movie:{tmdb_id}")
        } else {
            format!(
                "{}:{tmdb_id}:s{}:e{}",
                item.media_type.as_str(),
                item.season.max(1),
                item.episode.max(1)
            )
        };

        if let Some(hit) = self
            .skip_segments_cache
            .read()
            .await
            .get(&cache_key)
            .cloned()
        {
            return hit;
        }

        // Layer 1: TheIntroDB API v4 (free, anonymous read, exact ms segments)
        let theintro_url = if item.media_type == CinemaMediaType::Movie {
            format!("https://api.theintrodb.org/v4/media?tmdb_id={tmdb_id}")
        } else {
            format!(
                "https://api.theintrodb.org/v4/media?tmdb_id={tmdb_id}&season={}&episode={}",
                item.season.max(1),
                item.episode.max(1)
            )
        };

        let mut resolved = MediaSkipSegments::default();
        if let Ok(resp) = self
            .http
            .get(&theintro_url)
            .header("Accept", "application/json")
            .header("User-Agent", "SaveroSoffieDesktop/1.0")
            .send()
            .await
            && resp.status().is_success()
            && let Ok(json) = resp.json::<Value>().await
        {
            let parsed = parse_theintrodb_json(&json);
            if !parsed.is_empty() {
                resolved = parsed;
            }
        }

        // Layer 2: AniSkip v2 fallback for Anime (or TV episodes when TheIntroDB missed)
        if resolved.is_empty() && item.media_type != CinemaMediaType::Movie {
            let mal_id = if let Some(m) = item.mal_id.filter(|&id| id > 0) {
                Some(m)
            } else if item.media_type == CinemaMediaType::Anime {
                self.resolve_mal_id_for_tmdb(tmdb_id).await
            } else {
                None
            };

            if let Some(mid) = mal_id {
                let aniskip_url = format!(
                    "https://api.aniskip.com/v2/skip-times/{mid}/{}?types=op&types=ed&types=recap&episodeLength=0",
                    item.episode.max(1)
                );
                if let Ok(resp) = self
                    .http
                    .get(&aniskip_url)
                    .header("Accept", "application/json")
                    .send()
                    .await
                    && resp.status().is_success()
                    && let Ok(json) = resp.json::<Value>().await
                {
                    let parsed = parse_aniskip_json(&json);
                    if !parsed.is_empty() {
                        resolved = parsed;
                    }
                }
            }
        }

        if !resolved.is_empty() {
            self.skip_segments_cache
                .write()
                .await
                .insert(cache_key.clone(), resolved.clone());
            storage::save_skip_segments_cache_entry(&cache_key, &resolved);
        }
        resolved
    }

    async fn resolve_mal_id_for_tmdb(&self, tmdb_id: i64) -> Option<i64> {
        if let Some(&hit) = self.mal_id_cache.read().await.get(&tmdb_id) {
            return Some(hit);
        }
        let url =
            format!("https://arm.haglund.dev/api/v2/themoviedb?id={tmdb_id}&include=myanimelist");
        let resp = self
            .http
            .get(&url)
            .header("Accept", "application/json")
            .send()
            .await
            .ok()?;
        if !resp.status().is_success() {
            return None;
        }
        let json: Value = resp.json().await.ok()?;
        let mal_id = json
            .as_array()?
            .iter()
            .find_map(|entry| entry.get("myanimelist").and_then(Value::as_i64))?;
        self.mal_id_cache.write().await.insert(tmdb_id, mal_id);
        Some(mal_id)
    }
}

/// Extracts age certification (`13+`, `16+`, `18+`, `PG-13`, `TV-MA`, etc.),
/// prioritizing Indonesia (`ID`) -> US -> first non-empty region.
fn extract_certification(json: &Value, media_type: CinemaMediaType) -> Option<String> {
    if media_type == CinemaMediaType::Movie {
        let countries = json
            .get("release_dates")
            .and_then(|rd| rd.get("results"))
            .and_then(|r| r.as_array())?;
        let pick_country = |code: &str| {
            countries.iter().find_map(|c| {
                if c.get("iso_3166_1").and_then(|v| v.as_str()) != Some(code) {
                    return None;
                }
                c.get("release_dates")?.as_array()?.iter().find_map(|d| {
                    let raw = d.get("certification")?.as_str()?.trim();
                    (!raw.is_empty()).then(|| normalize_age_rating(raw))
                })
            })
        };
        pick_country("ID")
            .or_else(|| pick_country("US"))
            .or_else(|| {
                countries.iter().find_map(|c| {
                    c.get("release_dates")?.as_array()?.iter().find_map(|d| {
                        let raw = d.get("certification")?.as_str()?.trim();
                        (!raw.is_empty()).then(|| normalize_age_rating(raw))
                    })
                })
            })
    } else {
        let ratings = json
            .get("content_ratings")
            .and_then(|cr| cr.get("results"))
            .and_then(|r| r.as_array())?;
        let pick_region = |code: &str| {
            ratings.iter().find_map(|r| {
                if r.get("iso_3166_1").and_then(|v| v.as_str()) != Some(code) {
                    return None;
                }
                let raw = r.get("rating")?.as_str()?.trim();
                (!raw.is_empty()).then(|| normalize_age_rating(raw))
            })
        };
        pick_region("ID").or_else(|| pick_region("US")).or_else(|| {
            ratings.iter().find_map(|r| {
                let raw = r.get("rating")?.as_str()?.trim();
                (!raw.is_empty()).then(|| normalize_age_rating(raw))
            })
        })
    }
}

fn normalize_age_rating(raw: &str) -> String {
    match raw.trim().to_ascii_uppercase().as_str() {
        "G" | "SU" | "TV-G" | "TV-Y" => "SU".to_owned(),
        "PG" | "TV-PG" | "TV-Y7" => "7+".to_owned(),
        "PG-13" | "TV-14" | "13" | "R13+" | "13+" => "13+".to_owned(),
        "16" | "16+" | "15" => "16+".to_owned(),
        "R" | "NC-17" | "TV-MA" | "D17+" | "17+" | "18" | "18+" | "D21+" => "18+".to_owned(),
        other => other.to_owned(),
    }
}

/// Priority 1 (`GogoFlix` / `7Movies` Netflix spec): English titled 16:9 backdrop (`iso_639_1 == "en"`).
fn extract_titled_backdrop(json: &Value) -> Option<String> {
    let backdrops = json
        .get("images")
        .and_then(|im| im.get("backdrops"))
        .and_then(|b| b.as_array())?;

    let pick = backdrops
        .iter()
        .find(|b| b.get("iso_639_1").and_then(|v| v.as_str()) == Some("en"))
        .or_else(|| {
            backdrops
                .iter()
                .find(|b| b.get("iso_639_1").and_then(|v| v.as_str()) == Some("id"))
        });

    pick.and_then(|b| b.get("file_path").and_then(|v| v.as_str()))
        .and_then(|p| resolve_tmdb_image(Some(p), "w500"))
}

/// Official transparent PNG title logo (`en` -> `id` -> any non-SVG PNG logo).
fn extract_best_logo(json: &Value) -> Option<String> {
    let logos = json
        .get("images")
        .and_then(|im| im.get("logos"))
        .and_then(|l| l.as_array())?;

    let is_png = |l: &&Value| {
        l.get("file_path")
            .and_then(|v| v.as_str())
            .is_some_and(|p| !p.ends_with(".svg"))
    };

    let pick = logos
        .iter()
        .find(|l| is_png(l) && l.get("iso_639_1").and_then(|v| v.as_str()) == Some("en"))
        .or_else(|| {
            logos
                .iter()
                .find(|l| is_png(l) && l.get("iso_639_1").and_then(|v| v.as_str()) == Some("id"))
        })
        .or_else(|| logos.iter().find(|l| is_png(l)));

    pick.and_then(|l| l.get("file_path").and_then(|v| v.as_str()))
        .and_then(|p| resolve_tmdb_image(Some(p), "w500"))
}

fn extract_youtube_trailer_key(json: &Value) -> Option<String> {
    let arr = json
        .get("videos")
        .and_then(|v| v.get("results"))
        .and_then(|a| a.as_array())?;
    arr.iter()
        .find(|v| {
            v.get("site").and_then(|s| s.as_str()) == Some("YouTube")
                && v.get("type").and_then(|t| t.as_str()) == Some("Trailer")
        })
        .or_else(|| {
            arr.iter()
                .find(|v| v.get("site").and_then(|s| s.as_str()) == Some("YouTube"))
        })
        .and_then(|v| v.get("key").and_then(|k| k.as_str()))
        .map(str::to_owned)
}

fn curate_subtitle_tracks(
    prefix: &str,
    entries: Vec<StremioSubEntry>,
    episode_title: Option<&str>,
    source_episode: Option<i32>,
) -> Vec<CinemaExternalSubtitleTrack> {
    const GROUPS: [(&[&str], &str, &str, usize); 4] = [
        (&["ind", "id", "indonesian"], "id", "Indonesian", 4),
        (&["eng", "en", "english"], "en", "English", 4),
        (&["msa", "may", "ms", "malay"], "ms", "Malay", 2),
        (&["jpn", "ja", "kor", "ko"], "other", "Original", 1),
    ];

    let mut out = Vec::new();
    let mut seen_urls = HashSet::new();
    let ep_hint = episode_title.unwrap_or("").trim();

    for (codes, code, name, max_alt) in GROUPS {
        // Score & sort entries within each language so filenames matching the TMDB episode name win!
        let mut group_candidates: Vec<(i32, usize, &StremioSubEntry, String, Option<String>)> =
            Vec::new();
        for (idx, e) in entries.iter().enumerate() {
            let Some(url) = e
                .url
                .as_deref()
                .map(str::trim)
                .filter(|u| u.starts_with("http"))
            else {
                continue;
            };
            let lang = e.lang.as_deref().unwrap_or("").trim().to_ascii_lowercase();
            let matches = codes
                .iter()
                .any(|c| lang == *c || lang.starts_with(&format!("{c}-")));
            if !matches {
                continue;
            }
            let fname = e
                .subtitle_file_name
                .as_deref()
                .or(e.movie_release_name.as_deref())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let score = if !ep_hint.is_empty()
                && let Some(ref f) = fname
            {
                score_subtitle_episode_match(f, ep_hint)
            } else {
                0
            };
            group_candidates.push((score, idx, e, url.to_owned(), fname));
        }
        group_candidates.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));

        let mut count = 0usize;
        for (score, idx, e, url, fname) in group_candidates {
            if count >= max_alt {
                break;
            }
            if !seen_urls.insert(url.clone()) {
                continue;
            }
            count += 1;
            let suffix = if count > 1 {
                format!(" #{count}")
            } else {
                String::new()
            };
            let match_hint = if score >= 100 { " · Cocok" } else { "" };
            let ep_badge = source_episode
                .map(|ep| format!(" · Ep {ep}"))
                .unwrap_or_default();
            let id =
                e.id.as_deref()
                    .filter(|s| !s.is_empty())
                    .map(|s| format!("{prefix}:{s}"))
                    .unwrap_or_else(|| format!("{prefix}:{code}:{idx}"));
            out.push(CinemaExternalSubtitleTrack {
                id,
                language_code: code.to_owned(),
                label: format!("{name}{suffix}{ep_badge}{match_hint}"),
                url,
                file_name: fname,
                source_episode,
            });
        }
    }
    out
}

fn parse_person_credits_array(
    arr_opt: Option<&Vec<Value>>,
    directing_only: bool,
) -> Vec<CinemaCatalogItem> {
    let Some(arr) = arr_opt else {
        return Vec::new();
    };
    let mut scored: Vec<(f64, CinemaCatalogItem)> = Vec::new();
    let mut seen: HashSet<(CinemaMediaType, i64)> = HashSet::new();

    for entry in arr {
        if directing_only {
            let job = entry.get("job").and_then(|v| v.as_str()).unwrap_or("");
            let dept = entry
                .get("department")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            let is_dir = job.eq_ignore_ascii_case("Director")
                || job.eq_ignore_ascii_case("Series Director")
                || job.eq_ignore_ascii_case("Creator")
                || job.eq_ignore_ascii_case("Showrunner")
                || dept.eq_ignore_ascii_case("Directing");
            if !is_dir {
                continue;
            }
        }
        let Some(id) = entry.get("id").and_then(|v| v.as_i64()) else {
            continue;
        };
        let mt = match entry.get("media_type").and_then(|v| v.as_str()) {
            Some("movie") => CinemaMediaType::Movie,
            Some("tv") => CinemaMediaType::Tv,
            _ => continue,
        };
        if !seen.insert((mt, id)) {
            continue;
        }
        let title = entry
            .get("title")
            .or_else(|| entry.get("name"))
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_owned();
        if title.is_empty() {
            continue;
        }
        let poster_path = entry
            .get("poster_path")
            .and_then(|v| v.as_str())
            .map(str::to_owned);
        let backdrop_path = entry
            .get("backdrop_path")
            .and_then(|v| v.as_str())
            .map(str::to_owned);
        if poster_path.is_none() && backdrop_path.is_none() {
            continue;
        }
        let vote_average = entry
            .get("vote_average")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let vote_count = entry
            .get("vote_count")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let popularity = entry
            .get("popularity")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let release_year = entry
            .get("release_date")
            .or_else(|| entry.get("first_air_date"))
            .and_then(|v| v.as_str())
            .and_then(|d| d.get(..4))
            .and_then(|y| y.parse::<i32>().ok());
        let genre_ids = entry
            .get("genre_ids")
            .and_then(|a| a.as_array())
            .map(|g_arr| {
                g_arr
                    .iter()
                    .filter_map(|g| g.as_i64().map(|x| x as i32))
                    .collect()
            })
            .unwrap_or_default();
        let role_tag = if directing_only {
            entry
                .get("job")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
        } else {
            entry
                .get("character")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
        };
        let rank_score = popularity * 2.5 + vote_count.min(2000.0) * 0.08 + vote_average * 4.0;
        scored.push((
            rank_score,
            CinemaCatalogItem {
                tmdb_id: id,
                media_type: mt,
                title,
                overview: entry
                    .get("overview")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_owned(),
                poster_path,
                backdrop_path,
                release_year,
                vote_average,
                genre_ids,
                reason_tag: role_tag,
                titled_backdrop_url: None,
                logo_url: None,
                trailer_youtube_key: None,
            },
        ));
    }

    scored.sort_by(|a, b| b.0.total_cmp(&a.0));
    scored.into_iter().take(36).map(|(_, item)| item).collect()
}

fn parse_tmdb_list(json: &Value, forced_type: Option<CinemaMediaType>) -> Vec<CinemaCatalogItem> {
    let Some(results) = json.get("results").and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(results.len());
    for entry in results {
        let Some(id) = entry.get("id").and_then(|v| v.as_i64()) else {
            continue;
        };
        let mt = if let Some(ft) = forced_type {
            ft
        } else {
            match entry.get("media_type").and_then(|v| v.as_str()) {
                Some("movie") => CinemaMediaType::Movie,
                Some("tv") => CinemaMediaType::Tv,
                _ => continue,
            }
        };
        let title = entry
            .get("title")
            .or_else(|| entry.get("name"))
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_owned();
        if title.is_empty() {
            continue;
        }
        let overview = entry
            .get("overview")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_owned();
        let poster_path = entry
            .get("poster_path")
            .and_then(|v| v.as_str())
            .map(str::to_owned);
        let backdrop_path = entry
            .get("backdrop_path")
            .and_then(|v| v.as_str())
            .map(str::to_owned);
        let release_year = entry
            .get("release_date")
            .or_else(|| entry.get("first_air_date"))
            .and_then(|v| v.as_str())
            .and_then(|d| d.get(..4))
            .and_then(|y| y.parse::<i32>().ok());
        let vote_average = entry
            .get("vote_average")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let genre_ids = entry
            .get("genre_ids")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|g| g.as_i64().map(|x| x as i32))
                    .collect()
            })
            .unwrap_or_default();

        out.push(CinemaCatalogItem {
            tmdb_id: id,
            media_type: mt,
            title,
            overview,
            poster_path,
            backdrop_path,
            release_year,
            vote_average,
            genre_ids,
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Live end-to-end verification against REAL OpenSubtitles `tt1942683` (*The Amazing World of Gumball*)
    /// and REAL TMDB Episode Groups (`Max (US)`). Run with `cargo test -p savero-backend -- --ignored gumball`.
    #[tokio::test]
    #[ignore = "live network verification against OpenSubtitles v3 and TMDB"]
    async fn live_gumball_cross_episode_scanner_and_episode_groups() {
        let cfg = AppConfig::load();
        let client = TmdbCinemaClient::new(&cfg);

        // 1. Live Cross-Episode Whisper Discovery for Gumball S1:E1 (video plays "The Responsible" 23:27)
        let gumball_s1e1 = CinemaPlaybackItem {
            media_type: CinemaMediaType::Tv,
            tmdb_id: Some(37606),
            imdb_id: Some("tt1942683".to_owned()),
            mal_id: None,
            title: "The Amazing World of Gumball".to_owned(),
            poster_path: None,
            backdrop_path: None,
            overview: None,
            season: 1,
            episode: 1,
            total_seasons: Some(6),
            total_episodes: Some(36),
            anime_audio: None,
            start_at_seconds: 0.0,
        };
        let whisper_en = "No! It seems I can't put them on. I'm afraid we can't go to the parent's evening. Ready to go.";
        let matched = client
            .scan_season_subtitles_for_transcript(&gumball_s1e1, 36, 1407.0, 32.0, whisper_en)
            .await;
        assert!(
            matched.is_some(),
            "expected live cross-episode match for Gumball S1:E1"
        );
        if let Some(hit) = matched {
            assert_eq!(
                hit.source_episode, 3,
                "Gumball S1:E1 (The Responsible) should auto-match OpenSubtitles S1:E3 IND, got Ep {} ({})",
                hit.source_episode, hit.track.label
            );
            assert!(hit.is_indonesian, "expected native Indonesian match");
            assert!(hit.score >= 0.45, "score too low: {}", hit.score);
            assert!(
                hit.estimated_offset_sec.abs() <= 8.0,
                "unexpected offset: {}",
                hit.estimated_offset_sec
            );
        }

        // 2. Live TMDB Episode Groups parsing if TMDB key is configured
        if cfg.is_tmdb_configured() {
            let det_res = client.fetch_title_detail(CinemaMediaType::Tv, 37606).await;
            assert!(det_res.is_ok(), "tmdb detail failed for Gumball 37606");
            if let Ok((det, _)) = det_res {
                assert!(
                    !det.episode_groups.is_empty(),
                    "Gumball should expose TMDB episode groups"
                );
                if let Some(max_grp) = det
                    .episode_groups
                    .iter()
                    .find(|g| g.name.contains("Max (US)"))
                {
                    let seasons_res = client.fetch_episode_group_seasons(&max_grp.id).await;
                    assert!(seasons_res.is_ok(), "max group seasons fetch failed");
                    if let Ok(seasons) = seasons_res {
                        assert!(!seasons.is_empty(), "expected seasons in Max (US) group");
                        if let Some(s1) = seasons.first() {
                            assert_eq!(s1.2[0].name, "The Responsible");
                            assert_eq!(s1.2[1].name, "The DVD");
                        }
                    }
                }
            }
        }
    }
}
