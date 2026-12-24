//! Authentic Netflix Desktop Widescreen Cinema Hub, Dedicated Laman Player (16:9 Watch Page),
//! 2-Column Detail Modal, and Fullscreen Theater Player.
//!
//! Zero HTML `sandbox` attribute on provider iframes; protected by WebView2 navigation guard + popup shield.

use crate::icons::{
    EqualizerBarsSvg, ICON_BACK, ICON_CHECK, ICON_CLOSE, ICON_EXIT_FULLSCREEN, ICON_FULLSCREEN,
    ICON_INFO, ICON_PHONE, ICON_PIP, ICON_PLAY, ICON_PLUS, ICON_SEARCH, ICON_SERVER, ICON_SHARE,
    ICON_SKIP_NEXT, ICON_SMILE, ICON_STAR, ICON_SUBTITLES, ICON_USERS, SvgIcon,
};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_core::embed_providers::{
    EmbedUrlOptions, build_clean_youtube_embed_url, build_embed_url,
};
use savero_core::models::{
    CINEMA_PLATFORMS, ChatRichCard, ChatThreadKind, CinemaCatalogItem, CinemaMediaType,
    CinemaPlaybackItem, CoupleProfile, EmbedProviderId, format_mm_ss,
};
use savero_core::recommendation::rank_recommendations;
use savero_core::subtitles::active_cue_at;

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

