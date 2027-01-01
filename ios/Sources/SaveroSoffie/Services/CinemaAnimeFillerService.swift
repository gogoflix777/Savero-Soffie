import Foundation

// MARK: - Free Zero-Key Anime Filler & Canon Detector
// Mirrors Desktop: Supabase cache (7d) -> ARM -> Jikan v4 + AnimeFillerList HTML parser

actor CinemaAnimeFillerService {
    static let shared = CinemaAnimeFillerService()

    private let session: URLSession
    private var memoryCache: [Int: CinemaAnimeFillerData] = [:]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 16
        self.session = URLSession(configuration: cfg)
    }

    func fetchFillerData(tmdbId: Int, title: String, totalSeasons: Int) async -> CinemaAnimeFillerData? {
        guard tmdbId > 0 else { return nil }
        if let hit = memoryCache[tmdbId] { return hit }

        // 1. Check shared Supabase `cinema_anime_filler_cache` first
        if let cached = try? await SupabaseService.shared.loadCinemaAnimeFillerCache(tmdbId: tmdbId),
           Self.isFresh(cached.fetchedAt, maxDays: 7),
           !cached.episodes.isEmpty {
            memoryCache[tmdbId] = cached
            return cached
        }

        // 2. Parallel ARM -> Jikan + AnimeFillerList fetch
        async let jikanTask = fetchArmAndJikan(tmdbId: tmdbId, totalSeasons: totalSeasons)
        async let aflTask = fetchAnimeFillerList(title: title)

        let ((malIds, jikanEpisodes), aflEpisodes) = await (jikanTask, aflTask)

        var finalEpisodes: [AnimeEpisodeFillerEntry]
        let source: String
        if !jikanEpisodes.isEmpty {
            let (merged, upgraded) = Self.mergeJikanWithAFL(jikanEpisodes, afl: aflEpisodes)
            finalEpisodes = merged
            source = upgraded ? "jikan+afl" : "jikan"
        } else if !aflEpisodes.isEmpty {
            finalEpisodes = aflEpisodes
            source = "animefillerlist"
        } else {
            return nil
        }

        var data = CinemaAnimeFillerData(
            tmdbId: tmdbId,
            malIds: malIds,
            source: source,
            episodes: finalEpisodes,
            canonCount: 0,
            fillerCount: 0,
            mixedCount: 0,
            recapCount: 0,
            fetchedAt: ISO8601Cache.nowString()
        )
        data.recomputeCounts()
        memoryCache[tmdbId] = data

        let toPersist = data
        Task.detached(priority: .utility) {
            try? await SupabaseService.shared.upsertCinemaAnimeFillerCache(toPersist)
        }
        return data
    }

    private func fetchArmAndJikan(tmdbId: Int, totalSeasons: Int) async -> ([Int], [AnimeEpisodeFillerEntry]) {
        let malIds = await resolveArmMalIds(tmdbId: tmdbId)
        guard !malIds.isEmpty else { return ([], []) }

        let isSeasonal = malIds.count > 1 && totalSeasons > 1
        let targets: [(malId: Int, season: Int?, maxPages: Int)]
        if isSeasonal {
            targets = Array(malIds.prefix(6)).enumerated().map { ($0.element, $0.offset + 1, 3) }
        } else {
            targets = [(malIds[0], nil, 10)]
        }

        var out: [AnimeEpisodeFillerEntry] = []
        var seen = Set<String>()
        var madeReq = false

        outer: for target in targets {
            for page in 1...target.maxPages {
                if madeReq {
                    try? await Task.sleep(nanoseconds: 360_000_000)
                }
                madeReq = true
                guard let url = URL(string: "https://api.jikan.moe/v4/anime/\(target.malId)/episodes?page=\(page)") else {
                    break
                }
                var req = URLRequest(url: url)
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                guard let (data, resp) = try? await session.data(for: req),
                      let http = resp as? HTTPURLResponse else {
                    break outer
                }
                if http.statusCode == 429 || http.statusCode >= 500 { break outer }
                guard (200...299).contains(http.statusCode),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rows = json["data"] as? [[String: Any]] else {
                    break
                }
                if rows.isEmpty { break }
                for item in rows {
                    let epNum = (item["mal_id"] as? Int) ?? (item["episode_number"] as? Int) ?? 0
                    guard epNum > 0 else { continue }
                    let key = "\(target.season ?? 0):\(epNum)"
                    guard seen.insert(key).inserted else { continue }
                    let isRecap = (item["recap"] as? Bool) ?? false
                    let isFiller = (item["filler"] as? Bool) ?? false
                    let kind: AnimeFillerKind = isRecap ? .recap : (isFiller ? .filler : .canon)
                    let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    out.append(AnimeEpisodeFillerEntry(
                        episodeNumber: epNum,
                        seasonNumber: target.season,
                        kind: kind,
                        title: title?.isEmpty == true ? nil : title
                    ))
                }
                let hasNext = ((json["pagination"] as? [String: Any])?["has_next_page"] as? Bool) ?? false
                if !hasNext { break }
            }
        }
        return (malIds, out)
    }

    private func resolveArmMalIds(tmdbId: Int) async -> [Int] {
        guard let url = URL(string: "https://arm.haglund.dev/api/v2/themoviedb?id=\(tmdbId)&include=myanimelist") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        var seen = Set<Int>()
        var ids: [Int] = []
        for row in arr {
            if let mid = row["myanimelist"] as? Int, mid > 0, seen.insert(mid).inserted {
                ids.append(mid)
            }
        }
        return ids
    }

    private func fetchAnimeFillerList(title: String) async -> [AnimeEpisodeFillerEntry] {
        let slug = Self.slugifyAnimeTitle(title)
        guard !slug.isEmpty,
              let url = URL(string: "https://www.animefillerlist.com/shows/\(slug)") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return []
        }
        return Self.parseAnimeFillerListHTML(html)
    }

    private static func mergeJikanWithAFL(
        _ jikan: [AnimeEpisodeFillerEntry],
        afl: [AnimeEpisodeFillerEntry]
    ) -> ([AnimeEpisodeFillerEntry], Bool) {
        let mixedSet = Set(afl.filter { $0.seasonNumber == nil && $0.kind == .mixed }.map(\.episodeNumber))
        guard !mixedSet.isEmpty else { return (jikan, false) }
        var upgraded = false
        var out = jikan
        for i in out.indices {
            if out[i].seasonNumber == nil && out[i].kind != .recap && out[i].kind != .mixed && mixedSet.contains(out[i].episodeNumber) {
                out[i].kind = .mixed
                upgraded = true
            }
        }
        return (out, upgraded)
    }

    private static func parseAnimeFillerListHTML(_ html: String) -> [AnimeEpisodeFillerEntry] {
        guard let trRegex = try? NSRegularExpression(pattern: #"<tr([^>]*)>([\s\S]*?)</tr>"#, options: [.caseInsensitive]),
              let tdRegex = try? NSRegularExpression(pattern: #"<td([^>]*)>([\s\S]*?)</td>"#, options: [.caseInsensitive]) else {
            return []
        }
        let ns = html as NSString
        var out: [AnimeEpisodeFillerEntry] = []
        var seen = Set<Int>()

        for tr in trRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let trAttrs = ns.substring(with: tr.range(at: 1))
            let trBody = ns.substring(with: tr.range(at: 2))
            let tdNs = trBody as NSString
            let tds = tdRegex.matches(in: trBody, range: NSRange(location: 0, length: tdNs.length))
            guard tds.count >= 3 else { continue }

            let numText = stripTags(tdNs.substring(with: tds[0].range(at: 2)))
            guard let epNum = Int(numText), epNum > 0, seen.insert(epNum).inserted else { continue }

            let typeText = stripTags(tdNs.substring(with: tds[2].range(at: 2)))
            guard let kind = classifyAFL(trAttrs) ?? classifyAFL(typeText) else { continue }

            let epTitle = stripTags(tdNs.substring(with: tds[1].range(at: 2)))
            out.append(AnimeEpisodeFillerEntry(
                episodeNumber: epNum,
                seasonNumber: nil,
                kind: kind,
                title: epTitle.isEmpty ? nil : epTitle
            ))
        }
        return out
    }

    private static func classifyAFL(_ raw: String) -> AnimeFillerKind? {
        let lc = raw.lowercased()
        if lc.contains("mixed_canon") || lc.contains("mixed canon") || lc.contains("mixed-canon") { return .mixed }
        if lc.contains("manga_canon") || lc.contains("anime_canon") || lc.contains("manga canon") || lc.contains("anime canon") { return .canon }
        if lc.contains("recap") { return .recap }
        if lc.contains("filler") { return .filler }
        if lc.trimmingCharacters(in: .whitespacesAndNewlines) == "canon" { return .canon }
        return nil
    }

    private static func slugifyAnimeTitle(_ title: String) -> String {
        let folded = title.folding(options: .diacriticInsensitive, locale: .init(identifier: "en_US_POSIX"))
        var out = ""
        var prevHyphen = true
        for ch in folded {
            if ch == "'" || ch == "\u{2018}" || ch == "\u{2019}" { continue }
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                out.append(ch.lowercased())
                prevHyphen = false
            } else if !prevHyphen {
                out.append("-")
                prevHyphen = true
            }
        }
        if out.hasSuffix("-") { out.removeLast() }
        return out
    }

    private static func stripTags(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isFresh(_ iso: String?, maxDays: Double) -> Bool {
        guard let iso, let date = ISO8601Cache.date(from: iso) else { return false }
        return Date().timeIntervalSince(date) < maxDays * 86_400
    }
}
