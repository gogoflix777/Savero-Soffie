//! Netflix Desktop Widescreen Cinema Workspace + Detail Modal + Borderless Theater Player.
//! Zero HTML `sandbox` attribute on provider iframes; protected by WebView2 navigation guard + popup shield.

use crate::icons::{
    ICON_BACK, ICON_CHECK, ICON_CLOSE, ICON_PIP, ICON_PLAY, ICON_PLUS, ICON_SEARCH, ICON_SERVER,
    ICON_SHARE, ICON_SUBTITLES, ICON_USERS, SvgIcon,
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

#[component]
pub fn CinemaWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut search_query = use_signal(String::new);
    let mut search_results = use_signal(Vec::<CinemaCatalogItem>::new);
    let mut active_filter = use_signal(|| Option::<CinemaMediaType>::None);
    let mut comment_draft = use_signal(String::new);

    let active_playback = (state.active_playback)();
    let cinema_pip = (state.cinema_pip_mode)();

    // If user is actively watching a title in main Theater mode (not minimized to PiP)
    if let Some(item) = active_playback
        && !cinema_pip
    {
        return rsx! { CinemaTheaterPlayerView { item } };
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

    // Compute multi-signal "You May Also Like" from trending pool + couple history
    let mut pool = Vec::with_capacity(trending_movies.len() + trending_tv.len());
    pool.extend(trending_movies.iter().cloned());
    pool.extend(trending_tv.iter().cloned());
    let preferred_genres: Vec<i32> = my_list
        .iter()
        .flat_map(|m| m.genre_ids.iter().copied())
        .collect();
    let recs = rank_recommendations(&pool, &continue_watching, &preferred_genres, 14);

    let hero = trending_movies
        .first()
        .or_else(|| trending_tv.first())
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

    rsx! {
        div { class: "nf-scroll",
            // Top Browse & Search Header Bar
            div {
                style: "display:flex;align-items:center;justify-content:space-between;padding:14px 40px;border-bottom:1px solid var(--separator);background:var(--canvas);position:sticky;top:0;z-index:20;",
                div { style: "display:flex;align-items:center;gap:8px;",
                    for (label, mt) in [
                        ("Semua", None),
                        ("Film", Some(CinemaMediaType::Movie)),
                        ("Serial", Some(CinemaMediaType::Tv)),
                        ("Anime", Some(CinemaMediaType::Anime)),
                    ] {
                        button {
                            class: if active_filter() == mt { "btn-primary" } else { "btn-ghost" },
                            style: "height:32px;padding:0 12px;font-size:13px;",
                            onclick: move |_| active_filter.set(mt),
                            "{label}"
                        }
                    }
                }

                div { class: "search-box", style: "width:320px;",
                    SvgIcon { path: ICON_SEARCH, size: 15 }
                    input {
                        placeholder: "Cari film, series, atau anime...",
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
                }
            }

            // Search Results Section (when query active)
            if !search_query().trim().is_empty() {
                div { class: "nf-section",
                    h2 { class: "nf-section-title", "Hasil pencarian \"{search_query}\"" }
                    div {
                        style: "display:grid;grid-template-columns:repeat(auto-fill,minmax(156px,1fr));gap:16px;",
                        for item in search_results() {
                            PosterCard {
                                item: item.clone(),
                                on_select: open_detail,
                            }
                        }
                    }
                }
            } else {
                // Widescreen Netflix Hero Banner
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
                                    div { style: "font-size:12px;color:var(--secondary-ink);display:flex;gap:8px;",
                                        span { "{h.media_type.label()}" }
                                        if let Some(y) = h.release_year {
                                            span { class: "tnum", "· {y}" }
                                        }
                                        span { class: "tnum", "· ★ {h.vote_average:.1}" }
                                    }
                                    h1 { class: "nf-hero-title", "{h.title}" }
                                    p {
                                        style: "font-size:13px;color:var(--secondary-ink);line-height:1.5;display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden;",
                                        "{h.overview}"
                                    }
                                    div { style: "display:flex;align-items:center;gap:10px;margin-top:4px;",
                                        button {
                                            class: "btn-primary",
                                            onclick: move |_| state.open_cinema_player(h_play.clone(), true),
                                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                            "Putar"
                                        }
                                        button {
                                            class: "btn-secondary",
                                            onclick: move |_| open_detail(h_det.clone()),
                                            "Detail & Episode"
                                        }
                                        button {
                                            class: "btn-secondary",
                                            onclick: move |_| toggle_my_list(h_ml.clone()),
                                            SvgIcon { path: if in_list { ICON_CHECK } else { ICON_PLUS }, size: 15 }
                                            if in_list { "Di My List" } else { "My List" }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Platform Filter Strip (Netflix, Prime, Disney+, Apple TV+, Max, Crunchyroll, Vidio, Viu — clean logos, zero glow!)
                div { class: "nf-platform-strip",
                    for plat in CINEMA_PLATFORMS {
                        {
                            let is_sel = selected_platform.as_deref() == Some(plat.id);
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
                                            let mt = active_filter().unwrap_or(CinemaMediaType::Movie);
                                            spawn(async move {
                                                if let Ok(found) = tmdb.discover_by_provider(plat.tmdb_provider_id, mt).await {
                                                    state.platform_items.set(found);
                                                }
                                            });
                                        }
                                    },
                                    img { src: state.platform_logo_url(plat.logo_file) }
                                    span { "{plat.label}" }
                                }
                            }
                        }
                    }
                }

                // Selected Platform Catalog Row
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

                // Combined Continue Watching Row (Savero + Soffie with Chibi Badge & Flush Progress Bar!)
                if !continue_watching.is_empty() {
                    div { class: "nf-section",
                        h2 { class: "nf-section-title", "Lanjutkan Menonton · Savero & Soffie" }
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
                                                    img { src: "{img_u}" }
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
                                            div { style: "padding:10px 12px;display:flex;flex-direction:column;gap:2px;",
                                                span { style: "font-size:13px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                                    "{cw.title}"
                                                }
                                                span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);",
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

                // My List (synced with iOS /nonton & /bioskop)
                if !my_list.is_empty() {
                    CinemaRailSection {
                        title: "My List Berdua",
                        items: my_list,
                        on_select: open_detail,
                    }
                }

                // You May Also Like (Multi-signal scored)
                if !recs.is_empty() {
                    CinemaRailSection {
                        title: "You May Also Like",
                        items: recs,
                        on_select: open_detail,
                    }
                }

                if active_filter().is_none() || active_filter() == Some(CinemaMediaType::Movie) {
                    CinemaRailSection {
                        title: "Film Populer Minggu Ini",
                        items: trending_movies,
                        on_select: open_detail,
                    }
                }

                if active_filter().is_none() || active_filter() == Some(CinemaMediaType::Tv) {
                    CinemaRailSection {
                        title: "Serial Populer",
                        items: trending_tv,
                        on_select: open_detail,
                    }
                }

                if active_filter().is_none() || active_filter() == Some(CinemaMediaType::Anime) {
                    CinemaRailSection {
                        title: "Anime Populer",
                        items: popular_anime,
                        on_select: open_detail,
                    }
                }

                // Latest Couple Comments Row
                if !latest_comments.is_empty() {
                    div { class: "nf-section", style: "padding-bottom:32px;",
                        h2 { class: "nf-section-title", "Komentar Terbaru Berdua" }
                        div { class: "nf-rail",
                            for c in latest_comments.iter().take(10) {
                                div {
                                    key: "cm-{c.id}",
                                    class: "panel-card",
                                    style: "width:280px;flex-shrink:0;padding:14px;gap:8px;",
                                    div { style: "display:flex;justify-content:space-between;font-size:12px;",
                                        span { style: "font-weight:600;color:var(--accent);", "{c.profile}" }
                                        span { style: "color:var(--muted-ink);", "{c.title}" }
                                    }
                                    p { style: "font-size:13px;color:var(--ink);", "{c.body}" }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Widescreen Title Detail Modal (Trailer Autoplay Muted, Cast, Episodes, Related, Comments, Share to Chat)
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
                rsx! {
                    div {
                        class: "modal-backdrop",
                        onclick: move |_| state.detail_modal.set(None),
                        div {
                            class: "modal-sheet",
                            onclick: move |ev| ev.stop_propagation(),
                            // Top Trailer Autoplay (Clean, Muted, Zero YouTube Controls/Watermark) or Backdrop
                            div { style: "position:relative;height:320px;background:#000;overflow:hidden;",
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
                                    style: "position:absolute;inset:0;background:linear-gradient(0deg,var(--canvas) 0%,transparent 65%);",
                                }
                                button {
                                    class: "icon-btn",
                                    style: "position:absolute;top:14px;right:14px;background:rgba(0,0,0,0.62);color:#fff;",
                                    onclick: move |_| state.detail_modal.set(None),
                                    SvgIcon { path: ICON_CLOSE, size: 16 }
                                }
                                div { style: "position:absolute;bottom:20px;left:28px;right:28px;display:flex;justify-content:space-between;align-items:flex-end;gap:16px;",
                                    div {
                                        h2 { style: "font-family:var(--font-display);font-size:28px;font-weight:600;",
                                            "{det.title}"
                                        }
                                        div { class: "tnum", style: "font-size:13px;color:var(--secondary-ink);",
                                            "{det.media_type.label()} · ★ {det.vote_average:.1}"
                                            if let Some(y) = det.release_year { " · {y}" }
                                            if let Some(m) = det.runtime_minutes { " · {m}m" }
                                        }
                                    }
                                    div { style: "display:flex;gap:8px;",
                                        button {
                                            class: "btn-primary",
                                            onclick: move |_| state.open_cinema_player(det_play.clone(), true),
                                            SvgIcon { path: ICON_PLAY, size: 15, filled: true }
                                            "Putar"
                                        }
                                        button {
                                            class: "btn-secondary",
                                            onclick: move |_| {
                                                let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else { return; };
                                                let tid = ChatThreadKind::Partner.db_thread_id(me);
                                                let card = ChatRichCard {
                                                    kind: "cinema_share".to_owned(),
                                                    kicker_left: "Rekomendasi Sinema".to_owned(),
                                                    kicker_right: Some(det_share.media_type.label().to_owned()),
                                                    title: det_share.title.clone(),
                                                    subtitle: format!("★ {:.1} · {}", det_share.vote_average, det_share.genres.join(", ")),
                                                    action_label: Some("Lihat di Cinema".to_owned()),
                                                    action_target: Some(format!("cinema_share|{}", det_share.tmdb_id)),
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
                                            "Bagikan"
                                        }
                                    }
                                }
                            }

                            // Modal Body: Synopsis, Cast, Episodes, Related, Comments
                            div { style: "padding:20px 28px 28px;display:flex;flex-direction:column;gap:20px;",
                                p { style: "font-size:14px;color:var(--secondary-ink);line-height:1.6;",
                                    "{det.overview}"
                                }

                                if !det.cast.is_empty() {
                                    div { style: "display:flex;flex-direction:column;gap:8px;",
                                        span { style: "font-size:13px;font-weight:600;", "Pemeran" }
                                        div { style: "display:flex;gap:10px;overflow-x:auto;",
                                            for c in det.cast.iter().take(8) {
                                                div {
                                                    style: "padding:6px 10px;border-radius:10px;background:var(--surface);border:1px solid var(--separator);font-size:12px;flex-shrink:0;",
                                                    div { style: "font-weight:500;", "{c.name}" }
                                                    div { style: "color:var(--muted-ink);font-size:11px;", "{c.character}" }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Episodes List for TV/Anime
                                if !det.episodes.is_empty() {
                                    div { style: "display:flex;flex-direction:column;gap:10px;",
                                        span { style: "font-size:14px;font-weight:600;", "Episode" }
                                        div { style: "display:flex;flex-direction:column;gap:8px;max-height:240px;overflow-y:auto;",
                                            for ep in det.episodes.iter() {
                                                {
                                                    let mut ep_item = det_comment_item.clone();
                                                    ep_item.season = ep.season_number;
                                                    ep_item.episode = ep.episode_number;
                                                    rsx! {
                                                        button {
                                                            key: "ep-{ep.id}",
                                                            class: "panel-card",
                                                            style: "flex-direction:row;align-items:center;padding:10px;gap:12px;text-align:left;",
                                                            onclick: move |_| state.open_cinema_player(ep_item.clone(), true),
                                                            if let Some(st) = &ep.still_url {
                                                                img {
                                                                    src: "{st}",
                                                                    style: "width:120px;height:68px;border-radius:8px;object-fit:cover;flex-shrink:0;",
                                                                }
                                                            }
                                                            div { style: "flex:1;min-width:0;",
                                                                div { style: "font-weight:600;font-size:13px;",
                                                                    "{ep.episode_number}. {ep.name}"
                                                                }
                                                                div { style: "font-size:12px;color:var(--secondary-ink);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                                                    "{ep.overview}"
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Comments Section (Realtime synced with Supabase `cinema_comments`)
                                div { style: "display:flex;flex-direction:column;gap:10px;",
                                    span { style: "font-size:14px;font-weight:600;", "Komentar Berdua" }
                                    div { style: "display:flex;gap:8px;",
                                        input {
                                            class: "text-input",
                                            placeholder: "Tulis catatan atau reaksi film ini...",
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
                                    for c in detail_comments.iter() {
                                        div {
                                            key: "dc-{c.id}",
                                            style: "padding:10px 12px;border-radius:10px;background:var(--surface);border:1px solid var(--separator);font-size:13px;",
                                            span { style: "font-weight:600;color:var(--accent);margin-right:8px;", "{c.profile}" }
                                            span { "{c.body}" }
                                        }
                                    }
                                }

                                if !detail_related.is_empty() {
                                    div { style: "display:flex;flex-direction:column;gap:10px;",
                                        span { style: "font-size:14px;font-weight:600;", "More Like This" }
                                        div { class: "nf-rail",
                                            for rel in detail_related.iter().take(10) {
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

#[component]
fn CinemaTheaterPlayerView(item: CinemaPlaybackItem) -> Element {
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

    // Poll telemetry position from provider postMessage every 1s for subtitle rendering & progress save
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

    rsx! {
        div { class: "nf-player-shell",
            // Top Custom Netflix Overlay Bar (Controls sit cleanly over WebView2 iframe!)
            div { class: "nf-player-topbar",
                div { style: "display:flex;align-items:center;gap:12px;",
                    button {
                        class: "icon-btn",
                        style: "background:rgba(0,0,0,0.55);color:#fff;",
                        title: "Kembali ke Katalog",
                        onclick: move |_| state.active_playback.set(None),
                        SvgIcon { path: ICON_BACK, size: 18 }
                    }
                    div { style: "display:flex;flex-direction:column;",
                        span { style: "font-size:15px;font-weight:600;color:#fff;", "{item.title}" }
                        span { class: "tnum", style: "font-size:12px;color:rgba(255,255,255,0.72);",
                            if item.media_type == CinemaMediaType::Movie {
                                "{provider.display_name()} · Kualitas {prefs.preferred_quality}"
                            } else {
                                "S{item.season}:E{item.episode} · {provider.display_name()}"
                            }
                        }
                    }
                }

                div { style: "display:flex;align-items:center;gap:8px;position:relative;",
                    // Provider Picker (8 verified providers)
                    button {
                        class: "presence-pill",
                        style: "background:rgba(0,0,0,0.68);color:#fff;border-color:rgba(255,255,255,0.16);",
                        onclick: move |_| {
                            show_sub_menu.set(false);
                            show_provider_menu.set(!show_provider_menu());
                        },
                        SvgIcon { path: ICON_SERVER, size: 14 }
                        "{provider.display_name()}"
                    }

                    // External OpenSubtitles Picker
                    button {
                        class: "presence-pill",
                        style: "background:rgba(0,0,0,0.68);color:#fff;border-color:rgba(255,255,255,0.16);",
                        onclick: move |_| {
                            show_provider_menu.set(false);
                            show_sub_menu.set(!show_sub_menu());
                        },
                        SvgIcon { path: ICON_SUBTITLES, size: 14 }
                        if selected_sub.is_some() { "Sub Aktif" } else { "Subtitle" }
                    }

                    // Watch Together Sync Toggle
                    button {
                        class: "presence-pill",
                        style: if (state.watch_together_session_id)().is_some() {
                            "background:var(--accent);color:var(--accent-ink);border-color:transparent;"
                        } else {
                            "background:rgba(0,0,0,0.68);color:#fff;border-color:rgba(255,255,255,0.16);"
                        },
                        onclick: move |_| {
                            if (state.watch_together_session_id)().is_some() {
                                state.watch_together_session_id.set(None);
                                state.show_toast("Watch Together dimatikan");
                            } else {
                                state.watch_together_session_id.set(Some(uuid::Uuid::new_v4().to_string()));
                                state.open_cinema_player(item.clone(), true);
                                state.show_toast("Watch Together aktif · sinkron dengan iPhone");
                            }
                        },
                        SvgIcon { path: ICON_USERS, size: 14 }
                        "Bareng"
                    }

                    // Next Episode Quick Button for Series/Anime
                    if item.media_type != CinemaMediaType::Movie {
                        {
                            let mut next_ep = item.clone();
                            next_ep.episode += 1;
                            next_ep.start_at_seconds = 0.0;
                            rsx! {
                                button {
                                    class: "presence-pill",
                                    style: "background:rgba(0,0,0,0.68);color:#fff;border-color:rgba(255,255,255,0.16);",
                                    onclick: move |_| state.open_cinema_player(next_ep.clone(), true),
                                    "Ep Berikutnya"
                                }
                            }
                        }
                    }

                    // Minimize to PiP Mini-Player
                    button {
                        class: "icon-btn",
                        style: "background:rgba(0,0,0,0.68);color:#fff;",
                        title: "Mini-Player PiP",
                        onclick: move |_| state.cinema_pip_mode.set(true),
                        SvgIcon { path: ICON_PIP, size: 16 }
                    }

                    if show_provider_menu() {
                        div {
                            style: "position:absolute;top:42px;right:0;width:220px;background:var(--surface);border:1px solid var(--separator);border-radius:12px;padding:8px;display:flex;flex-direction:column;gap:4px;z-index:30;",
                            for p in EmbedProviderId::ALL {
                                button {
                                    class: if p == provider { "sp-nav-item active" } else { "sp-nav-item" },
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
                        div {
                            style: "position:absolute;top:42px;right:0;width:260px;background:var(--surface);border:1px solid var(--separator);border-radius:12px;padding:10px;display:flex;flex-direction:column;gap:6px;z-index:30;max-height:320px;overflow-y:auto;",
                            span { style: "font-size:12px;font-weight:600;padding:0 6px;", "Subtitle OpenSubtitles Fallback" }
                            button {
                                class: if selected_sub.is_none() { "sp-nav-item active" } else { "sp-nav-item" },
                                onclick: move |_| {
                                    state.selected_sub_id.set(None);
                                    state.active_sub_cues.set(Vec::new());
                                    show_sub_menu.set(false);
                                },
                                "Matikan (pakai bawaan player)"
                            }
                            for tr in external_subs.iter() {
                                {
                                    let tid = tr.id.clone();
                                    let turl = tr.url.clone();
                                    let is_sel = selected_sub.as_deref() == Some(tid.as_str());
                                    rsx! {
                                        button {
                                            key: "sub-{tid}",
                                            class: if is_sel { "sp-nav-item active" } else { "sp-nav-item" },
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
                                            "{tr.label}"
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Full Widescreen Provider Iframe (ZERO `sandbox` attribute — protected natively by WebView2 Shield!)
            div { class: "nf-player-stage",
                iframe {
                    key: "cinema-{provider.as_str()}-{item.season}-{item.episode}-{embed_url}",
                    class: "nf-player-iframe",
                    src: "{embed_url}",
                    allow: "autoplay; fullscreen; encrypted-media; picture-in-picture",
                    allowfullscreen: true,
                }

                // Netflix-Styled External Subtitle Overlay
                if let Some(cue_text) = active_cue {
                    div {
                        class: "nf-subtitle-overlay",
                        style: "bottom:{sub_style.bottom_offset_px}px;font-size:{sub_style.font_size_px}px;background:rgba(0,0,0,{f64::from(sub_style.bg_opacity_pct) / 100.0:.2});padding:6px 14px;border-radius:8px;color:#fff;",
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
                        style: "position:absolute;top:8px;left:8px;padding:2px 8px;border-radius:6px;background:rgba(0,0,0,0.72);color:#fff;font-size:11px;font-weight:500;",
                        "{tag}"
                    }
                }
            }
            div { style: "display:flex;flex-direction:column;gap:2px;",
                span { style: "font-size:13px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                    "{item.title}"
                }
                span { class: "tnum", style: "font-size:11px;color:var(--muted-ink);",
                    "★ {item.vote_average:.1}"
                    if let Some(y) = item.release_year { " · {y}" }
                }
            }
        }
    }
}
