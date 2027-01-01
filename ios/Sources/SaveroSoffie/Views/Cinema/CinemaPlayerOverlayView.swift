import SwiftUI
import UIKit

// MARK: - Hybrid Netflix + YouTube + Infuse Native iOS Player (Shallow Type Tree -> Zero Landscape Stack Overflow!)

struct CinemaPlayerOverlayView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var containerSize: CGSize = UIScreen.main.bounds.size

    // HUD & Sheet States
    @State private var isHudVisible = true
    @State private var showSpeedBar = false
    @State private var showLandscapeReactions = false
    @State private var isScreenLocked = false
    @State private var showUnlockHint = false
    @State private var showLandscapeEpisodeDrawer = false
    @State private var showLandscapeCommentsDrawer = false
    @State private var showSourceSheet = false
    @State private var showAudioSubtitleSheet = false
    @State private var showSettingsSheet = false

    // Background-Loading Curtain State
    @State private var isStartupCurtainDismissed = false
    @State private var startupCurtainTask: Task<Void, Never>?

    // Gesture States (Edge-Only Meters, YouTube Curved Seek Arc, Tracking Scrub Bubble, YouTube Swipe-Down Mini-Player)
    @State private var volumeController = CinemaSystemVolumeController()
    @State private var activeMeterKind: CinemaEdgeMeterKind? = nil
    @State private var activeMeterLevel: CGFloat = 0.5
    @State private var activeSeekArcSide: CinemaSeekArcSide? = nil
    @State private var activeSeekArcSeconds: Int = 10
    @State private var activeSeekArcPoint: CGPoint = .zero
    @State private var seekArcPulseToken: Int = 0
    @State private var isScrubbingTimeline = false
    @State private var scrubPreviewSeconds: Double = 0
    @State private var scrubStartSeconds: Double = 0
    @State private var scrubThumbFraction: CGFloat = 0

    // YouTube-Style Swipe-Down Mini-Player State
    @State private var minimizeDragY: CGFloat = 0
    @State private var miniCornerRight: Bool = true
    @State private var miniCornerBottom: Bool = true
    @State private var miniDragTranslation: CGSize = .zero
    @State private var showMiniControls: Bool = true
    @State private var miniControlsHideTask: Task<Void, Never>?

    // Internal Drag Axis & Gesture Timers
    private enum DragAxis { case undecided, horizontalScrub, leftBrightness, rightVolume, portraitMinimize }
    @State private var activeDragAxis: DragAxis = .undecided
    @State private var dragStartValue: CGFloat = 0
    @State private var lastTapTime: Date = .distantPast
    @State private var lastTapLocation: CGPoint = .zero
    @State private var singleTapTask: Task<Void, Never>?
    @State private var seekArcHideTask: Task<Void, Never>?
    @State private var meterHideTask: Task<Void, Never>?
    @State private var hudHideTask: Task<Void, Never>?
    @State private var unlockHintTask: Task<Void, Never>?

    private var nativeControlsEngaged: Bool {
        cinema.isVideoElementReady && !cinema.showWebControlsFallback
    }

    private var isLandscape: Bool {
        verticalSizeClass == .compact || containerSize.width > containerSize.height + 24
    }

    private var activeMediaBadge: String? {
        guard let item = cinema.activeItem else { return nil }
        switch item.mediaType {
        case .movie: return AppStrings.t("Film", en: "Movie")
        case .tv: return "S\(item.season):E\(item.episode)"
        case .anime: return "Ep \(item.episode) \((item.animeAudio ?? .sub).label)"
        }
    }

    var body: some View {
        let _ = theme.palette
        let minimized = cinema.isMinimized
        let safeW = max(320, containerSize.width)
        let safeH = max(320, containerSize.height)
        let portraitStageHeight = min(safeW * 9.0 / 16.0, safeH * 0.42)
        let miniW: CGFloat = min(204, max(168, safeW * 0.48))
        let miniH: CGFloat = miniW * 9.0 / 16.0
        let landscapeSplitOpen = !minimized && isLandscape && showLandscapeCommentsDrawer && !isScreenLocked && !showLandscapeEpisodeDrawer
        let landscapeChatWidth: CGFloat = min(316, max(268, safeW * 0.36))
        let stageSize = minimized
            ? CGSize(width: miniW, height: miniH)
            : (isLandscape
                ? CGSize(width: landscapeSplitOpen ? max(280, safeW - landscapeChatWidth) : safeW, height: safeH)
                : CGSize(width: safeW, height: portraitStageHeight))
        let miniBase = resolvedMiniOrigin(safeW: safeW, safeH: safeH, miniW: miniW, miniH: miniH)

        ZStack(alignment: minimized ? .topLeading : .center) {
            if !minimized {
                (isLandscape ? Color.black : theme.canvas)
                    .ignoresSafeArea()
                    .opacity(max(0.0, 1.0 - Double(minimizeDragY / 260.0)))
            }

            CinemaSystemVolumeBridge(controller: volumeController)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                if !minimized && !isLandscape {
                    CinemaPortraitHeaderBarView(
                        mediaBadge: activeMediaBadge,
                        onOpenSourceSheet: { showSourceSheet = true }
                    )
                    .gesture(portraitHeaderSwipeDownGesture)
                }

                // Zero-Crop Landscape Split HStack: when Live Chat/Comments drawer opens in Landscape,
                // video shrinks cleanly side-by-side (Left or Right anchor) instead of being covered!
                HStack(spacing: 0) {
                    if landscapeSplitOpen && cinema.liveChatAnchor == .left {
                        CinemaLandscapeCommentsDrawerView(
                            isSideSplit: true,
                            onClose: {
                                withAnimation(.easeOut(duration: 0.22)) { showLandscapeCommentsDrawer = false }
                                revealHud()
                            }
                        )
                        .frame(width: landscapeChatWidth)
                        .frame(maxHeight: .infinity)
                    }

                    // Single persistent stage at fixed structural slot — rotating OR minimizing NEVER recreates WKWebView.
                    playerBoxStage(stageSize: stageSize, isMinimized: minimized)
                        .id("savero-cinema-stage")
                        .frame(width: minimized ? miniW : nil)
                        .frame(maxWidth: minimized ? nil : .infinity)
                        .frame(height: minimized ? miniH : (isLandscape ? nil : portraitStageHeight))
                        .frame(maxHeight: (!minimized && isLandscape) ? .infinity : nil)
                        .clipShape(RoundedRectangle(cornerRadius: minimized ? 12 : (minimizeDragY > 2 ? 12 : 0), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: minimized ? 12 : 0, style: .continuous)
                                .strokeBorder(Color.white.opacity(minimized ? 0.18 : 0), lineWidth: 0.7)
                        )
                        .shadow(color: Color.black.opacity(minimized ? 0.36 : 0), radius: minimized ? 14 : 0, y: minimized ? 6 : 0)

                    if landscapeSplitOpen && cinema.liveChatAnchor != .left {
                        CinemaLandscapeCommentsDrawerView(
                            isSideSplit: true,
                            onClose: {
                                withAnimation(.easeOut(duration: 0.22)) { showLandscapeCommentsDrawer = false }
                                revealHud()
                            }
                        )
                        .frame(width: landscapeChatWidth)
                        .frame(maxHeight: .infinity)
                    }
                }
                .animation(.easeOut(duration: 0.22), value: landscapeSplitOpen)

                if !minimized && !isLandscape {
                    CinemaWatchPageControlsView(onOpenSourceSheet: { showSourceSheet = true })
                        .opacity(max(0.0, 1.0 - Double(minimizeDragY / 160.0)))
                }
            }
            .frame(maxWidth: minimized ? nil : .infinity, maxHeight: minimized ? nil : .infinity, alignment: .top)
            .scaleEffect(minimized ? 1.0 : max(0.86, 1.0 - (minimizeDragY / 1500.0)), anchor: .top)
            .offset(
                x: minimized ? miniBase.x + miniDragTranslation.width : 0,
                y: minimized ? miniBase.y + miniDragTranslation.height : minimizeDragY
            )
            .gesture(minimized ? miniPlayerDragGesture(safeW: safeW, safeH: safeH, miniW: miniW, miniH: miniH) : nil)
            .ignoresSafeArea(edges: (!minimized && isLandscape) ? .all : [])

            if !minimized && isLandscape {
                landscapeModalOverlay
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: minimized ? .topLeading : .center)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
            guard newSize.width > 100 && newSize.height > 100 else { return }
            if abs(newSize.width - containerSize.width) > 1 || abs(newSize.height - containerSize.height) > 1 {
                containerSize = newSize
            }
        }
        .statusBarHidden(!minimized && isLandscape)
        .persistentSystemOverlays((!minimized && isLandscape) ? .hidden : .automatic)
        .onChange(of: cinema.isMinimized) { _, nowMin in
            minimizeDragY = 0
            miniDragTranslation = .zero
            if nowMin {
                showSpeedBar = false
                showLandscapeReactions = false
                showLandscapeEpisodeDrawer = false
                showLandscapeCommentsDrawer = false
                isScreenLocked = false
                revealMiniControlsTemporarily()
            } else {
                miniControlsHideTask?.cancel()
                revealHud()
            }
            scheduleViewportResync()
        }
        .onChange(of: isLandscape) { _, nowLandscape in
            showLandscapeReactions = false
            showLandscapeEpisodeDrawer = false
            showLandscapeCommentsDrawer = false
            showSpeedBar = false
            isScreenLocked = false
            showUnlockHint = false
            if nowLandscape { revealHud() } else { hudHideTask?.cancel(); isHudVisible = true }
            scheduleViewportResync()
        }
        .onChange(of: showSourceSheet) { _, isOpen in if !isOpen && isLandscape { scheduleHudAutoHide() } }
        .onChange(of: showAudioSubtitleSheet) { _, isOpen in if !isOpen && isLandscape { scheduleHudAutoHide() } }
        .onChange(of: showSettingsSheet) { _, isOpen in if !isOpen && isLandscape { scheduleHudAutoHide() } }
        .onChange(of: cinema.isVideoElementReady) { _, ready in
            if ready && !cinema.showWebControlsFallback {
                startupCurtainTask?.cancel()
                revealHud()
            }
        }
        .onChange(of: cinema.currentEmbedURL) { _, _ in resetStartupCurtain() }
        .onAppear {
            AppOrientationController.shared.setCinemaLandscapeAllowed(true)
            resetStartupCurtain()
        }
        .onDisappear {
            cancelAllGestureTasks()
            AppOrientationController.shared.setCinemaLandscapeAllowed(false)
        }
        .sheet(isPresented: $showSourceSheet) {
            CinemaSourcePickerSheet().presentationDetents([.medium, .large]).applyAppTheme()
        }
        .sheet(isPresented: $showAudioSubtitleSheet) {
            CinemaAudioSubtitleSheet().presentationDetents([.medium, .large]).applyAppTheme()
        }
        .sheet(isPresented: $showSettingsSheet) {
            CinemaPlayerSettingsSheet().presentationDetents([.medium, .large]).applyAppTheme()
        }
    }

    // MARK: - Landscape Fullscreen Overlays (Concrete Leaf Views)

    @ViewBuilder
    private var landscapeModalOverlay: some View {
        if isScreenLocked {
            CinemaLandscapeLockShieldView(
                isScreenLocked: $isScreenLocked,
                showUnlockHint: $showUnlockHint,
                onTapBackground: { scheduleUnlockHintAutoHide() },
                onUnlock: {
                    unlockHintTask?.cancel()
                    withAnimation(.easeOut(duration: 0.20)) { isScreenLocked = false; showUnlockHint = false }
                    revealHud()
                }
            )
        } else if showLandscapeEpisodeDrawer {
            CinemaLandscapeEpisodeDrawer(
                onClose: {
                    withAnimation(.easeOut(duration: 0.20)) { showLandscapeEpisodeDrawer = false }
                    revealHud()
                }
            )
            .transition(.opacity)
        }
    }

    // MARK: - Persistent Unified 16:9 / Fullscreen / Mini-Player Cinema Stage

    private func playerBoxStage(stageSize: CGSize, isMinimized: Bool) -> some View {
        ZStack {
            Color.black

            if let url = cinema.currentEmbedURL {
                CinemaEmbedWebView(url: url, provider: cinema.activeProvider, controller: cinema.webController)
                    .allowsHitTesting(!isMinimized)
            } else {
                CinemaCircularSpinner(size: isMinimized ? 22 : (isLandscape ? 44 : 34), lineWidth: isMinimized ? 2.2 : (isLandscape ? 3.2 : 2.8))
            }

            if !isMinimized {
                CinemaLiveSubtitleCueHost(
                    isLandscape: isLandscape,
                    isHudVisible: isHudVisible && nativeControlsEngaged
                )
            }

            if isMinimized {
                miniPlayerOverlay
            } else {
                if nativeControlsEngaged && !(isLandscape && (isScreenLocked || showLandscapeEpisodeDrawer || showLandscapeCommentsDrawer)) {
                    gestureCanvas(stageSize: stageSize)
                }

                stageTransientOverlays(stageSize: stageSize)

                stageChromeAndCurtainLayer(stageSize: stageSize)
            }
        }
        .contentShape(Rectangle())
        .clipped()
        .animation(.easeOut(duration: 0.20), value: isHudVisible)
        .animation(.easeOut(duration: 0.20), value: showMiniControls)
        .animation(.easeOut(duration: 0.28), value: cinema.isVideoElementReady)
        .animation(.easeOut(duration: 0.24), value: isStartupCurtainDismissed)
        .animation(.easeOut(duration: 0.16), value: activeMeterKind)
        .animation(.easeOut(duration: 0.16), value: activeSeekArcSide)
        .animation(.easeOut(duration: 0.18), value: cinema.statusToast)
        .animation(.easeOut(duration: 0.16), value: cinema.isTemp2xActive)
        .animation(.easeOut(duration: 0.20), value: showSpeedBar)
    }

    private var miniPlayerOverlay: some View {
        let frac: CGFloat = cinema.localDurationSec > 1
            ? CGFloat(min(1, max(0, cinema.localPositionSec / cinema.localDurationSec)))
            : 0
        return ZStack {
            Color.black.opacity(showMiniControls ? 0.38 : 0.001)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    Haptics.tap()
                    cinema.expandPlayer()
                }
                .onTapGesture(count: 1) {
                    if showMiniControls {
                        miniControlsHideTask?.cancel()
                        withAnimation(.easeOut(duration: 0.18)) { showMiniControls = false }
                    } else {
                        revealMiniControlsTemporarily()
                    }
                }

            if showMiniControls {
                VStack(spacing: 0) {
                    HStack {
                        Button {
                            Haptics.tap()
                            cinema.expandPlayer()
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color.black.opacity(0.54), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AppStrings.t("Perbesar pemutar", en: "Expand player"))

                        Spacer(minLength: 4)

                        Button {
                            Haptics.tap()
                            cinema.closePlayer()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color.black.opacity(0.54), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AppStrings.t("Tutup pemutar", en: "Close player"))
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 6)

                    Spacer(minLength: 0)
                }

                Button {
                    Haptics.tap()
                    cinema.togglePlayPause()
                    revealMiniControlsTemporarily()
                } label: {
                    Image(systemName: cinema.localIsPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                        .frame(width: 38, height: 38)
                        .background(Color.black.opacity(0.58), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cinema.localIsPlaying ? AppStrings.t("Jeda", en: "Pause") : AppStrings.t("Putar", en: "Play"))
            }

            // Thin YouTube-style bottom progress hairline
            VStack {
                Spacer(minLength: 0)
                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.24))
                        Rectangle()
                            .fill(theme.accent)
                            .frame(width: barGeo.size.width * frac)
                    }
                }
                .frame(height: 2.5)
            }
            .allowsHitTesting(false)
        }
    }

    private func resolvedMiniOrigin(safeW: CGFloat, safeH: CGFloat, miniW: CGFloat, miniH: CGFloat) -> CGPoint {
        let edgePad: CGFloat = 12
        let topPad: CGFloat = 60
        let hasMusicBar = MusicPlayerEngine.shared.hasActiveTrack
        let bottomPad: CGFloat = hasMusicBar ? 152 : 94
        let x = miniCornerRight ? max(edgePad, safeW - miniW - edgePad) : edgePad
        let y = miniCornerBottom ? max(topPad, safeH - miniH - bottomPad) : topPad
        return CGPoint(x: x, y: y)
    }

    private var portraitHeaderSwipeDownGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !isLandscape, !cinema.isMinimized else { return }
                if value.translation.height > 0 {
                    minimizeDragY = min(280, value.translation.height)
                }
            }
            .onEnded { value in
                guard !isLandscape, !cinema.isMinimized else { return }
                if value.translation.height > 76 || value.predictedEndTranslation.height > 140 {
                    Haptics.tap()
                    minimizeDragY = 0
                    cinema.minimizePlayer()
                } else {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                        minimizeDragY = 0
                    }
                }
            }
    }

    private func miniPlayerDragGesture(safeW: CGFloat, safeH: CGFloat, miniW: CGFloat, miniH: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                miniDragTranslation = value.translation
            }
            .onEnded { value in
                let base = resolvedMiniOrigin(safeW: safeW, safeH: safeH, miniW: miniW, miniH: miniH)
                let endCenterX = base.x + miniW * 0.5 + value.predictedEndTranslation.width * 0.45
                let endCenterY = base.y + miniH * 0.5 + value.predictedEndTranslation.height * 0.45

                // Swiping up strongly expands back to full player (YouTube feel!)
                if miniCornerBottom && value.translation.height < -130 && abs(value.translation.width) < 90 {
                    Haptics.tap()
                    miniDragTranslation = .zero
                    cinema.expandPlayer()
                    return
                }
                // Swiping far below bottom closes mini-player cleanly
                if miniCornerBottom && value.translation.height > 110 && abs(value.translation.width) < 90 {
                    Haptics.tap()
                    miniDragTranslation = .zero
                    cinema.closePlayer()
                    return
                }

                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                    miniCornerRight = endCenterX >= safeW * 0.5
                    miniCornerBottom = endCenterY >= safeH * 0.48
                    miniDragTranslation = .zero
                }
            }
    }

    private func revealMiniControlsTemporarily() {
        miniControlsHideTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) { showMiniControls = true }
        miniControlsHideTask = Task {
            try? await Task.sleep(for: .milliseconds(3200))
            guard !Task.isCancelled, cinema.isMinimized, cinema.localIsPlaying else { return }
            withAnimation(.easeOut(duration: 0.22)) { showMiniControls = false }
        }
    }

    @ViewBuilder
    private func stageTransientOverlays(stageSize: CGSize) -> some View {
        if let side = activeSeekArcSide {
            CinemaYouTubeCurvedSeekArc(
                side: side,
                accumulatedSeconds: activeSeekArcSeconds,
                tapPoint: activeSeekArcPoint,
                pulseToken: seekArcPulseToken,
                stageSize: stageSize
            )
            .transition(.opacity)
        }

        if let meterKind = activeMeterKind {
            HStack {
                if meterKind == .volume { Spacer(minLength: 0) }
                CinemaEdgeMeterOverlay(kind: meterKind, level: activeMeterLevel, isCompact: !isLandscape)
                    .padding(.horizontal, isLandscape ? 24 : 12)
                if meterKind == .brightness { Spacer(minLength: 0) }
            }
            .transition(.opacity)
        }

        if cinema.isTemp2xActive {
            VStack {
                HStack(spacing: 6) {
                    Image(systemName: "forward.fill").font(.system(size: 11, weight: .medium))
                    Text(AppStrings.t("2× Kecepatan", en: "2× Speed"))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.black.opacity(0.76), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.6))
                .padding(.top, isLandscape ? 20 : 12)
                Spacer(minLength: 0)
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }

        if !ThermalGuard.shared.isCritical && !cinema.floatingReactions.isEmpty {
            GeometryReader { geo in
                ForEach(cinema.floatingReactions) { CinemaFloatingReactionBubble(reaction: $0, containerSize: geo.size) }
            }
            .allowsHitTesting(false)
        }

        CinemaDanmakuStageOverlayView(stageSize: stageSize)
    }

    @ViewBuilder
    private func stageChromeAndCurtainLayer(stageSize: CGSize) -> some View {
        if nativeControlsEngaged {
            if !(isLandscape && (isScreenLocked || showLandscapeEpisodeDrawer || showLandscapeCommentsDrawer)),
               (isHudVisible || isScrubbingTimeline) {
                nativeNetflixHud(stageSize: stageSize)
                    .transition(.opacity)
            }
        } else {
            CinemaPassthroughCornerChromeView(
                isLandscape: isLandscape,
                onOpenSourceSheet: { showSourceSheet = true },
                onEnterLandscape: { enterLandscapeMode() },
                onExitLandscape: { exitLandscapeMode() }
            )
        }

        // Skip Recap / Intro / Preview Floating Fill Button (Always crisp above bottom controls!)
        if let skipPrompt = cinema.activeSkipPrompt, cinema.isVideoElementReady,
           !(isLandscape && (isScreenLocked || showLandscapeEpisodeDrawer || showLandscapeCommentsDrawer)) {
            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    CinemaSkipSegmentButton(prompt: skipPrompt) {
                        cinema.skipActiveSegment()
                    }
                }
                .padding(.horizontal, isLandscape ? 24 : 12)
                .padding(.bottom, isLandscape ? (isHudVisible ? 98 : 22) : (isHudVisible ? 56 : 12))
            }
            .transition(.opacity.combined(with: .scale(scale: 0.94)))
        }

        // Watch Party Partner Buffering Banner
        if let bufName = cinema.partnerBufferingName, cinema.isWatchTogetherActive,
           !(isLandscape && (isScreenLocked || showLandscapeEpisodeDrawer)) {
            VStack {
                CinemaWatchPartyBufferingPill(partnerName: bufName) {
                    cinema.resumeSoloFromPartnerBuffering()
                }
                .padding(.top, isLandscape ? (isHudVisible ? 58 : 16) : 12)
                Spacer(minLength: 0)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        }

        if cinema.showNextEpisodePrompt, let item = cinema.activeItem, item.mediaType != .movie,
           !(isLandscape && (isScreenLocked || showLandscapeEpisodeDrawer || showLandscapeCommentsDrawer)) {
            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    let nextEpNum = cinema.nextEpisodeHint?.episode ?? (item.episode + 1)
                    CinemaNextEpisodePromptCard(
                        nextLabel: AppStrings.t("Ep \(nextEpNum) Berikutnya", en: "Next Ep \(nextEpNum)"),
                        countdownSec: cinema.autoNextCountdownSec,
                        onWatchCredits: { cinema.dismissNextEpisodePrompt() },
                        onPlayNext: { cinema.playNextEpisode() }
                    )
                }
                .padding(.horizontal, isLandscape ? 24 : 12)
                .padding(.bottom, isLandscape ? (isHudVisible ? 98 : 22) : (isHudVisible ? 56 : 12))
            }
            .transition(.opacity)
        }

        let showCurtain = (!cinema.isVideoElementReady || cinema.webController.isLoading) && !cinema.showWebControlsFallback && !isStartupCurtainDismissed && cinema.webController.lastErrorMessage == nil
        if showCurtain {
            CinemaStartupCurtainView(
                isLandscape: isLandscape,
                onSwitchServer: { showSourceSheet = true },
                onRevealWeb: {
                    startupCurtainTask?.cancel()
                    withAnimation(.easeOut(duration: 0.25)) { isStartupCurtainDismissed = true }
                }
            )
            .transition(.opacity)
        } else if cinema.webController.isLoading && cinema.webController.lastErrorMessage == nil {
            CinemaCenterBufferingView(isLandscape: isLandscape)
        } else if cinema.isBuffering && !isHudVisible && cinema.webController.lastErrorMessage == nil {
            CinemaCenterBufferingView(isLandscape: isLandscape)
        }

        if let errorMsg = cinema.webController.lastErrorMessage {
            CinemaLoadErrorCardView(message: errorMsg)
        }

        if let toast = cinema.statusToast {
            VStack {
                Text(toast).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
                    .transition(.opacity)
                    .padding(.top, isLandscape ? (isHudVisible ? 58 : 14) : 10)
                Spacer(minLength: 0)
            }.allowsHitTesting(false)
        }
    }

    // MARK: - Netflix HUD Composition (Shallow Concrete Leaves!)

    private func nativeNetflixHud(stageSize: CGSize) -> some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(isScrubbingTimeline ? 0.24 : 0.72), location: 0.0),
                    .init(color: Color.black.opacity(isScrubbingTimeline ? 0.08 : 0.14), location: 0.35),
                    .init(color: Color.black.opacity(isScrubbingTimeline ? 0.10 : 0.18), location: 0.65),
                    .init(color: Color.black.opacity(0.84), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                if !isScrubbingTimeline {
                    if isLandscape {
                        CinemaLandscapeTopBarView(
                            mediaBadge: activeMediaBadge,
                            onExitLandscape: { exitLandscapeMode() },
                            onOpenSourceSheet: { hudHideTask?.cancel(); showSourceSheet = true },
                            onEnterPiP: {
                                hideHud()
                                cinema.triggerPictureInPicture()
                            },
                            onUserInteraction: { scheduleHudAutoHide() }
                        )
                        .environment(store)
                        .padding(.horizontal, 20)
                        .padding(.top, 14)
                    } else {
                        CinemaPortraitStageTopBarView(onUserInteraction: { scheduleHudAutoHide() })
                            .padding(.horizontal, 10)
                            .padding(.top, 8)
                    }
                }

                Spacer(minLength: 0)

                if !isScrubbingTimeline {
                    CinemaCenterPlaybackControlsView(
                        isLandscape: isLandscape,
                        onUserInteraction: { scheduleHudAutoHide() }
                    )
                }

                Spacer(minLength: 0)

                if isScrubbingTimeline {
                    CinemaScrubPreviewBubble(
                        targetSeconds: scrubPreviewSeconds,
                        deltaSeconds: scrubPreviewSeconds - scrubStartSeconds,
                        subtitleLabel: activeMediaBadge ?? cinema.activeItem?.title,
                        fraction: scrubThumbFraction,
                        stageWidth: stageSize.width
                    )
                    .padding(.bottom, 4)
                    .transition(.opacity)
                }

                if showSpeedBar && !isScrubbingTimeline {
                    CinemaSpeedPickerBar(activeRate: cinema.playbackRate) { nextRate in
                        cinema.setPlaybackRate(nextRate)
                        scheduleHudAutoHide()
                    }
                    .padding(.bottom, 8)
                    .transition(.opacity)
                }

                VStack(spacing: isLandscape ? 10 : 4) {
                    CinemaTimelineScrubberView(
                        isLandscape: isLandscape,
                        stageWidth: stageSize.width,
                        isScrubbing: $isScrubbingTimeline,
                        scrubPreviewSeconds: $scrubPreviewSeconds,
                        scrubStartSeconds: $scrubStartSeconds,
                        scrubThumbFraction: $scrubThumbFraction,
                        onScrubBegin: { hudHideTask?.cancel() },
                        onScrubCommit: { target in
                            cinema.seekTo(seconds: target)
                            scheduleHudAutoHide()
                        }
                    )

                    if isLandscape && !isScrubbingTimeline {
                        CinemaLandscapeBottomBarView(
                            showSpeedBar: $showSpeedBar,
                            showReactions: $showLandscapeReactions,
                            onLockScreen: {
                                hudHideTask?.cancel()
                                withAnimation(.easeOut(duration: 0.20)) {
                                    showSpeedBar = false; showLandscapeReactions = false
                                    isScreenLocked = true; showUnlockHint = true
                                }
                                scheduleUnlockHintAutoHide()
                            },
                            onOpenEpisodes: {
                                hudHideTask?.cancel()
                                withAnimation(.easeOut(duration: 0.20)) {
                                    showSpeedBar = false; showLandscapeReactions = false; showLandscapeEpisodeDrawer = true
                                }
                            },
                            onOpenAudioSubtitle: { hudHideTask?.cancel(); showAudioSubtitleSheet = true },
                            onOpenSettings: { hudHideTask?.cancel(); showSettingsSheet = true },
                            onOpenComments: {
                                hudHideTask?.cancel()
                                withAnimation(.easeOut(duration: 0.20)) {
                                    showSpeedBar = false; showLandscapeReactions = false; showLandscapeCommentsDrawer = true
                                }
                            },
                            onExitLandscape: { exitLandscapeMode() },
                            onUserInteraction: { scheduleHudAutoHide() }
                        )
                    } else if !isLandscape && !isScrubbingTimeline {
                        CinemaPortraitStageBottomBarView(
                            showSpeedBar: $showSpeedBar,
                            onOpenAudioSubtitle: { hudHideTask?.cancel(); showAudioSubtitleSheet = true },
                            onOpenSettings: { hudHideTask?.cancel(); showSettingsSheet = true },
                            onEnterLandscape: { enterLandscapeMode() },
                            onUserInteraction: { scheduleHudAutoHide() }
                        )
                    }
                }
                .padding(.horizontal, isLandscape ? 22 : 12)
                .padding(.bottom, isLandscape ? 14 : 8)
            }
        }
    }

    // MARK: - Full Mobile iOS Gesture Canvas

    private func gestureCanvas(stageSize: CGSize) -> some View {
        Color.black.opacity(0.001)
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in handleStageTap(at: value.location, stageSize: stageSize) }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 14, coordinateSpace: .local)
                    .onChanged { value in handleStageDragChanged(value: value, stageSize: stageSize) }
                    .onEnded { _ in handleStageDragEnded() }
            )
            .onLongPressGesture(
                minimumDuration: 0.38,
                maximumDistance: 18,
                pressing: { pressing in
                    if !pressing && cinema.isTemp2xActive {
                        Haptics.selection()
                        cinema.setTemporary2xSpeed(false)
                    }
                },
                perform: {
                    guard activeDragAxis == .undecided && !isScrubbingTimeline else { return }
                    Haptics.tap()
                    cinema.setTemporary2xSpeed(true)
                }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if value.magnification > 1.15 && !cinema.isAspectFill {
                            Haptics.selection(); cinema.setAspectFill(true)
                        } else if value.magnification < 0.87 && cinema.isAspectFill {
                            Haptics.selection(); cinema.setAspectFill(false)
                        }
                    }
            )
    }

    private func handleStageTap(at location: CGPoint, stageSize: CGSize) {
        let now = Date()
        let isRapidSecondTap = now.timeIntervalSince(lastTapTime) < 0.30
            && hypot(location.x - lastTapLocation.x, location.y - lastTapLocation.y) < 110
        let relX = stageSize.width > 0 ? (location.x / stageSize.width) : 0.5

        if let activeSide = activeSeekArcSide,
           ((activeSide == .left && relX < 0.44) || (activeSide == .right && relX > 0.56)) {
            singleTapTask?.cancel()
            lastTapTime = now
            lastTapLocation = location
            triggerCurvedSeek(side: activeSide, tapPoint: location, accumulate: true)
            return
        }

        if isRapidSecondTap {
            singleTapTask?.cancel()
            lastTapTime = .distantPast
            if relX < 0.40 {
                triggerCurvedSeek(side: .left, tapPoint: location, accumulate: false)
            } else if relX > 0.60 {
                triggerCurvedSeek(side: .right, tapPoint: location, accumulate: false)
            } else {
                Haptics.tap(); cinema.togglePlayPause(); revealHud()
            }
            return
        }

        lastTapTime = now
        lastTapLocation = location
        singleTapTask?.cancel()
        singleTapTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            if isHudVisible { hideHud() } else { revealHud() }
        }
    }

    private func triggerCurvedSeek(side: CinemaSeekArcSide, tapPoint: CGPoint, accumulate: Bool) {
        Haptics.selection()
        let delta: Double = side == .right ? 10 : -10
        cinema.seekBy(seconds: delta)
        if accumulate && activeSeekArcSide == side {
            activeSeekArcSeconds += 10
        } else {
            activeSeekArcSide = side
            activeSeekArcSeconds = 10
        }
        activeSeekArcPoint = tapPoint
        seekArcPulseToken += 1

        seekArcHideTask?.cancel()
        seekArcHideTask = Task {
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) { activeSeekArcSide = nil }
        }
    }

    private func handleStageDragChanged(value: DragGesture.Value, stageSize: CGSize) {
        if cinema.isTemp2xActive { cinema.setTemporary2xSpeed(false) }
        let dx = value.translation.width
        let dy = value.translation.height

        if activeDragAxis == .undecided {
            if abs(dx) > abs(dy) * 1.15 && abs(dx) >= 14 {
                guard cinema.localDurationSec > 10 else { return }
                activeDragAxis = .horizontalScrub
                scrubStartSeconds = cinema.localPositionSec
                scrubPreviewSeconds = cinema.localPositionSec
                scrubThumbFraction = CGFloat(min(1, max(0, cinema.localPositionSec / max(1, cinema.localDurationSec))))
                isScrubbingTimeline = true
                hudHideTask?.cancel()
            } else if !isLandscape && dy >= 16 && abs(dy) > abs(dx) * 1.25 {
                // Portrait swipe-down smoothly minimizes to YouTube-style floating mini-player
                activeDragAxis = .portraitMinimize
                hudHideTask?.cancel()
            } else if isLandscape && abs(dy) >= 14 {
                let startRelX = stageSize.width > 0 ? (value.startLocation.x / stageSize.width) : 0.5
                if startRelX < 0.46 {
                    activeDragAxis = .leftBrightness
                    dragStartValue = UIScreen.main.brightness
                    activeMeterKind = .brightness
                    activeMeterLevel = dragStartValue
                    meterHideTask?.cancel()
                } else if startRelX > 0.54 {
                    activeDragAxis = .rightVolume
                    dragStartValue = CGFloat(volumeController.refreshCurrentVolume())
                    activeMeterKind = .volume
                    activeMeterLevel = dragStartValue
                    meterHideTask?.cancel()
                }
            }
        }

        switch activeDragAxis {
        case .portraitMinimize:
            minimizeDragY = max(0, min(280, dy))
        case .leftBrightness:
            let sensitivity = max(120, stageSize.height * 0.65)
            let next = max(0.02, min(1.0, dragStartValue - (dy / sensitivity)))
            activeMeterLevel = next
            UIScreen.main.brightness = next
        case .rightVolume:
            let sensitivity = max(120, stageSize.height * 0.65)
            let next = max(0.0, min(1.0, dragStartValue - (dy / sensitivity)))
            activeMeterLevel = next
            volumeController.setVolume(Float(next))
        case .horizontalScrub:
            let dur = max(1, cinema.localDurationSec)
            let scrubSpan = min(dur, max(90, dur * 0.22))
            let secDelta = Double(dx / max(140, stageSize.width)) * scrubSpan
            let target = max(0, min(dur, scrubStartSeconds + secDelta))
            scrubPreviewSeconds = target
            scrubThumbFraction = CGFloat(target / dur)
        case .undecided:
            break
        }
    }

    private func handleStageDragEnded() {
        defer { activeDragAxis = .undecided }
        switch activeDragAxis {
        case .portraitMinimize:
            if minimizeDragY > 76 {
                Haptics.tap()
                minimizeDragY = 0
                cinema.minimizePlayer()
            } else {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                    minimizeDragY = 0
                }
            }
        case .leftBrightness, .rightVolume:
            meterHideTask?.cancel()
            meterHideTask = Task {
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.22)) { activeMeterKind = nil }
            }
        case .horizontalScrub:
            Haptics.selection()
            cinema.seekTo(seconds: scrubPreviewSeconds)
            isScrubbingTimeline = false
            scheduleHudAutoHide()
        case .undecided:
            break
        }
    }

    // MARK: - Orientation & Timers

    private func enterLandscapeMode() {
        Haptics.tap()
        AppOrientationController.shared.requestOrientation(.landscapeRight)
    }

    private func exitLandscapeMode() {
        Haptics.tap()
        AppOrientationController.shared.requestOrientation(.portrait)
    }

    private func revealHud() {
        withAnimation(.easeOut(duration: 0.20)) { isHudVisible = true }
        scheduleHudAutoHide()
    }

    private func hideHud() {
        hudHideTask?.cancel()
        withAnimation(.easeOut(duration: 0.20)) {
            showLandscapeReactions = false
            showSpeedBar = false
            isHudVisible = false
        }
    }

    private func scheduleHudAutoHide() {
        hudHideTask?.cancel()
        hudHideTask = Task {
            try? await Task.sleep(for: .milliseconds(4200))
            guard !Task.isCancelled, !isScrubbingTimeline, !showSourceSheet, !showAudioSubtitleSheet, !showSettingsSheet,
                  !showLandscapeEpisodeDrawer, !showLandscapeCommentsDrawer, cinema.localIsPlaying else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                showLandscapeReactions = false
                showSpeedBar = false
                isHudVisible = false
            }
        }
    }

    private func scheduleUnlockHintAutoHide() {
        unlockHintTask?.cancel()
        unlockHintTask = Task {
            try? await Task.sleep(for: .milliseconds(2600))
            guard !Task.isCancelled, isScreenLocked else { return }
            withAnimation(.easeOut(duration: 0.20)) { showUnlockHint = false }
        }
    }

    private func resetStartupCurtain() {
        startupCurtainTask?.cancel()
        isStartupCurtainDismissed = false
        startupCurtainTask = Task {
            try? await Task.sleep(for: .milliseconds(7500))
            guard !Task.isCancelled, !cinema.isVideoElementReady, !cinema.showWebControlsFallback else { return }
            withAnimation(.easeOut(duration: 0.28)) { isStartupCurtainDismissed = true }
            cinema.showToast(AppStrings.t("Ketuk pemutar untuk memulai video", en: "Tap player to start video"))
        }
    }

    private func scheduleViewportResync() {
        cinema.webController.forceViewportSync()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            cinema.webController.forceViewportSync()
        }
    }

    private func cancelAllGestureTasks() {
        hudHideTask?.cancel(); unlockHintTask?.cancel(); singleTapTask?.cancel()
        seekArcHideTask?.cancel(); meterHideTask?.cancel(); startupCurtainTask?.cancel()
        miniControlsHideTask?.cancel()
    }
}

