use super::*;

/// Shared Right-Click / `⋯` Action Menu for ANY Live Chat message across Panel, Corner IG/TikTok, & Floating Top:
/// 1. Balas (@Tag)  2. Ikuti Scene (dynamic subtitle-anchored time)  3. Sematkan Momen (Pin)
/// 4. Kirim ke Komentar (independent copy)  5. Salin Teks  6. Hapus (independent)
#[component]
fn CinemaLiveChatContextMenu(
    target: CinemaDanmakuRow,
    x: f64,
    y: f64,
    on_close: EventHandler<()>,
) -> Element {
    let state = use_context::<AppState>();
    let sub_off = (state.cinema_sub_offset_sec)();
    let sub_scale = (state.cinema_sub_scale)();
    let eff_sec = target.effective_video_sec(sub_off, sub_scale);
    let ts_str = format_mm_ss(eff_sec);
    let sender_name = CoupleProfile::from_db(&target.profile)
        .map(CoupleProfile::as_str)
        .unwrap_or(target.profile.as_str())
        .to_owned();
    let dm_reply = target.clone();
    let dm_cm = target.clone();
    let dm_pin_id = target.id.clone();
    let dm_del_id = target.id.clone();
    let copy_text = target.body.clone();
    let ts_toast = ts_str.clone();
    let is_pinned = target.is_pinned;

    rsx! {
        div {
            class: "lc-ctx-backdrop",
            onclick: move |ev| {
                ev.stop_propagation();
                on_close.call(());
            },
            oncontextmenu: move |ev| {
                ev.prevent_default();
                ev.stop_propagation();
                on_close.call(());
            },
        }
        div {
            class: "lc-ctx-menu anim-modal",
            style: "left:min({x:.0}px, calc(100vw - 224px));top:min({y:.0}px, calc(100vh - 252px));",
            onclick: move |ev| ev.stop_propagation(),
            button {
                class: "lc-ctx-item",
                onclick: move |_| {
                    state.trigger_live_chat_compose(Some(dm_reply.clone()));
                    on_close.call(());
                },
                SvgIcon { path: ICON_REPLY, size: 13 }
                span { "Balas (@{sender_name})" }
            }
            button {
                class: "lc-ctx-item",
                onclick: move |_| {
                    state.cinema_seek(eff_sec);
                    state.show_toast(format!("Ikuti scene {ts_toast}"));
                    on_close.call(());
                },
                SvgIcon { path: ICON_CLOCK, size: 13 }
                span { class: "tnum", "Ikuti Scene ({ts_str})" }
            }
            button {
                class: if is_pinned { "lc-ctx-item active" } else { "lc-ctx-item" },
                onclick: move |_| {
                    state.toggle_cinema_danmaku_pin(dm_pin_id.clone());
                    on_close.call(());
                },
                SvgIcon { path: ICON_PIN, size: 13 }
                span { if is_pinned { "Lepas Sematan" } else { "Sematkan Momen" } }
            }
            button {
                class: "lc-ctx-item",
                onclick: move |_| {
                    state.send_danmaku_to_comments(dm_cm.clone());
                    on_close.call(());
                },
                SvgIcon { path: ICON_CHAT, size: 13 }
                span { "Kirim ke Komentar" }
            }
            button {
                class: "lc-ctx-item",
                onclick: move |_| {
                    if let Ok(json_txt) = serde_json::to_string(&copy_text) {
                        let _ = document::eval(&format!(
                            "navigator.clipboard && navigator.clipboard.writeText({json_txt});"
                        ));
                    }
                    state.show_toast("Teks live chat disalin");
                    on_close.call(());
                },
                SvgIcon { path: ICON_COPY, size: 13 }
                span { "Salin Teks" }
            }
            div { class: "lc-ctx-sep" }
            button {
                class: "lc-ctx-item danger",
                onclick: move |_| {
                    state.delete_cinema_danmaku_item(dm_del_id.clone());
                    on_close.call(());
                },
                SvgIcon { path: ICON_TRASH, size: 13 }
                span { "Hapus Live Chat" }
            }
        }
    }
}

/// Quick `C` Live Chat Composer — auto-focuses immediately on pressing `C` or clicking Reply in
/// Floating/Corner mode, sends & closes cleanly on `Enter` (no `Esc` needed!), cancels on `Esc` without leaving Fullscreen.
#[component]
pub(super) fn CinemaLiveChatQuickBar() -> Element {
    let mut state = use_context::<AppState>();
    let mut draft = use_signal(String::new);
    let mut also_to_comments = use_signal(|| false);
    let reply_target = (state.cinema_live_chat_reply_target)();
    let me_opt = (state.profile)();
    let color_seed = (state.cinema_live_chat_color_seed)();

    let mut submit_and_close = move || {
        let txt = draft().trim().to_owned();
        if txt.is_empty() {
            state.cinema_live_chat_quick_open.set(false);
            state.cinema_live_chat_reply_target.set(None);
            return;
        }
        let send_cm = also_to_comments();
        draft.set(String::new());
        state.send_cinema_danmaku_with_options(txt, send_cm);
        state.cinema_live_chat_quick_open.set(false);
        let _ = document::eval(
            "var r=document.getElementById('cw-watch-root');if(r){try{r.focus({preventScroll:true});}catch(_){}}",
        );
    };

    rsx! {
        div {
            class: "lc-quick-bar-wrap anim-modal",
            onclick: move |ev| ev.stop_propagation(),
            if let Some(ref rt) = reply_target {
                {
                    let rt_col = pastel_oklch_for_profile(&rt.profile, color_seed);
                    rsx! {
                        div { class: "lc-reply-banner",
                            SvgIcon { path: ICON_REPLY, size: 11 }
                            span { style: "color:{rt_col};font-weight:600;", "@{rt.profile}" }
                            span { class: "truncate", style: "opacity:0.76;flex:1;", "{rt.body}" }
                            button {
                                class: "lc-reply-cancel",
                                title: "Batal balas",
                                onclick: move |_| state.cinema_live_chat_reply_target.set(None),
                                SvgIcon { path: ICON_CLOSE, size: 11 }
                            }
                        }
                    }
                }
            }
            div { class: "lc-quick-bar",
                if let Some(me) = me_opt {
                    img {
                        class: "lc-composer-avatar",
                        src: state.chibi_url(me, &(state.my_mood)()),
                    }
                }
                input {
                    id: "lc-quick-input",
                    class: "lc-composer-input",
                    autofocus: true,
                    placeholder: "Ketik live chat (Enter kirim, Esc batal)...",
                    value: "{draft}",
                    oninput: move |ev| draft.set(ev.value()),
                    onkeydown: move |ev| {
                        ev.stop_propagation();
                        if ev.key() == Key::Enter {
                            ev.prevent_default();
                            submit_and_close();
                        } else if ev.key() == Key::Escape {
                            ev.prevent_default();
                            state.cinema_live_chat_quick_open.set(false);
                            state.cinema_live_chat_reply_target.set(None);
                            let _ = document::eval(
                                "var r=document.getElementById('cw-watch-root');if(r){try{r.focus({preventScroll:true});}catch(_){}}",
                            );
                        }
                    },
                }
                button {
                    class: if also_to_comments() { "lc-also-cm-btn active" } else { "lc-also-cm-btn" },
                    title: "Juga kirim ke Komentar (terpisah)",
                    onclick: move |_| also_to_comments.set(!also_to_comments()),
                    SvgIcon { path: if also_to_comments() { ICON_CHECK } else { ICON_CHAT }, size: 11 }
                    span { "+Komen" }
                }
                button {
                    class: "danmaku-send-btn",
                    title: "Kirim (Enter)",
                    onclick: move |_| submit_and_close(),
                    SvgIcon { path: ICON_SEND, size: 13 }
                }
            }
        }
    }
}

