import Foundation

// MARK: - 4-Layer Accurate Skip Intro / Recap / Credits / Preview Engine

enum MediaSegmentKind: String, Codable, Equatable, Hashable, Sendable {
    case recap, intro, credits, preview

    var skipButtonLabel: String {
        switch self {
        case .recap: return AppStrings.t("Lewati Rekap", en: "Skip Recap")
        case .intro: return AppStrings.t("Lewati Intro", en: "Skip Intro")
        case .credits: return AppStrings.t("Lewati Credits", en: "Skip Credits")
        case .preview: return AppStrings.t("Lewati Cuplikan", en: "Skip Preview")
        }
    }
}

enum SkipSegmentSource: String, Codable, Equatable, Sendable {
    case theIntroDb, aniSkip, subtitleDialogueEnd, streamEnd, none
}

struct MediaSegment: Codable, Equatable, Sendable {
    let startSec: Double
    let endSec: Double?
}

struct ActiveSkipPrompt: Equatable, Sendable {
    let kind: MediaSegmentKind
    let label: String
    let targetSec: Double
    let remainingSec: Double
    let segmentDurationSec: Double

    var progressFraction: Double {
        guard segmentDurationSec > 0.5 else { return 0 }
        let elapsed = segmentDurationSec - remainingSec
        return min(1, max(0, elapsed / segmentDurationSec))
    }
}

struct MediaSkipSegments: Codable, Equatable, Sendable {
    var source: SkipSegmentSource = .none
    var recap: [MediaSegment] = []
    var intro: [MediaSegment] = []
    var credits: [MediaSegment] = []
    var preview: [MediaSegment] = []

    static let empty = MediaSkipSegments()

    var isEmpty: Bool {
        recap.isEmpty && intro.isEmpty && credits.isEmpty && preview.isEmpty
    }

    func activeSkipPrompt(
        currentSec: Double,
        durationSec: Double,
        subOffsetSec: Double
    ) -> ActiveSkipPrompt? {
        guard currentSec.isFinite, currentSec >= 0 else { return nil }
        let shift = Self.sanitizeOffset(subOffsetSec)

        let groups: [(MediaSegmentKind, [MediaSegment])] = [
            (.recap, recap),
            (.intro, intro),
            (.preview, preview)
        ]

        for (kind, list) in groups {
            for seg in list {
                let start = max(0, seg.startSec - shift)
                let end: Double
                if let e = seg.endSec {
                    end = max(start, e - shift)
                } else if durationSec > start + 2.0 {
                    end = durationSec
                } else {
                    continue
                }
                guard end - start >= 4.0 else { continue }
                if currentSec >= max(0, start - 0.5), currentSec < end - 2.2 {
                    let target = durationSec > 0 ? min(end, max(0, durationSec - 1.0)) : end
                    return ActiveSkipPrompt(
                        kind: kind,
                        label: kind.skipButtonLabel,
                        targetSec: target,
                        remainingSec: max(0, end - currentSec),
                        segmentDurationSec: max(1, end - start)
                    )
                }
            }
        }
        return nil
    }

    func effectiveCreditsStartSec(
        durationSec: Double,
        subOffsetSec: Double,
        subCues: [CinemaSubtitleCue]
    ) -> (startSec: Double, source: SkipSegmentSource)? {
        let shift = Self.sanitizeOffset(subOffsetSec)
        let floorSec: Double
        if durationSec > 300 {
            floorSec = durationSec * 0.78
        } else if durationSec > 60 {
            floorSec = durationSec * 0.62
        } else {
            floorSec = 300
        }

        if !credits.isEmpty {
            var best: Double?
            for seg in credits {
                let adjStart = max(0, seg.startSec - shift)
                let isTerminal = adjStart >= floorSec && (
                    seg.endSec == nil
                    || durationSec <= 60
                    || (seg.endSec.map { ($0 - shift) >= durationSec - 45.0 } ?? false)
                )
                guard isTerminal else { continue }
                if durationSec > 60, adjStart >= durationSec - 1.5 { continue }
                best = best.map { max($0, adjStart) } ?? adjStart
            }
            if let best {
                return (best, source)
            }
        }

        if let subStart = Self.inferCreditsStartFromSubtitles(
            cues: subCues,
            durationSec: durationSec,
            subOffsetSec: shift
        ), subStart >= floorSec {
            return (subStart, .subtitleDialogueEnd)
        }

        if durationSec.isFinite, durationSec >= 60 {
            return (max(0, durationSec - 3.0), .streamEnd)
        }
        return nil
    }

