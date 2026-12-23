import Foundation

// MARK: - Free Zero-Key External Subtitle API Fallback (OpenSubtitles v3 UTF-8 SRT/VTT -> Native SwiftUI Netflix Renderer)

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
}

actor CinemaExternalSubtitleService {
    static let shared = CinemaExternalSubtitleService()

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

    func fetchTracks(for item: CinemaPlaybackItem) async -> [CinemaExternalSubtitleTrack] {
        let cacheKey = "\(item.mediaType.rawValue):\(item.externalId):s\(item.season)e\(item.episode)"
        if let cached = tracksCache[cacheKey] { return cached }

        guard let imdbId = await resolveImdbId(for: item), imdbId.hasPrefix("tt") else {
            return []
        }

        let endpoint: String
        switch item.mediaType {
        case .movie:
            endpoint = "https://opensubtitles-v3.strem.io/subtitles/movie/\(imdbId).json"
        case .tv, .anime:
            endpoint = "https://opensubtitles-v3.strem.io/subtitles/series/\(imdbId):\(max(1, item.season)):\(max(1, item.episode)).json"
        }

        guard let url = URL(string: endpoint) else { return [] }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("SaveroSoffie/1.19 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(StremioSubtitleResponse.self, from: data),
              let rawEntries = decoded.subtitles, !rawEntries.isEmpty else {
            return []
        }

        let ranked = Self.curateAndRankTracks(rawEntries)
        tracksCache[cacheKey] = ranked
        return ranked
    }

    func loadCues(for track: CinemaExternalSubtitleTrack) async -> [CinemaSubtitleCue] {
        if let cached = cuesCache[track.id] { return cached }

        var req = URLRequest(url: track.url)
        req.setValue("SaveroSoffie/1.19 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              !data.isEmpty else {
            return []
        }

        let rawText = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        guard !rawText.isEmpty else { return [] }

        let parsed = Self.parseSubtitles(rawText)
        if !parsed.isEmpty {
            cuesCache[track.id] = parsed
        }
        return parsed
    }

    // MARK: - IMDb Resolution via Existing TmdbService

    private func resolveImdbId(for item: CinemaPlaybackItem) async -> String? {
        if let existing = item.imdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
           existing.hasPrefix("tt") {
            return existing
        }
        guard let tmdbId = item.tmdbId, tmdbId > 0 else { return nil }
        if item.mediaType == .movie {
            if let ext = await TmdbService.shared.fetchMovieExtended(tmdbId: tmdbId),
               let imdb = ext.imdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
               imdb.hasPrefix("tt") {
                return imdb
            }
        } else {
            if let ext = await TmdbService.shared.fetchTvExtended(tmdbId: tmdbId),
               let imdb = ext.imdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
               imdb.hasPrefix("tt") {
                return imdb
            }
        }
        return nil
    }

    // MARK: - Language Prioritization (Indonesian -> English -> Malay -> Top Global)

    private static let priorityLanguages: [(codes: Set<String>, code: String, name: String, maxAlternates: Int)] = [
        (["ind", "id"], "id", "Indonesian", 3),
        (["eng", "en"], "en", "English", 3),
        (["msa", "may", "ms"], "ms", "Malay", 2),
        (["jpn", "ja"], "ja", "Japanese", 1),
        (["kor", "ko"], "ko", "Korean", 1),
        (["zho", "chi", "zh"], "zh", "Chinese", 1),
        (["spa", "es"], "es", "Spanish", 1),
        (["fra", "fre", "fr"], "fr", "French", 1),
        (["ara", "ar"], "ar", "Arabic", 1)
    ]

    private nonisolated static func curateAndRankTracks(_ entries: [StremioSubtitleEntry]) -> [CinemaExternalSubtitleTrack] {
        var result: [CinemaExternalSubtitleTrack] = []
        var seenURLs = Set<String>()

        for group in priorityLanguages {
            var count = 0
            for entry in entries {
                guard count < group.maxAlternates else { break }
                guard let rawLang = entry.lang?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                      group.codes.contains(rawLang),
                      let urlStr = entry.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                      urlStr.hasPrefix("http"),
                      let url = URL(string: urlStr),
                      seenURLs.insert(urlStr).inserted else {
                    continue
                }
                count += 1
                let suffix = count > 1 ? " #\(count)" : ""
                let trackId = entry.id.flatMap { $0.isEmpty ? nil : "os3:\($0)" } ?? "os3:\(group.code):\(count)"
                result.append(CinemaExternalSubtitleTrack(
                    id: trackId,
                    languageCode: group.code,
                    label: "\(group.name)\(suffix)",
                    url: url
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

            // Find the timing line containing "-->"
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

        // Binary search for last cue with start <= seconds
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

        // Check a tiny window backward from `anchor` for overlapping cues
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
        // Strip HTML tags (<i>, <b>, <font ...>, etc.) and ASS/SSA override tags ({\an8})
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
