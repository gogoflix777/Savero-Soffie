import SwiftUI

// MARK: - Spotify-Exact Home Feed (2-Col Quick Grid + Jump Back In + Made for You Two + Favourite Artists + Discover)

struct MusicHomeFeedView: View {
    @Environment(AppStore.self) private var store

    let discoverShelves: [MusicShelf]
    let isLoadingDiscover: Bool
    let activePlaylistName: String?
    let onOpenPlaylist: (String) -> Void
    let onSelectArtist: (ArtistNavigationTarget) -> Void
    let onDismissIfModal: (() -> Void)?

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 26) {
            // 1. Live Partner / Listen Together Strip (only when active or persisted)
            livePartnerStrip

            // 2. Spotify 2-Column Quick-Access Grid (6–8 compact 54pt edge-to-edge tiles)
            if !quickAccessItems.isEmpty {
                quickAccessGrid
            }

            // 3. Jump Back In (Recently Played — Crisp 142pt Spotify Square Cards)
            if !music.recentlyPlayed.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicSectionHeader(title: AppStrings.t("Putar Lagi", en: "Jump back in"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(music.recentlyPlayed.prefix(12)) { track in
                                trackSquareCard(track, size: 142)
                            }
                        }
                    }
                }
            }

            // 4. Made for You Two (Shared Taste + Partner Top Picks — Compact Spotify Shelf)
            if !madeForYouTwoTracks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicSectionHeader(title: AppStrings.t("Dibuat untuk Kalian Berdua", en: "Made for You Two"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(madeForYouTwoTracks.prefix(12)) { track in
                                trackSquareCard(track, size: 142)
                            }
                        }
                    }
                }
            }

            // 5. Your Favourite Artists (Spotify Circular Portraits)
            if !quickFavoriteArtists.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicSectionHeader(title: AppStrings.t("Artis Favorit", en: "Your favourite artists"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
                            ForEach(quickFavoriteArtists) { art in
                                artistPortraitButton(art)
                            }
                        }
                    }
                }
            }

            // 6. Live YouTube Music Discover Shelves (Clean Spotify Horizontal Carousels)
            if isLoadingDiscover && discoverShelves.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(AppStrings.t("Memuat rekomendasi musik...", en: "Loading music picks..."))
                        .font(.footnote)
                        .foregroundStyle(theme.secondaryInk)
                }
                .padding(.vertical, 8)
            } else {
                ForEach(discoverShelves.prefix(5)) { shelf in
                    VStack(alignment: .leading, spacing: 12) {
                        MusicSectionHeader(title: shelf.title)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(shelf.tracks.prefix(12)) { track in
                                    trackSquareCard(track, size: 142)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Live Partner / Listen Together Strip

    @ViewBuilder
    private var livePartnerStrip: some View {
        if music.isJamActive {
            HStack(spacing: 12) {
                MusicMiniEqualizerBars(isPlaying: music.isPlaying, tint: SemanticPalette.success, barWidth: 2.5, maxHeight: 14)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(AppStrings.t("Dengar Bareng Aktif", en: "Listen Together"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.ink)
                    if let t = music.currentTrack {
                        Text("\(t.title) · \(t.artist)")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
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
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(theme.accent, in: Capsule())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.94))
            }
            .padding(12)
            .adaptiveMusicGlass(shape: .roundedRect(12), tint: theme.accent.opacity(0.10), interactive: false)
        } else if let partner = music.partnerListening, let pTrack = partner.track, partner.isPlaying {
            partnerLiveRow(
                track: pTrack,
                isLiveNow: true,
                subtitle: AppStrings.t("\(store.partnerDisplayName) sedang memutar", en: "\(store.partnerDisplayName) is listening")
            )
        } else if let persisted = store.partnerMusicState {
            partnerLiveRow(
                track: persisted.toMusicTrack(),
                isLiveNow: persisted.isPlaying,
                subtitle: persisted.isPlaying
                    ? AppStrings.t("\(store.partnerDisplayName) sedang memutar", en: "\(store.partnerDisplayName) is listening")
                    : AppStrings.t("Terakhir diputar \(store.partnerDisplayName)", en: "Last played by \(store.partnerDisplayName)")
            )
        }
    }

    private func partnerLiveRow(track: MusicTrack, isLiveNow: Bool, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Group {
                    if let u = track.resolvedArtworkURL {
                        CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                            img.resizable().scaledToFill()
                        } placeholder: { theme.surface2 }
                    } else { theme.surface2 }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .clipped()

                if isLiveNow {
                    Color.black.opacity(0.35)
                    MusicMiniEqualizerBars(isPlaying: true, tint: .white, barWidth: 2.2, maxHeight: 12)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if isLiveNow {
                        Circle()
                            .fill(SemanticPalette.success)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                    Text(subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isLiveNow ? theme.accent : theme.secondaryInk)
                }
                Text("\(track.title) · \(track.artist)")
                    .font(.footnote.weight(.medium))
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
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isLiveNow ? theme.accentInk : theme.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(isLiveNow ? theme.accent : theme.surface2, in: Capsule())
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.94))
        }
        .padding(10)
        .adaptiveMusicGlass(shape: .roundedRect(12), tint: isLiveNow ? theme.accent.opacity(0.10) : nil, interactive: false)
    }

    // MARK: - Spotify 2-Column Quick-Access Grid (Exact 54pt Edge-to-Edge Tiles)

    private struct QuickAccessTile: Identifiable {
        let id: String
        let title: String
        let artwork: URL?
        let isPlayingNow: Bool
        let action: () -> Void
    }

    private var quickAccessItems: [QuickAccessTile] {
        var items: [QuickAccessTile] = []
        var seenTitles = Set<String>()

        for pl in store.couplePlaylistNames.prefix(4) {
            let rows = store.coupleMusicTracks.filter { $0.playlistName == pl }
            let playingFromThis = rows.contains { $0.youtubeVideoId == music.currentTrack?.id } && music.isPlaying
            seenTitles.insert(pl.lowercased())
            items.append(QuickAccessTile(
                id: "pl-\(pl)",
                title: pl,
                artwork: store.playlistCoverURL(named: pl),
                isPlayingNow: playingFromThis,
                action: {
                    onOpenPlaylist(pl)
                }
            ))
        }

        for tr in music.recentlyPlayed {
            guard items.count < 8 else { break }
            guard seenTitles.insert(tr.title.lowercased()).inserted else { continue }
            let isPlayingNow = (music.currentTrack?.id == tr.id && music.isPlaying)
            items.append(QuickAccessTile(
                id: "rec-\(tr.id)",
                title: tr.title,
                artwork: tr.resolvedArtworkURL,
                isPlayingNow: isPlayingNow,
                action: {
                    music.playTrackWithRadio(tr, autoOpenPlayer: true)
                    onDismissIfModal?()
                }
            ))
        }

        if items.count < 6 {
            for tr in store.sharedTasteTracks {
                guard items.count < 6 else { break }
                guard seenTitles.insert(tr.title.lowercased()).inserted else { continue }
                let isPlayingNow = (music.currentTrack?.id == tr.id && music.isPlaying)
                items.append(QuickAccessTile(
                    id: "shared-\(tr.id)",
                    title: tr.title,
                    artwork: tr.resolvedArtworkURL,
                    isPlayingNow: isPlayingNow,
                    action: {
                        music.playTrackWithRadio(tr, autoOpenPlayer: true)
                        onDismissIfModal?()
                    }
                ))
            }
        }
        return items
    }

    private var quickAccessGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
            spacing: 8
        ) {
            ForEach(quickAccessItems) { item in
                Button {
                    Haptics.tap()
                    item.action()
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            Group {
                                if let u = item.artwork {
                                    CachedRemoteImage(url: u, maxPixelSize: 120) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: { theme.surface2 }
                                } else {
                                    ZStack {
                                        theme.surface2
                                        Image(systemName: "music.note")
                                            .font(.footnote)
                                            .foregroundStyle(theme.mutedInk)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .frame(width: 54, height: 54)
                            .contentShape(Rectangle())
                            .clipped()

                            if item.isPlayingNow {
                                Color.black.opacity(0.42)
                                MusicMiniEqualizerBars(isPlaying: true, tint: .white, barWidth: 2.2, maxHeight: 12)
                            }
                        }
                        .frame(width: 54, height: 54)

                        Text(item.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(item.isPlayingNow ? theme.accent : theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(item.isPlayingNow ? theme.accent.opacity(0.55) : theme.separator.opacity(0.35), lineWidth: item.isPlayingNow ? 0.9 : 0.5)
                    )
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))
            }
        }
    }

    // MARK: - Made for You Two Data

    private var madeForYouTwoTracks: [MusicTrack] {
        var result: [MusicTrack] = []
        var seen = Set<String>()
        for tr in store.sharedTasteTracks {
            if seen.insert(tr.id).inserted { result.append(tr) }
        }
        for entry in store.partnerTopTracks {
            if seen.insert(entry.track.id).inserted { result.append(entry.track) }
        }
        return result
    }

    // MARK: - Favorite Artists & Helpers

    private var quickFavoriteArtists: [MusicArtistSummary] {
        var result: [MusicArtistSummary] = []
        var seen = Set<String>()
        for f in store.followedArtists where f.profile == store.activeProfile.rawValue {
            if seen.insert(f.name.lowercased()).inserted {
                result.append(f.toSummary())
            }
        }
        for tr in music.recentlyPlayed {
            let name = tr.artist
                .components(separatedBy: CharacterSet(charactersIn: ",&•"))
                .first?
                .trimmingCharacters(in: .whitespaces) ?? tr.artist
            guard !name.isEmpty, name != "YouTube Music", seen.insert(name.lowercased()).inserted else { continue }
            result.append(MusicArtistSummary(id: "name-\(name)", name: name, artworkUrl: tr.artworkUrl, subtitle: nil, chartRank: nil, chartRegion: nil))
        }
        return Array(result.prefix(10))
    }

    private func artistPortraitButton(_ art: MusicArtistSummary) -> some View {
        Button {
            Haptics.tap()
            onSelectArtist(ArtistNavigationTarget(
                id: art.id.hasPrefix("UC") ? art.id : "resolve:\(art.name)",
                browseId: art.id.hasPrefix("UC") ? art.id : nil,
                fallbackName: art.name
            ))
        } label: {
            VStack(spacing: 8) {
                Group {
                    if let u = art.resolvedArtworkURL {
                        CachedRemoteImage(url: u, maxPixelSize: 220) { img in
                            img.resizable().scaledToFill()
                        } placeholder: { theme.surface2 }
                    } else {
                        ZStack {
                            theme.surface2
                            Text(String(art.name.prefix(1)))
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(theme.secondaryInk)
                        }
                    }
                }
                .frame(width: 100, height: 100)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(theme.separator.opacity(0.40), lineWidth: 0.5))

                Text(art.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
            }
            .frame(width: 104)
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.95))
    }

    private func trackSquareCard(_ track: MusicTrack, size: CGFloat) -> some View {
        let targetPl = activePlaylistName ?? store.defaultSavePlaylistName
        return MusicSquareTrackCard(
            track: track,
            size: size,
            isCurrent: music.currentTrack?.id == track.id,
            isPlaying: music.isPlaying,
            savePlaylistName: targetPl,
            onPlay: {
                music.playTrackWithRadio(track, autoOpenPlayer: true)
                onDismissIfModal?()
            },
            onViewArtist: {
                onSelectArtist(ArtistNavigationTarget(
                    id: "resolve:\(track.artist)",
                    browseId: nil,
                    fallbackName: track.artist
                ))
            },
            onPlayNext: {
                music.playNextInQueue(track)
                store.showBanner(AppStrings.t("Diputar berikutnya: \(track.title)", en: "Playing next: \(track.title)"))
            },
            onAppendQueue: {
                music.appendToQueue(track)
                store.showBanner(AppStrings.t("Masuk antrean: \(track.title)", en: "Added to queue: \(track.title)"))
            },
            onToggleSave: {
                Task { await store.toggleTrackSavedInCoupleLibrary(track, playlistName: targetPl) }
            }
        )
    }
}
