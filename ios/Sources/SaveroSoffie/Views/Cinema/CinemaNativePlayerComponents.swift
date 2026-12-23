import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

// MARK: - Single-Layer Crisp Geometric Morphing Play ↔ Pause Vector Shape (Zero Double-Outline Overlap!)

private struct MorphPlayPausePath: Shape {
    /// `0.0` = Solid Play triangle (two seamless halves), `1.0` = Two crisp rounded vertical Pause bars
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let t = max(0, min(1, progress))
        let w = rect.width
        let h = rect.height
        let cornerR = min(w, h) * (0.045 + 0.030 * t)

        func lerp(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }

        func addRoundedQuad(_ p: inout Path, _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, radius: CGFloat) {
            let midAB = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
            p.move(to: midAB)
            p.addArc(tangent1End: b, tangent2End: c, radius: radius)
            p.addArc(tangent1End: c, tangent2End: d, radius: radius)
            p.addArc(tangent1End: d, tangent2End: a, radius: radius)
            p.addArc(tangent1End: a, tangent2End: b, radius: radius)
            p.closeSubpath()
        }

        var p = Path()

        // Left half of Play triangle -> Left vertical Pause bar
        let l1 = pt(lerp(0.20, 0.19), lerp(0.14, 0.15))
        let l2 = pt(lerp(0.545, 0.415), lerp(0.32, 0.15))
        let l3 = pt(lerp(0.545, 0.415), lerp(0.68, 0.85))
        let l4 = pt(lerp(0.20, 0.19), lerp(0.86, 0.85))
        addRoundedQuad(&p, l1, l2, l3, l4, radius: cornerR)

        // Right half of Play triangle -> Right vertical Pause bar
        // Slight overlap at t=0 avoids any hairline anti-aliasing seam on the Play triangle,
        // separating cleanly into two distinct Pause bars as t -> 1.
        let r1 = pt(lerp(0.515, 0.585), lerp(0.305, 0.15))
        let r2 = pt(lerp(0.87, 0.81), lerp(0.492, 0.15))
        let r3 = pt(lerp(0.87, 0.81), lerp(0.508, 0.85))
        let r4 = pt(lerp(0.515, 0.585), lerp(0.695, 0.85))
        addRoundedQuad(&p, r1, r2, r3, r4, radius: cornerR)

        return p
    }
}

struct CinemaMorphPlayPauseIcon: View {
    let isPlaying: Bool
    var size: CGFloat = 40
    var tint: Color = .white

    var body: some View {
        MorphPlayPausePath(progress: isPlaying ? 1.0 : 0.0)
            .fill(tint)
            .frame(width: size, height: size)
            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isPlaying)
    }
}

// MARK: - Minimalist Netflix / Apple Circular Arc Spinner (Zero Clutter, Pure Smooth Rotation)

struct CinemaCircularSpinner: View {
    var size: CGFloat = 38
    var lineWidth: CGFloat = 3.0
    var tint: Color? = nil

