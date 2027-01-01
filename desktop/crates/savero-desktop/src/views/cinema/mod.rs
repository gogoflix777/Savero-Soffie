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
    ChristmasNeonGarlandSvg, EqualizerBarsSvg, HogwartsCrestSvg, ICON_AUDIO_SYNC, ICON_BACK,
    ICON_CHAT, ICON_CHECK, ICON_CHEVRON_DOWN, ICON_CHEVRON_LEFT, ICON_CHEVRON_RIGHT, ICON_CLOCK,
    ICON_CLOSE, ICON_COPY, ICON_DANMAKU, ICON_FAST_FORWARD, ICON_GRIP, ICON_INFO, ICON_MORE_VERT,
    ICON_NETWORK, ICON_PANEL_RIGHT, ICON_PERSON, ICON_PHONE, ICON_PIN, ICON_PIP, ICON_PLAY,
    ICON_QUALITY, ICON_REFRESH, ICON_REPLY, ICON_ROTATE_CCW, ICON_SEARCH, ICON_SEEK_BACK_10,
    ICON_SEEK_FWD_10, ICON_SEND, ICON_SHARE, ICON_SHUFFLE, ICON_SKIP_NEXT,
    ICON_SLIDERS, ICON_SMILE, ICON_SNOWFLAKE, ICON_SPEED, ICON_STAR, ICON_STUDIO, ICON_SUBTITLES,
    ICON_TRANSLATE, ICON_TRASH, ICON_USERS, ICON_VIDEO, ICON_VOLUME, ICON_WAND,
    MorphFullscreenSvg, MorphPlayPauseSvg, MorphPlusCheckSvg, MorphTheaterSvg, MorphVolumeSvg,
    SvgIcon,
};
use crate::state::{
    AppState, CinemaEntityRoute, CinemaPortalMode, CinemaPortalState, NativeAudioTrack,
    NativeSubtitleTrack,
};
use dioxus::prelude::*;
use savero_backend::hls_sync::{HlsSyncSource, extract_hls_background_audio};
use savero_core::embed_providers::{EmbedUrlOptions, build_embed_url};
use savero_core::media_segments::MediaSegmentKind;
use savero_core::models::{
    CINEMA_PLATFORMS, ChatRichCard, ChatThreadKind, CinemaCatalogItem, CinemaCommentRow,
    CinemaDanmakuRow, CinemaEpisodeItem, CinemaMediaType, CinemaMultiSearchResult, CinemaOrgDetail,
    CinemaPersonDetail, CinemaPlaybackItem, CinemaTheatricalEntry, CoupleProfile, DesktopTab,
    EmbedProviderId, LiveChatAnchor, LiveChatAuthorFilter, LiveChatHistoryScope,
    filter_live_chat_rows_anchored, format_mm_ss, is_paired_double_segment_stream,
    pair_episodes_two_in_one, pastel_oklch_for_profile, schedule_danmaku_tracks,
    select_preferred_streaming_episode_group, video_to_canonical_sec,
};
use savero_core::recommendation::{
    CinemaMoodPreset, compute_couple_match_pct, derive_mood_tags, pick_three_quick_candidates,
    rank_by_mood, rank_recommendations,
};
use savero_core::seasonal::{SeasonalThemeKind, detect_active_season};
use savero_core::show_theme::{HogwartsHouse, ShowThemeKind};
use savero_core::subtitles::{
    AutoAiSyncDecision, AutoAiSyncGateInput, SubtitlePiecewiseSegment, active_cue_at_linear,
    auto_sync_piecewise_timelines, bake_piecewise_subtitles,
    build_candidate_cues_window, compute_subtitle_fingerprint, count_speech_units,
    detected_language_label, estimate_intro_offset_sec, evaluate_auto_ai_sync_gate,
    find_best_break_split_in_window, format_netflix_lines, format_offset_human_id,
    format_offset_ms, format_offset_toast_id, is_near_dialogue_cue,
    normalize_non_overlapping_cues, parse_manual_offset_input, parse_subtitles,
    pick_dialogue_anchor_in_range, pick_dialogue_anchors, stitch_paired_segments_with_offsets,
    transcript_cue_overlap_score,
};

