//! Local persistent settings & Windows DPAPI-encrypted Auth session storage.

use crate::error::{BackendError, BackendResult};
use directories::ProjectDirs;
use savero_core::media_segments::MediaSkipSegments;
use savero_core::models::{
    AuthSession, CinemaAnimeFillerData, CinemaCardArtwork, CinemaCatalogItem, CinemaCriticReviews,
    CinemaMediaType, CinemaTheatricalEntry, CinemaWatchProgressRow, CoupleProfile, EmbedProviderId,
    LiveChatAnchor, LiveChatAuthorFilter, LiveChatDisplayMode, PlayerPictureAudioConfig,
    SecondarySubtitleAppearance, SubtitleAppearance,
};
use savero_core::show_theme::HogwartsHouse;
use savero_core::subtitles::SubtitlePiecewiseSegment;
use savero_core::theme::DesktopThemeSettings;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::PathBuf;

const fn default_true() -> bool {
    true
}

fn default_platform_id() -> String {
    "netflix".to_owned()
}

const fn default_live_chat_opacity() -> u8 {
    72
}

const fn default_live_chat_speed() -> u8 {
    9
}

const fn default_lc_panel_width() -> u16 {
    348
}

const fn default_lc_overlay_width() -> u16 {
    310
}

const fn default_lc_overlay_height() -> u16 {
    248
}

const fn default_wp_drift_tolerance() -> f64 {
    1.8
}

const SUBTITLE_STYLE_CURRENT_VERSION: u8 = 5;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DesktopPreferences {
    pub theme: DesktopThemeSettings,
    pub subtitle_appearance: SubtitleAppearance,
    #[serde(default)]
    pub subtitle_style_version: u8,
    pub preferred_provider: EmbedProviderId,
    pub preferred_quality: String,
    pub auto_subtitle_lang: String,
    #[serde(default = "default_true")]
    pub prefer_provider_subtitles: bool,
    #[serde(default = "default_true")]
    pub danmaku_enabled: bool,
    #[serde(default = "default_true")]
    pub live_chat_enabled: bool,
    #[serde(default)]
    pub live_chat_anchor: LiveChatAnchor,
    #[serde(default = "default_lc_panel_width")]
    pub live_chat_panel_width_px: u16,
    #[serde(default = "default_lc_overlay_width")]
    pub live_chat_overlay_width_px: u16,
    #[serde(default = "default_lc_overlay_height")]
    pub live_chat_overlay_height_px: u16,
    #[serde(default)]
    pub live_chat_show_timestamps_in_replay: bool,
    #[serde(default)]
    pub live_chat_mode: LiveChatDisplayMode,
    #[serde(default = "default_live_chat_opacity")]
    pub live_chat_opacity_pct: u8,
    #[serde(default = "default_live_chat_speed")]
    pub live_chat_speed_sec: u8,
    #[serde(default = "default_true")]
    pub live_chat_auto_scroll: bool,
    #[serde(default)]
    pub live_chat_author_filter: LiveChatAuthorFilter,
    #[serde(default = "default_true")]
    pub auto_next_episode: bool,
    #[serde(default)]
    pub auto_skip_intro: bool,
    #[serde(default = "default_platform_id")]
    pub preferred_platform_id: String,
    #[serde(default = "default_true")]
    pub seasonal_theme_enabled: bool,
    #[serde(default)]
    pub seasonal_theme_override: Option<String>,
    #[serde(default = "default_true")]
    pub show_theme_enabled: bool,
    #[serde(default = "default_true")]
    pub startup_intro_enabled: bool,
    #[serde(default)]
    pub hogwarts_house_savero: HogwartsHouse,
    #[serde(default)]
    pub hogwarts_house_soffie: HogwartsHouse,
    #[serde(default)]
    pub subtitle_offsets: HashMap<String, f64>,
    #[serde(default)]
    pub secondary_subtitle_appearance: SecondarySubtitleAppearance,
    #[serde(default)]
    pub default_secondary_sub_lang: Option<String>,
    #[serde(default)]
    pub picture_audio_default: PlayerPictureAudioConfig,
    #[serde(default)]
    pub hide_anime_filler: bool,
    #[serde(default)]
    pub auto_skip_anime_filler: bool,
    #[serde(default = "default_true")]
    pub hover_trailer_enabled: bool,
    #[serde(default = "default_true")]
    pub hover_trailer_muted_default: bool,
    #[serde(default)]
    pub startup_intro_sound_enabled: bool,
    #[serde(default = "default_true")]
    pub watch_party_auto_wait_buffering: bool,
    #[serde(default = "default_true")]
    pub watch_party_auto_join_in_call: bool,
    #[serde(default = "default_wp_drift_tolerance")]
    pub watch_party_drift_tolerance_sec: f64,
}

