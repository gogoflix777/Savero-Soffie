import Foundation
import Supabase

// MARK: - Supabase Cinema Watch Progress & Watch Together Sessions Extension

private struct CinemaWatchProgressUpsert: Encodable, Sendable {
    let profile, media_type, external_id, title, provider_id, updated_at: String
    let tmdb_id, mal_id: Int?
    let imdb_id, poster_path, anime_audio: String?
    let season, episode: Int
    let position_sec, duration_sec: Double
    let completed: Bool
}

private struct CinemaWatchSessionInsert: Encodable, Sendable {
    let id, host_profile, media_type, external_id, title, provider_id, status, updated_by, created_at, updated_at: String
    let tmdb_id, mal_id: Int?
    let imdb_id, poster_path, anime_audio: String?
    let season, episode: Int
    let position_sec: Double
    let is_playing, started_from_call: Bool
}

private struct CinemaWatchSessionPatch: Encodable, Sendable {
    let provider_id, anime_audio, status: String?
    let season, episode: Int?
    let position_sec: Double?
    let is_playing: Bool?
    let updated_by, updated_at: String

    enum CodingKeys: String, CodingKey {
        case provider_id, season, episode, anime_audio, position_sec, is_playing, status, updated_by, updated_at
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let provider_id { try c.encode(provider_id, forKey: .provider_id) }
        if let season { try c.encode(season, forKey: .season) }
        if let episode { try c.encode(episode, forKey: .episode) }
        if let anime_audio { try c.encode(anime_audio, forKey: .anime_audio) }
        if let position_sec { try c.encode(position_sec, forKey: .position_sec) }
        if let is_playing { try c.encode(is_playing, forKey: .is_playing) }
        if let status { try c.encode(status, forKey: .status) }
        try c.encode(updated_by, forKey: .updated_by)
        try c.encode(updated_at, forKey: .updated_at)
    }
}

extension SupabaseService {
    // MARK: - Continue Watching Progress

    func loadCinemaWatchProgress(profile: CoupleProfile? = nil, limit: Int = 40) async throws -> [CinemaWatchProgressRow] {
        let client = try requireClient()
        var query = client.from("cinema_watch_progress").select()
        if let profile { query = query.eq("profile", value: profile.rawValue) }
        return try await query.order("updated_at", ascending: false).limit(limit).execute().value
    }

    @discardableResult
    func upsertCinemaWatchProgress(_ progress: CinemaWatchProgressRow) async throws -> CinemaWatchProgressRow {
        let client = try requireClient()
        let payload = CinemaWatchProgressUpsert(
            profile: progress.profile, media_type: progress.mediaType, external_id: progress.externalId,
            title: progress.title, provider_id: progress.providerId, updated_at: ISO8601Cache.nowString(),
            tmdb_id: progress.tmdbId, mal_id: progress.malId, imdb_id: progress.imdbId,
            poster_path: progress.posterPath, anime_audio: progress.animeAudio,
            season: max(1, progress.season), episode: max(1, progress.episode),
            position_sec: max(0, progress.positionSec), duration_sec: max(0, progress.durationSec),
            completed: progress.completed
        )
        return try await client
            .from("cinema_watch_progress")
            .upsert(payload, onConflict: "profile,media_type,external_id")
            .select().single().execute().value
    }

    func deleteCinemaWatchProgress(profile: String, mediaType: String, externalId: String) async throws {
        let client = try requireClient()
        try await client
            .from("cinema_watch_progress").delete()
            .eq("profile", value: profile)
            .eq("media_type", value: mediaType)
            .eq("external_id", value: externalId)
            .execute()
    }

    // MARK: - Watch Together Sessions

    func createCinemaWatchSession(_ session: CinemaWatchSessionRow) async throws -> CinemaWatchSessionRow {
        let client = try requireClient()
        let nowIso = ISO8601Cache.nowString()
        let resolvedId = UUID(uuidString: session.id)?.uuidString.lowercased() ?? UUID().uuidString.lowercased()
        let payload = CinemaWatchSessionInsert(
            id: resolvedId, host_profile: session.hostProfile, media_type: session.mediaType,
            external_id: session.externalId, title: session.title, provider_id: session.providerId,
            status: session.status, updated_by: session.updatedBy,
            created_at: session.createdAt ?? nowIso, updated_at: nowIso,
            tmdb_id: session.tmdbId, mal_id: session.malId, imdb_id: session.imdbId,
            poster_path: session.posterPath, anime_audio: session.animeAudio,
            season: max(1, session.season), episode: max(1, session.episode),
            position_sec: max(0, session.positionSec),
            is_playing: session.isPlaying, started_from_call: session.startedFromCall
        )
        return try await client
            .from("cinema_watch_sessions").insert(payload)
            .select().single().execute().value
    }

