import Compression
import CoreImage
import Foundation
import ImageIO
import UIKit
import Vision

// MARK: - WhatsApp Sticker Pack (.wastickers / .zip / .webp / .gif / .png) & Native iOS Vision Photo Cutout Engine

struct PreparedStickerAsset: Sendable {
    let data: Data
    let mimeType: String
    let fileExtension: String
    let title: String
    let packName: String
    let isAnimated: Bool
}

enum StickerImportEngine {
    /// Extracts 1 or many stickers from `.wastickers`, `.zip`, `.webp`, `.gif`, `.png`, or `.jpg` file URLs.
    static func extractStickers(from fileURL: URL) async throws -> [PreparedStickerAsset] {
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }

        let rawData = try Data(contentsOf: fileURL)
        let ext = fileURL.pathExtension.lowercased()
        let baseName = fileURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let packName = baseName.isEmpty ? "Stiker Impor" : String(baseName.prefix(32))

        if ext == "wastickers" || ext == "zip" || isZipSignature(rawData) {
            let entries = extractZipEntries(from: rawData)
            var out: [PreparedStickerAsset] = []
            for entry in entries {
                let nameLower = entry.name.lowercased()
                if nameLower.contains("__macosx") || nameLower.hasSuffix("/") { continue }
                let leaf = (entry.name as NSString).lastPathComponent.lowercased()
                if leaf.contains("tray") || leaf.hasPrefix(".") { continue }
                if let prepared = prepareSingleImage(
                    data: entry.data,
                    hintExt: (leaf as NSString).pathExtension,
                    title: ((leaf as NSString).deletingPathExtension).isEmpty ? "Stiker" : String((leaf as NSString).deletingPathExtension.prefix(24)),
                    packName: packName
                ) {
                    out.append(prepared)
                    if out.count >= 24 { break }
                }
            }
            return out
        }