#[derive(Clone)]
struct PairedSegmentParts {
    pb_gen: u64,
    sub_id: String,
    seg1_cues: Vec<savero_core::subtitles::CinemaSubtitleCue>,
    seg2_cues: Vec<savero_core::subtitles::CinemaSubtitleCue>,
    est_split_sec: f64,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum WatchPageTab {
    Comments,
    Reviews,
    Related,
}

const QUICK_REACTIONS: [&str; 6] = ["❤️", "😂", "😱", "😭", "🔥", "🍿"];
const SPEED_CHOICES: [f64; 5] = [0.75, 1.0, 1.25, 1.5, 2.0];
const QUALITY_CHOICES: [(&str, &str); 5] = [
    ("auto", "Auto"),
    ("2160p", "4K"),
    ("1080p", "1080p"),
    ("720p", "720p"),
    ("480p", "480p"),
];

mod ai_sync;
mod cards;
mod discover;
mod entity;
mod hero;
mod hover_portal;
mod live_chat;
mod picture_sound;
mod player;
mod player_overlays;
mod reviews;
mod search;
mod subtitle_picker;
mod watch_party;

use ai_sync::{
    apply_locked_ai_sync, auto_resolve_cross_episode_subtitle,
    verify_mid_episode_breaks_in_background,
};
use cards::{CinemaTitledShelf, TitledBackdropCard};
use discover::CinemaDiscoverView;
use picture_sound::CinemaUnifiedPlayerSettings;
use reviews::{
    CinemaAnimeFillerBadge, CinemaAnimeFillerSummaryBar, CinemaCriticReviewsSection,
    CinemaMultiScoreStrip,
};
use subtitle_picker::{CinemaMultiColSubtitlePicker, SubPickerTab};
use watch_party::{
    CinemaWatchPartyBufferingPill, CinemaWatchPartyInviteBanner, CinemaWatchPartyPopover,
};
use entity::CinemaEntityPageView;
use hero::{CinemaCamGuardOverlay, CinemaHeroShowcase};
use hover_portal::CinemaContinuousPortal;
use live_chat::{
    CinemaDanmakuOverlay, CinemaLiveChatCornerOverlay, CinemaLiveChatQuickBar,
    CinemaLiveChatSidePanel,
};
use player::CinemaPlayerWorkspaceView;
use player_overlays::{
    CinemaExternalSubtitleOverlay, CinemaNetflixEpisodesPopover, CinemaPairedSegmentChips,
    CinemaPauseEpisodeSegmentMeta, CinemaPostPlayOverlay, CinemaProScrubber,
    CinemaServerSwitcherPopover, CinemaSkipIntroOverlay, apply_paired_subtitles_for_episode,
    calibrate_paired_segment_two_in_background, next_episode_target,
    next_episode_target_with_filler,
};
use search::{CinemaFullSearchView, person_initials};

#[component]
pub fn CinemaWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut top10_filter = use_signal(|| "all".to_owned());
    let mut quick_picker_open = use_signal(|| false);
    let mut picker_batch = use_signal(|| 0usize);
    let mut spotlight_idx = use_signal(|| 0usize);

    // Zero-polling horizontal infinite-scroll, edge-fade & wheel hover-dismiss bridge
    use_future(move || async move {
        let mut eval = document::eval(
            r#"
            window.__saveroNotifyRailEnd = function(id) {
              if (id) dioxus.send(String(id));
            };
            window.__saveroDismissHover = function() {
              dioxus.send('__dismiss_hover__');
            };
            setTimeout(function() {
              window.__saveroSyncRailFades && window.__saveroSyncRailFades();
            }, 180);
            "#,
        );
        while let Ok(msg) = eval.recv::<String>().await {
            if msg == "__dismiss_hover__" {
                state.close_hover_portal_animated();
            } else if !msg.is_empty() {
                state.load_more_for_rail(msg);
            }
        }
    });

    // Re-sync edge fades cleanly whenever My List view, filter, or catalog length changes
    use_effect(move || {
        let _ = (state.cinema_mylist_open)();
        let _ = top10_filter();
        let _ = state.continue_watching.read().len();
        let _ = state.platform_items.read().len();
        let _ = state.trending_movies.read().len();
        let _ = state.trending_tv.read().len();
        let _ = document::eval(
            "requestAnimationFrame(function(){ window.__saveroSyncRailFades && window.__saveroSyncRailFades(); });",
        );
    });

    // Hydrate HD episode-specific stills + Title Logo PNGs for Continue Watching rows
    use_effect(move || {
        let cw_rows = state.continue_watching.read().clone();
        #[cfg(debug_assertions)]
        if crate::preview::requested_preview_screen().is_some() {
            return;
        }
        if !cw_rows.is_empty() {
            state.hydrate_continue_watching_media(cw_rows);
        }
    });

    let preferred_genres_memo = use_memo(move || {
        state
            .my_list
            .read()
            .iter()
            .flat_map(|m| m.genre_ids.iter().copied())
            .collect::<Vec<i32>>()
    });

    // Memoize recommendation scoring, full paginated trending mix & Top 10 pool
    let recs_memo = use_memo(move || {
        let tm = state.trending_movies.read();
        let tv = state.trending_tv.read();
        let cw = state.continue_watching.read();
        let pref_g = preferred_genres_memo.read();
        let mut pool = Vec::with_capacity(tm.len() + tv.len());
        pool.extend(tm.iter().cloned());
        pool.extend(tv.iter().cloned());
        rank_recommendations(&pool, &cw, &pref_g, 18)
    });

