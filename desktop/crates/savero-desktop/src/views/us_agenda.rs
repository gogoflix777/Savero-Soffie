//! macOS Grouped Workspaces for Kita (Us), Agenda, and System Settings (1:1 iOS Color + Wallpaper Studio).
//! Zero nested cards — macOS inset grouped dividers, animated triple-wave Liquid Heart,
//! live ticking Anniversary Counter, 3x2 Chibi Mood Selector, and per-account cloud theme sync.

use crate::icons::{
    ICON_CALENDAR, ICON_CLOSE, ICON_CLOUD_CHECK, ICON_DOWNLOAD, ICON_LOGOUT, ICON_PALETTE,
    ICON_PLUS, ICON_REFRESH, ICON_ROTATE_CCW, ICON_WALLPAPER, InteractiveLiquidHeartSvg,
    StreakFlameSvg, SvgIcon,
};
use crate::state::{AppState, mood_to_slug};
use dioxus::prelude::*;
use savero_backend::auth::AuthClient;
use savero_backend::updater::{self, UpdateCheckOutcome};
use savero_core::models::{CoupleProfile, WishlistPlace};
use savero_core::theme::{ACCENT_SWATCHES, CHAT_WALLPAPERS, CURATED_PRESETS, PRIMARY_SWATCHES};

const MOOD_OPTIONS: [(&str, &str); 6] = [
    ("bahagia", "Senang"),
    ("gemas-sayang", "Rindu"),
    ("serius", "Tenang"),
    ("semangat", "Semangat"),
    ("mengantuk", "Lelah"),
    ("sedih", "Sedih"),
];

#[derive(Clone, Copy, PartialEq, Eq)]
enum MemoryFilter {
    All,
    Instant,
    Chat,
}

#[derive(Clone, PartialEq)]
struct MemoryLightboxData {
    url: String,
    caption: String,
    subtitle: String,
    badge: &'static str,
}

