//! Borderless Apple TV macOS / 7Movies-Inspired Desktop Shell:
//! Single Floating Top Navigation Bar ([Cinema | Musik | Kita | Agenda])
//! + 1-Click Companion Slide-Over Chat Drawer (Soffie & Mimo, expandable 380px <-> 720px)
//! + macOS Glass Settings Sheet (Avatar Chibi)
//! + True Fullscreen Cinema Gate (hides titlebar, nav, music bar & drawer completely!)
//! + Compact Spotify Music Deck + LiveKit Call + Cinema PiP.

use crate::icons::{
    ICON_BOOKMARK, ICON_CALENDAR, ICON_CHAT, ICON_CHECK, ICON_CHEVRON_LEFT, ICON_CHEVRON_RIGHT,
    ICON_CINEMA, ICON_CLOSE, ICON_DOWNLOAD, ICON_EXTERNAL, ICON_LOCK, ICON_LYRICS, ICON_MAXIMIZE,
    ICON_MINIMIZE, ICON_MUSIC, ICON_PANEL_RIGHT, ICON_PERSON, ICON_PHONE, ICON_REFRESH,
    ICON_REPEAT, ICON_SEARCH, ICON_SHUFFLE, ICON_SKIP_NEXT, ICON_SKIP_PREV, ICON_STAR,
    ICON_STETHOSCOPE, ICON_TICKET, ICON_TRASH, ICON_USERS, MorphPlayPauseSvg, MorphThemeSvg,
    MorphVolumeSvg, StreakFlameSvg, SvgIcon,
};
use crate::state::{AppState, CinemaEntityRoute};
use crate::views::chat::ChatCompanionDrawer;
use crate::views::cinema::CinemaWorkspaceView;
use crate::views::music::MusicWorkspaceView;
use crate::views::settings::SettingsModalView;
use crate::views::us_agenda::{AgendaWorkspaceView, UsWorkspaceView};
use dioxus::prelude::*;
use savero_backend::updater;
use savero_core::embed_providers::{EmbedUrlOptions, build_embed_url};
use savero_core::models::{
    ChatRichCard, CinemaCardMovie, CinemaMultiSearchResult, CoupleProfile, DesktopTab,
    MusicPlayerSkin, STREAK_TIERS, format_mm_ss,
};

