import Foundation

// MARK: - Jikan v4 & AniList GraphQL DTOs (Private)

private struct JikanSearchResponse: Decodable, Sendable { let data: [JikanAnimeEntry]? }

private struct JikanAnimeEntry: Decodable, Sendable {
    let malId: Int
    let title: String
    let titleEnglish, synopsis, type: String?
    let images: JikanImages?
    let episodes, year: Int?
    let score: Double?
    let aired: JikanAired?

    enum CodingKeys: String, CodingKey {
        case title, images, episodes, score, year, aired, synopsis, type
        case malId = "mal_id", titleEnglish = "title_english"
    }
}

private struct JikanImages: Decodable, Sendable { let jpg: JikanImageSet? }
private struct JikanImageSet: Decodable, Sendable {
    let imageUrl, largeImageUrl: String?
    enum CodingKeys: String, CodingKey { case imageUrl = "image_url", largeImageUrl = "large_image_url" }
}
private struct JikanAired: Decodable, Sendable {
    let string: String?
    let prop: JikanAiredProp?
}
private struct JikanAiredProp: Decodable, Sendable { let from: JikanAiredDate? }
private struct JikanAiredDate: Decodable, Sendable { let year: Int? }

private struct JikanFullResponse: Decodable, Sendable { let data: JikanAnimeFullEntry? }
private struct JikanNamedItem: Decodable, Sendable { let name: String }
private struct JikanTrailerImages: Decodable, Sendable {
    let largeImageUrl, maximumImageUrl: String?
    enum CodingKeys: String, CodingKey {
        case largeImageUrl = "large_image_url", maximumImageUrl = "maximum_image_url"
    }
}
private struct JikanTrailer: Decodable, Sendable {
    let youtubeId, url, embedUrl: String?
    let images: JikanTrailerImages?
    enum CodingKeys: String, CodingKey {
        case url, images
        case youtubeId = "youtube_id", embedUrl = "embed_url"
    }
}
private struct JikanAnimeFullEntry: Decodable, Sendable {
    let malId: Int
    let title: String
    let titleEnglish, synopsis, type, duration, status: String?
    let images: JikanImages?
    let trailer: JikanTrailer?
    let episodes, year: Int?
    let score: Double?
    let aired: JikanAired?
    let studios, genres, themes: [JikanNamedItem]?

    enum CodingKeys: String, CodingKey {
        case title, images, trailer, episodes, score, year, aired, synopsis, type, duration, status
        case studios, genres, themes
        case malId = "mal_id", titleEnglish = "title_english"
    }
}

private struct JikanCharactersResponse: Decodable, Sendable { let data: [JikanCharacterEntry]? }
private struct JikanCharacterEntry: Decodable, Sendable {
    let character: JikanCharacterInfo
    let role: String?
    let favorites: Int?
    let voiceActors: [JikanVoiceActorEntry]?
    enum CodingKeys: String, CodingKey {
        case character, role, favorites
        case voiceActors = "voice_actors"
    }
}
private struct JikanCharacterInfo: Decodable, Sendable {
    let malId: Int
    let name: String
    let images: JikanImages?
    enum CodingKeys: String, CodingKey { case name, images; case malId = "mal_id" }
}
private struct JikanVoiceActorEntry: Decodable, Sendable {
    let person: JikanPersonInfo
    let language: String?
}
private struct JikanPersonInfo: Decodable, Sendable { let name: String }

private struct AniListGraphQLRequest: Encodable, Sendable {
    let query: String
    let variables: [String: String]
}
private struct AniListDetailVariables: Encodable, Sendable { let malId: Int }
private struct AniListDetailGraphQLRequest: Encodable, Sendable {
    let query: String
    let variables: AniListDetailVariables
}
private struct AniListResponse: Decodable, Sendable { let data: AniListData? }
private struct AniListData: Decodable, Sendable {
    let page: AniListPage?
    enum CodingKeys: String, CodingKey { case page = "Page" }
}
private struct AniListPage: Decodable, Sendable { let media: [AniListMedia]? }
private struct AniListMedia: Decodable, Sendable {
    let idMal, episodes, averageScore, seasonYear: Int?
    let title: AniListTitle?
    let coverImage: AniListCover?
    let description, format: String?
}
private struct AniListTitle: Decodable, Sendable { let romaji, english: String? }
private struct AniListCover: Decodable, Sendable { let extraLarge, large: String? }

