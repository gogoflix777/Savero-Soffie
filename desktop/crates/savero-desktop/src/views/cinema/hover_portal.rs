use super::*;

/// Shared Continuous-Trailer Portal handling BOTH:
/// 1) Netflix Floating Hover Card (`HoverStep2` at exact unscaled card rect, zero clipping inside `.atv-rail`!)
/// 2) Netflix Floating Preview Modal (`PreviewModal` matching Image 5: continuous trailer + Logo + Actions +
///    2-column info + Episodes w/ Season Dropdown for Series/Anime OR More Like This 3-col grid for Movies!)
/// Because the YouTube `<iframe key="shared-yt-{yt}">` stays mounted across Hover -> Modal on the same key,
/// the trailer plays continuously from the exact same second with ZERO black screen and ZERO reload!
#[component]
pub(super) fn CinemaContinuousPortal(on_toggle_list: EventHandler<CinemaCatalogItem>) -> Element {
    let mut state = use_context::<AppState>();
    let mut selected_season = use_signal(|| 1i32);
    let mut season_episodes = use_signal(Vec::<CinemaEpisodeItem>::new);
    let mut hydrated_modal_tid = use_signal(|| 0i64);
    let mut comment_draft = use_signal(String::new);
    let mut yt_pool_armed = use_signal(|| false);

    // Defer warming the hidden YouTube Hot Pool iframe for 2.6s after mount (and skip while player
    // is active) so app startup & first Cinema Home scroll run at 100% locked VSync with 0 JS parse spikes!
    use_future(move || async move {
        tokio::time::sleep(std::time::Duration::from_millis(2600)).await;
        if state.active_playback.peek().is_none() {
            yt_pool_armed.set(true);
        }
    });

    let portal_opt = (state.cinema_portal)();
    let detail_opt = (state.detail_modal)();
    let detail_related = (state.detail_related)();
    let detail_comments = (state.detail_comments)();
    let active_playback_open = (state.active_playback)().is_some();
    let local_port = (state.local_port)();
    let is_preview_env = std::env::var("SAVERO_UI_PREVIEW")
        .ok()
        .is_some_and(|v| !v.trim().is_empty());

    let hover_trailer_enabled = state.prefs.read().hover_trailer_enabled;
    // Resolve active YouTube trailer key for Hot Pool dispatch (ZERO iframe cold-boot across cards!)
    let (active_yt_vid, active_yt_muted, portal_tid_track, portal_gen_track) =
        if let Some(ref p) = portal_opt {
            let allow_yt = p.mode == CinemaPortalMode::PreviewModal || hover_trailer_enabled;
            let art_hit = state
                .card_artworks
                .read()
                .get(&(p.item.media_type, p.item.tmdb_id))
                .cloned();
            let det_hit = detail_opt
                .as_ref()
                .filter(|d| d.tmdb_id == p.item.tmdb_id && d.media_type == p.item.media_type);
            let yt = if allow_yt {
                det_hit
                    .and_then(|d| d.trailer_youtube_key.clone())
                    .or_else(|| p.item.trailer_youtube_key.clone())
                    .or_else(|| art_hit.and_then(|a| a.trailer_youtube_key))
                    .unwrap_or_default()
            } else {
                String::new()
            };
            (yt, p.trailer_muted, p.item.tmdb_id, p.hover_generation)
        } else {
            (String::new(), true, 0i64, 0u64)
        };
    let is_closing = (state.cinema_portal_closing)();
    let mut last_pool_vid = use_signal(String::new);
    let active_yt_vid_eff = active_yt_vid.clone();

    // Global 60fps Pointer Hit-Test Guard: guarantees hover card ALWAYS closes smoothly when mouse
    // leaves the padded hover card rect (>75ms) OR enters a rail edge arrow button (< / >), even if
    // Chromium skipped mouseenter/mouseleave on a newly positioned fixed element!
    use_future(move || async move {
        let mut eval = document::eval(
            r#"
            (function() {
              if (window.__saveroHoverGuardMove) {
                window.removeEventListener('mousemove', window.__saveroHoverGuardMove, { passive: true });
              }
              if (window.__saveroHoverGuardWinLeave) {
                document.documentElement.removeEventListener('mouseleave', window.__saveroHoverGuardWinLeave);
              }
              if (window.__saveroPortalModalEsc) {
                window.removeEventListener('keydown', window.__saveroPortalModalEsc, true);
              }
              var leaveTimer = null;
              var rafPending = false;
              var lastX = -999, lastY = -999;
              function cancelLeave() {
                if (leaveTimer) { clearTimeout(leaveTimer); leaveTimer = null; }
              }
              window.__saveroForceCloseHover = function() {
                cancelLeave();
                dioxus.send('close');
              };
              function checkPointer() {
                rafPending = false;
                var sh = document.querySelector('.nf-portal-shell.is-step2:not(.is-closing)');
                if (!sh) { cancelLeave(); return; }
                var topEl = document.elementFromPoint(lastX, lastY);
                if (topEl && topEl.closest && topEl.closest('.atv-edge-btn, .atv-arrow-btn')) {
                  cancelLeave();
                  dioxus.send('close');
                  return;
                }
                var r = sh.getBoundingClientRect();
                var pad = 4;
                var inside = lastX >= r.left - pad && lastX <= r.right + pad && lastY >= r.top - pad && lastY <= r.bottom + pad;
                if (inside) {
                  cancelLeave();
                } else if (!leaveTimer) {
                  leaveTimer = setTimeout(function() {
                    leaveTimer = null;
                    var sh2 = document.querySelector('.nf-portal-shell.is-step2:not(.is-closing)');
                    if (!sh2) return;
                    var r2 = sh2.getBoundingClientRect();
                    var stillIn = lastX >= r2.left - pad && lastX <= r2.right + pad && lastY >= r2.top - pad && lastY <= r2.bottom + pad;
                    if (!stillIn) dioxus.send('close');
                  }, 55);
                }
              }
              window.__saveroHoverGuardMove = function(e) {
                lastX = e.clientX;
                lastY = e.clientY;
                if (!rafPending) {
                  rafPending = true;
                  requestAnimationFrame(checkPointer);
                }
              };
              window.__saveroHoverGuardWinLeave = function() {
                cancelLeave();
                if (document.querySelector('.nf-portal-shell.is-step2:not(.is-closing)')) {
                  dioxus.send('close');
                }
              };
              window.__saveroPortalModalEsc = function(e) {
                if (e.key === 'Escape' && document.querySelector('.nf-portal-layer.modal-open:not(.is-closing)')) {
                  e.preventDefault();
                  e.stopPropagation();
                  dioxus.send('close_modal');
                }
              };
              window.addEventListener('mousemove', window.__saveroHoverGuardMove, { passive: true });
              document.documentElement.addEventListener('mouseleave', window.__saveroHoverGuardWinLeave);
              window.addEventListener('keydown', window.__saveroPortalModalEsc, true);
            })();
            "#,
        );
        while let Ok(cmd) = eval.recv::<String>().await {
            if cmd == "close" {
                state.close_hover_portal_animated();
            } else if cmd == "close_modal" {
                state.close_cinema_portal_animated();
            }
        }
    });

    // Hover open/close animations are driven synchronously on Frame 0 by GPU-composited
    // dual-slot CSS keyframes (`is-bloom-a` / `is-bloom-b` toggled by `hover_generation % 2`)
    // — ZERO async IPC delay, ZERO 1-frame full-size flash, and identical spring replay on every card!

    use_effect(use_reactive!(|(
        active_yt_vid_eff,
        active_yt_muted,
        portal_tid_track,
        portal_gen_track,
        is_closing,
        active_playback_open,
    )| {
        let _ = portal_gen_track;
        if active_playback_open
            || portal_tid_track == 0
            || is_closing
            || active_yt_vid_eff.is_empty()
        {
            if !last_pool_vid.peek().is_empty() {
                last_pool_vid.set(String::new());
            }
            let _ = document::eval(
                "var s=document.getElementById('nf-portal-media-stage');if(s){s.classList.remove('trailer-ready');}\
                 if(window.__saveroYtPoolStop){window.__saveroYtPoolStop();}",
            );
            return;
        }
        let changed = *last_pool_vid.peek() != active_yt_vid_eff;
        if changed {
            last_pool_vid.set(active_yt_vid_eff.clone());
            let _ = document::eval(
                "var s=document.getElementById('nf-portal-media-stage');if(s){s.classList.remove('trailer-ready');}",
            );
        }
        let safe_vid: String = active_yt_vid_eff
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
            .take(20)
            .collect();
        let muted_js = if active_yt_muted { "true" } else { "false" };
        if !safe_vid.is_empty() {
            let _ = document::eval(&format!(
                "window.__saveroYtPoolLoad && window.__saveroYtPoolLoad('{safe_vid}', {muted_js}, 0);"
            ));
        }
    }));

    // Sync seasons/episodes cleanly whenever PreviewModal hydrates a new title
    let det_tid = detail_opt.as_ref().map(|d| d.tmdb_id).unwrap_or(0);
    let det_ep_count = detail_opt.as_ref().map(|d| d.episodes.len()).unwrap_or(0);
    let det_first_s = detail_opt
        .as_ref()
        .and_then(|d| d.seasons.first().copied())
        .unwrap_or(1);
    let det_eps_snap = detail_opt
        .as_ref()
        .map(|d| d.episodes.clone())
        .unwrap_or_default();
    let det_is_tv = detail_opt
        .as_ref()
        .is_some_and(|d| d.media_type != CinemaMediaType::Movie);

    use_effect(use_reactive!(|(det_tid, det_ep_count, det_first_s)| {
        if det_tid == 0 {
            hydrated_modal_tid.set(0);
            season_episodes.set(Vec::new());
            return;
        }
        if hydrated_modal_tid() != det_tid {
            hydrated_modal_tid.set(det_tid);
            selected_season.set(det_first_s);
            season_episodes.set(det_eps_snap.clone());
            if det_ep_count == 0 && det_is_tv {
                let tmdb = (state.tmdb)();
                spawn(async move {
                    if let Ok(eps) = tmdb.fetch_season_episodes(det_tid, det_first_s).await
                        && hydrated_modal_tid.try_read().is_ok_and(|g| *g == det_tid)
                        && let Ok(mut guard) = season_episodes.try_write()
                    {
                        *guard = eps;
                    }
                });
            }
        } else if det_ep_count > 0 && season_episodes().is_empty() {
            selected_season.set(det_first_s);
            season_episodes.set(det_eps_snap.clone());
        }
    }));

    let pool_allowed = !is_preview_env || std::env::var("SAVERO_TEST_YT_POOL").is_ok();
    let mount_yt_pool = local_port > 0
        && !active_playback_open
        && (portal_opt.is_some() || !active_yt_vid.is_empty() || (pool_allowed && yt_pool_armed()));
    let pool_url = state.yt_trailer_pool_url();

    let is_idle = portal_opt.is_none();
    if is_idle && !mount_yt_pool {
        return rsx! {};
    }

    let (
        layer_cls,
        shell_cls,
        shell_style,
        portal_rail_id,
        portal_tid_attr,
        yt_attr,
        is_modal_flag,
        base_poster_bg_top,
        poster_bg_top,
        aura_bg_top,
        has_titled_poster_top,
        det_title_top,
        item_play_media_opt,
    ) = if let Some(ref portal) = portal_opt {
        let item = &portal.item;
        let mode = portal.mode;
        let is_modal = mode == CinemaPortalMode::PreviewModal;
        let art = state
            .card_artworks
            .read()
            .get(&(item.media_type, item.tmdb_id))
            .cloned();
        let det_ref = detail_opt
            .as_ref()
            .filter(|d| d.tmdb_id == item.tmdb_id && d.media_type == item.media_type);
        let titled_bg_hit = item
            .titled_backdrop_url
            .clone()
            .or_else(|| art.as_ref().and_then(|a| a.titled_backdrop_url.clone()));
        let has_titled_poster = !is_modal && titled_bg_hit.is_some();
        let base_poster_bg = item.card_backdrop_url().or_else(|| item.poster_url());
        let poster_bg = if is_modal {
            det_ref
                .and_then(|d| d.backdrop_url.clone())
                .or_else(|| item.backdrop_url())
                .or_else(|| titled_bg_hit.clone())
                .or_else(|| item.poster_url())
        } else {
            titled_bg_hit.or_else(|| item.card_backdrop_url())
        };
        let aura_bg = item.thumb_backdrop_url().or_else(|| poster_bg.clone());
        let target_w = (portal.card_width * 1.24).clamp(336.0, 384.0);
        let center_x = portal.card_left + portal.card_width * 0.5;
        let clamped_left = (center_x - target_w * 0.5)
            .clamp(18.0, (portal.viewport_w - target_w - 18.0).max(18.0));
        let est_h = target_w * 9.0 / 16.0 + 134.0;
        let clamped_top =
            (portal.card_top - 26.0).clamp(62.0, (portal.viewport_h - est_h - 18.0).max(62.0));
        // Match the resting hovered `.atv-16x9-media` visual box (`scale(1.035) translateY(-3px)`)
        // to the exact sub-pixel so Frame 0 has ZERO jump or shrink snap!
        let rest_hover_w = portal.card_width * 1.035;
        let rest_hover_top = portal.card_top - (portal.card_height * 0.0175) - 3.0;
        let flip_sx = (rest_hover_w / target_w).clamp(0.65, 1.0);
        let flip_dx = center_x - (clamped_left + target_w * 0.5);
        let flip_dy = rest_hover_top - clamped_top;
        let sh_style = if is_modal {
            String::new()
        } else {
            format!(
                "left:{clamped_left:.1}px;top:{clamped_top:.1}px;width:{target_w:.1}px;--flip-dx:{flip_dx:.1}px;--flip-dy:{flip_dy:.1}px;--flip-sx:{flip_sx:.4};"
            )
        };
        let sh_cls = match (mode, is_closing) {
            (CinemaPortalMode::HoverStep2, true) => "nf-portal-shell is-step2 is-closing",
            (CinemaPortalMode::HoverStep2, false) => {
                if portal.bloom_toggle {
                    "nf-portal-shell is-step2 is-bloom-a"
                } else {
                    "nf-portal-shell is-step2 is-bloom-b"
                }
            }
            (CinemaPortalMode::PreviewModal, true) => "nf-portal-shell is-modal is-closing",
            (CinemaPortalMode::PreviewModal, false) => "nf-portal-shell is-modal",
        };
        let ly_cls = if is_modal {
            if is_closing {
                "nf-portal-layer modal-open is-closing"
            } else {
                "nf-portal-layer modal-open"
            }
        } else {
            "nf-portal-layer"
        };
        let mut pb = item.to_playback_item();
        if let Some(d) = det_ref {
            pb.imdb_id = d.imdb_id.clone();
            pb.total_seasons = d.total_seasons;
            pb.total_episodes = d.total_episodes;
            pb.season = selected_season().max(1);
        }
        let det_title = det_ref
            .map(|d| d.title.as_str())
            .unwrap_or(&item.title)
            .to_owned();
        (
            ly_cls,
            sh_cls,
            sh_style,
            portal.rail_id.clone(),
            item.tmdb_id,
            active_yt_vid.clone(),
            is_modal,
            base_poster_bg,
            poster_bg,
            aura_bg,
            has_titled_poster,
            det_title,
            Some(pb),
        )
    } else {
        (
            "nf-portal-layer is-idle",
            "nf-portal-shell is-idle",
            String::new(),
            String::new(),
            0i64,
            String::new(),
            false,
            None,
            None,
            None,
            false,
            String::new(),
            None,
        )
    };

    // Full active portal derived bindings (populated when portal_opt is Some)
    let active_portal_data = portal_opt.map(|portal| {
        let item = portal.item.clone();
        let mode = portal.mode;
        let is_modal = mode == CinemaPortalMode::PreviewModal;
        let is_step2 = mode == CinemaPortalMode::HoverStep2;
        let is_muted = portal.trailer_muted;
        let art = state
            .card_artworks
            .read()
            .get(&(item.media_type, item.tmdb_id))
            .cloned();
        let det_ref = detail_opt
            .as_ref()
            .filter(|d| d.tmdb_id == item.tmdb_id && d.media_type == item.media_type);
        let logo_url = det_ref
            .and_then(|d| d.logo_url.clone())
            .or_else(|| item.logo_url.clone())
            .or_else(|| art.as_ref().and_then(|a| a.logo_url.clone()));
        let trailer_key = det_ref
            .and_then(|d| d.trailer_youtube_key.clone())
            .or_else(|| item.trailer_youtube_key.clone())
            .or_else(|| art.as_ref().and_then(|a| a.trailer_youtube_key.clone()));
        let cert_badge = det_ref
            .and_then(|d| d.certification.clone())
            .or_else(|| art.as_ref().and_then(|a| a.certification.clone()));
        let runtime_min = det_ref
            .and_then(|d| d.runtime_minutes)
            .or_else(|| art.as_ref().and_then(|a| a.runtime_minutes));
        let seasons_cnt = det_ref
            .and_then(|d| d.total_seasons)
            .or_else(|| art.as_ref().and_then(|a| a.seasons_count));
        let duration_badge = if item.media_type != CinemaMediaType::Movie {
            seasons_cnt
                .filter(|&s| s > 0)
                .map(|s| format!("{s} Season"))
                .unwrap_or_else(|| item.media_type.label().to_owned())
        } else if let Some(m) = runtime_min.filter(|&m| m > 0) {
            if m >= 60 {
                format!("{}j {}m", m / 60, m % 60)
            } else {
                format!("{m}m")
            }
        } else {
            "Film".to_owned()
        };
        let pref_g: Vec<i32> = state
            .my_list
            .read()
            .iter()
            .flat_map(|m| m.genre_ids.iter().copied())
            .collect();
        let cur_mood = (state.cinema_selected_mood)()
            .unwrap_or_else(|| CinemaMoodPreset::from_couple_mood_slug(&state.my_mood.read()));
        let match_pct = compute_couple_match_pct(&item, &pref_g, Some(cur_mood));
        let mood_tags = derive_mood_tags(&item);
        let in_list = state
            .my_list
            .read()
            .iter()
            .any(|m| m.tmdb_id == item.tmdb_id && m.media_type == item.media_type);
        let mut item_play = item.to_playback_item();
        if let Some(d) = det_ref {
            item_play.imdb_id = d.imdb_id.clone();
            item_play.total_seasons = d.total_seasons;
            item_play.total_episodes = d.total_episodes;
            item_play.season = selected_season().max(1);
        }
        let det_title = det_ref
            .map(|d| d.title.as_str())
            .unwrap_or(&item.title)
            .to_owned();
        let det_overview = det_ref
            .map(|d| d.overview.as_str())
            .filter(|s| !s.is_empty())
            .unwrap_or(&item.overview)
            .to_owned();
        let det_genres: Vec<String> = det_ref
            .map(|d| d.genres.clone())
            .filter(|g| !g.is_empty())
            .or_else(|| art.as_ref().map(|a| a.genres.clone()))
            .unwrap_or_default();
        let det_cast = det_ref.map(|d| d.cast.clone()).unwrap_or_default();
        let det_directors = det_ref.map(|d| d.directors.clone()).unwrap_or_default();
        let det_studios = det_ref.map(|d| d.studios.clone()).unwrap_or_default();
        let det_networks = det_ref.map(|d| d.networks.clone()).unwrap_or_default();
        let det_seasons = det_ref
            .map(|d| d.seasons.clone())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| {
                if item.media_type != CinemaMediaType::Movie {
                    vec![1]
                } else {
                    Vec::new()
                }
            });
        let det_year = det_ref.and_then(|d| d.release_year).or(item.release_year);
        let theatrical_entry: Option<CinemaTheatricalEntry> = (item.media_type
            == CinemaMediaType::Movie)
            .then(|| state.theatrical_id_map.read().get(&item.tmdb_id).cloned())
            .flatten();
        let ep_new_badge = item.latest_episode_badge();
        let quality_badge = theatrical_entry
            .as_ref()
            .map(|t| t.quality_label.clone())
            .filter(|q| !q.trim().is_empty())
            .or_else(|| item.quality_label.clone())
            .or_else(|| det_ref.and_then(|d| d.quality_label.clone()))
            .unwrap_or_else(|| "HD".to_owned());
        let quality_is_cam = quality_badge.to_ascii_lowercase().contains("cam")
            || theatrical_entry.as_ref().is_some_and(|t| t.likely_cam)
            || det_ref.is_some_and(|d| d.likely_cam);
        let tix_booking_url = theatrical_entry
            .as_ref()
            .map(CinemaTheatricalEntry::effective_tix_url)
            .or_else(|| {
                quality_is_cam.then(|| CinemaTheatricalEntry::TIX_SEMARANG_HOME.to_owned())
            });
        let is_anime_series = det_ref
            .map(savero_core::models::CinemaTitleDetail::is_anime_series)
            .unwrap_or(item.media_type == CinemaMediaType::Anime);
        let hide_filler_pref = state.prefs.read().hide_anime_filler;
        let filler_data_opt = is_anime_series
            .then(|| state.anime_filler_cache.read().get(&item.tmdb_id).cloned())
            .flatten();
        (
            item,
            is_modal,
            is_step2,
            is_muted,
            logo_url,
            trailer_key,
            cert_badge,
            duration_badge,
            match_pct,
            mood_tags,
            in_list,
            item_play,
            det_title,
            det_overview,
            det_genres,
            det_cast,
            det_directors,
            det_studios,
            det_networks,
            det_seasons,
            det_year,
            theatrical_entry,
            ep_new_badge,
            quality_badge,
            quality_is_cam,
            tix_booking_url,
            is_anime_series,
            hide_filler_pref,
            filler_data_opt,
        )
    });

    rsx! {
        div {
            class: "{layer_cls}",
            tabindex: if is_modal_flag { "0" } else { "-1" },
            onkeydown: move |ev| {
                if is_modal_flag && ev.key() == Key::Escape {
                    state.close_cinema_portal_animated();
                }
            },
            onclick: move |_| {
                if is_modal_flag {
                    state.close_cinema_portal_animated();
                }
            },
            div {
                class: "{shell_cls}",
                style: "{shell_style}",
                "data-rail-id": "{portal_rail_id}",
                "data-portal-tid": "{portal_tid_attr}",
                onclick: move |ev| ev.stop_propagation(),
                onwheel: move |_| {
                    if !is_modal_flag && !is_idle {
                        state.close_hover_portal_animated();
                    }
                },
                onmouseleave: move |_| {
                    if !is_modal_flag && !is_idle {
                        state.close_hover_portal_animated();
                    }
                },

                // Ambient Artwork Halo Aura (w300 downscaled 9x lighter GPU blur + pure box-shadow elevation!)
                div { class: "nf-portal-elevation" }
                div { class: "nf-portal-aura", "aria-hidden": "true",
                    if let Some(bg) = &aura_bg_top {
                        img { class: "nf-portal-aura-img", src: "{bg}", alt: "", decoding: "async" }
                    }
                }

                // Inner Clipped Surface (silky clip-path spring unfold + crisp 1px inner hairline!)
                div { class: "nf-portal-card-inner",

                // ONE invariant 16:9 Trailer / Artwork Stage (Hot Pool iframe NEVER unmounts across Idle <-> Hover <-> Modal!)
                div {
                    id: "nf-portal-media-stage",
                    class: if has_titled_poster_top { "nf-portal-media has-titled-poster" } else { "nf-portal-media" },
                    "data-yt-vid": "{yt_attr}",
                    onclick: move |_| {
                        if !is_modal_flag
                            && let Some(pb) = item_play_media_opt.clone()
                        {
                            let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                            state.cinema_consecutive_binge_eps.set(0);
                            state.open_cinema_player(pb, false);
                        }
                    },
                    // Keep already-cached base backdrop underneath so upgrading to a freshly-fetched
                    // titled backdrop NEVER flashes an empty dark frame while the JPEG decodes!
                    if let Some(base_bg) = &base_poster_bg_top
                        && poster_bg_top.as_deref() != Some(base_bg.as_str())
                    {
                        img { class: "nf-portal-bg", src: "{base_bg}", alt: "" }
                    }
                    if let Some(bg) = &poster_bg_top {
                        img { class: "nf-portal-bg", src: "{bg}", alt: "{det_title_top}" }
                    }
                    if mount_yt_pool {
                        iframe {
                            id: "yt-shared-portal-trailer",
                            class: "nf-portal-yt-iframe",
                            src: "{pool_url}",
                            allow: "autoplay; encrypted-media",
                        }
                    }
                    div { class: if is_modal_flag { "nf-portal-scrim modal" } else { "nf-portal-scrim" } }

                    if let Some((
                        item_m,
                        is_modal,
                        is_step2,
                        is_muted,
                        logo_url,
                        trailer_key,
                        _,
                        _,
                        _,
                        mood_tags_m,
                        in_list_m,
                        item_play_m,
                        det_title_m,
                        _,
                        _,
                        _,
                        _,
                        _,
                        _,
                        _,
                        _,
                        _,
                        _,
                        _,
                        _,
                        tix_booking_url_m,
                        _,
                        _,
                        _,
                    )) = active_portal_data.clone()
                    {
                        {
                            let item_play = item_play_m.clone();
                            let item_play_together = item_play_m;
                            let item_for_ml = item_m.clone();
                            let item_for_share = item_m.clone();
                            let mood_tags_share = mood_tags_m.join(", ");
                            let det_title = det_title_m;
                            let tix_booking_url = tix_booking_url_m;
                            let item = item_m;
                            let in_list = in_list_m;
                            rsx! {
                    if is_modal {
                        button {
                            class: "nf-modal-close-btn",
                            title: "Tutup (Esc)",
                            onclick: move |ev| {
                                ev.stop_propagation();
                                state.close_cinema_portal_animated();
                            },
                            SvgIcon { path: ICON_CLOSE, size: 17 }
                        }

                        // Image 5 Hero Lockup: Logo + Action Row + Bottom-Right Mute
                        div { class: "nf-modal-hero-lockup",
                            if let Some(logo) = &logo_url {
                                img { class: "nf-modal-logo", src: "{logo}", alt: "{det_title}" }
                            } else {
                                h2 { class: "nf-modal-title", "{det_title}" }
                            }

                            div { class: "nf-modal-hero-actions",
                                button {
                                    class: "atv-btn-white",
                                    style: "height:40px;padding:0 22px;font-size:14px;border-radius:8px;",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.open_cinema_player(item_play.clone(), false);
                                    },
                                    SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                    span { if item.media_type != CinemaMediaType::Movie { "Putar Episode" } else { "Putar" } }
                                }
                                button {
                                    class: "nf-together-cta",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                        state.play_couple_chime();
                                        state.open_cinema_player(item_play_together.clone(), true);
                                    },
                                    SvgIcon { path: ICON_USERS, size: 15 }
                                    span { "Nonton Bareng" }
                                }
                                if let Some(tix_u) = tix_booking_url.clone() {
                                    button {
                                        class: "nf-tix-cta",
                                        title: "Pesan tiket bioskop di TIX ID",
                                        "aria-label": "Pesan tiket bioskop di TIX ID",
                                        onclick: move |ev| {
                                            ev.stop_propagation();
                                            AppState::open_external_url(&tix_u);
                                        },
                                        crate::icons::TixIdLogoSvg { compact: false }
                                    }
                                }
                                button {
                                    class: "nf-circle-action",
                                    title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        on_toggle_list.call(item_for_ml.clone());
                                    },
                                    MorphPlusCheckSvg { checked: in_list, size: 16 }
                                }
                                button {
                                    class: "nf-circle-action",
                                    title: "Bagikan ke Chat Pasangan",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                        let tid = ChatThreadKind::Partner.db_thread_id(me);
                                        let card = ChatRichCard {
                                            kind: "cinema_share".to_owned(),
                                            kicker_left: "Rekomendasi Sinema".to_owned(),
                                            kicker_right: Some(item_for_share.media_type.label().to_owned()),
                                            title: item_for_share.title.clone(),
                                            subtitle: format!("{:.1} ({mood_tags_share})", item_for_share.vote_average),
                                            action_label: Some("Buka di Cinema".to_owned()),
                                            action_target: Some(format!("cinema_share|{}|{}", item_for_share.media_type.as_str(), item_for_share.tmdb_id)),
                                            action_url: item_for_share.backdrop_url(),
                                            cinema_movies: None,
                                        };
                                        let body = format!("Bagikan tontonan: {}", item_for_share.title);
                                        spawn(async move {
                                            if supa.send_chat_message(tid, me, &body, None, Some(&card)).await.is_ok() {
                                                state.reload_chat(&supa, me).await;
                                                state.show_toast("Dibagikan ke chat pasangan");
                                            }
                                        });
                                    },
                                    SvgIcon { path: ICON_SHARE, size: 15 }
                                }
                            }
                        }
                    }

                    // Hover Step 2 Bottom-Left Title Logo Lockup (always crisp even while YouTube trailer plays!)
                    if !is_modal {
                        div { class: "nf-hover-logo-lockup",
                            if let Some(logo) = &logo_url {
                                img { class: "nf-hover-logo", src: "{logo}", alt: "{det_title}" }
                            } else {
                                span { class: "nf-hover-title clamp-2", "{det_title}" }
                            }
                        }
                    }

                    // Bottom-right Mute Circle (shared smoothly between Hover Step 2 & Preview Modal!)
                    if (is_step2 || is_modal) && trailer_key.is_some() {
                        button {
                            class: "nf-portal-mute-btn",
                            title: if is_muted { "Nyalakan suara trailer" } else { "Bisukan trailer" },
                            onclick: move |ev| {
                                ev.stop_propagation();
                                let next_m = !is_muted;
                                if let Some(p) = state.cinema_portal.write().as_mut() {
                                    p.trailer_muted = next_m;
                                }
                                let m_str = if next_m { "true" } else { "false" };
                                let _ = document::eval(&format!(
                                    "window.__saveroYtToggleMute && window.__saveroYtToggleMute('yt-shared-portal-trailer', {m_str});"
                                ));
                            },
                            MorphVolumeSvg { muted: is_muted, size: 14 }
                        }
                    }
                            }
                        }
                    }
                }

                if let Some((
                    item,
                    is_modal,
                    is_step2,
                    _is_muted,
                    _logo_url,
                    _trailer_key,
                    cert_badge,
                    duration_badge,
                    match_pct,
                    mood_tags,
                    in_list,
                    item_play,
                    det_title,
                    det_overview,
                    det_genres,
                    det_cast,
                    det_directors,
                    det_studios,
                    det_networks,
                    det_seasons,
                    det_year,
                    theatrical_entry,
                    ep_new_badge,
                    quality_badge,
                    quality_is_cam,
                    _tix_booking_url,
                    is_anime_series,
                    hide_filler_pref,
                    filler_data_opt,
                )) = active_portal_data
                {
                    {
                        let item_play_drawer = item_play.clone();
                        let item_play_together_drawer = item_play.clone();
                        let item_for_expand_drawer = item.clone();
                        let item_for_ml_drawer = item.clone();
                        let item_for_comment = item_play;
                        let item_tid = item.tmdb_id;
                        rsx! {

                // HOVER STEP 2: Smooth GPU-Synchronized Netflix Metadata Drawer (unfolds on Step 2, folds on exit!)
                if !is_modal {
                    div {
                        class: if is_step2 && !is_closing {
                            "nf-portal-drawer-wrap is-open"
                        } else {
                            "nf-portal-drawer-wrap"
                        },
                        div { class: "nf-portal-drawer-inner",
                            div { class: "nf-portal-drawer",
                                div { class: "nf-drawer-actions",
                                    div { class: "nf-drawer-left",
                                        button {
                                            class: "nf-play-circle",
                                            title: "Putar {det_title}",
                                            onclick: move |ev| {
                                                ev.stop_propagation();
                                                let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                                state.cinema_consecutive_binge_eps.set(0);
                                                state.open_cinema_player(item_play_drawer.clone(), false);
                                            },
                                            SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                        }
                                        button {
                                            class: "nf-circle-action sm",
                                            title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                            onclick: move |ev| {
                                                ev.stop_propagation();
                                                on_toggle_list.call(item_for_ml_drawer.clone());
                                            },
                                            MorphPlusCheckSvg { checked: in_list, size: 14 }
                                        }
                                        button {
                                            class: "nf-circle-action sm",
                                            title: "Nonton Bareng",
                                            onclick: move |ev| {
                                                ev.stop_propagation();
                                                let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                                state.cinema_consecutive_binge_eps.set(0);
                                                state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                                state.play_couple_chime();
                                                state.open_cinema_player(item_play_together_drawer.clone(), true);
                                            },
                                            SvgIcon { path: ICON_USERS, size: 14 }
                                        }
                                    }
                                    button {
                                        class: "nf-circle-action sm nf-expand-btn",
                                        title: "Episode & Selengkapnya",
                                        onclick: move |ev| {
                                            ev.stop_propagation();
                                            state.open_cinema_detail(item_for_expand_drawer.clone());
                                        },
                                        SvgIcon { path: ICON_CHEVRON_DOWN, size: 16 }
                                    }
                                }

                                div { class: "nf-drawer-meta tnum",
                                    span { class: "atv-match-pct", "{match_pct}% Cocok" }
                                    if let Some(cert) = &cert_badge {
                                        span { class: "nf-cert-box", "{cert}" }
                                    }
                                    span { class: "nf-meta-dur", "{duration_badge}" }
                                    span {
                                        class: if quality_is_cam { "nf-quality-pill cam" } else { "nf-quality-pill" },
                                        if quality_is_cam {
                                            SvgIcon { path: ICON_VIDEO, size: 11 }
                                        }
                                        span { "{quality_badge}" }
                                    }
                                    if let Some(ep_lbl) = &ep_new_badge {
                                        span { class: "nf-ep-new-pill",
                                            span { class: "atv-badge-dot" }
                                            span { "{ep_lbl}" }
                                        }
                                    }
                                }

                                div { class: "nf-drawer-tags",
                                    for tag in mood_tags.iter() {
                                        span { class: "nf-drawer-tag-item", "{tag}" }
                                    }
                                }
                            }
                        }
                    }
                }

                // PREVIEW MODAL (Image 5): 2-Column Netflix Info + Episodes Dropdown / More Like This + Comments!
                if is_modal {
                    div { class: "nf-modal-body",
                        // 2-Column Info Grid
                        div { class: "nf-modal-info-grid",
                            div { class: "nf-modal-info-left",
                                div { class: "nf-modal-meta-row tnum",
                                    span { class: "atv-match-pct", "{match_pct}% Cocok" }
                                    if let Some(y) = det_year {
                                        span { "{y}" }
                                    }
                                    span { "{duration_badge}" }
                                    span {
                                        class: if quality_is_cam { "nf-quality-pill cam" } else { "nf-quality-pill" },
                                        if quality_is_cam {
                                            SvgIcon { path: ICON_VIDEO, size: 11 }
                                        }
                                        span { "{quality_badge}" }
                                    }
                                    if theatrical_entry.is_some() {
                                        span { class: "nf-theatrical-pill", title: "Sedang tayang di bioskop Indonesia",
                                            crate::icons::TixIdLogoSvg { compact: true }
                                            span { "Bioskop" }
                                        }
                                    }
                                    if let Some(ep_lbl) = &ep_new_badge {
                                        span { class: "nf-ep-new-pill",
                                            span { class: "atv-badge-dot" }
                                            span { "{ep_lbl}" }
                                        }
                                    }
                                }
                                CinemaMultiScoreStrip {
                                    media_type: item.media_type,
                                    tmdb_id: item.tmdb_id,
                                    tmdb_vote: item.vote_average,
                                    on_open_reviews: Some(EventHandler::new(move |()| {
                                        let _ = document::eval(
                                            "var el=document.getElementById('nf-modal-reviews-sec');if(el){el.scrollIntoView({behavior:'smooth',block:'start'});}"
                                        );
                                    })),
                                }
                                if let Some(cert) = &cert_badge {
                                    div { class: "nf-modal-cert-row",
                                        span { class: "nf-cert-box", "{cert}" }
                                        if !det_genres.is_empty() {
                                            span { class: "nf-cert-note", "{det_genres.iter().take(2).cloned().collect::<Vec<_>>().join(\", \")}" }
                                        }
                                    }
                                }
                                if !det_overview.is_empty() {
                                    p { class: "nf-modal-overview", "{det_overview}" }
                                }
                            }

                            div { class: "nf-modal-info-right",
                                if !det_cast.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Pemeran: " }
                                        for (ci, c) in det_cast.iter().take(4).enumerate() {
                                            {
                                                let cid = c.id;
                                                let cname = c.name.clone();
                                                rsx! {
                                                    span { key: "mkv-c-{ci}-{cid}",
                                                        if ci > 0 { span { class: "nf-meta-k", ", " } }
                                                        if cid > 0 {
                                                            button {
                                                                class: "nf-meta-link",
                                                                onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                    id: cid,
                                                                    name: cname.clone(),
                                                                    prefer_directing: false,
                                                                }),
                                                                "{c.name}"
                                                            }
                                                        } else {
                                                            span { class: "nf-meta-v", "{c.name}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_directors.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k",
                                            if item.media_type == CinemaMediaType::Movie { "Sutradara: " } else { "Kreator / Sutradara: " }
                                        }
                                        for (di, d) in det_directors.iter().take(3).enumerate() {
                                            {
                                                let did = d.id;
                                                let dname = d.name.clone();
                                                rsx! {
                                                    span { key: "mkv-d-{di}-{did}",
                                                        if di > 0 { span { class: "nf-meta-k", ", " } }
                                                        button {
                                                            class: "nf-meta-link",
                                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                id: did,
                                                                name: dname.clone(),
                                                                prefer_directing: true,
                                                            }),
                                                            "{d.name}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_networks.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Network: " }
                                        for (ni, nw) in det_networks.iter().take(3).enumerate() {
                                            {
                                                let nid = nw.id;
                                                let nname = nw.name.clone();
                                                rsx! {
                                                    span { key: "mkv-n-{ni}-{nid}",
                                                        if ni > 0 { span { class: "nf-meta-k", ", " } }
                                                        button {
                                                            class: "nf-meta-link accent",
                                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Network {
                                                                id: nid,
                                                                name: nname.clone(),
                                                            }),
                                                            "{nw.name}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_studios.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Studio: " }
                                        for (si, st) in det_studios.iter().take(3).enumerate() {
                                            {
                                                let sid = st.id;
                                                let sname = st.name.clone();
                                                rsx! {
                                                    span { key: "mkv-s-{si}-{sid}",
                                                        if si > 0 { span { class: "nf-meta-k", ", " } }
                                                        button {
                                                            class: "nf-meta-link",
                                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Studio {
                                                                id: sid,
                                                                name: sname.clone(),
                                                            }),
                                                            "{st.name}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_genres.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Genre: " }
                                        span { class: "nf-meta-v", "{det_genres.join(\", \")}" }
                                    }
                                }
                                div { class: "nf-meta-kv",
                                    span { class: "nf-meta-k", "Nuansa: " }
                                    span { class: "nf-meta-v", "{mood_tags.join(\", \")}" }
                                }
                            }
                        }

                        // SERIES / ANIME: Authentic Image 5 Episodes Section with Season Dropdown!
                        if item.media_type != CinemaMediaType::Movie {
                            section { class: "nf-modal-section",
                                div { class: "nf-ep-header",
                                    h3 { class: "nf-modal-sec-title", "Episode" }
                                    if det_seasons.len() > 1 {
                                        select {
                                            class: "nf-season-select",
                                            value: "{selected_season()}",
                                            onchange: move |ev| {
                                                if let Ok(s_num) = ev.value().parse::<i32>() {
                                                    selected_season.set(s_num);
                                                    let tmdb = (state.tmdb)();
                                                    let tid = item_tid;
                                                    spawn(async move {
                                                        if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                            season_episodes.set(eps);
                                                        }
                                                    });
                                                }
                                            },
                                            for s_num in det_seasons.iter().copied() {
                                                option { key: "ms-{s_num}", value: "{s_num}", "Season {s_num}" }
                                            }
                                        }
                                    } else {
                                        span { class: "nf-season-static tnum", "Season {selected_season()}" }
                                    }
                                }

                                div { class: "nf-ep-subline",
                                    span { "Season {selected_season()}" }
                                    if let Some(cert) = &cert_badge {
                                        span { class: "nf-cert-box", "{cert}" }
                                    }
                                }

                                if is_anime_series {
                                    CinemaAnimeFillerSummaryBar {
                                        tmdb_id: item.tmdb_id,
                                        compact: false,
                                    }
                                }

                                div { class: "nf-ep-list",
                                    if season_episodes().is_empty() {
                                        div { style: "padding:18px 0;color:var(--muted-ink);font-size:13px;display:flex;align-items:center;gap:8px;",
                                            div { class: "spinner", style: "width:14px;height:14px;" }
                                            span { "Memuat daftar episode..." }
                                        }
                                    }
                                    for ep in season_episodes() {
                                        {
                                            let filler_kind = filler_data_opt.as_ref().and_then(|fd| {
                                                fd.kind_for_episode(
                                                    ep.season_number,
                                                    ep.episode_number,
                                                    ep.tmdb_episode_number,
                                                )
                                            });
                                            if hide_filler_pref
                                                && filler_kind.is_some_and(savero_core::models::AnimeFillerKind::is_skippable)
                                            {
                                                rsx! {}
                                            } else {
                                            let today_m = chrono::Local::now().format("%Y-%m-%d").to_string();
                                            let is_unrel = ep.is_unreleased_on(&today_m);
                                            let air_lbl = ep.formatted_air_date_id();
                                            let mut ep_item = item_for_comment.clone();
                                            ep_item.season = ep.season_number;
                                            ep_item.episode = ep.episode_number;
                                            ep_item.start_at_seconds = 0.0;
                                            let ep_row_id = format!("nf-ep-row-{}", ep.id);
                                            let ep_row_click = ep_row_id.clone();
                                            rsx! {
                                                button {
                                                    key: "mep-{ep.id}",
                                                    id: "{ep_row_id}",
                                                    class: if is_unrel { "nf-ep-row is-unreleased" } else { "nf-ep-row" },
                                                    onclick: move |_| {
                                                        let _ = document::eval(&format!(
                                                            "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('{ep_row_click}');"
                                                        ));
                                                        state.cinema_consecutive_binge_eps.set(0);
                                                        state.open_cinema_player(ep_item.clone(), false);
                                                    },
                                                    span { class: "nf-ep-num tnum", "{ep.episode_number}" }
                                                    div {
                                                        class: if ep.still_url.is_none() { "nf-ep-thumb no-thumb" } else { "nf-ep-thumb" },
                                                        if let Some(st) = &ep.still_url {
                                                            img { src: "{st}", loading: "lazy", decoding: "async" }
                                                        }
                                                        if !is_unrel {
                                                            span { class: "nf-ep-play-badge",
                                                                SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                                            }
                                                        }
                                                    }
                                                    div { class: "nf-ep-copy",
                                                        div { class: "nf-ep-copy-top",
                                                            span { class: "nf-ep-name truncate", "{ep.name}" }
                                                            if let Some(fk) = filler_kind {
                                                                CinemaAnimeFillerBadge { kind: fk, icon_only: true }
                                                            }
                                                            if let Some(rt) = ep.runtime {
                                                                span { class: "nf-ep-rt tnum", "{rt}m" }
                                                            }
                                                        }
                                                        if is_unrel {
                                                            if let Some(dt) = &air_lbl {
                                                                p { class: "nf-ep-release tnum", "Tayang {dt}" }
                                                            }
                                                        } else if !ep.overview.trim().is_empty() {
                                                            p { class: "nf-ep-overview clamp-2", "{ep.overview}" }
                                                        } else if let Some(dt) = &air_lbl {
                                                            if ep.still_url.is_none() {
                                                                p { class: "nf-ep-release tnum", "Tayang {dt}" }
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
                        } else if !detail_related.is_empty() {
                            // MOVIES: Authentic Netflix 3-Column "Tontonan Serupa" Grid
                            section { class: "nf-modal-section",
                                h3 { class: "nf-modal-sec-title", "Tontonan Serupa" }
                                div { class: "nf-more-grid",
                                    for rel in detail_related.iter().take(6) {
                                        {
                                            let rel_pick = rel.clone();
                                            let rel_ml = rel.clone();
                                            let rel_in_list = state.my_list.read().iter().any(|m| m.tmdb_id == rel.tmdb_id);
                                            let rel_art = (rel.titled_backdrop_url.is_none() || rel.logo_url.is_none())
                                                .then(|| {
                                                    state
                                                        .card_artworks
                                                        .peek()
                                                        .get(&(rel.media_type, rel.tmdb_id))
                                                        .cloned()
                                                })
                                                .flatten();
                                            let rel_titled_bg = rel
                                                .titled_backdrop_url
                                                .clone()
                                                .or_else(|| rel_art.as_ref().and_then(|a| a.titled_backdrop_url.clone()));
                                            let rel_logo = rel
                                                .logo_url
                                                .clone()
                                                .or_else(|| rel_art.as_ref().and_then(|a| a.logo_url.clone()));
                                            let rel_has_titled = rel_titled_bg.is_some();
                                            let rel_img = rel_titled_bg
                                                .or_else(|| rel.card_backdrop_url())
                                                .or_else(|| rel.poster_url());
                                            rsx! {
                                                div {
                                                    key: "mrel-{rel.tmdb_id}",
                                                    class: "nf-more-card",
                                                    onclick: move |_| state.open_cinema_detail(rel_pick.clone()),
                                                    div { class: "nf-more-thumb",
                                                        if let Some(bg) = rel_img {
                                                            img { src: "{bg}", alt: "{rel.title}", loading: "lazy", decoding: "async" }
                                                        }
                                                        if !rel_has_titled {
                                                            div { class: "nf-more-thumb-scrim" }
                                                            if let Some(lg) = &rel_logo {
                                                                img { class: "nf-more-logo-overlay", src: "{lg}", alt: "{rel.title}", loading: "lazy", decoding: "async" }
                                                            } else {
                                                                span { class: "nf-more-text-overlay clamp-2", "{rel.title}" }
                                                            }
                                                        }
                                                        span { class: "nf-more-play",
                                                            SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                                        }
                                                    }
                                                    div { class: "nf-more-body",
                                                        div { class: "nf-more-top",
                                                            div { class: "nf-more-meta tnum",
                                                                span { class: "nf-hd-box", "HD" }
                                                                if let Some(y) = rel.release_year { span { "{y}" } }
                                                                span { class: "nf-more-star",
                                                                    SvgIcon { path: ICON_STAR, size: 11, filled: true }
                                                                    span { "{rel.vote_average:.1}" }
                                                                }
                                                            }
                                                            button {
                                                                class: "nf-circle-action xs",
                                                                title: if rel_in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                                                onclick: move |ev| {
                                                                    ev.stop_propagation();
                                                                    on_toggle_list.call(rel_ml.clone());
                                                                },
                                                                MorphPlusCheckSvg { checked: rel_in_list, size: 12 }
                                                            }
                                                        }
                                                        if !rel.overview.trim().is_empty() {
                                                            p { class: "nf-more-desc clamp-3", "{rel.overview}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Critic Reviews & Multi-Source Reception (Wikidata CC0 + Wikipedia + TMDB)
                        div { id: "nf-modal-reviews-sec",
                            CinemaCriticReviewsSection {
                                media_type: item.media_type,
                                tmdb_id: item.tmdb_id,
                                title: det_title.clone(),
                            }
                        }

                        // Circular Clickable Cast Strip (opens dedicated Actor Page!)
                        if !det_cast.is_empty() {
                            section { class: "nf-modal-section",
                                h3 { class: "nf-modal-sec-title", "Pemeran" }
                                div { class: "atv-cast-rail",
                                    for person in det_cast.iter().take(10) {
                                        {
                                            let pid = person.id;
                                            let pname = person.name.clone();
                                            rsx! {
                                                button {
                                                    key: "mcast-{pid}-{person.name}",
                                                    class: "atv-cast-card clickable",
                                                    title: "Buka profil & filmografi {pname}",
                                                    onclick: move |_| {
                                                        if pid > 0 {
                                                            state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                id: pid,
                                                                name: pname.clone(),
                                                                prefer_directing: false,
                                                            });
                                                        }
                                                    },
                                                    div { class: "atv-cast-photo",
                                                        if let Some(p) = &person.profile_url {
                                                            img { src: "{p}", loading: "lazy", decoding: "async" }
                                                        }
                                                    }
                                                    span { class: "truncate", style: "font-size:12px;font-weight:500;text-align:center;", "{person.name}" }
                                                    span { class: "truncate", style: "font-size:11px;color:var(--muted-ink);text-align:center;", "{person.character}" }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Couple Comments Strip
                        section { class: "nf-modal-section",
                            h3 { class: "nf-modal-sec-title", "Komentar Berdua" }
                            div { style: "display:flex;gap:8px;",
                                input {
                                    class: "text-input",
                                    placeholder: "Tulis catatan atau reaksi tentang tontonan ini...",
                                    value: "{comment_draft}",
                                    oninput: move |ev| comment_draft.set(ev.value()),
                                }
                                button {
                                    class: "btn-primary",
                                    onclick: move |_| {
                                        let txt = comment_draft().trim().to_owned();
                                        if txt.is_empty() { return; }
                                        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                        let target_item = item_for_comment.clone();
                                        comment_draft.set(String::new());
                                        spawn(async move {
                                            if let Ok(row) = supa.insert_cinema_comment(me, &target_item, &txt).await {
                                                state.detail_comments.write().insert(0, row.clone());
                                                state.latest_comments.write().insert(0, row);
                                            }
                                        });
                                    },
                                    "Kirim"
                                }
                            }
                            if !detail_comments.is_empty() {
                                div { class: "mac-inset-list",
                                    for c in detail_comments.iter().take(6) {
                                        div {
                                            key: "mdc-{c.id}",
                                            class: "mac-list-row",
                                            style: "justify-content:flex-start;gap:10px;font-size:13px;",
                                            span { style: "font-weight:600;color:var(--accent);flex-shrink:0;", "{c.profile}" }
                                            span { style: "color:var(--ink);", "{c.body}" }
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
            }
        }
    }
}
