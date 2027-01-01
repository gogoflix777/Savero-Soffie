import SwiftUI

// MARK: - Focused Netflix iOS Watch Page Controls (Zero Duplicate Icons, Live Comments, Clean Tabs)

struct CinemaWatchPageControlsView: View {
    let onOpenSourceSheet: () -> Void
    @Environment(AppStore.self) private var store

    private enum WatchTab: String, Identifiable, Hashable {
        case episodes, liveChat, comments, reviews, moreLikeThis
        var id: String { rawValue }
    }

    private var cinema: CinemaWatchStore { CinemaWatchStore.shared }
    private var theme: ThemeEngine { ThemeEngine.shared }

    @State private var detail: CinemaTitleDetail?
    @State private var showReactions = false
    @State private var selectedTab: WatchTab = .comments
    @State private var isSharingTitle = false

    @State private var tvExtended: TmdbTvExtended?
    @State private var seasonDetail: TmdbSeasonDetail?
    @State private var selectedSeason = 1
    @State private var isLoadingSeason = false
    @State private var animeVisibleEpisodes = 24

    @State private var relatedItems: [CinemaRecommendationItem] = []
    @State private var isLoadingRelated = false
    @State private var detailSheetTarget: CinemaDetailTarget?
    private let quickReactions = ["❤️", "😂", "😱", "😭", "🔥", "🍿"]

    private func tabs(for item: CinemaPlaybackItem) -> [WatchTab] {
        (item.mediaType == .tv || item.mediaType == .anime)
            ? [.episodes, .liveChat, .comments, .reviews, .moreLikeThis]
            : [.liveChat, .comments, .reviews, .moreLikeThis]
    }

    private func tabTitle(_ tab: WatchTab, item: CinemaPlaybackItem) -> String {
        switch tab {
        case .episodes: return AppStrings.t("Episode", en: "Episodes")
        case .liveChat:
            let count = cinema.danmakuMessages.count
            return count > 0 ? "Live Chat (\(count))" : "Live Chat"
        case .comments:
            let count = cinema.comments(for: item.mediaType, externalId: item.externalId).count
            return count > 0 ? AppStrings.t("Komentar (\(count))", en: "Comments (\(count))") : AppStrings.t("Komentar", en: "Comments")
        case .reviews:
            return AppStrings.t("Ulasan", en: "Reviews")
        case .moreLikeThis: return AppStrings.t("Serupa", en: "More Like This")
        }
    }

    var body: some View {
        let _ = theme.palette
        ScrollView {
            if let item = cinema.activeItem {
                VStack(alignment: .leading, spacing: 14) {
                    compactNowPlayingMeta(item)
                    if cinema.activeShowTheme == .harryPotter {
                        CinemaHogwartsDormStrip()
                    }
                    if selectedTab != .liveChat {
                        CinemaDanmakuInlineComposerBar()
                    }
                    singleRowUtilityBar(item)
                    if cinema.isWatchTogetherActive || cinema.partnerPresence != nil { partnerLiveRow }
                    if showReactions { inlineReactionStrip.transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top))) }

                    CinemaNetflixTopTabBar(
                        tabs: tabs(for: item),
                        selection: $selectedTab,
                        title: { tabTitle($0, item: item) }
                    )

                    Group {
                        switch selectedTab {
                        case .episodes:
                            inlineEpisodesTab(item)
                        case .liveChat:
                            CinemaLiveChatPanelView()
                        case .comments:
                            CinemaCommentsTabView(
                                mediaType: item.mediaType,
                                externalId: item.externalId,
                                tmdbId: item.tmdbId,
                                malId: item.malId,
                                title: detail?.title ?? item.title,
                                posterPath: detail?.posterURL?.absoluteString ?? item.posterPath,
                                backdropPath: detail?.backdropURL?.absoluteString ?? item.backdropPath,
                                currentSeason: item.mediaType == .tv ? item.season : nil,
                                currentEpisode: (item.mediaType == .tv || item.mediaType == .anime) ? item.episode : nil
                            )
                        case .reviews:
                            CinemaCriticReviewsTabView(
                                mediaType: item.mediaType,
                                tmdbId: detail?.tmdbId ?? item.tmdbId,
                                imdbId: detail?.imdbId ?? item.imdbId,
                                title: detail?.title ?? item.title,
                                releaseYear: detail?.year
                            )
                        case .moreLikeThis:
                            CinemaRecommendationGrid(items: relatedItems, isLoading: isLoadingRelated) {
                                detailSheetTarget = $0.asDetailTarget
                            }
                        }
                    }
                    .id(selectedTab)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .transaction { $0.animation = nil }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(theme.canvas)
        .task(id: cinema.activeItem?.id) { await loadWatchPageData() }
        .onChange(of: cinema.activeItem?.season) { _, next in
            guard let next, next != selectedSeason else { return }
            selectedSeason = next
            if let item = cinema.activeItem, item.mediaType == .tv, let id = item.tmdbId, id > 0 {
                Task { await loadSeasonEpisodes(tmdbId: id, seasonNumber: next) }
            }
        }
        .sheet(item: $detailSheetTarget) {
            CinemaTitleDetailModalView(target: $0).environment(store).applyAppTheme()
        }
    }

