import Foundation

// MARK: - Free Zero-Key External Subtitle API Cascade (OpenSubtitles v3 + v2 Stremio UTF-8 SRT/VTT -> Native SwiftUI Netflix Renderer)

struct CinemaSubtitleCue: Equatable, Sendable {
    let start: Double
    let end: Double
    let text: String
}

struct CinemaExternalSubtitleTrack: Identifiable, Equatable, Sendable {
    let id: String
    let languageCode: String
    let label: String
    let url: URL
    let source: String

    init(id: String, languageCode: String, label: String, url: URL, source: String = "opensubtitles") {
        self.id = id
        self.languageCode = languageCode
        self.label = label
        self.url = url
        self.source = source
    }

    var sourceDisplayTag: String {
        switch source {
        case "vidfast": return "Server A"
        case "opensubtitles": return "Server B"
        case "subsense": return "Server C"
        default: return "Server B"
        }
    }

    var displayLanguageName: String {
        CinemaLanguageHelper.displayName(for: languageCode)
    }
}

actor CinemaExternalSubtitleService {
    static let shared = CinemaExternalSubtitleService()

    private static let diskCacheMaxFiles = 20

    private struct DiskCacheIndexEntry: Codable, Sendable {
        let key: String
        let fileName: String
        var lastUsedMs: Int64
    }

    private let session: URLSession
    private var tracksCache: [String: [CinemaExternalSubtitleTrack]] = [:]
    private var cuesCache: [String: [CinemaSubtitleCue]] = [:]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 18
        self.session = URLSession(configuration: cfg)
    }

    private struct StremioSubtitleResponse: Decodable {
        let subtitles: [StremioSubtitleEntry]?
    }

    private struct StremioSubtitleEntry: Decodable {
        let id: String?
        let url: String?
        let lang: String?
    }

    private struct VidFastSubtitleResponse: Decodable {
        let results: [VidFastSubtitleEntry]?
    }

    private struct VidFastSubtitleEntry: Decodable {
        let id: String?
        let url: String?
        let language: String?
        let display: String?
    }

    private struct SubSenseSubtitleEntry: Decodable {
        let id: String?
        let url: String?
        let download_url: String?
        let language: String?
        let lang: String?
        let display: String?
    }

    private struct RawSubtitleCandidate: Sendable {
        let id: String
        let lang: String
        let url: String
        let source: String
        let sourcePriority: Int // 0 = OpenSubtitles v3, 1 = VidFast Subs, 2 = SubSense, 3 = OpenSubtitles v2 fallback
    }

    func fetchTracks(for item: CinemaPlaybackItem) async -> [CinemaExternalSubtitleTrack] {
        let cacheKey = "\(item.mediaType.rawValue):\(item.externalId):s\(item.season)e\(item.episode)"
        if let cached = tracksCache[cacheKey], !cached.isEmpty { return cached }

        let (resolvedTmdbId, resolvedImdbId) = await resolveIds(for: item)

        // 3-Source Parallel Fetch (exact parity with Desktop Rust: OpenSubtitles v3 + VidFast Subs + SubSense)
        async let os3Task = fetchOpenSubtitlesWithFallback(mediaType: item.mediaType, imdbId: resolvedImdbId, season: item.season, episode: item.episode)
        async let vidfastTask = fetchVidFastIfAvailable(mediaType: item.mediaType, tmdbId: resolvedTmdbId, season: item.season, episode: item.episode)
        async let subsenseTask = fetchSubSenseIfAvailable(mediaType: item.mediaType, imdbId: resolvedImdbId, season: item.season, episode: item.episode)

        let (os3, vf, ss) = await (os3Task, vidfastTask, subsenseTask)
        let combined = os3 + vf + ss

        let ranked = Self.curateAndRankTracks(combined)
        if !ranked.isEmpty {
            tracksCache[cacheKey] = ranked
        }
        return ranked
    }

    private func fetchOpenSubtitlesWithFallback(
        mediaType: CinemaMediaType,
        imdbId: String?,
        season: Int,
        episode: Int
    ) async -> [RawSubtitleCandidate] {
        guard let imdb = imdbId, imdb.hasPrefix("tt") else { return [] }
        let v3 = await fetchStremioCandidates(
            baseHost: "https://opensubtitles-v3.strem.io",
            prefix: "os3",
            source: "opensubtitles",
            priority: 0,
            mediaType: mediaType,
            imdbId: imdb,
            season: season,
            episode: episode
        )
        if !v3.isEmpty { return v3 }
        return await fetchStremioCandidates(
            baseHost: "https://opensubtitles.strem.io",
            prefix: "os2",
            source: "opensubtitles",
            priority: 3,
            mediaType: mediaType,
            imdbId: imdb,
            season: season,
            episode: episode
        )
    }

    private func fetchVidFastIfAvailable(
        mediaType: CinemaMediaType,
        tmdbId: Int?,
        season: Int,
        episode: Int
    ) async -> [RawSubtitleCandidate] {
        guard let tid = tmdbId, tid > 0 else { return [] }
        return await fetchVidFastCandidates(mediaType: mediaType, tmdbId: tid, season: season, episode: episode)
    }

    private func fetchSubSenseIfAvailable(
        mediaType: CinemaMediaType,
        imdbId: String?,
        season: Int,
        episode: Int
    ) async -> [RawSubtitleCandidate] {
        guard let imdb = imdbId, imdb.hasPrefix("tt") else { return [] }
        return await fetchSubSenseCandidates(mediaType: mediaType, imdbId: imdb, season: season, episode: episode)
    }

    func loadCues(for track: CinemaExternalSubtitleTrack) async -> [CinemaSubtitleCue] {
        if let cached = cuesCache[track.id] { return cached }

        // Check 20-file local disk ring-cache before hitting external subtitle APIs
        if let diskRaw = readFromDiskRingCache(urlString: track.url.absoluteString) {
            let parsed = Self.parseSubtitles(diskRaw)
            if !parsed.isEmpty {
                cuesCache[track.id] = parsed
                return parsed
            }
        }

        var req = URLRequest(url: track.url)
        req.setValue("SaveroSoffie/1.25 (iOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("text/plain, text/vtt, application/x-subrip, */*", forHTTPHeaderField: "Accept")
        if track.url.host?.contains("vidfast.vc") == true {
            req.setValue("https://player.vidfast.vc/", forHTTPHeaderField: "Referer")
            req.setValue("https://player.vidfast.vc", forHTTPHeaderField: "Origin")
        }

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              !data.isEmpty else {
            return []
        }

        let rawText = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        guard !rawText.isEmpty, rawText.contains("-->") else { return [] }

        let parsed = Self.parseSubtitles(rawText)
        if !parsed.isEmpty {
            cuesCache[track.id] = parsed
            writeToDiskRingCache(urlString: track.url.absoluteString, rawText: rawText)
        }
        return parsed
    }

    // MARK: - 20-File Local Disk Ring-Cache

    private func diskCacheDirectory() -> URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = base.appendingPathComponent("savero-subtitle-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func diskCacheKey(for urlString: String) -> String {
        String(format: "%016llx", CinemaStableHash.fnv1a64(urlString.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    private func readFromDiskRingCache(urlString: String) -> String? {
        guard let dir = diskCacheDirectory() else { return nil }
        let idxURL = dir.appendingPathComponent("index.json")
        guard let idxData = try? Data(contentsOf: idxURL),
              var entries = try? JSONDecoder().decode([DiskCacheIndexEntry].self, from: idxData) else {
            return nil
        }
        let key = diskCacheKey(for: urlString)
        guard let pos = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let fileURL = dir.appendingPathComponent(entries[pos].fileName)
        guard let raw = try? String(contentsOf: fileURL, encoding: .utf8), !raw.isEmpty else { return nil }
        entries[pos].lastUsedMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        if let updated = try? JSONEncoder().encode(entries) {
            try? updated.write(to: idxURL, options: .atomic)
        }
        return raw
    }

    private func writeToDiskRingCache(urlString: String, rawText: String) {
        guard let dir = diskCacheDirectory(), !rawText.isEmpty else { return }
        let key = diskCacheKey(for: urlString)
        let fileName = "\(key).sub"
        let fileURL = dir.appendingPathComponent(fileName)
        guard (try? rawText.write(to: fileURL, atomically: true, encoding: .utf8)) != nil else { return }

        let idxURL = dir.appendingPathComponent("index.json")
        var entries: [DiskCacheIndexEntry] = (try? Data(contentsOf: idxURL))
            .flatMap { try? JSONDecoder().decode([DiskCacheIndexEntry].self, from: $0) } ?? []
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        if let pos = entries.firstIndex(where: { $0.key == key }) {
            entries[pos].lastUsedMs = nowMs
        } else {
            entries.append(DiskCacheIndexEntry(key: key, fileName: fileName, lastUsedMs: nowMs))
        }
        entries.sort { $0.lastUsedMs > $1.lastUsedMs }
        while entries.count > Self.diskCacheMaxFiles {
            if let evicted = entries.popLast() {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(evicted.fileName))
            }
        }
        if let encoded = try? JSONEncoder().encode(entries) {
            try? encoded.write(to: idxURL, options: .atomic)
        }
    }

    // MARK: - OpenSubtitles Stremio v3 (Primary) + v2 (Mirror Fallback)

    private func fetchStremioCandidates(
        baseHost: String,
        prefix: String,
        source: String,
        priority: Int,
        mediaType: CinemaMediaType,
        imdbId: String,
        season: Int,
        episode: Int
    ) async -> [RawSubtitleCandidate] {
        let endpoint: String
        switch mediaType {
        case .movie:
            endpoint = "\(baseHost)/subtitles/movie/\(imdbId).json"
        case .tv, .anime:
            endpoint = "\(baseHost)/subtitles/series/\(imdbId):\(max(1, season)):\(max(1, episode)).json"
        }

        guard let url = URL(string: endpoint) else { return [] }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("SaveroSoffie/1.25 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(StremioSubtitleResponse.self, from: data),
              let rawEntries = decoded.subtitles, !rawEntries.isEmpty else {
            return []
        }

        return rawEntries.enumerated().compactMap { idx, entry in
            guard let rawUrl = entry.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                  rawUrl.hasPrefix("http"),
                  let lang = entry.lang?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !lang.isEmpty else {
                return nil
            }
            let tid = entry.id.flatMap { $0.isEmpty ? nil : "\(prefix):\($0)" } ?? "\(prefix):\(lang):\(idx)"
            return RawSubtitleCandidate(
                id: tid,
                lang: lang,
                url: rawUrl,
                source: source,
                sourcePriority: priority
            )
        }
    }

    // MARK: - VidFast OpenSubs Catalog (opensubs.vidfast.vc)

    private func fetchVidFastCandidates(
        mediaType: CinemaMediaType,
        tmdbId: Int,
        season: Int,
        episode: Int
    ) async -> [RawSubtitleCandidate] {
        let endpoint: String
        switch mediaType {
        case .movie:
            endpoint = "https://opensubs.vidfast.vc/sub?id=\(tmdbId)"
        case .tv, .anime:
            endpoint = "https://opensubs.vidfast.vc/sub?id=\(tmdbId)&s=\(max(1, season))&e=\(max(1, episode))"
        }
        guard let url = URL(string: endpoint) else { return [] }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://player.vidfast.vc/", forHTTPHeaderField: "Referer")
        req.setValue("https://player.vidfast.vc", forHTTPHeaderField: "Origin")
        req.setValue("SaveroSoffie/1.25 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              !data.isEmpty else {
            return []
        }

        let entries: [VidFastSubtitleEntry]
        if let wrapped = try? JSONDecoder().decode(VidFastSubtitleResponse.self, from: data),
           let list = wrapped.results {
            entries = list
        } else if let direct = try? JSONDecoder().decode([VidFastSubtitleEntry].self, from: data) {
            entries = direct
        } else {
            return []
        }

        return entries.enumerated().compactMap { idx, entry in
            guard let rawUrl = entry.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                  rawUrl.hasPrefix("http") else {
                return nil
            }
            let lang = (entry.language ?? entry.display ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !lang.isEmpty else { return nil }
            let tid = entry.id.flatMap { $0.isEmpty ? nil : "vf:\($0)" } ?? "vf:\(lang):\(idx)"
            return RawSubtitleCandidate(
                id: tid,
                lang: lang,
                url: rawUrl,
                source: "vidfast",
                sourcePriority: 1
            )
        }
    }

    // MARK: - SubSense Multi-Source Catalog (subsense.nepiraw.com)

    private func fetchSubSenseCandidates(
        mediaType: CinemaMediaType,
        imdbId: String,
        season: Int,
        episode: Int
    ) async -> [RawSubtitleCandidate] {
        let endpoint: String
        switch mediaType {
        case .movie:
            endpoint = "https://subsense.nepiraw.com/v1/subtitles?imdb_id=\(imdbId)"
        case .tv, .anime:
            endpoint = "https://subsense.nepiraw.com/v1/subtitles?imdb_id=\(imdbId)&season=\(max(1, season))&episode=\(max(1, episode))"
        }
        guard let url = URL(string: endpoint) else { return [] }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("SaveroSoffie/1.25 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              !data.isEmpty else {
            return []
        }

        struct SubSenseWrap: Decodable {
            let subtitles: [SubSenseSubtitleEntry]?
            let results: [SubSenseSubtitleEntry]?
        }
        let entries: [SubSenseSubtitleEntry]
        if let direct = try? JSONDecoder().decode([SubSenseSubtitleEntry].self, from: data) {
            entries = direct
        } else if let wrapped = try? JSONDecoder().decode(SubSenseWrap.self, from: data) {
            entries = wrapped.subtitles ?? wrapped.results ?? []
        } else {
            return []
        }

        return entries.enumerated().compactMap { idx, entry in
            let rawUrl = (entry.url ?? entry.download_url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard rawUrl.hasPrefix("http") else { return nil }
            let lang = (entry.language ?? entry.lang ?? entry.display ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !lang.isEmpty else { return nil }
            let tid = entry.id.flatMap { $0.isEmpty ? nil : "ss:\($0)" } ?? "ss:\(lang):\(idx)"
            return RawSubtitleCandidate(
                id: tid,
                lang: lang,
                url: rawUrl,
                source: "subsense",
                sourcePriority: 2
            )
        }
    }

    // MARK: - TMDB + IMDb Identifier Resolution (Supports Movies, TV & MAL-Only Anime)

    private func resolveIds(for item: CinemaPlaybackItem) async -> (tmdbId: Int?, imdbId: String?) {
        var resolvedTmdbId = (item.tmdbId ?? 0) > 0 ? item.tmdbId : nil
        if resolvedTmdbId == nil {
            let cleanTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty {
                let searchKind: TmdbMediaKind = item.mediaType == .movie ? .movie : .tv
                if let results = try? await TmdbService.shared.search(kind: searchKind, query: cleanTitle),
                   let best = results.first {
                    resolvedTmdbId = best.id
                }
            }
        }

        if let existing = item.imdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
           existing.hasPrefix("tt") {
            return (resolvedTmdbId, existing)
        }

        guard let tmdbId = resolvedTmdbId, tmdbId > 0 else { return (resolvedTmdbId, nil) }
        if item.mediaType == .movie {
            if let ext = await TmdbService.shared.fetchMovieExtended(tmdbId: tmdbId),
               let imdb = ext.imdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
               imdb.hasPrefix("tt") {
                return (tmdbId, imdb)
            }
        } else {
            if let ext = await TmdbService.shared.fetchTvExtended(tmdbId: tmdbId),
               let imdb = ext.imdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
               imdb.hasPrefix("tt") {
                return (tmdbId, imdb)
            }
        }
        return (resolvedTmdbId, nil)
    }

    // MARK: - Language Prioritization (Indonesian -> English -> Malay -> Top Global)

    private static let priorityLanguages: [(codes: Set<String>, code: String, name: String, maxAlternates: Int)] = [
        (["ind", "id", "indonesian", "bahasa indonesia"], "id", "Bahasa Indonesia", 5),
        (["eng", "en", "english"], "en", "English", 5),
        (["msa", "may", "ms", "malay", "bahasa melayu"], "ms", "Bahasa Melayu", 3),
        (["jpn", "ja", "japanese"], "ja", "日本語 (Jepang)", 2),
        (["kor", "ko", "korean"], "ko", "한국어 (Korea)", 2),
        (["zho", "chi", "zh", "chinese"], "zh", "中文 (Mandarin)", 2),
        (["spa", "es", "spanish"], "es", "Español (Spanyol)", 2),
        (["fra", "fre", "fr", "french"], "fr", "Français (Prancis)", 1),
        (["deu", "ger", "de", "german"], "de", "Deutsch (Jerman)", 1),
        (["ara", "ar", "arabic"], "ar", "العربية (Arab)", 1),
        (["tha", "th", "thai"], "th", "ไทย (Thailand)", 1),
        (["vie", "vi", "vietnamese"], "vi", "Tiếng Việt (Vietnam)", 1),
        (["por", "pt", "pob", "br", "portuguese"], "pt", "Português (Portugis)", 1)
    ]

    private nonisolated static func curateAndRankTracks(_ entries: [RawSubtitleCandidate]) -> [CinemaExternalSubtitleTrack] {
        let sortedEntries = entries.sorted { $0.sourcePriority < $1.sourcePriority }
        var result: [CinemaExternalSubtitleTrack] = []
        var seenURLs = Set<String>()

        for group in priorityLanguages {
            var count = 0
            for entry in sortedEntries {
                guard count < group.maxAlternates else { break }
                let normalizedLang = entry.lang
                let matches = group.codes.contains(normalizedLang)
                    || group.codes.contains(where: { normalizedLang.hasPrefix("\($0)-") || normalizedLang.hasPrefix("\($0)_") })
                guard matches,
                      let url = URL(string: entry.url),
                      seenURLs.insert(entry.url).inserted else {
                    continue
                }
                count += 1
                let suffix = count > 1 ? " #\(count)" : ""
                result.append(CinemaExternalSubtitleTrack(
                    id: entry.id,
                    languageCode: group.code,
                    label: "\(group.name)\(suffix)",
                    url: url,
                    source: entry.source
                ))
            }
        }
        return result
    }

    // MARK: - Fast Pure-Swift SRT & WebVTT Parser + O(log N) Cue Lookup

    nonisolated static func parseSubtitles(_ raw: String) -> [CinemaSubtitleCue] {
        var text = raw.replacingOccurrences(of: "\u{FEFF}", with: "")
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")

        let blocks = text.components(separatedBy: "\n\n")
        var cues: [CinemaSubtitleCue] = []
        cues.reserveCapacity(min(blocks.count, 1600))

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { continue }

            guard let timeIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timingLine = lines[timeIdx]
            let parts = timingLine.components(separatedBy: "-->")
            guard parts.count >= 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1]),
                  end > start else {
                continue
            }

            let payloadLines = lines.dropFirst(timeIdx + 1)
            guard !payloadLines.isEmpty else { continue }
            let joined = payloadLines.joined(separator: "\n")
            let cleaned = stripMarkup(joined)
            guard !cleaned.isEmpty else { continue }

            cues.append(CinemaSubtitleCue(start: start, end: end, text: cleaned))
        }

        cues.sort { $0.start < $1.start }
        return cues
    }

    nonisolated static func activeCueText(in cues: [CinemaSubtitleCue], at seconds: Double) -> String {
        guard !cues.isEmpty, seconds.isFinite, seconds >= 0 else { return "" }

        var lo = 0
        var hi = cues.count - 1
        var anchor = -1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if cues[mid].start <= seconds {
                anchor = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        guard anchor >= 0 else { return "" }

        var active: [String] = []
        let scanStart = max(0, anchor - 4)
        for i in scanStart...anchor {
            let cue = cues[i]
            if seconds >= cue.start && seconds <= cue.end {
                active.append(cue.text)
            }
        }
        return active.joined(separator: "\n")
    }

    private nonisolated static func parseTimestamp(_ raw: String) -> Double? {
        let token = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
            .first
            .map(String.init)?
            .replacingOccurrences(of: ",", with: ".") ?? ""
        let segs = token.split(separator: ":")
        if segs.count == 3,
           let h = Double(segs[0]), let m = Double(segs[1]), let s = Double(segs[2]) {
            return h * 3600 + m * 60 + s
        }
        if segs.count == 2,
           let m = Double(segs[0]), let s = Double(segs[1]) {
            return m * 60 + s
        }
        return nil
    }

    private nonisolated static func stripMarkup(_ raw: String) -> String {
        var out = raw
        out = out.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: #"\{\\[^}]*\}"#, with: "", options: .regularExpression)
        out = out
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        return out
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
