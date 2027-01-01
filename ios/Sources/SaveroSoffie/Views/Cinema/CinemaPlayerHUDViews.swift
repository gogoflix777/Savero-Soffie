import SwiftUI

// MARK: - Concrete Standalone Cinema HUD Subviews (Prevents SwiftUI Deep Generic Type Stack Overflow on Landscape!)

struct CinemaPortraitHeaderBarView: View {
    let mediaBadge: String?
    let onOpenSourceSheet: () -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 8) {
            Button { Haptics.tap(); cinema.minimizePlayer() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 34, height: 34)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
            .accessibilityLabel(AppStrings.t("Perkecil pemutar", en: "Minimize player"))

            VStack(alignment: .leading, spacing: 1) {
                Text(cinema.activeItem?.title ?? AppStrings.t("Sinema", en: "Cinema"))
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                if let badge = mediaBadge {
                    Text(badge).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(theme.mutedInk).lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if cinema.isVideoElementReady {
                Button { Haptics.selection(); cinema.toggleWebControlsFallback() } label: {
                    Image(systemName: cinema.showWebControlsFallback ? "slider.horizontal.3" : "globe")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(cinema.showWebControlsFallback ? theme.accent : theme.secondaryInk)
                        .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                        .frame(width: 32, height: 32)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                .accessibilityLabel(cinema.showWebControlsFallback ? AppStrings.t("Kontrol Native", en: "Native Controls") : AppStrings.t("Kontrol Web", en: "Web Controls"))
            }

            Button { Haptics.tap(); onOpenSourceSheet() } label: {
                HStack(spacing: 5) {
                    if cinema.isVideoElementReady || cinema.activeProvider.capability == .twoWayLiveSync {
                        Circle().fill(SemanticPalette.success).frame(width: 6, height: 6)
                    }
                    Text(cinema.activeProvider.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.mutedInk)
                }
                .padding(.horizontal, 10).frame(height: 32)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
            .accessibilityLabel(AppStrings.t("Pilih server", en: "Select server"))

            Button { Haptics.tap(); cinema.closePlayer() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .frame(width: 32, height: 32)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
            .accessibilityLabel(AppStrings.t("Tutup pemutar", en: "Close player"))
        }
        .padding(.horizontal, 12).padding(.vertical, 8).background(theme.canvas)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.separator.opacity(0.6)).frame(height: 0.5) }
    }
}

// MARK: - Center Playback Row (-10s | Single-Layer Morph Play↔Pause | +10s)

struct CinemaCenterPlaybackControlsView: View {
    let isLandscape: Bool
    let onUserInteraction: () -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    @State private var rewindTapCount = 0
    @State private var forwardTapCount = 0
    @State private var rewindKickAngle: Double = 0
    @State private var forwardKickAngle: Double = 0

    var body: some View {
        HStack(spacing: isLandscape ? 54 : 34) {
            Button {
                Haptics.selection()
                rewindTapCount += 1
                withAnimation(.spring(response: 0.18, dampingFraction: 0.58)) { rewindKickAngle = -24 }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.68)) { rewindKickAngle = 0 }
                }
                cinema.seekBy(seconds: -10)
                onUserInteraction()
            } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: isLandscape ? 32 : 25, weight: .regular))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce.down.byLayer, value: rewindTapCount)
                    .rotationEffect(.degrees(rewindKickAngle))
                    .shadow(color: Color.black.opacity(0.55), radius: 6, y: 2)
                    .frame(width: 52, height: 52)
                    .contentShape(Circle())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.88))
            .accessibilityLabel(AppStrings.t("Mundur 10 detik", en: "Rewind 10 seconds"))

            Button {
                Haptics.tap()
                cinema.togglePlayPause()
                onUserInteraction()
            } label: {
                Group {
                    if cinema.isBuffering {
                        CinemaCircularSpinner(size: isLandscape ? 42 : 34, lineWidth: 3.0, tint: .white)
                    } else {
                        CinemaMorphPlayPauseIcon(
                            isPlaying: cinema.localIsPlaying,
                            size: isLandscape ? 44 : 36,
                            tint: .white
                        )
                        .shadow(color: Color.black.opacity(0.55), radius: 8, y: 2)
                    }
                }
                .frame(width: 66, height: 66)
                .contentShape(Circle())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.88))
            .accessibilityLabel(cinema.localIsPlaying ? AppStrings.t("Jeda", en: "Pause") : AppStrings.t("Putar", en: "Play"))

            Button {
                Haptics.selection()
                forwardTapCount += 1
                withAnimation(.spring(response: 0.18, dampingFraction: 0.58)) { forwardKickAngle = 24 }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.68)) { forwardKickAngle = 0 }
                }
                cinema.seekBy(seconds: 10)
                onUserInteraction()
            } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: isLandscape ? 32 : 25, weight: .regular))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce.down.byLayer, value: forwardTapCount)
                    .rotationEffect(.degrees(forwardKickAngle))
                    .shadow(color: Color.black.opacity(0.55), radius: 6, y: 2)
                    .frame(width: 52, height: 52)
                    .contentShape(Circle())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.88))
            .accessibilityLabel(AppStrings.t("Maju 10 detik", en: "Forward 10 seconds"))
        }
    }
}

