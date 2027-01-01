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
use savero_core::media_segments::{ActiveSkipPrompt, MediaSegmentKind, MediaSkipSegments};
use savero_core::models::{
    AuthSession, CINEMA_PLATFORMS, CallSessionRecord, ChatMessageRecord, ChatRichCard,
    ChatThreadKind, CinemaAnimeFillerData, CinemaCardArtwork, CinemaCardMovie, CinemaCatalogItem,
    CinemaCommentRow, CinemaCriticReviews, CinemaDanmakuRow, CinemaDiscoverFilters,
    CinemaEpisodeItem, CinemaMediaType, CinemaPlaybackItem, CinemaSubtitleSyncRecord,
    CinemaTheatricalEntry, CinemaTitleDetail, CinemaWatchPresencePacket, CinemaWatchProgressRow,
    CinemaWatchSessionRow, CoupleMusicTrackRow, CoupleProfile, CoupleReminderItem,
    CoupleStreakSummary, CycleRecord, DailyCheckin, DailyHeartProgressRow, DesktopTab,
    EmbedProviderId, GalleryMemoryItem, ListenTogetherPacket, LiveChatAnchor, LiveChatAuthorFilter,
    LiveChatDisplayMode, LiveChatHistoryScope, MusicListeningStateRow, MusicPlayHistoryRow,
    MusicPlayerSkin, MusicPlaylistRow, MusicTrack, PlayerPictureAudioConfig, ProviderHealth,
    StreakRestoreRecord, SyncedLyricsResult, UpdateManifest, WatchTogetherPacket, WishlistPlace,
    WorkShiftRecord, compute_couple_streak, compute_watch_party_target_sec, format_mm_ss,
    should_seek_watch_party_drift, video_to_canonical_sec,
};
use savero_core::recommendation::CinemaMoodPreset;
use savero_core::seasonal::{SeasonalThemeKind, detect_active_season};
use savero_core::subtitles::{
    CinemaExternalSubtitleTrack, CinemaSubtitleCue, SUBTITLE_OFFSET_MAX_SEC,
    auto_sync_full_timelines, compute_subtitle_fingerprint, normalize_non_overlapping_cues,
    offset_for_heard_cue,
};
use std::collections::HashMap;

pub type CwEpisodeStillsMap = HashMap<(i64, i32, i32), (String, Option<String>)>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CinemaPortalMode {
    HoverStep2,
    PreviewModal,
}

#[derive(Clone, Debug, PartialEq)]
pub struct CinemaPortalState {
    pub item: CinemaCatalogItem,
    pub rail_id: String,
    pub mode: CinemaPortalMode,
    pub card_left: f64,
    pub card_top: f64,
    pub card_width: f64,
    pub card_height: f64,
    pub viewport_w: f64,
    pub viewport_h: f64,
    pub trailer_muted: bool,
    pub hover_generation: u64,
    pub bloom_toggle: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct CamWarningPrompt {
    pub item: CinemaPlaybackItem,
    pub broadcast_if_together: bool,
    pub theatrical_title: String,
    pub quality_label: String,
    pub tix_url: Option<String>,
    pub release_date_id: Option<String>,
    pub is_in_theaters_id: bool,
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
    CinemaDiscover(CinemaDiscoverFilters),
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
    pub boot_stage_label: Signal<String>,
    pub boot_progress_pct: Signal<u8>,
    pub startup_intro_replay_tok: Signal<u64>,
    pub session: Signal<Option<AuthSession>>,
    pub profile: Signal<Option<CoupleProfile>>,
    pub needs_profile_claim: Signal<bool>,
    pub active_tab: Signal<DesktopTab>,
    pub chat_drawer_open: Signal<bool>,
    pub chat_drawer_expanded: Signal<bool>,
    pub settings_open: Signal<bool>,
    pub streak_modal_open: Signal<bool>,
    pub bioskop_modal_movie: Signal<Option<CinemaCardMovie>>,
    pub shift_modal_open: Signal<bool>,
    pub cinema_search_open: Signal<bool>,
    pub cinema_mylist_open: Signal<bool>,
    pub cinema_discover_open: Signal<bool>,
    pub cinema_discover_filters: Signal<CinemaDiscoverFilters>,
    pub cinema_discover_items: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_discover_page: Signal<u32>,
    pub cinema_discover_total_pages: Signal<u32>,
    pub cinema_discover_total_results: Signal<u64>,
    pub cinema_discover_loading: Signal<bool>,
    pub cinema_discover_selected: Signal<Option<CinemaCatalogItem>>,
    pub cinema_discover_selected_detail: Signal<Option<CinemaTitleDetail>>,
    pub cinema_discover_req_seq: Signal<u64>,
    pub critic_reviews_cache: Signal<HashMap<String, CinemaCriticReviews>>,
    pub critic_reviews_loading: Signal<Option<String>>,
    pub anime_filler_cache: Signal<HashMap<i64, CinemaAnimeFillerData>>,
    pub anime_filler_loading: Signal<Option<i64>>,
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
    pub recently_added_movies: Signal<Vec<CinemaCatalogItem>>,
    pub recently_added_series: Signal<Vec<CinemaCatalogItem>>,
    pub theatrical_id_map: Signal<HashMap<i64, CinemaTheatricalEntry>>,
    pub cam_warning_modal: Signal<Option<CamWarningPrompt>>,
    pub continue_watching: Signal<Vec<CinemaWatchProgressRow>>,
    pub my_list: Signal<Vec<CinemaCatalogItem>>,
    pub latest_comments: Signal<Vec<CinemaCommentRow>>,
    pub selected_platform_id: Signal<Option<String>>,
    pub platform_items: Signal<Vec<CinemaCatalogItem>>,
    pub platform_catalog_cache: Signal<HashMap<String, Vec<CinemaCatalogItem>>>,
    pub platform_loading: Signal<bool>,
    pub platform_req_seq: Signal<u64>,
    pub platform_media_filter: Signal<Option<CinemaMediaType>>,
    pub cinema_selected_mood: Signal<Option<CinemaMoodPreset>>,
    pub cinema_mood_items: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_mood_loading: Signal<bool>,
    pub cinema_mood_loaded_for: Signal<Option<CinemaMoodPreset>>,
    pub cinema_because_title: Signal<Option<String>>,
    pub cinema_because_source: Signal<Option<(CinemaMediaType, i64)>>,
    pub cinema_because_items: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_rail_pages: Signal<HashMap<String, u32>>,
    pub cinema_rail_loading: Signal<HashMap<String, bool>>,
    pub cinema_rail_exhausted: Signal<HashMap<String, bool>>,
    pub cinema_rail_visible_limits: Signal<HashMap<String, usize>>,
    pub card_artworks: Signal<HashMap<(CinemaMediaType, i64), CinemaCardArtwork>>,
    pub cw_episode_stills: Signal<CwEpisodeStillsMap>,
    pub provider_health: Signal<Vec<ProviderHealth>>,
    pub active_season: Signal<SeasonalThemeKind>,
    pub seasonal_items: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_portal: Signal<Option<CinemaPortalState>>,
    pub cinema_portal_gen: Signal<u64>,
    pub cinema_portal_closing: Signal<bool>,
    pub cinema_portal_cooldown: Signal<Option<(CinemaMediaType, i64, i64)>>,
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
    pub cinema_live_chat_enabled: Signal<bool>,
    pub cinema_live_chat_anchor: Signal<LiveChatAnchor>,
    pub cinema_live_chat_mode: Signal<LiveChatDisplayMode>,
    pub cinema_live_chat_scope: Signal<LiveChatHistoryScope>,
    pub cinema_live_chat_session_start_iso: Signal<String>,
    pub cinema_live_chat_color_seed: Signal<u64>,
    pub cinema_live_chat_reply_target: Signal<Option<CinemaDanmakuRow>>,
    pub cinema_live_chat_quick_open: Signal<bool>,
    pub cinema_live_chat_focus_tok: Signal<u64>,
    pub cinema_current_sec: Signal<f64>,
    pub cinema_duration_sec: Signal<f64>,
    pub cinema_buffered_sec: Signal<f64>,
    pub cinema_video_height: Signal<u32>,
    pub cinema_available_qualities: Signal<Vec<u32>>,
    pub cinema_bridge_ready: Signal<bool>,
    pub cinema_frame_ready: Signal<bool>,
    pub cinema_needs_user_play: Signal<bool>,
    pub cinema_provider_blocked: Signal<bool>,
    pub cinema_active_slot: Signal<u8>,
    pub cinema_preload_item: Signal<Option<CinemaPlaybackItem>>,
    pub cinema_preload_ready: Signal<bool>,
    pub cinema_outgoing_slot: Signal<Option<(u8, CinemaPlaybackItem)>>,
    pub cinema_prev_pos_before_switch: Signal<Option<f64>>,
    pub cinema_skip_segments: Signal<MediaSkipSegments>,
    pub cinema_skipped_segments: Signal<Vec<(MediaSegmentKind, i64)>>,
    pub cinema_skip_seek_guard_until_ms: Signal<i64>,
    pub cinema_consecutive_binge_eps: Signal<u8>,
    pub cinema_volume: Signal<f64>,
    pub cinema_muted: Signal<bool>,
    pub cinema_playback_rate: Signal<f64>,
    pub cinema_fit_cover: Signal<bool>,
    pub cinema_picture_audio: Signal<PlayerPictureAudioConfig>,
    pub cinema_audio_dsp_supported: Signal<bool>,
    pub cinema_native_chrome: Signal<bool>,
    pub cinema_native_subs: Signal<Vec<NativeSubtitleTrack>>,
    pub cinema_audio_tracks: Signal<Vec<NativeAudioTrack>>,
    pub cinema_provider_has_sub: Signal<bool>,
    pub cinema_sub_offset_sec: Signal<f64>,
    pub cinema_sub_scale: Signal<f64>,
    pub cinema_cloud_sub_sync: Signal<Option<CinemaSubtitleSyncRecord>>,
    pub cinema_sub_sync_save_gen: Signal<u64>,
    pub cinema_last_locked_cues: Signal<Option<(EmbedProviderId, Vec<CinemaSubtitleCue>)>>,
    pub cinema_auto_sync_locked: Signal<bool>,
    pub cinema_auto_sync_status: Signal<String>,
    pub cinema_ai_sync_busy: Signal<bool>,
    pub cinema_ai_sync_queued: Signal<bool>,
    pub cinema_ai_sync_pct: Signal<u8>,
    pub cinema_ai_sync_lang: Signal<Option<String>>,
    pub cinema_ai_sync_done_banner: Signal<bool>,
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
    pub cinema_break_check_inflight_key: Signal<String>,
    pub external_subs: Signal<Vec<CinemaExternalSubtitleTrack>>,
    pub active_sub_cues: Signal<Vec<CinemaSubtitleCue>>,
    pub cinema_raw_sub_cues: Signal<Vec<CinemaSubtitleCue>>,
    pub selected_sub_id: Signal<Option<String>>,
    pub secondary_sub_id: Signal<Option<String>>,
    pub secondary_sub_label: Signal<Option<String>>,
    pub secondary_sub_cues: Signal<Vec<CinemaSubtitleCue>>,
    pub secondary_sub_offset_sec: Signal<f64>,
    pub secondary_sub_scale: Signal<f64>,
    pub watch_together_session_id: Signal<Option<String>>,
    pub watch_together_partner_presence: Signal<Option<CinemaWatchPresencePacket>>,
    pub watch_together_partner_buffering: Signal<Option<String>>,
    pub watch_together_paused_by_partner_buffer: Signal<bool>,
    pub watch_together_local_buffering_sent: Signal<bool>,
    pub watch_together_remote_guard_until_ms: Signal<i64>,
    pub watch_together_rtt_ms: Signal<Option<f64>>,
    pub watch_together_invite_banner: Signal<Option<WatchTogetherPacket>>,

    // Us & Agenda (Kita Hub Parity)
    pub anniversary_date: Signal<String>,
    pub my_mood: Signal<String>,
    pub daily_checkins: Signal<Vec<DailyCheckin>>,
    pub daily_heart_history: Signal<Vec<DailyHeartProgressRow>>,
    pub streak_restores: Signal<Vec<StreakRestoreRecord>>,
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
    pub toast_seq: Signal<u64>,
}

impl AppState {
    pub fn init(config: AppConfig, local_port: u16, ytm: YouTubeMusicClient) -> Self {
        let prefs = storage::load_preferences();
        let default_provider = prefs.preferred_provider;
        let initial_lc_enabled = prefs.live_chat_enabled;
        let initial_lc_anchor = prefs.live_chat_anchor;
        let initial_lc_mode = prefs.live_chat_mode;
        let danmaku_on = initial_lc_enabled && initial_lc_anchor.is_floating();
        let initial_color_seed = (uuid::Uuid::new_v4().as_u128() as u64).max(1);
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
        let initial_artworks = storage::load_card_artworks_cache();
        let initial_cw_stills = storage::load_cw_episode_stills_cache();
        let initial_critic_cache = storage::load_critic_reviews_disk_cache();
        let initial_filler_cache = storage::load_anime_filler_disk_cache();
        let initial_picture_audio = prefs.picture_audio_default;
        // Instant Stale-While-Revalidate (<50ms warm boot): pre-seed Cinema Home rails from local
        // disk snapshot (skipped during `SAVERO_UI_PREVIEW` debug audits) so returning launches
        // paint Hero + Titled Backdrops on frame 1 with ZERO skeleton wait!
        let is_preview_mode = std::env::var("SAVERO_UI_PREVIEW")
            .ok()
            .is_some_and(|v| !v.trim().is_empty());
        let mut swr_home = if is_preview_mode {
            storage::CinemaHomeDiskCache::default()
        } else {
            storage::load_cinema_home_cache().unwrap_or_default()
        };
        if !initial_artworks.is_empty() {
            stamp_enriched_artworks(&mut swr_home.trending_movies, &initial_artworks);
            stamp_enriched_artworks(&mut swr_home.trending_tv, &initial_artworks);
            stamp_enriched_artworks(&mut swr_home.popular_anime, &initial_artworks);
            stamp_enriched_artworks(&mut swr_home.my_list, &initial_artworks);
            stamp_enriched_artworks(&mut swr_home.seasonal_items, &initial_artworks);
            for items in swr_home.platform_catalogs.values_mut() {
                stamp_enriched_artworks(items, &initial_artworks);
            }
        }
        let mut swr_platform_cache: HashMap<String, Vec<CinemaCatalogItem>> = HashMap::new();
        for (pid, items) in swr_home.platform_catalogs {
            if !items.is_empty() {
                swr_platform_cache.insert(format!("{pid}:all"), items);
            }
        }
        let swr_platform_items = swr_platform_cache
            .get(&format!("{default_platform}:all"))
            .cloned()
            .unwrap_or_default();
        let swr_seasonal_items = if initial_season != SeasonalThemeKind::None
            && swr_home.seasonal_id.as_deref() == Some(initial_season.id())
        {
            swr_home.seasonal_items
        } else {
            Vec::new()
        };

        Self {
            config: Signal::new(config),
            local_port: Signal::new(local_port),
            prefs: Signal::new(prefs),
            theme_cloud_synced: Signal::new(false),

            bootstrapping: Signal::new(true),
            boot_stage_label: Signal::new("Memeriksa sesi privat…".to_owned()),
            boot_progress_pct: Signal::new(18),
            startup_intro_replay_tok: Signal::new(0),
            session: Signal::new(None),
            profile: Signal::new(None),
            needs_profile_claim: Signal::new(false),
            active_tab: Signal::new(DesktopTab::Cinema),
            chat_drawer_open: Signal::new(false),
            chat_drawer_expanded: Signal::new(false),
            settings_open: Signal::new(false),
            streak_modal_open: Signal::new(false),
            bioskop_modal_movie: Signal::new(None),
            shift_modal_open: Signal::new(false),
            cinema_search_open: Signal::new(false),
            cinema_mylist_open: Signal::new(false),
            cinema_discover_open: Signal::new(false),
            cinema_discover_filters: Signal::new(CinemaDiscoverFilters::default()),
            cinema_discover_items: Signal::new(Vec::new()),
            cinema_discover_page: Signal::new(1),
            cinema_discover_total_pages: Signal::new(1),
            cinema_discover_total_results: Signal::new(0),
            cinema_discover_loading: Signal::new(false),
            cinema_discover_selected: Signal::new(None),
            cinema_discover_selected_detail: Signal::new(None),
            cinema_discover_req_seq: Signal::new(0),
            critic_reviews_cache: Signal::new(initial_critic_cache),
            critic_reviews_loading: Signal::new(None),
            anime_filler_cache: Signal::new(initial_filler_cache),
            anime_filler_loading: Signal::new(None),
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

            trending_movies: Signal::new(swr_home.trending_movies),
            trending_tv: Signal::new(swr_home.trending_tv),
            popular_anime: Signal::new(swr_home.popular_anime),
            recently_added_movies: Signal::new(swr_home.recently_added_movies),
            recently_added_series: Signal::new(swr_home.recently_added_series),
            theatrical_id_map: Signal::new(
                swr_home
                    .theatrical_id
                    .into_iter()
                    .map(|e| (e.tmdb_id, e))
                    .collect(),
            ),
            cam_warning_modal: Signal::new(None),
            continue_watching: Signal::new(swr_home.continue_watching),
            my_list: Signal::new(swr_home.my_list),
            latest_comments: Signal::new(Vec::new()),
            selected_platform_id: Signal::new(Some(default_platform)),
            platform_items: Signal::new(swr_platform_items),
            platform_catalog_cache: Signal::new(swr_platform_cache),
            platform_loading: Signal::new(false),
            platform_req_seq: Signal::new(0),
            platform_media_filter: Signal::new(None),
            cinema_selected_mood: Signal::new(None),
            cinema_mood_items: Signal::new(Vec::new()),
            cinema_mood_loading: Signal::new(false),
            cinema_mood_loaded_for: Signal::new(None),
            cinema_because_title: Signal::new(None),
            cinema_because_source: Signal::new(None),
            cinema_because_items: Signal::new(Vec::new()),
            cinema_rail_pages: Signal::new(HashMap::new()),
            cinema_rail_loading: Signal::new(HashMap::new()),
            cinema_rail_exhausted: Signal::new(HashMap::new()),
            cinema_rail_visible_limits: Signal::new(HashMap::new()),
            card_artworks: Signal::new(initial_artworks),
            cw_episode_stills: Signal::new(initial_cw_stills),
            provider_health: Signal::new(Vec::new()),
            active_season: Signal::new(initial_season),
            seasonal_items: Signal::new(swr_seasonal_items),
            cinema_portal: Signal::new(None),
            cinema_portal_gen: Signal::new(0),
            cinema_portal_closing: Signal::new(false),
            cinema_portal_cooldown: Signal::new(None),
            cinema_entity_stack: Signal::new(Vec::new()),

            detail_modal: Signal::new(None),
            detail_related: Signal::new(Vec::new()),
            detail_comments: Signal::new(Vec::new()),

            active_playback: Signal::new(None),
            cinema_playback_gen: Signal::new(0),
            active_provider: Signal::new(default_provider),
            cinema_pip_mode: Signal::new(false),
            cinema_theater_mode: Signal::new(false),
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
            cinema_live_chat_enabled: Signal::new(initial_lc_enabled),
            cinema_live_chat_anchor: Signal::new(initial_lc_anchor),
            cinema_live_chat_mode: Signal::new(initial_lc_mode),
            cinema_live_chat_scope: Signal::new(LiveChatHistoryScope::ReplaySynced),
            cinema_live_chat_session_start_iso: Signal::new(chrono::Utc::now().to_rfc3339()),
            cinema_live_chat_color_seed: Signal::new(initial_color_seed),
            cinema_live_chat_reply_target: Signal::new(None),
            cinema_live_chat_quick_open: Signal::new(false),
            cinema_live_chat_focus_tok: Signal::new(0),
            cinema_current_sec: Signal::new(0.0),
            cinema_duration_sec: Signal::new(0.0),
            cinema_buffered_sec: Signal::new(0.0),
            cinema_video_height: Signal::new(0),
            cinema_available_qualities: Signal::new(Vec::new()),
            cinema_bridge_ready: Signal::new(false),
            cinema_frame_ready: Signal::new(false),
            cinema_needs_user_play: Signal::new(false),
            cinema_provider_blocked: Signal::new(false),
            cinema_active_slot: Signal::new(0),
            cinema_preload_item: Signal::new(None),
            cinema_preload_ready: Signal::new(false),
            cinema_outgoing_slot: Signal::new(None),
            cinema_prev_pos_before_switch: Signal::new(None),
            cinema_skip_segments: Signal::new(MediaSkipSegments::default()),
            cinema_skipped_segments: Signal::new(Vec::new()),
            cinema_skip_seek_guard_until_ms: Signal::new(0),
            cinema_consecutive_binge_eps: Signal::new(0),
            cinema_volume: Signal::new(1.0),
            cinema_muted: Signal::new(false),
            cinema_playback_rate: Signal::new(1.0),
            cinema_fit_cover: Signal::new(false),
            cinema_picture_audio: Signal::new(initial_picture_audio),
            cinema_audio_dsp_supported: Signal::new(true),
            cinema_native_chrome: Signal::new(false),
            cinema_native_subs: Signal::new(Vec::new()),
            cinema_audio_tracks: Signal::new(Vec::new()),
            cinema_provider_has_sub: Signal::new(false),
            cinema_sub_offset_sec: Signal::new(0.0),
            cinema_sub_scale: Signal::new(1.0),
            cinema_cloud_sub_sync: Signal::new(None),
            cinema_sub_sync_save_gen: Signal::new(0),
            cinema_last_locked_cues: Signal::new(None),
            cinema_auto_sync_locked: Signal::new(false),
            cinema_auto_sync_status: Signal::new(String::new()),
            cinema_ai_sync_busy: Signal::new(false),
            cinema_ai_sync_queued: Signal::new(false),
            cinema_ai_sync_pct: Signal::new(0),
            cinema_ai_sync_lang: Signal::new(None),
            cinema_ai_sync_done_banner: Signal::new(false),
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
            cinema_break_check_inflight_key: Signal::new(String::new()),
            external_subs: Signal::new(Vec::new()),
            active_sub_cues: Signal::new(Vec::new()),
            cinema_raw_sub_cues: Signal::new(Vec::new()),
            selected_sub_id: Signal::new(None),
            secondary_sub_id: Signal::new(None),
            secondary_sub_label: Signal::new(None),
            secondary_sub_cues: Signal::new(Vec::new()),
            secondary_sub_offset_sec: Signal::new(0.0),
            secondary_sub_scale: Signal::new(1.0),
            watch_together_session_id: Signal::new(None),
            watch_together_partner_presence: Signal::new(None),
            watch_together_partner_buffering: Signal::new(None),
            watch_together_paused_by_partner_buffer: Signal::new(false),
            watch_together_local_buffering_sent: Signal::new(false),
            watch_together_remote_guard_until_ms: Signal::new(0),
            watch_together_rtt_ms: Signal::new(None),
            watch_together_invite_banner: Signal::new(None),

            anniversary_date: Signal::new(initial_anniv),
            my_mood: Signal::new("bahagia".to_owned()),
            daily_checkins: Signal::new(Vec::new()),
            daily_heart_history: Signal::new(Vec::new()),
            streak_restores: Signal::new(Vec::new()),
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
            toast_seq: Signal::new(0),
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

    pub fn yt_trailer_pool_url(&self) -> String {
        let port = (self.local_port)();
        format!("http://127.0.0.1:{port}/yt-trailer-pool")
    }

    /// Current date in `Asia/Jakarta` (UTC+7), matching iOS `CoupleHubStore` & Web `coupleDaily.ts`.
    #[must_use]
    pub fn jakarta_today_ymd() -> String {
        let now = chrono::Utc::now();
        if let Some(jkt) = chrono::FixedOffset::east_opt(7 * 3600) {
            now.with_timezone(&jkt).format("%Y-%m-%d").to_string()
        } else {
            now.format("%Y-%m-%d").to_string()
        }
    }

    /// Computes the real, Supabase-synced couple streak (both check-ins + both 100% hearts + restores).
    #[must_use]
    pub fn couple_streak(&self) -> CoupleStreakSummary {
        let today = Self::jakarta_today_ymd();
        let checkins = self.daily_checkins.read();
        let heart_hist = self.daily_heart_history.read();
        let today_hearts = self.heart_progress.read();
        let restores = self.streak_restores.read();
        compute_couple_streak(&today, &checkins, &heart_hist, &today_hearts, &restores)
    }

    /// Safely opens an `https://` or `http://` link in the user's default browser without shell expansion.
    pub fn open_external_url(url: &str) {
        let trimmed = url.trim();
        if !(trimmed.starts_with("https://") || trimmed.starts_with("http://")) {
            return;
        }
        #[cfg(target_os = "windows")]
        {
            let _ = std::process::Command::new("rundll32.exe")
                .args(["url.dll,FileProtocolHandler", trimmed])
                .spawn();
        }
        #[cfg(not(target_os = "windows"))]
        {
            let _ = std::process::Command::new("xdg-open").arg(trimmed).spawn();
        }
    }

    /// Atomically switches streaming provider AND resets JS bridge telemetry (`window.__saveroResetCinemaPos`)
    /// so stale `frameReady=true` from the previous provider NEVER dismisses the loading curtain onto a black iframe!
    pub fn switch_cinema_provider(mut self, next: EmbedProviderId, preserve_pos: bool) {
        let cur_p = *self.cinema_current_sec.peek();
        let prev_pb = self.active_playback.peek().clone();
        let resume_at = if preserve_pos && cur_p > 2.0 {
            self.cinema_prev_pos_before_switch.set(Some(cur_p));
            // Also propagate exact timestamp into `active_playback.start_at_seconds` so providers
            // that honor URL `startAt` (VidFast/VidCore/VidSrc) begin directly at the same second!
            if let Some(mut pb) = prev_pb {
                pb.start_at_seconds = cur_p;
                self.active_playback.set(Some(pb));
            }
            cur_p
        } else {
            self.cinema_prev_pos_before_switch.set(None);
            if let Some(mut pb) = prev_pb {
                pb.start_at_seconds = 0.0;
                self.active_playback.set(Some(pb));
            }
            0.0
        };
        let active_slot = *self.cinema_active_slot.peek();
        let has_ext = self.selected_sub_id.peek().is_some();
        self.active_provider.set(next);
        self.cinema_preload_item.set(None);
        self.cinema_preload_ready.set(false);
        self.cinema_outgoing_slot.set(None);
        self.cinema_bridge_ready.set(false);
        self.cinema_frame_ready.set(false);
        self.cinema_needs_user_play.set(false);
        self.cinema_provider_blocked.set(false);
        self.cinema_buffering.set(false);
        self.cinema_video_height.set(0);
        self.cinema_available_qualities.set(Vec::new());
        self.cinema_native_chrome.set(false);
        self.cinema_native_subs.set(Vec::new());
        self.cinema_audio_tracks.set(Vec::new());
        self.cinema_provider_has_sub
            .set(next.has_builtin_subtitles());
        self.cinema_captured_vtt_cues.set(Vec::new());
        self.cinema_captured_vtt_url.set(None);
        self.cinema_hls_source.set(None);
        self.cinema_hls_playlist_cache.set(None);
        self.cinema_hls_failed.set(false);
        self.cinema_break_check_inflight_key.set(String::new());
        let _ = document::eval(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('clearHlsCache');",
        );
        // Restore unbaked cues if previous server had baked piecewise offsets so new server aligns fresh!
        let raw_before_switch = self.cinema_raw_sub_cues.peek().clone();
        if !raw_before_switch.is_empty() && self.selected_sub_id.peek().is_some() {
            self.active_sub_cues.set(raw_before_switch);
        }
        // NEVER blindly carry provider A's offset/lock onto provider B! Reset cleanly so
        // CinemaPlayerWorkspaceView checks Cloud `(ep, next)` + Smart Auto-AI Gate fresh.
        self.cinema_cloud_sub_sync.set(None);
        self.cinema_sub_offset_sec.set(0.0);
        self.cinema_sub_scale.set(1.0);
        self.secondary_sub_offset_sec.set(0.0);
        self.secondary_sub_scale.set(1.0);
        self.cinema_audio_dsp_supported.set(true);
        self.cinema_auto_sync_locked.set(false);
        self.cinema_ai_sync_busy.set(false);
        self.cinema_ai_sync_queued.set(false);
        self.cinema_ai_sync_pct.set(0);
        self.cinema_ai_sync_lang.set(None);
        self.cinema_ai_sync_done_banner.set(false);
        self.cinema_ai_sync_attempts.set(0);
        self.cinema_ai_sync_cooldown_until_ms.set(0);
        self.cinema_auto_sync_status.set(String::new());
        let next_gen = self.cinema_playback_gen.peek().wrapping_add(1).max(1);
        self.cinema_playback_gen.set(next_gen);
        let ext_flag = if has_ext || self.secondary_sub_id.peek().is_some() {
            "true"
        } else {
            "false"
        };
        let pref_q = self.prefs.peek().preferred_quality.clone();
        let _ = document::eval(&format!(
            "window.__saveroResetCinemaPos && window.__saveroResetCinemaPos({resume_at:.2}, {active_slot}, false, {ext_flag}, false, '{pref_q}');"
        ));
        if self.watch_together_session_id.peek().is_some() && !self.watch_party_is_remote_guarded()
        {
            self.broadcast_watch_party_action("switch_provider", None, None);
        }
    }

    pub fn dismiss_music_bar(mut self) {
        self.is_playing.set(false);
        self.current_track.set(None);
        self.music_bar_dismissed.set(true);
        let _ = document::eval("window.__saveroSetAudio && window.__saveroSetAudio('', false, 0);");
    }

    pub fn show_toast(mut self, msg: impl Into<String>) {
        let text = msg.into();
        let next_seq = self.toast_seq.peek().wrapping_add(1).max(1);
        self.toast_seq.set(next_seq);
        self.toast.set(Some(text));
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

    pub fn piecewise_sync_cache_key(
        item: &CinemaPlaybackItem,
        provider: EmbedProviderId,
        raw_cues: &[CinemaSubtitleCue],
    ) -> String {
        format!(
            "{}:{}",
            Self::subtitle_offset_key(item, provider),
            compute_subtitle_fingerprint(raw_cues)
        )
    }

    pub fn set_cinema_sub_offset(mut self, offset_sec: f64) {
        let clamped = if offset_sec.is_finite() {
            offset_sec.clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC)
        } else {
            0.0
        };
        let rounded = (clamped * 1000.0).round() / 1000.0;
        let clean = if rounded.abs() < 0.0005 { 0.0 } else { rounded };
        self.cinema_sub_offset_sec.set(clean);
        if let Some(item) = (self.active_playback)() {
            let key = Self::subtitle_offset_key(&item, (self.active_provider)());
            let mut next = (self.prefs)();
            if clean.abs() < 0.001 {
                next.subtitle_offsets.remove(&key);
            } else {
                next.subtitle_offsets.insert(key, clean);
            }
            self.save_prefs(next);
            self.schedule_cloud_subtitle_sync("manual", 800);
        }
    }

    /// Persists a verified subtitle offset (including exact `0.000s`) locally AND to shared
    /// Supabase `cinema_subtitle_sync` so both Savero & Soffie skip redundant AI calls.
    pub fn save_verified_sub_offset(self, offset_sec: f64, scale: f64) {
        self.save_verified_sub_offset_with_origin(offset_sec, scale, "ai");
    }

    pub fn save_verified_sub_offset_with_origin(
        mut self,
        offset_sec: f64,
        scale: f64,
        origin: &'static str,
    ) {
        let clamped = if offset_sec.is_finite() {
            offset_sec.clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC)
        } else {
            0.0
        };
        let rounded = (clamped * 1000.0).round() / 1000.0;
        let clean = if rounded.abs() < 0.0005 { 0.0 } else { rounded };
        let safe_scale = if scale.is_finite() && (0.85..=1.15).contains(&scale) {
            scale
        } else {
            1.0
        };
        self.cinema_sub_offset_sec.set(clean);
        self.cinema_sub_scale.set(safe_scale);
        let active_cues = self.active_sub_cues.peek().clone();
        if !active_cues.is_empty() {
            let prov = *self.active_provider.peek();
            self.cinema_last_locked_cues.set(Some((prov, active_cues)));
        }
        if let Some(item) = (self.active_playback)() {
            let key = Self::subtitle_offset_key(&item, (self.active_provider)());
            let mut next = (self.prefs)();
            next.subtitle_offsets.insert(key, clean);
            self.save_prefs(next);
            self.schedule_cloud_subtitle_sync(origin, 150);
        }
    }

    /// Builds the canonical shared `CinemaSubtitleSyncRecord` from live player state.
    #[must_use]
    pub fn build_current_subtitle_sync_record(
        &self,
        origin: &str,
    ) -> Option<CinemaSubtitleSyncRecord> {
        let item = self.active_playback.peek().clone()?;
        let provider = *self.active_provider.peek();
        let prof = self.profile.peek().unwrap_or(CoupleProfile::Savero);
        let sel_id = self.selected_sub_id.peek().clone();
        let active_cues = self.active_sub_cues.peek().clone();
        let ext_list = self.external_subs.peek().clone();
        let matched_ext = sel_id
            .as_deref()
            .and_then(|id| ext_list.iter().find(|t| t.id == id));

        let (
            subtitle_mode,
            subtitle_source,
            subtitle_track_id,
            subtitle_url,
            subtitle_label,
            subtitle_lang,
        ) = match sel_id.as_deref() {
            None => (
                "native".to_owned(),
                "provider".to_owned(),
                None,
                None,
                self.cinema_native_subs
                    .peek()
                    .iter()
                    .find(|s| s.showing)
                    .map(|s| s.label.clone()),
                self.prefs.peek().auto_subtitle_lang.clone(),
            ),
            Some("__ai_synced_native__") => (
                "synced_native".to_owned(),
                "provider".to_owned(),
                Some("__ai_synced_native__".to_owned()),
                self.cinema_captured_vtt_url.peek().clone(),
                Some("Subtitle Bawaan".to_owned()),
                self.prefs.peek().auto_subtitle_lang.clone(),
            ),
            Some(id) => {
                let src = matched_ext
                    .map(|t| {
                        let s = t.source.trim().to_ascii_lowercase();
                        if matches!(
                            s.as_str(),
                            "provider" | "opensubtitles" | "vidfast" | "subsense" | "paired"
                        ) {
                            s
                        } else {
                            "opensubtitles".to_owned()
                        }
                    })
                    .unwrap_or_else(|| {
                        if id.starts_with("__paired_") {
                            "paired".to_owned()
                        } else {
                            "opensubtitles".to_owned()
                        }
                    });
                (
                    "external".to_owned(),
                    src,
                    Some(id.to_owned()),
                    matched_ext.map(|t| t.url.clone()).filter(|u| !u.is_empty()),
                    matched_ext.map(|t| t.label.clone()),
                    matched_ext
                        .map(|t| t.language_code.clone())
                        .filter(|l| !l.is_empty())
                        .unwrap_or_else(|| self.prefs.peek().auto_subtitle_lang.clone()),
                )
            }
        };

        let raw_cues = self.cinema_raw_sub_cues.peek().clone();
        let fingerprint = if !raw_cues.is_empty() {
            compute_subtitle_fingerprint(&raw_cues)
        } else if !active_cues.is_empty() {
            compute_subtitle_fingerprint(&active_cues)
        } else {
            let vtt = self.cinema_captured_vtt_cues.peek();
            if !vtt.is_empty() {
                compute_subtitle_fingerprint(&vtt)
            } else {
                String::new()
            }
        };

        Some(CinemaSubtitleSyncRecord {
            media_type: item.media_type.as_str().to_owned(),
            external_id: item.external_id(),
            season: item.season.max(1),
            episode: item.episode.max(1),
            provider_id: provider.as_str().to_owned(),
            subtitle_mode,
            subtitle_source,
            subtitle_track_id,
            subtitle_url,
            subtitle_label,
            subtitle_lang,
            subtitle_fingerprint: fingerprint,
            offset_sec: (*self.cinema_sub_offset_sec.peek())
                .clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC),
            scale: (*self.cinema_sub_scale.peek()).clamp(0.85, 1.15),
            sync_origin: origin.to_owned(),
            updated_by: prof.as_str().to_owned(),
            updated_at: Some(chrono::Utc::now().to_rfc3339()),
        })
    }