    let top10_memo = use_memo(move || {
        let mode = top10_filter();
        let tm = state.trending_movies.read();
        let tv = state.trending_tv.read();
        match mode.as_str() {
            "movie" => tm.iter().take(10).cloned().collect::<Vec<_>>(),
            "tv" => tv.iter().take(10).cloned().collect::<Vec<_>>(),
            _ => {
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
            }
        }
    });

    // Silent Viewport Trailer & Artwork Prefetch:
    // Pre-hydrates trailer_youtube_key + certification for visible Home cards (4 concurrent) so
    // hovering any poster starts its trailer in ~300ms with ZERO TMDB wait!
    let mut prefetched_trailer_ids =
        use_signal(std::collections::HashSet::<(CinemaMediaType, i64)>::new);
    {
        let tm_len = state.trending_movies.read().len();
        let tv_len = state.trending_tv.read().len();
        let plat_len = state.platform_items.read().len();
        let mood_len = state.cinema_mood_items.read().len();
        let seas_len = state.seasonal_items.read().len();
        use_effect(use_reactive!(|(
            tm_len,
            tv_len,
            plat_len,
            mood_len,
            seas_len,
        )| {
            let _ = (tm_len, tv_len, plat_len, mood_len, seas_len);
            if state.active_playback.peek().is_some() {
                return;
            }
            if std::env::var("SAVERO_UI_PREVIEW")
                .ok()
                .is_some_and(|v| !v.trim().is_empty())
            {
                return;
            }
            let mut targets: Vec<(CinemaMediaType, i64)> = Vec::with_capacity(16);
            {
                let already = prefetched_trailer_ids.peek();
                let cache = state.card_artworks.peek();
                let mut push_from = |items: &[CinemaCatalogItem], take_n: usize| {
                    for it in items.iter().take(take_n) {
                        if targets.len() >= 16 {
                            break;
                        }
                        if it.tmdb_id <= 0 {
                            continue;
                        }
                        let key = (it.media_type, it.tmdb_id);
                        if already.contains(&key) || targets.contains(&key) {
                            continue;
                        }
                        let already_enriched = it.trailer_youtube_key.is_some()
                            || cache.get(&key).is_some_and(|a| {
                                a.trailer_youtube_key.is_some()
                                    || a.titled_backdrop_url.is_some()
                                    || a.logo_url.is_some()
                                    || a.certification.is_some()
                                    || !a.genres.is_empty()
                            });
                        if !already_enriched {
                            targets.push(key);
                        }
                    }
                };
                push_from(&state.seasonal_items.peek(), 3);
                push_from(&state.platform_items.peek(), 4);
                push_from(&state.cinema_mood_items.peek(), 4);
                push_from(&state.trending_movies.peek(), 4);
                push_from(&state.trending_tv.peek(), 4);
            }
            if targets.is_empty() {
                return;
            }
            {
                let mut set = prefetched_trailer_ids.write();
                for &k in &targets {
                    set.insert(k);
                }
            }
            let tmdb = (state.tmdb)();
            spawn(async move {
                // Let initial Cinema Home paint & first scroll stay 100% lag-free before prefetching
                tokio::time::sleep(std::time::Duration::from_millis(900)).await;
                for chunk in targets.chunks(4) {
                    if state.active_playback.peek().is_some() {
                        break;
                    }
                    let mut handles = Vec::with_capacity(chunk.len());
                    for &(mt, tid) in chunk {
                        let client = tmdb.clone();
                        handles.push(tokio::spawn(async move {
                            (mt, tid, client.fetch_card_artwork(mt, tid).await)
                        }));
                    }
                    // Batch all 4 chunk results into ONE single signal write -> 4x fewer VDOM diff waves!
                    let mut batch = Vec::with_capacity(chunk.len());
                    for h in handles {
                        if let Ok((mt, tid, Some(fetched))) = h.await {
                            batch.push(((mt, tid), fetched));
                        }
                    }
                    if !batch.is_empty() {
                        state.card_artworks.write().extend(batch);
                    }
                    tokio::time::sleep(std::time::Duration::from_millis(240)).await;
                }
            });
        }));
    }

    let active_playback = (state.active_playback)();
    let cinema_pip = (state.cinema_pip_mode)();
    let cinema_fullscreen = (state.cinema_fullscreen)();
    let search_open = (state.cinema_search_open)();
    let discover_open = (state.cinema_discover_open)();
    let active_entity = state.cinema_entity_stack.read().last().cloned();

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

    // Keep-Alive Laman Player whenever an active playback exists (not in PiP):
    // Even if user opens Search, Discover, or an Actor/Studio page, the live paused player iframe stays
    // mounted underneath so pressing Back (<) resumes at 0ms with ZERO re-fetch!
    let player_alive = active_playback.is_some() && !cinema_pip;
    let player_visible = player_alive && !search_open && !discover_open && active_entity.is_none();

