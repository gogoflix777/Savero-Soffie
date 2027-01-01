use super::*;

/// Isolated authentic Netflix subtitle overlay leaf — renders Primary subtitle +
/// optional Fase 2 Double Subtitles (`TopCenter` warm gold or `StackedAbovePrimary`).
/// Zero-copy `.read()` on hundreds of subtitle cues!
#[component]
pub(super) fn CinemaExternalSubtitleOverlay(show_pause_card: bool, hud_shown: bool) -> Element {
    let state = use_context::<AppState>();
    let has_primary = state.selected_sub_id.read().is_some();
    let has_secondary = state.secondary_sub_id.read().is_some();
    if show_pause_card || (!has_primary && !has_secondary) {
        return rsx! {};
    }
    let cur_sec = (state.cinema_current_sec)();
    let prefs_ref = state.prefs.read();
    let primary_appearance = prefs_ref.subtitle_appearance.clone();
    let sec_appearance = prefs_ref.secondary_subtitle_appearance.clone();
    drop(prefs_ref);

    let primary_text = if has_primary {
        let cues = state.active_sub_cues.read();
        let sub_offset = (state.cinema_sub_offset_sec)();
        let sub_scale = (state.cinema_sub_scale)();
        active_cue_at_linear(&cues, cur_sec, sub_offset, sub_scale).map(str::to_owned)
    } else {
        None
    };

    let secondary_text = if has_secondary {
        let sec_cues = state.secondary_sub_cues.read();
        let sec_off = (state.secondary_sub_offset_sec)();
        let sec_scale = (state.secondary_sub_scale)();
        active_cue_at_linear(&sec_cues, cur_sec, sec_off, sec_scale).map(str::to_owned)
    } else {
        None
    };

    if primary_text.is_none() && secondary_text.is_none() {
        return rsx! {};
    }

    let sub_inline_css = primary_appearance.inline_css();
    let danmaku_top = (state.cinema_live_chat_enabled)()
        && (state.cinema_live_chat_anchor)().is_floating();
    let wp_buf_top = (state.watch_together_partner_buffering)().is_some();
    let top_safe_pct = if wp_buf_top {
        13.2
    } else if danmaku_top {
        6.0
    } else {
        5.2
    };
    let sec_inline_css = sec_appearance.inline_css(&primary_appearance, top_safe_pct);
    let sec_is_top = matches!(
        sec_appearance.position,
        savero_core::models::SecondarySubtitlePosition::TopCenter
    );

    let primary_lines = primary_text.as_deref().map(format_netflix_lines);
    let secondary_lines = secondary_text.as_deref().map(format_netflix_lines);

    rsx! {
        // Secondary Subtitle at Top-Center (default, ala `dual-subs.jpg`)
        if sec_is_top
            && let Some(ref s_lines) = secondary_lines
        {
            div {
                class: "nf-subtitle-overlay nf-subtitle-secondary-top",
                style: "{sec_inline_css}",
                for (li, spans) in s_lines.iter().enumerate() {
                    div { key: "sec-top-{li}", class: "nf-sub-line",
                        for (si, sp) in spans.iter().enumerate() {
                            if sp.italic {
                                em { key: "sect-{li}-{si}", "{sp.text}" }
                            } else {
                                span { key: "sect-{li}-{si}", "{sp.text}" }
                            }
                        }
                    }
                }
            }
        }

        // Primary Bottom Zone (optionally stacking Secondary cleanly above Primary with zero overlap)
        if primary_lines.is_some() || (!sec_is_top && secondary_lines.is_some()) {
            div {
                class: if hud_shown { "nf-subtitle-overlay hud-lifted" } else { "nf-subtitle-overlay" },
                style: "{sub_inline_css}",
                if !sec_is_top
                    && let Some(ref s_lines) = secondary_lines
                {
                    div {
                        class: "nf-subtitle-secondary-stacked",
                        style: "{sec_inline_css}",
                        for (li, spans) in s_lines.iter().enumerate() {
                            div { key: "sec-stk-{li}", class: "nf-sub-line",
                                for (si, sp) in spans.iter().enumerate() {
                                    if sp.italic {
                                        em { key: "secs-{li}-{si}", "{sp.text}" }
                                    } else {
                                        span { key: "secs-{li}-{si}", "{sp.text}" }
                                    }
                                }
                            }
                        }
                    }
                }
                if let Some(ref p_lines) = primary_lines {
                    for (li, spans) in p_lines.iter().enumerate() {
                        div { key: "subl-{li}", class: "nf-sub-line",
                            for (si, sp) in spans.iter().enumerate() {
                                if sp.italic {
                                    em { key: "subs-{li}-{si}", "{sp.text}" }
                                } else {
                                    span { key: "subs-{li}-{si}", "{sp.text}" }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Resolves & auto-applies content-verified 2-segment subtitles for paired 2-in-1 episodes
/// (e.g. Gumball S1:E1 = *The Responsible* + *The DVD*, S1:E2 = *The Third* + *The Debt*),
/// preserving separate `(seg1_cues, seg2_cues)` for independent Dual-Anchor AI Audio Sync!
#[allow(clippy::too_many_arguments)]
pub(super) async fn apply_paired_subtitles_for_episode(
    mut state: AppState,
    tmdb: savero_backend::tmdb_cinema::TmdbCinemaClient,
    mut paired_stitched_cues: Signal<
        std::collections::HashMap<String, Vec<savero_core::subtitles::CinemaSubtitleCue>>,
    >,
    mut paired_seg_parts: Signal<Option<PairedSegmentParts>>,
    mut paired_sub_hydrated_key: Signal<String>,
    item: CinemaPlaybackItem,
    paired_ep: CinemaEpisodeItem,
    pref_lang: String,
    actual_duration_sec: f64,
    pb_gen: u64,
) {
    let key = format!(
        "{pb_gen}:{}:s{}:e{}",
        item.tmdb_id.unwrap_or(0),
        item.season.max(1),
        item.episode.max(1)
    );
    if paired_sub_hydrated_key.try_read().is_ok_and(|g| *g == key) {
        return;
    }
    if let Ok(mut g) = paired_sub_hydrated_key.try_write() {
        *g = key;
    }

    let res = tmdb
        .fetch_paired_episode_subtitles(&item, &paired_ep, &pref_lang, actual_duration_sec)
        .await;
    if *state.cinema_playback_gen.peek() != pb_gen {
        return;
    }

    if let Some(sub_id) = res.selected_id
        && !res.stitched_cues.is_empty()
    {
        let clean_stitched = normalize_non_overlapping_cues(&res.stitched_cues);
        if sub_id.starts_with("__paired_stitched_")
            && let Ok(mut cache) = paired_stitched_cues.try_write()
        {
            cache.insert(sub_id.clone(), clean_stitched.clone());
        }

        let est_split = paired_ep.split_sec_for_duration(actual_duration_sec);
        if !res.seg1_cues.is_empty() && !res.seg2_cues.is_empty() {
            paired_seg_parts.set(Some(PairedSegmentParts {
                pb_gen,
                sub_id: sub_id.clone(),
                seg1_cues: res.seg1_cues,
                seg2_cues: res.seg2_cues,
                est_split_sec: est_split,
            }));
        } else {
            paired_seg_parts.set(None);
        }

        state.external_subs.set(res.tracks);
        state.cinema_select_native_sub(-1, "Off");
        state.selected_sub_id.set(Some(sub_id));
        state.cinema_raw_sub_cues.set(clean_stitched.clone());
        state.active_sub_cues.set(clean_stitched);
        state.cinema_set_auto_sync_mode(false, true);
        state.cinema_ai_sync_mismatch.set(false);
        state.cinema_restart_auto_sync(true);
    } else if !res.tracks.is_empty() {
        state.external_subs.set(res.tracks);
    }
}

/// Silently extracts a 12s HLS audio anchor inside **Segmen 2** (~12–13m mark) right after
/// Segmen 1 locks, aligns Segmen 2 independently via Groq Whisper, and bakes BOTH segments'
/// exact offsets into one crisp non-overlapping 23-minute subtitle track!
#[allow(clippy::too_many_arguments)]
pub(super) async fn calibrate_paired_segment_two_in_background(
    mut state: AppState,
    supa_ai: savero_backend::supabase::SupabaseClient,
    hls_src: HlsSyncSource,
    media_playlist: savero_core::hls_audio::HlsMediaPlaylist,
    mut paired_stitched_cues: Signal<
        std::collections::HashMap<String, Vec<savero_core::subtitles::CinemaSubtitleCue>>,
    >,
    expected_pb_gen: u64,
    sub_id: String,
    seg1_cues: Vec<savero_core::subtitles::CinemaSubtitleCue>,
    seg1_offset_sec: f64,
    seg2_cues: Vec<savero_core::subtitles::CinemaSubtitleCue>,
    est_split_sec: f64,
) {
    let seg2_anchors = pick_dialogue_anchors(&seg2_cues, 660.0, 2);
    let rel_anchor = seg2_anchors
        .first()
        .copied()
        .unwrap_or(75.0)
        .clamp(35.0, 260.0);
    let target_video_sec = est_split_sec + rel_anchor;

    let Ok(ext2) =
        extract_hls_background_audio(&hls_src, Some(media_playlist), target_video_sec, 12.0).await
    else {
        return;
    };
    if *state.cinema_playback_gen.peek() != expected_pb_gen
        || state.selected_sub_id.peek().as_deref() != Some(sub_id.as_str())
    {
        return;
    }

    let provisional_seg2: Vec<savero_core::subtitles::CinemaSubtitleCue> = seg2_cues
        .iter()
        .map(|c| savero_core::subtitles::CinemaSubtitleCue {
            start: c.start + est_split_sec,
            end: c.end + est_split_sec,
            text: c.text.clone(),
        })
        .collect();
    let candidates = build_candidate_cues_window(&provisional_seg2, ext2.clip_start_sec, 95.0, 140);
    if candidates.is_empty() {
        return;
    }

    let Ok(resp2) = supa_ai
        .sync_subtitle_with_audio(
            &ext2.base64,
            &ext2.mime,
            ext2.clip_start_sec,
            ext2.clip_duration_sec,
            &candidates,
        )
        .await
    else {
        return;
    };
    if *state.cinema_playback_gen.peek() != expected_pb_gen
        || state.selected_sub_id.peek().as_deref() != Some(sub_id.as_str())
    {
        return;
    }

    if resp2.status.as_deref() == Some("locked")
        && let Some(raw_off2) = resp2.offset_sec
    {
        // `provisional = seg2 + est_split`; Whisper matched `provisional ≈ video + raw_off2`
        // => exact video-time shift for raw `seg2` is `est_split - raw_off2`!
        let exact_seg2_shift = ((est_split_sec - raw_off2) * 20.0).round() / 20.0;
        let seg2_first = seg2_cues.first().map(|c| c.start).unwrap_or(15.0).min(25.0);
        let boundary = (exact_seg2_shift + seg2_first - 1.5)
            .max(est_split_sec - 90.0)
            .max(300.0);
        let baked = stitch_paired_segments_with_offsets(
            &seg1_cues,
            seg1_offset_sec,
            &seg2_cues,
            exact_seg2_shift,
            boundary,
        );
        if !baked.is_empty() {
            if sub_id.starts_with("__paired_stitched_")
                && let Ok(mut cache) = paired_stitched_cues.try_write()
            {
                cache.insert(sub_id, baked.clone());
            }
            state.active_sub_cues.set(baked);
            state.save_verified_sub_offset(0.0, 1.0);
            state.cinema_auto_sync_locked.set(true);
            state.cinema_ai_sync_pct.set(100);
            state
                .cinema_auto_sync_status
                .set("Sinkron 2-in-1 (Seg 1 & 2)".to_owned());
        }
    }
}

/// Isolated pause-overlay episode metadata & synopsis leaf (dynamically switches between
/// Segmen 1 and Segmen 2 on paired 2-in-1 cartoon streams without re-rendering the player shell!).
#[component]
pub(super) fn CinemaPauseEpisodeSegmentMeta(
    badge_text: String,
    active_ep: Option<CinemaEpisodeItem>,
    fallback_synopsis: String,
) -> Element {
    let state = use_context::<AppState>();
    let cur_sec = (state.cinema_current_sec)();
    let dur_sec = (state.cinema_duration_sec)();

    if let Some(ep) = active_ep {
        if ep.is_paired() {
            let split_sec = ep.split_sec_for_duration(dur_sec);
            let in_second = cur_sec >= split_sec;
            let seg_title = if in_second {
                ep.paired_second_title
                    .as_deref()
                    .unwrap_or(ep.primary_segment_title())
            } else {
                ep.primary_segment_title()
            };
            let part_tag = if in_second {
                "Bagian 2/2"
            } else {
                "Bagian 1/2"
            };
            let seg_overview = if in_second {
                ep.paired_second_overview
                    .as_deref()
                    .filter(|s| !s.is_empty())
                    .unwrap_or(&fallback_synopsis)
            } else {
                let p = ep.primary_segment_overview();
                if !p.is_empty() {
                    p
                } else {
                    fallback_synopsis.as_str()
                }
            };
            return rsx! {
                div { class: "nf-pause-meta tnum",
                    span { "{badge_text}" }
                    span { "{seg_title}" }
                    span { class: "cw-paired-pill-inline", "{part_tag}" }
                    span { "{format_mm_ss(cur_sec)}" }
                }
                if !seg_overview.is_empty() {
                    p { class: "nf-pause-synopsis clamp-3", "{seg_overview}" }
                }
            };
        }
        return rsx! {
            div { class: "nf-pause-meta tnum",
                span { "{badge_text}" }
                span { "{ep.name}" }
                span { "{format_mm_ss(cur_sec)}" }
            }
            if !fallback_synopsis.is_empty() {
                p { class: "nf-pause-synopsis clamp-3", "{fallback_synopsis}" }
            }
        };
    }

    rsx! {
        div { class: "nf-pause-meta tnum",
            span { "{badge_text}" }
            span { "{format_mm_ss(cur_sec)}" }
        }
        if !fallback_synopsis.is_empty() {
            p { class: "nf-pause-synopsis clamp-3", "{fallback_synopsis}" }
        }
    }
}

/// Isolated interactive chapter-jump pills & active-segment synopsis for paired 2-in-1 episodes.
#[component]
pub(super) fn CinemaPairedSegmentChips(
    ep: CinemaEpisodeItem,
    fallback_synopsis: String,
    on_seek: EventHandler<f64>,
) -> Element {
    let state = use_context::<AppState>();
    let cur_sec = (state.cinema_current_sec)();
    let dur_sec = (state.cinema_duration_sec)();
    let split_sec = ep.split_sec_for_duration(dur_sec);
    let in_second = cur_sec >= split_sec;
    let seg1_title = ep.primary_segment_title().to_owned();
    let seg2_title = ep
        .paired_second_title
        .clone()
        .unwrap_or_else(|| "Bagian 2".to_owned());
    let active_synopsis = if in_second {
        ep.paired_second_overview
            .as_deref()
            .filter(|s| !s.is_empty())
            .unwrap_or(&fallback_synopsis)
    } else {
        let p = ep.primary_segment_overview();
        if !p.is_empty() {
            p
        } else {
            fallback_synopsis.as_str()
        }
    };

    rsx! {
        div { class: "cw-paired-seg-block",
            div { class: "cw-seg-track",
                button {
                    class: if !in_second { "cw-seg-btn active" } else { "cw-seg-btn" },
                    title: "Lompat ke Bagian 1 — {seg1_title} (0:00)",
                    onclick: move |_| on_seek.call(0.0),
                    span { class: "cw-seg-idx tnum", "1" }
                    span { class: "cw-seg-title truncate", "{seg1_title}" }
                    span { class: "cw-seg-time tnum", "0:00" }
                }
                span { class: "cw-seg-sep", "aria-hidden": "true" }
                button {
                    class: if in_second { "cw-seg-btn active" } else { "cw-seg-btn" },
                    title: "Lompat ke Bagian 2 — {seg2_title} (~{format_mm_ss(split_sec)})",
                    onclick: move |_| on_seek.call(split_sec),
                    span { class: "cw-seg-idx tnum", "2" }
                    span { class: "cw-seg-title truncate", "{seg2_title}" }
                    span { class: "cw-seg-time tnum", "~{format_mm_ss(split_sec)}" }
                }
            }
            if !active_synopsis.is_empty() {
                p { class: "cw-synopsis clamp-2", "{active_synopsis}" }
            }
        }
    }
}

/// Isolated Netflix-authentic horizontal scrubber row: full-width track + inline remaining time
/// right at the end of the bar (zero top time clutter, zero dot separators).
#[component]
pub(super) fn CinemaProScrubber(on_seek: EventHandler<f64>) -> Element {
    let state = use_context::<AppState>();
    let (cur_sec, dur_sec, _buf_sec, pct, buf_pct) = safe_playback_bounds(
        (state.cinema_current_sec)(),
        (state.cinema_duration_sec)(),
        (state.cinema_buffered_sec)(),
    );
    let rate = (state.cinema_playback_rate)();
    let now_local = chrono::Local::now();
    let now_hm = (
        chrono::Timelike::hour(&now_local),
        chrono::Timelike::minute(&now_local),
    );
    let (rem_str, finish_str) =
        savero_core::models::format_remaining_and_finish_clock(cur_sec, dur_sec, rate, now_hm);
    let rem_display = rem_str.trim_start_matches('-').to_owned();
    let time_title = if finish_str.is_empty() {
        format_mm_ss(cur_sec)
    } else {
        format!("{}   {finish_str}", format_mm_ss(cur_sec))
    };

    rsx! {
        div { class: "nf-scrubber-row",
            div {
                class: "pro-scrubber",
                "data-savero-scrubber": "1",
                "data-dur": "{dur_sec:.1}",
                div { class: "pro-scrub-tooltip tnum", "{format_mm_ss(cur_sec)}" }
                div { class: "pro-scrub-track",
                    div { class: "pro-scrub-buffered", style: "width:{buf_pct:.2}%;" }
                    div { class: "pro-scrub-hover" }
                    div { class: "pro-scrub-fill", style: "width:{pct:.2}%;" }
                }
                div { class: "pro-scrub-thumb", style: "left:{pct:.2}%;" }
                input {
                    class: "pro-scrub-input",
                    r#type: "range",
                    min: "0",
                    max: "{dur_sec:.1}",
                    step: "0.5",
                    value: "{cur_sec:.1}",
                    oninput: move |ev| {
                        if let Ok(sec) = ev.value().parse::<f64>() {
                            on_seek.call(sec);
                        }
                    },
                }
            }
            span {
                class: "nf-scrubber-rem tnum",
                title: "{time_title}",
                "{rem_display}"
            }
        }
    }
}

/// Netflix-authentic Skip Intro / Recap / Preview button with smooth continuous
/// 60/120fps left-to-right white progress fill sweep (dual-layer contrast-safe clip-path).
#[component]
pub(super) fn CinemaSkipIntroOverlay(hud_shown: bool) -> Element {
    let state = use_context::<AppState>();

    let cur = (state.cinema_current_sec)();
    let dur = (state.cinema_duration_sec)();
    let off = (state.cinema_sub_offset_sec)();
    let is_paused = (state.cinema_is_paused)();
    let segs = state.cinema_skip_segments.read();
    let skipped = state.cinema_skipped_segments.read();
    let guard_until = (state.cinema_skip_seek_guard_until_ms)();
    let auto_skip = (state.prefs)().auto_skip_intro;

    // Only apply small studio-bumper offsets (<= 4.5s) to intro markers; large subtitle-only
    // offsets (e.g. -8.6s B-part shift) belong to the subtitle file, NOT the video intro!
    let skip_off = if off.abs() <= 4.5 { off } else { 0.0 };
    let Some(prompt) = segs.active_skip_prompt(cur, dur, skip_off) else {
        return rsx! {};
    };

    let seg_key = (prompt.kind, prompt.target_sec.round() as i64);
    let now_ms = chrono::Utc::now().timestamp_millis();
    // Hide immediately during seek transition (3.2s guard) AND if keyframe snap landed within 10s
    // of the skipped target, without ever stranding playback if user rewinds deep into the intro.
    if now_ms < guard_until
        || (skipped.contains(&seg_key) && cur >= prompt.target_sec - 10.0)
    {
        return rsx! {};
    }

    // Opt-in automatic intro/recap skip (fires strictly once per unique segment)
    if auto_skip
        && matches!(
            prompt.kind,
            MediaSegmentKind::Intro | MediaSegmentKind::Recap
        )
    {
        drop(segs);
        drop(skipped);
        let _ = state.cinema_execute_skip_prompt(&prompt, true);
        return rsx! {};
    }

    let target = prompt.target_sec;
    let label = prompt.label;
    let prompt_click = prompt.clone();
    let sweep_sec = (target - cur).clamp(4.5, 14.0);
    let cls = match (hud_shown, is_paused) {
        (true, true) => "nf-skip-btn nf-sweep-btn hud-up is-paused",
        (true, false) => "nf-skip-btn nf-sweep-btn hud-up",
        (false, true) => "nf-skip-btn nf-sweep-btn is-paused",
        (false, false) => "nf-skip-btn nf-sweep-btn",
    };
    let sweep_key = format!("skip-{label}-{}", target.round() as i64);

    rsx! {
        button {
            key: "{sweep_key}",
            r#type: "button",
            class: "{cls}",
            style: "--sweep-dur:{sweep_sec:.1}s;",
            title: "{label} (S)",
            onclick: move |ev| {
                ev.stop_propagation();
                let _ = state.cinema_execute_skip_prompt(&prompt_click, false);
            },
            span { class: "nf-sweep-base", "{label}" }
            span { class: "nf-sweep-fill-layer", "aria-hidden": "true", "{label}" }
        }
    }
}

/// Netflix-authentic Post-Play two-button strip (`Tonton Credits` + animated fill-sweep `▶ Episode Berikutnya`).
/// Zero API source badges, zero chunky card boxes, borderless Apple craft.
#[component]
pub(super) fn CinemaPostPlayOverlay(
    current_item: CinemaPlaybackItem,
    active_ep: Option<CinemaEpisodeItem>,
    next_ep: Option<CinemaPlaybackItem>,
    next_ep_meta: Option<CinemaEpisodeItem>,
    skipped_fillers: usize,
    related_first: Option<CinemaCatalogItem>,
    hud_shown: bool,
) -> Element {
    let mut state = use_context::<AppState>();
    let mut dismissed_key = use_signal(String::new);
    let mut countdown_sec = use_signal(|| 5u8);
    let mut countdown_started_key = use_signal(String::new);

    let ep_key = format!(
        "{}:{}:s{}:e{}",
        current_item.media_type.as_str(),
        current_item.tmdb_id.unwrap_or(0),
        current_item.season,
        current_item.episode
    );

    let cur = (state.cinema_current_sec)();
    let dur = (state.cinema_duration_sec)();
    let off = (state.cinema_sub_offset_sec)();
    let is_paused = (state.cinema_is_paused)();
    let auto_next_enabled = (state.prefs)().auto_next_episode;

    if dur < 60.0 || dismissed_key() == ep_key {
        return rsx! {};
    }

    let segs = state.cinema_skip_segments.read();
    let ext_cues = state.active_sub_cues.read();
    let vtt_cues = state.cinema_captured_vtt_cues.read();
    let cues_ref: &[savero_core::subtitles::CinemaSubtitleCue] = if !ext_cues.is_empty() {
        &ext_cues
    } else {
        &vtt_cues
    };

    let paired_min_credits_sec = active_ep.as_ref().filter(|e| e.is_paired()).map(|e| {
        let split = e.split_sec_for_duration(dur);
        split + (dur - split) * 0.78
    });

    let Some((credits_start, _source)) =
        segs.effective_credits_start_sec_with_floor(dur, off, cues_ref, paired_min_credits_sec)
    else {
        return rsx! {};
    };

    if cur < credits_start {
        if countdown_started_key() == ep_key {
            countdown_started_key.set(String::new());
            countdown_sec.set(5);
        }
        return rsx! {};
    }

    if let Some(ne_target) = next_ep.clone()
        && auto_next_enabled
        && countdown_started_key() != ep_key
    {
        countdown_started_key.set(ep_key.clone());
        countdown_sec.set(5);
        let key_guard = ep_key.clone();
        spawn(async move {
            for rem in (0u8..5).rev() {
                tokio::time::sleep(std::time::Duration::from_secs(1)).await;
                if dismissed_key.try_read().is_ok_and(|g| *g == key_guard) {
                    return;
                }
                if countdown_started_key
                    .try_read()
                    .is_ok_and(|g| *g != key_guard)
                {
                    return;
                }
                while *state.cinema_is_paused.peek() {
                    tokio::time::sleep(std::time::Duration::from_millis(300)).await;
                    if dismissed_key.try_read().is_ok_and(|g| *g == key_guard) {
                        return;
                    }
                }
                if let Ok(mut c) = countdown_sec.try_write() {
                    *c = rem;
                }
            }
            if dismissed_key.try_read().is_ok_and(|g| *g != key_guard)
                && countdown_started_key
                    .try_read()
                    .is_ok_and(|g| *g == key_guard)
            {
                let next_binge = (*state.cinema_consecutive_binge_eps.peek()).saturating_add(1);
                state.cinema_consecutive_binge_eps.set(next_binge);
                state.open_cinema_player(ne_target, true);
            }
        });
    }

    let strip_cls = if hud_shown {
        "nf-postplay-strip hud-up"
    } else {
        "nf-postplay-strip"
    };
    let key_dismiss = ep_key.clone();

    if let Some(ne) = next_ep {
        let ep_badge = format!("S{} E{}", ne.season, ne.episode);
        let ep_title = next_ep_meta
            .as_ref()
            .map(|m| m.name.clone())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("Episode {}", ne.episode));
        let _secs_left = countdown_sec();
        let next_btn_cls = if !auto_next_enabled {
            "nf-postplay-next nf-sweep-btn is-static"
        } else if is_paused {
            "nf-postplay-next nf-sweep-btn is-paused"
        } else {
            "nf-postplay-next nf-sweep-btn"
        };

        rsx! {
            div {
                class: "{strip_cls}",
                onclick: move |ev| ev.stop_propagation(),
                div { class: "nf-postplay-caption",
                    span { class: "nf-postplay-ep tnum", "{ep_badge}" }
                    span { class: "nf-postplay-name truncate", "{ep_title}" }
                    if skipped_fillers > 0 {
                        span { class: "nf-postplay-skip-note tnum", "Lewati {skipped_fillers} filler" }
                    }
                }
                div { class: "nf-postplay-btns",
                    button {
                        r#type: "button",
                        class: "nf-postplay-credits",
                        onclick: move |_| {
                            dismissed_key.set(key_dismiss.clone());
                        },
                        "Tonton Credits"
                    }
                    button {
                        key: "pp-{ep_key}",
                        r#type: "button",
                        class: "{next_btn_cls}",
                        style: "--sweep-dur:5s;",
                        onclick: move |_| {
                            state.cinema_consecutive_binge_eps.set(0);
                            state.open_cinema_player(ne.clone(), true);
                        },
                        span { class: "nf-sweep-base",
                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                            span { "Episode Berikutnya" }
                        }
                        span { class: "nf-sweep-fill-layer", "aria-hidden": "true",
                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                            span { "Episode Berikutnya" }
                        }
                    }
                }
            }
        }
    } else if let Some(rel) = related_first {
        let rel_open = rel.clone();
        rsx! {
            div {
                class: "{strip_cls}",
                onclick: move |ev| ev.stop_propagation(),
                div { class: "nf-postplay-caption",
                    span { class: "nf-postplay-name truncate", "{rel.title}" }
                }
                div { class: "nf-postplay-btns",
                    button {
                        r#type: "button",
                        class: "nf-postplay-credits",
                        onclick: move |_| {
                            dismissed_key.set(key_dismiss.clone());
                        },
                        "Tonton Credits"
                    }
                    button {
                        r#type: "button",
                        class: "nf-postplay-next nf-sweep-btn is-static",
                        onclick: move |_| {
                            state.set_cinema_fullscreen(false);
                            state.active_playback.set(None);
                            state.open_cinema_detail(rel_open.clone());
                        },
                        span { class: "nf-sweep-base",
                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                            span { "Lihat Tontonan" }
                        }
                        span { class: "nf-sweep-fill-layer", "aria-hidden": "true",
                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                            span { "Lihat Tontonan" }
                        }
                    }
                }
            }
        }
    } else {
        rsx! {}
    }
}

/// Netflix-style In-Player Episode Picker Popover (works seamlessly in Windowed, Theater, AND True Fullscreen!).
#[component]
pub(super) fn CinemaNetflixEpisodesPopover(
    item: CinemaPlaybackItem,
    seasons_list: Vec<i32>,
    episodes: Vec<CinemaEpisodeItem>,
    watch_season: i32,
    filler_data: Option<savero_core::models::CinemaAnimeFillerData>,
    hide_filler: bool,
    on_select_season: EventHandler<i32>,
    on_close: EventHandler<()>,
) -> Element {
    let mut state = use_context::<AppState>();
    let today_ymd = chrono::Local::now().format("%Y-%m-%d").to_string();

    rsx! {
        div {
            class: "pro-popover nf-ep-popover anim-modal",
            onclick: move |ev| ev.stop_propagation(),

            div { class: "nf-ep-pop-head",
                div { class: "nf-ep-pop-head-left",
                    if seasons_list.len() > 1 {
                        select {
                            class: "nf-ep-pop-season-select",
                            title: "Pilih Season",
                            value: "{watch_season}",
                            onchange: move |ev| {
                                if let Ok(s_num) = ev.value().parse::<i32>() {
                                    on_select_season.call(s_num);
                                }
                            },
                            for s_num in seasons_list.iter().copied() {
                                option {
                                    key: "nfps-{s_num}",
                                    value: "{s_num}",
                                    selected: watch_season == s_num,
                                    "Season {s_num}"
                                }
                            }
                        }
                    } else {
                        span { class: "nf-ep-pop-title", "Daftar Episode" }
                    }
                    span { class: "nf-ep-pop-count tnum", "{episodes.len()} ep" }
                }
                button {
                    r#type: "button",
                    class: "ps-close-btn",
                    title: "Tutup",
                    onclick: move |_| on_close.call(()),
                    SvgIcon { path: ICON_CLOSE, size: 14 }
                }
            }

            div { class: "nf-ep-pop-list",
                if episodes.is_empty() {
                    div { class: "nf-ep-pop-empty", "Memuat daftar episode…" }
                }
                for ep in episodes.iter() {
                    {
                        let is_cur = item.season == ep.season_number && item.episode == ep.episode_number;
                        let ep_fk = filler_data.as_ref().and_then(|fd| {
                            fd.kind_for_episode(ep.season_number, ep.episode_number, ep.tmdb_episode_number)
                        });
                        if hide_filler
                            && !is_cur
                            && ep_fk.is_some_and(savero_core::models::AnimeFillerKind::is_skippable)
                        {
                            rsx! {}
                        } else {
                            let is_unrel = !is_cur && ep.is_unreleased_on(&today_ymd);
                            let mut target = item.clone();
                            target.season = ep.season_number;
                            target.episode = ep.episode_number;
                            target.start_at_seconds = 0.0;
                            rsx! {
                                button {
                                    key: "nfpe-{ep.id}",
                                    r#type: "button",
                                    class: if is_cur {
                                        "nf-ep-pop-row active"
                                    } else if is_unrel {
                                        "nf-ep-pop-row is-unreleased"
                                    } else {
                                        "nf-ep-pop-row"
                                    },
                                    onclick: move |_| {
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.open_cinema_player(target.clone(), true);
                                        on_close.call(());
                                    },
                                    div { class: "nf-ep-pop-thumb",
                                        if let Some(st) = &ep.still_url {
                                            img { src: "{st}", loading: "lazy", decoding: "async" }
                                        }
                                        if is_cur {
                                            div { class: "cw-side-playing-badge",
                                                EqualizerBarsSvg { size: 12 }
                                            }
                                        } else {
                                            span { class: "nf-ep-pop-num tnum", "{ep.episode_number}" }
                                        }
                                    }
                                    div { class: "nf-ep-pop-meta",
                                        div { class: "nf-ep-pop-top",
                                            span { class: "nf-ep-pop-name truncate", "{ep.name}" }
                                            if let Some(fk) = ep_fk {
                                                CinemaAnimeFillerBadge { kind: fk, icon_only: true }
                                            }
                                            if let Some(rt) = ep.runtime {
                                                span { class: "nf-ep-pop-rt tnum", "{rt}m" }
                                            }
                                        }
                                        if !ep.overview.trim().is_empty() {
                                            span { class: "nf-ep-pop-desc clamp-2", "{ep.overview}" }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Top-Right Corner Server Switcher Popover (right beside `Nonton Bareng`, ZERO provider brand names!).
#[component]
pub(super) fn CinemaServerSwitcherPopover(
    item: CinemaPlaybackItem,
    paired_stitched_cues: Signal<
        std::collections::HashMap<String, Vec<savero_core::subtitles::CinemaSubtitleCue>>,
    >,
    on_close: EventHandler<()>,
) -> Element {
    let mut state = use_context::<AppState>();
    let provider = (state.active_provider)();
    let provider_health = (state.provider_health)();
    let fastest_alt = provider_health
        .iter()
        .filter(|h| h.ok && h.ping_ms.is_some())
        .min_by_key(|h| h.ping_ms.unwrap_or(9999))
        .copied();

    rsx! {
        div {
            class: "pro-popover pro-popover-top-right srv-popover anim-modal",
            onclick: move |ev| ev.stop_propagation(),

            div { class: "ps-head",
                span { class: "ps-head-title", "Pilih Server" }
                button {
                    r#type: "button",
                    class: "ps-close-btn",
                    title: "Tutup",
                    onclick: move |_| on_close.call(()),
                    SvgIcon { path: ICON_CLOSE, size: 14 }
                }
            }

            div { class: "ps-body",
                div { class: "ps-menu-list",
                    for p in EmbedProviderId::ALL {
                        {
                            let h = provider_health.iter().find(|x| x.provider == p).copied();
                            let is_fastest = fastest_alt.is_some_and(|f| f.provider == p);
                            let offset_key_for_p = AppState::subtitle_offset_key(&item, p);
                            let is_act = p == provider;
                            rsx! {
                                button {
                                    key: "tsrv-{p.as_str()}",
                                    r#type: "button",
                                    class: if is_act { "ps-opt-row active" } else { "ps-opt-row" },
                                    onclick: move |_| {
                                        state.switch_cinema_provider(p, true);
                                        state.cinema_sub_scale.set(1.0);
                                        let mut next_prefs = (state.prefs)();
                                        next_prefs.preferred_provider = p;
                                        let cached_off = next_prefs
                                            .subtitle_offsets
                                            .get(&offset_key_for_p)
                                            .copied();
                                        state.cinema_sub_offset_sec.set(cached_off.unwrap_or(0.0));
                                        state.cinema_auto_sync_locked.set(cached_off.is_some());
                                        state.cinema_ai_sync_busy.set(false);
                                        state.cinema_ai_sync_queued.set(false);
                                        state.cinema_ai_sync_done_banner.set(false);
                                        state.cinema_ai_sync_lang.set(None);
                                        state.cinema_ai_sync_attempts.set(0);
                                        state.cinema_ai_sync_cooldown_until_ms.set(0);
                                        let keeping_paired_sub = (state.selected_sub_id)()
                                            .as_deref()
                                            .is_some_and(|id| id.starts_with("__paired_stitched_"));
                                        if p.has_builtin_subtitles()
                                            && next_prefs.prefer_provider_subtitles
                                            && !keeping_paired_sub
                                        {
                                            state.selected_sub_id.set(None);
                                            state.active_sub_cues.set(Vec::new());
                                        } else if !p.has_builtin_subtitles()
                                            && (state.selected_sub_id)().is_none()
                                            && let Some(ext_indo) = (state.external_subs)()
                                                .into_iter()
                                                .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                                                .or_else(|| (state.external_subs)().into_iter().next())
                                        {
                                            let tmdb = (state.tmdb)();
                                            let cached_stitched = paired_stitched_cues.peek().get(&ext_indo.id).cloned();
                                            state.selected_sub_id.set(Some(ext_indo.id));
                                            if let Some(cues) = cached_stitched {
                                                state.active_sub_cues.set(cues);
                                            } else if !ext_indo.url.is_empty() {
                                                spawn(async move {
                                                    let parsed = tmdb.download_subtitle_cues(&ext_indo.url).await;
                                                    state.active_sub_cues.set(parsed);
                                                });
                                            }
                                        }
                                        state.save_prefs(next_prefs);
                                        on_close.call(());
                                    },
                                    div { class: "ps-srv-left",
                                        span { class: "ps-srv-name", "{p.display_name()}" }
                                        span { class: "ps-srv-tier", "{p.tier_note()}" }
                                    }
                                    div { class: "ps-srv-right tnum",
                                        if is_fastest {
                                            span { class: "pro-fast-dot" }
                                        }
                                        if let Some(health) = h {
                                            if let Some(ms) = health.ping_ms {
                                                span { "{ms} ms" }
                                            } else {
                                                span { "Lambat" }
                                            }
                                        }
                                        if is_act {
                                            SvgIcon { path: ICON_CHECK, size: 14 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Resolves the next playable episode across seasons cleanly; returns `None` at the series finale.
/// Optionally skips Anime Filler / Recap episodes when `auto_skip_filler` is enabled!
pub(super) fn next_episode_target_with_filler(
    current: &CinemaPlaybackItem,
    episodes: &[CinemaEpisodeItem],
    seasons: &[i32],
    filler_data: Option<&savero_core::models::CinemaAnimeFillerData>,
    auto_skip_filler: bool,
) -> Option<(CinemaPlaybackItem, usize)> {
    if current.media_type == CinemaMediaType::Movie {
        return None;
    }
    let cur_s = current.season.max(1);
    let cur_e = current.episode.max(1);

    // 1. Check loaded episodes for the active season first
    let mut in_season: Vec<&CinemaEpisodeItem> = episodes
        .iter()
        .filter(|e| e.season_number == cur_s)
        .collect();
    in_season.sort_by_key(|e| e.episode_number);

    let mut skipped_fillers = 0usize;
    for cand in in_season.iter().filter(|e| e.episode_number > cur_e) {
        if auto_skip_filler
            && let Some(fd) = filler_data
            && let Some(kind) =
                fd.kind_for_episode(cand.season_number, cand.episode_number, cand.tmdb_episode_number)
            && kind.is_skippable()
        {
            skipped_fillers += 1;
            continue;
        }
        let mut next = current.clone();
        next.season = cand.season_number;
        next.episode = cand.episode_number;
        next.start_at_seconds = 0.0;
        return Some((next, skipped_fillers));
    }

    // 2. If active season episodes were loaded and we are at/past the last playable one, advance to next season
    if !in_season.is_empty() {
        let next_season = seasons
            .iter()
            .copied()
            .filter(|s| *s > cur_s)
            .min()
            .or_else(|| {
                current
                    .total_seasons
                    .filter(|&tot| cur_s < tot)
                    .map(|_| cur_s + 1)
            });
        if let Some(ns) = next_season {
            let mut next = current.clone();
            next.season = ns;
            next.episode = 1;
            next.start_at_seconds = 0.0;
            return Some((next, skipped_fillers));
        }
        return None;
    }

    // 3. Fallback when TMDB episodes haven't hydrated yet: increment episode cleanly
    let mut next = current.clone();
    next.episode = cur_e + 1;
    next.start_at_seconds = 0.0;
    Some((next, 0))
}

/// Backward-compatible wrapper preserving callers without filler awareness.
pub(super) fn next_episode_target(
    current: &CinemaPlaybackItem,
    episodes: &[CinemaEpisodeItem],
    seasons: &[i32],
) -> Option<CinemaPlaybackItem> {
    next_episode_target_with_filler(current, episodes, seasons, None, false).map(|(it, _)| it)
}

/// Computes panic-free `(cur_sec, dur_sec, buf_sec, pct, buf_pct)` even when resuming
/// Continue Watching at `cur > 60s` before the video reports its real duration (`dur == 0.0`)
/// or when provider telemetry sends `NaN` / negative / infinite floats.
pub(super) fn safe_playback_bounds(
    raw_cur: f64,
    raw_dur: f64,
    raw_buf: f64,
) -> (f64, f64, f64, f64, f64) {
    let cur = if raw_cur.is_finite() && raw_cur > 0.0 {
        raw_cur
    } else {
        0.0
    };
    let dur = if raw_dur.is_finite() && raw_dur > 0.0 {
        raw_dur.max(cur).max(60.0)
    } else {
        cur.max(60.0)
    };
    let buf = if raw_buf.is_finite() && raw_buf > 0.0 {
        raw_buf.max(cur).min(dur)
    } else {
        cur
    };
    let pct = ((cur / dur) * 100.0).clamp(0.0, 100.0);
    let buf_pct = ((buf / dur) * 100.0).clamp(0.0, 100.0).max(pct);
    (cur, dur, buf, pct, buf_pct)
}

#[cfg(test)]
mod tests {
    use super::{next_episode_target, safe_playback_bounds};
    use savero_core::models::{CinemaEpisodeItem, CinemaMediaType, CinemaPlaybackItem};

    fn sample_tv_item(season: i32, episode: i32) -> CinemaPlaybackItem {
        CinemaPlaybackItem {
            media_type: CinemaMediaType::Tv,
            tmdb_id: Some(100088),
            imdb_id: None,
            mal_id: None,
            title: "The Last of Us".to_owned(),
            poster_path: None,
            backdrop_path: None,
            overview: None,
            season,
            episode,
            total_seasons: Some(2),
            total_episodes: Some(16),
            anime_audio: None,
            start_at_seconds: 120.0,
        }
    }

    fn sample_ep(season: i32, episode: i32) -> CinemaEpisodeItem {
        CinemaEpisodeItem {
            id: i64::from(season * 100 + episode),
            season_number: season,
            episode_number: episode,
            name: format!("Ep {episode}"),
            overview: String::new(),
            still_url: None,
            runtime: Some(50),
            air_date: None,
            tmdb_episode_number: Some(episode),
            paired_second_title: None,
            paired_second_overview: None,
            paired_second_still_url: None,
            paired_second_tmdb_ep: None,
            paired_split_ratio: None,
        }
    }

    #[test]
    fn resume_continue_watching_before_duration_never_panics() {
        // Exact crash scenario: user resumed at 1:15 (75s) or 27:00 (1620s) while dur is still 0.0
        let (cur, dur, buf, pct, buf_pct) = safe_playback_bounds(1620.0, 0.0, 1620.0);
        assert!((cur - 1620.0).abs() < 0.01);
        assert!((dur - 1620.0).abs() < 0.01);
        assert!((buf - 1620.0).abs() < 0.01);
        assert!((pct - 100.0).abs() < 0.01);
        assert!((buf_pct - 100.0).abs() < 0.01);
    }

    #[test]
    fn non_finite_and_negative_telemetry_never_panics() {
        let (cur, dur, buf, pct, buf_pct) = safe_playback_bounds(f64::NAN, -10.0, f64::INFINITY);
        assert_eq!(cur, 0.0);
        assert_eq!(dur, 60.0);
        assert_eq!(buf, 0.0);
        assert_eq!(pct, 0.0);
        assert_eq!(buf_pct, 0.0);
    }

    #[test]
    fn next_episode_advances_within_season_and_crosses_season_boundary() {
        let eps_s1 = vec![sample_ep(1, 1), sample_ep(1, 2), sample_ep(1, 3)];
        let next_mid = next_episode_target(&sample_tv_item(1, 2), &eps_s1, &[1, 2]);
        assert!(matches!(
            next_mid,
            Some(ref n) if n.season == 1 && n.episode == 3 && n.start_at_seconds == 0.0
        ));

        let next_s2 = next_episode_target(&sample_tv_item(1, 3), &eps_s1, &[1, 2]);
        assert!(matches!(
            next_s2,
            Some(ref n) if n.season == 2 && n.episode == 1 && n.start_at_seconds == 0.0
        ));

        let eps_s2 = vec![sample_ep(2, 1), sample_ep(2, 2)];
        let finale = next_episode_target(&sample_tv_item(2, 2), &eps_s2, &[1, 2]);
        assert!(finale.is_none());
    }

    #[test]
    fn next_episode_auto_skips_anime_filler_and_recap_when_enabled() {
        use savero_core::models::{
            AnimeEpisodeFillerEntry, AnimeFillerKind, CinemaAnimeFillerData,
        };
        let eps = vec![
            sample_ep(1, 1),
            sample_ep(1, 2),
            sample_ep(1, 3),
            sample_ep(1, 4),
        ];
        let filler = CinemaAnimeFillerData {
            tmdb_id: 100088,
            episodes: vec![
                AnimeEpisodeFillerEntry {
                    episode_number: 1,
                    season_number: Some(1),
                    kind: AnimeFillerKind::Canon,
                    title: None,
                },
                AnimeEpisodeFillerEntry {
                    episode_number: 2,
                    season_number: Some(1),
                    kind: AnimeFillerKind::Filler,
                    title: None,
                },
                AnimeEpisodeFillerEntry {
                    episode_number: 3,
                    season_number: Some(1),
                    kind: AnimeFillerKind::Recap,
                    title: None,
                },
                AnimeEpisodeFillerEntry {
                    episode_number: 4,
                    season_number: Some(1),
                    kind: AnimeFillerKind::Mixed,
                    title: None,
                },
            ],
            ..Default::default()
        };
        let res = super::next_episode_target_with_filler(
            &sample_tv_item(1, 1),
            &eps,
            &[1],
            Some(&filler),
            true,
        );
        assert!(matches!(
            res,
            Some((ref n, skipped)) if n.episode == 4 && skipped == 2
        ));
    }
}
