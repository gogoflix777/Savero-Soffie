use super::*;

const WP_REACTIONS: [&str; 6] = ["😂", "😮", "😱", "❤️", "🔥", "👏"];

fn parse_anime_audio(raw: Option<&str>) -> Option<savero_core::models::AnimeAudioTrack> {
    raw.map(|a| {
        if a.eq_ignore_ascii_case("dub") {
            savero_core::models::AnimeAudioTrack::Dub
        } else {
            savero_core::models::AnimeAudioTrack::Sub
        }
    })
}

fn submit_wp_quick_chat(state: AppState, mut quick_msg: Signal<String>) {
    let text = quick_msg.peek().trim().to_owned();
    if text.is_empty() {
        return;
    }
    quick_msg.set(String::new());
    state.send_cinema_danmaku_with_options(text, false);
}

/// Obsidian zero-`backdrop-filter` Couple Watch Party Popover (tailored exclusively for Savero & Soffie).
/// Unified directly with Live Chat V12 for instant reactions & messages.
#[component]
pub fn CinemaWatchPartyPopover(on_close: EventHandler<()>) -> Element {
    let state = use_context::<AppState>();
    let mut quick_msg = use_signal(String::new);

    let me = (state.profile)().unwrap_or(CoupleProfile::Savero);
    let partner = me.partner();
    let me_name = me.as_str();
    let partner_name = partner.as_str();
    let my_mood = (state.my_mood)();
    let my_avatar = state.chibi_url(me, &my_mood);
    let partner_avatar = state.chibi_url(partner, "bahagia");

    let session_id = (state.watch_together_session_id)();
    let is_active = session_id.is_some();
    let partner_presence = (state.watch_together_partner_presence)();
    let partner_buffering = (state.watch_together_partner_buffering)();
    let rtt_ms = (state.watch_together_rtt_ms)().filter(|v| v.is_finite() && *v > 0.0);

    let active_pb = (state.active_playback)();
    let cur_sec = (state.cinema_current_sec)().max(0.0);
    let is_paused = (state.cinema_is_paused)();
    let is_local_buffering = (state.cinema_buffering)();
    let auto_wait = (state.prefs)().watch_party_auto_wait_buffering;

    let partner_same_session = is_active
        && partner_presence.as_ref().is_some_and(|p| {
            p.is_watching && p.session_id.as_deref() == session_id.as_deref()
        });

    let cur_ext_id = active_pb.as_ref().map(CinemaPlaybackItem::external_id);
    let cur_title = active_pb.as_ref().map(|a| a.title.as_str());
    let partner_matches_current = partner_presence.as_ref().is_some_and(|p| {
        if !p.is_watching {
            return false;
        }
        let same_sid = is_active && p.session_id.as_deref() == session_id.as_deref();
        let same_ext = cur_ext_id.is_some() && p.external_id.as_deref() == cur_ext_id.as_deref();
        let same_title = p
            .title
            .as_deref()
            .is_some_and(|t| cur_title.is_some_and(|ct| t.eq_ignore_ascii_case(ct)));
        same_sid || same_ext || same_title
    });

    let partner_is_buf = partner_buffering.is_some()
        || (partner_matches_current
            && partner_presence
                .as_ref()
                .is_some_and(|p| p.is_buffering));

    let status_dot_cls = if partner_is_buf || (is_active && is_local_buffering) {
        "wp-status-dot buffering"
    } else if partner_same_session {
        "wp-status-dot live"
    } else if is_active {
        "wp-status-dot buffering"
    } else {
        "wp-status-dot idle"
    };

    let status_text = if partner_same_session {
        "Terhubung (2 menonton)".to_owned()
    } else if is_active {
        format!("Aktif — menunggu {partner_name}…")
    } else {
        "Belum aktif — klik Mulai untuk sinkron".to_owned()
    };

    let my_status_text = if is_local_buffering {
        "Buffering…".to_owned()
    } else if is_paused {
        format!("Jeda {}", format_mm_ss(cur_sec))
    } else {
        format!("Memutar {}", format_mm_ss(cur_sec))
    };

    let my_dot_cls = if is_local_buffering {
        "wp-presence-dot buffering"
    } else {
        "wp-presence-dot live"
    };

    let partner_status_text = if partner_is_buf {
        "Sedang buffering…".to_owned()
    } else if partner_matches_current
        && let Some(ref p) = partner_presence
    {
        if p.is_playing {
            format!("Memutar {}", format_mm_ss(p.position_sec.max(0.0)))
        } else {
            format!("Jeda {}", format_mm_ss(p.position_sec.max(0.0)))
        }
    } else if let Some(ref p) = partner_presence
        && p.is_watching
    {
        let watching_title = p
            .title
            .as_deref()
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .unwrap_or("tayangan lain");
        format!("Menonton {watching_title}")
    } else if partner_presence.is_some() {
        "Di Beranda".to_owned()
    } else {
        "Belum bergabung".to_owned()
    };

    let partner_dot_cls = if partner_is_buf {
        "wp-presence-dot buffering"
    } else if partner_matches_current {
        "wp-presence-dot live"
    } else if partner_presence.is_some() {
        "wp-presence-dot online"
    } else {
        "wp-presence-dot idle"
    };

    let draft_empty = quick_msg().trim().is_empty();
    let connected_rtt_ms = if partner_same_session { rtt_ms } else { None };

    rsx! {
        div {
            class: "pro-popover wp-popover anim-modal",
            onclick: move |ev| ev.stop_propagation(),

            // 1. Header & Live Connection Status
            div { class: "wp-head",
                div { class: "wp-head-top",
                    div { class: "wp-title-row",
                        SvgIcon { path: ICON_USERS, size: 14 }
                        span { class: "wp-title", "Nonton Bareng" }
                    }
                    button {
                        r#type: "button",
                        class: "wp-close-btn",
                        title: "Tutup panel Nonton Bareng",
                        "aria-label": "Tutup panel Nonton Bareng",
                        onclick: move |_| on_close.call(()),
                        SvgIcon { path: ICON_CLOSE, size: 14 }
                    }
                }
                div { class: "wp-status-line",
                    span { class: "{status_dot_cls}" }
                    span { class: "wp-status-text truncate", "{status_text}" }
                    if let Some(rtt) = connected_rtt_ms {
                        span { class: "wp-rtt-badge tnum", "{rtt:.0} ms" }
                    }
                }
            }

            div { class: "pro-pop-divider" }

            // 2. Couple Roster (Active User + Partner)
            div { class: "wp-roster",
                div { class: "wp-member is-me",
                    div { class: "wp-avatar-wrap",
                        img {
                            class: "wp-avatar",
                            src: "{my_avatar}",
                            alt: "{me_name}",
                            decoding: "async",
                        }
                        span { class: "{my_dot_cls}" }
                    }
                    div { class: "wp-member-info",
                        div { class: "wp-member-name-row",
                            span { class: "wp-member-name truncate",
                                "{me_name} "
                                span { class: "wp-member-you", "(kamu)" }
                            }
                            if is_active {
                                span {
                                    class: "wp-host-crown",
                                    title: "Host sesi Nonton Bareng",
                                    SvgIcon { path: crate::icons::ICON_CROWN, size: 12 }
                                }
                            }
                        }
                        if is_local_buffering {
                            span { class: "wp-buffer-tag", "{my_status_text}" }
                        } else {
                            span { class: "wp-member-status tnum truncate", "{my_status_text}" }
                        }
                    }
                }

                div { class: "wp-member",
                    div { class: "wp-avatar-wrap",
                        img {
                            class: "wp-avatar",
                            src: "{partner_avatar}",
                            alt: "{partner_name}",
                            decoding: "async",
                        }
                        span { class: "{partner_dot_cls}" }
                    }
                    div { class: "wp-member-info",
                        div { class: "wp-member-name-row",
                            span { class: "wp-member-name truncate", "{partner_name}" }
                        }
                        if partner_is_buf {
                            span { class: "wp-buffer-tag", "{partner_status_text}" }
                        } else {
                            span { class: "wp-member-status tnum truncate", "{partner_status_text}" }
                        }
                    }
                }
            }

            div { class: "pro-pop-divider" }

            // 3. Smart Auto-Wait on Buffering Toggle
            div { class: "wp-toggle-row",
                span { class: "wp-toggle-label", "Otomatis tunggu saat buffering" }
                button {
                    r#type: "button",
                    role: "switch",
                    "aria-checked": if auto_wait { "true" } else { "false" },
                    "aria-label": "Otomatis tunggu saat buffering",
                    class: if auto_wait { "wp-switch active" } else { "wp-switch" },
                    title: "Jeda otomatis saat pasangan buffering lalu lanjut bareng",
                    onclick: move |_| {
                        let mut next = (state.prefs)();
                        next.watch_party_auto_wait_buffering = !next.watch_party_auto_wait_buffering;
                        let enabled = next.watch_party_auto_wait_buffering;
                        state.save_prefs(next);
                        state.show_toast(if enabled {
                            "Otomatis tunggu buffering aktif"
                        } else {
                            "Otomatis tunggu buffering dimatikan"
                        });
                    },
                    span { class: "wp-switch-thumb" }
                }
            }

            // 4. Quick Reaction Strip (connected straight to Live Chat / Cinema floating reactions)
            div { class: "wp-react-strip",
                for em in WP_REACTIONS {
                    button {
                        key: "wpr-{em}",
                        r#type: "button",
                        class: "wp-react-btn",
                        title: "Kirim reaksi {em}",
                        onclick: move |_| {
                            state.trigger_cinema_reaction(em, true);
                        },
                        "{em}"
                    }
                }
            }

            // 5. Quick Live Message Input (unified with Live Chat V12)
            div { class: "wp-chat-form",
                input {
                    r#type: "text",
                    class: "wp-chat-input",
                    placeholder: "Kirim reaksi ke Live Chat…",
                    value: "{quick_msg}",
                    oninput: move |ev| quick_msg.set(ev.value()),
                    onkeydown: move |ev| {
                        ev.stop_propagation();
                        if ev.key() == Key::Enter {
                            ev.prevent_default();
                            submit_wp_quick_chat(state, quick_msg);
                        } else if ev.key() == Key::Escape {
                            ev.prevent_default();
                            on_close.call(());
                        }
                    },
                }
                button {
                    r#type: "button",
                    class: "wp-chat-send",
                    title: "Kirim ke Live Chat",
                    "aria-label": "Kirim ke Live Chat",
                    disabled: draft_empty,
                    onclick: move |_| submit_wp_quick_chat(state, quick_msg),
                    SvgIcon { path: ICON_SEND, size: 13 }
                }
            }

            // 6. Action Footer
            div { class: "wp-actions",
                if is_active {
                    div { class: "wp-actions-row",
                        button {
                            r#type: "button",
                            class: "wp-btn secondary",
                            title: "Kirim kartu undangan Nonton Bareng ke chat pasangan",
                            onclick: move |_| state.send_watch_party_chat_invite(),
                            SvgIcon { path: ICON_CHAT, size: 13 }
                            span { "Undang ke Chat" }
                        }
                        button {
                            r#type: "button",
                            class: "wp-btn secondary",
                            title: "Minta sinkronisasi waktu dan cek latensi pasangan",
                            onclick: move |_| {
                                state.broadcast_watch_party_action("request_sync", None, None);
                                state.broadcast_watch_party_action("ping", None, None);
                                state.show_toast("Menyinkronkan pemutaran…");
                            },
                            SvgIcon { path: ICON_REFRESH, size: 13 }
                            span { "Sinkronkan" }
                        }
                    }
                    button {
                        r#type: "button",
                        class: "wp-btn danger",
                        onclick: move |_| {
                            state.start_or_toggle_watch_party(false);
                            on_close.call(());
                        },
                        "Akhiri Sesi"
                    }
                } else {
                    button {
                        r#type: "button",
                        class: "wp-btn primary",
                        onclick: move |_| {
                            state.start_or_toggle_watch_party(true);
                        },
                        SvgIcon { path: ICON_USERS, size: 14 }
                        span { "Mulai Nonton Bareng" }
                    }
                    button {
                        r#type: "button",
                        class: "wp-btn secondary",
                        onclick: move |_| state.send_watch_party_chat_invite(),
                        SvgIcon { path: ICON_CHAT, size: 13 }
                        span { "Undang ke Chat" }
                    }
                }
            }
        }
    }
}

