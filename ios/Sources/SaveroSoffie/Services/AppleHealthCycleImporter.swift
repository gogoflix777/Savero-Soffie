import Compression
import Foundation

// MARK: - 100% Free Offline Importer for Apple Health (`export.zip` / `export.xml`) & Flo (`JSON` / `CSV`)
// Reads `HKCategoryTypeIdentifierMenstrualFlow` records directly from Apple Health exports without requiring
// the paid $99/year `com.apple.developer.healthkit` entitlement, plus Flo JSON/CSV exports!

enum AppleHealthCycleImporter {

    struct ImportOutcome: Sendable {
        let entries: [ExtractedFloCycleEntry]
        let note: String
    }

    /// Parses an imported `.zip` (Apple Health `export.zip`), `.xml` (`export.xml`), `.json` (Flo export),
    /// or `.csv`/`.txt` file on a background thread and clusters menstrual days into `ExtractedFloCycleEntry` cycles.
    nonisolated static func importFromFileURL(_ url: URL) async -> ImportOutcome {
        await Task.detached(priority: .userInitiated) {
            let needsStop = url.startAccessingSecurityScopedResource()
            defer { if needsStop { url.stopAccessingSecurityScopedResource() } }

            let ext = url.pathExtension.lowercased()
            guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]), !data.isEmpty else {
                return ImportOutcome(entries: [], note: "File tidak bisa dibaca.")
            }

            if ext == "zip" || (data.count >= 4 && data[0] == 0x50 && data[1] == 0x4B && data[2] == 0x03 && data[3] == 0x04) {
                if let xmlData = extractAppleHealthXMLFromZIP(data) {
                    return parseAppleHealthXML(xmlData)
                }
                return ImportOutcome(
                    entries: [],
                    note: "Tidak menemukan export.xml di dalam file .zip. Pastikan file berasal dari Apple Health -> Export All Health Data."
                )
            }

            if ext == "xml" || data.prefix(64).contains(UInt8(ascii: "<")) {
                let res = parseAppleHealthXML(data)
                if !res.entries.isEmpty { return res }
            }

            if ext == "json" || data.first == UInt8(ascii: "{") || data.first == UInt8(ascii: "[") {
                let res = parseFloJSON(data)
                if !res.entries.isEmpty { return res }
            }