// MARK: - Interactive Netflix Timeline Scrubber

struct CinemaTimelineScrubberView: View {
    let isLandscape: Bool
    let stageWidth: CGFloat
    @Binding var isScrubbing: Bool
    @Binding var scrubPreviewSeconds: Double
    @Binding var scrubStartSeconds: Double
    @Binding var scrubThumbFraction: CGFloat
    let onScrubBegin: () -> Void
    let onScrubCommit: (Double) -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let dur = max(1, cinema.localDurationSec)
        let hasDuration = cinema.localDurationSec > 1
        let shownSec = isScrubbing ? scrubPreviewSeconds : cinema.localPositionSec
        let frac = hasDuration ? CGFloat(min(1, max(0, shownSec / dur))) : 0
        let remaining = max(0, dur - shownSec)

        HStack(spacing: 10) {
            Text(CinemaWatchStore.formatTimestamp(shownSec))
                .font(.system(size: isLandscape ? 12 : 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
                .shadow(color: Color.black.opacity(0.5), radius: 2, y: 1)

            GeometryReader { barGeo in
                let trackW = max(1, barGeo.size.width)
                let barH: CGFloat = isScrubbing ? 6 : 3.5
                let thumbD: CGFloat = isScrubbing ? 16 : 12

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.28))
                        .frame(height: barH)

                    Capsule()
                        .fill(cinema.effectivePlayerAccentColor)
                        .frame(width: max(0, trackW * frac), height: barH)

                    Circle()
                        .fill(cinema.effectivePlayerAccentColor)
                        .frame(width: thumbD, height: thumbD)
                        .shadow(color: Color.black.opacity(0.45), radius: 3, y: 1)
                        .offset(x: max(0, min(trackW - thumbD, trackW * frac - thumbD / 2)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard hasDuration else { return }
                            if !isScrubbing {
                                scrubStartSeconds = cinema.localPositionSec
                                isScrubbing = true
                                onScrubBegin()
                            }
                            let localFrac = max(0, min(1, value.location.x / trackW))
                            scrubPreviewSeconds = Double(localFrac) * dur
                            let sideInset: CGFloat = isLandscape ? 72 : 56
                            let estimatedStageX = sideInset + localFrac * max(1, stageWidth - sideInset * 2)
                            scrubThumbFraction = max(0, min(1, estimatedStageX / max(1, stageWidth)))
                        }
                        .onEnded { _ in
                            guard hasDuration else { return }
                            Haptics.selection()
                            let target = scrubPreviewSeconds
                            isScrubbing = false
                            onScrubCommit(target)
                        }
                )
            }
            .frame(height: 26)

            Text(hasDuration ? "-\(CinemaWatchStore.formatTimestamp(remaining))" : "--:--")
                .font(.system(size: isLandscape ? 12 : 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.84))
                .shadow(color: Color.black.opacity(0.5), radius: 2, y: 1)
        }
    }
}

// MARK: - Landscape Top Bar (Concrete Leaf View)

