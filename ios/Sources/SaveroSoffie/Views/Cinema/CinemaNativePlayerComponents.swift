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

// MARK: - Editorial HD Per-Episode Backdrop Startup Curtain (Zero Clutter, Delayed Borderless Failover)

struct CinemaStartupCurtainView: View {
    let isLandscape: Bool
    let onSwitchServer: () -> Void
    let onRevealWeb: () -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private var eyebrowText: String? {
        guard let item = cinema.activeItem else { return nil }
        switch item.mediaType {
        case .movie: return cinema.activeProvider.displayName
        case .tv: return "S\(item.season) E\(item.episode) · \(cinema.activeProvider.displayName)"
        case .anime: return "Ep \(item.episode) · \(cinema.activeProvider.displayName)"
        }
    }

    var body: some View {
        let _ = theme.palette
        let accent = cinema.effectivePlayerAccentColor

        ZStack {
            Color.black

            // Per-Episode HD Backdrop Still with subtle atmospheric vignette
            if let stillURL = cinema.activeEpisodeStillURL {
                CachedRemoteImage(url: stillURL, maxPixelSize: isLandscape ? 960 : 640) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Color.black
                }
                .opacity(0.36)
                .clipped()
                .allowsHitTesting(false)
            }

            LinearGradient(
                colors: [Color.black.opacity(0.55), Color.black.opacity(0.74), Color.black.opacity(0.92)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(spacing: isLandscape ? 14 : 10) {
                if let title = cinema.activeItem?.title, !title.isEmpty {
                    VStack(spacing: 3) {
                        if let eye = eyebrowText {
                            Text(eye)
                                .font(.system(size: isLandscape ? 11.5 : 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.68))
                        }
                        Text(title)
                            .font(.system(size: isLandscape ? 17 : 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 20)
                }

                if cinema.needsUserTapToStart {
                    Button {
                        Haptics.tap()
                        cinema.triggerManualPlayKickstart()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill").font(.system(size: 13, weight: .semibold))
                            Text(AppStrings.t("Ketuk untuk Memutar", en: "Tap to Play"))
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18).frame(height: 38)
                        .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                } else {
                    CinemaCircularSpinner(
                        size: isLandscape ? 40 : 32,
                        lineWidth: isLandscape ? 3.2 : 2.6,
                        tint: accent
                    )
                }

                if let blocked = cinema.providerBlockedMessage {
                    Text(blocked)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                if cinema.startupSlowWarning {
                    HStack(spacing: 10) {
                        if let nextServer = cinema.nextFailoverProvider {
                            Button {
                                Haptics.tap()
                                cinema.failoverNextProvider()
                            } label: {
                                Text(AppStrings.t("Server melambat · Pindah ke \(nextServer.displayName)", en: "Slow server · Switch to \(nextServer.displayName)"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 32)
                                    .background(Color.white.opacity(0.16), in: Capsule())
                            }
                            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                        }

                        Button { Haptics.tap(); onRevealWeb() } label: {
                            Text(AppStrings.t("Kontrol Web", en: "Web Controls"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.72))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Centered Buffering Indicator + Delayed Below-Center Borderless Server Switch Pill

struct CinemaCenterBufferingView: View {
    let isLandscape: Bool
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    var body: some View {
        VStack(spacing: 12) {
            CinemaCircularSpinner(
                size: isLandscape ? 44 : 34,
                lineWidth: isLandscape ? 3.2 : 2.8,
                tint: cinema.effectivePlayerAccentColor
            )
            if cinema.bufferingSlowWarning, let nextServer = cinema.nextFailoverProvider {
                Button {
                    Haptics.tap()
                    cinema.failoverNextProvider()
                } label: {
                    Text(AppStrings.t("Buffering lama · Pindah ke \(nextServer.displayName)", en: "Slow buffering · Switch to \(nextServer.displayName)"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 30)
                        .background(Color.black.opacity(0.68), in: Capsule())
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
    }
}

// MARK: - Netflix-Style Smooth Left-to-Right White Fill Skip Button (Lewati Rekap / Intro / Cuplikan)

struct CinemaSkipSegmentButton: View {
    let prompt: ActiveSkipPrompt
    let onSkip: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            onSkip()
        } label: {
            let fillFrac = CGFloat(min(1, max(0, prompt.progressFraction)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.72))

                GeometryReader { geo in
                    Capsule()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: max(0, geo.size.width * fillFrac))
                        .animation(.linear(duration: 0.45), value: fillFrac)
                }
                .clipShape(Capsule())

                HStack(spacing: 6) {
                    Text(prompt.label)
                        .font(.system(size: 12.5, weight: .semibold))
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(fillFrac > 0.45 ? Color.black : Color.white)
                .padding(.horizontal, 14)
                .frame(height: 34)
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: 34)
            .shadow(color: Color.black.opacity(0.45), radius: 8, y: 2)
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
    }
}

// MARK: - Springy-Bouncy Compact Subtitle Sync Status Pill (Checkmark at Rest -> Expands on Tap / Syncing)

struct CinemaSyncHudPill: View {
    let onTapOpenSync: () -> Void
    @State private var isExpanded = false
    @State private var collapseTask: Task<Void, Never>?

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    private var shouldShowExpanded: Bool {
        isExpanded || cinema.isAISyncBusy
    }

    var body: some View {
        let hasSyncState = cinema.isAISyncBusy || cinema.aiSyncLocked || abs(cinema.subtitleOffsetSec) >= 0.05 || cinema.activeCloudSubSync != nil
        if hasSyncState {
            Button {
                Haptics.selection()
                if isExpanded && !cinema.isAISyncBusy {
                    onTapOpenSync()
                } else {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.66)) {
                        isExpanded = true
                    }
                    scheduleAutoCollapse()
                }
            } label: {
                HStack(spacing: 6) {
                    if cinema.isAISyncBusy {
                        ProgressView().controlSize(.mini).tint(.white)
                    } else {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(red: 0.34, green: 0.88, blue: 0.56))
                    }

                    if shouldShowExpanded {
                        Text(expandedLabel)
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .padding(.horizontal, shouldShowExpanded ? 11 : 9)
                .frame(height: 28)
                .background(Color.black.opacity(0.68), in: Capsule())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
            .animation(.spring(response: 0.34, dampingFraction: 0.66), value: shouldShowExpanded)
            .onChange(of: cinema.aiSyncLocked) { _, locked in
                if locked {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.66)) { isExpanded = true }
                    scheduleAutoCollapse()
                }
            }
            .onDisappear { collapseTask?.cancel() }
        }
    }

    private var expandedLabel: String {
        if cinema.isAISyncBusy {
            return "\(cinema.aiSyncStatus) \(cinema.aiSyncPct)%"
        }
        let off = CinemaSubtitleSyncHelper.formatOffsetSigned(cinema.subtitleOffsetSec)
        if let lang = cinema.aiSyncDetectedLang, !lang.isEmpty {
            return "Sinkron \(lang.uppercased()) · \(off)"
        }
        return "Sinkron · \(off)"
    }

    private func scheduleAutoCollapse() {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2800))
            guard !Task.isCancelled, !cinema.isAISyncBusy else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                isExpanded = false
            }
        }
    }
}

// MARK: - Watch Party Partner Buffering Pill ("Menunggu [Partner] buffering…" + "Lanjut Sendiri")

struct CinemaWatchPartyBufferingPill: View {
    let partnerName: String
    let onResumeSolo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.mini).tint(.white)
            Text(AppStrings.t("Menunggu \(partnerName) buffering…", en: "Waiting for \(partnerName) buffering…"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            Button {
                Haptics.tap()
                onResumeSolo()
            } label: {
                Text(AppStrings.t("Lanjut Sendiri", en: "Resume Solo"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Color.black.opacity(0.76), in: Capsule())
        .shadow(color: Color.black.opacity(0.42), radius: 8, y: 2)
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

// MARK: - Authentic Netflix Default & Customizable Native Subtitle Overlay (Supports Double Subtitles!)

struct CinemaNetflixSubtitleOverlay: View {
    let cueText: String
    var secondaryCueText: String = ""
    var secondaryPosition: SecondarySubtitlePosition = .topCenter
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
        if isLandscape { return isHudVisible ? 64 : 18 }
        return isHudVisible ? 42 : 10
    }

    var body: some View {
        let primaryTrimmed = cueText.trimmingCharacters(in: .whitespacesAndNewlines)
        let secondaryTrimmed = secondaryCueText.trimmingCharacters(in: .whitespacesAndNewlines)

        if !primaryTrimmed.isEmpty || !secondaryTrimmed.isEmpty {
            VStack(spacing: 4) {
                if !secondaryTrimmed.isEmpty && secondaryPosition == .topCenter {
                    styledCueLabel(secondaryTrimmed, overrideColor: Color(red: 1.0, green: 0.91, blue: 0.56), scale: 0.88)
                        .padding(.horizontal, isLandscape ? 44 : 14)
                        .padding(.top, topPadding)
                }

                if style.position != .top { Spacer(minLength: 0) }

                if !secondaryTrimmed.isEmpty && secondaryPosition == .stackedAbovePrimary {
                    styledCueLabel(secondaryTrimmed, overrideColor: Color(red: 1.0, green: 0.91, blue: 0.56), scale: 0.86)
                        .padding(.horizontal, isLandscape ? 44 : 14)
                }

                if !primaryTrimmed.isEmpty {
                    styledCueLabel(primaryTrimmed, overrideColor: nil, scale: 1.0)
                        .padding(.horizontal, isLandscape ? 44 : 14)
                        .padding(.top, style.position == .top ? topPadding : 0)
                        .padding(.bottom, bottomPadding)
                } else if !secondaryTrimmed.isEmpty && secondaryPosition == .stackedAbovePrimary {
                    Spacer().frame(height: bottomPadding)
                }

                if style.position == .top { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.20), value: isHudVisible)
        }
    }

    @ViewBuilder
    private func styledCueLabel(_ text: String, overrideColor: Color?, scale: CGFloat) -> some View {
        let base = Text(text)
            .font(.system(size: fontSize * scale, weight: .medium, design: fontDesign))
            .foregroundStyle(overrideColor ?? textColor)
            .multilineTextAlignment(.center)
            .lineSpacing(2)

        switch style.background {
        case .dropShadow:
            // Authentic Netflix default: crisp text with layered dark drop shadow, zero opaque box!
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

// MARK: - Netflix Next Episode Prompt Card with Smooth White-Fill Countdown

struct CinemaNextEpisodePromptCard: View {
    let nextLabel: String
    var countdownSec: Int? = nil
    let onWatchCredits: () -> Void
    let onPlayNext: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let fillFrac: CGFloat = countdownSec.map { CGFloat(max(0, min(5, 5 - $0))) / 5.0 } ?? 1.0

        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                onWatchCredits()
            } label: {
                Text(countdownSec != nil ? AppStrings.t("Batal", en: "Cancel") : AppStrings.t("Tonton Kredit", en: "Watch Credits"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Color.black.opacity(0.74), in: Capsule())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))

            Button {
                Haptics.tap()
                onPlayNext()
            } label: {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.74))
                    GeometryReader { geo in
                        Capsule()
                            .fill(Color.white)
                            .frame(width: geo.size.width * fillFrac)
                            .animation(.linear(duration: 0.95), value: fillFrac)
                    }
                    .clipShape(Capsule())

                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.system(size: 11, weight: .semibold))
                        Text(countdownSec.map { "\(nextLabel) (\($0)d)" } ?? nextLabel)
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(fillFrac > 0.45 ? Color.black : Color.white)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                }
                .fixedSize(horizontal: true, vertical: false)
                .frame(height: 36)
                .shadow(color: Color.black.opacity(0.45), radius: 8, y: 2)
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
        }
    }
}

// MARK: - Compact 3-Tab Subtitle Sheet (Subtitle | Sinkronisasi Zero-Confusion | Tampilan)

struct CinemaAudioSubtitleSheet: View {
    @Environment(\.dismiss) private var dismiss
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            CinemaSubtitleHubContent(onDismiss: { dismiss() })
                .background(theme.canvas.ignoresSafeArea())
                .navigationTitle(AppStrings.t("Subtitle & Sinkronisasi", en: "Subtitles & Sync"))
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
}
