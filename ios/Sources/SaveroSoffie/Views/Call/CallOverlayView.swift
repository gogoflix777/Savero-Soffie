import SwiftUI
import UIKit

// MARK: - Phase 3B Real-Time Audio/Video Call Overlay (LiveKit WebRTC + "+ Undang Mimo ikut Call")

struct CallOverlayView: View {
    @Environment(AppStore.self) private var store

    let peer: ChatThreadKind
    @State var isVideo: Bool
    let isMinimized: Bool
    let onMinimize: (() -> Void)?
    let onOpenCinemaPicker: (() -> Void)?
    let onOpenMusicPicker: (() -> Void)?
    let onEnd: () -> Void

    init(
        peer: ChatThreadKind,
        isVideo: Bool,
        isMinimized: Bool = false,
        onMinimize: (() -> Void)? = nil,
        onOpenCinemaPicker: (() -> Void)? = nil,
        onOpenMusicPicker: (() -> Void)? = nil,
        onEnd: @escaping () -> Void
    ) {
        self.peer = peer
        self._isVideo = State(initialValue: isVideo)
        self.isMinimized = isMinimized
        self.onMinimize = onMinimize
        self.onOpenCinemaPicker = onOpenCinemaPicker
        self.onOpenMusicPicker = onOpenMusicPicker
        self.onEnd = onEnd
    }

    @State private var bridge = LiveKitBridgeController()
    @State private var mimoVoice = MimoVoiceCallEngine()
    @State private var isMimoJoined = false
    @State private var elapsedSeconds = 0
    @State private var didConnectOnce = false
    @State private var didTeardown = false
    @State private var partnerSyncedMimoText: String?
    @State private var hudVisible = true
    @State private var hudHideTask: Task<Void, Never>?

    private var effectiveIsMinimized: Bool {
        isMinimized || ActiveCallHUDState.shared.isMinimized
    }

    private var isActiveVideoVisual: Bool {
        peer == .partner && (bridge.remoteVideoActive || bridge.localVideoActive)
    }

    private var canSwapVideo: Bool {
        peer == .partner && bridge.remoteVideoActive && bridge.localVideoActive
    }

    private var showCleanHud: Bool {
        !isActiveVideoVisual || hudVisible || isMimoJoined || bridge.errorMessage != nil
    }

    var body: some View {
        ZStack {
            // 1. Base Ambient Backdrop
            LinearGradient(
                colors: peer == .mimo
                    ? [SemanticPalette.solarNightGlow, SemanticPalette.mediaDarkBackdrop]
                    : [SemanticPalette.solarNightTop, SemanticPalette.mediaDarkBackdrop],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // 2. LiveKit WebRTC Real-Time Audio/Video Layer (Partner Calls — ALWAYS mounted while Call is alive!)
            if peer == .partner {
                LiveKitWebRTCBridgeView(controller: bridge)
                    .ignoresSafeArea()
            }

            // 2B. Tap-Anywhere Scrim on Video Call -> Auto-Hide / Reveal Clean HUD!
            if isActiveVideoVisual {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture {
                        toggleHudVisibility()
                    }
            }

            // 3. Top & Bottom Legibility Vignettes when Video is Active & HUD Visible
            if isActiveVideoVisual && showCleanHud {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [.black.opacity(0.62), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 170)
                    Spacer()
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.72)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 220)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // 4. Native SwiftUI Liquid Glass Call HUD (Auto-Hides Cleanly During Video Call!)
            VStack(spacing: 0) {
                // Header Peer Name + Live Connection Status + Timer + Top-Left Minimize Button
                ZStack(alignment: .topLeading) {
                    VStack(alignment: (bridge.localVideoActive || bridge.remoteVideoActive) ? .leading : .center, spacing: 5) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 7, height: 7)
                            Text(callStatusLabel)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.84))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())

                        Text(peer == .mimo ? "Mimo" : store.partnerDisplayName)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .shadow(color: .black.opacity(0.35), radius: 8, y: 2)