    @State private var isSpinning = false
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let activeTint = tint ?? theme.accent

        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: lineWidth)

            Circle()
                .trim(from: 0.06, to: 0.74)
                .stroke(
                    AngularGradient(
                        stops: [
                            .init(color: activeTint.opacity(0.05), location: 0.06),
                            .init(color: activeTint.opacity(0.65), location: 0.45),
                            .init(color: activeTint, location: 0.74)
                        ],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !isSpinning else { return }
            withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                isSpinning = true
            }
        }
        .onDisappear {
            isSpinning = false
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Clean Minimalist Netflix / Apple Startup Loading Curtain (Pure Spinner + Delayed Quiet Fallback)

struct CinemaStartupCurtainView: View {
    let isLandscape: Bool
    let onSwitchServer: () -> Void
    let onRevealWeb: () -> Void

    @State private var showQuietFallbackActions = false

    var body: some View {
        ZStack {
            Color.black

            CinemaCircularSpinner(
                size: isLandscape ? 46 : 36,
                lineWidth: isLandscape ? 3.4 : 2.8
            )

            if showQuietFallbackActions {
                VStack {
                    Spacer(minLength: 0)
                    HStack(spacing: 14) {
                        Button { Haptics.tap(); onRevealWeb() } label: {
                            Text(AppStrings.t("Tampilkan Pemutar", en: "Show Player"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.78))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.95))

                        Text("·")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.32))

                        Button { Haptics.tap(); onSwitchServer() } label: {
                            Text(AppStrings.t("Ganti Server", en: "Switch Server"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.66))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                    }
                    .padding(.bottom, isLandscape ? 22 : 12)
                }
                .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .task {
            try? await Task.sleep(for: .milliseconds(3600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                showQuietFallbackActions = true
            }
        }
    }
}

// MARK: - Hidden iOS System Volume Bridge (MPVolumeView + @MainActor Slider Sync, Zero Banner Overlap)

@MainActor
final class CinemaSystemVolumeController {
    weak var volumeSlider: UISlider?
    private(set) var lastVolume: Float = AVAudioSession.sharedInstance().outputVolume

    func refreshCurrentVolume() -> Float {
        let sys = AVAudioSession.sharedInstance().outputVolume
        if sys >= 0 && sys <= 1 { lastVolume = sys }
        return lastVolume
    }

    func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        lastVolume = clamped
        guard let slider = volumeSlider else { return }
        slider.setValue(clamped, animated: false)
        slider.sendActions(for: .valueChanged)
    }
}

struct CinemaSystemVolumeBridge: UIViewRepresentable {
    let controller: CinemaSystemVolumeController

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.alpha = 0.001
        view.isUserInteractionEnabled = false
        attachSlider(from: view)
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        if controller.volumeSlider == nil {
            attachSlider(from: uiView)
        }
    }

    private func attachSlider(from volumeView: MPVolumeView) {
        for sub in volumeView.subviews {
            if let slider = sub as? UISlider {
                controller.volumeSlider = slider
                break
            }
        }
    }
}

// MARK: - Edge-Swipe-Only Vertical Meter (100% Hidden Until Actively Dragged!)

enum CinemaEdgeMeterKind: Equatable {
    case brightness
    case volume
}

struct CinemaEdgeMeterOverlay: View {
    let kind: CinemaEdgeMeterKind
    let level: CGFloat // 0.0 ... 1.0
    var isCompact: Bool = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var iconName: String {
        switch kind {
        case .brightness:
            if level < 0.30 { return "sun.min" }
            return "sun.max.fill"
        case .volume:
            if level <= 0.01 { return "speaker.slash.fill" }
            if level < 0.45 { return "speaker.wave.1.fill" }
            if level < 0.78 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        }
    }

    var body: some View {
        let _ = theme.palette
        let barHeight: CGFloat = isCompact ? 76 : 108
        let clamped = max(0, min(1, level))

        VStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: isCompact ? 13 : 15, weight: .medium))
                .foregroundStyle(.white)

            GeometryReader { g in
                ZStack(alignment: .bottom) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                    Capsule()
                        .fill(kind == .brightness ? Color.white : theme.accent)
                        .frame(height: max(4, g.size.height * clamped))
                }
            }
            .frame(width: 5, height: barHeight)

            Text("\(Int((clamped * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.88))
        }
        .padding(.vertical, 10)
        .frame(width: 42)
        .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 10, y: 3)
        .allowsHitTesting(false)
    }
}

// MARK: - YouTube-Style Curved Translucent Side Arc on Double-Tap ±10s

enum CinemaSeekArcSide: Equatable {
    case left
    case right
}

