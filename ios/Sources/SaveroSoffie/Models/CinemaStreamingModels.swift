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
        case .vidfast: return "Server 1"
        case .vidcore: return "Server 2"
        case .vidlink: return "Server 3"
        case .embedwave: return "Server 4"
        case .vidsrcMov: return "Server 5"
        case .vidsrcSh: return "Server 6"
        case .multiembed: return "Server 7"
        case .twoEmbed: return "Server 8"
        }
    }

    var badge: String {
        switch self {
        case .vidfast: return AppStrings.t("Utama • Auto-Save", en: "Primary • Auto-Save")
        case .vidcore: return AppStrings.t("Cepat • Live Sync", en: "Fast • Live Sync")
        case .vidlink: return AppStrings.t("Anime Sub/Dub", en: "Anime Sub/Dub")
        case .embedwave: return AppStrings.t("Multi-Audio • HD", en: "Multi-Audio • HD")
        case .vidsrcMov: return AppStrings.t("Cadangan • HD", en: "Backup • HD")
        case .vidsrcSh: return AppStrings.t("Alternatif • Live Sync", en: "Alternative • Live Sync")
        case .multiembed: return AppStrings.t("Mirror A", en: "Mirror A")
        case .twoEmbed: return AppStrings.t("Mirror B", en: "Mirror B")
        }
    }

    var hasBuiltinSubtitles: Bool {
        switch self {
        case .vidfast, .vidlink, .vidcore, .vidsrcSh: return true
        default: return false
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
        static let buffering = "buffering", ready = "ready", ping = "ping", pong = "pong"
    }
    var sessionId: String; var action: String; var mediaType: String; var externalId: String
    var tmdbId: Int?; var imdbId: String?; var malId: Int?; var animeAudio: String?
    var title: String; var posterPath: String?
    var season: Int; var episode: Int; var providerId: String
    var positionSec: Double; var anchorMs: Double; var isPlaying: Bool
    var isBuffering: Bool?
    var reactionEmoji: String?; var updatedBy: String; var sentAtMs: Double
}