                        if didConnectOnce || peer == .mimo {
                            HStack(spacing: 10) {
                                Text(formattedTime)
                                    .font(.system(size: 14.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.78))

                                if peer == .mimo {
                                    Button {
                                        mimoVoice.toggleVoiceLanguage()
                                    } label: {
                                        Text(mimoVoice.preferIndonesian ? "ID" : "EN")
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(.white.opacity(0.16), in: Capsule())
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.90))
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: (bridge.localVideoActive || bridge.remoteVideoActive) ? .leading : .center)
                    .padding(.leading, (bridge.localVideoActive || bridge.remoteVideoActive) ? 68 : 66)
                    .padding(.trailing, (bridge.localVideoActive || bridge.remoteVideoActive) ? 132 : 66)

                    if peer == .partner {
                        Button {
                            triggerMinimize()
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.8))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))
                        .padding(.leading, 18)
                        .accessibilityLabel(AppStrings.t("Kecilkan layar panggilan", en: "Minimize call screen"))
                    }
                }
                .padding(.top, 60)
                .opacity(showCleanHud ? 1 : 0)
                .allowsHitTesting(showCleanHud)

                if let err = bridge.errorMessage ?? mimoVoice.statusError {
                    Text(err)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(SemanticPalette.callEndRed.opacity(0.32), in: Capsule())
                        .overlay(Capsule().strokeBorder(SemanticPalette.callEndRed.opacity(0.55), lineWidth: 0.8))
                        .padding(.horizontal, 24)
                        .padding(.top, 12)
                }

                Spacer()

                // Main Avatar Stage (Hidden smoothly when Partner Video or Swapped Local Video is Fullscreen)
                if peer == .mimo {
                    directMimoVoiceStage
                } else if !bridge.remoteVideoActive && !bridge.isLocalMain {
                    partnerVoiceAvatarStage
                }

                // 3-Way "+ Undang Mimo ikut Call" Floating Voice Card
                if peer == .partner && isMimoJoined {
                    threeWayMimoCard
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .transition(.scale(scale: 0.88).combined(with: .opacity))
                }

                Spacer()

                // Bottom In-Call Quick Activities + Invite Mimo + Liquid Glass Call Controls Dock
                VStack(spacing: 14) {
                    if peer == .partner {
                        HStack(spacing: 8) {
                            callActivityPill(
                                icon: "film.fill",
                                label: AppStrings.t("Nonton", en: "Watch"),
                                isHighlighted: false
                            ) {
                                scheduleHudAutoHide()
                                onOpenCinemaPicker?()
                            }

                            callActivityPill(
                                icon: "music.note",
                                label: AppStrings.t("Musik", en: "Music"),
                                isHighlighted: MusicPlayerEngine.shared.isPlaying
                            ) {
                                scheduleHudAutoHide()
                                onOpenMusicPicker?()
                            }

                            Button {
                                scheduleHudAutoHide()
                                toggleInviteMimo()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: isMimoJoined ? "sparkles" : "person.crop.circle.badge.plus")
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(isMimoJoined
                                         ? AppStrings.t("Keluarkan Mimo", en: "Remove Mimo")
                                         : AppStrings.t("+ Undang Mimo ikut Call", en: "+ Invite Mimo"))
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                                .foregroundStyle(isMimoJoined ? ThemeEngine.shared.accentInk : .white)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9.5)
                                .background {
                                    if isMimoJoined {
                                        Capsule().fill(ThemeEngine.shared.accent)
                                    } else {
                                        Capsule().fill(.ultraThinMaterial)
                                    }
                                }
                                .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        }
                        .padding(.horizontal, 12)
                    }

                    HStack(spacing: 14) {
                        if peer == .mimo {
                            callCircle(
                                icon: mimoVoice.phase == .listening ? "waveform" : "mic.fill",
                                isActive: mimoVoice.phase == .listening
                            ) {
                                Task {
                                    if mimoVoice.phase == .listening {
                                        await mimoVoice.finishListeningNow()
                                    } else {
                                        await mimoVoice.startListening()
                                    }
                                }
                            }
                        } else {
                            callCircle(icon: bridge.isMuted ? "mic.slash.fill" : "mic.fill", isActive: bridge.isMuted) {
                                scheduleHudAutoHide()
                                bridge.setMuted(!bridge.isMuted)
                            }
                            callCircle(icon: isVideo ? "video.fill" : "video.slash.fill", isActive: isVideo) {
                                scheduleHudAutoHide()
                                withAnimation(GraviMotion.ui) { isVideo.toggle() }
                                bridge.setVideoEnabled(isVideo)
                                if let sid = store.activeCallSession?.id {
                                    Task { await CallService.shared.updateSession(id: sid, isVideo: isVideo) }
                                }
                            }
                            if bridge.localVideoActive {
                                callCircle(icon: "arrow.triangle.2.circlepath.camera.fill", isActive: false) {
                                    scheduleHudAutoHide()
                                    bridge.flipCamera()
                                }
                                .transition(.scale(scale: 0.75).combined(with: .opacity))
                            }
                        }

                        callCircle(
                            icon: bridge.isSpeakerOn ? "speaker.wave.2.fill" : "speaker.fill",
                            isActive: bridge.isSpeakerOn
                        ) {
                            scheduleHudAutoHide()
                            bridge.setSpeaker(!bridge.isSpeakerOn)
                        }

                        Button {
                            Haptics.warning()
                            teardownAndEnd()
                        } label: {
                            Image(systemName: "phone.down.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 60, height: 60)
                                .background(SemanticPalette.callEndRed, in: Circle())
                                .shadow(color: SemanticPalette.callEndRed.opacity(0.45), radius: 12, y: 4)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.90))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
                }
                .padding(.bottom, 38)
                .opacity(showCleanHud ? 1 : 0)
                .offset(y: showCleanHud ? 0 : 24)
                .allowsHitTesting(showCleanHud)
            }
            .animation(.easeInOut(duration: 0.24), value: showCleanHud)

            // 5. Interactive PiP Tap-to-Swap Hitbox (Matches #local-pip / #remote-stage .stage-pip Rect 1:1!)
            if canSwapVideo {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            Haptics.medium()
                            bridge.toggleSwapVideos()
                            if hudVisible { scheduleHudAutoHide() }
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .fill(Color.clear)
                                    .frame(width: 106, height: 150)

                                if showCleanHud {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(6)
                                        .background(.black.opacity(0.55), in: Circle())
                                        .padding(7)
                                        .transition(.opacity)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 14)
                        .padding(.trailing, 16)
                    }
                    Spacer()
                }
            }
        }
        .opacity(effectiveIsMinimized ? 0 : 1)
        .allowsHitTesting(!effectiveIsMinimized)
        .accessibilityHidden(effectiveIsMinimized)
        .preferredColorScheme(effectiveIsMinimized ? nil : .dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if peer == .partner {
                MusicPlayerEngine.shared.setPartnerCallActive(true)
            }
            bindHUDActionsAndSync()
        }
        .onDisappear {
            hudHideTask?.cancel()
            hudHideTask = nil
            UIApplication.shared.isIdleTimerDisabled = false
            if !didTeardown {
                didTeardown = true
                mimoVoice.stopAll()
                bridge.disconnect()
            }
            if peer == .partner {
                MusicPlayerEngine.shared.setPartnerCallActive(false)
            }
            ActiveCallHUDState.shared.reset()
        }
        .onChange(of: isMinimized) { _, next in
            if ActiveCallHUDState.shared.isMinimized != next {
                ActiveCallHUDState.shared.isMinimized = next
            }
        }
        .onChange(of: elapsedSeconds) { _, next in
            ActiveCallHUDState.shared.elapsedSeconds = next
        }
        .onChange(of: isVideo) { _, next in
            ActiveCallHUDState.shared.isVideo = next
        }
        .onChange(of: bridge.isMuted) { _, next in
            ActiveCallHUDState.shared.isMuted = next
        }
        .onChange(of: bridge.isSpeakerOn) { _, next in
            ActiveCallHUDState.shared.isSpeakerOn = next
        }
        .onChange(of: bridge.remoteSpeaking) { _, next in
            ActiveCallHUDState.shared.remoteSpeaking = next
        }
        .onChange(of: bridge.localSpeaking) { _, next in
            ActiveCallHUDState.shared.localSpeaking = next
        }
        .onChange(of: didConnectOnce) { _, _ in
            ActiveCallHUDState.shared.isConnected = (peer == .mimo) || didConnectOnce || bridge.remoteJoined
        }
        .onChange(of: store.partnerDisplayName) { _, next in
            ActiveCallHUDState.shared.partnerDisplayName = next
        }
        .onChange(of: isActiveVideoVisual) { _, active in
            if active {
                scheduleHudAutoHide()
            } else {
                hudHideTask?.cancel()
                hudVisible = true
            }
        }
        .onChange(of: store.activeCallSession?.mimoJoined) { _, remoteJoined in
            if let remoteJoined, remoteJoined != isMimoJoined {
                withAnimation(GraviMotion.pop) {
                    isMimoJoined = remoteJoined
                }
                if remoteJoined {
                    mimoVoice.configure(
                        profile: store.activeProfile,
                        partnerDisplayName: store.partnerDisplayName,
                        continuousLoop: false,
                        isThreeWayCall: true
                    )
                } else {
                    mimoVoice.stopAll()
                }
            }
        }
        .onChange(of: bridge.remoteJoined) { _, joined in
            if joined {
                didConnectOnce = true
            }
            ActiveCallHUDState.shared.isConnected = (peer == .mimo) || didConnectOnce || joined
        }
        .task {
            await bootstrapCallEngine()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if peer == .mimo || bridge.remoteJoined || store.activeCallSession?.status == "active" {
                    didConnectOnce = true
                    elapsedSeconds += 1
                }
            }
        }
    }

    // MARK: - Stages

    private var partnerVoiceAvatarStage: some View {
        ZStack {
            // Audio-reactive speaking ring
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [ThemeEngine.shared.accent.opacity(0.8), Color.cyan.opacity(0.6)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: bridge.remoteSpeaking ? 4 : 1.5
                )
                .frame(width: bridge.remoteSpeaking ? 204 : 184, height: bridge.remoteSpeaking ? 204 : 184)
                .opacity(bridge.remoteSpeaking ? 0.95 : 0.28)
                .animation(.easeInOut(duration: 0.22), value: bridge.remoteSpeaking)

            AnimatedChibiView(
                profile: store.activeProfile.partner,
                mood: store.latestMood(for: store.activeProfile.partner),
                size: 168,
                showParticles: true
            )
        }
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
    }

    private var directMimoVoiceStage: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.cyan.opacity(0.28), Color.indigo.opacity(0.08), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 118
                        )
                    )
                    .frame(width: 230, height: 230)
                    .scaleEffect(1.0 + mimoVoice.audioLevel * 0.22)
                    .animation(.easeOut(duration: 0.14), value: mimoVoice.audioLevel)

                MimoBlobView(mode: currentMimoBlobMode, size: 156)
                    .onTapGesture {
                        Haptics.tap()
                        Task {
                            if mimoVoice.phase == .listening {
                                await mimoVoice.finishListeningNow()
                            } else {
                                await mimoVoice.startListening()
                            }
                        }
                    }
            }

            // Live Voice Caption
            VStack(spacing: 6) {
                Text(mimoPhaseHeadline)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))

                if !mimoVoice.liveTranscript.isEmpty && mimoVoice.phase == .listening {
                    Text("\"\(mimoVoice.liveTranscript)\"")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 26)
                } else if !mimoVoice.replyText.isEmpty {
                    Text(mimoVoice.replyText)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .padding(.horizontal, 26)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: mimoVoice.phase)
        }
    }

    private var threeWayMimoCard: some View {
        HStack(spacing: 12) {
            MimoBlobView(mode: currentMimoBlobMode, size: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(AppStrings.t("Mimo di panggilan", en: "Mimo on the call"))
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)

                Text(threeWaySubtitle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Haptics.tap()
                Task {
                    if mimoVoice.phase == .listening {
                        await mimoVoice.finishListeningNow()
                    } else {
                        await mimoVoice.startListening()
                    }
                }
            } label: {
                Image(systemName: mimoVoice.phase == .listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(mimoVoice.phase == .listening ? .white : .black)
                    .frame(width: 38, height: 38)
                    .background(
                        mimoVoice.phase == .listening ? ThemeEngine.shared.accent : Color.white,
                        in: Circle()
                    )
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.90))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.20), lineWidth: 0.8)
        )
    }

    // MARK: - Actions & Engine Bootstrap

    private func bootstrapCallEngine() async {
        if peer == .mimo {
            bridge.configureAudioSession(speakerOn: true, isVideo: false)
            mimoVoice.configure(
                profile: store.activeProfile,
                partnerDisplayName: store.partnerDisplayName,
                continuousLoop: true,
                isThreeWayCall: false
            )
            mimoVoice.greetIfDirectCall()
            return
        }

        // Partner Real-Time LiveKit Call
        let roomName = store.activeCallSession?.roomName ?? "ss-call-couple-main"
        isMimoJoined = store.activeCallSession?.mimoJoined ?? false

        bridge.onRemoteEndedOrLeft = {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if let sid = store.activeCallSession?.id,
                   let latest = await CallService.shared.fetchSession(id: sid),
                   ["ended", "declined", "missed"].contains(latest.status) {
                    teardownAndEnd()
                }
            }
        }

        bridge.onPeerDataMessage = { kind, text in
            if kind == "mimo_reply" && !text.isEmpty {
                withAnimation(GraviMotion.ui) {
                    isMimoJoined = true
                    partnerSyncedMimoText = text
                }
            } else if kind == "mimo_state" {
                let joined = (text == "1")
                withAnimation(GraviMotion.pop) {
                    isMimoJoined = joined
                }
            }
        }

        mimoVoice.onSpokenReply = { reply in
            bridge.sendDataMessage(kind: "mimo_reply", text: reply)
        }

        do {
            let tokenRes = try await CallService.shared.fetchLiveKitToken(
                roomName: roomName,
                profile: store.activeProfile,
                displayName: store.activeProfile.rawValue
            )
            guard let url = tokenRes.url, let token = tokenRes.token else { return }
            bridge.connect(url: url, token: token, enableVideo: isVideo, startMuted: false)
        } catch {
            bridge.errorMessage = error.localizedDescription
            bridge.phase = .failed
        }
    }

    private func toggleInviteMimo() {
        Haptics.medium()
        let next = !isMimoJoined
        withAnimation(GraviMotion.pop) {
            isMimoJoined = next
        }
        bridge.sendDataMessage(kind: "mimo_state", text: next ? "1" : "0")
        if let sid = store.activeCallSession?.id {
            Task { await CallService.shared.updateSession(id: sid, mimoJoined: next) }
        }
        if next {
            mimoVoice.configure(
                profile: store.activeProfile,
                partnerDisplayName: store.partnerDisplayName,
                continuousLoop: false,
                isThreeWayCall: true
            )
            mimoVoice.onSpokenReply = { reply in
                bridge.sendDataMessage(kind: "mimo_reply", text: reply)
            }
            Task { await mimoVoice.startListening() }
        } else {
            mimoVoice.stopAll()
            partnerSyncedMimoText = nil
        }
    }

    private func toggleHudVisibility() {
        guard isActiveVideoVisual else { return }
        Haptics.selection()
        if hudVisible {
            hudHideTask?.cancel()
            withAnimation(.easeInOut(duration: 0.24)) {
                hudVisible = false
            }
        } else {
            withAnimation(.easeInOut(duration: 0.22)) {
                hudVisible = true
            }
            scheduleHudAutoHide()
        }
    }

    private func scheduleHudAutoHide() {
        hudHideTask?.cancel()
        guard isActiveVideoVisual else { return }
        hudHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, isActiveVideoVisual, !isMimoJoined else { return }
            withAnimation(.easeInOut(duration: 0.28)) {
                hudVisible = false
            }
        }
    }

    private func bindHUDActionsAndSync() {
        let hud = ActiveCallHUDState.shared
        hud.peer = peer
        hud.isVideo = isVideo
        hud.isMinimized = isMinimized
        hud.elapsedSeconds = elapsedSeconds
        hud.isConnected = (peer == .mimo) || didConnectOnce || bridge.remoteJoined
        hud.isMuted = bridge.isMuted
        hud.isSpeakerOn = bridge.isSpeakerOn
        hud.remoteSpeaking = bridge.remoteSpeaking
        hud.localSpeaking = bridge.localSpeaking
        hud.partnerDisplayName = store.partnerDisplayName
        hud.onToggleMute = {
            guard peer == .partner else { return }
            bridge.setMuted(!bridge.isMuted)
            ActiveCallHUDState.shared.isMuted = bridge.isMuted
        }
        hud.onToggleSpeaker = {
            bridge.setSpeaker(!bridge.isSpeakerOn)
            ActiveCallHUDState.shared.isSpeakerOn = bridge.isSpeakerOn
        }
        hud.onExpand = {
            withAnimation(GraviMotion.geo) {
                ActiveCallHUDState.shared.isMinimized = false
            }
        }
        hud.onEndCall = {
            teardownAndEnd()
        }
        hud.onOpenCinemaPicker = onOpenCinemaPicker
        hud.onOpenMusicPicker = onOpenMusicPicker
    }

    private func triggerMinimize() {
        Haptics.tap()
        hudHideTask?.cancel()
        if let onMinimize {
            onMinimize()
        } else {
            withAnimation(GraviMotion.geo) {
                ActiveCallHUDState.shared.isMinimized = true
            }
        }
    }

    private func teardownAndEnd() {
        guard !didTeardown else { return }
        didTeardown = true
        hudHideTask?.cancel()
        store.chat.recordActiveCallOutcome(durationSeconds: elapsedSeconds, didConnect: didConnectOnce)
        mimoVoice.stopAll()
        bridge.disconnect()
        if peer == .partner {
            MusicPlayerEngine.shared.setPartnerCallActive(false)
        }
        ActiveCallHUDState.shared.reset()
        onEnd()
    }

    // MARK: - Computed Labels

    private var currentMimoBlobMode: MimoRenderMode {
        switch mimoVoice.phase {
        case .listening: return .happy
        case .thinking: return .typing
        case .speaking: return .speaking
        case .idle: return .idle
        }
    }

    private var mimoPhaseHeadline: String {
        switch mimoVoice.phase {
        case .listening:
            return AppStrings.t("Mendengarkan... (ketuk Mimo untuk kirim)", en: "Listening... (tap Mimo to send)")
        case .thinking:
            return AppStrings.t("Mimo sedang berpikir...", en: "Mimo is thinking...")
        case .speaking:
            return AppStrings.t("Mimo berbicara", en: "Mimo is speaking")
        case .idle:
            return AppStrings.t("Ketuk Mimo atau mikrofon untuk mulai bicara", en: "Tap Mimo or mic to speak")
        }
    }

    private var threeWaySubtitle: String {
        switch mimoVoice.phase {
        case .listening:
            return mimoVoice.liveTranscript.isEmpty
                ? AppStrings.t("Mendengarkan pertanyaanmu...", en: "Listening to your question...")
                : "\"\(mimoVoice.liveTranscript)\""
        case .thinking:
            return AppStrings.t("Mencari info untuk kalian...", en: "Looking that up for you two...")
        case .speaking:
            return mimoVoice.replyText
        case .idle:
            if let synced = partnerSyncedMimoText, !synced.isEmpty {
                return synced
            }
            if !mimoVoice.replyText.isEmpty {
                return mimoVoice.replyText
            }
            return AppStrings.t("Ketuk mic untuk tanya jadwal shift, tempat, atau film", en: "Tap mic to ask about shifts, places, or movies")
        }
    }

    private var statusDotColor: Color {
        if peer == .mimo {
            return mimoVoice.phase == .listening ? ThemeEngine.shared.accent : SemanticPalette.callActiveGreen
        }
        switch bridge.phase {
        case .connected:
            return bridge.remoteJoined ? SemanticPalette.callActiveGreen : SemanticPalette.warning
        case .reconnecting, .connecting, .ringing:
            return SemanticPalette.warning
        case .failed:
            return SemanticPalette.callEndRed
        default:
            return .white.opacity(0.6)
        }
    }

    private var callStatusLabel: String {
        if peer == .mimo {
            return AppStrings.t("Obrolan Suara · Mimo AI", en: "Live Voice · Mimo AI")
        }
        switch bridge.phase {
        case .connecting, .idle:
            return AppStrings.t("Menyambungkan...", en: "Connecting...")
        case .reconnecting:
            return AppStrings.t("Menyambungkan ulang...", en: "Reconnecting...")
        case .failed:
            return AppStrings.t("Koneksi terganggu", en: "Connection issue")
        case .connected:
            if bridge.remoteJoined {
                return isVideo
                    ? AppStrings.t("Video Call HD · Terhubung", en: "HD Video Call · Connected")
                    : AppStrings.t("Telepon Suara · Terhubung", en: "Voice Call · Connected")
            } else {
                return AppStrings.t("Memanggil \(store.partnerDisplayName)...", en: "Ringing \(store.partnerDisplayName)...")
            }
        case .ringing:
            return AppStrings.t("Memanggil...", en: "Ringing...")
        case .disconnected:
            return AppStrings.t("Panggilan selesai", en: "Call ended")
        }
    }

    private var formattedTime: String {
        String(format: "%02d:%02d", elapsedSeconds / 60, elapsedSeconds % 60)
    }

    private func callActivityPill(
        icon: String,
        label: String,
        isHighlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(label)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(isHighlighted ? ThemeEngine.shared.accentInk : .white)
            .padding(.horizontal, 13)
            .padding(.vertical, 9.5)
            .background {
                if isHighlighted {
                    Capsule().fill(ThemeEngine.shared.accent)
                } else {
                    Capsule().fill(.ultraThinMaterial)
                }
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.94))
    }

    private func callCircle(icon: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isActive ? Color.black : Color.white)
                .frame(width: 52, height: 52)
                .background(isActive ? Color.white : Color.white.opacity(0.16), in: Circle())
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.90))
    }
}

