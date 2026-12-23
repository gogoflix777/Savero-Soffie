import CryptoKit
import Foundation
import ImageIO
import SwiftUI
import UIKit

// MARK: - Phase 5: Ultra-Fast ImageIO Downsampling + Micro-Thumb Tier + Prefetch Image Cache
// Token-agnostic signed-URL keys, Apple WWDC CGImageSourceCreateThumbnailAtIndex downsampling,
// off-main-thread preparingForDisplay(), local 320px micro-thumb disk tier, and bounded parallel decode.

final class RemoteImageCache: @unchecked Sendable {
    static let shared = RemoteImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private let diskDirectory: URL
    private let decodeQueue = DispatchQueue(
        label: "com.saverosoffie.imagecache.decode",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let writeQueue = DispatchQueue(
        label: "com.saverosoffie.imagecache.write",
        qos: .utility
    )

    private init() {
        memory.countLimit = 450
        memory.totalCostLimit = 96 * 1024 * 1024 // 96 MB RAM cache (holds ~400+ downsampled posters/thumbnails)

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        diskDirectory = caches.appendingPathComponent("SaveroSoffieImgCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)

        writeQueue.async { [diskDirectory] in
            Self.trimDiskCacheIfNeeded(directory: diskDirectory, maxBytes: 220 * 1024 * 1024)
        }
    }

    /// Rewrites oversized TMDB poster/backdrop URLs (`w500`, `w780`, `original`) to the exact optimal CDN tier
    /// matching `maxPixelSize` (`w185` ~12KB, `w342` ~28KB, `w500` ~70KB, `w780`) for 3x–6x faster mobile loading.
    nonisolated static func optimizedURL(for url: URL, maxPixelSize: CGFloat?) -> URL {
        guard let host = url.host?.lowercased(), host == "image.tmdb.org" else { return url }
        let path = url.path
        guard path.hasPrefix("/t/p/") else { return url }
        let rest = path.dropFirst("/t/p/".count)
        guard let slashIdx = rest.firstIndex(of: "/") else { return url }
        let currentSize = String(rest[..<slashIdx])
        let filePart = String(rest[slashIdx...]) // starts with "/"
        guard !filePart.isEmpty else { return url }

        let targetSize: String
        if let px = maxPixelSize, px > 0 {
            if px <= 220 { targetSize = "w185" }
            else if px <= 420 { targetSize = "w342" }
            else if px <= 680 { targetSize = "w500" }
            else { targetSize = "w780" }
        } else {
            targetSize = (currentSize == "original") ? "w780" : currentSize
        }

        // Only downsize (never upscale a w185/w342 request into a heavier tier unintentionally)
        let rank: [String: Int] = ["w92": 1, "w154": 2, "w185": 3, "w300": 4, "w342": 5, "w500": 6, "w780": 7, "w1280": 8, "original": 9]
        if let curR = rank[currentSize], let tgtR = rank[targetSize], curR <= tgtR {
            return url
        }
        return URL(string: "https://image.tmdb.org/t/p/\(targetSize)\(filePart)") ?? url
    }

    /// Extracts canonical TMDB file path (e.g. `/abc123.jpg`) independent of CDN size tier so posters
    /// cached in rows (`w342`) appear in 0ms inside Hero/Detail modals (`w780`) while upgrading smoothly.
    nonisolated static func tmdbPreviewMemoryKey(for url: URL) -> NSString? {
        guard let host = url.host?.lowercased(), host == "image.tmdb.org" else { return nil }
        let path = url.path
        guard path.hasPrefix("/t/p/") else { return nil }
        let rest = path.dropFirst("/t/p/".count)
        guard let slashIdx = rest.firstIndex(of: "/") else { return nil }
        let filePart = String(rest[slashIdx...])
        guard filePart.count > 4 else { return nil }
        return "tmdb_any_\(filePart)" as NSString
    }

    /// Strips rotating Supabase `?token=...` query parameters from storage URLs so signed URLs reuse cached bytes!
    nonisolated static func stableCacheKey(for url: URL) -> String {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        let pathLower = comps.path.lowercased()
        if pathLower.contains("/storage/v1/object/sign/") || pathLower.contains("/storage/v1/object/public/") {
            comps.query = nil
            comps.fragment = nil
        }
        let normalized = comps.string ?? url.absoluteString
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Quantizes requested pixel sizes into clean RAM cache buckets so grids and cards share decoded bitmaps.
    nonisolated static func pixelBucket(for maxPixelSize: CGFloat?) -> Int {
        guard let px = maxPixelSize, px > 0 else { return 0 }
        if px <= 200 { return 180 }
        if px <= 420 { return 360 }
        if px <= 680 { return 600 }
        if px <= 1300 { return 1200 }
        return 0
    }

    private nonisolated static func memoryKey(cacheKey: String, bucket: Int) -> NSString {
        "\(cacheKey)_\(bucket)" as NSString
    }

    private func fullFileURL(for key: String) -> URL {
        diskDirectory.appendingPathComponent(key).appendingPathExtension("img")
    }

    private func microThumbFileURL(for key: String) -> URL {
        diskDirectory.appendingPathComponent("\(key)_t320").appendingPathExtension("jpg")
    }

    // MARK: - Synchronous Memory Lookup (Zero-Flicker Scroll)

    func memoryImage(for url: URL, maxPixelSize: CGFloat? = nil) -> UIImage? {
        let resolvedURL = Self.optimizedURL(for: url, maxPixelSize: maxPixelSize)
        let key = Self.stableCacheKey(for: resolvedURL)
        let bucket = Self.pixelBucket(for: maxPixelSize)
        if let exact = memory.object(forKey: Self.memoryKey(cacheKey: key, bucket: bucket)) {
            return exact
        }
        // If asking for a thumbnail and full-res (or larger bucket) is already in RAM, reuse instantly
        if bucket > 0 {
            for candidate in [360, 600, 1200, 0] where candidate >= bucket || candidate == 0 {
                if let larger = memory.object(forKey: Self.memoryKey(cacheKey: key, bucket: candidate)) {
                    return larger
                }
            }
        }
        return nil
    }

    /// Returns the best already-decoded RAM image across `thumbURL` and `url` (including progressive & cross-size TMDB preview).
    func bestAvailableMemoryImage(url: URL?, thumbURL: URL?, maxPixelSize: CGFloat?) -> (image: UIImage, isFinal: Bool)? {
        let bucket = Self.pixelBucket(for: maxPixelSize)
        if bucket > 0 && bucket <= 420, let thumbURL {
            if let hit = memoryImage(for: thumbURL, maxPixelSize: maxPixelSize) {
                return (hit, true)
            }
        }
        if let url, let hit = memoryImage(for: url, maxPixelSize: maxPixelSize) {
            return (hit, true)
        }
        // Progressive fallback: if requesting full-res or medium, show cached thumbnail immediately while full-res loads
        if let thumbURL {
            if let preview = memoryImage(for: thumbURL, maxPixelSize: 360) ?? memoryImage(for: thumbURL, maxPixelSize: 180) {
                return (preview, false)
            }
        }
        if let url {
            if let preview = memoryImage(for: url, maxPixelSize: 360) ?? memoryImage(for: url, maxPixelSize: 180) {
                return (preview, false)
            }
            if let tmdbAnyKey = Self.tmdbPreviewMemoryKey(for: url),
               let tmdbHit = memory.object(forKey: tmdbAnyKey) {
                let isSameOrSmallerRequest = (bucket > 0 && bucket <= 360)
                return (tmdbHit, isSameOrSmallerRequest)
            }
        }
        return nil
    }

    // MARK: - Store & Dual-Tier Disk Persistence

    func store(_ image: UIImage, data: Data?, for url: URL, maxPixelSize: CGFloat? = nil) {
        let key = Self.stableCacheKey(for: url)
        let bucket = Self.pixelBucket(for: maxPixelSize)
        storeInMemory(image, cacheKey: key, bucket: bucket)

        if let data {
            let fullFile = fullFileURL(for: key)
            let thumbFile = microThumbFileURL(for: key)
            writeQueue.async {
                try? data.write(to: fullFile, options: [.atomic])
                // Generate local 320px micro-thumb (~12-16 KB) for instant future cold loads of legacy full-res photos
                if data.count > 45_000, !FileManager.default.fileExists(atPath: thumbFile.path) {
                    if let micro = MediaCompressionEngine.makeLocalMicroThumbJPEG(from: data, maxPixel: 320, quality: 0.72) {
                        try? micro.write(to: thumbFile, options: [.atomic])
                    }
                }
            }
        }
    }

    /// Warms cache directly from raw JPEG bytes right after uploading a new photo (both full + optional micro-thumb).
    func warmCache(fullData: Data, fullURL: URL?, thumbData: Data? = nil, thumbURL: URL? = nil) {
        writeQueue.async { [weak self] in
            guard let self else { return }
            if let fullURL {
                let key = Self.stableCacheKey(for: fullURL)
                let fullFile = self.fullFileURL(for: key)
                try? fullData.write(to: fullFile, options: [.atomic])
                if let thumbData {
                    try? thumbData.write(to: self.microThumbFileURL(for: key), options: [.atomic])
                }
                if let preview = Self.downsample(data: thumbData ?? fullData, maxPixelSize: 360) {
                    self.storeInMemory(preview, cacheKey: key, bucket: 360)
                }
            }
            if let thumbURL, let thumbData {
                let tKey = Self.stableCacheKey(for: thumbURL)
                try? thumbData.write(to: self.fullFileURL(for: tKey), options: [.atomic])
                if let img = Self.downsample(data: thumbData, maxPixelSize: 360) {
                    self.storeInMemory(img, cacheKey: tKey, bucket: 360)
                }
                if let small = Self.downsample(data: thumbData, maxPixelSize: 180) {
                    self.storeInMemory(small, cacheKey: tKey, bucket: 180)
                }
            }
        }
    }

    private func storeInMemory(_ image: UIImage, cacheKey: String, bucket: Int, sourceURL: URL? = nil) {
        let pxW = image.size.width * image.scale
        let pxH = image.size.height * image.scale
        let cost = max(1024, Int(pxW * pxH * 4))
        memory.setObject(image, forKey: Self.memoryKey(cacheKey: cacheKey, bucket: bucket), cost: cost)
        if let sourceURL, let tmdbAnyKey = Self.tmdbPreviewMemoryKey(for: sourceURL) {
            if let existing = memory.object(forKey: tmdbAnyKey) {
                // Keep the sharper variant in the shared TMDB alias slot
                let oldArea = existing.size.width * existing.scale * existing.size.height * existing.scale
                if pxW * pxH >= oldArea {
                    memory.setObject(image, forKey: tmdbAnyKey, cost: cost)
                }
            } else {
                memory.setObject(image, forKey: tmdbAnyKey, cost: cost)
            }
        }
    }

    // MARK: - Apple WWDC ImageIO Downsampling + Off-Main-Thread Pre-Decode

    nonisolated static func downsample(data: Data, maxPixelSize: CGFloat?) -> UIImage? {
        let bucket = pixelBucket(for: maxPixelSize)
        if bucket > 0 {
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let src = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
                guard let fallback = UIImage(data: data) else { return nil }
                return fallback.preparingForDisplay() ?? fallback
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: CGFloat(bucket),
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions as CFDictionary) else {
                guard let fallback = UIImage(data: data) else { return nil }
                return fallback.preparingForDisplay() ?? fallback
            }
            let img = UIImage(cgImage: cg)
            return img.preparingForDisplay() ?? img
        } else {
            guard let img = UIImage(data: data) else { return nil }
            return img.preparingForDisplay() ?? img
        }
    }

    // MARK: - Async Load (RAM -> Local Micro-Thumb -> Disk Full -> Instant Parallel Network)

    func loadImage(for url: URL, maxPixelSize: CGFloat? = nil) async -> UIImage? {
        let fetchURL = Self.optimizedURL(for: url, maxPixelSize: maxPixelSize)
        let key = Self.stableCacheKey(for: fetchURL)
        let bucket = Self.pixelBucket(for: maxPixelSize)

        if let hit = memoryImage(for: fetchURL, maxPixelSize: maxPixelSize) {
            return hit
        }

        let fullFile = fullFileURL(for: key)
        let microFile = microThumbFileURL(for: key)

        // Fast-path file existence check BEFORE acquiring ImageDecodeLimiter so cache misses
        // launch parallel HTTP/2 network fetches immediately on millisecond 1 without queuing!
        let fm = FileManager.default
        let hasMicro = (bucket > 0 && bucket <= 360) && fm.fileExists(atPath: microFile.path)
        let hasFull = fm.fileExists(atPath: fullFile.path)

        if hasMicro || hasFull {
            let diskHit: UIImage? = await ImageDecodeLimiter.shared.run { [decodeQueue, writeQueue] in
                await withCheckedContinuation { cont in
                    decodeQueue.async {
                        // Fast tier: read tiny ~14 KB micro-thumb directly when requesting <= 360px!
                        if hasMicro,
                           let microData = try? Data(contentsOf: microFile),
                           let img = Self.downsample(data: microData, maxPixelSize: CGFloat(bucket)) {
                            writeQueue.async {
                                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: microFile.path)
                            }
                            cont.resume(returning: img)
                            return
                        }

                        // Standard disk tier: read cached original and ImageIO-downsample directly to target bucket
                        if hasFull,
                           let fullData = try? Data(contentsOf: fullFile),
                           let img = Self.downsample(data: fullData, maxPixelSize: maxPixelSize) {
                            writeQueue.async {
                                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fullFile.path)
                                if bucket > 0 && bucket <= 360 && fullData.count > 45_000 && !FileManager.default.fileExists(atPath: microFile.path) {
                                    if let micro = MediaCompressionEngine.makeLocalMicroThumbJPEG(from: fullData, maxPixel: 320, quality: 0.72) {
                                        try? micro.write(to: microFile, options: [.atomic])
                                    }
                                }
                            }
                            cont.resume(returning: img)
                            return
                        }

                        cont.resume(returning: nil)
                    }
                }
            }

            if let diskHit {
                storeInMemory(diskHit, cacheKey: key, bucket: bucket, sourceURL: fetchURL)
                return diskHit
            }
        }

        // Network fetch (deduplicated high-concurrency HTTP/2 download -> ImageIO downsample to requested bucket)
        guard let rawData = await ImageFetchCoordinator.shared.fetchData(url: fetchURL, cacheKey: key) else {
            return nil
        }

        // Persist raw bytes + generate micro-thumb asynchronously on writeQueue
        writeQueue.async {
            try? rawData.write(to: fullFile, options: [.atomic])
            if rawData.count > 45_000 && !FileManager.default.fileExists(atPath: microFile.path) {
                if let micro = MediaCompressionEngine.makeLocalMicroThumbJPEG(from: rawData, maxPixel: 320, quality: 0.72) {
                    try? micro.write(to: microFile, options: [.atomic])
                }
            }
        }

        let decoded: UIImage? = await ImageDecodeLimiter.shared.run { [decodeQueue] in
            await withCheckedContinuation { cont in
                decodeQueue.async {
                    cont.resume(returning: Self.downsample(data: rawData, maxPixelSize: maxPixelSize))
                }
            }
        }

        if let decoded {
            storeInMemory(decoded, cacheKey: key, bucket: bucket, sourceURL: fetchURL)
        }
        return decoded
    }

