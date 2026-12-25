//! Borderless 7Movies.mn × Apple TV macOS × GogoFlix Cinema Experience:
//! - Rounded Hero Showcase with Ambient Radial Bleed, Official TMDB PNG Logo & 5-Thumb Carousel Switcher
//! - Continue Watching (16:9 stills + flush bar + Savero/Soffie Chibi badge + Clear History)
//! - Top 10 Today (2:3 posters + thin hollow-outlined numerals)
//! - Large Borderless 16:9 Titled Backdrop Shelves with Hover Play/+ & Delayed Muted YouTube Trailer
//! - Full-Canvas 7Movies Search Overlay & Full-Canvas Cinematic Detail Page (zero API blocking!)
//! - Laman Player & True Fullscreen Theater with Working Play/Pause, Netflix Pause Screen Overlay,
//!   Right-to-Left Timestamped Chibi Danmaku, Provider-First + Auto-Sync Intro Subtitles,
//!   Persisted Video Quality (Auto default), and Concurrent Server Ping Switcher!

use crate::icons::{
    EqualizerBarsSvg, ICON_BACK, ICON_CHEVRON_LEFT, ICON_CHEVRON_RIGHT, ICON_CLOSE, ICON_DANMAKU,
    ICON_INFO, ICON_PHONE, ICON_PIP, ICON_PLAY, ICON_QUALITY, ICON_SEARCH, ICON_SEND, ICON_SERVER,
    ICON_SHARE, ICON_SKIP_NEXT, ICON_SMILE, ICON_STAR, ICON_SUBTITLES, ICON_USERS,
    MorphFullscreenSvg, MorphPlayPauseSvg, MorphPlusCheckSvg, MorphVolumeSvg, SvgIcon,
};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_core::embed_providers::{EmbedUrlOptions, build_embed_url, fnv1a64};
use savero_core::models::{
    CINEMA_PLATFORMS, ChatRichCard, ChatThreadKind, CinemaCatalogItem, CinemaDanmakuRow,
    CinemaMediaType, CinemaPlaybackItem, CinemaTitleDetail, CoupleProfile, EmbedProviderId,
    format_mm_ss,
};
use savero_core::recommendation::rank_recommendations;
use savero_core::subtitles::{
    active_cue_at_with_offset, estimate_intro_offset_sec, snap_offset_to_nearest_cue,
};

#[derive(Clone, Copy, PartialEq, Eq)]
enum CinemaBrowseNav {
    All,
    Movies,
    Tv,
    Anime,
    MyList,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum WatchPageTab {
    Episodes,
    Comments,
    Related,
}

const QUICK_REACTIONS: [&str; 6] = ["❤️", "😂", "😱", "😭", "🔥", "🍿"];
const QUALITY_CHOICES: [(&str, &str); 5] = [
    ("auto", "Auto"),
    ("1080p", "1080p HD"),
    ("720p", "720p HD"),
    ("480p", "480p SD"),
    ("360p", "360p Hemat"),
];

#[component]
pub fn CinemaWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut active_nav = use_signal(|| CinemaBrowseNav::All);
    let mut hero_index = use_signal(|| 0usize);
    let mut hero_paused = use_signal(|| false);

    let active_playback = (state.active_playback)();
    let cinema_pip = (state.cinema_pip_mode)();
    let cinema_fullscreen = (state.cinema_fullscreen)();
    let search_open = (state.cinema_search_open)();
    let detail_page = (state.detail_modal)();

    // 1. Active Laman Player OR True Fullscreen Theater Mode
    if let Some(item) = active_playback
        && !cinema_pip
    {
        return rsx! { CinemaPlayerWorkspaceView { item, is_fullscreen: cinema_fullscreen } };
    }

    // 2. Full-Canvas 7Movies Search View (triggered via topbar 🔍)
    if search_open {
        return rsx! { CinemaFullSearchView {} };
    }

    // 3. Full-Canvas Cinematic Detail Page (like 7Movies /tv/82596 — NEVER a cramped box modal!)
    if let Some(det) = detail_page {
        return rsx! { CinemaFullDetailView { det } };
    }

    let trending_movies = (state.trending_movies)();
    let trending_tv = (state.trending_tv)();
    let popular_anime = (state.popular_anime)();
    let continue_watching = (state.continue_watching)();
    let my_list = (state.my_list)();
    let latest_comments = (state.latest_comments)();
    let selected_platform = (state.selected_platform_id)();
    let platform_items = (state.platform_items)();
    let artworks = (state.card_artworks)();

    // Auto-advance 5-slide Hero Showcase every 7 seconds unless paused
    use_effect(move || {
        spawn(async move {
            loop {
                tokio::time::sleep(std::time::Duration::from_secs(7)).await;
                if !hero_paused()
                    && (state.active_playback)().is_none()
                    && (state.detail_modal)().is_none()
                    && !(state.cinema_search_open)()
                {
                    hero_index.set((hero_index() + 1) % 5);
                }
            }
        });
    });

    // Multi-signal "You May Also Like" recommendation ranking
    let mut pool = Vec::with_capacity(trending_movies.len() + trending_tv.len());
    pool.extend(trending_movies.iter().cloned());
    pool.extend(trending_tv.iter().cloned());
    let preferred_genres: Vec<i32> = my_list
        .iter()
        .flat_map(|m| m.genre_ids.iter().copied())
        .collect();
    let recs = rank_recommendations(&pool, &continue_watching, &preferred_genres, 14);

    // Build 5-slide Hero Showcase pool
    let hero_slides: Vec<CinemaCatalogItem> = match active_nav() {
        CinemaBrowseNav::Tv => trending_tv.iter().take(5).cloned().collect(),
        CinemaBrowseNav::Anime => popular_anime.iter().take(5).cloned().collect(),
        _ => {
            let mut list = Vec::with_capacity(5);
            for i in 0..3 {
                if let Some(m) = trending_movies.get(i) {
                    list.push(m.clone());
                }
                if list.len() < 5
                    && let Some(t) = trending_tv.get(i)
                {
                    list.push(t.clone());
                }
            }
            list.truncate(5);
            list
        }
    };
    let active_hero = hero_slides
        .get(hero_index() % hero_slides.len().max(1))
        .or_else(|| hero_slides.first())
        .cloned();

