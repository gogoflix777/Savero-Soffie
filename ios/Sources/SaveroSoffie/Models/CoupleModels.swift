import Foundation
import SwiftUI

// MARK: - Core Enums

enum CoupleProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case savero = "Savero"
    case soffie = "Soffie"

    var id: String { rawValue }

    var partner: CoupleProfile {
        self == .savero ? .soffie : .savero
    }

    var roleSubtitle: String {
        self == .savero ? "Hukum UNNES • Semarang" : "Keperawatan UNDIP • Semarang"
    }

    var accentColor: Color {
        self == .savero ? SemanticPalette.medalRibbonEdge : SemanticPalette.destructive
    }
}

enum MoodExpression: String, Codable, CaseIterable, Identifiable, Sendable {
    case bahagia
    case rindu
    case tenang
    case semangat
    case lelah
    case sedih

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bahagia: return AppStrings.t("Senang", en: "Happy")
        case .rindu: return AppStrings.t("Rindu", en: "Missing You")
        case .tenang: return AppStrings.t("Tenang", en: "Calm")
        case .semangat: return AppStrings.t("Semangat", en: "Energized")
        case .lelah: return AppStrings.t("Lelah", en: "Tired")
        case .sedih: return AppStrings.t("Sedih", en: "Down")
        }
    }

    var assetSlug: String {
        switch self {
        case .bahagia: return "bahagia"
        case .rindu: return "gemas-sayang"
        case .tenang: return "serius"
        case .semangat: return "semangat"
        case .lelah: return "mengantuk"
        case .sedih: return "sedih"
        }
    }

    var systemImage: String {
        switch self {
        case .bahagia: return "sun.max.fill"
        case .rindu: return "heart.fill"
        case .tenang: return "leaf.fill"
        case .semangat: return "flame.fill"
        case .lelah: return "moon.zzz.fill"
        case .sedih: return "cloud.rain.fill"
        }
    }

    var auraColor: Color {
        switch self {
        case .bahagia: return SemanticPalette.moodBahagia
        case .rindu: return SemanticPalette.moodRindu
        case .tenang: return SemanticPalette.moodTenang
        case .semangat: return SemanticPalette.moodSemangat
        case .lelah: return SemanticPalette.moodLelah
        case .sedih: return SemanticPalette.moodSedih
        }
    }

    func bundledAssetName(for profile: CoupleProfile) -> String {
        "\(profile.rawValue.lowercased())-\(assetSlug)"
    }

    /// Pure transparent floating Chibi Head PNG (matching web `.hero-character-sticker`)
    func bundledHeadAssetName(for profile: CoupleProfile) -> String {
        "\(profile.rawValue.lowercased())-head-\(assetSlug)"
    }
}

enum PinCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case kafe, restoran, hotel, motel, rekreasi, pantai, gunung, bioskop, taman, rumah, kos, jalan, lainnya

    var id: String { rawValue }

    var label: String {
        switch self {
        case .kafe: return AppStrings.t("Kafe", en: "Cafe")
        case .restoran: return AppStrings.t("Restoran", en: "Restaurant")
        case .hotel: return "Hotel"
        case .motel: return "Motel"
        case .rekreasi: return AppStrings.t("Rekreasi", en: "Leisure")
        case .pantai: return AppStrings.t("Pantai", en: "Beach")
        case .gunung: return AppStrings.t("Gunung", en: "Mountain")
        case .bioskop: return AppStrings.t("Bioskop", en: "Cinema")
        case .taman: return AppStrings.t("Taman", en: "Park")
        case .rumah: return AppStrings.t("Rumah", en: "Home")
        case .kos: return AppStrings.t("Kos", en: "Boarding")
        case .jalan: return AppStrings.t("Jalan / Rute", en: "Route")
        case .lainnya: return AppStrings.t("Lainnya", en: "Other")
        }
    }

    var systemImage: String {
        switch self {
        case .kafe: return "cup.and.saucer.fill"
        case .restoran: return "fork.knife"
        case .hotel: return "building.2.fill"
        case .motel: return "bed.double.fill"
        case .rekreasi: return "sparkles"
        case .pantai: return "water.waves"
        case .gunung: return "mountain.2.fill"
        case .bioskop: return "film.fill"
        case .taman: return "tree.fill"
        case .rumah: return "house.fill"
        case .kos: return "door.left.hand.closed"
        case .jalan: return "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .lainnya: return "mappin.circle.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .kafe: return SemanticPalette.pinCafe
        case .restoran: return SemanticPalette.pinRestaurant
        case .hotel: return SemanticPalette.pinHotel
        case .motel: return SemanticPalette.pinMotel
        case .rekreasi: return SemanticPalette.pinRecreation
        case .pantai: return .blue
        case .gunung: return .green
        case .bioskop: return .purple
        case .taman: return .mint
        case .rumah: return .orange
        case .kos: return .yellow
        case .jalan: return SemanticPalette.pinRoute
        case .lainnya: return .brown
        }
    }
}

