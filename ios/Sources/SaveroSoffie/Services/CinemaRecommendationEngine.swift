import Foundation

// MARK: - Multi-Signal Cinema Recommendation Engine

actor CinemaRecommendationEngine {
    static let shared = CinemaRecommendationEngine()

    private struct Seed: Sendable {
        let key: String; let mediaType: CinemaMediaType; let tmdbId: Int?; let malId: Int?; let weight: Double
    }
    private struct ScoredCandidate: Sendable {
        let item: CinemaRecommendationItem; let score: Double; let genreIds: [Int]; let tie: Int
    }
    private struct Aggregate {
        var item: CinemaRecommendationItem; var weightedScore: Double
        var seedMatches: Int; var genreIds: Set<Int>; var tie: Int
    }
    private typealias SeedBatch = (weight: Double, genres: [Int], candidates: [ScoredCandidate])

    private var relatedCache: [String: (items: [CinemaRecommendationItem], expiry: Date)] = [:]
    private var coupleCache: [String: (items: [CinemaRecommendationItem], expiry: Date)] = [:]
    private let relatedTTL: TimeInterval = 1_800, coupleTTL: TimeInterval = 900

    // MARK: - Related Titles (Single-Title Detail Recommendations)

    func relatedTo(
        mediaType: CinemaMediaType, tmdbId: Int?, malId: Int?,
        seedGenres: [String] = [], excludeIds: Set<String> = [], limit: Int = 12
    ) async -> [CinemaRecommendationItem] {
        guard limit > 0 else { return [] }
        let genreSig = seedGenres.map { $0.lowercased() }.sorted().joined(separator: ",")
        let cacheKey = "\(mediaType.rawValue):\(tmdbId ?? 0):\(malId ?? 0):\(genreSig)"
        let now = Date()
        if let hit = relatedCache[cacheKey], hit.expiry > now {
            return Array(hit.items.filter { !Self.isExcluded($0, excludeIds: excludeIds) }.prefix(limit))
        }
        let ranked: [CinemaRecommendationItem]
        if mediaType == .anime {
            guard let malId, malId > 0 else { return [] }
            ranked = await Self.scoreAnimeCandidates(malId: malId).map(\.item)
        } else {
            guard let tmdbId, tmdbId > 0 else { return [] }
            let (_, scored) = await Self.scoreTmdbCandidates(
                mediaType: mediaType, tmdbId: tmdbId, extraGenreIds: TmdbGenreCatalog.genreIds(from: seedGenres)
            )
            ranked = scored.map(\.item)
        }
        if !ranked.isEmpty {
            if relatedCache.count > 80 { relatedCache = relatedCache.filter { $0.value.expiry > now } }
            relatedCache[cacheKey] = (Array(ranked.prefix(24)), now.addingTimeInterval(relatedTTL))
        }
        return Array(ranked.filter { !Self.isExcluded($0, excludeIds: excludeIds) }.prefix(limit))
    }

    // MARK: - Personalized Couple Feed (Multi-Seed Cross-Consensus)

    func personalizedForCouple(
        myHistory: [CinemaWatchProgressRow], partnerHistory: [CinemaWatchProgressRow],
        movies: [MovieItem], series: [TvSeriesItem], limit: Int = 14
    ) async -> [CinemaRecommendationItem] {
        guard limit > 0 else { return [] }
        let seeds = Self.buildSeeds(myHistory: myHistory, partnerHistory: partnerHistory, movies: movies, series: series)
        let (excludedKeys, watchlistKeys) = Self.buildExclusionAndWatchlist(seeds: seeds, myHistory: myHistory, movies: movies, series: series)
        let sig = seeds.map { "\($0.key):\($0.weight)" }.joined(separator: "|") + "#e\(excludedKeys.count)#w\(watchlistKeys.count)"
        let now = Date()
        if let hit = coupleCache[sig], hit.expiry > now { return Array(hit.items.prefix(limit)) }
        if seeds.isEmpty {
            let fallback = await Self.coldStartTrending(limit: max(limit, 16))
            if !fallback.isEmpty { coupleCache[sig] = (fallback, now.addingTimeInterval(coupleTTL)) }
            return Array(fallback.prefix(limit))
        }

        let rated = movies.filter { max($0.ratingSavero ?? 0, $0.ratingSoffie ?? 0) >= 4 }
        var likedGenres = TmdbGenreCatalog.genreIds(from: (rated.isEmpty ? movies : rated).flatMap { $0.genres ?? [] })
        var batches: [SeedBatch] = []
        await withTaskGroup(of: SeedBatch.self) { group in
            for seed in seeds { group.addTask { await Self.fetchBatch(for: seed) } }
            for await batch in group { batches.append(batch) }
        }
        var aggregates: [String: Aggregate] = [:]
        for batch in batches {
            likedGenres.formUnion(batch.genres)
            for cand in batch.candidates where !excludedKeys.contains(cand.item.id) {
                let key = cand.item.id
                if var agg = aggregates[key] {
                    agg.weightedScore += batch.weight * cand.score; agg.seedMatches += 1
                    agg.genreIds.formUnion(cand.genreIds); agg.tie = max(agg.tie, cand.tie)
                    aggregates[key] = agg
                } else {
                    aggregates[key] = Aggregate(item: cand.item, weightedScore: batch.weight * cand.score, seedMatches: 1, genreIds: Set(cand.genreIds), tie: cand.tie)
                }
            }
        }
        let expandedLiked = TmdbGenreCatalog.expandEquivalents(likedGenres)
        let ranked = aggregates.values.map { agg -> (CinemaRecommendationItem, Double, Int) in
            let matched = agg.genreIds.filter { expandedLiked.contains($0) }.sorted()
            let isWatchlist = watchlistKeys.contains(agg.item.id)
            var total = agg.weightedScore + Double(matched.count) * 8.0
            if agg.seedMatches >= 2 { total += 30.0 * Double(agg.seedMatches - 1) }
            if isWatchlist { total += 6.0 }
            let tag: String?
            if agg.seedMatches >= 2 { tag = AppStrings.t("Cocok", en: "Match") }
            else if isWatchlist { tag = "Watchlist" }
            else { tag = matched.first.flatMap(TmdbGenreCatalog.compactTag(for:)) ?? agg.item.reasonTag }
            return (Self.retagged(agg.item, tag: tag), total, agg.tie)
        }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 > $1.2 }

        let topItems = Array(ranked.prefix(24).map(\.0))
        if !topItems.isEmpty {
            if coupleCache.count > 24 { coupleCache = coupleCache.filter { $0.value.expiry > now } }
            coupleCache[sig] = (topItems, now.addingTimeInterval(coupleTTL))
        }
        return Array(topItems.prefix(limit))
    }

    // MARK: - Multi-Signal Scoring (Nonisolated Pure Async)

    private static func fetchBatch(for seed: Seed) async -> SeedBatch {
        if seed.mediaType == .anime, let mid = seed.malId, mid > 0 { return (seed.weight, [], await scoreAnimeCandidates(malId: mid)) }
        if let tid = seed.tmdbId, tid > 0 {
            let (gIds, cands) = await scoreTmdbCandidates(mediaType: seed.mediaType, tmdbId: tid, extraGenreIds: [])
            return (seed.weight, gIds, cands)
        }
        return (seed.weight, [], [])
    }

    private static func scoreTmdbCandidates(
        mediaType: CinemaMediaType, tmdbId: Int, extraGenreIds: Set<Int>
    ) async -> ([Int], [ScoredCandidate]) {
        let isMovie = mediaType == .movie
        async let recsTask = isMovie ? TmdbService.shared.fetchMovieRecommendations(tmdbId: tmdbId) : TmdbService.shared.fetchTvRecommendations(tmdbId: tmdbId)
        async let simTask = isMovie ? TmdbService.shared.fetchMovieSimilar(tmdbId: tmdbId) : TmdbService.shared.fetchTvSimilar(tmdbId: tmdbId)
        async let genreTask = isMovie ? TmdbService.shared.fetchMovieGenreIds(tmdbId: tmdbId) : TmdbService.shared.fetchTvGenreIds(tmdbId: tmdbId)
        let (recs, similar, seedIds) = await (recsTask, simTask, genreTask)

        let seedGenres = TmdbGenreCatalog.expandEquivalents(Set(seedIds).union(extraGenreIds))
        var merged: [Int: (cand: TmdbRecommendationCandidate, recRank: Int?, simRank: Int?)] = [:]
        for (idx, c) in recs.enumerated() where c.id != tmdbId { merged[c.id] = (c, idx, nil) }
        for (idx, c) in similar.enumerated() where c.id != tmdbId {
            merged[c.id] = merged[c.id].map { ($0.cand, $0.recRank, idx) } ?? (c, nil, idx)
        }
        let scored = merged.values.map { entry -> ScoredCandidate in
            let c = entry.cand
            var score = min(c.popularity / 100.0, 2.0)
            if let r = entry.recRank { score += max(0.0, 48.0 - Double(r) * 1.6) }
            if let s = entry.simRank { score += max(0.0, 28.0 - Double(s) * 1.1) }
            if entry.recRank != nil && entry.simRank != nil { score += 22.0 }
            let shared = c.genreIds.filter { seedGenres.contains($0) }
            score += Double(shared.count) * 14.0
            if c.voteCount < 5 { score -= 12.0 }
            else { score += (c.voteAverage - 5.5) * 4.5 + (c.voteCount >= 100 ? 4.0 : 0.0) }
            let item = c.toRecommendationItem(reasonTag: shared.first.flatMap(TmdbGenreCatalog.compactTag(for:)))
            return ScoredCandidate(item: item, score: score, genreIds: c.genreIds, tie: c.voteCount)
        }.sorted { $0.score != $1.score ? $0.score > $1.score : $0.tie > $1.tie }
        return (seedIds, scored)
    }

    private static func scoreAnimeCandidates(malId: Int) async -> [ScoredCandidate] {
        let raw = await AnimeCatalogService.shared.fetchAnimeRecommendations(malId: malId)
        return raw.compactMap { c -> ScoredCandidate? in
            guard c.malId > 0, c.malId != malId else { return nil }
            let score = log2(Double(max(0, c.votes) + 1)) * 18.0 + ((c.score ?? 7.0) - 6.0) * 5.0
            let tag = c.votes >= 15 ? AppStrings.t("Serupa", en: "Match") : nil
            return ScoredCandidate(item: c.toRecommendationItem(reasonTag: tag), score: score, genreIds: [], tie: c.votes)
        }.sorted { $0.score != $1.score ? $0.score > $1.score : $0.tie > $1.tie }
    }

    private static func coldStartTrending(limit: Int) async -> [CinemaRecommendationItem] {
        async let moviesTask = TmdbService.shared.fetchTrendingFallback(kind: .movie)
        async let tvTask = TmdbService.shared.fetchTrendingFallback(kind: .tv)
        let (movies, shows) = await (moviesTask, tvTask)
        var out: [CinemaRecommendationItem] = []
        let tag = AppStrings.t("Populer", en: "Trending")
        for idx in 0..<max(movies.count, shows.count) where out.count < limit {
            if idx < movies.count { out.append(movies[idx].toRecommendationItem(reasonTag: tag)) }
            if idx < shows.count && out.count < limit { out.append(shows[idx].toRecommendationItem(reasonTag: tag)) }
        }
        return out
    }

    // MARK: - Seeds & Exclusions

    private static func rowSeed(_ row: CinemaWatchProgressRow, _ weight: Double) -> Seed? {
        let mt = row.resolvedMediaType
        if mt == .anime, let mid = row.malId, mid > 0 { return Seed(key: "anime-mal-\(mid)", mediaType: .anime, tmdbId: nil, malId: mid, weight: weight) }
        guard mt != .anime, let tid = row.tmdbId, tid > 0 else { return nil }
        return Seed(key: "\(mt.rawValue)-tmdb-\(tid)", mediaType: mt, tmdbId: tid, malId: nil, weight: weight)
    }

    private static func buildSeeds(
        myHistory: [CinemaWatchProgressRow], partnerHistory: [CinemaWatchProgressRow],
        movies: [MovieItem], series: [TvSeriesItem]
    ) -> [Seed] {
        let mySorted = myHistory.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }
        let partnerSorted = partnerHistory.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }
        var seeds: [Seed] = []; var used: Set<String> = []
        func push(_ s: Seed?) { if seeds.count < 4, let s, used.insert(s.key).inserted { seeds.append(s) } }
        func tmdb(_ mt: CinemaMediaType, _ id: Int?, _ w: Double) -> Seed? {
            id.flatMap { $0 > 0 ? Seed(key: "\(mt.rawValue)-tmdb-\($0)", mediaType: mt, tmdbId: $0, malId: nil, weight: w) : nil }
        }
        push(mySorted.compactMap { rowSeed($0, 1.35) }.first)
        push(partnerSorted.compactMap { rowSeed($0, 1.25) }.first { !used.contains($0.key) })
        let topMovie = movies.filter { ($0.tmdbId ?? 0) > 0 && max($0.ratingSavero ?? 0, $0.ratingSoffie ?? 0) >= 4 }
            .sorted { max($0.ratingSavero ?? 0, $0.ratingSoffie ?? 0) > max($1.ratingSavero ?? 0, $1.ratingSoffie ?? 0) }
            .first { $0.tmdbId.map { !used.contains("movie-tmdb-\($0)") } ?? false }
        push(tmdb(.movie, topMovie?.tmdbId, 1.15))
        let activeTv = series.filter { ($0.tmdbId ?? 0) > 0 && $0.status.lowercased() != "completed" }
            .first { $0.tmdbId.map { !used.contains("tv-tmdb-\($0)") } ?? false }
        push(tmdb(.tv, activeTv?.tmdbId, 1.05))
        for row in mySorted + partnerSorted where seeds.count < 4 { push(rowSeed(row, 1.0)) }
        for m in movies where seeds.count < 4 { push(tmdb(.movie, m.tmdbId, 0.95)) }
        for s in series where seeds.count < 4 { push(tmdb(.tv, s.tmdbId, 0.95)) }
        return seeds
    }

    private static func buildExclusionAndWatchlist(
        seeds: [Seed], myHistory: [CinemaWatchProgressRow], movies: [MovieItem], series: [TvSeriesItem]
    ) -> (Set<String>, Set<String>) {
        var excluded = Set(seeds.map(\.key)); var watchlist: Set<String> = []
        let mySorted = myHistory.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }
        for (idx, row) in mySorted.enumerated() where row.completed || idx < 6 {
            if let key = rowSeed(row, 1.0)?.key { excluded.insert(key) }
        }
        for m in movies where (m.tmdbId ?? 0) > 0 {
            let key = "movie-tmdb-\(m.tmdbId ?? 0)"
            if m.status == "together" || m.status == "watched" || (m.watchedDate?.isEmpty == false) { excluded.insert(key) }
            else if !excluded.contains(key) { watchlist.insert(key) }
        }
        for s in series where (s.tmdbId ?? 0) > 0 {
            let key = "tv-tmdb-\(s.tmdbId ?? 0)"; let st = s.status.lowercased()
            if st == "completed" || st == "finished" { excluded.insert(key) }
            else if !excluded.contains(key) { watchlist.insert(key) }
        }
        return (excluded, watchlist)
    }

    private static func isExcluded(_ item: CinemaRecommendationItem, excludeIds: Set<String>) -> Bool {
        guard !excludeIds.isEmpty else { return false }
        if excludeIds.contains(item.id) { return true }
        if let mid = item.malId, item.mediaType == .anime { return excludeIds.contains("mal:\(mid)") || excludeIds.contains("anime:mal:\(mid)") }
        if let tid = item.tmdbId {
            let mt = item.mediaType.rawValue
            return excludeIds.contains("tmdb:\(tid)") || excludeIds.contains("\(mt):tmdb:\(tid)") || excludeIds.contains("tmdb-\(tid)") || excludeIds.contains("series-tmdb-\(tid)")
        }
        return false
    }

    private static func retagged(_ item: CinemaRecommendationItem, tag: String?) -> CinemaRecommendationItem {
        CinemaRecommendationItem(id: item.id, mediaType: item.mediaType, tmdbId: item.tmdbId, malId: item.malId, title: item.title, posterURL: item.posterURL, backdropURL: item.backdropURL, overview: item.overview, year: item.year, rating: item.rating, totalEpisodes: item.totalEpisodes, reasonTag: tag)
    }
}
