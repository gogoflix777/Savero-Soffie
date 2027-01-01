use super::*;
use savero_core::models::{
    LiveChatAnchor, LiveChatHistoryScope, PictureZoomPreset, PlayerPictureAudioConfig, SoundPreset,
};
use std::collections::HashMap;

#[derive(Clone, Copy, PartialEq, Eq)]
enum SettingsPage {
    Root,
    Speed,
    Quality,
    Picture,
    Audio,
    LiveChat,
    Automation,
}

/// Single Unified Apple-Style Hierarchical Player Settings Menu:
/// Replaces both the legacy Settings popover and standalone Picture/Sound popover with ONE
/// crisp drill-down panel (zero duplicate `Tampilan Layar`, zero duplicate Heard Sync,
/// zero provider brand names, zero white borders, zero `backdrop-filter`).
#[component]
pub(super) fn CinemaUnifiedPlayerSettings(
    item: CinemaPlaybackItem,
    paired_stitched_cues: Signal<HashMap<String, Vec<savero_core::subtitles::CinemaSubtitleCue>>>,
    on_wake_hud: EventHandler<()>,
    on_close: EventHandler<()>,
) -> Element {
    let mut state = use_context::<AppState>();
    let mut page = use_signal(|| SettingsPage::Root);

    let active_page = page();
    let cfg = (state.cinema_picture_audio)();
    let dsp_supported = (state.cinema_audio_dsp_supported)();
    let rate = (state.cinema_playback_rate)();
    let prefs = (state.prefs)();
    let provider = (state.active_provider)();
    let audio_tracks = (state.cinema_audio_tracks)();
    let watch_detail = (state.cinema_watch_detail)();
    let live_video_height = (state.cinema_video_height)();
    let avail_qualities = (state.cinema_available_qualities)();
    let lc_enabled = (state.cinema_live_chat_enabled)();
    let lc_anchor = (state.cinema_live_chat_anchor)();
    let lc_scope = (state.cinema_live_chat_scope)();

    let speed_val = if (rate - 1.0).abs() < 0.01 {
        "Normal".to_owned()
    } else {
        format!("{rate}×")
    };
    let quality_val = if live_video_height > 0 {
        format!("{live_video_height}p")
    } else {
        QUALITY_CHOICES
            .iter()
            .find(|(v, _)| prefs.preferred_quality.eq_ignore_ascii_case(v))
            .map(|(_, l)| (*l).to_owned())
            .unwrap_or_else(|| "Auto".to_owned())
    };
    let picture_val = if cfg.zoom != PictureZoomPreset::Off {
        cfg.zoom.label().to_owned()
    } else if !cfg.is_filter_neutral() {
        "Kustom".to_owned()
    } else {
        "Standar".to_owned()
    };
    let audio_val = if cfg.volume_boost_pct > 100 {
        format!("{} +{}%", cfg.sound_preset.label(), cfg.volume_boost_pct - 100)
    } else {
        cfg.sound_preset.label().to_owned()
    };
    let live_chat_val = if lc_enabled {
        lc_anchor.short_label().to_owned()
    } else {
        "Mati".to_owned()
    };
    let auto_val = match (prefs.auto_next_episode, prefs.auto_skip_intro) {
        (true, true) => "Aktif semua".to_owned(),
        (true, false) => "Auto-Next".to_owned(),
        (false, true) => "Skip Intro".to_owned(),
        (false, false) => "Manual".to_owned(),
    };

    let show_cors_notice = !dsp_supported && cfg.is_audio_dsp_needed();
    let is_non_en_original = watch_detail
        .as_ref()
        .and_then(|d| d.original_language.as_deref())
        .is_some_and(|l| !l.eq_ignore_ascii_case("en") && !l.eq_ignore_ascii_case("hi"));

    let sub_title = match active_page {
        SettingsPage::Root => "Pengaturan",
        SettingsPage::Speed => "Kecepatan",
        SettingsPage::Quality => "Kualitas Video",
        SettingsPage::Picture => "Gambar & Rasio",
        SettingsPage::Audio => "Suara & Audio",
        SettingsPage::LiveChat => "Live Chat",
        SettingsPage::Automation => "Otomatis",
    };

    rsx! {
        div {
            class: "pro-popover ps-unified anim-modal",
            onclick: move |ev| ev.stop_propagation(),

            // Header: Root shows title + optional reset; Sub-page shows crisp `< Kembali` + sub-page title
            div { class: "ps-head",
                if active_page == SettingsPage::Root {
                    span { class: "ps-head-title", "{sub_title}" }
                } else {
                    button {
                        r#type: "button",
                        class: "ps-back-btn",
                        onclick: move |_| page.set(SettingsPage::Root),
                        SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                        span { "{sub_title}" }
                    }
                }
                div { class: "ps-head-actions",
                    if active_page == SettingsPage::Picture && !cfg.is_all_default() {
                        button {
                            r#type: "button",
                            class: "ps-reset-btn",
                            onclick: move |_| {
                                state.set_cinema_picture_audio(
                                    PlayerPictureAudioConfig::default(),
                                    false,
                                );
                                state.show_toast("Gambar dikembalikan ke standar");
                            },
                            "Reset"
                        }
                    }
                    button {
                        r#type: "button",
                        class: "ps-close-btn",
                        title: "Tutup",
                        onclick: move |_| on_close.call(()),
                        SvgIcon { path: ICON_CLOSE, size: 14 }
                    }
                }
            }

            div { class: "ps-body",
                match active_page {
                    SettingsPage::Root => rsx! {
                        div { class: "ps-menu-list",
                            button {
                                r#type: "button",
                                class: "ps-menu-row",
                                onclick: move |_| page.set(SettingsPage::Speed),
                                div { class: "ps-menu-left",
                                    SvgIcon { path: ICON_SPEED, size: 15 }
                                    span { "Kecepatan" }
                                }
                                div { class: "ps-menu-right tnum",
                                    span { "{speed_val}" }
                                    SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                }
                            }
                            button {
                                r#type: "button",
                                class: "ps-menu-row",
                                onclick: move |_| page.set(SettingsPage::Quality),
                                div { class: "ps-menu-left",
                                    SvgIcon { path: ICON_QUALITY, size: 15 }
                                    span { "Kualitas" }
                                }
                                div { class: "ps-menu-right tnum",
                                    span { "{quality_val}" }
                                    SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                }
                            }
                            button {
                                r#type: "button",
                                class: "ps-menu-row",
                                onclick: move |_| page.set(SettingsPage::Picture),
                                div { class: "ps-menu-left",
                                    SvgIcon { path: crate::icons::ICON_TUNE, size: 15 }
                                    span { "Gambar & Rasio" }
                                }
                                div { class: "ps-menu-right",
                                    span { "{picture_val}" }
                                    SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                }
                            }
                            button {
                                r#type: "button",
                                class: "ps-menu-row",
                                onclick: move |_| page.set(SettingsPage::Audio),
                                div { class: "ps-menu-left",
                                    SvgIcon { path: ICON_VOLUME, size: 15 }
                                    span { "Suara & Audio" }
                                }
                                div { class: "ps-menu-right",
                                    span { "{audio_val}" }
                                    SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                }
                            }
                            button {
                                r#type: "button",
                                class: "ps-menu-row",
                                onclick: move |_| page.set(SettingsPage::LiveChat),
                                div { class: "ps-menu-left",
                                    SvgIcon { path: ICON_DANMAKU, size: 15 }
                                    span { "Live Chat" }
                                }
                                div { class: "ps-menu-right",
                                    span { "{live_chat_val}" }
                                    SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                }
                            }
                            button {
                                r#type: "button",
                                class: "ps-menu-row",
                                onclick: move |_| page.set(SettingsPage::Automation),
                                div { class: "ps-menu-left",
                                    SvgIcon { path: ICON_FAST_FORWARD, size: 15 }
                                    span { "Otomatis" }
                                }
                                div { class: "ps-menu-right",
                                    span { "{auto_val}" }
                                    SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                }
                            }
                        }
                    },

                    SettingsPage::Speed => rsx! {
                        div { class: "ps-menu-list",
                            for sp in SPEED_CHOICES {
                                {
                                    let active = (rate - sp).abs() < 0.04;
                                    let lbl = if (sp - 1.0).abs() < 0.01 {
                                        "Normal (1×)".to_owned()
                                    } else {
                                        format!("{sp}×")
                                    };
                                    rsx! {
                                        button {
                                            key: "usp-{sp}",
                                            r#type: "button",
                                            class: if active { "ps-opt-row active tnum" } else { "ps-opt-row tnum" },
                                            onclick: move |_| {
                                                state.cinema_set_rate(sp);
                                                on_wake_hud.call(());
                                            },
                                            span { "{lbl}" }
                                            if active {
                                                SvgIcon { path: ICON_CHECK, size: 14 }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    },

                    SettingsPage::Quality => {
                        let max_avail_h = avail_qualities
                            .iter()
                            .copied()
                            .max()
                            .unwrap_or(live_video_height);
                        let is_sd_only_stream = !avail_qualities.is_empty()
                            && avail_qualities.iter().all(|&h| h <= 540);
                        let visible_choices: Vec<(&'static str, &'static str)> =
                            if avail_qualities.is_empty() {
                                QUALITY_CHOICES.to_vec()
                            } else {
                                QUALITY_CHOICES
                                    .iter()
                                    .copied()
                                    .filter(|(q_val, _)| {
                                        if *q_val == "auto" {
                                            return true;
                                        }
                                        let h: u32 = q_val
                                            .trim_end_matches('p')
                                            .parse()
                                            .unwrap_or(0);
                                        avail_qualities
                                            .iter()
                                            .any(|&ah| ah.abs_diff(h) <= 120)
                                    })
                                    .collect()
                            };
                        rsx! {
                            div { class: "ps-menu-list",
                                if live_video_height > 0 {
                                    div { class: "ps-sub-hint tnum",
                                        "Resolusi berjalan saat ini {live_video_height}p"
                                    }
                                }
                                for (q_val, q_lbl) in visible_choices {
                                    {
                                        let active = if is_sd_only_stream {
                                            q_val == "480p" || (q_val == "auto" && prefs.preferred_quality.eq_ignore_ascii_case("auto"))
                                        } else {
                                            prefs.preferred_quality.eq_ignore_ascii_case(q_val)
                                        };
                                        rsx! {
                                            button {
                                                key: "uq-{q_val}",
                                                r#type: "button",
                                                class: if active { "ps-opt-row active tnum" } else { "ps-opt-row tnum" },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.preferred_quality = q_val.to_owned();
                                                    state.save_prefs(next);
                                                    let _ = document::eval(&format!(
                                                        "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setQuality', '{}');",
                                                        q_val
                                                    ));
                                                    state.show_toast(format!("Kualitas {q_lbl}"));
                                                },
                                                span { "{q_lbl}" }
                                                if active {
                                                    SvgIcon { path: ICON_CHECK, size: 14 }
                                                }
                                            }
                                        }
                                    }
                                }
                                if is_sd_only_stream && provider != EmbedProviderId::Vidfast {
                                    div { class: "ps-amber-notice", style: "margin-top:6px;",
                                        SvgIcon { path: ICON_INFO, size: 13 }
                                        span { "{provider.display_name()} hanya menyediakan {max_avail_h}p untuk tayangan ini." }
                                    }
                                    button {
                                        r#type: "button",
                                        class: "ps-opt-row",
                                        style: "margin-top:4px;background:rgba(255,255,255,0.06);",
                                        onclick: move |_| {
                                            state.switch_cinema_provider(EmbedProviderId::Vidfast, true);
                                            let mut next_p = (state.prefs)();
                                            next_p.preferred_provider = EmbedProviderId::Vidfast;
                                            next_p.preferred_quality = "1080p".to_owned();
                                            state.save_prefs(next_p);
                                            state.show_toast("Beralih ke Server 1 (Full HD 1080p)");
                                            on_close.call(());
                                        },
                                        span { "Pindah ke Server 1 (Full HD)" }
                                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                    }
                                }
                            }
                        }
                    },

                    SettingsPage::Picture => rsx! {
                        div { class: "ps-sub-stack",
                            div { class: "ps-section",
                                span { class: "ps-section-label", "Rasio & Zoom" }
                                div { class: "ps-pill-row",
                                    for preset in PictureZoomPreset::ALL {
                                        {
                                            let is_active = cfg.zoom == preset;
                                            rsx! {
                                                button {
                                                    key: "ps-zoom-{preset.as_str()}",
                                                    r#type: "button",
                                                    class: if is_active { "ps-pill active" } else { "ps-pill" },
                                                    onclick: move |_| {
                                                        let mut next = *state.cinema_picture_audio.peek();
                                                        next.zoom = preset;
                                                        state.set_cinema_picture_audio(next, false);
                                                    },
                                                    "{preset.label()}"
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            div { class: "ps-sliders-box",
                                div { class: "ps-slider-row",
                                    div { class: "ps-slider-top",
                                        span { class: "ps-slider-lbl", "Kecerahan" }
                                        span { class: "ps-slider-val tnum", "{cfg.brightness_pct}%" }
                                    }
                                    input {
                                        class: "ps-range",
                                        r#type: "range",
                                        min: "60",
                                        max: "150",
                                        step: "1",
                                        value: "{cfg.brightness_pct}",
                                        oninput: move |ev| {
                                            if let Ok(val) = ev.value().parse::<u16>() {
                                                let mut next = *state.cinema_picture_audio.peek();
                                                next.brightness_pct = val.clamp(60, 150);
                                                state.set_cinema_picture_audio(next, false);
                                            }
                                        },
                                    }
                                }

                                div { class: "ps-slider-row",
                                    div { class: "ps-slider-top",
                                        span { class: "ps-slider-lbl", "Kontras" }
                                        span { class: "ps-slider-val tnum", "{cfg.contrast_pct}%" }
                                    }
                                    input {
                                        class: "ps-range",
                                        r#type: "range",
                                        min: "60",
                                        max: "150",
                                        step: "1",
                                        value: "{cfg.contrast_pct}",
                                        oninput: move |ev| {
                                            if let Ok(val) = ev.value().parse::<u16>() {
                                                let mut next = *state.cinema_picture_audio.peek();
                                                next.contrast_pct = val.clamp(60, 150);
                                                state.set_cinema_picture_audio(next, false);
                                            }
                                        },
                                    }
                                }

                                div { class: "ps-slider-row",
                                    div { class: "ps-slider-top",
                                        span { class: "ps-slider-lbl", "Saturasi" }
                                        span { class: "ps-slider-val tnum", "{cfg.saturation_pct}%" }
                                    }
                                    input {
                                        class: "ps-range",
                                        r#type: "range",
                                        min: "0",
                                        max: "180",
                                        step: "1",
                                        value: "{cfg.saturation_pct}",
                                        oninput: move |ev| {
                                            if let Ok(val) = ev.value().parse::<u16>() {
                                                let mut next = *state.cinema_picture_audio.peek();
                                                next.saturation_pct = val.clamp(0, 180);
                                                state.set_cinema_picture_audio(next, false);
                                            }
                                        },
                                    }
                                }
                            }
                        }
                    },

                    SettingsPage::Audio => rsx! {
                        div { class: "ps-sub-stack",
                            div { class: "ps-section",
                                span { class: "ps-section-label", "Mode Suara" }
                                div { class: "ps-pill-row",
                                    for preset in SoundPreset::ALL {
                                        {
                                            let is_active = cfg.sound_preset == preset;
                                            rsx! {
                                                button {
                                                    key: "ps-snd-{preset.as_str()}",
                                                    r#type: "button",
                                                    class: if is_active { "ps-pill active" } else { "ps-pill" },
                                                    onclick: move |_| {
                                                        let mut next = *state.cinema_picture_audio.peek();
                                                        next.sound_preset = preset;
                                                        state.set_cinema_picture_audio(next, false);
                                                    },
                                                    "{preset.label()}"
                                                }
                                            }
                                        }
                                    }
                                }
                                p { class: "ps-caption", "{cfg.sound_preset.subtitle()}" }
                            }

                            div { class: "ps-slider-row",
                                div { class: "ps-slider-top",
                                    span { class: "ps-slider-lbl", "Penguat Volume" }
                                    span { class: "ps-slider-val tnum", "{cfg.volume_boost_pct}%" }
                                }
                                input {
                                    class: "ps-range",
                                    r#type: "range",
                                    min: "100",
                                    max: "200",
                                    step: "5",
                                    value: "{cfg.volume_boost_pct}",
                                    oninput: move |ev| {
                                        if let Ok(val) = ev.value().parse::<u16>() {
                                            let mut next = *state.cinema_picture_audio.peek();
                                            next.volume_boost_pct = val.clamp(100, 200);
                                            state.set_cinema_picture_audio(next, false);
                                        }
                                    },
                                }
                            }

                            if show_cors_notice {
                                div { class: "ps-amber-notice",
                                    SvgIcon { path: ICON_INFO, size: 13 }
                                    span { "Efek suara dilewati pada server ini agar audio tetap jernih." }
                                }
                            }

                            if !audio_tracks.is_empty() {
                                div { class: "ps-section",
                                    span { class: "ps-section-label", "Jalur Audio" }
                                    div { class: "ps-menu-list",
                                        for aud in audio_tracks.iter() {
                                            {
                                                let aid = aud.id.clone();
                                                let albl = aud.label.clone();
                                                let akind = aud.kind.clone();
                                                let is_act = aud.active;
                                                rsx! {
                                                    button {
                                                        key: "aud-{aid}",
                                                        r#type: "button",
                                                        class: if is_act { "ps-opt-row active" } else { "ps-opt-row" },
                                                        onclick: move |_| {
                                                            state.cinema_select_audio_track(&aid, &albl, &akind);
                                                            state.show_toast(format!("Audio: {albl}"));
                                                        },
                                                        span { class: "truncate", "{aud.label}" }
                                                        if is_act {
                                                            SvgIcon { path: ICON_CHECK, size: 14 }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            if provider != EmbedProviderId::Embedwave && is_non_en_original {
                                {
                                    let offset_key_ew =
                                        AppState::subtitle_offset_key(&item, EmbedProviderId::Embedwave);
                                    rsx! {
                                        button {
                                            r#type: "button",
                                            class: "ps-opt-row",
                                            onclick: move |_| {
                                                state.switch_cinema_provider(EmbedProviderId::Embedwave, true);
                                                state.cinema_sub_scale.set(1.0);
                                                let mut next_prefs = (state.prefs)();
                                                let cached_off = next_prefs.subtitle_offsets.get(&offset_key_ew).copied();
                                                state.cinema_sub_offset_sec.set(cached_off.unwrap_or(0.0));
                                                state.cinema_auto_sync_locked.set(cached_off.is_some());
                                                state.cinema_ai_sync_busy.set(false);
                                                state.cinema_ai_sync_attempts.set(0);
                                                state.cinema_ai_sync_cooldown_until_ms.set(0);
                                                if (state.selected_sub_id)().is_none()
                                                    && let Some(ext_indo) = (state.external_subs)()
                                                        .into_iter()
                                                        .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                                                        .or_else(|| (state.external_subs)().into_iter().next())
                                                {
                                                    let tmdb = (state.tmdb)();
                                                    let cached_stitched = paired_stitched_cues.peek().get(&ext_indo.id).cloned();
                                                    state.selected_sub_id.set(Some(ext_indo.id));
                                                    if let Some(cues) = cached_stitched {
                                                        state.active_sub_cues.set(cues);
                                                    } else if !ext_indo.url.is_empty() {
                                                        spawn(async move {
                                                            let parsed = tmdb.download_subtitle_cues(&ext_indo.url).await;
                                                            state.active_sub_cues.set(parsed);
                                                        });
                                                    }
                                                }
                                                next_prefs.preferred_provider = EmbedProviderId::Embedwave;
                                                state.save_prefs(next_prefs);
                                                state.show_toast("Beralih ke Server 4 (Multi-Audio)");
                                                on_close.call(());
                                            },
                                            span { class: "truncate", "Dub salah? Pakai Server 4 (Multi-Audio)" }
                                            SvgIcon { path: ICON_CHEVRON_RIGHT, size: 14 }
                                        }
                                    }
                                }
                            }
                        }
                    },

                    SettingsPage::LiveChat => rsx! {
                        div { class: "ps-sub-stack",
                            div { class: "ps-toggle-row",
                                div { class: "ps-toggle-copy",
                                    span { class: "ps-toggle-title", "Aktifkan Live Chat" }
                                    span { class: "ps-toggle-desc", "Pintasan L untuk nyala/mati · C untuk komentar" }
                                }
                                button {
                                    r#type: "button",
                                    role: "switch",
                                    "aria-checked": if lc_enabled { "true" } else { "false" },
                                    class: if lc_enabled { "wp-switch active" } else { "wp-switch" },
                                    onclick: move |_| state.toggle_live_chat_enabled(),
                                    span { class: "wp-switch-thumb" }
                                }
                            }

                            div { class: "ps-section",
                                span { class: "ps-section-label", "Posisi & Mode" }
                                div { class: "ps-pill-row is-wrap",
                                    for a in LiveChatAnchor::ALL {
                                        {
                                            let is_act = lc_enabled && lc_anchor == a;
                                            rsx! {
                                                button {
                                                    key: "lca-{a.as_str()}",
                                                    r#type: "button",
                                                    class: if is_act { "ps-pill active" } else { "ps-pill" },
                                                    onclick: move |_| state.set_live_chat_anchor(a),
                                                    "{a.short_label()}"
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            div { class: "ps-section",
                                span { class: "ps-section-label", "Riwayat Chat" }
                                div { class: "ps-pill-row",
                                    for sc in LiveChatHistoryScope::ALL {
                                        {
                                            let is_act = lc_scope == sc;
                                            let lbl = match sc {
                                                LiveChatHistoryScope::ReplaySynced => "Rekaman",
                                                LiveChatHistoryScope::AllHistory => "Semua",
                                                LiveChatHistoryScope::MineOnly => "Chat-ku",
                                            };
                                            rsx! {
                                                button {
                                                    key: "lcsc-{lbl}",
                                                    r#type: "button",
                                                    class: if is_act { "ps-pill active" } else { "ps-pill" },
                                                    onclick: move |_| state.cinema_live_chat_scope.set(sc),
                                                    "{lbl}"
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            div { class: "ps-slider-row",
                                div { class: "ps-slider-top",
                                    span { class: "ps-slider-lbl", "Transparansi" }
                                    span { class: "ps-slider-val tnum", "{prefs.live_chat_opacity_pct}%" }
                                }
                                input {
                                    class: "ps-range",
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

                            div { class: "ps-toggle-row",
                                div { class: "ps-toggle-copy",
                                    span { class: "ps-toggle-title", "Timestamp di Mode Rekaman" }
                                    span { class: "ps-toggle-desc", "Tampilkan detik adegan di samping chat" }
                                }
                                button {
                                    r#type: "button",
                                    role: "switch",
                                    "aria-checked": if prefs.live_chat_show_timestamps_in_replay { "true" } else { "false" },
                                    class: if prefs.live_chat_show_timestamps_in_replay { "wp-switch active" } else { "wp-switch" },
                                    onclick: move |_| {
                                        state.set_live_chat_show_ts_in_replay(
                                            !prefs.live_chat_show_timestamps_in_replay,
                                        );
                                    },
                                    span { class: "wp-switch-thumb" }
                                }
                            }
                        }
                    },

                    SettingsPage::Automation => rsx! {
                        div { class: "ps-sub-stack",
                            div { class: "ps-toggle-row",
                                div { class: "ps-toggle-copy",
                                    span { class: "ps-toggle-title", "Episode Berikutnya Otomatis" }
                                    span { class: "ps-toggle-desc", "Hitung mundur 5 detik saat credits muncul" }
                                }
                                button {
                                    r#type: "button",
                                    role: "switch",
                                    "aria-checked": if prefs.auto_next_episode { "true" } else { "false" },
                                    class: if prefs.auto_next_episode { "wp-switch active" } else { "wp-switch" },
                                    onclick: move |_| {
                                        let mut next = (state.prefs)();
                                        next.auto_next_episode = !next.auto_next_episode;
                                        state.save_prefs(next);
                                    },
                                    span { class: "wp-switch-thumb" }
                                }
                            }
                            div { class: "ps-toggle-row",
                                div { class: "ps-toggle-copy",
                                    span { class: "ps-toggle-title", "Lewati Intro Otomatis" }
                                    span { class: "ps-toggle-desc", "Lompati intro & rekap tanpa menekan tombol" }
                                }
                                button {
                                    r#type: "button",
                                    role: "switch",
                                    "aria-checked": if prefs.auto_skip_intro { "true" } else { "false" },
                                    class: if prefs.auto_skip_intro { "wp-switch active" } else { "wp-switch" },
                                    onclick: move |_| {
                                        let mut next = (state.prefs)();
                                        next.auto_skip_intro = !next.auto_skip_intro;
                                        state.save_prefs(next);
                                    },
                                    span { class: "wp-switch-thumb" }
                                }
                            }
                        }
                    },
                }
            }
        }
    }
}