    /// Silently warms up the newest posters/thumbnails in the background (max 8 concurrent HTTP/2) so Cinema & Album open instantaneously.
    func prefetchThumbnails(urls: [URL], maxPixelSize: CGFloat = 360, limit: Int = 40) {
        let candidates = Array(urls.prefix(limit))
        guard !candidates.isEmpty else { return }

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            var seen = Set<String>()
            var uniqueURLs: [URL] = []
            for raw in candidates {
                let opt = Self.optimizedURL(for: raw, maxPixelSize: maxPixelSize)
                let k = Self.stableCacheKey(for: opt)
                if seen.insert(k).inserted {
                    uniqueURLs.append(opt)
                }
            }
            let pending = uniqueURLs.filter { url in
                self.memoryImage(for: url, maxPixelSize: maxPixelSize) == nil
            }

            await withTaskGroup(of: Void.self) { group in
                let maxConcurrent = 8
                var idx = 0
                while idx < min(maxConcurrent, pending.count) {
                    let target = pending[idx]
                    idx += 1
                    group.addTask(priority: .utility) {
                        _ = await self.loadImage(for: target, maxPixelSize: maxPixelSize)
                    }
                }
                for await _ in group {
                    if idx < pending.count {
                        let target = pending[idx]
                        idx += 1
                        group.addTask(priority: .utility) {
                            _ = await self.loadImage(for: target, maxPixelSize: maxPixelSize)
                        }
                    }
                }
            }
        }
    }

    func clearAll() {
        memory.removeAllObjects()
        let dir = diskDirectory
        writeQueue.async {
            let fm = FileManager.default
            if let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for u in urls {
                    try? fm.removeItem(at: u)
                }
            }
        }
    }

    private nonisolated static func trimDiskCacheIfNeeded(directory: URL, maxBytes: Int64) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else {
            return
        }
        var entries: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for u in urls {
            guard let vals = try? u.resourceValues(forKeys: keys) else { continue }
            let sz = Int64(vals.fileSize ?? 0)
            let dt = vals.contentModificationDate ?? .distantPast
            entries.append((u, sz, dt))
            total += sz
        }
        guard total > maxBytes else { return }
        let target = Int64(Double(maxBytes) * 0.80)
        // Evict large full-res `.img` files first before touching tiny `_t320.jpg` micro-thumbs!
        let sorted = entries.sorted { a, b in
            let aMicro = a.url.lastPathComponent.contains("_t320.")
            let bMicro = b.url.lastPathComponent.contains("_t320.")
            if aMicro != bMicro { return !aMicro }
            return a.date < b.date
        }
        for item in sorted {
            if total <= target { break }
            try? fm.removeItem(at: item.url)
            total -= item.size
        }
    }
}

