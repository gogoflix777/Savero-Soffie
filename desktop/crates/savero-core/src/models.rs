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
            Self::Savero => "Hukum UNNES, Semarang",
            Self::Soffie => "Keperawatan UNDIP, Semarang",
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

impl ChatRichCard {
    /// Returns `true` ONLY when `raw` points to an actual image asset (never a web link like
    /// `https://www.tix.id/...` or `https://maps.google.com/...` which caused broken `<img>` icons!).
    #[must_use]
    pub fn is_image_url(raw: &str) -> bool {
        let lower = raw.trim().to_ascii_lowercase();
        if lower.starts_with("data:image/") {
            return true;
        }
        if !(lower.starts_with("https://") || lower.starts_with("http://")) {
            return false;
        }
        let path_part = lower.split(['?', '#']).next().unwrap_or(&lower);
        lower.contains("image.tmdb.org/")
            || lower.contains("images.tix.id/")
            || lower.contains("i.ytimg.com/")
            || lower.contains("lh3.googleusercontent.com/")
            || path_part.ends_with(".jpg")
            || path_part.ends_with(".jpeg")
            || path_part.ends_with(".png")
            || path_part.ends_with(".webp")
            || path_part.ends_with(".avif")
    }

    /// Extracts an image URL from either a direct image `action_url` or a `poster`/`backdrop`
    /// query parameter embedded in an iOS `savero://...` / `https://...` share URL.
    #[must_use]
    pub fn resolved_media_image_url(&self) -> Option<String> {
        if let Some(raw) = self.action_url.as_deref() {
            if Self::is_image_url(raw) {
                return Some(raw.trim().to_owned());
            }
            if let Ok(parsed) = url::Url::parse(raw) {
                for key in ["backdrop", "poster", "image"] {
                    if let Some((_, val)) = parsed
                        .query_pairs()
                        .find(|(k, _)| k.eq_ignore_ascii_case(key))
                    {
                        let v = val.trim();
                        if !v.is_empty() {
                            if Self::is_image_url(v) {
                                return Some(v.to_owned());
                            }
                            if v.starts_with('/') {
                                let size = if key == "backdrop" { "w780" } else { "w342" };
                                return Some(format!("https://image.tmdb.org/t/p/{size}{v}"));
                            }
                        }
                    }
                }
            }
        }
        self.cinema_movies
            .as_ref()
            .and_then(|list| list.first())
            .and_then(|m| m.poster_url.as_deref())
            .filter(|u| Self::is_image_url(u))
            .map(str::to_owned)
    }

    /// Parses structured cinema movies from `cinema_movies` OR legacy `MOVIE|Title|Details|WATCHLIST` lines.
    #[must_use]
    pub fn resolved_cinema_movies(&self) -> Vec<CinemaCardMovie> {
        if let Some(structured) = &self.cinema_movies
            && !structured.is_empty()
        {
            return structured.clone();
        }
        self.subtitle
            .lines()
            .filter_map(|line| {
                let trimmed = line.trim();
                let rest = trimmed.strip_prefix("MOVIE|")?;
                let parts: Vec<&str> = rest.split('|').collect();
                let title = parts.first()?.trim();
                if title.is_empty() {
                    return None;
                }
                let details = parts.get(1).map(|s| s.trim()).unwrap_or("").to_owned();
                let in_watchlist = parts
                    .get(2)
                    .is_some_and(|s| s.trim().eq_ignore_ascii_case("WATCHLIST"));
                Some(CinemaCardMovie {
                    title: title.to_owned(),
                    poster_url: None,
                    tix_url: None,
                    age_rating: None,
                    genre_duration: None,
                    price: None,
                    details,
                    in_watchlist,
                    showtimes: Vec::new(),
                })
            })
            .collect()
    }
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

    #[must_use]
    pub fn from_db(raw: &str) -> Self {
        if raw.trim().eq_ignore_ascii_case("dub") {
            Self::Dub
        } else {
            Self::Sub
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
            Self::Vidfast => "Server 1",
            Self::Vidcore => "Server 2",
            Self::Vidlink => "Server 3",
            Self::Embedwave => "Server 4",
            Self::VidsrcMov => "Server 5",
            Self::VidsrcSh => "Server 6",
            Self::Multiembed => "Server 7",
            Self::TwoEmbed => "Server 8",
        }
    }

    #[must_use]
    pub const fn tier_note(self) -> &'static str {
        match self {
            Self::Vidfast => "Utama",
            Self::Vidcore => "Cepat",
            Self::Vidlink => "Anime",
            Self::Embedwave => "Multi-Audio",
            Self::VidsrcMov => "Cadangan",
            Self::VidsrcSh => "Alternatif",
            Self::Multiembed => "Mirror A",
            Self::TwoEmbed => "Mirror B",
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
    #[serde(default)]
    pub video_time_sec: Option<f64>,
    #[serde(default)]
    pub canonical_time_sec: Option<f64>,
    pub body: String,
    pub created_at: String,
}

/// Projects a playback second on the active provider into the master subtitle timeline (ms precision).
#[must_use]
pub fn video_to_canonical_sec(video_sec: f64, sub_offset: f64, sub_scale: f64) -> f64 {
    let safe_scale = if sub_scale.is_finite() && (0.9..=1.1).contains(&sub_scale) {
        sub_scale
    } else {
        1.0
    };
    let safe_off = if sub_offset.is_finite() {
        sub_offset
    } else {
        0.0
    };
    let raw = video_sec.max(0.0) * safe_scale + safe_off;
    if raw.is_finite() {
        ((raw.max(0.0)) * 1000.0).round() / 1000.0
    } else {
        0.0
    }
}

/// Projects a canonical subtitle-anchored scene time back onto the active provider's playback clock.
/// Allows Live Chat & Comments written on one provider (e.g. VidFast +4.2s intro) to appear & seek
/// to the EXACT millisecond dialogue on another provider (e.g. VidLink 0s intro) with zero AI re-sync!
#[must_use]
pub fn canonical_to_video_sec(canonical_sec: f64, sub_offset: f64, sub_scale: f64) -> f64 {
    let safe_scale = if sub_scale.is_finite() && (0.9..=1.1).contains(&sub_scale) {
        sub_scale
    } else {
        1.0
    };
    let safe_off = if sub_offset.is_finite() {
        sub_offset
    } else {
        0.0
    };
    let raw = (canonical_sec.max(0.0) - safe_off) / safe_scale;
    if raw.is_finite() {
        ((raw.max(0.0)) * 1000.0).round() / 1000.0
    } else {
        0.0
    }
}

impl CinemaCommentRow {
    #[must_use]
    pub fn effective_video_sec(&self, sub_offset: f64, sub_scale: f64) -> Option<f64> {
        if let Some(canon) = self
            .canonical_time_sec
            .filter(|v| v.is_finite() && *v >= 0.0)
        {
            return Some(canonical_to_video_sec(canon, sub_offset, sub_scale));
        }
        self.video_time_sec.filter(|v| v.is_finite() && *v >= 0.0)
    }

    #[must_use]
    pub fn formatted_video_time(&self) -> Option<String> {
        let t = self.video_time_sec.filter(|v| v.is_finite() && *v >= 0.0)?;
        Some(format_mm_ss(t))
    }

    #[must_use]
    pub fn formatted_scene_time(&self, sub_offset: f64, sub_scale: f64) -> Option<String> {
        self.effective_video_sec(sub_offset, sub_scale)
            .map(format_mm_ss)
    }
}

/// 5 Magnetic Live Chat Anchors (Bottom-Center is STRICTLY FORBIDDEN so Netflix subtitles stay 100% clear!).
/// Dragging to `Top` automatically switches into frameless Floating Danmaku mode!
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LiveChatAnchor {
    /// Frameless floating danmaku in the upper safe band (6%..28%), subtitle font & drop-shadow.
    Top,
    /// Right-docked side panel (flex-splits Fullscreen cleanly with 0% movie crop!).
    #[default]
    Right,
    /// Left-docked side panel (flex-splits Fullscreen cleanly with 0% movie crop!).
    Left,
    /// Frameless transparent Instagram/TikTok Live overlay anchored bottom-right with smooth top fade wall.
    BottomRight,
    /// Frameless transparent Instagram/TikTok Live overlay anchored bottom-left with smooth top fade wall.
    BottomLeft,
}

impl LiveChatAnchor {
    pub const ALL: [Self; 5] = [
        Self::Right,
        Self::Left,
        Self::BottomRight,
        Self::BottomLeft,
        Self::Top,
    ];

    #[must_use]
    pub const fn is_floating(self) -> bool {
        matches!(self, Self::Top)
    }

    #[must_use]
    pub const fn is_side_panel(self) -> bool {
        matches!(self, Self::Right | Self::Left)
    }

    #[must_use]
    pub const fn is_corner_overlay(self) -> bool {
        matches!(self, Self::BottomRight | Self::BottomLeft)
    }

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Top => "top",
            Self::Right => "right",
            Self::Left => "left",
            Self::BottomRight => "bottom_right",
            Self::BottomLeft => "bottom_left",
        }
    }

    #[must_use]
    pub fn from_str_id(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "top" => Some(Self::Top),
            "right" => Some(Self::Right),
            "left" => Some(Self::Left),
            "bottom_right" | "bottom-right" => Some(Self::BottomRight),
            "bottom_left" | "bottom-left" => Some(Self::BottomLeft),
            _ => None,
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Top => "Atas (Melayang)",
            Self::Right => "Panel Kanan",
            Self::Left => "Panel Kiri",
            Self::BottomRight => "Kanan Bawah",
            Self::BottomLeft => "Kiri Bawah",
        }
    }

    #[must_use]
    pub const fn short_label(self) -> &'static str {
        match self {
            Self::Top => "Melayang",
            Self::Right => "Kanan",
            Self::Left => "Kiri",
            Self::BottomRight => "IG Kanan",
            Self::BottomLeft => "IG Kiri",
        }
    }
}

/// Magnetic drag-target resolver over normalized stage coordinates `(nx, ny)` in `0.0..=1.0`.
/// Returns `None` inside the forbidden Bottom-Center Subtitle Safe Zone (`ny >= 0.62 && 0.30..=0.70`)!
#[must_use]
pub fn snap_drag_point_to_anchor(nx: f64, ny: f64) -> Option<LiveChatAnchor> {
    let x = if nx.is_finite() {
        nx.clamp(0.0, 1.0)
    } else {
        0.5
    };
    let y = if ny.is_finite() {
        ny.clamp(0.0, 1.0)
    } else {
        0.5
    };
    if y <= 0.27 {
        return Some(LiveChatAnchor::Top);
    }
    if y >= 0.62 {
        if (0.30..=0.70).contains(&x) {
            return None; // Forbidden bottom-center subtitle zone!
        }
        return Some(if x < 0.5 {
            LiveChatAnchor::BottomLeft
        } else {
            LiveChatAnchor::BottomRight
        });
    }
    Some(if x < 0.38 {
        LiveChatAnchor::Left
    } else {
        LiveChatAnchor::Right
    })
}

