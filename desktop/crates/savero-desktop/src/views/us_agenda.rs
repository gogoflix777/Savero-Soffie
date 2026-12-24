//! Horizontal Desktop Workspaces for Kita (Us), Agenda, and Settings / Color Studio / Auto-Updater.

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
        div { class: "split-workspace",
            // LEFT COLUMN: Liquid Heart + Streak + Instant-Dismiss Morning Briefing
            div { style: "display:flex;flex-direction:column;gap:20px;",
                div { class: "panel-card",
                    div { style: "display:flex;align-items:center;justify-content:space-between;",
                        h2 { style: "font-family:var(--font-display);font-size:20px;font-weight:600;", "Kita Hari Ini" }
                        span { class: "streak-chip tnum",
                            StreakFlameSvg { size: 15 }
                            "{checkins.len().max(1)} hari"
                        }
                    }

                    div { style: "display:grid;grid-template-columns:1fr 1fr;gap:12px;",
                        div {
                            style: "padding:14px;border-radius:12px;background:var(--canvas);border:1px solid var(--separator);display:flex;flex-direction:column;gap:6px;",
                            span { style: "font-size:12px;color:var(--secondary-ink);", "{me.as_str()}" }
                            span { class: "tnum", style: "font-size:24px;font-weight:600;color:var(--accent);",
                                "{my_heart_pct:.0}%"
                            }
                            div { class: "nf-cw-bar-track", style: "border-radius:99px;overflow:hidden;",
                                div { class: "nf-cw-bar-fill", style: "width:{my_heart_pct:.0}%;" }
                            }
                        }
                        div {
                            style: "padding:14px;border-radius:12px;background:var(--canvas);border:1px solid var(--separator);display:flex;flex-direction:column;gap:6px;",
                            span { style: "font-size:12px;color:var(--secondary-ink);", "{me.partner().as_str()}" }
                            span { class: "tnum", style: "font-size:24px;font-weight:600;",
                                "{partner_heart_pct:.0}%"
                            }
                            div { class: "nf-cw-bar-track", style: "border-radius:99px;overflow:hidden;",
                                div {
                                    class: "nf-cw-bar-fill",
                                    style: "width:{partner_heart_pct:.0}%;background:var(--secondary-accent);",
                                }
                            }
                        }
                    }

                    button {
                        class: "btn-primary",
                        onclick: fill_my_heart,
                        SvgIcon { path: ICON_HEART, size: 16, filled: true }
                        if my_heart_pct >= 100.0 { "Hati hari ini penuh" } else { "Isi Hati +20%" }
                    }
                }

                // Morning Briefing Card (Instant dismiss without modal warning!)
                if !briefing_dismissed {
                    if let Some(br) = &briefing {
                        div { class: "panel-card anim-enter",
                            div { style: "display:flex;align-items:center;justify-content:space-between;",
                                span { style: "font-weight:600;font-size:15px;",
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
                            p { style: "font-size:13px;color:var(--secondary-ink);line-height:1.55;white-space:pre-wrap;",
                                "{br.summary.as_deref().or(br.body.as_deref()).or(br.message.as_deref()).unwrap_or(\"Hari yang tenang untuk kalian berdua.\")}"
                            }
                        }
                    }
                }
            }

            // RIGHT COLUMN: Instant Feed + Memories Gallery
            div { style: "display:flex;flex-direction:column;gap:24px;",
                div { class: "panel-card",
                    h3 { style: "font-size:16px;font-weight:600;", "Instant Terbaru" }
                    if checkins.is_empty() {
                        span { style: "font-size:13px;color:var(--muted-ink);", "Belum ada Instant hari ini." }
                    } else {
                        div { style: "display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:12px;",
                            for ch in checkins.iter().take(6) {
                                div {
                                    key: "ch-{ch.id}",
                                    style: "border-radius:12px;overflow:hidden;background:var(--canvas);border:1px solid var(--separator);",
                                    if let Some(url) = &ch.signed_photo_url {
                                        img {
                                            src: "{url}",
                                            style: "width:100%;height:180px;object-fit:cover;display:block;",
                                        }
                                    }
                                    div { style: "padding:10px 12px;display:flex;flex-direction:column;gap:4px;",
                                        div { style: "display:flex;justify-content:space-between;font-size:12px;",
                                            span { style: "font-weight:600;", "{ch.profile.as_str()}" }
                                            span { class: "tnum", style: "color:var(--muted-ink);", "{ch.log_date}" }
                                        }
                                        if let Some(txt) = &ch.diary_text {
                                            span { style: "font-size:12px;color:var(--secondary-ink);", "{txt}" }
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
                        div { style: "display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:10px;",
                            for mem in memories.iter().take(18) {
                                {
                                    let mem_open = mem.clone();
                                    rsx! {
                                        button {
                                            key: "mem-{mem.id}",
                                            style: "border-radius:10px;overflow:hidden;border:1px solid var(--separator);background:var(--canvas);text-align:left;",
                                            onclick: move |_| lightbox_memory.set(Some(mem_open.clone())),
                                            if let Some(url) = &mem.signed_photo_url {
                                                img {
                                                    src: "{url}",
                                                    style: "width:100%;height:140px;object-fit:cover;display:block;",
                                                }
                                            }
                                            div { style: "padding:8px;font-size:11px;color:var(--secondary-ink);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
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
                    div { style: "display:flex;justify-content:space-between;align-items:center;",
                        div {
                            div { style: "font-weight:600;font-size:15px;", "{mem.caption}" }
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
        div { class: "split-workspace",
            // LEFT: Shifts & Reminders
            div { style: "display:flex;flex-direction:column;gap:20px;",
                div { class: "panel-card",
                    div { style: "display:flex;align-items:center;gap:8px;",
                        SvgIcon { path: ICON_CALENDAR, size: 17 }
                        h2 { style: "font-size:17px;font-weight:600;", "Jadwal Shift & Kegiatan" }
                    }
                    if shifts.is_empty() {
                        span { style: "font-size:13px;color:var(--muted-ink);", "Belum ada jadwal shift tercatat." }
                    } else {
                        div { style: "display:flex;flex-direction:column;gap:8px;max-height:360px;overflow-y:auto;",
                            for sh in shifts.iter().take(16) {
                                div {
                                    key: "sh-{sh.id}",
                                    style: "display:flex;justify-content:space-between;align-items:center;padding:10px 12px;border-radius:10px;background:var(--canvas);border:1px solid var(--separator);",
                                    div {
                                        div { class: "tnum", style: "font-size:13px;font-weight:600;", "{sh.shift_date}" }
                                        div { style: "font-size:12px;color:var(--secondary-ink);",
                                            "{sh.profile} · {sh.display_label()}"
                                        }
                                    }
                                    if let Some(st) = &sh.start_time {
                                        span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                                            "{st}–{sh.end_time.as_deref().unwrap_or(\"\")}"
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                div { class: "panel-card",
                    h3 { style: "font-size:15px;font-weight:600;", "Pengingat Berdua" }
                    if reminders.is_empty() {
                        span { style: "font-size:13px;color:var(--muted-ink);", "Tidak ada pengingat aktif." }
                    } else {
                        for r in reminders.iter().take(10) {
                            div {
                                key: "rem-{r.id}",
                                style: "display:flex;justify-content:space-between;font-size:13px;padding:8px 0;border-bottom:1px solid var(--separator);",
                                span { "{r.title}" }
                                span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);",
                                    "{r.fire_at.get(..10).unwrap_or(\"\")}"
                                }
                            }
                        }
                    }
                }
            }

            // RIGHT: Cycle Summary & Wishlist Places
            div { style: "display:flex;flex-direction:column;gap:20px;",
                if let Some(latest) = cycles.first() {
                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Siklus Terakhir" }
                        div { style: "display:flex;gap:24px;",
                            div {
                                div { style: "font-size:12px;color:var(--muted-ink);", "Mulai terakhir" }
                                div { class: "tnum", style: "font-size:18px;font-weight:600;", "{latest.start_date}" }
                            }
                            div {
                                div { style: "font-size:12px;color:var(--muted-ink);", "Panjang siklus" }
                                div { class: "tnum", style: "font-size:18px;font-weight:600;", "{latest.cycle_length} hari" }
                            }
                            div {
                                div { style: "font-size:12px;color:var(--muted-ink);", "Durasi haid" }
                                div { class: "tnum", style: "font-size:18px;font-weight:600;", "{latest.period_length} hari" }
                            }
                        }
                    }
                }

                div { class: "panel-card",
                    h3 { style: "font-size:16px;font-weight:600;", "Wishlist Tempat Berdua" }
                    div { style: "display:flex;gap:8px;",
                        input {
                            class: "text-input",
                            placeholder: "Nama kafe / tempat impian...",
                            value: "{new_place_name}",
                            oninput: move |ev| new_place_name.set(ev.value()),
                        }
                        input {
                            class: "text-input",
                            style: "max-width:140px;",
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

                    div { style: "display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:10px;",
                        for w in wishlist.iter() {
                            div {
                                key: "wl-{w.id}",
                                style: "padding:12px;border-radius:12px;background:var(--canvas);border:1px solid var(--separator);display:flex;flex-direction:column;gap:4px;",
                                div { style: "font-weight:600;font-size:14px;", "{w.name}" }
                                div { style: "font-size:12px;color:var(--secondary-ink);",
                                    "{w.area} · {w.budget_estimate}"
                                }
                                div { style: "font-size:11px;color:var(--muted-ink);",
                                    "Usulan {w.requested_by}"
                                    if w.is_visited == Some(true) { " · Sudah dikunjungi" }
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

    rsx! {
        div { class: "split-workspace",
            // LEFT: 1:1 iOS ThemeEngine Color Studio
            div { class: "panel-card",
                h2 { style: "font-size:18px;font-weight:600;", "Tema & Color Studio" }
                p { style: "font-size:13px;color:var(--secondary-ink);",
                    "Memakai 6 palet resmi yang sama persis dengan ThemeEngine iOS."
                }
                div { style: "display:grid;grid-template-columns:1fr 1fr;gap:10px;",
                    for preset in CURATED_PRESETS {
                        {
                            let is_active = prefs.theme.preset_id == preset.id;
                            rsx! {
                                button {
                                    key: "{preset.id}",
                                    style: format!(
                                        "padding:12px;border-radius:12px;border:2px solid {};background:{};color:{};display:flex;align-items:center;justify-content:space-between;text-align:left;",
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
                                    span { style: "font-size:13px;font-weight:600;", "{preset.name}" }
                                    span {
                                        style: "width:16px;height:16px;border-radius:50%;background:{preset.accent.hex_string()};",
                                    }
                                }
                            }
                        }
                    }
                }

                // Subtitle Netflix Preferences
                div { style: "margin-top:8px;padding-top:16px;border-top:1px solid var(--separator);display:flex;flex-direction:column;gap:10px;",
                    span { style: "font-size:14px;font-weight:600;", "Tampilan Subtitle Cinema" }
                    div { style: "display:flex;align-items:center;justify-content:space-between;font-size:13px;",
                        span { "Ukuran teks ({prefs.subtitle_appearance.font_size_px}px)" }
                        input {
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
                    div { style: "display:flex;align-items:center;justify-content:space-between;font-size:13px;",
                        span { "Latar belakang ({prefs.subtitle_appearance.bg_opacity_pct}%)" }
                        input {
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

            // RIGHT: Account & GitHub Auto-Update Control Center
            div { style: "display:flex;flex-direction:column;gap:20px;",
                div { class: "panel-card",
                    h2 { style: "font-size:18px;font-weight:600;", "Auto-Update GitHub" }
                    div { style: "display:flex;justify-content:space-between;font-size:13px;",
                        span { style: "color:var(--secondary-ink);", "Versi terpasang" }
                        span { class: "tnum", style: "font-weight:600;", "v{cfg.app_version}" }
                    }
                    div { style: "display:flex;justify-content:space-between;font-size:13px;",
                        span { style: "color:var(--secondary-ink);", "Repo rilis" }
                        span { style: "font-family:var(--font-mono);font-size:12px;", "{cfg.github_repo}" }
                    }
                    div { style: "font-size:13px;color:var(--secondary-ink);", "{upd_status}" }

                    div { style: "display:flex;gap:8px;flex-wrap:wrap;",
                        button {
                            class: "btn-secondary",
                            disabled: checking_upd(),
                            onclick: check_now,
                            SvgIcon { path: ICON_REFRESH, size: 15 }
                            if checking_upd() { "Mengecek..." } else { "Cek Update Sekarang" }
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
                                    "Pasang v{m.version} Otomatis"
                                }
                            }
                        }
                    }
                }

                div { class: "panel-card",
                    h3 { style: "font-size:16px;font-weight:600;", "Akun Terhubung" }
                    if let Some(p) = profile {
                        div { style: "display:flex;align-items:center;justify-content:space-between;",
                            div { style: "display:flex;align-items:center;gap:12px;",
                                img {
                                    src: state.chibi_url(p, "bahagia"),
                                    style: "width:44px;height:44px;border-radius:50%;object-fit:cover;border:1px solid var(--separator);",
                                }
                                div {
                                    div { style: "font-weight:600;font-size:15px;", "{p.as_str()}" }
                                    div { style: "font-size:12px;color:var(--secondary-ink);", "{p.role_subtitle()}" }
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
                        "Savero & Soffie Pure Rust Desktop · UI refinement inspired by impeccable & unslop by @heydamir"
                    }
                }
            }
        }
    }
}
