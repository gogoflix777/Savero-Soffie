import PhotosUI
import SwiftUI
import UIKit

// MARK: - Tab 2: Your Library (Exact Spotify iOS Library List/Grid -> Dedicated Playlist Detail Sheet)

struct MusicTogetherLibraryView: View {
    @Environment(AppStore.self) private var store

    let onOpenPlaylistDetail: (String) -> Void
    let onCreatePlaylist: () -> Void
    let onImportLink: () -> Void
    let onRequestDeletePlaylist: (String) -> Void
    let onOpenSongChat: (MusicTrack) -> Void
    let onDismissIfModal: (() -> Void)?

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var showPlaylistsGrid = false

    var body: some View {
        let _ = theme.palette
        let playlists = store.couplePlaylistNames

        VStack(alignment: .leading, spacing: MusicDesignTokens.sectionGap) {
            VStack(alignment: .leading, spacing: 14) {
                // Exact Spotify "Your Library" Header: Title left, Grid/List + single "+" Menu right
                HStack(spacing: 8) {
                    Text(AppStrings.t("Koleksi Berdua", en: "Your Library"))
                        .font(MusicDesignTokens.sectionTitleFont)
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)

                    Spacer(minLength: 6)

                    AdaptiveMusicGlassGroup(spacing: 6) {
                        HStack(spacing: 6) {
                            if playlists.count > 1 {
                                Button {
                                    Haptics.selection()
                                    withAnimation(MusicDesignTokens.quickMotion) {
                                        showPlaylistsGrid.toggle()
                                    }
                                } label: {
                                    Image(systemName: showPlaylistsGrid ? "list.bullet" : "square.grid.2x2")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(showPlaylistsGrid ? theme.accent : theme.ink)
                                        .frame(width: 36, height: 36)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .adaptiveMusicGlass(shape: .capsule, interactive: true)
                                .accessibilityLabel(showPlaylistsGrid
                                    ? AppStrings.t("Tampilan daftar", en: "List view")
                                    : AppStrings.t("Tampilan grid", en: "Grid view"))
                            }

                            Menu {
                                Button {
                                    Haptics.tap()
                                    onCreatePlaylist()
                                } label: {
                                    Label(AppStrings.t("Buat Playlist Baru", en: "Create Playlist"), systemImage: "music.note.list")
                                }
                                Button {
                                    Haptics.tap()
                                    onImportLink()
                                } label: {
                                    Label(AppStrings.t("Import Link Spotify / YTM", en: "Import Spotify / YTM Link"), systemImage: "link.badge.plus")
                                }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.ink)
                                    .frame(width: 36, height: 36)
                                    .contentShape(Circle())
                                    .adaptiveMusicGlass(shape: .capsule, interactive: true)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(AppStrings.t("Tambah atau import playlist", en: "Create or import playlist"))
                        }
                    }
                }

                if playlists.isEmpty {
                    emptyPlaylistCard
                } else if showPlaylistsGrid {
                    playlistsGridShowcase(playlists: playlists)
                } else {
                    playlistsListShowcase(playlists: playlists)
                }
            }

            // Recent Couple Song Memories
            if !store.recentMusicSongNotes.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicSectionHeader(title: AppStrings.t("Catatan Lagu Berdua", en: "Song Memories"))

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
                                onOpenSongChat(tr)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 5) {
                                        Text(note.authorProfile)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(theme.accent)
                                        Text("· \(note.songTitle)")
                                            .font(.caption)
                                            .foregroundStyle(theme.secondaryInk)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    Text(note.body)
                                        .font(.footnote)
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .appQuietCard(cornerRadius: 12)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.98))
                        }
                    }
                }
            }
        }
    }

    private func playlistsListShowcase(playlists: [String]) -> some View {
        LazyVStack(spacing: 10) {
            ForEach(playlists, id: \.self) { name in
                let rows = store.coupleMusicTracks.filter { $0.playlistName == name }
                let row = store.playlistRow(named: name)
                let coverURL = store.playlistCoverURL(named: name)
                let collageURLs = Array(rows.compactMap { $0.toMusicTrack().resolvedArtworkURL }.prefix(4))
                let isPlayingFromThis = rows.contains { $0.youtubeVideoId == music.currentTrack?.id } && music.isPlaying

                Button {
                    Haptics.tap()
                    onOpenPlaylistDetail(name)
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            MusicPlaylistCoverArtView(
                                coverURL: coverURL,
                                hasExplicitArtwork: row?.artworkUrl != nil,
                                collageURLs: collageURLs,
                                side: 64,
                                cornerRadius: 6
                            )
                            if isPlayingFromThis {
                                Color.black.opacity(0.45)
                                    .frame(width: 64, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                MusicMiniEqualizerBars(isPlaying: true, tint: .white, barWidth: 2.3, maxHeight: 14)
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isPlayingFromThis ? theme.accent : theme.ink)
                                .lineLimit(1)

                            Text(AppStrings.t(
                                "Playlist · \(rows.count) lagu",
                                en: rows.count == 1 ? "Playlist · 1 song" : "Playlist · \(rows.count) songs"
                            ))
                            .font(.caption)
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.mutedInk)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if !rows.isEmpty {
                        Button {
                            music.playQueue(rows.map { $0.toMusicTrack() }, startingAt: 0, autoOpenPlayer: true)
                            onDismissIfModal?()
                        } label: {
                            Label(AppStrings.t("Putar Playlist", en: "Play Playlist"), systemImage: "play.fill")
                        }
                    }
                    Button(role: .destructive) {
                        onRequestDeletePlaylist(name)
                    } label: {
                        Label(AppStrings.t("Hapus Playlist \"\(name)\"", en: "Delete Playlist \"\(name)\""), systemImage: "trash")
                    }
                }
            }
        }
    }

    private var emptyPlaylistCard: some View {
        VStack(spacing: 12) {
            Text(AppStrings.t("Belum ada playlist", en: "No playlists yet"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.ink)
            Text(AppStrings.t(
                "Buat playlist kamu sendiri atau import langsung dari Spotify, YouTube Music, dan Apple Music.",
                en: "Create your own playlist or import from Spotify, YouTube Music, or Apple Music."
            ))
            .font(.footnote)
            .foregroundStyle(theme.secondaryInk)
            .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    onCreatePlaylist()
                } label: {
                    Text(AppStrings.t("Buat Playlist", en: "Create Playlist"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 40)
                        .background(theme.accent, in: Capsule())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))

                Button {
                    Haptics.tap()
                    onImportLink()
                } label: {
                    Text(AppStrings.t("Import Link", en: "Import Link"))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 40)
                        .background(theme.surface2, in: Capsule())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 18)
        .appQuietCard(cornerRadius: 14)
    }

    private func playlistsGridShowcase(playlists: [String]) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 14),
                GridItem(.flexible(), spacing: 14)
            ],
            spacing: 16
        ) {
            ForEach(playlists, id: \.self) { name in
                let rows = store.coupleMusicTracks.filter { $0.playlistName == name }
                let row = store.playlistRow(named: name)
                let coverURL = store.playlistCoverURL(named: name)
                let collageURLs = Array(rows.compactMap { $0.toMusicTrack().resolvedArtworkURL }.prefix(4))
                let isPlayingFromThis = rows.contains { $0.youtubeVideoId == music.currentTrack?.id } && music.isPlaying

                Button {
                    Haptics.tap()
                    onOpenPlaylistDetail(name)
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        GeometryReader { geo in
                            let side = geo.size.width
                            MusicPlaylistCoverArtView(
                                coverURL: coverURL,
                                hasExplicitArtwork: row?.artworkUrl != nil,
                                collageURLs: collageURLs,
                                side: side,
                                cornerRadius: 6
                            )
                        }
                        .aspectRatio(1, contentMode: .fit)

                        Text(name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isPlayingFromThis ? theme.accent : theme.ink)
                            .lineLimit(1)

                        Text(AppStrings.t(
                            "Playlist · \(rows.count) lagu",
                            en: rows.count == 1 ? "Playlist · 1 song" : "Playlist · \(rows.count) songs"
                        ))
                        .font(.caption)
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))
                .contextMenu {
                    if !rows.isEmpty {
                        Button {
                            music.playQueue(rows.map { $0.toMusicTrack() }, startingAt: 0, autoOpenPlayer: true)
                            onDismissIfModal?()
                        } label: {
                            Label(AppStrings.t("Putar Playlist", en: "Play Playlist"), systemImage: "play.fill")
                        }
                    }
                    Button(role: .destructive) {
                        onRequestDeletePlaylist(name)
                    } label: {
                        Label(AppStrings.t("Hapus Playlist \"\(name)\"", en: "Delete Playlist \"\(name)\""), systemImage: "trash")
                    }
                }
            }
        }
    }
}

