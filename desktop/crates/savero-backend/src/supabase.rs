//! Typed async Supabase PostgREST, Storage (batch signed URLs), and Edge Functions client.

use crate::error::{BackendError, BackendResult};
use chrono::Utc;
use reqwest::Client;
use savero_core::config::AppConfig;
use savero_core::models::{
    AnimeFillerKind, CallSessionRecord, ChatMessageRecord, ChatRichCard, CinemaAnimeFillerData,
    CinemaCardArtwork, CinemaCatalogItem, CinemaCommentRow, CinemaCriticReviews, CinemaDanmakuRow,
    CinemaMediaType, CinemaPlaybackItem, CinemaSubtitleSyncRecord, CinemaTheatricalEntry,
    CinemaWatchProgressRow, CinemaWatchSessionRow, CoupleMusicTrackRow, CoupleProfile,
    CoupleReminderItem, CycleRecord, DailyCheckin, DailyHeartProgressRow, GalleryMemoryItem,
    LiveKitTokenResponse, MusicListeningStateRow, MusicPlayHistoryRow, MusicPlaylistRow,
    MusicTrack, StreakRestoreRecord, WishlistPlace, WorkShiftRecord,
};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use tokio::sync::RwLock;

const CHAT_SELECT_COLS: &str = "id,thread_id,sender_role,body,thought_summary,card_json,created_at,message_kind,delivered_at,read_at,reply_to_id,reply_preview_sender,reply_preview_body,reactions,is_pinned,pinned_at,starred_by,deleted_for,deleted_for_everyone,attachment_path,attachment_name,attachment_mime,attachment_size,attachment_duration,thumb_path";

#[derive(Debug, Deserialize)]
struct SignedUrlItem {
    path: Option<String>,
    #[serde(rename = "signedURL")]
    signed_url: Option<String>,
}

#[derive(Debug, Deserialize)]
struct SharedMediaRow {
    kind: String,
    tmdb_id: i64,
    payload: serde_json::Value,
}

