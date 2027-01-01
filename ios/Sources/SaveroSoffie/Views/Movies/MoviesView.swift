import SwiftUI

// MARK: - Cinema Navigation, Filter & Unified Saved Models

private enum MoviesSubTab: String, CaseIterable, Identifiable {
    case home, film, serial, anime, jadwal
    var id: String { rawValue }
    var label: String {
        switch self {
        case .home: return AppStrings.t("Beranda", en: "Home")
        case .film: return AppStrings.t("Film", en: "Films")
        case .serial: return AppStrings.t("Serial", en: "Series")
        case .anime: return "Anime"
        case .jadwal: return AppStrings.t("Jadwal", en: "Night")
        }
    }
}

private enum CinemaSearchKind: String, CaseIterable, Identifiable {
    case movie, tv, anime, person
    var id: String { rawValue }
    var label: String {
        switch self {
        case .movie: return AppStrings.t("Film", en: "Films")
        case .tv: return AppStrings.t("Serial", en: "Series")
        case .anime: return "Anime"
        case .person: return AppStrings.t("Aktor", en: "Actors")
        }
    }
    var tmdbKind: TmdbMediaKind? {
        switch self {
        case .movie: return .movie
        case .tv: return .tv
        case .person: return .person
        case .anime: return nil
        }
    }
}

private enum CinemaListSort: String, CaseIterable, Identifiable {
    case newest, titleAZ, rating
    var id: String { rawValue }
    var label: String {
        switch self {
        case .newest: return AppStrings.t("Terbaru", en: "Recently Added")
        case .titleAZ: return "A–Z"
        case .rating: return AppStrings.t("Rating Tertinggi", en: "Top Rated")
        }
    }
}

private struct CinemaBrowseCategory: Identifiable, Equatable {
    let id: Int
    let tvGenreId: Int
    let nameID: String
    let nameEN: String
    var label: String { AppStrings.t(nameID, en: nameEN) }

    static let all: [CinemaBrowseCategory] = [
        .init(id: 28, tvGenreId: 10759, nameID: "Aksi & Petualangan", nameEN: "Action & Adventure"),
        .init(id: 10749, tvGenreId: 18, nameID: "Romantis", nameEN: "Romance"),
        .init(id: 35, tvGenreId: 35, nameID: "Komedi", nameEN: "Comedy"),
        .init(id: 18, tvGenreId: 18, nameID: "Drama", nameEN: "Drama"),
        .init(id: 878, tvGenreId: 10765, nameID: "Sci-Fi & Fantasi", nameEN: "Sci-Fi & Fantasy"),
        .init(id: 53, tvGenreId: 9648, nameID: "Thriller & Misteri", nameEN: "Thriller & Mystery"),
        .init(id: 27, tvGenreId: 9648, nameID: "Horor", nameEN: "Horror"),
        .init(id: 16, tvGenreId: 16, nameID: "Animasi", nameEN: "Animation"),
        .init(id: 80, tvGenreId: 80, nameID: "Kriminal", nameEN: "Crime"),
        .init(id: 14, tvGenreId: 10765, nameID: "Fantasi", nameEN: "Fantasy"),
        .init(id: 99, tvGenreId: 99, nameID: "Dokumenter", nameEN: "Documentary"),
        .init(id: 10751, tvGenreId: 10751, nameID: "Keluarga", nameEN: "Family")
    ]
}

private struct CinemaHeroCandidate {
    let title: String
    let subtitle: String
    let tag: String
    let posterURL: URL?
    let isResume: Bool
    let playback: CinemaPlaybackItem?
    let detailTarget: CinemaDetailTarget
}

private struct CinemaSavedListEntry: Identifiable {
    let id: String
    let title: String
    let posterURL: URL?
    let fallbackIcon: String
    let rating: Double?
    let badge: String?
    let detailTarget: CinemaDetailTarget
}

// MARK: - Netflix iOS Native Cinema Hub (100% ThemeEngine.shared, Zero Hardcode, Strict /unslop)

struct MoviesView: View {
    @Environment(AppStore.self) private var store

    var isEmbedded: Bool = false
    var externalSearchMode: Binding<Bool>? = nil
    var externalGachaToken: Int = 0

    @State private var subTab: MoviesSubTab = .home
    @State private var statusFilter = "all"
    @State private var listSort: CinemaListSort = .newest
    @State private var usePosterGridForCatalog = false
    @State private var continueFilter: CoupleProfile? = nil
    @State private var selectedDetailTarget: CinemaDetailTarget? = nil
    @State private var expandedSeriesId: String?

    // Category Overlay & Discover (with Media Type, Sort, Rating & Mood Micro-Genres)
    @State private var showCategorySheet = false
    @State private var activeCategory: CinemaBrowseCategory?
    @State private var activeMood: CinemaMoodPreset?
    @State private var discoverMediaKind: CinemaMediaType = .movie
    @State private var discoverSortBy: String = "popularity.desc"
    @State private var discoverMinRating: Double = 0
    @State private var categoryItems: [CinemaRecommendationItem] = []
    @State private var isLoadingCategory = false

    // Live Feeds: Platform Discovery, Top 10 Today & Couple Recommendations
    @State private var selectedPlatform: CinemaStreamingPlatform = .netflix
    @State private var platformMediaKind: CinemaMediaType = .tv
    @State private var platformItems: [CinemaRecommendationItem] = []
    @State private var isLoadingPlatform = false
    @State private var platformLoadTask: Task<Void, Never>?

    @State private var top10Items: [CinemaRecommendationItem] = []
    @State private var isLoadingTop10 = false

    @State private var recommendations: [CinemaRecommendationItem] = []
    @State private var isLoadingRecommendations = false

    // Live Dynamic Anime Feeds (Zero Hardcode)
    @State private var selectedAnimeFeed: AnimeCatalogFeed = .airingNow
    @State private var animeFeedItems: [AnimeSearchItem] = []
    @State private var isLoadingAnimeFeed = false
    @State private var animeFeedTask: Task<Void, Never>?

    // Dedicated Netflix Search Mode
    @State private var isSearchMode = false
    @State private var searchQuery = ""
    @State private var searchKind: CinemaSearchKind = .movie
    @State private var tmdbResults: [TmdbSearchItem] = []
    @State private var animeSearchResults: [AnimeSearchItem] = []
    @State private var isSearchingRemote = false
    @State private var searchError: String?
    @State private var addingTmdbIds: Set<Int> = []
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var isSearchFocused: Bool

    // Watchlist Gacha State
    @State private var isGachaSpinning = false
    @State private var gachaMovie: MovieItem?

    // Movie Night Planner State
    @State private var selectedPlanMovieId = ""
    @State private var planDate = Date().addingTimeInterval(3600 * 5)
    @State private var selectedSnacks: Set<String> = ["Popcorn Caramel", "Matcha & Kopi"]
    @State private var customSnack = ""

