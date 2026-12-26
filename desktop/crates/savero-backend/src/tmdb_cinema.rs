//! Pure Rust TMDB v3/v4 Cinema Catalog, Titled Backdrop & PNG Logo Cache,
//! Concurrent Streaming Provider Latency Prober, and OpenSubtitles v3/v2 Auto-Subtitle Cascade.

use crate::error::{BackendError, BackendResult};
use futures_util::future::join_all;
use reqwest::Client;
use savero_core::config::AppConfig;
use savero_core::embed_providers::provider_origin_url;
use savero_core::models::{
    CinemaCardArtwork, CinemaCastMember, CinemaCatalogItem, CinemaEpisodeItem, CinemaMediaType,
    CinemaPlaybackItem, CinemaTitleDetail, EmbedProviderId, ProviderHealth, resolve_tmdb_image,
};
use savero_core::subtitles::{CinemaExternalSubtitleTrack, CinemaSubtitleCue, parse_subtitles};
use serde::Deserialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use std::time::Instant;
use tokio::sync::RwLock;

#[derive(Debug, Deserialize)]
struct StremioSubResponse {
    subtitles: Option<Vec<StremioSubEntry>>,
}

#[derive(Debug, Deserialize)]
struct StremioSubEntry {
    id: Option<String>,
    url: Option<String>,
    lang: Option<String>,
}

#[derive(Clone)]
pub struct TmdbCinemaClient {
    http: Client,
    probe_http: Client,
    api_key: String,
    artwork_cache: Arc<RwLock<HashMap<(CinemaMediaType, i64), CinemaCardArtwork>>>,
}

impl TmdbCinemaClient {
    #[must_use]
    pub fn new(config: &AppConfig) -> Self {
        let http = Client::builder()
            .timeout(std::time::Duration::from_secs(15))
            .user_agent("SaveroSoffieDesktop/0.2")
            .build()
            .unwrap_or_else(|_| Client::new());
        let probe_http = Client::builder()
            .timeout(std::time::Duration::from_millis(3200))
            .user_agent("SaveroSoffieDesktop/0.2")
            .build()
            .unwrap_or_else(|_| Client::new());
        Self {
            http,
            probe_http,
            api_key: config
                .tmdb_api_key
                .trim()
                .trim_matches('"')
                .trim_matches('\'')
                .to_owned(),
            artwork_cache: Arc::new(RwLock::new(HashMap::new())),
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

    pub async fn search_multi(&self, query: &str) -> BackendResult<Vec<CinemaCatalogItem>> {
        let q = query.trim();
        if q.is_empty() {
            return Ok(Vec::new());
        }
        let json = self.get_tmdb("search/multi", &[("query", q)]).await?;
        Ok(parse_tmdb_list(&json, None))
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
        let json = self
            .get_tmdb(
                &format!("{kind}/{tmdb_id}"),
                &[
                    ("append_to_response", "images,videos"),
                    ("include_image_language", "en,id,null"),
                ],
            )
            .await
            .ok()?;

        let art = CinemaCardArtwork {
            titled_backdrop_url: extract_titled_backdrop(&json),
            logo_url: extract_best_logo(&json),
            trailer_youtube_key: extract_youtube_trailer_key(&json),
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

        let params = [
            (
                "append_to_response",
                "credits,videos,external_ids,recommendations,similar,images",
            ),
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
                let alt_json = self
                    .get_tmdb(&format!("{fallback_kind}/{tmdb_id}"), &params)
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
        let genres = json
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
                    .take(12)
                    .filter_map(|m| {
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
                            name,
                            character,
                            profile_url,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();

        let trailer_youtube_key = extract_youtube_trailer_key(&json);

        // Cache artwork immediately for reuse across rows & Pause Screen
        self.artwork_cache.write().await.insert(
            (resolved_type, tmdb_id),
            CinemaCardArtwork {
                titled_backdrop_url,
                logo_url: logo_url.clone(),
                trailer_youtube_key: trailer_youtube_key.clone(),
            },
        );

        let total_seasons = json
            .get("number_of_seasons")
            .and_then(|v| v.as_i64())
            .map(|n| n as i32);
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
                release_year,
                vote_average,
                runtime_minutes,
                genres,
                cast,
                trailer_youtube_key,
                total_seasons,
                total_episodes,
                seasons,
                episodes,
            },
            related,
        ))
    }

    pub async fn fetch_season_episodes(
        &self,
        tmdb_id: i64,
        season_number: i32,
    ) -> BackendResult<Vec<CinemaEpisodeItem>> {
        let json = self
            .get_tmdb(&format!("tv/{tmdb_id}/season/{season_number}"), &[])
            .await?;
        let eps = json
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
        Ok(eps)
    }

    /// Free OpenSubtitles v3 -> v2 Stremio external subtitle fallback (ID -> EN priority, zero Wyzie).
    pub async fn fetch_external_subtitles(
        &self,
        item: &CinemaPlaybackItem,
    ) -> Vec<CinemaExternalSubtitleTrack> {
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
                "subtitles/series/{imdb_id}:{}:{}.json",
                item.season.max(1),
                item.episode.max(1)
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
            let curated = curate_subtitle_tracks(prefix, entries);
            if !curated.is_empty() {
                return curated;
            }
        }
        Vec::new()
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
) -> Vec<CinemaExternalSubtitleTrack> {
    const GROUPS: [(&[&str], &str, &str, usize); 4] = [
        (&["ind", "id", "indonesian"], "id", "Indonesian", 3),
        (&["eng", "en", "english"], "en", "English", 3),
        (&["msa", "may", "ms", "malay"], "ms", "Malay", 2),
        (&["jpn", "ja", "kor", "ko"], "other", "Original", 1),
    ];

    let mut out = Vec::new();
    let mut seen_urls = HashSet::new();

    for (codes, code, name, max_alt) in GROUPS {
        let mut count = 0usize;
        for (idx, e) in entries.iter().enumerate() {
            if count >= max_alt {
                break;
            }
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
            if !matches || !seen_urls.insert(url.to_owned()) {
                continue;
            }
            count += 1;
            let suffix = if count > 1 {
                format!(" #{count}")
            } else {
                String::new()
            };
            let id =
                e.id.as_deref()
                    .filter(|s| !s.is_empty())
                    .map(|s| format!("{prefix}:{s}"))
                    .unwrap_or_else(|| format!("{prefix}:{code}:{idx}"));
            out.push(CinemaExternalSubtitleTrack {
                id,
                language_code: code.to_owned(),
                label: format!("{name}{suffix}"),
                url: url.to_owned(),
            });
        }
    }
    out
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
