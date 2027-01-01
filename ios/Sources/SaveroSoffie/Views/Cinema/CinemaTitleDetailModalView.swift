import SwiftUI
import UIKit

// MARK: - Unified Netflix iOS Native Title Detail Modal (Single Source of Truth for Movie, TV, Anime & Saved Watchlist)

struct CinemaTitleDetailModalView: View {
    let target: CinemaDetailTarget
    var onDidStartPlayback: (() -> Void)? = nil
    var onPlanMovieNight: ((MovieItem) -> Void)? = nil

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private enum DetailTab: String, Identifiable, Hashable {
        case episodes, moreLikeThis, reviews, comments, info
        var id: String { rawValue }
    }

    @State private var activeTarget: CinemaDetailTarget
    @State private var detail: CinemaTitleDetail?
    @State private var isLoadingDetail = true
    @State private var isSavingWatchlist = false
    @State private var isSharingToChat = false
    @State private var didShareToChat = false
    @State private var showCreditsSheet = false
    @State private var showCamConfirmDialog = false
    @State private var pendingCamWatchTogether = false
    @State private var animeAudio: AnimeAudioTrack = .sub
    @State private var selectedTab: DetailTab = .moreLikeThis

    // Inline Autoplay YouTube Trailer state (0% Controls, 0% YouTube Watermark, Poster Fade-In)
    @State private var isTrailerReady = false
    @State private var isTrailerMuted = true
    @State private var isTrailerSuppressed = false

    // Series / Anime episodes state
    @State private var tvExtended: TmdbTvExtended?
    @State private var seasonDetail: TmdbSeasonDetail?
    @State private var selectedSeason = 1
    @State private var isLoadingSeason = false
    @State private var animeVisibleEpisodes = 24

    // Couple Movie Rating/Status editor state (replaces legacy MovieDetailSheet)
    @State private var editStatus = "watchlist"
    @State private var editRatingSavero = 0
    @State private var editRatingSoffie = 0
    @State private var editNotes = ""
    @State private var seededSavedId: String?

