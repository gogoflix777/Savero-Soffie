import Foundation
import Supabase

enum ServiceError: LocalizedError {
    case notConfigured
    case unauthenticated
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase belum dikonfigurasi. Isi ios/Sources/SaveroSoffie/Config/LocalSecrets.swift."
        case .unauthenticated:
            return "Silakan masuk ke akun terlebih dahulu."
        case .invalidResponse:
            return "Respons dari Supabase tidak valid."
        }
    }
}

private struct CoupleProfileRow: Decodable, Sendable {
    let profileName: String
    enum CodingKeys: String, CodingKey {
        case profileName = "profile_name"
    }
}

private struct MeetingFillRow: Decodable, Sendable {
    let profile: String
    let progressDate: String
    let percentage: Double

    enum CodingKeys: String, CodingKey {
        case profile
        case progressDate = "progress_date"
        case percentage
    }
}

private struct SharedMediaRow: Decodable, Sendable {
    let kind: String
    let tmdbId: Int
    let payload: AnyJSON

    enum CodingKeys: String, CodingKey {
        case kind
        case tmdbId = "tmdb_id"
        case payload
    }
}

private struct MovieNightRow: Decodable, Sendable {
    let id: String
    let payload: MovieNightPlan?
}

private struct DailyCheckinUpsert: Encodable, Sendable {
    let user_id: String
    let profile: String
    let log_date: String
    let expression: String
    let rating: Int
    let diary_text: String?
    let photo_path: String?
    let thumb_path: String?
    let thumb_hash: String?
    let expires_at: String
}

private struct InstantReplyInsert: Encodable, Sendable {
    let checkin_id: String?
    let author_profile: String
    let target_profile: String
    let text: String
    let emoji: String?
    let expires_at: String
}

private struct MeetingUpsert: Encodable, Sendable {
    let user_id: String
    let profile: String
    let meeting_date: String
}

private struct PayloadUpsert<T: Encodable & Sendable>: Encodable, Sendable {
    let id: String
    let payload: T
    let updated_at: String
}

private struct ExistingPhotoRow: Decodable, Sendable {
    let photo_path: String?
    let thumb_path: String?
    let thumb_hash: String?
}

#if targetEnvironment(simulator)
/// Unsigned iOS Simulator builds (e.g. Appetize.io) cannot persist sessions in Keychain without
/// code-signing entitlements (`errSecMissingEntitlement` / -34018), causing `supabase-swift` to
/// fall back to the `anon` role right after `signIn`. Using `UserDefaults` strictly on Simulator
/// preserves the authenticated JWT session for RLS & RPCs with zero impact on physical iPhones.
private struct SimulatorAuthLocalStorage: AuthLocalStorage {
    private let keyPrefix = "ss.sim.auth."

    func store(key: String, value: Data) throws {
        UserDefaults.standard.set(value, forKey: keyPrefix + key)
    }

    func retrieve(key: String) throws -> Data? {
        UserDefaults.standard.data(forKey: keyPrefix + key)
    }

    func remove(key: String) throws {
        UserDefaults.standard.removeObject(forKey: keyPrefix + key)
    }
}
#endif

