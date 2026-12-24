//! macOS Grouped Workspaces for Kita (Us), Agenda, and System Settings (Color Studio + Auto-Updater).
//! Zero nested cards — uses macOS inset grouped list dividers & custom themed controls.

use crate::icons::{
    ICON_CALENDAR, ICON_CLOSE, ICON_DOWNLOAD, ICON_HEART, ICON_LOGOUT, ICON_PLUS, ICON_REFRESH,
    StreakFlameSvg, SvgIcon,
};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_backend::auth::AuthClient;
use savero_backend::updater::{self, UpdateCheckOutcome};
use savero_core::models::{CoupleProfile, GalleryMemoryItem, WishlistPlace};
use savero_core::theme::CURATED_PRESETS;

#[component]
pub fn UsWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut lightbox_memory = use_signal(|| Option::<GalleryMemoryItem>::None);

    let checkins = (state.daily_checkins)();
    let memories = (state.gallery_memories)();
    let hearts = (state.heart_progress)();
    let briefing = (state.morning_briefing)();
    let briefing_dismissed = (state.briefing_dismissed)();
    let me = (state.profile)().unwrap_or(CoupleProfile::Savero);

    let my_heart_pct = hearts
        .iter()
        .find(|h| h.profile.eq_ignore_ascii_case(me.as_str()))
        .map(|h| h.percentage)
        .unwrap_or(0.0);
    let partner_heart_pct = hearts
        .iter()
        .find(|h| h.profile.eq_ignore_ascii_case(me.partner().as_str()))
        .map(|h| h.percentage)
        .unwrap_or(0.0);

    let fill_my_heart = move |_| {
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let next = (my_heart_pct + 20.0).min(100.0);
        let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
        spawn(async move {
            if supa.upsert_heart_progress(me, &today, next).await.is_ok()
                && let Ok(rows) = supa.load_heart_progress(&today).await
            {
                state.heart_progress.set(rows);
            }
        });
    };

    rsx! {
        div { class: "mac-page-scroll",
            div { class: "mac-page-header",
                h1 { class: "mac-page-title", "Kita" }
                span { class: "streak-chip tnum",
                    StreakFlameSvg { size: 14 }
                    "{checkins.len().max(1)} hari berturut"
                }
            }

            div { class: "split-workspace",
                // LEFT COLUMN: Liquid Heart + Instant-Dismiss Morning Briefing
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    div { class: "panel-card",
                        h2 { style: "font-size:16px;font-weight:600;", "Progres Hati Hari Ini" }

                        div { class: "mac-inset-list",
                            div { class: "mac-list-row", style: "flex-direction:column;align-items:stretch;gap:8px;",
                                div { style: "display:flex;justify-content:space-between;align-items:baseline;",
                                    span { style: "font-size:13px;color:var(--secondary-ink);", "{me.as_str()}" }
                                    span { class: "tnum", style: "font-size:20px;font-weight:600;color:var(--accent);",
                                        "{my_heart_pct:.0}%"
                                    }
                                }
                                div { class: "nf-cw-bar-track", style: "height:5px;border-radius:99px;overflow:hidden;",
                                    div { class: "nf-cw-bar-fill", style: "width:{my_heart_pct:.0}%;" }
                                }
                            }
                            div { class: "mac-list-row", style: "flex-direction:column;align-items:stretch;gap:8px;",
                                div { style: "display:flex;justify-content:space-between;align-items:baseline;",
                                    span { style: "font-size:13px;color:var(--secondary-ink);", "{me.partner().as_str()}" }
                                    span { class: "tnum", style: "font-size:20px;font-weight:600;",
                                        "{partner_heart_pct:.0}%"
                                    }
                                }
                                div { class: "nf-cw-bar-track", style: "height:5px;border-radius:99px;overflow:hidden;",
                                    div {
                                        class: "nf-cw-bar-fill",
                                        style: "width:{partner_heart_pct:.0}%;background:var(--secondary-accent);",
                                    }
                                }
                            }
                        }

                        button {
                            class: "btn-primary",
                            style: "width:100%;",
                            onclick: fill_my_heart,
                            SvgIcon { path: ICON_HEART, size: 15, filled: true }
                            if my_heart_pct >= 100.0 { "Hati hari ini penuh" } else { "Isi Hati +20%" }
                        }
                    }

                    // Morning Briefing Card (Instant dismiss without modal warning)
                    if !briefing_dismissed {
                        if let Some(br) = &briefing {
                            div { class: "panel-card anim-enter",
                                div { style: "display:flex;align-items:center;justify-content:space-between;gap:8px;",
                                    span { class: "truncate", style: "font-weight:600;font-size:15px;",
                                        "{br.headline.as_deref().unwrap_or(\"Ringkasan Pagi Mimo\")}"
                                    }
                                    button {
                                        class: "icon-btn",
                                        style: "width:28px;height:28px;",
                                        title: "Tutup briefing",
                                        onclick: move |_| state.briefing_dismissed.set(true),
                                        SvgIcon { path: ICON_CLOSE, size: 14 }
                                    }
                                }
                                p { style: "font-size:13px;color:var(--secondary-ink);line-height:1.58;white-space:pre-wrap;",
                                    "{br.summary.as_deref().or(br.body.as_deref()).or(br.message.as_deref()).unwrap_or(\"Hari yang tenang untuk kalian berdua.\")}"
                                }
                            }
                        }
                    }
                }

                // RIGHT COLUMN: Instant Feed + Memories Gallery
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Instant Terbaru" }
                        if checkins.is_empty() {
                            span { style: "font-size:13px;color:var(--muted-ink);", "Belum ada Instant hari ini." }
                        } else {
                            div { style: "display:grid;grid-template-columns:repeat(auto-fill,minmax(196px,1fr));gap:12px;",
                                for ch in checkins.iter().take(6) {
                                    div {
                                        key: "ch-{ch.id}",
                                        style: "border-radius:10px;overflow:hidden;background:var(--canvas);border:1px solid var(--separator);min-width:0;",
                                        if let Some(url) = &ch.signed_photo_url {
                                            img {
                                                src: "{url}",
                                                style: "width:100%;height:172px;object-fit:cover;",
                                            }
                                        }
                                        div { style: "padding:10px 12px;display:flex;flex-direction:column;gap:4px;",
                                            div { style: "display:flex;justify-content:space-between;gap:8px;font-size:12px;",
                                                span { style: "font-weight:600;", "{ch.profile.as_str()}" }
                                                span { class: "tnum", style: "color:var(--muted-ink);", "{ch.log_date}" }
                                            }
                                            if let Some(txt) = &ch.diary_text {
                                                span { class: "clamp-2", style: "font-size:12px;color:var(--secondary-ink);", "{txt}" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Galeri Kenangan" }
                        if memories.is_empty() {
                            span { style: "font-size:13px;color:var(--muted-ink);", "Belum ada foto kenangan tersimpan." }
                        } else {
                            div { style: "display:grid;grid-template-columns:repeat(auto-fill,minmax(148px,1fr));gap:10px;",
                                for mem in memories.iter().take(18) {
                                    {
                                        let mem_open = mem.clone();
                                        rsx! {
                                            button {
                                                key: "mem-{mem.id}",
                                                style: "border-radius:10px;overflow:hidden;border:1px solid var(--separator);background:var(--canvas);text-align:left;display:flex;flex-direction:column;",
                                                onclick: move |_| lightbox_memory.set(Some(mem_open.clone())),
                                                if let Some(url) = &mem.signed_photo_url {
                                                    img {
                                                        src: "{url}",
                                                        style: "width:100%;height:132px;object-fit:cover;",
                                                    }
                                                }
                                                div { class: "truncate", style: "padding:8px;font-size:11px;color:var(--secondary-ink);",
                                                    if mem.caption.is_empty() {
                                                        "{mem.created_at.get(..10).unwrap_or(\"\")}"
                                                    } else {
                                                        "{mem.caption}"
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

        if let Some(mem) = &lightbox_memory() {
            div {
                class: "modal-backdrop",
                onclick: move |_| lightbox_memory.set(None),
                div {
                    class: "modal-sheet",
                    style: "max-width:680px;padding:20px;display:flex;flex-direction:column;gap:14px;",
                    onclick: move |ev| ev.stop_propagation(),
                    if let Some(url) = &mem.signed_photo_url {
                        img {
                            src: "{url}",
                            style: "width:100%;max-height:520px;object-fit:contain;border-radius:12px;background:#000;",
                        }
                    }
                    div { style: "display:flex;justify-content:space-between;align-items:center;gap:12px;",
                        div { style: "min-width:0;",
                            div { class: "truncate", style: "font-weight:600;font-size:15px;", "{mem.caption}" }
                            div { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                                "Disimpan oleh {mem.saved_by} · {mem.created_at.get(..10).unwrap_or(\"\")}"
                            }
                        }
                        button {
                            class: "btn-secondary",
                            onclick: move |_| lightbox_memory.set(None),
                            "Tutup"
                        }
                    }
                }
            }
        }
    }
}

#[component]
pub fn AgendaWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut new_place_name = use_signal(String::new);
    let mut new_place_area = use_signal(|| "Semarang".to_owned());

    let shifts = (state.work_shifts)();
    let reminders = (state.reminders)();
    let cycles = (state.cycles)();
    let wishlist = (state.wishlist)();
    let me = (state.profile)().unwrap_or(CoupleProfile::Savero);

    let add_wishlist = move |_| {
        let name = new_place_name().trim().to_owned();
        if name.is_empty() {
            return;
        }
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let place = WishlistPlace {
            id: uuid::Uuid::new_v4().to_string(),
            name,
            category: "kafe".to_owned(),
            map_url: None,
            area: new_place_area().trim().to_owned(),
            budget_estimate: "Rp50rb–150rb".to_owned(),
            priority: "normal".to_owned(),
            requested_by: me.as_str().to_owned(),
            notes: None,
            is_visited: Some(false),
        };
        new_place_name.set(String::new());
        spawn(async move {
            if supa.add_wishlist_place(&place).await.is_ok() {
                if let Ok(wl) = supa.load_wishlist_places().await {
                    state.wishlist.set(wl);
                }
                state.show_toast("Ditambahkan ke Wishlist");
            }
        });
    };

    rsx! {
        div { class: "mac-page-scroll",
            div { class: "mac-page-header",
                h1 { class: "mac-page-title", "Agenda" }
                span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                    "{shifts.len()} shift · {wishlist.len()} wishlist"
                }
            }

            div { class: "split-workspace",
                // LEFT: Shifts & Reminders (Inset Grouped Lists)
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    div { class: "panel-card",
                        div { style: "display:flex;align-items:center;gap:8px;",
                            SvgIcon { path: ICON_CALENDAR, size: 16 }
                            h2 { style: "font-size:16px;font-weight:600;", "Jadwal Shift" }
                        }
                        if shifts.is_empty() {
                            span { style: "font-size:13px;color:var(--muted-ink);", "Belum ada jadwal shift tercatat." }
                        } else {
                            div { class: "mac-inset-list", style: "max-height:360px;overflow-y:auto;",
                                for sh in shifts.iter().take(16) {
                                    div {
                                        key: "sh-{sh.id}",
                                        class: "mac-list-row",
                                        div { style: "min-width:0;",
                                            div { class: "tnum", style: "font-size:13px;font-weight:500;", "{sh.shift_date}" }
                                            div { class: "truncate", style: "font-size:12px;color:var(--secondary-ink);",
                                                "{sh.profile} · {sh.display_label()}"
                                            }
                                        }
                                        if let Some(st) = &sh.start_time {
                                            span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);flex-shrink:0;",
                                                "{st}–{sh.end_time.as_deref().unwrap_or(\"\")}"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Pengingat Berdua" }
                        if reminders.is_empty() {
                            span { style: "font-size:13px;color:var(--muted-ink);", "Tidak ada pengingat aktif." }
                        } else {
                            div { class: "mac-inset-list",
                                for r in reminders.iter().take(10) {
                                    div {
                                        key: "rem-{r.id}",
                                        class: "mac-list-row",
                                        span { class: "truncate", style: "font-size:13px;", "{r.title}" }
                                        span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);flex-shrink:0;",
                                            "{r.fire_at.get(..10).unwrap_or(\"\")}"
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // RIGHT: Cycle Summary & Wishlist Places
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    if let Some(latest) = cycles.first() {
                        div { class: "panel-card",
                            h3 { style: "font-size:16px;font-weight:600;", "Siklus Terakhir" }
                            div { class: "mac-stat-row",
                                div { class: "mac-stat-cell",
                                    span { style: "font-size:12px;color:var(--muted-ink);", "Mulai terakhir" }
                                    span { class: "tnum", style: "font-size:20px;font-weight:600;", "{latest.start_date}" }
                                }
                                div { class: "mac-stat-cell",
                                    span { style: "font-size:12px;color:var(--muted-ink);", "Panjang siklus" }
                                    span { class: "tnum", style: "font-size:20px;font-weight:600;", "{latest.cycle_length} hari" }
                                }
                                div { class: "mac-stat-cell",
                                    span { style: "font-size:12px;color:var(--muted-ink);", "Durasi haid" }
                                    span { class: "tnum", style: "font-size:20px;font-weight:600;", "{latest.period_length} hari" }
                                }
                            }
                        }
                    }

                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Wishlist Tempat Berdua" }
                        div { style: "display:flex;gap:8px;flex-wrap:wrap;",
                            input {
                                class: "text-input",
                                style: "flex:1;min-width:160px;",
                                placeholder: "Nama kafe atau tempat",
                                value: "{new_place_name}",
                                oninput: move |ev| new_place_name.set(ev.value()),
                            }
                            input {
                                class: "text-input",
                                style: "width:130px;",
                                placeholder: "Area",
                                value: "{new_place_area}",
                                oninput: move |ev| new_place_area.set(ev.value()),
                            }
                            button {
                                class: "btn-primary",
                                onclick: add_wishlist,
                                SvgIcon { path: ICON_PLUS, size: 15 }
                                "Tambah"
                            }
                        }

                        div { class: "mac-inset-list",
                            for w in wishlist.iter() {
                                div {
                                    key: "wl-{w.id}",
                                    class: "mac-list-row",
                                    div { style: "min-width:0;",
                                        div { class: "truncate", style: "font-weight:500;font-size:14px;", "{w.name}" }
                                        div { class: "truncate", style: "font-size:12px;color:var(--secondary-ink);",
                                            "{w.area} · {w.budget_estimate}"
                                        }
                                    }
                                    span { style: "font-size:12px;color:var(--muted-ink);flex-shrink:0;",
                                        if w.is_visited == Some(true) {
                                            "Dikunjungi"
                                        } else {
                                            "Usulan {w.requested_by}"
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

#[component]
pub fn SettingsWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut checking_upd = use_signal(|| false);

    let prefs = (state.prefs)();
    let cfg = (state.config)();
    let profile = (state.profile)();
    let available = (state.available_update)();
    let upd_pct = (state.update_progress)();
    let upd_status = (state.update_status)();

    let check_now = move |_| {
        checking_upd.set(true);
        let cfg_now = (state.config)();
        spawn(async move {
            match updater::check_for_update(&cfg_now).await {
                Ok(UpdateCheckOutcome::Available(manifest)) => {
                    state
                        .update_status
                        .set(format!("Versi baru v{} tersedia", manifest.version));
                    state.available_update.set(Some(manifest));
                }
                Ok(UpdateCheckOutcome::UpToDate { current }) => {
                    state
                        .update_status
                        .set(format!("Sudah versi terbaru (v{current})"));
                    state.show_toast("Aplikasi sudah di versi terbaru");
                }
                Err(e) => {
                    state.update_status.set(format!("Cek update: {e}"));
                }
            }
            checking_upd.set(false);
        });
    };

    let install_update = move |_| {
        let Some(manifest) = (state.available_update)() else {
            return;
        };
        state.update_progress.set(Some(1));
        spawn(async move {
            match updater::download_and_verify_installer(&manifest, |pct| {
                state.update_progress.set(Some(pct));
            })
            .await
            {
                Ok(path) => {
                    let _ = updater::spawn_silent_installer_and_exit(&path);
                }
                Err(e) => {
                    state.update_progress.set(None);
                    state.show_toast(format!("Gagal memasang update: {e}"));
                }
            }
        });
    };

    let sign_out = move |_| {
        let cfg_now = (state.config)();
        let token = (state.session)()
            .map(|s| s.access_token)
            .unwrap_or_default();
        spawn(async move {
            let auth = AuthClient::new(cfg_now);
            auth.sign_out(&token).await;
            state.session.set(None);
            state.profile.set(None);
            state.supabase.set(None);
            state.realtime_handle.set(None);
        });
    };

    let font_pct = ((f64::from(prefs.subtitle_appearance.font_size_px) - 16.0) / 18.0 * 100.0)
        .clamp(0.0, 100.0);
    let bg_pct =
        (f64::from(prefs.subtitle_appearance.bg_opacity_pct) / 90.0 * 100.0).clamp(0.0, 100.0);

    rsx! {
        div { class: "mac-page-scroll",
            div { class: "mac-page-header",
                h1 { class: "mac-page-title", "Pengaturan" }
                span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                    "Desktop v{cfg.app_version}"
                }
            }

            div { class: "split-workspace",
                // LEFT: 1:1 iOS ThemeEngine Color Studio + Subtitle Settings
                div { class: "panel-card",
                    div { style: "display:flex;flex-direction:column;gap:4px;",
                        h2 { style: "font-size:16px;font-weight:600;", "Tampilan & Palet Tema" }
                        p { style: "font-size:13px;color:var(--secondary-ink);",
                            "Enam palet resmi yang sama persis dengan aplikasi iPhone."
                        }
                    }

                    div { style: "display:grid;grid-template-columns:1fr 1fr;gap:10px;",
                        for preset in CURATED_PRESETS {
                            {
                                let is_active = prefs.theme.preset_id == preset.id;
                                rsx! {
                                    button {
                                        key: "{preset.id}",
                                        style: format!(
                                            "padding:12px 14px;border-radius:10px;border:2px solid {};background:{};color:{};display:flex;align-items:center;justify-content:space-between;text-align:left;transition:transform 140ms var(--ease-apple);",
                                            if is_active { preset.accent.hex_string() } else { "var(--separator)".to_owned() },
                                            preset.primary.hex_string(),
                                            if preset.primary.relative_luminance() > 0.34 { "#141312" } else { "#F5F4F2" }
                                        ),
                                        onclick: move |_| {
                                            let mut next = (state.prefs)();
                                            next.theme.preset_id = preset.id.to_owned();
                                            next.theme.custom_primary_hex = None;
                                            next.theme.custom_accent_hex = None;
                                            state.save_prefs(next);
                                        },
                                        span { style: "font-size:13px;font-weight:500;", "{preset.name}" }
                                        span {
                                            style: "width:14px;height:14px;border-radius:50%;background:{preset.accent.hex_string()};flex-shrink:0;",
                                        }
                                    }
                                }
                            }
                        }
                    }

                    div { class: "mac-inset-list", style: "margin-top:4px;",
                        div { class: "mac-list-row", style: "flex-direction:column;align-items:stretch;gap:8px;",
                            div { style: "display:flex;justify-content:space-between;font-size:13px;",
                                span { "Ukuran subtitle Cinema" }
                                span { class: "tnum", style: "color:var(--secondary-ink);", "{prefs.subtitle_appearance.font_size_px}px" }
                            }
                            input {
                                class: "range-slider",
                                style: "background:linear-gradient(90deg, var(--accent) {font_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {font_pct:.1}%);",
                                r#type: "range",
                                min: "16",
                                max: "34",
                                value: "{prefs.subtitle_appearance.font_size_px}",
                                oninput: move |ev| {
                                    if let Ok(v) = ev.value().parse::<u8>() {
                                        let mut next = (state.prefs)();
                                        next.subtitle_appearance.font_size_px = v;
                                        state.save_prefs(next);
                                    }
                                },
                            }
                        }
                        div { class: "mac-list-row", style: "flex-direction:column;align-items:stretch;gap:8px;",
                            div { style: "display:flex;justify-content:space-between;font-size:13px;",
                                span { "Opasitas latar subtitle" }
                                span { class: "tnum", style: "color:var(--secondary-ink);", "{prefs.subtitle_appearance.bg_opacity_pct}%" }
                            }
                            input {
                                class: "range-slider",
                                style: "background:linear-gradient(90deg, var(--accent) {bg_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {bg_pct:.1}%);",
                                r#type: "range",
                                min: "0",
                                max: "90",
                                value: "{prefs.subtitle_appearance.bg_opacity_pct}",
                                oninput: move |ev| {
                                    if let Ok(v) = ev.value().parse::<u8>() {
                                        let mut next = (state.prefs)();
                                        next.subtitle_appearance.bg_opacity_pct = v;
                                        state.save_prefs(next);
                                    }
                                },
                            }
                        }
                    }
                }

                // RIGHT: Auto-Update & Account
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    div { class: "panel-card",
                        h2 { style: "font-size:16px;font-weight:600;", "Pembaruan Otomatis" }
                        div { class: "mac-inset-list",
                            div { class: "mac-list-row",
                                span { style: "font-size:13px;color:var(--secondary-ink);", "Versi terpasang" }
                                span { class: "tnum", style: "font-size:13px;font-weight:500;", "v{cfg.app_version}" }
                            }
                            div { class: "mac-list-row",
                                span { style: "font-size:13px;color:var(--secondary-ink);", "Sumber rilis" }
                                span { class: "truncate", style: "font-family:var(--font-mono);font-size:12px;max-width:220px;text-align:right;", "{cfg.github_repo}" }
                            }
                            div { class: "mac-list-row",
                                span { style: "font-size:13px;color:var(--secondary-ink);", "Status" }
                                span { style: "font-size:13px;", "{upd_status}" }
                            }
                        }

                        div { style: "display:flex;gap:8px;flex-wrap:wrap;",
                            button {
                                class: "btn-secondary",
                                disabled: checking_upd(),
                                onclick: check_now,
                                SvgIcon { path: ICON_REFRESH, size: 15 }
                                if checking_upd() { "Mengecek..." } else { "Cek Update" }
                            }
                            if let Some(m) = &available {
                                button {
                                    class: "btn-primary",
                                    disabled: upd_pct.is_some(),
                                    onclick: install_update,
                                    SvgIcon { path: ICON_DOWNLOAD, size: 15 }
                                    if let Some(p) = upd_pct {
                                        "Mengunduh {p}%"
                                    } else {
                                        "Pasang v{m.version}"
                                    }
                                }
                            }
                        }
                    }

                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Akun Terhubung" }
                        if let Some(p) = profile {
                            div { style: "display:flex;align-items:center;justify-content:space-between;gap:12px;",
                                div { style: "display:flex;align-items:center;gap:12px;min-width:0;",
                                    img {
                                        src: state.chibi_url(p, "bahagia"),
                                        style: "width:44px;height:44px;border-radius:50%;object-fit:cover;border:1px solid var(--separator);flex-shrink:0;",
                                    }
                                    div { style: "min-width:0;",
                                        div { class: "truncate", style: "font-weight:600;font-size:15px;", "{p.as_str()}" }
                                        div { class: "truncate", style: "font-size:12px;color:var(--secondary-ink);", "{p.role_subtitle()}" }
                                    }
                                }
                                button {
                                    class: "btn-secondary",
                                    onclick: sign_out,
                                    SvgIcon { path: ICON_LOGOUT, size: 15 }
                                    "Keluar"
                                }
                            }
                        }
                        div { style: "font-size:11px;color:var(--muted-ink);",
                            "Savero & Soffie Pure Rust Desktop · macOS HIG · unslop by @heydamir"
                        }
                    }
                }
            }
        }
    }
}