/// Generates a fresh, perceptually uniform **OKLCH Pastel** color per user per episode/session.
/// Guarantees Savero & Soffie always land 150°–205° apart on the hue wheel with soft pastel chroma
/// (`C = 0.115`) and uniform dark-video legibility (`L = 0.83`), zero manual color picking needed!
#[must_use]
pub fn pastel_oklch_for_profile(profile: &str, session_seed: u64) -> String {
    let base_hue = (session_seed % 360) as u32;
    let hue = if profile.eq_ignore_ascii_case("savero") {
        base_hue
    } else if profile.eq_ignore_ascii_case("soffie") {
        let spread = 150 + ((session_seed.wrapping_shr(9)) % 56) as u32;
        (base_hue + spread) % 360
    } else {
        let mut h: u64 = 14_695_981_039_346_656_037 ^ session_seed;
        for b in profile.to_ascii_lowercase().as_bytes() {
            h ^= u64::from(*b);
            h = h.wrapping_mul(1_099_511_628_211);
        }
        (h % 360) as u32
    };
    format!("oklch(0.83 0.115 {hue})")
}

/// Scheduled frameless floating bullet produced by the Bilibili Kinematic Anti-Overlap Scheduler.
#[derive(Debug, Clone, PartialEq)]
pub struct ScheduledDanmaku<'a> {
    pub row: &'a CinemaDanmakuRow,
    pub lane: usize,
    pub progress: f64,
    pub top_pct: f64,
    pub effective_sec: f64,
}

/// Bilibili `CommentCoreLibrary`-grade **Kinematic Time-Space Track Allocation Scheduler**.
/// Allocates every message into the topmost non-overlapping lane in the Upper Safe Band (`6%..28%`),
/// verifying BOTH entry tail-clearance AND no-catch-up exit clearance for variable message lengths!
#[must_use]
pub fn schedule_danmaku_tracks<'a>(
    rows: &'a [CinemaDanmakuRow],
    cur_sec: f64,
    sub_offset: f64,
    sub_scale: f64,
    speed_sec: f64,
    stage_width_px: f64,
    lane_count: usize,
) -> Vec<ScheduledDanmaku<'a>> {
    let lanes = lane_count.clamp(2, 6);
    let dur = speed_sec.clamp(5.0, 14.0);
    let stage_w = stage_width_px.clamp(360.0, 3840.0);
    let gap_px = 38.0;

    // Collect relevant window: look back `2.5 * dur` so upstream lane occupancy is 100% deterministic!
    let mut items: Vec<(&'a CinemaDanmakuRow, f64)> = rows
        .iter()
        .map(|dm| (dm, dm.effective_video_sec(sub_offset, sub_scale)))
        .filter(|(_, eff)| {
            let age = cur_sec - *eff;
            (-0.30..=(dur * 2.5)).contains(&age)
        })
        .collect();

    items.sort_by(|a, b| a.1.total_cmp(&b.1).then_with(|| a.0.id.cmp(&b.0.id)));

    #[derive(Clone, Copy)]
    struct LaneSlot {
        enter_t: f64,
        exit_t: f64,
        width_px: f64,
        vel_px_s: f64,
    }
    let mut track_last: Vec<Option<LaneSlot>> = vec![None; lanes];
    let mut visible = Vec::new();

    for (dm, eff_sec) in items {
        let reply_chars = dm
            .reply_to_profile
            .as_deref()
            .map_or(0, |r| r.chars().count() + 2);
        let text_chars = dm.profile.chars().count() + reply_chars + dm.body.chars().count() + 2;
        let width_px = (34.0 + (text_chars as f64) * 8.4).clamp(110.0, 460.0);
        let vel_px_s = (stage_w + width_px) / dur;
        let enter_t = eff_sec;
        let exit_t = enter_t + dur;

        // First-fit top-down lane search checking BOTH entry clearance & no-catch-up exit clearance
        let mut chosen_lane: Option<usize> = None;
        for (lane_idx, slot_opt) in track_last.iter().enumerate() {
            let safe = match slot_opt {
                None => true,
                Some(prev) => {
                    let prev_clear_enter_t =
                        prev.enter_t + (prev.width_px + gap_px) / prev.vel_px_s;
                    let entry_ok = enter_t >= prev_clear_enter_t;
                    let catchup_ok = exit_t >= prev.exit_t + (gap_px / vel_px_s);
                    entry_ok && catchup_ok
                }
            };
            if safe {
                chosen_lane = Some(lane_idx);
                break;
            }
        }

        // Graceful overflow fallback: pick lane whose previous bullet clears earliest
        let lane = chosen_lane.unwrap_or_else(|| {
            track_last
                .iter()
                .enumerate()
                .min_by(|(_, a), (_, b)| {
                    let ta = a.map_or(f64::NEG_INFINITY, |s| {
                        s.enter_t + (s.width_px + gap_px) / s.vel_px_s
                    });
                    let tb = b.map_or(f64::NEG_INFINITY, |s| {
                        s.enter_t + (s.width_px + gap_px) / s.vel_px_s
                    });
                    ta.total_cmp(&tb)
                })
                .map_or(0, |(idx, _)| idx)
        });

        track_last[lane] = Some(LaneSlot {
            enter_t,
            exit_t,
            width_px,
            vel_px_s,
        });

        let age = cur_sec - eff_sec;
        if (-0.30..=dur).contains(&age) {
            let progress = ((age + 0.30) / (dur + 0.30)).clamp(0.0, 1.0);
            // Strictly confined to Upper Safe Band (~5.5% to ~27.5%), away from center faces & bottom subtitles!
            let lane_step = if lanes <= 4 { 5.4 } else { 4.6 };
            let top_pct = 5.5 + (lane as f64) * lane_step;
            visible.push(ScheduledDanmaku {
                row: dm,
                lane,
                progress,
                top_pct,
                effective_sec: eff_sec,
            });
        }
    }

    visible.truncate(18);
    visible
}

/// Live Chat display mode across Desktop & iOS (Floating Danmaku, YouTube-style Right Side Panel, Both, or Off).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LiveChatDisplayMode {
    Floating,
    SidePanel,
    #[default]
    Both,
    Off,
}

impl LiveChatDisplayMode {
    pub const ALL: [Self; 4] = [Self::Both, Self::SidePanel, Self::Floating, Self::Off];

    #[must_use]
    pub const fn shows_floating(self) -> bool {
        matches!(self, Self::Floating | Self::Both)
    }

    #[must_use]
    pub const fn shows_side_panel(self) -> bool {
        matches!(self, Self::SidePanel | Self::Both)
    }

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Both => "both",
            Self::SidePanel => "side_panel",
            Self::Floating => "floating",
            Self::Off => "off",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Both => "Keduanya",
            Self::SidePanel => "Panel Kanan",
            Self::Floating => "Melayang",
            Self::Off => "Mati",
        }
    }
}

/// Live Chat replay / history tab inside the YouTube-style right panel.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LiveChatHistoryScope {
    /// YouTube Live Chat Replay: messages appear synced to current video second (`<= cur_sec + 0.5`).
    #[default]
    ReplaySynced,
    /// Full chronological history of this episode/movie regardless of current playback position.
    AllHistory,
    /// Shows all live chat entries typed by the active profile (`Savero` or `Soffie`) for easy review/management.
    MineOnly,
}

impl LiveChatHistoryScope {
    pub const ALL: [Self; 3] = [Self::ReplaySynced, Self::AllHistory, Self::MineOnly];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::ReplaySynced => "replay_synced",
            Self::AllHistory => "all_history",
            Self::MineOnly => "mine_only",
        }
    }

    #[must_use]
    pub const fn subtitle(self) -> &'static str {
        match self {
            Self::ReplaySynced => "Sinkron dengan detik video berjalan",
            Self::AllHistory => "Seluruh riwayat dari 0:00 sampai selesai",
            Self::MineOnly => "Khusus ketikan live chat milikmu sendiri",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::ReplaySynced => "Rekaman Live Chat",
            Self::AllHistory => "Semua Riwayat",
            Self::MineOnly => "Live Chat-ku",
        }
    }
}

/// Persistent history visibility filter configurable in Live Chat Settings (`⋮`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LiveChatAuthorFilter {
    #[default]
    All,
    Mine,
    Partner,
    SessionOnly,
}

impl LiveChatAuthorFilter {
    pub const ALL: [Self; 4] = [Self::All, Self::Mine, Self::Partner, Self::SessionOnly];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::All => "all",
            Self::Mine => "mine",
            Self::Partner => "partner",
            Self::SessionOnly => "session_only",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::All => "Semua Riwayat",
            Self::Mine => "Milikku Saja",
            Self::Partner => "Pasangan Saja",
            Self::SessionOnly => "Hanya Sesi Ini",
        }
    }
}

/// Pure deterministic filter for Live Chat replay & history panels (backward-compatible wrapper).
#[must_use]
pub fn filter_live_chat_rows<'a>(
    rows: &'a [CinemaDanmakuRow],
    cur_sec: f64,
    scope: LiveChatHistoryScope,
    author_filter: LiveChatAuthorFilter,
    active_profile: CoupleProfile,
    session_started_iso: &str,
) -> Vec<&'a CinemaDanmakuRow> {
    filter_live_chat_rows_anchored(
        rows,
        cur_sec,
        0.0,
        1.0,
        None,
        scope,
        author_filter,
        active_profile,
        session_started_iso,
        "",
    )
}

/// Subtitle-anchored sliding-window filter for Live Chat Replay, Corner IG/TikTok Overlay,
/// All History, and My Live Chats (with optional search query & seek-reset window floor!).
#[allow(clippy::too_many_arguments)]
#[must_use]
pub fn filter_live_chat_rows_anchored<'a>(
    rows: &'a [CinemaDanmakuRow],
    cur_sec: f64,
    sub_offset: f64,
    sub_scale: f64,
    replay_window_sec: Option<f64>,
    scope: LiveChatHistoryScope,
    author_filter: LiveChatAuthorFilter,
    active_profile: CoupleProfile,
    session_started_iso: &str,
    search_query: &str,
) -> Vec<&'a CinemaDanmakuRow> {
    let me = active_profile.as_str();
    let q = search_query.trim().to_ascii_lowercase();
    let cur = cur_sec.max(0.0);
    let mut matched: Vec<(&'a CinemaDanmakuRow, f64)> = rows
        .iter()
        .filter_map(|dm| {
            let eff = dm.effective_video_sec(sub_offset, sub_scale);
            let is_mine = dm.profile.eq_ignore_ascii_case(me);
            let pass_scope = match scope {
                LiveChatHistoryScope::MineOnly => is_mine,
                LiveChatHistoryScope::ReplaySynced => {
                    if eff > cur + 0.35 {
                        return None;
                    }
                    if let Some(win) = replay_window_sec
                        && eff < (cur - win.max(5.0)).max(0.0)
                    {
                        return None;
                    }
                    matches_author_filter(dm, is_mine, author_filter, session_started_iso)
                }
                LiveChatHistoryScope::AllHistory => {
                    matches_author_filter(dm, is_mine, author_filter, session_started_iso)
                }
            };
            if !pass_scope {
                return None;
            }
            if !q.is_empty() {
                let in_body = dm.body.to_ascii_lowercase().contains(&q);
                let in_prof = dm.profile.to_ascii_lowercase().contains(&q);
                let in_reply = dm
                    .reply_to_profile
                    .as_deref()
                    .is_some_and(|r| r.to_ascii_lowercase().contains(&q));
                if !(in_body || in_prof || in_reply) {
                    return None;
                }
            }
            Some((dm, eff))
        })
        .collect();
    matched.sort_by(|a, b| a.1.total_cmp(&b.1).then_with(|| a.0.id.cmp(&b.0.id)));
    matched.into_iter().map(|(dm, _)| dm).collect()
}