    if search_open || discover_open || active_entity.is_some() || player_alive {
        return rsx! {
            div { class: "atv-cinema-host",
                if let Some(item) = active_playback
                    && !cinema_pip
                {
                    div {
                        class: if player_visible {
                            "atv-tab-pane is-active"
                        } else {
                            "atv-tab-pane is-hidden-keepalive"
                        },
                        CinemaPlayerWorkspaceView { item, is_fullscreen: cinema_fullscreen }
                    }
                }
                if search_open {
                    CinemaFullSearchView {}
                } else if discover_open {
                    CinemaDiscoverView {}
                } else if let Some(route) = active_entity {
                    CinemaEntityPageView { route }
                }
                if search_open || discover_open {
                    CinemaContinuousPortal {
                        on_toggle_list: toggle_my_list,
                    }
                }
                CinemaWatchPartyInviteBanner {}
                CinemaCamGuardOverlay {}
            }
        };
    }

    let trending_movies = state.trending_movies.read();
    let trending_tv = state.trending_tv.read();
    let popular_anime = state.popular_anime.read();
    let recently_added_movies = state.recently_added_movies.read();
    let recently_added_series = state.recently_added_series.read();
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
    let plat_media_filter = (state.platform_media_filter)();
    let plat_loading_more = *state
        .cinema_rail_loading
        .read()
        .get("rail-platform")
        .unwrap_or(&false);
    let mood_loading_more = *state
        .cinema_rail_loading
        .read()
        .get("rail-mood")
        .unwrap_or(&false);

    // Keep Mood & Studio shelves clean while loading so temporary fallback posters never flash & swap!
    let mood_shelf_items: Vec<CinemaCatalogItem> = if !mood_items_remote.is_empty() {
        mood_items_remote.to_vec()
    } else if mood_loading {
        Vec::new()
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
        top10.to_vec()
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
    let hero_slides: Vec<CinemaCatalogItem> = {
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
    };
    let mylist_open = (state.cinema_mylist_open)();
    let hero_seasonal_badge = (active_season != SeasonalThemeKind::None && !mylist_open)
        .then_some(active_season.greeting_badge())
        .filter(|s| !s.is_empty());

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };

    let is_light_theme = state.prefs.read().theme.resolve().is_light;
    let is_catalog_loading = trending_movies.is_empty() && trending_tv.is_empty();
    let has_fullbleed_hero = !mylist_open && !hero_slides.is_empty();

    let season_attr = active_season.id();

