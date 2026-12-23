import Foundation

// MARK: - 5-Tab iOS Shell Navigation (Pesan · Peta · Kita [Center] · Hiburan · Agenda)

enum MainTab: String, Hashable, CaseIterable, Identifiable, Sendable {
    case pesan
    case peta
    case kita
    case hiburan
    case agenda

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pesan: return AppStrings.tabMessages
        case .peta: return AppStrings.tabMap
        case .hiburan: return AppStrings.t("Hiburan", en: "Entertainment")
        case .kita: return AppStrings.tabUs
        case .agenda: return AppStrings.tabAgenda
        }
    }

    var systemImage: String { activeSystemImage }

    var activeSystemImage: String {
        switch self {
        case .pesan: return "message.fill"
        case .peta: return "map.fill"
        case .hiburan: return "play.square.stack.fill"
        case .kita: return "heart.fill"
        case .agenda: return "calendar"
        }
    }

    var inactiveSystemImage: String {
        switch self {
        case .pesan: return "message"
        case .peta: return "map"
        case .hiburan: return "play.square.stack"
        case .kita: return "heart"
        case .agenda: return "calendar"
        }
    }
}

enum HiburanSubTab: Int, CaseIterable, Identifiable, Sendable {
    case musik = 0
    case sinema = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .musik: return AppStrings.t("Musik", en: "Music")
        case .sinema: return AppStrings.cinema
        }
    }
}

enum AgendaSubTab: Int, CaseIterable, Identifiable, Sendable {
    case jadwal = 0
    case siklus = 1
    case wishlist = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .jadwal: return AppStrings.t("Jadwal", en: "Schedule")
        case .siklus: return AppStrings.t("Siklus", en: "Cycle")
        case .wishlist: return AppStrings.wishlist
        }
    }
}

// MARK: - Chat Threads, Messages, Ephemeral GIPHY & Photos (0-KB Supabase)

enum ChatThreadKind: String, Hashable, Identifiable, Sendable {
    case partner
    case mimo

    var id: String { rawValue }

    func dbThreadId(for activeProfile: CoupleProfile) -> String {
        switch self {
        case .partner: return "couple"
        case .mimo: return activeProfile == .savero ? "mimo_savero" : "mimo_soffie"
        }
    }
}

struct CinemaTheaterShowtime: Codable, Hashable, Sendable, Identifiable {
    var theater: String
    var times: [String]
    var price: String?

    var id: String { theater }
}

struct CinemaCardMovie: Codable, Hashable, Sendable, Identifiable {
    var title: String
    var posterUrl: String?
    var tixUrl: String?
    var ageRating: String?
    var genreDuration: String?
    var price: String?
    var details: String
    var inWatchlist: Bool
    var showtimes: [CinemaTheaterShowtime]

    var id: String { "\(title.lowercased())|\(tixUrl ?? "")" }

    var resolvedTixWebURL: URL? {
        Self.normalizeSemarangTixURL(raw: tixUrl)
    }

    static func normalizeSemarangTixURL(raw: String?) -> URL? {
        let baseString: String
        if let raw, !raw.isEmpty {
            baseString = raw
        } else {
            baseString = "https://app.tix.id/home"
        }
        guard var comps = URLComponents(string: baseString) else {
            return URL(string: "https://app.tix.id/home?city_id=973818514206887936")
        }
        if (comps.host ?? "").lowercased() == "app.tix.id" {
            // Keep movie date fresh to today's WIB date so older chat cards never land on yesterday's expired date
            let today = JakartaDate.todayString()
            if comps.path.hasPrefix("/movies/"),
               let lastSlash = comps.path.lastIndex(of: "/") {
                let tail = String(comps.path[comps.path.index(after: lastSlash)...])
                if tail.count == 10, tail.filter({ $0 == "-" }).count == 2, tail < today {
                    comps.path = String(comps.path[...lastSlash]) + today
                }
            }
            var items = comps.queryItems ?? []
            items.removeAll { $0.name.lowercased() == "city_id" }
            items.append(URLQueryItem(name: "city_id", value: "973818514206887936"))
            comps.queryItems = items
        }
        return comps.url ?? URL(string: "https://app.tix.id/home?city_id=973818514206887936")
    }
}