fn matches_author_filter(
    dm: &CinemaDanmakuRow,
    is_mine: bool,
    author_filter: LiveChatAuthorFilter,
    session_started_iso: &str,
) -> bool {
    match author_filter {
        LiveChatAuthorFilter::All => true,
        LiveChatAuthorFilter::Mine => is_mine,
        LiveChatAuthorFilter::Partner => !is_mine,
        LiveChatAuthorFilter::SessionOnly => {
            session_started_iso.is_empty() || dm.created_at.as_str() >= session_started_iso
        }
    }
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
    #[serde(default)]
    pub canonical_time_sec: Option<f64>,
    #[serde(default)]
    pub reply_to_id: Option<String>,
    #[serde(default)]
    pub reply_to_profile: Option<String>,
    #[serde(default)]
    pub reply_preview: Option<String>,
    #[serde(default)]
    pub is_pinned: bool,
    pub body: String,
    #[serde(default = "default_mood_str")]
    pub mood: String,
    pub created_at: String,
}

impl CinemaDanmakuRow {
    #[must_use]
    pub fn effective_video_sec(&self, sub_offset: f64, sub_scale: f64) -> f64 {
        if let Some(canon) = self
            .canonical_time_sec
            .filter(|v| v.is_finite() && *v >= 0.0)
        {
            return canonical_to_video_sec(canon, sub_offset, sub_scale);
        }
        self.video_time_sec.max(0.0)
    }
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
    #[serde(default)]
    pub quality_label: Option<String>,
    #[serde(default)]
    pub latest_season: Option<i32>,
    #[serde(default)]
    pub latest_episode: Option<i32>,
}

impl CinemaCatalogItem {
    #[must_use]
    pub fn latest_episode_badge(&self) -> Option<String> {
        let s = self.latest_season.filter(|&v| v >= 1)?;
        let e = self.latest_episode.filter(|&v| v >= 1)?;
        Some(format!("Ep Baru S{s} E{e}"))
    }

    #[must_use]
    pub fn is_explicit_cam(&self) -> bool {
        self.quality_label
            .as_deref()
            .is_some_and(|q| q.trim().eq_ignore_ascii_case("cam"))
    }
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
            has_digital_release: None,
            likely_cam: self.is_explicit_cam(),
            quality_label: self.quality_label.clone(),
            origin_countries: Vec::new(),
            genre_ids: self.genre_ids.clone(),
            tmdb_reviews: Vec::new(),
        }
    }
}

/// Live Indonesian theatrical release + TIX ID direct booking metadata synced 3x daily via Supabase.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CinemaTheatricalEntry {
    pub tmdb_id: i64,
    pub title: String,
    #[serde(default)]
    pub original_title: Option<String>,
    #[serde(default)]
    pub poster_path: Option<String>,
    #[serde(default)]
    pub backdrop_path: Option<String>,
    #[serde(default)]
    pub release_date_id: Option<String>,
    #[serde(default)]
    pub earliest_digital_date: Option<String>,
    #[serde(default)]
    pub has_digital_provider: bool,
    #[serde(default)]
    pub likely_cam: bool,
    #[serde(default)]
    pub quality_label: String,
    #[serde(default)]
    pub tix_url: Option<String>,
    #[serde(default)]
    pub tix_title: Option<String>,
    #[serde(default)]
    pub synced_at: Option<String>,
}

impl CinemaTheatricalEntry {
    pub const TIX_SEMARANG_HOME: &'static str =
        "https://app.tix.id/home?city_id=973818514206887936";

    #[must_use]
    pub fn effective_tix_url(&self) -> String {
        self.tix_url
            .as_deref()
            .map(str::trim)
            .filter(|u| u.starts_with("https://"))
            .map(str::to_owned)
            .unwrap_or_else(|| Self::TIX_SEMARANG_HOME.to_owned())
    }
}

/// Shared 1-row Last-Write-Wins subtitle sync record (`public.cinema_subtitle_sync`)
/// synchronized across Savero & Soffie on Desktop and iOS per `(media_type, external_id, season, episode, provider_id)`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaSubtitleSyncRecord {
    pub media_type: String,
    pub external_id: String,
    #[serde(default = "default_one")]
    pub season: i32,
    #[serde(default = "default_one")]
    pub episode: i32,
    pub provider_id: String,
    #[serde(default = "default_sub_mode")]
    pub subtitle_mode: String,
    #[serde(default = "default_sub_source")]
    pub subtitle_source: String,
    #[serde(default)]
    pub subtitle_track_id: Option<String>,
    #[serde(default)]
    pub subtitle_url: Option<String>,
    #[serde(default)]
    pub subtitle_label: Option<String>,
    #[serde(default = "default_sub_lang")]
    pub subtitle_lang: String,
    #[serde(default)]
    pub subtitle_fingerprint: String,
    #[serde(default)]
    pub offset_sec: f64,
    #[serde(default = "default_scale_one")]
    pub scale: f64,
    #[serde(default = "default_sync_origin")]
    pub sync_origin: String,
    pub updated_by: String,
    #[serde(default)]
    pub updated_at: Option<String>,
}

fn default_sub_mode() -> String {
    "external".to_owned()
}

fn default_sub_source() -> String {
    "opensubtitles".to_owned()
}

fn default_sub_lang() -> String {
    "id".to_owned()
}

const fn default_scale_one() -> f64 {
    1.0
}

fn default_sync_origin() -> String {
    "manual".to_owned()
}

impl CinemaSubtitleSyncRecord {
    #[must_use]
    pub fn badge_label(&self) -> String {
        let origin = match self.sync_origin.as_str() {
            "ai" => "Sinkron AI",
            "alass" => "Otomatis",
            _ => "Manual",
        };
        format!("Tersimpan ({origin}, {})", self.updated_by)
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
    #[serde(default)]
    pub air_date: Option<String>,
    /// Original canonical TMDB episode number before episode-group / 2-in-1 renumbering
    /// (ensures OpenSubtitles resolves the true segment even under Max/DVD/Paired ordering!).
    #[serde(default)]
    pub tmdb_episode_number: Option<i32>,
    /// Second half-hour segment metadata when the server streams a 2-in-1 paired cartoon episode
    /// (e.g. Gumball S1:E1 = `The Responsible` + `The DVD` in one ~23m video file).
    #[serde(default)]
    pub paired_second_title: Option<String>,
    #[serde(default)]
    pub paired_second_overview: Option<String>,
    #[serde(default)]
    pub paired_second_still_url: Option<String>,
    #[serde(default)]
    pub paired_second_tmdb_ep: Option<i32>,
    #[serde(default)]
    pub paired_split_ratio: Option<f64>,
}

impl CinemaEpisodeItem {
    #[must_use]
    pub const fn is_paired(&self) -> bool {
        self.paired_second_title.is_some()
    }

    #[must_use]
    pub fn primary_segment_title(&self) -> &str {
        if self.paired_second_title.is_some()
            && let Some((first, _)) = self.name.split_once(" / ")
        {
            first.trim()
        } else {
            self.name.trim()
        }
    }

    #[must_use]
    pub fn primary_segment_overview(&self) -> &str {
        let raw = self.overview.trim();
        if !self.is_paired() {
            return raw;
        }
        let first_part = raw.split(" · 2. ").next().unwrap_or(raw).trim();
        if let Some(rest) = first_part.strip_prefix("1. ")
            && let Some((_, body)) = rest.split_once(": ")
        {
            return body.trim();
        }
        first_part
    }

    #[must_use]
    pub fn canonical_first_tmdb_ep(&self) -> i32 {
        self.tmdb_episode_number
            .unwrap_or(self.episode_number)
            .max(1)
    }

    #[must_use]
    pub fn split_sec_for_duration(&self, actual_duration_sec: f64) -> f64 {
        let ratio = self.paired_split_ratio.unwrap_or(0.50).clamp(0.42, 0.58);
        (actual_duration_sec.max(60.0) * ratio).round()
    }

    /// Returns `true` when TMDB reports an explicit future `air_date` (`YYYY-MM-DD`)
    /// strictly after `today_ymd` (e.g. `"2026-12-29"`).
    #[must_use]
    pub fn is_unreleased_on(&self, today_ymd: &str) -> bool {
        let Some(raw) = self.air_date.as_deref().map(str::trim) else {
            return false;
        };
        if raw.len() < 10 || today_ymd.len() < 10 {
            return false;
        }
        let d = &raw[..10];
        let t = &today_ymd[..10];
        let is_ymd = |s: &str| {
            let b = s.as_bytes();
            b[4] == b'-'
                && b[7] == b'-'
                && b[..4].iter().all(u8::is_ascii_digit)
                && b[5..7].iter().all(u8::is_ascii_digit)
                && b[8..10].iter().all(u8::is_ascii_digit)
        };
        is_ymd(d) && is_ymd(t) && d > t
    }