struct CinemaWatchPresencePacket: Codable, Equatable, Sendable {
    var profile: String; var sessionId: String?; var mediaType: String; var externalId: String
    var title: String; var season: Int; var episode: Int; var providerId: String
    var positionSec: Double; var isPlaying: Bool; var isInWatchTogether: Bool; var updatedAtMs: Double
    var isBuffering: Bool?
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
    let qualityLabel: String?
    let latestSeason: Int?
    let latestEpisode: Int?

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
        platforms: [CinemaStreamingPlatform] = [],
        qualityLabel: String? = nil,
        latestSeason: Int? = nil,
        latestEpisode: Int? = nil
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
        self.qualityLabel = qualityLabel
        self.latestSeason = latestSeason
        self.latestEpisode = latestEpisode
        if let malId, mediaType == .anime {
            self.id = "anime-mal-\(malId)"
        } else if let tmdbId {
            self.id = "\(mediaType.rawValue)-tmdb-\(tmdbId)"
        } else {
            self.id = "\(mediaType.rawValue)-\(title.lowercased())"
        }
    }

    var latestEpisodeBadge: String? {
        guard let s = latestSeason, s >= 1, let e = latestEpisode, e >= 1 else { return nil }
        return "Ep Baru · S\(s):E\(e)"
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

struct CinemaVideoQualityOption: Identifiable, Equatable, Hashable, Sendable {
    let height: Int        // 0 = Auto, else 2160 / 1080 / 720 / 480 / 360
    let label: String
    let bandwidth: Int
    var id: Int { height }

    static let autoOption = CinemaVideoQualityOption(height: 0, label: "Auto", bandwidth: 0)

    static let fallbackPresets: [CinemaVideoQualityOption] = [
        .autoOption,
        CinemaVideoQualityOption(height: 1080, label: "1080p", bandwidth: 0),
        CinemaVideoQualityOption(height: 720, label: "720p", bandwidth: 0),
        CinemaVideoQualityOption(height: 480, label: "480p", bandwidth: 0),
        CinemaVideoQualityOption(height: 360, label: "360p", bandwidth: 0)
    ]

    static func labelForHeight(_ h: Int) -> String {
        if h <= 0 { return "Auto" }
        if h >= 2000 { return "4K" }
        if h >= 1350 { return "1440p" }
        if h >= 1000 { return "1080p" }
        if h >= 680 { return "720p" }
        if h >= 440 { return "480p" }
        return "\(h)p"
    }
}

struct CinemaSubtitlePreference: Codable, Equatable, Sendable {
    var languageCode: String       // "id" (default), "en", "ms", etc.
    var preferExternalAPI: Bool    // remembers when user explicitly picked OpenSubtitles API track
    var isDisabled: Bool           // remembers when user explicitly turned subtitles Off

    static let defaultPreference = CinemaSubtitlePreference(
        languageCode: "id",
        preferExternalAPI: false,
        isDisabled: false
    )

    private static let storageKey = "savero_cinema_subtitle_pref_v1"

    static func load() -> CinemaSubtitlePreference {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(CinemaSubtitlePreference.self, from: data) else {
            return .defaultPreference
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

enum CinemaQualityPreferenceStore {
    private static let storageKey = "savero_cinema_preferred_quality_height_v1"

    /// Default is `0` ("Auto"). Persists last height picked by the user (`0`, `1080`, `720`, `480`, `360`).
    static func loadPreferredHeight() -> Int {
        UserDefaults.standard.integer(forKey: storageKey)
    }

    static func savePreferredHeight(_ height: Int) {
        UserDefaults.standard.set(max(0, height), forKey: storageKey)
    }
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
    let videoTimeSec: Double?
    let canonicalTimeSec: Double?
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
        case videoTimeSec = "video_time_sec"
        case canonicalTimeSec = "canonical_time_sec"
        case createdAt = "created_at"
    }

    var resolvedProfile: CoupleProfile { CoupleProfile(rawValue: profile) ?? .savero }
    var resolvedMediaType: CinemaMediaType { CinemaMediaType(rawValue: mediaType) ?? .movie }

    func effectiveVideoSec(subOffset: Double) -> Double? {
        if let c = canonicalTimeSec, c.isFinite, c >= 0 {
            return CinemaLiveChatEngine.canonicalToVideo(c, subOffset: subOffset)
        }
        guard let t = videoTimeSec, t.isFinite, t >= 0 else { return nil }
        return t
    }

    func formattedSceneTime(subOffset: Double) -> String? {
        guard let t = effectiveVideoSec(subOffset: subOffset) else { return nil }
        let total = max(0, Int(t.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    var formattedVideoTime: String? {
        formattedSceneTime(subOffset: 0)
    }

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

// MARK: - Timestamped Floating Chibi Danmaku Message (public.cinema_danmaku_messages)

struct CinemaDanmakuRow: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let profile: String
    let mediaType: String
    let externalId: String
    let season: Int
    let episode: Int
    let videoTimeSec: Double
    let canonicalTimeSec: Double?
    let replyToId: String?
    let replyToProfile: String?
    let replyPreview: String?
    var isPinned: Bool
    let body: String
    let mood: String
    let createdAt: String?

    init(
        id: String,
        profile: String,
        mediaType: String,
        externalId: String,
        season: Int,
        episode: Int,
        videoTimeSec: Double,
        canonicalTimeSec: Double? = nil,
        replyToId: String? = nil,
        replyToProfile: String? = nil,
        replyPreview: String? = nil,
        isPinned: Bool = false,
        body: String,
        mood: String,
        createdAt: String?
    ) {
        self.id = id
        self.profile = profile
        self.mediaType = mediaType
        self.externalId = externalId
        self.season = season
        self.episode = episode
        self.videoTimeSec = videoTimeSec
        self.canonicalTimeSec = canonicalTimeSec
        self.replyToId = replyToId
        self.replyToProfile = replyToProfile
        self.replyPreview = replyPreview
        self.isPinned = isPinned
        self.body = body
        self.mood = mood
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        profile = try c.decode(String.self, forKey: .profile)
        mediaType = try c.decode(String.self, forKey: .mediaType)
        externalId = try c.decode(String.self, forKey: .externalId)
        season = try c.decodeIfPresent(Int.self, forKey: .season) ?? 1
        episode = try c.decodeIfPresent(Int.self, forKey: .episode) ?? 1
        videoTimeSec = try c.decodeIfPresent(Double.self, forKey: .videoTimeSec) ?? 0
        canonicalTimeSec = try c.decodeIfPresent(Double.self, forKey: .canonicalTimeSec)
        replyToId = try c.decodeIfPresent(String.self, forKey: .replyToId)
        replyToProfile = try c.decodeIfPresent(String.self, forKey: .replyToProfile)
        replyPreview = try c.decodeIfPresent(String.self, forKey: .replyPreview)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        body = try c.decode(String.self, forKey: .body)
        mood = try c.decodeIfPresent(String.self, forKey: .mood) ?? "bahagia"
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
    }

    enum CodingKeys: String, CodingKey {
        case id, profile, season, episode, body, mood
        case mediaType = "media_type"
        case externalId = "external_id"
        case videoTimeSec = "video_time_sec"
        case canonicalTimeSec = "canonical_time_sec"
        case replyToId = "reply_to_id"
        case replyToProfile = "reply_to_profile"
        case replyPreview = "reply_preview"
        case isPinned = "is_pinned"
        case createdAt = "created_at"
    }

    var resolvedProfile: CoupleProfile { CoupleProfile(rawValue: profile) ?? .savero }
    var laneIndex: Int { Int(CinemaStableHash.fnv1a64(id) % 5) }

    func effectiveVideoSec(subOffset: Double) -> Double {
        if let c = canonicalTimeSec, c.isFinite, c >= 0 {
            return CinemaLiveChatEngine.canonicalToVideo(c, subOffset: subOffset)
        }
        return max(0, videoTimeSec)
    }
}

// MARK: - 5 Magnetic Anchors, Subtitle Canonical Timeline, Pastel Palette & Bilibili Kinematic Scheduler (V12)

enum LiveChatAnchor: String, Codable, Sendable, CaseIterable, Identifiable {
    case right = "right"
    case left = "left"
    case bottomRight = "bottom_right"
    case bottomLeft = "bottom_left"
    case top = "top"

    var id: String { rawValue }
    var isFloating: Bool { self == .top }
    var isSidePanel: Bool { self == .right || self == .left }
    var isCornerOverlay: Bool { self == .bottomRight || self == .bottomLeft }

    var shortLabel: String {
        switch self {
        case .right: return AppStrings.t("Kanan", en: "Right")
        case .left: return AppStrings.t("Kiri", en: "Left")
        case .bottomRight: return AppStrings.t("IG Kanan", en: "IG Right")
        case .bottomLeft: return AppStrings.t("IG Kiri", en: "IG Left")
        case .top: return AppStrings.t("Melayang", en: "Floating")
        }
    }

    var label: String {
        switch self {
        case .right: return AppStrings.t("Panel Kanan", en: "Right Panel")
        case .left: return AppStrings.t("Panel Kiri", en: "Left Panel")
        case .bottomRight: return AppStrings.t("Kanan Bawah · IG/TikTok", en: "Bottom Right · IG/TikTok")
        case .bottomLeft: return AppStrings.t("Kiri Bawah · IG/TikTok", en: "Bottom Left · IG/TikTok")
        case .top: return AppStrings.t("Atas · Melayang", en: "Top · Floating")
        }
    }
}

struct ScheduledFloatingDanmaku: Identifiable, Sendable {
    let row: CinemaDanmakuRow
    let lane: Int
    let progress: Double
    let topFraction: Double
    var id: String { row.id }
}

enum CinemaLiveChatEngine {
    static func videoToCanonical(_ videoSec: Double, subOffset: Double) -> Double {
        let off = subOffset.isFinite ? subOffset : 0
        let raw = max(0, videoSec) + off
        return raw.isFinite ? (max(0, raw) * 1000.0).rounded() / 1000.0 : 0
    }

    static func canonicalToVideo(_ canonicalSec: Double, subOffset: Double) -> Double {
        let off = subOffset.isFinite ? subOffset : 0
        let raw = max(0, canonicalSec) - off
        return raw.isFinite ? (max(0, raw) * 1000.0).rounded() / 1000.0 : 0
    }

    /// Random per-episode pastel hue (0.0...1.0) guaranteeing 150°–205° separation between Savero & Soffie.
    static func pastelHueFraction(for profile: String, seed: UInt64) -> Double {
        let baseHue = Int(seed % 360)
        let hueDeg: Int
        if profile.caseInsensitiveCompare("savero") == .orderedSame {
            hueDeg = baseHue
        } else if profile.caseInsensitiveCompare("soffie") == .orderedSame {
            let spread = 150 + Int((seed >> 9) % 56)
            hueDeg = (baseHue + spread) % 360
        } else {
            hueDeg = Int(CinemaStableHash.fnv1a64("\(seed):\(profile.lowercased())") % 360)
        }
        return Double(hueDeg) / 360.0
    }

    /// Bilibili Kinematic Time-Space Anti-Overlap Track Scheduler (Upper Safe Band 6%..28%).
    static func scheduleFloatingTracks(
        rows: [CinemaDanmakuRow],
        curSec: Double,
        subOffset: Double,
        speedSec: Double,
        stageWidth: Double,
        laneCount: Int
    ) -> [ScheduledFloatingDanmaku] {
        let lanes = max(2, min(5, laneCount))
        let dur = max(5.0, min(14.0, speedSec))
        let w = max(320.0, stageWidth)
        let gapPx = 34.0

        let candidates: [(CinemaDanmakuRow, Double)] = rows
            .map { ($0, $0.effectiveVideoSec(subOffset: subOffset)) }
            .filter { let age = curSec - $0.1; return age >= -0.30 && age <= dur * 2.5 }
            .sorted { a, b in a.1 == b.1 ? a.0.id < b.0.id : a.1 < b.1 }

        struct LaneSlot { let enterT, exitT, widthPx, vel: Double }
        var trackLast: [LaneSlot?] = Array(repeating: nil, count: lanes)
        var out: [ScheduledFloatingDanmaku] = []

        for (dm, effSec) in candidates {
            let replyChars = dm.replyToProfile.map { $0.count + 2 } ?? 0
            let chars = dm.profile.count + replyChars + dm.body.count + 2
            let widthPx = max(105.0, min(420.0, 32.0 + Double(chars) * 7.8))
            let vel = (w + widthPx) / dur
            let enterT = effSec
            let exitT = enterT + dur

            var chosen: Int? = nil
            for idx in 0..<lanes {
                if let prev = trackLast[idx] {
                    let prevClear = prev.enterT + (prev.widthPx + gapPx) / prev.vel
                    if enterT >= prevClear && exitT >= prev.exitT + (gapPx / vel) {
                        chosen = idx; break
                    }
                } else {
                    chosen = idx; break
                }
            }
            let lane = chosen ?? (0..<lanes).min(by: { a, b in
                let ta = trackLast[a].map { $0.enterT + ($0.widthPx + gapPx) / $0.vel } ?? -.infinity
                let tb = trackLast[b].map { $0.enterT + ($0.widthPx + gapPx) / $0.vel } ?? -.infinity
                return ta < tb
            }) ?? 0

            trackLast[lane] = LaneSlot(enterT: enterT, exitT: exitT, widthPx: widthPx, vel: vel)
            let age = curSec - effSec
            if age >= -0.30 && age <= dur {
                let progress = max(0.0, min(1.0, (age + 0.30) / (dur + 0.30)))
                let step = lanes <= 4 ? 0.056 : 0.048
                let topFrac = 0.06 + Double(lane) * step
                out.append(ScheduledFloatingDanmaku(row: dm, lane: lane, progress: progress, topFraction: topFrac))
            }
        }
        return Array(out.prefix(16))
    }
}

// MARK: - Live Chat Display Modes & History Settings (Parity with Desktop Rust)

enum LiveChatDisplayMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case both = "both"
    case sidePanel = "side_panel"
    case floating = "floating"
    case off = "off"

    var id: String { rawValue }
    var showsFloating: Bool { self == .floating || self == .both }
    var showsSidePanel: Bool { self == .sidePanel || self == .both }

    var label: String {
        switch self {
        case .both: return AppStrings.t("Keduanya", en: "Both")
        case .sidePanel: return AppStrings.t("Panel Kanan", en: "Side Panel")
        case .floating: return AppStrings.t("Melayang", en: "Floating")
        case .off: return AppStrings.t("Mati", en: "Off")
        }
    }
}

enum LiveChatHistoryScope: String, Codable, Sendable, CaseIterable, Identifiable {
    case replaySynced = "replay_synced"
    case allHistory = "all_history"
    case mineOnly = "mine_only"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .replaySynced: return AppStrings.t("Rekaman Live Chat", en: "Live Chat Replay")
        case .allHistory: return AppStrings.t("Semua Riwayat", en: "All History")
        case .mineOnly: return AppStrings.t("Live Chat-ku", en: "My Live Chat")
        }
    }

    var shortLabel: String {
        switch self {
        case .replaySynced: return AppStrings.t("Rekaman", en: "Replay")
        case .allHistory: return AppStrings.t("Semua", en: "All")
        case .mineOnly: return AppStrings.t("Chat-ku", en: "Mine")
        }
    }
}

enum LiveChatAuthorFilter: String, Codable, Sendable, CaseIterable, Identifiable {
    case all = "all"
    case mine = "mine"
    case partner = "partner"
    case sessionOnly = "session_only"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return AppStrings.t("Semua Riwayat", en: "All History")
        case .mine: return AppStrings.t("Milikku Saja", en: "Mine Only")
        case .partner: return AppStrings.t("Pasangan Saja", en: "Partner Only")
        case .sessionOnly: return AppStrings.t("Hanya Sesi Ini", en: "This Session")
        }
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

// MARK: - Server-Synced Recently Added (public.cinema_recently_added)

struct CinemaRecentlyAddedRow: Codable, Identifiable, Equatable, Sendable {
    let mediaType: String
    let tmdbId: Int
    let title: String
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let titledBackdropURL: String?
    let logoURL: String?
    let releaseYear: Int
    let voteAverage: Double?
    let genreIds: [Int]?
    let qualityLabel: String?
    let latestSeason: Int?
    let latestEpisode: Int?

    var id: String { "\(mediaType)-\(tmdbId)" }

    enum CodingKeys: String, CodingKey {
        case title, overview
        case mediaType = "media_type"
        case tmdbId = "tmdb_id"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case titledBackdropURL = "titled_backdrop_url"
        case logoURL = "logo_url"
        case releaseYear = "release_year"
        case voteAverage = "vote_average"
        case genreIds = "genre_ids"
        case qualityLabel = "quality_label"
        case latestSeason = "latest_season"
        case latestEpisode = "latest_episode"
    }

    var resolvedMediaType: CinemaMediaType { CinemaMediaType(rawValue: mediaType) ?? .movie }

    var latestEpisodeBadge: String? {
        guard let s = latestSeason, s >= 1, let e = latestEpisode, e >= 1 else { return nil }
        return "Ep Baru · S\(s):E\(e)"
    }

    var isExplicitCam: Bool {
        qualityLabel?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "cam"
    }

    var resolvedBackdropOrPosterURL: URL? {
        if let titled = titledBackdropURL, let u = URL(string: titled) { return u }
        if let bp = backdropPath, !bp.isEmpty {
            return bp.hasPrefix("http") ? URL(string: bp) : URL(string: "https://image.tmdb.org/t/p/w500\(bp)")
        }
        if let pp = posterPath, !pp.isEmpty {
            return pp.hasPrefix("http") ? URL(string: pp) : URL(string: "https://image.tmdb.org/t/p/w342\(pp)")
        }
        return nil
    }

    var asDetailTarget: CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: resolvedMediaType,
            tmdbId: tmdbId,
            title: title,
            posterURL: posterPath,
            backdropURL: titledBackdropURL ?? backdropPath,
            overview: overview,
            year: releaseYear,
            rating: voteAverage,
            qualityLabel: qualityLabel,
            latestSeason: latestSeason,
            latestEpisode: latestEpisode
        )
    }
}

// MARK: - Live Indonesian Theatrical Catalog & TIX ID Deep Link (public.cinema_theatrical_id)

struct CinemaTheatricalEntry: Codable, Identifiable, Equatable, Sendable {
    static let tixSemarangHomeURL = URL(string: "https://app.tix.id/home?city_id=973818514206887936")!

    let tmdbId: Int
    let title: String
    let originalTitle: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDateId: String?
    let earliestDigitalDate: String?
    let hasDigitalProvider: Bool
    let likelyCam: Bool
    let qualityLabel: String
    let tixUrl: String?
    let tixTitle: String?
    let syncedAt: String?

    var id: Int { tmdbId }

    enum CodingKeys: String, CodingKey {
        case title
        case tmdbId = "tmdb_id"
        case originalTitle = "original_title"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDateId = "release_date_id"
        case earliestDigitalDate = "earliest_digital_date"
        case hasDigitalProvider = "has_digital_provider"
        case likelyCam = "likely_cam"
        case qualityLabel = "quality_label"
        case tixUrl = "tix_url"
        case tixTitle = "tix_title"
        case syncedAt = "synced_at"
    }

    var effectiveTixURL: URL {
        if let raw = tixUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           raw.hasPrefix("https://"),
           let u = URL(string: raw) {
            return u
        }
        return Self.tixSemarangHomeURL
    }
}

// MARK: - Shared 1-Row Last-Write-Wins Subtitle Sync Record (public.cinema_subtitle_sync)

struct CinemaSubtitleSyncRecord: Codable, Equatable, Sendable {
    let mediaType: String
    let externalId: String
    let season: Int
    let episode: Int
    let providerId: String
    let subtitleMode: String
    let subtitleSource: String
    let subtitleTrackId: String?
    let subtitleUrl: String?
    let subtitleLabel: String?
    let subtitleLang: String
    let subtitleFingerprint: String
    let offsetSec: Double
    let scale: Double
    let syncOrigin: String
    let updatedBy: String
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case season, episode, scale
        case mediaType = "media_type"
        case externalId = "external_id"
        case providerId = "provider_id"
        case subtitleMode = "subtitle_mode"
        case subtitleSource = "subtitle_source"
        case subtitleTrackId = "subtitle_track_id"
        case subtitleUrl = "subtitle_url"
        case subtitleLabel = "subtitle_label"
        case subtitleLang = "subtitle_lang"
        case subtitleFingerprint = "subtitle_fingerprint"
        case offsetSec = "offset_sec"
        case syncOrigin = "sync_origin"
        case updatedBy = "updated_by"
        case updatedAt = "updated_at"
    }

    var badgeLabel: String {
        let originLabel: String
        switch syncOrigin {
        case "ai": originLabel = "AI Sync"
        case "alass": originLabel = "Auto VTT"
        default: originLabel = "Manual"
        }
        return "Tersimpan · \(originLabel) (\(updatedBy))"
    }
}