    static func inferCreditsStartFromSubtitles(
        cues: [CinemaSubtitleCue],
        durationSec: Double,
        subOffsetSec: Double
    ) -> Double? {
        guard cues.count >= 15, durationSec.isFinite, durationSec >= 180 else { return nil }
        let shift = sanitizeOffset(subOffsetSec)
        for cue in cues.reversed() {
            if isNonDialogueTailCue(cue.text) { continue }
            let endVideoSec = cue.end - shift
            let tail = durationSec - endVideoSec
            let frac = endVideoSec / durationSec
            if (0.82...0.985).contains(frac), (15.0...260.0).contains(tail) {
                let trigger = min(endVideoSec + 6.0, durationSec - 4.0)
                if trigger > durationSec * 0.75 { return trigger }
            }
            break
        }
        return nil
    }

    private static func isNonDialogueTailCue(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty { return true }
        let skipTokens = [
            "♪", "♫", "opensubtitles", "subtitles by", "synced by",
            "translated by", "terjemahan", "diterjemahkan", "http://", "https://", "www."
        ]
        if skipTokens.contains(where: { lower.contains($0) }) { return true }
        let stripped = lower.trimmingCharacters(in: CharacterSet(charactersIn: "[]()- \n\r"))
        return stripped.isEmpty
            || stripped.contains("music")
            || stripped.contains("musik")
            || stripped.contains("theme song")
            || stripped.contains("ending")
            || stripped.contains("credits")
            || stripped.contains("lagu")
    }

    private static func sanitizeOffset(_ raw: Double) -> Double {
        raw.isFinite ? min(15.0, max(-15.0, raw)) : 0
    }
}

// MARK: - Critic Reviews (Rotten Tomatoes + Metacritic + IMDb + Wikipedia + TMDB)

struct TmdbUserReview: Codable, Equatable, Identifiable, Sendable {
    let author: String
    let rating: Double?
    let content: String
    let createdAt: String?

    var id: String { "\(author)-\(createdAt ?? String(content.prefix(24)))" }

    enum CodingKeys: String, CodingKey {
        case author, rating, content
        case createdAt = "created_at"
    }
}

struct CinemaCriticReviews: Codable, Equatable, Sendable {
    let mediaType: String
    let tmdbId: Int
    let imdbId: String?
    let rottenTomatoesPct: Int?
    let rottenTomatoesCriticsCertified: Bool?
    let rottenTomatoesAudiencePct: Int?
    let rottenTomatoesAudienceCertified: Bool?
    let metacriticScore: Int?
    let imdbRating: Double?
    let wikipediaUrl: String?
    let wikipediaSummary: String?
    let tmdbReviews: [TmdbUserReview]
    let fetchedAt: String?

    enum CodingKeys: String, CodingKey {
        case mediaType = "media_type"
        case tmdbId = "tmdb_id"
        case imdbId = "imdb_id"
        case rottenTomatoesPct = "rotten_tomatoes_pct"
        case rottenTomatoesCriticsCertified = "rotten_tomatoes_critics_certified"
        case rottenTomatoesAudiencePct = "rotten_tomatoes_audience_pct"
        case rottenTomatoesAudienceCertified = "rotten_tomatoes_audience_certified"
        case metacriticScore = "metacritic_score"
        case imdbRating = "imdb_rating"
        case wikipediaUrl = "wikipedia_url"
        case wikipediaSummary = "wikipedia_summary"
        case tmdbReviews = "tmdb_reviews"
        case fetchedAt = "fetched_at"
    }

