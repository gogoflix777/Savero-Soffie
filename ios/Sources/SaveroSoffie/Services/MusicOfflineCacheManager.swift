import Foundation

// MARK: - Offline 44.1 kHz CAF Audio Cache, Chunked Downloader & LRU Trimmer

extension MusicPlayerEngine {
    func isTrackCachedOffline(_ track: MusicTrack) -> Bool {
        guard let vid = track.youtubeVideoId, !vid.isEmpty else { return false }
        let file = cachedAudioFileURL(videoId: vid)
        return FileManager.default.fileExists(atPath: file.path)
    }

    func cancelUnrelatedPrefetches(keeping allowedVideoIds: Set<String>) {
        for (vid, task) in cacheDownloadTasks where !allowedVideoIds.contains(vid) {
            task.cancel()
            cacheDownloadTasks.removeValue(forKey: vid)
        }
    }

    func prefetchTrackForOffline(_ track: MusicTrack) {
        guard let vid = track.youtubeVideoId, !vid.isEmpty else { return }
        let file = cachedAudioFileURL(videoId: vid)
        if FileManager.default.fileExists(atPath: file.path) {
            scheduleBeatAnalysisIfRelevant(videoId: vid, fileURL: file)
            return
        }
        if cacheDownloadTasks[vid] != nil { return }
        let selectedQuality = audioQuality
        // Keep active track + next track prefetches only so rapid skipping never saturates slow Wi-Fi!
        var keep: Set<String> = [vid]
        if let curVid = currentTrack?.youtubeVideoId { keep.insert(curVid) }
        if let nextIdx = resolvedNextQueueIndex(forAutoAdvance: true),
           queue.indices.contains(nextIdx),
           let nxtVid = queue[nextIdx].youtubeVideoId {
            keep.insert(nxtVid)
        }
        cancelUnrelatedPrefetches(keeping: keep)

        cacheDownloadTasks[vid] = Task.detached(priority: .utility) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.cacheDownloadTasks.removeValue(forKey: vid)
                }
            }
            guard let stream = try? await YouTubeMusicEngine.shared.resolveAudioStream(for: track, quality: selectedQuality),
                  !stream.isPreviewFallback else {
                return
            }
            if let _ = await self?.downloadAndTranscodeTo44kCAF(track: track, stream: stream) {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.scheduleBeatAnalysisIfRelevant(videoId: vid, fileURL: file)
                }
            }
        }
    }

    func scheduleBeatAnalysisIfRelevant(videoId: String, fileURL: URL) {
        Task { [weak self] in
            let analysis = await TrackBeatAnalyzer.shared.analyze(videoId: videoId, fileURL: fileURL)
            await MainActor.run { [weak self] in
                guard let self, let analysis else { return }
                if self.currentTrack?.youtubeVideoId == videoId {
                    self.activeBeatAnalysis = analysis
                    self.telemetry.activeBpm = analysis.bpm
                } else if let nextIdx = self.resolvedNextQueueIndex(forAutoAdvance: true),
                          self.queue.indices.contains(nextIdx),
                          self.queue[nextIdx].youtubeVideoId == videoId {
                    self.nextBeatAnalysis = analysis
                    self.telemetry.nextBpm = analysis.bpm
                }
            }
        }
    }

    func cachedAudioFileURL(videoId: String) -> URL {
        let safe = videoId.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
        return cacheDirectory.appendingPathComponent("\(safe)_44k.caf")
    }

    func cachedKaraokeVocalURL(videoId: String) -> URL {
        let safe = videoId.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
        return cacheDirectory.appendingPathComponent("\(safe)_karaoke_vocal_v2.caf")
    }

    func cachedKaraokeInstrumentalURL(videoId: String) -> URL {
        let safe = videoId.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
        return cacheDirectory.appendingPathComponent("\(safe)_karaoke_inst_v2.caf")
    }

    func cachedKaraokeFallbackURL(videoId: String) -> URL {
        let safe = videoId.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
        return cacheDirectory.appendingPathComponent("\(safe)_karaoke_spec_v2.caf")
    }

    nonisolated static func purgeLegacyRawAudioCache(directory: URL) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for u in urls {
            let name = u.lastPathComponent.lowercased()
            if name.hasSuffix(".aac") || name.hasSuffix(".m4a") || name.hasSuffix("_48k.caf") || name.hasSuffix("_karaoke.caf") {
                try? fm.removeItem(at: u)
            }
        }
    }

    nonisolated static func trimAudioCacheIfNeeded(directory: URL, maxBytes: Int64) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else {
            return
        }
        var items: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for u in urls {
            guard let vals = try? u.resourceValues(forKeys: keys) else { continue }
            let sz = Int64(vals.fileSize ?? 0)
            let dt = vals.contentModificationDate ?? .distantPast
            items.append((u, sz, dt))
            total += sz
        }
        guard total > maxBytes else { return }
        let target = Int64(Double(maxBytes) * 0.80)
        for entry in items.sorted(by: { $0.date < $1.date }) {
            if total <= target { break }
            try? fm.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    func downloadAndDemuxToLocalAAC(track: MusicTrack, stream: ResolvedAudioStream) async -> URL? {
        await downloadAndTranscodeTo44kCAF(track: track, stream: stream)
    }

    /// Ultra-fast 2-wide parallel 512 KB `&range=` chunk downloader (~1.5s/song — bypasses GoogleVideo single-GET throttle)
    /// and transcodes directly to native 1:1 44.1 kHz Stereo `.caf` (0% speed/pitch drift, ready for AutoMix + UVR5 AI Karaoke + Dolby).
    func downloadAndTranscodeTo44kCAF(track: MusicTrack, stream: ResolvedAudioStream) async -> URL? {
        let vid = track.youtubeVideoId ?? track.id
        let file = cachedAudioFileURL(videoId: vid)
        if FileManager.default.fileExists(atPath: file.path) {
            return file
        }
        guard let fetchURL = stream.downloadUrl ?? (stream.isHLS ? nil : stream.url) else {
            return nil
        }
        let hdrs = stream.downloadHeaders.isEmpty ? stream.headers : stream.downloadHeaders

        guard let fullData = await Self.fetchChunkedAudioBytes(
            url: fetchURL,
            headers: hdrs,
            knownLength: stream.contentLength
        ), fullData.count > 20_000 else {
            return nil
        }

        let sr = stream.sampleRateHz
        let ok = await Task.detached(priority: .utility) { () -> Bool in
            guard let aacData = YouTubeMP4AudioDemuxer.convertFullFMP4ToStandaloneAAC(
                fullData: fullData,
                fallbackSampleRate: sr
            ) else {
                return false
            }
            return TrackBeatAnalyzer.transcodeToIndexed44kCAF(sourceAACData: aacData, destinationCAF: file)
        }.value
        return ok ? file : nil
    }

    nonisolated static func fetchChunkedAudioBytes(
        url: URL,
        headers: [String: String],
        knownLength: Int64?
    ) async -> Data? {
        let chunkSize: Int64 = 524_288

        func fetchRange(start: Int64, end: Int64) async -> Data? {
            let baseStr = url.absoluteString
            let sep = baseStr.contains("?") ? "&" : "?"
            guard let rangedURL = URL(string: "\(baseStr)\(sep)range=\(start)-\(end)") else { return nil }
            for attempt in 0..<2 {
                var req = URLRequest(url: rangedURL)
                for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
                req.timeoutInterval = 20
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   !data.isEmpty {
                    return data
                }
                if attempt == 0 {
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
            return nil
        }

        if let totalLen = knownLength, totalLen > chunkSize && totalLen < 40_000_000 {
            var ranges: [(Int, Int64, Int64)] = []
            var offset: Int64 = 0
            var idx = 0
            while offset < totalLen {
                let end = min(totalLen - 1, offset + chunkSize - 1)
                ranges.append((idx, offset, end))
                offset = end + 1
                idx += 1
            }

            var chunks = Array<Data?>(repeating: nil, count: ranges.count)
            for batchStart in stride(from: 0, to: ranges.count, by: 2) {
                guard !Task.isCancelled else { return nil }
                let batchEnd = min(batchStart + 2, ranges.count)
                let slice = ranges[batchStart..<batchEnd]
                let fetched: [(Int, Data?)] = await withTaskGroup(of: (Int, Data?).self) { group in
                    for (i, s, e) in slice {
                        group.addTask {
                            let d = await fetchRange(start: s, end: e)
                            return (i, d)
                        }
                    }
                    var out: [(Int, Data?)] = []
                    for await pair in group { out.append(pair) }
                    return out
                }
                for (i, d) in fetched {
                    guard let d else { return nil }
                    chunks[i] = d
                }
            }
            var combined = Data()
            combined.reserveCapacity(Int(totalLen))
            for part in chunks {
                guard let part else { return nil }
                combined.append(part)
            }
            return Int64(combined.count) >= Int64(Double(totalLen) * 0.95) ? combined : nil
        }

        var combined = Data()
        var offset: Int64 = 0
        while offset < 25_000_000 {
            guard !Task.isCancelled else { return nil }
            guard let part = await fetchRange(start: offset, end: offset + chunkSize - 1) else {
                return nil
            }
            combined.append(part)
            if Int64(part.count) < chunkSize { break }
            offset += Int64(part.count)
        }
        return combined.count > 20_000 ? combined : nil
    }
}