// MARK: - Manual Subtitle Offset Parser & Deterministic Fingerprint (Exact Parity with Desktop Rust)

enum CinemaSubtitleTimingParser {
    static let maxOffsetSec: Double = 60.0

    static func parseManualOffset(_ raw: String) -> Double? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .lowercased()
        guard !trimmed.isEmpty else { return nil }
        let isMs: Bool
        let numPart: String
        if trimmed.hasSuffix("ms") {
            isMs = true
            numPart = String(trimmed.dropLast(2))
        } else if trimmed.hasSuffix("detik") {
            isMs = false
            numPart = String(trimmed.dropLast(5))
        } else if trimmed.hasSuffix("s") {
            isMs = false
            numPart = String(trimmed.dropLast(1))
        } else {
            isMs = false
            numPart = trimmed
        }
        let compact = numPart.filter { !$0.isWhitespace }
        guard let parsed = Double(compact), parsed.isFinite else { return nil }
        let secs = isMs ? (parsed / 1000.0) : parsed
        let clamped = max(-maxOffsetSec, min(maxOffsetSec, secs))
        let rounded = (clamped * 1000.0).rounded() / 1000.0
        return abs(rounded) < 0.0005 ? 0.0 : rounded
    }

    static func formatOffsetMs(_ seconds: Double) -> String {
        let clean = (seconds.isFinite && abs(seconds) >= 0.0005)
            ? max(-maxOffsetSec, min(maxOffsetSec, seconds))
            : 0.0
        if clean > 0 { return String(format: "+%.3fs", clean) }
        if clean < 0 { return String(format: "%.3fs", clean) }
        return "0.000s"
    }

    /// Deterministic 8-hex-char FNV-1a 32-bit fingerprint matching Desktop Rust `compute_subtitle_fingerprint`.
    static func computeFingerprint(_ cues: [CinemaSubtitleCue]) -> String {
        var hash: UInt32 = 0x811c9dc5
        func feed(_ bytes: [UInt8]) {
            for b in bytes {
                hash ^= UInt32(b)
                hash = hash &* 0x01000193
            }
        }
        var taken = 0
        for cue in cues {
            let trimmed = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty
                || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))
                || (trimmed.hasPrefix("(") && trimmed.hasSuffix(")"))
                || (trimmed.hasPrefix("♪") && trimmed.hasSuffix("♪")) {
                continue
            }
            let norm = String(trimmed.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(24))
            if norm.count < 3 { continue }
            var qStart = Int64((cue.start * 10.0).rounded()).littleEndian
            let qBytes = withUnsafeBytes(of: &qStart) { Array($0) }
            feed(qBytes)
            feed([58]) // ":"
            feed(Array(norm.utf8))
            feed([124]) // "|"
            taken += 1
            if taken >= 5 { break }
        }
        return String(format: "%08x", hash)
    }
}