// MARK: - Exact Spotify Playlist Detail Sheet (Centered 224pt Cover + Ambient Wash + Shuffle & Accent Play Circle)

struct SpotifyPlaylistDetailSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let playlistName: String
    let onAddSongs: () -> Void
    let onRequestDelete: (String) -> Void
    let onSelectArtist: (ArtistNavigationTarget) -> Void
    let onOpenSongChat: (MusicTrack) -> Void
    let onDismissParentIfModal: (() -> Void)?

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var pickedCoverItem: PhotosPickerItem?
    @State private var isUploadingCover = false

    private var rows: [CoupleMusicTrackRow] {
        store.coupleMusicTracks.filter { $0.playlistName == playlistName }
    }

    private var isPlayingThisPlaylist: Bool {
        guard music.isPlaying, let cur = music.currentTrack?.id else { return false }
        return rows.contains { $0.youtubeVideoId == cur }
    }

    var body: some View {
        let _ = theme.palette
        let metaRow = store.playlistRow(named: playlistName)
        let coverURL = store.playlistCoverURL(named: playlistName)
        let collageURLs = Array(rows.compactMap { $0.toMusicTrack().resolvedArtworkURL }.prefix(4))
        let tracks = rows.map { $0.toMusicTrack() }
        let hasExplicitArt = (metaRow?.artworkUrl != nil)
        let coverShadowOpacity = theme.isLight ? 0.16 : 0.48
        let uploading = isUploadingCover

        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // 1. Spotify Top Gradient Wash + Centered 224x224 Cover + Title & Action Row
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Spacer(minLength: 0)
                            PhotosPicker(selection: $pickedCoverItem, matching: .images) {
                                ZStack(alignment: .bottomTrailing) {
                                    MusicPlaylistCoverArtView(
                                        coverURL: coverURL,
                                        hasExplicitArtwork: hasExplicitArt,
                                        collageURLs: collageURLs,
                                        side: 224,
                                        cornerRadius: 8
                                    )
                                    .shadow(color: Color.black.opacity(coverShadowOpacity), radius: 22, y: 12)

                                    if uploading {
                                        ProgressView()
                                            .controlSize(.small)
                                            .padding(7)
                                            .background(.ultraThinMaterial, in: Circle())
                                            .padding(8)
                                    } else {
                                        Image(systemName: "camera.fill")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .frame(width: 28, height: 28)
                                            .background(Color.black.opacity(0.60), in: Circle())
                                            .padding(8)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AppStrings.t("Ubah sampul playlist", en: "Change playlist cover"))
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 8)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(playlistName)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(2)

                            if let desc = metaRow?.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.footnote)
                                    .foregroundStyle(theme.secondaryInk)
                                    .lineLimit(2)
                            }

                            Text("Savero & Soffie · \(store.playlistTotalDurationText(named: playlistName))")
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                        }

                        // Spotify Action Row: Left (+ Add Songs, ... More) · Right (Shuffle + 52pt Play Circle)
                        HStack(spacing: 14) {
                            Button {
                                Haptics.tap()
                                onAddSongs()
                            } label: {
                                Image(systemName: "plus.circle")
                                    .font(.title3.weight(.regular))
                                    .foregroundStyle(theme.secondaryInk)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AppStrings.t("Tambah lagu", en: "Add songs"))

                            Menu {
                                Button(role: .destructive) {
                                    onRequestDelete(playlistName)
                                } label: {
                                    Label(AppStrings.t("Hapus Playlist", en: "Delete Playlist"), systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.title3.weight(.medium))
                                    .foregroundStyle(theme.secondaryInk)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(AppStrings.t("Opsi playlist", en: "Playlist options"))

                            Spacer(minLength: 0)

                            if !tracks.isEmpty {
                                Button {
                                    Haptics.selection()
                                    music.isShuffled = true
                                    music.playQueue(tracks.shuffled(), startingAt: 0, autoOpenPlayer: true)
                                    dismiss()
                                    onDismissParentIfModal?()
                                } label: {
                                    Image(systemName: "shuffle")
                                        .font(.title3.weight(.medium))
                                        .foregroundStyle(music.isShuffled ? theme.accent : theme.secondaryInk)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AppStrings.t("Putar acak", en: "Shuffle"))

                                Button {
                                    Haptics.medium()
                                    if isPlayingThisPlaylist {
                                        music.togglePlayPause()
                                    } else {
                                        music.isShuffled = false
                                        music.playQueue(tracks, startingAt: 0, autoOpenPlayer: true)
                                        dismiss()
                                        onDismissParentIfModal?()
                                    }
                                } label: {
                                    Image(systemName: isPlayingThisPlaylist ? "pause.fill" : "play.fill")
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(theme.accentInk)
                                        .offset(x: isPlayingThisPlaylist ? 0 : 1.5)
                                        .frame(width: 52, height: 52)
                                        .background(theme.accent, in: Circle())
                                        .shadow(color: theme.accent.opacity(0.28), radius: 10, y: 4)
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.92))
                                .accessibilityLabel(isPlayingThisPlaylist ? AppStrings.t("Jeda playlist", en: "Pause playlist") : AppStrings.t("Putar playlist", en: "Play playlist"))
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .background(
                        LinearGradient(
                            colors: [
                                theme.accent.opacity(theme.isLight ? 0.14 : 0.22),
                                theme.canvas
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // 2. Full Tracklist (Zero Card Framing — Pure Spotify Row Rhythm)
                    if tracks.isEmpty {
                        VStack(spacing: 12) {
                            Text(AppStrings.t("Belum ada lagu di playlist ini", en: "No songs in this playlist yet"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(theme.secondaryInk)
                            Button {
                                Haptics.tap()
                                onAddSongs()
                            } label: {
                                Text(AppStrings.t("Cari Lagu untuk Ditambahkan", en: "Find Songs to Add"))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(theme.accentInk)
                                    .padding(.horizontal, 18)
                                    .frame(minHeight: 40)
                                    .background(theme.accent, in: Capsule())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.96))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .padding(.horizontal, 20)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                                let tr = row.toMusicTrack()
                                MusicTrackListRow(
                                    track: tr,
                                    extraMeta: row.addedBy,
                                    isCurrent: music.currentTrack?.id == tr.id,
                                    isPlaying: music.isPlaying,
                                    isSaved: true,
                                    targetPlaylistName: playlistName,
                                    showDivider: idx < rows.count - 1,
                                    onPlay: {
                                        Haptics.tap()
                                        music.playQueue(tracks, startingAt: idx, autoOpenPlayer: true)
                                        dismiss()
                                        onDismissParentIfModal?()
                                    },
                                    onViewArtist: {
                                        onSelectArtist(ArtistNavigationTarget(id: "resolve:\(tr.artist)", browseId: nil, fallbackName: tr.artist))
                                    },
                                    onPlayNext: {
                                        music.playNextInQueue(tr)
                                        store.showBanner(AppStrings.t("Diputar berikutnya: \(tr.title)", en: "Playing next: \(tr.title)"))
                                    },
                                    onAppendQueue: {
                                        music.appendToQueue(tr)
                                        store.showBanner(AppStrings.t("Masuk antrean: \(tr.title)", en: "Added to queue: \(tr.title)"))
                                    },
                                    onOpenSongChat: { onOpenSongChat(tr) },
                                    onToggleSave: {},
                                    onRemove: {
                                        Task { await store.removeTrackFromCouplePlaylist(row) }
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.bottom, 36)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent)
                }
            }
            .onChange(of: pickedCoverItem) { _, item in
                guard let item else { return }
                pickedCoverItem = nil
                Task {
                    isUploadingCover = true
                    defer { isUploadingCover = false }
                    if let raw = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: raw) {
                        await store.updateCustomPlaylistArtwork(name: playlistName, image: img)
                    }
                }
            }
        }
        .applyAppTheme()
    }
}

private struct MusicPlaylistCoverArtView: View {
    let coverURL: URL?
    let hasExplicitArtwork: Bool
    let collageURLs: [URL]
    var side: CGFloat = 104
    var cornerRadius: CGFloat = 6

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let half = max(1, (side - 1) / 2)
        Group {
            if let u = coverURL, hasExplicitArtwork {
                CachedRemoteImage(url: u, maxPixelSize: side * 2.5) { img in
                    img.resizable().scaledToFill()
                } placeholder: { theme.surface2 }
            } else if collageURLs.count >= 4 {
                VStack(spacing: 1) {
                    HStack(spacing: 1) {
                        CachedRemoteImage(url: collageURLs[0], maxPixelSize: half * 2.5) { $0.resizable().scaledToFill() } placeholder: { theme.surface2 }
                            .frame(width: half, height: half).clipped()
                        CachedRemoteImage(url: collageURLs[1], maxPixelSize: half * 2.5) { $0.resizable().scaledToFill() } placeholder: { theme.surface2 }
                            .frame(width: half, height: half).clipped()
                    }
                    HStack(spacing: 1) {
                        CachedRemoteImage(url: collageURLs[2], maxPixelSize: half * 2.5) { $0.resizable().scaledToFill() } placeholder: { theme.surface2 }
                            .frame(width: half, height: half).clipped()
                        CachedRemoteImage(url: collageURLs[3], maxPixelSize: half * 2.5) { $0.resizable().scaledToFill() } placeholder: { theme.surface2 }
                            .frame(width: half, height: half).clipped()
                    }
                }
            } else if let u = coverURL {
                CachedRemoteImage(url: u, maxPixelSize: side * 2.5) { img in
                    img.resizable().scaledToFill()
                } placeholder: { theme.surface2 }
            } else {
                ZStack {
                    theme.surface2
                    Image(systemName: "music.note.list")
                        .font(.system(size: max(18, side * 0.22), weight: .light))
                        .foregroundStyle(theme.mutedInk)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.5))
    }
}

// MARK: - Tab 3: Partner Music Experience (Live Activity, Taste Match, Top Songs, Saved & Followed Artists)

struct MusicPartnerExperienceView: View {
    @Environment(AppStore.self) private var store

    let activePlaylistName: String?
    let onSelectArtist: (ArtistNavigationTarget) -> Void
    let onOpenSongChat: (MusicTrack) -> Void
    let onDismissIfModal: (() -> Void)?

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let partnerName = store.partnerDisplayName
        let partnerTracksAdded = store.coupleMusicTracks.filter { $0.addedBy == store.activeProfile.partner.rawValue }
        let partnerFollowed = store.followedArtists.filter { $0.profile == store.activeProfile.partner.rawValue }
        let targetPl = activePlaylistName ?? store.defaultSavePlaylistName

        VStack(alignment: .leading, spacing: MusicDesignTokens.sectionGap) {
            // 1. Live / Last Played Status Card
            if let live = music.partnerListening, let tr = live.track, live.isPlaying {
                partnerStatusCard(
                    track: tr,
                    isLiveNow: true,
                    subtitle: AppStrings.t("\(partnerName) sedang mendengarkan", en: "\(partnerName) is listening now")
                )
            } else if let st = store.partnerMusicState {
                partnerStatusCard(
                    track: st.toMusicTrack(),
                    isLiveNow: st.isPlaying,
                    subtitle: st.isPlaying
                        ? AppStrings.t("\(partnerName) sedang mendengarkan", en: "\(partnerName) is listening")
                        : AppStrings.t("Terakhir didengar \(partnerName)", en: "Last played by \(partnerName)")
                )
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AppStrings.t("\(partnerName) belum memutar lagu akhir-akhir ini", en: "\(partnerName) hasn't played music recently"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.ink)
                    Text(AppStrings.t(
                        "Begitu \(partnerName) memutar lagu, aktivitas dan lagu favoritnya otomatis muncul di sini.",
                        en: "Once \(partnerName) plays music, their activity and favourites will appear here."
                    ))
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryInk)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appQuietCard(cornerRadius: 14)
            }

            // 2. Shared Taste Match
            if !store.sharedTasteTracks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicSectionHeader(title: AppStrings.t("Sama-Sama Kalian Suka", en: "Shared Favourites"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: MusicDesignTokens.cardGap) {
                            ForEach(store.sharedTasteTracks.prefix(12)) { track in
                                MusicSquareTrackCard(
                                    track: track,
                                    size: 124,
                                    isCurrent: music.currentTrack?.id == track.id,
                                    isPlaying: music.isPlaying,
                                    savePlaylistName: targetPl,
                                    onPlay: {
                                        music.playTrackWithRadio(track, autoOpenPlayer: true)
                                        onDismissIfModal?()
                                    },
                                    onViewArtist: {
                                        onSelectArtist(ArtistNavigationTarget(id: "resolve:\(track.artist)", browseId: nil, fallbackName: track.artist))
                                    },
                                    onPlayNext: { music.playNextInQueue(track) },
                                    onAppendQueue: { music.appendToQueue(track) },
                                    onToggleSave: { Task { await store.toggleTrackSavedInCoupleLibrary(track, playlistName: targetPl) } }
                                )
                            }
                        }
                    }
                }
            }

            // 3. Partner's Most Played
            if !store.partnerTopTracks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    MusicSectionHeader(title: AppStrings.t("Sering Diputar \(partnerName)", en: "Most Played by \(partnerName)"))
                    let allTop = store.partnerTopTracks.map(\.track)
                    LazyVStack(spacing: 0) {
                        ForEach(Array(store.partnerTopTracks.enumerated()), id: \.element.track.id) { idx, entry in
                            MusicTrackListRow(
                                track: entry.track,
                                extraMeta: AppStrings.t("\(entry.playCount)x diputar", en: "\(entry.playCount) plays"),
                                isCurrent: music.currentTrack?.id == entry.track.id,
                                isPlaying: music.isPlaying,
                                isSaved: store.isTrackSavedInCoupleLibrary(entry.track, playlistName: targetPl),
                                targetPlaylistName: targetPl,
                                showDivider: idx < store.partnerTopTracks.count - 1,
                                onPlay: {
                                    Haptics.tap()
                                    music.playQueue(allTop, startingAt: idx, autoOpenPlayer: true)
                                    onDismissIfModal?()
                                },
                                onViewArtist: {
                                    onSelectArtist(ArtistNavigationTarget(id: "resolve:\(entry.track.artist)", browseId: nil, fallbackName: entry.track.artist))
                                },
                                onPlayNext: { music.playNextInQueue(entry.track) },
                                onAppendQueue: { music.appendToQueue(entry.track) },
                                onOpenSongChat: { onOpenSongChat(entry.track) },
                                onToggleSave: { Task { await store.toggleTrackSavedInCoupleLibrary(entry.track, playlistName: targetPl) } }
                            )
                        }
                    }
                }
            }

            // 4. Partner's Saved Picks
            if !partnerTracksAdded.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    MusicSectionHeader(title: AppStrings.t("Disimpan oleh \(partnerName)", en: "Saved by \(partnerName)"))
                    let visible = Array(partnerTracksAdded.prefix(10))
                    let queue = visible.map { $0.toMusicTrack() }
                    LazyVStack(spacing: 0) {
                        ForEach(Array(visible.enumerated()), id: \.element.id) { idx, row in
                            let tr = row.toMusicTrack()
                            MusicTrackListRow(
                                track: tr,
                                extraMeta: row.playlistName,
                                isCurrent: music.currentTrack?.id == tr.id,
                                isPlaying: music.isPlaying,
                                isSaved: true,
                                targetPlaylistName: targetPl,
                                showDivider: idx < visible.count - 1,
                                onPlay: {
                                    Haptics.tap()
                                    music.playQueue(queue, startingAt: idx, autoOpenPlayer: true)
                                    onDismissIfModal?()
                                },
                                onViewArtist: {
                                    onSelectArtist(ArtistNavigationTarget(id: "resolve:\(tr.artist)", browseId: nil, fallbackName: tr.artist))
                                },
                                onPlayNext: { music.playNextInQueue(tr) },
                                onAppendQueue: { music.appendToQueue(tr) },
                                onOpenSongChat: { onOpenSongChat(tr) },
                                onToggleSave: { Task { await store.toggleTrackSavedInCoupleLibrary(tr, playlistName: targetPl) } }
                            )
                        }
                    }
                }
            }

            // 5. Partner's Followed Artists
            if !partnerFollowed.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicSectionHeader(title: AppStrings.t("Artis Diikuti \(partnerName)", en: "Followed by \(partnerName)"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
                            ForEach(partnerFollowed) { art in
                                Button {
                                    Haptics.tap()
                                    onSelectArtist(ArtistNavigationTarget(id: art.artistBrowseId, browseId: art.artistBrowseId, fallbackName: art.name))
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
                                        .overlay(Circle().strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.5))

                                        Text(art.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 88)
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.95))
                            }
                        }
                    }
                }
            }
        }
    }

    private func partnerStatusCard(track: MusicTrack, isLiveNow: Bool, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Group {
                    if let u = track.resolvedArtworkURL {
                        CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                            img.resizable().scaledToFill()
                        } placeholder: { theme.surface2 }
                    } else { theme.surface2 }
                }
                .frame(width: 48, height: 48)
                .clipped()

                if isLiveNow {
                    Color.black.opacity(0.36)
                    MusicMiniEqualizerBars(isPlaying: true, tint: .white, barWidth: 2.2, maxHeight: 13)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isLiveNow ? theme.accent : theme.secondaryInk)
                Text("\(track.title) · \(track.artist)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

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
                    .frame(minHeight: 36)
                    .background(isLiveNow ? theme.accent : theme.surface2, in: Capsule())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))
        }
        .padding(14)
        .adaptiveMusicGlass(shape: .roundedRect(16), tint: isLiveNow ? theme.accent.opacity(0.10) : nil, interactive: false)
    }
}

