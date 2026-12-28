//! Centralized reactive Dioxus Signals application state & cloud sync helpers.
//! Entertainment-first Apple TV macOS shell with Companion Chat Drawer,
//! TMDB Titled Backdrop / PNG Logo cache, Provider Latency Prober,
//! Netflix Subtitle Sync Engine, and Cross-Platform Timestamped Chibi Danmaku.

use dioxus::prelude::*;
use savero_backend::auth::AuthClient;
use savero_backend::hls_sync::HlsSyncSource;
use savero_backend::realtime::{RealtimeEvent, RealtimeHandle, spawn_realtime};
use savero_backend::storage::{self, DesktopPreferences};
use savero_backend::supabase::{MorningBriefingResponse, SupabaseClient};
use savero_backend::tmdb_cinema::TmdbCinemaClient;
use savero_backend::updater::{self, UpdateCheckOutcome};
use savero_backend::youtube_music::YouTubeMusicClient;
use savero_core::config::AppConfig;
use savero_core::hls_audio::HlsMediaPlaylist;
use savero_core::media_segments::MediaSkipSegments;
use savero_core::models::{
    AuthSession, CINEMA_PLATFORMS, CallSessionRecord, ChatMessageRecord, ChatThreadKind,
    CinemaCardArtwork, CinemaCatalogItem, CinemaCommentRow, CinemaDanmakuRow, CinemaEpisodeItem,
    CinemaMediaType, CinemaPlaybackItem, CinemaTitleDetail, CinemaWatchProgressRow,
    CoupleMusicTrackRow, CoupleProfile, CoupleReminderItem, CycleRecord, DailyCheckin,
    DailyHeartProgressRow, DesktopTab, EmbedProviderId, GalleryMemoryItem, ListenTogetherPacket,
    MusicListeningStateRow, MusicPlayHistoryRow, MusicPlayerSkin, MusicPlaylistRow, MusicTrack,
    ProviderHealth, SyncedLyricsResult, UpdateManifest, WatchTogetherPacket, WishlistPlace,
    WorkShiftRecord,
};
use savero_core::recommendation::CinemaMoodPreset;
use savero_core::seasonal::{SeasonalThemeKind, detect_active_season};
use savero_core::subtitles::{CinemaExternalSubtitleTrack, CinemaSubtitleCue};
use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CinemaPortalMode {
    HoverStep1,
    HoverStep2,
    PreviewModal,
}

