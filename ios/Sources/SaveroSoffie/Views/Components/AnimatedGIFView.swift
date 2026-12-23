import CryptoKit
import ImageIO
import SwiftUI
import UIKit

// MARK: - GPU-Driven Animated GIF & WebP Sticker Engine (Zero SwiftUI Per-Frame Ticks, Auto-Pause Off-Screen!)

struct DecodedAnimatedAsset: @unchecked Sendable {
    let frames: [CGImage]
    let delays: [Double]
    let totalDuration: Double
    let isAnimated: Bool
}

actor AnimatedMediaCache {
    static let shared = AnimatedMediaCache()

    private let maxMemoryEntries = 32
    private var memoryCache: [String: DecodedAnimatedAsset] = [:]
    private var accessOrder: [String] = []
    private var inFlight: [String: Task<DecodedAnimatedAsset?, Never>] = [:]

    private let diskDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("SaveroAnimatedStickers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func load(url: URL, maxPixelSize: Int = 280) async -> DecodedAnimatedAsset? {
        let key = cacheKey(url: url, maxPixelSize: maxPixelSize)
        if let hit = memoryCache[key] {
            touch(key)
            return hit
        }
        if let existing = inFlight[key] {
            return await existing.value
        }

        let task = Task<DecodedAnimatedAsset?, Never>(priority: .userInitiated) {
            let fileURL = self.diskFileURL(for: url)
            let rawData: Data?
            if let disk = try? Data(contentsOf: fileURL), !disk.isEmpty {
                rawData = disk
            } else {
                var req = URLRequest(url: url)
                req.timeoutInterval = 18
                if let (fetched, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   !fetched.isEmpty {
                    try? fetched.write(to: fileURL, options: .atomic)
                    rawData = fetched
                } else {
                    rawData = nil
                }
            }

            guard let data = rawData else { return nil }
            return Self.decode(data: data, maxPixelSize: maxPixelSize)
        }

        inFlight[key] = task
        let decoded = await task.value
        inFlight[key] = nil

        if let decoded {
            insertMemory(key: key, asset: decoded)
        }
        return decoded
    }

    private func cacheKey(url: URL, maxPixelSize: Int) -> String {
        "\(url.absoluteString)#\(maxPixelSize)"
    }

    private func diskFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined().prefix(32)
        return diskDirectory.appendingPathComponent("st_\(hex).bin")
    }

    private func touch(_ key: String) {
        if let idx = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: idx)
        }
        accessOrder.append(key)
    }

    private func insertMemory(key: String, asset: DecodedAnimatedAsset) {
        memoryCache[key] = asset
        touch(key)
        while accessOrder.count > maxMemoryEntries {
            let oldest = accessOrder.removeFirst()
            memoryCache.removeValue(forKey: oldest)
        }
    }

    nonisolated static func decode(data: Data, maxPixelSize: Int) -> DecodedAnimatedAsset? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let totalCount = CGImageSourceGetCount(source)
        guard totalCount > 0 else { return nil }

        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]

        if totalCount == 1 {
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return nil
            }
            return DecodedAnimatedAsset(frames: [cg], delays: [1.0], totalDuration: 1.0, isAnimated: false)
        }

        // Cap decoded frames to 48 to keep iPhone XR memory cool while preserving smooth motion
        let maxFrames = 48
        let strideStep = max(1, Int(ceil(Double(totalCount) / Double(maxFrames))))

        var frames: [CGImage] = []
        var delays: [Double] = []
        var totalDuration: Double = 0

        var idx = 0
        while idx < totalCount {
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, idx, thumbOpts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, idx, nil) {
                var delay = frameDelay(source: source, index: idx) * Double(strideStep)
                if delay < 0.025 { delay = 0.08 }
                frames.append(cg)
                delays.append(delay)
                totalDuration += delay
            }
            idx += strideStep
        }

        guard !frames.isEmpty else { return nil }
        let safeDuration = max(0.2, totalDuration)
        return DecodedAnimatedAsset(
            frames: frames,
            delays: delays,
            totalDuration: safeDuration,
            isAnimated: frames.count > 1
        )
    }

    private nonisolated static func frameDelay(source: CGImageSource, index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return 0.08
        }
        if let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0.01 {
                return unclamped
            }
            if let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double, clamped > 0.01 {
                return clamped
            }
        }
        if let webp = props[kCGImagePropertyWebPDictionary] as? [CFString: Any] {
            if let unclamped = webp[kCGImagePropertyWebPUnclampedDelayTime] as? Double, unclamped > 0.01 {
                return unclamped
            }
            if let clamped = webp[kCGImagePropertyWebPDelayTime] as? Double, clamped > 0.01 {
                return clamped
            }
        }
        return 0.08
    }
}

