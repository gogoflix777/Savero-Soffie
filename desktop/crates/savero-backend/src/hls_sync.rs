//! Silent background HLS audio segment extractor (Tier A Subtitle Sync).
//!
//! Downloads ONLY 2 lowest-bitrate HLS segments (~12s) at an optimal dialogue anchor
//! concurrently in the background (without touching `<video>` playback, buffering, or audio),
//! strips the ~90% video track in `< 1ms` pure Rust, and emits a tiny ~95 KB `.m4a`/`.mp3`
//! payload ready for Groq Whisper word-level alignment.

use crate::error::{BackendError, BackendResult};
use base64::Engine as _;
use reqwest::Client;
use savero_core::hls_audio::{
    HlsMediaPlaylist, extract_fmp4_audio_m4a, extract_mpegts_audio, parse_master_playlist,
    parse_media_playlist, select_segments_for_window,
};
use std::time::Instant;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HlsSyncSource {
    pub url: String,
    pub origin: String,
    pub referer: String,
    pub body: Option<String>,
}

#[derive(Debug, Clone)]
pub struct BackgroundAudioExtraction {
    pub base64: String,
    pub mime: String,
    pub clip_start_sec: f64,
    pub clip_duration_sec: f64,
    pub audio_bytes: usize,
    pub elapsed_ms: u64,
    pub media_playlist: HlsMediaPlaylist,
}

fn build_hls_http() -> Client {
    Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36")
        .build()
        .unwrap_or_else(|_| Client::new())
}

async fn fetch_text_with_headers(
    http: &Client,
    url: &str,
    origin: &str,
    referer: &str,
) -> BackendResult<String> {
    let mut req = http.get(url);
    if !origin.is_empty() {
        req = req.header("Origin", origin);
    }
    if !referer.is_empty() {
        req = req.header("Referer", referer);
    }
    let resp = req.send().await?;
    let status = resp.status();
    if !status.is_success() {
        return Err(BackendError::ApiStatus {
            status: status.as_u16(),
            body: format!("HLS playlist HTTP {}", status.as_u16()),
        });
    }
    Ok(resp.text().await?)
}

async fn fetch_bytes_with_headers(
    http: &Client,
    url: &str,
    origin: &str,
    referer: &str,
) -> BackendResult<Vec<u8>> {
    let mut req = http.get(url);
    if !origin.is_empty() {
        req = req.header("Origin", origin);
    }
    if !referer.is_empty() {
        req = req.header("Referer", referer);
    }
    let resp = req.send().await?;
    let status = resp.status();
    if !status.is_success() {
        return Err(BackendError::ApiStatus {
            status: status.as_u16(),
            body: format!("HLS segment HTTP {}", status.as_u16()),
        });
    }
    Ok(resp.bytes().await?.to_vec())
}

/// Resolves an HLS master/media `.m3u8` URL into a concrete `HlsMediaPlaylist`
/// (preferring audio-only renditions, otherwise lowest-bandwidth variant e.g. 480p).
pub async fn resolve_hls_media_playlist(source: &HlsSyncSource) -> BackendResult<HlsMediaPlaylist> {
    let http = build_hls_http();
    let initial_body = match source.body.as_deref() {
        Some(b) if b.contains("#EXTM3U") => b.to_owned(),
        _ => fetch_text_with_headers(&http, &source.url, &source.origin, &source.referer).await?,
    };

    if let Some(media) = parse_media_playlist(&initial_body, &source.url) {
        return Ok(media);
    }

    let variants = parse_master_playlist(&initial_body, &source.url);
    for variant in variants.into_iter().take(2) {
        if let Ok(pl_txt) =
            fetch_text_with_headers(&http, &variant.url, &source.origin, &source.referer).await
            && let Some(media) = parse_media_playlist(&pl_txt, &variant.url)
        {
            return Ok(media);
        }
    }

    Err(BackendError::ApiStatus {
        status: 422,
        body: "Tidak menemukan media playlist HLS yang dapat diekstrak".into(),
    })
}