    /// Debounced Last-Write-Wins UPSERT into `public.cinema_subtitle_sync` (0ms UI apply + 800ms cloud write).
    pub fn schedule_cloud_subtitle_sync(mut self, origin: &'static str, debounce_ms: u64) {
        let Some(rec) = self.build_current_subtitle_sync_record(origin) else {
            return;
        };
        self.cinema_cloud_sub_sync.set(Some(rec.clone()));
        let Some(supa) = self.supabase.peek().clone() else {
            return;
        };
        let next_gen = self.cinema_sub_sync_save_gen.peek().wrapping_add(1).max(1);
        self.cinema_sub_sync_save_gen.set(next_gen);
        spawn(async move {
            if debounce_ms > 0 {
                tokio::time::sleep(std::time::Duration::from_millis(debounce_ms)).await;
            }
            if *self.cinema_sub_sync_save_gen.peek() != next_gen {
                return;
            }
            let _ = supa.upsert_cinema_subtitle_sync(&rec).await;
        });
    }

    /// Concurrently hydrates missing episode-specific HD (`w780`) stills AND series/movie
    /// transparent Title Logo PNGs (`card_artworks`) for Continue Watching cards, persisting
    /// to local disk caches so returning launches paint every card instantaneously at 0ms.
    pub fn hydrate_continue_watching_media(mut self, rows: Vec<CinemaWatchProgressRow>) {
        if rows.is_empty() {
            return;
        }
        let tmdb = (self.tmdb)();

        let mut missing_stills: Vec<(i64, i32, i32)> = Vec::new();
        let mut missing_art_items: Vec<CinemaCatalogItem> = Vec::new();
        {
            let stills_cache = self.cw_episode_stills.peek();
            let art_cache = self.card_artworks.peek();
            for row in rows.iter().take(18) {
                let Some(tid) = row.tmdb_id.filter(|&id| id > 0) else {
                    continue;
                };
                let mt = CinemaMediaType::from_db(&row.media_type);
                if mt != CinemaMediaType::Movie {
                    let key = (tid, row.season.max(1), row.episode.max(1));
                    if !stills_cache.contains_key(&key) && !missing_stills.contains(&key) {
                        missing_stills.push(key);
                    }
                }
                let has_logo = art_cache
                    .get(&(mt, tid))
                    .or_else(|| match mt {
                        CinemaMediaType::Anime => art_cache.get(&(CinemaMediaType::Tv, tid)),
                        CinemaMediaType::Tv => art_cache.get(&(CinemaMediaType::Anime, tid)),
                        CinemaMediaType::Movie => None,
                    })
                    .and_then(|a| a.logo_url.as_ref())
                    .is_some();
                if !has_logo
                    && !missing_art_items
                        .iter()
                        .any(|x| x.tmdb_id == tid && x.media_type == mt)
                {
                    missing_art_items.push(CinemaCatalogItem {
                        tmdb_id: tid,
                        media_type: mt,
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
                        quality_label: None,
                        latest_season: None,
                        latest_episode: None,
                    });
                }
            }
        }

        if missing_stills.is_empty() && missing_art_items.is_empty() {
            return;
        }

        spawn(async move {
            let (stills_fetched, art_fetched) = tokio::join!(
                tmdb.fetch_episode_stills_batch(&missing_stills),
                async {
                    if missing_art_items.is_empty() {
                        HashMap::new()
                    } else {
                        tmdb.enrich_catalog_artworks_budgeted(&missing_art_items, 16, 3600)
                            .await
                    }
                }
            );
            if !stills_fetched.is_empty() {
                let mut merged = self.cw_episode_stills.peek().clone();
                merged.extend(stills_fetched);
                storage::save_cw_episode_stills_cache(&merged);
                self.cw_episode_stills.set(merged);
            }
            if !art_fetched.is_empty() {
                let mut merged_art = self.card_artworks.peek().clone();
                merged_art.extend(art_fetched);
                self.card_artworks.set(merged_art);
            }
        });
    }

    /// Updates `continue_watching` inside the local SWR home snapshot on disk so deleted
    /// history items never ghost-reappear on next launch before Supabase refresh arrives.
    fn sync_cw_to_home_disk_cache(&self, rows: &[CinemaWatchProgressRow]) {
        if let Some(mut snap) = storage::load_cinema_home_cache() {
            snap.continue_watching = rows.to_vec();
            storage::save_cinema_home_cache(&snap);
        }
    }

