import Foundation

// MARK: - Core Streaming Enums

enum CinemaMediaType: String, Codable, Sendable, CaseIterable, Identifiable {
    case movie, tv, anime
    var id: String { rawValue }
    var label: String {
        switch self {
        case .movie: return AppStrings.t("Film", en: "Movie")
        case .tv: return AppStrings.t("Serial", en: "TV Series")
        case .anime: return "Anime"
        }
    }
}

enum AnimeAudioTrack: String, Codable, Sendable, CaseIterable, Identifiable {
    case sub, dub
    var id: String { rawValue }
    var label: String { self == .sub ? "SUB" : "DUB" }
}

enum ProviderSyncCapability: String, Codable, Sendable {
    case twoWayLiveSync, telemetryAndStartAt, roomStateOnly
    var label: String {
        switch self {
        case .twoWayLiveSync: return "Live Sync"
        case .telemetryAndStartAt: return "Auto-Save"
        case .roomStateOnly: return AppStrings.t("Standar", en: "Standard")
        }
    }
}

enum EmbedProviderID: String, Codable, Sendable, CaseIterable, Identifiable {
    case vidfast = "vidfast", vidsrcMov = "vidsrc_mov", vidlink = "vidlink", vidcore = "vidcore"
    case embedwave = "embedwave", vidsrcSh = "vidsrc_sh", multiembed = "multiembed", twoEmbed = "two_embed"

    static let defaultForMovieTV: EmbedProviderID = .vidfast
    static let defaultForWatchTogether: EmbedProviderID = .vidcore
    static let defaultForAnime: EmbedProviderID = .vidlink
    var id: String { rawValue }
    var supportsAnimeNative: Bool { self == .vidlink }

    var priorityRank: Int {
        switch self {
        case .vidfast: return 1; case .vidsrcMov: return 2; case .vidlink: return 3; case .vidcore: return 4
        case .embedwave: return 5; case .vidsrcSh: return 6; case .multiembed: return 7; case .twoEmbed: return 8
        }
    }

    var displayName: String {
        switch self {
        case .vidfast: return "VidFast"; case .vidsrcMov: return "VidSrc.mov"
        case .vidlink: return "VidLink"; case .vidcore: return "VidCore"
        case .embedwave: return "EmbedWave"; case .vidsrcSh: return "VidSrc.sh"
        case .multiembed: return "MultiEmbed"; case .twoEmbed: return "2Embed"
        }
    }

    var badge: String {
        switch self {
        case .vidfast: return AppStrings.t("#1 Utama • Auto-Save", en: "#1 Primary • Auto-Save")
        case .vidsrcMov: return AppStrings.t("#2 Stabil • HD", en: "#2 Stable • HD")
        case .vidlink: return "#3 Anime Sub/Dub"
        case .vidcore: return "#4 Live Sync"
        case .embedwave: return "#5 4K / Multi HD"
        case .vidsrcSh: return AppStrings.t("#6 Live Sync • 8 Mirror", en: "#6 Live Sync • 8 Mirrors")
        case .multiembed: return AppStrings.t("#7 Cadangan", en: "#7 Backup")
        case .twoEmbed: return AppStrings.t("#8 Cadangan", en: "#8 Backup")
        }
    }

    var capability: ProviderSyncCapability {
        switch self {
        case .vidcore, .vidsrcSh: return .twoWayLiveSync
        case .vidfast, .vidlink: return .telemetryAndStartAt
        case .vidsrcMov, .embedwave, .multiembed, .twoEmbed: return .roomStateOnly
        }
    }

    static func defaultProvider(for mediaType: CinemaMediaType, isWatchTogether: Bool) -> EmbedProviderID {
        if mediaType == .anime { return defaultForAnime }
        return isWatchTogether ? defaultForWatchTogether : defaultForMovieTV
    }