/// Floating centered-top pill shown when playback auto-pauses for partner buffering,
/// with a one-click solo override button.
#[component]
pub fn CinemaWatchPartyBufferingPill(is_fullscreen: bool) -> Element {
    let state = use_context::<AppState>();
    let Some(partner_name) = (state.watch_together_partner_buffering)() else {
        return rsx! {};
    };

    let partner_prof = CoupleProfile::from_db(&partner_name)
        .or_else(|| (state.profile)().map(CoupleProfile::partner))
        .unwrap_or(CoupleProfile::Soffie);
    let partner_avatar = state.chibi_url(partner_prof, "bahagia");

    rsx! {
        div {
            class: if is_fullscreen { "wp-buffer-pill is-fs anim-modal" } else { "wp-buffer-pill anim-modal" },
            style: "z-index:28;",
            onclick: move |ev| ev.stop_propagation(),
            img {
                class: "wp-buffer-avatar",
                src: "{partner_avatar}",
                alt: "{partner_name}",
                decoding: "async",
            }
            span { class: "wp-buffer-spinner" }
            span { class: "wp-buffer-text", "Menunggu {partner_name} buffering…" }
            button {
                r#type: "button",
                class: "wp-buffer-btn",
                title: "Lanjutkan pemutaran tanpa menunggu buffering pasangan",
                onclick: move |_| state.watch_party_resume_solo_override(),
                SvgIcon { path: ICON_PLAY, size: 11 }
                span { "Lanjut Sendiri" }
            }
        }
    }
}

