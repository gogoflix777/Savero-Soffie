//! Spotify Desktop 3-Column Music Workspace:
//! Left Library/Playlists/Partner Activity | Center Browse/Search/Tracks | Right Now Playing [Poster | Vinyl | Synced MV + Frameless Blurred Lyrics]

use crate::icons::{
    ICON_CLOCK, ICON_HEART, ICON_HOME, ICON_LIST, ICON_MUSIC, ICON_PLAY, ICON_PLUS, ICON_SEARCH,
    ICON_USERS, SvgIcon, VinylTonearmSvg,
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
    let is_playing = (state.is_playing)();
    let music_time = (state.music_time)();
    let skin = (state.player_skin)();
    let lyrics = (state.lyrics)();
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

    // Derive visible tracks for active section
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

    let section_title = match section() {
        MusicSection::Home => "Musik Berdua".to_owned(),
        MusicSection::Search => "Hasil Pencarian YouTube Music".to_owned(),
        MusicSection::Liked => "Lagu Disukai".to_owned(),
        MusicSection::History => "Baru Saja Diputar".to_owned(),
        MusicSection::Playlist(ref n) => n.clone(),
    };

    let layout_class = if right_open {
        "sp-layout"
    } else {
        "sp-layout no-right"
    };

    rsx! {
        div { class: "{layout_class}",
            // LEFT COLUMN: Spotify Library Sidebar
            aside { class: "sp-sidebar",
                div { style: "display:flex;flex-direction:column;gap:4px;",
                    button {
                        class: if section() == MusicSection::Home { "sp-nav-item active" } else { "sp-nav-item" },
                        onclick: move |_| section.set(MusicSection::Home),
                        SvgIcon { path: ICON_HOME, size: 16 }
                        "Beranda"
                    }
                    button {
                        class: if section() == MusicSection::Search { "sp-nav-item active" } else { "sp-nav-item" },
                        onclick: move |_| section.set(MusicSection::Search),
                        SvgIcon { path: ICON_SEARCH, size: 16 }
                        "Cari Lagu"
                    }
                    button {
                        class: if section() == MusicSection::Liked { "sp-nav-item active" } else { "sp-nav-item" },
                        onclick: move |_| section.set(MusicSection::Liked),
                        SvgIcon { path: ICON_HEART, size: 16 }
                        "Lagu Disukai"
                    }
                    button {
                        class: if section() == MusicSection::History { "sp-nav-item active" } else { "sp-nav-item" },
                        onclick: move |_| section.set(MusicSection::History),
                        SvgIcon { path: ICON_CLOCK, size: 16 }
                        "Riwayat Putar"
                    }
                }

                div { style: "height:1px;background:var(--separator);" }

                div { style: "display:flex;flex-direction:column;gap:6px;flex:1;min-height:0;overflow-y:auto;",
                    span { style: "font-size:12px;font-weight:500;color:var(--muted-ink);padding:0 10px;",
                        "Playlist Berdua"
                    }
                    for pl in playlists.iter() {
                        {
                            let pl_name = pl.name.clone();
                            let active = section() == MusicSection::Playlist(pl_name.clone());
                            rsx! {
                                button {
                                    key: "{pl.id}",
                                    class: if active { "sp-nav-item active" } else { "sp-nav-item" },
                                    onclick: move |_| section.set(MusicSection::Playlist(pl_name.clone())),
                                    SvgIcon { path: ICON_LIST, size: 15 }
                                    span { style: "white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                        "{pl.name}"
                                    }
                                }
                            }
                        }
                    }
                }

                // Partner Live Listening Card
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
                            div {
                                class: "panel-card",
                                style: "padding:12px;gap:8px;border-radius:12px;",
                                div { style: "display:flex;align-items:center;gap:6px;font-size:11px;color:var(--secondary-ink);",
                                    span { class: if p_now.is_playing { "presence-dot" } else { "presence-dot offline" } }
                                    "{p_now.profile} sedang mendengar"
                                }
                                div { style: "display:flex;align-items:center;gap:10px;",
                                    if let Some(art) = &p_now.artwork_url {
                                        img {
                                            src: "{art}",
                                            style: "width:38px;height:38px;border-radius:6px;object-fit:cover;",
                                        }
                                    }
                                    div { style: "min-width:0;flex:1;",
                                        div { style: "font-size:12px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                            "{p_now.title}"
                                        }
                                        div { style: "font-size:11px;color:var(--muted-ink);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                            "{p_now.artist}"
                                        }
                                    }
                                }
                                button {
                                    class: "btn-secondary",
                                    style: "height:30px;font-size:12px;",
                                    onclick: move |_| {
                                        state.is_jam_active.set(true);
                                        state.play_track(track_join.clone(), false);
                                    },
                                    SvgIcon { path: ICON_USERS, size: 13 }
                                    "Ikut Dengar"
                                }
                            }
                        }
                    }
                }
            }

            // CENTER COLUMN: Spotify Browse / Search / Track Table
            section { class: "sp-main",
                // Top Search Bar Row
                div { style: "display:flex;align-items:center;justify-content:space-between;gap:16px;",
                    h1 {
                        style: "font-family:var(--font-display);font-size:24px;font-weight:600;letter-spacing:-0.02em;",
                        "{section_title}"
                    }
                    div { style: "display:flex;align-items:center;gap:8px;width:360px;",
                        div { class: "search-box", style: "flex:1;",
                            SvgIcon { path: ICON_SEARCH, size: 15 }
                            input {
                                placeholder: "Cari lagu, artis, atau album...",
                                value: "{search_query}",
                                oninput: move |ev| search_query.set(ev.value()),
                                onkeydown: move |ev| {
                                    if ev.key() == Key::Enter {
                                        run_search();
                                    }
                                },
                            }
                        }
                        button {
                            class: "btn-primary",
                            style: "height:36px;padding:0 14px;font-size:13px;",
                            disabled: searching(),
                            onclick: move |_| run_search(),
                            if searching() { "..." } else { "Cari" }
                        }
                    }
                }

                // Spotify Desktop 6-Card Quick Access Grid on Home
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
                                            img { src: "{art}" }
                                        } else {
                                            div {
                                                style: "width:56px;height:56px;background:var(--surface2);display:flex;align-items:center;justify-content:center;",
                                                SvgIcon { path: ICON_MUSIC, size: 20 }
                                            }
                                        }
                                        div { style: "min-width:0;flex:1;",
                                            div { style: "font-size:13px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                                "{row.title}"
                                            }
                                            div { style: "font-size:11px;color:var(--muted-ink);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                                "{row.artist}"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Track Table
                div { class: "sp-track-table",
                    if display_tracks.is_empty() {
                        div {
                            style: "padding:48px 20px;text-align:center;color:var(--muted-ink);font-size:13px;",
                            if searching() {
                                "Mencari lagu di YouTube Music..."
                            } else {
                                "Belum ada lagu di daftar ini. Gunakan kotak pencarian di atas untuk memutar jutaan lagu langsung."
                            }
                        }
                    } else {
                        div {
                            class: "sp-track-row",
                            style: "font-size:11px;color:var(--muted-ink);border-bottom:1px solid var(--separator);border-radius:0;margin-bottom:4px;",
                            span { "#" }
                            span {}
                            span { "Judul" }
                            span { "Artis" }
                            span { style: "text-align:right;", "Durasi" }
                            span {}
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
                                        style: "cursor:pointer;",
                                        onclick: move |_| play_from_list(list_clone.clone(), idx),
                                        span {
                                            class: "tnum",
                                            style: if is_cur { "color:var(--accent);font-weight:600;" } else { "color:var(--muted-ink);" },
                                            if is_cur && is_playing {
                                                SvgIcon { path: ICON_PLAY, size: 13, filled: true }
                                            } else {
                                                "{idx + 1}"
                                            }
                                        }
                                        if let Some(art) = &tr.artwork_url {
                                            img { class: "sp-track-cover", src: "{art}" }
                                        } else {
                                            div {
                                                class: "sp-track-cover",
                                                style: "display:flex;align-items:center;justify-content:center;",
                                                SvgIcon { path: ICON_MUSIC, size: 16 }
                                            }
                                        }
                                        div { style: "min-width:0;",
                                            div {
                                                style: if is_cur {
                                                    "font-size:13px;font-weight:600;color:var(--accent);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;"
                                                } else {
                                                    "font-size:13px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;"
                                                },
                                                "{tr.title}"
                                            }
                                        }
                                        span {
                                            style: "font-size:12px;color:var(--secondary-ink);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                            "{tr.artist}"
                                        }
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

            // RIGHT COLUMN: Collapsible Now Playing Stage [Poster | Vinyl | Synced MV + Frameless Blurred Lyrics]
            if right_open {
                aside { class: "sp-right-panel",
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
                                    img {
                                        src: "{art}",
                                        style: "width:100%;aspect-ratio:1/1;border-radius:14px;object-fit:cover;border:1px solid var(--separator);",
                                    }
                                }
                            },
                            MusicPlayerSkin::Vinyl => rsx! {
                                div { class: "vinyl-stage",
                                    div {
                                        class: if is_playing { "vinyl-disc is-playing" } else { "vinyl-disc" },
                                        if let Some(art) = &track.artwork_url {
                                            img { class: "vinyl-label", src: "{art}" }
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
                                let mv_url = build_clean_youtube_embed_url(
                                    &mv_id,
                                    true,
                                    music_time.round() as u64,
                                );
                                rsx! {
                                    div {
                                        style: "width:100%;aspect-ratio:16/9;border-radius:12px;overflow:hidden;background:#000;border:1px solid var(--separator);",
                                        iframe {
                                            key: "mv-{mv_id}",
                                            src: "{mv_url}",
                                            style: "width:100%;height:100%;border:none;",
                                            allow: "autoplay; encrypted-media",
                                        }
                                    }
                                }
                            }
                        }

                        div { style: "display:flex;flex-direction:column;gap:2px;",
                            h2 { style: "font-size:17px;font-weight:600;letter-spacing:-0.01em;", "{track.title}" }
                            span { style: "font-size:13px;color:var(--secondary-ink);", "{track.artist}" }
                        }

                        // Frameless Blurred Synced Lyrics Flow (Spotify peek below Vinyl/Poster & frameless below MV)
                        if let Some(lyr) = &lyrics {
                            {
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
                            }
                        } else {
                            div { style: "font-size:12px;color:var(--muted-ink);padding:8px 0;",
                                "Lirik sinkron akan tampil otomatis jika tersedia di LRCLIB."
                            }
                        }
                    } else {
                        div {
                            style: "flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;color:var(--muted-ink);text-align:center;",
                            SvgIcon { path: ICON_MUSIC, size: 32 }
                            span { style: "font-size:13px;", "Putar lagu untuk melihat Vinyl, MV & Lirik" }
                        }
                    }
                }
            }
        }
    }
}