private struct AniListDetailResponse: Decodable, Sendable { let data: AniListDetailData? }
private struct AniListDetailData: Decodable, Sendable {
    let media: AniListDetailMedia?
    enum CodingKeys: String, CodingKey { case media = "Media" }
}
private struct AniListDetailMedia: Decodable, Sendable {
    let idMal, duration, episodes, averageScore, seasonYear: Int?
    let title: AniListTitle?
    let description, format, status, bannerImage: String?
    let genres: [String]?
    let coverImage: AniListCover?
    let trailer: AniListTrailer?
    let studios: AniListStudioConnection?
    let characters: AniListCharacterConnection?
}
private struct AniListTrailer: Decodable, Sendable { let id, site: String? }
private struct AniListStudioConnection: Decodable, Sendable { let nodes: [AniListStudioNode]? }
private struct AniListStudioNode: Decodable, Sendable { let name: String? }
private struct AniListCharacterConnection: Decodable, Sendable { let edges: [AniListCharacterEdge]? }
private struct AniListCharacterEdge: Decodable, Sendable {
    let role: String?
    let node: AniListCharacterNode?
    let voiceActors: [AniListVoiceActor]?
}
private struct AniListCharacterNode: Decodable, Sendable {
    let id: Int
    let name: AniListFullName?
    let image: AniListCharacterImage?
}
private struct AniListFullName: Decodable, Sendable { let full: String? }
private struct AniListCharacterImage: Decodable, Sendable { let large: String? }
private struct AniListVoiceActor: Decodable, Sendable { let name: AniListFullName? }

private struct JikanRecommendationsResponse: Decodable, Sendable {
    let data: [JikanRecommendationEntry]?
}
private struct JikanRecommendationEntry: Decodable, Sendable {
    let entry: JikanRecommendationMedia
    let votes: Int?
}
private struct JikanRecommendationMedia: Decodable, Sendable {
    let malId: Int
    let title: String
    let images: JikanImages?
    enum CodingKeys: String, CodingKey {
        case title, images
        case malId = "mal_id"
    }
}

private struct AniListRecResponse: Decodable, Sendable { let data: AniListRecData? }
private struct AniListRecData: Decodable, Sendable {
    let media: AniListRecMedia?
    enum CodingKeys: String, CodingKey { case media = "Media" }
}
private struct AniListRecMedia: Decodable, Sendable { let recommendations: AniListRecConnection? }
private struct AniListRecConnection: Decodable, Sendable { let nodes: [AniListRecNode]? }
private struct AniListRecNode: Decodable, Sendable {
    let rating: Int?
    let mediaRecommendation: AniListRecTarget?
}
private struct AniListRecTarget: Decodable, Sendable {
    let idMal, averageScore, episodes, seasonYear: Int?
    let title: AniListTitle?
    let coverImage: AniListCover?
    let description: String?
}

struct AnimeRecommendationCandidate: Equatable, Sendable {
    let malId: Int
    let title: String
    let posterUrl: String?
    let votes: Int
    let score: Double?
    let episodes: Int?
    let year: Int?
    let synopsis: String?

    func toRecommendationItem(reasonTag: String?) -> CinemaRecommendationItem {
        CinemaRecommendationItem(
            id: "anime-mal-\(malId)",
            mediaType: .anime,
            tmdbId: nil,
            malId: malId,
            title: title,
            posterURL: posterUrl,
            backdropURL: nil,
            overview: synopsis,
            year: year,
            rating: score.flatMap { $0 > 0 ? ($0 * 10).rounded() / 10 : nil },
            totalEpisodes: episodes,
            reasonTag: reasonTag
        )
    }
}

enum AnimeCatalogFeed: String, CaseIterable, Identifiable, Sendable {
    case airingNow, popular, topRated, movies

    var id: String { rawValue }

    var label: String {
        switch self {
        case .airingNow: return AppStrings.t("Sedang Tayang", en: "Airing Now")
        case .popular: return AppStrings.t("Populer", en: "Popular")
        case .topRated: return AppStrings.t("Rating Tertinggi", en: "Top Rated")
        case .movies: return AppStrings.t("Film Anime", en: "Anime Films")
        }
    }
}

// MARK: - Anime Catalog & MAL ID Resolver (Jikan v4 Primary + AniList GraphQL Fallback)