#[component]
pub fn DesktopShell() -> Element {
    let mut state = use_context::<AppState>();
    let active_tab = (state.active_tab)();
    let profile = (state.profile)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let connected = (state.realtime_connected)();
    let available_update = (state.available_update)();
    let update_pct = (state.update_progress)();
    let current_track = (state.current_track)();
    let is_playing = (state.is_playing)();
    let volume = (state.volume)();
    let muted = (state.music_muted)();
    let shuffle = (state.music_shuffle)();
    let repeat = (state.music_repeat)();
    let active_call = (state.active_call)();
    let call_open = (state.call_overlay_open)();
    let active_cinema = (state.active_playback)();
    let cinema_pip = (state.cinema_pip_mode)();
    let cinema_fullscreen = (state.cinema_fullscreen)();
    let chat_drawer_open = (state.chat_drawer_open)();
    let settings_open = (state.settings_open)();
    let mut settings_closing = use_signal(|| false);
    let search_open = (state.cinema_search_open)();
    let toast = (state.toast)();
    let toast_seq = (state.toast_seq)();
    let can_back = state.can_nav_back();
    let can_forward = state.can_nav_forward();

    // Root-scoped bulletproof toast auto-dismiss (NEVER cancelled when a child popover/modal closes!)
    use_effect(use_reactive!(|(toast_seq,)| {
        if toast_seq == 0 {
            return;
        }
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(2500)).await;
            if *state.toast_seq.peek() == toast_seq {
                state.toast.set(None);
            }
        });
    }));

    // GogoFlix-style inline expanding topbar search + instant live dropdown (works even inside Laman Player!)
    let mut quick_search = use_signal(String::new);
    let mut quick_focused = use_signal(|| false);
    let mut quick_loading = use_signal(|| false);
    let mut quick_results = use_signal(CinemaMultiSearchResult::default);
    let mut quick_seq = use_signal(|| 0u64);

    // Global browser-style Back/Forward (Alt+Left / Alt+Right & Mouse XButton1/XButton2) + Ctrl+K Search!
    use_future(move || async move {
        let mut eval = document::eval(
            r#"
            (function() {
              if (window.__saveroShellNavKeys) {
                window.removeEventListener('keydown', window.__saveroShellNavKeys, true);
              }
              if (window.__saveroShellMouseNav) {
                window.removeEventListener('mouseup', window.__saveroShellMouseNav, true);
              }
              window.__saveroShellNavKeys = function(e) {
                if ((e.ctrlKey || e.metaKey) && (e.key === 'k' || e.key === 'K')) {
                  e.preventDefault();
                  var inp = document.getElementById('savero-topbar-search');
                  if (inp) { inp.focus(); inp.select(); }
                  else { dioxus.send('search'); }
                  return;
                }
                if ((e.ctrlKey || e.metaKey) && (e.key === 'd' || e.key === 'D')) {
                  e.preventDefault();
                  dioxus.send('discover');
                  return;
                }
                if ((e.ctrlKey || e.metaKey) && e.key === ',') {
                  e.preventDefault();
                  dioxus.send('settings');
                  return;
                }
                if (e.altKey && e.key === 'ArrowLeft') {
                  e.preventDefault();
                  dioxus.send('back');
                } else if (e.altKey && e.key === 'ArrowRight') {
                  e.preventDefault();
                  dioxus.send('forward');
                }
              };
              window.__saveroShellMouseNav = function(e) {
                if (e.button === 3) { e.preventDefault(); dioxus.send('back'); }
                else if (e.button === 4) { e.preventDefault(); dioxus.send('forward'); }
              };
              window.addEventListener('keydown', window.__saveroShellNavKeys, true);
              window.addEventListener('mouseup', window.__saveroShellMouseNav, true);
            })();
            "#,
        );
        while let Ok(cmd) = eval.recv::<String>().await {
            match cmd.as_str() {
                "back" => state.nav_back(),
                "forward" => state.nav_forward(),
                "search" => state.open_cinema_search(None),
                "discover" => state.open_cinema_discover(None),
                "settings" => {
                    let cur = *state.settings_open.peek();
                    state.settings_open.set(!cur);
                }
                _ => {}
            }
        }
    });

    let mut close_settings_animated = move || {
        if *settings_closing.peek() {
            return;
        }
        settings_closing.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(190)).await;
            state.settings_open.set(false);
            let _ = settings_closing.try_write().map(|mut g| *g = false);
        });
    };

    let is_true_fullscreen = cinema_fullscreen && active_cinema.is_some() && !cinema_pip;
    let detail_open = (state.detail_modal)().is_some();
    let mylist_open = (state.cinema_mylist_open)();
    let discover_open = (state.cinema_discover_open)();
    let my_list_count = state.my_list.read().len();
    let entity_open = !state.cinema_entity_stack.read().is_empty();
    // NEVER depend on `chat_drawer_open` here! Switching topbar between fixed overlay-mode
    // and flow-mode on chat toggle caused a 52px vertical layout jump on Cinema/other pages.
    let overlay_hero_topbar = active_tab == DesktopTab::Cinema
        && active_cinema.is_none()
        && !search_open
        && !mylist_open
        && !discover_open
        && !entity_open
        && !settings_open;

    // Keep Real Physics Seasonal Canvas synced & paused at 0% CPU outside Cinema Browse or in Player!
    use_effect(move || {
        let season = (state.active_season)();
        let tab = (state.active_tab)();
        let in_player = (state.active_playback)().is_some() && !(state.cinema_pip_mode)();
        let busy_overlay = (state.cinema_search_open)() || (state.settings_open)();
        let mode = season.particle_mode();
        let should_pause = tab != DesktopTab::Cinema || in_player || busy_overlay;
        let _ = document::eval(&format!(
            "if (window.__saveroSeasonalEngine) {{ window.__saveroSeasonalEngine.setMode('{mode}'); window.__saveroSeasonalEngine.setPaused({}); }}",
            if should_pause { "true" } else { "false" }
        ));
    });

    // Keep global HTML5 <audio> synced with reactive Music state
    use_effect(move || {
        let track = (state.current_track)();
        let playing = (state.is_playing)();
        let vol = if (state.music_muted)() {
            0.0
        } else {
            (state.volume)()
        };
        if let Some(t) = track {
            let src = state.audio_proxy_url(t.video_id());
            let js = format!(
                "window.__saveroSetAudio && window.__saveroSetAudio({}, {}, {:.3});",
                serde_json::to_string(&src).unwrap_or_else(|_| "\"\"".to_owned()),
                if playing { "true" } else { "false" },
                vol
            );
            let _ = document::eval(&js);
        }
    });

    // Quick light/dark toggle switching cleanly between Charcoal and Linen Hangat (persisted per account!)
    let toggle_light_dark = move |_| {
        let mut next = (state.prefs)();
        next.theme.custom_primary_hex = None;
        next.theme.custom_accent_hex = None;
        next.theme.custom_secondary_hex = None;
        if next.theme.resolve().is_light {
            next.theme.preset_id = "warm-charcoal".to_owned();
            next.theme.theme_mode = "dark".to_owned();
        } else {
            next.theme.preset_id = "warm-linen".to_owned();
            next.theme.theme_mode = "light".to_owned();
        }
        state.save_prefs(next);
    };

    // 1-click SHA-256 verified auto-update launcher
    let trigger_update_install = move |_| {
        let Some(manifest) = (state.available_update)() else {
            return;
        };
        if (state.update_progress)().is_some() {
            return;
        }
        state.update_progress.set(Some(1));
        state.show_toast(format!("Mengunduh update v{}...", manifest.version));
        spawn(async move {
            let res = updater::download_and_verify_installer(&manifest, |pct| {
                state.update_progress.set(Some(pct));
            })
            .await;
            match res {
                Ok(path) => {
                    state.show_toast("Terverifikasi SHA-256, memasang & membuka ulang...");
                    let _ = updater::spawn_silent_installer_and_exit(&path);
                }
                Err(e) => {
                    state.update_progress.set(None);
                    state.show_toast(format!("Update dibatalkan: {e}"));
                }
            }
        });
    };

    let nav_items: [(DesktopTab, &'static str); 4] = [
        (DesktopTab::Cinema, "Cinema"),
        (DesktopTab::Music, "Musik"),
        (DesktopTab::Us, "Kita"),
        (DesktopTab::Agenda, "Agenda"),
    ];

    let switch_tab = move |tab: DesktopTab| {
        state.navigate_tab(tab);
    };

    let effective_vol = if muted { 0.0 } else { volume };
    let vol_pct = (effective_vol * 100.0).clamp(0.0, 100.0);

    let show_music_bar = !is_true_fullscreen
        && !(active_tab == DesktopTab::Cinema && active_cinema.is_some() && !cinema_pip)
        && current_track.is_some()
        && !(state.music_bar_dismissed)();

    // Throttle <audio ontimeupdate> IPC to ~2Hz so music playback never spams WebView2 bridge
    let last_audio_poll_ms = use_hook(|| std::rc::Rc::new(std::cell::Cell::new(0i64)));

    rsx! {
        // Hidden persistent audio engine (stays alive across every tab & fullscreen)
        audio {
            id: "savero-global-audio",
            style: "display:none;",
            ontimeupdate: move |_| {
                if !*state.is_playing.peek() {
                    return;
                }
                let now = chrono::Utc::now().timestamp_millis();
                if now - last_audio_poll_ms.get() < 480 {
                    return;
                }
                last_audio_poll_ms.set(now);
                spawn(async move {
                    let mut eval = document::eval(
                        "const a = document.getElementById('savero-global-audio'); dioxus.send(a ? [a.currentTime || 0, a.duration || 0] : [0,0]);"
                    );
                    if let Ok(arr) = eval.recv::<Vec<f64>>().await {
                        if let Some(&t) = arr.first()
                            && (t - *state.music_time.peek()).abs() >= 0.45
                        {
                            state.music_time.set(t);
                        }
                        if let Some(&d) = arr.get(1)
                            && d.is_finite()
                            && d > 0.0
                            && (d - *state.music_duration.peek()).abs() >= 0.5
                        {
                            state.music_duration.set(d);
                        }
                    }
                });
            },
            onended: move |_| {
                let q = (state.queue)();
                let idx = (state.queue_index)();
                if (state.music_repeat)() {
                    if let Some(cur) = (state.current_track)() {
                        state.play_track(cur, true);
                    }
                } else if idx + 1 < q.len() {
                    let next = q[idx + 1].clone();
                    state.queue_index.set(idx + 1);
                    state.play_track(next, true);
                } else {
                    state.is_playing.set(false);
                }
            },
        }

        // Apple TV macOS / Netflix Floating Top Navigation Bar (transparent over full-bleed Hero, hidden in True Fullscreen!)
        if !is_true_fullscreen {
            header {
                class: if detail_open || overlay_hero_topbar { "atv-topbar overlay-mode" } else { "atv-topbar" },
                onmousedown: move |_| {
                    dioxus_desktop::window().drag();
                },
                div { class: "atv-topbar-left",
                    button {
                        class: "atv-brand-btn",
                        title: "Savero & Soffie — Beranda Cinema",
                        onmousedown: move |ev| ev.stop_propagation(),
                        onclick: move |_| {
                            state.go_cinema_home();
                        },
                        img {
                            class: "atv-brand-logo",
                            src: "{state.asset_url(\"logo-couple-3d.png\")}",
                        }
                        span { class: "atv-brand-name", "Savero & Soffie" }
                    }

                    // Arrow-only Browser Back & Forward navigation right beside Savero & Soffie!
                    div {
                        class: "atv-nav-history",
                        onmousedown: move |ev| ev.stop_propagation(),
                        button {
                            class: if can_back { "atv-hist-arrow" } else { "atv-hist-arrow disabled" },
                            disabled: !can_back,
                            title: "Kembali (Alt+←)",
                            onclick: move |_| state.nav_back(),
                            SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                        }
                        button {
                            class: if can_forward { "atv-hist-arrow" } else { "atv-hist-arrow disabled" },
                            disabled: !can_forward,
                            title: "Maju (Alt+→)",
                            onclick: move |_| state.nav_forward(),
                            SvgIcon { path: ICON_CHEVRON_RIGHT, size: 15 }
                        }
                    }

                    nav {
                        class: "atv-nav-pills",
                        onmousedown: move |ev| ev.stop_propagation(),
                        for (tab, label) in nav_items {
                            button {
                                class: if active_tab == tab && !settings_open { "atv-nav-tab active" } else { "atv-nav-tab" },
                                onclick: move |_| switch_tab(tab),
                                "{label}"
                            }
                        }
                    }
                }

                div {
                    class: "atv-topbar-right",
                    onmousedown: move |ev| ev.stop_propagation(),

                    if let Some(upd) = &available_update {
                        button {
                            class: "update-pill",
                            onclick: trigger_update_install,
                            SvgIcon { path: ICON_DOWNLOAD, size: 13 }
                            if let Some(pct) = update_pct {
                                span { class: "tnum", "Mengunduh {pct}%" }
                            } else {
                                span { "Update v{upd.version}" }
                            }
                        }
                    }

                    // GogoFlix-style Inline Expanding Search + Live Dropdown (works even inside Laman Player!
                    // Hidden only when the Full-Canvas Search page is already open so there is zero duplication!)
                    if !(active_tab == DesktopTab::Cinema && search_open) {
                    div {
                        class: if quick_focused() || !quick_search().is_empty() {
                            "atv-quick-search expanded"
                        } else {
                            "atv-quick-search"
                        },
                        SvgIcon { path: ICON_SEARCH, size: 14 }
                        input {
                            id: "savero-topbar-search",
                            class: "atv-quick-search-input",
                            placeholder: "Cari film, serial, aktor...",
                            value: "{quick_search}",
                            onfocus: move |_| quick_focused.set(true),
                            onblur: move |_| {
                                spawn(async move {
                                    tokio::time::sleep(std::time::Duration::from_millis(180)).await;
                                    let _ = quick_focused.try_write().map(|mut g| *g = false);
                                });
                            },
                            oninput: move |ev| {
                                let val = ev.value();
                                quick_search.set(val.clone());
                                let next_s = quick_seq.peek().wrapping_add(1);
                                quick_seq.set(next_s);
                                if val.trim().len() < 2 {
                                    quick_results.set(CinemaMultiSearchResult::default());
                                    quick_loading.set(false);
                                    return;
                                }
                                quick_loading.set(true);
                                let tmdb = (state.tmdb)();
                                spawn(async move {
                                    tokio::time::sleep(std::time::Duration::from_millis(260)).await;
                                    if *quick_seq.peek() != next_s {
                                        return;
                                    }
                                    if let Ok(res) = tmdb.search_multi_rich(&val).await
                                        && *quick_seq.peek() == next_s
                                    {
                                        quick_results.set(res);
                                    }
                                    if *quick_seq.peek() == next_s {
                                        quick_loading.set(false);
                                    }
                                });
                            },
                            onkeydown: move |ev| {
                                ev.stop_propagation();
                                if ev.key() == Key::Enter {
                                    ev.prevent_default();
                                    let q = quick_search().trim().to_owned();
                                    quick_focused.set(false);
                                    if !q.is_empty() {
                                        state.record_recent_search(&q);
                                        state.open_cinema_search(Some(q));
                                    } else {
                                        state.open_cinema_search(None);
                                    }
                                } else if ev.key() == Key::Escape {
                                    quick_search.set(String::new());
                                    quick_results.set(CinemaMultiSearchResult::default());
                                    quick_focused.set(false);
                                }
                            },
                        }
                        if !quick_search().is_empty() {
                            button {
                                class: "atv-quick-clear",
                                title: "Hapus pencarian",
                                onmousedown: move |ev| ev.prevent_default(),
                                onclick: move |_| {
                                    quick_search.set(String::new());
                                    quick_results.set(CinemaMultiSearchResult::default());
                                },
                                SvgIcon { path: ICON_CLOSE, size: 12 }
                            }
                        } else {
                            button {
                                class: "atv-quick-open-full",
                                title: "Buka halaman pencarian lengkap (Ctrl+K)",
                                onmousedown: move |ev| ev.prevent_default(),
                                onclick: move |_| state.open_cinema_search(None),
                                "Ctrl K"
                            }
                        }

                        if quick_focused() && quick_search().trim().len() >= 2 {
                            div {
                                class: "atv-quick-dropdown anim-modal",
                                onmousedown: move |ev| ev.prevent_default(),
                                if quick_loading() {
                                    div { class: "atv-quick-empty",
                                        div { class: "spinner", style: "width:14px;height:14px;" }
                                        span { "Mencari katalog..." }
                                    }
                                } else {
                                    {
                                        let qr = quick_results();
                                        let has_any = !qr.items.is_empty() || !qr.people.is_empty();
                                        let q_all = quick_search().trim().to_owned();
                                        rsx! {
                                            if !has_any {
                                                div { class: "atv-quick-empty",
                                                    "Tidak ada hasil untuk \"{q_all}\""
                                                }
                                            } else {
                                                for item in qr.items.iter().take(5).cloned() {
                                                    {
                                                        let thumb = item.poster_url().or_else(|| item.card_backdrop_url());
                                                        let it_play = item.clone();
                                                        let q_rec = q_all.clone();
                                                        rsx! {
                                                            button {
                                                                key: "qs-{item.media_type.as_str()}-{item.tmdb_id}",
                                                                class: "atv-quick-item",
                                                                onclick: move |_| {
                                                                    state.record_recent_search(&q_rec);
                                                                    quick_focused.set(false);
                                                                    quick_search.set(String::new());
                                                                    quick_results.set(CinemaMultiSearchResult::default());
                                                                    state.cinema_consecutive_binge_eps.set(0);
                                                                    state.open_cinema_player(it_play.to_playback_item(), false);
                                                                },
                                                                div { class: "atv-quick-thumb",
                                                                    if let Some(u) = thumb {
                                                                        img { src: "{u}", alt: "{item.title}" }
                                                                    }
                                                                }
                                                                div { class: "atv-quick-meta",
                                                                    span { class: "atv-quick-title truncate", "{item.title}" }
                                                                    div { class: "atv-quick-sub tnum",
                                                                        span { "{item.media_type.label()}" }
                                                                        if let Some(y) = item.release_year { span { "{y}" } }
                                                                        if item.vote_average > 0.0 {
                                                                            span { class: "atv-quick-star",
                                                                                SvgIcon { path: ICON_STAR, size: 10, filled: true, color: "#A1A1AA".to_owned() }
                                                                                "{item.vote_average:.1}"
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                for person in qr.people.iter().take(2).cloned() {
                                                    {
                                                        let pid = person.id;
                                                        let pname = person.name.clone();
                                                        let is_dir = person.known_for_department.eq_ignore_ascii_case("Directing");
                                                        let q_rec = q_all.clone();
                                                        rsx! {
                                                            button {
                                                                key: "qp-{pid}",
                                                                class: "atv-quick-item",
                                                                onclick: move |_| {
                                                                    state.record_recent_search(&q_rec);
                                                                    quick_focused.set(false);
                                                                    quick_search.set(String::new());
                                                                    quick_results.set(CinemaMultiSearchResult::default());
                                                                    state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                        id: pid,
                                                                        name: pname.clone(),
                                                                        prefer_directing: is_dir,
                                                                    });
                                                                },
                                                                div { class: "atv-quick-thumb round",
                                                                    if let Some(pu) = &person.profile_url {
                                                                        img { src: "{pu}", alt: "{person.name}" }
                                                                    } else {
                                                                        SvgIcon { path: ICON_PERSON, size: 15 }
                                                                    }
                                                                }
                                                                div { class: "atv-quick-meta",
                                                                    span { class: "atv-quick-title truncate", "{person.name}" }
                                                                    span { class: "atv-quick-sub truncate",
                                                                        if is_dir { "Sutradara" } else { "Pemeran" }
                                                                        if !person.known_for_titles.is_empty() {
                                                                            " — {person.known_for_titles.join(\", \")}"
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                button {
                                                    class: "atv-quick-see-all",
                                                    onclick: move |_| {
                                                        state.record_recent_search(&q_all);
                                                        quick_focused.set(false);
                                                        state.open_cinema_search(Some(q_all.clone()));
                                                    },
                                                    "Lihat semua hasil untuk \"{quick_search().trim()}\" →"
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }

                    // Dedicated Jelajah (Discover 2-Column Split-View) & My List Quick Buttons
                    if active_tab == DesktopTab::Cinema {
                        button {
                            class: if discover_open { "atv-discover-pill active" } else { "atv-discover-pill" },
                            title: "Jelajah Katalog (Ctrl+D)",
                            onclick: move |_| {
                                if discover_open {
                                    state.close_cinema_discover();
                                } else {
                                    state.open_cinema_discover(None);
                                }
                            },
                            SvgIcon { path: crate::icons::ICON_COMPASS, size: 14 }
                            span { "Jelajah" }
                        }
                    }

                    if active_tab == DesktopTab::Cinema && active_cinema.is_none() {
                        button {
                            class: if mylist_open { "atv-circle-btn active" } else { "atv-circle-btn" },
                            title: "My List Berdua ({my_list_count})",
                            onclick: move |_| {
                                state.close_cinema_portal();
                                state.cinema_search_open.set(false);
                                state.cinema_discover_open.set(false);
                                state.cinema_entity_stack.write().clear();
                                state.cinema_mylist_open.set(!mylist_open);
                            },
                            SvgIcon { path: ICON_BOOKMARK, size: 15, filled: mylist_open }
                            if my_list_count > 0 && !mylist_open {
                                span { class: "atv-mylist-dot" }
                            }
                        }
                    }

                    // Companion Slide-Over Chat Drawer Trigger (Soffie & Mimo)
                    button {
                        class: if chat_drawer_open { "atv-circle-btn active" } else { "atv-circle-btn" },
                        title: "Pesan Pasangan & Mimo",
                        onclick: move |_| {
                            state.chat_drawer_open.set(!chat_drawer_open);
                        },
                        SvgIcon { path: ICON_CHAT, size: 16 }
                        span {
                            class: if connected { "atv-dot online" } else { "atv-dot" },
                        }
                    }

                    // Quick Light/Dark Morphing Toggle
                    button {
                        class: "atv-circle-btn",
                        title: if palette.is_light { "Mode Gelap" } else { "Mode Terang" },
                        onclick: toggle_light_dark,
                        MorphThemeSvg { is_light: palette.is_light, size: 16 }
                    }

                    // Profile Avatar Chibi -> Opens macOS Glass Settings Sheet
                    if let Some(p) = profile {
                        button {
                            class: if settings_open { "atv-avatar-btn active" } else { "atv-avatar-btn" },
                            title: "{p.as_str()} — Pengaturan & Studio Tema",
                            onclick: move |_| state.settings_open.set(!settings_open),
                            img {
                                src: state.chibi_url(p, &(state.my_mood)()),
                            }
                        }
                    }

                    // Subtle Native Windows Caption Controls
                    div { class: "win-controls",
                        button {
                            class: "win-btn",
                            title: "Perkecil",
                            onclick: move |_| dioxus_desktop::window().set_minimized(true),
                            SvgIcon { path: ICON_MINIMIZE, size: 13 }
                        }
                        button {
                            class: "win-btn",
                            title: "Perbesar",
                            onclick: move |_| {
                                let w = dioxus_desktop::window();
                                w.set_maximized(!w.is_maximized());
                            },
                            SvgIcon { path: ICON_MAXIMIZE, size: 12 }
                        }
                        button {
                            class: "win-btn close",
                            title: "Tutup",
                            onclick: move |_| dioxus_desktop::window().close(),
                            SvgIcon { path: ICON_CLOSE, size: 13 }
                        }
                    }
                }
            }
        }

        // Borderless Full-Bleed Main Workspace + Optional Companion Right Chat Drawer
        div {
            class: if is_true_fullscreen { "atv-body fullscreen" } else { "atv-body" },
            main { class: "atv-stage",
                // Keep-Alive Cinema Workspace: stays permanently mounted so switching to
                // Musik / Kita / Agenda & returning to Cinema preserves Laman Player, exact paused
                // video frame & HLS buffer with 0ms resume and ZERO iframe reload!
                div {
                    class: if matches!(active_tab, DesktopTab::Cinema | DesktopTab::Chat) {
                        "atv-tab-pane is-active"
                    } else {
                        "atv-tab-pane is-hidden-keepalive"
                    },
                    CinemaWorkspaceView {}
                }
                match active_tab {
                    DesktopTab::Music => rsx! { MusicWorkspaceView {} },
                    DesktopTab::Us => rsx! { UsWorkspaceView {} },
                    DesktopTab::Agenda => rsx! { AgendaWorkspaceView {} },
                    DesktopTab::Settings => rsx! { SettingsModalView {} },
                    DesktopTab::Cinema | DesktopTab::Chat => rsx! {},
                }
            }

            // Companion Slide-Over Chat Drawer (GPU-only bouncy spring slide-in & slide-out, ZERO video/cinema reflow!)
            if !is_true_fullscreen {
                if chat_drawer_open {
                    div {
                        class: "chat-drawer-scrim",
                        onclick: move |_| state.chat_drawer_open.set(false),
                    }
                }
                ChatCompanionDrawer { is_open: chat_drawer_open }
            }

            // Floating LiveKit Call Pill
            if let Some(call) = &active_call {
                if !call_open && !is_true_fullscreen {
                    div { class: "call-pill",
                        span { class: "presence-dot" }
                        span { style: "font-size:13px;font-weight:500;",
                            if call.status == "ringing" {
                                "Panggilan masuk dari {call.caller_profile}"
                            } else {
                                "Sedang telepon ({call.room_name})"
                            }
                        }
                        button {
                            class: "btn-primary",
                            style: "height:28px;padding:0 12px;font-size:12px;",
                            onclick: move |_| state.call_overlay_open.set(true),
                            "Buka"
                        }
                    }
                }
            }

            if call_open && !is_true_fullscreen {
                CallOverlayModal {}
            }

            // Grouped Searchable Obsidian Settings Modal (opened via Avatar Chibi or Ctrl+,)
            if settings_open && !is_true_fullscreen {
                div {
                    class: if settings_closing() { "modal-backdrop is-closing" } else { "modal-backdrop" },
                    onclick: move |_| close_settings_animated(),
                    div {
                        class: if settings_closing() { "settings-sheet sg-modal-sheet anim-modal is-closing" } else { "settings-sheet sg-modal-sheet anim-modal" },
                        onclick: move |ev| ev.stop_propagation(),
                        SettingsModalView {}
                    }
                }
            }

            if cinema_pip && !is_true_fullscreen {
                if let Some(item) = &active_cinema {
                    CinemaPipMiniWindow { item: item.clone() }
                }
            }

            if (state.streak_modal_open)() && !is_true_fullscreen {
                StreakInfoModal {}
            }

            if let Some(bioskop_movie) = (state.bioskop_modal_movie)() {
                if !is_true_fullscreen {
                    BioskopMovieDetailModal { movie: bioskop_movie }
                }
            }

            if (state.shift_modal_open)() && !is_true_fullscreen {
                ShiftSoffieDetailModal {}
            }

            if let Some(msg) = toast {
                button {
                    r#type: "button",
                    class: "atv-toast anim-enter",
                    title: "Klik untuk menutup",
                    onclick: move |_| state.toast.set(None),
                    "{msg}"
                }
            }
        }

        // Borderless Hairline Bottom Music Playback Bar (hidden in True Fullscreen Cinema!)
        if show_music_bar {
            footer { class: "sp-deck",
                div { class: "sp-deck-track",
                    if let Some(track) = &current_track {
                        if let Some(art) = &track.artwork_url {
                            img { class: "sp-deck-art", src: "{art}" }
                        } else {
                            div {
                                class: "sp-deck-art",
                                style: "display:flex;align-items:center;justify-content:center;color:var(--muted-ink);",
                                SvgIcon { path: ICON_MUSIC, size: 18 }
                            }
                        }
                        div { style: "min-width:0;flex:1;display:flex;flex-direction:column;gap:2px;",
                            button {
                                class: "truncate",
                                style: "text-align:left;font-size:13px;font-weight:500;color:var(--ink);",
                                onclick: move |_| switch_tab(DesktopTab::Music),
                                "{track.title}"
                            }
                            span {
                                class: "truncate",
                                style: "font-size:12px;color:var(--secondary-ink);",
                                "{track.artist}"
                            }
                        }
                    } else {
                        div {
                            class: "sp-deck-art",
                            style: "display:flex;align-items:center;justify-content:center;color:var(--muted-ink);",
                            SvgIcon { path: ICON_MUSIC, size: 18 }
                        }
                        span { class: "truncate", style: "font-size:13px;color:var(--muted-ink);",
                            "Belum ada lagu diputar"
                        }
                    }
                }

                div { class: "sp-deck-controls",
                    div { class: "sp-deck-buttons",
                        button {
                            class: if shuffle { "icon-btn active" } else { "icon-btn" },
                            style: if shuffle { "color:var(--accent);" } else { "" },
                            title: "Acak urutan",
                            onclick: move |_| state.music_shuffle.set(!shuffle),
                            SvgIcon { path: ICON_SHUFFLE, size: 15 }
                        }
                        button {
                            class: "icon-btn",
                            title: "Sebelumnya",
                            onclick: move |_| {
                                let q = (state.queue)();
                                let idx = (state.queue_index)();
                                if idx > 0 && idx - 1 < q.len() {
                                    let prev = q[idx - 1].clone();
                                    state.queue_index.set(idx - 1);
                                    state.play_track(prev, true);
                                }
                            },
                            SvgIcon { path: ICON_SKIP_PREV, size: 16 }
                        }
                        button {
                            class: "sp-play-circle",
                            title: if is_playing { "Jeda" } else { "Putar" },
                            onclick: move |_| {
                                if (state.current_track)().is_some() {
                                    state.is_playing.set(!is_playing);
                                }
                            },
                            MorphPlayPauseSvg { is_playing, size: 15 }
                        }
                        button {
                            class: "icon-btn",
                            title: "Berikutnya",
                            onclick: move |_| {
                                let q = (state.queue)();
                                let idx = (state.queue_index)();
                                if idx + 1 < q.len() {
                                    let next = q[idx + 1].clone();
                                    state.queue_index.set(idx + 1);
                                    state.play_track(next, true);
                                }
                            },
                            SvgIcon { path: ICON_SKIP_NEXT, size: 16 }
                        }
                        button {
                            class: if repeat { "icon-btn active" } else { "icon-btn" },
                            style: if repeat { "color:var(--accent);" } else { "" },
                            title: "Ulangi lagu",
                            onclick: move |_| state.music_repeat.set(!repeat),
                            SvgIcon { path: ICON_REPEAT, size: 15 }
                        }
                    }

                    MusicDeckScrubber {}
                }

                div { class: "sp-deck-right",
                    button {
                        class: if (state.player_skin)() == MusicPlayerSkin::Mv { "icon-btn active" } else { "icon-btn" },
                        title: "Lirik & MV",
                        onclick: move |_| {
                            state.active_tab.set(DesktopTab::Music);
                            state.music_right_open.set(true);
                            let next = if (state.player_skin)() == MusicPlayerSkin::Mv {
                                MusicPlayerSkin::Vinyl
                            } else {
                                MusicPlayerSkin::Mv
                            };
                            state.player_skin.set(next);
                        },
                        SvgIcon { path: ICON_LYRICS, size: 15 }
                    }

                    button {
                        class: if (state.is_jam_active)() { "btn-primary" } else { "btn-ghost" },
                        style: "height:28px;padding:0 10px;font-size:12px;",
                        title: "Dengar Bareng (sinkron dengan iPhone)",
                        onclick: move |_| {
                            let next = !(state.is_jam_active)();
                            state.is_jam_active.set(next);
                            if next && (state.jam_session_id)().is_none() {
                                state.jam_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                            }
                            state.show_toast(if next {
                                "Listen Together aktif, sinkron ke iPhone"
                            } else {
                                "Listen Together dimatikan"
                            });
                        },
                        SvgIcon { path: ICON_USERS, size: 14 }
                        span { class: "sp-jam-label", if (state.is_jam_active)() { "Jam" } else { "Bareng" } }
                    }

                    button {
                        class: "icon-btn",
                        title: if muted { "Nyalakan suara" } else { "Bisukan" },
                        onclick: move |_| state.music_muted.set(!muted),
                        MorphVolumeSvg {
                            muted: muted || effective_vol <= 0.01,
                            size: 15,
                        }
                    }

                    input {
                        class: "range-slider sp-vol-slider",
                        style: "max-width:86px;background:linear-gradient(90deg, var(--ink) {vol_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {vol_pct:.1}%);",
                        r#type: "range",
                        min: "0",
                        max: "1",
                        step: "0.02",
                        value: "{effective_vol}",
                        oninput: move |ev| {
                            if let Ok(v) = ev.value().parse::<f64>() {
                                state.music_muted.set(false);
                                state.volume.set(v);
                            }
                        },
                    }

                    if active_tab == DesktopTab::Music {
                        button {
                            class: if (state.music_right_open)() { "icon-btn active" } else { "icon-btn" },
                            title: "Panel Sedang Diputar",
                            onclick: move |_| {
                                let cur = (state.music_right_open)();
                                state.music_right_open.set(!cur);
                            },
                            SvgIcon { path: ICON_PANEL_RIGHT, size: 16 }
                        }
                    }

                    button {
                        class: "icon-btn sp-close-btn",
                        title: "Tutup pemutar musik",
                        onclick: move |_| state.dismiss_music_bar(),
                        SvgIcon { path: ICON_CLOSE, size: 15 }
                    }
                }
            }
        }
    }
}

/// Isolated music scrubber leaf so 2Hz audio time ticks never re-render `DesktopShell`.
#[component]
fn MusicDeckScrubber() -> Element {
    let mut state = use_context::<AppState>();
    let music_time = (state.music_time)();
    let music_dur = (state.music_duration)();
    let progress_pct = if music_dur > 0.0 {
        ((music_time / music_dur) * 100.0).clamp(0.0, 100.0)
    } else {
        0.0
    };

    rsx! {
        div { class: "scrubber-row tnum",
            span { style: "min-width:34px;text-align:right;", "{format_mm_ss(music_time)}" }
            input {
                class: "range-slider",
                style: "background:linear-gradient(90deg, var(--ink) {progress_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {progress_pct:.1}%);",
                r#type: "range",
                min: "0",
                max: "{music_dur.max(1.0)}",
                step: "0.5",
                value: "{music_time}",
                oninput: move |ev| {
                    if let Ok(v) = ev.value().parse::<f64>() {
                        state.music_time.set(v);
                        let _ = document::eval(&format!(
                            "window.__saveroSeekAudio && window.__saveroSeekAudio({v:.2});"
                        ));
                    }
                },
            }
            span { style: "min-width:34px;", "{format_mm_ss(music_dur)}" }
        }
    }
}

#[component]
fn CallOverlayModal() -> Element {
    let mut state = use_context::<AppState>();
    let mut muted = use_signal(|| false);
    let mut status_text = use_signal(|| "Menyiapkan panggilan...".to_owned());
    let call = (state.active_call)();

    let join_livekit = move |_| {
        let Some(c) = (state.active_call)() else {
            return;
        };
        let (Some(supa), Some(prof)) = ((state.supabase)(), (state.profile)()) else {
            return;
        };
        status_text.set("Menghubungkan ke ruang LiveKit...".to_owned());
        spawn(async move {
            let _ = supa.update_call_status(&c.id, "active").await;
            match supa.fetch_livekit_token(&c.room_name, prof).await {
                Ok(resp) => {
                    if let (Some(url), Some(tok)) = (resp.url, resp.token) {
                        state.livekit_url.set(Some(url.clone()));
                        state.livekit_token.set(Some(tok.clone()));
                        let js = format!(
                            "window.__saveroJoinCall && window.__saveroJoinCall({}, {}, {});",
                            serde_json::to_string(&url).unwrap_or_default(),
                            serde_json::to_string(&tok).unwrap_or_default(),
                            if c.is_video { "true" } else { "false" }
                        );
                        let _ = document::eval(&js);
                        status_text.set("Terhubung — audio & video aktif".to_owned());
                    } else {
                        status_text.set("Token LiveKit kosong".to_owned());
                    }
                }
                Err(e) => status_text.set(format!("Gagal menyambung: {e}")),
            }
        });
    };

    let end_call = move |_| {
        let _ = document::eval("window.__saveroLeaveCall && window.__saveroLeaveCall();");
        if let (Some(c), Some(supa)) = ((state.active_call)(), (state.supabase)()) {
            spawn(async move {
                let _ = supa.update_call_status(&c.id, "ended").await;
            });
        }
        state.active_call.set(None);
        state.call_overlay_open.set(false);
    };

    rsx! {
        div { class: "modal-backdrop",
            div { class: "modal-sheet anim-modal", style: "max-width:540px;padding:24px;display:flex;flex-direction:column;gap:16px;",
                div { style: "display:flex;align-items:center;justify-content:space-between;",
                    div { style: "display:flex;align-items:center;gap:10px;",
                        SvgIcon { path: ICON_PHONE, size: 18 }
                        h3 { style: "font-size:16px;font-weight:600;",
                            if let Some(c) = &call {
                                "Panggilan {c.caller_profile} & {c.callee_profile}"
                            } else {
                                "Panggilan Pasangan"
                            }
                        }
                    }
                    button {
                        class: "btn-ghost",
                        onclick: move |_| state.call_overlay_open.set(false),
                        "Perkecil"
                    }
                }

                div {
                    id: "savero-call-remote-media",
                    style: "height:220px;border-radius:14px;background:var(--surface);border:1px solid var(--separator);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;overflow:hidden;",
                    span { style: "font-size:13px;color:var(--secondary-ink);", "{status_text}" }
                }

                div { style: "display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;",
                    div { style: "display:flex;gap:8px;flex-wrap:wrap;",
                        button {
                            class: "btn-primary",
                            onclick: join_livekit,
                            "Sambungkan LiveKit"
                        }
                        button {
                            class: "btn-secondary",
                            onclick: move |_| {
                                let next = !muted();
                                muted.set(next);
                                let _ = document::eval(&format!(
                                    "window.__saveroToggleMic && window.__saveroToggleMic({});",
                                    if next { "false" } else { "true" }
                                ));
                            },
                            if muted() { "Unmute Mic" } else { "Mute Mic" }
                        }
                    }

                    div { style: "display:flex;gap:8px;flex-wrap:wrap;",
                        button {
                            class: "btn-secondary",
                            onclick: move |_| {
                                state.is_jam_active.set(true);
                                state.call_overlay_open.set(false);
                                state.active_tab.set(DesktopTab::Music);
                                state.show_toast("Mode Dengar Bareng di dalam panggilan aktif");
                            },
                            SvgIcon { path: ICON_MUSIC, size: 14 }
                            "Musik"
                        }
                        button {
                            class: "btn-secondary",
                            onclick: move |_| {
                                state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                state.call_overlay_open.set(false);
                                state.active_tab.set(DesktopTab::Cinema);
                                state.show_toast("Mode Nonton Bareng di dalam panggilan aktif");
                            },
                            SvgIcon { path: ICON_CINEMA, size: 14 }
                            "Cinema"
                        }
                        button {
                            class: "btn-primary",
                            style: "background:var(--sem-danger);color:#FFFFFF;",
                            onclick: end_call,
                            "Akhiri"
                        }
                    }
                }
            }
        }
    }
}

#[component]
fn CinemaPipMiniWindow(item: savero_core::models::CinemaPlaybackItem) -> Element {
    let mut state = use_context::<AppState>();
    let provider = (state.active_provider)();
    let prefs = state.prefs.read();
    let palette = prefs.theme.resolve();
    let cur_sec = *state.cinema_current_sec.peek();
    let opts = EmbedUrlOptions {
        auto_play: true,
        start_at_seconds: (cur_sec >= 1.0).then_some(cur_sec),
        accent_hex: palette.accent.hex_bare(),
        secondary_hex: palette.surface.hex_bare(),
        subtitle_lang: prefs.auto_subtitle_lang.clone(),
        preferred_quality: prefs.preferred_quality.clone(),
        vidsrc_sh_mirror_index: 0,
    };
    let embed_url = build_embed_url(provider, &item, &opts).unwrap_or_default();

    rsx! {
        div { class: "nf-pip-window anim-modal",
            iframe {
                src: "{embed_url}",
                style: "width:100%;height:100%;border:none;",
                allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                allowfullscreen: true,
            }
            div {
                style: "position:absolute;top:8px;left:8px;right:8px;display:flex;justify-content:space-between;align-items:center;gap:8px;",
                button {
                    class: "nf-glass-pill",
                    style: "max-width:240px;",
                    onclick: move |_| {
                        state.cinema_pip_mode.set(false);
                        state.active_tab.set(DesktopTab::Cinema);
                    },
                    span { class: "truncate", "{item.title}" }
                }
                button {
                    class: "icon-circle",
                    style: "width:28px;height:28px;",
                    onclick: move |_| {
                        state.cinema_pip_mode.set(false);
                        state.active_playback.set(None);
                    },
                    SvgIcon { path: ICON_CLOSE, size: 13 }
                }
            }
        }
    }
}

/// Real Supabase-synced Streak Info Modal (matches iOS/Web `StreakInfoModal.tsx` & `CoupleHubStore.swift`):
/// Overlapping Savero & Soffie chibis, live streak count, today's check-in & heart progress for both,
/// interactive 6-tier flame milestone selector, and 1-click Restore Yesterday's Streak RPC!
#[component]
fn StreakInfoModal() -> Element {
    let mut state = use_context::<AppState>();
    let mut closing = use_signal(|| false);
    let mut restoring = use_signal(|| false);
    let streak = state.couple_streak();
    let mut selected_tier_lvl = use_signal(move || streak.tier.level);

    let mut close_modal = move || {
        if *closing.peek() {
            return;
        }
        closing.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(180)).await;
            state.streak_modal_open.set(false);
        });
    };

    let selected_tier = STREAK_TIERS
        .iter()
        .find(|t| t.level == selected_tier_lvl())
        .copied()
        .unwrap_or(streak.tier);
    let selected_unlocked = !streak.is_dead && streak.days >= selected_tier.min_days;

    let do_restore = move |_| {
        if restoring() {
            return;
        }
        let Some(supa) = (state.supabase)() else {
            return;
        };
        restoring.set(true);
        spawn(async move {
            match supa.restore_couple_streak().await {
                Ok(()) => {
                    if let Ok(restores) = supa.load_streak_restores(50).await {
                        state.streak_restores.set(restores);
                    }
                    state.show_toast("Streak kemarin berhasil dipulihkan");
                }
                Err(e) => state.show_toast(format!("Gagal memulihkan streak: {e}")),
            }
            restoring.set(false);
        });
    };

    let flame_col = if streak.is_dead {
        "#94A3B8"
    } else {
        streak.tier.text_color
    };

    rsx! {
        div {
            class: if closing() { "modal-backdrop is-closing" } else { "modal-backdrop" },
            onclick: move |_| close_modal(),
            div {
                class: if closing() { "modal-sheet streak-modal anim-modal is-closing" } else { "modal-sheet streak-modal anim-modal" },
                onclick: move |ev| ev.stop_propagation(),

                div { class: "synced-modal-head",
                    span { class: "synced-modal-title", "Streak Berdua" }
                    button {
                        class: "atv-circle-btn",
                        title: "Tutup",
                        onclick: move |_| close_modal(),
                        SvgIcon { path: ICON_CLOSE, size: 14 }
                    }
                }

                div { class: "synced-modal-body",
                    // Overlapping Savero & Soffie Chibis
                    div { class: "streak-avatar-pair",
                        img {
                            class: "streak-avatar-img",
                            src: state.chibi_url(CoupleProfile::Savero, "bahagia"),
                            alt: "Savero",
                        }
                        img {
                            class: "streak-avatar-img second",
                            src: state.chibi_url(CoupleProfile::Soffie, "bahagia"),
                            alt: "Soffie",
                        }
                    }

                    // Main Count + Tier Readout
                    div { class: "streak-hero-block",
                        span { class: "streak-hero-sub",
                            if streak.is_dead {
                                "Streak sedang padam"
                            } else if streak.is_today_qualified {
                                "Menyala hari ini — {streak.tier.name}"
                            } else {
                                "Aktif — selesaikan hari ini agar terus menyala"
                            }
                        }
                        div { class: "streak-hero-count tnum", style: "color:{flame_col};",
                            StreakFlameSvg { size: 24 }
                            span { "{streak.days} Hari" }
                        }
                    }

                    // Today's Real Check-in & Heart Status (Savero vs Soffie)
                    div { class: "streak-today-grid",
                        div { class: "streak-person-status",
                            div { class: "streak-person-head",
                                span { style: "font-weight:600;font-size:13px;", "Savero" }
                                if streak.savero_checkin_today && streak.savero_heart_today >= 100.0 {
                                    span { class: "streak-done-tag",
                                        SvgIcon { path: ICON_CHECK, size: 11 }
                                        "Siap"
                                    }
                                } else {
                                    span { class: "streak-pending-tag", "Belum lengkap" }
                                }
                            }
                            div { class: "streak-person-meta tnum",
                                span {
                                    if streak.savero_checkin_today { "Check-in ✓" } else { "Check-in —" }
                                }
                                span { "Hati {streak.savero_heart_today:.0}%" }
                            }
                        }
                        div { class: "streak-person-status",
                            div { class: "streak-person-head",
                                span { style: "font-weight:600;font-size:13px;", "Soffie" }
                                if streak.soffie_checkin_today && streak.soffie_heart_today >= 100.0 {
                                    span { class: "streak-done-tag",
                                        SvgIcon { path: ICON_CHECK, size: 11 }
                                        "Siap"
                                    }
                                } else {
                                    span { class: "streak-pending-tag", "Belum lengkap" }
                                }
                            }
                            div { class: "streak-person-meta tnum",
                                span {
                                    if streak.soffie_checkin_today { "Check-in ✓" } else { "Check-in —" }
                                }
                                span { "Hati {streak.soffie_heart_today:.0}%" }
                            }
                        }
                    }

                    // Restore Yesterday's Streak Banner (only when genuinely eligible per Supabase!)
                    if streak.restore_available {
                        div { class: "streak-restore-box",
                            div { style: "display:flex;flex-direction:column;gap:4px;",
                                span { style: "font-size:13px;font-weight:600;", "Streak kemarin terlewat ({streak.yesterday_ymd})" }
                                span { style: "font-size:12px;color:var(--secondary-ink);line-height:1.45;",
                                    "Kalian punya kesempatan pemulihan mingguan agar rangkaian hari tidak terputus."
                                }
                            }
                            button {
                                class: "btn-primary",
                                disabled: restoring(),
                                onclick: do_restore,
                                if restoring() {
                                    SvgIcon { path: ICON_REFRESH, size: 14 }
                                    "Memulihkan…"
                                } else {
                                    StreakFlameSvg { size: 14 }
                                    "Pulihkan Streak Kemarin"
                                }
                            }
                        }
                    }

                    // 6-Tier Flame Progression Selector
                    div { class: "streak-tiers-box",
                        div { class: "streak-tiers-head",
                            span { "Tingkatan Api" }
                            span { class: "tnum", style: "color:var(--muted-ink);", "{selected_tier.min_days}+ hari" }
                        }
                        div { class: "streak-tiers-row",
                            for tier in STREAK_TIERS {
                                {
                                    let unlocked = !streak.is_dead && streak.days >= tier.min_days;
                                    let active = selected_tier.level == tier.level;
                                    let t_col = if unlocked { tier.text_color } else { "var(--muted-ink)" };
                                    rsx! {
                                        button {
                                            key: "tier-{tier.level}",
                                            class: if active { "streak-tier-btn active" } else { "streak-tier-btn" },
                                            style: if active { format!("border-color:{};", tier.text_color) } else { String::new() },
                                            onclick: move |_| selected_tier_lvl.set(tier.level),
                                            span { style: "color:{t_col};display:flex;align-items:center;",
                                                if unlocked {
                                                    StreakFlameSvg { size: 16 }
                                                } else {
                                                    SvgIcon { path: ICON_LOCK, size: 14 }
                                                }
                                            }
                                            span { class: "tnum", style: "font-size:10.5px;font-weight:600;", "{tier.min_days}h" }
                                        }
                                    }
                                }
                            }
                        }
                        div { class: "streak-tier-detail",
                            div { style: "display:flex;align-items:center;justify-content:space-between;gap:8px;",
                                span { style: "font-size:13px;font-weight:600;color:{selected_tier.text_color};", "{selected_tier.name}" }
                                span { style: "font-size:11px;color:var(--muted-ink);",
                                    if selected_unlocked { "Terbuka" } else { "Terkunci" }
                                }
                            }
                            p { style: "font-size:12px;color:var(--secondary-ink);line-height:1.45;margin:0;",
                                "{selected_tier.desc}"
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Synced Semarang Cinema / TIX ID Detail Modal (matches iOS `CinemaMovieDetailSheet.swift`):
/// Clean poster, metadata, Semarang studio filter, live showtime pills, and working TIX ID browser launch!
#[component]
fn BioskopMovieDetailModal(movie: CinemaCardMovie) -> Element {
    let mut state = use_context::<AppState>();
    let mut closing = use_signal(|| false);
    let mut studio_filter = use_signal(|| "all".to_owned());

    let mut close_modal = move || {
        if *closing.peek() {
            return;
        }
        closing.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(180)).await;
            state.bioskop_modal_movie.set(None);
        });
    };

    let tix_url = movie
        .tix_url
        .as_deref()
        .filter(|u| u.starts_with("https://") || u.starts_with("http://"))
        .unwrap_or("https://app.tix.id/home?city_id=973818514206887936")
        .to_owned();
    let tix_url_open = tix_url.clone();

    let poster_opt = movie
        .poster_url
        .as_deref()
        .filter(|u| ChatRichCard::is_image_url(u))
        .map(str::to_owned);

    let mut sorted_showtimes = movie.showtimes.clone();
    sorted_showtimes.sort_by_key(|a| a.theater.to_lowercase());

    let active_flt = studio_filter();
    let filtered_showtimes: Vec<_> = sorted_showtimes
        .iter()
        .filter(|s| {
            let low = s.theater.to_lowercase();
            match active_flt.as_str() {
                "xxi" => low.contains("xxi") || low.contains("premiere") || low.contains("imax"),
                "cinepolis" => low.contains("cinepolis") || low.contains("java"),
                "premiere" => low.contains("premiere") || low.contains("imax"),
                _ => true,
            }
        })
        .cloned()
        .collect();

    rsx! {
        div {
            class: if closing() { "modal-backdrop is-closing" } else { "modal-backdrop" },
            onclick: move |_| close_modal(),
            div {
                class: if closing() { "modal-sheet bioskop-modal anim-modal is-closing" } else { "modal-sheet bioskop-modal anim-modal" },
                onclick: move |ev| ev.stop_propagation(),

                div { class: "synced-modal-head",
                    div { style: "display:flex;align-items:center;gap:8px;min-width:0;",
                        SvgIcon { path: ICON_TICKET, size: 16 }
                        span { class: "synced-modal-title truncate", "Jadwal Bioskop Semarang" }
                    }
                    button {
                        class: "atv-circle-btn",
                        title: "Tutup",
                        onclick: move |_| close_modal(),
                        SvgIcon { path: ICON_CLOSE, size: 14 }
                    }
                }

                div { class: "synced-modal-body",
                    div { class: "bioskop-hero",
                        if let Some(p_url) = poster_opt {
                            img { class: "bioskop-poster-lg", src: "{p_url}", alt: "{movie.title}" }
                        } else {
                            div { class: "bioskop-poster-lg placeholder",
                                SvgIcon { path: ICON_CINEMA, size: 28 }
                            }
                        }
                        div { class: "bioskop-hero-info",
                            h3 { style: "font-size:18px;font-weight:600;line-height:1.25;", "{movie.title}" }
                            div { class: "bioskop-meta-pills",
                                if let Some(age) = &movie.age_rating {
                                    if !age.is_empty() {
                                        span { class: "cw-badge", "{age}" }
                                    }
                                }
                                if let Some(gd) = &movie.genre_duration {
                                    if !gd.is_empty() {
                                        span { style: "font-size:12px;color:var(--secondary-ink);", "{gd}" }
                                    }
                                }
                                if let Some(price) = &movie.price {
                                    if !price.is_empty() {
                                        span { class: "tnum", style: "font-size:12px;font-weight:600;color:var(--accent);", "{price}" }
                                    }
                                }
                            }
                            if !movie.details.is_empty() {
                                p { style: "font-size:12.5px;color:var(--secondary-ink);line-height:1.5;margin:4px 0 0;",
                                    "{movie.details}"
                                }
                            }
                        }
                    }

                    if !sorted_showtimes.is_empty() {
                        div { class: "bioskop-filter-bar",
                            div { class: "sp-pill-group",
                                for (code, lbl) in [
                                    ("all", "Semua Studio"),
                                    ("xxi", "XXI"),
                                    ("premiere", "Premiere / IMAX"),
                                    ("cinepolis", "Cinépolis"),
                                ] {
                                    button {
                                        class: if active_flt == code { "sp-pill active" } else { "sp-pill" },
                                        onclick: move |_| studio_filter.set(code.to_owned()),
                                        "{lbl}"
                                    }
                                }
                            }
                        }

                        div { class: "bioskop-showtime-list",
                            if filtered_showtimes.is_empty() {
                                div { style: "font-size:12.5px;color:var(--muted-ink);padding:16px 0;text-align:center;",
                                    "Tidak ada jadwal pada kategori studio ini."
                                }
                            } else {
                                for st in filtered_showtimes {
                                    div { class: "bioskop-theater-block",
                                        div { class: "bioskop-theater-head",
                                            span { style: "font-size:13px;font-weight:600;", "{st.theater}" }
                                            if let Some(pr) = &st.price {
                                                if !pr.is_empty() {
                                                    span { class: "tnum", style: "font-size:11.5px;color:var(--muted-ink);", "{pr}" }
                                                }
                                            }
                                        }
                                        div { class: "bioskop-times-grid",
                                            for tm in st.times {
                                                {
                                                    let open_t = tix_url.clone();
                                                    rsx! {
                                                        button {
                                                            class: "bioskop-time-chip tnum",
                                                            title: "Pesan jam {tm} di TIX ID",
                                                            onclick: move |_| AppState::open_external_url(&open_t),
                                                            "{tm}"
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
                        div { class: "bioskop-empty-box",
                            span { style: "font-size:12.5px;color:var(--secondary-ink);line-height:1.5;",
                                "Jam tayang per studio belum terlampir pada kartu ini. Buka langsung halaman TIX ID Semarang untuk melihat kursi & jam tayang live."
                            }
                        }
                    }
                }

                div { class: "synced-modal-foot",
                    button {
                        class: "btn-secondary",
                        onclick: move |_| close_modal(),
                        "Tutup"
                    }
                    button {
                        class: "btn-primary",
                        onclick: move |_| AppState::open_external_url(&tix_url_open),
                        SvgIcon { path: ICON_EXTERNAL, size: 14 }
                        "Buka TIX ID Semarang"
                    }
                }
            }
        }
    }
}

/// Synced Shift Soffie Roster Modal (matches `SoffieShiftRosterCard.tsx` & iOS `ScheduleImportSheetView`):
/// Live Supabase `work_shifts` list with semantic shift colors, rotation subtitle, refresh, and delete.
#[component]
fn ShiftSoffieDetailModal() -> Element {
    let mut state = use_context::<AppState>();
    let mut closing = use_signal(|| false);
    let mut refreshing = use_signal(|| false);

    let shifts = (state.work_shifts)();
    let rotation_label = shifts
        .iter()
        .find_map(|s| s.rotation_label.as_deref())
        .filter(|s| !s.is_empty())
        .map(str::to_owned);

    let mut close_modal = move || {
        if *closing.peek() {
            return;
        }
        closing.set(true);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(180)).await;
            state.shift_modal_open.set(false);
        });
    };

    let do_refresh = move |_| {
        if refreshing() {
            return;
        }
        let Some(supa) = (state.supabase)() else {
            return;
        };
        refreshing.set(true);
        spawn(async move {
            if let Ok(fresh) = supa.load_work_shifts().await {
                state.work_shifts.set(fresh);
            }
            refreshing.set(false);
        });
    };

    rsx! {
        div {
            class: if closing() { "modal-backdrop is-closing" } else { "modal-backdrop" },
            onclick: move |_| close_modal(),
            div {
                class: if closing() { "modal-sheet shift-modal anim-modal is-closing" } else { "modal-sheet shift-modal anim-modal" },
                onclick: move |ev| ev.stop_propagation(),

                div { class: "synced-modal-head",
                    div { style: "display:flex;align-items:center;gap:8px;min-width:0;",
                        SvgIcon { path: ICON_STETHOSCOPE, size: 16 }
                        div { style: "min-width:0;",
                            span { class: "synced-modal-title truncate", "Jadwal Shift Soffie" }
                            if let Some(rot) = &rotation_label {
                                div { class: "truncate", style: "font-size:11.5px;color:var(--muted-ink);", "{rot}" }
                            }
                        }
                    }
                    div { style: "display:flex;align-items:center;gap:4px;",
                        button {
                            class: "atv-circle-btn",
                            title: "Segarkan data terbaru",
                            disabled: refreshing(),
                            onclick: do_refresh,
                            SvgIcon { path: ICON_REFRESH, size: 14 }
                        }
                        button {
                            class: "atv-circle-btn",
                            title: "Tutup",
                            onclick: move |_| close_modal(),
                            SvgIcon { path: ICON_CLOSE, size: 14 }
                        }
                    }
                }

                div { class: "synced-modal-body",
                    if shifts.is_empty() {
                        div { class: "bioskop-empty-box",
                            span { style: "font-size:13px;color:var(--secondary-ink);line-height:1.5;",
                                "Belum ada data shift tersimpan. Kirim foto, PDF, Excel, atau teks jadwal ke Mimo di chat untuk ekstrak otomatis khusus Soffie."
                            }
                        }
                    } else {
                        div { class: "shift-modal-list",
                            for sh in shifts.iter() {
                                {
                                    let sh_id = sh.id.clone();
                                    let col = sh.color_hex();
                                    let date_lbl = sh.formatted_date_id();
                                    let badge = sh.short_badge();
                                    rsx! {
                                        div {
                                            key: "shm-{sh.id}",
                                            class: "shift-modal-row",
                                            span { class: "shift-dot", style: "background:{col};" }
                                            div { style: "flex:1;min-width:0;",
                                                div { style: "display:flex;align-items:center;gap:8px;flex-wrap:wrap;",
                                                    span { class: "tnum", style: "font-size:13px;font-weight:600;", "{date_lbl}" }
                                                    span {
                                                        class: "shift-pill",
                                                        style: "color:{col};background:color-mix(in srgb, {col} 15%, transparent);border-color:color-mix(in srgb, {col} 30%, transparent);",
                                                        "{badge}"
                                                    }
                                                }
                                                if let Some(note) = &sh.notes {
                                                    if !note.trim().is_empty() {
                                                        div { style: "font-size:11.5px;color:var(--secondary-ink);margin-top:2px;", "{note}" }
                                                    }
                                                }
                                            }
                                            if let Some(st) = &sh.start_time {
                                                span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);flex-shrink:0;",
                                                    "{st}–{sh.end_time.as_deref().unwrap_or(\"\")}"
                                                }
                                            }
                                            button {
                                                class: "icon-btn",
                                                style: "width:26px;height:26px;color:var(--muted-ink);",
                                                title: "Hapus shift",
                                                onclick: move |_| {
                                                    let Some(supa) = (state.supabase)() else { return; };
                                                    let del_id = sh_id.clone();
                                                    spawn(async move {
                                                        if supa.delete_work_shift(&del_id).await.is_ok()
                                                            && let Ok(fresh) = supa.load_work_shifts().await
                                                        {
                                                            state.work_shifts.set(fresh);
                                                            state.show_toast("Shift dihapus");
                                                        }
                                                    });
                                                },
                                                SvgIcon { path: ICON_TRASH, size: 13 }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                div { class: "synced-modal-foot",
                    button {
                        class: "btn-secondary",
                        onclick: move |_| {
                            close_modal();
                            state.chat_drawer_open.set(false);
                            state.navigate_tab(DesktopTab::Agenda);
                        },
                        SvgIcon { path: ICON_CALENDAR, size: 14 }
                        "Buka Agenda"
                    }
                    button {
                        class: "btn-primary",
                        onclick: move |_| close_modal(),
                        "Selesai"
                    }
                }
            }
        }
    }
}