enum CinemaTitleMatcher {
    static func normalize(_ raw: String) -> String {
        let lower = raw.lowercased()
        let cleaned = lower.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(cleaned)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    static func findMatch(title: String, in movies: [MovieItem]) -> MovieItem? {
        let norm = normalize(title)
        guard norm.count >= 2 else { return nil }
        if let exact = movies.first(where: { normalize($0.title) == norm }) {
            return exact
        }
        if norm.count >= 5 {
            if let sub = movies.first(where: {
                let candidate = normalize($0.title)
                return candidate.count >= 5 && (candidate.contains(norm) || norm.contains(candidate))
            }) {
                return sub
            }
        }
        return nil
    }
}

struct ChatRichCard: Codable, Hashable, Sendable {
    var kind: String // "route", "wishlist", "reminder", "shift", "cinema", "confirm"
    var kickerLeft: String
    var kickerRight: String?
    var title: String
    var subtitle: String
    var actionLabel: String?
    var actionTarget: String? // "peta", "wishlist", "agenda", "tixid_app", "tixid", "agoda"
    var actionURL: String?
    var cinemaMovies: [CinemaCardMovie]? = nil
}

struct ChatEventPayload: Codable, Hashable, Sendable {
    var title: String
    var description: String?
    var startsAt: String // ISO8601
    var endsAt: String?
    var location: String?
    var reminderMinutes: Int?
    var rsvp: [String: String] // ["Savero": "going" | "declined", "Soffie": ...]
}

struct ChatPollOption: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var text: String
}

struct ChatPollPayload: Codable, Hashable, Sendable {
    var question: String
    var options: [ChatPollOption]
    var allowMultiple: Bool
    var votes: [String: [String]]

    func voters(for optionId: String) -> [String] {
        votes[optionId] ?? []
    }

    var totalVoteCount: Int {
        votes.values.reduce(0) { $0 + $1.count }
    }

    var uniqueVoterCount: Int {
        Set(votes.values.flatMap { $0 }).count
    }
}

struct ChatMessageRecord: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let threadId: String
    let senderRole: String // "Savero", "Soffie", "Mimo"
    var body: String
    let thoughtSummary: String?
    var cardJson: ChatRichCard?
    let createdAt: String

    // Rich WhatsApp × iMessage Metadata
    var messageKind: String?
    var deliveredAt: String?
    var readAt: String?
    var replyToId: String?
    var replyPreviewSender: String?
    var replyPreviewBody: String?
    var reactions: [String: String]?
    var isPinned: Bool?
    var pinnedAt: String?
    var starredBy: [String]?
    var deletedFor: [String]?
    var deletedForEveryone: Bool?
    var attachmentPath: String?
    var attachmentName: String?
    var attachmentMime: String?
    var attachmentSize: Int?
    var attachmentDuration: Double?
    var attachmentURL: URL?
    var eventJson: ChatEventPayload?
    var pollJson: ChatPollPayload?
    var expiresAt: String?
    var savedGalleryId: String?
    var thumbPath: String? = nil
    var thumbHash: String? = nil
    var thumbURL: URL? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case threadId = "thread_id"
        case senderRole = "sender_role"
        case body
        case thoughtSummary = "thought_summary"
        case cardJson = "card_json"
        case createdAt = "created_at"
        case messageKind = "message_kind"
        case deliveredAt = "delivered_at"
        case readAt = "read_at"
        case replyToId = "reply_to_id"
        case replyPreviewSender = "reply_preview_sender"
        case replyPreviewBody = "reply_preview_body"
        case reactions
        case isPinned = "is_pinned"
        case pinnedAt = "pinned_at"
        case starredBy = "starred_by"
        case deletedFor = "deleted_for"
        case deletedForEveryone = "deleted_for_everyone"
        case attachmentPath = "attachment_path"
        case attachmentName = "attachment_name"
        case attachmentMime = "attachment_mime"
        case attachmentSize = "attachment_size"
        case attachmentDuration = "attachment_duration"
        case eventJson = "event_json"
        case pollJson = "poll_json"
        case expiresAt = "expires_at"
        case savedGalleryId = "saved_gallery_id"
        case thumbPath = "thumb_path"
        case thumbHash = "thumb_hash"
    }

    var effectiveKind: String { messageKind ?? "text" }
    var isDeletedForEveryone: Bool { deletedForEveryone ?? false }
    var isCurrentlyPinned: Bool { isPinned ?? false }
    var isSavedToGallery: Bool { !(savedGalleryId ?? "").isEmpty }

    func isHidden(for profile: CoupleProfile) -> Bool {
        (deletedFor ?? []).contains(profile.rawValue)
    }

    func isStarred(by profile: CoupleProfile) -> Bool {
        (starredBy ?? []).contains(profile.rawValue)
    }

    var createdDate: Date { Self.parseISO(createdAt) ?? Date() }
    var deliveredDate: Date? { deliveredAt.flatMap(Self.parseISO) }
    var readDate: Date? { readAt.flatMap(Self.parseISO) }

    var previewSnippet: String {
        if isDeletedForEveryone { return AppStrings.t("Pesan ini telah dihapus", en: "This message was deleted") }
        switch effectiveKind {
        case "voice":
            let sec = Int(round(attachmentDuration ?? 0))
            return "\(AppStrings.t("Pesan suara", en: "Voice message")) (\(String(format: "%d:%02d", sec / 60, sec % 60)))"
        case "document":
            return attachmentName ?? AppStrings.t("Dokumen", en: "Document")
        case "event":
            return eventJson?.title ?? AppStrings.t("Acara", en: "Event")
        case "poll":
            return pollJson?.question ?? AppStrings.t("Polling", en: "Poll")
        case "video":
            return AppStrings.t("Video", en: "Video")
        case "video_note":
            return AppStrings.t("Pesan video", en: "Video message")
        case "photo":
            return body.isEmpty ? AppStrings.t("Foto", en: "Photo") : "\(AppStrings.t("Foto", en: "Photo")): \(body)"
        case "sticker":
            return AppStrings.t("Stiker", en: "Sticker")
        default:
            return body
        }
    }

    private static let isoLock = NSLock()
    private nonisolated(unsafe) static var isoCache: [String: Date] = [:]

    static func parseISO(_ raw: String) -> Date? {
        isoLock.lock()
        defer { isoLock.unlock() }
        if let hit = isoCache[raw] { return hit }
        guard let parsed = ISO8601Cache.date(from: raw) else { return nil }
        if isoCache.count > 1024 { isoCache.removeAll(keepingCapacity: true) }
        isoCache[raw] = parsed
        return parsed
    }
}