impl DesktopPreferences {
    #[must_use]
    pub const fn hogwarts_house_for(&self, profile: CoupleProfile) -> HogwartsHouse {
        match profile {
            CoupleProfile::Savero => self.hogwarts_house_savero,
            CoupleProfile::Soffie => self.hogwarts_house_soffie,
        }
    }

    pub fn set_hogwarts_house_for(&mut self, profile: CoupleProfile, house: HogwartsHouse) {
        match profile {
            CoupleProfile::Savero => self.hogwarts_house_savero = house,
            CoupleProfile::Soffie => self.hogwarts_house_soffie = house,
        }
    }
}

impl Default for DesktopPreferences {
    fn default() -> Self {
        Self {
            theme: DesktopThemeSettings::default(),
            subtitle_appearance: SubtitleAppearance::default(),
            subtitle_style_version: SUBTITLE_STYLE_CURRENT_VERSION,
            preferred_provider: EmbedProviderId::Vidfast,
            preferred_quality: "auto".to_owned(),
            auto_subtitle_lang: "id".to_owned(),
            prefer_provider_subtitles: true,
            danmaku_enabled: true,
            live_chat_enabled: true,
            live_chat_anchor: LiveChatAnchor::Right,
            live_chat_panel_width_px: default_lc_panel_width(),
            live_chat_overlay_width_px: default_lc_overlay_width(),
            live_chat_overlay_height_px: default_lc_overlay_height(),
            live_chat_show_timestamps_in_replay: false,
            live_chat_mode: LiveChatDisplayMode::Both,
            live_chat_opacity_pct: default_live_chat_opacity(),
            live_chat_speed_sec: default_live_chat_speed(),
            live_chat_auto_scroll: true,
            live_chat_author_filter: LiveChatAuthorFilter::All,
            auto_next_episode: true,
            auto_skip_intro: false,
            preferred_platform_id: default_platform_id(),
            seasonal_theme_enabled: true,
            seasonal_theme_override: None,
            show_theme_enabled: true,
            startup_intro_enabled: true,
            hogwarts_house_savero: HogwartsHouse::Classic,
            hogwarts_house_soffie: HogwartsHouse::Classic,
            subtitle_offsets: HashMap::new(),
            secondary_subtitle_appearance: SecondarySubtitleAppearance::default(),
            default_secondary_sub_lang: None,
            picture_audio_default: PlayerPictureAudioConfig::default(),
            hide_anime_filler: false,
            auto_skip_anime_filler: false,
            hover_trailer_enabled: true,
            hover_trailer_muted_default: true,
            startup_intro_sound_enabled: false,
            watch_party_auto_wait_buffering: true,
            watch_party_auto_join_in_call: true,
            watch_party_drift_tolerance_sec: default_wp_drift_tolerance(),
        }
    }
}

fn migrate_preferences(mut prefs: DesktopPreferences) -> (DesktopPreferences, bool) {
    let mut migrated = false;
    if prefs.subtitle_style_version < 2 {
        // One-time upgrade from legacy dark-box subtitles to Authentic Netflix Default (0% box + crisp drop shadow)
        prefs.subtitle_appearance = SubtitleAppearance::default();
        migrated = true;
    }
    if prefs.subtitle_style_version < 4 {
        // One-time reset of pre-v3 blind-VAD/manual offsets so Groq Whisper AI Sync computes exact offsets cleanly
        prefs.subtitle_offsets.clear();
        migrated = true;
    }
    if prefs.subtitle_style_version < SUBTITLE_STYLE_CURRENT_VERSION {
        // v5: upgrade legacy 40px default vertical offset to authentic Netflix 8.2% safe-zone (44)
        if prefs.subtitle_appearance.bottom_offset_px == 40 {
            prefs.subtitle_appearance.bottom_offset_px = 44;
        }
        prefs.subtitle_style_version = SUBTITLE_STYLE_CURRENT_VERSION;
        migrated = true;
    }
    (prefs, migrated)
}

#[must_use]
pub fn app_data_dir() -> PathBuf {
    if let Some(proj) = ProjectDirs::from("com", "SaveroSoffie", "SaveroSoffieDesktop") {
        let dir = proj.data_local_dir().to_path_buf();
        let _ = std::fs::create_dir_all(&dir);
        return dir;
    }
    let fallback = std::env::temp_dir().join("SaveroSoffieDesktop");
    let _ = std::fs::create_dir_all(&fallback);
    fallback
}

#[must_use]
pub fn audio_cache_dir() -> PathBuf {
    let dir = app_data_dir().join("audio-cache");
    let _ = std::fs::create_dir_all(&dir);
    dir
}

fn session_file_path() -> PathBuf {
    app_data_dir().join("session.dpapi")
}

fn prefs_file_path() -> PathBuf {
    app_data_dir().join("preferences.json")
}

fn profile_prefs_file_path(profile: savero_core::models::CoupleProfile) -> PathBuf {
    app_data_dir().join(format!(
        "preferences_{}.json",
        profile.as_str().to_ascii_lowercase()
    ))
}

