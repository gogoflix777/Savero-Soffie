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

    if screen == "boot-splash" {
        state.theme_cloud_synced.set(true);
        state
            .boot_stage_label
            .set("Menyinkronkan pesan, streak & Cinema…".to_owned());
        state.boot_progress_pct.set(72);
        state.bootstrapping.set(true);
        return;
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

    // Chat fixtures (rich overflow thread with Bioskop Semarang, Shift Soffie, Briefing & fallback TIX card!)
    let mut reacts = HashMap::new();
    reacts.insert("Soffie".to_owned(), "♥".to_owned());
    let mk_msg = |id: &str, sender: &str, body: &str, card: Option<ChatRichCard>, created: &str| {
        ChatMessageRecord {
            id: id.to_owned(),
            thread_id: "couple".to_owned(),
            sender_role: sender.to_owned(),
            body: body.to_owned(),
            thought_summary: None,
            card_json: card,
            created_at: created.to_owned(),
            message_kind: None,
            delivered_at: None,
            read_at: Some(created.to_owned()),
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
        }
    };
    let bioskop_poster = svg_art("#1D2535", "#0E121B", "#E6B85C", "DUNE", 160, 232);
    let mut reply_msg = mk_msg(
        "m2",
        "Savero",
        "Jadi dong! Aku udah siapin di Cinema, sambil dengerin playlist kita dulu ya.",
        Some(ChatRichCard {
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
        "2026-12-29T12:12:00Z",
    );
    reply_msg.reply_to_id = Some("m1".to_owned());
    reply_msg.reply_preview_sender = Some("Soffie".to_owned());
    reply_msg.reply_preview_body =
        Some("Sayang nanti malam jadi nonton bareng The Last of Us episode 4?".to_owned());
    reply_msg.reactions = Some(reacts);

    state.partner_messages.set(vec![
        mk_msg(
            "m1",
            "Soffie",
            "Sayang nanti malam jadi nonton bareng The Last of Us episode 4?",
            None,
            "2026-12-29T12:10:00Z",
        ),
        reply_msg,
        mk_msg(
            "m3",
            "Mimo",
            "Jadwal shift Soffie minggu ini sudah ku-ekstrak & pengingatnya aktif ya.",
            Some(ChatRichCard {
                kind: "schedule".to_owned(),
                kicker_left: "Jadwal Soffie · 4 hari".to_owned(),
                kicker_right: Some("Pengingat Aktif".to_owned()),
                title: "Stase KMB · RSUP Dr. Kariadi (29 Des – 1 Jan)".to_owned(),
                subtitle: "NOTE|Jangan lupa bawa stetoskop & jas koas\n29 Des|Pagi · 07:00–14:00\n30 Des|Siang · 14:00–21:00\n31 Des|Malam · 21:00–07:00\n1 Jan|Lepas Jaga · Istirahat".to_owned(),
                action_label: Some("Buka Agenda".to_owned()),
                action_target: Some("agenda|2026-12-29|2027-01-01".to_owned()),
                action_url: None,
                cinema_movies: None,
            }),
            "2026-12-29T12:15:00Z",
        ),
        mk_msg(
            "m4",
            "Mimo",
            "Ini daftar film tayang hari ini di Semarang beserta jam tayangnya.",
            Some(ChatRichCard {
                kind: "cinema".to_owned(),
                kicker_left: "Bioskop Semarang · 12-29".to_owned(),
                kicker_right: Some("2 film · 5 studio".to_owned()),
                title: "Sedang Tayang di Semarang".to_owned(),
                subtitle: String::new(),
                action_label: Some("Buka TIX ID Semarang".to_owned()),
                action_target: Some("tixid_app".to_owned()),
                action_url: Some("https://www.tix.id/now-playing/?city=semarang".to_owned()),
                cinema_movies: Some(vec![
                    savero_core::models::CinemaCardMovie {
                        title: "Dune: Part Three".to_owned(),
                        poster_url: Some(bioskop_poster),
                        tix_url: Some("https://app.tix.id/home?city_id=973818514206887936".to_owned()),
                        age_rating: Some("R13+".to_owned()),
                        genre_duration: Some("Sci-Fi · 158 mnt".to_owned()),
                        price: Some("Rp50.000".to_owned()),
                        details: "DP Mall XXI · The Park IMAX · Tentrem Premiere".to_owned(),
                        in_watchlist: true,
                        showtimes: vec![
                            savero_core::models::CinemaTheaterShowtime {
                                theater: "THE PARK SEMARANG IMAX".to_owned(),
                                times: vec!["13:15".to_owned(), "16:30".to_owned(), "19:45".to_owned()],
                                price: Some("Rp65.000".to_owned()),
                            },
                            savero_core::models::CinemaTheaterShowtime {
                                theater: "DP MALL XXI".to_owned(),
                                times: vec!["14:00".to_owned(), "17:15".to_owned(), "20:20".to_owned()],
                                price: Some("Rp45.000".to_owned()),
                            },
                        ],
                    },
                ]),
            }),
            "2026-12-29T12:20:00Z",
        ),
        mk_msg(
            "m5",
            "Mimo",
            "Hari ini lagi belum bisa dapat data jadwal tayang live di Semarang. Coba cek langsung lewat tombol TIX di bawah ini.\nhttps://www.tix.id/now-playing/?city=semarang",
            Some(ChatRichCard {
                kind: "cinema".to_owned(),
                kicker_left: "Bioskop Semarang · 12-22".to_owned(),
                kicker_right: Some("TIX ID".to_owned()),
                title: "Jadwal Bioskop Semarang".to_owned(),
                subtitle: "Jadwal live belum sempat terbaca saat ini. Ketuk tombol di bawah untuk lihat semua film di TIX ID.".to_owned(),
                action_label: Some("Buka TIX ID Semarang".to_owned()),
                action_target: Some("tixid_app".to_owned()),
                action_url: Some("https://www.tix.id/now-playing/?city=semarang".to_owned()),
                cinema_movies: None,
            }),
            "2026-12-29T12:22:00Z",
        ),
        mk_msg("m6", "Soffie", "loh notif tok", None, "2026-12-29T14:29:00Z"),
        mk_msg("m7", "Savero", "ho oh", None, "2026-12-29T14:29:10Z"),
        mk_msg("m8", "Savero", "ngetes doang, ini pesan paling baru!", None, "2026-12-29T14:29:30Z"),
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
    state.recently_added_movies.set(vec![
        CinemaCatalogItem {
            tmdb_id: 1170608,
            media_type: CinemaMediaType::Movie,
            title: "Dune: Part Three".to_owned(),
            overview: "Paul Atreides menghadapi konsekuensi perang suci lintas galaksi di Arrakis."
                .to_owned(),
            poster_path: Some(svg_art(
                "#3B2818", "#16110C", "#E8A652", "DUNE III", 320, 480,
            )),
            backdrop_path: Some(svg_art(
                "#3B2818", "#14100B", "#E8A652", "DUNE III", 640, 360,
            )),
            release_year: Some(2026),
            vote_average: 8.6,
            genre_ids: vec![878, 12],
            reason_tag: Some("CAM".to_owned()),
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
            quality_label: Some("CAM".to_owned()),
            latest_season: None,
            latest_episode: None,
        },
        movies[1].clone(),
    ]);
    state.recently_added_series.set(vec![
        CinemaCatalogItem {
            tmdb_id: 100088,
            media_type: CinemaMediaType::Tv,
            title: "The Last of Us".to_owned(),
            overview: "Episode terbaru musim kedua kini tersedia.".to_owned(),
            poster_path: Some(svg_art(
                "#232C22",
                "#111510",
                "#7BB661",
                "LAST OF US",
                320,
                480,
            )),
            backdrop_path: Some(svg_art(
                "#232C22",
                "#111510",
                "#7BB661",
                "LAST OF US",
                640,
                360,
            )),
            release_year: Some(2026),
            vote_average: 8.6,
            genre_ids: vec![18, 10765],
            reason_tag: Some("1080p".to_owned()),
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
            quality_label: Some("1080p".to_owned()),
            latest_season: Some(2),
            latest_episode: Some(5),
        },
        series[1].clone(),
    ]);
    {
        let mut tmap = std::collections::HashMap::new();
        tmap.insert(
            1170608,
            savero_core::models::CinemaTheatricalEntry {
                tmdb_id: 1170608,
                title: "Dune: Part Three".to_owned(),
                original_title: Some("Dune: Part Three".to_owned()),
                poster_path: None,
                backdrop_path: None,
                release_date_id: Some("2026-12-18".to_owned()),
                earliest_digital_date: None,
                has_digital_provider: false,
                likely_cam: true,
                quality_label: "Kemungkinan CAM".to_owned(),
                tix_url: Some("https://app.tix.id/movies/dune-part-three-2120451487124504576/2026-12-30?city_id=973818514206887936".to_owned()),
                tix_title: Some("DUNE: PART THREE".to_owned()),
                synced_at: None,
            },
        );
        state.theatrical_id_map.set(tmap);
    }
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
        video_time_sec: None,
        canonical_time_sec: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
            quality_label: None,
            latest_season: None,
            latest_episode: None,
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
    let today_jkt = AppState::jakarta_today_ymd();
    let mut preview_checkins = Vec::new();
    let mut preview_hearts = Vec::new();
    for back in 0..5i64 {
        let ymd =
            savero_core::models::offset_ymd(&today_jkt, -back).unwrap_or_else(|| today_jkt.clone());
        for prof in [CoupleProfile::Savero, CoupleProfile::Soffie] {
            preview_checkins.push(DailyCheckin {
                id: format!("dc-{}-{back}", prof.as_str()),
                user_id: "u1".to_owned(),
                profile: prof,
                log_date: ymd.clone(),
                expression: "bahagia".to_owned(),
                rating: 5,
                diary_text: (back == 0 && prof == CoupleProfile::Soffie)
                    .then(|| "Kopi susu pagi sebelum masuk dinas jaga.".to_owned()),
                ai_story: None,
                photo_path: None,
                thumb_path: None,
                expires_at: "2027-01-05T00:00:00Z".to_owned(),
                created_at: format!("{ymd}T01:30:00Z"),
                signed_photo_url: (back == 0 && prof == CoupleProfile::Soffie)
                    .then(|| svg_art("#2C2420", "#171412", "#DAA256", "INSTANT", 480, 360)),
            });
            preview_hearts.push(savero_core::models::DailyHeartProgressRow {
                profile: prof.as_str().to_owned(),
                progress_date: ymd.clone(),
                percentage: 100.0,
            });
        }
    }
    state.daily_checkins.set(preview_checkins);
    state.daily_heart_history.set(preview_hearts);
    state.heart_progress.set(vec![
        savero_core::models::DailyHeartProgressRow {
            profile: "Savero".to_owned(),
            progress_date: today_jkt.clone(),
            percentage: 100.0,
        },
        savero_core::models::DailyHeartProgressRow {
            profile: "Soffie".to_owned(),
            progress_date: today_jkt,
            percentage: 100.0,
        },
    ]);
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
            shift_date: "2026-12-29".to_owned(),
            shift_code: "pagi".to_owned(),
            start_time: Some("07:00".to_owned()),
            end_time: Some("14:00".to_owned()),
            rotation_label: Some("Stase KMB · RSUP Dr. Kariadi".to_owned()),
            notes: Some("Ruang Rajawali 2A".to_owned()),
            source: "mimo".to_owned(),
        },
        WorkShiftRecord {
            id: "sh2".to_owned(),
            profile: "Soffie".to_owned(),
            shift_date: "2026-12-30".to_owned(),
            shift_code: "siang".to_owned(),
            start_time: Some("14:00".to_owned()),
            end_time: Some("21:00".to_owned()),
            rotation_label: Some("Stase KMB · RSUP Dr. Kariadi".to_owned()),
            notes: None,
            source: "mimo".to_owned(),
        },
        WorkShiftRecord {
            id: "sh3".to_owned(),
            profile: "Soffie".to_owned(),
            shift_date: "2026-12-31".to_owned(),
            shift_code: "malam".to_owned(),
            start_time: Some("21:00".to_owned()),
            end_time: Some("07:00".to_owned()),
            rotation_label: Some("Stase KMB · RSUP Dr. Kariadi".to_owned()),
            notes: Some("Jaga malam tahun baru".to_owned()),
            source: "mimo".to_owned(),
        },
        WorkShiftRecord {
            id: "sh4".to_owned(),
            profile: "Soffie".to_owned(),
            shift_date: "2027-01-01".to_owned(),
            shift_code: "lepas_jaga".to_owned(),
            start_time: None,
            end_time: None,
            rotation_label: Some("Stase KMB · RSUP Dr. Kariadi".to_owned()),
            notes: Some("Istirahat pasca jaga malam".to_owned()),
            source: "mimo".to_owned(),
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
        | "cinema-watch-postplay"
        | "cinema-watch-ai-syncing"
        | "cinema-watch-ai-done" => {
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
                    air_date: Some("2023-01-15".to_owned()),
                    tmdb_episode_number: Some(1),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 2,
                    season_number: 1,
                    episode_number: 2,
                    name: "Infected".to_owned(),
                    overview: "Joel, Tess, dan Ellie melintasi reruntuhan museum Boston yang penuh bahaya.".to_owned(),
                    still_url: Some(svg_art("#2C241E", "#12100E", "#DAA256", "EP 2", 320, 180)),
                    runtime: Some(53),
                    air_date: Some("2023-01-22".to_owned()),
                    tmdb_episode_number: Some(2),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 3,
                    season_number: 1,
                    episode_number: 3,
                    name: "Long, Long Time".to_owned(),
                    overview: "Kisah perjalanan Bill dan Frank bertahan hidup di kota kecil yang tenang.".to_owned(),
                    still_url: Some(svg_art("#1D283A", "#0E1118", "#5FA8FF", "EP 3", 320, 180)),
                    runtime: Some(76),
                    air_date: Some("2023-01-29".to_owned()),
                    tmdb_episode_number: Some(3),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 4,
                    season_number: 1,
                    episode_number: 4,
                    name: "Please Hold to My Hand".to_owned(),
                    overview: "Joel dan Ellie menyusuri Kansas City sambil menghindari penyergapan kelompok bersenjata.".to_owned(),
                    still_url: Some(svg_art("#2B1A22", "#141012", "#EB5C72", "EP 4", 320, 180)),
                    runtime: Some(46),
                    air_date: Some("2023-02-05".to_owned()),
                    tmdb_episode_number: Some(4),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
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
                    savero_core::models::CinemaOrgRef {
                        id: 49,
                        name: "HBO".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='76'%20height='32'%20viewBox='0%200%2076%2032'%3E%3Ctext%20x='6'%20y='24'%20fill='%23111111'%20font-family='sans-serif'%20font-size='22'%20font-weight='900'%20letter-spacing='1'%3EHBO%3C/text%3E%3C/svg%3E".to_owned(),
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
                has_digital_release: None,
                likely_cam: false,
                quality_label: Some("1080p".to_owned()),
                origin_countries: vec!["US".to_owned()],
                genre_ids: vec![18, 10765],
                tmdb_reviews: Vec::new(),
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
                video_time_sec: Some(1612.0),
                canonical_time_sec: Some(1612.0),
                body: "Episode 4 tegang banget tapi candaan Ellie bikin ngakak!".to_owned(),
                created_at: "2026-12-24T13:00:00Z".to_owned(),
            }]);
            state.cinema_danmaku_enabled.set(true);
            state.cinema_live_chat_enabled.set(true);
            state
                .cinema_live_chat_anchor
                .set(savero_core::models::LiveChatAnchor::Right);
            state
                .cinema_live_chat_mode
                .set(savero_core::models::LiveChatDisplayMode::Both);
            state.cinema_danmaku_rows.set(vec![
                CinemaDanmakuRow {
                    id: "dm-preview-1".to_owned(),
                    profile: "Soffie".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "tmdb:100088".to_owned(),
                    season: 1,
                    episode: 4,
                    video_time_sec: 1585.0,
                    canonical_time_sec: Some(1585.0),
                    reply_to_id: None,
                    reply_to_profile: None,
                    reply_preview: None,
                    is_pinned: true,
                    body: "Joel sama Ellie mulai akur banget sih di episode ini 😭".to_owned(),
                    mood: "bahagia".to_owned(),
                    created_at: "2026-12-30T04:10:00Z".to_owned(),
                },
                CinemaDanmakuRow {
                    id: "dm-preview-2".to_owned(),
                    profile: "Savero".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "tmdb:100088".to_owned(),
                    season: 1,
                    episode: 4,
                    video_time_sec: 1612.0,
                    canonical_time_sec: Some(1612.0),
                    reply_to_id: Some("dm-preview-1".to_owned()),
                    reply_to_profile: Some("Soffie".to_owned()),
                    reply_preview: Some("Joel sama Ellie mulai akur banget sih...".to_owned()),
                    is_pinned: false,
                    body: "Wkwk jokes buku pun-nya Ellie selalu bikin ngakak!".to_owned(),
                    mood: "bahagia".to_owned(),
                    created_at: "2026-12-30T04:12:00Z".to_owned(),
                },
                CinemaDanmakuRow {
                    id: "dm-preview-3".to_owned(),
                    profile: "Soffie".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "tmdb:100088".to_owned(),
                    season: 1,
                    episode: 4,
                    video_time_sec: 1618.0,
                    canonical_time_sec: Some(1618.0),
                    reply_to_id: None,
                    reply_to_profile: None,
                    reply_preview: None,
                    is_pinned: false,
                    body: "Hati-hati belakang mobil!! 😱".to_owned(),
                    mood: "kaget".to_owned(),
                    created_at: "2026-12-30T04:15:00Z".to_owned(),
                },
                CinemaDanmakuRow {
                    id: "dm-preview-4".to_owned(),
                    profile: "Savero".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "tmdb:100088".to_owned(),
                    season: 1,
                    episode: 4,
                    video_time_sec: 2150.0,
                    canonical_time_sec: Some(2150.0),
                    reply_to_id: None,
                    reply_to_profile: None,
                    reply_preview: None,
                    is_pinned: false,
                    body: "Nanti adegan akhir gedung apartemen tegang parah nih!".to_owned(),
                    mood: "bahagia".to_owned(),
                    created_at: "2026-12-30T04:20:00Z".to_owned(),
                },
            ]);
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
                    transitions: Vec::new(),
                    transitions_checked: true,
                });
            state.cinema_current_sec.set(match screen {
                "cinema-watch-skip" => 145.0,
                "cinema-watch-postplay" => 3200.0,
                _ => 1620.0,
            });
            state.cinema_duration_sec.set(3360.0);
            state.cinema_buffered_sec.set(2140.0);
            match screen {
                "cinema-watch-ai-syncing" => {
                    state.cinema_auto_sync_locked.set(false);
                    state.cinema_ai_sync_busy.set(true);
                    state.cinema_ai_sync_queued.set(true);
                    state.cinema_ai_sync_pct.set(68);
                    state.cinema_ai_sync_done_banner.set(false);
                    state
                        .cinema_auto_sync_status
                        .set("Mencocokkan dialog...".to_owned());
                }
                "cinema-watch-ai-done" => {
                    state.cinema_auto_sync_locked.set(true);
                    state.cinema_ai_sync_busy.set(false);
                    state.cinema_ai_sync_queued.set(false);
                    state.cinema_ai_sync_pct.set(100);
                    state.cinema_sub_offset_sec.set(0.45);
                    state.cinema_ai_sync_lang.set(Some("Jepang".to_owned()));
                    state.cinema_ai_sync_done_banner.set(true);
                    state
                        .cinema_auto_sync_status
                        .set("Audio Jepang (+0.45s)".to_owned());
                }
                _ => {
                    state.cinema_auto_sync_locked.set(true);
                    state
                        .cinema_auto_sync_status
                        .set("Sinkron Audio (+0.00s)".to_owned());
                }
            }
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
            state.external_subs.set(vec![
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-id-vf".to_owned(),
                    language_code: "id".to_owned(),
                    label: "Indonesian".to_owned(),
                    url: String::new(),
                    source: "vidfast".to_owned(),
                    file_name: Some("The.Last.of.Us.S01E04.1080p.WEB.ID.vtt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: false,
                    download_count: Some(12400),
                    match_score: 96,
                },
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-id-os".to_owned(),
                    language_code: "id".to_owned(),
                    label: "Indonesian".to_owned(),
                    url: String::new(),
                    source: "opensubtitles".to_owned(),
                    file_name: Some("TLOU.S01E04.AMZN.WEB-DL.Indonesia.srt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: false,
                    download_count: Some(8920),
                    match_score: 88,
                },
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-en-vf".to_owned(),
                    language_code: "en".to_owned(),
                    label: "English".to_owned(),
                    url: String::new(),
                    source: "vidfast".to_owned(),
                    file_name: Some("The.Last.of.Us.S01E04.1080p.EN.vtt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: false,
                    download_count: Some(25100),
                    match_score: 95,
                },
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-en-hi".to_owned(),
                    language_code: "en".to_owned(),
                    label: "English (SDH)".to_owned(),
                    url: String::new(),
                    source: "opensubtitles".to_owned(),
                    file_name: Some("The.Last.of.Us.S01E04.SDH.HI.srt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: true,
                    download_count: Some(9410),
                    match_score: 82,
                },
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-ja-ss".to_owned(),
                    language_code: "ja".to_owned(),
                    label: "Japanese".to_owned(),
                    url: String::new(),
                    source: "subsense".to_owned(),
                    file_name: Some("TLOU.S01E04.JPN.srt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: false,
                    download_count: Some(3120),
                    match_score: 74,
                },
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-ko-os".to_owned(),
                    language_code: "ko".to_owned(),
                    label: "Korean".to_owned(),
                    url: String::new(),
                    source: "opensubtitles".to_owned(),
                    file_name: Some("TLOU.S01E04.KOR.WEB.srt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: false,
                    download_count: Some(4180),
                    match_score: 76,
                },
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-es-os".to_owned(),
                    language_code: "es".to_owned(),
                    label: "Spanish".to_owned(),
                    url: String::new(),
                    source: "opensubtitles".to_owned(),
                    file_name: Some("TLOU.S01E04.ESP.srt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: false,
                    download_count: Some(5300),
                    match_score: 70,
                },
                savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "ext-fr-ss".to_owned(),
                    language_code: "fr".to_owned(),
                    label: "French".to_owned(),
                    url: String::new(),
                    source: "subsense".to_owned(),
                    file_name: Some("TLOU.S01E04.FRA.srt".to_owned()),
                    source_episode: Some(4),
                    is_hearing_impaired: false,
                    download_count: Some(2740),
                    match_score: 68,
                },
            ]);
            state.selected_sub_id.set(Some("ext-id-vf".to_owned()));
            state.active_sub_cues.set(vec![
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1608.0,
                    end: 1612.0,
                    text: "Jangan keluar dari mobil apa pun yang terjadi.".to_owned(),
                },
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1613.0,
                    end: 1617.5,
                    text: "Joel, lihat orang itu di tengah jalan!".to_owned(),
                },
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1618.0,
                    end: 1623.0,
                    text: "Pegangan erat, Ellie! Itu jebakan!".to_owned(),
                },
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1624.0,
                    end: 1628.0,
                    text: "Cepat tunduk! Mereka menembak dari atas!".to_owned(),
                },
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1629.5,
                    end: 1634.0,
                    text: "Lewat pintu belakang toko sekarang juga.".to_owned(),
                },
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1635.0,
                    end: 1639.0,
                    text: "Tetap di belakangku, jangan bersuara.".to_owned(),
                },
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1640.0,
                    end: 1644.5,
                    text: "Kita keluar dari kota ini sebelum matahari terbenam.".to_owned(),
                },
            ]);
            state.secondary_sub_id.set(Some("ext-en-vf".to_owned()));
            state.secondary_sub_cues.set(vec![
                savero_core::subtitles::CinemaSubtitleCue {
                    start: 1618.0,
                    end: 1623.0,
                    text: "Hold on tight, Ellie! He's not even hurt!".to_owned(),
                },
            ]);
            state.watch_together_session_id.set(Some("wp-preview-session".to_owned()));
            state.watch_together_rtt_ms.set(Some(38.0));
            state.watch_together_partner_presence.set(Some(
                savero_core::models::CinemaWatchPresencePacket {
                    profile: "Soffie".to_owned(),
                    is_watching: true,
                    session_id: Some("wp-preview-session".to_owned()),
                    media_type: Some("tv".to_owned()),
                    external_id: Some("tmdb:100088".to_owned()),
                    title: Some("The Last of Us".to_owned()),
                    season: Some(1),
                    episode: Some(4),
                    position_sec: 1619.4,
                    is_playing: true,
                    is_buffering: true,
                    sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
                },
            ));
            state.watch_together_partner_buffering.set(Some("Soffie".to_owned()));
            state.critic_reviews_cache.write().insert(
                "tv:100088".to_owned(),
                savero_core::models::CinemaCriticReviews {
                    tmdb_id: 100088,
                    media_type: "tv".to_owned(),
                    imdb_id: Some("tt3581920".to_owned()),
                    rotten_tomatoes_pct: Some(96),
                    rotten_tomatoes_critics_certified: Some(true),
                    rotten_tomatoes_audience_pct: Some(89),
                    rotten_tomatoes_audience_certified: Some(true),
                    metacritic_score: Some(84),
                    imdb_rating: Some(8.7),
                    wikipedia_url: Some("https://en.wikipedia.org/wiki/The_Last_of_Us_(TV_series)".to_owned()),
                    wikipedia_summary: Some(
                        "The Last of Us received widespread critical acclaim for its writing, direction, production design, and the emotional depth of Pedro Pascal and Bella Ramsey's performances.\n\nReviewers highlighted the series as a benchmark video game adaptation that balances tense survival sequences with intimate character storytelling.".to_owned(),
                    ),
                    tmdb_reviews: vec![
                        savero_core::models::TmdbUserReview {
                            author: "CinemaObsidian".to_owned(),
                            rating: Some(9.5),
                            content: "Chemistry antara Joel dan Ellie terasa sangat alami. Sinematografi Kansas City dan tata suara episode 4 benar-benar menegangkan dari awal sampai akhir.".to_owned(),
                            created_at: Some("2023-02-06T14:22:00Z".to_owned()),
                            url: None,
                        },
                        savero_core::models::TmdbUserReview {
                            author: "NadiaK".to_owned(),
                            rating: Some(9.0),
                            content: "Adaptasi serial terbaik yang pernah dibuat, setia pada roh ceritanya sekaligus memperdalam karakter pendukung.".to_owned(),
                            created_at: Some("2023-02-11T09:10:00Z".to_owned()),
                            url: None,
                        },
                    ],
                    fetched_at: None,
                },
            );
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
                        rail_id: "rail-trending".to_owned(),
                        mode: crate::state::CinemaPortalMode::HoverStep2,
                        card_left: 340.0,
                        card_top: 280.0,
                        card_width: 296.0,
                        card_height: 166.0,
                        viewport_w: 1320.0,
                        viewport_h: 820.0,
                        trailer_muted: true,
                        hover_generation: 1,
                        bloom_toggle: false,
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
                        rail_id: "rail-trending".to_owned(),
                        mode: crate::state::CinemaPortalMode::PreviewModal,
                        card_left: 340.0,
                        card_top: 280.0,
                        card_width: 296.0,
                        card_height: 166.0,
                        viewport_w: 1320.0,
                        viewport_h: 820.0,
                        trailer_muted: true,
                        hover_generation: 1,
                        bloom_toggle: false,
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
                    savero_core::models::CinemaOrgRef {
                        id: 49,
                        name: "HBO".to_owned(),
                        logo_url: Some(
                            "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='76'%20height='32'%20viewBox='0%200%2076%2032'%3E%3Ctext%20x='6'%20y='24'%20fill='%23111111'%20font-family='sans-serif'%20font-size='22'%20font-weight='900'%20letter-spacing='1'%3EHBO%3C/text%3E%3C/svg%3E".to_owned(),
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
                        air_date: Some("2023-01-15".to_owned()),
                        tmdb_episode_number: Some(1),
                        paired_second_title: None,
                        paired_second_overview: None,
                        paired_second_still_url: None,
                        paired_second_tmdb_ep: None,
                        paired_split_ratio: None,
                    },
                    CinemaEpisodeItem {
                        id: 2,
                        season_number: 1,
                        episode_number: 2,
                        name: "Infected".to_owned(),
                        overview: "Joel, Tess, dan Ellie melintasi reruntuhan museum Boston yang penuh bahaya.".to_owned(),
                        still_url: Some(svg_art("#2C241E", "#12100E", "#DAA256", "EP 2", 320, 180)),
                        runtime: Some(53),
                        air_date: Some("2023-01-22".to_owned()),
                        tmdb_episode_number: Some(2),
                        paired_second_title: None,
                        paired_second_overview: None,
                        paired_second_still_url: None,
                        paired_second_tmdb_ep: None,
                        paired_split_ratio: None,
                    },
                ],
                has_digital_release: None,
                likely_cam: false,
                quality_label: Some("1080p".to_owned()),
                origin_countries: vec!["US".to_owned()],
                genre_ids: vec![18, 10765],
                tmdb_reviews: Vec::new(),
            }));
            state.detail_related.set(movies);
        }
        "cinema-watch-gumball" => {
            state.active_tab.set(DesktopTab::Cinema);
            state.cinema_bridge_ready.set(true);
            state.cinema_frame_ready.set(true);
            state.cinema_danmaku_enabled.set(true);
            state.cinema_is_paused.set(false);
            state.cinema_current_sec.set(196.0);
            state.cinema_duration_sec.set(1407.0);
            state.cinema_buffered_sec.set(620.0);
            let gb_bg = svg_art(
                "#1D334A",
                "#0A121C",
                "#42B5E8",
                "ELMORE · 2-IN-1",
                1280,
                720,
            );
            let raw_max_segments = vec![
                CinemaEpisodeItem {
                    id: 3760602,
                    season_number: 1,
                    episode_number: 1,
                    name: "The Responsible".to_owned(),
                    overview: "Gumball dan Darwin harus menjaga Anais secara bertanggung jawab saat orang tua mereka pergi.".to_owned(),
                    still_url: Some(svg_art("#28425E", "#101B28", "#48C2F0", "SEG 1", 320, 180)),
                    runtime: Some(12),
                    air_date: Some("2011-05-09".to_owned()),
                    tmdb_episode_number: Some(2),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 3760601,
                    season_number: 1,
                    episode_number: 2,
                    name: "The DVD".to_owned(),
                    overview: "DVD sewaan yang terlambat dikembalikan memicu kekacauan kocak bagi Gumball dan Darwin.".to_owned(),
                    still_url: Some(svg_art("#3B2B4F", "#151020", "#F58AD8", "SEG 2", 320, 180)),
                    runtime: Some(12),
                    air_date: Some("2011-05-03".to_owned()),
                    tmdb_episode_number: Some(1),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 3760603,
                    season_number: 1,
                    episode_number: 3,
                    name: "The Third".to_owned(),
                    overview: "Gumball dan Darwin merasa bosan berdua saja lalu mencari sahabat ketiga di Elmore.".to_owned(),
                    still_url: Some(svg_art("#224234", "#0E1C16", "#6AD99F", "SEG 3", 320, 180)),
                    runtime: Some(12),
                    air_date: Some("2011-05-16".to_owned()),
                    tmdb_episode_number: Some(3),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 3760604,
                    season_number: 1,
                    episode_number: 4,
                    name: "The Debt".to_owned(),
                    overview: "Yakin hidupnya baru diselamatkan Mr. Robinson, Gumball bertekad membalas budi.".to_owned(),
                    still_url: Some(svg_art("#4A3420", "#1A120A", "#F6C343", "SEG 4", 320, 180)),
                    runtime: Some(12),
                    air_date: Some("2011-05-16".to_owned()),
                    tmdb_episode_number: Some(4),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 3760605,
                    season_number: 1,
                    episode_number: 5,
                    name: "The End".to_owned(),
                    overview: "Mengira dunia akan kiamat dalam 24 jam, Gumball dan Darwin ingin melakukan segalanya.".to_owned(),
                    still_url: Some(svg_art("#4B2A26", "#1D100E", "#FF7F5C", "SEG 5", 320, 180)),
                    runtime: Some(12),
                    air_date: Some("2011-05-23".to_owned()),
                    tmdb_episode_number: Some(5),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 3760606,
                    season_number: 1,
                    episode_number: 6,
                    name: "The Dress".to_owned(),
                    overview: "Baju Gumball menyusut di mesin cuci sehingga ia terpaksa memakai gaun pengantin ibunya ke sekolah.".to_owned(),
                    still_url: Some(svg_art("#3B2848", "#160F1C", "#C594F5", "SEG 6", 320, 180)),
                    runtime: Some(12),
                    air_date: Some("2011-05-23".to_owned()),
                    tmdb_episode_number: Some(6),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
            ];
            let paired_eps = savero_core::models::pair_episodes_two_in_one(&raw_max_segments);
            state.cinema_watch_detail.set(Some(CinemaTitleDetail {
                tmdb_id: 37606,
                imdb_id: Some("tt1942683".to_owned()),
                media_type: CinemaMediaType::Tv,
                title: "The Amazing World of Gumball".to_owned(),
                tagline: None,
                overview: "Petualangan konyol Gumball Watterson dan saudara angkatnya Darwin di kota Elmore.".to_owned(),
                poster_url: None,
                backdrop_url: Some(gb_bg.clone()),
                logo_url: None,
                original_language: Some("en".to_owned()),
                certification: Some("7+".to_owned()),
                release_year: Some(2011),
                vote_average: 8.5,
                runtime_minutes: Some(12),
                genres: vec!["Animation".to_owned(), "Family".to_owned()],
                cast: Vec::new(),
                directors: Vec::new(),
                studios: Vec::new(),
                networks: Vec::new(),
                episode_groups: vec![
                    savero_core::models::CinemaEpisodeGroupSummary {
                        id: "max-us-preview".to_owned(),
                        name: "Max (US)".to_owned(),
                        group_type: 4,
                        group_count: 6,
                        episode_count: 240,
                    },
                    savero_core::models::CinemaEpisodeGroupSummary {
                        id: "dvd-pal-preview".to_owned(),
                        name: "DVD Order (PAL)".to_owned(),
                        group_type: 3,
                        group_count: 6,
                        episode_count: 240,
                    },
                ],
                collection_id: None,
                collection_name: None,
                trailer_youtube_key: None,
                total_seasons: Some(6),
                total_episodes: Some(18),
                seasons: vec![1, 2, 3, 4, 5, 6],
                episodes: paired_eps.clone(),
                has_digital_release: None,
                likely_cam: false,
                quality_label: Some("1080p".to_owned()),
                origin_countries: vec!["GB".to_owned(), "US".to_owned()],
                genre_ids: vec![16, 10751],
                tmdb_reviews: Vec::new(),
            }));
            state.cinema_watch_episodes.set(paired_eps);
            state
                .external_subs
                .set(vec![savero_core::subtitles::CinemaExternalSubtitleTrack {
                    id: "__paired_stitched_id__".to_owned(),
                    language_code: "id".to_owned(),
                    label: "Indonesian · Gabungan 2-in-1".to_owned(),
                    url: String::new(),
                    source: "paired".to_owned(),
                    file_name: None,
                    source_episode: Some(1),
                    is_hearing_impaired: false,
                    download_count: None,
                    match_score: 100,
                }]);
            state
                .selected_sub_id
                .set(Some("__paired_stitched_id__".to_owned()));
            state.cinema_auto_sync_locked.set(true);
            state.cinema_ai_sync_pct.set(100);
            state
                .cinema_auto_sync_status
                .set("Gabungan 2-in-1 (0.00s)".to_owned());
            state.active_playback.set(Some(CinemaPlaybackItem {
                media_type: CinemaMediaType::Tv,
                tmdb_id: Some(37606),
                imdb_id: Some("tt1942683".to_owned()),
                mal_id: None,
                title: "The Amazing World of Gumball".to_owned(),
                poster_path: None,
                backdrop_path: Some(gb_bg),
                overview: Some(
                    "Gumball dan Darwin harus menjaga Anais secara bertanggung jawab.".to_owned(),
                ),
                season: 1,
                episode: 1,
                total_seasons: Some(6),
                total_episodes: Some(18),
                anime_audio: None,
                start_at_seconds: 196.0,
            }));
        }
        "cinema-watch-hp" | "cinema-watch-hp-loading" => {
            let is_loading_preview = screen == "cinema-watch-hp-loading";
            state.active_tab.set(DesktopTab::Cinema);
            state.cinema_bridge_ready.set(!is_loading_preview);
            state.cinema_frame_ready.set(!is_loading_preview);
            state.cinema_danmaku_enabled.set(true);
            state.cinema_is_paused.set(false);
            state.cinema_current_sec.set(507.0);
            state.cinema_duration_sec.set(3690.0);
            state.cinema_buffered_sec.set(920.0);
            let hp_bg = svg_art("#1D1912", "#090806", "#D4AF37", "PRIVET DRIVE", 1280, 720);
            let hp_eps = vec![
                CinemaEpisodeItem {
                    id: 7001,
                    season_number: 1,
                    episode_number: 1,
                    name: "The Boy Who Lived".to_owned(),
                    overview: "Di sebuah malam berkabut di Privet Drive, nasib penyihir muda Harry Potter berubah selamanya.".to_owned(),
                    still_url: Some(svg_art("#1E241E", "#0C0F0B", "#D4AF37", "S1:E1", 320, 180)),
                    runtime: Some(62),
                    air_date: Some("2026-12-25".to_owned()),
                    tmdb_episode_number: Some(1),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 7002,
                    season_number: 1,
                    episode_number: 2,
                    name: "The Sorting Hat".to_owned(),
                    overview: "Tiba di Kastil Hogwarts, Harry dan teman-temannya menghadapi Topi Seleksi di Great Hall.".to_owned(),
                    still_url: Some(svg_art("#271A14", "#0E0A08", "#E5B856", "S1:E2", 320, 180)),
                    runtime: Some(58),
                    air_date: Some("2026-12-25".to_owned()),
                    tmdb_episode_number: Some(2),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 7003,
                    season_number: 1,
                    episode_number: 3,
                    name: "Episode 3".to_owned(),
                    overview: String::new(),
                    still_url: None,
                    runtime: None,
                    air_date: Some("2027-01-01".to_owned()),
                    tmdb_episode_number: Some(3),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 7004,
                    season_number: 1,
                    episode_number: 4,
                    name: "Episode 4".to_owned(),
                    overview: String::new(),
                    still_url: None,
                    runtime: None,
                    air_date: Some("2027-01-08".to_owned()),
                    tmdb_episode_number: Some(4),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
                CinemaEpisodeItem {
                    id: 7005,
                    season_number: 1,
                    episode_number: 5,
                    name: "Episode 5".to_owned(),
                    overview: String::new(),
                    still_url: None,
                    runtime: None,
                    air_date: None,
                    tmdb_episode_number: Some(5),
                    paired_second_title: None,
                    paired_second_overview: None,
                    paired_second_still_url: None,
                    paired_second_tmdb_ep: None,
                    paired_split_ratio: None,
                },
            ];
            state.cinema_watch_detail.set(Some(CinemaTitleDetail {
                tmdb_id: 224_377,
                imdb_id: Some("tt27510174".to_owned()),
                media_type: CinemaMediaType::Tv,
                title: "Harry Potter".to_owned(),
                tagline: Some("A faithful adaptation of the beloved books.".to_owned()),
                overview: "Kisah perjalanan Harry Potter selama tujuh tahun di Sekolah Sihir Hogwarts, penuh persahabatan, misteri, dan pertarungan melawan kegelapan.".to_owned(),
                poster_url: None,
                backdrop_url: Some(hp_bg.clone()),
                logo_url: Some(
                    "data:image/svg+xml;utf8,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='540'%20height='92'%20viewBox='0%200%20540%2092'%3E%3Ctext%20x='270'%20y='66'%20text-anchor='middle'%20fill='%23F0D98A'%20font-family='Georgia,serif'%20font-size='50'%20font-weight='700'%20letter-spacing='4'%3EHARRY%20POTTER%3C/text%3E%3C/svg%3E".to_owned(),
                ),
                original_language: Some("en".to_owned()),
                certification: Some("13+".to_owned()),
                release_year: Some(2026),
                vote_average: 8.8,
                runtime_minutes: Some(61),
                genres: vec!["Fantasy".to_owned(), "Drama".to_owned()],
                cast: Vec::new(),
                directors: Vec::new(),
                studios: Vec::new(),
                networks: Vec::new(),
                episode_groups: Vec::new(),
                collection_id: None,
                collection_name: None,
                trailer_youtube_key: None,
                total_seasons: Some(1),
                total_episodes: Some(8),
                seasons: vec![1],
                episodes: hp_eps.clone(),
                has_digital_release: None,
                likely_cam: false,
                quality_label: Some("1080p".to_owned()),
                origin_countries: vec!["GB".to_owned(), "US".to_owned()],
                genre_ids: vec![10765, 18],
                tmdb_reviews: Vec::new(),
            }));
            state.cinema_watch_episodes.set(hp_eps);
            state.cinema_watch_comments.set(vec![
                CinemaCommentRow {
                    id: "hp-cm-1".to_owned(),
                    profile: "Soffie".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "224377".to_owned(),
                    tmdb_id: Some(224_377),
                    mal_id: None,
                    title: "Harry Potter".to_owned(),
                    poster_path: None,
                    backdrop_path: None,
                    season: Some(1),
                    episode: Some(1),
                    video_time_sec: Some(505.0),
                    canonical_time_sec: Some(505.0),
                    body: "Great Hall-nya megah banget, lilinnya bikin merinding!".to_owned(),
                    created_at: "2026-12-28T20:15:00Z".to_owned(),
                },
                CinemaCommentRow {
                    id: "hp-cm-2".to_owned(),
                    profile: "Savero".to_owned(),
                    media_type: "tv".to_owned(),
                    external_id: "224377".to_owned(),
                    tmdb_id: Some(224_377),
                    mal_id: None,
                    title: "Harry Potter".to_owned(),
                    poster_path: None,
                    backdrop_path: None,
                    season: Some(1),
                    episode: Some(1),
                    video_time_sec: None,
                    canonical_time_sec: None,
                    body: "Atmosfer Privet Drive-nya sinematik parah.".to_owned(),
                    created_at: "2026-12-28T20:17:00Z".to_owned(),
                },
            ]);
            state.cinema_danmaku_rows.set(vec![CinemaDanmakuRow {
                id: "hp-dm-1".to_owned(),
                profile: "Soffie".to_owned(),
                mood: "terpesona".to_owned(),
                media_type: "tv".to_owned(),
                external_id: "224377".to_owned(),
                season: 1,
                episode: 1,
                video_time_sec: 505.0,
                canonical_time_sec: Some(505.0),
                reply_to_id: None,
                reply_to_profile: None,
                reply_preview: None,
                is_pinned: false,
                body: "Lumos!! Lampu jalannya keren banget".to_owned(),
                created_at: "2026-12-28T20:18:00Z".to_owned(),
            }]);
            state.active_playback.set(Some(CinemaPlaybackItem {
                media_type: CinemaMediaType::Tv,
                tmdb_id: Some(224_377),
                imdb_id: Some("tt27510174".to_owned()),
                mal_id: None,
                title: "Harry Potter".to_owned(),
                poster_path: None,
                backdrop_path: Some(hp_bg),
                overview: Some("Di sebuah malam berkabut di Privet Drive, nasib penyihir muda Harry Potter berubah selamanya.".to_owned()),
                season: 1,
                episode: 1,
                total_seasons: Some(1),
                total_episodes: Some(8),
                anime_audio: None,
                start_at_seconds: 507.0,
            }));
        }
        "cinema-discover" => {
            state.active_tab.set(DesktopTab::Cinema);
            let mut disc_pool = movies.clone();
            disc_pool.extend(series.clone());
            state.cinema_discover_open.set(true);
            state.cinema_discover_items.set(disc_pool.clone());
            state.cinema_discover_total_results.set(240);
            state.cinema_discover_total_pages.set(12);
            state.cinema_discover_page.set(1);
            if let Some(first) = disc_pool.first().cloned() {
                state.cinema_discover_selected.set(Some(first));
                state.cinema_discover_selected_detail.set(Some(CinemaTitleDetail {
                    tmdb_id: 157336,
                    imdb_id: Some("tt0816692".to_owned()),
                    media_type: CinemaMediaType::Movie,
                    title: "Interstellar".to_owned(),
                    tagline: Some("Mankind was born on Earth. It was never meant to die here.".to_owned()),
                    overview: "Sekelompok penjelajah memanfaatkan lubang cacing baru untuk melampaui batas perjalanan antariksa demi masa depan umat manusia.".to_owned(),
                    poster_url: None,
                    backdrop_url: Some(hero_bg.clone()),
                    logo_url: None,
                    original_language: Some("en".to_owned()),
                    certification: Some("13+".to_owned()),
                    release_year: Some(2014),
                    vote_average: 8.7,
                    runtime_minutes: Some(169),
                    genres: vec!["Petualangan".to_owned(), "Drama".to_owned(), "Fiksi Ilmiah".to_owned()],
                    cast: vec![
                        CinemaCastMember {
                            id: 10297,
                            name: "Matthew McConaughey".to_owned(),
                            character: "Cooper".to_owned(),
                            profile_url: None,
                        },
                        CinemaCastMember {
                            id: 1813,
                            name: "Anne Hathaway".to_owned(),
                            character: "Brand".to_owned(),
                            profile_url: None,
                        },
                    ],
                    directors: vec![savero_core::models::CinemaPersonRef {
                        id: 525,
                        name: "Christopher Nolan".to_owned(),
                        role: "Sutradara".to_owned(),
                        profile_url: None,
                    }],
                    studios: Vec::new(),
                    networks: Vec::new(),
                    episode_groups: Vec::new(),
                    collection_id: None,
                    collection_name: None,
                    trailer_youtube_key: None,
                    total_seasons: None,
                    total_episodes: None,
                    seasons: Vec::new(),
                    episodes: Vec::new(),
                    has_digital_release: Some(true),
                    likely_cam: false,
                    quality_label: Some("4K".to_owned()),
                    origin_countries: vec!["US".to_owned(), "GB".to_owned()],
                    genre_ids: vec![12, 18, 878],
                    tmdb_reviews: Vec::new(),
                }));
            }
        }
        "cinema-detail-anime" => {
            state.active_tab.set(DesktopTab::Cinema);
            let jjk_bg = svg_art("#221738", "#0B0914", "#8B5CF6", "JUJUTSU KAISEN", 1280, 720);
            let jjk_item = CinemaCatalogItem {
                tmdb_id: 95479,
                media_type: CinemaMediaType::Anime,
                title: "JUJUTSU KAISEN".to_owned(),
                overview: "Yuji Itadori menelan jari kutukan kuno Ryomen Sukuna dan bergabung ke Tokyo Jujutsu High.".to_owned(),
                poster_path: Some(svg_art("#221738", "#0B0914", "#8B5CF6", "JJK", 320, 480)),
                backdrop_path: Some(jjk_bg.clone()),
                release_year: Some(2020),
                vote_average: 8.6,
                genre_ids: vec![16, 10759, 10765],
                reason_tag: Some("Anime Populer".to_owned()),
                titled_backdrop_url: None,
                logo_url: None,
                trailer_youtube_key: None,
                quality_label: Some("1080p".to_owned()),
                latest_season: Some(2),
                latest_episode: Some(23),
            };
            state.cinema_portal.set(Some(crate::state::CinemaPortalState {
                item: jjk_item,
                rail_id: "rail-anime".to_owned(),
                mode: crate::state::CinemaPortalMode::PreviewModal,
                card_left: 340.0,
                card_top: 280.0,
                card_width: 296.0,
                card_height: 166.0,
                viewport_w: 1400.0,
                viewport_h: 880.0,
                trailer_muted: true,
                hover_generation: 1,
                bloom_toggle: false,
            }));
            state.detail_modal.set(Some(CinemaTitleDetail {
                tmdb_id: 95479,
                imdb_id: Some("tt12343534".to_owned()),
                media_type: CinemaMediaType::Anime,
                title: "JUJUTSU KAISEN".to_owned(),
                tagline: Some("A boy fights for the right death.".to_owned()),
                overview: "Yuji Itadori menelan jari kutukan kuno Ryomen Sukuna dan bergabung ke Tokyo Jujutsu High untuk memusnahkan kutukan berbahaya.".to_owned(),
                poster_url: None,
                backdrop_url: Some(jjk_bg),
                logo_url: None,
                original_language: Some("ja".to_owned()),
                certification: Some("16+".to_owned()),
                release_year: Some(2020),
                vote_average: 8.6,
                runtime_minutes: Some(24),
                genres: vec!["Animasi".to_owned(), "Aksi & Petualangan".to_owned(), "Fantasi".to_owned()],
                cast: Vec::new(),
                directors: Vec::new(),
                studios: Vec::new(),
                networks: Vec::new(),
                episode_groups: Vec::new(),
                collection_id: None,
                collection_name: None,
                trailer_youtube_key: None,
                total_seasons: Some(2),
                total_episodes: Some(47),
                seasons: vec![1, 2],
                episodes: vec![
                    CinemaEpisodeItem {
                        id: 9547901,
                        season_number: 1,
                        episode_number: 1,
                        name: "Ryomen Sukuna".to_owned(),
                        overview: "Yuji bertemu Megumi Fushiguro dan menghadapi kutukan tingkat khusus di sekolahnya.".to_owned(),
                        still_url: Some(svg_art("#26183D", "#0E0A17", "#A78BFA", "EP 1", 320, 180)),
                        runtime: Some(24),
                        air_date: Some("2020-10-03".to_owned()),
                        tmdb_episode_number: Some(1),
                        paired_second_title: None,
                        paired_second_overview: None,
                        paired_second_still_url: None,
                        paired_second_tmdb_ep: None,
                        paired_split_ratio: None,
                    },
                    CinemaEpisodeItem {
                        id: 9547902,
                        season_number: 1,
                        episode_number: 2,
                        name: "For Myself".to_owned(),
                        overview: "Satoru Gojo menguji tekad Yuji sebelum membawanya ke Tokyo Jujutsu High.".to_owned(),
                        still_url: Some(svg_art("#1D263E", "#0B0F1A", "#60A5FA", "EP 2", 320, 180)),
                        runtime: Some(24),
                        air_date: Some("2020-10-10".to_owned()),
                        tmdb_episode_number: Some(2),
                        paired_second_title: None,
                        paired_second_overview: None,
                        paired_second_still_url: None,
                        paired_second_tmdb_ep: None,
                        paired_split_ratio: None,
                    },
                    CinemaEpisodeItem {
                        id: 9547903,
                        season_number: 1,
                        episode_number: 3,
                        name: "Bonus Baseball Interlude".to_owned(),
                        overview: "Episode selingan spesial latihan ringan antar siswa sebelum turnamen utama.".to_owned(),
                        still_url: Some(svg_art("#3B2818", "#16110C", "#F59E0B", "EP 3", 320, 180)),
                        runtime: Some(24),
                        air_date: Some("2020-10-17".to_owned()),
                        tmdb_episode_number: Some(3),
                        paired_second_title: None,
                        paired_second_overview: None,
                        paired_second_still_url: None,
                        paired_second_tmdb_ep: None,
                        paired_split_ratio: None,
                    },
                    CinemaEpisodeItem {
                        id: 9547904,
                        season_number: 1,
                        episode_number: 4,
                        name: "Special Recap: Curse Origins".to_owned(),
                        overview: "Kilas balik perjalanan awal Yuji, Megumi, dan Nobara.".to_owned(),
                        still_url: Some(svg_art("#27272A", "#121216", "#A1A1AA", "EP 4", 320, 180)),
                        runtime: Some(24),
                        air_date: Some("2020-10-24".to_owned()),
                        tmdb_episode_number: Some(4),
                        paired_second_title: None,
                        paired_second_overview: None,
                        paired_second_still_url: None,
                        paired_second_tmdb_ep: None,
                        paired_split_ratio: None,
                    },
                ],
                has_digital_release: Some(true),
                likely_cam: false,
                quality_label: Some("1080p".to_owned()),
                origin_countries: vec!["JP".to_owned()],
                genre_ids: vec![16, 10759, 10765],
                tmdb_reviews: Vec::new(),
            }));
            state.anime_filler_cache.write().insert(
                95479,
                savero_core::models::CinemaAnimeFillerData {
                    tmdb_id: 95479,
                    mal_ids: vec![40748],
                    source: "jikan+afl".to_owned(),
                    episodes: vec![
                        savero_core::models::AnimeEpisodeFillerEntry {
                            episode_number: 1,
                            season_number: Some(1),
                            kind: savero_core::models::AnimeFillerKind::Canon,
                            title: Some("Ryomen Sukuna".to_owned()),
                        },
                        savero_core::models::AnimeEpisodeFillerEntry {
                            episode_number: 2,
                            season_number: Some(1),
                            kind: savero_core::models::AnimeFillerKind::Mixed,
                            title: Some("For Myself".to_owned()),
                        },
                        savero_core::models::AnimeEpisodeFillerEntry {
                            episode_number: 3,
                            season_number: Some(1),
                            kind: savero_core::models::AnimeFillerKind::Filler,
                            title: Some("Bonus Baseball Interlude".to_owned()),
                        },
                        savero_core::models::AnimeEpisodeFillerEntry {
                            episode_number: 4,
                            season_number: Some(1),
                            kind: savero_core::models::AnimeFillerKind::Recap,
                            title: Some("Special Recap".to_owned()),
                        },
                    ],
                    canon_count: 42,
                    mixed_count: 3,
                    filler_count: 1,
                    recap_count: 1,
                    fetched_at: None,
                },
            );
            state.critic_reviews_cache.write().insert(
                "anime:95479".to_owned(),
                savero_core::models::CinemaCriticReviews {
                    tmdb_id: 95479,
                    media_type: "anime".to_owned(),
                    imdb_id: Some("tt12343534".to_owned()),
                    rotten_tomatoes_pct: Some(97),
                    rotten_tomatoes_critics_certified: Some(true),
                    rotten_tomatoes_audience_pct: Some(94),
                    rotten_tomatoes_audience_certified: Some(true),
                    metacritic_score: Some(82),
                    imdb_rating: Some(8.6),
                    wikipedia_url: Some("https://en.wikipedia.org/wiki/Jujutsu_Kaisen".to_owned()),
                    wikipedia_summary: Some(
                        "Jujutsu Kaisen earned widespread praise for MAPPA's fluid sakuga fight choreography, dynamic pacing, and ensemble cast chemistry.".to_owned(),
                    ),
                    tmdb_reviews: vec![savero_core::models::TmdbUserReview {
                        author: "SakugaFan".to_owned(),
                        rating: Some(9.0),
                        content: "Animasi pertarungannya sangat halus dengan desain karakter dan musik yang ikonik.".to_owned(),
                        created_at: Some("2021-03-28T11:00:00Z".to_owned()),
                        url: None,
                    }],
                    fetched_at: None,
                },
            );
        }
        "cinema-intro" => {
            state.active_tab.set(DesktopTab::Cinema);
            state.startup_intro_replay_tok.set(1);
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