// MARK: - Bounded Concurrency Limiter for Parallel ImageIO Decoding (Max 8 Concurrent)

private actor ImageDecodeLimiter {
    static let shared = ImageDecodeLimiter(maxConcurrent: 8)

    private let maxConcurrent: Int
    private var running: Int = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(maxConcurrent: Int) {
        self.maxConcurrent = maxConcurrent
    }

    func run<T: Sendable>(_ operation: @Sendable () async -> T) async -> T {
        await acquire()
        defer { release() }
        return await operation()
    }

    private func acquire() async {
        if running < maxConcurrent {
            running += 1
            return
        }
        await withCheckedContinuation { cont in
            waiters.append(cont)
        }
    }

    private func release() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            running = max(0, running - 1)
        }
    }
}

// MARK: - Deduplicated High-Throughput Raw Data Downloader (HTTP/2 Parallel + Fast Retry)

private actor ImageFetchCoordinator {
    static let shared = ImageFetchCoordinator()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 28
        cfg.waitsForConnectivity = true
        cfg.urlCache = nil // DiskImageCache manages its own token-agnostic persistent disk store
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = [
            "Accept": "image/webp,image/jpeg,image/png,image/*;q=0.8"
        ]
        return URLSession(configuration: cfg)
    }()

    private var inFlight: [String: Task<Data?, Never>] = [:]

    func fetchData(url: URL, cacheKey: String) async -> Data? {
        if let existing = inFlight[cacheKey] {
            return await existing.value
        }

        let sessionRef = session
        let task = Task<Data?, Never> {
            for attempt in 0..<2 {
                var req = URLRequest(url: url)
                req.timeoutInterval = 12
                if let (data, resp) = try? await sessionRef.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   !data.isEmpty {
                    return data
                }
                if attempt == 0 {
                    try? await Task.sleep(for: .milliseconds(220))
                    if Task.isCancelled { return nil }
                }
            }
            return nil
        }
        inFlight[cacheKey] = task
        let result = await task.value
        inFlight.removeValue(forKey: cacheKey)
        return result
    }
}

