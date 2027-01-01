use super::*;

/// Applies an AI-locked subtitle offset cleanly (including seamless Netflix-overlay takeover
/// when a provider's built-in subtitle is shifted by `>= 0.35s`) and persists to disk cache.
/// Whisper-guided Cross-Episode Auto-Discovery for paired 11m/22m cartoons & misnumbered series:
/// 1. Translates the short spoken Whisper transcript into Indonesian (~150ms) and scans sibling
///    episode slots in the same season in parallel (`TmdbCinemaClient::scan_season_subtitles_for_transcript`).
/// 2. If a strong Indonesian track matches (e.g. Gumball S1:E1 video -> OpenSubtitles S1:E3 IND),
///    or an English track matches (auto-translated cleanly to Indonesian!), locks exact timing via
///    one quick refinement pass, disables the provider's mismatched native subtitle, and lights up
///    the green In-HUD Checkmark pill automatically!
#[allow(clippy::too_many_arguments)]
pub(super) async fn auto_resolve_cross_episode_subtitle(
    mut state: AppState,
    supa_ai: savero_backend::supabase::SupabaseClient,
    tmdb: savero_backend::tmdb_cinema::TmdbCinemaClient,
    expected_seq: u32,
    audio_b64: String,
    audio_mime: String,
    clip_start: f64,
    clip_dur: f64,
    cur_scale: f64,
    tr_text: String,
) -> bool {
    let Some(cur_item) = state.active_playback.peek().clone() else {
        return false;
    };
    if cur_item.media_type == CinemaMediaType::Movie {
        return false;
    }

    state.cinema_ai_sync_pct.set(76);
    state
        .cinema_auto_sync_status
        .set("Memindai subtitle episode lain...".to_owned());

    let total_eps_hint = state
        .cinema_watch_episodes
        .peek()
        .len()
        .max(cur_item.total_episodes.unwrap_or(24).max(12) as usize)
        as i32;
    let vid_dur = *state.cinema_duration_sec.peek();

    let Some(found) = tmdb
        .scan_season_subtitles_for_transcript(
            &cur_item,
            total_eps_hint,
            vid_dur,
            clip_start,
            &tr_text,
        )
        .await
    else {
        return false;
    };

    if (state.cinema_ai_sync_seq)() != expected_seq {
        return true;
    }

    let src_ep = found.source_episode;
    let (mut final_cues, mut final_track) = (found.cues, found.track);

    // If the best cross-episode match was English, translate it automatically into Indonesian!
    if !found.is_indonesian {
        state.cinema_ai_sync_pct.set(88);
        state
            .cinema_auto_sync_status
            .set(format!("Menerjemahkan Ep {src_ep} → ID..."));
        if let Ok(translated) = tmdb.translate_subtitle_cues_to_id(&final_cues).await
            && !translated.is_empty()
        {
            final_cues = translated;
            final_track.id = format!("ai-auto-id-ep{src_ep}:{}", final_track.id);
            final_track.language_code = "id".to_owned();
            final_track.label = format!("Indonesian Ep {src_ep} (AI)");
        }
    } else {
        final_track.label = format!("Indonesian Ep {src_ep} (Auto)");
    }

    if (state.cinema_ai_sync_seq)() != expected_seq {
        return true;
    }

    // Refine the rough sliding-window offset down to frame-exact ±0.05s with the audio we already captured!
    state.cinema_ai_sync_pct.set(94);
    state
        .cinema_auto_sync_status
        .set(format!("Mengunci timing Ep {src_ep}..."));
    let approx_center = (clip_start + found.estimated_offset_sec).max(0.0);
    let refine_cands = build_candidate_cues_window(&final_cues, approx_center, 45.0, 90);
    let orig_lang = state
        .cinema_watch_detail
        .peek()
        .as_ref()
        .and_then(|wd| wd.original_language.clone());
    let mut detected_lang: Option<&'static str> = None;
    let refined_offset = if !refine_cands.is_empty()
        && let Ok(resp2) = supa_ai
            .sync_subtitle_with_audio_with_lang(
                &audio_b64,
                &audio_mime,
                clip_start,
                clip_dur,
                &refine_cands,
                orig_lang.as_deref(),
            )
            .await
        && resp2.status.as_deref() == Some("locked")
        && let Some(raw_off) = resp2.offset_sec
    {
        detected_lang = resp2.language.as_deref().and_then(detected_language_label);
        let intercept = raw_off - clip_start * (cur_scale - 1.0);
        (intercept * 20.0).round() / 20.0
    } else {
        found.estimated_offset_sec
    };

    if (state.cinema_ai_sync_seq)() != expected_seq {
        return true;
    }

    // Install winning cross-episode subtitle, hide mismatched native provider subtitle & lock HUD pill!
    let mut merged = state.external_subs.peek().clone();
    merged.retain(|t| t.id != final_track.id && t.url != final_track.url);
    merged.insert(0, final_track.clone());
    merged.truncate(10);
    state.external_subs.set(merged);

    state.cinema_select_native_sub(-1, "Off");
    state.cinema_raw_sub_cues.set(final_cues.clone());
    state.active_sub_cues.set(final_cues);
    state.selected_sub_id.set(Some(final_track.id));
    state.save_verified_sub_offset(refined_offset, 1.0);
    state.cinema_ai_sync_busy.set(false);
    state.cinema_ai_sync_queued.set(false);
    state.cinema_ai_sync_mismatch.set(false);
    state.cinema_auto_sync_locked.set(true);
    state.cinema_ai_sync_pct.set(100);
    if let Some(lang_lbl) = detected_lang {
        state.cinema_ai_sync_lang.set(Some(lang_lbl.to_owned()));
    }
    state
        .cinema_auto_sync_status
        .set(format!("Auto Ep {src_ep} ({refined_offset:+.2}s)"));
    state.cinema_flash_ai_sync_done_banner();
    state.show_toast(format!(
        "Subtitle cocok otomatis dari Episode {src_ep} ({refined_offset:+.1}s)"
    ));
    true
}