private struct CinemaCurvedSideArcShape: Shape {
    let side: CinemaSeekArcSide

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let bow = min(46, rect.width * 0.24)
        switch side {
        case .left:
            p.move(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: rect.width - bow, y: 0))
            p.addQuadCurve(
                to: CGPoint(x: rect.width - bow, y: rect.height),
                control: CGPoint(x: rect.width + bow * 0.72, y: rect.midY)
            )
            p.addLine(to: CGPoint(x: 0, y: rect.height))
            p.closeSubpath()
        case .right:
            p.move(to: CGPoint(x: rect.width, y: 0))
            p.addLine(to: CGPoint(x: bow, y: 0))
            p.addQuadCurve(
                to: CGPoint(x: bow, y: rect.height),
                control: CGPoint(x: -bow * 0.72, y: rect.midY)
            )
            p.addLine(to: CGPoint(x: rect.width, y: rect.height))
            p.closeSubpath()
        }
        return p
    }
}

struct CinemaYouTubeCurvedSeekArc: View {
    let side: CinemaSeekArcSide
    let accumulatedSeconds: Int
    let tapPoint: CGPoint
    let pulseToken: Int
    let stageSize: CGSize

    @State private var rippleScale: CGFloat = 0.25
    @State private var rippleOpacity: Double = 0.36
    @State private var chevronPhase: Int = 0

    var body: some View {
        let arcWidth = stageSize.width * 0.46
        let localTapX = side == .left ? tapPoint.x : (tapPoint.x - (stageSize.width - arcWidth))
        let clampedTap = CGPoint(
            x: max(20, min(arcWidth - 20, localTapX)),
            y: max(20, min(stageSize.height - 20, tapPoint.y))
        )

        HStack(spacing: 0) {
            if side == .right { Spacer(minLength: 0) }

            ZStack {
                CinemaCurvedSideArcShape(side: side)
                    .fill(
                        LinearGradient(
                            colors: side == .left
                                ? [Color.white.opacity(0.24), Color.white.opacity(0.11)]
                                : [Color.white.opacity(0.11), Color.white.opacity(0.24)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                // Expanding radial ripple originating from exact tap point
                Circle()
                    .fill(Color.white.opacity(rippleOpacity))
                    .frame(width: 96, height: 96)
                    .scaleEffect(rippleScale)
                    .position(clampedTap)

                VStack(spacing: 6) {
                    HStack(spacing: -2) {
                        ForEach(0..<3, id: \.self) { idx in
                            let orderedIdx = side == .right ? idx : (2 - idx)
                            let isLit = chevronPhase == orderedIdx
                            Image(systemName: side == .right ? "chevron.right" : "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(isLit ? 1.0 : 0.42))
                                .scaleEffect(isLit ? 1.14 : 0.96)
                        }
                    }

                    Text(side == .right
                         ? AppStrings.t("+\(accumulatedSeconds) detik", en: "+\(accumulatedSeconds) sec")
                         : AppStrings.t("-\(accumulatedSeconds) detik", en: "-\(accumulatedSeconds) sec"))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .shadow(color: Color.black.opacity(0.45), radius: 3, y: 1)
                }
                .offset(x: side == .left ? -10 : 10)
            }
            .frame(width: arcWidth, height: stageSize.height)
            .clipShape(CinemaCurvedSideArcShape(side: side))

            if side == .left { Spacer(minLength: 0) }
        }
        .allowsHitTesting(false)
        .task(id: pulseToken) {
            rippleScale = 0.22
            rippleOpacity = 0.40
            withAnimation(.easeOut(duration: 0.44)) {
                rippleScale = 2.4
                rippleOpacity = 0.0
            }
            for step in 0..<3 {
                withAnimation(.easeOut(duration: 0.12)) { chevronPhase = step }
                try? await Task.sleep(for: .milliseconds(95))
                if Task.isCancelled { return }
            }
            withAnimation(.easeOut(duration: 0.14)) { chevronPhase = -1 }
        }
    }
}

// MARK: - Tracking Floating Scrub Preview Card (Follows Exact Scrubber Thumb X Coordinate)

struct CinemaScrubPreviewBubble: View {
    let targetSeconds: Double
    let deltaSeconds: Double
    let subtitleLabel: String?
    let fraction: CGFloat
    let stageWidth: CGFloat

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let bubbleWidth: CGFloat = 132
        let halfW = bubbleWidth / 2
        let margin: CGFloat = 14
        let rawX = max(0, min(1, fraction)) * stageWidth
        let clampedX = max(halfW + margin, min(max(halfW + margin, stageWidth - halfW - margin), rawX))
        let pointerOffset = max(-halfW + 18, min(halfW - 18, rawX - clampedX))
        let roundedDelta = Int(deltaSeconds.rounded())
        let deltaText: String = {
            if abs(roundedDelta) < 1 { return "0s" }
            let sign = roundedDelta > 0 ? "+" : "-"
            return "\(sign)\(CinemaWatchStore.formatTimestamp(Double(abs(roundedDelta))))"
        }()

        VStack(spacing: 0) {
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Text(CinemaWatchStore.formatTimestamp(targetSeconds))
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text(deltaText)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(theme.accent)
                }

                if let subtitleLabel, !subtitleLabel.isEmpty {
                    Text(subtitleLabel)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(width: bubbleWidth)
            .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.7)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 10, y: 4)

            // Crisp downward caret aligned directly over thumb X
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 8))
                .foregroundStyle(Color.black.opacity(0.84))
                .offset(x: pointerOffset, y: -2)
        }
        .position(x: clampedX, y: 28)
        .frame(width: stageWidth, height: 58)
        .allowsHitTesting(false)
    }
}