    private let snackPresets = ["Popcorn Caramel", "Martabak Manis", "Mie Gacoan", "Matcha & Kopi", "KFC / Wingstop"]
    private let posterGridColumns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    private var hasQueryText: Bool { !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var watchlistMovies: [MovieItem] { store.movies.filter { $0.status == "watchlist" } }

    private var filteredMovies: [MovieItem] {
        let base = statusFilter == "all" ? store.movies : store.movies.filter { $0.status == statusFilter }
        switch listSort {
        case .newest: return base
        case .titleAZ: return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .rating: return base.sorted { ($0.tmdbRating ?? 0) > ($1.tmdbRating ?? 0) }
        }
    }

    private var unifiedSavedEntries: [CinemaSavedListEntry] {
        let movieList: [CinemaSavedListEntry] = (watchlistMovies.isEmpty ? store.movies : watchlistMovies).prefix(10).map { m in
            CinemaSavedListEntry(
                id: "m-\(m.id)",
                title: m.title,
                posterURL: CinemaHistoryHelpers.resolveImageURL(m.posterUrl, tmdbSize: "w342"),
                fallbackIcon: "film",
                rating: m.tmdbRating,
                badge: nil,
                detailTarget: movieToDetailTarget(m)
            )
        }
        let seriesList: [CinemaSavedListEntry] = store.tvSeries.prefix(8).map { s in
            CinemaSavedListEntry(
                id: "tv-\(s.id)",
                title: s.title,
                posterURL: CinemaHistoryHelpers.resolveImageURL(s.posterUrl, tmdbSize: "w342"),
                fallbackIcon: "tv",
                rating: s.tmdbRating,
                badge: s.totalSeasons.map { "\($0)S" } ?? "TV",
                detailTarget: seriesToDetailTarget(s)
            )
        }
        let animeList: [CinemaSavedListEntry] = store.savedAnime.prefix(8).map { a in
            CinemaSavedListEntry(
                id: "an-\(a.id)",
                title: a.title,
                posterURL: CinemaHistoryHelpers.resolveImageURL(a.posterUrl, tmdbSize: "w342"),
                fallbackIcon: "tv",
                rating: a.score,
                badge: "Anime",
                detailTarget: animeToDetailTarget(a)
            )
        }
        return movieList + seriesList + animeList
    }

    // MARK: - Body

    var body: some View {
        let _ = theme.palette
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isSearchMode {
                    searchTopBar
                    searchExperienceBody
                } else {
                    if !isEmbedded {
                        netflixTopAppBar
                    }
                    filterPillsStrip
                        .zIndex(2)

                    if let pick = gachaMovie {
                        gachaPickCard(pick)
                    }

                    if let invite = cinema.watchPartyInviteBanner {
                        watchPartyInviteCard(invite)
                    }

                    if let mood = activeMood {
                        moodDiscoverSection(mood)
                    } else if let category = activeCategory {
                        categoryDiscoverSection(category)
                    } else {
                        switch subTab {
                        case .home: homeFeedSection
                        case .film: filmsSection
                        case .serial: seriesSection
                        case .anime: animeDiscoverySection
                        case .jadwal: movieNightPlannerSection
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, isEmbedded ? 2 : 4)
            .tabContentBottomInset()
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeSoftEffect(.bottom)
        .onChange(of: isSearchMode) { _, active in
            if let ext = externalSearchMode, ext.wrappedValue != active {
                ext.wrappedValue = active
            }
        }
        .onChange(of: externalSearchMode?.wrappedValue ?? false) { _, wantSearch in
            if wantSearch != isSearchMode {
                withAnimation(.easeOut(duration: 0.20)) { isSearchMode = wantSearch }
                if wantSearch { isSearchFocused = true }
            }
        }
        .onChange(of: externalGachaToken) { _, token in
            guard token > 0 else { return }
            runWatchlistGacha()
        }
        .task {
            prefetchSavedAndHistoryPosters()
            async let progressTask: Void = cinema.loadWatchProgress()
            async let commentsTask: Void = cinema.loadLatestComments()
            async let recentTask: Void = cinema.loadRecentlyAddedAndTheatrical()
            async let top10Task: Void = loadTop10()
            async let platformTask: Void = loadPlatformCatalog(platform: selectedPlatform, kind: platformMediaKind)
            _ = await (progressTask, commentsTask, recentTask, top10Task, platformTask)
            prefetchSavedAndHistoryPosters()
            await refreshRecommendations()
        }
        .refreshable {
            await store.loadAgendaDomains(force: true)
            async let progressTask: Void = cinema.loadWatchProgress()
            async let commentsTask: Void = cinema.loadLatestComments()
            async let recentTask: Void = cinema.loadRecentlyAddedAndTheatrical()
            async let top10Task: Void = loadTop10()
            async let platformTask: Void = loadPlatformCatalog(platform: selectedPlatform, kind: platformMediaKind)
            _ = await (progressTask, commentsTask, recentTask, top10Task, platformTask)
            await refreshRecommendations()
            if subTab == .anime { await loadAnimeFeed(selectedAnimeFeed) }
        }
        .onChange(of: cinema.myWatchHistory.first?.id) { _, _ in Task { await refreshRecommendations() } }
        .onChange(of: searchQuery) { _, _ in triggerSearch(immediate: false) }
        .onChange(of: searchKind) { _, _ in if hasQueryText { triggerSearch(immediate: true) } }
        .onChange(of: subTab) { _, next in
            switch next {
            case .serial: searchKind = .tv
            case .anime:
                searchKind = .anime
                if animeFeedItems.isEmpty { scheduleAnimeFeedLoad(selectedAnimeFeed) }
            default: searchKind = .movie
            }
        }
        .onDisappear {
            searchTask?.cancel()
            platformLoadTask?.cancel()
            animeFeedTask?.cancel()
        }
        .sheet(item: $selectedDetailTarget) { target in
            CinemaTitleDetailModalView(
                target: target,
                onPlanMovieNight: { chosen in
                    selectedPlanMovieId = chosen.id
                    withAnimation(.easeOut(duration: 0.20)) { activeCategory = nil; subTab = .jadwal }
                }
            )
            .environment(store)
            .applyAppTheme()
        }
        .sheet(isPresented: $showCategorySheet) {
            CinemaCategoryOverlaySheet(selectedCategory: activeCategory) { chosen in
                showCategorySheet = false
                withAnimation(.easeOut(duration: 0.20)) { activeMood = nil; activeCategory = chosen }
                if let chosen { Task { await loadCategoryDiscover(chosen) } }
            }
            .applyAppTheme()
        }
    }

    // MARK: - 1. Quiet Top Bar & Bulletproof Filter Pills

    private var netflixTopAppBar: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(AppStrings.t("Sinema", en: "Cinema"))
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.ink)
                .lineLimit(1)

            Spacer(minLength: 8)

            if !store.movies.isEmpty {
                Button { runWatchlistGacha() } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(isGachaSpinning ? theme.accent : theme.secondaryInk)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                .disabled(isGachaSpinning)
                .accessibilityLabel(AppStrings.t("Acak film", en: "Shuffle movie"))
            }

            Button {
                Haptics.tap()
                withAnimation(.easeOut(duration: 0.20)) { isSearchMode = true }
                isSearchFocused = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(theme.ink)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
            .accessibilityLabel(AppStrings.t("Cari", en: "Search"))
        }
    }

    private var filterPillsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let activeCat = activeCategory {
                    Button {
                        Haptics.selection()
                        withAnimation(.easeOut(duration: 0.20)) { activeCategory = nil; categoryItems = [] }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .frame(width: 32, height: 32)
                            .background(theme.surface, in: Circle())
                            .overlay(Circle().strokeBorder(theme.separator.opacity(0.75), lineWidth: 0.6))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button { Haptics.tap(); showCategorySheet = true } label: {
                        HStack(spacing: 4) {
                            Text(activeCat.label).font(.system(size: 13, weight: .medium))
                            Image(systemName: "chevron.down").font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(theme.accent, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(MoviesSubTab.allCases) { tab in
                        let sel = subTab == tab
                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.20)) { activeMood = nil; subTab = tab }
                        } label: {
                            Text(tab.label)
                                .font(.system(size: 13, weight: sel ? .semibold : .medium))
                                .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 12).frame(height: 32)
                                .background(sel ? theme.accent : theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(sel ? Color.clear : theme.separator.opacity(0.7), lineWidth: 0.6))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button { Haptics.tap(); showCategorySheet = true } label: {
                        HStack(spacing: 4) {
                            Text(AppStrings.t("Kategori", en: "Categories"))
                                .font(.footnote.weight(.medium))
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.separator.opacity(0.7), lineWidth: 0.6))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
            .padding(.trailing, 12)
        }
        .contentShape(Rectangle())
    }

    // MARK: - 2. Home Feed (Hero + Unified Continue Watching + My List + Platforms + Top 10 + Recommendations + Latest Comments)

    private var homeFeedSection: some View {
        let allUnified = cinema.unifiedContinueWatching()
        return VStack(alignment: .leading, spacing: 24) {
            if let hero = heroCandidate {
                heroBillboardCard(hero)
            }

            if !allUnified.isEmpty {
                unifiedContinueWatchingStrip(allItems: allUnified)
            }

            moodMicroGenresRail

            if !unifiedSavedEntries.isEmpty {
                homeMyListRail
            }

            streamingPlatformRail

            CinemaTop10Rail(
                title: AppStrings.t("Top 10 Hari Ini", en: "Top 10 Today"),
                items: top10Items,
                isLoading: isLoadingTop10,
                onSelect: { rec in
                    Haptics.tap()
                    selectedDetailTarget = rec.asDetailTarget
                }
            )

            if !recommendations.isEmpty || isLoadingRecommendations {
                CinemaRecommendationRail(
                    title: AppStrings.t("Mungkin Kamu Suka", en: "You May Also Like"),
                    items: recommendations,
                    isLoading: isLoadingRecommendations,
                    onSelect: { rec in
                        Haptics.tap()
                        selectedDetailTarget = rec.asDetailTarget
                    }
                )
            }

            CinemaLatestCommentsRail(comments: cinema.latestComments) { comment in
                selectedDetailTarget = comment.asDetailTarget
            }

            if !cinema.recentlyAddedMovies.isEmpty {
                recentlyAddedShelf(
                    title: AppStrings.t("Baru Ditambahkan — Film", en: "Recently Added — Movies"),
                    items: cinema.recentlyAddedMovies
                )
            }

            if !cinema.recentlyAddedSeries.isEmpty {
                recentlyAddedShelf(
                    title: AppStrings.t("Baru Ditambahkan — Serial", en: "Recently Added — Series"),
                    items: cinema.recentlyAddedSeries
                )
            }
        }
    }

    @ViewBuilder
    private func recentlyAddedShelf(title: String, items: [CinemaRecentlyAddedRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { row in
                        let inTheaters = row.resolvedMediaType == .movie && cinema.theatricalEntry(forTmdbId: row.tmdbId) != nil
                        Button {
                            Haptics.tap()
                            selectedDetailTarget = row.asDetailTarget
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    CachedRemoteImage(url: row.resolvedBackdropOrPosterURL, maxPixelSize: 480) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: {
                                        theme.surface2
                                    }
                                    .frame(width: 196, height: 110)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.5)
                                    )

                                    VStack(alignment: .leading, spacing: 4) {
                                        if inTheaters {
                                            Text(AppStrings.t("Sedang Tayang Bioskop", en: "In ID Theaters"))
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.48))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(Color.black.opacity(0.72), in: Capsule())
                                                .overlay(Capsule().strokeBorder(Color.orange.opacity(0.55), lineWidth: 0.5))
                                        }
                                        if row.isExplicitCam {
                                            Text("CAM")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(Color(red: 1.0, green: 0.68, blue: 0.68))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2.5)
                                                .background(Color.red.opacity(0.32), in: Capsule())
                                        }
                                        if let epBadge = row.latestEpisodeBadge {
                                            Text(epBadge)
                                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(Color.black.opacity(0.76), in: Capsule())
                                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
                                        }
                                    }
                                    .padding(6)
                                }

                                Text(row.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)