pub(super) fn apply_locked_ai_sync(
    mut state: AppState,
    raw_off: f64,
    clip_start: f64,
    cur_scale: f64,
    detected_lang: Option<&str>,
) {
    let intercept = raw_off - clip_start * (cur_scale - 1.0);
    let rounded = (intercept * 20.0).round() / 20.0;
    let lang_label = detected_lang.and_then(detected_language_label);
    state.cinema_ai_sync_queued.set(false);
    state.cinema_ai_sync_busy.set(false);
    state.cinema_auto_sync_locked.set(true);
    state.cinema_ai_sync_pct.set(100);
    state.cinema_ai_sync_mismatch.set(false);
    state.cinema_ai_sync_lang.set(lang_label.map(str::to_owned));

    let lang_suffix = lang_label
        .map(|l| format!("Audio {l} "))
        .unwrap_or_default();

    if (state.selected_sub_id)().is_none() {
        if rounded.abs() >= 0.35 {
            let vtt_cues = (state.cinema_captured_vtt_cues)();
            if !vtt_cues.is_empty() {
                state.cinema_select_native_sub(-1, "Off");
                state.cinema_set_auto_sync_mode(false, true);
                state.cinema_raw_sub_cues.set(vtt_cues.clone());
                state.active_sub_cues.set(vtt_cues);
                state
                    .selected_sub_id
                    .set(Some("__ai_synced_native__".to_owned()));
                state.save_verified_sub_offset(rounded, cur_scale);
                state.cinema_ai_sync_queued.set(false);
                state.cinema_ai_sync_busy.set(false);
                state.cinema_auto_sync_locked.set(true);
                state.cinema_ai_sync_pct.set(100);
                state
                    .cinema_auto_sync_status
                    .set(format!("{lang_suffix}({rounded:+.2}s)"));
                state.cinema_flash_ai_sync_done_banner();
                state.show_toast(format!("Sinkronisasi selesai {lang_suffix}({rounded:+.2}s)"));
            } else {
                state.save_verified_sub_offset(0.0, 1.0);
                state
                    .cinema_auto_sync_status
                    .set(format!("{lang_suffix}(0.00s)"));
                state.cinema_flash_ai_sync_done_banner();
                state.show_toast(format!("Subtitle sudah pas {lang_suffix}(0.00s)"));
            }
        } else {
            state.save_verified_sub_offset(0.0, 1.0);
            state
                .cinema_auto_sync_status
                .set(format!("{lang_suffix}(0.00s)"));
            state.cinema_flash_ai_sync_done_banner();
            state.show_toast(format!("Subtitle sudah pas {lang_suffix}(0.00s)"));
        }
    } else {
        state.save_verified_sub_offset(rounded, cur_scale);
        state
            .cinema_auto_sync_status
            .set(format!("{lang_suffix}({rounded:+.2}s)"));
        state.cinema_flash_ai_sync_done_banner();
        if rounded.abs() < 0.05 {
            state.show_toast(format!("Subtitle sudah pas {lang_suffix}(0.00s)"));
        } else {
            state.show_toast(format!("Sinkronisasi selesai {lang_suffix}({rounded:+.2}s)"));
        }
    }
}

