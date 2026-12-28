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
    AiSyncRingIcon, ChristmasNeonGarlandSvg, EqualizerBarsSvg, ICON_AUDIO_SYNC, ICON_BACK,
    ICON_CHECK, ICON_CHEVRON_DOWN, ICON_CHEVRON_LEFT, ICON_CHEVRON_RIGHT, ICON_CLOSE, ICON_DANMAKU,
    ICON_FAST_FORWARD, ICON_INFO, ICON_NETWORK, ICON_PERSON, ICON_PHONE, ICON_PIP, ICON_PLAY,
    ICON_QUALITY, ICON_REFRESH, ICON_ROTATE_CCW, ICON_SEARCH, ICON_SEEK_BACK_10, ICON_SEEK_FWD_10,
    ICON_SEND, ICON_SERVER, ICON_SHARE, ICON_SHUFFLE, ICON_SKIP_NEXT, ICON_SLIDERS, ICON_SMILE,
    ICON_SNOWFLAKE, ICON_SPEED, ICON_STAR, ICON_STUDIO, ICON_SUBTITLES, ICON_TRANSLATE, ICON_USERS,
    ICON_VOLUME, MorphFitModeSvg, MorphFullscreenSvg, MorphPlayPauseSvg, MorphPlusCheckSvg,
    MorphTheaterSvg, MorphVolumeSvg, SvgIcon,
};
use crate::state::{
    AppState, CinemaEntityRoute, CinemaPortalMode, CinemaPortalState, NativeAudioTrack,
    NativeSubtitleTrack,
};
use dioxus::prelude::*;
use savero_backend::hls_sync::{HlsSyncSource, extract_hls_background_audio};
use savero_core::embed_providers::{EmbedUrlOptions, build_embed_url, fnv1a64};
use savero_core::media_segments::{MediaSegmentKind, SkipSegmentSource};
use savero_core::models::{
    CINEMA_PLATFORMS, ChatRichCard, ChatThreadKind, CinemaCatalogItem, CinemaDanmakuRow,
    CinemaEpisodeItem, CinemaMediaType, CinemaMultiSearchResult, CinemaOrgDetail,
    CinemaPersonDetail, CinemaPlaybackItem, CoupleProfile, EmbedProviderId, format_mm_ss,
};
use savero_core::recommendation::{
    CinemaMoodPreset, compute_couple_match_pct, derive_mood_tags, pick_three_quick_candidates,
    rank_by_mood, rank_recommendations,
};
use savero_core::seasonal::{SeasonalThemeKind, detect_active_season};
use savero_core::subtitles::{
    active_cue_at_linear, auto_sync_full_timelines, build_candidate_cues_window,
    estimate_intro_offset_sec, format_netflix_lines, is_near_dialogue_cue, parse_subtitles,
    pick_dialogue_anchors, transcript_cue_overlap_score,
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
    Comments,
    Related,
}

const QUICK_REACTIONS: [&str; 6] = ["❤️", "😂", "😱", "😭", "🔥", "🍿"];
const SPEED_CHOICES: [f64; 5] = [0.75, 1.0, 1.25, 1.5, 2.0];
const QUALITY_CHOICES: [(&str, &str); 4] = [
    ("auto", "Auto"),
    ("1080p", "1080p"),
    ("720p", "720p"),
    ("480p", "480p"),
];