    // MARK: - 1. Quiet Now-Playing Meta & Progress

    private func compactNowPlayingMeta(_ item: CinemaPlaybackItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(detail?.title ?? item.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if cinema.webController.blockedPopupCount > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark.shield").font(.system(size: 11))
                        Text("\(cinema.webController.blockedPopupCount)").font(.system(size: 11).monospacedDigit())
                    }
                    .foregroundStyle(theme.mutedInk)
                }
            }

            let meta = [
                item.mediaType == .tv ? "S\(item.season):E\(item.episode)" : (item.mediaType == .anime ? "Ep \(item.episode) \((item.animeAudio ?? .sub).label)" : AppStrings.t("Film", en: "Movie")),
                detail?.year.map { "\($0)" },
                detail?.rating.flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil },
                cinema.activeProvider.displayName
            ].compactMap { $0 }.joined(separator: " · ")

            Text(meta)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(theme.secondaryInk)
                .lineLimit(1)

            if let tid = detail?.tmdbId ?? item.tmdbId, tid > 0 {
                let cKey = CinemaWatchStore.criticKey(mediaType: item.mediaType, tmdbId: tid)
                CinemaMultiScoreStrip(
                    reviews: cinema.criticReviews(mediaType: item.mediaType, tmdbId: tid),
                    isLoading: cinema.loadingCriticKeys.contains(cKey)
                )
            }

            CinemaWatchProgressBar(positionSec: cinema.localPositionSec, durationSec: cinema.localDurationSec, barHeight: 3.5)
        }
    }

    // MARK: - 2. Single Zero-Duplicate Utility Row (Every Function Appears Exactly Once)

    private func singleRowUtilityBar(_ item: CinemaPlaybackItem) -> some View {
        HStack(spacing: 8) {
            Button { Haptics.tap(); cinema.shareCurrentWatchInviteToChat() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.2").font(.system(size: 13, weight: .medium))
                    Text(cinema.isWatchTogetherActive ? AppStrings.t("Bareng Aktif", en: "Together On") : AppStrings.t("Nonton Bareng", en: "Together"))
                        .font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                }
                .foregroundStyle(cinema.isWatchTogetherActive ? theme.accentInk : theme.ink)
                .padding(.horizontal, 12).frame(height: 36)
                .background(cinema.isWatchTogetherActive ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(cinema.isWatchTogetherActive ? Color.clear : theme.separator, lineWidth: 0.5))
            }
            .buttonStyle(CinemaQuietPressStyle(scale: 0.96))

            Spacer(minLength: 0)

            if !cinema.isPartnerCallActive {
                utilityIcon("phone", tint: SemanticPalette.callActiveGreen, active: false, label: AppStrings.t("Telepon", en: "Voice Call")) {
                    Haptics.tap(); cinema.requestPartnerVoiceCall()
                }
            }

            utilityIcon("face.smiling", tint: showReactions ? theme.accent : theme.ink, active: showReactions, label: AppStrings.t("Reaksi", en: "Reactions")) {
                Haptics.selection(); withAnimation(.easeOut(duration: 0.20)) { showReactions.toggle() }
            }

            utilityIcon("square.and.arrow.up", tint: theme.ink, active: false, label: AppStrings.t("Bagikan ke Chat", en: "Share to Chat")) {
                guard !isSharingTitle else { return }
                isSharingTitle = true
                let t = CinemaDetailTarget(
                    mediaType: item.mediaType, tmdbId: item.tmdbId, malId: item.malId,
                    title: detail?.title ?? item.title, posterURL: detail?.posterURL?.absoluteString ?? item.posterPath,
                    backdropURL: detail?.backdropURL?.absoluteString ?? item.backdropPath,
                    overview: detail?.overview ?? item.overview,
                    year: detail?.year, rating: detail?.rating,
                    totalEpisodes: detail?.totalEpisodes ?? item.totalEpisodes,
                    durationText: detail?.durationText,
                    studioName: detail?.productionStudios.first?.name ?? detail?.directorOrStudio,
                    platforms: detail?.streamingPlatforms ?? []
                )
                Task { defer { isSharingTitle = false }; _ = await cinema.shareTitleToChat(t) }
            }

            utilityIcon("info.circle", tint: theme.ink, active: false, label: AppStrings.t("Detail Judul", en: "Title Detail")) {
                Haptics.tap()
                detailSheetTarget = CinemaDetailTarget(
                    mediaType: item.mediaType, tmdbId: item.tmdbId, malId: item.malId,
                    title: detail?.title ?? item.title, posterURL: detail?.posterURL?.absoluteString ?? item.posterPath,
                    backdropURL: detail?.backdropURL?.absoluteString ?? item.backdropPath,
                    overview: detail?.overview ?? item.overview, year: detail?.year, rating: detail?.rating,
                    totalEpisodes: detail?.totalEpisodes ?? item.totalEpisodes
                )
            }
        }
    }

    private func utilityIcon(_ symbol: String, tint: Color, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(active ? theme.accent.opacity(0.12) : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(active ? theme.accent.opacity(0.5) : theme.separator, lineWidth: 0.5))
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.95))
        .accessibilityLabel(label)
    }

    // MARK: - 3. Partner Live Sync & Collapsible Reactions

    private var partnerLiveRow: some View {
        let name = cinema.partnerPresence?.profile ?? cinema.currentProfile.partner.rawValue
        let ts = cinema.partnerLiveTimestampSec.map(CinemaWatchStore.formatTimestamp) ?? "--:--"
        let playing = cinema.partnerPresence?.isPlaying ?? true
        return HStack(spacing: 8) {
            CinemaMiniChibiBadge(profile: store.activeProfile.partner, mood: store.latestMood(for: store.activeProfile.partner), size: 22, ringColor: playing ? SemanticPalette.callActiveGreen : SemanticPalette.warning)
            Text("\(name) · \(ts)").font(.system(size: 12.5, weight: .medium).monospacedDigit()).foregroundStyle(theme.ink).lineLimit(1)
            Spacer(minLength: 8)
            if cinema.partnerLiveTimestampSec != nil {
                Button { Haptics.tap(); cinema.resyncToPartnerTimestamp() } label: {
                    Text("Sync").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
                }.buttonStyle(CinemaQuietPressStyle(scale: 0.96))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
    }

    private var inlineReactionStrip: some View {
        HStack(spacing: 8) {
            ForEach(quickReactions, id: \.self) { emoji in
                Button { Haptics.selection(); cinema.sendQuickReaction(emoji) } label: {
                    Text(emoji).font(.system(size: 18)).frame(maxWidth: .infinity).frame(height: 36)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
                }.buttonStyle(CinemaQuietPressStyle(scale: 0.94))
            }
        }
    }

    // MARK: - 4. Episodes Tab (Single Source — No Redundant Episode Sheet Button)

    @ViewBuilder
    private func inlineEpisodesTab(_ item: CinemaPlaybackItem) -> some View {
        if item.mediaType == .tv {
            let seasons = (tvExtended?.seasons ?? []).filter { $0.seasonNumber > 0 }.map(\.seasonNumber)
            let seasonNumbers = seasons.isEmpty ? Array(1...max(1, item.totalSeasons ?? detail?.totalSeasons ?? 1)) : seasons

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(seasonNumbers, id: \.self) { num in
                            Button {
                                Haptics.selection(); selectedSeason = num
                                if let id = item.tmdbId, id > 0 { Task { await loadSeasonEpisodes(tmdbId: id, seasonNumber: num) } }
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

                    Button { Haptics.tap(); cinema.playNextEpisode() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "forward.end").font(.system(size: 11.5))
                            Text(AppStrings.t("Ep Berikutnya", en: "Next Ep")).font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(cinema.nextEpisodeHint != nil ? theme.accentInk : theme.secondaryInk)
                        .padding(.horizontal, 10).frame(height: 32)
                        .background(cinema.nextEpisodeHint != nil ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(cinema.nextEpisodeHint != nil ? Color.clear : theme.separator, lineWidth: 0.5))
                    }.buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                }

                if let tid = item.tmdbId, let filler = cinema.animeFillerByTmdb[tid] {
                    CinemaAnimeFillerSummaryBar(filler: filler)
                }

                if isLoadingSeason {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini).tint(theme.mutedInk)
                        Text(AppStrings.t("Memuat episode", en: "Loading episodes")).font(.system(size: 12)).foregroundStyle(theme.mutedInk)
                    }.padding(.vertical, 8)
                } else if let episodes = seasonDetail?.episodes, !episodes.isEmpty {
                    let fillerData = item.tmdbId.flatMap { cinema.animeFillerByTmdb[$0] }
                    let visibleEpisodes = episodes.filter { ep in
                        guard cinema.hideAnimeFiller, let kind = fillerData?.kind(forSeason: ep.seasonNumber, episode: ep.episodeNumber) else { return true }
                        return !kind.isSkippableFiller
                    }
                    LazyVStack(spacing: 12) {
                        ForEach(visibleEpisodes) { ep in
                            let isCur = item.season == ep.seasonNumber && item.episode == ep.episodeNumber
                            let curFrac: Double? = (isCur && cinema.localDurationSec > 1) ? min(1.0, max(0.04, cinema.localPositionSec / cinema.localDurationSec)) : nil
                            let fKind = fillerData?.kind(forSeason: ep.seasonNumber, episode: ep.episodeNumber)
                            CinemaNetflixEpisodeRow(
                                episode: ep, isCurrent: isCur, progressFraction: curFrac, fillerKind: fKind,
                                onPlay: { cinema.selectEpisode(season: ep.seasonNumber, episode: ep.episodeNumber) },
                                onWatchTogether: {
                                    cinema.selectEpisode(season: ep.seasonNumber, episode: ep.episodeNumber)
                                    cinema.shareCurrentWatchInviteToChat()
                                }
                            )
                        }
                    }
                } else {
                    let count = max(1, min(item.totalEpisodes ?? detail?.totalEpisodes ?? 12, 40))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(1...count, id: \.self) { ep in
                            episodeButton("E\(ep)", active: item.season == selectedSeason && item.episode == ep) {
                                cinema.selectEpisode(season: selectedSeason, episode: ep)
                            }
                        }
                    }
                }
            }
        } else {
            let activeAudio = item.animeAudio ?? .sub
            let total = detail?.totalEpisodes ?? item.totalEpisodes
            let displayed = max(1, total.map { min(max(1, $0), animeVisibleEpisodes) } ?? animeVisibleEpisodes)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(AnimeAudioTrack.allCases) { track in
                        let active = activeAudio == track
                        Button { Haptics.selection(); cinema.selectEpisode(season: item.season, episode: item.episode, animeAudio: track) } label: {
                            Text(track.label).font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(active ? Color.clear : theme.separator, lineWidth: 0.5))
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                    Button { Haptics.tap(); cinema.playNextEpisode() } label: {
                        Text(AppStrings.t("Ep Berikutnya", en: "Next Ep")).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.accent)
                    }.buttonStyle(.plain)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(1...displayed, id: \.self) { ep in
                        episodeButton("Ep \(ep)", active: item.episode == ep) {
                            cinema.selectEpisode(season: 1, episode: ep, animeAudio: activeAudio)
                        }
                    }
                }

                if total == nil || displayed < (total ?? 0) {
                    Button { Haptics.tap(); animeVisibleEpisodes += 24 } label: {
                        Text(AppStrings.t("Muat 24 episode lagi", en: "Load 24 more episodes"))
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.5))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Data Loaders

    private func loadWatchPageData() async {
        guard let item = cinema.activeItem else { return }
        let targetId = item.id
        detail = nil; tvExtended = nil; seasonDetail = nil; relatedItems = []; showReactions = false
        selectedTab = (item.mediaType == .tv || item.mediaType == .anime) ? .episodes : .comments
        selectedSeason = item.season
        animeVisibleEpisodes = max(24, min(item.totalEpisodes ?? 24, max(24, item.episode + 6)))
        isLoadingRelated = true
        defer { isLoadingRelated = false }

        Task { await cinema.loadComments(mediaType: item.mediaType, externalId: item.externalId) }

        switch item.mediaType {
        case .movie:
            if let id = item.tmdbId, id > 0, let d = await TmdbService.shared.fetchMovieRichDetail(tmdbId: id), !Task.isCancelled && cinema.activeItem?.id == targetId { detail = d }
        case .tv:
            if let id = item.tmdbId, id > 0 {
                isLoadingSeason = true
                async let r = TmdbService.shared.fetchTvRichDetail(tmdbId: id)
                async let e = TmdbService.shared.fetchTvExtended(tmdbId: id)
                async let s = TmdbService.shared.fetchTvSeason(tvId: id, seasonNumber: item.season)
                let (rich, ext, season) = await (r, e, s)
                isLoadingSeason = false
                if !Task.isCancelled && cinema.activeItem?.id == targetId { detail = rich; tvExtended = ext; seasonDetail = season }
            }
        case .anime:
            if let mal = item.malId, mal > 0, let d = await AnimeCatalogService.shared.fetchAnimeRichDetail(malId: mal), !Task.isCancelled && cinema.activeItem?.id == targetId { detail = d }
        }

        guard !Task.isCancelled && cinema.activeItem?.id == targetId else { return }
        // Yield initial bandwidth & CPU on iPhone XR to video manifest & first HLS segments before fetching recommendations!
        try? await Task.sleep(for: .milliseconds(750))
        guard !Task.isCancelled && cinema.activeItem?.id == targetId else { return }
        let recs = await CinemaRecommendationEngine.shared.relatedTo(
            mediaType: item.mediaType, tmdbId: detail?.tmdbId ?? item.tmdbId, malId: detail?.malId ?? item.malId,
            seedGenres: detail?.genres ?? [], excludeIds: [item.id], limit: 12
        )
        if !Task.isCancelled && cinema.activeItem?.id == targetId { relatedItems = recs }
    }

    private func loadSeasonEpisodes(tmdbId: Int, seasonNumber: Int) async {
        isLoadingSeason = true
        let fetched = await TmdbService.shared.fetchTvSeason(tvId: tmdbId, seasonNumber: seasonNumber)
        if !Task.isCancelled && selectedSeason == seasonNumber { seasonDetail = fetched }
        isLoadingSeason = false
    }

    private func episodeButton(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: {
            Text(label).font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(active ? theme.accentInk : theme.ink)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(active ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(active ? Color.clear : theme.separator, lineWidth: 0.5))
        }.buttonStyle(CinemaQuietPressStyle(scale: 0.96))
    }
}
