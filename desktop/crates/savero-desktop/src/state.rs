//! Centralized reactive Dioxus Signals application state & cloud sync helpers.

use dioxus::prelude::*;
use savero_backend::auth::AuthClient;
use savero_backend::realtime::{RealtimeEvent, RealtimeHandle, spawn_realtime};
use savero_backend::storage::{self, DesktopPreferences};
use savero_backend::supabase::{MorningBriefingResponse, SupabaseClient};
use savero_backend::tmdb_cinema::TmdbCinemaClient;
use savero_backend::updater::{self, UpdateCheckOutcome};
use savero_backend::youtube_music::YouTubeMusicClient;
use savero_core::config::AppConfig;
use savero_core::models::{
    AuthSession, CallSessionRecord, ChatMessageRecord, ChatThreadKind, CinemaCatalogItem,
    CinemaCommentRow, CinemaEpisodeItem, CinemaMediaType, CinemaPlaybackItem, CinemaTitleDetail,
    CinemaWatchProgressRow, CoupleMusicTrackRow, CoupleProfile, CoupleReminderItem, CycleRecord,
    DailyCheckin, DailyHeartProgressRow, DesktopTab, EmbedProviderId, GalleryMemoryItem,
    ListenTogetherPacket, MusicListeningStateRow, MusicPlayHistoryRow, MusicPlayerSkin,
    MusicPlaylistRow, MusicTrack, SyncedLyricsResult, UpdateManifest, WatchTogetherPacket,
    WishlistPlace, WorkShiftRecord,
};
use savero_core::subtitles::{CinemaExternalSubtitleTrack, CinemaSubtitleCue};

#[derive(Clone, Copy)]
pub struct AppState {
    pub config: Signal<AppConfig>,
    pub local_port: Signal<u16>,
    pub prefs: Signal<DesktopPreferences>,
    pub theme_cloud_synced: Signal<bool>,

    // Auth & Session
    pub bootstrapping: Signal<bool>,
    pub session: Signal<Option<AuthSession>>,
    pub profile: Signal<Option<CoupleProfile>>,
    pub needs_profile_claim: Signal<bool>,
    pub active_tab: Signal<DesktopTab>,
    pub sidebar_collapsed: Signal<bool>,
    pub realtime_connected: Signal<bool>,
    pub realtime_handle: Signal<Option<RealtimeHandle>>,
    pub supabase: Signal<Option<SupabaseClient>>,
    pub ytm: Signal<YouTubeMusicClient>,
    pub tmdb: Signal<TmdbCinemaClient>,

    // Chat & Call (WhatsApp Desktop)
    pub active_thread: Signal<ChatThreadKind>,
    pub partner_messages: Signal<Vec<ChatMessageRecord>>,
    pub mimo_messages: Signal<Vec<ChatMessageRecord>>,
    pub reply_target: Signal<Option<ChatMessageRecord>>,
    pub mimo_busy: Signal<bool>,
    pub active_call: Signal<Option<CallSessionRecord>>,
    pub call_overlay_open: Signal<bool>,
    pub livekit_url: Signal<Option<String>>,
    pub livekit_token: Signal<Option<String>>,

    // Music (Spotify Desktop)
    pub couple_tracks: Signal<Vec<CoupleMusicTrackRow>>,
    pub playlists: Signal<Vec<MusicPlaylistRow>>,
    pub play_history: Signal<Vec<MusicPlayHistoryRow>>,
    pub partner_listening: Signal<Option<MusicListeningStateRow>>,
    pub current_track: Signal<Option<MusicTrack>>,
    pub queue: Signal<Vec<MusicTrack>>,
    pub queue_index: Signal<usize>,
    pub is_playing: Signal<bool>,
    pub music_time: Signal<f64>,
    pub music_duration: Signal<f64>,
    pub volume: Signal<f64>,
    pub music_muted: Signal<bool>,
    pub music_shuffle: Signal<bool>,
    pub music_repeat: Signal<bool>,
    pub music_library_collapsed: Signal<bool>,
    pub player_skin: Signal<MusicPlayerSkin>,
    pub lyrics: Signal<Option<SyncedLyricsResult>>,
    pub mv_video_id: Signal<Option<String>>,
    pub is_jam_active: Signal<bool>,
    pub jam_session_id: Signal<Option<String>>,
    pub music_right_open: Signal<bool>,

