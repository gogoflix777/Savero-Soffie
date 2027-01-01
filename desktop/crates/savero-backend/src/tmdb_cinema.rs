//! Pure Rust TMDB v3/v4 Cinema Catalog, Titled Backdrop & PNG Logo Cache,
//! Concurrent Streaming Provider Latency Prober, and OpenSubtitles v3/v2 Auto-Subtitle Cascade.

use crate::error::{BackendError, BackendResult};
use crate::storage;
use futures_util::future::join_all;
use reqwest::Client;
use savero_core::config::AppConfig;
use savero_core::embed_providers::provider_origin_url;
use savero_core::media_segments::{
    MediaSegment, MediaSkipSegments, parse_animeskip_transitions, parse_aniskip_json,
    parse_theintrodb_json,
};
use savero_core::models::{
    CINEMA_PLATFORMS, CinemaCardArtwork, CinemaCastMember, CinemaCatalogItem,
    CinemaDiscoverFilters, CinemaDiscoverMediaFilter, CinemaDiscoverPage, CinemaDiscoverSort,
    CinemaEpisodeGroupSummary, CinemaEpisodeItem, CinemaMediaType, CinemaMultiSearchResult,
    CinemaOrgDetail, CinemaOrgRef, CinemaPersonDetail, CinemaPersonRef, CinemaPlaybackItem,
    CinemaSearchPerson, CinemaTitleDetail, EmbedProviderId, ProviderHealth, TmdbUserReview,
    resolve_tmdb_image,
};
use savero_core::recommendation::CinemaMoodPreset;
use savero_core::seasonal::SeasonalThemeKind;
use savero_core::subtitles::{
    CinemaExternalSubtitleTrack, CinemaSubtitleCue, auto_sync_full_timelines,
    build_cross_episode_scan_order, canonical_language_name, count_speech_units,
    extract_segment_keywords, match_transcript_to_cues_with_offset,
    normalize_non_overlapping_cues, parse_subtitles, score_cues_against_segment_keywords,
    score_subtitle_episode_match, split_paired_track_into_halves, stitch_paired_segment_subtitles,
    subtitle_covers_full_paired_duration,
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

#[derive(Debug, Deserialize)]
struct VidFastSubResponse {
    results: Option<Vec<VidFastSubEntry>>,
}

#[derive(Debug, Deserialize)]
struct VidFastSubEntry {
    id: Option<String>,
    url: Option<String>,
    language: Option<String>,
    display: Option<String>,
    #[serde(rename = "fileName")]
    file_name: Option<String>,
    #[serde(rename = "downloadCount")]
    download_count: Option<u64>,
    #[serde(rename = "isHearingImpaired")]
    is_hearing_impaired: Option<bool>,
}

type SeasonEpisodesCache = Arc<RwLock<HashMap<(i64, i32), Vec<CinemaEpisodeItem>>>>;
type EpisodeGroupSeasons = Vec<(i32, String, Vec<CinemaEpisodeItem>)>;
type EpisodeGroupCache = Arc<RwLock<HashMap<String, EpisodeGroupSeasons>>>;
type CollectionCache = Arc<RwLock<HashMap<i64, Vec<CinemaCatalogItem>>>>;
type ExternalSubsCache = Arc<RwLock<HashMap<String, Vec<CinemaExternalSubtitleTrack>>>>;

/// Result of resolving & content-verifying a 2-in-1 paired episode's subtitles across both halves.
#[derive(Debug, Clone, Default)]
pub struct PairedSubtitleResolution {
    pub tracks: Vec<CinemaExternalSubtitleTrack>,
    pub selected_id: Option<String>,
    pub stitched_cues: Vec<CinemaSubtitleCue>,
    /// 0-based Indonesian/target cues for Segmen 1 (ready for independent Anchor 1 AI Sync)
    pub seg1_cues: Vec<CinemaSubtitleCue>,
    /// 0-based Indonesian/target cues for Segmen 2 (ready for independent Anchor 2 AI Sync)
    pub seg2_cues: Vec<CinemaSubtitleCue>,
    pub is_indonesian: bool,
}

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
            artwork_cache: Arc::new(RwLock::new(storage::load_card_artworks_cache())),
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
        self.fetch_trending_page(media_type, 1).await
    }

    pub async fn fetch_trending_page(
        &self,
        media_type: CinemaMediaType,
        page: u32,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        let p = page.max(1).to_string();
        let path = match media_type {
            CinemaMediaType::Movie => "trending/movie/week",
            CinemaMediaType::Tv => "trending/tv/week",
            CinemaMediaType::Anime => return self.fetch_popular_anime_page(page).await,
        };
        let json = self.get_tmdb(path, &[("page", &p)]).await?;
        Ok(parse_tmdb_list(&json, Some(media_type)))
    }

    pub async fn fetch_popular_anime(&self) -> BackendResult<Vec<CinemaCatalogItem>> {
        self.fetch_popular_anime_page(1).await
    }

    pub async fn fetch_popular_anime_page(
        &self,
        page: u32,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        let p = page.max(1).to_string();
        let json = self
            .get_tmdb(
                "discover/tv",
                &[
                    ("with_genres", "16"),
                    ("with_original_language", "ja"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p),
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

    /// Fetches authentic, distinct, paginated catalog items for each platform hub tab:
    /// - Uses TMDB `with_networks` for TV Originals (Netflix 213, Prime 1024, Disney+ 2739,
    ///   Apple TV+ 2552, Max/HBO 49|3186) so syndication titles never bleed across platforms!
    /// - Uses rich flatrate movie catalogs (fixing Disney+ ID region returning only 1 item!).
    /// - Keeps Crunchyroll 100% Japanese Anime and Viu 100% Asian drama/cinema (excluding Anime
    ///   so Detective Conan never leaks into Viu!).
    pub async fn discover_platform_page(
        &self,
        platform_id: &str,
        media_filter: Option<CinemaMediaType>,
        page: u32,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        let p_str = page.max(1).to_string();

        let fetch_tv = || async {
            let (params, out_mt): (Vec<(&str, &str)>, CinemaMediaType) = match platform_id {
                "netflix" => (
                    vec![
                        ("with_networks", "213"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Tv,
                ),
                "prime" => (
                    vec![
                        ("with_networks", "1024"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Tv,
                ),
                "disney" => (
                    vec![
                        ("with_networks", "2739"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Tv,
                ),
                "appletv" => (
                    vec![
                        ("with_networks", "2552"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Tv,
                ),
                "max" => (
                    vec![
                        ("with_networks", "49|3186"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Tv,
                ),
                "crunchyroll" => (
                    vec![
                        ("with_genres", "16"),
                        ("with_original_language", "ja"),
                        ("with_watch_providers", "283"),
                        ("watch_region", "US"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Anime,
                ),
                "viu" => (
                    vec![
                        ("with_watch_providers", "158"),
                        ("watch_region", "ID"),
                        ("without_genres", "16"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Tv,
                ),
                _ => (
                    vec![
                        ("with_networks", "213"),
                        ("sort_by", "popularity.desc"),
                        ("page", &p_str),
                    ],
                    CinemaMediaType::Tv,
                ),
            };
            let mut list = self
                .get_tmdb("discover/tv", &params)
                .await
                .map(|j| parse_tmdb_list(&j, Some(out_mt)))
                .unwrap_or_default();
            if platform_id == "crunchyroll"
                && list.len() < 8
                && let Ok(fb) = self
                    .get_tmdb(
                        "discover/tv",
                        &[
                            ("with_genres", "16"),
                            ("with_original_language", "ja"),
                            ("sort_by", "popularity.desc"),
                            ("page", &p_str),
                        ],
                    )
                    .await
            {
                for it in parse_tmdb_list(&fb, Some(CinemaMediaType::Anime)) {
                    if !list.iter().any(|x| x.tmdb_id == it.tmdb_id) {
                        list.push(it);
                    }
                }
            } else if platform_id == "viu"
                && list.len() < 8
                && let Ok(fb) = self
                    .get_tmdb(
                        "discover/tv",
                        &[
                            ("with_original_language", "ko"),
                            ("without_genres", "16"),
                            ("sort_by", "popularity.desc"),
                            ("page", &p_str),
                        ],
                    )
                    .await
            {
                for it in parse_tmdb_list(&fb, Some(CinemaMediaType::Tv)) {
                    if !list.iter().any(|x| x.tmdb_id == it.tmdb_id) {
                        list.push(it);
                    }
                }
            }
            list
        };

        let fetch_movie = || async {
            let params: Vec<(&str, &str)> = match platform_id {
                "netflix" => vec![
                    ("with_watch_providers", "8"),
                    ("watch_region", "US"),
                    ("with_watch_monetization_types", "flatrate"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
                "prime" => vec![
                    ("with_watch_providers", "9|119"),
                    ("watch_region", "US"),
                    ("with_watch_monetization_types", "flatrate"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
                "disney" => vec![
                    ("with_watch_providers", "337"),
                    ("watch_region", "US"),
                    ("with_watch_monetization_types", "flatrate"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
                "appletv" => vec![
                    ("with_watch_providers", "350"),
                    ("watch_region", "US"),
                    ("with_watch_monetization_types", "flatrate"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
                "max" => vec![
                    ("with_watch_providers", "1899"),
                    ("watch_region", "US"),
                    ("with_watch_monetization_types", "flatrate"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
                "crunchyroll" => vec![
                    ("with_genres", "16"),
                    ("with_original_language", "ja"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
                "viu" => vec![
                    ("with_watch_providers", "158"),
                    ("watch_region", "ID"),
                    ("without_genres", "16"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
                _ => vec![
                    ("with_watch_providers", "8"),
                    ("watch_region", "US"),
                    ("with_watch_monetization_types", "flatrate"),
                    ("sort_by", "popularity.desc"),
                    ("page", &p_str),
                ],
            };
            let mut list = self
                .get_tmdb("discover/movie", &params)
                .await
                .map(|j| parse_tmdb_list(&j, Some(CinemaMediaType::Movie)))
                .unwrap_or_default();
            if platform_id == "viu"
                && list.len() < 8
                && let Ok(fb) = self
                    .get_tmdb(
                        "discover/movie",
                        &[
                            ("with_original_language", "ko"),
                            ("without_genres", "16"),
                            ("sort_by", "popularity.desc"),
                            ("page", &p_str),
                        ],
                    )
                    .await
            {
                for it in parse_tmdb_list(&fb, Some(CinemaMediaType::Movie)) {
                    if !list.iter().any(|x| x.tmdb_id == it.tmdb_id) {
                        list.push(it);
                    }
                }
            }
            list
        };

        let result = match media_filter {
            Some(CinemaMediaType::Movie) => fetch_movie().await,
            Some(CinemaMediaType::Tv | CinemaMediaType::Anime) => fetch_tv().await,
            None => {
                let (tv, mv) = tokio::join!(fetch_tv(), fetch_movie());
                let mut mixed = Vec::with_capacity(20);
                let max_n = tv.len().max(mv.len()).min(10);
                for idx in 0..max_n {
                    if let Some(t) = tv.get(idx)
                        && !mixed.iter().any(|x: &CinemaCatalogItem| {
                            x.tmdb_id == t.tmdb_id && x.media_type == t.media_type
                        })
                    {
                        mixed.push(t.clone());
                    }
                    if let Some(m) = mv.get(idx)
                        && !mixed.iter().any(|x: &CinemaCatalogItem| {
                            x.tmdb_id == m.tmdb_id && x.media_type == m.media_type
                        })
                    {
                        mixed.push(m.clone());
                    }
                }
                mixed
            }
        };
        Ok(result)
    }

    /// Unified Fase 3 Discover Split-View query supporting `All`, `Movie`, `Tv`, and `Anime`
    /// with sort, genre, release year, origin country, streaming platform (`CINEMA_PLATFORMS`),
    /// minimum rating, and full TMDB pagination (`total_pages`, `total_results`).
    pub async fn discover_filtered(
        &self,
        filters: &CinemaDiscoverFilters,
        page: u32,
    ) -> BackendResult<CinemaDiscoverPage> {
        let safe_page = page.max(1);
        match filters.media {
            CinemaDiscoverMediaFilter::Movie => {
                let owned = build_discover_params(filters, "movie", false, safe_page);
                let refs: Vec<(&str, &str)> = owned
                    .iter()
                    .map(|(k, v)| (k.as_str(), v.as_str()))
                    .collect();
                let json = self.get_tmdb("discover/movie", &refs).await?;
                Ok(parse_tmdb_discover_page(
                    &json,
                    CinemaMediaType::Movie,
                    safe_page,
                ))
            }
            CinemaDiscoverMediaFilter::Tv => {
                let owned = build_discover_params(filters, "tv", false, safe_page);
                let refs: Vec<(&str, &str)> = owned
                    .iter()
                    .map(|(k, v)| (k.as_str(), v.as_str()))
                    .collect();
                let json = self.get_tmdb("discover/tv", &refs).await?;
                Ok(parse_tmdb_discover_page(
                    &json,
                    CinemaMediaType::Tv,
                    safe_page,
                ))
            }
            CinemaDiscoverMediaFilter::Anime => {
                let owned = build_discover_params(filters, "tv", true, safe_page);
                let refs: Vec<(&str, &str)> = owned
                    .iter()
                    .map(|(k, v)| (k.as_str(), v.as_str()))
                    .collect();
                let json = self.get_tmdb("discover/tv", &refs).await?;
                Ok(parse_tmdb_discover_page(
                    &json,
                    CinemaMediaType::Anime,
                    safe_page,
                ))
            }
            CinemaDiscoverMediaFilter::All => {
                let mv_owned = build_discover_params(filters, "movie", false, safe_page);
                let tv_owned = build_discover_params(filters, "tv", false, safe_page);
                let mv_refs: Vec<(&str, &str)> = mv_owned
                    .iter()
                    .map(|(k, v)| (k.as_str(), v.as_str()))
                    .collect();
                let tv_refs: Vec<(&str, &str)> = tv_owned
                    .iter()
                    .map(|(k, v)| (k.as_str(), v.as_str()))
                    .collect();
                let (mv_res, tv_res) = tokio::join!(
                    self.get_tmdb("discover/movie", &mv_refs),
                    self.get_tmdb("discover/tv", &tv_refs),
                );
                match (mv_res, tv_res) {
                    (Ok(mv_json), Ok(tv_json)) => {
                        let mv_page =
                            parse_tmdb_discover_page(&mv_json, CinemaMediaType::Movie, safe_page);
                        let tv_page =
                            parse_tmdb_discover_page(&tv_json, CinemaMediaType::Tv, safe_page);
                        Ok(interleave_discover_pages(mv_page, tv_page, safe_page))
                    }
                    (Ok(mv_json), Err(_)) => Ok(parse_tmdb_discover_page(
                        &mv_json,
                        CinemaMediaType::Movie,
                        safe_page,
                    )),
                    (Err(_), Ok(tv_json)) => Ok(parse_tmdb_discover_page(
                        &tv_json,
                        CinemaMediaType::Tv,
                        safe_page,
                    )),
                    (Err(e), Err(_)) => Err(e),
                }
            }
        }
    }

    /// Fetches personalized TMDB recommendations for a recently watched title
    /// ("Karena kalian baru nonton [Judul]").
    pub async fn fetch_recommendations_for(
        &self,
        media_type: CinemaMediaType,
        tmdb_id: i64,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        self.fetch_recommendations_for_page(media_type, tmdb_id, 1)
            .await
    }

    pub async fn fetch_recommendations_for_page(
        &self,
        media_type: CinemaMediaType,
        tmdb_id: i64,
        page: u32,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        if tmdb_id <= 0 {
            return Ok(Vec::new());
        }
        let kind = if media_type == CinemaMediaType::Movie {
            "movie"
        } else {
            "tv"
        };
        let p = page.max(1).to_string();
        let json = self
            .get_tmdb(
                &format!("{kind}/{tmdb_id}/recommendations"),
                &[("page", &p)],
            )
            .await?;
        let mut items = parse_tmdb_list(&json, Some(media_type));
        if items.is_empty()
            && page == 1
            && let Ok(sim_json) = self
                .get_tmdb(&format!("{kind}/{tmdb_id}/similar"), &[("page", &p)])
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
        self.discover_by_mood_page(mood, media_filter, 1).await
    }

    pub async fn discover_by_mood_page(
        &self,
        mood: CinemaMoodPreset,
        media_filter: Option<CinemaMediaType>,
        page: u32,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        let p = page.max(1).to_string();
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
                            ("page", &p),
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
                            ("page", &p),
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
                            ("page", &p),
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
                    ("page", &p),
                ];
                let tv_params = [
                    ("with_genres", mood.tmdb_tv_discover_genres()),
                    ("sort_by", "popularity.desc"),
                    ("vote_count.gte", "100"),
                    ("vote_average.gte", "7.0"),
                    ("page", &p),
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
        self.fetch_seasonal_catalog_page(season, 1).await
    }

    pub async fn fetch_seasonal_catalog_page(
        &self,
        season: SeasonalThemeKind,
        page: u32,
    ) -> BackendResult<Vec<CinemaCatalogItem>> {
        if season == SeasonalThemeKind::None {
            return Ok(Vec::new());
        }
        let p = page.max(1).to_string();
        let mut mv_params: Vec<(&str, &str)> = vec![
            ("sort_by", "popularity.desc"),
            ("vote_count.gte", "50"),
            ("vote_average.gte", "6.2"),
            ("page", &p),
        ];
        let mut tv_params: Vec<(&str, &str)> = vec![
            ("sort_by", "popularity.desc"),
            ("vote_count.gte", "35"),
            ("vote_average.gte", "6.4"),
            ("page", &p),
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
        if page == 1 && mixed.len() < 4 && season.tmdb_keyword_id().is_some() {
            let fallback_params = [
                ("with_genres", season.tmdb_genre_fallback()),
                ("sort_by", "popularity.desc"),
                ("vote_count.gte", "100"),
                ("vote_average.gte", "6.8"),
                ("page", &p),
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
                quality_label: None,
                latest_season: None,
                latest_episode: None,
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
                                quality_label: None,
                                latest_season: None,
                                latest_episode: None,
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

    /// Concurrently enriches a batch of catalog cards with TMDB titled backdrops, PNG logos & trailers,
    /// returning cached entries in 0ms and persisting any newly fetched entries to local 72h disk cache.
    /// Uses bounded concurrency (10 in-flight requests) and a hard per-item timeout so a single slow
    /// TMDB edge request NEVER stalls the entire Cinema Home for 35 seconds!
    pub async fn enrich_catalog_artworks(
        &self,
        items: &[CinemaCatalogItem],
        max_items: usize,
    ) -> HashMap<(CinemaMediaType, i64), CinemaCardArtwork> {
        self.enrich_catalog_artworks_budgeted(items, max_items, 4500)
            .await
    }

    /// Same as [`Self::enrich_catalog_artworks`], with an explicit per-item timeout budget (ms).
    /// Used by Wave 1 above-the-fold boot hydration (`3200ms` cap) for guaranteed fast first paint.
    pub async fn enrich_catalog_artworks_budgeted(
        &self,
        items: &[CinemaCatalogItem],
        max_items: usize,
        per_item_timeout_ms: u64,
    ) -> HashMap<(CinemaMediaType, i64), CinemaCardArtwork> {
        let mut unique = Vec::new();
        let mut seen = HashSet::new();
        for item in items.iter().take(max_items) {
            if item.tmdb_id > 0 && seen.insert((item.media_type, item.tmdb_id)) {
                unique.push((item.media_type, item.tmdb_id));
            }
        }
        let mut map = HashMap::with_capacity(unique.len());
        let mut missing = Vec::new();
        {
            let guard = self.artwork_cache.read().await;
            for key in unique {
                if let Some(hit) = guard.get(&key).cloned() {
                    map.insert(key, hit);
                } else {
                    missing.push(key);
                }
            }
        }
        if !missing.is_empty() {
            let sem = Arc::new(Semaphore::new(10));
            let budget = std::time::Duration::from_millis(per_item_timeout_ms.clamp(1200, 12_000));
            let futs = missing.into_iter().map(|(mt, id)| {
                let sem_c = Arc::clone(&sem);
                async move {
                    let _permit = sem_c.acquire().await.ok()?;
                    let art = tokio::time::timeout(budget, self.fetch_card_artwork(mt, id))
                        .await
                        .ok()
                        .flatten();
                    Some(((mt, id), art))
                }
            });
            let results = join_all(futs).await;
            let mut fetched_any = false;
            for entry in results.into_iter().flatten() {
                if let (k, Some(art)) = entry {
                    map.insert(k, art);
                    fetched_any = true;
                }
            }
            if fetched_any {
                let snap = self.artwork_cache.read().await.clone();
                tokio::task::spawn_blocking(move || {
                    storage::save_card_artworks_cache(&snap);
                });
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
            "credits,videos,external_ids,recommendations,similar,images,release_dates,watch/providers,reviews"
        } else {
            "credits,videos,external_ids,recommendations,similar,images,content_ratings,episode_groups,reviews"
        };
        let fallback_append = if fallback_kind == "movie" {
            "credits,videos,external_ids,recommendations,similar,images,release_dates,watch/providers,reviews"
        } else {
            "credits,videos,external_ids,recommendations,similar,images,content_ratings,episode_groups,reviews"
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
        let genre_ids: Vec<i32> = json
            .get("genres")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|g| g.get("id").and_then(Value::as_i64).map(|id| id as i32))
                    .collect()
            })
            .unwrap_or_default();
        let origin_countries = extract_origin_countries(&json, resolved_type);
        let tmdb_reviews = parse_tmdb_reviews(&json);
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

        let (has_digital_release, likely_cam, quality_label) =
            if resolved_type == CinemaMediaType::Movie {
                let today_ymd = (chrono::Utc::now() + chrono::Duration::hours(7))
                    .format("%Y-%m-%d")
                    .to_string();
                let (has_theatrical, has_digital_date, has_digital_prov) =
                    detect_movie_digital_availability(&json, &today_ymd);
                let is_digital = has_digital_date || has_digital_prov;
                // Only flag likely_cam from TMDB alone if the film is a recent (>= 2025) theatrical-only release
                let is_recent_theatrical_only =
                    has_theatrical && !is_digital && release_year.is_some_and(|y| y >= 2025);
                let q = if is_recent_theatrical_only {
                    Some("Kemungkinan CAM".to_owned())
                } else if is_digital {
                    Some("HD".to_owned())
                } else {
                    None
                };
                (Some(is_digital), is_recent_theatrical_only, q)
            } else {
                (None, false, None)
            };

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
                has_digital_release,
                likely_cam,
                quality_label,
                origin_countries,
                genre_ids,
                tmdb_reviews,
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
                                let air_date = e
                                    .get("air_date")
                                    .and_then(|v| v.as_str())
                                    .map(str::trim)
                                    .filter(|s| !s.is_empty())
                                    .map(str::to_owned);
                                let tmdb_ep_num = e
                                    .get("episode_number")
                                    .and_then(|v| v.as_i64())
                                    .map(|n| n as i32);
                                Some(CinemaEpisodeItem {
                                    id,
                                    season_number: next_season_num,
                                    episode_number: ep_num,
                                    name,
                                    overview,
                                    still_url,
                                    runtime,
                                    air_date,
                                    tmdb_episode_number: tmdb_ep_num,
                                    paired_second_title: None,
                                    paired_second_overview: None,
                                    paired_second_still_url: None,
                                    paired_second_tmdb_ep: None,
                                    paired_split_ratio: None,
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
                        let ep_num = e.get("episode_number")?.as_i64()? as i32;
                        Some(CinemaEpisodeItem {
                            id: e.get("id")?.as_i64()?,
                            season_number: e
                                .get("season_number")
                                .and_then(|v| v.as_i64())
                                .unwrap_or(i64::from(season_number))
                                as i32,
                            episode_number: ep_num,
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
                            air_date: e
                                .get("air_date")
                                .and_then(|v| v.as_str())
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                                .map(str::to_owned),
                            tmdb_episode_number: Some(ep_num),
                            paired_second_title: None,
                            paired_second_overview: None,
                            paired_second_still_url: None,
                            paired_second_tmdb_ep: None,
                            paired_split_ratio: None,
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

    /// Fetches the HD (`w780`) 16:9 episode still backdrop & episode name for a specific
    /// `(tmdb_id, season, episode)` — used by the Continue Watching shelf so series cards
    /// display the exact scene backdrop of the episode being watched.
    pub async fn fetch_episode_still(
        &self,
        tmdb_id: i64,
        season_number: i32,
        episode_number: i32,
    ) -> Option<(String, Option<String>)> {
        if tmdb_id <= 0 {
            return None;
        }
        let s = season_number.max(1);
        let e = episode_number.max(1);

        // Reuse in-memory season cache when already hydrated (upgrading w300 -> w780 cleanly!)
        if let Some(cached_eps) = self
            .season_episodes_cache
            .read()
            .await
            .get(&(tmdb_id, s))
            .cloned()
            && let Some(ep) = cached_eps.iter().find(|x| x.episode_number == e)
            && let Some(ref still) = ep.still_url
            && !still.is_empty()
        {
            let hd_still = still.replace("/t/p/w300/", "/t/p/w780/");
            let ep_name = (!ep.name.trim().is_empty() && !ep.name.eq_ignore_ascii_case("episode"))
                .then(|| ep.name.clone());
            return Some((hd_still, ep_name));
        }

        let json = self
            .get_tmdb(&format!("tv/{tmdb_id}/season/{s}/episode/{e}"), &[])
            .await
            .ok()?;
        let still_url = resolve_tmdb_image(
            json.get("still_path").and_then(|v| v.as_str()),
            "w780",
        )?;
        let ep_name = json
            .get("name")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|n| !n.is_empty() && !n.eq_ignore_ascii_case("episode"))
            .map(str::to_owned);
        Some((still_url, ep_name))
    }

    /// Concurrently fetches HD (`w780`) episode stills + episode names for a batch of
    /// `(tmdb_id, season, episode)` tuples (bounded concurrency + per-item 3.2s timeout).
    pub async fn fetch_episode_stills_batch(
        &self,
        keys: &[(i64, i32, i32)],
    ) -> HashMap<(i64, i32, i32), (String, Option<String>)> {
        if keys.is_empty() {
            return HashMap::new();
        }
        let sem = Arc::new(Semaphore::new(6));
        let budget = std::time::Duration::from_millis(3200);
        let futs = keys.iter().copied().map(|(tid, s, e)| {
            let sem_c = Arc::clone(&sem);
            async move {
                let _permit = sem_c.acquire().await.ok()?;
                let hit = tokio::time::timeout(budget, self.fetch_episode_still(tid, s, e))
                    .await
                    .ok()
                    .flatten()?;
                Some(((tid, s, e), hit))
            }
        });
        join_all(futs).await.into_iter().flatten().collect()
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

    /// **Content-Verified Paired 2-in-1 Subtitle Resolver & Stitcher** for ~23m double-segment
    /// cartoon streams (e.g. Gumball S1:E1 = `The Responsible / The DVD`, S1:E2 = `The Third / The Debt`):
    /// 1. Queries OpenSubtitles across paired slot `k`, canonical Segmen 1 (`seg1_ep`), canonical
    ///    Segmen 2 (`seg2_ep`), and immediate adjacent slots in parallel (handles regional pairing
    ///    mismatches like Netflix/CN-Asia vs Max (US)!).
    /// 2. NEVER blindly accepts a 22m file just by duration — verifies BOTH halves against each
    ///    segment's TMDB title + overview keywords (in both EN and translated ID).
    /// 3. Splits mismatched regional 22m files cleanly at the inter-segment gap so e.g. native
    ///    Indonesian Half 1 (*The Responsible* from E3, or *The Third* from E2) and native
    ///    Indonesian Half 2 (*The Debt* from E1) can be cherry-picked into the exact right halves,
    ///    with clean mixed-case English -> Indonesian auto-translation for any missing half!
    pub async fn fetch_paired_episode_subtitles(
        &self,
        item: &CinemaPlaybackItem,
        paired_ep: &CinemaEpisodeItem,
        pref_lang: &str,
        actual_duration_sec: f64,
    ) -> PairedSubtitleResolution {
        let seg1_title = paired_ep.primary_segment_title().to_owned();
        let seg1_overview = paired_ep.primary_segment_overview().to_owned();
        let seg2_title = paired_ep.paired_second_title.clone().unwrap_or_default();
        let seg2_overview = paired_ep.paired_second_overview.clone().unwrap_or_default();
        let seg1_ep = paired_ep.canonical_first_tmdb_ep();
        let seg2_ep = paired_ep
            .paired_second_tmdb_ep
            .unwrap_or(seg1_ep + 1)
            .max(1);
        let slot_k = paired_ep.episode_number.max(1);
        let want_id = pref_lang.eq_ignore_ascii_case("id");

        // Build compact, deduplicated slot probe list (max 5 slots in parallel)
        let mut probe_slots: Vec<i32> = Vec::with_capacity(6);
        let mut push_slot = |s: i32| {
            if s >= 1 && !probe_slots.contains(&s) && probe_slots.len() < 5 {
                probe_slots.push(s);
            }
        };
        push_slot(slot_k);
        push_slot(seg1_ep);
        push_slot(seg2_ep);
        push_slot(seg1_ep + 1);
        if slot_k > 1 {
            push_slot(slot_k - 1);
        } else {
            push_slot(slot_k + 2);
        }

        let combined_hint = if seg2_title.is_empty() {
            seg1_title.clone()
        } else {
            format!("{seg1_title} {seg2_title}")
        };

        // Run slot metadata fetches + separate title/overview ID translations IN PARALLEL (~250ms total)
        let slot_futs = probe_slots.iter().copied().map(|s| {
            let hint = combined_hint.clone();
            async move {
                (
                    s,
                    self.fetch_external_subtitles_for_slot(item, Some(s), Some(&hint))
                        .await,
                )
            }
        });
        let (slot_results, seg1_t_id, seg1_o_id, seg2_t_id, seg2_o_id) = tokio::join!(
            join_all(slot_futs),
            async {
                if want_id && !seg1_title.trim().is_empty() {
                    self.translate_short_text_to_id(&seg1_title).await
                } else {
                    None
                }
            },
            async {
                if want_id && !seg1_overview.trim().is_empty() {
                    self.translate_short_text_to_id(&seg1_overview).await
                } else {
                    None
                }
            },
            async {
                if want_id && !seg2_title.trim().is_empty() {
                    self.translate_short_text_to_id(&seg2_title).await
                } else {
                    None
                }
            },
            async {
                if want_id && !seg2_overview.trim().is_empty() {
                    self.translate_short_text_to_id(&seg2_overview).await
                } else {
                    None
                }
            }
        );

        let seg1_id_title = seg1_t_id.unwrap_or_default();
        let seg1_id_body = seg1_o_id.unwrap_or_default();
        let seg2_id_title = seg2_t_id.unwrap_or_default();
        let seg2_id_body = seg2_o_id.unwrap_or_default();
        let seg1_title_both = format!("{seg1_title} {seg1_id_title}");
        let seg2_title_both = format!("{seg2_title} {seg2_id_title}");
        let other_for_1 = format!("{seg2_title} {seg2_overview} {seg2_id_title} {seg2_id_body}");
        let other_for_2 = format!("{seg1_title} {seg1_overview} {seg1_id_title} {seg1_id_body}");
        let (t1_kw, b1_kw) = extract_segment_keywords(
            &item.title,
            &seg1_title_both,
            &seg1_overview,
            &seg1_id_body,
            &other_for_1,
        );
        let (t2_kw, b2_kw) = extract_segment_keywords(
            &item.title,
            &seg2_title_both,
            &seg2_overview,
            &seg2_id_body,
            &other_for_2,
        );

        let mut merged: Vec<CinemaExternalSubtitleTrack> = Vec::new();
        let mut seen_urls = HashSet::new();
        for (_, list) in &slot_results {
            for t in list {
                if seen_urls.insert(t.url.clone()) {
                    merged.push(t.clone());
                }
            }
        }

        // Download ID + EN candidate tracks concurrently (capped at 12 files, semaphore = 6)
        let mut download_candidates: Vec<CinemaExternalSubtitleTrack> = Vec::new();
        let mut dl_seen = HashSet::new();
        for lang_pass in ["id", "en"] {
            for (_, list) in &slot_results {
                let mut taken_here = 0usize;
                for t in list {
                    if t.language_code.eq_ignore_ascii_case(lang_pass)
                        && !t.url.is_empty()
                        && dl_seen.insert(t.url.clone())
                    {
                        download_candidates.push(t.clone());
                        taken_here += 1;
                        if taken_here >= 2 || download_candidates.len() >= 12 {
                            break;
                        }
                    }
                }
            }
        }

        let sem = Arc::new(Semaphore::new(6));
        let dl_futs = download_candidates.into_iter().map(|tr| {
            let sem = sem.clone();
            async move {
                let _permit = sem.acquire_owned().await.ok()?;
                let raw = self.download_subtitle_cues(&tr.url).await;
                let clean = normalize_non_overlapping_cues(&raw);
                (!clean.is_empty()).then_some((tr, clean))
            }
        });
        let downloaded: Vec<(CinemaExternalSubtitleTrack, Vec<CinemaSubtitleCue>)> =
            join_all(dl_futs).await.into_iter().flatten().collect();

        struct SegCandidate {
            is_id: bool,
            cues: Vec<CinemaSubtitleCue>,
            clean_case_bonus: usize,
        }

        let compute_case_bonus = |cues: &[CinemaSubtitleCue]| -> usize {
            let mut upper = 0usize;
            let mut alpha = 0usize;
            let mut sdh = 0usize;
            for c in cues.iter().take(40) {
                if c.text.contains(">>") || c.text.contains('[') {
                    sdh += 1;
                }
                for ch in c.text.chars() {
                    if ch.is_ascii_alphabetic() {
                        alpha += 1;
                        if ch.is_ascii_uppercase() {
                            upper += 1;
                        }
                    }
                }
            }
            if alpha > 20 && (upper * 100 / alpha) > 65 {
                0 // ALL-CAPS closed captioning rip
            } else if sdh >= 8 {
                6 // Mixed-case SDH
            } else {
                16 // Clean mixed-case dialogue subtitle
            }
        };

        struct FullPairCandidate {
            rank: usize,
            track: CinemaExternalSubtitleTrack,
            full_cues: Vec<CinemaSubtitleCue>,
            seg1_cues: Vec<CinemaSubtitleCue>,
            seg2_cues: Vec<CinemaSubtitleCue>,
        }

        let mut seg_pool: Vec<SegCandidate> = Vec::new();
        let mut verified_full_pair: Option<FullPairCandidate> = None;

        for (tr, cues) in downloaded {
            let is_id = tr.language_code.eq_ignore_ascii_case("id");
            let case_bonus = compute_case_bonus(&cues);
            if subtitle_covers_full_paired_duration(&cues, actual_duration_sec) {
                let (h1, h2) = split_paired_track_into_halves(&cues);
                let (w1, d1, th1) = score_cues_against_segment_keywords(&h1, &t1_kw, &b1_kw);
                let (w2, d2, th2) = score_cues_against_segment_keywords(&h2, &t2_kw, &b2_kw);
                // ONLY accept a full 22m file directly when BOTH halves strongly match their own segment!
                let strong1 = w1 >= 8 && (th1 >= 1 || d1 >= 3);
                let strong2 = w2 >= 8 && (th2 >= 1 || d2 >= 3);
                if strong1 && strong2 {
                    let rank = (if is_id == want_id { 60 } else { 0 }) + w1 + w2 + case_bonus;
                    if verified_full_pair.as_ref().is_none_or(|p| rank > p.rank) {
                        verified_full_pair = Some(FullPairCandidate {
                            rank,
                            track: tr,
                            full_cues: cues,
                            seg1_cues: h1.clone(),
                            seg2_cues: h2.clone(),
                        });
                    }
                }
                if !h1.is_empty() {
                    seg_pool.push(SegCandidate {
                        is_id,
                        cues: h1,
                        clean_case_bonus: case_bonus,
                    });
                }
                if !h2.is_empty() {
                    seg_pool.push(SegCandidate {
                        is_id,
                        cues: h2,
                        clean_case_bonus: case_bonus,
                    });
                }
            } else {
                seg_pool.push(SegCandidate {
                    is_id,
                    cues,
                    clean_case_bonus: case_bonus,
                });
            }
        }

        // Fast path: a single ~23m file passed BOTH Segmen 1 & Segmen 2 content verification!
        if let Some(FullPairCandidate {
            track: tr,
            full_cues,
            seg1_cues: mut s1_cues,
            seg2_cues: mut s2_cues,
            ..
        }) = verified_full_pair
        {
            let mut is_id = tr.language_code.eq_ignore_ascii_case("id");
            let mut final_cues = full_cues;
            let mut sel_id = tr.id.clone();
            if want_id && !is_id {
                let (tr1, tr2) = tokio::join!(
                    self.translate_subtitle_cues_to_id(&s1_cues),
                    self.translate_subtitle_cues_to_id(&s2_cues)
                );
                if let (Ok(t1), Ok(t2)) = (tr1, tr2)
                    && !t1.is_empty()
                    && !t2.is_empty()
                {
                    s1_cues = t1;
                    s2_cues = t2;
                    let split_ratio = paired_ep.paired_split_ratio.unwrap_or(0.50);
                    final_cues = stitch_paired_segment_subtitles(
                        &s1_cues,
                        &s2_cues,
                        actual_duration_sec,
                        split_ratio,
                    );
                    is_id = true;
                    sel_id = "__paired_stitched_id__".to_owned();
                    merged.insert(
                        0,
                        CinemaExternalSubtitleTrack {
                            id: sel_id.clone(),
                            language_code: "id".to_owned(),
                            label: "Indonesian (Gabungan 2-in-1)".to_owned(),
                            url: String::new(),
                            source: "paired".to_owned(),
                            file_name: None,
                            source_episode: Some(slot_k),
                            is_hearing_impaired: false,
                            download_count: None,
                            match_score: 100,
                        },
                    );
                }
            }
            return PairedSubtitleResolution {
                tracks: merged,
                selected_id: Some(sel_id),
                stitched_cues: final_cues,
                seg1_cues: s1_cues,
                seg2_cues: s2_cues,
                is_indonesian: is_id,
            };
        }

        // Otherwise, independently pick the best content-verified candidate for Segmen 1 AND Segmen 2!
        let pick_best_segment = |my_t: &HashSet<String>,
                                 my_b: &HashSet<String>,
                                 opp_t: &HashSet<String>,
                                 opp_b: &HashSet<String>,
                                 exclude_idx: Option<usize>|
         -> Option<(usize, bool, Vec<CinemaSubtitleCue>)> {
            let mut best: Option<(usize, usize, bool, Vec<CinemaSubtitleCue>)> = None;
            for (idx, cand) in seg_pool.iter().enumerate() {
                if exclude_idx == Some(idx) {
                    continue;
                }
                let (w_me, d_me, th_me) =
                    score_cues_against_segment_keywords(&cand.cues, my_t, my_b);
                if w_me < 5 || d_me == 0 {
                    continue;
                }
                let (w_opp, _, _) = score_cues_against_segment_keywords(&cand.cues, opp_t, opp_b);
                // Reject if this candidate clearly belongs to the OTHER segment!
                if w_opp >= 4 && w_opp >= w_me {
                    continue;
                }
                let strong_match = th_me >= 1 || d_me >= 3 || w_me >= 12;
                let lang_bonus = if cand.is_id == want_id && strong_match {
                    75
                } else {
                    0
                };
                let rank = lang_bonus + w_me * 4 + d_me * 6 + th_me * 25 + cand.clean_case_bonus;
                if best.as_ref().is_none_or(|(br, _, _, _)| rank > *br) {
                    best = Some((rank, idx, cand.is_id, cand.cues.clone()));
                }
            }
            best.map(|(_, idx, is_id, cues)| (idx, is_id, cues))
        };

        let pick1_full = pick_best_segment(&t1_kw, &b1_kw, &t2_kw, &b2_kw, None);
        let pick1_idx = pick1_full.as_ref().map(|(idx, _, _)| *idx);
        let pick1 = pick1_full.map(|(_, is_id, cues)| (is_id, cues));
        let pick2 = if seg2_title.is_empty() {
            None
        } else {
            pick_best_segment(&t2_kw, &b2_kw, &t1_kw, &b1_kw, pick1_idx)
                .map(|(_, is_id, cues)| (is_id, cues))
        };

        // Translate any English-only verified half cleanly into Indonesian IN PARALLEL (~0.9s)!
        let (final1, final2) = tokio::join!(
            async {
                match pick1 {
                    Some((true, cues)) => Some((true, cues)),
                    Some((false, cues)) if want_id => {
                        match self.translate_subtitle_cues_to_id(&cues).await {
                            Ok(tr) if !tr.is_empty() => Some((true, tr)),
                            _ => Some((false, cues)),
                        }
                    }
                    Some((false, cues)) => Some((false, cues)),
                    None => None,
                }
            },
            async {
                match pick2 {
                    Some((true, cues)) => Some((true, cues)),
                    Some((false, cues)) if want_id => {
                        match self.translate_subtitle_cues_to_id(&cues).await {
                            Ok(tr) if !tr.is_empty() => Some((true, tr)),
                            _ => Some((false, cues)),
                        }
                    }
                    Some((false, cues)) => Some((false, cues)),
                    None => None,
                }
            }
        );

        let split_ratio = paired_ep.paired_split_ratio.unwrap_or(0.50);
        match (final1, final2) {
            (Some((id1, c1)), Some((id2, c2))) => {
                let stitched =
                    stitch_paired_segment_subtitles(&c1, &c2, actual_duration_sec, split_ratio);
                let is_id = id1 || id2;
                let lang_code = if is_id { "id" } else { "en" };
                let lang_label = if is_id { "Indonesian" } else { "English" };
                let synth_id = format!("__paired_stitched_{lang_code}__");
                merged.retain(|t| t.id != synth_id);
                merged.insert(
                    0,
                    CinemaExternalSubtitleTrack {
                        id: synth_id.clone(),
                        language_code: lang_code.to_owned(),
                        label: format!("{lang_label} (Gabungan 2-in-1)"),
                        url: String::new(),
                        source: "paired".to_owned(),
                        file_name: None,
                        source_episode: Some(slot_k),
                        is_hearing_impaired: false,
                        download_count: None,
                        match_score: 100,
                    },
                );
                PairedSubtitleResolution {
                    tracks: merged,
                    selected_id: Some(synth_id),
                    stitched_cues: stitched,
                    seg1_cues: c1,
                    seg2_cues: c2,
                    is_indonesian: is_id,
                }
            }
            (Some((is_id, c1)), None) => {
                let lang_code = if is_id { "id" } else { "en" };
                let lang_label = if is_id { "Indonesian" } else { "English" };
                let synth_id = format!("__paired_stitched_{lang_code}__");
                merged.retain(|t| t.id != synth_id);
                merged.insert(
                    0,
                    CinemaExternalSubtitleTrack {
                        id: synth_id.clone(),
                        language_code: lang_code.to_owned(),
                        label: format!("{lang_label} Segmen 1 (Auto)"),
                        url: String::new(),
                        source: "paired".to_owned(),
                        file_name: None,
                        source_episode: Some(slot_k),
                        is_hearing_impaired: false,
                        download_count: None,
                        match_score: 100,
                    },
                );
                PairedSubtitleResolution {
                    tracks: merged,
                    selected_id: Some(synth_id),
                    stitched_cues: c1.clone(),
                    seg1_cues: c1,
                    seg2_cues: Vec::new(),
                    is_indonesian: is_id,
                }
            }
            (None, Some((is_id, c2))) => {
                let stitched =
                    stitch_paired_segment_subtitles(&[], &c2, actual_duration_sec, split_ratio);
                let lang_code = if is_id { "id" } else { "en" };
                let lang_label = if is_id { "Indonesian" } else { "English" };
                let synth_id = format!("__paired_stitched_{lang_code}__");
                merged.retain(|t| t.id != synth_id);
                merged.insert(
                    0,
                    CinemaExternalSubtitleTrack {
                        id: synth_id.clone(),
                        language_code: lang_code.to_owned(),
                        label: format!("{lang_label} Segmen 2 (Auto)"),
                        url: String::new(),
                        source: "paired".to_owned(),
                        file_name: None,
                        source_episode: Some(slot_k),
                        is_hearing_impaired: false,
                        download_count: None,
                        match_score: 100,
                    },
                );
                PairedSubtitleResolution {
                    tracks: merged,
                    selected_id: Some(synth_id),
                    stitched_cues: stitched,
                    seg1_cues: Vec::new(),
                    seg2_cues: c2,
                    is_indonesian: is_id,
                }
            }
            (None, None) => PairedSubtitleResolution {
                tracks: merged,
                selected_id: None,
                stitched_cues: Vec::new(),
                seg1_cues: Vec::new(),
                seg2_cues: Vec::new(),
                is_indonesian: false,
            },
        }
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

        let season_num = item.season.max(1);
        let tmdb_pos = item.tmdb_id.filter(|id| *id > 0);
        let suffix = imdb.as_deref().map(|imdb_id| {
            if item.media_type == CinemaMediaType::Movie {
                format!("subtitles/movie/{imdb_id}.json")
            } else {
                format!("subtitles/series/{imdb_id}:{season_num}:{target_ep}.json")
            }
        });

        // Query ALL 3 keyless external subtitle catalogs IN PARALLEL (bounded 4.5s timeout each
        // so one slow host never stalls the others):
        // 1. OpenSubtitles v3 (`opensubtitles-v3.strem.io`) — fastest & broadest TV/cartoon index
        // 2. VidFast Subs (`opensubs.vidfast.vc`) — covers brand-new 2026 releases on ANY video server!
        // 3. SubSense (`subsense.nepiraw.com`) — YTS + Gestdown + multi-source rich Indonesian movie archive!
        let os3_fut = async {
            let Some(ref suf) = suffix else {
                return Vec::new();
            };
            let url = format!("https://opensubtitles-v3.strem.io/{suf}");
            let Ok(resp) = self
                .http
                .get(&url)
                .timeout(std::time::Duration::from_millis(4500))
                .send()
                .await
            else {
                return Vec::new();
            };
            if !resp.status().is_success() {
                return Vec::new();
            }
            let Ok(decoded) = resp.json::<StremioSubResponse>().await else {
                return Vec::new();
            };
            let Some(entries) = decoded.subtitles else {
                return Vec::new();
            };
            curate_subtitle_tracks(
                "os3",
                "opensubtitles",
                entries,
                episode_title,
                episode_override,
            )
        };

        let vidfast_fut = async {
            let Some(tid) = tmdb_pos else {
                return Vec::new();
            };
            let url = if item.media_type == CinemaMediaType::Movie {
                format!("https://opensubs.vidfast.vc/search/cached?tmdbId={tid}&type=movie")
            } else {
                format!(
                    "https://opensubs.vidfast.vc/search/cached?tmdbId={tid}&type=tv&season={season_num}&episode={target_ep}"
                )
            };
            let Ok(resp) = self
                .http
                .get(&url)
                .header("Referer", "https://player.vidfast.vc/")
                .header("Origin", "https://player.vidfast.vc")
                .timeout(std::time::Duration::from_millis(4500))
                .send()
                .await
            else {
                return Vec::new();
            };
            if !resp.status().is_success() {
                return Vec::new();
            }
            let Ok(decoded) = resp.json::<VidFastSubResponse>().await else {
                return Vec::new();
            };
            let Some(entries) = decoded.results else {
                return Vec::new();
            };
            curate_vidfast_subtitle_tracks(entries, episode_title, episode_override)
        };

        // Base64 config: `{"languages":["ind","eng","msa","jpn","kor"]}` -> `eyJsYW5ndWFnZXMiOlsiaW5kIiwiZW5nIiwibXNhIiwianBuIiwia29yIl19`
        let subsense_fut = async {
            let Some(ref suf) = suffix else {
                return Vec::new();
            };
            let url = format!(
                "https://subsense.nepiraw.com/eyJsYW5ndWFnZXMiOlsiaW5kIiwiZW5nIiwibXNhIiwianBuIiwia29yIl19/{suf}"
            );
            let Ok(resp) = self
                .http
                .get(&url)
                .timeout(std::time::Duration::from_millis(4500))
                .send()
                .await
            else {
                return Vec::new();
            };
            if !resp.status().is_success() {
                return Vec::new();
            }
            let Ok(decoded) = resp.json::<StremioSubResponse>().await else {
                return Vec::new();
            };
            let Some(entries) = decoded.subtitles else {
                return Vec::new();
            };
            curate_subtitle_tracks("ss", "subsense", entries, episode_title, episode_override)
        };

        let (os3_tracks, vf_tracks, ss_tracks) = tokio::join!(os3_fut, vidfast_fut, subsense_fut);

        // Merge all normalized ISO languages across all 3 sources without discarding any language,
        // ordered `id` -> `en` -> `ms` -> `ko` -> `ja` -> remaining languages alphabetically
        // (within each language: match score desc -> non-HI bonus -> download count desc -> source order).
        let mut combined: Vec<CinemaExternalSubtitleTrack> = Vec::new();
        let mut seen_urls = HashSet::new();
        for list in [&vf_tracks, &os3_tracks, &ss_tracks] {
            for tr in list {
                if seen_urls.insert(tr.url.clone()) {
                    combined.push(tr.clone());
                }
            }
        }
        combined.sort_by(|a, b| {
            subtitle_language_sort_key(&a.language_code)
                .cmp(&subtitle_language_sort_key(&b.language_code))
                .then_with(|| b.match_score.cmp(&a.match_score))
                .then_with(|| a.is_hearing_impaired.cmp(&b.is_hearing_impaired))
                .then_with(|| {
                    b.download_count
                        .unwrap_or(0)
                        .cmp(&a.download_count.unwrap_or(0))
                })
                .then_with(|| {
                    subtitle_source_rank(&a.source).cmp(&subtitle_source_rank(&b.source))
                })
        });
        if !combined.is_empty() {
            self.external_subs_cache
                .write()
                .await
                .insert(cache_key, combined.clone());
        }
        combined
    }

    /// Fast ~150ms single-snippet translator for arbitrary source language (`sl=auto`) -> `target_lang`
    /// (bridges English/Japanese/Korean/Mandarin/Thai/etc. Whisper transcripts against ID & EN subtitles).
    pub async fn translate_short_text(&self, text: &str, target_lang: &str) -> Option<String> {
        let trimmed = text.trim();
        if trimmed.is_empty() {
            return None;
        }
        let url = format!(
            "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl={}&dt=t&q={}",
            urlencoding::encode(target_lang),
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

    /// Fast ~150ms single-snippet translator into Indonesian (`tl=id`).
    pub async fn translate_short_text_to_id(&self, text: &str) -> Option<String> {
        self.translate_short_text(text, "id").await
    }

    /// **Smart Cross-Episode Subtitle Discovery (Whisper-Guided, Multi-Language, Duration-Aware):**
    /// Scans sibling episodes in the same season in parallel (bounded semaphore = 6), scoring
    /// Indonesian tracks against the ID-translated Whisper transcript AND English tracks against
    /// the EN-translated (or raw English) transcript, with paired-duration preference.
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
            || count_speech_units(transcript_raw) < 4
        {
            return None;
        }

        // Translate the short 1-3 sentence Whisper transcript into Indonesian (and English when
        // the spoken audio is non-ASCII, e.g. Japanese/Korean/Mandarin/Thai/Arabic/Russian) concurrently!
        let needs_en_bridge = !transcript_raw.is_ascii();
        let (tr_id_opt, tr_en_opt) = if needs_en_bridge {
            tokio::join!(
                self.translate_short_text(transcript_raw, "id"),
                self.translate_short_text(transcript_raw, "en"),
            )
        } else {
            (self.translate_short_text(transcript_raw, "id").await, None)
        };
        let transcript_id = tr_id_opt.unwrap_or_else(|| transcript_raw.to_owned());
        let transcript_en = tr_en_opt.unwrap_or_else(|| transcript_raw.to_owned());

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
            let tr_en = transcript_en.clone();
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
                    let probe_text = if is_id { &tr_id } else { &tr_en };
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

    /// Translates matched English/original subtitle cues cleanly into Indonesian in parallel POST batches
    /// while preserving exact cue timing (ideal fallback when community Indonesian SRTs are misnumbered!).
    pub async fn translate_subtitle_cues_to_id(
        &self,
        cues: &[CinemaSubtitleCue],
    ) -> BackendResult<Vec<CinemaSubtitleCue>> {
        if cues.is_empty() {
            return Ok(Vec::new());
        }
        let mut out = cues.to_vec();
        let chunk_size = 14usize;
        let chunks: Vec<(usize, Vec<String>)> = out
            .chunks(chunk_size)
            .enumerate()
            .map(|(ci, slice)| {
                let texts = slice
                    .iter()
                    .map(|c| c.text.replace(['\r', '\n'], " ⏎ ").trim().to_owned())
                    .collect::<Vec<_>>();
                (ci * chunk_size, texts)
            })
            .collect();

        // Process 5 POST batches concurrently to finish an entire segment in ~1s with zero URL-length truncation
        for group in chunks.chunks(5) {
            let futs = group.iter().map(|(offset, texts)| {
                let offset = *offset;
                let joined = texts.join("\n");
                let expected = texts.len();
                let http = self.http.clone();
                async move {
                    let resp = http
                        .post("https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=id&dt=t")
                        .form(&[("q", joined.as_str())])
                        .send()
                        .await
                        .ok()?;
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
                        .lines()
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
        if let Some(cached) = storage::subtitle_disk_cache_get(url) {
            let cues = parse_subtitles(&cached);
            if !cues.is_empty() {
                return cues;
            }
        }
        let mut req = self.http.get(url);
        if url.contains("vidfast.vc") {
            req = req
                .header("Referer", "https://player.vidfast.vc/")
                .header("Origin", "https://player.vidfast.vc");
        }
        let Ok(resp) = req.send().await else {
            return Vec::new();
        };
        if !resp.status().is_success() {
            return Vec::new();
        }
        let Ok(text) = resp.text().await else {
            return Vec::new();
        };
        let cues = parse_subtitles(&text);
        if !cues.is_empty() {
            storage::subtitle_disk_cache_put(url, &text);
        }
        cues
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

        if let Some(mut hit) = self
            .skip_segments_cache
            .read()
            .await
            .get(&cache_key)
            .cloned()
        {
            if !hit.transitions_checked
                && hit.transitions.is_empty()
                && item.media_type == CinemaMediaType::Anime
                && !item.title.trim().is_empty()
            {
                hit.transitions = self
                    .fetch_animeskip_transitions(
                        &item.title,
                        item.season.max(1),
                        item.episode.max(1),
                    )
                    .await;
                hit.transitions_checked = true;
                self.skip_segments_cache
                    .write()
                    .await
                    .insert(cache_key.clone(), hit.clone());
                storage::save_skip_segments_cache_entry(&cache_key, &hit);
            }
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

        // Layer 3 (Anime Eyecatch / Commercial Transitions): Anime-Skip GraphQL `Transition` markers
        if resolved.transitions.is_empty()
            && item.media_type == CinemaMediaType::Anime
            && !item.title.trim().is_empty()
        {
            resolved.transitions = self
                .fetch_animeskip_transitions(&item.title, item.season.max(1), item.episode.max(1))
                .await;
            resolved.transitions_checked = true;
        }

        if !resolved.is_empty() || !resolved.transitions.is_empty() {
            self.skip_segments_cache
                .write()
                .await
                .insert(cache_key.clone(), resolved.clone());
            storage::save_skip_segments_cache_entry(&cache_key, &resolved);
        }
        resolved
    }

    /// Enriches already-fetched (or legacy cached) `MediaSkipSegments` with Anime-Skip `Transition`
    /// markers when TMDB detail confirms a `tv` series is actually Japanese Anime (e.g. Jujutsu Kaisen
    /// opened via `tv:95479:s1:e3` from Home/Search rows). Persists back to `skip_segments_cache.json`.
    pub async fn enrich_animeskip_transitions(
        &self,
        item: &CinemaPlaybackItem,
        mut segs: MediaSkipSegments,
    ) -> MediaSkipSegments {
        if segs.transitions_checked || !segs.transitions.is_empty() {
            return segs;
        }
        let Some(tmdb_id) = item.tmdb_id.filter(|&id| id > 0) else {
            return segs;
        };
        if item.media_type == CinemaMediaType::Movie || item.title.trim().is_empty() {
            return segs;
        }
        let cache_key = format!(
            "{}:{tmdb_id}:s{}:e{}",
            item.media_type.as_str(),
            item.season.max(1),
            item.episode.max(1)
        );
        segs.transitions = self
            .fetch_animeskip_transitions(&item.title, item.season.max(1), item.episode.max(1))
            .await;
        segs.transitions_checked = true;
        if !segs.is_empty() || !segs.transitions.is_empty() {
            self.skip_segments_cache
                .write()
                .await
                .insert(cache_key.clone(), segs.clone());
            storage::save_skip_segments_cache_entry(&cache_key, &segs);
        }
        segs
    }

    /// Queries the public Anime-Skip GraphQL API (`api.anime-skip.com/graphql`) for exact
    /// mid-episode `Transition` (eyecatch / commercial bumper) intervals for an anime episode.
    pub async fn fetch_animeskip_transitions(
        &self,
        title: &str,
        season: i32,
        episode: i32,
    ) -> Vec<MediaSegment> {
        let trimmed = title.trim();
        if trimmed.is_empty() {
            return Vec::new();
        }
        let body = serde_json::json!({
            "query": "query($q: String!) { searchShows(search: $q, limit: 3) { name episodes { season number absoluteNumber timestamps { at type { name } } } } }",
            "variables": { "q": trimmed }
        });
        let Ok(resp) = self
            .http
            .post("https://api.anime-skip.com/graphql")
            .header("Content-Type", "application/json")
            .header("Accept", "application/json")
            .header("X-Client-ID", "ZGfO0sMF3eCwLYf8yMSCJjlynwNGRXWE")
            .timeout(std::time::Duration::from_millis(4500))
            .json(&body)
            .send()
            .await
        else {
            return Vec::new();
        };
        if !resp.status().is_success() {
            return Vec::new();
        }
        let Ok(json) = resp.json::<Value>().await else {
            return Vec::new();
        };
        parse_animeskip_transitions(&json, trimmed, season, episode)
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

fn map_discover_genre_for_kind(genre_id: i32, kind: &str) -> String {
    if kind == "movie" {
        match genre_id {
            10759 => "28|12".to_owned(),
            10765 => "878|14".to_owned(),
            10768 => "10752".to_owned(),
            other => other.to_string(),
        }
    } else {
        match genre_id {
            28 | 12 => "10759".to_owned(),
            878 | 14 => "10765".to_owned(),
            10752 => "10768".to_owned(),
            other => other.to_string(),
        }
    }
}

fn build_discover_params(
    filters: &CinemaDiscoverFilters,
    kind: &str,
    is_anime: bool,
    page: u32,
) -> Vec<(String, String)> {
    let mut params: Vec<(String, String)> = Vec::with_capacity(10);
    let sort_str = if kind == "movie" {
        filters.sort.tmdb_movie_sort()
    } else {
        filters.sort.tmdb_tv_sort()
    };
    params.push(("sort_by".to_owned(), sort_str.to_owned()));

    let valid_min_rating = filters.min_rating.filter(|r| r.is_finite() && *r > 0.0);
    if filters.sort == CinemaDiscoverSort::Rating || valid_min_rating.is_some() {
        params.push(("vote_count.gte".to_owned(), "40".to_owned()));
    }
    if let Some(mr) = valid_min_rating {
        let clamped = mr.clamp(0.0, 10.0);
        params.push(("vote_average.gte".to_owned(), format!("{clamped:.1}")));
    }

    if is_anime {
        params.push(("with_original_language".to_owned(), "ja".to_owned()));
        let genres = match filters.genre_id {
            Some(gid) => {
                let mapped = map_discover_genre_for_kind(gid, "tv");
                if mapped == "16" {
                    "16".to_owned()
                } else {
                    format!("16,{mapped}")
                }
            }
            None => "16".to_owned(),
        };
        params.push(("with_genres".to_owned(), genres));
    } else if let Some(gid) = filters.genre_id {
        params.push((
            "with_genres".to_owned(),
            map_discover_genre_for_kind(gid, kind),
        ));
    }

    if let Some(year) = filters.year.filter(|&y| (1880..=2100).contains(&y)) {
        let key = if kind == "movie" {
            "primary_release_year"
        } else {
            "first_air_date_year"
        };
        params.push((key.to_owned(), year.to_string()));
    }

    if let Some(cc) = filters
        .origin_country
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        params.push(("with_origin_country".to_owned(), cc.to_ascii_uppercase()));
    }

    if let Some(pid) = filters
        .platform_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        && let Some(platform) = CINEMA_PLATFORMS
            .iter()
            .find(|p| p.id.eq_ignore_ascii_case(pid))
    {
        params.push((
            "with_watch_providers".to_owned(),
            platform.tmdb_provider_id.to_string(),
        ));
        params.push(("watch_region".to_owned(), "ID".to_owned()));
        params.push((
            "with_watch_monetization_types".to_owned(),
            "flatrate".to_owned(),
        ));
    }

    params.push(("include_adult".to_owned(), "false".to_owned()));
    params.push(("page".to_owned(), page.max(1).to_string()));
    params
}

fn parse_tmdb_discover_page(
    json: &Value,
    forced_type: CinemaMediaType,
    fallback_page: u32,
) -> CinemaDiscoverPage {
    let items = parse_tmdb_list(json, Some(forced_type));
    let safe_fallback = fallback_page.max(1);
    let fallback_results = items.len() as u64;
    let fallback_pages = u32::from(!items.is_empty());
    let page = json
        .get("page")
        .and_then(Value::as_u64)
        .map_or(safe_fallback, |p| p.max(1) as u32);
    let total_results = json
        .get("total_results")
        .and_then(Value::as_u64)
        .unwrap_or(fallback_results);
    let total_pages = json
        .get("total_pages")
        .and_then(Value::as_u64)
        .map_or(fallback_pages, |p| p.min(500) as u32);
    CinemaDiscoverPage {
        items,
        page,
        total_pages,
        total_results,
    }
}

fn interleave_discover_pages(
    mv_page: CinemaDiscoverPage,
    tv_page: CinemaDiscoverPage,
    page: u32,
) -> CinemaDiscoverPage {
    let mut items = Vec::with_capacity(mv_page.items.len() + tv_page.items.len());
    let mut seen: HashSet<(CinemaMediaType, i64)> = HashSet::new();
    let mut mv_iter = mv_page.items.into_iter();
    let mut tv_iter = tv_page.items.into_iter();

    loop {
        let next_mv = mv_iter.next();
        let next_tv = tv_iter.next();
        if next_mv.is_none() && next_tv.is_none() {
            break;
        }
        if let Some(m) = next_mv
            && seen.insert((m.media_type, m.tmdb_id))
        {
            items.push(m);
        }
        if let Some(t) = next_tv
            && seen.insert((t.media_type, t.tmdb_id))
        {
            items.push(t);
        }
    }

    CinemaDiscoverPage {
        items,
        page: page.max(1),
        total_pages: mv_page.total_pages.max(tv_page.total_pages),
        total_results: mv_page.total_results.saturating_add(tv_page.total_results),
    }
}

fn extract_origin_countries(json: &Value, media_type: CinemaMediaType) -> Vec<String> {
    let from_origin_country = || -> Vec<String> {
        json.get("origin_country")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|v| v.as_str())
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_uppercase)
                    .collect()
            })
            .unwrap_or_default()
    };
    let from_production_countries = || -> Vec<String> {
        json.get("production_countries")
            .and_then(|a| a.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|c| c.get("iso_3166_1").and_then(|v| v.as_str()))
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_uppercase)
                    .collect()
            })
            .unwrap_or_default()
    };

    let raw = if media_type == CinemaMediaType::Movie {
        let prod = from_production_countries();
        if prod.is_empty() {
            from_origin_country()
        } else {
            prod
        }
    } else {
        let orig = from_origin_country();
        if orig.is_empty() {
            from_production_countries()
        } else {
            orig
        }
    };

    let mut out = Vec::with_capacity(raw.len());
    for code in raw {
        if !out.contains(&code) {
            out.push(code);
        }
    }
    out
}

fn truncate_chars_clean(raw: &str, max_chars: usize) -> String {
    let trimmed = raw.trim();
    if max_chars == 0 {
        return String::new();
    }
    let mut iter = trimmed.chars();
    let head: String = iter.by_ref().take(max_chars.saturating_sub(1)).collect();
    match iter.next() {
        None => head,
        Some(last_ch) => {
            if iter.next().is_some() {
                format!("{}…", head.trim_end())
            } else {
                let mut exact = head;
                exact.push(last_ch);
                exact
            }
        }
    }
}

fn parse_tmdb_reviews(json: &Value) -> Vec<TmdbUserReview> {
    json.get("reviews")
        .and_then(|r| r.get("results"))
        .and_then(|a| a.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|rev| {
                    let raw_content = rev.get("content").and_then(|v| v.as_str())?.trim();
                    if raw_content.is_empty() {
                        return None;
                    }
                    let content = truncate_chars_clean(raw_content, 1200);
                    let author = rev
                        .get("author")
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .or_else(|| {
                            rev.get("author_details")
                                .and_then(|d| d.get("name").or_else(|| d.get("username")))
                                .and_then(|v| v.as_str())
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                        })
                        .unwrap_or("Anonim")
                        .to_owned();
                    let rating = rev
                        .get("author_details")
                        .and_then(|d| d.get("rating"))
                        .and_then(|v| v.as_f64())
                        .filter(|v| v.is_finite() && *v > 0.0);
                    let created_at = rev
                        .get("created_at")
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(str::to_owned);
                    let url = rev
                        .get("url")
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(str::to_owned);
                    Some(TmdbUserReview {
                        author,
                        rating,
                        content,
                        created_at,
                        url,
                    })
                })
                .take(8)
                .collect()
        })
        .unwrap_or_default()
}

fn normalize_subtitle_lang_code(raw: &str) -> Option<String> {
    let lower = raw.trim().to_ascii_lowercase();
    if lower.is_empty() {
        return None;
    }
    if lower == "bahasa indonesia" || lower.starts_with("bahasa indonesia ") {
        return Some("id".to_owned());
    }
    if lower == "bahasa melayu"
        || lower == "bahasa malaysia"
        || lower.starts_with("bahasa melayu ")
    {
        return Some("ms".to_owned());
    }

    let token = lower
        .split(['-', '_', '(', ' ', '/', ';', ','])
        .next()
        .unwrap_or("")
        .trim();
    if token.is_empty() {
        return None;
    }

    let mapped = match token {
        "id" | "ind" | "in" | "indonesian" => Some("id"),
        "en" | "eng" | "english" => Some("en"),
        "ms" | "msa" | "may" | "zsm" | "malay" => Some("ms"),
        "ja" | "jpn" | "japanese" => Some("ja"),
        "ko" | "kor" | "korean" => Some("ko"),
        "zh" | "zho" | "chi" | "zht" | "zhe" | "zhs" | "cmn" | "yue" | "chinese" | "mandarin"
        | "cantonese" => Some("zh"),
        "es" | "spa" | "spn" | "spanish" => Some("es"),
        "fr" | "fra" | "fre" | "french" => Some("fr"),
        "de" | "deu" | "ger" | "german" => Some("de"),
        "it" | "ita" | "italian" => Some("it"),
        "pt" | "por" | "pob" | "pb" | "portuguese" | "brazilian" => Some("pt"),
        "ru" | "rus" | "russian" => Some("ru"),
        "th" | "tha" | "thai" => Some("th"),
        "vi" | "vie" | "vietnamese" => Some("vi"),
        "ar" | "ara" | "arabic" => Some("ar"),
        "hi" | "hin" | "hindi" => Some("hi"),
        "nl" | "nld" | "dut" | "dutch" => Some("nl"),
        "tr" | "tur" | "turkish" => Some("tr"),
        "pl" | "pol" | "polish" => Some("pl"),
        "sv" | "swe" | "swedish" => Some("sv"),
        "no" | "nor" | "nb" | "nob" | "nn" | "nno" | "norwegian" => Some("no"),
        "da" | "dan" | "danish" => Some("da"),
        "fi" | "fin" | "finnish" => Some("fi"),
        "cs" | "ces" | "cze" | "czech" => Some("cs"),
        "hu" | "hun" | "hungarian" => Some("hu"),
        "ro" | "ron" | "rum" | "romanian" => Some("ro"),
        "uk" | "ukr" | "ukrainian" => Some("uk"),
        "el" | "ell" | "gre" | "greek" => Some("el"),
        "he" | "heb" | "iw" | "hebrew" => Some("he"),
        "tl" | "tgl" | "fil" | "tagalog" | "filipino" => Some("tl"),
        "bg" | "bul" | "bulgarian" => Some("bg"),
        "hr" | "hrv" | "scc" | "croatian" => Some("hr"),
        "sr" | "srp" | "serbian" => Some("sr"),
        "sk" | "slk" | "slo" | "slovak" => Some("sk"),
        "sl" | "slv" | "slovenian" => Some("sl"),
        "fa" | "fas" | "per" | "persian" | "farsi" => Some("fa"),
        "bn" | "ben" | "bengali" => Some("bn"),
        "et" | "est" | "estonian" => Some("et"),
        "lv" | "lav" | "latvian" => Some("lv"),
        "lt" | "lit" | "lithuanian" => Some("lt"),
        "ca" | "cat" | "catalan" => Some("ca"),
        "bs" | "bos" | "bosnian" => Some("bs"),
        "sq" | "sqi" | "alb" | "albanian" => Some("sq"),
        "is" | "isl" | "ice" | "icelandic" => Some("is"),
        "ta" | "tam" | "tamil" => Some("ta"),
        "te" | "tel" | "telugu" => Some("te"),
        "ur" | "urd" | "urdu" => Some("ur"),
        "mk" | "mkd" | "mac" | "macedonian" => Some("mk"),
        "eu" | "eus" | "baq" | "basque" => Some("eu"),
        "gl" | "glg" | "galician" => Some("gl"),
        "ka" | "kat" | "geo" | "georgian" => Some("ka"),
        "hy" | "hye" | "arm" | "armenian" => Some("hy"),
        "kk" | "kaz" | "kazakh" => Some("kk"),
        "ml" | "mal" | "malayalam" => Some("ml"),
        "my" | "mya" | "bur" | "burmese" => Some("my"),
        "km" | "khm" | "khmer" => Some("km"),
        "si" | "sin" | "sinhala" => Some("si"),
        "sw" | "swa" | "swahili" => Some("sw"),
        "af" | "afr" | "afrikaans" => Some("af"),
        _ => None,
    };

    if let Some(code) = mapped {
        return Some(code.to_owned());
    }

    if token.len() == 2
        && token.bytes().all(|b| b.is_ascii_alphabetic())
        && !matches!(token, "cc" | "xx" | "un" | "zz")
    {
        return Some(token.to_owned());
    }
    None
}

fn subtitle_language_sort_key(code: &str) -> (u8, &str) {
    let rank = match code {
        "id" => 0,
        "en" => 1,
        "ms" => 2,
        "ko" => 3,
        "ja" => 4,
        _ => 5,
    };
    (rank, code)
}

fn max_variants_for_language(code: &str) -> usize {
    match code {
        "id" | "en" => 8,
        _ => 6,
    }
}

fn subtitle_source_rank(source: &str) -> u8 {
    match source {
        "vidfast" => 0,
        "opensubtitles" => 1,
        "subsense" => 2,
        "paired" => 3,
        _ => 4,
    }
}

fn detect_hearing_impaired_from_text(raw: Option<&str>) -> bool {
    let Some(text) = raw else {
        return false;
    };
    let lower = text.to_ascii_lowercase();
    lower.contains("sdh")
        || lower.contains("hearing.impaired")
        || lower.contains("hearing_impaired")
        || lower.contains("hearing-impaired")
        || lower.contains("hearing impaired")
        || lower.contains("[hi]")
        || lower.contains("(hi)")
        || lower.contains(".hi.")
        || lower.contains("_hi.")
        || lower.contains("-hi.")
        || lower.ends_with(".hi")
        || lower.ends_with("_hi")
        || lower.ends_with("-hi")
}

fn subtitle_lang_display_name(code: &str, fallback_display: Option<&str>) -> String {
    let canonical = canonical_language_name(code);
    if canonical != "Bahasa Lainnya" {
        return canonical.to_owned();
    }
    if let Some(disp) = fallback_display.map(str::trim).filter(|s| !s.is_empty()) {
        return disp.to_owned();
    }
    code.to_ascii_uppercase()
}

fn curate_subtitle_tracks(
    prefix: &str,
    source_key: &str,
    entries: Vec<StremioSubEntry>,
    episode_title: Option<&str>,
    source_episode: Option<i32>,
) -> Vec<CinemaExternalSubtitleTrack> {
    struct Candidate<'a> {
        match_score: i32,
        is_hi: bool,
        download_count: Option<u64>,
        idx: usize,
        entry: &'a StremioSubEntry,
        url: String,
        fname: Option<String>,
    }

    let ep_hint = episode_title.unwrap_or("").trim();
    let mut by_lang: HashMap<String, Vec<Candidate<'_>>> = HashMap::new();

    for (idx, e) in entries.iter().enumerate() {
        let Some(url) = e
            .url
            .as_deref()
            .map(str::trim)
            .filter(|u| u.starts_with("http"))
        else {
            continue;
        };
        let Some(code) = e.lang.as_deref().and_then(normalize_subtitle_lang_code) else {
            continue;
        };
        let fname = e
            .subtitle_file_name
            .as_deref()
            .or(e.movie_release_name.as_deref())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToOwned::to_owned);
        let match_score = if !ep_hint.is_empty()
            && let Some(ref f) = fname
        {
            score_subtitle_episode_match(f, ep_hint)
        } else {
            0
        };
        let is_hi = detect_hearing_impaired_from_text(fname.as_deref());
        by_lang.entry(code).or_default().push(Candidate {
            match_score,
            is_hi,
            download_count: None,
            idx,
            entry: e,
            url: url.to_owned(),
            fname,
        });
    }

    let mut lang_keys: Vec<String> = by_lang.keys().cloned().collect();
    lang_keys.sort_by(|a, b| subtitle_language_sort_key(a).cmp(&subtitle_language_sort_key(b)));

    let mut out = Vec::new();
    let mut seen_urls = HashSet::new();

    for code in lang_keys {
        let Some(mut candidates) = by_lang.remove(&code) else {
            continue;
        };
        candidates.sort_by(|a, b| {
            b.match_score
                .cmp(&a.match_score)
                .then_with(|| a.is_hi.cmp(&b.is_hi))
                .then_with(|| {
                    b.download_count
                        .unwrap_or(0)
                        .cmp(&a.download_count.unwrap_or(0))
                })
                .then_with(|| a.idx.cmp(&b.idx))
        });

        let max_alt = max_variants_for_language(&code);
        let lang_name = subtitle_lang_display_name(&code, None);
        let mut count = 0usize;
        for cand in candidates {
            if count >= max_alt {
                break;
            }
            if !seen_urls.insert(cand.url.clone()) {
                continue;
            }
            count += 1;
            let suffix = if count > 1 {
                format!(" #{count}")
            } else {
                String::new()
            };
            let match_hint = if cand.match_score >= 100 {
                " (Cocok)"
            } else {
                ""
            };
            let ep_badge = source_episode
                .map(|ep| format!(" Ep {ep}"))
                .unwrap_or_default();
            let id = cand
                .entry
                .id
                .as_deref()
                .filter(|s| !s.is_empty())
                .map(|s| format!("{prefix}:{s}"))
                .unwrap_or_else(|| format!("{prefix}:{code}:{}", cand.idx));
            out.push(CinemaExternalSubtitleTrack {
                id,
                language_code: code.clone(),
                label: format!("{lang_name}{suffix}{ep_badge}{match_hint}"),
                url: cand.url,
                source: source_key.to_owned(),
                file_name: cand.fname,
                source_episode,
                is_hearing_impaired: cand.is_hi,
                download_count: cand.download_count,
                match_score: cand.match_score,
            });
        }
    }
    out
}

fn curate_vidfast_subtitle_tracks(
    entries: Vec<VidFastSubEntry>,
    episode_title: Option<&str>,
    source_episode: Option<i32>,
) -> Vec<CinemaExternalSubtitleTrack> {
    struct Candidate<'a> {
        match_score: i32,
        is_hi: bool,
        download_count: Option<u64>,
        idx: usize,
        entry: &'a VidFastSubEntry,
        url: String,
        fname: Option<String>,
    }

    let ep_hint = episode_title.unwrap_or("").trim();
    let mut by_lang: HashMap<String, Vec<Candidate<'_>>> = HashMap::new();

    for (idx, e) in entries.iter().enumerate() {
        let Some(url) = e
            .url
            .as_deref()
            .map(str::trim)
            .filter(|u| u.starts_with("http"))
        else {
            continue;
        };
        let Some(code) = e
            .language
            .as_deref()
            .and_then(normalize_subtitle_lang_code)
            .or_else(|| e.display.as_deref().and_then(normalize_subtitle_lang_code))
        else {
            continue;
        };
        let fname = e
            .file_name
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToOwned::to_owned);
        let match_score = if !ep_hint.is_empty()
            && let Some(ref f) = fname
        {
            score_subtitle_episode_match(f, ep_hint)
        } else {
            0
        };
        let is_hi = e.is_hearing_impaired.unwrap_or(false)
            || detect_hearing_impaired_from_text(fname.as_deref())
            || detect_hearing_impaired_from_text(e.display.as_deref());
        by_lang.entry(code).or_default().push(Candidate {
            match_score,
            is_hi,
            download_count: e.download_count,
            idx,
            entry: e,
            url: url.to_owned(),
            fname,
        });
    }

    let mut lang_keys: Vec<String> = by_lang.keys().cloned().collect();
    lang_keys.sort_by(|a, b| subtitle_language_sort_key(a).cmp(&subtitle_language_sort_key(b)));

    let mut out = Vec::new();
    let mut seen_urls = HashSet::new();

    for code in lang_keys {
        let Some(mut candidates) = by_lang.remove(&code) else {
            continue;
        };
        candidates.sort_by(|a, b| {
            b.match_score
                .cmp(&a.match_score)
                .then_with(|| a.is_hi.cmp(&b.is_hi))
                .then_with(|| {
                    b.download_count
                        .unwrap_or(0)
                        .cmp(&a.download_count.unwrap_or(0))
                })
                .then_with(|| a.idx.cmp(&b.idx))
        });

        let max_alt = max_variants_for_language(&code);
        let lang_name = {
            let fb = candidates.first().and_then(|c| c.entry.display.as_deref());
            subtitle_lang_display_name(&code, fb)
        };
        let mut count = 0usize;
        for cand in candidates {
            if count >= max_alt {
                break;
            }
            if !seen_urls.insert(cand.url.clone()) {
                continue;
            }
            count += 1;
            let suffix = if count > 1 {
                format!(" #{count}")
            } else {
                String::new()
            };
            let match_hint = if cand.match_score >= 100 {
                " (Cocok)"
            } else {
                ""
            };
            let ep_badge = source_episode
                .map(|ep| format!(" Ep {ep}"))
                .unwrap_or_default();
            let id = cand
                .entry
                .id
                .as_deref()
                .filter(|s| !s.is_empty())
                .map(|s| format!("vfsub:{s}"))
                .unwrap_or_else(|| format!("vfsub:{code}:{}", cand.idx));
            out.push(CinemaExternalSubtitleTrack {
                id,
                language_code: code.clone(),
                label: format!("{lang_name}{suffix}{ep_badge}{match_hint}"),
                url: cand.url,
                source: "vidfast".to_owned(),
                file_name: cand.fname,
                source_episode,
                is_hearing_impaired: cand.is_hi,
                download_count: cand.download_count,
                match_score: cand.match_score,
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
                quality_label: None,
                latest_season: None,
                latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
        });
    }
    out
}

/// Inspects TMDB `release_dates` (Type 3 Theatrical vs Type 4 Digital / Type 5 Physical)
/// and `watch/providers` (`ID`/`US` `flatrate`/`rent`/`buy`) from a single `fetch_title_detail` call.
fn detect_movie_digital_availability(json: &Value, today_ymd: &str) -> (bool, bool, bool) {
    let mut has_theatrical = false;
    let mut has_digital_date = false;
    if let Some(countries) = json
        .get("release_dates")
        .and_then(|rd| rd.get("results"))
        .and_then(|a| a.as_array())
    {
        for country in countries {
            let Some(entries) = country.get("release_dates").and_then(|a| a.as_array()) else {
                continue;
            };
            for entry in entries {
                let r_type = entry.get("type").and_then(|v| v.as_u64()).unwrap_or(0);
                let ymd = entry
                    .get("release_date")
                    .and_then(|v| v.as_str())
                    .and_then(|s| s.get(..10))
                    .unwrap_or("");
                if ymd.len() != 10 {
                    continue;
                }
                if r_type == 3 && ymd <= today_ymd {
                    has_theatrical = true;
                } else if (r_type == 4 || r_type == 5) && ymd <= today_ymd {
                    has_digital_date = true;
                }
            }
        }
    }
    let has_provider_in = |region: &str| -> bool {
        let Some(r) = json
            .get("watch/providers")
            .and_then(|wp| wp.get("results"))
            .and_then(|res| res.get(region))
        else {
            return false;
        };
        ["flatrate", "rent", "buy"].iter().any(|k| {
            r.get(*k)
                .and_then(|v| v.as_array())
                .is_some_and(|arr| !arr.is_empty())
        })
    };
    let has_digital_provider = has_provider_in("ID") || has_provider_in("US");
    (has_theatrical, has_digital_date, has_digital_provider)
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
        // 3. Live Content-Verified Paired 2-in-1 Subtitle Resolution for BOTH S1:E1 & S1:E2!
        let ep1_paired = CinemaEpisodeItem {
            id: 1,
            season_number: 1,
            episode_number: 1,
            name: "The Responsible / The DVD".to_owned(),
            overview: "1. The Responsible: Gumball and Darwin get to babysit Anais whilst their parents go to a parents' evening. · 2. The DVD: An overdue DVD causes chaos and a hefty fine for Gumball and Darwin.".to_owned(),
            still_url: None,
            runtime: Some(24),
            air_date: None,
            tmdb_episode_number: Some(2),
            paired_second_title: Some("The DVD".to_owned()),
            paired_second_overview: Some("An overdue DVD causes chaos and a hefty fine for Gumball and Darwin.".to_owned()),
            paired_second_still_url: None,
            paired_second_tmdb_ep: Some(1),
            paired_split_ratio: Some(0.50),
        };
        let res1 = client
            .fetch_paired_episode_subtitles(&gumball_s1e1, &ep1_paired, "id", 1407.0)
            .await;
        assert!(res1.is_indonesian, "S1:E1 should resolve to Indonesian");
        assert!(
            !res1.seg1_cues.is_empty() && !res1.seg2_cues.is_empty(),
            "S1:E1 must resolve BOTH halves: seg1={} seg2={}",
            res1.seg1_cues.len(),
            res1.seg2_cues.len()
        );
        let s1_seg1_txt: String = res1
            .seg1_cues
            .iter()
            .take(15)
            .map(|c| c.text.as_str())
            .collect::<Vec<_>>()
            .join(" ")
            .to_ascii_lowercase();
        let s1_seg2_txt: String = res1
            .seg2_cues
            .iter()
            .take(25)
            .map(|c| c.text.as_str())
            .collect::<Vec<_>>()
            .join(" ")
            .to_ascii_lowercase();
        assert!(
            s1_seg1_txt.contains("orang tua")
                || s1_seg1_txt.contains("bayi")
                || s1_seg1_txt.contains("bertanggung"),
            "S1:E1 Segmen 1 must be The Responsible (not The End!), got: {s1_seg1_txt}"
        );
        assert!(
            s1_seg2_txt.contains("dvd"),
            "S1:E1 Segmen 2 must be The DVD (not The Dress/Debt!), got: {s1_seg2_txt}"
        );
        assert!(
            subtitle_covers_full_paired_duration(&res1.stitched_cues, 1407.0),
            "S1:E1 stitched track must cover full ~23m duration"
        );

        let mut gumball_s1e2 = gumball_s1e1.clone();
        gumball_s1e2.episode = 2;
        let ep2_paired = CinemaEpisodeItem {
            id: 2,
            season_number: 1,
            episode_number: 2,
            name: "The Third / The Debt".to_owned(),
            overview: "1. The Third: Gumball and Darwin grow bored of one another and seek out a third best friend. · 2. The Debt: Believing that his life has been saved by Mr. Robinson, Gumball vows to repay his debt.".to_owned(),
            still_url: None,
            runtime: Some(24),
            air_date: None,
            tmdb_episode_number: Some(3),
            paired_second_title: Some("The Debt".to_owned()),
            paired_second_overview: Some("Believing that his life has been saved by Mr. Robinson, Gumball vows to repay his debt.".to_owned()),
            paired_second_still_url: None,
            paired_second_tmdb_ep: Some(4),
            paired_split_ratio: Some(0.50),
        };
        let res2 = client
            .fetch_paired_episode_subtitles(&gumball_s1e2, &ep2_paired, "id", 1400.0)
            .await;
        assert!(res2.is_indonesian, "S1:E2 should resolve to Indonesian");
        assert!(
            !res2.seg1_cues.is_empty() && !res2.seg2_cues.is_empty(),
            "S1:E2 must resolve BOTH halves: seg1={} seg2={}",
            res2.seg1_cues.len(),
            res2.seg2_cues.len()
        );
        let s2_seg1_txt: String = res2
            .seg1_cues
            .iter()
            .take(25)
            .map(|c| c.text.as_str())
            .collect::<Vec<_>>()
            .join(" ")
            .to_ascii_lowercase();
        let s2_seg2_txt: String = res2
            .seg2_cues
            .iter()
            .take(30)
            .map(|c| c.text.as_str())
            .collect::<Vec<_>>()
            .join(" ")
            .to_ascii_lowercase();
        assert!(
            s2_seg1_txt.contains("rumah pohon")
                || s2_seg1_txt.contains("bosan")
                || s2_seg1_txt.contains("ketiga"),
            "S1:E2 Segmen 1 must be The Third, got: {s2_seg1_txt}"
        );
        assert!(
            s2_seg2_txt.contains("robinson")
                || s2_seg2_txt.contains("utang")
                || s2_seg2_txt.contains("menyelamatkan"),
            "S1:E2 Segmen 2 must be The Debt (not The Painting!), got: {s2_seg2_txt}"
        );
    }

    #[test]
    fn discover_params_and_page_parsing_cover_all_filters_and_anime_combo() {
        let filters = CinemaDiscoverFilters {
            media: CinemaDiscoverMediaFilter::Anime,
            sort: CinemaDiscoverSort::Rating,
            genre_id: Some(18),
            year: Some(2024),
            origin_country: Some("jp".to_owned()),
            platform_id: Some("crunchyroll".to_owned()),
            min_rating: Some(7.5),
        };
        let params = build_discover_params(&filters, "tv", true, 2);
        let find = |k: &str| {
            params
                .iter()
                .find(|(pk, _)| pk == k)
                .map(|(_, pv)| pv.as_str())
        };
        assert_eq!(find("sort_by"), Some("vote_average.desc"));
        assert_eq!(find("vote_count.gte"), Some("40"));
        assert_eq!(find("vote_average.gte"), Some("7.5"));
        assert_eq!(find("with_original_language"), Some("ja"));
        assert_eq!(find("with_genres"), Some("16,18"));
        assert_eq!(find("first_air_date_year"), Some("2024"));
        assert_eq!(find("with_origin_country"), Some("JP"));
        assert_eq!(find("with_watch_providers"), Some("283"));
        assert_eq!(find("watch_region"), Some("ID"));
        assert_eq!(find("with_watch_monetization_types"), Some("flatrate"));
        assert_eq!(find("page"), Some("2"));

        let mv_json = serde_json::json!({
            "page": 1,
            "total_pages": 12,
            "total_results": 230,
            "results": [
                { "id": 10, "title": "Movie A", "overview": "", "vote_average": 8.0, "genre_ids": [28] },
                { "id": 20, "title": "Movie B", "overview": "", "vote_average": 7.5, "genre_ids": [18] }
            ]
        });
        let tv_json = serde_json::json!({
            "page": 1,
            "total_pages": 25,
            "total_results": 490,
            "results": [
                { "id": 30, "name": "Series X", "overview": "", "vote_average": 8.4, "genre_ids": [18] }
            ]
        });
        let mv_page = parse_tmdb_discover_page(&mv_json, CinemaMediaType::Movie, 1);
        let tv_page = parse_tmdb_discover_page(&tv_json, CinemaMediaType::Tv, 1);
        let combined = interleave_discover_pages(mv_page, tv_page, 1);
        assert_eq!(combined.total_pages, 25);
        assert_eq!(combined.total_results, 720);
        assert_eq!(combined.items.len(), 3);
        assert_eq!(combined.items[0].tmdb_id, 10);
        assert_eq!(combined.items[1].tmdb_id, 30);
        assert_eq!(combined.items[2].tmdb_id, 20);
    }

    #[test]
    fn title_detail_reviews_and_origin_countries_parse_safely() {
        let long_review = format!("{}😀", "A".repeat(1250));
        let movie_json = serde_json::json!({
            "production_countries": [
                { "iso_3166_1": "US", "name": "United States" },
                { "iso_3166_1": "GB", "name": "United Kingdom" }
            ],
            "reviews": {
                "results": [
                    { "author": "Empty", "content": "   " },
                    {
                        "author": "Savero",
                        "author_details": { "rating": 9.0 },
                        "content": long_review,
                        "created_at": "2026-01-10T12:00:00Z",
                        "url": "https://www.themoviedb.org/review/1"
                    }
                ]
            }
        });
        assert_eq!(
            extract_origin_countries(&movie_json, CinemaMediaType::Movie),
            vec!["US".to_owned(), "GB".to_owned()]
        );
        let reviews = parse_tmdb_reviews(&movie_json);
        assert_eq!(reviews.len(), 1);
        assert_eq!(reviews[0].author, "Savero");
        assert_eq!(reviews[0].rating, Some(9.0));
        assert!(reviews[0].content.chars().count() <= 1200);
        assert!(reviews[0].content.ends_with('…'));

        let tv_json = serde_json::json!({
            "origin_country": ["jp", "US"]
        });
        assert_eq!(
            extract_origin_countries(&tv_json, CinemaMediaType::Tv),
            vec!["JP".to_owned(), "US".to_owned()]
        );
    }

    #[test]
    fn multi_column_subtitle_catalog_preserves_all_languages_and_ranks_correctly() {
        assert_eq!(normalize_subtitle_lang_code("ind").as_deref(), Some("id"));
        assert_eq!(normalize_subtitle_lang_code("jpn").as_deref(), Some("ja"));
        assert_eq!(normalize_subtitle_lang_code("kor").as_deref(), Some("ko"));
        assert_eq!(
            normalize_subtitle_lang_code("Chinese (Simplified)").as_deref(),
            Some("zh")
        );
        assert_eq!(
            normalize_subtitle_lang_code("pt-BR").as_deref(),
            Some("pt")
        );

        let vf_entries = vec![
            VidFastSubEntry {
                id: Some("es1".into()),
                url: Some("https://subs.example/es1.srt".into()),
                language: Some("es".into()),
                display: Some("Spanish".into()),
                file_name: Some("Show.S01E01.es.srt".into()),
                download_count: Some(420),
                is_hearing_impaired: Some(false),
            },
            VidFastSubEntry {
                id: Some("ja1".into()),
                url: Some("https://subs.example/ja1.srt".into()),
                language: Some("ja".into()),
                display: Some("Japanese".into()),
                file_name: Some("Show.S01E01.ja.srt".into()),
                download_count: Some(250),
                is_hearing_impaired: Some(false),
            },
            VidFastSubEntry {
                id: Some("ko1".into()),
                url: Some("https://subs.example/ko1.srt".into()),
                language: Some("ko".into()),
                display: Some("Korean".into()),
                file_name: Some("Show.S01E01.ko.srt".into()),
                download_count: Some(300),
                is_hearing_impaired: Some(false),
            },
            VidFastSubEntry {
                id: Some("id_hi".into()),
                url: Some("https://subs.example/id_hi.srt".into()),
                language: Some("id".into()),
                display: Some("Indonesian".into()),
                file_name: Some("Show.S01E01.HI.id.srt".into()),
                download_count: Some(9000),
                is_hearing_impaired: Some(true),
            },
            VidFastSubEntry {
                id: Some("id_clean".into()),
                url: Some("https://subs.example/id_clean.srt".into()),
                language: Some("id".into()),
                display: Some("Indonesian".into()),
                file_name: Some("Show.S01E01.id.srt".into()),
                download_count: Some(1200),
                is_hearing_impaired: Some(false),
            },
            VidFastSubEntry {
                id: Some("fr1".into()),
                url: Some("https://subs.example/fr1.srt".into()),
                language: Some("fr".into()),
                display: Some("French".into()),
                file_name: Some("Show.S01E01.fr.srt".into()),
                download_count: Some(100),
                is_hearing_impaired: Some(false),
            },
        ];

        let curated = curate_vidfast_subtitle_tracks(vf_entries, None, None);
        let langs: Vec<&str> = curated.iter().map(|t| t.language_code.as_str()).collect();
        assert_eq!(langs, vec!["id", "id", "ko", "ja", "es", "fr"]);
        assert!(!curated[0].is_hearing_impaired);
        assert_eq!(curated[0].download_count, Some(1200));
        assert!(curated[1].is_hearing_impaired);
        assert_eq!(curated[1].download_count, Some(9000));

        // Verify per-language caps (max 8 for id/en, max 6 for other languages) & Stremio HI + match_score
        let mut stremio_entries = Vec::new();
        for i in 0..10 {
            stremio_entries.push(StremioSubEntry {
                id: Some(format!("id_{i}")),
                url: Some(format!("https://subs.example/os_id_{i}.srt")),
                lang: Some("ind".into()),
                subtitle_file_name: Some(if i == 9 {
                    "Gumball.S01E02.The.Responsible.id.srt".into()
                } else {
                    format!("Gumball.S01E02.HI.id.{i}.srt")
                }),
                movie_release_name: None,
            });
        }
        for i in 0..8 {
            stremio_entries.push(StremioSubEntry {
                id: Some(format!("ja_{i}")),
                url: Some(format!("https://subs.example/os_ja_{i}.srt")),
                lang: Some("jpn".into()),
                subtitle_file_name: Some(format!("Gumball.S01E02.ja.{i}.srt")),
                movie_release_name: None,
            });
        }
        let stremio_curated = curate_subtitle_tracks(
            "os3",
            "opensubtitles",
            stremio_entries,
            Some("The Responsible"),
            None,
        );
        let id_count = stremio_curated
            .iter()
            .filter(|t| t.language_code == "id")
            .count();
        let ja_count = stremio_curated
            .iter()
            .filter(|t| t.language_code == "ja")
            .count();
        assert_eq!(id_count, 8);
        assert_eq!(ja_count, 6);
        assert_eq!(stremio_curated[0].id, "os3:id_9");
        assert!(stremio_curated[0].match_score >= 100);
        assert!(!stremio_curated[0].is_hearing_impaired);
        assert!(stremio_curated[1].is_hearing_impaired);
    }
}