// MARK: - Daily Check-in, Heart, Streak & Replies

struct DailyCheckin: Codable, Identifiable, Sendable {
    let id: String
    let userId: String
    let profile: CoupleProfile
    let logDate: String
    var expression: String
    var rating: Int
    var diaryText: String?
    var aiStory: String?
    var photoPath: String?
    var thumbPath: String? = nil
    var thumbHash: String? = nil
    var photoURL: URL?
    var thumbURL: URL? = nil
    let expiresAt: String
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case profile
        case logDate = "log_date"
        case expression
        case rating
        case diaryText = "diary_text"
        case aiStory = "ai_story"
        case photoPath = "photo_path"
        case thumbPath = "thumb_path"
        case thumbHash = "thumb_hash"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
    }

    var mood: MoodExpression {
        MoodExpression(rawValue: expression) ?? .bahagia
    }

    var createdDate: Date {
        ISO8601Cache.date(from: createdAt) ?? .distantPast
    }

    private static let cachedTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "HH:mm"
        return df
    }()

    var timeLabel: String {
        guard let date = ISO8601Cache.date(from: createdAt) else { return "" }
        return Self.cachedTimeFormatter.string(from: date)
    }
}

struct DailyHeartProgress: Codable, Sendable {
    let profile: CoupleProfile
    let progressDate: String
    let percentage: Double

    enum CodingKeys: String, CodingKey {
        case profile
        case progressDate = "progress_date"
        case percentage
    }
}

struct MeetingConfirmation: Codable, Identifiable, Sendable {
    let id: String
    let userId: String
    let profile: CoupleProfile
    let meetingDate: String
    let confirmedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case profile
        case meetingDate = "meeting_date"
        case confirmedAt = "confirmed_at"
    }
}

struct StreakRestore: Codable, Sendable {
    let missedDate: String
    let restoredBy: String
    let restoredAt: String

    enum CodingKeys: String, CodingKey {
        case missedDate = "missed_date"
        case restoredBy = "restored_by"
        case restoredAt = "restored_at"
    }
}

struct InstantReply: Codable, Identifiable, Sendable {
    let id: String
    let checkinId: String?
    let targetProfile: CoupleProfile
    let authorProfile: CoupleProfile
    let text: String
    let emoji: String?
    let createdAt: String
    let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case checkinId = "checkin_id"
        case targetProfile = "target_profile"
        case authorProfile = "author_profile"
        case text
        case emoji
        case createdAt = "created_at"
        case expiresAt = "expires_at"
    }

    var isExpired: Bool {
        if let exp = expiresAt, let d = ISO8601Cache.date(from: exp) {
            return Date() > d
        }
        if let created = ISO8601Cache.date(from: createdAt) {
            return Date().timeIntervalSince(created) > 24 * 3600
        }
        return false
    }
}

// MARK: - 6-Tier Streak Flame (Exact Web Parity)

struct StreakTier: Identifiable, Sendable {
    let level: Int
    let name: String
    let minDays: Int
    let outerStart: Color
    let outerEnd: Color
    let coreColor: Color
    let lore: String

    var id: Int { level }
    var color: Color { outerEnd }