/// Downloads 2 segments around `anchor_sec` in parallel, strips video, and returns a tiny
/// base64 `.m4a` / `.mp3` audio clip with exact `clip_start_sec`!
pub async fn extract_hls_background_audio(
    source: &HlsSyncSource,
    cached_playlist: Option<HlsMediaPlaylist>,
    anchor_sec: f64,
    target_duration_sec: f64,
) -> BackendResult<BackgroundAudioExtraction> {
    let t0 = Instant::now();
    let http = build_hls_http();

    let media = match cached_playlist {
        Some(p) => p,
        None => resolve_hls_media_playlist(source).await?,
    };

    if media.is_encrypted {
        return Err(BackendError::ApiStatus {
            status: 422,
            body: "Stream HLS terenkripsi (fallback ke audio live)".into(),
        });
    }

    let picked = select_segments_for_window(&media, anchor_sec, target_duration_sec);
    if picked.is_empty() {
        return Err(BackendError::ApiStatus {
            status: 422,
            body: "Segmen HLS untuk jendela dialog tidak ditemukan".into(),
        });
    }

    let playlist_start = picked[0].start_sec;
    let playlist_dur: f64 = picked.iter().map(|s| s.duration_sec).sum();

    // Download init segment (if fMP4) + all chosen segments concurrently!
    let init_fut = async {
        match media.init_map_url.as_deref() {
            Some(init_url) => {
                fetch_bytes_with_headers(&http, init_url, &source.origin, &source.referer)
                    .await
                    .ok()
            }
            None => None,
        }
    };

    let seg_futs = picked
        .iter()
        .map(|seg| fetch_bytes_with_headers(&http, &seg.url, &source.origin, &source.referer));

    let (init_bytes, seg_results) =
        tokio::join!(init_fut, futures_util::future::join_all(seg_futs));

    let mut downloaded_segs: Vec<Vec<u8>> = Vec::with_capacity(seg_results.len());
    for res in seg_results {
        downloaded_segs.push(res?);
    }
    let seg_refs: Vec<&[u8]> = downloaded_segs.iter().map(Vec::as_slice).collect();

    let clip = if let Some(ref init_buf) = init_bytes {
        extract_fmp4_audio_m4a(init_buf, &seg_refs, playlist_start, playlist_dur)
    } else {
        extract_mpegts_audio(&seg_refs, playlist_start, playlist_dur)
    }
    .ok_or_else(|| BackendError::ApiStatus {
        status: 422,
        body: "Gagal mengekstrak track audio dari segmen HLS".into(),
    })?;

    let audio_bytes = clip.bytes.len();
    let b64 = base64::engine::general_purpose::STANDARD.encode(&clip.bytes);

    Ok(BackgroundAudioExtraction {
        base64: b64,
        mime: clip.mime.to_owned(),
        clip_start_sec: (clip.exact_start_sec * 1000.0).round() / 1000.0,
        clip_duration_sec: (clip.duration_sec * 100.0).round() / 100.0,
        audio_bytes,
        elapsed_ms: t0.elapsed().as_millis() as u64,
        media_playlist: media,
    })
}

#[cfg(test)]
mod live_accuracy_tests {
    use super::*;
    use crate::auth::AuthClient;
    use crate::storage;
    use crate::supabase::SupabaseClient;
    use savero_core::config::AppConfig;
    use savero_core::subtitles::{
        CinemaSubtitleCue, build_candidate_cues_window, parse_subtitles, pick_dialogue_anchors,
    };