struct CinemaLandscapeTopBarView: View {
    @Environment(AppStore.self) private var store
    let mediaBadge: String?
    let onExitLandscape: () -> Void
    let onOpenSourceSheet: () -> Void
    let onEnterPiP: () -> Void
    let onUserInteraction: () -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 12) {
            CinemaHUDIconButton(symbol: "chevron.left", size: 19, label: AppStrings.t("Keluar Horizontal", en: "Exit Landscape")) {
                onExitLandscape()
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(cinema.activeItem?.title ?? AppStrings.t("Sinema", en: "Cinema"))
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: Color.black.opacity(0.6), radius: 3, y: 1)
                if let badge = mediaBadge {
                    Text("\(badge) · \(cinema.activeProvider.displayName) · \(cinema.currentQualityShortLabel)")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.76))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if cinema.isWatchTogetherActive || cinema.partnerPresence != nil {
                CinemaLandscapePartnerChip(onSync: onUserInteraction)
                    .environment(store)
            }

            CinemaHUDIconButton(symbol: "pip.enter", size: 17, label: "Picture in Picture") {
                Haptics.tap(); onEnterPiP()
            }
            CinemaHUDIconButton(
                symbol: cinema.liveChatEnabled ? "text.bubble.fill" : "text.bubble",
                size: 16,
                label: AppStrings.t("Live Chat", en: "Live Chat")
            ) {
                Haptics.selection(); cinema.toggleLiveChatEnabled(); onUserInteraction()
            }
            CinemaHUDIconButton(
                symbol: cinema.isAspectFill ? "arrow.down.right.and.arrow.up.left" : "aspectratio",
                size: 17,
                label: AppStrings.t("Fit / Fill", en: "Fit / Fill")
            ) {
                Haptics.selection(); cinema.toggleAspectFill(); onUserInteraction()
            }
            CinemaHUDIconButton(symbol: "server.rack", size: 16, label: AppStrings.t("Pilih server", en: "Select server")) {
                Haptics.tap(); onOpenSourceSheet()
            }
            CinemaHUDIconButton(symbol: "globe", size: 16, label: AppStrings.t("Kontrol Web", en: "Web Controls")) {
                Haptics.selection(); cinema.toggleWebControlsFallback()
            }
            CinemaHUDIconButton(symbol: "xmark", size: 17, label: AppStrings.t("Tutup pemutar", en: "Close player")) {
                Haptics.tap(); cinema.closePlayer()
            }
        }
    }
}

private struct CinemaLandscapePartnerChip: View {
    @Environment(AppStore.self) private var store
    let onSync: () -> Void
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let partnerName = cinema.partnerPresence?.profile ?? cinema.currentProfile.partner.rawValue
        let tsText = cinema.partnerLiveTimestampSec.map(CinemaWatchStore.formatTimestamp) ?? "--:--"
        let isPlaying = cinema.partnerPresence?.isPlaying ?? true