actor AnimeCatalogService {
    static let shared = AnimeCatalogService()

    private var searchCache: [String: (items: [AnimeSearchItem], expiry: Date)] = [:]
    private var feedCache: [AnimeCatalogFeed: (items: [AnimeSearchItem], expiry: Date)] = [:]
    private var malResolveCache: [String: (item: AnimeSearchItem?, expiry: Date)] = [:]
    private var detailCache: [Int: (value: CinemaTitleDetail, expiry: Date)] = [:]
    private var recommendationCache: [Int: (items: [AnimeRecommendationCandidate], expiry: Date)] = [:]
    private let cacheTTL: TimeInterval = 30 * 60
    private let requestTimeout: TimeInterval = 8

    func searchAnime(query: String) async -> [AnimeSearchItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let key = trimmed.lowercased()
        let now = Date()
        if let hit = searchCache[key], hit.expiry > now { return hit.items }

        let jikanResults = await fetchFromJikan(query: trimmed)
        let resolved = jikanResults.isEmpty ? await fetchFromAniList(query: trimmed) : jikanResults
        if !resolved.isEmpty {
            searchCache[key] = (resolved, now.addingTimeInterval(cacheTTL))
        }
        return resolved
    }

    func resolveMalId(title: String, year: Int? = nil) async -> AnimeSearchItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = Self.normalizeTitle(trimmed)
        let cacheKey = "\(normalized):\(year ?? 0)"
        let now = Date()
        if let hit = malResolveCache[cacheKey], hit.expiry > now { return hit.item }

        let candidates = await searchAnime(query: trimmed)
        let best = Self.pickBestMatch(candidates: candidates, targetNormalized: normalized, year: year)
        malResolveCache[cacheKey] = (best, now.addingTimeInterval(cacheTTL))
        return best
    }

    func fetchAnimeRichDetail(malId: Int) async -> CinemaTitleDetail? {
        guard malId > 0 else { return nil }
        let now = Date()
        if let hit = detailCache[malId], hit.expiry > now {
            return hit.value
        }

        async let fullTask = fetchJikanFull(malId: malId)
        async let charsTask = fetchJikanCharacters(malId: malId)
        let (jikanFull, jikanChars) = await (fullTask, charsTask)

        let detail: CinemaTitleDetail?
        if let entry = jikanFull {
            detail = Self.buildDetail(from: entry, characters: jikanChars)
        } else {
            detail = await fetchAniListRichDetail(malId: malId)
        }

        if let detail {
            detailCache[malId] = (detail, now.addingTimeInterval(cacheTTL))
        }
        return detail
    }

    func fetchAnimeRecommendations(malId: Int) async -> [AnimeRecommendationCandidate] {
        guard malId > 0 else { return [] }
        let now = Date()
        if let hit = recommendationCache[malId], hit.expiry > now {
            return hit.items
        }
        let jikanItems = await fetchJikanRecommendations(malId: malId)
        let resolved = jikanItems.isEmpty ? await fetchAniListRecommendations(malId: malId) : jikanItems
        if !resolved.isEmpty {
            if recommendationCache.count > 100 {
                recommendationCache = recommendationCache.filter { $0.value.expiry > now }
            }
            recommendationCache[malId] = (resolved, now.addingTimeInterval(cacheTTL))
        }
        return resolved
    }

    func fetchAnimeFeed(_ feed: AnimeCatalogFeed) async -> [AnimeSearchItem] {
        let now = Date()
        if let hit = feedCache[feed], hit.expiry > now { return hit.items }
        let anilist = await fetchAniListFeed(feed)
        let resolved = anilist.isEmpty ? await fetchJikanFeed(feed) : anilist
        if !resolved.isEmpty {
            feedCache[feed] = (resolved, now.addingTimeInterval(cacheTTL))
        }
        return resolved
    }

    private func fetchJikanFeed(_ feed: AnimeCatalogFeed) async -> [AnimeSearchItem] {
        let endpoint: String
        var queryItems = [URLQueryItem(name: "sfw", value: "true"), URLQueryItem(name: "limit", value: "18")]
        switch feed {
        case .airingNow:
            endpoint = "https://api.jikan.moe/v4/seasons/now"
        case .popular:
            endpoint = "https://api.jikan.moe/v4/top/anime"
            queryItems.append(URLQueryItem(name: "filter", value: "bypopularity"))
        case .topRated:
            endpoint = "https://api.jikan.moe/v4/top/anime"
        case .movies:
            endpoint = "https://api.jikan.moe/v4/top/anime"
            queryItems.append(URLQueryItem(name: "type", value: "movie"))
        }
        var comps = URLComponents(string: endpoint)
        comps?.queryItems = queryItems
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(JikanSearchResponse.self, from: data)
            var seen = Set<Int>()
            return (decoded.data ?? []).compactMap { entry in
                guard entry.malId > 0, seen.insert(entry.malId).inserted else { return nil }
                return AnimeSearchItem(
                    malId: entry.malId,
                    title: entry.title,
                    titleEnglish: entry.titleEnglish,
                    posterUrl: entry.images?.jpg?.largeImageUrl ?? entry.images?.jpg?.imageUrl,
                    episodes: entry.episodes,
                    score: entry.score,
                    year: entry.year ?? entry.aired?.prop?.from?.year,
                    synopsis: entry.synopsis,
                    mediaFormat: entry.type
                )
            }
        } catch {
            return []
        }
    }

    private func fetchAniListFeed(_ feed: AnimeCatalogFeed) async -> [AnimeSearchItem] {
        guard let url = URL(string: "https://graphql.anilist.co") else { return [] }
        let filterClause: String
        switch feed {
        case .airingNow: filterClause = "type: ANIME, status: RELEASING, sort: TRENDING_DESC, isAdult: false"
        case .popular: filterClause = "type: ANIME, sort: POPULARITY_DESC, isAdult: false"
        case .topRated: filterClause = "type: ANIME, sort: SCORE_DESC, isAdult: false"
        case .movies: filterClause = "type: ANIME, format: MOVIE, sort: POPULARITY_DESC, isAdult: false"
        }
        let gql = """
        query {
          Page(page: 1, perPage: 18) {
            media(\(filterClause)) {
              idMal
              title { romaji english }
              coverImage { extraLarge large }
              episodes
              averageScore
              seasonYear
              format
              description(asHtml: false)
            }
          }
        }
        """
        struct SimpleQuery: Encodable, Sendable { let query: String }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(SimpleQuery(query: gql))
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(AniListResponse.self, from: data)
            var seen = Set<Int>()
            return (decoded.data?.page?.media ?? []).compactMap { m in
                guard let malId = m.idMal, malId > 0, seen.insert(malId).inserted else { return nil }
                let romaji = m.title?.romaji ?? m.title?.english ?? "Anime #\(malId)"
                return AnimeSearchItem(
                    malId: malId,
                    title: romaji,
                    titleEnglish: m.title?.english,
                    posterUrl: m.coverImage?.extraLarge ?? m.coverImage?.large,
                    episodes: m.episodes,
                    score: m.averageScore.map { Double($0) / 10.0 },
                    year: m.seasonYear,
                    synopsis: m.description,
                    mediaFormat: m.format
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - Network Fetchers

    private func fetchFromJikan(query: String) async -> [AnimeSearchItem] {
        var comps = URLComponents(string: "https://api.jikan.moe/v4/anime")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "sfw", value: "true"),
            URLQueryItem(name: "limit", value: "15")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(JikanSearchResponse.self, from: data)
            return (decoded.data ?? []).map { entry in
                AnimeSearchItem(
                    malId: entry.malId,
                    title: entry.title,
                    titleEnglish: entry.titleEnglish,
                    posterUrl: entry.images?.jpg?.largeImageUrl ?? entry.images?.jpg?.imageUrl,
                    episodes: entry.episodes,
                    score: entry.score,
                    year: entry.year ?? entry.aired?.prop?.from?.year,
                    synopsis: entry.synopsis,
                    mediaFormat: entry.type
                )
            }
        } catch {
            return []
        }
    }

    private func fetchFromAniList(query: String) async -> [AnimeSearchItem] {
        guard let url = URL(string: "https://graphql.anilist.co") else { return [] }
        let gql = """
        query ($search: String) {
          Page(page: 1, perPage: 15) {
            media(search: $search, type: ANIME, isAdult: false) {
              idMal title { romaji english } coverImage { large }
              episodes averageScore seasonYear description(asHtml: false) format
            }
          }
        }
        """
        let body = AniListGraphQLRequest(query: gql, variables: ["search": query])
        guard let bodyData = try? JSONEncoder().encode(body) else { return [] }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(AniListResponse.self, from: data)
            return (decoded.data?.page?.media ?? []).compactMap { media in
                guard let malId = media.idMal, malId > 0 else { return nil }
                return AnimeSearchItem(
                    malId: malId,
                    title: media.title?.romaji ?? media.title?.english ?? "Anime",
                    titleEnglish: media.title?.english,
                    posterUrl: media.coverImage?.large,
                    episodes: media.episodes,
                    score: media.averageScore.map { Double($0) / 10.0 },
                    year: media.seasonYear,
                    synopsis: media.description,
                    mediaFormat: media.format
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - Rich Detail Fetchers (Jikan v4 + AniList GraphQL Fallback)

    private func fetchJikanFull(malId: Int) async -> JikanAnimeFullEntry? {
        guard let url = URL(string: "https://api.jikan.moe/v4/anime/\(malId)/full") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return try JSONDecoder().decode(JikanFullResponse.self, from: data).data
        } catch {
            return nil
        }
    }

    private func fetchJikanCharacters(malId: Int) async -> [JikanCharacterEntry] {
        guard let url = URL(string: "https://api.jikan.moe/v4/anime/\(malId)/characters") else { return [] }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            return try JSONDecoder().decode(JikanCharactersResponse.self, from: data).data ?? []
        } catch {
            return []
        }
    }

    private func fetchAniListRichDetail(malId: Int) async -> CinemaTitleDetail? {
        guard let url = URL(string: "https://graphql.anilist.co") else { return nil }
        let gql = """
        query ($malId: Int) {
          Media(idMal: $malId, type: ANIME) {
            idMal
            title { romaji english }
            description(asHtml: false)
            duration
            episodes
            format
            genres
            averageScore
            status
            seasonYear
            bannerImage
            coverImage { extraLarge large }
            trailer { id site }
            studios(isMain: true) { nodes { name } }
            characters(sort: ROLE, perPage: 12) {
              edges {
                role
                node {
                  id
                  name { full }
                  image { large }
                }
                voiceActors(language: JAPANESE) {
                  name { full }
                }
              }
            }
          }
        }
        """
        let body = AniListDetailGraphQLRequest(query: gql, variables: AniListDetailVariables(malId: malId))
        guard let bodyData = try? JSONEncoder().encode(body) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            guard let media = try JSONDecoder().decode(AniListDetailResponse.self, from: data).data?.media else {
                return nil
            }
            return Self.buildDetail(from: media, requestedMalId: malId)
        } catch {
            return nil
        }
    }

    // MARK: - Recommendation Fetchers (Jikan v4 Primary + AniList GraphQL Fallback)

    private func fetchJikanRecommendations(malId: Int) async -> [AnimeRecommendationCandidate] {
        guard let url = URL(string: "https://api.jikan.moe/v4/anime/\(malId)/recommendations") else { return [] }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(JikanRecommendationsResponse.self, from: data)
            let mapped: [AnimeRecommendationCandidate] = (decoded.data ?? []).compactMap { row in
                guard row.entry.malId > 0, row.entry.malId != malId else { return nil }
                let poster = Self.nonEmpty(row.entry.images?.jpg?.largeImageUrl)
                    ?? Self.nonEmpty(row.entry.images?.jpg?.imageUrl)
                return AnimeRecommendationCandidate(
                    malId: row.entry.malId,
                    title: row.entry.title,
                    posterUrl: poster,
                    votes: max(0, row.votes ?? 0),
                    score: nil,
                    episodes: nil,
                    year: nil,
                    synopsis: nil
                )
            }
            return Array(mapped.sorted { $0.votes > $1.votes }.prefix(24))
        } catch {
            return []
        }
    }

    private func fetchAniListRecommendations(malId: Int) async -> [AnimeRecommendationCandidate] {
        guard let url = URL(string: "https://graphql.anilist.co") else { return [] }
        let gql = """
        query ($malId: Int) {
          Media(idMal: $malId, type: ANIME) {
            recommendations(sort: RATING_DESC, perPage: 16) {
              nodes {
                rating
                mediaRecommendation {
                  idMal
                  title { romaji english }
                  coverImage { large }
                  averageScore
                  episodes
                  seasonYear
                  description(asHtml: false)
                }
              }
            }
          }
        }
        """
        let body = AniListDetailGraphQLRequest(query: gql, variables: AniListDetailVariables(malId: malId))
        guard let bodyData = try? JSONEncoder().encode(body) else { return [] }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let nodes = try JSONDecoder().decode(AniListRecResponse.self, from: data)
                .data?.media?.recommendations?.nodes ?? []
            return nodes.compactMap { node in
                guard let rec = node.mediaRecommendation,
                      let recMalId = rec.idMal, recMalId > 0, recMalId != malId else { return nil }
                let title = Self.nonEmpty(rec.title?.english) ?? Self.nonEmpty(rec.title?.romaji) ?? "Anime"
                return AnimeRecommendationCandidate(
                    malId: recMalId,
                    title: title,
                    posterUrl: Self.nonEmpty(rec.coverImage?.large),
                    votes: max(0, node.rating ?? 0),
                    score: rec.averageScore.flatMap { $0 > 0 ? Double($0) / 10.0 : nil },
                    episodes: rec.episodes,
                    year: rec.seasonYear,
                    synopsis: Self.cleanSynopsis(rec.description)
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - Rich Detail Mapping & Formatting

    private static func buildDetail(
        from entry: JikanAnimeFullEntry,
        characters: [JikanCharacterEntry]
    ) -> CinemaTitleDetail {
        let displayTitle = nonEmpty(entry.titleEnglish) ?? entry.title
        let originalTitle = entry.title.caseInsensitiveCompare(displayTitle) == .orderedSame ? nil : entry.title
        let runtimeMinutes = parseDurationMinutes(entry.duration)
        let isMovie = entry.type?.lowercased() == "movie"
            || (entry.episodes == 1 && (runtimeMinutes ?? 0) >= 45)
        let durationText = formatAnimeDuration(
            minutes: runtimeMinutes,
            episodes: entry.episodes,
            isMovieFormat: isMovie
        )
        let combinedGenres = uniqueStrings(
            (entry.genres ?? []).map(\.name) + (entry.themes ?? []).map(\.name)
        )
        let studios = uniqueStrings((entry.studios ?? []).map(\.name))
        let posterString = nonEmpty(entry.images?.jpg?.largeImageUrl) ?? nonEmpty(entry.images?.jpg?.imageUrl)
        let backdropString = nonEmpty(entry.trailer?.images?.maximumImageUrl)
            ?? nonEmpty(entry.trailer?.images?.largeImageUrl)
        let year = entry.year ?? entry.aired?.prop?.from?.year
        let releaseText = nonEmpty(entry.aired?.string) ?? year.map { String($0) }
        let cleanRating = entry.score.flatMap { $0 > 0 ? ($0 * 100).rounded() / 100 : nil }

        let sortedChars = characters.enumerated().sorted { lhs, rhs in
            let lMain = lhs.element.role?.lowercased() == "main"
            let rMain = rhs.element.role?.lowercased() == "main"
            if lMain != rMain { return lMain }
            let lFav = lhs.element.favorites ?? 0
            let rFav = rhs.element.favorites ?? 0
            if lFav != rFav { return lFav > rFav }
            return lhs.offset < rhs.offset
        }

        var seenCharIds: Set<Int> = []
        var cast: [CinemaCastMember] = []
        for item in sortedChars {
            let charEntry = item.element
            guard seenCharIds.insert(charEntry.character.malId).inserted else { continue }
            let charName = formatMalPersonName(charEntry.character.name)
            let jpVaRaw = charEntry.voiceActors?
                .first(where: { $0.language?.lowercased() == "japanese" })?
                .person.name
            let jpVa = jpVaRaw.flatMap { nonEmpty(formatMalPersonName($0)) }
            let roleLabel: String?
            if let jpVa {
                roleLabel = "CV: \(jpVa)"
            } else {
                roleLabel = nonEmpty(charEntry.role)
            }
            let photoURL = nonEmpty(charEntry.character.images?.jpg?.largeImageUrl)
                ?? nonEmpty(charEntry.character.images?.jpg?.imageUrl)
            cast.append(
                CinemaCastMember(
                    id: "mal-char-\(charEntry.character.malId)",
                    name: charName,
                    role: roleLabel,
                    photoURL: photoURL
                )
            )
            if cast.count >= 12 { break }
        }

        return CinemaTitleDetail(
            mediaType: .anime,
            tmdbId: nil,
            imdbId: nil,
            malId: entry.malId,
            title: displayTitle,
            originalTitle: originalTitle,
            tagline: nil,
            posterURL: posterString.flatMap { URL(string: $0) },
            backdropURL: backdropString.flatMap { URL(string: $0) },
            overview: cleanSynopsis(entry.synopsis),
            year: year,
            releaseDateText: releaseText,
            statusText: localizeAnimeStatus(entry.status),
            rating: cleanRating,
            ratingSource: "MAL",
            durationText: durationText,
            runtimeMinutes: runtimeMinutes,
            genres: combinedGenres,
            directorOrStudio: studios.isEmpty ? nil : studios.joined(separator: ", "),
            productionStudios: studios.prefix(3).enumerated().map { CinemaStudioBadge(id: "anime-st-\($0.offset)-\($0.element.lowercased())", name: $0.element, logoURL: nil) },
            streamingPlatforms: [.crunchyroll],
            cast: cast,
            trailerKey: extractYouTubeKey(from: entry.trailer),
            totalSeasons: nil,
            totalEpisodes: entry.episodes
        )
    }

    private static func buildDetail(
        from media: AniListDetailMedia,
        requestedMalId: Int
    ) -> CinemaTitleDetail {
        let romaji = nonEmpty(media.title?.romaji)
        let english = nonEmpty(media.title?.english)
        let displayTitle = english ?? romaji ?? "Anime"
        let originalTitle = romaji.flatMap {
            $0.caseInsensitiveCompare(displayTitle) == .orderedSame ? nil : $0
        }
        let runtime = media.duration.flatMap { $0 > 0 ? $0 : nil }
        let isMovie = media.format?.uppercased() == "MOVIE"
            || (media.episodes == 1 && (runtime ?? 0) >= 45)
        let durationText = formatAnimeDuration(
            minutes: runtime,
            episodes: media.episodes,
            isMovieFormat: isMovie
        )
        let studios = uniqueStrings((media.studios?.nodes ?? []).compactMap(\.name))
        let posterString = nonEmpty(media.coverImage?.extraLarge) ?? nonEmpty(media.coverImage?.large)
        let backdropString = nonEmpty(media.bannerImage)
        let trailerKey: String?
        if media.trailer?.site?.lowercased() == "youtube", let tid = nonEmpty(media.trailer?.id) {
            trailerKey = tid
        } else {
            trailerKey = nil
        }

        var seenIds: Set<Int> = []
        var cast: [CinemaCastMember] = []
        for edge in media.characters?.edges ?? [] {
            guard let node = edge.node, seenIds.insert(node.id).inserted else { continue }
            guard let name = nonEmpty(node.name?.full) else { continue }
            let vaName = edge.voiceActors?.compactMap { nonEmpty($0.name?.full) }.first
            let roleLabel: String?
            if let vaName {
                roleLabel = "CV: \(vaName)"
            } else {
                roleLabel = nonEmpty(edge.role)?.capitalized
            }
            cast.append(
                CinemaCastMember(
                    id: "anilist-char-\(node.id)",
                    name: name,
                    role: roleLabel,
                    photoURL: nonEmpty(node.image?.large)
                )
            )
            if cast.count >= 12 { break }
        }

        return CinemaTitleDetail(
            mediaType: .anime,
            tmdbId: nil,
            imdbId: nil,
            malId: media.idMal ?? requestedMalId,
            title: displayTitle,
            originalTitle: originalTitle,
            tagline: nil,
            posterURL: posterString.flatMap { URL(string: $0) },
            backdropURL: backdropString.flatMap { URL(string: $0) },
            overview: cleanSynopsis(media.description),
            year: media.seasonYear,
            releaseDateText: media.seasonYear.map { String($0) },
            statusText: localizeAnimeStatus(media.status),
            rating: media.averageScore.flatMap { $0 > 0 ? Double($0) / 10.0 : nil },
            ratingSource: "AniList",
            durationText: durationText,
            runtimeMinutes: runtime,
            genres: uniqueStrings(media.genres ?? []),
            directorOrStudio: studios.isEmpty ? nil : studios.joined(separator: ", "),
            productionStudios: studios.prefix(3).enumerated().map { CinemaStudioBadge(id: "anime-st-\($0.offset)-\($0.element.lowercased())", name: $0.element, logoURL: nil) },
            streamingPlatforms: [.crunchyroll],
            cast: cast,
            trailerKey: trailerKey,
            totalSeasons: nil,
            totalEpisodes: media.episodes
        )
    }

    private static func nonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func uniqueStrings(_ items: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for item in items {
            guard let clean = nonEmpty(item) else { continue }
            if seen.insert(clean.lowercased()).inserted {
                result.append(clean)
            }
        }
        return result
    }

    private static func formatMalPersonName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = trimmed.split(separator: ",", omittingEmptySubsequences: false)
        guard pieces.count == 2 else { return trimmed }
        let last = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let first = pieces[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, !last.isEmpty else { return trimmed }
        return "\(first) \(last)"
    }

    private static func cleanSynopsis(_ raw: String?) -> String? {
        guard var text = nonEmpty(raw) else { return nil }
        for tag in ["<br>", "<br/>", "<br />", "<i>", "</i>", "<b>", "</b>"] {
            text = text.replacingOccurrences(of: tag, with: tag.hasPrefix("<br") ? "\n" : "")
        }
        if let range = text.range(of: "[Written by MAL Rewrite]") {
            text.removeSubrange(range)
        }
        return nonEmpty(text)
    }

    private static func parseDurationMinutes(_ raw: String?) -> Int? {
        guard let clean = nonEmpty(raw)?.lowercased() else { return nil }
        let tokens = clean.split(whereSeparator: \.isWhitespace).map { String($0) }
        var totalMinutes = 0
        for idx in tokens.indices {
            guard let value = Int(tokens[idx]), idx + 1 < tokens.count else { continue }
            let unit = tokens[idx + 1]
            if unit.hasPrefix("hr") || unit.hasPrefix("hour") {
                totalMinutes += value * 60
            } else if unit.hasPrefix("min") {
                totalMinutes += value
            }
        }
        return totalMinutes > 0 ? totalMinutes : nil
    }

    private static func formatAnimeDuration(minutes: Int?, episodes: Int?, isMovieFormat: Bool) -> String? {
        if isMovieFormat, let minutes, minutes > 0 {
            let hours = minutes / 60
            let mins = minutes % 60
            if hours > 0 && mins > 0 {
                return AppStrings.t("\(hours)j \(mins)m", en: "\(hours)h \(mins)m")
            }
            if hours > 0 {
                return AppStrings.t("\(hours)j", en: "\(hours)h")
            }
            return AppStrings.t("\(mins) mnt", en: "\(mins) min")
        }
        var parts: [String] = []
        if let minutes, minutes > 0 {
            parts.append(AppStrings.t("\(minutes) mnt/ep", en: "\(minutes) min/ep"))
        }
        if let episodes, episodes > 0 {
            parts.append("\(episodes) Ep")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func localizeAnimeStatus(_ raw: String?) -> String? {
        guard let status = nonEmpty(raw) else { return nil }
        switch status.lowercased() {
        case "finished airing", "finished":
            return AppStrings.t("Tamat", en: "Finished Airing")
        case "currently airing", "releasing":
            return AppStrings.t("Sedang Tayang", en: "Currently Airing")
        case "not yet aired", "not_yet_released":
            return AppStrings.t("Belum Tayang", en: "Not Yet Aired")
        case "cancelled", "canceled":
            return AppStrings.t("Dibatalkan", en: "Cancelled")
        case "hiatus":
            return AppStrings.t("Hiatus", en: "Hiatus")
        default:
            return status
        }
    }

    private static func extractYouTubeKey(from trailer: JikanTrailer?) -> String? {
        guard let trailer else { return nil }
        if let ytId = nonEmpty(trailer.youtubeId) { return ytId }
        if let embed = nonEmpty(trailer.embedUrl), let url = URL(string: embed) {
            let parts = url.pathComponents
            if let embedIdx = parts.firstIndex(of: "embed"), embedIdx + 1 < parts.count {
                if let key = nonEmpty(parts[embedIdx + 1]) { return key }
            }
        }
        if let rawUrl = nonEmpty(trailer.url),
           let comps = URLComponents(string: rawUrl),
           let key = nonEmpty(comps.queryItems?.first(where: { $0.name == "v" })?.value) {
            return key
        }
        return nil
    }

    // MARK: - Title Matching Heuristics

    private static func normalizeTitle(_ raw: String) -> String {
        let allowed = raw.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(allowed)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func pickBestMatch(
        candidates: [AnimeSearchItem],
        targetNormalized: String,
        year: Int?
    ) -> AnimeSearchItem? {
        guard !candidates.isEmpty else { return nil }
        var bestItem = candidates[0]
        var bestScore = Int.min
        for (index, item) in candidates.enumerated() {
            var score = max(0, 15 - index)
            let normRomaji = normalizeTitle(item.title)
            let normEng = item.titleEnglish.map(normalizeTitle) ?? ""
            if normRomaji == targetNormalized || normEng == targetNormalized { score += 100 }
            else if normRomaji.contains(targetNormalized) || normEng.contains(targetNormalized) { score += 45 }
            if let year, let itemYear = item.year {
                let diff = abs(itemYear - year)
                if diff == 0 { score += 30 } else if diff == 1 { score += 15 }
            }
            if score > bestScore { bestScore = score; bestItem = item }
        }
        return bestItem
    }
}