pub fn save_preferences(prefs: &DesktopPreferences) -> BackendResult<()> {
    let bytes = serde_json::to_vec_pretty(prefs)?;
    std::fs::write(prefs_file_path(), bytes)?;
    Ok(())
}

pub fn save_preferences_for(
    profile: savero_core::models::CoupleProfile,
    prefs: &DesktopPreferences,
) -> BackendResult<()> {
    let bytes = serde_json::to_vec_pretty(prefs)?;
    std::fs::write(profile_prefs_file_path(profile), &bytes)?;
    std::fs::write(prefs_file_path(), &bytes)?;
    Ok(())
}

#[must_use]
pub fn load_preferences() -> DesktopPreferences {
    let loaded = std::fs::read(prefs_file_path())
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default();
    let (migrated_prefs, changed) = migrate_preferences(loaded);
    if changed {
        let _ = save_preferences(&migrated_prefs);
    }
    migrated_prefs
}

#[must_use]
pub fn load_preferences_for(profile: savero_core::models::CoupleProfile) -> DesktopPreferences {
    let loaded = std::fs::read(profile_prefs_file_path(profile))
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_else(load_preferences);
    let (migrated_prefs, changed) = migrate_preferences(loaded);
    if changed {
        let _ = save_preferences_for(profile, &migrated_prefs);
    }
    migrated_prefs
}

pub fn save_session(session: &AuthSession) -> BackendResult<()> {
    let raw = serde_json::to_vec(session)?;
    let protected = protect_bytes(&raw)?;
    std::fs::write(session_file_path(), protected)?;
    Ok(())
}

#[must_use]
pub fn load_session() -> Option<AuthSession> {
    let protected = std::fs::read(session_file_path()).ok()?;
    let raw = unprotect_bytes(&protected).ok()?;
    serde_json::from_slice(&raw).ok()
}

pub fn clear_session() {
    let _ = std::fs::remove_file(session_file_path());
}

fn skip_segments_cache_path() -> PathBuf {
    app_data_dir().join("skip_segments_cache.json")
}

#[must_use]
pub fn load_skip_segments_cache() -> HashMap<String, MediaSkipSegments> {
    std::fs::read(skip_segments_cache_path())
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default()
}

pub fn save_skip_segments_cache_entry(key: &str, segments: &MediaSkipSegments) {
    let mut map = load_skip_segments_cache();
    if map.len() >= 500
        && !map.contains_key(key)
        && let Some(first_key) = map.keys().next().cloned()
    {
        map.remove(&first_key);
    }
    map.insert(key.to_owned(), segments.clone());
    if let Ok(bytes) = serde_json::to_vec(&map) {
        let _ = std::fs::write(skip_segments_cache_path(), bytes);
    }
}