        HStack(spacing: 6) {
            CinemaMiniChibiBadge(
                profile: store.activeProfile.partner,
                mood: store.latestMood(for: store.activeProfile.partner),
                size: 20,
                ringColor: isPlaying ? SemanticPalette.callActiveGreen : SemanticPalette.warning
            )
            Text("\(partnerName) · \(tsText)")
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
            if cinema.partnerLiveTimestampSec != nil {
                Button { Haptics.tap(); onSync(); cinema.resyncToPartnerTimestamp() } label: {
                    Text("Sync")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(theme.accent, in: Capsule())
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
            }
        }
        .padding(.horizontal, 8).frame(height: 30)
        .background(Color.black.opacity(0.56), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
    }
}

// MARK: - Landscape Bottom Tool Bar (Concrete Leaf View — Fixes Build 46 Stack Overflow!)

struct CinemaLandscapeBottomBarView: View {
    @Binding var showSpeedBar: Bool
    @Binding var showReactions: Bool
    let onLockScreen: () -> Void
    let onOpenEpisodes: () -> Void
    let onOpenAudioSubtitle: () -> Void
    let onOpenSettings: () -> Void
    let onOpenComments: () -> Void
    let onExitLandscape: () -> Void
    let onUserInteraction: () -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }
    private let quickReactions = ["❤️", "😂", "😱", "😭", "🔥", "🍿"]

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 8) {
            if showReactions {
                HStack(spacing: 8) {
                    ForEach(quickReactions, id: \.self) { emoji in
                        Button { Haptics.selection(); onUserInteraction(); cinema.sendQuickReaction(emoji) } label: {
                            Text(emoji).font(.system(size: 20)).frame(width: 36, height: 34)
                        }.buttonStyle(CinemaQuietPressStyle(scale: 0.90))
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.black.opacity(0.72), in: Capsule())
                .transition(.opacity)
            }

            HStack(spacing: 0) {
                CinemaBottomToolButton(icon: "lock", title: AppStrings.t("Kunci", en: "Lock")) {
                    Haptics.tap(); onLockScreen()
                }

                if let type = cinema.activeItem?.mediaType, type == .tv || type == .anime {
                    CinemaBottomToolButton(icon: "rectangle.stack", title: AppStrings.t("Episode", en: "Episodes")) {
                        Haptics.tap(); onOpenEpisodes()
                    }
                }

                CinemaBottomToolButton(
                    icon: cinema.hasActiveSubtitle ? "captions.bubble.fill" : "captions.bubble",
                    title: "Subtitle",
                    isActive: cinema.hasActiveSubtitle
                ) {
                    Haptics.tap(); onOpenAudioSubtitle()
                }

                CinemaBottomToolButton(
                    icon: "gearshape.fill",
                    title: AppStrings.t("Pengaturan", en: "Settings"),
                    isActive: cinema.pictureAudioConfig.isModified || cinema.playbackRate != 1.0 || cinema.hasSleepTimerActive
                ) {
                    Haptics.tap(); onOpenSettings()
                }

                CinemaBottomToolButton(icon: "face.smiling", title: AppStrings.t("Reaksi", en: "React"), isActive: showReactions) {
                    Haptics.selection(); onUserInteraction()
                    withAnimation(.easeOut(duration: 0.18)) {
                        showSpeedBar = false
                        showReactions.toggle()
                    }
                }

                CinemaBottomToolButton(icon: "text.bubble", title: AppStrings.t("Komentar", en: "Comments")) {
                    Haptics.tap(); onOpenComments()
                }

                CinemaBottomToolButton(icon: "arrow.down.right.and.arrow.up.left", title: AppStrings.t("Potret", en: "Portrait")) {
                    onExitLandscape()
                }
            }
        }
    }
}

private struct CinemaSleepTimerToolMenu: View {
    var onWillInteract: () -> Void = {}
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        Menu {
            Button { onWillInteract(); cinema.setSleepTimer(minutes: nil, endOfEpisode: false) } label: {
                if !cinema.hasSleepTimerActive { Label(AppStrings.t("Mati", en: "Off"), systemImage: "checkmark") }
                else { Text(AppStrings.t("Mati", en: "Off")) }
            }
            ForEach([15, 30, 45, 60], id: \.self) { mins in
                Button { onWillInteract(); cinema.setSleepTimer(minutes: mins, endOfEpisode: false) } label: {
                    if cinema.sleepTimerMinutes == mins && !cinema.sleepTimerEndOfEpisode {
                        Label(AppStrings.t("\(mins) menit", en: "\(mins) min"), systemImage: "checkmark")
                    } else {
                        Text(AppStrings.t("\(mins) menit", en: "\(mins) min"))
                    }
                }
            }
            if let type = cinema.activeItem?.mediaType, type != .movie {
                Button { onWillInteract(); cinema.setSleepTimer(minutes: nil, endOfEpisode: true) } label: {
                    if cinema.sleepTimerEndOfEpisode { Label(AppStrings.t("Akhir Episode", en: "End of Episode"), systemImage: "checkmark") }
                    else { Text(AppStrings.t("Akhir Episode", en: "End of Episode")) }
                }
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: cinema.hasSleepTimerActive ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 16, weight: .medium))
                    .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                Text(cinema.sleepTimerShortLabel ?? "Sleep")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(cinema.hasSleepTimerActive ? theme.accent : Color.white.opacity(0.92))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .simultaneousGesture(TapGesture().onEnded { onWillInteract() })
    }
}

