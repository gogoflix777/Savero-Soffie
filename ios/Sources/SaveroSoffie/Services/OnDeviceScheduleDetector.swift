import Foundation
import UIKit
import Vision

// MARK: - Zero-Token On-Device Apple Vision Schedule vs Ordinary Photo Detector (~100ms, 0 Bytes Uploaded)

struct OnDeviceScheduleScanResult: Sendable {
    let isLikelySchedule: Bool
    let score: Int
    let suggestedOwner: String? // "Soffie" | "Savero" | nil
    let suggestedKind: String   // "Shift Dinas / Stase" | "Jadwal Kuliah" | "Agenda"
    let matchedHints: [String]
}

enum OnDeviceScheduleDetector {
    /// Runs Apple Vision OCR strictly on-device (0 API tokens, 0 bytes uploaded) to distinguish
    /// timetable/shift/schedule photos from ordinary selfies, food, memes, or scenery photos.
    static func scan(jpegData: Data) async -> OnDeviceScheduleScanResult {
        await Task.detached(priority: .utility) {
            guard let img = UIImage(data: jpegData), let cgImage = img.cgImage else {
                return OnDeviceScheduleScanResult(isLikelySchedule: false, score: 0, suggestedOwner: nil, suggestedKind: "Jadwal", matchedHints: [])
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.015

            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: cgOrientation(from: img.imageOrientation), options: [:])
            do {
                try handler.perform([request])
            } catch {
                return OnDeviceScheduleScanResult(isLikelySchedule: false, score: 0, suggestedOwner: nil, suggestedKind: "Jadwal", matchedHints: [])
            }

            let observations = request.results ?? []
            let lines = observations.compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            guard lines.count >= 3 else {
                return OnDeviceScheduleScanResult(isLikelySchedule: false, score: 0, suggestedOwner: nil, suggestedKind: "Jadwal", matchedHints: [])
            }

            let joined = lines.joined(separator: " \n ").lowercased()
            var score = 0
            var hints: [String] = []

            let strongKeywords: [(String, Int)] = [
                ("jadwal", 3), ("shift", 3), ("stase", 4), ("dinas", 3),
                ("praktik", 3), ("klinik", 2), ("profesi", 2), ("ners", 3),
                ("maternitas", 3), ("keperawatan", 3), ("roster", 3), ("piket", 3),
                ("kuliah", 3), ("matkul", 3), ("mata kuliah", 3), ("semester", 2),
                ("schedule", 3), ("timetable", 3), ("penugasan", 2), ("ruang", 1),
                ("lepas jaga", 3), ("jaga malam", 3)
            ]
            for (kw, pts) in strongKeywords {
                if joined.contains(kw) {
                    score += pts
                    hints.append(kw)
                }
            }

            let dayMonthWords = [
                "senin", "selasa", "rabu", "kamis", "jumat", "sabtu", "minggu",
                "januari", "februari", "maret", "april", "mei", "juni",
                "juli", "agustus", "september", "oktober", "november", "desember",
                "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"
            ]
            let dayMonthHits = dayMonthWords.filter { joined.contains($0) }.count
            score += min(4, dayMonthHits)

            // Detect time patterns like 07:00, 14.00, 07:30-14:00
            if let timeRegex = try? NSRegularExpression(pattern: #"\b([01]?\d|2[0-3])[:\.][0-5]\d\b"#) {
                let timeMatches = timeRegex.numberOfMatches(in: joined, range: NSRange(joined.startIndex..., in: joined))
                if timeMatches >= 2 {
                    score += min(4, timeMatches)
                    hints.append("jam")
                }
            }

            // Detect dense shift code tokens (P, S, M, L, LJ, LM, OFF) common in nursing/hospital rosters
            let tokens = joined
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            let shiftCodeCount = tokens.filter { ["p", "s", "m", "l", "lj", "lm", "off", "pagi", "siang", "malam", "libur"].contains($0) }.count
            if shiftCodeCount >= 6 && lines.count >= 6 {
                score += 4
                hints.append("kode-shift")
            }

            // Detect sequence of day numbers (e.g., 14 15 16 17 18 19)
            let dayNums = Set(tokens.compactMap { Int($0) }.filter { (1...31).contains($0) })
            if dayNums.count >= 5 {
                score += 2
                hints.append("tanggal")
            }

            // Detect owner & schedule kind
            let mentionsSoffie = joined.contains("soffie") || joined.contains("sofi") || joined.contains("stase") || joined.contains("ners") || joined.contains("keperawatan") || joined.contains("maternitas") || joined.contains("dinas")
            let mentionsSavero = joined.contains("savero") || joined.contains("hukum") || joined.contains("unnes")
            let suggestedOwner: String? = mentionsSoffie ? "Soffie" : (mentionsSavero ? "Savero" : nil)

            let suggestedKind: String
            if joined.contains("shift") || joined.contains("stase") || joined.contains("dinas") || joined.contains("praktik") || shiftCodeCount >= 6 {
                suggestedKind = "Shift Dinas / Stase"
            } else if joined.contains("kuliah") || joined.contains("matkul") || joined.contains("semester") {
                suggestedKind = "Jadwal Kuliah"
            } else {
                suggestedKind = "Jadwal"
            }

            let isLikely = score >= 5 && lines.count >= 4
            return OnDeviceScheduleScanResult(
                isLikelySchedule: isLikely,
                score: score,
                suggestedOwner: suggestedOwner,
                suggestedKind: suggestedKind,
                matchedHints: hints
            )
        }.value
    }

    private static func cgOrientation(from ui: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch ui {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
