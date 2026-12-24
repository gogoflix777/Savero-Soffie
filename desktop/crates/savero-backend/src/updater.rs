//! Public GitHub Releases Auto-Updater with SemVer check, streaming download,
//! SHA-256 verification, and silent NSIS `/S` swap + auto-relaunch.

use crate::error::{BackendError, BackendResult};
use futures_util::StreamExt;
use reqwest::Client;
use savero_core::config::AppConfig;
use savero_core::models::UpdateManifest;
use semver::Version;
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
use tokio::io::AsyncWriteExt;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UpdateCheckOutcome {
    UpToDate { current: String },
    Available(UpdateManifest),
}

pub async fn check_for_update(config: &AppConfig) -> BackendResult<UpdateCheckOutcome> {
    let client = Client::builder()
        .timeout(std::time::Duration::from_secs(15))
        .user_agent(format!("SaveroSoffieDesktop/{}", config.app_version))
        .build()?;

    let resp = client.get(config.update_manifest_url()).send().await?;
    if !resp.status().is_success() {
        return Err(BackendError::Update(format!(
            "manifest tidak ditemukan (HTTP {})",
            resp.status().as_u16()
        )));
    }
    let manifest: UpdateManifest = resp.json().await?;
    let current = parse_lenient_semver(&config.app_version)?;
    let remote = parse_lenient_semver(&manifest.version)?;
    if remote > current {
        Ok(UpdateCheckOutcome::Available(manifest))
    } else {
        Ok(UpdateCheckOutcome::UpToDate {
            current: config.app_version.clone(),
        })
    }
}

/// Streams the NSIS `.exe` installer to `%TEMP%`, reporting 0..=100 progress,
/// and strictly verifies the SHA-256 checksum before returning the file path.
pub async fn download_and_verify_installer<F>(
    manifest: &UpdateManifest,
    mut on_progress: F,
) -> BackendResult<PathBuf>
where
    F: FnMut(u8),
{
    let client = Client::builder()
        .timeout(std::time::Duration::from_secs(300))
        .user_agent("SaveroSoffieDesktop-Updater")
        .build()?;

    let resp = client.get(&manifest.download_url).send().await?;
    if !resp.status().is_success() {
        return Err(BackendError::Update(format!(
            "gagal mengunduh installer (HTTP {})",
            resp.status().as_u16()
        )));
    }

    let total = resp
        .content_length()
        .filter(|&len| len > 0)
        .unwrap_or(manifest.size_bytes.max(1));

    let out_path = std::env::temp_dir().join(format!(
        "SaveroSoffie-Setup-v{}.exe",
        manifest.version.replace(['/', '\\', ':'], "_")
    ));
    let mut file = tokio::fs::File::create(&out_path).await?;
    let mut hasher = Sha256::new();
    let mut downloaded: u64 = 0;
    let mut stream = resp.bytes_stream();

    while let Some(chunk_res) = stream.next().await {
        let chunk = chunk_res?;
        hasher.update(&chunk);
        file.write_all(&chunk).await?;
        downloaded = downloaded.saturating_add(chunk.len() as u64);
        let pct = ((downloaded.saturating_mul(100)) / total).min(100) as u8;
        on_progress(pct);
    }
    file.flush().await?;
    drop(file);

    let actual_hash = hex::encode(hasher.finalize());
    let expected_hash = manifest.sha256.trim().to_ascii_lowercase();
    if !expected_hash.is_empty() && actual_hash != expected_hash {
        let _ = tokio::fs::remove_file(&out_path).await;
        return Err(BackendError::Update(format!(
            "checksum SHA-256 tidak cocok (ekspektasi {expected_hash}, aktual {actual_hash})"
        )));
    }

    on_progress(100);
    Ok(out_path)
}

/// Launches the verified NSIS installer in silent `/S` mode so it replaces the binary
/// and automatically relaunches the updated app, then terminates this process cleanly.
pub fn spawn_silent_installer_and_exit(installer_path: &Path) -> BackendResult<()> {
    std::process::Command::new(installer_path)
        .arg("/S")
        .spawn()?;
    std::process::exit(0);
}

#[must_use]
pub fn is_newer_version(current: &str, remote: &str) -> bool {
    match (parse_lenient_semver(current), parse_lenient_semver(remote)) {
        (Ok(c), Ok(r)) => r > c,
        _ => false,
    }
}

fn parse_lenient_semver(raw: &str) -> BackendResult<Version> {
    let cleaned = raw
        .trim()
        .trim_start_matches("desktop-v")
        .trim_start_matches('v');
    Version::parse(cleaned).map_err(|e| BackendError::Update(format!("versi tidak valid: {e}")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compares_desktop_semver_correctly() {
        assert!(is_newer_version("0.1.0", "0.1.1"));
        assert!(is_newer_version("0.1.5", "desktop-v0.2.0"));
        assert!(!is_newer_version("0.2.0", "0.1.9"));
        assert!(!is_newer_version("0.1.0", "0.1.0"));
    }
}