actor SupabaseService {
    static let shared = SupabaseService()

    let client: SupabaseClient?
    var signedURLCache: [String: (url: URL, expiresAt: Date)] = [:]

    private init() {
        if let url = AppConfig.supabaseURL, !AppConfig.supabaseAnonKey.isEmpty {
            #if targetEnvironment(simulator)
            self.client = SupabaseClient(
                supabaseURL: url,
                supabaseKey: AppConfig.supabaseAnonKey,
                options: SupabaseClientOptions(
                    auth: .init(
                        storage: SimulatorAuthLocalStorage(),
                        emitLocalSessionAsInitialSession: true
                    )
                )
            )
            #else
            self.client = SupabaseClient(
                supabaseURL: url,
                supabaseKey: AppConfig.supabaseAnonKey
            )
            #endif
        } else {
            self.client = nil
        }
    }

    func requireClient() throws -> SupabaseClient {
        guard let client else { throw ServiceError.notConfigured }
        return client
    }

    // MARK: - Auth

    func currentSession() async -> Session? {
        guard let client else { return nil }
        return try? await client.auth.session
    }

    func signIn(email: String, password: String) async throws -> Session {
        let client = try requireClient()
        return try await client.auth.signIn(email: email, password: password)
    }

    func signInWithGoogle() async throws -> Session {
        let client = try requireClient()
        return try await client.auth.signInWithOAuth(
            provider: .google,
            redirectTo: AppConfig.oauthRedirectURL
        )
    }

    func handleAuthCallbackURL(_ url: URL) async {
        guard let client else { return }
        _ = try? await client.auth.session(from: url)
    }

    func signOut() async {
        guard let client else { return }
        try? await client.auth.signOut()
        signedURLCache.removeAll()
    }

    // MARK: - Profile & Admin

    func getBoundProfile(userId: UUID) async throws -> CoupleProfile? {
        let client = try requireClient()
        let rows: [CoupleProfileRow] = try await client
            .from("couple_profiles")
            .select("profile_name")
            .eq("user_id", value: userId.uuidString.lowercased())
            .limit(1)
            .execute()
            .value
        guard let raw = rows.first?.profileName else { return nil }
        return CoupleProfile(rawValue: raw)
    }

    func getAppAdminStatus() async -> Bool {
        guard let client else { return false }
        let isAdmin: Bool? = try? await client
            .rpc("is_app_admin")
            .execute()
            .value
        return isAdmin ?? false
    }

    func claimProfile(_ profile: CoupleProfile) async throws -> CoupleProfile {
        let client = try requireClient()
        let claimed: String = try await client
            .rpc("claim_couple_profile", params: ["requested_profile": profile.rawValue])
            .execute()
            .value
        return CoupleProfile(rawValue: claimed) ?? profile
    }

    // MARK: - Daily Couple Data (Batch Signed URLs + In-Memory Cache)

    func loadCoupleDaily(limit: Int = 200) async throws -> (
        logs: [DailyCheckin],
        restores: [StreakRestore],
        meetings: [MeetingConfirmation]
    ) {
        let client = try requireClient()
        async let logsTask: [DailyCheckin] = client
            .from("daily_checkins")
            .select()
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
        async let restoresTask: [StreakRestore] = client
            .from("streak_restores")
            .select("missed_date,restored_by,restored_at")
            .order("restored_at", ascending: false)
            .limit(50)
            .execute()
            .value
        async let meetingsTask: [MeetingConfirmation] = client
            .from("meeting_confirmations")
            .select()
            .order("meeting_date", ascending: false)
            .limit(100)
            .execute()
            .value

        var logs = try await logsTask
        let restores = try await restoresTask
        let meetings = try await meetingsTask

        await signCheckinURLs(&logs)
        return (logs, restores, meetings)
    }

    /// Ultra-fast delta query for sub-second Realtime Instant updates (only latest rows, zero 300-row penalty!)
    func loadLatestDailyCheckins(limit: Int = 12) async throws -> [DailyCheckin] {
        let client = try requireClient()
        var logs: [DailyCheckin] = try await client
            .from("daily_checkins")
            .select()
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
        await signCheckinURLs(&logs)
        return logs
    }

    private func signCheckinURLs(_ logs: inout [DailyCheckin]) async {
        guard let client = try? requireClient() else { return }
        let now = Date()
        var pathsToSign: [String] = []
        var seenPaths = Set<String>()

        func enqueueIfNeeded(_ path: String?) {
            guard let path, !path.isEmpty else { return }
            if let cached = signedURLCache[path], cached.expiresAt > now { return }
            if seenPaths.insert(path).inserted {
                pathsToSign.append(path)
            }
        }

        for log in logs {
            enqueueIfNeeded(log.photoPath)
            enqueueIfNeeded(log.thumbPath)
        }

        let batchSize = 100
        for start in stride(from: 0, to: pathsToSign.count, by: batchSize) {
            let end = min(start + batchSize, pathsToSign.count)
            let batch = Array(pathsToSign[start..<end])
            if let results = try? await client.storage
                .from("daily-diary")
                .createSignedURLs(paths: batch, expiresIn: 3600)
            {
                let expiry = Date().addingTimeInterval(50 * 60)
                for result in results {
                    if case let .success(path, signedURL) = result {
                        signedURLCache[path] = (signedURL, expiry)
                    }
                }
            }
        }

        for idx in logs.indices {
            if let path = logs[idx].photoPath,
               let cached = signedURLCache[path],
               cached.expiresAt > now {
                logs[idx].photoURL = cached.url
            }
            if let tPath = logs[idx].thumbPath,
               let cached = signedURLCache[tPath],
               cached.expiresAt > now {
                logs[idx].thumbURL = cached.url
            }
        }
    }

    func loadDailyHeartProgress() async throws -> [DailyHeartProgress] {
        let client = try requireClient()
        return try await client
            .from("profile_daily_heart_progress")
            .select("profile,progress_date,percentage")
            .order("progress_date", ascending: false)
            .limit(365)
            .execute()
            .value
    }

    func loadMeetingFillProgress(today: String = JakartaDate.todayString()) async throws -> [CoupleProfile: Double] {
        let client = try requireClient()
        let rows: [MeetingFillRow] = try await client
            .from("meeting_fill_progress")
            .select("profile,progress_date,percentage")
            .eq("progress_date", value: today)
            .execute()
            .value
        var result: [CoupleProfile: Double] = [.savero: 0, .soffie: 0]
        for row in rows {
            if let profile = CoupleProfile(rawValue: row.profile) {
                result[profile] = max(0, min(100, row.percentage))
            }
        }
        return result
    }

    func saveMyHeartProgress(_ percentage: Double) async throws -> Double {
        let client = try requireClient()
        let clamped = max(0, min(100, percentage))
        let saved: Double = try await client
            .rpc("set_my_heart_progress", params: ["requested_percentage": clamped])
            .execute()
            .value
        return saved
    }

    func saveAdminHeartProgress(profile: CoupleProfile, percentage: Double) async throws -> Double {
        let client = try requireClient()
        let clamped = max(0, min(100, percentage))
        let params = AdminHeartRpcParams(requested_profile: profile.rawValue, requested_percentage: clamped)
        let saved: Double = try await client
            .rpc("admin_set_profile_heart_progress", params: params)
            .execute()
            .value
        return saved
    }

    func saveMyMeetingFillProgress(_ percentage: Double) async throws -> Double {
        let client = try requireClient()
        let clamped = max(0, min(100, percentage))
        let saved: Double = try await client
            .rpc("set_my_meeting_fill_progress", params: ["requested_percentage": clamped])
            .execute()
            .value
        return saved
    }

    func saveAdminMeetingFillProgress(profile: CoupleProfile, percentage: Double) async throws -> Double {
        let client = try requireClient()
        let clamped = max(0, min(100, percentage))
        let params = AdminHeartRpcParams(requested_profile: profile.rawValue, requested_percentage: clamped)
        let saved: Double = try await client
            .rpc("admin_set_meeting_fill_progress", params: params)
            .execute()
            .value
        return saved
    }

    func confirmMeeting(profile: CoupleProfile, useAdminRpc: Bool = false) async throws -> MeetingConfirmation {
        let client = try requireClient()
        if useAdminRpc {
            let entry: MeetingConfirmation = try await client
                .rpc("admin_confirm_meeting", params: ["requested_profile": profile.rawValue])
                .execute()
                .value
            return entry
        }
        let session = try await client.auth.session
        let payload = MeetingUpsert(
            user_id: session.user.id.uuidString.lowercased(),
            profile: profile.rawValue,
            meeting_date: JakartaDate.todayString()
        )
        let entry: MeetingConfirmation = try await client
            .from("meeting_confirmations")
            .upsert(payload, onConflict: "user_id,meeting_date")
            .select()
            .single()
            .execute()
            .value
        return entry
    }

    func cancelMeetingConfirmation(profile: CoupleProfile, useAdminRpc: Bool = false) async throws {
        let client = try requireClient()
        // CRITICAL: Always use SECURITY DEFINER RPCs (matching web coupleDaily.ts)
        // Raw .delete() on meeting_confirmations fails under RLS and left meeting_fill_progress stuck at 100%!
        if useAdminRpc {
            try await client
                .rpc("admin_cancel_meeting_confirmation", params: ["requested_profile": profile.rawValue])
                .execute()
            _ = try? await saveAdminMeetingFillProgress(profile: profile, percentage: 0)
        } else {
            try await client
                .rpc("cancel_my_meeting_confirmation")
                .execute()
            _ = try? await saveMyMeetingFillProgress(0)
        }
    }

    func restoreStreak() async throws {
        let client = try requireClient()
        try await client.rpc("restore_couple_streak").execute()
    }

    func saveDailyCheckin(
        profile: CoupleProfile,
        expression: MoodExpression,
        rating: Int,
        diaryText: String,
        jpegPhotoData: Data?,
        preparedBundle: PreparedPhotoBundle? = nil
    ) async throws -> DailyCheckin {
        let client = try requireClient()
        let session = try await client.auth.session
        let userId = session.user.id.uuidString.lowercased()
        let today = JakartaDate.todayString()

        var photoPath: String? = nil
        var thumbPath: String? = nil
        var thumbHash: String? = nil
        var uploadedFullBytes: Data?
        var uploadedThumbBytes: Data?

        let resolvedBundle: PreparedPhotoBundle?
        if let preparedBundle {
            resolvedBundle = preparedBundle
        } else if let raw = jpegPhotoData {
            resolvedBundle = await Task.detached(priority: .userInitiated) {
                MediaCompressionEngine.preparePhoto(from: raw, profile: .standard)
            }.value
        } else {
            resolvedBundle = nil
        }

        if let bundle = resolvedBundle {
            let baseId = UUID().uuidString.lowercased()
            let newFullPath = "\(userId)/\(today)/\(baseId).jpg"
            let newThumbPath = "\(userId)/\(today)/\(baseId)_thumb.jpg"

            let opts = FileOptions(cacheControl: "31536000", contentType: "image/jpeg", upsert: false)
            async let fullUpload = client.storage.from("daily-diary").upload(newFullPath, data: bundle.fullJPEG, options: opts)
            async let thumbUpload = client.storage.from("daily-diary").upload(newThumbPath, data: bundle.thumbJPEG, options: opts)

            _ = try await fullUpload
            _ = try? await thumbUpload
            photoPath = newFullPath
            thumbPath = newThumbPath
            thumbHash = bundle.thumbHash
            uploadedFullBytes = bundle.fullJPEG
            uploadedThumbBytes = bundle.thumbJPEG
        } else if let jpegPhotoData {
            let newPath = "\(userId)/\(today)/\(UUID().uuidString.lowercased()).jpg"
            _ = try await client.storage
                .from("daily-diary")
                .upload(
                    newPath,
                    data: jpegPhotoData,
                    options: FileOptions(cacheControl: "31536000", contentType: "image/jpeg", upsert: false)
                )
            photoPath = newPath
            uploadedFullBytes = jpegPhotoData
        }

        let expiresAt = ISO8601Cache.string(
            from: Date().addingTimeInterval(100 * 365 * 24 * 60 * 60)
        )
        let trimmed = diaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let insertRow = DailyCheckinUpsert(
            user_id: userId,
            profile: profile.rawValue,
            log_date: today,
            expression: expression.rawValue,
            rating: max(1, min(5, rating)),
            diary_text: trimmed.isEmpty ? nil : trimmed,
            photo_path: photoPath,
            thumb_path: thumbPath,
            thumb_hash: thumbHash,
            expires_at: expiresAt
        )

        var saved: DailyCheckin = try await client
            .from("daily_checkins")
            .insert(insertRow)
            .select()
            .single()
            .execute()
            .value

        var toSign: [String] = []
        if let p = saved.photoPath, !p.isEmpty { toSign.append(p) }
        if let t = saved.thumbPath, !t.isEmpty { toSign.append(t) }
        if !toSign.isEmpty,
           let results = try? await client.storage.from("daily-diary").createSignedURLs(paths: toSign, expiresIn: 3600) {
            let expiry = Date().addingTimeInterval(50 * 60)
            for res in results {
                if case let .success(path, signed) = res {
                    signedURLCache[path] = (signed, expiry)
                    if path == saved.photoPath { saved.photoURL = signed }
                    if path == saved.thumbPath { saved.thumbURL = signed }
                }
            }
        }

        if let fullBytes = uploadedFullBytes {
            RemoteImageCache.shared.warmCache(
                fullData: fullBytes,
                fullURL: saved.photoURL,
                thumbData: uploadedThumbBytes,
                thumbURL: saved.thumbURL
            )
        }
        return saved
    }

    // MARK: - Instant Replies

    func loadInstantReplies() async throws -> [InstantReply] {
        let client = try requireClient()
        let nowIso = ISO8601Cache.nowString()
        return try await client
            .from("daily_checkin_replies")
            .select("id,checkin_id,author_profile,target_profile,text,emoji,created_at,expires_at")
            .gt("expires_at", value: nowIso)
            .order("created_at", ascending: false)
            .limit(60)
            .execute()
            .value
    }

    func saveInstantReply(
        checkinId: String?,
        author: CoupleProfile,
        target: CoupleProfile,
        text: String,
        emoji: String? = nil
    ) async throws -> InstantReply {
        let client = try requireClient()
        let expIso = ISO8601Cache.string(from: Date().addingTimeInterval(24 * 3600))
        let insert = InstantReplyInsert(
            checkin_id: checkinId,
            author_profile: author.rawValue,
            target_profile: target.rawValue,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            emoji: emoji,
            expires_at: expIso
        )
        return try await client
            .from("daily_checkin_replies")
            .insert(insert)
            .select("id,checkin_id,author_profile,target_profile,text,emoji,created_at,expires_at")
            .single()
            .execute()
            .value
    }

    func deleteInstantReply(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("daily_checkin_replies")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Memory Pins

    func loadMemoryPins() async throws -> [MemoryPin] {
        let client = try requireClient()
        let rows: [PayloadRow<MemoryPin>] = try await client
            .from("memory_pins")
            .select("id,payload")
            .order("created_at", ascending: false)
            .execute()
            .value
        return rows.map(\.payload)
    }

    func saveMemoryPin(_ pin: MemoryPin) async throws {
        let client = try requireClient()
        let row = PayloadUpsert(
            id: pin.id,
            payload: pin,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("memory_pins")
            .upsert(row, onConflict: "id")
            .execute()
    }

    func deleteMemoryPin(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("memory_pins")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Wishlist Places

    func loadWishlistPlaces() async throws -> [WishlistPlace] {
        let client = try requireClient()
        let rows: [PayloadRow<WishlistPlace>] = try await client
            .from("wishlist_places")
            .select("id,payload")
            .order("created_at", ascending: false)
            .execute()
            .value
        return rows.map(\.payload)
    }

    func saveWishlistPlace(_ place: WishlistPlace) async throws {
        let client = try requireClient()
        let row = PayloadUpsert(
            id: place.id,
            payload: place,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("wishlist_places")
            .upsert(row, onConflict: "id")
            .execute()
    }

    func deleteWishlistPlace(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("wishlist_places")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Cycle & Intimate Records

    func loadCycleRecords() async throws -> [CycleRecord] {
        let client = try requireClient()
        let rows: [PayloadRow<CycleRecord>] = try await client
            .from("cycle_records")
            .select("id,payload")
            .order("created_at", ascending: false)
            .execute()
            .value
        return rows.map(\.payload)
    }

    func saveCycleRecord(_ record: CycleRecord) async throws {
        let client = try requireClient()
        let row = PayloadUpsert(
            id: record.id,
            payload: record,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("cycle_records")
            .upsert(row, onConflict: "id")
            .execute()
    }

    func deleteCycleRecord(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("cycle_records")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    func loadCycleDailyLogs() async throws -> [CycleDailyLog] {
        let client = try requireClient()
        return try await client
            .from("cycle_daily_logs")
            .select("log_date,bleeding,cervical_mucus,lh_test,bbt_celsius,symptoms,notes,source,updated_at")
            .order("log_date", ascending: false)
            .limit(240)
            .execute()
            .value
    }

    func upsertCycleDailyLog(_ log: CycleDailyLog) async throws -> CycleDailyLog {
        let client = try requireClient()
        return try await client
            .from("cycle_daily_logs")
            .upsert(log, onConflict: "log_date")
            .select("log_date,bleeding,cervical_mucus,lh_test,bbt_celsius,symptoms,notes,source,updated_at")
            .single()
            .execute()
            .value
    }

    func deleteCycleDailyLog(logDate: String) async throws {
        let client = try requireClient()
        try await client
            .from("cycle_daily_logs")
            .delete()
            .eq("log_date", value: logDate)
            .execute()
    }

    func loadIntimateLogs() async throws -> [IntimateLog] {
        let client = try requireClient()
        let rows: [PayloadRow<IntimateLog>] = try await client
            .from("intimate_logs")
            .select("id,payload")
            .order("created_at", ascending: false)
            .execute()
            .value
        return rows.map(\.payload)
    }

    func saveIntimateLog(_ log: IntimateLog) async throws {
        let client = try requireClient()
        let row = PayloadUpsert(
            id: log.id,
            payload: log,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("intimate_logs")
            .upsert(row, onConflict: "id")
            .execute()
    }

    func deleteIntimateLog(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("intimate_logs")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    func wipeCycleAndIntimateRecords() async throws {
        let client = try requireClient()
        try await client.from("cycle_records").delete().neq("id", value: "").execute()
        try await client.from("cycle_daily_logs").delete().neq("log_date", value: "").execute()
        try await client.from("intimate_logs").delete().neq("id", value: "").execute()
    }

    func deleteDailyCheckin(id: String, photoPath: String? = nil, thumbPath: String? = nil) async throws {
        let client = try requireClient()
        try await client
            .from("daily_checkins")
            .delete()
            .eq("id", value: id)
            .execute()
        let paths = [photoPath, thumbPath].compactMap { $0 }.filter { !$0.isEmpty }
        if !paths.isEmpty {
            _ = try? await client.storage.from("daily-diary").remove(paths: paths)
            for p in paths { signedURLCache.removeValue(forKey: p) }
        }
    }

    // MARK: - Movies, Series & Movie Night

    func loadSharedMediaCatalog() async throws -> (movies: [MovieItem], series: [TvSeriesItem], actors: [ActorItem], savedAnime: [SavedAnimeItem]) {
        let client = try requireClient()
        let rows: [SharedMediaRow] = try await client
            .from("shared_media_catalog")
            .select("kind,tmdb_id,payload")
            .order("created_at", ascending: false)
            .execute()
            .value

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        var movies: [MovieItem] = []
        var series: [TvSeriesItem] = []
        var actors: [ActorItem] = []
        var savedAnime: [SavedAnimeItem] = []

        for row in rows {
            guard let data = try? encoder.encode(row.payload) else { continue }
            if row.kind == "movie", let item = try? decoder.decode(MovieItem.self, from: data) {
                movies.append(item)
            } else if row.kind == "tv", let item = try? decoder.decode(TvSeriesItem.self, from: data) {
                series.append(item)
            } else if row.kind == "person", let item = try? decoder.decode(ActorItem.self, from: data) {
                actors.append(item)
            } else if row.kind == "anime", let item = try? decoder.decode(SavedAnimeItem.self, from: data) {
                savedAnime.append(item)
            }
        }
        return (movies, series, actors, savedAnime)
    }

    func saveAnimeItem(_ anime: SavedAnimeItem) async throws {
        let client = try requireClient()
        var normalized = anime
        normalized.tmdbId = anime.malId
        let row = SharedMediaUpsert(
            kind: "anime",
            tmdb_id: anime.malId,
            payload: normalized,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("shared_media_catalog")
            .upsert(row, onConflict: "kind,tmdb_id")
            .execute()
    }

    func saveMovieItem(_ movie: MovieItem) async throws {
        let client = try requireClient()
        let row = SharedMediaUpsert(
            kind: "movie",
            tmdb_id: movie.tmdbId ?? CinemaStableHash.negativeTmdbFallbackId(for: movie.id),
            payload: movie,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("shared_media_catalog")
            .upsert(row, onConflict: "kind,tmdb_id")
            .execute()
    }

    func saveTvSeriesItem(_ series: TvSeriesItem) async throws {
        let client = try requireClient()
        let row = SharedMediaUpsert(
            kind: "tv",
            tmdb_id: series.tmdbId ?? CinemaStableHash.negativeTmdbFallbackId(for: series.id),
            payload: series,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("shared_media_catalog")
            .upsert(row, onConflict: "kind,tmdb_id")
            .execute()
    }

    func saveActorItem(_ actor: ActorItem) async throws {
        let client = try requireClient()
        let row = SharedMediaUpsert(
            kind: "person",
            tmdb_id: actor.tmdbId ?? CinemaStableHash.negativeTmdbFallbackId(for: actor.id),
            payload: actor,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("shared_media_catalog")
            .upsert(row, onConflict: "kind,tmdb_id")
            .execute()
    }

    func deleteSharedMedia(kind: String, tmdbId: Int) async throws {
        let client = try requireClient()
        try await client
            .from("shared_media_catalog")
            .delete()
            .eq("kind", value: kind)
            .eq("tmdb_id", value: tmdbId)
            .execute()
    }

    func loadMovieNightPlan() async throws -> MovieNightPlan? {
        let client = try requireClient()
        let rows: [MovieNightRow] = try await client
            .from("movie_night_plans")
            .select("id,payload")
            .eq("status", value: "confirmed")
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
            .value
        return rows.first?.payload
    }

    func saveMovieNightPlan(_ plan: MovieNightPlan) async throws {
        let client = try requireClient()
        let row = MovieNightUpsert(
            id: plan.id,
            status: plan.status,
            payload: plan,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("movie_night_plans")
            .upsert(row, onConflict: "id")
            .execute()
    }

    // MARK: - Favorite Singers

    func loadFavoriteSingers() async throws -> [FavoriteSingerItem] {
        let client = try requireClient()
        return try await client
            .from("favorite_singers")
            .select("id,profile,name,description,photo_url,created_at")
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    func saveFavoriteSinger(_ singer: FavoriteSingerItem) async throws {
        let client = try requireClient()
        let row = FavoriteSingerInsert(
            id: singer.id,
            profile: singer.profile,
            name: singer.name,
            description: singer.description,
            photo_url: singer.photoUrl
        )
        try await client
            .from("favorite_singers")
            .upsert(row, onConflict: "id")
            .execute()
    }

    func deleteFavoriteSinger(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("favorite_singers")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}

private struct AdminHeartRpcParams: Encodable, Sendable {
    let requested_profile: String
    let requested_percentage: Double
}

private struct SharedMediaUpsert<T: Encodable & Sendable>: Encodable, Sendable {
    let kind: String
    let tmdb_id: Int
    let payload: T
    let updated_at: String
}

private struct MovieNightUpsert: Encodable, Sendable {
    let id: String
    let status: String
    let payload: MovieNightPlan
    let updated_at: String
}

private struct FavoriteSingerInsert: Encodable, Sendable {
    let id: String
    let profile: String
    let name: String
    let description: String?
    let photo_url: String?
}