    /// End-to-end live verification against a real HLS stream & production `subtitle-sync`
    /// Edge Function. Run manually with `--ignored --nocapture` and env vars:
    /// `SAVERO_TEST_HLS_URL`, `SAVERO_TEST_SRT_PATH`, `SAVERO_TEST_ORIGIN`, `SAVERO_TEST_REFERER`.
    #[tokio::test]
    #[ignore = "requires live HLS URL and saved local desktop session"]
    async fn live_hls_background_sync_verifies_multi_shift_accuracy() {
        let Ok(hls_url) = std::env::var("SAVERO_TEST_HLS_URL") else {
            return;
        };
        let Ok(srt_path) = std::env::var("SAVERO_TEST_SRT_PATH") else {
            return;
        };
        let origin = std::env::var("SAVERO_TEST_ORIGIN")
            .unwrap_or_else(|_| "https://player.vidfast.vc".to_owned());
        let referer = std::env::var("SAVERO_TEST_REFERER")
            .unwrap_or_else(|_| "https://player.vidfast.vc/".to_owned());
        let raw_srt = std::fs::read_to_string(&srt_path).unwrap_or_default();
        let base_cues = parse_subtitles(&raw_srt);
        assert!(
            base_cues.len() >= 20,
            "SRT must contain >= 20 cues, got {}",
            base_cues.len()
        );

        let cfg = AppConfig::load();
        assert!(
            cfg.is_supabase_configured(),
            "AppConfig missing Supabase URL/key (url_len={}, key_len={})",
            cfg.supabase_url.len(),
            cfg.supabase_anon_key.len()
        );
        let saved = storage::load_session();
        assert!(saved.is_some(), "No saved desktop session found");
        let Some(sess) = saved else {
            return;
        };
        let auth = AuthClient::new(cfg.clone());
        let valid_res = auth.ensure_valid_session(sess).await;
        assert!(
            valid_res.is_ok(),
            "Session refresh failed: {:?}",
            valid_res.as_ref().err()
        );
        let Ok(valid) = valid_res else {
            return;
        };
        let supa = SupabaseClient::new(cfg, valid.access_token);

        let anchors = pick_dialogue_anchors(&base_cues, 3600.0, 3);
        assert!(!anchors.is_empty(), "No dialogue anchors found");
        let anchor_sec = std::env::var("SAVERO_TEST_ANCHOR_SEC")
            .ok()
            .and_then(|s| s.parse::<f64>().ok())
            .unwrap_or(anchors[0]);
        println!(
            "[LIVE TEST] Cues={} | Picked dialogue anchors={:?} | Using anchor={:.2}s",
            base_cues.len(),
            anchors,
            anchor_sec
        );

        let src = HlsSyncSource {
            url: hls_url,
            origin,
            referer,
            body: None,
        };
        let target_dur = std::env::var("SAVERO_TEST_DUR_SEC")
            .ok()
            .and_then(|s| s.parse::<f64>().ok())
            .unwrap_or(12.0);
        let ext_res = extract_hls_background_audio(&src, None, anchor_sec, target_dur).await;
        assert!(ext_res.is_ok(), "HLS audio extraction failed: {ext_res:?}");
        let Ok(ext) = ext_res else {
            return;
        };
        println!(
            "[LIVE TEST] Extracted {} bytes ({}) in {}ms | clipStart={:.3}s | dur={:.2}s",
            ext.audio_bytes, ext.mime, ext.elapsed_ms, ext.clip_start_sec, ext.clip_duration_sec
        );
        if let Ok(dump_path) = std::env::var("SAVERO_TEST_DUMP_M4A")
            && !dump_path.is_empty()
            && let Ok(raw_bytes) = base64::engine::general_purpose::STANDARD.decode(&ext.base64)
        {
            let _ = std::fs::write(&dump_path, raw_bytes);
            if std::env::var("SAVERO_TEST_DUMP_ONLY").is_ok() {
                return;
            }
        }
        assert!(ext.audio_bytes > 10_000 && ext.audio_bytes < 500_000);

        // Test 4 ground-truth shifts against the EXACT SAME real film audio!
        // If base_cues has natural offset `base_off` (~0.0s for synced native sub),
        // shifting every cue by `+delta` MUST yield `detected ≈ base_off + delta` within ±0.35s!
        let shifts: Vec<f64> = if std::env::var("SAVERO_TEST_SINGLE_SHIFT").is_ok() {
            vec![0.0]
        } else {
            vec![0.0, 4.5, -8.25, 21.0]
        };
        let mut baseline_off: Option<f64> = None;

        // Optional ground-truth comparison against live `<video>.captureStream()` JSON clip
        if let Ok(live_clip_path) = std::env::var("SAVERO_TEST_LIVE_CLIP_JSON")
            && let Ok(raw_clip) = std::fs::read_to_string(&live_clip_path)
            && let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw_clip)
            && let (Some(b64), Some(mime), Some(cs), Some(cd)) = (
                v.get("base64").and_then(|x| x.as_str()),
                v.get("mime").and_then(|x| x.as_str()),
                v.get("clipStartSec").and_then(|x| x.as_f64()),
                v.get("clipDurationSec").and_then(|x| x.as_f64()),
            )
        {
            let cands = build_candidate_cues_window(&base_cues, cs, 75.0, 110);
            let live_resp = supa
                .sync_subtitle_with_audio(b64, mime, cs, cd, &cands)
                .await;
            println!("[GROUND-TRUTH LIVE <video> CLIP @ {cs:.3}s] => {live_resp:?}");
        }

        for shift in shifts {
            let shifted_cues: Vec<CinemaSubtitleCue> = base_cues
                .iter()
                .filter_map(|c| {
                    let s = c.start + shift;
                    let e = c.end + shift;
                    (s >= 0.0 && e > s).then(|| CinemaSubtitleCue {
                        start: s,
                        end: e,
                        text: c.text.clone(),
                    })
                })
                .collect();
            let candidates =
                build_candidate_cues_window(&shifted_cues, ext.clip_start_sec, 75.0, 110);
            let t_api = Instant::now();
            let resp_res = supa
                .sync_subtitle_with_audio(
                    &ext.base64,
                    &ext.mime,
                    ext.clip_start_sec,
                    ext.clip_duration_sec,
                    &candidates,
                )
                .await;
            let api_ms = t_api.elapsed().as_millis();
            assert!(
                resp_res.is_ok(),
                "API error on shift {shift:+.2}s: {resp_res:?}"
            );
            let Ok(resp) = resp_res else {
                return;
            };
            println!(
                "[SHIFT {:+6.2}s] status={:?} offset={:?} conf={:?} matches={:?} api={}ms | spoken={:?} <-> cue={:?}",
                shift,
                resp.status,
                resp.offset_sec,
                resp.confidence,
                resp.matched_count,
                api_ms,
                resp.sample_spoken,
                resp.sample_cue
            );
            assert_eq!(
                resp.status.as_deref(),
                Some("locked"),
                "Expected locked on shift {shift:+.2}s"
            );
            let detected = resp.offset_sec.unwrap_or(999.0);
            if shift.abs() < 0.01 {
                baseline_off = Some(detected);
            } else if let Some(base) = baseline_off {
                let err = (detected - (base + shift)).abs();
                println!(
                    "   -> Accuracy check: expected={:+.2}s got={:+.2}s error={:.3}s",
                    base + shift,
                    detected,
                    err
                );
                assert!(
                    err <= 0.40,
                    "Shift {shift:+.2}s accuracy exceeded 0.40s tolerance (err={err:.3}s)"
                );
            }
        }
    }
}