    var hasAnyScore: Bool {
        rottenTomatoesPct != nil || rottenTomatoesAudiencePct != nil || metacriticScore != nil || imdbRating != nil
    }

    var hasAnyContent: Bool {
        hasAnyScore || (wikipediaSummary?.isEmpty == false) || !tmdbReviews.isEmpty
    }

    var isCertifiedFresh: Bool {
        guard let pct = rottenTomatoesPct else { return false }
        return (rottenTomatoesCriticsCertified ?? false) || pct >= 85
    }

    var isVerifiedHot: Bool {
        guard let pct = rottenTomatoesAudiencePct else { return false }
        return (rottenTomatoesAudienceCertified ?? false) || pct >= 90
    }
}

// MARK: - Anime Filler & Canon Filter

enum AnimeFillerKind: String, Codable, Equatable, Hashable, Sendable {
    case canon, mixed, filler, recap

    var shortLabel: String {
        switch self {
        case .canon: return "Canon"
        case .mixed: return "Mixed"
        case .filler: return "Filler"
        case .recap: return "Recap"
        }
    }

    var isSkippableFiller: Bool {
        self == .filler || self == .recap
    }
}

struct AnimeEpisodeFillerEntry: Codable, Equatable, Sendable {
    let episodeNumber: Int
    let seasonNumber: Int?
    var kind: AnimeFillerKind
    let title: String?

    enum CodingKeys: String, CodingKey {
        case episodeNumber = "episode_number"
        case seasonNumber = "season_number"
        case kind, title
    }
}

struct CinemaAnimeFillerData: Codable, Equatable, Sendable {
    let tmdbId: Int
    let malIds: [Int]
    let source: String
    var episodes: [AnimeEpisodeFillerEntry]
    var canonCount: Int
    var fillerCount: Int
    var mixedCount: Int
    var recapCount: Int
    let fetchedAt: String?

    enum CodingKeys: String, CodingKey {
        case tmdbId = "tmdb_id"
        case malIds = "mal_ids"
        case source, episodes
        case canonCount = "canon_count"
        case fillerCount = "filler_count"
        case mixedCount = "mixed_count"
        case recapCount = "recap_count"
        case fetchedAt = "fetched_at"
    }

    mutating func recomputeCounts() {
        var c = 0, f = 0, m = 0, r = 0
        for ep in episodes {
            switch ep.kind {
            case .canon: c += 1
            case .filler: f += 1
            case .mixed: m += 1
            case .recap: r += 1
            }
        }
        canonCount = c
        fillerCount = f
        mixedCount = m
        recapCount = r
    }

    func kind(forSeason season: Int, episode: Int) -> AnimeFillerKind? {
        if let exact = episodes.first(where: { $0.seasonNumber == season && $0.episodeNumber == episode }) {
            return exact.kind
        }
        if let abs = episodes.first(where: { $0.seasonNumber == nil && $0.episodeNumber == episode }) {
            return abs.kind
        }
        return nil
    }
}

// MARK: - Picture, Aspect Ratio & Audio DSP Presets

enum PictureZoomPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, fill, zoom110, stretch
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "Normal"
        case .fill: return AppStrings.t("Isi Layar", en: "Fill")
        case .zoom110: return "Zoom 110%"
        case .stretch: return "Stretch"
        }
    }
}

enum SoundPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal, dialogueBoost, nightMode
    var id: String { rawValue }
    var label: String {
        switch self {
        case .normal: return "Normal"
        case .dialogueBoost: return AppStrings.t("Dialog Jernih", en: "Dialogue Boost")
        case .nightMode: return AppStrings.t("Mode Malam", en: "Night Mode")
        }
    }
    var bridgeKey: String {
        switch self {
        case .normal: return "normal"
        case .dialogueBoost: return "dialogue_boost"
        case .nightMode: return "night_mode"
        }
    }
}