struct SharedLinkItem: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let host: String
    let messageBody: String
    let senderRole: String
    let createdAt: Date
}

enum EphemeralAttachmentKind: String, Codable, Sendable {
    case giphy
    case localPhoto
}

/// Sent over Realtime Broadcast ONLY — 0 bytes persisted in Supabase DB or Storage!
/// GIPHY is tagged `ignoreByAI = true` so Mimo completely ignores it.
struct EphemeralChatItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let threadId: String
    let senderRole: String
    let kind: EphemeralAttachmentKind
    let giphyUrl: String?
    let giphyTitle: String?
    let photoBase64: String?
    let caption: String?
    let ignoreByAI: Bool
    var savedToGallery: Bool
    let createdAt: String

    var createdDate: Date {
        ChatMessageRecord.parseISO(createdAt) ?? Date()
    }
}

enum ChatTimelineEntry: Identifiable, Hashable, Sendable {
    case persisted(ChatMessageRecord)
    case ephemeral(EphemeralChatItem)

    var id: String {
        switch self {
        case .persisted(let m): return "p-\(m.id)"
        case .ephemeral(let e): return "e-\(e.id)"
        }
    }

    var senderRole: String {
        switch self {
        case .persisted(let m): return m.senderRole
        case .ephemeral(let e): return e.senderRole
        }
    }

    var createdDate: Date {
        switch self {
        case .persisted(let m): return m.createdDate
        case .ephemeral(let e): return e.createdDate
        }
    }
}

struct GiphyStickerItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let url: String
    let previewUrl: String
    let width: Int
    let height: Int
}

// MARK: - Partner Nickname, Find My Live, Known Places

struct PartnerNicknameRow: Codable, Sendable {
    let ownerProfile: String
    let partnerDisplayName: String
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case ownerProfile = "owner_profile"
        case partnerDisplayName = "partner_display_name"
        case updatedAt = "updated_at"
    }
}

struct LiveLocationRecord: Codable, Identifiable, Sendable {
    let profile: String
    var lat: Double
    var lng: Double
    var course: Double
    var speedMps: Double
    var batteryPct: Int
    var isCharging: Bool
    var isMovingVehicle: Bool
    var ghostMode: Bool
    var areaLabel: String?
    var destinationLabel: String?
    var destinationLat: Double?
    var destinationLng: Double?
    var etaMinutes: Int?
    var horizontalAccuracy: Double?
    var togetherSince: String?
    var updatedAt: String

    var id: String { profile }

    var hasActiveDestination: Bool {
        guard let lat = destinationLat, let lng = destinationLng,
              let lbl = destinationLabel, !lbl.isEmpty else { return false }
        return lat.isFinite && lng.isFinite
    }