    static let allTiers: [StreakTier] = [
        StreakTier(
            level: 1,
            name: "Warm Spark",
            minDays: 1,
            outerStart: SemanticPalette.flameTier1.outerStart,
            outerEnd: SemanticPalette.flameTier1.outerEnd,
            coreColor: SemanticPalette.flameTier1.core,
            lore: "Percikan hangat pertama saat kalian berdua saling mengisi hati 100% dan berbagi foto Instant."
        ),
        StreakTier(
            level: 2,
            name: "Blazing Orange",
            minDays: 3,
            outerStart: SemanticPalette.flameTier2.outerStart,
            outerEnd: SemanticPalette.flameTier2.outerEnd,
            coreColor: SemanticPalette.flameTier2.core,
            lore: "Tiga hari berturut-turut tanpa putus — ritme rindu harian kalian mulai menyala terang."
        ),
        StreakTier(
            level: 3,
            name: "Fiery Red-Orange",
            minDays: 10,
            outerStart: SemanticPalette.flameTier3.outerStart,
            outerEnd: SemanticPalette.flameTier3.outerEnd,
            coreColor: SemanticPalette.flameTier3.core,
            lore: "Sepuluh hari konsisten bersama. Api tiga ujung melambangkan kehangatan yang makin mantap."
        ),
        StreakTier(
            level: 4,
            name: "Ruby Crimson",
            minDays: 30,
            outerStart: SemanticPalette.flameTier4.outerStart,
            outerEnd: SemanticPalette.flameTier4.outerEnd,
            coreColor: SemanticPalette.flameTier4.core,
            lore: "Satu bulan penuh! Api delima berujung lima dengan bara percikan yang menari."
        ),
        StreakTier(
            level: 5,
            name: "Neon Magenta",
            minDays: 100,
            outerStart: SemanticPalette.flameTier5.outerStart,
            outerEnd: SemanticPalette.flameTier5.outerEnd,
            coreColor: SemanticPalette.flameTier5.core,
            lore: "Seratus hari tak terputus — nyala magenta langka bukti komitmen kalian."
        ),
        StreakTier(
            level: 6,
            name: "Mythic Violet",
            minDays: 200,
            outerStart: SemanticPalette.flameTier6.outerStart,
            outerEnd: SemanticPalette.flameTier6.outerEnd,
            coreColor: SemanticPalette.flameTier6.core,
            lore: "Tingkat legenda 200+ hari bersama tanpa padam. Api violet abadi Savero & Soffie."
        )
    ]

    static func tier(for days: Int) -> StreakTier {
        allTiers.last(where: { days >= $0.minDays }) ?? allTiers[0]
    }
}

// MARK: - Memory Map Pins

struct MemoryPin: Codable, Identifiable, Sendable {
    let id: String
    var title: String
    var date: String
    var time: String?
    var description: String
    var photos: [String]
    var rating: Int
    var tags: [String]
    var category: PinCategory
    var lat: Double
    var lng: Double
    var mapUrl: String?
    var status: String
    var addedBy: String
    var isSensitive: Bool?
}

struct PayloadRow<T: Codable & Sendable>: Codable, Sendable {
    let id: String?
    let payload: T
}

// MARK: - Wishlist Places & Drinks

struct WishlistPlace: Codable, Identifiable, Sendable {
    let id: String
    var name: String
    var category: PinCategory
    var mapUrl: String?
    var area: String
    var budgetEstimate: String
    var priority: String
    var requestedBy: String
    var notes: String?
    var tags: [String]
    var createdAt: String
    var isVisited: Bool?
}

struct DrinkReviewItem: Codable, Identifiable, Sendable {
    let id: String
    var name: String
    var type: String // matcha, kopi, non-kopi, alkohol
    var venueName: String
    var price: Int
    var rating: Int
    var forWhom: String // Soffie, Savero, Berdua
    var tastingNotes: String
}

// MARK: - Cycle & Intimate Logs

struct CycleRecord: Codable, Identifiable, Sendable {
    let id: String
    var startDate: String
    var endDate: String?
    var recordedPeriodEndDate: String?
    var fertileStartDate: String?
    var fertileEndDate: String?
    var ovulationDate: String?
    var cycleLength: Int
    var periodLength: Int
    var notes: String?
    var flow: String?
    var pain: String?
    var mood: String?
}

