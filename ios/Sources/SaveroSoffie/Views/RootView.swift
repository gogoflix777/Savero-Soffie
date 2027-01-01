import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(ThemeEngine.self) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var backgroundedAt: Date?

    var body: some View {
        let _ = theme.palette
        ZStack {
            AmbientLiquidBackdrop()

            Group {
                if !AppConfig.isSupabaseConfigured {
                    MissingConfigView()
                } else if store.isBootstrapping {
                    NativeSplashView()
                } else if !store.isAuthenticated {
                    LoginView()
                } else if store.accountProfile == nil && !store.isAdminAccount {
                    ProfileSetupView()
                } else if store.isLocked {
                    PinLockView()
                } else {
                    MainTabShellView()
                }
            }
            .environment(\.colorScheme, theme.isLight ? .light : .dark)
            .animation(GraviMotion.geo, value: store.isBootstrapping)
            .animation(GraviMotion.geo, value: store.isLocked)

            // Gravi Pure-Black Notch-Blob Notification (Liquid Spring Drop from iPhone Poni)
            NotchBlobBannerView(
                message: store.bannerMessage,
                onDismiss: { store.bannerMessage = nil }
            )
            .zIndex(99)
        }
        .background(WindowKeyboardDismissInstaller())
        .task {
            await store.bootstrap()
        }
        .onAppear {
            ThemeEngine.shared.syncSystemAppearanceFromHardware()
        }
        .onChange(of: theme.themeMode) { _, _ in
            ThemeEngine.shared.applyWindowInterfaceStyle()
            WidgetSyncService.shared.scheduleSync(from: store, immediate: true)
        }
        .onChange(of: theme.isLight) { _, _ in
            ThemeEngine.shared.applyWindowInterfaceStyle()
            WidgetSyncService.shared.scheduleSync(from: store, immediate: true)
        }
        .onChange(of: theme.pairCode) { _, _ in
            WidgetSyncService.shared.scheduleSync(from: store, immediate: true)
        }
        .onChange(of: store.coupleHub.streakDays) { _, _ in
            WidgetSyncService.shared.scheduleSync(from: store)
        }
        .onChange(of: store.coupleHub.heartProgress) { _, _ in
            WidgetSyncService.shared.scheduleSync(from: store)
        }
        .onChange(of: store.coupleHub.dailyCheckins.map(\.id)) { _, _ in
            WidgetSyncService.shared.scheduleSync(from: store)
        }
        .onChange(of: store.chat.chatMessages["couple"]?.last?.id) { _, _ in
            WidgetSyncService.shared.scheduleSync(from: store)
        }
        .onChange(of: store.locationMap.liveLocations[store.activeProfile.partner]?.updatedAt) { _, _ in
            WidgetSyncService.shared.scheduleSync(from: store)
        }
        .onChange(of: store.isLocked) { _, locked in
            if locked {
                AppOrientationController.shared.setCinemaLandscapeAllowed(false)
            } else {
                store.flushPendingDeepLinkIfReady()
                if store.deepLinkInstantProfile != nil {
                    Task { await store.realtime.refreshInstantsFast() }
                }
                WidgetSyncService.shared.scheduleSync(from: store)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                backgroundedAt = Date()
                SmartLocationEngine.shared.setMapTabActive(false)
                WidgetSyncService.shared.scheduleSync(from: store, immediate: true)
            case .active:
                ThemeEngine.shared.syncSystemAppearanceFromHardware()
                let bgDuration = backgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
                if bgDuration > 15 * 60 && !CinemaWatchStore.shared.isPlayerPresented {
                    store.isLocked = true
                }
                backgroundedAt = nil
                SmartLocationEngine.shared.setMapTabActive(store.selectedTab == .peta && !store.isLocked)
                // Always kick off lightweight foreground resync EVEN WHILE LOCKED so Instant/Chat from Bark push are ready BEFORE Face ID finishes!
                if store.isAuthenticated {
                    Task {
                        await store.ensureRealtimeConnectedAndResync(
                            reason: "foreground",
                            forceReconnect: bgDuration > 8
                        )
                    }
                }
            default:
                break
            }
        }
    }
}

private struct NativeSplashView: View {
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.fill")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(theme.accent)

            Text("Savero & Soffie")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.ink)

            ProgressView()
                .controlSize(.small)
                .tint(theme.secondaryInk)
                .padding(.top, 4)
        }
    }
}