// MARK: - Authentic Netflix Default & Customizable Native Subtitle Overlay

struct CinemaNetflixSubtitleOverlay: View {
    let cueText: String
    let style: CinemaSubtitleStyle
    let isLandscape: Bool
    let isHudVisible: Bool

    private var fontDesign: Font.Design {
        switch style.font {
        case .netflixSans: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }

    private var textColor: Color {
        switch style.color {
        case .white: return .white
        case .yellow: return Color(red: 1.0, green: 0.90, blue: 0.34)
        case .cream: return Color(red: 1.0, green: 0.96, blue: 0.86)
        }
    }

    private var fontSize: CGFloat {
        isLandscape ? style.size.landscapePoints : style.size.portraitPoints
    }

    private var bottomPadding: CGFloat {
        switch style.position {
        case .bottom:
            if isLandscape { return isHudVisible ? 98 : 22 }
            return isHudVisible ? 54 : 10
        case .raised:
            if isLandscape { return isHudVisible ? 124 : 56 }
            return isHudVisible ? 70 : 28
        case .top:
            return 0
        }
    }

    private var topPadding: CGFloat {
        guard style.position == .top else { return 0 }
        if isLandscape { return isHudVisible ? 64 : 18 }
        return isHudVisible ? 42 : 10
    }

    var body: some View {
        let trimmed = cueText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            VStack(spacing: 0) {
                if style.position != .top { Spacer(minLength: 0) }
                styledCueLabel(trimmed)
                    .padding(.horizontal, isLandscape ? 44 : 14)
                    .padding(.top, topPadding)
                    .padding(.bottom, bottomPadding)
                if style.position == .top { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.20), value: isHudVisible)
        }
    }