struct PlayerPictureAudioConfig: Codable, Equatable, Sendable {
    var zoomPreset: PictureZoomPreset = .off
    var brightness: Double = 1.0
    var contrast: Double = 1.0
    var saturation: Double = 1.0
    var soundPreset: SoundPreset = .normal
    var volumeBoostPct: Int = 100

    static let `default` = PlayerPictureAudioConfig()
    private static let storageKey = "savero_player_picture_audio_v1"

    var isModified: Bool { self != .default }

    static func load() -> PlayerPictureAudioConfig {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(PlayerPictureAudioConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - Double Subtitle Position

enum SecondarySubtitlePosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case topCenter, stackedAbovePrimary
    var id: String { rawValue }
    var label: String {
        switch self {
        case .topCenter: return AppStrings.t("Atas Layar", en: "Top Screen")
        case .stackedAbovePrimary: return AppStrings.t("Di Atas Utama", en: "Above Primary")
        }
    }
}

// MARK: - Exclusive Show Themes (Harry Potter / Hogwarts Houses)

enum ShowThemeKind: String, Codable, Equatable, Sendable {
    case harryPotter = "harry-potter"

    static let harryPotterSeriesTmdbId = 224_377
    static let harryPotterMovieTmdbIds: Set<Int> = [671, 672, 673, 674, 675, 767, 12_444, 12_445]

    static func detect(
        mediaType: CinemaMediaType,
        tmdbId: Int?,
        title: String,
        collectionName: String? = nil
    ) -> ShowThemeKind? {
        if let tid = tmdbId {
            if mediaType != .movie && tid == harryPotterSeriesTmdbId { return .harryPotter }
            if mediaType == .movie && harryPotterMovieTmdbIds.contains(tid) { return .harryPotter }
        }
        if let col = collectionName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           col.contains("harry potter") {
            return .harryPotter
        }
        let lc = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lc == "harry potter" || lc.hasPrefix("harry potter ") {
            return .harryPotter
        }
        return nil
    }
}

enum HogwartsHouse: String, Codable, CaseIterable, Identifiable, Sendable {
    case classic, gryffindor, slytherin, ravenclaw, hufflepuff
    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: return "Hogwarts"
        case .gryffindor: return "Gryffindor"
        case .slytherin: return "Slytherin"
        case .ravenclaw: return "Ravenclaw"
        case .hufflepuff: return "Hufflepuff"
        }
    }

    var dormLocation: String {
        switch self {
        case .classic: return "Great Hall (Klasik)"
        case .gryffindor: return "Menara Gryffindor"
        case .slytherin: return "Ruang Bawah Tanah"
        case .ravenclaw: return "Menara Ravenclaw"
        case .hufflepuff: return "Basement Dapur"
        }
    }

    var mottoID: String {
        switch self {
        case .classic: return "Draco Dormiens Nunquam Titillandus"
        case .gryffindor: return "Keberanian & Tekad"
        case .slytherin: return "Ambisi & Kecerdikan"
        case .ravenclaw: return "Kebijaksanaan & Nalar"
        case .hufflepuff: return "Kesetiaan & Dedikasi"
        }
    }

    var accentHex: String {
        switch self {
        case .classic: return "#D4AF37"
        case .gryffindor: return "#D99B38"
        case .slytherin: return "#34A87E"
        case .ravenclaw: return "#CE9350"
        case .hufflepuff: return "#EAB308"
        }
    }

    var secondaryHex: String {
        switch self {
        case .classic: return "#8B6914"
        case .gryffindor: return "#7F1D1D"
        case .slytherin: return "#0F3D2E"
        case .ravenclaw: return "#1E3A5F"
        case .hufflepuff: return "#713F12"
        }
    }

    var sfSymbol: String {
        switch self {
        case .classic: return "sparkles"
        case .gryffindor: return "flame.fill"
        case .slytherin: return "leaf.fill"
        case .ravenclaw: return "bird.fill"
        case .hufflepuff: return "shield.fill"
        }
    }