    /// Formats TMDB `YYYY-MM-DD` `air_date` into concise Indonesian date (e.g. `"1 Jan 2027"`).
    #[must_use]
    pub fn formatted_air_date_id(&self) -> Option<String> {
        let raw = self.air_date.as_deref()?.trim();
        if raw.len() < 10 {
            return None;
        }
        let year = raw.get(0..4)?;
        let month: usize = raw.get(5..7)?.parse().ok()?;
        let day: u32 = raw.get(8..10)?.parse().ok()?;
        if !(1..=12).contains(&month) || !(1..=31).contains(&day) {
            return None;
        }
        const MONTHS_ID: [&str; 12] = [
            "Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des",
        ];
        Some(format!("{day} {} {year}", MONTHS_ID[month - 1]))
    }
}

/// Detects whether a streaming video file is a paired 2-in-1 broadcast episode (e.g. ~23 min)
/// while the TMDB episode catalog lists individual ~11–12 minute segments.
#[must_use]
pub fn is_paired_double_segment_stream(
    actual_duration_sec: f64,
    episodes: &[CinemaEpisodeItem],
) -> bool {
    if !actual_duration_sec.is_finite() || actual_duration_sec < 1020.0 || episodes.len() < 4 {
        return false;
    }
    if episodes.iter().any(CinemaEpisodeItem::is_paired) {
        return false;
    }
    let mut runtimes: Vec<i32> = episodes
        .iter()
        .filter_map(|e| e.runtime)
        .filter(|&rt| (6..=16).contains(&rt))
        .collect();
    if runtimes.len() < (episodes.len() / 2).max(2) {
        return false;
    }
    runtimes.sort_unstable();
    let median_min = f64::from(runtimes[runtimes.len() / 2]);
    let median_sec = median_min * 60.0;
    let ratio = actual_duration_sec / median_sec;
    (1.68..=2.55).contains(&ratio)
}

/// Selects the most authoritative official streaming/broadcast TMDB Episode Group for paired
/// short-segment shows (prioritizing `Max (US)`, `Hulu`, `Netflix`, `Disney+`, `DVD Order`).
#[must_use]
pub fn select_preferred_streaming_episode_group(
    groups: &[CinemaEpisodeGroupSummary],
) -> Option<&CinemaEpisodeGroupSummary> {
    let score = |g: &CinemaEpisodeGroupSummary| -> i32 {
        let n = g.name.to_ascii_lowercase();
        if n.contains("special") || n.contains("production") {
            return -10;
        }
        let mut s = 0;
        if n.contains("max (us)") || n.contains("hbo max") {
            s += 100;
        } else if n.contains("max") || n.contains("hulu") {
            s += 90;
        } else if n.contains("netflix") || n.contains("disney") || n.contains("amazon") {
            s += 80;
        } else if n.contains("streaming") || n.contains("digital") || n.contains("itunes") {
            s += 70;
        } else if n.contains("dvd") || n.contains("tv") || n.contains("aired") {
            s += 55;
        }
        match g.group_type {
            4 => s += 15,
            6 => s += 12,
            3 => s += 8,
            _ => {}
        }
        s
    };
    groups
        .iter()
        .filter(|g| score(g) > 0)
        .max_by_key(|g| score(g))
}

/// Combines adjacent 11–12 minute segments into paired 2-in-1 (~23 min) streaming episodes
/// (`36 ep @ 12m` -> `18 ep @ 23–24m`) while preserving canonical TMDB episode IDs & split ratio
/// for both halves so subtitles and chapter jumps stay 100% accurate.
#[must_use]
pub fn pair_episodes_two_in_one(episodes: &[CinemaEpisodeItem]) -> Vec<CinemaEpisodeItem> {
    if episodes.len() < 2 || episodes.iter().any(CinemaEpisodeItem::is_paired) {
        return episodes.to_vec();
    }
    let mut out = Vec::with_capacity(episodes.len().div_ceil(2));
    let mut idx = 0usize;
    let mut pair_ep_num = 1i32;
    while idx < episodes.len() {
        let first = &episodes[idx];
        if first.runtime.is_some_and(|rt| rt >= 18) || idx + 1 >= episodes.len() {
            let mut single = first.clone();
            if single.tmdb_episode_number.is_none() {
                single.tmdb_episode_number = Some(first.episode_number);
            }
            single.episode_number = pair_ep_num;
            out.push(single);
            idx += 1;
            pair_ep_num += 1;
            continue;
        }
        let second = &episodes[idx + 1];
        let rt1 = first.runtime.unwrap_or(11).max(1);
        let rt2 = second.runtime.unwrap_or(11).max(1);
        let combined_rt = rt1 + rt2;
        let split_ratio = (f64::from(rt1) / f64::from(combined_rt)).clamp(0.42, 0.58);
        let combined_overview = match (first.overview.trim(), second.overview.trim()) {
            ("", "") => String::new(),
            (a, "") => a.to_owned(),
            ("", b) => b.to_owned(),
            (a, b) => format!("1. {}: {a} · 2. {}: {b}", first.name, second.name),
        };
        out.push(CinemaEpisodeItem {
            id: first.id,
            season_number: first.season_number,
            episode_number: pair_ep_num,
            name: format!("{} / {}", first.name, second.name),
            overview: combined_overview,
            still_url: first.still_url.clone().or_else(|| second.still_url.clone()),
            runtime: Some(combined_rt),
            air_date: first.air_date.clone().or_else(|| second.air_date.clone()),
            tmdb_episode_number: Some(first.canonical_first_tmdb_ep()),
            paired_second_title: Some(second.name.clone()),
            paired_second_overview: Some(second.overview.clone()),
            paired_second_still_url: second.still_url.clone(),
            paired_second_tmdb_ep: Some(second.canonical_first_tmdb_ep()),
            paired_split_ratio: Some(split_ratio),
        });
        idx += 2;
        pair_ep_num += 1;
    }
    out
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
    #[serde(default)]
    pub has_digital_release: Option<bool>,
    #[serde(default)]
    pub likely_cam: bool,
    #[serde(default)]
    pub quality_label: Option<String>,
    #[serde(default)]
    pub origin_countries: Vec<String>,
    #[serde(default)]
    pub genre_ids: Vec<i32>,
    #[serde(default)]
    pub tmdb_reviews: Vec<TmdbUserReview>,
}

impl CinemaTitleDetail {
    /// Detects anime series safely WITHOUT mutating `media_type` (preserving DB primary keys
    /// in `cinema_watch_progress` / `cinema_subtitle_sync` and provider routing).
    #[must_use]
    pub fn is_anime_series(&self) -> bool {
        if self.media_type == CinemaMediaType::Anime {
            return true;
        }
        if self.media_type != CinemaMediaType::Tv {
            return false;
        }
        let has_animation = self.genre_ids.contains(&16)
            || self
                .genres
                .iter()
                .any(|g| g.eq_ignore_ascii_case("Animation") || g.eq_ignore_ascii_case("Animasi"));
        let is_jp = self
            .original_language
            .as_deref()
            .is_some_and(|l| l.eq_ignore_ascii_case("ja"))
            || self
                .origin_countries
                .iter()
                .any(|c| c.eq_ignore_ascii_case("JP"));
        has_animation && is_jp
    }
}

/// Picture zoom/crop presets for the Fase 2 Slide-In Picture & Sound Panel.
/// Applied directly to `<video>` inside the subframe bridge so overlays & subtitles stay unscaled.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PictureZoomPreset {
    #[default]
    Off,
    RemoveBlackBars,
    Zoom110,
    Zoom125,
    Zoom133,
}

impl PictureZoomPreset {
    pub const ALL: [Self; 5] = [
        Self::Off,
        Self::RemoveBlackBars,
        Self::Zoom110,
        Self::Zoom125,
        Self::Zoom133,
    ];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::RemoveBlackBars => "remove_black_bars",
            Self::Zoom110 => "zoom_110",
            Self::Zoom125 => "zoom_125",
            Self::Zoom133 => "zoom_133",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Off => "Off",
            Self::RemoveBlackBars => "Hapus Garis Hitam",
            Self::Zoom110 => "110%",
            Self::Zoom125 => "125%",
            Self::Zoom133 => "133%",
        }
    }

    /// Fixed scale factor applied on `<video>` (1.34 smoothly crops 2.39:1 baked letterboxes inside 16:9).
    #[must_use]
    pub const fn css_scale(self) -> f64 {
        match self {
            Self::Off => 1.0,
            Self::RemoveBlackBars => 1.34,
            Self::Zoom110 => 1.10,
            Self::Zoom125 => 1.25,
            Self::Zoom133 => 1.33,
        }
    }
}

/// Web Audio DSP sound presets for the Fase 2 Slide-In Picture & Sound Panel.
/// Strictly lazy-attached inside subframe JS only when != Normal or boost > 100%.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SoundPreset {
    #[default]
    Normal,
    DialogueBoost,
    NightMode,
}

impl SoundPreset {
    pub const ALL: [Self; 3] = [Self::Normal, Self::DialogueBoost, Self::NightMode];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Normal => "normal",
            Self::DialogueBoost => "dialogue_boost",
            Self::NightMode => "night_mode",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Normal => "Normal",
            Self::DialogueBoost => "Perjelas Dialog",
            Self::NightMode => "Mode Malam",
        }
    }

    #[must_use]
    pub const fn subtitle(self) -> &'static str {
        match self {
            Self::Normal => "Suara asli dari stream tanpa pemrosesan.",
            Self::DialogueBoost => "Menonjolkan frekuensi vokal (1–4 kHz) agar percakapan lebih jernih.",
            Self::NightMode => "Meratakan ledakan keras dan mengangkat dialog pelan untuk nonton malam.",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayerPictureAudioConfig {
    #[serde(default)]
    pub zoom: PictureZoomPreset,
    #[serde(default = "default_pct_100")]
    pub brightness_pct: u16,
    #[serde(default = "default_pct_100")]
    pub contrast_pct: u16,
    #[serde(default = "default_pct_100")]
    pub saturation_pct: u16,
    #[serde(default)]
    pub sound_preset: SoundPreset,
    #[serde(default = "default_pct_100")]
    pub volume_boost_pct: u16,
}

const fn default_pct_100() -> u16 {
    100
}

impl Default for PlayerPictureAudioConfig {
    fn default() -> Self {
        Self {
            zoom: PictureZoomPreset::Off,
            brightness_pct: 100,
            contrast_pct: 100,
            saturation_pct: 100,
            sound_preset: SoundPreset::Normal,
            volume_boost_pct: 100,
        }
    }
}

impl PlayerPictureAudioConfig {
    /// True when all picture sliders are neutral — CSS `--savero-video-filter` MUST evaluate
    /// strictly to `"none"` to preserve zero-copy Windows DirectComposition Hardware MPO!
    #[must_use]
    pub const fn is_filter_neutral(&self) -> bool {
        self.brightness_pct == 100 && self.contrast_pct == 100 && self.saturation_pct == 100
    }

    /// True only when Web Audio DSP must attach to `<video>`.
    #[must_use]
    pub const fn is_audio_dsp_needed(&self) -> bool {
        !matches!(self.sound_preset, SoundPreset::Normal) || self.volume_boost_pct > 100
    }

    #[must_use]
    pub fn css_filter_value(&self) -> String {
        if self.is_filter_neutral() {
            return "none".to_owned();
        }
        let b = f64::from(self.brightness_pct.clamp(60, 150)) / 100.0;
        let c = f64::from(self.contrast_pct.clamp(60, 150)) / 100.0;
        let s = f64::from(self.saturation_pct.clamp(0, 180)) / 100.0;
        format!("brightness({b:.2}) contrast({c:.2}) saturate({s:.2})")
    }

    #[must_use]
    pub const fn is_all_default(&self) -> bool {
        matches!(self.zoom, PictureZoomPreset::Off)
            && self.is_filter_neutral()
            && !self.is_audio_dsp_needed()
    }
}

/// Positioning mode for Double Subtitles secondary track.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SecondarySubtitlePosition {
    /// Top-center warm golden subtitle (default, ala `dual-subs.jpg`).
    #[default]
    TopCenter,
    /// Stacked cleanly directly above the primary subtitle at the bottom.
    StackedAbovePrimary,
}