#[component]
pub fn CinemaWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut search_query = use_signal(String::new);
    let mut search_results = use_signal(Vec::<CinemaCatalogItem>::new);
    let mut active_nav = use_signal(|| CinemaBrowseNav::All);
    let mut comment_draft = use_signal(String::new);

    let active_playback = (state.active_playback)();
    let cinema_pip = (state.cinema_pip_mode)();
    let cinema_fullscreen = (state.cinema_fullscreen)();

    // Dedicated Laman Player (16:9 Watch Page) OR Fullscreen Theater Mode
    if let Some(item) = active_playback
        && !cinema_pip
    {
        if cinema_fullscreen {
            return rsx! { CinemaFullscreenTheaterView { item } };
        }
        return rsx! { CinemaWatchPageView { item } };
    }

    let trending_movies = (state.trending_movies)();
    let trending_tv = (state.trending_tv)();
    let popular_anime = (state.popular_anime)();
    let continue_watching = (state.continue_watching)();
    let my_list = (state.my_list)();
    let latest_comments = (state.latest_comments)();
    let selected_platform = (state.selected_platform_id)();
    let platform_items = (state.platform_items)();
    let detail_modal = (state.detail_modal)();
    let detail_related = (state.detail_related)();
    let detail_comments = (state.detail_comments)();

    // Multi-signal "You May Also Like" recommendation ranking
    let mut pool = Vec::with_capacity(trending_movies.len() + trending_tv.len());
    pool.extend(trending_movies.iter().cloned());
    pool.extend(trending_tv.iter().cloned());
    let preferred_genres: Vec<i32> = my_list
        .iter()
        .flat_map(|m| m.genre_ids.iter().copied())
        .collect();
    let recs = rank_recommendations(&pool, &continue_watching, &preferred_genres, 14);

    let hero = match active_nav() {
        CinemaBrowseNav::Tv => trending_tv.first().or_else(|| trending_movies.first()),
        CinemaBrowseNav::Anime => popular_anime.first().or_else(|| trending_movies.first()),
        _ => trending_movies.first().or_else(|| trending_tv.first()),
    }
    .cloned();

    let open_detail = move |item: CinemaCatalogItem| {
        let tmdb = (state.tmdb)();
        let supa = (state.supabase)();
        let ext_id = format!("tmdb:{}", item.tmdb_id);
        let mt = item.media_type;
        let tid = item.tmdb_id;
        spawn(async move {
            match tmdb.fetch_title_detail(mt, tid).await {
                Ok((detail, related)) => {
                    state.detail_modal.set(Some(detail));
                    state.detail_related.set(related);
                }
                Err(e) => state.show_toast(format!("Gagal memuat detail: {e}")),
            }
            if let Some(s) = supa
                && let Ok(cm) = s.load_cinema_comments_for(mt.as_str(), &ext_id).await
            {
                state.detail_comments.set(cm);
            }
        });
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
    let is_search_active = !search_query().trim().is_empty();
    let show_hero = !is_search_active && active_nav() != CinemaBrowseNav::MyList && hero.is_some();

    rsx! {
        div { class: "nf-scroll stage-fade",
            // Authentic Netflix Floating Top Navigation Bar
            header { class: if show_hero { "nf-topbar" } else { "nf-topbar solid" },
                nav { class: "nf-nav-links",
                    for (label, nav_kind) in [
                        ("Beranda", CinemaBrowseNav::All),
                        ("Film", CinemaBrowseNav::Movies),
                        ("Serial", CinemaBrowseNav::Tv),
                        ("Anime", CinemaBrowseNav::Anime),
                        ("My List", CinemaBrowseNav::MyList),
                    ] {
                        button {
                            class: if active_nav() == nav_kind { "nf-nav-link active" } else { "nf-nav-link" },
                            onclick: move |_| active_nav.set(nav_kind),
                            "{label}"
                        }
                    }
                }

                div { class: "search-box nf-search-wrap",
                    SvgIcon { path: ICON_SEARCH, size: 14 }
                    input {
                        placeholder: "Cari judul film, serial, anime",
                        value: "{search_query}",
                        oninput: move |ev| {
                            let val = ev.value();
                            search_query.set(val.clone());
                            if val.trim().len() >= 2 {
                                let tmdb = (state.tmdb)();
                                spawn(async move {
                                    if let Ok(found) = tmdb.search_multi(&val).await {
                                        search_results.set(found);
                                    }
                                });
                            } else {
                                search_results.set(Vec::new());
                            }
                        },
                    }
                    if is_search_active {
                        button {
                            class: "icon-btn",
                            style: "width:22px;height:22px;",
                            onclick: move |_| {
                                search_query.set(String::new());
                                search_results.set(Vec::new());
                            },
                            SvgIcon { path: ICON_CLOSE, size: 12 }
                        }
                    }
                }
            }

            if is_search_active {
                div { class: "nf-section", style: "padding-bottom:32px;",
                    h2 { class: "nf-section-title", "Hasil pencarian \"{search_query}\"" }
                    div { class: "nf-related-grid",
                        for item in search_results() {
                            PosterCard {
                                item: item.clone(),
                                on_select: open_detail,
                            }
                        }
                    }
                }
            } else if active_nav() == CinemaBrowseNav::MyList {
                div { class: "nf-section", style: "padding-bottom:32px;",
                    h2 { class: "nf-section-title", "My List Berdua" }
                    if my_list.is_empty() {
                        div { style: "padding:40px 0;color:var(--muted-ink);font-size:13px;",
                            "Belum ada tontonan tersimpan di My List."
                        }
                    } else {
                        div { class: "nf-related-grid",
                            for item in my_list.iter() {
                                PosterCard {
                                    item: item.clone(),
                                    on_select: open_detail,
                                }
                            }
                        }
                    }
                }
            } else {
                // Full-Bleed Netflix Desktop Hero Billboard
                if let Some(h) = &hero {
                    {
                        let h_play = h.to_playback_item();
                        let h_det = h.clone();
                        let h_ml = h.clone();
                        let in_list = my_list.iter().any(|m| m.tmdb_id == h.tmdb_id);
                        rsx! {
                            section { class: "nf-hero",
                                if let Some(bg) = h.backdrop_url() {
                                    img { class: "nf-hero-bg", src: "{bg}" }
                                }
                                div { class: "nf-hero-scrim" }
                                div { class: "nf-hero-content",
                                    div { class: "nf-hero-meta",
                                        span { "{h.media_type.label()}" }
                                        if let Some(y) = h.release_year {
                                            span { class: "tnum", "· {y}" }
                                        }
                                        span { style: "display:inline-flex;align-items:center;gap:4px;",
                                            SvgIcon { path: ICON_STAR, size: 12, filled: true }
                                            span { class: "tnum", "{h.vote_average:.1}" }
                                        }
                                    }
                                    h1 { class: "nf-hero-title clamp-2", "{h.title}" }
                                    p {
                                        class: "clamp-2",
                                        style: "font-size:14px;color:var(--secondary-ink);line-height:1.5;",
                                        "{h.overview}"
                                    }
                                    div { class: "nf-hero-actions",
                                        button {
                                            class: "nf-btn-play",
                                            onclick: move |_| state.open_cinema_player(h_play.clone(), true),
                                            SvgIcon { path: ICON_PLAY, size: 16, filled: true }
                                            "Tonton"
                                        }
                                        button {
                                            class: "nf-btn-info",
                                            onclick: move |_| open_detail(h_det.clone()),
                                            SvgIcon { path: ICON_INFO, size: 16 }
                                            "Selengkapnya"
                                        }
                                        button {
                                            class: "icon-circle",
                                            title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                            onclick: move |_| toggle_my_list(h_ml.clone()),
                                            SvgIcon { path: if in_list { ICON_CHECK } else { ICON_PLUS }, size: 16 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Streaming Platform Filter Strip (Crisp real logos, adaptive Light/Dark contrast, ZERO glow!)
                div { class: "nf-platform-strip",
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
                                    class: if is_sel { "nf-platform-chip active" } else { "nf-platform-chip" },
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

                if let Some(pid) = &selected_platform {
                    if !platform_items.is_empty() {
                        div { class: "nf-section",
                            div { class: "nf-section-head",
                                h2 { class: "nf-section-title", "Populer di {pid}" }
                                button {
                                    class: "btn-ghost",
                                    onclick: move |_| {
                                        state.selected_platform_id.set(None);
                                        state.platform_items.set(Vec::new());
                                    },
                                    "Reset"
                                }
                            }
                            div { class: "nf-rail",
                                for item in platform_items {
                                    PosterCard {
                                        item: item.clone(),
                                        on_select: open_detail,
                                    }
                                }
                            }
                        }
                    }
                }

                // Combined Continue Watching Row (Savero + Soffie with Chibi Badge & Flush Progress Bar -> opens Laman Player!)
                if !continue_watching.is_empty() {
                    div { class: "nf-section",
                        h2 { class: "nf-section-title", "Lanjutkan Menonton" }
                        div { class: "nf-rail",
                            for cw in continue_watching.iter() {
                                {
                                    let pb = cw.to_playback_item();
                                    let pct = (cw.progress_fraction() * 100.0).clamp(4.0, 100.0);
                                    let watcher = CoupleProfile::from_db(&cw.profile).unwrap_or(CoupleProfile::Savero);
                                    let chibi_url = state.asset_url(&format!("chibis/{}", watcher.chibi_head_file("bahagia")));
                                    let thumb = pb.backdrop_url().or_else(|| pb.poster_url());
                                    rsx! {
                                        button {
                                            key: "cw-{cw.id}",
                                            class: "nf-cw-card",
                                            onclick: move |_| state.open_cinema_player(pb.clone(), true),
                                            div { class: "nf-cw-thumb",
                                                if let Some(img_u) = thumb {
                                                    img { class: "cw-bg", src: "{img_u}" }
                                                }
                                                div { class: "nf-cw-play-badge",
                                                    span { class: "icon-circle",
                                                        SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                                    }
                                                }
                                                img {
                                                    class: "nf-cw-chibi",
                                                    src: "{chibi_url}",
                                                    title: "Ditonton oleh {cw.profile}",
                                                }
                                            }
                                            div { class: "nf-cw-bar-track",
                                                div { class: "nf-cw-bar-fill", style: "width:{pct:.1}%;" }
                                            }
                                            div { class: "nf-cw-footer",
                                                span { class: "truncate", style: "font-size:13px;font-weight:500;",
                                                    "{cw.title}"
                                                }
                                                span { class: "truncate tnum", style: "font-size:11px;color:var(--muted-ink);",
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

                if !my_list.is_empty() {
                    CinemaRailSection {
                        title: "My List Berdua",
                        items: my_list.clone(),
                        on_select: open_detail,
                    }
                }

                if !recs.is_empty() {
                    CinemaRailSection {
                        title: "Rekomendasi untuk Kalian",
                        items: recs,
                        on_select: open_detail,
                    }
                }

                if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Movies {
                    CinemaRailSection {
                        title: "Film Populer Minggu Ini",
                        items: trending_movies,
                        on_select: open_detail,
                    }
                }

                if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Tv {
                    CinemaRailSection {
                        title: "Serial Populer",
                        items: trending_tv,
                        on_select: open_detail,
                    }
                }

                if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Anime {
                    CinemaRailSection {
                        title: "Anime Populer",
                        items: popular_anime,
                        on_select: open_detail,
                    }
                }

                if !latest_comments.is_empty() {
                    div { class: "nf-section", style: "padding-bottom:32px;",
                        h2 { class: "nf-section-title", "Komentar Terbaru Berdua" }
                        div { class: "nf-rail",
                            for c in latest_comments.iter().take(10) {
                                div {
                                    key: "cm-{c.id}",
                                    class: "nf-comment-card",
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

        // Authentic Netflix Desktop 2-Column Title Detail Modal
        if let Some(det) = &detail_modal {
            {
                let det_play = CinemaPlaybackItem {
                    media_type: det.media_type,
                    tmdb_id: Some(det.tmdb_id),
                    imdb_id: det.imdb_id.clone(),
                    mal_id: None,
                    title: det.title.clone(),
                    poster_path: det.poster_url.clone(),
                    backdrop_path: det.backdrop_url.clone(),
                    overview: Some(det.overview.clone()),
                    season: det.seasons.first().copied().unwrap_or(1),
                    episode: 1,
                    total_seasons: det.total_seasons,
                    total_episodes: det.total_episodes,
                    anime_audio: None,
                    start_at_seconds: 0.0,
                };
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
                };
                let det_in_list = my_list
                    .iter()
                    .any(|m| m.tmdb_id == det.tmdb_id && m.media_type == det.media_type);
                let cast_names: String = det
                    .cast
                    .iter()
                    .take(5)
                    .map(|c| c.name.as_str())
                    .collect::<Vec<_>>()
                    .join(", ");
                let genre_names = det.genres.join(", ");
                rsx! {
                    div {
                        class: "modal-backdrop",
                        onclick: move |_| state.detail_modal.set(None),
                        div {
                            class: "modal-sheet",
                            onclick: move |ev| ev.stop_propagation(),
                            // Full-Bleed 16:9 Trailer Autoplay Muted Hero
                            div { class: "nf-modal-hero",
                                if let Some(yt_key) = &det.trailer_youtube_key {
                                    iframe {
                                        src: "{build_clean_youtube_embed_url(yt_key, true, 0)}",
                                        style: "width:100%;height:100%;border:none;pointer-events:none;",
                                        allow: "autoplay; encrypted-media",
                                    }
                                } else if let Some(bg) = &det.backdrop_url {
                                    img {
                                        src: "{bg}",
                                        style: "width:100%;height:100%;object-fit:cover;",
                                    }
                                }
                                div {
                                    style: "position:absolute;inset:0;background:linear-gradient(0deg,var(--canvas) 0%,color-mix(in srgb,var(--canvas) 35%,transparent) 42%,transparent 75%);",
                                }
                                button {
                                    class: "icon-circle",
                                    style: "position:absolute;top:14px;right:14px;background:rgba(16,16,18,0.72);",
                                    title: "Tutup",
                                    onclick: move |_| state.detail_modal.set(None),
                                    SvgIcon { path: ICON_CLOSE, size: 16 }
                                }
                                div { style: "position:absolute;bottom:20px;left:28px;right:28px;display:flex;flex-direction:column;gap:12px;",
                                    h2 { style: "font-family:var(--font-display);font-size:28px;font-weight:600;letter-spacing:-0.02em;line-height:1.1;",
                                        "{det.title}"
                                    }
                                    div { style: "display:flex;align-items:center;gap:10px;",
                                        button {
                                            class: "nf-btn-play",
                                            onclick: move |_| state.open_cinema_player(det_play.clone(), true),
                                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                            "Buka Laman Player"
                                        }
                                        button {
                                            class: "icon-circle",
                                            title: if det_in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                            onclick: move |_| toggle_my_list(det_catalog.clone()),
                                            SvgIcon { path: if det_in_list { ICON_CHECK } else { ICON_PLUS }, size: 15 }
                                        }
                                        button {
                                            class: "icon-circle",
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
                                                    action_url: None,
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

                            // Netflix Authentic 2-Column Body: Synopsis + Cast/Genres + Episodes + Comments + Related
                            div { style: "padding:20px 28px 28px;display:flex;flex-direction:column;gap:24px;",
                                div { class: "nf-modal-grid",
                                    div { style: "display:flex;flex-direction:column;gap:10px;",
                                        div { class: "tnum", style: "display:flex;align-items:center;gap:8px;font-size:13px;color:var(--secondary-ink);",
                                            span { style: "color:var(--sem-success);font-weight:600;", "{det.vote_average:.1}" }
                                            if let Some(y) = det.release_year { span { "{y}" } }
                                            if let Some(m) = det.runtime_minutes { span { "{m}m" } }
                                            span { "{det.media_type.label()}" }
                                        }
                                        p { style: "font-size:14px;color:var(--ink);line-height:1.6;",
                                            "{det.overview}"
                                        }
                                    }

                                    div { style: "display:flex;flex-direction:column;gap:10px;font-size:12px;line-height:1.5;",
                                        if !cast_names.is_empty() {
                                            div {
                                                span { style: "color:var(--muted-ink);", "Pemeran: " }
                                                span { style: "color:var(--secondary-ink);", "{cast_names}" }
                                            }
                                        }
                                        if !genre_names.is_empty() {
                                            div {
                                                span { style: "color:var(--muted-ink);", "Genre: " }
                                                span { style: "color:var(--secondary-ink);", "{genre_names}" }
                                            }
                                        }
                                    }
                                }

                                // Episodes List
                                if !det.episodes.is_empty() {
                                    div { style: "display:flex;flex-direction:column;gap:10px;",
                                        h3 { style: "font-size:16px;font-weight:600;", "Episode" }
                                        div { style: "display:flex;flex-direction:column;gap:8px;max-height:280px;overflow-y:auto;",
                                            for ep in det.episodes.iter() {
                                                {
                                                    let mut ep_item = det_comment_item.clone();
                                                    ep_item.season = ep.season_number;
                                                    ep_item.episode = ep.episode_number;
                                                    rsx! {
                                                        button {
                                                            key: "ep-{ep.id}",
                                                            class: "nf-episode-row",
                                                            onclick: move |_| state.open_cinema_player(ep_item.clone(), true),
                                                            span { class: "tnum", style: "font-size:14px;color:var(--muted-ink);text-align:center;",
                                                                "{ep.episode_number}"
                                                            }
                                                            if let Some(st) = &ep.still_url {
                                                                img {
                                                                    src: "{st}",
                                                                    style: "width:128px;height:72px;border-radius:6px;object-fit:cover;background:var(--canvas);",
                                                                }
                                                            } else {
                                                                div { style: "width:128px;height:72px;border-radius:6px;background:var(--canvas);" }
                                                            }
                                                            div { style: "min-width:0;display:flex;flex-direction:column;gap:4px;",
                                                                div { class: "truncate", style: "font-weight:500;font-size:14px;", "{ep.name}" }
                                                                div { class: "clamp-2", style: "font-size:12px;color:var(--secondary-ink);line-height:1.4;", "{ep.overview}" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Comments Section
                                div { style: "display:flex;flex-direction:column;gap:10px;",
                                    h3 { style: "font-size:16px;font-weight:600;", "Komentar Berdua" }
                                    div { style: "display:flex;gap:8px;",
                                        input {
                                            class: "text-input",
                                            placeholder: "Tulis catatan atau reaksi tontonan ini",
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
                                        div { class: "mac-inset-list",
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

                                // More Like This Grid
                                if !detail_related.is_empty() {
                                    div { style: "display:flex;flex-direction:column;gap:12px;",
                                        h3 { style: "font-size:16px;font-weight:600;", "Lainnya Seperti Ini" }
                                        div { class: "nf-related-grid",
                                            for rel in detail_related.iter().take(8) {
                                                PosterCard {
                                                    item: rel.clone(),
                                                    on_select: open_detail,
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

/// Dedicated Laman Player (1:1 iOS `CinemaPlayerOverlayView` + `CinemaWatchPageControlsView` adapted for macOS Desktop):
/// 16:9 embedded player box on top + sticky header + zero-duplicate utility bar + live reactions + Episode/Komentar/Serupa tabs!
#[component]
fn CinemaWatchPageView(item: CinemaPlaybackItem) -> Element {
    let mut state = use_context::<AppState>();
    let mut show_provider_menu = use_signal(|| false);
    let mut show_sub_menu = use_signal(|| false);
    let mut show_reactions = use_signal(|| false);
    let mut active_tab = use_signal(move || {
        if item.media_type == CinemaMediaType::Movie {
            WatchPageTab::Comments
        } else {
            WatchPageTab::Episodes
        }
    });
    let mut watch_comment_draft = use_signal(String::new);

    let provider = (state.active_provider)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let external_subs = (state.external_subs)();
    let cues = (state.active_sub_cues)();
    let selected_sub = (state.selected_sub_id)();
    let cur_sec = (state.cinema_current_sec)();
    let dur_sec = (state.cinema_duration_sec)().max(60.0);
    let watch_detail = (state.cinema_watch_detail)();
    let watch_episodes = (state.cinema_watch_episodes)();
    let watch_season = (state.cinema_watch_season)();
    let watch_related = (state.cinema_watch_related)();
    let watch_comments = (state.cinema_watch_comments)();
    let floating_reactions = (state.cinema_floating_reactions)();
    let my_list = (state.my_list)();
    let is_together = (state.watch_together_session_id)().is_some();

    let item_tick = item.clone();
    use_effect(move || {
        let item_for_save = item_tick.clone();
        spawn(async move {
            let mut ticks: u32 = 0;
            loop {
                tokio::time::sleep(std::time::Duration::from_secs(1)).await;
                if (state.active_playback)().is_none() {
                    break;
                }
                let mut eval = document::eval(
                    "dioxus.send([window.__saveroCinemaPos?.t || 0, window.__saveroCinemaPos?.d || 0]);",
                );
                if let Ok(vals) = eval.recv::<Vec<f64>>().await
                    && let Some(&t) = vals.first()
                    && t > 0.0
                {
                    state.cinema_current_sec.set(t);
                    let d = vals.get(1).copied().unwrap_or(3600.0).max(60.0);
                    state.cinema_duration_sec.set(d);
                    ticks = ticks.wrapping_add(1);
                    if ticks.is_multiple_of(12)
                        && let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)())
                    {
                        let prov = (state.active_provider)().as_str().to_owned();
                        let _ = supa
                            .upsert_cinema_watch_progress(me, &item_for_save, &prov, t, d)
                            .await;
                    }
                }
            }
        });
    });

    let opts = EmbedUrlOptions {
        auto_play: true,
        start_at_seconds: (item.start_at_seconds >= 1.0).then_some(item.start_at_seconds),
        accent_hex: palette.accent.hex_bare(),
        secondary_hex: palette.surface.hex_bare(),
        subtitle_lang: prefs.auto_subtitle_lang.clone(),
        vidsrc_sh_mirror_index: 0,
    };
    let embed_url = build_embed_url(provider, &item, &opts).unwrap_or_default();
    let active_cue = active_cue_at(&cues, cur_sec);
    let sub_style = &prefs.subtitle_appearance;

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

    let item_for_together = item.clone();
    let item_for_share = item.clone();
    let item_for_list = item.clone();
    let item_for_next = item.clone();
    let item_for_comment = item.clone();
    let item_for_detail = item.clone();

    rsx! {
        div { class: "cw-page-scroll stage-fade",
            // 1. Sticky Translucent macOS Watch Page Topbar
            header { class: "cw-topbar",
                div { class: "cw-topbar-left",
                    button {
                        class: "btn-secondary",
                        style: "height:32px;padding:0 12px;border-radius:999px;font-size:12px;",
                        onclick: move |_| {
                            state.cinema_fullscreen.set(false);
                            state.active_playback.set(None);
                        },
                        SvgIcon { path: ICON_BACK, size: 15 }
                        "Kembali"
                    }
                    div { style: "min-width:0;display:flex;align-items:center;gap:8px;",
                        span { class: "truncate", style: "font-size:14px;font-weight:600;", "{item.title}" }
                        span { class: "cw-badge tnum", "{badge_text}" }
                    }
                }

                div { class: "cw-topbar-right",
                    button {
                        class: "cw-ctrl-pill",
                        onclick: move |_| {
                            show_sub_menu.set(false);
                            show_provider_menu.set(!show_provider_menu());
                        },
                        span { class: "presence-dot", style: "width:6px;height:6px;" }
                        span { "{provider.display_name()}" }
                    }

                    button {
                        class: if selected_sub.is_some() { "cw-ctrl-pill active" } else { "cw-ctrl-pill" },
                        onclick: move |_| {
                            show_provider_menu.set(false);
                            show_sub_menu.set(!show_sub_menu());
                        },
                        SvgIcon { path: ICON_SUBTITLES, size: 14 }
                        span { class: "cw-hide-narrow", "Subtitle" }
                    }

                    button {
                        class: "icon-btn",
                        title: "Mini-Player PiP",
                        onclick: move |_| state.cinema_pip_mode.set(true),
                        SvgIcon { path: ICON_PIP, size: 16 }
                    }

                    button {
                        class: "btn-primary",
                        style: "height:32px;padding:0 12px;border-radius:999px;font-size:12px;",
                        title: "Buka Layar Penuh",
                        onclick: move |_| {
                            state.cinema_fullscreen.set(true);
                        },
                        SvgIcon { path: ICON_FULLSCREEN, size: 14 }
                        span { class: "cw-hide-narrow", "Layar Penuh" }
                    }

                    if show_provider_menu() {
                        div { class: "nf-dropdown anim-modal",
                            span { style: "font-size:11px;font-weight:600;color:var(--muted-ink);padding:6px 10px;",
                                "Pilih Server Streaming"
                            }
                            for p in EmbedProviderId::ALL {
                                button {
                                    class: if p == provider { "mac-nav-item active" } else { "mac-nav-item" },
                                    onclick: move |_| {
                                        state.active_provider.set(p);
                                        let mut next_prefs = (state.prefs)();
                                        next_prefs.preferred_provider = p;
                                        state.save_prefs(next_prefs);
                                        show_provider_menu.set(false);
                                    },
                                    SvgIcon { path: ICON_SERVER, size: 14 }
                                    span { "{p.display_name()}" }
                                }
                            }
                        }
                    }

                    if show_sub_menu() {
                        div { class: "nf-dropdown anim-modal", style: "width:260px;",
                            span { style: "font-size:11px;font-weight:600;color:var(--muted-ink);padding:6px 10px;",
                                "Subtitle OpenSubtitles"
                            }
                            button {
                                class: if selected_sub.is_none() { "mac-nav-item active" } else { "mac-nav-item" },
                                onclick: move |_| {
                                    state.selected_sub_id.set(None);
                                    state.active_sub_cues.set(Vec::new());
                                    show_sub_menu.set(false);
                                },
                                "Matikan (pakai bawaan)"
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

            // 2. Centered Widescreen Laman Player Column
            div { class: "cw-container",
                // Embedded 16:9 Player Box (NOT raw fullscreen!)
                div { class: "cw-player-box",
                    iframe {
                        key: "wp-cinema-{provider.as_str()}-{item.season}-{item.episode}-{embed_url}",
                        class: "nf-player-iframe",
                        src: "{embed_url}",
                        allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                        allowfullscreen: true,
                    }

                    if let Some(cue_text) = active_cue {
                        div {
                            class: "nf-subtitle-overlay",
                            style: "bottom:{sub_style.bottom_offset_px}px;font-size:{sub_style.font_size_px}px;background:rgba(0,0,0,{f64::from(sub_style.bg_opacity_pct) / 100.0:.2});padding:6px 14px;border-radius:8px;color:#FFFFFF;",
                            "{cue_text}"
                        }
                    }

                    // Live Animated Floating Emoji Reactions Layer
                    if !floating_reactions.is_empty() {
                        div { class: "cw-float-reactions",
                            for (rid, emoji) in floating_reactions.iter() {
                                span {
                                    key: "fr-{rid}",
                                    class: "cw-float-emoji",
                                    "{emoji}"
                                }
                            }
                        }
                    }
                }

                // 3. Quiet Now-Playing Meta + Progress Bar (1:1 iOS `CinemaWatchPageControlsView`)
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
                                    span { style: "display:inline-flex;align-items:center;gap:3px;color:var(--sem-success);font-weight:600;",
                                        SvgIcon { path: ICON_STAR, size: 11, filled: true }
                                        "{rating:.1}"
                                    }
                                }
                                span { "· {provider.display_name()}" }
                            }
                        }

                        if item.media_type != CinemaMediaType::Movie {
                            button {
                                class: "btn-secondary",
                                style: "height:32px;padding:0 12px;font-size:12px;",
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

                    // Watch Progress Bar + Timestamps
                    div { style: "display:flex;flex-direction:column;gap:5px;",
                        div { class: "nf-cw-bar-track", style: "height:4px;border-radius:99px;overflow:hidden;",
                            div { class: "nf-cw-bar-fill", style: "width:{pct:.1}%;" }
                        }
                        div { class: "tnum", style: "display:flex;justify-content:space-between;font-size:11px;color:var(--muted-ink);",
                            span { "{format_mm_ss(cur_sec)} / {format_mm_ss(dur_sec)}" }
                            span { "{pct:.0}% selesai" }
                        }
                    }
                }

                // 4. Single Zero-Duplicate Utility Row (Every Action Exactly Once!)
                div { class: "cw-utility-bar",
                    button {
                        class: if is_together { "btn-primary" } else { "btn-secondary" },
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
                                        "Ayo nonton bareng di Cinema!".to_owned()
                                    } else {
                                        format!("S{}:E{} · Ayo nonton bareng!", item_for_share.season, item_for_share.episode)
                                    },
                                    action_label: Some("Buka Laman Player".to_owned()),
                                    action_target: Some(format!("cinema_share|{mt_str}|{tmdb_id}")),
                                    action_url: None,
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
                                            state.show_toast(if in_my_list {
                                                "Dihapus dari My List"
                                            } else {
                                                "Disimpan ke My List"
                                            });
                                        }
                                    });
                                },
                                SvgIcon { path: if in_my_list { ICON_CHECK } else { ICON_PLUS }, size: 15 }
                            }
                        }

                        button {
                            class: "cw-util-icon-btn",
                            title: "Info Detail Judul",
                            onclick: move |_| {
                                if let Some(d) = (state.cinema_watch_detail)() {
                                    state.detail_modal.set(Some(d));
                                    state.detail_related.set((state.cinema_watch_related)());
                                    state.detail_comments.set((state.cinema_watch_comments)());
                                    state.active_playback.set(None);
                                } else if let Some(tid) = item_for_detail.tmdb_id {
                                    let tmdb = (state.tmdb)();
                                    let mt = item_for_detail.media_type;
                                    state.active_playback.set(None);
                                    spawn(async move {
                                        if let Ok((d, rel)) = tmdb.fetch_title_detail(mt, tid).await {
                                            state.detail_modal.set(Some(d));
                                            state.detail_related.set(rel);
                                        }
                                    });
                                }
                            },
                            SvgIcon { path: ICON_INFO, size: 15 }
                        }
                    }
                }

                // Animated Inline Quick Reactions Strip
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

                // 5. Netflix Animated Underline Tabs (Episode | Komentar | Serupa)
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

                // 6. Active Tab Body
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

                                if watch_episodes.is_empty() {
                                    div { class: "cw-ep-grid",
                                        for ep_no in 1..=item.total_episodes.unwrap_or(12).clamp(1, 30) {
                                            {
                                                let is_cur = item.season == watch_season && item.episode == ep_no;
                                                let mut next_ep = item.clone();
                                                next_ep.season = watch_season;
                                                next_ep.episode = ep_no;
                                                next_ep.start_at_seconds = 0.0;
                                                rsx! {
                                                    button {
                                                        key: "epg-{ep_no}",
                                                        class: if is_cur { "btn-primary" } else { "btn-secondary" },
                                                        onclick: move |_| state.open_cinema_player(next_ep.clone(), true),
                                                        "Ep {ep_no}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    div { style: "display:flex;flex-direction:column;gap:8px;",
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
                                                        class: if is_cur { "nf-episode-row active" } else { "nf-episode-row" },
                                                        onclick: move |_| state.open_cinema_player(next_ep.clone(), true),
                                                        div { style: "display:flex;align-items:center;justify-content:center;",
                                                            if is_cur {
                                                                EqualizerBarsSvg { size: 14 }
                                                            } else {
                                                                span { class: "tnum", style: "font-size:13px;color:var(--muted-ink);", "{ep.episode_number}" }
                                                            }
                                                        }
                                                        if let Some(st) = &ep.still_url {
                                                            img {
                                                                src: "{st}",
                                                                style: "width:128px;height:72px;border-radius:6px;object-fit:cover;background:var(--canvas);",
                                                            }
                                                        } else {
                                                            div { style: "width:128px;height:72px;border-radius:6px;background:var(--canvas);" }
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
                            }
                        },
                        WatchPageTab::Related => rsx! {
                            if watch_related.is_empty() {
                                div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                                    "Memuat tontonan serupa..."
                                }
                            } else {
                                div { class: "nf-related-grid",
                                    for rel in watch_related.iter().take(12) {
                                        PosterCard {
                                            item: rel.clone(),
                                            on_select: move |picked: CinemaCatalogItem| {
                                                state.open_cinema_player(picked.to_playback_item(), true);
                                            },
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
                                    div { style: "padding:24px 0;text-align:center;color:var(--muted-ink);font-size:13px;",
                                        "Belum ada komentar. Tulis catatan pertama kalian di atas."
                                    }
                                } else {
                                    div { class: "panel-card", style: "padding:8px 16px;",
                                        div { class: "mac-inset-list", style: "border-top:none;",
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
                            }
                        },
                    }
                }
            }
        }
    }
}

/// True Fullscreen Theater Mode (entered ONLY when user clicks "Layar Penuh" inside Laman Player).
#[component]
fn CinemaFullscreenTheaterView(item: CinemaPlaybackItem) -> Element {
    let mut state = use_context::<AppState>();
    let mut show_provider_menu = use_signal(|| false);
    let mut show_sub_menu = use_signal(|| false);

    let provider = (state.active_provider)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let external_subs = (state.external_subs)();
    let cues = (state.active_sub_cues)();
    let selected_sub = (state.selected_sub_id)();
    let cur_sec = (state.cinema_current_sec)();

    let opts = EmbedUrlOptions {
        auto_play: true,
        start_at_seconds: (cur_sec >= 1.0).then_some(cur_sec),
        accent_hex: palette.accent.hex_bare(),
        secondary_hex: palette.surface.hex_bare(),
        subtitle_lang: prefs.auto_subtitle_lang.clone(),
        vidsrc_sh_mirror_index: 0,
    };
    let embed_url = build_embed_url(provider, &item, &opts).unwrap_or_default();
    let active_cue = active_cue_at(&cues, cur_sec);
    let sub_style = &prefs.subtitle_appearance;

    rsx! {
        div { class: "nf-player-shell",
            div { class: "nf-player-topbar",
                div { class: "nf-player-title-group",
                    button {
                        class: "icon-circle",
                        style: "width:34px;height:34px;background:rgba(20,20,22,0.72);",
                        title: "Kembali ke Laman Player",
                        onclick: move |_| {
                            dioxus_desktop::window().set_fullscreen(false);
                            state.cinema_fullscreen.set(false);
                        },
                        SvgIcon { path: ICON_BACK, size: 17 }
                    }
                    div { style: "display:flex;flex-direction:column;min-width:0;",
                        span { class: "truncate", style: "font-size:15px;font-weight:600;color:#FFFFFF;", "{item.title}" }
                        span { class: "truncate tnum", style: "font-size:12px;color:rgba(255,255,255,0.72);",
                            if item.media_type == CinemaMediaType::Movie {
                                "{provider.display_name()} · {prefs.preferred_quality}"
                            } else {
                                "S{item.season}:E{item.episode} · {provider.display_name()}"
                            }
                        }
                    }
                }

                div { class: "nf-player-controls",
                    button {
                        class: "nf-glass-pill",
                        onclick: move |_| {
                            show_sub_menu.set(false);
                            show_provider_menu.set(!show_provider_menu());
                        },
                        SvgIcon { path: ICON_SERVER, size: 14 }
                        "{provider.display_name()}"
                    }

                    button {
                        class: if selected_sub.is_some() { "nf-glass-pill active" } else { "nf-glass-pill" },
                        onclick: move |_| {
                            show_provider_menu.set(false);
                            show_sub_menu.set(!show_sub_menu());
                        },
                        SvgIcon { path: ICON_SUBTITLES, size: 14 }
                        "Subtitle"
                    }

                    button {
                        class: "nf-glass-pill",
                        title: "Kembali ke Laman Player",
                        onclick: move |_| {
                            dioxus_desktop::window().set_fullscreen(false);
                            state.cinema_fullscreen.set(false);
                        },
                        SvgIcon { path: ICON_EXIT_FULLSCREEN, size: 14 }
                        "Laman Player"
                    }

                    if show_provider_menu() {
                        div { class: "nf-dropdown",
                            for p in EmbedProviderId::ALL {
                                button {
                                    class: if p == provider { "mac-nav-item active" } else { "mac-nav-item" },
                                    onclick: move |_| {
                                        state.active_provider.set(p);
                                        let mut next_prefs = (state.prefs)();
                                        next_prefs.preferred_provider = p;
                                        state.save_prefs(next_prefs);
                                        show_provider_menu.set(false);
                                    },
                                    "{p.display_name()}"
                                }
                            }
                        }
                    }

                    if show_sub_menu() {
                        div { class: "nf-dropdown", style: "width:260px;",
                            span { style: "font-size:12px;font-weight:600;padding:6px 10px;", "Subtitle OpenSubtitles" }
                            button {
                                class: if selected_sub.is_none() { "mac-nav-item active" } else { "mac-nav-item" },
                                onclick: move |_| {
                                    state.selected_sub_id.set(None);
                                    state.active_sub_cues.set(Vec::new());
                                    show_sub_menu.set(false);
                                },
                                "Matikan (pakai bawaan)"
                            }
                            for tr in external_subs.iter() {
                                {
                                    let tid = tr.id.clone();
                                    let turl = tr.url.clone();
                                    let is_sel = selected_sub.as_deref() == Some(tid.as_str());
                                    rsx! {
                                        button {
                                            key: "fsub-{tid}",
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

            div { class: "nf-player-stage",
                iframe {
                    key: "fs-cinema-{provider.as_str()}-{item.season}-{item.episode}-{embed_url}",
                    class: "nf-player-iframe",
                    src: "{embed_url}",
                    allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                    allowfullscreen: true,
                }

                if let Some(cue_text) = active_cue {
                    div {
                        class: "nf-subtitle-overlay",
                        style: "bottom:{sub_style.bottom_offset_px}px;font-size:{sub_style.font_size_px}px;background:rgba(0,0,0,{f64::from(sub_style.bg_opacity_pct) / 100.0:.2});padding:6px 14px;border-radius:8px;color:#FFFFFF;",
                        "{cue_text}"
                    }
                }
            }
        }
    }
}

#[component]
fn CinemaRailSection(
    title: &'static str,
    items: Vec<CinemaCatalogItem>,
    on_select: EventHandler<CinemaCatalogItem>,
) -> Element {
    if items.is_empty() {
        return rsx! { div {} };
    }
    rsx! {
        div { class: "nf-section",
            h2 { class: "nf-section-title", "{title}" }
            div { class: "nf-rail",
                for item in items {
                    PosterCard {
                        item: item.clone(),
                        on_select: move |it| on_select.call(it),
                    }
                }
            }
        }
    }
}

#[component]
fn PosterCard(item: CinemaCatalogItem, on_select: EventHandler<CinemaCatalogItem>) -> Element {
    let click_item = item.clone();
    rsx! {
        button {
            key: "pc-{item.media_type.as_str()}-{item.tmdb_id}",
            class: "nf-poster-card",
            onclick: move |_| on_select.call(click_item.clone()),
            div { class: "nf-poster-img-wrap",
                if let Some(poster) = item.poster_url() {
                    img { src: "{poster}", loading: "lazy" }
                }
                if let Some(tag) = &item.reason_tag {
                    span {
                        class: "truncate",
                        style: "position:absolute;top:8px;left:8px;max-width:calc(100% - 16px);padding:2px 8px;border-radius:6px;background:rgba(0,0,0,0.74);color:#FFFFFF;font-size:11px;font-weight:500;",
                        "{tag}"
                    }
                }
                div { class: "nf-poster-hover-bar",
                    span { class: "tnum", style: "display:inline-flex;align-items:center;gap:4px;font-size:11px;font-weight:600;color:#FFFFFF;",
                        SvgIcon { path: ICON_STAR, size: 11, filled: true }
                        "{item.vote_average:.1}"
                    }
                    span {
                        style: "width:28px;height:28px;border-radius:50%;background:#FFFFFF;color:#111111;display:inline-flex;align-items:center;justify-content:center;",
                        SvgIcon { path: ICON_PLAY, size: 12, filled: true }
                    }
                }
            }
            div { class: "nf-poster-meta",
                span { class: "truncate", style: "font-size:13px;font-weight:500;", "{item.title}" }
                span { class: "truncate tnum", style: "font-size:11px;color:var(--muted-ink);",
                    "{item.media_type.label()}"
                    if let Some(y) = item.release_year { " · {y}" }
                }
            }
        }
    }
}