// MARK: - Tab 4: Charts (Indonesia & Global Top Artists + Songs)

struct MusicChartsView: View {
    @Environment(AppStore.self) private var store

    @Binding var chartsRegion: String
    let chartsData: MusicChartsPayload?
    let isLoadingCharts: Bool
    let activePlaylistName: String?
    let onSelectArtist: (ArtistNavigationTarget) -> Void
    let onOpenSongChat: (MusicTrack) -> Void
    let onDismissIfModal: (() -> Void)?

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let targetPl = activePlaylistName ?? store.defaultSavePlaylistName

        VStack(alignment: .leading, spacing: MusicDesignTokens.sectionGap) {
            AdaptiveMusicGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach([("ID", "Indonesia"), ("US", "Global")], id: \.0) { code, label in
                        let sel = chartsRegion == code
                        Button {
                            Haptics.selection()
                            chartsRegion = code
                        } label: {
                            Text(label)
                                .font(.system(size: 13, weight: sel ? .semibold : .medium))
                                .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 36)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .modifier(MusicRegionChipSurface(isSelected: sel, accent: theme.accent))
                    }
                    Spacer()
                }
            }

            if isLoadingCharts && chartsData == nil {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(AppStrings.t("Memuat tangga lagu...", en: "Loading charts..."))
                        .font(.system(size: 13.5))
                        .foregroundStyle(theme.secondaryInk)
                }
                .padding(.vertical, 24)
            } else if let charts = chartsData {
                if !charts.topSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        MusicSectionHeader(title: AppStrings.t("Lagu Populer · \(charts.regionTitle)", en: "Top Songs · \(charts.regionTitle)"))
                        let topSongs = Array(charts.topSongs.prefix(15))
                        LazyVStack(spacing: 0) {
                            ForEach(Array(topSongs.enumerated()), id: \.element.id) { idx, track in
                                MusicTrackListRow(
                                    track: track,
                                    rankNumber: idx + 1,
                                    isCurrent: music.currentTrack?.id == track.id,
                                    isPlaying: music.isPlaying,
                                    isSaved: store.isTrackSavedInCoupleLibrary(track, playlistName: targetPl),
                                    targetPlaylistName: targetPl,
                                    showDivider: idx < topSongs.count - 1,
                                    onPlay: {
                                        Haptics.tap()
                                        music.playQueue(charts.topSongs, startingAt: idx, autoOpenPlayer: true)
                                        onDismissIfModal?()
                                    },
                                    onViewArtist: {
                                        onSelectArtist(ArtistNavigationTarget(id: "resolve:\(track.artist)", browseId: nil, fallbackName: track.artist))
                                    },
                                    onPlayNext: { music.playNextInQueue(track) },
                                    onAppendQueue: { music.appendToQueue(track) },
                                    onOpenSongChat: { onOpenSongChat(track) },
                                    onToggleSave: { Task { await store.toggleTrackSavedInCoupleLibrary(track, playlistName: targetPl) } }
                                )
                            }
                        }
                    }
                }

                if !charts.topArtists.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        MusicSectionHeader(title: AppStrings.t("Artis Teratas · \(charts.regionTitle)", en: "Top Artists · \(charts.regionTitle)"))
                        LazyVStack(spacing: 4) {
                            ForEach(charts.topArtists.prefix(20)) { art in
                                Button {
                                    Haptics.tap()
                                    onSelectArtist(ArtistNavigationTarget(id: art.id, browseId: art.id, fallbackName: art.name))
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
                                            .accessibilityHidden(true)
                                    }
                                    .padding(.vertical, 6)
                                    .frame(minHeight: 54)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Create Custom Playlist Sheet

struct MusicCreatePlaylistSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let onCreated: (String) -> Void

    @State private var nameDraft = ""
    @State private var descDraft = ""
    @State private var coverItem: PhotosPickerItem?
    @State private var coverImage: UIImage?
    @State private var isSubmitting = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let surf2 = theme.surface2
        let muted = theme.mutedInk
        let sep = theme.separator
        let pickedImg = coverImage
        return NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    PhotosPicker(selection: $coverItem, matching: .images) {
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
                                            .font(.title3.weight(.light))
                                            .foregroundStyle(muted)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .frame(width: 78, height: 78)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(sep, lineWidth: 0.6))

                            Image(systemName: "camera.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Color.black.opacity(0.65), in: Circle())
                                .padding(4)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppStrings.t("Pilih foto cover playlist", en: "Choose playlist cover photo"))

                    Text(AppStrings.t(
                        "Pilih foto cover dari galeri (opsional) dan beri nama playlist untuk Savero & Soffie.",
                        en: "Pick an optional cover photo and name your shared playlist."
                    ))
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryInk)
                }

                TextField(AppStrings.t("Nama playlist", en: "Playlist name"), text: $nameDraft)
                    .font(.system(size: 15))
                    .padding(13)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))

                TextField(AppStrings.t("Catatan singkat (opsional)", en: "Short description (optional)"), text: $descDraft)
                    .font(.system(size: 14))
                    .padding(13)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.6))

                Button {
                    let name = nameDraft
                    let desc = descDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    let pickedImg = coverImage
                    isSubmitting = true
                    Task {
                        defer { isSubmitting = false }
                        if let created = await store.createCustomPlaylist(name: name, description: desc.isEmpty ? nil : desc) {
                            if let pickedImg {
                                await store.updateCustomPlaylistArtwork(name: created, image: pickedImg)
                            }
                            onCreated(created)
                            dismiss()
                        }
                    }
                } label: {
                    Text(isSubmitting ? AppStrings.t("Menyimpan...", en: "Creating...") : AppStrings.t("Buat Playlist", en: "Create Playlist"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 46)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(isSubmitting || nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(20)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Playlist Baru", en: "New Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.t("Batal", en: "Cancel")) { dismiss() }
                }
            }
            .onChange(of: coverItem) { _, item in
                guard let item else { return }
                Task {
                    if let raw = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: raw) {
                        coverImage = img
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .applyAppTheme()
    }
}