    /// Removes a single item from the Continue Watching history with 0ms optimistic UI
    /// update, SWR disk cache sync, and safe rollback if the remote delete fails.
    pub fn remove_continue_watching_item(mut self, id: String, title: String) {
        let Some(supa) = (self.supabase)() else {
            return;
        };
        let prev_rows = self.continue_watching.peek().clone();
        let next_rows: Vec<CinemaWatchProgressRow> = prev_rows
            .iter()
            .filter(|r| r.id != id)
            .cloned()
            .collect();
        if next_rows.len() == prev_rows.len() {
            return;
        }
        self.continue_watching.set(next_rows.clone());
        self.sync_cw_to_home_disk_cache(&next_rows);
        self.show_toast(format!("Dihapus dari riwayat: {title}"));

        spawn(async move {
            if supa.delete_cinema_watch_progress_item(&id).await.is_err() {
                self.continue_watching.set(prev_rows.clone());
                self.sync_cw_to_home_disk_cache(&prev_rows);
                self.show_toast("Gagal menghapus item riwayat, coba lagi");
            }
        });
    }

    /// Clears all Continue Watching rows for the active profile and persists cleanly to SWR cache.
    pub fn clear_continue_watching_history(mut self) {
        let (Some(supa), Some(me)) = ((self.supabase)(), (self.profile)()) else {
            return;
        };
        let prev_rows = self.continue_watching.peek().clone();
        let remaining: Vec<CinemaWatchProgressRow> = prev_rows
            .iter()
            .filter(|r| !r.profile.eq_ignore_ascii_case(me.as_str()))
            .cloned()
            .collect();
        self.continue_watching.set(remaining.clone());
        self.sync_cw_to_home_disk_cache(&remaining);

        spawn(async move {
            match supa.clear_cinema_watch_progress(me).await {
                Ok(()) => {
                    if let Ok(rows) = supa.load_cinema_watch_progress(40).await {
                        self.continue_watching.set(rows.clone());
                        self.sync_cw_to_home_disk_cache(&rows);
                    }
                    self.show_toast("Riwayat tontonan kamu dibersihkan");
                }
                Err(_) => {
                    self.continue_watching.set(prev_rows.clone());
                    self.sync_cw_to_home_disk_cache(&prev_rows);
                    self.show_toast("Gagal membersihkan riwayat, coba lagi");
                }
            }
        });
    }

    /// Evaluates whether playing `item` should first display the Indonesian Theatrical / CAM Guard dialog.
    #[must_use]
    pub fn check_cam_warning_for(&self, item: &CinemaPlaybackItem) -> Option<CamWarningPrompt> {
        if item.media_type != CinemaMediaType::Movie {
            return None;
        }
        let tid = item.tmdb_id.filter(|&id| id > 0)?;

        if let Some(entry) = self.theatrical_id_map.peek().get(&tid).cloned()
            && (entry.likely_cam || entry.quality_label.trim().eq_ignore_ascii_case("cam"))
        {
            return Some(CamWarningPrompt {
                item: item.clone(),
                broadcast_if_together: false,
                theatrical_title: entry.title.clone(),
                quality_label: if entry.quality_label.trim().is_empty() {
                    "Kemungkinan CAM".to_owned()
                } else {
                    entry.quality_label.clone()
                },
                tix_url: Some(entry.effective_tix_url()),
                release_date_id: entry.release_date_id.clone(),
                is_in_theaters_id: true,
            });
        }

        if let Some(recent) = self
            .recently_added_movies
            .peek()
            .iter()
            .find(|m| m.tmdb_id == tid && m.is_explicit_cam())
        {
            return Some(CamWarningPrompt {
                item: item.clone(),
                broadcast_if_together: false,
                theatrical_title: recent.title.clone(),
                quality_label: "CAM".to_owned(),
                tix_url: Some(CinemaTheatricalEntry::TIX_SEMARANG_HOME.to_owned()),
                release_date_id: None,
                is_in_theaters_id: false,
            });
        }

        let detail_cam = self
            .detail_modal
            .peek()
            .as_ref()
            .filter(|d| d.tmdb_id == tid && d.likely_cam)
            .cloned()
            .or_else(|| {
                self.cinema_watch_detail
                    .peek()
                    .as_ref()
                    .filter(|d| d.tmdb_id == tid && d.likely_cam)
                    .cloned()
            });
        if let Some(det) = detail_cam {
            return Some(CamWarningPrompt {
                item: item.clone(),
                broadcast_if_together: false,
                theatrical_title: det.title,
                quality_label: det
                    .quality_label
                    .unwrap_or_else(|| "Kemungkinan CAM".to_owned()),
                tix_url: Some(CinemaTheatricalEntry::TIX_SEMARANG_HOME.to_owned()),
                release_date_id: None,
                is_in_theaters_id: true,
            });
        }

        None
    }