    // Cinema (Netflix Desktop + Dedicated Laman Player)
    pub trending_movies: Signal<Vec<CinemaCatalogItem>>,
    pub trending_tv: Signal<Vec<CinemaCatalogItem>>,
    pub popular_anime: Signal<Vec<CinemaCatalogItem>>,
    pub continue_watching: Signal<Vec<CinemaWatchProgressRow>>,
    pub my_list: Signal<Vec<CinemaCatalogItem>>,
    pub latest_comments: Signal<Vec<CinemaCommentRow>>,
    pub selected_platform_id: Signal<Option<String>>,
    pub platform_items: Signal<Vec<CinemaCatalogItem>>,
    pub detail_modal: Signal<Option<CinemaTitleDetail>>,
    pub detail_related: Signal<Vec<CinemaCatalogItem>>,
    pub detail_comments: Signal<Vec<CinemaCommentRow>>,
    pub active_playback: Signal<Option<CinemaPlaybackItem>>,
    pub active_provider: Signal<EmbedProviderId>,
    pub cinema_pip_mode: Signal<bool>,
    pub cinema_fullscreen: Signal<bool>,
    pub cinema_watch_detail: Signal<Option<CinemaTitleDetail>>,
    pub cinema_watch_episodes: Signal<Vec<CinemaEpisodeItem>>,
    pub cinema_watch_season: Signal<i32>,
    pub cinema_watch_related: Signal<Vec<CinemaCatalogItem>>,
    pub cinema_watch_comments: Signal<Vec<CinemaCommentRow>>,
    pub cinema_floating_reactions: Signal<Vec<(u64, String)>>,
    pub cinema_current_sec: Signal<f64>,
    pub cinema_duration_sec: Signal<f64>,
    pub external_subs: Signal<Vec<CinemaExternalSubtitleTrack>>,
    pub active_sub_cues: Signal<Vec<CinemaSubtitleCue>>,
    pub selected_sub_id: Signal<Option<String>>,
    pub watch_together_session_id: Signal<Option<String>>,

    // Us & Agenda (Kita Hub Parity)
    pub anniversary_date: Signal<String>,
    pub my_mood: Signal<String>,
    pub daily_checkins: Signal<Vec<DailyCheckin>>,
    pub gallery_memories: Signal<Vec<GalleryMemoryItem>>,
    pub heart_progress: Signal<Vec<DailyHeartProgressRow>>,
    pub morning_briefing: Signal<Option<MorningBriefingResponse>>,
    pub briefing_dismissed: Signal<bool>,
    pub work_shifts: Signal<Vec<WorkShiftRecord>>,
    pub reminders: Signal<Vec<CoupleReminderItem>>,
    pub cycles: Signal<Vec<CycleRecord>>,
    pub wishlist: Signal<Vec<WishlistPlace>>,

    // Auto-Updater & Toast
    pub available_update: Signal<Option<UpdateManifest>>,
    pub update_progress: Signal<Option<u8>>,
    pub update_status: Signal<String>,
    pub toast: Signal<Option<String>>,
}