        if let single = prepareSingleImage(data: rawData, hintExt: ext, title: packName, packName: "Stiker Kita") {
            return [single]
        }
        return []
    }

    /// Native iOS 17+ Apple Vision 1-Tap Subject Lift (100% On-Device Transparent 512x512 Sticker Cutout!)
    static func makeCutoutSticker(from image: UIImage, title: String = "Stiker Foto") async -> PreparedStickerAsset? {
        await Task.detached(priority: .userInitiated) {
            let normalized = normalizeOrientationAndResize(image, maxSide: 512)
            let cutout = liftForegroundSubject(from: normalized) ?? normalized
            let square = centerInSquareCanvas(cutout, side: 512)
            guard let png = square.pngData(), png.count <= 1_900_000 else { return nil }
            return PreparedStickerAsset(
                data: png,
                mimeType: "image/png",
                fileExtension: "png",
                title: title,
                packName: "Stiker Foto",
                isAnimated: false
            )
        }.value
    }

    // MARK: - Single Sticker Validator & Normalizer

    private static func prepareSingleImage(data: Data, hintExt: String, title: String, packName: String) -> PreparedStickerAsset? {
        guard !data.isEmpty, data.count <= 1_950_000 else { return nil }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let frameCount = CGImageSourceGetCount(src)
        guard frameCount > 0 else { return nil }

        let isGif = data.starts(with: [0x47, 0x49, 0x46, 0x38]) || hintExt == "gif"
        let isWebp = (data.count > 12 && data[0...3] == Data([0x52, 0x49, 0x46, 0x46]) && data[8...11] == Data([0x57, 0x45, 0x42, 0x50])) || hintExt == "webp"
        let isPng = data.starts(with: [0x89, 0x50, 0x4E, 0x47]) || hintExt == "png"

        if isGif {
            return PreparedStickerAsset(
                data: data,
                mimeType: "image/gif",
                fileExtension: "gif",
                title: title,
                packName: packName,
                isAnimated: frameCount > 1
            )
        }

        if isWebp {
            return PreparedStickerAsset(
                data: data,
                mimeType: "image/webp",
                fileExtension: "webp",
                title: title,
                packName: packName,
                isAnimated: frameCount > 1
            )
        }

        if isPng {
            if let img = UIImage(data: data) {
                let resized = normalizeOrientationAndResize(img, maxSide: 512)
                let finalPng = resized.pngData() ?? data
                return PreparedStickerAsset(
                    data: finalPng,
                    mimeType: "image/png",
                    fileExtension: "png",
                    title: title,
                    packName: packName,
                    isAnimated: false
                )
            }
        }

        // Convert JPEG / HEIC to clean transparent-capable 512px PNG
        if let img = UIImage(data: data) {
            let resized = normalizeOrientationAndResize(img, maxSide: 512)
            if let png = resized.pngData(), png.count <= 1_900_000 {
                return PreparedStickerAsset(
                    data: png,
                    mimeType: "image/png",
                    fileExtension: "png",
                    title: title,
                    packName: packName,
                    isAnimated: false
                )
            }
        }
        return nil
    }

    // MARK: - Vision Foreground Subject Cutout (iOS 17+)

    private static func liftForegroundSubject(from image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
                return nil
            }
            let maskedBuffer = try observation.generateMaskedImage(
                ofInstances: observation.allInstances,
                from: handler,
                croppedToInstancesExtent: true
            )
            let ciImage = CIImage(cvPixelBuffer: maskedBuffer)
            let ciContext = CIContext(options: [.useSoftwareRenderer: false])
            guard let outCG = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
            return UIImage(cgImage: outCG)
        } catch {
            return nil
        }
    }

    private static func normalizeOrientationAndResize(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let sz = image.size
        guard sz.width > 0, sz.height > 0 else { return image }
        let scale = min(1.0, maxSide / max(sz.width, sz.height))
        let target = CGSize(width: max(1, round(sz.width * scale)), height: max(1, round(sz.height * scale)))
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = false
        return UIGraphicsImageRenderer(size: target, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private static func centerInSquareCanvas(_ image: UIImage, side: CGFloat) -> UIImage {
        let padding: CGFloat = 16
        let avail = side - padding * 2
        let sz = image.size
        guard sz.width > 0, sz.height > 0 else { return image }
        let ratio = min(avail / sz.width, avail / sz.height)
        let drawW = sz.width * ratio
        let drawH = sz.height * ratio
        let rect = CGRect(x: (side - drawW) / 2, y: (side - drawH) / 2, width: drawW, height: drawH)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            image.draw(in: rect)
        }
    }

    // MARK: - Minimal Pure-Swift ZIP / .wastickers Extractor (Supports Stored & Raw Deflate via Compression)

    private struct ZipEntry {
        let name: String
        let data: Data
    }

    private static func isZipSignature(_ data: Data) -> Bool {
        data.count >= 4 && data[0] == 0x50 && data[1] == 0x4B && data[2] == 0x03 && data[3] == 0x04
    }

    private static func readUInt16LE(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], _ offset: Int) -> Int {
        Int(bytes[offset])
            | (Int(bytes[offset + 1]) << 8)
            | (Int(bytes[offset + 2]) << 16)
            | (Int(bytes[offset + 3]) << 24)
    }

    private static func extractZipEntries(from archive: Data) -> [ZipEntry] {
        let bytes = [UInt8](archive)
        let count = bytes.count
        guard count >= 22 else { return [] }

        // Locate End of Central Directory (EOCD: 0x06054b50)
        var eocdOffset = -1
        let minSearch = max(0, count - 65557)
        var p = count - 22
        while p >= minSearch {
            if bytes[p] == 0x50 && bytes[p + 1] == 0x4B && bytes[p + 2] == 0x05 && bytes[p + 3] == 0x06 {
                eocdOffset = p
                break
            }
            p -= 1
        }
        guard eocdOffset >= 0 else { return [] }

        let totalEntries = readUInt16LE(bytes, eocdOffset + 10)
        let cdOffset = readUInt32LE(bytes, eocdOffset + 16)
        guard cdOffset >= 0 && cdOffset < count else { return [] }

        var results: [ZipEntry] = []
        var cursor = cdOffset

        for _ in 0..<min(totalEntries, 80) {
            guard cursor + 46 <= count,
                  bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4B,
                  bytes[cursor + 2] == 0x01, bytes[cursor + 3] == 0x02 else { break }

            let method = readUInt16LE(bytes, cursor + 10)
            let compSize = readUInt32LE(bytes, cursor + 20)
            let uncompSize = readUInt32LE(bytes, cursor + 24)
            let nameLen = readUInt16LE(bytes, cursor + 28)
            let extraLen = readUInt16LE(bytes, cursor + 30)
            let commentLen = readUInt16LE(bytes, cursor + 32)
            let localOffset = readUInt32LE(bytes, cursor + 42)

            guard cursor + 46 + nameLen <= count else { break }
            let name = String(bytes: bytes[(cursor + 46)..<(cursor + 46 + nameLen)], encoding: .utf8) ?? ""
            cursor += 46 + nameLen + extraLen + commentLen

            guard compSize > 0, uncompSize > 0, uncompSize <= 2_500_000,
                  localOffset >= 0, localOffset + 30 <= count else { continue }
            guard bytes[localOffset] == 0x50, bytes[localOffset + 1] == 0x4B,
                  bytes[localOffset + 2] == 0x03, bytes[localOffset + 3] == 0x04 else { continue }

            let lNameLen = readUInt16LE(bytes, localOffset + 26)
            let lExtraLen = readUInt16LE(bytes, localOffset + 28)
            let dataStart = localOffset + 30 + lNameLen + lExtraLen
            let dataEnd = dataStart + compSize
            guard dataEnd <= count else { continue }

            if method == 0 {
                results.append(ZipEntry(name: name, data: Data(bytes[dataStart..<dataEnd])))
            } else if method == 8 {
                let dstCapacity = uncompSize + 64
                var dst = [UInt8](repeating: 0, count: dstCapacity)
                let decodedCount = bytes[dataStart..<dataEnd].withUnsafeBufferPointer { srcBuf -> Int in
                    guard let srcPtr = srcBuf.baseAddress else { return 0 }
                    return compression_decode_buffer(&dst, dstCapacity, srcPtr, srcBuf.count, nil, COMPRESSION_ZLIB)
                }
                if decodedCount > 0 {
                    results.append(ZipEntry(name: name, data: Data(dst.prefix(decodedCount))))
                }
            }
        }
        return results
    }
}