    pub fn confirm_open_cinema_player_bypass_cam(
        mut self,
        item: CinemaPlaybackItem,
        broadcast_if_together: bool,
    ) {
        self.cam_warning_modal.set(None);
        self.open_cinema_player_inner(item, broadcast_if_together, true);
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
        if *self.cinema_fullscreen.peek() == enable {
            return;
        }
        let flag = if enable { "true" } else { "false" };
        // Pre-sync JS osFullscreen mirror so telemetry never reverts the in-flight transition!
        let _ = document::eval(&format!(
            "if (window.__saveroCinemaPos) {{ window.__saveroCinemaPos.osFullscreen = {flag}; }}"
        ));
        if enable {
            // Choreographed Enter Fullscreen: expand full-bleed inside window FIRST (zero topbar/sidebar
            // stretch flash!), wait 1–2 frames for Dioxus paint, THEN apply OS borderless fullscreen + GPU settle!
            self.chat_drawer_open.set(false);
            self.settings_open.set(false);
            self.cinema_fullscreen.set(true);
            let _ = document::eval(
                "window.__saveroSetFsPerfMode && window.__saveroSetFsPerfMode(true);",
            );
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(28)).await;
                if *self.cinema_fullscreen.peek() {
                    crate::apply_os_fullscreen(true);
                    let _ = document::eval(
                        "window.__saveroAnimateFullscreenSettle && window.__saveroAnimateFullscreenSettle(true);",
                    );
                }
            });
        } else {
            // Choreographed Exit Fullscreen: restore OS window frame FIRST while player remains
            // cleanly full-bleed (zero cropped top bar flash!), wait 2 frames, THEN glide workspace back in!
            let _ = document::eval(
                "if (document.fullscreenElement && document.exitFullscreen) { document.exitFullscreen().catch(function(){}); }",
            );
            crate::apply_os_fullscreen(false);
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(36)).await;
                self.cinema_fullscreen.set(false);
                let _ = document::eval(
                    "window.__saveroSetFsPerfMode && window.__saveroSetFsPerfMode(false);\
                     window.__saveroAnimateFullscreenSettle && window.__saveroAnimateFullscreenSettle(false);",
                );
            });
        }
    }

    pub fn set_cinema_paused(mut self, paused: bool) {
        self.cinema_is_paused.set(paused);
        let cmd = if paused { "pause" } else { "play" };
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('{cmd}');"
        ));
        if !paused {
            self.watch_together_paused_by_partner_buffer.set(false);
        }
        if self.watch_together_session_id.peek().is_some() && !self.watch_party_is_remote_guarded()
        {
            self.broadcast_watch_party_action("sync", None, None);
        }
    }

    pub fn cinema_trigger_play(mut self) {
        self.cinema_is_paused.set(false);
        self.cinema_needs_user_play.set(false);
        let _ =
            document::eval("window.__saveroCinemaCmd && window.__saveroCinemaCmd('triggerPlay');");
    }

    pub fn toggle_cinema_theater_mode(mut self) {
        if *self.cinema_fullscreen.peek() {
            self.cinema_theater_mode.set(true);
            self.set_cinema_fullscreen(false);
            return;
        }
        let next = !*self.cinema_theater_mode.peek();
        let next_flag = if next { "true" } else { "false" };
        // Zero-Race Uniform-Scale GPU FLIP: AWAIT First-rect capture (<2ms IPC) BEFORE mutating
        // `cinema_theater_mode`, then run `expectedTheater`-guarded compositor glide (380ms)!
        spawn(async move {
            let _ = document::eval(
                "return window.__saveroCapturePlayerModeRect ? window.__saveroCapturePlayerModeRect() : false;",
            )
            .await;
            self.cinema_theater_mode.set(next);
            let _ = document::eval(&format!(
                "window.__saveroAnimatePlayerMode && window.__saveroAnimatePlayerMode({next_flag});"
            ));
        });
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
                    self.cinema_discover_open.set(false);
                    self.cinema_entity_stack.write().clear();
                } else if self.active_playback.peek().is_some()
                    && !*self.cinema_pip_mode.peek()
                    && !*self.cinema_is_paused.peek()
                {
                    self.set_cinema_paused(true);
                }
                self.active_tab.set(tab);
            }
            AppNavEntry::CinemaSearch { query } => {
                self.set_cinema_fullscreen(false);
                if self.active_playback.peek().is_some() && !*self.cinema_is_paused.peek() {
                    self.set_cinema_paused(true);
                }
                self.cinema_entity_stack.write().clear();
                self.cinema_discover_open.set(false);
                self.cinema_search_query.set(query);
                self.cinema_search_open.set(true);
                self.active_tab.set(DesktopTab::Cinema);
            }
            AppNavEntry::CinemaDiscover(filters) => {
                self.set_cinema_fullscreen(false);
                if self.active_playback.peek().is_some() && !*self.cinema_is_paused.peek() {
                    self.set_cinema_paused(true);
                }
                self.cinema_entity_stack.write().clear();
                self.cinema_search_open.set(false);
                self.cinema_mylist_open.set(false);
                self.cinema_discover_open.set(true);
                self.active_tab.set(DesktopTab::Cinema);
                self.load_cinema_discover(filters, 1, false);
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
                    self.cinema_discover_open.set(false);
                    self.cinema_entity_stack.write().clear();
                    self.cinema_pip_mode.set(false);
                } else {
                    self.open_cinema_player_inner(item, false, false);
                }
            }
            AppNavEntry::CinemaEntity(route) => {
                self.set_cinema_fullscreen(false);
                if self.active_playback.peek().is_some() && !*self.cinema_is_paused.peek() {
                    self.set_cinema_paused(true);
                }
                self.cinema_search_open.set(false);
                self.cinema_discover_open.set(false);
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

    /// Explicitly returns to Beranda Cinema (closes active player, search, and entity pages).
    pub fn go_cinema_home(mut self) {
        self.close_cinema_portal();
        self.settings_open.set(false);
        self.set_cinema_fullscreen(false);
        self.active_playback.set(None);
        let _ = document::eval(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('clearHlsCache');",
        );
        self.cinema_pip_mode.set(false);
        self.cinema_mylist_open.set(false);
        self.cinema_search_open.set(false);
        self.cinema_discover_open.set(false);
        self.cinema_entity_stack.write().clear();
        self.active_tab.set(DesktopTab::Cinema);
        self.push_nav(AppNavEntry::Tab(DesktopTab::Cinema));
    }

    pub fn navigate_tab(mut self, tab: DesktopTab) {
        self.close_cinema_portal();
        self.settings_open.set(false);
        let prev_tab = *self.active_tab.peek();
        if tab == DesktopTab::Cinema {
            if prev_tab == DesktopTab::Cinema {
                // Clicking "Cinema" while already in Cinema cleanly returns to Beranda Cinema
                if self.active_playback.peek().is_some()
                    || *self.cinema_search_open.peek()
                    || *self.cinema_discover_open.peek()
                    || !self.cinema_entity_stack.peek().is_empty()
                {
                    self.go_cinema_home();
                }
                return;
            }
            // Returning from Musik / Kita / Agenda -> preserve exact Cinema page & live paused video!
            self.active_tab.set(DesktopTab::Cinema);
            if let Some(cur_item) = self.active_playback.peek().clone()
                && !*self.cinema_pip_mode.peek()
                && !*self.cinema_search_open.peek()
                && self.cinema_entity_stack.peek().is_empty()
            {
                self.push_nav(AppNavEntry::CinemaWatch(cur_item));
            } else {
                self.push_nav(AppNavEntry::Tab(DesktopTab::Cinema));
            }
            return;
        }
        // Leaving Cinema -> keep Laman Player mounted & buffered in DOM, smoothly pause if playing!
        if prev_tab == DesktopTab::Cinema {
            self.set_cinema_fullscreen(false);
            if self.active_playback.peek().is_some()
                && !*self.cinema_pip_mode.peek()
                && !*self.cinema_is_paused.peek()
            {
                self.set_cinema_paused(true);
            }
        }
        self.active_tab.set(tab);
        self.push_nav(AppNavEntry::Tab(tab));
    }

    pub fn open_cinema_search(mut self, initial_query: Option<String>) {
        self.close_cinema_portal();
        self.set_cinema_fullscreen(false);
        self.settings_open.set(false);
        if self.active_playback.peek().is_some() && !*self.cinema_is_paused.peek() {
            self.set_cinema_paused(true);
        }
        self.cinema_entity_stack.write().clear();
        self.cinema_discover_open.set(false);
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
        if self.active_playback.peek().is_some() && !*self.cinema_is_paused.peek() {
            self.set_cinema_paused(true);
        }
        self.cinema_search_open.set(false);
        self.cinema_discover_open.set(false);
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
        if self.watch_together_session_id.peek().is_some() && !self.watch_party_is_remote_guarded()
        {
            self.broadcast_watch_party_action("sync", None, None);
        }
    }

    /// Executes a Skip Intro / Recap / Preview jump cleanly, landing slightly past `target_sec`
    /// (+0.45s) so HLS keyframe snapping never drops playback back inside the skipped segment,
    /// and arming a 3.2s stale-telemetry guard while HLS.js fetches the post-intro segment.
    /// Does NOT permanently lock out skipping if playback ever stays deep inside the intro
    /// (e.g. if user rewinds or a provider drops a seek).
    pub fn cinema_execute_skip_prompt(
        mut self,
        prompt: &ActiveSkipPrompt,
        show_done_toast: bool,
    ) -> bool {
        let now_ms = chrono::Utc::now().timestamp_millis();
        if now_ms < *self.cinema_skip_seek_guard_until_ms.peek() {
            return false;
        }
        let key = (prompt.kind, prompt.target_sec.round() as i64);
        let cur_now = *self.cinema_current_sec.peek();
        // Suppress duplicate skip near the end of an already-skipped intro (keyframe snap),
        // while still allowing a retry if playback is > 10s before `target_sec`.
        if self.cinema_skipped_segments.peek().contains(&key)
            && cur_now >= prompt.target_sec - 10.0
        {
            return false;
        }
        if !self.cinema_skipped_segments.peek().contains(&key) {
            self.cinema_skipped_segments.write().push(key);
        }
        self.cinema_skip_seek_guard_until_ms.set(now_ms + 3200);
        let dur = *self.cinema_duration_sec.peek();
        let landing = if dur > 2.0 {
            (prompt.target_sec + 0.45).min((dur - 1.0).max(0.0))
        } else {
            prompt.target_sec + 0.45
        };
        self.cinema_seek(landing);
        if show_done_toast {
            self.show_toast(format!("{} selesai", prompt.label));
        }
        true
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
        if self.watch_together_session_id.peek().is_some() && !self.watch_party_is_remote_guarded()
        {
            self.broadcast_watch_party_action("sync", None, None);
        }
    }

    // ========================================================================
    // Fase 2: Picture & Sound DSP, 1-Click Heard Sync, & Double Subtitles
    // ========================================================================

    pub fn apply_picture_audio_to_bridge(cfg: PlayerPictureAudioConfig) {
        let scale = cfg.zoom.css_scale();
        let filter_json =
            serde_json::to_string(&cfg.css_filter_value()).unwrap_or_else(|_| "\"none\"".to_owned());
        let preset_str = cfg.sound_preset.as_str();
        let boost = cfg.volume_boost_pct.clamp(100, 200);
        let _ = document::eval(&format!(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('pictureAudio', {{\
               scale:{scale:.3}, filter:{filter_json}, soundPreset:'{preset_str}', volumeBoostPct:{boost}\
             }});"
        ));
    }

    pub fn set_cinema_picture_audio(
        mut self,
        cfg: PlayerPictureAudioConfig,
        persist_default: bool,
    ) {
        self.cinema_picture_audio.set(cfg);
        Self::apply_picture_audio_to_bridge(cfg);
        if persist_default {
            let mut next = (self.prefs)();
            next.picture_audio_default = cfg;
            self.save_prefs(next);
        }
    }

    /// 1-Click *"Klik baris yang baru saja kamu dengar"* Subtitle Sync:
    /// locks the clicked cue start strictly onto the live playback second (0ms) and saves to Cloud.
    pub fn apply_heard_subtitle_cue(mut self, cue_start_sec: f64) {
        let cur_sec = (*self.cinema_current_sec.peek()).max(0.0);
        let scale = (*self.cinema_sub_scale.peek()).clamp(0.85, 1.15);
        let next_off = offset_for_heard_cue(cue_start_sec, cur_sec, scale);

        // If user only had native provider track active, promote captured VTT to custom overlay cleanly
        if self.selected_sub_id.peek().is_none() && !self.cinema_captured_vtt_cues.peek().is_empty()
        {
            let captured = self.cinema_captured_vtt_cues.peek().clone();
            self.cinema_select_native_sub(-1, "Off");
            self.selected_sub_id
                .set(Some("__ai_synced_native__".to_owned()));
            self.active_sub_cues.set(captured);
            self.cinema_set_auto_sync_mode(false, true);
        }

        self.set_cinema_sub_offset(next_off);
        self.cinema_ai_sync_busy.set(false);
        self.cinema_ai_sync_queued.set(false);
        self.cinema_ai_sync_pct.set(100);
        self.cinema_auto_sync_locked.set(true);
        self.cinema_ai_sync_mismatch.set(false);
        self.cinema_auto_sync_status
            .set(format!("1-Klik ({next_off:+.2}s)"));
        self.show_toast(format!("Subtitle terkunci ({next_off:+.2} dtk)"));
    }

    pub fn clear_secondary_subtitle(mut self) {
        self.secondary_sub_id.set(None);
        self.secondary_sub_label.set(None);
        self.secondary_sub_cues.set(Vec::new());
        self.secondary_sub_offset_sec.set(0.0);
        self.secondary_sub_scale.set(1.0);
    }

    /// Selects a Secondary Subtitle track for Double Subtitles (`dual-subs.jpg`).
    /// Auto-aligns locally against primary cues in <2ms (ZERO extra Whisper API calls) and
    /// isolates `secondary_sub_offset_sec` so Live Chat V12 subtitle-anchored timestamps never drift!
    pub fn select_secondary_subtitle(mut self, track: CinemaExternalSubtitleTrack) {
        let tid = track.id.clone();
        let turl = track.url.clone();
        let tlbl = track.label.clone();
        if turl.is_empty() {
            return;
        }
        // Ensure both tracks render cleanly in `CinemaExternalSubtitleOverlay` (promote native if needed)
        if self.selected_sub_id.peek().is_none() && !self.cinema_captured_vtt_cues.peek().is_empty()
        {
            let captured = self.cinema_captured_vtt_cues.peek().clone();
            self.cinema_select_native_sub(-1, "Off");
            self.selected_sub_id
                .set(Some("__ai_synced_native__".to_owned()));
            self.active_sub_cues.set(captured);
        }
        self.cinema_select_native_sub(-1, "Off");
        self.cinema_set_auto_sync_mode(false, true);

        let tmdb = (self.tmdb)();
        let pb_gen = *self.cinema_playback_gen.peek();
        spawn(async move {
            let raw_cues = tmdb.download_subtitle_cues(&turl).await;
            if raw_cues.is_empty() {
                self.show_toast("Gagal memuat file subtitle kedua");
                return;
            }
            if *self.cinema_playback_gen.peek() != pb_gen {
                return;
            }
            let clean = normalize_non_overlapping_cues(&raw_cues);
            let primary = self.active_sub_cues.peek().clone();
            let p_off = *self.cinema_sub_offset_sec.peek();
            let p_scale = *self.cinema_sub_scale.peek();
            let (sec_off, sec_scale) = if primary.len() >= 12 && clean.len() >= 12 {
                if let Some(res) = auto_sync_full_timelines(&clean, &primary)
                    && res.confidence >= 0.60
                {
                    let composed_scale = (res.scale * p_scale).clamp(0.85, 1.15);
                    let composed_off = (res.offset_sec + p_off * res.scale)
                        .clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC);
                    (composed_off, composed_scale)
                } else {
                    (p_off, p_scale)
                }
            } else {
                (p_off, p_scale)
            };
            self.secondary_sub_id.set(Some(tid));
            self.secondary_sub_label.set(Some(tlbl.clone()));
            self.secondary_sub_cues.set(clean);
            self.secondary_sub_offset_sec.set(sec_off);
            self.secondary_sub_scale.set(sec_scale);
            self.show_toast(format!("Subtitle kedua aktif: {tlbl}"));
        });
    }

    // ========================================================================
    // Fase 3.1: Discover Split-View + Fase 3.2 Critic Reviews + Fase 3.3 Filler
    // ========================================================================

    pub fn open_cinema_discover(mut self, filters: Option<CinemaDiscoverFilters>) {
        self.close_cinema_portal();
        self.set_cinema_fullscreen(false);
        self.settings_open.set(false);
        if self.active_playback.peek().is_some() && !*self.cinema_is_paused.peek() {
            self.set_cinema_paused(true);
        }
        self.cinema_search_open.set(false);
        self.cinema_mylist_open.set(false);
        self.cinema_entity_stack.write().clear();
        self.cinema_discover_open.set(true);
        self.active_tab.set(DesktopTab::Cinema);

        let target = filters.unwrap_or_else(|| self.cinema_discover_filters.peek().clone());
        let needs_fetch = self.cinema_discover_items.peek().is_empty()
            || *self.cinema_discover_filters.peek() != target;
        self.push_nav(AppNavEntry::CinemaDiscover(target.clone()));
        if needs_fetch {
            self.load_cinema_discover(target, 1, false);
        }
    }

    pub fn close_cinema_discover(mut self) {
        self.cinema_discover_open.set(false);
    }

    pub fn load_cinema_discover(mut self, filters: CinemaDiscoverFilters, page: u32, append: bool) {
        let seq = self.cinema_discover_req_seq.peek().wrapping_add(1).max(1);
        self.cinema_discover_req_seq.set(seq);
        self.cinema_discover_filters.set(filters.clone());
        self.cinema_discover_loading.set(true);
        if !append {
            self.cinema_discover_page.set(1);
        }
        let tmdb = (self.tmdb)();
        spawn(async move {
            match tmdb.discover_filtered(&filters, page.max(1)).await {
                Ok(mut res) => {
                    if *self.cinema_discover_req_seq.peek() != seq {
                        return;
                    }
                    {
                        let cache = self.card_artworks.peek();
                        stamp_enriched_artworks(&mut res.items, &cache);
                    }
                    let new_batch = res.items.clone();
                    if append {
                        let mut cur = self.cinema_discover_items.write();
                        for it in res.items {
                            if !cur
                                .iter()
                                .any(|x| x.tmdb_id == it.tmdb_id && x.media_type == it.media_type)
                            {
                                cur.push(it);
                            }
                        }
                    } else {
                        let first = res.items.first().cloned();
                        self.cinema_discover_items.set(res.items);
                        if let Some(sel) = first {
                            self.inspect_discover_item(sel);
                        } else {
                            self.cinema_discover_selected.set(None);
                            self.cinema_discover_selected_detail.set(None);
                        }
                    }
                    self.cinema_discover_page.set(res.page.max(1));
                    self.cinema_discover_total_pages.set(res.total_pages.max(1));
                    self.cinema_discover_total_results.set(res.total_results);
                    self.cinema_discover_loading.set(false);

                    // Background titled-backdrop/logo hydration for newly loaded 16:9 Discover cards
                    let tmdb_art = tmdb.clone();
                    spawn(async move {
                        let enriched = tmdb_art.enrich_catalog_artworks(&new_batch, 16).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched.clone());
                            if *self.cinema_discover_req_seq.peek() == seq {
                                let mut cur = self.cinema_discover_items.write();
                                stamp_enriched_artworks(&mut cur, &enriched);
                            }
                        }
                    });
                }
                Err(_) => {
                    if *self.cinema_discover_req_seq.peek() == seq {
                        self.cinema_discover_loading.set(false);
                    }
                }
            }
        });
    }

    pub fn inspect_discover_item(mut self, item: CinemaCatalogItem) {
        let same = self
            .cinema_discover_selected
            .peek()
            .as_ref()
            .is_some_and(|cur| cur.tmdb_id == item.tmdb_id && cur.media_type == item.media_type);
        if same && self.cinema_discover_selected_detail.peek().is_some() {
            return;
        }
        let mt = item.media_type;
        let tid = item.tmdb_id;
        let fallback = item.to_fallback_detail();
        self.cinema_discover_selected.set(Some(item));
        self.cinema_discover_selected_detail.set(Some(fallback));
        let tmdb = (self.tmdb)();
        spawn(async move {
            if let Ok((detail, _)) = tmdb.fetch_title_detail(mt, tid).await
                && self
                    .cinema_discover_selected
                    .peek()
                    .as_ref()
                    .is_some_and(|c| c.tmdb_id == tid && c.media_type == mt)
            {
                self.cinema_discover_selected_detail.set(Some(detail));
            }
        });
    }

    /// Loads Critic Reviews (Wikidata CC0 + Rotten Tomatoes Scorecard + Metacritic + Wikipedia + TMDB)
    /// using 3-tier cache: in-memory/disk -> Supabase `cinema_critic_cache` -> live fetch + write-back!
    pub fn ensure_critic_reviews(mut self, detail: &CinemaTitleDetail) {
        let key = format!("{}:{}", detail.media_type.as_str(), detail.tmdb_id);
        let is_enriched = |c: &CinemaCriticReviews| {
            c.rotten_tomatoes_audience_pct.is_some()
                || c.rotten_tomatoes_critics_certified.is_some()
                || (c.rotten_tomatoes_pct.is_some() && c.metacritic_score.is_some())
        };
        static CRITIC_REFRESHED_KEYS: std::sync::OnceLock<
            std::sync::Mutex<std::collections::HashSet<String>>,
        > = std::sync::OnceLock::new();
        let already_refreshed = CRITIC_REFRESHED_KEYS
            .get_or_init(|| std::sync::Mutex::new(std::collections::HashSet::new()))
            .lock()
            .is_ok_and(|g| g.contains(&key));
        if let Some(existing) = self.critic_reviews_cache.peek().get(&key)
            && (is_enriched(existing) || already_refreshed)
        {
            return;
        }
        if let Ok(mut g) = CRITIC_REFRESHED_KEYS
            .get_or_init(|| std::sync::Mutex::new(std::collections::HashSet::new()))
            .lock()
        {
            g.insert(key.clone());
        }
        if self.critic_reviews_loading.peek().as_deref() == Some(key.as_str()) {
            return;
        }
        self.critic_reviews_loading.set(Some(key.clone()));

        let mt = detail.media_type;
        let mt_str = mt.as_str().to_owned();
        let tid = detail.tmdb_id;
        let imdb_id = detail.imdb_id.clone();
        let title = detail.title.clone();
        let year = detail.release_year;
        let tmdb_reviews = detail.tmdb_reviews.clone();
        let supa = (self.supabase)();
        let token = self
            .session
            .peek()
            .as_ref()
            .map(|s| s.access_token.clone())
            .unwrap_or_default();

        spawn(async move {
            // Tier 2: Couple-shared Supabase cache (only short-circuit if already RT/Popcornmeter-enriched)
            if let Some(ref s) = supa
                && let Ok(Some(mut cached)) = s.load_cinema_critic_cache(&token, &mt_str, tid).await
            {
                if cached.tmdb_reviews.is_empty() && !tmdb_reviews.is_empty() {
                    cached.tmdb_reviews = tmdb_reviews.clone();
                }
                if cached.has_any_content()
                    && (cached.rotten_tomatoes_audience_pct.is_some()
                        || (cached.rotten_tomatoes_pct.is_some()
                            && cached.metacritic_score.is_some()))
                {
                    self.critic_reviews_cache.write().insert(key.clone(), cached);
                    let snap = self.critic_reviews_cache.peek().clone();
                    storage::save_critic_reviews_disk_cache(&snap);
                    if self.critic_reviews_loading.peek().as_deref() == Some(key.as_str()) {
                        self.critic_reviews_loading.set(None);
                    }
                    return;
                }
            }

            // Tier 3: Live 100% free Wikidata CC0 + Wikipedia CC BY-SA + TMDB Reviews
            let live = savero_backend::critic_reviews::fetch_critic_reviews(
                tid,
                mt,
                imdb_id.as_deref(),
                &title,
                year,
                tmdb_reviews,
            )
            .await;

            self.critic_reviews_cache
                .write()
                .insert(key.clone(), live.clone());
            let snap = self.critic_reviews_cache.peek().clone();
            storage::save_critic_reviews_disk_cache(&snap);

            if live.has_any_content()
                && let Some(ref s) = supa
            {
                let _ = s.upsert_cinema_critic_cache(&token, &live).await;
            }

            if self.critic_reviews_loading.peek().as_deref() == Some(key.as_str()) {
                self.critic_reviews_loading.set(None);
            }
        });
    }

    /// Loads Anime Filler classification (`Canon | Mixed | Filler | Recap`) using 3-tier cache:
    /// in-memory/disk -> Supabase `cinema_anime_filler_cache` -> ARM + Jikan v4 + AnimeFillerList.
    pub fn ensure_anime_filler(mut self, detail: &CinemaTitleDetail) {
        if !detail.is_anime_series() {
            return;
        }
        let tid = detail.tmdb_id;
        if self.anime_filler_cache.peek().contains_key(&tid) {
            return;
        }
        if *self.anime_filler_loading.peek() == Some(tid) {
            return;
        }
        self.anime_filler_loading.set(Some(tid));

        let title = detail.title.clone();
        let total_seasons = detail
            .total_seasons
            .unwrap_or_else(|| detail.seasons.len().max(1) as i32)
            .max(1);
        let supa = (self.supabase)();
        let token = self
            .session
            .peek()
            .as_ref()
            .map(|s| s.access_token.clone())
            .unwrap_or_default();

        spawn(async move {
            if let Some(ref s) = supa
                && let Ok(Some(cached)) = s.load_cinema_anime_filler_cache(&token, tid).await
                && !cached.episodes.is_empty()
            {
                self.anime_filler_cache.write().insert(tid, cached);
                let snap = self.anime_filler_cache.peek().clone();
                storage::save_anime_filler_disk_cache(&snap);
                if *self.anime_filler_loading.peek() == Some(tid) {
                    self.anime_filler_loading.set(None);
                }
                return;
            }

            if let Some(live) =
                savero_backend::anime_filler::fetch_anime_filler_data(tid, &title, total_seasons)
                    .await
            {
                self.anime_filler_cache.write().insert(tid, live.clone());
                let snap = self.anime_filler_cache.peek().clone();
                storage::save_anime_filler_disk_cache(&snap);
                if let Some(ref s) = supa {
                    let _ = s.upsert_cinema_anime_filler_cache(&token, &live).await;
                }
            }
            if *self.anime_filler_loading.peek() == Some(tid) {
                self.anime_filler_loading.set(None);
            }
        });
    }

    pub fn toggle_hide_anime_filler(self) {
        let mut next = (self.prefs)();
        next.hide_anime_filler = !next.hide_anime_filler;
        let on = next.hide_anime_filler;
        self.save_prefs(next);
        self.show_toast(if on {
            "Episode Filler disembunyikan"
        } else {
            "Menampilkan semua episode anime"
        });
    }

    pub fn toggle_auto_skip_anime_filler(self) {
        let mut next = (self.prefs)();
        next.auto_skip_anime_filler = !next.auto_skip_anime_filler;
        let on = next.auto_skip_anime_filler;
        self.save_prefs(next);
        self.show_toast(if on {
            "Auto-Next akan melewati episode Filler"
        } else {
            "Auto-Skip Filler dimatikan"
        });
    }

    // ========================================================================
    // Fase 3.5: Smart Buffering-Aware Couple Watch Party Engine (iOS Parity!)
    // ========================================================================

    #[must_use]
    pub fn watch_party_is_remote_guarded(&self) -> bool {
        chrono::Utc::now().timestamp_millis() < *self.watch_together_remote_guard_until_ms.peek()
    }

    pub fn arm_watch_party_remote_guard(mut self, ms: i64) {
        let until = chrono::Utc::now().timestamp_millis().saturating_add(ms.max(200));
        self.watch_together_remote_guard_until_ms.set(until);
    }

    pub fn broadcast_watch_party_action(
        self,
        action: &str,
        buffering: Option<bool>,
        buffered_ahead_sec: Option<f64>,
    ) {
        let (Some(item), Some(prof), Some(rt)) = (
            self.active_playback.peek().clone(),
            *self.profile.peek(),
            self.realtime_handle.peek().clone(),
        ) else {
            return;
        };
        let Some(sid) = self.watch_together_session_id.peek().clone() else {
            return;
        };
        let now_ms = chrono::Utc::now().timestamp_millis() as f64;
        let pos = (*self.cinema_current_sec.peek()).max(0.0);
        let is_playing = !*self.cinema_is_paused.peek();
        let prov = self.active_provider.peek().as_str().to_owned();
        let rate = *self.cinema_playback_rate.peek();
        let rtt = *self.watch_together_rtt_ms.peek();
        let pkt = WatchTogetherPacket {
            session_id: sid.clone(),
            action: action.to_owned(),
            media_type: item.media_type.as_str().to_owned(),
            external_id: item.external_id(),
            tmdb_id: item.tmdb_id,
            imdb_id: item.imdb_id.clone(),
            mal_id: item.mal_id,
            title: item.title.clone(),
            poster_path: item.poster_path.clone(),
            season: item.season.max(1),
            episode: item.episode.max(1),
            anime_audio: item.anime_audio.map(|a| a.as_str().to_owned()),
            provider_id: prov.clone(),
            position_sec: pos,
            anchor_ms: now_ms,
            is_playing,
            reaction_emoji: None,
            updated_by: prof.as_str().to_owned(),
            sent_at_ms: now_ms,
            buffering,
            buffered_ahead_sec,
            playback_rate: Some(rate),
            client_rtt_ms: rtt,
        };
        if let Ok(val) = serde_json::to_value(&pkt) {
            rt.send_broadcast("cinema_watch_sync", val);
        }
        // Persist live session state to `public.cinema_watch_sessions` for iOS parity
        if matches!(action, "sync" | "switch_provider" | "switch_episode" | "ready")
            && let Some(supa) = (self.supabase)()
        {
            let token = self
                .session
                .peek()
                .as_ref()
                .map(|s| s.access_token.clone())
                .unwrap_or_default();
            let by = prof.as_str().to_owned();
            let s_num = item.season.max(1);
            let e_num = item.episode.max(1);
            spawn(async move {
                let _ = supa
                    .update_cinema_watch_session(&token, &sid, pos, is_playing, s_num, e_num, &prov, &by)
                    .await;
            });
        }
    }

    pub fn broadcast_watch_party_presence(self, is_watching: bool) {
        let (Some(prof), Some(rt)) = (*self.profile.peek(), self.realtime_handle.peek().clone())
        else {
            return;
        };
        let active = self.active_playback.peek().clone();
        let pkt = CinemaWatchPresencePacket {
            profile: prof.as_str().to_owned(),
            is_watching,
            title: active.as_ref().map(|a| a.title.clone()),
            media_type: active.as_ref().map(|a| a.media_type.as_str().to_owned()),
            external_id: active.as_ref().map(CinemaPlaybackItem::external_id),
            season: active.as_ref().map(|a| a.season.max(1)),
            episode: active.as_ref().map(|a| a.episode.max(1)),
            session_id: self.watch_together_session_id.peek().clone(),
            position_sec: (*self.cinema_current_sec.peek()).max(0.0),
            is_playing: !*self.cinema_is_paused.peek(),
            is_buffering: *self.cinema_buffering.peek(),
            sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
        };
        if let Ok(val) = serde_json::to_value(pkt) {
            rt.send_broadcast("cinema_watch_presence", val);
        }
    }

    pub fn start_or_toggle_watch_party(mut self, enable: bool) {
        if !enable {
            if let Some(old_sid) = self.watch_together_session_id.peek().clone() {
                self.broadcast_watch_party_action("leave", None, None);
                if let (Some(supa), Some(prof)) = ((self.supabase)(), *self.profile.peek()) {
                    let token = self
                        .session
                        .peek()
                        .as_ref()
                        .map(|s| s.access_token.clone())
                        .unwrap_or_default();
                    let by = prof.as_str().to_owned();
                    spawn(async move {
                        let _ = supa.end_cinema_watch_session(&token, &old_sid, &by).await;
                    });
                }
            }
            self.watch_together_session_id.set(None);
            self.watch_together_partner_buffering.set(None);
            self.watch_together_paused_by_partner_buffer.set(false);
            self.watch_together_local_buffering_sent.set(false);
            self.broadcast_watch_party_presence(self.active_playback.peek().is_some());
            self.show_toast("Sesi Nonton Bareng diakhiri");
            return;
        }

        let Some(item) = self.active_playback.peek().clone() else {
            return;
        };
        let sid = self
            .watch_together_session_id
            .peek()
            .clone()
            .unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
        self.watch_together_session_id.set(Some(sid.clone()));
        self.watch_together_partner_buffering.set(None);
        self.watch_together_paused_by_partner_buffer.set(false);
        self.watch_together_local_buffering_sent.set(false);

        if let (Some(supa), Some(prof)) = ((self.supabase)(), *self.profile.peek()) {
            let token = self
                .session
                .peek()
                .as_ref()
                .map(|s| s.access_token.clone())
                .unwrap_or_default();
            let in_call = self
                .active_call
                .peek()
                .as_ref()
                .is_some_and(|c| c.status == "active");
            let row = CinemaWatchSessionRow {
                id: sid.clone(),
                host_profile: prof.as_str().to_owned(),
                media_type: item.media_type.as_str().to_owned(),
                external_id: item.external_id(),
                tmdb_id: item.tmdb_id,
                imdb_id: item.imdb_id.clone(),
                mal_id: item.mal_id,
                title: item.title.clone(),
                poster_path: item.poster_path.clone(),
                season: item.season.max(1),
                episode: item.episode.max(1),
                anime_audio: item.anime_audio.map(|a| a.as_str().to_owned()),
                provider_id: self.active_provider.peek().as_str().to_owned(),
                position_sec: (*self.cinema_current_sec.peek()).max(0.0),
                is_playing: !*self.cinema_is_paused.peek(),
                status: "active".to_owned(),
                started_from_call: in_call,
                updated_by: prof.as_str().to_owned(),
                created_at: None,
                updated_at: None,
            };
            spawn(async move {
                let _ = supa.create_cinema_watch_session(&token, &row).await;
            });
        }
        self.broadcast_watch_together_open();
        self.broadcast_watch_party_presence(true);
        self.show_toast("Nonton Bareng aktif, tersinkron dengan pasangan");
    }

    pub fn send_watch_party_chat_invite(self) {
        let Some(item) = self.active_playback.peek().clone() else {
            return;
        };
        if self.watch_together_session_id.peek().is_none() {
            self.start_or_toggle_watch_party(true);
        }
        let Some(sid) = self.watch_together_session_id.peek().clone() else {
            return;
        };
        let (Some(supa), Some(prof)) = ((self.supabase)(), *self.profile.peek()) else {
            return;
        };
        let thread = ChatThreadKind::Partner.db_thread_id(prof).to_owned();
        let img_url = self
            .cinema_watch_detail
            .peek()
            .as_ref()
            .and_then(|d| d.backdrop_url.clone().or_else(|| d.poster_url.clone()))
            .or_else(|| {
                savero_core::models::resolve_tmdb_image(item.backdrop_path.as_deref(), "w780")
            });
        let sub = if item.media_type == CinemaMediaType::Movie {
            "Sesi Nonton Bareng (Film)".to_owned()
        } else {
            format!("Sesi Nonton Bareng (S{} E{})", item.season.max(1), item.episode.max(1))
        };
        let card = ChatRichCard {
            kind: "watch_together".to_owned(),
            kicker_left: "Nonton Bareng".to_owned(),
            kicker_right: Some(prof.as_str().to_owned()),
            title: item.title.clone(),
            subtitle: sub,
            action_label: Some("Gabung Nonton".to_owned()),
            action_target: Some(format!("watch_together|{sid}")),
            action_url: img_url,
            cinema_movies: None,
        };
        let text = format!("Yuk nonton bareng: {}", item.title);
        spawn(async move {
            if supa
                .send_chat_message(&thread, prof, &text, None, Some(&card))
                .await
                .is_ok()
            {
                self.reload_chat(&supa, prof).await;
                self.show_toast("Undangan Nonton Bareng terkirim ke chat!");
            }
        });
    }

    pub fn join_watch_party_session_by_id(mut self, session_id: String) {
        let Some(supa) = (self.supabase)() else {
            return;
        };
        let token = self
            .session
            .peek()
            .as_ref()
            .map(|s| s.access_token.clone())
            .unwrap_or_default();
        let sid = session_id.trim().to_owned();
        if sid.is_empty() {
            return;
        }
        spawn(async move {
            match supa.fetch_cinema_watch_session(&token, &sid).await {
                Ok(Some(row)) => {
                    let item = CinemaPlaybackItem {
                        media_type: CinemaMediaType::from_db(&row.media_type),
                        tmdb_id: row.tmdb_id,
                        imdb_id: row.imdb_id,
                        mal_id: row.mal_id,
                        title: row.title.clone(),
                        poster_path: row.poster_path.clone(),
                        backdrop_path: row.poster_path,
                        overview: None,
                        season: row.season.max(1),
                        episode: row.episode.max(1),
                        total_seasons: None,
                        total_episodes: None,
                        anime_audio: row.anime_audio.as_deref().map(savero_core::models::AnimeAudioTrack::from_db),
                        start_at_seconds: row.position_sec.max(0.0),
                    };
                    self.watch_together_session_id.set(Some(row.id.clone()));
                    self.watch_together_invite_banner.set(None);
                    self.active_provider
                        .set(EmbedProviderId::from_db(&row.provider_id));
                    self.arm_watch_party_remote_guard(2200);
                    self.open_cinema_player(item, false);
                    self.active_tab.set(DesktopTab::Cinema);
                    self.broadcast_watch_party_action("request_sync", None, None);
                    self.broadcast_watch_party_presence(true);
                    self.show_toast(format!("Bergabung Nonton Bareng: {}", row.title));
                }
                _ => {
                    self.show_toast("Sesi Nonton Bareng sudah berakhir");
                }
            }
        });
    }

    pub fn watch_party_resume_solo_override(mut self) {
        self.watch_together_partner_buffering.set(None);
        self.watch_together_paused_by_partner_buffer.set(false);
        self.arm_watch_party_remote_guard(1200);
        self.set_cinema_paused(false);
        self.show_toast("Melanjutkan pemutaran mandiri");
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

    pub fn cinema_select_native_sub(mut self, idx: i32, label: &str) {
        if idx >= 0 {
            self.selected_sub_id.set(None);
            self.active_sub_cues.set(Vec::new());
            self.cinema_raw_sub_cues.set(Vec::new());
            self.cinema_break_check_inflight_key.set(String::new());
            self.cinema_captured_vtt_cues.set(Vec::new());
            self.cinema_captured_vtt_url.set(None);
            self.cinema_sub_scale.set(1.0);
            self.cinema_auto_sync_locked.set(false);
            self.cinema_ai_sync_busy.set(false);
            self.cinema_ai_sync_queued.set(false);
            self.cinema_ai_sync_lang.set(None);
            self.cinema_ai_sync_done_banner.set(false);
            self.cinema_ai_sync_attempts.set(0);
            self.cinema_ai_sync_cooldown_until_ms.set(0);
            self.cinema_set_auto_sync_mode(false, false);
        } else {
            self.cinema_auto_sync_locked.set(true);
            self.cinema_ai_sync_busy.set(false);
            self.cinema_ai_sync_queued.set(false);
            self.cinema_ai_sync_done_banner.set(false);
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
        self.cinema_auto_sync_locked.set(false);
        self.cinema_ai_sync_attempts.set(0);
        self.cinema_ai_sync_cooldown_until_ms.set(0);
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
            "bottom": format!("{:.1}%", sub.css_bottom_pct()),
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
            storage::remove_piecewise_sub_sync_prefix(&format!("{key}:"));
            let mut next = (self.prefs)();
            if next.subtitle_offsets.remove(&key).is_some() {
                self.save_prefs(next);
            }
        }
        let next_seq = self.cinema_ai_sync_seq.peek().wrapping_add(1).max(1);
        self.cinema_ai_sync_seq.set(next_seq);
        self.cinema_auto_sync_locked.set(false);
        self.cinema_ai_sync_busy.set(false);
        self.cinema_ai_sync_pct.set(0);
        self.cinema_ai_sync_lang.set(None);
        self.cinema_ai_sync_done_banner.set(false);
        self.cinema_ai_sync_mismatch.set(false);
        self.cinema_ai_sync_transcript.set(String::new());
        self.cinema_ai_sync_attempts.set(0);
        self.cinema_ai_sync_cooldown_until_ms.set(0);
        self.cinema_hls_failed.set(false);
        self.cinema_break_check_inflight_key.set(String::new());
        if clear_cached {
            let raw_saved = self.cinema_raw_sub_cues.peek().clone();
            if !raw_saved.is_empty() && self.selected_sub_id.peek().is_some() {
                self.active_sub_cues.set(raw_saved);
            }
            self.cinema_sub_offset_sec.set(0.0);
        }
        self.cinema_sub_scale.set(1.0);
        let has_target =
            (self.selected_sub_id)().is_some() || !(self.cinema_captured_vtt_cues)().is_empty();
        let has_ext = (self.selected_sub_id)().is_some();
        if has_target {
            self.cinema_ai_sync_queued.set(true);
            self.cinema_ai_sync_pct.set(10);
            self.cinema_auto_sync_status
                .set("Menyiapkan audio...".to_owned());
            self.cinema_set_auto_sync_mode(true, has_ext);
        } else {
            self.cinema_ai_sync_queued.set(false);
            self.cinema_auto_sync_status.set(String::new());
            self.cinema_set_auto_sync_mode(false, false);
        }
    }

    pub fn cinema_cancel_ai_sync(mut self) {
        let next_seq = self.cinema_ai_sync_seq.peek().wrapping_add(1).max(1);
        self.cinema_ai_sync_seq.set(next_seq);
        self.cinema_ai_sync_busy.set(false);
        self.cinema_ai_sync_queued.set(false);
        self.cinema_ai_sync_done_banner.set(false);
        self.cinema_ai_sync_pct.set(0);
        self.cinema_auto_sync_locked.set(true);
        self.cinema_auto_sync_status
            .set("Sinkronisasi dibatalkan".to_owned());
        self.show_toast("Sinkronisasi AI dibatalkan");
    }

    pub fn cinema_flash_ai_sync_done_banner(mut self) {
        let seq_snap = *self.cinema_ai_sync_seq.peek();
        self.cinema_ai_sync_done_banner.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(5500)).await;
            if *self.cinema_ai_sync_seq.peek() == seq_snap {
                self.cinema_ai_sync_done_banner.set(false);
            }
        });
    }

    /// Master On/Off toggle for Live Chat (Player HUD button & shortcut `L`).
    pub fn toggle_live_chat_enabled(mut self) {
        let next = !(self.cinema_live_chat_enabled)();
        self.cinema_live_chat_enabled.set(next);
        let anchor = (self.cinema_live_chat_anchor)();
        self.cinema_danmaku_enabled
            .set(next && anchor.is_floating());
        let mut p = (self.prefs)();
        p.live_chat_enabled = next;
        p.danmaku_enabled = next && anchor.is_floating();
        self.save_prefs(p);
        self.show_toast(if next {
            format!("Live Chat aktif — {} (L)", anchor.short_label())
        } else {
            "Live Chat dimatikan (L)".to_owned()
        });
    }

    /// Moves Live Chat to one of the 5 allowed magnetic anchors (Top -> auto Floating,
    /// Right/Left -> non-cropping Fullscreen Split Panel, BottomRight/BottomLeft -> IG/TikTok Overlay).
    pub fn set_live_chat_anchor(mut self, anchor: LiveChatAnchor) {
        self.cinema_live_chat_anchor.set(anchor);
        self.cinema_live_chat_enabled.set(true);
        self.cinema_danmaku_enabled.set(anchor.is_floating());
        let mapped_mode = match anchor {
            LiveChatAnchor::Top => LiveChatDisplayMode::Floating,
            LiveChatAnchor::Right | LiveChatAnchor::Left => LiveChatDisplayMode::SidePanel,
            LiveChatAnchor::BottomRight | LiveChatAnchor::BottomLeft => {
                LiveChatDisplayMode::Floating
            }
        };
        self.cinema_live_chat_mode.set(mapped_mode);
        let mut p = (self.prefs)();
        p.live_chat_enabled = true;
        p.live_chat_anchor = anchor;
        p.live_chat_mode = mapped_mode;
        p.danmaku_enabled = anchor.is_floating();
        self.save_prefs(p);
        self.show_toast(format!("Live Chat: {}", anchor.label()));
    }

    pub fn set_live_chat_dimensions(
        self,
        panel_w: Option<u16>,
        overlay_w: Option<u16>,
        overlay_h: Option<u16>,
    ) {
        let mut p = (self.prefs)();
        if let Some(w) = panel_w {
            p.live_chat_panel_width_px = w.clamp(250, 440);
        }
        if let Some(w) = overlay_w {
            p.live_chat_overlay_width_px = w.clamp(220, 440);
        }
        if let Some(h) = overlay_h {
            p.live_chat_overlay_height_px = h.clamp(150, 460);
        }
        self.save_prefs(p);
    }

    pub fn set_live_chat_show_ts_in_replay(self, show: bool) {
        let mut p = (self.prefs)();
        p.live_chat_show_timestamps_in_replay = show;
        self.save_prefs(p);
    }

    /// Triggers quick Live Chat focus (`C` shortcut or Reply button):
    /// - If anchored to Right/Left panel and Live Chat is on -> focuses `#lc-panel-input` directly!
    /// - Otherwise (Floating Top, IG/TikTok corner overlay, or hidden) -> opens quick floating composer ready to type!
    pub fn trigger_live_chat_compose(mut self, reply_target: Option<CinemaDanmakuRow>) {
        if let Some(rt) = reply_target {
            self.cinema_live_chat_reply_target.set(Some(rt));
        }
        let enabled = (self.cinema_live_chat_enabled)();
        let anchor = (self.cinema_live_chat_anchor)();
        if enabled && anchor.is_side_panel() {
            self.cinema_live_chat_quick_open.set(false);
            let next_tok = self.cinema_live_chat_focus_tok.peek().wrapping_add(1);
            self.cinema_live_chat_focus_tok.set(next_tok);
            let _ = document::eval(
                "setTimeout(function(){var el=document.getElementById('lc-panel-input')||document.getElementById('lc-panel-input-fs');if(el){el.focus();}},30);",
            );
        } else {
            self.cinema_live_chat_quick_open.set(true);
            let next_tok = self.cinema_live_chat_focus_tok.peek().wrapping_add(1);
            self.cinema_live_chat_focus_tok.set(next_tok);
            let _ = document::eval(
                "setTimeout(function(){var el=document.getElementById('lc-quick-input');if(el){el.focus();}},30);",
            );
        }
    }

    pub fn set_live_chat_author_filter(self, filter: LiveChatAuthorFilter) {
        let mut p = (self.prefs)();
        p.live_chat_author_filter = filter;
        self.save_prefs(p);
    }

    pub fn set_live_chat_opacity(self, pct: u8) {
        let mut p = (self.prefs)();
        p.live_chat_opacity_pct = pct.clamp(35, 100);
        self.save_prefs(p);
    }

    pub fn set_live_chat_speed(self, sec: u8) {
        let mut p = (self.prefs)();
        p.live_chat_speed_sec = sec.clamp(5, 14);
        self.save_prefs(p);
    }

    pub fn set_live_chat_auto_scroll(self, enabled: bool) {
        let mut p = (self.prefs)();
        p.live_chat_auto_scroll = enabled;
        self.save_prefs(p);
    }

    /// Sends a subtitle-anchored Live Chat message (with optional `@Tag` reply & independent Comment copy).
    pub fn send_cinema_danmaku_with_options(mut self, text: String, also_send_to_comments: bool) {
        let trimmed = text.trim().to_owned();
        if trimmed.is_empty() {
            return;
        }
        let (Some(item), Some(me)) = ((self.active_playback)(), (self.profile)()) else {
            return;
        };
        let t_sec = (self.cinema_current_sec)().max(0.0);
        let sub_off = *self.cinema_sub_offset_sec.peek();
        let sub_scale = *self.cinema_sub_scale.peek();
        let canonical = video_to_canonical_sec(t_sec, sub_off, sub_scale);
        let reply_opt = self.cinema_live_chat_reply_target.take();
        let reply_to_id = reply_opt.as_ref().map(|r| r.id.clone());
        let reply_to_profile = reply_opt.as_ref().map(|r| r.profile.clone());
        let reply_preview = reply_opt.as_ref().map(|r| {
            let mut s: String = r.body.chars().take(48).collect();
            if r.body.chars().count() > 48 {
                s.push('…');
            }
            s
        });
        let mood = (self.my_mood)();
        let now_iso = chrono::Utc::now().to_rfc3339();
        let optimistic = CinemaDanmakuRow {
            id: format!("local-{}", uuid::Uuid::new_v4()),
            profile: me.as_str().to_owned(),
            media_type: item.media_type.as_str().to_owned(),
            external_id: item.external_id(),
            season: item.season.max(1),
            episode: item.episode.max(1),
            video_time_sec: t_sec,
            canonical_time_sec: Some(canonical),
            reply_to_id: reply_to_id.clone(),
            reply_to_profile: reply_to_profile.clone(),
            reply_preview: reply_preview.clone(),
            is_pinned: false,
            body: trimmed.clone(),
            mood: mood.clone(),
            created_at: now_iso,
        };
        {
            let mut rows = self.cinema_danmaku_rows.write();
            rows.push(optimistic.clone());
            rows.sort_by(|a, b| {
                a.effective_video_sec(sub_off, sub_scale)
                    .total_cmp(&b.effective_video_sec(sub_off, sub_scale))
            });
        }

        if let Some(rt) = (self.realtime_handle)()
            && let Ok(val) = serde_json::to_value(&optimistic)
        {
            rt.send_broadcast("cinema_danmaku", val);
        }

        if let Some(supa) = (self.supabase)() {
            let item_dm = item.clone();
            let trimmed_dm = trimmed.clone();
            let mood_dm = mood.clone();
            let opt_id = optimistic.id.clone();
            spawn(async move {
                if let Ok(saved) = supa
                    .insert_cinema_danmaku_v12(
                        me,
                        &item_dm,
                        t_sec,
                        Some(canonical),
                        &trimmed_dm,
                        &mood_dm,
                        reply_to_id.as_deref(),
                        reply_to_profile.as_deref(),
                        reply_preview.as_deref(),
                    )
                    .await
                {
                    let mut rows = self.cinema_danmaku_rows.write();
                    rows.retain(|r| r.id != opt_id && r.id != saved.id);
                    rows.push(saved);
                    rows.sort_by(|a, b| {
                        a.effective_video_sec(sub_off, sub_scale)
                            .total_cmp(&b.effective_video_sec(sub_off, sub_scale))
                    });
                }
            });
        }

        if also_send_to_comments {
            self.send_danmaku_to_comments(optimistic);
        }
    }

    /// Toggles `is_pinned` ("Sematkan Momen") on a Live Chat message with realtime broadcast!
    pub fn toggle_cinema_danmaku_pin(mut self, id: String) {
        let next_pin;
        {
            let mut rows = self.cinema_danmaku_rows.write();
            if let Some(row) = rows.iter_mut().find(|r| r.id == id) {
                row.is_pinned = !row.is_pinned;
                next_pin = row.is_pinned;
            } else {
                return;
            }
        }
        if let Some(rt) = (self.realtime_handle)() {
            rt.send_broadcast(
                "cinema_danmaku_pin",
                serde_json::json!({ "id": id, "is_pinned": next_pin }),
            );
        }
        if !id.starts_with("local-")
            && !id.starts_with("preview-")
            && let Some(supa) = (self.supabase)()
        {
            spawn(async move {
                let _ = supa.set_cinema_danmaku_pinned(&id, next_pin).await;
            });
        }
        self.show_toast(if next_pin {
            "Momen disematkan di Live Chat"
        } else {
            "Sematan momen dilepas"
        });
    }

    /// Copies a Live Chat message into a brand-new, strictly independent `cinema_comments` row
    /// preserving its subtitle-anchored `canonical_time_sec` so timestamps auto-adapt across providers!
    pub fn send_danmaku_to_comments(mut self, dm: CinemaDanmakuRow) {
        let trimmed = dm.body.trim().to_owned();
        if trimmed.is_empty() {
            return;
        }
        let Some(item) = (self.active_playback)() else {
            return;
        };
        let author = (self.profile)()
            .or_else(|| CoupleProfile::from_db(&dm.profile))
            .unwrap_or(CoupleProfile::Savero);
        let sub_off = *self.cinema_sub_offset_sec.peek();
        let sub_scale = *self.cinema_sub_scale.peek();
        let eff_sec = dm.effective_video_sec(sub_off, sub_scale);
        let canon_sec = dm
            .canonical_time_sec
            .unwrap_or_else(|| video_to_canonical_sec(eff_sec, sub_off, sub_scale));
        let local_id = format!("local-cm-{}", uuid::Uuid::new_v4());
        let optimistic_cm = CinemaCommentRow {
            id: local_id.clone(),
            profile: author.as_str().to_owned(),
            media_type: item.media_type.as_str().to_owned(),
            external_id: item.external_id(),
            tmdb_id: item.tmdb_id,
            mal_id: item.mal_id,
            title: item.title.clone(),
            poster_path: item.poster_path.clone(),
            backdrop_path: item.backdrop_path.clone(),
            season: (item.media_type != CinemaMediaType::Movie).then_some(item.season.max(1)),
            episode: (item.media_type != CinemaMediaType::Movie).then_some(item.episode.max(1)),
            video_time_sec: Some(eff_sec),
            canonical_time_sec: Some(canon_sec),
            body: trimmed.clone(),
            created_at: chrono::Utc::now().to_rfc3339(),
        };
        self.cinema_watch_comments
            .write()
            .insert(0, optimistic_cm.clone());
        self.latest_comments.write().insert(0, optimistic_cm);
        self.show_toast(format!("Dikirim ke Komentar ({})", format_mm_ss(eff_sec)));

        if let Some(supa) = (self.supabase)() {
            spawn(async move {
                if let Ok(saved) = supa
                    .insert_cinema_comment_anchored(
                        author,
                        &item,
                        &trimmed,
                        Some(eff_sec),
                        Some(canon_sec),
                    )
                    .await
                {
                    let mut wc = self.cinema_watch_comments.write();
                    wc.retain(|c| c.id != local_id && c.id != saved.id);
                    wc.insert(0, saved.clone());
                    let mut lc = self.latest_comments.write();
                    lc.retain(|c| c.id != local_id && c.id != saved.id);
                    lc.insert(0, saved);
                }
            });
        }
    }

    /// Deletes a single Live Chat message strictly from `cinema_danmaku_messages`.
    /// Comments in `cinema_comments` are NEVER affected!
    pub fn delete_cinema_danmaku_item(mut self, id: String) {
        self.cinema_danmaku_rows.write().retain(|r| r.id != id);
        if let Some(rt) = (self.realtime_handle)() {
            rt.send_broadcast("cinema_danmaku_delete", serde_json::json!({ "id": id }));
        }
        if !id.starts_with("local-")
            && !id.starts_with("preview-")
            && let Some(supa) = (self.supabase)()
        {
            spawn(async move {
                let _ = supa.delete_cinema_danmaku(&id).await;
            });
        }
        self.show_toast("Live chat dihapus (komentar tetap aman)");
    }

    /// Deletes all Live Chat messages belonging to the active signed-in user for the current
    /// episode/movie strictly from `cinema_danmaku_messages` (partner messages & Comments stay intact!).
    pub fn clear_my_cinema_danmaku_for_active(mut self) {
        let (Some(item), Some(me)) = ((self.active_playback)(), (self.profile)()) else {
            return;
        };
        let removed = {
            let mut rows = self.cinema_danmaku_rows.write();
            let before = rows.len();
            rows.retain(|r| !r.profile.eq_ignore_ascii_case(me.as_str()));
            before.saturating_sub(rows.len())
        };
        if let Some(rt) = (self.realtime_handle)() {
            rt.send_broadcast(
                "cinema_danmaku_clear_profile",
                serde_json::json!({
                    "profile": me.as_str(),
                    "media_type": item.media_type.as_str(),
                    "external_id": item.external_id(),
                    "season": item.season.max(1),
                    "episode": item.episode.max(1),
                }),
            );
        }
        if let Some(supa) = (self.supabase)() {
            let mt = item.media_type.as_str().to_owned();
            let eid = item.external_id();
            let s = item.season.max(1);
            let e = item.episode.max(1);
            spawn(async move {
                let _ = supa
                    .delete_my_cinema_danmaku_for_episode(me, &mt, &eid, s, e)
                    .await;
            });
        }
        if removed > 0 {
            self.show_toast(format!(
                "{removed} live chat-mu dihapus (komentar tetap aman)"
            ));
        } else {
            self.show_toast("Tidak ada live chat-mu di tayangan ini");
        }
    }

    /// Deletes a single Comment strictly from `cinema_comments`.
    /// Live Chat rows in `cinema_danmaku_messages` are NEVER affected!
    pub fn delete_cinema_comment_item(mut self, id: String) {
        self.cinema_watch_comments.write().retain(|c| c.id != id);
        self.detail_comments.write().retain(|c| c.id != id);
        self.latest_comments.write().retain(|c| c.id != id);
        if !id.starts_with("local-")
            && !id.starts_with("preview-")
            && let Some(supa) = (self.supabase)()
        {
            spawn(async move {
                let _ = supa.delete_cinema_comment(&id).await;
            });
        }
        self.show_toast("Komentar dihapus (live chat tetap aman)");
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
                if let Ok(mut items) = tmdb.fetch_seasonal_catalog(next).await
                    && !items.is_empty()
                {
                    let enriched = tmdb.enrich_catalog_artworks(&items, 14).await;
                    if !enriched.is_empty() {
                        stamp_enriched_artworks(&mut items, &enriched);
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
    /// Preserves `cinema_discover_open` so closing Preview Modal returns cleanly to Discover filters.
    pub fn open_cinema_detail(mut self, item: CinemaCatalogItem) {
        self.cinema_search_open.set(false);
        self.cinema_mylist_open.set(false);
        self.active_playback.set(None);
        self.cinema_fullscreen.set(false);
        // Cancel any in-flight hover collapse immediately so clicking `⌄` NEVER gets swallowed by `is-closing`!
        self.cinema_portal_closing.set(false);
        let _ =
            document::eval("window.__saveroPortalCancelAnim && window.__saveroPortalCancelAnim();");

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
                rail_id: String::new(),
                mode: CinemaPortalMode::PreviewModal,
                card_left: 0.0,
                card_top: 0.0,
                card_width: 300.0,
                card_height: 169.0,
                viewport_w: 1320.0,
                viewport_h: 820.0,
                trailer_muted: true,
                hover_generation: next_gen,
                bloom_toggle: false,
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
            if let Ok((detail, mut related)) = tmdb.fetch_title_detail(mt, tid).await
                && (self.detail_modal)()
                    .as_ref()
                    .is_some_and(|d| d.tmdb_id == tid)
            {
                // Apply any already-cached titled backdrops/logos immediately so More Like This never flashes raw art
                {
                    let cache = self.card_artworks.peek();
                    for r in &mut related {
                        if let Some(a) = cache.get(&(r.media_type, r.tmdb_id)) {
                            if r.titled_backdrop_url.is_none() {
                                r.titled_backdrop_url = a.titled_backdrop_url.clone();
                            }
                            if r.logo_url.is_none() {
                                r.logo_url = a.logo_url.clone();
                            }
                        }
                    }
                }
                self.ensure_critic_reviews(&detail);
                self.ensure_anime_filler(&detail);
                self.detail_modal.set(Some(detail));
                self.detail_related.set(related.clone());

                // Hydrate missing titled backdrops/logos for top 6 More Like This items in ONE batch
                let need_enrich = related
                    .iter()
                    .take(6)
                    .any(|r| r.titled_backdrop_url.is_none() && r.logo_url.is_none());
                if need_enrich {
                    let tmdb_rel = tmdb.clone();
                    spawn(async move {
                        let enriched = tmdb_rel.enrich_catalog_artworks(&related, 6).await;
                        if !enriched.is_empty() {
                            for r in &mut related {
                                if let Some(a) = enriched.get(&(r.media_type, r.tmdb_id)) {
                                    if r.titled_backdrop_url.is_none() {
                                        r.titled_backdrop_url = a.titled_backdrop_url.clone();
                                    }
                                    if r.logo_url.is_none() {
                                        r.logo_url = a.logo_url.clone();
                                    }
                                }
                            }
                            self.card_artworks.write().extend(enriched);
                            if self
                                .detail_modal
                                .peek()
                                .as_ref()
                                .is_some_and(|d| d.tmdb_id == tid)
                            {
                                self.detail_related.set(related);
                            }
                        }
                    });
                }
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
        let Some((mt, tid, mode)) = self
            .cinema_portal
            .peek()
            .as_ref()
            .map(|p| (p.item.media_type, p.item.tmdb_id, p.mode))
        else {
            return;
        };
        if *self.cinema_portal_closing.peek() {
            return;
        }
        let next_gen = self.cinema_portal_gen.peek().wrapping_add(1);
        self.cinema_portal_gen.set(next_gen);
        self.cinema_portal_closing.set(true);
        let _ =
            document::eval("window.__saveroPortalCancelAnim && window.__saveroPortalCancelAnim();");
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(200)).await;
            if *self.cinema_portal_closing.peek()
                && self.cinema_portal.peek().as_ref().is_some_and(|p| {
                    p.mode == mode && p.item.media_type == mt && p.item.tmdb_id == tid
                })
            {
                self.cinema_portal_closing.set(false);
                self.cinema_portal.set(None);
                self.detail_modal.set(None);
            }
        });
    }

    /// Smooth GPU reverse-collapse when leaving a hovering card (never hard-vanishes in 0ms,
    /// records a brief per-card cooldown so exposing the underlying card never ping-pong re-opens,
    /// and never cancels an adjacent card's fresh hover dwell!).
    pub fn close_hover_portal_animated(mut self) {
        let hover_info = self.cinema_portal.peek().as_ref().and_then(|p| {
            (p.mode == CinemaPortalMode::HoverStep2).then_some((
                p.item.media_type,
                p.item.tmdb_id,
                p.hover_generation,
            ))
        });
        let Some((mt, tid, portal_gen)) = hover_info else {
            return;
        };
        if *self.cinema_portal_closing.peek() {
            return;
        }
        let until_ms = chrono::Utc::now().timestamp_millis() + 300;
        self.cinema_portal_cooldown.set(Some((mt, tid, until_ms)));
        if *self.cinema_portal_gen.peek() == portal_gen {
            self.cinema_portal_gen.set(portal_gen.wrapping_add(1));
        }
        self.cinema_portal_closing.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(195)).await;
            if *self.cinema_portal_closing.peek()
                && self.cinema_portal.peek().as_ref().is_some_and(|p| {
                    p.mode == CinemaPortalMode::HoverStep2
                        && p.item.media_type == mt
                        && p.item.tmdb_id == tid
                })
            {
                self.cinema_portal_closing.set(false);
                self.cinema_portal.set(None);
            }
        });
    }

    pub fn play_couple_chime(&self) {
        let _ =
            document::eval("window.__saveroPlayCoupleChime && window.__saveroPlayCoupleChime();");
    }

    /// Loads (or serves from instant in-memory cache) a studio platform's distinct catalog with
    /// request-sequence cancellation (zero cross-network bleed / zero stuck previous cards!).
    pub fn load_platform_catalog(
        mut self,
        platform_id: String,
        nav_key: &'static str,
        media_filter: Option<CinemaMediaType>,
    ) {
        if !CINEMA_PLATFORMS.iter().any(|p| p.id == platform_id) {
            return;
        }
        self.cinema_rail_visible_limits
            .write()
            .remove("rail-platform");
        let cache_key = format!("{platform_id}:{nav_key}");
        let req_seq = self.platform_req_seq.peek().wrapping_add(1);
        self.platform_req_seq.set(req_seq);
        self.selected_platform_id.set(Some(platform_id.clone()));
        self.platform_media_filter.set(media_filter);
        self.cinema_rail_pages
            .write()
            .insert("rail-platform".to_owned(), 1);
        self.cinema_rail_loading
            .write()
            .insert("rail-platform".to_owned(), false);
        self.cinema_rail_exhausted
            .write()
            .insert("rail-platform".to_owned(), false);
        let _ = document::eval(
            "window.__saveroResetRail && window.__saveroResetRail('rail-platform');",
        );

        if let Some(cached) = self.platform_catalog_cache.peek().get(&cache_key).cloned()
            && !cached.is_empty()
        {
            self.platform_items.set(cached);
            self.platform_loading.set(false);
            let _ = document::eval(
                "requestAnimationFrame(function(){ window.__saveroSyncRailFades && window.__saveroSyncRailFades(); });",
            );
            return;
        }

        // Immediately clear stale platform items so cards from the previous network NEVER stick!
        self.platform_items.set(Vec::new());
        self.platform_loading.set(true);
        let tmdb = (self.tmdb)();
        spawn(async move {
            let mut found = tmdb
                .discover_platform_page(&platform_id, media_filter, 1)
                .await
                .unwrap_or_default();
            if *self.platform_req_seq.peek() != req_seq {
                return;
            }
            if !found.is_empty() {
                let enriched = tmdb.enrich_catalog_artworks(&found, 14).await;
                if *self.platform_req_seq.peek() != req_seq {
                    return;
                }
                if !enriched.is_empty() {
                    stamp_enriched_artworks(&mut found, &enriched);
                    self.card_artworks.write().extend(enriched);
                }
                self.platform_catalog_cache
                    .write()
                    .insert(cache_key, found.clone());
                self.platform_items.set(found);
            }
            self.platform_loading.set(false);
            let _ = document::eval(
                "requestAnimationFrame(function(){ window.__saveroSyncRailFades && window.__saveroSyncRailFades(); });",
            );
        });
    }

    /// Quietly prefetches the top partner platforms into cache so switching studio logos feels 0ms.
    pub fn prefetch_popular_platforms(mut self, skip_id: String) {
        let tmdb = (self.tmdb)();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(1800)).await;
            for pid in ["netflix", "disney", "max", "prime", "appletv"] {
                if pid == skip_id {
                    continue;
                }
                let ck = format!("{pid}:all");
                if self.platform_catalog_cache.peek().contains_key(&ck) {
                    continue;
                }
                if let Ok(mut items) = tmdb.discover_platform_page(pid, None, 1).await
                    && !items.is_empty()
                {
                    let enriched = tmdb.enrich_catalog_artworks(&items, 10).await;
                    if !enriched.is_empty() {
                        stamp_enriched_artworks(&mut items, &enriched);
                        self.card_artworks.write().extend(enriched);
                    }
                    self.platform_catalog_cache.write().insert(ck, items);
                }
                tokio::time::sleep(std::time::Duration::from_millis(320)).await;
            }
        });
    }

    /// Loads curated TMDB titles matching an emotional `CinemaMoodPreset` (auto couple mood or chip).
    pub fn load_mood_catalog(
        mut self,
        mood: CinemaMoodPreset,
        media_filter: Option<CinemaMediaType>,
    ) {
        if media_filter.is_none()
            && *self.cinema_mood_loaded_for.peek() == Some(mood)
            && (*self.cinema_mood_loading.peek() || !self.cinema_mood_items.peek().is_empty())
        {
            return;
        }
        self.cinema_rail_visible_limits.write().remove("rail-mood");
        self.cinema_mood_loaded_for.set(Some(mood));
        self.cinema_mood_loading.set(true);
        self.cinema_rail_pages
            .write()
            .insert("rail-mood".to_owned(), 1);
        self.cinema_rail_loading
            .write()
            .insert("rail-mood".to_owned(), false);
        self.cinema_rail_exhausted
            .write()
            .insert("rail-mood".to_owned(), false);
        let _ =
            document::eval("window.__saveroResetRail && window.__saveroResetRail('rail-mood');");
        let tmdb = (self.tmdb)();
        spawn(async move {
            if let Ok(mut items) = tmdb.discover_by_mood_page(mood, media_filter, 1).await
                && !items.is_empty()
            {
                let missing: Vec<CinemaCatalogItem> = {
                    let cache = self.card_artworks.peek();
                    stamp_enriched_artworks(&mut items, &cache);
                    items
                        .iter()
                        .take(14)
                        .filter(|it| !cache.contains_key(&(it.media_type, it.tmdb_id)))
                        .cloned()
                        .collect()
                };
                if !missing.is_empty() {
                    let enriched = tmdb.enrich_catalog_artworks(&missing, 14).await;
                    if !enriched.is_empty() {
                        stamp_enriched_artworks(&mut items, &enriched);
                        self.card_artworks.write().extend(enriched);
                    }
                }
                self.cinema_mood_items.set(items);
            }
            self.cinema_mood_loading.set(false);
            let _ = document::eval(
                "requestAnimationFrame(function(){ window.__saveroSyncRailFades && window.__saveroSyncRailFades(); });",
            );
        });
    }

    /// Initial number of cards mounted per horizontal Cinema rail (5 visible + 3 right-edge buffer).
    /// Expanding progressively (+10 on right scroll/arrow) trims ~120–180 MB of idle DOM/image RAM!
    pub const INITIAL_RAIL_WINDOW: usize = 8;

    #[must_use]
    pub fn rail_visible_limit(&self, rail_id: &str) -> usize {
        *self
            .cinema_rail_visible_limits
            .read()
            .get(rail_id)
            .unwrap_or(&Self::INITIAL_RAIL_WINDOW)
    }

    /// On-demand progressive rail windowing + horizontal infinite scroll pagination triggered when
    /// the user scrolls near the right edge of any Cinema catalog row. Capped at 5 pages (~85–100
    /// titles) for lean memory usage.
    pub fn load_more_for_rail(mut self, rail_id: String) {
        const MAX_PAGES: u32 = 5;
        let local_total = match rail_id.as_str() {
            "rail-platform" => self.platform_items.peek().len(),
            "rail-mood" => self.cinema_mood_items.peek().len(),
            "rail-seasonal" => self.seasonal_items.peek().len(),
            "rail-because" => self.cinema_because_items.peek().len(),
            "rail-trending" => self.trending_movies.peek().len() + self.trending_tv.peek().len(),
            "rail-tv" => self.trending_tv.peek().len(),
            "rail-movies" => self.trending_movies.peek().len(),
            "rail-anime" => self.popular_anime.peek().len(),
            "rail-mylist" => self.my_list.peek().len(),
            "rail-cw" => self.continue_watching.peek().len(),
            _ => usize::MAX,
        };
        let cur_vis = *self
            .cinema_rail_visible_limits
            .peek()
            .get(&rail_id)
            .unwrap_or(&Self::INITIAL_RAIL_WINDOW);
        if cur_vis < local_total {
            let next_vis = cur_vis.saturating_add(10);
            self.cinema_rail_visible_limits
                .write()
                .insert(rail_id.clone(), next_vis);
            let _ = document::eval(
                "requestAnimationFrame(function(){ window.__saveroSyncRailFades && window.__saveroSyncRailFades(); });",
            );
            // If plenty of already-fetched local cards remain buffered to the right, stop here!
            if next_vis.saturating_add(4) < local_total {
                return;
            }
        }

        if !matches!(
            rail_id.as_str(),
            "rail-platform"
                | "rail-mood"
                | "rail-seasonal"
                | "rail-because"
                | "rail-trending"
                | "rail-tv"
                | "rail-movies"
                | "rail-anime"
        ) {
            return;
        }
        if *self
            .cinema_rail_loading
            .peek()
            .get(&rail_id)
            .unwrap_or(&false)
            || *self
                .cinema_rail_exhausted
                .peek()
                .get(&rail_id)
                .unwrap_or(&false)
        {
            return;
        }
        let cur_page = *self.cinema_rail_pages.peek().get(&rail_id).unwrap_or(&1);
        if cur_page >= MAX_PAGES {
            self.cinema_rail_exhausted.write().insert(rail_id, true);
            return;
        }
        let next_page = cur_page + 1;
        self.cinema_rail_loading
            .write()
            .insert(rail_id.clone(), true);

        let tmdb = (self.tmdb)();
        let plat_id = self
            .selected_platform_id
            .peek()
            .clone()
            .unwrap_or_else(|| "netflix".to_owned());
        let plat_filter = *self.platform_media_filter.peek();
        let plat_seq = *self.platform_req_seq.peek();
        let active_mood = self
            .cinema_selected_mood
            .peek()
            .unwrap_or_else(|| CinemaMoodPreset::from_couple_mood_slug(&self.my_mood.peek()));
        let season = *self.active_season.peek();
        let because_src = *self.cinema_because_source.peek();

        spawn(async move {
            let mut appended_any = false;

            let append_dedup = |dst: &mut Vec<CinemaCatalogItem>,
                                incoming: Vec<CinemaCatalogItem>|
             -> Vec<CinemaCatalogItem> {
                let mut newly = Vec::new();
                for it in incoming {
                    if !dst
                        .iter()
                        .any(|x| x.tmdb_id == it.tmdb_id && x.media_type == it.media_type)
                    {
                        newly.push(it.clone());
                        dst.push(it);
                    }
                }
                newly
            };

            let enrich_and_stamp = |mut incoming: Vec<CinemaCatalogItem>,
                                    tmdb_c: TmdbCinemaClient| async move {
                if !incoming.is_empty() {
                    let enriched = tmdb_c.enrich_catalog_artworks(&incoming, 12).await;
                    if !enriched.is_empty() {
                        stamp_enriched_artworks(&mut incoming, &enriched);
                        return (incoming, enriched);
                    }
                }
                (incoming, HashMap::new())
            };

            match rail_id.as_str() {
                "rail-platform" => {
                    if let Ok(more) = tmdb
                        .discover_platform_page(&plat_id, plat_filter, next_page)
                        .await
                        && *self.platform_req_seq.peek() == plat_seq
                    {
                        let (stamped, enriched) = enrich_and_stamp(more, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let newly = {
                            let mut w = self.platform_items.write();
                            append_dedup(&mut w, stamped)
                        };
                        appended_any = !newly.is_empty();
                    }
                }
                "rail-mood" => {
                    if let Ok(more) = tmdb
                        .discover_by_mood_page(active_mood, None, next_page)
                        .await
                    {
                        let (stamped, enriched) = enrich_and_stamp(more, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let newly = {
                            let mut w = self.cinema_mood_items.write();
                            append_dedup(&mut w, stamped)
                        };
                        appended_any = !newly.is_empty();
                    }
                }
                "rail-seasonal" => {
                    if let Ok(more) = tmdb.fetch_seasonal_catalog_page(season, next_page).await {
                        let (stamped, enriched) = enrich_and_stamp(more, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let newly = {
                            let mut w = self.seasonal_items.write();
                            append_dedup(&mut w, stamped)
                        };
                        appended_any = !newly.is_empty();
                    }
                }
                "rail-because" => {
                    if let Some((mt, tid)) = because_src
                        && let Ok(more) = tmdb
                            .fetch_recommendations_for_page(mt, tid, next_page)
                            .await
                    {
                        let (stamped, enriched) = enrich_and_stamp(more, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let newly = {
                            let mut w = self.cinema_because_items.write();
                            append_dedup(&mut w, stamped)
                        };
                        appended_any = !newly.is_empty();
                    }
                }
                "rail-movies" => {
                    if let Ok(more) = tmdb
                        .fetch_trending_page(CinemaMediaType::Movie, next_page)
                        .await
                    {
                        let (stamped, enriched) = enrich_and_stamp(more, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let newly = {
                            let mut w = self.trending_movies.write();
                            append_dedup(&mut w, stamped)
                        };
                        appended_any = !newly.is_empty();
                    }
                }
                "rail-tv" => {
                    if let Ok(more) = tmdb
                        .fetch_trending_page(CinemaMediaType::Tv, next_page)
                        .await
                    {
                        let (stamped, enriched) = enrich_and_stamp(more, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let newly = {
                            let mut w = self.trending_tv.write();
                            append_dedup(&mut w, stamped)
                        };
                        appended_any = !newly.is_empty();
                    }
                }
                "rail-trending" => {
                    let (m_res, t_res) = tokio::join!(
                        tmdb.fetch_trending_page(CinemaMediaType::Movie, next_page),
                        tmdb.fetch_trending_page(CinemaMediaType::Tv, next_page),
                    );
                    if let Ok(more_m) = m_res {
                        let (stamped, enriched) = enrich_and_stamp(more_m, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let nm = {
                            let mut w = self.trending_movies.write();
                            append_dedup(&mut w, stamped)
                        };
                        if !nm.is_empty() {
                            appended_any = true;
                        }
                    }
                    if let Ok(more_t) = t_res {
                        let (stamped, enriched) = enrich_and_stamp(more_t, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let nt = {
                            let mut w = self.trending_tv.write();
                            append_dedup(&mut w, stamped)
                        };
                        if !nt.is_empty() {
                            appended_any = true;
                        }
                    }
                }
                "rail-anime" => {
                    if let Ok(more) = tmdb.fetch_popular_anime_page(next_page).await {
                        let (stamped, enriched) = enrich_and_stamp(more, tmdb.clone()).await;
                        if !enriched.is_empty() {
                            self.card_artworks.write().extend(enriched);
                        }
                        let newly = {
                            let mut w = self.popular_anime.write();
                            append_dedup(&mut w, stamped)
                        };
                        appended_any = !newly.is_empty();
                    }
                }
                _ => {}
            }

            if appended_any {
                self.cinema_rail_pages
                    .write()
                    .insert(rail_id.clone(), next_page);
                let prev_vis = *self
                    .cinema_rail_visible_limits
                    .peek()
                    .get(&rail_id)
                    .unwrap_or(&Self::INITIAL_RAIL_WINDOW);
                self.cinema_rail_visible_limits
                    .write()
                    .insert(rail_id.clone(), prev_vis.saturating_add(16));
                if next_page >= MAX_PAGES {
                    self.cinema_rail_exhausted
                        .write()
                        .insert(rail_id.clone(), true);
                }
            } else {
                self.cinema_rail_exhausted
                    .write()
                    .insert(rail_id.clone(), true);
            }
            self.cinema_rail_loading.write().insert(rail_id, false);
            let _ = document::eval(
                "requestAnimationFrame(function(){ window.__saveroSyncRailFades && window.__saveroSyncRailFades(); });",
            );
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
            anime_audio: item.anime_audio.map(|a| a.as_str().to_owned()),
            provider_id: self.active_provider.peek().as_str().to_owned(),
            position_sec: (*self.cinema_current_sec.peek()).max(0.0),
            anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
            is_playing: !*self.cinema_is_paused.peek(),
            reaction_emoji: None,
            updated_by: prof.as_str().to_owned(),
            sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
            buffering: Some(*self.cinema_buffering.peek()),
            buffered_ahead_sec: None,
            playback_rate: Some(*self.cinema_playback_rate.peek()),
            client_rtt_ms: *self.watch_together_rtt_ms.peek(),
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
                anime_audio: item.anime_audio.map(|a| a.as_str().to_owned()),
                provider_id: (self.active_provider)().as_str().to_owned(),
                position_sec: (self.cinema_current_sec)(),
                anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                is_playing: !(self.cinema_is_paused)(),
                reaction_emoji: Some(em),
                updated_by: prof.as_str().to_owned(),
                sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
                buffering: None,
                buffered_ahead_sec: None,
                playback_rate: None,
                client_rtt_ms: None,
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
            self.boot_stage_label
                .set("Memuat profil & preferensi…".to_owned());
            self.boot_progress_pct.set(44);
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
                    self.boot_stage_label
                        .set("Menyinkronkan pesan, streak & Cinema…".to_owned());
                    self.boot_progress_pct.set(74);
                    self.start_realtime_and_load_all(supa, prof).await;
                    self.boot_stage_label
                        .set("Ruang kita siap dibuka".to_owned());
                    self.boot_progress_pct.set(100);
                    tokio::time::sleep(std::time::Duration::from_millis(240)).await;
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
                                self.continue_watching.set(rows.clone());
                                self.hydrate_continue_watching_media(rows);
                            }
                        }
                        "cinema_watch_sessions" => {
                            let tok = self
                                .session
                                .peek()
                                .as_ref()
                                .map(|s| s.access_token.clone())
                                .unwrap_or_default();
                            if let Ok(Some(sess)) =
                                supa_rt.fetch_latest_active_watch_session(&tok).await
                                && !sess.updated_by.eq_ignore_ascii_case(prof.as_str())
                                && self.watch_together_session_id.peek().as_deref()
                                    == Some(sess.id.as_str())
                                && sess.status == "ended"
                            {
                                self.watch_together_session_id.set(None);
                                self.watch_together_partner_buffering.set(None);
                                self.watch_together_paused_by_partner_buffer.set(false);
                                self.show_toast(format!(
                                    "{} mengakhiri sesi Nonton Bareng",
                                    sess.updated_by
                                ));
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
                            if let Ok(rows) = supa_rt.load_daily_checkins(400).await {
                                self.daily_checkins.set(rows);
                            }
                        }
                        "profile_daily_heart_progress" => {
                            let today_jkt = Self::jakarta_today_ymd();
                            let (today_res, hist_res) = tokio::join!(
                                supa_rt.load_heart_progress(&today_jkt),
                                supa_rt.load_daily_heart_history(400),
                            );
                            if let Ok(rows) = today_res {
                                self.heart_progress.set(rows);
                            }
                            if let Ok(hist) = hist_res {
                                self.daily_heart_history.set(hist);
                            }
                        }
                        "streak_restores" => {
                            if let Ok(rows) = supa_rt.load_streak_restores(50).await {
                                self.streak_restores.set(rows);
                            }
                        }
                        "work_shifts" => {
                            if let Ok(rows) = supa_rt.load_work_shifts().await {
                                self.work_shifts.set(rows);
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

        // 2. Non-Blocking Parallel Boot: Chat, Music, Supabase Cinema, TMDB Cinema (2-Wave),
        //    Provider Probes, and Us/Agenda ALL launch concurrently — ZERO sequential waterfall!
        let supa_chat = supa.clone();
        spawn(async move {
            self.reload_chat(&supa_chat, prof).await;
        });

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

        // 2A. Fast-Path Supabase Cinema (Continue Watching, My List, Latest Comments, "Karena baru nonton")
        //     Runs completely independent of TMDB trending so Continue Watching lands in <400ms!
        let s_cin = supa.clone();
        let tmdb_supa = (self.tmdb)();
        spawn(async move {
            let (cw_res, ml_res, cm_res, rec_res, theat_res) = tokio::join!(
                s_cin.load_cinema_watch_progress(40),
                s_cin.load_cinema_my_list(),
                s_cin.load_latest_cinema_comments(24),
                s_cin.load_cinema_recently_added(),
                s_cin.load_cinema_theatrical_id(),
            );
            let cw_list = cw_res.unwrap_or_default();
            let mut ml_list = ml_res.unwrap_or_default();
            let cm_list = cm_res.unwrap_or_default();
            if let Ok((rec_movies, rec_series)) = rec_res {
                if !rec_movies.is_empty() {
                    self.recently_added_movies.set(rec_movies);
                }
                if !rec_series.is_empty() {
                    self.recently_added_series.set(rec_series);
                }
            }
            if let Ok(theat_rows) = theat_res
                && !theat_rows.is_empty()
            {
                let map: HashMap<i64, CinemaTheatricalEntry> = theat_rows
                    .into_iter()
                    .map(|entry| (entry.tmdb_id, entry))
                    .collect();
                self.theatrical_id_map.set(map);
            }

            // Enrich ONLY visible Continue Watching + My List cards not yet in card_artworks cache
            let mut supa_batch: Vec<CinemaCatalogItem> = Vec::with_capacity(20);
            {
                let cached = self.card_artworks.peek();
                stamp_enriched_artworks(&mut ml_list, &cached);
                for row in cw_list.iter().take(10) {
                    if let Some(tid) = row.tmdb_id.filter(|id| *id > 0) {
                        let mt = CinemaMediaType::from_db(&row.media_type);
                        if cached.contains_key(&(mt, tid)) {
                            continue;
                        }
                        supa_batch.push(CinemaCatalogItem {
                            tmdb_id: tid,
                            media_type: mt,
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
                            quality_label: None,
                            latest_season: None,
                            latest_episode: None,
                        });
                    }
                }
                for ml_item in ml_list.iter().take(8) {
                    if !cached.contains_key(&(ml_item.media_type, ml_item.tmdb_id)) {
                        supa_batch.push(ml_item.clone());
                    }
                }
            }
            if !supa_batch.is_empty() {
                let enriched = tmdb_supa
                    .enrich_catalog_artworks_budgeted(&supa_batch, 16, 3200)
                    .await;
                if !enriched.is_empty() {
                    stamp_enriched_artworks(&mut ml_list, &enriched);
                    self.card_artworks.write().extend(enriched);
                }
            }

            if !cw_list.is_empty() {
                self.continue_watching.set(cw_list.clone());
                self.hydrate_continue_watching_media(cw_list.clone());
            }
            if !ml_list.is_empty() {
                self.my_list.set(ml_list.clone());
            }
            if !cm_list.is_empty() {
                self.latest_comments.set(cm_list);
            }

            // Persist fresh CW / My List / Recently Added / Theatrical into SWR disk cache
            let plat_map: HashMap<String, Vec<CinemaCatalogItem>> = self
                .platform_catalog_cache
                .peek()
                .iter()
                .filter_map(|(k, v)| {
                    k.strip_suffix(":all")
                        .map(|pid| (pid.to_owned(), v.clone()))
                })
                .collect();
            let active_seas = *self.active_season.peek();
            let snap = storage::CinemaHomeDiskCache {
                saved_at_sec: chrono::Utc::now().timestamp(),
                synced_day: None,
                trending_movies: self.trending_movies.peek().clone(),
                trending_tv: self.trending_tv.peek().clone(),
                popular_anime: self.popular_anime.peek().clone(),
                platform_catalogs: plat_map,
                seasonal_id: (active_seas != SeasonalThemeKind::None)
                    .then(|| active_seas.id().to_owned()),
                seasonal_items: self.seasonal_items.peek().clone(),
                continue_watching: self.continue_watching.peek().clone(),
                my_list: self.my_list.peek().clone(),
                recently_added_movies: self.recently_added_movies.peek().clone(),
                recently_added_series: self.recently_added_series.peek().clone(),
                theatrical_id: self.theatrical_id_map.peek().values().cloned().collect(),
            };
            tokio::task::spawn_blocking(move || storage::save_cinema_home_cache(&snap));

            // Weapon #2: Hydrate "Karena kalian baru nonton [Judul]" from latest Continue Watching entry
            if let Some(latest_cw) = cw_list.first().cloned()
                && let Some(tid) = latest_cw.tmdb_id.filter(|&id| id > 0)
            {
                let mt = CinemaMediaType::from_db(&latest_cw.media_type);
                let because_title = latest_cw.title.clone();
                if let Ok(mut sim_items) = tmdb_supa.fetch_recommendations_for(mt, tid).await
                    && !sim_items.is_empty()
                {
                    let enriched = tmdb_supa
                        .enrich_catalog_artworks_budgeted(&sim_items, 10, 3500)
                        .await;
                    if !enriched.is_empty() {
                        stamp_enriched_artworks(&mut sim_items, &enriched);
                        self.card_artworks.write().extend(enriched);
                    }
                    self.cinema_because_title.set(Some(because_title));
                    self.cinema_because_source.set(Some((mt, tid)));
                    self.cinema_because_items.set(sim_items);
                }
            }
        });

        // 2B. Server-First 1-Query Daily Cinema Home Loader (`public.cinema_home_shelves`):
        //     - Fetches ALL 11 pre-enriched shelves (Movies, TV, Anime, Seasonal Holiday, and ALL 7
        //       Studios + titled backdrops, logos, trailers, certifications, runtime & genres) in
        //       ONE single Supabase GET -> eliminates 90–140 startup TMDB HTTP calls!
        //     - Gracefully falls back to 2-wave live TMDB only if the server snapshot is empty/offline.
        let supa_shelves = supa.clone();
        let tmdb = (self.tmdb)();
        spawn(async move {
            let default_plat = self
                .selected_platform_id
                .peek()
                .clone()
                .unwrap_or_else(|| "netflix".to_owned());

            if let Ok(shelves) = supa_shelves.load_cinema_home_shelves().await
                && (!shelves.trending_movies.is_empty() || !shelves.trending_tv.is_empty())
            {
                // Commit ALL pre-enriched artworks in ONE single write + persist to disk!
                if !shelves.artworks.is_empty() {
                    let mut w = self.card_artworks.write();
                    w.extend(shelves.artworks);
                    let art_snap = w.clone();
                    drop(w);
                    tokio::task::spawn_blocking(move || {
                        storage::save_card_artworks_cache(&art_snap);
                    });
                }

                // Hydrate ALL 7 studio tabs into instant 0ms in-memory cache!
                if !shelves.platform_catalogs.is_empty() {
                    {
                        let mut pcache = self.platform_catalog_cache.write();
                        for (pid, items) in &shelves.platform_catalogs {
                            if !items.is_empty() {
                                pcache.insert(format!("{pid}:all"), items.clone());
                            }
                        }
                    }
                    if let Some(items) = shelves.platform_catalogs.get(&default_plat)
                        && !items.is_empty()
                    {
                        self.platform_items.set(items.clone());
                        self.platform_loading.set(false);
                    }
                }

                // Hydrate calendar-matching seasonal shelf BEFORE calling refresh_seasonal_theme()
                // so seasonal Canvas snow starts with ZERO extra TMDB requests!
                let cur_season = *self.active_season.peek();
                if cur_season != SeasonalThemeKind::None
                    && shelves.seasonal_id.as_deref() == Some(cur_season.id())
                    && !shelves.seasonal_items.is_empty()
                {
                    self.seasonal_items.set(shelves.seasonal_items.clone());
                }

                if !shelves.trending_movies.is_empty() {
                    self.trending_movies.set(shelves.trending_movies.clone());
                }
                if !shelves.trending_tv.is_empty() {
                    self.trending_tv.set(shelves.trending_tv.clone());
                }
                if !shelves.popular_anime.is_empty() {
                    self.popular_anime.set(shelves.popular_anime.clone());
                }

                self.refresh_seasonal_theme();
                if self.platform_items.peek().is_empty() {
                    self.load_platform_catalog(default_plat.clone(), "all", None);
                }
                let initial_mood = (self.cinema_selected_mood)().unwrap_or_else(|| {
                    CinemaMoodPreset::from_couple_mood_slug(&self.my_mood.peek())
                });
                self.load_mood_catalog(initial_mood, None);

                let snap = storage::CinemaHomeDiskCache {
                    saved_at_sec: chrono::Utc::now().timestamp(),
                    synced_day: (!shelves.synced_day.is_empty()).then_some(shelves.synced_day),
                    trending_movies: shelves.trending_movies,
                    trending_tv: shelves.trending_tv,
                    popular_anime: shelves.popular_anime,
                    platform_catalogs: shelves.platform_catalogs,
                    seasonal_id: shelves.seasonal_id,
                    seasonal_items: shelves.seasonal_items,
                    continue_watching: self.continue_watching.peek().clone(),
                    my_list: self.my_list.peek().clone(),
                    recently_added_movies: self.recently_added_movies.peek().clone(),
                    recently_added_series: self.recently_added_series.peek().clone(),
                    theatrical_id: self.theatrical_id_map.peek().values().cloned().collect(),
                };
                tokio::task::spawn_blocking(move || storage::save_cinema_home_cache(&snap));
                let _ = document::eval(
                    "requestAnimationFrame(function(){ window.__saveroSyncRailFades && window.__saveroSyncRailFades(); });",
                );
                return;
            }

            // Fallback path (only if `cinema_home_shelves` is empty or temporarily unreachable)
            let is_cold_screen =
                self.trending_movies.peek().is_empty() && self.trending_tv.peek().is_empty();

            let (m_res, tv_res) = tokio::join!(
                tmdb.fetch_trending(CinemaMediaType::Movie),
                tmdb.fetch_trending(CinemaMediaType::Tv),
            );
            let mut movies_list = m_res.unwrap_or_default();
            let mut tv_list = tv_res.unwrap_or_default();

            {
                let cached = self.card_artworks.peek().clone();
                if !cached.is_empty() {
                    stamp_enriched_artworks(&mut movies_list, &cached);
                    stamp_enriched_artworks(&mut tv_list, &cached);
                }
            }

            if is_cold_screen {
                let mut wave1: Vec<CinemaCatalogItem> = Vec::with_capacity(12);
                wave1.extend(movies_list.iter().take(6).cloned());
                wave1.extend(tv_list.iter().take(6).cloned());
                if !wave1.is_empty() {
                    let enriched1 = tmdb
                        .enrich_catalog_artworks_budgeted(&wave1, 12, 3200)
                        .await;
                    if !enriched1.is_empty() {
                        stamp_enriched_artworks(&mut movies_list, &enriched1);
                        stamp_enriched_artworks(&mut tv_list, &enriched1);
                        self.card_artworks.write().extend(enriched1);
                    }
                }
                if !movies_list.is_empty() {
                    self.trending_movies.set(movies_list.clone());
                }
                if !tv_list.is_empty() {
                    self.trending_tv.set(tv_list.clone());
                }
            }

            self.load_platform_catalog(default_plat.clone(), "all", None);
            let initial_mood = (self.cinema_selected_mood)()
                .unwrap_or_else(|| CinemaMoodPreset::from_couple_mood_slug(&self.my_mood.peek()));
            self.load_mood_catalog(initial_mood, None);
            self.refresh_seasonal_theme();

            let mut anime_list = tmdb.fetch_popular_anime().await.unwrap_or_default();
            let mut wave2: Vec<CinemaCatalogItem> = Vec::with_capacity(38);
            if is_cold_screen {
                wave2.extend(movies_list.iter().skip(6).take(10).cloned());
                wave2.extend(tv_list.iter().skip(6).take(10).cloned());
            } else {
                wave2.extend(movies_list.iter().take(16).cloned());
                wave2.extend(tv_list.iter().take(16).cloned());
            }
            wave2.extend(anime_list.iter().take(10).cloned());
            if !wave2.is_empty() {
                let enriched2 = tmdb
                    .enrich_catalog_artworks_budgeted(&wave2, 36, 4200)
                    .await;
                if !enriched2.is_empty() {
                    stamp_enriched_artworks(&mut movies_list, &enriched2);
                    stamp_enriched_artworks(&mut tv_list, &enriched2);
                    stamp_enriched_artworks(&mut anime_list, &enriched2);
                    self.card_artworks.write().extend(enriched2);
                }
            }

            if !movies_list.is_empty() {
                self.trending_movies.set(movies_list.clone());
            }
            if !tv_list.is_empty() {
                self.trending_tv.set(tv_list.clone());
            }
            if !anime_list.is_empty() {
                self.popular_anime.set(anime_list.clone());
            }

            let snap = storage::CinemaHomeDiskCache {
                saved_at_sec: chrono::Utc::now().timestamp(),
                synced_day: None,
                trending_movies: movies_list,
                trending_tv: tv_list,
                popular_anime: anime_list,
                platform_catalogs: HashMap::new(),
                seasonal_id: None,
                seasonal_items: Vec::new(),
                continue_watching: self.continue_watching.peek().clone(),
                my_list: self.my_list.peek().clone(),
                recently_added_movies: self.recently_added_movies.peek().clone(),
                recently_added_series: self.recently_added_series.peek().clone(),
                theatrical_id: self.theatrical_id_map.peek().values().cloned().collect(),
            };
            tokio::task::spawn_blocking(move || storage::save_cinema_home_cache(&snap));

            self.prefetch_popular_platforms(default_plat);
        });

        // Concurrent Streaming Provider CDN Latency Prober (shows real ms ping & recommends fastest server!)
        let tmdb_probe = (self.tmdb)();
        spawn(async move {
            let health = tmdb_probe.probe_all_providers().await;
            self.provider_health.set(health);
        });

        let s3 = supa.clone();
        spawn(async move {
            let today = Self::jakarta_today_ymd();
            let (ch_res, hp_res, hh_res, sr_res, gal_res, sh_res, rem_res, cyc_res, wl_res) = tokio::join!(
                s3.load_daily_checkins(400),
                s3.load_heart_progress(&today),
                s3.load_daily_heart_history(400),
                s3.load_streak_restores(50),
                s3.load_gallery_memories(40),
                s3.load_work_shifts(),
                s3.load_reminders(),
                s3.load_cycle_records(),
                s3.load_wishlist_places(),
            );
            if let Ok(ch) = ch_res {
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
            if let Ok(hp) = hp_res {
                self.heart_progress.set(hp);
            }
            if let Ok(hh) = hh_res {
                self.daily_heart_history.set(hh);
            }
            if let Ok(sr) = sr_res {
                self.streak_restores.set(sr);
            }
            if let Ok(gal) = gal_res {
                self.gallery_memories.set(gal);
            }
            if let Ok(sh) = sh_res {
                self.work_shifts.set(sh);
            }
            if let Ok(rem) = rem_res {
                self.reminders.set(rem);
            }
            if let Ok(cyc) = cyc_res {
                self.cycles.set(cyc);
            }
            if let Ok(wl) = wl_res {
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
            "cinema_danmaku_delete" => {
                if let Some(del_id) = payload.get("id").and_then(|v| v.as_str()) {
                    self.cinema_danmaku_rows.write().retain(|r| r.id != del_id);
                }
            }
            "cinema_danmaku_pin" => {
                if let (Some(pin_id), Some(is_p)) = (
                    payload.get("id").and_then(|v| v.as_str()),
                    payload.get("is_pinned").and_then(|v| v.as_bool()),
                ) && let Some(row) = self
                    .cinema_danmaku_rows
                    .write()
                    .iter_mut()
                    .find(|r| r.id == pin_id)
                {
                    row.is_pinned = is_p;
                }
            }
            "cinema_danmaku_clear_profile" => {
                if let (Some(prof), Some(mt), Some(eid), Some(active)) = (
                    payload.get("profile").and_then(|v| v.as_str()),
                    payload.get("media_type").and_then(|v| v.as_str()),
                    payload.get("external_id").and_then(|v| v.as_str()),
                    (self.active_playback)(),
                ) {
                    let s = payload.get("season").and_then(|v| v.as_i64()).unwrap_or(1) as i32;
                    let e = payload.get("episode").and_then(|v| v.as_i64()).unwrap_or(1) as i32;
                    if mt == active.media_type.as_str()
                        && eid == active.external_id()
                        && s == active.season.max(1)
                        && e == active.episode.max(1)
                    {
                        self.cinema_danmaku_rows
                            .write()
                            .retain(|r| !r.profile.eq_ignore_ascii_case(prof));
                    }
                }
            }
            "cinema_watch_presence" => {
                if let Ok(pkt) = serde_json::from_value::<CinemaWatchPresencePacket>(payload)
                    && !pkt.profile.eq_ignore_ascii_case(my_profile.as_str())
                {
                    self.watch_together_partner_presence.set(Some(pkt));
                }
            }
            "cinema_watch_sync" => {
                if let Ok(pkt) = serde_json::from_value::<WatchTogetherPacket>(payload)
                    && !pkt.updated_by.eq_ignore_ascii_case(my_profile.as_str())
                {
                    let now_ms = chrono::Utc::now().timestamp_millis() as f64;
                    let active_sid = self.watch_together_session_id.peek().clone();
                    let same_session = active_sid.as_deref() == Some(pkt.session_id.as_str());
                    let drift_tol = self.prefs.peek().watch_party_drift_tolerance_sec.clamp(0.8, 5.0);
                    let auto_wait = self.prefs.peek().watch_party_auto_wait_buffering;

                    if let Some(emoji) = pkt.reaction_emoji {
                        self.trigger_cinema_reaction(&emoji, false);
                        self.show_toast(format!("{}: {emoji}", pkt.updated_by));
                    } else {
                        match pkt.action.as_str() {
                            "open" | "auto_open_call" => {
                                let in_call = self
                                    .active_call
                                    .peek()
                                    .as_ref()
                                    .is_some_and(|c| c.status == "active");
                                let auto_join = pkt.action == "auto_open_call"
                                    || same_session
                                    || (in_call && self.prefs.peek().watch_party_auto_join_in_call)
                                    || self.active_playback.peek().is_none();
                                if auto_join {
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
                                        anime_audio: pkt.anime_audio.as_deref().map(savero_core::models::AnimeAudioTrack::from_db),
                                        start_at_seconds: pkt.position_sec,
                                    };
                                    self.watch_together_session_id.set(Some(pkt.session_id));
                                    self.watch_together_invite_banner.set(None);
                                    self.active_provider
                                        .set(EmbedProviderId::from_db(&pkt.provider_id));
                                    self.arm_watch_party_remote_guard(2400);
                                    self.open_cinema_player(item, false);
                                    self.active_tab.set(DesktopTab::Cinema);
                                } else {
                                    self.watch_together_invite_banner.set(Some(pkt));
                                }
                            }
                            "sync" if same_session => {
                                let target = compute_watch_party_target_sec(
                                    pkt.position_sec,
                                    pkt.is_playing,
                                    pkt.anchor_ms,
                                    now_ms,
                                    *self.watch_together_rtt_ms.peek(),
                                );
                                let local_t = *self.cinema_current_sec.peek();
                                self.arm_watch_party_remote_guard(1400);
                                if should_seek_watch_party_drift(local_t, target, drift_tol) {
                                    self.cinema_seek(target);
                                }
                                let want_paused = !pkt.is_playing;
                                if *self.cinema_is_paused.peek() != want_paused {
                                    self.set_cinema_paused(want_paused);
                                }
                                if !want_paused {
                                    self.watch_together_partner_buffering.set(None);
                                    self.watch_together_paused_by_partner_buffer.set(false);
                                }
                            }
                            "request_sync" if same_session => {
                                self.broadcast_watch_party_action("sync", None, None);
                            }
                            "switch_provider" if same_session => {
                                let target_prov = EmbedProviderId::from_db(&pkt.provider_id);
                                if *self.active_provider.peek() != target_prov {
                                    self.arm_watch_party_remote_guard(2000);
                                    self.switch_cinema_provider(target_prov, true);
                                    self.show_toast(format!(
                                        "{} mengganti server ke {}",
                                        pkt.updated_by,
                                        target_prov.display_name()
                                    ));
                                }
                            }
                            "switch_episode" if same_session => {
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
                                    anime_audio: pkt.anime_audio.as_deref().map(savero_core::models::AnimeAudioTrack::from_db),
                                    start_at_seconds: pkt.position_sec,
                                };
                                self.arm_watch_party_remote_guard(2400);
                                self.open_cinema_player(item, false);
                            }
                            "buffering" if same_session && auto_wait => {
                                let partner_name = pkt.updated_by.clone();
                                self.watch_together_partner_buffering
                                    .set(Some(partner_name.clone()));
                                if !*self.cinema_is_paused.peek() {
                                    self.watch_together_paused_by_partner_buffer.set(true);
                                    self.arm_watch_party_remote_guard(1500);
                                    self.cinema_is_paused.set(true);
                                    let _ = document::eval(
                                        "window.__saveroCinemaCmd && window.__saveroCinemaCmd('pause');",
                                    );
                                }
                                // 25s stale safety watchdog in case partner disconnects mid-buffer
                                spawn(async move {
                                    tokio::time::sleep(std::time::Duration::from_secs(25)).await;
                                    if self.watch_together_partner_buffering.peek().as_deref()
                                        == Some(partner_name.as_str())
                                    {
                                        self.watch_together_partner_buffering.set(None);
                                        if *self.watch_together_paused_by_partner_buffer.peek() {
                                            self.watch_together_paused_by_partner_buffer.set(false);
                                            self.arm_watch_party_remote_guard(1200);
                                            self.set_cinema_paused(false);
                                        }
                                    }
                                });
                            }
                            "ready" if same_session => {
                                self.watch_together_partner_buffering.set(None);
                                let was_auto_paused =
                                    *self.watch_together_paused_by_partner_buffer.peek();
                                if was_auto_paused && !*self.cinema_buffering.peek() {
                                    let target = compute_watch_party_target_sec(
                                        pkt.position_sec,
                                        true,
                                        pkt.anchor_ms,
                                        now_ms,
                                        *self.watch_together_rtt_ms.peek(),
                                    );
                                    let local_t = *self.cinema_current_sec.peek();
                                    self.arm_watch_party_remote_guard(1600);
                                    if should_seek_watch_party_drift(local_t, target, drift_tol) {
                                        self.cinema_seek(target);
                                    }
                                    self.watch_together_paused_by_partner_buffer.set(false);
                                    self.set_cinema_paused(false);
                                    self.show_toast("Lanjut nonton bareng");
                                }
                            }
                            "ping" if same_session => {
                                if let Some(rt) = self.realtime_handle.peek().clone() {
                                    let mut pong = pkt.clone();
                                    pong.action = "pong".to_owned();
                                    pong.updated_by = my_profile.as_str().to_owned();
                                    if let Ok(val) = serde_json::to_value(pong) {
                                        rt.send_broadcast("cinema_watch_sync", val);
                                    }
                                }
                            }
                            "pong" if same_session => {
                                let rtt = (now_ms - pkt.sent_at_ms).clamp(10.0, 3000.0);
                                self.watch_together_rtt_ms.set(Some(rtt));
                            }
                            "leave" if same_session => {
                                self.watch_together_partner_buffering.set(None);
                                self.watch_together_paused_by_partner_buffer.set(false);
                                self.watch_together_partner_presence.set(None);
                                self.show_toast(format!(
                                    "{} keluar dari Nonton Bareng",
                                    pkt.updated_by
                                ));
                            }
                            _ => {}
                        }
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
    pub fn open_cinema_player(mut self, item: CinemaPlaybackItem, broadcast_if_together: bool) {
        if let Some(mut warn) = self.check_cam_warning_for(&item) {
            warn.broadcast_if_together = broadcast_if_together;
            self.cam_warning_modal.set(Some(warn));
            return;
        }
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
        let provider = prefs.preferred_provider;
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

        // Detect seamless in-place episode switch within the SAME series (preserves Fullscreen /
        // Theater mode, sidebar DOM, comments, and enables 0ms double-buffered preloaded crossfade!)
        let prev_playback = self.active_playback.peek().clone();
        let is_same_series_switch = prev_playback.as_ref().is_some_and(|cur| {
            cur.media_type != CinemaMediaType::Movie
                && cur.media_type == item.media_type
                && cur.tmdb_id.is_some()
                && cur.tmdb_id == item.tmdb_id
        });
        let hit_preloaded = is_same_series_switch
            && *self.cinema_preload_ready.peek()
            && self.cinema_preload_item.peek().as_ref().is_some_and(|p| {
                p.media_type == item.media_type
                    && p.tmdb_id == item.tmdb_id
                    && p.season == item.season
                    && p.episode == item.episode
            });

        self.active_provider.set(provider);
        if !is_same_series_switch {
            self.cinema_pip_mode.set(false);
            if *self.cinema_fullscreen.peek() {
                crate::apply_os_fullscreen(false);
            }
            self.cinema_fullscreen.set(false);
            // Always start fresh playback unmuted at 100% full volume (never muted!)
            self.cinema_muted.set(false);
            self.cinema_volume.set(1.0);
        }
        self.cinema_is_paused.set(false);
        self.cinema_buffering.set(false);
        self.cinema_provider_has_sub
            .set(provider.has_builtin_subtitles());
        self.cinema_sub_offset_sec.set(saved_offset);
        self.cinema_sub_scale.set(1.0);
        self.cinema_cloud_sub_sync.set(None);
        self.cinema_last_locked_cues.set(None);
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
        self.cinema_ai_sync_queued.set(false);
        self.cinema_ai_sync_lang.set(None);
        self.cinema_ai_sync_done_banner.set(false);
        self.cinema_ai_sync_attempts.set(0);
        self.cinema_ai_sync_cooldown_until_ms.set(0);
        self.cinema_captured_vtt_cues.set(Vec::new());
        self.cinema_captured_vtt_url.set(None);
        self.cinema_hls_source.set(None);
        self.cinema_hls_playlist_cache.set(None);
        self.cinema_hls_failed.set(false);
        self.cinema_break_check_inflight_key.set(String::new());
        let _ = document::eval(
            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('clearHlsCache');",
        );
        let safe_start = if item.start_at_seconds.is_finite() && item.start_at_seconds > 0.0 {
            item.start_at_seconds
        } else {
            0.0
        };
        self.cinema_watch_season.set(target_season);
        self.cinema_current_sec.set(safe_start);
        self.cinema_duration_sec.set(safe_start.max(60.0));
        self.cinema_buffered_sec.set(safe_start);
        self.cinema_video_height.set(0);
        self.cinema_available_qualities.set(Vec::new());

        let next_slot: u8;
        if hit_preloaded {
            let old_slot = *self.cinema_active_slot.peek();
            next_slot = if old_slot == 0 { 1 } else { 0 };
            if let Some(prev_pb) = prev_playback.clone() {
                self.cinema_outgoing_slot.set(Some((old_slot, prev_pb)));
            }
            self.cinema_active_slot.set(next_slot);
            self.cinema_preload_item.set(None);
            self.cinema_preload_ready.set(false);
            self.cinema_bridge_ready.set(true);
            self.cinema_frame_ready.set(true);
            let cur_vol = *self.cinema_volume.peek();
            let cur_muted = *self.cinema_muted.peek();
            let pref_q = prefs.preferred_quality.clone();
            let _ = document::eval(&format!(
                "window.__saveroResetCinemaPos && window.__saveroResetCinemaPos(0, {next_slot}, true, false);\
                 window.__saveroSwapActiveSlot && window.__saveroSwapActiveSlot({next_slot}, {cur_vol:.3}, {}, '{pref_q}');",
                if cur_muted { "true" } else { "false" }
            ));
            // Unload outgoing episode iframe cleanly once the 320ms visual crossfade finishes
            let cleanup_slot = old_slot;
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(380)).await;
                if self
                    .cinema_outgoing_slot
                    .peek()
                    .as_ref()
                    .is_some_and(|(s, _)| *s == cleanup_slot)
                {
                    self.cinema_outgoing_slot.set(None);
                }
            });
        } else {
            next_slot = if is_same_series_switch {
                *self.cinema_active_slot.peek()
            } else {
                0
            };
            self.cinema_active_slot.set(next_slot);
            self.cinema_preload_item.set(None);
            self.cinema_preload_ready.set(false);
            self.cinema_outgoing_slot.set(None);
            self.cinema_bridge_ready.set(false);
            self.cinema_frame_ready.set(false);
        }

        self.cinema_needs_user_play.set(false);
        self.cinema_provider_blocked.set(false);
        // Seed verified post-decode resume for Continue Watching too so VidFast/VidCore
        // (which deadlock MSE when `?startAt=` is in URL) resume at the exact second cleanly!
        self.cinema_prev_pos_before_switch
            .set((!hit_preloaded && safe_start > 2.0).then_some(safe_start));
        self.cinema_skip_segments.set(MediaSkipSegments::default());
        self.cinema_skipped_segments.set(Vec::new());
        self.cinema_skip_seek_guard_until_ms.set(0);
        self.cinema_playback_rate.set(1.0);
        self.cinema_fit_cover.set(false);
        self.cinema_native_chrome.set(false);
        self.cinema_native_subs.set(Vec::new());
        self.cinema_audio_tracks.set(Vec::new());
        self.cinema_watch_detail.set(existing_detail);
        if !is_same_series_switch {
            self.cinema_watch_collection.set(Vec::new());
            self.cinema_watch_comments.set(Vec::new());
        }
        let eps_loading = item.media_type != CinemaMediaType::Movie && seed_episodes.is_empty();
        self.cinema_watch_episodes.set(seed_episodes);
        self.cinema_watch_episodes_loading.set(eps_loading);
        self.cinema_watch_related.set(seed_related);
        self.cinema_danmaku_rows.set(Vec::new());
        self.cinema_live_chat_reply_target.set(None);
        self.cinema_live_chat_quick_open.set(false);
        self.cinema_live_chat_color_seed
            .set((uuid::Uuid::new_v4().as_u128() as u64).max(1));
        self.cinema_live_chat_session_start_iso
            .set(chrono::Utc::now().to_rfc3339());
        self.external_subs.set(Vec::new());
        self.active_sub_cues.set(Vec::new());
        self.cinema_raw_sub_cues.set(Vec::new());
        self.selected_sub_id.set(None);
        self.secondary_sub_id.set(None);
        self.secondary_sub_label.set(None);
        self.secondary_sub_cues.set(Vec::new());
        self.secondary_sub_offset_sec.set(0.0);
        self.secondary_sub_scale.set(1.0);
        self.cinema_audio_dsp_supported.set(true);
        let default_pa = self.prefs.peek().picture_audio_default;
        self.cinema_picture_audio.set(default_pa);
        Self::apply_picture_audio_to_bridge(default_pa);
        self.cinema_portal_closing.set(false);
        self.cinema_portal.set(None);
        self.detail_modal.set(None);
        self.cinema_search_open.set(false);
        self.cinema_discover_open.set(false);
        self.cinema_entity_stack.write().clear();
        self.active_tab.set(DesktopTab::Cinema);
        self.active_playback.set(Some(item.clone()));
        let next_pb_gen = self.cinema_playback_gen.peek().wrapping_add(1).max(1);
        self.cinema_playback_gen.set(next_pb_gen);
        if record_history {
            self.push_nav(AppNavEntry::CinemaWatch(item.clone()));
        }

        if !hit_preloaded {
            let pref_q = prefs.preferred_quality.clone();
            if is_same_series_switch {
                // In-place episode switch: zero full-page FLIP jump, smoothly slide active episode indicator!
                let _ = document::eval(&format!(
                    "window.__saveroResetCinemaPos && window.__saveroResetCinemaPos({:.2}, {next_slot}, false, false, false, '{pref_q}');\
                     window.__saveroSyncEpisodeSlider && window.__saveroSyncEpisodeSlider(true);",
                    item.start_at_seconds
                ));
            } else {
                let _ = document::eval(&format!(
                    "window.__saveroResetCinemaPos && window.__saveroResetCinemaPos({:.2}, {next_slot}, false, false, true, '{pref_q}');\
                     window.__saveroFlipPlay && window.__saveroFlipPlay('.cw-player-box', 420);\
                     window.__saveroRefreshSnowMask && window.__saveroRefreshSnowMask();\
                     window.__saveroSyncEpisodeSlider && window.__saveroSyncEpisodeSlider(false);",
                    item.start_at_seconds
                ));
            }
        } else {
            let _ = document::eval(
                "window.__saveroSyncEpisodeSlider && window.__saveroSyncEpisodeSlider(true);",
            );
        }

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
                action: if is_same_series_switch {
                    "switch_episode".to_owned()
                } else {
                    "open".to_owned()
                },
                media_type: item.media_type.as_str().to_owned(),
                external_id: item.external_id(),
                tmdb_id: item.tmdb_id,
                imdb_id: item.imdb_id,
                mal_id: item.mal_id,
                title: item.title,
                poster_path: item.poster_path,
                season: item.season,
                episode: item.episode,
                anime_audio: item.anime_audio.map(|a| a.as_str().to_owned()),
                provider_id: provider.as_str().to_owned(),
                position_sec: item.start_at_seconds,
                anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                is_playing: true,
                reaction_emoji: None,
                updated_by: prof.as_str().to_owned(),
                sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
                buffering: Some(false),
                buffered_ahead_sec: None,
                playback_rate: Some(1.0),
                client_rtt_ms: *self.watch_together_rtt_ms.peek(),
            };
            if let Ok(val) = serde_json::to_value(pkt) {
                rt.send_broadcast("cinema_watch_sync", val);
            }
        }
    }
}

fn stamp_enriched_artworks(
    items: &mut [CinemaCatalogItem],
    art_map: &HashMap<(CinemaMediaType, i64), CinemaCardArtwork>,
) {
    for item in items.iter_mut() {
        if let Some(art) = art_map.get(&(item.media_type, item.tmdb_id)) {
            if item.titled_backdrop_url.is_none() {
                item.titled_backdrop_url = art.titled_backdrop_url.clone();
            }
            if item.logo_url.is_none() {
                item.logo_url = art.logo_url.clone();
            }
            if item.trailer_youtube_key.is_none() {
                item.trailer_youtube_key = art.trailer_youtube_key.clone();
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