    @ViewBuilder
    private func styledCueLabel(_ text: String) -> some View {
        let base = Text(text)
            .font(.system(size: fontSize, weight: .medium, design: fontDesign))
            .foregroundStyle(textColor)
            .multilineTextAlignment(.center)
            .lineSpacing(2)

        switch style.background {
        case .dropShadow:
            // Authentic Netflix default: crisp white text with layered dark drop shadow, zero opaque box!
            base
                .shadow(color: Color.black.opacity(0.95), radius: 1.4, x: 0, y: 1.2)
                .shadow(color: Color.black.opacity(0.80), radius: 3.8, x: 0, y: 2.0)
        case .outline:
            base
                .shadow(color: .black, radius: 0.9, x: 1, y: 0)
                .shadow(color: .black, radius: 0.9, x: -1, y: 0)
                .shadow(color: .black, radius: 0.9, x: 0, y: 1)
                .shadow(color: .black, radius: 0.9, x: 0, y: -1)
                .shadow(color: Color.black.opacity(0.85), radius: 2.5, x: 0, y: 1.5)
        case .translucent:
            base
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        case .solidBox:
            base
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }
}

// MARK: - Inline Netflix Playback Speed Picker Strip

struct CinemaSpeedPickerBar: View {
    let activeRate: Double
    let onSelect: (Double) -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }
    private let presets: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 6) {
            ForEach(presets, id: \.self) { rate in
                let isSelected = abs(activeRate - rate) < 0.03
                let label = rate == 1.0 ? "1×" : (rate == 2.0 ? "2×" : String(format: "%.2g×", rate))
                Button {
                    Haptics.selection()
                    onSelect(rate)
                } label: {
                    Text(label)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? theme.accentInk : Color.white.opacity(0.88))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(
                            isSelected ? theme.accent : Color.white.opacity(0.10),
                            in: Capsule()
                        )
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.76), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6))
    }
}

// MARK: - Netflix Next Episode Prompt Card (#160)

struct CinemaNextEpisodePromptCard: View {
    let nextLabel: String
    let onWatchCredits: () -> Void
    let onPlayNext: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                onWatchCredits()
            } label: {
                Text(AppStrings.t("Tonton Kredit", en: "Watch Credits"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Color.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6)
                    )
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))

            Button {
                Haptics.tap()
                onPlayNext()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill").font(.system(size: 11, weight: .medium))
                    Text(nextLabel).font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(theme.accentInk)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
        }
    }
}

// MARK: - 2-Tab Audio, Track & Netflix Subtitle Style Customizer Sheet

struct CinemaAudioSubtitleSheet: View {
    @Environment(\.dismiss) private var dismiss
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private enum SheetTab: String, CaseIterable, Identifiable {
        case tracks, style
        var id: String { rawValue }
    }