    static func orderedProviders(for mediaType: CinemaMediaType, isWatchTogether: Bool) -> [EmbedProviderID] {
        if mediaType == .anime { return [.vidlink, .vidcore, .vidfast, .vidsrcSh, .vidsrcMov, .embedwave, .multiembed, .twoEmbed] }
        if isWatchTogether { return [.vidcore, .vidsrcSh, .vidfast, .vidlink, .vidsrcMov, .embedwave, .multiembed, .twoEmbed] }
        return allCases
    }
}

// MARK: - Deterministic Stable Fallback Hash (FNV-1a 64-bit)

enum CinemaStableHash {
    static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 { hash ^= UInt64(byte); hash &*= 1_099_511_628_211 }
        return hash
    }

    /// Deterministic negative Int32 fallback ID in `-2_000_000_000 ... -100_000`.
    static func negativeTmdbFallbackId(for normalizedTitle: String) -> Int {
        let cleaned = normalizedTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return -(100_000 + Int(fnv1a64(cleaned) % 1_999_900_001))
    }
}

// MARK: - Playback Descriptor & DB Rows

struct CinemaPlaybackItem: Codable, Equatable, Sendable, Identifiable {
    var mediaType: CinemaMediaType
    var tmdbId: Int?; var imdbId: String?; var malId: Int?
    var title: String; var posterPath: String?; var backdropPath: String?; var overview: String?
    var season: Int; var episode: Int; var totalSeasons: Int?; var totalEpisodes: Int?
    var animeAudio: AnimeAudioTrack?; var startAtSeconds: Double

    init(
        mediaType: CinemaMediaType, tmdbId: Int? = nil, imdbId: String? = nil, malId: Int? = nil,
        title: String, posterPath: String? = nil, backdropPath: String? = nil, overview: String? = nil,
        season: Int = 1, episode: Int = 1, totalSeasons: Int? = nil, totalEpisodes: Int? = nil,
        animeAudio: AnimeAudioTrack? = nil, startAtSeconds: Double = 0
    ) {
        self.mediaType = mediaType; self.tmdbId = tmdbId; self.imdbId = imdbId; self.malId = malId
        self.title = title; self.posterPath = posterPath; self.backdropPath = backdropPath; self.overview = overview
        self.season = max(1, season); self.episode = max(1, episode)
        self.totalSeasons = totalSeasons; self.totalEpisodes = totalEpisodes
        self.animeAudio = animeAudio; self.startAtSeconds = max(0, startAtSeconds)
    }

    var externalId: String {
        if mediaType == .anime, let malId, malId > 0 { return "mal:\(malId)" }
        if let tmdbId, tmdbId != 0 { return "tmdb:\(tmdbId)" }
        if let imdbId, !imdbId.isEmpty { return "imdb:\(imdbId)" }
        return "local:\(CinemaStableHash.negativeTmdbFallbackId(for: title))"
    }

    var id: String { "\(mediaType.rawValue):\(externalId)" }
    var resolvedPosterURL: URL? { Self.resolveImageURL(posterPath, tmdbSize: "w342") }
    var resolvedBackdropURL: URL? { Self.resolveImageURL(backdropPath, tmdbSize: "w500") }

    private static func resolveImageURL(_ rawPath: String?, tmdbSize: String) -> URL? {
        guard let raw = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            guard let url = URL(string: raw) else { return nil }
            if url.host?.lowercased() == "image.tmdb.org", url.path.hasPrefix("/t/p/") {
                let rest = url.path.dropFirst("/t/p/".count)
                if let slashIdx = rest.firstIndex(of: "/") {
                    let filePart = String(rest[slashIdx...])
                    return URL(string: "https://image.tmdb.org/t/p/\(tmdbSize)\(filePart)") ?? url
                }
            }
            return url
        }
        return URL(string: "https://image.tmdb.org/t/p/\(tmdbSize)\(raw)")
    }
}