                                HStack(spacing: 5) {
                                    Text("\(row.releaseYear)")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(theme.mutedInk)
                                    if let q = row.qualityLabel, !q.isEmpty {
                                        Text("· \(q)")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(row.isExplicitCam ? Color.orange : theme.secondaryInk)
                                    }
                                }
                            }
                            .frame(width: 196, alignment: .leading)
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.97))
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var heroCandidate: CinemaHeroCandidate? {
        if let wl = watchlistMovies.first(where: { !$0.posterUrl.isEmpty }) ?? store.movies.first(where: { !$0.posterUrl.isEmpty }) {
            let meta = [
                wl.year.map { "\($0)" },
                wl.tmdbRating.flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil },
                wl.genres?.prefix(2).joined(separator: " · ")
            ].compactMap { $0 }.joined(separator: " · ")
            let pb: CinemaPlaybackItem? = (wl.tmdbId ?? 0) > 0
                ? CinemaPlaybackItem(mediaType: .movie, tmdbId: wl.tmdbId, title: wl.title, posterPath: wl.posterUrl, backdropPath: wl.backdropUrl, overview: wl.overview)
                : nil
            return CinemaHeroCandidate(
                title: wl.title,
                subtitle: meta.isEmpty ? AppStrings.t("Daftar tontonan kalian", en: "Your shared watchlist") : meta,
                tag: wl.status == "watchlist" ? AppStrings.t("Daftar saya", en: "My list") : AppStrings.t("Pilihan berdua", en: "Couple pick"),
                posterURL: CinemaHistoryHelpers.resolveImageURL(wl.posterUrl, tmdbSize: "w780"),
                isResume: false,
                playback: pb,
                detailTarget: movieToDetailTarget(wl)
            )
        }
        if let top = top10Items.first {
            let meta = [
                top.year.map { "\($0)" },
                top.rating.flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil },
                top.mediaType.label
            ].compactMap { $0 }.joined(separator: " · ")
            return CinemaHeroCandidate(
                title: top.title,
                subtitle: meta,
                tag: AppStrings.t("Top 1 hari ini", en: "Top 1 today"),
                posterURL: CinemaHistoryHelpers.resolveImageURL(top.posterURL, tmdbSize: "w780"),
                isResume: false,
                playback: top.asPlaybackItem,
                detailTarget: top.asDetailTarget
            )
        }
        if let rec = recommendations.first {
            let meta = [
                rec.year.map { "\($0)" },
                rec.rating.flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil },
                rec.mediaType.label
            ].compactMap { $0 }.joined(separator: " · ")
            return CinemaHeroCandidate(
                title: rec.title,
                subtitle: meta,
                tag: AppStrings.t("Rekomendasi", en: "Recommended"),
                posterURL: CinemaHistoryHelpers.resolveImageURL(rec.posterURL, tmdbSize: "w780"),
                isResume: false,
                playback: rec.asPlaybackItem,
                detailTarget: rec.asDetailTarget
            )
        }
        if let active = cinema.unifiedContinueWatching().first?.primaryRow {
            let pb = CinemaPlaybackItem.fromProgressRow(active)
            let unit = active.resolvedMediaType == .tv ? "S\(active.season):E\(active.episode)" : active.resolvedMediaType.label
            let prog = CinemaWatchStore.formatMinuteProgress(positionSec: active.positionSec, durationSec: active.durationSec, completed: active.completed)
            return CinemaHeroCandidate(
                title: active.title,
                subtitle: "\(unit) · \(prog)",
                tag: AppStrings.t("Lanjut nonton", en: "Continue watching"),
                posterURL: pb.resolvedPosterURL ?? pb.resolvedBackdropURL,
                isResume: true,
                playback: pb,
                detailTarget: CinemaHistoryHelpers.detailTarget(from: active)
            )
        }
        return nil
    }

    private func heroBillboardCard(_ hero: CinemaHeroCandidate) -> some View {
        ZStack(alignment: .bottom) {
            Button {
                Haptics.tap()
                selectedDetailTarget = hero.detailTarget
            } label: {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 396)
                    .overlay {
                        CachedRemoteImage(url: hero.posterURL, maxPixelSize: 800) { $0.resizable().scaledToFill() } placeholder: {
                            theme.surface2.overlay(Image(systemName: "film").font(.system(size: 28, weight: .regular)).foregroundStyle(theme.mutedInk))
                        }
                    }
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.06), location: 0.0),
                                .init(color: .clear, location: 0.40),
                                .init(color: Color.black.opacity(0.68), location: 0.74),
                                .init(color: Color.black.opacity(0.92), location: 1.0)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    }
                    .contentShape(Rectangle())
                    .clipped()
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.99))

            VStack(spacing: 8) {
                Text(hero.tag)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.90))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.black.opacity(0.44), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text(hero.title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                if !hero.subtitle.isEmpty {
                    Text(hero.subtitle)
                        .font(.system(size: 12.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.84))
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    Button {
                        Haptics.tap()
                        if let pb = hero.playback { cinema.playSolo(pb) }
                        else { selectedDetailTarget = hero.detailTarget }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill").font(.system(size: 13.5, weight: .medium))
                            Text(hero.isResume ? AppStrings.t("Lanjutkan", en: "Resume") : AppStrings.t("Putar", en: "Play"))
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.97))

                    Button {
                        Haptics.tap()
                        if let pb = hero.playback { cinema.startWatchTogether(pb, sendChatInvite: true) }
                        else { selectedDetailTarget = hero.detailTarget }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "person.2").font(.system(size: 13.5, weight: .medium))
                            Text(AppStrings.t("Bareng", en: "Together"))
                                .font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.26), lineWidth: 0.6))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.97))
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .contentShape(Rectangle())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6))
    }

    // MARK: - 3. Unified 1-Row Continue Watching (Savero & Soffie with Chibi Indicators)

    private func unifiedContinueWatchingStrip(allItems: [CinemaUnifiedContinueItem]) -> some View {
        let displayed = cinema.unifiedContinueWatching(filter: continueFilter)
        let hasPartnerLive = allItems.contains(where: \.isPartnerLive)
        let hasSavero = allItems.contains { $0.saveroRow != nil }
        let hasSoffie = allItems.contains { $0.soffieRow != nil }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(AppStrings.t("Lanjut Nonton", en: "Continue Watching"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)

                if hasPartnerLive {
                    HStack(spacing: 4) {
                        Circle().fill(SemanticPalette.callActiveGreen).frame(width: 6, height: 6)
                        Text("Live")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(SemanticPalette.callActiveGreen)
                    }
                }

                Spacer(minLength: 4)

                if hasSavero && hasSoffie {
                    HStack(spacing: 4) {
                        continueFilterPill(label: AppStrings.t("Semua", en: "All"), target: nil)
                        continueFilterPill(label: CoupleProfile.savero.rawValue, target: .savero)
                        continueFilterPill(label: CoupleProfile.soffie.rawValue, target: .soffie)
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(displayed.prefix(16)) { item in
                        let primary = item.primaryRow
                        let secondary: CinemaWatchProgressRow? = {
                            guard continueFilter == nil, item.hasBothProfiles else { return nil }
                            return primary.profile == CoupleProfile.savero.rawValue ? item.soffieRow : item.saveroRow
                        }()
                        let isMine = primary.profile == store.activeProfile.rawValue
                        CinemaPosterHistoryCard(
                            row: primary,
                            secondaryRow: secondary,
                            isPartnerRow: !isMine,
                            isLiveNow: item.isPartnerLive,
                            width: 204,
                            onPlay: { cinema.playFromHistory(primary, watchTogether: false) },
                            onWatchTogether: { cinema.playFromHistory(primary, watchTogether: true, sendChatInvite: true) },
                            onInfo: { selectedDetailTarget = CinemaHistoryHelpers.detailTarget(from: primary) },
                            onRemove: isMine ? { Task { await cinema.removeWatchProgress(primary) } } : nil
                        )
                    }
                }
            }
        }
    }

    private func continueFilterPill(label: String, target: CoupleProfile?) -> some View {
        let active = continueFilter == target
        return Button {
            Haptics.selection()
            withAnimation(.easeOut(duration: 0.18)) { continueFilter = target }
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                .padding(.horizontal, 8).frame(height: 24)
                .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(active ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Unified My List Rail (Movies + TV Series + Anime)

    private var homeMyListRail: some View {
        let entries = unifiedSavedEntries
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppStrings.t("Daftar Saya", en: "My List"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Button {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.20)) { subTab = .film }
                } label: {
                    HStack(spacing: 4) {
                        Text(AppStrings.t("Lihat Semua", en: "See All")).font(.system(size: 12.5, weight: .medium))
                        Image(systemName: "chevron.right").font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(theme.secondaryInk)
                }.buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 8) {
                    ForEach(entries.prefix(16)) { entry in
                        CinemaPosterGridTile(
                            title: entry.title,
                            posterURL: entry.posterURL,
                            fallbackIcon: entry.fallbackIcon,
                            rating: entry.rating,
                            badge: entry.badge,
                            showCaptionBelow: true,
                            onTap: { selectedDetailTarget = entry.detailTarget }
                        )
                        .frame(width: 106)
                    }
                }
            }
        }
    }

    // MARK: - 5. Live Streaming Platforms Row (Netflix, Prime, Disney+, Apple TV+, Max, Viu, Vidio, Crunchyroll...)

    private var streamingPlatformRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(AppStrings.t("Tayang di Platform", en: "Streaming Platforms"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.ink)

                if isLoadingPlatform {
                    ProgressView().controlSize(.mini).tint(theme.mutedInk)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    platformKindPill(.tv, label: AppStrings.t("Serial", en: "Series"))
                    platformKindPill(.movie, label: AppStrings.t("Film", en: "Films"))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CinemaStreamingPlatform.allCases) { platform in
                        CinemaPlatformLogoPill(
                            platform: platform,
                            isSelected: selectedPlatform == platform
                        ) {
                            withAnimation(.easeOut(duration: 0.18)) { selectedPlatform = platform }
                            schedulePlatformLoad(platform: platform, kind: platformMediaKind)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 8) {
                    if platformItems.isEmpty && isLoadingPlatform {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.surface2)
                                .frame(width: 106, height: 158)
                        }
                    } else if platformItems.isEmpty {
                        Text(AppStrings.t("Belum ada katalog untuk \(selectedPlatform.label)", en: "No titles found for \(selectedPlatform.label)"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.mutedInk)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(platformItems.prefix(16)) { item in
                            CinemaPosterGridTile(
                                title: item.title,
                                posterURL: CinemaHistoryHelpers.resolveImageURL(item.posterURL, tmdbSize: "w342"),
                                fallbackIcon: item.mediaType == .tv ? "tv" : "film",
                                rating: item.rating,
                                badge: nil,
                                showCaptionBelow: true,
                                onTap: { selectedDetailTarget = item.asDetailTarget }
                            )
                            .frame(width: 106)
                        }
                    }
                }
            }
        }
    }

    private func platformKindPill(_ kind: CinemaMediaType, label: String) -> some View {
        let active = platformMediaKind == kind
        return Button {
            Haptics.selection()
            guard platformMediaKind != kind else { return }
            withAnimation(.easeOut(duration: 0.18)) { platformMediaKind = kind }
            schedulePlatformLoad(platform: selectedPlatform, kind: kind)
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                .padding(.horizontal, 8).frame(height: 24)
                .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(active ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 6. Category Discover Grid

    private func categoryDiscoverSection(_ category: CinemaBrowseCategory) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(category.label)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.ink)
                if isLoadingCategory { ProgressView().controlSize(.mini).tint(theme.mutedInk) }
                Spacer()
                Text("\(categoryItems.count)").font(.system(size: 12).monospacedDigit()).foregroundStyle(theme.mutedInk)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    discoverChip(AppStrings.t("Film", en: "Movies"), active: discoverMediaKind == .movie) {
                        discoverMediaKind = .movie; Task { await loadCategoryDiscover(category) }
                    }
                    discoverChip(AppStrings.t("Serial", en: "Series"), active: discoverMediaKind == .tv) {
                        discoverMediaKind = .tv; Task { await loadCategoryDiscover(category) }
                    }
                    discoverChip(AppStrings.t("Populer", en: "Popular"), active: discoverSortBy == "popularity.desc") {
                        discoverSortBy = "popularity.desc"; Task { await loadCategoryDiscover(category) }
                    }
                    discoverChip(AppStrings.t("Rating Tertinggi", en: "Top Rated"), active: discoverSortBy == "vote_average.desc") {
                        discoverSortBy = "vote_average.desc"; Task { await loadCategoryDiscover(category) }
                    }
                    discoverChip("★ 7+", active: discoverMinRating >= 7.0) {
                        discoverMinRating = discoverMinRating >= 7.0 ? 0 : 7.0
                        Task { await loadCategoryDiscover(category) }
                    }
                }
            }

            CinemaRecommendationGrid(items: categoryItems, isLoading: isLoadingCategory) { rec in
                selectedDetailTarget = rec.asDetailTarget
            }
        }
    }

    private func moodDiscoverSection(_ mood: CinemaMoodPreset) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.18)) { activeMood = nil; categoryItems = [] }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 30, height: 30)
                        .background(theme.surface, in: Circle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 1) {
                    Text(mood.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.ink)
                    Text(mood.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.mutedInk)
                }
                Spacer()
                if isLoadingCategory { ProgressView().controlSize(.mini).tint(theme.mutedInk) }
            }

            CinemaRecommendationGrid(items: categoryItems, isLoading: isLoadingCategory) { rec in
                selectedDetailTarget = rec.asDetailTarget
            }
        }
    }

    private var moodMicroGenresRail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(AppStrings.t("Mood Nonton Malam Ini", en: "Tonight's Mood"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.ink)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CinemaMoodPreset.curated) { mood in
                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.20)) {
                                activeCategory = nil
                                activeMood = mood
                            }
                            Task { await loadMoodDiscover(mood) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mood.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                Text(mood.label)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(theme.ink)
                            }
                            .padding(.horizontal, 12).frame(height: 34)
                            .background(theme.surface, in: Capsule())
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                    }
                }
            }
        }
    }

    private func watchPartyInviteCard(_ packet: WatchTogetherPacket) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.accentInk)
                .frame(width: 34, height: 34)
                .background(theme.accent, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(AppStrings.t("\(packet.updatedBy) mengajak Nonton Bareng", en: "\(packet.updatedBy) invited you to Watch"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(packet.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                Haptics.tap()
                cinema.acceptWatchPartyInviteBanner()
            } label: {
                Text(AppStrings.t("Gabung", en: "Join"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accentInk)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(theme.accent, in: Capsule())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.95))

            Button {
                Haptics.tap()
                cinema.dismissWatchPartyInviteBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.mutedInk)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func discoverChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: {
            Text(title)
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                .padding(.horizontal, 11).frame(height: 30)
                .background(active ? theme.accent : theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 7. Dedicated Netflix Search Flow

    private var searchTopBar: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                isSearchFocused = false
                KeyboardManager.shared.forceDismiss()
                withAnimation(.easeOut(duration: 0.20)) {
                    isSearchMode = false
                    searchQuery = ""
                    tmdbResults = []
                    animeSearchResults = []
                    searchError = nil
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 32, height: 36)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(theme.mutedInk)
                TextField(AppStrings.t("Cari film, serial, anime", en: "Search films, series, anime"), text: $searchQuery)
                    .font(.system(size: 14))
                    .foregroundStyle(theme.ink)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isSearchFocused)
                    .onSubmit { triggerSearch(immediate: true) }
                if hasQueryText {
                    Button {
                        searchQuery = ""; tmdbResults = []; animeSearchResults = []; searchError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(theme.mutedInk)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
            .keyboardProtectedZone("movies-search")
        }
    }

    @ViewBuilder
    private var searchExperienceBody: some View {
        if !hasQueryText {
            preQueryRecommendedRows
        } else {
            liveSearchResultsSection
        }
    }

    private var preQueryRecommendedRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AppStrings.t("Rekomendasi Film & Serial", en: "Recommended Series & Films"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.ink)

            if !recommendations.isEmpty {
                LazyVStack(spacing: 4) {
                    ForEach(recommendations.prefix(12)) { rec in
                        CinemaHorizontalQuickRow(
                            title: rec.title,
                            subtitle: [rec.mediaType.label, rec.year.map { "\($0)" }, rec.rating.flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil }].compactMap { $0 }.joined(separator: " · "),
                            imageURL: CinemaHistoryHelpers.resolveImageURL(rec.backdropURL ?? rec.posterURL, tmdbSize: "w500"),
                            fallbackIcon: rec.mediaType == .tv ? "tv" : "film",
                            onTapRow: { selectedDetailTarget = rec.asDetailTarget },
                            onPlay: { cinema.playSolo(rec.asPlaybackItem) },
                            onWatchTogether: { cinema.startWatchTogether(rec.asPlaybackItem, sendChatInvite: true) }
                        )
                    }
                }
            } else if !store.movies.isEmpty {
                LazyVStack(spacing: 4) {
                    ForEach(store.movies.prefix(10)) { m in
                        CinemaHorizontalQuickRow(
                            title: m.title,
                            subtitle: [m.year.map { "\($0)" }, statusLabel(m.status)].compactMap { $0 }.joined(separator: " · "),
                            imageURL: CinemaHistoryHelpers.resolveImageURL(m.backdropUrl ?? m.posterUrl, tmdbSize: "w500"),
                            fallbackIcon: "film",
                            onTapRow: { selectedDetailTarget = movieToDetailTarget(m) },
                            onPlay: {
                                if let id = m.tmdbId, id > 0 {
                                    cinema.playSolo(CinemaPlaybackItem(mediaType: .movie, tmdbId: id, title: m.title, posterPath: m.posterUrl, backdropPath: m.backdropUrl, overview: m.overview))
                                } else {
                                    selectedDetailTarget = movieToDetailTarget(m)
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    private var liveSearchResultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CinemaSearchKind.allCases) { kind in
                        let sel = searchKind == kind
                        Button { Haptics.selection(); withAnimation(.easeOut(duration: 0.18)) { searchKind = kind } } label: {
                            Text(kind.label)
                                .font(.system(size: 13, weight: sel ? .semibold : .medium))
                                .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 12).frame(height: 30)
                                .background(sel ? theme.accent : theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(sel ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.6))
                        }.buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Text(searchKind == .anime ? AppStrings.t("Hasil Anime", en: "Anime Results") : AppStrings.t("Hasil Pencarian", en: "Top Results"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                if isSearchingRemote { ProgressView().controlSize(.small).tint(theme.mutedInk) }
            }

            if let err = searchError {
                Text(err).font(.system(size: 13)).foregroundStyle(SemanticPalette.destructive).padding(.vertical, 8)
            } else if searchKind == .anime {
                if animeSearchResults.isEmpty && !isSearchingRemote {
                    Text(AppStrings.t("Anime tidak ditemukan untuk \"\(searchQuery)\"", en: "No anime found for \"\(searchQuery)\""))
                        .font(.system(size: 13)).foregroundStyle(theme.mutedInk).padding(.vertical, 12)
                } else {
                    LazyVGrid(columns: posterGridColumns, spacing: 8) {
                        ForEach(animeSearchResults.prefix(18)) { item in
                            CinemaPosterGridTile(
                                title: item.displayTitle,
                                posterURL: item.posterUrl.flatMap(URL.init(string:)),
                                fallbackIcon: "tv",
                                rating: item.score,
                                badge: "SUB",
                                showCaptionBelow: true,
                                onTap: { KeyboardManager.shared.forceDismiss(); selectedDetailTarget = CinemaDetailTarget.fromAnime(item) }
                            )
                            .contextMenu {
                                Button { cinema.playSolo(animePlaybackItem(item, audio: .sub), preferredProvider: .vidlink) } label: { Label("Putar SUB", systemImage: "play.fill") }
                                Button { cinema.playSolo(animePlaybackItem(item, audio: .dub), preferredProvider: .vidlink) } label: { Label("Putar DUB", systemImage: "play") }
                                Button { cinema.startWatchTogether(animePlaybackItem(item, audio: .sub), preferredProvider: .vidlink, sendChatInvite: true) } label: { Label(AppStrings.t("Nonton Bareng", en: "Watch Together"), systemImage: "person.2") }
                                Button { saveAnimeItem(item) } label: { Label(AppStrings.t("Simpan ke Daftar Saya", en: "Add to My List"), systemImage: "plus") }
                            }
                        }
                    }
                }
            } else if searchKind == .person {
                LazyVStack(spacing: 8) {
                    ForEach(tmdbResults.prefix(15)) { item in
                        actorSearchRow(item)
                    }
                }
            } else if tmdbResults.isEmpty && !isSearchingRemote {
                Text(AppStrings.t("Tidak ditemukan hasil untuk \"\(searchQuery)\"", en: "No results for \"\(searchQuery)\""))
                    .font(.system(size: 13)).foregroundStyle(theme.mutedInk).padding(.vertical, 12)
            } else {
                LazyVGrid(columns: posterGridColumns, spacing: 8) {
                    ForEach(tmdbResults.prefix(18)) { item in
                        let mediaType: CinemaMediaType = searchKind == .tv ? .tv : .movie
                        let pb = CinemaPlaybackItem(mediaType: mediaType, tmdbId: item.id, title: item.displayTitle, posterPath: item.posterPath ?? item.imageURL, backdropPath: item.backdropPath, overview: item.overview)
                        CinemaPosterGridTile(
                            title: item.displayTitle,
                            posterURL: URL(string: item.imageURL),
                            fallbackIcon: mediaType == .tv ? "tv" : "film",
                            rating: item.voteAverage,
                            badge: nil,
                            showCaptionBelow: true,
                            onTap: { KeyboardManager.shared.forceDismiss(); selectedDetailTarget = CinemaDetailTarget.fromTmdb(item, mediaType: mediaType) }
                        )
                        .contextMenu {
                            Button { cinema.playSolo(pb) } label: { Label(AppStrings.t("Putar", en: "Play"), systemImage: "play.fill") }
                            Button { cinema.startWatchTogether(pb, sendChatInvite: true) } label: { Label(AppStrings.t("Nonton Bareng", en: "Watch Together"), systemImage: "person.2") }
                            if mediaType == .movie {
                                Button { addTmdbMovie(item, status: "watchlist") } label: { Label(AppStrings.t("Simpan ke Daftar Saya", en: "Add to My List"), systemImage: "plus") }
                            } else {
                                Button { addTmdbSeries(item) } label: { Label(AppStrings.t("Simpan Serial", en: "Save Series"), systemImage: "plus") }
                            }
                        }
                    }
                }
            }
        }
    }

    private func actorSearchRow(_ item: TmdbSearchItem) -> some View {
        let alreadySaved = store.actors.contains { $0.tmdbId == item.id }
        return HStack(spacing: 12) {
            CachedRemoteImage(url: URL(string: item.imageURL), maxPixelSize: 160) { $0.resizable().scaledToFill() } placeholder: {
                theme.surface2.overlay(Image(systemName: "person").foregroundStyle(theme.mutedInk))
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.ink).lineLimit(1)
                if let dept = item.knownForDepartment { Text(dept).font(.system(size: 12)).foregroundStyle(theme.mutedInk) }
            }
            Spacer()
            if alreadySaved {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .medium)).foregroundStyle(SemanticPalette.success)
            } else {
                Button { addTmdbActor(item) } label: {
                    Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.accentInk)
                        .frame(width: 30, height: 30).background(theme.accent, in: Circle())
                }.buttonStyle(CinemaQuietPressStyle(scale: 0.92))
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - 8. Film Catalog / Unified Watchlist Section

    private var filmsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip("all", label: AppStrings.t("Semua", en: "All"), count: store.movies.count)
                    filterChip("watchlist", label: AppStrings.t("Daftar Saya", en: "My List"), count: watchlistMovies.count)
                    filterChip("together", label: AppStrings.t("Berdua", en: "Together"), count: store.movies.filter { $0.status == "together" }.count)
                    filterChip("savero", label: "Savero", count: store.movies.filter { $0.status == "savero" }.count)
                    filterChip("soffie", label: "Soffie", count: store.movies.filter { $0.status == "soffie" }.count)
                }
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppStrings.t("Urutkan", en: "Sort By"))
                        .font(.system(size: 11)).foregroundStyle(theme.mutedInk)
                    Menu {
                        ForEach(CinemaListSort.allCases) { opt in
                            Button { Haptics.selection(); listSort = opt } label: {
                                if listSort == opt { Label(opt.label, systemImage: "checkmark") } else { Text(opt.label) }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(listSort.label).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink)
                            Image(systemName: "chevron.down").font(.system(size: 10.5, weight: .medium)).foregroundStyle(theme.ink)
                        }
                    }
                }
                Spacer()
                Button {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.18)) { usePosterGridForCatalog.toggle() }
                } label: {
                    Image(systemName: usePosterGridForCatalog ? "list.bullet" : "square.grid.3x3")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppStrings.t("Ubah tampilan", en: "Switch layout"))
            }

            if filteredMovies.isEmpty {
                Text(AppStrings.t("Belum ada film — ketuk ikon cari di kanan atas untuk menambah", en: "No films yet — tap search above to add"))
                    .font(.system(size: 13)).foregroundStyle(theme.secondaryInk).padding(.vertical, 12)
            } else if usePosterGridForCatalog {
                LazyVGrid(columns: posterGridColumns, spacing: 8) {
                    ForEach(filteredMovies) { movie in
                        CinemaPosterGridTile(
                            title: movie.title,
                            posterURL: CinemaHistoryHelpers.resolveImageURL(movie.posterUrl, tmdbSize: "w342"),
                            fallbackIcon: "film",
                            rating: movie.tmdbRating,
                            badge: nil,
                            showCaptionBelow: true,
                            onTap: { selectedDetailTarget = movieToDetailTarget(movie) }
                        )
                    }
                }
            } else {
                LazyVStack(spacing: 4) {
                    ForEach(filteredMovies) { movie in
                        let ratingParts = [
                            movie.year.map { "\($0)" },
                            movie.ratingSavero.flatMap { $0 > 0 ? "V \($0)" : nil },
                            movie.ratingSoffie.flatMap { $0 > 0 ? "S \($0)" : nil },
                            (movie.ratingSavero ?? 0) == 0 && (movie.ratingSoffie ?? 0) == 0 ? statusLabel(movie.status) : nil
                        ].compactMap { $0 }.joined(separator: " · ")

                        CinemaHorizontalQuickRow(
                            title: movie.title,
                            subtitle: ratingParts,
                            imageURL: CinemaHistoryHelpers.resolveImageURL(movie.backdropUrl ?? movie.posterUrl, tmdbSize: "w500"),
                            fallbackIcon: "film",
                            onTapRow: { selectedDetailTarget = movieToDetailTarget(movie) },
                            onPlay: {
                                if let id = movie.tmdbId, id > 0 {
                                    cinema.playSolo(CinemaPlaybackItem(mediaType: .movie, tmdbId: id, title: movie.title, posterPath: movie.posterUrl, backdropPath: movie.backdropUrl, overview: movie.overview))
                                } else {
                                    selectedDetailTarget = movieToDetailTarget(movie)
                                }
                            },
                            onWatchTogether: (movie.tmdbId ?? 0) > 0 ? {
                                cinema.startWatchTogether(CinemaPlaybackItem(mediaType: .movie, tmdbId: movie.tmdbId, title: movie.title, posterPath: movie.posterUrl, backdropPath: movie.backdropUrl, overview: movie.overview), sendChatInvite: true)
                            } : nil
                        )
                    }
                }
            }
        }
    }

    private func gachaPickCard(_ pick: MovieItem) -> some View {
        HStack(spacing: 12) {
            posterThumbnail(urlString: pick.posterUrl, width: 48, height: 72, radius: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(isGachaSpinning ? AppStrings.t("Mengacak", en: "Picking") : AppStrings.t("Pilihan malam ini", en: "Tonight's pick"))
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.accent)
                Text(pick.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                HStack(spacing: 12) {
                    if let tmdbId = pick.tmdbId, tmdbId > 0 {
                        Button(AppStrings.t("Putar", en: "Play")) {
                            cinema.playSolo(CinemaPlaybackItem(mediaType: .movie, tmdbId: tmdbId, title: pick.title, posterPath: pick.posterUrl, backdropPath: pick.backdropUrl, overview: pick.overview))
                        }.font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                    Button(AppStrings.t("Detail", en: "Details")) { selectedDetailTarget = movieToDetailTarget(pick) }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.secondaryInk)
                    Button(AppStrings.t("Jadwalkan", en: "Schedule")) {
                        selectedPlanMovieId = pick.id; withAnimation(.easeOut(duration: 0.20)) { activeCategory = nil; subTab = .jadwal }
                    }.font(.system(size: 12, weight: .medium)).foregroundStyle(theme.secondaryInk)
                }
            }
            Spacer()
            Button { gachaMovie = nil } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.mutedInk).frame(width: 28, height: 28)
            }.buttonStyle(.plain)
        }
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
    }

    private func filterChip(_ id: String, label: String, count: Int) -> some View {
        let active = statusFilter == id
        return Button {
            Haptics.selection()
            withAnimation(.easeOut(duration: 0.18)) { statusFilter = id }
        } label: {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 12.5, weight: active ? .semibold : .medium))
                Text("\(count)").font(.system(size: 11).monospacedDigit()).opacity(0.72)
            }
            .foregroundStyle(active ? theme.accentInk : theme.ink)
            .padding(.horizontal, 12).frame(height: 30)
            .background(active ? theme.accent : theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.6))
        }.buttonStyle(.plain)
    }

    // MARK: - 9. Serial Catalog

    private var seriesSection: some View {
        VStack(spacing: 12) {
            if store.tvSeries.isEmpty {
                Text(AppStrings.t("Belum ada serial — ketuk ikon cari di atas untuk menambahkan", en: "No series yet — tap search above to add one"))
                    .font(.system(size: 13)).foregroundStyle(theme.secondaryInk).padding(.vertical, 12)
            } else {
                ForEach(store.tvSeries) { series in
                    let total = max(1, series.totalEpisodes ?? 12)
                    let watchedCount = max(series.watchedEpisodes ?? 0, Set(series.watchedEpisodeKeys ?? []).count)
                    let isExpanded = expandedSeriesId == series.id

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Button {
                                Haptics.tap()
                                selectedDetailTarget = seriesToDetailTarget(series)
                            } label: {
                                posterThumbnail(urlString: series.posterUrl, width: 56, height: 84, radius: 6)
                            }.buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 6) {
                                Button {
                                    Haptics.tap()
                                    selectedDetailTarget = seriesToDetailTarget(series)
                                } label: {
                                    Text(series.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                                }.buttonStyle(.plain)

                                Text(AppStrings.t("\(watchedCount) dari \(total) episode · \(series.totalSeasons ?? 1) season", en: "\(watchedCount) of \(total) episodes · \(series.totalSeasons ?? 1) seasons"))
                                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(theme.mutedInk)
                                CinemaFlushProgressBar(fraction: min(1.0, Double(watchedCount) / Double(total)), tint: theme.accent, height: 3, trackColor: theme.surface2)
                                    .clipShape(Capsule())

                                HStack(spacing: 8) {
                                    if let tmdbId = series.tmdbId, tmdbId > 0 {
                                        Button { Haptics.tap(); playSeries(series, watchTogether: false) } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "play.fill").font(.system(size: 11))
                                                Text(AppStrings.t("Putar", en: "Play")).font(.system(size: 12, weight: .semibold))
                                            }
                                            .foregroundStyle(theme.accentInk).padding(.horizontal, 12).frame(height: 30)
                                            .background(theme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }.buttonStyle(CinemaQuietPressStyle(scale: 0.95))

                                        Button { Haptics.tap(); playSeries(series, watchTogether: true) } label: {
                                            Image(systemName: "person.2").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.ink)
                                                .frame(width: 30, height: 30).background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }.buttonStyle(CinemaQuietPressStyle(scale: 0.94))
                                    }
                                    Spacer()
                                    Button {
                                        Haptics.tap()
                                        withAnimation(.easeOut(duration: 0.20)) { expandedSeriesId = isExpanded ? nil : series.id }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(isExpanded ? AppStrings.t("Tutup", en: "Hide") : AppStrings.t("Episode", en: "Episodes"))
                                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .medium))
                                        }.font(.system(size: 12, weight: .medium)).foregroundStyle(theme.secondaryInk)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }

                        if isExpanded {
                            Rectangle().fill(theme.separator.opacity(0.45)).frame(height: 0.5)
                            SeriesRealSeasonsDrawer(series: series).environment(store)
                        }
                    }
                    .padding(12)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                }
            }
        }
    }

    // MARK: - 10. 100% Live Anime Discovery (Jikan v4 + AniList GraphQL — Zero Hardcode)

    private var animeDiscoverySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !store.savedAnime.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(AppStrings.t("Anime Tersimpan", en: "Saved Anime"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.ink)
                        Spacer()
                        Text("\(store.savedAnime.count)").font(.system(size: 12).monospacedDigit()).foregroundStyle(theme.mutedInk)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 8) {
                            ForEach(store.savedAnime) { saved in
                                CinemaPosterGridTile(
                                    title: saved.title,
                                    posterURL: CinemaHistoryHelpers.resolveImageURL(saved.posterUrl, tmdbSize: "w342"),
                                    fallbackIcon: "tv",
                                    rating: saved.score,
                                    badge: saved.totalEpisodes.flatMap { $0 > 0 ? "\($0) Ep" : nil },
                                    showCaptionBelow: true,
                                    onTap: { selectedDetailTarget = animeToDetailTarget(saved) }
                                )
                                .frame(width: 106)
                            }
                        }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AnimeCatalogFeed.allCases) { feed in
                        let active = selectedAnimeFeed == feed
                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) { selectedAnimeFeed = feed }
                            scheduleAnimeFeedLoad(feed)
                        } label: {
                            Text(feed.label)
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? theme.accentInk : theme.ink)
                                .padding(.horizontal, 12).frame(height: 30)
                                .background(active ? theme.accent : theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(active ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.6))
                        }.buttonStyle(.plain)
                    }
                }
            }

            if isLoadingAnimeFeed && animeFeedItems.isEmpty {
                LazyVGrid(columns: posterGridColumns, spacing: 8) {
                    ForEach(0..<9, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.surface2).aspectRatio(2.0 / 3.0, contentMode: .fit)
                    }
                }
            } else if animeFeedItems.isEmpty {
                VStack(spacing: 8) {
                    Text(AppStrings.t("Katalog anime belum termuat", en: "Anime catalog unavailable"))
                        .font(.system(size: 13)).foregroundStyle(theme.mutedInk)
                    Button(AppStrings.t("Muat ulang", en: "Retry")) {
                        Haptics.tap()
                        scheduleAnimeFeedLoad(selectedAnimeFeed)
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.accent)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 20)
            } else {
                LazyVGrid(columns: posterGridColumns, spacing: 8) {
                    ForEach(animeFeedItems.prefix(18)) { item in
                        CinemaPosterGridTile(
                            title: item.displayTitle,
                            posterURL: item.posterUrl.flatMap(URL.init(string:)),
                            fallbackIcon: "tv",
                            rating: item.score,
                            badge: "SUB",
                            showCaptionBelow: true,
                            onTap: { selectedDetailTarget = CinemaDetailTarget.fromAnime(item) }
                        )
                        .contextMenu {
                            Button { cinema.playSolo(animePlaybackItem(item, audio: .sub), preferredProvider: .vidlink) } label: { Label("Putar SUB", systemImage: "play.fill") }
                            Button { cinema.playSolo(animePlaybackItem(item, audio: .dub), preferredProvider: .vidlink) } label: { Label("Putar DUB", systemImage: "play") }
                            Button { cinema.startWatchTogether(animePlaybackItem(item, audio: .sub), preferredProvider: .vidlink, sendChatInvite: true) } label: { Label(AppStrings.t("Nonton Bareng", en: "Watch Together"), systemImage: "person.2") }
                            Button { saveAnimeItem(item) } label: { Label(AppStrings.t("Simpan ke Daftar Saya", en: "Add to My List"), systemImage: "plus") }
                        }
                    }
                }
            }
        }
        .task { if animeFeedItems.isEmpty { await loadAnimeFeed(selectedAnimeFeed) } }
    }

    // MARK: - 11. Movie Night Planner

    private var movieNightPlannerSection: some View {
        VStack(spacing: 16) {
            if let plan = store.movieNightPlan, plan.status != "cancelled" {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        posterThumbnail(urlString: plan.posterUrl ?? "", width: 52, height: 76, radius: 6)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(AppStrings.t("Terjadwal", en: "Scheduled")).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.accent)
                            Text(plan.movieTitle).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                            if let snacks = plan.snacks, !snacks.isEmpty { Text(snacks).font(.system(size: 12.5)).foregroundStyle(theme.secondaryInk) }
                        }
                    }
                    HStack(spacing: 8) {
                        if let matched = store.movies.first(where: { $0.id == plan.movieId || $0.title == plan.movieTitle }), let tmdbId = matched.tmdbId, tmdbId > 0 {
                            Button {
                                Haptics.tap()
                                cinema.startWatchTogether(CinemaPlaybackItem(mediaType: .movie, tmdbId: tmdbId, title: matched.title, posterPath: matched.posterUrl, backdropPath: matched.backdropUrl, overview: matched.overview), sendChatInvite: true)
                            } label: {
                                HStack(spacing: 6) { Image(systemName: "person.2").font(.system(size: 12.5)); Text(AppStrings.t("Mulai Bareng", en: "Start Together")) }
                                    .font(.system(size: 13.5, weight: .medium)).frame(maxWidth: .infinity)
                            }.liquidSecondaryButton()
                        }
                        Button { Task { await store.completeMovieNight() } } label: {
                            Text(AppStrings.t("Tandai selesai", en: "Mark watched")).font(.system(size: 13.5, weight: .medium)).frame(maxWidth: .infinity)
                        }.liquidPrimaryButton()
                    }
                }.padding(16).appleContentCard(cornerRadius: 12)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text(AppStrings.t("Jadwalkan nonton", en: "Schedule movie night")).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                let choices = watchlistMovies.isEmpty ? store.movies : watchlistMovies
                if choices.isEmpty {
                    Text(AppStrings.t("Tambahkan film terlebih dahulu", en: "Search and add a movie first")).font(.system(size: 13)).foregroundStyle(theme.mutedInk)
                } else {
                    Picker(AppStrings.t("Film", en: "Movie"), selection: $selectedPlanMovieId) {
                        ForEach(choices) { m in Text(m.title).tag(m.id) }
                    }
                    .pickerStyle(.menu).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onAppear { if selectedPlanMovieId.isEmpty, let first = choices.first { selectedPlanMovieId = first.id } }

                    DatePicker(AppStrings.t("Waktu", en: "Time"), selection: $planDate).font(.system(size: 14))

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 8)], spacing: 8) {
                        ForEach(snackPresets, id: \.self) { snack in
                            let on = selectedSnacks.contains(snack)
                            Button {
                                Haptics.selection()
                                if on { selectedSnacks.remove(snack) } else { selectedSnacks.insert(snack) }
                            } label: {
                                Text(snack).font(.system(size: 12, weight: .medium)).foregroundStyle(on ? theme.accentInk : theme.ink)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(on ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }

                    TextField(AppStrings.t("Camilan lain", en: "Other snacks"), text: $customSnack)
                        .font(.system(size: 14)).padding(12)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Button {
                        guard let chosen = choices.first(where: { $0.id == selectedPlanMovieId }) ?? choices.first else { return }
                        var list = Array(selectedSnacks).sorted()
                        let extra = customSnack.trimmingCharacters(in: .whitespaces)
                        if !extra.isEmpty { list.append(extra) }
                        Task { await store.scheduleMovieNight(movie: chosen, date: planDate, snacks: list.joined(separator: ", ")) }
                    } label: {
                        Text(AppStrings.t("Simpan jadwal", en: "Save schedule")).font(.system(size: 14.5, weight: .medium)).frame(maxWidth: .infinity)
                    }.liquidPrimaryButton()
                }
            }.padding(16).appleContentCard(cornerRadius: 12)
        }
    }

    // MARK: - Data Loaders, Mappers & Helpers

    private func movieToDetailTarget(_ m: MovieItem) -> CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: .movie,
            tmdbId: (m.tmdbId ?? 0) > 0 ? m.tmdbId : nil,
            title: m.title,
            posterURL: m.posterUrl.isEmpty ? nil : m.posterUrl,
            backdropURL: m.backdropUrl,
            overview: m.overview,
            year: m.year,
            rating: m.tmdbRating
        )
    }

    private func seriesToDetailTarget(_ s: TvSeriesItem) -> CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: .tv,
            tmdbId: (s.tmdbId ?? 0) > 0 ? s.tmdbId : nil,
            title: s.title,
            posterURL: s.posterUrl.isEmpty ? nil : s.posterUrl,
            overview: s.overview,
            rating: s.tmdbRating,
            totalEpisodes: s.totalEpisodes
        )
    }

    private func animeToDetailTarget(_ a: SavedAnimeItem) -> CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: .anime,
            malId: a.malId,
            title: a.title,
            posterURL: a.posterUrl.isEmpty ? nil : a.posterUrl,
            overview: a.overview,
            year: a.year,
            rating: a.score,
            totalEpisodes: a.totalEpisodes
        )
    }

    private func prefetchSavedAndHistoryPosters() {
        var urls: [URL] = []
        for entry in unifiedSavedEntries.prefix(20) {
            if let u = entry.posterURL { urls.append(u) }
        }
        for row in cinema.watchProgressList.prefix(12) {
            if let u = CinemaHistoryHelpers.resolveImageURL(row.posterPath, tmdbSize: "w342") { urls.append(u) }
        }
        if !urls.isEmpty {
            RemoteImageCache.shared.prefetchThumbnails(urls: urls, maxPixelSize: 360, limit: 32)
        }
    }

    private func prefetchRecommendationPosters(_ items: [CinemaRecommendationItem]) {
        let urls = items.prefix(20).compactMap { CinemaHistoryHelpers.resolveImageURL($0.posterURL, tmdbSize: "w342") }
        if !urls.isEmpty {
            RemoteImageCache.shared.prefetchThumbnails(urls: urls, maxPixelSize: 360, limit: 24)
        }
    }

    private func refreshRecommendations() async {
        isLoadingRecommendations = true
        defer { isLoadingRecommendations = false }
        recommendations = await CinemaRecommendationEngine.shared.personalizedForCouple(
            myHistory: cinema.myWatchHistory, partnerHistory: cinema.partnerWatchHistory,
            movies: store.movies, series: store.tvSeries, limit: 14
        )
        prefetchRecommendationPosters(recommendations)
    }

    private func loadTop10() async {
        isLoadingTop10 = true
        defer { isLoadingTop10 = false }
        let fetched = await TmdbService.shared.fetchTop10TrendingToday()
        if !fetched.isEmpty {
            top10Items = fetched
            prefetchRecommendationPosters(fetched)
        }
    }

    private func schedulePlatformLoad(platform: CinemaStreamingPlatform, kind: CinemaMediaType) {
        platformLoadTask?.cancel()
        platformLoadTask = Task { await loadPlatformCatalog(platform: platform, kind: kind) }
    }

    private func loadPlatformCatalog(platform: CinemaStreamingPlatform, kind: CinemaMediaType) async {
        isLoadingPlatform = true
        let fetched = await TmdbService.shared.fetchDiscoverByPlatform(platform, kind: kind)
        guard !Task.isCancelled, selectedPlatform == platform, platformMediaKind == kind else { return }
        platformItems = fetched
        isLoadingPlatform = false
        prefetchRecommendationPosters(fetched)
    }

    private func scheduleAnimeFeedLoad(_ feed: AnimeCatalogFeed) {
        animeFeedTask?.cancel()
        animeFeedTask = Task { await loadAnimeFeed(feed) }
    }

    private func loadAnimeFeed(_ feed: AnimeCatalogFeed) async {
        isLoadingAnimeFeed = true
        let fetched = await AnimeCatalogService.shared.fetchAnimeFeed(feed)
        guard !Task.isCancelled, selectedAnimeFeed == feed else { return }
        animeFeedItems = fetched
        isLoadingAnimeFeed = false
        let urls = fetched.prefix(18).compactMap { $0.posterUrl.flatMap(URL.init(string:)) }
        if !urls.isEmpty {
            RemoteImageCache.shared.prefetchThumbnails(urls: urls, maxPixelSize: 360, limit: 20)
        }
    }

    private func loadCategoryDiscover(_ cat: CinemaBrowseCategory) async {
        isLoadingCategory = true
        categoryItems = []
        let gid = discoverMediaKind == .movie ? cat.id : cat.tvGenreId
        let fetched = await TmdbService.shared.fetchDiscoverFiltered(
            kind: discoverMediaKind,
            genreIds: [gid],
            sortBy: discoverSortBy,
            minRating: discoverMinRating
        )
        if activeCategory?.id == cat.id {
            categoryItems = Array(fetched.prefix(24))
            prefetchRecommendationPosters(categoryItems)
        }
        isLoadingCategory = false
    }

    private func loadMoodDiscover(_ mood: CinemaMoodPreset) async {
        isLoadingCategory = true
        categoryItems = []
        let fetched = await TmdbService.shared.fetchDiscoverFiltered(
            kind: mood.mediaType,
            genreIds: mood.genreIds,
            sortBy: mood.sortBy,
            minRating: mood.minRating
        )
        if activeMood?.id == mood.id {
            categoryItems = Array(fetched.prefix(24))
            prefetchRecommendationPosters(categoryItems)
        }
        isLoadingCategory = false
    }

    private static func mapCandidate(_ c: TmdbRecommendationCandidate) -> CinemaRecommendationItem {
        CinemaRecommendationItem(
            id: "\(c.mediaType.rawValue)-tmdb-\(c.id)",
            mediaType: c.mediaType, tmdbId: c.id, malId: nil, title: c.title,
            posterURL: c.posterPath.map { "https://image.tmdb.org/t/p/w342\($0)" },
            backdropURL: c.backdropPath.map { "https://image.tmdb.org/t/p/w780\($0)" },
            overview: c.overview,
            year: c.releaseDate.flatMap { $0.count >= 4 ? Int($0.prefix(4)) : nil },
            rating: c.voteAverage > 0 ? (c.voteAverage * 10).rounded() / 10 : nil,
            totalEpisodes: nil, reasonTag: nil
        )
    }

    private func triggerSearch(immediate: Bool) {
        searchTask?.cancel()
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { tmdbResults = []; animeSearchResults = []; searchError = nil; isSearchingRemote = false; return }
        let kind = searchKind
        searchTask = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(320)) }
            guard !Task.isCancelled else { return }
            isSearchingRemote = true; searchError = nil
            if kind == .anime {
                let items = await AnimeCatalogService.shared.searchAnime(query: q)
                guard !Task.isCancelled else { return }
                animeSearchResults = items
            } else if let tmdbKind = kind.tmdbKind {
                do {
                    let items = try await TmdbService.shared.search(kind: tmdbKind, query: q)
                    guard !Task.isCancelled else { return }
                    tmdbResults = items
                } catch {
                    guard !Task.isCancelled else { return }
                    searchError = error.localizedDescription
                }
            }
            isSearchingRemote = false
        }
    }

    private func animePlaybackItem(_ item: AnimeSearchItem, audio: AnimeAudioTrack) -> CinemaPlaybackItem {
        CinemaPlaybackItem(mediaType: .anime, malId: item.malId, title: item.displayTitle, posterPath: item.posterUrl, overview: item.synopsis, season: 1, episode: 1, totalEpisodes: item.episodes, animeAudio: audio)
    }

    private func playSeries(_ series: TvSeriesItem, watchTogether: Bool) {
        guard let tmdbId = series.tmdbId, tmdbId > 0 else { return }
        let saved = cinema.myProgress(for: "tmdb:\(tmdbId)", mediaType: .tv)
        let pb = CinemaPlaybackItem(mediaType: .tv, tmdbId: tmdbId, title: series.title, posterPath: series.posterUrl, overview: series.overview, season: saved?.season ?? 1, episode: saved?.episode ?? 1, totalSeasons: series.totalSeasons, totalEpisodes: series.totalEpisodes, startAtSeconds: (saved?.completed == false) ? (saved?.positionSec ?? 0) : 0)
        if watchTogether { cinema.startWatchTogether(pb, sendChatInvite: true) } else { cinema.playSolo(pb) }
    }

    private func addTmdbMovie(_ item: TmdbSearchItem, status: String) {
        addingTmdbIds.insert(item.id)
        Task {
            let full = await TmdbService.shared.fetchMovieItem(from: item, status: status, addedBy: store.activeProfile.rawValue)
            await store.addMovie(full); addingTmdbIds.remove(item.id)
            Haptics.success(); store.showBanner(AppStrings.t("Tersimpan di Daftar Saya", en: "Saved to My List"))
        }
    }

    private func addTmdbSeries(_ item: TmdbSearchItem) {
        addingTmdbIds.insert(item.id)
        Task {
            let full = await TmdbService.shared.fetchTvSeriesItem(from: item)
            await store.addTvSeries(full); addingTmdbIds.remove(item.id)
            Haptics.success(); store.showBanner(AppStrings.t("Serial tersimpan", en: "Series saved"))
        }
    }

    private func saveAnimeItem(_ item: AnimeSearchItem) {
        let saved = SavedAnimeItem(
            id: "anime-mal-\(item.malId)",
            tmdbId: item.malId,
            malId: item.malId,
            title: item.displayTitle,
            posterUrl: item.posterUrl ?? "",
            overview: item.synopsis,
            year: item.year,
            score: item.score,
            totalEpisodes: item.episodes,
            status: "watchlist",
            addedBy: store.activeProfile.rawValue
        )
        Task {
            await store.addSavedAnime(saved)
            Haptics.success()
        }
    }

    private func addTmdbActor(_ item: TmdbSearchItem) {
        addingTmdbIds.insert(item.id)
        Task {
            let full = await TmdbService.shared.fetchActorItem(from: item, likedBy: store.activeProfile.rawValue)
            await store.addActor(full); addingTmdbIds.remove(item.id)
            Haptics.success()
        }
    }

    private func runWatchlistGacha() {
        let pool = watchlistMovies.isEmpty ? store.movies : watchlistMovies
        guard !pool.isEmpty else { return }
        isGachaSpinning = true
        Task {
            for step in 0..<10 {
                gachaMovie = pool[Int.random(in: 0..<pool.count)]
                Haptics.selection(); SoundEngine.shared.playTap()
                try? await Task.sleep(for: .milliseconds(55 + step * 16))
            }
            gachaMovie = pool.randomElement(); isGachaSpinning = false
            Haptics.success(); SoundEngine.shared.playClimaxFanfare()
        }
    }

    private func posterThumbnail(urlString: String, width: CGFloat?, height: CGFloat, radius: CGFloat = 8) -> some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                CachedRemoteImage(url: url, maxPixelSize: 360) { $0.resizable().scaledToFill() } placeholder: { posterFallback }
            } else { posterFallback }
        }
        .frame(maxWidth: width == nil ? .infinity : width, minHeight: height, maxHeight: height)
        .contentShape(Rectangle())
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(theme.separator.opacity(0.45), lineWidth: 0.5))
    }

    private var posterFallback: some View { theme.surface2.overlay(Image(systemName: "film").foregroundStyle(theme.mutedInk)) }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "together": return AppStrings.t("Berdua", en: "Together")
        case "watchlist": return AppStrings.t("Daftar Saya", en: "My List")
        case "savero": return "Savero"; case "soffie": return "Soffie"
        default: return status.capitalized
        }
    }
}