private final class AnimatedStickerLayerView: UIView {
    private var currentAsset: DecodedAnimatedAsset?
    private var isPlayingEnabled: Bool = true
    private let animKey = "savero.animated.sticker.contents"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        layer.contentsGravity = .resizeAspect
        layer.masksToBounds = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ asset: DecodedAnimatedAsset?, isPlaying: Bool) {
        let sameAsset = (currentAsset?.frames.first === asset?.frames.first) && (currentAsset?.frames.count == asset?.frames.count)
        let samePlay = (isPlayingEnabled == isPlaying)
        if sameAsset && samePlay { return }

        currentAsset = asset
        isPlayingEnabled = isPlaying
        layer.removeAnimation(forKey: animKey)
        guard let asset, let first = asset.frames.first else {
            layer.contents = nil
            return
        }
        layer.contents = first
        if window != nil && isPlaying && asset.isAnimated {
            startKeyframeAnimation(asset)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            layer.removeAnimation(forKey: animKey)
        } else if let asset = currentAsset, isPlayingEnabled, asset.isAnimated, layer.animation(forKey: animKey) == nil {
            startKeyframeAnimation(asset)
        }
    }

    private func startKeyframeAnimation(_ asset: DecodedAnimatedAsset) {
        guard asset.frames.count > 1, asset.totalDuration > 0 else { return }
        var keyTimes: [NSNumber] = []
        var elapsed: Double = 0
        for d in asset.delays {
            keyTimes.append(NSNumber(value: elapsed / asset.totalDuration))
            elapsed += d
        }
        let anim = CAKeyframeAnimation(keyPath: "contents")
        anim.values = asset.frames
        anim.keyTimes = keyTimes
        anim.duration = asset.totalDuration
        anim.calculationMode = .discrete
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        layer.add(anim, forKey: animKey)
    }
}

private struct AnimatedStickerLayerRepresentable: UIViewRepresentable {
    let asset: DecodedAnimatedAsset?
    let isPlaying: Bool

    func makeUIView(context: Context) -> AnimatedStickerLayerView {
        let v = AnimatedStickerLayerView()
        v.apply(asset, isPlaying: isPlaying)
        return v
    }

    func updateUIView(_ uiView: AnimatedStickerLayerView, context: Context) {
        uiView.apply(asset, isPlaying: isPlaying)
    }
}

/// Drop-in SwiftUI animated GIF / WebP / PNG sticker player (100% GPU CoreAnimation, auto-pauses off-screen).
struct AnimatedGIFView: View {
    let url: URL
    var maxPixelSize: Int = 280
    var isPlaying: Bool = true

    @State private var asset: DecodedAnimatedAsset?
    @State private var didFail = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        ZStack {
            if let asset {
                AnimatedStickerLayerRepresentable(asset: asset, isPlaying: isPlaying)
            } else if didFail {
                Image(systemName: "photo")
                    .font(.system(size: 20))
                    .foregroundStyle(theme.mutedInk)
            } else {
                ProgressView()
                    .scaleEffect(0.8)
                    .tint(theme.secondaryInk)
            }
        }
        .task(id: url) {
            didFail = false
            let loaded = await AnimatedMediaCache.shared.load(url: url, maxPixelSize: maxPixelSize)
            guard !Task.isCancelled else { return }
            if let loaded {
                asset = loaded
            } else {
                didFail = true
            }
        }
    }
}

/// WhatsApp-style optimal Tap-to-Play GIF bubble: stays paused on frame 0 until tapped (saves battery & GPU!).
struct TapToPlayGIFView: View {
    let url: URL
    var maxPixelSize: Int = 280

    @State private var isPlaying = false

    var body: some View {
        ZStack {
            AnimatedGIFView(url: url, maxPixelSize: maxPixelSize, isPlaying: isPlaying)

            if !isPlaying {
                Text("GIF")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.62), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.tap()
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                isPlaying.toggle()
            }
        }
        .onDisappear {
            isPlaying = false
        }
    }
}
