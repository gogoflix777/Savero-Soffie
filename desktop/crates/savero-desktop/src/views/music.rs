//! Borderless Apple Music × Spotify Desktop Hybrid Workspace (Zero Box-in-Box):
//! Left hairline Library rail + Borderless Ambient Main Canvas + Sleek Right Now Playing Panel
//! [Poster | Spinning Vinyl + Tonearm | Synced MV + Frameless Blurred Lyrics + Next in Queue].

use crate::icons::{
    EqualizerBarsSvg, ICON_CLOCK, ICON_CLOSE, ICON_HEART, ICON_HOME, ICON_LIST, ICON_MUSIC,
    ICON_PLAY, ICON_PLUS, ICON_SEARCH, ICON_USERS, SvgIcon, VinylTonearmSvg,
};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_core::embed_providers::build_clean_youtube_embed_url;
use savero_core::models::{MusicPlayerSkin, MusicTrack, format_mm_ss};

#[derive(Clone, PartialEq, Eq)]
enum MusicSection {
    Home,
    Search,
    Liked,
    History,
    Playlist(String),
}

#[component]
pub fn MusicWorkspaceView() -> Element {
    let mut state = use_context::<AppState>();
    let mut section = use_signal(|| MusicSection::Home);
    let mut search_query = use_signal(String::new);
    let mut search_results = use_signal(Vec::<MusicTrack>::new);
    let mut searching = use_signal(|| false);

    let couple_tracks = (state.couple_tracks)();
    let playlists = (state.playlists)();
    let history = (state.play_history)();
    let partner_now = (state.partner_listening)();
    let current_track = (state.current_track)();
    let queue = (state.queue)();
    let queue_idx = (state.queue_index)();
    let is_playing = (state.is_playing)();
    let skin = (state.player_skin)();
    let mv_vid = (state.mv_video_id)();
    let right_open = (state.music_right_open)();

    let mut run_search = move || {
        let q = search_query().trim().to_owned();
        if q.is_empty() {
            return;
        }
        searching.set(true);
        section.set(MusicSection::Search);
        let ytm = (state.ytm)();
        spawn(async move {
            match ytm.search_songs(&q).await {
                Ok(found) => search_results.set(found),
                Err(e) => state.show_toast(format!("Pencarian musik gagal: {e}")),
            }
            searching.set(false);
        });
    };

    let mut play_from_list = move |tracks: Vec<MusicTrack>, idx: usize| {
        if let Some(chosen) = tracks.get(idx).cloned() {
            state.queue.set(tracks);
            state.queue_index.set(idx);
            state.play_track(chosen, true);
        }
    };

    let save_to_liked = move |track: MusicTrack| {
        let (Some(supa), Some(me)) = ((state.supabase)(), (state.profile)()) else {
            return;
        };
        spawn(async move {
            if supa
                .add_couple_track("Favorit Berdua", &track, me, true)
                .await
                .is_ok()
            {
                if let Ok(rows) = supa.load_couple_tracks().await {
                    state.couple_tracks.set(rows);
                }
                state.show_toast(format!("Tersimpan ke Lagu Disukai: {}", track.title));
            }
        });
    };

    let liked_count = couple_tracks.iter().filter(|r| r.is_favorite).count();

    let display_tracks: Vec<MusicTrack> = match section() {
        MusicSection::Home => couple_tracks.iter().map(|r| r.to_track()).collect(),
        MusicSection::Search => search_results(),
        MusicSection::Liked => couple_tracks
            .iter()
            .filter(|r| r.is_favorite)
            .map(|r| r.to_track())
            .collect(),
        MusicSection::History => history
            .iter()
            .map(|h| MusicTrack {
                id: h.youtube_video_id.clone(),
                youtube_video_id: Some(h.youtube_video_id.clone()),
                title: h.title.clone(),
                artist: h.artist.clone(),
                album: h.album.clone(),
                duration_seconds: h.duration_seconds,
                artwork_url: h.artwork_url.clone(),
            })
            .collect(),
        MusicSection::Playlist(ref name) => couple_tracks
            .iter()
            .filter(|r| r.playlist_name.eq_ignore_ascii_case(name))
            .map(|r| r.to_track())
            .collect(),
    };

    let history_tracks: Vec<MusicTrack> = history
        .iter()
        .map(|h| MusicTrack {
            id: h.youtube_video_id.clone(),
            youtube_video_id: Some(h.youtube_video_id.clone()),
            title: h.title.clone(),
            artist: h.artist.clone(),
            album: h.album.clone(),
            duration_seconds: h.duration_seconds,
            artwork_url: h.artwork_url.clone(),
        })
        .collect();

    let section_title = match section() {
        MusicSection::Home => "Untuk Kalian Berdua".to_owned(),
        MusicSection::Search => format!("Hasil untuk \"{}\"", search_query().trim()),
        MusicSection::Liked => "Lagu Disukai".to_owned(),
        MusicSection::History => "Baru Saja Diputar".to_owned(),
        MusicSection::Playlist(ref n) => n.clone(),
    };

    let next_in_queue = queue.get(queue_idx + 1).cloned();

    let mut fav_artists: Vec<(String, Option<String>)> = Vec::new();
    for row in couple_tracks.iter() {
        let primary_artist = row
            .artist
            .split([',', '&'])
            .next()
            .unwrap_or(&row.artist)
            .trim()
            .to_owned();
        if !primary_artist.is_empty()
            && !fav_artists
                .iter()
                .any(|(a, _)| a.eq_ignore_ascii_case(&primary_artist))
        {
            fav_artists.push((primary_artist, row.artwork_url.clone()));
        }
        if fav_artists.len() >= 10 {
            break;
        }
    }

    let layout_cls = if right_open {
        "music-shell stage-fade"
    } else {
        "music-shell no-right stage-fade"
    };

    rsx! {
        div { class: "{layout_cls}",
            // LEFT HAIRLINE RAIL: Koleksi & Playlist (no boxed card frame!)
            aside { class: "music-rail",
                div { class: "music-rail-section",
                    span { class: "music-rail-heading", "Koleksi" }
                    button {
                        class: if section() == MusicSection::Home { "music-nav-row active" } else { "music-nav-row" },
                        onclick: move |_| section.set(MusicSection::Home),
                        SvgIcon { path: ICON_HOME, size: 15 }
                        span { class: "truncate", "Beranda" }
                    }
                    button {
                        class: if section() == MusicSection::Liked { "music-nav-row active" } else { "music-nav-row" },
                        onclick: move |_| section.set(MusicSection::Liked),
                        SvgIcon { path: ICON_HEART, size: 15, filled: true }
                        span { class: "truncate", "Disukai ({liked_count})" }
                    }
                    button {
                        class: if section() == MusicSection::History { "music-nav-row active" } else { "music-nav-row" },
                        onclick: move |_| section.set(MusicSection::History),
                        SvgIcon { path: ICON_CLOCK, size: 15 }
                        span { class: "truncate", "Riwayat" }
                    }
                }

                if !playlists.is_empty() {
                    div { class: "music-rail-section",
                        span { class: "music-rail-heading", "Playlist Berdua" }
                        for pl in playlists.iter() {
                            {
                                let pl_name = pl.name.clone();
                                let active = section() == MusicSection::Playlist(pl_name.clone());
                                rsx! {
                                    button {
                                        key: "{pl.id}",
                                        class: if active { "music-nav-row active" } else { "music-nav-row" },
                                        onclick: move |_| section.set(MusicSection::Playlist(pl_name.clone())),
                                        SvgIcon { path: ICON_LIST, size: 14 }
                                        span { class: "truncate", "{pl.name}" }
                                    }
                                }
                            }
                        }
                    }
                }

                if let Some(p_now) = &partner_now {
                    {
                        let track_join = MusicTrack {
                            id: p_now.youtube_video_id.clone(),
                            youtube_video_id: Some(p_now.youtube_video_id.clone()),
                            title: p_now.title.clone(),
                            artist: p_now.artist.clone(),
                            album: p_now.album.clone(),
                            duration_seconds: p_now.duration_seconds,
                            artwork_url: p_now.artwork_url.clone(),
                        };
                        rsx! {
                            div { class: "music-partner-strip",
                                div { style: "display:flex;align-items:center;justify-content:space-between;gap:6px;font-size:11px;color:var(--secondary-ink);",
                                    div { style: "display:flex;align-items:center;gap:6px;min-width:0;",
                                        span { class: if p_now.is_playing { "presence-dot" } else { "presence-dot offline" } }
                                        span { class: "truncate", "{p_now.profile}" }
                                    }
                                    if p_now.is_playing {
                                        EqualizerBarsSvg { size: 11 }
                                    }
                                }
                                div { style: "display:flex;align-items:center;gap:8px;min-width:0;",
                                    if let Some(art) = &p_now.artwork_url {
                                        img { src: "{art}", style: "width:34px;height:34px;border-radius:6px;object-fit:cover;flex-shrink:0;" }
                                    }
                                    div { style: "min-width:0;flex:1;",
                                        div { class: "truncate", style: "font-size:12px;font-weight:500;", "{p_now.title}" }
                                        div { class: "truncate", style: "font-size:11px;color:var(--muted-ink);", "{p_now.artist}" }
                                    }
                                }
                                button {
                                    class: "btn-secondary",
                                    style: "height:28px;font-size:11px;width:100%;border-radius:999px;",
                                    onclick: move |_| {
                                        state.is_jam_active.set(true);
                                        state.play_track(track_join.clone(), false);
                                    },
                                    SvgIcon { path: ICON_USERS, size: 12 }
                                    "Ikut Dengar"
                                }
                            }
                        }
                    }
                }
            }

            // CENTER: Borderless Ambient Canvas
            section { class: "music-main",
                div { class: "music-top-search",
                    div { class: "search-box", style: "flex:1;max-width:460px;height:38px;",
                        button {
                            class: "icon-btn",
                            style: "width:22px;height:22px;",
                            disabled: searching(),
                            onclick: move |_| run_search(),
                            SvgIcon { path: ICON_SEARCH, size: 14 }
                        }
                        input {
                            placeholder: "Cari lagu, artis, atau album",
                            value: "{search_query}",
                            oninput: move |ev| search_query.set(ev.value()),
                            onkeydown: move |ev| {
                                if ev.key() == Key::Enter {
                                    run_search();
                                }
                            },
                        }
                        if searching() {
                            div { class: "spinner", style: "width:14px;height:14px;" }
                        } else if !search_query().is_empty() {
                            button {
                                class: "icon-btn",
                                style: "width:22px;height:22px;",
                                onclick: move |_| {
                                    search_query.set(String::new());
                                    search_results.set(Vec::new());
                                    section.set(MusicSection::Home);
                                },
                                SvgIcon { path: ICON_CLOSE, size: 12 }
                            }
                        }
                    }

                    div { style: "display:flex;align-items:center;gap:6px;",
                        button {
                            class: if section() == MusicSection::Home { "sp-pill active" } else { "sp-pill" },
                            onclick: move |_| section.set(MusicSection::Home),
                            "Semua"
                        }
                        button {
                            class: if section() == MusicSection::Liked { "sp-pill active" } else { "sp-pill" },
                            onclick: move |_| section.set(MusicSection::Liked),
                            "Disukai"
                        }
                        button {
                            class: if section() == MusicSection::History { "sp-pill active" } else { "sp-pill" },
                            onclick: move |_| section.set(MusicSection::History),
                            "Riwayat"
                        }
                    }
                }

                div { class: "music-body",
                    // Quick Resume Grid (borderless tinted tiles)
                    if section() == MusicSection::Home && !couple_tracks.is_empty() {
                        div { class: "sp-quick-grid",
                            for (idx, row) in couple_tracks.iter().take(6).enumerate() {
                                {
                                    let tracks_all: Vec<MusicTrack> = couple_tracks.iter().map(|r| r.to_track()).collect();
                                    rsx! {
                                        button {
                                            key: "q-{row.id}",
                                            class: "sp-quick-card",
                                            onclick: move |_| play_from_list(tracks_all.clone(), idx),
                                            if let Some(art) = &row.artwork_url {
                                                img { class: "sp-quick-art", src: "{art}", loading: "lazy", decoding: "async" }
                                            } else {
                                                div { class: "sp-quick-art",
                                                    SvgIcon { path: ICON_MUSIC, size: 18 }
                                                }
                                            }
                                            div { style: "min-width:0;flex:1;",
                                                div { class: "truncate", style: "font-size:13px;font-weight:600;", "{row.title}" }
                                                div { class: "truncate", style: "font-size:11px;color:var(--secondary-ink);", "{row.artist}" }
                                            }
                                            span { class: "sp-fab-play",
                                                SvgIcon { path: ICON_PLAY, size: 14, filled: true }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Recently Played Square Artwork Shelf
                    if section() == MusicSection::Home && !history_tracks.is_empty() {
                        div { style: "display:flex;flex-direction:column;gap:12px;min-width:0;",
                            h2 { class: "atv-row-title", "Baru Saja Diputar" }
                            div { class: "sp-shelf",
                                for (idx, tr) in history_tracks.iter().take(10).enumerate() {
                                    {
                                        let list_clone = history_tracks.clone();
                                        rsx! {
                                            button {
                                                key: "sh-{idx}-{tr.id}",
                                                class: "sp-album-card",
                                                onclick: move |_| play_from_list(list_clone.clone(), idx),
                                                div { class: "sp-album-art-wrap",
                                                    if let Some(art) = &tr.artwork_url {
                                                        img { src: "{art}", loading: "lazy", decoding: "async" }
                                                    } else {
                                                        div {
                                                            style: "width:100%;height:100%;display:flex;align-items:center;justify-content:center;color:var(--muted-ink);",
                                                            SvgIcon { path: ICON_MUSIC, size: 28 }
                                                        }
                                                    }
                                                    span { class: "sp-fab-play",
                                                        SvgIcon { path: ICON_PLAY, size: 16, filled: true }
                                                    }
                                                }
                                                div { style: "width:100%;min-width:0;",
                                                    div { class: "truncate", style: "font-size:13px;font-weight:500;", "{tr.title}" }
                                                    div { class: "truncate", style: "font-size:12px;color:var(--secondary-ink);", "{tr.artist}" }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Circular Favorite Artists Shelf
                    if section() == MusicSection::Home && !fav_artists.is_empty() {
                        div { style: "display:flex;flex-direction:column;gap:12px;min-width:0;",
                            h2 { class: "atv-row-title", "Artis Favorit" }
                            div { class: "sp-shelf",
                                for (artist_name, art_opt) in fav_artists.iter() {
                                    {
                                        let q_name = artist_name.clone();
                                        rsx! {
                                            button {
                                                key: "art-{artist_name}",
                                                class: "sp-artist-card",
                                                onclick: move |_| {
                                                    search_query.set(q_name.clone());
                                                    run_search();
                                                },
                                                div { class: "sp-artist-avatar",
                                                    if let Some(art) = art_opt {
                                                        img { src: "{art}", loading: "lazy", decoding: "async" }
                                                    } else {
                                                        SvgIcon { path: ICON_MUSIC, size: 24 }
                                                    }
                                                }
                                                span { class: "truncate", style: "font-size:13px;font-weight:500;text-align:center;", "{artist_name}" }
                                                span { style: "font-size:11px;color:var(--muted-ink);", "Artis" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Borderless Hairline Track Table
                    div { style: "display:flex;flex-direction:column;gap:10px;min-width:0;",
                        h2 { class: "atv-row-title", "{section_title}" }
                        div { class: "sp-track-table",
                            if display_tracks.is_empty() {
                                div {
                                    style: "padding:36px 0;color:var(--muted-ink);font-size:13px;",
                                    if searching() {
                                        "Mencari lagu di YouTube Music..."
                                    } else {
                                        "Belum ada lagu di daftar ini."
                                    }
                                }
                            } else {
                                div { class: "sp-track-head",
                                    span { style: "text-align:center;", "#" }
                                    span {}
                                    span { "Judul" }
                                    span { class: "sp-track-artist-col", "Artis" }
                                    span { style: "text-align:right;", "Durasi" }
                                    span {}
                                }
                                if searching() {
                                    for si in 0..6 {
                                        div { key: "skel-tr-{si}", class: "sp-track-row", style: "pointer-events:none;",
                                            div { class: "skel-block", style: "width:16px;height:12px;border-radius:4px;margin:auto;" }
                                            div { class: "skel-block", style: "width:38px;height:38px;border-radius:6px;" }
                                            div { style: "display:flex;flex-direction:column;gap:5px;",
                                                div { class: "skel-block", style: "width:66%;height:12px;border-radius:4px;" }
                                                div { class: "skel-block", style: "width:40%;height:10px;border-radius:4px;" }
                                            }
                                            div { class: "skel-block", style: "width:54%;height:11px;border-radius:4px;" }
                                            div { class: "skel-block", style: "width:32px;height:11px;border-radius:4px;" }
                                            div {}
                                        }
                                    }
                                }
                                for (idx, tr) in display_tracks.iter().enumerate() {
                                    {
                                        let is_cur = current_track
                                            .as_ref()
                                            .is_some_and(|c| c.video_id() == tr.video_id());
                                        let list_clone = display_tracks.clone();
                                        let tr_like = tr.clone();
                                        rsx! {
                                            div {
                                                key: "tr-{idx}-{tr.id}",
                                                class: if is_cur { "sp-track-row playing" } else { "sp-track-row" },
                                                onclick: move |_| play_from_list(list_clone.clone(), idx),
                                                div { class: "sp-row-num tnum",
                                                    if is_cur && is_playing {
                                                        EqualizerBarsSvg { size: 13 }
                                                    } else {
                                                        span {
                                                            class: "sp-row-idx",
                                                            style: if is_cur { "color:var(--accent);font-weight:600;" } else { "" },
                                                            "{idx + 1}"
                                                        }
                                                        span { class: "sp-row-play-hover",
                                                            SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                                        }
                                                    }
                                                }
                                                if let Some(art) = &tr.artwork_url {
                                                    img { class: "sp-track-cover", src: "{art}", loading: "lazy", decoding: "async" }
                                                } else {
                                                    div {
                                                        class: "sp-track-cover",
                                                        style: "display:flex;align-items:center;justify-content:center;color:var(--muted-ink);",
                                                        SvgIcon { path: ICON_MUSIC, size: 15 }
                                                    }
                                                }
                                                div { style: "min-width:0;display:flex;flex-direction:column;gap:1px;",
                                                    span {
                                                        class: "truncate",
                                                        style: if is_cur {
                                                            "font-size:13px;font-weight:600;color:var(--accent);"
                                                        } else {
                                                            "font-size:13px;font-weight:500;"
                                                        },
                                                        "{tr.title}"
                                                    }
                                                    span { class: "sp-track-sub-artist", "{tr.artist}" }
                                                }
                                                span { class: "sp-track-artist-col", "{tr.artist}" }
                                                span {
                                                    class: "tnum",
                                                    style: "font-size:12px;color:var(--muted-ink);text-align:right;",
                                                    "{format_mm_ss(tr.duration_seconds)}"
                                                }
                                                button {
                                                    class: "icon-btn",
                                                    style: "width:28px;height:28px;",
                                                    title: "Simpan ke Lagu Disukai",
                                                    onclick: move |ev| {
                                                        ev.stop_propagation();
                                                        save_to_liked(tr_like.clone());
                                                    },
                                                    SvgIcon { path: ICON_PLUS, size: 14 }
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

            // RIGHT HAIRLINE PANEL: Sedang Diputar [Poster | Vinyl | Synced MV + Frameless Blurred Lyrics]
            if right_open {
                aside { class: "music-np-rail",
                    div { class: "sp-right-header",
                        span { style: "font-size:13px;font-weight:600;", "Sedang Diputar" }
                        button {
                            class: "icon-btn",
                            style: "width:26px;height:26px;",
                            title: "Tutup panel",
                            onclick: move |_| state.music_right_open.set(false),
                            SvgIcon { path: ICON_CLOSE, size: 14 }
                        }
                    }

                    div { class: "segmented-control",
                        button {
                            class: if skin == MusicPlayerSkin::Poster { "segmented-btn active" } else { "segmented-btn" },
                            onclick: move |_| state.player_skin.set(MusicPlayerSkin::Poster),
                            "Poster"
                        }
                        button {
                            class: if skin == MusicPlayerSkin::Vinyl { "segmented-btn active" } else { "segmented-btn" },
                            onclick: move |_| state.player_skin.set(MusicPlayerSkin::Vinyl),
                            "Vinyl"
                        }
                        button {
                            class: if skin == MusicPlayerSkin::Mv { "segmented-btn active" } else { "segmented-btn" },
                            onclick: move |_| state.player_skin.set(MusicPlayerSkin::Mv),
                            "MV"
                        }
                    }

                    if let Some(track) = &current_track {
                        match skin {
                            MusicPlayerSkin::Poster => rsx! {
                                if let Some(art) = &track.artwork_url {
                                    img { class: "sp-np-art", src: "{art}", decoding: "async" }
                                } else {
                                    div {
                                        class: "sp-np-art",
                                        style: "display:flex;align-items:center;justify-content:center;color:var(--muted-ink);",
                                        SvgIcon { path: ICON_MUSIC, size: 40 }
                                    }
                                }
                            },
                            MusicPlayerSkin::Vinyl => rsx! {
                                div { class: "vinyl-stage",
                                    div {
                                        class: if is_playing { "vinyl-disc is-playing" } else { "vinyl-disc" },
                                        div { class: "vinyl-sheen" }
                                        if let Some(art) = &track.artwork_url {
                                            img { class: "vinyl-label", src: "{art}", decoding: "async" }
                                        }
                                        div { class: "vinyl-spindle" }
                                    }
                                    VinylTonearmSvg { engaged: is_playing }
                                }
                            },
                            MusicPlayerSkin::Mv => {
                                let mv_id = mv_vid
                                    .clone()
                                    .unwrap_or_else(|| track.video_id().to_owned());
                                let initial_sec = (*state.music_time.peek()).max(0.0).round() as u64;
                                let mv_url = build_clean_youtube_embed_url(
                                    &mv_id,
                                    true,
                                    initial_sec,
                                );
                                rsx! {
                                    div {
                                        style: "width:100%;aspect-ratio:16/9;border-radius:10px;overflow:hidden;background:#000;",
                                        iframe {
                                            key: "mv-{mv_id}",
                                            src: "{mv_url}",
                                            style: "width:116%;height:116%;margin-left:-8%;margin-top:-8%;border:none;",
                                            allow: "autoplay; encrypted-media",
                                        }
                                    }
                                }
                            }
                        }

                        div { style: "display:flex;align-items:center;justify-content:space-between;gap:8px;min-width:0;",
                            div { style: "min-width:0;flex:1;display:flex;flex-direction:column;gap:2px;",
                                h3 { class: "truncate", style: "font-size:16px;font-weight:600;letter-spacing:-0.01em;", "{track.title}" }
                                span { class: "truncate", style: "font-size:13px;color:var(--secondary-ink);", "{track.artist}" }
                            }
                            {
                                let tr_fav = track.clone();
                                rsx! {
                                    button {
                                        class: "icon-btn",
                                        title: "Simpan ke Lagu Disukai",
                                        onclick: move |_| save_to_liked(tr_fav.clone()),
                                        SvgIcon { path: ICON_HEART, size: 16 }
                                    }
                                }
                            }
                        }

                        // Isolated Synced Lyrics Flow (only this leaf updates as music_time advances!)
                        MusicLyricsFlow {}

                        if let Some(next_tr) = next_in_queue {
                            div { style: "padding-top:12px;border-top:1px solid var(--separator);display:flex;flex-direction:column;gap:8px;",
                                span { style: "font-size:11px;font-weight:500;color:var(--muted-ink);",
                                    "Berikutnya di antrean"
                                }
                                button {
                                    style: "display:flex;align-items:center;gap:10px;text-align:left;min-width:0;",
                                    onclick: move |_| {
                                        let q = (state.queue)();
                                        let next_i = (state.queue_index)() + 1;
                                        if let Some(t) = q.get(next_i).cloned() {
                                            state.queue_index.set(next_i);
                                            state.play_track(t, true);
                                        }
                                    },
                                    if let Some(art) = &next_tr.artwork_url {
                                        img { src: "{art}", style: "width:36px;height:36px;border-radius:6px;object-fit:cover;flex-shrink:0;" }
                                    }
                                    div { style: "min-width:0;flex:1;",
                                        div { class: "truncate", style: "font-size:13px;font-weight:500;", "{next_tr.title}" }
                                        div { class: "truncate", style: "font-size:11px;color:var(--secondary-ink);", "{next_tr.artist}" }
                                    }
                                }
                            }
                        }
                    } else {
                        div {
                            style: "margin:auto;text-align:center;color:var(--muted-ink);font-size:13px;padding:24px 12px;",
                            "Pilih lagu untuk melihat Vinyl, MV resmi, dan lirik sinkron."
                        }
                    }
                }
            }
        }
    }
}

/// Isolated synced lyrics leaf so `music_time` ticks never re-render the music library or reload MV iframes.
#[component]
fn MusicLyricsFlow() -> Element {
    let mut state = use_context::<AppState>();
    let lyrics = (state.lyrics)();
    let music_time = (state.music_time)();

    if let Some(lyr) = &lyrics {
        let active_idx = lyr.active_line_index(music_time);
        let lyr_is_synced = lyr.is_synced;
        rsx! {
            div { class: "mv-lyrics-flow",
                for (i, line) in lyr.lines.iter().enumerate() {
                    {
                        let seek_sec = line.time_ms / 1000.0;
                        let is_act = active_idx == Some(i);
                        rsx! {
                            div {
                                key: "lyr-{line.id}",
                                class: if is_act { "lyric-line active" } else { "lyric-line" },
                                onclick: move |_| {
                                    if lyr_is_synced {
                                        state.music_time.set(seek_sec);
                                        let _ = document::eval(&format!(
                                            "window.__saveroSeekAudio && window.__saveroSeekAudio({seek_sec:.2});"
                                        ));
                                    }
                                },
                                "{line.text}"
                            }
                        }
                    }
                }
            }
        }
    } else {
        rsx! {
            div { style: "font-size:12px;color:var(--muted-ink);padding:4px 0;",
                "Lirik sinkron tampil otomatis saat tersedia."
            }
        }
    }
}
