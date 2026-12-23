import SwiftUI

// MARK: - Public In-Call Activity Picker Tab Contract

enum InCallPickerTab: String, Identifiable, CaseIterable, Sendable {
    case cinema, music
    var id: String { rawValue }
    var label: String { self == .cinema ? AppStrings.t("Nonton", en: "Watch") : AppStrings.t("Musik", en: "Music") }
    var systemImage: String { self == .cinema ? "film" : "music.note" }
}

private enum InCallCinemaSource: String, Identifiable, CaseIterable, Sendable {
    case tmdb, anime
    var id: String { rawValue }
    var label: String { self == .tmdb ? AppStrings.t("Film & Serial", en: "Movies & TV") : "Anime (MAL)" }
}

private struct InCallCinemaEntry: Identifiable, Sendable {
    let id: String
    let url: URL?
    let backdropURL: URL?
    let title: String
    let subtitle: String
    let badge: String?
    let rating: Double?
    let item: CinemaPlaybackItem
    let detailTarget: CinemaDetailTarget?
}

// MARK: - 1-Tap In-Call Activity Picker Sheet (Unified Chibi History + Movies, TV & Anime Watchlist + Listen Together)

struct InCallActivityPickerSheet: View {
    let initialMode: InCallPickerTab

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: InCallPickerTab
    @State private var cinemaSource: InCallCinemaSource = .tmdb
    @State private var cinemaQuery = ""
    @State private var isSearchingCinema = false
    @State private var tmdbEntries: [InCallCinemaEntry] = []
    @State private var animeHits: [AnimeSearchItem] = []
    @State private var cinemaSearchTask: Task<Void, Never>?