#[component]
pub fn CinemaWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut active_nav = use_signal(|| CinemaBrowseNav::All);
    let mut quick_picker_open = use_signal(|| false);
    let mut picker_batch = use_signal(|| 0usize);
    let mut spotlight_idx = use_signal(|| 0usize);

    let preferred_genres_memo = use_memo(move || {
        state
            .my_list
            .read()
            .iter()
            .flat_map(|m| m.genre_ids.iter().copied())
            .collect::<Vec<i32>>()
    });

    // Memoize recommendation scoring & Top 10 pool so UI toggles never re-run ranking math!
    let recs_memo = use_memo(move || {
        let tm = state.trending_movies.read();
        let tv = state.trending_tv.read();
        let cw = state.continue_watching.read();
        let pref_g = preferred_genres_memo.read();
        let mut pool = Vec::with_capacity(tm.len() + tv.len());
        pool.extend(tm.iter().cloned());
        pool.extend(tv.iter().cloned());
        rank_recommendations(&pool, &cw, &pref_g, 14)
    });

    let top10_memo = use_memo(move || {
        let tm = state.trending_movies.read();
        let tv = state.trending_tv.read();
        let mut top10: Vec<CinemaCatalogItem> = Vec::with_capacity(10);
        for i in 0..10 {
            if let Some(m) = tm.get(i) {
                top10.push(m.clone());
            }
            if top10.len() >= 10 {
                break;
            }
            if let Some(t) = tv.get(i) {
                top10.push(t.clone());
            }
            if top10.len() >= 10 {
                break;
            }
        }
        top10.truncate(10);
        top10
    });

    let active_playback = (state.active_playback)();
    let cinema_pip = (state.cinema_pip_mode)();
    let cinema_fullscreen = (state.cinema_fullscreen)();
    let search_open = (state.cinema_search_open)();
    let active_entity = state.cinema_entity_stack.read().last().cloned();

    // 1. Full-Canvas GogoFlix Search View (accessible from ANY view — including Laman Player!)
    if search_open {
        return rsx! { CinemaFullSearchView {} };
    }

    // 2. Dedicated Actor / Director / Production Studio / TV Network Page (with real Back/Forward history!)
    if let Some(route) = active_entity {
        return rsx! { CinemaEntityPageView { route } };
    }

    // 3. Active Laman Player OR True Fullscreen Theater Mode
    if let Some(item) = active_playback
        && !cinema_pip
    {
        return rsx! { CinemaPlayerWorkspaceView { item, is_fullscreen: cinema_fullscreen } };
    }

    let trending_movies = state.trending_movies.read();
    let trending_tv = state.trending_tv.read();
    let popular_anime = state.popular_anime.read();
    let continue_watching = state.continue_watching.read();
    let my_list = state.my_list.read();
    let latest_comments = state.latest_comments.read();
    let active_platform_id = (state.selected_platform_id)().unwrap_or_else(|| "netflix".to_owned());
    let platform_items = state.platform_items.read();
    let platform_loading = (state.platform_loading)();
    let selected_mood_override = (state.cinema_selected_mood)();
    let my_mood_slug = (state.my_mood)();
    let effective_mood = selected_mood_override
        .unwrap_or_else(|| CinemaMoodPreset::from_couple_mood_slug(&my_mood_slug));
    let mood_items_remote = state.cinema_mood_items.read();
    let mood_loading = (state.cinema_mood_loading)();
    let because_title = (state.cinema_because_title)();
    let because_items = state.cinema_because_items.read();
    let active_season = (state.active_season)();
    let seasonal_items = state.seasonal_items.read();
    let seasonal_enabled = state.prefs.read().seasonal_theme_enabled;
    let calendar_season = {
        use chrono::Datelike;
        let today = chrono::Local::now().date_naive();
        detect_active_season(
            today.year(),
            today.month(),
            today.day(),
            &state.anniversary_date.read(),
        )
    };
    let toggle_season_label = if active_season != SeasonalThemeKind::None {
        format!("Tema {}", active_season.label())
    } else if calendar_season != SeasonalThemeKind::None {
        format!("Tema {}", calendar_season.label())
    } else {
        "Tema Musiman".to_owned()
    };
    let show_seasonal_toggle =
        active_season != SeasonalThemeKind::None || calendar_season != SeasonalThemeKind::None;
    let pref_genres = preferred_genres_memo.read();
    let recs = recs_memo.read();
    let top10 = top10_memo.read();

    // Ensure the active mood shelf ALWAYS has curated items (remote TMDB discover + instant local rank fallback)
    let mood_shelf_items: Vec<CinemaCatalogItem> = if !mood_items_remote.is_empty() {
        mood_items_remote.to_vec()
    } else {
        let mut pool = Vec::with_capacity(trending_movies.len() + trending_tv.len());
        pool.extend(trending_movies.iter().cloned());
        pool.extend(trending_tv.iter().cloned());
        rank_by_mood(&pool, &continue_watching, &pref_genres, effective_mood, 14)
    };

    // Always-shown Studio Row fallback when API is still hydrating or offline
    let studio_display_items: Vec<CinemaCatalogItem> = if !platform_items.is_empty() {
        platform_items.to_vec()
    } else if !platform_loading {
        match active_nav() {
            CinemaBrowseNav::Movies => trending_movies.iter().take(12).cloned().collect(),
            CinemaBrowseNav::Tv => trending_tv.iter().take(12).cloned().collect(),
            CinemaBrowseNav::Anime => popular_anime.iter().take(12).cloned().collect(),
            _ => top10.to_vec(),
        }
    } else {
        Vec::new()
    };

    let active_platform_label = CINEMA_PLATFORMS
        .iter()
        .find(|p| p.id == active_platform_id)
        .map_or("Netflix", |p| p.label);

    // 3-Candidate Quick Picker pool (diverse, unwatched, mood + couple-taste ranked)
    let quick_picker_candidates: Vec<CinemaCatalogItem> = if quick_picker_open() {
        let mut pool = Vec::with_capacity(
            mood_shelf_items.len()
                + trending_movies.len()
                + trending_tv.len()
                + because_items.len(),
        );
        pool.extend(mood_shelf_items.iter().cloned());
        pool.extend(because_items.iter().cloned());
        pool.extend(trending_movies.iter().cloned());
        pool.extend(trending_tv.iter().cloned());
        pick_three_quick_candidates(
            &pool,
            &continue_watching,
            &pref_genres,
            Some(effective_mood),
            picker_batch(),
        )
    } else {
        Vec::new()
    };

    // Build 5-slide Hero Showcase pool (leads with Holiday titles when Christmas / Seasonal Theme is active!)
    let hero_slides: Vec<CinemaCatalogItem> = match active_nav() {
        CinemaBrowseNav::Tv => trending_tv.iter().take(5).cloned().collect(),
        CinemaBrowseNav::Anime => popular_anime.iter().take(5).cloned().collect(),
        _ => {
            let mut list = Vec::with_capacity(5);
            if active_season != SeasonalThemeKind::None && !seasonal_items.is_empty() {
                for s in seasonal_items.iter().take(3) {
                    list.push(s.clone());
                }
            }
            for i in 0..3 {
                if list.len() < 5
                    && let Some(m) = trending_movies.get(i)
                    && !list.iter().any(|x| x.tmdb_id == m.tmdb_id)
                {
                    list.push(m.clone());
                }
                if list.len() < 5
                    && let Some(t) = trending_tv.get(i)
                    && !list.iter().any(|x| x.tmdb_id == t.tmdb_id)
                {
                    list.push(t.clone());
                }
            }
            list.truncate(5);
            list
        }
    };
    let hero_seasonal_badge = (active_season != SeasonalThemeKind::None
        && active_nav() == CinemaBrowseNav::All)
        .then_some(active_season.greeting_badge())
        .filter(|s| !s.is_empty());

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };

    let toggle_my_list = move |item: CinemaCatalogItem| {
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
    };

    let is_light_theme = state.prefs.read().theme.resolve().is_light;
    let is_catalog_loading = trending_movies.is_empty() && trending_tv.is_empty();
    let has_fullbleed_hero = active_nav() != CinemaBrowseNav::MyList && !hero_slides.is_empty();

    let season_attr = active_season.id();

    rsx! {
        div { class: "atv-cinema-shell", "data-season": "{season_attr}",
        div {
            class: "atv-cinema-scroll stage-fade",
            onscroll: move |_| {
                // Close any hovering Step 1/2 card cleanly when the user scrolls the main canvas
                let is_hovering = state.cinema_portal.peek().as_ref().is_some_and(|p| {
                    matches!(p.mode, CinemaPortalMode::HoverStep1 | CinemaPortalMode::HoverStep2)
                });
                if is_hovering {
                    let next_gen = state.cinema_portal_gen.peek().wrapping_add(1);
                    state.cinema_portal_gen.set(next_gen);
                    state.cinema_portal.set(None);
                }
            },
            // 1. Isolated Full-Bleed Hero Showcase (7-second rotation NEVER re-renders the shelves below!)
            if active_season == SeasonalThemeKind::Christmas && active_nav() != CinemaBrowseNav::MyList {
                ChristmasNeonGarlandSvg {}
            }
            if has_fullbleed_hero {
                CinemaHeroShowcase {
                    slides: hero_slides,
                    seasonal_badge: hero_seasonal_badge,
                    on_detail: open_detail,
                    on_toggle_list: toggle_my_list,
                }
            } else if is_catalog_loading && active_nav() != CinemaBrowseNav::MyList {
                div { class: "skel-hero-stage",
                    div { class: "skel-hero-content",
                        div { class: "skel-block", style: "width:240px;height:44px;border-radius:10px;" }
                        div { class: "skel-block", style: "width:160px;height:14px;border-radius:6px;" }
                        div { class: "skel-block", style: "width:420px;max-width:80vw;height:14px;border-radius:6px;" }
                        div { style: "display:flex;gap:10px;margin-top:8px;",
                            div { class: "skel-block", style: "width:110px;height:40px;border-radius:999px;" }
                            div { class: "skel-block", style: "width:140px;height:40px;border-radius:999px;" }
                        }
                    }
                }
            }

            div { class: if has_fullbleed_hero { "atv-cinema-inner over-hero" } else { "atv-cinema-inner" },
                if active_season != SeasonalThemeKind::None
                    && active_season != SeasonalThemeKind::Christmas
                    && active_nav() != CinemaBrowseNav::MyList
                {
                    div { class: "seasonal-festive-bar",
                        div { class: "seasonal-garland-lights" }
                    }
                }

                if is_catalog_loading && active_nav() != CinemaBrowseNav::MyList {
                    for row_i in 0..2 {
                        section { key: "skel-row-{row_i}", class: "atv-shelf-section",
                            div { class: "skel-block", style: "width:180px;height:20px;border-radius:6px;" }
                            div { class: "atv-rail",
                                for card_i in 0..5 {
                                    div { key: "skel-c-{row_i}-{card_i}", class: "atv-16x9-card",
                                        div { class: "skel-block", style: "width:100%;aspect-ratio:16/9;border-radius:12px;" }
                                    }
                                }
                            }
                        }
                    }
                }

                // 2. Clean Single-Line Category Bar + Seasonal Toggle + Quick Picker CTA (Mood chips moved cleanly to Mood Shelf!)
                div { class: "atv-filter-bar",
                    div { class: "atv-cat-links",
                        for (label, nav_kind, nav_key, nav_mt) in [
                            ("Semua", CinemaBrowseNav::All, "all", None),
                            ("Film", CinemaBrowseNav::Movies, "movie", Some(CinemaMediaType::Movie)),
                            ("Serial", CinemaBrowseNav::Tv, "tv", Some(CinemaMediaType::Tv)),
                            ("Anime", CinemaBrowseNav::Anime, "anime", Some(CinemaMediaType::Anime)),
                            ("My List", CinemaBrowseNav::MyList, "mylist", None),
                        ] {
                            {
                                let plat_for_nav = active_platform_id.clone();
                                rsx! {
                                    button {
                                        class: if active_nav() == nav_kind { "atv-cat-pill active" } else { "atv-cat-pill" },
                                        onclick: move |_| {
                                            active_nav.set(nav_kind);
                                            if nav_kind != CinemaBrowseNav::MyList {
                                                state.load_platform_catalog(plat_for_nav.clone(), nav_key, nav_mt);
                                            }
                                        },
                                        "{label}"
                                    }
                                }
                            }
                        }
                    }

                    div { class: "atv-filter-actions",
                        if show_seasonal_toggle {
                            button {
                                class: if seasonal_enabled && active_season != SeasonalThemeKind::None { "atv-season-toggle active" } else { "atv-season-toggle" },
                                title: "Aktifkan atau matikan dekorasi & fisika musiman",
                                onclick: move |_| state.toggle_seasonal_theme(),
                                SvgIcon { path: ICON_SNOWFLAKE, size: 13 }
                                span { "{toggle_season_label}" }
                            }
                        }
                        button {
                            class: "atv-quick-pick-btn",
                            title: "Bingung pilih? Tampilkan 3 kandidat paling cocok buat kalian",
                            onclick: move |_| {
                                picker_batch.set(0);
                                spotlight_idx.set(0);
                                quick_picker_open.set(true);
                            },
                            SvgIcon { path: ICON_SHUFFLE, size: 14 }
                            span { "Pilihkan Cepat" }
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
                                        rail_id: "grid-mylist",
                                        item: item.clone(),
                                        on_select: open_detail,
                                    }
                                }
                            }
                        }
                    }
                } else {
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
                                        let cw_art = cw.tmdb_id.and_then(|tid| {
                                            state.card_artworks.peek().get(&(cw_mt, tid)).cloned()
                                        });
                                        let cw_titled = cw_art
                                            .as_ref()
                                            .and_then(|a| a.titled_backdrop_url.clone());
                                        let cw_logo = cw_art.as_ref().and_then(|a| a.logo_url.clone());
                                        let has_titled = cw_titled.is_some();
                                        let thumb = cw_titled
                                            .or_else(|| pb.card_backdrop_url())
                                            .or_else(|| pb.poster_url());
                                        let cw_dom_id = format!("cw-card-{}", cw.id);
                                        let cw_dom_click = cw_dom_id.clone();
                                        rsx! {
                                            button {
                                                key: "cw-{cw.id}",
                                                id: "{cw_dom_id}",
                                                class: "atv-cw-card",
                                                onclick: move |_| {
                                                    let _ = document::eval(&format!(
                                                        "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('{cw_dom_click}');"
                                                    ));
                                                    state.cinema_consecutive_binge_eps.set(0);
                                                    state.open_cinema_player(pb.clone(), true);
                                                },
                                                div { class: "atv-cw-media",
                                                    if let Some(img_u) = thumb {
                                                        img { class: "atv-cw-img", src: "{img_u}", loading: "lazy", decoding: "async" }
                                                    }
                                                    div { class: "atv-cw-scrim" }
                                                    if !has_titled {
                                                        if let Some(logo) = &cw_logo {
                                                            img { class: "atv-card-logo-overlay", src: "{logo}", alt: "{cw.title}", loading: "lazy", decoding: "async" }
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
                                                        loading: "lazy",
                                                        decoding: "async",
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

                    // 4. ALWAYS-SHOWN Studio Hub + Studio Content Row (Directly Below Continue Watching!)
                    section { class: "atv-shelf-section atv-studio-section",
                        div { class: "atv-row-head atv-studio-head",
                            div { class: "atv-studio-title-wrap",
                                h2 { class: "atv-row-title", "Populer di {active_platform_label}" }
                            }
                            div { class: "atv-rail-arrows",
                                button {
                                    class: "atv-arrow-btn",
                                    title: "Geser kiri",
                                    onclick: move |_| {
                                        let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-platform', -1);");
                                    },
                                    SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                                }
                                button {
                                    class: "atv-arrow-btn",
                                    title: "Geser kanan",
                                    onclick: move |_| {
                                        let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-platform', 1);");
                                    },
                                    SvgIcon { path: ICON_CHEVRON_RIGHT, size: 15 }
                                }
                            }
                        }

                        div { class: "atv-platform-strip atv-studio-bar",
                            for plat in CINEMA_PLATFORMS {
                                {
                                    let is_sel = active_platform_id == plat.id;
                                    let logo_file = if plat.id == "disney" && is_light_theme {
                                        "platform-disney-light.png"
                                    } else {
                                        plat.logo_file
                                    };
                                    let is_dark_tpl = !is_light_theme && logo_file.contains("-tpl.");
                                    let is_wide_wordmark = matches!(plat.id, "netflix" | "crunchyroll");
                                    rsx! {
                                        button {
                                            key: "studio-{plat.id}",
                                            class: if is_sel {
                                                if is_wide_wordmark { "atv-plat-btn wordmark wide active" } else { "atv-plat-btn wordmark active" }
                                            } else if is_wide_wordmark {
                                                "atv-plat-btn wordmark wide"
                                            } else {
                                                "atv-plat-btn wordmark"
                                            },
                                            title: "{plat.label}",
                                            onclick: move |_| {
                                                let (nav_key, nav_mt) = match active_nav() {
                                                    CinemaBrowseNav::Movies => ("movie", Some(CinemaMediaType::Movie)),
                                                    CinemaBrowseNav::Tv => ("tv", Some(CinemaMediaType::Tv)),
                                                    CinemaBrowseNav::Anime => ("anime", Some(CinemaMediaType::Anime)),
                                                    _ => ("all", None),
                                                };
                                                let mut next_p = (state.prefs)();
                                                next_p.preferred_platform_id = plat.id.to_owned();
                                                state.save_prefs(next_p);
                                                state.load_platform_catalog(plat.id.to_owned(), nav_key, nav_mt);
                                            },
                                            img {
                                                class: if is_dark_tpl { "nf-logo-tpl-dark" } else { "" },
                                                src: state.platform_logo_url(logo_file),
                                                alt: "{plat.label}",
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        if platform_loading && studio_display_items.is_empty() {
                            div { class: "atv-rail", id: "rail-platform",
                                for sk in 0..5 {
                                    div { key: "skel-plat-{sk}", class: "atv-16x9-card",
                                        div { class: "skel-block", style: "width:100%;aspect-ratio:16/9;border-radius:12px;" }
                                    }
                                }
                            }
                        } else {
                            div { class: "atv-rail", id: "rail-platform",
                                for item in studio_display_items.iter().take(16) {
                                    TitledBackdropCard {
                                        key: "plat-{active_platform_id}-{item.tmdb_id}",
                                        rail_id: "rail-platform",
                                        item: item.clone(),
                                        on_select: open_detail,
                                    }
                                }
                            }
                        }
                    }

                    // 4b. Calendar-Aware Seasonal Holiday Shelf (e.g. "Spesial Natal Berdua" on Dec 27!)
                    if active_season != SeasonalThemeKind::None
                        && !seasonal_items.is_empty()
                        && active_nav() == CinemaBrowseNav::All
                    {
                        CinemaTitledShelf {
                            rail_id: "rail-seasonal",
                            title: active_season.shelf_title().to_owned(),
                            items: seasonal_items.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    // 5. Weapon #2 — Emotional Mood Micro-Genre Shelf with Integrated Mood Chips in Header!
                    if !mood_shelf_items.is_empty() || mood_loading {
                        section { class: "atv-shelf-section",
                            div { class: "atv-row-head atv-mood-shelf-head",
                                div { class: "atv-row-title-stack",
                                    h2 { class: "atv-row-title", "{effective_mood.shelf_title()}" }
                                    span { class: "atv-row-subtitle",
                                        if selected_mood_override.is_none() {
                                            "{CinemaMoodPreset::couple_mood_reason(&my_mood_slug)}"
                                        } else {
                                            "Kurasi mood {effective_mood.chip_label()}"
                                        }
                                    }
                                }
                                div { class: "atv-mood-inline-controls",
                                    div { class: "atv-mood-strip inline",
                                        button {
                                            class: if selected_mood_override.is_none() { "atv-mood-chip active" } else { "atv-mood-chip" },
                                            title: "{CinemaMoodPreset::couple_mood_reason(&my_mood_slug)}",
                                            onclick: move |_| {
                                                state.cinema_selected_mood.set(None);
                                                let auto_m = CinemaMoodPreset::from_couple_mood_slug(&state.my_mood.peek());
                                                state.load_mood_catalog(auto_m, None);
                                            },
                                            span { class: "atv-mood-dot" }
                                            span { "Sesuai Mood" }
                                        }
                                        for preset in CinemaMoodPreset::ALL {
                                            button {
                                                key: "mood-{preset.id()}",
                                                class: if selected_mood_override == Some(preset) { "atv-mood-chip active" } else { "atv-mood-chip" },
                                                onclick: move |_| {
                                                    state.cinema_selected_mood.set(Some(preset));
                                                    let nav_mt = match active_nav() {
                                                        CinemaBrowseNav::Movies => Some(CinemaMediaType::Movie),
                                                        CinemaBrowseNav::Tv => Some(CinemaMediaType::Tv),
                                                        CinemaBrowseNav::Anime => Some(CinemaMediaType::Anime),
                                                        _ => None,
                                                    };
                                                    state.load_mood_catalog(preset, nav_mt);
                                                },
                                                "{preset.chip_label()}"
                                            }
                                        }
                                    }
                                    div { class: "atv-rail-arrows",
                                        button {
                                            class: "atv-arrow-btn",
                                            title: "Geser kiri",
                                            onclick: move |_| {
                                                let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-mood', -1);");
                                            },
                                            SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                                        }
                                        button {
                                            class: "atv-arrow-btn",
                                            title: "Geser kanan",
                                            onclick: move |_| {
                                                let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-mood', 1);");
                                            },
                                            SvgIcon { path: ICON_CHEVRON_RIGHT, size: 15 }
                                        }
                                    }
                                }
                            }
                            if mood_loading && mood_shelf_items.is_empty() {
                                div { class: "atv-rail", id: "rail-mood",
                                    for sk in 0..5 {
                                        div { key: "skel-m-{sk}", class: "atv-16x9-card",
                                            div { class: "skel-block", style: "width:100%;aspect-ratio:16/9;border-radius:12px;" }
                                        }
                                    }
                                }
                            } else {
                                div { class: "atv-rail", id: "rail-mood",
                                    for item in mood_shelf_items.iter().take(16) {
                                        TitledBackdropCard {
                                            key: "mood-{effective_mood.id()}-{item.tmdb_id}",
                                            rail_id: "rail-mood",
                                            item: item.clone(),
                                            on_select: open_detail,
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 6. Weapon #2 — Conversational Personal History Row ("Karena kalian baru nonton [Judul]")
                    if let Some(ref b_title) = because_title {
                        if !because_items.is_empty() && active_nav() == CinemaBrowseNav::All {
                            CinemaTitledShelf {
                                rail_id: "rail-because",
                                title: format!("Karena kalian baru nonton {b_title}"),
                                items: because_items.to_vec(),
                                on_select: open_detail,
                            }
                        }
                    }

                    // 7. Prominent 16:9 Titled Backdrop Shelves (Clean resting cards + 2-Step Netflix Hover!)
                    if active_nav() == CinemaBrowseNav::All && !top10.is_empty() {
                        CinemaTitledShelf {
                            rail_id: "rail-trending",
                            title: "Sedang Tren Minggu Ini".to_owned(),
                            items: top10.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Tv {
                        CinemaTitledShelf {
                            rail_id: "rail-tv",
                            title: "Serial Populer".to_owned(),
                            items: trending_tv.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Movies {
                        CinemaTitledShelf {
                            rail_id: "rail-movies",
                            title: "Film Populer".to_owned(),
                            items: trending_movies.to_vec(),
                            on_select: open_detail,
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
                                                        img { src: "{p}", loading: "lazy", decoding: "async" }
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
                            items: my_list.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    if !recs.is_empty() {
                        CinemaTitledShelf {
                            rail_id: "rail-recs",
                            title: "Rekomendasi untuk Kalian".to_owned(),
                            items: recs.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    if active_nav() == CinemaBrowseNav::All || active_nav() == CinemaBrowseNav::Anime {
                        CinemaTitledShelf {
                            rail_id: "rail-anime",
                            title: "Anime Populer".to_owned(),
                            items: popular_anime.to_vec(),
                            on_select: open_detail,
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

            // Continuous Shared-Trailer 2-Step Hover Portal & Netflix Floating Preview Modal (Image 5!)
            // Mounted outside .atv-cinema-scroll so position:fixed NEVER clips inside .atv-rail!
            CinemaContinuousPortal {
                on_toggle_list: toggle_my_list,
            }

            // Redesigned Cinematic Spotlight Deck ("Pilihkan Cepat Berdua" — Image 4!)
            if quick_picker_open() {
                div {
                    class: "qp-backdrop",
                    onclick: move |_| quick_picker_open.set(false),
                    div {
                        class: "qp-modal qp-spotlight-modal anim-modal",
                        onclick: move |ev| ev.stop_propagation(),
                        div { class: "qp-head",
                            div { class: "qp-head-copy",
                                h2 { class: "qp-title", "Pilihkan Cepat Berdua" }
                                p { class: "qp-sub",
                                    "Tiga pilihan terbaik untuk mood {effective_mood.chip_label()}"
                                }
                            }
                            div { class: "qp-head-right",
                                button {
                                    class: "atv-btn-glass",
                                    style: "height:32px;padding:0 12px;font-size:12px;",
                                    onclick: move |_| {
                                        picker_batch.set(picker_batch().wrapping_add(1));
                                        spotlight_idx.set(0);
                                    },
                                    SvgIcon { path: ICON_REFRESH, size: 13 }
                                    span { "Acak 3 Baru" }
                                }
                                button {
                                    class: "atv-arrow-btn",
                                    title: "Tutup",
                                    onclick: move |_| quick_picker_open.set(false),
                                    SvgIcon { path: ICON_CLOSE, size: 15 }
                                }
                            }
                        }

                        div { class: "qp-mood-row",
                            for preset in CinemaMoodPreset::ALL {
                                button {
                                    key: "qpm-{preset.id()}",
                                    class: if effective_mood == preset { "atv-mood-chip active" } else { "atv-mood-chip" },
                                    onclick: move |_| {
                                        state.cinema_selected_mood.set(Some(preset));
                                        picker_batch.set(0);
                                        spotlight_idx.set(0);
                                        state.load_mood_catalog(preset, None);
                                    },
                                    "{preset.chip_label()}"
                                }
                            }
                        }

                        if !quick_picker_candidates.is_empty() {
                            {
                                let active_i = spotlight_idx() % quick_picker_candidates.len();
                                let feat = &quick_picker_candidates[active_i];
                                let feat_pct = compute_couple_match_pct(feat, &pref_genres, Some(effective_mood));
                                let feat_tags = derive_mood_tags(feat).join(" · ");
                                let feat_art = state
                                    .card_artworks
                                    .peek()
                                    .get(&(feat.media_type, feat.tmdb_id))
                                    .cloned();
                                let feat_bg = feat
                                    .backdrop_url()
                                    .or_else(|| feat_art.as_ref().and_then(|a| a.titled_backdrop_url.clone()))
                                    .or_else(|| feat.poster_url());
                                let feat_logo = feat
                                    .logo_url
                                    .clone()
                                    .or_else(|| feat_art.as_ref().and_then(|a| a.logo_url.clone()));
                                let feat_cert = feat_art.as_ref().and_then(|a| a.certification.clone());
                                let feat_play = feat.to_playback_item();
                                let feat_together = feat.to_playback_item();
                                let feat_det = feat.clone();

                                rsx! {
                                    // Featured Widescreen Spotlight Stage
                                    div {
                                        key: "qp-stage-{feat.tmdb_id}",
                                        id: "qp-spotlight-stage",
                                        class: "qp-spotlight-stage anim-enter",
                                        if let Some(bg) = feat_bg {
                                            img { class: "qp-stage-bg", src: "{bg}", alt: "{feat.title}" }
                                        }
                                        div { class: "qp-stage-scrim" }
                                        div { class: "qp-stage-content",
                                            div { class: "qp-stage-kicker tnum",
                                                span { class: "atv-match-pct", "{feat_pct}% Cocok" }
                                                if let Some(cert) = &feat_cert {
                                                    span { class: "nf-cert-box", "{cert}" }
                                                }
                                                if let Some(y) = feat.release_year {
                                                    span { "{y}" }
                                                }
                                                span { "· {feat_tags}" }
                                            }
                                            if let Some(logo) = feat_logo {
                                                img { class: "qp-stage-logo", src: "{logo}", alt: "{feat.title}" }
                                            } else {
                                                h3 { class: "qp-stage-title", "{feat.title}" }
                                            }
                                            p { class: "qp-stage-desc clamp-2",
                                                if feat.overview.is_empty() {
                                                    "Rekomendasi pilihan sesuai mood dan selera kalian malam ini."
                                                } else {
                                                    "{feat.overview}"
                                                }
                                            }
                                            div { class: "qp-stage-actions",
                                                button {
                                                    class: "atv-btn-white",
                                                    style: "height:38px;padding:0 18px;font-size:13px;",
                                                    onclick: move |_| {
                                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('qp-spotlight-stage');");
                                                        quick_picker_open.set(false);
                                                        state.cinema_consecutive_binge_eps.set(0);
                                                        state.open_cinema_player(feat_play.clone(), false);
                                                    },
                                                    SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                                    "Putar Sekarang"
                                                }
                                                button {
                                                    class: "atv-btn-glass",
                                                    style: "height:38px;padding:0 16px;font-size:13px;",
                                                    onclick: move |_| {
                                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('qp-spotlight-stage');");
                                                        quick_picker_open.set(false);
                                                        state.cinema_consecutive_binge_eps.set(0);
                                                        state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                                        state.play_couple_chime();
                                                        state.open_cinema_player(feat_together.clone(), true);
                                                    },
                                                    SvgIcon { path: ICON_USERS, size: 14 }
                                                    "Nonton Bareng"
                                                }
                                                button {
                                                    class: "atv-btn-glass",
                                                    style: "height:38px;padding:0 14px;font-size:13px;",
                                                    onclick: move |_| {
                                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('qp-spotlight-stage');");
                                                        quick_picker_open.set(false);
                                                        state.open_cinema_detail(feat_det.clone());
                                                    },
                                                    "Detail"
                                                }
                                            }
                                        }
                                    }

                                    // 3 Tactile Candidate Selector Cards
                                    div { class: "qp-selector-row",
                                        for (idx, cand) in quick_picker_candidates.iter().enumerate() {
                                            {
                                                let pct = compute_couple_match_pct(cand, &pref_genres, Some(effective_mood));
                                                let c_art = state
                                                    .card_artworks
                                                    .peek()
                                                    .get(&(cand.media_type, cand.tmdb_id))
                                                    .cloned();
                                                let thumb = cand
                                                    .titled_backdrop_url
                                                    .clone()
                                                    .or_else(|| c_art.as_ref().and_then(|a| a.titled_backdrop_url.clone()))
                                                    .or_else(|| cand.card_backdrop_url())
                                                    .or_else(|| cand.poster_url());
                                                let is_sel = idx == active_i;
                                                let cand_num = idx + 1;
                                                rsx! {
                                                    button {
                                                        key: "qpsel-{cand.tmdb_id}",
                                                        class: if is_sel { "qp-sel-card active" } else { "qp-sel-card" },
                                                        onmouseenter: move |_| spotlight_idx.set(idx),
                                                        onclick: move |_| spotlight_idx.set(idx),
                                                        div { class: "qp-sel-thumb",
                                                            if let Some(u) = thumb {
                                                                img { src: "{u}", alt: "{cand.title}" }
                                                            }
                                                            span { class: "qp-sel-num tnum", "0{cand_num}" }
                                                        }
                                                        div { class: "qp-sel-meta",
                                                            span { class: "qp-sel-title truncate", "{cand.title}" }
                                                            span { class: "qp-sel-sub tnum",
                                                                span { class: "atv-match-pct", "{pct}% Cocok" }
                                                                if let Some(y) = cand.release_year { " · {y}" }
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
    }
}

const POPULAR_SEARCH_TERMS: [&str; 10] = [
    "Spider-Man",
    "Jujutsu Kaisen",
    "Stranger Things",
    "Interstellar",
    "The Amazing World of Gumball",
    "One Piece",
    "The Last of Us",
    "Spirited Away",
    "Dune",
    "Harry Potter",
];

fn levenshtein_distance(a: &str, b: &str) -> usize {
    let ac: Vec<char> = a.chars().collect();
    let bc: Vec<char> = b.chars().collect();
    let (m, n) = (ac.len(), bc.len());
    let mut dp = vec![vec![0usize; n + 1]; m + 1];
    for (i, row) in dp.iter_mut().enumerate().take(m + 1) {
        row[0] = i;
    }
    for (j, cell) in dp[0].iter_mut().enumerate().take(n + 1) {
        *cell = j;
    }
    for i in 1..=m {
        for j in 1..=n {
            let cost = usize::from(ac[i - 1] != bc[j - 1]);
            dp[i][j] = (dp[i - 1][j] + 1)
                .min(dp[i][j - 1] + 1)
                .min(dp[i - 1][j - 1] + cost);
        }
    }
    dp[m][n]
}

fn suggest_spelling_correction(query: &str, recent: &[String]) -> Option<String> {
    let q = query.trim();
    if q.chars().count() < 3 {
        return None;
    }
    let norm = q.to_ascii_lowercase();
    let max_dist = (norm.len() / 4).max(2);
    let mut best: Option<(usize, String)> = None;
    for cand in recent
        .iter()
        .map(String::as_str)
        .chain(POPULAR_SEARCH_TERMS.iter().copied())
    {
        let cl = cand.trim().to_ascii_lowercase();
        if cl.is_empty() || cl == norm {
            continue;
        }
        let d = levenshtein_distance(&norm, &cl);
        let max_len = norm.len().max(cl.len()).max(1);
        if d <= max_dist
            && (d as f64 / max_len as f64) <= 0.36
            && best.as_ref().is_none_or(|(bd, _)| d < *bd)
        {
            best = Some((d, cand.to_owned()));
        }
    }
    best.map(|(_, s)| s)
}

fn person_initials(name: &str) -> String {
    let mut out = String::with_capacity(2);
    for part in name.split_whitespace().take(2) {
        if let Some(ch) = part.chars().next() {
            out.push(ch.to_ascii_uppercase());
        }
    }
    if out.is_empty() { "?".to_owned() } else { out }
}

/// GogoFlix-Grade Full-Canvas Search Experience (Unslopped Apple/macOS Craft):
/// - Accessible from ANY screen including Laman Player (Back `<` returns straight to your movie!)
/// - Multi-type TMDB search: Movies, Series, Anime & People (real portraits!)
/// - Filter pills with live counts + Sort (`Relevansi` / `Terbaru` / `Rating Tertinggi`)
/// - Recent Searches + Popular Quick Picks + Levenshtein `"Mungkin maksudmu..."` typo recovery!
#[component]
fn CinemaFullSearchView() -> Element {
    let mut state = use_context::<AppState>();
    let mut search_res = use_signal(CinemaMultiSearchResult::default);
    let mut searching = use_signal(|| false);
    let mut filter_kind = use_signal(|| "all".to_owned());
    let mut sort_by = use_signal(|| "default".to_owned());
    let mut search_seq = use_signal(|| 0u64);

    let query_now = (state.cinema_search_query)();
    let query_eff = query_now.clone();
    let recent_list = (state.cinema_recent_searches)();

    // Auto-run debounced search whenever `cinema_search_query` changes (e.g. from topbar or Back/Forward!)
    use_effect(use_reactive!(|(query_eff,)| {
        let trimmed = query_eff.trim().to_owned();
        let seq = search_seq.peek().wrapping_add(1);
        search_seq.set(seq);
        if trimmed.len() < 2 {
            search_res.set(CinemaMultiSearchResult::default());
            searching.set(false);
            return;
        }
        searching.set(true);
        let tmdb = (state.tmdb)();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(240)).await;
            if *search_seq.peek() != seq {
                return;
            }
            if let Ok(found) = tmdb.search_multi_rich(&trimmed).await {
                if *search_seq.peek() != seq {
                    return;
                }
                let enriched = tmdb.enrich_catalog_artworks(&found.items, 12).await;
                if !enriched.is_empty() {
                    state.card_artworks.write().extend(enriched);
                }
                if *search_seq.peek() == seq {
                    search_res.set(found);
                }
            }
            if *search_seq.peek() == seq {
                searching.set(false);
            }
        });
    }));

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };

    let data = search_res();
    let movies_cnt = data
        .items
        .iter()
        .filter(|x| x.media_type == CinemaMediaType::Movie)
        .count();
    let tv_cnt = data
        .items
        .iter()
        .filter(|x| x.media_type == CinemaMediaType::Tv)
        .count();
    let anime_cnt = data
        .items
        .iter()
        .filter(|x| x.media_type == CinemaMediaType::Anime)
        .count();
    let people_cnt = data.people.len();
    let all_cnt = data.items.len();

    let mut filtered_items: Vec<CinemaCatalogItem> = match filter_kind().as_str() {
        "movie" => data
            .items
            .iter()
            .filter(|x| x.media_type == CinemaMediaType::Movie)
            .cloned()
            .collect(),
        "tv" => data
            .items
            .iter()
            .filter(|x| x.media_type == CinemaMediaType::Tv)
            .cloned()
            .collect(),
        "anime" => data
            .items
            .iter()
            .filter(|x| x.media_type == CinemaMediaType::Anime)
            .cloned()
            .collect(),
        "person" => Vec::new(),
        _ => data.items.clone(),
    };

    match sort_by().as_str() {
        "newest" => {
            filtered_items.sort_by_key(|a| std::cmp::Reverse(a.release_year.unwrap_or(0)));
        }
        "top_rated" => filtered_items.sort_by(|a, b| b.vote_average.total_cmp(&a.vote_average)),
        _ => {}
    }

    let has_query = query_now.trim().len() >= 2;
    let did_you_mean = if has_query && !searching() && all_cnt == 0 && people_cnt == 0 {
        suggest_spelling_correction(&query_now, &recent_list)
    } else {
        None
    };

    rsx! {
        div { class: "atv-search-page stage-fade",
            div { class: "atv-search-header",
                div { class: "atv-search-pill-lg",
                    SvgIcon { path: ICON_SEARCH, size: 18 }
                    input {
                        autofocus: true,
                        placeholder: "Cari film, serial, anime, atau nama aktor & sutradara...",
                        value: "{query_now}",
                        oninput: move |ev| {
                            state.cinema_search_query.set(ev.value());
                        },
                        onkeydown: move |ev| {
                            if ev.key() == Key::Enter {
                                let q = state.cinema_search_query.peek().clone();
                                state.record_recent_search(&q);
                            } else if ev.key() == Key::Escape {
                                if state.can_nav_back() {
                                    state.nav_back();
                                } else {
                                    state.cinema_search_open.set(false);
                                }
                            }
                        },
                    }
                    if searching() {
                        div { class: "spinner", style: "width:16px;height:16px;" }
                    } else if !query_now.is_empty() {
                        button {
                            class: "atv-circle-btn",
                            title: "Bersihkan pencarian",
                            onclick: move |_| {
                                state.cinema_search_query.set(String::new());
                                search_res.set(CinemaMultiSearchResult::default());
                            },
                            SvgIcon { path: ICON_CLOSE, size: 14 }
                        }
                    }
                }
            }

            if has_query {
                div { class: "gf-search-toolbar",
                    div { class: "gf-search-filters",
                        for (fkey, flbl, fcnt) in [
                            ("all", "Semua", all_cnt),
                            ("movie", "Film", movies_cnt),
                            ("tv", "Serial", tv_cnt),
                            ("anime", "Anime", anime_cnt),
                            ("person", "Tokoh", people_cnt),
                        ] {
                            button {
                                key: "sf-{fkey}",
                                class: if filter_kind() == fkey { "atv-cat-pill active tnum" } else { "atv-cat-pill tnum" },
                                onclick: move |_| filter_kind.set(fkey.to_owned()),
                                "{flbl}"
                                span { class: "gf-pill-count", "{fcnt}" }
                            }
                        }
                    }
                    if filter_kind() != "person" {
                        div { class: "gf-search-sort",
                            span { class: "cw-order-label", "Urutkan" }
                            select {
                                class: "cw-order-select",
                                value: "{sort_by()}",
                                onchange: move |ev| sort_by.set(ev.value()),
                                option { value: "default", "Relevansi" }
                                option { value: "newest", "Terbaru" }
                                option { value: "top_rated", "Rating Tertinggi" }
                            }
                        }
                    }
                }
            }

            if let Some(sug) = did_you_mean {
                {
                    let sug_click = sug.clone();
                    rsx! {
                        div { class: "gf-dym-banner",
                            span { "Mungkin maksudmu " }
                            button {
                                class: "gf-dym-btn",
                                onclick: move |_| {
                                    state.record_recent_search(&sug_click);
                                    state.cinema_search_query.set(sug_click.clone());
                                },
                                "\"{sug}\""
                            }
                            span { "?" }
                        }
                    }
                }
            }

            if !has_query {
                div { class: "gf-search-empty-grid",
                    if !recent_list.is_empty() {
                        div { class: "gf-search-block",
                            div { class: "gf-search-block-head",
                                span { class: "gf-search-block-title", "Pencarian Terakhir" }
                                button {
                                    class: "cw-synopsis-more",
                                    onclick: move |_| state.cinema_recent_searches.write().clear(),
                                    "Bersihkan"
                                }
                            }
                            div { class: "gf-chip-wrap",
                                for term in recent_list.iter().cloned() {
                                    {
                                        let tc = term.clone();
                                        rsx! {
                                            button {
                                                key: "rec-{term}",
                                                class: "gf-term-chip",
                                                onclick: move |_| state.cinema_search_query.set(tc.clone()),
                                                "{term}"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    div { class: "gf-search-block",
                        span { class: "gf-search-block-title", "Populer Dicari" }
                        div { class: "gf-chip-wrap",
                            for term in POPULAR_SEARCH_TERMS {
                                button {
                                    key: "pop-{term}",
                                    class: "gf-term-chip",
                                    onclick: move |_| {
                                        state.record_recent_search(term);
                                        state.cinema_search_query.set(term.to_owned());
                                    },
                                    "{term}"
                                }
                            }
                        }
                    }
                }
            } else if searching() && all_cnt == 0 && people_cnt == 0 {
                div { class: "atv-grid-16x9",
                    for si in 0..8 {
                        div { key: "sskel-{si}", class: "skel-block", style: "aspect-ratio:16/9;border-radius:12px;" }
                    }
                }
            } else {
                // People Portrait Strip (shown in `Semua` when people matched, or full grid in `Tokoh`)
                if !data.people.is_empty() && (filter_kind() == "all" || filter_kind() == "person") {
                    div { class: "gf-people-section",
                        div { class: "gf-search-block-head",
                            span { class: "gf-search-block-title", "Aktor & Sutradara" }
                            if filter_kind() == "all" && data.people.len() > 6 {
                                button {
                                    class: "cw-synopsis-more",
                                    onclick: move |_| filter_kind.set("person".to_owned()),
                                    "Lihat semua ({data.people.len()})"
                                }
                            }
                        }
                        div {
                            class: if filter_kind() == "person" { "gf-people-grid" } else { "gf-people-rail" },
                            for p in data.people.iter().take(if filter_kind() == "person" { 24 } else { 10 }) {
                                {
                                    let pid = p.id;
                                    let pname = p.name.clone();
                                    let is_dir = p.known_for_department.eq_ignore_ascii_case("Directing");
                                    let init = person_initials(&p.name);
                                    rsx! {
                                        button {
                                            key: "sp-{pid}",
                                            class: "gf-person-card",
                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                id: pid,
                                                name: pname.clone(),
                                                prefer_directing: is_dir,
                                            }),
                                            div { class: "gf-person-avatar",
                                                if let Some(pu) = &p.profile_url {
                                                    img { src: "{pu}", alt: "{p.name}", loading: "lazy" }
                                                } else {
                                                    span { class: "gf-person-init", "{init}" }
                                                }
                                            }
                                            span { class: "gf-person-name truncate", "{p.name}" }
                                            span { class: "gf-person-dept truncate",
                                                if is_dir { "Sutradara" } else { "Pemeran" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if filter_kind() != "person" {
                    if filtered_items.is_empty() && !searching() {
                        div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                            "Tidak ditemukan tayangan untuk \"{query_now.trim()}\"."
                        }
                    } else if !filtered_items.is_empty() {
                        div { class: "atv-grid-16x9",
                            for item in filtered_items {
                                TitledBackdropCard {
                                    key: "sr-{item.media_type.as_str()}-{item.tmdb_id}",
                                    rail_id: "search",
                                    item,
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

/// Unified Pro Cinema Laman Player + True OS Fullscreen Theater:
/// - Native WebView2 Subframe Video Bridge with sleek Windows-DPI-scaled crisp icons
/// - YouTube-Inspired Dynamic Luminance Gradient Scrubber + 120fps Hover Timestamp Preview
/// - Gravi Spring Animations: Center Play/Pause Burst, Curved -10s/+10s Ripple Arcs,
///   Hover-Expanding Volume Slider, Morphing Play/Pause/Volume/Fit/Fullscreen Icons & Smooth Theater Zoom
/// - True OS Borderless Fullscreen covering the Windows Taskbar + Ambient Cinema Laman Player
#[component]
fn CinemaPlayerWorkspaceView(item: CinemaPlaybackItem, is_fullscreen: bool) -> Element {
    let mut state = use_context::<AppState>();
    let mut show_settings_menu = use_signal(|| false);
    let mut show_sub_menu = use_signal(|| false);
    let mut show_react_tray = use_signal(|| false);
    let mut synopsis_expanded = use_signal(|| false);
    let mut active_tab = use_signal(|| WatchPageTab::Comments);
    let mut danmaku_draft = use_signal(String::new);
    let mut watch_comment_draft = use_signal(String::new);
    let mut hud_visible = use_signal(|| true);
    let mut hud_token = use_signal(|| 0u64);
    let mut fs_compose_open = use_signal(|| false);
    let mut show_netflix_pause = use_signal(move || (state.cinema_is_paused)());

    // Tactile Gravi Spring feedback animation tokens
    let mut center_burst_tok = use_signal(|| 0u64);
    let mut center_burst_playing = use_signal(|| true);
    let mut ripple_left_tok = use_signal(|| 0u64);
    let mut ripple_right_tok = use_signal(|| 0u64);
    let mut spin_back_tok = use_signal(|| 0u64);
    let mut spin_fwd_tok = use_signal(|| 0u64);
    let mut click_seq = use_signal(|| 0u64);
    let mut smart_rewind_sub_tok = use_signal(|| 0u64);

    let provider = (state.active_provider)();
    let prefs = (state.prefs)();
    let palette = prefs.theme.resolve();
    let external_subs = (state.external_subs)();
    let native_subs = (state.cinema_native_subs)();
    let audio_tracks = (state.cinema_audio_tracks)();
    let selected_sub = (state.selected_sub_id)();
    let provider_has_sub = (state.cinema_provider_has_sub)();
    let sub_offset = (state.cinema_sub_offset_sec)();
    let auto_sync_status = (state.cinema_auto_sync_status)();
    let auto_sync_locked = (state.cinema_auto_sync_locked)();
    let ai_sync_busy = (state.cinema_ai_sync_busy)();
    let ai_sync_pct = (state.cinema_ai_sync_pct)();
    let ai_sync_mismatch = (state.cinema_ai_sync_mismatch)();
    let ai_sync_transcript = (state.cinema_ai_sync_transcript)();
    let sub_translating = (state.cinema_sub_translating)();
    let captured_vtt_ready = !(state.cinema_captured_vtt_cues)().is_empty();
    let bridge_ready = (state.cinema_bridge_ready)();
    let frame_ready = (state.cinema_frame_ready)();
    let needs_user_play = (state.cinema_needs_user_play)();
    let is_theater = (state.cinema_theater_mode)() && !is_fullscreen;
    let theater_anim_tok = (state.cinema_theater_anim_tok)();
    let watch_collection = (state.cinema_watch_collection)();
    let provider_blocked = (state.cinema_provider_blocked)();
    let native_chrome = (state.cinema_native_chrome)();
    // Unified single player: Pro HUD is ALWAYS our single player layer (never flickers to a 2nd "old" player).
    // Yields only if a provider displays an interactive CAPTCHA/error wall.
    let pro_hud_active = !native_chrome && !provider_blocked;
    let is_paused = (state.cinema_is_paused)();
    let mut binge_checkin_open = use_signal(|| false);
    let mut binge_checkin_fired = use_signal(|| false);
    let mut loading_elapsed_slow = use_signal(|| false);
    let mut auto_failover_gen = use_signal(|| 0u64);
    let mut curtain_dismissed = use_signal(move || *state.cinema_frame_ready.peek());
    let mut sub_borrow_ep = use_signal(move || item.episode.max(1));
    let mut sub_borrow_busy = use_signal(|| false);
    let mut active_ep_group_id = use_signal(String::new);
    let mut active_ep_group_tid = use_signal(move || item.tmdb_id.unwrap_or(0));
    let mut active_ep_group_seasons = use_signal(Vec::<(i32, String, Vec<CinemaEpisodeItem>)>::new);
    let mut paired_ref_seeded_gen = use_signal(|| 0u64);
    let pb_gen = (state.cinema_playback_gen)();

    // Keep manual borrow dropdown & episode group selection synchronized with active episode/title
    use_effect(use_reactive!(|(pb_gen,)| {
        let _ = pb_gen;
        if let Some(cur) = state.active_playback.peek().as_ref() {
            sub_borrow_ep.set(cur.episode.max(1));
            let cur_tid = cur.tmdb_id.unwrap_or(0);
            if *active_ep_group_tid.peek() != cur_tid {
                active_ep_group_tid.set(cur_tid);
                active_ep_group_id.set(String::new());
                active_ep_group_seasons.set(Vec::new());
            }
        }
    }));

    // Smooth curtain cross-dissolve lifecycle + 9s smart auto-failover to fastest healthy server
    use_effect(use_reactive!(|(frame_ready, pb_gen)| {
        if !frame_ready {
            curtain_dismissed.set(false);
            loading_elapsed_slow.set(false);
            #[cfg(debug_assertions)]
            if crate::preview::requested_preview_screen().is_some() {
                return;
            }
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_secs(9)).await;
                if *state.cinema_playback_gen.peek() != pb_gen
                    || *state.cinema_frame_ready.peek()
                    || *state.cinema_provider_blocked.peek()
                    || *state.cinema_is_paused.peek()
                {
                    return;
                }
                if *auto_failover_gen.peek() == pb_gen {
                    return;
                }
                let cur_prov = *state.active_provider.peek();
                let cur_ping = state
                    .provider_health
                    .peek()
                    .iter()
                    .find(|h| h.provider == cur_prov)
                    .and_then(|h| h.ping_ms)
                    .unwrap_or(9999);
                let best_alt = state
                    .provider_health
                    .peek()
                    .iter()
                    .filter(|h| h.ok && h.provider != cur_prov)
                    .min_by_key(|h| h.ping_ms.unwrap_or(9999))
                    .copied();
                if let Some(alt) = best_alt
                    && alt.ping_ms.unwrap_or(9999) + 80 < cur_ping
                {
                    auto_failover_gen.set(pb_gen);
                    state.active_provider.set(alt.provider);
                    state.cinema_bridge_ready.set(false);
                    state.cinema_frame_ready.set(false);
                    state.cinema_needs_user_play.set(false);
                    state.show_toast(format!(
                        "{} lambat · otomatis pindah ke {} ({}ms)",
                        cur_prov.display_name(),
                        alt.provider.display_name(),
                        alt.ping_ms.unwrap_or(0)
                    ));
                }
            });
        } else {
            let pref_q = state.prefs.peek().preferred_quality.clone();
            let _ = document::eval(&format!(
                "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setQuality', '{}');",
                pref_q
            ));
            spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(420)).await;
                if *state.cinema_frame_ready.peek()
                    && let Ok(mut d) = curtain_dismissed.try_write()
                {
                    *d = true;
                }
            });
        }
    }));

    // Component-owned Parallel Player Hydration + Background Next-Episode Pre-Fetch!
    // Lives inside `CinemaPlayerWorkspaceView` so it is NEVER aborted when `CinemaContinuousPortal` unmounts!
    use_effect(use_reactive!(|(pb_gen,)| {
        #[cfg(debug_assertions)]
        if crate::preview::requested_preview_screen().is_some() {
            return;
        }
        let Some(item_sub) = state.active_playback.peek().clone() else {
            return;
        };
        let tmdb = (state.tmdb)();
        let supa_opt = (state.supabase)();
        let prof_opt = (state.profile)();
        let provider_now = *state.active_provider.peek();
        let prefs_now = state.prefs.peek().clone();
        let pref_lang = prefs_now.auto_subtitle_lang.clone();
        let saved_offset = *state.cinema_sub_offset_sec.peek();
        let target_s = item_sub.season.max(1);

        spawn(async move {
            let still_same = || *state.cinema_playback_gen.peek() == pb_gen;

            // 1. Resolve TMDB ID if item came from legacy IMDb/local progress row
            let mut effective_item = item_sub.clone();
            let mut resolved_tid = item_sub.tmdb_id.filter(|id| *id > 0);
            if resolved_tid.is_none()
                && !item_sub.title.trim().is_empty()
                && let Ok(found) = tmdb.search_multi(&item_sub.title).await
                && let Some(best) = found
                    .iter()
                    .find(|x| {
                        x.media_type == item_sub.media_type
                            && x.title.eq_ignore_ascii_case(item_sub.title.trim())
                    })
                    .or_else(|| found.iter().find(|x| x.media_type == item_sub.media_type))
                    .or_else(|| found.first())
            {
                resolved_tid = Some(best.tmdb_id);
                effective_item.tmdb_id = Some(best.tmdb_id);
                effective_item.media_type = best.media_type;
                if still_same()
                    && let Some(cur) = state.active_playback.write().as_mut()
                {
                    cur.tmdb_id = Some(best.tmdb_id);
                    cur.media_type = best.media_type;
                }
            }

            if !still_same() {
                return;
            }

            // 2. Fire EVERY network call IN PARALLEL via tokio::join!
            //    -> Skip Intro (TheIntroDB v4 + AniSkip) arrives in < 250ms BEFORE intro ends!
            //    -> Season 1 episodes ALWAYS hydrate immediately!
            //    -> Pause PNG Logo, Cast, Directors, Studios & Networks ALWAYS populate!
            let detail_fut = async {
                match resolved_tid {
                    Some(tid) => tmdb
                        .fetch_title_detail(effective_item.media_type, tid)
                        .await
                        .ok(),
                    None => None,
                }
            };
            let season_fut = async {
                if effective_item.media_type != CinemaMediaType::Movie
                    && let Some(tid) = resolved_tid
                {
                    tmdb.fetch_season_episodes(tid, target_s).await.ok()
                } else {
                    None
                }
            };
            let segs_fut = tmdb.fetch_media_segments(&effective_item);
            let supa_fut = async {
                if let Some(ref supa_c) = supa_opt {
                    let ext_id = effective_item.external_id();
                    let (cm_res, dm_res) = tokio::join!(
                        supa_c
                            .load_cinema_comments_for(effective_item.media_type.as_str(), &ext_id),
                        supa_c.load_cinema_danmaku(
                            effective_item.media_type.as_str(),
                            &ext_id,
                            effective_item.season,
                            effective_item.episode
                        ),
                    );
                    if let Some(prof) = prof_opt {
                        let _ = supa_c
                            .upsert_cinema_watch_progress(
                                prof,
                                &effective_item,
                                provider_now.as_str(),
                                effective_item.start_at_seconds,
                                3600.0,
                            )
                            .await;
                        if let Ok(cw) = supa_c.load_cinema_watch_progress(40).await {
                            state.continue_watching.set(cw);
                        }
                    }
                    (cm_res.ok(), dm_res.ok())
                } else {
                    (None, None)
                }
            };

            let (detail_opt, season_eps_opt, segs, (cm_opt, dm_opt)) =
                tokio::join!(detail_fut, season_fut, segs_fut, supa_fut);

            if !still_same() {
                return;
            }

            // Apply Skip Intro / Recap / Credits segments immediately!
            if !segs.is_empty() {
                state.cinema_skip_segments.set(segs);
            }
            if let Some(cm) = cm_opt {
                state.cinema_watch_comments.set(cm);
            }
            if let Some(dm) = dm_opt {
                state.cinema_danmaku_rows.set(dm);
            }

            let mut runtime_hint: Option<i32> = None;
            let mut active_ep_title: Option<String> = None;
            let mut resolved_eps: Vec<CinemaEpisodeItem> = Vec::new();
            let mut resolved_seasons: Vec<i32> = Vec::new();

            if let Some((detail, related)) = detail_opt {
                runtime_hint = detail.runtime_minutes;
                resolved_seasons = detail.seasons.clone();
                if detail.media_type != effective_item.media_type {
                    effective_item.media_type = detail.media_type;
                    if let Some(cur) = state.active_playback.write().as_mut() {
                        cur.media_type = detail.media_type;
                        cur.total_seasons = detail.total_seasons;
                        cur.total_episodes = detail.total_episodes;
                        if cur.imdb_id.is_none() {
                            cur.imdb_id = detail.imdb_id.clone();
                        }
                    }
                } else if effective_item.imdb_id.is_none()
                    && let Some(ref imdb) = detail.imdb_id
                {
                    effective_item.imdb_id = Some(imdb.clone());
                    if let Some(cur) = state.active_playback.write().as_mut() {
                        cur.imdb_id = Some(imdb.clone());
                    }
                }
                if detail.media_type != CinemaMediaType::Movie {
                    resolved_eps = match season_eps_opt {
                        Some(eps) if !eps.is_empty() => eps,
                        _ if !detail.episodes.is_empty()
                            && detail
                                .episodes
                                .first()
                                .is_some_and(|e| e.season_number == target_s) =>
                        {
                            detail.episodes.clone()
                        }
                        _ => {
                            if let Some(tid) = resolved_tid {
                                tmdb.fetch_season_episodes(tid, target_s)
                                    .await
                                    .unwrap_or_else(|_| detail.episodes.clone())
                            } else {
                                detail.episodes.clone()
                            }
                        }
                    };
                    active_ep_title = resolved_eps
                        .iter()
                        .find(|e| {
                            e.season_number == effective_item.season
                                && e.episode_number == effective_item.episode
                        })
                        .map(|e| e.name.clone());
                }
                let col_id_opt = detail.collection_id;
                if still_same() {
                    state.cinema_watch_episodes.set(resolved_eps.clone());
                    state.cinema_watch_episodes_loading.set(false);
                    state.cinema_watch_detail.set(Some(detail));
                    state.cinema_watch_related.set(related);
                }
                if let Some(cid) = col_id_opt {
                    let tmdb_col = tmdb.clone();
                    spawn(async move {
                        if let Ok(parts) = tmdb_col.fetch_collection_parts(cid).await
                            && *state.cinema_playback_gen.peek() == pb_gen
                        {
                            state.cinema_watch_collection.set(parts);
                        }
                    });
                }
            } else {
                if let Some(eps) = season_eps_opt
                    && !eps.is_empty()
                {
                    resolved_eps = eps.clone();
                    state.cinema_watch_episodes.set(eps);
                }
                state.cinema_watch_episodes_loading.set(false);
            }

            if !still_same() {
                return;
            }

            // 3. Episode-Title-Aware OpenSubtitles v3 -> v2 Cascade (scores exact episode match first!)
            let tracks = tmdb
                .fetch_external_subtitles_for_episode(&effective_item, active_ep_title.as_deref())
                .await;
            if !still_same() {
                return;
            }
            let should_auto_enable_ext =
                !provider_now.has_builtin_subtitles() || !prefs_now.prefer_provider_subtitles;
            if should_auto_enable_ext
                && let Some(best) = tracks
                    .iter()
                    .find(|t| t.language_code == pref_lang)
                    .or_else(|| tracks.iter().find(|t| t.language_code == "en"))
                    .or_else(|| tracks.first())
                    .cloned()
            {
                let cues = tmdb.download_subtitle_cues(&best.url).await;
                if still_same() {
                    if saved_offset.abs() < 0.05 {
                        let dur_now = *state.cinema_duration_sec.peek();
                        if let Some(auto_off) =
                            estimate_intro_offset_sec(&cues, dur_now, runtime_hint)
                        {
                            state.cinema_sub_offset_sec.set(auto_off);
                        }
                    }
                    state.selected_sub_id.set(Some(best.id));
                    state.active_sub_cues.set(cues);
                }
            }
            state.external_subs.set(tracks);

            // 4. Silent Background Next-Episode Pre-Fetch for Series / Anime!
            //    Pre-warms skip segments, OpenSubtitles & next-season episode list in memory cache
            //    so transitioning to the next episode is instant with zero waiting!
            if effective_item.media_type != CinemaMediaType::Movie
                && let Some(next_ep) =
                    next_episode_target(&effective_item, &resolved_eps, &resolved_seasons)
            {
                let next_ep_title = resolved_eps
                    .iter()
                    .find(|e| {
                        e.season_number == next_ep.season && e.episode_number == next_ep.episode
                    })
                    .map(|e| e.name.clone());
                let tmdb_bg = tmdb.clone();
                let next_tid = next_ep.tmdb_id;
                let next_season = next_ep.season;
                let cur_season = effective_item.season;
                spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_secs(3)).await;
                    if *state.cinema_playback_gen.peek() != pb_gen {
                        return;
                    }
                    let _ = tokio::join!(
                        tmdb_bg.fetch_media_segments(&next_ep),
                        tmdb_bg.fetch_external_subtitles_for_episode(
                            &next_ep,
                            next_ep_title.as_deref()
                        ),
                        async {
                            if next_season > cur_season
                                && let Some(tid) = next_tid
                            {
                                let _ = tmdb_bg.fetch_season_episodes(tid, next_season).await;
                            }
                        }
                    );
                });
            }
        });
    }));

    // Subtle slow-load helper (shows Play button / quick server switch inside unified curtain after 5.5s)
    use_effect(use_reactive!(|(pb_gen, provider)| {
        let _ = (pb_gen, provider);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(5500)).await;
            if !*state.cinema_frame_ready.peek()
                && let Ok(mut sl) = loading_elapsed_slow.try_write()
            {
                *sl = true;
            }
        });
    }));

    // Weapon #3: Couple Binge Check-In ("Masih lanjut nonton berdua?") on 3rd consecutive auto-played episode
    use_effect(move || {
        let ready_now = (state.cinema_bridge_ready)();
        let binge_cnt = (state.cinema_consecutive_binge_eps)();
        if ready_now && binge_cnt >= 3 && !binge_checkin_fired() {
            binge_checkin_fired.set(true);
            binge_checkin_open.set(true);
            state.set_cinema_paused(true);
        }
    });
    let is_buffering = (state.cinema_buffering)();
    let vol = (state.cinema_volume)();
    let muted = (state.cinema_muted)();
    let rate = (state.cinema_playback_rate)();
    let fit_cover = (state.cinema_fit_cover)();
    let danmaku_on = (state.cinema_danmaku_enabled)();
    let danmaku_rows = (state.cinema_danmaku_rows)();
    let provider_health = (state.provider_health)();
    let watch_detail = (state.cinema_watch_detail)();
    let watch_episodes = (state.cinema_watch_episodes)();
    let watch_episodes_loading = (state.cinema_watch_episodes_loading)();
    let watch_season = (state.cinema_watch_season)();
    let watch_related = (state.cinema_watch_related)();
    let watch_comments = (state.cinema_watch_comments)();
    let floating_reactions = (state.cinema_floating_reactions)();
    let my_list = (state.my_list)();
    let is_together = (state.watch_together_session_id)().is_some();

    let any_popover = show_settings_menu() || show_sub_menu();
    let hud_shown = hud_visible() || is_paused || any_popover || fs_compose_open();

    // Sync HUD visibility to subframe so provider subtitles glide smoothly above scrubber
    use_effect(move || {
        let up = hud_visible()
            || (state.cinema_is_paused)()
            || show_settings_menu()
            || show_sub_menu()
            || fs_compose_open();
        state.cinema_notify_hud_visible(up);
    });

    // Keep iframe external-sub visual gate & Netflix subtitle style live-synced
    use_effect(move || {
        let has_ext = (state.selected_sub_id)().is_some();
        let ready = (state.cinema_bridge_ready)();
        let sub_app = (state.prefs)().subtitle_appearance;
        if ready {
            state.cinema_sync_subtitle_style(&sub_app);
            state.cinema_set_auto_sync_mode(false, has_ext);
        }
    });

    let mut close_all_menus = move || {
        show_settings_menu.set(false);
        show_sub_menu.set(false);
        show_react_tray.set(false);
    };

    let mut wake_hud = move || {
        hud_visible.set(true);
        let tok = hud_token().wrapping_add(1);
        hud_token.set(tok);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(2600)).await;
            let still_same = hud_token.try_read().is_ok_and(|g| *g == tok);
            let menu_open = show_settings_menu.try_read().is_ok_and(|g| *g)
                || show_sub_menu.try_read().is_ok_and(|g| *g)
                || fs_compose_open.try_read().is_ok_and(|g| *g);
            if still_same
                && !*state.cinema_is_paused.peek()
                && !menu_open
                && let Ok(mut vis) = hud_visible.try_write()
            {
                *vis = false;
            }
        });
    };

    let mut fire_center_burst = move |now_playing: bool| {
        center_burst_playing.set(now_playing);
        let tok = center_burst_tok().wrapping_add(1);
        center_burst_tok.set(tok);
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(560)).await;
            if center_burst_tok.try_read().is_ok_and(|g| *g == tok)
                && let Ok(mut cur) = center_burst_tok.try_write()
            {
                *cur = 0;
            }
        });
    };

    let mut fire_seek_back = move || {
        state.cinema_seek_delta(-10.0);
        show_netflix_pause.set(false);
        let st = spin_back_tok().wrapping_add(1);
        spin_back_tok.set(st);
        let rt = ripple_left_tok().wrapping_add(1);
        ripple_left_tok.set(rt);
        wake_hud();

        // Apple TV+ Smart Rewind Auto-Subtitles: if subtitles are currently OFF when rewinding -10s,
        // temporarily show Indonesian subtitles for 12s so missed dialogue is immediately readable!
        let ext_off = state.selected_sub_id.peek().is_none();
        let native_off = !state.cinema_native_subs.peek().iter().any(|s| s.showing);
        if ext_off && native_off {
            let native_pick = {
                let list = state.cinema_native_subs.peek();
                list.iter()
                    .find(|s| {
                        s.lang.eq_ignore_ascii_case("id")
                            || s.label.to_ascii_lowercase().contains("indones")
                    })
                    .or_else(|| list.first())
                    .cloned()
            };
            let ext_pick = if native_pick.is_none() {
                let list = state.external_subs.peek();
                list.iter()
                    .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                    .or_else(|| list.first())
                    .cloned()
            } else {
                None
            };
            if let Some(ns) = native_pick {
                let tok = smart_rewind_sub_tok().wrapping_add(1);
                smart_rewind_sub_tok.set(tok);
                state.cinema_select_native_sub(ns.index, &ns.label);
                state.show_toast("Subtitle otomatis 12 dtk (Smart Rewind)");
                spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_secs(12)).await;
                    if smart_rewind_sub_tok.try_read().is_ok_and(|g| *g == tok) {
                        state.cinema_select_native_sub(-1, "Off");
                    }
                });
            } else if let Some(ext) = ext_pick {
                let tok = smart_rewind_sub_tok().wrapping_add(1);
                smart_rewind_sub_tok.set(tok);
                let tmdb = (state.tmdb)();
                let ext_id = ext.id.clone();
                let ext_url = ext.url.clone();
                state.show_toast("Subtitle otomatis 12 dtk (Smart Rewind)");
                spawn(async move {
                    let parsed = tmdb.download_subtitle_cues(&ext_url).await;
                    if smart_rewind_sub_tok.try_read().is_ok_and(|g| *g == tok)
                        && !parsed.is_empty()
                    {
                        state.selected_sub_id.set(Some(ext_id.clone()));
                        state.active_sub_cues.set(parsed);
                        tokio::time::sleep(std::time::Duration::from_secs(12)).await;
                        if smart_rewind_sub_tok.try_read().is_ok_and(|g| *g == tok)
                            && state.selected_sub_id.peek().as_deref() == Some(ext_id.as_str())
                        {
                            state.selected_sub_id.set(None);
                            state.active_sub_cues.set(Vec::new());
                        }
                    }
                });
            }
        }

        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(620)).await;
            if ripple_left_tok.try_read().is_ok_and(|g| *g == rt)
                && let Ok(mut cur) = ripple_left_tok.try_write()
            {
                *cur = 0;
            }
        });
    };

    let mut fire_seek_fwd = move || {
        state.cinema_seek_delta(10.0);
        show_netflix_pause.set(false);
        let st = spin_fwd_tok().wrapping_add(1);
        spin_fwd_tok.set(st);
        let rt = ripple_right_tok().wrapping_add(1);
        ripple_right_tok.set(rt);
        wake_hud();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(620)).await;
            if ripple_right_tok.try_read().is_ok_and(|g| *g == rt)
                && let Ok(mut cur) = ripple_right_tok.try_write()
            {
                *cur = 0;
            }
        });
    };

    let mut toggle_play_with_fx = move || {
        let next_paused = !*state.cinema_is_paused.peek();
        state.set_cinema_paused(next_paused);
        if !next_paused && let Ok(mut nf) = show_netflix_pause.try_write() {
            *nf = false;
        }
        fire_center_burst(!next_paused);
        wake_hud();
    };

    // Component-scoped telemetry future (auto-cancelled immediately by Dioxus on unmount/PiP/tab-switch,
    // eliminating dropped-signal panics AND reading the live active episode when saving progress!)
    use_future(move || async move {
        #[cfg(debug_assertions)]
        if crate::preview::requested_preview_screen().is_some() {
            return;
        }
        let mut ticks: u32 = 0;
        loop {
            let sleep_ms = if *state.cinema_is_paused.peek() {
                600
            } else {
                240
            };
            tokio::time::sleep(std::time::Duration::from_millis(sleep_ms)).await;
            if state.active_playback.peek().is_none() || *state.cinema_pip_mode.peek() {
                break;
            }
            let mut eval = document::eval(
                "dioxus.send(window.__saveroReadCinemaPos ? window.__saveroReadCinemaPos() : '{}');",
            );
            if let Ok(raw) = eval.recv::<String>().await
                && let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw)
            {
                let t = v.get("t").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let d = v.get("d").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let buffered = v.get("buffered").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let paused_for_sec = v.get("pSec").and_then(|x| x.as_f64()).unwrap_or(0.0);
                let buf = v.get("buf").and_then(|x| x.as_bool()).unwrap_or(false);
                let prov_sub = v.get("provSub").and_then(|x| x.as_bool()).unwrap_or(false);
                let raw_paused = v.get("paused").and_then(|x| x.as_bool()).unwrap_or(false);
                let bridge = v.get("bridge").and_then(|x| x.as_bool()).unwrap_or(false);
                let frame_r = v
                    .get("frameReady")
                    .and_then(|x| x.as_bool())
                    .unwrap_or(false);
                let needs_p = v
                    .get("needsPlay")
                    .and_then(|x| x.as_bool())
                    .unwrap_or(false);
                let blocked = v.get("blocked").and_then(|x| x.as_bool()).unwrap_or(false);
                let v_vol = v.get("vol").and_then(|x| x.as_f64()).unwrap_or(1.0);
                let v_muted = v.get("muted").and_then(|x| x.as_bool()).unwrap_or(false);
                let v_rate = v.get("rate").and_then(|x| x.as_f64()).unwrap_or(1.0);
                let v_fit = v.get("fit").and_then(|x| x.as_bool()).unwrap_or(false);

                if let Some(os_fs) = v.get("osFs").and_then(|x| x.as_bool())
                    && os_fs != (state.cinema_fullscreen)()
                {
                    state.cinema_fullscreen.set(os_fs);
                }

                if blocked != (state.cinema_provider_blocked)() {
                    state.cinema_provider_blocked.set(blocked);
                }
                if bridge != (state.cinema_bridge_ready)() {
                    state.cinema_bridge_ready.set(bridge);
                }
                if frame_r && !(state.cinema_frame_ready)() {
                    state.cinema_frame_ready.set(true);
                }
                if needs_p != (state.cinema_needs_user_play)() {
                    state.cinema_needs_user_play.set(needs_p);
                }
                // Seamless server-switch resume: restore exact timestamp behind curtain once new server is ready!
                let pending_resume = *state.cinema_prev_pos_before_switch.peek();
                if bridge && let Some(resume_pos) = pending_resume {
                    state.cinema_prev_pos_before_switch.set(None);
                    if resume_pos > 2.0 {
                        state.cinema_seek(resume_pos);
                    }
                }
                if t > 0.0 && (t - (state.cinema_current_sec)()).abs() >= 0.22 {
                    state.cinema_current_sec.set(t);
                }
                if d > 60.0 && (d - (state.cinema_duration_sec)()).abs() >= 0.5 {
                    state.cinema_duration_sec.set(d);
                }
                if buffered > 0.0 && (buffered - (state.cinema_buffered_sec)()).abs() >= 0.8 {
                    state.cinema_buffered_sec.set(buffered);
                }
                if bridge {
                    if raw_paused != (state.cinema_is_paused)() {
                        state.cinema_is_paused.set(raw_paused);
                    }
                    if (v_vol - (state.cinema_volume)()).abs() > 0.02 {
                        state.cinema_volume.set(v_vol);
                    }
                    if v_muted != (state.cinema_muted)() {
                        state.cinema_muted.set(v_muted);
                    }
                    if (v_rate - (state.cinema_playback_rate)()).abs() > 0.02 {
                        state.cinema_playback_rate.set(v_rate);
                    }
                    if v_fit != (state.cinema_fit_cover)() {
                        state.cinema_fit_cover.set(v_fit);
                    }
                    if let Some(arr) = v.get("subs").and_then(|x| x.as_array()) {
                        let mut parsed_subs: Vec<NativeSubtitleTrack> = arr
                            .iter()
                            .filter_map(|item| {
                                Some(NativeSubtitleTrack {
                                    index: item.get("index")?.as_i64()? as i32,
                                    label: item.get("label")?.as_str()?.to_owned(),
                                    lang: item
                                        .get("lang")
                                        .and_then(|s| s.as_str())
                                        .unwrap_or("")
                                        .to_owned(),
                                    showing: item
                                        .get("showing")
                                        .and_then(|b| b.as_bool())
                                        .unwrap_or(false),
                                })
                            })
                            .collect();
                        // Pin Indonesian (#1), English (#2), Malay (#3) & active track to the very top!
                        parsed_subs.sort_by_key(|tr| {
                            let l = tr.label.to_ascii_lowercase();
                            let c = tr.lang.to_ascii_lowercase();
                            let prio = if c == "id" || c == "ind" || l.contains("indones") {
                                0
                            } else if c == "en" || c == "eng" || l.starts_with("english") {
                                1
                            } else if c == "ms" || l.contains("malay") {
                                2
                            } else if tr.showing {
                                3
                            } else {
                                4
                            };
                            (prio, l)
                        });
                        if parsed_subs != (state.cinema_native_subs)() {
                            state.cinema_native_subs.set(parsed_subs.clone());
                        }
                        // Smart Auto-Fallback: if provider loaded tracks (>0) with NO Indonesian track
                        // and no external track selected yet, auto-enable Indonesian from OpenSubtitles!
                        let has_provider_indo = parsed_subs.iter().any(|tr| {
                            let l = tr.label.to_ascii_lowercase();
                            let c = tr.lang.to_ascii_lowercase();
                            c == "id" || c == "ind" || l.contains("indones")
                        });
                        if !parsed_subs.is_empty()
                            && !has_provider_indo
                            && (state.selected_sub_id)().is_none()
                            && let Some(ext_indo) = (state.external_subs)()
                                .into_iter()
                                .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                        {
                            let tmdb = (state.tmdb)();
                            let tid = ext_indo.id;
                            let turl = ext_indo.url;
                            state.selected_sub_id.set(Some(tid));
                            state.cinema_auto_sync_locked.set(false);
                            state
                                .cinema_auto_sync_status
                                .set("Menganalisis dialog otomatis...".to_owned());
                            spawn(async move {
                                let parsed = tmdb.download_subtitle_cues(&turl).await;
                                state.active_sub_cues.set(parsed);
                            });
                        }
                    }

                    if let Some(aud_arr) = v.get("audioTracks").and_then(|x| x.as_array()) {
                        let parsed_aud: Vec<NativeAudioTrack> = aud_arr
                            .iter()
                            .filter_map(|tr| {
                                Some(NativeAudioTrack {
                                    id: tr.get("id")?.as_str()?.to_owned(),
                                    label: tr.get("label")?.as_str()?.to_owned(),
                                    lang: tr
                                        .get("lang")
                                        .and_then(|s| s.as_str())
                                        .unwrap_or("")
                                        .to_owned(),
                                    active: tr
                                        .get("active")
                                        .and_then(|b| b.as_bool())
                                        .unwrap_or(false),
                                    kind: tr
                                        .get("kind")
                                        .and_then(|s| s.as_str())
                                        .unwrap_or("audio")
                                        .to_owned(),
                                })
                            })
                            .collect();
                        if !parsed_aud.is_empty() && parsed_aud != (state.cinema_audio_tracks)() {
                            state.cinema_audio_tracks.set(parsed_aud);
                        }
                    }

                    // Capture HLS master/media `.m3u8` URL for silent Tier A background audio extraction
                    if let Some(chls) = v.get("capturedHls").and_then(|x| x.as_object())
                        && let Some(hls_url) = chls.get("url").and_then(|x| x.as_str())
                        && !hls_url.is_empty()
                    {
                        let body = chls
                            .get("body")
                            .and_then(|x| x.as_str())
                            .filter(|s| !s.is_empty())
                            .map(ToOwned::to_owned);
                        let next_src = HlsSyncSource {
                            url: hls_url.to_owned(),
                            origin: chls
                                .get("origin")
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_owned(),
                            referer: chls
                                .get("referer")
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_owned(),
                            body,
                        };
                        let should_update = match (state.cinema_hls_source)() {
                            None => true,
                            Some(prev) => {
                                prev.url != next_src.url && !prev.url.contains("master.m3u8")
                            }
                        };
                        if should_update {
                            state.cinema_hls_source.set(Some(next_src));
                            state.cinema_hls_playlist_cache.set(None);
                            state.cinema_hls_failed.set(false);
                        }
                    }

                    // =================================================================
                    // 100% Automatic Hybrid AI Subtitle Sync Pipeline:
                    // Layer 1 (0ms, Free): Passive VTT interceptor + full-track `alass`
                    //         alignment (intro shift + 23.976/24/25fps drift detection).
                    // Layer 2 Tier A (~2.5s, Buffering-Proof): Silent background HLS
                    //         audio-only extraction (~95KB `.m4a` at densest dialogue
                    //         anchor) -> Groq Whisper word-level alignment.
                    // Layer 2 Tier B (Fallback): Smart dialogue-window 6.5s Opus clip
                    //         only if stream is encrypted/non-HLS.
                    // =================================================================
                    if let Some(csub) = v.get("capturedSub").and_then(|x| x.as_object())
                        && let Some(raw_text) = csub.get("text").and_then(|x| x.as_str())
                    {
                        let parsed_vtt = parse_subtitles(raw_text);
                        if parsed_vtt.len() >= 10 {
                            let vtt_url = csub
                                .get("url")
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_owned();
                            state.cinema_captured_vtt_cues.set(parsed_vtt.clone());
                            state.cinema_captured_vtt_url.set(Some(vtt_url));

                            let sel_now = (state.selected_sub_id)();
                            if sel_now.is_none()
                                && (state.cinema_auto_sync_locked)()
                                && (state.cinema_sub_offset_sec)().abs() >= 0.35
                            {
                                // Replay of a film whose native provider VTT had a cached offset:
                                // seamlessly apply our synced Netflix overlay with 0 API calls!
                                state.active_sub_cues.set(parsed_vtt);
                                state
                                    .selected_sub_id
                                    .set(Some("__ai_synced_native__".to_owned()));
                            } else if sel_now
                                .as_deref()
                                .is_some_and(|s| s != "__ai_synced_native__")
                                && !(state.cinema_auto_sync_locked)()
                            {
                                // Layer 1 instant alignment of OpenSubtitles against full VTT
                                let ext_cues = (state.active_sub_cues)();
                                if let Some(alass_res) =
                                    auto_sync_full_timelines(&ext_cues, &parsed_vtt)
                                {
                                    state.cinema_sub_offset_sec.set(alass_res.offset_sec);
                                    state.cinema_sub_scale.set(alass_res.scale);
                                    state.cinema_auto_sync_status.set(format!(
                                        "Verifikasi audio ({:+.2}s)...",
                                        alass_res.offset_sec
                                    ));
                                }
                            }
                        }
                    }

                    let now_ms = chrono::Utc::now().timestamp_millis();

                    if let Some(aerr) = v.get("audioClipError").and_then(|x| x.as_object()) {
                        let err_seq = aerr.get("seq").and_then(|x| x.as_u64()).unwrap_or(0) as u32;
                        if err_seq == 0 || err_seq == (state.cinema_ai_sync_seq)() {
                            state.cinema_ai_sync_busy.set(false);
                            let reason = aerr
                                .get("reason")
                                .and_then(|x| x.as_str())
                                .unwrap_or("unknown");
                            match reason {
                                "muted" => {
                                    state
                                        .cinema_auto_sync_status
                                        .set("Nyalakan suara untuk sinkronisasi".to_owned());
                                    state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 5000);
                                }
                                "paused" | "seeked_or_paused" => {
                                    state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 3000);
                                }
                                _ => {
                                    let next_att =
                                        (state.cinema_ai_sync_attempts)().saturating_add(1);
                                    state.cinema_ai_sync_attempts.set(next_att);
                                    state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 10_000);
                                    if next_att >= 4 {
                                        state
                                            .cinema_auto_sync_status
                                            .set("Sinkron audio tidak tersedia".to_owned());
                                    }
                                }
                            }
                        }
                    }

                    if let Some(aclip) = v.get("audioClip").and_then(|x| x.as_object())
                        && let Some(b64) = aclip.get("base64").and_then(|x| x.as_str())
                    {
                        let clip_seq =
                            aclip.get("seq").and_then(|x| x.as_u64()).unwrap_or(0) as u32;
                        if clip_seq == (state.cinema_ai_sync_seq)()
                            && let Some(supa_ai) = (state.supabase)()
                        {
                            let mime = aclip
                                .get("mime")
                                .and_then(|x| x.as_str())
                                .unwrap_or("audio/webm")
                                .to_owned();
                            let clip_start = aclip
                                .get("clipStartSec")
                                .and_then(|x| x.as_f64())
                                .unwrap_or(t);
                            let clip_dur = aclip
                                .get("clipDurationSec")
                                .and_then(|x| x.as_f64())
                                .unwrap_or(10.5);
                            let sel_snapshot = (state.selected_sub_id)();
                            let target_cues = if sel_snapshot.is_some() {
                                (state.active_sub_cues)()
                            } else {
                                (state.cinema_captured_vtt_cues)()
                            };
                            let cur_scale = (state.cinema_sub_scale)();
                            let center = clip_start * cur_scale + (state.cinema_sub_offset_sec)();
                            let candidates =
                                build_candidate_cues_window(&target_cues, center, 72.0, 95);
                            let b64_owned = b64.to_owned();

                            if candidates.is_empty() {
                                state.cinema_ai_sync_busy.set(false);
                                let next_att = (state.cinema_ai_sync_attempts)().saturating_add(1);
                                state.cinema_ai_sync_attempts.set(next_att);
                                state.cinema_ai_sync_cooldown_until_ms.set(now_ms + 7000);
                                state
                                    .cinema_auto_sync_status
                                    .set("Menunggu dialog...".to_owned());
                            } else {
                                state.cinema_ai_sync_pct.set(68);
                                state
                                    .cinema_auto_sync_status
                                    .set("Mencocokkan dialog...".to_owned());
                                spawn(async move {
                                    let res = supa_ai
                                        .sync_subtitle_with_audio(
                                            &b64_owned,
                                            &mime,
                                            clip_start,
                                            clip_dur,
                                            &candidates,
                                        )
                                        .await;
                                    if (state.cinema_ai_sync_seq)() != clip_seq {
                                        return;
                                    }
                                    match res {
                                        Ok(resp)
                                            if resp.status.as_deref() == Some("locked")
                                                && let Some(raw_off) = resp.offset_sec =>
                                        {
                                            state.cinema_ai_sync_busy.set(false);
                                            apply_locked_ai_sync(
                                                state, raw_off, clip_start, cur_scale,
                                            );
                                        }
                                        Ok(resp) => {
                                            let tr_text = resp
                                                .transcript
                                                .as_deref()
                                                .unwrap_or("")
                                                .trim()
                                                .to_owned();
                                            let tr_words = tr_text.split_whitespace().count();
                                            if tr_words >= 5 {
                                                state
                                                    .cinema_ai_sync_transcript
                                                    .set(tr_text.clone());
                                                let overlap = transcript_cue_overlap_score(
                                                    &tr_text,
                                                    &target_cues,
                                                    center,
                                                    210.0,
                                                );
                                                if overlap < 0.12
                                                    && resp.status.as_deref() == Some("no_match")
                                                {
                                                    let tmdb_c = (state.tmdb)();
                                                    let resolved =
                                                        auto_resolve_cross_episode_subtitle(
                                                            state,
                                                            supa_ai.clone(),
                                                            tmdb_c,
                                                            clip_seq,
                                                            b64_owned.clone(),
                                                            mime.clone(),
                                                            clip_start,
                                                            clip_dur,
                                                            cur_scale,
                                                            tr_text,
                                                        )
                                                        .await;
                                                    if resolved {
                                                        return;
                                                    }
                                                    state.cinema_ai_sync_busy.set(false);
                                                    state.cinema_ai_sync_mismatch.set(true);
                                                    state.cinema_ai_sync_pct.set(0);
                                                    state.cinema_auto_sync_status.set(
                                                        "Subtitle beda episode · Klik untuk perbaiki"
                                                            .to_owned(),
                                                    );
                                                    state.cinema_ai_sync_attempts.set(4);
                                                    return;
                                                }
                                            }
                                            state.cinema_ai_sync_busy.set(false);
                                            let next_att =
                                                (state.cinema_ai_sync_attempts)().saturating_add(1);
                                            state.cinema_ai_sync_attempts.set(next_att);
                                            let cd = chrono::Utc::now().timestamp_millis() + 7000;
                                            state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                            if next_att < 4 {
                                                state.cinema_ai_sync_pct.set(28 + next_att * 12);
                                                state
                                                    .cinema_auto_sync_status
                                                    .set("Menunggu dialog...".to_owned());
                                            } else {
                                                state.cinema_ai_sync_pct.set(0);
                                                state
                                                    .cinema_auto_sync_status
                                                    .set("Tekan Sinkronkan saat dialog".to_owned());
                                            }
                                        }
                                        Err(_) => {
                                            state.cinema_ai_sync_busy.set(false);
                                            let next_att =
                                                (state.cinema_ai_sync_attempts)().saturating_add(1);
                                            state.cinema_ai_sync_attempts.set(next_att);
                                            let cd = chrono::Utc::now().timestamp_millis() + 12_000;
                                            state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                            state
                                                .cinema_auto_sync_status
                                                .set("Menunggu dialog...".to_owned());
                                        }
                                    }
                                });
                            }
                        }
                    }

                    // Paired-22m Cartoon Auto-Wake (e.g. Gumball / SpongeBob / Adventure Time):
                    // If stream duration is ~22-24m (> 1050s) while TMDB single-segment runtime <= 15m,
                    // and provider native VTT hasn't been captured yet, seed OpenSubtitles reference cues
                    // once so Layer 2 Whisper immediately verifies whether provider subtitle is from the wrong episode!
                    let cur_pb_gen = *state.cinema_playback_gen.peek();
                    let paired_seed_track = {
                        let ext_guard = state.external_subs.peek();
                        ext_guard
                            .iter()
                            .find(|tr| tr.language_code.eq_ignore_ascii_case("id"))
                            .or_else(|| ext_guard.first())
                            .cloned()
                    };
                    if (state.selected_sub_id)().is_none()
                        && (state.cinema_captured_vtt_cues)().is_empty()
                        && !(state.cinema_auto_sync_locked)()
                        && paired_ref_seeded_gen
                            .try_read()
                            .is_ok_and(|g| *g != cur_pb_gen)
                        && d > 1050.0
                        && t > 1.5
                        && state
                            .cinema_watch_detail
                            .peek()
                            .as_ref()
                            .and_then(|wd| wd.runtime_minutes)
                            .is_some_and(|rt| rt <= 15)
                        && let Some(ref_tr) = paired_seed_track
                    {
                        if let Ok(mut g) = paired_ref_seeded_gen.try_write() {
                            *g = cur_pb_gen;
                        }
                        let tmdb_seed = (state.tmdb)();
                        spawn(async move {
                            let parsed = tmdb_seed.download_subtitle_cues(&ref_tr.url).await;
                            if *state.cinema_playback_gen.peek() == cur_pb_gen
                                && (state.cinema_captured_vtt_cues)().is_empty()
                                && !parsed.is_empty()
                            {
                                state.cinema_captured_vtt_cues.set(parsed);
                            }
                        });
                    }

                    // Automatic Layer 2 Audio Sync Trigger (runs once per film, caches forever)
                    let sel_now = (state.selected_sub_id)();
                    let target_cues = if sel_now.is_some() {
                        (state.active_sub_cues)()
                    } else if (state.cinema_native_subs)().iter().any(|s| s.showing) {
                        (state.cinema_captured_vtt_cues)()
                    } else {
                        Vec::new()
                    };

                    if !target_cues.is_empty()
                        && !(state.cinema_auto_sync_locked)()
                        && !(state.cinema_ai_sync_busy)()
                        && now_ms >= (state.cinema_ai_sync_cooldown_until_ms)()
                        && let Some(supa_ai) = (state.supabase)()
                    {
                        let hls_src_opt = (state.cinema_hls_source)();
                        let hls_failed = (state.cinema_hls_failed)();
                        let attempts = (state.cinema_ai_sync_attempts)();

                        // TIER A: Silent Background HLS Audio Extraction (~2.5s total,
                        // 0s realtime wait, works even while paused/muted/in studio intro!)
                        if let Some(hls_src) = hls_src_opt
                            && !hls_failed
                            && attempts < 3
                        {
                            let seq = (state.cinema_ai_sync_seq)().wrapping_add(1).max(1);
                            state.cinema_ai_sync_seq.set(seq);
                            state.cinema_ai_sync_busy.set(true);
                            state.cinema_ai_sync_pct.set((18 + attempts * 16).min(55));
                            state
                                .cinema_auto_sync_status
                                .set("Mengekstrak audio...".to_owned());

                            let cached_pl = (state.cinema_hls_playlist_cache)();
                            let dur_hint = (state.cinema_duration_sec)();
                            let cur_scale = (state.cinema_sub_scale)();
                            let cur_off = (state.cinema_sub_offset_sec)();
                            let anchors = pick_dialogue_anchors(&target_cues, dur_hint, 3);
                            let anchor_sec = anchors
                                .get(usize::from(attempts))
                                .or_else(|| anchors.first())
                                .copied()
                                .unwrap_or(60.0);

                            spawn(async move {
                                match extract_hls_background_audio(
                                    &hls_src, cached_pl, anchor_sec, 12.0,
                                )
                                .await
                                {
                                    Ok(ext) => {
                                        if (state.cinema_ai_sync_seq)() != seq {
                                            return;
                                        }
                                        state
                                            .cinema_hls_playlist_cache
                                            .set(Some(ext.media_playlist));
                                        let center = ext.clip_start_sec * cur_scale + cur_off;
                                        let candidates = build_candidate_cues_window(
                                            &target_cues,
                                            center,
                                            75.0,
                                            110,
                                        );
                                        if candidates.is_empty() {
                                            state.cinema_ai_sync_busy.set(false);
                                            state
                                                .cinema_ai_sync_attempts
                                                .set(attempts.saturating_add(1));
                                            state
                                                .cinema_ai_sync_cooldown_until_ms
                                                .set(chrono::Utc::now().timestamp_millis() + 400);
                                            return;
                                        }
                                        state.cinema_ai_sync_pct.set((64 + attempts * 10).min(88));
                                        state
                                            .cinema_auto_sync_status
                                            .set("Mencocokkan dialog...".to_owned());
                                        let res = supa_ai
                                            .sync_subtitle_with_audio(
                                                &ext.base64,
                                                &ext.mime,
                                                ext.clip_start_sec,
                                                ext.clip_duration_sec,
                                                &candidates,
                                            )
                                            .await;
                                        if (state.cinema_ai_sync_seq)() != seq {
                                            return;
                                        }
                                        match res {
                                            Ok(resp)
                                                if resp.status.as_deref() == Some("locked")
                                                    && let Some(raw_off) = resp.offset_sec =>
                                            {
                                                state.cinema_ai_sync_busy.set(false);
                                                apply_locked_ai_sync(
                                                    state,
                                                    raw_off,
                                                    ext.clip_start_sec,
                                                    cur_scale,
                                                );
                                            }
                                            Ok(resp) => {
                                                let tr_text = resp
                                                    .transcript
                                                    .as_deref()
                                                    .unwrap_or("")
                                                    .trim()
                                                    .to_owned();
                                                if tr_text.split_whitespace().count() >= 5 {
                                                    state
                                                        .cinema_ai_sync_transcript
                                                        .set(tr_text.clone());
                                                    let overlap = transcript_cue_overlap_score(
                                                        &tr_text,
                                                        &target_cues,
                                                        center,
                                                        210.0,
                                                    );
                                                    if overlap < 0.12
                                                        && resp.status.as_deref()
                                                            == Some("no_match")
                                                    {
                                                        let tmdb_c = (state.tmdb)();
                                                        let resolved =
                                                            auto_resolve_cross_episode_subtitle(
                                                                state,
                                                                supa_ai.clone(),
                                                                tmdb_c,
                                                                seq,
                                                                ext.base64.clone(),
                                                                ext.mime.clone(),
                                                                ext.clip_start_sec,
                                                                ext.clip_duration_sec,
                                                                cur_scale,
                                                                tr_text,
                                                            )
                                                            .await;
                                                        if resolved {
                                                            return;
                                                        }
                                                        state.cinema_ai_sync_busy.set(false);
                                                        state.cinema_ai_sync_mismatch.set(true);
                                                        state.cinema_ai_sync_pct.set(0);
                                                        state.cinema_auto_sync_status.set(
                                                            "Subtitle beda episode · Klik untuk perbaiki"
                                                                .to_owned(),
                                                        );
                                                        state.cinema_hls_failed.set(true);
                                                        state.cinema_ai_sync_attempts.set(4);
                                                        return;
                                                    }
                                                }
                                                state.cinema_ai_sync_busy.set(false);
                                                let next_att = attempts.saturating_add(1);
                                                state.cinema_ai_sync_attempts.set(next_att);
                                                let cd =
                                                    chrono::Utc::now().timestamp_millis() + 300;
                                                state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                                if next_att >= 3 {
                                                    // All 3 HLS anchors had no clear match -> fall back to Tier B
                                                    state.cinema_hls_failed.set(true);
                                                    state.cinema_ai_sync_attempts.set(0);
                                                    state.cinema_ai_sync_pct.set(32);
                                                    state
                                                        .cinema_auto_sync_status
                                                        .set("Menunggu dialog...".to_owned());
                                                }
                                            }
                                            Err(_) => {
                                                state.cinema_ai_sync_busy.set(false);
                                                let next_att = attempts.saturating_add(1);
                                                state.cinema_ai_sync_attempts.set(next_att);
                                                let cd =
                                                    chrono::Utc::now().timestamp_millis() + 4000;
                                                state.cinema_ai_sync_cooldown_until_ms.set(cd);
                                            }
                                        }
                                    }
                                    Err(_) => {
                                        if (state.cinema_ai_sync_seq)() != seq {
                                            return;
                                        }
                                        // Encrypted or unreachable HLS -> silently hand off to Tier B!
                                        state.cinema_ai_sync_busy.set(false);
                                        state.cinema_hls_failed.set(true);
                                        state.cinema_ai_sync_attempts.set(0);
                                        state
                                            .cinema_ai_sync_cooldown_until_ms
                                            .set(chrono::Utc::now().timestamp_millis() + 1000);
                                    }
                                }
                            });
                        } else if (hls_failed || ticks >= 22)
                            && !raw_paused
                            && !v_muted
                            && v_vol > 0.01
                            && t > 2.5
                            && attempts < 4
                            && is_near_dialogue_cue(&target_cues, t, 25.0)
                        {
                            // TIER B: Smart Dialogue-Window 6.5s live Opus capture fallback
                            state.cinema_ai_sync_pct.set((26 + attempts * 14).min(72));
                            state
                                .cinema_auto_sync_status
                                .set("Mendengarkan dialog...".to_owned());
                            state.cinema_request_audio_clip(6500);
                        }
                    }
                } else if !raw_paused && t > 0.5 && (state.cinema_is_paused)() {
                    state.cinema_is_paused.set(false);
                }

                // Cinematic Netflix Pause Screen appears calmly only after >= 2.6s real pause (never on startup!)
                if bridge {
                    let compose_open = fs_compose_open.try_read().is_ok_and(|g| *g);
                    let should_nf_pause =
                        raw_paused && t > 2.0 && paused_for_sec >= 2.6 && !compose_open;
                    if show_netflix_pause
                        .try_read()
                        .is_ok_and(|g| *g != should_nf_pause)
                        && let Ok(mut nf) = show_netflix_pause.try_write()
                    {
                        *nf = should_nf_pause;
                    }
                }

                if buf != (state.cinema_buffering)() {
                    state.cinema_buffering.set(buf);
                }
                if prov_sub && !(state.cinema_provider_has_sub)() {
                    state.cinema_provider_has_sub.set(true);
                }
                ticks = ticks.wrapping_add(1);
                if t > 1.0
                    && ticks.is_multiple_of(54)
                    && let (Some(supa), Some(me), Some(live_item)) = (
                        (state.supabase)(),
                        (state.profile)(),
                        state.active_playback.peek().clone(),
                    )
                {
                    let prov = (state.active_provider)().as_str().to_owned();
                    let _ = supa
                        .upsert_cinema_watch_progress(me, &live_item, &prov, t, d.max(60.0))
                        .await;
                }
            }
        }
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

    let eff_vol = if muted { 0.0 } else { vol };
    let vol_pct = if eff_vol.is_finite() {
        (eff_vol * 100.0).clamp(0.0, 100.0)
    } else {
        100.0
    };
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

    let grp_seasons_snap = active_ep_group_seasons();
    let seasons_list: Vec<i32> = if !grp_seasons_snap.is_empty() {
        grp_seasons_snap.iter().map(|(sn, _, _)| *sn).collect()
    } else {
        watch_detail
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
            })
    };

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
    let pause_logo = watch_detail
        .as_ref()
        .and_then(|d| d.logo_url.clone())
        .or_else(|| {
            item.tmdb_id.and_then(|tid| {
                state
                    .card_artworks
                    .read()
                    .get(&(item.media_type, tid))
                    .and_then(|a| a.logo_url.clone())
            })
        });

    let item_for_share = item.clone();
    let item_for_list = item.clone();
    let next_ep_candidate = next_episode_target(&item, &watch_episodes, &seasons_list);
    let next_ep_for_key = next_ep_candidate.clone();
    let next_ep_for_post = next_ep_candidate.clone();
    let next_ep_meta = next_ep_candidate.as_ref().and_then(|ne| {
        watch_episodes
            .iter()
            .find(|e| e.season_number == ne.season && e.episode_number == ne.episode)
            .cloned()
    });
    let item_for_comment = item.clone();
    let item_for_detail = item.clone();
    let detail_year_for_list = watch_detail.as_ref().and_then(|d| d.release_year);
    let detail_rating_for_list = watch_detail.as_ref().map(|d| d.vote_average).unwrap_or(0.0);

    let mut submit_danmaku = move || {
        let txt = danmaku_draft().trim().to_owned();
        if txt.is_empty() {
            return;
        }
        danmaku_draft.set(String::new());
        state.send_cinema_danmaku(txt);
    };

    // Global window-level Watch Page shortcut listener so `t` (Theater Mode), `f`, `m`, `Space`/`k`,
    // `ArrowLeft`/`ArrowRight`, `s` (Skip Intro), `Esc` work IMMEDIATELY without clicking the stage first!
    use_future(move || async move {
        let mut eval = document::eval(
            r#"
            (function() {
              if (window.__saveroWatchKeyHandler) {
                window.removeEventListener('keydown', window.__saveroWatchKeyHandler, true);
              }
              window.__saveroWatchKeyHandler = function(e) {
                var root = document.getElementById('cw-watch-root');
                if (!root) return;
                if (e.ctrlKey || e.metaKey || e.altKey) return;
                var el = e.target;
                var tag = (el && el.tagName) ? el.tagName.toUpperCase() : '';
                if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || (el && el.isContentEditable)) return;
                var k = e.key || '';
                if (k === 't' || k === 'T' || k === 'f' || k === 'F' || k === 'm' || k === 'M'
                    || k === 'k' || k === 'K' || k === 's' || k === 'S'
                    || k === ' ' || k === 'ArrowLeft' || k === 'ArrowRight' || k === 'Escape') {
                  if (!root.contains(el) || el === document.body) {
                    e.preventDefault();
                    e.stopPropagation();
                    dioxus.send(k);
                  }
                }
              };
              window.addEventListener('keydown', window.__saveroWatchKeyHandler, true);
              setTimeout(function() {
                var root = document.getElementById('cw-watch-root');
                if (root) { try { root.focus({ preventScroll: true }); } catch (_) {} }
              }, 80);
            })();
            "#,
        );
        while let Ok(key) = eval.recv::<String>().await {
            if state.active_playback.peek().is_none() {
                break;
            }
            match key.as_str() {
                "t" | "T" => {
                    state.toggle_cinema_theater_mode();
                    wake_hud();
                }
                "f" | "F" => {
                    let cur_fs = *state.cinema_fullscreen.peek();
                    state.set_cinema_fullscreen(!cur_fs);
                }
                "m" | "M" if *state.cinema_bridge_ready.peek() => {
                    state.cinema_toggle_mute();
                    wake_hud();
                }
                " " | "k" | "K" if *state.cinema_bridge_ready.peek() => {
                    toggle_play_with_fx();
                }
                "ArrowLeft" if *state.cinema_bridge_ready.peek() => {
                    fire_seek_back();
                }
                "ArrowRight" if *state.cinema_bridge_ready.peek() => {
                    fire_seek_fwd();
                }
                "s" | "S" if *state.cinema_bridge_ready.peek() => {
                    let cur = *state.cinema_current_sec.peek();
                    let dur = *state.cinema_duration_sec.peek();
                    let off = *state.cinema_sub_offset_sec.peek();
                    if let Some(prompt) = state
                        .cinema_skip_segments
                        .peek()
                        .active_skip_prompt(cur, dur, off)
                    {
                        state.cinema_seek(prompt.target_sec);
                        state.show_toast(format!("{} selesai", prompt.label));
                        wake_hud();
                    }
                }
                "Escape" if *state.cinema_fullscreen.peek() => {
                    state.set_cinema_fullscreen(false);
                }
                _ => {}
            }
        }
    });

    let show_pause_card =
        bridge_ready && show_netflix_pause() && !any_popover && !binge_checkin_open();

    rsx! {
    div {
        id: "cw-watch-root",
        class: if is_fullscreen { "cw-fullscreen-root" } else { "cw-page-scroll" },
        tabindex: "0",
        onkeydown: move |ev| {
            if binge_checkin_open() {
                match ev.key() {
                    Key::Enter => {
                        ev.prevent_default();
                        binge_checkin_open.set(false);
                        state.cinema_consecutive_binge_eps.set(0);
                        state.set_cinema_paused(false);
                        wake_hud();
                        return;
                    }
                    Key::Character(ref c) if c == " " => {
                        ev.prevent_default();
                        binge_checkin_open.set(false);
                        state.cinema_consecutive_binge_eps.set(0);
                        state.set_cinema_paused(false);
                        wake_hud();
                        return;
                    }
                    Key::Escape => {
                        binge_checkin_open.set(false);
                        state.cinema_consecutive_binge_eps.set(0);
                        state.set_cinema_fullscreen(false);
                        state.active_playback.set(None);
                        return;
                    }
                    _ => return,
                }
            }
            match ev.key() {
                Key::Escape => {
                    if any_popover {
                        close_all_menus();
                    } else if fs_compose_open() {
                        fs_compose_open.set(false);
                    } else if is_fullscreen {
                        state.set_cinema_fullscreen(false);
                    }
                }
                Key::Character(ref c) if c == " " || c.eq_ignore_ascii_case("k") => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        toggle_play_with_fx();
                    }
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("s") => {
                    if bridge_ready {
                        let cur = *state.cinema_current_sec.peek();
                        let dur = *state.cinema_duration_sec.peek();
                        let off = *state.cinema_sub_offset_sec.peek();
                        if let Some(prompt) = state
                            .cinema_skip_segments
                            .peek()
                            .active_skip_prompt(cur, dur, off)
                        {
                            ev.prevent_default();
                            state.cinema_seek(prompt.target_sec);
                            state.show_toast(format!("{} selesai", prompt.label));
                            wake_hud();
                        }
                    }
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("n") => {
                    if let Some(next_ep) = next_ep_for_key.clone() {
                        ev.prevent_default();
                        state.cinema_consecutive_binge_eps.set(0);
                        state.open_cinema_player(next_ep, true);
                    }
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("f") => {
                    state.set_cinema_fullscreen(!is_fullscreen);
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("t") => {
                    ev.prevent_default();
                    state.toggle_cinema_theater_mode();
                    wake_hud();
                }
                Key::Character(ref c) if c.eq_ignore_ascii_case("m") => {
                    if bridge_ready && pro_hud_active {
                        state.cinema_toggle_mute();
                        wake_hud();
                    }
                }
                Key::ArrowLeft => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        fire_seek_back();
                    }
                }
                Key::ArrowRight => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        fire_seek_fwd();
                    }
                }
                Key::ArrowUp => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        state.cinema_set_volume((state.cinema_volume)() + 0.1);
                        wake_hud();
                    }
                }
                Key::ArrowDown => {
                    if bridge_ready && pro_hud_active {
                        ev.prevent_default();
                        state.cinema_set_volume((state.cinema_volume)() - 0.1);
                        wake_hud();
                    }
                }
                Key::Character(ref c) if is_fullscreen && c.eq_ignore_ascii_case("c") => {
                    fs_compose_open.set(!fs_compose_open());
                    wake_hud();
                }
                _ => {}
            }
        },

        // Pure-CSS Radial Cinema Aura behind 16:9 stage (ZERO filter:blur shader -> preserves Hardware MPO!)
        if !is_fullscreen {
            div { class: "cw-ambient-glow" }
        }

        // 1. Cinema Video Stage (Clean top area — Back/Forward live in titlebar, Server switcher ONLY in player!)
        //    - True OS Fullscreen (`f`): zero-jitter edge-to-edge 100vw×100vh stage
        //    - Theater / Bioskop Mode (`t`): YouTube-style centered 16:9 cinema stage with blurred
        //      left/right ambient wings & title/info still immediately visible below!
        //    - Default Windowed Laman Player: 2-Column Theater Workspace
        div {
            class: if is_fullscreen {
                "cw-fs-stage"
            } else if is_theater {
                "cw-container cw-theater-grid"
            } else {
                "cw-container cw-workspace-grid"
            },
            div { class: if is_fullscreen { "cw-fs-stage" } else if is_theater { "cw-theater-stage-wrap" } else { "cw-main-col" },
                div {
                    class: if is_fullscreen {
                        if hud_shown { "cw-player-box fullscreen hud-visible" } else { "cw-player-box fullscreen hud-hidden" }
                    } else if is_theater {
                        if hud_shown { "cw-player-box theater hud-visible" } else { "cw-player-box theater hud-hidden" }
                    } else if hud_shown {
                        "cw-player-box hud-visible"
                    } else {
                        "cw-player-box hud-hidden"
                    },
                    onmousemove: move |_| wake_hud(),
                    onmouseleave: move |_| {
                        if !is_paused && !any_popover && !fs_compose_open() {
                            hud_visible.set(false);
                        }
                    },

                // Live Streaming Provider Iframe (Zero sandbox; native WebView2 Ad-Shield + Video Bridge active)
                iframe {
                    key: "wp-cinema-{provider.as_str()}-{item.season}-{item.episode}-{embed_url}",
                    class: "cinema-player-iframe nf-player-iframe",
                    src: "{embed_url}",
                    allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                    allowfullscreen: true,
                }

                // Unified Animated Play/Loading Curtain (z-index: 32 -> completely hides provider fetch,
                // provider splash & premature HUD until frame 1 decodes, then smoothly morph-dissolves
                // adaptively for Normal / Theater / Fullscreen modes!)
                if !curtain_dismissed() && !native_chrome && !provider_blocked {
                    {
                        let mode_cls = if is_fullscreen {
                            "mode-fullscreen"
                        } else if is_theater {
                            "mode-theater"
                        } else {
                            "mode-normal"
                        };
                        let curtain_cls = if frame_ready {
                            format!("pro-loading-curtain {mode_cls} curtain-dissolve")
                        } else {
                            format!("pro-loading-curtain {mode_cls}")
                        };
                        let show_play_trigger = needs_user_play || (bridge_ready && is_paused) || loading_elapsed_slow();
                        rsx! {
                            div { class: "{curtain_cls}",
                                if let Some(bg) = item.card_backdrop_url().or_else(|| item.poster_url()) {
                                    img { class: "pro-loading-bg", src: "{bg}" }
                                }
                                div { class: "pro-loading-veil" }
                                div { class: "pro-loading-center",
                                    if let Some(logo) = &pause_logo {
                                        img { class: "pro-curtain-logo", src: "{logo}", alt: "{item.title}" }
                                    } else {
                                        span { class: "pro-loading-title truncate", "{item.title}" }
                                    }
                                    if show_play_trigger {
                                        button {
                                            class: "pro-curtain-play-btn",
                                            title: "Mulai Putar Sekarang",
                                            onclick: move |ev| {
                                                ev.stop_propagation();
                                                state.cinema_trigger_play();
                                            },
                                            span { class: "pro-curtain-play-halo" }
                                            SvgIcon { path: ICON_PLAY, size: 22, filled: true }
                                        }
                                        span { class: "pro-loading-sub",
                                            if needs_user_play {
                                                "Siap diputar · Klik untuk mulai"
                                            } else {
                                                "Menyiapkan tayangan · {provider.display_name()}"
                                            }
                                        }
                                    } else {
                                        div { class: "pro-curtain-ring",
                                            div { class: "pro-apple-spinner" }
                                        }
                                        span { class: "pro-loading-sub",
                                            "Menyiapkan tayangan · {provider.display_name()}"
                                        }
                                    }
                                    if loading_elapsed_slow() {
                                        if let Some(alt) = fastest_alt {
                                            button {
                                                class: "pro-loading-switch-btn",
                                                onclick: move |ev| {
                                                    ev.stop_propagation();
                                                    let cur_p = *state.cinema_current_sec.peek();
                                                    if cur_p > 2.0 {
                                                        state.cinema_prev_pos_before_switch.set(Some(cur_p));
                                                    }
                                                    state.active_provider.set(alt.provider);
                                                    state.cinema_bridge_ready.set(false);
                                                    state.cinema_frame_ready.set(false);
                                                    state.cinema_needs_user_play.set(false);
                                                    state.cinema_provider_blocked.set(false);
                                                    loading_elapsed_slow.set(false);
                                                },
                                                "Server melambat · Pindah ke {alt.provider.display_name()}"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Provider error / CAPTCHA recovery chip (when provider frame itself requires attention)
                if !bridge_ready && provider_blocked {
                    if let Some(alt) = fastest_alt {
                        div { class: "cw-stall-pill anim-enter",
                            span { "Server {provider.display_name()} butuh verifikasi atau gangguan" }
                            button {
                                class: "btn-primary",
                                style: "height:26px;padding:0 10px;font-size:11px;border-radius:999px;",
                                onclick: move |_| {
                                    state.active_provider.set(alt.provider);
                                    state.cinema_provider_blocked.set(false);
                                    state.cinema_bridge_ready.set(false);
                                },
                                "Pindah ke {alt.provider.display_name()}"
                            }
                        }
                    }
                }

                // Pro Interactive Click / Double-Click Gesture Layer (active once video is playing)
                if bridge_ready && pro_hud_active && !binge_checkin_open() {
                    div {
                        class: "pro-stage-hit",
                        onclick: move |_| {
                            if any_popover {
                                close_all_menus();
                                return;
                            }
                            let seq = click_seq().wrapping_add(1);
                            click_seq.set(seq);
                            spawn(async move {
                                tokio::time::sleep(std::time::Duration::from_millis(195)).await;
                                if click_seq.try_read().is_ok_and(|g| *g == seq) {
                                    toggle_play_with_fx();
                                }
                            });
                        },
                        // Left 32%: Double-click -10s with Curved Grey Ripple Arc Flash
                        div {
                            class: "pro-hit-zone left",
                            ondoubleclick: move |ev| {
                                ev.stop_propagation();
                                click_seq.set(click_seq().wrapping_add(1));
                                fire_seek_back();
                            },
                        }
                        // Center 36%: Double-click True OS Fullscreen
                        div {
                            class: "pro-hit-zone center",
                            ondoubleclick: move |ev| {
                                ev.stop_propagation();
                                click_seq.set(click_seq().wrapping_add(1));
                                state.set_cinema_fullscreen(!is_fullscreen);
                            },
                        }
                        // Right 32%: Double-click +10s with Curved Grey Ripple Arc Flash
                        div {
                            class: "pro-hit-zone right",
                            ondoubleclick: move |ev| {
                                ev.stop_propagation();
                                click_seq.set(click_seq().wrapping_add(1));
                                fire_seek_fwd();
                            },
                        }
                    }
                }

                // Curved Translucent Grey Seek Ripple Arcs (-10s Left / +10s Right, YouTube × Netflix style!)
                if ripple_left_tok() > 0 {
                    div {
                        key: "rip-l-{ripple_left_tok()}",
                        class: "pro-seek-ripple left",
                        div { class: "pro-seek-chevrons",
                            span { class: "pro-chev c3", "‹" }
                            span { class: "pro-chev c2", "‹" }
                            span { class: "pro-chev c1", "‹" }
                        }
                        span { class: "pro-seek-label tnum", "-10 dtk" }
                    }
                }
                if ripple_right_tok() > 0 {
                    div {
                        key: "rip-r-{ripple_right_tok()}",
                        class: "pro-seek-ripple right",
                        div { class: "pro-seek-chevrons",
                            span { class: "pro-chev c1", "›" }
                            span { class: "pro-chev c2", "›" }
                            span { class: "pro-chev c3", "›" }
                        }
                        span { class: "pro-seek-label tnum", "+10 dtk" }
                    }
                }

                // Center Tactile Morphing Play/Pause Burst Ring
                if center_burst_tok() > 0 {
                    div {
                        key: "burst-{center_burst_tok()}",
                        class: "pro-center-burst",
                        MorphPlayPauseSvg { is_playing: center_burst_playing(), size: 28 }
                    }
                }

                // Isolated Right-to-Left Timestamped Chibi Danmaku Overlay
                CinemaDanmakuOverlay { show_pause_card }

                // Isolated Authentic Netflix-Styled Subtitle Overlay
                CinemaExternalSubtitleOverlay { show_pause_card, hud_shown }

                // Weapon #1: Accurate Skip Intro / Recap / Preview Floating Pill (TheIntroDB v4 + AniSkip)
                if bridge_ready
                    && pro_hud_active
                    && !show_pause_card
                    && !any_popover
                    && !binge_checkin_open()
                {
                    CinemaSkipIntroOverlay { hud_shown }
                }

                // Weapon #1 & #3: Accurate Post-Play Credits Shrink + 5-Second Auto-Next Countdown
                if bridge_ready && pro_hud_active && !any_popover && !binge_checkin_open() {
                    CinemaPostPlayOverlay {
                        current_item: item.clone(),
                        next_ep: next_ep_for_post,
                        next_ep_meta,
                        related_first: watch_related.first().cloned(),
                        hud_shown,
                    }
                }

                // Weapon #3: Couple Binge Check-In Prompt ("Masih lanjut nonton berdua?")
                if binge_checkin_open() {
                    div {
                        class: "nf-checkin-overlay anim-enter",
                        onclick: move |ev| ev.stop_propagation(),
                        div { class: "nf-checkin-card",
                            div { class: "nf-checkin-avatars",
                                img {
                                    src: state.chibi_url(CoupleProfile::Savero, &(state.my_mood)()),
                                    alt: "Savero",
                                }
                                img {
                                    src: state.chibi_url(CoupleProfile::Soffie, "bahagia"),
                                    alt: "Soffie",
                                }
                            }
                            h2 { class: "nf-checkin-title", "Masih lanjut nonton berdua?" }
                            p { class: "nf-checkin-sub",
                                "Kalian sudah marathon 3 episode beruntun · {item.title}"
                            }
                            div { class: "nf-checkin-actions",
                                button {
                                    class: "atv-btn-white",
                                    style: "height:38px;padding:0 20px;font-size:13px;",
                                    onclick: move |_| {
                                        binge_checkin_open.set(false);
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.set_cinema_paused(false);
                                        wake_hud();
                                    },
                                    SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                    "Lanjut Nonton"
                                }
                                button {
                                    class: "atv-btn-glass",
                                    style: "height:38px;padding:0 18px;font-size:13px;",
                                    onclick: move |_| {
                                        binge_checkin_open.set(false);
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.set_cinema_fullscreen(false);
                                        state.active_playback.set(None);
                                    },
                                    "Istirahat Dulu"
                                }
                            }
                        }
                    }
                }

                // Cinematic Netflix Pause Screen Overlay (stays above bottom HUD bar so scrubber stays clickable!)
                if show_pause_card {
                    div {
                        class: "nf-pause-overlay anim-enter",
                        onclick: move |_| {
                            show_netflix_pause.set(false);
                            state.set_cinema_paused(false);
                            fire_center_burst(true);
                            wake_hud();
                        },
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
                                CinemaPauseTimeSpan {}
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
                                    "Dijeda · Spasi untuk lanjut"
                                }
                            }
                        }
                    }
                }

                // Auto-Hiding Top Gradient Header Inside Fullscreen Theater (Clean Netflix lockup)
                if is_fullscreen {
                    div {
                        class: if hud_shown { "pro-hud-top" } else { "pro-hud-top hud-idle" },
                        div { class: "pro-top-left",
                            button {
                                class: "pro-top-back",
                                title: "Keluar Layar Penuh (Esc)",
                                onclick: move |_| {
                                    fs_compose_open.set(false);
                                    state.set_cinema_fullscreen(false);
                                },
                                SvgIcon { path: ICON_BACK, size: 18 }
                            }
                            div { style: "min-width:0;display:flex;flex-direction:column;gap:1px;",
                                span { class: "truncate", style: "font-size:14px;font-weight:600;color:#FFFFFF;text-shadow:0 1px 6px rgba(0,0,0,0.65);",
                                    "{item.title}"
                                }
                                span { class: "truncate tnum", style: "font-size:11.5px;color:rgba(255,255,255,0.72);",
                                    "{badge_text}"
                                    if let Some(ep) = &active_ep_obj {
                                        " · {ep.name}"
                                    }
                                }
                            }
                        }

                        div { class: "pro-top-right",
                            button {
                                class: if fs_compose_open() { "pro-top-pill active" } else { "pro-top-pill" },
                                title: "Tulis Live Chat (C)",
                                onclick: move |_| {
                                    close_all_menus();
                                    fs_compose_open.set(!fs_compose_open());
                                },
                                SvgIcon { path: ICON_SEND, size: 13 }
                                span { "Live Chat" }
                            }
                        }
                    }
                }

                // On-demand top-center floating Live Chat composer in True OS Fullscreen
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
                                placeholder: "Kirim live chat melayang...",
                                value: "{danmaku_draft}",
                                oninput: move |ev| danmaku_draft.set(ev.value()),
                                onkeydown: move |ev| {
                                    ev.stop_propagation();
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

                // Click-outside catcher when any Pro popover is open
                if any_popover {
                    div {
                        class: "pro-pop-backdrop",
                        onclick: move |_| close_all_menus(),
                    }
                }

                // Anti-Buffering Stall Recovery Chip (only AFTER frame 1 has played, never over initial curtain!)
                if frame_ready && is_buffering && !is_paused {
                    if let Some(alt) = fastest_alt {
                        div { class: "cw-stall-pill anim-enter",
                            div { class: "spinner", style: "width:14px;height:14px;" }
                            span { "Server melambat · pindah ke {alt.provider.display_name()} ({alt.ping_ms.unwrap_or(0)}ms)?" }
                            button {
                                class: "btn-primary",
                                style: "height:26px;padding:0 10px;font-size:11px;border-radius:999px;",
                                onclick: move |_| {
                                    let cur_p = *state.cinema_current_sec.peek();
                                    if cur_p > 2.0 {
                                        state.cinema_prev_pos_before_switch.set(Some(cur_p));
                                    }
                                    state.active_provider.set(alt.provider);
                                    state.cinema_bridge_ready.set(false);
                                    state.cinema_frame_ready.set(false);
                                    state.cinema_needs_user_play.set(false);
                                    state.cinema_buffering.set(false);
                                },
                                "Pindah Cepat"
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

                // =================================================================
                // PRO YOUTUBE-GRADIENT + GRAVI-SPRING BOTTOM PLAYER HUD
                // Crisp 18px-19px Windows-DPI icons, luminance gradient scrubber,
                // hover-expanding volume slider, speed/sub/server popovers!
                // =================================================================
                if pro_hud_active {
                    div {
                        class: if hud_shown { "pro-hud-bottom" } else { "pro-hud-bottom hud-idle" },
                        onclick: move |ev| ev.stop_propagation(),

                        // Popovers anchored cleanly above the right control rail (2 surgical Apple TV+ panels)
                        if show_sub_menu() {
                            div {
                                class: "pro-popover pro-popover-sub anim-modal",
                                onclick: move |ev| ev.stop_propagation(),
                                div { class: "pro-pop-head",
                                    span { class: "pro-pop-heading", "Subtitle" }
                                    span {
                                        class: if ai_sync_busy {
                                            "pro-status-pill syncing tnum"
                                        } else if ai_sync_mismatch {
                                            "pro-status-pill warn tnum"
                                        } else if auto_sync_locked
                                            && (selected_sub.is_some()
                                                || native_subs.iter().any(|t| t.showing))
                                        {
                                            "pro-status-pill locked tnum"
                                        } else {
                                            "pro-status-pill tnum"
                                        },
                                        if ai_sync_busy {
                                            span { class: "pro-mini-spin" }
                                            "{auto_sync_status}"
                                        } else if ai_sync_mismatch {
                                            "Beda episode"
                                        } else if !auto_sync_status.is_empty()
                                            && (selected_sub.is_some()
                                                || native_subs.iter().any(|t| t.showing))
                                        {
                                            if auto_sync_locked {
                                                span { class: "pro-status-dot" }
                                            }
                                            "{auto_sync_status}"
                                        } else if selected_sub.is_some() {
                                            "{sub_offset:+.2}s"
                                        } else if native_subs.iter().any(|t| t.showing)
                                            || (provider_has_sub && native_subs.is_empty())
                                        {
                                            "Aktif"
                                        } else {
                                            "Mati"
                                        }
                                    }
                                }

                                // Track selector (Native provider tracks + OpenSubtitles fallback)
                                div { class: "pro-track-list",
                                    {
                                        let is_off = selected_sub.is_none()
                                            && !native_subs.iter().any(|t| t.showing);
                                        rsx! {
                                            button {
                                                class: if is_off { "pro-pop-item active" } else { "pro-pop-item" },
                                                onclick: move |_| {
                                                    state.cinema_select_native_sub(-1, "Off");
                                                    state.selected_sub_id.set(None);
                                                    state.active_sub_cues.set(Vec::new());
                                                    show_sub_menu.set(false);
                                                    state.show_toast("Subtitle dimatikan");
                                                },
                                                span { "Matikan" }
                                                if is_off {
                                                    span { class: "pro-pop-check", SvgIcon { path: ICON_CHECK, size: 13 } }
                                                }
                                            }
                                        }
                                    }

                                    if !native_subs.is_empty() {
                                        span { class: "pro-pop-subhead", "{provider.display_name()}" }
                                        for ns in native_subs.iter() {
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
                                                        key: "ns-{idx}",
                                                        class: if is_on { "pro-pop-item active" } else { "pro-pop-item" },
                                                        onclick: move |_| {
                                                            state.cinema_select_native_sub(idx, &lbl_click);
                                                            show_sub_menu.set(false);
                                                            state.show_toast(format!("Subtitle: {lbl_click}"));
                                                        },
                                                        span { class: "truncate", "{lbl}" }
                                                        if is_on {
                                                            span { class: "pro-pop-check", SvgIcon { path: ICON_CHECK, size: 13 } }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    if !external_subs.is_empty() {
                                        span { class: "pro-pop-subhead", "OpenSubtitles" }
                                        for tr in external_subs.iter().take(6) {
                                            {
                                                let tid = tr.id.clone();
                                                let turl = tr.url.clone();
                                                let tlbl = tr.label.clone();
                                                let is_sel = selected_sub.as_deref() == Some(tid.as_str());
                                                rsx! {
                                                    button {
                                                        key: "wp-sub-{tid}",
                                                        class: if is_sel { "pro-pop-item active" } else { "pro-pop-item" },
                                                        onclick: move |_| {
                                                            let tmdb = (state.tmdb)();
                                                            let id_c = tid.clone();
                                                            let url_c = turl.clone();
                                                            let lbl_c = tlbl.clone();
                                                            show_sub_menu.set(false);
                                                            state.cinema_select_native_sub(-1, "Off");
                                                            state.cinema_restart_auto_sync(true);
                                                            state.show_toast(format!("Memuat {lbl_c}..."));
                                                            spawn(async move {
                                                                let parsed = tmdb.download_subtitle_cues(&url_c).await;
                                                                let vtt_ref = (state.cinema_captured_vtt_cues)();
                                                                if let Some(alass_res) = auto_sync_full_timelines(&parsed, &vtt_ref) {
                                                                    state.cinema_sub_offset_sec.set(alass_res.offset_sec);
                                                                    state.cinema_sub_scale.set(alass_res.scale);
                                                                }
                                                                state.selected_sub_id.set(Some(id_c));
                                                                state.active_sub_cues.set(parsed);
                                                            });
                                                        },
                                                        span { class: "truncate", "{tr.label}" }
                                                        if is_sel {
                                                            span { class: "pro-pop-check", SvgIcon { path: ICON_CHECK, size: 13 } }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Manual Cross-Episode Subtitle Borrowing (for paired 11m/22m cartoons!)
                                if item.media_type != CinemaMediaType::Movie {
                                    {
                                        let ep_cap = watch_episodes
                                            .len()
                                            .max(item.episode.max(1) as usize + 8)
                                            .clamp(12, 60) as i32;
                                        let item_borrow = item.clone();
                                        rsx! {
                                            div { class: "pro-borrow-ep-row",
                                                span { class: "pro-borrow-label", "Ambil Sub Ep Lain" }
                                                select {
                                                    class: "pro-borrow-select tnum",
                                                    disabled: sub_borrow_busy(),
                                                    value: "{sub_borrow_ep()}",
                                                    onchange: move |ev| {
                                                        if let Ok(chosen_ep) = ev.value().parse::<i32>() {
                                                            sub_borrow_ep.set(chosen_ep);
                                                            sub_borrow_busy.set(true);
                                                            let tmdb = (state.tmdb)();
                                                            let it_b = item_borrow.clone();
                                                            let ov = (chosen_ep != it_b.episode.max(1)).then_some(chosen_ep);
                                                            state.show_toast(format!("Mengambil subtitle dari Episode {chosen_ep}..."));
                                                            spawn(async move {
                                                                let tracks = tmdb
                                                                    .fetch_external_subtitles_for_slot(&it_b, ov, None)
                                                                    .await;
                                                                sub_borrow_busy.set(false);
                                                                if tracks.is_empty() {
                                                                    state.show_toast(format!("Tidak ada subtitle di Episode {chosen_ep}"));
                                                                    return;
                                                                }
                                                                let best = tracks
                                                                    .iter()
                                                                    .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                                                                    .or_else(|| tracks.first())
                                                                    .cloned();
                                                                // Merge borrowed tracks to top so user can pick any track from that slot
                                                                let mut merged = tracks;
                                                                for old in state.external_subs.peek().iter() {
                                                                    if !merged.iter().any(|m| m.url == old.url) {
                                                                        merged.push(old.clone());
                                                                    }
                                                                }
                                                                merged.truncate(10);
                                                                state.external_subs.set(merged);
                                                                if let Some(pick) = best {
                                                                    let cues = tmdb.download_subtitle_cues(&pick.url).await;
                                                                    if !cues.is_empty() {
                                                                        state.cinema_select_native_sub(-1, "Off");
                                                                        state.selected_sub_id.set(Some(pick.id.clone()));
                                                                        state.active_sub_cues.set(cues);
                                                                        state.cinema_ai_sync_mismatch.set(false);
                                                                        state.cinema_restart_auto_sync(true);
                                                                        state.show_toast(format!("Subtitle {} aktif · menyinkronkan...", pick.label));
                                                                    }
                                                                }
                                                            });
                                                        }
                                                    },
                                                    for ep_n in 1..=ep_cap {
                                                        option {
                                                            key: "bor-{ep_n}",
                                                            value: "{ep_n}",
                                                            selected: sub_borrow_ep() == ep_n,
                                                            if ep_n == item.episode.max(1) {
                                                                "Ep {ep_n} (Saat ini)"
                                                            } else {
                                                                "Episode {ep_n}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                div { class: "pro-pop-divider" }

                                // Subtitle Appearance (2 clean segmented rows: Style + Size)
                                div { class: "pro-pop-group",
                                    div { class: "pro-seg-row",
                                        span { class: "pro-seg-label", "Gaya" }
                                        div { class: "pro-seg-group",
                                            button {
                                                class: if prefs.subtitle_appearance.bg_opacity_pct < 5
                                                    && prefs.subtitle_appearance.edge_style != "outline"
                                                    && prefs.subtitle_appearance.edge_style != "uniform"
                                                {
                                                    "pro-seg-btn active"
                                                } else {
                                                    "pro-seg-btn"
                                                },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.subtitle_appearance.bg_opacity_pct = 0;
                                                    next.subtitle_appearance.edge_style = "drop_shadow".to_owned();
                                                    next.subtitle_appearance.font_family = "Netflix Sans".to_owned();
                                                    state.save_prefs(next);
                                                },
                                                "Netflix"
                                            }
                                            button {
                                                class: if prefs.subtitle_appearance.bg_opacity_pct < 5
                                                    && (prefs.subtitle_appearance.edge_style == "outline"
                                                        || prefs.subtitle_appearance.edge_style == "uniform")
                                                {
                                                    "pro-seg-btn active"
                                                } else {
                                                    "pro-seg-btn"
                                                },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.subtitle_appearance.bg_opacity_pct = 0;
                                                    next.subtitle_appearance.edge_style = "outline".to_owned();
                                                    next.subtitle_appearance.font_family = "Netflix Sans".to_owned();
                                                    state.save_prefs(next);
                                                },
                                                "Outline"
                                            }
                                            button {
                                                class: if prefs.subtitle_appearance.bg_opacity_pct >= 5 { "pro-seg-btn active" } else { "pro-seg-btn" },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.subtitle_appearance.bg_opacity_pct = 62;
                                                    state.save_prefs(next);
                                                },
                                                "Kotak"
                                            }
                                        }
                                    }
                                    div { class: "pro-seg-row",
                                        span { class: "pro-seg-label", "Ukuran" }
                                        div { class: "pro-seg-group",
                                            for (sz_px, sz_lbl) in [(22u8, "S"), (26u8, "M"), (32u8, "L")] {
                                                button {
                                                    key: "subsz-{sz_px}",
                                                    class: if prefs.subtitle_appearance.font_size_px.abs_diff(sz_px) <= 2 { "pro-seg-btn active" } else { "pro-seg-btn" },
                                                    onclick: move |_| {
                                                        let mut next = (state.prefs)();
                                                        next.subtitle_appearance.font_size_px = sz_px;
                                                        state.save_prefs(next);
                                                    },
                                                    "{sz_lbl}"
                                                }
                                            }
                                        }
                                    }
                                }

                                div { class: "pro-pop-divider" }

                                // Precision Audio Sync, Episode Mismatch Recovery & Compact Timing Stepper
                                div { class: "pro-pop-group",
                                    if ai_sync_mismatch {
                                        div { class: "pro-mismatch-card",
                                            span { class: "pro-mismatch-title",
                                                "Subtitle Indonesia tampak beda episode"
                                            }
                                            if !ai_sync_transcript.is_empty() {
                                                span { class: "pro-mismatch-quote clamp-2",
                                                    "Audio terdeteksi: \"{ai_sync_transcript}\""
                                                }
                                            }
                                            if item.media_type != CinemaMediaType::Movie && !ai_sync_transcript.is_empty() {
                                                {
                                                    let tr_scan = ai_sync_transcript.clone();
                                                    let it_scan = item.clone();
                                                    let tot_hint = watch_episodes.len().max(24) as i32;
                                                    rsx! {
                                                        button {
                                                            class: if ai_sync_busy { "pro-translate-btn busy" } else { "pro-translate-btn" },
                                                            disabled: ai_sync_busy,
                                                            onclick: move |_| {
                                                                let tmdb = (state.tmdb)();
                                                                let tr_c = tr_scan.clone();
                                                                let it_c = it_scan.clone();
                                                                let cur_pos = *state.cinema_current_sec.peek();
                                                                let vid_dur = *state.cinema_duration_sec.peek();
                                                                state.cinema_ai_sync_busy.set(true);
                                                                state.cinema_ai_sync_pct.set(48);
                                                                state.cinema_auto_sync_status.set("Memindai episode lain...".to_owned());
                                                                spawn(async move {
                                                                    let found = tmdb
                                                                        .scan_season_subtitles_for_transcript(
                                                                            &it_c, tot_hint, vid_dur, cur_pos, &tr_c,
                                                                        )
                                                                        .await;
                                                                    state.cinema_ai_sync_busy.set(false);
                                                                    if let Some(m) = found {
                                                                        let src_ep = m.source_episode;
                                                                        let mut trk = m.track;
                                                                        let mut cues = m.cues;
                                                                        if !m.is_indonesian
                                                                            && let Ok(tr_id) = tmdb.translate_subtitle_cues_to_id(&cues).await
                                                                            && !tr_id.is_empty()
                                                                        {
                                                                            cues = tr_id;
                                                                            trk.id = format!("ai-scan-ep{src_ep}:{}", trk.id);
                                                                            trk.language_code = "id".to_owned();
                                                                            trk.label = format!("Indonesian · Ep {src_ep} (AI)");
                                                                        } else {
                                                                            trk.label = format!("Indonesian · Ep {src_ep} (Auto)");
                                                                        }
                                                                        let mut merged = state.external_subs.peek().clone();
                                                                        merged.retain(|x| x.id != trk.id && x.url != trk.url);
                                                                        merged.insert(0, trk.clone());
                                                                        merged.truncate(10);
                                                                        state.external_subs.set(merged);
                                                                        state.cinema_select_native_sub(-1, "Off");
                                                                        state.active_sub_cues.set(cues);
                                                                        state.selected_sub_id.set(Some(trk.id));
                                                                        state.save_verified_sub_offset(m.estimated_offset_sec, 1.0);
                                                                        state.cinema_ai_sync_mismatch.set(false);
                                                                        state.cinema_auto_sync_locked.set(true);
                                                                        state.cinema_ai_sync_pct.set(100);
                                                                        state.cinema_auto_sync_status.set(format!("Auto Ep {src_ep} ({:+.1}s)", m.estimated_offset_sec));
                                                                        state.show_toast(format!("Ketemu! Subtitle cocok dari Episode {src_ep}"));
                                                                    } else {
                                                                        state.show_toast("Belum ketemu otomatis — coba pilih Ep manual di atas");
                                                                    }
                                                                });
                                                            },
                                                            SvgIcon { path: ICON_AUDIO_SYNC, size: 14 }
                                                            span { "Pindai Episode Lain Otomatis (AI)" }
                                                        }
                                                    }
                                                }
                                            }
                                            {
                                                let en_track = external_subs
                                                    .iter()
                                                    .find(|t| t.language_code.eq_ignore_ascii_case("en"))
                                                    .cloned();
                                                rsx! {
                                                    if let Some(en_tr) = en_track {
                                                        button {
                                                            class: if sub_translating { "pro-translate-btn busy" } else { "pro-translate-btn" },
                                                            disabled: sub_translating,
                                                            onclick: move |_| {
                                                                let tmdb = (state.tmdb)();
                                                                let en_url = en_tr.url.clone();
                                                                let en_id = format!("ai-id:{}", en_tr.id);
                                                                state.cinema_sub_translating.set(true);
                                                                state.cinema_ai_sync_pct.set(35);
                                                                state.cinema_auto_sync_status.set("Menerjemahkan English → ID...".to_owned());
                                                                state.show_toast("Menerjemahkan subtitle English yang cocok ke Indonesia...");
                                                                spawn(async move {
                                                                    let raw_en = tmdb.download_subtitle_cues(&en_url).await;
                                                                    if raw_en.is_empty() {
                                                                        state.cinema_sub_translating.set(false);
                                                                        state.show_toast("Gagal mengunduh subtitle English");
                                                                        return;
                                                                    }
                                                                    state.cinema_ai_sync_pct.set(62);
                                                                    match tmdb.translate_subtitle_cues_to_id(&raw_en).await {
                                                                        Ok(translated) if !translated.is_empty() => {
                                                                            state.cinema_sub_translating.set(false);
                                                                            state.cinema_ai_sync_mismatch.set(false);
                                                                            state.selected_sub_id.set(Some(en_id));
                                                                            state.active_sub_cues.set(translated);
                                                                            state.cinema_restart_auto_sync(true);
                                                                            state.show_toast("Subtitle Indonesia AI siap · menyinkronkan audio...");
                                                                        }
                                                                        _ => {
                                                                            state.cinema_sub_translating.set(false);
                                                                            state.show_toast("Terjemahan gagal, coba pilih track English");
                                                                        }
                                                                    }
                                                                });
                                                            },
                                                            if sub_translating {
                                                                span { class: "pro-mini-spin" }
                                                                span { "Menerjemahkan ke Indonesia..." }
                                                            } else {
                                                                SvgIcon { path: ICON_TRANSLATE, size: 14 }
                                                                span { "Terjemahkan Sub English Cocok → ID" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    button {
                                        class: if ai_sync_busy { "pro-sync-primary busy" } else { "pro-sync-primary" },
                                        disabled: ai_sync_busy,
                                        onclick: move |_| {
                                            let has_any_sub = (state.selected_sub_id)().is_some()
                                                || captured_vtt_ready;
                                            if !has_any_sub {
                                                // If native VTT hasn't been captured yet, auto-load Indonesian OpenSubtitles
                                                let ext_list = (state.external_subs)();
                                                if let Some(ext_best) = ext_list
                                                    .iter()
                                                    .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                                                    .or_else(|| ext_list.first())
                                                    .cloned()
                                                {
                                                    let tmdb = (state.tmdb)();
                                                    state.cinema_restart_auto_sync(true);
                                                    state.show_toast("Memuat & menyinkronkan audio...");
                                                    spawn(async move {
                                                        let parsed = tmdb.download_subtitle_cues(&ext_best.url).await;
                                                        state.selected_sub_id.set(Some(ext_best.id));
                                                        state.active_sub_cues.set(parsed);
                                                    });
                                                } else {
                                                    state.show_toast("Pilih bahasa subtitle terlebih dahulu");
                                                }
                                                return;
                                            }
                                            state.cinema_restart_auto_sync(true);
                                            state.show_toast("Mendengarkan dialog untuk sinkronisasi...");
                                        },
                                        if ai_sync_busy {
                                            span { class: "pro-mini-spin" }
                                            span { "Sinkronisasi AI ({ai_sync_pct}%)..." }
                                        } else {
                                            SvgIcon { path: ICON_AUDIO_SYNC, size: 14 }
                                            span { "Sinkronkan dengan Audio" }
                                        }
                                    }

                                    div { class: "pro-sync-stepper",
                                        for (delta, lbl) in [(-1.0_f64, "-1s"), (-0.25_f64, "-0.25")] {
                                            button {
                                                key: "nud-l-{lbl}",
                                                class: "pro-step-btn tnum",
                                                onclick: move |_| {
                                                    if (state.selected_sub_id)().is_none() {
                                                        let vtt = (state.cinema_captured_vtt_cues)();
                                                        if !vtt.is_empty() {
                                                            state.active_sub_cues.set(vtt);
                                                            state.selected_sub_id.set(Some("__ai_synced_native__".to_owned()));
                                                        }
                                                    }
                                                    let next_off = sub_offset + delta;
                                                    state.set_cinema_sub_offset(next_off);
                                                    state.cinema_auto_sync_locked.set(true);
                                                    state.cinema_auto_sync_status.set(format!("Manual ({next_off:+.2}s)"));
                                                },
                                                "{lbl}"
                                            }
                                        }
                                        span { class: "pro-step-readout tnum", "{sub_offset:+.2}s" }
                                        for (delta, lbl) in [(0.25_f64, "+0.25"), (1.0_f64, "+1s")] {
                                            button {
                                                key: "nud-r-{lbl}",
                                                class: "pro-step-btn tnum",
                                                onclick: move |_| {
                                                    if (state.selected_sub_id)().is_none() {
                                                        let vtt = (state.cinema_captured_vtt_cues)();
                                                        if !vtt.is_empty() {
                                                            state.active_sub_cues.set(vtt);
                                                            state.selected_sub_id.set(Some("__ai_synced_native__".to_owned()));
                                                        }
                                                    }
                                                    let next_off = sub_offset + delta;
                                                    state.set_cinema_sub_offset(next_off);
                                                    state.cinema_auto_sync_locked.set(true);
                                                    state.cinema_auto_sync_status.set(format!("Manual ({next_off:+.2}s)"));
                                                },
                                                "{lbl}"
                                            }
                                        }
                                        button {
                                            class: "pro-step-reset",
                                            title: "Reset timing ke 0.00s",
                                            onclick: move |_| {
                                                state.set_cinema_sub_offset(0.0);
                                                state.cinema_sub_scale.set(1.0);
                                                if (state.selected_sub_id)().as_deref() == Some("__ai_synced_native__") {
                                                    state.selected_sub_id.set(None);
                                                    state.active_sub_cues.set(Vec::new());
                                                }
                                                state.cinema_auto_sync_status.set("Reset (0.00s)".to_owned());
                                            },
                                            SvgIcon { path: ICON_ROTATE_CCW, size: 12 }
                                        }
                                    }
                                }
                            }
                        }

                        if show_settings_menu() {
                            div {
                                class: "pro-popover pro-popover-settings anim-modal",
                                onclick: move |ev| ev.stop_propagation(),
                                div { class: "pro-pop-head",
                                    span { class: "pro-pop-heading", "Pengaturan Pemutaran" }
                                }

                                // 1. Playback Speed Segmented Bar
                                div { class: "pro-pop-group",
                                    div { class: "pro-pop-label-row",
                                        SvgIcon { path: ICON_SPEED, size: 13 }
                                        span { "Kecepatan" }
                                    }
                                    div { class: "pro-seg-group",
                                        for sp in SPEED_CHOICES {
                                            {
                                                let active = (rate - sp).abs() < 0.04;
                                                let lbl = if (sp - 1.0).abs() < 0.01 {
                                                    "1×".to_owned()
                                                } else {
                                                    format!("{sp}×")
                                                };
                                                rsx! {
                                                    button {
                                                        key: "spd-{sp}",
                                                        class: if active { "pro-seg-btn active tnum" } else { "pro-seg-btn tnum" },
                                                        onclick: move |_| {
                                                            state.cinema_set_rate(sp);
                                                            wake_hud();
                                                        },
                                                        "{lbl}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // 2. Video Quality Segmented Bar (Persisted)
                                div { class: "pro-pop-group",
                                    div { class: "pro-pop-label-row",
                                        SvgIcon { path: ICON_QUALITY, size: 13 }
                                        span { "Kualitas Video" }
                                    }
                                    div { class: "pro-seg-group",
                                        for (q_val, q_lbl) in QUALITY_CHOICES {
                                            {
                                                let active = prefs.preferred_quality.eq_ignore_ascii_case(q_val);
                                                rsx! {
                                                    button {
                                                        key: "pq-{q_val}",
                                                        class: if active { "pro-seg-btn active tnum" } else { "pro-seg-btn tnum" },
                                                        onclick: move |_| {
                                                            let mut next = (state.prefs)();
                                                            next.preferred_quality = q_val.to_owned();
                                                            state.save_prefs(next);
                                                            let _ = document::eval(&format!(
                                                                "window.__saveroCinemaCmd && window.__saveroCinemaCmd('setQuality', '{}');",
                                                                q_val
                                                            ));
                                                            state.show_toast(format!("Kualitas: {q_lbl}"));
                                                        },
                                                        "{q_lbl}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // 3. Aspect Ratio Segmented Toggle
                                div { class: "pro-pop-group",
                                    div { class: "pro-pop-label-row",
                                        MorphFitModeSvg { is_cover: fit_cover, size: 13 }
                                        span { "Tampilan Layar" }
                                    }
                                    div { class: "pro-seg-group",
                                        button {
                                            class: if !fit_cover { "pro-seg-btn active" } else { "pro-seg-btn" },
                                            onclick: move |_| {
                                                if (state.cinema_fit_cover)() {
                                                    state.cinema_toggle_fit();
                                                }
                                            },
                                            "Pas Asli"
                                        }
                                        button {
                                            class: if fit_cover { "pro-seg-btn active" } else { "pro-seg-btn" },
                                            onclick: move |_| {
                                                if !(state.cinema_fit_cover)() {
                                                    state.cinema_toggle_fit();
                                                }
                                            },
                                            "Isi Penuh"
                                        }
                                    }
                                }

                                div { class: "pro-pop-divider" }

                                // 3b. Audio / Dub Language & Internal Server Track Switcher
                                //     Exposes EmbedWave Multi-Lang ("Original Audio : 1080p", "Hindi dub", etc.),
                                //     VidFast/VidCore internal servers, and quick 1-click "Audio Asli (Multi-Audio)" switch!
                                {
                                    let orig_lang_label = match watch_detail
                                        .as_ref()
                                        .and_then(|d| d.original_language.as_deref())
                                    {
                                        Some("ko") => Some("Audio Asli · Korea"),
                                        Some("ja") => Some("Audio Asli · Jepang"),
                                        Some("zh" | "cn") => Some("Audio Asli · Mandarin"),
                                        Some("th") => Some("Audio Asli · Thailand"),
                                        Some("id") => Some("Audio Asli · Indonesia"),
                                        Some("es") => Some("Audio Asli · Spanyol"),
                                        Some("fr") => Some("Audio Asli · Prancis"),
                                        Some("de") => Some("Audio Asli · Jerman"),
                                        Some("en") => Some("Audio Asli · Inggris"),
                                        _ => None,
                                    };
                                    let is_non_en_original = watch_detail
                                        .as_ref()
                                        .and_then(|d| d.original_language.as_deref())
                                        .is_some_and(|l| !l.eq_ignore_ascii_case("en") && !l.eq_ignore_ascii_case("hi"));
                                    let offset_key_ew = AppState::subtitle_offset_key(&item, EmbedProviderId::Embedwave);
                                    rsx! {
                                        div { class: "pro-pop-group",
                                            div { class: "pro-pop-label-row", style: "justify-content:space-between;",
                                                div { style: "display:flex;align-items:center;gap:6px;",
                                                    SvgIcon { path: ICON_VOLUME, size: 13 }
                                                    span {
                                                        if audio_tracks.iter().any(|a| a.kind == "server") {
                                                            "Audio & Sumber ({provider.display_name()})"
                                                        } else {
                                                            "Audio / Bahasa"
                                                        }
                                                    }
                                                }
                                                if let Some(ol) = orig_lang_label {
                                                    span { style: "font-size:10.5px;color:rgba(255,255,255,0.48);", "{ol}" }
                                                }
                                            }
                                            if !audio_tracks.is_empty() {
                                                div { class: "pro-pop-section", style: "max-height:112px;",
                                                    for aud in audio_tracks.iter() {
                                                        {
                                                            let aid = aud.id.clone();
                                                            let albl = aud.label.clone();
                                                            let akind = aud.kind.clone();
                                                            let is_act = aud.active;
                                                            rsx! {
                                                                button {
                                                                    key: "aud-{aid}",
                                                                    class: if is_act { "pro-pop-item active" } else { "pro-pop-item" },
                                                                    onclick: move |_| {
                                                                        state.cinema_select_audio_track(&aid, &albl, &akind);
                                                                        state.show_toast(format!("Audio: {albl}"));
                                                                        show_settings_menu.set(false);
                                                                    },
                                                                    span { class: "truncate", "{aud.label}" }
                                                                    if is_act {
                                                                        span { class: "pro-pop-check", SvgIcon { path: ICON_CHECK, size: 12 } }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            if provider != EmbedProviderId::Embedwave && is_non_en_original {
                                                button {
                                                    class: "pro-pop-item",
                                                    style: "background:rgba(255,255,255,0.06);",
                                                    onclick: move |_| {
                                                        let cur_p = *state.cinema_current_sec.peek();
                                                        if cur_p > 2.0 {
                                                            state.cinema_prev_pos_before_switch.set(Some(cur_p));
                                                        }
                                                        state.active_provider.set(EmbedProviderId::Embedwave);
                                                        state.cinema_bridge_ready.set(false);
                                                        state.cinema_frame_ready.set(false);
                                                        state.cinema_needs_user_play.set(false);
                                                        state.cinema_native_subs.set(Vec::new());
                                                        state.cinema_audio_tracks.set(Vec::new());
                                                        state.cinema_provider_has_sub.set(EmbedProviderId::Embedwave.has_builtin_subtitles());
                                                        state.cinema_captured_vtt_cues.set(Vec::new());
                                                        state.cinema_captured_vtt_url.set(None);
                                                        state.cinema_hls_source.set(None);
                                                        state.cinema_hls_playlist_cache.set(None);
                                                        state.cinema_hls_failed.set(false);
                                                        state.cinema_sub_scale.set(1.0);
                                                        let mut next_prefs = (state.prefs)();
                                                        let cached_off = next_prefs.subtitle_offsets.get(&offset_key_ew).copied();
                                                        state.cinema_sub_offset_sec.set(cached_off.unwrap_or(0.0));
                                                        state.cinema_auto_sync_locked.set(cached_off.is_some());
                                                        state.cinema_ai_sync_busy.set(false);
                                                        state.cinema_ai_sync_attempts.set(0);
                                                        state.cinema_ai_sync_cooldown_until_ms.set(0);
                                                        // Auto-enable Indonesian OpenSubtitles when switching to EmbedWave!
                                                        if (state.selected_sub_id)().is_none()
                                                            && let Some(ext_indo) = (state.external_subs)()
                                                                .into_iter()
                                                                .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                                                                .or_else(|| (state.external_subs)().into_iter().next())
                                                        {
                                                            let tmdb = (state.tmdb)();
                                                            state.selected_sub_id.set(Some(ext_indo.id));
                                                            spawn(async move {
                                                                let parsed = tmdb.download_subtitle_cues(&ext_indo.url).await;
                                                                state.active_sub_cues.set(parsed);
                                                            });
                                                        }
                                                        next_prefs.preferred_provider = EmbedProviderId::Embedwave;
                                                        state.save_prefs(next_prefs);
                                                        state.show_toast("Beralih ke EmbedWave (Audio Asli Multi-Bahasa)");
                                                        show_settings_menu.set(false);
                                                    },
                                                    span { class: "truncate", "Dub salah? Pakai EmbedWave (Audio Asli)" }
                                                    span { style: "font-size:11px;color:var(--accent);font-weight:600;flex-shrink:0;", "Pindah" }
                                                }
                                            }
                                        }
                                        div { class: "pro-pop-divider" }
                                    }
                                }

                                // 4. Streaming Server Switcher with Live Tabular Latency (Zero Emoji!)
                                div { class: "pro-pop-group",
                                    div { class: "pro-pop-label-row",
                                        SvgIcon { path: ICON_SERVER, size: 13 }
                                        span { "Server Streaming" }
                                    }
                                    div { class: "pro-pop-section",
                                        for p in EmbedProviderId::ALL {
                                            {
                                                let h = provider_health.iter().find(|x| x.provider == p).copied();
                                                let is_fastest = fastest_alt.is_some_and(|f| f.provider == p);
                                                let offset_key_for_p = AppState::subtitle_offset_key(&item, p);
                                                let is_multi_audio = p == EmbedProviderId::Embedwave;
                                                rsx! {
                                                    button {
                                                        key: "srv-{p.as_str()}",
                                                        class: if p == provider { "pro-pop-item active" } else { "pro-pop-item" },
                                                        onclick: move |_| {
                                                            let cur_p = *state.cinema_current_sec.peek();
                                                            if cur_p > 2.0 {
                                                                state.cinema_prev_pos_before_switch.set(Some(cur_p));
                                                            }
                                                            state.active_provider.set(p);
                                                            state.cinema_bridge_ready.set(false);
                                                            state.cinema_frame_ready.set(false);
                                                            state.cinema_needs_user_play.set(false);
                                                            state.cinema_native_subs.set(Vec::new());
                                                            state.cinema_audio_tracks.set(Vec::new());
                                                            state.cinema_provider_has_sub.set(p.has_builtin_subtitles());
                                                            state.cinema_captured_vtt_cues.set(Vec::new());
                                                            state.cinema_captured_vtt_url.set(None);
                                                            state.cinema_hls_source.set(None);
                                                            state.cinema_hls_playlist_cache.set(None);
                                                            state.cinema_hls_failed.set(false);
                                                            state.cinema_sub_scale.set(1.0);
                                                            let mut next_prefs = (state.prefs)();
                                                            next_prefs.preferred_provider = p;
                                                            let cached_off = next_prefs
                                                                .subtitle_offsets
                                                                .get(&offset_key_for_p)
                                                                .copied();
                                                            state.cinema_sub_offset_sec.set(cached_off.unwrap_or(0.0));
                                                            state.cinema_auto_sync_locked.set(cached_off.is_some());
                                                            state.cinema_ai_sync_busy.set(false);
                                                            state.cinema_ai_sync_attempts.set(0);
                                                            state.cinema_ai_sync_cooldown_until_ms.set(0);
                                                            if p.has_builtin_subtitles() && next_prefs.prefer_provider_subtitles {
                                                                state.selected_sub_id.set(None);
                                                                state.active_sub_cues.set(Vec::new());
                                                            } else if !p.has_builtin_subtitles()
                                                                && (state.selected_sub_id)().is_none()
                                                                && let Some(ext_indo) = (state.external_subs)()
                                                                    .into_iter()
                                                                    .find(|t| t.language_code.eq_ignore_ascii_case("id"))
                                                                    .or_else(|| (state.external_subs)().into_iter().next())
                                                            {
                                                                let tmdb = (state.tmdb)();
                                                                state.selected_sub_id.set(Some(ext_indo.id));
                                                                spawn(async move {
                                                                    let parsed = tmdb.download_subtitle_cues(&ext_indo.url).await;
                                                                    state.active_sub_cues.set(parsed);
                                                                });
                                                            }
                                                            state.save_prefs(next_prefs);
                                                            show_settings_menu.set(false);
                                                        },
                                                        div { style: "display:flex;align-items:center;gap:7px;min-width:0;",
                                                            span { class: "truncate", "{p.display_name()}" }
                                                            if is_multi_audio {
                                                                span { style: "font-size:10px;color:var(--accent);font-weight:500;flex-shrink:0;", "Multi-Audio" }
                                                            }
                                                            if p == provider {
                                                                span { class: "pro-pop-check", SvgIcon { path: ICON_CHECK, size: 12 } }
                                                            }
                                                        }
                                                        span { class: "pro-latency-meta tnum",
                                                            if is_fastest {
                                                                span { class: "pro-fast-dot" }
                                                            }
                                                            if let Some(health) = h {
                                                                if let Some(ms) = health.ping_ms {
                                                                    "{ms} ms"
                                                                } else {
                                                                    "Lambat"
                                                                }
                                                            } else {
                                                                "—"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                div { class: "pro-pop-divider" }

                                // 5. Binge Automation Toggles (Ethical UX: user always in control)
                                div { class: "pro-pop-group",
                                    div { class: "pro-seg-row",
                                        span { class: "pro-seg-label", "Auto-Next" }
                                        div { class: "pro-seg-group",
                                            button {
                                                class: if prefs.auto_next_episode { "pro-seg-btn active" } else { "pro-seg-btn" },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.auto_next_episode = true;
                                                    state.save_prefs(next);
                                                },
                                                "Aktif"
                                            }
                                            button {
                                                class: if !prefs.auto_next_episode { "pro-seg-btn active" } else { "pro-seg-btn" },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.auto_next_episode = false;
                                                    state.save_prefs(next);
                                                },
                                                "Mati"
                                            }
                                        }
                                    }
                                    div { class: "pro-seg-row",
                                        span { class: "pro-seg-label", "Skip Intro" }
                                        div { class: "pro-seg-group",
                                            button {
                                                class: if !prefs.auto_skip_intro { "pro-seg-btn active" } else { "pro-seg-btn" },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.auto_skip_intro = false;
                                                    state.save_prefs(next);
                                                },
                                                "Tombol"
                                            }
                                            button {
                                                class: if prefs.auto_skip_intro { "pro-seg-btn active" } else { "pro-seg-btn" },
                                                onclick: move |_| {
                                                    let mut next = (state.prefs)();
                                                    next.auto_skip_intro = true;
                                                    state.save_prefs(next);
                                                },
                                                "Otomatis"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 1. Isolated YouTube-Inspired Dynamic Luminance Gradient Scrubber
                        CinemaProScrubber {
                            on_seek: move |sec| {
                                show_netflix_pause.set(false);
                                state.cinema_seek(sec);
                                wake_hud();
                            },
                        }

                        // 2. Sleek Proportional Windows-DPI Bottom Control Row
                        div { class: "pro-controls-row",
                            div { class: "pro-controls-left",
                                button {
                                    class: "pro-btn primary",
                                    title: if is_paused { "Putar (Spasi)" } else { "Jeda (Spasi)" },
                                    onclick: move |_| toggle_play_with_fx(),
                                    MorphPlayPauseSvg { is_playing: !is_paused, size: 17 }
                                }

                                button {
                                    key: "sb-{spin_back_tok()}",
                                    class: if spin_back_tok() > 0 { "pro-btn spin-ccw" } else { "pro-btn" },
                                    title: "Mundur 10 detik (←)",
                                    onclick: move |_| fire_seek_back(),
                                    SvgIcon { path: ICON_SEEK_BACK_10, size: 19 }
                                }

                                button {
                                    key: "sf-{spin_fwd_tok()}",
                                    class: if spin_fwd_tok() > 0 { "pro-btn spin-cw" } else { "pro-btn" },
                                    title: "Maju 10 detik (→)",
                                    onclick: move |_| fire_seek_fwd(),
                                    SvgIcon { path: ICON_SEEK_FWD_10, size: 19 }
                                }

                                // Hover-Expanding Horizontal Volume Group
                                div { class: "pro-vol-group",
                                    button {
                                        class: "pro-btn",
                                        title: if muted { "Nyalakan Suara (M)" } else { "Bisukan (M)" },
                                        onclick: move |_| {
                                            state.cinema_toggle_mute();
                                            wake_hud();
                                        },
                                        MorphVolumeSvg { muted: muted || vol <= 0.01, size: 17 }
                                    }
                                    div { class: "pro-vol-slider-wrap",
                                        div { class: "pro-vol-track",
                                            div { class: "pro-vol-fill", style: "width:{vol_pct:.0}%;" }
                                        }
                                        input {
                                            class: "pro-vol-input",
                                            r#type: "range",
                                            min: "0",
                                            max: "1",
                                            step: "0.02",
                                            value: "{eff_vol:.2}",
                                            oninput: move |ev| {
                                                if let Ok(v) = ev.value().parse::<f64>() {
                                                    state.cinema_set_volume(v);
                                                    wake_hud();
                                                }
                                            },
                                        }
                                    }
                                }

                                CinemaProTimeReadout {}
                            }

                            div { class: "pro-controls-right",
                                // Persistent Animated In-HUD AI Sync Progress Pill (% Ring -> Animated Checkmark ✓!)
                                // Visible even when Subtitle/Settings popover is closed; clickable for details!
                                {
                                    let show_sync_pill = ai_sync_busy
                                        || sub_translating
                                        || ai_sync_mismatch
                                        || auto_sync_locked
                                        || (!auto_sync_status.is_empty()
                                            && (selected_sub.is_some()
                                                || native_subs.iter().any(|t| t.showing)));
                                    let pill_pct = if sub_translating {
                                        ai_sync_pct.max(40)
                                    } else if auto_sync_locked && !ai_sync_busy && !ai_sync_mismatch {
                                        100
                                    } else {
                                        ai_sync_pct.max(12)
                                    };
                                    let pill_cls = if ai_sync_busy || sub_translating {
                                        "pro-sync-hud-pill syncing tnum"
                                    } else if ai_sync_mismatch {
                                        "pro-sync-hud-pill mismatch tnum"
                                    } else if auto_sync_locked {
                                        "pro-sync-hud-pill locked tnum"
                                    } else {
                                        "pro-sync-hud-pill tnum"
                                    };
                                    let pill_tip = if !auto_sync_status.is_empty() {
                                        format!("AI Subtitle Sync · {auto_sync_status} (Klik untuk detail)")
                                    } else {
                                        "AI Subtitle Sync (Klik untuk detail)".to_owned()
                                    };
                                    rsx! {
                                        if show_sync_pill {
                                            button {
                                                class: "{pill_cls}",
                                                title: "{pill_tip}",
                                                onclick: move |_| {
                                                    let next = !show_sub_menu();
                                                    close_all_menus();
                                                    show_sub_menu.set(next);
                                                    wake_hud();
                                                },
                                                AiSyncRingIcon {
                                                    busy: ai_sync_busy || sub_translating,
                                                    locked: auto_sync_locked,
                                                    mismatch: ai_sync_mismatch,
                                                    pct: pill_pct,
                                                    size: 16,
                                                }
                                                if ai_sync_busy || sub_translating {
                                                    span { class: "pro-sync-hud-pct", "{pill_pct}%" }
                                                } else if ai_sync_mismatch {
                                                    span { class: "pro-sync-hud-pct warn", "Perbaiki" }
                                                } else if auto_sync_locked {
                                                    span { class: "pro-sync-hud-pct ok", "AI" }
                                                }
                                            }
                                        }
                                    }
                                }

                                if item.media_type != CinemaMediaType::Movie {
                                    button {
                                        class: "pro-btn",
                                        title: if let Some(ref ep_next) = next_ep_candidate {
                                            format!("Episode Berikutnya (S{}:E{})", ep_next.season, ep_next.episode)
                                        } else {
                                            "Ini episode terakhir".to_owned()
                                        },
                                        onclick: move |_| {
                                            if let Some(next_ep) = next_ep_candidate.clone() {
                                                state.cinema_consecutive_binge_eps.set(0);
                                                state.open_cinema_player(next_ep, true);
                                            } else {
                                                state.show_toast("Kamu sudah di episode terakhir");
                                            }
                                        },
                                        SvgIcon { path: ICON_SKIP_NEXT, size: 17 }
                                    }
                                }

                                button {
                                    class: if danmaku_on { "pro-btn has-dot" } else { "pro-btn" },
                                    title: if danmaku_on { "Matikan Live Chat Melayang" } else { "Nyalakan Live Chat Melayang" },
                                    onclick: move |_| {
                                        let next = !danmaku_on;
                                        state.cinema_danmaku_enabled.set(next);
                                        let mut p = (state.prefs)();
                                        p.danmaku_enabled = next;
                                        state.save_prefs(p);
                                    },
                                    SvgIcon { path: ICON_DANMAKU, size: 17 }
                                }

                                button {
                                    class: if show_sub_menu() {
                                        "pro-btn active"
                                    } else if selected_sub.is_some()
                                        || native_subs.iter().any(|t| t.showing)
                                    {
                                        "pro-btn has-dot"
                                    } else {
                                        "pro-btn"
                                    },
                                    title: "Subtitle & Sinkronisasi Audio",
                                    onclick: move |_| {
                                        let next = !show_sub_menu();
                                        close_all_menus();
                                        show_sub_menu.set(next);
                                        wake_hud();
                                    },
                                    SvgIcon { path: ICON_SUBTITLES, size: 17 }
                                }

                                button {
                                    class: if show_settings_menu() {
                                        "pro-btn active"
                                    } else if (rate - 1.0).abs() > 0.04 || fit_cover {
                                        "pro-btn pro-btn-wide has-dot"
                                    } else {
                                        "pro-btn"
                                    },
                                    title: "Pengaturan Pemutaran (Kecepatan, Kualitas, Rasio, Server)",
                                    onclick: move |_| {
                                        let next = !show_settings_menu();
                                        close_all_menus();
                                        show_settings_menu.set(next);
                                        wake_hud();
                                    },
                                    SvgIcon { path: ICON_SLIDERS, size: 17 }
                                    if (rate - 1.0).abs() > 0.04 {
                                        span { class: "pro-rate-chip tnum", "{rate}×" }
                                    }
                                }

                                if !is_fullscreen {
                                    button {
                                        class: if is_theater { "pro-btn active" } else { "pro-btn" },
                                        title: if is_theater { "Keluar Mode Bioskop (T)" } else { "Mode Bioskop / Theater (T)" },
                                        onclick: move |_| {
                                            state.toggle_cinema_theater_mode();
                                            wake_hud();
                                        },
                                        MorphTheaterSvg { is_theater, size: 17 }
                                    }
                                    button {
                                        class: "pro-btn",
                                        title: "Mini-Player PiP",
                                        onclick: move |_| state.cinema_pip_mode.set(true),
                                        SvgIcon { path: ICON_PIP, size: 17 }
                                    }
                                }

                                button {
                                    class: "pro-btn",
                                    title: if is_fullscreen { "Keluar Layar Penuh (Esc)" } else { "Layar Penuh Asli (F)" },
                                    onclick: move |_| {
                                        close_all_menus();
                                        fs_compose_open.set(false);
                                        state.set_cinema_fullscreen(!is_fullscreen);
                                    },
                                    MorphFullscreenSvg { is_fullscreen, size: 17 }
                                }
                            }
                        }
                    }
                }
            }

                // =================================================================
                // 3. BELOW-PLAYER COMPANION BAR, EDITORIAL INFO & COMMENTS (Left Column)
                // =================================================================
                if !is_fullscreen {
                    // Cohesive Full-Width Live Chat (Danmaku) + Toggle + Quick Reactions Strip
                    div { class: "cw-live-bar cw-snap-2",
                        div { class: "danmaku-composer",
                            if let Some(me) = (state.profile)() {
                                img {
                                    src: state.chibi_url(me, &(state.my_mood)()),
                                    class: "cw-composer-avatar",
                                }
                            }
                            input {
                                placeholder: "Kirim live chat melayang ke layar film...",
                                value: "{danmaku_draft}",
                                oninput: move |ev| danmaku_draft.set(ev.value()),
                                onkeydown: move |ev| {
                                    ev.stop_propagation();
                                    if ev.key() == Key::Enter {
                                        ev.prevent_default();
                                        submit_danmaku();
                                    }
                                },
                            }
                            button {
                                class: "danmaku-send-btn",
                                title: "Kirim live chat ke layar",
                                onclick: move |_| submit_danmaku(),
                                SvgIcon { path: ICON_SEND, size: 13 }
                            }
                        }

                        div { class: "cw-live-actions",
                            div { class: "cw-react-anchor",
                                if show_react_tray() {
                                    div { class: "cw-react-popover anim-modal",
                                        for emoji in QUICK_REACTIONS {
                                            button {
                                                key: "qr-{emoji}",
                                                class: "cw-inline-react-btn",
                                                title: "Kirim reaksi {emoji}",
                                                onclick: move |_| {
                                                    state.trigger_cinema_reaction(emoji, true);
                                                    show_react_tray.set(false);
                                                },
                                                "{emoji}"
                                            }
                                        }
                                    }
                                }
                                button {
                                    class: if show_react_tray() { "cw-util-icon-btn active" } else { "cw-util-icon-btn" },
                                    title: "Kirim Reaksi ke Layar",
                                    onclick: move |_| show_react_tray.set(!show_react_tray()),
                                    SvgIcon { path: ICON_SMILE, size: 16 }
                                }
                            }
                        }
                    }

                    // Editorial Info Section (Title + Tabular Metadata + Aligned Action Cluster + Readable Synopsis)
                    section { class: "cw-info-section cw-snap-3",
                        div { class: "cw-editorial-head",
                            div { class: "cw-title-stack",
                                h1 { class: "cw-title-heading truncate",
                                    "{watch_detail.as_ref().map(|d| d.title.as_str()).unwrap_or(&item.title)}"
                                }
                                div { class: "cw-meta-line tnum",
                                    span { class: "cw-meta-strong", "{badge_text}" }
                                    if let Some(ep) = &active_ep_obj {
                                        span { class: "cw-meta-dot", "·" }
                                        span { class: "cw-meta-ep-name", "{ep.name}" }
                                    }
                                    if let Some(y) = watch_detail.as_ref().and_then(|d| d.release_year) {
                                        span { class: "cw-meta-dot", "·" }
                                        span { "{y}" }
                                    }
                                    if let Some(rt) = active_ep_obj
                                        .as_ref()
                                        .and_then(|e| e.runtime)
                                        .or_else(|| watch_detail.as_ref().and_then(|d| d.runtime_minutes))
                                    {
                                        span { class: "cw-meta-dot", "·" }
                                        span { "{rt} mnt" }
                                    }
                                    if let Some(rating) = watch_detail.as_ref().map(|d| d.vote_average).filter(|v| *v > 0.0) {
                                        span { class: "cw-meta-dot", "·" }
                                        span { class: "cw-meta-rating",
                                            SvgIcon { path: ICON_STAR, size: 11, filled: true, color: "#F6C343".to_owned() }
                                            "{rating:.1}"
                                        }
                                    }
                                    if let Some(det_g) = watch_detail.as_ref().filter(|d| !d.genres.is_empty()) {
                                        span { class: "cw-meta-dot", "·" }
                                        span { "{det_g.genres.iter().take(2).cloned().collect::<Vec<_>>().join(\", \")}" }
                                    }
                                    span { class: "cw-meta-dot", "·" }
                                    span { "{danmaku_rows.len()} live chat" }
                                }
                            }

                            div { class: "cw-utility-icons",
                                button {
                                    class: if is_together { "cw-together-btn active" } else { "cw-together-btn" },
                                    title: "Sinkronkan tontonan secara real-time dengan iPhone pasangan",
                                    onclick: move |_| {
                                        if state.watch_together_session_id.peek().is_some() {
                                            state.watch_together_session_id.set(None);
                                            state.show_toast("Nonton Bareng dimatikan");
                                        } else {
                                            state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                            state.broadcast_watch_together_open();
                                            state.show_toast("Nonton Bareng aktif · sinkron dengan iPhone");
                                        }
                                    },
                                    SvgIcon { path: ICON_USERS, size: 14 }
                                    span { if is_together { "Bareng Aktif" } else { "Nonton Bareng" } }
                                }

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
                                            let exists_now = state
                                                .my_list
                                                .peek()
                                                .iter()
                                                .any(|m| m.tmdb_id == tid && m.media_type == mt);
                                            let cat = CinemaCatalogItem {
                                                tmdb_id: tid,
                                                media_type: mt,
                                                title: item_for_list.title.clone(),
                                                overview: item_for_list.overview.clone().unwrap_or_default(),
                                                poster_path: item_for_list.poster_path.clone(),
                                                backdrop_path: item_for_list.backdrop_path.clone(),
                                                release_year: detail_year_for_list,
                                                vote_average: detail_rating_for_list,
                                                genre_ids: Vec::new(),
                                                reason_tag: None,
                                                titled_backdrop_url: None,
                                                logo_url: None,
                                                trailer_youtube_key: None,
                                            };
                                            spawn(async move {
                                                let ok = if exists_now {
                                                    supa.remove_cinema_my_list_item(mt, tid).await.is_ok()
                                                } else {
                                                    supa.save_cinema_my_list_item(&cat).await.is_ok()
                                                };
                                                if ok {
                                                    if let Ok(ml) = supa.load_cinema_my_list().await {
                                                        state.my_list.set(ml);
                                                    }
                                                    state.show_toast(if exists_now { "Dihapus dari My List" } else { "Disimpan ke My List" });
                                                }
                                            });
                                        },
                                        MorphPlusCheckSvg { checked: in_my_list, size: 15 }
                                    }
                                }

                                button {
                                    class: "cw-util-icon-btn",
                                    title: "Lihat Detail Tontonan",
                                    onclick: move |_| {
                                        if let Some(tid) = item_for_detail.tmdb_id {
                                            state.open_cinema_detail(CinemaCatalogItem {
                                                tmdb_id: tid,
                                                media_type: item_for_detail.media_type,
                                                title: item_for_detail.title.clone(),
                                                overview: item_for_detail.overview.clone().unwrap_or_default(),
                                                poster_path: item_for_detail.poster_path.clone(),
                                                backdrop_path: item_for_detail.backdrop_path.clone(),
                                                release_year: detail_year_for_list,
                                                vote_average: detail_rating_for_list,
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

                        if !pause_synopsis.is_empty() {
                            div { class: "cw-synopsis-wrap",
                                p {
                                    class: if synopsis_expanded() { "cw-synopsis" } else { "cw-synopsis clamp-2" },
                                    "{pause_synopsis}"
                                }
                                if pause_synopsis.chars().count() > 160 {
                                    button {
                                        class: "cw-synopsis-more",
                                        onclick: move |_| synopsis_expanded.set(!synopsis_expanded()),
                                        if synopsis_expanded() { "Ringkas" } else { "Selengkapnya" }
                                    }
                                }
                            }
                        }

                        // Gambar 1: Real Logos for Networks & Studios + Real Face Portraits for Directors & Cast!
                        if let Some(det) = &watch_detail {
                            if !det.networks.is_empty() || !det.studios.is_empty() {
                                div { class: "cw-brand-logos-row",
                                    for nw in det.networks.iter().take(4) {
                                        {
                                            let nid = nw.id;
                                            let nname = nw.name.clone();
                                            let logo = nw.logo_url.clone();
                                            let has_logo = logo.is_some();
                                            rsx! {
                                                button {
                                                    key: "wnw-{nid}",
                                                    class: if has_logo { "cw-brand-logo-chip has-logo network" } else { "cw-brand-logo-chip network" },
                                                    title: "Network · {nname}",
                                                    onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Network {
                                                        id: nid,
                                                        name: nname.clone(),
                                                    }),
                                                    if let Some(lg) = logo {
                                                        img { class: "cw-brand-logo-img", src: "{lg}", alt: "{nw.name}", loading: "lazy" }
                                                    } else {
                                                        span { class: "cw-brand-logo-fallback", "{nw.name}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    for st in det.studios.iter().take(4) {
                                        {
                                            let sid = st.id;
                                            let sname = st.name.clone();
                                            let logo = st.logo_url.clone();
                                            let has_logo = logo.is_some();
                                            rsx! {
                                                button {
                                                    key: "wst-{sid}",
                                                    class: if has_logo { "cw-brand-logo-chip has-logo studio" } else { "cw-brand-logo-chip studio" },
                                                    title: "Studio · {sname}",
                                                    onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Studio {
                                                        id: sid,
                                                        name: sname.clone(),
                                                    }),
                                                    if let Some(lg) = logo {
                                                        img { class: "cw-brand-logo-img", src: "{lg}", alt: "{st.name}", loading: "lazy" }
                                                    } else {
                                                        span { class: "cw-brand-logo-fallback", "{st.name}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            if !det.directors.is_empty() || det.cast.iter().any(|c| c.id > 0) {
                                div { class: "cw-people-strip",
                                    for dir in det.directors.iter().take(3) {
                                        {
                                            let pid = dir.id;
                                            let pname = dir.name.clone();
                                            let prole = dir.role.clone();
                                            let init = person_initials(&dir.name);
                                            rsx! {
                                                button {
                                                    key: "wdir-{pid}",
                                                    class: "cw-person-pill",
                                                    title: "{prole} · {pname}",
                                                    onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                        id: pid,
                                                        name: pname.clone(),
                                                        prefer_directing: true,
                                                    }),
                                                    div { class: "cw-person-face",
                                                        if let Some(pu) = &dir.profile_url {
                                                            img { src: "{pu}", alt: "{dir.name}", loading: "lazy" }
                                                        } else {
                                                            span { class: "cw-person-init", "{init}" }
                                                        }
                                                    }
                                                    div { class: "cw-person-copy",
                                                        span { class: "cw-person-name truncate", "{dir.name}" }
                                                        span { class: "cw-person-role truncate", "{dir.role}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    for actor in det.cast.iter().filter(|c| c.id > 0).take(8) {
                                        {
                                            let aid = actor.id;
                                            let aname = actor.name.clone();
                                            let init = person_initials(&actor.name);
                                            rsx! {
                                                button {
                                                    key: "wact-{aid}",
                                                    class: "cw-person-pill",
                                                    title: "{aname}",
                                                    onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                        id: aid,
                                                        name: aname.clone(),
                                                        prefer_directing: false,
                                                    }),
                                                    div { class: "cw-person-face",
                                                        if let Some(pu) = &actor.profile_url {
                                                            img { src: "{pu}", alt: "{actor.name}", loading: "lazy" }
                                                        } else {
                                                            span { class: "cw-person-init", "{init}" }
                                                        }
                                                    }
                                                    div { class: "cw-person-copy",
                                                        span { class: "cw-person-name truncate", "{actor.name}" }
                                                        if !actor.character.is_empty() {
                                                            span { class: "cw-person-role truncate", "{actor.character}" }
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

                    // Clean Hairline Tabs: Komentar | Serupa
                    div { class: "cw-tabs",
                        button {
                            class: if active_tab() == WatchPageTab::Comments { "cw-tab active" } else { "cw-tab" },
                            onclick: move |_| active_tab.set(WatchPageTab::Comments),
                            if watch_comments.is_empty() {
                                "Komentar Berdua"
                            } else {
                                "Komentar Berdua ({watch_comments.len()})"
                            }
                        }
                        if item.media_type != CinemaMediaType::Movie {
                            button {
                                class: if active_tab() == WatchPageTab::Related { "cw-tab active" } else { "cw-tab" },
                                onclick: move |_| active_tab.set(WatchPageTab::Related),
                                "Tontonan Serupa"
                            }
                        }
                    }

                    div { class: "cw-tab-body anim-enter",
                        match active_tab() {
                            WatchPageTab::Related if item.media_type != CinemaMediaType::Movie => rsx! {
                                if watch_related.is_empty() {
                                    div { style: "padding:18px 0;color:var(--muted-ink);font-size:13px;",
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
                                                                img { src: "{p}", loading: "lazy", decoding: "async" }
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
                                {
                                    let item_cm_enter = item_for_comment.clone();
                                    let item_cm_btn = item_for_comment.clone();
                                    rsx! {
                                        div { style: "display:flex;flex-direction:column;gap:14px;",
                                            div { class: "cw-comment-composer",
                                                if let Some(me) = (state.profile)() {
                                                    img {
                                                        src: state.chibi_url(me, &(state.my_mood)()),
                                                        class: "cw-composer-avatar",
                                                    }
                                                }
                                                input {
                                                    class: "cw-comment-input",
                                                    placeholder: "Tulis catatan atau reaksi berdua untuk tontonan ini...",
                                                    value: "{watch_comment_draft}",
                                                    oninput: move |ev| watch_comment_draft.set(ev.value()),
                                                    onkeydown: move |ev| {
                                                        ev.stop_propagation();
                                                        if ev.key() == Key::Enter {
                                                            ev.prevent_default();
                                                            let txt = watch_comment_draft().trim().to_owned();
                                                            if txt.is_empty() { return; }
                                                            let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                                            let target = item_cm_enter.clone();
                                                            watch_comment_draft.set(String::new());
                                                            spawn(async move {
                                                                if let Ok(row) = supa.insert_cinema_comment(me, &target, &txt).await {
                                                                    state.cinema_watch_comments.write().insert(0, row.clone());
                                                                    state.latest_comments.write().insert(0, row);
                                                                }
                                                            });
                                                        }
                                                    },
                                                }
                                                button {
                                                    class: "btn-primary",
                                                    style: "height:32px;padding:0 14px;border-radius:999px;font-size:12.5px;",
                                                    onclick: move |_| {
                                                        let txt = watch_comment_draft().trim().to_owned();
                                                        if txt.is_empty() { return; }
                                                        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                                        let target = item_cm_btn.clone();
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
                                                div { style: "padding:12px 0;color:var(--muted-ink);font-size:13px;",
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
                                                                span { style: "font-size:13px;color:var(--ink);line-height:1.48;", "{c.body}" }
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

            // Right Live Sidebar: Refined Episode Rail (TV/Anime) OR Up Next Related (Movies)
            if !is_fullscreen {
                aside { class: "cw-side-rail cw-snap-4",
                        if item.media_type != CinemaMediaType::Movie {
                            div { class: "cw-side-head",
                                div { style: "display:flex;align-items:baseline;gap:8px;",
                                    span { class: "cw-side-title", "Daftar Episode" }
                                    span { class: "cw-side-count tnum", "{watch_episodes.len()} ep" }
                                }
                                if seasons_list.len() > 1 {
                                    div { class: "cw-season-pills",
                                        for s_num in seasons_list.iter().copied() {
                                            {
                                                let tid_opt = item.tmdb_id;
                                                rsx! {
                                                    button {
                                                        key: "s-{s_num}",
                                                        class: if watch_season == s_num { "cw-season-chip active tnum" } else { "cw-season-chip tnum" },
                                                        onclick: move |_| {
                                                            state.cinema_watch_season.set(s_num);
                                                            let cur_grp = active_ep_group_id();
                                                            if !cur_grp.is_empty()
                                                                && let Some((_, _, geps)) =
                                                                    active_ep_group_seasons()
                                                                        .iter()
                                                                        .find(|(sn, _, _)| *sn == s_num)
                                                            {
                                                                state.cinema_watch_episodes.set(geps.clone());
                                                                return;
                                                            }
                                                            if let Some(tid) = tid_opt {
                                                                let tmdb = (state.tmdb)();
                                                                spawn(async move {
                                                                    if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                                        state.cinema_watch_episodes.set(eps);
                                                                    }
                                                                });
                                                            }
                                                        },
                                                        "S{s_num}"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                {
                                    let ep_groups = watch_detail
                                        .as_ref()
                                        .map(|d| d.episode_groups.clone())
                                        .unwrap_or_default();
                                    let tid_grp = item.tmdb_id;
                                    rsx! {
                                        if !ep_groups.is_empty() {
                                            div { class: "cw-order-row",
                                                span { class: "cw-order-label", "Urutan" }
                                                select {
                                                    class: "cw-order-select",
                                                    title: "Pilih standar urutan episode (TMDB / Max / DVD PAL / iTunes)",
                                                    value: "{active_ep_group_id()}",
                                                    onchange: move |ev| {
                                                        let gid = ev.value();
                                                        active_ep_group_id.set(gid.clone());
                                                        let target_s = (state.cinema_watch_season)();
                                                        let tmdb = (state.tmdb)();
                                                        if gid.is_empty() {
                                                            active_ep_group_seasons.set(Vec::new());
                                                            if let Some(tid) = tid_grp {
                                                                spawn(async move {
                                                                    if let Ok(eps) = tmdb.fetch_season_episodes(tid, target_s).await {
                                                                        state.cinema_watch_episodes.set(eps);
                                                                        state.show_toast("Urutan episode: TMDB Default");
                                                                    }
                                                                });
                                                            }
                                                        } else {
                                                            spawn(async move {
                                                                if let Ok(seasons_data) = tmdb.fetch_episode_group_seasons(&gid).await {
                                                                    let picked = seasons_data
                                                                        .iter()
                                                                        .find(|(sn, _, _)| *sn == target_s)
                                                                        .or_else(|| seasons_data.first())
                                                                        .map(|(_, _, eps)| eps.clone())
                                                                        .unwrap_or_default();
                                                                    active_ep_group_seasons.set(seasons_data);
                                                                    if !picked.is_empty() {
                                                                        state.cinema_watch_episodes.set(picked);
                                                                        state.show_toast("Urutan daftar episode diperbarui");
                                                                    }
                                                                }
                                                            });
                                                        }
                                                    },
                                                    option { value: "", "TMDB (Airdate)" }
                                                    for grp in ep_groups.iter() {
                                                        option {
                                                            key: "egrp-{grp.id}",
                                                            value: "{grp.id}",
                                                            "{grp.name}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            div {
                                class: "cw-side-list",
                                if watch_episodes.is_empty() {
                                    if watch_episodes_loading {
                                        for si in 0..5 {
                                            div { key: "skel-ep-{si}", class: "cw-side-ep", style: "pointer-events:none;",
                                                div { class: "skel-block", style: "width:118px;height:66px;border-radius:8px;flex-shrink:0;" }
                                                div { style: "flex:1;display:flex;flex-direction:column;gap:6px;padding-top:4px;",
                                                    div { class: "skel-block", style: "width:78%;height:12px;border-radius:4px;" }
                                                    div { class: "skel-block", style: "width:54%;height:10px;border-radius:4px;" }
                                                }
                                            }
                                        }
                                    } else {
                                        div { style: "padding:14px 4px;color:var(--muted-ink);font-size:12.5px;",
                                            "Daftar episode belum tersedia di katalog TMDB."
                                        }
                                    }
                                }
                                for (ep_idx, ep) in watch_episodes.iter().enumerate() {
                                    {
                                        let is_cur = item.season == ep.season_number && item.episode == ep.episode_number;
                                        let mut next_ep = item.clone();
                                        next_ep.season = ep.season_number;
                                        next_ep.episode = ep.episode_number;
                                        next_ep.start_at_seconds = 0.0;
                                        let ep_cls = if is_cur {
                                            "cw-side-ep ep-collide-in active"
                                        } else {
                                            "cw-side-ep ep-collide-in"
                                        };
                                        rsx! {
                                            button {
                                                key: "wep-{item.tmdb_id.unwrap_or(0)}-{watch_season}-{theater_anim_tok}-{ep.id}",
                                                class: "{ep_cls}",
                                                style: "--ep-i:{ep_idx};",
                                                onclick: move |_| {
                                                    state.cinema_consecutive_binge_eps.set(0);
                                                    state.open_cinema_player(next_ep.clone(), true);
                                                },
                                                div { class: "cw-side-thumb",
                                                    if let Some(st) = &ep.still_url {
                                                        img { src: "{st}", loading: "lazy", decoding: "async" }
                                                    }
                                                    if is_cur {
                                                        div { class: "cw-side-playing-badge",
                                                            EqualizerBarsSvg { size: 13 }
                                                        }
                                                    } else {
                                                        span { class: "cw-side-ep-num tnum", "{ep.episode_number}" }
                                                        span { class: "cw-side-hover-play",
                                                            SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                                        }
                                                    }
                                                }
                                                div { class: "cw-side-ep-meta",
                                                    div { class: "cw-side-ep-top",
                                                        span {
                                                            class: if is_cur { "cw-side-ep-title active truncate" } else { "cw-side-ep-title truncate" },
                                                            "{ep.name}"
                                                        }
                                                        if let Some(rt) = ep.runtime {
                                                            span { class: "cw-side-ep-dur tnum", "{rt}m" }
                                                        }
                                                    }
                                                    span { class: "cw-side-ep-desc clamp-2", "{ep.overview}" }
                                                    if is_cur {
                                                        span { class: "cw-side-now-tag", "Sedang diputar" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            // GogoFlix Franchise Collection Panel (e.g. Jumanji, Spider-Man, Dune, Harry Potter)
                            if watch_collection.len() > 1 {
                                div { class: "cw-side-head",
                                    span { class: "cw-side-title truncate",
                                        "{watch_detail.as_ref().and_then(|d| d.collection_name.as_deref()).unwrap_or(\"Koleksi Film\")}"
                                    }
                                    span { class: "cw-side-count tnum", "{watch_collection.len()} film" }
                                }
                                div { class: "cw-side-list cw-collection-list",
                                    for (col_idx, col) in watch_collection.iter().enumerate() {
                                        {
                                            let is_cur = Some(col.tmdb_id) == item.tmdb_id;
                                            let picked = col.clone();
                                            let cls = if is_cur {
                                                "cw-side-ep ep-collide-in active"
                                            } else {
                                                "cw-side-ep ep-collide-in"
                                            };
                                            rsx! {
                                                button {
                                                    key: "scol-{theater_anim_tok}-{col.tmdb_id}",
                                                    class: "{cls}",
                                                    style: "--ep-i:{col_idx};",
                                                    onclick: move |_| {
                                                        if !is_cur {
                                                            state.cinema_consecutive_binge_eps.set(0);
                                                            state.open_cinema_player(picked.to_playback_item(), false);
                                                        }
                                                    },
                                                    div { class: "cw-side-thumb",
                                                        if let Some(u) = col.card_backdrop_url().or_else(|| col.poster_url()) {
                                                            img { src: "{u}", loading: "lazy", decoding: "async" }
                                                        }
                                                        if is_cur {
                                                            div { class: "cw-side-playing-badge",
                                                                EqualizerBarsSvg { size: 13 }
                                                            }
                                                        } else {
                                                            span { class: "cw-side-ep-num tnum", "{col_idx + 1}" }
                                                            span { class: "cw-side-hover-play",
                                                                SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                                            }
                                                        }
                                                    }
                                                    div { class: "cw-side-ep-meta",
                                                        span {
                                                            class: if is_cur { "cw-side-ep-title active truncate" } else { "cw-side-ep-title truncate" },
                                                            "{col.title}"
                                                        }
                                                        span { class: "cw-side-ep-desc tnum",
                                                            if let Some(y) = col.release_year { "{y}" }
                                                            if col.vote_average > 0.0 { " · ★ {col.vote_average:.1}" }
                                                        }
                                                        if is_cur {
                                                            span { class: "cw-side-now-tag", "Sedang diputar" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            div { class: "cw-side-head",
                                span { class: "cw-side-title", "Tontonan Serupa" }
                                span { class: "cw-side-count tnum", "{watch_related.len().min(10)}" }
                            }
                            div { class: "cw-side-list",
                                for (rel_idx, rel) in watch_related.iter().take(10).enumerate() {
                                    {
                                        let picked = rel.clone();
                                        let base_i = if watch_collection.len() > 1 { watch_collection.len() } else { 0 };
                                        rsx! {
                                            button {
                                                key: "srel-{theater_anim_tok}-{rel.tmdb_id}",
                                                class: "cw-side-ep ep-collide-in",
                                                style: "--ep-i:{base_i + rel_idx};",
                                                onclick: move |_| {
                                                    state.cinema_consecutive_binge_eps.set(0);
                                                    state.open_cinema_player(picked.to_playback_item(), false);
                                                },
                                                div { class: "cw-side-thumb",
                                                    if let Some(u) = rel.card_backdrop_url().or_else(|| rel.poster_url()) {
                                                        img { src: "{u}", loading: "lazy", decoding: "async" }
                                                    }
                                                    span { class: "cw-side-hover-play",
                                                        SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                                    }
                                                }
                                                div { class: "cw-side-ep-meta",
                                                    span { class: "cw-side-ep-title truncate", "{rel.title}" }
                                                    span { class: "cw-side-ep-desc tnum",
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

            // YouTube-Style Ambient Blurred Theater Backdrop Band (placed AFTER child 0 so iframe NEVER remounts!)
            if is_theater && !is_fullscreen {
                div { class: "cw-theater-backdrop",
                    if let Some(bg) = watch_detail
                        .as_ref()
                        .and_then(|d| d.backdrop_url.clone())
                        .or_else(|| item.backdrop_url())
                        .or_else(|| item.poster_url())
                    {
                        img { class: "cw-theater-ambient-img", src: "{bg}", alt: "" }
                    }
                    div { class: "cw-theater-ambient-scrim" }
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
                        rail_id,
                        item: item.clone(),
                        on_select,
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
fn TitledBackdropCard(
    rail_id: &'static str,
    item: CinemaCatalogItem,
    on_select: EventHandler<CinemaCatalogItem>,
) -> Element {
    let mut state = use_context::<AppState>();

    let art = state
        .card_artworks
        .read()
        .get(&(item.media_type, item.tmdb_id))
        .cloned();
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

    rsx! {
        div {
            class: "atv-16x9-card clean-rest",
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
                let next_gen = state.cinema_portal_gen.peek().wrapping_add(1);
                state.cinema_portal_gen.set(next_gen);
                let dom_id = card_dom_hover.clone();
                let it = item_hover.clone();
                spawn(async move {
                    // Step 1 dwell (~340ms): prevents accidental expansion while cursor sweeps across rows
                    tokio::time::sleep(std::time::Duration::from_millis(340)).await;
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

                    // Silent background preload of trailer + age certification + runtime/seasons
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

                    // Tactile Christmas snow puff off card ridge on Step 1 lift
                    let _ = document::eval(&format!(
                        "window.__saveroBurstSnowAtRect && window.__saveroBurstSnowAtRect({left:.1},{top:.1},{width:.1});"
                    ));

                    // Mount shared floating portal in Step 1 (background trailer loads transparently at opacity:0)
                    state.cinema_portal.set(Some(CinemaPortalState {
                        item: it.clone(),
                        mode: CinemaPortalMode::HoverStep1,
                        card_left: left,
                        card_top: top,
                        card_width: width,
                        card_height: height,
                        viewport_w: vw,
                        viewport_h: vh,
                        trailer_muted: true,
                        hover_generation: next_gen,
                    }));

                    // Step 2 (~420ms later -> ~760ms total): expand trailer upward & unfold Netflix Metadata Drawer!
                    tokio::time::sleep(std::time::Duration::from_millis(420)).await;
                    if *state.cinema_portal_gen.peek() != next_gen {
                        return;
                    }
                    let can_promote = state.cinema_portal.peek().as_ref().is_some_and(|p| {
                        p.hover_generation == next_gen && p.mode == CinemaPortalMode::HoverStep1
                    });
                    if can_promote && let Some(p) = state.cinema_portal.write().as_mut() {
                        p.mode = CinemaPortalMode::HoverStep2;
                    }
                });
            },
            onmouseleave: move |_| {
                // Cancel pending Step 1 dwell if portal hasn't mounted over this card yet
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
                    img { class: "atv-16x9-img", src: "{img_u}", loading: "lazy", decoding: "async" }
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

/// Shared Continuous-Trailer Portal handling BOTH:
/// 1) 2-Step Netflix Hover Card (`HoverStep1` -> `HoverStep2` at exact card rect, zero clipping inside `.atv-rail`!)
/// 2) Netflix Floating Preview Modal (`PreviewModal` matching Image 5: continuous trailer + Logo + Actions +
///    2-column info + Episodes w/ Season Dropdown for Series/Anime OR More Like This 3-col grid for Movies!)
/// Because the YouTube `<iframe key="shared-yt-{yt}">` stays mounted across Step 1 -> Step 2 -> Modal,
/// the trailer plays continuously from the exact same second with ZERO black screen and ZERO reload!
#[component]
fn CinemaContinuousPortal(on_toggle_list: EventHandler<CinemaCatalogItem>) -> Element {
    let mut state = use_context::<AppState>();
    let mut selected_season = use_signal(|| 1i32);
    let mut season_episodes = use_signal(Vec::<CinemaEpisodeItem>::new);
    let mut hydrated_modal_tid = use_signal(|| 0i64);
    let mut comment_draft = use_signal(String::new);

    let portal_opt = (state.cinema_portal)();
    let portal_tid_track = portal_opt.as_ref().map(|p| p.item.tmdb_id).unwrap_or(0);
    use_effect(use_reactive!(|(portal_tid_track,)| {
        let _ = portal_tid_track;
        let _ = document::eval(
            "var s=document.getElementById('nf-portal-media-stage');if(s){s.classList.remove('trailer-ready');}",
        );
    }));
    let detail_opt = (state.detail_modal)();
    let detail_related = (state.detail_related)();
    let detail_comments = (state.detail_comments)();

    // Sync seasons/episodes cleanly whenever PreviewModal hydrates a new title
    let det_tid = detail_opt.as_ref().map(|d| d.tmdb_id).unwrap_or(0);
    let det_ep_count = detail_opt.as_ref().map(|d| d.episodes.len()).unwrap_or(0);
    let det_first_s = detail_opt
        .as_ref()
        .and_then(|d| d.seasons.first().copied())
        .unwrap_or(1);
    let det_eps_snap = detail_opt
        .as_ref()
        .map(|d| d.episodes.clone())
        .unwrap_or_default();
    let det_is_tv = detail_opt
        .as_ref()
        .is_some_and(|d| d.media_type != CinemaMediaType::Movie);

    use_effect(use_reactive!(|(det_tid, det_ep_count, det_first_s)| {
        if det_tid == 0 {
            hydrated_modal_tid.set(0);
            season_episodes.set(Vec::new());
            return;
        }
        if hydrated_modal_tid() != det_tid {
            hydrated_modal_tid.set(det_tid);
            selected_season.set(det_first_s);
            season_episodes.set(det_eps_snap.clone());
            if det_ep_count == 0 && det_is_tv {
                let tmdb = (state.tmdb)();
                spawn(async move {
                    if let Ok(eps) = tmdb.fetch_season_episodes(det_tid, det_first_s).await
                        && hydrated_modal_tid.try_read().is_ok_and(|g| *g == det_tid)
                        && let Ok(mut guard) = season_episodes.try_write()
                    {
                        *guard = eps;
                    }
                });
            }
        } else if det_ep_count > 0 && season_episodes().is_empty() {
            selected_season.set(det_first_s);
            season_episodes.set(det_eps_snap.clone());
        }
    }));

    let Some(portal) = portal_opt else {
        return rsx! {};
    };

    let item = portal.item.clone();
    let mode = portal.mode;
    let is_modal = mode == CinemaPortalMode::PreviewModal;
    let is_step2 = mode == CinemaPortalMode::HoverStep2;
    let is_muted = portal.trailer_muted;

    let art = state
        .card_artworks
        .read()
        .get(&(item.media_type, item.tmdb_id))
        .cloned();
    let det_ref = detail_opt
        .as_ref()
        .filter(|d| d.tmdb_id == item.tmdb_id && d.media_type == item.media_type);

    let poster_bg = if is_modal {
        det_ref
            .and_then(|d| d.backdrop_url.clone())
            .or_else(|| item.backdrop_url())
            .or_else(|| art.as_ref().and_then(|a| a.titled_backdrop_url.clone()))
            .or_else(|| item.poster_url())
    } else {
        item.titled_backdrop_url
            .clone()
            .or_else(|| art.as_ref().and_then(|a| a.titled_backdrop_url.clone()))
            .or_else(|| item.card_backdrop_url())
    };
    let logo_url = det_ref
        .and_then(|d| d.logo_url.clone())
        .or_else(|| item.logo_url.clone())
        .or_else(|| art.as_ref().and_then(|a| a.logo_url.clone()));
    let trailer_key = det_ref
        .and_then(|d| d.trailer_youtube_key.clone())
        .or_else(|| item.trailer_youtube_key.clone())
        .or_else(|| art.as_ref().and_then(|a| a.trailer_youtube_key.clone()));
    let cert_badge = det_ref
        .and_then(|d| d.certification.clone())
        .or_else(|| art.as_ref().and_then(|a| a.certification.clone()));
    let runtime_min = det_ref
        .and_then(|d| d.runtime_minutes)
        .or_else(|| art.as_ref().and_then(|a| a.runtime_minutes));
    let seasons_cnt = det_ref
        .and_then(|d| d.total_seasons)
        .or_else(|| art.as_ref().and_then(|a| a.seasons_count));
    let duration_badge = if item.media_type != CinemaMediaType::Movie {
        seasons_cnt
            .filter(|&s| s > 0)
            .map(|s| format!("{s} Season"))
            .unwrap_or_else(|| item.media_type.label().to_owned())
    } else if let Some(m) = runtime_min.filter(|&m| m > 0) {
        if m >= 60 {
            format!("{}j {}m", m / 60, m % 60)
        } else {
            format!("{m}m")
        }
    } else {
        "Film".to_owned()
    };

    let pref_g: Vec<i32> = state
        .my_list
        .read()
        .iter()
        .flat_map(|m| m.genre_ids.iter().copied())
        .collect();
    let cur_mood = (state.cinema_selected_mood)()
        .unwrap_or_else(|| CinemaMoodPreset::from_couple_mood_slug(&state.my_mood.read()));
    let match_pct = compute_couple_match_pct(&item, &pref_g, Some(cur_mood));
    let mood_tags = derive_mood_tags(&item);
    let in_list = state
        .my_list
        .read()
        .iter()
        .any(|m| m.tmdb_id == item.tmdb_id && m.media_type == item.media_type);

    // Clamp hover portal cleanly inside viewport so edge cards NEVER clip offscreen!
    let target_w = if is_step2 {
        (portal.card_width * 1.24).clamp(336.0, 384.0)
    } else {
        portal.card_width.max(260.0)
    };
    let center_x = portal.card_left + portal.card_width * 0.5;
    let clamped_left =
        (center_x - target_w * 0.5).clamp(18.0, (portal.viewport_w - target_w - 18.0).max(18.0));
    let est_h = if is_step2 {
        target_w * 9.0 / 16.0 + 132.0
    } else {
        portal.card_height
    };
    let lift_y = if is_step2 { 28.0 } else { 4.0 };
    let clamped_top =
        (portal.card_top - lift_y).clamp(62.0, (portal.viewport_h - est_h - 18.0).max(62.0));

    let shell_style = if is_modal {
        String::new()
    } else {
        format!("left:{clamped_left:.1}px;top:{clamped_top:.1}px;width:{target_w:.1}px;")
    };
    let is_closing = (state.cinema_portal_closing)();
    let shell_cls = match (mode, is_closing) {
        (CinemaPortalMode::HoverStep1, _) => "nf-portal-shell is-step1",
        (CinemaPortalMode::HoverStep2, _) => "nf-portal-shell is-step2",
        (CinemaPortalMode::PreviewModal, true) => "nf-portal-shell is-modal is-closing",
        (CinemaPortalMode::PreviewModal, false) => "nf-portal-shell is-modal",
    };

    let item_play = {
        let mut pb = item.to_playback_item();
        if let Some(d) = det_ref {
            pb.imdb_id = d.imdb_id.clone();
            pb.total_seasons = d.total_seasons;
            pb.total_episodes = d.total_episodes;
            pb.season = selected_season().max(1);
        }
        pb
    };
    let item_play_media = item_play.clone();
    let item_play_drawer = item_play.clone();
    let item_play_together = item_play.clone();
    let item_play_together_drawer = item_play.clone();
    let item_for_expand_drawer = item.clone();
    let item_for_ml = item.clone();
    let item_for_ml_drawer = item.clone();
    let item_for_share = item.clone();
    let item_for_comment = item_play.clone();
    let item_tid = item.tmdb_id;
    let mood_tags_share = mood_tags.join(", ");
    let det_title = det_ref
        .map(|d| d.title.as_str())
        .unwrap_or(&item.title)
        .to_owned();
    let det_overview = det_ref
        .map(|d| d.overview.as_str())
        .filter(|s| !s.is_empty())
        .unwrap_or(&item.overview)
        .to_owned();
    let det_genres: Vec<String> = det_ref
        .map(|d| d.genres.clone())
        .filter(|g| !g.is_empty())
        .or_else(|| art.as_ref().map(|a| a.genres.clone()))
        .unwrap_or_default();
    let det_cast = det_ref.map(|d| d.cast.clone()).unwrap_or_default();
    let det_directors = det_ref.map(|d| d.directors.clone()).unwrap_or_default();
    let det_studios = det_ref.map(|d| d.studios.clone()).unwrap_or_default();
    let det_networks = det_ref.map(|d| d.networks.clone()).unwrap_or_default();
    let det_seasons = det_ref
        .map(|d| d.seasons.clone())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            if item.media_type != CinemaMediaType::Movie {
                vec![1]
            } else {
                Vec::new()
            }
        });
    let det_year = det_ref.and_then(|d| d.release_year).or(item.release_year);
    let yt_attr = trailer_key.as_deref().unwrap_or("");

    rsx! {
        div {
            class: if is_modal {
                if is_closing { "nf-portal-layer modal-open is-closing" } else { "nf-portal-layer modal-open" }
            } else {
                "nf-portal-layer"
            },
            tabindex: if is_modal { "0" } else { "-1" },
            onkeydown: move |ev| {
                if is_modal && ev.key() == Key::Escape {
                    state.close_cinema_portal_animated();
                }
            },
            onclick: move |_| {
                if is_modal {
                    state.close_cinema_portal_animated();
                }
            },
            div {
                class: "{shell_cls}",
                style: "{shell_style}",
                onclick: move |ev| ev.stop_propagation(),
                onmouseleave: move |_| {
                    if !is_modal {
                        let next_gen = state.cinema_portal_gen.peek().wrapping_add(1);
                        state.cinema_portal_gen.set(next_gen);
                        state.cinema_portal.set(None);
                    }
                },

                // ONE persistent 16:9 Trailer / Artwork Stage (iframe NEVER unmounts across Step 1 -> Step 2 -> Modal!)
                // Authentic Netflix Desktop behavior: clicking the Hover Step 2 video plays directly,
                // while ONLY clicking the `⌄` chevron opens the Floating Preview Modal!
                div {
                    id: "nf-portal-media-stage",
                    class: "nf-portal-media",
                    "data-yt-vid": "{yt_attr}",
                    onclick: move |_| {
                        if !is_modal {
                            let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                            state.cinema_consecutive_binge_eps.set(0);
                            state.open_cinema_player(item_play_media.clone(), false);
                        }
                    },
                    if let Some(bg) = &poster_bg {
                        img { class: "nf-portal-bg", src: "{bg}", alt: "{det_title}" }
                    }
                    if let Some(yt) = &trailer_key {
                        iframe {
                            key: "shared-yt-{yt}",
                            id: "yt-shared-portal-trailer",
                            class: "nf-portal-yt-iframe",
                            src: "{state.yt_trailer_url(yt, true, 0)}",
                            allow: "autoplay; encrypted-media",
                        }
                    }
                    div { class: if is_modal { "nf-portal-scrim modal" } else { "nf-portal-scrim" } }

                    if is_modal {
                        button {
                            class: "nf-modal-close-btn",
                            title: "Tutup (Esc)",
                            onclick: move |ev| {
                                ev.stop_propagation();
                                state.close_cinema_portal_animated();
                            },
                            SvgIcon { path: ICON_CLOSE, size: 17 }
                        }

                        // Image 5 Hero Lockup: Logo + Action Row + Bottom-Right Mute
                        div { class: "nf-modal-hero-lockup",
                            if let Some(logo) = &logo_url {
                                img { class: "nf-modal-logo", src: "{logo}", alt: "{det_title}" }
                            } else {
                                h2 { class: "nf-modal-title", "{det_title}" }
                            }

                            div { class: "nf-modal-hero-actions",
                                button {
                                    class: "atv-btn-white",
                                    style: "height:40px;padding:0 22px;font-size:14px;border-radius:8px;",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.open_cinema_player(item_play.clone(), false);
                                    },
                                    SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                    span { if item.media_type != CinemaMediaType::Movie { "Putar Episode" } else { "Putar" } }
                                }
                                button {
                                    class: "nf-together-cta",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                        state.play_couple_chime();
                                        state.open_cinema_player(item_play_together.clone(), true);
                                    },
                                    SvgIcon { path: ICON_USERS, size: 15 }
                                    span { "Nonton Bareng" }
                                }
                                button {
                                    class: "nf-circle-action",
                                    title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        on_toggle_list.call(item_for_ml.clone());
                                    },
                                    MorphPlusCheckSvg { checked: in_list, size: 16 }
                                }
                                button {
                                    class: "nf-circle-action",
                                    title: "Bagikan ke Chat Pasangan",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                        let tid = ChatThreadKind::Partner.db_thread_id(me);
                                        let card = ChatRichCard {
                                            kind: "cinema_share".to_owned(),
                                            kicker_left: "Rekomendasi Sinema".to_owned(),
                                            kicker_right: Some(item_for_share.media_type.label().to_owned()),
                                            title: item_for_share.title.clone(),
                                            subtitle: format!("{:.1} · {mood_tags_share}", item_for_share.vote_average),
                                            action_label: Some("Buka di Cinema".to_owned()),
                                            action_target: Some(format!("cinema_share|{}|{}", item_for_share.media_type.as_str(), item_for_share.tmdb_id)),
                                            action_url: item_for_share.backdrop_url(),
                                            cinema_movies: None,
                                        };
                                        let body = format!("Bagikan tontonan: {}", item_for_share.title);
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

                    // Bottom-right Mute Circle (shared smoothly between Hover Step 2 & Preview Modal!)
                    if (is_step2 || is_modal) && trailer_key.is_some() {
                        button {
                            class: "nf-portal-mute-btn",
                            title: if is_muted { "Nyalakan suara trailer" } else { "Bisukan trailer" },
                            onclick: move |ev| {
                                ev.stop_propagation();
                                let next_m = !is_muted;
                                if let Some(p) = state.cinema_portal.write().as_mut() {
                                    p.trailer_muted = next_m;
                                }
                                let m_str = if next_m { "true" } else { "false" };
                                let _ = document::eval(&format!(
                                    "window.__saveroYtToggleMute && window.__saveroYtToggleMute('yt-shared-portal-trailer', {m_str});"
                                ));
                            },
                            MorphVolumeSvg { muted: is_muted, size: 14 }
                        }
                    }
                }

                // HOVER STEP 2: Compact Netflix Metadata Drawer unfolding smoothly underneath trailer!
                if is_step2 {
                    div { class: "nf-portal-drawer",
                        div { class: "nf-drawer-actions",
                            div { class: "nf-drawer-left",
                                button {
                                    class: "nf-play-circle",
                                    title: "Putar {det_title}",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.open_cinema_player(item_play_drawer.clone(), false);
                                    },
                                    SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                }
                                button {
                                    class: "nf-circle-action sm",
                                    title: if in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        on_toggle_list.call(item_for_ml_drawer.clone());
                                    },
                                    MorphPlusCheckSvg { checked: in_list, size: 14 }
                                }
                                button {
                                    class: "nf-circle-action sm",
                                    title: "Nonton Bareng",
                                    onclick: move |ev| {
                                        ev.stop_propagation();
                                        let _ = document::eval("window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('nf-portal-media-stage');");
                                        state.cinema_consecutive_binge_eps.set(0);
                                        state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                        state.play_couple_chime();
                                        state.open_cinema_player(item_play_together_drawer.clone(), true);
                                    },
                                    SvgIcon { path: ICON_USERS, size: 14 }
                                }
                            }
                            button {
                                class: "nf-circle-action sm nf-expand-btn",
                                title: "Episode & Selengkapnya",
                                onclick: move |ev| {
                                    ev.stop_propagation();
                                    state.open_cinema_detail(item_for_expand_drawer.clone());
                                },
                                SvgIcon { path: ICON_CHEVRON_DOWN, size: 16 }
                            }
                        }

                        div { class: "nf-drawer-meta tnum",
                            span { class: "atv-match-pct", "{match_pct}% Cocok" }
                            if let Some(cert) = &cert_badge {
                                span { class: "nf-cert-box", "{cert}" }
                            }
                            span { class: "nf-meta-dur", "{duration_badge}" }
                            span { class: "nf-hd-box", "HD" }
                        }

                        div { class: "nf-drawer-tags",
                            for (idx, tag) in mood_tags.iter().enumerate() {
                                if idx > 0 {
                                    span { class: "nf-tag-dot", "·" }
                                }
                                span { "{tag}" }
                            }
                        }
                    }
                }

                // PREVIEW MODAL (Image 5): 2-Column Netflix Info + Episodes Dropdown / More Like This + Comments!
                if is_modal {
                    div { class: "nf-modal-body",
                        // 2-Column Info Grid
                        div { class: "nf-modal-info-grid",
                            div { class: "nf-modal-info-left",
                                div { class: "nf-modal-meta-row tnum",
                                    span { class: "atv-match-pct", "{match_pct}% Cocok" }
                                    if let Some(y) = det_year {
                                        span { "{y}" }
                                    }
                                    span { "{duration_badge}" }
                                    span { class: "nf-hd-box", "HD" }
                                    if item.vote_average > 0.0 {
                                        span { style: "display:inline-flex;align-items:center;gap:3px;color:#F6C343;font-weight:600;",
                                            SvgIcon { path: ICON_STAR, size: 11, filled: true, color: "#F6C343".to_owned() }
                                            "{item.vote_average:.1}"
                                        }
                                    }
                                }
                                if let Some(cert) = &cert_badge {
                                    div { class: "nf-modal-cert-row",
                                        span { class: "nf-cert-box", "{cert}" }
                                        if !det_genres.is_empty() {
                                            span { class: "nf-cert-note", "{det_genres.iter().take(2).cloned().collect::<Vec<_>>().join(\", \")}" }
                                        }
                                    }
                                }
                                if !det_overview.is_empty() {
                                    p { class: "nf-modal-overview", "{det_overview}" }
                                }
                            }

                            div { class: "nf-modal-info-right",
                                if !det_cast.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Pemeran: " }
                                        for (ci, c) in det_cast.iter().take(4).enumerate() {
                                            {
                                                let cid = c.id;
                                                let cname = c.name.clone();
                                                rsx! {
                                                    span { key: "mkv-c-{ci}-{cid}",
                                                        if ci > 0 { span { class: "nf-meta-k", ", " } }
                                                        if cid > 0 {
                                                            button {
                                                                class: "nf-meta-link",
                                                                onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                    id: cid,
                                                                    name: cname.clone(),
                                                                    prefer_directing: false,
                                                                }),
                                                                "{c.name}"
                                                            }
                                                        } else {
                                                            span { class: "nf-meta-v", "{c.name}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_directors.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k",
                                            if item.media_type == CinemaMediaType::Movie { "Sutradara: " } else { "Kreator / Sutradara: " }
                                        }
                                        for (di, d) in det_directors.iter().take(3).enumerate() {
                                            {
                                                let did = d.id;
                                                let dname = d.name.clone();
                                                rsx! {
                                                    span { key: "mkv-d-{di}-{did}",
                                                        if di > 0 { span { class: "nf-meta-k", ", " } }
                                                        button {
                                                            class: "nf-meta-link",
                                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                id: did,
                                                                name: dname.clone(),
                                                                prefer_directing: true,
                                                            }),
                                                            "{d.name}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_networks.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Network: " }
                                        for (ni, nw) in det_networks.iter().take(3).enumerate() {
                                            {
                                                let nid = nw.id;
                                                let nname = nw.name.clone();
                                                rsx! {
                                                    span { key: "mkv-n-{ni}-{nid}",
                                                        if ni > 0 { span { class: "nf-meta-k", ", " } }
                                                        button {
                                                            class: "nf-meta-link accent",
                                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Network {
                                                                id: nid,
                                                                name: nname.clone(),
                                                            }),
                                                            "{nw.name}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_studios.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Studio: " }
                                        for (si, st) in det_studios.iter().take(3).enumerate() {
                                            {
                                                let sid = st.id;
                                                let sname = st.name.clone();
                                                rsx! {
                                                    span { key: "mkv-s-{si}-{sid}",
                                                        if si > 0 { span { class: "nf-meta-k", ", " } }
                                                        button {
                                                            class: "nf-meta-link",
                                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Studio {
                                                                id: sid,
                                                                name: sname.clone(),
                                                            }),
                                                            "{st.name}"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if !det_genres.is_empty() {
                                    div { class: "nf-meta-kv",
                                        span { class: "nf-meta-k", "Genre: " }
                                        span { class: "nf-meta-v", "{det_genres.join(\", \")}" }
                                    }
                                }
                                div { class: "nf-meta-kv",
                                    span { class: "nf-meta-k", "Nuansa: " }
                                    span { class: "nf-meta-v", "{mood_tags.join(\", \")}" }
                                }
                            }
                        }

                        // SERIES / ANIME: Authentic Image 5 Episodes Section with Season Dropdown!
                        if item.media_type != CinemaMediaType::Movie {
                            section { class: "nf-modal-section",
                                div { class: "nf-ep-header",
                                    h3 { class: "nf-modal-sec-title", "Episode" }
                                    if det_seasons.len() > 1 {
                                        select {
                                            class: "nf-season-select",
                                            value: "{selected_season()}",
                                            onchange: move |ev| {
                                                if let Ok(s_num) = ev.value().parse::<i32>() {
                                                    selected_season.set(s_num);
                                                    let tmdb = (state.tmdb)();
                                                    let tid = item_tid;
                                                    spawn(async move {
                                                        if let Ok(eps) = tmdb.fetch_season_episodes(tid, s_num).await {
                                                            season_episodes.set(eps);
                                                        }
                                                    });
                                                }
                                            },
                                            for s_num in det_seasons.iter().copied() {
                                                option { key: "ms-{s_num}", value: "{s_num}", "Season {s_num}" }
                                            }
                                        }
                                    } else {
                                        span { class: "nf-season-static tnum", "Season {selected_season()}" }
                                    }
                                }

                                div { class: "nf-ep-subline",
                                    span { "Season {selected_season()}" }
                                    if let Some(cert) = &cert_badge {
                                        span { class: "nf-cert-box", "{cert}" }
                                    }
                                }

                                div { class: "nf-ep-list",
                                    if season_episodes().is_empty() {
                                        div { style: "padding:18px 0;color:var(--muted-ink);font-size:13px;display:flex;align-items:center;gap:8px;",
                                            div { class: "spinner", style: "width:14px;height:14px;" }
                                            span { "Memuat daftar episode..." }
                                        }
                                    }
                                    for ep in season_episodes() {
                                        {
                                            let mut ep_item = item_for_comment.clone();
                                            ep_item.season = ep.season_number;
                                            ep_item.episode = ep.episode_number;
                                            ep_item.start_at_seconds = 0.0;
                                            let ep_row_id = format!("nf-ep-row-{}", ep.id);
                                            let ep_row_click = ep_row_id.clone();
                                            rsx! {
                                                button {
                                                    key: "mep-{ep.id}",
                                                    id: "{ep_row_id}",
                                                    class: "nf-ep-row",
                                                    onclick: move |_| {
                                                        let _ = document::eval(&format!(
                                                            "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('{ep_row_click}');"
                                                        ));
                                                        state.cinema_consecutive_binge_eps.set(0);
                                                        state.open_cinema_player(ep_item.clone(), false);
                                                    },
                                                    span { class: "nf-ep-num tnum", "{ep.episode_number}" }
                                                    div { class: "nf-ep-thumb",
                                                        if let Some(st) = &ep.still_url {
                                                            img { src: "{st}", loading: "lazy", decoding: "async" }
                                                        }
                                                        span { class: "nf-ep-play-badge",
                                                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                                        }
                                                    }
                                                    div { class: "nf-ep-copy",
                                                        div { class: "nf-ep-copy-top",
                                                            span { class: "nf-ep-name truncate", "{ep.name}" }
                                                            if let Some(rt) = ep.runtime {
                                                                span { class: "nf-ep-rt tnum", "{rt}m" }
                                                            }
                                                        }
                                                        p { class: "nf-ep-overview clamp-2", "{ep.overview}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        } else if !detail_related.is_empty() {
                            // MOVIES: Authentic Netflix 3-Column "Tontonan Serupa" Grid
                            section { class: "nf-modal-section",
                                h3 { class: "nf-modal-sec-title", "Tontonan Serupa" }
                                div { class: "nf-more-grid",
                                    for rel in detail_related.iter().take(6) {
                                        {
                                            let rel_pick = rel.clone();
                                            let rel_ml = rel.clone();
                                            let rel_in_list = state.my_list.read().iter().any(|m| m.tmdb_id == rel.tmdb_id);
                                            rsx! {
                                                div {
                                                    key: "mrel-{rel.tmdb_id}",
                                                    class: "nf-more-card",
                                                    onclick: move |_| state.open_cinema_detail(rel_pick.clone()),
                                                    div { class: "nf-more-thumb",
                                                        if let Some(bg) = rel.card_backdrop_url().or_else(|| rel.poster_url()) {
                                                            img { src: "{bg}", loading: "lazy", decoding: "async" }
                                                        }
                                                        span { class: "nf-more-play",
                                                            SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                                        }
                                                    }
                                                    div { class: "nf-more-body",
                                                        div { class: "nf-more-top",
                                                            div { class: "nf-more-meta tnum",
                                                                span { class: "nf-hd-box", "HD" }
                                                                if let Some(y) = rel.release_year { span { "{y}" } }
                                                                span { "★ {rel.vote_average:.1}" }
                                                            }
                                                            button {
                                                                class: "nf-circle-action xs",
                                                                title: if rel_in_list { "Hapus dari My List" } else { "Tambah ke My List" },
                                                                onclick: move |ev| {
                                                                    ev.stop_propagation();
                                                                    on_toggle_list.call(rel_ml.clone());
                                                                },
                                                                MorphPlusCheckSvg { checked: rel_in_list, size: 12 }
                                                            }
                                                        }
                                                        span { class: "nf-more-title truncate", "{rel.title}" }
                                                        p { class: "nf-more-desc clamp-2", "{rel.overview}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Circular Clickable Cast Strip (opens dedicated Actor Page!)
                        if !det_cast.is_empty() {
                            section { class: "nf-modal-section",
                                h3 { class: "nf-modal-sec-title", "Pemeran" }
                                div { class: "atv-cast-rail",
                                    for person in det_cast.iter().take(10) {
                                        {
                                            let pid = person.id;
                                            let pname = person.name.clone();
                                            rsx! {
                                                button {
                                                    key: "mcast-{pid}-{person.name}",
                                                    class: "atv-cast-card clickable",
                                                    title: "Buka profil & filmografi {pname}",
                                                    onclick: move |_| {
                                                        if pid > 0 {
                                                            state.open_cinema_entity(CinemaEntityRoute::Person {
                                                                id: pid,
                                                                name: pname.clone(),
                                                                prefer_directing: false,
                                                            });
                                                        }
                                                    },
                                                    div { class: "atv-cast-photo",
                                                        if let Some(p) = &person.profile_url {
                                                            img { src: "{p}", loading: "lazy", decoding: "async" }
                                                        }
                                                    }
                                                    span { class: "truncate", style: "font-size:12px;font-weight:500;text-align:center;", "{person.name}" }
                                                    span { class: "truncate", style: "font-size:11px;color:var(--muted-ink);text-align:center;", "{person.character}" }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Couple Comments Strip
                        section { class: "nf-modal-section",
                            h3 { class: "nf-modal-sec-title", "Komentar Berdua" }
                            div { style: "display:flex;gap:8px;",
                                input {
                                    class: "text-input",
                                    placeholder: "Tulis catatan atau reaksi tentang tontonan ini...",
                                    value: "{comment_draft}",
                                    oninput: move |ev| comment_draft.set(ev.value()),
                                }
                                button {
                                    class: "btn-primary",
                                    onclick: move |_| {
                                        let txt = comment_draft().trim().to_owned();
                                        if txt.is_empty() { return; }
                                        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                        let target_item = item_for_comment.clone();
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
                                    for c in detail_comments.iter().take(6) {
                                        div {
                                            key: "mdc-{c.id}",
                                            class: "mac-list-row",
                                            style: "justify-content:flex-start;gap:10px;font-size:13px;",
                                            span { style: "font-weight:600;color:var(--accent);flex-shrink:0;", "{c.profile}" }
                                            span { style: "color:var(--ink);", "{c.body}" }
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

/// Dedicated Apple TV × Netflix Entity Discovery Page supporting:
/// - **Actor** (`/person/{id}` -> filmography prioritizing Acting credits)
/// - **Director / Creator** (`/person/{id}` -> filmography prioritizing Directing/Creator credits)
/// - **Production Studio** (`/company/{id}` + `discover/movie?with_companies` + `discover/tv?with_companies`)
/// - **TV Network / Platform** (`/network/{id}` + `discover/tv?with_networks`)
#[component]
fn CinemaEntityPageView(route: CinemaEntityRoute) -> Element {
    let mut state = use_context::<AppState>();
    let mut loading = use_signal(|| true);
    let mut person_detail = use_signal(|| None::<CinemaPersonDetail>);
    let mut org_detail = use_signal(|| None::<CinemaOrgDetail>);
    let mut bio_expanded = use_signal(|| false);
    let mut active_filter = use_signal(|| "all".to_owned());

    let route_key = format!("{route:?}");
    let route_fetch = route.clone();

    use_effect(use_reactive!(|(route_key,)| {
        let _ = route_key;
        let r = route_fetch.clone();
        loading.set(true);
        person_detail.set(None);
        org_detail.set(None);
        bio_expanded.set(false);
        match &r {
            CinemaEntityRoute::Person {
                prefer_directing: true,
                ..
            } => active_filter.set("directing".to_owned()),
            CinemaEntityRoute::Person {
                prefer_directing: false,
                ..
            } => active_filter.set("acting".to_owned()),
            CinemaEntityRoute::Studio { .. } => active_filter.set("all".to_owned()),
            CinemaEntityRoute::Network { .. } => active_filter.set("tv".to_owned()),
        }
        let tmdb = (state.tmdb)();
        spawn(async move {
            match r {
                CinemaEntityRoute::Person { id, .. } => {
                    if let Ok(det) = tmdb.fetch_person_detail(id).await {
                        let mut enrich_pool = det.known_for.clone();
                        enrich_pool.extend(det.acting_credits.iter().take(12).cloned());
                        enrich_pool.extend(det.directing_credits.iter().take(12).cloned());
                        person_detail.set(Some(det));
                        let enriched = tmdb.enrich_catalog_artworks(&enrich_pool, 18).await;
                        if !enriched.is_empty() {
                            state.card_artworks.write().extend(enriched);
                        }
                    }
                }
                CinemaEntityRoute::Studio { id, .. } => {
                    if let Ok(det) = tmdb.fetch_studio_detail(id).await {
                        let mut enrich_pool =
                            det.movies.iter().take(12).cloned().collect::<Vec<_>>();
                        enrich_pool.extend(det.tv_shows.iter().take(12).cloned());
                        org_detail.set(Some(det));
                        let enriched = tmdb.enrich_catalog_artworks(&enrich_pool, 18).await;
                        if !enriched.is_empty() {
                            state.card_artworks.write().extend(enriched);
                        }
                    }
                }
                CinemaEntityRoute::Network { id, .. } => {
                    if let Ok(det) = tmdb.fetch_network_detail(id).await {
                        let enrich_pool = det.tv_shows.iter().take(16).cloned().collect::<Vec<_>>();
                        org_detail.set(Some(det));
                        let enriched = tmdb.enrich_catalog_artworks(&enrich_pool, 16).await;
                        if !enriched.is_empty() {
                            state.card_artworks.write().extend(enriched);
                        }
                    }
                }
            }
            loading.set(false);
        });
    }));

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };
    let toggle_my_list = move |item: CinemaCatalogItem| {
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
    };

    let (kind_badge, fallback_name, kind_icon) = match &route {
        CinemaEntityRoute::Person {
            name,
            prefer_directing: true,
            ..
        } => ("Sutradara / Kreator", name.as_str(), ICON_PERSON),
        CinemaEntityRoute::Person { name, .. } => ("Aktor / Pemeran", name.as_str(), ICON_PERSON),
        CinemaEntityRoute::Studio { name, .. } => ("Studio Produksi", name.as_str(), ICON_STUDIO),
        CinemaEntityRoute::Network { name, .. } => {
            ("Network / Saluran TV", name.as_str(), ICON_NETWORK)
        }
    };

    rsx! {
        div { class: "atv-cinema-shell",
            div { class: "entity-page-scroll stage-fade",
                div { class: "entity-page-inner",
                    header { class: "entity-topbar",
                        button {
                            class: "cw-back-pill",
                            onclick: move |_| state.pop_cinema_entity(),
                            SvgIcon { path: ICON_BACK, size: 15 }
                            span { "Kembali" }
                        }
                        span { class: "entity-kind-pill",
                            SvgIcon { path: kind_icon, size: 13 }
                            span { "{kind_badge}" }
                        }
                    }

                    if loading() && person_detail().is_none() && org_detail().is_none() {
                        div { class: "entity-hero-card",
                            div { class: "skel-block", style: "width:128px;height:128px;border-radius:50%;flex-shrink:0;" }
                            div { style: "flex:1;display:flex;flex-direction:column;gap:10px;",
                                div { class: "skel-block", style: "width:260px;height:28px;border-radius:8px;" }
                                div { class: "skel-block", style: "width:180px;height:14px;border-radius:6px;" }
                                div { class: "skel-block", style: "width:82%;height:14px;border-radius:6px;" }
                            }
                        }
                        div { class: "atv-grid-16x9",
                            for i in 0..8 {
                                div { key: "eskel-{i}", class: "skel-block", style: "aspect-ratio:16/9;border-radius:12px;" }
                            }
                        }
                    } else if let Some(person) = person_detail() {
                        div { class: "entity-hero-card",
                            div { class: "entity-portrait",
                                if let Some(p) = &person.profile_url {
                                    img { src: "{p}", alt: "{person.name}" }
                                } else {
                                    SvgIcon { path: ICON_PERSON, size: 42 }
                                }
                            }
                            div { class: "entity-hero-copy",
                                h1 { class: "entity-title", "{person.name}" }
                                div { class: "entity-meta-row tnum",
                                    span { class: "entity-meta-strong", "{person.known_for_department}" }
                                    if let Some(bd) = &person.birthday {
                                        span { "· Lahir {bd}" }
                                    }
                                    if let Some(pb) = &person.place_of_birth {
                                        span { "· {pb}" }
                                    }
                                    {
                                        let total_credits = person.acting_credits.len() + person.directing_credits.len();
                                        rsx! { span { "· {total_credits} kredit" } }
                                    }
                                }
                                if !person.biography.is_empty() {
                                    p {
                                        class: if bio_expanded() { "entity-bio" } else { "entity-bio clamp-3" },
                                        "{person.biography}"
                                    }
                                    if person.biography.chars().count() > 220 {
                                        button {
                                            class: "cw-synopsis-more",
                                            onclick: move |_| bio_expanded.set(!bio_expanded()),
                                            if bio_expanded() { "Ringkas" } else { "Baca biografi lengkap" }
                                        }
                                    }
                                }
                            }
                        }

                        div { class: "entity-filter-tabs",
                            if !person.directing_credits.is_empty() {
                                button {
                                    class: if active_filter() == "directing" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                    onclick: move |_| active_filter.set("directing".to_owned()),
                                    "Disutradarai / Diciptakan ({person.directing_credits.len()})"
                                }
                            }
                            if !person.acting_credits.is_empty() {
                                button {
                                    class: if active_filter() == "acting" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                    onclick: move |_| active_filter.set("acting".to_owned()),
                                    "Pemeran ({person.acting_credits.len()})"
                                }
                            }
                            button {
                                class: if active_filter() == "movies" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                onclick: move |_| active_filter.set("movies".to_owned()),
                                "Film"
                            }
                            button {
                                class: if active_filter() == "tv" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                onclick: move |_| active_filter.set("tv".to_owned()),
                                "Serial"
                            }
                        }

                        {
                            let list: Vec<CinemaCatalogItem> = match active_filter().as_str() {
                                "directing" => person.directing_credits.clone(),
                                "movies" => {
                                    let mut all = if !person.directing_credits.is_empty()
                                        && matches!(route, CinemaEntityRoute::Person { prefer_directing: true, .. })
                                    {
                                        person.directing_credits.clone()
                                    } else {
                                        person.acting_credits.clone()
                                    };
                                    all.retain(|x| x.media_type == CinemaMediaType::Movie);
                                    all
                                }
                                "tv" => {
                                    let mut all = if !person.directing_credits.is_empty()
                                        && matches!(route, CinemaEntityRoute::Person { prefer_directing: true, .. })
                                    {
                                        person.directing_credits.clone()
                                    } else {
                                        person.acting_credits.clone()
                                    };
                                    all.retain(|x| x.media_type != CinemaMediaType::Movie);
                                    all
                                }
                                _ => {
                                    if person.acting_credits.is_empty() {
                                        person.directing_credits.clone()
                                    } else {
                                        person.acting_credits.clone()
                                    }
                                }
                            };
                            rsx! {
                                if list.is_empty() {
                                    div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                                        "Belum ada judul di kategori ini."
                                    }
                                } else {
                                    div { class: "atv-grid-16x9",
                                        for item in list {
                                            TitledBackdropCard {
                                                key: "ep-{item.media_type.as_str()}-{item.tmdb_id}",
                                                rail_id: "entity-person",
                                                item,
                                                on_select: open_detail,
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else if let Some(org) = org_detail() {
                        div { class: "entity-hero-card org",
                            div { class: "entity-org-logo-box",
                                if let Some(lg) = &org.logo_url {
                                    img { class: "entity-org-logo", src: "{lg}", alt: "{org.name}" }
                                } else {
                                    SvgIcon { path: if org.is_network { ICON_NETWORK } else { ICON_STUDIO }, size: 36 }
                                }
                            }
                            div { class: "entity-hero-copy",
                                h1 { class: "entity-title", "{org.name}" }
                                div { class: "entity-meta-row tnum",
                                    span { class: "entity-meta-strong",
                                        if org.is_network { "Saluran & Platform Penayang (Network)" } else { "Rumah Produksi (Studio)" }
                                    }
                                    if let Some(hq) = &org.headquarters {
                                        span { "· {hq}" }
                                    }
                                    if let Some(oc) = &org.origin_country {
                                        span { "· {oc}" }
                                    }
                                }
                                if !org.description.is_empty() {
                                    p { class: "entity-bio clamp-3", "{org.description}" }
                                }
                            }
                        }

                        if !org.is_network {
                            {
                                let total_org = org.movies.len() + org.tv_shows.len();
                                rsx! {
                                    div { class: "entity-filter-tabs",
                                        button {
                                            class: if active_filter() == "all" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                            onclick: move |_| active_filter.set("all".to_owned()),
                                            "Semua ({total_org})"
                                        }
                                        button {
                                            class: if active_filter() == "movies" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                            onclick: move |_| active_filter.set("movies".to_owned()),
                                            "Film ({org.movies.len()})"
                                        }
                                        button {
                                            class: if active_filter() == "tv" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                            onclick: move |_| active_filter.set("tv".to_owned()),
                                            "Serial ({org.tv_shows.len()})"
                                        }
                                    }
                                }
                            }
                        }

                        {
                            let list: Vec<CinemaCatalogItem> = if org.is_network || active_filter() == "tv" {
                                org.tv_shows.clone()
                            } else if active_filter() == "movies" {
                                org.movies.clone()
                            } else {
                                let mut mixed = Vec::with_capacity(org.movies.len() + org.tv_shows.len());
                                for idx in 0..org.movies.len().max(org.tv_shows.len()) {
                                    if let Some(m) = org.movies.get(idx) { mixed.push(m.clone()); }
                                    if let Some(t) = org.tv_shows.get(idx) { mixed.push(t.clone()); }
                                }
                                mixed
                            };
                            rsx! {
                                if list.is_empty() {
                                    div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                                        "Belum ada katalog tersedia untuk {org.name}."
                                    }
                                } else {
                                    div { class: "atv-grid-16x9",
                                        for item in list {
                                            TitledBackdropCard {
                                                key: "eo-{item.media_type.as_str()}-{item.tmdb_id}",
                                                rail_id: "entity-org",
                                                item,
                                                on_select: open_detail,
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        div { style: "padding:40px 0;color:var(--muted-ink);font-size:13.5px;",
                            "Gagal memuat detail untuk {fallback_name}."
                        }
                    }
                }
            }

            // Keep Continuous Hover Portal & Preview Modal active inside Entity Pages too!
            CinemaContinuousPortal {
                on_toggle_list: toggle_my_list,
            }
        }
    }
}

/// Applies an AI-locked subtitle offset cleanly (including seamless Netflix-overlay takeover
/// when a provider's built-in subtitle is shifted by `>= 0.35s`) and persists to disk cache.
/// Whisper-guided Cross-Episode Auto-Discovery for paired 11m/22m cartoons & misnumbered series:
/// 1. Translates the short spoken Whisper transcript into Indonesian (~150ms) and scans sibling
///    episode slots in the same season in parallel (`TmdbCinemaClient::scan_season_subtitles_for_transcript`).
/// 2. If a strong Indonesian track matches (e.g. Gumball S1:E1 video -> OpenSubtitles S1:E3 IND),
///    or an English track matches (auto-translated cleanly to Indonesian!), locks exact timing via
///    one quick refinement pass, disables the provider's mismatched native subtitle, and lights up
///    the green In-HUD Checkmark pill automatically!
#[allow(clippy::too_many_arguments)]
async fn auto_resolve_cross_episode_subtitle(
    mut state: AppState,
    supa_ai: savero_backend::supabase::SupabaseClient,
    tmdb: savero_backend::tmdb_cinema::TmdbCinemaClient,
    expected_seq: u32,
    audio_b64: String,
    audio_mime: String,
    clip_start: f64,
    clip_dur: f64,
    cur_scale: f64,
    tr_text: String,
) -> bool {
    let Some(cur_item) = state.active_playback.peek().clone() else {
        return false;
    };
    if cur_item.media_type == CinemaMediaType::Movie {
        return false;
    }

    state.cinema_ai_sync_pct.set(76);
    state
        .cinema_auto_sync_status
        .set("Memindai subtitle episode lain...".to_owned());

    let total_eps_hint = state
        .cinema_watch_episodes
        .peek()
        .len()
        .max(cur_item.total_episodes.unwrap_or(24).max(12) as usize)
        as i32;
    let vid_dur = *state.cinema_duration_sec.peek();

    let Some(found) = tmdb
        .scan_season_subtitles_for_transcript(
            &cur_item,
            total_eps_hint,
            vid_dur,
            clip_start,
            &tr_text,
        )
        .await
    else {
        return false;
    };

    if (state.cinema_ai_sync_seq)() != expected_seq {
        return true;
    }

    let src_ep = found.source_episode;
    let (mut final_cues, mut final_track) = (found.cues, found.track);

    // If the best cross-episode match was English, translate it automatically into Indonesian!
    if !found.is_indonesian {
        state.cinema_ai_sync_pct.set(88);
        state
            .cinema_auto_sync_status
            .set(format!("Menerjemahkan Ep {src_ep} → ID..."));
        if let Ok(translated) = tmdb.translate_subtitle_cues_to_id(&final_cues).await
            && !translated.is_empty()
        {
            final_cues = translated;
            final_track.id = format!("ai-auto-id-ep{src_ep}:{}", final_track.id);
            final_track.language_code = "id".to_owned();
            final_track.label = format!("Indonesian · Ep {src_ep} (AI)");
        }
    } else {
        final_track.label = format!("Indonesian · Ep {src_ep} (Auto)");
    }

    if (state.cinema_ai_sync_seq)() != expected_seq {
        return true;
    }

    // Refine the rough sliding-window offset down to frame-exact ±0.05s with the audio we already captured!
    state.cinema_ai_sync_pct.set(94);
    state
        .cinema_auto_sync_status
        .set(format!("Mengunci timing Ep {src_ep}..."));
    let approx_center = (clip_start + found.estimated_offset_sec).max(0.0);
    let refine_cands = build_candidate_cues_window(&final_cues, approx_center, 45.0, 90);
    let refined_offset = if !refine_cands.is_empty()
        && let Ok(resp2) = supa_ai
            .sync_subtitle_with_audio(&audio_b64, &audio_mime, clip_start, clip_dur, &refine_cands)
            .await
        && resp2.status.as_deref() == Some("locked")
        && let Some(raw_off) = resp2.offset_sec
    {
        let intercept = raw_off - clip_start * (cur_scale - 1.0);
        (intercept * 20.0).round() / 20.0
    } else {
        found.estimated_offset_sec
    };

    if (state.cinema_ai_sync_seq)() != expected_seq {
        return true;
    }

    // Install winning cross-episode subtitle, hide mismatched native provider subtitle & lock HUD pill!
    let mut merged = state.external_subs.peek().clone();
    merged.retain(|t| t.id != final_track.id && t.url != final_track.url);
    merged.insert(0, final_track.clone());
    merged.truncate(10);
    state.external_subs.set(merged);

    state.cinema_select_native_sub(-1, "Off");
    state.active_sub_cues.set(final_cues);
    state.selected_sub_id.set(Some(final_track.id));
    state.save_verified_sub_offset(refined_offset, 1.0);
    state.cinema_ai_sync_busy.set(false);
    state.cinema_ai_sync_mismatch.set(false);
    state.cinema_auto_sync_locked.set(true);
    state.cinema_ai_sync_pct.set(100);
    state
        .cinema_auto_sync_status
        .set(format!("Auto Ep {src_ep} ({refined_offset:+.2}s)"));
    state.show_toast(format!(
        "Subtitle cocok otomatis dari Episode {src_ep} ({refined_offset:+.1}s)"
    ));
    true
}

fn apply_locked_ai_sync(mut state: AppState, raw_off: f64, clip_start: f64, cur_scale: f64) {
    let intercept = raw_off - clip_start * (cur_scale - 1.0);
    let rounded = (intercept * 20.0).round() / 20.0;
    state.cinema_auto_sync_locked.set(true);
    state.cinema_ai_sync_pct.set(100);
    state.cinema_ai_sync_mismatch.set(false);
    if (state.selected_sub_id)().is_none() {
        if rounded.abs() >= 0.35 {
            let vtt_cues = (state.cinema_captured_vtt_cues)();
            if !vtt_cues.is_empty() {
                state.save_verified_sub_offset(rounded, cur_scale);
                state.active_sub_cues.set(vtt_cues);
                state
                    .selected_sub_id
                    .set(Some("__ai_synced_native__".to_owned()));
                state
                    .cinema_auto_sync_status
                    .set(format!("Sinkron Audio ({rounded:+.2}s)"));
                state.show_toast(format!("Subtitle disinkronkan ({rounded:+.2}s)"));
            }
        } else {
            state.save_verified_sub_offset(0.0, 1.0);
            state
                .cinema_auto_sync_status
                .set("Sinkron Audio (0.00s)".to_owned());
        }
    } else {
        state.save_verified_sub_offset(rounded, cur_scale);
        state
            .cinema_auto_sync_status
            .set(format!("Sinkron Audio ({rounded:+.2}s)"));
        state.show_toast(format!("Subtitle disinkronkan ({rounded:+.2}s)"));
    }
}

/// Isolated 7-second Hero Carousel leaf so automatic slide changes NEVER re-render Cinema shelves.
#[component]
fn CinemaHeroShowcase(
    slides: Vec<CinemaCatalogItem>,
    seasonal_badge: Option<&'static str>,
    on_detail: EventHandler<CinemaCatalogItem>,
    on_toggle_list: EventHandler<CinemaCatalogItem>,
) -> Element {
    let state = use_context::<AppState>();
    let mut hero_index = use_signal(|| 0usize);
    let mut hero_paused = use_signal(|| false);

    use_future(move || async move {
        loop {
            tokio::time::sleep(std::time::Duration::from_secs(7)).await;
            let is_paused = hero_paused.try_read().is_ok_and(|g| *g);
            if !is_paused
                && state.active_playback.peek().is_none()
                && state.detail_modal.peek().is_none()
                && !*state.cinema_search_open.peek()
                && let Ok(mut idx) = hero_index.try_write()
            {
                *idx = (*idx + 1) % 5;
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
    let hero_logo = h.logo_url.clone().or_else(|| {
        state
            .card_artworks
            .read()
            .get(&(h.media_type, h.tmdb_id))
            .and_then(|a| a.logo_url.clone())
    });

    rsx! {
        section { id: "atv-hero-stage", class: "atv-hero-showcase",
            if let Some(bg) = h.backdrop_url() {
                img {
                    key: "hero-bg-{h.tmdb_id}",
                    class: "atv-hero-img",
                    src: "{bg}",
                    decoding: "async",
                }
            }
            div { class: "atv-hero-scrim" }
            div { class: "atv-hero-bottom-blur" }

            div {
                key: "hero-lock-{h.tmdb_id}",
                class: "atv-hero-lockup anim-enter",
                if let Some(badge) = seasonal_badge {
                    span { class: "atv-seasonal-hero-pill",
                        SvgIcon { path: ICON_SNOWFLAKE, size: 12 }
                        span { "{badge}" }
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
                div { class: "atv-hero-thumbs",
                    for (idx, sl) in slides.iter().enumerate() {
                        {
                            let thumb_u = sl
                                .thumb_backdrop_url()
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
                                        img { src: "{thumb_u}", loading: "lazy", decoding: "async" }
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

/// Isolated Danmaku overlay leaf — zero-copy `.read()` on `cinema_danmaku_rows`, never re-renders player shell.
#[component]
fn CinemaDanmakuOverlay(show_pause_card: bool) -> Element {
    let state = use_context::<AppState>();
    if show_pause_card || !(state.cinema_danmaku_enabled)() {
        return rsx! {};
    }
    let danmaku_rows = state.cinema_danmaku_rows.read();
    if danmaku_rows.is_empty() {
        return rsx! {};
    }
    let cur_sec = (state.cinema_current_sec)();
    let active_danmaku: Vec<(CinemaDanmakuRow, f64, usize)> = danmaku_rows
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
        .collect();

    if active_danmaku.is_empty() {
        return rsx! {};
    }

    rsx! {
        div { class: "danmaku-layer",
            for (dm, progress, lane) in active_danmaku.iter() {
                {
                    let sender = CoupleProfile::from_db(&dm.profile).unwrap_or(CoupleProfile::Savero);
                    let chibi = state.chibi_url(sender, &dm.mood);
                    let left_pct = 102.0 - (*progress * 142.0);
                    let top_pct = 12 + (*lane * 11);
                    let is_savero = sender == CoupleProfile::Savero;
                    rsx! {
                        div {
                            key: "dm-{dm.id}",
                            class: if is_savero { "danmaku-bubble savero" } else { "danmaku-bubble soffie" },
                            style: "top:{top_pct}%;left:{left_pct:.2}%;",
                            img { class: "danmaku-chibi", src: "{chibi}", decoding: "async" }
                            span { class: "danmaku-text", "{dm.body}" }
                        }
                    }
                }
            }
        }
    }
}

/// Isolated authentic Netflix subtitle overlay leaf — zero-copy `.read()` on hundreds of subtitle cues!
#[component]
fn CinemaExternalSubtitleOverlay(show_pause_card: bool, hud_shown: bool) -> Element {
    let state = use_context::<AppState>();
    if show_pause_card || state.selected_sub_id.read().is_none() {
        return rsx! {};
    }
    let cues = state.active_sub_cues.read();
    if cues.is_empty() {
        return rsx! {};
    }
    let cur_sec = (state.cinema_current_sec)();
    let sub_offset = (state.cinema_sub_offset_sec)();
    let sub_scale = (state.cinema_sub_scale)();
    let Some(cue_text) = active_cue_at_linear(&cues, cur_sec, sub_offset, sub_scale) else {
        return rsx! {};
    };
    let sub_inline_css = state.prefs.read().subtitle_appearance.inline_css();
    let lines = format_netflix_lines(cue_text);

    rsx! {
        div {
            class: if hud_shown { "nf-subtitle-overlay hud-lifted" } else { "nf-subtitle-overlay" },
            style: "{sub_inline_css}",
            for (li, spans) in lines.into_iter().enumerate() {
                div { key: "subl-{li}", class: "nf-sub-line",
                    for (si, sp) in spans.into_iter().enumerate() {
                        if sp.italic {
                            em { key: "subs-{li}-{si}", "{sp.text}" }
                        } else {
                            span { key: "subs-{li}-{si}", "{sp.text}" }
                        }
                    }
                }
            }
        }
    }
}

/// Isolated pause-overlay timestamp leaf.
#[component]
fn CinemaPauseTimeSpan() -> Element {
    let state = use_context::<AppState>();
    let cur_sec = (state.cinema_current_sec)();
    rsx! { span { "· {format_mm_ss(cur_sec)}" } }
}

/// Isolated YouTube-inspired luminance gradient scrubber leaf.
#[component]
fn CinemaProScrubber(on_seek: EventHandler<f64>) -> Element {
    let state = use_context::<AppState>();
    let (cur_sec, dur_sec, _buf_sec, pct, buf_pct) = safe_playback_bounds(
        (state.cinema_current_sec)(),
        (state.cinema_duration_sec)(),
        (state.cinema_buffered_sec)(),
    );

    rsx! {
        div {
            class: "pro-scrubber",
            "data-savero-scrubber": "1",
            "data-dur": "{dur_sec:.1}",
            div { class: "pro-scrub-tooltip tnum", "{format_mm_ss(cur_sec)}" }
            div { class: "pro-scrub-track",
                div { class: "pro-scrub-buffered", style: "width:{buf_pct:.2}%;" }
                div { class: "pro-scrub-hover" }
                div { class: "pro-scrub-fill", style: "width:{pct:.2}%;" }
            }
            div { class: "pro-scrub-thumb", style: "left:{pct:.2}%;" }
            input {
                class: "pro-scrub-input",
                r#type: "range",
                min: "0",
                max: "{dur_sec:.1}",
                step: "0.5",
                value: "{cur_sec:.1}",
                oninput: move |ev| {
                    if let Ok(sec) = ev.value().parse::<f64>() {
                        on_seek.call(sec);
                    }
                },
            }
        }
    }
}

/// Isolated playback clock readout leaf (`04:31 / 56:24`).
#[component]
fn CinemaProTimeReadout() -> Element {
    let state = use_context::<AppState>();
    let (cur_sec, dur_sec, _, _, _) = safe_playback_bounds(
        (state.cinema_current_sec)(),
        (state.cinema_duration_sec)(),
        0.0,
    );

    rsx! {
        div { class: "pro-time-readout tnum",
            span { class: "pro-time-cur", "{format_mm_ss(cur_sec)}" }
            span { class: "pro-time-sep", "/" }
            span { class: "pro-time-dur", "{format_mm_ss(dur_sec)}" }
        }
    }
}

/// Weapon #1: Isolated Netflix-authentic Skip Intro / Recap / Preview leaf component.
/// Reads live playback position without forcing `CinemaPlayerWorkspaceView` to re-render.
#[component]
fn CinemaSkipIntroOverlay(hud_shown: bool) -> Element {
    let state = use_context::<AppState>();
    let mut last_auto_skipped_target = use_signal(|| -1.0_f64);

    let cur = (state.cinema_current_sec)();
    let dur = (state.cinema_duration_sec)();
    let off = (state.cinema_sub_offset_sec)();
    let segs = state.cinema_skip_segments.read();
    let auto_skip = (state.prefs)().auto_skip_intro;

    let Some(prompt) = segs.active_skip_prompt(cur, dur, off) else {
        return rsx! {};
    };

    // Opt-in automatic intro/recap skip (fires once per unique target timestamp)
    if auto_skip
        && matches!(
            prompt.kind,
            MediaSegmentKind::Intro | MediaSegmentKind::Recap
        )
        && (last_auto_skipped_target() - prompt.target_sec).abs() > 1.0
    {
        last_auto_skipped_target.set(prompt.target_sec);
        state.cinema_seek(prompt.target_sec);
        state.show_toast(format!("{} otomatis", prompt.label));
        return rsx! {};
    }

    let target = prompt.target_sec;
    let label = prompt.label;
    let cls = if hud_shown {
        "pro-skip-pill hud-up anim-enter"
    } else {
        "pro-skip-pill anim-enter"
    };

    rsx! {
        button {
            class: "{cls}",
            title: "{label} (S)",
            onclick: move |ev| {
                ev.stop_propagation();
                state.cinema_seek(target);
                state.show_toast(format!("{label} selesai"));
            },
            SvgIcon { path: ICON_FAST_FORWARD, size: 15 }
            span { "{label}" }
            span { class: "pro-skip-key", "S" }
        }
    }
}

/// Weapon #1 & #3: Isolated 4-Layer Accurate Post-Play Credits & 5-Second Auto-Next Countdown.
/// Triggers strictly from verified TheIntroDB / AniSkip / Subtitle Dialogue-End / Stream-End data.
#[component]
fn CinemaPostPlayOverlay(
    current_item: CinemaPlaybackItem,
    next_ep: Option<CinemaPlaybackItem>,
    next_ep_meta: Option<CinemaEpisodeItem>,
    related_first: Option<CinemaCatalogItem>,
    hud_shown: bool,
) -> Element {
    let mut state = use_context::<AppState>();
    let mut dismissed_key = use_signal(String::new);
    let mut countdown_sec = use_signal(|| 5u8);
    let mut countdown_started_key = use_signal(String::new);

    let ep_key = format!(
        "{}:{}:s{}:e{}",
        current_item.media_type.as_str(),
        current_item.tmdb_id.unwrap_or(0),
        current_item.season,
        current_item.episode
    );

    let cur = (state.cinema_current_sec)();
    let dur = (state.cinema_duration_sec)();
    let off = (state.cinema_sub_offset_sec)();
    let is_paused = (state.cinema_is_paused)();
    let auto_next_enabled = (state.prefs)().auto_next_episode;

    if dur < 60.0 || dismissed_key() == ep_key {
        return rsx! {};
    }

    let segs = state.cinema_skip_segments.read();
    let ext_cues = state.active_sub_cues.read();
    let vtt_cues = state.cinema_captured_vtt_cues.read();
    let cues_ref: &[savero_core::subtitles::CinemaSubtitleCue] = if !ext_cues.is_empty() {
        &ext_cues
    } else {
        &vtt_cues
    };

    let Some((credits_start, source)) = segs.effective_credits_start_sec(dur, off, cues_ref) else {
        return rsx! {};
    };

    // Only activate when playback genuinely reaches verified end-credits onset
    if cur < credits_start {
        if countdown_started_key() == ep_key {
            countdown_started_key.set(String::new());
            countdown_sec.set(5);
        }
        return rsx! {};
    }

    // Start 5-second countdown once when entering end-credits for a series with a next episode
    if let Some(ne_target) = next_ep.clone()
        && auto_next_enabled
        && countdown_started_key() != ep_key
    {
        countdown_started_key.set(ep_key.clone());
        countdown_sec.set(5);
        let key_guard = ep_key.clone();
        spawn(async move {
            for rem in (0u8..5).rev() {
                tokio::time::sleep(std::time::Duration::from_secs(1)).await;
                if dismissed_key.try_read().is_ok_and(|g| *g == key_guard) {
                    return;
                }
                if countdown_started_key
                    .try_read()
                    .is_ok_and(|g| *g != key_guard)
                {
                    return;
                }
                // Pause countdown cleanly while user pauses playback
                while *state.cinema_is_paused.peek() {
                    tokio::time::sleep(std::time::Duration::from_millis(300)).await;
                    if dismissed_key.try_read().is_ok_and(|g| *g == key_guard) {
                        return;
                    }
                }
                if let Ok(mut c) = countdown_sec.try_write() {
                    *c = rem;
                }
            }
            if dismissed_key.try_read().is_ok_and(|g| *g != key_guard)
                && countdown_started_key
                    .try_read()
                    .is_ok_and(|g| *g == key_guard)
            {
                let next_binge = (*state.cinema_consecutive_binge_eps.peek()).saturating_add(1);
                state.cinema_consecutive_binge_eps.set(next_binge);
                state.open_cinema_player(ne_target, true);
            }
        });
    }

    let card_cls = if hud_shown {
        "pro-postplay-card hud-up anim-enter"
    } else {
        "pro-postplay-card anim-enter"
    };
    let src_tag = source.short_label();
    let key_dismiss = ep_key.clone();

    if let Some(ne) = next_ep {
        let ep_badge = format!("S{}:E{}", ne.season, ne.episode);
        let ep_title = next_ep_meta
            .as_ref()
            .map(|m| m.name.clone())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("Episode {}", ne.episode));
        let ep_thumb = next_ep_meta
            .as_ref()
            .and_then(|m| m.still_url.clone())
            .or_else(|| ne.card_backdrop_url());
        let secs_left = countdown_sec();
        let bar_scale = ((5.0 - f64::from(secs_left)) / 5.0).clamp(0.0, 1.0);

        rsx! {
            div {
                class: "{card_cls}",
                onclick: move |ev| ev.stop_propagation(),
                div { class: "pro-postplay-head",
                    span { class: "pro-postplay-kicker",
                        if auto_next_enabled && !is_paused {
                            "Episode berikutnya dalam {secs_left} dtk"
                        } else {
                            "Episode Berikutnya"
                        }
                    }
                    if !src_tag.is_empty() && source != SkipSegmentSource::StreamEnd {
                        span { class: "pro-postplay-src", "{src_tag}" }
                    }
                }
                div { class: "pro-postplay-body",
                    if let Some(th) = ep_thumb {
                        img { class: "pro-postplay-thumb", src: "{th}", alt: "{ep_title}" }
                    }
                    div { class: "pro-postplay-info",
                        span { class: "pro-postplay-ep tnum", "{ep_badge}" }
                        span { class: "pro-postplay-title clamp-2", "{ep_title}" }
                    }
                }
                if auto_next_enabled {
                    div { class: "pro-postplay-progress",
                        div {
                            class: "pro-postplay-progress-fill",
                            style: "transform:scaleX({bar_scale:.3});",
                        }
                    }
                }
                div { class: "pro-postplay-actions",
                    button {
                        class: "pro-postplay-primary",
                        onclick: move |_| {
                            state.cinema_consecutive_binge_eps.set(0);
                            state.open_cinema_player(ne.clone(), true);
                        },
                        SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                        span { "Putar Sekarang" }
                    }
                    button {
                        class: "pro-postplay-ghost",
                        onclick: move |_| {
                            dismissed_key.set(key_dismiss.clone());
                        },
                        "Tonton Credits"
                    }
                }
            }
        }
    } else if let Some(rel) = related_first {
        let rel_open = rel.clone();
        rsx! {
            div {
                class: "{card_cls}",
                onclick: move |ev| ev.stop_propagation(),
                div { class: "pro-postplay-head",
                    span { class: "pro-postplay-kicker", "Selesai menonton?" }
                    if !src_tag.is_empty() && source != SkipSegmentSource::StreamEnd {
                        span { class: "pro-postplay-src", "{src_tag}" }
                    }
                }
                div { class: "pro-postplay-body",
                    if let Some(bg) = rel.card_backdrop_url().or_else(|| rel.poster_url()) {
                        img { class: "pro-postplay-thumb", src: "{bg}", alt: "{rel.title}" }
                    }
                    div { class: "pro-postplay-info",
                        span { class: "pro-postplay-ep", "Rekomendasi Serupa" }
                        span { class: "pro-postplay-title clamp-2", "{rel.title}" }
                    }
                }
                div { class: "pro-postplay-actions",
                    button {
                        class: "pro-postplay-primary",
                        onclick: move |_| {
                            state.set_cinema_fullscreen(false);
                            state.active_playback.set(None);
                            state.open_cinema_detail(rel_open.clone());
                        },
                        SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                        span { "Lihat Tontonan" }
                    }
                    button {
                        class: "pro-postplay-ghost",
                        onclick: move |_| {
                            dismissed_key.set(key_dismiss.clone());
                        },
                        "Tonton Credits"
                    }
                }
            }
        }
    } else {
        rsx! {}
    }
}

/// Resolves the next playable episode across seasons cleanly; returns `None` at the series finale.
fn next_episode_target(
    current: &CinemaPlaybackItem,
    episodes: &[CinemaEpisodeItem],
    seasons: &[i32],
) -> Option<CinemaPlaybackItem> {
    if current.media_type == CinemaMediaType::Movie {
        return None;
    }
    let cur_s = current.season.max(1);
    let cur_e = current.episode.max(1);

    // 1. Check loaded episodes for the active season first
    let in_season: Vec<&CinemaEpisodeItem> = episodes
        .iter()
        .filter(|e| e.season_number == cur_s)
        .collect();
    if let Some(next_in_season) = in_season
        .iter()
        .filter(|e| e.episode_number > cur_e)
        .min_by_key(|e| e.episode_number)
    {
        let mut next = current.clone();
        next.season = next_in_season.season_number;
        next.episode = next_in_season.episode_number;
        next.start_at_seconds = 0.0;
        return Some(next);
    }

    // 2. If active season episodes were loaded and we are at/past the last one, advance to next season
    if !in_season.is_empty() {
        let next_season = seasons
            .iter()
            .copied()
            .filter(|s| *s > cur_s)
            .min()
            .or_else(|| {
                current
                    .total_seasons
                    .filter(|&tot| cur_s < tot)
                    .map(|_| cur_s + 1)
            });
        if let Some(ns) = next_season {
            let mut next = current.clone();
            next.season = ns;
            next.episode = 1;
            next.start_at_seconds = 0.0;
            return Some(next);
        }
        return None;
    }

    // 3. Fallback when TMDB episodes haven't hydrated yet: increment episode cleanly
    let mut next = current.clone();
    next.episode = cur_e + 1;
    next.start_at_seconds = 0.0;
    Some(next)
}

/// Computes panic-free `(cur_sec, dur_sec, buf_sec, pct, buf_pct)` even when resuming
/// Continue Watching at `cur > 60s` before the video reports its real duration (`dur == 0.0`)
/// or when provider telemetry sends `NaN` / negative / infinite floats.
fn safe_playback_bounds(raw_cur: f64, raw_dur: f64, raw_buf: f64) -> (f64, f64, f64, f64, f64) {
    let cur = if raw_cur.is_finite() && raw_cur > 0.0 {
        raw_cur
    } else {
        0.0
    };
    let dur = if raw_dur.is_finite() && raw_dur > 0.0 {
        raw_dur.max(cur).max(60.0)
    } else {
        cur.max(60.0)
    };
    let buf = if raw_buf.is_finite() && raw_buf > 0.0 {
        raw_buf.max(cur).min(dur)
    } else {
        cur
    };
    let pct = ((cur / dur) * 100.0).clamp(0.0, 100.0);
    let buf_pct = ((buf / dur) * 100.0).clamp(0.0, 100.0).max(pct);
    (cur, dur, buf, pct, buf_pct)
}

#[cfg(test)]
mod tests {
    use super::{next_episode_target, safe_playback_bounds};
    use savero_core::models::{CinemaEpisodeItem, CinemaMediaType, CinemaPlaybackItem};

    fn sample_tv_item(season: i32, episode: i32) -> CinemaPlaybackItem {
        CinemaPlaybackItem {
            media_type: CinemaMediaType::Tv,
            tmdb_id: Some(100088),
            imdb_id: None,
            mal_id: None,
            title: "The Last of Us".to_owned(),
            poster_path: None,
            backdrop_path: None,
            overview: None,
            season,
            episode,
            total_seasons: Some(2),
            total_episodes: Some(16),
            anime_audio: None,
            start_at_seconds: 120.0,
        }
    }

    fn sample_ep(season: i32, episode: i32) -> CinemaEpisodeItem {
        CinemaEpisodeItem {
            id: i64::from(season * 100 + episode),
            season_number: season,
            episode_number: episode,
            name: format!("Ep {episode}"),
            overview: String::new(),
            still_url: None,
            runtime: Some(50),
        }
    }

    #[test]
    fn resume_continue_watching_before_duration_never_panics() {
        // Exact crash scenario: user resumed at 1:15 (75s) or 27:00 (1620s) while dur is still 0.0
        let (cur, dur, buf, pct, buf_pct) = safe_playback_bounds(1620.0, 0.0, 1620.0);
        assert!((cur - 1620.0).abs() < 0.01);
        assert!((dur - 1620.0).abs() < 0.01);
        assert!((buf - 1620.0).abs() < 0.01);
        assert!((pct - 100.0).abs() < 0.01);
        assert!((buf_pct - 100.0).abs() < 0.01);
    }

    #[test]
    fn non_finite_and_negative_telemetry_never_panics() {
        let (cur, dur, buf, pct, buf_pct) = safe_playback_bounds(f64::NAN, -10.0, f64::INFINITY);
        assert_eq!(cur, 0.0);
        assert_eq!(dur, 60.0);
        assert_eq!(buf, 0.0);
        assert_eq!(pct, 0.0);
        assert_eq!(buf_pct, 0.0);
    }

    #[test]
    fn next_episode_advances_within_season_and_crosses_season_boundary() {
        let eps_s1 = vec![sample_ep(1, 1), sample_ep(1, 2), sample_ep(1, 3)];
        let next_mid = next_episode_target(&sample_tv_item(1, 2), &eps_s1, &[1, 2]);
        assert!(matches!(
            next_mid,
            Some(ref n) if n.season == 1 && n.episode == 3 && n.start_at_seconds == 0.0
        ));

        let next_s2 = next_episode_target(&sample_tv_item(1, 3), &eps_s1, &[1, 2]);
        assert!(matches!(
            next_s2,
            Some(ref n) if n.season == 2 && n.episode == 1 && n.start_at_seconds == 0.0
        ));

        let eps_s2 = vec![sample_ep(2, 1), sample_ep(2, 2)];
        let finale = next_episode_target(&sample_tv_item(2, 2), &eps_s2, &[1, 2]);
        assert!(finale.is_none());
    }
}