struct CinemaWatchProgressRow: Codable, Equatable, Sendable, Identifiable {
    let id: String
    var profile: String; var mediaType: String; var externalId: String
    var tmdbId: Int?; var imdbId: String?; var malId: Int?
    var title: String; var posterPath: String?
    var season: Int; var episode: Int; var animeAudio: String?
    var providerId: String; var positionSec: Double; var durationSec: Double
    var completed: Bool; var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, profile, title, season, episode, completed
        case mediaType = "media_type", externalId = "external_id", tmdbId = "tmdb_id", imdbId = "imdb_id"
        case malId = "mal_id", posterPath = "poster_path", animeAudio = "anime_audio"
        case providerId = "provider_id", positionSec = "position_sec", durationSec = "duration_sec"
        case updatedAt = "updated_at"
    }

    var progressFraction: Double { durationSec > 1 ? min(1, max(0, positionSec / durationSec)) : 0 }
    var resolvedMediaType: CinemaMediaType { CinemaMediaType(rawValue: mediaType) ?? .movie }
    var resolvedProvider: EmbedProviderID { EmbedProviderID(rawValue: providerId) ?? .vidfast }
}

struct CinemaWatchSessionRow: Codable, Equatable, Sendable, Identifiable {
    let id: String
    var hostProfile: String; var mediaType: String; var externalId: String
    var tmdbId: Int?; var imdbId: String?; var malId: Int?
    var title: String; var posterPath: String?
    var season: Int; var episode: Int; var animeAudio: String?
    var providerId: String; var positionSec: Double; var isPlaying: Bool
    var status: String; var startedFromCall: Bool; var updatedBy: String
    var createdAt: String?; var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, season, episode, status
        case hostProfile = "host_profile", mediaType = "media_type", externalId = "external_id"
        case tmdbId = "tmdb_id", imdbId = "imdb_id", malId = "mal_id", posterPath = "poster_path"
        case animeAudio = "anime_audio", providerId = "provider_id", positionSec = "position_sec"
        case isPlaying = "is_playing", startedFromCall = "started_from_call"
        case updatedBy = "updated_by", createdAt = "created_at", updatedAt = "updated_at"
    }
}

// MARK: - Realtime Broadcast Packets & Metadata DTOs

struct WatchTogetherPacket: Codable, Equatable, Sendable {
    enum Action {
        static let open = "open", autoOpenCall = "auto_open_call", sync = "sync"
        static let switchProvider = "switch_provider", switchEpisode = "switch_episode"
        static let requestSync = "request_sync", reaction = "reaction", leave = "leave"
    }
    var sessionId: String; var action: String; var mediaType: String; var externalId: String
    var tmdbId: Int?; var imdbId: String?; var malId: Int?; var animeAudio: String?
    var title: String; var posterPath: String?
    var season: Int; var episode: Int; var providerId: String
    var positionSec: Double; var anchorMs: Double; var isPlaying: Bool
    var reactionEmoji: String?; var updatedBy: String; var sentAtMs: Double
}

struct CinemaWatchPresencePacket: Codable, Equatable, Sendable {
    var profile: String; var sessionId: String?; var mediaType: String; var externalId: String
    var title: String; var season: Int; var episode: Int; var providerId: String
    var positionSec: Double; var isPlaying: Bool; var isInWatchTogether: Bool; var updatedAtMs: Double
}

struct TmdbEpisodeItem: Codable, Equatable, Sendable, Identifiable {
    let id: Int; let episodeNumber: Int; let seasonNumber: Int; let name: String
    let overview: String?; let stillPath: String?; let runtime: Int?; let airDate: String?; let voteAverage: Double?
    enum CodingKeys: String, CodingKey {
        case id, name, overview, runtime
        case episodeNumber = "episode_number", seasonNumber = "season_number"
        case stillPath = "still_path", airDate = "air_date", voteAverage = "vote_average"
    }
    var stillURL: URL? { stillPath.flatMap { $0.isEmpty ? nil : URL(string: "https://image.tmdb.org/t/p/w500\($0)") } }
}