#[derive(Debug, Deserialize)]
struct PayloadWrapper<T> {
    id: Option<String>,
    payload: T,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MimoAgentResponse {
    pub reply: Option<String>,
    pub message: Option<String>,
    pub card: Option<ChatRichCard>,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MorningBriefingResponse {
    pub ok: Option<bool>,
    pub headline: Option<String>,
    pub summary: Option<String>,
    pub body: Option<String>,
    pub message: Option<String>,
    pub highlights: Option<Vec<String>>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SubtitleSyncResponse {
    pub ok: Option<bool>,
    pub status: Option<String>,
    pub offset_sec: Option<f64>,
    pub confidence: Option<f64>,
    pub matched_count: Option<u32>,
    pub sample_spoken: Option<String>,
    pub sample_cue: Option<String>,
    pub transcript: Option<String>,
    pub language: Option<String>,
    pub reason: Option<String>,
    pub error: Option<String>,
}

/// Complete 1-query daily Cinema Home catalog snapshot served from `public.cinema_home_shelves`
/// (replaces 90–140 client-side TMDB startup calls with a single lightweight Supabase GET).
#[derive(Debug, Clone, Default)]
pub struct CinemaHomeShelvesPayload {
    pub synced_day: String,
    pub trending_movies: Vec<CinemaCatalogItem>,
    pub trending_tv: Vec<CinemaCatalogItem>,
    pub popular_anime: Vec<CinemaCatalogItem>,
    pub seasonal_id: Option<String>,
    pub seasonal_items: Vec<CinemaCatalogItem>,
    pub platform_catalogs: HashMap<String, Vec<CinemaCatalogItem>>,
    pub artworks: HashMap<(CinemaMediaType, i64), CinemaCardArtwork>,
}

#[derive(Debug, Deserialize)]
struct HomeShelfDbRow {
    shelf_key: String,
    #[serde(default)]
    season_id: Option<String>,
    #[serde(default)]
    items: Vec<HomeShelfItemJson>,
    #[serde(default)]
    synced_day: String,
}

#[derive(Debug, Deserialize)]
struct HomeShelfItemJson {
    tmdb_id: i64,
    #[serde(default)]
    media_type: String,
    #[serde(default)]
    title: String,
    #[serde(default)]
    overview: String,
    #[serde(default)]
    poster_path: Option<String>,
    #[serde(default)]
    backdrop_path: Option<String>,
    #[serde(default)]
    release_year: Option<i32>,
    #[serde(default)]
    vote_average: f64,
    #[serde(default)]
    genre_ids: Vec<i32>,
    #[serde(default)]
    titled_backdrop_url: Option<String>,
    #[serde(default)]
    logo_url: Option<String>,
    #[serde(default)]
    trailer_youtube_key: Option<String>,
    #[serde(default)]
    certification: Option<String>,
    #[serde(default)]
    runtime_minutes: Option<i32>,
    #[serde(default)]
    seasons_count: Option<i32>,
    #[serde(default)]
    genres: Vec<String>,
}

fn parse_cinema_home_shelves_rows(rows: Vec<HomeShelfDbRow>) -> CinemaHomeShelvesPayload {
    let mut out = CinemaHomeShelvesPayload::default();
    for row in rows {
        if out.synced_day.is_empty() && !row.synced_day.trim().is_empty() {
            out.synced_day = row.synced_day.trim().to_owned();
        }
        let mut parsed_items = Vec::with_capacity(row.items.len());
        for raw in row.items {
            if raw.tmdb_id <= 0 || raw.title.trim().is_empty() {
                continue;
            }
            let mt = CinemaMediaType::from_db(&raw.media_type);
            let has_meta = raw.titled_backdrop_url.is_some()
                || raw.logo_url.is_some()
                || raw.trailer_youtube_key.is_some()
                || raw.certification.is_some()
                || raw.runtime_minutes.is_some()
                || raw.seasons_count.is_some()
                || !raw.genres.is_empty();
            if has_meta {
                let entry = out.artworks.entry((mt, raw.tmdb_id)).or_default();
                if entry.titled_backdrop_url.is_none() {
                    entry.titled_backdrop_url = raw.titled_backdrop_url.clone();
                }
                if entry.logo_url.is_none() {
                    entry.logo_url = raw.logo_url.clone();
                }
                if entry.trailer_youtube_key.is_none() {
                    entry.trailer_youtube_key = raw.trailer_youtube_key.clone();
                }
                if entry.certification.is_none() {
                    entry.certification = raw.certification.clone();
                }
                if entry.runtime_minutes.is_none() {
                    entry.runtime_minutes = raw.runtime_minutes;
                }
                if entry.seasons_count.is_none() {
                    entry.seasons_count = raw.seasons_count;
                }
                if entry.genres.is_empty() && !raw.genres.is_empty() {
                    entry.genres = raw.genres.clone();
                }
            }
            parsed_items.push(CinemaCatalogItem {
                tmdb_id: raw.tmdb_id,
                media_type: mt,
                title: raw.title,
                overview: raw.overview,
                poster_path: raw.poster_path,
                backdrop_path: raw.backdrop_path,
                release_year: raw.release_year,
                vote_average: raw.vote_average,
                genre_ids: raw.genre_ids,
                reason_tag: None,
                titled_backdrop_url: raw.titled_backdrop_url,
                logo_url: raw.logo_url,
                trailer_youtube_key: raw.trailer_youtube_key,
                quality_label: None,
                latest_season: None,
                latest_episode: None,
            });
        }
        if parsed_items.is_empty() {
            continue;
        }
        match row.shelf_key.as_str() {
            "trending_movies" => out.trending_movies = parsed_items,
            "trending_tv" => out.trending_tv = parsed_items,
            "popular_anime" => out.popular_anime = parsed_items,
            k if k.starts_with("platform:") => {
                if let Some(pid) = k.strip_prefix("platform:")
                    && !pid.is_empty()
                {
                    out.platform_catalogs.insert(pid.to_owned(), parsed_items);
                }
            }
            k if k.starts_with("seasonal:") => {
                let sid = row
                    .season_id
                    .filter(|s| !s.trim().is_empty())
                    .or_else(|| k.strip_prefix("seasonal:").map(str::to_owned));
                out.seasonal_id = sid;
                out.seasonal_items = parsed_items;
            }
            _ => {}
        }
    }
    out
}

#[derive(Clone)]
pub struct SupabaseClient {
    http: Client,
    config: AppConfig,
    access_token: Arc<RwLock<String>>,
}

impl SupabaseClient {
    #[must_use]
    pub fn new(config: AppConfig, access_token: String) -> Self {
        Self {
            http: crate::http_pool::shared_http_client(),
            config,
            access_token: Arc::new(RwLock::new(access_token)),
        }
    }

    pub async fn set_access_token(&self, token: String) {
        let mut guard = self.access_token.write().await;
        *guard = token;
    }

    async fn bearer(&self) -> String {
        self.access_token.read().await.clone()
    }

    async fn resolve_token(&self, access_token: &str) -> String {
        let trimmed = access_token.trim();
        if trimmed.is_empty() {
            self.bearer().await
        } else {
            trimmed.to_owned()
        }
    }

    async fn get_json_with_token<T: DeserializeOwned>(
        &self,
        access_token: &str,
        path_and_query: &str,
    ) -> BackendResult<T> {
        let token = self.resolve_token(access_token).await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .get(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .header("Accept", "application/json")
            .send()
            .await?;
        decode_response(resp).await
    }

    async fn post_json_with_token<B: Serialize, T: DeserializeOwned>(
        &self,
        access_token: &str,
        path_and_query: &str,
        prefer: &str,
        body: &B,
    ) -> BackendResult<T> {
        let token = self.resolve_token(access_token).await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .header("Prefer", prefer)
            .json(body)
            .send()
            .await?;
        decode_response(resp).await
    }

    async fn post_no_body_with_token<B: Serialize>(
        &self,
        access_token: &str,
        path_and_query: &str,
        prefer: &str,
        body: &B,
    ) -> BackendResult<()> {
        let token = self.resolve_token(access_token).await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .header("Prefer", prefer)
            .json(body)
            .send()
            .await?;
        ensure_ok(resp).await
    }

    async fn patch_no_body_with_token<B: Serialize>(
        &self,
        access_token: &str,
        path_and_query: &str,
        body: &B,
    ) -> BackendResult<()> {
        let token = self.resolve_token(access_token).await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .patch(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .json(body)
            .send()
            .await?;
        ensure_ok(resp).await
    }

    async fn get_json<T: DeserializeOwned>(&self, path_and_query: &str) -> BackendResult<T> {
        let token = self.bearer().await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .get(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .header("Accept", "application/json")
            .send()
            .await?;
        decode_response(resp).await
    }

    async fn post_json<B: Serialize, T: DeserializeOwned>(
        &self,
        path_and_query: &str,
        prefer: &str,
        body: &B,
    ) -> BackendResult<T> {
        let token = self.bearer().await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .header("Prefer", prefer)
            .json(body)
            .send()
            .await?;
        decode_response(resp).await
    }

    async fn patch_no_body<B: Serialize>(
        &self,
        path_and_query: &str,
        body: &B,
    ) -> BackendResult<()> {
        let token = self.bearer().await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .patch(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .json(body)
            .send()
            .await?;
        ensure_ok(resp).await
    }

    async fn delete_req(&self, path_and_query: &str) -> BackendResult<()> {
        let token = self.bearer().await;
        let url = format!("{}/rest/v1/{path_and_query}", self.config.supabase_url);
        let resp = self
            .http
            .delete(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .send()
            .await?;
        ensure_ok(resp).await
    }

    pub async fn invoke_edge_function<B: Serialize, T: DeserializeOwned>(
        &self,
        slug: &str,
        body: &B,
        timeout_secs: u64,
    ) -> BackendResult<T> {
        let token = self.bearer().await;
        let url = format!("{}/functions/v1/{slug}", self.config.supabase_url);
        let resp = self
            .http
            .post(&url)
            .timeout(std::time::Duration::from_secs(timeout_secs))
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .json(body)
            .send()
            .await?;
        decode_response(resp).await
    }

    /// Batch signs private storage object paths in 1 HTTP call.
    pub async fn sign_storage_paths(
        &self,
        bucket: &str,
        paths: &[String],
    ) -> HashMap<String, String> {
        let mut out = HashMap::new();
        let mut unique = Vec::new();
        let mut seen = HashSet::new();
        for p in paths {
            let trimmed = p.trim();
            if trimmed.is_empty() {
                continue;
            }
            if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
                out.insert(trimmed.to_owned(), trimmed.to_owned());
                continue;
            }
            if seen.insert(trimmed.to_owned()) {
                unique.push(trimmed.to_owned());
            }
        }
        if unique.is_empty() {
            return out;
        }
        let token = self.bearer().await;
        let url = format!(
            "{}/storage/v1/object/sign/{bucket}",
            self.config.supabase_url
        );
        let Ok(resp) = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .json(&serde_json::json!({
                "expiresIn": 3600,
                "paths": unique,
            }))
            .send()
            .await
        else {
            return out;
        };
        if !resp.status().is_success() {
            return out;
        }
        let Ok(items) = resp.json::<Vec<SignedUrlItem>>().await else {
            return out;
        };
        for item in items {
            if let (Some(path), Some(signed)) = (item.path, item.signed_url) {
                let full = if signed.starts_with("http") {
                    signed
                } else {
                    format!("{}/storage/v1{signed}", self.config.supabase_url)
                };
                out.insert(path, full);
            }
        }
        out
    }

    // MARK: - Chat & Mimo

    pub async fn load_chat_messages(
        &self,
        thread_id: &str,
        limit: usize,
    ) -> BackendResult<Vec<ChatMessageRecord>> {
        let q = format!(
            "chat_messages?select={CHAT_SELECT_COLS}&thread_id=eq.{}&order=created_at.desc&limit={limit}",
            urlencoding::encode(thread_id)
        );
        let mut rows: Vec<ChatMessageRecord> = self.get_json(&q).await?;
        rows.reverse();

        let paths: Vec<String> = rows
            .iter()
            .flat_map(|r| {
                [r.attachment_path.clone(), r.thumb_path.clone()]
                    .into_iter()
                    .flatten()
            })
            .collect();
        let signed = self.sign_storage_paths("chat-attachments", &paths).await;
        for row in &mut rows {
            if let Some(p) = &row.attachment_path {
                row.signed_attachment_url = signed.get(p).cloned();
            }
            if let Some(t) = &row.thumb_path {
                row.signed_thumb_url = signed.get(t).cloned();
            }
        }
        Ok(rows)
    }

    pub async fn send_chat_message(
        &self,
        thread_id: &str,
        sender: CoupleProfile,
        body: &str,
        reply_to: Option<&ChatMessageRecord>,
        card: Option<&ChatRichCard>,
    ) -> BackendResult<ChatMessageRecord> {
        let kind = if card.is_some() { "card" } else { "text" };
        let payload = serde_json::json!({
            "thread_id": thread_id,
            "sender_role": sender.as_str(),
            "body": body,
            "message_kind": kind,
            "card_json": card,
            "reply_to_id": reply_to.map(|r| &r.id),
            "reply_preview_sender": reply_to.map(|r| &r.sender_role),
            "reply_preview_body": reply_to.map(|r| r.body.chars().take(120).collect::<String>()),
        });
        let rows: Vec<ChatMessageRecord> = self
            .post_json(
                &format!("chat_messages?select={CHAT_SELECT_COLS}"),
                "return=representation",
                &payload,
            )
            .await?;
        rows.into_iter()
            .next()
            .ok_or_else(|| BackendError::ApiStatus {
                status: 500,
                body: "empty chat insert response".into(),
            })
    }

    pub async fn mark_incoming_read(
        &self,
        thread_id: &str,
        my_profile: CoupleProfile,
    ) -> BackendResult<()> {
        let now = Utc::now().to_rfc3339();
        let q = format!(
            "chat_messages?thread_id=eq.{}&sender_role=neq.{}&read_at=is.null",
            urlencoding::encode(thread_id),
            urlencoding::encode(my_profile.as_str())
        );
        self.patch_no_body(&q, &serde_json::json!({ "read_at": now }))
            .await
    }

    pub async fn update_message_reactions(
        &self,
        message_id: &str,
        reactions: &HashMap<String, String>,
    ) -> BackendResult<()> {
        let q = format!("chat_messages?id=eq.{}", urlencoding::encode(message_id));
        self.patch_no_body(&q, &serde_json::json!({ "reactions": reactions }))
            .await
    }

    pub async fn clear_thread_for_me(
        &self,
        messages: &[ChatMessageRecord],
        my_profile: CoupleProfile,
    ) -> BackendResult<()> {
        let me = my_profile.as_str();
        for msg in messages {
            let mut list = msg.deleted_for.clone().unwrap_or_default();
            if !list.iter().any(|p| p.eq_ignore_ascii_case(me)) {
                list.push(me.to_owned());
                let q = format!("chat_messages?id=eq.{}", urlencoding::encode(&msg.id));
                let _ = self
                    .patch_no_body(&q, &serde_json::json!({ "deleted_for": list }))
                    .await;
            }
        }
        Ok(())
    }

    pub async fn invoke_mimo_agent(
        &self,
        prompt: &str,
        thread_id: &str,
        sender: CoupleProfile,
    ) -> BackendResult<MimoAgentResponse> {
        let body = serde_json::json!({
            "prompt": prompt,
            "threadId": thread_id,
            "senderProfile": sender.as_str(),
            "partnerDisplayName": sender.partner().as_str(),
            "locale": "id",
            "stream": false,
        });
        self.invoke_edge_function("mimo-agent", &body, 45).await
    }

    pub async fn fetch_morning_briefing(
        &self,
        profile: CoupleProfile,
    ) -> BackendResult<MorningBriefingResponse> {
        let body = serde_json::json!({
            "targetProfile": profile.as_str(),
            "force": false,
            "sendPush": false,
        });
        self.invoke_edge_function("mimo-briefing", &body, 30).await
    }

    // MARK: - LiveKit Call Signaling

    pub async fn fetch_livekit_token(
        &self,
        room_name: &str,
        profile: CoupleProfile,
    ) -> BackendResult<LiveKitTokenResponse> {
        let body = serde_json::json!({
            "roomName": room_name,
            "profile": profile.as_str(),
            "displayName": profile.as_str(),
        });
        self.invoke_edge_function("livekit-token", &body, 15).await
    }

    pub async fn create_call_session(
        &self,
        caller: CoupleProfile,
        is_video: bool,
    ) -> BackendResult<CallSessionRecord> {
        let now = Utc::now().to_rfc3339();
        let _ = self
            .patch_no_body(
                "call_sessions?status=in.(ringing,active)",
                &serde_json::json!({ "status": "ended", "ended_at": now, "updated_at": now }),
            )
            .await;

        let short_id = &uuid::Uuid::new_v4().to_string()[..8];
        let room_name = format!("ss-call-{short_id}");
        let payload = serde_json::json!({
            "room_name": room_name,
            "caller_profile": caller.as_str(),
            "callee_profile": caller.partner().as_str(),
            "is_video": is_video,
            "status": "ringing",
            "mimo_joined": false,
        });
        let rows: Vec<CallSessionRecord> = self
            .post_json("call_sessions?select=*", "return=representation", &payload)
            .await?;
        rows.into_iter()
            .next()
            .ok_or_else(|| BackendError::ApiStatus {
                status: 500,
                body: "failed to create call session".into(),
            })
    }

    pub async fn update_call_status(&self, call_id: &str, status: &str) -> BackendResult<()> {
        let now = Utc::now().to_rfc3339();
        let mut body = serde_json::json!({
            "status": status,
            "updated_at": now,
        });
        if status == "active" {
            body["answered_at"] = serde_json::json!(now);
        } else if matches!(status, "ended" | "declined" | "missed") {
            body["ended_at"] = serde_json::json!(now);
        }
        let q = format!("call_sessions?id=eq.{}", urlencoding::encode(call_id));
        self.patch_no_body(&q, &body).await
    }

    pub async fn fetch_active_call(&self) -> BackendResult<Option<CallSessionRecord>> {
        let rows: Vec<CallSessionRecord> = self
            .get_json(
                "call_sessions?select=*&status=in.(ringing,active)&order=started_at.desc&limit=1",
            )
            .await?;
        Ok(rows.into_iter().next())
    }

    // MARK: - Music Library & Listening State

    pub async fn load_couple_tracks(&self) -> BackendResult<Vec<CoupleMusicTrackRow>> {
        self.get_json("couple_music_tracks?select=*&order=created_at.desc&limit=250")
            .await
    }

    pub async fn load_playlists(&self) -> BackendResult<Vec<MusicPlaylistRow>> {
        self.get_json("couple_music_playlists?select=*&order=created_at.desc")
            .await
    }

    pub async fn add_couple_track(
        &self,
        playlist_name: &str,
        track: &MusicTrack,
        added_by: CoupleProfile,
        is_favorite: bool,
    ) -> BackendResult<()> {
        let payload = serde_json::json!({
            "playlist_name": playlist_name,
            "youtube_video_id": track.video_id(),
            "title": track.title,
            "artist": track.artist,
            "album": track.album,
            "duration_seconds": track.duration_seconds,
            "artwork_url": track.artwork_url,
            "added_by": added_by.as_str(),
            "is_favorite": is_favorite,
        });
        let _: serde_json::Value = self
            .post_json(
                "couple_music_tracks?on_conflict=playlist_name,youtube_video_id",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    pub async fn load_music_listening_states(&self) -> BackendResult<Vec<MusicListeningStateRow>> {
        self.get_json("music_listening_state?select=*").await
    }

    pub async fn upsert_music_listening_state(
        &self,
        profile: CoupleProfile,
        track: &MusicTrack,
        is_playing: bool,
        is_in_jam: bool,
        session_id: Option<&str>,
    ) -> BackendResult<()> {
        let payload = serde_json::json!({
            "profile": profile.as_str(),
            "youtube_video_id": track.video_id(),
            "title": track.title,
            "artist": track.artist,
            "album": track.album,
            "artwork_url": track.artwork_url,
            "duration_seconds": track.duration_seconds,
            "is_playing": is_playing,
            "is_in_jam": is_in_jam,
            "session_id": session_id,
            "updated_at": Utc::now().to_rfc3339(),
        });
        let _: serde_json::Value = self
            .post_json(
                "music_listening_state?on_conflict=profile",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    pub async fn load_music_play_history(
        &self,
        limit: usize,
    ) -> BackendResult<Vec<MusicPlayHistoryRow>> {
        self.get_json(&format!(
            "music_play_history?select=*&order=played_at.desc&limit={limit}"
        ))
        .await
    }

    pub async fn record_music_play(
        &self,
        profile: CoupleProfile,
        track: &MusicTrack,
    ) -> BackendResult<()> {
        let payload = serde_json::json!({
            "profile": profile.as_str(),
            "youtube_video_id": track.video_id(),
            "title": track.title,
            "artist": track.artist,
            "album": track.album,
            "artwork_url": track.artwork_url,
            "duration_seconds": track.duration_seconds,
        });
        let _: serde_json::Value = self
            .post_json("music_play_history", "return=minimal", &payload)
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    // MARK: - Cinema (Continue Watching, My List, Comments)

    pub async fn load_cinema_watch_progress(
        &self,
        limit: usize,
    ) -> BackendResult<Vec<CinemaWatchProgressRow>> {
        self.get_json(&format!(
            "cinema_watch_progress?select=*&order=updated_at.desc&limit={limit}"
        ))
        .await
    }

    pub async fn upsert_cinema_watch_progress(
        &self,
        profile: CoupleProfile,
        item: &CinemaPlaybackItem,
        provider_id: &str,
        position_sec: f64,
        duration_sec: f64,
    ) -> BackendResult<()> {
        let completed = duration_sec > 60.0 && (position_sec / duration_sec) >= 0.92;
        let payload = serde_json::json!({
            "profile": profile.as_str(),
            "media_type": item.media_type.as_str(),
            "external_id": item.external_id(),
            "tmdb_id": item.tmdb_id,
            "imdb_id": item.imdb_id,
            "mal_id": item.mal_id,
            "title": item.title,
            "poster_path": item.poster_path,
            "season": item.season.max(1),
            "episode": item.episode.max(1),
            "anime_audio": item.anime_audio.map(|a| a.as_str()),
            "provider_id": provider_id,
            "position_sec": position_sec.max(0.0),
            "duration_sec": duration_sec.max(0.0),
            "completed": completed,
            "updated_at": Utc::now().to_rfc3339(),
        });
        let _: serde_json::Value = self
            .post_json(
                "cinema_watch_progress?on_conflict=profile,media_type,external_id",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    pub async fn load_cinema_my_list(&self) -> BackendResult<Vec<CinemaCatalogItem>> {
        let rows: Vec<SharedMediaRow> = self
            .get_json("shared_media_catalog?select=kind,tmdb_id,payload&kind=in.(movie,tv,anime)&order=updated_at.desc&limit=80")
            .await?;
        let mut items = Vec::with_capacity(rows.len());
        for row in rows {
            let p = &row.payload;
            let title = p
                .get("title")
                .or_else(|| p.get("name"))
                .and_then(|v| v.as_str())
                .unwrap_or("Untitled")
                .to_owned();
            let poster = p
                .get("posterUrl")
                .or_else(|| p.get("poster_path"))
                .and_then(|v| v.as_str())
                .map(str::to_owned);
            let backdrop = p
                .get("backdropUrl")
                .or_else(|| p.get("backdrop_path"))
                .and_then(|v| v.as_str())
                .map(str::to_owned);
            let overview = p
                .get("overview")
                .or_else(|| p.get("synopsis"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_owned();
            let vote = p
                .get("rating")
                .or_else(|| p.get("vote_average"))
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0);
            let year = p.get("year").and_then(|v| v.as_i64()).map(|y| y as i32);
            items.push(CinemaCatalogItem {
                tmdb_id: row.tmdb_id,
                media_type: CinemaMediaType::from_db(&row.kind),
                title,
                overview,
                poster_path: poster,
                backdrop_path: backdrop,
                release_year: year,
                vote_average: vote,
                genre_ids: Vec::new(),
                reason_tag: Some("My List".to_owned()),
                titled_backdrop_url: None,
                logo_url: None,
                trailer_youtube_key: None,
                quality_label: None,
                latest_season: None,
                latest_episode: None,
            });
        }
        Ok(items)
    }

    // MARK: - Server-Synced Recently Added (`cinema_recently_added`), Indonesia Theatrical (`cinema_theatrical_id`), & Shared Subtitle Sync (`cinema_subtitle_sync`)

    pub async fn load_cinema_recently_added(
        &self,
    ) -> BackendResult<(Vec<CinemaCatalogItem>, Vec<CinemaCatalogItem>)> {
        #[derive(Debug, Deserialize)]
        struct RecentlyAddedDbRow {
            media_type: String,
            tmdb_id: i64,
            title: String,
            #[serde(default)]
            overview: String,
            poster_path: Option<String>,
            backdrop_path: Option<String>,
            titled_backdrop_url: Option<String>,
            logo_url: Option<String>,
            release_year: i32,
            #[serde(default)]
            vote_average: f64,
            #[serde(default)]
            genre_ids: Vec<i32>,
            quality_label: Option<String>,
            latest_season: Option<i32>,
            latest_episode: Option<i32>,
        }

        let rows: Vec<RecentlyAddedDbRow> = self
            .get_json(
                "cinema_recently_added?select=media_type,tmdb_id,title,overview,poster_path,backdrop_path,titled_backdrop_url,logo_url,release_year,vote_average,genre_ids,quality_label,latest_season,latest_episode&order=time_added.desc&limit=48",
            )
            .await?;

        let mut movies = Vec::with_capacity(24);
        let mut series = Vec::with_capacity(24);
        for row in rows {
            let mt = CinemaMediaType::from_db(&row.media_type);
            let item = CinemaCatalogItem {
                tmdb_id: row.tmdb_id,
                media_type: mt,
                title: row.title,
                overview: row.overview,
                poster_path: row.poster_path,
                backdrop_path: row.backdrop_path,
                release_year: Some(row.release_year),
                vote_average: row.vote_average,
                genre_ids: row.genre_ids,
                reason_tag: row.quality_label.clone(),
                titled_backdrop_url: row.titled_backdrop_url,
                logo_url: row.logo_url,
                trailer_youtube_key: None,
                quality_label: row.quality_label,
                latest_season: row.latest_season,
                latest_episode: row.latest_episode,
            };
            if mt == CinemaMediaType::Movie {
                movies.push(item);
            } else {
                series.push(item);
            }
        }
        Ok((movies, series))
    }

    pub async fn load_cinema_theatrical_id(&self) -> BackendResult<Vec<CinemaTheatricalEntry>> {
        self.get_json("cinema_theatrical_id?select=*&order=synced_at.desc&limit=64")
            .await
    }

    /// Loads ALL 11 pre-enriched daily Cinema Home shelves (`trending_movies`, `trending_tv`,
    /// `popular_anime`, active `seasonal:*`, and all 7 `platform:*` studios) in ONE single GET!
    pub async fn load_cinema_home_shelves(&self) -> BackendResult<CinemaHomeShelvesPayload> {
        let rows: Vec<HomeShelfDbRow> = self
            .get_json("cinema_home_shelves?select=shelf_key,season_id,items,synced_day&limit=20")
            .await?;
        Ok(parse_cinema_home_shelves_rows(rows))
    }

    pub async fn load_cinema_subtitle_sync(
        &self,
        media_type: &str,
        external_id: &str,
        season: i32,
        episode: i32,
        provider_id: &str,
    ) -> BackendResult<Option<CinemaSubtitleSyncRecord>> {
        let q = format!(
            "cinema_subtitle_sync?select=*&media_type=eq.{}&external_id=eq.{}&season=eq.{}&episode=eq.{}&provider_id=eq.{}&limit=1",
            urlencoding::encode(media_type),
            urlencoding::encode(external_id),
            season.max(1),
            episode.max(1),
            urlencoding::encode(provider_id),
        );
        let rows: Vec<CinemaSubtitleSyncRecord> = self.get_json(&q).await?;
        Ok(rows.into_iter().next())
    }

    pub async fn upsert_cinema_subtitle_sync(
        &self,
        record: &CinemaSubtitleSyncRecord,
    ) -> BackendResult<()> {
        let payload = serde_json::json!({
            "media_type": record.media_type,
            "external_id": record.external_id,
            "season": record.season.max(1),
            "episode": record.episode.max(1),
            "provider_id": record.provider_id,
            "subtitle_mode": record.subtitle_mode,
            "subtitle_source": record.subtitle_source,
            "subtitle_track_id": record.subtitle_track_id,
            "subtitle_url": record.subtitle_url,
            "subtitle_label": record.subtitle_label,
            "subtitle_lang": record.subtitle_lang,
            "subtitle_fingerprint": record.subtitle_fingerprint,
            "offset_sec": record.offset_sec.clamp(-60.0, 60.0),
            "scale": record.scale.clamp(0.85, 1.15),
            "sync_origin": record.sync_origin,
            "updated_by": record.updated_by,
            "updated_at": Utc::now().to_rfc3339(),
        });
        let _: serde_json::Value = self
            .post_json(
                "cinema_subtitle_sync?on_conflict=media_type,external_id,season,episode,provider_id",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    // MARK: - Critic Reviews Cache (`public.cinema_critic_cache`)

    /// Loads cached multi-source critic reviews for `(media_type, tmdb_id)` from `public.cinema_critic_cache`.
    pub async fn load_cinema_critic_cache(
        &self,
        access_token: &str,
        media_type: &str,
        tmdb_id: i64,
    ) -> BackendResult<Option<CinemaCriticReviews>> {
        if tmdb_id <= 0 {
            return Ok(None);
        }
        let normalized_media = CinemaMediaType::from_db(media_type).as_str();
        let q = format!(
            "cinema_critic_cache?select=*&media_type=eq.{}&tmdb_id=eq.{tmdb_id}&limit=1",
            urlencoding::encode(normalized_media),
        );
        let rows: Vec<CinemaCriticReviews> = self.get_json_with_token(access_token, &q).await?;
        Ok(rows.into_iter().next())
    }

    /// Upserts multi-source critic reviews into `public.cinema_critic_cache` (`on_conflict=media_type,tmdb_id`).
    pub async fn upsert_cinema_critic_cache(
        &self,
        access_token: &str,
        data: &CinemaCriticReviews,
    ) -> BackendResult<()> {
        if data.tmdb_id <= 0 {
            return Ok(());
        }
        let now_iso = Utc::now().to_rfc3339();
        let payload = build_cinema_critic_cache_payload(data, &now_iso);
        self.post_no_body_with_token(
            access_token,
            "cinema_critic_cache?on_conflict=media_type,tmdb_id",
            "resolution=merge-duplicates,return=minimal",
            &payload,
        )
        .await
    }

    // MARK: - Anime Filler Cache (`public.cinema_anime_filler_cache`)

    /// Loads cached anime episode filler classifications for `tmdb_id` from `public.cinema_anime_filler_cache`.
    pub async fn load_cinema_anime_filler_cache(
        &self,
        access_token: &str,
        tmdb_id: i64,
    ) -> BackendResult<Option<CinemaAnimeFillerData>> {
        if tmdb_id <= 0 {
            return Ok(None);
        }
        let q = format!("cinema_anime_filler_cache?select=*&tmdb_id=eq.{tmdb_id}&limit=1");
        let rows: Vec<CinemaAnimeFillerData> = self.get_json_with_token(access_token, &q).await?;
        Ok(rows.into_iter().next())
    }

    /// Upserts anime episode filler classifications into `public.cinema_anime_filler_cache` (`on_conflict=tmdb_id`).
    pub async fn upsert_cinema_anime_filler_cache(
        &self,
        access_token: &str,
        data: &CinemaAnimeFillerData,
    ) -> BackendResult<()> {
        if data.tmdb_id <= 0 {
            return Ok(());
        }
        let now_iso = Utc::now().to_rfc3339();
        let payload = build_cinema_anime_filler_cache_payload(data, &now_iso);
        self.post_no_body_with_token(
            access_token,
            "cinema_anime_filler_cache?on_conflict=tmdb_id",
            "resolution=merge-duplicates,return=minimal",
            &payload,
        )
        .await
    }

    // MARK: - Couple Watch Party Sessions (`public.cinema_watch_sessions`, 100% iOS parity)

    /// Creates a shared Couple Watch Party session row in `public.cinema_watch_sessions`.
    pub async fn create_cinema_watch_session(
        &self,
        access_token: &str,
        row: &CinemaWatchSessionRow,
    ) -> BackendResult<CinemaWatchSessionRow> {
        let now_iso = Utc::now().to_rfc3339();
        let payload = build_cinema_watch_session_insert_payload(row, &now_iso);
        let rows: Vec<CinemaWatchSessionRow> = self
            .post_json_with_token(
                access_token,
                "cinema_watch_sessions?select=*",
                "return=representation",
                &payload,
            )
            .await?;
        rows.into_iter()
            .next()
            .ok_or_else(|| BackendError::ApiStatus {
                status: 500,
                body: "empty watch session insert".into(),
            })
    }

    /// Updates playback state, episode coordinates, and provider for an active Watch Party session.
    #[allow(clippy::too_many_arguments)]
    pub async fn update_cinema_watch_session(
        &self,
        access_token: &str,
        session_id: &str,
        position_sec: f64,
        is_playing: bool,
        season: i32,
        episode: i32,
        provider_id: &str,
        updated_by: &str,
    ) -> BackendResult<()> {
        let trimmed_id = session_id.trim();
        if trimmed_id.is_empty() {
            return Ok(());
        }
        let now_iso = Utc::now().to_rfc3339();
        let payload = build_cinema_watch_session_update_payload(
            position_sec,
            is_playing,
            season,
            episode,
            provider_id,
            updated_by,
            &now_iso,
        );
        let q = format!(
            "cinema_watch_sessions?id=eq.{}",
            urlencoding::encode(trimmed_id)
        );
        self.patch_no_body_with_token(access_token, &q, &payload)
            .await
    }

    /// Marks an active Watch Party session as `"ended"` in `public.cinema_watch_sessions`.
    pub async fn end_cinema_watch_session(
        &self,
        access_token: &str,
        session_id: &str,
        updated_by: &str,
    ) -> BackendResult<()> {
        let trimmed_id = session_id.trim();
        if trimmed_id.is_empty() {
            return Ok(());
        }
        let now_iso = Utc::now().to_rfc3339();
        let payload = build_cinema_watch_session_end_payload(updated_by, &now_iso);
        let q = format!(
            "cinema_watch_sessions?id=eq.{}",
            urlencoding::encode(trimmed_id)
        );
        self.patch_no_body_with_token(access_token, &q, &payload)
            .await
    }

    /// Fetches a specific Watch Party session by `id` from `public.cinema_watch_sessions`.
    pub async fn fetch_cinema_watch_session(
        &self,
        access_token: &str,
        session_id: &str,
    ) -> BackendResult<Option<CinemaWatchSessionRow>> {
        let trimmed_id = session_id.trim();
        if trimmed_id.is_empty() {
            return Ok(None);
        }
        let q = format!(
            "cinema_watch_sessions?select=*&id=eq.{}&limit=1",
            urlencoding::encode(trimmed_id)
        );
        let rows: Vec<CinemaWatchSessionRow> = self.get_json_with_token(access_token, &q).await?;
        Ok(rows.into_iter().next())
    }

    /// Fetches the most recently updated active Watch Party session across Desktop and iOS.
    pub async fn fetch_latest_active_watch_session(
        &self,
        access_token: &str,
    ) -> BackendResult<Option<CinemaWatchSessionRow>> {
        let rows: Vec<CinemaWatchSessionRow> = self
            .get_json_with_token(
                access_token,
                "cinema_watch_sessions?select=*&status=eq.active&order=updated_at.desc&limit=1",
            )
            .await?;
        Ok(rows.into_iter().next())
    }

    pub async fn save_cinema_my_list_item(&self, item: &CinemaCatalogItem) -> BackendResult<()> {
        let payload = serde_json::json!({
            "kind": item.media_type.as_str(),
            "tmdb_id": item.tmdb_id,
            "payload": {
                "id": format!("{}-{}", item.media_type.as_str(), item.tmdb_id),
                "tmdbId": item.tmdb_id,
                "title": item.title,
                "overview": item.overview,
                "posterUrl": item.poster_url(),
                "backdropUrl": item.backdrop_url(),
                "year": item.release_year,
                "rating": item.vote_average,
                "status": "watchlist",
            },
            "updated_at": Utc::now().to_rfc3339(),
        });
        let _: serde_json::Value = self
            .post_json(
                "shared_media_catalog?on_conflict=kind,tmdb_id",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    pub async fn remove_cinema_my_list_item(
        &self,
        media_type: CinemaMediaType,
        tmdb_id: i64,
    ) -> BackendResult<()> {
        let q = format!(
            "shared_media_catalog?kind=eq.{}&tmdb_id=eq.{tmdb_id}",
            media_type.as_str()
        );
        self.delete_req(&q).await
    }

    pub async fn load_latest_cinema_comments(
        &self,
        limit: usize,
    ) -> BackendResult<Vec<CinemaCommentRow>> {
        self.get_json(&format!(
            "cinema_comments?select=*&order=created_at.desc&limit={limit}"
        ))
        .await
    }

    pub async fn load_cinema_comments_for(
        &self,
        media_type: &str,
        external_id: &str,
    ) -> BackendResult<Vec<CinemaCommentRow>> {
        let q = format!(
            "cinema_comments?select=*&media_type=eq.{}&external_id=eq.{}&order=created_at.desc&limit=40",
            urlencoding::encode(media_type),
            urlencoding::encode(external_id)
        );
        self.get_json(&q).await
    }

    pub async fn insert_cinema_comment(
        &self,
        profile: CoupleProfile,
        item: &CinemaPlaybackItem,
        body: &str,
    ) -> BackendResult<CinemaCommentRow> {
        self.insert_cinema_comment_with_time(profile, item, body, None)
            .await
    }

    pub async fn insert_cinema_comment_with_time(
        &self,
        profile: CoupleProfile,
        item: &CinemaPlaybackItem,
        body: &str,
        video_time_sec: Option<f64>,
    ) -> BackendResult<CinemaCommentRow> {
        let mut payload = serde_json::json!({
            "profile": profile.as_str(),
            "media_type": item.media_type.as_str(),
            "external_id": item.external_id(),
            "tmdb_id": item.tmdb_id,
            "mal_id": item.mal_id,
            "title": item.title,
            "poster_path": item.poster_path,
            "backdrop_path": item.backdrop_path,
            "season": (item.media_type != CinemaMediaType::Movie).then_some(item.season),
            "episode": (item.media_type != CinemaMediaType::Movie).then_some(item.episode),
            "body": body.trim(),
        });
        if let Some(t) = video_time_sec.filter(|v| v.is_finite() && *v >= 0.0)
            && let Some(obj) = payload.as_object_mut()
        {
            obj.insert("video_time_sec".to_owned(), serde_json::json!(t));
        }
        let rows: Vec<CinemaCommentRow> = self
            .post_json(
                "cinema_comments?select=*",
                "return=representation",
                &payload,
            )
            .await?;
        rows.into_iter()
            .next()
            .ok_or_else(|| BackendError::ApiStatus {
                status: 500,
                body: "empty comment insert".into(),
            })
    }

    pub async fn insert_cinema_comment_anchored(
        &self,
        profile: CoupleProfile,
        item: &CinemaPlaybackItem,
        body: &str,
        video_time_sec: Option<f64>,
        canonical_time_sec: Option<f64>,
    ) -> BackendResult<CinemaCommentRow> {
        let mut payload = serde_json::json!({
            "profile": profile.as_str(),
            "media_type": item.media_type.as_str(),
            "external_id": item.external_id(),
            "tmdb_id": item.tmdb_id,
            "mal_id": item.mal_id,
            "title": item.title,
            "poster_path": item.poster_path,
            "backdrop_path": item.backdrop_path,
            "season": (item.media_type != CinemaMediaType::Movie).then_some(item.season.max(1)),
            "episode": (item.media_type != CinemaMediaType::Movie).then_some(item.episode.max(1)),
            "body": body.trim(),
        });
        if let Some(obj) = payload.as_object_mut() {
            if let Some(t) = video_time_sec.filter(|v| v.is_finite() && *v >= 0.0) {
                obj.insert("video_time_sec".to_owned(), serde_json::json!(t));
            }
            if let Some(c) = canonical_time_sec.filter(|v| v.is_finite() && *v >= 0.0) {
                obj.insert("canonical_time_sec".to_owned(), serde_json::json!(c));
            }
        }
        let rows: Vec<CinemaCommentRow> = self
            .post_json(
                "cinema_comments?select=*",
                "return=representation",
                &payload,
            )
            .await?;
        rows.into_iter()
            .next()
            .ok_or_else(|| BackendError::ApiStatus {
                status: 500,
                body: "empty comment insert".into(),
            })
    }

    pub async fn delete_cinema_comment(&self, id: &str) -> BackendResult<()> {
        let q = format!("cinema_comments?id=eq.{}", urlencoding::encode(id));
        self.delete_req(&q).await
    }

    pub async fn clear_cinema_watch_progress(&self, profile: CoupleProfile) -> BackendResult<()> {
        let q = format!(
            "cinema_watch_progress?profile=eq.{}",
            urlencoding::encode(profile.as_str())
        );
        self.delete_req(&q).await
    }

    pub async fn delete_cinema_watch_progress_item(&self, id: &str) -> BackendResult<()> {
        let trimmed = id.trim();
        if trimmed.is_empty() {
            return Ok(());
        }
        let q = format!("cinema_watch_progress?id=eq.{}", urlencoding::encode(trimmed));
        self.delete_req(&q).await
    }

    // MARK: - Timestamped Floating Chibi Danmaku (`cinema_danmaku_messages`)

    pub async fn load_cinema_danmaku(
        &self,
        media_type: &str,
        external_id: &str,
        season: i32,
        episode: i32,
    ) -> BackendResult<Vec<CinemaDanmakuRow>> {
        let q = format!(
            "cinema_danmaku_messages?select=*&media_type=eq.{}&external_id=eq.{}&season=eq.{}&episode=eq.{}&order=video_time_sec.asc&limit=300",
            urlencoding::encode(media_type),
            urlencoding::encode(external_id),
            season.max(1),
            episode.max(1)
        );
        self.get_json(&q).await
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn insert_cinema_danmaku_v12(
        &self,
        profile: CoupleProfile,
        item: &CinemaPlaybackItem,
        video_time_sec: f64,
        canonical_time_sec: Option<f64>,
        body: &str,
        mood: &str,
        reply_to_id: Option<&str>,
        reply_to_profile: Option<&str>,
        reply_preview: Option<&str>,
    ) -> BackendResult<CinemaDanmakuRow> {
        let mut payload = serde_json::json!({
            "profile": profile.as_str(),
            "media_type": item.media_type.as_str(),
            "external_id": item.external_id(),
            "season": item.season.max(1),
            "episode": item.episode.max(1),
            "video_time_sec": video_time_sec.max(0.0),
            "body": body.trim(),
            "mood": mood,
        });
        if let Some(obj) = payload.as_object_mut() {
            if let Some(c) = canonical_time_sec.filter(|v| v.is_finite() && *v >= 0.0) {
                obj.insert("canonical_time_sec".to_owned(), serde_json::json!(c));
            }
            if let Some(rid) = reply_to_id.filter(|s| !s.trim().is_empty()) {
                obj.insert("reply_to_id".to_owned(), serde_json::json!(rid));
            }
            if let Some(rp) = reply_to_profile.filter(|s| !s.trim().is_empty()) {
                obj.insert("reply_to_profile".to_owned(), serde_json::json!(rp));
            }
            if let Some(rv) = reply_preview.filter(|s| !s.trim().is_empty()) {
                obj.insert("reply_preview".to_owned(), serde_json::json!(rv));
            }
        }
        let rows: Vec<CinemaDanmakuRow> = self
            .post_json(
                "cinema_danmaku_messages?select=*",
                "return=representation",
                &payload,
            )
            .await?;
        rows.into_iter()
            .next()
            .ok_or_else(|| BackendError::ApiStatus {
                status: 500,
                body: "empty danmaku insert".into(),
            })
    }

    pub async fn insert_cinema_danmaku(
        &self,
        profile: CoupleProfile,
        item: &CinemaPlaybackItem,
        video_time_sec: f64,
        body: &str,
        mood: &str,
    ) -> BackendResult<CinemaDanmakuRow> {
        self.insert_cinema_danmaku_v12(
            profile,
            item,
            video_time_sec,
            None,
            body,
            mood,
            None,
            None,
            None,
        )
        .await
    }

    pub async fn set_cinema_danmaku_pinned(&self, id: &str, is_pinned: bool) -> BackendResult<()> {
        let q = format!("cinema_danmaku_messages?id=eq.{}", urlencoding::encode(id));
        self.patch_no_body(&q, &serde_json::json!({ "is_pinned": is_pinned }))
            .await
    }

    pub async fn delete_cinema_danmaku(&self, id: &str) -> BackendResult<()> {
        let q = format!("cinema_danmaku_messages?id=eq.{}", urlencoding::encode(id));
        self.delete_req(&q).await
    }

    pub async fn delete_my_cinema_danmaku_for_episode(
        &self,
        profile: CoupleProfile,
        media_type: &str,
        external_id: &str,
        season: i32,
        episode: i32,
    ) -> BackendResult<()> {
        let q = format!(
            "cinema_danmaku_messages?profile=eq.{}&media_type=eq.{}&external_id=eq.{}&season=eq.{}&episode=eq.{}",
            urlencoding::encode(profile.as_str()),
            urlencoding::encode(media_type),
            urlencoding::encode(external_id),
            season.max(1),
            episode.max(1),
        );
        self.delete_req(&q).await
    }

    // MARK: - Us (Kita) & Agenda

    pub async fn load_daily_checkins(&self, limit: usize) -> BackendResult<Vec<DailyCheckin>> {
        let mut rows: Vec<DailyCheckin> = self
            .get_json(&format!(
                "daily_checkins?select=*&order=created_at.desc&limit={limit}"
            ))
            .await?;
        // Only sign the 36 most recent photo paths so loading 400 rows for real streak accuracy
        // stays blazing fast without signing hundreds of expired diary photos!
        let paths: Vec<String> = rows
            .iter()
            .filter_map(|r| r.thumb_path.clone().or_else(|| r.photo_path.clone()))
            .take(36)
            .collect();
        let signed = self.sign_storage_paths("daily-diary", &paths).await;
        for row in &mut rows {
            if let Some(p) = row.thumb_path.as_deref().or(row.photo_path.as_deref()) {
                row.signed_photo_url = signed.get(p).cloned();
            }
        }
        Ok(rows)
    }

    pub async fn load_daily_heart_history(
        &self,
        limit: usize,
    ) -> BackendResult<Vec<DailyHeartProgressRow>> {
        self.get_json(&format!(
            "profile_daily_heart_progress?select=profile,progress_date,percentage&order=progress_date.desc&limit={limit}"
        ))
        .await
    }

    pub async fn load_streak_restores(
        &self,
        limit: usize,
    ) -> BackendResult<Vec<StreakRestoreRecord>> {
        self.get_json(&format!(
            "streak_restores?select=missed_date,restored_by,restored_at&order=restored_at.desc&limit={limit}"
        ))
        .await
    }

    pub async fn restore_couple_streak(&self) -> BackendResult<()> {
        let _: serde_json::Value = self
            .post_json(
                "rpc/restore_couple_streak",
                "return=minimal",
                &serde_json::json!({}),
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    pub async fn load_gallery_memories(
        &self,
        limit: usize,
    ) -> BackendResult<Vec<GalleryMemoryItem>> {
        let mut rows: Vec<GalleryMemoryItem> = self
            .get_json(&format!(
                "couple_gallery_memories?select=*&order=created_at.desc&limit={limit}"
            ))
            .await?;
        let paths: Vec<String> = rows
            .iter()
            .map(|r| r.thumb_path.clone().unwrap_or_else(|| r.photo_path.clone()))
            .collect();
        let signed = self.sign_storage_paths("couple-memories", &paths).await;
        for row in &mut rows {
            let key = row.thumb_path.as_deref().unwrap_or(&row.photo_path);
            row.signed_photo_url = signed.get(key).cloned();
        }
        Ok(rows)
    }

    pub async fn load_heart_progress(
        &self,
        today_ymd: &str,
    ) -> BackendResult<Vec<DailyHeartProgressRow>> {
        self.get_json(&format!(
            "profile_daily_heart_progress?select=*&progress_date=eq.{}",
            urlencoding::encode(today_ymd)
        ))
        .await
    }

    pub async fn upsert_heart_progress(
        &self,
        profile: CoupleProfile,
        today_ymd: &str,
        percentage: f64,
    ) -> BackendResult<()> {
        let payload = serde_json::json!({
            "profile": profile.as_str(),
            "progress_date": today_ymd,
            "percentage": percentage.clamp(0.0, 100.0),
        });
        let _: serde_json::Value = self
            .post_json(
                "profile_daily_heart_progress?on_conflict=profile,progress_date",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    pub async fn load_work_shifts(&self) -> BackendResult<Vec<WorkShiftRecord>> {
        self.get_json("work_shifts?select=*&order=shift_date.asc&limit=60")
            .await
    }

    pub async fn delete_work_shift(&self, id: &str) -> BackendResult<()> {
        self.delete_req(&format!("work_shifts?id=eq.{}", urlencoding::encode(id)))
            .await
    }

    pub async fn load_reminders(&self) -> BackendResult<Vec<CoupleReminderItem>> {
        self.get_json("couple_reminders?select=*&order=fire_at.asc&limit=40")
            .await
    }

    pub async fn load_cycle_records(&self) -> BackendResult<Vec<CycleRecord>> {
        let wrapped: Vec<PayloadWrapper<CycleRecord>> = self
            .get_json("cycle_records?select=id,payload&order=updated_at.desc&limit=24")
            .await?;
        Ok(wrapped
            .into_iter()
            .map(|mut w| {
                if w.payload.id.is_empty()
                    && let Some(id) = w.id
                {
                    w.payload.id = id;
                }
                w.payload
            })
            .collect())
    }

    pub async fn load_wishlist_places(&self) -> BackendResult<Vec<WishlistPlace>> {
        let wrapped: Vec<PayloadWrapper<WishlistPlace>> = self
            .get_json("wishlist_places?select=id,payload&order=updated_at.desc&limit=80")
            .await?;
        Ok(wrapped
            .into_iter()
            .map(|mut w| {
                if w.payload.id.is_empty()
                    && let Some(id) = w.id
                {
                    w.payload.id = id;
                }
                w.payload
            })
            .collect())
    }

    pub async fn add_wishlist_place(&self, place: &WishlistPlace) -> BackendResult<()> {
        let payload = serde_json::json!({
            "id": place.id,
            "payload": place,
            "updated_at": Utc::now().to_rfc3339(),
        });
        let _: serde_json::Value = self
            .post_json(
                "wishlist_places?on_conflict=id",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    // MARK: - Per-Account Theme & Wallpaper Sync (`profile_theme_preferences`)

    pub async fn load_profile_theme(
        &self,
        profile: CoupleProfile,
    ) -> BackendResult<Option<savero_core::theme::DesktopThemeSettings>> {
        #[derive(Debug, Deserialize)]
        struct ProfileThemeRow {
            preset_id: String,
            theme_mode: String,
            light_primary_hex: String,
            dark_primary_hex: String,
            accent_hex: String,
            secondary_accent_hex: String,
            use_custom_surface: bool,
            custom_surface_hex: Option<String>,
            chat_wallpaper: String,
            wallpaper_dimming: f64,
        }
        let rows: Vec<ProfileThemeRow> = self
            .get_json(&format!(
                "profile_theme_preferences?select=*&profile=eq.{}&limit=1",
                urlencoding::encode(profile.as_str())
            ))
            .await?;
        let Some(row) = rows.into_iter().next() else {
            return Ok(None);
        };
        let is_light = row.theme_mode.eq_ignore_ascii_case("light");
        let primary_hex = if is_light {
            row.light_primary_hex
        } else {
            row.dark_primary_hex
        };
        Ok(Some(savero_core::theme::DesktopThemeSettings {
            preset_id: row.preset_id,
            theme_mode: row.theme_mode,
            custom_primary_hex: Some(primary_hex),
            custom_accent_hex: Some(row.accent_hex),
            custom_secondary_hex: Some(row.secondary_accent_hex),
            use_custom_surface: row.use_custom_surface,
            custom_surface_hex: row.custom_surface_hex,
            chat_wallpaper: row.chat_wallpaper,
            wallpaper_dimming: (row.wallpaper_dimming * 100.0).round().clamp(0.0, 72.0) as u8,
        }))
    }

    pub async fn upsert_profile_theme(
        &self,
        profile: CoupleProfile,
        theme: &savero_core::theme::DesktopThemeSettings,
    ) -> BackendResult<()> {
        let pal = theme.resolve();
        let mode = if pal.is_light { "light" } else { "dark" };
        let light_pri = if pal.is_light {
            pal.canvas.hex_string()
        } else {
            "#FAF7F2".to_owned()
        };
        let dark_pri = if pal.is_light {
            "#141312".to_owned()
        } else {
            pal.canvas.hex_string()
        };
        let payload = serde_json::json!({
            "profile": profile.as_str(),
            "preset_id": theme.preset_id,
            "theme_mode": mode,
            "light_primary_hex": light_pri,
            "dark_primary_hex": dark_pri,
            "accent_hex": pal.accent.hex_string(),
            "secondary_accent_hex": pal.secondary_accent.hex_string(),
            "use_custom_surface": theme.use_custom_surface,
            "custom_surface_hex": theme.custom_surface_hex,
            "chat_wallpaper": theme.chat_wallpaper,
            "wallpaper_dimming": f64::from(theme.wallpaper_dimming).clamp(0.0, 72.0) / 100.0,
            "updated_at": Utc::now().to_rfc3339(),
        });
        let _: serde_json::Value = self
            .post_json(
                "profile_theme_preferences?on_conflict=profile",
                "resolution=merge-duplicates,return=minimal",
                &payload,
            )
            .await
            .unwrap_or(serde_json::Value::Null);
        Ok(())
    }

    // MARK: - AI Subtitle Synchronization (`subtitle-sync` Edge Function via Groq Whisper)

    pub async fn sync_subtitle_with_audio(
        &self,
        audio_base64: &str,
        audio_mime: &str,
        clip_start_sec: f64,
        clip_duration_sec: f64,
        cues: &[savero_core::subtitles::SubtitleSyncCandidate],
    ) -> BackendResult<SubtitleSyncResponse> {
        self.sync_subtitle_with_audio_with_lang(
            audio_base64,
            audio_mime,
            clip_start_sec,
            clip_duration_sec,
            cues,
            None,
        )
        .await
    }

    pub async fn sync_subtitle_with_audio_with_lang(
        &self,
        audio_base64: &str,
        audio_mime: &str,
        clip_start_sec: f64,
        clip_duration_sec: f64,
        cues: &[savero_core::subtitles::SubtitleSyncCandidate],
        original_language: Option<&str>,
    ) -> BackendResult<SubtitleSyncResponse> {
        let token = self.bearer().await;
        let url = format!("{}/functions/v1/subtitle-sync", self.config.supabase_url);
        let mut payload = serde_json::json!({
            "audioBase64": audio_base64,
            "audioMime": audio_mime,
            "clipStartSec": clip_start_sec,
            "clipDurationSec": clip_duration_sec,
            "cues": cues,
        });
        if let Some(lang) = original_language.map(str::trim).filter(|s| !s.is_empty())
            && let Some(obj) = payload.as_object_mut()
        {
            obj.insert("originalLanguage".to_owned(), serde_json::json!(lang));
        }
        let resp = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {token}"))
            .json(&payload)
            .send()
            .await?;
        decode_response(resp).await
    }
}

async fn decode_response<T: DeserializeOwned>(resp: reqwest::Response) -> BackendResult<T> {
    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(BackendError::ApiStatus {
            status: status.as_u16(),
            body,
        });
    }
    let bytes = resp.bytes().await?;
    Ok(serde_json::from_slice(&bytes)?)
}

async fn ensure_ok(resp: reqwest::Response) -> BackendResult<()> {
    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(BackendError::ApiStatus {
            status: status.as_u16(),
            body,
        });
    }
    Ok(())
}

fn build_cinema_critic_cache_payload(
    data: &CinemaCriticReviews,
    now_iso: &str,
) -> serde_json::Value {
    let media_type = CinemaMediaType::from_db(&data.media_type).as_str();
    let imdb_id = data
        .imdb_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let wikipedia_url = data
        .wikipedia_url
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let wikipedia_summary = data
        .wikipedia_summary
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let imdb_rating = data
        .imdb_rating
        .filter(|v| v.is_finite())
        .map(|v| v.clamp(0.0, 10.0));
    serde_json::json!({
        "media_type": media_type,
        "tmdb_id": data.tmdb_id,
        "imdb_id": imdb_id,
        "rotten_tomatoes_pct": data.rotten_tomatoes_pct.map(|v| v.min(100)),
        "rotten_tomatoes_audience_pct": data.rotten_tomatoes_audience_pct.map(|v| v.min(100)),
        "metacritic_score": data.metacritic_score.map(|v| v.min(100)),
        "imdb_rating": imdb_rating,
        "wikipedia_url": wikipedia_url,
        "wikipedia_summary": wikipedia_summary,
        "tmdb_reviews": &data.tmdb_reviews,
        "fetched_at": now_iso,
    })
}

fn build_cinema_anime_filler_cache_payload(
    data: &CinemaAnimeFillerData,
    now_iso: &str,
) -> serde_json::Value {
    let source = if data.source.trim().is_empty() {
        "jikan"
    } else {
        data.source.trim()
    };
    let (canon_count, filler_count, mixed_count, recap_count) = if data.canon_count == 0
        && data.filler_count == 0
        && data.mixed_count == 0
        && data.recap_count == 0
        && !data.episodes.is_empty()
    {
        let mut canon = 0usize;
        let mut filler = 0usize;
        let mut mixed = 0usize;
        let mut recap = 0usize;
        for ep in &data.episodes {
            match ep.kind {
                AnimeFillerKind::Canon => canon += 1,
                AnimeFillerKind::Mixed => mixed += 1,
                AnimeFillerKind::Filler => filler += 1,
                AnimeFillerKind::Recap => recap += 1,
            }
        }
        (canon, filler, mixed, recap)
    } else {
        (
            data.canon_count,
            data.filler_count,
            data.mixed_count,
            data.recap_count,
        )
    };
    serde_json::json!({
        "tmdb_id": data.tmdb_id,
        "mal_ids": &data.mal_ids,
        "source": source,
        "episodes": &data.episodes,
        "canon_count": canon_count,
        "filler_count": filler_count,
        "mixed_count": mixed_count,
        "recap_count": recap_count,
        "fetched_at": now_iso,
    })
}

fn build_cinema_watch_session_insert_payload(
    row: &CinemaWatchSessionRow,
    now_iso: &str,
) -> serde_json::Value {
    let resolved_id = uuid::Uuid::parse_str(row.id.trim())
        .unwrap_or_else(|_| uuid::Uuid::new_v4())
        .to_string();
    let host_profile = CoupleProfile::from_db(&row.host_profile)
        .map_or("Savero", CoupleProfile::as_str);
    let media_type = CinemaMediaType::from_db(&row.media_type).as_str();
    let external_id = if row.external_id.trim().is_empty() {
        row.tmdb_id
            .map(|id| format!("tmdb:{id}"))
            .unwrap_or_else(|| "local:0".to_owned())
    } else {
        row.external_id.trim().to_owned()
    };
    let title = if row.title.trim().is_empty() {
        "Untitled"
    } else {
        row.title.trim()
    };
    let anime_audio = row.anime_audio.as_deref().and_then(|raw| {
        if raw.trim().eq_ignore_ascii_case("sub") {
            Some("sub")
        } else if raw.trim().eq_ignore_ascii_case("dub") {
            Some("dub")
        } else {
            None
        }
    });
    let provider_id = if row.provider_id.trim().is_empty() {
        "vidcore"
    } else {
        row.provider_id.trim()
    };
    let status = if row.status.trim().eq_ignore_ascii_case("ended") {
        "ended"
    } else {
        "active"
    };
    let position_sec = if row.position_sec.is_finite() {
        row.position_sec.max(0.0)
    } else {
        0.0
    };
    let updated_by = if row.updated_by.trim().is_empty() {
        host_profile
    } else {
        row.updated_by.trim()
    };
    let created_at = row
        .created_at
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(now_iso);
    serde_json::json!({
        "id": resolved_id,
        "host_profile": host_profile,
        "media_type": media_type,
        "external_id": external_id,
        "tmdb_id": row.tmdb_id,
        "imdb_id": row.imdb_id,
        "mal_id": row.mal_id,
        "title": title,
        "poster_path": row.poster_path,
        "season": row.season.max(1),
        "episode": row.episode.max(1),
        "anime_audio": anime_audio,
        "provider_id": provider_id,
        "position_sec": position_sec,
        "is_playing": row.is_playing,
        "status": status,
        "started_from_call": row.started_from_call,
        "updated_by": updated_by,
        "created_at": created_at,
        "updated_at": now_iso,
    })
}

fn build_cinema_watch_session_update_payload(
    position_sec: f64,
    is_playing: bool,
    season: i32,
    episode: i32,
    provider_id: &str,
    updated_by: &str,
    now_iso: &str,
) -> serde_json::Value {
    let safe_pos = if position_sec.is_finite() {
        position_sec.max(0.0)
    } else {
        0.0
    };
    let mut payload = serde_json::json!({
        "position_sec": safe_pos,
        "is_playing": is_playing,
        "season": season.max(1),
        "episode": episode.max(1),
        "updated_by": updated_by.trim(),
        "updated_at": now_iso,
    });
    let trimmed_provider = provider_id.trim();
    if !trimmed_provider.is_empty()
        && let Some(obj) = payload.as_object_mut()
    {
        obj.insert(
            "provider_id".to_owned(),
            serde_json::json!(trimmed_provider),
        );
    }
    payload
}

fn build_cinema_watch_session_end_payload(updated_by: &str, now_iso: &str) -> serde_json::Value {
    serde_json::json!({
        "status": "ended",
        "is_playing": false,
        "updated_by": updated_by.trim(),
        "updated_at": now_iso,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_daily_home_shelves_extracts_all_shelves_and_artworks()
    -> Result<(), Box<dyn std::error::Error>> {
        let sample = r#"[
          {
            "shelf_key": "trending_movies",
            "season_id": null,
            "synced_day": "2026-12-31",
            "items": [
              {
                "tmdb_id": 693134,
                "media_type": "movie",
                "title": "Dune: Part Two",
                "overview": "Paul Atreides unites with the Fremen.",
                "poster_path": "/dune.jpg",
                "backdrop_path": "/dune_bg.jpg",
                "release_year": 2024,
                "vote_average": 8.3,
                "genre_ids": [878, 12],
                "titled_backdrop_url": "https://image.tmdb.org/t/p/w780/dune_titled.jpg",
                "logo_url": "https://image.tmdb.org/t/p/w500/dune_logo.png",
                "trailer_youtube_key": "Way9Dexny3w",
                "certification": "PG-13",
                "runtime_minutes": 166,
                "seasons_count": null,
                "genres": ["Science Fiction", "Adventure"]
              }
            ]
          },
          {
            "shelf_key": "platform:netflix",
            "season_id": null,
            "synced_day": "2026-12-31",
            "items": [
              {
                "tmdb_id": 66732,
                "media_type": "tv",
                "title": "Stranger Things",
                "overview": "Hawkins mystery.",
                "vote_average": 8.6,
                "seasons_count": 5,
                "genres": ["Drama", "Sci-Fi"]
              }
            ]
          },
          {
            "shelf_key": "seasonal:christmas",
            "season_id": "christmas",
            "synced_day": "2026-12-31",
            "items": [
              {
                "tmdb_id": 771,
                "media_type": "movie",
                "title": "Home Alone",
                "overview": "Kevin defends the house.",
                "vote_average": 7.5
              }
            ]
          }
        ]"#;
        let rows: Vec<HomeShelfDbRow> = serde_json::from_str(sample)?;
        let parsed = parse_cinema_home_shelves_rows(rows);
        assert_eq!(parsed.synced_day, "2026-12-31");
        assert_eq!(parsed.trending_movies.len(), 1);
        assert_eq!(parsed.trending_movies[0].title, "Dune: Part Two");
        assert_eq!(
            parsed.platform_catalogs.get("netflix").map(Vec::len),
            Some(1)
        );
        assert_eq!(parsed.seasonal_id.as_deref(), Some("christmas"));
        assert_eq!(parsed.seasonal_items.len(), 1);
        let art = parsed
            .artworks
            .get(&(CinemaMediaType::Movie, 693134))
            .ok_or("artwork was not extracted")?;
        assert_eq!(art.trailer_youtube_key.as_deref(), Some("Way9Dexny3w"));
        assert_eq!(art.certification.as_deref(), Some("PG-13"));
        assert_eq!(art.runtime_minutes, Some(166));
        Ok(())
    }

    #[test]
    fn parse_cinema_critic_cache_row_and_payload_sanitization()
    -> Result<(), Box<dyn std::error::Error>> {
        use savero_core::models::TmdbUserReview;

        let sample = r#"[
          {
            "media_type": "movie",
            "tmdb_id": 693134,
            "imdb_id": "tt15239678",
            "rotten_tomatoes_pct": 92,
            "rotten_tomatoes_audience_pct": 95,
            "metacritic_score": 79,
            "imdb_rating": 8.5,
            "wikipedia_url": "https://en.wikipedia.org/wiki/Dune:_Part_Two",
            "wikipedia_summary": "Widely praised for its scale and cinematography.",
            "tmdb_reviews": [
              {
                "author": "CinemaFan",
                "rating": 9.0,
                "content": "Stunning desert sci-fi epic.",
                "created_at": "2026-12-30T10:00:00Z",
                "url": "https://www.themoviedb.org/review/1"
              }
            ],
            "fetched_at": "2026-12-30T23:00:00Z"
          }
        ]"#;

        let rows: Vec<CinemaCriticReviews> = serde_json::from_str(sample)?;
        let first = rows.first().ok_or("missing critic cache row")?;
        assert_eq!(first.media_type, "movie");
        assert_eq!(first.tmdb_id, 693134);
        assert_eq!(first.imdb_id.as_deref(), Some("tt15239678"));
        assert_eq!(first.rotten_tomatoes_pct, Some(92));
        assert_eq!(first.rotten_tomatoes_audience_pct, Some(95));
        assert_eq!(first.metacritic_score, Some(79));
        let imdb = first.imdb_rating.ok_or("missing imdb_rating")?;
        assert!((imdb - 8.5).abs() < 1e-9);
        assert_eq!(first.tmdb_reviews.len(), 1);
        assert_eq!(first.tmdb_reviews[0].author, "CinemaFan");

        let dirty = CinemaCriticReviews {
            media_type: "TV".to_owned(),
            tmdb_id: 66732,
            imdb_id: Some("  ".to_owned()),
            rotten_tomatoes_pct: Some(150),
            rotten_tomatoes_critics_certified: Some(true),
            rotten_tomatoes_audience_pct: Some(101),
            rotten_tomatoes_audience_certified: None,
            metacritic_score: Some(200),
            imdb_rating: Some(f64::NAN),
            wikipedia_url: Some(" https://en.wikipedia.org/wiki/Stranger_Things ".to_owned()),
            wikipedia_summary: None,
            tmdb_reviews: vec![TmdbUserReview {
                author: "Savero".to_owned(),
                rating: Some(8.0),
                content: "Seru!".to_owned(),
                created_at: None,
                url: None,
            }],
            fetched_at: None,
        };
        let payload = build_cinema_critic_cache_payload(&dirty, "2026-12-30T23:45:00Z");
        assert_eq!(payload["media_type"], "tv");
        assert_eq!(payload["tmdb_id"], 66732);
        assert!(payload["imdb_id"].is_null());
        assert_eq!(payload["rotten_tomatoes_pct"], 100);
        assert_eq!(payload["rotten_tomatoes_audience_pct"], 100);
        assert_eq!(payload["metacritic_score"], 100);
        assert!(payload["imdb_rating"].is_null());
        assert_eq!(
            payload["wikipedia_url"],
            "https://en.wikipedia.org/wiki/Stranger_Things"
        );
        assert_eq!(payload["fetched_at"], "2026-12-30T23:45:00Z");
        Ok(())
    }

    #[test]
    fn parse_cinema_anime_filler_cache_row_and_count_fallback()
    -> Result<(), Box<dyn std::error::Error>> {
        use savero_core::models::AnimeEpisodeFillerEntry;

        let sample = r#"[
          {
            "tmdb_id": 46260,
            "mal_ids": [20, 1735],
            "source": "animefillerlist",
            "episodes": [
              { "episode_number": 1, "season_number": 1, "kind": "canon", "title": "Enter: Naruto Uzumaki!" },
              { "episode_number": 26, "season_number": 1, "kind": "recap", "title": "Special Report" },
              { "episode_number": 97, "season_number": null, "kind": "mixed", "title": "Kidnapped!" },
              { "episode_number": 101, "season_number": null, "kind": "filler", "title": "Gotta See!" }
            ],
            "canon_count": 1,
            "filler_count": 1,
            "mixed_count": 1,
            "recap_count": 1,
            "fetched_at": "2026-12-30T23:00:00Z"
          }
        ]"#;

        let rows: Vec<CinemaAnimeFillerData> = serde_json::from_str(sample)?;
        let first = rows.first().ok_or("missing anime filler cache row")?;
        assert_eq!(first.tmdb_id, 46260);
        assert_eq!(first.mal_ids, vec![20, 1735]);
        assert_eq!(first.source, "animefillerlist");
        assert_eq!(first.episodes.len(), 4);
        assert_eq!(
            first.kind_for_episode(1, 26, None),
            Some(AnimeFillerKind::Recap)
        );
        assert_eq!(
            first.kind_for_episode(2, 101, Some(101)),
            Some(AnimeFillerKind::Filler)
        );

        let uncounted = CinemaAnimeFillerData {
            tmdb_id: 37854,
            mal_ids: vec![21],
            source: String::new(),
            episodes: vec![
                AnimeEpisodeFillerEntry {
                    episode_number: 1,
                    season_number: Some(1),
                    kind: AnimeFillerKind::Canon,
                    title: None,
                },
                AnimeEpisodeFillerEntry {
                    episode_number: 54,
                    season_number: None,
                    kind: AnimeFillerKind::Filler,
                    title: Some("Apis".to_owned()),
                },
            ],
            canon_count: 0,
            filler_count: 0,
            mixed_count: 0,
            recap_count: 0,
            fetched_at: None,
        };
        let payload = build_cinema_anime_filler_cache_payload(&uncounted, "2026-12-30T23:45:00Z");
        assert_eq!(payload["source"], "jikan");
        assert_eq!(payload["canon_count"], 1);
        assert_eq!(payload["filler_count"], 1);
        assert_eq!(payload["mixed_count"], 0);
        assert_eq!(payload["recap_count"], 0);
        Ok(())
    }

    #[test]
    fn parse_cinema_watch_session_row_and_payload_builders()
    -> Result<(), Box<dyn std::error::Error>> {
        let sample = r#"[
          {
            "id": "550e8400-e29b-41d4-a716-446655440000",
            "host_profile": "Soffie",
            "media_type": "tv",
            "external_id": "tmdb:1399",
            "tmdb_id": 1399,
            "imdb_id": "tt0944947",
            "mal_id": null,
            "title": "Game of Thrones",
            "poster_path": "/got.jpg",
            "season": 2,
            "episode": 5,
            "anime_audio": null,
            "provider_id": "vidcore",
            "position_sec": 742.5,
            "is_playing": true,
            "status": "active",
            "started_from_call": true,
            "updated_by": "Soffie",
            "created_at": "2026-12-30T22:00:00Z",
            "updated_at": "2026-12-30T22:12:22Z"
          }
        ]"#;

        let rows: Vec<CinemaWatchSessionRow> = serde_json::from_str(sample)?;
        let session = rows.first().ok_or("missing watch session row")?;
        assert_eq!(session.id, "550e8400-e29b-41d4-a716-446655440000");
        assert_eq!(session.host_profile, "Soffie");
        assert_eq!(session.media_type, "tv");
        assert_eq!(session.season, 2);
        assert_eq!(session.episode, 5);
        assert!((session.position_sec - 742.5).abs() < 1e-9);
        assert!(session.is_playing);
        assert!(session.started_from_call);
        assert_eq!(session.status, "active");

        let draft = CinemaWatchSessionRow {
            id: "not-a-uuid".to_owned(),
            host_profile: "soffie".to_owned(),
            media_type: "ANIME".to_owned(),
            external_id: "mal:21".to_owned(),
            tmdb_id: Some(37854),
            imdb_id: None,
            mal_id: Some(21),
            title: "One Piece".to_owned(),
            poster_path: None,
            season: 0,
            episode: -3,
            anime_audio: Some("SUB".to_owned()),
            provider_id: String::new(),
            position_sec: -15.0,
            is_playing: true,
            status: "active".to_owned(),
            started_from_call: false,
            updated_by: String::new(),
            created_at: None,
            updated_at: None,
        };
        let inserted = build_cinema_watch_session_insert_payload(&draft, "2026-12-30T23:50:00Z");
        let generated_id = inserted["id"]
            .as_str()
            .ok_or("inserted watch session id missing")?;
        assert!(uuid::Uuid::parse_str(generated_id).is_ok());
        assert_eq!(inserted["host_profile"], "Soffie");
        assert_eq!(inserted["media_type"], "anime");
        assert_eq!(inserted["season"], 1);
        assert_eq!(inserted["episode"], 1);
        assert_eq!(inserted["anime_audio"], "sub");
        assert_eq!(inserted["provider_id"], "vidcore");
        assert_eq!(inserted["updated_by"], "Soffie");
        let pos = inserted["position_sec"]
            .as_f64()
            .ok_or("position_sec missing")?;
        assert!(pos.abs() < 1e-9);

        let updated = build_cinema_watch_session_update_payload(
            310.25,
            false,
            0,
            4,
            "vidfast",
            "Savero",
            "2026-12-30T23:51:00Z",
        );
        let upd_pos = updated["position_sec"]
            .as_f64()
            .ok_or("updated position_sec missing")?;
        assert!((upd_pos - 310.25).abs() < 1e-9);
        assert_eq!(updated["is_playing"], false);
        assert_eq!(updated["season"], 1);
        assert_eq!(updated["episode"], 4);
        assert_eq!(updated["provider_id"], "vidfast");
        assert_eq!(updated["updated_by"], "Savero");

        let ended = build_cinema_watch_session_end_payload("Savero", "2026-12-30T23:55:00Z");
        assert_eq!(ended["status"], "ended");
        assert_eq!(ended["is_playing"], false);
        assert_eq!(ended["updated_by"], "Savero");
        assert_eq!(ended["updated_at"], "2026-12-30T23:55:00Z");
        Ok(())
    }
}