fn card_artworks_cache_path() -> PathBuf {
    app_data_dir().join("card_artworks_cache.json")
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct PersistedArtworkCache {
    saved_at_sec: i64,
    entries: HashMap<String, CinemaCardArtwork>,
}

const ARTWORK_CACHE_TTL_SEC: i64 = 72 * 3600;
const ARTWORK_CACHE_MAX_ENTRIES: usize = 900;

/// Loads persisted TMDB titled backdrops, PNG logos & trailers from local disk cache (24h TTL)
/// so Cinema Home renders authentic titled backdrops on frame 1 with zero 2× image swap!
#[must_use]
pub fn load_card_artworks_cache() -> HashMap<(CinemaMediaType, i64), CinemaCardArtwork> {
    let Ok(bytes) = std::fs::read(card_artworks_cache_path()) else {
        return HashMap::new();
    };
    let Ok(disk) = serde_json::from_slice::<PersistedArtworkCache>(&bytes) else {
        return HashMap::new();
    };
    let now = chrono::Utc::now().timestamp();
    if now - disk.saved_at_sec > ARTWORK_CACHE_TTL_SEC {
        return HashMap::new();
    }
    let mut out = HashMap::with_capacity(disk.entries.len());
    for (k, v) in disk.entries {
        if let Some((mt_s, id_s)) = k.split_once(':')
            && let Ok(tid) = id_s.parse::<i64>()
            && tid > 0
        {
            out.insert((CinemaMediaType::from_db(mt_s), tid), v);
        }
    }
    out
}

pub fn save_card_artworks_cache(entries: &HashMap<(CinemaMediaType, i64), CinemaCardArtwork>) {
    if entries.is_empty() {
        return;
    }
    let mut disk = PersistedArtworkCache {
        saved_at_sec: chrono::Utc::now().timestamp(),
        entries: HashMap::with_capacity(entries.len().min(ARTWORK_CACHE_MAX_ENTRIES)),
    };
    for ((mt, tid), art) in entries.iter().take(ARTWORK_CACHE_MAX_ENTRIES) {
        disk.entries
            .insert(format!("{}:{tid}", mt.as_str()), art.clone());
    }
    if let Ok(bytes) = serde_json::to_vec(&disk) {
        let _ = std::fs::write(card_artworks_cache_path(), bytes);
    }
}

fn cinema_home_cache_path() -> PathBuf {
    app_data_dir().join("cinema_home_cache.json")
}

const CINEMA_HOME_CACHE_TTL_SEC: i64 = 7 * 24 * 3600;

/// Stale-While-Revalidate local snapshot of Cinema Home rails (already stamped with TMDB
/// titled backdrops) so returning launches paint Hero & rails in `< 50ms` with ZERO skeleton!
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct CinemaHomeDiskCache {
    pub saved_at_sec: i64,
    #[serde(default)]
    pub synced_day: Option<String>,
    #[serde(default)]
    pub trending_movies: Vec<CinemaCatalogItem>,
    #[serde(default)]
    pub trending_tv: Vec<CinemaCatalogItem>,
    #[serde(default)]
    pub popular_anime: Vec<CinemaCatalogItem>,
    #[serde(default)]
    pub platform_catalogs: HashMap<String, Vec<CinemaCatalogItem>>,
    #[serde(default)]
    pub seasonal_id: Option<String>,
    #[serde(default)]
    pub seasonal_items: Vec<CinemaCatalogItem>,
    #[serde(default)]
    pub continue_watching: Vec<CinemaWatchProgressRow>,
    #[serde(default)]
    pub my_list: Vec<CinemaCatalogItem>,
    #[serde(default)]
    pub recently_added_movies: Vec<CinemaCatalogItem>,
    #[serde(default)]
    pub recently_added_series: Vec<CinemaCatalogItem>,
    #[serde(default)]
    pub theatrical_id: Vec<CinemaTheatricalEntry>,
}

#[must_use]
pub fn load_cinema_home_cache() -> Option<CinemaHomeDiskCache> {
    let bytes = std::fs::read(cinema_home_cache_path()).ok()?;
    let disk: CinemaHomeDiskCache = serde_json::from_slice(&bytes).ok()?;
    let now = chrono::Utc::now().timestamp();
    if now - disk.saved_at_sec > CINEMA_HOME_CACHE_TTL_SEC {
        return None;
    }
    if disk.trending_movies.is_empty() && disk.trending_tv.is_empty() {
        return None;
    }
    Some(disk)
}

pub fn save_cinema_home_cache(cache: &CinemaHomeDiskCache) {
    if cache.trending_movies.is_empty() && cache.trending_tv.is_empty() {
        return;
    }
    let mut disk = cache.clone();
    disk.saved_at_sec = chrono::Utc::now().timestamp();
    if let Ok(bytes) = serde_json::to_vec(&disk) {
        let _ = std::fs::write(cinema_home_cache_path(), bytes);
    }
}

// ============================================================================
// 20-File Local Subtitle Disk Ring-Cache (Zero repeated OpenSubtitles downloads)
// ============================================================================

const SUBTITLE_DISK_CACHE_MAX_FILES: usize = 20;

#[derive(Debug, Clone, Serialize, Deserialize)]
struct SubtitleDiskCacheEntry {
    key: String,
    file_name: String,
    last_used_ms: i64,
}

fn subtitle_cache_dir() -> PathBuf {
    let dir = app_data_dir().join("subtitle-cache");
    let _ = std::fs::create_dir_all(&dir);
    dir
}

fn subtitle_url_hash_key(url: &str) -> String {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for &b in url.trim().as_bytes() {
        h ^= u64::from(b);
        h = h.wrapping_mul(0x0000_0100_0000_01b3);
    }
    format!("{h:016x}")
}

fn subtitle_disk_cache_get_in(dir: &std::path::Path, url: &str) -> Option<String> {
    let key = subtitle_url_hash_key(url);
    let idx_path = dir.join("index.json");
    let mut entries: Vec<SubtitleDiskCacheEntry> = std::fs::read(&idx_path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default();
    let pos = entries.iter().position(|e| e.key == key)?;
    let file_path = dir.join(&entries[pos].file_name);
    let content = std::fs::read_to_string(&file_path).ok()?;
    if content.trim().is_empty() {
        return None;
    }
    entries[pos].last_used_ms = chrono::Utc::now().timestamp_millis();
    if let Ok(bytes) = serde_json::to_vec(&entries) {
        let _ = std::fs::write(&idx_path, bytes);
    }
    Some(content)
}

fn subtitle_disk_cache_put_in(dir: &std::path::Path, url: &str, raw_text: &str) {
    if raw_text.trim().is_empty() {
        return;
    }
    let _ = std::fs::create_dir_all(dir);
    let key = subtitle_url_hash_key(url);
    let file_name = format!("{key}.sub");
    if std::fs::write(dir.join(&file_name), raw_text.as_bytes()).is_err() {
        return;
    }
    let idx_path = dir.join("index.json");
    let mut entries: Vec<SubtitleDiskCacheEntry> = std::fs::read(&idx_path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default();
    let now_ms = chrono::Utc::now().timestamp_millis();
    if let Some(existing) = entries.iter_mut().find(|e| e.key == key) {
        existing.last_used_ms = now_ms;
    } else {
        entries.push(SubtitleDiskCacheEntry {
            key,
            file_name,
            last_used_ms: now_ms,
        });
    }
    // Sort newest first and strictly evict anything beyond 20 files!
    entries.sort_by_key(|a| std::cmp::Reverse(a.last_used_ms));
    while entries.len() > SUBTITLE_DISK_CACHE_MAX_FILES {
        if let Some(evicted) = entries.pop() {
            let _ = std::fs::remove_file(dir.join(&evicted.file_name));
        }
    }
    if let Ok(bytes) = serde_json::to_vec(&entries) {
        let _ = std::fs::write(&idx_path, bytes);
    }
}

#[must_use]
pub fn subtitle_disk_cache_get(url: &str) -> Option<String> {
    subtitle_disk_cache_get_in(&subtitle_cache_dir(), url)
}

pub fn subtitle_disk_cache_put(url: &str, raw_text: &str) {
    subtitle_disk_cache_put_in(&subtitle_cache_dir(), url, raw_text);
}

// ============================================================================
// Piecewise Multi-Segment Subtitle Sync Disk Cache (Commercial Breaks / Eyecatch)
// ============================================================================

const PIECEWISE_SYNC_CACHE_MAX_ENTRIES: usize = 120;

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PiecewiseSubSyncEntry {
    segments: Vec<SubtitlePiecewiseSegment>,
    updated_at_ms: i64,
}

#[must_use]
fn piecewise_sub_sync_cache_path() -> PathBuf {
    app_data_dir().join("piecewise_sub_sync_cache.json")
}

#[must_use]
pub fn load_piecewise_sub_sync(key: &str) -> Option<Vec<SubtitlePiecewiseSegment>> {
    let map: HashMap<String, PiecewiseSubSyncEntry> =
        std::fs::read(piecewise_sub_sync_cache_path())
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
    let entry = map.get(key)?;
    (!entry.segments.is_empty()).then(|| entry.segments.clone())
}

pub fn save_piecewise_sub_sync(key: &str, segments: &[SubtitlePiecewiseSegment]) {
    if segments.is_empty() {
        return;
    }
    let path = piecewise_sub_sync_cache_path();
    let mut map: HashMap<String, PiecewiseSubSyncEntry> = std::fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default();
    map.insert(
        key.to_owned(),
        PiecewiseSubSyncEntry {
            segments: segments.to_vec(),
            updated_at_ms: chrono::Utc::now().timestamp_millis(),
        },
    );
    if map.len() > PIECEWISE_SYNC_CACHE_MAX_ENTRIES {
        let mut items: Vec<(String, PiecewiseSubSyncEntry)> = map.into_iter().collect();
        items.sort_by_key(|(_, v)| std::cmp::Reverse(v.updated_at_ms));
        items.truncate(PIECEWISE_SYNC_CACHE_MAX_ENTRIES);
        map = items.into_iter().collect();
    }
    if let Ok(bytes) = serde_json::to_vec(&map) {
        let _ = std::fs::write(path, bytes);
    }
}

pub fn remove_piecewise_sub_sync_prefix(prefix: &str) {
    let path = piecewise_sub_sync_cache_path();
    let mut map: HashMap<String, PiecewiseSubSyncEntry> = std::fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default();
    let before = map.len();
    map.retain(|k, _| !k.starts_with(prefix));
    if map.len() != before
        && let Ok(bytes) = serde_json::to_vec(&map)
    {
        let _ = std::fs::write(path, bytes);
    }
}

// ============================================================================
// Fase 3 Disk Caches (Critic Reviews + Anime Filler) & Storage Inspector
// ============================================================================

const CRITIC_CACHE_MAX_ENTRIES: usize = 400;
const FILLER_CACHE_MAX_ENTRIES: usize = 250;
const CW_STILLS_CACHE_MAX_ENTRIES: usize = 80;

#[must_use]
fn cw_episode_stills_cache_path() -> PathBuf {
    app_data_dir().join("cw_episode_stills_cache.json")
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct CwEpisodeStillEntry {
    still_url: String,
    #[serde(default)]
    episode_name: Option<String>,
    updated_at_ms: i64,
}

#[must_use]
pub fn load_cw_episode_stills_cache() -> HashMap<(i64, i32, i32), (String, Option<String>)> {
    let raw: HashMap<String, CwEpisodeStillEntry> =
        std::fs::read(cw_episode_stills_cache_path())
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
    let mut out = HashMap::with_capacity(raw.len());
    for (k, v) in raw {
        let mut parts = k.split(':');
        if let (Some(tid), Some(s), Some(e)) = (
            parts.next().and_then(|x| x.parse::<i64>().ok()),
            parts.next().and_then(|x| x.parse::<i32>().ok()),
            parts.next().and_then(|x| x.parse::<i32>().ok()),
        ) && !v.still_url.is_empty()
        {
            out.insert((tid, s, e), (v.still_url, v.episode_name));
        }
    }
    out
}

pub fn save_cw_episode_stills_cache(
    map: &HashMap<(i64, i32, i32), (String, Option<String>)>,
) {
    let now_ms = chrono::Utc::now().timestamp_millis();
    let mut items: Vec<(String, CwEpisodeStillEntry)> = map
        .iter()
        .filter(|(_, (u, _))| !u.is_empty())
        .map(|(&(tid, s, e), (still_url, ep_name))| {
            (
                format!("{tid}:{s}:{e}"),
                CwEpisodeStillEntry {
                    still_url: still_url.clone(),
                    episode_name: ep_name.clone(),
                    updated_at_ms: now_ms,
                },
            )
        })
        .collect();
    if items.len() > CW_STILLS_CACHE_MAX_ENTRIES {
        items.truncate(CW_STILLS_CACHE_MAX_ENTRIES);
    }
    let out: HashMap<String, CwEpisodeStillEntry> = items.into_iter().collect();
    if let Ok(bytes) = serde_json::to_vec(&out) {
        let _ = std::fs::write(cw_episode_stills_cache_path(), bytes);
    }
}

#[must_use]
fn critic_reviews_cache_path() -> PathBuf {
    app_data_dir().join("critic_reviews_cache.json")
}

#[must_use]
fn anime_filler_cache_path() -> PathBuf {
    app_data_dir().join("anime_filler_cache.json")
}

#[must_use]
pub fn load_critic_reviews_disk_cache() -> HashMap<String, CinemaCriticReviews> {
    let path = critic_reviews_cache_path();
    std::fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

pub fn save_critic_reviews_disk_cache(map: &HashMap<String, CinemaCriticReviews>) {
    let mut trimmed: Vec<(&String, &CinemaCriticReviews)> = map.iter().collect();
    if trimmed.len() > CRITIC_CACHE_MAX_ENTRIES {
        trimmed.sort_by(|a, b| b.1.fetched_at.cmp(&a.1.fetched_at));
        trimmed.truncate(CRITIC_CACHE_MAX_ENTRIES);
    }
    let out: HashMap<String, CinemaCriticReviews> = trimmed
        .into_iter()
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    if let Ok(bytes) = serde_json::to_vec(&out) {
        let _ = std::fs::write(critic_reviews_cache_path(), bytes);
    }
}

#[must_use]
pub fn load_anime_filler_disk_cache() -> HashMap<i64, CinemaAnimeFillerData> {
    let path = anime_filler_cache_path();
    std::fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

pub fn save_anime_filler_disk_cache(map: &HashMap<i64, CinemaAnimeFillerData>) {
    let mut trimmed: Vec<(i64, &CinemaAnimeFillerData)> =
        map.iter().map(|(&k, v)| (k, v)).collect();
    if trimmed.len() > FILLER_CACHE_MAX_ENTRIES {
        trimmed.sort_by(|a, b| b.1.fetched_at.cmp(&a.1.fetched_at));
        trimmed.truncate(FILLER_CACHE_MAX_ENTRIES);
    }
    let out: HashMap<i64, CinemaAnimeFillerData> =
        trimmed.into_iter().map(|(k, v)| (k, v.clone())).collect();
    if let Ok(bytes) = serde_json::to_vec(&out) {
        let _ = std::fs::write(anime_filler_cache_path(), bytes);
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct DesktopCacheStats {
    pub audio_bytes: u64,
    pub subtitle_bytes: u64,
    pub subtitle_files: usize,
    pub artwork_bytes: u64,
    pub home_bytes: u64,
    pub critic_bytes: u64,
    pub filler_bytes: u64,
    pub total_bytes: u64,
}

fn dir_size_and_count(path: &std::path::Path) -> (u64, usize) {
    let mut bytes = 0u64;
    let mut count = 0usize;
    if let Ok(entries) = std::fs::read_dir(path) {
        for entry in entries.flatten() {
            if let Ok(meta) = entry.metadata()
                && meta.is_file()
            {
                bytes = bytes.saturating_add(meta.len());
                count = count.saturating_add(1);
            }
        }
    }
    (bytes, count)
}

fn file_size_bytes(path: &std::path::Path) -> u64 {
    std::fs::metadata(path).map(|m| m.len()).unwrap_or(0)
}

#[must_use]
pub fn inspect_desktop_cache_stats() -> DesktopCacheStats {
    let root = app_data_dir();
    let (audio_bytes, _) = dir_size_and_count(&root.join("audio-cache"));
    let (subtitle_bytes, subtitle_files) = dir_size_and_count(&subtitle_cache_dir());
    let subtitle_bytes =
        subtitle_bytes.saturating_add(file_size_bytes(&piecewise_sub_sync_cache_path()));
    let artwork_bytes = file_size_bytes(&root.join("card_artworks_cache.json"))
        .saturating_add(file_size_bytes(&cw_episode_stills_cache_path()))
        .saturating_add(file_size_bytes(&root.join("skip_segments_cache.json")));
    let home_bytes = file_size_bytes(&root.join("cinema_home_cache.json"));
    let critic_bytes = file_size_bytes(&critic_reviews_cache_path());
    let filler_bytes = file_size_bytes(&anime_filler_cache_path());
    let total_bytes = audio_bytes
        .saturating_add(subtitle_bytes)
        .saturating_add(artwork_bytes)
        .saturating_add(home_bytes)
        .saturating_add(critic_bytes)
        .saturating_add(filler_bytes);
    DesktopCacheStats {
        audio_bytes,
        subtitle_bytes,
        subtitle_files,
        artwork_bytes,
        home_bytes,
        critic_bytes,
        filler_bytes,
        total_bytes,
    }
}

/// Selectively clears one local desktop cache bucket (`"subtitles"`, `"artworks"`, `"home"`,
/// `"critic"`, `"filler"`, `"audio"`, or `"all"`). Never touches DPAPI auth or user preferences!
pub fn clear_desktop_cache_bucket(bucket: &str) {
    let root = app_data_dir();
    match bucket {
        "subtitles" => {
            let _ = std::fs::remove_dir_all(subtitle_cache_dir());
            let _ = std::fs::remove_file(piecewise_sub_sync_cache_path());
        }
        "artworks" => {
            let _ = std::fs::remove_file(root.join("card_artworks_cache.json"));
            let _ = std::fs::remove_file(cw_episode_stills_cache_path());
            let _ = std::fs::remove_file(root.join("skip_segments_cache.json"));
        }
        "home" => {
            let _ = std::fs::remove_file(root.join("cinema_home_cache.json"));
        }
        "critic" => {
            let _ = std::fs::remove_file(critic_reviews_cache_path());
        }
        "filler" => {
            let _ = std::fs::remove_file(anime_filler_cache_path());
        }
        "audio" => {
            let _ = std::fs::remove_dir_all(root.join("audio-cache"));
        }
        "all" => {
            for b in ["subtitles", "artworks", "home", "critic", "filler", "audio"] {
                clear_desktop_cache_bucket(b);
            }
        }
        _ => {}
    }
}

#[cfg(windows)]
#[allow(unsafe_code)]
fn protect_bytes(plain: &[u8]) -> BackendResult<Vec<u8>> {
    use windows_sys::Win32::Foundation::LocalFree;
    use windows_sys::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData,
    };

    if plain.is_empty() {
        return Ok(Vec::new());
    }
    let input = CRYPT_INTEGER_BLOB {
        cbData: u32::try_from(plain.len())
            .map_err(|_| BackendError::Auth("payload too large".into()))?,
        pbData: plain.as_ptr().cast_mut(),
    };
    let mut output = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: std::ptr::null_mut(),
    };
    // SAFETY: `input` points to valid slice memory for the duration of `CryptProtectData`.
    // Output buffer allocated by Windows DPAPI is copied immediately and freed via `LocalFree`.
    let ok = unsafe {
        CryptProtectData(
            &input,
            std::ptr::null(),
            std::ptr::null(),
            std::ptr::null_mut(),
            std::ptr::null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if ok == 0 || output.pbData.is_null() {
        return Err(BackendError::Auth("windows dpapi encrypt failed".into()));
    }
    // SAFETY: `CryptProtectData` succeeded and returned `cbData` valid initialized bytes.
    let encrypted = unsafe {
        let slice = std::slice::from_raw_parts(output.pbData, output.cbData as usize);
        let vec = slice.to_vec();
        LocalFree(output.pbData.cast());
        vec
    };
    Ok(encrypted)
}

#[cfg(windows)]
#[allow(unsafe_code)]
fn unprotect_bytes(cipher: &[u8]) -> BackendResult<Vec<u8>> {
    use windows_sys::Win32::Foundation::LocalFree;
    use windows_sys::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptUnprotectData,
    };

    if cipher.is_empty() {
        return Ok(Vec::new());
    }
    let input = CRYPT_INTEGER_BLOB {
        cbData: u32::try_from(cipher.len())
            .map_err(|_| BackendError::Auth("payload too large".into()))?,
        pbData: cipher.as_ptr().cast_mut(),
    };
    let mut output = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: std::ptr::null_mut(),
    };
    // SAFETY: `input` points to valid slice memory for the duration of `CryptUnprotectData`.
    // Decrypted output is copied immediately and freed via `LocalFree`.
    let ok = unsafe {
        CryptUnprotectData(
            &input,
            std::ptr::null_mut(),
            std::ptr::null(),
            std::ptr::null_mut(),
            std::ptr::null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if ok == 0 || output.pbData.is_null() {
        return Err(BackendError::Auth("windows dpapi decrypt failed".into()));
    }
    // SAFETY: `CryptUnprotectData` succeeded and populated `output.pbData` with `cbData` bytes.
    let plain = unsafe {
        let slice = std::slice::from_raw_parts(output.pbData, output.cbData as usize);
        let vec = slice.to_vec();
        LocalFree(output.pbData.cast());
        vec
    };
    Ok(plain)
}

#[cfg(not(windows))]
fn protect_bytes(plain: &[u8]) -> BackendResult<Vec<u8>> {
    Ok(plain.to_vec())
}

#[cfg(not(windows))]
fn unprotect_bytes(cipher: &[u8]) -> BackendResult<Vec<u8>> {
    Ok(cipher.to_vec())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dpapi_roundtrip_preserves_secret_bytes() {
        let secret = b"savero-soffie-dpapi-test-token-12345";
        let enc = protect_bytes(secret).unwrap_or_default();
        assert!(!enc.is_empty());
        let dec = unprotect_bytes(&enc).unwrap_or_default();
        assert_eq!(dec.as_slice(), secret);
    }

    #[test]
    fn v5_migration_upgrades_legacy_40px_subtitle_height_without_clearing_v4_offsets() {
        let mut prefs = DesktopPreferences {
            subtitle_style_version: 4,
            subtitle_appearance: SubtitleAppearance {
                bottom_offset_px: 40,
                ..Default::default()
            },
            ..Default::default()
        };
        prefs
            .subtitle_offsets
            .insert("tv:224377:s1e2:vidfast".to_owned(), 1.25);

        let (migrated, changed) = migrate_preferences(prefs);
        assert!(changed);
        assert_eq!(
            migrated.subtitle_style_version,
            SUBTITLE_STYLE_CURRENT_VERSION
        );
        assert_eq!(migrated.subtitle_appearance.bottom_offset_px, 44);
        assert_eq!(
            migrated.subtitle_offsets.get("tv:224377:s1e2:vidfast"),
            Some(&1.25)
        );
    }

    #[test]
    fn subtitle_disk_ring_cache_evicts_oldest_beyond_20_files() {
        let tmp = std::env::temp_dir().join(format!(
            "savero-sub-ring-test-{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = std::fs::remove_dir_all(&tmp);
        std::fs::create_dir_all(&tmp).ok();

        for i in 0..25usize {
            let url = format!("https://opensubtitles.example/sub/{i}.srt");
            let body = format!("1\n00:00:01,000 --> 00:00:03,000\nLine {i}\n");
            subtitle_disk_cache_put_in(&tmp, &url, &body);
            // Tiny monotonic nudge so timestamps remain strictly ordered on fast CPUs
            std::thread::sleep(std::time::Duration::from_millis(2));
        }

        // Count `.sub` files on disk — must be strictly <= 20!
        let sub_files: usize = std::fs::read_dir(&tmp)
            .ok()
            .into_iter()
            .flatten()
            .flatten()
            .filter(|e| e.path().extension().and_then(|s| s.to_str()) == Some("sub"))
            .count();
        assert_eq!(sub_files, SUBTITLE_DISK_CACHE_MAX_FILES);

        // Oldest 5 entries (0..5) must be evicted; newest entries (5..25) must hit!
        assert!(
            subtitle_disk_cache_get_in(&tmp, "https://opensubtitles.example/sub/0.srt").is_none()
        );
        assert!(
            subtitle_disk_cache_get_in(&tmp, "https://opensubtitles.example/sub/4.srt").is_none()
        );
        let hit = subtitle_disk_cache_get_in(&tmp, "https://opensubtitles.example/sub/24.srt");
        assert!(hit.as_deref().is_some_and(|s| s.contains("Line 24")));

        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn cw_episode_still_cache_roundtrips_json_safely() {
        let mut raw: HashMap<String, CwEpisodeStillEntry> = HashMap::new();
        raw.insert(
            "95479:1:3".to_owned(),
            CwEpisodeStillEntry {
                still_url: "https://image.tmdb.org/t/p/w780/ep3.jpg".to_owned(),
                episode_name: Some("Girl of Steel".to_owned()),
                updated_at_ms: 1_798_762_000_000,
            },
        );
        let bytes = serde_json::to_vec(&raw).unwrap_or_default();
        assert!(!bytes.is_empty());
        let decoded: HashMap<String, CwEpisodeStillEntry> =
            serde_json::from_slice(&bytes).unwrap_or_default();
        let entry = decoded.get("95479:1:3");
        assert!(entry.is_some());
        if let Some(e) = entry {
            assert_eq!(e.still_url, "https://image.tmdb.org/t/p/w780/ep3.jpg");
            assert_eq!(e.episode_name.as_deref(), Some("Girl of Steel"));
        }
    }
}