private struct MissingConfigView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "key.fill")
                .font(.largeTitle)
                .foregroundStyle(ThemeEngine.shared.accent)
            Text("Konfigurasi Supabase Belum Terisi")
                .font(.headline)
            Text("Salin LocalSecrets.example.swift menjadi LocalSecrets.swift lalu masukkan URL & Publishable Key Supabase.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .appleContentCard(cornerRadius: 28)
        .padding(24)
    }
}

// MARK: - Main 2-Layer Shell (Native NavigationStack 120Hz Push/Pop + Lazily Retained 4-Tab Liquid Glass Bar)

private enum ShellActiveSheet: String, Identifiable {
    case colorStudio
    case mimoBrain
    case trophies
    case settings

    var id: String { rawValue }
}

struct MainTabShellView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var navPath: [ChatThreadKind] = []
    @State private var visitedTabs: Set<MainTab> = [.pesan]
    @State private var tabLoadTask: Task<Void, Never>? = nil
    @State private var activeSheet: ShellActiveSheet?
    @State private var activeInCallPicker: InCallPickerTab? = nil
    @State private var showCollisionOverlay = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var keyboard: KeyboardManager { KeyboardManager.shared }
    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var callHUD: ActiveCallHUDState { ActiveCallHUDState.shared }
    private var thermal: ThermalGuard { ThermalGuard.shared }

    private var isAppForegroundInteractive: Bool {
        scenePhase == .active && !thermal.isCritical
    }

    private var miniPlayerBottomOffset: CGFloat {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return 64
        } else {
            return 76
        }
        #else
        return 76
        #endif
    }

    var body: some View {
        @Bindable var bindableStore = store
        @Bindable var bindableMusic = music
        let _ = theme.palette

        ZStack {
            NavigationStack(path: $navPath) {
                rootTabLayer(selectedTab: $bindableStore.selectedTab, atRoot: navPath.isEmpty)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: ChatThreadKind.self) { thread in
                        ChatThreadView(
                            thread: thread,
                            onClose: {
                                navPath.removeAll()
                            },
                            onOpenTheme: { activeSheet = .colorStudio },
                            onOpenMimoBrain: { activeSheet = .mimoBrain }
                        )
                        .toolbar(.hidden, for: .navigationBar)
                        .toolbar(.hidden, for: .tabBar)
                        .background(InteractivePopEnabler())
                    }
            }
            .opacity(cinema.isPlayerPresented && !cinema.isMinimized ? 0 : 1)
            .allowsHitTesting(!(cinema.isPlayerPresented && !cinema.isMinimized))

            // ===== GLOBAL FLOATING MUSIC MINI-PLAYER (Above Tab Bar, Zero Keyboard/Chat/Full-Cinema Overlap!) =====
            if navPath.isEmpty
                && !keyboard.isKeyboardVisible
                && (!cinema.isPlayerPresented || cinema.isMinimized)
                && (store.activeCallPeer == nil || callHUD.isMinimized)
                && music.hasActiveTrack {
                VStack {
                    Spacer()
                    FloatingMusicMiniPlayerView()
                        .padding(.bottom, miniPlayerBottomOffset)
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(70)
            }

            // ===== FULL-SCREEN / YOUTUBE MINI-PLAYER CINEMA OVERLAY (Underneath Floating Call Pill; Smooth Exit!) =====
            if cinema.isPlayerPresented {
                CinemaPlayerOverlayView()
                    .transition(.opacity)
                    .zIndex(80)
            }

            // ===== PERSISTENT CALL & VIDEO CALL OVERLAY (Stays Mounted While Minimized -> LiveKit Never Drops!) =====
            if let peer = store.activeCallPeer {
                CallOverlayView(
                    peer: peer,
                    isVideo: store.activeCallIsVideo,
                    isMinimized: callHUD.isMinimized,
                    onMinimize: {
                        withAnimation(GraviMotion.ui) { callHUD.isMinimized = true }
                    },
                    onOpenCinemaPicker: {
                        activeInCallPicker = .cinema
                    },
                    onOpenMusicPicker: {
                        activeInCallPicker = .music
                    },
                    onEnd: {
                        callHUD.reset()
                        withAnimation(GraviMotion.alpha) {
                            store.activeCallPeer = nil
                        }
                        Task { await store.endActiveCall() }
                    }
                )
                .id(store.activeCallSession?.id.uuidString ?? peer.rawValue)
                .transition(.opacity.combined(with: .scale(scale: 1.03)))
                .zIndex(85)
            }

            // ===== DRAGGABLE FLOATING CALL PILL (Always Above Cinema Player & All 4 Tabs!) =====
            if store.activeCallPeer != nil && callHUD.isMinimized {
                FloatingCallPillView(
                    onExpand: {
                        withAnimation(GraviMotion.ui) { callHUD.isMinimized = false }
                    },
                    onEndCall: {
                        if let teardown = callHUD.onEndCall {
                            teardown()
                        } else {
                            callHUD.reset()
                            withAnimation(GraviMotion.alpha) {
                                store.activeCallPeer = nil
                            }
                            Task { await store.endActiveCall() }
                        }
                    }
                )
                .transition(.scale(scale: 0.90).combined(with: .opacity))
                .zIndex(90)
            }

            // ===== GLOBAL INCOMING CALL BANNER (Liquid Glass, Over Any Tab) =====
            if let incoming = store.incomingCallSession, store.activeCallPeer == nil {
                VStack {
                    IncomingCallBannerView(
                        session: incoming,
                        onAccept: {
                            Task { await store.acceptIncomingCall() }
                        },
                        onDecline: {
                            Task { await store.declineIncomingCall() }
                        }
                    )
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.94)))
                .zIndex(92)
            }

            // Cinematic Two-Hearts Mutual 100% Collision Overlay
            if showCollisionOverlay {
                TwoHeartsCollisionOverlay(isPlaying: $showCollisionOverlay)
                    .zIndex(95)
            }
        }
        .animation(GraviMotion.alpha, value: store.activeCallPeer)
        .animation(GraviMotion.ui, value: cinema.isPlayerPresented)
        .animation(GraviMotion.ui, value: cinema.isMinimized)
        .animation(GraviMotion.ui, value: callHUD.isMinimized)
        .animation(GraviMotion.pop, value: store.incomingCallSession?.id)
        .animation(GraviMotion.ui, value: music.hasActiveTrack)
        .sheet(item: $activeInCallPicker) { mode in
            InCallActivityPickerSheet(initialMode: mode)
                .environment(store)
                .applyAppTheme()
        }
        .sheet(item: $bindableStore.pendingSharedCinemaDetail) { target in
            CinemaTitleDetailModalView(target: target)
                .environment(store)
                .applyAppTheme()
        }
        .sheet(isPresented: $bindableMusic.isFullPlayerPresented) {
            FullMusicPlayerSheetView()
                .environment(store)
        }
        .sheet(isPresented: $bindableMusic.isMusicHubPresented) {
            MusicHubView()
                .environment(store)
                .applyAppTheme()
        }
        .onChange(of: store.activeChatThread) { _, nextThread in
            if let nextThread {
                if navPath.last != nextThread {
                    navPath = [nextThread]
                }
            } else if !navPath.isEmpty {
                navPath.removeAll()
            }
        }
        .onChange(of: navPath) { _, path in
            let current = path.last
            if store.activeChatThread != current {
                store.activeChatThread = current
            }
        }
        .onChange(of: store.selectedTab) { _, nextTab in
            visitedTabs.insert(nextTab)
            store.isTabBarMinimized = false
            SmartLocationEngine.shared.setMapTabActive(nextTab == .peta && scenePhase == .active)
            // Defer tab data hydration by 140ms so the tab bar spring glide & crossfade run at locked 60/120fps!
            tabLoadTask?.cancel()
            tabLoadTask = Task {
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled else { return }
                await store.ensureTabLoaded(nextTab)
            }
        }
        .onAppear {
            SmartLocationEngine.shared.setMapTabActive(store.selectedTab == .peta && scenePhase == .active)
            syncPartnerCallState(peer: store.activeCallPeer)
            wireCinemaShellCallbacks()
        }
        .onChange(of: store.activeCallPeer) { _, nextPeer in
            syncPartnerCallState(peer: nextPeer)
        }
        .onChange(of: store.adminPreviewCollisionToken) { _, newVal in
            guard newVal > 0 else { return }
            withAnimation(GraviMotion.pop) {
                showCollisionOverlay = true
            }
        }
        .onChange(of: store.collisionPlayToken) { _, _ in
            showCollisionOverlay = true
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .colorStudio:
                    ColorStudioSheetView()
                case .mimoBrain:
                    MimoBrainSheetView(
                        onOpenSettings: {
                            activeSheet = nil
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(380))
                                activeSheet = .settings
                            }
                        },
                        onOpenTrophies: {
                            activeSheet = nil
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(380))
                                activeSheet = .trophies
                            }
                        }
                    )
                    .environment(store)
                case .trophies:
                    TrophyCabinetView()
                        .environment(store)
                case .settings:
                    SettingsSheetView(
                        onOpenTheme: {
                            activeSheet = nil
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(380))
                                activeSheet = .colorStudio
                            }
                        },
                        onOpenMimoBrain: {
                            activeSheet = nil
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(380))
                                activeSheet = .mimoBrain
                            }
                        }
                    )
                    .environment(store)
                }
            }
            .applyAppTheme()
        }
    }

    // MARK: - In-Call Audio / Cinema Overlay Coordination

    private func syncPartnerCallState(peer: ChatThreadKind?) {
        let isPartnerCall = (peer == .partner)
        CinemaWatchStore.shared.isPartnerCallActive = isPartnerCall
        MusicPlayerEngine.shared.setPartnerCallActive(isPartnerCall)
        if peer == nil && callHUD.isMinimized {
            callHUD.reset()
        }
    }

    private func wireCinemaShellCallbacks() {
        let appStore = store
        CinemaWatchStore.shared.onRequestPartnerVoiceCall = { [weak appStore] in
            guard let appStore else { return }
            if appStore.activeCallPeer != nil {
                withAnimation(GraviMotion.ui) {
                    ActiveCallHUDState.shared.isMinimized = true
                }
                return
            }
            withAnimation(GraviMotion.ui) {
                ActiveCallHUDState.shared.isMinimized = true
            }
            Task {
                await appStore.startOutgoingCall(peer: .partner, isVideo: false)
                if appStore.activeCallPeer != nil {
                    withAnimation(GraviMotion.ui) {
                        ActiveCallHUDState.shared.isMinimized = true
                    }
                } else {
                    ActiveCallHUDState.shared.isMinimized = false
                }
            }
        }
        CinemaWatchStore.shared.onMinimizeActiveCall = {
            withAnimation(GraviMotion.ui) {
                ActiveCallHUDState.shared.isMinimized = true
            }
        }
    }

    // MARK: - Layer 1 Tab Shell (100% Native Apple iOS 26 Liquid Glass TabView + iOS 17-18 Fallback)

    @ViewBuilder
    private func rootTabLayer(selectedTab: Binding<MainTab>, atRoot: Bool) -> some View {
        // Short-circuit when pushed into ChatThreadView so keyboard transitions NEVER trigger root shell relayout!
        let hideTabForKeyboard = atRoot && keyboard.isKeyboardVisible
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            TabView(selection: selectedTab) {
                Tab(MainTab.pesan.label, systemImage: MainTab.pesan.systemImage, value: MainTab.pesan) {
                    MessagesInboxView(
                        onOpenTheme: { activeSheet = .colorStudio },
                        onOpenMimoBrain: { activeSheet = .mimoBrain },
                        onOpenSettings: { activeSheet = .settings }
                    )
                    .tabBarProgressiveBlur(includeTopStatusBar: true)
                    .toolbar(hideTabForKeyboard ? .hidden : .visible, for: .tabBar)
                    .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .pesan)
                }

                Tab(MainTab.peta.label, systemImage: MainTab.peta.systemImage, value: MainTab.peta) {
                    PetaHubView()
                        .tabBarProgressiveBlur(includeTopStatusBar: false)
                        .toolbar(hideTabForKeyboard ? .hidden : .visible, for: .tabBar)
                        .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .peta)
                }

                Tab(MainTab.kita.label, systemImage: MainTab.kita.systemImage, value: MainTab.kita) {
                    KitaHubView(
                        onOpenTheme: { activeSheet = .colorStudio },
                        onOpenSettings: { activeSheet = .settings },
                        onOpenTrophies: { activeSheet = .trophies },
                        onPlayCollision: { showCollisionOverlay = true }
                    )
                    .tabBarProgressiveBlur(includeTopStatusBar: true)
                    .toolbar(hideTabForKeyboard ? .hidden : .visible, for: .tabBar)
                    .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .kita)
                }

                Tab(MainTab.hiburan.label, systemImage: MainTab.hiburan.systemImage, value: MainTab.hiburan) {
                    HiburanHubView()
                        .tabBarProgressiveBlur(includeTopStatusBar: false)
                        .toolbar(hideTabForKeyboard ? .hidden : .visible, for: .tabBar)
                        .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .hiburan)
                }

                Tab(MainTab.agenda.label, systemImage: MainTab.agenda.systemImage, value: MainTab.agenda) {
                    AgendaHubView()
                        .tabBarProgressiveBlur(includeTopStatusBar: false)
                        .toolbar(hideTabForKeyboard ? .hidden : .visible, for: .tabBar)
                        .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .agenda)
                }
            }
            .tabBarMinimizeBehavior(.onScrollDown)
            .tint(theme.accent)
        } else {
            legacyTabLayer(selectedTab: selectedTab, atRoot: atRoot)
        }
        #else
        legacyTabLayer(selectedTab: selectedTab, atRoot: atRoot)
        #endif
    }

    @ViewBuilder
    private func legacyTabLayer(selectedTab: Binding<MainTab>, atRoot: Bool) -> some View {
        ZStack(alignment: .bottom) {
            ZStack {
                MessagesInboxView(
                    onOpenTheme: { activeSheet = .colorStudio },
                    onOpenMimoBrain: { activeSheet = .mimoBrain },
                    onOpenSettings: { activeSheet = .settings }
                )
                .opacity(store.selectedTab == .pesan ? 1 : 0)
                .allowsHitTesting(store.selectedTab == .pesan)
                .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .pesan)

                if visitedTabs.contains(.peta) {
                    PetaHubView()
                        .opacity(store.selectedTab == .peta ? 1 : 0)
                        .allowsHitTesting(store.selectedTab == .peta)
                        .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .peta)
                }

                if visitedTabs.contains(.kita) {
                    KitaHubView(
                        onOpenTheme: { activeSheet = .colorStudio },
                        onOpenSettings: { activeSheet = .settings },
                        onOpenTrophies: { activeSheet = .trophies },
                        onPlayCollision: { showCollisionOverlay = true }
                    )
                    .opacity(store.selectedTab == .kita ? 1 : 0)
                    .allowsHitTesting(store.selectedTab == .kita)
                    .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .kita)
                }

                if visitedTabs.contains(.hiburan) {
                    HiburanHubView()
                        .opacity(store.selectedTab == .hiburan ? 1 : 0)
                        .allowsHitTesting(store.selectedTab == .hiburan)
                        .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .hiburan)
                }

                if visitedTabs.contains(.agenda) {
                    AgendaHubView()
                        .opacity(store.selectedTab == .agenda ? 1 : 0)
                        .allowsHitTesting(store.selectedTab == .agenda)
                        .environment(\.isSceneTimelineActive, isAppForegroundInteractive && atRoot && store.selectedTab == .agenda)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transaction { txn in
                txn.animation = nil
            }

            // CRITICAL: Tab Bar & bottom edge blur stay visible while Cinema is in YouTube mini-player mode,
            // and hide ONLY during full-screen Cinema or keyboard entry (zero root relayout)!
            if atRoot && !keyboard.isKeyboardVisible && (!cinema.isPlayerPresented || cinema.isMinimized) {
                TabShellFullBleedEdgeBlur(
                    includeTopStatusBar: store.selectedTab == .pesan || store.selectedTab == .kita
                )
                .ignoresSafeArea(.keyboard, edges: .bottom)

                LiquidGlassTabBar(
                    tabs: store.visibleTabs,
                    selectedTab: selectedTab,
                    isMinimized: store.isTabBarMinimized
                )
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .transition(.opacity)
            }
        }
    }
}

// MARK: - Re-Enables Native 120Hz UIKit Interactive Swipe-Back Gesture When Nav Bar Is Hidden

private struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        vc.view.isUserInteractionEnabled = false
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        Task { @MainActor in
            guard let nav = uiViewController.navigationController else { return }
            context.coordinator.navController = nav
            nav.interactivePopGestureRecognizer?.isEnabled = true
            nav.interactivePopGestureRecognizer?.delegate = context.coordinator
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var navController: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = navController else { return false }
            return nav.viewControllers.count > 1
        }
    }
}