            if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                let res = parseCSVOrPlainDates(text)
                if !res.entries.isEmpty { return res }
            }

            return ImportOutcome(
                entries: [],
                note: "Belum menemukan catatan tanggal haid di file ini. Coba export.zip dari Apple Health, file JSON/CSV Flo, atau screenshot kalender Flo."
            )
        }.value
    }

    // MARK: - 1. Apple Health `export.xml` Streaming Parser

    private nonisolated static func parseAppleHealthXML(_ data: Data) -> ImportOutcome {
        final class Delegate: NSObject, XMLParserDelegate {
            var flowDays: Set<String> = []
            var startMarkerDays: Set<String> = []

            func parser(
                _ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]
            ) {
                guard elementName == "Record",
                      attributeDict["type"] == "HKCategoryTypeIdentifierMenstrualFlow" else {
                    return
                }
                let val = (attributeDict["value"] ?? "").lowercased()
                if val.contains("none") { return }
                guard let rawStart = attributeDict["startDate"], rawStart.count >= 10 else { return }
                let ymd = String(rawStart.prefix(10))
                guard AppleHealthCycleImporter.isValidYMD(ymd) else { return }
                flowDays.insert(ymd)
            }
        }

        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        _ = parser.parse()

        let entries = clusterFlowDaysIntoCycles(Array(delegate.flowDays), sourceTag: "Apple Health")
        if entries.isEmpty {
            return ImportOutcome(entries: [], note: "Tidak ada catatan MenstrualFlow ditemukan di Apple Health XML ini.")
        }
        return ImportOutcome(
            entries: entries,
            note: "Berhasil membaca \(entries.count) siklus aktual dari Apple Health (\(delegate.flowDays.count) hari tercatat)."
        )
    }

    // MARK: - 2. Pure-Swift ZIP Extractor for `apple_health_export/export.xml` (Raw DEFLATE via Apple Compression)

    private nonisolated static func extractAppleHealthXMLFromZIP(_ zip: Data) -> Data? {
        let count = zip.count
        guard count >= 22 else { return nil }

        // Locate End of Central Directory (EOCD) signature 0x06054b50 scanning backwards (max 65KB comment)
        let searchMin = max(0, count - 65_557)
        var eocdPos = -1
        for i in stride(from: count - 22, through: searchMin, by: -1) {
            if zip[i] == 0x50 && zip[i + 1] == 0x4B && zip[i + 2] == 0x05 && zip[i + 3] == 0x06 {
                eocdPos = i
                break
            }
        }
        guard eocdPos >= 0 else { return nil }

        func u16(_ offset: Int) -> Int {
            Int(zip[offset]) | (Int(zip[offset + 1]) << 8)
        }
        func u32(_ offset: Int) -> Int {
            Int(zip[offset])
                | (Int(zip[offset + 1]) << 8)
                | (Int(zip[offset + 2]) << 16)
                | (Int(zip[offset + 3]) << 24)
        }

        let totalEntries = u16(eocdPos + 10)
        let cdOffset = u32(eocdPos + 16)
        guard cdOffset >= 0, cdOffset < count else { return nil }

        var cursor = cdOffset
        var candidate: (method: Int, compSize: Int, uncompSize: Int, localOffset: Int)?

        for _ in 0..<totalEntries {
            guard cursor + 46 <= count,
                  zip[cursor] == 0x50, zip[cursor + 1] == 0x4B, zip[cursor + 2] == 0x01, zip[cursor + 3] == 0x02 else {
                break
            }
            let method = u16(cursor + 10)
            let compSize = u32(cursor + 20)
            let uncompSize = u32(cursor + 24)
            let nameLen = u16(cursor + 28)
            let extraLen = u16(cursor + 30)
            let commentLen = u16(cursor + 32)
            let localOffset = u32(cursor + 42)
            guard cursor + 46 + nameLen <= count else { break }

            let nameData = zip.subdata(in: (cursor + 46)..<(cursor + 46 + nameLen))
            let name = (String(data: nameData, encoding: .utf8) ?? "").lowercased()
            cursor += 46 + nameLen + extraLen + commentLen

            if !name.contains("__macosx") && (name.hasSuffix("/export.xml") || name == "export.xml") {
                candidate = (method, compSize, uncompSize, localOffset)
                break
            }
        }

        guard let target = candidate,
              target.localOffset + 30 <= count,
              zip[target.localOffset] == 0x50, zip[target.localOffset + 1] == 0x4B,
              zip[target.localOffset + 2] == 0x03, zip[target.localOffset + 3] == 0x04 else {
            return nil
        }

        let lNameLen = u16(target.localOffset + 26)
        let lExtraLen = u16(target.localOffset + 28)
        let payloadStart = target.localOffset + 30 + lNameLen + lExtraLen
        let payloadEnd = payloadStart + target.compSize
        guard payloadStart >= 0, payloadEnd <= count, target.compSize > 0 else { return nil }

        // Method 0 = Stored (uncompressed)
        if target.method == 0 {
            return zip.subdata(in: payloadStart..<payloadEnd)
        }
        // Method 8 = Raw DEFLATE (decompress via Apple native libcompression COMPRESSION_ZLIB)
        if target.method == 8 {
            let expectedOut = max(target.uncompSize, target.compSize * 4)
            guard expectedOut > 0, expectedOut < 450_000_000 else { return nil }
            let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: expectedOut + 64)
            defer { dstBuffer.deallocate() }

            let decodedLen: Int = zip.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(
                    dstBuffer,
                    expectedOut + 64,
                    base.advanced(by: payloadStart),
                    target.compSize,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
            guard decodedLen > 0 else { return nil }
            return Data(bytes: dstBuffer, count: decodedLen)
        }
        return nil
    }

    // MARK: - 3. Flo Official JSON Export Parser

    private nonisolated static func parseFloJSON(_ data: Data) -> ImportOutcome {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            return ImportOutcome(entries: [], note: "File JSON tidak valid.")
        }

        var directEntries: [ExtractedFloCycleEntry] = []
        var looseFlowDays: Set<String> = []

        func walk(_ node: Any, parentKey: String) {
            if let dict = node as? [String: Any] {
                let startRaw = (dict["period_start_date"] as? String)
                    ?? (dict["periodStartDate"] as? String)
                    ?? (dict["start_date"] as? String)
                    ?? (dict["startDate"] as? String)
                let endRaw = (dict["period_end_date"] as? String)
                    ?? (dict["periodEndDate"] as? String)
                    ?? (dict["end_date"] as? String)
                    ?? (dict["endDate"] as? String)

                if let s = startRaw.map({ String($0.prefix(10)) }), isValidYMD(s) {
                    let lenExplicit = (dict["period_length"] as? Int) ?? (dict["periodLength"] as? Int)
                    let computedLen: Int = {
                        if let lenExplicit, (2...10).contains(lenExplicit) { return lenExplicit }
                        if let e = endRaw.map({ String($0.prefix(10)) }), isValidYMD(e) {
                            let d = daysBetween(s, e) + 1
                            if (2...12).contains(d) { return min(10, d) }
                        }
                        return 5
                    }()
                    let lowerParent = parentKey.lowercased()
                    if lowerParent.contains("cycle") || lowerParent.contains("period") || lowerParent.contains("menstr") || dict["period_length"] != nil || dict["periodLength"] != nil {
                        directEntries.append(ExtractedFloCycleEntry(startDate: s, periodLength: computedLen, notes: "Impor JSON Flo"))
                        return
                    }
                }

                if let dRaw = (dict["date"] as? String) ?? (dict["day"] as? String) {
                    let ymd = String(dRaw.prefix(10))
                    let joined = dict.keys.joined(separator: " ").lowercased() + " " + parentKey.lowercased()
                    if isValidYMD(ymd),
                       joined.contains("period") || joined.contains("menstr") || joined.contains("bleed") || joined.contains("flow") {
                        looseFlowDays.insert(ymd)
                    }
                }

                for (k, v) in dict { walk(v, parentKey: k) }
            } else if let arr = node as? [Any] {
                for item in arr { walk(item, parentKey: parentKey) }
            }
        }

        walk(root, parentKey: "")

        if !directEntries.isEmpty {
            var seen = Set<String>()
            let dedup = directEntries
                .filter { seen.insert($0.startDate).inserted }
                .sorted { $0.startDate > $1.startDate }
            return ImportOutcome(entries: dedup, note: "Berhasil membaca \(dedup.count) siklus dari file JSON Flo.")
        }

        let clustered = clusterFlowDaysIntoCycles(Array(looseFlowDays), sourceTag: "File JSON Flo")
        return ImportOutcome(
            entries: clustered,
            note: clustered.isEmpty ? "Tidak ada data haid di file JSON ini." : "Berhasil membaca \(clustered.count) siklus dari file JSON Flo."
        )
    }

    // MARK: - 4. CSV / Plain Text Date Export Parser

    private nonisolated static func parseCSVOrPlainDates(_ text: String) -> ImportOutcome {
        guard let ymdRx = try? NSRegularExpression(pattern: #"\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b"#) else {
            return ImportOutcome(entries: [], note: "Gagal memindai teks.")
        }
        var days: Set<String> = []
        var explicitEntries: [ExtractedFloCycleEntry] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let ns = line as NSString
            let matches = ymdRx.matches(in: line, range: NSRange(location: 0, length: ns.length))
            let foundDates: [String] = matches.compactMap { m in
                let y = ns.substring(with: m.range(at: 1))
                let mo = Int(ns.substring(with: m.range(at: 2))) ?? 0
                let dy = Int(ns.substring(with: m.range(at: 3))) ?? 0
                guard (1...12).contains(mo), (1...31).contains(dy) else { return nil }
                return String(format: "%@-%02d-%02d", y, mo, dy)
            }
            if foundDates.count >= 2 {
                let d1 = foundDates[0]
                let d2 = foundDates[1]
                let span = daysBetween(d1, d2) + 1
                if (2...12).contains(span) {
                    explicitEntries.append(ExtractedFloCycleEntry(startDate: d1, periodLength: min(10, span), notes: "Impor CSV"))
                    continue
                }
            }
            if let first = foundDates.first {
                let lo = line.lowercased()
                let looksMenstrual = lo.contains("period") || lo.contains("menstr") || lo.contains("haid") || lo.contains("flow") || lo.contains("bleed") || foundDates.count == 1
                if looksMenstrual {
                    days.insert(first)
                }
            }
        }

        if !explicitEntries.isEmpty {
            var seen = Set<String>()
            let dedup = explicitEntries
                .filter { seen.insert($0.startDate).inserted }
                .sorted { $0.startDate > $1.startDate }
            return ImportOutcome(entries: dedup, note: "Berhasil membaca \(dedup.count) siklus dari file CSV.")
        }

        let clustered = clusterFlowDaysIntoCycles(Array(days), sourceTag: "File CSV")
        return ImportOutcome(
            entries: clustered,
            note: clustered.isEmpty ? "Tidak ada tanggal haid terdeteksi di CSV." : "Berhasil membaca \(clustered.count) siklus dari file CSV."
        )
    }

    // MARK: - Menstrual Flow Day Clustering (Clinical FIGO Episode Grouping)

    private nonisolated static func clusterFlowDaysIntoCycles(_ rawDays: [String], sourceTag: String) -> [ExtractedFloCycleEntry] {
        let sorted = Array(Set(rawDays.filter { isValidYMD($0) })).sorted()
        guard !sorted.isEmpty else { return [] }

        var episodes: [(start: String, end: String)] = []
        var curStart = sorted[0]
        var curEnd = sorted[0]

        for day in sorted.dropFirst() {
            let gap = daysBetween(curEnd, day)
            if gap <= 2 {
                curEnd = day
            } else {
                episodes.append((curStart, curEnd))
                curStart = day
                curEnd = day
            }
        }
        episodes.append((curStart, curEnd))

        return episodes
            .sorted { $0.start > $1.start }
            .prefix(36)
            .map { ep in
                let span = daysBetween(ep.start, ep.end) + 1
                // If user only logged single start-of-period markers, default to clinical 5-day bleed length
                let length = span <= 1 ? 5 : max(2, min(10, span))
                return ExtractedFloCycleEntry(
                    startDate: ep.start,
                    periodLength: length,
                    notes: "Impor \(sourceTag)"
                )
            }
    }

    private nonisolated static func isValidYMD(_ s: String) -> Bool {
        guard s.count == 10 else { return false }
        let parts = s.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (2015...2035).contains(y), (1...12).contains(m), (1...31).contains(d) else {
            return false
        }
        return true
    }

    private nonisolated static func daysBetween(_ a: String, _ b: String) -> Int {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        guard let da = df.date(from: a), let db = df.date(from: b) else { return 999 }
        return Int(round(db.timeIntervalSince(da) / 86_400.0))
    }
}