// MARK: - Drop-In Zero-Flicker SwiftUI Remote Image View (ThumbHash + Dual-Res + Cross-Size TMDB Cache)

struct CachedRemoteImage<Content: View, Placeholder: View>: View {
    let url: URL?
    let thumbURL: URL?
    let maxPixelSize: CGFloat?
    let thumbHash: String?
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage?
    @State private var loadedKey: String = ""
    @State private var loadedIsFinal: Bool = false

    init(
        url: URL?,
        thumbURL: URL? = nil,
        maxPixelSize: CGFloat? = nil,
        thumbHash: String? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.thumbURL = thumbURL
        self.maxPixelSize = maxPixelSize
        self.thumbHash = thumbHash
        self.content = content
        self.placeholder = placeholder
    }

    private var taskKey: String {
        let uKey = url.map { RemoteImageCache.stableCacheKey(for: RemoteImageCache.optimizedURL(for: $0, maxPixelSize: maxPixelSize)) } ?? "nil"
        let tKey = thumbURL.map { RemoteImageCache.stableCacheKey(for: RemoteImageCache.optimizedURL(for: $0, maxPixelSize: maxPixelSize)) } ?? "nil"
        let bucket = RemoteImageCache.pixelBucket(for: maxPixelSize)
        return "\(uKey)-\(tKey)-\(bucket)"
    }