    rsx! {
        div { class: "atv-cinema-shell", "data-season": "{season_attr}",
        div {
            class: "atv-cinema-scroll stage-fade",
            onscroll: move |_| {
                // Smoothly collapse any hovering Step 1/2 card when the user scrolls the main canvas
                state.close_hover_portal_animated();
            },
            // 1. Isolated Full-Bleed Hero Showcase (7-second rotation NEVER re-renders the shelves below!)
            if active_season == SeasonalThemeKind::Christmas && !mylist_open {
                ChristmasNeonGarlandSvg {}
            }
            if has_fullbleed_hero {
                CinemaHeroShowcase {
                    slides: hero_slides,
                    seasonal_badge: hero_seasonal_badge,
                    on_detail: open_detail,
                    on_toggle_list: toggle_my_list,
                }
            } else if is_catalog_loading && !mylist_open {
                div { class: "skel-hero-stage",
                    div { class: "skel-hero-content",
                        div { class: "skel-block", style: "width:240px;height:44px;border-radius:10px;" }
                        div { class: "skel-block", style: "width:160px;height:14px;border-radius:6px;" }
                        div { class: "skel-block", style: "width:420px;max-width:80vw;height:14px;border-radius:6px;" }
                        div { style: "display:flex;gap:10px;margin-top:8px;",
                            div { class: "skel-block", style: "width:110px;height:40px;border-radius:7px;" }
                            div { class: "skel-block", style: "width:140px;height:40px;border-radius:7px;" }
                        }
                    }
                }
            }

            div { class: if has_fullbleed_hero { "atv-cinema-inner over-hero" } else { "atv-cinema-inner" },
                if active_season != SeasonalThemeKind::None
                    && active_season != SeasonalThemeKind::Christmas
                    && !mylist_open
                {
                    div { class: "seasonal-festive-bar",
                        div { class: "seasonal-garland-lights" }
                    }
                }

                if is_catalog_loading && !mylist_open {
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

                if mylist_open {
                    section { class: "atv-shelf-section", style: "padding-top:12px;",
                        div { class: "atv-row-head",
                            div { style: "display:flex;align-items:center;gap:10px;",
                                button {
                                    class: "atv-arrow-btn",
                                    title: "Kembali ke Beranda Cinema",
                                    onclick: move |_| state.cinema_mylist_open.set(false),
                                    SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                                }
                                h2 { class: "atv-row-title", "My List Berdua" }
                                span { class: "tnum", style: "font-size:12px;color:var(--muted-ink);", "{my_list.len()} tontonan" }
                            }
                        }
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
                    // 2. Continue Watching Row (Sits directly inside Hero Bleed! Compact Seasonal + Quick Picker actions aligned right)
                    if !continue_watching.is_empty() {
                        section { class: "atv-shelf-section",
                            div { class: "atv-row-head",
                                h2 { class: "atv-row-title", "Lanjutkan Menonton" }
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
                                    button {
                                        class: "btn-ghost",
                                        style: "font-size:12px;",
                                        title: "Bersihkan seluruh riwayat tontonan kamu",
                                        onclick: move |_| {
                                            state.clear_continue_watching_history();
                                        },
                                        "Bersihkan semua"
                                    }
                                }
                            }
                            div { class: "atv-rail-wrap",
                                div { class: "atv-rail-edge left",
                                    button {
                                        class: "atv-edge-btn left",
                                        title: "Geser kiri",
                                        onclick: move |_| {
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-cw', -1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_LEFT, size: 18 }
                                    }
                                }
                                div { class: "atv-rail", id: "rail-cw",
                                    {
                                        let art_map = state.card_artworks.read();
                                        let stills_map = state.cw_episode_stills.read();
                                        rsx! {
                                            for cw in continue_watching.iter() {
                                                {
                                                    let pb = cw.to_playback_item();
                                                    let pb_key = pb.clone();
                                                    let pct = (cw.progress_fraction() * 100.0).clamp(4.0, 100.0);
                                                    let watcher = CoupleProfile::from_db(&cw.profile).unwrap_or(CoupleProfile::Savero);
                                                    let chibi_url = state.chibi_url(watcher, "bahagia");
                                                    let cw_mt = CinemaMediaType::from_db(&cw.media_type);
                                                    let is_series = cw_mt != CinemaMediaType::Movie;
                                                    let cw_art = cw.tmdb_id.and_then(|tid| {
                                                        art_map.get(&(cw_mt, tid)).or_else(|| match cw_mt {
                                                            CinemaMediaType::Anime => art_map.get(&(CinemaMediaType::Tv, tid)),
                                                            CinemaMediaType::Tv => art_map.get(&(CinemaMediaType::Anime, tid)),
                                                            CinemaMediaType::Movie => None,
                                                        })
                                                    });
                                                    let cw_titled = cw_art.and_then(|a| a.titled_backdrop_url.clone());
                                                    let cw_logo = cw_art.and_then(|a| a.logo_url.clone());
                                                    let ep_still_hit = if is_series {
                                                        cw.tmdb_id.and_then(|tid| {
                                                            stills_map.get(&(tid, cw.season.max(1), cw.episode.max(1)))
                                                        })
                                                    } else {
                                                        None
                                                    };
                                                    let ep_still_url = ep_still_hit.map(|(u, _)| u.clone());
                                                    let ep_name = ep_still_hit.and_then(|(_, n)| n.clone());

                                                    // For Series/Anime: prioritize the exact episode scene backdrop + transparent Title Logo PNG!
                                                    // For Movies (or episodes without a TMDB still): fall back cleanly to titled backdrop / backdrop / poster.
                                                    let using_ep_still = is_series && ep_still_url.is_some();
                                                    let show_logo_overlay = if using_ep_still {
                                                        true
                                                    } else {
                                                        cw_titled.is_none()
                                                    };
                                                    let thumb = if using_ep_still {
                                                        ep_still_url
                                                    } else {
                                                        cw_titled
                                                            .or_else(|| pb.card_backdrop_url())
                                                            .or_else(|| pb.poster_url())
                                                    };

                                                    let cw_dom_id = format!("cw-card-{}", cw.id);
                                                    let cw_dom_click = cw_dom_id.clone();
                                                    let cw_dom_key = cw_dom_id.clone();
                                                    let cw_rm_id = cw.id.clone();
                                                    let cw_rm_title = cw.title.clone();
                                                    let card_tooltip = match &ep_name {
                                                        Some(en) if is_series => format!("{} — S{} E{} {}", cw.title, cw.season, cw.episode, en),
                                                        _ if is_series => format!("{} — S{} E{}", cw.title, cw.season, cw.episode),
                                                        _ => cw.title.clone(),
                                                    };
                                                    rsx! {
                                                        div {
                                                            key: "cw-{cw.id}",
                                                            id: "{cw_dom_id}",
                                                            role: "button",
                                                            tabindex: 0,
                                                            class: "atv-cw-card",
                                                            title: "{card_tooltip}",
                                                            onclick: move |_| {
                                                                let _ = document::eval(&format!(
                                                                    "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('{cw_dom_click}');"
                                                                ));
                                                                state.cinema_consecutive_binge_eps.set(0);
                                                                state.open_cinema_player(pb.clone(), true);
                                                            },
                                                            onkeydown: move |ev| {
                                                                if matches!(ev.key(), Key::Enter) {
                                                                    let _ = document::eval(&format!(
                                                                        "window.__saveroFlipCaptureEl && window.__saveroFlipCaptureEl('{cw_dom_key}');"
                                                                    ));
                                                                    state.cinema_consecutive_binge_eps.set(0);
                                                                    state.open_cinema_player(pb_key.clone(), true);
                                                                }
                                                            },
                                                            div { class: if using_ep_still { "atv-cw-media is-ep-still" } else { "atv-cw-media" },
                                                                if let Some(img_u) = thumb {
                                                                    img { class: "atv-cw-img poster-reveal", src: "{img_u}", loading: "lazy", decoding: "async" }
                                                                }
                                                                div { class: if using_ep_still { "atv-cw-scrim is-ep-still" } else { "atv-cw-scrim" } }
                                                                if show_logo_overlay {
                                                                    if let Some(logo) = &cw_logo {
                                                                        img { class: "atv-card-logo-overlay atv-cw-logo", src: "{logo}", alt: "{cw.title}", loading: "lazy", decoding: "async" }
                                                                    } else {
                                                                        span { class: "atv-card-text-overlay atv-cw-text-logo clamp-2", "{cw.title}" }
                                                                    }
                                                                }
                                                                button {
                                                                    class: "atv-cw-remove-btn",
                                                                    r#type: "button",
                                                                    title: "Hapus dari riwayat",
                                                                    "aria-label": "Hapus {cw.title} dari riwayat",
                                                                    onclick: move |ev| {
                                                                        ev.stop_propagation();
                                                                        state.remove_continue_watching_item(
                                                                            cw_rm_id.clone(),
                                                                            cw_rm_title.clone(),
                                                                        );
                                                                    },
                                                                    SvgIcon { path: ICON_CLOSE, size: 12 }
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
                                                                div { class: "atv-card-sub atv-cw-sub tnum",
                                                                    span { class: "atv-cw-meta-fixed", "{cw.profile}" }
                                                                    if is_series {
                                                                        span { class: "atv-cw-meta-fixed", "S{cw.season} E{cw.episode}" }
                                                                    }
                                                                    if let Some(ref ename) = ep_name {
                                                                        span { class: "atv-cw-ep-name truncate", "{ename}" }
                                                                    }
                                                                    span { class: "atv-cw-meta-fixed", "{format_mm_ss(cw.position_sec)}" }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                div { class: "atv-rail-edge right",
                                    button {
                                        class: "atv-edge-btn right",
                                        title: "Geser kanan",
                                        onclick: move |_| {
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-cw', 1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 18 }
                                    }
                                }
                            }
                        }
                    }

                    // 3. My List Row Directly Below Continue Watching (dx.bi Home placement + quick Topbar access!)
                    if !my_list.is_empty() {
                        CinemaTitledShelf {
                            rail_id: "rail-mylist",
                            title: "My List Berdua".to_owned(),
                            items: my_list.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    // 4. ALWAYS-SHOWN Studio Hub + Studio Content Row
                    section { class: "atv-shelf-section atv-studio-section",
                        div { class: "atv-row-head atv-studio-head",
                            div { class: "atv-studio-title-wrap",
                                h2 { class: "atv-row-title", "Populer di {active_platform_label}" }
                            }
                            div { class: "atv-row-head-controls",
                                if continue_watching.is_empty() {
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
                                div { class: "atv-row-micro-seg",
                                    for (lbl, fk, fm) in [
                                        ("Semua", "all", None),
                                        ("Film", "movie", Some(CinemaMediaType::Movie)),
                                        ("Serial", "tv", Some(CinemaMediaType::Tv)),
                                    ] {
                                        {
                                            let is_act = match fm {
                                                None => plat_media_filter.is_none(),
                                                Some(CinemaMediaType::Movie) => plat_media_filter == Some(CinemaMediaType::Movie),
                                                Some(_) => matches!(plat_media_filter, Some(CinemaMediaType::Tv | CinemaMediaType::Anime)),
                                            };
                                            let pid_click = active_platform_id.clone();
                                            rsx! {
                                                button {
                                                    key: "plat-f-{fk}",
                                                    class: if is_act { "atv-micro-seg-btn active" } else { "atv-micro-seg-btn" },
                                                    onclick: move |_| {
                                                        state.load_platform_catalog(pid_click.clone(), fk, fm);
                                                    },
                                                    "{lbl}"
                                                }
                                            }
                                        }
                                    }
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
                                                let cur_fm = *state.platform_media_filter.peek();
                                                let (nav_key, nav_mt) = match cur_fm {
                                                    Some(CinemaMediaType::Movie) => ("movie", Some(CinemaMediaType::Movie)),
                                                    Some(CinemaMediaType::Tv) => ("tv", Some(CinemaMediaType::Tv)),
                                                    Some(CinemaMediaType::Anime) => ("anime", Some(CinemaMediaType::Anime)),
                                                    None => ("all", None),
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
                            div { class: "atv-rail-wrap",
                                div { class: "atv-rail", id: "rail-platform",
                                    for sk in 0..6 {
                                        div { key: "skel-plat-{sk}", class: "atv-16x9-card atv-skel-card",
                                            div { class: "skel-block", style: "width:100%;aspect-ratio:16/9;border-radius:12px;" }
                                        }
                                    }
                                }
                            }
                        } else {
                            div { class: "atv-rail-wrap",
                                div { class: "atv-rail-edge left",
                                    button {
                                        class: "atv-edge-btn left",
                                        title: "Geser kiri",
                                        onclick: move |_| {
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-platform', -1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_LEFT, size: 18 }
                                    }
                                }
                                div { class: "atv-rail", id: "rail-platform",
                                    for item in studio_display_items.iter().take(state.rail_visible_limit("rail-platform")) {
                                        TitledBackdropCard {
                                            key: "plat-{active_platform_id}-{item.media_type.as_str()}-{item.tmdb_id}",
                                            rail_id: "rail-platform",
                                            item: item.clone(),
                                            on_select: open_detail,
                                        }
                                    }
                                    if plat_loading_more {
                                        for sk in 0..2 {
                                            div { key: "more-plat-{sk}", class: "atv-16x9-card atv-more-skel",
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
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-platform', 1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 18 }
                                    }
                                }
                            }
                        }
                    }

                    // 4b. Calendar-Aware Seasonal Holiday Shelf (e.g. "Spesial Natal Berdua" on Dec 27!)
                    if active_season != SeasonalThemeKind::None && !seasonal_items.is_empty() {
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
                                                    state.load_mood_catalog(preset, None);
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
                                div { class: "atv-rail-wrap",
                                    div { class: "atv-rail", id: "rail-mood",
                                        for sk in 0..6 {
                                            div { key: "skel-m-{sk}", class: "atv-16x9-card atv-skel-card",
                                                div { class: "skel-block", style: "width:100%;aspect-ratio:16/9;border-radius:12px;" }
                                            }
                                        }
                                    }
                                }
                            } else {
                                div { class: "atv-rail-wrap",
                                    div { class: "atv-rail-edge left",
                                        button {
                                            class: "atv-edge-btn left",
                                            title: "Geser kiri",
                                            onclick: move |_| {
                                                let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-mood', -1);");
                                            },
                                            SvgIcon { path: ICON_CHEVRON_LEFT, size: 18 }
                                        }
                                    }
                                    div { class: "atv-rail", id: "rail-mood",
                                        for item in mood_shelf_items.iter().take(state.rail_visible_limit("rail-mood")) {
                                            TitledBackdropCard {
                                                key: "mood-{effective_mood.id()}-{item.media_type.as_str()}-{item.tmdb_id}",
                                                rail_id: "rail-mood",
                                                item: item.clone(),
                                                on_select: open_detail,
                                            }
                                        }
                                        if mood_loading_more {
                                            for sk in 0..2 {
                                                div { key: "more-mood-{sk}", class: "atv-16x9-card atv-more-skel",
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
                                                let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-mood', 1);");
                                            },
                                            SvgIcon { path: ICON_CHEVRON_RIGHT, size: 18 }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 6. Weapon #2 — Conversational Personal History Row ("Karena kalian baru nonton [Judul]")
                    if let Some(ref b_title) = because_title
                        && !because_items.is_empty()
                    {
                        CinemaTitledShelf {
                            rail_id: "rail-because",
                            title: format!("Karena kalian baru nonton {b_title}"),
                            items: because_items.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    // 7. Top 10 Hari Ini (GogoFlix-Perfected Theme-Accented Numerals, Hover Fill/Slide + Micro-Filter!)
                    //    Note: Duplicate shelves (`Sedang Tren Minggu Ini`, `Serial Populer`, `Film Populer`)
                    //    were intentionally pruned — Top 10 (Semua|Film|Serial) + Pilihan Untuk Kalian cover them cleanly!
                    if !top10.is_empty() {
                        section { class: "atv-shelf-section",
                            div { class: "atv-row-head",
                                div { class: "atv-top10-head-lockup",
                                    span { class: "atv-top10-hero-badge", "TOP 10" }
                                    h2 { class: "atv-row-title", "Hari Ini" }
                                }
                                div { class: "atv-row-head-controls",
                                    div { class: "atv-row-micro-seg",
                                        for (lbl, fk) in [("Semua", "all"), ("Film", "movie"), ("Serial", "tv")] {
                                            button {
                                                key: "t10f-{fk}",
                                                class: if top10_filter() == fk { "atv-micro-seg-btn active" } else { "atv-micro-seg-btn" },
                                                onclick: move |_| {
                                                    top10_filter.set(fk.to_owned());
                                                    let _ = document::eval("window.__saveroResetRail && window.__saveroResetRail('rail-top10');");
                                                },
                                                "{lbl}"
                                            }
                                        }
                                    }
                                    div { class: "atv-rail-arrows",
                                        button {
                                            class: "atv-arrow-btn",
                                            title: "Geser kiri",
                                            onclick: move |_| {
                                                let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-top10', -1);");
                                            },
                                            SvgIcon { path: ICON_CHEVRON_LEFT, size: 15 }
                                        }
                                        button {
                                            class: "atv-arrow-btn",
                                            title: "Geser kanan",
                                            onclick: move |_| {
                                                let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-top10', 1);");
                                            },
                                            SvgIcon { path: ICON_CHEVRON_RIGHT, size: 15 }
                                        }
                                    }
                                }
                            }
                            div { class: "atv-rail-wrap",
                                div { class: "atv-rail-edge left",
                                    button {
                                        class: "atv-edge-btn left",
                                        title: "Geser kiri",
                                        onclick: move |_| {
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-top10', -1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_LEFT, size: 18 }
                                    }
                                }
                                div { class: "atv-rail top10", id: "rail-top10",
                                    for (idx, item) in top10.iter().enumerate() {
                                        {
                                            let rank = idx + 1;
                                            let item_sel = item.clone();
                                            let t10_id = format!("t10-{}-{}-{}", top10_filter(), item.media_type.as_str(), item.tmdb_id);
                                            rsx! {
                                                button {
                                                    key: "{t10_id}",
                                                    class: "atv-top10-card",
                                                    onclick: move |_| open_detail(item_sel.clone()),
                                                    span { class: "atv-top10-num-wrap tnum",
                                                        span { class: "atv-top10-num atv-top10-num-outline", "{rank}" }
                                                        span { class: "atv-top10-num atv-top10-num-glow", "aria-hidden": "true", "{rank}" }
                                                    }
                                                    div { class: "atv-top10-poster",
                                                        div { class: "atv-top10-seam" }
                                                        if let Some(p) = item.poster_url() {
                                                            img { class: "atv-top10-img poster-reveal", src: "{p}", alt: "{item.title}", loading: "lazy", decoding: "async" }
                                                        }
                                                        div { class: "atv-top10-hover",
                                                            span { class: "atv-top10-play",
                                                                SvgIcon { path: ICON_PLAY, size: 18, filled: true }
                                                            }
                                                            div { class: "atv-top10-info",
                                                                span { class: "atv-top10-title clamp-2", "{item.title}" }
                                                                div { class: "atv-top10-meta tnum",
                                                                    span { class: "atv-top10-kind", "{item.media_type.label()}" }
                                                                    if item.vote_average > 0.0 {
                                                                        span { class: "atv-top10-rate",
                                                                            SvgIcon { path: ICON_STAR, size: 10, filled: true }
                                                                            "{item.vote_average:.1}"
                                                                        }
                                                                    }
                                                                    if let Some(y) = item.release_year {
                                                                        span { "{y}" }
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
                                div { class: "atv-rail-edge right",
                                    button {
                                        class: "atv-edge-btn right",
                                        title: "Geser kanan",
                                        onclick: move |_| {
                                            let _ = document::eval("window.__saveroScrollRail && window.__saveroScrollRail('rail-top10', 1);");
                                        },
                                        SvgIcon { path: ICON_CHEVRON_RIGHT, size: 18 }
                                    }
                                }
                            }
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

                    CinemaTitledShelf {
                        rail_id: "rail-anime",
                        title: "Anime Populer".to_owned(),
                        items: popular_anime.to_vec(),
                        on_select: open_detail,
                    }

                    if !latest_comments.is_empty() {
                        section { class: "atv-shelf-section", style: "padding-bottom:18px;",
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

                    // 2 Separate Server-Synced Recently Added Rows (>= 2024, Ring-Buffer Pruned) at the VERY BOTTOM!
                    if !recently_added_movies.is_empty() {
                        CinemaTitledShelf {
                            rail_id: "rail-recent-movies",
                            title: "Baru Ditambahkan — Film".to_owned(),
                            items: recently_added_movies.to_vec(),
                            on_select: open_detail,
                        }
                    }

                    if !recently_added_series.is_empty() {
                        div { style: "padding-bottom:36px;",
                            CinemaTitledShelf {
                                rail_id: "rail-recent-series",
                                title: "Baru Ditambahkan — Serial".to_owned(),
                                items: recently_added_series.to_vec(),
                                on_select: open_detail,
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
            CinemaWatchPartyInviteBanner {}
            CinemaCamGuardOverlay {}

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
                                let feat_tags = derive_mood_tags(feat).join(", ");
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
                                                if !feat_tags.is_empty() {
                                                    span { "{feat_tags}" }
                                                }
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
                                                            div { class: "qp-sel-sub tnum",
                                                                span { class: "atv-match-pct", "{pct}% Cocok" }
                                                                if let Some(y) = cand.release_year { span { "{y}" } }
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
