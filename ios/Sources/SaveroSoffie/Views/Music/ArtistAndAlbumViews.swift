import SwiftUI

// MARK: - Hybrid Spotify × Apple Music Artist Profile & Album Detail Sheets (100% Real YTM Data + Adaptive Glass)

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
        case music
        case albums
        case about

        var label: String {
            switch self {
            case .music: return AppStrings.t("Musik", en: "Music")
            case .albums: return AppStrings.t("Album", en: "Albums")
            case .about: return AppStrings.t("Tentang", en: "About")
            }
        }
    }

    private func localizedMetricText(_ raw: String) -> String {
        if AppStrings.isIndonesian { return raw }
        return raw
            .replacingOccurrences(of: " audiens bulanan", with: " monthly listeners", options: .caseInsensitive)
            .replacingOccurrences(of: " pendengar bulanan", with: " monthly listeners", options: .caseInsensitive)
            .replacingOccurrences(of: " pemutaran", with: " plays", options: .caseInsensitive)
            .replacingOccurrences(of: " ditonton", with: " views", options: .caseInsensitive)
            .replacingOccurrences(of: " jt", with: "M", options: .caseInsensitive)
            .replacingOccurrences(of: " rb", with: "K", options: .caseInsensitive)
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
                            .accessibilityHidden(true)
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
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.ink)
                            .frame(width: 36, height: 36)
                            .adaptiveMusicGlass(shape: .capsule, interactive: true)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppStrings.t("Tutup", en: "Close"))
                }
            }
            .sheet(item: $selectedAlbum) { alb in
                AlbumDetailSheetView(album: alb, onSelectArtist: { bid, name in
                    selectedAlbum = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(180))
                        nestedArtist = ArtistNavigationTarget(
                            id: bid ?? "resolve:\(name)",
                            browseId: bid,
                            fallbackName: name
                        )
                    }
                })
                .environment(store)
                .applyAppTheme()
            }
            .sheet(item: $nestedArtist) { next in
                ArtistProfileSheetView(target: next)
                    .environment(store)
                    .applyAppTheme()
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
                // 1. Stretchy Artist Hero Banner (Compacts Gracefully When No Banner Image Exists!)
                let hasBanner = (p.resolvedArtworkURL != nil)
                let heroHeight: CGFloat = hasBanner ? 268 : 116
                ZStack(alignment: .bottomLeading) {
                    if hasBanner {
                        GeometryReader { geo in
                            let minY = geo.frame(in: .named("artistScroll")).minY
                            let stretch = max(0, minY)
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
                                .frame(width: geo.size.width, height: heroHeight + stretch)
                                .clipped()
                                .offset(y: minY > 0 ? -minY : 0)
                                .overlay(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .clear, location: 0.25),
                                            .init(color: theme.canvas.opacity(0.45), location: 0.72),
                                            .init(color: theme.canvas, location: 1.0)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .offset(y: minY > 0 ? -minY : 0)
                                )
                        }
                        .frame(height: heroHeight)
                    } else {
                        LinearGradient(
                            colors: [
                                theme.accent.opacity(theme.isLight ? 0.14 : 0.24),
                                theme.canvas
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: heroHeight)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        if let rankID = p.chartRankIndonesia {
                            Text(AppStrings.t("#\(rankID) di Indonesia", en: "#\(rankID) in Indonesia"))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(theme.accentInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(theme.accent, in: Capsule())
                        } else if let rankGL = p.chartRankGlobal {
                            Text("#\(rankGL) Global")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(theme.accentInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(theme.accent, in: Capsule())
                        }

                        Text(p.name)
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                }

                // 2. Real Monthly Listeners + Subscribers + Adaptive Glass Controls
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        if let monthly = p.monthlyListenersText, !monthly.isEmpty {
                            Text(localizedMetricText(monthly))
                                .font(.footnote.weight(.medium).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                        }
                        if let subs = p.subscriberCountText, !subs.isEmpty {
                            Text("·")
                                .foregroundStyle(theme.mutedInk)
                            Text("\(localizedMetricText(subs)) \(AppStrings.t("subscriber", en: "subscribers"))")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                    }

                    AdaptiveMusicGlassGroup(spacing: 12) {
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
                                HStack(spacing: 5) {
                                    if isFollowing {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .accessibilityHidden(true)
                                    }
                                    Text(isFollowing ? AppStrings.t("Mengikuti", en: "Following") : AppStrings.t("Ikuti", en: "Follow"))
                                        .font(.system(size: 13.5, weight: .semibold))
                                }
                                .foregroundStyle(isFollowing ? theme.accent : theme.ink)
                                .padding(.horizontal, 18)
                                .frame(minHeight: 40)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.95))
                            .adaptiveMusicGlass(shape: .capsule, tint: isFollowing ? theme.accent.opacity(0.16) : nil, interactive: true)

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
                                        .foregroundStyle(theme.ink)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.92))
                                .adaptiveMusicGlass(shape: .capsule, interactive: true)
                                .accessibilityLabel(AppStrings.t("Putar acak lagu artis", en: "Shuffle artist songs"))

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
                                        .frame(width: 50, height: 50)
                                        .background(theme.accent, in: Circle())
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.92))
                                .accessibilityLabel(AppStrings.t("Putar lagu populer", en: "Play top songs"))
                            }
                        }
                    }

                    // 3. Minimal Inline Underline Tabs (Musik | Album | Tentang)
                    HStack(spacing: 24) {
                        ForEach(ArtistTab.allCases, id: \.self) { tab in
                            let sel = activeTab == tab
                            Button {
                                Haptics.selection()
                                withAnimation(MusicDesignTokens.quickMotion) { activeTab = tab }
                            } label: {
                                VStack(spacing: 6) {
                                    Text(tab.label)
                                        .font(.subheadline.weight(sel ? .semibold : .regular))
                                        .foregroundStyle(sel ? theme.ink : theme.mutedInk)
                                    Rectangle()
                                        .fill(sel ? theme.accent : Color.clear)
                                        .frame(height: 2)
                                }
                                .frame(minHeight: 36)
                                .fixedSize(horizontal: true, vertical: false)
                                .contentShape(Rectangle())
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
        .coordinateSpace(name: "artistScroll")
        .background(theme.canvas.ignoresSafeArea())
    }

    @ViewBuilder
    private func artistMusicTab(_ p: MusicArtistProfile) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if !p.topSongs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    MusicSectionHeader(title: AppStrings.t("Populer", en: "Popular"))

                    let visible = showAllTopSongs ? p.topSongs : Array(p.topSongs.prefix(5))
                    LazyVStack(spacing: 0) {
                        ForEach(Array(visible.enumerated()), id: \.element.id) { idx, entry in
                            let isCurrent = music.currentTrack?.id == entry.track.id
                            let isSaved = store.isTrackSavedInCoupleLibrary(entry.track)
                            VStack(spacing: 0) {
                                HStack(spacing: 12) {
                                    Text("\(entry.rank)")
                                        .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(isCurrent ? theme.accent : theme.mutedInk)
                                        .frame(width: 22, alignment: .center)

                                    Button {
                                        Haptics.tap()
                                        let all = p.topSongs.map(\.track)
                                        let startIdx = max(0, entry.rank - 1)
                                        music.playQueue(all, startingAt: startIdx, autoOpenPlayer: true)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 11) {
                                            ZStack {
                                                Group {
                                                    if let u = entry.track.resolvedArtworkURL {
                                                        CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                                            img.resizable().scaledToFill()
                                                        } placeholder: { theme.surface2 }
                                                    } else { theme.surface2 }
                                                }
                                                .frame(width: 46, height: 46)
                                                .clipped()

                                                if isCurrent {
                                                    Color.black.opacity(0.45)
                                                    MusicMiniEqualizerBars(isPlaying: music.isPlaying, tint: .white, barWidth: 2.2, maxHeight: 12)
                                                }
                                            }
                                            .frame(width: 46, height: 46)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(entry.track.title)
                                                    .font(.system(size: 14.5, weight: isCurrent ? .semibold : .medium))
                                                    .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                                                    .lineLimit(1)
                                                Text(entry.playCountText.map { localizedMetricText($0) } ?? entry.track.album ?? p.name)
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(theme.secondaryInk)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                        .frame(minHeight: 48)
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
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(isSaved ? AppStrings.t("Hapus dari simpanan", en: "Remove from saved") : AppStrings.t("Simpan lagu", en: "Save song"))
                                }
                                .padding(.vertical, 5)

                                if idx < visible.count - 1 {
                                    Rectangle()
                                        .fill(theme.separator.opacity(0.38))
                                        .frame(height: 0.5)
                                        .padding(.leading, 92)
                                }
                            }
                        }
                    }

                    if p.topSongs.count > 5 {
                        Button {
                            withAnimation(MusicDesignTokens.quickMotion) { showAllTopSongs.toggle() }
                        } label: {
                            Text(showAllTopSongs ? AppStrings.t("Tampilkan Lebih Sedikit", en: "Show Less") : AppStrings.t("Lihat Semua", en: "See More"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 6)
                    }
                }
            }

            if !p.albums.isEmpty {
                discographyRow(title: AppStrings.t("Album", en: "Albums"), items: p.albums)
            }

            if !p.relatedArtists.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicSectionHeader(title: AppStrings.t("Penggemar Juga Suka", en: "Fans Also Like"))

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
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
                                        .overlay(Circle().strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.5))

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
                                .buttonStyle(GelatinousPressStyle(scale: 0.95))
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
                    statBox(
                        label: AppStrings.t("Pendengar Bulanan", en: "Monthly Listeners"),
                        value: monthly.replacingOccurrences(of: " audiens bulanan", with: "")
                    )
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
            MusicSectionHeader(title: title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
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
                                .clipShape(RoundedRectangle(cornerRadius: MusicDesignTokens.cardArtworkRadius, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: MusicDesignTokens.cardArtworkRadius, style: .continuous)
                                        .strokeBorder(theme.separator.opacity(0.40), lineWidth: 0.5)
                                )

                                Text(alb.title)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                if let y = alb.year {
                                    Text(y)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 132, alignment: .leading)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.96))
                    }
                }
            }
        }
    }
}

