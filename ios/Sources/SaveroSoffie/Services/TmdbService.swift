import Foundation

enum TmdbMediaKind: String, CaseIterable, Identifiable, Sendable {
    case movie = "movie"
    case tv = "tv"
    case person = "person"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .movie: return "Film"
        case .tv: return "Serial"
        case .person: return "Aktor"
        }
    }
}

struct TmdbSearchItem: Codable, Identifiable, Sendable {
    let id: Int
    let title: String?
    let name: String?
    let originalTitle: String?
    let originalName: String?
    let releaseDate: String?
    let firstAirDate: String?
    let posterPath: String?
    let profilePath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let overview: String?
    let knownForDepartment: String?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview
        case originalTitle = "original_title"
        case originalName = "original_name"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case posterPath = "poster_path"
        case profilePath = "profile_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case knownForDepartment = "known_for_department"
    }

    var displayTitle: String {
        if let orig = originalTitle, !orig.isEmpty, TmdbTitleGuard.isLatinScript(orig) {
            return orig
        }
        if let origName = originalName, !origName.isEmpty, TmdbTitleGuard.isLatinScript(origName) {
            return origName
        }
        return title ?? name ?? originalTitle ?? originalName ?? "Tanpa judul"
    }

    var year: Int? {
        let raw = releaseDate ?? firstAirDate ?? ""
        guard raw.count >= 4 else { return nil }
        return Int(raw.prefix(4))
    }

    var imageURL: String {
        let path = posterPath ?? profilePath
        guard let path, !path.isEmpty else { return "" }
        return "https://image.tmdb.org/t/p/w500\(path)"
    }

    var backdropURL: String? {
        guard let backdropPath, !backdropPath.isEmpty else { return nil }
        return "https://image.tmdb.org/t/p/w780\(backdropPath)"
    }
}

private struct TmdbSearchResponse: Codable, Sendable {
    let results: [TmdbSearchItem]?
}

private struct TmdbGenre: Codable, Sendable {
    let id: Int
    let name: String
}

private struct TmdbMovieDetailResponse: Codable, Sendable {
    let id: Int
    let title: String?
    let originalTitle: String?
    let releaseDate: String?
    let posterPath: String?
    let backdropPath: String?
    let runtime: Int?
    let overview: String?
    let voteAverage: Double?
    let genres: [TmdbGenre]?

    enum CodingKeys: String, CodingKey {
        case id, title, runtime, overview, genres
        case originalTitle = "original_title"
        case releaseDate = "release_date"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
    }
}

private struct TmdbTvDetailResponse: Codable, Sendable {
    let id: Int
    let name: String?
    let originalName: String?
    let posterPath: String?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let overview: String?
    let voteAverage: Double?

    enum CodingKeys: String, CodingKey {
        case id, name, overview
        case originalName = "original_name"
        case posterPath = "poster_path"
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
        case voteAverage = "vote_average"
    }
}

private struct TmdbPersonDetailResponse: Codable, Sendable {
    let id: Int
    let name: String
    let profilePath: String?
    let knownForDepartment: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case profilePath = "profile_path"
        case knownForDepartment = "known_for_department"
    }
}

struct TmdbSeasonSummary: Codable, Equatable, Sendable, Identifiable {
    let id: Int
    let seasonNumber: Int
    let name: String
    let episodeCount: Int
    let posterPath: String?
    let airDate: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case seasonNumber = "season_number"
        case episodeCount = "episode_count"
        case posterPath = "poster_path"
        case airDate = "air_date"
    }
}

struct TmdbMovieExtended: Codable, Equatable, Sendable {
    let tmdbId: Int
    let title: String
    let imdbId: String?
    let trailerKey: String?
    let videos: [TmdbVideoItem]
    let runtime: Int?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
}

struct TmdbTvExtended: Codable, Equatable, Sendable {
    let tmdbId: Int
    let title: String
    let imdbId: String?
    let trailerKey: String?
    let videos: [TmdbVideoItem]
    let numberOfSeasons: Int
    let numberOfEpisodes: Int
    let seasons: [TmdbSeasonSummary]
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
}

private struct TmdbVideoListResponse: Codable, Sendable {
    let results: [TmdbVideoItem]?
}

private struct TmdbMovieExtendedResponse: Codable, Sendable {
    let id: Int
    let title: String?
    let originalTitle: String?
    let imdbId: String?
    let runtime: Int?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let externalIds: TmdbExternalIds?
    let videos: TmdbVideoListResponse?

    enum CodingKeys: String, CodingKey {
        case id, title, runtime, overview, videos
        case originalTitle = "original_title"
        case imdbId = "imdb_id"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case externalIds = "external_ids"
    }
}

private struct TmdbTvExtendedResponse: Codable, Sendable {
    let id: Int
    let name: String?
    let originalName: String?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let seasons: [TmdbSeasonSummary]?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let externalIds: TmdbExternalIds?
    let videos: TmdbVideoListResponse?

    enum CodingKeys: String, CodingKey {
        case id, name, seasons, overview, videos
        case originalName = "original_name"
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case externalIds = "external_ids"
    }
}

// MARK: - Rich Detail Response DTOs

private struct TmdbLocalizedOverviewResponse: Codable, Sendable {
    let overview: String?
    let tagline: String?
}

private struct TmdbCastEntry: Codable, Sendable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, character
        case profilePath = "profile_path"
    }
}

private struct TmdbCrewEntry: Codable, Sendable {
    let id: Int
    let name: String
    let job: String?
    let department: String?
}

private struct TmdbCreditsResponse: Codable, Sendable {
    let cast: [TmdbCastEntry]?
    let crew: [TmdbCrewEntry]?
}

private struct TmdbNamedEntity: Codable, Sendable {
    let id: Int?
    let name: String
    let logoPath: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case logoPath = "logo_path"
    }
}

private struct TmdbWatchProviderEntry: Codable, Sendable {
    let providerId: Int
    let providerName: String
    let logoPath: String?

    enum CodingKeys: String, CodingKey {
        case providerId = "provider_id"
        case providerName = "provider_name"
        case logoPath = "logo_path"
    }
}

private struct TmdbWatchProviderRegion: Codable, Sendable {
    let flatrate: [TmdbWatchProviderEntry]?
    let free: [TmdbWatchProviderEntry]?
    let ads: [TmdbWatchProviderEntry]?
}

private struct TmdbWatchProvidersResponse: Codable, Sendable {
    let results: [String: TmdbWatchProviderRegion]?
}

private struct TmdbEpisodeRuntimeRef: Codable, Sendable {
    let runtime: Int?
}

private struct TmdbMovieRichResponse: Codable, Sendable {
    let id: Int
    let title: String?
    let originalTitle: String?
    let tagline: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let status: String?
    let runtime: Int?
    let voteAverage: Double?
    let imdbId: String?
    let genres: [TmdbGenre]?
    let productionCompanies: [TmdbNamedEntity]?
    let externalIds: TmdbExternalIds?
    let videos: TmdbVideoListResponse?
    let credits: TmdbCreditsResponse?
    let watchProviders: TmdbWatchProvidersResponse?