struct TmdbSeasonDetail: Codable, Equatable, Sendable, Identifiable {
    let seasonId: Int?; let seasonNumber: Int; let name: String
    let overview: String?; let posterPath: String?; let airDate: String?; let episodes: [TmdbEpisodeItem]
    var id: Int { seasonId ?? seasonNumber }
    enum CodingKeys: String, CodingKey {
        case name, overview, episodes
        case seasonId = "id", seasonNumber = "season_number", posterPath = "poster_path", airDate = "air_date"
    }
}

struct TmdbExternalIds: Codable, Equatable, Sendable {
    let imdbId: String?; let tvdbId: Int?; let wikidataId: String?
    enum CodingKeys: String, CodingKey { case imdbId = "imdb_id", tvdbId = "tvdb_id", wikidataId = "wikidata_id" }
}

struct TmdbVideoItem: Codable, Equatable, Sendable, Identifiable {
    let id: String; let key: String; let name: String; let site: String; let type: String; let official: Bool?
    var youtubeURL: URL? {
        site.lowercased() == "youtube" && !key.isEmpty ? URL(string: "https://www.youtube.com/watch?v=\(key)") : nil
    }
}

struct AnimeSearchItem: Codable, Equatable, Sendable, Identifiable {
    let malId: Int; let title: String; let titleEnglish: String?; let posterUrl: String?
    let episodes: Int?; let score: Double?; let year: Int?; let synopsis: String?; let mediaFormat: String?
    var id: Int { malId }
    var displayTitle: String {
        if let eng = titleEnglish?.trimmingCharacters(in: .whitespacesAndNewlines), !eng.isEmpty { return eng }
        return title
    }
}

// MARK: - Rich Title Detail & Sheet Target

struct CinemaCastMember: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let role: String?
    let photoURL: String?
}

struct CinemaStudioBadge: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let logoURL: URL?
}

struct CinemaTitleDetail: Equatable, Sendable {
    let mediaType: CinemaMediaType
    let tmdbId: Int?
    let imdbId: String?
    let malId: Int?
    let title: String
    let originalTitle: String?
    let tagline: String?
    let posterURL: URL?
    let backdropURL: URL?
    let overview: String?
    let year: Int?
    let releaseDateText: String?
    let statusText: String?
    let rating: Double?
    let ratingSource: String
    let durationText: String?
    let runtimeMinutes: Int?
    let genres: [String]
    let directorOrStudio: String?
    let productionStudios: [CinemaStudioBadge]
    let streamingPlatforms: [CinemaStreamingPlatform]
    let cast: [CinemaCastMember]
    let trailerKey: String?
    let totalSeasons: Int?
    let totalEpisodes: Int?

    init(
        mediaType: CinemaMediaType,
        tmdbId: Int?,
        imdbId: String?,
        malId: Int?,
        title: String,
        originalTitle: String?,
        tagline: String?,
        posterURL: URL?,
        backdropURL: URL?,
        overview: String?,
        year: Int?,
        releaseDateText: String?,
        statusText: String?,
        rating: Double?,
        ratingSource: String,
        durationText: String?,
        runtimeMinutes: Int?,
        genres: [String],
        directorOrStudio: String?,
        productionStudios: [CinemaStudioBadge] = [],
        streamingPlatforms: [CinemaStreamingPlatform] = [],
        cast: [CinemaCastMember],
        trailerKey: String?,
        totalSeasons: Int?,
        totalEpisodes: Int?
    ) {
        self.mediaType = mediaType; self.tmdbId = tmdbId; self.imdbId = imdbId; self.malId = malId
        self.title = title; self.originalTitle = originalTitle; self.tagline = tagline
        self.posterURL = posterURL; self.backdropURL = backdropURL; self.overview = overview
        self.year = year; self.releaseDateText = releaseDateText; self.statusText = statusText
        self.rating = rating; self.ratingSource = ratingSource
        self.durationText = durationText; self.runtimeMinutes = runtimeMinutes
        self.genres = genres; self.directorOrStudio = directorOrStudio
        self.productionStudios = productionStudios; self.streamingPlatforms = streamingPlatforms
        self.cast = cast; self.trailerKey = trailerKey
        self.totalSeasons = totalSeasons; self.totalEpisodes = totalEpisodes
    }
}