// MARK: - Netflix iOS Landscape In-Player Horizontal Episode Drawer (#324)

private struct CinemaLandscapeEpisodeDrawer: View {
    let onClose: () -> Void
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var tvExtended: TmdbTvExtended?
    @State private var seasonDetail: TmdbSeasonDetail?
    @State private var selectedSeason = 1
    @State private var isLoading = false

    var body: some View {
        let _ = theme.palette
        ZStack {
            Color.black.opacity(0.86).ignoresSafeArea()
            if let item = cinema.activeItem {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        if item.mediaType == .tv {
                            let seasons = (tvExtended?.seasons ?? []).filter { $0.seasonNumber > 0 }.map(\.seasonNumber)
                            let nums = seasons.isEmpty ? Array(1...max(1, item.totalSeasons ?? 1)) : seasons
                            Menu {
                                ForEach(nums, id: \.self) { num in
                                    Button {
                                        Haptics.selection(); selectedSeason = num
                                        if let id = item.tmdbId, id > 0 { Task { await fetchSeason(tmdbId: id, season: num) } }
                                    } label: {
                                        if selectedSeason == num { Label("Season \(num)", systemImage: "checkmark") } else { Text("Season \(num)") }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text("Season \(selectedSeason)").font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                    Image(systemName: "chevron.down").font(.system(size: 10.5, weight: .medium))
                                }
                                .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 34)
                                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        } else {
                            let activeAudio = item.animeAudio ?? .sub
                            HStack(spacing: 6) {
                                ForEach(AnimeAudioTrack.allCases) { track in
                                    let on = activeAudio == track
                                    Button { Haptics.selection(); cinema.selectEpisode(season: item.season, episode: item.episode, animeAudio: track) } label: {
                                        Text(track.label).font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(on ? theme.accentInk : .white).padding(.horizontal, 12).frame(height: 32)
                                            .background(on ? theme.accent : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }

                        Text(item.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.white.opacity(0.82)).lineLimit(1)
                        Spacer()
                        Button { Haptics.tap(); onClose() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                                .frame(width: 34, height: 34).background(Color.white.opacity(0.12), in: Circle())
                        }.buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                    }

                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text(AppStrings.t("Memuat episode", en: "Loading episodes")).font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.75))
                        }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if item.mediaType == .tv, let episodes = seasonDetail?.episodes, !episodes.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(episodes) { ep in
                                    let isCur = item.season == ep.seasonNumber && item.episode == ep.episodeNumber
                                    Button {
                                        Haptics.tap(); cinema.selectEpisode(season: ep.seasonNumber, episode: ep.episodeNumber); onClose()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ZStack {
                                                CachedRemoteImage(url: ep.stillURL, maxPixelSize: 380) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.10) }
                                                    .frame(width: 216, height: 122).contentShape(Rectangle()).clipped()
                                                Color.black.opacity(isCur ? 0.25 : 0.16)
                                                Image(systemName: isCur ? "waveform" : "play.fill")
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundStyle(isCur ? theme.accentInk : .white)
                                                    .offset(x: isCur ? 0 : 1)
                                                    .frame(width: 36, height: 36)
                                                    .background(isCur ? theme.accent : Color.black.opacity(0.55), in: Circle())
                                                    .overlay(Circle().strokeBorder(isCur ? Color.clear : Color.white.opacity(0.84), lineWidth: 1.3))
                                            }
                                            .frame(width: 216, height: 122).contentShape(Rectangle())
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isCur ? theme.accent : Color.white.opacity(0.14), lineWidth: isCur ? 1.5 : 0.5))

                                            Text("\(ep.episodeNumber). \(ep.name)").font(.system(size: 13, weight: .medium)).foregroundStyle(isCur ? theme.accent : .white).lineLimit(1)
                                            if let rt = ep.runtime, rt > 0 { Text("\(rt)m").font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Color.white.opacity(0.65)) }
                                            if let ov = ep.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !ov.isEmpty {
                                                Text(ov).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.72)).lineSpacing(2).lineLimit(3).multilineTextAlignment(.leading)
                                            }
                                        }.frame(width: 216, alignment: .leading)
                                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.97))
                                }
                            }.padding(.trailing, 16)
                        }
                    } else {
                        let count = max(1, min(item.totalEpisodes ?? 24, 60))
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 10) {
                                ForEach(1...count, id: \.self) { ep in
                                    let isCur = item.episode == ep && (item.mediaType == .anime || item.season == selectedSeason)
                                    Button {
                                        Haptics.tap(); cinema.selectEpisode(season: item.mediaType == .anime ? 1 : selectedSeason, episode: ep, animeAudio: item.animeAudio); onClose()
                                    } label: {
                                        VStack(spacing: 6) {
                                            Image(systemName: isCur ? "waveform" : "play.circle").font(.system(size: 22, weight: .medium)).foregroundStyle(isCur ? theme.accentInk : .white)
                                            Text("Ep \(ep)").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(isCur ? theme.accentInk : .white)
                                        }
                                        .frame(width: 96, height: 84)
                                        .background(isCur ? theme.accent : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24).padding(.vertical, 18)
                .task(id: item.id) {
                    selectedSeason = max(1, item.season)
                    guard item.mediaType == .tv, let id = item.tmdbId, id > 0 else { return }
                    isLoading = true
                    async let ext = TmdbService.shared.fetchTvExtended(tmdbId: id)
                    async let sea = TmdbService.shared.fetchTvSeason(tvId: id, seasonNumber: selectedSeason)
                    tvExtended = await ext; seasonDetail = await sea
                    isLoading = false
                }
            }
        }
    }

    private func fetchSeason(tmdbId: Int, season: Int) async {
        isLoading = true
        let fetched = await TmdbService.shared.fetchTvSeason(tvId: tmdbId, seasonNumber: season)
        if !Task.isCancelled && selectedSeason == season { seasonDetail = fetched }
        isLoading = false
    }
}