#[derive(Clone, Debug, PartialEq)]
pub struct CinemaPortalState {
    pub item: CinemaCatalogItem,
    pub mode: CinemaPortalMode,
    pub card_left: f64,
    pub card_top: f64,
    pub card_width: f64,
    pub card_height: f64,
    pub viewport_w: f64,
    pub viewport_h: f64,
    pub trailer_muted: bool,
    pub hover_generation: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CinemaEntityRoute {
    Person {
        id: i64,
        name: String,
        prefer_directing: bool,
    },
    Studio {
        id: i64,
        name: String,
    },
    Network {
        id: i64,
        name: String,
    },
}

/// Unified browser-grade navigation history entry (drives real Back `<` & Forward `>` arrows
/// right beside `Savero & Soffie` in the app titlebar across Tabs, Search, Player, and Entity Pages!).
#[derive(Clone, Debug, PartialEq)]
pub enum AppNavEntry {
    Tab(DesktopTab),
    CinemaSearch { query: String },
    CinemaWatch(CinemaPlaybackItem),
    CinemaEntity(CinemaEntityRoute),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NativeSubtitleTrack {
    pub index: i32,
    pub label: String,
    pub lang: String,
    pub showing: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NativeAudioTrack {
    pub id: String,
    pub label: String,
    pub lang: String,
    pub active: bool,
    pub kind: String, // "source" | "server" | "audio"
}

#[derive(Clone, Copy)]
pub struct AppState {
    pub config: Signal<AppConfig>,
    pub local_port: Signal<u16>,
    pub prefs: Signal<DesktopPreferences>,
    pub theme_cloud_synced: Signal<bool>,

    // Auth & Navigation (Entertainment-first: Cinema default + Companion Chat Drawer + Settings Sheet)
    pub bootstrapping: Signal<bool>,
    pub session: Signal<Option<AuthSession>>,
    pub profile: Signal<Option<CoupleProfile>>,
    pub needs_profile_claim: Signal<bool>,
    pub active_tab: Signal<DesktopTab>,
    pub chat_drawer_open: Signal<bool>,
    pub chat_drawer_expanded: Signal<bool>,
    pub settings_open: Signal<bool>,
    pub cinema_search_open: Signal<bool>,
    pub cinema_search_query: Signal<String>,
    pub cinema_recent_searches: Signal<Vec<String>>,
    pub nav_history: Signal<Vec<AppNavEntry>>,
    pub nav_index: Signal<usize>,
    pub realtime_connected: Signal<bool>,
    pub realtime_handle: Signal<Option<RealtimeHandle>>,
    pub supabase: Signal<Option<SupabaseClient>>,
    pub ytm: Signal<YouTubeMusicClient>,
    pub tmdb: Signal<TmdbCinemaClient>,

    // Chat & Call (Companion Drawer + Focus Mode)
    pub active_thread: Signal<ChatThreadKind>,
    pub partner_messages: Signal<Vec<ChatMessageRecord>>,
    pub mimo_messages: Signal<Vec<ChatMessageRecord>>,
    pub reply_target: Signal<Option<ChatMessageRecord>>,
    pub mimo_busy: Signal<bool>,
    pub active_call: Signal<Option<CallSessionRecord>>,
    pub call_overlay_open: Signal<bool>,
    pub livekit_url: Signal<Option<String>>,
    pub livekit_token: Signal<Option<String>>,

    // Music (Apple Music x Spotify Hybrid)
    pub couple_tracks: Signal<Vec<CoupleMusicTrackRow>>,
    pub playlists: Signal<Vec<MusicPlaylistRow>>,
    pub play_history: Signal<Vec<MusicPlayHistoryRow>>,
    pub partner_listening: Signal<Option<MusicListeningStateRow>>,
    pub current_track: Signal<Option<MusicTrack>>,
    pub queue: Signal<Vec<MusicTrack>>,
    pub queue_index: Signal<usize>,
    pub is_playing: Signal<bool>,
    pub music_time: Signal<f64>,
    pub music_duration: Signal<f64>,
    pub volume: Signal<f64>,
    pub music_muted: Signal<bool>,
    pub music_shuffle: Signal<bool>,
    pub music_repeat: Signal<bool>,
    pub player_skin: Signal<MusicPlayerSkin>,
    pub lyrics: Signal<Option<SyncedLyricsResult>>,
    pub mv_video_id: Signal<Option<String>>,
    pub is_jam_active: Signal<bool>,
    pub jam_session_id: Signal<Option<String>>,
    pub music_right_open: Signal<bool>,
    pub music_bar_dismissed: Signal<bool>,

    // Cinema (7Movies x GogoFlix + Full-Canvas Detail + Netflix Pause + Chibi Danmaku + Smart Subtitles)
    pub trending_movies: Signal<Vec<CinemaCatalogItem>>,
    pub trending_tv: Signal<Vec<CinemaCatalogItem>>,
    pub popular_anime: Signal<Vec<CinemaCatalogItem>>,
    pub continue_watching: Signal<Vec<CinemaWatchProgressRow>>,
    pub my_list: Signal<Vec<CinemaCatalogItem>>,
    pub latest_comments: Signal<Vec<CinemaCommentRow>>,
    pub selected_platform_id: Signal<Option<String>>,
    pub platform_items: Signal<Vec<CinemaCatalogItem>>,
    pub platform_catalog_cache: Signal<HashMap<String, Vec<CinemaCatalogItem>>>,
    pub platform_loading: Signal<bool>,
    pub cinema_selected_mood: Signal<Option<CinemaMoodPreset>>,
    pub cinema_mood_items: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_mood_loading: Signal<bool>,
    pub cinema_because_title: Signal<Option<String>>,
    pub cinema_because_items: Signal<Vec<CinemaCatalogItem>>,
    pub card_artworks: Signal<HashMap<(CinemaMediaType, i64), CinemaCardArtwork>>,
    pub provider_health: Signal<Vec<ProviderHealth>>,
    pub active_season: Signal<SeasonalThemeKind>,
    pub seasonal_items: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_portal: Signal<Option<CinemaPortalState>>,
    pub cinema_portal_gen: Signal<u64>,
    pub cinema_portal_closing: Signal<bool>,
    pub cinema_entity_stack: Signal<Vec<CinemaEntityRoute>>,

    // Full-Canvas / Continuous Floating Preview Modal Detail Data
    pub detail_modal: Signal<Option<CinemaTitleDetail>>,
    pub detail_related: Signal<Vec<CinemaCatalogItem>>,
    pub detail_comments: Signal<Vec<CinemaCommentRow>>,

    // Laman Player, Theater Mode (`t`) & True Fullscreen (`f`)
    pub active_playback: Signal<Option<CinemaPlaybackItem>>,
    pub cinema_playback_gen: Signal<u64>,
    pub active_provider: Signal<EmbedProviderId>,
    pub cinema_pip_mode: Signal<bool>,
    pub cinema_theater_mode: Signal<bool>,
    pub cinema_theater_anim_tok: Signal<u64>,
    pub cinema_fullscreen: Signal<bool>,
    pub cinema_is_paused: Signal<bool>,
    pub cinema_buffering: Signal<bool>,
    pub cinema_watch_detail: Signal<Option<CinemaTitleDetail>>,
    pub cinema_watch_collection: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_watch_episodes: Signal<Vec<CinemaEpisodeItem>>,
    pub cinema_watch_episodes_loading: Signal<bool>,
    pub cinema_watch_season: Signal<i32>,
    pub cinema_watch_related: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_watch_comments: Signal<Vec<CinemaCommentRow>>,
    pub cinema_floating_reactions: Signal<Vec<(u64, String)>>,
    pub cinema_danmaku_rows: Signal<Vec<CinemaDanmakuRow>>,
    pub cinema_danmaku_enabled: Signal<bool>,
    pub cinema_current_sec: Signal<f64>,
    pub cinema_duration_sec: Signal<f64>,
    pub cinema_buffered_sec: Signal<f64>,
    pub cinema_bridge_ready: Signal<bool>,
    pub cinema_frame_ready: Signal<bool>,
    pub cinema_needs_user_play: Signal<bool>,
    pub cinema_provider_blocked: Signal<bool>,
    pub cinema_prev_pos_before_switch: Signal<Option<f64>>,
    pub cinema_skip_segments: Signal<MediaSkipSegments>,
    pub cinema_consecutive_binge_eps: Signal<u8>,
    pub cinema_volume: Signal<f64>,
    pub cinema_muted: Signal<bool>,
    pub cinema_playback_rate: Signal<f64>,
    pub cinema_fit_cover: Signal<bool>,
    pub cinema_native_chrome: Signal<bool>,
    pub cinema_native_subs: Signal<Vec<NativeSubtitleTrack>>,
    pub cinema_audio_tracks: Signal<Vec<NativeAudioTrack>>,
    pub cinema_provider_has_sub: Signal<bool>,
    pub cinema_sub_offset_sec: Signal<f64>,
    pub cinema_sub_scale: Signal<f64>,
    pub cinema_auto_sync_locked: Signal<bool>,
    pub cinema_auto_sync_status: Signal<String>,
    pub cinema_ai_sync_busy: Signal<bool>,
    pub cinema_ai_sync_pct: Signal<u8>,
    pub cinema_ai_sync_mismatch: Signal<bool>,
    pub cinema_ai_sync_transcript: Signal<String>,
    pub cinema_sub_translating: Signal<bool>,
    pub cinema_ai_sync_seq: Signal<u32>,
    pub cinema_ai_sync_attempts: Signal<u8>,
    pub cinema_ai_sync_cooldown_until_ms: Signal<i64>,
    pub cinema_captured_vtt_cues: Signal<Vec<CinemaSubtitleCue>>,
    pub cinema_captured_vtt_url: Signal<Option<String>>,
    pub cinema_hls_source: Signal<Option<HlsSyncSource>>,
    pub cinema_hls_playlist_cache: Signal<Option<HlsMediaPlaylist>>,
    pub cinema_hls_failed: Signal<bool>,
    pub external_subs: Signal<Vec<CinemaExternalSubtitleTrack>>,
    pub active_sub_cues: Signal<Vec<CinemaSubtitleCue>>,
    pub selected_sub_id: Signal<Option<String>>,
    pub watch_together_session_id: Signal<Option<String>>,

    // Us & Agenda (Kita Hub Parity)
    pub anniversary_date: Signal<String>,
    pub my_mood: Signal<String>,
    pub daily_checkins: Signal<Vec<DailyCheckin>>,
    pub gallery_memories: Signal<Vec<GalleryMemoryItem>>,
    pub heart_progress: Signal<Vec<DailyHeartProgressRow>>,
    pub morning_briefing: Signal<Option<MorningBriefingResponse>>,
    pub briefing_dismissed: Signal<bool>,
    pub work_shifts: Signal<Vec<WorkShiftRecord>>,
    pub reminders: Signal<Vec<CoupleReminderItem>>,
    pub cycles: Signal<Vec<CycleRecord>>,
    pub wishlist: Signal<Vec<WishlistPlace>>,

    // Auto-Updater & Toast
    pub available_update: Signal<Option<UpdateManifest>>,
    pub update_progress: Signal<Option<u8>>,
    pub update_status: Signal<String>,
    pub toast: Signal<Option<String>>,
}

impl AppState {
    pub fn init(config: AppConfig, local_port: u16, ytm: YouTubeMusicClient) -> Self {
        let prefs = storage::load_preferences();
        let default_provider = prefs.preferred_provider;
        let danmaku_on = prefs.danmaku_enabled;
        let default_platform = if CINEMA_PLATFORMS
            .iter()
            .any(|p| p.id == prefs.preferred_platform_id)
        {
            prefs.preferred_platform_id.clone()
        } else {
            "netflix".to_owned()
        };
        let tmdb = TmdbCinemaClient::new(&config);
        let initial_anniv = "2026-08-26".to_owned();
        let initial_season = Self::compute_season(&prefs, &initial_anniv);

        Self {
            config: Signal::new(config),
            local_port: Signal::new(local_port),
            prefs: Signal::new(prefs),
            theme_cloud_synced: Signal::new(false),

            bootstrapping: Signal::new(true),
            session: Signal::new(None),
            profile: Signal::new(None),
            needs_profile_claim: Signal::new(false),
            active_tab: Signal::new(DesktopTab::Cinema),
            chat_drawer_open: Signal::new(false),
            chat_drawer_expanded: Signal::new(false),
            settings_open: Signal::new(false),
            cinema_search_open: Signal::new(false),
            cinema_search_query: Signal::new(String::new()),
            cinema_recent_searches: Signal::new(Vec::new()),
            nav_history: Signal::new(vec![AppNavEntry::Tab(DesktopTab::Cinema)]),
            nav_index: Signal::new(0),
            realtime_connected: Signal::new(false),
            realtime_handle: Signal::new(None),
            supabase: Signal::new(None),
            ytm: Signal::new(ytm),
            tmdb: Signal::new(tmdb),

            active_thread: Signal::new(ChatThreadKind::Partner),
            partner_messages: Signal::new(Vec::new()),
            mimo_messages: Signal::new(Vec::new()),
            reply_target: Signal::new(None),
            mimo_busy: Signal::new(false),
            active_call: Signal::new(None),
            call_overlay_open: Signal::new(false),
            livekit_url: Signal::new(None),
            livekit_token: Signal::new(None),

            couple_tracks: Signal::new(Vec::new()),
            playlists: Signal::new(Vec::new()),
            play_history: Signal::new(Vec::new()),
            partner_listening: Signal::new(None),
            current_track: Signal::new(None),
            queue: Signal::new(Vec::new()),
            queue_index: Signal::new(0),
            is_playing: Signal::new(false),
            music_time: Signal::new(0.0),
            music_duration: Signal::new(0.0),
            volume: Signal::new(0.85),
            music_muted: Signal::new(false),
            music_shuffle: Signal::new(false),
            music_repeat: Signal::new(false),
            player_skin: Signal::new(MusicPlayerSkin::Vinyl),
            lyrics: Signal::new(None),
            mv_video_id: Signal::new(None),
            is_jam_active: Signal::new(false),
            jam_session_id: Signal::new(None),
            music_right_open: Signal::new(true),
            music_bar_dismissed: Signal::new(false),

            trending_movies: Signal::new(Vec::new()),
            trending_tv: Signal::new(Vec::new()),
            popular_anime: Signal::new(Vec::new()),
            continue_watching: Signal::new(Vec::new()),
            my_list: Signal::new(Vec::new()),
            latest_comments: Signal::new(Vec::new()),
            selected_platform_id: Signal::new(Some(default_platform)),
            platform_items: Signal::new(Vec::new()),
            platform_catalog_cache: Signal::new(HashMap::new()),
            platform_loading: Signal::new(false),
            cinema_selected_mood: Signal::new(None),
            cinema_mood_items: Signal::new(Vec::new()),
            cinema_mood_loading: Signal::new(false),
            cinema_because_title: Signal::new(None),
            cinema_because_items: Signal::new(Vec::new()),
            card_artworks: Signal::new(HashMap::new()),
            provider_health: Signal::new(Vec::new()),
            active_season: Signal::new(initial_season),
            seasonal_items: Signal::new(Vec::new()),
            cinema_portal: Signal::new(None),
            cinema_portal_gen: Signal::new(0),
            cinema_portal_closing: Signal::new(false),
            cinema_entity_stack: Signal::new(Vec::new()),

            detail_modal: Signal::new(None),
            detail_related: Signal::new(Vec::new()),
            detail_comments: Signal::new(Vec::new()),

            active_playback: Signal::new(None),
            cinema_playback_gen: Signal::new(0),
            active_provider: Signal::new(default_provider),
            cinema_pip_mode: Signal::new(false),
            cinema_theater_mode: Signal::new(false),
            cinema_theater_anim_tok: Signal::new(0),
            cinema_fullscreen: Signal::new(false),
            cinema_is_paused: Signal::new(false),
            cinema_buffering: Signal::new(false),
            cinema_watch_detail: Signal::new(None),
            cinema_watch_collection: Signal::new(Vec::new()),
            cinema_watch_episodes: Signal::new(Vec::new()),
            cinema_watch_episodes_loading: Signal::new(false),
            cinema_watch_season: Signal::new(1),
            cinema_watch_related: Signal::new(Vec::new()),
            cinema_watch_comments: Signal::new(Vec::new()),
            cinema_floating_reactions: Signal::new(Vec::new()),
            cinema_danmaku_rows: Signal::new(Vec::new()),
            cinema_danmaku_enabled: Signal::new(danmaku_on),
            cinema_current_sec: Signal::new(0.0),
            cinema_duration_sec: Signal::new(0.0),
            cinema_buffered_sec: Signal::new(0.0),
            cinema_bridge_ready: Signal::new(false),
            cinema_frame_ready: Signal::new(false),
            cinema_needs_user_play: Signal::new(false),
            cinema_provider_blocked: Signal::new(false),
            cinema_prev_pos_before_switch: Signal::new(None),
            cinema_skip_segments: Signal::new(MediaSkipSegments::default()),
            cinema_consecutive_binge_eps: Signal::new(0),
            cinema_volume: Signal::new(1.0),
            cinema_muted: Signal::new(false),
            cinema_playback_rate: Signal::new(1.0),
            cinema_fit_cover: Signal::new(false),
            cinema_native_chrome: Signal::new(false),
            cinema_native_subs: Signal::new(Vec::new()),
            cinema_audio_tracks: Signal::new(Vec::new()),
            cinema_provider_has_sub: Signal::new(false),
            cinema_sub_offset_sec: Signal::new(0.0),
            cinema_sub_scale: Signal::new(1.0),
            cinema_auto_sync_locked: Signal::new(false),
            cinema_auto_sync_status: Signal::new(String::new()),
            cinema_ai_sync_busy: Signal::new(false),
            cinema_ai_sync_pct: Signal::new(0),
            cinema_ai_sync_mismatch: Signal::new(false),
            cinema_ai_sync_transcript: Signal::new(String::new()),
            cinema_sub_translating: Signal::new(false),
            cinema_ai_sync_seq: Signal::new(0),
            cinema_ai_sync_attempts: Signal::new(0),
            cinema_ai_sync_cooldown_until_ms: Signal::new(0),
            cinema_captured_vtt_cues: Signal::new(Vec::new()),
            cinema_captured_vtt_url: Signal::new(None),
            cinema_hls_source: Signal::new(None),
            cinema_hls_playlist_cache: Signal::new(None),
            cinema_hls_failed: Signal::new(false),
            external_subs: Signal::new(Vec::new()),
            active_sub_cues: Signal::new(Vec::new()),
            selected_sub_id: Signal::new(None),
            watch_together_session_id: Signal::new(None),

            anniversary_date: Signal::new(initial_anniv),
            my_mood: Signal::new("bahagia".to_owned()),
            daily_checkins: Signal::new(Vec::new()),
            gallery_memories: Signal::new(Vec::new()),
            heart_progress: Signal::new(Vec::new()),
            morning_briefing: Signal::new(None),
            briefing_dismissed: Signal::new(false),
            work_shifts: Signal::new(Vec::new()),
            reminders: Signal::new(Vec::new()),
            cycles: Signal::new(Vec::new()),
            wishlist: Signal::new(Vec::new()),

            available_update: Signal::new(None),
            update_progress: Signal::new(None),
            update_status: Signal::new("Versi terbaru".to_owned()),
            toast: Signal::new(None),
        }
    }

    pub fn asset_url(&self, rel: &str) -> String {
        let port = (self.local_port)();
        format!("http://127.0.0.1:{port}/asset/{rel}")
    }

    pub fn chibi_url(&self, prof: CoupleProfile, mood: &str) -> String {
        self.asset_url(&format!("chibis/{}", prof.chibi_head_file(mood)))
    }

    pub fn platform_logo_url(&self, file: &str) -> String {
        self.asset_url(&format!("platforms/{file}"))
    }

    pub fn audio_proxy_url(&self, video_id: &str) -> String {
        let port = (self.local_port)();
        format!("http://127.0.0.1:{port}/audio/{video_id}")
    }

    pub fn yt_trailer_url(&self, video_id: &str, muted: bool, start_sec: u64) -> String {
        let port = (self.local_port)();
        let m = if muted { 1 } else { 0 };
        format!("http://127.0.0.1:{port}/yt-trailer/{video_id}?mute={m}&start={start_sec}")
    }

    pub fn dismiss_music_bar(mut self) {
        self.is_playing.set(false);
        self.current_track.set(None);
        self.music_bar_dismissed.set(true);
        let _ = document::eval("window.__saveroSetAudio && window.__saveroSetAudio('', false, 0);");
    }

    pub fn show_toast(mut self, msg: impl Into<String>) {
        let text = msg.into();
        self.toast.set(Some(text.clone()));
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_secs(3)).await;
            if (self.toast)().as_deref() == Some(text.as_str()) {
                self.toast.set(None);
            }
        });
    }