/// Sleek non-intrusive top-right invite card shown when partner starts a Watch Party
/// while the local user is already watching something else.
#[component]
pub fn CinemaWatchPartyInviteBanner() -> Element {
    let mut state = use_context::<AppState>();
    let Some(pkt) = (state.watch_together_invite_banner)() else {
        return rsx! {};
    };

    let partner_prof = CoupleProfile::from_db(&pkt.updated_by)
        .or_else(|| (state.profile)().map(CoupleProfile::partner))
        .unwrap_or(CoupleProfile::Soffie);
    let partner_avatar = state.chibi_url(partner_prof, "bahagia");

    let media_type = CinemaMediaType::from_db(&pkt.media_type);
    let episode_tag = (media_type != CinemaMediaType::Movie)
        .then(|| format!("S{}:E{}", pkt.season.max(1), pkt.episode.max(1)));
    let pkt_join = pkt.clone();

    rsx! {
        div {
            class: "wp-invite-banner anim-modal",
            onclick: move |ev| ev.stop_propagation(),
            img {
                class: "wp-invite-avatar",
                src: "{partner_avatar}",
                alt: "{pkt.updated_by}",
                decoding: "async",
            }
            div { class: "wp-invite-body",
                span { class: "wp-invite-kicker truncate",
                    "{pkt.updated_by} mengajak Nonton Bareng"
                }
                div { class: "wp-invite-title-row",
                    span { class: "wp-invite-title truncate", "{pkt.title}" }
                    if let Some(ref ep_tag) = episode_tag {
                        span { class: "wp-invite-ep tnum", "{ep_tag}" }
                    }
                }
            }
            div { class: "wp-invite-actions",
                button {
                    r#type: "button",
                    class: "wp-invite-btn primary",
                    onclick: move |_| {
                        let p = pkt_join.clone();
                        let start_sec = if p.position_sec.is_finite() {
                            p.position_sec.max(0.0)
                        } else {
                            0.0
                        };
                        let item = CinemaPlaybackItem {
                            media_type: CinemaMediaType::from_db(&p.media_type),
                            tmdb_id: p.tmdb_id,
                            imdb_id: p.imdb_id,
                            mal_id: p.mal_id,
                            title: p.title.clone(),
                            poster_path: p.poster_path.clone(),
                            backdrop_path: p.poster_path,
                            overview: None,
                            season: p.season.max(1),
                            episode: p.episode.max(1),
                            total_seasons: None,
                            total_episodes: None,
                            anime_audio: parse_anime_audio(p.anime_audio.as_deref()),
                            start_at_seconds: start_sec,
                        };
                        let join_title = p.title;
                        state.watch_together_session_id.set(Some(p.session_id));
                        state.watch_together_invite_banner.set(None);
                        state
                            .active_provider
                            .set(EmbedProviderId::from_db(&p.provider_id));
                        state.arm_watch_party_remote_guard(2200);
                        state.open_cinema_player(item, false);
                        state.active_tab.set(DesktopTab::Cinema);
                        state.broadcast_watch_party_action("request_sync", None, None);
                        state.broadcast_watch_party_action("ping", None, None);
                        state.broadcast_watch_party_presence(true);
                        state.show_toast(format!("Bergabung Nonton Bareng: {join_title}"));
                    },
                    SvgIcon { path: ICON_PLAY, size: 12 }
                    span { "Gabung" }
                }
                button {
                    r#type: "button",
                    class: "wp-invite-btn ghost",
                    onclick: move |_| state.watch_together_invite_banner.set(None),
                    "Nanti"
                }
            }
        }
    }
}
