//! Borderless Apple Editorial Workspaces for Kita (Us), Agenda, and macOS Glass Settings Sheet:
//! Zero nested card boxes — quiet hairline sections, live ticking Anniversary Counter,
//! 2.5D Chibi & Triple-Wave Liquid Heart, Apple Photos Gallery, Per-Account Color & Wallpaper Studio,
//! Exact Netflix Subtitle Appearance Studio, Default Video Quality, and SHA-256 Auto-Update.

use crate::icons::{
    ICON_CALENDAR, ICON_CLOSE, ICON_PLUS, ICON_ROTATE_CCW, ICON_STETHOSCOPE, ICON_TRASH,
    InteractiveLiquidHeartSvg, StreakFlameSvg, SvgIcon,
};
use crate::state::{AppState, mood_to_slug};
use dioxus::prelude::*;
use savero_core::models::{CoupleProfile, WishlistPlace};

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

    let fill_my_heart = move |_| {
        heart_pulse.set(heart_pulse().wrapping_add(1));
        let next = (my_heart_pct + 20.0).min(100.0);
        let today = AppState::jakarta_today_ymd();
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
                if supa.upsert_heart_progress(me, &today, next).await.is_ok() {
                    let (today_res, hist_res) = tokio::join!(
                        supa.load_heart_progress(&today),
                        supa.load_daily_heart_history(400),
                    );
                    if let Ok(rows) = today_res {
                        state.heart_progress.set(rows);
                    }
                    if let Ok(hist) = hist_res {
                        state.daily_heart_history.set(hist);
                    }
                }
            });
        }
    };

    let reset_my_heart = move |_| {
        heart_pulse.set(heart_pulse().wrapping_add(1));
        let today = AppState::jakarta_today_ymd();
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
                if supa.upsert_heart_progress(me, &today, 0.0).await.is_ok()
                    && let Ok(hist) = supa.load_daily_heart_history(400).await
                {
                    state.daily_heart_history.set(hist);
                }
            });
        }
    };

    let streak = state.couple_streak();
    let streak_cls = if streak.is_dead {
        "streak-chip streak-chip-btn is-dead tnum"
    } else {
        "streak-chip streak-chip-btn tnum"
    };
    let streak_style = if streak.is_dead {
        String::new()
    } else {
        format!(
            "color:{};background:color-mix(in srgb, {} 15%, transparent);",
            streak.tier.text_color, streak.tier.text_color
        )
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
                button {
                    class: "{streak_cls}",
                    style: "{streak_style}",
                    title: "Lihat detail streak berdua",
                    onclick: move |_| state.streak_modal_open.set(true),
                    StreakFlameSvg { size: 14 }
                    if streak.days > 0 {
                        "{streak.days} hari berturut — {streak.tier.name}"
                    } else {
                        "0 hari (Belum menyala)"
                    }
                }
            }

            div { class: "split-workspace",
                // LEFT: Editorial Borderless Sections
                div { style: "display:flex;flex-direction:column;gap:28px;min-width:0;",
                    div { class: "editorial-block",
                        div { style: "display:flex;align-items:baseline;justify-content:space-between;gap:8px;",
                            span { style: "font-size:13px;font-weight:500;color:var(--secondary-ink);",
                                "Waktu Bersama"
                            }
                            span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                                "{format_indonesian_date(&anniv_str)}"
                            }
                        }

                        TogetherElapsedClock { anniv_str: anniv_str.clone() }
                    }

                    div { class: "editorial-block",
                        div { class: "kita-chibi-stage",
                            div { class: "kita-chibi-col",
                                img {
                                    class: "kita-chibi-img partner",
                                    src: state.chibi_url(partner, partner_mood),
                                    decoding: "async",
                                }
                                span { class: "truncate tnum", style: "font-size:12px;font-weight:500;text-align:center;",
                                    "{partner.as_str()} {partner_heart_pct:.0}%"
                                }
                            }

                            button {
                                class: "kita-heart-btn",
                                title: if my_heart_pct >= 100.0 { "Hati hari ini penuh" } else { "Klik untuk isi hati +20%" },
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
                                    decoding: "async",
                                }
                                span { class: "truncate tnum", style: "font-size:12px;font-weight:500;text-align:center;",
                                    "{me.as_str()} {my_heart_pct:.0}%"
                                }
                            }
                        }

                        div { style: "display:flex;align-items:center;justify-content:center;gap:8px;font-size:12px;color:var(--secondary-ink);",
                            span {
                                if my_heart_pct >= 100.0 {
                                    "Hati hari ini penuh, tersinkron dengan iPhone"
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

                    if !briefing_dismissed {
                        if let Some(br) = &briefing {
                            div { class: "editorial-block anim-enter",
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

                // RIGHT: Borderless Apple Photos-Style Gallery
                div { style: "display:flex;flex-direction:column;gap:20px;min-width:0;",
                    div { class: "editorial-block",
                        div { style: "display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;",
                            div { style: "display:flex;align-items:baseline;gap:8px;",
                                h2 { style: "font-size:16px;font-weight:600;", "Galeri Kenangan" }
                                span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                                    "{total_photos} foto"
                                }
                            }
                            div { class: "sp-pill-group",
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
                                            let sub = format!("{} — {}", ch.profile.as_str(), ch.log_date);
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
                                                        img { src: "{url}", loading: "lazy", decoding: "async" }
                                                        span { class: "kita-tile-badge", "Instant" }
                                                    }
                                                    div { class: "kita-tile-meta",
                                                        span { class: "truncate", style: "font-size:12px;font-weight:500;", "{cap}" }
                                                        span { class: "truncate tnum", style: "font-size:11px;color:var(--muted-ink);",
                                                            "{ch.profile.as_str()} — {ch.log_date}"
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
                                            let sub = format!("Disimpan oleh {} ({date_short})", mem.saved_by);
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
                                                            img { src: "{url}", loading: "lazy", decoding: "async" }
                                                        }
                                                    }
                                                    div { class: "kita-tile-meta",
                                                        span { class: "truncate", style: "font-size:12px;font-weight:500;", "{cap}" }
                                                        span { class: "truncate tnum", style: "font-size:11px;color:var(--muted-ink);",
                                                            "{mem.saved_by} ({date_short})"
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
                    class: "modal-sheet anim-modal",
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

/// Isolated 1-second anniversary elapsed clock leaf so Memories gallery & Chibi heart never re-render per second.
#[component]
fn TogetherElapsedClock(anniv_str: String) -> Element {
    let mut now_secs = use_signal(|| chrono::Utc::now().timestamp());

    use_effect(move || {
        spawn(async move {
            loop {
                tokio::time::sleep(std::time::Duration::from_secs(1)).await;
                now_secs.set(chrono::Utc::now().timestamp());
            }
        });
    });

    let (days, hours, mins, secs) = compute_together_elapsed(&anniv_str, now_secs());

    rsx! {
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
                    "{shifts.len()} shift, {wishlist.len()} wishlist"
                }
            }

            div { class: "split-workspace",
                div { style: "display:flex;flex-direction:column;gap:28px;min-width:0;",
                    div { class: "editorial-block",
                        div { style: "display:flex;align-items:center;justify-content:space-between;gap:10px;",
                            div { style: "display:flex;align-items:center;gap:8px;min-width:0;",
                                SvgIcon { path: ICON_STETHOSCOPE, size: 16 }
                                div { style: "min-width:0;",
                                    h2 { style: "font-size:16px;font-weight:600;", "Jadwal Shift Soffie" }
                                    if let Some(rot) = shifts.iter().find_map(|s| s.rotation_label.as_deref()).filter(|r| !r.is_empty()) {
                                        div { class: "truncate", style: "font-size:12px;color:var(--muted-ink);", "{rot}" }
                                    }
                                }
                            }
                            if !shifts.is_empty() {
                                button {
                                    class: "btn-secondary",
                                    style: "height:28px;padding:0 10px;font-size:12px;flex-shrink:0;",
                                    onclick: move |_| state.shift_modal_open.set(true),
                                    SvgIcon { path: ICON_CALENDAR, size: 13 }
                                    "Lihat Semua"
                                }
                            }
                        }
                        if shifts.is_empty() {
                            span { style: "font-size:13px;color:var(--muted-ink);line-height:1.5;",
                                "Belum ada shift Soffie tercatat. Kirim foto/PDF/teks jadwal ke Mimo di chat untuk ekstrak otomatis."
                            }
                        } else {
                            div { class: "mac-inset-list", style: "max-height:380px;overflow-y:auto;",
                                for sh in shifts.iter().take(18) {
                                    {
                                        let sh_id = sh.id.clone();
                                        let sh_col = sh.color_hex();
                                        let date_lbl = sh.formatted_date_id();
                                        let badge = sh.short_badge();
                                        rsx! {
                                            div {
                                                key: "sh-{sh.id}",
                                                class: "mac-list-row",
                                                div { style: "display:flex;align-items:center;gap:10px;min-width:0;flex:1;",
                                                    span {
                                                        class: "shift-dot",
                                                        style: "background:{sh_col};",
                                                    }
                                                    div { style: "min-width:0;",
                                                        div { style: "display:flex;align-items:center;gap:8px;flex-wrap:wrap;",
                                                            span { class: "tnum", style: "font-size:13px;font-weight:600;", "{date_lbl}" }
                                                            span {
                                                                class: "shift-pill",
                                                                style: "color:{sh_col};background:color-mix(in srgb, {sh_col} 14%, transparent);border-color:color-mix(in srgb, {sh_col} 28%, transparent);",
                                                                "{badge}"
                                                            }
                                                        }
                                                        if let Some(note) = &sh.notes {
                                                            if !note.trim().is_empty() {
                                                                div { class: "truncate", style: "font-size:11.5px;color:var(--secondary-ink);margin-top:2px;",
                                                                    "{note}"
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                div { style: "display:flex;align-items:center;gap:8px;flex-shrink:0;",
                                                    if let Some(st) = &sh.start_time {
                                                        span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                                                            "{st}–{sh.end_time.as_deref().unwrap_or(\"\")}"
                                                        }
                                                    }
                                                    button {
                                                        class: "icon-btn",
                                                        style: "width:26px;height:26px;color:var(--muted-ink);",
                                                        title: "Hapus shift ini",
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
                    }

                    div { class: "editorial-block",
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

                div { style: "display:flex;flex-direction:column;gap:28px;min-width:0;",
                    if let Some(latest) = cycles.first() {
                        div { class: "editorial-block",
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

                    div { class: "editorial-block",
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
                                            "{w.area} — {w.budget_estimate}"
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

fn compute_together_elapsed(anniv_ymd: &str, now_ts: i64) -> (i64, i64, i64, i64) {
    let naive_date = chrono::NaiveDate::parse_from_str(anniv_ymd, "%Y-%m-%d")
        .unwrap_or_else(|_| chrono::NaiveDate::from_ymd_opt(2026, 8, 26).unwrap_or_default());
    let start_ts = naive_date
        .and_hms_opt(0, 0, 0)
        .map(|dt| dt.and_utc().timestamp() - 7 * 3600)
        .unwrap_or(now_ts);
    let diff = (now_ts - start_ts).abs();
    let days = diff / 86_400;
    let hours = (diff % 86_400) / 3600;
    let mins = (diff % 3600) / 60;
    let secs = diff % 60;
    (days, hours, mins, secs)
}

fn format_indonesian_date(ymd: &str) -> String {
    let months = [
        "Januari",
        "Februari",
        "Maret",
        "April",
        "Mei",
        "Juni",
        "Juli",
        "Agustus",
        "September",
        "Oktober",
        "November",
        "Desember",
    ];
    let parts: Vec<&str> = ymd.split('-').collect();
    if parts.len() == 3
        && let (Ok(y), Ok(m), Ok(d)) = (
            parts[0].parse::<i32>(),
            parts[1].parse::<usize>(),
            parts[2].parse::<u32>(),
        )
        && (1..=12).contains(&m)
    {
        return format!("Sejak {d} {} {y}", months[m - 1]);
    }
    format!("Sejak {ymd}")
}
