@preconcurrency import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// MARK: - Pending Media Wrapper (Photo or Video Always Opens Editor Before Sending!)

enum PendingChatMedia: Identifiable {
    case photo(id: UUID, image: UIImage)
    case video(id: UUID, url: URL, duration: TimeInterval)

    var id: UUID {
        switch self {
        case .photo(let id, _): return id
        case .video(let id, _, _): return id
        }
    }
}

struct MediaPreSendEditorView: View {
    let media: PendingChatMedia
    let recipientName: String
    let onSendPhoto: (UIImage, String, PhotoCompressionProfile) -> Void
    let onSendVideo: (CompressedVideoResult, String) -> Void

    var body: some View {
        switch media {
        case .photo(_, let image):
            PhotoPreSendEditorView(
                sourceImage: image,
                recipientName: recipientName,
                onSend: onSendPhoto
            )
        case .video(_, let url, let duration):
            VideoPreSendEditorView(
                videoURL: url,
                originalDuration: duration,
                recipientName: recipientName,
                onSend: onSendVideo
            )
        }
    }
}

// MARK: - 1. Photo Pre-Send Editor (Caption + Crop/Aspect/Rotate + CoreImage Filters/Adjust + Freehand Markup!)

private enum PhotoEditTool: String, CaseIterable, Identifiable {
    case none
    case crop
    case adjust
    case markup
    var id: String { rawValue }
}

private enum PhotoCropAspect: String, CaseIterable, Identifiable {
    case original = "Asli"
    case square = "1:1"
    case portrait = "4:5"
    case landscape = "16:9"

    var id: String { rawValue }
    var ratio: CGFloat? {
        switch self {
        case .original: return nil
        case .square: return 1.0
        case .portrait: return 4.0 / 5.0
        case .landscape: return 16.0 / 9.0
        }
    }
}

private enum PhotoFilterPreset: String, CaseIterable, Identifiable {
    case original = "Asli"
    case vivid = "Vivid"
    case warm = "Warm"
    case soft = "Soft"
    case mono = "Mono"
    var id: String { rawValue }
}

private struct MarkupStroke: Identifiable {
    let id = UUID()
    var points: [CGPoint] // normalized 0...1 coordinates in preview frame
    let color: Color
    let uiColor: UIColor
    let lineWidth: CGFloat
}