    enum CodingKeys: String, CodingKey {
        case profile
        case lat
        case lng
        case course
        case speedMps = "speed_mps"
        case batteryPct = "battery_pct"
        case isCharging = "is_charging"
        case isMovingVehicle = "is_moving_vehicle"
        case ghostMode = "ghost_mode"
        case areaLabel = "area_label"
        case destinationLabel = "destination_label"
        case destinationLat = "destination_lat"
        case destinationLng = "destination_lng"
        case etaMinutes = "eta_minutes"
        case horizontalAccuracy = "horizontal_accuracy"
        case togetherSince = "together_since"
        case updatedAt = "updated_at"
    }

    /// Explicitly encodes nullable destination/together fields as JSON `null` so Supabase UPSERT clears OTW cleanly!
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(profile, forKey: .profile)
        try c.encode(lat, forKey: .lat)
        try c.encode(lng, forKey: .lng)
        try c.encode(course, forKey: .course)
        try c.encode(speedMps, forKey: .speedMps)
        try c.encode(batteryPct, forKey: .batteryPct)
        try c.encode(isCharging, forKey: .isCharging)
        try c.encode(isMovingVehicle, forKey: .isMovingVehicle)
        try c.encode(ghostMode, forKey: .ghostMode)
        try c.encode(areaLabel, forKey: .areaLabel)
        try c.encode(destinationLabel, forKey: .destinationLabel)
        try c.encode(destinationLat, forKey: .destinationLat)
        try c.encode(destinationLng, forKey: .destinationLng)
        try c.encode(etaMinutes, forKey: .etaMinutes)
        try c.encode(horizontalAccuracy, forKey: .horizontalAccuracy)
        try c.encode(togetherSince, forKey: .togetherSince)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

struct KnownPlace: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var ownerScope: String // "Savero", "Soffie", "Berdua"
    var label: String
    var aliases: [String]
    var lat: Double
    var lng: Double
    var radiusM: Int
    var iconName: String?
    var category: String?
    var createdAt: String?

    var resolvedIconName: String {
        if let iconName, !iconName.isEmpty { return iconName }
        let l = label.lowercased()
        if l.contains("rumah") { return "house.fill" }
        if l.contains("kos") { return "bed.double.fill" }
        if l.contains("gym") { return "dumbbell.fill" }
        if l.contains("kampus") || l.contains("undip") || l.contains("unnes") { return "graduationcap.fill" }
        if l.contains("rs") || l.contains("sakit") { return "cross.case.fill" }
        if l.contains("kafe") || l.contains("kopi") || l.contains("kov") { return "cup.and.saucer.fill" }
        return "mappin.circle.fill"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case ownerScope = "owner_scope"
        case label
        case aliases
        case lat
        case lng
        case radiusM = "radius_m"
        case iconName = "icon_name"
        case category
        case createdAt = "created_at"
    }
}

struct LocationWatchAlert: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let watcherProfile: String
    let targetProfile: String
    let eventType: String // "leave_current" | "arrive_place"
    let placeLabel: String
    let lat: Double
    let lng: Double
    let radiusM: Int
    var isActive: Bool
    var triggeredAt: String?
    let createdAt: String?

    var isDeparture: Bool { eventType == "leave_current" }

    enum CodingKeys: String, CodingKey {
        case id
        case watcherProfile = "watcher_profile"
        case targetProfile = "target_profile"
        case eventType = "event_type"
        case placeLabel = "place_label"
        case lat
        case lng
        case radiusM = "radius_m"
        case isActive = "is_active"
        case triggeredAt = "triggered_at"
        case createdAt = "created_at"
    }
}

struct VisitedFogCell: Codable, Identifiable, Hashable, Sendable {
    let cellKey: String
    let lat: Double
    let lng: Double
    var visitCount: Int
    var visitedTogether: Bool
    var visitedBy: String
    var areaName: String?
    var firstVisitedAt: String?
    var lastVisitedAt: String?

    var id: String { cellKey }

    enum CodingKeys: String, CodingKey {
        case cellKey = "cell_key"
        case lat
        case lng
        case visitCount = "visit_count"
        case visitedTogether = "visited_together"
        case visitedBy = "visited_by"
        case areaName = "area_name"
        case firstVisitedAt = "first_visited_at"
        case lastVisitedAt = "last_visited_at"
    }
}

// MARK: - Promoted Chat Gallery Memories, Shifts, Reminders & Hermes Core Memory

struct GalleryMemoryItem: Codable, Identifiable, Sendable {
    let id: String
    let photoPath: String
    var photoURL: URL?
    var caption: String
    var locationLabel: String?
    var aiStory: String?
    let savedBy: String
    let createdAt: String
    var thumbPath: String? = nil
    var thumbHash: String? = nil
    var thumbURL: URL? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case photoPath = "photo_path"
        case thumbPath = "thumb_path"
        case thumbHash = "thumb_hash"
        case caption
        case locationLabel = "location_label"
        case aiStory = "ai_story"
        case savedBy = "saved_by"
        case createdAt = "created_at"
    }
}