// MARK: - Multi-Platform Link Import Sheet (Zero DispatchQueue.main.asyncAfter)

struct MusicMultiPlatformImportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let onImported: (String) -> Void

    @State private var importLinkDraft = ""
    @State private var isImporting = false
    @State private var statusText: String?

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(AppStrings.t(
                    "Tempel link playlist, lagu, album, atau profil publik Spotify (open.spotify.com/user/...), YouTube Music, atau Apple Music.",
                    en: "Paste any playlist, track, album, or public Spotify profile link, YouTube Music, or Apple Music URL."
                ))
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
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if let statusText {
                    HStack(spacing: 8) {
                        if isImporting { ProgressView().controlSize(.small) }
                        Text(statusText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                    }
                }

                Button {
                    Task { await runImport() }
                } label: {
                    Text(isImporting ? AppStrings.t("Memproses...", en: "Importing...") : AppStrings.t("Import ke Playlist Berdua", en: "Import to Shared Playlist"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 46)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(isImporting || importLinkDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(20)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Import Playlist", en: "Import Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.t("Tutup", en: "Close")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .applyAppTheme()
    }

    private func runImport() async {
        let raw = importLinkDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isImporting = true
        statusText = AppStrings.t("Membaca tautan...", en: "Reading link...")
        defer { isImporting = false }

        do {
            if raw.lowercased().contains("spotify.com/user/") {
                statusText = AppStrings.t("Memindai playlist publik di profil Spotify...", en: "Scanning public Spotify playlists...")
                let playlistURLs = await YouTubeMusicEngine.shared.extractPublicPlaylistsFromSpotifyProfile(raw)
                if !playlistURLs.isEmpty {
                    var totalPlaylists = 0
                    var totalTracks = 0
                    var lastName: String?
                    for (idx, pUrl) in playlistURLs.enumerated() {
                        statusText = AppStrings.t("Mengimpor playlist \(idx + 1)/\(playlistURLs.count)...", en: "Importing playlist \(idx + 1)/\(playlistURLs.count)...")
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
                        importLinkDraft = ""
                        statusText = AppStrings.t("Berhasil impor \(totalPlaylists) playlist (\(totalTracks) lagu)", en: "Imported \(totalPlaylists) playlists (\(totalTracks) songs)")
                        Haptics.success()
                        store.showBanner(AppStrings.t("Impor profil selesai · \(totalPlaylists) playlist", en: "Profile import done · \(totalPlaylists) playlists"))
                        if let lastName { onImported(lastName) }
                        try? await Task.sleep(for: .milliseconds(850))
                        dismiss()
                        return
                    }
                }
            }

            let result = try await YouTubeMusicEngine.shared.importSpotifyLink(raw) { msg in
                Task { @MainActor in
                    statusText = msg
                }
            }
            guard !result.tracks.isEmpty else {
                statusText = AppStrings.t("Tidak ada lagu yang cocok.", en: "No matching tracks found.")
                return
            }
            let plName = String(result.collectionTitle.prefix(32))
            statusText = AppStrings.t("Menyimpan \(result.tracks.count) lagu ke \"\(plName)\"...", en: "Saving \(result.tracks.count) songs...")
            let savedCount = await store.saveTracksBatchToCouplePlaylist(
                result.tracks,
                playlistName: plName,
                artworkUrl: result.coverArtworkUrl,
                isFavorite: true
            )
            importLinkDraft = ""
            statusText = AppStrings.t("Berhasil import \(savedCount) lagu ke \"\(plName)\"", en: "Imported \(savedCount) songs to \"\(plName)\"")
            Haptics.success()
            store.showBanner(AppStrings.t("Import selesai · \(savedCount) lagu di \"\(plName)\"", en: "Imported \(savedCount) songs to \"\(plName)\""))
            onImported(plName)
            try? await Task.sleep(for: .milliseconds(800))
            dismiss()
        } catch {
            Haptics.error()
            statusText = error.localizedDescription
        }
    }
}

private struct MusicRegionChipSurface: ViewModifier {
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
