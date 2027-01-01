import Foundation

// MARK: - YouTube Music InnerTube Client + Public Spotify Link Importer (Pure Swift 6, Zero API Keys)
// Inspired by ReChord / BitChord architecture: direct iOS-native audio/mp4 (AAC 131kbps) & HLS resolution
// with multi-client fallback chain + Apple iTunes 30s preview safety net.

enum YouTubeMusicError: Error, LocalizedError {
    case invalidResponse
    case noPlayableStream(String)
    case httpError(Int)
    case invalidSpotifyURL
    case spotifyPrivateOrUnsupported
    case spotifyMetadataNotFound

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return AppStrings.t("Respons YouTube Music tidak terbaca.", en: "Unreadable YouTube Music response.")
        case .noPlayableStream(let detail):
            return AppStrings.t("Gagal memuat aliran audio (\(detail)).", en: "Could not resolve audio stream (\(detail)).")
        case .httpError(let code):
            return "YouTube Music HTTP \(code)"
        case .invalidSpotifyURL:
            return AppStrings.t("Tempel link dari Spotify, YouTube Music, atau Apple Music.", en: "Paste a link from Spotify, YouTube Music, or Apple Music.")
        case .spotifyPrivateOrUnsupported:
            return AppStrings.t("Playlist ini berstatus Private / Blend / Liked Songs di Spotify. Ubah ke Publik sebentar lalu coba lagi.", en: "This Spotify playlist is Private, Blend, or Liked Songs. Set it to Public temporarily and retry.")
        case .spotifyMetadataNotFound:
            return AppStrings.t("Daftar lagu tidak terbaca. Pastikan link lengkap & berstatus Publik.", en: "Could not read tracks. Make sure the link is Public.")
        }
    }
}

