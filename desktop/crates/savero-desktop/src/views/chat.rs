//! Companion Slide-Over Chat Drawer (Soffie & Mimo AI) — accessible on every tab with ZERO page jitter!
//! Floating macOS glass panel (`396px <-> 680px` Focus Mode), automatic scroll-to-latest + jump-to-latest pill,
//! real Supabase-synced couple streak chip -> StreakInfoModal, and full iOS-parity Rich Cards
//! (Shift Soffie timetable, Bioskop Semarang showtimes + modal, Morning Briefing, Cinema Share, Watch Together,
//! Place/Hotel/Wishlist/Route) with zero broken `<img>` tags and zero nested box clutter.

use crate::icons::{
    ICON_ARROW_DOWN, ICON_BED, ICON_CALENDAR, ICON_CHEVRON_RIGHT, ICON_CINEMA, ICON_CLOSE,
    ICON_COFFEE, ICON_COMPRESS, ICON_EDIT, ICON_EXPAND, ICON_EXTERNAL, ICON_HEART, ICON_MAP_PIN,
    ICON_PHONE, ICON_PLAY, ICON_REPLY, ICON_SEARCH, ICON_SEND, ICON_SLASH, ICON_STETHOSCOPE,
    ICON_SUN, ICON_TAG, ICON_TICKET, ICON_TRASH, ICON_USERS, ICON_VIDEO, StreakFlameSvg, SvgIcon,
};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_core::models::{
    ChatMessageRecord, ChatRichCard, ChatThreadKind, CinemaCatalogItem, CinemaMediaType,
    CinemaPlaybackItem, CoupleProfile, DesktopTab, shift_color_hex,
};
use std::collections::{HashMap, HashSet};