// MARK: - Netflix iOS Category Picker Overlay Sheet

private struct CinemaCategoryOverlaySheet: View {
    let selectedCategory: CinemaBrowseCategory?
    let onSelect: (CinemaBrowseCategory?) -> Void
    @Environment(\.dismiss) private var dismiss
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        ZStack(alignment: .bottom) {
            theme.canvas.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Button { Haptics.selection(); onSelect(nil) } label: {
                        Text(AppStrings.t("Semua Kategori", en: "All Categories"))
                            .font(.system(size: selectedCategory == nil ? 19 : 16, weight: selectedCategory == nil ? .semibold : .regular))
                            .foregroundStyle(selectedCategory == nil ? theme.accent : theme.secondaryInk)
                    }.buttonStyle(.plain)

                    ForEach(CinemaBrowseCategory.all) { cat in
                        let active = selectedCategory?.id == cat.id
                        Button { Haptics.selection(); onSelect(cat) } label: {
                            Text(cat.label)
                                .font(.system(size: active ? 19 : 16, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? theme.ink : theme.secondaryInk)
                        }.buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 36)
                .padding(.bottom, 96)
            }
            .scrollIndicators(.hidden)

            Button { Haptics.tap(); dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.accentInk)
                    .frame(width: 48, height: 48)
                    .background(theme.accent, in: Circle())
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
            .padding(.bottom, 20)
        }
        .applyAppTheme()
    }
}

