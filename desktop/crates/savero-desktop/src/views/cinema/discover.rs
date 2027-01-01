use super::*;
use crate::icons::{ICON_COMPASS, ICON_FILTER};
use savero_core::models::{
    CinemaDiscoverFilters, CinemaDiscoverMediaFilter, CinemaDiscoverSort, TMDB_DISCOVER_COUNTRIES,
    TMDB_DISCOVER_GENRES,
};

const RATING_FILTER_OPTIONS: [(&str, &str); 4] = [
    ("6.5", "6.5+"),
    ("7.0", "7.0+"),
    ("7.5", "7.5+"),
    ("8.0", "8.0+"),
];

const fn sort_select_value(sort: CinemaDiscoverSort) -> &'static str {
    match sort {
        CinemaDiscoverSort::Popularity => "popularity",
        CinemaDiscoverSort::Rating => "rating",
        CinemaDiscoverSort::ReleaseDate => "release_date",
        CinemaDiscoverSort::VoteCount => "vote_count",
    }
}

fn sort_from_select_value(raw: &str) -> CinemaDiscoverSort {
    match raw {
        "rating" => CinemaDiscoverSort::Rating,
        "release_date" => CinemaDiscoverSort::ReleaseDate,
        "vote_count" => CinemaDiscoverSort::VoteCount,
        _ => CinemaDiscoverSort::Popularity,
    }
}

fn rating_select_value(min_rating: Option<f64>) -> &'static str {
    match min_rating {
        Some(v) if v >= 7.95 => "8.0",
        Some(v) if v >= 7.45 => "7.5",
        Some(v) if v >= 6.95 => "7.0",
        Some(v) if v >= 6.45 => "6.5",
        _ => "",
    }
}

fn format_duration_badge(
    media_type: CinemaMediaType,
    runtime_minutes: Option<i32>,
    total_seasons: Option<i32>,
) -> Option<String> {
    if media_type != CinemaMediaType::Movie {
        total_seasons
            .filter(|&s| s > 0)
            .map(|s| format!("{s} Season"))
    } else {
        runtime_minutes.filter(|&m| m > 0).map(|m| {
            if m >= 60 {
                format!("{}j {}m", m / 60, m % 60)
            } else {
                format!("{m}m")
            }
        })
    }
}

fn toggle_discover_my_list(mut state: AppState, item: CinemaCatalogItem) {
    let Some(supa) = (state.supabase)() else {
        return;
    };
    let exists = state
        .my_list
        .peek()
        .iter()
        .any(|m| m.tmdb_id == item.tmdb_id && m.media_type == item.media_type);
    spawn(async move {
        let res = if exists {
            supa.remove_cinema_my_list_item(item.media_type, item.tmdb_id)
                .await
        } else {
            supa.save_cinema_my_list_item(&item).await
        };
        if res.is_ok() {
            if let Ok(list) = supa.load_cinema_my_list().await {
                state.my_list.set(list);
            }
            state.show_toast(if exists {
                "Dihapus dari My List"
            } else {
                "Ditambahkan ke My List"
            });
        }
    });
}

