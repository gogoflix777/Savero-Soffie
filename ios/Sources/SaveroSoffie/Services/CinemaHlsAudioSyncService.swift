import Foundation

// MARK: - Background HLS Audio Extractor + Multi-Language AI Subtitle Sync + AI Translate to ID
// Pure-Swift port of Desktop `hls_audio.rs` + `hls_sync.rs` -> Supabase Edge Function `subtitle-sync`

struct SubtitleSyncEdgeResult: Decodable, Sendable {
    let ok: Bool?
    let status: String?
    let offsetSec: Double?
    let confidence: Double?
    let matchedCount: Int?
    let sampleSpoken: String?
    let sampleCue: String?
    let transcript: String?
    let language: String?
    let reason: String?
    let error: String?
}

struct CinemaHlsCapturedStream: Equatable, Sendable {
    let url: String
    let manifestBody: String?
    let referer: String
    let origin: String
}

actor CinemaHlsAudioSyncService {
    static let shared = CinemaHlsAudioSyncService()

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 28
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - End-to-End AI Subtitle Sync from Captured HLS Stream

    func syncSubtitlesWithAudio(
        stream: CinemaHlsCapturedStream,
        cues: [CinemaSubtitleCue],
        anchorSec: Double,
        originalLanguage: String? = nil,
        onProgress: @escaping @Sendable (Int, String) async -> Void
    ) async throws -> SubtitleSyncEdgeResult {
        await onProgress(12, AppStrings.t("Membaca playlist stream...", en: "Reading stream playlist..."))
        let media = try await resolveMediaPlaylist(stream: stream)
        guard !media.isEncrypted else {
            throw NSError(domain: "CinemaHlsAudioSync", code: 422, userInfo: [
                NSLocalizedDescriptionKey: AppStrings.t("Stream terenkripsi — gunakan sinkronisasi manual cepat.", en: "Encrypted stream — use quick manual sync.")
            ])
        }

        let picked = selectSegments(in: media, anchorSec: anchorSec, minDurationSec: 12.0)
        guard !picked.isEmpty else {
            throw NSError(domain: "CinemaHlsAudioSync", code: 422, userInfo: [
                NSLocalizedDescriptionKey: AppStrings.t("Segmen audio belum tersedia di posisi ini.", en: "Audio segment unavailable at this position.")
            ])
        }

        await onProgress(32, AppStrings.t("Mengambil cuplikan audio...", en: "Downloading audio slice..."))
        let initData: Data?
        if let initUrl = media.initMapUrl {
            initData = try? await fetchBytes(urlString: initUrl, stream: stream)
        } else {
            initData = nil
        }

        var downloaded: [Data] = []
        downloaded.reserveCapacity(picked.count)
        for seg in picked {
            let bytes = try await fetchBytes(urlString: seg.url, stream: stream)
            downloaded.append(bytes)
        }

        await onProgress(55, AppStrings.t("Mengekstrak suara dialog...", en: "Extracting speech audio..."))
        let playlistStart = picked[0].startSec
        let playlistDur = picked.reduce(0.0) { $0 + $1.durationSec }

        let extracted: ExtractedClip?
        if let initData {
            extracted = Self.extractFmp4AudioM4A(
                initData: initData,
                fragments: downloaded,
                playlistStartSec: playlistStart,
                playlistDurationSec: playlistDur
            )
        } else {
            extracted = Self.extractMpegTsAudio(
                segments: downloaded,
                playlistStartSec: playlistStart,
                playlistDurationSec: playlistDur
            )
        }

        guard let clip = extracted, clip.data.count >= 512 else {
            throw NSError(domain: "CinemaHlsAudioSync", code: 422, userInfo: [
                NSLocalizedDescriptionKey: AppStrings.t("Format audio server ini belum mendukung AI Sync.", en: "This server's audio format does not support AI Sync.")
            ])
        }

        await onProgress(74, AppStrings.t("Mencocokkan dialog dengan AI...", en: "Aligning dialogue with AI..."))

        struct SyncCueDTO: Encodable, Sendable {
            let i: Int
            let s: Double
            let e: Double
            let t: String
        }
        struct SyncRequestDTO: Encodable, Sendable {
            let audioBase64: String
            let audioMime: String
            let clipStartSec: Double
            let clipDurationSec: Double
            let cues: [SyncCueDTO]
            let originalLanguage: String?
        }

        let windowCues = CinemaSubtitleSyncHelper.buildCandidateCuesWindow(
            from: cues,
            around: clip.exactStartSec,
            radiusSec: 75.0,
            maxCount: 110
        )
        let dtoCues = windowCues.enumerated().map { idx, c in
            SyncCueDTO(i: idx, s: c.start, e: c.end, t: c.text)
        }
        let body = SyncRequestDTO(
            audioBase64: clip.data.base64EncodedString(),
            audioMime: clip.mime,
            clipStartSec: (clip.exactStartSec * 1000).rounded() / 1000,
            clipDurationSec: (clip.durationSec * 100).rounded() / 100,
            cues: dtoCues,
            originalLanguage: originalLanguage
        )

        let res: SubtitleSyncEdgeResult = try await EdgeFunctionClient.shared.post(
            slug: "subtitle-sync",
            body: body,
            timeout: 35,
            errorDomain: "CinemaHlsAudioSync"
        )
        await onProgress(100, AppStrings.t("Selesai", en: "Done"))
        return res
    }

    // MARK: - Free AI Subtitle Translation to Indonesian (Batched Google Translate)

    func translateCuesToIndonesian(_ cues: [CinemaSubtitleCue]) async -> [CinemaSubtitleCue]? {
        guard !cues.isEmpty else { return nil }
        let sep = "\n§§§\n"
        var translatedTexts: [String] = []
        translatedTexts.reserveCapacity(cues.count)

        var idx = 0
        while idx < cues.count {
            var batch: [String] = []
            var batchChars = 0
            while idx < cues.count && batch.count < 28 && batchChars + cues[idx].text.count < 2400 {
                let t = cues[idx].text.replacingOccurrences(of: "\n", with: " ")
                batch.append(t)
                batchChars += t.count + sep.count
                idx += 1
            }
            let joined = batch.joined(separator: sep)
            guard let translatedChunk = await translateTextToIndonesian(joined) else {
                // Keep original for failed chunk rather than dropping cues
                translatedTexts.append(contentsOf: batch)
                continue
            }
            let parts = translatedChunk
                .components(separatedBy: "§§§")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == batch.count {
                translatedTexts.append(contentsOf: parts)
            } else {
                for j in 0..<batch.count {
                    translatedTexts.append(j < parts.count && !parts[j].isEmpty ? parts[j] : batch[j])
                }
            }
        }

        guard translatedTexts.count == cues.count else { return nil }
        return zip(cues, translatedTexts).map { cue, text in
            CinemaSubtitleCue(start: cue.start, end: cue.end, text: text)
        }
    }

    private func translateTextToIndonesian(_ text: String) async -> String? {
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: "id"),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = arr.first as? [[Any]] else {
            return nil
        }
        let pieces = sentences.compactMap { $0.first as? String }
        return pieces.isEmpty ? nil : pieces.joined()
    }

    // MARK: - HLS Playlist Resolution & Segment Selection

    private struct HlsVariant {
        let url: String
        let bandwidth: UInt64
        let isAudioOnly: Bool
    }

    private struct HlsSegment {
        let index: Int
        let url: String
        let startSec: Double
        let durationSec: Double
    }

    private struct HlsMediaPlaylist {
        let initMapUrl: String?
        let isEncrypted: Bool
        let totalDurationSec: Double
        let segments: [HlsSegment]
    }

    private struct ExtractedClip {
        let data: Data
        let mime: String
        let exactStartSec: Double
        let durationSec: Double
    }

    private func fetchText(urlString: String, stream: CinemaHlsCapturedStream) async throws -> String {
        let data = try await fetchBytes(urlString: urlString, stream: stream)
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            throw NSError(domain: "CinemaHlsAudioSync", code: 422)
        }
        return text
    }

    private func fetchBytes(urlString: String, stream: CinemaHlsCapturedStream) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        if !stream.origin.isEmpty { req.setValue(stream.origin, forHTTPHeaderField: "Origin") }
        if !stream.referer.isEmpty { req.setValue(stream.referer, forHTTPHeaderField: "Referer") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
            throw NSError(domain: "CinemaHlsAudioSync", code: (resp as? HTTPURLResponse)?.statusCode ?? 500)
        }
        return data
    }

    private func resolveMediaPlaylist(stream: CinemaHlsCapturedStream) async throws -> HlsMediaPlaylist {
        let body: String
        if let inline = stream.manifestBody, inline.contains("#EXTM3U") {
            body = inline
        } else {
            body = try await fetchText(urlString: stream.url, stream: stream)
        }
        if let direct = Self.parseMediaPlaylist(body, baseURLString: stream.url) {
            return direct
        }
        let variants = Self.parseMasterPlaylist(body, baseURLString: stream.url)
        for v in variants.prefix(2) {
            if let text = try? await fetchText(urlString: v.url, stream: stream),
               let media = Self.parseMediaPlaylist(text, baseURLString: v.url) {
                return media
            }
        }
        throw NSError(domain: "CinemaHlsAudioSync", code: 422, userInfo: [
            NSLocalizedDescriptionKey: AppStrings.t("Playlist HLS tidak ditemukan.", en: "HLS playlist not found.")
        ])
    }

    private static func parseMasterPlaylist(_ m3u8: String, baseURLString: String) -> [HlsVariant] {
        guard let base = URL(string: baseURLString) else { return [] }
        let lines = m3u8.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var out: [HlsVariant] = []
        for (idx, line) in lines.enumerated() {
            if line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=AUDIO"),
               let uri = extractQuotedAttr(line, key: "URI"),
               let resolved = URL(string: uri, relativeTo: base)?.absoluteString {
                let isDef = line.contains("DEFAULT=YES") || line.contains("AUTOSELECT=YES")
                out.append(HlsVariant(url: resolved, bandwidth: isDef ? 0 : 1, isAudioOnly: true))
            } else if line.hasPrefix("#EXT-X-STREAM-INF:") {
                let bw = extractUIntAttr(line, key: "BANDWIDTH") ?? 50_000_000
                if let nextURI = lines[(idx + 1)...].first(where: { !$0.isEmpty && !$0.hasPrefix("#") }),
                   let resolved = URL(string: nextURI, relativeTo: base)?.absoluteString {
                    out.append(HlsVariant(url: resolved, bandwidth: bw, isAudioOnly: false))
                }
            }
        }
        return out.sorted {
            if $0.isAudioOnly != $1.isAudioOnly { return $0.isAudioOnly }
            return $0.bandwidth < $1.bandwidth
        }
    }

    private static func parseMediaPlaylist(_ m3u8: String, baseURLString: String) -> HlsMediaPlaylist? {
        guard m3u8.contains("#EXTINF:"), let base = URL(string: baseURLString) else { return nil }
        var initMap: String?
        var isEncrypted = false
        var segments: [HlsSegment] = []
        var acc = 0.0
        var pendingDur: Double?

        for raw in m3u8.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#EXT-X-KEY:") {
                if !line.contains("METHOD=NONE") { isEncrypted = true }
            } else if line.hasPrefix("#EXT-X-MAP:"), initMap == nil,
                      let uri = extractQuotedAttr(line, key: "URI"),
                      let resolved = URL(string: uri, relativeTo: base)?.absoluteString {
                initMap = resolved
            } else if line.hasPrefix("#EXTINF:") {
                let val = String(line.dropFirst(8)).split(separator: ",").first.map(String.init) ?? ""
                if let d = Double(val.trimmingCharacters(in: .whitespaces)), d.isFinite, d > 0 {
                    pendingDur = d
                }
            } else if !line.hasPrefix("#"), let dur = pendingDur {
                pendingDur = nil
                if let resolved = URL(string: line, relativeTo: base)?.absoluteString {
                    segments.append(HlsSegment(index: segments.count, url: resolved, startSec: acc, durationSec: dur))
                    acc += dur
                }
            }
        }
        guard !segments.isEmpty else { return nil }
        return HlsMediaPlaylist(initMapUrl: initMap, isEncrypted: isEncrypted, totalDurationSec: acc, segments: segments)
    }

    private func selectSegments(in playlist: HlsMediaPlaylist, anchorSec: Double, minDurationSec: Double) -> [HlsSegment] {
        guard !playlist.segments.isEmpty else { return [] }
        let target = min(max(0, anchorSec), max(0, playlist.totalDurationSec - 6.0))
        let startIdx = playlist.segments.firstIndex(where: { $0.startSec + $0.durationSec > target }) ?? (playlist.segments.count - 1)
        let want = min(22.0, max(6.0, minDurationSec))
        var picked: [HlsSegment] = []
        var acc = 0.0
        for seg in playlist.segments[startIdx...].prefix(3) {
            picked.append(seg)
            acc += seg.durationSec
            if acc >= want { break }
        }
        return picked
    }

    private static func extractQuotedAttr(_ line: String, key: String) -> String? {
        let needle = "\(key)=\""
        guard let r = line.range(of: needle) else { return nil }
        let rest = line[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }

    private static func extractUIntAttr(_ line: String, key: String) -> UInt64? {
        let needle = "\(key)="
        guard let r = line.range(of: needle) else { return nil }
        let digits = line[r.upperBound...].prefix { $0.isNumber }
        return UInt64(digits)
    }

    // MARK: - Pure-Swift fMP4 (.m4s) & MPEG-TS (.ts) Audio Stripper -> Flat .m4a

    private struct BoxSpan {
        let type: UInt32
        let pos: Int
        let size: Int
        let hdr: Int
    }

    private static func fourCC(_ s: StaticString) -> UInt32 {
        s.withUTF8Buffer { buf in
            (UInt32(buf[0]) << 24) | (UInt32(buf[1]) << 16) | (UInt32(buf[2]) << 8) | UInt32(buf[3])
        }
    }

    private static func u16BE(_ b: [UInt8], _ o: Int) -> UInt16? {
        guard o >= 0, o + 2 <= b.count else { return nil }
        return (UInt16(b[o]) << 8) | UInt16(b[o + 1])
    }

    private static func u32BE(_ b: [UInt8], _ o: Int) -> UInt32? {
        guard o >= 0, o + 4 <= b.count else { return nil }
        return (UInt32(b[o]) << 24) | (UInt32(b[o + 1]) << 16) | (UInt32(b[o + 2]) << 8) | UInt32(b[o + 3])
    }

    private static func i32BE(_ b: [UInt8], _ o: Int) -> Int32? {
        u32BE(b, o).map { Int32(bitPattern: $0) }
    }

    private static func u64BE(_ b: [UInt8], _ o: Int) -> UInt64? {
        guard o >= 0, o + 8 <= b.count else { return nil }
        let hi = UInt64(u32BE(b, o) ?? 0)
        let lo = UInt64(u32BE(b, o + 4) ?? 0)
        return (hi << 32) | lo
    }

    private static func appendU16(_ out: inout [UInt8], _ v: UInt16) {
        out.append(UInt8((v >> 8) & 0xFF)); out.append(UInt8(v & 0xFF))
    }

    private static func appendU32(_ out: inout [UInt8], _ v: UInt32) {
        out.append(UInt8((v >> 24) & 0xFF)); out.append(UInt8((v >> 16) & 0xFF))
        out.append(UInt8((v >> 8) & 0xFF)); out.append(UInt8(v & 0xFF))
    }

    private static func wrapBox(_ type: UInt32, _ payload: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(payload.count + 8)
        appendU32(&out, UInt32(payload.count + 8))
        appendU32(&out, type)
        out.append(contentsOf: payload)
        return out
    }

    private static func parseBoxes(_ b: [UInt8], start: Int, end: Int) -> [BoxSpan] {
        var out: [BoxSpan] = []
        var pos = start
        let limit = min(end, b.count)
        while pos + 8 <= limit {
            guard let rawSz = u32BE(b, pos), let typ = u32BE(b, pos + 4) else { break }
            let size: Int
            let hdr: Int
            if rawSz == 1 {
                guard let ext = u64BE(b, pos + 8), ext <= UInt64(limit - pos) else { break }
                size = Int(ext); hdr = 16
            } else if rawSz == 0 {
                size = limit - pos; hdr = 8
            } else {
                size = Int(rawSz); hdr = 8
            }
            guard size >= hdr, pos + size <= limit else { break }
            out.append(BoxSpan(type: typ, pos: pos, size: size, hdr: hdr))
            pos += size
        }
        return out
    }

    private static func buildFlatM4A(
        stsd: [UInt8],
        timescale: UInt32,
        sampleDurations: [UInt32],
        sampleSizes: [UInt32],
        mdatPayload: [UInt8]
    ) -> Data {
        let ftyp = wrapBox(fourCC("ftyp"), Array("M4A \0\0\0\0isomM4A mp42".utf8))
        let totalTicks: UInt64 = sampleDurations.reduce(0) { $0 + UInt64($1) }
        let durationMs = UInt32(((Double(totalTicks) / Double(max(1, timescale))) * 1000.0).rounded())
        let sampleCount = UInt32(sampleSizes.count)

        var rle: [(UInt32, UInt32)] = []
        for dur in sampleDurations {
            if let last = rle.last, last.1 == dur {
                rle[rle.count - 1].0 += 1
            } else {
                rle.append((1, dur))
            }
        }
        var sttsB: [UInt8] = [0, 0, 0, 0]
        appendU32(&sttsB, UInt32(rle.count))
        for (c, d) in rle { appendU32(&sttsB, c); appendU32(&sttsB, d) }
        let stts = wrapBox(fourCC("stts"), sttsB)

        var stscB: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 1]
        appendU32(&stscB, 1); appendU32(&stscB, sampleCount); appendU32(&stscB, 1)
        let stsc = wrapBox(fourCC("stsc"), stscB)

        var stszB: [UInt8] = Array(repeating: 0, count: 8)
        appendU32(&stszB, sampleCount)
        for sz in sampleSizes { appendU32(&stszB, sz) }
        let stsz = wrapBox(fourCC("stsz"), stszB)

        func buildMoov(mdatOffset: UInt32) -> [UInt8] {
            var stcoB: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 1]
            appendU32(&stcoB, mdatOffset)
            let stco = wrapBox(fourCC("stco"), stcoB)
            let stbl = wrapBox(fourCC("stbl"), stsd + stts + stsc + stsz + stco)
            let smhd = wrapBox(fourCC("smhd"), Array(repeating: 0, count: 8))
            let urlBox = wrapBox(fourCC("url "), [0, 0, 0, 1])
            let dref = wrapBox(fourCC("dref"), [0, 0, 0, 0, 0, 0, 0, 1] + urlBox)
            let dinf = wrapBox(fourCC("dinf"), dref)
            let minf = wrapBox(fourCC("minf"), smhd + dinf + stbl)

            var mdhdB = Array(repeating: UInt8(0), count: 24)
            writeU32(&mdhdB, 12, timescale)
            writeU32(&mdhdB, 16, UInt32(min(totalTicks, UInt64(UInt32.max))))
            mdhdB[20] = 0x55; mdhdB[21] = 0xC4
            let mdhd = wrapBox(fourCC("mdhd"), mdhdB)

            var hdlrB = Array(repeating: UInt8(0), count: 25)
            writeU32(&hdlrB, 8, fourCC("soun"))
            let hdlr = wrapBox(fourCC("hdlr"), hdlrB)
            let mdia = wrapBox(fourCC("mdia"), mdhd + hdlr + minf)

            var tkhdB = Array(repeating: UInt8(0), count: 84)
            tkhdB[3] = 3
            writeU32(&tkhdB, 12, 1)
            writeU32(&tkhdB, 20, durationMs)
            tkhdB[36] = 0x01; tkhdB[37] = 0x00
            writeU32(&tkhdB, 40, 0x0001_0000)
            writeU32(&tkhdB, 56, 0x0001_0000)
            writeU32(&tkhdB, 72, 0x4000_0000)
            let tkhd = wrapBox(fourCC("tkhd"), tkhdB)
            let trak = wrapBox(fourCC("trak"), tkhd + mdia)

            var mvhdB = Array(repeating: UInt8(0), count: 100)
            writeU32(&mvhdB, 12, 1000)
            writeU32(&mvhdB, 16, durationMs)
            writeU32(&mvhdB, 20, 0x0001_0000)
            mvhdB[24] = 0x01; mvhdB[25] = 0x00
            writeU32(&mvhdB, 36, 0x0001_0000)
            writeU32(&mvhdB, 52, 0x0001_0000)
            writeU32(&mvhdB, 68, 0x4000_0000)
            writeU32(&mvhdB, 96, 2)
            let mvhd = wrapBox(fourCC("mvhd"), mvhdB)
            return wrapBox(fourCC("moov"), mvhd + trak)
        }

        let probe = buildMoov(mdatOffset: 0)
        let mdatOffset = UInt32(ftyp.count + probe.count + 8)
        let moov = buildMoov(mdatOffset: mdatOffset)
        let mdat = wrapBox(fourCC("mdat"), mdatPayload)
        return Data(ftyp + moov + mdat)
    }

    private static func writeU32(_ buf: inout [UInt8], _ o: Int, _ v: UInt32) {
        buf[o] = UInt8((v >> 24) & 0xFF)
        buf[o + 1] = UInt8((v >> 16) & 0xFF)
        buf[o + 2] = UInt8((v >> 8) & 0xFF)
        buf[o + 3] = UInt8(v & 0xFF)
    }

    private static func extractFmp4AudioM4A(
        initData: Data,
        fragments: [Data],
        playlistStartSec: Double,
        playlistDurationSec: Double
    ) -> ExtractedClip? {
        let initBytes = Array(initData)
        guard initBytes.count >= 32, !fragments.isEmpty else { return nil }
        guard let moov = parseBoxes(initBytes, start: 0, end: initBytes.count).first(where: { $0.type == fourCC("moov") }) else {
            return nil
        }
        let moovChildren = parseBoxes(initBytes, start: moov.pos + moov.hdr, end: moov.pos + moov.size)

        var trackId: UInt32?
        var timescale: UInt32 = 48000
        var stsdBox: [UInt8]?
        for ch in moovChildren where ch.type == fourCC("trak") {
            let tChildren = parseBoxes(initBytes, start: ch.pos + ch.hdr, end: ch.pos + ch.size)
            var tid: UInt32?
            var ts: UInt32?
            var stsd: [UInt8]?
            var isSoun = false
            for tc in tChildren {
                if tc.type == fourCC("tkhd") {
                    let body = tc.pos + tc.hdr
                    let ver = initBytes[body]
                    tid = ver == 1 ? u32BE(initBytes, body + 20) : u32BE(initBytes, body + 12)
                } else if tc.type == fourCC("mdia") {
                    for mc in parseBoxes(initBytes, start: tc.pos + tc.hdr, end: tc.pos + tc.size) {
                        if mc.type == fourCC("mdhd") {
                            let body = mc.pos + mc.hdr
                            let ver = initBytes[body]
                            ts = ver == 1 ? u32BE(initBytes, body + 20) : u32BE(initBytes, body + 12)
                        } else if mc.type == fourCC("hdlr") {
                            let body = mc.pos + mc.hdr
                            if u32BE(initBytes, body + 8) == fourCC("soun") { isSoun = true }
                        } else if mc.type == fourCC("minf") {
                            for minc in parseBoxes(initBytes, start: mc.pos + mc.hdr, end: mc.pos + mc.size) where minc.type == fourCC("stbl") {
                                for sc in parseBoxes(initBytes, start: minc.pos + minc.hdr, end: minc.pos + minc.size) where sc.type == fourCC("stsd") {
                                    stsd = Array(initBytes[sc.pos..<(sc.pos + sc.size)])
                                }
                            }
                        }
                    }
                }
            }
            if isSoun, let tid, let ts, ts > 0, let stsd {
                trackId = tid; timescale = ts; stsdBox = stsd; break
            }
        }
        guard let audioTid = trackId, let stsd = stsdBox else { return nil }

        var defaultDur: UInt32 = 1024
        var defaultSz: UInt32 = 0
        for ch in moovChildren where ch.type == fourCC("mvex") {
            for mc in parseBoxes(initBytes, start: ch.pos + ch.hdr, end: ch.pos + ch.size) where mc.type == fourCC("trex") {
                let tb = mc.pos + mc.hdr
                if u32BE(initBytes, tb + 4) == audioTid {
                    defaultDur = u32BE(initBytes, tb + 12) ?? defaultDur
                    defaultSz = u32BE(initBytes, tb + 16) ?? defaultSz
                }
            }
        }

        var firstTfdt: UInt64?
        var sampleDurs: [UInt32] = []
        var sampleSizes: [UInt32] = []
        var mdatPayload: [UInt8] = []

        for fragData in fragments {
            let frag = Array(fragData)
            for moof in parseBoxes(frag, start: 0, end: frag.count) where moof.type == fourCC("moof") {
                let mCh = parseBoxes(frag, start: moof.pos + moof.hdr, end: moof.pos + moof.size)
                var targetTraf: BoxSpan?
                var baseOffset: UInt64?
                var defDur = defaultDur
                var defSz = defaultSz
                var fragTfdt: UInt64?

                for traf in mCh where traf.type == fourCC("traf") {
                    let tCh = parseBoxes(frag, start: traf.pos + traf.hdr, end: traf.pos + traf.size)
                    var matched = false
                    for tc in tCh {
                        if tc.type == fourCC("tfhd") {
                            let tb = tc.pos + tc.hdr
                            guard tb + 8 <= frag.count else { break }
                            let flags = (UInt32(frag[tb + 1]) << 16) | (UInt32(frag[tb + 2]) << 8) | UInt32(frag[tb + 3])
                            guard u32BE(frag, tb + 4) == audioTid else { break }
                            matched = true
                            var cur = tb + 8
                            if (flags & 0x01) != 0 { baseOffset = u64BE(frag, cur); cur += 8 }
                            if (flags & 0x02) != 0 { cur += 4 }
                            if (flags & 0x08) != 0 { defDur = u32BE(frag, cur) ?? defDur; cur += 4 }
                            if (flags & 0x10) != 0 { defSz = u32BE(frag, cur) ?? defSz }
                        } else if tc.type == fourCC("tfdt") {
                            let tb = tc.pos + tc.hdr
                            let ver = frag[tb]
                            fragTfdt = ver == 1 ? u64BE(frag, tb + 4) : u32BE(frag, tb + 4).map(UInt64.init)
                        }
                    }
                    if matched { targetTraf = traf; break }
                }
                guard let traf = targetTraf else { continue }
                if firstTfdt == nil { firstTfdt = fragTfdt }

                var runPos = baseOffset.flatMap { Int(exactly: $0) } ?? moof.pos
                for tc in parseBoxes(frag, start: traf.pos + traf.hdr, end: traf.pos + traf.size) where tc.type == fourCC("trun") {
                    let tb = tc.pos + tc.hdr
                    guard tb + 8 <= frag.count else { continue }
                    let flags = (UInt32(frag[tb + 1]) << 16) | (UInt32(frag[tb + 2]) << 8) | UInt32(frag[tb + 3])
                    let count = Int(u32BE(frag, tb + 4) ?? 0)
                    var cur = tb + 8
                    let srcStart: Int
                    if (flags & 0x01) != 0 {
                        guard let rel = i32BE(frag, cur) else { return nil }
                        cur += 4
                        let base = baseOffset.flatMap { Int(exactly: $0) } ?? moof.pos
                        let absPos = base + Int(rel)
                        guard absPos >= 0 else { return nil }
                        srcStart = absPos
                    } else {
                        srcStart = runPos
                    }
                    if (flags & 0x04) != 0 { cur += 4 }
                    var totalBytes = 0
                    for _ in 0..<count {
                        let dur: UInt32
                        if (flags & 0x100) != 0 { dur = u32BE(frag, cur) ?? defDur; cur += 4 } else { dur = defDur }
                        let sz: UInt32
                        if (flags & 0x200) != 0 { sz = u32BE(frag, cur) ?? defSz; cur += 4 } else { sz = defSz }
                        if (flags & 0x400) != 0 { cur += 4 }
                        if (flags & 0x800) != 0 { cur += 4 }
                        sampleDurs.append(max(1, dur))
                        sampleSizes.append(sz)
                        totalBytes += Int(sz)
                    }
                    guard srcStart + totalBytes <= frag.count else { return nil }
                    mdatPayload.append(contentsOf: frag[srcStart..<(srcStart + totalBytes)])
                    runPos = srcStart + totalBytes
                }
            }
        }

        guard !sampleSizes.isEmpty, !mdatPayload.isEmpty else { return nil }
        let out = buildFlatM4A(
            stsd: stsd,
            timescale: timescale,
            sampleDurations: sampleDurs,
            sampleSizes: sampleSizes,
            mdatPayload: mdatPayload
        )
        let exactStart: Double
        if let t0 = firstTfdt {
            let tfdtSec = Double(t0) / Double(timescale)
            exactStart = abs(tfdtSec - playlistStartSec) <= 1.5 ? tfdtSec : playlistStartSec
        } else {
            exactStart = playlistStartSec
        }
        let ticks = sampleDurs.reduce(UInt64(0)) { $0 + UInt64($1) }
        let durFromTicks = Double(ticks) / Double(timescale)
        return ExtractedClip(
            data: out,
            mime: "audio/mp4",
            exactStartSec: exactStart,
            durationSec: durFromTicks > 1.0 ? durFromTicks : playlistDurationSec
        )
    }

    private static let adtsSampleRates: [UInt32] = [
        96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350
    ]

    private static func extractMpegTsAudio(
        segments: [Data],
        playlistStartSec: Double,
        playlistDurationSec: Double
    ) -> ExtractedClip? {
        var audioES: [UInt8] = []
        var streamType: UInt8?

        for segData in segments {
            let seg = Array(segData)
            guard seg.count >= 188 * 3 else { continue }
            var syncOff: Int?
            let maxScan = min(seg.count - 188 * 2, 8192)
            for off in 0..<maxScan {
                if seg[off] == 0x47 && seg[off + 188] == 0x47 && seg[off + 376] == 0x47 {
                    syncOff = off; break
                }
            }
            guard let start = syncOff else { continue }
            var pmtPid: UInt16?
            var audioPid: UInt16?

            var pos = start
            while pos + 188 <= seg.count {
                if seg[pos] == 0x47 {
                    let pusi = (seg[pos + 1] & 0x40) != 0
                    let pid = (UInt16(seg[pos + 1] & 0x1F) << 8) | UInt16(seg[pos + 2])
                    if let payload = tsPayload(seg, pos) {
                        if pid == 0x0000 && pusi && pmtPid == nil {
                            pmtPid = parsePatPmtPid(payload)
                        } else if pid == pmtPid && pusi && audioPid == nil,
                                  let (apid, st) = parsePmtAudioPid(payload) {
                            audioPid = apid; streamType = st; break
                        }
                    }
                }
                pos += 188
            }
            guard let apid = audioPid else { continue }

            pos = start
            while pos + 188 <= seg.count {
                if seg[pos] == 0x47 {
                    let pid = (UInt16(seg[pos + 1] & 0x1F) << 8) | UInt16(seg[pos + 2])
                    if pid == apid, let payload = tsPayload(seg, pos) {
                        let pusi = (seg[pos + 1] & 0x40) != 0
                        if pusi {
                            if payload.count >= 9 && payload[0] == 0 && payload[1] == 0 && payload[2] == 1 {
                                let hdrLen = Int(payload[8])
                                if 9 + hdrLen < payload.count {
                                    audioES.append(contentsOf: payload[(9 + hdrLen)...])
                                }
                            }
                        } else {
                            audioES.append(contentsOf: payload)
                        }
                    }
                }
                pos += 188
            }
        }

        guard audioES.count >= 128 else { return nil }
        if streamType == 0x03 || streamType == 0x04 {
            return ExtractedClip(data: Data(audioES), mime: "audio/mpeg", exactStartSec: playlistStartSec, durationSec: playlistDurationSec)
        }
        if streamType == 0x0F, let (m4a, dur) = muxAdtsToM4A(audioES) {
            return ExtractedClip(data: m4a, mime: "audio/mp4", exactStartSec: playlistStartSec, durationSec: dur > 1 ? dur : playlistDurationSec)
        }
        return nil
    }

    private static func tsPayload(_ seg: [UInt8], _ pos: Int) -> ArraySlice<UInt8>? {
        let afc = (seg[pos + 3] >> 4) & 0x03
        guard (afc & 0x01) != 0 else { return nil }
        var off = 4
        if (afc & 0x02) != 0 {
            off = 5 + Int(seg[pos + 4])
        }
        guard off < 188 else { return nil }
        return seg[(pos + off)..<(pos + 188)]
    }

    private static func parsePatPmtPid(_ payload: ArraySlice<UInt8>) -> UInt16? {
        let b = Array(payload)
        guard !b.isEmpty else { return nil }
        let ptr = Int(b[0])
        let s = 1 + ptr
        guard s + 12 <= b.count, b[s] == 0x00 else { return nil }
        let secLen = (Int(b[s + 1] & 0x0F) << 8) | Int(b[s + 2])
        let end = max(s, min(s + 3 + secLen, b.count) - 4)
        var cur = s + 8
        while cur + 4 <= end {
            let prog = u16BE(b, cur) ?? 0
            let pid = (u16BE(b, cur + 2) ?? 0) & 0x1FFF
            if prog != 0 { return pid }
            cur += 4
        }
        return nil
    }

    private static func parsePmtAudioPid(_ payload: ArraySlice<UInt8>) -> (UInt16, UInt8)? {
        let b = Array(payload)
        guard !b.isEmpty else { return nil }
        let ptr = Int(b[0])
        let s = 1 + ptr
        guard s + 16 <= b.count, b[s] == 0x02 else { return nil }
        let secLen = (Int(b[s + 1] & 0x0F) << 8) | Int(b[s + 2])
        let end = max(s, min(s + 3 + secLen, b.count) - 4)
        let infoLen = (Int(b[s + 10] & 0x0F) << 8) | Int(b[s + 11])
        var cur = s + 12 + infoLen
        while cur + 5 <= end {
            let st = b[cur]
            let epid = (u16BE(b, cur + 1) ?? 0) & 0x1FFF
            let esInfo = (Int(b[cur + 3] & 0x0F) << 8) | Int(b[cur + 4])
            if st == 0x0F || st == 0x03 || st == 0x04 { return (epid, st) }
            cur += 5 + esInfo
        }
        return nil
    }

    private static func muxAdtsToM4A(_ adts: [UInt8]) -> (Data, Double)? {
        var frames: [[UInt8]] = []
        var objType: UInt8 = 2
        var srIdx: UInt8 = 3
        var channels: UInt8 = 2
        var pos = 0

        while pos + 7 <= adts.count {
            if adts[pos] != 0xFF || (adts[pos + 1] & 0xF0) != 0xF0 { pos += 1; continue }
            let noCrc = (adts[pos + 1] & 0x01) != 0
            let hdrLen = noCrc ? 7 : 9
            let frameLen = (Int(adts[pos + 3] & 0x03) << 11) | (Int(adts[pos + 4]) << 3) | Int(adts[pos + 5] >> 5)
            guard frameLen > hdrLen, pos + frameLen <= adts.count else { pos += 1; continue }
            if frames.isEmpty {
                objType = ((adts[pos + 2] >> 6) & 0x03) + 1
                srIdx = (adts[pos + 2] >> 2) & 0x0F
                channels = ((adts[pos + 2] & 0x01) << 2) | ((adts[pos + 3] >> 6) & 0x03)
                if channels == 0 { channels = 2 }
            }
            frames.append(Array(adts[(pos + hdrLen)..<(pos + frameLen)]))
            pos += frameLen
        }
        guard !frames.isEmpty else { return nil }

        let sr = Int(srIdx) < adtsSampleRates.count ? adtsSampleRates[Int(srIdx)] : 48000
        let asc: UInt16 = (UInt16(objType) << 11) | (UInt16(srIdx) << 7) | (UInt16(channels) << 3)
        let esdsPayload: [UInt8] = [
            0, 0, 0, 0,
            0x03, 0x19, 0x00, 0x01, 0x00,
            0x04, 0x11, 0x40, 0x15, 0, 0, 0, 0, 0x01, 0xF4, 0, 0, 0x01, 0xF4, 0,
            0x05, 0x02, UInt8((asc >> 8) & 0xFF), UInt8(asc & 0xFF),
            0x06, 0x01, 0x02
        ]
        let esds = wrapBox(fourCC("esds"), esdsPayload)
        var mp4aB: [UInt8] = [0, 0, 0, 0, 0, 0]
        appendU16(&mp4aB, 1)
        mp4aB.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0])
        appendU16(&mp4aB, UInt16(channels))
        appendU16(&mp4aB, 16)
        mp4aB.append(contentsOf: [0, 0, 0, 0])
        appendU32(&mp4aB, sr << 16)
        mp4aB.append(contentsOf: esds)
        let mp4a = wrapBox(fourCC("mp4a"), mp4aB)
        let stsd = wrapBox(fourCC("stsd"), [0, 0, 0, 0, 0, 0, 0, 1] + mp4a)

        let durs = Array(repeating: UInt32(1024), count: frames.count)
        let sizes = frames.map { UInt32($0.count) }
        var mdatPayload: [UInt8] = []
        for f in frames { mdatPayload.append(contentsOf: f) }
        let m4a = buildFlatM4A(stsd: stsd, timescale: sr, sampleDurations: durs, sampleSizes: sizes, mdatPayload: mdatPayload)
        let durSec = Double(UInt64(frames.count) * 1024) / Double(sr)
        return (m4a, durSec)
    }
}