    // Top 10 Today pool (mix of top movies & TV)
    let mut top10: Vec<CinemaCatalogItem> = Vec::with_capacity(10);
    for i in 0..10 {
        if let Some(m) = trending_movies.get(i) {
            top10.push(m.clone());
        }
        if top10.len() >= 10 {
            break;
        }
        if let Some(t) = trending_tv.get(i) {
            top10.push(t.clone());
        }
        if top10.len() >= 10 {
            break;
        }
    }
    top10.truncate(10);

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };

    let toggle_my_list = move |item: CinemaCatalogItem| {
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let exists = (state.my_list)()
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
    };

    let is_light_theme = (state.prefs)().theme.resolve().is_light;
    let has_fullbleed_hero = active_nav() != CinemaBrowseNav::MyList && active_hero.is_some();

    rsx! {
        div { class: "atv-cinema-scroll stage-fade",
            // 1. Full-Bleed Edge-to-Edge GogoFlix × Netflix Hero (ZERO Container Box, Blurs Seamlessly Downward!)
            if has_fullbleed_hero {
                if let Some(h) = &active_hero {
                    {
                        let h_play = h.to_playback_item();
                        let h_det = h.clone();
                        let h_ml = h.clone();
                        let in_list = my_list.iter().any(|m| m.tmdb_id == h.tmdb_id);
                        let hero_logo = h.logo_url.clone().or_else(|| {
                            artworks
                                .get(&(h.media_type, h.tmdb_id))
                                .and_then(|a| a.logo_url.clone())
                        });
                        let cur_idx = hero_index() % hero_slides.len().max(1);
                        rsx! {
                            section { class: "atv-hero-showcase",
                                if let Some(bg) = h.backdrop_url() {
                                    img {
                                        key: "hero-bg-{h.tmdb_id}",
                                        class: "atv-hero-img",
                                        src: "{bg}",
                                    }
                                }
                                div { class: "atv-hero-scrim" }
                                div { class: "atv-hero-bottom-blur" }

                                div { class: "atv-hero-lockup",
                                    if let Some(logo) = hero_logo {
                                        img {
                                            class: "atv-hero-logo",
                                            src: "{logo}",
                                            alt: "{h.title}",
                                        }
                                    } else {
                                        h1 { class: "atv-hero-title clamp-2", "{h.title}" }
                                    }

                                    div { class: "atv-hero-meta tnum",
                                        span { style: "display:inline-flex;align-items:center;gap:4px;color:#F6C343;font-weight:600;",
                                            SvgIcon { path: ICON_STAR, size: 12, filled: true, color: "#F6C343".to_owned() }
                                            "{h.vote_average:.1}"
                                        }
                                        if let Some(y) = h.release_year {
                                            span { "· {y}" }
                                        }
                                        span { "· {h.media_type.label()}" }
                                    }

                                    p { class: "atv-hero-overview clamp-2", "{h.overview}" }

                                    div { class: "atv-hero-actions",
                                        button {
                                            class: "atv-btn-white",
                                            onclick: move |_| state.open_cinema_player(h_play.clone(), true),
                                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                            "Putar"
                                        }
                                        button {
                                            class: "atv-btn-glass",
                                            onclick: move |_| open_detail(h_det.clone()),
                                            SvgIcon { path: ICON_INFO, size: 15 }
                                            "Selengkapnya"
                                        }
                                        button {
                                            class: "atv-icon-glass",
                                            title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                            onclick: move |_| toggle_my_list(h_ml.clone()),
                                            MorphPlusCheckSvg { checked: in_list, size: 16 }
                                        }
                                    }
                                }

                                // Bottom-Right 5-Thumbnail Carousel Switcher + Morphing Pause Button
                                if hero_slides.len() > 1 {
                                    div { class: "atv-hero-thumbs",
                                        for (idx, sl) in hero_slides.iter().enumerate() {
                                            {
                                                let thumb_u = sl
                                                    .backdrop_url()
                                                    .or_else(|| sl.poster_url())
                                                    .unwrap_or_default();
                                                let is_act = idx == cur_idx;
                                                rsx! {
                                                    button {
                                                        key: "ht-{sl.tmdb_id}",
                                                        class: if is_act { "atv-hero-thumb active" } else { "atv-hero-thumb" },
                                                        title: "{sl.title}",
                                                        onclick: move |_| hero_index.set(idx),
                                                        if !thumb_u.is_empty() {
                                                            img { src: "{thumb_u}" }
                                                        }
                                                        if is_act && !hero_paused() {
                                                            div {
                                                                key: "prog-{idx}",
                                                                class: "atv-hero-thumb-progress",
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        button {
                                            class: "atv-hero-pause-btn",
                                            title: if hero_paused() { "Lanjutkan rotasi" } else { "Jeda rotasi" },
                                            onclick: move |_| hero_paused.set(!hero_paused()),
                                            MorphPlayPauseSvg {
                                                is_playing: !hero_paused(),
                                                size: 12,
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            div { class: if has_fullbleed_hero { "atv-cinema-inner over-hero" } else { "atv-cinema-inner" },

                // 2. Clean Inline Sub-Filter & Platform Strip (ZERO glow, quiet borderless chips)
                div { class: "atv-filter-bar",
                    div { class: "atv-cat-links",
                        for (label, nav_kind) in [
                            ("Semua", CinemaBrowseNav::All),
                            ("Film", CinemaBrowseNav::Movies),
                            ("Serial", CinemaBrowseNav::Tv),
                            ("Anime", CinemaBrowseNav::Anime),
                            ("My List", CinemaBrowseNav::MyList),
                        ] {
                            button {
                                class: if active_nav() == nav_kind { "atv-cat-pill active" } else { "atv-cat-pill" },
                                onclick: move |_| active_nav.set(nav_kind),
                                "{label}"
                            }
                        }
                    }

                    div { class: "atv-platform-strip",
                        for plat in CINEMA_PLATFORMS {
                            {
                                let is_sel = selected_platform.as_deref() == Some(plat.id);
                                let logo_file = if plat.id == "disney" && is_light_theme {
                                    "platform-disney-light.png"
                                } else {
                                    plat.logo_file
                                };
                                let is_dark_tpl = !is_light_theme && logo_file.contains("-tpl.");
                                rsx! {
                                    button {
                                        key: "{plat.id}",
                                        class: if is_sel { "atv-plat-btn active" } else { "atv-plat-btn" },
                                        title: "{plat.label}",
                                        onclick: move |_| {
                                            if is_sel {
                                                state.selected_platform_id.set(None);
                                                state.platform_items.set(Vec::new());
                                            } else {
                                                state.selected_platform_id.set(Some(plat.id.to_owned()));
                                                let tmdb = (state.tmdb)();
                                                let mt = match active_nav() {
                                                    CinemaBrowseNav::Tv => CinemaMediaType::Tv,
                                                    CinemaBrowseNav::Anime => CinemaMediaType::Anime,
                                                    _ => CinemaMediaType::Movie,
                                                };
                                                spawn(async move {
                                                    if let Ok(found) = tmdb.discover_by_provider(plat.tmdb_provider_id, mt).await {
                                                        let enriched = tmdb.enrich_catalog_artworks(&found, 10).await;
                                                        if !enriched.is_empty() {
                                                            state.card_artworks.write().extend(enriched);
                                                        }
                                                        state.platform_items.set(found);
                                                    }
                                                });
                                            }
                                        },
                                        img {
                                            class: if is_dark_tpl { "nf-logo-tpl-dark" } else { "" },
                                            src: state.platform_logo_url(logo_file),
                                        }
                                        span { "{plat.label}" }
                                    }
                                }
                            }
                        }
                    }
                }

                if active_nav() == CinemaBrowseNav::MyList {
                    section { class: "atv-shelf-section",
                        h2 { class: "atv-row-title", "My List Berdua" }
                        if my_list.is_empty() {
                            div { style: "padding:40px 0;color:var(--muted-ink);font-size:13px;",
                                "Belum ada tontonan tersimpan di My List."
                            }
                        } else {
                            div { class: "atv-grid-16x9",
                                for item in my_list.iter() {
                                    TitledBackdropCard {
                                        item: item.clone(),
                                        on_select: open_detail,
                                        on_toggle_list: toggle_my_list,
                                    }
                                }
                            }
                        }
                    }
                } else {
                    if let Some(pid) = &selected_platform {
                        if !platform_items.is_empty() {
                            CinemaTitledShelf {
                                rail_id: "rail-platform",
                                title: format!("Populer di {}", pid.to_ascii_uppercase()),
                                items: platform_items,
                                on_select: open_detail,
                                on_toggle_list: toggle_my_list,
                            }
                        }
                    }

                    // 3. Continue Watching Row (16:9 Titled Backdrop / PNG Logo + Flush Bar + Chibi Badge)
                    if !continue_watching.is_empty() {
                        section { class: "atv-shelf-section",
                            div { class: "atv-row-head",
                                h2 { class: "atv-row-title", "Lanjutkan Menonton" }
                                button {
                                    class: "btn-ghost",
                                    style: "font-size:12px;",
                                    onclick: move |_| {
                                        if let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) {
                                            spawn(async move {
                                                if supa.clear_cinema_watch_progress(me).await.is_ok()
                                                    && let Ok(rows) = supa.load_cinema_watch_progress(40).await
                                                {
                                                    state.continue_watching.set(rows);
                                                    state.show_toast("Riwayat tontonan kamu dibersihkan");
                                                }
                                            });
                                        }
                                    },
                                    "Bersihkan riwayat"
                                }
                            }
                            div { class: "atv-rail", id: "rail-cw",
                                for cw in continue_watching.iter() {
                                    {
                                        let pb = cw.to_playback_item();
                                        let pct = (cw.progress_fraction() * 100.0).clamp(4.0, 100.0);
                                        let watcher = CoupleProfile::from_db(&cw.profile).unwrap_or(CoupleProfile::Savero);
                                        let chibi_url = state.chibi_url(watcher, "bahagia");
                                        let cw_mt = CinemaMediaType::from_db(&cw.media_type);
                                        let cw_art = cw
                                            .tmdb_id
                                            .and_then(|tid| artworks.get(&(cw_mt, tid)).cloned());
                                        let cw_titled = cw_art
                                            .as_ref()
                                            .and_then(|a| a.titled_backdrop_url.clone());
                                        let cw_logo = cw_art.as_ref().and_then(|a| a.logo_url.clone());
                                        let has_titled = cw_titled.is_some();
                                        let thumb = cw_titled
                                            .or_else(|| pb.backdrop_url())
                                            .or_else(|| pb.poster_url());
                                        rsx! {
                                            button {
                                                key: "cw-{cw.id}",
                                                class: "atv-cw-card",
                                                onclick: move |_| state.open_cinema_player(pb.clone(), true),
                                                div { class: "atv-cw-media",
                                                    if let Some(img_u) = thumb {
                                                        img { class: "atv-cw-img", src: "{img_u}", loading: "lazy" }
                                                    }
                                                    div { class: "atv-cw-scrim" }
                                                    if !has_titled {
                                                        if let Some(logo) = &cw_logo {
                                                            img { class: "atv-card-logo-overlay", src: "{logo}", alt: "{cw.title}" }
                                                        } else {
                                                            span { class: "atv-card-text-overlay clamp-2", "{cw.title}" }
                                                        }
                                                    }
                                                    span { class: "atv-hover-play center",
                                                        SvgIcon { path: ICON_PLAY, size: 17, filled: true }
                                                    }
                                                    img {
                                                        class: "atv-cw-chibi",
                                                        src: "{chibi_url}",
                                                        title: "Ditonton oleh {cw.profile}",
                                                    }
                                                    div { class: "atv-cw-bar",
                                                        div { class: "atv-cw-bar-fill", style: "width:{pct:.1}%;" }
                                                    }
                                                }
                                                div { class: "atv-card-caption",
                                                    span { class: "atv-card-title truncate", "{cw.title}" }
                                                    span { class: "atv-card-sub truncate tnum",
                                                        if cw.media_type == "movie" {
                                                            "{cw.profile} · {format_mm_ss(cw.position_sec)}"
                                                        } else {
                                                            "{cw.profile} · S{cw.season}:E{cw.episode} · {format_mm_ss(cw.position_sec)}"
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

                    // 4. Prominent 16:9 Titled Backdrop Shelves FIRST (Netflix × GogoFlix Hover-Expand + Autoplay!)
                    if active_nav() == CinemaBrowseNav::All && !top10.is_empty() {
                        CinemaTitledShelf {
                            rail_id: "rail-trending",
                            title: "Sedang Tren Minggu Ini".to_owned(),
                            items: top10.clone(),
                            on_select: open_detail,
                            on_toggle_list: toggle_my_list,
                        }
                    }

                    if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Tv {
                        CinemaTitledShelf {
                            rail_id: "rail-tv",
                            title: "Serial Populer".to_owned(),
                            items: trending_tv,
                            on_select: open_detail,
                            on_toggle_list: toggle_my_list,
                        }
                    }

                    if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Movies {
                        CinemaTitledShelf {
                            rail_id: "rail-movies",
                            title: "Film Populer".to_owned(),
                            items: trending_movies,
                            on_select: open_detail,
                            on_toggle_list: toggle_my_list,
                        }
                    }

                    // 5. Top 10 Today (7Movies 2:3 Posters + Crisp Hollow Outlined Numerals)
                    if active_nav() == CinemaBrowseNav::All && !top10.is_empty() {
                        section { class: "atv-shelf-section",
                            div { class: "atv-row-head",
                                h2 { class: "atv-row-title", "Top 10 Hari Ini" }
                                div { class: "atv-rail-arrows",
                                    button {
                                        class: "atv-arrow-btn",
                                        onclick: move |_| {
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-top10', -1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                                    }
                                    button {
                                        class: "atv-arrow-btn",
                                        onclick: move |_| {
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-top10', 1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 15 }
                                    }
                                }
                            }
                            div { class: "atv-rail top10", id: "rail-top10",
                                for (idx, item) in top10.iter().enumerate() {
                                    {
                                        let rank = idx + 1;
                                        let item_sel = item.clone();
                                        rsx! {
                                            button {
                                                key: "t10-{item.tmdb_id}",
                                                class: "atv-top10-card",
                                                onclick: move |_| open_detail(item_sel.clone()),
                                                span { class: "atv-top10-num tnum", "{rank}" }
                                                div { class: "atv-top10-poster",
                                                    if let Some(p) = item.poster_url() {
                                                        img { src: "{p}", loading: "lazy" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !my_list.is_empty() {
                        CinemaTitledShelf {
                            rail_id: "rail-mylist",
                            title: "My List Berdua".to_owned(),
                            items: my_list.clone(),
                            on_select: open_detail,
                            on_toggle_list: toggle_my_list,
                        }
                    }

                    if !recs.is_empty() {
                        CinemaTitledShelf {
                            rail_id: "rail-recs",
                            title: "Rekomendasi untuk Kalian".to_owned(),
                            items: recs,
                            on_select: open_detail,
                            on_toggle_list: toggle_my_list,
                        }
                    }

                    if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Anime {
                        CinemaTitledShelf {
                            rail_id: "rail-anime",
                            title: "Anime Populer".to_owned(),
                            items: popular_anime,
                            on_select: open_detail,
                            on_toggle_list: toggle_my_list,
                        }
                    }

                    if !latest_comments.is_empty() {
                        section { class: "atv-shelf-section", style: "padding-bottom:36px;",
                            h2 { class: "atv-row-title", "Komentar Terbaru Berdua" }
                            div { class: "atv-rail",
                                for c in latest_comments.iter().take(10) {
                                    div {
                                        key: "cm-{c.id}",
                                        class: "atv-comment-quote",
                                        div { style: "display:flex;justify-content:space-between;gap:8px;font-size:12px;",
                                            span { style: "font-weight:600;color:var(--accent);flex-shrink:0;", "{c.profile}" }
                                            span { class: "truncate", style: "color:var(--muted-ink);text-align:right;", "{c.title}" }
                                        }
                                        p { class: "clamp-3", style: "font-size:13px;color:var(--ink);line-height:1.45;", "{c.body}" }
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

/// 7Movies-style Full-Canvas Search Overlay (large pill input + 4-col 16:9 Titled Backdrop grid)
#[component]
fn CinemaFullSearchView() -> Element {
    let mut state = use_context::<AppState>();
    let mut query = use_signal(String::new);
    let mut results = use_signal(Vec::<CinemaCatalogItem>::new);
    let mut searching = use_signal(|| false);

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };

    let toggle_list = move |item: CinemaCatalogItem| {
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let exists = (state.my_list)()
            .iter()
            .any(|m| m.tmdb_id == item.tmdb_id && m.media_type == item.media_type);
        spawn(async move {
            let res = if exists {
                supa.remove_cinema_my_list_item(item.media_type, item.tmdb_id)
                    .await
            } else {
                supa.save_cinema_my_list_item(&item).await
            };
            if res.is_ok()
                && let Ok(list) = supa.load_cinema_my_list().await
            {
                state.my_list.set(list);
            }
        });
    };

    rsx! {
        div { class: "atv-search-page stage-fade",
            div { class: "atv-search-header",
                div { class: "atv-search-pill-lg",
                    SvgIcon { path: ICON_SEARCH, size: 20 }
                    input {
                        autofocus: true,
                        placeholder: "Cari film, serial, atau anime...",
                        value: "{query}",
                        oninput: move |ev| {
                            let val = ev.value();
                            query.set(val.clone());
                            if val.trim().len() >= 2 {
                                searching.set(true);
                                let tmdb = (state.tmdb)();
                                spawn(async move {
                                    if let Ok(found) = tmdb.search_multi(&val).await {
                                        let enriched = tmdb.enrich_catalog_artworks(&found, 12).await;
                                        if !enriched.is_empty() {
                                            state.card_artworks.write().extend(enriched);
                                        }
                                        results.set(found);
                                    }
                                    searching.set(false);
                                });
                            } else {
                                results.set(Vec::new());
                                searching.set(false);
                            }
                        },
                    }
                    if searching() {
                        div { class: "spinner" }
                    } else if !query().is_empty() {
                        button {
                            class: "atv-circle-btn",
                            onclick: move |_| {
                                query.set(String::new());
                                results.set(Vec::new());
                            },
                            SvgIcon { path: ICON_CLOSE, size: 14 }
                        }
                    }
                }
                button {
                    class: "btn-ghost",
                    onclick: move |_| state.cinema_search_open.set(false),
                    "Tutup"
                }
            }

            if query().trim().is_empty() {
                div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                    "Ketik minimal 2 huruf untuk mencari katalog TMDB film, serial, dan anime."
                }
            } else if results().is_empty() && !searching() {
                div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                    "Tidak ditemukan hasil untuk \"{query}\"."
                }
            } else {
                div { class: "atv-grid-16x9",
                    for item in results() {
                        TitledBackdropCard {
                            item,
                            on_select: open_detail,
                            on_toggle_list: toggle_list,
                        }
                    }
                }
            }
        }
    }
}

/// 7Movies Full-Canvas Cinematic Detail Page (Edge-to-Edge Backdrop + Ambient Bleed + Hairline Episodes + Circular Cast)
#[component]
fn CinemaFullDetailView(det: CinemaTitleDetail) -> Element {
    let mut state = use_context::<AppState>();
    let init_season = det.seasons.first().copied().unwrap_or(1);
    let init_eps = det.episodes.clone();
    let mut selected_season = use_signal(move || init_season);
    let mut season_episodes = use_signal(move || init_eps.clone());
    let mut comment_draft = use_signal(String::new);
    let mut trailer_playing = use_signal(|| false);
    let mut trailer_muted = use_signal(|| true);

    // Sync episodes when async detail finishes hydrating
    let det_ep_len = det.episodes.len();
    let det_eps_clone = det.episodes.clone();
    use_effect(use_reactive!(|det_ep_len| {
        if det_ep_len > 0 && season_episodes().is_empty() {
            season_episodes.set(det_eps_clone.clone());
        }
    }));

    let my_list = (state.my_list)();
    let detail_related = (state.detail_related)();
    let detail_comments = (state.detail_comments)();

    let det_play = CinemaPlaybackItem {
        media_type: det.media_type,
        tmdb_id: Some(det.tmdb_id),
        imdb_id: det.imdb_id.clone(),
        mal_id: None,
        title: det.title.clone(),
        poster_path: det.poster_url.clone(),
        backdrop_path: det.backdrop_url.clone(),
        overview: Some(det.overview.clone()),
        season: selected_season().max(1),
        episode: 1,
        total_seasons: det.total_seasons,
        total_episodes: det.total_episodes,
        anime_audio: None,
        start_at_seconds: 0.0,
    };
    let det_play_together = det_play.clone();
    let det_share = det.clone();
    let det_comment_item = det_play.clone();
    let det_catalog = CinemaCatalogItem {
        tmdb_id: det.tmdb_id,
        media_type: det.media_type,
        title: det.title.clone(),
        overview: det.overview.clone(),
        poster_path: det.poster_url.clone(),
        backdrop_path: det.backdrop_url.clone(),
        release_year: det.release_year,
        vote_average: det.vote_average,
        genre_ids: Vec::new(),
        reason_tag: None,
        titled_backdrop_url: None,
        logo_url: det.logo_url.clone(),
        trailer_youtube_key: det.trailer_youtube_key.clone(),
    };
    let det_in_list = my_list
        .iter()
        .any(|m| m.tmdb_id == det.tmdb_id && m.media_type == det.media_type);

    rsx! {
        div { class: "atv-detail-page stage-fade",
            // Full-bleed Hero Stage with Ambient Bleed
            section { class: "atv-detail-hero",
                if trailer_playing() {
                    if let Some(yt_key) = &det.trailer_youtube_key {
                        iframe {
                            id: "yt-detail-trailer",
                            class: "atv-detail-trailer-iframe",
                            src: "{state.yt_trailer_url(yt_key, true, 0)}",
                            allow: "autoplay; encrypted-media",
                        }
                    }
                } else if let Some(bg) = &det.backdrop_url {
                    img { class: "atv-detail-hero-bg", src: "{bg}" }
                }
                div { class: "atv-detail-hero-scrim" }
                div { class: "atv-hero-bottom-blur" }

                // Top-left floating Back Circle + Top-right Trailer Toggle
                div { class: "atv-detail-hero-top",
                    button {
                        class: "atv-icon-glass",
                        title: "Kembali ke Beranda Cinema",
                        onclick: move |_| state.detail_modal.set(None),
                        SvgIcon { path: ICON_BACK, size: 18 }
                    }
                    if det.trailer_youtube_key.is_some() {
                        div { style: "display:flex;gap:8px;",
                            button {
                                class: "atv-btn-glass",
                                style: "height:34px;padding:0 14px;font-size:12px;",
                                onclick: move |_| {
                                    trailer_muted.set(true);
                                    trailer_playing.set(!trailer_playing());
                                },
                                if trailer_playing() { "Tutup Trailer" } else { "Putar Trailer" }
                            }
                            if trailer_playing() {
                                button {
                                    class: "atv-icon-glass",
                                    style: "width:34px;height:34px;",
                                    onclick: move |_| {
                                        let next = !trailer_muted();
                                        trailer_muted.set(next);
                                        let m_str = if next { "true" } else { "false" };
                                        let _ = document::eval(&format!(
                                            "window.__saveroYtToggleMute && window.__saveroYtToggleMute('yt-detail-trailer', {m_str});"
                                        ));
                                    },
                                    MorphVolumeSvg { muted: trailer_muted(), size: 15 }
                                }
                            }
                        }
                    }
                }

                // Bottom-left Editorial Lockup (PNG Logo + Dot Meta + Synopsis + Actions)
                div { class: "atv-detail-lockup",
                    if let Some(logo) = &det.logo_url {
                        img { class: "atv-detail-logo", src: "{logo}", alt: "{det.title}" }
                    } else {
                        h1 { class: "atv-detail-title", "{det.title}" }
                    }

                    div { class: "atv-hero-meta tnum",
                        span { style: "display:inline-flex;align-items:center;gap:4px;color:#F6C343;font-weight:600;",
                            SvgIcon { path: ICON_STAR, size: 12, filled: true, color: "#F6C343".to_owned() }
                            "{det.vote_average:.1}"
                        }
                        if let Some(y) = det.release_year { span { "· {y}" } }
                        if let Some(m) = det.runtime_minutes { span { "· {m}m" } }
                        span { "· {det.media_type.label()}" }
                        if !det.genres.is_empty() {
                            span { "· {det.genres.join(\" · \")}" }
                        }
                    }

                    if !det.overview.is_empty() {
                        p { class: "atv-detail-overview", "{det.overview}" }
                    }

                    div { class: "atv-hero-actions",
                        button {
                            class: "atv-btn-white",
                            onclick: move |_| state.open_cinema_player(det_play.clone(), false),
                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                            "Tonton Sekarang"
                        }
                        button {
                            class: "atv-btn-glass",
                            onclick: move |_| {
                                state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                state.open_cinema_player(det_play_together.clone(), true);
                            },
                            SvgIcon { path: ICON_USERS, size: 15 }
                            "Nonton Bareng"
                        }
                        button {
                            class: "atv-icon-glass",
                            title: if det_in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                            onclick: move |_| {
                                let Some(supa) = (state.supabase)() else { return; };
                                let cat = det_catalog.clone();
                                spawn(async move {
                                    let res = if det_in_list {
                                        supa.remove_cinema_my_list_item(cat.media_type, cat.tmdb_id).await
                                    } else {
                                        supa.save_cinema_my_list_item(&cat).await
                                    };
                                    if res.is_ok() {
                                        if let Ok(ml) = supa.load_cinema_my_list().await {
                                            state.my_list.set(ml);
                                        }
                                        state.show_toast(if det_in_list { "Dihapus dari My List" } else { "Ditambahkan ke My List" });
                                    }
                                });
                            },
                            MorphPlusCheckSvg { checked: det_in_list, size: 16 }
                        }
                        button {
                            class: "atv-icon-glass",
                            title: "Bagikan ke Chat Pasangan",
                            onclick: move |_| {
                                let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                let tid = ChatThreadKind::Partner.db_thread_id(me);
                                let card = ChatRichCard {
                                    kind: "cinema_share".to_owned(),
                                    kicker_left: "Rekomendasi Sinema".to_owned(),
                                    kicker_right: Some(det_share.media_type.label().to_owned()),
                                    title: det_share.title.clone(),
                                    subtitle: format!("{:.1} · {}", det_share.vote_average, det_share.genres.join(", ")),
                                    action_label: Some("Buka di Cinema".to_owned()),
                                    action_target: Some(format!("cinema_share|{}|{}", det_share.media_type.as_str(), det_share.tmdb_id)),
                                    action_url: det_share.backdrop_url.clone(),
                                    cinema_movies: None,
                                };
                                let body = format!("Bagikan tontonan: {}", det_share.title);
                                spawn(async move {
                                    if supa.send_chat_message(tid, me, &body, None, Some(&card)).await.is_ok() {
                                        state.reload_chat(&supa, me).await;
                                        state.show_toast("Dibagikan ke chat pasangan");
                                    }
                                });
                            },
                            SvgIcon { path: ICON_SHARE, size: 15 }
                        }
                    }
                }
            }

            // Below-the-Fold Hairline Sections (Episodes -> Circular Cast -> Comments -> More Like This)
            div { class: "atv-detail-body",
                // Episodes
                if det.media_type != CinemaMediaType::Movie {
                    section { class: "atv-detail-section",
                        div { class: "atv-row-head",
                            h2 { class: "atv-row-title", "Episode" }
                            div { style: "display:flex;gap:6px;flex-wrap:wrap;",
                                for s_num in det.seasons.iter().copied() {
                                    button {
                                        key: "ds-{s_num}",
                                        class: if selected_season() == s_num { "sp-pill active" } else { "sp-pill" },
                                        onclick: move |_| {
                                            selected_season.set(s_num);
                                            let tmdb = (state.tmdb)();
                                            let tid = det.tmdb_id;
                                            spawn(async move {
                                                if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                    season_episodes.set(eps);
                                                }
                                            });
                                        },
                                        "Season {s_num}"
                                    }
                                }
                            }
                        }

                        div { class: "atv-episode-list",
                            for ep in season_episodes() {
                                {
                                    let mut ep_item = det_comment_item.clone();
                                    ep_item.season = ep.season_number;
                                    ep_item.episode = ep.episode_number;
                                    rsx! {
                                        button {
                                            key: "dep-{ep.id}",
                                            class: "atv-episode-row",
                                            onclick: move |_| state.open_cinema_player(ep_item.clone(), false),
                                            span { class: "tnum", style: "font-size:14px;color:var(--muted-ink);text-align:center;",
                                                "{ep.episode_number}"
                                            }
                                            if let Some(st) = &ep.still_url {
                                                img { class: "atv-episode-still", src: "{st}", loading: "lazy" }
                                            } else {
                                                div { class: "atv-episode-still" }
                                            }
                                            div { style: "min-width:0;display:flex;flex-direction:column;gap:4px;",
                                                div { style: "display:flex;justify-content:space-between;gap:8px;align-items:baseline;",
                                                    span { class: "truncate", style: "font-weight:500;font-size:14px;", "{ep.name}" }
                                                    if let Some(rt) = ep.runtime {
                                                        span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);flex-shrink:0;", "{rt}m" }
                                                    }
                                                }
                                                span { class: "clamp-2", style: "font-size:12px;color:var(--secondary-ink);line-height:1.45;", "{ep.overview}" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Circular Cast Row (7Movies Signature)
                if !det.cast.is_empty() {
                    section { class: "atv-detail-section",
                        h2 { class: "atv-row-title", "Pemeran" }
                        div { class: "atv-cast-rail",
                            for person in det.cast.iter() {
                                div { key: "cast-{person.name}", class: "atv-cast-card",
                                    div { class: "atv-cast-photo",
                                        if let Some(p) = &person.profile_url {
                                            img { src: "{p}", loading: "lazy" }
                                        }
                                    }
                                    span { class: "truncate", style: "font-size:12px;font-weight:500;text-align:center;", "{person.name}" }
                                    span { class: "truncate", style: "font-size:11px;color:var(--muted-ink);text-align:center;", "{person.character}" }
                                }
                            }
                        }
                    }
                }

                // Couple Comments
                section { class: "atv-detail-section",
                    h2 { class: "atv-row-title", "Komentar Berdua" }
                    div { style: "display:flex;gap:8px;max-width:680px;",
                        input {
                            class: "text-input",
                            placeholder: "Tulis catatan atau reaksi tentang tontonan ini",
                            value: "{comment_draft}",
                            oninput: move |ev| comment_draft.set(ev.value()),
                        }
                        button {
                            class: "btn-primary",
                            onclick: move |_| {
                                let txt = comment_draft().trim().to_owned();
                                if txt.is_empty() { return; }
                                let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                let target_item = det_comment_item.clone();
                                comment_draft.set(String::new());
                                spawn(async move {
                                    if let Ok(row) = supa.insert_cinema_comment(me, &target_item, &txt).await {
                                        state.detail_comments.write().insert(0, row.clone());
                                        state.latest_comments.write().insert(0, row);
                                    }
                                });
                            },
                            "Kirim"
                        }
                    }
                    if !detail_comments.is_empty() {
                        div { class: "mac-inset-list", style: "max-width:680px;",
                            for c in detail_comments.iter() {
                                div {
                                    key: "dc-{c.id}",
                                    class: "mac-list-row",
                                    style: "justify-content:flex-start;gap:10px;font-size:13px;",
                                    span { style: "font-weight:600;color:var(--accent);flex-shrink:0;", "{c.profile}" }
                                    span { style: "color:var(--ink);", "{c.body}" }
                                }
                            }
                        }
                    }
                }

                // More Like This (2:3 Vertical Posters like 7Movies)
                if !detail_related.is_empty() {
                    section { class: "atv-detail-section",
                        h2 { class: "atv-row-title", "Lainnya Seperti Ini" }
                        div { class: "atv-poster-rail",
                            for rel in detail_related.iter().take(12) {
                                {
                                    let rel_pick = rel.clone();
                                    rsx! {
                                        button {
                                            key: "rel-{rel.tmdb_id}",
                                            class: "atv-poster-card",
                                            onclick: move |_| state.open_cinema_detail(rel_pick.clone()),
                                            div { class: "atv-poster-wrap",
                                                if let Some(p) = rel.poster_url() {
                                                    img { src: "{p}", loading: "lazy" }
                                                }
                                            }
                                            span { class: "atv-card-title truncate", "{rel.title}" }
                                            span { class: "atv-card-sub truncate tnum",
                                                "★ {rel.vote_average:.1}"
                                                if let Some(y) = rel.release_year { " · {y}" }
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

/// Unified Cinema Laman Player + True Fullscreen Theater:
/// Working Play/Pause + True Fullscreen + Netflix Pause Screen Overlay + Timestamped Floating Chibi Danmaku
/// + Provider-First Subtitle Priority + Intro-Offset Calibration + Quality Selector + Server Ping Switcher!
#[component]
fn CinemaPlayerWorkspaceView(item: CinemaPlaybackItem, is_fullscreen: bool) -> Element {
    let mut state = use_context::<AppState>();
    let mut show_provider_menu = use_signal(|| false);
    let mut show_sub_menu = use_signal(|| false);
    let mut show_quality_menu = use_signal(|| false);
    let mut show_reactions = use_signal(|| false);
    let mut active_tab = use_signal(move || {
        if item.media_type == CinemaMediaType::Movie {
            WatchPageTab::Comments
        } else {
            WatchPageTab::Episodes
        }
    });
    let mut danmaku_draft = use_signal(String::new);
    let mut watch_comment_draft = use_signal(String::new);
    let mut fs_hud_visible = use_signal(|| true);
    let mut fs_hud_token = use_signal(|| 0u64);
    let mut fs_compose_open = use_signal(|| false);

    let provider = (state.active_provider)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let external_subs = (state.external_subs)();
    let cues = (state.active_sub_cues)();
    let selected_sub = (state.selected_sub_id)();
    let provider_has_sub = (state.cinema_provider_has_sub)();
    let sub_offset = (state.cinema_sub_offset_sec)();
    let cur_sec = (state.cinema_current_sec)();
    let dur_sec = (state.cinema_duration_sec)().max(60.0);
    let is_paused = (state.cinema_is_paused)();
    let is_buffering = (state.cinema_buffering)();
    let danmaku_on = (state.cinema_danmaku_enabled)();
    let danmaku_rows = (state.cinema_danmaku_rows)();
    let provider_health = (state.provider_health)();
    let watch_detail = (state.cinema_watch_detail)();
    let watch_episodes = (state.cinema_watch_episodes)();
    let watch_season = (state.cinema_watch_season)();
    let watch_related = (state.cinema_watch_related)();
    let watch_comments = (state.cinema_watch_comments)();
    let floating_reactions = (state.cinema_floating_reactions)();
    let my_list = (state.my_list)();
    let is_together = (state.watch_together_session_id)().is_some();

    let mut wake_fs_hud = move || {
        fs_hud_visible.set(true);
        let tok = fs_hud_token().wrapping_add(1);
        fs_hud_token.set(tok);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(2800)).await;
            if fs_hud_token() == tok
                && !show_provider_menu()
                && !show_sub_menu()
                && !show_quality_menu()
                && !fs_compose_open()
            {
                fs_hud_visible.set(false);
            }
        });
    };

    // High-frequency 250ms telemetry loop for exact subtitle cues, genuine pause overlay & zero-delay Danmaku!
    let item_tick = item.clone();
    use_effect(move || {
        let item_for_save = item_tick.clone();
        spawn(async move {
            let mut ticks: u32 = 0;
            loop {
                tokio::time::sleep(std::time::Duration::from_millis(250)).await;
                if (state.active_playback)().is_none() {
                    break;
                }
                let mut eval = document::eval(
                    "var p = window.__saveroCinemaPos || {}; var pSec = (p.paused && p.pausedSinceMs > 0) ? ((Date.now() - p.pausedSinceMs) / 1000.0) : 0; dioxus.send([p.t || 0, p.d || 0, pSec, p.buffering ? 1 : 0, p.providerHasSub ? 1 : 0, p.paused ? 1 : 0]);",
                );
                if let Ok(vals) = eval.recv::<Vec<f64>>().await
                    && vals.len() >= 6
                {
                    let t = vals[0];
                    let d = vals[1];
                    let paused_for_sec = vals[2];
                    let buf = vals[3] > 0.5;
                    let prov_sub = vals[4] > 0.5;
                    let raw_paused = vals[5] > 0.5;
                    if t > 0.0 {
                        state.cinema_current_sec.set(t);
                    }
                    if d > 60.0 {
                        state.cinema_duration_sec.set(d);
                    }
                    // Authentic Netflix Pause Screen: ONLY triggers after video actually started (t > 2s)
                    // AND genuine provider pause >= 2.5s; clears immediately when video resumes!
                    if !raw_paused && t > 0.5 && (state.cinema_is_paused)() {
                        state.cinema_is_paused.set(false);
                    } else if raw_paused
                        && t > 2.0
                        && paused_for_sec >= 2.5
                        && !(state.cinema_is_paused)()
                    {
                        state.cinema_is_paused.set(true);
                    }
                    if buf != (state.cinema_buffering)() {
                        state.cinema_buffering.set(buf);
                    }
                    if prov_sub && !(state.cinema_provider_has_sub)() {
                        state.cinema_provider_has_sub.set(true);
                    }
                    ticks = ticks.wrapping_add(1);
                    if t > 1.0
                        && ticks.is_multiple_of(48)
                        && let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)())
                    {
                        let prov = (state.active_provider)().as_str().to_owned();
                        let _ = supa
                            .upsert_cinema_watch_progress(me, &item_for_save, &prov, t, d.max(60.0))
                            .await;
                    }
                }
            }
        });
    });

    // Fastest healthy server recommendation for stall-recovery banner
    let fastest_alt = provider_health
        .iter()
        .filter(|h| h.ok && h.provider != provider)
        .min_by_key(|h| h.ping_ms.unwrap_or(9999))
        .copied();

    let opts = EmbedUrlOptions {
        auto_play: true,
        start_at_seconds: (item.start_at_seconds >= 1.0).then_some(item.start_at_seconds),
        accent_hex: palette.accent.hex_bare(),
        secondary_hex: palette.surface.hex_bare(),
        subtitle_lang: prefs.auto_subtitle_lang.clone(),
        preferred_quality: prefs.preferred_quality.clone(),
        vidsrc_sh_mirror_index: 0,
    };
    let embed_url = build_embed_url(provider, &item, &opts).unwrap_or_default();

    // Subtitle Priority Rule:
    // Built-in providers keep `selected_sub = None` by default so ZERO double subtitles appear.
    // Whenever `selected_sub` is Some (auto on non-sub providers, or manually chosen by user), render exact Netflix styling!
    let active_cue = if selected_sub.is_some() {
        active_cue_at_with_offset(&cues, cur_sec, sub_offset)
    } else {
        None
    };
    let sub_inline_css = prefs.subtitle_appearance.inline_css();

    // Active Danmaku bubbles inside the 9.0-second right-to-left transit window (0ms delay!)
    let active_danmaku: Vec<(CinemaDanmakuRow, f64, usize)> = if danmaku_on {
        danmaku_rows
            .iter()
            .filter_map(|dm| {
                let age = cur_sec - dm.video_time_sec;
                if (-0.35..=9.0).contains(&age) {
                    let progress = ((age + 0.35) / 9.35).clamp(0.0, 1.0);
                    let lane = (fnv1a64(&dm.id) % 5) as usize;
                    Some((dm.clone(), progress, lane))
                } else {
                    None
                }
            })
            .take(14)
            .collect()
    } else {
        Vec::new()
    };

    let pct = ((cur_sec / dur_sec) * 100.0).clamp(0.0, 100.0);
    let badge_text = match item.media_type {
        CinemaMediaType::Movie => "Film".to_owned(),
        CinemaMediaType::Tv => format!("S{}:E{}", item.season, item.episode),
        CinemaMediaType::Anime => format!("Ep {}", item.episode),
    };
    let in_my_list = item.tmdb_id.is_some_and(|tid| {
        my_list
            .iter()
            .any(|m| m.tmdb_id == tid && m.media_type == item.media_type)
    });

    let seasons_list: Vec<i32> = watch_detail
        .as_ref()
        .map(|d| d.seasons.clone())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            let max_s = item
                .total_seasons
                .or_else(|| watch_detail.as_ref().and_then(|d| d.total_seasons))
                .unwrap_or(item.season.max(1))
                .max(1);
            (1..=max_s).collect()
        });

    let active_ep_obj = watch_episodes
        .iter()
        .find(|e| e.season_number == item.season && e.episode_number == item.episode)
        .cloned();
    let pause_synopsis = active_ep_obj
        .as_ref()
        .map(|e| e.overview.as_str())
        .filter(|s| !s.is_empty())
        .or_else(|| {
            watch_detail
                .as_ref()
                .map(|d| d.overview.as_str())
                .filter(|s| !s.is_empty())
        })
        .or(item.overview.as_deref())
        .unwrap_or("")
        .to_owned();
    let pause_logo = watch_detail.as_ref().and_then(|d| d.logo_url.clone());

    let item_for_together = item.clone();
    let item_for_share = item.clone();
    let item_for_list = item.clone();
    let item_for_next = item.clone();
    let item_for_comment = item.clone();
    let item_for_detail = item.clone();
    let runtime_for_auto = watch_detail.as_ref().and_then(|d| d.runtime_minutes);

    let mut close_all_menus = move || {
        show_provider_menu.set(false);
        show_sub_menu.set(false);
        show_quality_menu.set(false);
    };

    let mut submit_danmaku = move || {
        let txt = danmaku_draft().trim().to_owned();
        if txt.is_empty() {
            return;
        }
        danmaku_draft.set(String::new());
        state.send_cinema_danmaku(txt);
    };

    rsx! {
        div {
            class: if is_fullscreen { "cw-fullscreen-root stage-fade" } else { "cw-page-scroll stage-fade" },
            tabindex: "0",
            onmousemove: move |_| {
                if is_fullscreen {
                    wake_fs_hud();
                }
            },
            onkeydown: move |ev| {
                match ev.key() {
                    Key::Escape if is_fullscreen => {
                        state.set_cinema_fullscreen(false);
                    }
                    Key::Character(ref c) if c.eq_ignore_ascii_case("f") => {
                        state.set_cinema_fullscreen(!is_fullscreen);
                    }
                    Key::Character(ref c) if is_fullscreen && c.eq_ignore_ascii_case("c") => {
                        fs_compose_open.set(!fs_compose_open());
                        wake_fs_hud();
                    }
                    _ => {}
                }
            },

            // 1. Minimal Borderless Player Header (Auto-hides cleanly in Fullscreen, ZERO heavy bordered pill spam!)
            header {
                class: if is_fullscreen {
                    if fs_hud_visible() || show_provider_menu() || show_sub_menu() || show_quality_menu() || fs_compose_open() {
                        "cw-fs-topbar"
                    } else {
                        "cw-fs-topbar hud-idle"
                    }
                } else {
                    "cw-topbar"
                },
                onmouseenter: move |_| {
                    if is_fullscreen {
                        fs_hud_visible.set(true);
                    }
                },
                div { class: "cw-topbar-left",
                    button {
                        class: "cw-ghost-btn",
                        title: if is_fullscreen { "Keluar Layar Penuh (Esc)" } else { "Kembali" },
                        onclick: move |_| {
                            if is_fullscreen {
                                state.set_cinema_fullscreen(false);
                            } else {
                                state.set_cinema_fullscreen(false);
                                state.active_playback.set(None);
                            }
                        },
                        SvgIcon { path: ICON_BACK, size: 17 }
                        span { class: "cw-hide-narrow", if is_fullscreen { "Keluar" } else { "Kembali" } }
                    }
                    div { style: "min-width:0;display:flex;align-items:center;gap:8px;",
                        span { class: "truncate", style: "font-size:14px;font-weight:600;", "{item.title}" }
                        span { class: "cw-badge tnum", "{badge_text}" }
                    }
                }

                div { class: "cw-topbar-right",
                    // Danmaku Floating Chibi Chat ON/OFF Toggle
                    button {
                        class: if danmaku_on { "cw-ghost-btn active" } else { "cw-ghost-btn" },
                        title: if danmaku_on { "Matikan Live Chat Melayang" } else { "Nyalakan Live Chat Melayang" },
                        onclick: move |_| {
                            let next = !danmaku_on;
                            state.cinema_danmaku_enabled.set(next);
                            let mut p = (state.prefs)();
                            p.danmaku_enabled = next;
                            state.save_prefs(p);
                        },
                        SvgIcon { path: ICON_DANMAKU, size: 15 }
                        span { class: "cw-hide-narrow", if danmaku_on { "Live Chat" } else { "Chat Off" } }
                    }

                    // Fullscreen-only on-demand Live Chat composer trigger (never covers video controls!)
                    if is_fullscreen {
                        button {
                            class: if fs_compose_open() { "cw-ghost-btn active" } else { "cw-ghost-btn" },
                            title: "Tulis Live Chat (C)",
                            onclick: move |_| {
                                close_all_menus();
                                fs_compose_open.set(!fs_compose_open());
                            },
                            SvgIcon { path: ICON_SEND, size: 14 }
                        }
                    }

                    // Quality Selector (Auto default, persisted per user)
                    button {
                        class: "cw-ghost-btn",
                        title: "Kualitas Video",
                        onclick: move |_| {
                            let next = !show_quality_menu();
                            close_all_menus();
                            show_quality_menu.set(next);
                        },
                        SvgIcon { path: ICON_QUALITY, size: 15 }
                        span { class: "tnum", "{prefs.preferred_quality.to_ascii_uppercase()}" }
                    }

                    // Server Switcher with Live Ping
                    button {
                        class: "cw-ghost-btn",
                        title: "Pilih Server Streaming",
                        onclick: move |_| {
                            let next = !show_provider_menu();
                            close_all_menus();
                            show_provider_menu.set(next);
                        },
                        span { class: "presence-dot", style: "width:6px;height:6px;" }
                        span { "{provider.display_name()}" }
                    }

                    // Smart Subtitle & Intro Sync Menu
                    button {
                        class: if selected_sub.is_some() { "cw-ghost-btn active" } else { "cw-ghost-btn" },
                        title: "Subtitle & Sinkronisasi Timing",
                        onclick: move |_| {
                            let next = !show_sub_menu();
                            close_all_menus();
                            show_sub_menu.set(next);
                        },
                        SvgIcon { path: ICON_SUBTITLES, size: 15 }
                        span { class: "cw-hide-narrow",
                            if selected_sub.is_some() && sub_offset.abs() >= 0.25 {
                                "Sub ({sub_offset:+.1}s)"
                            } else {
                                "Sub"
                            }
                        }
                    }

                    if !is_fullscreen {
                        button {
                            class: "cw-ghost-btn",
                            title: "Mini-Player PiP",
                            onclick: move |_| state.cinema_pip_mode.set(true),
                            SvgIcon { path: ICON_PIP, size: 15 }
                        }
                    }

                    // Morphing True Fullscreen Button
                    button {
                        class: "cw-ghost-btn active",
                        title: if is_fullscreen { "Keluar Layar Penuh (Esc)" } else { "Layar Penuh (F)" },
                        onclick: move |_| {
                            fs_compose_open.set(false);
                            state.set_cinema_fullscreen(!is_fullscreen);
                        },
                        MorphFullscreenSvg { is_fullscreen, size: 15 }
                    }

                    // Dropdown: Video Quality
                    if show_quality_menu() {
                        div { class: "nf-dropdown anim-modal", style: "width:210px;",
                            span { style: "font-size:11px;font-weight:600;color:var(--muted-ink);padding:6px 10px;",
                                "Kualitas Video (tersimpan)"
                            }
                            for (q_val, q_lbl) in QUALITY_CHOICES {
                                {
                                    let active = prefs.preferred_quality.eq_ignore_ascii_case(q_val);
                                    rsx! {
                                        button {
                                            key: "pq-{q_val}",
                                            class: if active { "mac-nav-item active" } else { "mac-nav-item" },
                                            onclick: move |_| {
                                                let mut next = (state.prefs)();
                                                next.preferred_quality = q_val.to_owned();
                                                state.save_prefs(next);
                                                let _ = document::eval(&format!(
                                                    "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setQuality', '{}');",
                                                    q_val
                                                ));
                                                show_quality_menu.set(false);
                                                state.show_toast(format!("Kualitas diatur ke {q_lbl}"));
                                            },
                                            span { "{q_lbl}" }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Dropdown: Streaming Servers with Live RTT ms Ping
                    if show_provider_menu() {
                        div { class: "nf-dropdown anim-modal", style: "width:248px;",
                            span { style: "font-size:11px;font-weight:600;color:var(--muted-ink);padding:6px 10px;",
                                "Server Streaming · Ping Langsung"
                            }
                            for p in EmbedProviderId::ALL {
                                {
                                    let h = provider_health.iter().find(|x| x.provider == p).copied();
                                    let is_fastest = fastest_alt.is_some_and(|f| f.provider == p);
                                    let offset_key_for_p = AppState::subtitle_offset_key(&item, p);
                                    rsx! {
                                        button {
                                            class: if p == provider { "mac-nav-item active" } else { "mac-nav-item" },
                                            style: "justify-content:space-between;",
                                            onclick: move |_| {
                                                state.active_provider.set(p);
                                                state.cinema_provider_has_sub.set(p.has_builtin_subtitles());
                                                let mut next_prefs = (state.prefs)();
                                                next_prefs.preferred_provider = p;
                                                let saved_off = next_prefs
                                                    .subtitle_offsets
                                                    .get(&offset_key_for_p)
                                                    .copied()
                                                    .unwrap_or(0.0);
                                                state.cinema_sub_offset_sec.set(saved_off);
                                                if p.has_builtin_subtitles() && next_prefs.prefer_provider_subtitles {
                                                    state.selected_sub_id.set(None);
                                                    state.active_sub_cues.set(Vec::new());
                                                }
                                                state.save_prefs(next_prefs);
                                                show_provider_menu.set(false);
                                            },
                                            div { style: "display:flex;align-items:center;gap:8px;",
                                                SvgIcon { path: ICON_SERVER, size: 13 }
                                                span { "{p.display_name()}" }
                                            }
                                            span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);",
                                                if let Some(health) = h {
                                                    if let Some(ms) = health.ping_ms {
                                                        if is_fastest { "⚡ {ms}ms" } else { "{ms}ms" }
                                                    } else {
                                                        "Lambat"
                                                    }
                                                } else {
                                                    "..."
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Dropdown: Smart Subtitle Priority + Intro-Offset Timing Sync Studio
                    if show_sub_menu() {
                        div { class: "nf-dropdown anim-modal", style: "width:300px;gap:6px;",
                            div { style: "display:flex;align-items:center;justify-content:space-between;padding:4px 8px;",
                                span { style: "font-size:11px;font-weight:600;color:var(--muted-ink);",
                                    "Subtitle & Sinkronisasi"
                                }
                                span { class: "tnum", style: "font-size:11px;color:var(--accent);",
                                    if selected_sub.is_none() && provider_has_sub {
                                        "Bawaan Server"
                                    } else if selected_sub.is_some() {
                                        "Eksternal {sub_offset:+.1}s"
                                    } else {
                                        "Mati"
                                    }
                                }
                            }

                            button {
                                class: if prefs.prefer_provider_subtitles { "mac-nav-item active" } else { "mac-nav-item" },
                                style: "justify-content:space-between;font-size:12px;",
                                onclick: move |_| {
                                    let mut next = (state.prefs)();
                                    next.prefer_provider_subtitles = !next.prefer_provider_subtitles;
                                    state.save_prefs(next);
                                },
                                span { "Prioritaskan Bawaan Provider" }
                                span { style: "font-size:11px;color:var(--accent);",
                                    if prefs.prefer_provider_subtitles { "ON" } else { "OFF" }
                                }
                            }

                            // Intro-Offset Timing Sync Controls
                            div { style: "padding:8px;border-radius:10px;background:var(--canvas);border:1px solid var(--separator);display:flex;flex-direction:column;gap:6px;",
                                span { style: "font-size:11px;color:var(--secondary-ink);",
                                    "Kalibrasi Timing (Intro Netflix / Delay)"
                                }
                                div { style: "display:flex;gap:4px;flex-wrap:wrap;",
                                    for delta in [-5.0_f64, -1.0, -0.5, 0.5, 1.0, 5.0] {
                                        button {
                                            class: "sub-nudge-btn tnum",
                                            onclick: move |_| state.set_cinema_sub_offset(sub_offset + delta),
                                            "{delta:+.1}s"
                                        }
                                    }
                                }
                                div { style: "display:flex;gap:6px;",
                                    button {
                                        class: "btn-secondary",
                                        style: "flex:1;height:28px;font-size:11px;padding:0 8px;",
                                        onclick: move |_| {
                                            let cues_now = (state.active_sub_cues)();
                                            if let Some(snapped) = snap_offset_to_nearest_cue(&cues_now, (state.cinema_current_sec)(), (state.cinema_sub_offset_sec)()) {
                                                state.set_cinema_sub_offset(snapped);
                                                state.show_toast(format!("Subtitle disinkronkan ({snapped:+.2}s)"));
                                            } else if let Some(est) = estimate_intro_offset_sec(&cues_now, (state.cinema_duration_sec)(), runtime_for_auto) {
                                                state.set_cinema_sub_offset(est);
                                                state.show_toast(format!("Auto intro offset diterapkan ({est:+.1}s)"));
                                            } else {
                                                state.show_toast("Putar hingga dialog pertama lalu klik lagi");
                                            }
                                        },
                                        "Pas-kan ke Dialog Ini"
                                    }
                                    button {
                                        class: "btn-ghost",
                                        style: "height:28px;font-size:11px;padding:0 8px;",
                                        onclick: move |_| state.set_cinema_sub_offset(0.0),
                                        "Reset"
                                    }
                                }
                            }

                            button {
                                class: if selected_sub.is_none() { "mac-nav-item active" } else { "mac-nav-item" },
                                onclick: move |_| {
                                    state.selected_sub_id.set(None);
                                    state.active_sub_cues.set(Vec::new());
                                    show_sub_menu.set(false);
                                },
                                if provider_has_sub {
                                    "Gunakan Subtitle Bawaan Server (Disarankan)"
                                } else {
                                    "Matikan Subtitle Eksternal"
                                }
                            }
                            for tr in external_subs.iter() {
                                {
                                    let tid = tr.id.clone();
                                    let turl = tr.url.clone();
                                    let is_sel = selected_sub.as_deref() == Some(tid.as_str());
                                    rsx! {
                                        button {
                                            key: "wp-sub-{tid}",
                                            class: if is_sel { "mac-nav-item active" } else { "mac-nav-item" },
                                            onclick: move |_| {
                                                let tmdb = (state.tmdb)();
                                                let id_c = tid.clone();
                                                let url_c = turl.clone();
                                                show_sub_menu.set(false);
                                                spawn(async move {
                                                    let parsed = tmdb.download_subtitle_cues(&url_c).await;
                                                    state.selected_sub_id.set(Some(id_c));
                                                    state.active_sub_cues.set(parsed);
                                                });
                                            },
                                            span { class: "truncate", "{tr.label}" }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 2. Cinema Video Stage (16:9 box in Laman Player OR 100vw×100vh in True Fullscreen!)
            div { class: if is_fullscreen { "cw-fs-stage" } else { "cw-container" },
                div { class: if is_fullscreen { "cw-player-box fullscreen" } else { "cw-player-box" },
                    iframe {
                        key: "wp-cinema-{provider.as_str()}-{item.season}-{item.episode}-{embed_url}",
                        class: "cinema-player-iframe nf-player-iframe",
                        src: "{embed_url}",
                        allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                        allowfullscreen: true,
                    }

                    // Live Right-to-Left Timestamped Chibi Danmaku Overlay (Zero Delay! Auto-pauses cleanly under Netflix Pause Screen)
                    if danmaku_on && !is_paused && !active_danmaku.is_empty() {
                        div { class: "danmaku-layer",
                            for (dm, progress, lane) in active_danmaku.iter() {
                                {
                                    let sender = CoupleProfile::from_db(&dm.profile).unwrap_or(CoupleProfile::Savero);
                                    let chibi = state.chibi_url(sender, &dm.mood);
                                    let left_pct = 102.0 - (*progress * 142.0);
                                    let top_pct = 10 + (*lane * 11);
                                    let is_savero = sender == CoupleProfile::Savero;
                                    rsx! {
                                        div {
                                            key: "dm-{dm.id}",
                                            class: if is_savero { "danmaku-bubble savero" } else { "danmaku-bubble soffie" },
                                            style: "top:{top_pct}%;left:{left_pct:.2}%;",
                                            img { class: "danmaku-chibi", src: "{chibi}" }
                                            span { class: "danmaku-text", "{dm.body}" }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Authentic Netflix-Styled External Subtitle Overlay
                    if !is_paused
                        && let Some(cue_text) = active_cue
                    {
                        div {
                            class: "nf-subtitle-overlay",
                            style: "{sub_inline_css}",
                            "{cue_text}"
                        }
                    }

                    // Netflix Pause Screen Overlay (Title PNG Logo on Left + Episode + Synopsis + Darkened Dim)
                    if is_paused {
                        div {
                            class: "nf-pause-overlay anim-enter",
                            onclick: move |_| state.set_cinema_paused(false),
                            div { class: "nf-pause-left",
                                span { class: "nf-pause-kicker", "Kamu sedang menonton" }
                                if let Some(logo) = &pause_logo {
                                    img { class: "nf-pause-logo", src: "{logo}", alt: "{item.title}" }
                                } else {
                                    h2 { class: "nf-pause-title", "{item.title}" }
                                }
                                div { class: "nf-pause-meta tnum",
                                    span { "{badge_text}" }
                                    if let Some(ep) = &active_ep_obj {
                                        span { "· {ep.name}" }
                                    }
                                    span { "· {format_mm_ss(cur_sec)}" }
                                }
                                if !pause_synopsis.is_empty() {
                                    p { class: "nf-pause-synopsis clamp-3", "{pause_synopsis}" }
                                }
                                div { style: "display:flex;align-items:center;gap:12px;margin-top:8px;",
                                    span { class: "atv-btn-white", style: "height:36px;padding:0 18px;font-size:13px;",
                                        SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                        "Lanjutkan Menonton"
                                    }
                                    span { style: "font-size:12px;color:rgba(255,255,255,0.62);",
                                        "Dijeda"
                                    }
                                }
                            }
                        }
                    }

                    // Anti-Buffering Stall Recovery Chip (appears automatically if provider stalls >6.5s while playing)
                    if is_buffering && !is_paused {
                        if let Some(alt) = fastest_alt {
                            div { class: "cw-stall-pill anim-enter",
                                div { class: "spinner", style: "width:14px;height:14px;" }
                                span { "Server melambat · pindah ke {alt.provider.display_name()} ({alt.ping_ms.unwrap_or(0)}ms)?" }
                                button {
                                    class: "btn-primary",
                                    style: "height:26px;padding:0 10px;font-size:11px;border-radius:999px;",
                                    onclick: move |_| {
                                        state.active_provider.set(alt.provider);
                                        state.cinema_buffering.set(false);
                                    },
                                    "Pindah Cepat"
                                }
                            }
                        }
                    }

                    // On-demand top-center floating Live Chat composer in True Fullscreen (NEVER blocks bottom player controls!)
                    if is_fullscreen && fs_compose_open() {
                        div { class: "cw-fs-compose-float anim-modal",
                            div { class: "danmaku-composer", style: "max-width:460px;width:100%;",
                                if let Some(me) = (state.profile)() {
                                    img {
                                        src: state.chibi_url(me, &(state.my_mood)()),
                                        style: "width:24px;height:24px;border-radius:50%;object-fit:cover;flex-shrink:0;",
                                    }
                                }
                                input {
                                    autofocus: true,
                                    placeholder: "Kirim live chat di {format_mm_ss(cur_sec)}...",
                                    value: "{danmaku_draft}",
                                    oninput: move |ev| danmaku_draft.set(ev.value()),
                                    onkeydown: move |ev| {
                                        if ev.key() == Key::Enter {
                                            ev.prevent_default();
                                            submit_danmaku();
                                            fs_compose_open.set(false);
                                        } else if ev.key() == Key::Escape {
                                            fs_compose_open.set(false);
                                        }
                                    },
                                }
                                button {
                                    class: "danmaku-send-btn",
                                    title: "Kirim ke layar film",
                                    onclick: move |_| {
                                        submit_danmaku();
                                        fs_compose_open.set(false);
                                    },
                                    SvgIcon { path: ICON_SEND, size: 13 }
                                }
                            }
                        }
                    }

                    // Live Animated Floating Emoji Reactions Layer
                    if !floating_reactions.is_empty() {
                        div { class: "cw-float-reactions",
                            for (rid, emoji) in floating_reactions.iter() {
                                span { key: "fr-{rid}", class: "cw-float-emoji", "{emoji}" }
                            }
                        }
                    }
                }

                // Below-player clean metadata, inline Danmaku input, utility bar, episodes & comments (ZERO duplicate Play/Pause!)
                if !is_fullscreen {
                    // Slim Borderless Inline Live Chat Bar (ONLY Danmaku — Play/Pause stays cleanly INSIDE the video!)
                    div { class: "cw-danmaku-strip",
                        div { class: "danmaku-composer",
                            if let Some(me) = (state.profile)() {
                                img {
                                    src: state.chibi_url(me, &(state.my_mood)()),
                                    style: "width:24px;height:24px;border-radius:50%;object-fit:cover;flex-shrink:0;",
                                }
                            }
                            input {
                                placeholder: "Kirim live chat melayang di {format_mm_ss(cur_sec)}...",
                                value: "{danmaku_draft}",
                                oninput: move |ev| danmaku_draft.set(ev.value()),
                                onkeydown: move |ev| {
                                    if ev.key() == Key::Enter {
                                        ev.prevent_default();
                                        submit_danmaku();
                                    }
                                },
                            }
                            button {
                                class: "danmaku-send-btn",
                                title: "Kirim ke layar film",
                                onclick: move |_| submit_danmaku(),
                                SvgIcon { path: ICON_SEND, size: 13 }
                            }
                        }
                        span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);white-space:nowrap;",
                            "{format_mm_ss(cur_sec)} / {format_mm_ss(dur_sec)}"
                        }
                    }
                    // Progress hairline + Meta
                    div { class: "cw-meta-block",
                        div { style: "display:flex;align-items:flex-start;justify-content:space-between;gap:12px;",
                            div { style: "min-width:0;display:flex;flex-direction:column;gap:4px;",
                                h1 {
                                    class: "truncate",
                                    style: "font-family:var(--font-display);font-size:20px;font-weight:600;letter-spacing:-0.02em;",
                                    "{watch_detail.as_ref().map(|d| d.title.as_str()).unwrap_or(&item.title)}"
                                }
                                div { class: "tnum", style: "display:flex;align-items:center;gap:8px;font-size:12px;color:var(--secondary-ink);flex-wrap:wrap;",
                                    span { "{badge_text}" }
                                    if let Some(y) = watch_detail.as_ref().and_then(|d| d.release_year) {
                                        span { "· {y}" }
                                    }
                                    if let Some(rating) = watch_detail.as_ref().map(|d| d.vote_average).filter(|v| *v > 0.0) {
                                        span { style: "display:inline-flex;align-items:center;gap:3px;color:#F6C343;font-weight:600;",
                                            SvgIcon { path: ICON_STAR, size: 11, filled: true, color: "#F6C343".to_owned() }
                                            "{rating:.1}"
                                        }
                                    }
                                    span { "· {provider.display_name()}" }
                                    span { "· {danmaku_rows.len()} live chat" }
                                }
                            }

                            if item.media_type != CinemaMediaType::Movie {
                                button {
                                    class: "btn-secondary",
                                    style: "height:32px;padding:0 12px;font-size:12px;border-radius:999px;",
                                    onclick: move |_| {
                                        let mut next_ep = item_for_next.clone();
                                        next_ep.episode += 1;
                                        next_ep.start_at_seconds = 0.0;
                                        state.open_cinema_player(next_ep, true);
                                    },
                                    SvgIcon { path: ICON_SKIP_NEXT, size: 14 }
                                    "Ep Berikutnya"
                                }
                            }
                        }

                        div { class: "atv-cw-bar", style: "position:static;height:3px;border-radius:99px;",
                            div { class: "atv-cw-bar-fill", style: "width:{pct:.1}%;" }
                        }
                    }

                    // Single Zero-Duplicate Utility Row
                    div { class: "cw-utility-bar",
                        button {
                            class: if is_together { "btn-primary" } else { "btn-secondary" },
                            style: "border-radius:999px;",
                            onclick: move |_| {
                                if (state.watch_together_session_id)().is_some() {
                                    state.watch_together_session_id.set(None);
                                    state.show_toast("Nonton Bareng dimatikan");
                                } else {
                                    state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                    state.open_cinema_player(item_for_together.clone(), true);
                                    state.show_toast("Nonton Bareng aktif · sinkron dengan iPhone");
                                }
                            },
                            SvgIcon { path: ICON_USERS, size: 15 }
                            if is_together { "Bareng Aktif" } else { "Nonton Bareng" }
                        }

                        div { class: "cw-utility-icons",
                            button {
                                class: "cw-util-icon-btn",
                                title: "Telepon Pasangan",
                                style: "color:var(--sem-success);",
                                onclick: move |_| {
                                    let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                    spawn(async move {
                                        if let Ok(sess) = supa.create_call_session(me, false).await {
                                            state.active_call.set(Some(sess));
                                            state.call_overlay_open.set(true);
                                        }
                                    });
                                },
                                SvgIcon { path: ICON_PHONE, size: 15 }
                            }

                            button {
                                class: if show_reactions() { "cw-util-icon-btn active" } else { "cw-util-icon-btn" },
                                title: "Reaksi Cepat",
                                onclick: move |_| show_reactions.set(!show_reactions()),
                                SvgIcon { path: ICON_SMILE, size: 15 }
                            }

                            button {
                                class: "cw-util-icon-btn",
                                title: "Bagikan ke Chat Pasangan",
                                onclick: move |_| {
                                    let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                    let tid = ChatThreadKind::Partner.db_thread_id(me);
                                    let share_title = item_for_share.title.clone();
                                    let mt_str = item_for_share.media_type.as_str().to_owned();
                                    let mt_lbl = item_for_share.media_type.label().to_owned();
                                    let tmdb_id = item_for_share.tmdb_id.unwrap_or(0);
                                    let card = ChatRichCard {
                                        kind: "cinema_share".to_owned(),
                                        kicker_left: "Sedang Ditonton".to_owned(),
                                        kicker_right: Some(mt_lbl),
                                        title: share_title.clone(),
                                        subtitle: if item_for_share.media_type == CinemaMediaType::Movie {
                                            "Ayo nonton bareng di Cinema".to_owned()
                                        } else {
                                            format!("S{}:E{} · Ayo nonton bareng", item_for_share.season, item_for_share.episode)
                                        },
                                        action_label: Some("Buka Laman Player".to_owned()),
                                        action_target: Some(format!("cinema_share|{mt_str}|{tmdb_id}")),
                                        action_url: item_for_share.backdrop_url(),
                                        cinema_movies: None,
                                    };
                                    let body = format!("Yuk nonton bareng: {share_title}");
                                    spawn(async move {
                                        if supa.send_chat_message(tid, me, &body, None, Some(&card)).await.is_ok() {
                                            state.reload_chat(&supa, me).await;
                                            state.show_toast("Undangan nonton dikirim ke chat");
                                        }
                                    });
                                },
                                SvgIcon { path: ICON_SHARE, size: 15 }
                            }

                            if let Some(tid) = item_for_list.tmdb_id {
                                button {
                                    class: if in_my_list { "cw-util-icon-btn active" } else { "cw-util-icon-btn" },
                                    title: if in_my_list { "Hapus dari My List" } else { "Simpan ke My List" },
                                    onclick: move |_| {
                                        let Some(supa) = (state.supabase)() else { return; };
                                        let mt = item_for_list.media_type;
                                        let cat = CinemaCatalogItem {
                                            tmdb_id: tid,
                                            media_type: mt,
                                            title: item_for_list.title.clone(),
                                            overview: item_for_list.overview.clone().unwrap_or_default(),
                                            poster_path: item_for_list.poster_path.clone(),
                                            backdrop_path: item_for_list.backdrop_path.clone(),
                                            release_year: None,
                                            vote_average: 0.0,
                                            genre_ids: Vec::new(),
                                            reason_tag: None,
                                            titled_backdrop_url: None,
                                            logo_url: None,
                                            trailer_youtube_key: None,
                                        };
                                        spawn(async move {
                                            let ok = if in_my_list {
                                                supa.remove_cinema_my_list_item(mt, tid).await.is_ok()
                                            } else {
                                                supa.save_cinema_my_list_item(&cat).await.is_ok()
                                            };
                                            if ok {
                                                if let Ok(ml) = supa.load_cinema_my_list().await {
                                                    state.my_list.set(ml);
                                                }
                                                state.show_toast(if in_my_list { "Dihapus dari My List" } else { "Disimpan ke My List" });
                                            }
                                        });
                                    },
                                    MorphPlusCheckSvg { checked: in_my_list, size: 15 }
                                }
                            }

                            button {
                                class: "cw-util-icon-btn",
                                title: "Lihat Halaman Detail",
                                onclick: move |_| {
                                    if let Some(d) = (state.cinema_watch_detail)() {
                                        state.detail_modal.set(Some(d));
                                        state.detail_related.set((state.cinema_watch_related)());
                                        state.detail_comments.set((state.cinema_watch_comments)());
                                        state.active_playback.set(None);
                                    } else if let Some(tid) = item_for_detail.tmdb_id {
                                        state.open_cinema_detail(CinemaCatalogItem {
                                            tmdb_id: tid,
                                            media_type: item_for_detail.media_type,
                                            title: item_for_detail.title.clone(),
                                            overview: item_for_detail.overview.clone().unwrap_or_default(),
                                            poster_path: item_for_detail.poster_path.clone(),
                                            backdrop_path: item_for_detail.backdrop_path.clone(),
                                            release_year: None,
                                            vote_average: 0.0,
                                            genre_ids: Vec::new(),
                                            reason_tag: None,
                                            titled_backdrop_url: None,
                                            logo_url: None,
                                            trailer_youtube_key: None,
                                        });
                                    }
                                },
                                SvgIcon { path: ICON_INFO, size: 15 }
                            }
                        }
                    }

                    if show_reactions() {
                        div { class: "cw-reaction-strip anim-enter",
                            for emoji in QUICK_REACTIONS {
                                button {
                                    key: "qr-{emoji}",
                                    class: "cw-reaction-btn",
                                    onclick: move |_| state.trigger_cinema_reaction(emoji, true),
                                    "{emoji}"
                                }
                            }
                        }
                    }

                    // Hairline Tabs: Episode | Komentar | Serupa
                    div { class: "cw-tabs",
                        if item.media_type != CinemaMediaType::Movie {
                            button {
                                class: if active_tab() == WatchPageTab::Episodes { "cw-tab active" } else { "cw-tab" },
                                onclick: move |_| active_tab.set(WatchPageTab::Episodes),
                                "Episode"
                            }
                        }
                        button {
                            class: if active_tab() == WatchPageTab::Comments { "cw-tab active" } else { "cw-tab" },
                            onclick: move |_| active_tab.set(WatchPageTab::Comments),
                            if watch_comments.is_empty() {
                                "Komentar"
                            } else {
                                "Komentar ({watch_comments.len()})"
                            }
                        }
                        button {
                            class: if active_tab() == WatchPageTab::Related { "cw-tab active" } else { "cw-tab" },
                            onclick: move |_| active_tab.set(WatchPageTab::Related),
                            "Serupa"
                        }
                    }

                    div { class: "cw-tab-body anim-enter",
                        match active_tab() {
                            WatchPageTab::Episodes if item.media_type != CinemaMediaType::Movie => rsx! {
                                div { style: "display:flex;flex-direction:column;gap:14px;",
                                    div { style: "display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;",
                                        div { style: "display:flex;align-items:center;gap:6px;flex-wrap:wrap;",
                                            for s_num in seasons_list.iter().copied() {
                                                {
                                                    let tid_opt = item.tmdb_id;
                                                    rsx! {
                                                        button {
                                                            key: "s-{s_num}",
                                                            class: if watch_season == s_num { "sp-pill active" } else { "sp-pill" },
                                                            onclick: move |_| {
                                                                state.cinema_watch_season.set(s_num);
                                                                if let Some(tid) = tid_opt {
                                                                    let tmdb = (state.tmdb)();
                                                                    spawn(async move {
                                                                        if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                                            state.cinema_watch_episodes.set(eps);
                                                                        }
                                                                    });
                                                                }
                                                            },
                                                            "Season {s_num}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);",
                                            "{watch_episodes.len()} episode"
                                        }
                                    }

                                    div { class: "atv-episode-list",
                                        for ep in watch_episodes.iter() {
                                            {
                                                let is_cur = item.season == ep.season_number && item.episode == ep.episode_number;
                                                let mut next_ep = item.clone();
                                                next_ep.season = ep.season_number;
                                                next_ep.episode = ep.episode_number;
                                                next_ep.start_at_seconds = 0.0;
                                                rsx! {
                                                    button {
                                                        key: "wep-{ep.id}",
                                                        class: if is_cur { "atv-episode-row active" } else { "atv-episode-row" },
                                                        onclick: move |_| state.open_cinema_player(next_ep.clone(), true),
                                                        div { style: "display:flex;align-items:center;justify-content:center;",
                                                            if is_cur {
                                                                EqualizerBarsSvg { size: 14 }
                                                            } else {
                                                                span { class: "tnum", style: "font-size:13px;color:var(--muted-ink);", "{ep.episode_number}" }
                                                            }
                                                        }
                                                        if let Some(st) = &ep.still_url {
                                                            img { class: "atv-episode-still", src: "{st}", loading: "lazy" }
                                                        } else {
                                                            div { class: "atv-episode-still" }
                                                        }
                                                        div { style: "min-width:0;display:flex;flex-direction:column;gap:4px;",
                                                            div { style: "display:flex;align-items:center;justify-content:space-between;gap:8px;",
                                                                span {
                                                                    class: "truncate",
                                                                    style: if is_cur { "font-weight:600;font-size:14px;color:var(--accent);" } else { "font-weight:500;font-size:14px;" },
                                                                    "{ep.episode_number}. {ep.name}"
                                                                }
                                                                if let Some(rt) = ep.runtime {
                                                                    span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);flex-shrink:0;", "{rt}m" }
                                                                }
                                                            }
                                                            span { class: "clamp-2", style: "font-size:12px;color:var(--secondary-ink);line-height:1.4;", "{ep.overview}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            },
                            WatchPageTab::Related => rsx! {
                                if watch_related.is_empty() {
                                    div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                                        "Memuat tontonan serupa..."
                                    }
                                } else {
                                    div { class: "atv-poster-rail",
                                        for rel in watch_related.iter().take(12) {
                                            {
                                                let picked = rel.clone();
                                                rsx! {
                                                    button {
                                                        key: "wrel-{rel.tmdb_id}",
                                                        class: "atv-poster-card",
                                                        onclick: move |_| state.open_cinema_detail(picked.clone()),
                                                        div { class: "atv-poster-wrap",
                                                            if let Some(p) = rel.poster_url() {
                                                                img { src: "{p}", loading: "lazy" }
                                                            }
                                                        }
                                                        span { class: "atv-card-title truncate", "{rel.title}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            },
                            _ => rsx! {
                                div { style: "display:flex;flex-direction:column;gap:12px;",
                                    div { style: "display:flex;gap:8px;",
                                        input {
                                            class: "text-input",
                                            placeholder: "Tulis catatan atau reaksi berdua untuk tontonan ini...",
                                            value: "{watch_comment_draft}",
                                            oninput: move |ev| watch_comment_draft.set(ev.value()),
                                        }
                                        button {
                                            class: "btn-primary",
                                            onclick: move |_| {
                                                let txt = watch_comment_draft().trim().to_owned();
                                                if txt.is_empty() { return; }
                                                let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                                let target = item_for_comment.clone();
                                                watch_comment_draft.set(String::new());
                                                spawn(async move {
                                                    if let Ok(row) = supa.insert_cinema_comment(me, &target, &txt).await {
                                                        state.cinema_watch_comments.write().insert(0, row.clone());
                                                        state.latest_comments.write().insert(0, row);
                                                    }
                                                });
                                            },
                                            "Kirim"
                                        }
                                    }

                                    if watch_comments.is_empty() {
                                        div { style: "padding:20px 0;color:var(--muted-ink);font-size:13px;",
                                            "Belum ada komentar. Tulis catatan pertama kalian di atas."
                                        }
                                    } else {
                                        div { class: "mac-inset-list",
                                            for c in watch_comments.iter() {
                                                div {
                                                    key: "wcm-{c.id}",
                                                    class: "mac-list-row",
                                                    style: "justify-content:flex-start;gap:12px;align-items:flex-start;",
                                                    img {
                                                        src: state.chibi_url(
                                                            CoupleProfile::from_db(&c.profile).unwrap_or(CoupleProfile::Savero),
                                                            "bahagia",
                                                        ),
                                                        style: "width:30px;height:30px;border-radius:50%;object-fit:cover;flex-shrink:0;",
                                                    }
                                                    div { style: "min-width:0;display:flex;flex-direction:column;gap:2px;",
                                                        div { style: "display:flex;align-items:center;gap:8px;font-size:12px;",
                                                            span { style: "font-weight:600;color:var(--accent);", "{c.profile}" }
                                                            if let (Some(s), Some(e)) = (c.season, c.episode) {
                                                                span { class: "tnum", style: "color:var(--muted-ink);", "S{s}:E{e}" }
                                                            }
                                                        }
                                                        span { style: "font-size:13px;color:var(--ink);line-height:1.45;", "{c.body}" }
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
        }
    }
}

/// Horizontal Borderless 16:9 Titled Backdrop Shelf with Smooth Scroll Arrows
#[component]
fn CinemaTitledShelf(
    rail_id: &'static str,
    title: String,
    items: Vec<CinemaCatalogItem>,
    on_select: EventHandler<CinemaCatalogItem>,
    on_toggle_list: EventHandler<CinemaCatalogItem>,
) -> Element {
    if items.is_empty() {
        return rsx! {};
    }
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
            div { class: "atv-rail", id: "{rail_id}",
                for item in items.iter().take(16) {
                    TitledBackdropCard {
                        key: "{rail_id}-{item.tmdb_id}",
                        item: item.clone(),
                        on_select,
                        on_toggle_list,
                    }
                }
            }
        }
    }
}

/// Large Borderless 16:9 Netflix × GogoFlix Titled Backdrop Card:
/// Priority 1: TMDB English/Indonesian Titled Backdrop (`iso_639_1="en"/"id"`)
/// Priority 2: Clean Backdrop + Transparent PNG Title Logo Overlay
/// Priority 3: Clean Backdrop + Crisp Bottom-Left Editorial Title
/// Netflix Hover-Expand: 380ms debounce -> Gravi spring scale + lazy artwork/trailer fetch
/// + muted HD YouTube Trailer autoplay via local loopback proxy + morphing Play / + / Volume controls!
#[component]
fn TitledBackdropCard(
    item: CinemaCatalogItem,
    on_select: EventHandler<CinemaCatalogItem>,
    on_toggle_list: EventHandler<CinemaCatalogItem>,
) -> Element {
    let mut state = use_context::<AppState>();
    let mut hovered = use_signal(|| false);
    let mut show_trailer = use_signal(|| false);
    let mut trailer_muted = use_signal(|| true);

    let artworks = (state.card_artworks)();
    let art = artworks.get(&(item.media_type, item.tmdb_id)).cloned();
    let titled_bg = item
        .titled_backdrop_url
        .clone()
        .or_else(|| art.as_ref().and_then(|a| a.titled_backdrop_url.clone()));
    let logo_url = item
        .logo_url
        .clone()
        .or_else(|| art.as_ref().and_then(|a| a.logo_url.clone()));
    let trailer_key = item
        .trailer_youtube_key
        .clone()
        .or_else(|| art.as_ref().and_then(|a| a.trailer_youtube_key.clone()));

    let display_img = titled_bg.clone().or_else(|| item.card_backdrop_url());
    let has_titled_art = titled_bg.is_some();
    let in_list = (state.my_list)()
        .iter()
        .any(|m| m.tmdb_id == item.tmdb_id && m.media_type == item.media_type);

    let item_detail = item.clone();
    let item_play = item.to_playback_item();
    let item_ml = item.clone();
    let hover_mt = item.media_type;
    let hover_tid = item.tmdb_id;
    let hover_item_yt = item.trailer_youtube_key.clone();
    let card_iframe_id = format!("yt-card-{}-{}", item.media_type.as_str(), item.tmdb_id);
    let card_iframe_id_mute = card_iframe_id.clone();

    rsx! {
        div {
            class: if hovered() { "atv-16x9-card is-hovered" } else { "atv-16x9-card" },
            onmouseenter: move |_| {
                hovered.set(true);
                trailer_muted.set(true);
                let init_yt = hover_item_yt.clone();
                spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_millis(420)).await;
                    if !hovered() {
                        return;
                    }
                    let mut key = init_yt.or_else(|| {
                        (state.card_artworks)()
                            .get(&(hover_mt, hover_tid))
                            .and_then(|a| a.trailer_youtube_key.clone())
                    });
                    if key.is_none() && hover_tid > 0 {
                        let tmdb = (state.tmdb)();
                        if let Some(fetched) = tmdb.fetch_card_artwork(hover_mt, hover_tid).await {
                            key = fetched.trailer_youtube_key.clone();
                            state
                                .card_artworks
                                .write()
                                .insert((hover_mt, hover_tid), fetched);
                        }
                    }
                    if hovered() && key.is_some() {
                        show_trailer.set(true);
                    }
                });
            },
            onmouseleave: move |_| {
                hovered.set(false);
                show_trailer.set(false);
                trailer_muted.set(true);
            },
            onclick: move |_| on_select.call(item_detail.clone()),

            div { class: "atv-16x9-media",
                if let Some(img_u) = display_img {
                    img { class: "atv-16x9-img", src: "{img_u}", loading: "lazy" }
                }

                if show_trailer() {
                    if let Some(yt) = &trailer_key {
                        iframe {
                            id: "{card_iframe_id}",
                            class: "atv-card-trailer-iframe",
                            src: "{state.yt_trailer_url(yt, true, 0)}",
                            allow: "autoplay; encrypted-media",
                        }
                    }
                }

                // Always ensure EVERY card shows an official Title Logo or crisp Title when backdrop has no embedded title
                if !has_titled_art && !show_trailer() {
                    div { class: "atv-16x9-scrim" }
                    if let Some(logo) = &logo_url {
                        img { class: "atv-card-logo-overlay", src: "{logo}", alt: "{item.title}" }
                    } else {
                        span { class: "atv-card-text-overlay clamp-2", "{item.title}" }
                    }
                }

                // Sleek Netflix Hover Action Bar (Zero resting clutter, Gravi spring morphing icons!)
                div { class: "atv-16x9-hover-controls",
                    button {
                        class: "atv-hover-play",
                        title: "Putar {item.title}",
                        onclick: move |ev| {
                            ev.stop_propagation();
                            state.open_cinema_player(item_play.clone(), false);
                        },
                        SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                    }
                    div { style: "display:flex;gap:6px;",
                        if show_trailer() {
                            button {
                                class: "atv-hover-mini-btn",
                                title: if trailer_muted() { "Nyalakan suara" } else { "Bisukan" },
                                onclick: move |ev| {
                                    ev.stop_propagation();
                                    let next = !trailer_muted();
                                    trailer_muted.set(next);
                                    let m_str = if next { "true" } else { "false" };
                                    let _ = document::eval(&format!(
                                        "window.__saveroYtToggleMute && window.__saveroYtToggleMute('{card_iframe_id_mute}', {m_str});"
                                    ));
                                },
                                MorphVolumeSvg { muted: trailer_muted(), size: 13 }
                            }
                        }
                        button {
                            class: "atv-hover-mini-btn",
                            title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                            onclick: move |ev| {
                                ev.stop_propagation();
                                on_toggle_list.call(item_ml.clone());
                            },
                            MorphPlusCheckSvg { checked: in_list, size: 14 }
                        }
                    }
                }
            }

            // Clean 2-Line Bare Caption Underneath
            div { class: "atv-card-caption",
                span { class: "atv-card-title truncate", "{item.title}" }
                span { class: "atv-card-sub truncate tnum",
                    span { style: "color:#F6C343;", "★" }
                    " {item.vote_average:.1}"
                    if let Some(y) = item.release_year { " · {y}" }
                    " · {item.media_type.label()}"
                }
            }
        }
    }
}
