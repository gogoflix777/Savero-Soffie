use super::*;
use savero_core::models::SecondarySubtitlePosition;
use savero_core::subtitles::{
    CinemaExternalSubtitleTrack, CinemaSubtitleCue, canonical_language_name, nearby_dialogue_cues,
};
use std::collections::HashMap;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum SubPickerTab {
    Tracks,
    Sync,
    Style,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum SubPickerTarget {
    Primary,
    Secondary,
}

#[derive(Clone)]
struct LanguageBucket {
    code: String,
    name: String,
    short_name: String,
    count: usize,
}

fn display_language_name(code: &str) -> String {
    let base = canonical_language_name(code);
    if base == "Bahasa Lainnya" && code != "other" && !code.is_empty() {
        format!("{base} ({})", code.to_ascii_uppercase())
    } else {
        base.to_owned()
    }
}

fn compact_language_chip_name(code: &str, full_name: &str) -> String {
    match code {
        "id" => "Indonesia".to_owned(),
        "en" => "English".to_owned(),
        "ms" => "Melayu".to_owned(),
        "ja" => "Jepang".to_owned(),
        "ko" => "Korea".to_owned(),
        "zh" => "Mandarin".to_owned(),
        "th" => "Thai".to_owned(),
        "ar" => "Arab".to_owned(),
        "hi" => "Hindi".to_owned(),
        "vi" => "Vietnam".to_owned(),
        _ => full_name
            .split(" (")
            .next()
            .unwrap_or(full_name)
            .to_owned(),
    }
}

fn strip_cue_plain_line(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut in_tag = false;
    let mut in_brace = false;
    for ch in raw.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => in_tag = false,
            '{' => in_brace = true,
            '}' => in_brace = false,
            '\n' | '\r' | '\t' if !in_tag && !in_brace => out.push(' '),
            _ if !in_tag && !in_brace => out.push(ch),
            _ => {}
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn normalize_lang_code(raw_code: &str, fallback_label: &str) -> String {
    let lower = raw_code.trim().to_ascii_lowercase().replace('_', "-");
    let primary = lower.split('-').next().unwrap_or("");
    let mapped = match primary {
        "id" | "ind" | "in" => Some("id"),
        "en" | "eng" => Some("en"),
        "ms" | "msa" | "may" | "zsm" => Some("ms"),
        "ko" | "kor" => Some("ko"),
        "ja" | "jpn" => Some("ja"),
        "zh" | "zho" | "chi" => Some("zh"),
        "es" | "spa" => Some("es"),
        "fr" | "fra" | "fre" => Some("fr"),
        "de" | "deu" | "ger" => Some("de"),
        "it" | "ita" => Some("it"),
        "pt" | "por" | "pob" | "pb" => Some("pt"),
        "ru" | "rus" => Some("ru"),
        "th" | "tha" => Some("th"),
        "vi" | "vie" => Some("vi"),
        "ar" | "ara" => Some("ar"),
        "hi" | "hin" => Some("hi"),
        "nl" | "nld" | "dut" => Some("nl"),
        "tr" | "tur" => Some("tr"),
        "pl" | "pol" => Some("pl"),
        "sv" | "swe" => Some("sv"),
        "no" | "nor" | "nb" | "nn" => Some("no"),
        "da" | "dan" => Some("da"),
        "fi" | "fin" => Some("fi"),
        "cs" | "ces" | "cze" => Some("cs"),
        "hu" | "hun" => Some("hu"),
        "ro" | "ron" | "rum" => Some("ro"),
        "uk" | "ukr" => Some("uk"),
        "el" | "ell" | "gre" => Some("el"),
        "he" | "heb" | "iw" => Some("he"),
        "tl" | "tgl" | "fil" => Some("tl"),
        "bg" | "bul" => Some("bg"),
        "hr" | "hrv" | "scc" => Some("hr"),
        "sr" | "srp" => Some("sr"),
        "sk" | "slk" | "slo" => Some("sk"),
        "sl" | "slv" => Some("sl"),
        "fa" | "fas" | "per" => Some("fa"),
        "bn" | "ben" => Some("bn"),
        "ca" | "cat" => Some("ca"),
        "ka" | "kat" | "geo" => Some("ka"),
        "si" | "sin" => Some("si"),
        "br" | "bre" => Some("br"),
        "et" | "est" => Some("et"),
        "lv" | "lav" => Some("lv"),
        "lt" | "lit" => Some("lt"),
        "bs" | "bos" => Some("bs"),
        "sq" | "sqi" | "alb" => Some("sq"),
        "is" | "isl" | "ice" => Some("is"),
        "ta" | "tam" => Some("ta"),
        "te" | "tel" => Some("te"),
        "ur" | "urd" => Some("ur"),
        "mk" | "mkd" | "mac" => Some("mk"),
        "eu" | "eus" | "baq" => Some("eu"),
        "gl" | "glg" => Some("gl"),
        "hy" | "hye" | "arm" => Some("hy"),
        "kk" | "kaz" => Some("kk"),
        "ml" | "mal" => Some("ml"),
        "mr" | "mar" => Some("mr"),
        "my" | "mya" | "bur" => Some("my"),
        "km" | "khm" => Some("km"),
        "lo" | "lao" => Some("lo"),
        "mn" | "mon" => Some("mn"),
        "az" | "aze" => Some("az"),
        "uz" | "uzb" => Some("uz"),
        "af" | "afr" => Some("af"),
        "sw" | "swa" => Some("sw"),
        _ => None,
    };
    if let Some(code) = mapped {
        return code.to_owned();
    }

    let lbl = fallback_label.trim().to_ascii_lowercase();
    if lbl.contains("indones") || lbl.contains("bahasa id") {
        return "id".to_owned();
    }
    if lbl.contains("english") || lbl.contains("inggris") {
        return "en".to_owned();
    }
    if lbl.contains("melayu") || lbl.contains("malay") {
        return "ms".to_owned();
    }
    if lbl.contains("korea") || lbl.contains("한국") {
        return "ko".to_owned();
    }
    if lbl.contains("japan") || lbl.contains("jepang") || lbl.contains("日本") {
        return "ja".to_owned();
    }
    if lbl.contains("chinese") || lbl.contains("mandarin") || lbl.contains("中文") {
        return "zh".to_owned();
    }
    if lbl.contains("spanish") || lbl.contains("español") {
        return "es".to_owned();
    }
    if lbl.contains("french") || lbl.contains("français") {
        return "fr".to_owned();
    }
    if lbl.contains("german") || lbl.contains("deutsch") {
        return "de".to_owned();
    }
    if lbl.contains("portugu") {
        return "pt".to_owned();
    }
    if lbl.contains("italian") {
        return "it".to_owned();
    }
    if lbl.contains("thai") || lbl.contains("ไทย") {
        return "th".to_owned();
    }
    if lbl.contains("vietnam") || lbl.contains("tiếng việt") {
        return "vi".to_owned();
    }
    if lbl.contains("arab") {
        return "ar".to_owned();
    }
    if lbl.contains("hindi") {
        return "hi".to_owned();
    }
    if lbl.contains("russian") {
        return "ru".to_owned();
    }

    if !primary.is_empty() && primary.len() <= 4 && primary.chars().all(|c| c.is_ascii_alphabetic())
    {
        return primary.to_owned();
    }
    "other".to_owned()
}

fn lang_sort_rank(code: &str) -> u8 {
    match code {
        "id" => 0,
        "en" => 1,
        "ms" => 2,
        "ko" => 3,
        "ja" => 4,
        "other" => 250,
        _ => 100,
    }
}

fn external_source_badge(source: &str) -> (&'static str, &'static str) {
    match source {
        "vidfast" => ("Server A", "subm-src-badge is-vidfast"),
        "subsense" => ("Server C", "subm-src-badge is-subsense"),
        "paired" => ("Gabungan", "subm-src-badge is-paired"),
        _ => ("Server B", "subm-src-badge is-opensub"),
    }
}

fn matches_external_source_filter(source: &str, filter: &str) -> bool {
    match filter {
        "all" => true,
        "native" => false,
        "opensubtitles" => source == "opensubtitles" || source.is_empty() || source == "paired",
        "vidfast" => source == "vidfast" || source == "paired",
        "subsense" => source == "subsense" || source == "paired",
        _ => true,
    }
}

fn apply_stepper_nudge(
    mut state: AppState,
    mut manual_offset_editing: Signal<bool>,
    mut manual_offset_draft: Signal<String>,
    delta: f64,
) {
    if state.selected_sub_id.peek().is_none() {
        let vtt = state.cinema_captured_vtt_cues.peek().clone();
        if !vtt.is_empty() {
            state.active_sub_cues.set(vtt);
            state
                .selected_sub_id
                .set(Some("__ai_synced_native__".to_owned()));
        }
    }
    let next_off = (*state.cinema_sub_offset_sec.peek() + delta).clamp(-60.0, 60.0);
    state.set_cinema_sub_offset(next_off);
    manual_offset_editing.set(false);
    manual_offset_draft.set(format_offset_ms(next_off));
    state.cinema_ai_sync_busy.set(false);
    state.cinema_ai_sync_queued.set(false);
    state.cinema_ai_sync_pct.set(100);
    state.cinema_auto_sync_locked.set(true);
    state
        .cinema_auto_sync_status
        .set(format_offset_human_id(next_off));
}

fn commit_stepper_manual_input(
    mut state: AppState,
    mut manual_offset_editing: Signal<bool>,
    mut manual_offset_draft: Signal<String>,
) {
    manual_offset_editing.set(false);
    let raw = manual_offset_draft();
    if let Some(parsed) = parse_manual_offset_input(&raw) {
        if state.selected_sub_id.peek().is_none() && parsed.abs() >= 0.001 {
            let vtt = state.cinema_captured_vtt_cues.peek().clone();
            if !vtt.is_empty() {
                state.active_sub_cues.set(vtt);
                state
                    .selected_sub_id
                    .set(Some("__ai_synced_native__".to_owned()));
            }
        }
        state.set_cinema_sub_offset(parsed);
        manual_offset_draft.set(format_offset_ms(parsed));
        state.cinema_ai_sync_busy.set(false);
        state.cinema_ai_sync_queued.set(false);
        state.cinema_ai_sync_pct.set(100);
        state.cinema_auto_sync_locked.set(true);
        state
            .cinema_auto_sync_status
            .set(format_offset_human_id(parsed));
        state.show_toast(format_offset_toast_id(parsed));
    } else {
        manual_offset_draft.set(format_offset_ms(*state.cinema_sub_offset_sec.peek()));
    }
}

/// Compact Borderless 3-Tab Subtitle Settings Popover (`Subtitle | Sinkronisasi | Tampilan`).
/// Designed so 60%+ of the video stays uncovered while tweaking sync, with zero-math symptom-first
/// timing controls, calm AI sync status, full language names, and live appearance preview.
#[component]
pub(super) fn CinemaMultiColSubtitlePicker(
    initial_tab: SubPickerTab,
    user_disabled_sub: Signal<bool>,
    paired_stitched_cues: Signal<HashMap<String, Vec<CinemaSubtitleCue>>>,
    sub_source_filter: Signal<String>,
    on_select_external: EventHandler<CinemaExternalSubtitleTrack>,
    on_trigger_ai_sync: EventHandler<()>,
    on_translate_sub: EventHandler<()>,
    on_close: EventHandler<()>,
) -> Element {
    let mut state = use_context::<AppState>();
    let mut user_disabled_sub = user_disabled_sub;
    let mut sub_source_filter = sub_source_filter;

    let mut active_tab = use_signal(move || initial_tab);
    let mut target = use_signal(|| SubPickerTarget::Primary);
    let mut lang_drawer_open = use_signal(|| false);
    let mut lang_search = use_signal(String::new);
    let mut selected_lang = use_signal(String::new);
    let mut manual_offset_editing = use_signal(|| false);
    let mut manual_offset_draft =
        use_signal(move || format_offset_ms(*state.cinema_sub_offset_sec.peek()));
    let mut advanced_open = use_signal(|| false);
    let mut borrow_ep = use_signal(move || {
        state
            .active_playback
            .peek()
            .as_ref()
            .map(|p| p.episode.max(1))
            .unwrap_or(1)
    });
    let mut borrow_busy = use_signal(|| false);

    // Sync initial_tab when parent switches popover target (e.g. clicking HUD sync pill vs CC icon)
    let mut last_prop_tab = use_signal(move || initial_tab);
    if last_prop_tab() != initial_tab {
        last_prop_tab.set(initial_tab);
        active_tab.set(initial_tab);
    }

    let current_tab = active_tab();
    let active_target = target();
    let prefs = (state.prefs)();
    let active_item_opt = (state.active_playback)();
    let is_series_item = active_item_opt
        .as_ref()
        .is_some_and(|p| p.media_type != CinemaMediaType::Movie);
    let native_subs = (state.cinema_native_subs)();
    let external_subs = (state.external_subs)();
    let selected_sub = (state.selected_sub_id)();
    let secondary_sub_id = (state.secondary_sub_id)();
    let cur_sec = (state.cinema_current_sec)();
    let sub_offset = (state.cinema_sub_offset_sec)();
    let sub_scale = (state.cinema_sub_scale)();
    let auto_sync_status = (state.cinema_auto_sync_status)();
    let auto_sync_locked = (state.cinema_auto_sync_locked)();
    let ai_sync_busy = (state.cinema_ai_sync_busy)();
    let ai_sync_queued = (state.cinema_ai_sync_queued)();
    let ai_sync_pct = (state.cinema_ai_sync_pct)();
    let ai_sync_lang = (state.cinema_ai_sync_lang)();
    let ai_sync_mismatch = (state.cinema_ai_sync_mismatch)();
    let ai_sync_transcript = (state.cinema_ai_sync_transcript)();
    let sub_translating = (state.cinema_sub_translating)();
    let ai_sync_in_flight = (ai_sync_busy || ai_sync_queued) && !auto_sync_locked;
    let cloud_rec_now = (state.cinema_cloud_sub_sync)();
    let stitched_keys: std::collections::HashSet<String> =
        paired_stitched_cues.read().keys().cloned().collect();

    let (nearby_rows, has_translatable_cues) = {
        let active_cues = state.active_sub_cues.read();
        let vtt_cues = state.cinema_captured_vtt_cues.read();
        let slice = if !active_cues.is_empty() {
            active_cues.as_slice()
        } else {
            vtt_cues.as_slice()
        };
        let rows: Vec<(usize, f64, String, bool)> =
            nearby_dialogue_cues(slice, cur_sec, sub_offset, sub_scale, 5)
                .into_iter()
                .map(|(idx, cue, is_active)| {
                    (idx, cue.start, strip_cue_plain_line(&cue.text), is_active)
                })
                .collect();
        let can_translate = !active_cues.is_empty() || !vtt_cues.is_empty();
        (rows, can_translate)
    };

    // Build deduplicated language buckets across native (Primary only) + external tracks
    let mut lang_counts: HashMap<String, usize> = HashMap::new();
    if active_target == SubPickerTarget::Primary {
        for ns in &native_subs {
            let code = normalize_lang_code(&ns.lang, &ns.label);
            *lang_counts.entry(code).or_insert(0) += 1;
        }
    }
    for tr in &external_subs {
        let code = normalize_lang_code(&tr.language_code, &tr.label);
        *lang_counts.entry(code).or_insert(0) += 1;
    }

    let mut lang_buckets: Vec<LanguageBucket> = lang_counts
        .into_iter()
        .map(|(code, count)| {
            let name = display_language_name(&code);
            let short_name = compact_language_chip_name(&code, &name);
            LanguageBucket {
                code,
                name,
                short_name,
                count,
            }
        })
        .collect();
    lang_buckets.sort_by(|a, b| {
        lang_sort_rank(&a.code)
            .cmp(&lang_sort_rank(&b.code))
            .then_with(|| a.name.to_ascii_lowercase().cmp(&b.name.to_ascii_lowercase()))
            .then_with(|| a.code.cmp(&b.code))
    });

    let active_track_lang: Option<String> = match active_target {
        SubPickerTarget::Primary => selected_sub
            .as_deref()
            .and_then(|sid| external_subs.iter().find(|t| t.id == sid))
            .map(|t| normalize_lang_code(&t.language_code, &t.label))
            .or_else(|| {
                native_subs
                    .iter()
                    .find(|n| n.showing)
                    .map(|n| normalize_lang_code(&n.lang, &n.label))
            }),
        SubPickerTarget::Secondary => secondary_sub_id
            .as_deref()
            .and_then(|sid| external_subs.iter().find(|t| t.id == sid))
            .map(|t| normalize_lang_code(&t.language_code, &t.label)),
    };

    let default_lang = active_track_lang
        .clone()
        .filter(|code| lang_buckets.iter().any(|b| b.code == *code))
        .or_else(|| {
            lang_buckets
                .iter()
                .find(|b| b.code == "id")
                .map(|b| b.code.clone())
        })
        .or_else(|| lang_buckets.first().map(|b| b.code.clone()))
        .unwrap_or_default();

    let chosen_lang_sig = selected_lang();
    let effective_lang = if !chosen_lang_sig.is_empty()
        && lang_buckets.iter().any(|b| b.code == chosen_lang_sig)
    {
        chosen_lang_sig
    } else {
        default_lang
    };

    // Quick-access top 3 languages (always ensuring effective_lang is visible as a chip!)
    let mut quick_langs: Vec<LanguageBucket> = lang_buckets.iter().take(3).cloned().collect();
    if !effective_lang.is_empty()
        && !quick_langs.iter().any(|b| b.code == effective_lang)
        && let Some(active_bucket) = lang_buckets.iter().find(|b| b.code == effective_lang)
    {
        if quick_langs.len() >= 3 {
            quick_langs.pop();
        }
        quick_langs.push(active_bucket.clone());
    }
    let extra_lang_count = lang_buckets.len().saturating_sub(quick_langs.len());

    let search_q = lang_search().trim().to_ascii_lowercase();
    let visible_langs: Vec<LanguageBucket> = lang_buckets
        .iter()
        .filter(|b| {
            search_q.is_empty()
                || b.name.to_ascii_lowercase().contains(&search_q)
                || b.short_name.to_ascii_lowercase().contains(&search_q)
                || b.code.contains(&search_q)
        })
        .cloned()
        .collect();

    let raw_src_flt = sub_source_filter();
    let effective_src_flt = if active_target == SubPickerTarget::Secondary && raw_src_flt == "native"
    {
        "all".to_owned()
    } else {
        raw_src_flt
    };

    let filtered_native: Vec<NativeSubtitleTrack> = if active_target == SubPickerTarget::Primary
        && (effective_src_flt == "all" || effective_src_flt == "native")
    {
        native_subs
            .iter()
            .filter(|ns| {
                effective_lang.is_empty()
                    || normalize_lang_code(&ns.lang, &ns.label) == effective_lang
            })
            .cloned()
            .collect()
    } else {
        Vec::new()
    };

    let filtered_external: Vec<CinemaExternalSubtitleTrack> = external_subs
        .iter()
        .filter(|tr| {
            (effective_lang.is_empty()
                || normalize_lang_code(&tr.language_code, &tr.label) == effective_lang)
                && matches_external_source_filter(&tr.source, &effective_src_flt)
        })
        .cloned()
        .collect();

    let is_target_off = match active_target {
        SubPickerTarget::Primary => {
            selected_sub.is_none() && !native_subs.iter().any(|t| t.showing)
        }
        SubPickerTarget::Secondary => secondary_sub_id.is_none(),
    };

    let primary_sub_active = selected_sub.is_some() || native_subs.iter().any(|t| t.showing);
    let ai_is_done =
        auto_sync_locked && primary_sub_active && ai_sync_pct >= 100 && !ai_sync_mismatch;

    let visible_track_count = filtered_native.len() + filtered_external.len();
    let effective_lang_heading = if effective_lang.is_empty() {
        "Daftar Track".to_owned()
    } else {
        display_language_name(&effective_lang)
    };

    let source_tabs: &[(&str, &str)] = match active_target {
        SubPickerTarget::Primary => &[
            ("all", "Semua"),
            ("native", "Bawaan"),
            ("vidfast", "Server A"),
            ("opensubtitles", "Server B"),
            ("subsense", "Server C"),
        ],
        SubPickerTarget::Secondary => &[
            ("all", "Semua"),
            ("vidfast", "Server A"),
            ("opensubtitles", "Server B"),
            ("subsense", "Server C"),
        ],
    };

    let tab_index: usize = match current_tab {
        SubPickerTab::Tracks => 0,
        SubPickerTab::Sync => 1,
        SubPickerTab::Style => 2,
    };

    let human_offset_label = format_offset_human_id(sub_offset);
    let human_offset_sub = if sub_offset.abs() < 0.0005 {
        "Klik untuk ketik angka manual"
    } else if sub_offset < 0.0 {
        "Subtitle muncul lebih lambat"
    } else {
        "Subtitle muncul lebih cepat"
    };
    let can_reset_timing = sub_offset.abs() >= 0.001 || (sub_scale - 1.0).abs() >= 0.0005;

    let ai_done_title = if !auto_sync_status.is_empty() {
        auto_sync_status.clone()
    } else {
        "Subtitle tersinkronisasi".to_owned()
    };
    let ai_done_detail = if let Some(ref lang_l) = ai_sync_lang {
        if cloud_rec_now.is_some() {
            format!("Audio {lang_l}, tersimpan otomatis")
        } else {
            format!("Deteksi audio {lang_l}")
        }
    } else if let Some(ref rec) = cloud_rec_now {
        rec.badge_label()
    } else {
        "Timing sudah menyesuaikan audio".to_owned()
    };

    // Mini preview styles for Tab `Tampilan`
    let prev_app = &prefs.subtitle_appearance;
    let prev_sec = &prefs.secondary_subtitle_appearance;
    let prev_primary_px = ((f32::from(prev_app.font_size_px) * 0.62).round() as u8).clamp(13, 21);
    let prev_primary_bg = if prev_app.bg_opacity_pct >= 5 {
        format!(
            "background: rgba(8, 8, 12, {:.2}); padding: 3px 9px; border-radius: 6px;",
            f32::from(prev_app.bg_opacity_pct) / 100.0
        )
    } else {
        String::new()
    };
    let prev_primary_shadow = if prev_app.bg_opacity_pct >= 5 {
        "text-shadow: 0 1px 2px rgba(0,0,0,0.85);"
    } else if prev_app.edge_style == "outline" || prev_app.edge_style == "uniform" {
        "text-shadow: -1.5px -1.5px 0 #000, 1.5px -1.5px 0 #000, -1.5px 1.5px 0 #000, 1.5px 1.5px 0 #000, 0 2px 6px rgba(0,0,0,0.9);"
    } else {
        "text-shadow: 0 2px 4px rgba(0,0,0,0.95), 0 0 2px rgba(0,0,0,0.95);"
    };
    let prev_primary_style = format!(
        "font-size:{prev_primary_px}px; color:{}; {prev_primary_bg} {prev_primary_shadow}",
        prev_app.text_color
    );
    let prev_sec_px =
        ((f32::from(prev_primary_px) * (f32::from(prev_sec.font_scale_pct) / 100.0)).round() as u8)
            .clamp(11, 18);
    let prev_sec_style = format!(
        "font-size:{prev_sec_px}px; color:{}; text-shadow: 0 2px 4px rgba(0,0,0,0.95), 0 0 2px rgba(0,0,0,0.9);",
        prev_sec.text_color
    );

    rsx! {
        div {
            class: "pro-popover subp-popover anim-modal",
            onclick: move |ev| ev.stop_propagation(),

            // 1. Calm Borderless Header: 3-Tab Segmented Nav + Close
            div { class: "subp-head",
                div { class: "subp-nav",
                    div {
                        class: "subp-nav-indicator",
                        style: "transform: translate3d(calc({tab_index} * 100%), 0, 0);",
                    }
                    button {
                        class: if current_tab == SubPickerTab::Tracks {
                            "subp-nav-btn active"
                        } else {
                            "subp-nav-btn"
                        },
                        r#type: "button",
                        onclick: move |_| active_tab.set(SubPickerTab::Tracks),
                        "Subtitle"
                    }
                    button {
                        class: if current_tab == SubPickerTab::Sync {
                            "subp-nav-btn active"
                        } else {
                            "subp-nav-btn"
                        },
                        r#type: "button",
                        onclick: move |_| active_tab.set(SubPickerTab::Sync),
                        span { "Sinkronisasi" }
                        if ai_sync_in_flight {
                            span { class: "subp-nav-dot syncing" }
                        } else if ai_sync_mismatch {
                            span { class: "subp-nav-dot warn" }
                        } else if ai_is_done {
                            span { class: "subp-nav-dot ok" }
                        }
                    }
                    button {
                        class: if current_tab == SubPickerTab::Style {
                            "subp-nav-btn active"
                        } else {
                            "subp-nav-btn"
                        },
                        r#type: "button",
                        onclick: move |_| active_tab.set(SubPickerTab::Style),
                        "Tampilan"
                    }
                }

                button {
                    class: "subp-close-btn",
                    r#type: "button",
                    title: "Tutup",
                    onclick: move |_| on_close.call(()),
                    SvgIcon { path: ICON_CLOSE, size: 14 }
                }
            }

            // 2. Active Tab Body
            match current_tab {
                SubPickerTab::Tracks => rsx! {
                    div { class: "subp-body",
                        // Compact Target Row: Utama / Tambahan + Matikan
                        div { class: "subp-target-row",
                            div { class: "subp-target-seg",
                                button {
                                    class: if active_target == SubPickerTarget::Primary {
                                        "subp-target-btn active"
                                    } else {
                                        "subp-target-btn"
                                    },
                                    r#type: "button",
                                    onclick: move |_| {
                                        target.set(SubPickerTarget::Primary);
                                        selected_lang.set(String::new());
                                        lang_drawer_open.set(false);
                                    },
                                    "Utama"
                                }
                                button {
                                    class: if active_target == SubPickerTarget::Secondary {
                                        "subp-target-btn active"
                                    } else {
                                        "subp-target-btn"
                                    },
                                    r#type: "button",
                                    onclick: move |_| {
                                        target.set(SubPickerTarget::Secondary);
                                        selected_lang.set(String::new());
                                        lang_drawer_open.set(false);
                                        if sub_source_filter.peek().as_str() == "native" {
                                            sub_source_filter.set("all".to_owned());
                                        }
                                    },
                                    span { "Tambahan" }
                                    if secondary_sub_id.is_some() {
                                        span { class: "subp-live-dot" }
                                    }
                                }
                            }

                            button {
                                class: if is_target_off {
                                    "subp-off-pill active"
                                } else {
                                    "subp-off-pill"
                                },
                                r#type: "button",
                                onclick: move |_| {
                                    match active_target {
                                        SubPickerTarget::Primary => {
                                            user_disabled_sub.set(true);
                                            state.cinema_select_native_sub(-1, "Off");
                                            state.selected_sub_id.set(None);
                                            state.active_sub_cues.set(Vec::new());
                                            state.show_toast("Subtitle utama dimatikan");
                                        }
                                        SubPickerTarget::Secondary => {
                                            state.clear_secondary_subtitle();
                                            state.show_toast("Subtitle tambahan dimatikan");
                                        }
                                    }
                                },
                                if is_target_off {
                                    SvgIcon { path: ICON_CHECK, size: 12 }
                                }
                                span { "Matikan" }
                            }
                        }

                        // Language Quick Chips OR Expandable Full Searchable Language List
                        if lang_drawer_open() {
                            div { class: "subp-lang-drawer",
                                div { class: "subp-lang-drawer-head",
                                    div { class: "subp-search-box",
                                        SvgIcon { path: ICON_SEARCH, size: 13 }
                                        input {
                                            class: "subp-search-input",
                                            r#type: "text",
                                            placeholder: "Cari bahasa...",
                                            value: "{lang_search()}",
                                            oninput: move |ev| lang_search.set(ev.value()),
                                        }
                                        if !lang_search().is_empty() {
                                            button {
                                                class: "subp-search-clear",
                                                r#type: "button",
                                                title: "Bersihkan",
                                                onclick: move |_| lang_search.set(String::new()),
                                                SvgIcon { path: ICON_CLOSE, size: 11 }
                                            }
                                        }
                                    }
                                    button {
                                        class: "subp-drawer-back",
                                        r#type: "button",
                                        onclick: move |_| {
                                            lang_drawer_open.set(false);
                                            lang_search.set(String::new());
                                        },
                                        "Selesai"
                                    }
                                }

                                div { class: "subp-lang-list",
                                    if visible_langs.is_empty() {
                                        div { class: "subp-empty", "Bahasa tidak ditemukan." }
                                    } else {
                                        for bucket in visible_langs.into_iter() {
                                            {
                                                let code_click = bucket.code.clone();
                                                let is_sel = bucket.code == effective_lang;
                                                let is_playing = active_track_lang.as_deref()
                                                    == Some(bucket.code.as_str());
                                                rsx! {
                                                    button {
                                                        key: "subp-lang-{bucket.code}",
                                                        class: if is_sel {
                                                            "subp-lang-row active"
                                                        } else {
                                                            "subp-lang-row"
                                                        },
                                                        r#type: "button",
                                                        onclick: move |_| {
                                                            selected_lang.set(code_click.clone());
                                                            lang_drawer_open.set(false);
                                                            lang_search.set(String::new());
                                                        },
                                                        span { class: "subp-lang-name truncate", "{bucket.name}" }
                                                        div { class: "subp-lang-right",
                                                            if is_playing {
                                                                span { class: "subp-lang-active-dot" }
                                                            }
                                                            span { class: "subp-lang-count tnum", "{bucket.count}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            // Quick top-3 language chips + "Lainnya" drawer toggle
                            div { class: "subp-lang-strip",
                                for bucket in quick_langs.into_iter() {
                                    {
                                        let code_click = bucket.code.clone();
                                        let is_sel = bucket.code == effective_lang;
                                        let is_playing = active_track_lang.as_deref()
                                            == Some(bucket.code.as_str());
                                        rsx! {
                                            button {
                                                key: "subp-qlang-{bucket.code}",
                                                class: if is_sel {
                                                    "subp-lang-chip active"
                                                } else {
                                                    "subp-lang-chip"
                                                },
                                                r#type: "button",
                                                title: "{bucket.name} ({bucket.count} track)",
                                                onclick: move |_| selected_lang.set(code_click.clone()),
                                                if is_playing && !is_sel {
                                                    span { class: "subp-lang-active-dot" }
                                                }
                                                span { class: "truncate", "{bucket.short_name}" }
                                                span { class: "subp-chip-cnt tnum", "{bucket.count}" }
                                            }
                                        }
                                    }
                                }
                                if extra_lang_count > 0 || lang_buckets.len() > 3 {
                                    button {
                                        class: "subp-lang-more",
                                        r#type: "button",
                                        title: "Lihat semua bahasa",
                                        onclick: move |_| lang_drawer_open.set(true),
                                        span { "+{extra_lang_count}" }
                                        SvgIcon { path: ICON_CHEVRON_DOWN, size: 12 }
                                    }
                                }
                            }

                            // Single-Row Source Filter + Track Count
                            div { class: "subp-src-bar",
                                div { class: "subp-src-pills",
                                    for (sk, slbl) in source_tabs {
                                        {
                                            let key_owned = (*sk).to_owned();
                                            let active = effective_src_flt == *sk;
                                            rsx! {
                                                button {
                                                    key: "subp-src-{sk}",
                                                    class: if active {
                                                        "subp-src-pill active"
                                                    } else {
                                                        "subp-src-pill"
                                                    },
                                                    r#type: "button",
                                                    onclick: move |_| sub_source_filter.set(key_owned.clone()),
                                                    "{slbl}"
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            div { class: "subp-list-meta",
                                span { class: "subp-list-heading truncate", "{effective_lang_heading}" }
                                span { class: "subp-list-count tnum", "{visible_track_count} track" }
                            }

                            // Scrollable Track List
                            div { class: "subp-track-list",
                                for ns in filtered_native.iter() {
                                    {
                                        let idx = ns.index;
                                        let lbl = ns.label.clone();
                                        let lbl_click = ns.label.clone();
                                        let is_on = ns.showing
                                            && (selected_sub.is_none()
                                                || selected_sub.as_deref()
                                                    == Some("__ai_synced_native__"));
                                        rsx! {
                                            button {
                                                key: "subp-nat-{idx}",
                                                class: if is_on {
                                                    "subp-track-row active"
                                                } else {
                                                    "subp-track-row"
                                                },
                                                r#type: "button",
                                                title: "{lbl}",
                                                onclick: move |_| {
                                                    user_disabled_sub.set(false);
                                                    state.cinema_select_native_sub(idx, &lbl_click);
                                                    state.show_toast(format!("Subtitle: {lbl_click}"));
                                                },
                                                div { class: "subp-track-main",
                                                    span { class: "subp-track-title truncate", "{lbl}" }
                                                    div { class: "subp-track-tags",
                                                        span { class: "subp-tag is-native", "Bawaan" }
                                                    }
                                                }
                                                if is_on {
                                                    span { class: "subp-track-check",
                                                        SvgIcon { path: ICON_CHECK, size: 14 }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                for tr in filtered_external.iter() {
                                    {
                                        let tid = tr.id.clone();
                                        let tr_click = tr.clone();
                                        let primary_title = tr
                                            .file_name
                                            .as_deref()
                                            .map(str::trim)
                                            .filter(|s| !s.is_empty())
                                            .unwrap_or(tr.label.as_str())
                                            .to_owned();
                                        let (src_lbl, _src_cls) = external_source_badge(&tr.source);
                                        let is_sel = match active_target {
                                            SubPickerTarget::Primary => {
                                                selected_sub.as_deref() == Some(tid.as_str())
                                            }
                                            SubPickerTarget::Secondary => {
                                                secondary_sub_id.as_deref() == Some(tid.as_str())
                                            }
                                        };
                                        let is_match = tr.match_score >= 35;
                                        let is_hi = tr.is_hearing_impaired;
                                        let is_cached_paired = stitched_keys.contains(&tid);
                                        rsx! {
                                            button {
                                                key: "subp-ext-{tid}",
                                                class: if is_sel {
                                                    "subp-track-row active"
                                                } else {
                                                    "subp-track-row"
                                                },
                                                r#type: "button",
                                                title: "{primary_title}",
                                                onclick: move |_| {
                                                    match active_target {
                                                        SubPickerTarget::Primary => {
                                                            user_disabled_sub.set(false);
                                                            on_select_external.call(tr_click.clone());
                                                        }
                                                        SubPickerTarget::Secondary => {
                                                            state.select_secondary_subtitle(tr_click.clone());
                                                        }
                                                    }
                                                },
                                                div { class: "subp-track-main",
                                                    span { class: "subp-track-title truncate", "{primary_title}" }
                                                    div { class: "subp-track-tags",
                                                        span { class: "subp-tag", "{src_lbl}" }
                                                        if is_match {
                                                            span { class: "subp-tag is-match", "Cocok" }
                                                        }
                                                        if is_hi {
                                                            span { class: "subp-tag is-hi", "HI" }
                                                        }
                                                        if is_cached_paired {
                                                            span { class: "subp-tag is-ready", "Siap" }
                                                        }
                                                    }
                                                }
                                                if is_sel {
                                                    span { class: "subp-track-check",
                                                        SvgIcon { path: ICON_CHECK, size: 14 }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                if filtered_native.is_empty() && filtered_external.is_empty() {
                                    div { class: "subp-empty",
                                        if lang_buckets.is_empty() {
                                            "Memuat daftar subtitle..."
                                        } else {
                                            "Tidak ada track di sumber ini."
                                        }
                                    }
                                }
                            }

                            // Quiet Translate Action Footer
                            if active_target == SubPickerTarget::Primary && has_translatable_cues {
                                button {
                                    class: if sub_translating {
                                        "subp-translate-btn busy"
                                    } else {
                                        "subp-translate-btn"
                                    },
                                    r#type: "button",
                                    disabled: sub_translating,
                                    onclick: move |_| on_translate_sub.call(()),
                                    if sub_translating {
                                        span { class: "pro-mini-spin" }
                                        span { "Menerjemahkan ke Indonesia..." }
                                    } else {
                                        SvgIcon { path: ICON_TRANSLATE, size: 14 }
                                        span { "Terjemahkan ke Indonesia" }
                                    }
                                }
                            }
                        }
                    }
                },

                SubPickerTab::Sync => rsx! {
                    div { class: "subp-body subp-sync-body",
                        // 1. Calm AI Auto-Sync Card (adapts tone: running / done / mismatch / ready)
                        if ai_sync_in_flight {
                            div { class: "subp-ai-card is-running",
                                div { class: "subp-ai-top",
                                    span { class: "pro-mini-spin" }
                                    div { class: "subp-ai-copy",
                                        span { class: "subp-ai-title truncate",
                                            if auto_sync_status.is_empty() {
                                                "Menyinkronkan audio..."
                                            } else {
                                                "{auto_sync_status}"
                                            }
                                        }
                                        span { class: "subp-ai-sub",
                                            "Berjalan di latar, panel ini boleh ditutup"
                                        }
                                    }
                                    span { class: "subp-ai-pct tnum", "{ai_sync_pct.clamp(8, 98)}%" }
                                    button {
                                        class: "subp-ai-cancel",
                                        r#type: "button",
                                        title: "Batalkan sinkronisasi",
                                        onclick: move |_| state.cinema_cancel_ai_sync(),
                                        SvgIcon { path: ICON_CLOSE, size: 12 }
                                    }
                                }
                                div { class: "subp-ai-track",
                                    div {
                                        class: "subp-ai-fill",
                                        style: "width:{ai_sync_pct.clamp(8, 98)}%;",
                                    }
                                }
                            }
                        } else if ai_sync_mismatch {
                            div { class: "subp-ai-card is-warn",
                                div { class: "subp-ai-copy",
                                    span { class: "subp-ai-title warn",
                                        "Subtitle tidak cocok dengan dialog"
                                    }
                                    if !ai_sync_transcript.trim().is_empty() {
                                        span { class: "subp-ai-quote clamp-2",
                                            "“{ai_sync_transcript.trim()}”"
                                        }
                                    }
                                }
                                div { class: "subp-warn-actions",
                                    button {
                                        class: "subp-quiet-btn",
                                        r#type: "button",
                                        disabled: sub_translating,
                                        onclick: move |_| on_translate_sub.call(()),
                                        SvgIcon { path: ICON_TRANSLATE, size: 13 }
                                        span {
                                            if sub_translating {
                                                "Menerjemahkan..."
                                            } else {
                                                "Terjemahkan Sub English"
                                            }
                                        }
                                    }
                                    button {
                                        class: "subp-quiet-btn",
                                        r#type: "button",
                                        onclick: move |_| on_trigger_ai_sync.call(()),
                                        "Coba Ulang"
                                    }
                                }
                            }
                        } else if ai_is_done {
                            div { class: "subp-ai-card is-done",
                                div { class: "subp-ai-top",
                                    svg {
                                        class: "ai-sync-check-svg",
                                        width: "16",
                                        height: "16",
                                        view_box: "0 0 16 16",
                                        fill: "none",
                                        path {
                                            class: "ai-sync-check-path",
                                            d: "M3.5 8.3L6.6 11.4L12.6 4.9",
                                            stroke: "#34C770",
                                            stroke_width: "2",
                                            stroke_linecap: "round",
                                            stroke_linejoin: "round",
                                        }
                                    }
                                    div { class: "subp-ai-copy",
                                        span { class: "subp-ai-title ok truncate", "{ai_done_title}" }
                                        span { class: "subp-ai-sub truncate", "{ai_done_detail}" }
                                    }
                                    button {
                                        class: "subp-quiet-btn",
                                        r#type: "button",
                                        title: "Jalankan sinkronisasi audio ulang",
                                        onclick: move |_| on_trigger_ai_sync.call(()),
                                        "Ulangi"
                                    }
                                }
                            }
                        } else {
                            div { class: "subp-ai-card",
                                button {
                                    class: "subp-ai-cta",
                                    r#type: "button",
                                    onclick: move |_| on_trigger_ai_sync.call(()),
                                    SvgIcon { path: ICON_AUDIO_SYNC, size: 15 }
                                    span { "Sinkronkan Otomatis dengan Audio" }
                                }
                                span { class: "subp-ai-sub",
                                    "Mendukung semua bahasa audio (Jepang, Korea, Inggris, dll.)"
                                }
                            }
                        }

                        // 2. Zero-Confusion Symptom-First Manual Timing Card
                        div { class: "subp-timing-card",
                            // Live Human-Readable Readout + Click-to-Type + Reset
                            div { class: "subp-timing-head",
                                if manual_offset_editing() {
                                    div { class: "subp-manual-edit-wrap",
                                        input {
                                            class: "subp-manual-input tnum",
                                            r#type: "text",
                                            autofocus: true,
                                            value: "{manual_offset_draft()}",
                                            placeholder: "Contoh: -0.5 atau +250ms",
                                            oninput: move |ev| {
                                                manual_offset_draft.set(ev.value());
                                            },
                                            onblur: move |_| {
                                                commit_stepper_manual_input(
                                                    state,
                                                    manual_offset_editing,
                                                    manual_offset_draft,
                                                );
                                            },
                                            onkeydown: move |ev| {
                                                if ev.key() == Key::Enter {
                                                    commit_stepper_manual_input(
                                                        state,
                                                        manual_offset_editing,
                                                        manual_offset_draft,
                                                    );
                                                } else if ev.key() == Key::Escape {
                                                    manual_offset_editing.set(false);
                                                    manual_offset_draft.set(format_offset_ms(
                                                        *state.cinema_sub_offset_sec.peek(),
                                                    ));
                                                }
                                            },
                                        }
                                        span { class: "subp-manual-hint",
                                            "Negatif = tunda, positif = percepat (Enter simpan)"
                                        }
                                    }
                                } else {
                                    button {
                                        class: "subp-readout-btn",
                                        r#type: "button",
                                        title: "Klik untuk ketik offset manual (detik atau ms)",
                                        onclick: move |_| {
                                            manual_offset_editing.set(true);
                                            manual_offset_draft.set(format_offset_ms(
                                                *state.cinema_sub_offset_sec.peek(),
                                            ));
                                        },
                                        span {
                                            class: if sub_offset.abs() < 0.0005 {
                                                "subp-readout-val tnum is-zero"
                                            } else {
                                                "subp-readout-val tnum"
                                            },
                                            "{human_offset_label}"
                                        }
                                        span { class: "subp-readout-sub", "{human_offset_sub}" }
                                    }
                                }

                                button {
                                    class: "subp-reset-btn",
                                    r#type: "button",
                                    disabled: !can_reset_timing,
                                    title: "Reset timing ke Pas (\\)",
                                    onclick: move |_| {
                                        state.set_cinema_sub_offset(0.0);
                                        state.cinema_sub_scale.set(1.0);
                                        manual_offset_editing.set(false);
                                        manual_offset_draft.set("0.000s".to_owned());
                                        if state.selected_sub_id.peek().as_deref()
                                            == Some("__ai_synced_native__")
                                        {
                                            state.selected_sub_id.set(None);
                                            state.active_sub_cues.set(Vec::new());
                                        }
                                        state.cinema_auto_sync_status.set("Pas".to_owned());
                                        state.show_toast(format_offset_toast_id(0.0));
                                    },
                                    SvgIcon { path: ICON_ROTATE_CCW, size: 12 }
                                    span { "Reset" }
                                }
                            }

                            // Two Explicit Symptom-Based Columns (Zero Mental Math!)
                            div { class: "subp-symptom-grid",
                                // LEFT: Subtitle appears BEFORE speech -> DELAY (negative offset)
                                div { class: "subp-symptom-col",
                                    div { class: "subp-symptom-head",
                                        span { class: "subp-symptom-q", "Sub muncul duluan" }
                                        span { class: "subp-symptom-act", "Tunda (lebih lambat)" }
                                    }
                                    div { class: "subp-step-row",
                                        button {
                                            class: "subp-step-btn tnum",
                                            r#type: "button",
                                            title: "Tunda subtitle 1 detik agar muncul lebih lambat",
                                            onclick: move |_| {
                                                apply_stepper_nudge(
                                                    state,
                                                    manual_offset_editing,
                                                    manual_offset_draft,
                                                    -1.0,
                                                );
                                            },
                                            "1 dtk"
                                        }
                                        button {
                                            class: "subp-step-btn tnum",
                                            r#type: "button",
                                            title: "Tunda subtitle 0.25 detik (shortcut [)",
                                            onclick: move |_| {
                                                apply_stepper_nudge(
                                                    state,
                                                    manual_offset_editing,
                                                    manual_offset_draft,
                                                    -0.25,
                                                );
                                            },
                                            "0.25"
                                        }
                                        button {
                                            class: "subp-step-btn tnum",
                                            r#type: "button",
                                            title: "Tunda subtitle 50 milidetik",
                                            onclick: move |_| {
                                                apply_stepper_nudge(
                                                    state,
                                                    manual_offset_editing,
                                                    manual_offset_draft,
                                                    -0.05,
                                                );
                                            },
                                            "50ms"
                                        }
                                    }
                                }

                                // RIGHT: Subtitle appears AFTER speech -> ADVANCE (positive offset)
                                div { class: "subp-symptom-col",
                                    div { class: "subp-symptom-head",
                                        span { class: "subp-symptom-q", "Sub telat muncul" }
                                        span { class: "subp-symptom-act", "Percepat (lebih cepat)" }
                                    }
                                    div { class: "subp-step-row",
                                        button {
                                            class: "subp-step-btn tnum",
                                            r#type: "button",
                                            title: "Percepat subtitle 50 milidetik",
                                            onclick: move |_| {
                                                apply_stepper_nudge(
                                                    state,
                                                    manual_offset_editing,
                                                    manual_offset_draft,
                                                    0.05,
                                                );
                                            },
                                            "50ms"
                                        }
                                        button {
                                            class: "subp-step-btn tnum",
                                            r#type: "button",
                                            title: "Percepat subtitle 0.25 detik (shortcut ])",
                                            onclick: move |_| {
                                                apply_stepper_nudge(
                                                    state,
                                                    manual_offset_editing,
                                                    manual_offset_draft,
                                                    0.25,
                                                );
                                            },
                                            "0.25"
                                        }
                                        button {
                                            class: "subp-step-btn tnum",
                                            r#type: "button",
                                            title: "Percepat subtitle 1 detik agar muncul lebih cepat",
                                            onclick: move |_| {
                                                apply_stepper_nudge(
                                                    state,
                                                    manual_offset_editing,
                                                    manual_offset_draft,
                                                    1.0,
                                                );
                                            },
                                            "1 dtk"
                                        }
                                    }
                                }
                            }

                            // Quiet Keyboard Shortcut Hint Row
                            div { class: "subp-shortcut-row",
                                span { class: "subp-shortcut-item",
                                    kbd { class: "subp-kbd", "[" }
                                    span { "Tunda" }
                                }
                                span { class: "subp-shortcut-item",
                                    kbd { class: "subp-kbd", "]" }
                                    span { "Percepat" }
                                }
                                span { class: "subp-shortcut-item",
                                    kbd { class: "subp-kbd", "\\" }
                                    span { "Reset" }
                                }
                            }
                        }

                        // 3. Zero-Math 1-Click Live Dialogue Picker
                        div { class: "subp-heard-section",
                            span { class: "subp-sec-label", "Klik kalimat yang barusan terdengar" }
                            if !nearby_rows.is_empty() {
                                div { class: "subp-heard-list",
                                    for (cue_idx, cue_start, plain_text, is_active) in nearby_rows.into_iter() {
                                        button {
                                            key: "subp-heard-{cue_idx}",
                                            class: if is_active {
                                                "subp-heard-line is-active"
                                            } else {
                                                "subp-heard-line"
                                            },
                                            r#type: "button",
                                            title: "{plain_text}",
                                            onclick: move |_| {
                                                state.apply_heard_subtitle_cue(cue_start);
                                                manual_offset_editing.set(false);
                                                let updated = *state.cinema_sub_offset_sec.peek();
                                                manual_offset_draft.set(format_offset_ms(updated));
                                                state.show_toast(format_offset_toast_id(updated));
                                            },
                                            span { class: "subp-heard-ts tnum", "{format_mm_ss(cue_start)}" }
                                            span { class: "subp-heard-txt truncate", "{plain_text}" }
                                        }
                                    }
                                }
                            } else {
                                div { class: "subp-empty",
                                    "Aktifkan subtitle terlebih dahulu untuk sinkronisasi 1-klik."
                                }
                            }
                        }

                        // 4. Collapsible Advanced Disclosure (Series/Anime Cross-Episode Borrow)
                        if is_series_item {
                            div { class: "subp-adv-wrap",
                                button {
                                    class: if advanced_open() {
                                        "subp-adv-toggle open"
                                    } else {
                                        "subp-adv-toggle"
                                    },
                                    r#type: "button",
                                    onclick: move |_| advanced_open.set(!advanced_open()),
                                    span { "Opsi lanjutan (subtitle beda episode)" }
                                    span { class: "subp-adv-chev",
                                        SvgIcon { path: ICON_CHEVRON_DOWN, size: 13 }
                                    }
                                }
                                if advanced_open() {
                                    div { class: "subp-borrow-row",
                                        span { class: "subp-borrow-lbl", "Ambil sub dari episode" }
                                        div { class: "subp-borrow-ctrls",
                                            button {
                                                class: "subp-mini-btn tnum",
                                                r#type: "button",
                                                title: "Episode sebelumnya",
                                                onclick: move |_| {
                                                    let cur = *borrow_ep.peek();
                                                    borrow_ep.set((cur - 1).max(1));
                                                },
                                                "−"
                                            }
                                            span { class: "subp-borrow-val tnum", "Ep {borrow_ep()}" }
                                            button {
                                                class: "subp-mini-btn tnum",
                                                r#type: "button",
                                                title: "Episode berikutnya",
                                                onclick: move |_| {
                                                    let cur = *borrow_ep.peek();
                                                    borrow_ep.set((cur + 1).min(200));
                                                },
                                                "+"
                                            }
                                            button {
                                                class: "subp-borrow-go",
                                                r#type: "button",
                                                disabled: borrow_busy(),
                                                onclick: move |_| {
                                                    let Some(mut target_item) = state.active_playback.peek().clone() else {
                                                        return;
                                                    };
                                                    let ep_num = *borrow_ep.peek();
                                                    target_item.episode = ep_num;
                                                    let tmdb = (state.tmdb)();
                                                    let pref_lang = state.prefs.peek().auto_subtitle_lang.clone();
                                                    borrow_busy.set(true);
                                                    state.show_toast(format!("Mencari subtitle Ep {ep_num}..."));
                                                    spawn(async move {
                                                        let tracks = tmdb
                                                            .fetch_external_subtitles_for_episode(&target_item, None)
                                                            .await;
                                                        let picked = tracks
                                                            .iter()
                                                            .find(|t| t.language_code.eq_ignore_ascii_case(&pref_lang))
                                                            .or_else(|| tracks.iter().find(|t| t.language_code.eq_ignore_ascii_case("id")))
                                                            .or_else(|| tracks.iter().find(|t| t.language_code.eq_ignore_ascii_case("en")))
                                                            .or_else(|| tracks.first())
                                                            .cloned();
                                                        if let Some(tr) = picked {
                                                            let cues = tmdb.download_subtitle_cues(&tr.url).await;
                                                            if !cues.is_empty() {
                                                                state.cinema_select_native_sub(-1, "Off");
                                                                state.selected_sub_id.set(Some(format!("borrow-ep{ep_num}:{}", tr.id)));
                                                                state.cinema_raw_sub_cues.set(cues.clone());
                                                                state.active_sub_cues.set(cues);
                                                                state.cinema_ai_sync_mismatch.set(false);
                                                                state.cinema_restart_auto_sync(true);
                                                                state.show_toast(format!("Memakai subtitle Ep {ep_num} ({})", tr.label));
                                                            } else {
                                                                state.show_toast(format!("Subtitle Ep {ep_num} kosong"));
                                                            }
                                                        } else {
                                                            state.show_toast(format!("Subtitle Ep {ep_num} tidak ditemukan"));
                                                        }
                                                        borrow_busy.set(false);
                                                    });
                                                },
                                                if borrow_busy() { "…" } else { "Ambil" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                },

                SubPickerTab::Style => rsx! {
                    div { class: "subp-body subp-style-body",
                        // Switcher Utama vs Tambahan
                        div { class: "subp-target-row",
                            div { class: "subp-target-seg",
                                button {
                                    class: if active_target == SubPickerTarget::Primary {
                                        "subp-target-btn active"
                                    } else {
                                        "subp-target-btn"
                                    },
                                    r#type: "button",
                                    onclick: move |_| target.set(SubPickerTarget::Primary),
                                    "Utama"
                                }
                                button {
                                    class: if active_target == SubPickerTarget::Secondary {
                                        "subp-target-btn active"
                                    } else {
                                        "subp-target-btn"
                                    },
                                    r#type: "button",
                                    onclick: move |_| target.set(SubPickerTarget::Secondary),
                                    span { "Tambahan" }
                                    if secondary_sub_id.is_some() {
                                        span { class: "subp-live-dot" }
                                    }
                                }
                            }
                        }

                        // Live Mini Preview Stage
                        div { class: "subp-preview-stage",
                            if active_target == SubPickerTarget::Secondary
                                && prev_sec.position == SecondarySubtitlePosition::TopCenter
                            {
                                span {
                                    class: "subp-preview-line is-top",
                                    style: "{prev_sec_style}",
                                    "It's okay, come on."
                                }
                            }
                            div { class: "subp-preview-bottom",
                                if active_target == SubPickerTarget::Secondary
                                    && prev_sec.position == SecondarySubtitlePosition::StackedAbovePrimary
                                {
                                    span {
                                        class: "subp-preview-line",
                                        style: "{prev_sec_style}",
                                        "It's okay, come on."
                                    }
                                }
                                span {
                                    class: "subp-preview-line",
                                    style: "{prev_primary_style}",
                                    "Ayo, sudah tidak apa-apa."
                                }
                            }
                        }

                        // Style Controls Card
                        div { class: "subp-style-card",
                            if active_target == SubPickerTarget::Primary {
                                div { class: "subp-style-row",
                                    span { class: "subp-style-lbl", "Gaya" }
                                    div { class: "subp-seg-group",
                                        button {
                                            class: if prefs.subtitle_appearance.bg_opacity_pct < 5
                                                && prefs.subtitle_appearance.edge_style != "outline"
                                                && prefs.subtitle_appearance.edge_style != "uniform"
                                            {
                                                "subp-seg-btn active"
                                            } else {
                                                "subp-seg-btn"
                                            },
                                            r#type: "button",
                                            onclick: move |_| {
                                                let mut next = (state.prefs)();
                                                next.subtitle_appearance.bg_opacity_pct = 0;
                                                next.subtitle_appearance.edge_style =
                                                    "drop_shadow".to_owned();
                                                next.subtitle_appearance.font_family =
                                                    "Netflix Sans".to_owned();
                                                state.cinema_sync_subtitle_style(
                                                    &next.subtitle_appearance,
                                                );
                                                state.save_prefs(next);
                                            },
                                            "Netflix"
                                        }
                                        button {
                                            class: if prefs.subtitle_appearance.bg_opacity_pct < 5
                                                && (prefs.subtitle_appearance.edge_style == "outline"
                                                    || prefs.subtitle_appearance.edge_style == "uniform")
                                            {
                                                "subp-seg-btn active"
                                            } else {
                                                "subp-seg-btn"
                                            },
                                            r#type: "button",
                                            onclick: move |_| {
                                                let mut next = (state.prefs)();
                                                next.subtitle_appearance.bg_opacity_pct = 0;
                                                next.subtitle_appearance.edge_style =
                                                    "outline".to_owned();
                                                next.subtitle_appearance.font_family =
                                                    "Netflix Sans".to_owned();
                                                state.cinema_sync_subtitle_style(
                                                    &next.subtitle_appearance,
                                                );
                                                state.save_prefs(next);
                                            },
                                            "Outline"
                                        }
                                        button {
                                            class: if prefs.subtitle_appearance.bg_opacity_pct >= 5 {
                                                "subp-seg-btn active"
                                            } else {
                                                "subp-seg-btn"
                                            },
                                            r#type: "button",
                                            onclick: move |_| {
                                                let mut next = (state.prefs)();
                                                next.subtitle_appearance.bg_opacity_pct = 62;
                                                state.cinema_sync_subtitle_style(
                                                    &next.subtitle_appearance,
                                                );
                                                state.save_prefs(next);
                                            },
                                            "Kotak"
                                        }
                                    }
                                }

                                div { class: "subp-style-row",
                                    span { class: "subp-style-lbl", "Ukuran" }
                                    div { class: "subp-seg-group",
                                        for (sz_px, sz_lbl) in [
                                            (20u8, "20px"),
                                            (26u8, "26px"),
                                            (32u8, "32px"),
                                        ] {
                                            {
                                                let cur_sz = prefs.subtitle_appearance.font_size_px;
                                                let is_active = match sz_px {
                                                    20 => cur_sz <= 22,
                                                    26 => (23..=29).contains(&cur_sz),
                                                    _ => cur_sz >= 30,
                                                };
                                                rsx! {
                                                    button {
                                                        key: "subp-sz-{sz_px}",
                                                        class: if is_active {
                                                            "subp-seg-btn active tnum"
                                                        } else {
                                                            "subp-seg-btn tnum"
                                                        },
                                                        r#type: "button",
                                                        onclick: move |_| {
                                                            let mut next = (state.prefs)();
                                                            next.subtitle_appearance.font_size_px = sz_px;
                                                            state.cinema_sync_subtitle_style(
                                                                &next.subtitle_appearance,
                                                            );
                                                            state.save_prefs(next);
                                                        },
                                                        "{sz_lbl}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                div { class: "subp-style-row",
                                    span { class: "subp-style-lbl", "Warna" }
                                    div { class: "subp-seg-group",
                                        for (hex, lbl) in [("#FFFFFF", "Putih"), ("#FDE047", "Kuning")] {
                                            {
                                                let is_active = prefs
                                                    .subtitle_appearance
                                                    .text_color
                                                    .eq_ignore_ascii_case(hex);
                                                rsx! {
                                                    button {
                                                        key: "subp-col-{hex}",
                                                        class: if is_active {
                                                            "subp-seg-btn subp-color-btn active"
                                                        } else {
                                                            "subp-seg-btn subp-color-btn"
                                                        },
                                                        r#type: "button",
                                                        onclick: move |_| {
                                                            let mut next = (state.prefs)();
                                                            next.subtitle_appearance.text_color =
                                                                hex.to_owned();
                                                            state.cinema_sync_subtitle_style(
                                                                &next.subtitle_appearance,
                                                            );
                                                            state.save_prefs(next);
                                                        },
                                                        span {
                                                            class: "subp-swatch",
                                                            style: "background:{hex};",
                                                        }
                                                        span { "{lbl}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            } else {
                                div { class: "subp-style-row",
                                    span { class: "subp-style-lbl", "Posisi" }
                                    div { class: "subp-seg-group",
                                        for (pos, short_lbl) in [
                                            (SecondarySubtitlePosition::TopCenter, "Atas"),
                                            (
                                                SecondarySubtitlePosition::StackedAbovePrimary,
                                                "Tumpuk Bawah",
                                            ),
                                        ] {
                                            {
                                                let is_active =
                                                    prefs.secondary_subtitle_appearance.position == pos;
                                                rsx! {
                                                    button {
                                                        key: "subp-pos-{pos.as_str()}",
                                                        class: if is_active {
                                                            "subp-seg-btn active"
                                                        } else {
                                                            "subp-seg-btn"
                                                        },
                                                        r#type: "button",
                                                        title: "{pos.label()}",
                                                        onclick: move |_| {
                                                            let mut next = (state.prefs)();
                                                            next.secondary_subtitle_appearance.position = pos;
                                                            state.save_prefs(next);
                                                        },
                                                        "{short_lbl}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                div { class: "subp-style-row",
                                    span { class: "subp-style-lbl", "Warna" }
                                    div { class: "subp-seg-group",
                                        for (hex, lbl) in [
                                            ("#FDE68A", "Emas"),
                                            ("#E2E8F0", "Putih"),
                                            ("#BAE6FD", "Biru"),
                                        ] {
                                            {
                                                let is_active = prefs
                                                    .secondary_subtitle_appearance
                                                    .text_color
                                                    .eq_ignore_ascii_case(hex);
                                                rsx! {
                                                    button {
                                                        key: "subp-scol-{hex}",
                                                        class: if is_active {
                                                            "subp-seg-btn subp-color-btn active"
                                                        } else {
                                                            "subp-seg-btn subp-color-btn"
                                                        },
                                                        r#type: "button",
                                                        onclick: move |_| {
                                                            let mut next = (state.prefs)();
                                                            next.secondary_subtitle_appearance.text_color =
                                                                hex.to_owned();
                                                            state.save_prefs(next);
                                                        },
                                                        span {
                                                            class: "subp-swatch",
                                                            style: "background:{hex};",
                                                        }
                                                        span { "{lbl}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                div { class: "subp-style-row",
                                    span { class: "subp-style-lbl", "Skala" }
                                    div { class: "subp-seg-group",
                                        for scale_pct in [75u8, 86u8, 95u8] {
                                            {
                                                let cur_sc =
                                                    prefs.secondary_subtitle_appearance.font_scale_pct;
                                                let is_active = cur_sc.abs_diff(scale_pct) <= 4;
                                                rsx! {
                                                    button {
                                                        key: "subp-ssc-{scale_pct}",
                                                        class: if is_active {
                                                            "subp-seg-btn active tnum"
                                                        } else {
                                                            "subp-seg-btn tnum"
                                                        },
                                                        r#type: "button",
                                                        onclick: move |_| {
                                                            let mut next = (state.prefs)();
                                                            next.secondary_subtitle_appearance.font_scale_pct =
                                                                scale_pct;
                                                            state.save_prefs(next);
                                                        },
                                                        "{scale_pct}%"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                },
            }
        }
    }
}
