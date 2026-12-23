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
        body: String
    ) async throws -> CinemaCommentRow {
        struct InsertPayload: Encodable, Sendable {
            let profile, media_type, external_id, title, body: String
            let tmdb_id, mal_id, season, episode: Int?
            let poster_path, backdrop_path: String?
        }
        let client = try requireClient()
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
            backdrop_path: backdropPath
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
}
