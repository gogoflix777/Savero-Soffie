//! WhatsApp / Apple Messages macOS 2-Pane Split Chat (Partner + Mimo AI + /nonton + /bioskop + LiveKit Call).

use crate::icons::{
    ICON_CINEMA, ICON_CLOSE, ICON_HEART, ICON_PHONE, ICON_REPLY, ICON_SEARCH, ICON_SEND,
    ICON_SLASH, ICON_TRASH, ICON_VIDEO, StreakFlameSvg, SvgIcon,
};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_core::models::{
    ChatMessageRecord, ChatRichCard, ChatThreadKind, CinemaCatalogItem, CinemaMediaType,
    CinemaPlaybackItem, DesktopTab,
};
use std::collections::HashMap;

#[component]
pub fn ChatWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut inbox_filter = use_signal(String::new);
    let mut draft = use_signal(String::new);
    let mut sending = use_signal(|| false);
    let mut slash_open = use_signal(|| false);
    let mut nonton_query = use_signal(String::new);
    let mut nonton_results = use_signal(Vec::<CinemaCatalogItem>::new);
    let mut confirm_clear = use_signal(|| false);

    let active_thread = (state.active_thread)();
    let profile = (state.profile)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let partner_msgs = (state.partner_messages)();
    let mimo_msgs = (state.mimo_messages)();
    let reply_target = (state.reply_target)();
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

    let messages: Vec<ChatMessageRecord> = match active_thread {
        ChatThreadKind::Partner => partner_msgs.clone(),
        ChatThreadKind::Mimo => mimo_msgs.clone(),
    };

    let partner_last = partner_msgs
        .last()
        .map(|m| m.body.as_str())
        .unwrap_or("Mulai obrolan berdua");
    let mimo_last = mimo_msgs
        .last()
        .map(|m| m.body.as_str())
        .unwrap_or("Tanya kafe, jadwal bioskop, atau agenda");

    let filter_low = inbox_filter().trim().to_ascii_lowercase();
    let show_partner = filter_low.is_empty()
        || partner.as_str().to_ascii_lowercase().contains(&filter_low)
        || partner_last.to_ascii_lowercase().contains(&filter_low);
    let show_mimo = filter_low.is_empty()
        || "mimo".contains(&filter_low)
        || mimo_last.to_ascii_lowercase().contains(&filter_low);

    let streak_days = (state.daily_checkins)().len().max(1);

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

    let mut share_nonton_item = move |item: CinemaCatalogItem| {
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let tid = (state.active_thread)().db_thread_id(me);
        let subtitle = format!(
            "{} · {} · {:.1}",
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
            action_target: Some(format!("cinema_share|{}", item.tmdb_id)),
            action_url: None,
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
        div { class: "wa-layout stage-fade",
            // LEFT PANE: macOS Messages / WhatsApp Conversation List
            aside { class: "wa-inbox",
                div { class: "wa-inbox-header",
                    div { class: "wa-inbox-title-row wa-inbox-expanded-only",
                        h1 { class: "wa-inbox-title", "Pesan" }
                        div { style: "display:flex;gap:4px;",
                            button {
                                class: "icon-btn",
                                title: "Telepon suara",
                                onclick: move |_| start_call(false),
                                SvgIcon { path: ICON_PHONE, size: 16 }
                            }
                            button {
                                class: "icon-btn",
                                title: "Video call",
                                onclick: move |_| start_call(true),
                                SvgIcon { path: ICON_VIDEO, size: 16 }
                            }
                        }
                    }

                    div { class: "search-box wa-inbox-expanded-only",
                        SvgIcon { path: ICON_SEARCH, size: 14 }
                        input {
                            placeholder: "Cari percakapan",
                            value: "{inbox_filter}",
                            oninput: move |ev| inbox_filter.set(ev.value()),
                        }
                    }
                }

                div { class: "wa-thread-list",
                    if show_partner {
                        button {
                            class: if active_thread == ChatThreadKind::Partner { "wa-thread-row active" } else { "wa-thread-row" },
                            title: "{partner.as_str()}",
                            onclick: move |_| {
                                state.active_thread.set(ChatThreadKind::Partner);
                                if let Some(supa) = (state.supabase)() {
                                    let tid = ChatThreadKind::Partner.db_thread_id(me);
                                    spawn(async move {
                                        let _ = supa.mark_incoming_read(tid, me).await;
                                    });
                                }
                            },
                            div { class: "wa-avatar-wrap",
                                img {
                                    class: "wa-avatar",
                                    src: state.chibi_url(partner, "bahagia"),
                                }
                            }
                            div { class: "wa-thread-meta wa-inbox-expanded-only",
                                div { class: "wa-thread-top",
                                    span { class: "wa-thread-name",
                                        span { class: "truncate", "{partner.as_str()}" }
                                        span { class: "streak-chip tnum",
                                            StreakFlameSvg { size: 12 }
                                            "{streak_days}"
                                        }
                                    }
                                    span { class: "wa-thread-time tnum",
                                        "{partner_msgs.last().map(|m| short_time(&m.created_at)).unwrap_or_default()}"
                                    }
                                }
                                span { class: "wa-thread-preview", "{partner_last}" }
                            }
                        }
                    }

                    if show_mimo {
                        button {
                            class: if active_thread == ChatThreadKind::Mimo { "wa-thread-row active" } else { "wa-thread-row" },
                            title: "Mimo",
                            onclick: move |_| state.active_thread.set(ChatThreadKind::Mimo),
                            div { class: "wa-mimo-avatar",
                                span { class: "wa-mimo-eye" }
                                span { class: "wa-mimo-eye" }
                            }
                            div { class: "wa-thread-meta wa-inbox-expanded-only",
                                div { class: "wa-thread-top",
                                    span { class: "wa-thread-name", "Mimo" }
                                    span { class: "wa-thread-time tnum",
                                        "{mimo_msgs.last().map(|m| short_time(&m.created_at)).unwrap_or_default()}"
                                    }
                                }
                                span { class: "wa-thread-preview",
                                    if mimo_busy { "Mimo sedang mengetik..." } else { "{mimo_last}" }
                                }
                            }
                        }
                    }
                }
            }

            // RIGHT PANE: Calm Chat Canvas with Live Per-Account iOS Wallpaper
            section {
                class: "wa-room",
                style: if wp_is_doodle {
                    format!("background-color:var(--canvas);background-image:{wp_bg};background-size:28px 28px;")
                } else if wp_active {
                    format!("background:{wp_bg};")
                } else {
                    "background:var(--canvas);".to_owned()
                },
                if wp_active {
                    div {
                        style: "position:absolute;inset:0;background:{wp_dim_css};pointer-events:none;z-index:0;",
                    }
                }
                header { class: if wp_active { "wa-room-header glass-overlay" } else { "wa-room-header" },
                    div { class: "wa-room-peer",
                        if active_thread == ChatThreadKind::Partner {
                            img {
                                class: "wa-avatar",
                                style: "width:36px;height:36px;",
                                src: state.chibi_url(partner, "bahagia"),
                            }
                            div { style: "display:flex;flex-direction:column;min-width:0;",
                                span { class: "truncate", style: "font-weight:600;font-size:14px;", "{partner.as_str()}" }
                                span { class: "truncate", style: "font-size:12px;color:var(--secondary-ink);",
                                    "{partner.role_subtitle()}"
                                }
                            }
                        } else {
                            div { class: "wa-mimo-avatar", style: "width:36px;height:36px;border-radius:10px;",
                                span { class: "wa-mimo-eye" }
                                span { class: "wa-mimo-eye" }
                            }
                            div { style: "display:flex;flex-direction:column;min-width:0;",
                                span { class: "truncate", style: "font-weight:600;font-size:14px;", "Mimo" }
                                span { class: "truncate", style: "font-size:12px;color:var(--secondary-ink);",
                                    "Asisten pasangan · Google Search & jadwal"
                                }
                            }
                        }
                    }

                    div { class: "wa-room-actions",
                        if active_thread == ChatThreadKind::Partner {
                            button {
                                class: "icon-btn",
                                title: "Telepon suara",
                                onclick: move |_| start_call(false),
                                SvgIcon { path: ICON_PHONE, size: 16 }
                            }
                            button {
                                class: "icon-btn",
                                title: "Video call",
                                onclick: move |_| start_call(true),
                                SvgIcon { path: ICON_VIDEO, size: 16 }
                            }
                        }
                        button {
                            class: "icon-btn",
                            title: "Bersihkan riwayat chat untuk saya",
                            onclick: move |_| confirm_clear.set(true),
                            SvgIcon { path: ICON_TRASH, size: 15 }
                        }
                    }
                }

                // Messages Timeline
                div { class: if wp_active { "wa-timeline transparent-bg" } else { "wa-timeline" },
                    if messages.is_empty() {
                        div {
                            style: "margin:auto;text-align:center;color:var(--muted-ink);font-size:13px;max-width:340px;",
                            "Belum ada pesan di ruang ini. Ketik pesan atau gunakan /nonton dan /bioskop."
                        }
                    }

                    for msg in messages.iter() {
                        {
                            let is_mine = msg.sender_role.eq_ignore_ascii_case(me.as_str());
                            let msg_for_reply = msg.clone();
                            let msg_id_react = msg.id.clone();
                            let existing_reacts = msg.reactions.clone().unwrap_or_default();
                            rsx! {
                                div {
                                    key: "{msg.id}",
                                    class: if is_mine { "wa-msg-row mine" } else { "wa-msg-row theirs" },
                                    div { class: "wa-bubble",
                                        if let Some(rp_body) = &msg.reply_preview_body {
                                            div { class: "wa-reply-quote",
                                                div { style: "font-weight:600;font-size:11px;",
                                                    "{msg.reply_preview_sender.as_deref().unwrap_or(\"Balasan\")}"
                                                }
                                                div { class: "clamp-2", "{rp_body}" }
                                            }
                                        }

                                        if let Some(img_url) = msg.signed_thumb_url.as_ref().or(msg.signed_attachment_url.as_ref()) {
                                            if msg.attachment_mime.as_deref().unwrap_or("").starts_with("image/") {
                                                img {
                                                    src: "{img_url}",
                                                    style: "max-width:min(280px,100%);max-height:260px;border-radius:10px;margin-bottom:6px;object-fit:cover;",
                                                }
                                            }
                                        }

                                        span { class: "selectable", "{msg.body}" }

                                        if let Some(card) = &msg.card_json {
                                            div { class: "wa-rich-card",
                                                div { style: "display:flex;justify-content:space-between;gap:8px;font-size:11px;color:var(--muted-ink);",
                                                    span { class: "truncate", "{card.kicker_left}" }
                                                    if let Some(kr) = &card.kicker_right {
                                                        span { style: "flex-shrink:0;", "{kr}" }
                                                    }
                                                }
                                                div { class: "clamp-2", style: "font-weight:600;font-size:14px;", "{card.title}" }
                                                if !card.subtitle.is_empty() {
                                                    div { class: "clamp-2", style: "font-size:12px;color:var(--secondary-ink);", "{card.subtitle}" }
                                                }
                                                if let Some(lbl) = &card.action_label {
                                                    {
                                                        let card_title = card.title.clone();
                                                        let card_target = card.action_target.clone();
                                                        let card_sub = card.subtitle.clone();
                                                        rsx! {
                                                            button {
                                                                class: "btn-secondary",
                                                                style: "height:30px;font-size:12px;margin-top:4px;width:100%;",
                                                                onclick: move |_| {
                                                                    if let Some(ref tgt) = card_target
                                                                        && let Some(rest) = tgt.strip_prefix("cinema_share|")
                                                                    {
                                                                        let parts: Vec<&str> = rest.split('|').collect();
                                                                        let (mt, tid) = if parts.len() >= 2 {
                                                                            (
                                                                                CinemaMediaType::from_db(parts[0]),
                                                                                parts[1].parse::<i64>().ok(),
                                                                            )
                                                                        } else {
                                                                            let inferred = if card_sub.contains("Serial") || card_title.contains("S1:") {
                                                                                CinemaMediaType::Tv
                                                                            } else {
                                                                                CinemaMediaType::Movie
                                                                            };
                                                                            (inferred, parts.first().and_then(|s| s.parse::<i64>().ok()))
                                                                        };
                                                                        let pb = CinemaPlaybackItem {
                                                                            media_type: mt,
                                                                            tmdb_id: tid,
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
                                                                        };
                                                                        state.open_cinema_player(pb, true);
                                                                    }
                                                                    state.active_tab.set(DesktopTab::Cinema);
                                                                },
                                                                "{lbl}"
                                                            }
                                                        }
                                                    }
                                                }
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

                                    div { style: "display:flex;align-items:center;gap:6px;",
                                        span { class: "wa-msg-meta tnum",
                                            "{short_time(&msg.created_at)}"
                                            if is_mine && msg.read_at.is_some() {
                                                " · Dibaca"
                                            }
                                        }
                                        div { class: "wa-msg-actions",
                                            button {
                                                class: "icon-btn",
                                                style: "width:24px;height:24px;",
                                                title: "Balas",
                                                onclick: move |_| state.reply_target.set(Some(msg_for_reply.clone())),
                                                SvgIcon { path: ICON_REPLY, size: 13 }
                                            }
                                            button {
                                                class: "icon-btn",
                                                style: "width:24px;height:24px;",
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
                                                SvgIcon { path: ICON_HEART, size: 13 }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if mimo_busy {
                        div { class: "wa-msg-row theirs",
                            div { class: "wa-bubble", style: "display:flex;align-items:center;gap:10px;",
                                div { class: "spinner" }
                                span { "Mimo sedang mencari jawaban..." }
                            }
                        }
                    }
                }

                // Composer + Floating /nonton & /bioskop Liquid Glass Popover
                div { class: if wp_active { "wa-composer-wrap glass-overlay" } else { "wa-composer-wrap" },
                    if slash_open() {
                        div { class: "wa-slash-popup",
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
                                        placeholder: "Cari film, series, atau anime",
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
                                    style: "height:36px;font-size:12px;",
                                    onclick: move |_| {
                                        slash_open.set(false);
                                        draft.set("/bioskop Semarang hari ini".to_owned());
                                    },
                                    "/bioskop"
                                }
                            }

                            if nonton_query().trim().is_empty() && !(state.continue_watching)().is_empty() {
                                div { style: "font-size:11px;color:var(--muted-ink);margin-bottom:6px;padding:0 6px;",
                                    "Lanjutkan Menonton"
                                }
                                div { style: "display:flex;flex-direction:column;gap:2px;max-height:190px;overflow-y:auto;",
                                    for cw in (state.continue_watching)().into_iter().take(5) {
                                        button {
                                            class: "mac-nav-item",
                                            style: "height:42px;justify-content:space-between;",
                                            onclick: move |_| {
                                                slash_open.set(false);
                                                state.open_cinema_player(cw.to_playback_item(), true);
                                                state.active_tab.set(DesktopTab::Cinema);
                                            },
                                            span { class: "truncate", style: "font-weight:500;", "{cw.title}" }
                                            span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);flex-shrink:0;",
                                                "{cw.profile} · S{cw.season}E{cw.episode}"
                                            }
                                        }
                                    }
                                }
                            } else {
                                div { style: "display:flex;flex-direction:column;gap:2px;max-height:220px;overflow-y:auto;",
                                    for item in nonton_results().into_iter().take(8) {
                                        button {
                                            class: "mac-nav-item",
                                            style: "height:48px;justify-content:space-between;",
                                            onclick: move |_| share_nonton_item(item.clone()),
                                            div { style: "display:flex;align-items:center;gap:10px;min-width:0;flex:1;",
                                                if let Some(p) = item.poster_url() {
                                                    img {
                                                        src: "{p}",
                                                        style: "width:28px;height:40px;border-radius:4px;object-fit:cover;flex-shrink:0;",
                                                    }
                                                }
                                                span { class: "truncate", "{item.title}" }
                                            }
                                            span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);flex-shrink:0;",
                                                "{item.media_type.label()} · {item.vote_average:.1}"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if let Some(rp) = &reply_target {
                        div {
                            style: "display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px 12px;margin-bottom:8px;border-radius:10px;background:var(--surface);border:1px solid var(--separator);font-size:12px;",
                            div { class: "truncate",
                                span { style: "font-weight:600;color:var(--accent);", "Membalas {rp.sender_role}: " }
                                span { style: "color:var(--secondary-ink);", "{rp.body}" }
                            }
                            button {
                                class: "icon-btn",
                                style: "width:24px;height:24px;",
                                onclick: move |_| state.reply_target.set(None),
                                SvgIcon { path: ICON_CLOSE, size: 13 }
                            }
                        }
                    }

                    div { class: "wa-composer",
                        button {
                            class: if slash_open() { "icon-btn active" } else { "icon-btn" },
                            title: "Perintah /nonton & /bioskop",
                            onclick: move |_| slash_open.set(!slash_open()),
                            SvgIcon { path: ICON_SLASH, size: 16 }
                        }
                        textarea {
                            rows: "1",
                            placeholder: if active_thread == ChatThreadKind::Partner {
                                "Ketik pesan, /nonton, atau @mimo"
                            } else {
                                "Tanya Mimo (kafe, promo, jadwal, /bioskop)"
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
                            SvgIcon { path: ICON_SEND, size: 15 }
                        }
                    }
                }
            }
        }

        if confirm_clear() {
            div { class: "modal-backdrop",
                div { class: "modal-sheet", style: "max-width:400px;padding:24px;display:flex;flex-direction:column;gap:14px;",
                    h3 { style: "font-size:17px;font-weight:600;", "Bersihkan riwayat chat?" }
                    p { style: "font-size:13px;color:var(--secondary-ink);line-height:1.5;",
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
                                    let msgs_to_clear = messages.clone();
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