private struct CinemaBottomToolButton: View {
    let icon: String
    let title: String
    var isActive: Bool = false
    let action: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? theme.accent : Color.white.opacity(0.92))
            .shadow(color: Color.black.opacity(0.55), radius: 3, y: 1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
    }
}

struct CinemaHUDIconButton: View {
    let symbol: String
    var size: CGFloat = 17
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                .shadow(color: Color.black.opacity(0.60), radius: 4, y: 1)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.90))
        .accessibilityLabel(label)
    }
}

// MARK: - Portrait Stage Top & Bottom Compact Chrome (Concrete Leaf Views)

struct CinemaPortraitStageTopBarView: View {
    let onUserInteraction: () -> Void
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if cinema.playbackRate != 1.0 {
                Text(String(format: "%.2g×", cinema.playbackRate))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(Color.black.opacity(0.54), in: Capsule())
            }
            CinemaHUDIconButton(
                symbol: cinema.isAspectFill ? "arrow.down.right.and.arrow.up.left" : "aspectratio",
                size: 15,
                label: AppStrings.t("Fit / Fill", en: "Fit / Fill")
            ) {
                Haptics.selection(); cinema.toggleAspectFill(); onUserInteraction()
            }
        }
    }
}

struct CinemaPortraitStageBottomBarView: View {
    @Binding var showSpeedBar: Bool
    let onOpenAudioSubtitle: () -> Void
    let onOpenSettings: () -> Void
    let onEnterLandscape: () -> Void
    let onUserInteraction: () -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 12) {
            CinemaSyncHudPill(onTapOpenSync: onOpenAudioSubtitle)

            Button {
                Haptics.tap(); onOpenAudioSubtitle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: cinema.hasActiveSubtitle ? "captions.bubble.fill" : "captions.bubble")
                        .font(.system(size: 13, weight: .medium))
                        .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                    Text("Sub")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(cinema.hasActiveSubtitle ? cinema.effectivePlayerAccentColor : .white)
                .frame(height: 28)
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.94))

            Button {
                Haptics.tap(); onOpenSettings()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape.fill").font(.system(size: 12.5, weight: .medium))
                    Text(cinema.currentQualityShortLabel)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(cinema.pictureAudioConfig.isModified || cinema.preferredQualityHeight > 0 ? cinema.effectivePlayerAccentColor : .white)
                .frame(height: 28)
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.94))

            Spacer(minLength: 0)

            Button { onEnterLandscape() } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
            .accessibilityLabel(AppStrings.t("Layar Horizontal", en: "Landscape Fullscreen"))
        }
    }
}

// MARK: - Passthrough Corner Chrome (Pre-Video / Web Controls Fallback)

struct CinemaPassthroughCornerChromeView: View {
    let isLandscape: Bool
    let onOpenSourceSheet: () -> Void
    let onEnterLandscape: () -> Void
    let onExitLandscape: () -> Void

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack {
            if isLandscape {
                HStack(spacing: 8) {
                    Button { onExitLandscape() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Color.black.opacity(0.62), in: Circle())
                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.92))

                    Spacer()

                    if cinema.showWebControlsFallback {
                        Button { Haptics.tap(); cinema.toggleWebControlsFallback() } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "slider.horizontal.3").font(.system(size: 11.5))
                                Text(AppStrings.t("Kontrol Native", en: "Native Controls")).font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(theme.accentInk)
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(theme.accent, in: Capsule())
                        }.buttonStyle(CinemaQuietPressStyle(scale: 0.94))
                    }

                    Button { Haptics.tap(); onOpenSourceSheet() } label: {
                        Image(systemName: "server.rack").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Color.black.opacity(0.62), in: Circle())
                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.92))

                    Button { Haptics.tap(); cinema.closePlayer() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Color.black.opacity(0.62), in: Circle())
                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }

            Spacer(minLength: 0)

            if !isLandscape {
                HStack {
                    if cinema.showWebControlsFallback {
                        Button { Haptics.tap(); cinema.toggleWebControlsFallback() } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3").font(.system(size: 11))
                                Text(AppStrings.t("Native", en: "Native")).font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundStyle(theme.accentInk)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(theme.accent, in: Capsule())
                        }.buttonStyle(CinemaQuietPressStyle(scale: 0.94))
                    }
                    Spacer()
                    Button { onEnterLandscape() } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                    .accessibilityLabel(AppStrings.t("Layar Horizontal", en: "Landscape Fullscreen"))
                }
                .padding(10)
            }
        }
    }
}

