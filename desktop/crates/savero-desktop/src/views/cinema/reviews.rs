use super::*;
use crate::icons::{
    ICON_AWARD, ICON_CHECK_CIRCLE, ICON_EXTERNAL, ICON_FAST_FORWARD, ICON_LAYERS, ICON_ROTATE_CCW,
    MetacriticSvg, PopcornmeterSvg, RottenTomatoesSvg,
};
use savero_core::models::AnimeFillerKind;

const MAX_REVIEW_EXCERPT_CHARS: usize = 460;

const fn metacritic_tier_class(score: u8) -> &'static str {
    if score >= 61 {
        "is-good"
    } else if score >= 40 {
        "is-mixed"
    } else {
        "is-bad"
    }
}

const fn rt_tier_label(pct: u8, certified: bool) -> &'static str {
    if certified && pct >= 75 {
        "Certified Fresh"
    } else if pct >= 60 {
        "Fresh"
    } else {
        "Rotten"
    }
}

const fn popcorn_tier_label(pct: u8, certified: bool) -> &'static str {
    if certified && pct >= 60 {
        "Verified Hot"
    } else if pct >= 60 {
        "Hot"
    } else {
        "Stale"
    }
}

const fn rt_tier_class(pct: u8) -> &'static str {
    if pct >= 60 { "is-fresh" } else { "is-rotten" }
}

fn is_safe_wikipedia_url(raw: &str) -> bool {
    let trimmed = raw.trim();
    let Some(rest) = trimmed.strip_prefix("https://en.wikipedia.org/") else {
        return false;
    };
    !rest.is_empty()
        && trimmed.len() <= 512
        && !trimmed.chars().any(|c| {
            c.is_control()
                || c.is_whitespace()
                || matches!(c, '"' | '\'' | '<' | '>' | '`' | '|' | '^' | ';')
        })
}

fn open_wikipedia_url(raw: &str) {
    let trimmed = raw.trim();
    if !is_safe_wikipedia_url(trimmed) {
        return;
    }
    AppState::open_external_url(trimmed);
}

fn clean_review_excerpt(raw: &str) -> String {
    let normalized: String = raw
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    let mut out: String = normalized.chars().take(MAX_REVIEW_EXCERPT_CHARS).collect();
    if normalized.chars().count() > MAX_REVIEW_EXCERPT_CHARS {
        if let Some(last_space) = out.rfind(' ')
            && last_space > MAX_REVIEW_EXCERPT_CHARS / 2
        {
            out.truncate(last_space);
        }
        out.push('…');
    }
    out
}

fn format_review_date(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    let ymd = trimmed.get(..10)?;
    if ymd.len() == 10
        && ymd.as_bytes().get(4) == Some(&b'-')
        && ymd.as_bytes().get(7) == Some(&b'-')
    {
        Some(ymd.to_owned())
    } else {
        None
    }
}