// MARK: - Real Multi-Season TV Episodes Drawer

private struct SeriesRealSeasonsDrawer: View {
    @Environment(AppStore.self) private var store
    let series: TvSeriesItem

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    @State private var tvExtended: TmdbTvExtended?
    @State private var seasonDetail: TmdbSeasonDetail?
    @State private var selectedSeason: Int = 1
    @State private var isLoading: Bool = false

    private var watchedKeys: Set<String> { Set(series.watchedEpisodeKeys ?? []) }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 10) {
            let seasons = (tvExtended?.seasons ?? []).filter { $0.seasonNumber > 0 }.map(\.seasonNumber)
            let nums = seasons.isEmpty ? Array(1...max(1, series.totalSeasons ?? 1)) : seasons

            Menu {
                ForEach(nums, id: \.self) { num in
                    Button {
                        Haptics.selection(); selectedSeason = num
                        if let tmdbId = series.tmdbId, tmdbId > 0 {
                            Task { isLoading = true; seasonDetail = await TmdbService.shared.fetchTvSeason(tvId: tmdbId, seasonNumber: num); isLoading = false }
                        }
                    } label: {
                        if selectedSeason == num { Label("Season \(num)", systemImage: "checkmark") } else { Text("Season \(num)") }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Season \(selectedSeason)").font(.system(size: 13, weight: .medium).monospacedDigit())
                    Image(systemName: "chevron.down").font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(theme.ink).padding(.horizontal, 12).frame(height: 30)
                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if isLoading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(AppStrings.t("Memuat episode Season \(selectedSeason)", en: "Loading Season \(selectedSeason)")).font(.system(size: 12.5)).foregroundStyle(theme.mutedInk)
                }.padding(.vertical, 6)
            } else if let episodes = seasonDetail?.episodes, !episodes.isEmpty {
                LazyVStack(spacing: 10) {
                    ForEach(episodes) { ep in
                        let key = "S\(ep.seasonNumber)E\(ep.episodeNumber)"
                        CinemaNetflixEpisodeRow(
                            episode: ep,
                            isCurrent: false,
                            isWatched: watchedKeys.contains(key),
                            onPlay: { playEpisode(season: ep.seasonNumber, episode: ep.episodeNumber, watchTogether: false) },
                            onWatchTogether: { playEpisode(season: ep.seasonNumber, episode: ep.episodeNumber, watchTogether: true) },
                            onToggleWatched: { Task { await store.toggleSeriesEpisode(series, key: key) } }
                        )
                    }
                }
            } else {
                let fallbackCount = min(max(series.totalEpisodes ?? 12, 1), 30)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(1...fallbackCount, id: \.self) { ep in
                        let key = "S\(selectedSeason)E\(ep)"
                        let done = watchedKeys.contains(key)
                        Button { Task { await store.toggleSeriesEpisode(series, key: key) } } label: {
                            Text(key).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(done ? theme.accentInk : theme.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(done ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .task(id: series.id) {
            guard let tmdbId = series.tmdbId, tmdbId > 0 else { return }
            isLoading = true
            async let extTask = TmdbService.shared.fetchTvExtended(tmdbId: tmdbId)
            async let seasonTask = TmdbService.shared.fetchTvSeason(tvId: tmdbId, seasonNumber: selectedSeason)
            tvExtended = await extTask; seasonDetail = await seasonTask
            isLoading = false
        }
    }

    private func playEpisode(season: Int, episode: Int, watchTogether: Bool) {
        guard let tmdbId = series.tmdbId, tmdbId > 0 else { return }
        let pb = CinemaPlaybackItem(mediaType: .tv, tmdbId: tmdbId, imdbId: tvExtended?.imdbId, title: series.title, posterPath: series.posterUrl, overview: series.overview, season: season, episode: episode, totalSeasons: tvExtended?.numberOfSeasons ?? series.totalSeasons, totalEpisodes: tvExtended?.numberOfEpisodes ?? series.totalEpisodes)
        if watchTogether { cinema.startWatchTogether(pb, sendChatInvite: true) } else { cinema.playSolo(pb) }
    }
}
