import SwiftUI

// MARK: - Tab 4: Entertainment Hub (Single-Row Unified Header: [Music | Cinema] + Contextual Right Actions)

enum HiburanMusicHeaderAction: Equatable {
    case audioStudio
    case vinylStudio
}

struct HiburanHubView: View {
    @Environment(AppStore.self) private var store

    @State private var hasVisitedMusic = true
    @State private var hasVisitedCinema = false

    // Lightweight bridged header controls so Music & Cinema share ONE clean top row (reclaims ~84pt!)
    @State private var isMusicBrowseActive = false
    @State private var musicActionRequest: HiburanMusicHeaderAction? = nil
    @State private var musicActionToken: Int = 0

    @State private var isCinemaSearchActive = false
    @State private var cinemaGachaToken: Int = 0

    @Namespace private var headerGlassNS

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }

    private var activeSubTab: HiburanSubTab {
        store.router.hiburanSubTab
    }

    var body: some View {
        let _ = theme.palette
        let selectionBinding = Binding<HiburanSubTab>(
            get: { store.router.hiburanSubTab },
            set: { next in
                if next == .musik { hasVisitedMusic = true }
                if next == .sinema { hasVisitedCinema = true }
                withAnimation(.easeOut(duration: 0.18)) {
                    store.router.hiburanSubTab = next
                }
            }
        )

        ZStack {
            theme.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Single-Row Unified Top Bar (Eliminates 4-Layer Stacked Chrome!)
                HStack(spacing: AppSpacing.sm) {
                    LiquidGlassSegmentedControl(
                        items: HiburanSubTab.allCases,
                        selection: selectionBinding,
                        title: \.title
                    )
                    .frame(maxWidth: 220)

                    Spacer(minLength: AppSpacing.xs)

                    AdaptiveChromeGroup(spacing: 6) {
                        HStack(spacing: 2) {
                            if activeSubTab == .musik {
                                AppIconChromeButton(
                                    systemName: isMusicBrowseActive ? "xmark" : "magnifyingglass",
                                    accessibilityLabel: isMusicBrowseActive
                                        ? AppStrings.t("Tutup pencarian", en: "Close search")
                                        : AppStrings.t("Cari musik", en: "Search music"),
                                    isActive: isMusicBrowseActive
                                ) {
                                    withAnimation(MusicDesignTokens.springMotion) {
                                        isMusicBrowseActive.toggle()
                                    }
                                }
                                .adaptiveChromeMorphID("hiburan-search", in: headerGlassNS)

                                musicToolsMenu
                                    .adaptiveChromeMorphID("hiburan-more", in: headerGlassNS)
                            } else {
                                if !store.movies.isEmpty {
                                    AppIconChromeButton(
                                        systemName: "shuffle",
                                        accessibilityLabel: AppStrings.t("Acak film", en: "Shuffle movie")
                                    ) {
                                        cinemaGachaToken += 1
                                    }
                                    .adaptiveChromeMorphID("hiburan-shuffle", in: headerGlassNS)
                                }

                                AppIconChromeButton(
                                    systemName: isCinemaSearchActive ? "xmark" : "magnifyingglass",
                                    accessibilityLabel: isCinemaSearchActive
                                        ? AppStrings.t("Tutup pencarian", en: "Close search")
                                        : AppStrings.t("Cari film & serial", en: "Search cinema"),
                                    isActive: isCinemaSearchActive
                                ) {
                                    withAnimation(.easeOut(duration: 0.20)) {
                                        isCinemaSearchActive.toggle()
                                    }
                                }
                                .adaptiveChromeMorphID("hiburan-search", in: headerGlassNS)
                            }
                        }
                    }
                }
                .padding(.horizontal, AppSpacing.screenHorizontal)
                .padding(.top, AppSpacing.xs)
                .padding(.bottom, AppSpacing.sm)

                ZStack {
                    if hasVisitedMusic {
                        MusicHubContentView(
                            isEmbedded: true,
                            externalBrowseActive: $isMusicBrowseActive,
                            externalHeaderAction: $musicActionRequest,
                            externalHeaderActionToken: musicActionToken
                        )
                        .environment(store)
                        .opacity(activeSubTab == .musik ? 1 : 0)
                        .allowsHitTesting(activeSubTab == .musik)
                    }

                    if hasVisitedCinema {
                        MoviesView(
                            isEmbedded: true,
                            externalSearchMode: $isCinemaSearchActive,
                            externalGachaToken: cinemaGachaToken
                        )
                        .environment(store)
                        .opacity(activeSubTab == .sinema ? 1 : 0)
                        .allowsHitTesting(activeSubTab == .sinema)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if activeSubTab == .sinema {
                hasVisitedCinema = true
                CinemaWatchStore.shared.prewarmForFastPlayback()
            }
            if activeSubTab == .musik { hasVisitedMusic = true }
        }
        .onChange(of: store.router.hiburanSubTab) { _, next in
            if next == .musik { hasVisitedMusic = true }
            if next == .sinema {
                hasVisitedCinema = true
                CinemaWatchStore.shared.prewarmForFastPlayback()
            }
        }
        .task {
            await store.loadAgendaDomains()
        }
    }

    private var musicToolsMenu: some View {
        Menu {
            Button {
                triggerMusicAction(.audioStudio)
            } label: {
                Label("Audio Studio · Dolby & AutoMix", systemImage: "slider.vertical.3")
            }
            Button {
                triggerMusicAction(.vinylStudio)
            } label: {
                Label("Vinyl Studio · \(music.vinylFinish.label)", systemImage: "record.circle")
            }
            Divider()
            Button {
                if music.isJamActive {
                    music.leaveListenTogether()
                } else {
                    music.startListenTogether()
                    store.showBanner(AppStrings.t("Dengar Bareng aktif", en: "Listen Together live"))
                }
            } label: {
                Label(
                    music.isJamActive
                        ? AppStrings.t("Keluar Dengar Bareng", en: "Leave Listen Together")
                        : AppStrings.t("Mulai Dengar Bareng", en: "Start Listen Together"),
                    systemImage: "person.2.wave.2"
                )
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.ink)
                .frame(width: 38, height: 38)
                .adaptiveAppChrome(shape: .capsule, interactive: true)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(AppStrings.t("Menu alat musik", en: "Music tools menu"))
    }

    private func triggerMusicAction(_ action: HiburanMusicHeaderAction) {
        musicActionRequest = action
        musicActionToken += 1
    }
}