struct WorkShiftRecord: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let profile: String
    var shiftDate: String
    var shiftCode: String // pagi, siang, malam, lepas_jaga, libur, lainnya
    var startTime: String?
    var endTime: String?
    var restUntil: String?
    var rotationLabel: String?
    var notes: String?
    var source: String

    enum CodingKeys: String, CodingKey {
        case id
        case profile
        case shiftDate = "shift_date"
        case shiftCode = "shift_code"
        case startTime = "start_time"
        case endTime = "end_time"
        case restUntil = "rest_until"
        case rotationLabel = "rotation_label"
        case notes
        case source
    }

    var displayLabel: String {
        switch shiftCode {
        case "pagi": return AppStrings.t("Shift Pagi", en: "Morning Shift")
        case "siang": return AppStrings.t("Shift Siang", en: "Afternoon Shift")
        case "malam": return AppStrings.t("Shift Malam", en: "Night Shift")
        case "lepas_jaga": return AppStrings.t("Lepas Jaga (Istirahat)", en: "Post-Night Rest")
        case "libur": return AppStrings.t("Libur", en: "Day Off")
        default: return notes ?? AppStrings.t("Jadwal", en: "Schedule")
        }
    }
}

struct CoupleReminderItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var fireAt: String
    var targetProfile: String
    var repeatRule: String
    var createdBy: String
    var isDone: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case fireAt = "fire_at"
        case targetProfile = "target_profile"
        case repeatRule = "repeat_rule"
        case createdBy = "created_by"
        case isDone = "is_done"
    }
}

struct MimoCoreMemoryRecord: Codable, Sendable {
    let id: String
    var frozenCoreMd: String
    var lastDreamAt: String?
    var lastDreamSummary: String?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case frozenCoreMd = "frozen_core_md"
        case lastDreamAt = "last_dream_at"
        case lastDreamSummary = "last_dream_summary"
        case updatedAt = "updated_at"
    }

    var estimatedTokens: Int {
        max(1, frozenCoreMd.count / 4)
    }
}

// MARK: - Instagram-Style 24h Couple Notes (+ Shared Music Track)

struct CoupleNoteRecord: Codable, Identifiable, Hashable, Sendable {
    let profile: String
    var noteText: String
    var musicTitle: String?
    var musicArtist: String?
    var musicArtworkUrl: String?
    var musicPreviewUrl: String?
    var musicVideoId: String? = nil
    var musicStartSeconds: Double? = nil
    var expiresAt: String
    var updatedAt: String?

    var id: String { profile }

    enum CodingKeys: String, CodingKey {
        case profile
        case noteText = "note_text"
        case musicTitle = "music_title"
        case musicArtist = "music_artist"
        case musicArtworkUrl = "music_artwork_url"
        case musicPreviewUrl = "music_preview_url"
        case musicVideoId = "music_video_id"
        case musicStartSeconds = "music_start_seconds"
        case expiresAt = "expires_at"
        case updatedAt = "updated_at"
    }

    var isExpired: Bool {
        guard let exp = ChatMessageRecord.parseISO(expiresAt) else { return false }
        return exp < Date()
    }

    var hasMusic: Bool {
        !(musicTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    var hasContent: Bool {
        !isExpired && (!noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasMusic)
    }

    func toMusicTrack() -> MusicTrack? {
        guard let title = musicTitle, !title.isEmpty else { return nil }
        let vid = (musicVideoId?.isEmpty == false) ? musicVideoId : nil
        return MusicTrack(
            id: vid ?? "note-\(profile)-\(title.hashValue)",
            youtubeVideoId: vid,
            title: title,
            artist: musicArtist ?? "",
            album: nil,
            durationSeconds: 0,
            artworkUrl: musicArtworkUrl,
            previewUrl: musicPreviewUrl
        )
    }
}

struct ItunesMusicTrack: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let artist: String
    let artworkUrl: String?
    let previewUrl: String?
    var youtubeVideoId: String? = nil
    var durationSeconds: Double? = nil
    var clipStartSeconds: Double? = nil
}

// MARK: - Mimo Daily Token Usage & Quota Monitor

struct MimoTokenUsageRecord: Codable, Sendable {
    let usageDate: String
    var inputTokens: Int
    var outputTokens: Int
    var cachedTokens: Int
    var dailyLimit: Int
    var requestsCount: Int

    // Real per-provider split (GroqCloud private vs Gemini public)
    var groqInputTokens: Int
    var groqOutputTokens: Int
    var groqCachedTokens: Int
    var groqRequestsCount: Int
    var groqDailyLimit: Int