struct CinemaDetailTarget: Identifiable, Equatable, Sendable {
    let id: String
    let mediaType: CinemaMediaType
    let tmdbId: Int?
    let malId: Int?
    let title: String
    let posterURL: String?
    let backdropURL: String?
    let overview: String?
    let year: Int?
    let rating: Double?
    let totalEpisodes: Int?
    let durationText: String?
    let studioName: String?
    let platforms: [CinemaStreamingPlatform]

    init(
        mediaType: CinemaMediaType,
        tmdbId: Int? = nil,
        malId: Int? = nil,
        title: String,
        posterURL: String? = nil,
        backdropURL: String? = nil,
        overview: String? = nil,
        year: Int? = nil,
        rating: Double? = nil,
        totalEpisodes: Int? = nil,
        durationText: String? = nil,
        studioName: String? = nil,
        platforms: [CinemaStreamingPlatform] = []
    ) {
        self.mediaType = mediaType
        self.tmdbId = tmdbId
        self.malId = malId
        self.title = title
        self.posterURL = posterURL
        self.backdropURL = backdropURL
        self.overview = overview
        self.year = year
        self.rating = rating
        self.totalEpisodes = totalEpisodes
        self.durationText = durationText
        self.studioName = studioName
        self.platforms = platforms
        if let malId, mediaType == .anime {
            self.id = "anime-mal-\(malId)"
        } else if let tmdbId {
            self.id = "\(mediaType.rawValue)-tmdb-\(tmdbId)"
        } else {
            self.id = "\(mediaType.rawValue)-\(title.lowercased())"
        }
    }

    static func fromAnime(_ item: AnimeSearchItem) -> CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: .anime,
            malId: item.malId,
            title: item.displayTitle,
            posterURL: item.posterUrl,
            overview: item.synopsis,
            year: item.year,
            rating: item.score,
            totalEpisodes: item.episodes
        )
    }
}

// MARK: - Recommendation Item

struct CinemaRecommendationItem: Identifiable, Equatable, Sendable {
    let id: String
    let mediaType: CinemaMediaType
    let tmdbId: Int?
    let malId: Int?
    let title: String
    let posterURL: String?
    let backdropURL: String?
    let overview: String?
    let year: Int?
    let rating: Double?
    let totalEpisodes: Int?
    let reasonTag: String?

    var asDetailTarget: CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: mediaType,
            tmdbId: tmdbId,
            malId: malId,
            title: title,
            posterURL: posterURL,
            backdropURL: backdropURL,
            overview: overview,
            year: year,
            rating: rating,
            totalEpisodes: totalEpisodes
        )
    }

    var asPlaybackItem: CinemaPlaybackItem {
        CinemaPlaybackItem(
            mediaType: mediaType,
            tmdbId: tmdbId,
            malId: malId,
            title: title,
            posterPath: posterURL,
            backdropPath: backdropURL,
            overview: overview,
            season: 1,
            episode: 1,
            totalEpisodes: totalEpisodes,
            animeAudio: mediaType == .anime ? .sub : nil
        )
    }
}

// MARK: - Streaming Platform Catalog (TMDB Networks & Watch Providers)

enum CinemaStreamingPlatform: String, CaseIterable, Identifiable, Sendable {
    case netflix, prime, disney, appleTV, max, paramount, hulu, viu, vidio, crunchyroll

    var id: String { rawValue }

    var label: String {
        switch self {
        case .netflix: return "Netflix"
        case .prime: return "Prime"
        case .disney: return "Disney+"
        case .appleTV: return "Apple TV+"
        case .max: return "Max"
        case .paramount: return "Paramount+"
        case .hulu: return "Hulu"
        case .viu: return "Viu"
        case .vidio: return "Vidio"
        case .crunchyroll: return "Crunchyroll"
        }
    }

