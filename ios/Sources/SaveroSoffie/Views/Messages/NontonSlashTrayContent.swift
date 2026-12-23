import SwiftUI

// MARK: - /nonton Ephemeral Slash Utility Tray (Unified Chibi History + Unified My List Including Anime + 3-Col Search Grid)

struct NontonSlashTrayContent: View {
    @Environment(AppStore.self) private var store

    let initialQuery: String
    let onDismissTray: () -> Void
    var onSearchFocusChanged: ((Bool) -> Void)? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    private enum SearchSource: String { case tmdb, anime }
    private enum BrowseTab: String { case history, watchlist }

    private struct TmdbHit: Identifiable, Sendable {
        let mediaType: CinemaMediaType
        let item: TmdbSearchItem
        var id: String { "\(mediaType.rawValue)-\(item.id)" }
    }

    private struct WatchlistEntry: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let imageURL: URL?
        let icon: String
        let playback: CinemaPlaybackItem?
        let detailTarget: CinemaDetailTarget
    }

    @State private var query = ""
    @State private var searchSource: SearchSource = .tmdb
    @State private var browseTab: BrowseTab = .history
    @State private var historyProfileFilter: CoupleProfile? = nil
    @State private var tmdbResults: [TmdbHit] = []
    @State private var animeResults: [AnimeSearchItem] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var lastSearchedKey = ""
    @State private var debounceTask: Task<Void, Never>?
    @State private var selectedDetailTarget: CinemaDetailTarget? = nil
    @FocusState private var isSearchFieldFocused: Bool

    private let gridColumns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isPartnerLiveNow: Bool {
        guard let p = cinema.partnerPresence, p.isPlaying else { return false }
        let age = (Date().timeIntervalSince1970 * 1000 - p.updatedAtMs) / 1000.0
        return age >= -5 && age < 600
    }

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 0) {
            searchBarRow
            modeSwitcherStrip
            Rectangle().fill(theme.separator.opacity(0.45)).frame(height: 0.5)
            Group {
                if !trimmedQuery.isEmpty {
                    searchResultsSection
                } else {
                    browseSection
                }
            }
            .animation(.easeOut(duration: 0.20), value: browseTab)
            .animation(.easeOut(duration: 0.20), value: searchSource)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: isSearchFieldFocused) { _, focused in onSearchFocusChanged?(focused) }
        .onChange(of: query) { _, newValue in scheduleDebouncedSearch(for: newValue) }
        .onChange(of: searchSource) { _, newSource in runImmediateSearch(source: newSource) }
        .onDisappear {
            debounceTask?.cancel(); debounceTask = nil
            if isSearchFieldFocused { isSearchFieldFocused = false }
            onSearchFocusChanged?(false)
        }
        .task { await cinema.loadWatchProgress() }
        .task(id: initialQuery) {
            let t = initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { query = t; await executeSearch(for: t, source: searchSource) }
        }
        .sheet(item: $selectedDetailTarget) { target in
            CinemaTitleDetailModalView(
                target: target,
                onDidStartPlayback: { dismissForPlayback() }
            )
            .environment(store)
            .applyAppTheme()
        }
    }

    // MARK: - Search Bar & Filter Pills

    private var searchBarRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13.5, weight: .regular)).foregroundStyle(theme.mutedInk)
            TextField(AppStrings.t("Cari film, serial, anime", en: "Search films, series, anime"), text: $query)
                .font(.system(size: 13.5)).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search).foregroundStyle(theme.ink).focused($isSearchFieldFocused)
                .onSubmit { isSearchFieldFocused = false; runImmediateSearch(source: searchSource) }
            if !query.isEmpty {
                Button { Haptics.selection(); query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14, weight: .regular)).foregroundStyle(theme.mutedInk)
                }.buttonStyle(.plain).accessibilityLabel(AppStrings.t("Hapus pencarian", en: "Clear search"))
            }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var modeSwitcherStrip: some View {
        let allHistory = cinema.unifiedContinueWatching()
        return HStack(spacing: 8) {
            if !trimmedQuery.isEmpty || isSearchFieldFocused {
                modePill(AppStrings.t("Film & Serial", en: "Films & TV"), count: 0, active: searchSource == .tmdb) { switchSource(.tmdb) }
                modePill("Anime", count: 0, active: searchSource == .anime) { switchSource(.anime) }
            } else {
                modePill(AppStrings.t("Lanjut Nonton", en: "Continue"), count: allHistory.count, active: browseTab == .history, liveDot: isPartnerLiveNow) { switchBrowse(.history) }
                modePill(AppStrings.t("Daftar Saya", en: "My List"), count: unifiedWatchlist.count, active: browseTab == .watchlist) { switchBrowse(.watchlist) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private func switchSource(_ next: SearchSource) { withAnimation(.easeOut(duration: 0.20)) { searchSource = next } }
    private func switchBrowse(_ next: BrowseTab) { withAnimation(.easeOut(duration: 0.20)) { browseTab = next } }

    private func modePill(_ title: String, count: Int, active: Bool, liveDot: Bool = false, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: {
            HStack(spacing: 4) {
                if liveDot { Circle().fill(active ? theme.accentInk : SemanticPalette.callActiveGreen).frame(width: 6, height: 6) }
                Text(title).font(.system(size: 12, weight: active ? .semibold : .medium)).lineLimit(1)
                if count > 0 { Text("\(count)").font(.system(size: 11, weight: .regular).monospacedDigit()).opacity(active ? 0.85 : 0.65) }
            }
            .foregroundStyle(active ? theme.accentInk : theme.ink)
            .padding(.horizontal, 12).frame(height: 28)
            .background(active ? theme.accent : theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.6))
        }.buttonStyle(.plain)
    }

    // MARK: - Search Mode (3-Col 2:3 Poster Grid)

    @ViewBuilder
    private var searchResultsSection: some View {
        if isSearching && (searchSource == .tmdb ? tmdbResults.isEmpty : animeResults.isEmpty) {
            VStack(spacing: 8) {
                ProgressView().tint(theme.accent)
                Text(searchSource == .tmdb ? AppStrings.t("Mencari di TMDB", en: "Searching TMDB") : AppStrings.t("Mencari anime", en: "Searching anime"))
                    .font(.system(size: 12)).foregroundStyle(theme.mutedInk)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = searchError {
            emptyState(icon: "wifi.exclamationmark", message: err)
        } else if searchSource == .tmdb {
            if tmdbResults.isEmpty {
                emptyState(icon: "film", message: AppStrings.t("Judul tidak ditemukan", en: "No titles found"))
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 8) {
                        ForEach(tmdbResults) { hit in
                            let pb = CinemaPlaybackItem(mediaType: hit.mediaType, tmdbId: hit.item.id, title: hit.item.displayTitle, posterPath: hit.item.posterPath, backdropPath: hit.item.backdropPath, overview: hit.item.overview)
                            CinemaPosterGridTile(
                                title: hit.item.displayTitle,
                                posterURL: URL(string: hit.item.imageURL),
                                fallbackIcon: hit.mediaType == .tv ? "tv" : "film",
                                rating: hit.item.voteAverage,
                                badge: hit.mediaType == .tv ? "TV" : nil,
                                showCaptionBelow: true,
                                onTap: { openDetail(CinemaDetailTarget.fromTmdb(hit.item, mediaType: hit.mediaType)) }
                            )
                            .contextMenu {
                                Button { launchSolo(pb) } label: { Label(AppStrings.t("Putar", en: "Play"), systemImage: "play.fill") }
                                Button { launchWatchTogether(pb) } label: { Label(AppStrings.t("Nonton Bareng", en: "Watch Together"), systemImage: "person.2") }
                                Button { saveTmdbHit(hit) } label: { Label(AppStrings.t("Simpan ke Daftar Saya", en: "Add to My List"), systemImage: "plus") }
                            }
                        }
                    }
                    .padding(12)
                }
            }
        } else if animeResults.isEmpty {
            emptyState(icon: "tv", message: AppStrings.t("Anime tidak ditemukan", en: "No anime found"))
        } else {
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(animeResults) { anime in
                        let sub = animePlaybackItem(anime, audio: .sub), dub = animePlaybackItem(anime, audio: .dub)
                        CinemaPosterGridTile(
                            title: anime.displayTitle,
                            posterURL: anime.posterUrl.flatMap(URL.init(string:)),
                            fallbackIcon: "tv",
                            rating: anime.score,
                            badge: "SUB",
                            showCaptionBelow: true,
                            onTap: { openDetail(CinemaDetailTarget.fromAnime(anime)) }
                        )
                        .contextMenu {
                            Button { launchSolo(sub) } label: { Label("Putar SUB", systemImage: "play.fill") }
                            Button { launchSolo(dub) } label: { Label("Putar DUB", systemImage: "play") }
                            Button { launchWatchTogether(sub) } label: { Label(AppStrings.t("Nonton Bareng", en: "Watch Together"), systemImage: "person.2") }
                            Button { saveAnime(anime) } label: { Label(AppStrings.t("Simpan ke Daftar Saya", en: "Add to My List"), systemImage: "plus") }
                        }
                    }
                }
                .padding(12)
            }
        }
    }

    // MARK: - Browse Mode (Unified Couple History with Chibi + Unified My List)

    @ViewBuilder
    private var browseSection: some View {
        switch browseTab {
        case .history:
            let allUnified = cinema.unifiedContinueWatching()
            let displayed = cinema.unifiedContinueWatching(filter: historyProfileFilter)
            let hasSavero = allUnified.contains { $0.saveroRow != nil }
            let hasSoffie = allUnified.contains { $0.soffieRow != nil }

            if allUnified.isEmpty {
                emptyState(icon: "play.tv", message: AppStrings.t("Belum ada riwayat tontonan", en: "No watch history yet"))
            } else {
                VStack(spacing: 0) {
                    if hasSavero && hasSoffie {
                        HStack(spacing: 6) {
                            profileChip(label: AppStrings.t("Semua", en: "All"), target: nil)
                            profileChip(label: CoupleProfile.savero.rawValue, target: .savero)
                            profileChip(label: CoupleProfile.soffie.rawValue, target: .soffie)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        Rectangle().fill(theme.separator.opacity(0.4)).frame(height: 0.5)
                    }

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(displayed.enumerated()), id: \.element.id) { idx, item in
                                let row = item.primaryRow
                                let sec = (historyProfileFilter == nil && item.hasBothProfiles)
                                    ? (row.profile == CoupleProfile.savero.rawValue ? item.soffieRow : item.saveroRow)
                                    : nil
                                CinemaHistoryCompactRow(
                                    row: row,
                                    secondaryRow: sec,
                                    isPartnerRow: row.profile != store.activeProfile.rawValue,
                                    isLiveNow: item.isPartnerLive,
                                    onPlay: { dismissForPlayback(); cinema.playFromHistory(row, watchTogether: false, sendChatInvite: false) },
                                    onWatchTogether: { dismissForPlayback(); cinema.playFromHistory(row, watchTogether: true, sendChatInvite: true) },
                                    onInfo: { openDetail(CinemaHistoryHelpers.detailTarget(from: row)) }
                                )
                                if idx < displayed.count - 1 {
                                    Rectangle().fill(theme.separator.opacity(0.4)).frame(height: 0.5).padding(.leading, 12)
                                }
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }

        case .watchlist:
            let entries = unifiedWatchlist
            if entries.isEmpty {
                emptyState(icon: "bookmark", message: AppStrings.t("Belum ada judul di Daftar Saya", en: "No titles in My List yet"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { idx, e in
                            CinemaHorizontalQuickRow(
                                title: e.title,
                                subtitle: e.subtitle,
                                imageURL: e.imageURL,
                                fallbackIcon: e.icon,
                                onTapRow: { openDetail(e.detailTarget) },
                                onPlay: {
                                    if let pb = e.playback { launchSolo(pb) }
                                    else { openDetail(e.detailTarget) }
                                },
                                onWatchTogether: e.playback.map { pb in { launchWatchTogether(pb) } }
                            )
                            .padding(.horizontal, 12)
                            if idx < entries.count - 1 {
                                Rectangle().fill(theme.separator.opacity(0.4)).frame(height: 0.5).padding(.leading, 12)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func profileChip(label: String, target: CoupleProfile?) -> some View {
        let active = historyProfileFilter == target
        return Button {
            Haptics.selection()
            withAnimation(.easeOut(duration: 0.18)) { historyProfileFilter = target }
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                .padding(.horizontal, 8).frame(height: 24)
                .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(active ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
        }.buttonStyle(.plain)
    }

    private func emptyState(icon: String, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 18, weight: .regular)).foregroundStyle(theme.mutedInk)
            Text(message).font(.system(size: 12.5)).foregroundStyle(theme.mutedInk).multilineTextAlignment(.center).padding(.horizontal, 24)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Unified Watchlist (Movies + TV Series + Anime)

    private var unifiedWatchlist: [WatchlistEntry] {
        let movies: [WatchlistEntry] = store.movies
            .sorted { ($0.status == "watchlist" ? 0 : 1) < ($1.status == "watchlist" ? 0 : 1) }
            .map { m in
                let validId = (m.tmdbId ?? 0) > 0 ? m.tmdbId : nil
                let pb = validId.map { id in
                    CinemaPlaybackItem(mediaType: .movie, tmdbId: id, title: m.title, posterPath: m.posterUrl.isEmpty ? nil : m.posterUrl, backdropPath: m.backdropUrl, overview: m.overview)
                }
                let dt = CinemaDetailTarget(mediaType: .movie, tmdbId: validId, title: m.title, posterURL: m.posterUrl.isEmpty ? nil : m.posterUrl, backdropURL: m.backdropUrl, overview: m.overview, year: m.year, rating: m.tmdbRating)
                return WatchlistEntry(
                    id: "m-\(m.id)",
                    title: m.title,
                    subtitle: buildMetaLine(kind: CinemaMediaType.movie.label, year: m.year, rating: m.tmdbRating),
                    imageURL: CinemaHistoryHelpers.resolveImageURL(m.backdropUrl ?? m.posterUrl, tmdbSize: "w342"),
                    icon: "film",
                    playback: pb,
                    detailTarget: dt
                )
            }

        let series: [WatchlistEntry] = store.tvSeries.map { s in
            let validId = (s.tmdbId ?? 0) > 0 ? s.tmdbId : nil
            let saved = validId.flatMap { cinema.myProgress(for: "tmdb:\($0)", mediaType: .tv) }
            let pb = validId.map { id in
                CinemaPlaybackItem(mediaType: .tv, tmdbId: id, title: s.title, posterPath: s.posterUrl.isEmpty ? nil : s.posterUrl, overview: s.overview, season: saved?.season ?? 1, episode: saved?.episode ?? 1, totalSeasons: s.totalSeasons, totalEpisodes: s.totalEpisodes, startAtSeconds: (saved?.completed == false) ? (saved?.positionSec ?? 0) : 0)
            }
            let dt = CinemaDetailTarget(mediaType: .tv, tmdbId: validId, title: s.title, posterURL: s.posterUrl.isEmpty ? nil : s.posterUrl, overview: s.overview, rating: s.tmdbRating, totalEpisodes: s.totalEpisodes)
            let kind = [CinemaMediaType.tv.label, s.totalSeasons.map { "\($0) Season" }].compactMap { $0 }.joined(separator: " · ")
            return WatchlistEntry(
                id: "tv-\(s.id)",
                title: s.title,
                subtitle: buildMetaLine(kind: kind, year: nil, rating: s.tmdbRating),
                imageURL: CinemaHistoryHelpers.resolveImageURL(s.posterUrl, tmdbSize: "w342"),
                icon: "tv",
                playback: pb,
                detailTarget: dt
            )
        }

        let anime: [WatchlistEntry] = store.savedAnime.map { a in
            let saved = cinema.myProgress(for: "mal:\(a.malId)", mediaType: .anime)
            let pb = CinemaPlaybackItem(
                mediaType: .anime, malId: a.malId, title: a.title,
                posterPath: a.posterUrl.isEmpty ? nil : a.posterUrl, overview: a.overview,
                season: 1, episode: saved?.episode ?? 1, totalEpisodes: a.totalEpisodes,
                animeAudio: saved?.animeAudio.flatMap(AnimeAudioTrack.init(rawValue:)) ?? .sub,
                startAtSeconds: (saved?.completed == false) ? (saved?.positionSec ?? 0) : 0
            )
            let dt = CinemaDetailTarget(
                mediaType: .anime, malId: a.malId, title: a.title,
                posterURL: a.posterUrl.isEmpty ? nil : a.posterUrl, overview: a.overview,
                year: a.year, rating: a.score, totalEpisodes: a.totalEpisodes
            )
            let kind = ["Anime", a.totalEpisodes.flatMap { $0 > 0 ? "\($0) Ep" : nil }].compactMap { $0 }.joined(separator: " · ")
            return WatchlistEntry(
                id: "an-\(a.id)",
                title: a.title,
                subtitle: buildMetaLine(kind: kind, year: a.year, rating: a.score),
                imageURL: CinemaHistoryHelpers.resolveImageURL(a.posterUrl, tmdbSize: "w342"),
                icon: "tv",
                playback: pb,
                detailTarget: dt
            )
        }

        return movies + series + anime
    }

    // MARK: - Search, Save & Playback Helpers

    private func animePlaybackItem(_ a: AnimeSearchItem, audio: AnimeAudioTrack) -> CinemaPlaybackItem {
        CinemaPlaybackItem(mediaType: .anime, malId: a.malId, title: a.displayTitle, posterPath: a.posterUrl, overview: a.synopsis, totalEpisodes: a.episodes, animeAudio: audio)
    }

    private func saveTmdbHit(_ hit: TmdbHit) {
        Task {
            if hit.mediaType == .movie {
                let full = await TmdbService.shared.fetchMovieItem(from: hit.item, status: "watchlist", addedBy: store.activeProfile.rawValue)
                await store.addMovie(full)
            } else {
                let full = await TmdbService.shared.fetchTvSeriesItem(from: hit.item)
                await store.addTvSeries(full)
            }
            Haptics.success()
            store.showBanner(AppStrings.t("Tersimpan di Daftar Saya", en: "Saved to My List"))
        }
    }

    private func saveAnime(_ anime: AnimeSearchItem) {
        let item = SavedAnimeItem(
            id: "anime-mal-\(anime.malId)", tmdbId: anime.malId, malId: anime.malId,
            title: anime.displayTitle, posterUrl: anime.posterUrl ?? "", overview: anime.synopsis,
            year: anime.year, score: anime.score, totalEpisodes: anime.episodes,
            status: "watchlist", addedBy: store.activeProfile.rawValue
        )
        Task {
            await store.addSavedAnime(item)
            Haptics.success()
        }
    }

    private func buildMetaLine(kind: String, year: Int?, rating: Double?) -> String {
        var parts = [kind]
        if let year, year > 1900 { parts.append("\(year)") }
        if let rating, rating > 0 { parts.append(String(format: "★ %.1f", rating)) }
        return parts.joined(separator: " · ")
    }

    private func runImmediateSearch(source: SearchSource) {
        guard !trimmedQuery.isEmpty else { return }
        debounceTask?.cancel()
        let current = trimmedQuery
        debounceTask = Task { @MainActor in await executeSearch(for: current, source: source) }
    }

    private func scheduleDebouncedSearch(for raw: String) {
        debounceTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { tmdbResults = []; animeResults = []; searchError = nil; isSearching = false; lastSearchedKey = ""; return }
        let source = searchSource
        guard "\(source.rawValue):\(trimmed)" != lastSearchedKey else { return }
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await executeSearch(for: trimmed, source: source)
        }
    }

    private func executeSearch(for trimmed: String, source: SearchSource) async {
        lastSearchedKey = "\(source.rawValue):\(trimmed)"; isSearching = true; searchError = nil
        defer { isSearching = false }
        switch source {
        case .tmdb:
            async let mFetch = fetchTmdb(kind: .movie, query: trimmed)
            async let tFetch = fetchTmdb(kind: .tv, query: trimmed)
            let (mRes, tRes) = await (mFetch, tFetch)
            guard !Task.isCancelled, trimmedQuery == trimmed, searchSource == .tmdb else { return }
            if case .failure = mRes, case .failure = tRes {
                tmdbResults = []; lastSearchedKey = ""; searchError = AppStrings.t("Pencarian gagal", en: "Search failed"); return
            }
            let movies = (try? mRes.get()) ?? [], tvShows = (try? tRes.get()) ?? []
            var merged: [TmdbHit] = []
            for i in 0..<max(movies.count, tvShows.count) {
                if i < movies.count { merged.append(TmdbHit(mediaType: .movie, item: movies[i])) }
                if merged.count >= 15 { break }
                if i < tvShows.count { merged.append(TmdbHit(mediaType: .tv, item: tvShows[i])) }
                if merged.count >= 15 { break }
            }
            tmdbResults = merged
        case .anime:
            let hits = await AnimeCatalogService.shared.searchAnime(query: trimmed)
            guard !Task.isCancelled, trimmedQuery == trimmed, searchSource == .anime else { return }
            animeResults = Array(hits.prefix(15))
        }
    }

    private func fetchTmdb(kind: TmdbMediaKind, query: String) async -> Result<[TmdbSearchItem], Error> {
        do { return .success(try await TmdbService.shared.search(kind: kind, query: query)) } catch { return .failure(error) }
    }

    private func openDetail(_ target: CinemaDetailTarget) {
        Haptics.tap()
        if isSearchFieldFocused { isSearchFieldFocused = false }
        onSearchFocusChanged?(false)
        KeyboardManager.shared.forceDismiss()
        selectedDetailTarget = target
    }

    private func dismissForPlayback() {
        Haptics.tap()
        debounceTask?.cancel(); debounceTask = nil
        if isSearchFieldFocused { isSearchFieldFocused = false }
        onSearchFocusChanged?(false)
        KeyboardManager.shared.forceDismiss()
        onDismissTray()
    }

    private func launchSolo(_ item: CinemaPlaybackItem) { dismissForPlayback(); cinema.playSolo(item) }
    private func launchWatchTogether(_ item: CinemaPlaybackItem) { dismissForPlayback(); cinema.startWatchTogether(item, sendChatInvite: true) }
}