#[component]
pub fn UsWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut lightbox = use_signal(|| Option::<MemoryLightboxData>::None);
    let mut memory_filter = use_signal(|| MemoryFilter::All);
    let mut heart_pulse = use_signal(|| 0u32);
    let mut now_secs = use_signal(|| chrono::Utc::now().timestamp());

    // Live 1-second Anniversary Timer (matches iOS KitaHubView.swift TimelineView)
    use_effect(move || {
        spawn(async move {
            loop {
                tokio::time::sleep(std::time::Duration::from_secs(1)).await;
                now_secs.set(chrono::Utc::now().timestamp());
            }
        });
    });

    let checkins = (state.daily_checkins)();
    let memories = (state.gallery_memories)();
    let hearts = (state.heart_progress)();
    let briefing = (state.morning_briefing)();
    let briefing_dismissed = (state.briefing_dismissed)();
    let me = (state.profile)().unwrap_or(CoupleProfile::Savero);
    let partner = me.partner();
    let my_mood = (state.my_mood)();
    let anniv_str = (state.anniversary_date)();

    let partner_mood = checkins
        .iter()
        .find(|c| c.profile == partner)
        .map(|c| mood_to_slug(&c.expression))
        .unwrap_or("bahagia");

    let my_heart_pct = hearts
        .iter()
        .find(|h| h.profile.eq_ignore_ascii_case(me.as_str()))
        .map(|h| h.percentage)
        .unwrap_or(0.0);
    let partner_heart_pct = hearts
        .iter()
        .find(|h| h.profile.eq_ignore_ascii_case(partner.as_str()))
        .map(|h| h.percentage)
        .unwrap_or(0.0);

    let (days, hours, mins, secs) = compute_together_elapsed(&anniv_str, now_secs());

    let fill_my_heart = move |_| {
        heart_pulse.set(heart_pulse().wrapping_add(1));
        let next = (my_heart_pct + 20.0).min(100.0);
        let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
        // Optimistic immediate liquid wave rise
        let mut updated = (state.heart_progress)();
        if let Some(row) = updated
            .iter_mut()
            .find(|h| h.profile.eq_ignore_ascii_case(me.as_str()))
        {
            row.percentage = next;
        } else {
            updated.push(savero_core::models::DailyHeartProgressRow {
                profile: me.as_str().to_owned(),
                progress_date: today.clone(),
                percentage: next,
            });
        }
        state.heart_progress.set(updated);

        if let Some(supa) = (state.supabase)() {
            spawn(async move {
                if supa.upsert_heart_progress(me, &today, next).await.is_ok()
                    && let Ok(rows) = supa.load_heart_progress(&today).await
                {
                    state.heart_progress.set(rows);
                }
            });
        }
    };

    let reset_my_heart = move |_| {
        heart_pulse.set(heart_pulse().wrapping_add(1));
        let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
        let mut updated = (state.heart_progress)();
        if let Some(row) = updated
            .iter_mut()
            .find(|h| h.profile.eq_ignore_ascii_case(me.as_str()))
        {
            row.percentage = 0.0;
        }
        state.heart_progress.set(updated);
        if let Some(supa) = (state.supabase)() {
            spawn(async move {
                let _ = supa.upsert_heart_progress(me, &today, 0.0).await;
            });
        }
    };

    let instant_with_photos: Vec<_> = checkins
        .iter()
        .filter(|c| c.signed_photo_url.is_some())
        .collect();
    let total_photos = instant_with_photos.len() + memories.len();

    rsx! {
        div { class: "mac-page-scroll stage-fade",
            div { class: "mac-page-header",
                h1 { class: "mac-page-title", "Kita" }
                span { class: "streak-chip tnum",
                    StreakFlameSvg { size: 14 }
                    "{checkins.len().max(1)} hari berturut"
                }
            }

            div { class: "split-workspace",
                // LEFT COLUMN: Live Time Together Counter + 2.5D Chibi & Liquid Heart Stage + Briefing
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    // 1. Live Ticking Anniversary Counter (Exact iOS KitaHubView Parity)
                    div { class: "panel-card",
                        div { style: "display:flex;align-items:baseline;justify-content:space-between;gap:8px;",
                            span { style: "font-size:13px;font-weight:500;color:var(--secondary-ink);",
                                "Waktu Bersama"
                            }
                            span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);",
                                "{format_indonesian_date(&anniv_str)}"
                            }
                        }

                        div { class: "kita-counter-row",
                            div { class: "kita-counter-col",
                                span { class: "kita-counter-val accent tnum", "{days}" }
                                span { class: "kita-counter-lbl", "Hari" }
                            }
                            div { class: "kita-counter-div" }
                            div { class: "kita-counter-col",
                                span { class: "kita-counter-val tnum", "{hours:02}" }
                                span { class: "kita-counter-lbl", "Jam" }
                            }
                            div { class: "kita-counter-div" }
                            div { class: "kita-counter-col",
                                span { class: "kita-counter-val tnum", "{mins:02}" }
                                span { class: "kita-counter-lbl", "Menit" }
                            }
                            div { class: "kita-counter-div" }
                            div { class: "kita-counter-col",
                                span { class: "kita-counter-val tnum", "{secs:02}" }
                                span { class: "kita-counter-lbl", "Detik" }
                            }
                        }
                    }

                    // 2. Hybrid 2.5D Chibi Stage + Interactive Triple-Wave Liquid Heart + 3x2 Mood Grid
                    div { class: "panel-card",
                        div { class: "kita-chibi-stage",
                            div { class: "kita-chibi-col",
                                img {
                                    class: "kita-chibi-img partner",
                                    src: state.chibi_url(partner, partner_mood),
                                }
                                span { class: "truncate tnum", style: "font-size:12px;font-weight:500;text-align:center;",
                                    "{partner.as_str()} · {partner_heart_pct:.0}%"
                                }
                            }

                            button {
                                class: "kita-heart-btn",
                                title: if my_heart_pct >= 100.0 {
                                    "Hati hari ini penuh!"
                                } else {
                                    "Klik untuk isi hati +20%"
                                },
                                onclick: fill_my_heart,
                                InteractiveLiquidHeartSvg {
                                    percentage: my_heart_pct,
                                    is_full_glow: my_heart_pct >= 100.0 && partner_heart_pct >= 100.0,
                                    pulse_token: heart_pulse(),
                                }
                            }

                            div { class: "kita-chibi-col",
                                img {
                                    class: "kita-chibi-img mine",
                                    src: state.chibi_url(me, &my_mood),
                                }
                                span { class: "truncate tnum", style: "font-size:12px;font-weight:500;text-align:center;",
                                    "{me.as_str()} · {my_heart_pct:.0}%"
                                }
                            }
                        }

                        div { style: "display:flex;align-items:center;justify-content:center;gap:8px;font-size:12px;color:var(--secondary-ink);",
                            span {
                                if my_heart_pct >= 100.0 {
                                    "Hati hari ini penuh · tersinkron dengan iPhone"
                                } else {
                                    "Klik hati cair di tengah untuk mengisi (+20%)"
                                }
                            }
                            if my_heart_pct > 0.0 {
                                button {
                                    class: "icon-btn",
                                    style: "width:24px;height:24px;",
                                    title: "Reset hati hari ini",
                                    onclick: reset_my_heart,
                                    SvgIcon { path: ICON_ROTATE_CCW, size: 12 }
                                }
                            }
                        }

                        div { style: "height:1px;background:var(--separator);" }

                        // Calm 3x2 Quick Mood Grid (live-updates My Chibi expression!)
                        div { style: "display:flex;flex-direction:column;gap:8px;",
                            span { style: "font-size:12px;font-weight:500;color:var(--secondary-ink);",
                                "Suasana Hati {me.as_str()}"
                            }
                            div { class: "kita-mood-grid",
                                for (slug, label) in MOOD_OPTIONS {
                                    {
                                        let selected = my_mood == slug;
                                        rsx! {
                                            button {
                                                key: "mood-{slug}",
                                                class: if selected { "kita-mood-btn active" } else { "kita-mood-btn" },
                                                onclick: move |_| state.my_mood.set(slug.to_owned()),
                                                "{label}"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 3. Morning Briefing Card (Instant dismiss without modal warning)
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

                // RIGHT COLUMN: Apple Photos-Style Unified Memories Gallery (Filter Pills: Semua | Instant | Chat)
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    div { class: "panel-card",
                        div { style: "display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;",
                            div { style: "display:flex;align-items:baseline;gap:8px;",
                                h2 { style: "font-size:16px;font-weight:600;", "Galeri Kenangan" }
                                span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                                    "{total_photos} foto"
                                }
                            }
                            div { style: "display:flex;gap:6px;",
                                for (flt, lbl) in [
                                    (MemoryFilter::All, "Semua"),
                                    (MemoryFilter::Instant, "Instant"),
                                    (MemoryFilter::Chat, "Chat"),
                                ] {
                                    button {
                                        class: if memory_filter() == flt { "sp-pill active" } else { "sp-pill" },
                                        onclick: move |_| memory_filter.set(flt),
                                        "{lbl}"
                                    }
                                }
                            }
                        }

                        if total_photos == 0 {
                            span { style: "font-size:13px;color:var(--muted-ink);padding:20px 0;",
                                "Belum ada foto kenangan atau Instant tersimpan."
                            }
                        } else {
                            div { class: "kita-memory-grid",
                                if memory_filter() == MemoryFilter::All || memory_filter() == MemoryFilter::Instant {
                                    for ch in instant_with_photos.iter().take(12) {
                                        {
                                            let url = ch.signed_photo_url.clone().unwrap_or_default();
                                            let cap = ch.diary_text.clone().unwrap_or_else(|| format!("Instant {}", ch.profile.as_str()));
                                            let sub = format!("{} · {}", ch.profile.as_str(), ch.log_date);
                                            let lb_data = MemoryLightboxData {
                                                url: url.clone(),
                                                caption: cap.clone(),
                                                subtitle: sub,
                                                badge: "Instant",
                                            };
                                            rsx! {
                                                button {
                                                    key: "inst-{ch.id}",
                                                    class: "kita-memory-tile",
                                                    onclick: move |_| lightbox.set(Some(lb_data.clone())),
                                                    div { class: "kita-memory-img-wrap",
                                                        img { src: "{url}", loading: "lazy" }
                                                        span { class: "kita-tile-badge", "Instant" }
                                                    }
                                                    div { class: "kita-tile-meta",
                                                        span { class: "truncate", style: "font-size:12px;font-weight:500;", "{cap}" }
                                                        span { class: "truncate tnum", style: "font-size:11px;color:var(--muted-ink);",
                                                            "{ch.profile.as_str()} · {ch.log_date}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                if memory_filter() == MemoryFilter::All || memory_filter() == MemoryFilter::Chat {
                                    for mem in memories.iter().take(18) {
                                        {
                                            let url = mem.signed_photo_url.clone().unwrap_or_default();
                                            let date_short = mem.created_at.get(..10).unwrap_or("").to_owned();
                                            let cap = if mem.caption.is_empty() {
                                                "Kenangan Berdua".to_owned()
                                            } else {
                                                mem.caption.clone()
                                            };
                                            let sub = format!("Disimpan oleh {} · {date_short}", mem.saved_by);
                                            let lb_data = MemoryLightboxData {
                                                url: url.clone(),
                                                caption: cap.clone(),
                                                subtitle: sub,
                                                badge: "Chat",
                                            };
                                            rsx! {
                                                button {
                                                    key: "mem-{mem.id}",
                                                    class: "kita-memory-tile",
                                                    onclick: move |_| lightbox.set(Some(lb_data.clone())),
                                                    div { class: "kita-memory-img-wrap",
                                                        if !url.is_empty() {
                                                            img { src: "{url}", loading: "lazy" }
                                                        }
                                                    }
                                                    div { class: "kita-tile-meta",
                                                        span { class: "truncate", style: "font-size:12px;font-weight:500;", "{cap}" }
                                                        span { class: "truncate tnum", style: "font-size:11px;color:var(--muted-ink);",
                                                            "{mem.saved_by} · {date_short}"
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

        if let Some(lb) = &lightbox() {
            div {
                class: "modal-backdrop",
                onclick: move |_| lightbox.set(None),
                div {
                    class: "modal-sheet",
                    style: "max-width:680px;padding:20px;display:flex;flex-direction:column;gap:14px;",
                    onclick: move |ev| ev.stop_propagation(),
                    if !lb.url.is_empty() {
                        img {
                            src: "{lb.url}",
                            style: "width:100%;max-height:520px;object-fit:contain;border-radius:12px;background:#000;",
                        }
                    }
                    div { style: "display:flex;justify-content:space-between;align-items:center;gap:12px;",
                        div { style: "min-width:0;",
                            div { style: "display:flex;align-items:center;gap:8px;",
                                span { class: "cw-badge", "{lb.badge}" }
                                span { class: "truncate", style: "font-weight:600;font-size:15px;", "{lb.caption}" }
                            }
                            div { class: "tnum", style: "font-size:12px;color:var(--muted-ink);margin-top:3px;",
                                "{lb.subtitle}"
                            }
                        }
                        button {
                            class: "btn-secondary",
                            onclick: move |_| lightbox.set(None),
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
        div { class: "mac-page-scroll stage-fade",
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
    let palette = prefs.theme.resolve();
    let cfg = (state.config)();
    let profile = (state.profile)();
    let available = (state.available_update)();
    let upd_pct = (state.update_progress)();
    let upd_status = (state.update_status)();
    let cloud_synced = (state.theme_cloud_synced)();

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
    let dim_pct = (f64::from(prefs.theme.wallpaper_dimming) / 72.0 * 100.0).clamp(0.0, 100.0);

    let wp_bg = prefs.theme.chat_wallpaper_css();
    let wp_is_doodle = prefs.theme.chat_wallpaper == "softDoodle";
    let wp_dim_alpha = if prefs.theme.chat_wallpaper == "none" {
        0.0
    } else {
        f64::from(prefs.theme.wallpaper_dimming) / 100.0
    };
    let wp_dim_color = if palette.is_light {
        format!(
            "rgba(255,255,255,{:.2})",
            (0.45 - wp_dim_alpha * 0.55).clamp(0.0, 0.55)
        )
    } else {
        format!("rgba(0,0,0,{wp_dim_alpha:.2})")
    };

    let active_accent_hex = palette.accent.hex_string();
    let active_primary_hex = palette.canvas.hex_string();
    let profile_label = profile.map(|p| p.as_str()).unwrap_or("Akun");

    rsx! {
        div { class: "mac-page-scroll stage-fade",
            div { class: "mac-page-header",
                div { style: "display:flex;flex-direction:column;gap:4px;",
                    h1 { class: "mac-page-title", "Pengaturan" }
                    span { style: "font-size:12px;color:var(--secondary-ink);",
                        "Tema, wallpaper chat, dan preferensi tersimpan khusus per akun {profile_label}."
                    }
                }
                span { class: "presence-pill",
                    SvgIcon {
                        path: ICON_CLOUD_CHECK,
                        size: 13,
                        color: if cloud_synced { "var(--sem-success)".to_owned() } else { "var(--secondary-ink)".to_owned() },
                    }
                    span {
                        if cloud_synced {
                            "Tersimpan di Cloud · {profile_label}"
                        } else {
                            "Akun {profile_label} · v{cfg.app_version}"
                        }
                    }
                }
            }

            div { class: "split-workspace",
                // LEFT: 1:1 iOS Color Studio (Live Preview + 6 Presets + Custom Accent & Canvas + Chat Wallpaper Studio)
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    div { class: "panel-card",
                        div { style: "display:flex;align-items:center;gap:8px;",
                            SvgIcon { path: ICON_PALETTE, size: 16 }
                            h2 { style: "font-size:16px;font-weight:600;", "Studio Warna & Tampilan" }
                        }

                        // Live Interactive Chat Bubble Preview (mirrors iOS ColorStudioSheetView)
                        div {
                            class: "studio-chat-preview",
                            style: if wp_is_doodle {
                                format!("background-color:var(--canvas);background-image:{wp_bg};background-size:22px 22px;")
                            } else {
                                format!("background:{wp_bg};")
                            },
                            div {
                                style: "position:absolute;inset:0;background:{wp_dim_color};pointer-events:none;",
                            }
                            div { style: "position:relative;z-index:1;display:flex;flex-direction:column;gap:8px;",
                                div {
                                    style: "align-self:flex-start;max-width:78%;padding:8px 12px;border-radius:14px;border-bottom-left-radius:4px;background:var(--incoming-bubble);color:var(--incoming-ink);border:1px solid var(--separator);font-size:12px;",
                                    "Tema barunya nyaman banget dilihat"
                                }
                                div {
                                    style: "align-self:flex-end;max-width:78%;padding:8px 12px;border-radius:14px;border-bottom-right-radius:4px;background:var(--accent);color:var(--accent-ink);font-size:12px;font-weight:500;",
                                    "Tersimpan otomatis khusus akun {profile_label}"
                                }
                            }
                        }

                        // 6 Curated iOS Presets
                        div { style: "display:flex;flex-direction:column;gap:8px;",
                            span { style: "font-size:12px;font-weight:500;color:var(--secondary-ink);",
                                "Preset Resmi iPhone"
                            }
                            div { style: "display:grid;grid-template-columns:1fr 1fr;gap:8px;",
                                for preset in CURATED_PRESETS {
                                    {
                                        let is_active = prefs.theme.preset_id == preset.id
                                            && prefs.theme.custom_primary_hex.is_none()
                                            && prefs.theme.custom_accent_hex.is_none();
                                        rsx! {
                                            button {
                                                key: "{preset.id}",
                                                class: if is_active { "studio-preset-btn active" } else { "studio-preset-btn" },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.theme.preset_id = preset.id.to_owned();
                                                    next.theme.theme_mode = if preset.primary.relative_luminance() >= 0.34 {
                                                        "light".to_owned()
                                                    } else {
                                                        "dark".to_owned()
                                                    };
                                                    next.theme.custom_primary_hex = None;
                                                    next.theme.custom_accent_hex = None;
                                                    next.theme.custom_secondary_hex = None;
                                                    state.save_prefs(next);
                                                },
                                                span {
                                                    class: "studio-dual-dot",
                                                    style: "background:{preset.primary.hex_string()};",
                                                    span {
                                                        class: "studio-dual-inner",
                                                        style: "background:{preset.accent.hex_string()};",
                                                    }
                                                }
                                                span { class: "truncate", style: "font-size:13px;font-weight:500;", "{preset.name}" }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Custom Accent Color Swatches (1:1 iOS `accentSwatches`)
                        div { style: "display:flex;flex-direction:column;gap:8px;",
                            span { style: "font-size:12px;font-weight:500;color:var(--secondary-ink);",
                                "Warna Aksen"
                            }
                            div { class: "studio-swatch-row",
                                for (name, color) in ACCENT_SWATCHES {
                                    {
                                        let hex = color.hex_string();
                                        let is_sel = active_accent_hex.eq_ignore_ascii_case(&hex);
                                        rsx! {
                                            button {
                                                key: "acc-{name}",
                                                class: if is_sel { "studio-swatch active" } else { "studio-swatch" },
                                                style: "background:{hex};",
                                                title: "{name}",
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.theme.custom_accent_hex = Some(hex.clone());
                                                    state.save_prefs(next);
                                                },
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Custom Canvas Swatches (1:1 iOS `primarySwatches`)
                        div { style: "display:flex;flex-direction:column;gap:8px;",
                            span { style: "font-size:12px;font-weight:500;color:var(--secondary-ink);",
                                "Warna Kanvas"
                            }
                            div { class: "studio-swatch-row",
                                for (name, color) in PRIMARY_SWATCHES {
                                    {
                                        let hex = color.hex_string();
                                        let is_sel = active_primary_hex.eq_ignore_ascii_case(&hex);
                                        rsx! {
                                            button {
                                                key: "pri-{name}",
                                                class: if is_sel { "studio-swatch active" } else { "studio-swatch" },
                                                style: "background:{hex};",
                                                title: "{name}",
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.theme.custom_primary_hex = Some(hex.clone());
                                                    next.theme.theme_mode = if color.relative_luminance() >= 0.34 {
                                                        "light".to_owned()
                                                    } else {
                                                        "dark".to_owned()
                                                    };
                                                    state.save_prefs(next);
                                                },
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // RIGHT: Chat Wallpaper Studio + Cinema Subtitle Studio + Auto-Update + Account
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    // Chat Wallpaper Studio (1:1 iOS `ChatWallpaperPreset`)
                    div { class: "panel-card",
                        div { style: "display:flex;align-items:center;gap:8px;",
                            SvgIcon { path: ICON_WALLPAPER, size: 16 }
                            h2 { style: "font-size:16px;font-weight:600;", "Wallpaper Ruang Chat" }
                        }

                        div { class: "studio-wp-grid",
                            for wp in CHAT_WALLPAPERS {
                                {
                                    let is_sel = prefs.theme.chat_wallpaper == wp.id;
                                    let mut preview_theme = prefs.theme.clone();
                                    preview_theme.chat_wallpaper = wp.id.to_owned();
                                    let bg_css = preview_theme.chat_wallpaper_css();
                                    let is_dot = wp.id == "softDoodle";
                                    rsx! {
                                        button {
                                            key: "wp-{wp.id}",
                                            class: if is_sel { "studio-wp-tile active" } else { "studio-wp-tile" },
                                            onclick: move |_| {
                                                let mut next = (state.prefs)();
                                                next.theme.chat_wallpaper = wp.id.to_owned();
                                                state.save_prefs(next);
                                            },
                                            div {
                                                class: "studio-wp-swatch",
                                                style: if is_dot {
                                                    format!("background-color:var(--canvas);background-image:{bg_css};background-size:14px 14px;")
                                                } else {
                                                    format!("background:{bg_css};")
                                                },
                                            }
                                            span { class: "truncate", style: "font-size:11px;font-weight:500;", "{wp.label}" }
                                        }
                                    }
                                }
                            }
                        }

                        if prefs.theme.chat_wallpaper != "none" {
                            div { class: "mac-inset-list",
                                div { class: "mac-list-row", style: "flex-direction:column;align-items:stretch;gap:8px;",
                                    div { style: "display:flex;justify-content:space-between;font-size:13px;",
                                        span { "Redup latar wallpaper" }
                                        span { class: "tnum", style: "color:var(--secondary-ink);", "{prefs.theme.wallpaper_dimming}%" }
                                    }
                                    input {
                                        class: "range-slider",
                                        style: "background:linear-gradient(90deg, var(--accent) {dim_pct:.1}%, color-mix(in srgb, var(--ink) 16%, transparent) {dim_pct:.1}%);",
                                        r#type: "range",
                                        min: "0",
                                        max: "72",
                                        value: "{prefs.theme.wallpaper_dimming}",
                                        oninput: move |ev| {
                                            if let Ok(v) = ev.value().parse::<u8>() {
                                                let mut next = (state.prefs)();
                                                next.theme.wallpaper_dimming = v;
                                                state.save_prefs(next);
                                            }
                                        },
                                    }
                                }
                            }
                        }
                    }

                    // Cinema Subtitle Studio
                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Subtitle Cinema" }
                        div { class: "mac-inset-list",
                            div { class: "mac-list-row", style: "flex-direction:column;align-items:stretch;gap:8px;",
                                div { style: "display:flex;justify-content:space-between;font-size:13px;",
                                    span { "Ukuran teks" }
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
                                    span { "Opasitas latar" }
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

                    // Auto-Update & Connected Account
                    div { class: "panel-card",
                        h3 { style: "font-size:16px;font-weight:600;", "Pembaruan & Akun" }
                        div { class: "mac-inset-list",
                            div { class: "mac-list-row",
                                span { style: "font-size:13px;color:var(--secondary-ink);", "Versi terpasang" }
                                span { class: "tnum", style: "font-size:13px;font-weight:500;", "v{cfg.app_version}" }
                            }
                            div { class: "mac-list-row",
                                span { style: "font-size:13px;color:var(--secondary-ink);", "Status rilis" }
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

                        if let Some(p) = profile {
                            div { style: "height:1px;background:var(--separator);" }
                            div { style: "display:flex;align-items:center;justify-content:space-between;gap:12px;",
                                div { style: "display:flex;align-items:center;gap:12px;min-width:0;",
                                    img {
                                        src: state.chibi_url(p, &(state.my_mood)()),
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

fn compute_together_elapsed(anniv_ymd: &str, now_utc_secs: i64) -> (i64, i64, i64, i64) {
    let start_secs = chrono::NaiveDate::parse_from_str(anniv_ymd, "%Y-%m-%d")
        .ok()
        .and_then(|d| d.and_hms_opt(0, 0, 0))
        .map(|ndt| ndt.and_utc().timestamp() - 7 * 3600) // Asia/Jakarta WIB UTC+7
        .unwrap_or(now_utc_secs);
    let diff = (now_utc_secs - start_secs).max(0);
    let days = diff / 86_400;
    let hours = (diff % 86_400) / 3_600;
    let mins = (diff % 3_600) / 60;
    let secs = diff % 60;
    (days, hours, mins, secs)
}

fn format_indonesian_date(ymd: &str) -> String {
    let Ok(d) = chrono::NaiveDate::parse_from_str(ymd, "%Y-%m-%d") else {
        return ymd.to_owned();
    };
    let months = [
        "Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des",
    ];
    let m = months
        .get(chrono::Datelike::month0(&d) as usize)
        .copied()
        .unwrap_or("Jan");
    format!(
        "{} {m} {}",
        chrono::Datelike::day(&d),
        chrono::Datelike::year(&d)
    )
}
