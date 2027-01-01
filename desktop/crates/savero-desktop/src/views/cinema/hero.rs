use super::*;

/// Pre-player Indonesian Theatrical / CAM Quality Confirmation Modal (3 options:
/// Pesan di Bioskop TIX ID / Tetap Putar Kemungkinan CAM / Batal).
#[component]
pub(super) fn CinemaCamGuardOverlay() -> Element {
    let mut state = use_context::<AppState>();
    let Some(prompt) = (state.cam_warning_modal)() else {
        return rsx! {};
    };
    let tix_url = prompt
        .tix_url
        .clone()
        .unwrap_or_else(|| CinemaTheatricalEntry::TIX_SEMARANG_HOME.to_owned());
    let play_item = prompt.item.clone();
    let broadcast = prompt.broadcast_if_together;

    rsx! {
        div {
            class: "cam-guard-backdrop",
            onclick: move |_| state.cam_warning_modal.set(None),
            div {
                class: "cam-guard-modal anim-modal",
                onclick: move |ev| ev.stop_propagation(),
                div { class: "cam-guard-head",
                    span { class: "nf-theatrical-pill",
                        if prompt.is_in_theaters_id {
                            crate::icons::TixIdLogoSvg { compact: true }
                        } else {
                            SvgIcon {
                                path: crate::icons::ICON_ALERT_CIRCLE,
                                size: 12,
                            }
                        }
                        span {
                            if prompt.is_in_theaters_id { "Tayang Bioskop" } else { "Peringatan Kualitas" }
                        }
                    }
                    span { class: "nf-quality-pill cam",
                        SvgIcon { path: ICON_VIDEO, size: 11 }
                        span { "{prompt.quality_label}" }
                    }
                }
                h3 { class: "cam-guard-title", "{prompt.theatrical_title}" }
                p { class: "cam-guard-desc",
                    if prompt.is_in_theaters_id {
                        "Film ini sedang tayang di bioskop Indonesia dan belum memiliki rilis digital resmi, sehingga stream berpotensi berkualitas CAM atau rekaman bioskop."
                    } else {
                        "Sumber streaming menandai film ini sebagai kualitas CAM (rekaman bioskop). Kamu bisa pesan tiket bioskop langsung lewat TIX ID atau tetap melanjutkan pemutaran."
                    }
                }
                div { class: "cam-guard-actions",
                    button {
                        class: "cam-guard-btn-tix",
                        title: "Pesan tiket bioskop di TIX ID",
                        onclick: move |_| {
                            AppState::open_external_url(&tix_url);
                            state.cam_warning_modal.set(None);
                        },
                        crate::icons::TixIdLogoSvg { compact: false }
                    }
                    button {
                        class: "cam-guard-btn-play",
                        onclick: move |_| {
                            state.confirm_open_cinema_player_bypass_cam(play_item.clone(), broadcast);
                        },
                        SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                        span { "Tetap Putar (Kemungkinan CAM)" }
                    }
                    button {
                        class: "cam-guard-btn-cancel",
                        onclick: move |_| state.cam_warning_modal.set(None),
                        "Batal"
                    }
                }
            }
        }
    }
}