    var geminiInputTokens: Int
    var geminiOutputTokens: Int
    var geminiCachedTokens: Int
    var geminiRequestsCount: Int
    var geminiDailyLimit: Int

    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case usageDate = "usage_date"
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cachedTokens = "cached_tokens"
        case dailyLimit = "daily_limit"
        case requestsCount = "requests_count"
        case groqInputTokens = "groq_input_tokens"
        case groqOutputTokens = "groq_output_tokens"
        case groqCachedTokens = "groq_cached_tokens"
        case groqRequestsCount = "groq_requests_count"
        case groqDailyLimit = "groq_daily_limit"
        case geminiInputTokens = "gemini_input_tokens"
        case geminiOutputTokens = "gemini_output_tokens"
        case geminiCachedTokens = "gemini_cached_tokens"
        case geminiRequestsCount = "gemini_requests_count"
        case geminiDailyLimit = "gemini_daily_limit"
        case updatedAt = "updated_at"
    }

    init(
        usageDate: String,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedTokens: Int = 0,
        dailyLimit: Int = 450_000,
        requestsCount: Int = 0,
        groqInputTokens: Int = 0,
        groqOutputTokens: Int = 0,
        groqCachedTokens: Int = 0,
        groqRequestsCount: Int = 0,
        groqDailyLimit: Int = 200_000,
        geminiInputTokens: Int = 0,
        geminiOutputTokens: Int = 0,
        geminiCachedTokens: Int = 0,
        geminiRequestsCount: Int = 0,
        geminiDailyLimit: Int = 250_000,
        updatedAt: String? = nil
    ) {
        self.usageDate = usageDate
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedTokens = cachedTokens
        self.dailyLimit = dailyLimit
        self.requestsCount = requestsCount
        self.groqInputTokens = groqInputTokens
        self.groqOutputTokens = groqOutputTokens
        self.groqCachedTokens = groqCachedTokens
        self.groqRequestsCount = groqRequestsCount
        self.groqDailyLimit = groqDailyLimit
        self.geminiInputTokens = geminiInputTokens
        self.geminiOutputTokens = geminiOutputTokens
        self.geminiCachedTokens = geminiCachedTokens
        self.geminiRequestsCount = geminiRequestsCount
        self.geminiDailyLimit = geminiDailyLimit
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        usageDate = try c.decode(String.self, forKey: .usageDate)
        inputTokens = try c.decodeIfPresent(Int.self, forKey: .inputTokens) ?? 0
        outputTokens = try c.decodeIfPresent(Int.self, forKey: .outputTokens) ?? 0
        cachedTokens = try c.decodeIfPresent(Int.self, forKey: .cachedTokens) ?? 0
        dailyLimit = try c.decodeIfPresent(Int.self, forKey: .dailyLimit) ?? 450_000
        requestsCount = try c.decodeIfPresent(Int.self, forKey: .requestsCount) ?? 0
        groqInputTokens = try c.decodeIfPresent(Int.self, forKey: .groqInputTokens) ?? 0
        groqOutputTokens = try c.decodeIfPresent(Int.self, forKey: .groqOutputTokens) ?? 0
        groqCachedTokens = try c.decodeIfPresent(Int.self, forKey: .groqCachedTokens) ?? 0
        groqRequestsCount = try c.decodeIfPresent(Int.self, forKey: .groqRequestsCount) ?? 0
        groqDailyLimit = try c.decodeIfPresent(Int.self, forKey: .groqDailyLimit) ?? 200_000
        geminiInputTokens = try c.decodeIfPresent(Int.self, forKey: .geminiInputTokens) ?? 0
        geminiOutputTokens = try c.decodeIfPresent(Int.self, forKey: .geminiOutputTokens) ?? 0
        geminiCachedTokens = try c.decodeIfPresent(Int.self, forKey: .geminiCachedTokens) ?? 0
        geminiRequestsCount = try c.decodeIfPresent(Int.self, forKey: .geminiRequestsCount) ?? 0
        geminiDailyLimit = try c.decodeIfPresent(Int.self, forKey: .geminiDailyLimit) ?? 250_000
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }

    // Groq real totals
    var groqTotalUsed: Int { groqInputTokens + groqOutputTokens }
    var groqRemaining: Int { max(0, groqDailyLimit - groqTotalUsed) }
    var groqUsageRatio: Double {
        guard groqDailyLimit > 0 else { return 0 }
        return min(1.0, Double(groqTotalUsed) / Double(groqDailyLimit))
    }