/// Split-View Cinema Discover Workspace:
/// - Left column: live multi-filter catalog (`Semua | Film | Serial | Anime` + 6 compact dropdowns)
///   and 16:9 titled-backdrop grid with incremental pagination.
/// - Right column: sticky live inspector with ambient `w300` backdrop scrim, official PNG logo,
///   clickable cast/directors, and direct Play / My List / Detail & Ulasan actions.
#[component]
pub(super) fn CinemaDiscoverView() -> Element {
    let mut state = use_context::<AppState>();

    let filters = (state.cinema_discover_filters)();
    let items = (state.cinema_discover_items)();
    let page = (state.cinema_discover_page)();
    let total_pages = (state.cinema_discover_total_pages)();
    let total_results = (state.cinema_discover_total_results)();
    let loading = (state.cinema_discover_loading)();
    let selected_item = (state.cinema_discover_selected)();
    let selected_detail = (state.cinema_discover_selected_detail)();
    let artworks = state.card_artworks.read().clone();

    let sort_val = sort_select_value(filters.sort);
    let genre_val = filters.genre_id.map_or_else(String::new, |g| g.to_string());
    let year_val = filters.year.map_or_else(String::new, |y| y.to_string());
    let country_val = filters.origin_country.clone().unwrap_or_default();
    let platform_val = filters.platform_id.clone().unwrap_or_default();
    let rating_val = rating_select_value(filters.min_rating);

    let filters_for_sort = filters.clone();
    let filters_for_genre = filters.clone();
    let filters_for_year = filters.clone();
    let filters_for_country = filters.clone();
    let filters_for_platform = filters.clone();
    let filters_for_rating = filters.clone();
    let filters_for_more = filters.clone();

    // Hydrate selected inspector data (detail + artwork fallback while detail fetch completes)
    let inspector_view = selected_item.clone().map(|sel| {
        let art = artworks.get(&(sel.media_type, sel.tmdb_id)).cloned();
        let det_ref = selected_detail
            .as_ref()
            .filter(|d| d.tmdb_id == sel.tmdb_id && d.media_type == sel.media_type);
        let title = det_ref
            .map(|d| d.title.clone())
            .unwrap_or_else(|| sel.title.clone());
        let logo_url = det_ref
            .and_then(|d| d.logo_url.clone())
            .or_else(|| sel.logo_url.clone())
            .or_else(|| art.as_ref().and_then(|a| a.logo_url.clone()));
        let overview = det_ref
            .map(|d| d.overview.as_str())
            .filter(|s| !s.trim().is_empty())
            .unwrap_or(sel.overview.as_str())
            .trim()
            .to_owned();
        let year = det_ref.and_then(|d| d.release_year).or(sel.release_year);
        let vote = det_ref
            .map(|d| d.vote_average)
            .filter(|v| v.is_finite() && *v > 0.0)
            .unwrap_or(sel.vote_average);
        let cert = det_ref
            .and_then(|d| d.certification.clone())
            .or_else(|| art.as_ref().and_then(|a| a.certification.clone()));
        let runtime_min = det_ref
            .and_then(|d| d.runtime_minutes)
            .or_else(|| art.as_ref().and_then(|a| a.runtime_minutes));
        let total_seasons = det_ref
            .and_then(|d| d.total_seasons)
            .or_else(|| art.as_ref().and_then(|a| a.seasons_count));
        let duration_label = format_duration_badge(sel.media_type, runtime_min, total_seasons);
        let genres: Vec<String> = det_ref
            .map(|d| d.genres.clone())
            .filter(|g| !g.is_empty())
            .or_else(|| art.as_ref().map(|a| a.genres.clone()))
            .unwrap_or_default();
        let cast = det_ref.map(|d| d.cast.clone()).unwrap_or_default();
        let directors = det_ref.map(|d| d.directors.clone()).unwrap_or_default();
        let in_list = state
            .my_list
            .read()
            .iter()
            .any(|m| m.tmdb_id == sel.tmdb_id && m.media_type == sel.media_type);

        let mut pb = sel.to_playback_item();
        if let Some(d) = det_ref {
            pb.imdb_id = d.imdb_id.clone();
            pb.total_seasons = d.total_seasons;
            pb.total_episodes = d.total_episodes;
        }
        let ambient_bg = sel.thumb_backdrop_url();

        (
            sel,
            title,
            logo_url,
            overview,
            year,
            vote,
            cert,
            duration_label,
            genres,
            cast,
            directors,
            in_list,
            pb,
            ambient_bg,
        )
    });

    rsx! {
        div { class: "disc-page stage-fade",
            // Left Column: Filter Bar + 16:9 Titled Backdrop Grid + Load More Footer
            div { class: "disc-left",
                header { class: "disc-head",
                    div { class: "disc-head-left",
                        button {
                            r#type: "button",
                            class: "disc-back-btn",
                            title: "Kembali",
                            onclick: move |_| {
                                if state.can_nav_back() {
                                    state.nav_back();
                                } else {
                                    state.close_cinema_discover();
                                }
                            },
                            SvgIcon { path: ICON_BACK, size: 15 }
                        }
                        div { class: "disc-title-wrap",
                            SvgIcon { path: ICON_COMPASS, size: 18 }
                            h1 { class: "disc-title", "Jelajah Katalog" }
                            span { class: "disc-count-badge tnum", "{total_results} judul" }
                        }
                    }

                    if filters.has_active_filters() {
                        button {
                            r#type: "button",
                            class: "disc-reset-btn",
                            onclick: move |_| {
                                state.load_cinema_discover(CinemaDiscoverFilters::default(), 1, false);
                            },
                            SvgIcon { path: ICON_ROTATE_CCW, size: 13 }
                            span { "Reset Filter" }
                        }
                    }
                }

                div { class: "disc-filters",
                    div { class: "disc-media-pills",
                        for mf in CinemaDiscoverMediaFilter::ALL {
                            {
                                let is_active = filters.media == mf;
                                let filters_media = filters.clone();
                                rsx! {
                                    button {
                                        key: "dmf-{mf.as_str()}",
                                        r#type: "button",
                                        class: if is_active { "disc-media-pill active" } else { "disc-media-pill" },
                                        onclick: move |_| {
                                            let mut next = filters_media.clone();
                                            next.media = mf;
                                            state.load_cinema_discover(next, 1, false);
                                        },
                                        "{mf.label()}"
                                    }
                                }
                            }
                        }
                    }

                    div { class: "disc-select-row",
                        span { class: "disc-filter-ico", title: "Filter katalog",
                            SvgIcon { path: ICON_FILTER, size: 13 }
                        }

                        // Urutan
                        label { class: "disc-select-wrap",
                            span { class: "disc-select-label", "Urutan" }
                            select {
                                class: "disc-select",
                                value: "{sort_val}",
                                onchange: move |ev| {
                                    let mut next = filters_for_sort.clone();
                                    next.sort = sort_from_select_value(&ev.value());
                                    state.load_cinema_discover(next, 1, false);
                                },
                                for s in CinemaDiscoverSort::ALL {
                                    {
                                        let sv = sort_select_value(s);
                                        rsx! {
                                            option {
                                                key: "dsort-{sv}",
                                                value: "{sv}",
                                                selected: sort_val == sv,
                                                "{s.label()}"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Genre
                        label { class: "disc-select-wrap",
                            span { class: "disc-select-label", "Genre" }
                            select {
                                class: "disc-select",
                                value: "{genre_val}",
                                onchange: move |ev| {
                                    let mut next = filters_for_genre.clone();
                                    next.genre_id = ev.value().trim().parse::<i32>().ok();
                                    state.load_cinema_discover(next, 1, false);
                                },
                                option { value: "", selected: genre_val.is_empty(), "Semua Genre" }
                                for &(gid, glabel) in TMDB_DISCOVER_GENRES {
                                    {
                                        let gstr = gid.to_string();
                                        rsx! {
                                            option {
                                                key: "dgen-{gid}",
                                                value: "{gstr}",
                                                selected: genre_val == gstr,
                                                "{glabel}"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Tahun (2026 down to 1990)
                        label { class: "disc-select-wrap",
                            span { class: "disc-select-label", "Tahun" }
                            select {
                                class: "disc-select tnum",
                                value: "{year_val}",
                                onchange: move |ev| {
                                    let mut next = filters_for_year.clone();
                                    next.year = ev.value().trim().parse::<i32>().ok();
                                    state.load_cinema_discover(next, 1, false);
                                },
                                option { value: "", selected: year_val.is_empty(), "Semua Tahun" }
                                for y in (1990..=2026).rev() {
                                    {
                                        let ystr = y.to_string();
                                        rsx! {
                                            option {
                                                key: "dyr-{y}",
                                                value: "{ystr}",
                                                selected: year_val == ystr,
                                                "{y}"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Negara
                        label { class: "disc-select-wrap",
                            span { class: "disc-select-label", "Negara" }
                            select {
                                class: "disc-select",
                                value: "{country_val}",
                                onchange: move |ev| {
                                    let mut next = filters_for_country.clone();
                                    let val = ev.value().trim().to_owned();
                                    next.origin_country = (!val.is_empty()).then_some(val);
                                    state.load_cinema_discover(next, 1, false);
                                },
                                option { value: "", selected: country_val.is_empty(), "Semua Negara" }
                                for &(code, cname) in TMDB_DISCOVER_COUNTRIES {
                                    option {
                                        key: "dctry-{code}",
                                        value: "{code}",
                                        selected: country_val == code,
                                        "{cname}"
                                    }
                                }
                            }
                        }

                        // Platform
                        label { class: "disc-select-wrap",
                            span { class: "disc-select-label", "Platform" }
                            select {
                                class: "disc-select",
                                value: "{platform_val}",
                                onchange: move |ev| {
                                    let mut next = filters_for_platform.clone();
                                    let val = ev.value().trim().to_owned();
                                    next.platform_id = (!val.is_empty()).then_some(val);
                                    state.load_cinema_discover(next, 1, false);
                                },
                                option { value: "", selected: platform_val.is_empty(), "Semua Platform" }
                                for plat in CINEMA_PLATFORMS {
                                    option {
                                        key: "dplat-{plat.id}",
                                        value: "{plat.id}",
                                        selected: platform_val == plat.id,
                                        "{plat.label}"
                                    }
                                }
                            }
                        }

                        // Min. Rating
                        label { class: "disc-select-wrap",
                            span { class: "disc-select-label", "Min. Rating" }
                            select {
                                class: "disc-select tnum",
                                value: "{rating_val}",
                                onchange: move |ev| {
                                    let mut next = filters_for_rating.clone();
                                    next.min_rating = ev
                                        .value()
                                        .trim()
                                        .parse::<f64>()
                                        .ok()
                                        .filter(|v| v.is_finite() && *v > 0.0);
                                    state.load_cinema_discover(next, 1, false);
                                },
                                option { value: "", selected: rating_val.is_empty(), "Semua Rating" }
                                for (rval, rlbl) in RATING_FILTER_OPTIONS {
                                    option {
                                        key: "drat-{rval}",
                                        value: "{rval}",
                                        selected: rating_val == rval,
                                        "{rlbl}"
                                    }
                                }
                            }
                        }
                    }
                }

                // 16:9 Titled Backdrop Grid
                if loading && items.is_empty() {
                    div { class: "disc-grid",
                        for idx in 0..12 {
                            div { key: "dskel-{idx}", class: "disc-card is-skeleton",
                                div { class: "disc-card-media skel-block" }
                                div { class: "disc-card-foot",
                                    div { class: "skel-block disc-skel-line" }
                                }
                            }
                        }
                    }
                } else if !loading && items.is_empty() {
                    div { class: "disc-empty",
                        SvgIcon { path: ICON_COMPASS, size: 28 }
                        h3 { class: "disc-empty-title", "Tidak ada judul yang cocok" }
                        p { class: "disc-empty-sub",
                            "Coba ubah kombinasi genre, tahun, platform, atau rating minimum."
                        }
                        if filters.has_active_filters() {
                            button {
                                r#type: "button",
                                class: "disc-reset-btn",
                                onclick: move |_| {
                                    state.load_cinema_discover(CinemaDiscoverFilters::default(), 1, false);
                                },
                                SvgIcon { path: ICON_ROTATE_CCW, size: 13 }
                                span { "Reset Filter" }
                            }
                        }
                    }
                } else {
                    div { class: "disc-grid",
                        for item in items.iter() {
                            {
                                let is_selected = selected_item.as_ref().is_some_and(|s| {
                                    s.tmdb_id == item.tmdb_id && s.media_type == item.media_type
                                });
                                let art = if item.titled_backdrop_url.is_none()
                                    && item.logo_url.is_none()
                                {
                                    artworks.get(&(item.media_type, item.tmdb_id))
                                } else {
                                    None
                                };
                                let titled_bg = item.titled_backdrop_url.clone().or_else(|| {
                                    art.and_then(|a| a.titled_backdrop_url.clone())
                                });
                                let logo_url = item
                                    .logo_url
                                    .clone()
                                    .or_else(|| art.and_then(|a| a.logo_url.clone()));
                                let overlay_logo = if titled_bg.is_none() {
                                    logo_url
                                } else {
                                    None
                                };
                                let display_bg =
                                    titled_bg.or_else(|| item.card_backdrop_url());
                                let item_hover = item.clone();
                                let item_click = item.clone();
                                let item_dbl = item.clone();
                                let media_lbl = item.media_type.label();
                                rsx! {
                                    div {
                                        key: "dc-{item.media_type.as_str()}-{item.tmdb_id}",
                                        class: if is_selected { "disc-card is-selected" } else { "disc-card" },
                                        onmouseenter: move |_| state.inspect_discover_item(item_hover.clone()),
                                        onclick: move |_| state.inspect_discover_item(item_click.clone()),
                                        ondoubleclick: move |_| {
                                            state.cinema_consecutive_binge_eps.set(0);
                                            state.open_cinema_player(item_dbl.to_playback_item(), false);
                                        },
                                        div { class: "disc-card-media",
                                            if let Some(bg) = &display_bg {
                                                img {
                                                    class: "disc-card-img",
                                                    src: "{bg}",
                                                    alt: "{item.title}",
                                                    loading: "lazy",
                                                    decoding: "async",
                                                }
                                            }
                                            if let Some(lg) = &overlay_logo {
                                                div { class: "disc-card-scrim" }
                                                div { class: "disc-card-logo-wrap",
                                                    img {
                                                        class: "disc-card-logo",
                                                        src: "{lg}",
                                                        alt: "{item.title}",
                                                        loading: "lazy",
                                                        decoding: "async",
                                                    }
                                                }
                                            }
                                            span { class: "disc-badge-media", "{media_lbl}" }
                                            if item.vote_average.is_finite() && item.vote_average > 0.0 {
                                                span { class: "disc-badge-rating tnum",
                                                    SvgIcon {
                                                        path: ICON_STAR,
                                                        size: 11,
                                                        filled: true,
                                                        color: "#A1A1AA".to_owned(),
                                                    }
                                                    span { "{item.vote_average:.1}" }
                                                }
                                            }
                                        }
                                        div { class: "disc-card-foot",
                                            span { class: "disc-card-title truncate", "{item.title}" }
                                            if let Some(y) = item.release_year {
                                                span { class: "disc-card-year tnum", "{y}" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Pagination Footer
                    if page < total_pages {
                        div { class: "disc-more-wrap",
                            button {
                                r#type: "button",
                                class: "disc-more-btn",
                                disabled: loading,
                                onclick: move |_| {
                                    state.load_cinema_discover(
                                        filters_for_more.clone(),
                                        page.saturating_add(1),
                                        true,
                                    );
                                },
                                if loading {
                                    div { class: "spinner", style: "width:14px;height:14px;" }
                                    span { "Memuat…" }
                                } else {
                                    span { "Muat Lebih Banyak" }
                                }
                            }
                            span { class: "disc-page-meta tnum", "Halaman {page} dari {total_pages}" }
                        }
                    }
                }
            }

            // Right Column: Sticky Live Inspector
            aside { class: "disc-inspector",
                if let Some((
                    sel,
                    title,
                    logo_url,
                    overview,
                    year,
                    vote,
                    cert,
                    duration_label,
                    genres,
                    cast,
                    directors,
                    in_list,
                    pb,
                    ambient_bg,
                )) = inspector_view
                {
                    {
                        let item_for_detail = sel.clone();
                        let item_for_list = sel.clone();
                        let pb_for_play = pb;
                        let dir_label = if sel.media_type == CinemaMediaType::Movie {
                            "Sutradara"
                        } else {
                            "Sutradara / Kreator"
                        };
                        let media_lbl = sel.media_type.label();
                        rsx! {
                            div { class: "disc-insp-bg", "aria-hidden": "true",
                                if let Some(bg) = &ambient_bg {
                                    img {
                                        class: "disc-insp-bg-img",
                                        src: "{bg}",
                                        alt: "",
                                        decoding: "async",
                                    }
                                }
                                div { class: "disc-insp-bg-scrim" }
                            }

                            div { class: "disc-insp-body",
                                div { class: "disc-insp-lockup",
                                    if let Some(lg) = &logo_url {
                                        img {
                                            class: "disc-insp-logo",
                                            src: "{lg}",
                                            alt: "{title}",
                                            decoding: "async",
                                        }
                                    } else {
                                        h2 { class: "disc-insp-title", "{title}" }
                                    }
                                }

                                div { class: "disc-insp-meta tnum",
                                    if let Some(y) = year {
                                        span { "{y}" }
                                    }
                                    if let Some(dur) = &duration_label {
                                        span { "{dur}" }
                                    }
                                    if let Some(c) = &cert {
                                        span { class: "nf-cert-box", "{c}" }
                                    }
                                    if vote.is_finite() && vote > 0.0 {
                                        span { class: "disc-insp-star",
                                            SvgIcon {
                                                path: ICON_STAR,
                                                size: 12,
                                                filled: true,
                                                color: "#A1A1AA".to_owned(),
                                            }
                                            span { "{vote:.1}" }
                                        }
                                    }
                                    span { class: "disc-insp-type", "{media_lbl}" }
                                }

                                if !overview.is_empty() {
                                    p { class: "disc-insp-overview", "{overview}" }
                                }

                                if !genres.is_empty() {
                                    div { class: "disc-chip-row",
                                        for (gi, g) in genres.iter().take(5).enumerate() {
                                            span { key: "dg-{gi}-{g}", class: "disc-chip", "{g}" }
                                        }
                                    }
                                }

                                if !cast.is_empty() {
                                    div { class: "disc-people-block",
                                        span { class: "disc-people-label", "Pemeran" }
                                        div { class: "disc-chip-row",
                                            for (ci, member) in cast.iter().take(5).enumerate() {
                                                {
                                                    let pid = member.id;
                                                    let pname = member.name.clone();
                                                    rsx! {
                                                        if pid > 0 {
                                                            button {
                                                                key: "dcast-{ci}-{pid}",
                                                                r#type: "button",
                                                                class: "disc-person-pill",
                                                                onclick: move |_| {
                                                                    state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                        id: pid,
                                                                        name: pname.clone(),
                                                                        prefer_directing: false,
                                                                    });
                                                                },
                                                                "{member.name}"
                                                            }
                                                        } else {
                                                            span {
                                                                key: "dcast-s-{ci}-{member.name}",
                                                                class: "disc-chip",
                                                                "{member.name}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                if !directors.is_empty() {
                                    div { class: "disc-people-block",
                                        span { class: "disc-people-label", "{dir_label}" }
                                        div { class: "disc-chip-row",
                                            for (di, dir) in directors.iter().take(3).enumerate() {
                                                {
                                                    let did = dir.id;
                                                    let dname = dir.name.clone();
                                                    rsx! {
                                                        if did > 0 {
                                                            button {
                                                                key: "ddir-{di}-{did}",
                                                                r#type: "button",
                                                                class: "disc-person-pill",
                                                                onclick: move |_| {
                                                                    state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                        id: did,
                                                                        name: dname.clone(),
                                                                        prefer_directing: true,
                                                                    });
                                                                },
                                                                "{dir.name}"
                                                            }
                                                        } else {
                                                            span {
                                                                key: "ddir-s-{di}-{dir.name}",
                                                                class: "disc-chip",
                                                                "{dir.name}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                div { class: "disc-insp-actions",
                                    button {
                                        r#type: "button",
                                        class: "disc-btn-ghost",
                                        onclick: move |_| state.open_cinema_detail(item_for_detail.clone()),
                                        SvgIcon { path: ICON_INFO, size: 15 }
                                        span { "Detail & Ulasan" }
                                    }
                                    button {
                                        r#type: "button",
                                        class: if in_list { "disc-btn-ghost is-active" } else { "disc-btn-ghost" },
                                        onclick: move |_| toggle_discover_my_list(state, item_for_list.clone()),
                                        MorphPlusCheckSvg { checked: in_list, size: 14 }
                                        span { if in_list { "Di My List" } else { "My List" } }
                                    }
                                    button {
                                        r#type: "button",
                                        class: "atv-btn-white disc-btn-play",
                                        onclick: move |_| {
                                            state.cinema_consecutive_binge_eps.set(0);
                                            state.open_cinema_player(pb_for_play.clone(), false);
                                        },
                                        SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                        span { "Putar" }
                                    }
                                }
                            }
                        }
                    }
                } else {
                    div { class: "disc-insp-empty",
                        SvgIcon { path: ICON_COMPASS, size: 28 }
                        p { class: "disc-insp-empty-text",
                            "Arahkan kursor atau klik salah satu judul untuk melihat detail cepat."
                        }
                    }
                }
            }
        }
    }
}
