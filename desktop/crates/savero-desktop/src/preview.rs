//! Debug-only visual preview & automated DOM overflow/bleed auditor.
//! Compiled out completely in `--release` builds (`#[cfg(debug_assertions)]`).

use crate::state::AppState;
use dioxus::prelude::*;
use savero_backend::supabase::MorningBriefingResponse;
use savero_core::models::{
    AuthSession, ChatMessageRecord, ChatRichCard, CinemaCardArtwork, CinemaCastMember,
    CinemaCatalogItem, CinemaCommentRow, CinemaDanmakuRow, CinemaEpisodeItem, CinemaMediaType,
    CinemaPlaybackItem, CinemaTitleDetail, CinemaWatchProgressRow, CoupleMusicTrackRow,
    CoupleProfile, CoupleReminderItem, CycleRecord, DailyCheckin, DailyHeartProgressRow,
    DesktopTab, EmbedProviderId, GalleryMemoryItem, LyricLine, MusicListeningStateRow,
    MusicPlayHistoryRow, MusicPlayerSkin, MusicPlaylistRow, MusicTrack, ProviderHealth,
    SyncedLyricsResult, WishlistPlace, WorkShiftRecord,
};
use savero_core::seasonal::SeasonalThemeKind;
use std::collections::HashMap;

fn svg_art(bg1: &str, bg2: &str, accent: &str, label: &str, w: u32, h: u32) -> String {
    let svg = format!(
        "<svg xmlns='http://www.w3.org/2000/svg' width='{w}' height='{h}' viewBox='0 0 {w} {h}'>\
        <defs><linearGradient id='g' x1='0' y1='0' x2='1' y2='1'>\
        <stop offset='0%' stop-color='{bg1}'/><stop offset='100%' stop-color='{bg2}'/>\
        </linearGradient></defs>\
        <rect width='{w}' height='{h}' fill='url(#g)'/>\
        <circle cx='{cx}' cy='{cy}' r='{r}' fill='{accent}' opacity='0.22'/>\
        <text x='50%' y='54%' text-anchor='middle' fill='#F5F4F2' font-family='Segoe UI,sans-serif' font-size='{fs}' font-weight='600' opacity='0.88'>{label}</text>\
        </svg>",
        cx = (w as f32 * 0.72) as u32,
        cy = (h as f32 * 0.30) as u32,
        r = (w.min(h) as f32 * 0.42) as u32,
        fs = (w.min(h) / 9).clamp(14, 42),
    );
    let encoded = svg
        .replace('%', "%25")
        .replace('#', "%23")
        .replace('<', "%3C")
        .replace('>', "%3E")
        .replace(' ', "%20");
    format!("data:image/svg+xml;utf8,{encoded}")
}

pub fn requested_preview_screen() -> Option<String> {
    std::env::var("SAVERO_UI_PREVIEW")
        .ok()
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty())
}

pub fn requested_window_size() -> Option<(f64, f64)> {
    let raw = std::env::var("SAVERO_UI_SIZE").ok()?;
    let (w, h) = raw.split_once('x')?;
    Some((w.trim().parse().ok()?, h.trim().parse().ok()?))
}