    // Gemini real totals
    var geminiTotalUsed: Int { geminiInputTokens + geminiOutputTokens }
    var geminiRemaining: Int { max(0, geminiDailyLimit - geminiTotalUsed) }
    var geminiUsageRatio: Double {
        guard geminiDailyLimit > 0 else { return 0 }
        return min(1.0, Double(geminiTotalUsed) / Double(geminiDailyLimit))
    }

    // Combined totals
    var totalUsed: Int { max(inputTokens + outputTokens, groqTotalUsed + geminiTotalUsed) }
    var effectiveCombinedLimit: Int { max(1, groqDailyLimit + geminiDailyLimit) }
    var remaining: Int { max(0, effectiveCombinedLimit - totalUsed) }
    var usageRatio: Double {
        min(1.0, Double(totalUsed) / Double(effectiveCombinedLimit))
    }
    var cacheSavingsPercent: Int {
        let denom = inputTokens + cachedTokens
        guard denom > 0 else { return 0 }
        return Int(round(Double(cachedTokens) / Double(denom) * 100.0))
    }

    static func empty(for dateYMD: String) -> MimoTokenUsageRecord {
        MimoTokenUsageRecord(usageDate: dateYMD)
    }
}

// MARK: - Partner OTW Live Route Trail & Trip History Models

struct OtwRoutePoint: Codable, Hashable, Sendable {
    let lat: Double
    let lng: Double
    let t: Double
}

struct OtwTripRecord: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let profile: String
    let originLabel: String
    let originLat: Double
    let originLng: Double
    let destinationLabel: String
    let destinationLat: Double
    let destinationLng: Double
    let travelMode: String
    var status: String // "active" | "arrived" | "canceled"
    let startedAt: String
    var endedAt: String?
    var durationSeconds: Int
    var distanceMeters: Int
    let plannedEtaMinutes: Int?
    var routePoints: [OtwRoutePoint]
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case profile
        case originLabel = "origin_label"
        case originLat = "origin_lat"
        case originLng = "origin_lng"
        case destinationLabel = "destination_label"
        case destinationLat = "destination_lat"
        case destinationLng = "destination_lng"
        case travelMode = "travel_mode"
        case status
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case durationSeconds = "duration_seconds"
        case distanceMeters = "distance_meters"
        case plannedEtaMinutes = "planned_eta_minutes"
        case routePoints = "route_points"
        case updatedAt = "updated_at"
    }

    var coupleProfile: CoupleProfile? { CoupleProfile(rawValue: profile) }
    var isActive: Bool { status == "active" }
    var isArrived: Bool { status == "arrived" }

    var effectiveDurationSeconds: Int {
        if isActive, let start = ISO8601Cache.date(from: startedAt) {
            return max(durationSeconds, Int(Date().timeIntervalSince(start)))
        }
        return max(0, durationSeconds)
    }

    var durationMinutes: Int {
        max(1, Int(round(Double(effectiveDurationSeconds) / 60.0)))
    }

    var formattedDuration: String {
        let mins = durationMinutes
        if mins < 60 {
            return AppStrings.t("\(mins) mnt", en: "\(mins) min")
        }
        let h = mins / 60
        let m = mins % 60
        return m == 0 ? "\(h) jam" : "\(h) jam \(m) mnt"
    }

    var formattedClockRange: String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Jakarta")
        f.dateFormat = "HH:mm"
        let startStr = ISO8601Cache.date(from: startedAt).map { f.string(from: $0) } ?? "--:--"
        if let endedAt, let endDate = ISO8601Cache.date(from: endedAt) {
            return "\(startStr) – \(f.string(from: endDate))"
        }
        return AppStrings.t("Mulai \(startStr) · Berjalan", en: "Started \(startStr) · Live")
    }

    var formattedDateHeader: String {
        guard let d = ISO8601Cache.date(from: startedAt) else { return "" }
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Jakarta")
        f.locale = Locale(identifier: "id_ID")
        f.dateFormat = "d MMM yyyy"
        return f.string(from: d)
    }
}

// MARK: - STB Wireless OTA Sync Status Mirror (Savero Admin Lab Monitor)

struct OtaDeviceSyncStatus: Codable, Identifiable, Sendable {
    let udid: String
    let deviceName: String
    let profile: String
    let enabled: Bool
    let latestCdnVersion: String?
    let latestCdnBuild: String?
    let installedVersion: String?
    let installedBuild: String?
    let phase: String
    let progressPct: Int
    let statusMessage: String?
    let humanError: String?
    let rawError: String?
    let connectionMode: String?
    let lockdowndOpen: Bool
    let certExpiresAt: String?
    let lastSuccessAt: String?
    let lastAttemptAt: String?
    let lastDurationSec: Int?
    let updatedAt: String?

