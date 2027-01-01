use super::*;

/// Horizontal Borderless 16:9 Titled Backdrop Shelf with Smooth Scroll Arrows
#[component]
pub(super) fn CinemaTitledShelf(
    rail_id: &'static str,
    title: String,
    items: Vec<CinemaCatalogItem>,
    on_select: EventHandler<CinemaCatalogItem>,
) -> Element {
    let state = use_context::<AppState>();
    if items.is_empty() {
        return rsx! {};
    }
    let loading_more = *state
        .cinema_rail_loading
        .read()
        .get(rail_id)
        .unwrap_or(&false);
    let vis_limit = state.rail_visible_limit(rail_id);
    rsx! {
        section { class: "atv-shelf-section",
            div { class: "atv-row-head",
                h2 { class: "atv-row-title", "{title}" }
                div { class: "atv-rail-arrows",
                    button {
                        class: "atv-arrow-btn",
                        title: "Geser kiri",
                        onclick: move |_| {
                            let _ = document::eval(&format!(
                                "window.__saveroScrollRail && window.__saveroScrollRail('{rail_id}', -1);"
                            ));
                        },
                        SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                    }
                    button {
                        class: "atv-arrow-btn",
                        title: "Geser kanan",
                        onclick: move |_| {
                            let _ = document::eval(&format!(
                                "window.__saveroScrollRail && window.__saveroScrollRail('{rail_id}', 1);"
                            ));
                        },
                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 15 }
                    }
                }
            }
            div { class: "atv-rail-wrap",
                div { class: "atv-rail-edge left",
                    button {
                        class: "atv-edge-btn left",
                        title: "Geser kiri",
                        onclick: move |_| {
                            let _ = document::eval(&format!(
                                "window.__saveroScrollRail && window.__saveroScrollRail('{rail_id}', -1);"
                            ));
                        },
                        SvgIcon { path: ICON_CHEVRON_LEFT, size: 18 }
                    }
                }
                div { class: "atv-rail", id: "{rail_id}",
                    for item in items.iter().take(vis_limit) {
                        TitledBackdropCard {
                            key: "{rail_id}-{item.media_type.as_str()}-{item.tmdb_id}",
                            rail_id,
                            item: item.clone(),
                            on_select,
                        }
                    }
                    if loading_more {
                        for sk in 0..2 {
                            div { key: "more-{rail_id}-{sk}", class: "atv-16x9-card atv-more-skel",
                                div { class: "skel-block", style: "width:100%;aspect-ratio:16/9;border-radius:12px;" }
                            }
                        }
                    }
                }
                div { class: "atv-rail-edge right",
                    button {
                        class: "atv-edge-btn right",
                        title: "Geser kanan",
                        onclick: move |_| {
                            let _ = document::eval(&format!(
                                "window.__saveroScrollRail && window.__saveroScrollRail('{rail_id}', 1);"
                            ));
                        },
                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 18 }
                    }
                }
            }
        }
    }
}