    pub fn subtitle_offset_key(item: &CinemaPlaybackItem, provider: EmbedProviderId) -> String {
        format!(
            "{}:{}:s{}e{}:{}",
            item.media_type.as_str(),
            item.external_id(),
            item.season.max(1),
            item.episode.max(1),
            provider.as_str()
        )
    }

    pub fn set_cinema_sub_offset(mut self, offset_sec: f64) {
        let rounded = (offset_sec * 20.0).round() / 20.0;
        self.cinema_sub_offset_sec.set(rounded);
        if let Some(item) = (self.active_playback)() {
            let key = Self::subtitle_offset_key(&item, (self.active_provider)());
            let mut next = (self.prefs)();
            if rounded.abs() < 0.04 {
                next.subtitle_offsets.remove(&key);
            } else {
                next.subtitle_offsets.insert(key, rounded);
            }
            self.save_prefs(next);
        }
    }

    /// Persists an AI-verified subtitle offset (including exact `0.00s`) so replaying the same
    /// film/episode skips audio transcription and uses 0 API calls.
    pub fn save_verified_sub_offset(mut self, offset_sec: f64, scale: f64) {
        let rounded = (offset_sec * 20.0).round() / 20.0;
        let safe_scale = if scale.is_finite() && (0.9..=1.1).contains(&scale) {
            scale
        } else {
            1.0
        };
        self.cinema_sub_offset_sec.set(rounded);
        self.cinema_sub_scale.set(safe_scale);
        if let Some(item) = (self.active_playback)() {
            let key = Self::subtitle_offset_key(&item, (self.active_provider)());
            let mut next = (self.prefs)();
            next.subtitle_offsets.insert(key, rounded);
            self.save_prefs(next);
        }
    }