/// Flexible Draggable & Resizable Live Chat Side Panel (`Right` / `Left` — Normal & Zero-Crop Fullscreen Split):
/// - Drag grab handle snaps cleanly to all 5 allowed anchors (`Top` auto-floating, `Right`, `Left`, `BottomRight`, `BottomLeft`)
/// - True time-synced `Rekaman` (sliding 75s window anchored to subtitle timeline, ZERO timestamp clutter by default!)
/// - Full searchable `Semua` & `Chat-ku` history views with dynamic clickable scene timestamps
/// - Random per-episode OKLCH pastel user colors, Pinned Moments bar, `@Tag` Reply, Right-Click/`⋯` Context Menu,
///   Up-Arrow personal recall, and instant `Enter` send + blur!
#[component]
pub(super) fn CinemaLiveChatSidePanel(
    hp_theme_active: bool,
    is_fullscreen: bool,
    anchor: LiveChatAnchor,
) -> Element {
    let mut state = use_context::<AppState>();
    let mut show_scope_menu = use_signal(|| false);
    let mut show_settings_pop = use_signal(|| false);
    let mut show_emoji_tray = use_signal(|| false);
    let mut confirm_clear_mine = use_signal(|| false);
    let mut ctx_menu = use_signal(|| Option::<(CinemaDanmakuRow, f64, f64)>::None);
    let mut search_query = use_signal(String::new);
    let mut draft = use_signal(String::new);
    let mut also_to_comments = use_signal(|| false);
    let mut recall_idx = use_signal(|| Option::<usize>::None);

    let scope = (state.cinema_live_chat_scope)();
    let prefs = (state.prefs)();
    let cur_sec = (state.cinema_current_sec)();
    let sub_off = (state.cinema_sub_offset_sec)();
    let sub_scale = (state.cinema_sub_scale)();
    let is_playing = !(state.cinema_is_paused)();
    let color_seed = (state.cinema_live_chat_color_seed)();
    let reply_target = (state.cinema_live_chat_reply_target)();
    let me_opt = (state.profile)();
    let me_prof = me_opt.unwrap_or(CoupleProfile::Savero);
    let me_str = me_prof.as_str();
    let session_iso = (state.cinema_live_chat_session_start_iso)();

    let all_rows = state.cinema_danmaku_rows.read();
    let total_count = all_rows.len();
    let mine_rows: Vec<String> = all_rows
        .iter()
        .filter(|r| r.profile.eq_ignore_ascii_case(me_str))
        .map(|r| r.body.clone())
        .collect();
    let mine_count = mine_rows.len();
    let pinned_rows: Vec<CinemaDanmakuRow> =
        all_rows.iter().filter(|r| r.is_pinned).cloned().collect();
    let replay_win = (scope == LiveChatHistoryScope::ReplaySynced).then_some(75.0);
    let active_q = if scope == LiveChatHistoryScope::ReplaySynced {
        String::new()
    } else {
        search_query()
    };
    let visible_rows: Vec<CinemaDanmakuRow> = filter_live_chat_rows_anchored(
        &all_rows,
        cur_sec,
        sub_off,
        sub_scale,
        replay_win,
        scope,
        prefs.live_chat_author_filter,
        me_prof,
        &session_iso,
        &active_q,
    )
    .into_iter()
    .cloned()
    .collect();
    drop(all_rows);

    let vis_len = visible_rows.len();
    let auto_scroll = prefs.live_chat_auto_scroll;
    let show_timestamps =
        scope != LiveChatHistoryScope::ReplaySynced || prefs.live_chat_show_timestamps_in_replay;
    let feed_dom_id = if is_fullscreen {
        "lc-feed-list-fs"
    } else {
        "lc-feed-list"
    };
    let input_dom_id = if is_fullscreen {
        "lc-panel-input-fs"
    } else {
        "lc-panel-input"
    };

    use_effect(use_reactive!(|(vis_len, auto_scroll, scope)| {
        if auto_scroll && scope == LiveChatHistoryScope::ReplaySynced && vis_len > 0 {
            let _ = document::eval(&format!(
                "(function(){{var el=document.getElementById('{feed_dom_id}');\
                 if(el){{el.scrollTop=el.scrollHeight;}}}})();"
            ));
        }
    }));

    let mut submit_live_chat = move || {
        let txt = draft().trim().to_owned();
        if txt.is_empty() {
            return;
        }
        let send_cm = also_to_comments();
        draft.set(String::new());
        recall_idx.set(None);
        state.send_cinema_danmaku_with_options(txt, send_cm);
        let _ = document::eval(&format!(
            "(function(){{var inp=document.getElementById('{input_dom_id}');if(inp){{try{{inp.blur();}}catch(_){{}}}}\
             var r=document.getElementById('cw-watch-root');if(r){{try{{r.focus({{preventScroll:true}});}}catch(_){{}}}}\
             setTimeout(function(){{var el=document.getElementById('{feed_dom_id}');if(el){{el.scrollTop=el.scrollHeight;}}}},40);}})();"
        ));
    };

    let scope_heading = match scope {
        LiveChatHistoryScope::ReplaySynced => "Rekaman Live Chat",
        LiveChatHistoryScope::AllHistory => "Semua Riwayat",
        LiveChatHistoryScope::MineOnly => "Live Chat-ku",
    };

    let panel_cls = match (is_fullscreen, is_playing) {
        (true, true) => "lc-panel is-fullscreen is-playing-calm",
        (true, false) => "lc-panel is-fullscreen",
        (false, true) => "lc-panel is-playing-calm",
        (false, false) => "lc-panel",
    };

    let opacity_val = f64::from(prefs.live_chat_opacity_pct.clamp(35, 100)) / 100.0;

    rsx! {
        section {
            class: "{panel_cls}",
            style: "--lc-user-opacity:{opacity_val:.2};",
            onclick: move |ev| {
                ev.stop_propagation();
                if show_scope_menu() {
                    show_scope_menu.set(false);
                }
                if show_settings_pop() {
                    show_settings_pop.set(false);
                    confirm_clear_mine.set(false);
                }
            },

            // Draggable Header Bar (Grab Grip + Scope Dropdown + Settings ⋮ + Hide ×)
            div { class: "lc-header",
                div { class: "lc-header-left",
                    div {
                        class: "lc-drag-handle",
                        title: "Seret untuk pindah posisi (Atas=Melayang, Kiri/Kanan=Split, Sudut Bawah=IG/TikTok)",
                        SvgIcon { path: ICON_GRIP, size: 14 }
                    }
                    div { class: "lc-dropdown-anchor",
                        button {
                            class: if show_scope_menu() { "lc-scope-btn active" } else { "lc-scope-btn" },
                            title: "Pilih tampilan riwayat Live Chat",
                            onclick: move |ev| {
                                ev.stop_propagation();
                                show_settings_pop.set(false);
                                confirm_clear_mine.set(false);
                                show_scope_menu.set(!show_scope_menu());
                            },
                            span { class: "lc-scope-label truncate", "{scope_heading}" }
                            span { class: "lc-count-pill tnum", "{vis_len}/{total_count}" }
                            SvgIcon { path: ICON_CHEVRON_DOWN, size: 13 }
                        }

                        if show_scope_menu() {
                            div {
                                class: "lc-dropdown anim-modal",
                                onclick: move |ev| ev.stop_propagation(),
                                for sc in LiveChatHistoryScope::ALL {
                                    {
                                        let is_cur = scope == sc;
                                        let badge = match sc {
                                            LiveChatHistoryScope::MineOnly => Some(mine_count),
                                            LiveChatHistoryScope::AllHistory => Some(total_count),
                                            LiveChatHistoryScope::ReplaySynced => None,
                                        };
                                        rsx! {
                                            button {
                                                key: "lcsc-{sc.as_str()}",
                                                class: if is_cur { "lc-drop-item active" } else { "lc-drop-item" },
                                                onclick: move |_| {
                                                    state.cinema_live_chat_scope.set(sc);
                                                    show_scope_menu.set(false);
                                                },
                                                div { style: "display:flex;flex-direction:column;align-items:flex-start;gap:1px;min-width:0;",
                                                    div { style: "display:flex;align-items:center;gap:6px;",
                                                        span { style: "font-weight:600;", "{sc.label()}" }
                                                        if let Some(cnt) = badge {
                                                            span { class: "lc-mini-badge tnum", "{cnt}" }
                                                        }
                                                    }
                                                    span { class: "lc-drop-sub", "{sc.subtitle()}" }
                                                }
                                                if is_cur {
                                                    SvgIcon { path: ICON_CHECK, size: 13 }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                div { class: "lc-header-actions",
                    div { class: "lc-dropdown-anchor",
                        button {
                            class: if show_settings_pop() { "lc-icon-btn active" } else { "lc-icon-btn" },
                            title: "Pengaturan Posisi, Transparansi & Riwayat Live Chat",
                            onclick: move |ev| {
                                ev.stop_propagation();
                                show_scope_menu.set(false);
                                let next = !show_settings_pop();
                                show_settings_pop.set(next);
                                if !next {
                                    confirm_clear_mine.set(false);
                                }
                            },
                            SvgIcon { path: ICON_MORE_VERT, size: 15 }
                        }

                        if show_settings_pop() {
                            div {
                                class: "lc-settings-pop anim-modal",
                                onclick: move |ev| ev.stop_propagation(),

                                div { class: "lc-set-group",
                                    span { class: "lc-set-lbl", "Posisi & Mode (atau seret ⋮⋮)" }
                                    div { class: "lc-anchor-grid",
                                        for a in LiveChatAnchor::ALL {
                                            button {
                                                key: "lca-{a.as_str()}",
                                                class: if anchor == a { "lc-seg-pill active" } else { "lc-seg-pill" },
                                                onclick: move |_| {
                                                    state.set_live_chat_anchor(a);
                                                    show_settings_pop.set(false);
                                                },
                                                "{a.short_label()}"
                                            }
                                        }
                                    }
                                }

                                div { class: "lc-set-group",
                                    div { style: "display:flex;justify-content:space-between;align-items:center;",
                                        span { class: "lc-set-lbl", "Transparansi" }
                                        span { class: "lc-set-val tnum", "{prefs.live_chat_opacity_pct}%" }
                                    }
                                    input {
                                        class: "lc-opacity-slider",
                                        r#type: "range",
                                        min: "35",
                                        max: "100",
                                        step: "5",
                                        value: "{prefs.live_chat_opacity_pct}",
                                        oninput: move |ev| {
                                            if let Ok(v) = ev.value().parse::<u8>() {
                                                state.set_live_chat_opacity(v);
                                            }
                                        },
                                    }
                                }

                                div { class: "lc-set-group",
                                    span { class: "lc-set-lbl", "Filter Riwayat" }
                                    div { class: "lc-seg-grid",
                                        for af in LiveChatAuthorFilter::ALL {
                                            button {
                                                key: "lcaf-{af.as_str()}",
                                                class: if prefs.live_chat_author_filter == af {
                                                    "lc-seg-pill active"
                                                } else {
                                                    "lc-seg-pill"
                                                },
                                                onclick: move |_| state.set_live_chat_author_filter(af),
                                                "{af.label()}"
                                            }
                                        }
                                    }
                                }

                                div { class: "lc-set-group",
                                    span { class: "lc-set-lbl", "Kecepatan Melayang" }
                                    div { class: "lc-seg-row",
                                        for (sec, lbl) in [(12u8, "Santai"), (9, "Normal"), (6, "Cepat")] {
                                            button {
                                                key: "lcsp-{sec}",
                                                class: if prefs.live_chat_speed_sec == sec {
                                                    "lc-seg-pill active"
                                                } else {
                                                    "lc-seg-pill"
                                                },
                                                onclick: move |_| state.set_live_chat_speed(sec),
                                                "{lbl}"
                                            }
                                        }
                                    }
                                }

                                div { class: "lc-set-toggle-row",
                                    span { class: "lc-set-lbl", style: "margin:0;", "Waktu di mode rekaman" }
                                    button {
                                        class: if prefs.live_chat_show_timestamps_in_replay {
                                            "lc-toggle-chip active"
                                        } else {
                                            "lc-toggle-chip"
                                        },
                                        onclick: move |_| {
                                            state.set_live_chat_show_ts_in_replay(
                                                !prefs.live_chat_show_timestamps_in_replay,
                                            );
                                        },
                                        if prefs.live_chat_show_timestamps_in_replay { "Tampil" } else { "Sembunyi" }
                                    }
                                }

                                div { class: "lc-set-toggle-row",
                                    span { class: "lc-set-lbl", style: "margin:0;", "Auto-scroll rekaman" }
                                    button {
                                        class: if auto_scroll { "lc-toggle-chip active" } else { "lc-toggle-chip" },
                                        onclick: move |_| state.set_live_chat_auto_scroll(!auto_scroll),
                                        if auto_scroll { "Aktif" } else { "Mati" }
                                    }
                                }

                                div { class: "lc-set-divider" }

                                if confirm_clear_mine() {
                                    div { class: "lc-danger-confirm",
                                        span { class: "lc-danger-note",
                                            "Hapus {mine_count} live chat-mu? Komentar tetap aman."
                                        }
                                        div { style: "display:flex;gap:6px;",
                                            button {
                                                class: "lc-danger-btn solid",
                                                onclick: move |_| {
                                                    state.clear_my_cinema_danmaku_for_active();
                                                    confirm_clear_mine.set(false);
                                                    show_settings_pop.set(false);
                                                },
                                                "Ya, Hapus"
                                            }
                                            button {
                                                class: "lc-seg-pill",
                                                onclick: move |_| confirm_clear_mine.set(false),
                                                "Batal"
                                            }
                                        }
                                    }
                                } else {
                                    button {
                                        class: "lc-danger-btn",
                                        disabled: mine_count == 0,
                                        onclick: move |_| confirm_clear_mine.set(true),
                                        SvgIcon { path: ICON_TRASH, size: 12 }
                                        span { "Hapus semua live chat-ku ({mine_count})" }
                                    }
                                }
                            }
                        }
                    }

                    button {
                        class: "lc-icon-btn",
                        title: "Matikan Live Chat (L)",
                        onclick: move |ev| {
                            ev.stop_propagation();
                            state.toggle_live_chat_enabled();
                        },
                        SvgIcon { path: ICON_CLOSE, size: 15 }
                    }
                }
            }

            // Quick Scope Strip (Rekaman | Semua | Chat-ku)
            div { class: "lc-quick-strip",
                for sc in LiveChatHistoryScope::ALL {
                    {
                        let is_cur = scope == sc;
                        let short_lbl = match sc {
                            LiveChatHistoryScope::ReplaySynced => "Rekaman".to_owned(),
                            LiveChatHistoryScope::AllHistory => format!("Semua ({total_count})"),
                            LiveChatHistoryScope::MineOnly => format!("Chat-ku ({mine_count})"),
                        };
                        rsx! {
                            button {
                                key: "lcq-{sc.as_str()}",
                                class: if is_cur { "lc-quick-tab active tnum" } else { "lc-quick-tab tnum" },
                                onclick: move |_| state.cinema_live_chat_scope.set(sc),
                                "{short_lbl}"
                            }
                        }
                    }
                }
            }

            // Compact Search Bar inside History Views (Semua & Chat-ku)
            if scope != LiveChatHistoryScope::ReplaySynced {
                div { class: "lc-history-search",
                    SvgIcon { path: ICON_SEARCH, size: 12 }
                    input {
                        class: "lc-history-search-input",
                        placeholder: "Cari momen atau ketikan...",
                        value: "{search_query}",
                        oninput: move |ev| search_query.set(ev.value()),
                        onkeydown: move |ev| ev.stop_propagation(),
                    }
                    if !search_query().is_empty() {
                        button {
                            class: "lc-reply-cancel",
                            onclick: move |_| search_query.set(String::new()),
                            SvgIcon { path: ICON_CLOSE, size: 11 }
                        }
                    }
                }
            }

            // Pinned Moments Banner ("Sematkan Momen" — click jumps to dynamic subtitle-anchored scene!)
            if let Some(pin) = pinned_rows.last() {
                {
                    let pin_sec = pin.effective_video_sec(sub_off, sub_scale);
                    let pin_ts = format_mm_ss(pin_sec);
                    let pin_ts_toast = pin_ts.clone();
                    let pin_col = pastel_oklch_for_profile(&pin.profile, color_seed);
                    let pin_id = pin.id.clone();
                    rsx! {
                        div {
                            class: "lc-pinned-bar",
                            title: "Momen disematkan — klik untuk lompat ke scene {pin_ts}",
                            onclick: move |_| {
                                state.cinema_seek(pin_sec);
                                state.show_toast(format!("Lompat ke momen {pin_ts_toast}"));
                            },
                            SvgIcon { path: ICON_PIN, size: 12 }
                            span { style: "color:{pin_col};font-weight:600;flex-shrink:0;", "{pin.profile}" }
                            span { class: "truncate", style: "flex:1;", "{pin.body}" }
                            span { class: "lc-pin-ts tnum", "{pin_ts}" }
                            button {
                                class: "lc-reply-cancel",
                                title: "Lepas sematan",
                                onclick: move |ev| {
                                    ev.stop_propagation();
                                    state.toggle_cinema_danmaku_pin(pin_id.clone());
                                },
                                SvgIcon { path: ICON_CLOSE, size: 10 }
                            }
                        }
                    }
                }
            }

            // Chronological Dense Feed (Right-Click OR Hover Reply / `⋯` Context Menu!)
            div { id: "{feed_dom_id}", class: "lc-feed",
                if visible_rows.is_empty() {
                    div { class: "lc-empty",
                        SvgIcon { path: ICON_DANMAKU, size: 22 }
                        span { class: "lc-empty-title",
                            match scope {
                                LiveChatHistoryScope::MineOnly => "Belum ada Live Chat-mu",
                                LiveChatHistoryScope::ReplaySynced if total_count > 0 => {
                                    "Menunggu chat di detik ini..."
                                }
                                _ => "Belum ada Live Chat di tayangan ini",
                            }
                        }
                        span { class: "lc-empty-sub",
                            if scope == LiveChatHistoryScope::ReplaySynced && total_count > 0 {
                                "Ada {total_count} chat tercatat. Pindah ke \"Semua\" atau tekan C untuk langsung komen."
                            } else {
                                "Tekan C kapan saja untuk mengetik live chat, atau seret ikon ⋮⋮ untuk pindah posisi."
                            }
                        }
                    }
                } else {
                    for dm in visible_rows.iter() {
                        {
                            let sender = CoupleProfile::from_db(&dm.profile).unwrap_or(CoupleProfile::Savero);
                            let chibi = state.chibi_url(sender, &dm.mood);
                            let sender_house = prefs.hogwarts_house_for(sender);
                            let is_mine = dm.profile.eq_ignore_ascii_case(me_str);
                            let author_pastel = pastel_oklch_for_profile(&dm.profile, color_seed);
                            let eff_sec = dm.effective_video_sec(sub_off, sub_scale);
                            let ts_text = format_mm_ss(eff_sec);
                            let ts_for_toast = ts_text.clone();
                            let dm_for_ctx = dm.clone();
                            let dm_for_btn_ctx = dm.clone();
                            let dm_for_reply = dm.clone();
                            let row_cls = match (is_mine, dm.is_pinned) {
                                (true, true) => "lc-row is-mine is-pinned",
                                (true, false) => "lc-row is-mine",
                                (false, true) => "lc-row is-pinned",
                                (false, false) => "lc-row",
                            };
                            rsx! {
                                div {
                                    key: "lcr-{dm.id}",
                                    class: "{row_cls}",
                                    oncontextmenu: move |ev| {
                                        ev.prevent_default();
                                        ev.stop_propagation();
                                        let coords = ev.client_coordinates();
                                        ctx_menu.set(Some((dm_for_ctx.clone(), coords.x, coords.y)));
                                    },
                                    img {
                                        class: "lc-avatar",
                                        src: "{chibi}",
                                        decoding: "async",
                                    }
                                    div { class: "lc-row-body",
                                        if let Some(ref r_prof) = dm.reply_to_profile {
                                            {
                                                let r_col = pastel_oklch_for_profile(r_prof, color_seed);
                                                rsx! {
                                                    div { class: "lc-reply-ref",
                                                        SvgIcon { path: ICON_REPLY, size: 10 }
                                                        span { style: "color:{r_col};font-weight:600;", "@{r_prof}" }
                                                        if let Some(ref prev) = dm.reply_preview {
                                                            span { class: "truncate", "{prev}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        div { class: "lc-row-top",
                                            if show_timestamps {
                                                button {
                                                    class: "lc-ts-pill tnum",
                                                    title: "Ikuti scene {ts_text} (dinamis ikut subtitle)",
                                                    onclick: move |_| {
                                                        state.cinema_seek(eff_sec);
                                                        state.show_toast(format!("Ikuti scene {ts_for_toast}"));
                                                    },
                                                    "{ts_text}"
                                                }
                                            }
                                            span {
                                                class: "lc-author",
                                                style: "color:{author_pastel};",
                                                "{sender.as_str()}"
                                            }
                                            if is_mine {
                                                span { class: "lc-mine-tag", "Kamu" }
                                            }
                                            if dm.is_pinned {
                                                span { class: "lc-pin-badge", title: "Disematkan",
                                                    SvgIcon { path: ICON_PIN, size: 10 }
                                                }
                                            }
                                            if hp_theme_active {
                                                span {
                                                    class: "lc-hp-crest",
                                                    title: "{sender_house.dorm_location()}",
                                                    HogwartsCrestSvg { house: sender_house, size: 11 }
                                                }
                                            }
                                        }
                                        p { class: "lc-msg-text", "{dm.body}" }
                                    }
                                    div { class: "lc-row-actions",
                                        button {
                                            class: "lc-row-act-btn",
                                            title: "Balas (@{sender.as_str()})",
                                            onclick: move |ev| {
                                                ev.stop_propagation();
                                                state.trigger_live_chat_compose(Some(dm_for_reply.clone()));
                                            },
                                            SvgIcon { path: ICON_REPLY, size: 12 }
                                        }
                                        button {
                                            class: "lc-row-act-btn",
                                            title: "Opsi pesan (Ikuti Scene, Sematkan, Kirim ke Komentar, Hapus)",
                                            onclick: move |ev| {
                                                ev.stop_propagation();
                                                let coords = ev.client_coordinates();
                                                ctx_menu.set(Some((dm_for_btn_ctx.clone(), coords.x, coords.y)));
                                            },
                                            SvgIcon { path: ICON_MORE_VERT, size: 12 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Bottom Inline Composer (Reply Banner + Live Timestamp + `+ Komentar` + Up-Arrow Recall + Enter-to-Blur!)
            div { class: "lc-composer-wrap",
                if let Some(ref rt) = reply_target {
                    {
                        let rt_col = pastel_oklch_for_profile(&rt.profile, color_seed);
                        rsx! {
                            div { class: "lc-reply-banner",
                                SvgIcon { path: ICON_REPLY, size: 11 }
                                span { style: "color:{rt_col};font-weight:600;", "@{rt.profile}" }
                                span { class: "truncate", style: "opacity:0.75;flex:1;", "{rt.body}" }
                                button {
                                    class: "lc-reply-cancel",
                                    title: "Batal balas",
                                    onclick: move |_| state.cinema_live_chat_reply_target.set(None),
                                    SvgIcon { path: ICON_CLOSE, size: 11 }
                                }
                            }
                        }
                    }
                }
                if show_emoji_tray() {
                    div { class: "lc-emoji-tray anim-modal",
                        for emoji in QUICK_REACTIONS {
                            button {
                                key: "lce-{emoji}",
                                class: "cw-inline-react-btn",
                                title: "Kirim reaksi {emoji}",
                                onclick: move |_| {
                                    state.trigger_cinema_reaction(emoji, true);
                                    show_emoji_tray.set(false);
                                },
                                "{emoji}"
                            }
                        }
                    }
                }
                div { class: "lc-composer-meta",
                    span { class: "lc-live-ts tnum",
                        SvgIcon { path: ICON_CLOCK, size: 11 }
                        "di {format_mm_ss(cur_sec.max(0.0))} (C ketik)"
                    }
                    button {
                        class: if also_to_comments() {
                            "lc-also-cm-btn active"
                        } else {
                            "lc-also-cm-btn"
                        },
                        title: "Sekaligus buat Komentar terpisah dengan scene ini",
                        onclick: move |_| also_to_comments.set(!also_to_comments()),
                        SvgIcon {
                            path: if also_to_comments() { ICON_CHECK } else { ICON_CHAT },
                            size: 11,
                        }
                        span { "Juga ke Komentar" }
                    }
                }
                div { class: "lc-composer-row",
                    if let Some(me) = me_opt {
                        img {
                            class: "lc-composer-avatar",
                            src: state.chibi_url(me, &(state.my_mood)()),
                        }
                    }
                    input {
                        id: "{input_dom_id}",
                        class: "lc-composer-input",
                        placeholder: "Tulis live chat (C)...",
                        value: "{draft}",
                        oninput: move |ev| {
                            draft.set(ev.value());
                            recall_idx.set(None);
                        },
                        onkeydown: move |ev| {
                            ev.stop_propagation();
                            if ev.key() == Key::Enter {
                                ev.prevent_default();
                                submit_live_chat();
                            } else if ev.key() == Key::Escape {
                                ev.prevent_default();
                                state.cinema_live_chat_reply_target.set(None);
                                let _ = document::eval(&format!(
                                    "var inp=document.getElementById('{input_dom_id}');if(inp){{try{{inp.blur();}}catch(_){{}}}}"
                                ));
                            } else if ev.key() == Key::ArrowUp && !mine_rows.is_empty() {
                                ev.prevent_default();
                                let next_i = match recall_idx() {
                                    None => mine_rows.len().saturating_sub(1),
                                    Some(i) => i.saturating_sub(1),
                                };
                                recall_idx.set(Some(next_i));
                                if let Some(prev_txt) = mine_rows.get(next_i) {
                                    draft.set(prev_txt.clone());
                                }
                            }
                        },
                    }
                    button {
                        class: if show_emoji_tray() { "lc-icon-btn active" } else { "lc-icon-btn" },
                        title: "Reaksi Cepat",
                        onclick: move |_| show_emoji_tray.set(!show_emoji_tray()),
                        SvgIcon { path: ICON_SMILE, size: 15 }
                    }
                    button {
                        class: "danmaku-send-btn",
                        title: "Kirim Live Chat (Enter)",
                        onclick: move |_| submit_live_chat(),
                        SvgIcon { path: ICON_SEND, size: 13 }
                    }
                }
            }

            if let Some((ctx_dm, cx, cy)) = ctx_menu() {
                CinemaLiveChatContextMenu {
                    target: ctx_dm,
                    x: cx,
                    y: cy,
                    on_close: move |_| ctx_menu.set(None),
                }
            }
        }
    }
}

/// Frameless Transparent Instagram Live / TikTok Live Corner Overlay (`BottomRight` & `BottomLeft`):
/// - 100% transparent background, ZERO box/framing when playing
/// - Smooth CSS `mask-image` alpha fade wall at top so older chats dissolve seamlessly upward
/// - Random OKLCH pastel user colors + authentic Netflix subtitle font/drop-shadow
/// - Auto-transparent chrome while video plays -> hover/click reveals drag handle, 5-anchor quick switch,
///   opacity slider, corner resize grip & quick compose (`C`)!
#[component]
pub(super) fn CinemaLiveChatCornerOverlay(
    anchor: LiveChatAnchor,
    hud_shown: bool,
    is_playing: bool,
) -> Element {
    let state = use_context::<AppState>();
    let mut ctx_menu = use_signal(|| Option::<(CinemaDanmakuRow, f64, f64)>::None);
    let mut show_mini_set = use_signal(|| false);

    let prefs = (state.prefs)();
    let cur_sec = (state.cinema_current_sec)();
    let sub_off = (state.cinema_sub_offset_sec)();
    let sub_scale = (state.cinema_sub_scale)();
    let color_seed = (state.cinema_live_chat_color_seed)();
    let me_prof = (state.profile)().unwrap_or(CoupleProfile::Savero);
    let session_iso = (state.cinema_live_chat_session_start_iso)();

    let all_rows = state.cinema_danmaku_rows.read();
    let visible: Vec<CinemaDanmakuRow> = filter_live_chat_rows_anchored(
        &all_rows,
        cur_sec,
        sub_off,
        sub_scale,
        Some(45.0),
        LiveChatHistoryScope::ReplaySynced,
        prefs.live_chat_author_filter,
        me_prof,
        &session_iso,
        "",
    )
    .into_iter()
    .rev()
    .take(8)
    .collect::<Vec<_>>()
    .into_iter()
    .rev()
    .cloned()
    .collect();
    drop(all_rows);

    let ov_w = prefs.live_chat_overlay_width_px.clamp(220, 420);
    let ov_h = prefs.live_chat_overlay_height_px.clamp(150, 460);
    let opacity_f = f64::from(prefs.live_chat_opacity_pct.clamp(35, 100)) / 100.0;
    let sub_font = prefs.subtitle_appearance.css_font_stack();
    let sub_shadow = prefs.subtitle_appearance.css_text_shadow();
    let is_left = anchor == LiveChatAnchor::BottomLeft;
    let bottom_px = if hud_shown { 78 } else { 22 };

    let cls = format!(
        "lc-corner-overlay {} {} {}",
        if is_left { "is-bl" } else { "is-br" },
        if is_playing && !show_mini_set() {
            "is-playing-clean"
        } else {
            "is-chrome-revealed"
        },
        if visible.is_empty() { "is-empty" } else { "" }
    );

    rsx! {
        div {
            class: "{cls}",
            style: "width:{ov_w}px;height:{ov_h}px;bottom:{bottom_px}px;--lc-ov-opacity:{opacity_f:.2};font-family:{sub_font};",
            onclick: move |ev| ev.stop_propagation(),

            // Hover-Revealed Frameless Drag / Anchor / Opacity / Compose Toolbar (fades to 0 while playing!)
            div { class: "lc-corner-chrome",
                div {
                    class: "lc-drag-handle",
                    title: "Seret untuk pindah posisi (Atas=Melayang, Kiri/Kanan=Split, Sudut Bawah=IG/TikTok)",
                    SvgIcon { path: ICON_GRIP, size: 13 }
                }
                span { class: "lc-corner-badge", "{anchor.short_label()}" }
                div { style: "display:inline-flex;align-items:center;gap:3px;margin-left:auto;",
                    button {
                        class: "lc-corner-btn",
                        title: "Ketik Live Chat (C)",
                        onclick: move |_| state.trigger_live_chat_compose(None),
                        SvgIcon { path: ICON_CHAT, size: 12 }
                    }
                    button {
                        class: if show_mini_set() { "lc-corner-btn active" } else { "lc-corner-btn" },
                        title: "Atur Mode & Transparansi",
                        onclick: move |_| show_mini_set.set(!show_mini_set()),
                        SvgIcon { path: ICON_SLIDERS, size: 12 }
                    }
                    button {
                        class: "lc-corner-btn",
                        title: "Matikan Live Chat (L)",
                        onclick: move |_| state.toggle_live_chat_enabled(),
                        SvgIcon { path: ICON_CLOSE, size: 12 }
                    }
                }
            }

            // Corner Resize Handle (top-left for BottomRight, top-right for BottomLeft)
            div {
                class: if is_left { "lc-resize-corner is-tr" } else { "lc-resize-corner is-tl" },
                title: "Seret untuk atur lebar & tinggi",
                "data-resize-mode": if is_left { "corner-bl" } else { "corner-br" },
                "data-init-w": "{ov_w}",
                "data-init-h": "{ov_h}",
            }

            if show_mini_set() {
                div { class: "lc-corner-mini-pop anim-modal",
                    div { class: "lc-anchor-grid",
                        for a in LiveChatAnchor::ALL {
                            button {
                                key: "lca-ov-{a.as_str()}",
                                class: if anchor == a { "lc-seg-pill active" } else { "lc-seg-pill" },
                                onclick: move |_| {
                                    state.set_live_chat_anchor(a);
                                    show_mini_set.set(false);
                                },
                                "{a.short_label()}"
                            }
                        }
                    }
                    div { style: "display:flex;align-items:center;gap:8px;",
                        span { class: "lc-set-lbl", style: "margin:0;", "{prefs.live_chat_opacity_pct}%" }
                        input {
                            class: "lc-opacity-slider",
                            r#type: "range",
                            min: "35",
                            max: "100",
                            step: "5",
                            value: "{prefs.live_chat_opacity_pct}",
                            oninput: move |ev| {
                                if let Ok(v) = ev.value().parse::<u8>() {
                                    state.set_live_chat_opacity(v);
                                }
                            },
                        }
                    }
                }
            }

            // Frameless Transparent Stream with Smooth Top Alpha Fade Wall ("Tembok Halus")!
            div { class: "lc-ig-stream",
                for dm in visible.iter() {
                    {
                        let sender = CoupleProfile::from_db(&dm.profile).unwrap_or(CoupleProfile::Savero);
                        let chibi = state.chibi_url(sender, &dm.mood);
                        let pastel = pastel_oklch_for_profile(&dm.profile, color_seed);
                        let dm_ctx = dm.clone();
                        let dm_click = dm.clone();
                        rsx! {
                            div {
                                key: "lcig-{dm.id}",
                                class: "lc-ig-row",
                                style: "text-shadow:{sub_shadow};",
                                oncontextmenu: move |ev| {
                                    ev.prevent_default();
                                    ev.stop_propagation();
                                    let c = ev.client_coordinates();
                                    ctx_menu.set(Some((dm_ctx.clone(), c.x, c.y)));
                                },
                                onclick: move |ev| {
                                    ev.stop_propagation();
                                    let c = ev.client_coordinates();
                                    ctx_menu.set(Some((dm_click.clone(), c.x, c.y)));
                                },
                                img { class: "lc-ig-avatar", src: "{chibi}", decoding: "async" }
                                div { class: "lc-ig-text-col",
                                    if let Some(ref rp) = dm.reply_to_profile {
                                        span { class: "lc-ig-reply", "↳ @{rp}" }
                                    }
                                    span { class: "lc-ig-line",
                                        span { class: "lc-ig-name", style: "color:{pastel};", "{sender.as_str()}" }
                                        span { class: "lc-ig-msg", " {dm.body}" }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if let Some((ctx_dm, cx, cy)) = ctx_menu() {
                CinemaLiveChatContextMenu {
                    target: ctx_dm,
                    x: cx,
                    y: cy,
                    on_close: move |_| ctx_menu.set(None),
                }
            }
        }
    }
}

/// Frameless Upper Safe-Band Floating Danmaku (`Top` Anchor):
/// - ZERO pill/border framing, inherits authentic Netflix Subtitle font & drop-shadow!
/// - Bilibili Kinematic Anti-Overlap Track Scheduler guarantees 0% collisions across simultaneous chats!
/// - Random per-episode OKLCH pastel user colors; subtle default opacity -> 100% on hover!
/// - Hover-revealed top mini grab bar lets you drag directly to Right/Left/BottomRight/BottomLeft!
#[component]
pub(super) fn CinemaDanmakuOverlay(
    show_pause_card: bool,
    hp_theme_active: bool,
    is_fullscreen: bool,
) -> Element {
    let state = use_context::<AppState>();
    let mut ctx_menu = use_signal(|| Option::<(CinemaDanmakuRow, f64, f64)>::None);
    let mut show_top_pop = use_signal(|| false);

    let lc_enabled = (state.cinema_live_chat_enabled)();
    let lc_anchor = (state.cinema_live_chat_anchor)();
    if show_pause_card || !lc_enabled || !lc_anchor.is_floating() {
        return rsx! {};
    }

    let cur_sec = (state.cinema_current_sec)();
    let sub_off = (state.cinema_sub_offset_sec)();
    let sub_scale = (state.cinema_sub_scale)();
    let color_seed = (state.cinema_live_chat_color_seed)();
    let prefs_snap = state.prefs.read().clone();
    let speed_sec = f64::from(prefs_snap.live_chat_speed_sec.clamp(5, 14));
    let opacity = f64::from(prefs_snap.live_chat_opacity_pct.clamp(35, 100)) / 100.0;
    let author_filter = prefs_snap.live_chat_author_filter;
    let me_prof = (state.profile)().unwrap_or(CoupleProfile::Savero);
    let session_iso = (state.cinema_live_chat_session_start_iso)();

    let danmaku_rows = state.cinema_danmaku_rows.read();
    let filtered: Vec<CinemaDanmakuRow> = filter_live_chat_rows_anchored(
        &danmaku_rows,
        cur_sec,
        sub_off,
        sub_scale,
        None,
        LiveChatHistoryScope::AllHistory,
        author_filter,
        me_prof,
        &session_iso,
        "",
    )
    .into_iter()
    .cloned()
    .collect();
    drop(danmaku_rows);

    let lane_count = if is_fullscreen { 5 } else { 4 };
    let stage_w = if is_fullscreen { 1680.0 } else { 960.0 };
    let scheduled = schedule_danmaku_tracks(
        &filtered, cur_sec, sub_off, sub_scale, speed_sec, stage_w, lane_count,
    );

    let sub_font = prefs_snap.subtitle_appearance.css_font_stack();
    let sub_shadow = prefs_snap.subtitle_appearance.css_text_shadow();
    let sub_stroke = prefs_snap.subtitle_appearance.css_text_stroke();

    rsx! {
        div { class: "danmaku-layer",
            // Hover-only top floating grab strip (transparent when playing; hover reveals drag/anchor/opacity!)
            div {
                class: if show_top_pop() { "lc-top-float-chrome is-open" } else { "lc-top-float-chrome" },
                onclick: move |ev| ev.stop_propagation(),
                div {
                    class: "lc-drag-handle",
                    title: "Seret untuk pindah posisi Live Chat",
                    SvgIcon { path: ICON_GRIP, size: 12 }
                }
                span { class: "lc-corner-badge", "Melayang" }
                button {
                    class: "lc-corner-btn",
                    title: "Ketik Live Chat (C)",
                    onclick: move |_| state.trigger_live_chat_compose(None),
                    SvgIcon { path: ICON_CHAT, size: 12 }
                }
                button {
                    class: if show_top_pop() { "lc-corner-btn active" } else { "lc-corner-btn" },
                    title: "Posisi & Transparansi",
                    onclick: move |_| show_top_pop.set(!show_top_pop()),
                    SvgIcon { path: ICON_SLIDERS, size: 12 }
                }
                button {
                    class: "lc-corner-btn",
                    title: "Matikan Live Chat (L)",
                    onclick: move |_| state.toggle_live_chat_enabled(),
                    SvgIcon { path: ICON_CLOSE, size: 12 }
                }
                if show_top_pop() {
                    div { class: "lc-top-mini-pop anim-modal",
                        div { class: "lc-anchor-grid",
                            for a in LiveChatAnchor::ALL {
                                button {
                                    key: "lca-top-{a.as_str()}",
                                    class: if a == LiveChatAnchor::Top { "lc-seg-pill active" } else { "lc-seg-pill" },
                                    onclick: move |_| {
                                        state.set_live_chat_anchor(a);
                                        show_top_pop.set(false);
                                    },
                                    "{a.short_label()}"
                                }
                            }
                        }
                        div { style: "display:flex;align-items:center;gap:8px;",
                            span { class: "lc-set-lbl", style: "margin:0;", "{prefs_snap.live_chat_opacity_pct}%" }
                            input {
                                class: "lc-opacity-slider",
                                r#type: "range",
                                min: "35",
                                max: "100",
                                step: "5",
                                value: "{prefs_snap.live_chat_opacity_pct}",
                                oninput: move |ev| {
                                    if let Ok(v) = ev.value().parse::<u8>() {
                                        state.set_live_chat_opacity(v);
                                    }
                                },
                            }
                        }
                    }
                }
            }

            for item in scheduled.iter() {
                {
                    let dm = item.row;
                    let sender = CoupleProfile::from_db(&dm.profile).unwrap_or(CoupleProfile::Savero);
                    let chibi = state.chibi_url(sender, &dm.mood);
                    let sender_house = prefs_snap.hogwarts_house_for(sender);
                    let pastel = pastel_oklch_for_profile(&dm.profile, color_seed);
                    let x_pct = 102.0 - (item.progress * 144.0);
                    let dm_ctx = dm.clone();
                    rsx! {
                        div {
                            key: "dm-{dm.id}",
                            class: "danmaku-bullet-frameless",
                            style: "top:{item.top_pct:.1}%;left:0;transform:translate3d({x_pct:.2}cqw,0,0);--dm-base-op:{opacity:.2};font-family:{sub_font};text-shadow:{sub_shadow};-webkit-text-stroke:{sub_stroke};paint-order:stroke fill;",
                            oncontextmenu: move |ev| {
                                ev.prevent_default();
                                ev.stop_propagation();
                                let c = ev.client_coordinates();
                                ctx_menu.set(Some((dm_ctx.clone(), c.x, c.y)));
                            },
                            img { class: "danmaku-chibi-clean", src: "{chibi}", decoding: "async" }
                            if hp_theme_active {
                                span {
                                    class: "hp-danmaku-crest",
                                    title: "{sender_house.dorm_location()}",
                                    HogwartsCrestSvg { house: sender_house, size: 13 }
                                }
                            }
                            if let Some(ref rp) = dm.reply_to_profile {
                                span { class: "danmaku-reply-tag", "@{rp}" }
                            }
                            span { class: "danmaku-sender-clean", style: "color:{pastel};", "{sender.as_str()}" }
                            span { class: "danmaku-text-clean", "{dm.body}" }
                        }
                    }
                }
            }

            if let Some((ctx_dm, cx, cy)) = ctx_menu() {
                CinemaLiveChatContextMenu {
                    target: ctx_dm,
                    x: cx,
                    y: cy,
                    on_close: move |_| ctx_menu.set(None),
                }
            }
        }
    }
}