// MARK: - Landscape Lock Shield & Comments Overlay (Concrete Leaf Views)

struct CinemaLandscapeLockShieldView: View {
    @Binding var isScreenLocked: Bool
    @Binding var showUnlockHint: Bool
    let onTapBackground: () -> Void
    let onUnlock: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.20)) { showUnlockHint = true }
                    onTapBackground()
                }

            if showUnlockHint {
                Button {
                    Haptics.tap()
                    onUnlock()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.open").font(.system(size: 13, weight: .medium))
                        Text(AppStrings.t("Buka Kunci Layar", en: "Unlock Screen")).font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 36)
                    .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
                .padding(.bottom, 20)
                .transition(.opacity)
            }
        }
    }
}

struct CinemaLandscapeCommentsDrawerView: View {
    var isSideSplit: Bool = false
    let onClose: () -> Void
    @State private var activePane: DrawerPane = .liveChat
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private enum DrawerPane: String, CaseIterable {
        case liveChat, comments
        var title: String {
            switch self {
            case .liveChat: return "Live Chat"
            case .comments: return AppStrings.t("Komentar", en: "Comments")
            }
        }
    }

    var body: some View {
        let _ = theme.palette
        Group {
            if isSideSplit {
                drawerPanelBody
            } else {
                HStack(spacing: 0) {
                    Color.black.opacity(0.28)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptics.tap()
                            onClose()
                        }
                    drawerPanelBody
                        .frame(width: 348)
                }
                .ignoresSafeArea()
            }
        }
    }

    @ViewBuilder
    private var drawerPanelBody: some View {
        if let item = cinema.activeItem {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        ForEach(DrawerPane.allCases, id: \.self) { pane in
                            let selected = activePane == pane
                            Button {
                                Haptics.selection()
                                activePane = pane
                            } label: {
                                Text(pane.title)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? theme.accentInk : Color.white.opacity(0.76))
                                    .padding(.horizontal, 11)
                                    .frame(height: 28)
                                    .background(selected ? theme.accent : Color.white.opacity(0.10), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                    Button { Haptics.tap(); onClose() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 30, height: 30).background(Color.white.opacity(0.14), in: Circle())
                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                }

                if activePane == .liveChat {
                    CinemaLiveChatPanelView(isCompactDarkOverlay: true, onClose: nil)
                } else {
                    ScrollView {
                        CinemaCommentsTabView(
                            mediaType: item.mediaType, externalId: item.externalId, tmdbId: item.tmdbId, malId: item.malId,
                            title: item.title, posterPath: item.posterPath, backdropPath: item.backdropPath,
                            currentSeason: item.mediaType == .tv ? item.season : nil,
                            currentEpisode: (item.mediaType == .tv || item.mediaType == .anime) ? item.episode : nil,
                            isCompactDarkOverlay: true
                        )
                    }.scrollIndicators(.hidden)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.05, green: 0.05, blue: 0.07))
            .overlay(alignment: cinema.liveChatAnchor == .left ? .trailing : .leading) {
                Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.6)
            }
        }
    }
}

struct CinemaLoadErrorCardView: View {
    let message: String
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 18, weight: .medium)).foregroundStyle(SemanticPalette.warning)
            Text(AppStrings.t("Server tidak merespons", en: "Server failed to load")).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
            Text(message).font(.system(size: 12)).foregroundStyle(theme.secondaryInk).multilineTextAlignment(.center).lineLimit(2)
            Button { Haptics.tap(); cinema.failoverNextProvider() } label: {
                Text(AppStrings.t("Coba Server Lain", en: "Try Next Server")).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.accentInk)
                    .padding(.horizontal, 16).frame(height: 36).background(theme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }.buttonStyle(CinemaQuietPressStyle(scale: 0.97))
        }
        .padding(16).frame(maxWidth: 264)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
    }
}
