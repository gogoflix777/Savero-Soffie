import Foundation

// MARK: - 4-Layer Accurate Skip Segments Fetcher (TheIntroDB v4 + AniSkip v2)

actor CinemaMediaSegmentsService {
    static let shared = CinemaMediaSegmentsService()

    private let session: URLSession
    private var cache: [String: MediaSkipSegments] = [:]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 10
        self.session = URLSession(configuration: cfg)
    }

    func fetchSegments(for item: CinemaPlaybackItem) async -> MediaSkipSegments {
        let key = "\(item.mediaType.rawValue):\(item.externalId):s\(item.season)e\(item.episode)"
        if let hit = cache[key] { return hit }

        // Layer 1: TheIntroDB v4 (Movies, TV, K-Drama, Anime)
        if let tmdbId = item.tmdbId, tmdbId > 0 {
            let tidb = await fetchTheIntroDB(
                mediaType: item.mediaType,
                tmdbId: tmdbId,
                season: item.season,
                episode: item.episode
            )
            if !tidb.isEmpty {
                cache[key] = tidb
                return tidb
            }
        }

        // Layer 2: AniSkip v2 (Anime OP/ED/Recap fallback via MAL ID or ARM resolver)
        if item.mediaType == .anime || item.mediaType == .tv {
            var resolvedMalId = item.malId
            if resolvedMalId == nil, let tmdbId = item.tmdbId, tmdbId > 0 {
                resolvedMalId = await resolveArmFirstMalId(tmdbId: tmdbId)
            }
            if let malId = resolvedMalId, malId > 0 {
                let aniskip = await fetchAniSkip(malId: malId, episode: item.episode)
                if !aniskip.isEmpty {
                    cache[key] = aniskip
                    return aniskip
                }
            }
        }

        cache[key] = .empty
        return .empty
    }

    private func fetchTheIntroDB(
        mediaType: CinemaMediaType,
        tmdbId: Int,
        season: Int,
        episode: Int
    ) async -> MediaSkipSegments {
        let urlStr: String
        if mediaType == .movie {
            urlStr = "https://api.theintrodb.org/v4/media?tmdb_id=\(tmdbId)"
        } else {
            urlStr = "https://api.theintrodb.org/v4/media?tmdb_id=\(tmdbId)&season=\(max(1, season))&episode=\(max(1, episode))"
        }
        guard let url = URL(string: urlStr) else { return .empty }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("SaveroSoffie/1.26 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .empty
        }
        return Self.parseTheIntroDB(raw)
    }

    private func fetchAniSkip(malId: Int, episode: Int) async -> MediaSkipSegments {
        let ep = max(1, episode)
        let urlStr = "https://api.aniskip.com/v2/skip-times/\(malId)/\(ep)?types=op&types=mixed-op&types=ed&types=mixed-ed&types=recap&episodeLength=0"
        guard let url = URL(string: urlStr) else { return .empty }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("SaveroSoffie/1.26 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .empty
        }
        return Self.parseAniSkip(raw)
    }

    private func resolveArmFirstMalId(tmdbId: Int) async -> Int? {
        guard let url = URL(string: "https://arm.haglund.dev/api/v2/themoviedb?id=\(tmdbId)&include=myanimelist") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        for row in arr {
            if let mal = row["myanimelist"] as? Int, mal > 0 { return mal }
        }
        return nil
    }

    nonisolated static func parseTheIntroDB(_ json: [String: Any]) -> MediaSkipSegments {
        func parseArr(_ key: String) -> [MediaSegment] {
            guard let arr = json[key] as? [[String: Any]] else { return [] }
            return arr.compactMap { entry in
                let startMs = (entry["start_ms"] as? NSNumber)?.doubleValue ?? 0
                let startSec = max(0, startMs / 1000.0)
                let endSec = (entry["end_ms"] as? NSNumber).map { max(0, $0.doubleValue / 1000.0) }
                if let endSec, endSec <= startSec + 1.0 { return nil }
                return MediaSegment(startSec: startSec, endSec: endSec)
            }
        }
        let recap = parseArr("recap")
        let intro = parseArr("intro")
        let credits = parseArr("credits")
        let preview = parseArr("preview")
        let hasAny = !recap.isEmpty || !intro.isEmpty || !credits.isEmpty || !preview.isEmpty
        return MediaSkipSegments(
            source: hasAny ? .theIntroDb : .none,
            recap: recap,
            intro: intro,
            credits: credits,
            preview: preview
        )
    }

    nonisolated static func parseAniSkip(_ json: [String: Any]) -> MediaSkipSegments {
        guard let results = json["results"] as? [[String: Any]] else { return .empty }
        var out = MediaSkipSegments.empty
        for entry in results {
            guard let kindStr = entry["skipType"] as? String,
                  let interval = entry["interval"] as? [String: Any],
                  let start = (interval["startTime"] as? NSNumber)?.doubleValue else {
                continue
            }
            let end = (interval["endTime"] as? NSNumber)?.doubleValue
            if let end, end <= start + 1.0 { continue }
            let seg = MediaSegment(startSec: max(0, start), endSec: end.map { max(0, $0) })
            switch kindStr {
            case "op", "mixed-op": out.intro.append(seg)
            case "ed", "mixed-ed": out.credits.append(seg)
            case "recap": out.recap.append(seg)
            default: break
            }
        }
        if !out.isEmpty { out.source = .aniSkip }
        return out
    }
}