impl SecondarySubtitlePosition {
    pub const ALL: [Self; 2] = [Self::TopCenter, Self::StackedAbovePrimary];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::TopCenter => "top_center",
            Self::StackedAbovePrimary => "stacked_above_primary",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::TopCenter => "Atas Tengah Layar",
            Self::StackedAbovePrimary => "Tumpuk di Atas Sub Utama",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SecondarySubtitleAppearance {
    #[serde(default)]
    pub position: SecondarySubtitlePosition,
    #[serde(default = "default_sec_sub_scale")]
    pub font_scale_pct: u8,
    #[serde(default = "default_sec_sub_color")]
    pub text_color: String,
    #[serde(default)]
    pub bg_opacity_pct: u8,
}

const fn default_sec_sub_scale() -> u8 {
    86
}

fn default_sec_sub_color() -> String {
    "#FDE68A".to_owned()
}

impl Default for SecondarySubtitleAppearance {
    fn default() -> Self {
        Self {
            position: SecondarySubtitlePosition::TopCenter,
            font_scale_pct: default_sec_sub_scale(),
            text_color: default_sec_sub_color(),
            bg_opacity_pct: 0,
        }
    }
}

impl SecondarySubtitleAppearance {
    #[must_use]
    pub fn inline_css(&self, primary: &SubtitleAppearance, top_safe_pct: f64) -> String {
        let base_px = f64::from(primary.font_size_px.clamp(16, 36));
        let scaled = (base_px * (f64::from(self.font_scale_pct.clamp(65, 105)) / 100.0))
            .round()
            .clamp(14.0, 34.0) as u8;
        let derived = SubtitleAppearance {
            font_size_px: scaled,
            bg_opacity_pct: self.bg_opacity_pct,
            bottom_offset_px: primary.bottom_offset_px,
            font_family: primary.font_family.clone(),
            edge_style: primary.edge_style.clone(),
            text_color: self.text_color.clone(),
        };
        let has_box = self.bg_opacity_pct >= 5;
        let bg = if has_box {
            let alpha = f64::from(self.bg_opacity_pct.min(90)) / 100.0;
            format!("rgba(0,0,0,{alpha:.2})")
        } else {
            "transparent".to_owned()
        };
        let pad = if has_box { "0.16em 0.48em" } else { "0" };
        let radius = if has_box { "5px" } else { "0" };
        let pos_css = match self.position {
            SecondarySubtitlePosition::TopCenter => format!("top:{:.1}%;", top_safe_pct.clamp(4.0, 18.0)),
            SecondarySubtitlePosition::StackedAbovePrimary => String::new(),
        };
        format!(
            "{pos_css}font-size:{};font-family:{};color:{};background:{bg};padding:{pad};border-radius:{radius};text-shadow:{};-webkit-text-stroke:{};paint-order:stroke fill;",
            derived.css_responsive_size("cqw"),
            derived.css_font_stack(),
            derived.text_color,
            derived.css_text_shadow(),
            derived.css_text_stroke(),
        )
    }
}

/// Formats `-MM:SS` / `-H:MM:SS` remaining time and predicted local finish clock (`Selesai HH:MM`),
/// adjusting remaining real-time duration by `playback_rate`.
#[must_use]
pub fn format_remaining_and_finish_clock(
    cur_sec: f64,
    dur_sec: f64,
    playback_rate: f64,
    now_local_hm: (u32, u32),
) -> (String, String) {
    if !dur_sec.is_finite() || dur_sec <= 1.0 {
        return ("-0:00".to_owned(), String::new());
    }
    let cur = cur_sec.max(0.0).min(dur_sec);
    let rem_media = (dur_sec - cur).max(0.0);
    let rem_whole = rem_media.round() as u64;
    let h = rem_whole / 3600;
    let m = (rem_whole % 3600) / 60;
    let s = rem_whole % 60;
    let rem_str = if h > 0 {
        format!("-{h}:{m:02}:{s:02}")
    } else {
        format!("-{m:02}:{s:02}")
    };

    let rate = if playback_rate.is_finite() && playback_rate >= 0.25 {
        playback_rate.clamp(0.25, 4.0)
    } else {
        1.0
    };
    let rem_wall_mins = ((rem_media / rate) / 60.0).ceil() as u32;
    let total_mins = (now_local_hm.0 % 24) * 60 + (now_local_hm.1 % 60) + rem_wall_mins;
    let end_h = (total_mins / 60) % 24;
    let end_m = total_mins % 60;
    let finish_str = format!("Selesai {end_h:02}:{end_m:02}");
    (rem_str, finish_str)
}

// MARK: - Fase 3: Discover Split-View, Critic Reviews, & Anime Filler Models

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CinemaDiscoverMediaFilter {
    #[default]
    All,
    Movie,
    Tv,
    Anime,
}

impl CinemaDiscoverMediaFilter {
    pub const ALL: [Self; 4] = [Self::All, Self::Movie, Self::Tv, Self::Anime];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::All => "all",
            Self::Movie => "movie",
            Self::Tv => "tv",
            Self::Anime => "anime",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::All => "Semua",
            Self::Movie => "Film",
            Self::Tv => "Serial",
            Self::Anime => "Anime",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CinemaDiscoverSort {
    #[default]
    Popularity,
    Rating,
    ReleaseDate,
    VoteCount,
}

impl CinemaDiscoverSort {
    pub const ALL: [Self; 4] = [
        Self::Popularity,
        Self::Rating,
        Self::ReleaseDate,
        Self::VoteCount,
    ];

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Popularity => "Terpopuler",
            Self::Rating => "Rating Tertinggi",
            Self::ReleaseDate => "Terbaru",
            Self::VoteCount => "Paling Banyak Diulas",
        }
    }

    #[must_use]
    pub const fn tmdb_movie_sort(self) -> &'static str {
        match self {
            Self::Popularity => "popularity.desc",
            Self::Rating => "vote_average.desc",
            Self::ReleaseDate => "primary_release_date.desc",
            Self::VoteCount => "vote_count.desc",
        }
    }

    #[must_use]
    pub const fn tmdb_tv_sort(self) -> &'static str {
        match self {
            Self::Popularity => "popularity.desc",
            Self::Rating => "vote_average.desc",
            Self::ReleaseDate => "first_air_date.desc",
            Self::VoteCount => "vote_count.desc",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct CinemaDiscoverFilters {
    #[serde(default)]
    pub media: CinemaDiscoverMediaFilter,
    #[serde(default)]
    pub sort: CinemaDiscoverSort,
    #[serde(default)]
    pub genre_id: Option<i32>,
    #[serde(default)]
    pub year: Option<i32>,
    #[serde(default)]
    pub origin_country: Option<String>,
    #[serde(default)]
    pub platform_id: Option<String>,
    #[serde(default)]
    pub min_rating: Option<f64>,
}

impl CinemaDiscoverFilters {
    #[must_use]
    pub fn has_active_filters(&self) -> bool {
        self.media != CinemaDiscoverMediaFilter::All
            || self.sort != CinemaDiscoverSort::Popularity
            || self.genre_id.is_some()
            || self.year.is_some()
            || self.origin_country.is_some()
            || self.platform_id.is_some()
            || self.min_rating.is_some()
    }
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct CinemaDiscoverPage {
    pub items: Vec<CinemaCatalogItem>,
    pub page: u32,
    pub total_pages: u32,
    pub total_results: u64,
}

pub const TMDB_DISCOVER_GENRES: &[(i32, &str)] = &[
    (28, "Aksi"),
    (12, "Petualangan"),
    (16, "Animasi"),
    (35, "Komedi"),
    (80, "Kriminal"),
    (99, "Dokumenter"),
    (18, "Drama"),
    (10751, "Keluarga"),
    (14, "Fantasi"),
    (27, "Horor"),
    (9648, "Misteri"),
    (10749, "Romansa"),
    (878, "Sci-Fi"),
    (53, "Thriller"),
    (10752, "Perang"),
    (10759, "Aksi & Petualangan (TV)"),
    (10765, "Sci-Fi & Fantasi (TV)"),
];

pub const TMDB_DISCOVER_COUNTRIES: &[(&str, &str)] = &[
    ("ID", "Indonesia"),
    ("KR", "Korea Selatan"),
    ("JP", "Jepang"),
    ("US", "Amerika Serikat"),
    ("GB", "Inggris"),
    ("TH", "Thailand"),
    ("CN", "Tiongkok"),
    ("ES", "Spanyol"),
    ("FR", "Prancis"),
];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TmdbUserReview {
    pub author: String,
    #[serde(default)]
    pub rating: Option<f64>,
    pub content: String,
    #[serde(default)]
    pub created_at: Option<String>,
    #[serde(default)]
    pub url: Option<String>,
}

/// Multi-source critic scores & reception (100% free: Wikidata CC0 + Wikipedia CC BY-SA + TMDB).
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct CinemaCriticReviews {
    pub media_type: String,
    pub tmdb_id: i64,
    #[serde(default)]
    pub imdb_id: Option<String>,
    #[serde(default)]
    pub rotten_tomatoes_pct: Option<u8>,
    #[serde(default)]
    pub rotten_tomatoes_critics_certified: Option<bool>,
    #[serde(default)]
    pub rotten_tomatoes_audience_pct: Option<u8>,
    #[serde(default)]
    pub rotten_tomatoes_audience_certified: Option<bool>,
    #[serde(default)]
    pub metacritic_score: Option<u8>,
    #[serde(default)]
    pub imdb_rating: Option<f64>,
    #[serde(default)]
    pub wikipedia_url: Option<String>,
    #[serde(default)]
    pub wikipedia_summary: Option<String>,
    #[serde(default)]
    pub tmdb_reviews: Vec<TmdbUserReview>,
    #[serde(default)]
    pub fetched_at: Option<String>,
}

impl CinemaCriticReviews {
    #[must_use]
    pub fn has_any_content(&self) -> bool {
        self.rotten_tomatoes_pct.is_some()
            || self.rotten_tomatoes_audience_pct.is_some()
            || self.metacritic_score.is_some()
            || self.imdb_rating.is_some()
            || self
                .wikipedia_summary
                .as_deref()
                .is_some_and(|s| !s.trim().is_empty())
            || !self.tmdb_reviews.is_empty()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AnimeFillerKind {
    #[default]
    Canon,
    Mixed,
    Filler,
    Recap,
}

impl AnimeFillerKind {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Canon => "canon",
            Self::Mixed => "mixed",
            Self::Filler => "filler",
            Self::Recap => "recap",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Canon => "Canon",
            Self::Mixed => "Mixed",
            Self::Filler => "Filler",
            Self::Recap => "Recap",
        }
    }

    #[must_use]
    pub const fn is_skippable(self) -> bool {
        matches!(self, Self::Filler | Self::Recap)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnimeEpisodeFillerEntry {
    pub episode_number: i32,
    #[serde(default)]
    pub season_number: Option<i32>,
    pub kind: AnimeFillerKind,
    #[serde(default)]
    pub title: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct CinemaAnimeFillerData {
    pub tmdb_id: i64,
    #[serde(default)]
    pub mal_ids: Vec<i64>,
    #[serde(default)]
    pub source: String,
    #[serde(default)]
    pub episodes: Vec<AnimeEpisodeFillerEntry>,
    #[serde(default)]
    pub canon_count: usize,
    #[serde(default)]
    pub filler_count: usize,
    #[serde(default)]
    pub mixed_count: usize,
    #[serde(default)]
    pub recap_count: usize,
    #[serde(default)]
    pub fetched_at: Option<String>,
}

impl CinemaAnimeFillerData {
    /// Looks up filler classification by exact `(season, ep)` first, then falls back
    /// to absolute episode numbering (for long-runners like Naruto/One Piece/Bleach).
    #[must_use]
    pub fn kind_for_episode(
        &self,
        season: i32,
        episode: i32,
        absolute_episode: Option<i32>,
    ) -> Option<AnimeFillerKind> {
        if let Some(hit) = self
            .episodes
            .iter()
            .find(|e| e.season_number == Some(season) && e.episode_number == episode)
        {
            return Some(hit.kind);
        }
        if let Some(abs_ep) = absolute_episode
            && let Some(hit) = self
                .episodes
                .iter()
                .find(|e| e.season_number.is_none() && e.episode_number == abs_ep)
        {
            return Some(hit.kind);
        }
        if season == 1
            && let Some(hit) = self
                .episodes
                .iter()
                .find(|e| e.season_number.is_none() && e.episode_number == episode)
        {
            return Some(hit.kind);
        }
        None
    }

    pub fn recompute_counts(&mut self) {
        self.canon_count = 0;
        self.filler_count = 0;
        self.mixed_count = 0;
        self.recap_count = 0;
        for ep in &self.episodes {
            match ep.kind {
                AnimeFillerKind::Canon => self.canon_count += 1,
                AnimeFillerKind::Mixed => self.mixed_count += 1,
                AnimeFillerKind::Filler => self.filler_count += 1,
                AnimeFillerKind::Recap => self.recap_count += 1,
            }
        }
    }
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
    #[serde(default)]
    pub anime_audio: Option<String>,
    pub provider_id: String,
    pub position_sec: f64,
    pub anchor_ms: f64,
    pub is_playing: bool,
    pub reaction_emoji: Option<String>,
    pub updated_by: String,
    pub sent_at_ms: f64,
    #[serde(default)]
    pub buffering: Option<bool>,
    #[serde(default)]
    pub buffered_ahead_sec: Option<f64>,
    #[serde(default)]
    pub playback_rate: Option<f64>,
    #[serde(default)]
    pub client_rtt_ms: Option<f64>,
}

/// Real-time partner presence on `cinema_watch_presence` (100% iOS backward-compatible).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CinemaWatchPresencePacket {
    pub profile: String,
    pub is_watching: bool,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub media_type: Option<String>,
    #[serde(default)]
    pub external_id: Option<String>,
    #[serde(default)]
    pub season: Option<i32>,
    #[serde(default)]
    pub episode: Option<i32>,
    #[serde(default)]
    pub session_id: Option<String>,
    #[serde(default)]
    pub position_sec: f64,
    #[serde(default)]
    pub is_playing: bool,
    #[serde(default)]
    pub is_buffering: bool,
    #[serde(default)]
    pub sent_at_ms: f64,
}

/// Row schema for `public.cinema_watch_sessions` (shared between Desktop & iOS).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaWatchSessionRow {
    pub id: String,
    pub host_profile: String,
    pub media_type: String,
    pub external_id: String,
    #[serde(default)]
    pub tmdb_id: Option<i64>,
    #[serde(default)]
    pub imdb_id: Option<String>,
    #[serde(default)]
    pub mal_id: Option<i64>,
    pub title: String,
    #[serde(default)]
    pub poster_path: Option<String>,
    #[serde(default = "default_one")]
    pub season: i32,
    #[serde(default = "default_one")]
    pub episode: i32,
    #[serde(default)]
    pub anime_audio: Option<String>,
    #[serde(default)]
    pub provider_id: String,
    #[serde(default)]
    pub position_sec: f64,
    #[serde(default)]
    pub is_playing: bool,
    #[serde(default)]
    pub status: String,
    #[serde(default)]
    pub started_from_call: bool,
    pub updated_by: String,
    #[serde(default)]
    pub created_at: Option<String>,
    #[serde(default)]
    pub updated_at: Option<String>,
}

/// Computes latency-compensated target playback position for Smart Couple Watch Party.
#[must_use]
pub fn compute_watch_party_target_sec(
    position_sec: f64,
    is_playing: bool,
    anchor_ms: f64,
    now_ms: f64,
    rtt_ms: Option<f64>,
) -> f64 {
    let base = position_sec.max(0.0);
    if !is_playing {
        return base;
    }
    let elapsed_sec = if anchor_ms > 0.0 && now_ms >= anchor_ms {
        ((now_ms - anchor_ms) / 1000.0).clamp(0.0, 6.0)
    } else if let Some(rtt) = rtt_ms {
        (rtt / 2000.0).clamp(0.0, 1.5)
    } else {
        0.12
    };
    base + elapsed_sec
}

/// Drift-tolerance guard: avoids unnecessary HLS re-buffering seeks for micro-drift.
#[must_use]
pub fn should_seek_watch_party_drift(local_sec: f64, target_sec: f64, threshold_sec: f64) -> bool {
    (local_sec - target_sec).abs() >= threshold_sec.clamp(0.5, 8.0)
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
        // Exact authentic Netflix Web Player + Indonesian Timed Text Style Guide default:
        // Netflix Sans / Helvetica Neue / Arial Bold, pure white (#FFFFFF), 0% transparent window,
        // soft ambient black Drop Shadow (NO cartoon outline stroke), 8.2% bottom safe zone,
        // 2.50cqw relative 16:9 sizing, max 42 chars/line balanced inverted-pyramid wrapping.
        Self {
            font_size_px: 26,
            bg_opacity_pct: 0,
            bottom_offset_px: 44,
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
                // Authentic Netflix Web Player soft ambient black drop shadow (zero cartoon stroke!)
                "0 0 7px rgba(0,0,0,0.92), 0 2px 4px rgba(0,0,0,0.95), 0 1px 2px rgba(0,0,0,0.98), 0 0 12px rgba(0,0,0,0.50)"
            }
        }
    }

    #[must_use]
    pub fn css_text_stroke(&self) -> &'static str {
        match self.edge_style.as_str() {
            "outline" | "uniform" => "0.055em rgba(0,0,0,0.96)",
            _ => "0px transparent",
        }
    }

    /// Relative font size proportional to the 16:9 video frame width (`cqw` on overlay, `vw` in iframe).
    /// Maps `font_size_px` (16..36, default 26) to exact Netflix Web 16:9 cinema scale (~2.50% width).
    #[must_use]
    pub fn css_responsive_size(&self, unit: &str) -> String {
        let clamped = f64::from(self.font_size_px.clamp(16, 36));
        let scale_pct = (clamped * 0.096).clamp(1.75, 3.45);
        let min_px = (clamped * 0.62).round().max(15.0) as u32;
        let max_px = (clamped * 1.78).round().max(32.0) as u32;
        format!("clamp({min_px}px, {scale_pct:.2}{unit}, {max_px}px)")
    }

    /// Ideal vertical anchor inside the Netflix 7%–9% / BBC 90% title-safe bottom zone.
    /// Default `bottom_offset_px = 44` -> `8.2%` of active 16:9 video frame height.
    #[must_use]
    pub fn css_bottom_pct(&self) -> f64 {
        (f64::from(self.bottom_offset_px.clamp(20, 80)) * 0.186).clamp(5.5, 14.0)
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
        let bottom_pct = self.css_bottom_pct();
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

    #[must_use]
    pub fn short_badge(&self) -> &'static str {
        match self.shift_code.as_str() {
            "pagi" => "Pagi",
            "siang" => "Siang",
            "malam" => "Malam",
            "lepas_jaga" => "Lepas Jaga",
            "libur" => "Libur",
            _ => "Lainnya",
        }
    }

    #[must_use]
    pub fn color_hex(&self) -> &'static str {
        shift_color_hex(&self.shift_code)
    }

    #[must_use]
    pub fn formatted_date_id(&self) -> String {
        format_ymd_short_id(&self.shift_date)
    }
}

