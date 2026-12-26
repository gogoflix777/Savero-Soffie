//! Local persistent settings & Windows DPAPI-encrypted Auth session storage.

use crate::error::{BackendError, BackendResult};
use directories::ProjectDirs;
use savero_core::media_segments::MediaSkipSegments;
use savero_core::models::{AuthSession, EmbedProviderId, SubtitleAppearance};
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

const SUBTITLE_STYLE_CURRENT_VERSION: u8 = 4;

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
    pub auto_next_episode: bool,
    #[serde(default)]
    pub auto_skip_intro: bool,
    #[serde(default = "default_platform_id")]
    pub preferred_platform_id: String,
    #[serde(default = "default_true")]
    pub seasonal_theme_enabled: bool,
    #[serde(default)]
    pub seasonal_theme_override: Option<String>,
    #[serde(default)]
    pub subtitle_offsets: HashMap<String, f64>,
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
            auto_next_episode: true,
            auto_skip_intro: false,
            preferred_platform_id: default_platform_id(),
            seasonal_theme_enabled: true,
            seasonal_theme_override: None,
            subtitle_offsets: HashMap::new(),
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
    if prefs.subtitle_style_version < SUBTITLE_STYLE_CURRENT_VERSION {
        // One-time reset of pre-v3 blind-VAD/manual offsets so Groq Whisper AI Sync computes exact offsets cleanly
        prefs.subtitle_offsets.clear();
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
}