    private static let storageKey = "savero_hogwarts_house_v1"

    static func load() -> HogwartsHouse {
        guard let raw = UserDefaults.standard.string(forKey: storageKey),
              let parsed = HogwartsHouse(rawValue: raw) else {
            return .classic
        }
        return parsed
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }
}

// MARK: - Mood Micro-Genres (Curated Couple Discover Shortcuts)

struct CinemaMoodPreset: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let subtitle: String
    let symbol: String
    let mediaType: CinemaMediaType
    let genreIds: [Int]
    let sortBy: String
    let minRating: Double

    static let curated: [CinemaMoodPreset] = [
        CinemaMoodPreset(
            id: "romantis",
            label: "Romantis",
            subtitle: "Hangat & manis buat berdua",
            symbol: "heart.fill",
            mediaType: .movie,
            genreIds: [10749, 18],
            sortBy: "vote_average.desc",
            minRating: 7.0
        ),
        CinemaMoodPreset(
            id: "ketawa",
            label: "Ketawa Bareng",
            subtitle: "Komedi ringan pelepas penat",
            symbol: "face.smiling.fill",
            mediaType: .movie,
            genreIds: [35],
            sortBy: "popularity.desc",
            minRating: 6.5
        ),
        CinemaMoodPreset(
            id: "tegang",
            label: "Tegang",
            subtitle: "Thriller & misteri bikin deg-degan",
            symbol: "bolt.fill",
            mediaType: .movie,
            genreIds: [53, 9648],
            sortBy: "popularity.desc",
            minRating: 6.8
        ),
        CinemaMoodPreset(
            id: "fantasi",
            label: "Fantasi & Sci-Fi",
            subtitle: "Dunia magis & petualangan epik",
            symbol: "sparkles",
            mediaType: .movie,
            genreIds: [14, 878],
            sortBy: "popularity.desc",
            minRating: 6.8
        ),
        CinemaMoodPreset(
            id: "baper",
            label: "Serial Baper",
            subtitle: "Drama & romansa serial terbaik",
            symbol: "film.stack.fill",
            mediaType: .tv,
            genreIds: [18],
            sortBy: "vote_average.desc",
            minRating: 7.5
        ),
        CinemaMoodPreset(
            id: "anime-seru",
            label: "Anime Seru",
            subtitle: "Animasi penuh aksi & emosi",
            symbol: "wand.and.stars",
            mediaType: .tv,
            genreIds: [16],
            sortBy: "popularity.desc",
            minRating: 7.2
        )
    ]
}

// MARK: - Complete ISO-639 Language Display Name & Zero-Confusion Subtitle Helpers

enum CinemaLanguageHelper {
    static func displayName(for codeOrLabel: String) -> String {
        let cleaned = codeOrLabel
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        let base = cleaned.split(separator: "-").first.map(String.init) ?? cleaned
        switch base {
        case "id", "ind", "indonesian", "bahasa indonesia": return "Bahasa Indonesia"
        case "en", "eng", "english": return "English"
        case "ms", "msa", "may", "malay", "bahasa melayu": return "Bahasa Melayu"
        case "ja", "jpn", "japanese": return "日本語 (Jepang)"
        case "ko", "kor", "korean": return "한국어 (Korea)"
        case "zh", "zho", "chi", "chinese": return "中文 (Mandarin)"
        case "es", "spa", "spanish": return "Español (Spanyol)"
        case "fr", "fre", "fra", "french": return "Français (Prancis)"
        case "de", "ger", "deu", "german": return "Deutsch (Jerman)"
        case "ar", "ara", "arabic": return "العربية (Arab)"
        case "th", "tha", "thai": return "ไทย (Thailand)"
        case "vi", "vie", "vietnamese": return "Tiếng Việt (Vietnam)"
        case "pt", "por", "portuguese", "br", "pob": return "Português (Portugis)"
        case "it", "ita", "italian": return "Italiano (Italia)"
        case "ru", "rus", "russian": return "Русский (Rusia)"
        case "hi", "hin", "hindi": return "हिन्दी (Hindi)"
        case "tr", "tur", "turkish": return "Türkçe (Turki)"
        case "nl", "dut", "nld", "dutch": return "Nederlands (Belanda)"
        case "pl", "pol", "polish": return "Polski (Polandia)"
        case "sv", "swe", "swedish": return "Svenska (Swedia)"
        case "tl", "tgl", "fil", "tagalog": return "Tagalog (Filipina)"
        default:
            return base.isEmpty ? "Lainnya" : base.uppercased()
        }
    }