// MARK: - Isolated Live Subtitle Cue Host (Prevents 4Hz Cue Ticks From Re-Evaluating WKWebView Stage!)

private struct CinemaLiveSubtitleCueHost: View {
    let isLandscape: Bool
    let isHudVisible: Bool
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    var body: some View {
        let hasPrimary = !cinema.activeSubtitleCue.isEmpty
        let hasSecondary = !cinema.activeSecondarySubtitleCue.isEmpty
        if !cinema.showWebControlsFallback && (hasPrimary || hasSecondary) {
            CinemaNetflixSubtitleOverlay(
                cueText: cinema.activeSubtitleCue,
                secondaryCueText: cinema.activeSecondarySubtitleCue,
                secondaryPosition: cinema.secondarySubtitlePosition,
                style: cinema.subtitleStyle,
                isLandscape: isLandscape,
                isHudVisible: isHudVisible
            )
        }
    }
}

// MARK: - Finite 1.4s Rising Reaction Bubble

private struct CinemaFloatingReactionBubble: View {
    let reaction: CinemaFloatingReaction; let containerSize: CGSize
    @State private var didRise = false
    var body: some View {
        Text(reaction.emoji).font(.system(size: 32)).scaleEffect(didRise ? 1.15 : 0.78).opacity(didRise ? 0.0 : 1.0)
            .position(x: containerSize.width * reaction.horizontalFraction, y: didRise ? containerSize.height * 0.24 : containerSize.height * 0.78)
            .onAppear { withAnimation(.easeOut(duration: 1.4)) { didRise = true } }
    }
}
