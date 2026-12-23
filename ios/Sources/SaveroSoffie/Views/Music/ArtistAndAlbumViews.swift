import SwiftUI

// MARK: - Spotify-Inspired Artist Profile Sheet & Album Detail View (100% Real YTM Monthly Listeners, Charts Rank & Discography)

struct ArtistNavigationTarget: Identifiable, Hashable {
    let id: String // browseId or "resolve:<name>"
    let browseId: String?
    let fallbackName: String
}

struct ArtistProfileSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let target: ArtistNavigationTarget

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var profile: MusicArtistProfile?
    @State private var isLoading = true
    @State private var activeTab: ArtistTab = .music
    @State private var showAllTopSongs = false
    @State private var selectedAlbum: MusicAlbumSummary?
    @State private var nestedArtist: ArtistNavigationTarget?

    private enum ArtistTab: String, CaseIterable {
        case music = "Musik"
        case albums = "Album"
        case about = "Tentang"
    }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(target.fallbackName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.canvas.ignoresSafeArea())
                } else if let profile {
                    artistScrollBody(profile)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.questionmark")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(theme.mutedInk)
                        Text(AppStrings.t("Profil artis belum ditemukan.", en: "Artist profile unavailable."))
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.canvas.ignoresSafeArea())
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Haptics.tap()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .frame(width: 30, height: 30)
                            .background(theme.surface.opacity(0.85), in: Circle())
                    }
                }
            }
            .sheet(item: $selectedAlbum) { alb in
                AlbumDetailSheetView(album: alb, onSelectArtist: { bid, name in
                    selectedAlbum = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        nestedArtist = ArtistNavigationTarget(id: bid ?? "resolve:\(name)", browseId: bid, fallbackName: name)
                    }
                })
                .environment(store)
            }
            .sheet(item: $nestedArtist) { next in
                ArtistProfileSheetView(target: next)
                    .environment(store)
            }
            .task(id: target.id) {
                await loadProfile()
            }
        }
        .applyAppTheme()
    }

    private func loadProfile() async {
        isLoading = true
        defer { isLoading = false }
        var bid = target.browseId
        if bid == nil || bid?.isEmpty == true {
            bid = await YouTubeMusicEngine.shared.resolveArtistBrowseId(artistName: target.fallbackName)
        }
        if let bid, !bid.isEmpty {
            profile = await YouTubeMusicEngine.shared.fetchArtistProfile(browseId: bid)
        }
    }

    private func artistScrollBody(_ p: MusicArtistProfile) -> some View {
        let isFollowing = store.isFollowingArtist(browseId: p.id)

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // 1. Spotify-style Full-Bleed Artist Hero Banner
                ZStack(alignment: .bottomLeading) {
                    Color(white: 0.12)
                        .overlay {
                            if let u = p.resolvedArtworkURL {
                                CachedRemoteImage(url: u, maxPixelSize: 960) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: {
                                    theme.surface2
                                }
                            }
                        }
                        .frame(height: 276)
                        .clipped()
                        .overlay(
                            LinearGradient(
                                colors: [.clear, theme.canvas.opacity(0.28), theme.canvas],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    VStack(alignment: .leading, spacing: 6) {
                        if let rankID = p.chartRankIndonesia {
                            Text("#\(rankID) di Indonesia")
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.accentInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(theme.accent, in: Capsule())
                        } else if let rankGL = p.chartRankGlobal {
                            Text("#\(rankGL) Global")
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.accentInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(theme.accent, in: Capsule())
                        }

                        Text(p.name)
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                }

                // 2. Real Monthly Listeners + Subscribers + Action Row (Spotify Figma Clean Layout)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        if let monthly = p.monthlyListenersText, !monthly.isEmpty {
                            Text(monthly)
                                .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                        }
                        if let subs = p.subscriberCountText, !subs.isEmpty {
                            Text("·")
                                .foregroundStyle(theme.mutedInk)
                            Text("\(subs) subscriber")
                                .font(.system(size: 13, weight: .regular).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            Haptics.selection()
                            Task {
                                await store.toggleFollowArtist(
                                    browseId: p.id,
                                    name: p.name,
                                    artworkUrl: p.artworkUrl,
                                    monthlyListeners: p.monthlyListenersText
                                )
                            }
                        } label: {
                            Text(isFollowing ? AppStrings.t("Mengikuti", en: "Following") : AppStrings.t("Ikuti", en: "Follow"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 8)
                                .background(isFollowing ? theme.surface2 : Color.clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.9))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.95))

                        Spacer()

                        if !p.topSongs.isEmpty {
                            Button {
                                Haptics.tap()
                                let shuffled = p.topSongs.map(\.track).shuffled()
                                music.isShuffled = true
                                music.playQueue(shuffled, startingAt: 0, autoOpenPlayer: true)
                                dismiss()
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(theme.secondaryInk)
                                    .frame(width: 40, height: 40)
                            }
                            .buttonStyle(.plain)

                            Button {
                                Haptics.medium()
                                music.isShuffled = false
                                music.playQueue(p.topSongs.map(\.track), startingAt: 0, autoOpenPlayer: true)
                                dismiss()
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(theme.accentInk)
                                    .offset(x: 1.5)
                                    .frame(width: 48, height: 48)
                                    .background(theme.accent, in: Circle())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.92))
                        }
                    }

                    // 3. Minimal Inline Underline Tabs (Musik | Album | Tentang)
                    HStack(spacing: 24) {
                        ForEach(ArtistTab.allCases, id: \.self) { tab in
                            let sel = activeTab == tab
                            Button {
                                Haptics.selection()
                                withAnimation(.easeOut(duration: 0.18)) { activeTab = tab }
                            } label: {
                                VStack(spacing: 6) {
                                    Text(tab.rawValue)
                                        .font(.system(size: 14, weight: sel ? .semibold : .regular))
                                        .foregroundStyle(sel ? theme.ink : theme.mutedInk)
                                    Rectangle()
                                        .fill(sel ? theme.accent : Color.clear)
                                        .frame(height: 2)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.top, 4)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(theme.separator.opacity(0.45)).frame(height: 0.6)
                    }

                    // 4. Tab Content
                    switch activeTab {
                    case .music:
                        artistMusicTab(p)
                    case .albums:
                        artistDiscographyTab(p)
                    case .about:
                        artistAboutTab(p)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
    }

    @ViewBuilder
    private func artistMusicTab(_ p: MusicArtistProfile) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if !p.topSongs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(AppStrings.t("Populer", en: "Popular"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.ink)

                    let visible = showAllTopSongs ? p.topSongs : Array(p.topSongs.prefix(5))
                    LazyVStack(spacing: 6) {
                        ForEach(visible) { entry in
                            let isCurrent = music.currentTrack?.id == entry.track.id
                            let isSaved = store.isTrackSavedInCoupleLibrary(entry.track)
                            HStack(spacing: 12) {
                                Text("\(entry.rank)")
                                    .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(isCurrent ? theme.accent : theme.mutedInk)
                                    .frame(width: 20, alignment: .center)

                                Button {
                                    Haptics.tap()
                                    let all = p.topSongs.map(\.track)
                                    let idx = max(0, entry.rank - 1)
                                    music.playQueue(all, startingAt: idx, autoOpenPlayer: true)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 11) {
                                        Group {
                                            if let u = entry.track.resolvedArtworkURL {
                                                CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                                    img.resizable().scaledToFill()
                                                } placeholder: { theme.surface2 }
                                            } else { theme.surface2 }
                                        }
                                        .frame(width: 46, height: 46)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.track.title)
                                                .font(.system(size: 14.5, weight: .medium))
                                                .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                                                .lineLimit(1)
                                            Text(entry.playCountText ?? entry.track.album ?? p.name)
                                                .font(.system(size: 12).monospacedDigit())
                                                .foregroundStyle(theme.secondaryInk)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.selection()
                                    Task { await store.toggleTrackSavedInCoupleLibrary(entry.track) }
                                } label: {
                                    Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                                        .font(.system(size: 18, weight: .regular))
                                        .foregroundStyle(isSaved ? theme.accent : theme.mutedInk)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    if p.topSongs.count > 5 {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { showAllTopSongs.toggle() }
                        } label: {
                            Text(showAllTopSongs ? AppStrings.t("Tampilkan Lebih Sedikit", en: "Show Less") : AppStrings.t("Lihat Semua", en: "See More"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                }
            }

            if !p.albums.isEmpty {
                discographyRow(title: AppStrings.t("Album", en: "Albums"), items: p.albums)
            }

            if !p.relatedArtists.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(AppStrings.t("Penggemar Juga Suka", en: "Fans Also Like"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.ink)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(p.relatedArtists) { rel in
                                Button {
                                    Haptics.tap()
                                    nestedArtist = ArtistNavigationTarget(id: rel.id, browseId: rel.id, fallbackName: rel.name)
                                } label: {
                                    VStack(spacing: 7) {
                                        Group {
                                            if let u = rel.resolvedArtworkURL {
                                                CachedRemoteImage(url: u, maxPixelSize: 220) { img in
                                                    img.resizable().scaledToFill()
                                                } placeholder: { theme.surface2 }
                                            } else { theme.surface2 }
                                        }
                                        .frame(width: 96, height: 96)
                                        .clipShape(Circle())

                                        Text(rel.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                        if let sub = rel.subtitle {
                                            Text(sub)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(theme.mutedInk)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(width: 100)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func artistDiscographyTab(_ p: MusicArtistProfile) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if !p.albums.isEmpty {
                discographyRow(title: AppStrings.t("Album", en: "Albums"), items: p.albums)
            }
            if !p.singles.isEmpty {
                discographyRow(title: AppStrings.t("Single & EP", en: "Singles & EPs"), items: p.singles)
            }
            if p.albums.isEmpty && p.singles.isEmpty {
                Text(AppStrings.t("Belum ada daftar rilis album.", en: "No releases available."))
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.mutedInk)
                    .padding(.vertical, 20)
            }
        }
    }

    @ViewBuilder
    private func artistAboutTab(_ p: MusicArtistProfile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if let monthly = p.monthlyListenersText {
                    statBox(label: AppStrings.t("Pendengar Bulanan", en: "Monthly Listeners"), value: monthly.replacingOccurrences(of: " audiens bulanan", with: ""))
                }
                if let rankID = p.chartRankIndonesia {
                    statBox(label: "Chart Indonesia", value: "#\(rankID)")
                } else if let rankGL = p.chartRankGlobal {
                    statBox(label: "Chart Global", value: "#\(rankGL)")
                }
            }

            if let views = p.totalViewsText, !views.isEmpty {
                Text(views)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
            }

            if let bio = p.bio, !bio.isEmpty {
                Text(bio)
                    .font(.system(size: 14))
                    .lineSpacing(4)
                    .foregroundStyle(theme.ink.opacity(0.88))
            } else {
                Text(AppStrings.t("Biografi artis belum tersedia.", en: "Artist bio unavailable."))
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.mutedInk)
            }
        }
        .padding(.top, 4)
    }

    private func statBox(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .bold).monospacedDigit())
                .foregroundStyle(theme.ink)
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))
    }

    private func discographyRow(title: String, items: [MusicAlbumSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.ink)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(items) { alb in
                        Button {
                            Haptics.tap()
                            selectedAlbum = alb
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Group {
                                    if let u = alb.resolvedArtworkURL {
                                        CachedRemoteImage(url: u, maxPixelSize: 280) { img in
                                            img.resizable().scaledToFill()
                                        } placeholder: { theme.surface2 }
                                    } else { theme.surface2 }
                                }
                                .frame(width: 132, height: 132)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                Text(alb.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                if let y = alb.year {
                                    Text(y)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 132, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Album Detail Sheet (Full Tracklist + Play All + Save Album)

struct AlbumDetailSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let album: MusicAlbumSummary
    var onSelectArtist: ((String?, String) -> Void)? = nil

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var detail: MusicAlbumDetail?
    @State private var isLoading = true

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // Header Cover + Metadata
                    VStack(spacing: 12) {
                        Group {
                            if let u = detail?.resolvedArtworkURL ?? album.resolvedArtworkURL {
                                CachedRemoteImage(url: u, maxPixelSize: 540) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: { theme.surface2 }
                            } else { theme.surface2 }
                        }
                        .frame(width: 196, height: 196)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        VStack(spacing: 4) {
                            Text(detail?.title ?? album.title)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(theme.ink)
                                .multilineTextAlignment(.center)

                            Button {
                                onSelectArtist?(detail?.artistBrowseId, detail?.artist ?? album.artist)
                            } label: {
                                Text(detail?.artist ?? album.artist)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(theme.accent)
                            }
                            .buttonStyle(.plain)

                            if let sub = detail?.subtitle ?? album.year {
                                Text(sub)
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.secondaryInk)
                            }
                        }

                        if let tracks = detail?.tracks, !tracks.isEmpty {
                            HStack(spacing: 12) {
                                Button {
                                    Haptics.medium()
                                    music.playQueue(tracks, startingAt: 0, autoOpenPlayer: true)
                                    dismiss()
                                } label: {
                                    Label(AppStrings.t("Putar", en: "Play"), systemImage: "play.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(theme.accentInk)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(theme.accent, in: Capsule())
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.96))

                                Button {
                                    Haptics.tap()
                                    music.isShuffled = true
                                    music.playQueue(tracks.shuffled(), startingAt: 0, autoOpenPlayer: true)
                                    dismiss()
                                } label: {
                                    Label(AppStrings.t("Acak", en: "Shuffle"), systemImage: "shuffle")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(theme.surface, in: Capsule())
                                        .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.8))
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.96))
                            }
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    if isLoading {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, 24)
                    } else if let tracks = detail?.tracks, !tracks.isEmpty {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                                let isCurrent = music.currentTrack?.id == track.id
                                let isSaved = store.isTrackSavedInCoupleLibrary(track)
                                HStack(spacing: 12) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                                        .foregroundStyle(isCurrent ? theme.accent : theme.mutedInk)
                                        .frame(width: 22)

                                    Button {
                                        Haptics.tap()
                                        music.playQueue(tracks, startingAt: idx, autoOpenPlayer: true)
                                        dismiss()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.system(size: 14.5, weight: .medium))
                                                .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                                                .lineLimit(1)
                                            Text(track.formattedDuration.isEmpty ? track.artist : "\(track.artist) · \(track.formattedDuration)")
                                                .font(.system(size: 12).monospacedDigit())
                                                .foregroundStyle(theme.secondaryInk)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Haptics.selection()
                                        Task { await store.toggleTrackSavedInCoupleLibrary(track) }
                                    } label: {
                                        Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                                            .font(.system(size: 17))
                                            .foregroundStyle(isSaved ? theme.accent : theme.mutedInk)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 7)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .foregroundStyle(theme.accent)
                }
            }
            .task(id: album.id) {
                isLoading = true
                detail = await YouTubeMusicEngine.shared.fetchAlbumDetail(browseId: album.id)
                isLoading = false
            }
        }
        .applyAppTheme()
    }
}