/// Clean Resting 16:9 Netflix Titled Backdrop Card (ZERO resting metadata clutter below card!)
/// Implements authentic 2-Step Netflix Hover Choreography with Scroll-Velocity Guard:
/// - Step 1 (340ms dwell): subtle lift + silent background trailer & age-rating preload in shared portal
/// - Step 2 (760ms total dwell): expands floating Netflix Hover Portal with zero-UI YouTube trailer + Metadata Drawer
/// - Direct Click: captures card rect & FLIP-morphs straight into Netflix Floating Preview Modal!
#[component]
pub(super) fn TitledBackdropCard(
    rail_id: &'static str,
    item: CinemaCatalogItem,
    on_select: EventHandler<CinemaCatalogItem>,
) -> Element {
    let mut state = use_context::<AppState>();

    // Only subscribe to global `card_artworks` when the item hasn't been stamped with its
    // titled backdrop yet -> prevents 80+ cards from mass re-rendering on background prefetches!
    let art = if item.titled_backdrop_url.is_none() && item.logo_url.is_none() {
        state
            .card_artworks
            .read()
            .get(&(item.media_type, item.tmdb_id))
            .cloned()
    } else {
        None
    };
    let titled_bg = item
        .titled_backdrop_url
        .clone()
        .or_else(|| art.as_ref().and_then(|a| a.titled_backdrop_url.clone()));
    let logo_url = item
        .logo_url
        .clone()
        .or_else(|| art.as_ref().and_then(|a| a.logo_url.clone()));

    let display_img = titled_bg.clone().or_else(|| item.card_backdrop_url());
    let has_titled_art = titled_bg.is_some();
    let card_dom_id = format!(
        "card-{rail_id}-{}-{}",
        item.media_type.as_str(),
        item.tmdb_id
    );
    let card_dom_hover = card_dom_id.clone();
    let card_dom_click = card_dom_id.clone();
    let item_hover = item.clone();
    let item_click = item.clone();

    let is_portal_src = state.cinema_portal.read().as_ref().is_some_and(|p| {
        p.mode != CinemaPortalMode::PreviewModal
            && p.rail_id == rail_id
            && p.item.tmdb_id == item.tmdb_id
            && p.item.media_type == item.media_type
            && !(state.cinema_portal_closing)()
    });

    rsx! {
        div {
            class: if is_portal_src {
                "atv-16x9-card clean-rest is-portal-source"
            } else {
                "atv-16x9-card clean-rest"
            },
            onmouseenter: move |_| {
                // Never hijack an already-open Preview Modal
                if state
                    .cinema_portal
                    .peek()
                    .as_ref()
                    .is_some_and(|p| p.mode == CinemaPortalMode::PreviewModal)
                {
                    return;
                }
                // Ignore synthetic re-enter on the EXACT same card whose portal just collapsed under cursor!
                let now_ms = chrono::Utc::now().timestamp_millis();
                if let Some((cm, ct, until_ms)) = *state.cinema_portal_cooldown.peek()
                    && cm == item_hover.media_type
                    && ct == item_hover.tmdb_id
                    && now_ms < until_ms
                {
                    return;
                }
                // Do NOT un-close a different card's currently collapsing portal — let it finish smoothly
                // while we start our crisp 280ms intent dwell for this card!
                let next_gen = state.cinema_portal_gen.peek().wrapping_add(1);
                state.cinema_portal_gen.set(next_gen);
                let dom_id = card_dom_hover.clone();
                let it = item_hover.clone();
                spawn(async move {
                    // 1. Early silent preload (90ms) — trailer & age rating fetch before portal even appears
                    tokio::time::sleep(std::time::Duration::from_millis(90)).await;
                    if *state.cinema_portal_gen.peek() != next_gen {
                        return;
                    }
                    let need_art = state
                        .card_artworks
                        .peek()
                        .get(&(it.media_type, it.tmdb_id))
                        .is_none_or(|a| {
                            a.trailer_youtube_key.is_none() || a.certification.is_none()
                        });
                    if need_art && it.tmdb_id > 0 {
                        let tmdb = (state.tmdb)();
                        let mt = it.media_type;
                        let tid = it.tmdb_id;
                        spawn(async move {
                            if let Some(fetched) = tmdb.fetch_card_artwork(mt, tid).await {
                                state.card_artworks.write().insert((mt, tid), fetched);
                            }
                        });
                    }

                    // 2. Crisp single-phase intent dwell (280ms total): fast & responsive, zero sweep misfires!
                    tokio::time::sleep(std::time::Duration::from_millis(190)).await;
                    if *state.cinema_portal_gen.peek() != next_gen {
                        return;
                    }
                    let mut eval = document::eval(&format!(
                        "dioxus.send(window.__saveroCanHoverExpand ? window.__saveroCanHoverExpand('{dom_id}') : '{{\"ok\":false}}');"
                    ));
                    let Ok(raw) = eval.recv::<String>().await else {
                        return;
                    };
                    let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) else {
                        return;
                    };
                    if !v.get("ok").and_then(|x| x.as_bool()).unwrap_or(false) {
                        return;
                    }
                    if *state.cinema_portal_gen.peek() != next_gen {
                        return;
                    }
                    let left = v.get("left").and_then(|x| x.as_f64()).unwrap_or(0.0);
                    let top = v.get("top").and_then(|x| x.as_f64()).unwrap_or(0.0);
                    let width = v.get("width").and_then(|x| x.as_f64()).unwrap_or(296.0);
                    let height = v.get("height").and_then(|x| x.as_f64()).unwrap_or(166.0);
                    let vw = v.get("vw").and_then(|x| x.as_f64()).unwrap_or(1320.0);
                    let vh = v.get("vh").and_then(|x| x.as_f64()).unwrap_or(820.0);

                    // Tactile Christmas snow puff off card ridge on smooth portal expansion
                    let _ = document::eval(&format!(
                        "window.__saveroBurstSnowAtRect && window.__saveroBurstSnowAtRect({left:.1},{top:.1},{width:.1});"
                    ));

                    // Alternate bloom keyframe slot (`a` <-> `b`) strictly per hover open so consecutive
                    // cards ALWAYS replay a fresh Frame-0 compositor spring even during direct card switches!
                    static BLOOM_SEQ: std::sync::atomic::AtomicU64 =
                        std::sync::atomic::AtomicU64::new(0);
                    let bloom_toggle = BLOOM_SEQ
                        .fetch_add(1, std::sync::atomic::Ordering::Relaxed)
                        .is_multiple_of(2);

                    state.cinema_portal_closing.set(false);
                    let default_muted = state.prefs.peek().hover_trailer_muted_default;
                    state.cinema_portal.set(Some(CinemaPortalState {
                        item: it.clone(),
                        rail_id: rail_id.to_owned(),
                        mode: CinemaPortalMode::HoverStep2,
                        card_left: left,
                        card_top: top,
                        card_width: width,
                        card_height: height,
                        viewport_w: vw,
                        viewport_h: vh,
                        trailer_muted: default_muted,
                        hover_generation: next_gen,
                        bloom_toggle,
                    }));
                });
            },
            onmouseleave: move |_| {
                // Cancel pending dwell timer if our hover portal hasn't mounted for this card yet
                let portal_mounted_here = state.cinema_portal.peek().as_ref().is_some_and(|p| {
                    p.item.tmdb_id == item.tmdb_id && p.item.media_type == item.media_type
                });
                if !portal_mounted_here {
                    let next_gen = state.cinema_portal_gen.peek().wrapping_add(1);
                    state.cinema_portal_gen.set(next_gen);
                }
            },
            onclick: move |_| {
                // Authentic Netflix Desktop behavior: clicking the poster thumbnail plays directly,
                // while hovering Step 2 exposes the `⌄` chevron for the Floating Preview Modal!
                let _ = document::eval(&format!(
                    "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('{card_dom_click}');"
                ));
                let _ = &on_select;
                state.cinema_consecutive_binge_eps.set(0);
                state.open_cinema_player(item_click.to_playback_item(), false);
            },

            div {
                id: "{card_dom_id}",
                class: "atv-16x9-media",
                if let Some(img_u) = display_img {
                    img { class: "atv-16x9-img poster-reveal", src: "{img_u}", loading: "lazy", decoding: "async" }
                }
                {
                    let ep_badge = item.latest_episode_badge();
                    let theatrical_hit = item.media_type == CinemaMediaType::Movie
                        && state.theatrical_id_map.read().contains_key(&item.tmdb_id);
                    let is_cam = item.is_explicit_cam();
                    rsx! {
                        if ep_badge.is_some() || theatrical_hit || is_cam {
                            div { class: "atv-card-badge-stack",
                                if theatrical_hit {
                                    span { class: "atv-card-badge theatrical", title: "Sedang tayang di bioskop Indonesia (TIX ID)",
                                        crate::icons::TixIdLogoSvg { compact: true }
                                    }
                                }
                                if is_cam {
                                    span { class: "atv-card-badge cam", title: "Kemungkinan kualitas CAM",
                                        SvgIcon { path: ICON_VIDEO, size: 11 }
                                        span { "CAM" }
                                    }
                                }
                                if let Some(ep_lbl) = ep_badge {
                                    span { class: "atv-card-badge ep-new",
                                        span { class: "atv-badge-dot" }
                                        span { "{ep_lbl}" }
                                    }
                                }
                            }
                        }
                    }
                }
                if !has_titled_art {
                    div { class: "atv-16x9-scrim" }
                    if let Some(logo) = &logo_url {
                        img { class: "atv-card-logo-overlay", src: "{logo}", alt: "{item.title}", loading: "lazy", decoding: "async" }
                    } else {
                        span { class: "atv-card-text-overlay clamp-2", "{item.title}" }
                    }
                }
            }
        }
    }
}