    // Related recommendations
    @State private var relatedItems: [CinemaRecommendationItem] = []
    @State private var isLoadingRelated = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }

    init(
        target: CinemaDetailTarget,
        onDidStartPlayback: (() -> Void)? = nil,
        onPlanMovieNight: ((MovieItem) -> Void)? = nil
    ) {
        self.target = target
        self.onDidStartPlayback = onDidStartPlayback
        self.onPlanMovieNight = onPlanMovieNight
        self._activeTarget = State(initialValue: target)
        self._selectedTab = State(initialValue: (target.mediaType == .tv || target.mediaType == .anime) ? .episodes : .moreLikeThis)
    }

    // MARK: - Derived Metadata & Unified Watchlist Lookup

    private var availableTabs: [DetailTab] {
        (activeTarget.mediaType == .tv || activeTarget.mediaType == .anime)
            ? [.episodes, .reviews, .moreLikeThis, .comments, .info]
            : [.reviews, .moreLikeThis, .comments, .info]
    }

    private func tabTitle(_ tab: DetailTab) -> String {
        switch tab {
        case .episodes: return AppStrings.t("Episode", en: "Episodes")
        case .reviews: return AppStrings.t("Ulasan", en: "Reviews")
        case .moreLikeThis: return AppStrings.t("Serupa", en: "More Like This")
        case .comments:
            let count = resolvedExternalId.map { cinema.comments(for: activeTarget.mediaType, externalId: $0).count } ?? 0
            return count > 0 ? AppStrings.t("Komentar (\(count))", en: "Comments (\(count))") : AppStrings.t("Komentar", en: "Comments")
        case .info:
            return savedMovieMatch != nil ? AppStrings.t("Info & Rating", en: "Info & Rating") : AppStrings.t("Info", en: "Info")
        }
    }

    private var savedMovieMatch: MovieItem? {
        guard activeTarget.mediaType == .movie else { return nil }
        if let id = detail?.tmdbId ?? activeTarget.tmdbId, id != 0,
           let byId = store.movies.first(where: { $0.tmdbId == id }) {
            return byId
        }
        return CinemaTitleMatcher.findMatch(title: resolvedTitle, in: store.movies)
    }

    private var savedSeriesMatch: TvSeriesItem? {
        guard activeTarget.mediaType == .tv else { return nil }
        if let id = detail?.tmdbId ?? activeTarget.tmdbId, id > 0,
           let byId = store.tvSeries.first(where: { $0.tmdbId == id }) {
            return byId
        }
        return store.tvSeries.first { $0.title.localizedCaseInsensitiveCompare(resolvedTitle) == .orderedSame }
    }

    private var savedAnimeMatch: SavedAnimeItem? {
        guard activeTarget.mediaType == .anime else { return nil }
        if let mal = detail?.malId ?? activeTarget.malId, mal > 0 {
            return store.savedAnime.first { $0.malId == mal }
        }
        return store.savedAnime.first { $0.title.localizedCaseInsensitiveCompare(resolvedTitle) == .orderedSame }
    }

    private var isSavedInWatchlist: Bool {
        savedMovieMatch != nil || savedSeriesMatch != nil || savedAnimeMatch != nil
    }

    private var canSaveToWatchlist: Bool {
        switch activeTarget.mediaType {
        case .movie, .tv: return ((detail?.tmdbId ?? activeTarget.tmdbId) ?? 0) > 0 || savedMovieMatch != nil || savedSeriesMatch != nil
        case .anime: return ((detail?.malId ?? activeTarget.malId) ?? 0) > 0 || savedAnimeMatch != nil
        }
    }

    private var resolvedTitle: String { detail?.title ?? activeTarget.title }
    private var resolvedTmdbId: Int? { detail?.tmdbId ?? activeTarget.tmdbId ?? savedMovieMatch?.tmdbId }
    private var theatricalEntry: CinemaTheatricalEntry? {
        guard activeTarget.mediaType == .movie else { return nil }
        return cinema.theatricalEntry(forTmdbId: resolvedTmdbId)
    }
    private var resolvedQualityLabel: String? {
        if let tq = theatricalEntry?.qualityLabel, !tq.isEmpty { return tq }
        if let aq = activeTarget.qualityLabel, !aq.isEmpty { return aq }
        return nil
    }
    private var isCamWarningRequired: Bool {
        guard activeTarget.mediaType == .movie else { return false }
        return cinema.isLikelyCam(tmdbId: resolvedTmdbId, qualityHint: resolvedQualityLabel)
    }
    private var resolvedTixURL: URL {
        theatricalEntry?.effectiveTixURL ?? CinemaTheatricalEntry.tixSemarangHomeURL
    }
    private var resolvedYear: Int? { detail?.year ?? activeTarget.year ?? savedMovieMatch?.year ?? savedAnimeMatch?.year }
    private var resolvedGenres: [String] { detail?.genres ?? savedMovieMatch?.genres ?? [] }
    private var resolvedPosterURL: URL? { detail?.posterURL ?? Self.resolveImageURL(activeTarget.posterURL ?? savedMovieMatch?.posterUrl ?? savedAnimeMatch?.posterUrl, tmdbSize: "w500") }
    private var resolvedBackdropURL: URL? { detail?.backdropURL ?? Self.resolveImageURL(activeTarget.backdropURL ?? savedMovieMatch?.backdropUrl, tmdbSize: "w780") ?? resolvedPosterURL }
    private var resolvedRating: Double? { let v = detail?.rating ?? activeTarget.rating ?? savedMovieMatch?.tmdbRating ?? savedAnimeMatch?.score; return (v ?? 0) > 0 ? v : nil }
    private var resolvedOverview: String? { Self.nonEmpty(detail?.overview) ?? Self.nonEmpty(activeTarget.overview) ?? Self.nonEmpty(savedMovieMatch?.overview) ?? Self.nonEmpty(savedAnimeMatch?.overview) }
    private var resolvedTrailerKey: String? { Self.nonEmpty(detail?.trailerKey) }
    private var resolvedDurationText: String? {
        if let d = Self.nonEmpty(detail?.durationText) { return d }
        if let mins = savedMovieMatch?.durationMinutes, mins > 0 { return "\(mins)m" }
        if activeTarget.mediaType == .anime, let ep = activeTarget.totalEpisodes ?? savedAnimeMatch?.totalEpisodes, ep > 0 { return "\(ep) Ep" }
        return nil
    }
    private var resolvedExternalId: String? {
        if activeTarget.mediaType == .anime, let mal = detail?.malId ?? activeTarget.malId ?? savedAnimeMatch?.malId, mal > 0 { return "mal:\(mal)" }
        if let tmdb = detail?.tmdbId ?? activeTarget.tmdbId ?? savedMovieMatch?.tmdbId ?? savedSeriesMatch?.tmdbId, tmdb != 0 { return "tmdb:\(tmdb)" }
        return nil
    }
    private var myHistoryRow: CinemaWatchProgressRow? { resolvedExternalId.flatMap { cinema.myProgress(for: $0, mediaType: activeTarget.mediaType) } }
    private var partnerHistoryRow: CinemaWatchProgressRow? { resolvedExternalId.flatMap { cinema.partnerProgress(for: $0, mediaType: activeTarget.mediaType) } }
    private var hasActiveResume: Bool {
        guard let mine = myHistoryRow, !mine.completed else { return false }
        return mine.positionSec >= 5 || mine.episode > 1 || mine.season > 1
    }

    private var infoRows: [(label: String, value: String)] {
        var rows: [(String, String)] = []
        if let creator = Self.nonEmpty(detail?.directorOrStudio) {
            let label = activeTarget.mediaType == .movie ? AppStrings.t("Sutradara", en: "Director") : (activeTarget.mediaType == .tv ? AppStrings.t("Kreator", en: "Creator") : "Studio")
            rows.append((label, creator))
        }
        if let rel = Self.nonEmpty(detail?.releaseDateText) { rows.append((AppStrings.t("Tanggal Rilis", en: "Release Date"), rel)) }
        else if let year = resolvedYear { rows.append((AppStrings.t("Tahun Rilis", en: "Release Year"), "\(year)")) }
        if let dur = resolvedDurationText { rows.append((AppStrings.t("Durasi", en: "Duration"), dur)) }
        if let status = Self.nonEmpty(detail?.statusText) { rows.append((AppStrings.t("Status", en: "Status"), status)) }
        if activeTarget.mediaType == .tv || activeTarget.mediaType == .anime {
            let parts = [detail?.totalSeasons.flatMap { $0 > 0 ? "\($0) Season" : nil }, (detail?.totalEpisodes ?? activeTarget.totalEpisodes).flatMap { $0 > 0 ? "\($0) Episode" : nil }].compactMap { $0 }
            if !parts.isEmpty { rows.append((AppStrings.t("Episode", en: "Episodes"), parts.joined(separator: " · "))) }
        }
        return rows
    }

    // MARK: - Body

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 0) {
            stickyMediaHeader

            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Color.clear.frame(height: 0).id("detail-top")
                        titleAndMetaHeader
                        stackedPrimaryCTAs
                        if myHistoryRow != nil || partnerHistoryRow != nil { resumeProgressStrip }
                        synopsisAndCreditsBlock
                        threeColumnActionRow

                        CinemaNetflixTopTabBar(
                            tabs: availableTabs,
                            selection: $selectedTab,
                            title: { tabTitle($0) }
                        )

                        tabContentSection(scrollProxy: scrollProxy)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
        .onChange(of: target.id) { _, _ in
            isTrailerReady = false
            isTrailerMuted = true
            isTrailerSuppressed = false
            activeTarget = target
            selectedTab = (target.mediaType == .tv || target.mediaType == .anime) ? .episodes : .moreLikeThis
        }
        .onDisappear {
            isTrailerSuppressed = true
            isTrailerReady = false
        }
        .task(id: activeTarget.id) {
            CinemaWatchStore.shared.prewarmForFastPlayback()
            await loadRichDetailAndRelated()
        }
        .sheet(isPresented: $showCreditsSheet) {
            CinemaCastCreditsSheet(
                title: resolvedTitle,
                mediaType: activeTarget.mediaType,
                creator: Self.nonEmpty(detail?.directorOrStudio),
                genres: resolvedGenres,
                statusText: Self.nonEmpty(detail?.statusText),
                releaseDate: Self.nonEmpty(detail?.releaseDateText) ?? resolvedYear.map { "\($0)" },
                durationText: resolvedDurationText,
                cast: detail?.cast ?? []
            )
            .presentationDetents([.medium, .large])
            .applyAppTheme()
        }
        .confirmationDialog(
            theatricalEntry != nil
                ? AppStrings.t("Sedang Tayang di Bioskop Indonesia", en: "Now Playing in Indonesian Theaters")
                : AppStrings.t("Peringatan Kualitas CAM", en: "Possible CAM Quality"),
            isPresented: $showCamConfirmDialog,
            titleVisibility: .visible
        ) {
            Button(AppStrings.t("Pesan di Bioskop (TIX ID)", en: "Book Tickets (TIX ID)")) {
                Haptics.tap()
                openURL(resolvedTixURL)
            }
            Button(AppStrings.t("Tetap Putar (Kemungkinan CAM)", en: "Play Anyway (Likely CAM)")) {
                Haptics.tap()
                if pendingCamWatchTogether {
                    executeWatchTogetherPlayback()
                } else {
                    executeSoloPlayback()
                }
            }
            Button(AppStrings.t("Batal", en: "Cancel"), role: .cancel) {}
        } message: {
            Text(AppStrings.t(
                "Film ini sedang tayang di bioskop dan belum memiliki rilis digital resmi, sehingga stream berpotensi berkualitas CAM.",
                en: "This movie is currently in theaters with no official digital release yet, so streams are likely CAM quality."
            ))
        }
        .applyAppTheme()
    }

    // MARK: - 1. Sticky 16:9 Header with Netflix-Style Pure Autoplay YouTube Trailer (0% Watermark, 0% Controls)

    private var stickyMediaHeader: some View {
        ZStack {
            if !isTrailerSuppressed, let key = resolvedTrailerKey {
                CinemaInlineTrailerPlayer(
                    youtubeKey: key,
                    isMuted: isTrailerMuted,
                    onPlaybackStateChange: { playing in
                        withAnimation(.easeOut(duration: 0.35)) { isTrailerReady = playing }
                    }
                )
            }

            // Crisp Backdrop Poster stays visible until YouTube video genuinely starts playing (zero blank/error frame!)
            CachedRemoteImage(url: resolvedBackdropURL, maxPixelSize: 780) { $0.resizable().scaledToFill() } placeholder: {
                theme.surface2.overlay(Image(systemName: activeTarget.mediaType == .tv ? "tv" : "film").font(.system(size: 24)).foregroundStyle(theme.mutedInk))
            }
            .opacity(isTrailerReady ? 0 : 1)
            .allowsHitTesting(false)

            // Soft Netflix bottom fade into canvas (keeps Mute & Close always crisp without blocking trailer)
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.26), location: 0.0),
                    .init(color: .clear, location: 0.42),
                    .init(color: theme.canvas.opacity(isTrailerReady ? 0.68 : 0.92), location: 1.0)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)

            // Clean Minimal Header Controls (ONLY Top-Right Close + Bottom-Right Mute/Unmute when trailer is live!)
            VStack {
                HStack {
                    Spacer()
                    Button { Haptics.tap(); isTrailerSuppressed = true; isTrailerReady = false; dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.black.opacity(0.60), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5))
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                    .accessibilityLabel(AppStrings.t("Tutup", en: "Close"))
                }
                .padding(12)

                Spacer()

                if isTrailerReady {
                    HStack {
                        Spacer()
                        Button { Haptics.selection(); isTrailerMuted.toggle() } label: {
                            Image(systemName: isTrailerMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white)
                                .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                                .frame(width: 32, height: 32)
                                .background(Color.black.opacity(0.62), in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
                        }
                        .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                        .accessibilityLabel(isTrailerMuted ? AppStrings.t("Suara nyala", en: "Unmute") : AppStrings.t("Bisukan", en: "Mute"))
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .transition(.opacity)
                }
            }

            if !isTrailerReady, let mine = myHistoryRow, !mine.completed, mine.durationSec > 1 {
                VStack {
                    Spacer()
                    CinemaFlushProgressBar(
                        fraction: min(1.0, max(0.04, mine.positionSec / mine.durationSec)),
                        tint: theme.accent,
                        height: 3.5,
                        trackColor: theme.separator.opacity(0.55)
                    )
                }
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .clipped()
    }

    // MARK: - 2. Title, Real Streaming Platforms & Production Studios

    private var titleAndMetaHeader: some View {
        let rawPlatforms = detail?.streamingPlatforms ?? activeTarget.platforms
        var seenPlatformIds = Set<String>()
        let platforms = rawPlatforms.filter { seenPlatformIds.insert($0.id).inserted }
        let studios = detail?.productionStudios ?? []

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(activeTarget.mediaType.label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.accent)
                if let status = Self.nonEmpty(detail?.statusText) {
                    Text("· \(status)").font(.system(size: 12)).foregroundStyle(theme.mutedInk).lineLimit(1)
                }
                if isLoadingDetail { ProgressView().controlSize(.mini).tint(theme.mutedInk) }
            }

            Text(resolvedTitle)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            let metaParts = [
                resolvedYear.map { "\($0)" },
                resolvedDurationText,
                resolvedRating.map { String(format: "★ %.1f", $0) }
            ].compactMap { $0 }

            if !metaParts.isEmpty {
                Text(metaParts.joined(separator: " · "))
                    .font(.system(size: 12.5).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
            }

            if let tid = resolvedTmdbId, tid > 0 {
                let cKey = CinemaWatchStore.criticKey(mediaType: activeTarget.mediaType, tmdbId: tid)
                CinemaMultiScoreStrip(
                    reviews: cinema.criticReviews(mediaType: activeTarget.mediaType, tmdbId: tid),
                    isLoading: cinema.loadingCriticKeys.contains(cKey)
                )
            }

            if theatricalEntry != nil || resolvedQualityLabel != nil || activeTarget.latestEpisodeBadge != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if theatricalEntry != nil {
                            Label(AppStrings.t("Sedang Tayang Bioskop", en: "In ID Theaters"), systemImage: "ticket.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.36))
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(Color.orange.opacity(0.16), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.orange.opacity(0.45), lineWidth: 0.5))
                        }
                        if let q = resolvedQualityLabel {
                            Text(q)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(isCamWarningRequired ? Color(red: 1.0, green: 0.80, blue: 0.36) : theme.ink)
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .background(
                                    isCamWarningRequired ? Color.orange.opacity(0.14) : theme.surface2,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(isCamWarningRequired ? Color.orange.opacity(0.48) : theme.separator, lineWidth: 0.5)
                                )
                        }
                        if let epBadge = activeTarget.latestEpisodeBadge {
                            Text(epBadge)
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(theme.accent)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(theme.accent.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.top, 2)
                }
            }

            if !platforms.isEmpty || !studios.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(platforms) { platform in
                            CinemaPlatformBadgeChip(platform: platform, compact: true)
                        }
                        ForEach(studios.prefix(3)) { studio in
                            HStack(spacing: 5) {
                                Image(systemName: "building.2")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(theme.mutedInk)
                                Text(studio.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(theme.secondaryInk)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    // MARK: - 3. Stacked Full-Width CTAs

    private var stackedPrimaryCTAs: some View {
        VStack(spacing: 8) {
            if activeTarget.mediaType == .anime {
                HStack(spacing: 8) {
                    Text(AppStrings.t("Trek Audio", en: "Audio Track"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                    Spacer()
                    ForEach(AnimeAudioTrack.allCases) { track in
                        let active = animeAudio == track
                        Button { Haptics.selection(); animeAudio = track } label: {
                            Text(track.label)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                                .padding(.horizontal, 12).frame(height: 28)
                                .background(active ? theme.accent : theme.surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(active ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
                        }.buttonStyle(.plain)
                    }
                }
            }

            Button { Haptics.tap(); startSoloPlayback() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill").font(.system(size: 13.5, weight: .medium))
                    Text(hasActiveResume ? AppStrings.t("Lanjutkan", en: "Resume") : AppStrings.t("Putar", en: "Play"))
                        .font(.system(size: 14.5, weight: .semibold))
                }
                .foregroundStyle(theme.accentInk)
                .frame(maxWidth: .infinity).frame(height: 44)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.98))

            Button { Haptics.tap(); startWatchTogetherPlayback() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "person.2").font(.system(size: 14, weight: .medium))
                    Text(AppStrings.t("Nonton Bareng", en: "Watch Together"))
                        .font(.system(size: 14.5, weight: .medium))
                }
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity).frame(height: 44)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.5))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.98))

            if theatricalEntry != nil || isCamWarningRequired {
                Button {
                    Haptics.tap()
                    openURL(resolvedTixURL)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "ticket.fill").font(.system(size: 13.5, weight: .semibold))
                        Text(AppStrings.t("Pesan di Bioskop (TIX ID)", en: "Book in Theaters (TIX ID)"))
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(Color(red: 0.08, green: 0.09, blue: 0.12))
                    .frame(maxWidth: .infinity).frame(height: 42)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.97, green: 0.83, blue: 0.48), Color(red: 0.91, green: 0.68, blue: 0.26)],
                            startPoint: .top, endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.98))
            }
        }
    }

    // MARK: - 4. Resume & Partner Progress Strip

    private var resumeProgressStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let mine = myHistoryRow {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        CinemaMiniChibiBadge(profile: store.activeProfile, mood: store.latestMood(for: store.activeProfile), size: 18, ringColor: theme.accent)
                        Text(Self.progressUnitLabel(mine) ?? store.activeProfile.rawValue)
                            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.ink)
                        Spacer()
                        if let rel = CinemaWatchStore.formatRelativeWatchedAt(mine.updatedAt) {
                            Text(rel).font(.system(size: 11)).foregroundStyle(theme.mutedInk)
                        }
                    }
                    CinemaWatchProgressBar(positionSec: mine.positionSec, durationSec: mine.durationSec, completed: mine.completed, barHeight: 3.5)
                }
            }
            if let partner = partnerHistoryRow {
                HStack(spacing: 6) {
                    CinemaMiniChibiBadge(profile: store.activeProfile.partner, mood: store.latestMood(for: store.activeProfile.partner), size: 18, ringColor: theme.secondaryAccent)
                    Text("\(store.partnerDisplayName): \(Self.progressUnitLabel(partner) ?? AppStrings.t("Menonton", en: "Watched")) · \(CinemaWatchStore.formatMinuteProgress(positionSec: partner.positionSec, durationSec: partner.durationSec, completed: partner.completed))")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - 5. Synopsis & Credits

    @ViewBuilder
    private var synopsisAndCreditsBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let overview = resolvedOverview {
                Text(overview)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.ink.opacity(0.90))
                    .lineSpacing(3)
                    .lineLimit(3)
            }
            let castNames = (detail?.cast ?? []).prefix(3).map(\.name)
            let creator = Self.nonEmpty(detail?.directorOrStudio)
            if !castNames.isEmpty || creator != nil {
                Button { Haptics.tap(); showCreditsSheet = true } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        if !castNames.isEmpty {
                            Text("\(AppStrings.t("Pemeran", en: "Cast")): \(castNames.joined(separator: ", ")) · \(AppStrings.t("selengkapnya", en: "more"))")
                                .font(.system(size: 12)).foregroundStyle(theme.mutedInk).lineLimit(1)
                        }
                        if let creator {
                            let role = activeTarget.mediaType == .movie ? AppStrings.t("Sutradara", en: "Director") : (activeTarget.mediaType == .tv ? AppStrings.t("Kreator", en: "Creator") : "Studio")
                            Text("\(role): \(creator)").font(.system(size: 12)).foregroundStyle(theme.mutedInk).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }

    // MARK: - 6. Focused Zero-Duplicate Action Row (My List + Real Working Share Menu — Comments Lives Exclusively in Tab Bar Below)

    private var threeColumnActionRow: some View {
        HStack(spacing: 28) {
            if canSaveToWatchlist {
                verticalActionButton(
                    icon: isSavedInWatchlist ? "checkmark" : "plus",
                    label: isSavedInWatchlist ? AppStrings.t("Tersimpan", en: "Saved") : AppStrings.t("Daftar Saya", en: "My List"),
                    tint: isSavedInWatchlist ? SemanticPalette.success : theme.ink,
                    isLoading: isSavingWatchlist
                ) {
                    toggleWatchlist()
                }
            }

            Menu {
                Button { triggerShareToChat() } label: {
                    Label(AppStrings.t("Kirim ke Chat Pasangan", en: "Send to Couple Chat"), systemImage: "paperplane")
                }
                Button { copyTitleToClipboard() } label: {
                    Label(AppStrings.t("Salin Judul", en: "Copy Title"), systemImage: "doc.on.doc")
                }
            } label: {
                VStack(spacing: 6) {
                    if isSharingToChat {
                        ProgressView().controlSize(.small).frame(height: 20)
                    } else {
                        Image(systemName: didShareToChat ? "checkmark" : "square.and.arrow.up")
                            .font(.system(size: 18, weight: .regular))
                            .foregroundStyle(didShareToChat ? SemanticPalette.success : theme.ink)
                            .frame(height: 20)
                    }
                    Text(didShareToChat ? AppStrings.t("Terkirim", en: "Sent") : AppStrings.t("Bagikan", en: "Share"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                }
                .frame(minWidth: 56)
                .contentShape(Rectangle())
            }
            .disabled(isSharingToChat)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func verticalActionButton(icon: String, label: String, tint: Color, isLoading: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                if isLoading { ProgressView().controlSize(.small).frame(height: 20) }
                else { Image(systemName: icon).font(.system(size: 18, weight: .regular)).foregroundStyle(tint).frame(height: 20) }
                Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.secondaryInk).lineLimit(1)
            }
            .frame(minWidth: 56).contentShape(Rectangle())
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.94))
    }

    // MARK: - 7. Tabbed Content (Episodes / 3-Col More Like This / Comments / Info & Couple Rating)

    @ViewBuilder
    private func tabContentSection(scrollProxy: ScrollViewProxy) -> some View {
        switch selectedTab {
        case .episodes:
            episodesTabContent
        case .moreLikeThis:
            CinemaRecommendationGrid(items: relatedItems, isLoading: isLoadingRelated) { rec in
                withAnimation(.easeOut(duration: 0.20)) {
                    isTrailerReady = false
                    isTrailerMuted = true
                    isTrailerSuppressed = false
                    didShareToChat = false
                    activeTarget = rec.asDetailTarget
                    selectedTab = (rec.mediaType == .tv || rec.mediaType == .anime) ? .episodes : .moreLikeThis
                    scrollProxy.scrollTo("detail-top", anchor: .top)
                }
            }
        case .reviews:
            CinemaCriticReviewsTabView(
                mediaType: activeTarget.mediaType,
                tmdbId: resolvedTmdbId,
                imdbId: detail?.imdbId,
                title: resolvedTitle,
                releaseYear: resolvedYear
            )
        case .comments:
            if let extId = resolvedExternalId {
                CinemaCommentsTabView(
                    mediaType: activeTarget.mediaType,
                    externalId: extId,
                    tmdbId: detail?.tmdbId ?? activeTarget.tmdbId,
                    malId: detail?.malId ?? activeTarget.malId,
                    title: resolvedTitle,
                    posterPath: detail?.posterURL?.absoluteString ?? activeTarget.posterURL,
                    backdropPath: detail?.backdropURL?.absoluteString ?? activeTarget.backdropURL,
                    currentSeason: activeTarget.mediaType == .tv ? (myHistoryRow?.season ?? selectedSeason) : nil,
                    currentEpisode: (activeTarget.mediaType == .tv || activeTarget.mediaType == .anime) ? myHistoryRow?.episode : nil
                )
            } else {
                Text(AppStrings.t("Komentar belum tersedia untuk judul ini", en: "Comments unavailable for this title"))
                    .font(.system(size: 13)).foregroundStyle(theme.mutedInk).padding(.vertical, 12)
            }
        case .info:
            infoAndRatingTabContent
        }
    }

    @ViewBuilder
    private var episodesTabContent: some View {
        if activeTarget.mediaType == .tv {
            let seasons = (tvExtended?.seasons ?? []).filter { $0.seasonNumber > 0 }
            let seasonNumbers = seasons.isEmpty ? Array(1...max(1, detail?.totalSeasons ?? 1)) : seasons.map(\.seasonNumber)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Menu {
                        ForEach(seasonNumbers, id: \.self) { num in
                            Button {
                                Haptics.selection(); selectedSeason = num
                                if let id = detail?.tmdbId ?? activeTarget.tmdbId, id > 0 {
                                    Task { await loadSeasonEpisodes(tmdbId: id, seasonNumber: num) }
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
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                    }
                    Spacer()
                }

                if let tid = detail?.tmdbId ?? activeTarget.tmdbId, let filler = cinema.animeFillerByTmdb[tid] {
                    CinemaAnimeFillerSummaryBar(filler: filler)
                }

                if isLoadingSeason {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(theme.mutedInk)
                        Text(AppStrings.t("Memuat episode Season \(selectedSeason)", en: "Loading Season \(selectedSeason)")).font(.system(size: 12.5)).foregroundStyle(theme.mutedInk)
                    }.padding(.vertical, 10)
                } else if let episodes = seasonDetail?.episodes, !episodes.isEmpty {
                    let watchedSet = Set(savedSeriesMatch?.watchedEpisodeKeys ?? [])
                    let fillerData = (detail?.tmdbId ?? activeTarget.tmdbId).flatMap { cinema.animeFillerByTmdb[$0] }
                    let visibleEpisodes = episodes.filter { ep in
                        guard cinema.hideAnimeFiller, let kind = fillerData?.kind(forSeason: ep.seasonNumber, episode: ep.episodeNumber) else { return true }
                        return !kind.isSkippableFiller
                    }
                    LazyVStack(spacing: 12) {
                        ForEach(visibleEpisodes) { ep in
                            let key = "S\(ep.seasonNumber)E\(ep.episodeNumber)"
                            let isActiveEp = myHistoryRow?.season == ep.seasonNumber && myHistoryRow?.episode == ep.episodeNumber
                            let epProgress: Double? = (isActiveEp && (myHistoryRow?.durationSec ?? 0) > 1)
                                ? min(1.0, max(0.04, (myHistoryRow?.positionSec ?? 0) / max(1, myHistoryRow?.durationSec ?? 1))) : nil
                            let fKind = fillerData?.kind(forSeason: ep.seasonNumber, episode: ep.episodeNumber)
                            CinemaNetflixEpisodeRow(
                                episode: ep, isCurrent: isActiveEp, isWatched: watchedSet.contains(key), progressFraction: epProgress, fillerKind: fKind,
                                onPlay: { playSpecificEpisode(season: ep.seasonNumber, episode: ep.episodeNumber, watchTogether: false) },
                                onWatchTogether: { playSpecificEpisode(season: ep.seasonNumber, episode: ep.episodeNumber, watchTogether: true) },
                                onToggleWatched: savedSeriesMatch.map { series in { Task { await store.toggleSeriesEpisode(series, key: key) } } }
                            )
                        }
                    }
                } else {
                    let count = max(1, min(detail?.totalEpisodes ?? activeTarget.totalEpisodes ?? 12, 36))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(1...count, id: \.self) { ep in
                            Button { playSpecificEpisode(season: selectedSeason, episode: ep, watchTogether: false) } label: {
                                Text("Ep \(ep)").font(.system(size: 12.5, weight: .medium).monospacedDigit()).foregroundStyle(theme.ink)
                                    .frame(maxWidth: .infinity).frame(height: 36)
                                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                            }.buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                        }
                    }
                }
            }
        } else {
            let total = detail?.totalEpisodes ?? activeTarget.totalEpisodes
            let displayed = max(1, total.map { min(max(1, $0), animeVisibleEpisodes) } ?? animeVisibleEpisodes)
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(1...displayed, id: \.self) { ep in
                        let isCur = myHistoryRow?.episode == ep
                        Button { playSpecificEpisode(season: 1, episode: ep, watchTogether: false) } label: {
                            Text("Ep \(ep)").font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(isCur ? theme.accentInk : theme.ink)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(isCur ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isCur ? Color.clear : theme.separator.opacity(0.6), lineWidth: 0.5))
                        }.buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                    }
                }
                if total == nil || displayed < (total ?? 0) {
                    Button { Haptics.tap(); animeVisibleEpisodes += 24 } label: {
                        Text(AppStrings.t("Muat 24 episode lagi", en: "Load 24 more episodes"))
                            .font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity).frame(height: 36)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var infoAndRatingTabContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let savedMovie = savedMovieMatch {
                MovieStatusRatingNotesEditor(
                    status: $editStatus,
                    ratingSavero: $editRatingSavero,
                    ratingSoffie: $editRatingSoffie,
                    notes: $editNotes,
                    onSchedule: {
                        dismiss()
                        onPlanMovieNight?(savedMovie)
                    },
                    onSave: {
                        var updated = savedMovie
                        updated.status = editStatus
                        updated.ratingSavero = editRatingSavero > 0 ? editRatingSavero : nil
                        updated.ratingSoffie = editRatingSoffie > 0 ? editRatingSoffie : nil
                        updated.notes = editNotes.isEmpty ? nil : editNotes
                        if editStatus == "together" && (updated.watchedDate == nil || updated.watchedDate?.isEmpty == true) {
                            updated.watchedDate = store.todayJakarta
                        }
                        Task {
                            await store.updateMovie(updated)
                            store.showBanner(AppStrings.t("Perubahan tersimpan", en: "Changes saved"))
                        }
                    },
                    onDelete: {
                        Task {
                            await store.removeMovie(savedMovie)
                            store.showBanner(AppStrings.t("Dihapus dari Daftar Saya", en: "Removed from My List"))
                            dismiss()
                        }
                    }
                )
            }

            if let overview = resolvedOverview {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AppStrings.t("Sinopsis", en: "Synopsis")).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                    Text(overview).font(.system(size: 13.5)).foregroundStyle(theme.secondaryInk).lineSpacing(3.5)
                }
            }
            if !resolvedGenres.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(resolvedGenres, id: \.self) { g in
                            Text(g).font(.system(size: 12)).foregroundStyle(theme.secondaryInk)
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                        }
                    }
                }
            }
            if !infoRows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(infoRows.enumerated()), id: \.offset) { idx, row in
                        HStack(alignment: .top, spacing: 12) {
                            Text(row.label).font(.system(size: 12.5)).foregroundStyle(theme.mutedInk).frame(width: 100, alignment: .leading)
                            Text(row.value).font(.system(size: 12.5, weight: .medium).monospacedDigit()).foregroundStyle(theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(.vertical, 8)
                        if idx < infoRows.count - 1 { Rectangle().fill(theme.separator.opacity(0.45)).frame(height: 0.5) }
                    }
                }
            }
            if let cast = detail?.cast, !cast.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(activeTarget.mediaType == .anime ? AppStrings.t("Pengisi Suara", en: "Voice Cast") : AppStrings.t("Pemeran", en: "Cast"))
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(cast) { member in
                                VStack(spacing: 4) {
                                    CachedRemoteImage(url: Self.resolveImageURL(member.photoURL, tmdbSize: "w185"), maxPixelSize: 160) { $0.resizable().scaledToFill() } placeholder: {
                                        theme.surface2.overlay(Image(systemName: "person").font(.system(size: 18)).foregroundStyle(theme.mutedInk))
                                    }
                                    .frame(width: 52, height: 52).contentShape(Rectangle()).clipShape(Circle())
                                    .overlay(Circle().strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.5))
                                    Text(member.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.ink).multilineTextAlignment(.center).lineLimit(2)
                                    if let role = Self.nonEmpty(member.role) {
                                        Text(role).font(.system(size: 10.5)).foregroundStyle(theme.mutedInk).multilineTextAlignment(.center).lineLimit(1)
                                    }
                                }.frame(width: 74)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Data Loading & Actions

    private func loadRichDetailAndRelated() async {
        let currentId = activeTarget.id
        detail = nil; tvExtended = nil; seasonDetail = nil; relatedItems = []
        isTrailerReady = false; isTrailerMuted = true; isTrailerSuppressed = false; didShareToChat = false
        isLoadingDetail = true; isLoadingRelated = true
        defer { isLoadingDetail = false; isLoadingRelated = false }

        seedEditorIfSaved()
        if cinema.watchProgressList.isEmpty { Task { await cinema.loadWatchProgress() } }
        if activeTarget.mediaType == .anime, let rawAudio = myHistoryRow?.animeAudio, let saved = AnimeAudioTrack(rawValue: rawAudio) { animeAudio = saved }
        selectedSeason = max(1, myHistoryRow?.season ?? 1)
        animeVisibleEpisodes = max(24, (myHistoryRow?.episode ?? 1) + 8)

        switch activeTarget.mediaType {
        case .movie:
            var movieId = activeTarget.tmdbId ?? savedMovieMatch?.tmdbId
            if (movieId ?? 0) <= 0 {
                if let resolved = await CinemaTmdbLookupCache.shared.resolveMovie(title: activeTarget.title, fallbackPoster: activeTarget.posterURL, addedBy: store.activeProfile.rawValue),
                   let foundId = resolved.tmdbId, foundId > 0 {
                    movieId = foundId
                }
            }
            if let id = movieId, id > 0, let d = await TmdbService.shared.fetchMovieRichDetail(tmdbId: id), !Task.isCancelled && activeTarget.id == currentId { detail = d }
        case .tv:
            if let id = activeTarget.tmdbId, id > 0 {
                isLoadingSeason = true
                async let r = TmdbService.shared.fetchTvRichDetail(tmdbId: id)
                async let e = TmdbService.shared.fetchTvExtended(tmdbId: id)
                async let s = TmdbService.shared.fetchTvSeason(tvId: id, seasonNumber: selectedSeason)
                let (rich, ext, season) = await (r, e, s)
                isLoadingSeason = false
                if !Task.isCancelled && activeTarget.id == currentId { detail = rich; tvExtended = ext; seasonDetail = season }
            }
        case .anime:
            if let mal = activeTarget.malId, mal > 0, let d = await AnimeCatalogService.shared.fetchAnimeRichDetail(malId: mal), !Task.isCancelled && activeTarget.id == currentId { detail = d }
        }

        seedEditorIfSaved()
        if let extId = resolvedExternalId {
            Task { await cinema.loadComments(mediaType: activeTarget.mediaType, externalId: extId) }
        }
        if let tid = resolvedTmdbId, tid > 0 {
            cinema.ensureCriticReviewsLoaded(
                mediaType: activeTarget.mediaType,
                tmdbId: tid,
                imdbId: detail?.imdbId,
                title: resolvedTitle,
                releaseYear: resolvedYear
            )
            if activeTarget.mediaType == .tv || activeTarget.mediaType == .anime {
                cinema.ensureAnimeFillerLoaded(tmdbId: tid, title: resolvedTitle, totalSeasons: detail?.totalSeasons ?? 1)
            }
        }

        guard !Task.isCancelled && activeTarget.id == currentId else { return }
        var exclude: Set<String> = [activeTarget.id]
        if let ext = resolvedExternalId { exclude.insert("\(activeTarget.mediaType.rawValue):\(ext)") }
        let recs = await CinemaRecommendationEngine.shared.relatedTo(
            mediaType: activeTarget.mediaType, tmdbId: detail?.tmdbId ?? activeTarget.tmdbId, malId: detail?.malId ?? activeTarget.malId,
            seedGenres: detail?.genres ?? [], excludeIds: exclude, limit: 12
        )
        if !Task.isCancelled && activeTarget.id == currentId { relatedItems = recs }
    }

    private func seedEditorIfSaved() {
        guard let m = savedMovieMatch, seededSavedId != m.id else { return }
        seededSavedId = m.id
        editStatus = m.status
        editRatingSavero = m.ratingSavero ?? 0
        editRatingSoffie = m.ratingSoffie ?? 0
        editNotes = m.notes ?? ""
    }

    private func loadSeasonEpisodes(tmdbId: Int, seasonNumber: Int) async {
        isLoadingSeason = true
        let fetched = await TmdbService.shared.fetchTvSeason(tvId: tmdbId, seasonNumber: seasonNumber)
        if !Task.isCancelled && selectedSeason == seasonNumber { seasonDetail = fetched }
        isLoadingSeason = false
    }

    private func makePlaybackItem(seasonOverride: Int? = nil, episodeOverride: Int? = nil) -> CinemaPlaybackItem {
        let s = seasonOverride ?? myHistoryRow?.season ?? 1
        let e = episodeOverride ?? myHistoryRow?.episode ?? 1
        let explicitSwitch = seasonOverride != nil || episodeOverride != nil
        let resumePos = (!explicitSwitch && myHistoryRow?.completed == false) ? (myHistoryRow?.positionSec ?? 0) : 0
        return CinemaPlaybackItem(
            mediaType: activeTarget.mediaType, tmdbId: detail?.tmdbId ?? activeTarget.tmdbId, imdbId: detail?.imdbId, malId: detail?.malId ?? activeTarget.malId,
            title: resolvedTitle, posterPath: detail?.posterURL?.absoluteString ?? activeTarget.posterURL,
            backdropPath: detail?.backdropURL?.absoluteString ?? activeTarget.backdropURL, overview: resolvedOverview,
            season: s, episode: e, totalSeasons: detail?.totalSeasons, totalEpisodes: detail?.totalEpisodes ?? activeTarget.totalEpisodes,
            animeAudio: activeTarget.mediaType == .anime ? animeAudio : nil,
            startAtSeconds: resumePos
        )
    }

    private func startSoloPlayback() {
        if isCamWarningRequired {
            pendingCamWatchTogether = false
            showCamConfirmDialog = true
            return
        }
        executeSoloPlayback()
    }

    private func startWatchTogetherPlayback() {
        if isCamWarningRequired {
            pendingCamWatchTogether = true
            showCamConfirmDialog = true
            return
        }
        executeWatchTogetherPlayback()
    }

    private func executeSoloPlayback() { isTrailerSuppressed = true; isTrailerReady = false; let item = makePlaybackItem(); dismiss(); onDidStartPlayback?(); cinema.playSolo(item) }

    private func executeWatchTogetherPlayback() {
        isTrailerSuppressed = true; isTrailerReady = false; let item = makePlaybackItem(); dismiss(); onDidStartPlayback?()
        let inCall = cinema.isPartnerCallActive
        cinema.startWatchTogether(item, fromActiveCall: inCall, sendChatInvite: !inCall)
    }

    private func playSpecificEpisode(season: Int, episode: Int, watchTogether: Bool) {
        isTrailerSuppressed = true; isTrailerReady = false
        let item = makePlaybackItem(seasonOverride: season, episodeOverride: episode)
        dismiss(); onDidStartPlayback?()
        if watchTogether {
            let inCall = cinema.isPartnerCallActive
            cinema.startWatchTogether(item, fromActiveCall: inCall, sendChatInvite: !inCall)
        } else {
            cinema.playSolo(item)
        }
    }

    private func triggerShareToChat() {
        guard !isSharingToChat else { return }
        isSharingToChat = true
        let shareTarget = CinemaDetailTarget(
            mediaType: activeTarget.mediaType,
            tmdbId: detail?.tmdbId ?? activeTarget.tmdbId,
            malId: detail?.malId ?? activeTarget.malId,
            title: resolvedTitle,
            posterURL: detail?.posterURL?.absoluteString ?? activeTarget.posterURL,
            backdropURL: detail?.backdropURL?.absoluteString ?? activeTarget.backdropURL,
            overview: resolvedOverview,
            year: resolvedYear,
            rating: resolvedRating,
            totalEpisodes: detail?.totalEpisodes ?? activeTarget.totalEpisodes,
            durationText: resolvedDurationText,
            studioName: detail?.productionStudios.first?.name ?? Self.nonEmpty(detail?.directorOrStudio) ?? activeTarget.studioName,
            platforms: detail?.streamingPlatforms ?? activeTarget.platforms
        )
        Task {
            defer { isSharingToChat = false }
            let ok = await cinema.shareTitleToChat(shareTarget)
            if ok { didShareToChat = true }
        }
    }

    private func copyTitleToClipboard() {
        let meta = [resolvedTitle, resolvedYear.map { "(\($0))" }, activeTarget.mediaType.label].compactMap { $0 }.joined(separator: " ")
        UIPasteboard.general.string = meta
        Haptics.success()
        store.showBanner(AppStrings.t("Judul disalin", en: "Title copied"))
    }

    private func toggleWatchlist() {
        guard !isSavingWatchlist else { return }
        Haptics.tap()
        isSavingWatchlist = true
        Task {
            defer { isSavingWatchlist = false }
            if let existingMovie = savedMovieMatch {
                await store.removeMovie(existingMovie)
                store.showBanner(AppStrings.t("Dihapus dari Daftar Saya", en: "Removed from My List"))
                return
            }
            if let existingSeries = savedSeriesMatch {
                await store.removeTvSeries(existingSeries)
                store.showBanner(AppStrings.t("Dihapus dari Daftar Saya", en: "Removed from My List"))
                return
            }
            if let existingAnime = savedAnimeMatch {
                await store.removeSavedAnime(existingAnime)
                store.showBanner(AppStrings.t("Dihapus dari Daftar Saya", en: "Removed from My List"))
                return
            }

            switch activeTarget.mediaType {
            case .movie:
                guard let tmdbId = detail?.tmdbId ?? activeTarget.tmdbId, tmdbId > 0 else { return }
                let synthetic = makeSyntheticTmdbItem(tmdbId: tmdbId)
                let full = await TmdbService.shared.fetchMovieItem(from: synthetic, status: "watchlist", addedBy: store.activeProfile.rawValue, preferredTitle: resolvedTitle)
                await store.addMovie(full)
                seedEditorIfSaved()
            case .tv:
                guard let tmdbId = detail?.tmdbId ?? activeTarget.tmdbId, tmdbId > 0 else { return }
                let synthetic = makeSyntheticTmdbItem(tmdbId: tmdbId)
                let full = await TmdbService.shared.fetchTvSeriesItem(from: synthetic)
                await store.addTvSeries(full)
            case .anime:
                guard let malId = detail?.malId ?? activeTarget.malId, malId > 0 else { return }
                let item = SavedAnimeItem(
                    id: "anime-mal-\(malId)",
                    tmdbId: malId,
                    malId: malId,
                    title: resolvedTitle,
                    posterUrl: detail?.posterURL?.absoluteString ?? activeTarget.posterURL ?? "",
                    overview: resolvedOverview,
                    year: resolvedYear,
                    score: resolvedRating,
                    totalEpisodes: detail?.totalEpisodes ?? activeTarget.totalEpisodes,
                    status: "watchlist",
                    addedBy: store.activeProfile.rawValue
                )
                await store.addSavedAnime(item)
            }
        }
    }

    private func makeSyntheticTmdbItem(tmdbId: Int) -> TmdbSearchItem {
        let yearStr = resolvedYear.map { "\($0)-01-01" }
        return TmdbSearchItem(
            id: tmdbId, title: activeTarget.mediaType == .movie ? resolvedTitle : nil, name: activeTarget.mediaType == .tv ? resolvedTitle : nil,
            originalTitle: activeTarget.mediaType == .movie ? detail?.originalTitle : nil, originalName: activeTarget.mediaType == .tv ? detail?.originalTitle : nil,
            releaseDate: activeTarget.mediaType == .movie ? (detail?.releaseDateText ?? yearStr) : nil,
            firstAirDate: activeTarget.mediaType == .tv ? (detail?.releaseDateText ?? yearStr) : nil,
            posterPath: Self.tmdbRelativePath(from: detail?.posterURL?.absoluteString ?? activeTarget.posterURL), profilePath: nil,
            backdropPath: Self.tmdbRelativePath(from: detail?.backdropURL?.absoluteString ?? activeTarget.backdropURL),
            voteAverage: resolvedRating, overview: resolvedOverview, knownForDepartment: nil
        )
    }

    // MARK: - Helpers

    private static func nonEmpty(_ raw: String?) -> String? { guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }; return s }
    private static func progressUnitLabel(_ row: CinemaWatchProgressRow) -> String? {
        row.resolvedMediaType == .tv ? "S\(row.season):E\(row.episode)" : (row.resolvedMediaType == .anime ? "Ep \(row.episode) \((row.animeAudio ?? "sub").uppercased())" : nil)
    }
    private static func resolveImageURL(_ raw: String?, tmdbSize: String) -> URL? {
        guard let s = nonEmpty(raw) else { return nil }
        return (s.hasPrefix("http://") || s.hasPrefix("https://")) ? URL(string: s) : (s.hasPrefix("/") ? URL(string: "https://image.tmdb.org/t/p/\(tmdbSize)\(s)") : nil)
    }
    private static func tmdbRelativePath(from raw: String?) -> String? {
        guard let s = nonEmpty(raw) else { return nil }
        if s.hasPrefix("/") { return s }
        if let range = s.range(of: "https://image.tmdb.org/t/p/"), let slash = s[range.upperBound...].firstIndex(of: "/") { return String(s[slash...]) }
        return nil
    }
}