pub fn hydrate_preview_state(mut state: AppState, screen: &str) {
    if let Ok(preset) = std::env::var("SAVERO_UI_THEME")
        && !preset.trim().is_empty()
    {
        let mut p = state.prefs.peek().clone();
        p.theme.preset_id = preset.trim().to_owned();
        p.theme.custom_primary_hex = None;
        p.theme.custom_accent_hex = None;
        p.theme.custom_secondary_hex = None;
        p.theme.use_custom_surface = false;
        p.theme.custom_surface_hex = None;
        state.prefs.set(p);
    }
    if let Ok(wp) = std::env::var("SAVERO_UI_WALLPAPER")
        && !wp.trim().is_empty()
    {
        let mut p = state.prefs.peek().clone();
        p.theme.chat_wallpaper = wp.trim().to_owned();
        state.prefs.set(p);
    }

    if screen == "auth" {
        state.theme_cloud_synced.set(true);
        state.bootstrapping.set(false);
        return;
    }

    state.session.set(Some(AuthSession {
        access_token: "preview-token".to_owned(),
        refresh_token: "preview-refresh".to_owned(),
        expires_at: chrono::Utc::now().timestamp() + 3600,
        user_id: "00000000-0000-0000-0000-000000000001".to_owned(),
        email: "savero@example.com".to_owned(),
    }));
    state.profile.set(Some(CoupleProfile::Savero));
    state.needs_profile_claim.set(false);
    state.realtime_connected.set(true);
    state.theme_cloud_synced.set(true);
    state.bootstrapping.set(false);

    // Chat fixtures
    let mut reacts = HashMap::new();
    reacts.insert("Soffie".to_owned(), "♥".to_owned());
    state.partner_messages.set(vec![
        ChatMessageRecord {
            id: "m1".to_owned(),
            thread_id: "couple".to_owned(),
            sender_role: "Soffie".to_owned(),
            body: "Sayang nanti malam jadi nonton bareng The Last of Us episode 4?".to_owned(),
            thought_summary: None,
            card_json: None,
            created_at: "2026-12-24T12:10:00Z".to_owned(),
            message_kind: None,
            delivered_at: None,
            read_at: Some("2026-12-24T12:11:00Z".to_owned()),
            reply_to_id: None,
            reply_preview_sender: None,
            reply_preview_body: None,
            reactions: None,
            is_pinned: None,
            pinned_at: None,
            starred_by: None,
            deleted_for: None,
            deleted_for_everyone: None,
            attachment_path: None,
            attachment_name: None,
            attachment_mime: None,
            attachment_size: None,
            attachment_duration: None,
            thumb_path: None,
            signed_attachment_url: None,
            signed_thumb_url: None,
        },
        ChatMessageRecord {
            id: "m2".to_owned(),
            thread_id: "couple".to_owned(),
            sender_role: "Savero".to_owned(),
            body: "Jadi dong! Aku udah siapin di Cinema, sambil dengerin playlist kita dulu ya."
                .to_owned(),
            thought_summary: None,
            card_json: Some(ChatRichCard {
                kind: "cinema_share".to_owned(),
                kicker_left: "Rekomendasi Sinema".to_owned(),
                kicker_right: Some("Serial".to_owned()),
                title: "The Last of Us · S1:E4".to_owned(),
                subtitle: "Serial · 2023 · 8.8 · Drama, Sci-Fi".to_owned(),
                action_label: Some("Tonton Sekarang".to_owned()),
                action_target: Some("cinema_share|100088".to_owned()),
                action_url: None,
                cinema_movies: None,
            }),
            created_at: "2026-12-24T12:12:00Z".to_owned(),
            message_kind: None,
            delivered_at: None,
            read_at: Some("2026-12-24T12:12:30Z".to_owned()),
            reply_to_id: Some("m1".to_owned()),
            reply_preview_sender: Some("Soffie".to_owned()),
            reply_preview_body: Some(
                "Sayang nanti malam jadi nonton bareng The Last of Us episode 4?".to_owned(),
            ),
            reactions: Some(reacts),
            is_pinned: None,
            pinned_at: None,
            starred_by: None,
            deleted_for: None,
            deleted_for_everyone: None,
            attachment_path: None,
            attachment_name: None,
            attachment_mime: None,
            attachment_size: None,
            attachment_duration: None,
            thumb_path: None,
            signed_attachment_url: None,
            signed_thumb_url: None,
        },
    ]);

    // Music fixtures (Spotify Desktop)
    let art1 = svg_art("#2C1A24", "#151214", "#EB5C72", "NIKI", 320, 320);
    let art2 = svg_art("#192638", "#10141A", "#4A9EFF", "LANY", 320, 320);
    let art3 = svg_art("#2A2116", "#141210", "#DAA256", "TULUS", 320, 320);
    let art4 = svg_art("#1A2A22", "#101612", "#34C770", "HINDIA", 320, 320);
    let art5 = svg_art("#2E1D1B", "#161211", "#E06C58", "KESHI", 320, 320);
    let art6 = svg_art("#221C30", "#121018", "#9B7BF7", "CAS", 320, 320);

    let tracks = vec![
        CoupleMusicTrackRow {
            id: "t1".to_owned(),
            playlist_name: "Malam di Semarang".to_owned(),
            youtube_video_id: "vid1".to_owned(),
            title: "Every Summertime".to_owned(),
            artist: "NIKI".to_owned(),
            album: Some("Shang-Chi".to_owned()),
            duration_seconds: 215.0,
            artwork_url: Some(art1.clone()),
            added_by: "Savero".to_owned(),
            is_favorite: true,
            created_at: "2026-12-24T10:00:00Z".to_owned(),
        },
        CoupleMusicTrackRow {
            id: "t2".to_owned(),
            playlist_name: "Malam di Semarang".to_owned(),
            youtube_video_id: "vid2".to_owned(),
            title: "you! (Acoustic Sessions Extended Version)".to_owned(),
            artist: "LANY".to_owned(),
            album: Some("Mama's Boy".to_owned()),
            duration_seconds: 274.0,
            artwork_url: Some(art2.clone()),
            added_by: "Soffie".to_owned(),
            is_favorite: true,
            created_at: "2026-12-24T10:05:00Z".to_owned(),
        },
        CoupleMusicTrackRow {
            id: "t3".to_owned(),
            playlist_name: "Teman Belajar".to_owned(),
            youtube_video_id: "vid3".to_owned(),
            title: "Monokrom".to_owned(),
            artist: "Tulus".to_owned(),
            album: Some("Monokrom".to_owned()),
            duration_seconds: 214.0,
            artwork_url: Some(art3.clone()),
            added_by: "Savero".to_owned(),
            is_favorite: true,
            created_at: "2026-12-24T10:10:00Z".to_owned(),
        },
        CoupleMusicTrackRow {
            id: "t4".to_owned(),
            playlist_name: "Teman Belajar".to_owned(),
            youtube_video_id: "vid4".to_owned(),
            title: "Secukupnya".to_owned(),
            artist: "Hindia".to_owned(),
            album: Some("Menari Dengan Bayangan".to_owned()),
            duration_seconds: 206.0,
            artwork_url: Some(art4.clone()),
            added_by: "Soffie".to_owned(),
            is_favorite: false,
            created_at: "2026-12-24T10:15:00Z".to_owned(),
        },
        CoupleMusicTrackRow {
            id: "t5".to_owned(),
            playlist_name: "Malam di Semarang".to_owned(),
            youtube_video_id: "vid5".to_owned(),
            title: "UNDERSTAND".to_owned(),
            artist: "keshi".to_owned(),
            album: Some("GABRIEL".to_owned()),
            duration_seconds: 150.0,
            artwork_url: Some(art5.clone()),
            added_by: "Savero".to_owned(),
            is_favorite: true,
            created_at: "2026-12-24T10:20:00Z".to_owned(),
        },
        CoupleMusicTrackRow {
            id: "t6".to_owned(),
            playlist_name: "Lagu Santai".to_owned(),
            youtube_video_id: "vid6".to_owned(),
            title: "Apocalypse".to_owned(),
            artist: "Cigarettes After Sex".to_owned(),
            album: Some("Cigarettes After Sex".to_owned()),
            duration_seconds: 290.0,
            artwork_url: Some(art6.clone()),
            added_by: "Soffie".to_owned(),
            is_favorite: true,
            created_at: "2026-12-24T10:25:00Z".to_owned(),
        },
    ];
    let queue_tracks: Vec<MusicTrack> = tracks.iter().map(|r| r.to_track()).collect();
    state.couple_tracks.set(tracks);
    state.playlists.set(vec![
        MusicPlaylistRow {
            id: "pl1".to_owned(),
            name: "Malam di Semarang".to_owned(),
            description: None,
            created_by: "Savero".to_owned(),
            artwork_url: None,
            created_at: "2026-12-20T00:00:00Z".to_owned(),
        },
        MusicPlaylistRow {
            id: "pl2".to_owned(),
            name: "Teman Belajar".to_owned(),
            description: None,
            created_by: "Soffie".to_owned(),
            artwork_url: None,
            created_at: "2026-12-21T00:00:00Z".to_owned(),
        },
        MusicPlaylistRow {
            id: "pl3".to_owned(),
            name: "Lagu Santai".to_owned(),
            description: None,
            created_by: "Savero".to_owned(),
            artwork_url: None,
            created_at: "2026-12-22T00:00:00Z".to_owned(),
        },
    ]);
    state.play_history.set(
        queue_tracks
            .iter()
            .enumerate()
            .map(|(i, t)| MusicPlayHistoryRow {
                id: format!("h{i}"),
                profile: "Savero".to_owned(),
                youtube_video_id: t.id.clone(),
                title: t.title.clone(),
                artist: t.artist.clone(),
                album: t.album.clone(),
                artwork_url: t.artwork_url.clone(),
                duration_seconds: t.duration_seconds,
                played_at: "2026-12-24T11:00:00Z".to_owned(),
            })
            .collect(),
    );
    state.partner_listening.set(Some(MusicListeningStateRow {
        profile: "Soffie".to_owned(),
        youtube_video_id: "vid2".to_owned(),
        title: "you! (Acoustic Sessions)".to_owned(),
        artist: "LANY".to_owned(),
        album: None,
        artwork_url: Some(art2),
        duration_seconds: 274.0,
        is_playing: true,
        is_in_jam: false,
        session_id: None,
        updated_at: None,
    }));
    state.current_track.set(queue_tracks.first().cloned());
    state.queue.set(queue_tracks);
    state.queue_index.set(0);
    state.is_playing.set(true);
    state.music_time.set(74.0);
    state.music_duration.set(215.0);
    state.player_skin.set(MusicPlayerSkin::Vinyl);
    state.lyrics.set(Some(SyncedLyricsResult {
        source_label: "LRCLIB".to_owned(),
        is_synced: true,
        lines: vec![
            LyricLine {
                id: 0,
                time_ms: 42000.0,
                text: "Eighteen, we were under the stars".to_owned(),
            },
            LyricLine {
                id: 1,
                time_ms: 68000.0,
                text: "Baby, I'd give up anything to travel inside your mind".to_owned(),
            },
            LyricLine {
                id: 2,
                time_ms: 88000.0,
                text: "Baby, I fall in love again come every summertime".to_owned(),
            },
            LyricLine {
                id: 3,
                time_ms: 108000.0,
                text: "We were driving down the avenue with the windows rolled down".to_owned(),
            },
        ],
    }));

    // Cinema fixtures (Netflix Desktop)
    let hero_bg = svg_art("#1D283A", "#0C0D12", "#EB5C72", "INTERSTELLAR", 1280, 720);
    let movies = vec![
        CinemaCatalogItem {
            tmdb_id: 157336,
            media_type: CinemaMediaType::Movie,
            title: "Interstellar".to_owned(),
            overview: "Sekelompok penjelajah memanfaatkan lubang cacing baru untuk melampaui batas perjalanan antariksa demi masa depan umat manusia.".to_owned(),
            poster_path: Some(svg_art("#1D283A", "#0E1118", "#5FA8FF", "INTERSTELLAR", 320, 480)),
            backdrop_path: Some(hero_bg.clone()),
            release_year: Some(2014),
            vote_average: 8.7,
            genre_ids: vec![12, 18, 878],
            reason_tag: Some("Pilihan Berdua".to_owned()),
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 693134,
            media_type: CinemaMediaType::Movie,
            title: "Dune: Part Two — Extended Director Cut".to_owned(),
            overview: "Paul Atreides bersatu dengan Chani dan bangsa Fremen sambil menapaki jalur pembalasan terhadap para konspirator.".to_owned(),
            poster_path: Some(svg_art("#3B2818", "#16110C", "#E8A652", "DUNE II", 320, 480)),
            backdrop_path: Some(svg_art("#3B2818", "#14100B", "#E8A652", "DUNE II", 640, 360)),
            release_year: Some(2024),
            vote_average: 8.3,
            genre_ids: vec![878, 12],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 940551,
            media_type: CinemaMediaType::Movie,
            title: "Past Lives".to_owned(),
            overview: "Nora dan Hae Sung, dua sahabat masa kecil yang terpisah di Seoul, bertemu kembali dua puluh tahun kemudian di New York.".to_owned(),
            poster_path: Some(svg_art("#2C2230", "#131015", "#EB5C72", "PAST LIVES", 320, 480)),
            backdrop_path: Some(svg_art("#2C2230", "#131015", "#EB5C72", "PAST LIVES", 640, 360)),
            release_year: Some(2023),
            vote_average: 7.9,
            genre_ids: vec![18, 10749],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 372058,
            media_type: CinemaMediaType::Movie,
            title: "Your Name".to_owned(),
            overview: "Dua remaja yang belum pernah bertemu menemukan ikatan ajaib ketika keduanya bertukar tubuh secara misterius.".to_owned(),
            poster_path: Some(svg_art("#1A2A48", "#181326", "#74B4FF", "YOUR NAME", 320, 480)),
            backdrop_path: None,
            release_year: Some(2016),
            vote_average: 8.5,
            genre_ids: vec![16, 10749],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 508947,
            media_type: CinemaMediaType::Movie,
            title: "La La Land".to_owned(),
            overview: "Seorang pianis jazz dan calon aktris mengejar mimpi besar mereka di Los Angeles sambil menjaga cinta tetap hidup.".to_owned(),
            poster_path: Some(svg_art("#241C42", "#141022", "#F2C14E", "LA LA LAND", 320, 480)),
            backdrop_path: None,
            release_year: Some(2016),
            vote_average: 8.0,
            genre_ids: vec![18, 10749, 10402],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 129,
            media_type: CinemaMediaType::Movie,
            title: "Spirited Away".to_owned(),
            overview: "Chihiro tersesat ke dunia roh dan harus bekerja di pemandian misterius demi menyelamatkan kedua orang tuanya.".to_owned(),
            poster_path: Some(svg_art("#1D302A", "#101816", "#4CC38A", "SPIRITED", 320, 480)),
            backdrop_path: None,
            release_year: Some(2001),
            vote_average: 8.5,
            genre_ids: vec![16, 14],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
    ];
    let series = vec![
        CinemaCatalogItem {
            tmdb_id: 100088,
            media_type: CinemaMediaType::Tv,
            title: "The Last of Us".to_owned(),
            overview: "Dua puluh tahun setelah peradaban modern runtuh, Joel disewa untuk menyelundupkan Ellie keluar dari zona karantina.".to_owned(),
            poster_path: Some(svg_art("#232C22", "#111510", "#7BB661", "LAST OF US", 320, 480)),
            backdrop_path: Some(svg_art("#232C22", "#111510", "#7BB661", "LAST OF US", 640, 360)),
            release_year: Some(2023),
            vote_average: 8.6,
            genre_ids: vec![18, 10765],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 95396,
            media_type: CinemaMediaType::Tv,
            title: "Severance".to_owned(),
            overview: "Mark memimpin tim kantor yang ingatannya telah dipisahkan secara bedah antara kehidupan kerja dan kehidupan pribadi.".to_owned(),
            poster_path: Some(svg_art("#182B2E", "#0E1618", "#52C5D0", "SEVERANCE", 320, 480)),
            backdrop_path: Some(svg_art("#182B2E", "#0E1618", "#52C5D0", "SEVERANCE", 640, 360)),
            release_year: Some(2022),
            vote_average: 8.4,
            genre_ids: vec![18, 9648, 10765],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 136315,
            media_type: CinemaMediaType::Tv,
            title: "The Bear".to_owned(),
            overview: "Seorang koki fine-dining kembali ke Chicago untuk menjalankan kedai sandwich keluarga dengan segala kekacauannya.".to_owned(),
            poster_path: Some(svg_art("#2E241C", "#16120F", "#E09152", "THE BEAR", 320, 480)),
            backdrop_path: None,
            release_year: Some(2022),
            vote_average: 8.3,
            genre_ids: vec![18, 35],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
    ];
    state.provider_health.set(vec![
        ProviderHealth {
            provider: EmbedProviderId::Vidfast,
            ping_ms: Some(46),
            ok: true,
        },
        ProviderHealth {
            provider: EmbedProviderId::Vidcore,
            ping_ms: Some(58),
            ok: true,
        },
        ProviderHealth {
            provider: EmbedProviderId::Vidlink,
            ping_ms: Some(74),
            ok: true,
        },
        ProviderHealth {
            provider: EmbedProviderId::VidsrcMov,
            ping_ms: Some(89),
            ok: true,
        },
    ]);
    state.trending_movies.set(movies.clone());
    state.trending_tv.set(series.clone());
    state
        .my_list
        .set(vec![movies[1].clone(), series[0].clone()]);
    state.continue_watching.set(vec![
        CinemaWatchProgressRow {
            id: "cw1".to_owned(),
            profile: "Soffie".to_owned(),
            media_type: "tv".to_owned(),
            external_id: "tmdb:100088".to_owned(),
            tmdb_id: Some(100088),
            imdb_id: None,
            mal_id: None,
            title: "The Last of Us".to_owned(),
            poster_path: Some(svg_art("#232C22", "#111510", "#7BB661", "S1:E4", 640, 360)),
            season: 1,
            episode: 4,
            anime_audio: None,
            provider_id: "vidfast".to_owned(),
            position_sec: 1620.0,
            duration_sec: 3180.0,
            completed: false,
            updated_at: None,
        },
        CinemaWatchProgressRow {
            id: "cw2".to_owned(),
            profile: "Savero".to_owned(),
            media_type: "tv".to_owned(),
            external_id: "tmdb:95396".to_owned(),
            tmdb_id: Some(95396),
            imdb_id: None,
            mal_id: None,
            title: "Severance — Defiant Jazz Extended Episode Title".to_owned(),
            poster_path: Some(svg_art("#182B2E", "#0E1618", "#52C5D0", "S2:E2", 640, 360)),
            season: 2,
            episode: 2,
            anime_audio: None,
            provider_id: "vidcore".to_owned(),
            position_sec: 2140.0,
            duration_sec: 2880.0,
            completed: false,
            updated_at: None,
        },
    ]);
    state.latest_comments.set(vec![CinemaCommentRow {
        id: "cm1".to_owned(),
        profile: "Soffie".to_owned(),
        media_type: "movie".to_owned(),
        external_id: "tmdb:157336".to_owned(),
        tmdb_id: Some(157336),
        mal_id: None,
        title: "Interstellar".to_owned(),
        poster_path: None,
        backdrop_path: None,
        season: None,
        episode: None,
        body: "Bagian docking station musik Hans Zimmer-nya bikin merinding banget!".to_owned(),
        created_at: "2026-12-24T09:00:00Z".to_owned(),
    }]);
    state.selected_platform_id.set(Some("netflix".to_owned()));
    state.platform_items.set(movies.clone());
    state
        .cinema_because_title
        .set(Some("The Last of Us".to_owned()));
    state.cinema_because_items.set(movies.clone());
    state.cinema_mood_items.set(movies.clone());
    {
        let mut p = state.prefs.peek().clone();
        p.seasonal_theme_enabled = true;
        p.seasonal_theme_override = None;
        state.prefs.set(p);
    }
    state.active_season.set(SeasonalThemeKind::Christmas);
    state.seasonal_items.set(vec![
        CinemaCatalogItem {
            tmdb_id: 508965,
            media_type: CinemaMediaType::Movie,
            title: "Klaus".to_owned(),
            overview: "Seorang tukang pos egois dan pembuat mainan penyendiri menjalin persahabatan hangat yang melahirkan legenda Natal.".to_owned(),
            poster_path: Some(svg_art("#1D2E44", "#0C1422", "#E5484D", "KLAUS", 320, 480)),
            backdrop_path: Some(svg_art("#1D2E44", "#0B1220", "#F5C966", "KLAUS", 1280, 720)),
            release_year: Some(2019),
            vote_average: 8.3,
            genre_ids: vec![16, 10751, 35, 12],
            reason_tag: Some("Spesial Natal".to_owned()),
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 771,
            media_type: CinemaMediaType::Movie,
            title: "Home Alone".to_owned(),
            overview: "Kevin yang berusia delapan tahun tak sengaja tertinggal sendirian di rumah saat keluarganya berlibur Natal ke Paris.".to_owned(),
            poster_path: Some(svg_art("#3B1C22", "#170B0E", "#46D369", "HOME ALONE", 320, 480)),
            backdrop_path: Some(svg_art("#3B1C22", "#170B0E", "#F5C966", "HOME ALONE", 640, 360)),
            release_year: Some(1990),
            vote_average: 7.4,
            genre_ids: vec![35, 10751],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
        CinemaCatalogItem {
            tmdb_id: 1581,
            media_type: CinemaMediaType::Movie,
            title: "The Holiday".to_owned(),
            overview: "Dua perempuan dari Inggris dan California bertukar rumah saat libur Natal dan menemukan cinta tak terduga.".to_owned(),
            poster_path: Some(svg_art("#2C2233", "#140F18", "#EB5C72", "THE HOLIDAY", 320, 480)),
            backdrop_path: Some(svg_art("#2C2233", "#140F18", "#EB5C72", "THE HOLIDAY", 640, 360)),
            release_year: Some(2006),
            vote_average: 7.1,
            genre_ids: vec![35, 10749],
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
        },
    ]);
    let mut art_map = HashMap::new();
    art_map.insert(
        (CinemaMediaType::Tv, 100088),
        CinemaCardArtwork {
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
            certification: Some("18+".to_owned()),
            runtime_minutes: Some(56),
            seasons_count: Some(2),
            genres: vec!["Drama".to_owned(), "Sci-Fi".to_owned()],
        },
    );
    art_map.insert(
        (CinemaMediaType::Movie, 508965),
        CinemaCardArtwork {
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
            certification: Some("7+".to_owned()),
            runtime_minutes: Some(96),
            seasons_count: None,
            genres: vec![
                "Animasi".to_owned(),
                "Keluarga".to_owned(),
                "Komedi".to_owned(),
            ],
        },
    );
    state.card_artworks.set(art_map);

    // Us & Agenda fixtures
    state.heart_progress.set(vec![
        DailyHeartProgressRow {
            profile: "Savero".to_owned(),
            progress_date: "2026-12-25".to_owned(),
            percentage: 80.0,
        },
        DailyHeartProgressRow {
            profile: "Soffie".to_owned(),
            progress_date: "2026-12-25".to_owned(),
            percentage: 100.0,
        },
    ]);
    state.morning_briefing.set(Some(MorningBriefingResponse {
        ok: Some(true),
        headline: Some("Pagi Tenang di Semarang".to_owned()),
        summary: Some(
            "Hari ini Soffie shift pagi 07:00–14:00, sore bebas untuk ngopi santai di area Tembalang atau nonton bareng di Cinema."
                .to_owned(),
        ),
        body: None,
        message: None,
        highlights: None,
    }));
    state.daily_checkins.set(vec![DailyCheckin {
        id: "dc1".to_owned(),
        user_id: "u1".to_owned(),
        profile: CoupleProfile::Soffie,
        log_date: "2026-12-25".to_owned(),
        expression: "bahagia".to_owned(),
        rating: 5,
        diary_text: Some("Kopi susu pagi sebelum masuk dinas jaga.".to_owned()),
        ai_story: None,
        photo_path: None,
        thumb_path: None,
        expires_at: "2026-12-28T00:00:00Z".to_owned(),
        created_at: "2026-12-25T00:30:00Z".to_owned(),
        signed_photo_url: Some(svg_art(
            "#2C2420", "#171412", "#DAA256", "INSTANT", 480, 360,
        )),
    }]);
    state.gallery_memories.set(vec![
        GalleryMemoryItem {
            id: "g1".to_owned(),
            photo_path: "p1".to_owned(),
            thumb_path: None,
            caption: "Kopi sore di Kota Lama".to_owned(),
            location_label: Some("Semarang".to_owned()),
            ai_story: None,
            saved_by: "Savero".to_owned(),
            created_at: "2026-12-18T10:00:00Z".to_owned(),
            signed_photo_url: Some(svg_art(
                "#2A1E24",
                "#151214",
                "#EB5C72",
                "KOTA LAMA",
                400,
                320,
            )),
        },
        GalleryMemoryItem {
            id: "g2".to_owned(),
            photo_path: "p2".to_owned(),
            thumb_path: None,
            caption: "Makan malam ulang tahun".to_owned(),
            location_label: Some("Tembalang".to_owned()),
            ai_story: None,
            saved_by: "Soffie".to_owned(),
            created_at: "2026-12-12T12:00:00Z".to_owned(),
            signed_photo_url: Some(svg_art("#1E2822", "#121714", "#4CC38A", "DINNER", 400, 320)),
        },
    ]);
    state.work_shifts.set(vec![
        WorkShiftRecord {
            id: "sh1".to_owned(),
            profile: "Soffie".to_owned(),
            shift_date: "2026-12-25".to_owned(),
            shift_code: "pagi".to_owned(),
            start_time: Some("07:00".to_owned()),
            end_time: Some("14:00".to_owned()),
            rotation_label: None,
            notes: None,
            source: "manual".to_owned(),
        },
        WorkShiftRecord {
            id: "sh2".to_owned(),
            profile: "Soffie".to_owned(),
            shift_date: "2026-12-26".to_owned(),
            shift_code: "siang".to_owned(),
            start_time: Some("14:00".to_owned()),
            end_time: Some("21:00".to_owned()),
            rotation_label: None,
            notes: None,
            source: "manual".to_owned(),
        },
    ]);
    state.reminders.set(vec![CoupleReminderItem {
        id: "r1".to_owned(),
        title: "Beli tiket bioskop akhir pekan".to_owned(),
        fire_at: "2026-12-27T09:00:00Z".to_owned(),
        target_profile: "Savero".to_owned(),
        repeat_rule: "once".to_owned(),
        created_by: "Soffie".to_owned(),
        is_done: false,
    }]);
    state.cycles.set(vec![CycleRecord {
        id: "c1".to_owned(),
        start_date: "2026-12-08".to_owned(),
        end_date: Some("2026-12-13".to_owned()),
        cycle_length: 28,
        period_length: 5,
        notes: None,
    }]);
    state.wishlist.set(vec![
        WishlistPlace {
            id: "w1".to_owned(),
            name: "Kopi Nako Tembalang".to_owned(),
            category: "kafe".to_owned(),
            map_url: None,
            area: "Semarang".to_owned(),
            budget_estimate: "Rp50rb–120rb".to_owned(),
            priority: "normal".to_owned(),
            requested_by: "Soffie".to_owned(),
            notes: None,
            is_visited: Some(false),
        },
        WishlistPlace {
            id: "w2".to_owned(),
            name: "Eastman Coffee House".to_owned(),
            category: "kafe".to_owned(),
            map_url: None,
            area: "Semarang Tengah".to_owned(),
            budget_estimate: "Rp80rb–150rb".to_owned(),
            priority: "high".to_owned(),
            requested_by: "Savero".to_owned(),
            notes: None,
            is_visited: Some(true),
        },
    ]);

    match screen {
        "music" => {
            state.active_tab.set(DesktopTab::Music);
            state.music_right_open.set(false);
        }
        "music-np" => {
            state.active_tab.set(DesktopTab::Music);
            state.music_right_open.set(true);
        }
        "cinema" => state.active_tab.set(DesktopTab::Cinema),
        "cinema-watch"
        | "cinema-watch-paused"
        | "cinema-watch-theater"
        | "cinema-watch-fullscreen"
        | "cinema-watch-skip"
        | "cinema-watch-postplay" => {
            state.active_tab.set(DesktopTab::Cinema);
            state
                .cinema_fullscreen
                .set(screen == "cinema-watch-fullscreen");
            state
                .cinema_theater_mode
                .set(screen == "cinema-watch-theater");
            state.cinema_pip_mode.set(false);
            state.cinema_current_sec.set(1620.0);
            state.cinema_duration_sec.set(3180.0);
            state.cinema_buffered_sec.set(2280.0);
            state.cinema_bridge_ready.set(true);
            state.cinema_frame_ready.set(true);
            state.cinema_ai_sync_pct.set(100);
            state.cinema_volume.set(0.82);
            state.cinema_muted.set(false);
            state.cinema_playback_rate.set(1.0);
            state.cinema_fit_cover.set(false);
            state.cinema_native_subs.set(vec![
                crate::state::NativeSubtitleTrack {
                    index: 0,
                    label: "Indonesian".to_owned(),
                    lang: "id".to_owned(),
                    showing: true,
                },
                crate::state::NativeSubtitleTrack {
                    index: 1,
                    label: "English".to_owned(),
                    lang: "en".to_owned(),
                    showing: false,
                },
            ]);
            let sample_eps = vec![
                CinemaEpisodeItem {
                    id: 1,
                    season_number: 1,
                    episode_number: 1,
                    name: "When You're Lost in the Darkness".to_owned(),
                    overview: "Dua puluh tahun setelah wabah jamur melanda dunia, Joel dan Tess memulai misi berbahaya.".to_owned(),
                    still_url: Some(svg_art("#232C22", "#111510", "#7BB661", "EP 1", 320, 180)),
                    runtime: Some(81),
                },
                CinemaEpisodeItem {
                    id: 2,
                    season_number: 1,
                    episode_number: 2,
                    name: "Infected".to_owned(),
                    overview: "Joel, Tess, dan Ellie melintasi reruntuhan museum Boston yang penuh bahaya.".to_owned(),
                    still_url: Some(svg_art("#2C241E", "#12100E", "#DAA256", "EP 2", 320, 180)),
                    runtime: Some(53),
                },
                CinemaEpisodeItem {
                    id: 3,
                    season_number: 1,
                    episode_number: 3,
                    name: "Long, Long Time".to_owned(),
                    overview: "Kisah perjalanan Bill dan Frank bertahan hidup di kota kecil yang tenang.".to_owned(),
                    still_url: Some(svg_art("#1D283A", "#0E1118", "#5FA8FF", "EP 3", 320, 180)),
                    runtime: Some(76),
                },
                CinemaEpisodeItem {
                    id: 4,
                    season_number: 1,
                    episode_number: 4,
                    name: "Please Hold to My Hand".to_owned(),
                    overview: "Joel dan Ellie menyusuri Kansas City sambil menghindari penyergapan kelompok bersenjata.".to_owned(),
                    still_url: Some(svg_art("#2B1A22", "#141012", "#EB5C72", "EP 4", 320, 180)),
                    runtime: Some(46),
                },
            ];
            state.cinema_watch_detail.set(Some(CinemaTitleDetail {
                tmdb_id: 100088,
                imdb_id: Some("tt3581920".to_owned()),
                media_type: CinemaMediaType::Tv,
                title: "The Last of Us".to_owned(),
                tagline: None,
                overview: "Dua puluh tahun setelah peradaban modern runtuh, Joel disewa untuk menyelundupkan Ellie keluar dari zona karantina yang ketat.".to_owned(),
                poster_url: None,
                backdrop_url: Some(hero_bg.clone()),
                logo_url: Some(
                    "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='460'%20height='92'%20viewBox='0%200%20460%2092'%3E%3Ctext%20x='0'%20y='68'%20fill='%23FFFFFF'%20font-family='Georgia,serif'%20font-size='56'%20font-weight='700'%20letter-spacing='4'%3ETHE%20LAST%20OF%20US%3C/text%3E%3C/svg%3E".to_owned(),
                ),
                original_language: Some("en".to_owned()),
                certification: Some("18+".to_owned()),
                release_year: Some(2023),
                vote_average: 8.6,
                runtime_minutes: Some(53),
                genres: vec!["Drama".to_owned(), "Sci-Fi".to_owned()],
                cast: vec![
                    CinemaCastMember {
                        id: 1253360,
                        name: "Pedro Pascal".to_owned(),
                        character: "Joel".to_owned(),
                        profile_url: Some(svg_art("#3B2D24", "#1B1511", "#E6B88A", "PP", 96, 96)),
                    },
                    CinemaCastMember {
                        id: 1625558,
                        name: "Bella Ramsey".to_owned(),
                        character: "Ellie".to_owned(),
                        profile_url: Some(svg_art("#2C2434", "#15121B", "#D9A4E8", "BR", 96, 96)),
                    },
                    CinemaCastMember {
                        id: 572043,
                        name: "Gabriel Luna".to_owned(),
                        character: "Tommy".to_owned(),
                        profile_url: Some(svg_art("#1F2F34", "#11171A", "#8AD6E8", "GL", 96, 96)),
                    },
                ],
                directors: vec![
                    savero_core::models::CinemaPersonRef {
                        id: 35796,
                        name: "Craig Mazin".to_owned(),
                        role: "Kreator".to_owned(),
                        profile_url: Some(svg_art("#262D24", "#121511", "#9BD68A", "CM", 96, 96)),
                    },
                ],
                studios: vec![
                    savero_core::models::CinemaOrgRef {
                        id: 125281,
                        name: "PlayStation Productions".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='140'%20height='32'%20viewBox='0%200%20140%2032'%3E%3Ctext%20x='6'%20y='22'%20fill='%23111111'%20font-family='sans-serif'%20font-size='14'%20font-weight='800'%20letter-spacing='0.5'%3EPLAYSTATION%3C/text%3E%3C/svg%3E".to_owned(),
                        ),
                        origin_country: Some("US".to_owned()),
                        is_network: false,
                    },
                    savero_core::models::CinemaOrgRef {
                        id: 7493,
                        name: "Sony Pictures TV".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='110'%20height='32'%20viewBox='0%200%20110%2032'%3E%3Ctext%20x='6'%20y='22'%20fill='%23111111'%20font-family='Georgia,serif'%20font-size='16'%20font-weight='800'%20letter-spacing='1.5'%3ESONY%20TV%3C/text%3E%3C/svg%3E".to_owned(),
                        ),
                        origin_country: Some("US".to_owned()),
                        is_network: false,
                    },
                ],
                networks: vec![
                    savero_core::models::CinemaOrgRef {
                        id: 49,
                        name: "HBO".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='76'%20height='32'%20viewBox='0%200%2076%2032'%3E%3Ctext%20x='6'%20y='24'%20fill='%23111111'%20font-family='sans-serif'%20font-size='22'%20font-weight='900'%20letter-spacing='1'%3EHBO%3C/text%3E%3C/svg%3E".to_owned(),
                        ),
                        origin_country: Some("US".to_owned()),
                        is_network: true,
                    },
                ],
                episode_groups: vec![
                    savero_core::models::CinemaEpisodeGroupSummary {
                        id: "preview-max".to_owned(),
                        name: "Max (US)".to_owned(),
                        group_type: 4,
                        group_count: 2,
                        episode_count: 16,
                    },
                    savero_core::models::CinemaEpisodeGroupSummary {
                        id: "preview-dvd".to_owned(),
                        name: "DVD Order (PAL)".to_owned(),
                        group_type: 3,
                        group_count: 2,
                        episode_count: 16,
                    },
                ],
                collection_id: None,
                collection_name: None,
                trailer_youtube_key: None,
                total_seasons: Some(2),
                total_episodes: Some(16),
                seasons: vec![1, 2],
                episodes: sample_eps.clone(),
            }));
            state.cinema_watch_episodes.set(sample_eps);
            state.cinema_watch_season.set(1);
            state.cinema_watch_related.set(movies);
            state.cinema_watch_comments.set(vec![CinemaCommentRow {
                id: "wcm1".to_owned(),
                profile: "Soffie".to_owned(),
                media_type: "tv".to_owned(),
                external_id: "tmdb:100088".to_owned(),
                tmdb_id: Some(100088),
                mal_id: None,
                title: "The Last of Us".to_owned(),
                poster_path: None,
                backdrop_path: None,
                season: Some(1),
                episode: Some(4),
                body: "Episode 4 tegang banget tapi candaan Ellie bikin ngakak!".to_owned(),
                created_at: "2026-12-24T13:00:00Z".to_owned(),
            }]);
            state.cinema_danmaku_enabled.set(true);
            state.cinema_bridge_ready.set(true);
            state
                .cinema_skip_segments
                .set(savero_core::media_segments::MediaSkipSegments {
                    source: savero_core::media_segments::SkipSegmentSource::TheIntroDb,
                    recap: Vec::new(),
                    intro: vec![savero_core::media_segments::MediaSegment {
                        start_sec: 120.0,
                        end_sec: Some(205.0),
                    }],
                    credits: vec![savero_core::media_segments::MediaSegment {
                        start_sec: 3190.0,
                        end_sec: None,
                    }],
                    preview: Vec::new(),
                });
            state.cinema_current_sec.set(match screen {
                "cinema-watch-skip" => 145.0,
                "cinema-watch-postplay" => 3200.0,
                _ => 1620.0,
            });
            state.cinema_duration_sec.set(3360.0);
            state.cinema_buffered_sec.set(2140.0);
            state.cinema_auto_sync_locked.set(true);
            state
                .cinema_auto_sync_status
                .set("Sinkron Audio (+0.00s)".to_owned());
            state.cinema_native_subs.set(vec![
                crate::state::NativeSubtitleTrack {
                    index: 0,
                    label: "Indonesian".to_owned(),
                    lang: "id".to_owned(),
                    showing: true,
                },
                crate::state::NativeSubtitleTrack {
                    index: 1,
                    label: "English".to_owned(),
                    lang: "en".to_owned(),
                    showing: false,
                },
                crate::state::NativeSubtitleTrack {
                    index: 2,
                    label: "Malay".to_owned(),
                    lang: "ms".to_owned(),
                    showing: false,
                },
            ]);
            state.cinema_audio_tracks.set(vec![
                crate::state::NativeAudioTrack {
                    id: "nx:0".to_owned(),
                    label: "Original Audio : 1080p FHD".to_owned(),
                    lang: "orig".to_owned(),
                    active: true,
                    kind: "source".to_owned(),
                },
                crate::state::NativeAudioTrack {
                    id: "nx:1".to_owned(),
                    label: "English dub : 1080p FHD".to_owned(),
                    lang: "en".to_owned(),
                    active: false,
                    kind: "source".to_owned(),
                },
                crate::state::NativeAudioTrack {
                    id: "nx:2".to_owned(),
                    label: "Hindi dub : 1080p FHD".to_owned(),
                    lang: "hi".to_owned(),
                    active: false,
                    kind: "source".to_owned(),
                },
            ]);
            state.cinema_danmaku_rows.set(vec![
                CinemaDanmakuRow {
                    id: "dm1".to_owned(),
                    profile: "Soffie".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "tmdb:100088".to_owned(),
                    season: 1,
                    episode: 4,
                    video_time_sec: 1617.5,
                    body: "OMG adegan ini tegang banget!".to_owned(),
                    mood: "semangat".to_owned(),
                    created_at: "2026-12-25T10:00:00Z".to_owned(),
                },
                CinemaDanmakuRow {
                    id: "dm2".to_owned(),
                    profile: "Savero".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "tmdb:100088".to_owned(),
                    season: 1,
                    episode: 4,
                    video_time_sec: 1615.0,
                    body: "Candaan Ellie selalu masuk di momen kritis haha".to_owned(),
                    mood: "bahagia".to_owned(),
                    created_at: "2026-12-25T10:00:05Z".to_owned(),
                },
            ]);
            let watch_item = CinemaPlaybackItem {
                media_type: CinemaMediaType::Tv,
                tmdb_id: Some(100088),
                imdb_id: Some("tt3581920".to_owned()),
                mal_id: None,
                title: "The Last of Us".to_owned(),
                poster_path: None,
                backdrop_path: Some(hero_bg),
                overview: Some(
                    "Joel dan Ellie menyusuri Kansas City sambil menghindari penyergapan."
                        .to_owned(),
                ),
                season: 1,
                episode: 4,
                total_seasons: Some(2),
                total_episodes: Some(16),
                anime_audio: None,
                start_at_seconds: 1620.0,
            };
            state.active_playback.set(Some(watch_item.clone()));
            state.nav_history.set(vec![
                crate::state::AppNavEntry::Tab(DesktopTab::Cinema),
                crate::state::AppNavEntry::CinemaWatch(watch_item),
            ]);
            state.nav_index.set(1);
            if screen == "cinema-watch-paused" {
                state.cinema_is_paused.set(true);
            }
        }
        "cinema-hover2" => {
            state.active_tab.set(DesktopTab::Cinema);
            if let Some(first_tv) = series.first().cloned() {
                state
                    .cinema_portal
                    .set(Some(crate::state::CinemaPortalState {
                        item: first_tv,
                        mode: crate::state::CinemaPortalMode::HoverStep2,
                        card_left: 340.0,
                        card_top: 280.0,
                        card_width: 296.0,
                        card_height: 166.0,
                        viewport_w: 1320.0,
                        viewport_h: 820.0,
                        trailer_muted: true,
                        hover_generation: 1,
                    }));
            }
        }
        "cinema-detail" => {
            state.active_tab.set(DesktopTab::Cinema);
            if let Some(first_tv) = series.first().cloned() {
                state
                    .cinema_portal
                    .set(Some(crate::state::CinemaPortalState {
                        item: first_tv,
                        mode: crate::state::CinemaPortalMode::PreviewModal,
                        card_left: 340.0,
                        card_top: 280.0,
                        card_width: 296.0,
                        card_height: 166.0,
                        viewport_w: 1320.0,
                        viewport_h: 820.0,
                        trailer_muted: true,
                        hover_generation: 1,
                    }));
            }
            state.detail_modal.set(Some(CinemaTitleDetail {
                tmdb_id: 100088,
                imdb_id: Some("tt3581920".to_owned()),
                media_type: CinemaMediaType::Tv,
                title: "The Last of Us".to_owned(),
                tagline: None,
                overview: "Dua puluh tahun setelah peradaban modern runtuh, Joel disewa untuk menyelundupkan Ellie keluar dari zona karantina yang ketat.".to_owned(),
                poster_url: None,
                backdrop_url: Some(hero_bg),
                logo_url: None,
                original_language: Some("en".to_owned()),
                certification: Some("18+".to_owned()),
                release_year: Some(2023),
                vote_average: 8.6,
                runtime_minutes: Some(56),
                genres: vec!["Drama".to_owned(), "Sci-Fi".to_owned()],
                cast: vec![
                    CinemaCastMember {
                        id: 1253360,
                        name: "Pedro Pascal".to_owned(),
                        character: "Joel".to_owned(),
                        profile_url: Some(svg_art("#3B2D24", "#1B1511", "#E6B88A", "PP", 96, 96)),
                    },
                    CinemaCastMember {
                        id: 1625558,
                        name: "Bella Ramsey".to_owned(),
                        character: "Ellie".to_owned(),
                        profile_url: Some(svg_art("#2C2434", "#15121B", "#D9A4E8", "BR", 96, 96)),
                    },
                    CinemaCastMember {
                        id: 572043,
                        name: "Gabriel Luna".to_owned(),
                        character: "Tommy".to_owned(),
                        profile_url: Some(svg_art("#1F2F34", "#11171A", "#8AD6E8", "GL", 96, 96)),
                    },
                ],
                directors: vec![
                    savero_core::models::CinemaPersonRef {
                        id: 35796,
                        name: "Craig Mazin".to_owned(),
                        role: "Kreator".to_owned(),
                        profile_url: Some(svg_art("#262D24", "#121511", "#9BD68A", "CM", 96, 96)),
                    },
                ],
                studios: vec![
                    savero_core::models::CinemaOrgRef {
                        id: 125281,
                        name: "PlayStation Productions".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='140'%20height='32'%20viewBox='0%200%20140%2032'%3E%3Ctext%20x='6'%20y='22'%20fill='%23111111'%20font-family='sans-serif'%20font-size='14'%20font-weight='800'%20letter-spacing='0.5'%3EPLAYSTATION%3C/text%3E%3C/svg%3E".to_owned(),
                        ),
                        origin_country: Some("US".to_owned()),
                        is_network: false,
                    },
                    savero_core::models::CinemaOrgRef {
                        id: 7493,
                        name: "Sony Pictures TV".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='110'%20height='32'%20viewBox='0%200%20110%2032'%3E%3Ctext%20x='6'%20y='22'%20fill='%23111111'%20font-family='Georgia,serif'%20font-size='16'%20font-weight='800'%20letter-spacing='1.5'%3ESONY%20TV%3C/text%3E%3C/svg%3E".to_owned(),
                        ),
                        origin_country: Some("US".to_owned()),
                        is_network: false,
                    },
                ],
                networks: vec![
                    savero_core::models::CinemaOrgRef {
                        id: 49,
                        name: "HBO".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='76'%20height='32'%20viewBox='0%200%2076%2032'%3E%3Ctext%20x='6'%20y='24'%20fill='%23111111'%20font-family='sans-serif'%20font-size='22'%20font-weight='900'%20letter-spacing='1'%3EHBO%3C/text%3E%3C/svg%3E".to_owned(),
                        ),
                        origin_country: Some("US".to_owned()),
                        is_network: true,
                    },
                ],
                episode_groups: vec![
                    savero_core::models::CinemaEpisodeGroupSummary {
                        id: "preview-max".to_owned(),
                        name: "Max (US)".to_owned(),
                        group_type: 4,
                        group_count: 2,
                        episode_count: 16,
                    },
                    savero_core::models::CinemaEpisodeGroupSummary {
                        id: "preview-dvd".to_owned(),
                        name: "DVD Order (PAL)".to_owned(),
                        group_type: 3,
                        group_count: 2,
                        episode_count: 16,
                    },
                ],
                collection_id: None,
                collection_name: None,
                trailer_youtube_key: None,
                total_seasons: Some(2),
                total_episodes: Some(16),
                seasons: vec![1, 2],
                episodes: vec![
                    CinemaEpisodeItem {
                        id: 1,
                        season_number: 1,
                        episode_number: 1,
                        name: "When You're Lost in the Darkness".to_owned(),
                        overview: "Dua puluh tahun setelah wabah jamur melanda dunia, Joel dan Tess memulai misi berbahaya.".to_owned(),
                        still_url: Some(svg_art("#232C22", "#111510", "#7BB661", "EP 1", 320, 180)),
                        runtime: Some(81),
                    },
                    CinemaEpisodeItem {
                        id: 2,
                        season_number: 1,
                        episode_number: 2,
                        name: "Infected".to_owned(),
                        overview: "Joel, Tess, dan Ellie melintasi reruntuhan museum Boston yang penuh bahaya.".to_owned(),
                        still_url: Some(svg_art("#2C241E", "#12100E", "#DAA256", "EP 2", 320, 180)),
                        runtime: Some(53),
                    },
                ],
            }));
            state.detail_related.set(movies);
        }
        "cinema-search" => {
            state.active_tab.set(DesktopTab::Cinema);
            state.cinema_search_open.set(true);
        }
        "chat-drawer" | "chat" => {
            state.active_tab.set(DesktopTab::Cinema);
            state.chat_drawer_open.set(true);
        }
        "us" => state.active_tab.set(DesktopTab::Us),
        "agenda" => state.active_tab.set(DesktopTab::Agenda),
        "settings" => {
            state.active_tab.set(DesktopTab::Cinema);
            state.settings_open.set(true);
        }
        _ => state.active_tab.set(DesktopTab::Cinema),
    }

    // If automated DOM overflow/bleed audit output path is provided, run geometry audit after paint
    if let Ok(out_path) = std::env::var("SAVERO_UI_AUDIT_OUT")
        && !out_path.trim().is_empty()
    {
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(900)).await;
            let mut eval = document::eval(
                r#"
                const issues = [];
                const docOverflow = document.documentElement.scrollWidth - window.innerWidth;
                if (docOverflow > 1) {
                  issues.push({ kind: 'doc_horizontal_overflow', delta: docOverflow });
                }
                const all = document.querySelectorAll('button, input, h1, h2, h3, .sp-track-row, .sp-quick-card, .sp-artist-card, .atv-16x9-card, .atv-cw-card, .cw-player-box, .cw-utility-bar, .kita-chibi-stage, .studio-chat-preview, .wa-msg-row, .editorial-block');
                for (const el of all) {
                  if (el.closest('#dx-toast, .dx-toast, [id^="dx-"], .danmaku-layer, .chat-drawer:not(.is-open)')) continue;
                  const r = el.getBoundingClientRect();
                  if (r.width === 0 || r.height === 0) continue;
                  if (r.right > window.innerWidth + 2) {
                    const sc = el.closest('.atv-rail, .atv-cast-rail, .atv-poster-rail, .atv-platform-strip, .sp-shelf, .cw-people-strip, .gf-people-rail');
                    if (!sc) {
                      issues.push({
                        kind: 'right_viewport_bleed',
                        cls: el.className || el.tagName,
                        text: (el.innerText || '').slice(0, 40),
                        right: Math.round(r.right),
                        vw: window.innerWidth
                      });
                    }
                  }
                  const st = getComputedStyle(el);
                  if ((st.overflowX === 'visible' || st.overflowX === '') && el.scrollWidth > el.clientWidth + 4 && el.clientWidth > 20) {
                    issues.push({
                      kind: 'element_text_overflow',
                      cls: el.className || el.tagName,
                      text: (el.innerText || '').slice(0, 40),
                      scrollW: Math.round(el.scrollWidth),
                      clientW: Math.round(el.clientWidth)
                    });
                  }
                }
                dioxus.send(JSON.stringify({
                  vw: window.innerWidth,
                  vh: window.innerHeight,
                  issue_count: issues.length,
                  issues: issues.slice(0, 20)
                }));
                "#,
            );
            if let Ok(json) = eval.recv::<String>().await {
                let _ = std::fs::write(&out_path, json);
            }
        });
    }
}