struct IntimateLog: Codable, Identifiable, Sendable {
    let id: String
    var date: String
    var time: String?
    var protection: String
    var protectionIssue: Bool?
    var otherMethodDetails: String?
    var mood: String?
    var notes: String?
    var pinId: String?
    var createdAt: String
}

/// Daily optional biomarker & symptom log (Cervical Mucus, LH Test, BBT, Bleeding, Symptoms)
/// Enables real-time Bayesian dynamic recalculation (Sensiplan + Wilcox + Flo loop).
struct CycleDailyLog: Codable, Identifiable, Hashable, Sendable {
    let logDate: String // YYYY-MM-DD (Primary Key)
    var bleeding: String? // spotting, ringan, sedang, deras
    var cervicalMucus: String? // kering, lengket, creamy, egg_white
    var lhTest: String? // negatif, positif
    var bbtCelsius: Double? // 34.50...40.50
    var symptoms: [String]
    var notes: String?
    var source: String?
    var updatedAt: String?

    var id: String { logDate }

    enum CodingKeys: String, CodingKey {
        case logDate = "log_date"
        case bleeding
        case cervicalMucus = "cervical_mucus"
        case lhTest = "lh_test"
        case bbtCelsius = "bbt_celsius"
        case symptoms
        case notes
        case source
        case updatedAt = "updated_at"
    }

    var hasAnySignal: Bool {
        (bleeding?.isEmpty == false)
            || (cervicalMucus?.isEmpty == false)
            || (lhTest?.isEmpty == false)
            || bbtCelsius != nil
            || !symptoms.isEmpty
            || (notes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
    }

    /// Explicitly encodes nullable fields as JSON `null` so clearing a biomarker actually clears it in Postgres.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(logDate, forKey: .logDate)
        try c.encode(bleeding, forKey: .bleeding)
        try c.encode(cervicalMucus, forKey: .cervicalMucus)
        try c.encode(lhTest, forKey: .lhTest)
        try c.encode(bbtCelsius, forKey: .bbtCelsius)
        try c.encode(symptoms, forKey: .symptoms)
        try c.encode(notes, forKey: .notes)
        try c.encode(source ?? "manual", forKey: .source)
        try c.encode(updatedAt ?? ISO8601Cache.nowString(), forKey: .updatedAt)
    }
}

/// Editable draft entry extracted by Mimo AI from Flo screenshots / pasted dates before saving.
struct ExtractedFloCycleEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { "\(startDate)-\(periodLength)" }
    var startDate: String
    var periodLength: Int
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case startDate
        case periodLength
        case notes
    }
}

// MARK: - Movies, Series, Actors & Movie Night

struct MovieItem: Codable, Identifiable, Sendable {
    let id: String
    var tmdbId: Int?
    var title: String
    var year: Int?
    var posterUrl: String
    var backdropUrl: String?
    var genres: [String]?
    var durationMinutes: Int?
    var overview: String?
    var tmdbRating: Double?
    var status: String
    var addedBy: String?
    var watchedDate: String?
    var ratingSavero: Int?
    var ratingSoffie: Int?
    var notes: String?
}

struct TvSeriesItem: Codable, Identifiable, Sendable {
    let id: String
    var tmdbId: Int?
    var title: String
    var posterUrl: String
    var totalSeasons: Int?
    var totalEpisodes: Int?
    var watchedEpisodes: Int?
    var watchedEpisodeKeys: [String]?
    var overview: String?
    var tmdbRating: Double?
    var status: String
}

struct ActorItem: Codable, Identifiable, Sendable {
    let id: String
    var tmdbId: Int?
    var name: String
    var photoUrl: String?
    var knownFor: String?
    var likedBy: String
}

struct MovieNightPlan: Codable, Identifiable, Sendable {
    let id: String
    var movieId: String?
    var movieTitle: String
    var posterUrl: String?
    var scheduledAt: String
    var snacks: String?
    var drinks: String?
    var plannedBy: String
    var confirmedBySavero: Bool
    var confirmedBySoffie: Bool
    var status: String
    var createdAt: String
    var updatedAt: String
}

