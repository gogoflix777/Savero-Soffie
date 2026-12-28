//! Shared domain models with exact Supabase PostgreSQL column parity.

use serde::{Deserialize, Serialize};
use std::collections::HashMap;

// MARK: - Couple Identity & Navigation

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum CoupleProfile {
    Savero,
    Soffie,
}

impl CoupleProfile {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Savero => "Savero",
            Self::Soffie => "Soffie",
        }
    }

    #[must_use]
    pub const fn partner(self) -> Self {
        match self {
            Self::Savero => Self::Soffie,
            Self::Soffie => Self::Savero,
        }
    }

    #[must_use]
    pub fn from_db(raw: &str) -> Option<Self> {
        if raw.eq_ignore_ascii_case("savero") {
            Some(Self::Savero)
        } else if raw.eq_ignore_ascii_case("soffie") {
            Some(Self::Soffie)
        } else {
            None
        }
    }

    #[must_use]
    pub const fn role_subtitle(self) -> &'static str {
        match self {
            Self::Savero => "Hukum UNNES · Semarang",
            Self::Soffie => "Keperawatan UNDIP · Semarang",
        }
    }

    #[must_use]
    pub fn chibi_head_file(self, mood_slug: &str) -> &'static str {
        match (self, mood_slug) {
            (Self::Savero, "gemas-sayang") => "savero-head-gemas-sayang.png",
            (Self::Savero, "serius") => "savero-head-serius.png",
            (Self::Savero, "semangat") => "savero-head-semangat.png",
            (Self::Savero, "mengantuk") => "savero-head-mengantuk.png",
            (Self::Savero, "sedih") => "savero-head-sedih.png",
            (Self::Savero, _) => "savero-head-bahagia.png",
            (Self::Soffie, "gemas-sayang") => "soffie-head-gemas-sayang.png",
            (Self::Soffie, "serius") => "soffie-head-serius.png",
            (Self::Soffie, "semangat") => "soffie-head-semangat.png",
            (Self::Soffie, "mengantuk") => "soffie-head-mengantuk.png",
            (Self::Soffie, "sedih") => "soffie-head-sedih.png",
            (Self::Soffie, _) => "soffie-head-bahagia.png",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum DesktopTab {
    Chat,
    Music,
    Cinema,
    Us,
    Agenda,
    Settings,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ChatThreadKind {
    Partner,
    Mimo,
}

impl ChatThreadKind {
    #[must_use]
    pub const fn db_thread_id(self, active: CoupleProfile) -> &'static str {
        match (self, active) {
            (Self::Partner, _) => "couple",
            (Self::Mimo, CoupleProfile::Savero) => "mimo_savero",
            (Self::Mimo, CoupleProfile::Soffie) => "mimo_soffie",
        }
    }
}

// MARK: - Auth Session

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AuthSession {
    pub access_token: String,
    pub refresh_token: String,
    pub expires_at: i64,
    pub user_id: String,
    pub email: String,
}

// MARK: - Chat, Mimo & LiveKit Call

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
pub struct CinemaTheaterShowtime {
    #[serde(default)]
    pub theater: String,
    #[serde(default)]
    pub times: Vec<String>,
    pub price: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct CinemaCardMovie {
    #[serde(default)]
    pub title: String,
    pub poster_url: Option<String>,
    pub tix_url: Option<String>,
    pub age_rating: Option<String>,
    pub genre_duration: Option<String>,
    pub price: Option<String>,
    #[serde(default)]
    pub details: String,
    #[serde(default)]
    pub in_watchlist: bool,
    #[serde(default)]
    pub showtimes: Vec<CinemaTheaterShowtime>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ChatRichCard {
    #[serde(default)]
    pub kind: String,
    #[serde(default)]
    pub kicker_left: String,
    pub kicker_right: Option<String>,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub subtitle: String,
    pub action_label: Option<String>,
    pub action_target: Option<String>,
    #[serde(alias = "actionURL")]
    pub action_url: Option<String>,
    pub cinema_movies: Option<Vec<CinemaCardMovie>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ChatMessageRecord {
    pub id: String,
    pub thread_id: String,
    pub sender_role: String,
    #[serde(default)]
    pub body: String,
    pub thought_summary: Option<String>,
    pub card_json: Option<ChatRichCard>,
    pub created_at: String,
    pub message_kind: Option<String>,
    pub delivered_at: Option<String>,
    pub read_at: Option<String>,
    pub reply_to_id: Option<String>,
    pub reply_preview_sender: Option<String>,
    pub reply_preview_body: Option<String>,
    pub reactions: Option<HashMap<String, String>>,
    pub is_pinned: Option<bool>,
    pub pinned_at: Option<String>,
    pub starred_by: Option<Vec<String>>,
    pub deleted_for: Option<Vec<String>>,
    pub deleted_for_everyone: Option<bool>,
    pub attachment_path: Option<String>,
    pub attachment_name: Option<String>,
    pub attachment_mime: Option<String>,
    pub attachment_size: Option<i64>,
    pub attachment_duration: Option<f64>,
    pub thumb_path: Option<String>,
    #[serde(skip_deserializing)]
    pub signed_attachment_url: Option<String>,
    #[serde(skip_deserializing)]
    pub signed_thumb_url: Option<String>,
}

impl ChatMessageRecord {
    #[must_use]
    pub fn is_visible_for(&self, profile: CoupleProfile) -> bool {
        if let Some(deleted_list) = &self.deleted_for
            && deleted_list
                .iter()
                .any(|p| p.eq_ignore_ascii_case(profile.as_str()))
        {
            return false;
        }
        true
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CallSessionRecord {
    pub id: String,
    pub room_name: String,
    pub caller_profile: String,
    pub callee_profile: String,
    #[serde(default)]
    pub is_video: bool,
    pub status: String,
    #[serde(default)]
    pub mimo_joined: bool,
    pub started_at: String,
    pub answered_at: Option<String>,
    pub ended_at: Option<String>,
    pub updated_at: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LiveKitTokenResponse {
    pub ok: Option<bool>,
    pub token: Option<String>,
    pub url: Option<String>,
    pub room_name: Option<String>,
    pub identity: Option<String>,
    pub error: Option<String>,
}

// MARK: - Music Models (Exact Parity with MusicModels.swift & Supabase)

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum MusicPlayerSkin {
    Poster,
    Vinyl,
    Mv,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MusicTrack {
    pub id: String,
    pub youtube_video_id: Option<String>,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    #[serde(default)]
    pub duration_seconds: f64,
    pub artwork_url: Option<String>,
}

impl MusicTrack {
    #[must_use]
    pub fn video_id(&self) -> &str {
        self.youtube_video_id.as_deref().unwrap_or(&self.id)
    }

    #[must_use]
    pub fn formatted_duration(&self) -> String {
        format_mm_ss(self.duration_seconds)
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CoupleMusicTrackRow {
    pub id: String,
    pub playlist_name: String,
    pub youtube_video_id: String,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    #[serde(default)]
    pub duration_seconds: f64,
    pub artwork_url: Option<String>,
    pub added_by: String,
    #[serde(default)]
    pub is_favorite: bool,
    pub created_at: String,
}

impl CoupleMusicTrackRow {
    #[must_use]
    pub fn to_track(&self) -> MusicTrack {
        MusicTrack {
            id: self.youtube_video_id.clone(),
            youtube_video_id: Some(self.youtube_video_id.clone()),
            title: self.title.clone(),
            artist: self.artist.clone(),
            album: self.album.clone(),
            duration_seconds: self.duration_seconds,
            artwork_url: self.artwork_url.clone(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MusicPlaylistRow {
    pub id: String,
    pub name: String,
    pub description: Option<String>,
    pub created_by: String,
    pub artwork_url: Option<String>,
    pub created_at: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MusicListeningStateRow {
    pub profile: String,
    pub youtube_video_id: String,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    pub artwork_url: Option<String>,
    #[serde(default)]
    pub duration_seconds: f64,
    #[serde(default)]
    pub is_playing: bool,
    #[serde(default)]
    pub is_in_jam: bool,
    pub session_id: Option<String>,
    pub updated_at: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MusicPlayHistoryRow {
    pub id: String,
    pub profile: String,
    pub youtube_video_id: String,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    pub artwork_url: Option<String>,
    #[serde(default)]
    pub duration_seconds: f64,
    pub played_at: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LyricLine {
    pub id: usize,
    pub time_ms: f64,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SyncedLyricsResult {
    pub source_label: String,
    pub is_synced: bool,
    pub lines: Vec<LyricLine>,
}

impl SyncedLyricsResult {
    #[must_use]
    pub fn active_line_index(&self, seconds: f64) -> Option<usize> {
        if !self.is_synced || self.lines.is_empty() {
            return None;
        }
        let ms = seconds * 1000.0 + 140.0;
        let mut best = None;
        for (idx, line) in self.lines.iter().enumerate() {
            if line.time_ms <= ms {
                best = Some(idx);
            } else {
                break;
            }
        }
        best
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ListenTogetherPacket {
    pub session_id: String,
    pub action: String,
    pub track_id: String,
    pub title: String,
    pub artist: String,
    pub album: Option<String>,
    pub artwork_url: Option<String>,
    pub duration_seconds: f64,
    pub position_seconds: f64,
    pub anchor_ms: f64,
    pub is_playing: bool,
    pub updated_by: String,
}

// MARK: - Cinema Models (Exact Parity with CinemaStreamingModels.swift)

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CinemaMediaType {
    Movie,
    Tv,
    Anime,
}

impl CinemaMediaType {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Movie => "movie",
            Self::Tv => "tv",
            Self::Anime => "anime",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Movie => "Film",
            Self::Tv => "Serial",
            Self::Anime => "Anime",
        }
    }

    #[must_use]
    pub fn from_db(raw: &str) -> Self {
        match raw.to_ascii_lowercase().as_str() {
            "tv" => Self::Tv,
            "anime" => Self::Anime,
            _ => Self::Movie,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum AnimeAudioTrack {
    Sub,
    Dub,
}

impl AnimeAudioTrack {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Sub => "sub",
            Self::Dub => "dub",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum EmbedProviderId {
    #[serde(rename = "vidfast")]
    Vidfast,
    #[serde(rename = "vidsrc_mov")]
    VidsrcMov,
    #[serde(rename = "vidlink")]
    Vidlink,
    #[serde(rename = "vidcore")]
    Vidcore,
    #[serde(rename = "embedwave")]
    Embedwave,
    #[serde(rename = "vidsrc_sh")]
    VidsrcSh,
    #[serde(rename = "multiembed")]
    Multiembed,
    #[serde(rename = "two_embed")]
    TwoEmbed,
}

impl EmbedProviderId {
    pub const ALL: [Self; 8] = [
        Self::Vidfast,
        Self::VidsrcMov,
        Self::Vidlink,
        Self::Vidcore,
        Self::Embedwave,
        Self::VidsrcSh,
        Self::Multiembed,
        Self::TwoEmbed,
    ];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Vidfast => "vidfast",
            Self::VidsrcMov => "vidsrc_mov",
            Self::Vidlink => "vidlink",
            Self::Vidcore => "vidcore",
            Self::Embedwave => "embedwave",
            Self::VidsrcSh => "vidsrc_sh",
            Self::Multiembed => "multiembed",
            Self::TwoEmbed => "two_embed",
        }
    }

    #[must_use]
    pub const fn display_name(self) -> &'static str {
        match self {
            Self::Vidfast => "VidFast",
            Self::VidsrcMov => "VidSrc.mov",
            Self::Vidlink => "VidLink",
            Self::Vidcore => "VidCore",
            Self::Embedwave => "EmbedWave",
            Self::VidsrcSh => "VidSrc.sh",
            Self::Multiembed => "MultiEmbed",
            Self::TwoEmbed => "2Embed",
        }
    }

    #[must_use]
    pub fn from_db(raw: &str) -> Self {
        match raw {
            "vidsrc_mov" => Self::VidsrcMov,
            "vidlink" => Self::Vidlink,
            "vidcore" => Self::Vidcore,
            "embedwave" => Self::Embedwave,
            "vidsrc_sh" => Self::VidsrcSh,
            "multiembed" => Self::Multiembed,
            "two_embed" => Self::TwoEmbed,
            _ => Self::Vidfast,
        }
    }

    #[must_use]
    pub const fn default_for(media_type: CinemaMediaType, is_watch_together: bool) -> Self {
        match media_type {
            CinemaMediaType::Anime => Self::Vidlink,
            _ if is_watch_together => Self::Vidcore,
            _ => Self::Vidfast,
        }
    }

    /// Providers that already render accurate, synced built-in subtitles inside their player.
    /// External OpenSubtitles stays OFF by default on these (unless user explicitly picks one)
    /// to prevent overlapping double subtitles.
    #[must_use]
    pub const fn has_builtin_subtitles(self) -> bool {
        matches!(
            self,
            Self::Vidfast | Self::Vidlink | Self::Vidcore | Self::VidsrcSh
        )
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaPlaybackItem {
    pub media_type: CinemaMediaType,
    pub tmdb_id: Option<i64>,
    pub imdb_id: Option<String>,
    pub mal_id: Option<i64>,
    pub title: String,
    pub poster_path: Option<String>,
    pub backdrop_path: Option<String>,
    pub overview: Option<String>,
    pub season: i32,
    pub episode: i32,
    pub total_seasons: Option<i32>,
    pub total_episodes: Option<i32>,
    pub anime_audio: Option<AnimeAudioTrack>,
    pub start_at_seconds: f64,
}

impl CinemaPlaybackItem {
    #[must_use]
    pub fn external_id(&self) -> String {
        if self.media_type == CinemaMediaType::Anime
            && let Some(mal) = self.mal_id
            && mal > 0
        {
            return format!("mal:{mal}");
        }
        if let Some(tmdb) = self.tmdb_id
            && tmdb != 0
        {
            return format!("tmdb:{tmdb}");
        }
        if let Some(imdb) = &self.imdb_id
            && !imdb.trim().is_empty()
        {
            return format!("imdb:{}", imdb.trim());
        }
        format!(
            "local:{}",
            crate::embed_providers::negative_tmdb_fallback_id(&self.title)
        )
    }

    #[must_use]
    pub fn poster_url(&self) -> Option<String> {
        resolve_tmdb_image(self.poster_path.as_deref(), "w342")
    }

    #[must_use]
    pub fn backdrop_url(&self) -> Option<String> {
        resolve_tmdb_image(self.backdrop_path.as_deref(), "w1280")
    }

    /// Compact 16:9 card still (`w500`) for Continue Watching cards — ~6.5x less VRAM than `w1280`.
    #[must_use]
    pub fn card_backdrop_url(&self) -> Option<String> {
        resolve_tmdb_image(self.backdrop_path.as_deref(), "w500")
            .or_else(|| resolve_tmdb_image(self.poster_path.as_deref(), "w342"))
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaWatchProgressRow {
    pub id: String,
    pub profile: String,
    pub media_type: String,
    pub external_id: String,
    pub tmdb_id: Option<i64>,
    pub imdb_id: Option<String>,
    pub mal_id: Option<i64>,
    pub title: String,
    pub poster_path: Option<String>,
    #[serde(default = "default_one")]
    pub season: i32,
    #[serde(default = "default_one")]
    pub episode: i32,
    pub anime_audio: Option<String>,
    #[serde(default = "default_provider_str")]
    pub provider_id: String,
    #[serde(default)]
    pub position_sec: f64,
    #[serde(default)]
    pub duration_sec: f64,
    #[serde(default)]
    pub completed: bool,
    pub updated_at: Option<String>,
}

impl CinemaWatchProgressRow {
    #[must_use]
    pub fn progress_fraction(&self) -> f64 {
        if self.duration_sec > 1.0 {
            (self.position_sec / self.duration_sec).clamp(0.0, 1.0)
        } else {
            0.0
        }
    }

    #[must_use]
    pub fn to_playback_item(&self) -> CinemaPlaybackItem {
        CinemaPlaybackItem {
            media_type: CinemaMediaType::from_db(&self.media_type),
            tmdb_id: self.tmdb_id,
            imdb_id: self.imdb_id.clone(),
            mal_id: self.mal_id,
            title: self.title.clone(),
            poster_path: self.poster_path.clone(),
            backdrop_path: self.poster_path.clone(),
            overview: None,
            season: self.season.max(1),
            episode: self.episode.max(1),
            total_seasons: None,
            total_episodes: None,
            anime_audio: self.anime_audio.as_deref().map(|a| {
                if a.eq_ignore_ascii_case("dub") {
                    AnimeAudioTrack::Dub
                } else {
                    AnimeAudioTrack::Sub
                }
            }),
            start_at_seconds: self.position_sec.max(0.0),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaCommentRow {
    pub id: String,
    pub profile: String,
    pub media_type: String,
    pub external_id: String,
    pub tmdb_id: Option<i64>,
    pub mal_id: Option<i64>,
    pub title: String,
    pub poster_path: Option<String>,
    pub backdrop_path: Option<String>,
    pub season: Option<i32>,
    pub episode: Option<i32>,
    pub body: String,
    pub created_at: String,
}

/// Timestamped floating Chibi Danmaku message synced across Desktop Rust & iOS SwiftUI.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaDanmakuRow {
    pub id: String,
    pub profile: String,
    pub media_type: String,
    pub external_id: String,
    #[serde(default = "default_one")]
    pub season: i32,
    #[serde(default = "default_one")]
    pub episode: i32,
    #[serde(default)]
    pub video_time_sec: f64,
    pub body: String,
    #[serde(default = "default_mood_str")]
    pub mood: String,
    pub created_at: String,
}

/// Enriched TMDB artwork & Hover Step 2 metadata (age rating, runtime/seasons, genres, logo, trailer).
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct CinemaCardArtwork {
    pub titled_backdrop_url: Option<String>,
    pub logo_url: Option<String>,
    pub trailer_youtube_key: Option<String>,
    #[serde(default)]
    pub certification: Option<String>,
    #[serde(default)]
    pub runtime_minutes: Option<i32>,
    #[serde(default)]
    pub seasons_count: Option<i32>,
    #[serde(default)]
    pub genres: Vec<String>,
}

/// Live streaming provider latency probe snapshot for smart auto-server selection.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ProviderHealth {
    pub provider: EmbedProviderId,
    pub ping_ms: Option<u32>,
    pub ok: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaCatalogItem {
    pub tmdb_id: i64,
    pub media_type: CinemaMediaType,
    pub title: String,
    pub overview: String,
    pub poster_path: Option<String>,
    pub backdrop_path: Option<String>,
    pub release_year: Option<i32>,
    pub vote_average: f64,
    pub genre_ids: Vec<i32>,
    pub reason_tag: Option<String>,
    #[serde(default)]
    pub titled_backdrop_url: Option<String>,
    #[serde(default)]
    pub logo_url: Option<String>,
    #[serde(default)]
    pub trailer_youtube_key: Option<String>,
}

impl CinemaCatalogItem {
    #[must_use]
    pub fn poster_url(&self) -> Option<String> {
        resolve_tmdb_image(self.poster_path.as_deref(), "w342")
    }

    #[must_use]
    pub fn backdrop_url(&self) -> Option<String> {
        resolve_tmdb_image(self.backdrop_path.as_deref(), "w1280")
    }

    #[must_use]
    pub fn card_backdrop_url(&self) -> Option<String> {
        self.titled_backdrop_url
            .clone()
            .or_else(|| resolve_tmdb_image(self.backdrop_path.as_deref(), "w500"))
            .or_else(|| resolve_tmdb_image(self.poster_path.as_deref(), "w342"))
    }

    /// Ultra-lightweight `w300` thumbnail for 88x50 hero carousel pills (~18x less VRAM than `w1280`).
    #[must_use]
    pub fn thumb_backdrop_url(&self) -> Option<String> {
        resolve_tmdb_image(self.backdrop_path.as_deref(), "w300")
            .or_else(|| resolve_tmdb_image(self.poster_path.as_deref(), "w185"))
    }

    #[must_use]
    pub fn to_playback_item(&self) -> CinemaPlaybackItem {
        CinemaPlaybackItem {
            media_type: self.media_type,
            tmdb_id: Some(self.tmdb_id),
            imdb_id: None,
            mal_id: None,
            title: self.title.clone(),
            poster_path: self.poster_path.clone(),
            backdrop_path: self.backdrop_path.clone(),
            overview: Some(self.overview.clone()),
            season: 1,
            episode: 1,
            total_seasons: None,
            total_episodes: None,
            anime_audio: None,
            start_at_seconds: 0.0,
        }
    }

    /// Graceful instant fallback detail so clicking ANY poster always opens the Detail Page at 0ms.
    #[must_use]
    pub fn to_fallback_detail(&self) -> CinemaTitleDetail {
        CinemaTitleDetail {
            tmdb_id: self.tmdb_id,
            imdb_id: None,
            media_type: self.media_type,
            title: self.title.clone(),
            tagline: None,
            overview: self.overview.clone(),
            poster_url: self.poster_url(),
            backdrop_url: self.backdrop_url(),
            logo_url: self.logo_url.clone(),
            original_language: None,
            certification: None,
            release_year: self.release_year,
            vote_average: self.vote_average,
            runtime_minutes: None,
            genres: Vec::new(),
            cast: Vec::new(),
            directors: Vec::new(),
            studios: Vec::new(),
            networks: Vec::new(),
            episode_groups: Vec::new(),
            collection_id: None,
            collection_name: None,
            trailer_youtube_key: self.trailer_youtube_key.clone(),
            total_seasons: (self.media_type != CinemaMediaType::Movie).then_some(1),
            total_episodes: None,
            seasons: if self.media_type != CinemaMediaType::Movie {
                vec![1]
            } else {
                Vec::new()
            },
            episodes: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaCastMember {
    #[serde(default)]
    pub id: i64,
    pub name: String,
    pub character: String,
    pub profile_url: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CinemaPersonRef {
    pub id: i64,
    pub name: String,
    pub role: String,
    pub profile_url: Option<String>,
}

/// Production Studio (`is_network = false`, TMDB `/company/{id}`) vs
/// Broadcast / Streaming Network (`is_network = true`, TMDB `/network/{id}`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CinemaOrgRef {
    pub id: i64,
    pub name: String,
    pub logo_url: Option<String>,
    pub origin_country: Option<String>,
    #[serde(default)]
    pub is_network: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CinemaSearchPerson {
    pub id: i64,
    pub name: String,
    pub known_for_department: String,
    pub profile_url: Option<String>,
    #[serde(default)]
    pub known_for_titles: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct CinemaMultiSearchResult {
    pub items: Vec<CinemaCatalogItem>,
    pub people: Vec<CinemaSearchPerson>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaPersonDetail {
    pub id: i64,
    pub name: String,
    pub biography: String,
    pub known_for_department: String,
    pub birthday: Option<String>,
    pub deathday: Option<String>,
    pub place_of_birth: Option<String>,
    pub profile_url: Option<String>,
    pub known_for: Vec<CinemaCatalogItem>,
    pub acting_credits: Vec<CinemaCatalogItem>,
    pub directing_credits: Vec<CinemaCatalogItem>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaOrgDetail {
    pub id: i64,
    pub name: String,
    pub is_network: bool,
    pub description: String,
    pub headquarters: Option<String>,
    pub origin_country: Option<String>,
    pub homepage: Option<String>,
    pub logo_url: Option<String>,
    pub movies: Vec<CinemaCatalogItem>,
    pub tv_shows: Vec<CinemaCatalogItem>,
}

/// Alternate TMDB episode ordering (e.g. `Max (US)`, `DVD Order (PAL)`, `iTunes (US)`),
/// crucial for 11-minute / 22-minute paired cartoons whose streaming order differs from US airdate.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CinemaEpisodeGroupSummary {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub group_type: u8,
    #[serde(default)]
    pub group_count: i32,
    #[serde(default)]
    pub episode_count: i32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaEpisodeItem {
    pub id: i64,
    pub season_number: i32,
    pub episode_number: i32,
    pub name: String,
    pub overview: String,
    pub still_url: Option<String>,
    pub runtime: Option<i32>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaTitleDetail {
    pub tmdb_id: i64,
    pub imdb_id: Option<String>,
    pub media_type: CinemaMediaType,
    pub title: String,
    pub tagline: Option<String>,
    pub overview: String,
    pub poster_url: Option<String>,
    pub backdrop_url: Option<String>,
    #[serde(default)]
    pub logo_url: Option<String>,
    #[serde(default)]
    pub original_language: Option<String>,
    #[serde(default)]
    pub certification: Option<String>,
    pub release_year: Option<i32>,
    pub vote_average: f64,
    pub runtime_minutes: Option<i32>,
    pub genres: Vec<String>,
    pub cast: Vec<CinemaCastMember>,
    #[serde(default)]
    pub directors: Vec<CinemaPersonRef>,
    #[serde(default)]
    pub studios: Vec<CinemaOrgRef>,
    #[serde(default)]
    pub networks: Vec<CinemaOrgRef>,
    #[serde(default)]
    pub episode_groups: Vec<CinemaEpisodeGroupSummary>,
    #[serde(default)]
    pub collection_id: Option<i64>,
    #[serde(default)]
    pub collection_name: Option<String>,
    pub trailer_youtube_key: Option<String>,
    pub total_seasons: Option<i32>,
    pub total_episodes: Option<i32>,
    pub seasons: Vec<i32>,
    pub episodes: Vec<CinemaEpisodeItem>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchTogetherPacket {
    pub session_id: String,
    pub action: String,
    pub media_type: String,
    pub external_id: String,
    pub tmdb_id: Option<i64>,
    pub imdb_id: Option<String>,
    pub mal_id: Option<i64>,
    pub title: String,
    pub poster_path: Option<String>,
    pub season: i32,
    pub episode: i32,
    pub provider_id: String,
    pub position_sec: f64,
    pub anchor_ms: f64,
    pub is_playing: bool,
    pub reaction_emoji: Option<String>,
    pub updated_by: String,
    pub sent_at_ms: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CinemaPlatformFilter {
    pub id: &'static str,
    pub label: &'static str,
    pub tmdb_provider_id: i32,
    pub logo_file: &'static str,
}

pub const CINEMA_PLATFORMS: [CinemaPlatformFilter; 7] = [
    CinemaPlatformFilter {
        id: "netflix",
        label: "Netflix",
        tmdb_provider_id: 8,
        logo_file: "platform-netflix.svg",
    },
    CinemaPlatformFilter {
        id: "prime",
        label: "Prime Video",
        tmdb_provider_id: 119,
        logo_file: "platform-prime.png",
    },
    CinemaPlatformFilter {
        id: "disney",
        label: "Disney+",
        tmdb_provider_id: 337,
        logo_file: "platform-disney-dark.png",
    },
    CinemaPlatformFilter {
        id: "appletv",
        label: "Apple TV+",
        tmdb_provider_id: 350,
        logo_file: "platform-appletv-tpl.png",
    },
    CinemaPlatformFilter {
        id: "max",
        label: "Max",
        tmdb_provider_id: 1899,
        logo_file: "platform-max-tpl.png",
    },
    CinemaPlatformFilter {
        id: "crunchyroll",
        label: "Crunchyroll",
        tmdb_provider_id: 283,
        logo_file: "platform-crunchyroll.svg",
    },
    CinemaPlatformFilter {
        id: "viu",
        label: "Viu",
        tmdb_provider_id: 158,
        logo_file: "platform-viu.png",
    },
];

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SubtitleAppearance {
    pub font_size_px: u8,
    pub bg_opacity_pct: u8,
    pub bottom_offset_px: u8,
    pub font_family: String,
    #[serde(default = "default_sub_edge")]
    pub edge_style: String,
    #[serde(default = "default_sub_color")]
    pub text_color: String,
}

impl Default for SubtitleAppearance {
    fn default() -> Self {
        // Exact authentic Netflix Indonesian/Web default subtitle appearance:
        // Proportional clean Sans-Serif (Netflix Sans / Helvetica Neue / Arial), pure white bold text,
        // 0% transparent window, crisp directional black Drop Shadow, relative 16:9 frame sizing.
        Self {
            font_size_px: 26,
            bg_opacity_pct: 0,
            bottom_offset_px: 40,
            font_family: "Netflix Sans".to_owned(),
            edge_style: "drop_shadow".to_owned(),
            text_color: "#FFFFFF".to_owned(),
        }
    }
}

impl SubtitleAppearance {
    #[must_use]
    pub fn css_font_stack(&self) -> &'static str {
        match self.font_family.as_str() {
            "Serif" => "Georgia, \"Times New Roman\", serif",
            "Mono" | "Consolas" => "Consolas, \"Lucida Console\", Menlo, Monaco, monospace",
            "Open Sans" => "\"Open Sans\", \"Noto Sans\", Arial, Helvetica, sans-serif",
            "Rounded" => "\"Arial Rounded MT Bold\", \"Helvetica Neue\", Arial, sans-serif",
            _ => {
                "\"Netflix Sans\", \"Helvetica Neue\", Helvetica, Arial, \"Noto Sans\", sans-serif"
            }
        }
    }

    #[must_use]
    pub fn css_text_shadow(&self) -> &'static str {
        match self.edge_style.as_str() {
            "outline" | "uniform" => {
                "-1.5px -1.5px 0 #000000, 0 -1.5px 0 #000000, 1.5px -1.5px 0 #000000, -1.5px 0 0 #000000, 1.5px 0 0 #000000, -1.5px 1.5px 0 #000000, 0 1.5px 0 #000000, 1.5px 1.5px 0 #000000, 0 2px 4px rgba(0,0,0,0.88)"
            }
            "raised" => {
                "1px 1px 0 rgba(0,0,0,0.96), 2px 2px 0 rgba(0,0,0,0.86), 3px 3px 2px rgba(0,0,0,0.58)"
            }
            "depressed" => "-1px -1px 0 rgba(0,0,0,0.95), 1px 1px 1px rgba(255,255,255,0.36)",
            "none" => "none",
            _ => {
                // Authentic Netflix Drop Shadow: sharp directional down-right black shadow + tight legibility contact shadow
                "2px 2px 2px rgba(0,0,0,0.96), 1px 1px 1px rgba(0,0,0,0.98), 0 1px 3px rgba(0,0,0,0.90), 0 0 3px rgba(0,0,0,0.82)"
            }
        }
    }

    #[must_use]
    pub fn css_text_stroke(&self) -> &'static str {
        match self.edge_style.as_str() {
            "outline" | "uniform" => "0.06em rgba(0,0,0,0.96)",
            "drop_shadow" => "0.028em rgba(0,0,0,0.72)",
            _ => "0px transparent",
        }
    }

    /// Relative font size proportional to the 16:9 video frame width (`cqw` on overlay, `vw` in iframe).
    /// Maps `font_size_px` (16..34, default 26) to Netflix/BBC 16:9 cinema proportions (~2.65% width ≈ 4.7% height).
    #[must_use]
    pub fn css_responsive_size(&self, unit: &str) -> String {
        let clamped = f64::from(self.font_size_px.clamp(16, 36));
        let scale_pct = (clamped * 0.102).clamp(1.85, 3.65);
        let min_px = (clamped * 0.62).round().max(14.0) as u32;
        let max_px = (clamped * 1.95).round().max(32.0) as u32;
        format!("clamp({min_px}px, {scale_pct:.2}{unit}, {max_px}px)")
    }

    #[must_use]
    pub fn inline_css(&self) -> String {
        let has_box = self.bg_opacity_pct >= 5;
        let bg = if has_box {
            let bg_alpha = f64::from(self.bg_opacity_pct.min(90)) / 100.0;
            format!("rgba(0,0,0,{bg_alpha:.2})")
        } else {
            "transparent".to_owned()
        };
        let pad = if has_box { "0.18em 0.52em" } else { "0" };
        let radius = if has_box { "5px" } else { "0" };
        let bottom_pct = (f64::from(self.bottom_offset_px.clamp(16, 90)) / 5.4).clamp(4.5, 14.0);
        format!(
            "bottom:{bottom_pct:.1}%;font-size:{};font-family:{};color:{};background:{bg};padding:{pad};border-radius:{radius};text-shadow:{};-webkit-text-stroke:{};paint-order:stroke fill;",
            self.css_responsive_size("cqw"),
            self.css_font_stack(),
            self.text_color,
            self.css_text_shadow(),
            self.css_text_stroke(),
        )
    }
}

// MARK: - Us (Kita) & Agenda Models

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DailyCheckin {
    pub id: String,
    pub user_id: String,
    pub profile: CoupleProfile,
    pub log_date: String,
    pub expression: String,
    #[serde(default)]
    pub rating: i32,
    pub diary_text: Option<String>,
    pub ai_story: Option<String>,
    pub photo_path: Option<String>,
    pub thumb_path: Option<String>,
    pub expires_at: String,
    pub created_at: String,
    #[serde(skip_deserializing)]
    pub signed_photo_url: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GalleryMemoryItem {
    pub id: String,
    pub photo_path: String,
    pub thumb_path: Option<String>,
    #[serde(default)]
    pub caption: String,
    pub location_label: Option<String>,
    pub ai_story: Option<String>,
    pub saved_by: String,
    pub created_at: String,
    #[serde(skip_deserializing)]
    pub signed_photo_url: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkShiftRecord {
    pub id: String,
    pub profile: String,
    pub shift_date: String,
    pub shift_code: String,
    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub rotation_label: Option<String>,
    pub notes: Option<String>,
    #[serde(default)]
    pub source: String,
}

impl WorkShiftRecord {
    #[must_use]
    pub fn display_label(&self) -> &str {
        match self.shift_code.as_str() {
            "pagi" => "Shift Pagi",
            "siang" => "Shift Siang",
            "malam" => "Shift Malam",
            "lepas_jaga" => "Lepas Jaga",
            "libur" => "Libur",
            _ => self.notes.as_deref().unwrap_or("Jadwal"),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoupleReminderItem {
    pub id: String,
    pub title: String,
    pub fire_at: String,
    pub target_profile: String,
    #[serde(default)]
    pub repeat_rule: String,
    pub created_by: String,
    #[serde(default)]
    pub is_done: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CycleRecord {
    pub id: String,
    #[serde(rename = "startDate")]
    pub start_date: String,
    #[serde(rename = "endDate")]
    pub end_date: Option<String>,
    #[serde(rename = "cycleLength", default = "default_cycle_len")]
    pub cycle_length: i32,
    #[serde(rename = "periodLength", default = "default_period_len")]
    pub period_length: i32,
    pub notes: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WishlistPlace {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub category: String,
    pub map_url: Option<String>,
    #[serde(default)]
    pub area: String,
    #[serde(default)]
    pub budget_estimate: String,
    #[serde(default)]
    pub priority: String,
    #[serde(default)]
    pub requested_by: String,
    pub notes: Option<String>,
    #[serde(default)]
    pub is_visited: Option<bool>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DailyHeartProgressRow {
    pub profile: String,
    pub progress_date: String,
    #[serde(default)]
    pub percentage: f64,
}

// MARK: - Auto-Updater Manifest

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UpdateManifest {
    pub version: String,
    pub tag: String,
    pub sha256: String,
    pub size_bytes: u64,
    pub download_url: String,
    #[serde(default)]
    pub notes: String,
    #[serde(default)]
    pub published_at: String,
}

// MARK: - Helpers

const fn default_one() -> i32 {
    1
}

const fn default_cycle_len() -> i32 {
    28
}

const fn default_period_len() -> i32 {
    5
}

fn default_provider_str() -> String {
    "vidfast".to_owned()
}

fn default_mood_str() -> String {
    "bahagia".to_owned()
}

fn default_sub_edge() -> String {
    "drop_shadow".to_owned()
}

fn default_sub_color() -> String {
    "#FFFFFF".to_owned()
}

#[must_use]
pub fn resolve_tmdb_image(raw: Option<&str>, size: &str) -> Option<String> {
    let path = raw?.trim();
    if path.is_empty() {
        return None;
    }
    if path.starts_with("http://") || path.starts_with("https://") || path.starts_with("data:") {
        return Some(path.to_owned());
    }
    if path.starts_with('/') {
        Some(format!("https://image.tmdb.org/t/p/{size}{path}"))
    } else {
        Some(format!("https://image.tmdb.org/t/p/{size}/{path}"))
    }
}

#[must_use]
pub fn format_mm_ss(seconds: f64) -> String {
    let total = seconds.max(0.0).round() as u64;
    let h = total / 3600;
    let m = (total % 3600) / 60;
    let s = total % 60;
    if h > 0 {
        format!("{h}:{m:02}:{s:02}")
    } else {
        format!("{m}:{s:02}")
    }
}
