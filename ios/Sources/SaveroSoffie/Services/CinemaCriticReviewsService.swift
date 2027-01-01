import Foundation

// MARK: - Free Zero-Key Critic Scores & Reception Aggregator
// Mirrors Desktop: Supabase cache (7d) -> Wikidata SPARQL + Rotten Tomatoes Scorecard + Metacritic + Wikipedia + TMDB Reviews

actor CinemaCriticReviewsService {
    static let shared = CinemaCriticReviewsService()

    private let session: URLSession
    private var memoryCache: [String: CinemaCriticReviews] = [:]

    private static let criticUA = "SaveroSoffieIOS/1.26 (couple cinema app)"
    private static let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: cfg)
    }

    func fetchReviews(
        mediaType: CinemaMediaType,
        tmdbId: Int,
        imdbId: String?,
        title: String,
        releaseYear: Int?
    ) async -> CinemaCriticReviews {
        let dbType = mediaType == .movie ? "movie" : "tv"
        let key = "\(dbType):\(tmdbId)"
        if let hit = memoryCache[key] { return hit }

        // 1. Check shared Supabase `cinema_critic_cache` first (shared between Desktop & iOS!)
        if let cached = try? await SupabaseService.shared.loadCinemaCriticCache(mediaType: dbType, tmdbId: tmdbId),
           Self.isFresh(cached.fetchedAt, maxDays: 7),
           cached.hasAnyContent {
            memoryCache[key] = cached
            return cached
        }

        // 2. Live zero-key fan-out
        let cleanImdb = Self.normalizeImdb(imdbId)
        async let wikiTask = cleanImdb != nil ? fetchWikidata(imdbId: cleanImdb!) : WikidataResult()
        async let tmdbReviewsTask = TmdbService.shared.fetchReviews(mediaType: mediaType, tmdbId: tmdbId)

        let (wd, tmdbReviews) = await (wikiTask, tmdbReviewsTask)

        async let rtTask = fetchRottenTomatoes(
            wikidataSlug: wd.rtSlug,
            title: title,
            releaseYear: releaseYear,
            mediaType: mediaType
        )
        async let mcTask: Int? = wd.metacriticScore != nil
            ? wd.metacriticScore
            : fetchMetacritic(wikidataSlug: wd.mcSlug, title: title, releaseYear: releaseYear, mediaType: mediaType)
        async let wpTask = fetchWikipediaReception(
            pageTitle: wd.wikipediaPage,
            title: title,
            releaseYear: releaseYear,
            mediaType: mediaType
        )

        let (rt, mc, wp) = await (rtTask, mcTask, wpTask)

        let result = CinemaCriticReviews(
            mediaType: dbType,
            tmdbId: tmdbId,
            imdbId: cleanImdb ?? imdbId,
            rottenTomatoesPct: rt.criticsPct ?? wd.rottenTomatoesPct,
            rottenTomatoesCriticsCertified: rt.criticsCertified,
            rottenTomatoesAudiencePct: rt.audiencePct,
            rottenTomatoesAudienceCertified: rt.audienceCertified,
            metacriticScore: wd.metacriticScore ?? mc,
            imdbRating: wd.imdbRating,
            wikipediaUrl: wp.url ?? wd.wikipediaPage.flatMap(Self.buildWikipediaURL),
            wikipediaSummary: wp.summary,
            tmdbReviews: tmdbReviews,
            fetchedAt: ISO8601Cache.nowString()
        )
        memoryCache[key] = result

        if result.hasAnyContent {
            Task.detached(priority: .utility) {
                try? await SupabaseService.shared.upsertCinemaCriticCache(result)
            }
        }
        return result
    }

    // MARK: - Wikidata SPARQL

    private struct WikidataResult: Sendable {
        var rottenTomatoesPct: Int?
        var metacriticScore: Int?
        var imdbRating: Double?
        var wikipediaPage: String?
        var rtSlug: String?
        var mcSlug: String?
    }

    private func fetchWikidata(imdbId: String) async -> WikidataResult {
        let query = "SELECT ?article ?rtId ?mcId ?score ?det WHERE { ?item wdt:P345 \"\(imdbId)\" . OPTIONAL { ?article schema:about ?item ; schema:isPartOf <https://en.wikipedia.org/> . } OPTIONAL { ?item wdt:P1258 ?rtId . } OPTIONAL { ?item wdt:P1712 ?mcId . } OPTIONAL { ?item p:P444 ?stmt . ?stmt ps:P444 ?score . OPTIONAL { ?stmt pq:P447 ?det . } } } LIMIT 64"
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://query.wikidata.org/sparql?query=\(encoded)&format=json") else {
            return WikidataResult()
        }
        var req = URLRequest(url: url)
        req.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        req.setValue(Self.criticUA, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [String: Any],
              let bindings = results["bindings"] as? [[String: Any]] else {
            return WikidataResult()
        }

        var out = WikidataResult()
        for row in bindings {
            if out.wikipediaPage == nil,
               let artUrl = (row["article"] as? [String: Any])?["value"] as? String {
                out.wikipediaPage = Self.extractWikipediaTitle(from: artUrl)
            }
            if out.rtSlug == nil,
               let rt = (row["rtId"] as? [String: Any])?["value"] as? String {
                out.rtSlug = Self.sanitizeSlug(rt)
            }
            if out.mcSlug == nil,
               let mc = (row["mcId"] as? [String: Any])?["value"] as? String {
                out.mcSlug = Self.sanitizeSlug(mc)
            }
            guard let score = (row["score"] as? [String: Any])?["value"] as? String,
                  let det = (row["det"] as? [String: Any])?["value"] as? String else {
                continue
            }
            let qid = det.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/").last.map(String.init) ?? ""
            switch qid {
            case "Q105584" where out.rottenTomatoesPct == nil && (score.contains("%") || score.contains("/")):
                out.rottenTomatoesPct = Self.parsePct(score)
            case "Q150248" where out.metacriticScore == nil:
                out.metacriticScore = Self.parsePct(score)
            case "Q37312" where out.imdbRating == nil:
                out.imdbRating = Self.parseImdbScore(score)
            default:
                break
            }
        }
        return out
    }

    // MARK: - Rotten Tomatoes Live Scorecard

    private struct RTScorecard: Sendable {
        var criticsPct: Int?
        var criticsCertified: Bool?
        var audiencePct: Int?
        var audienceCertified: Bool?
        var releaseYear: Int?
    }

    private func fetchRottenTomatoes(
        wikidataSlug: String?,
        title: String,
        releaseYear: Int?,
        mediaType: CinemaMediaType
    ) async -> RTScorecard {
        if let slug = wikidataSlug,
           let sc = await fetchRTPage(slug: slug),
           sc.criticsPct != nil || sc.audiencePct != nil {
            return sc
        }
        guard let base = Self.slugify(title, sep: "_") else { return RTScorecard() }
        let prefix = mediaType == .movie ? "m" : "tv"
        if let sc = await fetchRTPage(slug: "\(prefix)/\(base)") {
            let yearOK = releaseYear == nil || sc.releaseYear == nil || abs((releaseYear ?? 0) - (sc.releaseYear ?? 0)) <= 2
            if yearOK && (sc.criticsPct != nil || sc.audiencePct != nil) {
                return sc
            }
        }
        if let y = releaseYear, y > 1900,
           let sc = await fetchRTPage(slug: "\(prefix)/\(base)_\(y)"),
           sc.criticsPct != nil || sc.audiencePct != nil {
            return sc
        }
        return RTScorecard()
    }

    private func fetchRTPage(slug: String) async -> RTScorecard? {
        guard let url = URL(string: "https://www.rottentomatoes.com/\(slug)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        req.setValue(Self.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }

        var out = RTScorecard()
        if let ld = Self.extractScriptBody(html, marker: "application/ld+json"),
           let ldData = ld.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: ldData) as? [String: Any],
           let dc = obj["dateCreated"] as? String, dc.count >= 4,
           let y = Int(dc.prefix(4)), (1890...2100).contains(y) {
            out.releaseYear = y
        }
        if let scBody = Self.extractScriptBody(html, marker: "media-scorecard-json"),
           let scData = scBody.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: scData) as? [String: Any] {
            if let crit = obj["criticsScore"] as? [String: Any] {
                if let pctStr = crit["scorePercent"] as? String {
                    out.criticsPct = Self.parsePct(pctStr)
                }
                if out.criticsPct != nil {
                    out.criticsCertified = crit["certified"] as? Bool
                }
            }
            if let aud = obj["audienceScore"] as? [String: Any] {
                if let pctStr = aud["scorePercent"] as? String {
                    out.audiencePct = Self.parsePct(pctStr)
                }
                if out.audiencePct != nil {
                    out.audienceCertified = aud["certified"] as? Bool
                }
            }
            return out
        }
        return nil
    }

    // MARK: - Metacritic JSON-LD

    private func fetchMetacritic(
        wikidataSlug: String?,
        title: String,
        releaseYear: Int?,
        mediaType: CinemaMediaType
    ) async -> Int? {
        if let slug = wikidataSlug,
           let score = await fetchMCPage(slug: slug, expectedYear: nil) {
            return score
        }
        guard let base = Self.slugify(title, sep: "-") else { return nil }
        let prefix = mediaType == .movie ? "movie" : "tv"
        if let score = await fetchMCPage(slug: "\(prefix)/\(base)", expectedYear: releaseYear) {
            return score
        }
        if let y = releaseYear, y > 1900,
           let score = await fetchMCPage(slug: "\(prefix)/\(base)-\(y)", expectedYear: releaseYear) {
            return score
        }
        return nil
    }

    private func fetchMCPage(slug: String, expectedYear: Int?) async -> Int? {
        guard let url = URL(string: "https://www.metacritic.com/\(slug)/") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        req.setValue(Self.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8),
              let ld = Self.extractScriptBody(html, marker: "application/ld+json"),
              let ldData = ld.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: ldData) else {
            return nil
        }
        let obj: [String: Any]?
        if let dict = parsed as? [String: Any] {
            obj = dict
        } else if let arr = parsed as? [[String: Any]] {
            obj = arr.first
        } else {
            obj = nil
        }
        guard let obj else { return nil }
        if let wantYear = expectedYear,
           let datePub = obj["datePublished"] as? String, datePub.count >= 4,
           let gotYear = Int(datePub.prefix(4)), abs(wantYear - gotYear) > 2 {
            return nil
        }
        guard let agg = obj["aggregateRating"] as? [String: Any], let rv = agg["ratingValue"] else {
            return nil
        }
        if let num = rv as? NSNumber {
            let v = num.doubleValue
            return (v.isFinite && (0...100).contains(v)) ? Int(v.rounded()) : nil
        }
        if let str = rv as? String { return Self.parsePct(str) }
        return nil
    }

    // MARK: - Wikipedia Critical Reception

    private func fetchWikipediaReception(
        pageTitle: String?,
        title: String,
        releaseYear: Int?,
        mediaType: CinemaMediaType
    ) async -> (url: String?, summary: String?) {
        let resolvedPage: String?
        if let pageTitle, !pageTitle.isEmpty {
            resolvedPage = pageTitle
        } else {
            resolvedPage = await searchWikipediaPage(title: title, releaseYear: releaseYear, mediaType: mediaType)
        }
        guard let page = resolvedPage,
              let encPage = page.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let secURL = URL(string: "https://en.wikipedia.org/w/api.php?action=parse&page=\(encPage)&prop=sections&format=json&redirects=1") else {
            return (nil, nil)
        }
        var secReq = URLRequest(url: secURL)
        secReq.setValue(Self.criticUA, forHTTPHeaderField: "User-Agent")
        guard let (secData, secResp) = try? await session.data(for: secReq),
              let secHttp = secResp as? HTTPURLResponse, (200...299).contains(secHttp.statusCode),
              let secJson = try? JSONSerialization.jsonObject(with: secData) as? [String: Any],
              let parseObj = secJson["parse"] as? [String: Any] else {
            return (nil, nil)
        }
        let canonTitle = (parseObj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? page
        let canonURL = Self.buildWikipediaURL(canonTitle)
        guard let sections = parseObj["sections"] as? [[String: Any]] else {
            return (canonURL, nil)
        }

        var bestIdx: (priority: Int, idx: String)?
        for s in sections {
            guard let line = s["line"] as? String, let idx = s["index"] as? String, !idx.isEmpty else { continue }
            let clean = Self.stripTags(line).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let prio: Int
            if clean == "critical response" || clean == "critical reception" { prio = 3 }
            else if clean.contains("critical response") || clean.contains("critical reception") { prio = 2 }
            else if clean == "reception" { prio = 1 }
            else { prio = 0 }
            if prio > 0 && (bestIdx == nil || prio > bestIdx!.priority) {
                bestIdx = (prio, idx)
            }
        }
        guard let chosenIdx = bestIdx?.idx,
              let encCanon = canonTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let textURL = URL(string: "https://en.wikipedia.org/w/api.php?action=parse&page=\(encCanon)&prop=text&section=\(chosenIdx)&format=json&redirects=1") else {
            return (canonURL, nil)
        }

        var textReq = URLRequest(url: textURL)
        textReq.setValue(Self.criticUA, forHTTPHeaderField: "User-Agent")
        guard let (tData, tResp) = try? await session.data(for: textReq),
              let tHttp = tResp as? HTTPURLResponse, (200...299).contains(tHttp.statusCode),
              let tJson = try? JSONSerialization.jsonObject(with: tData) as? [String: Any],
              let tParse = tJson["parse"] as? [String: Any],
              let textField = tParse["text"] as? [String: Any],
              let html = textField["*"] as? String else {
            return (canonURL, nil)
        }

        return (canonURL, Self.extractWikipediaParagraphs(from: html))
    }

    private func searchWikipediaPage(title: String, releaseYear: Int?, mediaType: CinemaMediaType) async -> String? {
        let hint = mediaType == .movie ? "film" : "television"
        let q = releaseYear.map { "\($0 > 1880 ? "\(title) \($0) \(hint)" : "\(title) \(hint)")" } ?? "\(title) \(hint)"
        guard let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=\(enc)&format=json&srlimit=2") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue(Self.criticUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let queryObj = json["query"] as? [String: Any],
              let items = queryObj["search"] as? [[String: Any]] else {
            return nil
        }
        let target = title.lowercased()
        return items
            .compactMap { $0["title"] as? String }
            .first { !$0.lowercased().hasPrefix("list of ") && !$0.lowercased().contains("(soundtrack)") && $0.lowercased().contains(target.prefix(min(target.count, 8))) }
            ?? items.first?["title"] as? String
    }

    // MARK: - Helpers

    private static func isFresh(_ iso: String?, maxDays: Double) -> Bool {
        guard let iso, let date = ISO8601Cache.date(from: iso) else { return false }
        return Date().timeIntervalSince(date) < maxDays * 86_400
    }

    private static func normalizeImdb(_ raw: String?) -> String? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        let lc = s.lowercased()
        guard lc.hasPrefix("tt") else { return nil }
        let digits = lc.dropFirst(2)
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        return "tt\(digits)"
    }

    private static func sanitizeSlug(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t"))
        guard !s.isEmpty, s.count <= 140, !s.contains("..") else { return nil }
        return s
    }

    private static func slugify(_ title: String, sep: Character) -> String? {
        var out = ""
        var prevSep = true
        for ch in title.trimmingCharacters(in: .whitespacesAndNewlines) {
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                out.append(ch.lowercased())
                prevSep = false
            } else if ch == "&" {
                if !prevSep && !out.isEmpty { out.append(sep) }
                out.append("and")
                prevSep = false
            } else if ch == "'" || ch == "\u{2019}" {
                continue
            } else if !prevSep {
                out.append(sep)
                prevSep = true
            }
        }
        let cleaned = out.trimmingCharacters(in: CharacterSet(charactersIn: String(sep)))
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func extractScriptBody(_ html: String, marker: String) -> String? {
        var searchStart = html.startIndex
        while let openRange = html.range(of: "<script", range: searchStart..<html.endIndex) {
            guard let gtIdx = html[openRange.lowerBound...].firstIndex(of: ">") else { break }
            let openTag = html[openRange.lowerBound..<gtIdx]
            let contentStart = html.index(after: gtIdx)
            guard let closeRange = html.range(of: "</script>", range: contentStart..<html.endIndex) else { break }
            if openTag.contains(marker) {
                return html[contentStart..<closeRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            searchStart = closeRange.upperBound
        }
        return nil
    }

    private static func parsePct(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let value: Double?
        if s.hasSuffix("%") {
            value = Double(s.dropLast().trimmingCharacters(in: .whitespaces))
        } else if let slash = s.firstIndex(of: "/") {
            let num = Double(s[..<slash].trimmingCharacters(in: .whitespaces))
            let den = Double(s[s.index(after: slash)...].trimmingCharacters(in: .whitespaces))
            if let num, let den, abs(den - 100) < 0.001 { value = num } else { value = nil }
        } else {
            value = Double(s)
        }
        guard let v = value, v.isFinite, (0...100).contains(v) else { return nil }
        return Int(v.rounded())
    }

    private static func parseImdbScore(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let value: Double?
        if let slash = s.firstIndex(of: "/") {
            let num = Double(s[..<slash].trimmingCharacters(in: .whitespaces))
            let den = Double(s[s.index(after: slash)...].trimmingCharacters(in: .whitespaces))
            if let num, let den, abs(den - 10) < 0.001 { value = num } else { value = nil }
        } else {
            value = Double(s)
        }
        guard let v = value, v.isFinite, v > 0, v <= 10 else { return nil }
        return (v * 10).rounded() / 10
    }

    private static func extractWikipediaTitle(from urlString: String) -> String? {
        guard let r = urlString.range(of: "/wiki/") else { return nil }
        let tail = urlString[r.upperBound...].split(whereSeparator: { $0 == "#" || $0 == "?" }).first.map(String.init) ?? ""
        let decoded = tail.removingPercentEncoding ?? tail
        let clean = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private static func buildWikipediaURL(_ title: String) -> String? {
        let slug = title.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "_")
        guard !slug.isEmpty,
              let enc = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return "https://en.wikipedia.org/wiki/\(enc)"
    }

    private static func stripTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[\d+\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
    }

    private static func extractWikipediaParagraphs(from html: String) -> String? {
        var cleaned = html
        cleaned = cleaned.replacingOccurrences(of: #"<(style|script|table|sup)[\s\S]*?</\1>"#, with: "", options: [.regularExpression, .caseInsensitive])
        cleaned = cleaned.replacingOccurrences(of: #"<span[^>]*mw-editsection[^>]*>[\s\S]*?</span>"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard let regex = try? NSRegularExpression(pattern: #"<p[^>]*>([\s\S]*?)</p>"#, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var paragraphs: [String] = []
        var totalChars = 0
        for m in matches {
            guard m.numberOfRanges >= 2 else { continue }
            let raw = ns.substring(with: m.range(at: 1))
            let text = stripTags(raw)
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard text.count >= 40 else { continue }
            if totalChars + text.count > 1400 && !paragraphs.isEmpty { break }
            paragraphs.append(text)
            totalChars += text.count
            if paragraphs.count >= 3 { break }
        }
        return paragraphs.isEmpty ? nil : paragraphs.joined(separator: "\n\n")
    }
}