    pub fn cinema_request_audio_clip(mut self, duration_ms: u32) -> u32 {
        let next_seq = (self.cinema_ai_sync_seq)().wrapping_add(1).max(1);
        self.cinema_ai_sync_seq.set(next_seq);
        self.cinema_ai_sync_busy.set(true);
        let dur = duration_ms.clamp(6000, 14000);
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('captureAudioClip', {{ seq: {next_seq}, durationMs: {dur} }});"
        ));
        next_seq
    }

    pub fn set_cinema_fullscreen(mut self, enable: bool) {
        if !enable {
            let _ = document::eval(
                "if (document.fullscreenElement && document.exitFullscreen) { document.exitFullscreen().catch(function(){}); }",
            );
        }
        let _ = document::eval(
            "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('.cw-player-box');",
        );
        crate::apply_os_fullscreen(enable);
        self.cinema_fullscreen.set(enable);
        if enable {
            self.chat_drawer_open.set(false);
            self.settings_open.set(false);
        }
        let _ = document::eval(
            "window.__saveroFlipPlay && window.__saveroFlipPlay('.cw-player-box', 300, true);",
        );
    }

    pub fn set_cinema_paused(mut self, paused: bool) {
        self.cinema_is_paused.set(paused);
        let cmd = if paused { "pause" } else { "play" };
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('{cmd}');"
        ));
    }

    pub fn cinema_trigger_play(mut self) {
        self.cinema_is_paused.set(false);
        self.cinema_needs_user_play.set(false);
        let _ =
            document::eval("window.__saveroCinemaCmd && window.__saveroCinemaCmd('triggerPlay');");
    }

    pub fn toggle_cinema_theater_mode(mut self) {
        if *self.cinema_fullscreen.peek() {
            self.set_cinema_fullscreen(false);
            self.cinema_theater_mode.set(true);
            let tok = self.cinema_theater_anim_tok.peek().wrapping_add(1);
            self.cinema_theater_anim_tok.set(tok);
            return;
        }
        let _ = document::eval(
            "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('.cw-player-box');",
        );
        let next = !*self.cinema_theater_mode.peek();
        self.cinema_theater_mode.set(next);
        let tok = self.cinema_theater_anim_tok.peek().wrapping_add(1);
        self.cinema_theater_anim_tok.set(tok);
        let _ = document::eval(
            "window.__saveroFlipPlay && window.__saveroFlipPlay('.cw-player-box', 440, true);",
        );
    }

    #[must_use]
    pub fn can_nav_back(&self) -> bool {
        (self.nav_index)() > 0
    }

    #[must_use]
    pub fn can_nav_forward(&self) -> bool {
        let idx = (self.nav_index)();
        let len = self.nav_history.read().len();
        idx + 1 < len
    }

    pub fn push_nav(mut self, entry: AppNavEntry) {
        let cur_idx = *self.nav_index.peek();
        let mut hist = self.nav_history.write();
        if hist.get(cur_idx) == Some(&entry) {
            return;
        }
        if cur_idx + 1 < hist.len() {
            hist.truncate(cur_idx + 1);
        }
        hist.push(entry);
        if hist.len() > 50 {
            let excess = hist.len() - 50;
            hist.drain(0..excess);
        }
        let new_idx = hist.len().saturating_sub(1);
        drop(hist);
        self.nav_index.set(new_idx);
    }

    fn apply_nav_entry(mut self, entry: AppNavEntry) {
        self.close_cinema_portal();
        self.settings_open.set(false);
        match entry {
            AppNavEntry::Tab(tab) => {
                self.set_cinema_fullscreen(false);
                if tab == DesktopTab::Cinema {
                    self.active_playback.set(None);
                    self.cinema_pip_mode.set(false);
                    self.cinema_search_open.set(false);
                    self.cinema_entity_stack.write().clear();
                } else {
                    if self.active_playback.peek().is_some() {
                        self.cinema_pip_mode.set(true);
                    }
                    self.cinema_search_open.set(false);
                }
                self.active_tab.set(tab);
            }
            AppNavEntry::CinemaSearch { query } => {
                self.set_cinema_fullscreen(false);
                if self.active_playback.peek().is_some() {
                    self.set_cinema_paused(true);
                    self.cinema_pip_mode.set(true);
                }
                self.cinema_entity_stack.write().clear();
                self.cinema_search_query.set(query);
                self.cinema_search_open.set(true);
                self.active_tab.set(DesktopTab::Cinema);
            }
            AppNavEntry::CinemaWatch(item) => {
                self.active_tab.set(DesktopTab::Cinema);
                let already_same = self.active_playback.peek().as_ref().is_some_and(|cur| {
                    cur.tmdb_id == item.tmdb_id
                        && cur.media_type == item.media_type
                        && cur.season == item.season
                        && cur.episode == item.episode
                });
                if already_same {
                    self.cinema_search_open.set(false);
                    self.cinema_entity_stack.write().clear();
                    self.cinema_pip_mode.set(false);
                } else {
                    self.open_cinema_player_inner(item, false, false);
                }
            }
            AppNavEntry::CinemaEntity(route) => {
                self.set_cinema_fullscreen(false);
                if self.active_playback.peek().is_some() {
                    self.set_cinema_paused(true);
                    self.cinema_pip_mode.set(true);
                }
                self.cinema_search_open.set(false);
                self.active_tab.set(DesktopTab::Cinema);
                self.cinema_entity_stack.set(vec![route]);
            }
        }
    }

    pub fn nav_back(mut self) {
        let cur = *self.nav_index.peek();
        if cur == 0 {
            return;
        }
        let next_idx = cur - 1;
        let target = self.nav_history.peek().get(next_idx).cloned();
        if let Some(entry) = target {
            self.nav_index.set(next_idx);
            self.apply_nav_entry(entry);
        }
    }

    pub fn nav_forward(mut self) {
        let cur = *self.nav_index.peek();
        let next_idx = cur + 1;
        let target = self.nav_history.peek().get(next_idx).cloned();
        if let Some(entry) = target {
            self.nav_index.set(next_idx);
            self.apply_nav_entry(entry);
        }
    }

    pub fn navigate_tab(mut self, tab: DesktopTab) {
        self.close_cinema_portal();
        self.settings_open.set(false);
        self.cinema_search_open.set(false);
        if tab == DesktopTab::Cinema {
            self.set_cinema_fullscreen(false);
            self.active_playback.set(None);
            self.cinema_pip_mode.set(false);
            self.cinema_entity_stack.write().clear();
        } else if *self.active_tab.peek() == DesktopTab::Cinema
            && self.active_playback.peek().is_some()
        {
            self.cinema_pip_mode.set(true);
        }
        self.active_tab.set(tab);
        self.push_nav(AppNavEntry::Tab(tab));
    }

    pub fn open_cinema_search(mut self, initial_query: Option<String>) {
        self.close_cinema_portal();
        self.set_cinema_fullscreen(false);
        self.settings_open.set(false);
        if self.active_playback.peek().is_some() {
            self.set_cinema_paused(true);
            self.cinema_pip_mode.set(true);
        }
        self.cinema_entity_stack.write().clear();
        if let Some(q) = initial_query {
            self.cinema_search_query.set(q);
        }
        let q_now = self.cinema_search_query.peek().clone();
        self.cinema_search_open.set(true);
        self.active_tab.set(DesktopTab::Cinema);
        self.push_nav(AppNavEntry::CinemaSearch { query: q_now });
    }

    pub fn record_recent_search(mut self, term: &str) {
        let clean = term.trim().to_owned();
        if clean.len() < 2 {
            return;
        }
        let mut rec = self.cinema_recent_searches.write();
        rec.retain(|s| !s.eq_ignore_ascii_case(&clean));
        rec.insert(0, clean);
        rec.truncate(8);
    }

    pub fn open_cinema_entity(mut self, route: CinemaEntityRoute) {
        self.close_cinema_portal();
        self.set_cinema_fullscreen(false);
        if self.active_playback.peek().is_some() {
            self.set_cinema_paused(true);
            self.cinema_pip_mode.set(true);
        }
        self.cinema_search_open.set(false);
        self.active_tab.set(DesktopTab::Cinema);
        let mut stack = self.cinema_entity_stack.write();
        if stack.last() != Some(&route) {
            stack.push(route.clone());
        }
        drop(stack);
        self.push_nav(AppNavEntry::CinemaEntity(route));
    }

    pub fn pop_cinema_entity(mut self) {
        if self.can_nav_back() {
            self.nav_back();
        } else {
            self.cinema_entity_stack.write().pop();
        }
    }

    pub fn cinema_seek(mut self, sec: f64) {
        if !sec.is_finite() {
            return;
        }
        let dur = (self.cinema_duration_sec)().max(sec).max(1.0);
        let clamped = sec.clamp(0.0, dur);
        self.cinema_current_sec.set(clamped);
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('seek', {clamped:.3});"
        ));
    }

    pub fn cinema_seek_delta(mut self, delta: f64) {
        if !delta.is_finite() {
            return;
        }
        let cur = (self.cinema_current_sec)().max(0.0);
        let dur = (self.cinema_duration_sec)()
            .max(cur + delta.max(0.0))
            .max(1.0);
        let next = (cur + delta).clamp(0.0, dur);
        self.cinema_current_sec.set(next);
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('seekDelta', {delta:.2});"
        ));
    }

    pub fn cinema_set_volume(mut self, vol: f64) {
        if !vol.is_finite() {
            return;
        }
        let clamped = vol.clamp(0.0, 1.0);
        self.cinema_volume.set(clamped);
        let muted = clamped <= 0.001;
        self.cinema_muted.set(muted);
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('volume', {clamped:.3}); window.__saveroCinemaCmd && window.__saveroCinemaCmd('muted', {});",
            if muted { "true" } else { "false" }
        ));
    }

    pub fn cinema_toggle_mute(mut self) {
        let next = !(self.cinema_muted)();
        self.cinema_muted.set(next);
        if !next && (self.cinema_volume)() <= 0.05 {
            self.cinema_volume.set(0.75);
            let _ = document::eval(
                "window.__saveroCinemaCmd && window.__saveroCinemaCmd('volume', 0.75);",
            );
        }
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('muted', {});",
            if next { "true" } else { "false" }
        ));
    }

    pub fn cinema_set_rate(mut self, rate: f64) {
        let clamped = rate.clamp(0.25, 2.5);
        self.cinema_playback_rate.set(clamped);
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('rate', {clamped:.2});"
        ));
    }

    pub fn cinema_toggle_fit(mut self) {
        let next = !(self.cinema_fit_cover)();
        self.cinema_fit_cover.set(next);
        let mode = if next { "cover" } else { "contain" };
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('fit', '{mode}');"
        ));
    }

    pub fn cinema_select_native_sub(mut self, idx: i32, label: &str) {
        if idx >= 0 {
            self.selected_sub_id.set(None);
            self.active_sub_cues.set(Vec::new());
            self.cinema_captured_vtt_cues.set(Vec::new());
            self.cinema_captured_vtt_url.set(None);
            self.cinema_sub_scale.set(1.0);
            self.cinema_auto_sync_locked.set(false);
            self.cinema_ai_sync_busy.set(false);
            self.cinema_ai_sync_attempts.set(0);
            self.cinema_ai_sync_cooldown_until_ms.set(0);
        } else {
            self.cinema_auto_sync_locked.set(true);
            self.cinema_ai_sync_busy.set(false);
            self.cinema_auto_sync_status.set(String::new());
        }
        let mut tracks = (self.cinema_native_subs)();
        for tr in &mut tracks {
            tr.showing = tr.index == idx;
        }
        self.cinema_native_subs.set(tracks);
        let label_json = serde_json::to_string(label).unwrap_or_else(|_| "\"\"".to_owned());
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setNativeSub', {{ index: {idx}, label: {label_json} }});"
        ));
    }

    pub fn cinema_select_audio_track(mut self, track_id: &str, label: &str, kind: &str) {
        let mut tracks = (self.cinema_audio_tracks)();
        for tr in &mut tracks {
            tr.active = tr.id == track_id;
        }
        self.cinema_audio_tracks.set(tracks);
        // Reset subtitle audio-sync lock when switching audio source/dub so Whisper can re-verify if needed
        self.cinema_hls_source.set(None);
        self.cinema_hls_playlist_cache.set(None);
        self.cinema_hls_failed.set(false);
        let payload = serde_json::json!({
            "id": track_id,
            "label": label,
            "kind": kind,
        });
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setAudioTrack', {payload});"
        ));
    }

    pub fn cinema_notify_hud_visible(&self, visible: bool) {
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('hudVisible', {});",
            if visible { "true" } else { "false" }
        ));
    }

    pub fn cinema_set_auto_sync_mode(&self, active: bool, external_sub: bool) {
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('autoSyncMode', {{ active: {}, externalSub: {} }});",
            if active { "true" } else { "false" },
            if external_sub { "true" } else { "false" }
        ));
    }

    pub fn cinema_sync_subtitle_style(&self, sub: &savero_core::models::SubtitleAppearance) {
        let has_box = sub.bg_opacity_pct >= 5;
        let bg = if has_box {
            format!(
                "rgba(0,0,0,{:.2})",
                f64::from(sub.bg_opacity_pct.min(90)) / 100.0
            )
        } else {
            "transparent".to_owned()
        };
        let payload = serde_json::json!({
            "bg": bg,
            "font": sub.css_font_stack(),
            "size": sub.css_responsive_size("vw"),
            "color": sub.text_color,
            "shadow": sub.css_text_shadow(),
            "stroke": sub.css_text_stroke(),
            "pad": if has_box { "0.18em 0.52em" } else { "0" },
            "radius": if has_box { "5px" } else { "0" },
        });
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('subtitleStyle', {payload});"
        ));
    }

    pub fn cinema_restart_auto_sync(mut self, clear_cached: bool) {
        if clear_cached && let Some(item) = (self.active_playback)() {
            let key = Self::subtitle_offset_key(&item, (self.active_provider)());
            let mut next = (self.prefs)();
            if next.subtitle_offsets.remove(&key).is_some() {
                self.save_prefs(next);
            }
        }
        self.cinema_auto_sync_locked.set(false);
        self.cinema_ai_sync_busy.set(false);
        self.cinema_ai_sync_pct.set(0);
        self.cinema_ai_sync_mismatch.set(false);
        self.cinema_ai_sync_transcript.set(String::new());
        self.cinema_ai_sync_attempts.set(0);
        self.cinema_ai_sync_cooldown_until_ms.set(0);
        self.cinema_hls_failed.set(false);
        self.cinema_sub_scale.set(1.0);
        let has_target =
            (self.selected_sub_id)().is_some() || !(self.cinema_captured_vtt_cues)().is_empty();
        let has_ext = (self.selected_sub_id)().is_some();
        if has_target {
            self.cinema_ai_sync_pct.set(12);
            self.cinema_auto_sync_status
                .set("Mengekstrak audio...".to_owned());
            self.cinema_set_auto_sync_mode(true, has_ext);
        } else {
            self.cinema_auto_sync_status.set(String::new());
            self.cinema_set_auto_sync_mode(false, false);
        }
    }

    /// Sends a timestamped Chibi Danmaku bullet to Supabase + Realtime broadcast with 0ms local echo!
    pub fn send_cinema_danmaku(mut self, text: String) {
        let trimmed = text.trim().to_owned();
        if trimmed.is_empty() {
            return;
        }
        let (Some(item), Some(me)) = ((self.active_playback)(), (self.profile)()) else {
            return;
        };
        let t_sec = (self.cinema_current_sec)().max(0.0);
        let mood = (self.my_mood)();
        let optimistic = CinemaDanmakuRow {
            id: format!("local-{}", uuid::Uuid::new_v4()),
            profile: me.as_str().to_owned(),
            media_type: item.media_type.as_str().to_owned(),
            external_id: item.external_id(),
            season: item.season.max(1),
            episode: item.episode.max(1),
            video_time_sec: t_sec,
            body: trimmed.clone(),
            mood: mood.clone(),
            created_at: chrono::Utc::now().to_rfc3339(),
        };
        {
            let mut rows = self.cinema_danmaku_rows.write();
            rows.push(optimistic.clone());
            rows.sort_by(|a, b| a.video_time_sec.total_cmp(&b.video_time_sec));
        }

        if let Some(rt) = (self.realtime_handle)()
            && let Ok(val) = serde_json::to_value(&optimistic)
        {
            rt.send_broadcast("cinema_danmaku", val);
        }

        if let Some(supa) = (self.supabase)() {
            spawn(async move {
                if let Ok(saved) = supa
                    .insert_cinema_danmaku(me, &item, t_sec, &trimmed, &mood)
                    .await
                {
                    let mut rows = self.cinema_danmaku_rows.write();
                    rows.retain(|r| r.id != optimistic.id && r.id != saved.id);
                    rows.push(saved);
                    rows.sort_by(|a, b| a.video_time_sec.total_cmp(&b.video_time_sec));
                }
            });
        }
    }

    #[must_use]
    pub fn compute_season(prefs: &DesktopPreferences, anniversary_date: &str) -> SeasonalThemeKind {
        use chrono::Datelike;
        if !prefs.seasonal_theme_enabled {
            return SeasonalThemeKind::None;
        }
        if let Some(raw) = prefs.seasonal_theme_override.as_deref()
            && !raw.trim().is_empty()
            && !raw.eq_ignore_ascii_case("auto")
            && let Some(parsed) = SeasonalThemeKind::from_id(raw)
        {
            return parsed;
        }
        let today = chrono::Local::now().date_naive();
        detect_active_season(today.year(), today.month(), today.day(), anniversary_date)
    }

    /// Recomputes the active seasonal theme, pushes particle mode to the Canvas physics engine,
    /// and hydrates holiday movies/series when needed.
    pub fn refresh_seasonal_theme(mut self) {
        let prefs = self.prefs.peek().clone();
        let anniv = self.anniversary_date.peek().clone();
        let next = Self::compute_season(&prefs, &anniv);
        let prev = *self.active_season.peek();
        self.active_season.set(next);
        let mode = next.particle_mode();
        let _ = document::eval(&format!(
            "window.__saveroSeasonalEngine && window.__saveroSeasonalEngine.setMode('{mode}');"
        ));
        if next != SeasonalThemeKind::None
            && (prev != next || self.seasonal_items.peek().is_empty())
        {
            let tmdb = (self.tmdb)();
            spawn(async move {
                if let Ok(items) = tmdb.fetch_seasonal_catalog(next).await
                    && !items.is_empty()
                {
                    let enriched = tmdb.enrich_catalog_artworks(&items, 12).await;
                    if !enriched.is_empty() {
                        self.card_artworks.write().extend(enriched);
                    }
                    if *self.active_season.peek() == next {
                        self.seasonal_items.set(items);
                    }
                }
            });
        } else if next == SeasonalThemeKind::None {
            self.seasonal_items.set(Vec::new());
        }
    }

    pub fn toggle_seasonal_theme(self) {
        let mut next = (self.prefs)();
        next.seasonal_theme_enabled = !next.seasonal_theme_enabled;
        let enabled = next.seasonal_theme_enabled;
        self.save_prefs(next);
        self.refresh_seasonal_theme();
        self.show_toast(if enabled {
            "Tema musiman & efek salju diaktifkan"
        } else {
            "Tema musiman dimatikan"
        });
    }

    /// Opens the Netflix Floating Preview Modal seamlessly — if called from Hover Step 2 for the
    /// same title, keeps the EXACT SAME portal & live YouTube trailer running with zero reload!
    pub fn open_cinema_detail(mut self, item: CinemaCatalogItem) {
        self.cinema_search_open.set(false);
        self.active_playback.set(None);
        self.cinema_fullscreen.set(false);

        let same_portal = self.cinema_portal.peek().as_ref().is_some_and(|p| {
            p.item.tmdb_id == item.tmdb_id && p.item.media_type == item.media_type
        });
        if same_portal {
            let src_rect = self
                .cinema_portal
                .peek()
                .as_ref()
                .map(|p| (p.card_left, p.card_top, p.card_width, p.card_height));
            if let Some((l, t, w, h)) = src_rect {
                let _ = document::eval(&format!(
                    "window.__saveroFlipCaptureRect && window.__saveroFlipCaptureRect({l:.1},{t:.1},{w:.1},{h:.1});"
                ));
            }
            if let Some(p) = self.cinema_portal.write().as_mut() {
                p.mode = CinemaPortalMode::PreviewModal;
            }
            let _ = document::eval(
                "window.__saveroFlipPlay && window.__saveroFlipPlay('.nf-portal-shell.is-modal', 540);",
            );
        } else {
            let next_gen = self.cinema_portal_gen.peek().wrapping_add(1);
            self.cinema_portal_gen.set(next_gen);
            self.cinema_portal.set(Some(CinemaPortalState {
                item: item.clone(),
                mode: CinemaPortalMode::PreviewModal,
                card_left: 0.0,
                card_top: 0.0,
                card_width: 300.0,
                card_height: 169.0,
                viewport_w: 1320.0,
                viewport_h: 820.0,
                trailer_muted: true,
                hover_generation: next_gen,
            }));
            let _ = document::eval(
                "window.__saveroFlipPlay && window.__saveroFlipPlay('.nf-portal-shell.is-modal', 540);",
            );
        }

        // Instant optimistic render with cached artwork/logo/certification if available
        let mut fallback = item.to_fallback_detail();
        if let Some(art) = (self.card_artworks)()
            .get(&(item.media_type, item.tmdb_id))
            .cloned()
        {
            if fallback.logo_url.is_none() {
                fallback.logo_url = art.logo_url;
            }
            if fallback.trailer_youtube_key.is_none() {
                fallback.trailer_youtube_key = art.trailer_youtube_key;
            }
            if fallback.certification.is_none() {
                fallback.certification = art.certification;
            }
            if fallback.runtime_minutes.is_none() {
                fallback.runtime_minutes = art.runtime_minutes;
            }
            if fallback.total_seasons.is_none() {
                fallback.total_seasons = art.seasons_count;
            }
            if fallback.genres.is_empty() {
                fallback.genres = art.genres;
            }
        }
        self.detail_modal.set(Some(fallback));
        self.detail_related.set(Vec::new());
        self.detail_comments.set(Vec::new());

        let tmdb = (self.tmdb)();
        let supa = (self.supabase)();
        let ext_id = format!("tmdb:{}", item.tmdb_id);
        let mt = item.media_type;
        let tid = item.tmdb_id;
        spawn(async move {
            if let Ok((detail, related)) = tmdb.fetch_title_detail(mt, tid).await
                && (self.detail_modal)()
                    .as_ref()
                    .is_some_and(|d| d.tmdb_id == tid)
            {
                self.detail_modal.set(Some(detail));
                self.detail_related.set(related);
            }
            if let Some(s) = supa
                && let Ok(cm) = s.load_cinema_comments_for(mt.as_str(), &ext_id).await
            {
                self.detail_comments.set(cm);
            }
        });
    }

    pub fn close_cinema_portal(mut self) {
        let next_gen = self.cinema_portal_gen.peek().wrapping_add(1);
        self.cinema_portal_gen.set(next_gen);
        self.cinema_portal_closing.set(false);
        self.cinema_portal.set(None);
        self.detail_modal.set(None);
    }

    pub fn close_cinema_portal_animated(mut self) {
        if self.cinema_portal.peek().is_none() || *self.cinema_portal_closing.peek() {
            return;
        }
        let next_gen = self.cinema_portal_gen.peek().wrapping_add(1);
        self.cinema_portal_gen.set(next_gen);
        self.cinema_portal_closing.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(200)).await;
            if *self.cinema_portal_gen.peek() == next_gen {
                self.cinema_portal_closing.set(false);
                self.cinema_portal.set(None);
                self.detail_modal.set(None);
            }
        });
    }

    pub fn play_couple_chime(&self) {
        let _ =
            document::eval("window.__saveroPlayCoupleChime && window.__saveroPlayCoupleChime();");
    }

    /// Loads (or serves from instant in-memory cache) a studio platform's catalog so the
    /// Studio Row below Continue Watching is ALWAYS populated and switching studios feels 0ms.
    pub fn load_platform_catalog(
        mut self,
        platform_id: String,
        nav_key: &'static str,
        media_filter: Option<CinemaMediaType>,
    ) {
        let Some(plat) = CINEMA_PLATFORMS.iter().find(|p| p.id == platform_id) else {
            return;
        };
        let tmdb_pid = plat.tmdb_provider_id;
        let cache_key = format!("{platform_id}:{nav_key}");
        self.selected_platform_id.set(Some(platform_id.clone()));

        if let Some(cached) = self.platform_catalog_cache.peek().get(&cache_key).cloned()
            && !cached.is_empty()
        {
            self.platform_items.set(cached);
            self.platform_loading.set(false);
            return;
        }

        self.platform_loading.set(true);
        let tmdb = (self.tmdb)();
        spawn(async move {
            let found = match media_filter {
                Some(mt) => tmdb
                    .discover_by_provider(tmdb_pid, mt)
                    .await
                    .unwrap_or_default(),
                None => {
                    let (tv_res, mv_res) = tokio::join!(
                        tmdb.discover_by_provider(tmdb_pid, CinemaMediaType::Tv),
                        tmdb.discover_by_provider(tmdb_pid, CinemaMediaType::Movie),
                    );
                    let tv = tv_res.unwrap_or_default();
                    let mv = mv_res.unwrap_or_default();
                    let mut mixed = Vec::with_capacity(16);
                    for idx in 0..8 {
                        if let Some(t) = tv.get(idx) {
                            mixed.push(t.clone());
                        }
                        if let Some(m) = mv.get(idx) {
                            mixed.push(m.clone());
                        }
                    }
                    mixed
                }
            };
            if !found.is_empty() {
                let enriched = tmdb.enrich_catalog_artworks(&found, 10).await;
                if !enriched.is_empty() {
                    self.card_artworks.write().extend(enriched);
                }
                self.platform_catalog_cache
                    .write()
                    .insert(cache_key, found.clone());
                if self.selected_platform_id.peek().as_deref() == Some(platform_id.as_str()) {
                    self.platform_items.set(found);
                }
            }
            self.platform_loading.set(false);
        });
    }

    /// Loads curated TMDB titles matching an emotional `CinemaMoodPreset` (auto couple mood or chip).
    pub fn load_mood_catalog(
        mut self,
        mood: CinemaMoodPreset,
        media_filter: Option<CinemaMediaType>,
    ) {
        self.cinema_mood_loading.set(true);
        let tmdb = (self.tmdb)();
        spawn(async move {
            if let Ok(items) = tmdb.discover_by_mood(mood, media_filter).await
                && !items.is_empty()
            {
                let enriched = tmdb.enrich_catalog_artworks(&items, 10).await;
                if !enriched.is_empty() {
                    self.card_artworks.write().extend(enriched);
                }
                self.cinema_mood_items.set(items);
            }
            self.cinema_mood_loading.set(false);
        });
    }

    /// Broadcasts the current active playback session for Watch Together at the exact live
    /// timestamp WITHOUT reloading the iframe or wiping subtitles/Danmaku!
    pub fn broadcast_watch_together_open(mut self) {
        let Some(item) = self.active_playback.peek().clone() else {
            return;
        };
        self.play_couple_chime();
        let existing_sid = self.watch_together_session_id.peek().clone();
        let sid = existing_sid.unwrap_or_else(|| {
            let id = uuid::Uuid::new_v4().to_string();
            self.watch_together_session_id.set(Some(id.clone()));
            id
        });
        let (Some(prof), Some(rt)) = (
            self.profile.peek().to_owned(),
            self.realtime_handle.peek().clone(),
        ) else {
            return;
        };
        let pkt = WatchTogetherPacket {
            session_id: sid,
            action: "open".to_owned(),
            media_type: item.media_type.as_str().to_owned(),
            external_id: item.external_id(),
            tmdb_id: item.tmdb_id,
            imdb_id: item.imdb_id,
            mal_id: item.mal_id,
            title: item.title,
            poster_path: item.poster_path,
            season: item.season,
            episode: item.episode,
            provider_id: self.active_provider.peek().as_str().to_owned(),
            position_sec: (*self.cinema_current_sec.peek()).max(0.0),
            anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
            is_playing: !*self.cinema_is_paused.peek(),
            reaction_emoji: None,
            updated_by: prof.as_str().to_owned(),
            sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
        };
        if let Ok(val) = serde_json::to_value(pkt) {
            rt.send_broadcast("cinema_watch_sync", val);
        }
    }

    pub fn trigger_cinema_reaction(mut self, emoji: &str, broadcast: bool) {
        let id = chrono::Utc::now().timestamp_millis().unsigned_abs();
        let em = emoji.to_owned();
        self.cinema_floating_reactions
            .write()
            .push((id, em.clone()));
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(1900)).await;
            self.cinema_floating_reactions
                .write()
                .retain(|(rid, _)| *rid != id);
        });

        if broadcast
            && let (Some(item), Some(prof), Some(rt)) = (
                (self.active_playback)(),
                (self.profile)(),
                (self.realtime_handle)(),
            )
        {
            let sid =
                (self.watch_together_session_id)().unwrap_or_else(|| "couple-watch".to_owned());
            let pkt = WatchTogetherPacket {
                session_id: sid,
                action: "reaction".to_owned(),
                media_type: item.media_type.as_str().to_owned(),
                external_id: item.external_id(),
                tmdb_id: item.tmdb_id,
                imdb_id: item.imdb_id,
                mal_id: item.mal_id,
                title: item.title,
                poster_path: item.poster_path,
                season: item.season,
                episode: item.episode,
                provider_id: (self.active_provider)().as_str().to_owned(),
                position_sec: (self.cinema_current_sec)(),
                anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                is_playing: !(self.cinema_is_paused)(),
                reaction_emoji: Some(em),
                updated_by: prof.as_str().to_owned(),
                sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
            };
            if let Ok(val) = serde_json::to_value(pkt) {
                rt.send_broadcast("cinema_watch_sync", val);
            }
        }
    }

    /// Saves preferences per active couple profile locally AND syncs theme + chat wallpaper to Supabase.
    pub fn save_prefs(mut self, next: DesktopPreferences) {
        let prof = (self.profile)();
        if let Some(p) = prof {
            let _ = storage::save_preferences_for(p, &next);
        } else {
            let _ = storage::save_preferences(&next);
        }
        let theme_snapshot = next.theme.clone();
        self.cinema_danmaku_enabled.set(next.danmaku_enabled);
        self.prefs.set(next);

        if let (Some(supa), Some(p)) = ((self.supabase)(), prof) {
            spawn(async move {
                if supa.upsert_profile_theme(p, &theme_snapshot).await.is_ok() {
                    self.theme_cloud_synced.set(true);
                }
            });
        }
    }

    pub fn hydrate_after_auth(mut self, sess: AuthSession) {
        let cfg = (self.config)();
        let auth = AuthClient::new(cfg.clone());
        let supa = SupabaseClient::new(cfg.clone(), sess.access_token.clone());
        self.session.set(Some(sess.clone()));
        self.supabase.set(Some(supa.clone()));

        spawn(async move {
            match auth.fetch_bound_profile(&sess).await {
                Ok(Some(prof)) => {
                    let local_prof_prefs = storage::load_preferences_for(prof);
                    self.active_provider
                        .set(local_prof_prefs.preferred_provider);
                    self.cinema_danmaku_enabled
                        .set(local_prof_prefs.danmaku_enabled);
                    self.prefs.set(local_prof_prefs);
                    self.profile.set(Some(prof));
                    self.needs_profile_claim.set(false);
                    self.start_realtime_and_load_all(supa, prof).await;
                }
                Ok(None) => {
                    self.needs_profile_claim.set(true);
                }
                Err(e) => {
                    self.show_toast(format!("Gagal memuat profil: {e}"));
                }
            }
            self.bootstrapping.set(false);
        });
    }

    pub async fn start_realtime_and_load_all(mut self, supa: SupabaseClient, prof: CoupleProfile) {
        let cfg = (self.config)();
        let token = (self.session)().map(|s| s.access_token).unwrap_or_default();

        // 0. Per-account Supabase cloud theme sync
        let supa_theme = supa.clone();
        spawn(async move {
            match supa_theme.load_profile_theme(prof).await {
                Ok(Some(cloud_theme)) => {
                    let mut next = storage::load_preferences_for(prof);
                    next.theme = cloud_theme;
                    let _ = storage::save_preferences_for(prof, &next);
                    self.prefs.set(next);
                    self.theme_cloud_synced.set(true);
                }
                Ok(None) => {
                    let current_theme = (self.prefs)().theme;
                    if supa_theme
                        .upsert_profile_theme(prof, &current_theme)
                        .await
                        .is_ok()
                    {
                        self.theme_cloud_synced.set(true);
                    }
                }
                Err(_) => {}
            }
        });

        // 1. Start resilient Phoenix Realtime WebSocket (shares `couple-ephemeral-chat` with iOS!)
        let rt = spawn_realtime(cfg.clone(), token);
        let mut rx = rt.subscribe();
        self.realtime_handle.set(Some(rt));

        let supa_rt = supa.clone();
        spawn(async move {
            while let Ok(ev) = rx.recv().await {
                match ev {
                    RealtimeEvent::Connected => self.realtime_connected.set(true),
                    RealtimeEvent::Disconnected => self.realtime_connected.set(false),
                    RealtimeEvent::TableChanged { table } => match table.as_str() {
                        "chat_messages" => {
                            self.reload_chat(&supa_rt, prof).await;
                        }
                        "call_sessions" => {
                            if let Ok(call) = supa_rt.fetch_active_call().await {
                                self.active_call.set(call);
                            }
                        }
                        "cinema_watch_progress" => {
                            if let Ok(rows) = supa_rt.load_cinema_watch_progress(40).await {
                                self.continue_watching.set(rows);
                            }
                        }
                        "cinema_comments" => {
                            if let Ok(rows) = supa_rt.load_latest_cinema_comments(24).await {
                                self.latest_comments.set(rows);
                            }
                            if let Some(item) = (self.active_playback)()
                                && let Ok(wc) = supa_rt
                                    .load_cinema_comments_for(
                                        item.media_type.as_str(),
                                        &item.external_id(),
                                    )
                                    .await
                            {
                                self.cinema_watch_comments.set(wc);
                            }
                        }
                        "cinema_danmaku_messages" => {
                            if let Some(item) = (self.active_playback)()
                                && let Ok(dm) = supa_rt
                                    .load_cinema_danmaku(
                                        item.media_type.as_str(),
                                        &item.external_id(),
                                        item.season,
                                        item.episode,
                                    )
                                    .await
                            {
                                self.cinema_danmaku_rows.set(dm);
                            }
                        }
                        "music_listening_state" => {
                            self.reload_partner_listening(&supa_rt, prof).await;
                        }
                        "daily_checkins" => {
                            if let Ok(rows) = supa_rt.load_daily_checkins(24).await {
                                self.daily_checkins.set(rows);
                            }
                        }
                        "profile_theme_preferences" => {
                            if let Ok(Some(cloud_theme)) = supa_rt.load_profile_theme(prof).await {
                                let mut next = (self.prefs)();
                                if next.theme != cloud_theme {
                                    next.theme = cloud_theme;
                                    let _ = storage::save_preferences_for(prof, &next);
                                    self.prefs.set(next);
                                    self.theme_cloud_synced.set(true);
                                }
                            }
                        }
                        _ => {}
                    },
                    RealtimeEvent::Broadcast { event, payload } => {
                        self.handle_realtime_broadcast(&event, payload, prof);
                    }
                }
            }
        });

        // 2. Parallel load Tier 1 (Cinema Catalog + Titled Backdrops + Provider Latency + Chat + Music + Us/Agenda)
        self.reload_chat(&supa, prof).await;

        let s1 = supa.clone();
        spawn(async move {
            if let Ok(call) = s1.fetch_active_call().await {
                self.active_call.set(call);
            }
            if let Ok(tracks) = s1.load_couple_tracks().await {
                self.couple_tracks.set(tracks);
            }
            if let Ok(pls) = s1.load_playlists().await {
                self.playlists.set(pls);
            }
            if let Ok(hist) = s1.load_music_play_history(30).await {
                self.play_history.set(hist);
            }
            self.reload_partner_listening(&s1, prof).await;
        });

        let s2 = supa.clone();
        let tmdb = (self.tmdb)();
        spawn(async move {
            let mut enrich_batch: Vec<CinemaCatalogItem> = Vec::new();
            if let Ok(cw) = s2.load_cinema_watch_progress(40).await {
                for row in cw.iter().take(12) {
                    if let Some(tid) = row.tmdb_id.filter(|id| *id > 0) {
                        enrich_batch.push(CinemaCatalogItem {
                            tmdb_id: tid,
                            media_type: CinemaMediaType::from_db(&row.media_type),
                            title: row.title.clone(),
                            overview: String::new(),
                            poster_path: row.poster_path.clone(),
                            backdrop_path: row.poster_path.clone(),
                            release_year: None,
                            vote_average: 0.0,
                            genre_ids: Vec::new(),
                            reason_tag: None,
                            titled_backdrop_url: None,
                            logo_url: None,
                            trailer_youtube_key: None,
                        });
                    }
                }
                self.continue_watching.set(cw);
            }
            if let Ok(ml) = s2.load_cinema_my_list().await {
                enrich_batch.extend(ml.iter().take(8).cloned());
                self.my_list.set(ml);
            }
            if let Ok(cm) = s2.load_latest_cinema_comments(24).await {
                self.latest_comments.set(cm);
            }
            let (m_res, tv_res, an_res) = tokio::join!(
                tmdb.fetch_trending(CinemaMediaType::Movie),
                tmdb.fetch_trending(CinemaMediaType::Tv),
                tmdb.fetch_popular_anime(),
            );
            if let Ok(movies) = m_res {
                enrich_batch.extend(movies.iter().take(14).cloned());
                self.trending_movies.set(movies);
            }
            if let Ok(tv) = tv_res {
                enrich_batch.extend(tv.iter().take(12).cloned());
                self.trending_tv.set(tv);
            }
            if let Ok(anime) = an_res {
                enrich_batch.extend(anime.iter().take(8).cloned());
                self.popular_anime.set(anime);
            }
            // Concurrently enrich TMDB Titled 16:9 Backdrops, official PNG Logos & YouTube Trailers!
            if !enrich_batch.is_empty() {
                let enriched = tmdb.enrich_catalog_artworks(&enrich_batch, 44).await;
                if !enriched.is_empty() {
                    self.card_artworks.write().extend(enriched);
                }
            }

            // Always-Shown Studio Row: pre-hydrate active studio catalog (default Netflix) immediately
            let default_plat = self
                .selected_platform_id
                .peek()
                .clone()
                .unwrap_or_else(|| "netflix".to_owned());
            self.load_platform_catalog(default_plat, "all", None);

            // Weapon #2: Hydrate "Karena kalian baru nonton [Judul]" from latest Continue Watching entry
            if let Some(latest_cw) = self.continue_watching.peek().first().cloned()
                && let Some(tid) = latest_cw.tmdb_id.filter(|&id| id > 0)
            {
                let mt = CinemaMediaType::from_db(&latest_cw.media_type);
                let because_title = latest_cw.title.clone();
                if let Ok(sim_items) = tmdb.fetch_recommendations_for(mt, tid).await
                    && !sim_items.is_empty()
                {
                    let enriched = tmdb.enrich_catalog_artworks(&sim_items, 10).await;
                    if !enriched.is_empty() {
                        self.card_artworks.write().extend(enriched);
                    }
                    self.cinema_because_title.set(Some(because_title));
                    self.cinema_because_items.set(sim_items);
                }
            }

            // Weapon #2: Hydrate active couple mood shelf immediately
            let initial_mood = (self.cinema_selected_mood)()
                .unwrap_or_else(|| CinemaMoodPreset::from_couple_mood_slug(&self.my_mood.peek()));
            self.load_mood_catalog(initial_mood, None);

            // Seasonal Theme: hydrate holiday catalog & activate Canvas physics (e.g. Christmas!)
            self.refresh_seasonal_theme();
        });

        // Concurrent Streaming Provider CDN Latency Prober (shows real ms ping & recommends fastest server!)
        let tmdb_probe = (self.tmdb)();
        spawn(async move {
            let health = tmdb_probe.probe_all_providers().await;
            self.provider_health.set(health);
        });

        let s3 = supa.clone();
        spawn(async move {
            let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
            if let Ok(ch) = s3.load_daily_checkins(24).await {
                if let Some(my_last) = ch.iter().find(|c| c.profile == prof) {
                    let slug = mood_to_slug(&my_last.expression).to_owned();
                    self.my_mood.set(slug.clone());
                    if self.cinema_selected_mood.peek().is_none() {
                        self.load_mood_catalog(
                            CinemaMoodPreset::from_couple_mood_slug(&slug),
                            None,
                        );
                    }
                }
                self.daily_checkins.set(ch);
            }
            if let Ok(gal) = s3.load_gallery_memories(40).await {
                self.gallery_memories.set(gal);
            }
            if let Ok(hp) = s3.load_heart_progress(&today).await {
                self.heart_progress.set(hp);
            }
            if let Ok(sh) = s3.load_work_shifts().await {
                self.work_shifts.set(sh);
            }
            if let Ok(rem) = s3.load_reminders().await {
                self.reminders.set(rem);
            }
            if let Ok(cyc) = s3.load_cycle_records().await {
                self.cycles.set(cyc);
            }
            if let Ok(wl) = s3.load_wishlist_places().await {
                self.wishlist.set(wl);
            }
            if let Ok(br) = s3.fetch_morning_briefing(prof).await {
                self.morning_briefing.set(Some(br));
            }
        });

        // 3. Silent background GitHub Releases Auto-Update check (3s after launch + every 30m)
        let cfg_upd = cfg.clone();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_secs(3)).await;
            loop {
                if let Ok(UpdateCheckOutcome::Available(manifest)) =
                    updater::check_for_update(&cfg_upd).await
                {
                    self.update_status
                        .set(format!("Versi baru v{} tersedia", manifest.version));
                    self.available_update.set(Some(manifest));
                }
                tokio::time::sleep(std::time::Duration::from_secs(1800)).await;
            }
        });
    }

    pub async fn reload_chat(mut self, supa: &SupabaseClient, prof: CoupleProfile) {
        let couple_tid = ChatThreadKind::Partner.db_thread_id(prof);
        let mimo_tid = ChatThreadKind::Mimo.db_thread_id(prof);
        if let Ok(msgs) = supa.load_chat_messages(couple_tid, 60).await {
            let visible: Vec<ChatMessageRecord> = msgs
                .into_iter()
                .filter(|m| m.is_visible_for(prof))
                .collect();
            self.partner_messages.set(visible);
        }
        if let Ok(msgs) = supa.load_chat_messages(mimo_tid, 60).await {
            let visible: Vec<ChatMessageRecord> = msgs
                .into_iter()
                .filter(|m| m.is_visible_for(prof))
                .collect();
            self.mimo_messages.set(visible);
        }
    }

    async fn reload_partner_listening(mut self, supa: &SupabaseClient, prof: CoupleProfile) {
        if let Ok(rows) = supa.load_music_listening_states().await {
            let partner_name = prof.partner().as_str();
            let found = rows
                .into_iter()
                .find(|r| r.profile.eq_ignore_ascii_case(partner_name));
            self.partner_listening.set(found);
        }
    }

    fn handle_realtime_broadcast(
        mut self,
        event: &str,
        payload: serde_json::Value,
        my_profile: CoupleProfile,
    ) {
        match event {
            "music_jam" => {
                if let Ok(pkt) = serde_json::from_value::<ListenTogetherPacket>(payload)
                    && !pkt.updated_by.eq_ignore_ascii_case(my_profile.as_str())
                {
                    let track = MusicTrack {
                        id: pkt.track_id.clone(),
                        youtube_video_id: Some(pkt.track_id),
                        title: pkt.title,
                        artist: pkt.artist,
                        album: pkt.album,
                        duration_seconds: pkt.duration_seconds,
                        artwork_url: pkt.artwork_url,
                    };
                    self.is_jam_active.set(true);
                    self.jam_session_id.set(Some(pkt.session_id));
                    self.play_track(track, false);
                    self.is_playing.set(pkt.is_playing);
                    self.show_toast(format!(
                        "Listen Together disinkronkan dengan {}",
                        pkt.updated_by
                    ));
                }
            }
            "cinema_danmaku" => {
                if let Ok(dm) = serde_json::from_value::<CinemaDanmakuRow>(payload)
                    && let Some(active) = (self.active_playback)()
                    && dm.media_type == active.media_type.as_str()
                    && dm.external_id == active.external_id()
                    && dm.season == active.season.max(1)
                    && dm.episode == active.episode.max(1)
                {
                    let mut rows = self.cinema_danmaku_rows.write();
                    if !rows.iter().any(|r| r.id == dm.id) {
                        rows.push(dm);
                        rows.sort_by(|a, b| a.video_time_sec.total_cmp(&b.video_time_sec));
                    }
                }
            }
            "cinema_watch_sync" => {
                if let Ok(pkt) = serde_json::from_value::<WatchTogetherPacket>(payload)
                    && !pkt.updated_by.eq_ignore_ascii_case(my_profile.as_str())
                {
                    if let Some(emoji) = pkt.reaction_emoji {
                        self.trigger_cinema_reaction(&emoji, false);
                        self.show_toast(format!("{}: {emoji}", pkt.updated_by));
                    } else if pkt.action == "open" || pkt.action == "auto_open_call" {
                        let item = CinemaPlaybackItem {
                            media_type: CinemaMediaType::from_db(&pkt.media_type),
                            tmdb_id: pkt.tmdb_id,
                            imdb_id: pkt.imdb_id,
                            mal_id: pkt.mal_id,
                            title: pkt.title,
                            poster_path: pkt.poster_path.clone(),
                            backdrop_path: pkt.poster_path,
                            overview: None,
                            season: pkt.season.max(1),
                            episode: pkt.episode.max(1),
                            total_seasons: None,
                            total_episodes: None,
                            anime_audio: None,
                            start_at_seconds: pkt.position_sec,
                        };
                        self.watch_together_session_id.set(Some(pkt.session_id));
                        self.active_provider
                            .set(EmbedProviderId::from_db(&pkt.provider_id));
                        self.open_cinema_player(item, false);
                        self.active_tab.set(DesktopTab::Cinema);
                    }
                }
            }
            _ => {}
        }
    }

    pub fn play_track(mut self, track: MusicTrack, broadcast_jam: bool) {
        let vid = track.video_id().to_owned();
        let title = track.title.clone();
        let artist = track.artist.clone();
        let dur = track.duration_seconds;

        self.current_track.set(Some(track.clone()));
        self.music_bar_dismissed.set(false);
        self.is_playing.set(true);
        self.music_time.set(0.0);
        self.music_duration.set(dur);
        self.lyrics.set(None);
        self.mv_video_id.set(None);

        let ytm = (self.ytm)();
        let track_mv = track.clone();
        spawn(async move {
            let lyr = ytm.fetch_synced_lyrics(&title, &artist, dur).await;
            self.lyrics.set(lyr);
            let mv_id = ytm.resolve_official_mv_id(&track_mv).await;
            self.mv_video_id.set(mv_id);
        });

        if let (Some(supa), Some(prof)) = ((self.supabase)(), (self.profile)()) {
            let jam = (self.is_jam_active)();
            let jam_id = (self.jam_session_id)();
            let jam_id_db = jam_id.clone();
            let t_clone = track.clone();
            spawn(async move {
                let _ = supa
                    .upsert_music_listening_state(prof, &t_clone, true, jam, jam_id_db.as_deref())
                    .await;
                let _ = supa.record_music_play(prof, &t_clone).await;
            });

            if broadcast_jam
                && (self.is_jam_active)()
                && let Some(rt) = (self.realtime_handle)()
            {
                let pkt = ListenTogetherPacket {
                    session_id: jam_id.unwrap_or_else(|| "couple-jam".to_owned()),
                    action: "play".to_owned(),
                    track_id: vid,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    artwork_url: track.artwork_url,
                    duration_seconds: track.duration_seconds,
                    position_seconds: 0.0,
                    anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                    is_playing: true,
                    updated_by: prof.as_str().to_owned(),
                };
                if let Ok(val) = serde_json::to_value(pkt) {
                    rt.send_broadcast("music_jam", val);
                }
            }
        }
    }

    /// Opens the dedicated Cinema Watch Page ("Laman Player") first — NEVER jumps directly to bare fullscreen.
    ///
    /// CRITICAL ARCHITECTURE FIX:
    /// Previously, `open_cinema_player` spawned TMDB/TheIntroDB/OpenSubtitles hydration inside
    /// whichever caller component's Dioxus scope invoked it (often `CinemaContinuousPortal`, which
    /// unmounts ~0.2ms later when `active_playback` flips to `Some`, instantly ABORTING the task!).
    /// Now `open_cinema_player` performs 100% synchronous state handoff (including seeding optimistic
    /// detail/episodes/logo from `detail_modal` & `card_artworks` on frame 0!) and bumps
    /// `cinema_playback_gen`, which triggers parallel hydration safely inside `CinemaPlayerWorkspaceView`!
    pub fn open_cinema_player(self, item: CinemaPlaybackItem, broadcast_if_together: bool) {
        self.open_cinema_player_inner(item, broadcast_if_together, true);
    }

    fn open_cinema_player_inner(
        mut self,
        item: CinemaPlaybackItem,
        broadcast_if_together: bool,
        record_history: bool,
    ) {
        let is_together = (self.watch_together_session_id)().is_some()
            || (self.active_call)()
                .as_ref()
                .is_some_and(|c| c.status == "active");

        if is_together && (self.watch_together_session_id)().is_none() {
            self.watch_together_session_id
                .set(Some(uuid::Uuid::new_v4().to_string()));
        }

        let prefs = (self.prefs)();
        let provider = if item.media_type == CinemaMediaType::Anime {
            EmbedProviderId::Vidlink
        } else {
            prefs.preferred_provider
        };
        let cached_offset = prefs
            .subtitle_offsets
            .get(&Self::subtitle_offset_key(&item, provider))
            .copied();
        let saved_offset = cached_offset.unwrap_or(0.0);

        // Pause background music so movie audio never clashes with music
        if (self.is_playing)() {
            self.is_playing.set(false);
            let _ =
                document::eval("window.__saveroSetAudio && window.__saveroSetAudio('', false, 0);");
        }

        // Preserve already-loaded detail & matching season episodes on frame 0 (0ms Logo PNG & Episode Rail!)
        let existing_detail = self
            .detail_modal
            .peek()
            .clone()
            .filter(|d| Some(d.tmdb_id) == item.tmdb_id)
            .or_else(|| {
                self.cinema_watch_detail
                    .peek()
                    .clone()
                    .filter(|d| Some(d.tmdb_id) == item.tmdb_id)
            });
        let target_season = item.season.max(1);
        let seed_episodes: Vec<CinemaEpisodeItem> = if item.media_type != CinemaMediaType::Movie {
            let cur_eps = self.cinema_watch_episodes.peek().clone();
            if cur_eps
                .first()
                .is_some_and(|e| e.season_number == target_season)
                && self
                    .active_playback
                    .peek()
                    .as_ref()
                    .is_some_and(|cur| cur.tmdb_id == item.tmdb_id)
            {
                cur_eps
            } else if let Some(ref d) = existing_detail
                && d.episodes
                    .first()
                    .is_some_and(|e| e.season_number == target_season)
            {
                d.episodes.clone()
            } else {
                Vec::new()
            }
        } else {
            Vec::new()
        };
        let seed_related = if existing_detail.is_some() {
            let dr = self.detail_related.peek().clone();
            if !dr.is_empty() {
                dr
            } else {
                self.cinema_watch_related.peek().clone()
            }
        } else {
            Vec::new()
        };

        self.active_provider.set(provider);
        self.cinema_pip_mode.set(false);
        self.cinema_fullscreen.set(false);
        self.cinema_is_paused.set(false);
        self.cinema_buffering.set(false);
        self.cinema_provider_has_sub
            .set(provider.has_builtin_subtitles());
        self.cinema_sub_offset_sec.set(saved_offset);
        self.cinema_sub_scale.set(1.0);
        self.cinema_auto_sync_locked.set(cached_offset.is_some());
        self.cinema_ai_sync_pct
            .set(if cached_offset.is_some() { 100 } else { 0 });
        self.cinema_ai_sync_mismatch.set(false);
        self.cinema_ai_sync_transcript.set(String::new());
        self.cinema_sub_translating.set(false);
        self.cinema_auto_sync_status.set(match cached_offset {
            Some(off) if off.abs() < 0.04 => "Sinkron Audio".to_owned(),
            Some(off) => format!("Sinkron ({off:+.2}s)"),
            None => String::new(),
        });
        self.cinema_ai_sync_busy.set(false);
        self.cinema_ai_sync_attempts.set(0);
        self.cinema_ai_sync_cooldown_until_ms.set(0);
        self.cinema_captured_vtt_cues.set(Vec::new());
        self.cinema_captured_vtt_url.set(None);
        self.cinema_hls_source.set(None);
        self.cinema_hls_playlist_cache.set(None);
        self.cinema_hls_failed.set(false);
        let safe_start = if item.start_at_seconds.is_finite() && item.start_at_seconds > 0.0 {
            item.start_at_seconds
        } else {
            0.0
        };
        self.cinema_watch_season.set(target_season);
        self.cinema_current_sec.set(safe_start);
        self.cinema_duration_sec.set(safe_start.max(60.0));
        self.cinema_buffered_sec.set(safe_start);
        self.cinema_bridge_ready.set(false);
        self.cinema_frame_ready.set(false);
        self.cinema_needs_user_play.set(false);
        self.cinema_provider_blocked.set(false);
        self.cinema_prev_pos_before_switch.set(None);
        self.cinema_skip_segments.set(MediaSkipSegments::default());
        self.cinema_playback_rate.set(1.0);
        self.cinema_fit_cover.set(false);
        self.cinema_native_chrome.set(false);
        self.cinema_native_subs.set(Vec::new());
        self.cinema_audio_tracks.set(Vec::new());
        self.cinema_watch_detail.set(existing_detail);
        self.cinema_watch_collection.set(Vec::new());
        let eps_loading = item.media_type != CinemaMediaType::Movie && seed_episodes.is_empty();
        self.cinema_watch_episodes.set(seed_episodes);
        self.cinema_watch_episodes_loading.set(eps_loading);
        self.cinema_watch_related.set(seed_related);
        self.cinema_watch_comments.set(Vec::new());
        self.cinema_danmaku_rows.set(Vec::new());
        self.external_subs.set(Vec::new());
        self.active_sub_cues.set(Vec::new());
        self.selected_sub_id.set(None);
        self.cinema_portal_closing.set(false);
        self.cinema_portal.set(None);
        self.detail_modal.set(None);
        self.cinema_search_open.set(false);
        self.cinema_entity_stack.write().clear();
        self.active_tab.set(DesktopTab::Cinema);
        self.active_playback.set(Some(item.clone()));
        let next_pb_gen = self.cinema_playback_gen.peek().wrapping_add(1).max(1);
        self.cinema_playback_gen.set(next_pb_gen);
        if record_history {
            self.push_nav(AppNavEntry::CinemaWatch(item.clone()));
        }

        let _ = document::eval(&format!(
            "window.__saveroResetCinemaPos && window.__saveroResetCinemaPos({:.2});\
             window.__saveroFlipPlay && window.__saveroFlipPlay('.cw-player-box', 480);",
            item.start_at_seconds
        ));

        // Watch Together real-time broadcast (synchronous over RealtimeHandle — survives any unmount!)
        if broadcast_if_together
            && let (Some(prof), Some(sid), Some(rt)) = (
                (self.profile)(),
                (self.watch_together_session_id)(),
                (self.realtime_handle)(),
            )
        {
            let pkt = WatchTogetherPacket {
                session_id: sid,
                action: "open".to_owned(),
                media_type: item.media_type.as_str().to_owned(),
                external_id: item.external_id(),
                tmdb_id: item.tmdb_id,
                imdb_id: item.imdb_id,
                mal_id: item.mal_id,
                title: item.title,
                poster_path: item.poster_path,
                season: item.season,
                episode: item.episode,
                provider_id: provider.as_str().to_owned(),
                position_sec: item.start_at_seconds,
                anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                is_playing: true,
                reaction_emoji: None,
                updated_by: prof.as_str().to_owned(),
                sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
            };
            if let Ok(val) = serde_json::to_value(pkt) {
                rt.send_broadcast("cinema_watch_sync", val);
            }
        }
    }
}

pub fn mood_to_slug(raw: &str) -> &'static str {
    match raw.trim().to_ascii_lowercase().as_str() {
        "rindu" | "gemas-sayang" => "gemas-sayang",
        "tenang" | "serius" => "serius",
        "semangat" => "semangat",
        "lelah" | "mengantuk" => "mengantuk",
        "sedih" => "sedih",
        _ => "bahagia",
    }
}