// MARK: - Apple Music Style Album Detail Sheet (Centered 216pt Cover + Soft Ambient Wash + Play & Shuffle Pills)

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
                    // Apple Music Centered Cover Hero + Ambient Tint Wash
                    VStack(spacing: 14) {
                        Group {
                            if let u = detail?.resolvedArtworkURL ?? album.resolvedArtworkURL {
                                CachedRemoteImage(url: u, maxPixelSize: 560) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: { theme.surface2 }
                            } else {
                                ZStack {
                                    theme.surface2
                                    Image(systemName: "opticaldisc")
                                        .font(.system(size: 40, weight: .light))
                                        .foregroundStyle(theme.mutedInk)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .frame(width: 216, height: 216)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.6)
                        )
                        .shadow(color: Color.black.opacity(theme.isLight ? 0.14 : 0.40), radius: 18, y: 10)

                        VStack(spacing: 5) {
                            Text(detail?.title ?? album.title)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(theme.ink)
                                .multilineTextAlignment(.center)

                            Button {
                                Haptics.tap()
                                onSelectArtist?(detail?.artistBrowseId, detail?.artist ?? album.artist)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(detail?.artist ?? album.artist)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.accent)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(theme.accent.opacity(0.75))
                                        .accessibilityHidden(true)
                                }
                                .frame(minHeight: 36)
                            }
                            .buttonStyle(.plain)

                            albumMetaLine
                        }

                        if let tracks = detail?.tracks, !tracks.isEmpty {
                            AdaptiveMusicGlassGroup(spacing: 12) {
                                HStack(spacing: 12) {
                                    Button {
                                        Haptics.medium()
                                        music.isShuffled = false
                                        music.playQueue(tracks, startingAt: 0, autoOpenPlayer: true)
                                        dismiss()
                                    } label: {
                                        Label(AppStrings.t("Putar", en: "Play"), systemImage: "play.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(theme.accentInk)
                                            .frame(maxWidth: .infinity)
                                            .frame(minHeight: 46)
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
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(theme.accent)
                                            .frame(maxWidth: .infinity)
                                            .frame(minHeight: 46)
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.96))
                                    .adaptiveMusicGlass(shape: .capsule, interactive: true)
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .padding(.horizontal, 20)
                    .background(
                        LinearGradient(
                            colors: [
                                theme.accent.opacity(theme.isLight ? 0.10 : 0.18),
                                theme.canvas
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    if isLoading {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, 28)
                    } else if let tracks = detail?.tracks, !tracks.isEmpty {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                                let isCurrent = music.currentTrack?.id == track.id
                                let isSaved = store.isTrackSavedInCoupleLibrary(track)
                                VStack(spacing: 0) {
                                    HStack(spacing: 12) {
                                        Group {
                                            if isCurrent {
                                                MusicMiniEqualizerBars(isPlaying: music.isPlaying, tint: theme.accent, barWidth: 2.2, maxHeight: 12)
                                            } else {
                                                Text("\(idx + 1)")
                                                    .font(.footnote.weight(.medium).monospacedDigit())
                                                    .foregroundStyle(theme.mutedInk)
                                            }
                                        }
                                        .frame(width: 24, alignment: .center)

                                        Button {
                                            Haptics.tap()
                                            music.playQueue(tracks, startingAt: idx, autoOpenPlayer: true)
                                            dismiss()
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2.5) {
                                                Text(track.title)
                                                    .font(isCurrent ? MusicDesignTokens.rowTitleActiveFont : MusicDesignTokens.rowTitleFont)
                                                    .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                                                    .lineLimit(1)
                                                Text(track.formattedDuration.isEmpty ? track.artist : "\(track.artist) · \(track.formattedDuration)")
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(theme.secondaryInk)
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            Haptics.selection()
                                            Task { await store.toggleTrackSavedInCoupleLibrary(track) }
                                        } label: {
                                            Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                                                .font(.body)
                                                .foregroundStyle(isSaved ? theme.accent : theme.mutedInk)
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(isSaved ? AppStrings.t("Hapus dari simpanan", en: "Remove from saved") : AppStrings.t("Simpan lagu", en: "Save song"))
                                    }
                                    .padding(.vertical, 4)

                                    if idx < tracks.count - 1 {
                                        Rectangle()
                                            .fill(theme.separator.opacity(0.40))
                                            .frame(height: 0.5)
                                            .padding(.leading, 36)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)

                        albumFooterSummary(tracks: tracks)
                            .padding(.horizontal, 20)
                            .padding(.top, 4)
                    }
                }
                .padding(.bottom, 36)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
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

    @ViewBuilder
    private var albumMetaLine: some View {
        HStack(spacing: 6) {
            if let sub = detail?.subtitle ?? album.year, !sub.isEmpty {
                Text(sub)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
            }
            if music.forcedDolbySpatial {
                Text("·")
                    .font(.caption)
                    .foregroundStyle(theme.mutedInk)
                Label("Dolby Spatial", systemImage: "hifispeaker")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.secondaryInk)
            }
            Text("·")
                .font(.caption)
                .foregroundStyle(theme.mutedInk)
            Label("AAC", systemImage: "waveform")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.secondaryInk)
        }
    }

    private func albumFooterSummary(tracks: [MusicTrack]) -> some View {
        let totalSecs = Int(tracks.reduce(0.0) { $0 + max(0, $1.durationSeconds) })
        let totalMins = max(1, totalSecs / 60)
        return VStack(alignment: .leading, spacing: 3) {
            if let year = album.year, !year.isEmpty {
                Text(year)
                    .font(.caption)
                    .foregroundStyle(theme.mutedInk)
            }
            Text(totalSecs > 0
                ? "\(tracks.count) lagu · \(totalMins) menit"
                : "\(tracks.count) lagu")
                .font(.caption.monospacedDigit())
                .foregroundStyle(theme.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