    static func canonicalCode(for raw: String) -> String {
        let lc = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "_", with: "-")
        let base = lc.split(separator: "-").first.map(String.init) ?? lc
        switch base {
        case "ind", "id", "indonesian": return "id"
        case "eng", "en", "english": return "en"
        case "msa", "may", "ms", "malay": return "ms"
        case "jpn", "ja", "japanese": return "ja"
        case "kor", "ko", "korean": return "ko"
        case "zho", "chi", "zh", "chinese": return "zh"
        case "spa", "es", "spanish": return "es"
        case "fra", "fre", "fr", "french": return "fr"
        case "deu", "ger", "de", "german": return "de"
        case "ara", "ar", "arabic": return "ar"
        case "tha", "th", "thai": return "th"
        case "vie", "vi", "vietnamese": return "vi"
        case "por", "pt", "pob", "br", "portuguese": return "pt"
        case "ita", "it", "italian": return "it"
        case "rus", "ru", "russian": return "ru"
        case "hin", "hi", "hindi": return "hi"
        case "tur", "tr", "turkish": return "tr"
        case "nld", "dut", "nl", "dutch": return "nl"
        case "pol", "pl", "polish": return "pl"
        case "swe", "sv", "swedish": return "sv"
        case "tgl", "fil", "tl", "tagalog": return "tl"
        default: return base
        }
    }
}

enum CinemaSubtitleSyncHelper {
    /// Positive offset makes subtitles appear LATER (`lookupTime = currentTime - offset`).
    /// Wait: match Desktop & iOS lookup convention!
    /// On iOS `CinemaWatchStore`: `adjusted = currentTime + offset` — wait, let's check both signs carefully!
    /// We will verify `CinemaWatchStore.swift`'s exact sign convention before wiring buttons.
    static func formatOffsetSigned(_ seconds: Double) -> String {
        if abs(seconds) < 0.005 { return "0.000s" }
        return String(format: "%+.3fs", seconds)
    }

    static func formatTimestampShort(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    static func nearbyDialogueCues(
        in cues: [CinemaSubtitleCue],
        around cueTimeSec: Double,
        windowSec: Double = 35.0,
        limit: Int = 7
    ) -> [CinemaSubtitleCue] {
        guard !cues.isEmpty else { return [] }
        let lo = max(0, cueTimeSec - windowSec)
        let hi = cueTimeSec + windowSec
        let candidates = cues.filter { $0.start >= lo && $0.start <= hi }
        if candidates.count <= limit { return candidates }
        let sortedByProximity = candidates.sorted {
            abs($0.start - cueTimeSec) < abs($1.start - cueTimeSec)
        }
        return Array(sortedByProximity.prefix(limit)).sorted { $0.start < $1.start }
    }

    static func buildCandidateCuesWindow(
        from cues: [CinemaSubtitleCue],
        around videoSec: Double,
        radiusSec: Double = 75.0,
        maxCount: Int = 110
    ) -> [CinemaSubtitleCue] {
        guard !cues.isEmpty else { return [] }
        let lo = max(0, videoSec - radiusSec)
        let hi = videoSec + radiusSec
        let filtered = cues.filter { $0.end >= lo && $0.start <= hi }
        if filtered.count <= maxCount { return filtered }
        let nearest = filtered.sorted { abs($0.start - videoSec) < abs($1.start - videoSec) }
        return Array(nearest.prefix(maxCount)).sorted { $0.start < $1.start }
    }
}