    @State private var musicQuery = ""
    @State private var isSearchingMusic = false
    @State private var musicHits: [MusicTrack] = []
    @State private var musicSearchTask: Task<Void, Never>?
    @State private var selectedDetailTarget: CinemaDetailTarget? = nil

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }
    private var hasCinemaQuery: Bool { !cinemaQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var hasMusicQuery: Bool { !musicQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(initialMode: InCallPickerTab = .cinema) {
        self.initialMode = initialMode
        self._selectedTab = State(initialValue: initialMode)
    }

    private var movieEntries: [InCallCinemaEntry] {
        store.movies.filter { ($0.tmdbId ?? 0) > 0 }
            .sorted { ($0.status == "watchlist" ? 0 : 1) < ($1.status == "watchlist" ? 0 : 1) }
            .prefix(18)
            .compactMap { m in
                guard let id = m.tmdbId, id > 0 else { return nil }
                let pb = CinemaPlaybackItem(mediaType: .movie, tmdbId: id, title: m.title, posterPath: m.posterUrl, backdropPath: m.backdropUrl, overview: m.overview)
                let dt = CinemaDetailTarget(mediaType: .movie, tmdbId: id, title: m.title, posterURL: m.posterUrl, backdropURL: m.backdropUrl, overview: m.overview, year: m.year, rating: m.tmdbRating)
                return InCallCinemaEntry(
                    id: "m-\(m.id)",
                    url: Self.resolveURL(m.posterUrl),
                    backdropURL: Self.resolveURL(m.backdropUrl ?? m.posterUrl),
                    title: m.title,
                    subtitle: m.year.map { "\($0)" } ?? AppStrings.t("Film", en: "Movie"),
                    badge: m.status == "watchlist" ? AppStrings.t("Daftar Saya", en: "My List") : nil,
                    rating: m.tmdbRating,
                    item: pb,
                    detailTarget: dt
                )
            }
    }

    private var seriesEntries: [InCallCinemaEntry] {
        store.tvSeries.filter { ($0.tmdbId ?? 0) > 0 }.prefix(12).compactMap { s in
            guard let id = s.tmdbId, id > 0 else { return nil }
            let sv = cinema.myProgress(for: "tmdb:\(id)", mediaType: .tv)
            let sub = sv.map { "S\($0.season):E\($0.episode)" } ?? AppStrings.t("\(s.totalSeasons ?? 1) season", en: "\(s.totalSeasons ?? 1) seasons")
            let pb = CinemaPlaybackItem(mediaType: .tv, tmdbId: id, title: s.title, posterPath: s.posterUrl, overview: s.overview, season: sv?.season ?? 1, episode: sv?.episode ?? 1, totalSeasons: s.totalSeasons, totalEpisodes: s.totalEpisodes, startAtSeconds: (sv?.completed == false) ? (sv?.positionSec ?? 0) : 0)
            let dt = CinemaDetailTarget(mediaType: .tv, tmdbId: id, title: s.title, posterURL: s.posterUrl, overview: s.overview, rating: s.tmdbRating, totalEpisodes: s.totalEpisodes)
            return InCallCinemaEntry(
                id: "s-\(s.id)",
                url: Self.resolveURL(s.posterUrl),
                backdropURL: Self.resolveURL(s.posterUrl),
                title: s.title,
                subtitle: sub,
                badge: AppStrings.t("Serial", en: "Series"),
                rating: s.tmdbRating,
                item: pb,
                detailTarget: dt
            )
        }
    }

    private var animeEntries: [InCallCinemaEntry] {
        store.savedAnime.prefix(12).map { a in
            let sv = cinema.myProgress(for: "mal:\(a.malId)", mediaType: .anime)
            let sub = sv.map { "Ep \($0.episode)" } ?? (a.totalEpisodes.flatMap { $0 > 0 ? "\($0) Ep" : nil } ?? "Anime")
            let pb = CinemaPlaybackItem(
                mediaType: .anime, malId: a.malId, title: a.title, posterPath: a.posterUrl, overview: a.overview,
                season: 1, episode: sv?.episode ?? 1, totalEpisodes: a.totalEpisodes,
                animeAudio: sv?.animeAudio.flatMap(AnimeAudioTrack.init(rawValue:)) ?? .sub,
                startAtSeconds: (sv?.completed == false) ? (sv?.positionSec ?? 0) : 0
            )
            let dt = CinemaDetailTarget(mediaType: .anime, malId: a.malId, title: a.title, posterURL: a.posterUrl, overview: a.overview, year: a.year, rating: a.score, totalEpisodes: a.totalEpisodes)
            return InCallCinemaEntry(
                id: "a-\(a.id)",
                url: Self.resolveURL(a.posterUrl),
                backdropURL: Self.resolveURL(a.posterUrl),
                title: a.title,
                subtitle: sub,
                badge: "Anime",
                rating: a.score,
                item: pb,
                detailTarget: dt
            )
        }
    }

    private var savedCoupleTracks: [MusicTrack] {
        var seen = Set<String>()
        return store.coupleMusicTracks.compactMap { let t = $0.toMusicTrack(); return seen.insert(t.id).inserted ? t : nil }
    }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            VStack(spacing: 0) {
                LiquidGlassSegmentedControl(items: InCallPickerTab.allCases, selection: $selectedTab, title: { $0.label }, icon: { $0.systemImage })
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if selectedTab == .cinema { cinemaTabContent } else { musicTabContent }
                    }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 28)
                }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            }
            .background { AmbientLiquidBackdrop() }
            .navigationTitle(AppStrings.t("Bareng di Call", en: "Together on Call")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.t("Tutup", en: "Close")) { Haptics.tap(); dismiss() }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .applyAppTheme()
        .task {
            await cinema.loadWatchProgress()
            if store.movies.isEmpty && store.tvSeries.isEmpty && store.savedAnime.isEmpty { await store.loadAgendaDomains(force: false) }
            if store.coupleMusicTracks.isEmpty { await store.refreshSharedMusicExperience() }
        }
        .onChange(of: cinemaQuery) { _, _ in triggerCinemaSearch(immediate: false) }
        .onChange(of: cinemaSource) { _, _ in if hasCinemaQuery { triggerCinemaSearch(immediate: true) } }
        .onChange(of: musicQuery) { _, _ in triggerMusicSearch(immediate: false) }
        .onDisappear { cinemaSearchTask?.cancel(); musicSearchTask?.cancel() }
        .sheet(item: $selectedDetailTarget) { target in
            CinemaTitleDetailModalView(
                target: target,
                onDidStartPlayback: {
                    ActiveCallHUDState.shared.isMinimized = true
                    dismiss()
                }
            )
            .environment(store)
            .applyAppTheme()
        }
    }

    // MARK: - Cinema Tab

    @ViewBuilder
    private var cinemaTabContent: some View {
        HStack(spacing: 8) {
            Image(systemName: "person.2")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(theme.accent)
                .frame(width: 24, height: 24)
            Text(AppStrings.t("Otomatis terbuka dan tersinkron di HP pasangan saat call aktif", en: "Auto-opens and syncs on partner's phone during active call"))
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))

        searchInputField(
            placeholder: cinemaSource == .anime ? AppStrings.t("Cari anime (MAL)", en: "Search anime (MAL)") : AppStrings.t("Cari film atau serial", en: "Search movies or series"),
            text: $cinemaQuery, onSubmit: { triggerCinemaSearch(immediate: true) },
            onClear: { cinemaQuery = ""; tmdbEntries = []; animeHits = []; isSearchingCinema = false }
        )

        HStack(spacing: 8) {
            ForEach(InCallCinemaSource.allCases) { src in
                let active = cinemaSource == src
                Button { Haptics.selection(); withAnimation(.easeOut(duration: 0.20)) { cinemaSource = src } } label: {
                    Text(src.label)
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(active ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
                }.buttonStyle(.plain)
            }
        }

        if hasCinemaQuery { cinemaSearchResults } else { cinemaLibrarySections }
    }

    @ViewBuilder
    private var cinemaSearchResults: some View {
        let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        if isSearchingCinema { statusCard(AppStrings.t("Mencari judul", en: "Searching titles"), loading: true) }
        else if cinemaSource == .tmdb {
            if tmdbEntries.isEmpty { statusCard(AppStrings.t("Judul tidak ditemukan", en: "No titles found")) }
            else {
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(tmdbEntries) { e in
                        CinemaPosterGridTile(
                            title: e.title, posterURL: e.url,
                            fallbackIcon: e.item.mediaType == .tv ? "tv" : "film",
                            rating: e.rating, badge: e.item.mediaType == .tv ? "TV" : nil,
                            showCaptionBelow: true,
                            onTap: { if let t = e.detailTarget { openDetailPeek(t) } else { launchCinema(e.item) } }
                        )
                        .contextMenu {
                            Button { launchCinema(e.item) } label: { Label(AppStrings.t("Nonton Bareng", en: "Watch Together"), systemImage: "play.fill") }
                        }
                    }
                }
            }
        } else if animeHits.isEmpty { statusCard(AppStrings.t("Anime tidak ditemukan", en: "No anime found")) }
        else {
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(animeHits) { anime in
                    CinemaPosterGridTile(
                        title: anime.displayTitle, posterURL: Self.resolveURL(anime.posterUrl),
                        fallbackIcon: "tv", rating: anime.score, badge: "SUB", showCaptionBelow: true,
                        onTap: { openDetailPeek(CinemaDetailTarget.fromAnime(anime)) }
                    )
                    .contextMenu {
                        Button { launchCinema(animeItem(anime, audio: .sub)) } label: { Label("Putar SUB", systemImage: "play.fill") }
                        Button { launchCinema(animeItem(anime, audio: .dub)) } label: { Label("Putar DUB", systemImage: "play") }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var cinemaLibrarySections: some View {
        let unifiedHistory = cinema.unifiedContinueWatching()
        let movies = movieEntries
        let series = seriesEntries
        let anime = animeEntries

        if !unifiedHistory.isEmpty {
            sectionHeader(AppStrings.t("Lanjut Nonton", en: "Continue Watching"), count: unifiedHistory.count)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(unifiedHistory.prefix(14)) { item in
                        let primary = item.primaryRow
                        let secondary = item.hasBothProfiles
                            ? (primary.profile == CoupleProfile.savero.rawValue ? item.soffieRow : item.saveroRow)
                            : nil
                        CinemaPosterHistoryCard(
                            row: primary,
                            secondaryRow: secondary,
                            isPartnerRow: primary.profile != store.activeProfile.rawValue,
                            isLiveNow: item.isPartnerLive,
                            width: 192,
                            onPlay: { launchHistoryRow(primary, forceWatchTogether: true) },
                            onWatchTogether: { launchHistoryRow(primary, forceWatchTogether: true) },
                            onInfo: { openDetailPeek(CinemaHistoryHelpers.detailTarget(from: primary)) }
                        )
                    }
                }
            }
        }

        if !movies.isEmpty { sectionHeader(AppStrings.t("Film di Daftar Saya", en: "Saved Films"), count: movies.count); cinemaEntryList(movies) }
        if !series.isEmpty { sectionHeader(AppStrings.t("Serial Tersimpan", en: "Saved Series"), count: series.count); cinemaEntryList(series) }
        if !anime.isEmpty { sectionHeader(AppStrings.t("Anime Tersimpan", en: "Saved Anime"), count: anime.count); cinemaEntryList(anime) }

        if unifiedHistory.isEmpty && movies.isEmpty && series.isEmpty && anime.isEmpty {
            statusCard(AppStrings.t("Belum ada daftar tontonan — cari film, serial, atau anime di atas", en: "No saved titles yet — search movies, series, or anime above"))
        }
    }

    // MARK: - Music Tab

    @ViewBuilder
    private var musicTabContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(AppStrings.t("Volume Musik Saat Call", en: "In-Call Music Volume"), systemImage: "speaker.wave.2")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text("\(Int((music.callMusicMixVolume * 100).rounded()))%")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.accent)
            }
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.1").font(.system(size: 12, weight: .regular)).foregroundStyle(theme.mutedInk)
                Slider(value: Binding(get: { Double(music.callMusicMixVolume) }, set: { music.setCallMusicMixVolume(Float($0)) }), in: 0.15...1.0).tint(theme.accent)
                Image(systemName: "speaker.wave.3").font(.system(size: 12, weight: .regular)).foregroundStyle(theme.mutedInk)
            }
            Text(AppStrings.t("Otomatis terputar bareng di HP pasangan · jaga suara call tetap jernih", en: "Auto-syncs on partner's phone · keeps call voice clear"))
                .font(.system(size: 11.5))
                .foregroundStyle(theme.mutedInk)
        }
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))

        if let active = music.currentTrack {
            HStack(spacing: 12) {
                mediaThumb(url: active.resolvedArtworkURL, width: 44, height: 44, radius: 8, icon: "music.note")
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Circle().fill(music.isJamActive ? SemanticPalette.callActiveGreen : theme.accent).frame(width: 6, height: 6)
                        Text(music.isJamActive ? AppStrings.t("Diputar Bareng", en: "Listening Together") : AppStrings.t("Sedang Diputar", en: "Now Playing"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(music.isJamActive ? SemanticPalette.callActiveGreen : theme.accent)
                    }
                    Text(active.title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(active.artist).font(.system(size: 12)).foregroundStyle(theme.mutedInk).lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    Button { Haptics.tap(); music.togglePlayPause() } label: {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.accentInk)
                            .frame(width: 32, height: 32)
                            .background(theme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.94))
                    Button { Haptics.tap(); music.nextTrack() } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 32, height: 32)
                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.94))
                }
            }
            .padding(12)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
        }

        searchInputField(
            placeholder: AppStrings.t("Cari lagu atau artis", en: "Search songs or artists"),
            text: $musicQuery, onSubmit: { triggerMusicSearch(immediate: true) },
            onClear: { musicQuery = ""; musicHits = []; isSearchingMusic = false }
        )

        if hasMusicQuery {
            if isSearchingMusic { statusCard(AppStrings.t("Mencari lagu", en: "Searching songs"), loading: true) }
            else if musicHits.isEmpty { statusCard(AppStrings.t("Lagu tidak ditemukan", en: "No songs found")) }
            else { trackListSection(musicHits) }
        } else if !savedCoupleTracks.isEmpty {
            sectionHeader(AppStrings.t("Lagu Tersimpan Berdua", en: "Saved Couple Tracks"), count: savedCoupleTracks.count); trackListSection(Array(savedCoupleTracks.prefix(24)))
        } else if !music.recentlyPlayed.isEmpty {
            sectionHeader(AppStrings.t("Baru Diputar", en: "Recently Played"), count: music.recentlyPlayed.count); trackListSection(Array(music.recentlyPlayed.prefix(16)))
        } else {
            statusCard(AppStrings.t("Cari lagu di atas untuk dengar bareng saat call", en: "Search any song above to listen together during the call"))
        }
    }

    // MARK: - Compact UI Primitives

    private func searchInputField(placeholder: String, text: Binding<String>, onSubmit: @escaping () -> Void, onClear: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .regular)).foregroundStyle(theme.mutedInk)
            TextField(placeholder, text: text).font(.system(size: 14)).foregroundStyle(theme.ink).autocorrectionDisabled().submitLabel(.search).onSubmit(onSubmit)
            if !text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: onClear) { Image(systemName: "xmark.circle.fill").font(.system(size: 14, weight: .regular)).foregroundStyle(theme.mutedInk) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
            Spacer()
            Text("\(count)").font(.system(size: 12, weight: .regular).monospacedDigit()).foregroundStyle(theme.mutedInk)
        }
        .padding(.top, 4)
    }

    private func cinemaEntryList(_ entries: [InCallCinemaEntry]) -> some View {
        LazyVStack(spacing: 4) {
            ForEach(entries) { e in
                CinemaHorizontalQuickRow(
                    title: e.title,
                    subtitle: buildMeta([e.badge, e.subtitle].compactMap { $0 }.joined(separator: " · "), rating: e.rating),
                    imageURL: e.backdropURL ?? e.url,
                    fallbackIcon: e.item.mediaType == .tv || e.item.mediaType == .anime ? "tv" : "film",
                    onTapRow: { if let target = e.detailTarget { openDetailPeek(target) } else { launchCinema(e.item) } },
                    onPlay: { launchCinema(e.item) }
                )
            }
        }
    }

    private func trackListSection(_ tracks: [MusicTrack]) -> some View {
        LazyVStack(spacing: 8) {
            ForEach(tracks) { track in
                let isCurrent = music.currentTrack?.id == track.id
                Button { launchMusic(track) } label: {
                    HStack(spacing: 12) {
                        mediaThumb(url: track.resolvedArtworkURL, width: 44, height: 44, radius: 8, icon: "music.note")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(isCurrent ? theme.accent : theme.ink).lineLimit(1)
                            Text(track.artist).font(.system(size: 12)).foregroundStyle(theme.mutedInk).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if !track.formattedDuration.isEmpty {
                            Text(track.formattedDuration).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(theme.mutedInk)
                        }
                        Image(systemName: isCurrent && music.isPlaying ? "waveform" : "play.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isCurrent ? theme.accentInk : theme.secondaryInk)
                            .frame(width: 32, height: 32)
                            .background(isCurrent ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .padding(12)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.98))
            }
        }
    }

    private func mediaThumb(url: URL?, width: CGFloat, height: CGFloat, radius: CGFloat, icon: String) -> some View {
        CachedRemoteImage(url: url, maxPixelSize: 200) { $0.resizable().scaledToFill() } placeholder: {
            theme.surface2.overlay(Image(systemName: icon).font(.system(size: 13, weight: .regular)).foregroundStyle(theme.mutedInk))
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(theme.separator.opacity(0.5), lineWidth: 0.5))
    }

    private func statusCard(_ msg: String, loading: Bool = false) -> some View {
        HStack(spacing: 8) {
            if loading { ProgressView().controlSize(.small) }
            Text(msg).font(.system(size: 13)).foregroundStyle(theme.mutedInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
    }

    // MARK: - Search & 1-Tap Launch Actions

    private func triggerCinemaSearch(immediate: Bool) {
        cinemaSearchTask?.cancel()
        let q = cinemaQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { tmdbEntries = []; animeHits = []; isSearchingCinema = false; return }
        let source = cinemaSource
        cinemaSearchTask = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(320)) }
            guard !Task.isCancelled else { return }
            isSearchingCinema = true; defer { isSearchingCinema = false }
            if source == .anime {
                let items = await AnimeCatalogService.shared.searchAnime(query: q)
                if !Task.isCancelled { animeHits = items }
            } else {
                async let mTask: [TmdbSearchItem] = (try? await TmdbService.shared.search(kind: .movie, query: q)) ?? []
                async let tTask: [TmdbSearchItem] = (try? await TmdbService.shared.search(kind: .tv, query: q)) ?? []
                let (movies, tvShows) = await (mTask, tTask)
                if !Task.isCancelled { tmdbEntries = Self.interleaveTmdbEntries(movies: movies, tvShows: tvShows) }
            }
        }
    }

    private func triggerMusicSearch(immediate: Bool) {
        musicSearchTask?.cancel()
        let q = musicQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { musicHits = []; isSearchingMusic = false; return }
        musicSearchTask = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(320)) }
            guard !Task.isCancelled else { return }
            isSearchingMusic = true; defer { isSearchingMusic = false }
            let found = (try? await YouTubeMusicEngine.shared.searchSongs(query: q)) ?? []
            if !Task.isCancelled { musicHits = found }
        }
    }

    private func openDetailPeek(_ target: CinemaDetailTarget) { Haptics.tap(); KeyboardManager.shared.forceDismiss(); selectedDetailTarget = target }
    private func launchCinema(_ item: CinemaPlaybackItem) { Haptics.medium(); cinema.playSolo(item); ActiveCallHUDState.shared.isMinimized = true; dismiss() }
    private func launchHistoryRow(_ row: CinemaWatchProgressRow, forceWatchTogether: Bool) {
        Haptics.medium()
        cinema.playFromHistory(row, watchTogether: forceWatchTogether || cinema.isPartnerCallActive, sendChatInvite: false)
        ActiveCallHUDState.shared.isMinimized = true
        dismiss()
    }
    private func launchMusic(_ track: MusicTrack) { Haptics.medium(); music.playTrackWithRadio(track, startSeconds: 0, autoOpenPlayer: false); dismiss() }
    private func animeItem(_ a: AnimeSearchItem, audio: AnimeAudioTrack) -> CinemaPlaybackItem { CinemaPlaybackItem(mediaType: .anime, malId: a.malId, title: a.displayTitle, posterPath: a.posterUrl, overview: a.synopsis, season: 1, episode: 1, totalEpisodes: a.episodes, animeAudio: audio) }
    private func buildMeta(_ base: String, rating: Double?) -> String {
        var parts = base.isEmpty ? [] : [base]
        if let rating, rating > 0 { parts.append(String(format: "★ %.1f", rating)) }
        return parts.joined(separator: " · ")
    }
    private static func resolveURL(_ raw: String?) -> URL? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return (s.hasPrefix("http://") || s.hasPrefix("https://")) ? URL(string: s) : (s.hasPrefix("/") ? URL(string: "https://image.tmdb.org/t/p/w342\(s)") : nil)
    }
    private static func interleaveTmdbEntries(movies: [TmdbSearchItem], tvShows: [TmdbSearchItem]) -> [InCallCinemaEntry] {
        func entry(_ i: TmdbSearchItem, _ type: CinemaMediaType) -> InCallCinemaEntry {
            InCallCinemaEntry(
                id: "\(type.rawValue)-\(i.id)",
                url: resolveURL(i.imageURL),
                backdropURL: resolveURL(i.backdropURL ?? i.imageURL),
                title: i.displayTitle,
                subtitle: i.year.map { "\($0)" } ?? type.label,
                badge: type.label,
                rating: i.voteAverage,
                item: CinemaPlaybackItem(mediaType: type, tmdbId: i.id, title: i.displayTitle, posterPath: i.posterPath ?? i.imageURL, backdropPath: i.backdropPath, overview: i.overview),
                detailTarget: CinemaDetailTarget.fromTmdb(i, mediaType: type)
            )
        }
        var out: [InCallCinemaEntry] = []
        for idx in 0..<max(movies.count, tvShows.count) {
            if idx < movies.count { out.append(entry(movies[idx], .movie)) }
            if idx < tvShows.count { out.append(entry(tvShows[idx], .tv)) }
            if out.count >= 16 { break }
        }
        return out
    }
}