    var id: String { udid }

    enum CodingKeys: String, CodingKey {
        case udid
        case deviceName = "device_name"
        case profile
        case enabled
        case latestCdnVersion = "latest_cdn_version"
        case latestCdnBuild = "latest_cdn_build"
        case installedVersion = "installed_version"
        case installedBuild = "installed_build"
        case phase
        case progressPct = "progress_pct"
        case statusMessage = "status_message"
        case humanError = "human_error"
        case rawError = "raw_error"
        case connectionMode = "connection_mode"
        case lockdowndOpen = "lockdownd_open"
        case certExpiresAt = "cert_expires_at"
        case lastSuccessAt = "last_success_at"
        case lastAttemptAt = "last_attempt_at"
        case lastDurationSec = "last_duration_sec"
        case updatedAt = "updated_at"
    }

    var isUpToDate: Bool {
        guard let inst = installedVersion, let cdn = latestCdnVersion, !inst.isEmpty, !cdn.isEmpty else {
            return false
        }
        return inst == cdn
    }

    var isRunning: Bool {
        ["checking", "downloading", "connecting", "unpacking", "preparing", "provisioning", "signing", "packaging", "installing"].contains(phase)
    }

    var certRemainingDays: Double? {
        guard let raw = certExpiresAt, let exp = ISO8601Cache.date(from: raw) else { return nil }
        return max(0, exp.timeIntervalSinceNow / 86400.0)
    }

    var phaseBadgeText: String {
        if !enabled || phase == "paused" { return AppStrings.t("Dijeda", en: "Paused") }
        if isRunning { return "\(progressPct)%" }
        switch phase {
        case "success": return AppStrings.t("Terbaru", en: "Up to date")
        case "error": return AppStrings.t("Gagal", en: "Failed")
        case "offline": return lockdowndOpen ? AppStrings.t("Perlu LAN", en: "Needs LAN") : "Offline"
        default: return isUpToDate ? AppStrings.t("Terbaru", en: "Up to date") : AppStrings.t("Perlu Update", en: "Pending")
        }
    }

    var formattedUpdatedTime: String {
        guard let raw = updatedAt, let d = ISO8601Cache.date(from: raw) else { return "—" }
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Jakarta")
        f.dateFormat = "d MMM · HH:mm"
        return "\(f.string(from: d)) WIB"
    }
}

// MARK: - Synced Custom Stickers (WhatsApp .wastickers / .webp / .gif / Vision Photo Cutout)

struct CustomStickerRecord: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var packName: String
    var title: String
    var emoji: String
    let storagePath: String
    let publicUrl: String
    let mimeType: String
    let isAnimated: Bool
    var isFavorite: Bool?
    var sortOrder: Int?
    let createdBy: String
    let createdAt: String?

    var effectiveIsFavorite: Bool { isFavorite ?? false }
    var effectiveSortOrder: Int { sortOrder ?? 0 }

    enum CodingKeys: String, CodingKey {
        case id
        case packName = "pack_name"
        case title
        case emoji
        case storagePath = "storage_path"
        case publicUrl = "public_url"
        case mimeType = "mime_type"
        case isAnimated = "is_animated"
        case isFavorite = "is_favorite"
        case sortOrder = "sort_order"
        case createdBy = "created_by"
        case createdAt = "created_at"
    }
}

// MARK: - Telegram-Style Customizable Slash Commands (0 AI Tokens)

struct ChatSlashCommandRecord: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let command: String
    let title: String
    let description: String
    let iconName: String
    let actionKind: String // "template" | "remind_streak" | "remind_heart" | "open_route"
    let messageTemplate: String
    let targetRoute: String?
    let sendPush: Bool
    let createdBy: String
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case command
        case title
        case description
        case iconName = "icon_name"
        case actionKind = "action_kind"
        case messageTemplate = "message_template"
        case targetRoute = "target_route"
        case sendPush = "send_push"
        case createdBy = "created_by"
        case updatedAt = "updated_at"
    }
}

struct SlashCommandMenuItem: Identifiable, Hashable, Sendable {
    let id: String
    let command: String       // without leading '/'
    let title: String
    let subtitle: String
    let iconName: String
    let isBuiltIn: Bool
    let acceptsArgument: Bool
    let customRecord: ChatSlashCommandRecord?
}

struct CinemaDirectResponse: Decodable, Sendable {
    let ok: Bool
    let date: String?
    let reply: String
    let card: ChatRichCard?
    let sourceUrl: String?
    let tokensUsed: Int?
}