// MARK: - Romantic Extras & 3D Medals

struct LoveLetterItem: Codable, Identifiable, Sendable {
    let id: String
    var sender: String
    var recipient: String
    var title: String
    var unlockDate: String
    var content: String
    var isOpened: Bool
}

struct CoupleSongItem: Codable, Identifiable, Sendable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var durationLabel: String
    var memoryNote: String
}

struct FavoriteSingerItem: Codable, Identifiable, Sendable {
    let id: String
    var profile: String
    var name: String
    var description: String?
    var photoUrl: String?
    var createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case profile
        case name
        case description
        case photoUrl = "photo_url"
        case createdAt = "created_at"
    }
}

struct AchievementBadge: Identifiable, Sendable {
    let id: String
    let title: String
    let description: String
    let category: String
    let tier: String // perunggu, perak, emas, hati
    let systemImage: String
    let isUnlocked: Bool
    let isSecret: Bool
    let isSensitive: Bool
    let progressCurrent: Int
    let progressTarget: Int

    var tierColors: [Color] {
        switch tier {
        case "hati":
            return SemanticPalette.medalHeartTint
        case "emas":
            return SemanticPalette.medalGoldTint
        case "perak":
            return SemanticPalette.medalSilverTint
        default:
            return SemanticPalette.medalBronzeTint
        }
    }
}

// MARK: - App Preferences

enum AppearancePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Otomatis (iOS)"
        case .light: return "Terang"
        case .dark: return "Gelap"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct LocalSettings: Codable, Sendable {
    var pin: String = "2608"
    var anniversaryDate: String = "2026-08-26"
    var firstMeetDate: String = "2026-03-24"
    var isGuestMode: Bool = false
    var useFaceID: Bool = true
    var appearance: AppearancePreference = .system
}

// MARK: - Jakarta Timezone Date Utility (Lock-Protected Static Formatters + Parse Cache -> 0 Allocations on 120Hz Scroll!)

enum JakartaDate {
    private static let lock = NSLock()
    private static let timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current

    private static let gregorianCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }()

    private static let ymdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = gregorianCalendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "id_ID")
        f.timeZone = timeZone
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    private static let monthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "id_ID")
        f.timeZone = timeZone
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    private nonisolated(unsafe) static var parsedCache: [String: Date] = [:]
    private nonisolated(unsafe) static var displayCache: [String: String] = [:]

    static func todayString(from date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return ymdFormatter.string(from: date)
    }

    static func parse(_ ymd: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        if let hit = parsedCache[ymd] { return hit }
        guard let d = ymdFormatter.date(from: ymd) else { return nil }
        if parsedCache.count > 512 { parsedCache.removeAll(keepingCapacity: true) }
        parsedCache[ymd] = d
        return d
    }

    static func formatDisplay(_ ymd: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let hit = displayCache[ymd] { return hit }
        let date: Date?
        if let cached = parsedCache[ymd] {
            date = cached
        } else if let parsed = ymdFormatter.date(from: ymd) {
            parsedCache[ymd] = parsed
            date = parsed
        } else {
            date = nil
        }
        guard let date else { return ymd }
        let formatted = displayFormatter.string(from: date)
        if displayCache.count > 512 { displayCache.removeAll(keepingCapacity: true) }
        displayCache[ymd] = formatted
        return formatted
    }

    static func formatMonthYear(_ ymd: String) -> String {
        guard let date = parse(ymd) else { return ymd }
        lock.lock()
        defer { lock.unlock() }
        return monthYearFormatter.string(from: date)
    }

    static func offsetDays(_ days: Int, from ymd: String) -> String {
        guard let date = parse(ymd) else { return ymd }
        lock.lock()
        defer { lock.unlock() }
        guard let next = gregorianCalendar.date(byAdding: .day, value: days, to: date) else { return ymd }
        return ymdFormatter.string(from: next)
    }

    static func daysBetween(_ startYMD: String, and endYMD: String) -> Int? {
        guard let d1 = parse(startYMD), let d2 = parse(endYMD) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return gregorianCalendar.dateComponents([.day], from: d1, to: d2).day
    }
}