    @State private var activeTab: SheetTab = .tracks

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $activeTab) {
                    Text(AppStrings.t("Audio & Track", en: "Audio & Tracks")).tag(SheetTab.tracks)
                    Text(AppStrings.t("Gaya Subtitle", en: "Subtitle Style")).tag(SheetTab.style)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)

                ScrollView {
                    if activeTab == .tracks {
                        tracksTabBody
                    } else {
                        subtitleStyleTabBody
                    }
                }
                .scrollIndicators(.hidden)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Audio & Subtitle", en: "Audio & Subtitles"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.t("Selesai", en: "Done")) {
                        Haptics.tap()
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.accent)
                }
            }
        }
    }

    private var tracksTabBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let item = cinema.activeItem, item.mediaType == .anime {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle(AppStrings.t("Audio Anime", en: "Anime Audio"))
                    HStack(spacing: 8) {
                        ForEach(AnimeAudioTrack.allCases) { track in
                            let selected = (item.animeAudio ?? .sub) == track
                            Button {
                                Haptics.selection()
                                cinema.selectEpisode(season: item.season, episode: item.episode, animeAudio: track)
                            } label: {
                                Text(track.label)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(selected ? theme.accentInk : theme.ink)
                                    .frame(maxWidth: .infinity).frame(height: 36)
                                    .background(selected ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(selected ? Color.clear : theme.separator, lineWidth: 0.5))
                            }
                            .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                        }
                    }
                }
            } else if !cinema.availableAudioTracks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle(AppStrings.t("Trek Audio", en: "Audio Tracks"))
                    VStack(spacing: 0) {
                        ForEach(Array(cinema.availableAudioTracks.enumerated()), id: \.element.id) { idx, track in
                            trackRow(
                                title: track.label,
                                subtitle: track.language.isEmpty ? nil : track.language.uppercased(),
                                isSelected: cinema.selectedAudioIndex == track.index
                            ) {
                                cinema.selectAudio(index: track.index)
                            }
                            if idx < cinema.availableAudioTracks.count - 1 {
                                Rectangle().fill(theme.separator.opacity(0.5)).frame(height: 0.5).padding(.leading, 14)
                            }
                        }
                    }
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.5))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionTitle(AppStrings.t("Subtitle", en: "Subtitles"))
                    Spacer()
                    let totalCount = cinema.availableSubtitles.count + cinema.externalSubtitles.count
                    if totalCount > 0 {
                        Text("\(totalCount) track")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(theme.mutedInk)
                    }
                }

                VStack(spacing: 0) {
                    trackRow(
                        title: AppStrings.t("Mati", en: "Off"),
                        subtitle: nil,
                        isSelected: !cinema.hasActiveSubtitle
                    ) {
                        cinema.selectSubtitle(index: -1)
                    }

                    ForEach(cinema.availableSubtitles) { track in
                        Rectangle().fill(theme.separator.opacity(0.5)).frame(height: 0.5).padding(.leading, 14)
                        trackRow(
                            title: track.label,
                            subtitle: track.language.isEmpty ? "Web" : "\(track.language.uppercased()) · Web",
                            isSelected: cinema.activeExternalSubtitleId == nil && cinema.selectedSubtitleIndex == track.index
                        ) {
                            cinema.selectSubtitle(index: track.index)
                        }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.5))

                // External OpenSubtitles v3 API Fallback Tracks (Works Even When Web Provider Has 0 Subtitles!)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        sectionTitle(AppStrings.t("Subtitle Otomatis (OpenSubtitles API)", en: "Auto Subtitles (OpenSubtitles API)"))
                        if cinema.isLoadingExternalSubtitles {
                            ProgressView().controlSize(.mini).tint(theme.mutedInk)
                        }
                    }
                    .padding(.top, 6)

                    if !cinema.externalSubtitles.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(cinema.externalSubtitles.enumerated()), id: \.element.id) { idx, track in
                                trackRow(
                                    title: track.label,
                                    subtitle: "\(track.languageCode.uppercased()) · Auto API",
                                    isSelected: cinema.activeExternalSubtitleId == track.id
                                ) {
                                    cinema.selectExternalSubtitle(track)
                                }
                                if idx < cinema.externalSubtitles.count - 1 {
                                    Rectangle().fill(theme.separator.opacity(0.5)).frame(height: 0.5).padding(.leading, 14)
                                }
                            }
                        }
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.5))

                        if cinema.activeExternalSubtitleId != nil {
                            HStack(spacing: 8) {
                                Text(AppStrings.t("Sinkronisasi", en: "Timing Sync"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(theme.secondaryInk)
                                Spacer()
                                Button { Haptics.selection(); cinema.adjustSubtitleOffset(delta: -0.25) } label: {
                                    Text("-0.25s").font(.system(size: 12, weight: .medium).monospacedDigit())
                                        .foregroundStyle(theme.ink).padding(.horizontal, 10).frame(height: 30)
                                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }.buttonStyle(CinemaQuietPressStyle(scale: 0.95))

                                Text(String(format: "%+.2fs", cinema.subtitleOffsetSec))
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(cinema.subtitleOffsetSec == 0 ? theme.secondaryInk : theme.accent)
                                    .frame(minWidth: 48)
                                    .onTapGesture { Haptics.selection(); cinema.resetSubtitleOffset() }

                                Button { Haptics.selection(); cinema.adjustSubtitleOffset(delta: 0.25) } label: {
                                    Text("+0.25s").font(.system(size: 12, weight: .medium).monospacedDigit())
                                        .foregroundStyle(theme.ink).padding(.horizontal, 10).frame(height: 30)
                                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }.buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                        }
                    } else if !cinema.isLoadingExternalSubtitles {
                        Text(AppStrings.t("Subtitle API belum tersedia untuk episode ini.", en: "External API subtitles unavailable for this episode."))
                            .font(.system(size: 12))
                            .foregroundStyle(theme.mutedInk)
                    }
                }

                if cinema.availableSubtitles.isEmpty && cinema.externalSubtitles.isEmpty && !cinema.isLoadingExternalSubtitles {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AppStrings.t(
                            "Jika subtitle hanya ada di menu bawaan server, buka mode Kontrol Web sementara.",
                            en: "If captions only live inside the server's web menu, switch to Web Controls briefly."
                        ))
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInk)
                        .lineSpacing(2.5)

                        Button {
                            Haptics.tap()
                            if !cinema.showWebControlsFallback { cinema.toggleWebControlsFallback() }
                            dismiss()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "globe").font(.system(size: 12, weight: .medium))
                                Text(AppStrings.t("Buka Kontrol Web", en: "Open Web Controls"))
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 28)
    }

    private var subtitleStyleTabBody: some View {
        let style = cinema.subtitleStyle
        return VStack(alignment: .leading, spacing: 16) {
            // Live Netflix-Style Cinema Preview Box
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.10, blue: 0.16), Color(red: 0.16, green: 0.12, blue: 0.18), Color.black],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                CinemaNetflixSubtitleOverlay(
                    cueText: AppStrings.t("Kita nonton bareng malam ini,\nbiar makin seru.", en: "Let's watch together tonight,\nit'll be even better."),
                    style: style,
                    isLandscape: false,
                    isHudVisible: false
                )
            }
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6)
            )

            styleOptionRow(title: "Font", items: CinemaSubtitleFont.allCases, selected: style.font, label: \.label) { next in
                var s = style; s.font = next; cinema.updateSubtitleStyle(s)
            }
            styleOptionRow(title: AppStrings.t("Ukuran", en: "Size"), items: CinemaSubtitleSize.allCases, selected: style.size, label: \.label) { next in
                var s = style; s.size = next; cinema.updateSubtitleStyle(s)
            }
            styleOptionRow(title: AppStrings.t("Warna", en: "Color"), items: CinemaSubtitleColor.allCases, selected: style.color, label: \.label) { next in
                var s = style; s.color = next; cinema.updateSubtitleStyle(s)
            }
            styleOptionRow(title: AppStrings.t("Latar Belakang", en: "Background"), items: CinemaSubtitleBackground.allCases, selected: style.background, label: \.label) { next in
                var s = style; s.background = next; cinema.updateSubtitleStyle(s)
            }
            styleOptionRow(title: AppStrings.t("Posisi", en: "Position"), items: CinemaSubtitlePosition.allCases, selected: style.position, label: \.label) { next in
                var s = style; s.position = next; cinema.updateSubtitleStyle(s)
            }

            if style != .netflixDefault {
                Button {
                    Haptics.tap()
                    cinema.updateSubtitleStyle(.netflixDefault)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 12, weight: .medium))
                        Text(AppStrings.t("Reset Default Netflix", en: "Reset to Netflix Default"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(theme.accent)
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.97))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 28)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(theme.secondaryInk)
    }

    private func trackRow(title: String, subtitle: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? theme.accent : theme.ink)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.mutedInk)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func styleOptionRow<T: Identifiable & Equatable>(
        title: String,
        items: [T],
        selected: T,
        label: KeyPath<T, String>,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        let active = item == selected
                        Button {
                            Haptics.selection()
                            onSelect(item)
                        } label: {
                            Text(item[keyPath: label])
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(active ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.5))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                    }
                }
            }
        }
    }
}
