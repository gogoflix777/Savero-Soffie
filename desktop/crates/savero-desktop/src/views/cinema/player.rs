use super::*;

/// Unified Pro Cinema Laman Player + True OS Fullscreen Theater:
/// - Native WebView2 Subframe Video Bridge with sleek Windows-DPI-scaled crisp icons
/// - YouTube-Inspired Dynamic Luminance Gradient Scrubber + 120fps Hover Timestamp Preview
/// - Gravi Spring Animations: Center Play/Pause Burst, Curved -10s/+10s Ripple Arcs,
///   Hover-Expanding Volume Slider, Morphing Play/Pause/Volume/Fit/Fullscreen Icons & Smooth Theater Zoom
/// - True OS Borderless Fullscreen covering the Windows Taskbar + Ambient Cinema Laman Player
#[component]
pub(super) fn CinemaPlayerWorkspaceView(item: CinemaPlaybackItem, is_fullscreen: bool) -> Element {
    let mut state = use_context::<AppState>();
    let mut show_settings_menu = use_signal(|| false);
    let mut show_sub_menu = use_signal(|| false);
    let mut sub_menu_tab = use_signal(|| SubPickerTab::Tracks);
    let mut show_watch_party_menu = use_signal(|| false);
    let mut show_episodes_menu = use_signal(|| false);
    let mut show_server_menu = use_signal(|| false);
    let mut synopsis_expanded = use_signal(|| false);
    let mut active_tab = use_signal(|| WatchPageTab::Comments);
    let mut watch_comment_draft = use_signal(String::new);
    let mut attach_ts_to_comment = use_signal(|| false);
    let mut hud_visible = use_signal(|| true);
    let mut hud_token = use_signal(|| 0u64);
    let mut show_netflix_pause = use_signal(move || (state.cinema_is_paused)());
    let sub_source_filter = use_signal(|| "all".to_owned());
    let mut user_disabled_sub = use_signal(|| false);
    let mut force_manual_ai_sync = use_signal(|| false);

    // Tactile Gravi Spring feedback animation tokens
    let mut center_burst_tok = use_signal(|| 0u64);
    let mut center_burst_playing = use_signal(|| true);
    let mut ripple_left_tok = use_signal(|| 0u64);
    let mut ripple_right_tok = use_signal(|| 0u64);
    let mut spin_back_tok = use_signal(|| 0u64);
    let mut spin_fwd_tok = use_signal(|| 0u64);
    let mut click_seq = use_signal(|| 0u64);
    let mut smart_rewind_sub_tok = use_signal(|| 0u64);

    let provider = (state.active_provider)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let external_subs = (state.external_subs)();
    let native_subs = (state.cinema_native_subs)();
    let selected_sub = (state.selected_sub_id)();
    let sub_offset = (state.cinema_sub_offset_sec)();
    let ai_sync_busy = (state.cinema_ai_sync_busy)();
    let ai_sync_queued = (state.cinema_ai_sync_queued)();
    let ai_sync_pct = (state.cinema_ai_sync_pct)();
    let ai_sync_lang = (state.cinema_ai_sync_lang)();
    let ai_sync_done_banner = (state.cinema_ai_sync_done_banner)();
    let ai_sync_mismatch = (state.cinema_ai_sync_mismatch)();
    let auto_sync_locked = (state.cinema_auto_sync_locked)();
    let auto_sync_status = (state.cinema_auto_sync_status)();
    let sub_translating = (state.cinema_sub_translating)();
    let ai_sync_active = ((ai_sync_busy || ai_sync_queued) && !auto_sync_locked) || sub_translating;
    let captured_vtt_ready = !(state.cinema_captured_vtt_cues)().is_empty();
    let bridge_ready = (state.cinema_bridge_ready)();
    let frame_ready = (state.cinema_frame_ready)();
    let needs_user_play = (state.cinema_needs_user_play)();
    let is_theater = (state.cinema_theater_mode)() && !is_fullscreen;
    let watch_collection = (state.cinema_watch_collection)();
    let active_slot = (state.cinema_active_slot)();
    let preload_item_opt = (state.cinema_preload_item)();
    let preload_ready = (state.cinema_preload_ready)();
    let outgoing_slot_opt = (state.cinema_outgoing_slot)();
    let provider_blocked = (state.cinema_provider_blocked)();
    let native_chrome = (state.cinema_native_chrome)();
    // Unified single player: Pro HUD is ALWAYS our single player layer (never flickers to a 2nd "old" player).
    // Yields only if a provider displays an interactive CAPTCHA/error wall.
    let pro_hud_active = !native_chrome && !provider_blocked;
    let is_paused = (state.cinema_is_paused)();
    let mut binge_checkin_open = use_signal(|| false);
    let mut binge_checkin_fired = use_signal(|| false);
    let mut loading_elapsed_slow = use_signal(|| false);
    let mut auto_failover_gen = use_signal(|| 0u64);
    let mut curtain_dismissed = use_signal(move || *state.cinema_frame_ready.peek());
    let mut load_pct = use_signal(move || {
        if *state.cinema_frame_ready.peek() {
            100u8
        } else {
            18u8
        }
    });
    let mut unreleased_confirm_ep = use_signal(|| Option::<(i32, i32, i64)>::None);
    let mut active_ep_group_id = use_signal(String::new);
    let mut active_ep_group_tid = use_signal(move || item.tmdb_id.unwrap_or(0));
    let mut active_ep_group_seasons = use_signal(Vec::<(i32, String, Vec<CinemaEpisodeItem>)>::new);
    let mut paired_ref_seeded_gen = use_signal(|| 0u64);
    let mut paired_mode_tid = use_signal(|| 0i64);
    let mut paired_user_opted_out_tid = use_signal(|| 0i64);
    let mut paired_detect_inflight_tid = use_signal(|| 0i64);
    let mut paired_group_label = use_signal(String::new);
    let mut paired_raw_seasons = use_signal(Vec::<(i32, String, Vec<CinemaEpisodeItem>)>::new);
    let mut paired_sub_hydrated_key = use_signal(String::new);
    let mut paired_stitched_cues = use_signal(
        std::collections::HashMap::<String, Vec<savero_core::subtitles::CinemaSubtitleCue>>::new,
    );
    let mut paired_seg_parts = use_signal(|| Option::<PairedSegmentParts>::None);
    let mut switch_resume_attempts = use_signal(|| 0u8);
    let mut switch_resume_last_ms = use_signal(|| 0i64);
    // Fallback break watch when HLS is encrypted/unavailable and Tier B live audio locked only one half:
    // `(pb_gen, pw_key, first_video_sec, first_offset_sec, transition_start_sec, transition_end_sec, triggered)`
    let mut tier_b_break_watch =
        use_signal(|| Option::<(u64, String, f64, f64, f64, f64, bool)>::None);
    let pb_gen = (state.cinema_playback_gen)();
    let ext_subs_len = external_subs.len();
    let pending_resume_target = (state.cinema_prev_pos_before_switch)();

    // Keep subtitle opt-out, switch-resume retries & episode group synchronized
    use_effect(use_reactive!(|(pb_gen,)| {
        let _ = pb_gen;
        user_disabled_sub.set(false);
        force_manual_ai_sync.set(false);
        switch_resume_attempts.set(0);
        switch_resume_last_ms.set(0);
        tier_b_break_watch.set(None);
        if let Some(cur) = state.active_playback.peek().as_ref() {
            let cur_tid = cur.tmdb_id.unwrap_or(0);
            if *active_ep_group_tid.peek() != cur_tid {
                active_ep_group_tid.set(cur_tid);
                active_ep_group_id.set(String::new());
                active_ep_group_seasons.set(Vec::new());
                paired_mode_tid.set(0);
                paired_detect_inflight_tid.set(0);
                paired_group_label.set(String::new());
                paired_raw_seasons.set(Vec::new());
                paired_sub_hydrated_key.set(String::new());
                paired_stitched_cues.write().clear();
                paired_seg_parts.set(None);
            }
        }
    }));

    // Auto-Activate 2-in-1 Paired Mode when video duration (~22–24m) is ~2x TMDB segment runtime (~11–12m),
    // automatically preferring official streaming order (e.g. `Max (US)`) and stitching 2-segment subtitles!
    let live_dur_for_pair = (state.cinema_duration_sec)();
    let watch_eps_len_for_pair = state.cinema_watch_episodes.read().len();
    let watch_detail_ready_for_pair = state.cinema_watch_detail.read().is_some();
    use_effect(use_reactive!(|(
        live_dur_for_pair,
        watch_eps_len_for_pair,
        watch_detail_ready_for_pair,
        pb_gen,
    )| {
        let _ = (watch_eps_len_for_pair, watch_detail_ready_for_pair, pb_gen);
        #[cfg(debug_assertions)]
        if crate::preview::requested_preview_screen().is_some() {
            return;
        }
        let Some(cur_item) = state.active_playback.peek().clone() else {
            return;
        };
        if cur_item.media_type == CinemaMediaType::Movie {
            return;
        }
        let tid = cur_item.tmdb_id.unwrap_or(0);
        if tid <= 0
            || *paired_user_opted_out_tid.peek() == tid
            || *paired_mode_tid.peek() == tid
            || *paired_detect_inflight_tid.peek() == tid
        {
            return;
        }
        let raw_eps = state.cinema_watch_episodes.peek().clone();
        if !is_paired_double_segment_stream(live_dur_for_pair, &raw_eps) {
            return;
        }
        paired_detect_inflight_tid.set(tid);

        let ep_groups = state
            .cinema_watch_detail
            .peek()
            .as_ref()
            .map(|d| d.episode_groups.clone())
            .unwrap_or_default();
        let best_grp = select_preferred_streaming_episode_group(&ep_groups).cloned();
        let target_s = (*state.cinema_watch_season.peek()).max(1);
        let tmdb = (state.tmdb)();
        let pref_lang = state.prefs.peek().auto_subtitle_lang.clone();

        spawn(async move {
            let (base_season_eps, label, fetched_seasons) = if let Some(grp) = best_grp {
                if let Ok(seasons_data) = tmdb.fetch_episode_group_seasons(&grp.id).await
                    && !seasons_data.is_empty()
                {
                    let picked = seasons_data
                        .iter()
                        .find(|(sn, _, _)| *sn == target_s)
                        .or_else(|| seasons_data.first())
                        .map(|(_, _, eps)| eps.clone())
                        .unwrap_or_else(|| raw_eps.clone());
                    (picked, grp.name, seasons_data)
                } else {
                    (raw_eps.clone(), "Standar".to_owned(), Vec::new())
                }
            } else {
                (raw_eps.clone(), "Standar".to_owned(), Vec::new())
            };

            let still_same_show = state
                .active_playback
                .peek()
                .as_ref()
                .and_then(|x| x.tmdb_id)
                == Some(tid);
            if !still_same_show {
                paired_detect_inflight_tid.set(0);
                return;
            }

            let paired_eps = pair_episodes_two_in_one(&base_season_eps);
            if !fetched_seasons.is_empty() {
                paired_raw_seasons.set(fetched_seasons.clone());
                active_ep_group_seasons.set(fetched_seasons);
            }
            paired_group_label.set(label.clone());
            paired_mode_tid.set(tid);
            paired_detect_inflight_tid.set(0);
            active_ep_group_id.set("__paired_auto__".to_owned());
            state.cinema_watch_episodes.set(paired_eps.clone());

            let live_cur_item = state.active_playback.peek().clone().unwrap_or(cur_item);
            let live_pb_gen = *state.cinema_playback_gen.peek();
            let active_paired = paired_eps
                .iter()
                .find(|e| {
                    e.season_number == live_cur_item.season
                        && e.episode_number == live_cur_item.episode
                })
                .cloned();
            if let Some(pep) = active_paired {
                state.show_toast(format!(
                    "Mode 2-in-1 aktif ({label}), episode & subtitle disesuaikan"
                ));
                apply_paired_subtitles_for_episode(
                    state,
                    tmdb,
                    paired_stitched_cues,
                    paired_seg_parts,
                    paired_sub_hydrated_key,
                    live_cur_item,
                    pep,
                    pref_lang,
                    live_dur_for_pair,
                    live_pb_gen,
                )
                .await;
            }
        });
    }));

    // Universal Auto-Subtitle Fallback across ALL 8 Providers (VidFast, VidCore, VidLink,
    // VidSrc.sh, VidSrc.mov, 2Embed, MultiEmbed, EmbedWave):
    // If after 2.6s of playback/bridge readiness the active provider STILL has no active native
    // subtitle showing (including 0 native tracks like VidCore/2Embed/VidSrc!), automatically
    // enable the best Indonesian track from our 3-provider cascade (VidFast Subs -> OpenSub -> SubSense)!
    use_effect(use_reactive!(|(
        pb_gen,
        provider,
        frame_ready,
        bridge_ready,
        ext_subs_len,
    )| {
        #[cfg(debug_assertions)]
        if crate::preview::requested_preview_screen().is_some() {
            return;
        }
        if !(frame_ready || bridge_ready) || ext_subs_len == 0 || *user_disabled_sub.peek() {
            return;
        }
        if state.selected_sub_id.peek().is_some() {
            return;
        }
        let pref_lang = state.prefs.peek().auto_subtitle_lang.clone();
        let wait_ms: u64 = if provider.has_builtin_subtitles() {
            2600
        } else {
            250
        };
        let tmdb = (state.tmdb)();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(wait_ms)).await;
            if *state.cinema_playback_gen.peek() != pb_gen
                || *state.active_provider.peek() != provider
                || *user_disabled_sub.peek()
                || state.selected_sub_id.peek().is_some()
            {
                return;
            }
            let native_now = state.cinema_native_subs.peek().clone();
            let native_indo_showing = native_now.iter().any(|t| {
                let l = t.label.to_ascii_lowercase();
                let c = t.lang.to_ascii_lowercase();
                t.showing && (c == "id" || c == "ind" || l.contains("indones"))
            });
            if native_indo_showing {
                return;
            }
            let ext_now = state.external_subs.peek().clone();
            let best = ext_now
                .iter()
                .find(|t| t.language_code.eq_ignore_ascii_case(&pref_lang))
                .or_else(|| {
                    ext_now
                        .iter()
                        .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                })
                .or_else(|| {
                    ext_now
                        .iter()
                        .find(|t| t.language_code.eq_ignore_ascii_case("en"))
                })
                .or_else(|| ext_now.first())
                .cloned();
            let Some(pick) = best else {
                return;
            };
            let cached_stitched = paired_stitched_cues.peek().get(&pick.id).cloned();
            let cues = if let Some(c) = cached_stitched {
                c
            } else if !pick.url.is_empty() {
                tmdb.download_subtitle_cues(&pick.url).await
            } else {
                Vec::new()
            };
            if cues.is_empty()
                || *state.cinema_playback_gen.peek() != pb_gen
                || *user_disabled_sub.peek()
                || state.selected_sub_id.peek().is_some()
            {
                return;
            }
            state.cinema_select_native_sub(-1, "Off");
            state.cinema_set_auto_sync_mode(true, true);
            state.cinema_raw_sub_cues.set(cues.clone());
            if let Some(cur_pb) = state.active_playback.peek().clone() {
                let pw_key = AppState::piecewise_sync_cache_key(&cur_pb, provider, &cues);
                if let Some(cached_pw) = savero_backend::storage::load_piecewise_sub_sync(&pw_key) {
                    if cached_pw.len() >= 2 {
                        let baked = bake_piecewise_subtitles(&cues, &cached_pw);
                        let seg_n = cached_pw.len();
                        state.cinema_sub_offset_sec.set(0.0);
                        state.cinema_sub_scale.set(1.0);
                        state.cinema_auto_sync_locked.set(true);
                        state.cinema_ai_sync_pct.set(100);
                        state
                            .cinema_auto_sync_status
                            .set(format!("Sinkron {seg_n} Bagian"));
                        state.selected_sub_id.set(Some(pick.id));
                        state.active_sub_cues.set(baked);
                        return;
                    } else if let Some(seg0) = cached_pw.first() {
                        state.cinema_sub_offset_sec.set(seg0.offset_sec);
                        state.cinema_sub_scale.set(seg0.scale);
                        state.cinema_auto_sync_locked.set(true);
                        state.cinema_ai_sync_pct.set(100);
                        state.cinema_auto_sync_status.set("Sinkron".to_owned());
                        state.selected_sub_id.set(Some(pick.id));
                        state.active_sub_cues.set(cues);
                        return;
                    }
                }
            }
            state.selected_sub_id.set(Some(pick.id));
            state.active_sub_cues.set(cues);
        });
    }));

    // Smooth curtain cross-dissolve lifecycle + live progress ramp (0%->100%) + exact-second
    // switch-resume hold + 15s smart auto-failover
    let pending_resume_active = pending_resume_target.is_some_and(|sec| sec > 2.0);
    use_effect(use_reactive!(|(
        frame_ready,
        pending_resume_active,
        pb_gen,
        provider,
    )| {
        let _ = provider;
        if !frame_ready {
            curtain_dismissed.set(false);
            loading_elapsed_slow.set(false);
            #[cfg(debug_assertions)]
            if crate::preview::requested_preview_screen().is_some() {
                load_pct.set(64);
                return;
            }
            load_pct.set(12);
            // Monotonic stage-aware loading progress ticker (zero idle work once frame_ready!)
            spawn(async move {
                let started = std::time::Instant::now();
                loop {
                    tokio::time::sleep(std::time::Duration::from_millis(140)).await;
                    if *state.cinema_playback_gen.peek() != pb_gen {
                        return;
                    }
                    if *state.cinema_frame_ready.peek() {
                        if let Ok(mut p) = load_pct.try_write() {
                            *p = 100;
                        }
                        return;
                    }
                    let elapsed = started.elapsed().as_secs_f64();
                    let br = *state.cinema_bridge_ready.peek();
                    let buf = *state.cinema_buffered_sec.peek();
                    let cur = *state.cinema_current_sec.peek();
                    let target: u8 = if buf > 0.5 || cur > 0.01 {
                        (86.0 + (elapsed * 2.4).min(11.0)) as u8
                    } else if br {
                        (56.0 + (elapsed * 6.5).min(30.0)) as u8
                    } else {
                        (14.0 + (elapsed * 9.0).min(36.0)) as u8
                    };
                    if let Ok(mut p) = load_pct.try_write() {
                        let next = (*p).max(target.min(97));
                        if next != *p {
                            *p = next;
                        }
                    }
                    if elapsed >= 7.5 && !*loading_elapsed_slow.peek() {
                        loading_elapsed_slow.set(true);
                    }
                    if elapsed >= 32.0 {
                        return;
                    }
                }
            });
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_secs(15)).await;
                if *state.cinema_playback_gen.peek() != pb_gen
                    || *state.cinema_frame_ready.peek()
                    || *state.cinema_provider_blocked.peek()
                    || *state.cinema_is_paused.peek()
                    || *state.cinema_buffered_sec.peek() > 1.0
                {
                    return;
                }
                if *auto_failover_gen.peek() == pb_gen {
                    return;
                }
                let cur_prov = *state.active_provider.peek();
                let best_alt = state
                    .provider_health
                    .peek()
                    .iter()
                    .filter(|h| h.ok && h.provider != cur_prov)
                    .min_by_key(|h| h.ping_ms.unwrap_or(9999))
                    .copied();
                if let Some(alt) = best_alt {
                    auto_failover_gen.set(pb_gen);
                    state.switch_cinema_provider(alt.provider, false);
                    state.show_toast(format!(
                        "{} lambat, otomatis pindah ke {} ({}ms)",
                        cur_prov.display_name(),
                        alt.provider.display_name(),
                        alt.ping_ms.unwrap_or(0)
                    ));
                }
            });
        } else if pending_resume_active {
            // Provider video frame is decoded, now holding curtain briefly until exact-second seek lands!
            load_pct.set(96);
            spawn(async move {
                // Hard safety ceiling so curtain NEVER stalls even if a third-party player refuses seek
                tokio::time::sleep(std::time::Duration::from_millis(7500)).await;
                if *state.cinema_playback_gen.peek() == pb_gen && *state.cinema_frame_ready.peek() {
                    state.cinema_prev_pos_before_switch.set(None);
                    if let Ok(mut d) = curtain_dismissed.try_write() {
                        *d = true;
                    }
                }
            });
        } else {
            load_pct.set(100);
            let pref_q = state.prefs.peek().preferred_quality.clone();
            // Skip redundant `setQuality('auto')` on frame_ready so Fast-Start ABR isn't disturbed;
            // explicit manual locks (e.g. 1080p) use zero-flush `applyProviderQuality`.
            if !pref_q.eq_ignore_ascii_case("auto") {
                let _ = document::eval(&format!(
                    "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setQuality', '{}');",
                    pref_q
                ));
            }
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(360)).await;
                if *state.cinema_playback_gen.peek() == pb_gen
                    && *state.cinema_frame_ready.peek()
                    && state.cinema_prev_pos_before_switch.peek().is_none()
                    && let Ok(mut d) = curtain_dismissed.try_write()
                {
                    *d = true;
                }
            });
        }
    }));

    // Component-owned Parallel Player Hydration + Background Next-Episode Pre-Fetch!
    // Lives inside `CinemaPlayerWorkspaceView` so it is NEVER aborted when `CinemaContinuousPortal` unmounts!
    use_effect(use_reactive!(|(pb_gen,)| {
        #[cfg(debug_assertions)]
        if crate::preview::requested_preview_screen().is_some() {
            return;
        }
        let Some(item_sub) = state.active_playback.peek().clone() else {
            return;
        };
        let tmdb = (state.tmdb)();
        let supa_opt = (state.supabase)();
        let prof_opt = (state.profile)();
        let provider_now = *state.active_provider.peek();
        let prefs_now = state.prefs.peek().clone();
        let pref_lang = prefs_now.auto_subtitle_lang.clone();
        let saved_offset = *state.cinema_sub_offset_sec.peek();
        let target_s = item_sub.season.max(1);

        spawn(async move {
            let still_same = || *state.cinema_playback_gen.peek() == pb_gen;

            // 1. Resolve TMDB ID if item came from legacy IMDb/local progress row
            let mut effective_item = item_sub.clone();
            let mut resolved_tid = item_sub.tmdb_id.filter(|id| *id > 0);
            if resolved_tid.is_none()
                && !item_sub.title.trim().is_empty()
                && let Ok(found) = tmdb.search_multi(&item_sub.title).await
                && let Some(best) = found
                    .iter()
                    .find(|x| {
                        x.media_type == item_sub.media_type
                            && x.title.eq_ignore_ascii_case(item_sub.title.trim())
                    })
                    .or_else(|| found.iter().find(|x| x.media_type == item_sub.media_type))
                    .or_else(|| found.first())
            {
                resolved_tid = Some(best.tmdb_id);
                effective_item.tmdb_id = Some(best.tmdb_id);
                effective_item.media_type = best.media_type;
                if still_same()
                    && let Some(cur) = state.active_playback.write().as_mut()
                {
                    cur.tmdb_id = Some(best.tmdb_id);
                    cur.media_type = best.media_type;
                }
            }

            if !still_same() {
                return;
            }

            // 2. Fire EVERY network call IN PARALLEL via tokio::join!
            //    -> Skip Intro (TheIntroDB v4 + AniSkip) arrives in < 250ms BEFORE intro ends!
            //    -> Season 1 episodes ALWAYS hydrate immediately!
            //    -> Pause PNG Logo, Cast, Directors, Studios & Networks ALWAYS populate!
            let detail_fut = async {
                match resolved_tid {
                    Some(tid) => tmdb
                        .fetch_title_detail(effective_item.media_type, tid)
                        .await
                        .ok(),
                    None => None,
                }
            };
            let season_fut = async {
                if effective_item.media_type != CinemaMediaType::Movie
                    && let Some(tid) = resolved_tid
                {
                    tmdb.fetch_season_episodes(tid, target_s).await.ok()
                } else {
                    None
                }
            };
            let segs_fut = tmdb.fetch_media_segments(&effective_item);
            let supa_fut = async {
                if let Some(ref supa_c) = supa_opt {
                    let ext_id = effective_item.external_id();
                    let (cm_res, dm_res, sub_sync_res) = tokio::join!(
                        supa_c
                            .load_cinema_comments_for(effective_item.media_type.as_str(), &ext_id),
                        supa_c.load_cinema_danmaku(
                            effective_item.media_type.as_str(),
                            &ext_id,
                            effective_item.season,
                            effective_item.episode
                        ),
                        supa_c.load_cinema_subtitle_sync(
                            effective_item.media_type.as_str(),
                            &ext_id,
                            effective_item.season,
                            effective_item.episode,
                            provider_now.as_str()
                        ),
                    );
                    if let Some(prof) = prof_opt {
                        let _ = supa_c
                            .upsert_cinema_watch_progress(
                                prof,
                                &effective_item,
                                provider_now.as_str(),
                                effective_item.start_at_seconds,
                                3600.0,
                            )
                            .await;
                        if let Ok(cw) = supa_c.load_cinema_watch_progress(40).await {
                            let mut state_cw = state;
                            state_cw.continue_watching.set(cw.clone());
                            state_cw.hydrate_continue_watching_media(cw);
                        }
                    }
                    (cm_res.ok(), dm_res.ok(), sub_sync_res.ok().flatten())
                } else {
                    (None, None, None)
                }
            };

            let (detail_opt, season_eps_opt, segs, (cm_opt, dm_opt, cloud_sub_sync_opt)) =
                tokio::join!(detail_fut, season_fut, segs_fut, supa_fut);

            if !still_same() {
                return;
            }
            if let Some(ref rec) = cloud_sub_sync_opt {
                state.cinema_cloud_sub_sync.set(Some(rec.clone()));
            }

            // Apply Skip Intro / Recap / Credits / Transition segments immediately!
            let segs_for_enrich = segs.clone();
            if !segs.is_empty() || !segs.transitions.is_empty() {
                state.cinema_skip_segments.set(segs);
            }
            if let Some(cm) = cm_opt {
                state.cinema_watch_comments.set(cm);
            }
            if let Some(dm) = dm_opt {
                state.cinema_danmaku_rows.set(dm);
            }

            let mut runtime_hint: Option<i32> = None;
            let mut active_ep_title: Option<String> = None;
            let mut resolved_eps: Vec<CinemaEpisodeItem> = Vec::new();
            let mut resolved_seasons: Vec<i32> = Vec::new();

            if let Some((detail, related)) = detail_opt {
                state.ensure_critic_reviews(&detail);
                state.ensure_anime_filler(&detail);
                runtime_hint = detail.runtime_minutes;
                resolved_seasons = detail.seasons.clone();
                if detail.media_type != effective_item.media_type {
                    effective_item.media_type = detail.media_type;
                    if let Some(cur) = state.active_playback.write().as_mut() {
                        cur.media_type = detail.media_type;
                        cur.total_seasons = detail.total_seasons;
                        cur.total_episodes = detail.total_episodes;
                        if cur.imdb_id.is_none() {
                            cur.imdb_id = detail.imdb_id.clone();
                        }
                    }
                } else if effective_item.imdb_id.is_none()
                    && let Some(ref imdb) = detail.imdb_id
                {
                    effective_item.imdb_id = Some(imdb.clone());
                    if let Some(cur) = state.active_playback.write().as_mut() {
                        cur.imdb_id = Some(imdb.clone());
                    }
                }
                // Enrich Anime-Skip `Transition` markers AFTER canonical `media_type = Anime`
                // is resolved so the disk cache stores cleanly under `anime:...`!
                if detail.is_anime_series()
                    && !segs_for_enrich.transitions_checked
                    && segs_for_enrich.transitions.is_empty()
                {
                    let tmdb_tr = tmdb.clone();
                    let item_tr = effective_item.clone();
                    let segs_tr = segs_for_enrich.clone();
                    spawn(async move {
                        let enriched = tmdb_tr.enrich_animeskip_transitions(&item_tr, segs_tr).await;
                        if *state.cinema_playback_gen.peek() == pb_gen
                            && (!enriched.transitions.is_empty() || !enriched.is_empty())
                        {
                            state.cinema_skip_segments.set(enriched);
                        }
                    });
                }
                if detail.media_type != CinemaMediaType::Movie {
                    let is_paired_for_show =
                        resolved_tid.is_some_and(|tid| *paired_mode_tid.peek() == tid);
                    let raw_for_season = if is_paired_for_show
                        && let Some((_, _, geps)) = paired_raw_seasons
                            .peek()
                            .iter()
                            .find(|(sn, _, _)| *sn == target_s)
                    {
                        geps.clone()
                    } else {
                        match season_eps_opt {
                            Some(eps) if !eps.is_empty() => eps,
                            _ if !detail.episodes.is_empty()
                                && detail
                                    .episodes
                                    .first()
                                    .is_some_and(|e| e.season_number == target_s) =>
                            {
                                detail.episodes.clone()
                            }
                            _ => {
                                if let Some(tid) = resolved_tid {
                                    tmdb.fetch_season_episodes(tid, target_s)
                                        .await
                                        .unwrap_or_else(|_| detail.episodes.clone())
                                } else {
                                    detail.episodes.clone()
                                }
                            }
                        }
                    };
                    resolved_eps = if is_paired_for_show {
                        pair_episodes_two_in_one(&raw_for_season)
                    } else {
                        raw_for_season
                    };
                    active_ep_title = resolved_eps
                        .iter()
                        .find(|e| {
                            e.season_number == effective_item.season
                                && e.episode_number == effective_item.episode
                        })
                        .map(|e| e.name.clone());
                }
                let col_id_opt = detail.collection_id;
                if still_same() {
                    state.cinema_watch_episodes.set(resolved_eps.clone());
                    state.cinema_watch_episodes_loading.set(false);
                    state.cinema_watch_detail.set(Some(detail));
                    state.cinema_watch_related.set(related);
                }
                if let Some(cid) = col_id_opt {
                    let tmdb_col = tmdb.clone();
                    spawn(async move {
                        if let Ok(parts) = tmdb_col.fetch_collection_parts(cid).await
                            && *state.cinema_playback_gen.peek() == pb_gen
                        {
                            state.cinema_watch_collection.set(parts);
                        }
                    });
                }
            } else {
                if let Some(eps) = season_eps_opt
                    && !eps.is_empty()
                {
                    resolved_eps = eps.clone();
                    state.cinema_watch_episodes.set(eps);
                }
                state.cinema_watch_episodes_loading.set(false);
            }

            if !still_same() {
                return;
            }

            // 3. Episode-Title-Aware Subtitles (Auto 2-in-1 Paired Stitcher OR Standard OpenSubtitles v3 -> v2)
            let active_paired_ep = resolved_eps
                .iter()
                .find(|e| {
                    e.season_number == effective_item.season
                        && e.episode_number == effective_item.episode
                        && e.is_paired()
                })
                .cloned();
            if let Some(pep) = active_paired_ep {
                let dur_hint = {
                    let cur_d = *state.cinema_duration_sec.peek();
                    if cur_d > 600.0 {
                        cur_d
                    } else {
                        pep.runtime.map(|m| f64::from(m) * 60.0).unwrap_or(1400.0)
                    }
                };
                apply_paired_subtitles_for_episode(
                    state,
                    tmdb.clone(),
                    paired_stitched_cues,
                    paired_seg_parts,
                    paired_sub_hydrated_key,
                    effective_item.clone(),
                    pep,
                    pref_lang.clone(),
                    dur_hint,
                    pb_gen,
                )
                .await;
            } else {
                let tracks = tmdb
                    .fetch_external_subtitles_for_episode(
                        &effective_item,
                        active_ep_title.as_deref(),
                    )
                    .await;
                if !still_same() {
                    return;
                }
                let cloud_wants_ext = cloud_sub_sync_opt
                    .as_ref()
                    .is_some_and(|r| r.subtitle_mode == "external");
                let should_auto_enable_ext = cloud_wants_ext
                    || !provider_now.has_builtin_subtitles()
                    || !prefs_now.prefer_provider_subtitles;
                let picked_track = if should_auto_enable_ext {
                    cloud_sub_sync_opt
                        .as_ref()
                        .and_then(|rec| {
                            rec.subtitle_track_id
                                .as_deref()
                                .and_then(|cid| tracks.iter().find(|t| t.id == cid))
                                .or_else(|| {
                                    rec.subtitle_url
                                        .as_deref()
                                        .and_then(|cu| tracks.iter().find(|t| t.url == cu))
                                })
                        })
                        .or_else(|| tracks.iter().find(|t| t.language_code == pref_lang))
                        .or_else(|| tracks.iter().find(|t| t.language_code == "en"))
                        .or_else(|| tracks.first())
                        .cloned()
                } else {
                    None
                };

                if let Some(best) = picked_track {
                    let cues = tmdb.download_subtitle_cues(&best.url).await;
                    if still_same() {
                        state.cinema_raw_sub_cues.set(cues.clone());
                        // Instant 0ms restore if this episode + subtitle already has a verified
                        // piecewise multi-segment (or verified uniform single-segment) timeline!
                        let pw_key =
                            AppState::piecewise_sync_cache_key(&effective_item, provider_now, &cues);
                        if let Some(cached_pw) =
                            savero_backend::storage::load_piecewise_sub_sync(&pw_key)
                        {
                            if cached_pw.len() >= 2 {
                                let baked = bake_piecewise_subtitles(&cues, &cached_pw);
                                let seg_n = cached_pw.len();
                                state.cinema_sub_offset_sec.set(0.0);
                                state.cinema_sub_scale.set(1.0);
                                state.cinema_auto_sync_locked.set(true);
                                state.cinema_ai_sync_pct.set(100);
                                state
                                    .cinema_auto_sync_status
                                    .set(format!("Sinkron {seg_n} Bagian"));
                                state
                                    .cinema_last_locked_cues
                                    .set(Some((provider_now, baked.clone())));
                                state.selected_sub_id.set(Some(best.id));
                                state.active_sub_cues.set(baked);
                                state.cinema_set_auto_sync_mode(false, true);
                                let _ = document::eval(
                                    "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setNativeSub', { index: -1, label: 'Off' });",
                                );
                                state.external_subs.set(tracks.clone());
                                return;
                            } else if let Some(seg0) = cached_pw.first() {
                                state.cinema_sub_offset_sec.set(seg0.offset_sec);
                                state.cinema_sub_scale.set(seg0.scale);
                                state.cinema_auto_sync_locked.set(true);
                                state.cinema_ai_sync_pct.set(100);
                                state.cinema_auto_sync_status.set(if seg0.offset_sec.abs() < 0.05 {
                                    "Sinkron (0.00s)".to_owned()
                                } else {
                                    format!("Sinkron ({:+.2}s)", seg0.offset_sec)
                                });
                                state
                                    .cinema_last_locked_cues
                                    .set(Some((provider_now, cues.clone())));
                                state.selected_sub_id.set(Some(best.id));
                                state.active_sub_cues.set(cues);
                                state.cinema_set_auto_sync_mode(false, true);
                                let _ = document::eval(
                                    "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setNativeSub', { index: -1, label: 'Off' });",
                                );
                                state.external_subs.set(tracks.clone());
                                return;
                            }
                        }

                        let loaded_fp = compute_subtitle_fingerprint(&cues);
                        let is_cam_now = effective_item.media_type == CinemaMediaType::Movie
                            && state.check_cam_warning_for(&effective_item).is_some();
                        let rel_year = state
                            .cinema_watch_detail
                            .peek()
                            .as_ref()
                            .and_then(|d| d.release_year);
                        let dur_now = *state.cinema_duration_sec.peek();
                        let cue_end = cues.last().map(|c| c.end).unwrap_or(0.0);
                        let dur_delta = if dur_now > 300.0 && cue_end > 300.0 {
                            (dur_now - cue_end).abs()
                        } else {
                            0.0
                        };
                        let gate = evaluate_auto_ai_sync_gate(&AutoAiSyncGateInput {
                            provider_id: provider_now.as_str().to_owned(),
                            subtitle_mode: "external".to_owned(),
                            subtitle_source: best.source.clone(),
                            loaded_fingerprint: loaded_fp,
                            cloud_record_matches_provider: cloud_sub_sync_opt
                                .as_ref()
                                .is_some_and(|r| r.provider_id == provider_now.as_str()),
                            cloud_record_mode: cloud_sub_sync_opt
                                .as_ref()
                                .map(|r| r.subtitle_mode.clone()),
                            cloud_record_fingerprint: cloud_sub_sync_opt
                                .as_ref()
                                .map(|r| r.subtitle_fingerprint.clone()),
                            cloud_record_offset_sec: cloud_sub_sync_opt
                                .as_ref()
                                .map(|r| r.offset_sec)
                                .unwrap_or(0.0),
                            cloud_record_scale: cloud_sub_sync_opt
                                .as_ref()
                                .map(|r| r.scale)
                                .unwrap_or(1.0),
                            has_local_reference_vtt: !state
                                .cinema_captured_vtt_cues
                                .peek()
                                .is_empty(),
                            has_same_provider_locked_cues: state
                                .cinema_last_locked_cues
                                .peek()
                                .as_ref()
                                .is_some_and(|(p, c)| *p == provider_now && !c.is_empty()),
                            is_paired_episode: false,
                            is_cam_or_theatrical_only: is_cam_now,
                            release_year: rel_year,
                            video_vs_sub_duration_delta_sec: dur_delta,
                        });
                        match gate {
                            AutoAiSyncDecision::ApplyCloudRecord { offset_sec, scale } => {
                                state.cinema_sub_offset_sec.set(offset_sec);
                                state.cinema_sub_scale.set(scale);
                                state.cinema_auto_sync_locked.set(true);
                                state.cinema_ai_sync_pct.set(100);
                                state
                                    .cinema_last_locked_cues
                                    .set(Some((provider_now, cues.clone())));
                                if let Some(ref rec) = cloud_sub_sync_opt {
                                    state.cinema_auto_sync_status.set(rec.badge_label());
                                }
                            }
                            AutoAiSyncDecision::SkipCamAudio => {
                                state.cinema_auto_sync_locked.set(true);
                                state
                                    .cinema_auto_sync_status
                                    .set("Mode Bioskop/CAM (Manual)".to_owned());
                            }
                            AutoAiSyncDecision::SkipVidFastSameServerSafe => {
                                state.cinema_sub_offset_sec.set(0.0);
                                state.cinema_sub_scale.set(1.0);
                                state.cinema_auto_sync_locked.set(true);
                                state.cinema_ai_sync_pct.set(100);
                                state
                                    .cinema_last_locked_cues
                                    .set(Some((provider_now, cues.clone())));
                                state.cinema_auto_sync_status.set("Sinkron".to_owned());
                            }
                            _ => {
                                if saved_offset.abs() < 0.05
                                    && let Some(auto_off) =
                                        estimate_intro_offset_sec(&cues, dur_now, runtime_hint)
                                {
                                    state.cinema_sub_offset_sec.set(auto_off);
                                }
                            }
                        }
                        state.selected_sub_id.set(Some(best.id));
                        state.active_sub_cues.set(cues);
                        state.cinema_set_auto_sync_mode(false, true);
                        let _ = document::eval(
                            "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setNativeSub', { index: -1, label: 'Off' });",
                        );
                    }
                } else if let Some(ref rec) = cloud_sub_sync_opt
                    && rec.provider_id == provider_now.as_str()
                    && (rec.subtitle_mode == "native" || rec.subtitle_mode == "synced_native")
                {
                    // Native or synced_native cloud hit on this provider -> restore offset & lock at 0ms!
                    state.cinema_sub_offset_sec.set(rec.offset_sec);
                    state.cinema_sub_scale.set(rec.scale);
                    state.cinema_auto_sync_locked.set(true);
                    state.cinema_ai_sync_pct.set(100);
                    state.cinema_auto_sync_status.set(rec.badge_label());
                } else if provider_now.has_builtin_subtitles()
                    && prefs_now.prefer_provider_subtitles
                {
                    // Native provider subtitle on normal non-paired episode -> Auto AI OFF (manual button still active!)
                    state.cinema_auto_sync_locked.set(true);
                    state.cinema_ai_sync_pct.set(100);
                    state
                        .cinema_auto_sync_status
                        .set("Subtitle Bawaan Server".to_owned());
                }
                state.external_subs.set(tracks.clone());

                // Auto-load user's configured default Secondary Subtitle language (Double Subtitles)
                let sec_lang_pref = prefs_now
                    .default_secondary_sub_lang
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("off"));
                if let Some(sec_lang) = sec_lang_pref
                    && state.secondary_sub_id.peek().is_none()
                {
                    let primary_id_now = state.selected_sub_id.peek().clone();
                    if let Some(sec_tr) = tracks.iter().find(|t| {
                        t.language_code.eq_ignore_ascii_case(sec_lang)
                            && primary_id_now.as_deref() != Some(t.id.as_str())
                    }) {
                        state.select_secondary_subtitle(sec_tr.clone());
                    }
                }
            }

            // 4. Silent Background Next-Episode Pre-Fetch for Series / Anime!
            //    Pre-warms skip segments, OpenSubtitles & next-season episode list in memory cache
            //    so transitioning to the next episode is instant with zero waiting!
            if effective_item.media_type != CinemaMediaType::Movie
                && let Some(next_ep) =
                    next_episode_target(&effective_item, &resolved_eps, &resolved_seasons)
            {
                let next_ep_title = resolved_eps
                    .iter()
                    .find(|e| {
                        e.season_number == next_ep.season && e.episode_number == next_ep.episode
                    })
                    .map(|e| e.name.clone());
                let tmdb_bg = tmdb.clone();
                let next_tid = next_ep.tmdb_id;
                let next_season = next_ep.season;
                let cur_season = effective_item.season;
                spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_secs(3)).await;
                    if *state.cinema_playback_gen.peek() != pb_gen {
                        return;
                    }
                    let _ = tokio::join!(
                        tmdb_bg.fetch_media_segments(&next_ep),
                        tmdb_bg.fetch_external_subtitles_for_episode(
                            &next_ep,
                            next_ep_title.as_deref()
                        ),
                        async {
                            if next_season > cur_season
                                && let Some(tid) = next_tid
                            {
                                let _ = tmdb_bg.fetch_season_episodes(tid, next_season).await;
                            }
                        }
                    );
                });
            }
        });
    }));

    // Subtle slow-load helper (shows Play button / quick server switch inside unified curtain after 5.5s)
    use_effect(use_reactive!(|(pb_gen, provider)| {
        let _ = (pb_gen, provider);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(5500)).await;
            if !*state.cinema_frame_ready.peek()
                && let Ok(mut sl) = loading_elapsed_slow.try_write()
            {
                *sl = true;
            }
        });
    }));

    // Weapon #3: Couple Binge Check-In ("Masih lanjut nonton berdua?") on 3rd consecutive auto-played episode
    use_effect(move || {
        let ready_now = (state.cinema_bridge_ready)();
        let binge_cnt = (state.cinema_consecutive_binge_eps)();
        if ready_now && binge_cnt >= 3 && !binge_checkin_fired() {
            binge_checkin_fired.set(true);
            binge_checkin_open.set(true);
            state.set_cinema_paused(true);
        }
    });
    let is_buffering = (state.cinema_buffering)();
    let vol = (state.cinema_volume)();
    let muted = (state.cinema_muted)();
    let rate = (state.cinema_playback_rate)();
    let lc_enabled = (state.cinema_live_chat_enabled)();
    let lc_anchor = (state.cinema_live_chat_anchor)();
    let lc_quick_open = (state.cinema_live_chat_quick_open)();
    let danmaku_rows = (state.cinema_danmaku_rows)();
    let provider_health = (state.provider_health)();
    let watch_detail = (state.cinema_watch_detail)();
    let watch_episodes = (state.cinema_watch_episodes)();
    let watch_episodes_loading = (state.cinema_watch_episodes_loading)();
    let watch_season = (state.cinema_watch_season)();
    let watch_related = (state.cinema_watch_related)();
    let watch_comments = (state.cinema_watch_comments)();
    let floating_reactions = (state.cinema_floating_reactions)();
    let my_list = (state.my_list)();
    let is_together = (state.watch_together_session_id)().is_some();

    let any_popover = show_settings_menu()
        || show_sub_menu()
        || show_watch_party_menu()
        || show_episodes_menu()
        || show_server_menu();
    let hud_shown = hud_visible() || is_paused || any_popover || lc_quick_open;

    // Sync HUD visibility to subframe so provider subtitles glide smoothly above scrubber
    use_effect(move || {
        let up = hud_visible()
            || (state.cinema_is_paused)()
            || show_settings_menu()
            || show_sub_menu()
            || show_watch_party_menu()
            || show_episodes_menu()
            || show_server_menu()
            || (state.cinema_live_chat_quick_open)();
        state.cinema_notify_hud_visible(up);
    });

    // Keep iframe external-sub visual gate & Netflix subtitle style live-synced across loads & slot swaps!
    // Always updates `window.__saveroExternalSubActive` immediately (even BEFORE `bridge_ready`) so
    // the 0ms iframe handshake suppresses provider native captions BEFORE `<video>` loads metadata!
    use_effect(move || {
        let has_ext =
            (state.selected_sub_id)().is_some() || (state.secondary_sub_id)().is_some();
        let ready = (state.cinema_bridge_ready)();
        let f_ready = (state.cinema_frame_ready)();
        let _gen = (state.cinema_playback_gen)();
        let _slot = (state.cinema_active_slot)();
        let sub_app = (state.prefs)().subtitle_appearance;
        state.cinema_set_auto_sync_mode(false, has_ext);
        state.cinema_sync_subtitle_style(&sub_app);
        if has_ext && (ready || f_ready) {
            let _ = document::eval(
                "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setNativeSub', { index: -1, label: 'Off' });",
            );
        }
    });

    let mut close_all_menus = move || {
        show_settings_menu.set(false);
        show_sub_menu.set(false);
        show_watch_party_menu.set(false);
        show_episodes_menu.set(false);
        show_server_menu.set(false);
    };

    let mut wake_hud = move || {
        hud_visible.set(true);
        let tok = hud_token().wrapping_add(1);
        hud_token.set(tok);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(2600)).await;
            let still_same = hud_token.try_read().is_ok_and(|g| *g == tok);
            let menu_open = show_settings_menu.try_read().is_ok_and(|g| *g)
                || show_sub_menu.try_read().is_ok_and(|g| *g)
                || show_watch_party_menu.try_read().is_ok_and(|g| *g)
                || show_episodes_menu.try_read().is_ok_and(|g| *g)
                || show_server_menu.try_read().is_ok_and(|g| *g)
                || *state.cinema_live_chat_quick_open.peek();
            if still_same
                && !*state.cinema_is_paused.peek()
                && !menu_open
                && let Ok(mut vis) = hud_visible.try_write()
            {
                *vis = false;
            }
        });
    };

    let mut fire_center_burst = move |now_playing: bool| {
        center_burst_playing.set(now_playing);
        let tok = center_burst_tok().wrapping_add(1);
        center_burst_tok.set(tok);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(560)).await;
            if center_burst_tok.try_read().is_ok_and(|g| *g == tok)
                && let Ok(mut cur) = center_burst_tok.try_write()
            {
                *cur = 0;
            }
        });
    };

    let mut fire_seek_back = move || {
        state.cinema_seek_delta(-10.0);
        show_netflix_pause.set(false);
        let st = spin_back_tok().wrapping_add(1);
        spin_back_tok.set(st);
        let rt = ripple_left_tok().wrapping_add(1);
        ripple_left_tok.set(rt);
        wake_hud();

        // Apple TV+ Smart Rewind Auto-Subtitles: if subtitles are currently OFF when rewinding -10s,
        // temporarily show Indonesian subtitles for 12s so missed dialogue is immediately readable!
        let ext_off = state.selected_sub_id.peek().is_none();
        let native_off = !state.cinema_native_subs.peek().iter().any(|s| s.showing);
        if ext_off && native_off {
            let native_pick = {
                let list = state.cinema_native_subs.peek();
                list.iter()
                    .find(|s| {
                        s.lang.eq_ignore_ascii_case("id")
                            || s.label.to_ascii_lowercase().contains("indones")
                    })
                    .or_else(|| list.first())
                    .cloned()
            };
            let ext_pick = if native_pick.is_none() {
                let list = state.external_subs.peek();
                list.iter()
                    .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                    .or_else(|| list.first())
                    .cloned()
            } else {
                None
            };
            if let Some(ns) = native_pick {
                let tok = smart_rewind_sub_tok().wrapping_add(1);
                smart_rewind_sub_tok.set(tok);
                state.cinema_select_native_sub(ns.index, &ns.label);
                state.show_toast("Subtitle otomatis 12 dtk (Smart Rewind)");
                spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_secs(12)).await;
                    if smart_rewind_sub_tok.try_read().is_ok_and(|g| *g == tok) {
                        state.cinema_select_native_sub(-1, "Off");
                    }
                });
            } else if let Some(ext) = ext_pick {
                let tok = smart_rewind_sub_tok().wrapping_add(1);
                smart_rewind_sub_tok.set(tok);
                let tmdb = (state.tmdb)();
                let ext_id = ext.id.clone();
                let ext_url = ext.url.clone();
                let cached_stitched = paired_stitched_cues.peek().get(&ext_id).cloned();
                state.show_toast("Subtitle otomatis 12 dtk (Smart Rewind)");
                spawn(async move {
                    let parsed = if let Some(c) = cached_stitched {
                        c
                    } else if ext_url.is_empty() {
                        Vec::new()
                    } else {
                        tmdb.download_subtitle_cues(&ext_url).await
                    };
                    if smart_rewind_sub_tok.try_read().is_ok_and(|g| *g == tok)
                        && !parsed.is_empty()
                    {
                        state.selected_sub_id.set(Some(ext_id.clone()));
                        state.active_sub_cues.set(parsed);
                        tokio::time::sleep(std::time::Duration::from_secs(12)).await;
                        if smart_rewind_sub_tok.try_read().is_ok_and(|g| *g == tok)
                            && state.selected_sub_id.peek().as_deref() == Some(ext_id.as_str())
                        {
                            state.selected_sub_id.set(None);
                            state.active_sub_cues.set(Vec::new());
                        }
                    }
                });
            }
        }

        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(620)).await;
            if ripple_left_tok.try_read().is_ok_and(|g| *g == rt)
                && let Ok(mut cur) = ripple_left_tok.try_write()
            {
                *cur = 0;
            }
        });
    };

    let mut fire_seek_fwd = move || {
        state.cinema_seek_delta(10.0);
        show_netflix_pause.set(false);
        let st = spin_fwd_tok().wrapping_add(1);
        spin_fwd_tok.set(st);
        let rt = ripple_right_tok().wrapping_add(1);
        ripple_right_tok.set(rt);
        wake_hud();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(620)).await;
            if ripple_right_tok.try_read().is_ok_and(|g| *g == rt)
                && let Ok(mut cur) = ripple_right_tok.try_write()
            {
                *cur = 0;
            }
        });
    };

    let mut toggle_play_with_fx = move || {
        let next_paused = !*state.cinema_is_paused.peek();
        state.set_cinema_paused(next_paused);
        if !next_paused && let Ok(mut nf) = show_netflix_pause.try_write() {
            *nf = false;
        }
        fire_center_burst(!next_paused);
        wake_hud();
    };

    // Component-scoped telemetry future (auto-cancelled immediately by Dioxus on unmount/PiP/tab-switch,
    // eliminating dropped-signal panics AND reading the live active episode when saving progress!)
    use_future(move || async move {
        #[cfg(debug_assertions)]
        if crate::preview::requested_preview_screen().is_some() {
            return;
        }
        let mut ticks: u32 = 0;
        let mut wp_buf_streak: u8 = 0;
        let mut prewarmed_intro: Option<(u64, i64)> = None;
        let mut prewarmed_recap: Option<(u64, i64)> = None;
        loop {
            let hidden_bg = !matches!(
                *state.active_tab.peek(),
                DesktopTab::Cinema | DesktopTab::Chat
            ) || *state.cinema_search_open.peek()
                || *state.cinema_discover_open.peek()
                || !state.cinema_entity_stack.peek().is_empty();
            let sleep_ms = if hidden_bg {
                1000
            } else if *state.cinema_is_paused.peek() {
                600
            } else {
                240
            };
            tokio::time::sleep(std::time::Duration::from_millis(sleep_ms)).await;
            if state.active_playback.peek().is_none() || *state.cinema_pip_mode.peek() {
                break;
            }
            if hidden_bg {
                continue;
            }
            let mut eval = document::eval(
                "dioxus.send(window.__saveroReadCinemaPos ? window.__saveroReadCinemaPos() : '{}');",
            );
            if let Ok(raw) = eval.recv::<String>().await
                && let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw)
            {
                let t = v.get("t").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let d = v.get("d").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let buffered = v.get("buffered").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let paused_for_sec = v.get("pSec").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let buf = v.get("buf").and_then(|x| x.as_bool()).unwrap_or(false);
                let prov_sub = v.get("provSub").and_then(|x| x.as_bool()).unwrap_or(false);
                let raw_paused = v.get("paused").and_then(|x| x.as_bool()).unwrap_or(false);
                let bridge = v.get("bridge").and_then(|x| x.as_bool()).unwrap_or(false);
                let frame_r = v
                    .get("frameReady")
                    .and_then(|x| x.as_bool())
                    .unwrap_or(false);
                let needs_p = v
                    .get("needsPlay")
                    .and_then(|x| x.as_bool())
                    .unwrap_or(false);
                let blocked = v.get("blocked").and_then(|x| x.as_bool()).unwrap_or(false);
                let preload_r = v
                    .get("preloadReady")
                    .and_then(|x| x.as_bool())
                    .unwrap_or(false);
                let preload_blk = v
                    .get("preloadBlocked")
                    .and_then(|x| x.as_bool())
                    .unwrap_or(false);
                let v_vol = v.get("vol").and_then(|x| x.as_f64()).unwrap_or(1.0);
                let v_muted = v.get("muted").and_then(|x| x.as_bool()).unwrap_or(false);
                let v_rate = v.get("rate").and_then(|x| x.as_f64()).unwrap_or(1.0);
                let v_fit = v.get("fit").and_then(|x| x.as_bool()).unwrap_or(false);
                let v_vh = v.get("vh").and_then(|x| x.as_u64()).unwrap_or(0) as u32;
                let v_audio_dsp = v.get("audioDsp").and_then(|x| x.as_bool()).unwrap_or(true);
                if v_audio_dsp != *state.cinema_audio_dsp_supported.peek() {
                    state.cinema_audio_dsp_supported.set(v_audio_dsp);
                }

                if preload_blk {
                    if state.cinema_preload_item.peek().is_some() {
                        state.cinema_preload_item.set(None);
                    }
                    if *state.cinema_preload_ready.peek() {
                        state.cinema_preload_ready.set(false);
                    }
                } else if preload_r
                    && state.cinema_preload_item.peek().is_some()
                    && !*state.cinema_preload_ready.peek()
                {
                    state.cinema_preload_ready.set(true);
                }

                // Smart Industry-Standard Background Pre-Fetch Trigger (~75s remaining OR >= 82%
                // watched OR within 35s of verified end-credits) -> silently pre-buffers & pauses
                // Episode N+1 in the inactive iframe slot for instant 0ms crossfade!
                // Bandwidth Priority Guard: only start preloading Episode N+1 when active playback
                // is NOT buffering and has >= 18s forward cushion (or <= 22s remaining).
                // For paired 2-in-1 cartoons (e.g. Gumball), strictly guards against Segment 1's end!
                let buffer_healthy_for_preload =
                    !buf && ((buffered - t) >= 18.0 || (d - t) <= 22.0);
                if frame_r
                    && !blocked
                    && buffer_healthy_for_preload
                    && d > 90.0
                    && state.cinema_preload_item.peek().is_none()
                    && state.cinema_outgoing_slot.peek().is_none()
                    && let Some(cur_pb) = state.active_playback.peek().clone()
                    && cur_pb.media_type != CinemaMediaType::Movie
                {
                    let eps_snap = state.cinema_watch_episodes.peek().clone();
                    let cur_paired_floor = eps_snap
                        .iter()
                        .find(|e| {
                            e.season_number == cur_pb.season && e.episode_number == cur_pb.episode
                        })
                        .filter(|e| e.is_paired())
                        .map(|e| {
                            let sp = e.split_sec_for_duration(d);
                            sp + (d - sp) * 0.78
                        });
                    let segs_snap = state.cinema_skip_segments.peek();
                    let sub_off = *state.cinema_sub_offset_sec.peek();
                    let credits_soon = segs_snap
                        .effective_credits_start_sec_with_floor(d, sub_off, &[], cur_paired_floor)
                        .is_some_and(|(cs, _)| t >= (cs - 35.0).max(0.0));
                    let near_tail = if let Some(p_floor) = cur_paired_floor {
                        t >= (p_floor - 45.0).max(0.0) && ((d - t) <= 75.0 || credits_soon)
                    } else {
                        (d - t) <= 75.0 || (t / d) >= 0.82 || credits_soon
                    };
                    if near_tail {
                        let seasons_snap = state
                            .cinema_watch_detail
                            .peek()
                            .as_ref()
                            .map(|det| det.seasons.clone())
                            .unwrap_or_default();
                        let skip_fill = state.prefs.peek().auto_skip_anime_filler;
                        let filler_snap = cur_pb
                            .tmdb_id
                            .and_then(|tid| state.anime_filler_cache.peek().get(&tid).cloned());
                        if let Some((next_ep, _)) = next_episode_target_with_filler(
                            &cur_pb,
                            &eps_snap,
                            &seasons_snap,
                            filler_snap.as_ref(),
                            skip_fill,
                        ) {
                            let today_str = chrono::Local::now().format("%Y-%m-%d").to_string();
                            let next_unreleased = eps_snap
                                .iter()
                                .find(|e| {
                                    e.season_number == next_ep.season
                                        && e.episode_number == next_ep.episode
                                })
                                .is_some_and(|e| e.is_unreleased_on(&today_str));
                            if !next_unreleased {
                                state.cinema_preload_item.set(Some(next_ep));
                            }
                        }
                    }
                }

                // Tier 2 Instant Skip Intro & Recap Segment Pre-Warming:
                // ~22s before an intro (or right as recap begins), while active buffer is healthy,
                // silently pre-warm 2-3 segments around `end_sec` into the pinned Rust RAM cache
                // (or browser HTTP cache) so clicking "Lewati Intro" lands in < 1s instead of ~11s!
                if frame_r && !blocked && !buf && d > 90.0 {
                    let pb_gen_now = *state.cinema_playback_gen.peek();
                    let segs_pw = state.cinema_skip_segments.peek();
                    let shift_pw = {
                        let off = *state.cinema_sub_offset_sec.peek();
                        if off.is_finite() && off.abs() <= 4.5 {
                            off
                        } else {
                            0.0
                        }
                    };
                    let ahead_sec = (buffered - t).max(0.0);
                    if let Some((intro_start, intro_end)) = segs_pw.intro.iter().find_map(|s| {
                        let start = (s.start_sec - shift_pw).max(0.0);
                        let end = (s.end_sec? - shift_pw).max(start);
                        (end > start + 10.0 && end < d - 15.0 && t < end - 4.0)
                            .then_some((start, end))
                    }) && t >= (intro_start - 45.0).max(0.0)
                        && (ahead_sec >= 3.0 || t >= intro_start - 15.0)
                    {
                        let pw_key = (pb_gen_now, intro_end.round() as i64);
                        if prewarmed_intro != Some(pw_key) {
                            prewarmed_intro = Some(pw_key);
                            let _ = document::eval(&format!(
                                "window.__saveroCinemaCmd && window.__saveroCinemaCmd('prewarmTime', {{ targetSec: {:.2} }});",
                                intro_end
                            ));
                        }
                    }
                    if let Some((recap_start, recap_end)) = segs_pw.recap.iter().find_map(|s| {
                        let start = (s.start_sec - shift_pw).max(0.0);
                        let end = (s.end_sec? - shift_pw).max(start);
                        (end > start + 8.0 && end < d - 20.0 && t < end - 4.0)
                            .then_some((start, end))
                    }) && t >= (recap_start - 15.0).max(0.0)
                        && (ahead_sec >= 5.0 || t >= recap_start)
                    {
                        let pw_key = (pb_gen_now, recap_end.round() as i64);
                        if prewarmed_recap != Some(pw_key) {
                            prewarmed_recap = Some(pw_key);
                            let _ = document::eval(&format!(
                                "window.__saveroCinemaCmd && window.__saveroCinemaCmd('prewarmTime', {{ targetSec: {:.2} }});",
                                recap_end
                            ));
                        }
                    }
                }

                if let Some(os_fs) = v.get("osFs").and_then(|x| x.as_bool())
                    && os_fs != (state.cinema_fullscreen)()
                {
                    state.cinema_fullscreen.set(os_fs);
                }

                if blocked != (state.cinema_provider_blocked)() {
                    state.cinema_provider_blocked.set(blocked);
                }
                if bridge != (state.cinema_bridge_ready)() {
                    state.cinema_bridge_ready.set(bridge);
                }
                if frame_r && !(state.cinema_frame_ready)() {
                    state.cinema_frame_ready.set(true);
                }
                if needs_p != (state.cinema_needs_user_play)() {
                    state.cinema_needs_user_play.set(needs_p);
                }
                // Verified Multi-Retry Server-Switch Resume:
                // Waits until the new provider has ACTUALLY decoded initial video (`frame_r`) or
                // buffered initial media (`buffered > 0.5`) so we NEVER jam `currentTime` into an
                // empty HLS.js `readyState == 0` buffer (which causes VidFast to stall at `rs = 1`
                // or reset `t` back to `0.3s`!). Only marks resume complete once `frame_r` is true
                // AND playback has genuinely landed within ±5.5s of `safe_target`!
                let mut suppress_cur_overwrite = false;
                let pending_resume = *state.cinema_prev_pos_before_switch.peek();
                if let Some(resume_pos) = pending_resume {
                    if resume_pos <= 2.0 {
                        state.cinema_prev_pos_before_switch.set(None);
                    } else if bridge && d > 30.0 && (frame_r || buffered > 0.5) {
                        let safe_target = resume_pos.min((d - 4.0).max(0.0));
                        if frame_r && (t - safe_target).abs() <= 5.5 {
                            state.cinema_prev_pos_before_switch.set(None);
                            switch_resume_attempts.set(0);
                            switch_resume_last_ms.set(0);
                        } else {
                            suppress_cur_overwrite = true;
                            let now_ms = chrono::Utc::now().timestamp_millis();
                            let tries = *switch_resume_attempts.peek();
                            let last_ms = *switch_resume_last_ms.peek();
                            if tries >= 10 {
                                state.cinema_prev_pos_before_switch.set(None);
                                switch_resume_attempts.set(0);
                                suppress_cur_overwrite = false;
                            } else if (t - safe_target).abs() > 5.5 && now_ms - last_ms >= 900 {
                                // Only fire seek when player is actually AWAY from `safe_target`
                                // (never cancel an in-flight HLS.js segment download already at `safe_target`!)
                                switch_resume_attempts.set(tries.saturating_add(1));
                                switch_resume_last_ms.set(now_ms);
                                state.cinema_seek(safe_target);
                            }
                        }
                    } else {
                        suppress_cur_overwrite = true;
                    }
                }
                // Ignore stale pre-seek iframe timestamps briefly after a Skip Intro seek
                // so the button never flashes back while HLS.js loads the post-intro segment.
                let skip_guard_active = chrono::Utc::now().timestamp_millis()
                    < *state.cinema_skip_seek_guard_until_ms.peek()
                    && (t - *state.cinema_current_sec.peek()).abs() > 4.0;
                if !suppress_cur_overwrite
                    && !skip_guard_active
                    && t > 0.0
                    && (t - (state.cinema_current_sec)()).abs() >= 0.22
                {
                    state.cinema_current_sec.set(t);
                }
                if d > 60.0 && (d - (state.cinema_duration_sec)()).abs() >= 0.5 {
                    state.cinema_duration_sec.set(d);
                }
                if buffered > 0.0 && (buffered - (state.cinema_buffered_sec)()).abs() >= 0.8 {
                    state.cinema_buffered_sec.set(buffered);
                }

                // ALWAYS ingest captured HLS master/media `.m3u8` and VTT/SRT subtitles BEFORE `if bridge`!
                // Providers fetch `master.m3u8` & `/wyzie/` tracks immediately on iframe boot — often
                // BEFORE `<video>` finishes attaching — so waiting for `bridge == true` dropped them forever!
                if let Some(chls) = v.get("capturedHls").and_then(|x| x.as_object())
                    && let Some(hls_url) = chls.get("url").and_then(|x| x.as_str())
                    && !hls_url.is_empty()
                {
                    let body = chls
                        .get("body")
                        .and_then(|x| x.as_str())
                        .filter(|s| !s.is_empty())
                        .map(ToOwned::to_owned);
                    let next_src = HlsSyncSource {
                        url: hls_url.to_owned(),
                        origin: chls
                            .get("origin")
                            .and_then(|x| x.as_str())
                            .unwrap_or("")
                            .to_owned(),
                        referer: chls
                            .get("referer")
                            .and_then(|x| x.as_str())
                            .unwrap_or("")
                            .to_owned(),
                        body,
                    };
                    let next_is_master = next_src
                        .body
                        .as_deref()
                        .is_some_and(|b| b.contains("#EXT-X-STREAM-INF"));
                    let should_update = match (state.cinema_hls_source)() {
                        None => true,
                        Some(prev) => {
                            let prev_is_master = prev
                                .body
                                .as_deref()
                                .is_some_and(|b| b.contains("#EXT-X-STREAM-INF"))
                                || prev.url.contains("master.m3u8");
                            prev.url != next_src.url && (!prev_is_master || next_is_master)
                        }
                    };
                    if should_update {
                        state.cinema_hls_source.set(Some(next_src));
                        state.cinema_hls_playlist_cache.set(None);
                        state.cinema_hls_failed.set(false);
                    }
                }

                if let Some(csub) = v.get("capturedSub").and_then(|x| x.as_object())
                    && let Some(raw_text) = csub.get("text").and_then(|x| x.as_str())
                {
                    let parsed_vtt = parse_subtitles(raw_text);
                    if parsed_vtt.len() >= 10 {
                        let vtt_url = csub
                            .get("url")
                            .and_then(|x| x.as_str())
                            .unwrap_or("")
                            .to_owned();
                        let vtt_is_wyzie = vtt_url.to_ascii_lowercase().contains("/wyzie/");
                        state.cinema_captured_vtt_cues.set(parsed_vtt.clone());
                        state.cinema_captured_vtt_url.set(Some(vtt_url));

                        let sel_now = (state.selected_sub_id)();
                        if sel_now.is_none() {
                            // Instant 0ms restore if native `/wyzie/` subtitle already has a verified
                            // piecewise multi-segment cache entry (e.g. JJK S1:E3 2-Part Eyecatch)!
                            let prov_now = *state.active_provider.peek();
                            let cached_native_pw = state
                                .active_playback
                                .peek()
                                .as_ref()
                                .and_then(|cur_pb| {
                                    let k = AppState::piecewise_sync_cache_key(
                                        cur_pb,
                                        prov_now,
                                        &parsed_vtt,
                                    );
                                    savero_backend::storage::load_piecewise_sub_sync(&k)
                                });
                            if let Some(cached_pw) = cached_native_pw
                                && cached_pw.len() >= 2
                            {
                                let baked = bake_piecewise_subtitles(&parsed_vtt, &cached_pw);
                                let seg_n = cached_pw.len();
                                state.cinema_select_native_sub(-1, "Off");
                                state.cinema_set_auto_sync_mode(false, true);
                                state.cinema_raw_sub_cues.set(parsed_vtt);
                                state.active_sub_cues.set(baked.clone());
                                state
                                    .selected_sub_id
                                    .set(Some("__ai_synced_native__".to_owned()));
                                state
                                    .cinema_last_locked_cues
                                    .set(Some((prov_now, baked)));
                                state.cinema_sub_offset_sec.set(0.0);
                                state.cinema_sub_scale.set(1.0);
                                state.cinema_auto_sync_locked.set(true);
                                state.cinema_ai_sync_pct.set(100);
                                state
                                    .cinema_auto_sync_status
                                    .set(format!("Sinkron {seg_n} Bagian"));
                            } else if (state.cinema_auto_sync_locked)()
                                && (state.cinema_sub_offset_sec)().abs() >= 0.35
                            {
                                // Replay of a film whose native provider VTT had a cached offset:
                                // seamlessly apply our synced Netflix overlay with 0 API calls!
                                state.cinema_select_native_sub(-1, "Off");
                                state.cinema_set_auto_sync_mode(false, true);
                                state.cinema_raw_sub_cues.set(parsed_vtt.clone());
                                state.active_sub_cues.set(parsed_vtt);
                                state
                                    .selected_sub_id
                                    .set(Some("__ai_synced_native__".to_owned()));
                            }
                        } else if sel_now
                            .as_deref()
                            .is_some_and(|s| s != "__ai_synced_native__")
                            && !(state.cinema_auto_sync_locked)()
                        {
                            // Layer 1 instant piecewise alignment (`alass` DP) against full VTT (<10ms, 0 AI!)
                            let raw_ext = state.cinema_raw_sub_cues.peek().clone();
                            let ext_cues = if !raw_ext.is_empty() {
                                raw_ext
                            } else {
                                (state.active_sub_cues)()
                            };
                            let is_paired_now = state
                                .cinema_watch_episodes
                                .peek()
                                .iter()
                                .any(CinemaEpisodeItem::is_paired);
                            if let Some(pw_res) =
                                auto_sync_piecewise_timelines(&ext_cues, &parsed_vtt)
                            {
                                if pw_res.is_piecewise && !is_paired_now {
                                    let baked =
                                        bake_piecewise_subtitles(&ext_cues, &pw_res.segments);
                                    if let Some(cur_pb) = state.active_playback.peek().clone() {
                                        let prov_now = *state.active_provider.peek();
                                        let pw_key = AppState::piecewise_sync_cache_key(
                                            &cur_pb, prov_now, &ext_cues,
                                        );
                                        savero_backend::storage::save_piecewise_sub_sync(
                                            &pw_key,
                                            &pw_res.segments,
                                        );
                                        state
                                            .cinema_last_locked_cues
                                            .set(Some((prov_now, baked.clone())));
                                    }
                                    let was_queued = *state.cinema_ai_sync_queued.peek();
                                    let seg_n = pw_res.segments.len();
                                    state.cinema_raw_sub_cues.set(ext_cues);
                                    state.active_sub_cues.set(baked);
                                    state.cinema_sub_offset_sec.set(0.0);
                                    state.cinema_sub_scale.set(1.0);
                                    state.cinema_ai_sync_busy.set(false);
                                    state.cinema_ai_sync_queued.set(false);
                                    state.cinema_auto_sync_locked.set(true);
                                    state.cinema_ai_sync_pct.set(100);
                                    state
                                        .cinema_auto_sync_status
                                        .set(format!("Auto {seg_n} Bagian"));
                                    if was_queued {
                                        state.cinema_flash_ai_sync_done_banner();
                                    }
                                    state.show_toast(format!(
                                        "Jeda tengah terdeteksi — {seg_n} bagian subtitle disinkronkan"
                                    ));
                                } else if let Some(seg0) = pw_res.segments.first() {
                                    // Never treat `/wyzie/` (scraped Netflix mirror!) as video-muxed ground truth
                                    // on episodic TV/Anime — apply provisionally, let Auto Break Guardian verify!
                                    let is_episodic = state
                                        .active_playback
                                        .peek()
                                        .as_ref()
                                        .is_some_and(|p| p.media_type != CinemaMediaType::Movie);
                                    state.cinema_sub_offset_sec.set(seg0.offset_sec);
                                    state.cinema_sub_scale.set(seg0.scale);
                                    if pw_res.confidence >= 0.72
                                        && !is_paired_now
                                        && !(vtt_is_wyzie && is_episodic)
                                    {
                                        let was_queued = *state.cinema_ai_sync_queued.peek();
                                        state.save_verified_sub_offset_with_origin(
                                            seg0.offset_sec,
                                            seg0.scale,
                                            "alass",
                                        );
                                        state.cinema_ai_sync_busy.set(false);
                                        state.cinema_ai_sync_queued.set(false);
                                        state.cinema_auto_sync_locked.set(true);
                                        state.cinema_ai_sync_pct.set(100);
                                        state.cinema_auto_sync_status.set(format!(
                                            "Auto VTT ({:+.2}s)",
                                            seg0.offset_sec
                                        ));
                                        if was_queued {
                                            state.cinema_flash_ai_sync_done_banner();
                                        }
                                    } else {
                                        state.cinema_auto_sync_status.set(format!(
                                            "Verifikasi audio ({:+.2}s)...",
                                            seg0.offset_sec
                                        ));
                                    }
                                }
                            }
                        }
                    }
                }

                if bridge {
                    if raw_paused != (state.cinema_is_paused)() {
                        state.cinema_is_paused.set(raw_paused);
                    }
                    if (v_vol - (state.cinema_volume)()).abs() > 0.02 {
                        state.cinema_volume.set(v_vol);
                    }
                    if v_muted != (state.cinema_muted)() {
                        state.cinema_muted.set(v_muted);
                    }
                    if (v_rate - (state.cinema_playback_rate)()).abs() > 0.02 {
                        state.cinema_playback_rate.set(v_rate);
                    }
                    if v_fit != (state.cinema_fit_cover)() {
                        state.cinema_fit_cover.set(v_fit);
                    }
                    if v_vh > 0 && v_vh != *state.cinema_video_height.peek() {
                        state.cinema_video_height.set(v_vh);
                    }
                    if let Some(q_arr) = v.get("qualities").and_then(|x| x.as_array()) {
                        let parsed_q: Vec<u32> = q_arr
                            .iter()
                            .filter_map(|x| x.as_u64().map(|n| n as u32))
                            .filter(|&h| (240..=4320).contains(&h))
                            .collect();
                        if !parsed_q.is_empty()
                            && parsed_q != *state.cinema_available_qualities.peek()
                        {
                            state.cinema_available_qualities.set(parsed_q);
                        }
                    }
                    if let Some(arr) = v.get("subs").and_then(|x| x.as_array()) {
                        let mut parsed_subs: Vec<NativeSubtitleTrack> = arr
                            .iter()
                            .filter_map(|item| {
                                Some(NativeSubtitleTrack {
                                    index: item.get("index")?.as_i64()? as i32,
                                    label: item.get("label")?.as_str()?.to_owned(),
                                    lang: item
                                        .get("lang")
                                        .and_then(|s| s.as_str())
                                        .unwrap_or("")
                                        .to_owned(),
                                    showing: item
                                        .get("showing")
                                        .and_then(|b| b.as_bool())
                                        .unwrap_or(false),
                                })
                            })
                            .collect();
                        // Pin Indonesian (#1), English (#2), Malay (#3) & active track to the very top!
                        parsed_subs.sort_by_key(|tr| {
                            let l = tr.label.to_ascii_lowercase();
                            let c = tr.lang.to_ascii_lowercase();
                            let prio = if c == "id" || c == "ind" || l.contains("indones") {
                                0
                            } else if c == "en" || c == "eng" || l.starts_with("english") {
                                1
                            } else if c == "ms" || l.contains("malay") {
                                2
                            } else if tr.showing {
                                3
                            } else {
                                4
                            };
                            (prio, l)
                        });
                        if parsed_subs != (state.cinema_native_subs)() {
                            state.cinema_native_subs.set(parsed_subs.clone());
                        }
                        // Smart Auto-Fallback: if provider loaded tracks (>0) with NO Indonesian track
                        // and no external track selected yet, auto-enable Indonesian from OpenSubtitles!
                        let has_provider_indo = parsed_subs.iter().any(|tr| {
                            let l = tr.label.to_ascii_lowercase();
                            let c = tr.lang.to_ascii_lowercase();
                            c == "id" || c == "ind" || l.contains("indones")
                        });
                        if !parsed_subs.is_empty()
                            && !has_provider_indo
                            && !*user_disabled_sub.peek()
                            && (state.selected_sub_id)().is_none()
                            && let Some(ext_indo) = (state.external_subs)()
                                .into_iter()
                                .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                        {
                            let tmdb = (state.tmdb)();
                            let tid = ext_indo.id;
                            let turl = ext_indo.url;
                            let cached_stitched = paired_stitched_cues.peek().get(&tid).cloned();
                            state.selected_sub_id.set(Some(tid));
                            state.cinema_set_auto_sync_mode(false, true);
                            let _ = document::eval(
                                "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setNativeSub', { index: -1, label: 'Off' });",
                            );
                            state.cinema_auto_sync_locked.set(false);
                            state
                                .cinema_auto_sync_status
                                .set("Menganalisis dialog otomatis...".to_owned());
                            if let Some(cues) = cached_stitched {
                                state.cinema_raw_sub_cues.set(cues.clone());
                                state.active_sub_cues.set(cues);
                            } else if !turl.is_empty() {
                                spawn(async move {
                                    let parsed = tmdb.download_subtitle_cues(&turl).await;
                                    state.cinema_raw_sub_cues.set(parsed.clone());
                                    state.active_sub_cues.set(parsed);
                                });
                            }
                        }
                    }

                    if let Some(aud_arr) = v.get("audioTracks").and_then(|x| x.as_array()) {
                        let parsed_aud: Vec<NativeAudioTrack> = aud_arr
                            .iter()
                            .filter_map(|tr| {
                                Some(NativeAudioTrack {
                                    id: tr.get("id")?.as_str()?.to_owned(),
                                    label: tr.get("label")?.as_str()?.to_owned(),
                                    lang: tr
                                        .get("lang")
                                        .and_then(|s| s.as_str())
                                        .unwrap_or("")
                                        .to_owned(),
                                    active: tr
                                        .get("active")
                                        .and_then(|b| b.as_bool())
                                        .unwrap_or(false),
                                    kind: tr
                                        .get("kind")
                                        .and_then(|s| s.as_str())
                                        .unwrap_or("audio")
                                        .to_owned(),
                                })
                            })
                            .collect();
                        if !parsed_aud.is_empty() && parsed_aud != (state.cinema_audio_tracks)() {
                            state.cinema_audio_tracks.set(parsed_aud);
                        }
                    }

                    let now_ms = chrono::Utc::now().timestamp_millis();

                    if let Some(aerr) = v.get("audioClipError").and_then(|x| x.as_object()) {
                        let err_seq = aerr.get("seq").and_then(|x| x.as_u64()).unwrap_or(0) as u32;
                        if err_seq == 0 || err_seq == (state.cinema_ai_sync_seq)() {
                            state.cinema_ai_sync_busy.set(false);
                            let reason = aerr
                                .get("reason")
                                .and_then(|x| x.as_str())
                                .unwrap_or("unknown");
                            match reason {
                                "muted" => {
                                    state
                                        .cinema_auto_sync_status
                                        .set("Nyalakan suara untuk sinkronisasi".to_owned());
                                    state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 4000);
                                }
                                "paused" | "seeked_or_paused" => {
                                    state
                                        .cinema_auto_sync_status
                                        .set("Putar video untuk melanjutkan".to_owned());
                                    state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 2500);
                                }
                                _ => {
                                    let next_att =
                                        (state.cinema_ai_sync_attempts)().saturating_add(1);
                                    state.cinema_ai_sync_attempts.set(next_att);
                                    state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 8_000);
                                    if next_att >= 4 {
                                        state.cinema_ai_sync_queued.set(false);
                                        state.cinema_ai_sync_pct.set(0);
                                        state
                                            .cinema_auto_sync_status
                                            .set("Sinkron audio tidak tersedia".to_owned());
                                        state.show_toast(
                                            "Sinkronisasi audio tidak tersedia di server ini",
                                        );
                                    }
                                }
                            }
                        }
                    }

                    if let Some(aclip) = v.get("audioClip").and_then(|x| x.as_object())
                        && let Some(b64) = aclip.get("base64").and_then(|x| x.as_str())
                    {
                        let clip_seq =
                            aclip.get("seq").and_then(|x| x.as_u64()).unwrap_or(0) as u32;
                        if clip_seq == (state.cinema_ai_sync_seq)()
                            && let Some(supa_ai) = (state.supabase)()
                        {
                            let mime = aclip
                                .get("mime")
                                .and_then(|x| x.as_str())
                                .unwrap_or("audio/webm")
                                .to_owned();
                            let clip_start = aclip
                                .get("clipStartSec")
                                .and_then(|x| x.as_f64())
                                .unwrap_or(t);
                            let clip_dur = aclip
                                .get("clipDurationSec")
                                .and_then(|x| x.as_f64())
                                .unwrap_or(10.5);
                            let sel_snapshot = (state.selected_sub_id)();
                            let target_cues = if sel_snapshot.is_some() {
                                (state.active_sub_cues)()
                            } else {
                                (state.cinema_captured_vtt_cues)()
                            };
                            let cur_scale = (state.cinema_sub_scale)();
                            let center = clip_start * cur_scale + (state.cinema_sub_offset_sec)();
                            let candidates =
                                build_candidate_cues_window(&target_cues, center, 72.0, 95);
                            let b64_owned = b64.to_owned();

                            if candidates.is_empty() {
                                state.cinema_ai_sync_busy.set(false);
                                let next_att = (state.cinema_ai_sync_attempts)().saturating_add(1);
                                state.cinema_ai_sync_attempts.set(next_att);
                                state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 7000);
                                state
                                    .cinema_auto_sync_status
                                    .set("Menunggu dialog...".to_owned());
                            } else {
                                state.cinema_ai_sync_pct.set(72);
                                state
                                    .cinema_auto_sync_status
                                    .set("Mencocokkan dialog...".to_owned());
                                let orig_lang_b = state
                                    .cinema_watch_detail
                                    .peek()
                                    .as_ref()
                                    .and_then(|wd| wd.original_language.clone());
                                spawn(async move {
                                    let res = supa_ai
                                        .sync_subtitle_with_audio_with_lang(
                                            &b64_owned,
                                            &mime,
                                            clip_start,
                                            clip_dur,
                                            &candidates,
                                            orig_lang_b.as_deref(),
                                        )
                                        .await;
                                    if (state.cinema_ai_sync_seq)() != clip_seq {
                                        return;
                                    }
                                    match res {
                                        Ok(resp)
                                            if resp.status.as_deref() == Some("locked")
                                                && let Some(raw_off) = resp.offset_sec =>
                                        {
                                            let locked_off = ((raw_off
                                                - clip_start * (cur_scale - 1.0))
                                                * 20.0)
                                                .round()
                                                / 20.0;
                                            let active_gen = *state.cinema_playback_gen.peek();
                                            let existing_watch = tier_b_break_watch
                                                .try_read()
                                                .ok()
                                                .and_then(|g| g.clone());
                                            if let Some((w_gen, w_key, first_v, first_off, tr_start, _tr_end, true)) = existing_watch
                                                && w_gen == active_gen
                                                && (clip_start - first_v).abs() >= 60.0
                                            {
                                                // Second half verified via Tier B fallback after crossing Anime-Skip Transition!
                                                tier_b_break_watch.set(None);
                                                let raw_src = {
                                                    let r = state.cinema_raw_sub_cues.peek().clone();
                                                    if !r.is_empty() { r } else { target_cues.clone() }
                                                };
                                                if (locked_off - first_off).abs() >= 0.75 && raw_src.len() >= 40 {
                                                    let ((v_a, off_a), (v_b, off_b)) = if first_v <= clip_start {
                                                        ((first_v, first_off), (clip_start, locked_off))
                                                    } else {
                                                        ((clip_start, locked_off), (first_v, first_off))
                                                    };
                                                    let hint_raw = (tr_start * cur_scale + off_a).max(0.0);
                                                    let lo_raw = (hint_raw - 35.0).max(v_a * cur_scale + off_a + 10.0);
                                                    let hi_raw = (hint_raw + 35.0).min(v_b * cur_scale + off_b - 10.0);
                                                    let split_raw = if hi_raw > lo_raw + 4.0 {
                                                        find_best_break_split_in_window(&raw_src, lo_raw, hi_raw, Some(hint_raw))
                                                    } else {
                                                        hint_raw
                                                    };
                                                    let segs = vec![
                                                        SubtitlePiecewiseSegment { raw_start_sec: 0.0, offset_sec: off_a, scale: cur_scale },
                                                        SubtitlePiecewiseSegment { raw_start_sec: split_raw, offset_sec: off_b, scale: cur_scale },
                                                    ];
                                                    let baked = bake_piecewise_subtitles(&raw_src, &segs);
                                                    savero_backend::storage::save_piecewise_sub_sync(&w_key, &segs);
                                                    if state.selected_sub_id.peek().is_none() {
                                                        state.cinema_select_native_sub(-1, "Off");
                                                        state.cinema_set_auto_sync_mode(false, true);
                                                        state.selected_sub_id.set(Some("__ai_synced_native__".to_owned()));
                                                    }
                                                    state.cinema_raw_sub_cues.set(raw_src);
                                                    state.active_sub_cues.set(baked);
                                                    state.cinema_sub_offset_sec.set(0.0);
                                                    state.cinema_sub_scale.set(1.0);
                                                    state.cinema_ai_sync_busy.set(false);
                                                    state.cinema_ai_sync_queued.set(false);
                                                    state.cinema_auto_sync_locked.set(true);
                                                    state.cinema_ai_sync_pct.set(100);
                                                    state.cinema_auto_sync_status.set(format!("2 Bagian ({off_a:+.1}s / {off_b:+.1}s)"));
                                                    state.cinema_flash_ai_sync_done_banner();
                                                    state.show_toast("Jeda tengah terdeteksi — 2 bagian subtitle disinkronkan otomatis");
                                                } else {
                                                    let mean_off = (((first_off + locked_off) * 0.5) * 20.0).round() / 20.0;
                                                    savero_backend::storage::save_piecewise_sub_sync(
                                                        &w_key,
                                                        &[SubtitlePiecewiseSegment { raw_start_sec: 0.0, offset_sec: mean_off, scale: cur_scale }],
                                                    );
                                                    apply_locked_ai_sync(state, raw_off, clip_start, cur_scale, resp.language.as_deref());
                                                }
                                            } else {
                                                apply_locked_ai_sync(
                                                    state,
                                                    raw_off,
                                                    clip_start,
                                                    cur_scale,
                                                    resp.language.as_deref(),
                                                );
                                                // If Tier A HLS was unavailable and Anime-Skip has a Transition,
                                                // arm one-shot Tier B boundary-crossing verifier for the opposite half!
                                                if let Some(cur_pb) = state.active_playback.peek().clone()
                                                    && cur_pb.media_type != CinemaMediaType::Movie
                                                    && let Some(tr) = state.cinema_skip_segments.peek().transitions.first().copied()
                                                {
                                                    let prov_now = *state.active_provider.peek();
                                                    let raw_src = {
                                                        let r = state.cinema_raw_sub_cues.peek().clone();
                                                        if !r.is_empty() { r } else { target_cues.clone() }
                                                    };
                                                    let pw_key = AppState::piecewise_sync_cache_key(&cur_pb, prov_now, &raw_src);
                                                    if savero_backend::storage::load_piecewise_sub_sync(&pw_key).is_none() {
                                                        let tr_end = tr.end_sec.unwrap_or(tr.start_sec + 10.0);
                                                        tier_b_break_watch.set(Some((
                                                            active_gen,
                                                            pw_key,
                                                            clip_start,
                                                            locked_off,
                                                            tr.start_sec,
                                                            tr_end,
                                                            false,
                                                        )));
                                                    }
                                                }
                                            }
                                        }
                                        Ok(resp) => {
                                            if let Some(lbl) = resp
                                                .language
                                                .as_deref()
                                                .and_then(detected_language_label)
                                            {
                                                state
                                                    .cinema_ai_sync_lang
                                                    .set(Some(lbl.to_owned()));
                                            }
                                            let tr_text = resp
                                                .transcript
                                                .as_deref()
                                                .unwrap_or("")
                                                .trim()
                                                .to_owned();
                                            let tr_units = count_speech_units(&tr_text);
                                            if tr_units >= 4 {
                                                state
                                                    .cinema_ai_sync_transcript
                                                    .set(tr_text.clone());
                                                let overlap = transcript_cue_overlap_score(
                                                    &tr_text,
                                                    &target_cues,
                                                    center,
                                                    210.0,
                                                );
                                                if overlap < 0.12
                                                    && resp.status.as_deref() == Some("no_match")
                                                {
                                                    let tmdb_c = (state.tmdb)();
                                                    let resolved =
                                                        auto_resolve_cross_episode_subtitle(
                                                            state,
                                                            supa_ai.clone(),
                                                            tmdb_c,
                                                            clip_seq,
                                                            b64_owned.clone(),
                                                            mime.clone(),
                                                            clip_start,
                                                            clip_dur,
                                                            cur_scale,
                                                            tr_text,
                                                        )
                                                        .await;
                                                    if resolved {
                                                        return;
                                                    }
                                                    state.cinema_ai_sync_busy.set(false);
                                                    state.cinema_ai_sync_queued.set(false);
                                                    state.cinema_ai_sync_mismatch.set(true);
                                                    state.cinema_ai_sync_pct.set(0);
                                                    state.cinema_auto_sync_status.set(
                                                        "Subtitle beda episode, klik untuk perbaiki"
                                                            .to_owned(),
                                                    );
                                                    state.cinema_ai_sync_attempts.set(4);
                                                    return;
                                                }
                                            }
                                            state.cinema_ai_sync_busy.set(false);
                                            let next_att =
                                                (state.cinema_ai_sync_attempts)().saturating_add(1);
                                            state.cinema_ai_sync_attempts.set(next_att);
                                            let cd = chrono::Utc::now().timestamp_millis() + 6000;
                                            state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                            if next_att < 4 {
                                                state.cinema_ai_sync_pct.set(30 + next_att * 12);
                                                state
                                                    .cinema_auto_sync_status
                                                    .set("Menunggu dialog berikutnya...".to_owned());
                                            } else {
                                                state.cinema_ai_sync_queued.set(false);
                                                state.cinema_ai_sync_pct.set(0);
                                                state
                                                    .cinema_auto_sync_status
                                                    .set("Dialog belum cocok, coba klik lagi".to_owned());
                                                state.show_toast(
                                                    "Dialog belum cukup jelas, klik Sinkronkan saat karakter berbicara",
                                                );
                                            }
                                        }
                                        Err(_) => {
                                            state.cinema_ai_sync_busy.set(false);
                                            let next_att =
                                                (state.cinema_ai_sync_attempts)().saturating_add(1);
                                            state.cinema_ai_sync_attempts.set(next_att);
                                            let cd = chrono::Utc::now().timestamp_millis() + 8_000;
                                            state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                            if next_att >= 4 {
                                                state.cinema_ai_sync_queued.set(false);
                                                state.cinema_ai_sync_pct.set(0);
                                                state
                                                    .cinema_auto_sync_status
                                                    .set("Sinkronisasi gagal, coba lagi".to_owned());
                                                state.show_toast("Sinkronisasi AI gagal, coba klik ulang");
                                            } else {
                                                state
                                                    .cinema_auto_sync_status
                                                    .set("Mencoba ulang sinkronisasi...".to_owned());
                                            }
                                        }
                                    }
                                });
                            }
                        }
                    }

                    // Paired-22m Cartoon Auto-Wake (e.g. Gumball / SpongeBob / Adventure Time):
                    // If stream duration is ~22-24m (> 1050s) while TMDB single-segment runtime <= 15m,
                    // and provider native VTT hasn't been captured yet, seed OpenSubtitles reference cues
                    // once so Layer 2 Whisper immediately verifies whether provider subtitle is from the wrong episode!
                    let cur_pb_gen = *state.cinema_playback_gen.peek();
                    let paired_seed_track = {
                        let ext_guard = state.external_subs.peek();
                        ext_guard
                            .iter()
                            .filter(|tr| !tr.url.is_empty())
                            .find(|tr| tr.language_code.eq_ignore_ascii_case("id"))
                            .or_else(|| ext_guard.iter().find(|tr| !tr.url.is_empty()))
                            .cloned()
                    };
                    if (state.selected_sub_id)().is_none()
                        && (state.cinema_captured_vtt_cues)().is_empty()
                        && !(state.cinema_auto_sync_locked)()
                        && paired_ref_seeded_gen
                            .try_read()
                            .is_ok_and(|g| *g != cur_pb_gen)
                        && d > 1050.0
                        && t > 1.5
                        && state
                            .cinema_watch_detail
                            .peek()
                            .as_ref()
                            .and_then(|wd| wd.runtime_minutes)
                            .is_some_and(|rt| rt <= 15)
                        && let Some(ref_tr) = paired_seed_track
                    {
                        if let Ok(mut g) = paired_ref_seeded_gen.try_write() {
                            *g = cur_pb_gen;
                        }
                        let tmdb_seed = (state.tmdb)();
                        spawn(async move {
                            let parsed = tmdb_seed.download_subtitle_cues(&ref_tr.url).await;
                            if *state.cinema_playback_gen.peek() == cur_pb_gen
                                && (state.cinema_captured_vtt_cues)().is_empty()
                                && !parsed.is_empty()
                            {
                                state.cinema_captured_vtt_cues.set(parsed);
                            }
                        });
                    }

                    // Automatic Layer 2 Audio Sync Trigger (runs once per film, caches forever)
                    let sel_now = (state.selected_sub_id)();
                    let target_cues = if sel_now.is_some() {
                        (state.active_sub_cues)()
                    } else if (state.cinema_native_subs)().iter().any(|s| s.showing) {
                        (state.cinema_captured_vtt_cues)()
                    } else {
                        Vec::new()
                    };

                    // Smart Auto-AI Gate Check: skips redundant Groq Whisper on safe native/VidFast/CAM cases
                    // unless the user explicitly clicked the manual "Sinkronkan dengan Audio" button!
                    if (state.cinema_auto_sync_locked)()
                        && !(state.cinema_ai_sync_queued)()
                        && force_manual_ai_sync.try_read().is_ok_and(|g| *g)
                        && let Ok(mut fm) = force_manual_ai_sync.try_write()
                    {
                        *fm = false;
                    }
                    let manual_override = force_manual_ai_sync.try_read().is_ok_and(|g| *g);
                    let gate_allows_auto_whisper = if manual_override {
                        true
                    } else if target_cues.is_empty()
                        || (state.cinema_auto_sync_locked)()
                        || (state.cinema_ai_sync_busy)()
                    {
                        false
                    } else {
                        let prov_now = *state.active_provider.peek();
                        let sel_track_src = sel_now
                            .as_deref()
                            .and_then(|sid| {
                                state
                                    .external_subs
                                    .peek()
                                    .iter()
                                    .find(|tr| tr.id == sid)
                                    .map(|tr| tr.source.clone())
                            })
                            .unwrap_or_else(|| "provider".to_owned());
                        let sub_mode_str = match sel_now.as_deref() {
                            None => "native",
                            Some("__ai_synced_native__") => "synced_native",
                            Some(_) => "external",
                        };
                        let is_paired_now = state
                            .cinema_watch_episodes
                            .peek()
                            .iter()
                            .any(CinemaEpisodeItem::is_paired);
                        let is_cam_now = state
                            .active_playback
                            .peek()
                            .as_ref()
                            .is_some_and(|pb| state.check_cam_warning_for(pb).is_some());
                        let rel_year = state
                            .cinema_watch_detail
                            .peek()
                            .as_ref()
                            .and_then(|wd| wd.release_year);
                        let cue_end = target_cues.last().map(|c| c.end).unwrap_or(0.0);
                        let dur_delta = if d > 300.0 && cue_end > 300.0 {
                            (d - cue_end).abs()
                        } else {
                            0.0
                        };
                        let cloud_rec = state.cinema_cloud_sub_sync.peek().clone();
                        let decision = evaluate_auto_ai_sync_gate(&AutoAiSyncGateInput {
                            provider_id: prov_now.as_str().to_owned(),
                            subtitle_mode: sub_mode_str.to_owned(),
                            subtitle_source: sel_track_src,
                            loaded_fingerprint: compute_subtitle_fingerprint(&target_cues),
                            cloud_record_matches_provider: cloud_rec
                                .as_ref()
                                .is_some_and(|r| r.provider_id == prov_now.as_str()),
                            cloud_record_mode: cloud_rec.as_ref().map(|r| r.subtitle_mode.clone()),
                            cloud_record_fingerprint: cloud_rec
                                .as_ref()
                                .map(|r| r.subtitle_fingerprint.clone()),
                            cloud_record_offset_sec: cloud_rec
                                .as_ref()
                                .map(|r| r.offset_sec)
                                .unwrap_or(0.0),
                            cloud_record_scale: cloud_rec.as_ref().map(|r| r.scale).unwrap_or(1.0),
                            has_local_reference_vtt: false,
                            has_same_provider_locked_cues: false,
                            is_paired_episode: is_paired_now,
                            is_cam_or_theatrical_only: is_cam_now,
                            release_year: rel_year,
                            video_vs_sub_duration_delta_sec: dur_delta,
                        });
                        match decision {
                            AutoAiSyncDecision::ApplyCloudRecord { offset_sec, scale } => {
                                state.cinema_sub_offset_sec.set(offset_sec);
                                state.cinema_sub_scale.set(scale);
                                state.cinema_ai_sync_queued.set(false);
                                state.cinema_auto_sync_locked.set(true);
                                state.cinema_ai_sync_pct.set(100);
                                false
                            }
                            AutoAiSyncDecision::SkipCamAudio
                            | AutoAiSyncDecision::SkipNativeProviderSafe
                            | AutoAiSyncDecision::SkipVidFastSameServerSafe => {
                                state.cinema_ai_sync_queued.set(false);
                                state.cinema_auto_sync_locked.set(true);
                                false
                            }
                            _ => true,
                        }
                    };

                    if !target_cues.is_empty()
                        && gate_allows_auto_whisper
                        && !(state.cinema_auto_sync_locked)()
                        && !(state.cinema_ai_sync_busy)()
                        && now_ms >= (state.cinema_ai_sync_cooldown_until_ms)()
                        && let Some(supa_ai) = (state.supabase)()
                    {
                        let hls_src_opt = (state.cinema_hls_source)();
                        let hls_failed = (state.cinema_hls_failed)();
                        let attempts = (state.cinema_ai_sync_attempts)();
                        let orig_lang_a = state
                            .cinema_watch_detail
                            .peek()
                            .as_ref()
                            .and_then(|wd| wd.original_language.clone());

                        // TIER A: Silent Background HLS Audio Extraction (~2.5s total,
                        // 0s realtime wait, works even while paused/muted/in studio intro!)
                        if let Some(hls_src) = hls_src_opt
                            && !hls_failed
                            && attempts < 3
                        {
                            if manual_override && let Ok(mut fm) = force_manual_ai_sync.try_write() {
                                *fm = false;
                            }
                            let seq = (state.cinema_ai_sync_seq)().wrapping_add(1).max(1);
                            state.cinema_ai_sync_seq.set(seq);
                            state.cinema_ai_sync_busy.set(true);
                            state.cinema_ai_sync_queued.set(true);
                            state.cinema_ai_sync_pct.set((22 + attempts * 16).min(56));
                            state
                                .cinema_auto_sync_status
                                .set("Mengekstrak audio...".to_owned());

                            let cached_pl = (state.cinema_hls_playlist_cache)();
                            let dur_hint = (state.cinema_duration_sec)();
                            let cur_scale = (state.cinema_sub_scale)();
                            let cur_off = (state.cinema_sub_offset_sec)();
                            let anchors = pick_dialogue_anchors(&target_cues, dur_hint, 3);
                            let anchor_sec = anchors
                                .get(usize::from(attempts))
                                .or_else(|| anchors.first())
                                .copied()
                                .unwrap_or(60.0);

                            spawn(async move {
                                match extract_hls_background_audio(
                                    &hls_src, cached_pl, anchor_sec, 12.0,
                                )
                                .await
                                {
                                    Ok(ext) => {
                                        if (state.cinema_ai_sync_seq)() != seq {
                                            return;
                                        }
                                        let media_pl_for_seg2 = ext.media_playlist.clone();
                                        state
                                            .cinema_hls_playlist_cache
                                            .set(Some(ext.media_playlist));
                                        let center = ext.clip_start_sec * cur_scale + cur_off;
                                        let candidates = build_candidate_cues_window(
                                            &target_cues,
                                            center,
                                            75.0,
                                            110,
                                        );
                                        if candidates.is_empty() {
                                            state.cinema_ai_sync_busy.set(false);
                                            state
                                                .cinema_ai_sync_attempts
                                                .set(attempts.saturating_add(1));
                                            state
                                                .cinema_ai_sync_cooldown_until_ms
                                                .set(chrono::Utc::now().timestamp_millis() + 400);
                                            return;
                                        }
                                        state.cinema_ai_sync_pct.set((66 + attempts * 10).min(88));
                                        state
                                            .cinema_auto_sync_status
                                            .set("Mencocokkan dialog...".to_owned());
                                        let res = supa_ai
                                            .sync_subtitle_with_audio_with_lang(
                                                &ext.base64,
                                                &ext.mime,
                                                ext.clip_start_sec,
                                                ext.clip_duration_sec,
                                                &candidates,
                                                orig_lang_a.as_deref(),
                                            )
                                            .await;
                                        if (state.cinema_ai_sync_seq)() != seq {
                                            return;
                                        }
                                        match res {
                                            Ok(resp)
                                                if resp.status.as_deref() == Some("locked")
                                                    && let Some(raw_off) = resp.offset_sec =>
                                            {
                                                apply_locked_ai_sync(
                                                    state,
                                                    raw_off,
                                                    ext.clip_start_sec,
                                                    cur_scale,
                                                    resp.language.as_deref(),
                                                );
                                                // Dual-Anchor Calibration: if watching a 2-in-1 paired cartoon,
                                                // silently calibrate Segmen 2 independently via background HLS audio
                                                // so BOTH halves achieve ±0.05s lip-sync with zero boundary drift!
                                                let active_gen = *state.cinema_playback_gen.peek();
                                                if let Some(parts) = paired_seg_parts.peek().clone()
                                                    && parts.pb_gen == active_gen
                                                    && !parts.seg1_cues.is_empty()
                                                    && !parts.seg2_cues.is_empty()
                                                {
                                                    let seg1_off = ((raw_off
                                                        - ext.clip_start_sec * (cur_scale - 1.0))
                                                        * 20.0)
                                                        .round()
                                                        / 20.0;
                                                    spawn(
                                                        calibrate_paired_segment_two_in_background(
                                                            state,
                                                            supa_ai.clone(),
                                                            hls_src.clone(),
                                                            media_pl_for_seg2.clone(),
                                                            paired_stitched_cues,
                                                            active_gen,
                                                            parts.sub_id,
                                                            parts.seg1_cues,
                                                            seg1_off,
                                                            parts.seg2_cues,
                                                            parts.est_split_sec,
                                                        ),
                                                    );
                                                } else {
                                                    // Automatic Tier 2 (Anime-Skip Transition) + Tier 3 (HLS Binary Search)
                                                    // silent opposite-half break verification for ALL Anime & TV Series
                                                    // (supports BOTH external tracks AND promoted/native `/wyzie/` tracks)!
                                                    let off_a = ((raw_off
                                                        - ext.clip_start_sec * (cur_scale - 1.0))
                                                        * 20.0)
                                                        .round()
                                                        / 20.0;
                                                    let raw_for_pw = {
                                                        let r = state.cinema_raw_sub_cues.peek().clone();
                                                        if !r.is_empty() { r } else { target_cues.clone() }
                                                    };
                                                    if let Some(cur_pb) = state.active_playback.peek().clone() {
                                                        let prov_now = *state.active_provider.peek();
                                                        let pw_key = AppState::piecewise_sync_cache_key(&cur_pb, prov_now, &raw_for_pw);
                                                        state.cinema_break_check_inflight_key.set(pw_key);
                                                    }
                                                    let active_sid_opt = state.selected_sub_id.peek().clone();
                                                    let tmdb_bg = (state.tmdb)();
                                                    spawn(verify_mid_episode_breaks_in_background(
                                                        state,
                                                        supa_ai.clone(),
                                                        tmdb_bg,
                                                        hls_src.clone(),
                                                        Some(media_pl_for_seg2.clone()),
                                                        active_gen,
                                                        active_sid_opt,
                                                        raw_for_pw,
                                                        Some((ext.clip_start_sec, off_a)),
                                                        cur_scale,
                                                        orig_lang_a.clone(),
                                                        false,
                                                    ));
                                                }
                                            }
                                            Ok(resp) => {
                                                if let Some(lbl) = resp
                                                    .language
                                                    .as_deref()
                                                    .and_then(detected_language_label)
                                                {
                                                    state
                                                        .cinema_ai_sync_lang
                                                        .set(Some(lbl.to_owned()));
                                                }
                                                let tr_text = resp
                                                    .transcript
                                                    .as_deref()
                                                    .unwrap_or("")
                                                    .trim()
                                                    .to_owned();
                                                if count_speech_units(&tr_text) >= 4 {
                                                    state
                                                        .cinema_ai_sync_transcript
                                                        .set(tr_text.clone());
                                                    let overlap = transcript_cue_overlap_score(
                                                        &tr_text,
                                                        &target_cues,
                                                        center,
                                                        210.0,
                                                    );
                                                    if overlap < 0.12
                                                        && resp.status.as_deref()
                                                            == Some("no_match")
                                                    {
                                                        let tmdb_c = (state.tmdb)();
                                                        let resolved =
                                                            auto_resolve_cross_episode_subtitle(
                                                                state,
                                                                supa_ai.clone(),
                                                                tmdb_c,
                                                                seq,
                                                                ext.base64.clone(),
                                                                ext.mime.clone(),
                                                                ext.clip_start_sec,
                                                                ext.clip_duration_sec,
                                                                cur_scale,
                                                                tr_text,
                                                            )
                                                            .await;
                                                        if resolved {
                                                            return;
                                                        }
                                                        state.cinema_ai_sync_busy.set(false);
                                                        state.cinema_ai_sync_queued.set(false);
                                                        state.cinema_ai_sync_mismatch.set(true);
                                                        state.cinema_ai_sync_pct.set(0);
                                                        state.cinema_auto_sync_status.set(
                                                            "Subtitle beda episode, klik untuk perbaiki"
                                                                .to_owned(),
                                                        );
                                                        state.cinema_hls_failed.set(true);
                                                        state.cinema_ai_sync_attempts.set(4);
                                                        return;
                                                    }
                                                }
                                                state.cinema_ai_sync_busy.set(false);
                                                let next_att = attempts.saturating_add(1);
                                                state.cinema_ai_sync_attempts.set(next_att);
                                                let cd =
                                                    chrono::Utc::now().timestamp_millis() + 300;
                                                state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                                if next_att >= 3 {
                                                    // All 3 HLS anchors had no clear match -> fall back to Tier B
                                                    state.cinema_hls_failed.set(true);
                                                    state.cinema_ai_sync_attempts.set(0);
                                                    state.cinema_ai_sync_pct.set(32);
                                                    state
                                                        .cinema_auto_sync_status
                                                        .set("Beralih ke audio langsung...".to_owned());
                                                }
                                            }
                                            Err(_) => {
                                                state.cinema_ai_sync_busy.set(false);
                                                let next_att = attempts.saturating_add(1);
                                                state.cinema_ai_sync_attempts.set(next_att);
                                                let cd =
                                                    chrono::Utc::now().timestamp_millis() + 4000;
                                                state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                                if next_att >= 3 {
                                                    state.cinema_hls_failed.set(true);
                                                    state.cinema_ai_sync_attempts.set(0);
                                                    state
                                                        .cinema_auto_sync_status
                                                        .set("Beralih ke audio langsung...".to_owned());
                                                }
                                            }
                                        }
                                    }
                                    Err(_) => {
                                        if (state.cinema_ai_sync_seq)() != seq {
                                            return;
                                        }
                                        // Encrypted or unreachable HLS -> silently hand off to Tier B!
                                        state.cinema_ai_sync_busy.set(false);
                                        state.cinema_hls_failed.set(true);
                                        state.cinema_ai_sync_attempts.set(0);
                                        state.cinema_ai_sync_pct.set(24);
                                        state
                                            .cinema_auto_sync_status
                                            .set("Beralih ke audio langsung...".to_owned());
                                        state
                                            .cinema_ai_sync_cooldown_until_ms
                                            .set(chrono::Utc::now().timestamp_millis() + 600);
                                    }
                                }
                            });
                        } else if manual_override && !hls_failed && ticks < 3 {
                            // Brief grace window (~1s) for HLS manifest interception before starting live capture
                            state.cinema_ai_sync_queued.set(true);
                            state.cinema_ai_sync_pct.set(14);
                            state
                                .cinema_auto_sync_status
                                .set("Menyiapkan stream audio...".to_owned());
                        } else if (manual_override || hls_failed || ticks >= 22) && attempts < 4 {
                            if raw_paused {
                                if manual_override {
                                    state.cinema_ai_sync_queued.set(true);
                                    state.cinema_ai_sync_pct.set(14);
                                    state
                                        .cinema_auto_sync_status
                                        .set("Putar video untuk mulai".to_owned());
                                }
                            } else if v_muted || v_vol <= 0.01 {
                                if manual_override {
                                    state.cinema_ai_sync_queued.set(true);
                                    state.cinema_ai_sync_pct.set(14);
                                    state
                                        .cinema_auto_sync_status
                                        .set("Nyalakan suara untuk sinkron".to_owned());
                                }
                            } else if manual_override
                                || (t > 2.5 && is_near_dialogue_cue(&target_cues, t, 25.0))
                            {
                                // TIER B: Live Opus capture (starts immediately on manual trigger,
                                // or at nearest dialogue window for automatic background sync!)
                                if manual_override
                                    && let Ok(mut fm) = force_manual_ai_sync.try_write()
                                {
                                    *fm = false;
                                }
                                state.cinema_ai_sync_queued.set(true);
                                state.cinema_ai_sync_pct.set((32 + attempts * 14).min(72));
                                state
                                    .cinema_auto_sync_status
                                    .set("Mendengarkan dialog...".to_owned());
                                state.cinema_request_audio_clip(if manual_override {
                                    7500
                                } else {
                                    6500
                                });
                            }
                        }
                    }

                    // =================================================================
                    // Automatic Zero-Click Mid-Episode Break Guardian (Anime Eyecatch
                    // & TV Commercial Breaks — works even on VidFast native `/wyzie/`
                    // subtitles, `SkipNativeProviderSafe`, Layer-1 VTT, & legacy Cloud!)
                    // =================================================================
                    if (state.cinema_auto_sync_locked)()
                        && !(state.cinema_ai_sync_busy)()
                        && !(state.cinema_hls_failed)()
                        && (d >= 780.0 || d <= 60.0)
                        && let Some(hls_src_g) = (state.cinema_hls_source)()
                        && let Some(supa_g) = (state.supabase)()
                        && let Some(cur_pb_g) = state.active_playback.peek().clone()
                        && cur_pb_g.media_type != CinemaMediaType::Movie
                    {
                        let is_paired_g = state
                            .cinema_watch_episodes
                            .peek()
                            .iter()
                            .any(CinemaEpisodeItem::is_paired);
                        let sel_g = state.selected_sub_id.peek().clone();
                        let raw_g = if sel_g.is_some() {
                            let r = state.cinema_raw_sub_cues.peek().clone();
                            if !r.is_empty() {
                                r
                            } else {
                                state.active_sub_cues.peek().clone()
                            }
                        } else {
                            state.cinema_captured_vtt_cues.peek().clone()
                        };
                        let has_transitions_g = !state
                            .cinema_skip_segments
                            .peek()
                            .transitions
                            .is_empty();
                        let is_anime_g = cur_pb_g.media_type == CinemaMediaType::Anime
                            || state
                                .cinema_watch_detail
                                .peek()
                                .as_ref()
                                .is_some_and(savero_core::models::CinemaTitleDetail::is_anime_series);
                        let vtt_is_wyzie_g = state
                            .cinema_captured_vtt_url
                            .peek()
                            .as_deref()
                            .is_some_and(|u| u.to_ascii_lowercase().contains("/wyzie/"));
                        let should_check_breaks = !is_paired_g
                            && raw_g.len() >= 40
                            && (sel_g.is_some() || has_transitions_g || is_anime_g || vtt_is_wyzie_g);
                        if should_check_breaks {
                            let prov_g = *state.active_provider.peek();
                            let pw_key_g =
                                AppState::piecewise_sync_cache_key(&cur_pb_g, prov_g, &raw_g);
                            if state.cinema_break_check_inflight_key.peek().as_str() != pw_key_g
                                && savero_backend::storage::load_piecewise_sub_sync(&pw_key_g)
                                    .is_none()
                            {
                                state.cinema_break_check_inflight_key.set(pw_key_g);
                                state.cinema_ai_sync_busy.set(true);
                                state.cinema_ai_sync_queued.set(true);
                                state.cinema_auto_sync_locked.set(false);
                                state.cinema_ai_sync_pct.set(28);
                                state
                                    .cinema_auto_sync_status
                                    .set("Memeriksa jeda tengah...".to_owned());
                                let active_gen_g = *state.cinema_playback_gen.peek();
                                let cached_pl_g = (state.cinema_hls_playlist_cache)();
                                let scale_g = *state.cinema_sub_scale.peek();
                                let orig_lang_g = state
                                    .cinema_watch_detail
                                    .peek()
                                    .as_ref()
                                    .and_then(|wd| wd.original_language.clone());
                                let tmdb_g = (state.tmdb)();
                                spawn(verify_mid_episode_breaks_in_background(
                                    state,
                                    supa_g,
                                    tmdb_g,
                                    hls_src_g,
                                    cached_pl_g,
                                    active_gen_g,
                                    sel_g,
                                    raw_g,
                                    None,
                                    scale_g,
                                    orig_lang_g,
                                    true,
                                ));
                            }
                        }
                    }

                    // Tier B Fallback Boundary-Crossing Watch: if HLS was unavailable/encrypted
                    // and playback just crossed an Anime-Skip Transition into the unverified half,
                    // trigger 1 silent live audio check automatically!
                    if !raw_paused
                        && !v_muted
                        && v_vol > 0.01
                        && !(state.cinema_ai_sync_busy)()
                        && let Some((w_gen, w_key, first_v, first_off, tr_start, tr_end, false)) =
                            tier_b_break_watch.try_read().ok().and_then(|g| g.clone())
                        && w_gen == *state.cinema_playback_gen.peek()
                    {
                        let crossed_to_b = first_v < tr_start && t >= tr_end + 8.0;
                        let crossed_to_a = first_v > tr_end && t > 20.0 && t <= tr_start - 15.0;
                        let near_diag = if state.selected_sub_id.peek().is_some() {
                            is_near_dialogue_cue(&state.active_sub_cues.peek(), t, 22.0)
                        } else {
                            is_near_dialogue_cue(&state.cinema_captured_vtt_cues.peek(), t, 22.0)
                        };
                        if (crossed_to_b || crossed_to_a) && near_diag {
                            tier_b_break_watch.set(Some((
                                w_gen, w_key, first_v, first_off, tr_start, tr_end, true,
                            )));
                            state.cinema_ai_sync_queued.set(true);
                            state.cinema_auto_sync_locked.set(false);
                            state.cinema_ai_sync_pct.set(45);
                            state
                                .cinema_auto_sync_status
                                .set("Menyelaraskan bagian 2...".to_owned());
                            state.cinema_request_audio_clip(6500);
                        }
                    }
                } else if !raw_paused && t > 0.5 && (state.cinema_is_paused)() {
                    state.cinema_is_paused.set(false);
                }

                // Cinematic Netflix Pause Screen appears calmly only after >= 2.6s real pause
                // (never on startup, never while quick composer is open, never while auto-paused for partner buffering!)
                if bridge {
                    let compose_open = *state.cinema_live_chat_quick_open.peek();
                    let paused_by_partner = *state.watch_together_paused_by_partner_buffer.peek();
                    let should_nf_pause = raw_paused
                        && t > 2.0
                        && paused_for_sec >= 2.6
                        && !compose_open
                        && !paused_by_partner;
                    if show_netflix_pause
                        .try_read()
                        .is_ok_and(|g| *g != should_nf_pause)
                        && let Ok(mut nf) = show_netflix_pause.try_write()
                    {
                        *nf = should_nf_pause;
                    }
                }

                if buf != (state.cinema_buffering)() {
                    state.cinema_buffering.set(buf);
                }

                // Fase 3.5 Smart Buffering-Aware Watch Party Handshake (500ms debounce + coordinated resume)
                if state.watch_together_session_id.peek().is_some() {
                    let auto_wait = state.prefs.peek().watch_party_auto_wait_buffering;
                    let paused_by_partner = *state.watch_together_paused_by_partner_buffer.peek();
                    let local_sent = *state.watch_together_local_buffering_sent.peek();
                    if auto_wait && frame_r && !raw_paused && !paused_by_partner {
                        if buf {
                            wp_buf_streak = wp_buf_streak.saturating_add(1);
                            if wp_buf_streak >= 2 && !local_sent {
                                state.watch_together_local_buffering_sent.set(true);
                                state.broadcast_watch_party_action(
                                    "buffering",
                                    Some(true),
                                    Some((buffered - t).max(0.0)),
                                );
                            }
                        } else {
                            wp_buf_streak = 0;
                            if local_sent && ((buffered - t) >= 1.2 || t > 0.5) {
                                state.watch_together_local_buffering_sent.set(false);
                                state.broadcast_watch_party_action(
                                    "ready",
                                    Some(false),
                                    Some((buffered - t).max(0.0)),
                                );
                            }
                        }
                    } else {
                        wp_buf_streak = 0;
                    }
                    // Periodic Watch Party presence + RTT ping heartbeat (~6s)
                    if ticks > 0 && ticks.is_multiple_of(25) {
                        state.broadcast_watch_party_presence(true);
                        state.broadcast_watch_party_action("ping", None, None);
                    }
                } else {
                    wp_buf_streak = 0;
                }
                if prov_sub && !(state.cinema_provider_has_sub)() {
                    state.cinema_provider_has_sub.set(true);
                }
                ticks = ticks.wrapping_add(1);
                if t > 1.0
                    && ticks.is_multiple_of(54)
                    && let (Some(supa), Some(me), Some(live_item)) = (
                        (state.supabase)(),
                        (state.profile)(),
                        state.active_playback.peek().clone(),
                    )
                {
                    let prov = (state.active_provider)().as_str().to_owned();
                    let _ = supa
                        .upsert_cinema_watch_progress(me, &live_item, &prov, t, d.max(60.0))
                        .await;
                }
            }
        }
    });

    // Fastest healthy server recommendation for stall-recovery banner
    let fastest_alt = provider_health
        .iter()
        .filter(|h| h.ok && h.provider != provider)
        .min_by_key(|h| h.ping_ms.unwrap_or(9999))
        .copied();

    // VidFast & VidCore deadlock MSE at `readyState = 0` when `?startAt=` is passed before their
    // HLS.js init segment finishes decoding! Pass `start_at_seconds: None` in URL and perform
    // verified post-decode resume seamlessly behind the loading curtain via `cinema_prev_pos_before_switch`!
    let url_start_at = if matches!(
        provider,
        EmbedProviderId::Vidfast | EmbedProviderId::Vidcore
    ) {
        None
    } else {
        (item.start_at_seconds >= 1.0).then_some(item.start_at_seconds)
    };
    let opts = EmbedUrlOptions {
        auto_play: true,
        start_at_seconds: url_start_at,
        accent_hex: palette.accent.hex_bare(),
        secondary_hex: palette.surface.hex_bare(),
        subtitle_lang: prefs.auto_subtitle_lang.clone(),
        preferred_quality: prefs.preferred_quality.clone(),
        vidsrc_sh_mirror_index: 0,
    };
    let mut url_item = item.clone();
    if url_start_at.is_none() {
        url_item.start_at_seconds = 0.0;
    }
    let embed_url = build_embed_url(provider, &url_item, &opts).unwrap_or_default();
    let preload_embed_url = preload_item_opt
        .as_ref()
        .and_then(|pre| build_embed_url(provider, pre, &opts));
    let outgoing_embed_slot = outgoing_slot_opt
        .as_ref()
        .and_then(|(s, out_it)| build_embed_url(provider, out_it, &opts).map(|u| (*s, u)));

    // Keep sliding active-episode highlight & snow exclusion mask synchronized on layout/episode changes
    let slider_sync_s = item.season;
    let slider_sync_e = item.episode;
    let slider_ep_len = watch_episodes.len();
    use_effect(use_reactive!(|(
        slider_sync_s,
        slider_sync_e,
        slider_ep_len,
        is_theater,
        is_fullscreen,
    )| {
        let _ = (
            slider_sync_s,
            slider_sync_e,
            slider_ep_len,
            is_theater,
            is_fullscreen,
        );
        let _ = document::eval(
            "window.__saveroSyncEpisodeSlider && window.__saveroSyncEpisodeSlider(false);\
             window.__saveroRefreshSnowMask && window.__saveroRefreshSnowMask();",
        );
    }));

    let eff_vol = if muted { 0.0 } else { vol };
    let vol_pct = if eff_vol.is_finite() {
        (eff_vol * 100.0).clamp(0.0, 100.0)
    } else {
        100.0
    };
    let badge_text = match item.media_type {
        CinemaMediaType::Movie => "Film".to_owned(),
        CinemaMediaType::Tv => format!("S{}:E{}", item.season, item.episode),
        CinemaMediaType::Anime => format!("Ep {}", item.episode),
    };
    let in_my_list = item.tmdb_id.is_some_and(|tid| {
        my_list
            .iter()
            .any(|m| m.tmdb_id == tid && m.media_type == item.media_type)
    });

    let grp_seasons_snap = active_ep_group_seasons();
    let seasons_list: Vec<i32> = if !grp_seasons_snap.is_empty() {
        grp_seasons_snap.iter().map(|(sn, _, _)| *sn).collect()
    } else {
        watch_detail
            .as_ref()
            .map(|d| d.seasons.clone())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| {
                let max_s = item
                    .total_seasons
                    .or_else(|| watch_detail.as_ref().and_then(|d| d.total_seasons))
                    .unwrap_or(item.season.max(1))
                    .max(1);
                (1..=max_s).collect()
            })
    };

    let active_ep_obj = watch_episodes
        .iter()
        .find(|e| e.season_number == item.season && e.episode_number == item.episode)
        .cloned();
    let upgrade_tmdb_still_hd = |url: String| -> String {
        if url.contains("image.tmdb.org/t/p/w300/") {
            url.replace("image.tmdb.org/t/p/w300/", "image.tmdb.org/t/p/w1280/")
        } else if url.contains("image.tmdb.org/t/p/w500/") {
            url.replace("image.tmdb.org/t/p/w500/", "image.tmdb.org/t/p/w1280/")
        } else {
            url
        }
    };
    let ep_still_hd_bg = if item.media_type != CinemaMediaType::Movie {
        active_ep_obj
            .as_ref()
            .and_then(|e| e.still_url.clone())
            .or_else(|| {
                item.tmdb_id.and_then(|tid| {
                    state
                        .cw_episode_stills
                        .read()
                        .get(&(tid, item.season.max(1), item.episode.max(1)))
                        .map(|(url, _)| url.clone())
                })
            })
            .map(upgrade_tmdb_still_hd)
    } else {
        None
    };
    // Clean untitled backdrop (episode HD still first for TV/Anime so there is NEVER a baked-in
    // duplicate title logo behind our centered title logo!)
    let player_clean_backdrop = ep_still_hd_bg
        .or_else(|| watch_detail.as_ref().and_then(|d| d.backdrop_url.clone()))
        .or_else(|| item.backdrop_url())
        .or_else(|| item.poster_url());
    let pause_synopsis = active_ep_obj
        .as_ref()
        .map(|e| e.overview.as_str())
        .filter(|s| !s.is_empty())
        .or_else(|| {
            watch_detail
                .as_ref()
                .map(|d| d.overview.as_str())
                .filter(|s| !s.is_empty())
        })
        .or(item.overview.as_deref())
        .unwrap_or("")
        .to_owned();
    let pause_logo = watch_detail
        .as_ref()
        .and_then(|d| d.logo_url.clone())
        .or_else(|| {
            item.tmdb_id.and_then(|tid| {
                state
                    .card_artworks
                    .read()
                    .get(&(item.media_type, tid))
                    .and_then(|a| a.logo_url.clone())
            })
        });

    let item_for_share = item.clone();
    let item_for_list = item.clone();
    let is_anime_watch = watch_detail
        .as_ref()
        .map(savero_core::models::CinemaTitleDetail::is_anime_series)
        .unwrap_or(item.media_type == CinemaMediaType::Anime);
    let watch_filler_data = is_anime_watch
        .then(|| {
            item.tmdb_id
                .and_then(|tid| state.anime_filler_cache.read().get(&tid).cloned())
        })
        .flatten();
    let hide_filler_watch = prefs.hide_anime_filler;
    let next_ep_res = next_episode_target_with_filler(
        &item,
        &watch_episodes,
        &seasons_list,
        watch_filler_data.as_ref(),
        prefs.auto_skip_anime_filler,
    );
    let next_ep_candidate = next_ep_res.as_ref().map(|(ne, _)| ne.clone());
    let next_ep_skipped_fillers = next_ep_res.as_ref().map(|(_, s)| *s).unwrap_or(0);
    let next_ep_for_key = next_ep_candidate.clone();
    let next_ep_for_post = next_ep_candidate.clone();
    let pa_cfg_now = (state.cinema_picture_audio)();
    let pa_active = !pa_cfg_now.is_all_default();
    let secondary_sub_active = (state.secondary_sub_id)().is_some();
    let partner_buffering_now = (state.watch_together_partner_buffering)().is_some();
    let hud_center_title = watch_detail
        .as_ref()
        .map(|d| d.title.as_str())
        .unwrap_or(&item.title)
        .to_owned();
    let hud_center_sub = if item.media_type == CinemaMediaType::Movie {
        String::new()
    } else if let Some(ref ep) = active_ep_obj {
        format!("S{} E{}  {}", item.season.max(1), item.episode.max(1), ep.name)
    } else {
        format!("S{} E{}", item.season.max(1), item.episode.max(1))
    };
    let next_ep_meta = next_ep_candidate.as_ref().and_then(|ne| {
        watch_episodes
            .iter()
            .find(|e| e.season_number == ne.season && e.episode_number == ne.episode)
            .cloned()
    });
    let detail_year_for_list = watch_detail.as_ref().and_then(|d| d.release_year);
    let detail_rating_for_list = watch_detail.as_ref().map(|d| d.vote_average).unwrap_or(0.0);

    // 60fps Magnetic Drag-to-Anchor & Live Resize Bridge for Flexible Live Chat (5 Anchors, Bottom-Center Protected!)
    use_future(move || async move {
        let mut eval = document::eval(
            r#"
            (function() {
              function removeSnapOverlay() {
                var old = document.getElementById('savero-lc-snap-overlay');
                if (old) old.remove();
              }
              function resolveZone(nx, ny) {
                if (ny <= 0.27) return { anchor: 'top', blocked: false };
                if (ny >= 0.62) {
                  if (nx >= 0.30 && nx <= 0.70) {
                    return { anchor: nx < 0.5 ? 'bottom_left' : 'bottom_right', blocked: true };
                  }
                  return { anchor: nx < 0.5 ? 'bottom_left' : 'bottom_right', blocked: false };
                }
                return { anchor: nx < 0.38 ? 'left' : 'right', blocked: false };
              }
              window.__saveroStartLcDrag = function(e) {
                if (!e || e.button !== 0) return;
                e.preventDefault();
                e.stopPropagation();
                removeSnapOverlay();
                var ov = document.createElement('div');
                ov.id = 'savero-lc-snap-overlay';
                ov.className = 'lc-snap-overlay';
                ov.innerHTML =
                  '<div class="lc-snap-zone zone-top" data-z="top"><span>Atas — Melayang</span></div>' +
                  '<div class="lc-snap-zone zone-left" data-z="left"><span>Panel Kiri</span></div>' +
                  '<div class="lc-snap-zone zone-right" data-z="right"><span>Panel Kanan</span></div>' +
                  '<div class="lc-snap-zone zone-bl" data-z="bottom_left"><span>Kiri Bawah</span></div>' +
                  '<div class="lc-snap-zone zone-bc lc-snap-forbidden" data-z="blocked"><span>Area Subtitle</span></div>' +
                  '<div class="lc-snap-zone zone-br" data-z="bottom_right"><span>Kanan Bawah</span></div>';
                document.body.appendChild(ov);
                var last = null;
                function paint(cx, cy) {
                  var nx = Math.max(0, Math.min(1, cx / Math.max(1, window.innerWidth)));
                  var ny = Math.max(0, Math.min(1, cy / Math.max(1, window.innerHeight)));
                  last = resolveZone(nx, ny);
                  var zones = ov.querySelectorAll('.lc-snap-zone');
                  for (var i = 0; i < zones.length; i++) {
                    var z = zones[i].getAttribute('data-z');
                    var active = last.blocked ? (z === 'blocked') : (z === last.anchor);
                    zones[i].classList.toggle('active', active);
                  }
                }
                paint(e.clientX, e.clientY);
                function onMove(ev) { paint(ev.clientX, ev.clientY); }
                function onUp() {
                  window.removeEventListener('mousemove', onMove, true);
                  window.removeEventListener('mouseup', onUp, true);
                  removeSnapOverlay();
                  if (last) {
                    dioxus.send(JSON.stringify({ kind: 'anchor', anchor: last.anchor, blocked: last.blocked }));
                  }
                }
                window.addEventListener('mousemove', onMove, true);
                window.addEventListener('mouseup', onUp, true);
              };
              window.__saveroStartLcResize = function(e, mode, initW, initH) {
                if (!e || e.button !== 0) return;
                e.preventDefault();
                e.stopPropagation();
                var sx = e.clientX, sy = e.clientY;
                var curW = initW || 320, curH = initH || 250;
                var el = document.querySelector(mode === 'panel-right' || mode === 'panel-left' ? '.cw-fs-chat-rail, .cw-side-rail, .cw-left-rail' : '.lc-corner-overlay');
                function onMove(ev) {
                  var dx = ev.clientX - sx;
                  var dy = ev.clientY - sy;
                  if (mode === 'panel-right') {
                    curW = Math.round(Math.max(250, Math.min(440, initW - dx)));
                    if (el) el.style.setProperty('--lc-panel-w', curW + 'px');
                  } else if (mode === 'panel-left') {
                    curW = Math.round(Math.max(250, Math.min(440, initW + dx)));
                    if (el) el.style.setProperty('--lc-panel-w', curW + 'px');
                  } else if (mode === 'corner-br') {
                    curW = Math.round(Math.max(220, Math.min(420, initW - dx)));
                    curH = Math.round(Math.max(150, Math.min(460, initH - dy)));
                    if (el) { el.style.width = curW + 'px'; el.style.height = curH + 'px'; }
                  } else if (mode === 'corner-bl') {
                    curW = Math.round(Math.max(220, Math.min(420, initW + dx)));
                    curH = Math.round(Math.max(150, Math.min(460, initH - dy)));
                    if (el) { el.style.width = curW + 'px'; el.style.height = curH + 'px'; }
                  }
                }
                function onUp() {
                  window.removeEventListener('mousemove', onMove, true);
                  window.removeEventListener('mouseup', onUp, true);
                  dioxus.send(JSON.stringify({ kind: 'resize', mode: mode, w: curW, h: curH }));
                }
                window.addEventListener('mousemove', onMove, true);
                window.addEventListener('mouseup', onUp, true);
              };
              if (window.__saveroLcPointerDown) {
                document.removeEventListener('mousedown', window.__saveroLcPointerDown, true);
              }
              window.__saveroLcPointerDown = function(e) {
                if (!e || e.button !== 0 || !e.target || !e.target.closest) return;
                var dragEl = e.target.closest('.lc-drag-handle');
                if (dragEl) {
                  window.__saveroStartLcDrag(e);
                  return;
                }
                var resEl = e.target.closest('.lc-resize-edge, .lc-resize-corner');
                if (resEl) {
                  var mode = resEl.getAttribute('data-resize-mode') || 'panel-right';
                  var initW = parseInt(resEl.getAttribute('data-init-w') || '348', 10) || 348;
                  var initH = parseInt(resEl.getAttribute('data-init-h') || '248', 10) || 248;
                  window.__saveroStartLcResize(e, mode, initW, initH);
                }
              };
              document.addEventListener('mousedown', window.__saveroLcPointerDown, true);
            })();
            "#,
        );
        while let Ok(raw) = eval.recv::<String>().await {
            if state.active_playback.peek().is_none() {
                break;
            }
            if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                match v.get("kind").and_then(|x| x.as_str()) {
                    Some("anchor") => {
                        let blocked = v.get("blocked").and_then(|x| x.as_bool()).unwrap_or(false);
                        if let Some(a) = v
                            .get("anchor")
                            .and_then(|x| x.as_str())
                            .and_then(LiveChatAnchor::from_str_id)
                        {
                            state.set_live_chat_anchor(a);
                            if blocked {
                                state.show_toast(
                                    "Area tengah bawah dijaga untuk subtitle, ditempel ke sudut",
                                );
                            }
                        }
                    }
                    Some("resize") => {
                        let mode = v.get("mode").and_then(|x| x.as_str()).unwrap_or("");
                        let w = v.get("w").and_then(|x| x.as_u64()).map(|n| n as u16);
                        let h = v.get("h").and_then(|x| x.as_u64()).map(|n| n as u16);
                        if mode.starts_with("panel-") {
                            state.set_live_chat_dimensions(w, None, None);
                        } else {
                            state.set_live_chat_dimensions(None, w, h);
                        }
                    }
                    _ => {}
                }
            }
        }
    });

    // Global window-level Watch Page shortcut listener:
    // - `C` -> immediately focuses Live Chat input field ready to type!
    // - `L` -> toggles Live Chat On / Off!
    // - `Esc` while typing -> cancels & blurs input cleanly WITHOUT exiting Fullscreen!
    // - `T`, `F`, `M`, `Space`/`K`, `ArrowLeft`/`ArrowRight`, `S` (Skip Intro) work seamlessly!
    use_future(move || async move {
        let mut eval = document::eval(
            r#"
            (function() {
              if (window.__saveroWatchKeyHandler) {
                window.removeEventListener('keydown', window.__saveroWatchKeyHandler, true);
              }
              window.__saveroWatchKeyHandler = function(e) {
                var root = document.getElementById('cw-watch-root');
                if (!root) return;
                if (root.closest && root.closest('.is-hidden-keepalive')) return;
                var el = e.target;
                var tag = (el && el.tagName) ? el.tagName.toUpperCase() : '';
                var isTyping = (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || (el && el.isContentEditable));
                var k = e.key || '';
                if (isTyping) {
                  // Native typing + Ctrl+C/V stay 100% untouched! Only Esc safely blurs/cancels without leaving Fullscreen.
                  if (k === 'Escape') {
                    e.preventDefault();
                    e.stopPropagation();
                    try { el.blur(); } catch (_) {}
                    dioxus.send('EscapeInput');
                  }
                  return;
                }
                if (e.ctrlKey || e.metaKey || e.altKey) return;
                if (k === '[' || k === ']' || k === '\\' || k === 's' || k === 'S') {
                  e.preventDefault();
                  e.stopPropagation();
                  dioxus.send(k);
                  return;
                }
                if (k === 'c' || k === 'C' || k === 'l' || k === 'L'
                    || k === 't' || k === 'T' || k === 'f' || k === 'F' || k === 'm' || k === 'M'
                    || k === 'k' || k === 'K'
                    || k === ' ' || k === 'ArrowLeft' || k === 'ArrowRight' || k === 'Escape') {
                  if (!root.contains(el) || el === document.body || k === 'c' || k === 'C' || k === 'l' || k === 'L') {
                    e.preventDefault();
                    e.stopPropagation();
                    dioxus.send(k);
                  }
                }
              };
              window.addEventListener('keydown', window.__saveroWatchKeyHandler, true);
              setTimeout(function() {
                var root = document.getElementById('cw-watch-root');
                if (root) { try { root.focus({ preventScroll: true }); } catch (_) {} }
              }, 80);
            })();
            "#,
        );
        while let Ok(key) = eval.recv::<String>().await {
            if state.active_playback.peek().is_none() {
                break;
            }
            if !matches!(
                *state.active_tab.peek(),
                DesktopTab::Cinema | DesktopTab::Chat
            ) || *state.cinema_search_open.peek()
                || *state.cinema_discover_open.peek()
                || !state.cinema_entity_stack.peek().is_empty()
            {
                continue;
            }
            match key.as_str() {
                "c" | "C" => {
                    state.trigger_live_chat_compose(None);
                    wake_hud();
                }
                "l" | "L" => {
                    state.toggle_live_chat_enabled();
                    wake_hud();
                }
                "[" | "]" | "\\" => {
                    let has_sub = state.selected_sub_id.peek().is_some()
                        || !state.active_sub_cues.peek().is_empty()
                        || !state.cinema_captured_vtt_cues.peek().is_empty();
                    if !has_sub {
                        state.show_toast("Aktifkan subtitle dulu untuk atur timing");
                        continue;
                    }
                    if key == "\\" {
                        state.set_cinema_sub_offset(0.0);
                        state.cinema_sub_scale.set(1.0);
                        if state.selected_sub_id.peek().as_deref() == Some("__ai_synced_native__") {
                            state.selected_sub_id.set(None);
                            state.active_sub_cues.set(Vec::new());
                        }
                        state.cinema_auto_sync_status.set("Pas".to_owned());
                        state.show_toast(format_offset_toast_id(0.0));
                    } else {
                        if state.selected_sub_id.peek().is_none() {
                            let vtt = state.cinema_captured_vtt_cues.peek().clone();
                            if !vtt.is_empty() {
                                state.active_sub_cues.set(vtt);
                                state
                                    .selected_sub_id
                                    .set(Some("__ai_synced_native__".to_owned()));
                            }
                        }
                        // `[` delays subtitle (-0.25s = appears LATER); `]` advances subtitle (+0.25s = appears EARLIER)
                        let delta = if key == "[" { -0.25 } else { 0.25 };
                        let next_off =
                            (*state.cinema_sub_offset_sec.peek() + delta).clamp(-60.0, 60.0);
                        state.set_cinema_sub_offset(next_off);
                        state.cinema_ai_sync_busy.set(false);
                        state.cinema_ai_sync_queued.set(false);
                        state.cinema_ai_sync_pct.set(100);
                        state.cinema_auto_sync_locked.set(true);
                        state
                            .cinema_auto_sync_status
                            .set(format_offset_human_id(next_off));
                        state.show_toast(format_offset_toast_id(next_off));
                    }
                    wake_hud();
                }
                "EscapeInput" => {
                    state.cinema_live_chat_reply_target.set(None);
                    state.cinema_live_chat_quick_open.set(false);
                }
                "t" | "T" => {
                    state.toggle_cinema_theater_mode();
                    wake_hud();
                }
                "f" | "F" => {
                    let cur_fs = *state.cinema_fullscreen.peek();
                    state.set_cinema_fullscreen(!cur_fs);
                }
                "m" | "M" if *state.cinema_bridge_ready.peek() => {
                    state.cinema_toggle_mute();
                    wake_hud();
                }
                " " | "k" | "K" if *state.cinema_bridge_ready.peek() => {
                    toggle_play_with_fx();
                }
                "ArrowLeft" if *state.cinema_bridge_ready.peek() => {
                    fire_seek_back();
                }
                "ArrowRight" if *state.cinema_bridge_ready.peek() => {
                    fire_seek_fwd();
                }
                "s" | "S" if *state.cinema_bridge_ready.peek() => {
                    let cur = *state.cinema_current_sec.peek();
                    let dur = *state.cinema_duration_sec.peek();
                    let off = *state.cinema_sub_offset_sec.peek();
                    let skip_off = if off.abs() <= 4.5 { off } else { 0.0 };
                    let prompt_opt = state
                        .cinema_skip_segments
                        .peek()
                        .active_skip_prompt(cur, dur, skip_off);
                    if let Some(prompt) = prompt_opt
                        && state.cinema_execute_skip_prompt(&prompt, true)
                    {
                        wake_hud();
                    }
                }
                "Escape" => {
                    if *state.cinema_live_chat_quick_open.peek() {
                        state.cinema_live_chat_quick_open.set(false);
                        state.cinema_live_chat_reply_target.set(None);
                    } else if *state.cinema_fullscreen.peek() {
                        state.set_cinema_fullscreen(false);
                    }
                }
                _ => {}
            }
        }
    });

    let show_pause_card =
        bridge_ready && show_netflix_pause() && !any_popover && !binge_checkin_open();

    // Modular ShowThemeRegistry detection (Harry Potter HBO Series 224377 + all 8 HP movies!)
    let detected_show_theme = ShowThemeKind::detect(
        item.media_type,
        item.tmdb_id,
        watch_detail
            .as_ref()
            .map(|d| d.title.as_str())
            .unwrap_or(&item.title),
        watch_detail
            .as_ref()
            .and_then(|d| d.collection_name.as_deref()),
    );
    let hp_detected = detected_show_theme == Some(ShowThemeKind::HarryPotter);
    let hp_theme_active = hp_detected && prefs.show_theme_enabled;
    let active_prof = (state.profile)().unwrap_or(CoupleProfile::Savero);
    let active_hp_house = prefs.hogwarts_house_for(active_prof);
    let today_ymd = chrono::Local::now().format("%Y-%m-%d").to_string();

    rsx! {
    div {
        id: "cw-watch-root",
        class: if is_fullscreen { "cw-fullscreen-root" } else { "cw-page-scroll" },
        "data-show-theme": if hp_theme_active { "harry-potter" } else { "" },
        "data-hp-house": if hp_theme_active { active_hp_house.slug() } else { "" },
        tabindex: "0",
        onkeydown: move |ev| {
            if binge_checkin_open() {
                match ev.key() {
                    Key::Enter => {
                        ev.prevent_default();
                        binge_checkin_open.set(false);
                        state.cinema_consecutive_binge_eps.set(0);
                        state.set_cinema_paused(false);
                        wake_hud();
                        return;
                    }
                    Key::Character(ref c) if c == " " => {
                        ev.prevent_default();
                        binge_checkin_open.set(false);
                        state.cinema_consecutive_binge_eps.set(0);
                        state.set_cinema_paused(false);
                        wake_hud();
                        return;
                    }
                    Key::Escape => {
                        binge_checkin_open.set(false);
                        state.cinema_consecutive_binge_eps.set(0);
                        state.set_cinema_fullscreen(false);
                        state.active_playback.set(None);
                        return;
                    }
                    _ => return,
                }
            }
            match ev.key() {
                Key::Escape => {
                    if any_popover {
                        close_all_menus();
                    } else if lc_quick_open {
                        state.cinema_live_chat_quick_open.set(false);
                        state.cinema_live_chat_reply_target.set(None);
                    } else if is_fullscreen {
                        state.set_cinema_fullscreen(false);
                    }
                }
                Key::Character(ref c) if c == " " || c.eq_ignore_ascii_case("k") => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        toggle_play_with_fx();
                    }
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("s") => {
                    if bridge_ready {
                        let cur = *state.cinema_current_sec.peek();
                        let dur = *state.cinema_duration_sec.peek();
                        let off = *state.cinema_sub_offset_sec.peek();
                        let skip_off = if off.abs() <= 4.5 { off } else { 0.0 };
                        let prompt_opt = state
                            .cinema_skip_segments
                            .peek()
                            .active_skip_prompt(cur, dur, skip_off);
                        if let Some(prompt) = prompt_opt
                            && state.cinema_execute_skip_prompt(&prompt, true)
                        {
                            ev.prevent_default();
                            wake_hud();
                        }
                    }
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("n") => {
                    if let Some(next_ep) = next_ep_for_key.clone() {
                        ev.prevent_default();
                        state.cinema_consecutive_binge_eps.set(0);
                        state.open_cinema_player(next_ep, true);
                    }
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("f") => {
                    state.set_cinema_fullscreen(!is_fullscreen);
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("t") => {
                    ev.prevent_default();
                    state.toggle_cinema_theater_mode();
                    wake_hud();
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("m") => {
                    if bridge_ready && pro_hud_active {
                        state.cinema_toggle_mute();
                        wake_hud();
                    }
                }
                Key::ArrowLeft => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        fire_seek_back();
                    }
                }
                Key::ArrowRight => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        fire_seek_fwd();
                    }
                }
                Key::ArrowUp => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        state.cinema_set_volume((state.cinema_volume)() + 0.1);
                        wake_hud();
                    }
                }
                Key::ArrowDown => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        state.cinema_set_volume((state.cinema_volume)() - 0.1);
                        wake_hud();
                    }
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("c") => {
                    ev.prevent_default();
                    state.trigger_live_chat_compose(None);
                    wake_hud();
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("l") => {
                    ev.prevent_default();
                    state.toggle_live_chat_enabled();
                    wake_hud();
                }
                _ => {}
            }
        },

        // Pure-CSS Radial Cinema Aura behind 16:9 stage (ZERO filter:blur shader -> preserves Hardware MPO!)
        if !is_fullscreen {
            div { class: "cw-ambient-glow" }
            // Gentle Great Hall Candlelight Motes (ONLY outside fullscreen -> 100% GPU reserved in fullscreen!)
            if hp_theme_active {
                div { class: "hp-ambient-motes",
                    for mi in 0..10 {
                        span { key: "hpm-{mi}", class: "hp-mote hp-mote-{mi}" }
                    }
                }
            }
            // Bespoke Hogwarts Dorms Selector Strip (Classic Great Hall + 4 Book-Canon Houses)
            if hp_theme_active {
                div { class: "hp-dorm-bar-wrap",
                    div { class: "hp-dorm-bar",
                        div { class: "hp-dorm-identity",
                            HogwartsCrestSvg { house: active_hp_house, size: 20 }
                            div { class: "hp-dorm-copy",
                                span { class: "hp-dorm-kicker", "{active_hp_house.dorm_location()}" }
                                span { class: "hp-dorm-motto", "{active_hp_house.motto_id()}" }
                            }
                        }
                        div { class: "hp-dorm-pills",
                            for house in HogwartsHouse::ALL {
                                {
                                    let is_cur_h = house == active_hp_house;
                                    rsx! {
                                        button {
                                            key: "hph-{house.slug()}",
                                            class: if is_cur_h {
                                                format!("hp-dorm-pill is-{} active", house.slug())
                                            } else {
                                                format!("hp-dorm-pill is-{}", house.slug())
                                            },
                                            title: "{house.dorm_location()} — {house.motto_id()}",
                                            onclick: move |_| {
                                                let mut next_p = (state.prefs)();
                                                next_p.set_hogwarts_house_for(active_prof, house);
                                                state.save_prefs(next_p);
                                                state.show_toast(format!(
                                                    "Asrama {}: {}",
                                                    active_prof.as_str(),
                                                    house.dorm_location()
                                                ));
                                            },
                                            HogwartsCrestSvg { house, size: 14 }
                                            span { "{house.label()}" }
                                        }
                                    }
                                }
                            }
                            button {
                                class: "hp-theme-toggle-btn",
                                title: "Nonaktifkan Tema Harry Potter",
                                onclick: move |_| {
                                    let mut next_p = (state.prefs)();
                                    next_p.show_theme_enabled = false;
                                    state.save_prefs(next_p);
                                    state.show_toast("Tema Hogwarts dimatikan");
                                },
                                SvgIcon { path: ICON_WAND, size: 13 }
                            }
                        }
                    }
                }
            }
        }

        // 1. Cinema Video Stage (Zero-Remount Flex Split in Fullscreen so 0% of the movie is cropped!)
        //    - True OS Fullscreen (`f`): edge-to-edge OR clean side-by-side split when Right/Left Live Chat is active
        //    - Theater / Bioskop Mode (`t`): YouTube-style centered 16:9 cinema stage
        //    - Default Windowed Laman Player: flexible 2-column (Right/Top/Corner) or Left-docked 3-column workspace
        div {
            class: if is_fullscreen {
                if lc_enabled && lc_anchor == LiveChatAnchor::Right {
                    "cw-fs-stage is-fs-split-right"
                } else if lc_enabled && lc_anchor == LiveChatAnchor::Left {
                    "cw-fs-stage is-fs-split-left"
                } else {
                    "cw-fs-stage"
                }
            } else if is_theater {
                "cw-container cw-theater-grid"
            } else if lc_enabled && lc_anchor == LiveChatAnchor::Left {
                "cw-container cw-workspace-grid is-lc-left"
            } else {
                "cw-container cw-workspace-grid"
            },
            style: format!("--lc-panel-w:{}px;", prefs.live_chat_panel_width_px.clamp(250, 440)),
            div { class: if is_fullscreen { "cw-fs-video-col" } else if is_theater { "cw-theater-stage-wrap" } else { "cw-main-col" },
                div {
                    class: if is_fullscreen {
                        if hud_shown { "cw-player-box fullscreen hud-visible" } else { "cw-player-box fullscreen hud-hidden" }
                    } else if is_theater {
                        if hud_shown { "cw-player-box theater hud-visible" } else { "cw-player-box theater hud-hidden" }
                    } else if hud_shown {
                        "cw-player-box hud-visible"
                    } else {
                        "cw-player-box hud-hidden"
                    },
                    onmousemove: move |_| wake_hud(),
                    onmouseleave: move |_| {
                        if !is_paused && !any_popover && !lc_quick_open {
                            hud_visible.set(false);
                        }
                    },

                // Double-Buffered Dual-Slot Streaming Stage (Slot 0 & Slot 1):
                // - Active slot plays current episode (`opacity: 1; z-index: 2`)
                // - Inactive slot silently pre-buffers & holds Episode N+1 paused+muted at t=0 (`opacity: 0; z-index: 1`)
                // - On swap, keys stay IDENTICAL so ZERO iframe remount occurs -> pure 320ms GPU crossfade!
                for slot_idx in [0u8, 1u8] {
                    {
                        let slot_spec: Option<(String, &'static str, &'static str)> = if slot_idx == active_slot {
                            Some((
                                embed_url.clone(),
                                "cinema-player-iframe nf-player-iframe is-active-slot",
                                if slot_idx == 0 { "savero-active-0" } else { "savero-active-1" },
                            ))
                        } else if let Some((out_s, ref out_u)) = outgoing_embed_slot
                            && out_s == slot_idx
                        {
                            Some((
                                out_u.clone(),
                                "cinema-player-iframe nf-player-iframe is-fading-out",
                                if slot_idx == 0 { "savero-preload-0" } else { "savero-preload-1" },
                            ))
                        } else if let Some(ref pre_u) = preload_embed_url {
                            Some((
                                pre_u.clone(),
                                "cinema-player-iframe nf-player-iframe is-preload-slot",
                                if slot_idx == 0 { "savero-preload-0" } else { "savero-preload-1" },
                            ))
                        } else {
                            None
                        };
                        rsx! {
                            if let Some((slot_url, slot_cls, slot_name)) = slot_spec {
                                iframe {
                                    key: "cinema-slot-{slot_idx}-{slot_url}",
                                    id: "savero-cinema-slot-{slot_idx}",
                                    name: "{slot_name}",
                                    class: "{slot_cls}",
                                    src: "{slot_url}",
                                    allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                                    allowfullscreen: true,
                                }
                            }
                        }
                    }
                }

                // Unified Animated Loading Progress Curtain (z-index: 32 -> sleek horizontal loading bar +
                // live percentage readout while auto-loading; NEVER shows a misleading Play icon unless
                // browser autoplay is genuinely blocked!)
                if !curtain_dismissed() && !native_chrome && !provider_blocked {
                    {
                        let mode_cls = if is_fullscreen {
                            "mode-fullscreen"
                        } else if is_theater {
                            "mode-theater"
                        } else {
                            "mode-normal"
                        };
                        let resume_waiting_sec =
                            pending_resume_target.filter(|s| *s > 2.0);
                        let curtain_ready_to_dissolve =
                            frame_ready && resume_waiting_sec.is_none();
                        let curtain_cls = if curtain_ready_to_dissolve {
                            format!("pro-loading-curtain {mode_cls} curtain-dissolve")
                        } else {
                            format!("pro-loading-curtain {mode_cls}")
                        };
                        let pct = if curtain_ready_to_dissolve {
                            100
                        } else if frame_ready && resume_waiting_sec.is_some() {
                            96
                        } else {
                            load_pct()
                        };
                        let stage_copy = if curtain_ready_to_dissolve {
                            "Siap diputar".to_owned()
                        } else if let Some(r_sec) = resume_waiting_sec
                            && (frame_ready || bridge_ready)
                        {
                            format!(
                                "Melanjutkan di {} ({})…",
                                format_mm_ss(r_sec),
                                provider.display_name()
                            )
                        } else if needs_user_play {
                            "Autoplay diblokir, klik tombol di bawah".to_owned()
                        } else if pct >= 86 {
                            format!("Menyiapkan frame pertama ({})", provider.display_name())
                        } else if bridge_ready || pct >= 55 {
                            format!("Memuat aliran video ({})", provider.display_name())
                        } else {
                            format!("Menghubungkan ke {}…", provider.display_name())
                        };
                        let ep_curtain_label = if item.media_type != CinemaMediaType::Movie {
                            let s_num = item.season.max(1);
                            let e_num = item.episode.max(1);
                            match active_ep_obj
                                .as_ref()
                                .map(|e| e.name.trim())
                                .filter(|n| !n.is_empty())
                            {
                                Some(ep_n) => Some(format!("S{s_num} E{e_num}  {ep_n}")),
                                None => Some(format!("Season {s_num}  Episode {e_num}")),
                            }
                        } else {
                            None
                        };
                        rsx! {
                            div { class: "{curtain_cls}",
                                if let Some(ref bg) = player_clean_backdrop {
                                    img { class: "pro-loading-bg", src: "{bg}", alt: "" }
                                }
                                div { class: "pro-loading-veil" }
                                div { class: "pro-loading-center",
                                    if hp_theme_active {
                                        div { class: "pro-curtain-hp-crest",
                                            HogwartsCrestSvg { house: active_hp_house, size: 30 }
                                        }
                                    }
                                    if let Some(logo) = &pause_logo {
                                        img { class: "pro-curtain-logo", src: "{logo}", alt: "{item.title}" }
                                    } else {
                                        span { class: "pro-loading-title truncate", "{item.title}" }
                                    }
                                    if let Some(ref ep_lbl) = ep_curtain_label {
                                        span { class: "pro-curtain-ep-eyebrow truncate", "{ep_lbl}" }
                                    }
                                    div { class: "pro-curtain-progress-wrap",
                                        div { class: "pro-curtain-progress-track",
                                            div {
                                                class: "pro-curtain-progress-fill",
                                                style: "width:{pct}%;",
                                            }
                                        }
                                        div { class: "pro-curtain-progress-meta tnum",
                                            span { class: "pro-loading-sub", "{stage_copy}" }
                                            span { class: "pro-curtain-pct", "{pct}%" }
                                        }
                                    }
                                    if needs_user_play && !frame_ready {
                                        button {
                                            class: "pro-loading-manual-btn",
                                            title: "Mulai Putar Manual",
                                            onclick: move |ev| {
                                                ev.stop_propagation();
                                                state.cinema_trigger_play();
                                            },
                                            SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                            span { "Klik untuk Mulai Putar" }
                                        }
                                    }
                                    if loading_elapsed_slow() {
                                        if let Some(alt) = fastest_alt {
                                            button {
                                                class: "pro-loading-switch-btn",
                                                onclick: move |ev| {
                                                    ev.stop_propagation();
                                                    state.switch_cinema_provider(alt.provider, true);
                                                    loading_elapsed_slow.set(false);
                                                },
                                                SvgIcon { path: ICON_FAST_FORWARD, size: 13 }
                                                span { "Ganti ke {alt.provider.display_name()}" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Provider error / CAPTCHA recovery chip (when provider frame itself requires attention)
                if provider_blocked {
                    if let Some(alt) = fastest_alt {
                        div { class: "cw-stall-pill anim-enter",
                            span { "Server {provider.display_name()} butuh verifikasi atau gangguan" }
                            button {
                                class: "btn-primary",
                                style: "height:26px;padding:0 10px;font-size:11px;border-radius:999px;",
                                onclick: move |_| {
                                    state.switch_cinema_provider(alt.provider, true);
                                },
                                "Pindah ke {alt.provider.display_name()}"
                            }
                        }
                    }
                }

                // Pro Interactive Click / Double-Click Gesture Layer (active once video is playing)
                if bridge_ready && pro_hud_active && !binge_checkin_open() {
                    div {
                        class: "pro-stage-hit",
                        onclick: move |_| {
                            if any_popover {
                                close_all_menus();
                                return;
                            }
                            let seq = click_seq().wrapping_add(1);
                            click_seq.set(seq);
                            spawn(async move {
                                tokio::time::sleep(std::time::Duration::from_millis(195)).await;
                                if click_seq.try_read().is_ok_and(|g| *g == seq) {
                                    toggle_play_with_fx();
                                }
                            });
                        },
                        // Left 32%: Double-click -10s with Curved Grey Ripple Arc Flash
                        div {
                            class: "pro-hit-zone left",
                            ondoubleclick: move |ev| {
                                ev.stop_propagation();
                                click_seq.set(click_seq().wrapping_add(1));
                                fire_seek_back();
                            },
                        }
                        // Center 36%: Double-click True OS Fullscreen
                        div {
                            class: "pro-hit-zone center",
                            ondoubleclick: move |ev| {
                                ev.stop_propagation();
                                click_seq.set(click_seq().wrapping_add(1));
                                state.set_cinema_fullscreen(!is_fullscreen);
                            },
                        }
                        // Right 32%: Double-click +10s with Curved Grey Ripple Arc Flash
                        div {
                            class: "pro-hit-zone right",
                            ondoubleclick: move |ev| {
                                ev.stop_propagation();
                                click_seq.set(click_seq().wrapping_add(1));
                                fire_seek_fwd();
                            },
                        }
                    }
                }

                // Curved Translucent Grey Seek Ripple Arcs (-10s Left / +10s Right, YouTube × Netflix style!)
                if ripple_left_tok() > 0 {
                    div {
                        key: "rip-l-{ripple_left_tok()}",
                        class: "pro-seek-ripple left",
                        div { class: "pro-seek-chevrons",
                            span { class: "pro-chev c3", "‹" }
                            span { class: "pro-chev c2", "‹" }
                            span { class: "pro-chev c1", "‹" }
                        }
                        span { class: "pro-seek-label tnum", "-10 dtk" }
                    }
                }
                if ripple_right_tok() > 0 {
                    div {
                        key: "rip-r-{ripple_right_tok()}",
                        class: "pro-seek-ripple right",
                        div { class: "pro-seek-chevrons",
                            span { class: "pro-chev c1", "›" }
                            span { class: "pro-chev c2", "›" }
                            span { class: "pro-chev c3", "›" }
                        }
                        span { class: "pro-seek-label tnum", "+10 dtk" }
                    }
                }

                // Center Tactile Morphing Play/Pause Burst Ring
                if center_burst_tok() > 0 {
                    div {
                        key: "burst-{center_burst_tok()}",
                        class: "pro-center-burst",
                        MorphPlayPauseSvg { is_playing: center_burst_playing(), size: 28 }
                    }
                }

                // Isolated Frameless Upper Safe-Band Floating Danmaku (Top Anchor — Bilibili Kinematic Anti-Overlap)
                CinemaDanmakuOverlay { show_pause_card, hp_theme_active, is_fullscreen }

                // Isolated Frameless Transparent Instagram/TikTok Corner Live Chat Overlay (BottomRight / BottomLeft)
                if !show_pause_card && lc_enabled && lc_anchor.is_corner_overlay() {
                    CinemaLiveChatCornerOverlay {
                        anchor: lc_anchor,
                        hud_shown,
                        is_playing: !is_paused,
                    }
                }

                // Quick `C` Live Chat Input Overlay (auto-focuses on `C`, sends & closes cleanly on `Enter`!)
                if lc_quick_open {
                    CinemaLiveChatQuickBar {}
                }

                // Isolated Authentic Netflix-Styled Subtitle Overlay
                CinemaExternalSubtitleOverlay { show_pause_card, hud_shown }

                // Weapon #1: Accurate Skip Intro / Recap / Preview Floating Pill (TheIntroDB v4 + AniSkip)
                if bridge_ready
                    && pro_hud_active
                    && !show_pause_card
                    && !any_popover
                    && !binge_checkin_open()
                {
                    CinemaSkipIntroOverlay { hud_shown }
                }

                // Weapon #1 & #3: Accurate Post-Play Credits Shrink + 5-Second Auto-Next Countdown
                if bridge_ready && pro_hud_active && !any_popover && !binge_checkin_open() {
                    CinemaPostPlayOverlay {
                        current_item: item.clone(),
                        active_ep: active_ep_obj.clone(),
                        next_ep: next_ep_for_post,
                        next_ep_meta,
                        skipped_fillers: next_ep_skipped_fillers,
                        related_first: watch_related.first().cloned(),
                        hud_shown,
                    }
                }

                // Weapon #3: Couple Binge Check-In Prompt ("Masih lanjut nonton berdua?")
                if binge_checkin_open() {
                    div {
                        class: "nf-checkin-overlay anim-enter",
                        onclick: move |ev| ev.stop_propagation(),
                        div { class: "nf-checkin-card",
                            div { class: "nf-checkin-avatars",
                                img {
                                    src: state.chibi_url(CoupleProfile::Savero, &(state.my_mood)()),
                                    alt: "Savero",
                                }
                                img {
                                    src: state.chibi_url(CoupleProfile::Soffie, "bahagia"),
                                    alt: "Soffie",
                                }
                            }
                            h2 { class: "nf-checkin-title", "Masih lanjut nonton berdua?" }
                            p { class: "nf-checkin-sub",
                                "Kalian sudah marathon 3 episode beruntun: {item.title}"
                            }
                            div { class: "nf-checkin-actions",
                                button {
                                    class: "atv-btn-white",
                                    style: "height:38px;padding:0 20px;font-size:13px;",
                                    onclick: move |_| {
                                        binge_checkin_open.set(false);
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.set_cinema_paused(false);
                                        wake_hud();
                                    },
                                    SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                    "Lanjut Nonton"
                                }
                                button {
                                    class: "atv-btn-glass",
                                    style: "height:38px;padding:0 18px;font-size:13px;",
                                    onclick: move |_| {
                                        binge_checkin_open.set(false);
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.set_cinema_fullscreen(false);
                                        state.active_playback.set(None);
                                    },
                                    "Istirahat Dulu"
                                }
                            }
                        }
                    }
                }

                // Cinematic Netflix Pause Screen Overlay (stays above bottom HUD bar so scrubber stays clickable!)
                if show_pause_card {
                    div {
                        class: "nf-pause-overlay anim-enter",
                        onclick: move |_| {
                            show_netflix_pause.set(false);
                            state.set_cinema_paused(false);
                            fire_center_burst(true);
                            wake_hud();
                        },
                        div { class: "nf-pause-left",
                            if hp_theme_active {
                                span { class: "nf-pause-hp-badge",
                                    HogwartsCrestSvg { house: active_hp_house, size: 15 }
                                    span { "{active_hp_house.dorm_location()}" }
                                }
                            } else {
                                span { class: "nf-pause-kicker", "Kamu sedang menonton" }
                            }
                            if let Some(logo) = &pause_logo {
                                img { class: "nf-pause-logo", src: "{logo}", alt: "{item.title}" }
                            } else {
                                h2 { class: "nf-pause-title", "{item.title}" }
                            }
                            CinemaPauseEpisodeSegmentMeta {
                                badge_text: badge_text.clone(),
                                active_ep: active_ep_obj.clone(),
                                fallback_synopsis: pause_synopsis.clone(),
                            }
                            div { style: "display:flex;align-items:center;gap:12px;margin-top:8px;",
                                span { class: "atv-btn-white", style: "height:36px;padding:0 18px;font-size:13px;",
                                    SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                    "Lanjutkan Menonton"
                                }
                                span { style: "font-size:12px;color:rgba(255,255,255,0.62);",
                                    "Dijeda, tekan Spasi untuk lanjut"
                                }
                            }
                        }
                        if hp_theme_active {
                            div { class: "nf-pause-hp-watermark",
                                HogwartsCrestSvg { house: active_hp_house, size: 96 }
                            }
                        }
                    }
                }

                // Auto-Hiding Top Gradient Header Inside Player Stage (Windowed, Theater & Fullscreen):
                // Far top-right corner holds `Nonton Bareng` + `Server Switcher` icon button (zero duplicate!)
                {
                    let server_num = EmbedProviderId::ALL
                        .iter()
                        .position(|&p| p == provider)
                        .map_or(1, |i| i + 1);
                    let top_cls = match (is_fullscreen, hud_shown) {
                        (true, true) => "pro-hud-top",
                        (true, false) => "pro-hud-top hud-idle",
                        (false, true) => "pro-hud-top is-windowed",
                        (false, false) => "pro-hud-top is-windowed hud-idle",
                    };
                    rsx! {
                        div {
                            class: "{top_cls}",
                            onclick: move |ev| ev.stop_propagation(),
                            if is_fullscreen {
                                div { class: "pro-top-left",
                                    button {
                                        class: "pro-top-back",
                                        title: "Keluar Layar Penuh (Esc)",
                                        onclick: move |_| {
                                            state.cinema_live_chat_quick_open.set(false);
                                            state.set_cinema_fullscreen(false);
                                        },
                                        SvgIcon { path: ICON_BACK, size: 18 }
                                    }
                                    div { style: "min-width:0;display:flex;flex-direction:column;gap:2px;",
                                        span { class: "truncate", style: "font-size:14px;font-weight:600;color:#FFFFFF;text-shadow:0 1px 6px rgba(0,0,0,0.65);",
                                            "{item.title}"
                                        }
                                        div { class: "pro-top-sub truncate tnum",
                                            span { "{badge_text}" }
                                            if let Some(ep) = &active_ep_obj {
                                                span { "{ep.name}" }
                                            }
                                        }
                                    }
                                }
                            } else {
                                div { class: "pro-top-left" }
                            }

                            div { class: "pro-top-right",
                                if hp_theme_active && is_fullscreen {
                                    button {
                                        class: "pro-top-pill hp-fs-dorm-pill",
                                        title: "Ganti Asrama Hogwarts",
                                        onclick: move |_| {
                                            let idx = HogwartsHouse::ALL
                                                .iter()
                                                .position(|h| *h == active_hp_house)
                                                .unwrap_or(0);
                                            let next_h = HogwartsHouse::ALL[(idx + 1) % HogwartsHouse::ALL.len()];
                                            let mut next_p = (state.prefs)();
                                            next_p.set_hogwarts_house_for(active_prof, next_h);
                                            state.save_prefs(next_p);
                                        },
                                        HogwartsCrestSvg { house: active_hp_house, size: 14 }
                                        span { "{active_hp_house.label()}" }
                                    }
                                }
                                button {
                                    class: if show_watch_party_menu() {
                                        "pro-top-pill active"
                                    } else if is_together {
                                        "pro-top-pill is-live"
                                    } else {
                                        "pro-top-pill"
                                    },
                                    title: "Nonton Bareng",
                                    onclick: move |_| {
                                        let next = !show_watch_party_menu();
                                        close_all_menus();
                                        show_watch_party_menu.set(next);
                                        wake_hud();
                                    },
                                    SvgIcon { path: ICON_USERS, size: 14 }
                                    span { if is_together { "Bareng Aktif" } else { "Nonton Bareng" } }
                                }
                                button {
                                    class: if show_server_menu() {
                                        "pro-top-icon-btn active"
                                    } else {
                                        "pro-top-icon-btn"
                                    },
                                    title: "Ganti Server ({provider.display_name()})",
                                    "aria-label": "Ganti Server",
                                    onclick: move |_| {
                                        let next = !show_server_menu();
                                        close_all_menus();
                                        show_server_menu.set(next);
                                        wake_hud();
                                    },
                                    SvgIcon { path: crate::icons::ICON_SERVER_NODES, size: 15 }
                                    span { class: "pro-srv-badge tnum", "{server_num}" }
                                }
                            }
                        }
                    }
                }

                // Top-Right Anchored Popovers (Server Switcher & Watch Party)
                if show_server_menu() {
                    CinemaServerSwitcherPopover {
                        item: item.clone(),
                        paired_stitched_cues,
                        on_close: move |()| show_server_menu.set(false),
                    }
                }
                if show_watch_party_menu() {
                    div { class: "pro-top-pop-anchor",
                        CinemaWatchPartyPopover {
                            on_close: move |()| show_watch_party_menu.set(false),
                        }
                    }
                }

                // Click-outside catcher when any Pro popover is open
                if any_popover {
                    div {
                        class: "pro-pop-backdrop",
                        onclick: move |_| close_all_menus(),
                    }
                }

                // Smart Buffering-Aware Watch Party Pill (z-index: 28, suppresses stall chip while waiting on partner)
                CinemaWatchPartyBufferingPill { is_fullscreen }

                // Centered Mid-Playback Buffering Ring + Delayed Below-Center Fast-Switch Chip
                // (never collides with top-right "Nonton Bareng" or server button!)
                if frame_ready && is_buffering && !is_paused && !partner_buffering_now {
                    div { class: "pro-center-buffer-wrap",
                        div { class: "pro-center-buffer-ring",
                            svg {
                                class: "pro-center-buffer-svg",
                                width: "36",
                                height: "36",
                                view_box: "0 0 36 36",
                                fill: "none",
                                circle {
                                    cx: "18",
                                    cy: "18",
                                    r: "14",
                                    stroke: "rgba(255, 255, 255, 0.16)",
                                    stroke_width: "2.8",
                                }
                                path {
                                    d: "M18 4 A14 14 0 0 1 32 18",
                                    stroke: "#FFFFFF",
                                    stroke_width: "2.8",
                                    stroke_linecap: "round",
                                }
                            }
                        }
                        if let Some(alt) = fastest_alt {
                            button {
                                class: "pro-center-slow-switch",
                                r#type: "button",
                                onclick: move |ev| {
                                    ev.stop_propagation();
                                    state.switch_cinema_provider(alt.provider, true);
                                },
                                span { class: "pro-center-slow-label", "Server melambat" }
                                span { class: "pro-center-slow-cta", "Pindah ke {alt.provider.display_name()}" }
                            }
                        }
                    }
                }

                // Live Animated Floating Emoji Reactions Layer
                if !floating_reactions.is_empty() {
                    div { class: "cw-float-reactions",
                        for (rid, emoji) in floating_reactions.iter() {
                            span { key: "fr-{rid}", class: "cw-float-emoji", "{emoji}" }
                        }
                    }
                }

                // =================================================================
                // PRO YOUTUBE-GRADIENT + GRAVI-SPRING BOTTOM PLAYER HUD
                // Crisp 18px-19px Windows-DPI icons, luminance gradient scrubber,
                // hover-expanding volume slider, speed/sub/server popovers!
                // =================================================================
                if pro_hud_active && (frame_ready || bridge_ready) {
                    div {
                        class: if hud_shown || ai_sync_active || ai_sync_done_banner {
                            "pro-hud-bottom"
                        } else {
                            "pro-hud-bottom hud-idle"
                        },
                        onclick: move |ev| ev.stop_propagation(),

                        // Unified Single Popover Slot (zero backdrop-filter -> preserves Hardware MPO!)
                        if show_episodes_menu() && item.media_type != CinemaMediaType::Movie {
                            {
                                let tid_ep_pop = item.tmdb_id;
                                rsx! {
                                    CinemaNetflixEpisodesPopover {
                                        item: item.clone(),
                                        seasons_list: seasons_list.clone(),
                                        episodes: watch_episodes.clone(),
                                        watch_season,
                                        filler_data: watch_filler_data.clone(),
                                        hide_filler: hide_filler_watch,
                                        on_select_season: move |s_num: i32| {
                                            state.cinema_watch_season.set(s_num);
                                            let cur_grp = active_ep_group_id();
                                            let is_paired_now = cur_grp == "__paired_auto__"
                                                || tid_ep_pop.is_some_and(|t| *paired_mode_tid.peek() == t);
                                            if is_paired_now {
                                                if let Some((_, _, geps)) =
                                                    paired_raw_seasons()
                                                        .iter()
                                                        .find(|(sn, _, _)| *sn == s_num)
                                                {
                                                    state.cinema_watch_episodes.set(pair_episodes_two_in_one(geps));
                                                    return;
                                                }
                                                if let Some(tid) = tid_ep_pop {
                                                    let tmdb = (state.tmdb)();
                                                    spawn(async move {
                                                        if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                            state.cinema_watch_episodes.set(pair_episodes_two_in_one(&eps));
                                                        }
                                                    });
                                                }
                                                return;
                                            }
                                            if !cur_grp.is_empty()
                                                && let Some((_, _, geps)) =
                                                    active_ep_group_seasons()
                                                        .iter()
                                                        .find(|(sn, _, _)| *sn == s_num)
                                            {
                                                state.cinema_watch_episodes.set(geps.clone());
                                                return;
                                            }
                                            if let Some(tid) = tid_ep_pop {
                                                let tmdb = (state.tmdb)();
                                                spawn(async move {
                                                    if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                        state.cinema_watch_episodes.set(eps);
                                                    }
                                                });
                                            }
                                        },
                                        on_close: move |()| show_episodes_menu.set(false),
                                    }
                                }
                            }
                        }

                        if show_sub_menu() {
                            CinemaMultiColSubtitlePicker {
                                initial_tab: sub_menu_tab(),
                                user_disabled_sub,
                                paired_stitched_cues,
                                sub_source_filter,
                                on_select_external: move |tr: savero_core::subtitles::CinemaExternalSubtitleTrack| {
                                    user_disabled_sub.set(false);
                                    let tmdb = (state.tmdb)();
                                    let id_c = tr.id.clone();
                                    let url_c = tr.url.clone();
                                    let lbl_c = tr.label.clone();
                                    let src_kind = tr.source.clone();
                                    let cached_stitched =
                                        paired_stitched_cues.peek().get(&id_c).cloned();
                                    state.cinema_select_native_sub(-1, "Off");
                                    state.cinema_set_auto_sync_mode(true, true);
                                    state.cinema_restart_auto_sync(true);
                                    if let Some(cues) = cached_stitched {
                                        state.selected_sub_id.set(Some(id_c));
                                        state.active_sub_cues.set(cues);
                                        state.show_toast(format!("Subtitle: {lbl_c}"));
                                        return;
                                    }
                                    if url_c.is_empty() {
                                        return;
                                    }
                                    state.show_toast(format!("Memuat {lbl_c}..."));
                                    spawn(async move {
                                        let parsed = tmdb.download_subtitle_cues(&url_c).await;
                                        if parsed.is_empty() {
                                            state.cinema_ai_sync_queued.set(false);
                                            state.cinema_ai_sync_pct.set(0);
                                            state.cinema_auto_sync_status.set(String::new());
                                            state.show_toast("Gagal memuat file subtitle");
                                            return;
                                        }
                                        let prov_now = *state.active_provider.peek();
                                        state.cinema_raw_sub_cues.set(parsed.clone());
                                        if let Some(cur_pb) = state.active_playback.peek().clone() {
                                            let pw_key = AppState::piecewise_sync_cache_key(
                                                &cur_pb, prov_now, &parsed,
                                            );
                                            if let Some(cached_pw) =
                                                savero_backend::storage::load_piecewise_sub_sync(
                                                    &pw_key,
                                                )
                                            {
                                                if cached_pw.len() >= 2 {
                                                    let baked =
                                                        bake_piecewise_subtitles(&parsed, &cached_pw);
                                                    let seg_n = cached_pw.len();
                                                    state.selected_sub_id.set(Some(id_c));
                                                    state.active_sub_cues.set(baked);
                                                    state.cinema_sub_offset_sec.set(0.0);
                                                    state.cinema_sub_scale.set(1.0);
                                                    state.cinema_ai_sync_queued.set(false);
                                                    state.cinema_auto_sync_locked.set(true);
                                                    state.cinema_ai_sync_pct.set(100);
                                                    state
                                                        .cinema_auto_sync_status
                                                        .set(format!("Sinkron {seg_n} Bagian"));
                                                    return;
                                                } else if let Some(seg0) = cached_pw.first() {
                                                    state.selected_sub_id.set(Some(id_c));
                                                    state.active_sub_cues.set(parsed);
                                                    state.cinema_sub_offset_sec.set(seg0.offset_sec);
                                                    state.cinema_sub_scale.set(seg0.scale);
                                                    state.cinema_ai_sync_queued.set(false);
                                                    state.cinema_auto_sync_locked.set(true);
                                                    state.cinema_ai_sync_pct.set(100);
                                                    state
                                                        .cinema_auto_sync_status
                                                        .set("Sinkron".to_owned());
                                                    return;
                                                }
                                            }
                                        }
                                        let locked_ref = state
                                            .cinema_last_locked_cues
                                            .peek()
                                            .clone()
                                            .filter(|(p, c)| *p == prov_now && !c.is_empty());
                                        let vtt_ref = (state.cinema_captured_vtt_cues)();
                                        let vtt_is_wyzie = state
                                            .cinema_captured_vtt_url
                                            .peek()
                                            .as_deref()
                                            .is_some_and(|u| u.to_ascii_lowercase().contains("/wyzie/"));
                                        let is_episodic = state
                                            .active_playback
                                            .peek()
                                            .as_ref()
                                            .is_some_and(|p| p.media_type != CinemaMediaType::Movie);
                                        let prev_off = *state.cinema_sub_offset_sec.peek();
                                        let prev_scale = *state.cinema_sub_scale.peek();
                                        if let Some((_, ref_cues)) = locked_ref
                                            && let Some(pw_delta) =
                                                auto_sync_piecewise_timelines(&parsed, &ref_cues)
                                            && pw_delta.confidence >= 0.72
                                        {
                                            if pw_delta.is_piecewise {
                                                let baked = bake_piecewise_subtitles(
                                                    &parsed,
                                                    &pw_delta.segments,
                                                );
                                                if let Some(cur_pb) =
                                                    state.active_playback.peek().clone()
                                                {
                                                    let pw_key = AppState::piecewise_sync_cache_key(
                                                        &cur_pb, prov_now, &parsed,
                                                    );
                                                    savero_backend::storage::save_piecewise_sub_sync(
                                                        &pw_key,
                                                        &pw_delta.segments,
                                                    );
                                                }
                                                let seg_n = pw_delta.segments.len();
                                                state.selected_sub_id.set(Some(id_c));
                                                state.active_sub_cues.set(baked);
                                                state.cinema_sub_offset_sec.set(0.0);
                                                state.cinema_sub_scale.set(1.0);
                                                state.cinema_ai_sync_queued.set(false);
                                                state.cinema_auto_sync_locked.set(true);
                                                state.cinema_ai_sync_pct.set(100);
                                                state
                                                    .cinema_auto_sync_status
                                                    .set(format!("Auto {seg_n} Bagian"));
                                            } else if let Some(seg0) = pw_delta.segments.first() {
                                                let combined_off = prev_off + seg0.offset_sec;
                                                let combined_scale =
                                                    (prev_scale * seg0.scale).clamp(0.9, 1.1);
                                                state.selected_sub_id.set(Some(id_c));
                                                state.active_sub_cues.set(parsed);
                                                state.save_verified_sub_offset_with_origin(
                                                    combined_off,
                                                    combined_scale,
                                                    "alass",
                                                );
                                                state.cinema_ai_sync_queued.set(false);
                                                state.cinema_auto_sync_locked.set(true);
                                                state.cinema_ai_sync_pct.set(100);
                                                state.cinema_auto_sync_status.set(format!(
                                                    "Auto Varian ({combined_off:+.2}s)"
                                                ));
                                            }
                                        } else if let Some(pw_res) =
                                            auto_sync_piecewise_timelines(&parsed, &vtt_ref)
                                            && pw_res.confidence >= 0.72
                                            && (pw_res.is_piecewise || !(vtt_is_wyzie && is_episodic))
                                        {
                                            if pw_res.is_piecewise {
                                                let baked = bake_piecewise_subtitles(
                                                    &parsed,
                                                    &pw_res.segments,
                                                );
                                                if let Some(cur_pb) =
                                                    state.active_playback.peek().clone()
                                                {
                                                    let pw_key = AppState::piecewise_sync_cache_key(
                                                        &cur_pb, prov_now, &parsed,
                                                    );
                                                    savero_backend::storage::save_piecewise_sub_sync(
                                                        &pw_key,
                                                        &pw_res.segments,
                                                    );
                                                }
                                                let seg_n = pw_res.segments.len();
                                                state.selected_sub_id.set(Some(id_c));
                                                state.active_sub_cues.set(baked);
                                                state.cinema_sub_offset_sec.set(0.0);
                                                state.cinema_sub_scale.set(1.0);
                                                state.cinema_ai_sync_queued.set(false);
                                                state.cinema_auto_sync_locked.set(true);
                                                state.cinema_ai_sync_pct.set(100);
                                                state
                                                    .cinema_auto_sync_status
                                                    .set(format!("Auto {seg_n} Bagian"));
                                            } else if let Some(seg0) = pw_res.segments.first() {
                                                state.selected_sub_id.set(Some(id_c));
                                                state.active_sub_cues.set(parsed);
                                                state.save_verified_sub_offset_with_origin(
                                                    seg0.offset_sec,
                                                    seg0.scale,
                                                    "alass",
                                                );
                                                state.cinema_ai_sync_queued.set(false);
                                                state.cinema_auto_sync_locked.set(true);
                                                state.cinema_ai_sync_pct.set(100);
                                                state.cinema_auto_sync_status.set(format!(
                                                    "Otomatis ({:+.2}s)",
                                                    seg0.offset_sec
                                                ));
                                            }
                                        } else if src_kind == "vidfast"
                                            && prov_now == EmbedProviderId::Vidfast
                                        {
                                            state.selected_sub_id.set(Some(id_c));
                                            state.active_sub_cues.set(parsed);
                                            state.save_verified_sub_offset_with_origin(
                                                0.0, 1.0, "alass",
                                            );
                                            state.cinema_ai_sync_queued.set(false);
                                            state.cinema_auto_sync_locked.set(true);
                                            state.cinema_ai_sync_pct.set(100);
                                            state
                                                .cinema_auto_sync_status
                                                .set("Sinkron".to_owned());
                                        } else {
                                            state.selected_sub_id.set(Some(id_c));
                                            state.active_sub_cues.set(parsed);
                                        }
                                    });
                                },
                                on_trigger_ai_sync: move |()| {
                                    let has_any_sub =
                                        (state.selected_sub_id)().is_some() || captured_vtt_ready;
                                    if !has_any_sub {
                                        let ext_list = (state.external_subs)();
                                        if let Some(ext_best) = ext_list
                                            .iter()
                                            .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                                            .or_else(|| ext_list.first())
                                            .cloned()
                                        {
                                            let tmdb = (state.tmdb)();
                                            force_manual_ai_sync.set(true);
                                            state.cinema_restart_auto_sync(true);
                                            state.cinema_ai_sync_queued.set(true);
                                            state.cinema_ai_sync_pct.set(10);
                                            state
                                                .cinema_auto_sync_status
                                                .set("Memuat subtitle & menyiapkan audio...".to_owned());
                                            state.show_toast("Memulai sinkronisasi AI...");
                                            spawn(async move {
                                                let parsed =
                                                    tmdb.download_subtitle_cues(&ext_best.url).await;
                                                if parsed.is_empty() {
                                                    force_manual_ai_sync.set(false);
                                                    state.cinema_ai_sync_queued.set(false);
                                                    state.cinema_ai_sync_pct.set(0);
                                                    state.cinema_auto_sync_status.set(String::new());
                                                    state.show_toast("Gagal memuat subtitle untuk sinkronisasi");
                                                    return;
                                                }
                                                state.selected_sub_id.set(Some(ext_best.id));
                                                state.cinema_raw_sub_cues.set(parsed.clone());
                                                state.active_sub_cues.set(parsed);
                                            });
                                        } else {
                                            state.show_toast("Pilih bahasa subtitle terlebih dahulu");
                                        }
                                        return;
                                    }
                                    force_manual_ai_sync.set(true);
                                    state.cinema_restart_auto_sync(true);
                                    state.cinema_ai_sync_queued.set(true);
                                    state.cinema_ai_sync_pct.set(10);
                                    state
                                        .cinema_auto_sync_status
                                        .set("Memulai sinkronisasi...".to_owned());
                                    state.show_toast("Sinkronisasi AI dimulai...");
                                },
                                on_translate_sub: move |()| {
                                    let ext_list = (state.external_subs)();
                                    let en_track = ext_list
                                        .iter()
                                        .find(|t| t.language_code.eq_ignore_ascii_case("en"))
                                        .cloned();
                                    let Some(en_tr) = en_track else {
                                        state.show_toast("Track English untuk diterjemahkan belum tersedia");
                                        return;
                                    };
                                    let tmdb = (state.tmdb)();
                                    let en_url = en_tr.url.clone();
                                    let en_id = format!("ai-id:{}", en_tr.id);
                                    state.cinema_sub_translating.set(true);
                                    state.cinema_ai_sync_pct.set(35);
                                    state
                                        .cinema_auto_sync_status
                                        .set("Menerjemahkan English → ID...".to_owned());
                                    state.show_toast(
                                        "Menerjemahkan subtitle English ke Indonesia...",
                                    );
                                    spawn(async move {
                                        let raw_en = tmdb.download_subtitle_cues(&en_url).await;
                                        if raw_en.is_empty() {
                                            state.cinema_sub_translating.set(false);
                                            state.show_toast("Gagal mengunduh subtitle English");
                                            return;
                                        }
                                        state.cinema_ai_sync_pct.set(62);
                                        match tmdb.translate_subtitle_cues_to_id(&raw_en).await {
                                            Ok(translated) if !translated.is_empty() => {
                                                state.cinema_sub_translating.set(false);
                                                state.cinema_ai_sync_mismatch.set(false);
                                                state.selected_sub_id.set(Some(en_id));
                                                state.cinema_raw_sub_cues.set(translated.clone());
                                                state.active_sub_cues.set(translated);
                                                force_manual_ai_sync.set(true);
                                                state.cinema_restart_auto_sync(true);
                                                state.show_toast("Subtitle Indonesia siap, menyinkronkan audio...");
                                            }
                                            _ => {
                                                state.cinema_sub_translating.set(false);
                                                state.show_toast("Terjemahan gagal, coba pilih track English");
                                            }
                                        }
                                    });
                                },
                                on_close: move |()| show_sub_menu.set(false),
                            }
                        }

                        if show_settings_menu() {
                            CinemaUnifiedPlayerSettings {
                                item: item.clone(),
                                paired_stitched_cues,
                                on_wake_hud: move |()| wake_hud(),
                                on_close: move |()| show_settings_menu.set(false),
                            }
                        }

                        // 2. Isolated YouTube-Inspired Dynamic Luminance Gradient Hairline Scrubber
                        CinemaProScrubber {
                            on_seek: move |sec| {
                                show_netflix_pause.set(false);
                                state.cinema_seek(sec);
                                wake_hud();
                            },
                        }

                        // 3. Netflix-Inspired Borderless Bottom Control Row (Zero Duplicate Controls)
                        div { class: "pro-controls-row",
                            div { class: "pro-controls-left",
                                button {
                                    class: "pro-btn nf-play-btn",
                                    title: if is_paused { "Putar (Spasi)" } else { "Jeda (Spasi)" },
                                    onclick: move |_| toggle_play_with_fx(),
                                    MorphPlayPauseSvg { is_playing: !is_paused, size: 19 }
                                }

                                button {
                                    key: "sb-{spin_back_tok()}",
                                    class: if spin_back_tok() > 0 { "pro-btn spin-ccw" } else { "pro-btn" },
                                    title: "Mundur 10 detik (←)",
                                    onclick: move |_| fire_seek_back(),
                                    SvgIcon { path: ICON_SEEK_BACK_10, size: 19 }
                                }

                                button {
                                    key: "sf-{spin_fwd_tok()}",
                                    class: if spin_fwd_tok() > 0 { "pro-btn spin-cw" } else { "pro-btn" },
                                    title: "Maju 10 detik (→)",
                                    onclick: move |_| fire_seek_fwd(),
                                    SvgIcon { path: ICON_SEEK_FWD_10, size: 19 }
                                }

                                // Hover-Expanding Horizontal Volume Group
                                div { class: "pro-vol-group",
                                    button {
                                        class: "pro-btn",
                                        title: if muted { "Nyalakan Suara (M)" } else { "Bisukan (M)" },
                                        onclick: move |_| {
                                            state.cinema_toggle_mute();
                                            wake_hud();
                                        },
                                        MorphVolumeSvg { muted: muted || vol <= 0.01, size: 18 }
                                    }
                                    div { class: "pro-vol-slider-wrap",
                                        div { class: "pro-vol-track",
                                            div { class: "pro-vol-fill", style: "width:{vol_pct:.0}%;" }
                                        }
                                        input {
                                            class: "pro-vol-input",
                                            r#type: "range",
                                            min: "0",
                                            max: "1",
                                            step: "0.02",
                                            value: "{eff_vol:.2}",
                                            oninput: move |ev| {
                                                if let Ok(v) = ev.value().parse::<f64>() {
                                                    state.cinema_set_volume(v);
                                                    wake_hud();
                                                }
                                            },
                                        }
                                    }
                                }
                            }

                            div { class: "pro-controls-center",
                                span { class: "pro-hud-center-title truncate", "{hud_center_title}" }
                                if !hud_center_sub.is_empty() {
                                    span { class: "pro-hud-center-sub truncate tnum", "{hud_center_sub}" }
                                }
                            }

                            div { class: "pro-controls-right",
                                if item.media_type != CinemaMediaType::Movie {
                                    button {
                                        class: "pro-btn",
                                        title: if let Some(ref ep_next) = next_ep_candidate {
                                            format!("Episode Berikutnya (S{} E{})", ep_next.season, ep_next.episode)
                                        } else {
                                            "Ini episode terakhir".to_owned()
                                        },
                                        onclick: move |_| {
                                            if let Some(next_ep) = next_ep_candidate.clone() {
                                                state.cinema_consecutive_binge_eps.set(0);
                                                state.open_cinema_player(next_ep, true);
                                            } else {
                                                state.show_toast("Kamu sudah di episode terakhir");
                                            }
                                        },
                                        SvgIcon { path: ICON_SKIP_NEXT, size: 18 }
                                    }
                                    // Authentic Netflix Stacked-Cards Episodes Picker right inside player HUD
                                    button {
                                        class: if show_episodes_menu() { "pro-btn active" } else { "pro-btn" },
                                        title: "Daftar Episode",
                                        "aria-label": "Daftar Episode",
                                        onclick: move |_| {
                                            let next = !show_episodes_menu();
                                            close_all_menus();
                                            show_episodes_menu.set(next);
                                            wake_hud();
                                        },
                                        SvgIcon { path: crate::icons::ICON_EPISODES_STACK, size: 18 }
                                    }
                                }

                                // Unified Springy Bouncy Expandable Subtitle Sync Indicator:
                                // - Synced idle: compact checkmark-only circle (`✓`), expands with springy bounce on hover
                                //   to reveal exact active sync mode (`Sinkron 2 Bagian`, `Sinkron Audio Jepang`, `Auto VTT`, etc.)
                                // - Active syncing / completion flash / mismatch: auto-expands smoothly with live stage & %!
                                if ai_sync_active
                                    || ai_sync_mismatch
                                    || ai_sync_done_banner
                                    || (auto_sync_locked
                                        && ai_sync_pct >= 100
                                        && (selected_sub.is_some()
                                            || native_subs.iter().any(|t| t.showing)))
                                {
                                    {
                                        let hud_pct = ai_sync_pct.clamp(8, 98);
                                        let ring_circ = 37.70_f64;
                                        let ring_off = ring_circ * (1.0 - f64::from(hud_pct) / 100.0);
                                        let auto_expanded = ai_sync_active || ai_sync_mismatch || ai_sync_done_banner;
                                        let pill_cls = {
                                            let mut c = String::from("pro-sync-hud-pill");
                                            if ai_sync_active {
                                                c.push_str(" syncing");
                                            } else if ai_sync_mismatch {
                                                c.push_str(" mismatch");
                                            } else {
                                                c.push_str(" locked");
                                            }
                                            if auto_expanded {
                                                c.push_str(" is-expanded");
                                            }
                                            c
                                        };
                                        let sync_stage_label = if !auto_sync_status.trim().is_empty() {
                                            auto_sync_status.clone()
                                        } else if sub_translating {
                                            "Menerjemahkan...".to_owned()
                                        } else {
                                            "Menyinkronkan audio...".to_owned()
                                        };
                                        let done_detail_label = if auto_sync_status.contains("Bagian") {
                                            let clean = auto_sync_status
                                                .split('(')
                                                .next()
                                                .unwrap_or("Sinkron 2 Bagian")
                                                .trim();
                                            if clean.starts_with("Sinkron") || clean.starts_with("Auto") {
                                                clean.to_owned()
                                            } else {
                                                format!("Sinkron {clean}")
                                            }
                                        } else if auto_sync_status.contains("2-in-1") {
                                            "Sinkron 2-in-1".to_owned()
                                        } else if auto_sync_status.starts_with("Auto VTT") {
                                            if sub_offset.abs() >= 0.04 {
                                                format!("Auto VTT · {}", format_offset_human_id(sub_offset))
                                            } else {
                                                "Sinkron Auto VTT".to_owned()
                                            }
                                        } else if let Some(ref lang_l) = ai_sync_lang {
                                            if sub_offset.abs() >= 0.04 {
                                                format!("Audio {lang_l} · {}", format_offset_human_id(sub_offset))
                                            } else {
                                                format!("Sinkron Audio {lang_l}")
                                            }
                                        } else if sub_offset.abs() >= 0.04 {
                                            format_offset_human_id(sub_offset)
                                        } else if !auto_sync_status.trim().is_empty() {
                                            auto_sync_status.clone()
                                        } else {
                                            "Subtitle Sinkron".to_owned()
                                        };
                                        let pill_title = if ai_sync_active {
                                            format!("{sync_stage_label} ({hud_pct}%)")
                                        } else if ai_sync_mismatch {
                                            "Subtitle beda episode — klik untuk sesuaikan".to_owned()
                                        } else {
                                            done_detail_label.clone()
                                        };
                                        rsx! {
                                            button {
                                                class: "{pill_cls}",
                                                r#type: "button",
                                                title: "{pill_title}",
                                                onclick: move |_| {
                                                    let reopen_sync = !show_sub_menu()
                                                        || sub_menu_tab() != SubPickerTab::Sync;
                                                    close_all_menus();
                                                    if reopen_sync {
                                                        sub_menu_tab.set(SubPickerTab::Sync);
                                                        show_sub_menu.set(true);
                                                    }
                                                    wake_hud();
                                                },
                                                span { class: "pro-sync-hud-icon",
                                                    if ai_sync_active {
                                                        svg {
                                                            class: "ai-sync-ring-svg spinning",
                                                            width: "15",
                                                            height: "15",
                                                            view_box: "0 0 16 16",
                                                            fill: "none",
                                                            circle {
                                                                cx: "8",
                                                                cy: "8",
                                                                r: "6",
                                                                stroke: "rgba(255,255,255,0.22)",
                                                                stroke_width: "1.8",
                                                            }
                                                            circle {
                                                                class: "ai-sync-ring-arc",
                                                                cx: "8",
                                                                cy: "8",
                                                                r: "6",
                                                                stroke: "var(--accent)",
                                                                stroke_width: "1.8",
                                                                stroke_linecap: "round",
                                                                stroke_dasharray: "{ring_circ:.2}",
                                                                stroke_dashoffset: "{ring_off:.2}",
                                                                transform: "rotate(-90 8 8)",
                                                            }
                                                        }
                                                    } else if ai_sync_mismatch {
                                                        span { class: "pro-sync-live-warn-dot" }
                                                    } else {
                                                        svg {
                                                            class: "ai-sync-check-svg",
                                                            width: "14",
                                                            height: "14",
                                                            view_box: "0 0 16 16",
                                                            fill: "none",
                                                            path {
                                                                class: "ai-sync-check-path",
                                                                d: "M3.4 8.3L6.6 11.4L12.6 4.9",
                                                                stroke: "#34C770",
                                                                stroke_width: "2.1",
                                                                stroke_linecap: "round",
                                                                stroke_linejoin: "round",
                                                            }
                                                        }
                                                    }
                                                }
                                                span { class: "pro-sync-hud-expand",
                                                    span { class: "pro-sync-hud-expand-inner",
                                                        if ai_sync_active {
                                                            span { class: "pro-sync-hud-text", "{sync_stage_label}" }
                                                            span { class: "pro-sync-hud-pct tnum", "{hud_pct}%" }
                                                        } else if ai_sync_mismatch {
                                                            span { class: "pro-sync-hud-pct warn", "Subtitle beda episode" }
                                                        } else {
                                                            span { class: "pro-sync-hud-pct ok tnum", "{done_detail_label}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Subtitle Button (clean CC icon, dot when active)
                                button {
                                    class: if show_sub_menu() {
                                        "pro-btn active"
                                    } else if ai_sync_mismatch {
                                        "pro-btn has-warn-dot"
                                    } else if selected_sub.is_some()
                                        || secondary_sub_active
                                        || native_subs.iter().any(|t| t.showing)
                                    {
                                        "pro-btn has-dot"
                                    } else {
                                        "pro-btn"
                                    },
                                    title: "Subtitle & Sinkronisasi",
                                    onclick: move |_| {
                                        let reopen_tracks = !show_sub_menu()
                                            || sub_menu_tab() != SubPickerTab::Tracks;
                                        close_all_menus();
                                        if reopen_tracks {
                                            sub_menu_tab.set(SubPickerTab::Tracks);
                                            show_sub_menu.set(true);
                                        }
                                        wake_hud();
                                    },
                                    SvgIcon { path: ICON_SUBTITLES, size: 18 }
                                }

                                // ONE Single Unified Hierarchical Player Settings Button (Kecepatan, Kualitas, Gambar, Suara, Live Chat, Otomatis)
                                button {
                                    class: if show_settings_menu() {
                                        "pro-btn active"
                                    } else if (rate - 1.0).abs() > 0.04 || pa_active || lc_enabled {
                                        "pro-btn has-dot"
                                    } else {
                                        "pro-btn"
                                    },
                                    title: "Pengaturan Pemutaran",
                                    onclick: move |_| {
                                        let next = !show_settings_menu();
                                        close_all_menus();
                                        show_settings_menu.set(next);
                                        wake_hud();
                                    },
                                    SvgIcon { path: crate::icons::ICON_SETTINGS_GEAR, size: 18 }
                                }

                                if !is_fullscreen {
                                    button {
                                        class: if is_theater { "pro-btn active" } else { "pro-btn" },
                                        title: if is_theater { "Keluar Mode Bioskop (T)" } else { "Mode Bioskop (T)" },
                                        onclick: move |_| {
                                            state.toggle_cinema_theater_mode();
                                            wake_hud();
                                        },
                                        MorphTheaterSvg { is_theater, size: 18 }
                                    }
                                    button {
                                        class: "pro-btn",
                                        title: "Mini-Player",
                                        onclick: move |_| state.cinema_pip_mode.set(true),
                                        SvgIcon { path: ICON_PIP, size: 18 }
                                    }
                                }

                                button {
                                    class: "pro-btn",
                                    title: if is_fullscreen { "Keluar Layar Penuh (Esc)" } else { "Layar Penuh (F)" },
                                    onclick: move |_| {
                                        close_all_menus();
                                        state.cinema_live_chat_quick_open.set(false);
                                        state.set_cinema_fullscreen(!is_fullscreen);
                                    },
                                    MorphFullscreenSvg { is_fullscreen, size: 18 }
                                }
                            }
                        }
                    }
                }
            }

                // =================================================================
                // 3. EDITORIAL INFO & COMMENTS (Left Column — Zero Duplicate Live Bar!)
                // =================================================================
                if !is_fullscreen {
                    // Editorial Info Section (Title + Tabular Metadata + Aligned Action Cluster + Readable Synopsis)
                    section { class: "cw-info-section cw-snap-3",
                        div { class: "cw-editorial-head",
                            div { class: "cw-title-stack",
                                h1 { class: "cw-title-heading truncate",
                                    "{watch_detail.as_ref().map(|d| d.title.as_str()).unwrap_or(&item.title)}"
                                }
                                div { class: "cw-meta-line tnum",
                                    span { class: "cw-meta-strong", "{badge_text}" }
                                    if let Some(ep) = &active_ep_obj && !ep.is_paired() {
                                        span { class: "cw-meta-ep-name", "{ep.name}" }
                                    }
                                    if let Some(y) = watch_detail.as_ref().and_then(|d| d.release_year) {
                                        span { "{y}" }
                                    }
                                    if let Some(rt) = active_ep_obj
                                        .as_ref()
                                        .and_then(|e| {
                                            if e.is_paired() && live_dur_for_pair > 60.0 {
                                                Some((live_dur_for_pair / 60.0).round() as i32)
                                            } else {
                                                e.runtime
                                            }
                                        })
                                        .or_else(|| watch_detail.as_ref().and_then(|d| d.runtime_minutes))
                                    {
                                        span { "{rt} mnt" }
                                    }
                                    if let Some(tid_r) = item.tmdb_id {
                                        CinemaMultiScoreStrip {
                                            media_type: item.media_type,
                                            tmdb_id: tid_r,
                                            tmdb_vote: watch_detail.as_ref().map(|d| d.vote_average).unwrap_or(0.0),
                                            on_open_reviews: Some(EventHandler::new(move |()| {
                                                active_tab.set(WatchPageTab::Reviews);
                                            })),
                                        }
                                    }
                                    if let Some(det_g) = watch_detail.as_ref().filter(|d| !d.genres.is_empty()) {
                                        span { "{det_g.genres.iter().take(2).cloned().collect::<Vec<_>>().join(\", \")}" }
                                    }
                                    if !danmaku_rows.is_empty() {
                                        span { "{danmaku_rows.len()} live chat" }
                                    }
                                }
                            }

                            div { class: "cw-utility-icons",
                                if hp_detected && !hp_theme_active {
                                    button {
                                        class: "cw-together-btn",
                                        title: "Aktifkan Tema Hogwarts",
                                        onclick: move |_| {
                                            let mut next_p = (state.prefs)();
                                            next_p.show_theme_enabled = true;
                                            state.save_prefs(next_p);
                                            state.show_toast("Tema Hogwarts aktif");
                                        },
                                        SvgIcon { path: ICON_WAND, size: 14 }
                                        span { "Tema Hogwarts" }
                                    }
                                }

                                button {
                                    class: "cw-util-icon-btn",
                                    title: "Telepon Pasangan",
                                    onclick: move |_| {
                                        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                        spawn(async move {
                                            if let Ok(sess) = supa.create_call_session(me, false).await {
                                                state.active_call.set(Some(sess));
                                                state.call_overlay_open.set(true);
                                            }
                                        });
                                    },
                                    SvgIcon { path: ICON_PHONE, size: 16 }
                                }

                                button {
                                    class: "cw-util-icon-btn",
                                    title: "Bagikan ke Chat Pasangan",
                                    onclick: move |_| {
                                        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                        let tid = ChatThreadKind::Partner.db_thread_id(me);
                                        let share_title = item_for_share.title.clone();
                                        let mt_str = item_for_share.media_type.as_str().to_owned();
                                        let mt_lbl = item_for_share.media_type.label().to_owned();
                                        let tmdb_id = item_for_share.tmdb_id.unwrap_or(0);
                                        let card = ChatRichCard {
                                            kind: "cinema_share".to_owned(),
                                            kicker_left: "Sedang Ditonton".to_owned(),
                                            kicker_right: Some(mt_lbl),
                                            title: share_title.clone(),
                                            subtitle: if item_for_share.media_type == CinemaMediaType::Movie {
                                                "Ayo nonton bareng di Cinema".to_owned()
                                            } else {
                                                format!("S{} E{} — Ayo nonton bareng", item_for_share.season, item_for_share.episode)
                                            },
                                            action_label: Some("Buka Laman Player".to_owned()),
                                            action_target: Some(format!("cinema_share|{mt_str}|{tmdb_id}")),
                                            action_url: item_for_share.backdrop_url(),
                                            cinema_movies: None,
                                        };
                                        let body = format!("Yuk nonton bareng: {share_title}");
                                        spawn(async move {
                                            if supa.send_chat_message(tid, me, &body, None, Some(&card)).await.is_ok() {
                                                state.reload_chat(&supa, me).await;
                                                state.show_toast("Undangan nonton dikirim ke chat");
                                            }
                                        });
                                    },
                                    SvgIcon { path: ICON_SHARE, size: 16 }
                                }

                                if let Some(tid) = item_for_list.tmdb_id {
                                    button {
                                        class: if in_my_list { "cw-util-icon-btn active" } else { "cw-util-icon-btn" },
                                        title: if in_my_list { "Hapus dari My List" } else { "Simpan ke My List" },
                                        onclick: move |_| {
                                            let Some(supa) = (state.supabase)() else { return; };
                                            let mt = item_for_list.media_type;
                                            let exists_now = state
                                                .my_list
                                                .peek()
                                                .iter()
                                                .any(|m| m.tmdb_id == tid && m.media_type == mt);
                                            let cat = CinemaCatalogItem {
                                                tmdb_id: tid,
                                                media_type: mt,
                                                title: item_for_list.title.clone(),
                                                overview: item_for_list.overview.clone().unwrap_or_default(),
                                                poster_path: item_for_list.poster_path.clone(),
                                                backdrop_path: item_for_list.backdrop_path.clone(),
                                                release_year: detail_year_for_list,
                                                vote_average: detail_rating_for_list,
                                                genre_ids: Vec::new(),
                                                reason_tag: None,
                                                titled_backdrop_url: None,
                                                logo_url: None,
                                                trailer_youtube_key: None,
                                                quality_label: None,
                                                latest_season: None,
                                                latest_episode: None,
                                            };
                                            spawn(async move {
                                                let ok = if exists_now {
                                                    supa.remove_cinema_my_list_item(mt, tid).await.is_ok()
                                                } else {
                                                    supa.save_cinema_my_list_item(&cat).await.is_ok()
                                                };
                                                if ok {
                                                    if let Ok(ml) = supa.load_cinema_my_list().await {
                                                        state.my_list.set(ml);
                                                    }
                                                    state.show_toast(if exists_now { "Dihapus dari My List" } else { "Disimpan ke My List" });
                                                }
                                            });
                                        },
                                        MorphPlusCheckSvg { checked: in_my_list, size: 16 }
                                    }
                                }
                            }
                        }

                        if let Some(ref pep) = active_ep_obj && pep.is_paired() {
                            CinemaPairedSegmentChips {
                                ep: pep.clone(),
                                fallback_synopsis: pause_synopsis.clone(),
                                on_seek: move |sec| {
                                    show_netflix_pause.set(false);
                                    state.cinema_seek(sec);
                                    wake_hud();
                                },
                            }
                        } else if !pause_synopsis.is_empty() {
                            div { class: "cw-synopsis-wrap",
                                p {
                                    class: if synopsis_expanded() { "cw-synopsis" } else { "cw-synopsis clamp-2" },
                                    "{pause_synopsis}"
                                }
                                if pause_synopsis.chars().count() > 160 {
                                    button {
                                        class: "cw-synopsis-more",
                                        onclick: move |_| synopsis_expanded.set(!synopsis_expanded()),
                                        if synopsis_expanded() { "Ringkas" } else { "Selengkapnya" }
                                    }
                                }
                            }
                        }

                        // Deduplicated Transparent Monochrome Logos for Networks & Studios + Real Face Portraits
                        if let Some(det) = &watch_detail {
                            {
                                let mut seen_brands: std::collections::HashSet<String> =
                                    std::collections::HashSet::new();
                                let mut dedup_brands: Vec<(bool, i64, String, Option<String>)> =
                                    Vec::new();
                                for nw in det.networks.iter().take(5) {
                                    let k = nw.name.trim().to_ascii_lowercase();
                                    if !k.is_empty() && seen_brands.insert(k) {
                                        dedup_brands.push((true, nw.id, nw.name.clone(), nw.logo_url.clone()));
                                    }
                                }
                                for st in det.studios.iter().take(5) {
                                    let k = st.name.trim().to_ascii_lowercase();
                                    if !k.is_empty() && seen_brands.insert(k) {
                                        dedup_brands.push((false, st.id, st.name.clone(), st.logo_url.clone()));
                                    }
                                }
                                dedup_brands.truncate(7);
                                rsx! {
                                    if !dedup_brands.is_empty() {
                                        div { class: "cw-brand-logos-row",
                                            for (is_net, bid, bname, blogo) in dedup_brands.into_iter() {
                                                {
                                                    let bname_click = bname.clone();
                                                    let has_logo = blogo.is_some();
                                                    let role_lbl = if is_net { "Network" } else { "Studio" };
                                                    let key_str = if is_net {
                                                        format!("wnw-{bid}")
                                                    } else {
                                                        format!("wst-{bid}")
                                                    };
                                                    rsx! {
                                                        button {
                                                            key: "{key_str}",
                                                            class: if has_logo {
                                                                "cw-brand-logo-chip has-logo"
                                                            } else {
                                                                "cw-brand-logo-chip"
                                                            },
                                                            title: "{bname} ({role_lbl})",
                                                            onclick: move |_| {
                                                                let route = if is_net {
                                                                    CinemaEntityRoute::Network {
                                                                        id: bid,
                                                                        name: bname_click.clone(),
                                                                    }
                                                                } else {
                                                                    CinemaEntityRoute::Studio {
                                                                        id: bid,
                                                                        name: bname_click.clone(),
                                                                    }
                                                                };
                                                                state.open_cinema_entity(route);
                                                            },
                                                            if let Some(lg) = blogo {
                                                                img { class: "cw-brand-logo-img", src: "{lg}", alt: "{bname}", loading: "lazy" }
                                                            } else {
                                                                span { class: "cw-brand-logo-fallback", "{bname}" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            if !det.directors.is_empty() || det.cast.iter().any(|c| c.id > 0) {
                                div { class: "cw-people-strip",
                                    for dir in det.directors.iter().take(3) {
                                        {
                                            let pid = dir.id;
                                            let pname = dir.name.clone();
                                            let prole = dir.role.clone();
                                            let init = person_initials(&dir.name);
                                            rsx! {
                                                button {
                                                    key: "wdir-{pid}",
                                                    class: "cw-person-pill",
                                                    title: "{pname} ({prole})",
                                                    onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                        id: pid,
                                                        name: pname.clone(),
                                                        prefer_directing: true,
                                                    }),
                                                    div { class: "cw-person-face",
                                                        if let Some(pu) = &dir.profile_url {
                                                            img { src: "{pu}", alt: "{dir.name}", loading: "lazy" }
                                                        } else {
                                                            span { class: "cw-person-init", "{init}" }
                                                        }
                                                    }
                                                    div { class: "cw-person-copy",
                                                        span { class: "cw-person-name truncate", "{dir.name}" }
                                                        span { class: "cw-person-role truncate", "{dir.role}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    for actor in det.cast.iter().filter(|c| c.id > 0).take(8) {
                                        {
                                            let aid = actor.id;
                                            let aname = actor.name.clone();
                                            let init = person_initials(&actor.name);
                                            rsx! {
                                                button {
                                                    key: "wact-{aid}",
                                                    class: "cw-person-pill",
                                                    title: "{aname}",
                                                    onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                        id: aid,
                                                        name: aname.clone(),
                                                        prefer_directing: false,
                                                    }),
                                                    div { class: "cw-person-face",
                                                        if let Some(pu) = &actor.profile_url {
                                                            img { src: "{pu}", alt: "{actor.name}", loading: "lazy" }
                                                        } else {
                                                            span { class: "cw-person-init", "{init}" }
                                                        }
                                                    }
                                                    div { class: "cw-person-copy",
                                                        span { class: "cw-person-name truncate", "{actor.name}" }
                                                        if !actor.character.is_empty() {
                                                            span { class: "cw-person-role truncate", "{actor.character}" }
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

                    // Clean Hairline Tabs: Komentar | Ulasan Kritikus | Serupa
                    div { class: "cw-tabs",
                        button {
                            class: if active_tab() == WatchPageTab::Comments { "cw-tab active" } else { "cw-tab" },
                            onclick: move |_| active_tab.set(WatchPageTab::Comments),
                            if watch_comments.is_empty() {
                                "Komentar Berdua"
                            } else {
                                "Komentar Berdua ({watch_comments.len()})"
                            }
                        }
                        if item.tmdb_id.is_some() {
                            button {
                                class: if active_tab() == WatchPageTab::Reviews { "cw-tab active" } else { "cw-tab" },
                                onclick: move |_| active_tab.set(WatchPageTab::Reviews),
                                "Ulasan & Kritikus"
                            }
                        }
                        if item.media_type != CinemaMediaType::Movie {
                            button {
                                class: if active_tab() == WatchPageTab::Related { "cw-tab active" } else { "cw-tab" },
                                onclick: move |_| active_tab.set(WatchPageTab::Related),
                                "Tontonan Serupa"
                            }
                        }
                    }

                    div { class: "cw-tab-body anim-enter",
                        match active_tab() {
                            WatchPageTab::Reviews => {
                                if let Some(tid_r) = item.tmdb_id {
                                    let rev_title = watch_detail
                                        .as_ref()
                                        .map(|d| d.title.clone())
                                        .unwrap_or_else(|| item.title.clone());
                                    rsx! {
                                        CinemaCriticReviewsSection {
                                            media_type: item.media_type,
                                            tmdb_id: tid_r,
                                            title: rev_title,
                                        }
                                    }
                                } else {
                                    rsx! {}
                                }
                            }
                            WatchPageTab::Related if item.media_type != CinemaMediaType::Movie => rsx! {
                                if watch_related.is_empty() {
                                    div { style: "padding:18px 0;color:var(--muted-ink);font-size:13px;",
                                        "Memuat tontonan serupa..."
                                    }
                                } else {
                                    div { class: "atv-poster-rail",
                                        for rel in watch_related.iter().take(12) {
                                            {
                                                let picked = rel.clone();
                                                rsx! {
                                                    button {
                                                        key: "wrel-{rel.tmdb_id}",
                                                        class: "atv-poster-card",
                                                        onclick: move |_| state.open_cinema_detail(picked.clone()),
                                                        div { class: "atv-poster-wrap",
                                                            if let Some(p) = rel.poster_url() {
                                                                img { src: "{p}", loading: "lazy", decoding: "async" }
                                                            }
                                                        }
                                                        span { class: "atv-card-title truncate", "{rel.title}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            },
                            _ => rsx! {
                                {
                                    let mut submit_watch_comment = move || {
                                        let txt = watch_comment_draft().trim().to_owned();
                                        if txt.is_empty() {
                                            return;
                                        }
                                        let (Some(me), Some(target)) = (
                                            (state.profile)(),
                                            state.active_playback.peek().clone(),
                                        ) else {
                                            return;
                                        };
                                        let ts_opt = if attach_ts_to_comment() {
                                            Some((*state.cinema_current_sec.peek()).max(0.0))
                                        } else {
                                            None
                                        };
                                        let canon_opt = ts_opt.map(|t| {
                                            video_to_canonical_sec(
                                                t,
                                                *state.cinema_sub_offset_sec.peek(),
                                                *state.cinema_sub_scale.peek(),
                                            )
                                        });
                                        watch_comment_draft.set(String::new());
                                        let local_id = format!("local-cm-{}", uuid::Uuid::new_v4());
                                        let optimistic = CinemaCommentRow {
                                            id: local_id.clone(),
                                            profile: me.as_str().to_owned(),
                                            media_type: target.media_type.as_str().to_owned(),
                                            external_id: target.external_id(),
                                            tmdb_id: target.tmdb_id,
                                            mal_id: target.mal_id,
                                            title: target.title.clone(),
                                            poster_path: target.poster_path.clone(),
                                            backdrop_path: target.backdrop_path.clone(),
                                            season: (target.media_type != CinemaMediaType::Movie)
                                                .then_some(target.season.max(1)),
                                            episode: (target.media_type != CinemaMediaType::Movie)
                                                .then_some(target.episode.max(1)),
                                            video_time_sec: ts_opt,
                                            canonical_time_sec: canon_opt,
                                            body: txt.clone(),
                                            created_at: chrono::Utc::now().to_rfc3339(),
                                        };
                                        state.cinema_watch_comments.write().insert(0, optimistic.clone());
                                        state.latest_comments.write().insert(0, optimistic);
                                        if let Some(supa) = (state.supabase)() {
                                            spawn(async move {
                                                if let Ok(saved) = supa
                                                    .insert_cinema_comment_anchored(
                                                        me, &target, &txt, ts_opt, canon_opt,
                                                    )
                                                    .await
                                                {
                                                    let mut wc = state.cinema_watch_comments.write();
                                                    wc.retain(|c| c.id != local_id && c.id != saved.id);
                                                    wc.insert(0, saved.clone());
                                                    let mut lc = state.latest_comments.write();
                                                    lc.retain(|c| c.id != local_id && c.id != saved.id);
                                                    lc.insert(0, saved);
                                                }
                                            });
                                        }
                                    };
                                    rsx! {
                                        div { style: "display:flex;flex-direction:column;gap:14px;",
                                            div { class: "cw-comment-composer",
                                                if let Some(me) = (state.profile)() {
                                                    img {
                                                        src: state.chibi_url(me, &(state.my_mood)()),
                                                        class: "cw-composer-avatar",
                                                    }
                                                }
                                                input {
                                                    class: "cw-comment-input",
                                                    placeholder: "Tulis catatan atau reaksi berdua untuk tontonan ini...",
                                                    value: "{watch_comment_draft}",
                                                    oninput: move |ev| watch_comment_draft.set(ev.value()),
                                                    onkeydown: move |ev| {
                                                        ev.stop_propagation();
                                                        if ev.key() == Key::Enter {
                                                            ev.prevent_default();
                                                            submit_watch_comment();
                                                        }
                                                    },
                                                }
                                                button {
                                                    class: if attach_ts_to_comment() {
                                                        "lc-ts-attach-btn active tnum"
                                                    } else {
                                                        "lc-ts-attach-btn tnum"
                                                    },
                                                    title: "Sertakan waktu video saat ini di komentar",
                                                    onclick: move |_| {
                                                        attach_ts_to_comment.set(!attach_ts_to_comment());
                                                    },
                                                    SvgIcon { path: ICON_CLOCK, size: 12 }
                                                    span {
                                                        "{format_mm_ss((*state.cinema_current_sec.peek()).max(0.0))}"
                                                    }
                                                }
                                                button {
                                                    class: "btn-primary",
                                                    style: "height:32px;padding:0 14px;border-radius:999px;font-size:12.5px;",
                                                    onclick: move |_| submit_watch_comment(),
                                                    "Kirim"
                                                }
                                            }

                                            if watch_comments.is_empty() {
                                                div { style: "padding:12px 0;color:var(--muted-ink);font-size:13px;",
                                                    "Belum ada komentar. Tulis catatan pertama kalian di atas atau kirim dari Live Chat."
                                                }
                                            } else {
                                                div { class: "mac-inset-list",
                                                    for c in watch_comments.iter() {
                                                        {
                                                            let sender_prof = CoupleProfile::from_db(&c.profile).unwrap_or(CoupleProfile::Savero);
                                                            let sender_house = prefs.hogwarts_house_for(sender_prof);
                                                            let c_id = c.id.clone();
                                                            let cur_sub_scale = (state.cinema_sub_scale)();
                                                            let ts_sec = c.effective_video_sec(sub_offset, cur_sub_scale);
                                                            let ts_label = c.formatted_scene_time(sub_offset, cur_sub_scale);
                                                            rsx! {
                                                                div {
                                                                    key: "wcm-{c.id}",
                                                                    class: "mac-list-row cw-comment-row",
                                                                    style: "justify-content:space-between;gap:12px;align-items:flex-start;",
                                                                    div { style: "display:flex;gap:12px;align-items:flex-start;min-width:0;flex:1;",
                                                                        img {
                                                                            src: state.chibi_url(sender_prof, "bahagia"),
                                                                            style: "width:30px;height:30px;border-radius:50%;object-fit:cover;flex-shrink:0;",
                                                                        }
                                                                        div { style: "min-width:0;display:flex;flex-direction:column;gap:3px;",
                                                                            div { style: "display:flex;align-items:center;gap:7px;font-size:12px;flex-wrap:wrap;",
                                                                                span { style: "font-weight:600;color:var(--accent);", "{c.profile}" }
                                                                                if hp_theme_active {
                                                                                    span {
                                                                                        class: "hp-comment-crest-chip",
                                                                                        title: "{sender_house.dorm_location()}",
                                                                                        HogwartsCrestSvg { house: sender_house, size: 12 }
                                                                                        span { "{sender_house.label()}" }
                                                                                    }
                                                                                }
                                                                                if let (Some(s), Some(e)) = (c.season, c.episode) {
                                                                                    span { class: "tnum", style: "color:var(--muted-ink);", "S{s}:E{e}" }
                                                                                }
                                                                                if let (Some(lbl), Some(sec)) = (ts_label, ts_sec) {
                                                                                    button {
                                                                                        class: "lc-comment-ts-chip tnum",
                                                                                        title: "Lompat ke menit {lbl}",
                                                                                        onclick: move |_| {
                                                                                            state.cinema_seek(sec);
                                                                                            state.show_toast(format!("Lompat ke {lbl}"));
                                                                                        },
                                                                                        SvgIcon { path: ICON_CLOCK, size: 11 }
                                                                                        span { "{lbl}" }
                                                                                    }
                                                                                }
                                                                            }
                                                                            span { style: "font-size:13px;color:var(--ink);line-height:1.48;word-break:break-word;", "{c.body}" }
                                                                        }
                                                                    }
                                                                    button {
                                                                        class: "lc-comment-del-btn",
                                                                        title: "Hapus komentar ini (live chat tetap aman)",
                                                                        onclick: move |_| state.delete_cinema_comment_item(c_id.clone()),
                                                                        SvgIcon { path: ICON_TRASH, size: 13 }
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
                            },
                        }
                    }
                }
            }

            // True Fullscreen Zero-Crop Side Split Rail (Child 1 -> NEVER remounts video iframe at Child 0!)
            if is_fullscreen && lc_enabled && lc_anchor.is_side_panel() {
                aside {
                    class: if lc_anchor == LiveChatAnchor::Left {
                        "cw-fs-chat-rail is-left"
                    } else {
                        "cw-fs-chat-rail is-right"
                    },
                    div {
                        class: "lc-resize-edge",
                        title: "Seret untuk atur lebar panel",
                        "data-resize-mode": if lc_anchor == LiveChatAnchor::Left {
                            "panel-left"
                        } else {
                            "panel-right"
                        },
                        "data-init-w": "{prefs.live_chat_panel_width_px}",
                        "data-init-h": "0",
                    }
                    CinemaLiveChatSidePanel {
                        hp_theme_active,
                        is_fullscreen: true,
                        anchor: lc_anchor,
                    }
                }
            }

            // Left-Docked Live Chat Rail in Windowed Mode (ordered visually left via CSS order:-1 so Child 0 iframe NEVER remounts!)
            if !is_fullscreen && !is_theater && lc_enabled && lc_anchor == LiveChatAnchor::Left {
                aside { class: "cw-left-rail cw-snap-4",
                    CinemaLiveChatSidePanel {
                        hp_theme_active,
                        is_fullscreen: false,
                        anchor: LiveChatAnchor::Left,
                    }
                    div {
                        class: "lc-resize-edge is-on-right",
                        title: "Seret untuk atur lebar panel",
                        "data-resize-mode": "panel-left",
                        "data-init-w": "{prefs.live_chat_panel_width_px}",
                        "data-init-h": "0",
                    }
                }
            }

            // Right Live Sidebar: Live Chat Panel (when anchored Right) + Episode Rail (TV/Anime) / Up Next (Movies)
            if !is_fullscreen {
                aside { class: "cw-side-rail cw-snap-4",
                        if lc_enabled && lc_anchor == LiveChatAnchor::Right {
                            CinemaLiveChatSidePanel {
                                hp_theme_active,
                                is_fullscreen: false,
                                anchor: LiveChatAnchor::Right,
                            }
                        } else if !lc_enabled {
                            button {
                                class: "lc-collapsed-bar",
                                title: "Tampilkan Live Chat (L)",
                                onclick: move |_| state.toggle_live_chat_enabled(),
                                div { style: "display:flex;align-items:center;gap:8px;min-width:0;",
                                    SvgIcon { path: ICON_PANEL_RIGHT, size: 14 }
                                    span { style: "font-weight:600;", "Tampilkan Live Chat" }
                                    if !danmaku_rows.is_empty() {
                                        span { class: "lc-count-pill tnum", "{danmaku_rows.len()}" }
                                    }
                                }
                                span { class: "lc-kbd-hint", "L" }
                            }
                        }

                        if item.media_type != CinemaMediaType::Movie {
                            {
                                let ep_groups = watch_detail
                                    .as_ref()
                                    .map(|d| d.episode_groups.clone())
                                    .unwrap_or_default();
                                let ep_groups_for_change = ep_groups.clone();
                                let tid_grp = item.tmdb_id;
                                let is_paired_ui = watch_episodes
                                    .first()
                                    .is_some_and(CinemaEpisodeItem::is_paired);
                                let can_offer_paired = is_paired_ui
                                    || watch_episodes
                                        .iter()
                                        .filter_map(|e| e.runtime)
                                        .any(|r| (6..=16).contains(&r));
                                let grp_lbl_snap = paired_group_label();
                                let paired_opt_label = if grp_lbl_snap.is_empty() {
                                    "Gabungan 2-in-1".to_owned()
                                } else {
                                    format!("2-in-1 ({grp_lbl_snap})")
                                };
                                let select_val = if is_paired_ui && active_ep_group_id().is_empty() {
                                    "__paired_auto__".to_owned()
                                } else {
                                    active_ep_group_id()
                                };
                                let item_for_pair_toggle = item.clone();
                                let inline_canon_only_count = if is_anime_watch {
                                    item.tmdb_id.and_then(|tid_f| {
                                        state.anime_filler_cache.read().get(&tid_f).and_then(|d| {
                                            (d.canon_count > 0
                                                && d.mixed_count == 0
                                                && d.filler_count == 0
                                                && d.recap_count == 0)
                                                .then_some(d.canon_count)
                                        })
                                    })
                                } else {
                                    None
                                };
                                rsx! {
                                    div { class: "cw-side-head",
                                        div { class: "cw-side-head-row",
                                            div { class: "cw-side-head-left",
                                                span { class: "cw-side-title", "Episode" }
                                                span { class: "cw-side-count tnum", "{watch_episodes.len()}" }
                                                if let Some(canon_n) = inline_canon_only_count {
                                                    span {
                                                        class: "cw-side-canon-inline tnum",
                                                        title: "{canon_n} episode Canon (tanpa filler)",
                                                        SvgIcon { path: crate::icons::ICON_CHECK_CIRCLE, size: 11 }
                                                        span { "Canon" }
                                                    }
                                                }
                                                if is_paired_ui {
                                                    span { class: "cw-paired-head-pill", "2-in-1" }
                                                }
                                            }
                                            div { class: "cw-side-head-right",
                                                if seasons_list.len() > 5 {
                                                    {
                                                        let tid_sel = item.tmdb_id;
                                                        rsx! {
                                                            select {
                                                                class: "cw-season-select tnum",
                                                                title: "Pilih Season",
                                                                value: "{watch_season}",
                                                                onchange: move |ev| {
                                                                    let Ok(s_num) = ev.value().parse::<i32>() else { return; };
                                                                    state.cinema_watch_season.set(s_num);
                                                                    let cur_grp = active_ep_group_id();
                                                                    let is_paired_now = cur_grp == "__paired_auto__"
                                                                        || tid_sel.is_some_and(|t| *paired_mode_tid.peek() == t);
                                                                    if is_paired_now {
                                                                        if let Some((_, _, geps)) =
                                                                            paired_raw_seasons()
                                                                                .iter()
                                                                                .find(|(sn, _, _)| *sn == s_num)
                                                                        {
                                                                            state.cinema_watch_episodes.set(pair_episodes_two_in_one(geps));
                                                                            return;
                                                                        }
                                                                        if let Some(tid) = tid_sel {
                                                                            let tmdb = (state.tmdb)();
                                                                            spawn(async move {
                                                                                if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                                                    state.cinema_watch_episodes.set(pair_episodes_two_in_one(&eps));
                                                                                }
                                                                            });
                                                                        }
                                                                        return;
                                                                    }
                                                                    if !cur_grp.is_empty()
                                                                        && let Some((_, _, geps)) =
                                                                            active_ep_group_seasons()
                                                                                .iter()
                                                                                .find(|(sn, _, _)| *sn == s_num)
                                                                    {
                                                                        state.cinema_watch_episodes.set(geps.clone());
                                                                        return;
                                                                    }
                                                                    if let Some(tid) = tid_sel {
                                                                        let tmdb = (state.tmdb)();
                                                                        spawn(async move {
                                                                            if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                                                state.cinema_watch_episodes.set(eps);
                                                                            }
                                                                        });
                                                                    }
                                                                },
                                                                for s_num in seasons_list.iter().copied() {
                                                                    option {
                                                                        key: "ss-{s_num}",
                                                                        value: "{s_num}",
                                                                        selected: watch_season == s_num,
                                                                        "S{s_num}"
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                if !ep_groups.is_empty() || can_offer_paired {
                                                    select {
                                                        class: "cw-order-select",
                                                        title: "Urutan daftar episode",
                                                        value: "{select_val}",
                                                        onchange: move |ev| {
                                                            let gid = ev.value();
                                                            active_ep_group_id.set(gid.clone());
                                                            let target_s = (state.cinema_watch_season)();
                                                            let tmdb = (state.tmdb)();
                                                            if gid == "__paired_auto__" {
                                                                paired_user_opted_out_tid.set(0);
                                                                let best_grp = select_preferred_streaming_episode_group(&ep_groups_for_change).cloned();
                                                                let tid_v = tid_grp.unwrap_or(0);
                                                                let cur_it = state.active_playback.peek().clone().unwrap_or_else(|| item_for_pair_toggle.clone());
                                                                let cur_dur = (*state.cinema_duration_sec.peek()).max(1400.0);
                                                                let cur_gen = *state.cinema_playback_gen.peek();
                                                                let pref_lang = state.prefs.peek().auto_subtitle_lang.clone();
                                                                spawn(async move {
                                                                    let (base_eps, lbl, seasons_data) = if let Some(grp) = best_grp
                                                                        && let Ok(sd) = tmdb.fetch_episode_group_seasons(&grp.id).await
                                                                        && !sd.is_empty()
                                                                    {
                                                                        let picked = sd
                                                                            .iter()
                                                                            .find(|(sn, _, _)| *sn == target_s)
                                                                            .or_else(|| sd.first())
                                                                            .map(|(_, _, eps)| eps.clone())
                                                                            .unwrap_or_default();
                                                                        (picked, grp.name, sd)
                                                                    } else if let Some(tid) = tid_grp
                                                                        && let Ok(eps) = tmdb.fetch_season_episodes(tid, target_s).await
                                                                    {
                                                                        (eps, "Standar".to_owned(), Vec::new())
                                                                    } else {
                                                                        (Vec::new(), "Standar".to_owned(), Vec::new())
                                                                    };
                                                                    if base_eps.is_empty() {
                                                                        return;
                                                                    }
                                                                    let paired = pair_episodes_two_in_one(&base_eps);
                                                                    if !seasons_data.is_empty() {
                                                                        paired_raw_seasons.set(seasons_data.clone());
                                                                        active_ep_group_seasons.set(seasons_data);
                                                                    }
                                                                    paired_group_label.set(lbl.clone());
                                                                    paired_mode_tid.set(tid_v);
                                                                    paired_sub_hydrated_key.set(String::new());
                                                                    state.cinema_watch_episodes.set(paired.clone());
                                                                    state.show_toast(format!("Mode Gabungan 2-in-1 aktif ({lbl})"));
                                                                    if let Some(pep) = paired
                                                                        .iter()
                                                                        .find(|e| e.season_number == cur_it.season && e.episode_number == cur_it.episode)
                                                                        .cloned()
                                                                    {
                                                                        apply_paired_subtitles_for_episode(
                                                                            state,
                                                                            tmdb,
                                                                            paired_stitched_cues,
                                                                            paired_seg_parts,
                                                                            paired_sub_hydrated_key,
                                                                            cur_it,
                                                                            pep,
                                                                            pref_lang,
                                                                            cur_dur,
                                                                            cur_gen,
                                                                        )
                                                                        .await;
                                                                    }
                                                                });
                                                            } else if gid.is_empty() {
                                                                if let Some(tid) = tid_grp {
                                                                    paired_user_opted_out_tid.set(tid);
                                                                }
                                                                paired_mode_tid.set(0);
                                                                active_ep_group_seasons.set(Vec::new());
                                                                if let Some(tid) = tid_grp {
                                                                    spawn(async move {
                                                                        if let Ok(eps) = tmdb.fetch_season_episodes(tid, target_s).await {
                                                                            state.cinema_watch_episodes.set(eps);
                                                                            state.show_toast("Urutan episode: Urutan Rilis");
                                                                        }
                                                                    });
                                                                }
                                                            } else {
                                                                if let Some(tid) = tid_grp {
                                                                    paired_user_opted_out_tid.set(tid);
                                                                }
                                                                paired_mode_tid.set(0);
                                                                spawn(async move {
                                                                    if let Ok(seasons_data) = tmdb.fetch_episode_group_seasons(&gid).await {
                                                                        let picked = seasons_data
                                                                            .iter()
                                                                            .find(|(sn, _, _)| *sn == target_s)
                                                                            .or_else(|| seasons_data.first())
                                                                            .map(|(_, _, eps)| eps.clone())
                                                                            .unwrap_or_default();
                                                                        active_ep_group_seasons.set(seasons_data);
                                                                        if !picked.is_empty() {
                                                                            state.cinema_watch_episodes.set(picked);
                                                                            state.show_toast("Urutan daftar episode diperbarui");
                                                                        }
                                                                    }
                                                                });
                                                            }
                                                        },
                                                        if can_offer_paired {
                                                            option {
                                                                value: "__paired_auto__",
                                                                selected: select_val == "__paired_auto__",
                                                                "{paired_opt_label}"
                                                            }
                                                        }
                                                        option { value: "", selected: select_val.is_empty(), "Urutan Rilis" }
                                                        for grp in ep_groups.iter() {
                                                            option {
                                                                key: "egrp-{grp.id}",
                                                                value: "{grp.id}",
                                                                selected: select_val == grp.id,
                                                                "{grp.name}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        if seasons_list.len() > 1 && seasons_list.len() <= 5 {
                                            div { class: "cw-season-pills",
                                                for s_num in seasons_list.iter().copied() {
                                                    {
                                                        let tid_opt = item.tmdb_id;
                                                        rsx! {
                                                            button {
                                                                key: "s-{s_num}",
                                                                class: if watch_season == s_num { "cw-season-chip active tnum" } else { "cw-season-chip tnum" },
                                                                onclick: move |_| {
                                                                    state.cinema_watch_season.set(s_num);
                                                                    let cur_grp = active_ep_group_id();
                                                                    let is_paired_now = cur_grp == "__paired_auto__"
                                                                        || tid_opt.is_some_and(|t| *paired_mode_tid.peek() == t);
                                                                    if is_paired_now {
                                                                        if let Some((_, _, geps)) =
                                                                            paired_raw_seasons()
                                                                                .iter()
                                                                                .find(|(sn, _, _)| *sn == s_num)
                                                                        {
                                                                            state.cinema_watch_episodes.set(pair_episodes_two_in_one(geps));
                                                                            return;
                                                                        }
                                                                        if let Some(tid) = tid_opt {
                                                                            let tmdb = (state.tmdb)();
                                                                            spawn(async move {
                                                                                if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                                                    state.cinema_watch_episodes.set(pair_episodes_two_in_one(&eps));
                                                                                }
                                                                            });
                                                                        }
                                                                        return;
                                                                    }
                                                                    if !cur_grp.is_empty()
                                                                        && let Some((_, _, geps)) =
                                                                            active_ep_group_seasons()
                                                                                .iter()
                                                                                .find(|(sn, _, _)| *sn == s_num)
                                                                    {
                                                                        state.cinema_watch_episodes.set(geps.clone());
                                                                        return;
                                                                    }
                                                                    if let Some(tid) = tid_opt {
                                                                        let tmdb = (state.tmdb)();
                                                                        spawn(async move {
                                                                            if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                                                state.cinema_watch_episodes.set(eps);
                                                                            }
                                                                        });
                                                                    }
                                                                },
                                                                "S{s_num}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        if is_anime_watch
                                            && let Some(tid_f) = item.tmdb_id
                                        {
                                            CinemaAnimeFillerSummaryBar {
                                                tmdb_id: tid_f,
                                                compact: true,
                                            }
                                        }
                                    }
                                }
                            }
                            div {
                                id: "cw-side-list",
                                class: "cw-side-list",
                                div {
                                    id: "cw-side-active-slider",
                                    class: "cw-side-active-slider",
                                }
                                if watch_episodes.is_empty() {
                                    if watch_episodes_loading {
                                        for si in 0..5 {
                                            div { key: "skel-ep-{si}", class: "cw-side-ep", style: "pointer-events:none;",
                                                div { class: "skel-block", style: "width:118px;height:66px;border-radius:8px;flex-shrink:0;" }
                                                div { style: "flex:1;display:flex;flex-direction:column;gap:6px;padding-top:4px;",
                                                    div { class: "skel-block", style: "width:78%;height:12px;border-radius:4px;" }
                                                    div { class: "skel-block", style: "width:54%;height:10px;border-radius:4px;" }
                                                }
                                            }
                                        }
                                    } else {
                                        div { style: "padding:14px 4px;color:var(--muted-ink);font-size:12.5px;",
                                            "Daftar episode belum tersedia."
                                        }
                                    }
                                }
                                for (ep_idx, ep) in watch_episodes.iter().enumerate() {
                                    {
                                        let is_cur = item.season == ep.season_number && item.episode == ep.episode_number;
                                        let ep_filler_kind = watch_filler_data.as_ref().and_then(|fd| {
                                            fd.kind_for_episode(
                                                ep.season_number,
                                                ep.episode_number,
                                                ep.tmdb_episode_number,
                                            )
                                        });
                                        if hide_filler_watch
                                            && !is_cur
                                            && ep_filler_kind.is_some_and(savero_core::models::AnimeFillerKind::is_skippable)
                                        {
                                            rsx! {}
                                        } else {
                                        let is_unreleased = !is_cur && ep.is_unreleased_on(&today_ymd);
                                        let is_preloaded_here = !is_cur
                                            && preload_ready
                                            && preload_item_opt.as_ref().is_some_and(|p| {
                                                p.season == ep.season_number
                                                    && p.episode == ep.episode_number
                                            });
                                        let air_label = ep.formatted_air_date_id();
                                        let air_label_click = air_label.clone();
                                        let ep_s = ep.season_number;
                                        let ep_n = ep.episode_number;
                                        let mut next_ep = item.clone();
                                        next_ep.season = ep.season_number;
                                        next_ep.episode = ep.episode_number;
                                        next_ep.start_at_seconds = 0.0;
                                        let ep_cls = if is_cur {
                                            "cw-side-ep active"
                                        } else if is_unreleased {
                                            "cw-side-ep is-unreleased"
                                        } else {
                                            "cw-side-ep"
                                        };
                                        rsx! {
                                            button {
                                                key: "wep-{item.tmdb_id.unwrap_or(0)}-{watch_season}-{ep.id}",
                                                class: "{ep_cls}",
                                                style: "--ep-i:{ep_idx};",
                                                onclick: move |_| {
                                                    if is_unreleased {
                                                        let now_ms = chrono::Utc::now().timestamp_millis();
                                                        let confirmed = unreleased_confirm_ep()
                                                            .is_some_and(|(cs, ce, until)| cs == ep_s && ce == ep_n && now_ms < until);
                                                        if !confirmed {
                                                            unreleased_confirm_ep.set(Some((ep_s, ep_n, now_ms + 6000)));
                                                            if let Some(ref dt) = air_label_click {
                                                                state.show_toast(format!(
                                                                    "Episode {ep_n} belum tayang, rilis {dt} (klik lagi untuk mencoba)"
                                                                ));
                                                            } else {
                                                                state.show_toast(format!(
                                                                    "Episode {ep_n} belum tayang (klik sekali lagi untuk tetap mencoba)"
                                                                ));
                                                            }
                                                            return;
                                                        }
                                                        unreleased_confirm_ep.set(None);
                                                    }
                                                    state.cinema_consecutive_binge_eps.set(0);
                                                    state.open_cinema_player(next_ep.clone(), true);
                                                },
                                                div {
                                                    class: if ep.still_url.is_none() { "cw-side-thumb no-thumb" } else { "cw-side-thumb" },
                                                    if let Some(st) = &ep.still_url {
                                                        img { src: "{st}", loading: "lazy", decoding: "async" }
                                                    }
                                                    if ep.is_paired() {
                                                        span { class: "cw-paired-badge", "2-in-1" }
                                                    }
                                                    if is_cur {
                                                        div { class: "cw-side-playing-badge", title: "Sedang diputar",
                                                            EqualizerBarsSvg { size: 13 }
                                                        }
                                                    } else {
                                                        span { class: "cw-side-ep-num tnum", "{ep.episode_number}" }
                                                        if is_preloaded_here {
                                                            span { class: "cw-side-preload-dot-thumb", title: "Siap diputar instan" }
                                                        }
                                                        if !is_unreleased {
                                                            span { class: "cw-side-hover-play",
                                                                SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                                            }
                                                        }
                                                    }
                                                }
                                                div { class: "cw-side-ep-meta",
                                                    div { class: "cw-side-ep-top",
                                                        span {
                                                            class: if is_cur { "cw-side-ep-title active truncate" } else { "cw-side-ep-title truncate" },
                                                            "{ep.name}"
                                                        }
                                                        if let Some(fk) = ep_filler_kind {
                                                            CinemaAnimeFillerBadge { kind: fk, icon_only: true }
                                                        }
                                                        if let Some(rt) = ep.runtime {
                                                            span { class: "cw-side-ep-dur tnum", "{rt}m" }
                                                        }
                                                    }
                                                    if is_unreleased {
                                                        if let Some(dt) = &air_label {
                                                            span { class: "cw-side-ep-release tnum", "Tayang {dt}" }
                                                        }
                                                    } else if !ep.overview.trim().is_empty() {
                                                        span { class: "cw-side-ep-desc clamp-2", "{ep.overview}" }
                                                    } else if let Some(dt) = &air_label {
                                                        if ep.still_url.is_none() {
                                                            span { class: "cw-side-ep-release tnum", "Tayang {dt}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        }
                                    }
                                }
                            }
                        } else {
                            // GogoFlix Franchise Collection Panel (e.g. Jumanji, Spider-Man, Dune, Harry Potter)
                            if watch_collection.len() > 1 {
                                div { class: "cw-side-head",
                                    span { class: "cw-side-title truncate",
                                        "{watch_detail.as_ref().and_then(|d| d.collection_name.as_deref()).unwrap_or(\"Koleksi Film\")}"
                                    }
                                    span { class: "cw-side-count tnum", "{watch_collection.len()} film" }
                                }
                                div { class: "cw-side-list cw-collection-list",
                                    for (col_idx, col) in watch_collection.iter().enumerate() {
                                        {
                                            let is_cur = Some(col.tmdb_id) == item.tmdb_id;
                                            let picked = col.clone();
                                            let cls = if is_cur {
                                                "cw-side-ep ep-collide-in active"
                                            } else {
                                                "cw-side-ep ep-collide-in"
                                            };
                                            rsx! {
                                                button {
                                                    key: "scol-{col.tmdb_id}",
                                                    class: "{cls}",
                                                    style: "--ep-i:{col_idx};",
                                                    onclick: move |_| {
                                                        if !is_cur {
                                                            state.cinema_consecutive_binge_eps.set(0);
                                                            state.open_cinema_player(picked.to_playback_item(), false);
                                                        }
                                                    },
                                                    div { class: "cw-side-thumb",
                                                        if let Some(u) = col.card_backdrop_url().or_else(|| col.poster_url()) {
                                                            img { src: "{u}", loading: "lazy", decoding: "async" }
                                                        }
                                                        if is_cur {
                                                            div { class: "cw-side-playing-badge",
                                                                EqualizerBarsSvg { size: 13 }
                                                            }
                                                        } else {
                                                            span { class: "cw-side-ep-num tnum", "{col_idx + 1}" }
                                                            span { class: "cw-side-hover-play",
                                                                SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                                            }
                                                        }
                                                    }
                                                    div { class: "cw-side-ep-meta",
                                                        span {
                                                            class: if is_cur { "cw-side-ep-title active truncate" } else { "cw-side-ep-title truncate" },
                                                            "{col.title}"
                                                        }
                                                        div { class: "cw-side-ep-desc tnum",
                                                            if let Some(y) = col.release_year { span { "{y}" } }
                                                            if col.vote_average > 0.0 {
                                                                span { class: "cw-side-ep-star",
                                                                    SvgIcon { path: ICON_STAR, size: 10, filled: true, color: "#A1A1AA".to_owned() }
                                                                    "{col.vote_average:.1}"
                                                                }
                                                            }
                                                        }
                                                        if is_cur {
                                                            span { class: "cw-side-now-tag", "Sedang diputar" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            div { class: "cw-side-head",
                                span { class: "cw-side-title", "Tontonan Serupa" }
                                span { class: "cw-side-count tnum", "{watch_related.len().min(10)}" }
                            }
                            div { class: "cw-side-list",
                                for (rel_idx, rel) in watch_related.iter().take(10).enumerate() {
                                    {
                                        let picked = rel.clone();
                                        let base_i = if watch_collection.len() > 1 { watch_collection.len() } else { 0 };
                                        rsx! {
                                            button {
                                                key: "srel-{rel.tmdb_id}",
                                                class: "cw-side-ep ep-collide-in",
                                                style: "--ep-i:{base_i + rel_idx};",
                                                onclick: move |_| {
                                                    state.cinema_consecutive_binge_eps.set(0);
                                                    state.open_cinema_player(picked.to_playback_item(), false);
                                                },
                                                div { class: "cw-side-thumb",
                                                    if let Some(u) = rel.card_backdrop_url().or_else(|| rel.poster_url()) {
                                                        img { src: "{u}", loading: "lazy", decoding: "async" }
                                                    }
                                                    span { class: "cw-side-hover-play",
                                                        SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                                    }
                                                }
                                                div { class: "cw-side-ep-meta",
                                                    span { class: "cw-side-ep-title truncate", "{rel.title}" }
                                                    div { class: "cw-side-ep-desc tnum",
                                                        span { class: "cw-side-ep-star",
                                                            SvgIcon { path: ICON_STAR, size: 10, filled: true, color: "#A1A1AA".to_owned() }
                                                            "{rel.vote_average:.1}"
                                                        }
                                                        if let Some(y) = rel.release_year { span { "{y}" } }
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

            // YouTube-Style Full-Bleed Ambient Blurred Theater Backdrop Band
            // (placed AFTER child 0 so iframe NEVER remounts; live video edge-colors smoothly
            // interpolate on GPU via CSS `@property --savero-amb-l/r/c` with episode-still fallback!)
            if is_theater && !is_fullscreen {
                div {
                    id: "cw-theater-backdrop",
                    class: "cw-theater-backdrop",
                    if let Some(ref bg) = player_clean_backdrop {
                        img { class: "cw-theater-ambient-img", src: "{bg}", alt: "" }
                    }
                    div { class: "cw-theater-live-glow" }
                    div { class: "cw-theater-ambient-scrim" }
                }
            }
        }
    }
}