    var tvNetworkId: Int {
        switch self {
        case .netflix: return 213
        case .prime: return 1024
        case .disney: return 2739
        case .appleTV: return 2552
        case .max: return 49
        case .paramount: return 4330
        case .hulu: return 453
        case .viu: return 2149
        case .vidio: return 3415
        case .crunchyroll: return 1112
        }
    }

    var watchProviderId: Int {
        switch self {
        case .netflix: return 8
        case .prime: return 119
        case .disney: return 337
        case .appleTV: return 350
        case .max: return 1899
        case .paramount: return 531
        case .hulu: return 15
        case .viu: return 158
        case .vidio: return 489
        case .crunchyroll: return 283
        }
    }

    var preferredRegion: String {
        switch self {
        case .viu, .vidio: return "ID"
        case .hulu, .paramount, .crunchyroll: return "US"
        default: return "ID"
        }
    }

    var minDiscoverVotes: Int {
        switch self {
        case .netflix, .max: return 150
        case .prime, .disney, .appleTV, .paramount, .hulu, .crunchyroll: return 80
        case .viu, .vidio: return 5
        }
    }

    static func match(providerId: Int) -> CinemaStreamingPlatform? {
        switch providerId {
        case 8, 1796: return .netflix
        case 9, 10, 119, 2100: return .prime
        case 337, 390: return .disney
        case 2, 350: return .appleTV
        case 384, 1899: return .max
        case 531, 582, 1853, 2303: return .paramount
        case 15: return .hulu
        case 158: return .viu
        case 489: return .vidio
        case 283, 1968: return .crunchyroll
        default: return nil
        }
    }

    static func match(networkId: Int) -> CinemaStreamingPlatform? {
        allCases.first { $0.tvNetworkId == networkId }
    }

    static func match(name: String) -> CinemaStreamingPlatform? {
        let lower = name.lowercased()
        if lower.contains("netflix") { return .netflix }
        if lower.contains("prime") || lower.contains("amazon") { return .prime }
        if lower.contains("disney") { return .disney }
        if lower.contains("apple tv") { return .appleTV }
        if lower == "hbo" || lower.contains("hbo max") || lower == "max" { return .max }
        if lower.contains("paramount") { return .paramount }
        if lower.contains("hulu") { return .hulu }
        if lower == "viu" || lower.contains("viu ") { return .viu }
        if lower.contains("vidio") { return .vidio }
        if lower.contains("crunchyroll") { return .crunchyroll }
        return nil
    }
}

// MARK: - Native Player Subtitle Style (Authentic Netflix Defaults + Live Customizer) & Media Tracks

enum CinemaSubtitleFont: String, Codable, CaseIterable, Identifiable, Sendable {
    case netflixSans, rounded, serif, mono
    var id: String { rawValue }
    var label: String {
        switch self {
        case .netflixSans: return "Netflix Sans"
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .mono: return "Mono"
        }
    }
}

enum CinemaSubtitleSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case small, medium, large, extraLarge
    var id: String { rawValue }
    var label: String {
        switch self {
        case .small: return AppStrings.t("Kecil", en: "Small")
        case .medium: return AppStrings.t("Sedang", en: "Medium")
        case .large: return AppStrings.t("Besar", en: "Large")
        case .extraLarge: return AppStrings.t("Ekstra", en: "Extra")
        }
    }
    var portraitPoints: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 14
        case .large: return 16.5
        case .extraLarge: return 19
        }
    }
    var landscapePoints: CGFloat {
        switch self {
        case .small: return 15
        case .medium: return 18
        case .large: return 22
        case .extraLarge: return 26
        }
    }
}

enum CinemaSubtitleBackground: String, Codable, CaseIterable, Identifiable, Sendable {
    case dropShadow, outline, translucent, solidBox
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dropShadow: return "Drop Shadow"
        case .outline: return "Outline"
        case .translucent: return AppStrings.t("Transparan", en: "Translucent")
        case .solidBox: return AppStrings.t("Box Hitam", en: "Black Box")
        }
    }
}

