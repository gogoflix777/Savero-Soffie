//! Frameless Desktop Shell: Custom Titlebar + 68px Icon Rail + Persistent Spotify Deck
//! + Floating LiveKit Call Pill/Overlay + Floating Cinema PiP Mini-Player + Global Toast.

use crate::icons::{
    ICON_CALENDAR, ICON_CHAT, ICON_CINEMA, ICON_CLOSE, ICON_DOWNLOAD, ICON_HEART, ICON_MAXIMIZE,
    ICON_MINIMIZE, ICON_MOON, ICON_MUSIC, ICON_PANEL_RIGHT, ICON_PAUSE, ICON_PHONE, ICON_PLAY,
    ICON_SETTINGS, ICON_SKIP_NEXT, ICON_SKIP_PREV, ICON_SUN, ICON_USERS, ICON_VOLUME, SvgIcon,
};
use crate::state::AppState;
use crate::views::chat::ChatWorkspaceView;
use crate::views::cinema::CinemaWorkspaceView;
use crate::views::music::MusicWorkspaceView;
use crate::views::us_agenda::{AgendaWorkspaceView, SettingsWorkspaceView, UsWorkspaceView};
use dioxus::prelude::*;
use savero_backend::updater;
use savero_core::embed_providers::{EmbedUrlOptions, build_embed_url};
use savero_core::models::{DesktopTab, format_mm_ss};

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
    let music_time = (state.music_time)();
    let music_dur = (state.music_duration)();
    let volume = (state.volume)();
    let active_call = (state.active_call)();
    let call_open = (state.call_overlay_open)();
    let active_cinema = (state.active_playback)();
    let cinema_pip = (state.cinema_pip_mode)();
    let toast = (state.toast)();

    // Keep global HTML5 <audio> synced with reactive Music state
    use_effect(move || {
        let track = (state.current_track)();
        let playing = (state.is_playing)();
        let vol = (state.volume)();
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

    // Quick light/dark toggle switching cleanly between Charcoal and Linen Hangat
    let toggle_light_dark = move |_| {
        let mut next = (state.prefs)();
        next.theme.custom_primary_hex = None;
        next.theme.custom_accent_hex = None;
        next.theme.preset_id = if next.theme.resolve().is_light {
            "warm-charcoal".to_owned()
        } else {
            "warm-linen".to_owned()
        };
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
                    state.show_toast("Terverifikasi SHA-256 · Memasang & membuka ulang...");
                    let _ = updater::spawn_silent_installer_and_exit(&path);
                }
                Err(e) => {
                    state.update_progress.set(None);
                    state.show_toast(format!("Update dibatalkan: {e}"));
                }
            }
        });
    };

    let nav_items: [(DesktopTab, &'static str, &'static str); 5] = [
        (DesktopTab::Chat, "Pesan", ICON_CHAT),
        (DesktopTab::Music, "Musik", ICON_MUSIC),
        (DesktopTab::Cinema, "Cinema", ICON_CINEMA),
        (DesktopTab::Us, "Kita", ICON_HEART),
        (DesktopTab::Agenda, "Agenda", ICON_CALENDAR),
    ];

    rsx! {
        // Hidden persistent audio engine (stays alive across every tab!)
        audio {
            id: "savero-global-audio",
            style: "display:none;",
            ontimeupdate: move |_| {
                spawn(async move {
                    let mut eval = document::eval(
                        "const a = document.getElementById('savero-global-audio'); dioxus.send(a ? [a.currentTime || 0, a.duration || 0] : [0,0]);"
                    );
                    if let Ok(arr) = eval.recv::<Vec<f64>>().await {
                        if let Some(&t) = arr.first() {
                            state.music_time.set(t);
                        }
                        if let Some(&d) = arr.get(1)
                            && d.is_finite() && d > 0.0
                        {
                            state.music_duration.set(d);
                        }
                    }
                });
            },
            onended: move |_| {
                let q = (state.queue)();
                let idx = (state.queue_index)();
                if idx + 1 < q.len() {
                    let next = q[idx + 1].clone();
                    state.queue_index.set(idx + 1);
                    state.play_track(next, true);
                } else {
                    state.is_playing.set(false);
                }
            },
        }

        // Custom Frameless Desktop Titlebar
        header {
            class: "titlebar",
            onmousedown: move |_| {
                dioxus_desktop::window().drag();
            },
            div { class: "titlebar-brand",
                img {
                    class: "titlebar-logo",
                    src: "{state.asset_url(\"logo-couple-3d.png\")}",
                }
                span { "Savero & Soffie" }
                if let Some(p) = profile {
                    span { style: "color:var(--muted-ink);font-weight:400;", "· {p.as_str()}" }
                }
            }

            div { class: "titlebar-status",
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

                div { class: "presence-pill",
                    span {
                        class: if connected { "presence-dot" } else { "presence-dot offline" },
                    }
                    span {
                        if connected { "Terhubung langsung" } else { "Menyambung ulang..." }
                    }
                }

                div { class: "win-controls",
                    button {
                        class: "win-btn",
                        title: "Perkecil",
                        onclick: move |_| dioxus_desktop::window().set_minimized(true),
                        SvgIcon { path: ICON_MINIMIZE, size: 14 }
                    }
                    button {
                        class: "win-btn",
                        title: "Perbesar",
                        onclick: move |_| {
                            let w = dioxus_desktop::window();
                            w.set_maximized(!w.is_maximized());
                        },
                        SvgIcon { path: ICON_MAXIMIZE, size: 13 }
                    }
                    button {
                        class: "win-btn close",
                        title: "Tutup",
                        onclick: move |_| dioxus_desktop::window().close(),
                        SvgIcon { path: ICON_CLOSE, size: 14 }
                    }
                }
            }
        }

        // Main Horizontal Body: 68px Navigation Rail + Active Workspace
        div { class: "app-body",
            nav { class: "nav-rail",
                div { class: "nav-rail-group",
                    if let Some(p) = profile {
                        button {
                            style: "margin-bottom:8px;",
                            title: "{p.as_str()} · Pengaturan",
                            onclick: move |_| state.active_tab.set(DesktopTab::Settings),
                            img {
                                class: "rail-avatar",
                                src: state.chibi_url(p, "bahagia"),
                            }
                        }
                    }

                    for (tab, label, icon_path) in nav_items {
                        button {
                            class: if active_tab == tab { "rail-btn active" } else { "rail-btn" },
                            title: "{label}",
                            onclick: move |_| {
                                // Switching away from Cinema while a movie is playing smoothly enables PiP mini-player!
                                if active_tab == DesktopTab::Cinema
                                    && tab != DesktopTab::Cinema
                                    && (state.active_playback)().is_some()
                                {
                                    state.cinema_pip_mode.set(true);
                                } else if tab == DesktopTab::Cinema {
                                    state.cinema_pip_mode.set(false);
                                }
                                state.active_tab.set(tab);
                            },
                            SvgIcon { path: icon_path, size: 18 }
                            span { class: "rail-label", "{label}" }
                        }
                    }
                }

                div { class: "nav-rail-group",
                    button {
                        class: "rail-btn",
                        title: if palette.is_light { "Mode gelap" } else { "Mode terang" },
                        onclick: toggle_light_dark,
                        SvgIcon {
                            path: if palette.is_light { ICON_MOON } else { ICON_SUN },
                            size: 17,
                        }
                    }
                    button {
                        class: if active_tab == DesktopTab::Settings { "rail-btn active" } else { "rail-btn" },
                        title: "Pengaturan",
                        onclick: move |_| state.active_tab.set(DesktopTab::Settings),
                        SvgIcon { path: ICON_SETTINGS, size: 18 }
                        if available_update.is_some() {
                            span { class: "rail-badge", "1" }
                        }
                    }
                }
            }

            // Active Desktop Workspace
            main { class: "workspace-stage",
                match active_tab {
                    DesktopTab::Chat => rsx! { ChatWorkspaceView {} },
                    DesktopTab::Music => rsx! { MusicWorkspaceView {} },
                    DesktopTab::Cinema => rsx! { CinemaWorkspaceView {} },
                    DesktopTab::Us => rsx! { UsWorkspaceView {} },
                    DesktopTab::Agenda => rsx! { AgendaWorkspaceView {} },
                    DesktopTab::Settings => rsx! { SettingsWorkspaceView {} },
                }
            }

            // Floating LiveKit Call Pill (remains visible across Chat / Music / Cinema!)
            if let Some(call) = &active_call {
                if !call_open {
                    div { class: "call-pill",
                        span { class: "presence-dot" }
                        span { style: "font-size:13px;font-weight:500;",
                            if call.status == "ringing" {
                                "Panggilan masuk · {call.caller_profile}"
                            } else {
                                "Sedang telepon · {call.room_name}"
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

            // Floating LiveKit Call Drawer Overlay
            if call_open {
                CallOverlayModal {}
            }

            // Floating Picture-in-Picture Cinema Mini-Player when browsing other tabs
            if cinema_pip {
                if let Some(item) = &active_cinema {
                    CinemaPipMiniWindow { item: item.clone() }
                }
            }

            // Subtle Floating Toast Notification
            if let Some(msg) = toast {
                div {
                    style: "position:fixed;bottom:92px;left:50%;transform:translateX(-50%);padding:10px 18px;border-radius:999px;background:var(--surface2);border:1px solid var(--separator);font-size:13px;box-shadow:0 12px 32px rgba(0,0,0,0.42);z-index:80;",
                    class: "anim-enter",
                    "{msg}"
                }
            }
        }

        // Persistent Spotify Desktop Bottom Playback Deck (visible whenever a track is loaded or in Music tab)
        if current_track.is_some() || active_tab == DesktopTab::Music {
            footer { class: "sp-deck",
                // Left: Track Artwork & Title
                div { class: "sp-deck-track",
                    if let Some(track) = &current_track {
                        if let Some(art) = &track.artwork_url {
                            img {
                                src: "{art}",
                                style: "width:48px;height:48px;border-radius:8px;object-fit:cover;flex-shrink:0;",
                            }
                        }
                        div { style: "min-width:0;display:flex;flex-direction:column;gap:2px;",
                            button {
                                style: "text-align:left;font-size:13px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                onclick: move |_| state.active_tab.set(DesktopTab::Music),
                                "{track.title}"
                            }
                            span {
                                style: "font-size:12px;color:var(--secondary-ink);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                "{track.artist}"
                            }
                        }
                    } else {
                        span { style: "font-size:13px;color:var(--muted-ink);",
                            "Pilih lagu di tab Musik untuk mulai memutar"
                        }
                    }
                }

                // Center: Transport Controls + Tabular Scrubber
                div { class: "sp-deck-controls",
                    div { class: "sp-deck-buttons",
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
                            SvgIcon {
                                path: if is_playing { ICON_PAUSE } else { ICON_PLAY },
                                size: 16,
                                filled: true,
                            }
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
                    }

                    div { class: "scrubber-row tnum",
                        span { "{format_mm_ss(music_time)}" }
                        input {
                            class: "range-slider",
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
                        span { "{format_mm_ss(music_dur)}" }
                    }
                }

                // Right: Listen Together Jam + Volume + Now Playing Panel Toggle
                div { style: "display:flex;align-items:center;justify-content:flex-end;gap:10px;",
                    button {
                        class: if (state.is_jam_active)() { "btn-primary" } else { "btn-ghost" },
                        style: "height:30px;padding:0 10px;font-size:12px;",
                        title: "Dengar Bareng (sinkron dengan iPhone)",
                        onclick: move |_| {
                            let next = !(state.is_jam_active)();
                            state.is_jam_active.set(next);
                            if next && (state.jam_session_id)().is_none() {
                                state.jam_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                            }
                            state.show_toast(if next {
                                "Listen Together aktif · sinkron ke iPhone"
                            } else {
                                "Listen Together dimatikan"
                            });
                        },
                        SvgIcon { path: ICON_USERS, size: 14 }
                        span { if (state.is_jam_active)() { "Jam Aktif" } else { "Jam" } }
                    }

                    SvgIcon { path: ICON_VOLUME, size: 15 }
                    input {
                        class: "range-slider",
                        style: "max-width:92px;",
                        r#type: "range",
                        min: "0",
                        max: "1",
                        step: "0.02",
                        value: "{volume}",
                        oninput: move |ev| {
                            if let Ok(v) = ev.value().parse::<f64>() {
                                state.volume.set(v);
                            }
                        },
                    }

                    if active_tab == DesktopTab::Music {
                        button {
                            class: if (state.music_right_open)() { "icon-btn active" } else { "icon-btn" },
                            title: "Panel Now Playing",
                            onclick: move |_| {
                                let cur = (state.music_right_open)();
                                state.music_right_open.set(!cur);
                            },
                            SvgIcon { path: ICON_PANEL_RIGHT, size: 16 }
                        }
                    }
                }
            }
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
                        status_text.set("Terhubung · Audio/Video aktif".to_owned());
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
            div { class: "modal-sheet", style: "max-width:560px;padding:24px;display:flex;flex-direction:column;gap:18px;",
                div { style: "display:flex;align-items:center;justify-content:space-between;",
                    div { style: "display:flex;align-items:center;gap:10px;",
                        SvgIcon { path: ICON_PHONE, size: 18 }
                        h3 { style: "font-size:17px;font-weight:600;",
                            if let Some(c) = &call {
                                "Panggilan · {c.caller_profile} & {c.callee_profile}"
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
                    style: "height:240px;border-radius:14px;background:var(--surface);border:1px solid var(--separator);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;overflow:hidden;",
                    span { style: "font-size:13px;color:var(--secondary-ink);", "{status_text}" }
                }

                div { style: "display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;",
                    div { style: "display:flex;gap:8px;",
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

                    div { style: "display:flex;gap:8px;",
                        button {
                            class: "btn-secondary",
                            onclick: move |_| {
                                state.is_jam_active.set(true);
                                state.call_overlay_open.set(false);
                                state.active_tab.set(DesktopTab::Music);
                                state.show_toast("Mode Dengar Bareng di dalam panggilan aktif");
                            },
                            SvgIcon { path: ICON_MUSIC, size: 14 }
                            "Musik Bareng"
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
                            "Nonton Bareng"
                        }
                        button {
                            class: "btn-primary",
                            style: "background:var(--sem-danger);color:#fff;",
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
    let embed_url =
        build_embed_url(provider, &item, &EmbedUrlOptions::default()).unwrap_or_default();

    rsx! {
        div { class: "nf-pip-window",
            iframe {
                src: "{embed_url}",
                style: "width:100%;height:100%;border:none;",
                allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                allowfullscreen: true,
            }
            div {
                style: "position:absolute;top:6px;left:8px;right:8px;display:flex;justify-content:space-between;align-items:center;pointer-events:auto;",
                button {
                    class: "presence-pill",
                    style: "background:rgba(0,0,0,0.72);color:#fff;border-color:rgba(255,255,255,0.18);",
                    onclick: move |_| {
                        state.cinema_pip_mode.set(false);
                        state.active_tab.set(DesktopTab::Cinema);
                    },
                    "{item.title}"
                }
                button {
                    class: "icon-btn",
                    style: "width:26px;height:26px;background:rgba(0,0,0,0.72);color:#fff;",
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