    enum CodingKeys: String, CodingKey {
        case id, title, tagline, overview, status, runtime, genres, videos, credits
        case originalTitle = "original_title"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case voteAverage = "vote_average"
        case imdbId = "imdb_id"
        case productionCompanies = "production_companies"
        case externalIds = "external_ids"
        case watchProviders = "watch/providers"
    }
}

private struct TmdbTvRichResponse: Codable, Sendable {
    let id: Int
    let name: String?
    let originalName: String?
    let tagline: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let firstAirDate: String?
    let status: String?
    let episodeRunTime: [Int]?
    let lastEpisodeToAir: TmdbEpisodeRuntimeRef?
    let nextEpisodeToAir: TmdbEpisodeRuntimeRef?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let seasons: [TmdbSeasonSummary]?
    let voteAverage: Double?
    let genres: [TmdbGenre]?
    let createdBy: [TmdbNamedEntity]?
    let networks: [TmdbNamedEntity]?
    let productionCompanies: [TmdbNamedEntity]?
    let externalIds: TmdbExternalIds?
    let videos: TmdbVideoListResponse?
    let credits: TmdbCreditsResponse?
    let watchProviders: TmdbWatchProvidersResponse?

    enum CodingKeys: String, CodingKey {
        case id, name, tagline, overview, status, seasons, genres, networks, videos, credits
        case originalName = "original_name"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case firstAirDate = "first_air_date"
        case episodeRunTime = "episode_run_time"
        case lastEpisodeToAir = "last_episode_to_air"
        case nextEpisodeToAir = "next_episode_to_air"
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
        case voteAverage = "vote_average"
        case createdBy = "created_by"
        case productionCompanies = "production_companies"
        case externalIds = "external_ids"
        case watchProviders = "watch/providers"
    }
}

// MARK: - Recommendation Candidate & Private DTOs

struct TmdbRecommendationCandidate: Equatable, Sendable {
    let id: Int
    let title: String
    let originalTitle: String?
    let posterPath: String?
    let backdropPath: String?
    let overview: String?
    let releaseDate: String?
    let voteAverage: Double
    let voteCount: Int
    let popularity: Double
    let genreIds: [Int]
    let mediaType: CinemaMediaType

    var posterURL: String? {
        guard let posterPath, !posterPath.isEmpty else { return nil }
        return "https://image.tmdb.org/t/p/w500\(posterPath)"
    }

    var backdropURL: String? {
        guard let backdropPath, !backdropPath.isEmpty else { return nil }
        return "https://image.tmdb.org/t/p/w780\(backdropPath)"
    }

    var year: Int? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return Int(releaseDate.prefix(4))
    }

    func toRecommendationItem(reasonTag: String?) -> CinemaRecommendationItem {
        CinemaRecommendationItem(
            id: "\(mediaType.rawValue)-tmdb-\(id)",
            mediaType: mediaType,
            tmdbId: id,
            malId: nil,
            title: title,
            posterURL: posterURL,
            backdropURL: backdropURL,
            overview: overview,
            year: year,
            rating: voteAverage > 0 ? (voteAverage * 10).rounded() / 10 : nil,
            totalEpisodes: nil,
            reasonTag: reasonTag
        )
    }
}

enum TmdbGenreCatalog {
    static func genreIds(from names: [String]) -> Set<Int> {
        let map: [String: [Int]] = [
            "action": [28, 10759], "aksi": [28, 10759], "adventure": [12, 10759], "petualangan": [12, 10759],
            "action & adventure": [10759, 28, 12], "aksi & petualangan": [10759, 28, 12],
            "animation": [16], "animasi": [16], "comedy": [35], "komedi": [35],
            "crime": [80], "kejahatan": [80], "documentary": [99], "dokumenter": [99],
            "drama": [18], "family": [10751], "keluarga": [10751], "fantasy": [14, 10765], "fantasi": [14, 10765],
            "history": [36], "sejarah": [36], "horror": [27], "horor": [27], "music": [10402], "musik": [10402],
            "mystery": [9648], "misteri": [9648], "romance": [10749], "romansa": [10749],
            "science fiction": [878, 10765], "cerita fiksi": [878, 10765], "sci-fi & fantasy": [10765, 878, 14],
            "thriller": [53], "cerita seru": [53], "war": [10752, 10768], "perang": [10752, 10768],
            "war & politics": [10768, 10752], "western": [37], "barat": [37], "kids": [10762]
        ]
        var out: Set<Int> = []
        for raw in names {
            if let ids = map[raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] { out.formUnion(ids) }
        }
        return out
    }

    static func expandEquivalents(_ ids: Set<Int>) -> Set<Int> {
        var out = ids
        if ids.contains(28) || ids.contains(12) { out.insert(10759) }
        if ids.contains(10759) { out.formUnion([28, 12]) }
        if ids.contains(878) || ids.contains(14) { out.insert(10765) }
        if ids.contains(10765) { out.formUnion([878, 14]) }
        if ids.contains(10752) { out.insert(10768) }
        if ids.contains(10768) { out.insert(10752) }
        return out
    }

    static func compactTag(for id: Int) -> String? {
        switch id {
        case 28, 10759: return AppStrings.t("Aksi", en: "Action")
        case 12: return AppStrings.t("Petualangan", en: "Adventure")
        case 16: return AppStrings.t("Animasi", en: "Animation")
        case 35: return AppStrings.t("Komedi", en: "Comedy")
        case 80: return AppStrings.t("Kriminal", en: "Crime")
        case 99: return AppStrings.t("Dokumenter", en: "Docu")
        case 18: return "Drama"
        case 10751: return AppStrings.t("Keluarga", en: "Family")
        case 14: return AppStrings.t("Fantasi", en: "Fantasy")
        case 36: return AppStrings.t("Sejarah", en: "History")
        case 27: return AppStrings.t("Horor", en: "Horror")
        case 10402: return AppStrings.t("Musik", en: "Music")
        case 9648: return AppStrings.t("Misteri", en: "Mystery")
        case 10749: return AppStrings.t("Romansa", en: "Romance")
        case 878, 10765: return "Sci-Fi"
        case 53: return "Thriller"
        case 10752, 10768: return AppStrings.t("Perang", en: "War")
        case 37: return "Western"
        case 10762: return AppStrings.t("Anak", en: "Kids")
        default: return nil
        }
    }
}

private struct TmdbRecommendationRawItem: Decodable, Sendable {
    let id: Int
    let title: String?
    let name: String?
    let originalTitle: String?
    let originalName: String?
    let posterPath: String?
    let backdropPath: String?
    let overview: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let genreIds: [Int]?
    let adult: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, popularity, adult
        case originalTitle = "original_title"
        case originalName = "original_name"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case genreIds = "genre_ids"
    }
}

private struct TmdbRecommendationListResponse: Decodable, Sendable {
    let results: [TmdbRecommendationRawItem]?
}

private struct TmdbGenreOnlyResponse: Decodable, Sendable {
    let genres: [TmdbGenre]?
}

enum TmdbError: LocalizedError {
    case missingApiKey
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .missingApiKey: return "Kunci TMDB API belum terpasang"
        case .badStatus(let code): return "TMDB mengembalikan status \(code)"
        }
    }
}