impl AppState {
    pub fn init(config: AppConfig, local_port: u16, ytm: YouTubeMusicClient) -> Self {
        let prefs = storage::load_preferences();
        let default_provider = prefs.preferred_provider;
        let tmdb = TmdbCinemaClient::new(&config);

        Self {
            config: Signal::new(config),
            local_port: Signal::new(local_port),
            prefs: Signal::new(prefs),
            theme_cloud_synced: Signal::new(false),

            bootstrapping: Signal::new(true),
            session: Signal::new(None),
            profile: Signal::new(None),
            needs_profile_claim: Signal::new(false),
            active_tab: Signal::new(DesktopTab::Chat),
            sidebar_collapsed: Signal::new(false),
            realtime_connected: Signal::new(false),
            realtime_handle: Signal::new(None),
            supabase: Signal::new(None),
            ytm: Signal::new(ytm),
            tmdb: Signal::new(tmdb),

            active_thread: Signal::new(ChatThreadKind::Partner),
            partner_messages: Signal::new(Vec::new()),
            mimo_messages: Signal::new(Vec::new()),
            reply_target: Signal::new(None),
            mimo_busy: Signal::new(false),
            active_call: Signal::new(None),
            call_overlay_open: Signal::new(false),
            livekit_url: Signal::new(None),
            livekit_token: Signal::new(None),

            couple_tracks: Signal::new(Vec::new()),
            playlists: Signal::new(Vec::new()),
            play_history: Signal::new(Vec::new()),
            partner_listening: Signal::new(None),
            current_track: Signal::new(None),
            queue: Signal::new(Vec::new()),
            queue_index: Signal::new(0),
            is_playing: Signal::new(false),
            music_time: Signal::new(0.0),
            music_duration: Signal::new(0.0),
            volume: Signal::new(0.85),
            music_muted: Signal::new(false),
            music_shuffle: Signal::new(false),
            music_repeat: Signal::new(false),
            music_library_collapsed: Signal::new(false),
            player_skin: Signal::new(MusicPlayerSkin::Vinyl),
            lyrics: Signal::new(None),
            mv_video_id: Signal::new(None),
            is_jam_active: Signal::new(false),
            jam_session_id: Signal::new(None),
            music_right_open: Signal::new(true),

            trending_movies: Signal::new(Vec::new()),
            trending_tv: Signal::new(Vec::new()),
            popular_anime: Signal::new(Vec::new()),
            continue_watching: Signal::new(Vec::new()),
            my_list: Signal::new(Vec::new()),
            latest_comments: Signal::new(Vec::new()),
            selected_platform_id: Signal::new(None),
            platform_items: Signal::new(Vec::new()),
            detail_modal: Signal::new(None),
            detail_related: Signal::new(Vec::new()),
            detail_comments: Signal::new(Vec::new()),
            active_playback: Signal::new(None),
            active_provider: Signal::new(default_provider),
            cinema_pip_mode: Signal::new(false),
            cinema_fullscreen: Signal::new(false),
            cinema_watch_detail: Signal::new(None),
            cinema_watch_episodes: Signal::new(Vec::new()),
            cinema_watch_season: Signal::new(1),
            cinema_watch_related: Signal::new(Vec::new()),
            cinema_watch_comments: Signal::new(Vec::new()),
            cinema_floating_reactions: Signal::new(Vec::new()),
            cinema_current_sec: Signal::new(0.0),
            cinema_duration_sec: Signal::new(0.0),
            external_subs: Signal::new(Vec::new()),
            active_sub_cues: Signal::new(Vec::new()),
            selected_sub_id: Signal::new(None),
            watch_together_session_id: Signal::new(None),

            anniversary_date: Signal::new("2026-08-26".to_owned()),
            my_mood: Signal::new("bahagia".to_owned()),
            daily_checkins: Signal::new(Vec::new()),
            gallery_memories: Signal::new(Vec::new()),
            heart_progress: Signal::new(Vec::new()),
            morning_briefing: Signal::new(None),
            briefing_dismissed: Signal::new(false),
            work_shifts: Signal::new(Vec::new()),
            reminders: Signal::new(Vec::new()),
            cycles: Signal::new(Vec::new()),
            wishlist: Signal::new(Vec::new()),

            available_update: Signal::new(None),
            update_progress: Signal::new(None),
            update_status: Signal::new("Up to date".to_owned()),
            toast: Signal::new(None),
        }
    }

    pub fn asset_url(&self, rel: &str) -> String {
        let port = (self.local_port)();
        format!("http://127.0.0.1:{port}/asset/{rel}")
    }

    pub fn chibi_url(&self, prof: CoupleProfile, mood: &str) -> String {
        self.asset_url(&format!("chibis/{}", prof.chibi_head_file(mood)))
    }

    pub fn platform_logo_url(&self, file: &str) -> String {
        self.asset_url(&format!("platforms/{file}"))
    }

    pub fn audio_proxy_url(&self, video_id: &str) -> String {
        let port = (self.local_port)();
        format!("http://127.0.0.1:{port}/audio/{video_id}")
    }

