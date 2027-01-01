import SwiftUI

// MARK: - "Musik" Hub (Spotify-Exact Shell — Single Enum Sheet, Liquid Glass Morphing, Dynamic Type)

struct MusicHubView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            MusicHubContentView(isEmbedded: false, onDismissIfModal: { dismiss() })
                .environment(store)
                .navigationTitle(AppStrings.t("Musik", en: "Music"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(AppStrings.done) { dismiss() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accent)
                    }
                }
        }
        .applyAppTheme()
    }
}

struct MusicHubContentView: View {
    @Environment(AppStore.self) private var store

    let isEmbedded: Bool
    var externalBrowseActive: Binding<Bool>? = nil
    var externalHeaderAction: Binding<HiburanMusicHeaderAction?>? = nil
    var externalHeaderActionToken: Int = 0
    var onDismissIfModal: (() -> Void)? = nil

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private enum HubSection: String, CaseIterable, Identifiable {
        case forYou
        case together
        case partner
        case charts
        case browse

        var id: String { rawValue }

        /// Exactly 4 Spotify top chips (Search/Browse lives exclusively in the top-right magnifying glass — zero duplication).
        static let visibleChips: [HubSection] = [.forYou, .together, .partner, .charts]
    }

    private enum HubSheet: Identifiable {
        case multiImport
        case createPlaylist
        case playlistDetail(String)
        case audioStudio
        case vinylStudio
        case artist(ArtistNavigationTarget)
        case album(MusicAlbumSummary)
        case songChat(MusicTrack)

        var id: String {
            switch self {
            case .multiImport: return "multi-import"
            case .createPlaylist: return "create-playlist"
            case .playlistDetail(let name): return "playlist-detail-\(name)"
            case .audioStudio: return "audio-studio"
            case .vinylStudio: return "vinyl-studio"
            case .artist(let target): return "artist-\(target.id)"
            case .album(let alb): return "album-\(alb.id)"
            case .songChat(let tr): return "song-chat-\(tr.id)"
            }
        }
    }

    @Namespace private var glassNamespace

    @State private var activeSection: HubSection = .forYou
    @State private var lastNonBrowseSection: HubSection = .forYou
    @State private var activeSheet: HubSheet?
    @State private var query = ""
    @State private var activeBrowseCategory: MusicBrowseCategory?
    @State private var unifiedSearch: MusicUnifiedSearchResult?
    @State private var isSearching = false
    @State private var selectedPlaylist: String = ""
    @State private var discoverShelves: [MusicShelf] = []
    @State private var isLoadingDiscover = false
    @State private var chartsRegion: String = "ID"
    @State private var chartsData: MusicChartsPayload?
    @State private var isLoadingCharts = false
    @State private var playlistToDelete: String?

    private var activePlaylistName: String? {
        if !selectedPlaylist.isEmpty && store.couplePlaylistNames.contains(selectedPlaylist) {
            return selectedPlaylist
        }
        return store.couplePlaylistNames.first
    }

    private func sectionLabel(_ s: HubSection) -> String {
        switch s {
        case .forYou: return AppStrings.t("Semua", en: "All")
        case .together: return AppStrings.t("Koleksi", en: "Library")
        case .partner: return store.partnerDisplayName
        case .charts: return "Charts"
        case .browse: return AppStrings.t("Cari", en: "Search")
        }
    }