#[component]
pub fn ChatCompanionDrawer(#[props(default = true)] is_open: bool) -> Element {
    let mut state = use_context::<AppState>();
    let mut confirm_clear = use_signal(|| false);
    let expanded_bioskop_cards = use_signal(HashSet::<String>::new);
    let mut show_jump_latest = use_signal(|| false);

    let active_thread = (state.active_thread)();
    let expanded = (state.chat_drawer_expanded)();
    let profile = (state.profile)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let mimo_busy = (state.mimo_busy)();

    let wp_bg = prefs.theme.chat_wallpaper_css();
    let wp_active = prefs.theme.chat_wallpaper != "none";
    let wp_is_doodle = prefs.theme.chat_wallpaper == "softDoodle";
    let wp_dim_alpha = if !wp_active {
        0.0
    } else {
        f64::from(prefs.theme.wallpaper_dimming) / 100.0
    };
    let wp_dim_css = if palette.is_light {
        format!(
            "rgba(255,255,255,{:.2})",
            (0.45 - wp_dim_alpha * 0.55).clamp(0.0, 0.55)
        )
    } else {
        format!("rgba(0,0,0,{wp_dim_alpha:.2})")
    };

    let Some(me) = profile else {
        return rsx! { div {} };
    };
    let partner = me.partner();

    // Zero-copy read of ONLY the active thread (never deep-clones messages on keystrokes!)
    let messages = match active_thread {
        ChatThreadKind::Partner => state.partner_messages.read(),
        ChatThreadKind::Mimo => state.mimo_messages.read(),
    };
    let msg_len = messages.len();
    let last_msg_id = messages.last().map(|m| m.id.clone()).unwrap_or_default();

    // Auto-scroll to latest message whenever drawer opens, thread switches, or new messages arrive!
    use_effect(use_reactive!(|(
        is_open,
        active_thread,
        msg_len,
        last_msg_id,
        mimo_busy,
    )| {
        let _ = (active_thread, msg_len, &last_msg_id, mimo_busy);
        if !is_open {
            return;
        }
        show_jump_latest.set(false);
        let _ = document::eval(
            r#"
                (function() {
                  var snap = function() {
                    var el = document.getElementById('savero-chat-timeline');
                    if (el) el.scrollTop = el.scrollHeight;
                  };
                  requestAnimationFrame(function() {
                    snap();
                    requestAnimationFrame(snap);
                  });
                  setTimeout(snap, 120);
                  setTimeout(snap, 320);
                })();
                "#,
        );
    }));

    // Real Supabase-synced streak (exact parity with iOS CoupleHubStore & Web coupleDaily.ts!)
    let streak = state.couple_streak();
    let streak_chip_cls = if streak.is_dead {
        "streak-chip streak-chip-btn is-dead tnum"
    } else {
        "streak-chip streak-chip-btn tnum"
    };
    let streak_chip_style = if streak.is_dead {
        String::new()
    } else {
        format!(
            "color:{};background:color-mix(in srgb, {} 16%, transparent);",
            streak.tier.text_color, streak.tier.text_color
        )
    };

    let start_call = move |is_video: bool| {
        let Some(supa) = (state.supabase)() else {
            return;
        };
        spawn(async move {
            match supa.create_call_session(me, is_video).await {
                Ok(sess) => {
                    state.active_call.set(Some(sess));
                    state.call_overlay_open.set(true);
                }
                Err(e) => state.show_toast(format!("Gagal memulai panggilan: {e}")),
            }
        });
    };

    let drawer_cls = match (is_open, expanded) {
        (true, true) => "chat-drawer is-open expanded",
        (true, false) => "chat-drawer is-open",
        (false, true) => "chat-drawer expanded",
        (false, false) => "chat-drawer",
    };

    let jump_to_latest = move |_| {
        show_jump_latest.set(false);
        let _ = document::eval(
            "var el = document.getElementById('savero-chat-timeline'); if (el) el.scrollTo({ top: el.scrollHeight, behavior: 'smooth' });",
        );
    };

    rsx! {
        aside {
            class: "{drawer_cls}",
            style: if wp_is_doodle {
                format!("background-color:var(--canvas);background-image:{wp_bg};background-size:28px 28px;")
            } else if wp_active {
                format!("background:{wp_bg};")
            } else {
                String::new()
            },
            if wp_active {
                div {
                    style: "position:absolute;inset:0;background:{wp_dim_css};pointer-events:none;z-index:0;",
                }
            }

            // Refined Apple-Style Floating Header: Avatar + Real Synced Streak + Restrained Actions + Sliding Segmented Control
            header { class: "chat-drawer-head",
                div { class: "chat-drawer-toprow",
                    div { style: "display:flex;align-items:center;gap:10px;min-width:0;",
                        if active_thread == ChatThreadKind::Partner {
                            div { class: "wa-avatar-wrap",
                                img {
                                    class: "wa-avatar",
                                    style: "width:34px;height:34px;",
                                    src: state.chibi_url(partner, "bahagia"),
                                }
                                span { class: "wa-avatar-status" }
                            }
                            div { style: "display:flex;flex-direction:column;gap:1px;min-width:0;",
                                div { style: "display:flex;align-items:center;gap:6px;",
                                    span { class: "truncate", style: "font-weight:600;font-size:14px;letter-spacing:-0.01em;", "{partner.as_str()}" }
                                    button {
                                        class: "{streak_chip_cls}",
                                        style: "{streak_chip_style}",
                                        title: "Lihat detail streak berdua ({streak.days} hari)",
                                        onclick: move |_| state.streak_modal_open.set(true),
                                        StreakFlameSvg { size: 11 }
                                        "{streak.days}"
                                    }
                                }
                                span { class: "truncate", style: "font-size:11.5px;color:var(--secondary-ink);",
                                    "{partner.role_subtitle()}"
                                }
                            }
                        } else {
                            div { class: "wa-mimo-avatar", style: "width:34px;height:34px;border-radius:11px;",
                                span { class: "wa-mimo-eye" }
                                span { class: "wa-mimo-eye" }
                            }
                            div { style: "display:flex;flex-direction:column;gap:1px;min-width:0;",
                                span { class: "truncate", style: "font-weight:600;font-size:14px;letter-spacing:-0.01em;", "Mimo" }
                                span { class: "truncate", style: "font-size:11.5px;color:var(--secondary-ink);",
                                    "Asisten pasangan, jadwal & bioskop"
                                }
                            }
                        }
                    }

                    div { class: "chat-head-actions",
                        if active_thread == ChatThreadKind::Partner {
                            button {
                                class: "icon-btn",
                                title: "Telepon suara",
                                onclick: move |_| start_call(false),
                                SvgIcon { path: ICON_PHONE, size: 15 }
                            }
                            button {
                                class: "icon-btn",
                                title: "Video call",
                                onclick: move |_| start_call(true),
                                SvgIcon { path: ICON_VIDEO, size: 15 }
                            }
                        }
                        button {
                            class: "icon-btn",
                            title: "Bersihkan riwayat chat",
                            onclick: move |_| confirm_clear.set(true),
                            SvgIcon { path: ICON_TRASH, size: 14 }
                        }
                        button {
                            class: "icon-btn",
                            title: if expanded { "Ringkas laci" } else { "Perluas fokus chat" },
                            onclick: move |_| state.chat_drawer_expanded.set(!expanded),
                            SvgIcon { path: if expanded { ICON_COMPRESS } else { ICON_EXPAND }, size: 14 }
                        }
                        button {
                            class: "icon-btn",
                            title: "Tutup Pesan",
                            onclick: move |_| state.chat_drawer_open.set(false),
                            SvgIcon { path: ICON_CLOSE, size: 15 }
                        }
                    }
                }

                // Springy Overshoot Sliding Segmented Control: [Soffie | Mimo AI]
                div { class: "segmented-control",
                    button {
                        class: if active_thread == ChatThreadKind::Partner { "segmented-btn active" } else { "segmented-btn" },
                        onclick: move |_| {
                            state.active_thread.set(ChatThreadKind::Partner);
                            if let Some(supa) = (state.supabase)() {
                                let tid = ChatThreadKind::Partner.db_thread_id(me);
                                spawn(async move {
                                    let _ = supa.mark_incoming_read(tid, me).await;
                                });
                            }
                        },
                        "{partner.as_str()}"
                    }
                    button {
                        class: if active_thread == ChatThreadKind::Mimo { "segmented-btn active" } else { "segmented-btn" },
                        onclick: move |_| state.active_thread.set(ChatThreadKind::Mimo),
                        "Mimo AI"
                    }
                }
            }

            // Messages Timeline (Auto-Latest + Smooth Scroll Detection)
            div { class: "wa-timeline-wrap",
                div {
                    id: "savero-chat-timeline",
                    class: "wa-timeline transparent-bg",
                    onscroll: move |_| {
                        spawn(async move {
                            let mut eval = document::eval(
                                "var el = document.getElementById('savero-chat-timeline'); dioxus.send(el ? (el.scrollHeight - el.scrollTop - el.clientHeight) : 0);"
                            );
                            if let Ok(dist) = eval.recv::<f64>().await {
                                let away = dist > 180.0;
                                if away != *show_jump_latest.peek() {
                                    show_jump_latest.set(away);
                                }
                            }
                        });
                    },
                    if messages.is_empty() {
                        div { class: "wa-empty-state",
                            span { style: "font-size:13px;font-weight:500;color:var(--secondary-ink);",
                                "Belum ada pesan di sini"
                            }
                            span { style: "font-size:12px;color:var(--muted-ink);line-height:1.5;",
                                "Mulai obrolan, bagikan film lewat /nonton, atau cek jadwal lewat /bioskop."
                            }
                        }
                    }

                    for (idx, msg) in messages.iter().enumerate() {
                        {
                            let is_mine = msg.sender_role.eq_ignore_ascii_case(me.as_str());
                            let is_mimo = msg.sender_role.eq_ignore_ascii_case("Mimo");
                            let prev_same = idx > 0
                                && messages[idx - 1]
                                    .sender_role
                                    .eq_ignore_ascii_case(&msg.sender_role);
                            let next_same = idx + 1 < messages.len()
                                && messages[idx + 1]
                                    .sender_role
                                    .eq_ignore_ascii_case(&msg.sender_role);

                            let msg_for_reply = msg.clone();
                            let msg_id_react = msg.id.clone();
                            let existing_reacts = msg.reactions.clone().unwrap_or_default();

                            // Exact iOS parity: standalone watch_together / cinema_share cards skip the redundant text bubble!
                            let is_standalone_card = msg.card_json.as_ref().is_some_and(|c| {
                                matches!(c.kind.as_str(), "cinema_share" | "watch_together")
                            });
                            let clean_body = format_clean_message_body(&msg.body, msg.card_json.as_ref());
                            let has_attachment_img = msg
                                .signed_thumb_url
                                .as_ref()
                                .or(msg.signed_attachment_url.as_ref())
                                .is_some()
                                && msg
                                    .attachment_mime
                                    .as_deref()
                                    .unwrap_or("")
                                    .starts_with("image/");
                            let show_text_bubble = !is_standalone_card
                                && (!clean_body.is_empty()
                                    || msg.reply_preview_body.is_some()
                                    || has_attachment_img);

                            let row_cls = format!(
                                "wa-msg-row {} {} {}",
                                if is_mine { "mine" } else { "theirs" },
                                if prev_same { "group-cont" } else { "group-start" },
                                if next_same { "group-mid" } else { "group-end" }
                            );

                            rsx! {
                                div {
                                    key: "{msg.id}",
                                    class: "{row_cls}",

                                    if is_mimo && active_thread == ChatThreadKind::Partner && !prev_same {
                                        span { class: "wa-sender-tag", "Mimo" }
                                    }

                                    if show_text_bubble {
                                        div { class: "wa-bubble",
                                            if let Some(rp_body) = &msg.reply_preview_body {
                                                div { class: "wa-reply-quote",
                                                    div { class: "wa-reply-sender",
                                                        "{msg.reply_preview_sender.as_deref().unwrap_or(\"Balasan\")}"
                                                    }
                                                    div { class: "clamp-2 wa-reply-text", "{rp_body}" }
                                                }
                                            }

                                            if has_attachment_img {
                                                if let Some(img_url) = msg.signed_thumb_url.as_ref().or(msg.signed_attachment_url.as_ref()) {
                                                    img {
                                                        src: "{img_url}",
                                                        loading: "lazy",
                                                        decoding: "async",
                                                        class: "wa-photo-img",
                                                    }
                                                }
                                            }

                                            if !clean_body.is_empty() {
                                                span { class: "selectable wa-bubble-text", "{clean_body}" }
                                            }
                                        }
                                    }

                                    // Rich Card rendered cleanly as a sibling BELOW the text bubble (exact iOS layout — ZERO nested boxes!)
                                    if let Some(card) = &msg.card_json {
                                        if card.kind != "call_log" {
                                            ChatRichCardView {
                                                card: card.clone(),
                                                msg_id: msg.id.clone(),
                                                expanded_bioskop_cards,
                                            }
                                        }
                                    }

                                    if !existing_reacts.is_empty() {
                                        div { class: "wa-reactions",
                                            for (_, emoji) in existing_reacts.iter() {
                                                span { class: "wa-reaction-pill", "{emoji}" }
                                            }
                                        }
                                    }

                                    if !next_same || msg.card_json.is_some() {
                                        div { class: "wa-msg-foot",
                                            span { class: "wa-msg-meta tnum",
                                                "{short_time(&msg.created_at)}"
                                                if is_mine && msg.read_at.is_some() {
                                                    "  Dibaca"
                                                }
                                            }
                                            div { class: "wa-msg-actions",
                                                button {
                                                    class: "icon-btn",
                                                    style: "width:22px;height:22px;",
                                                    title: "Balas",
                                                    onclick: move |_| state.reply_target.set(Some(msg_for_reply.clone())),
                                                    SvgIcon { path: ICON_REPLY, size: 12 }
                                                }
                                                button {
                                                    class: "icon-btn",
                                                    style: "width:22px;height:22px;",
                                                    title: "Sukai",
                                                    onclick: move |_| {
                                                        let Some(supa) = (state.supabase)() else { return; };
                                                        let mut next: HashMap<String, String> = existing_reacts.clone();
                                                        next.insert(me.as_str().to_owned(), "♥".to_owned());
                                                        let mid = msg_id_react.clone();
                                                        spawn(async move {
                                                            let _ = supa.update_message_reactions(&mid, &next).await;
                                                            state.reload_chat(&supa, me).await;
                                                        });
                                                    },
                                                    SvgIcon { path: ICON_HEART, size: 12 }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if mimo_busy {
                        div { class: "wa-msg-row theirs group-start group-end",
                            div { class: "wa-bubble wa-typing-bubble",
                                div { class: "wa-typing-dots",
                                    span {}
                                    span {}
                                    span {}
                                }
                                span { style: "font-size:12.5px;color:var(--secondary-ink);", "Mimo sedang menyiapkan…" }
                            }
                        }
                    }
                }

                if show_jump_latest() {
                    button {
                        class: "wa-jump-latest anim-enter",
                        title: "Lompat ke pesan terbaru",
                        onclick: jump_to_latest,
                        SvgIcon { path: ICON_ARROW_DOWN, size: 13 }
                        span { "Pesan terbaru" }
                    }
                }
            }

            // Isolated Composer + /nonton & /bioskop Popover (typing NEVER re-renders chat messages!)
            ChatComposerDock { me, active_thread }
        }

        if confirm_clear() {
            div {
                class: "modal-backdrop",
                onclick: move |_| confirm_clear.set(false),
                div {
                    class: "modal-sheet anim-modal",
                    style: "max-width:380px;padding:22px;display:flex;flex-direction:column;gap:14px;",
                    onclick: move |ev| ev.stop_propagation(),
                    h3 { style: "font-size:16px;font-weight:600;", "Bersihkan riwayat chat?" }
                    p { style: "font-size:13px;color:var(--secondary-ink);line-height:1.5;margin:0;",
                        "Pesan di ruang ini disembunyikan untuk akun kamu saja dan tetap tersimpan di akun pasangan."
                    }
                    div { style: "display:flex;justify-content:flex-end;gap:8px;margin-top:4px;",
                        button {
                            class: "btn-secondary",
                            onclick: move |_| confirm_clear.set(false),
                            "Batal"
                        }
                        button {
                            class: "btn-primary",
                            style: "background:var(--sem-danger);color:#FFFFFF;",
                            onclick: move |_| {
                                confirm_clear.set(false);
                                if let Some(supa) = (state.supabase)() {
                                    let msgs_to_clear: Vec<ChatMessageRecord> = match active_thread {
                                        ChatThreadKind::Partner => state.partner_messages.peek().clone(),
                                        ChatThreadKind::Mimo => state.mimo_messages.peek().clone(),
                                    };
                                    spawn(async move {
                                        let _ = supa.clear_thread_for_me(&msgs_to_clear, me).await;
                                        state.reload_chat(&supa, me).await;
                                        state.show_toast("Riwayat chat dibersihkan");
                                    });
                                }
                            },
                            "Bersihkan"
                        }
                    }
                }
            }
        }
    }
}

/// Complete iOS-parity Rich Card dispatcher for Chat & Mimo:
/// Handles `schedule`/`shift`, `cinema` (Bioskop Semarang), `briefing`, `cinema_share`,
/// `watch_together`, `place`/`hotel`/`wishlist`/`route`, and generic cards cleanly without broken `<img>` tags.
#[component]
fn ChatRichCardView(
    card: ChatRichCard,
    msg_id: String,
    mut expanded_bioskop_cards: Signal<HashSet<String>>,
) -> Element {
    let mut state = use_context::<AppState>();
    let kind = card.kind.trim().to_ascii_lowercase();

    // 1. Shift Soffie / Schedule Timetable Card (exact parity with iOS `scheduleTimetableCardView`)
    if kind == "schedule" || kind == "shift" {
        let all_lines: Vec<String> = card
            .subtitle
            .lines()
            .map(|l| l.trim().to_owned())
            .filter(|l| !l.is_empty())
            .collect();
        let note_line = all_lines
            .iter()
            .find_map(|l| l.strip_prefix("NOTE|").map(|s| s.trim().to_owned()));
        let rows: Vec<(String, String)> = all_lines
            .iter()
            .filter(|l| !l.starts_with("NOTE|"))
            .map(|line| {
                if let Some((left, right)) = line.split_once('|') {
                    (left.trim().to_owned(), right.trim().to_owned())
                } else {
                    (String::new(), line.clone())
                }
            })
            .collect();
        let right_badge = card.kicker_right.clone().unwrap_or_default();
        let reminder_active = right_badge.contains("Pengingat") || right_badge.contains("Aktif");

        return rsx! {
            div { class: "wa-rich-card wa-shift-card",
                div { class: "wa-card-head",
                    div { class: "wa-card-topmeta",
                        div { style: "display:flex;align-items:center;gap:6px;min-width:0;",
                            span { style: "color:var(--accent);display:flex;",
                                SvgIcon { path: ICON_STETHOSCOPE, size: 13 }
                            }
                            span { class: "truncate", style: "font-size:11.5px;font-weight:600;color:var(--secondary-ink);",
                                if card.kicker_left.is_empty() { "Jadwal Shift Soffie" } else { "{card.kicker_left}" }
                            }
                        }
                        if !right_badge.is_empty() {
                            span {
                                class: if reminder_active { "wa-card-pill good" } else { "wa-card-pill" },
                                "{strip_leading_emoji(&right_badge)}"
                            }
                        }
                    }
                    div { class: "wa-card-title", "{card.title}" }
                    if let Some(note) = note_line {
                        if !note.is_empty() {
                            div { class: "wa-card-sub", "{note}" }
                        }
                    }
                }

                if !rows.is_empty() {
                    div { class: "wa-card-divider" }
                    div { class: "wa-shift-rows",
                        for (left_date, detail) in rows.iter().take(10) {
                            {
                                let col = shift_color_hex(detail);
                                rsx! {
                                    div { class: "wa-shift-row",
                                        if !left_date.is_empty() {
                                            span { class: "wa-shift-date tnum", style: "color:{col};", "{left_date}" }
                                        }
                                        span { class: "shift-dot", style: "background:{col};" }
                                        span { class: "wa-shift-detail", "{detail}" }
                                    }
                                }
                            }
                        }
                    }
                }

                div { class: "wa-card-divider" }
                div { class: "wa-card-dual-foot",
                    button {
                        class: "wa-card-foot-btn",
                        onclick: move |_| state.shift_modal_open.set(true),
                        SvgIcon { path: ICON_EDIT, size: 12 }
                        span { "Detail Shift" }
                    }
                    div { class: "wa-card-foot-sep" }
                    button {
                        class: "wa-card-foot-btn accent",
                        onclick: move |_| {
                            state.chat_drawer_open.set(false);
                            state.navigate_tab(DesktopTab::Agenda);
                        },
                        span { "Buka Agenda" }
                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 12 }
                    }
                }
            }
        };
    }

    // 2. Bioskop Semarang / TIX ID Card (exact parity with iOS `cinemaShowtimesCardView` — ZERO broken <img>!)
    if kind == "cinema" {
        let movies = card.resolved_cinema_movies();
        let is_expanded = expanded_bioskop_cards.read().contains(&msg_id);
        let visible_limit = 6usize;
        let visible_count = if is_expanded || movies.len() <= visible_limit {
            movies.len()
        } else {
            visible_limit
        };
        let hidden_count = movies.len().saturating_sub(visible_count);
        let tix_url = card
            .action_url
            .as_deref()
            .filter(|u| u.starts_with("https://") || u.starts_with("http://"))
            .unwrap_or("https://app.tix.id/home?city_id=973818514206887936")
            .to_owned();
        let action_lbl = card
            .action_label
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "Buka TIX ID Semarang".to_owned());
        let msg_id_toggle = msg_id.clone();

        return rsx! {
            div { class: "wa-rich-card wa-bioskop-card",
                div { class: "wa-card-head",
                    div { class: "wa-card-topmeta",
                        div { style: "display:flex;align-items:center;gap:6px;min-width:0;",
                            span { style: "color:var(--accent);display:flex;",
                                SvgIcon { path: ICON_TICKET, size: 13 }
                            }
                            span { class: "truncate", style: "font-size:11.5px;font-weight:600;color:var(--secondary-ink);",
                                if card.kicker_left.is_empty() { "Bioskop Semarang" } else { "{card.kicker_left}" }
                            }
                        }
                        if let Some(kr) = &card.kicker_right {
                            if !kr.is_empty() {
                                span { class: "wa-card-pill tnum", "{kr}" }
                            }
                        }
                    }
                    div { class: "wa-card-title", "{card.title}" }
                    if movies.is_empty() && !card.subtitle.is_empty() {
                        div { class: "wa-card-sub", "{card.subtitle}" }
                    }
                }

                if !movies.is_empty() {
                    div { class: "wa-card-divider" }
                    div { class: "wa-bioskop-list",
                        for mv in movies.iter().take(visible_count).cloned() {
                            {
                                let mv_click = mv.clone();
                                let poster_opt = mv
                                    .poster_url
                                    .as_deref()
                                    .filter(|u| ChatRichCard::is_image_url(u))
                                    .map(str::to_owned);
                                let meta_line = match (mv.age_rating.as_deref(), mv.price.as_deref()) {
                                    (Some(a), Some(p)) if !a.is_empty() && !p.is_empty() => Some(format!("{a}  {p}")),
                                    (Some(a), _) if !a.is_empty() => Some(a.to_owned()),
                                    (_, Some(p)) if !p.is_empty() => Some(p.to_owned()),
                                    _ => None,
                                };
                                rsx! {
                                    button {
                                        class: "wa-bioskop-row",
                                        onclick: move |_| state.bioskop_modal_movie.set(Some(mv_click.clone())),
                                        if let Some(p_url) = poster_opt {
                                            img { class: "wa-bioskop-thumb", src: "{p_url}", loading: "lazy", decoding: "async" }
                                        } else {
                                            div { class: "wa-bioskop-thumb placeholder",
                                                SvgIcon { path: ICON_CINEMA, size: 14 }
                                            }
                                        }
                                        div { class: "wa-bioskop-row-info",
                                            div { style: "display:flex;align-items:center;gap:6px;",
                                                span { class: "truncate", style: "font-size:13px;font-weight:600;color:var(--ink);", "{mv.title}" }
                                                if mv.in_watchlist {
                                                    span { class: "wa-watchlist-pill", "Watchlist" }
                                                }
                                            }
                                            if let Some(meta) = meta_line {
                                                span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);", "{meta}" }
                                            }
                                            if !mv.details.is_empty() {
                                                span { class: "clamp-2", style: "font-size:11.5px;color:var(--secondary-ink);line-height:1.35;", "{mv.details}" }
                                            }
                                        }
                                        span { style: "color:var(--muted-ink);flex-shrink:0;",
                                            SvgIcon { path: ICON_CHEVRON_RIGHT, size: 13 }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if hidden_count > 0 || (is_expanded && movies.len() > visible_limit) {
                        div { class: "wa-card-divider" }
                        button {
                            class: "wa-card-foot-btn",
                            onclick: move |_| {
                                let mut set = expanded_bioskop_cards.write();
                                if set.contains(&msg_id_toggle) {
                                    set.remove(&msg_id_toggle);
                                } else {
                                    set.insert(msg_id_toggle.clone());
                                }
                            },
                            if is_expanded {
                                "Tampilkan lebih ringkas"
                            } else {
                                "Lihat {hidden_count} film lainnya"
                            }
                        }
                    }
                }

                div { class: "wa-card-divider" }
                button {
                    class: "wa-card-foot-btn accent",
                    onclick: move |_| AppState::open_external_url(&tix_url),
                    SvgIcon { path: ICON_EXTERNAL, size: 13 }
                    span { "{action_lbl}" }
                }
            }
        };
    }

    // 3. Morning Briefing Card (parses CUACA|..., SHIFT|..., AGENDA|..., KAFE|..., PROMO|...)
    if kind == "briefing" {
        let rows: Vec<(String, String)> = card
            .subtitle
            .lines()
            .filter_map(|l| {
                let (k, v) = l.split_once('|')?;
                Some((k.trim().to_owned(), v.trim().to_owned()))
            })
            .collect();
        return rsx! {
            div { class: "wa-rich-card wa-briefing-card",
                div { class: "wa-card-head",
                    div { class: "wa-card-topmeta",
                        div { style: "display:flex;align-items:center;gap:6px;",
                            span { style: "color:#F59E0B;display:flex;",
                                SvgIcon { path: ICON_SUN, size: 13 }
                            }
                            span { style: "font-size:11.5px;font-weight:600;color:var(--secondary-ink);",
                                "Briefing Pagi"
                            }
                        }
                        if let Some(kr) = &card.kicker_right {
                            if !kr.is_empty() {
                                span { class: "wa-card-pill accent tnum", "{kr}" }
                            }
                        }
                    }
                    div { class: "wa-card-title", "{card.title}" }
                }
                if !rows.is_empty() {
                    div { class: "wa-card-divider" }
                    div { class: "wa-briefing-rows",
                        for (k, v) in rows {
                            {
                                let (ic, lbl) = match k.to_ascii_uppercase().as_str() {
                                    "CUACA" => (ICON_SUN, "Cuaca Hari Ini"),
                                    "SHIFT" => (ICON_STETHOSCOPE, "Shift Soffie"),
                                    "AGENDA" => (ICON_CALENDAR, "Agenda & Pengingat"),
                                    "KAFE" => (ICON_COFFEE, "Rekomendasi Kafe"),
                                    "PROMO" => (ICON_TAG, "Promo & Diskon"),
                                    _ => (ICON_CALENDAR, "Catatan Mimo"),
                                };
                                rsx! {
                                    div { class: "wa-briefing-row",
                                        span { class: "wa-briefing-ic",
                                            SvgIcon { path: ic, size: 13 }
                                        }
                                        div { style: "min-width:0;flex:1;",
                                            div { style: "font-size:10.5px;font-weight:600;color:var(--muted-ink);", "{lbl}" }
                                            div { style: "font-size:12.5px;color:var(--ink);line-height:1.4;", "{v}" }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        };
    }

    // 4. Cinema Share & Watch Together Media Cards (only uses VERIFIED image URLs!)
    if kind == "cinema_share" || kind == "watch_together" {
        let is_wt = kind == "watch_together";
        let bg_opt = card.resolved_media_image_url();
        let card_title = card.title.clone();
        let card_sub = card.subtitle.clone();
        let card_target = card.action_target.clone();
        let action_lbl = card.action_label.clone().unwrap_or_else(|| {
            if is_wt {
                "Gabung Nonton".to_owned()
            } else {
                "Tonton Sekarang".to_owned()
            }
        });
        let play_action = move |_| {
            if let Some(ref tgt) = card_target {
                if let Some(sess_id) = tgt.strip_prefix("watch_together|") {
                    state.join_watch_party_session_by_id(sess_id.to_owned());
                } else if let Some(rest) = tgt.strip_prefix("cinema_share|") {
                    let parts: Vec<&str> = rest.split('|').collect();
                    let (mt, tid) = if parts.len() >= 2 {
                        (
                            CinemaMediaType::from_db(parts[0]),
                            parts[1].parse::<i64>().ok(),
                        )
                    } else {
                        let inferred =
                            if card_sub.contains("Serial") || card_title.contains("S1:") {
                                CinemaMediaType::Tv
                            } else {
                                CinemaMediaType::Movie
                            };
                        (inferred, parts.first().and_then(|s| s.parse::<i64>().ok()))
                    };
                    if let Some(id_val) = tid {
                        state.open_cinema_player(
                            CinemaPlaybackItem {
                                media_type: mt,
                                tmdb_id: Some(id_val),
                                imdb_id: None,
                                mal_id: None,
                                title: card_title.clone(),
                                poster_path: None,
                                backdrop_path: None,
                                overview: None,
                                season: 1,
                                episode: 1,
                                total_seasons: None,
                                total_episodes: None,
                                anime_audio: None,
                                start_at_seconds: 0.0,
                            },
                            true,
                        );
                    }
                }
            }
            state.chat_drawer_open.set(false);
            state.active_tab.set(DesktopTab::Cinema);
        };

        return rsx! {
            div { class: "wa-cinema-share-card",
                if let Some(bg) = bg_opt {
                    img { class: "wa-share-backdrop", src: "{bg}", loading: "lazy", decoding: "async" }
                    div { class: "wa-share-scrim" }
                }
                div { class: "wa-share-body",
                    div { style: "display:flex;justify-content:space-between;align-items:center;gap:8px;font-size:11px;opacity:0.82;",
                        span { class: "truncate", style: "display:inline-flex;align-items:center;gap:5px;",
                            SvgIcon { path: if is_wt { ICON_USERS } else { ICON_CINEMA }, size: 12 }
                            if card.kicker_left.is_empty() {
                                if is_wt { "Nonton Bareng" } else { "Rekomendasi Sinema" }
                            } else {
                                "{card.kicker_left}"
                            }
                        }
                        if let Some(kr) = &card.kicker_right {
                            span { style: "flex-shrink:0;", "{kr}" }
                        }
                    }
                    div { class: "clamp-2", style: "font-weight:600;font-size:14px;line-height:1.25;", "{card.title}" }
                    if !card.subtitle.is_empty() {
                        div { class: "clamp-2", style: "font-size:12px;opacity:0.82;", "{card.subtitle}" }
                    }
                    button {
                        class: "wa-share-play-btn",
                        onclick: play_action,
                        SvgIcon { path: ICON_PLAY, size: 12, filled: true }
                        "{action_lbl}"
                    }
                }
            }
        };
    }

    // 5. Place / Hotel / Wishlist / Route / Generic Rich Card (ZERO broken <img>, real external/in-app action!)
    let cat_icon = match kind.as_str() {
        "hotel" => ICON_BED,
        "place" | "route" => ICON_MAP_PIN,
        "wishlist" => ICON_HEART,
        _ => ICON_CALENDAR,
    };
    let card_url = card.action_url.clone();
    let card_target = card.action_target.clone();
    let action_lbl = card.action_label.clone();

    rsx! {
        div { class: "wa-rich-card",
            div { class: "wa-card-head",
                div { class: "wa-card-topmeta",
                    div { style: "display:flex;align-items:center;gap:6px;min-width:0;",
                        span { style: "color:var(--accent);display:flex;",
                            SvgIcon { path: cat_icon, size: 13 }
                        }
                        span { class: "truncate", style: "font-size:11.5px;font-weight:600;color:var(--secondary-ink);",
                            "{card.kicker_left}"
                        }
                    }
                    if let Some(kr) = &card.kicker_right {
                        if !kr.is_empty() {
                            span { class: "wa-card-pill tnum", "{kr}" }
                        }
                    }
                }
                div { class: "wa-card-title", "{card.title}" }
                if !card.subtitle.is_empty() {
                    div { class: "wa-card-sub", "{card.subtitle}" }
                }
            }

            if let Some(lbl) = action_lbl {
                div { class: "wa-card-divider" }
                button {
                    class: "wa-card-foot-btn accent",
                    onclick: move |_| {
                        if let Some(ref u) = card_url
                            && (u.starts_with("https://") || u.starts_with("http://"))
                        {
                            AppState::open_external_url(u);
                            return;
                        }
                        if let Some(ref tgt) = card_target {
                            let low = tgt.to_ascii_lowercase();
                            if low.starts_with("agenda") || low == "wishlist" {
                                state.chat_drawer_open.set(false);
                                state.navigate_tab(DesktopTab::Agenda);
                            } else if low == "kita" {
                                state.chat_drawer_open.set(false);
                                state.navigate_tab(DesktopTab::Us);
                            } else if low.starts_with("cinema") {
                                state.chat_drawer_open.set(false);
                                state.navigate_tab(DesktopTab::Cinema);
                            }
                        }
                    },
                    if card_url.as_deref().is_some_and(|u| u.starts_with("http")) {
                        SvgIcon { path: ICON_EXTERNAL, size: 13 }
                    }
                    span { "{lbl}" }
                }
            }
        }
    }
}

/// Isolated chat composer & `/nonton` popover leaf so keystrokes never re-render the chat timeline.
#[component]
fn ChatComposerDock(me: CoupleProfile, active_thread: ChatThreadKind) -> Element {
    let mut state = use_context::<AppState>();
    let mut draft = use_signal(String::new);
    let mut sending = use_signal(|| false);
    let mut slash_open = use_signal(|| false);
    let mut nonton_query = use_signal(String::new);
    let mut nonton_results = use_signal(Vec::<CinemaCatalogItem>::new);
    let reply_target = (state.reply_target)();

    let mut do_send = move || {
        let text = draft().trim().to_owned();
        if text.is_empty() || sending() {
            return;
        }
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let thread = (state.active_thread)();
        let tid = thread.db_thread_id(me);
        let reply = (state.reply_target)();

        if let Some(q) = text.strip_prefix("/nonton") {
            let trimmed = q.trim().to_owned();
            slash_open.set(true);
            nonton_query.set(trimmed.clone());
            draft.set(String::new());
            if !trimmed.is_empty() {
                let tmdb = (state.tmdb)();
                spawn(async move {
                    if let Ok(found) = tmdb.search_multi(&trimmed).await {
                        nonton_results.set(found);
                    }
                });
            }
            return;
        }

        sending.set(true);
        draft.set(String::new());
        state.reply_target.set(None);

        let invoke_mimo = thread == ChatThreadKind::Mimo
            || text.to_ascii_lowercase().contains("@mimo")
            || text.starts_with("/bioskop");

        spawn(async move {
            match supa
                .send_chat_message(tid, me, &text, reply.as_ref(), None)
                .await
            {
                Ok(saved) => {
                    match thread {
                        ChatThreadKind::Partner => state.partner_messages.write().push(saved),
                        ChatThreadKind::Mimo => state.mimo_messages.write().push(saved),
                    }
                    if invoke_mimo {
                        state.mimo_busy.set(true);
                        let _ = supa.invoke_mimo_agent(&text, tid, me).await;
                        state.reload_chat(&supa, me).await;
                        state.mimo_busy.set(false);
                    }
                }
                Err(e) => state.show_toast(format!("Gagal kirim pesan: {e}")),
            }
            sending.set(false);
        });
    };

    let mut share_nonton_item = move |item: CinemaCatalogItem| {
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let tid = (state.active_thread)().db_thread_id(me);
        let subtitle = format!(
            "{} ({})  ★ {:.1}",
            item.media_type.label(),
            item.release_year
                .map(|y| y.to_string())
                .unwrap_or_else(|| "Baru".to_owned()),
            item.vote_average
        );
        let card = ChatRichCard {
            kind: "cinema_share".to_owned(),
            kicker_left: "Rekomendasi Sinema".to_owned(),
            kicker_right: Some(item.media_type.label().to_owned()),
            title: item.title.clone(),
            subtitle,
            action_label: Some("Tonton Sekarang".to_owned()),
            action_target: Some(format!(
                "cinema_share|{}|{}",
                item.media_type.as_str(),
                item.tmdb_id
            )),
            action_url: item.card_backdrop_url(),
            cinema_movies: None,
        };
        let body = format!("Bagikan tontonan: {}", item.title);
        let playback = item.to_playback_item();
        slash_open.set(false);
        spawn(async move {
            if let Ok(saved) = supa
                .send_chat_message(tid, me, &body, None, Some(&card))
                .await
            {
                match (state.active_thread)() {
                    ChatThreadKind::Partner => state.partner_messages.write().push(saved),
                    ChatThreadKind::Mimo => state.mimo_messages.write().push(saved),
                }
            }
            state.open_cinema_player(playback, true);
            state.active_tab.set(DesktopTab::Cinema);
        });
    };

    rsx! {
        div { class: "wa-composer-wrap",
            if slash_open() {
                div { class: "wa-slash-popup anim-modal",
                    div { style: "display:flex;align-items:center;justify-content:space-between;margin-bottom:10px;",
                        div { style: "display:flex;align-items:center;gap:8px;font-weight:600;font-size:13px;",
                            SvgIcon { path: ICON_CINEMA, size: 15 }
                            "Perintah Cepat"
                        }
                        button {
                            class: "icon-btn",
                            style: "width:26px;height:26px;",
                            onclick: move |_| slash_open.set(false),
                            SvgIcon { path: ICON_CLOSE, size: 14 }
                        }
                    }

                    div { style: "display:flex;gap:8px;margin-bottom:10px;",
                        div { class: "search-box", style: "flex:1;",
                            SvgIcon { path: ICON_SEARCH, size: 14 }
                            input {
                                placeholder: "Cari film, serial, anime",
                                value: "{nonton_query}",
                                oninput: move |ev| {
                                    let val = ev.value();
                                    nonton_query.set(val.clone());
                                    if val.trim().len() >= 2 {
                                        let tmdb = (state.tmdb)();
                                        spawn(async move {
                                            if let Ok(found) = tmdb.search_multi(&val).await {
                                                nonton_results.set(found);
                                            }
                                        });
                                    }
                                },
                            }
                        }
                        button {
                            class: "btn-secondary",
                            style: "height:34px;font-size:12px;",
                            onclick: move |_| {
                                slash_open.set(false);
                                draft.set("/bioskop Semarang hari ini".to_owned());
                            },
                            "/bioskop"
                        }
                    }

                    if nonton_query().trim().is_empty() && !state.continue_watching.read().is_empty() {
                        div { style: "font-size:11px;color:var(--muted-ink);margin-bottom:6px;padding:0 6px;",
                            "Lanjutkan Menonton"
                        }
                        div { style: "display:flex;flex-direction:column;gap:2px;max-height:180px;overflow-y:auto;",
                            for cw in state.continue_watching.read().iter().take(5).cloned() {
                                button {
                                    class: "mac-nav-item",
                                    style: "height:40px;justify-content:space-between;",
                                    onclick: move |_| {
                                        slash_open.set(false);
                                        state.open_cinema_player(cw.to_playback_item(), true);
                                        state.active_tab.set(DesktopTab::Cinema);
                                    },
                                    span { class: "truncate", style: "font-weight:500;", "{cw.title}" }
                                    span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);flex-shrink:0;",
                                        "{cw.profile}  S{cw.season} E{cw.episode}"
                                    }
                                }
                            }
                        }
                    } else {
                        div { style: "display:flex;flex-direction:column;gap:2px;max-height:200px;overflow-y:auto;",
                            for item in nonton_results().into_iter().take(8) {
                                button {
                                    class: "mac-nav-item",
                                    style: "height:44px;justify-content:space-between;",
                                    onclick: move |_| share_nonton_item(item.clone()),
                                    div { style: "display:flex;align-items:center;gap:10px;min-width:0;flex:1;",
                                        if let Some(p) = item.poster_url() {
                                            img {
                                                src: "{p}",
                                                loading: "lazy",
                                                decoding: "async",
                                                style: "width:26px;height:36px;border-radius:4px;object-fit:cover;flex-shrink:0;",
                                            }
                                        }
                                        span { class: "truncate", "{item.title}" }
                                    }
                                    span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);flex-shrink:0;",
                                        "{item.media_type.label()}  {item.vote_average:.1}"
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if let Some(rp) = &reply_target {
                div { class: "wa-reply-banner",
                    div { class: "truncate",
                        span { style: "font-weight:600;color:var(--accent);", "Membalas {rp.sender_role}: " }
                        span { style: "color:var(--secondary-ink);", "{rp.body}" }
                    }
                    button {
                        class: "icon-btn",
                        style: "width:22px;height:22px;",
                        onclick: move |_| state.reply_target.set(None),
                        SvgIcon { path: ICON_CLOSE, size: 12 }
                    }
                }
            }

            div { class: "wa-composer",
                button {
                    class: if slash_open() { "icon-btn active" } else { "icon-btn" },
                    title: "Perintah /nonton & /bioskop",
                    onclick: move |_| slash_open.set(!slash_open()),
                    SvgIcon { path: ICON_SLASH, size: 15 }
                }
                textarea {
                    rows: "1",
                    placeholder: if active_thread == ChatThreadKind::Partner {
                        "Ketik pesan, /nonton, @mimo"
                    } else {
                        "Tanya Mimo (shift, kafe, /bioskop)"
                    },
                    value: "{draft}",
                    oninput: move |ev| {
                        let v = ev.value();
                        if v == "/" {
                            slash_open.set(true);
                        }
                        draft.set(v);
                    },
                    onkeydown: move |ev| {
                        if ev.key() == Key::Enter && !ev.modifiers().shift() {
                            ev.prevent_default();
                            do_send();
                        }
                    },
                }
                button {
                    class: "wa-send-btn",
                    disabled: sending(),
                    title: "Kirim (Enter)",
                    onclick: move |_| do_send(),
                    SvgIcon { path: ICON_SEND, size: 14 }
                }
            }
        }
    }
}

/// Strips redundant raw URLs from Mimo's text when the attached Rich Card already renders a clean action button.
fn format_clean_message_body(raw: &str, card: Option<&ChatRichCard>) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let Some(card) = card else {
        return trimmed.to_owned();
    };
    let card_url = card.action_url.as_deref().map(str::trim).unwrap_or("");
    let cleaned_lines: Vec<String> = trimmed
        .lines()
        .map(|line| {
            let mut l = line.trim().to_owned();
            if !card_url.is_empty() && l.contains(card_url) {
                l = l.replace(card_url, "").trim().to_owned();
            }
            // Strip bare trailing `https://www.tix.id/...` or `https://app.tix.id/...` lines on cinema cards
            if card.kind.eq_ignore_ascii_case("cinema")
                && (l.starts_with("https://www.tix.id") || l.starts_with("https://app.tix.id"))
            {
                l.clear();
            }
            l
        })
        .filter(|l| !l.is_empty())
        .collect();
    cleaned_lines.join("\n")
}

fn strip_leading_emoji(raw: &str) -> String {
    raw.trim()
        .trim_start_matches(|c: char| !c.is_alphanumeric())
        .trim()
        .to_owned()
}

fn short_time(iso: &str) -> String {
    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(iso) {
        let wib = chrono::FixedOffset::east_opt(7 * 3600);
        if let Some(tz) = wib {
            return dt.with_timezone(&tz).format("%H:%M").to_string();
        }
        return dt.format("%H:%M").to_string();
    }
    String::new()
}