    @discardableResult
    func updateCinemaWatchSession(
        id: String,
        providerId: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        animeAudio: String? = nil,
        positionSec: Double? = nil,
        isPlaying: Bool? = nil,
        status: String? = nil,
        updatedBy: String
    ) async throws -> CinemaWatchSessionRow {
        let client = try requireClient()
        let patch = CinemaWatchSessionPatch(
            provider_id: providerId, anime_audio: animeAudio, status: status,
            season: season.map { max(1, $0) }, episode: episode.map { max(1, $0) },
            position_sec: positionSec.map { max(0, $0) }, is_playing: isPlaying,
            updated_by: updatedBy, updated_at: ISO8601Cache.nowString()
        )
        return try await client
            .from("cinema_watch_sessions").update(patch)
            .eq("id", value: id)
            .select().single().execute().value
    }

    func fetchCinemaWatchSession(id: String) async throws -> CinemaWatchSessionRow? {
        let client = try requireClient()
        let rows: [CinemaWatchSessionRow] = try await client
            .from("cinema_watch_sessions").select()
            .eq("id", value: id).limit(1).execute().value
        return rows.first
    }

    func fetchLatestActiveWatchSession() async throws -> CinemaWatchSessionRow? {
        let client = try requireClient()
        let rows: [CinemaWatchSessionRow] = try await client
            .from("cinema_watch_sessions").select()
            .eq("status", value: "active")
            .order("updated_at", ascending: false).limit(1).execute().value
        return rows.first
    }

    // MARK: - Stable Catalog Deletion (Positive TMDB ID, Negative Fallback ID, and Legacy Payload ID)

    func deleteMediaCatalogByStableId(kind: String, id: String, tmdbId: Int?) async throws {
        let client = try requireClient()
        let targetTmdbId = tmdbId ?? CinemaStableHash.negativeTmdbFallbackId(for: id)
        try await client
            .from("shared_media_catalog").delete()
            .eq("kind", value: kind).eq("tmdb_id", value: targetTmdbId)
            .execute()
        let trimmedId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedId.isEmpty {
            try await client
                .from("shared_media_catalog").delete()
                .eq("kind", value: kind).eq("payload->>id", value: trimmedId)
                .execute()
        }
    }

    // MARK: - Cinema Comments CRUD (public.cinema_comments)