actor YouTubeMusicEngine {
    static let shared = YouTubeMusicEngine()

    struct StreamClientIdentity: Sendable {
        let clientName: String
        let clientId: String
        let clientVersion: String
        let userAgent: String
        let osName: String?
        let osVersion: String?
        let deviceMake: String?
        let deviceModel: String?

        var mediaHeaders: [String: String] {
            ["User-Agent": userAgent]
        }
    }

    nonisolated static let webRemixVersion = "1.20260707.12.00"
    nonisolated static let webUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"

    /// Verified Dec 2026 client chain:
    /// 1. `IOS_PRODUCER` (no PO-Token 1MB wall!): returns native Apple audio-only HLS `.m3u8` (itag 234 AAC-LC 131kbps)
    ///    AND full HTTP 200 direct `itag 140` for offline `.aac` caching!
    /// 2. `IOS` & `ANDROID` as fallback clients.
    nonisolated static let streamClients: [StreamClientIdentity] = [
        StreamClientIdentity(
            clientName: "IOS_PRODUCER",
            clientId: "92",
            clientVersion: "0.147.945",
            userAgent: "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2"
        ),
        StreamClientIdentity(
            clientName: "IOS",
            clientId: "5",
            clientVersion: "20.11.6",
            userAgent: "com.google.ios.youtube/20.11.6 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2"
        ),
        StreamClientIdentity(
            clientName: "ANDROID",
            clientId: "3",
            clientVersion: "20.10.38",
            userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
            osName: "Android",
            osVersion: "14",
            deviceMake: "Google",
            deviceModel: "Pixel 8"
        ),
        StreamClientIdentity(
            clientName: "IOS",
            clientId: "5",
            clientVersion: "21.26.4",
            userAgent: "com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2"
        ),
    ]

    private let session: URLSession
    private var streamCache: [String: (stream: ResolvedAudioStream, expiresAt: Date)] = [:]
    private var mvCache: [String: (video: ResolvedMusicVideo, expiresAt: Date)] = [:]
    private var homeShelvesCache: (shelves: [MusicShelf], fetchedAt: Date)?
    private var chartsCache: [String: (payload: MusicChartsPayload, fetchedAt: Date)] = [:]
    private var artistCache: [String: (profile: MusicArtistProfile, fetchedAt: Date)] = [:]
    private var artistNameToIdCache: [String: String] = [:]
    private var albumCache: [String: (detail: MusicAlbumDetail, fetchedAt: Date)] = [:]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - 1. Search Songs (YouTube Music Full Catalogue -> iTunes Fallback)

    func searchSongs(query: String) async throws -> [MusicTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let songsBody: [String: Any] = [
            "context": Self.webRemixContext(),
            "query": trimmed,
            "params": "EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D",
        ]
        if let data = try? await postWebRemix(endpoint: "search", body: songsBody) {
            let parsed = Self.parseSearchResponse(data: data)
            if !parsed.isEmpty {
                return parsed
            }
        }

        // Broad unfiltered search fallback
        let broadBody: [String: Any] = [
            "context": Self.webRemixContext(),
            "query": trimmed,
        ]
        if let data = try? await postWebRemix(endpoint: "search", body: broadBody) {
            let parsed = Self.parseSearchResponse(data: data)
            if !parsed.isEmpty {
                return parsed
            }
        }

        // Safety fallback: iTunes Search (never fails!)
        let itunes = (try? await MusicSearchService.search(query: trimmed)) ?? []
        return itunes.map { MusicTrack.fromItunes($0) }
    }

    // MARK: - 2. Home / Discover Shelves (Indonesian Storefront)

    func fetchHomeShelves(forceRefresh: Bool = false) async -> [MusicShelf] {
        if !forceRefresh,
           let cached = homeShelvesCache,
           Date().timeIntervalSince(cached.fetchedAt) < 15 * 60,
           !cached.shelves.isEmpty {
            return cached.shelves
        }

        for browseId in ["FEmusic_home", "FEmusic_explore"] {
            let body: [String: Any] = [
                "context": Self.webRemixContext(),
                "browseId": browseId,
            ]
            if let data = try? await postWebRemix(endpoint: "browse", body: body) {
                let shelves = Self.parseHomeResponse(data: data)
                if !shelves.isEmpty {
                    homeShelvesCache = (shelves, Date())
                    return shelves
                }
            }
        }
        return homeShelvesCache?.shelves ?? []
    }

    // MARK: - 3. Up Next Radio Recommendations (Endless Autoplay)

    func fetchUpNextRadio(videoId: String) async -> [MusicTrack] {
        guard !videoId.isEmpty else { return [] }
        let body: [String: Any] = [
            "context": Self.webRemixContext(),
            "videoId": videoId,
            "playlistId": "RDAMVM\(videoId)",
            "isAudioOnly": true,
        ]
        guard let data = try? await postWebRemix(endpoint: "next", body: body) else {
            return []
        }
        return Self.parseUpNextResponse(data: data, excludingVideoId: videoId)
    }

    // MARK: - 4B. Resolve Official Music Video (1:1 YTM Counterpart First -> Verified OMV Search -> Locked Fallback)

    func resolveMusicVideo(for track: MusicTrack) async -> ResolvedMusicVideo? {
        let cacheKey = track.youtubeVideoId ?? "\(track.title.lowercased())|\(track.artist.lowercased())"
        if let cached = mvCache[cacheKey], cached.expiresAt > Date() {
            return cached.video
        }

        var lockedOfficialCandidate: (id: String, title: String)? = nil

        // 1. Primary Truth Source: YouTube Music `/youtubei/v1/next` official 1:1 Song <-> Video counterpart link.
        //    This is the exact mechanism behind YTM's native "Song / Video" switch and guarantees the true label/VEVO MV.
        if let vid = track.youtubeVideoId, !vid.isEmpty {
            let nextBody: [String: Any] = [
                "context": Self.webRemixContext(),
                "videoId": vid,
                "playlistId": "RDAMVM\(vid)",
                "isAudioOnly": false,
            ]
            if let data = try? await postWebRemix(endpoint: "next", body: nextBody),
               let counterpart = Self.extractOfficialMVCounterpart(from: data, sourceVideoId: vid, fallbackTitle: track.title) {
                lockedOfficialCandidate = counterpart
            }
        }

        // 2. Fallback: Verified YTM "Videos" search (strictly rejects karaoke, cover, lyric, fan & Pro Sound reuploads).
        if lockedOfficialCandidate == nil {
            let cleanTitle = Self.normalizeTrackToken(track.title)
            let primaryArtist = Self.extractPrimaryArtist(track.artist)
            let query = "\(cleanTitle) \(primaryArtist) official music video"
            let videosBody: [String: Any] = [
                "context": Self.webRemixContext(),
                "query": query,
                "params": "EgWKAQIQAWoKEAMQBBAJEAoQBQ==",
            ]
            if let data = try? await postWebRemix(endpoint: "search", body: videosBody) {
                let found = Self.parseSearchResponse(data: data)
                if let best = Self.pickVerifiedOfficialMV(found, track: track),
                   let bestId = best.youtubeVideoId, !bestId.isEmpty {
                    lockedOfficialCandidate = (bestId, best.title)
                }
            }
        }

        guard let verifiedMV = lockedOfficialCandidate else {
            return nil
        }

        // 3. Resolve direct native AVPlayer HLS / H.264 stream strictly for the VERIFIED official MV videoId.
        //    Never downgrade to an unverified fan/karaoke candidate if the label MV is ciphered — lock onto verifiedMV.id!
        for client in Self.streamClients {
            if let data = try? await postPlayer(videoId: verifiedMV.id, client: client),
               let resolved = Self.parseMusicVideoPlayerResponse(data: data, videoId: verifiedMV.id, title: verifiedMV.title, client: client) {
                mvCache[cacheKey] = (resolved, Date().addingTimeInterval(2 * 3600))
                return resolved
            }
        }

        // 4. Clean muted inline embed fallback locked to the EXACT verified official MV videoId.
        let embedOnly = ResolvedMusicVideo(videoId: verifiedMV.id, title: verifiedMV.title, streamURL: nil, headers: [:], isHLS: false)
        mvCache[cacheKey] = (embedOnly, Date().addingTimeInterval(30 * 60))
        return embedOnly
    }

    /// Walks `/youtubei/v1/next` response for `playlistPanelVideoWrapperRenderer` and extracts the official OMV counterpart.
    private nonisolated static func extractOfficialMVCounterpart(
        from data: Data,
        sourceVideoId: String,
        fallbackTitle: String
    ) -> (id: String, title: String)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var found: (id: String, title: String)? = nil

        func musicVideoType(of renderer: [String: Any]) -> String? {
            let nav = renderer["navigationEndpoint"] as? [String: Any]
            let watch = nav?["watchEndpoint"] as? [String: Any]
            let configs = watch?["watchEndpointMusicSupportedConfigs"] as? [String: Any]
            let musicCfg = configs?["watchEndpointMusicConfig"] as? [String: Any]
            return musicCfg?["musicVideoType"] as? String
        }

        func isWidescreenThumbnail(of renderer: [String: Any]) -> Bool {
            guard let thumbs = (renderer["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] else {
                return false
            }
            for t in thumbs {
                let w = (t["width"] as? Int) ?? 0
                let h = (t["height"] as? Int) ?? 0
                if w > 0 && h > 0 && Double(w) / Double(h) >= 1.25 {
                    return true
                }
            }
            return false
        }

        func walk(_ node: Any) {
            if found != nil { return }
            if let dict = node as? [String: Any] {
                if let wrapper = dict["playlistPanelVideoWrapperRenderer"] as? [String: Any] {
                    let primary = (wrapper["primaryRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any]
                    let primaryId = primary?["videoId"] as? String
                    if primaryId == sourceVideoId {
                        let primaryType = primary.flatMap(musicVideoType(of:)) ?? ""
                        if primaryType == "MUSIC_VIDEO_TYPE_OMV" {
                            let t = extractText(from: primary?["title"]) ?? fallbackTitle
                            found = (sourceVideoId, t)
                            return
                        }
                        if let counterparts = wrapper["counterpart"] as? [[String: Any]] {
                            for cp in counterparts {
                                guard let cpRenderer = (cp["counterpartRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any],
                                      let cpId = cpRenderer["videoId"] as? String, !cpId.isEmpty else { continue }
                                let cpType = musicVideoType(of: cpRenderer) ?? ""
                                if cpType == "MUSIC_VIDEO_TYPE_OMV" || (cpType != "MUSIC_VIDEO_TYPE_ATV" && isWidescreenThumbnail(of: cpRenderer)) {
                                    let t = extractText(from: cpRenderer["title"]) ?? fallbackTitle
                                    found = (cpId, t)
                                    return
                                }
                            }
                        }
                    }
                }
                for v in dict.values { walk(v) }
            } else if let arr = node as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(root)
        return found
    }

    private nonisolated static func normalizeTrackToken(_ raw: String) -> String {
        var s = raw.lowercased()
        // Strip bracketed/parenthetical suffixes like "(feat. X)", "[Official Audio]", "- Remastered"
        if let r = s.range(of: #"\s*[\(\[].*?[\)\]]"#, options: .regularExpression) {
            s.removeSubrange(r)
        }
        if let dash = s.range(of: " - ") {
            s = String(s[..<dash.lowerBound])
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func extractPrimaryArtist(_ raw: String) -> String {
        let lower = raw.lowercased()
        let separators = [",", "&", " feat.", " ft.", " featuring ", " x ", " • ", " · "]
        var best = lower
        for sep in separators {
            if let r = best.range(of: sep) {
                best = String(best[..<r.lowerBound])
            }
        }
        return best.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func pickVerifiedOfficialMV(_ items: [MusicTrack], track: MusicTrack) -> MusicTrack? {
        let scored = items.map { item -> (track: MusicTrack, score: Int) in
            (item, scoreVideoCandidate(item, track: track))
        }
        .filter { $0.score >= 45 }
        .sorted { $0.score > $1.score }
        return scored.first?.track
    }

    private nonisolated static func scoreVideoCandidate(_ item: MusicTrack, track: MusicTrack) -> Int {
        let rawTitle = track.title.lowercased()
        let cleanTitle = normalizeTrackToken(track.title)
        let primaryArtist = extractPrimaryArtist(track.artist)

        let candTitle = item.title.lowercased()
        let candArtist = item.artist.lowercased()
        let combined = "\(candTitle) \(candArtist)"

        // 1. Hard-reject karaoke, covers, lyric videos, fan uploads & known third-party karaoke channels
        let hardRejectTokens: [String] = [
            "karaoke", "pro sound", "prosound", "minus one", "no vocal", "without vocal",
            "cover", "lyric", "lirik", "official audio", "audio only",
            "sped up", "slowed", "nightcore", "8d audio", "reaction",
            "mashup", "piano version", "guitar cover", "chord", "tutorial",
            "dance practice", "choreography", "parody", "tiktok", "fan made", "fanmade",
            "amv", "fancam", "smule", "tribute", "singing", "midi", "orgel", "music box"
        ]
        for bad in hardRejectTokens {
            if combined.contains(bad) && !rawTitle.contains(bad) {
                return -1000
            }
        }
        let conditionalRejectTokens: [String] = ["live", "concert", "konser", "remix", "acoustic", "akustik", "unplugged", "instrumental"]
        for bad in conditionalRejectTokens {
            if combined.contains(bad) && !rawTitle.contains(bad) {
                return -1000
            }
        }

        // 2. Verify strong title overlap
        var score = 0
        let titleWords = cleanTitle
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        let matchedTitleWords = titleWords.filter { candTitle.contains($0) }.count
        let titleOverlapRatio = titleWords.isEmpty ? 0.0 : Double(matchedTitleWords) / Double(titleWords.count)

        if !cleanTitle.isEmpty && (candTitle.contains(cleanTitle) || cleanTitle.contains(candTitle)) {
            score += 45
        } else if titleOverlapRatio >= 0.70 {
            score += 32
        } else {
            return -500 // Different song title
        }

        // 3. Verify artist or official label/VEVO channel ownership
        let artistMatches = !primaryArtist.isEmpty && (
            candArtist.contains(primaryArtist) ||
            primaryArtist.contains(candArtist) ||
            candTitle.contains(primaryArtist)
        )
        let labelHints = ["vevo", "official", "records", "musica", "aquarius", "trinity", "nagaswara", "sony", "warner", "universal", "hits", "pelangi", "music"]
        let hasOfficialChannelHint = labelHints.contains(where: { candArtist.contains($0) })

        if artistMatches {
            score += 35
        } else if hasOfficialChannelHint && candTitle.contains(primaryArtist) {
            score += 25
        } else {
            return -500 // Unverified uploader / unrelated artist
        }

        // 4. Bonus for explicit official MV cues & realistic song duration
        if candTitle.contains("official music video") || candTitle.contains("official video") || candTitle.contains("official mv") || candTitle.contains("video klip resmi") {
            score += 45
        } else if candTitle.contains("mv") || candTitle.contains("music video") || candTitle.contains("video klip") {
            score += 22
        }
        if candArtist.contains("vevo") {
            score += 20
        }
        if track.durationSeconds > 30 && item.durationSeconds > 30 {
            let diff = abs(track.durationSeconds - item.durationSeconds)
            if diff <= 45 { score += 15 }
            else if diff > 180 { score -= 40 }
        } else if item.durationSeconds >= 90 && item.durationSeconds <= 540 {
            score += 8
        }

        return score
    }

    private nonisolated static func parseMusicVideoPlayerResponse(
        data: Data,
        videoId: String,
        title: String,
        client: StreamClientIdentity
    ) -> ResolvedMusicVideo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let playability = root["playabilityStatus"] as? [String: Any],
              (playability["status"] as? String)?.uppercased() == "OK",
              let streamingData = root["streamingData"] as? [String: Any] else {
            return nil
        }

        // 1. Native Apple HLS master manifest (IOS_PRODUCER returns crisp 720p/1080p H.264 HLS VOD!)
        if let hlsStr = streamingData["hlsManifestUrl"] as? String,
           let hlsURL = URL(string: hlsStr) {
            return ResolvedMusicVideo(videoId: videoId, title: title, streamURL: hlsURL, headers: [:], isHLS: true)
        }

        // 2. Direct progressive MP4 (720p / 360p)
        if let formats = streamingData["formats"] as? [[String: Any]] {
            var bestProg: (height: Int, url: URL)?
            for fmt in formats {
                guard let urlStr = fmt["url"] as? String,
                      let url = URL(string: urlStr),
                      let mime = fmt["mimeType"] as? String,
                      mime.lowercased().contains("video/mp4") else { continue }
                let h = (fmt["height"] as? Int) ?? 360
                if h <= 1080, (bestProg == nil || h > bestProg!.height) {
                    bestProg = (h, url)
                }
            }
            if let winner = bestProg {
                return ResolvedMusicVideo(videoId: videoId, title: title, streamURL: winner.url, headers: client.mediaHeaders, isHLS: false)
            }
        }

        // 3. Adaptive H.264 MP4 video-only (perfect since MV plays muted synced to master audio!)
        if let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] {
            var bestH264: (score: Int, url: URL)?
            for fmt in adaptive {
                guard let urlStr = fmt["url"] as? String,
                      let url = URL(string: urlStr),
                      let mime = fmt["mimeType"] as? String,
                      mime.lowercased().contains("video/mp4"),
                      mime.lowercased().contains("avc1") else { continue }
                let h = (fmt["height"] as? Int) ?? 360
                guard h >= 360 && h <= 720 else { continue }
                let score = (h == 720) ? 100 : (h == 480 ? 80 : 60)
                if bestH264 == nil || score > bestH264!.score {
                    bestH264 = (score, url)
                }
            }
            if let winner = bestH264 {
                return ResolvedMusicVideo(videoId: videoId, title: title, streamURL: winner.url, headers: client.mediaHeaders, isHLS: false)
            }
        }
        return nil
    }

    // MARK: - 4. Resolve Direct Playable Audio Stream (AAC 131kbps M4A / HLS / iTunes Fallback)

    func resolveAudioStream(
        for track: MusicTrack,
        quality: AudioQualityPreference = .high,
        forceRefresh: Bool = false
    ) async throws -> ResolvedAudioStream {
        if let vid = track.youtubeVideoId, !vid.isEmpty {
            let cacheKey = "\(vid)_\(quality.rawValue)"
            if !forceRefresh,
               let cached = streamCache[cacheKey],
               cached.expiresAt > Date() {
                return cached.stream
            }

            var lastReason = "no client succeeded"
            for client in Self.streamClients {
                do {
                    let data = try await postPlayer(videoId: vid, client: client)
                    if var stream = Self.parsePlayerResponse(data: data, client: client, quality: quality) {
                        // When a master HLS manifest is returned (IOS_PRODUCER), resolve the pure audio-only
                        // `itag 234` (131kbps AAC-LC) or `itag 233` (50kbps HE-AAC) sub-playlist!
                        if stream.isHLS, let audioOnlyURL = await resolveAudioOnlyHLSURL(fromMaster: stream.url, preferLow: quality == .low) {
                            stream = ResolvedAudioStream(
                                url: audioOnlyURL,
                                headers: [:],
                                mimeType: "application/vnd.apple.mpegurl",
                                bitrateKbps: stream.bitrateKbps ?? (quality == .low ? 50 : 131),
                                sampleRateHz: stream.sampleRateHz ?? 44_100,
                                clientName: stream.clientName,
                                isHLS: true,
                                isPreviewFallback: false,
                                downloadUrl: stream.downloadUrl,
                                downloadHeaders: stream.downloadHeaders,
                                initRangeStart: stream.initRangeStart,
                                initRangeEnd: stream.initRangeEnd,
                                indexRangeStart: stream.indexRangeStart,
                                indexRangeEnd: stream.indexRangeEnd,
                                contentLength: stream.contentLength
                            )
                        }
                        streamCache[cacheKey] = (stream, Date().addingTimeInterval(45 * 60))
                        return stream
                    }
                    if let status = Self.extractPlayabilityReason(data: data) {
                        lastReason = "\(client.clientName): \(status)"
                    }
                } catch {
                    lastReason = "\(client.clientName): \(error.localizedDescription)"
                }
            }

            // Tier 3 safety net: if YouTube ever throttles a specific track, fall back to iTunes 30s preview rather than dead silence
            if let fallback = await resolveItunesPreviewFallback(for: track) {
                return fallback
            }
            throw YouTubeMusicError.noPlayableStream(lastReason)
        }

        // Track started from iTunes metadata -> try matching full YouTube track first!
        if let matched = try? await searchSongs(query: "\(track.title) \(track.artist)").first,
           let matchedVid = matched.youtubeVideoId {
            var upgraded = track
            upgraded.youtubeVideoId = matchedVid
            if let stream = try? await resolveAudioStream(for: upgraded, quality: quality, forceRefresh: forceRefresh) {
                return stream
            }
        }

        if let fallback = await resolveItunesPreviewFallback(for: track) {
            return fallback
        }
        throw YouTubeMusicError.noPlayableStream("no stream")
    }

    func invalidateStreamCache(for videoId: String) {
        streamCache.removeValue(forKey: "\(videoId)_high")
        streamCache.removeValue(forKey: "\(videoId)_low")
    }

    /// Resolves a fresh direct fMP4 (`itag 140`) stream using `IOS` / `ANDROID` / `IOS_PRODUCER` clients (bypassing HLS edge errors!).
    /// Used by `MusicPlayerEngine`'s multi-tier full-song recovery chain so playback NEVER drops to 30s iTunes preview on a transient HLS glitch.
    func resolveDirectDashStream(
        for videoId: String,
        quality: AudioQualityPreference = .high
    ) async -> ResolvedAudioStream? {
        guard !videoId.isEmpty else { return nil }
        // Prioritize IOS & ANDROID first (return direct audio/mp4 itag 140 with initRange + indexRange for virtual Packed-HLS!), then IOS_PRODUCER direct downloadUrl.
        let orderedClients = Array(Self.streamClients.dropFirst()) + Array(Self.streamClients.prefix(1))
        for client in orderedClients {
            guard let data = try? await postPlayer(videoId: videoId, client: client),
                  let parsed = Self.parsePlayerResponse(data: data, client: client, quality: quality) else {
                continue
            }
            if !parsed.isHLS && !parsed.isPreviewFallback {
                return parsed
            }
            if let dl = parsed.downloadUrl {
                return ResolvedAudioStream(
                    url: dl,
                    headers: parsed.downloadHeaders.isEmpty ? client.mediaHeaders : parsed.downloadHeaders,
                    mimeType: "audio/mp4; codecs=\"mp4a.40.2\"",
                    bitrateKbps: parsed.bitrateKbps ?? 131,
                    sampleRateHz: parsed.sampleRateHz ?? 44_100,
                    clientName: client.clientName,
                    isHLS: false,
                    isPreviewFallback: false,
                    downloadUrl: dl,
                    downloadHeaders: parsed.downloadHeaders.isEmpty ? client.mediaHeaders : parsed.downloadHeaders,
                    initRangeStart: parsed.initRangeStart,
                    initRangeEnd: parsed.initRangeEnd,
                    indexRangeStart: parsed.indexRangeStart,
                    indexRangeEnd: parsed.indexRangeEnd,
                    contentLength: parsed.contentLength
                )
            }
        }
        return nil
    }

    func resolveItunesPreviewFallback(for track: MusicTrack) async -> ResolvedAudioStream? {
        if let preview = track.previewUrl, let url = URL(string: preview) {
            return ResolvedAudioStream(
                url: url,
                headers: [:],
                mimeType: "audio/mp4",
                bitrateKbps: 256,
                sampleRateHz: 44_100,
                clientName: "iTunesPreview",
                isHLS: false,
                isPreviewFallback: true
            )
        }
        if let hit = (try? await MusicSearchService.search(query: "\(track.title) \(track.artist)"))?.first,
           let preview = hit.previewUrl,
           let url = URL(string: preview) {
            return ResolvedAudioStream(
                url: url,
                headers: [:],
                mimeType: "audio/mp4",
                bitrateKbps: 256,
                sampleRateHz: 44_100,
                clientName: "iTunesPreview",
                isHLS: false,
                isPreviewFallback: true
            )
        }
        return nil
    }

    // MARK: - 5. Multi-Platform Link Importer (Spotify incl. spotify.link/spoti.fi + YouTube Music + Apple Music)

    func importSpotifyLink(
        _ rawInput: String,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> (collectionTitle: String, coverArtworkUrl: String?, tracks: [MusicTrack]) {
        let extracted = try await resolveCanonicalMusicURL(from: rawInput, onProgress: onProgress)
        let host = extracted.host?.lowercased() ?? ""

        // A. YouTube / YouTube Music playlist or track link
        if host.contains("youtube.com") || host.contains("youtu.be") {
            let res = try await importYouTubeLink(extracted, onProgress: onProgress)
            return (res.collectionTitle, res.tracks.first?.artworkUrl, res.tracks)
        }

        // B. Apple Music album or song link
        if host.contains("music.apple.com") {
            let res = try await importAppleMusicLink(extracted, onProgress: onProgress)
            return (res.collectionTitle, res.tracks.first?.artworkUrl, res.tracks)
        }

        // C. Spotify (open.spotify.com / spotify.link / spoti.fi / spotify: URIs)
        let meta = try await fetchSpotifyEmbedMetadata(for: extracted, onProgress: onProgress)
        var resolved: [MusicTrack] = []
        var seen = Set<String>()

        // Match up to 100 tracks cleanly in bounded parallel batches of 5
        let refs = Array(meta.tracks.prefix(100))
        let total = refs.count
        for start in stride(from: 0, to: refs.count, by: 5) {
            let end = min(start + 5, refs.count)
            let batch = Array(refs[start..<end])
            onProgress?(AppStrings.t("Mencocokkan \(min(end, total)) / \(total) lagu...", en: "Matching \(min(end, total)) / \(total) songs..."))
            let matches: [MusicTrack?] = await withTaskGroup(of: (Int, MusicTrack?).self) { group in
                for (offset, ref) in batch.enumerated() {
                    group.addTask {
                        let found = (try? await self.searchSongs(query: ref.searchQuery))?.first
                        return (offset, found)
                    }
                }
                var ordered = Array<MusicTrack?>(repeating: nil, count: batch.count)
                for await (offset, track) in group {
                    ordered[offset] = track
                }
                return ordered
            }
            for item in matches {
                if let t = item, seen.insert(t.id).inserted {
                    resolved.append(t)
                }
            }
        }
        return (meta.collectionTitle, meta.coverArtworkUrl ?? resolved.first?.artworkUrl, resolved)
    }

    /// Scans a public Spotify User Profile URL (`open.spotify.com/user/<id>`) and extracts all visible public playlist URLs.
    func extractPublicPlaylistsFromSpotifyProfile(_ rawInput: String) async -> [String] {
        guard let url = try? await resolveCanonicalMusicURL(from: rawInput, onProgress: nil),
              let host = url.host?.lowercased(), host.contains("spotify.com"),
              url.pathComponents.contains("user") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return []
        }
        guard let rx = try? NSRegularExpression(pattern: #"(?:https://open\.spotify\.com)?/playlist/([A-Za-z0-9]{16,30})"#) else {
            return []
        }
        let ns = html as NSString
        var out: [String] = []
        var seen = Set<String>()
        for m in rx.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let pid = ns.substring(with: m.range(at: 1))
            if seen.insert(pid).inserted {
                out.append("https://open.spotify.com/playlist/\(pid)")
                if out.count >= 8 { break }
            }
        }
        return out
    }

    private func resolveCanonicalMusicURL(
        from rawInput: String,
        onProgress: (@Sendable (String) -> Void)?
    ) async throws -> URL {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)

        // Support spotify:track:ID / spotify:album:ID / spotify:playlist:ID URIs
        if trimmed.lowercased().hasPrefix("spotify:") {
            let parts = trimmed.split(separator: ":").map(String.init)
            if parts.count >= 3,
               ["track", "album", "playlist"].contains(parts[1].lowercased()),
               let u = URL(string: "https://open.spotify.com/\(parts[1].lowercased())/\(parts[2])") {
                return u
            }
        }

        // Extract first http(s) URL from any messy share text (WhatsApp/Spotify/Safari share sheets)
        var candidateURL: URL?
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let ns = trimmed as NSString
            let matches = detector.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            candidateURL = matches.compactMap(\.url).first
        }
        if candidateURL == nil, let direct = URL(string: trimmed), direct.scheme != nil {
            candidateURL = direct
        }
        guard let initialURL = candidateURL,
              let host = initialURL.host?.lowercased() else {
            throw YouTubeMusicError.invalidSpotifyURL
        }

        // Follow short links: spotify.link, spoti.fi, spotify.app.link, youtu.be
        let isShortSpotify = host.contains("spotify.link") || host.contains("spoti.fi") || host.contains("spotify.app.link")
        if isShortSpotify {
            onProgress?(AppStrings.t("Membuka tautan pendek Spotify...", en: "Resolving Spotify short link..."))
            var req = URLRequest(url: initialURL)
            req.httpMethod = "GET"
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
            let (data, resp) = try await session.data(for: req)
            if let finalURL = resp.url,
               let fHost = finalURL.host?.lowercased(),
               fHost.contains("spotify.com") {
                return finalURL
            }
            // Branch/smart-link pages sometimes embed the canonical open.spotify.com URL in HTML meta/JS
            if let html = String(data: data, encoding: .utf8),
               let range = html.range(of: #"https://open\.spotify\.com/(?:intl-[a-z-]+/)?(?:track|album|playlist)/[A-Za-z0-9]+"#, options: .regularExpression),
               let parsed = URL(string: String(html[range])) {
                return parsed
            }
            throw YouTubeMusicError.invalidSpotifyURL
        }

        return initialURL
    }

    private func fetchSpotifyEmbedMetadata(
        for url: URL,
        onProgress: (@Sendable (String) -> Void)?
    ) async throws -> SpotifyImportResult {
        guard let host = url.host?.lowercased(), host.contains("spotify.com") else {
            throw YouTubeMusicError.invalidSpotifyURL
        }
        let segments = url.pathComponents.filter { $0 != "/" && !$0.hasPrefix("intl-") && $0 != "embed" }
        // Reject personal non-public links with a helpful message
        if segments.contains("collection") || segments.contains("blend") {
            throw YouTubeMusicError.spotifyPrivateOrUnsupported
        }
        guard let kindIdx = segments.firstIndex(where: { $0 == "track" || $0 == "album" || $0 == "playlist" }),
              kindIdx + 1 < segments.count else {
            throw YouTubeMusicError.invalidSpotifyURL
        }
        let kind = segments[kindIdx]
        let entityId = segments[kindIdx + 1].components(separatedBy: "?").first ?? segments[kindIdx + 1]
        guard !entityId.isEmpty,
              let embedURL = URL(string: "https://open.spotify.com/embed/\(kind)/\(entityId)") else {
            throw YouTubeMusicError.invalidSpotifyURL
        }

        onProgress?(AppStrings.t("Membaca daftar lagu Spotify...", en: "Reading Spotify tracklist..."))
        var req = URLRequest(url: embedURL)
        req.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse {
            if http.statusCode == 404 || http.statusCode == 403 {
                throw YouTubeMusicError.spotifyPrivateOrUnsupported
            }
            if !(200...299).contains(http.statusCode) {
                throw YouTubeMusicError.httpError(http.statusCode)
            }
        }
        if let html = String(data: data, encoding: .utf8),
           let result = Self.parseSpotifyEmbedHTML(html) {
            return result
        }

        // Fallback: Spotify oEmbed (handles single tracks or titles if embed layout shifts)
        if let oembedURL = URL(string: "https://open.spotify.com/oembed?url=\(url.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"),
           let (oData, oResp) = try? await session.data(from: oembedURL),
           let oHttp = oResp as? HTTPURLResponse, (200...299).contains(oHttp.statusCode),
           let oJson = try? JSONSerialization.jsonObject(with: oData) as? [String: Any],
           let oTitle = oJson["title"] as? String, !oTitle.isEmpty {
            if kind == "track" {
                let ref = SpotifyTrackReference(id: entityId, title: oTitle, artist: "", durationSeconds: 0)
                let thumb = oJson["thumbnail_url"] as? String
                return SpotifyImportResult(collectionTitle: oTitle, coverArtworkUrl: thumb, tracks: [ref])
            }
            throw YouTubeMusicError.spotifyPrivateOrUnsupported
        }

        throw YouTubeMusicError.spotifyMetadataNotFound
    }

    private func importYouTubeLink(
        _ url: URL,
        onProgress: (@Sendable (String) -> Void)?
    ) async throws -> (collectionTitle: String, tracks: [MusicTrack]) {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let listId = comps?.queryItems?.first(where: { $0.name == "list" })?.value
        let videoId = comps?.queryItems?.first(where: { $0.name == "v" })?.value
            ?? (url.host?.lowercased().contains("youtu.be") == true ? url.pathComponents.last(where: { $0 != "/" }) : nil)

        if let listId, !listId.isEmpty {
            onProgress?(AppStrings.t("Membaca playlist YouTube Music...", en: "Reading YouTube Music playlist..."))
            let browseId = listId.hasPrefix("VL") ? listId : "VL\(listId)"
            let body: [String: Any] = ["context": Self.webRemixContext(), "browseId": browseId]
            let data = try await postWebRemix(endpoint: "browse", body: body)
            if let detail = Self.parseAlbumOrPlaylistBrowse(data: data, browseId: browseId), !detail.tracks.isEmpty {
                return (detail.title, detail.tracks)
            }
        }
        if let videoId, !videoId.isEmpty {
            onProgress?(AppStrings.t("Memuat lagu YouTube...", en: "Loading YouTube track..."))
            let recs = await fetchUpNextRadio(videoId: videoId)
            if let first = recs.first {
                return (first.title, [first])
            }
            let found = try await searchSongs(query: videoId)
            if let first = found.first {
                return (first.title, [first])
            }
        }
        throw YouTubeMusicError.spotifyMetadataNotFound
    }

    private func importAppleMusicLink(
        _ url: URL,
        onProgress: (@Sendable (String) -> Void)?
    ) async throws -> (collectionTitle: String, tracks: [MusicTrack]) {
        onProgress?(AppStrings.t("Membaca tautan Apple Music...", en: "Reading Apple Music link..."))
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let trackId = comps?.queryItems?.first(where: { $0.name == "i" })?.value
        let albumId = url.pathComponents.reversed().first(where: { $0.allSatisfy(\.isNumber) && $0.count >= 5 })
        guard let lookupId = trackId ?? albumId,
              let lookupURL = URL(string: "https://itunes.apple.com/lookup?id=\(lookupId)&entity=song&limit=50") else {
            throw YouTubeMusicError.invalidSpotifyURL
        }
        let (data, _) = try await session.data(from: lookupURL)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [[String: Any]], !results.isEmpty else {
            throw YouTubeMusicError.spotifyMetadataNotFound
        }
        let collectionTitle = (results.first?["collectionName"] as? String)
            ?? (results.first?["trackName"] as? String)
            ?? "Apple Music"
        let songRows = results.filter { ($0["wrapperType"] as? String) == "track" }
        var resolved: [MusicTrack] = []
        var seen = Set<String>()
        for (i, row) in songRows.prefix(40).enumerated() {
            let t = (row["trackName"] as? String) ?? ""
            let a = (row["artistName"] as? String) ?? ""
            guard !t.isEmpty else { continue }
            onProgress?(AppStrings.t("Mencocokkan \(i + 1) / \(min(40, songRows.count)) lagu...", en: "Matching \(i + 1) / \(min(40, songRows.count)) songs..."))
            if let found = (try? await searchSongs(query: "\(t) \(a)"))?.first, seen.insert(found.id).inserted {
                resolved.append(found)
            }
        }
        return (collectionTitle, resolved)
    }

    // MARK: - 6. Unified Search (Artists + Songs + Albums), Real Artist Profiles, Album Details & Charts!

    func searchUnified(query: String) async -> MusicUnifiedSearchResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return MusicUnifiedSearchResult(artists: [], songs: [], albums: [])
        }

        async let songsTask: [MusicTrack] = (try? await searchSongs(query: trimmed)) ?? []
        async let artistsTask: [MusicArtistSummary] = searchArtists(query: trimmed)
        async let albumsTask: [MusicAlbumSummary] = searchAlbums(query: trimmed)

        let (songs, artists, albums) = await (songsTask, artistsTask, albumsTask)
        return MusicUnifiedSearchResult(artists: artists, songs: songs, albums: albums)
    }

    func searchArtists(query: String) async -> [MusicArtistSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let body: [String: Any] = [
            "context": Self.webRemixContext(),
            "query": trimmed,
            "params": "EgWKAQIgAWoKEAMQBBAJEAoQBQ%3D%3D", // YouTube Music Artists filter
        ]
        guard let data = try? await postWebRemix(endpoint: "search", body: body) else { return [] }
        let found = Self.parseArtistSearchResponse(data: data)
        for a in found {
            artistNameToIdCache[a.name.lowercased()] = a.id
        }
        return found
    }

    func searchAlbums(query: String) async -> [MusicAlbumSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let body: [String: Any] = [
            "context": Self.webRemixContext(),
            "query": trimmed,
            "params": "EgWKAQIYAWoKEAMQBBAJEAoQBQ%3D%3D", // YouTube Music Albums filter
        ]
        guard let data = try? await postWebRemix(endpoint: "search", body: body) else { return [] }
        return Self.parseAlbumSearchResponse(data: data)
    }

    func resolveArtistBrowseId(artistName: String) async -> String? {
        let primary = artistName
            .components(separatedBy: CharacterSet(charactersIn: ",&•"))
            .first?
            .replacingOccurrences(of: #"\s*(?:feat\.?|ft\.?).*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? artistName
        guard !primary.isEmpty else { return nil }
        let key = primary.lowercased()
        if let cached = artistNameToIdCache[key] { return cached }
        let found = await searchArtists(query: primary)
        if let exact = found.first(where: { $0.name.lowercased() == key }) ?? found.first {
            artistNameToIdCache[key] = exact.id
            return exact.id
        }
        return nil
    }

    func fetchArtistProfile(browseId: String, forceRefresh: Bool = false) async -> MusicArtistProfile? {
        guard !browseId.isEmpty else { return nil }
        if !forceRefresh,
           let cached = artistCache[browseId],
           Date().timeIntervalSince(cached.fetchedAt) < 20 * 60 {
            return cached.profile
        }

        let body: [String: Any] = [
            "context": Self.webRemixContext(),
            "browseId": browseId,
        ]
        guard let data = try? await postWebRemix(endpoint: "browse", body: body),
              var profile = Self.parseArtistBrowseResponse(data: data, browseId: browseId) else {
            return nil
        }

        // Cross-reference LIVE Indonesia & US/Global Top 40 Charts for real chart rank badges!
        async let idChartsTask = fetchCharts(regionCode: "ID")
        async let usChartsTask = fetchCharts(regionCode: "US")
        let (idCharts, usCharts) = await (idChartsTask, usChartsTask)

        let normName = profile.name.lowercased()
        if let matchID = idCharts?.topArtists.first(where: { $0.id == browseId || $0.name.lowercased() == normName }) {
            profile.chartRankIndonesia = matchID.chartRank
        }
        if let matchUS = usCharts?.topArtists.first(where: { $0.id == browseId || $0.name.lowercased() == normName }) {
            profile.chartRankGlobal = matchUS.chartRank
        }

        artistCache[browseId] = (profile, Date())
        artistNameToIdCache[normName] = browseId
        return profile
    }

    func fetchAlbumDetail(browseId: String) async -> MusicAlbumDetail? {
        guard !browseId.isEmpty else { return nil }
        if let cached = albumCache[browseId],
           Date().timeIntervalSince(cached.fetchedAt) < 20 * 60 {
            return cached.detail
        }
        let body: [String: Any] = [
            "context": Self.webRemixContext(),
            "browseId": browseId,
        ]
        guard let data = try? await postWebRemix(endpoint: "browse", body: body),
              let detail = Self.parseAlbumOrPlaylistBrowse(data: data, browseId: browseId) else {
            return nil
        }
        albumCache[browseId] = (detail, Date())
        return detail
    }

    func fetchCharts(regionCode: String = "ID", forceRefresh: Bool = false) async -> MusicChartsPayload? {
        let gl = regionCode.uppercased()
        let selectedCountry = (gl == "US" || gl == "ZZ") ? "ZZ" : gl
        if !forceRefresh,
           let cached = chartsCache[selectedCountry],
           Date().timeIntervalSince(cached.fetchedAt) < 30 * 60 {
            return cached.payload
        }
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": Self.webRemixVersion,
                    "hl": selectedCountry == "ID" ? "id" : "en",
                    "gl": selectedCountry == "ZZ" ? "US" : selectedCountry,
                ]
            ],
            "browseId": "FEmusic_charts",
            "formData": [
                "selectedValues": [selectedCountry]
            ],
        ]
        guard let data = try? await postWebRemix(endpoint: "browse", body: body) else {
            return chartsCache[selectedCountry]?.payload
        }
        let payload = Self.parseChartsBrowseResponse(data: data, regionCode: selectedCountry)
        chartsCache[selectedCountry] = (payload, Date())
        return payload
    }

    nonisolated static func parseSpotifyEmbedHTML(_ html: String) -> SpotifyImportResult? {
        guard let marker = html.range(of: "id=\"__NEXT_DATA__\""),
              let tagEnd = html[marker.upperBound...].firstIndex(of: ">") else {
            return nil
        }
        let start = html.index(after: tagEnd)
        guard let end = html[start...].range(of: "</script>") else { return nil }
        let jsonText = String(html[start..<end.lowerBound])
        guard let jsonData = jsonText.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let state = pageProps["state"] as? [String: Any],
              let dataDict = state["data"] as? [String: Any],
              let entity = dataDict["entity"] as? [String: Any] else {
            return nil
        }

        let collectionTitle = (entity["name"] as? String)
            ?? (entity["title"] as? String)
            ?? "Spotify Playlist"

        // Extract original custom Spotify playlist/album cover art URL from visualIdentity / coverArt!
        let coverArtworkUrl: String? = {
            if let vi = entity["visualIdentity"] as? [String: Any],
               let imgs = vi["image"] as? [[String: Any]],
               let best = imgs.max(by: { (($0["maxWidth"] as? Int) ?? 0) < (($1["maxWidth"] as? Int) ?? 0) }),
               let u = best["url"] as? String, !u.isEmpty {
                return u
            }
            if let ca = entity["coverArt"] as? [String: Any],
               let srcs = ca["sources"] as? [[String: Any]],
               let best = srcs.max(by: { (($0["width"] as? Int) ?? 0) < (($1["width"] as? Int) ?? 0) }),
               let u = best["url"] as? String, !u.isEmpty {
                return u
            }
            return nil
        }()

        var refs: [SpotifyTrackReference] = []
        if let list = entity["trackList"] as? [[String: Any]], !list.isEmpty {
            for (idx, item) in list.enumerated() {
                guard let title = item["title"] as? String, !title.isEmpty else { continue }
                let artist = (item["subtitle"] as? String) ?? ""
                let durMs = (item["duration"] as? Double) ?? Double((item["duration"] as? Int) ?? 0)
                let uri = (item["uri"] as? String) ?? "sp-\(idx)-\(title)"
                refs.append(SpotifyTrackReference(
                    id: uri,
                    title: title,
                    artist: artist,
                    durationSeconds: durMs / 1000.0
                ))
            }
        } else if let title = (entity["name"] as? String) ?? (entity["title"] as? String), !title.isEmpty {
            let artists = (entity["artists"] as? [[String: Any]])?
                .compactMap { $0["name"] as? String }
                .joined(separator: ", ") ?? ""
            let durMs = (entity["duration"] as? Double) ?? Double((entity["duration"] as? Int) ?? 0)
            refs.append(SpotifyTrackReference(
                id: (entity["uri"] as? String) ?? UUID().uuidString,
                title: title,
                artist: artists,
                durationSeconds: durMs / 1000.0
            ))
        }

        guard !refs.isEmpty else { return nil }
        return SpotifyImportResult(collectionTitle: collectionTitle, coverArtworkUrl: coverArtworkUrl, tracks: refs)
    }

    // MARK: - Low-Level InnerTube Networking

    private nonisolated static func webRemixContext() -> [String: Any] {
        [
            "client": [
                "clientName": "WEB_REMIX",
                "clientVersion": Self.webRemixVersion,
                "hl": "id",
                "gl": "ID",
            ]
        ]
    }

    private func postWebRemix(endpoint: String, body: [String: Any]) async throws -> Data {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false") else {
            throw YouTubeMusicError.invalidResponse
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
        req.setValue("67", forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(Self.webRemixVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw YouTubeMusicError.httpError(http.statusCode)
        }
        return data
    }

    private func postPlayer(videoId: String, client: StreamClientIdentity) async throws -> Data {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            throw YouTubeMusicError.invalidResponse
        }
        var clientDict: [String: Any] = [
            "clientName": client.clientName,
            "clientVersion": client.clientVersion,
            "hl": "id",
            "gl": "ID",
        ]
        if let osName = client.osName { clientDict["osName"] = osName }
        if let osVersion = client.osVersion { clientDict["osVersion"] = osVersion }
        if let deviceMake = client.deviceMake { clientDict["deviceMake"] = deviceMake }
        if let deviceModel = client.deviceModel { clientDict["deviceModel"] = deviceModel }

        let body: [String: Any] = [
            "videoId": videoId,
            "context": ["client": clientDict],
            "contentCheckOk": true,
            "racyCheckOk": true,
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(client.clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(client.clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw YouTubeMusicError.httpError(http.statusCode)
        }
        return data
    }

    // MARK: - Master HLS -> Pure Audio-Only Sub-Playlist (itag 234 AAC-LC 131kbps or itag 233 HE-AAC 50kbps)

    private func resolveAudioOnlyHLSURL(fromMaster masterURL: URL, preferLow: Bool = false) async -> URL? {
        var req = URLRequest(url: masterURL)
        req.timeoutInterval = 10
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return Self.extractBestAudioOnlyHLSURL(from: text, preferLow: preferLow)
    }

    nonisolated static func extractBestAudioOnlyHLSURL(from masterPlaylist: String, preferLow: Bool = false) -> URL? {
        var candidates: [(groupRank: Int, url: URL)] = []
        for rawLine in masterPlaylist.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=AUDIO") else { continue }
            guard let uriRange = line.range(of: "URI=\""),
                  let uriEnd = line[uriRange.upperBound...].firstIndex(of: "\"") else {
                continue
            }
            let uriString = String(line[uriRange.upperBound..<uriEnd])
            guard let url = URL(string: uriString) else { continue }

            var rank = 0
            if let grpRange = line.range(of: "GROUP-ID=\""),
               let grpEnd = line[grpRange.upperBound...].firstIndex(of: "\"") {
                let grp = String(line[grpRange.upperBound..<grpEnd])
                if preferLow {
                    rank = (grp == "233") ? 1000 : (grp == "234" ? 100 : (Int(grp) ?? 0))
                } else {
                    rank = (grp == "234") ? 1000 : (Int(grp) ?? 0)
                }
            }
            candidates.append((rank, url))
        }
        return candidates.max(by: { $0.groupRank < $1.groupRank })?.url
    }

    // MARK: - InnerTube Response Parsers

    nonisolated static func parsePlayerResponse(
        data: Data,
        client: StreamClientIdentity,
        quality: AudioQualityPreference = .high
    ) -> ResolvedAudioStream? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let playability = root["playabilityStatus"] as? [String: Any],
              (playability["status"] as? String)?.uppercased() == "OK",
              let streamingData = root["streamingData"] as? [String: Any] else {
            return nil
        }

        // Extract direct `audio/mp4` (itag 140 ~131kbps 44.1kHz AAC-LC for High & offline download, or itag 139 for Low streaming)
        var pickedDirectAudio: (bitrate: Int, stream: ResolvedAudioStream)?
        var bestHighAAC: (bitrate: Int, stream: ResolvedAudioStream)?
        if let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] {
            for fmt in adaptive {
                guard let urlStr = fmt["url"] as? String,
                      let url = URL(string: urlStr),
                      let mime = fmt["mimeType"] as? String,
                      mime.lowercased().contains("audio/mp4") else {
                    continue
                }
                let bitrate = (fmt["bitrate"] as? Int) ?? (fmt["averageBitrate"] as? Int) ?? 0
                let sampleRate = (fmt["audioSampleRate"] as? String).flatMap(Int.init)
                    ?? (fmt["audioSampleRate"] as? Int)
                let initRange = fmt["initRange"] as? [String: Any]
                let indexRange = fmt["indexRange"] as? [String: Any]
                let iStart = (initRange?["start"] as? String).flatMap(Int64.init) ?? (initRange?["start"] as? Int64)
                let iEnd = (initRange?["end"] as? String).flatMap(Int64.init) ?? (initRange?["end"] as? Int64)
                let xStart = (indexRange?["start"] as? String).flatMap(Int64.init) ?? (indexRange?["start"] as? Int64)
                let xEnd = (indexRange?["end"] as? String).flatMap(Int64.init) ?? (indexRange?["end"] as? Int64)
                let contentLen = (fmt["contentLength"] as? String).flatMap(Int64.init) ?? (fmt["contentLength"] as? Int64)
                let candidate = ResolvedAudioStream(
                    url: url,
                    headers: client.mediaHeaders,
                    mimeType: mime,
                    bitrateKbps: bitrate > 0 ? bitrate / 1000 : nil,
                    sampleRateHz: sampleRate,
                    clientName: client.clientName,
                    isHLS: false,
                    isPreviewFallback: false,
                    downloadUrl: url,
                    downloadHeaders: client.mediaHeaders,
                    initRangeStart: iStart,
                    initRangeEnd: iEnd,
                    indexRangeStart: xStart,
                    indexRangeEnd: xEnd,
                    contentLength: contentLen
                )
                // Always track the highest-bitrate 44.1 kHz AAC-LC track (itag 140) for offline CAF caching
                // so itag 139 (22.05 kHz HE-AAC SBR) never causes half-speed decoding!
                let isAACLC = mime.lowercased().contains("mp4a.40.2") || (sampleRate ?? 0) >= 44_100
                if isAACLC {
                    if bestHighAAC == nil || bitrate > bestHighAAC!.bitrate {
                        bestHighAAC = (bitrate, candidate)
                    }
                }
                if pickedDirectAudio == nil {
                    pickedDirectAudio = (bitrate, candidate)
                } else if quality == .low {
                    if bitrate > 0 && bitrate < pickedDirectAudio!.bitrate {
                        pickedDirectAudio = (bitrate, candidate)
                    }
                } else {
                    if bitrate > pickedDirectAudio!.bitrate {
                        pickedDirectAudio = (bitrate, candidate)
                    }
                }
            }
        }

        // 1. Prefer native Apple HLS manifest (`IOS_PRODUCER` returns official Google HLS VOD `.m3u8` with audio-only itag 234/233!)
        //    Works 100% natively in iOS 17/18/26 AVPlayer with zero PO-token 1MB wall & zero container hacks!
        if let hlsStr = streamingData["hlsManifestUrl"] as? String,
           let hlsURL = URL(string: hlsStr) {
            let direct = bestHighAAC?.stream ?? pickedDirectAudio?.stream
            return ResolvedAudioStream(
                url: hlsURL,
                headers: [:],
                mimeType: "application/vnd.apple.mpegurl",
                bitrateKbps: direct?.bitrateKbps ?? (quality == .low ? 50 : 131),
                sampleRateHz: direct?.sampleRateHz ?? 44_100,
                clientName: client.clientName,
                isHLS: true,
                isPreviewFallback: false,
                downloadUrl: direct?.url,
                downloadHeaders: client.mediaHeaders,
                initRangeStart: direct?.initRangeStart,
                initRangeEnd: direct?.initRangeEnd,
                indexRangeStart: direct?.indexRangeStart,
                indexRangeEnd: direct?.indexRangeEnd,
                contentLength: direct?.contentLength
            )
        }

        // 2. Fallback to direct `audio/mp4` (prefer itag 140 AAC-LC 44.1 kHz)
        if let winner = bestHighAAC?.stream ?? pickedDirectAudio?.stream {
            return winner
        }

        // 3. Last resort progressive mp4
        if let formats = streamingData["formats"] as? [[String: Any]] {
            for fmt in formats {
                guard let urlStr = fmt["url"] as? String,
                      let url = URL(string: urlStr),
                      let mime = fmt["mimeType"] as? String,
                      mime.lowercased().contains("mp4") else {
                    continue
                }
                let bitrate = (fmt["bitrate"] as? Int) ?? 0
                return ResolvedAudioStream(
                    url: url,
                    headers: client.mediaHeaders,
                    mimeType: mime,
                    bitrateKbps: bitrate > 0 ? bitrate / 1000 : nil,
                    sampleRateHz: nil,
                    clientName: client.clientName,
                    isHLS: false,
                    isPreviewFallback: false
                )
            }
        }
        return nil
    }

    nonisolated static func extractPlayabilityReason(data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let playability = root["playabilityStatus"] as? [String: Any] else {
            return nil
        }
        let status = (playability["status"] as? String) ?? "UNKNOWN"
        if let reason = playability["reason"] as? String, !reason.isEmpty {
            return "\(status): \(reason)"
        }
        return status
    }

    nonisolated static func parseSearchResponse(data: Data) -> [MusicTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var seen = Set<String>()
        var tracks: [MusicTrack] = []
        collectResponsiveListItems(from: root, into: &tracks, seenIds: &seen)
        return tracks
    }

    nonisolated static func parseHomeResponse(data: Data) -> [MusicShelf] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var shelves: [MusicShelf] = []
        collectShelves(from: root, into: &shelves)
        return shelves
    }

    nonisolated static func parseUpNextResponse(data: Data, excludingVideoId: String) -> [MusicTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var seen: Set<String> = [excludingVideoId]
        var tracks: [MusicTrack] = []
        collectPlaylistPanelRenderers(from: root, into: &tracks, seenIds: &seen)
        return tracks
    }

    // MARK: - Recursive Renderer Walkers

    private nonisolated static func collectShelves(from node: Any, into shelves: inout [MusicShelf]) {
        if let dict = node as? [String: Any] {
            if let carousel = dict["musicCarouselShelfRenderer"] as? [String: Any] {
                let title = extractShelfTitle(from: carousel["header"]) ?? "Pilihan Untukmu"
                var seen = Set<String>()
                var items: [MusicTrack] = []
                if let contents = carousel["contents"] {
                    collectResponsiveListItems(from: contents, into: &items, seenIds: &seen)
                    collectTwoRowItems(from: contents, into: &items, seenIds: &seen)
                }
                if !items.isEmpty {
                    shelves.append(MusicShelf(id: "\(title)-\(shelves.count)", title: title, tracks: items))
                }
                return
            }
            if let shelf = dict["musicShelfRenderer"] as? [String: Any] {
                let title = extractText(from: shelf["title"]) ?? "Lagu Populer"
                var seen = Set<String>()
                var items: [MusicTrack] = []
                if let contents = shelf["contents"] {
                    collectResponsiveListItems(from: contents, into: &items, seenIds: &seen)
                }
                if !items.isEmpty {
                    shelves.append(MusicShelf(id: "\(title)-\(shelves.count)", title: title, tracks: items))
                }
                return
            }
            for v in dict.values {
                collectShelves(from: v, into: &shelves)
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                collectShelves(from: el, into: &shelves)
            }
        }
    }

    private nonisolated static func collectResponsiveListItems(from node: Any, into tracks: inout [MusicTrack], seenIds: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let track = parseResponsiveListItem(renderer),
               let vid = track.youtubeVideoId,
               seenIds.insert(vid).inserted {
                tracks.append(track)
                return
            }
            for v in dict.values {
                collectResponsiveListItems(from: v, into: &tracks, seenIds: &seenIds)
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                collectResponsiveListItems(from: el, into: &tracks, seenIds: &seenIds)
            }
        }
    }

    private nonisolated static func collectTwoRowItems(from node: Any, into tracks: inout [MusicTrack], seenIds: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["musicTwoRowItemRenderer"] as? [String: Any],
               let track = parseTwoRowItem(renderer),
               let vid = track.youtubeVideoId,
               seenIds.insert(vid).inserted {
                tracks.append(track)
                return
            }
            for v in dict.values {
                collectTwoRowItems(from: v, into: &tracks, seenIds: &seenIds)
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                collectTwoRowItems(from: el, into: &tracks, seenIds: &seenIds)
            }
        }
    }

    private nonisolated static func collectPlaylistPanelRenderers(from node: Any, into tracks: inout [MusicTrack], seenIds: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let renderer = dict["playlistPanelVideoRenderer"] as? [String: Any],
               let videoId = renderer["videoId"] as? String,
               !videoId.isEmpty,
               seenIds.insert(videoId).inserted {
                let title = extractText(from: renderer["title"]) ?? "Unknown"
                let byline = extractRunsTexts(from: renderer["longBylineText"] ?? renderer["shortBylineText"])
                    .filter { $0 != " • " && $0 != " · " && $0 != "•" }
                let artist = byline.first ?? "YouTube Music"
                let album = byline.count > 1 ? byline[1] : nil
                let duration = parseDurationString(extractText(from: renderer["lengthText"])) ?? 0
                let thumb = extractBestThumbnailURL(from: renderer["thumbnail"])
                tracks.append(MusicTrack(
                    id: videoId,
                    youtubeVideoId: videoId,
                    title: title,
                    artist: artist,
                    album: album,
                    durationSeconds: duration,
                    artworkUrl: thumb,
                    previewUrl: nil
                ))
                return
            }
            for v in dict.values {
                collectPlaylistPanelRenderers(from: v, into: &tracks, seenIds: &seenIds)
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                collectPlaylistPanelRenderers(from: el, into: &tracks, seenIds: &seenIds)
            }
        }
    }

    private nonisolated static func parseResponsiveListItem(_ renderer: [String: Any]) -> MusicTrack? {
        guard let videoId = findVideoId(in: renderer), !videoId.isEmpty else { return nil }
        let flexColumns = (renderer["flexColumns"] as? [[String: Any]]) ?? []
        let title = flexColumns.first
            .flatMap { ($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] }
            .flatMap { extractText(from: $0) }
            ?? "Unknown"

        var subtitleRuns: [String] = []
        if flexColumns.count > 1,
           let col = flexColumns[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] {
            subtitleRuns = extractRunsTexts(from: col["text"])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0 != "•" && $0 != "·" && $0 != "&" && $0 != "," }
        }

        // Strip leading type tags like "Song", "Lagu", "Video"
        let skipTags: Set<String> = ["song", "lagu", "video", "single", "ep", "album"]
        if let first = subtitleRuns.first, skipTags.contains(first.lowercased()) {
            subtitleRuns.removeFirst()
        }

        var durationSec: Double = 0
        var metaTokens: [String] = []
        for token in subtitleRuns {
            if let dur = parseDurationString(token) {
                durationSec = dur
            } else if !token.lowercased().contains("play") && !token.lowercased().contains("diputar") && !token.lowercased().contains("views") && !token.lowercased().contains("ditonton") {
                metaTokens.append(token)
            }
        }

        if durationSec == 0, let fixedCols = renderer["fixedColumns"] as? [[String: Any]] {
            for fc in fixedCols {
                if let fcr = fc["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any],
                   let txt = extractText(from: fcr["text"]),
                   let dur = parseDurationString(txt) {
                    durationSec = dur
                    break
                }
            }
        }

        let artist = metaTokens.first ?? "YouTube Music"
        let album = metaTokens.count > 1 ? metaTokens.last : nil
        let thumb = extractBestThumbnailURL(from: renderer["thumbnail"])

        return MusicTrack(
            id: videoId,
            youtubeVideoId: videoId,
            title: title,
            artist: artist,
            album: album == artist ? nil : album,
            durationSeconds: durationSec,
            artworkUrl: thumb,
            previewUrl: nil
        )
    }

    private nonisolated static func parseTwoRowItem(_ renderer: [String: Any]) -> MusicTrack? {
        guard let nav = renderer["navigationEndpoint"] as? [String: Any],
              let watch = nav["watchEndpoint"] as? [String: Any],
              let videoId = watch["videoId"] as? String,
              !videoId.isEmpty else {
            return nil
        }
        let title = extractText(from: renderer["title"]) ?? "Unknown"
        let subTokens = extractRunsTexts(from: renderer["subtitle"])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "•" && $0 != "·" && $0.lowercased() != "song" && $0.lowercased() != "lagu" }
        let artist = subTokens.first ?? "YouTube Music"
        let thumb = extractBestThumbnailURL(from: renderer["thumbnailRenderer"])
        return MusicTrack(
            id: videoId,
            youtubeVideoId: videoId,
            title: title,
            artist: artist,
            album: nil,
            durationSeconds: 0,
            artworkUrl: thumb,
            previewUrl: nil
        )
    }

    private nonisolated static func findVideoId(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let pid = dict["playlistItemData"] as? [String: Any],
               let vid = pid["videoId"] as? String, !vid.isEmpty {
                return vid
            }
            if let watch = dict["watchEndpoint"] as? [String: Any],
               let vid = watch["videoId"] as? String, !vid.isEmpty {
                return vid
            }
            for v in dict.values {
                if let found = findVideoId(in: v) { return found }
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                if let found = findVideoId(in: el) { return found }
            }
        }
        return nil
    }

    private nonisolated static func extractShelfTitle(from header: Any?) -> String? {
        guard let dict = header as? [String: Any] else { return nil }
        if let basic = dict["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any] {
            return extractText(from: basic["title"])
        }
        return extractText(from: dict["title"])
    }

    private nonisolated static func extractText(from node: Any?) -> String? {
        guard let dict = node as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String, !simple.isEmpty { return simple }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    private nonisolated static func extractRunsTexts(from node: Any?) -> [String] {
        guard let dict = node as? [String: Any] else { return [] }
        if let runs = dict["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }
        }
        if let simple = dict["simpleText"] as? String { return [simple] }
        return []
    }

    private nonisolated static func extractBestThumbnailURL(from node: Any?) -> String? {
        var bestURL: String?
        var bestArea = -1
        func walk(_ obj: Any) {
            if let dict = obj as? [String: Any] {
                if let thumbs = dict["thumbnails"] as? [[String: Any]] {
                    for t in thumbs {
                        guard let u = t["url"] as? String, !u.isEmpty else { continue }
                        let w = (t["width"] as? Int) ?? 0
                        let h = (t["height"] as? Int) ?? 0
                        let area = w * h
                        if area >= bestArea {
                            bestArea = area
                            bestURL = u
                        }
                    }
                }
                for v in dict.values { walk(v) }
            } else if let arr = obj as? [Any] {
                for el in arr { walk(el) }
            }
        }
        if let node { walk(node) }
        guard var url = bestURL else { return nil }
        // Upgrade Google lh3 thumbnail size cleanly to 1200x1200 ultra-crisp Retina HD cover!
        if url.contains("lh3.googleusercontent.com"), let eqRange = url.range(of: "=w") {
            url = String(url[..<eqRange.lowerBound]) + "=w1200-h1200-l95-rj"
        }
        return url
    }

    private nonisolated static func parseDurationString(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Support both standard "3:36" AND Indonesian locale "3.36" (YouTube Music hl=id uses dot separator!)
        let sep: Character
        if clean.contains(":") {
            sep = ":"
        } else if clean.contains(".") {
            sep = "."
        } else {
            return nil
        }
        let rawParts = clean.split(separator: sep)
        guard rawParts.count == 2 || rawParts.count == 3 else { return nil }
        // Seconds (and minutes when 3-part) MUST be exactly 2 digits so decimal numbers like "1.5" aren't mistaken for durations!
        guard rawParts.last?.count == 2 else { return nil }
        if rawParts.count == 3, rawParts[1].count != 2 { return nil }
        let parts = rawParts.compactMap { Int($0) }
        guard parts.count == rawParts.count else { return nil }
        if parts.count == 2 {
            guard parts[1] < 60 else { return nil }
            return Double(parts[0] * 60 + parts[1])
        } else {
            guard parts[1] < 60, parts[2] < 60 else { return nil }
            return Double(parts[0] * 3600 + parts[1] * 60 + parts[2])
        }
    }

    // MARK: - 7. Artist, Album & Charts InnerTube JSON Parsers

    private nonisolated static func findBrowseId(in node: Any, prefix: String? = nil) -> String? {
        if let dict = node as? [String: Any] {
            if let be = dict["browseEndpoint"] as? [String: Any],
               let bid = be["browseId"] as? String, !bid.isEmpty {
                if prefix == nil || bid.hasPrefix(prefix!) { return bid }
            }
            for v in dict.values {
                if let found = findBrowseId(in: v, prefix: prefix) { return found }
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                if let found = findBrowseId(in: el, prefix: prefix) { return found }
            }
        }
        return nil
    }

    private nonisolated static func parseArtistSearchResponse(data: Data) -> [MusicArtistSummary] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var artists: [MusicArtistSummary] = []
        var seen = Set<String>()

        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                   let bid = findBrowseId(in: renderer["navigationEndpoint"] ?? renderer, prefix: "UC"),
                   seen.insert(bid).inserted {
                    let flex = (renderer["flexColumns"] as? [[String: Any]]) ?? []
                    let name = flex.first
                        .flatMap { ($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] }
                        .flatMap { extractText(from: $0) } ?? ""
                    let subRuns = flex.count > 1
                        ? extractRunsTexts(from: (flex[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"])
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty && $0 != "•" && $0 != "·" && $0.lowercased() != "artist" && $0.lowercased() != "artis" }
                        : []
                    let thumb = extractBestThumbnailURL(from: renderer["thumbnail"])
                    if !name.isEmpty {
                        artists.append(MusicArtistSummary(
                            id: bid,
                            name: name,
                            artworkUrl: thumb,
                            subtitle: subRuns.first,
                            chartRank: nil,
                            chartRegion: nil
                        ))
                    }
                    return
                }
                for v in dict.values { walk(v) }
            } else if let arr = node as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(root)
        return Array(artists.prefix(8))
    }

    private nonisolated static func parseAlbumSearchResponse(data: Data) -> [MusicAlbumSummary] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var albums: [MusicAlbumSummary] = []
        var seen = Set<String>()

        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                   let bid = findBrowseId(in: renderer["navigationEndpoint"] ?? renderer, prefix: "MPRE"),
                   seen.insert(bid).inserted {
                    let flex = (renderer["flexColumns"] as? [[String: Any]]) ?? []
                    let title = flex.first
                        .flatMap { ($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] }
                        .flatMap { extractText(from: $0) } ?? ""
                    let subRuns = flex.count > 1
                        ? extractRunsTexts(from: (flex[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"])
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty && $0 != "•" && $0 != "·" }
                        : []
                    let kindLabel = subRuns.first
                    let year = subRuns.first(where: { $0.count == 4 && $0.allSatisfy(\.isNumber) })
                    let artist = subRuns.first(where: {
                        let lo = $0.lowercased()
                        return lo != "album" && lo != "single" && lo != "ep" && $0 != year
                    }) ?? "YouTube Music"
                    let thumb = extractBestThumbnailURL(from: renderer["thumbnail"])
                    if !title.isEmpty {
                        albums.append(MusicAlbumSummary(
                            id: bid,
                            title: title,
                            artist: artist,
                            year: year,
                            kindLabel: kindLabel,
                            artworkUrl: thumb
                        ))
                    }
                    return
                }
                for v in dict.values { walk(v) }
            } else if let arr = node as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(root)
        return Array(albums.prefix(8))
    }

    private nonisolated static func parseArtistBrowseResponse(data: Data, browseId: String) -> MusicArtistProfile? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let headerDict = root["header"] as? [String: Any]
        let immersive = (headerDict?["musicImmersiveHeaderRenderer"] as? [String: Any])
            ?? (headerDict?["musicVisualHeaderRenderer"] as? [String: Any])

        let name = extractText(from: immersive?["title"]) ?? "Artis"
        let monthly = extractText(from: immersive?["monthlyListenerCount"])
        let subs = (((immersive?["subscriptionButton"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any])?["subscriberCountText"])
            .flatMap { extractText(from: $0) }
        var bio = extractText(from: immersive?["description"])
        let heroThumb = extractBestThumbnailURL(from: immersive?["thumbnail"] ?? immersive?["foregroundThumbnail"])

        var totalViews: String?
        var topSongs: [MusicArtistTopSong] = []
        var albums: [MusicAlbumSummary] = []
        var singles: [MusicAlbumSummary] = []
        var relatedArtists: [MusicArtistSummary] = []

        let sections = ((((root["contents"] as? [String: Any])?["singleColumnBrowseResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]])?.first?["tabRenderer"] as? [String: Any])
            .flatMap { ($0["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any] }
            .flatMap { $0["contents"] as? [[String: Any]] } ?? []

        for sec in sections {
            // 1. Top Songs Shelf (musicShelfRenderer)
            if let shelf = sec["musicShelfRenderer"] as? [String: Any],
               let contents = shelf["contents"] as? [[String: Any]] {
                var rank = 1
                for item in contents {
                    guard let renderer = item["musicResponsiveListItemRenderer"] as? [String: Any],
                          let track = parseResponsiveListItem(renderer) else { continue }
                    let flex = (renderer["flexColumns"] as? [[String: Any]]) ?? []
                    var playsText: String?
                    for fc in flex.dropFirst() {
                        if let t = extractText(from: (fc["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]) {
                            let lo = t.lowercased()
                            if lo.contains("pemutaran") || lo.contains("play") || lo.contains("ditonton") || lo.contains("view") {
                                playsText = t
                                break
                            }
                        }
                    }
                    topSongs.append(MusicArtistTopSong(
                        id: "\(track.id)-\(rank)",
                        track: track,
                        rank: rank,
                        playCountText: playsText
                    ))
                    rank += 1
                }
            }

            // 2. Carousels (Albums, Singles & EPs, Related Artists)
            if let carousel = sec["musicCarouselShelfRenderer"] as? [String: Any] {
                let title = (extractShelfTitle(from: carousel["header"]) ?? "").lowercased()
                let items = (carousel["contents"] as? [[String: Any]]) ?? []

                if title.contains("album") {
                    for it in items {
                        if let card = it["musicTwoRowItemRenderer"] as? [String: Any],
                           let bid = findBrowseId(in: card["navigationEndpoint"] ?? card),
                           let albTitle = extractText(from: card["title"]) {
                            let sub = extractText(from: card["subtitle"])
                            albums.append(MusicAlbumSummary(
                                id: bid,
                                title: albTitle,
                                artist: name,
                                year: sub,
                                kindLabel: "Album",
                                artworkUrl: extractBestThumbnailURL(from: card["thumbnailRenderer"])
                            ))
                        }
                    }
                } else if title.contains("single") || title.contains("ep") {
                    for it in items {
                        if let card = it["musicTwoRowItemRenderer"] as? [String: Any],
                           let bid = findBrowseId(in: card["navigationEndpoint"] ?? card),
                           let sTitle = extractText(from: card["title"]) {
                            let sub = extractText(from: card["subtitle"])
                            singles.append(MusicAlbumSummary(
                                id: bid,
                                title: sTitle,
                                artist: name,
                                year: sub,
                                kindLabel: "Single & EP",
                                artworkUrl: extractBestThumbnailURL(from: card["thumbnailRenderer"])
                            ))
                        }
                    }
                } else if title.contains("penggemar") || title.contains("fans") || title.contains("similar") || title.contains("serupa") {
                    for it in items {
                        if let card = it["musicTwoRowItemRenderer"] as? [String: Any],
                           let bid = findBrowseId(in: card["navigationEndpoint"] ?? card, prefix: "UC"),
                           let relName = extractText(from: card["title"]) {
                            let sub = extractText(from: card["subtitle"])
                            relatedArtists.append(MusicArtistSummary(
                                id: bid,
                                name: relName,
                                artworkUrl: extractBestThumbnailURL(from: card["thumbnailRenderer"]),
                                subtitle: sub,
                                chartRank: nil,
                                chartRegion: nil
                            ))
                        }
                    }
                }
            }

            // 3. Description / About Shelf (total views + full bio)
            if let descShelf = sec["musicDescriptionShelfRenderer"] as? [String: Any] {
                if let sub = extractText(from: descShelf["subheader"]), !sub.isEmpty {
                    totalViews = sub
                }
                if let fullBio = extractText(from: descShelf["description"]),
                   fullBio.count > (bio?.count ?? 0) {
                    bio = fullBio
                }
            }
        }

        return MusicArtistProfile(
            id: browseId,
            name: name,
            artworkUrl: heroThumb,
            monthlyListenersText: monthly,
            subscriberCountText: subs,
            totalViewsText: totalViews,
            bio: bio,
            chartRankIndonesia: nil,
            chartRankGlobal: nil,
            topSongs: topSongs,
            albums: albums,
            singles: singles,
            relatedArtists: relatedArtists
        )
    }

    private nonisolated static func parseAlbumOrPlaylistBrowse(data: Data, browseId: String) -> MusicAlbumDetail? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        var title = "Album"
        var artist = "YouTube Music"
        var artistBrowseId: String?
        var year: String?
        var subtitle: String?
        var artworkUrl: String?

        // Search both responsive header (2025/2026 YTM layout) and legacy detail header
        func findHeader(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let h = (dict["musicResponsiveHeaderRenderer"] as? [String: Any])
                    ?? (dict["musicDetailHeaderRenderer"] as? [String: Any]) {
                    if let t = extractText(from: h["title"]), !t.isEmpty { title = t }
                    if let sub = extractText(from: h["subtitle"]) { subtitle = sub }
                    if let strap = h["straplineTextOne"] {
                        if let a = extractText(from: strap), !a.isEmpty { artist = a }
                        if let bid = findBrowseId(in: strap, prefix: "UC") { artistBrowseId = bid }
                    }
                    if let subRuns = h["subtitle"] {
                        let toks = extractRunsTexts(from: subRuns).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        if let yr = toks.first(where: { $0.count == 4 && $0.allSatisfy(\.isNumber) }) {
                            year = yr
                        }
                        if artist == "YouTube Music", let a = toks.first(where: {
                            let lo = $0.lowercased()
                            return !$0.isEmpty && $0 != "•" && $0 != "·" && lo != "album" && lo != "single" && lo != "ep" && lo != "playlist" && $0 != year
                        }) {
                            artist = a
                        }
                    }
                    if let thumb = extractBestThumbnailURL(from: h["thumbnail"]) {
                        artworkUrl = thumb
                    }
                    return
                }
                for v in dict.values { findHeader(v) }
            } else if let arr = node as? [Any] {
                for el in arr { findHeader(el) }
            }
        }
        findHeader(root)

        var tracks: [MusicTrack] = []
        var seen = Set<String>()
        collectResponsiveListItems(from: root, into: &tracks, seenIds: &seen)
        // Fill missing artist / artwork from album header for clean uniform tracks
        let normalized = tracks.map { t -> MusicTrack in
            var copy = t
            if copy.artist == "YouTube Music" && artist != "YouTube Music" {
                copy.artist = artist
            }
            if copy.artworkUrl == nil {
                copy.artworkUrl = artworkUrl
            }
            if copy.album == nil {
                copy.album = title
            }
            return copy
        }

        return MusicAlbumDetail(
            id: browseId,
            title: title,
            artist: artist,
            artistBrowseId: artistBrowseId,
            year: year,
            subtitle: subtitle,
            artworkUrl: artworkUrl ?? normalized.first?.artworkUrl,
            tracks: normalized
        )
    }

    private nonisolated static func parseChartsBrowseResponse(data: Data, regionCode: String) -> MusicChartsPayload {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return MusicChartsPayload(regionCode: regionCode, regionTitle: regionCode == "ID" ? "Indonesia" : "Global", topArtists: [], topSongs: [])
        }
        let regionTitle = regionCode == "ID" ? "Indonesia" : "Global"
        var topArtists: [MusicArtistSummary] = []
        var topSongs: [MusicTrack] = []
        var seenArtist = Set<String>()
        var seenSong = Set<String>()

        let sections = ((((root["contents"] as? [String: Any])?["singleColumnBrowseResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]])?.first?["tabRenderer"] as? [String: Any])
            .flatMap { ($0["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any] }
            .flatMap { $0["contents"] as? [[String: Any]] } ?? []

        for sec in sections {
            if let carousel = sec["musicCarouselShelfRenderer"] as? [String: Any] {
                let title = (extractShelfTitle(from: carousel["header"]) ?? "").lowercased()
                let items = (carousel["contents"] as? [[String: Any]]) ?? []
                if title.contains("artis") || title.contains("artist") {
                    for (idx, it) in items.enumerated() {
                        guard let row = it["musicResponsiveListItemRenderer"] as? [String: Any],
                              let bid = findBrowseId(in: row["navigationEndpoint"] ?? row, prefix: "UC"),
                              seenArtist.insert(bid).inserted else { continue }
                        let rankText = ((row["customIndexColumn"] as? [String: Any])?["musicCustomIndexColumnRenderer"] as? [String: Any])
                            .flatMap { extractText(from: $0["text"]) }
                        let rank = rankText.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? (idx + 1)
                        let flex = (row["flexColumns"] as? [[String: Any]]) ?? []
                        let name = flex.first
                            .flatMap { ($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] }
                            .flatMap { extractText(from: $0) } ?? ""
                        let sub = flex.count > 1
                            ? extractText(from: (flex[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"])
                            : nil
                        if !name.isEmpty {
                            topArtists.append(MusicArtistSummary(
                                id: bid,
                                name: name,
                                artworkUrl: extractBestThumbnailURL(from: row["thumbnail"]),
                                subtitle: sub,
                                chartRank: rank,
                                chartRegion: regionTitle
                            ))
                        }
                    }
                } else {
                    for it in items {
                        if let row = it["musicResponsiveListItemRenderer"] as? [String: Any],
                           let track = parseResponsiveListItem(row),
                           seenSong.insert(track.id).inserted {
                            topSongs.append(track)
                        }
                    }
                }
            }
            if let shelf = sec["musicShelfRenderer"] as? [String: Any] {
                collectResponsiveListItems(from: shelf, into: &topSongs, seenIds: &seenSong)
            }
        }

        return MusicChartsPayload(
            regionCode: regionCode,
            regionTitle: regionTitle,
            topArtists: topArtists,
            topSongs: Array(topSongs.prefix(25))
        )
    }
}