    private var effectiveImage: UIImage? {
        if loadedKey == taskKey, let loadedImage { return loadedImage }
        if let best = RemoteImageCache.shared.bestAvailableMemoryImage(
            url: url,
            thumbURL: thumbURL,
            maxPixelSize: maxPixelSize
        ) {
            return best.image
        }
        return nil
    }

    var body: some View {
        Group {
            if let img = effectiveImage {
                content(Image(uiImage: img))
            } else if let hashImg = ThumbHashCodec.decodeBase64(thumbHash) {
                content(Image(uiImage: hashImg))
            } else {
                placeholder()
            }
        }
        .task(id: taskKey) {
            let currentKey = taskKey
            let bucket = RemoteImageCache.pixelBucket(for: maxPixelSize)
            if url == nil && thumbURL == nil {
                loadedImage = nil
                loadedKey = currentKey
                loadedIsFinal = false
                return
            }

            if let best = RemoteImageCache.shared.bestAvailableMemoryImage(
                url: url,
                thumbURL: thumbURL,
                maxPixelSize: maxPixelSize
            ) {
                loadedImage = best.image
                loadedKey = currentKey
                loadedIsFinal = best.isFinal
                if best.isFinal { return }
            }

            // Case 1: Grid/tile thumbnail request (`<= 420px`) with dedicated `thumbURL` -> fetch tiny ~14 KB thumb first!
            if bucket > 0 && bucket <= 420, let thumbURL {
                if let thumbImg = await RemoteImageCache.shared.loadImage(for: thumbURL, maxPixelSize: maxPixelSize) {
                    if !Task.isCancelled {
                        withAnimation(.easeOut(duration: 0.14)) {
                            loadedImage = thumbImg
                            loadedKey = currentKey
                            loadedIsFinal = true
                        }
                    }
                    return
                }
            }

            // Case 2: Large/full view with a `thumbURL` -> show cached/fast thumb preview immediately if not yet displaying anything
            if (bucket == 0 || bucket > 420), (loadedKey != currentKey || loadedImage == nil), let thumbURL {
                if let preview = await RemoteImageCache.shared.loadImage(for: thumbURL, maxPixelSize: 360) {
                    if !Task.isCancelled {
                        loadedImage = preview
                        loadedKey = currentKey
                        loadedIsFinal = false
                    }
                }
            }

            // Primary fetch for target resolution
            if let url {
                let img = await RemoteImageCache.shared.loadImage(for: url, maxPixelSize: maxPixelSize)
                if !Task.isCancelled, let img {
                    withAnimation(.easeOut(duration: 0.14)) {
                        loadedImage = img
                        loadedKey = currentKey
                        loadedIsFinal = true
                    }
                }
            }
        }
    }
}