    pub fn show_toast(mut self, msg: impl Into<String>) {
        let text = msg.into();
        self.toast.set(Some(text.clone()));
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_secs(3)).await;
            if (self.toast)().as_deref() == Some(text.as_str()) {
                self.toast.set(None);
            }
        });
    }

    pub fn trigger_cinema_reaction(mut self, emoji: &str, broadcast: bool) {
        let id = chrono::Utc::now().timestamp_millis().unsigned_abs();
        let em = emoji.to_owned();
        self.cinema_floating_reactions
            .write()
            .push((id, em.clone()));
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(1900)).await;
            self.cinema_floating_reactions
                .write()
                .retain(|(rid, _)| *rid != id);
        });

        if broadcast
            && let (Some(item), Some(prof), Some(rt)) = (
                (self.active_playback)(),
                (self.profile)(),
                (self.realtime_handle)(),
            )
        {
            let sid =
                (self.watch_together_session_id)().unwrap_or_else(|| "couple-watch".to_owned());
            let pkt = WatchTogetherPacket {
                session_id: sid,
                action: "reaction".to_owned(),
                media_type: item.media_type.as_str().to_owned(),
                external_id: item.external_id(),
                tmdb_id: item.tmdb_id,
                imdb_id: item.imdb_id,
                mal_id: item.mal_id,
                title: item.title,
                poster_path: item.poster_path,
                season: item.season,
                episode: item.episode,
                provider_id: (self.active_provider)().as_str().to_owned(),
                position_sec: (self.cinema_current_sec)(),
                anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                is_playing: true,
                reaction_emoji: Some(em),
                updated_by: prof.as_str().to_owned(),
                sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
            };
            if let Ok(val) = serde_json::to_value(pkt) {
                rt.send_broadcast("cinema_watch_sync", val);
            }
        }
    }

    /// Saves preferences per active couple profile locally AND syncs theme + chat wallpaper to Supabase.
    pub fn save_prefs(mut self, next: DesktopPreferences) {
        let prof = (self.profile)();
        if let Some(p) = prof {
            let _ = storage::save_preferences_for(p, &next);
        } else {
            let _ = storage::save_preferences(&next);
        }
        let theme_snapshot = next.theme.clone();
        self.prefs.set(next);

        if let (Some(supa), Some(p)) = ((self.supabase)(), prof) {
            spawn(async move {
                if supa.upsert_profile_theme(p, &theme_snapshot).await.is_ok() {
                    self.theme_cloud_synced.set(true);
                }
            });
        }
    }

    pub fn hydrate_after_auth(mut self, sess: AuthSession) {
        let cfg = (self.config)();
        let auth = AuthClient::new(cfg.clone());
        let supa = SupabaseClient::new(cfg.clone(), sess.access_token.clone());
        self.session.set(Some(sess.clone()));
        self.supabase.set(Some(supa.clone()));

        spawn(async move {
            match auth.fetch_bound_profile(&sess).await {
                Ok(Some(prof)) => {
                    // Instant per-account local theme restore before network completes
                    let local_prof_prefs = storage::load_preferences_for(prof);
                    self.active_provider
                        .set(local_prof_prefs.preferred_provider);
                    self.prefs.set(local_prof_prefs);
                    self.profile.set(Some(prof));
                    self.needs_profile_claim.set(false);
                    self.start_realtime_and_load_all(supa, prof).await;
                }
                Ok(None) => {
                    self.needs_profile_claim.set(true);
                }
                Err(e) => {
                    self.show_toast(format!("Gagal memuat profil: {e}"));
                }
            }
            self.bootstrapping.set(false);
        });
    }

    pub async fn start_realtime_and_load_all(mut self, supa: SupabaseClient, prof: CoupleProfile) {
        let cfg = (self.config)();
        let token = (self.session)().map(|s| s.access_token).unwrap_or_default();

        // 0. Per-account Supabase cloud theme sync (each account keeps its own theme & wallpaper!)
        let supa_theme = supa.clone();
        spawn(async move {
            match supa_theme.load_profile_theme(prof).await {
                Ok(Some(cloud_theme)) => {
                    let mut next = storage::load_preferences_for(prof);
                    next.theme = cloud_theme;
                    let _ = storage::save_preferences_for(prof, &next);
                    self.prefs.set(next);
                    self.theme_cloud_synced.set(true);
                }
                Ok(None) => {
                    let current_theme = (self.prefs)().theme;
                    if supa_theme
                        .upsert_profile_theme(prof, &current_theme)
                        .await
                        .is_ok()
                    {
                        self.theme_cloud_synced.set(true);
                    }
                }
                Err(_) => {}
            }
        });

        // 1. Start resilient Phoenix Realtime WebSocket (shares `couple-ephemeral-chat` with iOS!)
        let rt = spawn_realtime(cfg.clone(), token);
        let mut rx = rt.subscribe();
        self.realtime_handle.set(Some(rt));

        let supa_rt = supa.clone();
        spawn(async move {
            while let Ok(ev) = rx.recv().await {
                match ev {
                    RealtimeEvent::Connected => self.realtime_connected.set(true),
                    RealtimeEvent::Disconnected => self.realtime_connected.set(false),
                    RealtimeEvent::TableChanged { table } => match table.as_str() {
                        "chat_messages" => {
                            self.reload_chat(&supa_rt, prof).await;
                        }
                        "call_sessions" => {
                            if let Ok(call) = supa_rt.fetch_active_call().await {
                                self.active_call.set(call);
                            }
                        }
                        "cinema_watch_progress" => {
                            if let Ok(rows) = supa_rt.load_cinema_watch_progress(40).await {
                                self.continue_watching.set(rows);
                            }
                        }
                        "cinema_comments" => {
                            if let Ok(rows) = supa_rt.load_latest_cinema_comments(24).await {
                                self.latest_comments.set(rows);
                            }
                            if let Some(item) = (self.active_playback)()
                                && let Ok(wc) = supa_rt
                                    .load_cinema_comments_for(
                                        item.media_type.as_str(),
                                        &item.external_id(),
                                    )
                                    .await
                            {
                                self.cinema_watch_comments.set(wc);
                            }
                        }
                        "music_listening_state" => {
                            self.reload_partner_listening(&supa_rt, prof).await;
                        }
                        "daily_checkins" => {
                            if let Ok(rows) = supa_rt.load_daily_checkins(24).await {
                                self.daily_checkins.set(rows);
                            }
                        }
                        "profile_theme_preferences" => {
                            if let Ok(Some(cloud_theme)) = supa_rt.load_profile_theme(prof).await {
                                let mut next = (self.prefs)();
                                if next.theme != cloud_theme {
                                    next.theme = cloud_theme;
                                    let _ = storage::save_preferences_for(prof, &next);
                                    self.prefs.set(next);
                                    self.theme_cloud_synced.set(true);
                                }
                            }
                        }
                        _ => {}
                    },
                    RealtimeEvent::Broadcast { event, payload } => {
                        self.handle_realtime_broadcast(&event, payload, prof);
                    }
                }
            }
        });

        // 2. Parallel load Tier 1 (Chat, Calls, Cinema Progress, Music, Us & Agenda)
        self.reload_chat(&supa, prof).await;

        let s1 = supa.clone();
        spawn(async move {
            if let Ok(call) = s1.fetch_active_call().await {
                self.active_call.set(call);
            }
            if let Ok(tracks) = s1.load_couple_tracks().await {
                self.couple_tracks.set(tracks);
            }
            if let Ok(pls) = s1.load_playlists().await {
                self.playlists.set(pls);
            }
            if let Ok(hist) = s1.load_music_play_history(30).await {
                self.play_history.set(hist);
            }
            self.reload_partner_listening(&s1, prof).await;
        });

        let s2 = supa.clone();
        let tmdb = (self.tmdb)();
        spawn(async move {
            if let Ok(cw) = s2.load_cinema_watch_progress(40).await {
                self.continue_watching.set(cw);
            }
            if let Ok(ml) = s2.load_cinema_my_list().await {
                self.my_list.set(ml);
            }
            if let Ok(cm) = s2.load_latest_cinema_comments(24).await {
                self.latest_comments.set(cm);
            }
            if let Ok(movies) = tmdb.fetch_trending(CinemaMediaType::Movie).await {
                self.trending_movies.set(movies);
            }
            if let Ok(tv) = tmdb.fetch_trending(CinemaMediaType::Tv).await {
                self.trending_tv.set(tv);
            }
            if let Ok(anime) = tmdb.fetch_popular_anime().await {
                self.popular_anime.set(anime);
            }
        });

        let s3 = supa.clone();
        spawn(async move {
            let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
            if let Ok(ch) = s3.load_daily_checkins(24).await {
                if let Some(my_last) = ch.iter().find(|c| c.profile == prof) {
                    self.my_mood
                        .set(mood_to_slug(&my_last.expression).to_owned());
                }
                self.daily_checkins.set(ch);
            }
            if let Ok(gal) = s3.load_gallery_memories(40).await {
                self.gallery_memories.set(gal);
            }
            if let Ok(hp) = s3.load_heart_progress(&today).await {
                self.heart_progress.set(hp);
            }
            if let Ok(sh) = s3.load_work_shifts().await {
                self.work_shifts.set(sh);
            }
            if let Ok(rem) = s3.load_reminders().await {
                self.reminders.set(rem);
            }
            if let Ok(cyc) = s3.load_cycle_records().await {
                self.cycles.set(cyc);
            }
            if let Ok(wl) = s3.load_wishlist_places().await {
                self.wishlist.set(wl);
            }
            if let Ok(br) = s3.fetch_morning_briefing(prof).await {
                self.morning_briefing.set(Some(br));
            }
        });

        // 3. Silent background GitHub Releases Auto-Update check (3s after launch + every 30m)
        let cfg_upd = cfg.clone();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_secs(3)).await;
            loop {
                if let Ok(UpdateCheckOutcome::Available(manifest)) =
                    updater::check_for_update(&cfg_upd).await
                {
                    self.update_status
                        .set(format!("Versi baru v{} tersedia", manifest.version));
                    self.available_update.set(Some(manifest));
                }
                tokio::time::sleep(std::time::Duration::from_secs(1800)).await;
            }
        });
    }

    pub async fn reload_chat(mut self, supa: &SupabaseClient, prof: CoupleProfile) {
        let couple_tid = ChatThreadKind::Partner.db_thread_id(prof);
        let mimo_tid = ChatThreadKind::Mimo.db_thread_id(prof);
        if let Ok(msgs) = supa.load_chat_messages(couple_tid, 60).await {
            let visible: Vec<ChatMessageRecord> = msgs
                .into_iter()
                .filter(|m| m.is_visible_for(prof))
                .collect();
            self.partner_messages.set(visible);
        }
        if let Ok(msgs) = supa.load_chat_messages(mimo_tid, 60).await {
            let visible: Vec<ChatMessageRecord> = msgs
                .into_iter()
                .filter(|m| m.is_visible_for(prof))
                .collect();
            self.mimo_messages.set(visible);
        }
    }

    async fn reload_partner_listening(mut self, supa: &SupabaseClient, prof: CoupleProfile) {
        if let Ok(rows) = supa.load_music_listening_states().await {
            let partner_name = prof.partner().as_str();
            let found = rows
                .into_iter()
                .find(|r| r.profile.eq_ignore_ascii_case(partner_name));
            self.partner_listening.set(found);
        }
    }

    fn handle_realtime_broadcast(
        mut self,
        event: &str,
        payload: serde_json::Value,
        my_profile: CoupleProfile,
    ) {
        match event {
            "music_jam" => {
                if let Ok(pkt) = serde_json::from_value::<ListenTogetherPacket>(payload)
                    && !pkt.updated_by.eq_ignore_ascii_case(my_profile.as_str())
                {
                    let track = MusicTrack {
                        id: pkt.track_id.clone(),
                        youtube_video_id: Some(pkt.track_id),
                        title: pkt.title,
                        artist: pkt.artist,
                        album: pkt.album,
                        duration_seconds: pkt.duration_seconds,
                        artwork_url: pkt.artwork_url,
                    };
                    self.is_jam_active.set(true);
                    self.jam_session_id.set(Some(pkt.session_id));
                    self.play_track(track, false);
                    self.is_playing.set(pkt.is_playing);
                    self.show_toast(format!(
                        "Listen Together disinkronkan dengan {}",
                        pkt.updated_by
                    ));
                }
            }
            "cinema_watch_sync" => {
                if let Ok(pkt) = serde_json::from_value::<WatchTogetherPacket>(payload)
                    && !pkt.updated_by.eq_ignore_ascii_case(my_profile.as_str())
                {
                    if let Some(emoji) = pkt.reaction_emoji {
                        self.trigger_cinema_reaction(&emoji, false);
                        self.show_toast(format!("{}: {emoji}", pkt.updated_by));
                    } else if pkt.action == "open" || pkt.action == "auto_open_call" {
                        let item = CinemaPlaybackItem {
                            media_type: CinemaMediaType::from_db(&pkt.media_type),
                            tmdb_id: pkt.tmdb_id,
                            imdb_id: pkt.imdb_id,
                            mal_id: pkt.mal_id,
                            title: pkt.title,
                            poster_path: pkt.poster_path.clone(),
                            backdrop_path: pkt.poster_path,
                            overview: None,
                            season: pkt.season.max(1),
                            episode: pkt.episode.max(1),
                            total_seasons: None,
                            total_episodes: None,
                            anime_audio: None,
                            start_at_seconds: pkt.position_sec,
                        };
                        self.watch_together_session_id.set(Some(pkt.session_id));
                        self.active_provider
                            .set(EmbedProviderId::from_db(&pkt.provider_id));
                        self.open_cinema_player(item, false);
                        self.active_tab.set(DesktopTab::Cinema);
                    }
                }
            }
            _ => {}
        }
    }

    pub fn play_track(mut self, track: MusicTrack, broadcast_jam: bool) {
        let vid = track.video_id().to_owned();
        let title = track.title.clone();
        let artist = track.artist.clone();
        let dur = track.duration_seconds;

        self.current_track.set(Some(track.clone()));
        self.is_playing.set(true);
        self.music_time.set(0.0);
        self.music_duration.set(dur);
        self.lyrics.set(None);
        self.mv_video_id.set(None);

        let ytm = (self.ytm)();
        let track_mv = track.clone();
        spawn(async move {
            let lyr = ytm.fetch_synced_lyrics(&title, &artist, dur).await;
            self.lyrics.set(lyr);
            let mv_id = ytm.resolve_official_mv_id(&track_mv).await;
            self.mv_video_id.set(mv_id);
        });

        if let (Some(supa), Some(prof)) = ((self.supabase)(), (self.profile)()) {
            let jam = (self.is_jam_active)();
            let jam_id = (self.jam_session_id)();
            let jam_id_db = jam_id.clone();
            let t_clone = track.clone();
            spawn(async move {
                let _ = supa
                    .upsert_music_listening_state(prof, &t_clone, true, jam, jam_id_db.as_deref())
                    .await;
                let _ = supa.record_music_play(prof, &t_clone).await;
            });

            if broadcast_jam
                && (self.is_jam_active)()
                && let Some(rt) = (self.realtime_handle)()
            {
                let pkt = ListenTogetherPacket {
                    session_id: jam_id.unwrap_or_else(|| "couple-jam".to_owned()),
                    action: "play".to_owned(),
                    track_id: vid,
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    artwork_url: track.artwork_url,
                    duration_seconds: track.duration_seconds,
                    position_seconds: 0.0,
                    anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                    is_playing: true,
                    updated_by: prof.as_str().to_owned(),
                };
                if let Ok(val) = serde_json::to_value(pkt) {
                    rt.send_broadcast("music_jam", val);
                }
            }
        }
    }

    /// Opens the dedicated Cinema Watch Page ("Laman Player") first — NEVER jumps directly to bare fullscreen.
    pub fn open_cinema_player(mut self, item: CinemaPlaybackItem, broadcast_if_together: bool) {
        let is_together = (self.watch_together_session_id)().is_some()
            || (self.active_call)()
                .as_ref()
                .is_some_and(|c| c.status == "active");

        if is_together && (self.watch_together_session_id)().is_none() {
            self.watch_together_session_id
                .set(Some(uuid::Uuid::new_v4().to_string()));
        }

        let preferred = (self.prefs)().preferred_provider;
        let provider = if item.media_type == CinemaMediaType::Anime {
            EmbedProviderId::Vidlink
        } else {
            preferred
        };

        self.active_provider.set(provider);
        self.cinema_pip_mode.set(false);
        self.cinema_fullscreen.set(false);
        self.cinema_watch_season.set(item.season.max(1));
        self.cinema_current_sec.set(item.start_at_seconds);
        self.external_subs.set(Vec::new());
        self.active_sub_cues.set(Vec::new());
        self.selected_sub_id.set(None);
        self.active_playback.set(Some(item.clone()));
        self.detail_modal.set(None);

        // Background hydrate Watch Page metadata: full detail, active season episodes, related, comments & OpenSubtitles
        let tmdb = (self.tmdb)();
        let pref_lang = (self.prefs)().auto_subtitle_lang.clone();
        let item_sub = item.clone();
        let supa_opt = (self.supabase)();
        spawn(async move {
            // 1. Title detail + episodes + More Like This for Laman Player tabs
            if let Some(tid) = item_sub.tmdb_id.filter(|id| *id > 0)
                && let Ok((detail, related)) =
                    tmdb.fetch_title_detail(item_sub.media_type, tid).await
            {
                let season_eps =
                    if item_sub.media_type != CinemaMediaType::Movie && item_sub.season > 1 {
                        tmdb.fetch_season_episodes(tid, item_sub.season)
                            .await
                            .unwrap_or_else(|_| detail.episodes.clone())
                    } else {
                        detail.episodes.clone()
                    };
                self.cinema_watch_episodes.set(season_eps);
                self.cinema_watch_detail.set(Some(detail));
                self.cinema_watch_related.set(related);
            }

            // 2. Live couple comments for this title
            if let Some(supa_c) = supa_opt
                && let Ok(cm) = supa_c
                    .load_cinema_comments_for(item_sub.media_type.as_str(), &item_sub.external_id())
                    .await
            {
                self.cinema_watch_comments.set(cm);
            }

            // 3. OpenSubtitles v3 -> v2 external auto-subtitle cascade
            let tracks = tmdb.fetch_external_subtitles(&item_sub).await;
            if let Some(best) = tracks
                .iter()
                .find(|t| t.language_code == pref_lang)
                .or_else(|| tracks.iter().find(|t| t.language_code == "en"))
                .or_else(|| tracks.first())
                .cloned()
            {
                let cues = tmdb.download_subtitle_cues(&best.url).await;
                self.selected_sub_id.set(Some(best.id));
                self.active_sub_cues.set(cues);
            }
            self.external_subs.set(tracks);
        });

        // Persist initial Continue Watching entry & optional Watch Together broadcast
        if let (Some(supa), Some(prof)) = ((self.supabase)(), (self.profile)()) {
            let item_db = item.clone();
            let prov_str = provider.as_str().to_owned();
            spawn(async move {
                let _ = supa
                    .upsert_cinema_watch_progress(
                        prof,
                        &item_db,
                        &prov_str,
                        item_db.start_at_seconds,
                        3600.0,
                    )
                    .await;
                if let Ok(cw) = supa.load_cinema_watch_progress(40).await {
                    self.continue_watching.set(cw);
                }
            });

            if broadcast_if_together
                && let (Some(sid), Some(rt)) =
                    ((self.watch_together_session_id)(), (self.realtime_handle)())
            {
                let pkt = WatchTogetherPacket {
                    session_id: sid,
                    action: "open".to_owned(),
                    media_type: item.media_type.as_str().to_owned(),
                    external_id: item.external_id(),
                    tmdb_id: item.tmdb_id,
                    imdb_id: item.imdb_id,
                    mal_id: item.mal_id,
                    title: item.title,
                    poster_path: item.poster_path,
                    season: item.season,
                    episode: item.episode,
                    provider_id: provider.as_str().to_owned(),
                    position_sec: item.start_at_seconds,
                    anchor_ms: chrono::Utc::now().timestamp_millis() as f64,
                    is_playing: true,
                    reaction_emoji: None,
                    updated_by: prof.as_str().to_owned(),
                    sent_at_ms: chrono::Utc::now().timestamp_millis() as f64,
                };
                if let Ok(val) = serde_json::to_value(pkt) {
                    rt.send_broadcast("cinema_watch_sync", val);
                }
            }
        }
    }
}

pub fn mood_to_slug(raw: &str) -> &'static str {
    match raw.trim().to_ascii_lowercase().as_str() {
        "rindu" | "gemas-sayang" => "gemas-sayang",
        "tenang" | "serius" => "serius",
        "semangat" => "semangat",
        "lelah" | "mengantuk" => "mengantuk",
        "sedih" => "sedih",
        _ => "bahagia",
    }
}