/// Isolated 7-second Hero Carousel leaf so automatic slide changes NEVER re-render Cinema shelves.
#[component]
pub(super) fn CinemaHeroShowcase(
    slides: Vec<CinemaCatalogItem>,
    seasonal_badge: Option<&'static str>,
    on_detail: EventHandler<CinemaCatalogItem>,
    on_toggle_list: EventHandler<CinemaCatalogItem>,
) -> Element {
    let state = use_context::<AppState>();
    let mut hero_index = use_signal(|| 0usize);
    let mut hero_reset_tok = use_signal(|| 0u64);

    use_future(move || async move {
        let mut last_tok = *hero_reset_tok.peek();
        let mut elapsed_ms = 0u64;
        loop {
            tokio::time::sleep(std::time::Duration::from_millis(250)).await;
            let cur_tok = *hero_reset_tok.peek();
            if cur_tok != last_tok {
                last_tok = cur_tok;
                elapsed_ms = 0;
                continue;
            }
            if state.active_playback.peek().is_some()
                || state.detail_modal.peek().is_some()
                || *state.cinema_search_open.peek()
            {
                continue;
            }
            elapsed_ms = elapsed_ms.saturating_add(250);
            if elapsed_ms >= 7000 {
                elapsed_ms = 0;
                if let Ok(mut idx) = hero_index.try_write() {
                    *idx = (*idx + 1) % 5;
                }
            }
        }
    });

    let slide_count = slides.len().max(1);
    let cur_idx = hero_index() % slide_count;
    let Some(h) = slides.get(cur_idx).or_else(|| slides.first()) else {
        return rsx! {};
    };
    let h_play = h.to_playback_item();
    let h_det = h.clone();
    let h_ml = h.clone();
    let in_list = state.my_list.read().iter().any(|m| m.tmdb_id == h.tmdb_id);
    let h_art = state
        .card_artworks
        .read()
        .get(&(h.media_type, h.tmdb_id))
        .cloned();
    let hero_logo = h
        .logo_url
        .clone()
        .or_else(|| h_art.as_ref().and_then(|a| a.logo_url.clone()));
    let hero_dur = if h.media_type != CinemaMediaType::Movie {
        h_art
            .as_ref()
            .and_then(|a| a.seasons_count)
            .filter(|&s| s > 0)
            .map(|s| format!("{s} Season"))
    } else {
        h_art
            .as_ref()
            .and_then(|a| a.runtime_minutes)
            .filter(|&m| m > 0)
            .map(|m| {
                if m >= 60 {
                    format!("{}j {}m", m / 60, m % 60)
                } else {
                    format!("{m}m")
                }
            })
    };
    let hero_genres = derive_mood_tags(h).join(", ");
    let hero_type_label = match h.media_type {
        CinemaMediaType::Movie => "Film",
        CinemaMediaType::Tv => "Serial",
        CinemaMediaType::Anime => "Anime",
    };

    let hero_bg = h.backdrop_url();
    let hero_halo_bg = h.thumb_backdrop_url().or_else(|| hero_bg.clone());

    rsx! {
        section { id: "atv-hero-stage", class: "atv-hero-showcase",
            // Downscaled w300 GPU-cached Ambient Artwork Halo (16x lighter than full-res 92px blur!)
            if let Some(hbg) = &hero_halo_bg {
                div {
                    key: "hero-halo-{h.tmdb_id}",
                    class: "atv-hero-halo",
                    "aria-hidden": "true",
                    img {
                        class: "atv-hero-halo-img",
                        src: "{hbg}",
                        alt: "",
                        decoding: "async",
                    }
                }
            }
            div { class: "atv-hero-clip",
                if let Some(bg) = hero_bg {
                    img {
                        key: "hero-bg-{h.tmdb_id}",
                        class: "atv-hero-img",
                        src: "{bg}",
                        decoding: "async",
                    }
                }
                div { class: "atv-hero-scrim" }
            }

            div {
                key: "hero-lock-{h.tmdb_id}",
                class: "atv-hero-lockup anim-enter",
                div { class: "atv-hero-kicker-row",
                    span { class: "atv-hero-brand-kicker", "Savero & Soffie" }
                    span { class: "atv-hero-type-kicker", "{hero_type_label}" }
                    if let Some(badge) = seasonal_badge {
                        span { class: "atv-seasonal-hero-pill",
                            SvgIcon { path: ICON_SNOWFLAKE, size: 12 }
                            span { "{badge}" }
                        }
                    }
                }
                if let Some(logo) = hero_logo {
                    img {
                        class: "atv-hero-logo",
                        src: "{logo}",
                        alt: "{h.title}",
                        decoding: "async",
                    }
                } else {
                    h1 { class: "atv-hero-title clamp-2", "{h.title}" }
                }

                div { class: "atv-hero-meta tnum",
                    if h.vote_average > 0.0 {
                        span { class: "atv-hero-star-rating",
                            SvgIcon { path: ICON_STAR, size: 13, filled: true }
                            span { class: "atv-hero-score", "{h.vote_average:.1}" }
                        }
                    }
                    if let Some(y) = h.release_year {
                        span { "{y}" }
                    }
                    if let Some(dur) = hero_dur {
                        span { "{dur}" }
                    }
                    span { class: "atv-hero-type-box", "{h.media_type.label()}" }
                    if !hero_genres.is_empty() {
                        span { class: "atv-hero-genres", "{hero_genres}" }
                    }
                }

                p { class: "atv-hero-overview clamp-2", "{h.overview}" }

                div { class: "atv-hero-actions",
                    button {
                        class: "atv-btn-white",
                        onclick: move |_| {
                            let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('atv-hero-stage');");
                            state.open_cinema_player(h_play.clone(), true);
                        },
                        SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                        "Putar"
                    }
                    button {
                        class: "atv-btn-glass",
                        onclick: move |_| {
                            let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('atv-hero-stage');");
                            on_detail.call(h_det.clone());
                        },
                        SvgIcon { path: ICON_INFO, size: 15 }
                        "Selengkapnya"
                    }
                    button {
                        class: "atv-icon-glass",
                        title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                        onclick: move |_| on_toggle_list.call(h_ml.clone()),
                        MorphPlusCheckSvg { checked: in_list, size: 16 }
                    }
                }
            }

            if slides.len() > 1 {
                div { class: "atv-hero-bars", role: "tablist", "aria-label": "Pilihan tayangan unggulan",
                    for (idx, sl) in slides.iter().enumerate() {
                        {
                            let is_act = idx == cur_idx;
                            let reset_k = hero_reset_tok();
                            rsx! {
                                button {
                                    key: "hbar-{sl.tmdb_id}",
                                    class: if is_act { "atv-hero-bar-btn active" } else { "atv-hero-bar-btn" },
                                    title: "{sl.title}",
                                    "aria-label": "{sl.title}",
                                    "aria-selected": if is_act { "true" } else { "false" },
                                    onclick: move |_| {
                                        hero_index.set(idx);
                                        hero_reset_tok.set(hero_reset_tok().wrapping_add(1));
                                    },
                                    span { class: "atv-hero-bar-track",
                                        if is_act {
                                            span {
                                                key: "hfill-{idx}-{reset_k}",
                                                class: "atv-hero-bar-fill",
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