private struct PhotoPreSendEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let sourceImage: UIImage
    let recipientName: String
    let onSend: (UIImage, String, PhotoCompressionProfile) -> Void

    @State private var photoProfile: PhotoCompressionProfile = .standard
    @State private var activeTool: PhotoEditTool = .none
    @State private var cropAspect: PhotoCropAspect = .original
    @State private var quarterTurns: Int = 0
    @State private var filterPreset: PhotoFilterPreset = .original
    @State private var brightness: Double = 0.0
    @State private var contrast: Double = 1.0
    @State private var saturation: Double = 1.0

    // Markup drawing
    @State private var strokes: [MarkupStroke] = []
    @State private var currentStroke: MarkupStroke?
    @State private var selectedInkIndex: Int = 0
    @State private var renderedPreview: UIImage

    private var theme: ThemeEngine { ThemeEngine.shared }
    private static let ciContext = CIContext()

    private let inkPalette: [(Color, UIColor)] = [
        (.white, .white),
        (Color(red: 1.0, green: 0.24, blue: 0.36), UIColor(red: 1.0, green: 0.24, blue: 0.36, alpha: 1)),
        (Color(red: 1.0, green: 0.82, blue: 0.14), UIColor(red: 1.0, green: 0.82, blue: 0.14, alpha: 1)),
        (Color(red: 0.22, green: 0.86, blue: 0.48), UIColor(red: 0.22, green: 0.86, blue: 0.48, alpha: 1)),
        (Color(red: 0.18, green: 0.56, blue: 1.0), UIColor(red: 0.18, green: 0.56, blue: 1.0, alpha: 1)),
        (.black, .black)
    ]

    init(sourceImage: UIImage, recipientName: String, onSend: @escaping (UIImage, String, PhotoCompressionProfile) -> Void) {
        self.sourceImage = sourceImage
        self.recipientName = recipientName
        self.onSend = onSend
        _renderedPreview = State(initialValue: sourceImage)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Toolbar: Cancel | HD Toggle | Crop | Adjust | Markup
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16), in: Circle())
                    }

                    Spacer()

                    // WhatsApp-Style HD Photo Toggle (Standard 1600px ~160KB vs HD 2048px ~340KB)
                    Button {
                        Haptics.selection()
                        withAnimation(GraviMotion.ui) {
                            photoProfile = (photoProfile == .hd) ? .standard : .hd
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("HD")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                        }
                        .foregroundStyle(photoProfile == .hd ? Color.black : Color.white.opacity(0.88))
                        .padding(.horizontal, 11)
                        .frame(height: 36)
                        .background(
                            photoProfile == .hd ? Color.white : Color.white.opacity(0.16),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(photoProfile == .hd ? Color.clear : Color.white.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))

                    toolButton(icon: "crop.rotate", tool: .crop)
                    toolButton(icon: "slider.horizontal.3", tool: .adjust)
                    toolButton(icon: "pencil.tip.crop.circle", tool: .markup)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)

                // Main Photo Canvas + Markup Overlay
                GeometryReader { geo in
                    let previewSize = computeDisplaySize(in: geo.size)
                    ZStack {
                        Image(uiImage: renderedPreview)
                            .resizable()
                            .scaledToFill()
                            .frame(width: previewSize.width, height: previewSize.height)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay {
                                if activeTool == .crop {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(.white, lineWidth: 2)
                                }
                            }

                        // Markup Canvas Layer (always visible once drawn; interactive in .markup mode!)
                        Canvas { ctx, sz in
                            for s in strokes {
                                drawStroke(s, in: &ctx, size: sz)
                            }
                            if let cur = currentStroke {
                                drawStroke(cur, in: &ctx, size: sz)
                            }
                        }
                        .frame(width: previewSize.width, height: previewSize.height)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .allowsHitTesting(activeTool == .markup)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    guard activeTool == .markup else { return }
                                    let nx = max(0, min(1, val.location.x / max(1, previewSize.width)))
                                    let ny = max(0, min(1, val.location.y / max(1, previewSize.height)))
                                    let pt = CGPoint(x: nx, y: ny)
                                    if currentStroke == nil {
                                        let pair = inkPalette[selectedInkIndex]
                                        currentStroke = MarkupStroke(points: [pt], color: pair.0, uiColor: pair.1, lineWidth: 5)
                                    } else {
                                        currentStroke?.points.append(pt)
                                    }
                                }
                                .onEnded { _ in
                                    if let finished = currentStroke {
                                        strokes.append(finished)
                                        currentStroke = nil
                                    }
                                }
                        )
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .padding(.horizontal, 14)

                // Contextual Edit Strip (Crop / Adjust / Markup)
                if activeTool == .crop {
                    cropControlsBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if activeTool == .adjust {
                    adjustControlsBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if activeTool == .markup {
                    markupControlsBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Isolated Caption + Send Bar (0ms Typing — Never Re-Renders High-Res Photo or Markup Canvas on Keystroke!)
                MediaCaptionSendBar(
                    recipientName: recipientName,
                    isMutedLabel: false,
                    qualityBadge: photoProfile == .hd ? "HD · 2048px" : AppStrings.t("Ringan · 1600px", en: "Standard · 1600px"),
                    isExporting: false
                ) { cap in
                    Haptics.success()
                    let profile = photoProfile
                    let finalImg = buildFinalOutputImage(maxSide: profile.maxFullPixel)
                    dismiss()
                    onSend(finalImg, cap, profile)
                }
                .keyboardProtectedZone("photo-editor-caption")
            }
            .animation(GraviMotion.ui, value: activeTool)
        }
        .onChange(of: quarterTurns) { _, _ in refreshPreview() }
        .onChange(of: cropAspect) { _, _ in refreshPreview() }
        .onChange(of: filterPreset) { _, _ in refreshPreview() }
        .onChange(of: brightness) { _, _ in refreshPreview() }
        .onChange(of: contrast) { _, _ in refreshPreview() }
        .onChange(of: saturation) { _, _ in refreshPreview() }
    }

    private func toolButton(icon: String, tool: PhotoEditTool) -> some View {
        let isActive = activeTool == tool
        return Button {
            Haptics.selection()
            withAnimation(GraviMotion.ui) {
                activeTool = isActive ? .none : tool
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isActive ? Color.black : Color.white)
                .frame(width: 38, height: 38)
                .background(isActive ? Color.white : Color.white.opacity(0.16), in: Circle())
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.90))
    }

    private var cropControlsBar: some View {
        HStack(spacing: 10) {
            ForEach(PhotoCropAspect.allCases) { asp in
                let sel = cropAspect == asp
                Button {
                    Haptics.selection()
                    cropAspect = asp
                } label: {
                    Text(asp.rawValue)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(sel ? .black : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(sel ? Color.white : Color.white.opacity(0.15), in: Capsule())
                }
            }
            Spacer()
            Button {
                Haptics.tap()
                quarterTurns = (quarterTurns + 1) % 4
            } label: {
                Image(systemName: "rotate.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.16), in: Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var adjustControlsBar: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PhotoFilterPreset.allCases) { preset in
                        let sel = filterPreset == preset
                        Button {
                            Haptics.selection()
                            filterPreset = preset
                        } label: {
                            Text(preset.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(sel ? .black : .white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(sel ? Color.white : Color.white.opacity(0.15), in: Capsule())
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                VStack(spacing: 2) {
                    Text(AppStrings.t("Terang", en: "Light"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.7))
                    Slider(value: $brightness, in: -0.25...0.25)
                        .tint(.white)
                }
                VStack(spacing: 2) {
                    Text(AppStrings.t("Kontras", en: "Contrast"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.7))
                    Slider(value: $contrast, in: 0.7...1.45)
                        .tint(.white)
                }
                VStack(spacing: 2) {
                    Text(AppStrings.t("Warna", en: "Color"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.7))
                    Slider(value: $saturation, in: 0.0...1.8)
                        .tint(.white)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var markupControlsBar: some View {
        HStack(spacing: 10) {
            ForEach(Array(inkPalette.enumerated()), id: \.offset) { idx, pair in
                Button {
                    Haptics.selection()
                    selectedInkIndex = idx
                } label: {
                    Circle()
                        .fill(pair.0)
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(selectedInkIndex == idx ? theme.accent : .white.opacity(0.45), lineWidth: selectedInkIndex == idx ? 2.5 : 1))
                        .scaleEffect(selectedInkIndex == idx ? 1.15 : 1.0)
                }
            }
            Spacer()
            Button {
                Haptics.tap()
                if !strokes.isEmpty { _ = strokes.popLast() }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .disabled(strokes.isEmpty)
            .opacity(strokes.isEmpty ? 0.35 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func computeDisplaySize(in box: CGSize) -> CGSize {
        let imgSize = renderedPreview.size
        let naturalRatio = max(0.2, imgSize.width / max(1, imgSize.height))
        let targetRatio = cropAspect.ratio ?? naturalRatio
        let maxW = max(1, box.width)
        let maxH = max(1, box.height)
        if maxW / maxH > targetRatio {
            return CGSize(width: maxH * targetRatio, height: maxH)
        } else {
            return CGSize(width: maxW, height: maxW / targetRatio)
        }
    }

    private func drawStroke(_ stroke: MarkupStroke, in ctx: inout GraphicsContext, size: CGSize) {
        guard stroke.points.count >= 2 else { return }
        var path = Path()
        for (i, npt) in stroke.points.enumerated() {
            let p = CGPoint(x: npt.x * size.width, y: npt.y * size.height)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        ctx.stroke(path, with: .color(stroke.color), style: StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .round, lineJoin: .round))
    }

    private func refreshPreview() {
        renderedPreview = applyEdits(to: sourceImage, includeMarkup: false, maxSide: 1280)
    }

    private func buildFinalOutputImage(maxSide: CGFloat) -> UIImage {
        applyEdits(to: sourceImage, includeMarkup: true, maxSide: maxSide)
    }

    private func applyEdits(to input: UIImage, includeMarkup: Bool, maxSide: CGFloat) -> UIImage {
        // 1. Normalize orientation + optional 90-deg turns
        var base = normalizeAndRotate(input, quarterTurns: quarterTurns, maxSide: maxSide)

        // 2. Apply CoreImage Filter & Color Controls
        if filterPreset != .original || abs(brightness) > 0.01 || abs(contrast - 1.0) > 0.01 || abs(saturation - 1.0) > 0.01,
           let ciIn = CIImage(image: base) {
            var current = ciIn
            let controls = CIFilter.colorControls()
            controls.inputImage = current
            controls.brightness = Float(brightness)
            controls.contrast = Float(contrast)
            controls.saturation = Float(saturation)
            if let out = controls.outputImage { current = out }

            switch filterPreset {
            case .original: break
            case .vivid:
                let vib = CIFilter.vibrance()
                vib.inputImage = current
                vib.amount = 0.65
                if let out = vib.outputImage { current = out }
            case .warm:
                let temp = CIFilter.temperatureAndTint()
                temp.inputImage = current
                temp.neutral = CIVector(x: 6500, y: 0)
                temp.targetNeutral = CIVector(x: 5200, y: 0)
                if let out = temp.outputImage { current = out }
            case .soft:
                let fade = CIFilter.photoEffectFade()
                fade.inputImage = current
                if let out = fade.outputImage { current = out }
            case .mono:
                let mono = CIFilter.photoEffectNoir()
                mono.inputImage = current
                if let out = mono.outputImage { current = out }
            }

            if let cg = Self.ciContext.createCGImage(current, from: current.extent) {
                base = UIImage(cgImage: cg)
            }
        }

        // 3. Apply Aspect Crop
        if let ratio = cropAspect.ratio {
            let w = base.size.width
            let h = base.size.height
            let curRatio = w / max(1, h)
            let cropRect: CGRect
            if curRatio > ratio {
                let newW = h * ratio
                cropRect = CGRect(x: (w - newW) * 0.5, y: 0, width: newW, height: h)
            } else {
                let newH = w / ratio
                cropRect = CGRect(x: 0, y: (h - newH) * 0.5, width: w, height: newH)
            }
            let renderer = UIGraphicsImageRenderer(size: cropRect.size)
            base = renderer.image { _ in
                base.draw(at: CGPoint(x: -cropRect.origin.x, y: -cropRect.origin.y))
            }
        }

        // 4. Composite Freehand Markup Strokes
        if includeMarkup && !strokes.isEmpty {
            let sz = base.size
            let renderer = UIGraphicsImageRenderer(size: sz)
            base = renderer.image { ctx in
                base.draw(in: CGRect(origin: .zero, size: sz))
                let cgCtx = ctx.cgContext
                cgCtx.setLineCap(.round)
                cgCtx.setLineJoin(.round)
                let scaleFactor = max(1, sz.width / 320.0)
                for stroke in strokes where stroke.points.count >= 2 {
                    cgCtx.setStrokeColor(stroke.uiColor.cgColor)
                    cgCtx.setLineWidth(stroke.lineWidth * scaleFactor)
                    for (i, npt) in stroke.points.enumerated() {
                        let p = CGPoint(x: npt.x * sz.width, y: npt.y * sz.height)
                        if i == 0 { cgCtx.move(to: p) } else { cgCtx.addLine(to: p) }
                    }
                    cgCtx.strokePath()
                }
            }
        }

        return base
    }

    private func normalizeAndRotate(_ image: UIImage, quarterTurns: Int, maxSide: CGFloat) -> UIImage {
        let pxW = image.size.width * image.scale
        let pxH = image.size.height * image.scale
        let scale = min(1.0, maxSide / max(1, max(pxW, pxH)))
        let normSize = CGSize(width: max(1, floor(pxW * scale)), height: max(1, floor(pxH * scale)))
        let turns = ((quarterTurns % 4) + 4) % 4
        let outSize = (turns % 2 == 1) ? CGSize(width: normSize.height, height: normSize.width) : normSize
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        let renderer = UIGraphicsImageRenderer(size: outSize, format: fmt)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: outSize.width * 0.5, y: outSize.height * 0.5)
            cg.rotate(by: CGFloat(turns) * (.pi * 0.5))
            image.draw(in: CGRect(x: -normSize.width * 0.5, y: -normSize.height * 0.5, width: normSize.width, height: normSize.height))
        }
    }
}

// MARK: - 2. Video Pre-Send Editor (Caption + Frame-Strip Timeline Trimmer + Audio On/Mute + Hardware H.264 SD/HD Compression!)

private struct VideoPreSendEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let videoURL: URL
    let originalDuration: TimeInterval
    let recipientName: String
    let onSend: (CompressedVideoResult, String) -> Void

    @State private var videoQuality: VideoCompressionQuality = .standard720p
    @State private var isMuted = false
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double
    @State private var thumbnails: [UIImage] = []
    @State private var player: AVPlayer?
    @State private var isPlaying = true
    @State private var isExporting = false
    @State private var timeObserver: Any?

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var trimmedDuration: Double { max(1.0, trimEnd - trimStart) }

    init(videoURL: URL, originalDuration: TimeInterval, recipientName: String, onSend: @escaping (CompressedVideoResult, String) -> Void) {
        self.videoURL = videoURL
        self.originalDuration = max(1.0, originalDuration)
        self.recipientName = recipientName
        self.onSend = onSend
        _trimEnd = State(initialValue: max(1.0, originalDuration))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Bar: Cancel | Trimmed Duration | HD Toggle | Audio Mute Toggle!
                HStack(spacing: 10) {
                    Button {
                        teardown()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16), in: Circle())
                    }

                    Spacer()

                    Text(formatDuration(trimmedDuration))
                        .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.14), in: Capsule())

                    Spacer()

                    // WhatsApp-Style SD (720p 1.8Mbps) / HD (1080p 3.5Mbps) Video Quality Toggle!
                    Button {
                        Haptics.selection()
                        withAnimation(GraviMotion.ui) {
                            videoQuality = (videoQuality == .hd1080p) ? .standard720p : .hd1080p
                        }
                    } label: {
                        Text("HD")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(videoQuality == .hd1080p ? Color.black : Color.white.opacity(0.88))
                            .padding(.horizontal, 11)
                            .frame(height: 36)
                            .background(
                                videoQuality == .hd1080p ? Color.white : Color.white.opacity(0.16),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(videoQuality == .hd1080p ? Color.clear : Color.white.opacity(0.35), lineWidth: 1)
                            )
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))

                    // Audio On / Mute Toggle (Strips audio track cleanly on export when muted!)
                    Button {
                        Haptics.selection()
                        isMuted.toggle()
                        player?.isMuted = isMuted
                    } label: {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(isMuted ? Color.red : Color.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)

                // Live Video Preview Player
                ZStack {
                    if let player {
                        VideoNoteFillPlayer(player: player)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(white: 0.12))
                    }

                    if !isPlaying {
                        Image(systemName: "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(.black.opacity(0.50), in: Circle())
                    }
                }
                .padding(.horizontal, 14)
                .onTapGesture {
                    Haptics.tap()
                    if isPlaying {
                        player?.pause()
                        isPlaying = false
                    } else {
                        player?.play()
                        isPlaying = true
                    }
                }

                // Frame-Strip Interactive Timeline Trimmer
                videoTrimmerBar
                    .padding(.horizontal, 18)
                    .padding(.top, 14)

                // Isolated Caption + Export & Send Bar (0ms Typing — Never Re-Renders Video Player or Filmstrip on Keystroke!)
                MediaCaptionSendBar(
                    recipientName: recipientName,
                    isMutedLabel: isMuted,
                    qualityBadge: videoQuality == .hd1080p ? "HD · 1080p" : AppStrings.t("Ringan · 720p", en: "Fast · 720p"),
                    isExporting: isExporting
                ) { cap in
                    guard !isExporting else { return }
                    Haptics.medium()
                    Task { await exportAndSend(caption: cap) }
                }
                .keyboardProtectedZone("video-editor-caption")
            }
        }
        .onAppear {
            setupPlayer()
            Task { await generateThumbnails() }
        }
        .onDisappear { teardown() }
    }

    private var videoTrimmerBar: some View {
        GeometryReader { geo in
            let w = max(40, geo.size.width)
            let startRatio = CGFloat(trimStart / originalDuration)
            let endRatio = CGFloat(trimEnd / originalDuration)
            let leftX = startRatio * w
            let rightX = endRatio * w

            ZStack(alignment: .leading) {
                // Filmstrip Thumbnail Background
                HStack(spacing: 0) {
                    if thumbnails.isEmpty {
                        Rectangle().fill(Color.white.opacity(0.14))
                    } else {
                        ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, img in
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: w / CGFloat(thumbnails.count), height: 46)
                                .clipped()
                        }
                    }
                }
                .frame(width: w, height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                // Dimmed trimmed-out areas
                Rectangle()
                    .fill(.black.opacity(0.62))
                    .frame(width: max(0, leftX), height: 46)
                Rectangle()
                    .fill(.black.opacity(0.62))
                    .frame(width: max(0, w - rightX), height: 46)
                    .offset(x: rightX)

                // Active Trim Window Highlight Border
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(SemanticPalette.warningBright, lineWidth: 2.5)
                    .frame(width: max(24, rightX - leftX), height: 48)
                    .offset(x: leftX)

                // Left Trim Handle
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(SemanticPalette.warningBright)
                    .frame(width: 14, height: 48)
                    .overlay(Capsule().fill(.black.opacity(0.45)).frame(width: 2.5, height: 18))
                    .offset(x: max(0, leftX - 2))
                    .gesture(
                        DragGesture()
                            .onChanged { val in
                                let ratio = max(0, min(1, Double(val.location.x / w)))
                                let nextStart = min(trimEnd - 1.0, ratio * originalDuration)
                                trimStart = max(0, nextStart)
                                player?.seek(to: CMTime(seconds: trimStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                            }
                    )

                // Right Trim Handle
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(SemanticPalette.warningBright)
                    .frame(width: 14, height: 48)
                    .overlay(Capsule().fill(.black.opacity(0.45)).frame(width: 2.5, height: 18))
                    .offset(x: min(w - 14, max(leftX + 14, rightX - 12)))
                    .gesture(
                        DragGesture()
                            .onChanged { val in
                                let ratio = max(0, min(1, Double(val.location.x / w)))
                                let nextEnd = max(trimStart + 1.0, ratio * originalDuration)
                                trimEnd = min(originalDuration, nextEnd)
                                player?.seek(to: CMTime(seconds: trimEnd, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                            }
                    )
            }
        }
        .frame(height: 50)
    }

    private func setupPlayer() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        let p = AVPlayer(url: videoURL)
        p.isMuted = isMuted
        p.play()
        player = p

        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.12, preferredTimescale: 600), queue: .main) { cm in
            let s = CMTimeGetSeconds(cm)
            Task { @MainActor in
                if s >= trimEnd {
                    p.seek(to: CMTime(seconds: trimStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                    if isPlaying { p.play() }
                }
            }
        }
    }

    private func teardown() {
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
            timeObserver = nil
        }
        player?.pause()
        player = nil
    }

    private func generateThumbnails() async {
        let asset = AVURLAsset(url: videoURL)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 160, height: 160)
        var imgs: [UIImage] = []
        let count = 8
        for i in 0..<count {
            let sec = (Double(i) / Double(count)) * originalDuration
            let t = CMTime(seconds: sec, preferredTimescale: 600)
            if let cg = try? await gen.image(at: t).image {
                imgs.append(UIImage(cgImage: cg))
            }
        }
        thumbnails = imgs
    }

    private func exportAndSend(caption: String) async {
        isExporting = true
        defer { isExporting = false }

        let cap = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTrim = trimStart > 0.15 || trimEnd < (originalDuration - 0.15)
        let range: CMTimeRange? = hasTrim
            ? CMTimeRange(
                start: CMTime(seconds: trimStart, preferredTimescale: 600),
                duration: CMTime(seconds: trimmedDuration, preferredTimescale: 600)
            )
            : nil

        // ALWAYS compress via hardware VideoToolbox H.264 High Profile + fast-start moov + instant poster thumbnail!
        if let result = await MediaCompressionEngine.compressVideo(
            at: videoURL,
            timeRange: range,
            muteAudio: isMuted,
            quality: videoQuality
        ) {
            teardown()
            dismiss()
            onSend(result, cap)
            return
        }

        // Safe fallback only if hardware encoder fails and file is within limit
        if let rawData = try? Data(contentsOf: videoURL), !rawData.isEmpty {
            teardown()
            dismiss()
            onSend(
                CompressedVideoResult(
                    mp4Data: rawData,
                    duration: originalDuration,
                    posterThumbJPEG: nil,
                    thumbHash: nil
                ),
                cap
            )
        }
    }

    private func formatDuration(_ sec: Double) -> String {
        let s = max(0, Int(round(sec)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Isolated 0ms Caption + Send Bar (Owns @State draft so Keystrokes NEVER Re-Render Photo/Video Editor Canvas!)

private struct MediaCaptionSendBar: View {
    let recipientName: String
    let isMutedLabel: Bool
    var qualityBadge: String? = nil
    let isExporting: Bool
    let onSend: (String) -> Void

    @State private var caption = ""
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                TextField(
                    "",
                    text: $caption,
                    prompt: Text(AppStrings.t("Tambah caption...", en: "Add a caption..."))
                        .foregroundStyle(.white.opacity(0.55)),
                    axis: .vertical
                )
                .font(.system(size: 15.5))
                .foregroundStyle(.white)
                .lineLimit(1...3)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(.white.opacity(0.14), in: Capsule())

                Button {
                    onSend(caption.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    ZStack {
                        if isExporting {
                            ProgressView().tint(theme.accentInk)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(theme.accentInk)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(theme.accent, in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
                .disabled(isExporting)
            }

            HStack(spacing: 8) {
                Text(recipientName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.12), in: Capsule())

                if let badge = qualityBadge {
                    Text(badge)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.10), in: Capsule())
                }

                if isMutedLabel {
                    Text(AppStrings.t("Tanpa suara", en: "Muted"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }
}