    func loadLatestCinemaComments(limit: Int = 24) async throws -> [CinemaCommentRow] {
        let client = try requireClient()
        return try await client
            .from("cinema_comments")
            .select()
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func loadCinemaComments(mediaType: String, externalId: String, limit: Int = 40) async throws -> [CinemaCommentRow] {
        let client = try requireClient()
        return try await client
            .from("cinema_comments")
            .select()
            .eq("media_type", value: mediaType)
            .eq("external_id", value: externalId)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func insertCinemaComment(
        profile: CoupleProfile,
        mediaType: CinemaMediaType,
        externalId: String,
        tmdbId: Int?,
        malId: Int?,
        title: String,
        posterPath: String?,
        backdropPath: String?,
        season: Int?,
        episode: Int?,
        body: String,
        videoTimeSec: Double? = nil,
        canonicalTimeSec: Double? = nil
    ) async throws -> CinemaCommentRow {
        struct InsertPayload: Encodable, Sendable {
            let profile, media_type, external_id, title, body: String
            let tmdb_id, mal_id, season, episode: Int?
            let poster_path, backdrop_path: String?
            let video_time_sec, canonical_time_sec: Double?
        }
        let client = try requireClient()
        let cleanVideoSec = videoTimeSec.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let cleanCanonSec = canonicalTimeSec.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let payload = InsertPayload(
            profile: profile.rawValue,
            media_type: mediaType.rawValue,
            external_id: externalId,
            title: title,
            body: body.trimmingCharacters(in: .whitespacesAndNewlines),
            tmdb_id: tmdbId,
            mal_id: malId,
            season: season,
            episode: episode,
            poster_path: posterPath,
            backdrop_path: backdropPath,
            video_time_sec: cleanVideoSec,
            canonical_time_sec: cleanCanonSec
        )
        return try await client
            .from("cinema_comments")
            .insert(payload)
            .select()
            .single()
            .execute()
            .value
    }

    func deleteCinemaComment(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("cinema_comments")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Timestamped Floating Chibi Danmaku (public.cinema_danmaku_messages)

    func loadCinemaDanmaku(
        mediaType: String,
        externalId: String,
        season: Int,
        episode: Int,
        limit: Int = 300
    ) async throws -> [CinemaDanmakuRow] {
        let client = try requireClient()
        return try await client
            .from("cinema_danmaku_messages")
            .select()
            .eq("media_type", value: mediaType)
            .eq("external_id", value: externalId)
            .eq("season", value: max(1, season))
            .eq("episode", value: max(1, episode))
            .order("video_time_sec", ascending: true)
            .limit(limit)
            .execute()
            .value
    }

    func insertCinemaDanmaku(
        profile: CoupleProfile,
        mediaType: CinemaMediaType,
        externalId: String,
        season: Int,
        episode: Int,
        videoTimeSec: Double,
        canonicalTimeSec: Double? = nil,
        replyToId: String? = nil,
        replyToProfile: String? = nil,
        replyPreview: String? = nil,
        body: String,
        mood: String
    ) async throws -> CinemaDanmakuRow {
        struct InsertDanmaku: Encodable, Sendable {
            let profile, media_type, external_id, body, mood: String
            let season, episode: Int
            let video_time_sec: Double
            let canonical_time_sec: Double?
            let reply_to_id, reply_to_profile, reply_preview: String?
        }
        let client = try requireClient()
        let cleanCanon = canonicalTimeSec.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let payload = InsertDanmaku(
            profile: profile.rawValue,
            media_type: mediaType.rawValue,
            external_id: externalId,
            body: body.trimmingCharacters(in: .whitespacesAndNewlines),
            mood: mood,
            season: max(1, season),
            episode: max(1, episode),
            video_time_sec: max(0, videoTimeSec),
            canonical_time_sec: cleanCanon,
            reply_to_id: replyToId,
            reply_to_profile: replyToProfile,
            reply_preview: replyPreview
        )
        return try await client
            .from("cinema_danmaku_messages")
            .insert(payload)
            .select()
            .single()
            .execute()
            .value
    }

    func setCinemaDanmakuPinned(id: String, isPinned: Bool) async throws {
        struct PinPatch: Encodable, Sendable { let is_pinned: Bool }
        let client = try requireClient()
        try await client
            .from("cinema_danmaku_messages")
            .update(PinPatch(is_pinned: isPinned))
            .eq("id", value: id)
            .execute()
    }

    func deleteCinemaDanmaku(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("cinema_danmaku_messages")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    func deleteMyCinemaDanmaku(
        profile: CoupleProfile,
        mediaType: String,
        externalId: String,
        season: Int,
        episode: Int
    ) async throws {
        let client = try requireClient()
        try await client
            .from("cinema_danmaku_messages")
            .delete()
            .eq("profile", value: profile.rawValue)
            .eq("media_type", value: mediaType)
            .eq("external_id", value: externalId)
            .eq("season", value: max(1, season))
            .eq("episode", value: max(1, episode))
            .execute()
    }

    // MARK: - Server-Synced Recently Added, Indonesia Theatrical & Shared Subtitle Sync

    func loadCinemaRecentlyAdded() async throws -> (movies: [CinemaRecentlyAddedRow], series: [CinemaRecentlyAddedRow]) {
        let client = try requireClient()
        let rows: [CinemaRecentlyAddedRow] = try await client
            .from("cinema_recently_added")
            .select("media_type,tmdb_id,title,overview,poster_path,backdrop_path,titled_backdrop_url,logo_url,release_year,vote_average,genre_ids,quality_label,latest_season,latest_episode")
            .order("time_added", ascending: false)
            .limit(48)
            .execute()
            .value
        let movies = rows.filter { $0.mediaType == "movie" }
        let series = rows.filter { $0.mediaType != "movie" }
        return (movies, series)
    }

    func loadCinemaTheatricalID() async throws -> [CinemaTheatricalEntry] {
        let client = try requireClient()
        return try await client
            .from("cinema_theatrical_id")
            .select()
            .order("synced_at", ascending: false)
            .limit(64)
            .execute()
            .value
    }

    func loadCinemaSubtitleSync(
        mediaType: String,
        externalId: String,
        season: Int,
        episode: Int,
        providerId: String
    ) async throws -> CinemaSubtitleSyncRecord? {
        let client = try requireClient()
        let rows: [CinemaSubtitleSyncRecord] = try await client
            .from("cinema_subtitle_sync")
            .select()
            .eq("media_type", value: mediaType)
            .eq("external_id", value: externalId)
            .eq("season", value: max(1, season))
            .eq("episode", value: max(1, episode))
            .eq("provider_id", value: providerId)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func upsertCinemaSubtitleSync(_ record: CinemaSubtitleSyncRecord) async throws {
        struct UpsertPayload: Encodable, Sendable {
            let media_type, external_id, provider_id, subtitle_mode, subtitle_source, subtitle_lang, subtitle_fingerprint, sync_origin, updated_by, updated_at: String
            let season, episode: Int
            let subtitle_track_id, subtitle_url, subtitle_label: String?
            let offset_sec, scale: Double
        }
        let client = try requireClient()
        let payload = UpsertPayload(
            media_type: record.mediaType,
            external_id: record.externalId,
            provider_id: record.providerId,
            subtitle_mode: record.subtitleMode,
            subtitle_source: record.subtitleSource,
            subtitle_lang: record.subtitleLang,
            subtitle_fingerprint: record.subtitleFingerprint,
            sync_origin: record.syncOrigin,
            updated_by: record.updatedBy,
            updated_at: ISO8601Cache.nowString(),
            season: max(1, record.season),
            episode: max(1, record.episode),
            subtitle_track_id: record.subtitleTrackId,
            subtitle_url: record.subtitleUrl,
            subtitle_label: record.subtitleLabel,
            offset_sec: max(-60.0, min(60.0, record.offsetSec)),
            scale: max(0.85, min(1.15, record.scale))
        )
        try await client
            .from("cinema_subtitle_sync")
            .upsert(payload, onConflict: "media_type,external_id,season,episode,provider_id")
            .execute()
    }

    // MARK: - Critic Reviews Cache (public.cinema_critic_cache)

    func loadCinemaCriticCache(mediaType: String, tmdbId: Int) async throws -> CinemaCriticReviews? {
        guard tmdbId > 0 else { return nil }
        let client = try requireClient()
        let rows: [CinemaCriticReviews] = try await client
            .from("cinema_critic_cache")
            .select()
            .eq("media_type", value: mediaType)
            .eq("tmdb_id", value: tmdbId)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func upsertCinemaCriticCache(_ data: CinemaCriticReviews) async throws {
        guard data.tmdbId > 0 else { return }
        struct CriticCacheUpsert: Encodable, Sendable {
            let media_type: String
            let tmdb_id: Int
            let imdb_id: String?
            let rotten_tomatoes_pct: Int?
            let rotten_tomatoes_audience_pct: Int?
            let metacritic_score: Int?
            let imdb_rating: Double?
            let wikipedia_url: String?
            let wikipedia_summary: String?
            let tmdb_reviews: [TmdbUserReview]
            let fetched_at: String
        }
        let client = try requireClient()
        let payload = CriticCacheUpsert(
            media_type: data.mediaType,
            tmdb_id: data.tmdbId,
            imdb_id: data.imdbId,
            rotten_tomatoes_pct: data.rottenTomatoesPct.map { min(100, max(0, $0)) },
            rotten_tomatoes_audience_pct: data.rottenTomatoesAudiencePct.map { min(100, max(0, $0)) },
            metacritic_score: data.metacriticScore.map { min(100, max(0, $0)) },
            imdb_rating: data.imdbRating.map { min(10.0, max(0.0, $0)) },
            wikipedia_url: data.wikipediaUrl,
            wikipedia_summary: data.wikipediaSummary,
            tmdb_reviews: data.tmdbReviews,
            fetched_at: ISO8601Cache.nowString()
        )
        try await client
            .from("cinema_critic_cache")
            .upsert(payload, onConflict: "media_type,tmdb_id")
            .execute()
    }

    // MARK: - Anime Filler Cache (public.cinema_anime_filler_cache)

    func loadCinemaAnimeFillerCache(tmdbId: Int) async throws -> CinemaAnimeFillerData? {
        guard tmdbId > 0 else { return nil }
        let client = try requireClient()
        let rows: [CinemaAnimeFillerData] = try await client
            .from("cinema_anime_filler_cache")
            .select()
            .eq("tmdb_id", value: tmdbId)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func upsertCinemaAnimeFillerCache(_ data: CinemaAnimeFillerData) async throws {
        guard data.tmdbId > 0 else { return }
        struct FillerCacheUpsert: Encodable, Sendable {
            let tmdb_id: Int
            let mal_ids: [Int]
            let source: String
            let episodes: [AnimeEpisodeFillerEntry]
            let canon_count: Int
            let filler_count: Int
            let mixed_count: Int
            let recap_count: Int
            let fetched_at: String
        }
        let client = try requireClient()
        let payload = FillerCacheUpsert(
            tmdb_id: data.tmdbId,
            mal_ids: data.malIds,
            source: data.source.isEmpty ? "jikan" : data.source,
            episodes: data.episodes,
            canon_count: data.canonCount,
            filler_count: data.fillerCount,
            mixed_count: data.mixedCount,
            recap_count: data.recapCount,
            fetched_at: ISO8601Cache.nowString()
        )
        try await client
            .from("cinema_anime_filler_cache")
            .upsert(payload, onConflict: "tmdb_id")
            .execute()
    }
}