/// Compact inline multi-source critic score strip (Rotten Tomatoes, Metacritic, IMDb, & muted TMDB).
/// Clickable when `on_open_reviews` is provided so users can jump straight to the Reviews section.
#[component]
pub(super) fn CinemaMultiScoreStrip(
    media_type: CinemaMediaType,
    tmdb_id: i64,
    tmdb_vote: f64,
    on_open_reviews: Option<EventHandler<()>>,
) -> Element {
    let state = use_context::<AppState>();
    let key = format!("{}:{tmdb_id}", media_type.as_str());
    let cached = state.critic_reviews_cache.read().get(&key).cloned();
    let is_loading = state.critic_reviews_loading.read().as_deref() == Some(key.as_str());

    let rt_pct = cached.as_ref().and_then(|c| c.rotten_tomatoes_pct);
    let rt_cert = cached
        .as_ref()
        .and_then(|c| c.rotten_tomatoes_critics_certified)
        .unwrap_or(false);
    let rt_aud = cached.as_ref().and_then(|c| c.rotten_tomatoes_audience_pct);
    let rt_aud_cert = cached
        .as_ref()
        .and_then(|c| c.rotten_tomatoes_audience_certified)
        .unwrap_or(false);
    let mc_score = cached.as_ref().and_then(|c| c.metacritic_score);
    let imdb_r = cached
        .as_ref()
        .and_then(|c| c.imdb_rating)
        .filter(|r| r.is_finite() && *r > 0.0);
    let show_tmdb = tmdb_vote.is_finite() && tmdb_vote > 0.0;
    let has_critic = rt_pct.is_some() || rt_aud.is_some() || mc_score.is_some() || imdb_r.is_some();

    if !has_critic && !show_tmdb && !is_loading {
        return rsx! {};
    }

    let inner = rsx! {
        if let Some(pct) = rt_pct {
            span {
                class: "rev-pill rev-pill-rt tnum",
                title: "Tomatometer: {rt_tier_label(pct, rt_cert)} ({pct}%)",
                RottenTomatoesSvg { pct, certified: rt_cert, size: 15 }
                span { "{pct}%" }
            }
        }
        if let Some(aud) = rt_aud {
            span {
                class: "rev-pill rev-pill-pop tnum",
                title: "Popcornmeter: {popcorn_tier_label(aud, rt_aud_cert)} ({aud}%)",
                PopcornmeterSvg { pct: aud, certified: rt_aud_cert, size: 15 }
                span { "{aud}%" }
            }
        }
        if let Some(score) = mc_score {
            span {
                class: "rev-pill rev-pill-mc {metacritic_tier_class(score)} tnum",
                title: "Metacritic Metascore: {score}/100",
                MetacriticSvg { score, size: 15 }
                span { "{score}" }
            }
        }
        if let Some(r) = imdb_r {
            span { class: "rev-pill rev-pill-imdb tnum", "IMDb {r:.1}" }
        }
        if show_tmdb && !has_critic {
            span { class: "rev-pill rev-pill-tmdb tnum",
                SvgIcon {
                    path: ICON_STAR,
                    size: 11,
                    filled: true,
                    color: "#A1A1AA".to_owned(),
                }
                span { "{tmdb_vote:.1}" }
            }
        }
        if is_loading && !has_critic {
            span { class: "rev-pill rev-pill-loading", "Memuat skor kritikus…" }
        }
    };

    if let Some(handler) = on_open_reviews {
        rsx! {
            button {
                r#type: "button",
                class: "rev-score-strip is-clickable",
                title: "Lihat ulasan & skor kritikus",
                onclick: move |ev| {
                    ev.stop_propagation();
                    handler.call(());
                },
                {inner}
            }
        }
    } else {
        rsx! {
            div { class: "rev-score-strip", {inner} }
        }
    }
}

