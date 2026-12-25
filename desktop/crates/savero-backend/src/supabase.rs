//! Typed async Supabase PostgREST, Storage (batch signed URLs), and Edge Functions client.

use crate::error::{BackendError, BackendResult};
use chrono::Utc;
use reqwest::Client;
use savero_core::config::AppConfig;
use savero_core::models::{
    CallSessionRecord, ChatMessageRecord, ChatRichCard, CinemaCatalogItem, CinemaCommentRow,
    CinemaDanmakuRow, CinemaMediaType, CinemaPlaybackItem, CinemaWatchProgressRow,
    CoupleMusicTrackRow, CoupleProfile, CoupleReminderItem, CycleRecord, DailyCheckin,
    DailyHeartProgressRow, GalleryMemoryItem, LiveKitTokenResponse, MusicListeningStateRow,
    MusicPlayHistoryRow, MusicPlaylistRow, MusicTrack, WishlistPlace, WorkShiftRecord,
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
    pub reason: Option<String>,
    pub error: Option<String>,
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
        let http = Client::builder()
            .timeout(std::time::Duration::from_secs(25))
            .build()
            .unwrap_or_else(|_| Client::new());
        Self {
            http,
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
            });
        }
        Ok(items)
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
        let payload = serde_json::json!({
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

    pub async fn clear_cinema_watch_progress(&self, profile: CoupleProfile) -> BackendResult<()> {
        let q = format!(
            "cinema_watch_progress?profile=eq.{}",
            urlencoding::encode(profile.as_str())
        );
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

    pub async fn insert_cinema_danmaku(
        &self,
        profile: CoupleProfile,
        item: &CinemaPlaybackItem,
        video_time_sec: f64,
        body: &str,
        mood: &str,
    ) -> BackendResult<CinemaDanmakuRow> {
        let payload = serde_json::json!({
            "profile": profile.as_str(),
            "media_type": item.media_type.as_str(),
            "external_id": item.external_id(),
            "season": item.season.max(1),
            "episode": item.episode.max(1),
            "video_time_sec": video_time_sec.max(0.0),
            "body": body.trim(),
            "mood": mood,
        });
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

    // MARK: - Us (Kita) & Agenda

    pub async fn load_daily_checkins(&self, limit: usize) -> BackendResult<Vec<DailyCheckin>> {
        let mut rows: Vec<DailyCheckin> = self
            .get_json(&format!(
                "daily_checkins?select=*&order=created_at.desc&limit={limit}"
            ))
            .await?;
        let paths: Vec<String> = rows
            .iter()
            .filter_map(|r| r.thumb_path.clone().or_else(|| r.photo_path.clone()))
            .collect();
        let signed = self.sign_storage_paths("daily-diary", &paths).await;
        for row in &mut rows {
            if let Some(p) = row.thumb_path.as_deref().or(row.photo_path.as_deref()) {
                row.signed_photo_url = signed.get(p).cloned();
            }
        }
        Ok(rows)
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
        let token = self.bearer().await;
        let url = format!("{}/functions/v1/subtitle-sync", self.config.supabase_url);
        let payload = serde_json::json!({
            "audioBase64": audio_base64,
            "audioMime": audio_mime,
            "clipStartSec": clip_start_sec,
            "clipDurationSec": clip_duration_sec,
            "cues": cues,
        });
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
