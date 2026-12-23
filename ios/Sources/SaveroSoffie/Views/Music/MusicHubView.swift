import PhotosUI
import SwiftUI
import UIKit

// MARK: - "Musik Kita" Hub (/unslop Redesign: Gambar 1 Calm Inline Tabs + Figma Spotify Grid/Artists + Multi-Platform Import + Partner Tab + Charts)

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
                            .font(.system(size: 15, weight: .semibold))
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
    var onDismissIfModal: (() -> Void)? = nil

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    private enum HubSection: String, CaseIterable {
        case forYou
        case together
        case partner
        case charts
    }

    @State private var activeSection: HubSection = .forYou
    @State private var isSearchExpanded = false
    @State private var query = ""
    @State private var unifiedSearch: MusicUnifiedSearchResult?
    @State private var isSearching = false
    @State private var selectedPlaylist: String = ""
    @State private var discoverShelves: [MusicShelf] = []
    @State private var isLoadingDiscover = false
    @State private var chartsRegion: String = "ID"
    @State private var chartsData: MusicChartsPayload?
    @State private var isLoadingCharts = false

    // Navigation & Custom Playlist Creator Sheets
    @State private var showSpotifyImport = false
    @State private var showCreatePlaylist = false
    @State private var newPlaylistNameDraft = ""
    @State private var newPlaylistDescDraft = ""
    @State private var newPlaylistCoverItem: PhotosPickerItem?
    @State private var newPlaylistCoverUIImage: UIImage?
    @State private var pickedPlaylistCoverItem: PhotosPickerItem?
    @State private var isUploadingPlaylistCover = false
    @State private var playlistToDelete: String?
    @State private var showAudioStudio = false
    @State private var showVinylStudio = false
    @State private var selectedArtistTarget: ArtistNavigationTarget?
    @State private var selectedAlbumSummary: MusicAlbumSummary?
    @State private var songChatTrack: MusicTrack?

    // Multi-Platform Importer State
    @State private var importLinkDraft = ""
    @State private var isImportingLink = false
    @State private var importStatusText: String?

    private var activePlaylistName: String? {
        if !selectedPlaylist.isEmpty && store.couplePlaylistNames.contains(selectedPlaylist) {
            return selectedPlaylist
        }
        return store.couplePlaylistNames.first
    }

    private var filteredPlaylistRows: [CoupleMusicTrackRow] {
        guard let name = activePlaylistName else { return [] }
        return store.coupleMusicTracks.filter { $0.playlistName == name }
    }

    private func sectionLabel(_ s: HubSection) -> String {
        switch s {
        case .forYou: return AppStrings.t("Untukmu", en: "For You")
        case .together: return AppStrings.t("Berdua", en: "Library")
        case .partner: return store.partnerDisplayName
        case .charts: return "Charts"
        }
    }

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 0) {
            // Calm Single-Row Navigation Bar (Gambar 1 inline text tabs + Figma quiet icon actions)
            topNavigationStrip
                .padding(.horizontal, 18)
                .padding(.top, isEmbedded ? 2 : 6)
                .padding(.bottom, 10)

            if isSearchExpanded {
                searchInputBar
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    if isSearchExpanded && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        unifiedSearchSection
                    } else {
                        switch activeSection {
                        case .forYou:
                            forYouContent
                        case .together:
                            togetherLibraryContent
                        case .partner:
                            partnerExperienceContent
                        case .charts:
                            chartsContent
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, isEmbedded ? 140 : 40)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
        .sheet(isPresented: $showSpotifyImport) {
            multiPlatformImportSheet
                .applyAppTheme()
        }
        .sheet(isPresented: $showCreatePlaylist) {
            createPlaylistSheet
                .applyAppTheme()
        }
        .alert("Hapus Playlist?", isPresented: Binding(
            get: { playlistToDelete != nil },
            set: { if !$0 { playlistToDelete = nil } }
        )) {
            Button("Batal", role: .cancel) { playlistToDelete = nil }
            Button("Hapus", role: .destructive) {
                if let target = playlistToDelete {
                    playlistToDelete = nil
                    Task { await store.deleteCustomPlaylist(name: target) }
                }
            }
        } message: {
            Text("Playlist \"\(playlistToDelete ?? "")\" beserta daftar lagunya akan dihapus untuk kalian berdua.")
        }
        .sheet(isPresented: $showAudioStudio) {
            AudioStudioSheetView()
                .applyAppTheme()
        }
        .sheet(isPresented: $showVinylStudio) {
            VinylStudioSheetView()
                .applyAppTheme()
        }
        .sheet(item: $selectedArtistTarget) { target in
            ArtistProfileSheetView(target: target)
                .environment(store)
                .applyAppTheme()
        }
        .sheet(item: $selectedAlbumSummary) { alb in
            AlbumDetailSheetView(album: alb, onSelectArtist: { bid, name in
                selectedAlbumSummary = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    selectedArtistTarget = ArtistNavigationTarget(id: bid ?? "resolve:\(name)", browseId: bid, fallbackName: name)
                }
            })
            .environment(store)
            .applyAppTheme()
        }
        .sheet(item: $songChatTrack) { tr in
            LiveSongChatSheetView(track: tr, accentColor: theme.accent)
                .environment(store)
                .applyAppTheme()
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
        .onChange(of: pickedPlaylistCoverItem) { _, item in
            guard let item, let targetName = activePlaylistName else { return }
            pickedPlaylistCoverItem = nil
            Task {
                isUploadingPlaylistCover = true
                defer { isUploadingPlaylistCover = false }
                if let raw = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: raw) {
                    await store.updateCustomPlaylistArtwork(name: targetName, image: img)
                }
            }
        }
        .onChange(of: newPlaylistCoverItem) { _, item in
            guard let item else { return }
            Task {
                if let raw = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: raw) {
                    await MainActor.run { newPlaylistCoverUIImage = img }
                }
            }
        }
    }

    // MARK: - Top Minimal Inline Navigation Strip (/unslop)

    private var topNavigationStrip: some View {
        HStack(spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(HubSection.allCases, id: \.self) { sec in
                        let sel = activeSection == sec && !isSearchExpanded
                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) {
                                isSearchExpanded = false
                                activeSection = sec
                            }
                        } label: {
                            VStack(spacing: 5) {
                                HStack(spacing: 4) {
                                    Text(sectionLabel(sec))
                                        .font(.system(size: 14.5, weight: sel ? .semibold : .regular))
                                        .foregroundStyle(sel ? theme.ink : theme.mutedInk)
                                    if sec == .partner && (music.partnerListening?.isPlaying == true || store.partnerMusicState?.isPlaying == true) {
                                        Circle()
                                            .fill(SemanticPalette.success)
                                            .frame(width: 5.5, height: 5.5)
                                    }
                                }
                                Rectangle()
                                    .fill(sel ? theme.accent : Color.clear)
                                    .frame(height: 2)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Quiet Search Icon
            Button {
                Haptics.tap()
                withAnimation(.easeOut(duration: 0.2)) {
                    isSearchExpanded.toggle()
                    if !isSearchExpanded {
                        query = ""
                        unifiedSearch = nil
                    }
                }
            } label: {
                Image(systemName: isSearchExpanded ? "xmark" : "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isSearchExpanded ? theme.accent : theme.ink)
                    .frame(width: 34, height: 34)
                    .background(theme.surface, in: Circle())
            }
            .buttonStyle(.plain)

            // Quiet Utilities Menu (Import Link | Audio Studio | Vinyl Studio | Dengar Bareng)
            Menu {
                Button {
                    showCreatePlaylist = true
                } label: {
                    Label(AppStrings.t("Buat Playlist Baru", en: "New Playlist"), systemImage: "folder.badge.plus")
                }
                Button {
                    showSpotifyImport = true
                } label: {
                    Label(AppStrings.t("Import Link Spotify / YTM", en: "Import Spotify / YTM Link"), systemImage: "link.badge.plus")
                }
                Button {
                    showAudioStudio = true
                } label: {
                    Label("Audio Studio · Dolby & AutoMix", systemImage: "slider.vertical.3")
                }
                Button {
                    showVinylStudio = true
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
                        music.isJamActive ? AppStrings.t("Keluar Dengar Bareng", en: "Leave Listen Together") : AppStrings.t("Mulai Dengar Bareng", en: "Start Listen Together"),
                        systemImage: "person.2.wave.2"
                    )
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 34, height: 34)
                    .background(theme.surface, in: Circle())
            }
        }
    }

    private var searchInputBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.mutedInk)

            TextField(AppStrings.t("Cari lagu, artis, atau album", en: "Search songs, artists, or albums"), text: $query)
                .font(.system(size: 14.5))
                .foregroundStyle(theme.ink)
                .submitLabel(.search)
                .onSubmit { Task { await runUnifiedSearch() } }

            if isSearching {
                ProgressView().controlSize(.small)
            } else if !query.isEmpty {
                Button {
                    query = ""
                    unifiedSearch = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.mutedInk)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))
    }

    // MARK: - TAB 1: UNTUKMU (Figma 2-Col Quick Grid + Jump Back In + Circular Artists + Discover)

    @ViewBuilder
    private var forYouContent: some View {
        // Live Partner / Jam Banner (shown cleanly only when relevant or as a single calm row)
        livePartnerStrip

        // 1. Figma Spotify 2-Column Quick-Access Grid (Playlists & Top Recent)
        quickAccessGrid

        // 2. Jump Back In (Recently Played — Square Covers)
        if !music.recentlyPlayed.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppStrings.t("Putar Lagi", en: "Jump back in"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(music.recentlyPlayed.prefix(12)) { track in
                            squareTrackCard(track: track, size: 124)
                        }
                    }
                }
            }
        }

        // 3. Favorite Artists (Circular Portraits — Figma 244:1844!)
        if !quickFavoriteArtists.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppStrings.t("Artis Favorit", en: "Your favourite artists"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(quickFavoriteArtists) { art in
                            Button {
                                Haptics.tap()
                                selectedArtistTarget = ArtistNavigationTarget(
                                    id: art.id.hasPrefix("UC") ? art.id : "resolve:\(art.name)",
                                    browseId: art.id.hasPrefix("UC") ? art.id : nil,
                                    fallbackName: art.name
                                )
                            } label: {
                                VStack(spacing: 7) {
                                    Group {
                                        if let u = art.resolvedArtworkURL {
                                            CachedRemoteImage(url: u, maxPixelSize: 220) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: { theme.surface2 }
                                        } else {
                                            ZStack {
                                                theme.surface2
                                                Text(String(art.name.prefix(1)))
                                                    .font(.system(size: 26, weight: .semibold))
                                                    .foregroundStyle(theme.secondaryInk)
                                            }
                                        }
                                    }
                                    .frame(width: 92, height: 92)
                                    .clipShape(Circle())

                                    Text(art.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                }
                                .frame(width: 96)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }

        // 4. YouTube Music Discover Shelves
        if isLoadingDiscover {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(AppStrings.t("Memuat rekomendasi...", en: "Loading picks..."))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryInk)
            }
        } else {
            ForEach(discoverShelves.prefix(4)) { shelf in
                VStack(alignment: .leading, spacing: 12) {
                    Text(shelf.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.ink)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(shelf.tracks.prefix(12)) { track in
                                squareTrackCard(track: track, size: 128)
                            }
                        }
                    }
                }
            }
        }
    }

    private var quickFavoriteArtists: [MusicArtistSummary] {
        var result: [MusicArtistSummary] = []
        var seen = Set<String>()
        for f in store.followedArtists where f.profile == store.activeProfile.rawValue {
            if seen.insert(f.name.lowercased()).inserted {
                result.append(f.toSummary())
            }
        }
        for tr in music.recentlyPlayed {
            let name = tr.artist.components(separatedBy: CharacterSet(charactersIn: ",&•")).first?.trimmingCharacters(in: .whitespaces) ?? tr.artist
            guard !name.isEmpty, name != "YouTube Music", seen.insert(name.lowercased()).inserted else { continue }
            result.append(MusicArtistSummary(id: "name-\(name)", name: name, artworkUrl: tr.artworkUrl, subtitle: nil, chartRank: nil, chartRegion: nil))
        }
        return Array(result.prefix(10))
    }

    @ViewBuilder
    private var livePartnerStrip: some View {
        if music.isJamActive {
            HStack(spacing: 12) {
                Circle()
                    .fill(SemanticPalette.success)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppStrings.t("Dengar Bareng Aktif", en: "Listen Together"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    if let t = music.currentTrack {
                        Text("\(t.title) · \(t.artist)")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button {
                    Haptics.tap()
                    if music.hasActiveTrack {
                        onDismissIfModal?()
                        music.isFullPlayerPresented = true
                    } else {
                        music.leaveListenTogether()
                    }
                } label: {
                    Text(music.hasActiveTrack ? AppStrings.t("Buka", en: "Open") : AppStrings.t("Keluar", en: "Leave"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6))
        } else if let partner = music.partnerListening, let pTrack = partner.track, partner.isPlaying {
            partnerLiveRow(track: pTrack, isLiveNow: true, subtitle: "\(store.partnerDisplayName) sedang memutar")
        } else if let persisted = store.partnerMusicState {
            partnerLiveRow(
                track: persisted.toMusicTrack(),
                isLiveNow: persisted.isPlaying,
                subtitle: persisted.isPlaying ? "\(store.partnerDisplayName) sedang memutar" : "Terakhir diputar \(store.partnerDisplayName)"
            )
        }
    }

    private func partnerLiveRow(track: MusicTrack, isLiveNow: Bool, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Group {
                if let u = track.resolvedArtworkURL {
                    CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                        img.resizable().scaledToFill()
                    } placeholder: { theme.surface2 }
                } else { theme.surface2 }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if isLiveNow {
                        Circle().fill(SemanticPalette.success).frame(width: 6, height: 6)
                    }
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isLiveNow ? theme.accent : theme.secondaryInk)
                }
                Text("\(track.title) · \(track.artist)")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                Haptics.medium()
                onDismissIfModal?()
                if isLiveNow && music.partnerListening?.track != nil {
                    music.joinPartnerListening()
                } else {
                    music.playTrackWithRadio(track, autoOpenPlayer: true)
                }
            } label: {
                Text(isLiveNow ? AppStrings.t("Gabung", en: "Join") : AppStrings.t("Putar", en: "Play"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isLiveNow ? theme.accentInk : theme.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(isLiveNow ? theme.accent : theme.surface2, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))
    }

    private var quickAccessGrid: some View {
        let playlistCards: [(title: String, artwork: URL?, action: () -> Void)] = {
            var items: [(String, URL?, () -> Void)] = []
            for pl in store.couplePlaylistNames.prefix(4) {
                let rows = store.coupleMusicTracks.filter { $0.playlistName == pl }
                items.append((pl, store.playlistCoverURL(named: pl), {
                    selectedPlaylist = pl
                    if !rows.isEmpty {
                        music.playQueue(rows.map { $0.toMusicTrack() }, startingAt: 0, autoOpenPlayer: true)
                        onDismissIfModal?()
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) { activeSection = .together }
                    }
                }))
            }
            for tr in music.recentlyPlayed.prefix(max(0, 6 - items.count)) {
                items.append((tr.title, tr.resolvedArtworkURL, {
                    music.playTrackWithRadio(tr, autoOpenPlayer: true)
                    onDismissIfModal?()
                }))
            }
            return Array(items.prefix(6))
        }()

        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Array(playlistCards.enumerated()), id: \.offset) { _, item in
                Button {
                    Haptics.tap()
                    item.action()
                } label: {
                    HStack(spacing: 10) {
                        Group {
                            if let u = item.artwork {
                                CachedRemoteImage(url: u, maxPixelSize: 120) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: { theme.surface2 }
                            } else {
                                ZStack {
                                    theme.surface2
                                    Image(systemName: "music.note")
                                        .font(.system(size: 14))
                                        .foregroundStyle(theme.mutedInk)
                                }
                            }
                        }
                        .frame(width: 48, height: 48)
                        .clipped()

                        Text(item.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - TAB 2: BERDUA (Figma Library Style + Shared Playlists + Song Chat Memories)

    @ViewBuilder
    private var togetherLibraryContent: some View {
        let playlists = store.couplePlaylistNames
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(AppStrings.t("Playlist Berdua", en: "Shared Playlists"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Button {
                    Haptics.tap()
                    showCreatePlaylist = true
                } label: {
                    Label(AppStrings.t("Baru", en: "New"), systemImage: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.ink)
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.tap()
                    showSpotifyImport = true
                } label: {
                    Label(AppStrings.t("Import", en: "Import"), systemImage: "link")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                }
                .buttonStyle(.plain)

                if !filteredPlaylistRows.isEmpty {
                    Button {
                        Haptics.medium()
                        let tracks = filteredPlaylistRows.map { $0.toMusicTrack() }
                        music.playQueue(tracks, startingAt: 0, autoOpenPlayer: true)
                        onDismissIfModal?()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.accentInk)
                            .offset(x: 1)
                            .frame(width: 34, height: 34)
                            .background(theme.accent, in: Circle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.92))
                }
            }

            if playlists.isEmpty {
                VStack(spacing: 12) {
                    Text(AppStrings.t("Belum ada playlist", en: "No playlists yet"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Text(AppStrings.t("Buat playlist kamu sendiri atau import langsung dari Spotify, YouTube Music, dan Apple Music.", en: "Create your own playlist or import from Spotify, YouTube Music, or Apple Music."))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        Button {
                            Haptics.tap()
                            showCreatePlaylist = true
                        } label: {
                            Text(AppStrings.t("Buat Playlist", en: "Create Playlist"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.accentInk)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(theme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.tap()
                            showSpotifyImport = true
                        } label: {
                            Text(AppStrings.t("Import Link", en: "Import Link"))
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(theme.surface2, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .padding(.horizontal, 18)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(playlists, id: \.self) { name in
                            let sel = activePlaylistName == name
                            let count = store.coupleMusicTracks.filter { $0.playlistName == name }.count
                            Button {
                                Haptics.selection()
                                withAnimation(.easeOut(duration: 0.16)) { selectedPlaylist = name }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(name)
                                        .font(.system(size: 13, weight: sel ? .semibold : .regular))
                                    if count > 0 {
                                        Text("\(count)")
                                            .font(.system(size: 11.5).monospacedDigit())
                                            .opacity(0.65)
                                    }
                                }
                                .foregroundStyle(sel ? theme.ink : theme.secondaryInk)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(sel ? theme.surface2 : theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(sel ? theme.accent.opacity(0.65) : theme.separator.opacity(0.5), lineWidth: sel ? 1 : 0.5))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    playlistToDelete = name
                                } label: {
                                    Label("Hapus Playlist \"\(name)\"", systemImage: "trash")
                                }
                            }
                        }

                        Button {
                            Haptics.tap()
                            showCreatePlaylist = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.secondaryInk)
                                .frame(width: 32, height: 32)
                                .background(theme.surface, in: Circle())
                                .overlay(Circle().strokeBorder(theme.separator.opacity(0.5), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Spotify-Style Playlist Hero Header (Custom Gallery Cover + Total Hours/Minutes + Clean Icon Actions!)
                if let activeName = activePlaylistName {
                    spotifyStylePlaylistHeader(name: activeName)
                }

                if filteredPlaylistRows.isEmpty, let activeName = activePlaylistName {
                    VStack(spacing: 10) {
                        Text(AppStrings.t("Belum ada lagu di \"\(activeName)\"", en: "No songs in \"\(activeName)\""))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                        HStack(spacing: 14) {
                            Button {
                                withAnimation(.easeOut(duration: 0.18)) { isSearchExpanded = true }
                            } label: {
                                Text(AppStrings.t("Cari Lagu", en: "Search Songs"))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(theme.accent)
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                playlistToDelete = activeName
                            } label: {
                                Text(AppStrings.t("Hapus Playlist", en: "Delete Playlist"))
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(filteredPlaylistRows.enumerated()), id: \.element.id) { idx, row in
                            let tr = row.toMusicTrack()
                            trackListRow(
                                track: tr,
                                extraMeta: row.addedBy,
                                onPlay: {
                                    let all = filteredPlaylistRows.map { $0.toMusicTrack() }
                                    music.playQueue(all, startingAt: idx, autoOpenPlayer: true)
                                    onDismissIfModal?()
                                },
                                onRemove: {
                                    Task { await store.removeTrackFromCouplePlaylist(row) }
                                }
                            )
                        }
                    }
                }
            }
        }

        // Recent Couple Song Notes / Memories
        if !store.recentMusicSongNotes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppStrings.t("Catatan Lagu Berdua", en: "Song Memories"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)

                VStack(spacing: 8) {
                    ForEach(store.recentMusicSongNotes.prefix(6)) { note in
                        Button {
                            Haptics.tap()
                            let tr = MusicTrack(
                                id: note.youtubeVideoId,
                                youtubeVideoId: note.youtubeVideoId,
                                title: note.songTitle,
                                artist: note.songArtist,
                                album: nil,
                                durationSeconds: 0,
                                artworkUrl: nil,
                                previewUrl: nil
                            )
                            songChatTrack = tr
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(note.authorProfile)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(theme.accent)
                                    Text("· \(note.songTitle)")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                Text(note.body)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - TAB 3: BAGIAN PASANGAN (Shared Experience — Live/Last Played, Partner Top Songs, Taste Match, Partner's Artists)

    @ViewBuilder
    private var partnerExperienceContent: some View {
        let partnerName = store.partnerDisplayName
        let partnerTracksAdded = store.coupleMusicTracks.filter { $0.addedBy == store.activeProfile.partner.rawValue }
        let partnerFollowed = store.followedArtists.filter { $0.profile == store.activeProfile.partner.rawValue }

        // 1. Live / Last Played Status Card
        if let live = music.partnerListening, let tr = live.track, live.isPlaying {
            partnerLiveRow(track: tr, isLiveNow: true, subtitle: "\(partnerName) sedang mendengarkan sekarang")
        } else if let st = store.partnerMusicState {
            partnerLiveRow(
                track: st.toMusicTrack(),
                isLiveNow: st.isPlaying,
                subtitle: st.isPlaying ? "\(partnerName) sedang mendengarkan" : "Terakhir didengar \(partnerName)"
            )
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(partnerName) belum memutar lagu akhir-akhir ini")
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(theme.ink)
                Text("Begitu \(partnerName) memutar lagu, aktivitas dan lagu favoritnya otomatis muncul di sini.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryInk)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }

        // 2. Shared Taste Match ("Sama-Sama Kalian Suka")
        if !store.sharedTasteTracks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppStrings.t("Sama-Sama Kalian Suka", en: "Shared Favourites"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(store.sharedTasteTracks.prefix(12)) { track in
                            squareTrackCard(track: track, size: 120)
                        }
                    }
                }
            }
        }

        // 3. Partner's Most Played ("Sering Diputar Soffie")
        if !store.partnerTopTracks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Sering Diputar \(partnerName)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)

                LazyVStack(spacing: 4) {
                    ForEach(Array(store.partnerTopTracks.enumerated()), id: \.offset) { idx, entry in
                        trackListRow(
                            track: entry.track,
                            extraMeta: "\(entry.playCount)x diputar",
                            onPlay: {
                                music.playQueue(store.partnerTopTracks.map(\.track), startingAt: idx, autoOpenPlayer: true)
                                onDismissIfModal?()
                            }
                        )
                    }
                }
            }
        }

        // 4. Partner's Saved Picks
        if !partnerTracksAdded.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Disimpan oleh \(partnerName)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)

                LazyVStack(spacing: 4) {
                    ForEach(Array(partnerTracksAdded.prefix(10).enumerated()), id: \.element.id) { idx, row in
                        trackListRow(
                            track: row.toMusicTrack(),
                            extraMeta: row.playlistName,
                            onPlay: {
                                music.playQueue(partnerTracksAdded.map { $0.toMusicTrack() }, startingAt: idx, autoOpenPlayer: true)
                                onDismissIfModal?()
                            }
                        )
                    }
                }
            }
        }

        // 5. Partner's Followed Artists
        if !partnerFollowed.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Artis Diikuti \(partnerName)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(partnerFollowed) { art in
                            Button {
                                Haptics.tap()
                                selectedArtistTarget = ArtistNavigationTarget(id: art.artistBrowseId, browseId: art.artistBrowseId, fallbackName: art.name)
                            } label: {
                                VStack(spacing: 7) {
                                    Group {
                                        if let u = art.toSummary().resolvedArtworkURL {
                                            CachedRemoteImage(url: u, maxPixelSize: 200) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: { theme.surface2 }
                                        } else { theme.surface2 }
                                    }
                                    .frame(width: 84, height: 84)
                                    .clipShape(Circle())

                                    Text(art.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                }
                                .frame(width: 88)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - TAB 4: CHARTS (Real Top 40 Indonesia & Global Artists + Songs)

    @ViewBuilder
    private var chartsContent: some View {
        HStack(spacing: 10) {
            ForEach([("ID", "Indonesia"), ("US", "Global")], id: \.0) { code, label in
                let sel = chartsRegion == code
                Button {
                    Haptics.selection()
                    chartsRegion = code
                } label: {
                    Text(label)
                        .font(.system(size: 13, weight: sel ? .semibold : .regular))
                        .foregroundStyle(sel ? theme.ink : theme.secondaryInk)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(sel ? theme.surface2 : theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(sel ? theme.accent.opacity(0.65) : theme.separator.opacity(0.5), lineWidth: sel ? 1 : 0.5))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }

        if isLoadingCharts && chartsData == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Memuat tangga lagu...")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryInk)
            }
            .padding(.vertical, 24)
        } else if let charts = chartsData {
            if !charts.topArtists.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Artis Teratas · \(charts.regionTitle)")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.ink)

                    LazyVStack(spacing: 4) {
                        ForEach(charts.topArtists.prefix(20)) { art in
                            Button {
                                Haptics.tap()
                                selectedArtistTarget = ArtistNavigationTarget(id: art.id, browseId: art.id, fallbackName: art.name)
                            } label: {
                                HStack(spacing: 12) {
                                    Text("\(art.chartRank ?? 0)")
                                        .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle((art.chartRank ?? 99) <= 3 ? theme.accent : theme.mutedInk)
                                        .frame(width: 24)

                                    Group {
                                        if let u = art.resolvedArtworkURL {
                                            CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: { theme.surface2 }
                                        } else { theme.surface2 }
                                    }
                                    .frame(width: 46, height: 46)
                                    .clipShape(Circle())

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(art.name)
                                            .font(.system(size: 14.5, weight: .medium))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                        if let sub = art.subtitle {
                                            Text(sub)
                                                .font(.system(size: 12))
                                                .foregroundStyle(theme.secondaryInk)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(theme.mutedInk)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !charts.topSongs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Lagu Populer · \(charts.regionTitle)")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.ink)

                    LazyVStack(spacing: 4) {
                        ForEach(Array(charts.topSongs.prefix(15).enumerated()), id: \.offset) { idx, track in
                            trackListRow(
                                track: track,
                                rankNumber: idx + 1,
                                extraMeta: "",
                                onPlay: {
                                    music.playQueue(charts.topSongs, startingAt: idx, autoOpenPlayer: true)
                                    onDismissIfModal?()
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Unified Search Section (Artists + Songs + Albums — Figma 244:2248!)

    @ViewBuilder
    private var unifiedSearchSection: some View {
        if isSearching {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Mencari...")
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryInk)
            }
            .padding(.top, 16)
        } else if let res = unifiedSearch {
            if !res.artists.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(AppStrings.t("Artis", en: "Artists"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)

                    ForEach(res.artists.prefix(4)) { art in
                        Button {
                            Haptics.tap()
                            selectedArtistTarget = ArtistNavigationTarget(id: art.id, browseId: art.id, fallbackName: art.name)
                        } label: {
                            HStack(spacing: 12) {
                                Group {
                                    if let u = art.resolvedArtworkURL {
                                        CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                            img.resizable().scaledToFill()
                                        } placeholder: { theme.surface2 }
                                    } else { theme.surface2 }
                                }
                                .frame(width: 48, height: 48)
                                .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(art.name)
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                    Text(art.subtitle ?? "Artis")
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.secondaryInk)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !res.songs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(AppStrings.t("Lagu", en: "Songs"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)

                    LazyVStack(spacing: 4) {
                        ForEach(res.songs.prefix(12)) { track in
                            trackListRow(
                                track: track,
                                extraMeta: track.formattedDuration,
                                onPlay: {
                                    music.playTrackWithRadio(track, autoOpenPlayer: true)
                                    onDismissIfModal?()
                                }
                            )
                        }
                    }
                }
            }

            if !res.albums.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(AppStrings.t("Album", en: "Albums"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(res.albums.prefix(8)) { alb in
                                Button {
                                    Haptics.tap()
                                    selectedAlbumSummary = alb
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Group {
                                            if let u = alb.resolvedArtworkURL {
                                                CachedRemoteImage(url: u, maxPixelSize: 240) { img in
                                                    img.resizable().scaledToFill()
                                                } placeholder: { theme.surface2 }
                                            } else { theme.surface2 }
                                        }
                                        .frame(width: 120, height: 120)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                        Text(alb.title)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                        Text(alb.artist)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(theme.secondaryInk)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 120, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        } else {
            Text(AppStrings.t("Tekan Cari di keyboard untuk mencari lagu, artis, atau album.", en: "Press Search to find songs, artists, or albums."))
                .font(.system(size: 13.5))
                .foregroundStyle(theme.mutedInk)
                .padding(.top, 16)
        }
    }

    // MARK: - Clean Reusable Components (/unslop)

    private func squareTrackCard(track: MusicTrack, size: CGFloat) -> some View {
        Button {
            Haptics.tap()
            music.playTrackWithRadio(track, autoOpenPlayer: true)
            onDismissIfModal?()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if let u = track.resolvedArtworkURL {
                        CachedRemoteImage(url: u, maxPixelSize: 260) { img in
                            img.resizable().scaledToFill()
                        } placeholder: { theme.surface2 }
                    } else { theme.surface2 }
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text(track.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
            }
            .frame(width: size, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                selectedArtistTarget = ArtistNavigationTarget(id: "resolve:\(track.artist)", browseId: nil, fallbackName: track.artist)
            } label: {
                Label("Lihat Artis · \(track.artist)", systemImage: "person.circle")
            }
            Button {
                music.appendToQueue(track)
            } label: {
                Label("Tambahkan ke Antrean", systemImage: "text.badge.plus")
            }
            Button {
                Task { await store.toggleTrackSavedInCoupleLibrary(track, playlistName: activePlaylistName) }
            } label: {
                Label("Simpan ke \(activePlaylistName ?? store.defaultSavePlaylistName)", systemImage: "heart")
            }
        }
    }

    private func trackListRow(
        track: MusicTrack,
        rankNumber: Int? = nil,
        extraMeta: String,
        onPlay: @escaping () -> Void,
        onRemove: (() -> Void)? = nil
    ) -> some View {
        let isCurrent = music.currentTrack?.id == track.id
        let targetPl = activePlaylistName ?? store.defaultSavePlaylistName
        let isSaved = store.isTrackSavedInCoupleLibrary(track, playlistName: targetPl)
        return HStack(spacing: 12) {
            if let rankNumber {
                Text("\(rankNumber)")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(rankNumber <= 3 ? theme.accent : theme.mutedInk)
                    .frame(width: 22)
            }

            Button(action: onPlay) {
                HStack(spacing: 11) {
                    Group {
                        if let u = track.resolvedArtworkURL {
                            CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { theme.surface2 }
                        } else {
                            ZStack {
                                theme.surface2
                                Image(systemName: "music.note").foregroundStyle(theme.mutedInk)
                            }
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(track.title)
                            .font(.system(size: 14.5, weight: isCurrent ? .semibold : .medium))
                            .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                            .lineLimit(1)

                        let sub = extraMeta.isEmpty ? track.artist : "\(track.artist) · \(extraMeta)"
                        Text(sub)
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    selectedArtistTarget = ArtistNavigationTarget(id: "resolve:\(track.artist)", browseId: nil, fallbackName: track.artist)
                } label: {
                    Label("Lihat Artis · \(track.artist)", systemImage: "person.circle")
                }
                Button {
                    music.appendToQueue(track)
                    store.showBanner("Masuk antrean: \(track.title)")
                } label: {
                    Label("Tambahkan ke Antrean", systemImage: "text.badge.plus")
                }
                Button {
                    songChatTrack = track
                } label: {
                    Label("Obrolan Lagu Ini", systemImage: "bubble.left")
                }
                if let onRemove {
                    Divider()
                    Button(role: .destructive) {
                        onRemove()
                    } label: {
                        Label("Hapus dari Playlist", systemImage: "trash")
                    }
                } else {
                    Button {
                        Task { await store.toggleTrackSavedInCoupleLibrary(track, playlistName: targetPl) }
                    } label: {
                        Label(isSaved ? "Hapus dari \(targetPl)" : "Simpan ke \(targetPl)", systemImage: isSaved ? "heart.slash" : "heart")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.mutedInk)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.vertical, 6)
    }

    private func spotifyStylePlaylistHeader(name: String) -> some View {
        let row = store.playlistRow(named: name)
        let coverURL = store.playlistCoverURL(named: name)
        let durationSummary = store.playlistTotalDurationText(named: name)
        let tracks = filteredPlaylistRows.map { $0.toMusicTrack() }
        let collageURLs = Array(filteredPlaylistRows.compactMap { $0.toMusicTrack().resolvedArtworkURL }.prefix(4))
        let surf2 = theme.surface2
        let muted = theme.mutedInk
        let sep = theme.separator
        let uploading = isUploadingPlaylistCover

        let hasExplicitArtwork = (row?.artworkUrl != nil)

        return HStack(spacing: 14) {
            PhotosPicker(selection: $pickedPlaylistCoverItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    PlaylistCoverArtworkView(
                        coverURL: coverURL,
                        hasExplicitArtwork: hasExplicitArtwork,
                        collageURLs: collageURLs,
                        surf2: surf2,
                        muted: muted,
                        sep: sep
                    )

                    if uploading {
                        ProgressView()
                            .controlSize(.small)
                            .padding(6)
                            .background(.ultraThinMaterial, in: Circle())
                            .padding(6)
                    } else {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Color.black.opacity(0.62), in: Circle())
                            .padding(6)
                    }
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 5) {
                Text(name)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(2)

                if let desc = row?.description, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(2)
                }

                Text(durationSummary)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.mutedInk)

                HStack(spacing: 10) {
                    if !tracks.isEmpty {
                        Button {
                            Haptics.medium()
                            music.playQueue(tracks, startingAt: 0, autoOpenPlayer: true)
                            onDismissIfModal?()
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.accentInk)
                                .offset(x: 1)
                                .frame(width: 34, height: 34)
                                .background(theme.accent, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Putar")

                        Button {
                            Haptics.selection()
                            let shuffled = tracks.shuffled()
                            music.playQueue(shuffled, startingAt: 0, autoOpenPlayer: true)
                            onDismissIfModal?()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .frame(width: 34, height: 34)
                                .background(theme.surface2, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Acak")
                    }

                    Button(role: .destructive) {
                        Haptics.tap()
                        playlistToDelete = name
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                            .frame(width: 34, height: 34)
                            .background(theme.surface2, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hapus Playlist")
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6))
    }

    // MARK: - Create Custom Playlist Sheet (With Optional Cover Photo Picker!)

    private var createPlaylistSheet: some View {
        let surf2 = theme.surface2
        let muted = theme.mutedInk
        let sep = theme.separator
        let pickedImg = newPlaylistCoverUIImage
        return NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    PhotosPicker(selection: $newPlaylistCoverItem, matching: .images) {
                        ZStack(alignment: .bottomTrailing) {
                            Group {
                                if let img = pickedImg {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        surf2
                                        Image(systemName: "photo.badge.plus")
                                            .font(.system(size: 22, weight: .light))
                                            .foregroundStyle(muted)
                                    }
                                }
                            }
                            .frame(width: 78, height: 78)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(sep, lineWidth: 0.6))

                            Image(systemName: "camera.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Color.black.opacity(0.65), in: Circle())
                                .padding(4)
                        }
                    }
                    .buttonStyle(.plain)

                    Text(AppStrings.t("Pilih foto cover dari galeri (opsional) dan beri nama playlist untuk Savero & Soffie.", en: "Pick an optional cover photo and name your shared playlist."))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                }

                TextField(AppStrings.t("Nama playlist", en: "Playlist name"), text: $newPlaylistNameDraft)
                    .font(.system(size: 15))
                    .padding(13)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))

                TextField(AppStrings.t("Catatan singkat (opsional)", en: "Short description (optional)"), text: $newPlaylistDescDraft)
                    .font(.system(size: 14))
                    .padding(13)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))

                Button {
                    let name = newPlaylistNameDraft
                    let desc = newPlaylistDescDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    let pickedImg = newPlaylistCoverUIImage
                    Task {
                        if let created = await store.createCustomPlaylist(name: name, description: desc.isEmpty ? nil : desc) {
                            if let pickedImg {
                                await store.updateCustomPlaylistArtwork(name: created, image: pickedImg)
                            }
                            selectedPlaylist = created
                            activeSection = .together
                            newPlaylistNameDraft = ""
                            newPlaylistDescDraft = ""
                            newPlaylistCoverUIImage = nil
                            newPlaylistCoverItem = nil
                            showCreatePlaylist = false
                        }
                    }
                } label: {
                    Text(AppStrings.t("Buat Playlist", en: "Create Playlist"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(newPlaylistNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(20)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Playlist Baru", en: "New Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.t("Batal", en: "Cancel")) {
                        newPlaylistCoverUIImage = nil
                        newPlaylistCoverItem = nil
                        showCreatePlaylist = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .applyAppTheme()
    }

    // MARK: - Multi-Platform Link Import Sheet (Spotify incl. spotify.link/spoti.fi + YouTube Music + Apple Music)

    private var multiPlatformImportSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(AppStrings.t("Tempel link playlist, lagu, album, atau profil publik Spotify (open.spotify.com/user/...), YouTube Music, atau Apple Music.", en: "Paste any playlist, track, album, or public Spotify profile link, YouTube Music, or Apple Music URL."))
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryInk)

                HStack(spacing: 8) {
                    TextField("https://open.spotify.com/... atau spotify.link/...", text: $importLinkDraft)
                        .font(.system(size: 14))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))

                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            Haptics.tap()
                            importLinkDraft = clip
                        }
                    } label: {
                        Text(AppStrings.t("Tempel", en: "Paste"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if let status = importStatusText {
                    HStack(spacing: 8) {
                        if isImportingLink {
                            ProgressView().controlSize(.small)
                        }
                        Text(status)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                    }
                }

                Button {
                    Task { await runMultiPlatformImport() }
                } label: {
                    Text(isImportingLink ? AppStrings.t("Memproses...", en: "Importing...") : AppStrings.t("Import ke Playlist Berdua", en: "Import to Shared Playlist"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(isImportingLink || importLinkDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(20)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Import Playlist", en: "Import Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.t("Tutup", en: "Close")) { showSpotifyImport = false }
                }
            }
        }
        .presentationDetents([.medium])
        .applyAppTheme()
    }

    // MARK: - Actions

    private func runUnifiedSearch() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }
        unifiedSearch = await YouTubeMusicEngine.shared.searchUnified(query: q)
    }

    private func loadCharts(region: String) async {
        isLoadingCharts = true
        defer { isLoadingCharts = false }
        chartsData = await YouTubeMusicEngine.shared.fetchCharts(regionCode: region)
    }

    private func runMultiPlatformImport() async {
        let raw = importLinkDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isImportingLink = true
        importStatusText = AppStrings.t("Membaca tautan...", en: "Reading link...")
        defer { isImportingLink = false }

        do {
            // Check if user pasted a public Spotify Profile link (`open.spotify.com/user/...`) -> batch-import public playlists + covers!
            if raw.lowercased().contains("spotify.com/user/") {
                importStatusText = "Memindai playlist publik di profil Spotify..."
                let playlistURLs = await YouTubeMusicEngine.shared.extractPublicPlaylistsFromSpotifyProfile(raw)
                if !playlistURLs.isEmpty {
                    var totalPlaylists = 0
                    var totalTracks = 0
                    var lastName: String?
                    for (idx, pUrl) in playlistURLs.enumerated() {
                        importStatusText = "Mengimpor playlist \(idx + 1)/\(playlistURLs.count)..."
                        if let res = try? await YouTubeMusicEngine.shared.importSpotifyLink(pUrl, onProgress: nil),
                           !res.tracks.isEmpty {
                            let plName = String(res.collectionTitle.prefix(32))
                            let saved = await store.saveTracksBatchToCouplePlaylist(
                                res.tracks,
                                playlistName: plName,
                                artworkUrl: res.coverArtworkUrl,
                                isFavorite: true
                            )
                            totalPlaylists += 1
                            totalTracks += saved
                            lastName = plName
                        }
                    }
                    if totalPlaylists > 0 {
                        if let lastName { selectedPlaylist = lastName }
                        activeSection = .together
                        importLinkDraft = ""
                        importStatusText = "Berhasil impor \(totalPlaylists) playlist (\(totalTracks) lagu)"
                        Haptics.success()
                        store.showBanner("Impor profil selesai · \(totalPlaylists) playlist")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { showSpotifyImport = false }
                        return
                    }
                }
            }

            let result = try await YouTubeMusicEngine.shared.importSpotifyLink(raw) { msg in
                Task { @MainActor in
                    importStatusText = msg
                }
            }
            guard !result.tracks.isEmpty else {
                importStatusText = AppStrings.t("Tidak ada lagu yang cocok.", en: "No matching tracks found.")
                return
            }
            let plName = String(result.collectionTitle.prefix(32))
            importStatusText = AppStrings.t("Menyimpan \(result.tracks.count) lagu ke \"\(plName)\"...", en: "Saving \(result.tracks.count) songs...")
            let savedCount = await store.saveTracksBatchToCouplePlaylist(
                result.tracks,
                playlistName: plName,
                artworkUrl: result.coverArtworkUrl,
                isFavorite: true
            )
            selectedPlaylist = plName
            activeSection = .together
            importStatusText = AppStrings.t("Berhasil import \(savedCount) lagu ke \"\(plName)\"", en: "Imported \(savedCount) songs to \"\(plName)\"")
            importLinkDraft = ""
            Haptics.success()
            store.showBanner("Import selesai · \(savedCount) lagu di \"\(plName)\"")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                showSpotifyImport = false
            }
        } catch {
            Haptics.error()
            importStatusText = error.localizedDescription
        }
    }
}

private struct PlaylistCoverArtworkView: View {
    let coverURL: URL?
    let hasExplicitArtwork: Bool
    let collageURLs: [URL]
    let surf2: Color
    let muted: Color
    let sep: Color

    var body: some View {
        Group {
            if let u = coverURL, hasExplicitArtwork {
                CachedRemoteImage(url: u, maxPixelSize: 320) { img in
                    img.resizable().scaledToFill()
                } placeholder: { surf2 }
            } else if collageURLs.count >= 4 {
                VStack(spacing: 1) {
                    HStack(spacing: 1) {
                        CachedRemoteImage(url: collageURLs[0], maxPixelSize: 160) { $0.resizable().scaledToFill() } placeholder: { surf2 }
                            .frame(width: 51, height: 51).clipped()
                        CachedRemoteImage(url: collageURLs[1], maxPixelSize: 160) { $0.resizable().scaledToFill() } placeholder: { surf2 }
                            .frame(width: 51, height: 51).clipped()
                    }
                    HStack(spacing: 1) {
                        CachedRemoteImage(url: collageURLs[2], maxPixelSize: 160) { $0.resizable().scaledToFill() } placeholder: { surf2 }
                            .frame(width: 51, height: 51).clipped()
                        CachedRemoteImage(url: collageURLs[3], maxPixelSize: 160) { $0.resizable().scaledToFill() } placeholder: { surf2 }
                            .frame(width: 51, height: 51).clipped()
                    }
                }
            } else if let u = coverURL {
                CachedRemoteImage(url: u, maxPixelSize: 320) { img in
                    img.resizable().scaledToFill()
                } placeholder: { surf2 }
            } else {
                ZStack {
                    surf2
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(muted)
                }
            }
        }
        .frame(width: 104, height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(sep.opacity(0.6), lineWidth: 0.6))
    }
}