// MARK: - Global Liquid Glass Incoming Call Banner (Appears Over Any Tab)

struct IncomingCallBannerView: View {
    @Environment(AppStore.self) private var store
    let session: CallSessionRecord
    let onAccept: () -> Void
    let onDecline: () -> Void

    @State private var pulse = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(ThemeEngine.shared.accent.opacity(pulse ? 0.36 : 0.14))
                    .frame(width: 54, height: 54)
                    .scaleEffect(pulse ? 1.15 : 0.95)
                    .animation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true), value: pulse)

                AnimatedChibiView(
                    profile: store.activeProfile.partner,
                    mood: store.latestMood(for: store.activeProfile.partner),
                    size: 46,
                    interactive: false
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(store.partnerDisplayName)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Image(systemName: session.isVideo ? "video.fill" : "phone.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(SemanticPalette.callActiveGreen)
                    Text(session.isVideo
                         ? AppStrings.t("Video Call masuk...", en: "Incoming Video Call...")
                         : AppStrings.t("Telepon suara masuk...", en: "Incoming Voice Call..."))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.80))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                Button {
                    Haptics.warning()
                    onDecline()
                } label: {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(SemanticPalette.callEndRed, in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))

                Button {
                    Haptics.success()
                    onAccept()
                } label: {
                    Image(systemName: session.isVideo ? "video.fill" : "phone.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(SemanticPalette.callActiveGreen, in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(SemanticPalette.mediaDarkBackdrop.opacity(0.92), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 22, y: 10)
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .onAppear { pulse = true }
        .task(id: session.id) {
            while !Task.isCancelled {
                Haptics.medium()
                try? await Task.sleep(for: .milliseconds(1900))
            }
        }
    }
}