/// **Automatic Tier 2 + Tier 3 Mid-Episode Commercial Break / Eyecatch Verifier:**
/// Runs automatically in the background on TV Series & Anime (works for BOTH external
/// subtitles AND native provider `/wyzie/` tracks, whether starting from A-Part, B-Part,
/// or a fresh episode load!).
/// 1. Resolves HLS media playlist (once), then verifies BOTH A-Part (~6–42%) and B-Part
///    (~60–86%, avoiding post-credits tail) — concurrently when `known_anchor` is `None`.
/// 2. If `|offset_late - offset_early| < 0.75s`, caches a verified 1-segment entry in
///    `piecewise_sub_sync_cache.json` so future replays lock in 0ms and never re-probe.
/// 3. If a jump is confirmed (`>= 0.75s`):
///    - **Tier 2 (Anime-Skip `Transition` fast path):** Uses exact Anime-Skip eyecatch timestamps
///      (0 extra Whisper calls!) when available for anime.
///    - **Tier 3 (Universal Binary Search / Bisection):** Narrows 1–4 break points to `< 95s`
///      brackets via 2–4 lightweight HLS audio probes (works for ALL Western TV, K-Drama, Anime).
/// 4. Snaps every break cleanly to the non-sign dialogue boundary, bakes the piecewise timeline
///    directly onto `active_sub_cues` (promoting native `/wyzie/` seamlessly onto our Netflix
///    overlay if needed), and persists to disk cache so replays lock instantaneously at 0ms.
#[allow(clippy::too_many_arguments)]
pub(super) async fn verify_mid_episode_breaks_in_background(
    mut state: AppState,
    supa_ai: savero_backend::supabase::SupabaseClient,
    tmdb: savero_backend::tmdb_cinema::TmdbCinemaClient,
    hls_src: HlsSyncSource,
    cached_playlist: Option<savero_core::hls_audio::HlsMediaPlaylist>,
    expected_pb_gen: u64,
    expected_sub_id: Option<String>,
    raw_cues: Vec<savero_core::subtitles::CinemaSubtitleCue>,
    known_anchor: Option<(f64, f64)>,
    scale_a: f64,
    orig_lang: Option<String>,
    show_progress_ui: bool,
) {
    let still_valid = || -> bool {
        *state.cinema_playback_gen.peek() == expected_pb_gen
            && *state.selected_sub_id.peek() == expected_sub_id
    };

    let finish_abort = |mut st: AppState| {
        if show_progress_ui && still_valid() {
            st.cinema_ai_sync_busy.set(false);
            st.cinema_ai_sync_queued.set(false);
            st.cinema_auto_sync_locked.set(true);
            st.cinema_ai_sync_pct.set(100);
            if st.cinema_auto_sync_status.peek().contains("jeda")
                || st.cinema_auto_sync_status.peek().contains("Memeriksa")
            {
                st.cinema_auto_sync_status.set("Sinkron".to_owned());
            }
        }
    };

    if raw_cues.len() < 40 || !still_valid() {
        finish_abort(state);
        return;
    }

    let Some(cur_item) = state.active_playback.peek().clone() else {
        finish_abort(state);
        return;
    };
    if cur_item.media_type == CinemaMediaType::Movie {
        finish_abort(state);
        return;
    }

    // Resolve HLS media playlist AND Anime-Skip eyecatch transitions concurrently BEFORE
    // picking A-Part/B-Part probe timestamps so late eyecatches (e.g. JJK S1:E4 at 971s / 67%)
    // are ALWAYS bracketed cleanly with A-Part < tr.start_sec and B-Part > tr.end_sec!
    let cached_transitions = state.cinema_skip_segments.peek().transitions.clone();
    let is_anime_now = cur_item.media_type == CinemaMediaType::Anime
        || state
            .cinema_watch_detail
            .peek()
            .as_ref()
            .is_some_and(savero_core::models::CinemaTitleDetail::is_anime_series);
    let dur_hint_early = *state.cinema_duration_sec.peek();
    let need_tr_fetch =
        cached_transitions.is_empty() && (is_anime_now || dur_hint_early <= 1900.0);

    let playlist_fut = async {
        match cached_playlist {
            Some(pl) => Ok(pl),
            None => savero_backend::hls_sync::resolve_hls_media_playlist(&hls_src).await,
        }
    };
    let tr_fut = async {
        if need_tr_fetch {
            tmdb.fetch_animeskip_transitions(
                &cur_item.title,
                cur_item.season.max(1),
                cur_item.episode.max(1),
            )
            .await
        } else {
            cached_transitions
        }
    };
    let (pl_res, mut transitions) = tokio::join!(playlist_fut, tr_fut);

    let media_playlist = match pl_res {
        Ok(pl) => {
            if still_valid() {
                state.cinema_hls_playlist_cache.set(Some(pl.clone()));
            }
            pl
        }
        Err(_) => {
            finish_abort(state);
            return;
        }
    };
    if media_playlist.is_encrypted || !still_valid() {
        finish_abort(state);
        return;
    }

    if !transitions.is_empty() && state.cinema_skip_segments.peek().transitions.is_empty() {
        let mut cur_segs = state.cinema_skip_segments.peek().clone();
        cur_segs.transitions = transitions.clone();
        cur_segs.transitions_checked = true;
        state.cinema_skip_segments.set(cur_segs);
    }

    let dur = media_playlist
        .total_duration_sec
        .max(*state.cinema_duration_sec.peek());
    if !dur.is_finite() || !(780.0..=5400.0).contains(&dur) {
        finish_abort(state);
        return;
    }

    // If initial dur hint missed short-anime check, still look up Anime-Skip transitions now
    if transitions.is_empty() && dur <= 1900.0 && !need_tr_fetch {
        let fetched = tmdb
            .fetch_animeskip_transitions(
                &cur_item.title,
                cur_item.season.max(1),
                cur_item.episode.max(1),
            )
            .await;
        if !fetched.is_empty() && still_valid() {
            transitions = fetched.clone();
            let mut cur_segs = state.cinema_skip_segments.peek().clone();
            cur_segs.transitions = fetched;
            cur_segs.transitions_checked = true;
            state.cinema_skip_segments.set(cur_segs);
        }
    }

    // Pick primary mid-episode eyecatch transition (25%..82% of duration) to guide A/B probing!
    let primary_tr = transitions
        .iter()
        .copied()
        .find(|tr| tr.start_sec >= dur * 0.25 && tr.start_sec <= dur * 0.82);

    let safe_scale = if scale_a.is_finite() && (0.85..=1.15).contains(&scale_a) {
        scale_a
    } else {
        1.0
    };
    let initial_hint_off = known_anchor
        .map(|(_, o)| o)
        .unwrap_or_else(|| *state.cinema_sub_offset_sec.peek());

    // Helper: extracts a 12s HLS audio-only clip around `target_video_sec` and returns locked offset.
    // Bandwidth Priority Guard: silent background probes yield briefly when active video is buffering!
    let probe_at = |target_video_sec: f64, expected_off_hint: f64| {
        let hls = hls_src.clone();
        let pl = media_playlist.clone();
        let supa = supa_ai.clone();
        let cues = raw_cues.clone();
        let lang = orig_lang.clone();
        async move {
            if !show_progress_ui {
                for _ in 0..12 {
                    if !still_valid() {
                        return None;
                    }
                    if !*state.cinema_buffering.peek() {
                        break;
                    }
                    tokio::time::sleep(std::time::Duration::from_millis(500)).await;
                }
            }
            let ext = extract_hls_background_audio(&hls, Some(pl), target_video_sec, 12.0)
                .await
                .ok()?;
            let center_raw = (ext.clip_start_sec * safe_scale + expected_off_hint).max(0.0);
            let candidates = build_candidate_cues_window(&cues, center_raw, 85.0, 120);
            if candidates.is_empty() {
                return None;
            }
            let resp = supa
                .sync_subtitle_with_audio_with_lang(
                    &ext.base64,
                    &ext.mime,
                    ext.clip_start_sec,
                    ext.clip_duration_sec,
                    &candidates,
                    lang.as_deref(),
                )
                .await
                .ok()?;
            if resp.status.as_deref() == Some("locked")
                && let Some(raw_off) = resp.offset_sec
            {
                let intercept = raw_off - ext.clip_start_sec * (safe_scale - 1.0);
                let rounded = (intercept * 20.0).round() / 20.0;
                return Some((ext.clip_start_sec, rounded, resp.language));
            }
            None
        }
    };

    let pick_target_in = |v_min: f64, v_max: f64, off_hint: f64| -> Option<f64> {
        if v_max <= v_min + 20.0 {
            return None;
        }
        let r_min = (v_min * safe_scale + off_hint).max(0.0);
        let r_max = (v_max * safe_scale + off_hint).max(r_min + 20.0);
        Some(
            pick_dialogue_anchor_in_range(&raw_cues, r_min, r_max)
                .map(|raw_t| ((raw_t - off_hint) / safe_scale).clamp(v_min, v_max))
                .unwrap_or((v_min + v_max) * 0.5),
        )
    };

    let probe_a_half = |hint: f64| async move {
        let a_min = (dur * 0.06).max(35.0);
        let a_max = if let Some(tr) = primary_tr {
            (tr.start_sec - 25.0).clamp(a_min + 35.0, (dur * 0.58).min(780.0))
        } else {
            (dur * 0.42).min(560.0)
        };
        let t1 = pick_target_in(a_min, a_max, hint)?;
        if let Some(hit) = probe_at(t1, hint).await {
            return Some(hit);
        }
        let alt_min = (t1 + 65.0).min(a_max - 30.0);
        if alt_min > a_min && a_max > alt_min + 20.0 {
            let t2 = pick_target_in(alt_min, a_max, hint)?;
            return probe_at(t2, hint).await;
        }
        None
    };

    let probe_b_half = |hint: f64| async move {
        // Avoid final 95s post-credits/preview on standard anime/TV (<=35m) so B-Part locks real story dialogue!
        // When Anime-Skip transition is known (e.g. JJK S1:E4 at 971..981s = 67%), ALWAYS start strictly AFTER it!
        let tail_guard = if dur <= 2100.0 { 95.0 } else { 55.0 };
        let b_min = if let Some(tr) = primary_tr {
            let tr_end = tr.end_sec.unwrap_or(tr.start_sec + 10.0);
            (tr_end + 18.0).clamp(dur * 0.52, (dur - tail_guard - 45.0).max(dur * 0.52))
        } else {
            dur * 0.68
        };
        let b_max = (dur * 0.88).min(dur - tail_guard).max(b_min + 35.0);
        let t1 = pick_target_in(b_min, b_max, hint)?;
        if let Some(hit) = probe_at(t1, hint).await {
            return Some(hit);
        }
        let b2_min = (b_min + 45.0).max(t1 + 45.0);
        let b2_max = (dur * 0.91).min(dur - 40.0);
        if let Some(t2) = pick_target_in(b2_min, b2_max, hint) {
            return probe_at(t2, hint).await;
        }
        None
    };

    if show_progress_ui && still_valid() {
        state.cinema_ai_sync_pct.set(42);
        state
            .cinema_auto_sync_status
            .set("Memeriksa jeda tengah...".to_owned());
    }

    let split_pivot = primary_tr.map(|tr| tr.start_sec).unwrap_or(dur * 0.50);
    let (first_anchor, second_anchor, detected_lang_opt): (
        (f64, f64),
        (f64, f64),
        Option<String>,
    ) = match known_anchor {
        Some((ka_v, ka_off)) if ka_v < split_pivot => {
            let Some((b_v, b_off, b_lang)) = probe_b_half(ka_off).await else {
                finish_abort(state);
                return;
            };
            ((ka_v, ka_off), (b_v, b_off), b_lang)
        }
        Some((ka_v, ka_off)) => {
            let Some((a_v, a_off, a_lang)) = probe_a_half(ka_off).await else {
                finish_abort(state);
                return;
            };
            ((a_v, a_off), (ka_v, ka_off), a_lang)
        }
        None => {
            // Run A-Part & B-Part concurrently (~3.5s total for BOTH halves!)
            let (a_res, b_res) =
                tokio::join!(probe_a_half(initial_hint_off), probe_b_half(initial_hint_off));
            match (a_res, b_res) {
                (Some((a_v, a_off, a_lang)), Some((b_v, b_off, b_lang))) => {
                    ((a_v, a_off), (b_v, b_off), a_lang.or(b_lang))
                }
                _ => {
                    finish_abort(state);
                    return;
                }
            }
        }
    };

    if !still_valid() {
        return;
    }

    let ((anchor_a_video_sec, offset_a), (anchor_b_video_sec, offset_b)) =
        if first_anchor.0 <= second_anchor.0 {
            (first_anchor, second_anchor)
        } else {
            (second_anchor, first_anchor)
        };

    let prov_now = *state.active_provider.peek();
    let pw_key = AppState::piecewise_sync_cache_key(&cur_item, prov_now, &raw_cues);

    // No commercial break / eyecatch jump -> cache verified single-segment & finish cleanly!
    if (offset_b - offset_a).abs() < 0.75 {
        let mean_off = (((offset_a + offset_b) * 0.5) * 20.0).round() / 20.0;
        let single_seg = [SubtitlePiecewiseSegment {
            raw_start_sec: 0.0,
            offset_sec: mean_off,
            scale: safe_scale,
        }];
        savero_backend::storage::save_piecewise_sub_sync(&pw_key, &single_seg);

        if known_anchor.is_none() {
            let lang_lbl = detected_lang_opt
                .as_deref()
                .and_then(detected_language_label);
            if let Some(lbl) = lang_lbl {
                state.cinema_ai_sync_lang.set(Some(lbl.to_owned()));
            }
            let cur_off_now = *state.cinema_sub_offset_sec.peek();
            if expected_sub_id.is_none() {
                if mean_off.abs() >= 0.35 {
                    state.cinema_select_native_sub(-1, "Off");
                    state.cinema_set_auto_sync_mode(false, true);
                    state.cinema_raw_sub_cues.set(raw_cues.clone());
                    state.active_sub_cues.set(raw_cues);
                    state
                        .selected_sub_id
                        .set(Some("__ai_synced_native__".to_owned()));
                    state.save_verified_sub_offset(mean_off, safe_scale);
                }
            } else if (cur_off_now - mean_off).abs() >= 0.35 {
                state.save_verified_sub_offset(mean_off, safe_scale);
            }
            state.cinema_ai_sync_busy.set(false);
            state.cinema_ai_sync_queued.set(false);
            state.cinema_auto_sync_locked.set(true);
            state.cinema_ai_sync_pct.set(100);
            state.cinema_auto_sync_status.set(if mean_off.abs() < 0.05 {
                "Sinkron (0.00s)".to_owned()
            } else {
                format!("Sinkron ({mean_off:+.2}s)")
            });
            if show_progress_ui {
                state.cinema_flash_ai_sync_done_banner();
            }
        }
        return;
    }

    if show_progress_ui && still_valid() {
        state.cinema_ai_sync_pct.set(76);
        state
            .cinema_auto_sync_status
            .set("Menyelaraskan titik jeda...".to_owned());
    }

    // Step 2: Confirm break points via Tier 2 (Anime-Skip `Transition`) + Tier 3 (Binary Search Bisection)
    if transitions.is_empty() {
        transitions = state.cinema_skip_segments.peek().transitions.clone();
    }
    if !still_valid() {
        return;
    }

    let in_range_transitions: Vec<savero_core::media_segments::MediaSegment> = transitions
        .into_iter()
        .filter(|tr| {
            tr.start_sec > anchor_a_video_sec + 35.0 && tr.start_sec < anchor_b_video_sec - 35.0
        })
        .collect();

    // Tier 2 Fast Path: Standard anime episode (<= 35m) with exact Anime-Skip `Transition` marker -> 0 extra Whisper calls!
    let segments: Vec<SubtitlePiecewiseSegment> = if dur <= 2100.0 && in_range_transitions.len() == 1
    {
        let tr = in_range_transitions[0];
        let hint_raw = (tr.start_sec * safe_scale + offset_a).max(0.0);
        let lo_raw = (hint_raw - 35.0).max(anchor_a_video_sec * safe_scale + offset_a + 10.0);
        let hi_raw = (hint_raw + 35.0).min(anchor_b_video_sec * safe_scale + offset_b - 10.0);
        let split_raw = if hi_raw > lo_raw + 4.0 {
            find_best_break_split_in_window(&raw_cues, lo_raw, hi_raw, Some(hint_raw))
        } else {
            hint_raw
        };
        vec![
            SubtitlePiecewiseSegment {
                raw_start_sec: 0.0,
                offset_sec: offset_a,
                scale: safe_scale,
            },
            SubtitlePiecewiseSegment {
                raw_start_sec: split_raw,
                offset_sec: offset_b,
                scale: safe_scale,
            },
        ]
    } else {
        // Tier 3 Universal Divide-and-Conquer Binary Search (handles Anime, K-Drama, & multi-break Western TV!)
        let mut anchors: Vec<(f64, f64)> = vec![
            (anchor_a_video_sec, offset_a),
            (anchor_b_video_sec, offset_b),
        ];

        for _ in 0..4 {
            if !still_valid() {
                return;
            }
            anchors.sort_by(|a, b| a.0.total_cmp(&b.0));

            let widest = anchors
                .windows(2)
                .filter_map(|w| {
                    let span = w[1].0 - w[0].0;
                    ((w[1].1 - w[0].1).abs() >= 0.75 && span > 95.0)
                        .then_some((span, w[0], w[1]))
                })
                .max_by(|a, b| a.0.total_cmp(&b.0));

            let Some((_, (v_lo, off_lo), (v_hi, off_hi))) = widest else {
                break;
            };

            let mid_v = (v_lo + v_hi) * 0.5;
            let avg_off = (off_lo + off_hi) * 0.5;
            let probe_lo = (mid_v - 38.0).max(v_lo + 18.0);
            let probe_hi = (mid_v + 38.0).min(v_hi - 18.0);
            let target_mid_v = if probe_hi > probe_lo + 12.0 {
                let raw_lo = (probe_lo * safe_scale + avg_off).max(0.0);
                let raw_hi = (probe_hi * safe_scale + avg_off).max(raw_lo + 12.0);
                pick_dialogue_anchor_in_range(&raw_cues, raw_lo, raw_hi)
                    .map(|rt| ((rt - avg_off) / safe_scale).clamp(probe_lo, probe_hi))
                    .unwrap_or(mid_v)
            } else {
                mid_v
            };

            let Some((actual_mid_v, off_mid, _)) = probe_at(target_mid_v, avg_off).await else {
                break;
            };
            if anchors.iter().any(|(v, _)| (*v - actual_mid_v).abs() < 15.0) {
                break;
            }
            anchors.push((actual_mid_v, off_mid));
        }

        anchors.sort_by(|a, b| a.0.total_cmp(&b.0));

        let mut runs: Vec<(f64, f64, f64, usize)> = Vec::new();
        for (v, off) in anchors {
            if let Some(last) = runs.last_mut()
                && (last.2 - off).abs() < 0.70
            {
                let cnt = last.3 + 1;
                last.1 = v;
                last.2 = (last.2 * (last.3 as f64) + off) / (cnt as f64);
                last.3 = cnt;
            } else {
                runs.push((v, v, off, 1));
            }
        }
        if runs.len() < 2 {
            finish_abort(state);
            return;
        }

        let mut built: Vec<SubtitlePiecewiseSegment> = Vec::with_capacity(runs.len());
        built.push(SubtitlePiecewiseSegment {
            raw_start_sec: 0.0,
            offset_sec: (runs[0].2 * 20.0).round() / 20.0,
            scale: safe_scale,
        });

        for pair in runs.windows(2) {
            let v_lo = pair[0].1;
            let off_lo = pair[0].2;
            let v_hi = pair[1].0;
            let off_hi = pair[1].2;

            let lo_raw = (v_lo * safe_scale + off_lo).max(0.0);
            let hi_raw = (v_hi * safe_scale + off_hi).max(lo_raw + 5.0);
            let tr_hint = in_range_transitions
                .iter()
                .find(|tr| tr.start_sec >= v_lo - 15.0 && tr.start_sec <= v_hi + 15.0)
                .map(|tr| (tr.start_sec * safe_scale + off_lo).max(0.0));
            let split_raw = find_best_break_split_in_window(&raw_cues, lo_raw, hi_raw, tr_hint);
            built.push(SubtitlePiecewiseSegment {
                raw_start_sec: split_raw,
                offset_sec: (off_hi * 20.0).round() / 20.0,
                scale: safe_scale,
            });
        }
        built
    };

    if segments.len() < 2 || !still_valid() {
        finish_abort(state);
        return;
    }

    // Abort silently only if user manually moved offset away from our locked known anchor
    if let Some((_, ka_off)) = known_anchor {
        let cur_live_off = *state.cinema_sub_offset_sec.peek();
        if (cur_live_off - ka_off).abs() > 0.35 && cur_live_off.abs() > 0.05 {
            return;
        }
    }

    let baked = bake_piecewise_subtitles(&raw_cues, &segments);
    if baked.is_empty() {
        finish_abort(state);
        return;
    }

    savero_backend::storage::save_piecewise_sub_sync(&pw_key, &segments);

    let seg_count = segments.len();
    let first_off = segments[0].offset_sec;
    let last_off = segments[seg_count - 1].offset_sec;

    // If native provider track (e.g. VidFast `/wyzie/`) had a mid-episode jump, seamlessly
    // promote it onto our crisp Netflix overlay and disable the broken raw provider track!
    if expected_sub_id.is_none() {
        state.cinema_select_native_sub(-1, "Off");
        state.cinema_set_auto_sync_mode(false, true);
        state
            .selected_sub_id
            .set(Some("__ai_synced_native__".to_owned()));
    }
    if let Some(lbl) = detected_lang_opt
        .as_deref()
        .and_then(detected_language_label)
    {
        state.cinema_ai_sync_lang.set(Some(lbl.to_owned()));
    }

    state.cinema_raw_sub_cues.set(raw_cues);
    state.active_sub_cues.set(baked.clone());
    state.cinema_last_locked_cues.set(Some((prov_now, baked)));
    state.cinema_sub_offset_sec.set(0.0);
    state.cinema_sub_scale.set(1.0);
    state.cinema_ai_sync_busy.set(false);
    state.cinema_ai_sync_queued.set(false);
    state.cinema_auto_sync_locked.set(true);
    state.cinema_ai_sync_pct.set(100);
    state.cinema_auto_sync_status.set(format!(
        "{seg_count} Bagian ({first_off:+.1}s / {last_off:+.1}s)"
    ));
    state.cinema_flash_ai_sync_done_banner();
    state.show_toast(format!(
        "Jeda tengah terdeteksi — {seg_count} bagian subtitle disinkronkan otomatis"
    ));
}