    var body: some View {
        let _ = theme.palette
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if activeSection != .browse || !isEmbedded {
                    filterChipsBar
                }

                activeSectionContent
                    .padding(.top, 2)
            }
            .padding(.horizontal, MusicDesignTokens.screenPadding)
            .padding(.top, isEmbedded ? 2 : 8)
            .modifier(MusicScrollBottomPadding(isEmbedded: isEmbedded))
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeSoftEffect(.bottom)
        .background(theme.canvas.ignoresSafeArea())
        .refreshable {
            await refreshAllData()
        }
        .sheet(item: $activeSheet) { sheet in
            hubSheetContent(sheet)
        }
        .onChange(of: activeSection) { _, next in
            if next != .browse {
                lastNonBrowseSection = next
            }
            if let ext = externalBrowseActive {
                let shouldBeBrowse = (next == .browse)
                if ext.wrappedValue != shouldBeBrowse {
                    ext.wrappedValue = shouldBeBrowse
                }
            }
        }
        .onChange(of: externalBrowseActive?.wrappedValue ?? false) { _, wantBrowse in
            if wantBrowse && activeSection != .browse {
                withAnimation(MusicDesignTokens.springMotion) {
                    activeSection = .browse
                }
            } else if !wantBrowse && activeSection == .browse {
                withAnimation(MusicDesignTokens.springMotion) {
                    activeSection = lastNonBrowseSection
                    query = ""
                    activeBrowseCategory = nil
                    unifiedSearch = nil
                }
            }
        }
        .onChange(of: externalHeaderActionToken) { _, _ in
            guard let req = externalHeaderAction?.wrappedValue else { return }
            externalHeaderAction?.wrappedValue = nil
            switch req {
            case .audioStudio: activeSheet = .audioStudio
            case .vinylStudio: activeSheet = .vinylStudio
            }
        }
        .alert(
            AppStrings.t("Hapus Playlist?", en: "Delete Playlist?"),
            isPresented: Binding(
                get: { playlistToDelete != nil },
                set: { if !$0 { playlistToDelete = nil } }
            )
        ) {
            Button(AppStrings.cancel, role: .cancel) { playlistToDelete = nil }
            Button(AppStrings.t("Hapus", en: "Delete"), role: .destructive) {
                if let target = playlistToDelete {
                    playlistToDelete = nil
                    if case .playlistDetail(let openName) = activeSheet, openName == target {
                        activeSheet = nil
                    }
                    Task { await store.deleteCustomPlaylist(name: target) }
                }
            }
        } message: {
            Text(AppStrings.t(
                "Playlist \"\(playlistToDelete ?? "")\" beserta daftar lagunya akan dihapus untuk kalian berdua.",
                en: "Playlist \"\(playlistToDelete ?? "")\" and its songs will be deleted for both of you."
            ))
        }
        .task {
            async let refreshShared: Void = store.refreshSharedMusicExperience()
            if discoverShelves.isEmpty {
                isLoadingDiscover = true
                discoverShelves = await YouTubeMusicEngine.shared.fetchHomeShelves()
                isLoadingDiscover = false
            }
            _ = await refreshShared
        }
        .task(id: "\(activeSection.rawValue)-\(chartsRegion)") {
            if activeSection == .charts {
                await loadCharts(region: chartsRegion)
            }
        }
    }

    // MARK: - Single Consolidated Sheet Router (swiftui-ui-patterns)

    @ViewBuilder
    private func hubSheetContent(_ sheet: HubSheet) -> some View {
        switch sheet {
        case .multiImport:
            MusicMultiPlatformImportSheet { importedPlaylist in
                selectedPlaylist = importedPlaylist
                withAnimation(MusicDesignTokens.quickMotion) { activeSection = .together }
            }
            .environment(store)

        case .createPlaylist:
            MusicCreatePlaylistSheet { created in
                selectedPlaylist = created
                withAnimation(MusicDesignTokens.quickMotion) { activeSection = .together }
            }
            .environment(store)

        case .playlistDetail(let name):
            SpotifyPlaylistDetailSheetView(
                playlistName: name,
                onAddSongs: {
                    activeSheet = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(220))
                        withAnimation(MusicDesignTokens.quickMotion) { activeSection = .browse }
                    }
                },
                onRequestDelete: { target in
                    activeSheet = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(260))
                        playlistToDelete = target
                    }
                },
                onSelectArtist: { artistTarget in
                    activeSheet = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(220))
                        activeSheet = .artist(artistTarget)
                    }
                },
                onOpenSongChat: { tr in
                    activeSheet = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(220))
                        activeSheet = .songChat(tr)
                    }
                },
                onDismissParentIfModal: onDismissIfModal
            )
            .environment(store)
            .applyAppTheme()

        case .audioStudio:
            AudioStudioSheetView()
                .applyAppTheme()

        case .vinylStudio:
            VinylStudioSheetView()
                .applyAppTheme()

        case .artist(let target):
            ArtistProfileSheetView(target: target)
                .environment(store)
                .applyAppTheme()

        case .album(let alb):
            AlbumDetailSheetView(album: alb, onSelectArtist: { bid, name in
                activeSheet = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(220))
                    activeSheet = .artist(ArtistNavigationTarget(
                        id: bid ?? "resolve:\(name)",
                        browseId: bid,
                        fallbackName: name
                    ))
                }
            })
            .environment(store)
            .applyAppTheme()

        case .songChat(let tr):
            LiveSongChatSheetView(track: tr, accentColor: theme.accent)
                .environment(store)
                .applyAppTheme()
        }
    }

    private var utilitiesMenuButton: some View {
        Menu {
            Button {
                activeSheet = .audioStudio
            } label: {
                Label("Audio Studio · Dolby & AutoMix", systemImage: "slider.vertical.3")
            }
            Button {
                activeSheet = .vinylStudio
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
                .frame(width: 40, height: 40)
                .adaptiveMusicGlass(shape: .capsule, interactive: true)
                .adaptiveGlassMorphID("music-top-menu", in: glassNamespace)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(AppStrings.t("Menu alat musik", en: "Music tools menu"))
    }

    // MARK: - Horizontal Adaptive Filter Chips Bar (4 Exact Spotify Pills — Zero Duplicate Browse Chip)

    private var filterChipsBar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                AdaptiveMusicGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(HubSection.visibleChips) { sec in
                            let sel = activeSection == sec
                            let isPartnerLive = (sec == .partner)
                                && (music.partnerListening?.isPlaying == true || store.partnerMusicState?.isPlaying == true)

                            Button {
                                Haptics.selection()
                                withAnimation(MusicDesignTokens.springMotion) {
                                    activeSection = sec
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    if isPartnerLive {
                                        Circle()
                                            .fill(sel ? theme.accentInk : SemanticPalette.success)
                                            .frame(width: 6, height: 6)
                                            .accessibilityHidden(true)
                                    }
                                    Text(sectionLabel(sec))
                                        .font(sel ? MusicDesignTokens.chipActiveFont : MusicDesignTokens.chipFont)
                                }
                                .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 15)
                                .frame(minHeight: 34)
                                .modifier(MusicChipSurfaceModifier(isSelected: sel, accent: theme.accent))
                                .adaptiveGlassMorphID("chip-\(sec.rawValue)", in: glassNamespace)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !isEmbedded {
                Button {
                    Haptics.selection()
                    withAnimation(MusicDesignTokens.springMotion) {
                        activeSection = (activeSection == .browse) ? lastNonBrowseSection : .browse
                    }
                } label: {
                    Image(systemName: activeSection == .browse ? "xmark" : "magnifyingglass")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(activeSection == .browse ? theme.accent : theme.ink)
                        .frame(width: 40, height: 40)
                        .adaptiveMusicGlass(shape: .capsule, interactive: true)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppStrings.t("Cari musik", en: "Search music"))

                utilitiesMenuButton
            }
        }
    }

    // MARK: - Active Section Switcher

    @ViewBuilder
    private var activeSectionContent: some View {
        switch activeSection {
        case .forYou:
            MusicHomeFeedView(
                discoverShelves: discoverShelves,
                isLoadingDiscover: isLoadingDiscover,
                activePlaylistName: activePlaylistName,
                onOpenPlaylist: { plName in
                    selectedPlaylist = plName
                    activeSheet = .playlistDetail(plName)
                },
                onSelectArtist: { activeSheet = .artist($0) },
                onDismissIfModal: onDismissIfModal
            )

        case .together:
            MusicTogetherLibraryView(
                onOpenPlaylistDetail: { plName in
                    selectedPlaylist = plName
                    activeSheet = .playlistDetail(plName)
                },
                onCreatePlaylist: { activeSheet = .createPlaylist },
                onImportLink: { activeSheet = .multiImport },
                onRequestDeletePlaylist: { playlistToDelete = $0 },
                onOpenSongChat: { activeSheet = .songChat($0) },
                onDismissIfModal: onDismissIfModal
            )

        case .partner:
            MusicPartnerExperienceView(
                activePlaylistName: activePlaylistName,
                onSelectArtist: { activeSheet = .artist($0) },
                onOpenSongChat: { activeSheet = .songChat($0) },
                onDismissIfModal: onDismissIfModal
            )

        case .charts:
            MusicChartsView(
                chartsRegion: $chartsRegion,
                chartsData: chartsData,
                isLoadingCharts: isLoadingCharts,
                activePlaylistName: activePlaylistName,
                onSelectArtist: { activeSheet = .artist($0) },
                onOpenSongChat: { activeSheet = .songChat($0) },
                onDismissIfModal: onDismissIfModal
            )

        case .browse:
            MusicSearchBrowseView(
                query: $query,
                activeCategory: $activeBrowseCategory,
                unifiedSearch: $unifiedSearch,
                isSearching: $isSearching,
                discoverShelves: discoverShelves,
                activePlaylistName: activePlaylistName,
                onRunSearch: {
                    activeBrowseCategory = nil
                    Task { await runUnifiedSearch(rawQuery: query) }
                },
                onSelectCategory: { category in
                    activeBrowseCategory = category
                    query = ""
                    Task { await runUnifiedSearch(rawQuery: category.query) }
                },
                onClearCategory: {
                    activeBrowseCategory = nil
                    unifiedSearch = nil
                },
                onSelectArtist: { activeSheet = .artist($0) },
                onSelectAlbum: { activeSheet = .album($0) },
                onOpenSongChat: { activeSheet = .songChat($0) },
                onDismissIfModal: onDismissIfModal
            )
        }
    }

    // MARK: - Actions

    private func runUnifiedSearch(rawQuery: String) async {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }
        unifiedSearch = await YouTubeMusicEngine.shared.searchUnified(query: trimmed)
    }

    private func loadCharts(region: String) async {
        isLoadingCharts = true
        defer { isLoadingCharts = false }
        chartsData = await YouTubeMusicEngine.shared.fetchCharts(regionCode: region)
    }

    private func refreshAllData() async {
        async let shared: Void = store.refreshSharedMusicExperience()
        let shelves = await YouTubeMusicEngine.shared.fetchHomeShelves()
        if !shelves.isEmpty { discoverShelves = shelves }
        if activeSection == .charts {
            await loadCharts(region: chartsRegion)
        }
        _ = await shared
    }
}

private struct MusicChipSurfaceModifier: ViewModifier {
    let isSelected: Bool
    let accent: Color

    func body(content: Content) -> some View {
        if isSelected {
            content.background(accent, in: Capsule())
        } else {
            content.adaptiveMusicGlass(shape: .capsule, interactive: true)
        }
    }
}

private struct MusicScrollBottomPadding: ViewModifier {
    let isEmbedded: Bool

    func body(content: Content) -> some View {
        if isEmbedded {
            content.tabContentBottomInset()
        } else {
            content.padding(.bottom, 44)
        }
    }
}