/// Obsidian-styled Critic Reviews & Reception Section for Preview Modal / Detail surfaces:
/// - Large tabular score cards (Rotten Tomatoes · Metacritic · IMDb)
/// - Multi-paragraph Wikipedia Critical Reception prose with safe external link
/// - Expandable TMDB audience reviews with muted grey stars
#[component]
pub(super) fn CinemaCriticReviewsSection(
    media_type: CinemaMediaType,
    tmdb_id: i64,
    title: String,
) -> Element {
    let state = use_context::<AppState>();
    let mut show_all_reviews = use_signal(|| false);
    let mut last_key = use_signal(String::new);

    let key = format!("{}:{tmdb_id}", media_type.as_str());
    let key_eff = key.clone();
    use_effect(use_reactive!(|(key_eff,)| {
        if *last_key.peek() != key_eff {
            last_key.set(key_eff);
            show_all_reviews.set(false);
        }
    }));

    let cached = state.critic_reviews_cache.read().get(&key).cloned();
    let is_loading = state.critic_reviews_loading.read().as_deref() == Some(key.as_str());

    if !is_loading && cached.as_ref().is_none_or(|c| !c.has_any_content()) {
        return rsx! {};
    }

    rsx! {
        section {
            id: "cinema-critic-reviews",
            class: "nf-modal-section rev-section",
            "aria-label": "Ulasan & Skor Kritikus untuk {title}",

            div { class: "rev-head",
                SvgIcon { path: ICON_AWARD, size: 16 }
                h3 { class: "nf-modal-sec-title rev-title", "Ulasan & Skor Kritikus" }
            }

            if is_loading && cached.is_none() {
                div { class: "rev-cards",
                    for idx in 0..3 {
                        div { key: "rskel-{idx}", class: "skel-block rev-card-skel" }
                    }
                }
                div { class: "rev-wiki-block",
                    div { class: "skel-block rev-para-skel" }
                    div { class: "skel-block rev-para-skel short" }
                }
            } else if let Some(data) = cached {
                {
                    let rt_pct = data.rotten_tomatoes_pct;
                    let rt_cert = data.rotten_tomatoes_critics_certified.unwrap_or(false);
                    let rt_aud = data.rotten_tomatoes_audience_pct;
                    let rt_aud_cert = data.rotten_tomatoes_audience_certified.unwrap_or(false);
                    let mc_score = data.metacritic_score;
                    let imdb_r = data
                        .imdb_rating
                        .filter(|r| r.is_finite() && *r > 0.0);
                    let has_score_cards = rt_pct.is_some()
                        || rt_aud.is_some()
                        || mc_score.is_some()
                        || imdb_r.is_some();

                    let wiki_paras: Vec<String> = data
                        .wikipedia_summary
                        .as_deref()
                        .map(|raw| {
                            raw.split("\n\n")
                                .map(str::trim)
                                .filter(|p| !p.is_empty())
                                .map(str::to_owned)
                                .collect()
                        })
                        .unwrap_or_default();

                    let safe_wiki_url = data
                        .wikipedia_url
                        .as_deref()
                        .filter(|u| is_safe_wikipedia_url(u))
                        .map(|u| u.trim().to_owned());

                    let total_tmdb = data.tmdb_reviews.len();
                    let visible_count = if show_all_reviews() {
                        total_tmdb
                    } else {
                        total_tmdb.min(3)
                    };

                    rsx! {
                        if has_score_cards {
                            div { class: "rev-cards",
                                if let Some(pct) = rt_pct {
                                    div { class: "rev-card rev-card-rt {rt_tier_class(pct)}",
                                        div { class: "rev-card-top",
                                            RottenTomatoesSvg { pct, certified: rt_cert, size: 22 }
                                            span { class: "rev-card-val tnum", "{pct}%" }
                                        }
                                        span { class: "rev-card-src", "Tomatometer" }
                                        span { class: "rev-card-sub", "{rt_tier_label(pct, rt_cert)}" }
                                    }
                                }
                                if let Some(aud) = rt_aud {
                                    div { class: "rev-card rev-card-pop {rt_tier_class(aud)}",
                                        div { class: "rev-card-top",
                                            PopcornmeterSvg { pct: aud, certified: rt_aud_cert, size: 22 }
                                            span { class: "rev-card-val tnum", "{aud}%" }
                                        }
                                        span { class: "rev-card-src", "Popcornmeter" }
                                        span { class: "rev-card-sub", "{popcorn_tier_label(aud, rt_aud_cert)}" }
                                    }
                                }
                                if let Some(score) = mc_score {
                                    div { class: "rev-card rev-card-mc {metacritic_tier_class(score)}",
                                        div { class: "rev-card-top",
                                            MetacriticSvg { score, size: 22 }
                                            span { class: "rev-card-val tnum", "{score}" }
                                        }
                                        span { class: "rev-card-src", "Metacritic" }
                                    }
                                }
                                if let Some(r) = imdb_r {
                                    div { class: "rev-card rev-card-imdb",
                                        div { class: "rev-card-top",
                                            span { class: "rev-card-val tnum", "{r:.1}" }
                                            span { class: "rev-card-denom tnum", "/10" }
                                        }
                                        span { class: "rev-card-src", "IMDb" }
                                    }
                                }
                            }
                        }

                        if !wiki_paras.is_empty() {
                            div { class: "rev-wiki-block",
                                h4 { class: "rev-subhead", "Kata Kritikus" }
                                for (pi, para) in wiki_paras.iter().enumerate() {
                                    p { key: "rwp-{pi}", class: "rev-wiki-para", "{para}" }
                                }
                                if let Some(wiki_url) = safe_wiki_url {
                                    button {
                                        r#type: "button",
                                        class: "rev-wiki-link",
                                        title: "Baca ulasan lengkap untuk {title}",
                                        onclick: move |_| open_wikipedia_url(&wiki_url),
                                        span { "Baca ulasan lengkap" }
                                        SvgIcon { path: ICON_EXTERNAL, size: 13 }
                                    }
                                }
                            }
                        }

                        if total_tmdb > 0 {
                            div { class: "rev-tmdb-wrap",
                                div { class: "rev-tmdb-head",
                                    h4 { class: "rev-subhead", "Ulasan Penonton" }
                                    if total_tmdb > 3 {
                                        button {
                                            r#type: "button",
                                            class: "rev-expand-btn",
                                            onclick: move |_| show_all_reviews.set(!show_all_reviews()),
                                            if show_all_reviews() {
                                                "Ringkas"
                                            } else {
                                                "Lihat semua ({total_tmdb})"
                                            }
                                        }
                                    }
                                }
                                div { class: "rev-tmdb-list",
                                    for (ri, rev) in data.tmdb_reviews.iter().take(visible_count).enumerate() {
                                        {
                                            let author = if rev.author.trim().is_empty() {
                                                "Penonton"
                                            } else {
                                                rev.author.trim()
                                            };
                                            let excerpt = clean_review_excerpt(&rev.content);
                                            let date_lbl = format_review_date(rev.created_at.as_deref());
                                            let rev_rating = rev
                                                .rating
                                                .filter(|r| r.is_finite() && *r > 0.0);
                                            rsx! {
                                                article { key: "rtmdb-{ri}-{author}", class: "rev-tmdb-card",
                                                    div { class: "rev-tmdb-card-head",
                                                        span { class: "rev-tmdb-author truncate", "{author}" }
                                                        div { class: "rev-tmdb-meta tnum",
                                                            if let Some(r) = rev_rating {
                                                                span { class: "rev-tmdb-rating",
                                                                    SvgIcon {
                                                                        path: ICON_STAR,
                                                                        size: 11,
                                                                        filled: true,
                                                                        color: "#A1A1AA".to_owned(),
                                                                    }
                                                                    span { "{r:.1}/10" }
                                                                }
                                                            }
                                                            if let Some(dt) = &date_lbl {
                                                                span { class: "rev-tmdb-date", "{dt}" }
                                                            }
                                                        }
                                                    }
                                                    if !excerpt.is_empty() {
                                                        p { class: "rev-tmdb-body", "{excerpt}" }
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
}

/// Borderless icon-driven Anime Canon / Mixed / Filler / Recap strip with Hide Filler & Auto-Skip toggles.
/// Set `compact: true` for Player Episode Sidebar and `compact: false` for Preview Modal.
#[component]
pub(super) fn CinemaAnimeFillerSummaryBar(tmdb_id: i64, compact: bool) -> Element {
    let state = use_context::<AppState>();
    let filler_data = state.anime_filler_cache.read().get(&tmdb_id).cloned();
    let is_loading = *state.anime_filler_loading.read() == Some(tmdb_id);
    let (hide_filler, auto_skip_filler) = {
        let p = state.prefs.read();
        (p.hide_anime_filler, p.auto_skip_anime_filler)
    };

    let bar_cls = if compact {
        "flr-bar is-compact"
    } else {
        "flr-bar"
    };

    let Some(data) = filler_data else {
        if is_loading {
            return rsx! {
                div { class: "{bar_cls} is-loading",
                    span { class: "flr-loading-text", "Memeriksa status episode…" }
                }
            };
        }
        return rsx! {};
    };

    if data.episodes.is_empty()
        && data.canon_count == 0
        && data.mixed_count == 0
        && data.filler_count == 0
        && data.recap_count == 0
    {
        return rsx! {};
    }

    let has_filler_or_recap = data.filler_count > 0 || data.recap_count > 0;
    let has_non_canon = data.mixed_count > 0 || has_filler_or_recap;

    // In compact sidebar mode, when 100% of episodes are Canon (0 Filler/Mixed/Recap),
    // the compact inline `✓ N Canon` badge lives directly inside `.cw-side-head-row` so
    // we don't waste an extra vertical row!
    if compact && !has_non_canon {
        return rsx! {};
    }

    rsx! {
        div { class: "{bar_cls}",
            div { class: "flr-counts tnum",
                span { class: "flr-chip canon",
                    SvgIcon { path: ICON_CHECK_CIRCLE, size: 12 }
                    span { "{data.canon_count} Canon" }
                }
                if data.mixed_count > 0 {
                    span { class: "flr-chip mixed",
                        SvgIcon { path: ICON_LAYERS, size: 12 }
                        span { "{data.mixed_count} Mixed" }
                    }
                }
                if data.filler_count > 0 {
                    span { class: "flr-chip filler",
                        SvgIcon { path: ICON_FAST_FORWARD, size: 12 }
                        span { "{data.filler_count} Filler" }
                    }
                }
                if data.recap_count > 0 {
                    span { class: "flr-chip recap",
                        SvgIcon { path: ICON_ROTATE_CCW, size: 12 }
                        span { "{data.recap_count} Recap" }
                    }
                }
            }

            if has_filler_or_recap || !compact {
                div { class: "flr-toggles",
                    button {
                        r#type: "button",
                        class: if hide_filler { "flr-toggle active" } else { "flr-toggle" },
                        "aria-pressed": "{hide_filler}",
                        title: "Sembunyikan episode filler dari daftar",
                        onclick: move |_| state.toggle_hide_anime_filler(),
                        if hide_filler {
                            SvgIcon { path: ICON_CHECK, size: 11 }
                        }
                        span { if compact { "Sembunyikan" } else { "Sembunyikan Filler" } }
                    }
                    button {
                        r#type: "button",
                        class: if auto_skip_filler { "flr-toggle active" } else { "flr-toggle" },
                        "aria-pressed": "{auto_skip_filler}",
                        title: "Lewati episode filler otomatis saat putar beruntun",
                        onclick: move |_| state.toggle_auto_skip_anime_filler(),
                        if auto_skip_filler {
                            SvgIcon { path: ICON_CHECK, size: 11 }
                        }
                        span { if compact { "Auto-Skip" } else { "Auto-Skip Filler" } }
                    }
                }
            }
        }
    }
}

/// Compact borderless icon-driven episode-level badge (`Canon` | `Mixed` | `Filler` | `Recap`).
/// When `icon_only: true`, renders ONLY the semantic icon with tooltip (keeping episode titles spacious!).
#[component]
pub(super) fn CinemaAnimeFillerBadge(
    kind: AnimeFillerKind,
    #[props(default = false)] icon_only: bool,
) -> Element {
    let cls = if icon_only {
        format!("flr-badge {} is-icon-only", kind.as_str())
    } else {
        format!("flr-badge {}", kind.as_str())
    };
    let lbl = kind.label();
    let icon = match kind {
        AnimeFillerKind::Canon => ICON_CHECK_CIRCLE,
        AnimeFillerKind::Mixed => ICON_LAYERS,
        AnimeFillerKind::Filler => ICON_FAST_FORWARD,
        AnimeFillerKind::Recap => ICON_ROTATE_CCW,
    };
    rsx! {
        span {
            class: "{cls}",
            title: "{lbl}",
            "aria-label": "{lbl}",
            SvgIcon { path: icon, size: if icon_only { 11 } else { 10 } }
            if !icon_only {
                span { "{lbl}" }
            }
        }
    }
}