enum CinemaSubtitlePosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case bottom, raised, top
    var id: String { rawValue }
    var label: String {
        switch self {
        case .bottom: return AppStrings.t("Bawah", en: "Bottom")
        case .raised: return AppStrings.t("Naik", en: "Raised")
        case .top: return AppStrings.t("Atas", en: "Top")
        }
    }
}

enum CinemaSubtitleColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case white, yellow, cream
    var id: String { rawValue }
    var label: String {
        switch self {
        case .white: return AppStrings.t("Putih", en: "White")
        case .yellow: return AppStrings.t("Kuning", en: "Yellow")
        case .cream: return AppStrings.t("Krem", en: "Cream")
        }
    }
}

struct CinemaSubtitleStyle: Codable, Equatable, Sendable {
    var font: CinemaSubtitleFont = .netflixSans
    var size: CinemaSubtitleSize = .medium
    var background: CinemaSubtitleBackground = .dropShadow
    var position: CinemaSubtitlePosition = .bottom
    var color: CinemaSubtitleColor = .white

    static let netflixDefault = CinemaSubtitleStyle()
    private static let storageKey = "savero_cinema_subtitle_style_v1"

    static func load() -> CinemaSubtitleStyle {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(CinemaSubtitleStyle.self, from: data) else {
            return .netflixDefault
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

struct CinemaMediaTrackOption: Identifiable, Equatable, Sendable {
    let index: Int
    let label: String
    let language: String
    var id: Int { index }
}

// MARK: - Saved Anime Watchlist Item (Stored in shared_media_catalog with kind = "anime")

struct SavedAnimeItem: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var tmdbId: Int // Mirrors malId to satisfy shared_media_catalog identity constraint
    var malId: Int
    var title: String
    var posterUrl: String
    var overview: String?
    var year: Int?
    var score: Double?
    var totalEpisodes: Int?
    var status: String
    var addedBy: String?
    var ratingSavero: Int?
    var ratingSoffie: Int?
    var notes: String?
}

// MARK: - Cinema Comments Row (public.cinema_comments)

struct CinemaCommentRow: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let profile: String
    let mediaType: String
    let externalId: String
    let tmdbId: Int?
    let malId: Int?
    let title: String
    let posterPath: String?
    let backdropPath: String?
    let season: Int?
    let episode: Int?
    let body: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, profile, title, season, episode, body
        case mediaType = "media_type"
        case externalId = "external_id"
        case tmdbId = "tmdb_id"
        case malId = "mal_id"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case createdAt = "created_at"
    }

    var resolvedProfile: CoupleProfile { CoupleProfile(rawValue: profile) ?? .savero }
    var resolvedMediaType: CinemaMediaType { CinemaMediaType(rawValue: mediaType) ?? .movie }

    var episodeTag: String? {
        switch resolvedMediaType {
        case .tv:
            if let s = season, let e = episode, s > 0, e > 0 { return "S\(s):E\(e)" }
            return nil
        case .anime:
            if let e = episode, e > 0 { return "Ep \(e)" }
            return nil
        case .movie:
            return nil
        }
    }

    var asDetailTarget: CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: resolvedMediaType,
            tmdbId: tmdbId,
            malId: malId,
            title: title,
            posterURL: posterPath,
            backdropURL: backdropPath
        )
    }
}

// MARK: - Unified Continue Watching Item (Merges Savero + Soffie with Chibi Indicators)

struct CinemaUnifiedContinueItem: Identifiable, Equatable, Sendable {
    let id: String
    let primaryRow: CinemaWatchProgressRow
    let saveroRow: CinemaWatchProgressRow?
    let soffieRow: CinemaWatchProgressRow?
    let isPartnerLive: Bool

    var hasBothProfiles: Bool { saveroRow != nil && soffieRow != nil }
}