/// Maps a shift code or descriptive detail line (e.g. `"Pagi 07:00-14:00"`, `"Lepas Jaga"`) to
/// the exact semantic shift color used across iOS `SemanticPalette.swift` & Web `SoffieShiftRosterCard.tsx`.
#[must_use]
pub fn shift_color_hex(detail_or_code: &str) -> &'static str {
    let lower = detail_or_code.trim().to_ascii_lowercase();
    if lower.contains("pagi") {
        "#38BDF8"
    } else if lower.contains("siang") {
        "#F59E0B"
    } else if lower.contains("malam") {
        "#818CF8"
    } else if lower.contains("lepas") {
        "#C084FC"
    } else if lower.contains("libur") || lower.contains("off") {
        "#34D399"
    } else {
        "#94A3B8"
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StreakRestoreRecord {
    pub missed_date: String,
    pub restored_by: String,
    #[serde(default)]
    pub restored_at: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StreakTierInfo {
    pub level: u8,
    pub min_days: usize,
    pub name: &'static str,
    pub outer_start: &'static str,
    pub outer_end: &'static str,
    pub inner_color: &'static str,
    pub text_color: &'static str,
    pub desc: &'static str,
}

pub const STREAK_TIERS: [StreakTierInfo; 6] = [
    StreakTierInfo {
        level: 1,
        min_days: 1,
        name: "Warm Spark",
        outer_start: "#FFCF40",
        outer_end: "#F59E0B",
        inner_color: "#FFF8CC",
        text_color: "#F59E0B",
        desc: "Percikan awal api cinta yang hangat. Rawat setiap hari agar api terus menyala.",
    },
    StreakTierInfo {
        level: 2,
        min_days: 3,
        name: "Blazing Orange",
        outer_start: "#FFAA1D",
        outer_end: "#F95700",
        inner_color: "#FFF099",
        text_color: "#FF7700",
        desc: "Kobaran oranye cerah menandai kebersamaan 3 hari berturut-turut.",
    },
    StreakTierInfo {
        level: 3,
        min_days: 10,
        name: "Fiery Red-Orange",
        outer_start: "#FF7B29",
        outer_end: "#EA2A15",
        inner_color: "#FFE082",
        text_color: "#FF4D29",
        desc: "Api merah membara 10 hari penuh komitmen dan perhatian setiap hari.",
    },
    StreakTierInfo {
        level: 4,
        min_days: 30,
        name: "Ruby Crimson",
        outer_start: "#FF5C77",
        outer_end: "#E11D48",
        inner_color: "#FFCCD5",
        text_color: "#F43F5E",
        desc: "Sebulan penuh cinta berturut-turut dengan bara delima ruby.",
    },
    StreakTierInfo {
        level: 5,
        min_days: 100,
        name: "Neon Magenta",
        outer_start: "#FF66CC",
        outer_end: "#DB2777",
        inner_color: "#FFD6F0",
        text_color: "#EC4899",
        desc: "100 hari luar biasa bersama dengan api neon magenta.",
    },
    StreakTierInfo {
        level: 6,
        min_days: 200,
        name: "Mythic Violet",
        outer_start: "#C084FC",
        outer_end: "#7E22CE",
        inner_color: "#F3E8FF",
        text_color: "#A855F7",
        desc: "Tingkat legendaris 200 hari berturut-turut tanpa putus.",
    },
];

#[must_use]
pub const fn streak_tier_for(days: usize) -> StreakTierInfo {
    if days >= 200 {
        STREAK_TIERS[5]
    } else if days >= 100 {
        STREAK_TIERS[4]
    } else if days >= 30 {
        STREAK_TIERS[3]
    } else if days >= 10 {
        STREAK_TIERS[2]
    } else if days >= 3 {
        STREAK_TIERS[1]
    } else {
        STREAK_TIERS[0]
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct CoupleStreakSummary {
    pub days: usize,
    pub is_dead: bool,
    pub is_today_qualified: bool,
    pub savero_checkin_today: bool,
    pub soffie_checkin_today: bool,
    pub savero_heart_today: f64,
    pub soffie_heart_today: f64,
    pub restore_available: bool,
    pub yesterday_ymd: String,
    pub tier: StreakTierInfo,
}

/// Converts a `YYYY-MM-DD` date into days since Unix epoch (Howard Hinnant algorithm).
#[must_use]
pub fn ymd_to_epoch_days(ymd: &str) -> Option<i64> {
    let s = ymd.trim().get(..10)?;
    let mut parts = s.split('-');
    let y: i64 = parts.next()?.parse().ok()?;
    let m: i64 = parts.next()?.parse().ok()?;
    let d: i64 = parts.next()?.parse().ok()?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    let y = y - i64::from(m <= 2);
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let mp = m + if m > 2 { -3 } else { 9 };
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    Some(era * 146_097 + doe - 719_468)
}

#[must_use]
pub fn epoch_days_to_ymd(z: i64) -> String {
    let z = z + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = mp + if mp < 10 { 3 } else { -9 };
    let y = y + i64::from(m <= 2);
    format!("{y:04}-{m:02}-{d:02}")
}

#[must_use]
pub fn offset_ymd(ymd: &str, delta_days: i64) -> Option<String> {
    Some(epoch_days_to_ymd(ymd_to_epoch_days(ymd)? + delta_days))
}

#[must_use]
pub fn format_ymd_short_id(ymd: &str) -> String {
    let Some(days) = ymd_to_epoch_days(ymd) else {
        return ymd.to_owned();
    };
    let s = ymd.trim();
    let month: usize = s.get(5..7).and_then(|v| v.parse().ok()).unwrap_or(1);
    let day: u32 = s.get(8..10).and_then(|v| v.parse().ok()).unwrap_or(1);
    const WEEKDAYS: [&str; 7] = ["Kam", "Jum", "Sab", "Min", "Sen", "Sel", "Rab"];
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des",
    ];
    let wd = WEEKDAYS[days.rem_euclid(7) as usize];
    let mo = MONTHS[month.saturating_sub(1).min(11)];
    format!("{wd}, {day} {mo}")
}

/// Computes the exact real couple streak matching iOS `CoupleHubStore.swift` & Web `coupleDaily.ts`:
/// A day qualifies when restored via `streak_restores` OR when BOTH Savero and Soffie have
/// checked in on `log_date` AND reached >= 100% heart progress on `progress_date` (Asia/Jakarta).
#[must_use]
pub fn compute_couple_streak(
    today_ymd: &str,
    checkins: &[DailyCheckin],
    heart_history: &[DailyHeartProgressRow],
    today_hearts: &[DailyHeartProgressRow],
    restores: &[StreakRestoreRecord],
) -> CoupleStreakSummary {
    use std::collections::HashSet;

    let mut savero_checkins: HashSet<&str> = HashSet::new();
    let mut soffie_checkins: HashSet<&str> = HashSet::new();
    for entry in checkins {
        let d = entry.log_date.trim();
        let d = d.get(..10).unwrap_or(d);
        match entry.profile {
            CoupleProfile::Savero => {
                savero_checkins.insert(d);
            }
            CoupleProfile::Soffie => {
                soffie_checkins.insert(d);
            }
        }
    }

    let mut savero_hearts: HashSet<&str> = HashSet::new();
    let mut soffie_hearts: HashSet<&str> = HashSet::new();
    let mut savero_heart_today = 0.0f64;
    let mut soffie_heart_today = 0.0f64;

    for row in heart_history.iter().chain(today_hearts.iter()) {
        let d = row.progress_date.trim();
        let d = d.get(..10).unwrap_or(d);
        if row.profile.eq_ignore_ascii_case("Savero") {
            if d == today_ymd {
                savero_heart_today = savero_heart_today.max(row.percentage);
            }
            if row.percentage >= 100.0 {
                savero_hearts.insert(d);
            }
        } else if row.profile.eq_ignore_ascii_case("Soffie") {
            if d == today_ymd {
                soffie_heart_today = soffie_heart_today.max(row.percentage);
            }
            if row.percentage >= 100.0 {
                soffie_hearts.insert(d);
            }
        }
    }

    let restore_set: HashSet<&str> = restores
        .iter()
        .map(|r| {
            let d = r.missed_date.trim();
            d.get(..10).unwrap_or(d)
        })
        .collect();

    let is_qualified = |ymd: &str| -> bool {
        if restore_set.contains(ymd) {
            return true;
        }
        savero_checkins.contains(ymd)
            && savero_hearts.contains(ymd)
            && soffie_checkins.contains(ymd)
            && soffie_hearts.contains(ymd)
    };

    let today_qualified = is_qualified(today_ymd);
    let yesterday_ymd = offset_ymd(today_ymd, -1).unwrap_or_else(|| today_ymd.to_owned());
    let two_days_ago_ymd = offset_ymd(today_ymd, -2).unwrap_or_else(|| today_ymd.to_owned());

    let mut count = 0usize;
    let mut cursor = if today_qualified {
        today_ymd.to_owned()
    } else {
        yesterday_ymd.clone()
    };

    for _ in 0..400 {
        if is_qualified(&cursor) {
            count += 1;
            let Some(prev) = offset_ymd(&cursor, -1) else {
                break;
            };
            cursor = prev;
        } else {
            break;
        }
    }

    let recent_restore_blocks = restores
        .iter()
        .filter_map(|r| ymd_to_epoch_days(&r.missed_date))
        .max()
        .and_then(|latest| ymd_to_epoch_days(today_ymd).map(|today_d| (today_d - latest) < 7))
        .unwrap_or(false);

    let restore_available = !restore_set.contains(yesterday_ymd.as_str())
        && !is_qualified(&yesterday_ymd)
        && is_qualified(&two_days_ago_ymd)
        && !recent_restore_blocks;

    CoupleStreakSummary {
        days: count,
        is_dead: count == 0,
        is_today_qualified: today_qualified,
        savero_checkin_today: savero_checkins.contains(today_ymd),
        soffie_checkin_today: soffie_checkins.contains(today_ymd),
        savero_heart_today,
        soffie_heart_today,
        restore_available,
        yesterday_ymd,
        tier: streak_tier_for(count.max(1)),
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

#[cfg(test)]
mod tests {
    use super::{
        AnimeEpisodeFillerEntry, AnimeFillerKind, CinemaAnimeFillerData,
        CinemaEpisodeGroupSummary, CinemaEpisodeItem, PlayerPictureAudioConfig, SoundPreset,
        compute_watch_party_target_sec, format_remaining_and_finish_clock,
        is_paired_double_segment_stream, pair_episodes_two_in_one,
        select_preferred_streaming_episode_group, should_seek_watch_party_drift,
    };

    fn ep_with_date(air_date: Option<&str>) -> CinemaEpisodeItem {
        CinemaEpisodeItem {
            id: 1,
            season_number: 1,
            episode_number: 3,
            name: "Episode 3".to_owned(),
            overview: String::new(),
            still_url: None,
            runtime: None,
            air_date: air_date.map(str::to_owned),
            tmdb_episode_number: None,
            paired_second_title: None,
            paired_second_overview: None,
            paired_second_still_url: None,
            paired_second_tmdb_ep: None,
            paired_split_ratio: None,
        }
    }

    fn seg_ep(order_ep: i32, tmdb_ep: i32, name: &str, rt: i32) -> CinemaEpisodeItem {
        CinemaEpisodeItem {
            id: i64::from(tmdb_ep),
            season_number: 1,
            episode_number: order_ep,
            name: name.to_owned(),
            overview: format!("Plot of {name}"),
            still_url: Some(format!("https://img/{tmdb_ep}.jpg")),
            runtime: Some(rt),
            air_date: Some("2011-05-09".to_owned()),
            tmdb_episode_number: Some(tmdb_ep),
            paired_second_title: None,
            paired_second_overview: None,
            paired_second_still_url: None,
            paired_second_tmdb_ep: None,
            paired_split_ratio: None,
        }
    }

    #[test]
    fn episode_air_date_detects_future_releases_and_formats_id() {
        let future = ep_with_date(Some("2027-01-01"));
        assert!(future.is_unreleased_on("2026-12-29"));
        assert_eq!(
            future.formatted_air_date_id().as_deref(),
            Some("1 Jan 2027")
        );

        let aired = ep_with_date(Some("2026-12-25"));
        assert!(!aired.is_unreleased_on("2026-12-29"));
        assert_eq!(
            aired.formatted_air_date_id().as_deref(),
            Some("25 Des 2026")
        );

        let unknown = ep_with_date(None);
        assert!(!unknown.is_unreleased_on("2026-12-29"));
        assert_eq!(unknown.formatted_air_date_id(), None);
    }

    #[test]
    fn detects_and_pairs_gumball_two_in_one_segments_preserving_tmdb_ids() {
        let max_eps = vec![
            seg_ep(1, 2, "The Responsible", 12),
            seg_ep(2, 1, "The DVD", 12),
            seg_ep(3, 3, "The Third", 12),
            seg_ep(4, 4, "The Debt", 12),
        ];
        assert!(is_paired_double_segment_stream(1407.0, &max_eps));
        assert!(!is_paired_double_segment_stream(710.0, &max_eps));

        let paired = pair_episodes_two_in_one(&max_eps);
        assert_eq!(paired.len(), 2);
        assert_eq!(paired[0].episode_number, 1);
        assert_eq!(paired[0].name, "The Responsible / The DVD");
        assert_eq!(paired[0].canonical_first_tmdb_ep(), 2);
        assert_eq!(paired[0].paired_second_tmdb_ep, Some(1));
        assert_eq!(paired[0].runtime, Some(24));

        assert_eq!(paired[1].episode_number, 2);
        assert_eq!(paired[1].name, "The Third / The Debt");
        assert_eq!(paired[1].canonical_first_tmdb_ep(), 3);
        assert_eq!(paired[1].paired_second_tmdb_ep, Some(4));

        let groups = vec![
            CinemaEpisodeGroupSummary {
                id: "dvd".into(),
                name: "DVD Order (PAL)".into(),
                group_type: 3,
                group_count: 6,
                episode_count: 240,
            },
            CinemaEpisodeGroupSummary {
                id: "max".into(),
                name: "Max (US)".into(),
                group_type: 4,
                group_count: 6,
                episode_count: 240,
            },
        ];
        assert_eq!(
            select_preferred_streaming_episode_group(&groups).map(|g| g.id.as_str()),
            Some("max")
        );
    }

    #[test]
    fn computes_real_couple_streak_matching_ios_rules_and_restores() {
        use super::{
            ChatRichCard, CoupleProfile, DailyCheckin, DailyHeartProgressRow, StreakRestoreRecord,
            compute_couple_streak,
        };
        let mk_ci = |p: CoupleProfile, d: &str| DailyCheckin {
            id: format!("{}-{d}", p.as_str()),
            user_id: "u".into(),
            profile: p,
            log_date: d.into(),
            expression: "bahagia".into(),
            rating: 5,
            diary_text: None,
            ai_story: None,
            photo_path: None,
            thumb_path: None,
            expires_at: String::new(),
            created_at: String::new(),
            signed_photo_url: None,
        };
        let mk_hp = |p: &str, d: &str, pct: f64| DailyHeartProgressRow {
            profile: p.into(),
            progress_date: d.into(),
            percentage: pct,
        };

        // 3 consecutive days (Dec 27, Dec 28 restored, Dec 29 today) -> streak = 3!
        let checkins = vec![
            mk_ci(CoupleProfile::Savero, "2026-12-27"),
            mk_ci(CoupleProfile::Soffie, "2026-12-27"),
            mk_ci(CoupleProfile::Savero, "2026-12-29"),
            mk_ci(CoupleProfile::Soffie, "2026-12-29"),
        ];
        let hearts = vec![
            mk_hp("Savero", "2026-12-27", 100.0),
            mk_hp("Soffie", "2026-12-27", 100.0),
            mk_hp("Savero", "2026-12-29", 100.0),
            mk_hp("Soffie", "2026-12-29", 100.0),
        ];
        let restores = vec![StreakRestoreRecord {
            missed_date: "2026-12-28".into(),
            restored_by: "Savero".into(),
            restored_at: "2026-12-29T01:00:00Z".into(),
        }];

        let summary = compute_couple_streak("2026-12-29", &checkins, &hearts, &[], &restores);
        assert_eq!(summary.days, 3);
        assert!(!summary.is_dead);
        assert!(summary.is_today_qualified);
        assert_eq!(summary.tier.level, 2);

        // Without restore on Dec 28 and without Dec 29 today -> broken streak (0) with restore available!
        let broken = compute_couple_streak("2026-12-29", &checkins[0..2], &hearts[0..2], &[], &[]);
        assert_eq!(broken.days, 0);
        assert!(broken.is_dead);
        assert!(broken.restore_available);

        // Webpage URLs must NEVER be treated as image URLs (prevents broken <img> on Bioskop cards!)
        assert!(!ChatRichCard::is_image_url(
            "https://www.tix.id/now-playing/?city=semarang"
        ));
        assert!(!ChatRichCard::is_image_url(
            "https://maps.google.com/?q=-7,110"
        ));
        assert!(ChatRichCard::is_image_url(
            "https://image.tmdb.org/t/p/w780/abc.jpg"
        ));
    }

    #[test]
    fn live_chat_filters_replay_history_mine_partner_and_session_accurately() {
        use super::{
            CinemaCommentRow, CinemaDanmakuRow, CoupleProfile, LiveChatAuthorFilter,
            LiveChatDisplayMode, LiveChatHistoryScope, filter_live_chat_rows,
        };

        let mk = |id: &str, prof: &str, sec: f64, ts: &str| CinemaDanmakuRow {
            id: id.into(),
            profile: prof.into(),
            media_type: "tv".into(),
            external_id: "tmdb:100088".into(),
            season: 1,
            episode: 4,
            video_time_sec: sec,
            canonical_time_sec: None,
            reply_to_id: None,
            reply_to_profile: None,
            reply_preview: None,
            is_pinned: false,
            body: format!("msg {id}"),
            mood: "bahagia".into(),
            created_at: ts.into(),
        };
        let rows = vec![
            mk("1", "Savero", 10.0, "2026-12-29T10:00:00Z"),
            mk("2", "Soffie", 45.0, "2026-12-29T10:05:00Z"),
            mk("3", "Savero", 95.0, "2026-12-30T05:10:00Z"),
            mk("4", "Soffie", 320.0, "2026-12-30T05:12:00Z"),
        ];

        // 1. Replay synced at t=50s -> only <= 50.65s (rows 1 & 2)
        let replay = filter_live_chat_rows(
            &rows,
            50.0,
            LiveChatHistoryScope::ReplaySynced,
            LiveChatAuthorFilter::All,
            CoupleProfile::Savero,
            "2026-12-30T05:00:00Z",
        );
        assert_eq!(
            replay.iter().map(|r| r.id.as_str()).collect::<Vec<_>>(),
            vec!["1", "2"]
        );

        // 2. AllHistory -> all 4 regardless of current playback second
        let all = filter_live_chat_rows(
            &rows,
            50.0,
            LiveChatHistoryScope::AllHistory,
            LiveChatAuthorFilter::All,
            CoupleProfile::Savero,
            "2026-12-30T05:00:00Z",
        );
        assert_eq!(all.len(), 4);

        // 3. MineOnly -> only Savero's entries (1 & 3), even future ones so user can review/delete own chat!
        let mine = filter_live_chat_rows(
            &rows,
            50.0,
            LiveChatHistoryScope::MineOnly,
            LiveChatAuthorFilter::All,
            CoupleProfile::Savero,
            "2026-12-30T05:00:00Z",
        );
        assert_eq!(
            mine.iter().map(|r| r.id.as_str()).collect::<Vec<_>>(),
            vec!["1", "3"]
        );

        // 4. Partner filter in AllHistory -> only Soffie's entries (2 & 4)
        let partner = filter_live_chat_rows(
            &rows,
            50.0,
            LiveChatHistoryScope::AllHistory,
            LiveChatAuthorFilter::Partner,
            CoupleProfile::Savero,
            "2026-12-30T05:00:00Z",
        );
        assert_eq!(
            partner.iter().map(|r| r.id.as_str()).collect::<Vec<_>>(),
            vec!["2", "4"]
        );

        // 5. SessionOnly -> only messages created at/after session start (3 & 4)
        let session = filter_live_chat_rows(
            &rows,
            400.0,
            LiveChatHistoryScope::AllHistory,
            LiveChatAuthorFilter::SessionOnly,
            CoupleProfile::Savero,
            "2026-12-30T05:00:00Z",
        );
        assert_eq!(
            session.iter().map(|r| r.id.as_str()).collect::<Vec<_>>(),
            vec!["3", "4"]
        );

        // 6. Display modes & comment timestamp indicator formatting
        assert!(
            LiveChatDisplayMode::Both.shows_floating()
                && LiveChatDisplayMode::Both.shows_side_panel()
        );
        assert!(
            !LiveChatDisplayMode::SidePanel.shows_floating()
                && LiveChatDisplayMode::SidePanel.shows_side_panel()
        );
        assert!(
            LiveChatDisplayMode::Floating.shows_floating()
                && !LiveChatDisplayMode::Floating.shows_side_panel()
        );
        assert!(
            !LiveChatDisplayMode::Off.shows_floating()
                && !LiveChatDisplayMode::Off.shows_side_panel()
        );

        let cm = CinemaCommentRow {
            id: "c1".into(),
            profile: "Savero".into(),
            media_type: "movie".into(),
            external_id: "tmdb:1".into(),
            tmdb_id: Some(1),
            mal_id: None,
            title: "Test".into(),
            poster_path: None,
            backdrop_path: None,
            season: None,
            episode: None,
            video_time_sec: Some(863.0),
            canonical_time_sec: None,
            body: "Keren!".into(),
            created_at: String::new(),
        };
        assert_eq!(cm.formatted_video_time().as_deref(), Some("14:23"));
    }

    #[test]
    fn canonical_subtitle_projection_and_kinematic_danmaku_scheduler_work_cleanly() {
        use super::{
            CinemaDanmakuRow, LiveChatAnchor, canonical_to_video_sec, pastel_oklch_for_profile,
            schedule_danmaku_tracks, snap_drag_point_to_anchor, video_to_canonical_sec,
        };

        // 1. Canonical Subtitle Timeline: Provider A has +4.5s intro (sub_offset = -4.5s),
        //    Provider B has 0s intro (sub_offset = 0.0s). Message sent at 100.0s on A -> 95.5s on B!
        let canon = video_to_canonical_sec(100.0, -4.5, 1.0);
        assert!((canon - 95.5).abs() < 0.001);
        let on_b = canonical_to_video_sec(canon, 0.0, 1.0);
        assert!((on_b - 95.5).abs() < 0.001);
        // Provider C has 25fps PAL drift (scale = 1.0427, offset = +2.0s)
        let on_c = canonical_to_video_sec(canon, 2.0, 1.0427);
        assert!((on_c * 1.0427 + 2.0 - canon).abs() < 0.01);

        // 2. Bilibili Kinematic Anti-Overlap Track Scheduler: 3 chats at the exact same millisecond
        //    MUST land on 3 distinct non-overlapping top safe-band lanes (0, 1, 2)!
        let mk_dm = |id: &str, prof: &str, sec: f64, body: &str| CinemaDanmakuRow {
            id: id.into(),
            profile: prof.into(),
            media_type: "tv".into(),
            external_id: "tmdb:100088".into(),
            season: 1,
            episode: 4,
            video_time_sec: sec,
            canonical_time_sec: Some(sec),
            reply_to_id: None,
            reply_to_profile: None,
            reply_preview: None,
            is_pinned: false,
            body: body.into(),
            mood: "bahagia".into(),
            created_at: "2026-12-30T06:00:00Z".into(),
        };
        let rows = vec![
            mk_dm("a", "Savero", 50.0, "Pesan pendek banget"),
            mk_dm(
                "b",
                "Soffie",
                50.0,
                "Pesan jauh lebih panjang banget biar velocity-nya beda nih!",
            ),
            mk_dm("c", "Savero", 50.1, "Pesan ketiga hampir bersamaan!"),
        ];
        let sched = schedule_danmaku_tracks(&rows, 51.0, 0.0, 1.0, 9.0, 1000.0, 4);
        assert_eq!(sched.len(), 3);
        let lanes: Vec<usize> = sched.iter().map(|s| s.lane).collect();
        assert_eq!(lanes, vec![0, 1, 2]);
        assert!(sched.iter().all(|s| s.top_pct >= 5.0 && s.top_pct <= 28.0));

        // 3. Magnetic Anchor Snap: Bottom-Center (0.5, 0.85) MUST be None (subtitle safe zone!),
        //    Top (0.5, 0.12) MUST auto-switch to Floating Top!
        assert_eq!(snap_drag_point_to_anchor(0.50, 0.85), None);
        assert_eq!(
            snap_drag_point_to_anchor(0.50, 0.12),
            Some(LiveChatAnchor::Top)
        );
        assert_eq!(
            snap_drag_point_to_anchor(0.15, 0.82),
            Some(LiveChatAnchor::BottomLeft)
        );
        assert_eq!(
            snap_drag_point_to_anchor(0.85, 0.82),
            Some(LiveChatAnchor::BottomRight)
        );
        assert_eq!(
            snap_drag_point_to_anchor(0.15, 0.45),
            Some(LiveChatAnchor::Left)
        );
        assert_eq!(
            snap_drag_point_to_anchor(0.85, 0.45),
            Some(LiveChatAnchor::Right)
        );

        // 4. Random Per-Session OKLCH Pastel Colors: Savero != Soffie, and changes across episodes!
        let s1 = pastel_oklch_for_profile("Savero", 42);
        let f1 = pastel_oklch_for_profile("Soffie", 42);
        let s2 = pastel_oklch_for_profile("Savero", 199);
        assert_ne!(s1, f1);
        assert_ne!(s1, s2);
        assert!(s1.starts_with("oklch(0.83 0.115 "));
    }

    #[test]
    fn fase2_and_fase3_core_models_invariants() {
        // 1. Finish clock + remaining time accounts for playback rate
        let (rem, fin) = format_remaining_and_finish_clock(600.0, 4200.0, 1.0, (21, 15));
        assert_eq!(rem, "-1:00:00");
        assert_eq!(fin, "Selesai 22:15");
        let (rem2, fin2) = format_remaining_and_finish_clock(0.0, 3600.0, 2.0, (23, 45));
        assert_eq!(rem2, "-1:00:00");
        assert_eq!(fin2, "Selesai 00:15");

        // 2. PictureAudio neutral filter MUST be strictly "none" for Hardware MPO!
        let mut pa = PlayerPictureAudioConfig::default();
        assert!(pa.is_filter_neutral());
        assert!(!pa.is_audio_dsp_needed());
        assert_eq!(pa.css_filter_value(), "none");
        pa.brightness_pct = 115;
        assert!(!pa.is_filter_neutral());
        assert!(pa.css_filter_value().contains("brightness(1.15)"));
        pa.sound_preset = SoundPreset::DialogueBoost;
        assert!(pa.is_audio_dsp_needed());

        // 3. Watch Party latency compensation & drift tolerance
        let target = compute_watch_party_target_sec(120.0, true, 1000.0, 1500.0, Some(100.0));
        assert!((target - 120.5).abs() < 0.01);
        assert!(!should_seek_watch_party_drift(119.5, 120.5, 1.8));
        assert!(should_seek_watch_party_drift(118.0, 120.5, 1.8));

        // 4. Anime filler lookup handles seasonal + absolute fallback
        let mut filler = CinemaAnimeFillerData {
            tmdb_id: 37854,
            mal_ids: vec![21],
            source: "jikan".to_owned(),
            episodes: vec![
                AnimeEpisodeFillerEntry {
                    episode_number: 1,
                    season_number: None,
                    kind: AnimeFillerKind::Canon,
                    title: None,
                },
                AnimeEpisodeFillerEntry {
                    episode_number: 54,
                    season_number: None,
                    kind: AnimeFillerKind::Filler,
                    title: None,
                },
                AnimeEpisodeFillerEntry {
                    episode_number: 3,
                    season_number: Some(2),
                    kind: AnimeFillerKind::Recap,
                    title: None,
                },
            ],
            ..Default::default()
        };
        filler.recompute_counts();
        assert_eq!(filler.canon_count, 1);
        assert_eq!(filler.filler_count, 1);
        assert_eq!(filler.recap_count, 1);
        assert_eq!(
            filler.kind_for_episode(1, 54, Some(54)),
            Some(AnimeFillerKind::Filler)
        );
        assert_eq!(
            filler.kind_for_episode(2, 3, None),
            Some(AnimeFillerKind::Recap)
        );
    }
}