enum TmdbTitleGuard {
    /// Returns true if the title uses Latin characters (keeps original English/Indonesian titles intact;
    /// falls back to international English title for non-Latin scripts like Japanese/Korean — NEVER Indonesian translation).
    static func isLatinScript(_ value: String) -> Bool {
        var letterCount = 0
        for scalar in value.unicodeScalars {
            if CharacterSet.letters.contains(scalar) {
                letterCount += 1
                let v = scalar.value
                let isLatin = (v <= 0x024F) || (v >= 0x1E00 && v <= 0x1EFF)
                if !isLatin { return false }
            }
        }
        return letterCount > 0
    }

    static func resolveUntranslated(
        preferred: String? = nil,
        original: String?,
        englishFallback: String
    ) -> String {
        if let pref = preferred?.trimmingCharacters(in: .whitespacesAndNewlines), !pref.isEmpty {
            return pref
        }
        if let orig = original?.trimmingCharacters(in: .whitespacesAndNewlines),
           !orig.isEmpty,
           isLatinScript(orig) {
            return orig
        }
        return englishFallback
    }
}

actor TmdbService {
    static let shared = TmdbService()

    private let base = "https://api.themoviedb.org/3"
    private var searchCache: [String: (items: [TmdbSearchItem], expiry: Date)] = [:]
    private var movieExtendedCache: [Int: (value: TmdbMovieExtended, expiry: Date)] = [:]
    private var tvExtendedCache: [Int: (value: TmdbTvExtended, expiry: Date)] = [:]
    private var seasonCache: [String: (value: TmdbSeasonDetail, expiry: Date)] = [:]
    private var movieRichCache: [Int: (value: CinemaTitleDetail, expiry: Date)] = [:]
    private var tvRichCache: [Int: (value: CinemaTitleDetail, expiry: Date)] = [:]
    private var recommendationCache: [String: (items: [TmdbRecommendationCandidate], expiry: Date)] = [:]
    private var genreIdCache: [String: (ids: [Int], expiry: Date)] = [:]

    private func makeURL(path: String, language: String = "en-US", queryItems: [URLQueryItem]) throws -> URL {
        let key = AppConfig.tmdbApiKey
        guard !key.isEmpty else { throw TmdbError.missingApiKey }
        guard var comps = URLComponents(string: base + path) else { throw URLError(.badURL) }
        var items = [
            URLQueryItem(name: "api_key", value: key),
            URLQueryItem(name: "language", value: language)
        ]
        items.append(contentsOf: queryItems)
        comps.queryItems = items
        guard let url = comps.url else { throw URLError(.badURL) }
        return url
    }

    private func fetch<T: Decodable & Sendable>(path: String, language: String = "en-US", queryItems: [URLQueryItem] = []) async throws -> T {
        let url = try makeURL(path: path, language: language, queryItems: queryItems)
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw TmdbError.badStatus(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func fetchOptional<T: Decodable & Sendable>(
        path: String,
        language: String = "en-US",
        queryItems: [URLQueryItem] = []
    ) async -> T? {
        try? await fetch(path: path, language: language, queryItems: queryItems)
    }

    func search(kind: TmdbMediaKind, query: String) async throws -> [TmdbSearchItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let cacheKey = "\(kind.rawValue):\(trimmed.lowercased())"
        if let hit = searchCache[cacheKey], hit.expiry > Date() {
            return hit.items
        }
        let resp: TmdbSearchResponse = try await fetch(
            path: "/search/\(kind.rawValue)",
            language: "en-US",
            queryItems: [
                URLQueryItem(name: "query", value: trimmed),
                URLQueryItem(name: "include_adult", value: "false"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        let items = resp.results ?? []
        searchCache[cacheKey] = (items, Date().addingTimeInterval(60 * 30))
        return items
    }

    func trending(kind: TmdbMediaKind) async throws -> [TmdbSearchItem] {
        let cacheKey = "trending:\(kind.rawValue)"
        if let hit = searchCache[cacheKey], hit.expiry > Date() {
            return hit.items
        }
        let resp: TmdbSearchResponse = try await fetch(path: "/trending/\(kind.rawValue)/week", language: "en-US")
        let items = Array((resp.results ?? []).prefix(12))
        searchCache[cacheKey] = (items, Date().addingTimeInterval(60 * 60))
        return items
    }

    func fetchMovieItem(
        from item: TmdbSearchItem,
        status: String,
        addedBy: String,
        preferredTitle: String? = nil
    ) async -> MovieItem {
        // Fetch id-ID solely for Indonesian synopsis & genres; NEVER use translated movie titles!
        if let detail: TmdbMovieDetailResponse = try? await fetch(path: "/movie/\(item.id)", language: "id-ID") {
            let year = detail.releaseDate.flatMap { $0.count >= 4 ? Int($0.prefix(4)) : nil } ?? item.year
            let idOverview = detail.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalOverview = (idOverview?.isEmpty == false) ? idOverview : item.overview
            let finalTitle = TmdbTitleGuard.resolveUntranslated(
                preferred: preferredTitle,
                original: detail.originalTitle,
                englishFallback: item.displayTitle
            )
            return MovieItem(
                id: "tmdb-\(detail.id)",
                tmdbId: detail.id,
                title: finalTitle,
                year: year,
                posterUrl: detail.posterPath.map { "https://image.tmdb.org/t/p/w500\($0)" } ?? item.imageURL,
                backdropUrl: detail.backdropPath.map { "https://image.tmdb.org/t/p/w780\($0)" } ?? item.backdropURL,
                genres: detail.genres?.map(\.name),
                durationMinutes: detail.runtime,
                overview: finalOverview,
                tmdbRating: detail.voteAverage.map { ($0 * 10).rounded() / 10 } ?? item.voteAverage,
                status: status,
                addedBy: addedBy,
                watchedDate: status == "together" ? JakartaDate.todayString() : nil,
                ratingSavero: nil,
                ratingSoffie: nil,
                notes: nil
            )
        }
        let fallbackTitle = TmdbTitleGuard.resolveUntranslated(
            preferred: preferredTitle,
            original: item.originalTitle,
            englishFallback: item.displayTitle
        )
        return MovieItem(
            id: "tmdb-\(item.id)",
            tmdbId: item.id,
            title: fallbackTitle,
            year: item.year,
            posterUrl: item.imageURL,
            backdropUrl: item.backdropURL,
            genres: nil,
            durationMinutes: nil,
            overview: item.overview,
            tmdbRating: item.voteAverage.map { ($0 * 10).rounded() / 10 },
            status: status,
            addedBy: addedBy,
            watchedDate: status == "together" ? JakartaDate.todayString() : nil,
            ratingSavero: nil,
            ratingSoffie: nil,
            notes: nil
        )
    }

    func fetchTvSeriesItem(from item: TmdbSearchItem, status: String = "watching") async -> TvSeriesItem {
        if let detail: TmdbTvDetailResponse = try? await fetch(path: "/tv/\(item.id)", language: "id-ID") {
            let idOverview = detail.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalOverview = (idOverview?.isEmpty == false) ? idOverview : item.overview
            let finalTitle = TmdbTitleGuard.resolveUntranslated(
                original: detail.originalName,
                englishFallback: item.displayTitle
            )
            return TvSeriesItem(
                id: "series-tmdb-\(detail.id)",
                tmdbId: detail.id,
                title: finalTitle,
                posterUrl: detail.posterPath.map { "https://image.tmdb.org/t/p/w500\($0)" } ?? item.imageURL,
                totalSeasons: detail.numberOfSeasons ?? 1,
                totalEpisodes: detail.numberOfEpisodes ?? 12,
                watchedEpisodes: 0,
                watchedEpisodeKeys: [],
                overview: finalOverview,
                tmdbRating: detail.voteAverage.map { ($0 * 10).rounded() / 10 } ?? item.voteAverage,
                status: status
            )
        }
        return TvSeriesItem(
            id: "series-tmdb-\(item.id)",
            tmdbId: item.id,
            title: item.displayTitle,
            posterUrl: item.imageURL,
            totalSeasons: 1,
            totalEpisodes: 12,
            watchedEpisodes: 0,
            watchedEpisodeKeys: [],
            overview: item.overview,
            tmdbRating: item.voteAverage.map { ($0 * 10).rounded() / 10 },
            status: status
        )
    }

    func fetchActorItem(from item: TmdbSearchItem, likedBy: String) async -> ActorItem {
        if let detail: TmdbPersonDetailResponse = try? await fetch(path: "/person/\(item.id)") {
            return ActorItem(
                id: "actor-tmdb-\(detail.id)",
                tmdbId: detail.id,
                name: detail.name,
                photoUrl: detail.profilePath.map { "https://image.tmdb.org/t/p/w500\($0)" } ?? item.imageURL,
                knownFor: detail.knownForDepartment ?? item.knownForDepartment,
                likedBy: likedBy
            )
        }
        return ActorItem(
            id: "actor-tmdb-\(item.id)",
            tmdbId: item.id,
            name: item.displayTitle,
            photoUrl: item.imageURL,
            knownFor: item.knownForDepartment,
            likedBy: likedBy
        )
    }

    // MARK: - Extended Details (External IDs, YouTube Trailers, Real TV Seasons & Episodes)

    func fetchMovieExtended(tmdbId: Int) async -> TmdbMovieExtended? {
        guard tmdbId > 0 else { return nil }
        let now = Date()
        if let hit = movieExtendedCache[tmdbId], hit.expiry > now {
            return hit.value
        }
        guard let resp: TmdbMovieExtendedResponse = try? await fetch(
            path: "/movie/\(tmdbId)",
            language: "en-US",
            queryItems: [URLQueryItem(name: "append_to_response", value: "external_ids,videos")]
        ) else {
            return nil
        }
        let videos = resp.videos?.results ?? []
        let resolvedTitle = TmdbTitleGuard.resolveUntranslated(
            original: resp.originalTitle,
            englishFallback: resp.title ?? resp.originalTitle ?? "Untitled"
        )
        let extended = TmdbMovieExtended(
            tmdbId: resp.id,
            title: resolvedTitle,
            imdbId: resp.externalIds?.imdbId ?? resp.imdbId,
            trailerKey: Self.selectBestYouTubeTrailerKey(from: videos),
            videos: videos,
            runtime: resp.runtime,
            overview: resp.overview,
            posterPath: resp.posterPath,
            backdropPath: resp.backdropPath,
            voteAverage: resp.voteAverage
        )
        movieExtendedCache[tmdbId] = (extended, now.addingTimeInterval(60 * 30))
        return extended
    }

    func fetchTvExtended(tmdbId: Int) async -> TmdbTvExtended? {
        guard tmdbId > 0 else { return nil }
        let now = Date()
        if let hit = tvExtendedCache[tmdbId], hit.expiry > now {
            return hit.value
        }
        guard let resp: TmdbTvExtendedResponse = try? await fetch(
            path: "/tv/\(tmdbId)",
            language: "en-US",
            queryItems: [URLQueryItem(name: "append_to_response", value: "external_ids,videos")]
        ) else {
            return nil
        }
        let videos = resp.videos?.results ?? []
        let resolvedTitle = TmdbTitleGuard.resolveUntranslated(
            original: resp.originalName,
            englishFallback: resp.name ?? resp.originalName ?? "Untitled"
        )
        let extended = TmdbTvExtended(
            tmdbId: resp.id,
            title: resolvedTitle,
            imdbId: resp.externalIds?.imdbId,
            trailerKey: Self.selectBestYouTubeTrailerKey(from: videos),
            videos: videos,
            numberOfSeasons: resp.numberOfSeasons ?? max(1, (resp.seasons ?? []).filter { $0.seasonNumber > 0 }.count),
            numberOfEpisodes: resp.numberOfEpisodes ?? 0,
            seasons: resp.seasons ?? [],
            overview: resp.overview,
            posterPath: resp.posterPath,
            backdropPath: resp.backdropPath,
            voteAverage: resp.voteAverage
        )
        tvExtendedCache[tmdbId] = (extended, now.addingTimeInterval(60 * 30))
        return extended
    }

    func fetchTvSeason(tvId: Int, seasonNumber: Int) async -> TmdbSeasonDetail? {
        guard tvId > 0, seasonNumber >= 0 else { return nil }
        let cacheKey = "\(tvId):\(seasonNumber)"
        let now = Date()
        if let hit = seasonCache[cacheKey], hit.expiry > now {
            return hit.value
        }
        guard let detail: TmdbSeasonDetail = try? await fetch(
            path: "/tv/\(tvId)/season/\(seasonNumber)",
            language: "en-US"
        ) else {
            return nil
        }
        seasonCache[cacheKey] = (detail, now.addingTimeInterval(60 * 30))
        return detail
    }

    // MARK: - Rich Title Details (Synopsis, Cast, Crew, Duration, Genres, Trailer)

    func fetchMovieRichDetail(tmdbId: Int) async -> CinemaTitleDetail? {
        guard tmdbId > 0 else { return nil }
        let now = Date()
        if let hit = movieRichCache[tmdbId], hit.expiry > now {
            return hit.value
        }

        async let enTask: TmdbMovieRichResponse? = fetchOptional(
            path: "/movie/\(tmdbId)",
            language: "en-US",
            queryItems: [URLQueryItem(name: "append_to_response", value: "external_ids,videos,credits,watch/providers")]
        )
        async let idTask: TmdbLocalizedOverviewResponse? = fetchOptional(
            path: "/movie/\(tmdbId)",
            language: "id-ID"
        )
        let (enResp, idResp) = await (enTask, idTask)
        guard let resp = enResp else { return nil }

        let resolvedTitle = TmdbTitleGuard.resolveUntranslated(
            original: resp.originalTitle,
            englishFallback: resp.title ?? resp.originalTitle ?? "Untitled"
        )
        let originalTitle = Self.distinctOriginalTitle(resp.originalTitle, resolvedTitle: resolvedTitle)
        let overview = Self.nonEmpty(idResp?.overview) ?? Self.nonEmpty(resp.overview)
        let tagline = Self.nonEmpty(resp.tagline) ?? Self.nonEmpty(idResp?.tagline)
        let runtime = resp.runtime.flatMap { $0 > 0 ? $0 : nil }
        let genres = (resp.genres ?? []).map(\.name).filter { !$0.isEmpty }
        let directors = Self.uniqueNames(
            (resp.credits?.crew ?? [])
                .filter { $0.job?.lowercased() == "director" }
                .map(\.name),
            limit: 3
        )
        let cast = Self.mapCast(resp.credits?.cast ?? [], limit: 12)
        let studios = Self.mapStudios(resp.productionCompanies ?? [], limit: 4)
        let platforms = Self.extractPlatforms(watchProviders: resp.watchProviders, networks: [])
        let imdbId = Self.nonEmpty(resp.externalIds?.imdbId) ?? Self.nonEmpty(resp.imdbId)
        let detail = CinemaTitleDetail(
            mediaType: .movie,
            tmdbId: resp.id,
            imdbId: imdbId,
            malId: nil,
            title: resolvedTitle,
            originalTitle: originalTitle,
            tagline: tagline,
            posterURL: Self.tmdbImageURL(resp.posterPath, size: "w500"),
            backdropURL: Self.tmdbImageURL(resp.backdropPath, size: "w780"),
            overview: overview,
            year: Self.extractYear(from: resp.releaseDate),
            releaseDateText: Self.formatYMDDate(resp.releaseDate),
            statusText: Self.localizeTmdbStatus(resp.status),
            rating: Self.cleanRating(resp.voteAverage),
            ratingSource: "TMDB",
            durationText: Self.formatMovieDuration(runtime),
            runtimeMinutes: runtime,
            genres: genres,
            directorOrStudio: directors.isEmpty ? nil : directors.joined(separator: ", "),
            productionStudios: studios,
            streamingPlatforms: platforms,
            cast: cast,
            trailerKey: Self.selectBestYouTubeTrailerKey(from: resp.videos?.results ?? []),
            totalSeasons: nil,
            totalEpisodes: nil
        )
        movieRichCache[tmdbId] = (detail, now.addingTimeInterval(60 * 30))
        let movieGenreIds = (resp.genres ?? []).map(\.id)
        if !movieGenreIds.isEmpty {
            genreIdCache["movie:\(tmdbId)"] = (movieGenreIds, now.addingTimeInterval(60 * 30))
        }
        return detail
    }

    func fetchTvRichDetail(tmdbId: Int) async -> CinemaTitleDetail? {
        guard tmdbId > 0 else { return nil }
        let now = Date()
        if let hit = tvRichCache[tmdbId], hit.expiry > now {
            return hit.value
        }

        async let enTask: TmdbTvRichResponse? = fetchOptional(
            path: "/tv/\(tmdbId)",
            language: "en-US",
            queryItems: [URLQueryItem(name: "append_to_response", value: "external_ids,videos,credits,watch/providers")]
        )
        async let idTask: TmdbLocalizedOverviewResponse? = fetchOptional(
            path: "/tv/\(tmdbId)",
            language: "id-ID"
        )
        let (enResp, idResp) = await (enTask, idTask)
        guard let resp = enResp else { return nil }

        let resolvedTitle = TmdbTitleGuard.resolveUntranslated(
            original: resp.originalName,
            englishFallback: resp.name ?? resp.originalName ?? "Untitled"
        )
        let originalTitle = Self.distinctOriginalTitle(resp.originalName, resolvedTitle: resolvedTitle)
        let overview = Self.nonEmpty(idResp?.overview) ?? Self.nonEmpty(resp.overview)
        let tagline = Self.nonEmpty(resp.tagline) ?? Self.nonEmpty(idResp?.tagline)
        let episodeRuntime = resp.episodeRunTime?.first(where: { $0 > 0 })
            ?? resp.lastEpisodeToAir?.runtime.flatMap { $0 > 0 ? $0 : nil }
            ?? resp.nextEpisodeToAir?.runtime.flatMap { $0 > 0 ? $0 : nil }
        let fallbackSeasons = (resp.seasons ?? []).filter { $0.seasonNumber > 0 }.count
        let totalSeasons = resp.numberOfSeasons.flatMap { $0 > 0 ? $0 : nil }
            ?? (fallbackSeasons > 0 ? fallbackSeasons : nil)
        let totalEpisodes = resp.numberOfEpisodes.flatMap { $0 > 0 ? $0 : nil }
        let genres = (resp.genres ?? []).map(\.name).filter { !$0.isEmpty }

        let creators = Self.uniqueNames((resp.createdBy ?? []).map(\.name), limit: 3)
        let execProducers = creators.isEmpty
            ? Self.uniqueNames(
                (resp.credits?.crew ?? [])
                    .filter { $0.job?.lowercased() == "executive producer" }
                    .map(\.name),
                limit: 2
            )
            : []
        let networks = (creators.isEmpty && execProducers.isEmpty)
            ? Self.uniqueNames((resp.networks ?? []).map(\.name), limit: 2)
            : []
        let leadCredits = !creators.isEmpty ? creators : (!execProducers.isEmpty ? execProducers : networks)
        let cast = Self.mapCast(resp.credits?.cast ?? [], limit: 12)
        let studios = Self.mapStudios((resp.networks ?? []) + (resp.productionCompanies ?? []), limit: 4)
        let platforms = Self.extractPlatforms(watchProviders: resp.watchProviders, networks: resp.networks ?? [])

        let detail = CinemaTitleDetail(
            mediaType: .tv,
            tmdbId: resp.id,
            imdbId: Self.nonEmpty(resp.externalIds?.imdbId),
            malId: nil,
            title: resolvedTitle,
            originalTitle: originalTitle,
            tagline: tagline,
            posterURL: Self.tmdbImageURL(resp.posterPath, size: "w500"),
            backdropURL: Self.tmdbImageURL(resp.backdropPath, size: "w780"),
            overview: overview,
            year: Self.extractYear(from: resp.firstAirDate),
            releaseDateText: Self.formatYMDDate(resp.firstAirDate),
            statusText: Self.localizeTmdbStatus(resp.status),
            rating: Self.cleanRating(resp.voteAverage),
            ratingSource: "TMDB",
            durationText: Self.formatTvDuration(
                episodeMinutes: episodeRuntime,
                seasons: totalSeasons,
                episodes: totalEpisodes
            ),
            runtimeMinutes: episodeRuntime,
            genres: genres,
            directorOrStudio: leadCredits.isEmpty ? nil : leadCredits.joined(separator: ", "),
            productionStudios: studios,
            streamingPlatforms: platforms,
            cast: cast,
            trailerKey: Self.selectBestYouTubeTrailerKey(from: resp.videos?.results ?? []),
            totalSeasons: totalSeasons,
            totalEpisodes: totalEpisodes
        )
        tvRichCache[tmdbId] = (detail, now.addingTimeInterval(60 * 30))
        let tvGenreIds = (resp.genres ?? []).map(\.id)
        if !tvGenreIds.isEmpty {
            genreIdCache["tv:\(tmdbId)"] = (tvGenreIds, now.addingTimeInterval(60 * 30))
        }
        return detail
    }

    // MARK: - Recommendations, Similar & Genre Lookups (30m TTL)

    func fetchMovieRecommendations(tmdbId: Int) async -> [TmdbRecommendationCandidate] {
        guard tmdbId > 0 else { return [] }
        return await fetchRecommendationList(
            cacheKey: "movie-rec:\(tmdbId)",
            path: "/movie/\(tmdbId)/recommendations",
            mediaType: .movie
        )
    }

    func fetchMovieSimilar(tmdbId: Int) async -> [TmdbRecommendationCandidate] {
        guard tmdbId > 0 else { return [] }
        return await fetchRecommendationList(
            cacheKey: "movie-sim:\(tmdbId)",
            path: "/movie/\(tmdbId)/similar",
            mediaType: .movie
        )
    }

    func fetchTvRecommendations(tmdbId: Int) async -> [TmdbRecommendationCandidate] {
        guard tmdbId > 0 else { return [] }
        return await fetchRecommendationList(
            cacheKey: "tv-rec:\(tmdbId)",
            path: "/tv/\(tmdbId)/recommendations",
            mediaType: .tv
        )
    }

    func fetchTvSimilar(tmdbId: Int) async -> [TmdbRecommendationCandidate] {
        guard tmdbId > 0 else { return [] }
        return await fetchRecommendationList(
            cacheKey: "tv-sim:\(tmdbId)",
            path: "/tv/\(tmdbId)/similar",
            mediaType: .tv
        )
    }

    func fetchTrendingFallback(kind: CinemaMediaType) async -> [TmdbRecommendationCandidate] {
        guard kind == .movie || kind == .tv else { return [] }
        let segment = kind == .movie ? "movie" : "tv"
        return await fetchRecommendationList(
            cacheKey: "trending:\(segment)",
            path: "/trending/\(segment)/week",
            mediaType: kind
        )
    }

    func fetchDiscoverByGenre(kind: CinemaMediaType, genreId: Int) async -> [TmdbRecommendationCandidate] {
        guard (kind == .movie || kind == .tv), genreId > 0 else { return [] }
        let segment = kind == .movie ? "movie" : "tv"
        return await fetchRecommendationList(
            cacheKey: "discover:\(segment):\(genreId)",
            path: "/discover/\(segment)",
            mediaType: kind,
            extraQueryItems: [
                URLQueryItem(name: "with_genres", value: "\(genreId)"),
                URLQueryItem(name: "sort_by", value: "popularity.desc"),
                URLQueryItem(name: "vote_count.gte", value: "80")
            ]
        )
    }

    func fetchDiscoverFiltered(
        kind: CinemaMediaType,
        genreIds: [Int],
        sortBy: String = "popularity.desc",
        minRating: Double = 0,
        year: Int? = nil,
        page: Int = 1
    ) async -> [CinemaRecommendationItem] {
        let segment = kind == .movie ? "movie" : "tv"
        let mappedKind: CinemaMediaType = kind == .movie ? .movie : .tv
        var query: [URLQueryItem] = [
            URLQueryItem(name: "sort_by", value: sortBy),
            URLQueryItem(name: "vote_count.gte", value: minRating >= 7.0 ? "180" : "60"),
            URLQueryItem(name: "page", value: "\(max(1, page))")
        ]
        if !genreIds.isEmpty {
            query.append(URLQueryItem(name: "with_genres", value: genreIds.map(String.init).joined(separator: ",")))
        }
        if minRating > 0 {
            query.append(URLQueryItem(name: "vote_average.gte", value: String(format: "%.1f", minRating)))
        }
        if let year, year >= 1950 {
            let key = kind == .movie ? "primary_release_year" : "first_air_date_year"
            query.append(URLQueryItem(name: key, value: "\(year)"))
        }
        let cacheKey = "discoverF:\(segment):\(genreIds.map(String.init).joined(separator: "-")):\(sortBy):\(Int(minRating * 10)):\(year ?? 0):p\(page)"
        let raw = await fetchRecommendationList(
            cacheKey: cacheKey,
            path: "/discover/\(segment)",
            mediaType: mappedKind,
            extraQueryItems: query
        )
        return raw.map { Self.mapCandidateToRecommendation($0, reasonTag: nil) }
    }

    func fetchReviews(mediaType: CinemaMediaType, tmdbId: Int) async -> [TmdbUserReview] {
        guard tmdbId > 0 else { return [] }
        struct ReviewAuthorDetails: Decodable, Sendable { let rating: Double? }
        struct ReviewItem: Decodable, Sendable {
            let author: String?
            let content: String?
            let created_at: String?
            let author_details: ReviewAuthorDetails?
        }
        struct ReviewsResp: Decodable, Sendable { let results: [ReviewItem]? }
        let seg = mediaType == .movie ? "movie" : "tv"
        guard let resp: ReviewsResp = await fetchOptional(path: "/\(seg)/\(tmdbId)/reviews", language: "en-US") else {
            return []
        }
        return (resp.results ?? []).prefix(8).compactMap { row in
            let body = (row.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard body.count >= 20 else { return nil }
            let author = (row.author ?? "Penonton").trimmingCharacters(in: .whitespacesAndNewlines)
            return TmdbUserReview(
                author: author.isEmpty ? "Penonton" : author,
                rating: row.author_details?.rating,
                content: String(body.prefix(900)),
                createdAt: row.created_at
            )
        }
    }

    func fetchDiscoverByPlatform(_ platform: CinemaStreamingPlatform, kind: CinemaMediaType) async -> [CinemaRecommendationItem] {
        guard kind == .movie || kind == .tv else { return [] }
        let minVotes = String(platform.minDiscoverVotes)
        let raw: [TmdbRecommendationCandidate]
        if kind == .tv {
            // Crunchyroll & regional ID services (Viu/Vidio) return far better flagship catalogs via watch_providers.
            let preferProviderFirst = (platform == .crunchyroll || platform == .viu || platform == .vidio)
            if preferProviderFirst {
                let byProvider = await fetchRecommendationList(
                    cacheKey: "platform:tv:prov2:\(platform.rawValue)",
                    path: "/discover/tv",
                    mediaType: .tv,
                    extraQueryItems: [
                        URLQueryItem(name: "with_watch_providers", value: "\(platform.watchProviderId)"),
                        URLQueryItem(name: "watch_region", value: platform.preferredRegion),
                        URLQueryItem(name: "without_genres", value: "10763,10767"),
                        URLQueryItem(name: "vote_count.gte", value: minVotes),
                        URLQueryItem(name: "sort_by", value: "popularity.desc")
                    ]
                )
                if byProvider.count >= 6 {
                    raw = byProvider
                } else {
                    raw = await fetchRecommendationList(
                        cacheKey: "platform:tv:provfb:\(platform.rawValue)",
                        path: "/discover/tv",
                        mediaType: .tv,
                        extraQueryItems: [
                            URLQueryItem(name: "with_watch_providers", value: "\(platform.watchProviderId)"),
                            URLQueryItem(name: "watch_region", value: platform.preferredRegion),
                            URLQueryItem(name: "sort_by", value: "popularity.desc")
                        ]
                    )
                }
            } else {
                let byNetwork = await fetchRecommendationList(
                    cacheKey: "platform:tv:net2:\(platform.rawValue)",
                    path: "/discover/tv",
                    mediaType: .tv,
                    extraQueryItems: [
                        URLQueryItem(name: "with_networks", value: "\(platform.tvNetworkId)"),
                        URLQueryItem(name: "without_genres", value: "10763,10767,10764"),
                        URLQueryItem(name: "vote_count.gte", value: minVotes),
                        URLQueryItem(name: "sort_by", value: "popularity.desc")
                    ]
                )
                if byNetwork.count >= 6 {
                    raw = byNetwork
                } else {
                    let byProvider = await fetchRecommendationList(
                        cacheKey: "platform:tv:prov2:\(platform.rawValue)",
                        path: "/discover/tv",
                        mediaType: .tv,
                        extraQueryItems: [
                            URLQueryItem(name: "with_watch_providers", value: "\(platform.watchProviderId)"),
                            URLQueryItem(name: "watch_region", value: platform.preferredRegion),
                            URLQueryItem(name: "without_genres", value: "10763,10767"),
                            URLQueryItem(name: "sort_by", value: "popularity.desc")
                        ]
                    )
                    raw = byProvider.isEmpty ? byNetwork : byProvider
                }
            }
        } else {
            let regionPrimary = await fetchRecommendationList(
                cacheKey: "platform:movie2:\(platform.rawValue):\(platform.preferredRegion)",
                path: "/discover/movie",
                mediaType: .movie,
                extraQueryItems: [
                    URLQueryItem(name: "with_watch_providers", value: "\(platform.watchProviderId)"),
                    URLQueryItem(name: "watch_region", value: platform.preferredRegion),
                    URLQueryItem(name: "vote_count.gte", value: minVotes),
                    URLQueryItem(name: "sort_by", value: "popularity.desc")
                ]
            )
            if regionPrimary.count >= 6 {
                raw = regionPrimary
            } else {
                let usFallback = await fetchRecommendationList(
                    cacheKey: "platform:movie2:\(platform.rawValue):US",
                    path: "/discover/movie",
                    mediaType: .movie,
                    extraQueryItems: [
                        URLQueryItem(name: "with_watch_providers", value: "\(platform.watchProviderId)"),
                        URLQueryItem(name: "watch_region", value: "US"),
                        URLQueryItem(name: "sort_by", value: "popularity.desc")
                    ]
                )
                raw = usFallback.isEmpty ? regionPrimary : usFallback
            }
        }
        return raw.prefix(16).map { Self.mapCandidateToRecommendation($0, reasonTag: platform.label) }
    }

    func fetchTop10TrendingToday() async -> [CinemaRecommendationItem] {
        async let mTask = fetchRecommendationList(cacheKey: "trending:day:movie", path: "/trending/movie/day", mediaType: .movie)
        async let tTask = fetchRecommendationList(cacheKey: "trending:day:tv", path: "/trending/tv/day", mediaType: .tv)
        let (movies, shows) = await (mTask, tTask)
        var merged: [CinemaRecommendationItem] = []
        for i in 0..<max(movies.count, shows.count) {
            if i < movies.count { merged.append(Self.mapCandidateToRecommendation(movies[i], reasonTag: nil)) }
            if merged.count >= 10 { break }
            if i < shows.count { merged.append(Self.mapCandidateToRecommendation(shows[i], reasonTag: nil)) }
            if merged.count >= 10 { break }
        }
        return merged
    }

    private static func mapCandidateToRecommendation(_ c: TmdbRecommendationCandidate, reasonTag: String?) -> CinemaRecommendationItem {
        CinemaRecommendationItem(
            id: "\(c.mediaType.rawValue)-tmdb-\(c.id)",
            mediaType: c.mediaType,
            tmdbId: c.id,
            malId: nil,
            title: c.title,
            posterURL: c.posterPath.map { "https://image.tmdb.org/t/p/w342\($0)" },
            backdropURL: c.backdropPath.map { "https://image.tmdb.org/t/p/w780\($0)" },
            overview: c.overview,
            year: c.releaseDate.flatMap { $0.count >= 4 ? Int($0.prefix(4)) : nil },
            rating: c.voteAverage > 0 ? (c.voteAverage * 10).rounded() / 10 : nil,
            totalEpisodes: nil,
            reasonTag: reasonTag
        )
    }

    func fetchMovieGenreIds(tmdbId: Int) async -> [Int] {
        guard tmdbId > 0 else { return [] }
        return await fetchGenreIds(mediaSegment: "movie", tmdbId: tmdbId)
    }

    func fetchTvGenreIds(tmdbId: Int) async -> [Int] {
        guard tmdbId > 0 else { return [] }
        return await fetchGenreIds(mediaSegment: "tv", tmdbId: tmdbId)
    }

    private func fetchRecommendationList(
        cacheKey: String,
        path: String,
        mediaType: CinemaMediaType,
        extraQueryItems: [URLQueryItem] = []
    ) async -> [TmdbRecommendationCandidate] {
        let now = Date()
        if let hit = recommendationCache[cacheKey], hit.expiry > now {
            return hit.items
        }
        var items: [URLQueryItem] = []
        if !extraQueryItems.contains(where: { $0.name == "page" }) {
            items.append(URLQueryItem(name: "page", value: "1"))
        }
        items.append(contentsOf: extraQueryItems)
        guard let resp: TmdbRecommendationListResponse = await fetchOptional(
            path: path,
            language: "en-US",
            queryItems: items
        ) else {
            return []
        }
        let mapped: [TmdbRecommendationCandidate] = (resp.results ?? []).compactMap { raw in
            guard raw.id > 0, raw.adult != true else { return nil }
            let rawOriginal = mediaType == .movie ? raw.originalTitle : raw.originalName
            let rawLocalized = mediaType == .movie ? raw.title : raw.name
            let fallback = Self.nonEmpty(rawLocalized) ?? Self.nonEmpty(rawOriginal) ?? "Untitled"
            let resolvedTitle = TmdbTitleGuard.resolveUntranslated(
                original: rawOriginal,
                englishFallback: fallback
            )
            return TmdbRecommendationCandidate(
                id: raw.id,
                title: resolvedTitle,
                originalTitle: Self.nonEmpty(rawOriginal),
                posterPath: Self.nonEmpty(raw.posterPath),
                backdropPath: Self.nonEmpty(raw.backdropPath),
                overview: Self.nonEmpty(raw.overview),
                releaseDate: Self.nonEmpty(mediaType == .movie ? raw.releaseDate : raw.firstAirDate),
                voteAverage: raw.voteAverage ?? 0,
                voteCount: raw.voteCount ?? 0,
                popularity: raw.popularity ?? 0,
                genreIds: raw.genreIds ?? [],
                mediaType: mediaType
            )
        }
        if recommendationCache.count > 120 {
            recommendationCache = recommendationCache.filter { $0.value.expiry > now }
        }
        recommendationCache[cacheKey] = (mapped, now.addingTimeInterval(60 * 30))
        return mapped
    }

    private func fetchGenreIds(mediaSegment: String, tmdbId: Int) async -> [Int] {
        let key = "\(mediaSegment):\(tmdbId)"
        let now = Date()
        if let hit = genreIdCache[key], hit.expiry > now {
            return hit.ids
        }
        guard let resp: TmdbGenreOnlyResponse = await fetchOptional(
            path: "/\(mediaSegment)/\(tmdbId)",
            language: "en-US"
        ) else {
            return []
        }
        let ids = (resp.genres ?? []).map(\.id)
        if genreIdCache.count > 180 {
            genreIdCache = genreIdCache.filter { $0.value.expiry > now }
        }
        genreIdCache[key] = (ids, now.addingTimeInterval(60 * 30))
        return ids
    }

    // MARK: - Formatting & Extraction Helpers

    private static func nonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func distinctOriginalTitle(_ raw: String?, resolvedTitle: String) -> String? {
        guard let orig = nonEmpty(raw) else { return nil }
        return orig.caseInsensitiveCompare(resolvedTitle) == .orderedSame ? nil : orig
    }

    private static func tmdbImageURL(_ path: String?, size: String) -> URL? {
        guard let clean = nonEmpty(path) else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(clean)")
    }

    private static func cleanRating(_ raw: Double?) -> Double? {
        guard let value = raw, value > 0 else { return nil }
        return (value * 10).rounded() / 10
    }

    private static func extractYear(from ymd: String?) -> Int? {
        guard let raw = nonEmpty(ymd), raw.count >= 4 else { return nil }
        return Int(raw.prefix(4))
    }

    private static func formatYMDDate(_ ymd: String?) -> String? {
        guard let raw = nonEmpty(ymd) else { return nil }
        let parts = raw.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return raw
        }
        let idMonths = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"]
        let enMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return AppStrings.t(
            "\(day) \(idMonths[month - 1]) \(year)",
            en: "\(enMonths[month - 1]) \(day), \(year)"
        )
    }

    private static func localizeTmdbStatus(_ raw: String?) -> String? {
        guard let status = nonEmpty(raw) else { return nil }
        switch status.lowercased() {
        case "released": return AppStrings.t("Dirilis", en: "Released")
        case "returning series": return AppStrings.t("Sedang Tayang", en: "Returning Series")
        case "ended": return AppStrings.t("Tamat", en: "Ended")
        case "canceled", "cancelled": return AppStrings.t("Dibatalkan", en: "Canceled")
        case "in production": return AppStrings.t("Dalam Produksi", en: "In Production")
        case "post production": return AppStrings.t("Pasca Produksi", en: "Post Production")
        case "planned": return AppStrings.t("Direncanakan", en: "Planned")
        default: return status
        }
    }

    private static func formatMovieDuration(_ runtime: Int?) -> String? {
        guard let runtime, runtime > 0 else { return nil }
        let hours = runtime / 60
        let mins = runtime % 60
        if hours > 0 && mins > 0 {
            return AppStrings.t("\(hours)j \(mins)m", en: "\(hours)h \(mins)m")
        }
        if hours > 0 {
            return AppStrings.t("\(hours)j", en: "\(hours)h")
        }
        return "\(mins)m"
    }

    private static func formatTvDuration(episodeMinutes: Int?, seasons: Int?, episodes: Int?) -> String? {
        var parts: [String] = []
        if let episodeMinutes, episodeMinutes > 0 {
            parts.append("\(episodeMinutes)m/ep")
        }
        if let seasons, seasons > 0 {
            parts.append(AppStrings.t("\(seasons) Season", en: seasons == 1 ? "1 Season" : "\(seasons) Seasons"))
        }
        if let episodes, episodes > 0 {
            parts.append("\(episodes) Ep")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func uniqueNames(_ names: [String], limit: Int) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in names {
            guard let clean = nonEmpty(raw) else { continue }
            let key = clean.lowercased()
            if seen.insert(key).inserted {
                result.append(clean)
                if result.count >= limit { break }
            }
        }
        return result
    }

    private static func mapCast(_ entries: [TmdbCastEntry], limit: Int) -> [CinemaCastMember] {
        var seen: Set<Int> = []
        var result: [CinemaCastMember] = []
        for entry in entries {
            guard seen.insert(entry.id).inserted else { continue }
            guard let name = nonEmpty(entry.name) else { continue }
            let photo = nonEmpty(entry.profilePath).map { "https://image.tmdb.org/t/p/w185\($0)" }
            result.append(
                CinemaCastMember(
                    id: "tmdb-\(entry.id)",
                    name: name,
                    role: nonEmpty(entry.character),
                    photoURL: photo
                )
            )
            if result.count >= limit { break }
        }
        return result
    }

    private static func mapStudios(_ entities: [TmdbNamedEntity], limit: Int) -> [CinemaStudioBadge] {
        var seen = Set<String>()
        var out: [CinemaStudioBadge] = []
        for e in entities {
            guard let clean = nonEmpty(e.name) else { continue }
            let key = clean.lowercased()
            guard seen.insert(key).inserted else { continue }
            let logo = tmdbImageURL(e.logoPath, size: "w185")
            out.append(CinemaStudioBadge(id: "studio-\(e.id ?? out.count)-\(key)", name: clean, logoURL: logo))
            if out.count >= limit { break }
        }
        return out
    }

    private static func extractPlatforms(
        watchProviders: TmdbWatchProvidersResponse?,
        networks: [TmdbNamedEntity]
    ) -> [CinemaStreamingPlatform] {
        var found: [CinemaStreamingPlatform] = []
        func appendUnique(_ p: CinemaStreamingPlatform?) {
            guard let p, !found.contains(p) else { return }
            found.append(p)
        }
        for net in networks {
            if let id = net.id { appendUnique(CinemaStreamingPlatform.match(networkId: id)) }
            appendUnique(CinemaStreamingPlatform.match(name: net.name))
        }
        for regionCode in ["ID", "US"] {
            guard let reg = watchProviders?.results?[regionCode] else { continue }
            let combined = (reg.flatrate ?? []) + (reg.free ?? []) + (reg.ads ?? [])
            for item in combined {
                appendUnique(CinemaStreamingPlatform.match(providerId: item.providerId) ?? CinemaStreamingPlatform.match(name: item.providerName))
                if found.count >= 4 { return found }
            }
        }
        return Array(found.prefix(4))
    }

    private static func selectBestYouTubeTrailerKey(from videos: [TmdbVideoItem]) -> String? {
        let yt = videos.filter { $0.site.lowercased() == "youtube" && !$0.key.isEmpty }
        if let officialTrailer = yt.first(where: { $0.type.lowercased() == "trailer" && ($0.official ?? false) }) {
            return officialTrailer.key
        }
        if let trailer = yt.first(where: { $0.type.lowercased() == "trailer" }) {
            return trailer.key
        }
        if let teaser = yt.first(where: { $0.type.lowercased() == "teaser" }) {
            return teaser.key
        }
        return yt.first?.key
    }
}

extension CinemaDetailTarget {
    static func fromTmdb(_ item: TmdbSearchItem, mediaType: CinemaMediaType) -> CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: mediaType,
            tmdbId: item.id,
            title: item.displayTitle,
            posterURL: item.imageURL.isEmpty ? nil : item.imageURL,
            backdropURL: item.backdropURL,
            overview: item.overview,
            year: item.year,
            rating: item.voteAverage.flatMap { $0 > 0 ? ($0 * 10).rounded() / 10 : nil }
        )
    }
}
