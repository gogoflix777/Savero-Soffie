import Foundation
import Observation
import SwiftUI

// MARK: - Quiet Press Style & Cached TMDB Episode Still Resolver

struct CinemaQuietPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct CinemaResolvedEpisodeStill: Equatable, Sendable { let stillURL: URL?; let episodeName: String? }

@MainActor
@Observable
final class CinemaEpisodeStillCache {
    static let shared = CinemaEpisodeStillCache()
    private(set) var entries: [String: CinemaResolvedEpisodeStill] = [:]
    @ObservationIgnored private var fetchedSeasons: Set<String> = []
    @ObservationIgnored private var inFlightSeasons: [String: Task<Void, Never>] = [:]
    private init() {}

    static func cacheKey(tmdbId: Int, season: Int, episode: Int) -> String { "\(tmdbId):\(season):\(episode)" }

    func cached(tmdbId: Int, season: Int, episode: Int) -> (stillURL: URL?, episodeName: String?)? {
        guard let hit = entries[Self.cacheKey(tmdbId: tmdbId, season: season, episode: episode)] else { return nil }
        return (hit.stillURL, hit.episodeName)
    }

    @discardableResult
    func resolve(tmdbId: Int, season: Int, episode: Int) async -> (stillURL: URL?, episodeName: String?) {
        guard tmdbId > 0, season >= 0, episode > 0 else { return (nil, nil) }
        let key = Self.cacheKey(tmdbId: tmdbId, season: season, episode: episode)
        if let hit = entries[key] { return (hit.stillURL, hit.episodeName) }
        let seasonKey = "\(tmdbId):\(season)"
        if !fetchedSeasons.contains(seasonKey) {
            if let existing = inFlightSeasons[seasonKey] { await existing.value } else {
                let task = Task { [weak self] in
                    let detail = await TmdbService.shared.fetchTvSeason(tvId: tmdbId, seasonNumber: season)
                    guard let self else { return }
                    for ep in detail?.episodes ?? [] {
                        let clean = ep.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        self.entries[Self.cacheKey(tmdbId: tmdbId, season: ep.seasonNumber, episode: ep.episodeNumber)] =
                            CinemaResolvedEpisodeStill(stillURL: ep.stillURL, episodeName: clean.isEmpty ? nil : clean)
                    }
                    self.fetchedSeasons.insert(seasonKey); self.inFlightSeasons[seasonKey] = nil
                }
                inFlightSeasons[seasonKey] = task; await task.value
            }
        }
        if let hit = entries[key] { return (hit.stillURL, hit.episodeName) }
        entries[key] = CinemaResolvedEpisodeStill(stillURL: nil, episodeName: nil)
        return (nil, nil)
    }
}

// MARK: - Watch Progress Bar

struct CinemaWatchProgressBar: View {
    let positionSec: Double; let durationSec: Double
    var completed: Bool = false; var tint: Color? = nil; var barHeight: CGFloat = 3.5; var showLabels: Bool = true
    private var theme: ThemeEngine { ThemeEngine.shared }

    init(positionSec: Double, durationSec: Double, completed: Bool = false, tint: Color? = nil, barHeight: CGFloat = 3.5, showLabels: Bool = true) {
        self.positionSec = positionSec; self.durationSec = durationSec; self.completed = completed; self.tint = tint; self.barHeight = barHeight; self.showLabels = showLabels
    }

    private var fraction: Double { completed ? 1.0 : (durationSec > 1 ? min(1.0, max(0.04, positionSec / durationSec)) : (positionSec >= 5 ? 0.08 : 0.03)) }

    var body: some View {
        let _ = theme.palette
        let fill = tint ?? (completed ? SemanticPalette.success : theme.accent)
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { p in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.surface2)
                    Capsule().fill(fill).frame(width: min(max(barHeight, p.size.width), max(barHeight, p.size.width * fraction)))
                }
            }.frame(height: barHeight)
            if showLabels {
                HStack(spacing: 8) {
                    Text(CinemaWatchStore.formatMinuteProgress(positionSec: positionSec, durationSec: durationSec, completed: completed))
                        .font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(completed ? SemanticPalette.success : theme.secondaryInk).lineLimit(1)
                    Spacer(minLength: 4)
                    if let rem = CinemaWatchStore.formatRemainingLabel(positionSec: positionSec, durationSec: durationSec, completed: completed) {
                        Text(rem).font(.system(size: 11).monospacedDigit()).foregroundStyle(completed ? SemanticPalette.success : theme.mutedInk).lineLimit(1)
                    }
                }
            }
        }
    }
}

// MARK: - Unified 16:9 Episode-Still Continue Watching Card (Chibi Avatar Badge + Colored Flush Bar + Compact Footer)

struct CinemaPosterHistoryCard: View {
    let row: CinemaWatchProgressRow
    var secondaryRow: CinemaWatchProgressRow? = nil
    var isPartnerRow: Bool = false
    var isLiveNow: Bool = false
    var partnerOverlapRow: CinemaWatchProgressRow? = nil
    var width: CGFloat = 208
    let onPlay: () -> Void
    let onWatchTogether: () -> Void
    var onInfo: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil

    @Environment(AppStore.self) private var store
    private var theme: ThemeEngine { ThemeEngine.shared }
    private var stillCache: CinemaEpisodeStillCache { CinemaEpisodeStillCache.shared }

    init(
        row: CinemaWatchProgressRow,
        secondaryRow: CinemaWatchProgressRow? = nil,
        isPartnerRow: Bool = false,
        isLiveNow: Bool = false,
        partnerOverlapRow: CinemaWatchProgressRow? = nil,
        width: CGFloat = 208,
        onPlay: @escaping () -> Void,
        onWatchTogether: @escaping () -> Void,
        onInfo: (() -> Void)? = nil,
        onRemove: (() -> Void)? = nil
    ) {
        self.row = row; self.secondaryRow = secondaryRow; self.isPartnerRow = isPartnerRow
        self.isLiveNow = isLiveNow; self.partnerOverlapRow = partnerOverlapRow; self.width = width
        self.onPlay = onPlay; self.onWatchTogether = onWatchTogether; self.onInfo = onInfo; self.onRemove = onRemove
    }

    private var stageHeight: CGFloat { (width * 9.0 / 16.0).rounded() }
    private var primaryProfile: CoupleProfile { CoupleProfile(rawValue: row.profile) ?? .savero }
    private var secondaryProfile: CoupleProfile? { secondaryRow.flatMap { CoupleProfile(rawValue: $0.profile) } }
    private var isMine: Bool { primaryProfile == store.activeProfile }
    private var activeTint: Color {
        if isLiveNow { return SemanticPalette.callActiveGreen }
        if row.completed { return SemanticPalette.success }
        return isMine ? theme.accent : theme.secondaryAccent
    }
    private var cachedStill: (stillURL: URL?, episodeName: String?)? { CinemaHistoryHelpers.cachedStill(for: row, cache: stillCache) }
    private var displayURL: URL? { CinemaHistoryHelpers.resolvePosterURL(for: row, cachedStill: cachedStill?.stillURL) }
    private var subtitleText: String {
        if let sec = secondaryRow ?? partnerOverlapRow {
            return "\(sec.profile) · \(CinemaHistoryHelpers.overlapSummary(sec))"
        }
        if let epName = cachedStill?.episodeName, !epName.isEmpty { return epName }
        return CinemaWatchStore.formatRelativeWatchedAt(row.updatedAt) ?? CinemaHistoryHelpers.unitLabel(row)
    }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                Button { Haptics.tap(); onPlay() } label: { posterStage }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.985))
                CinemaFlushProgressBar(
                    fraction: CinemaHistoryHelpers.progressFraction(for: row),
                    tint: activeTint,
                    height: 3.5,
                    trackColor: theme.separator.opacity(0.55)
                )
                cardActionFooter
            }
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.5))

            Button { Haptics.tap(); (onInfo ?? onPlay)() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Text(subtitleText)
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(isLiveNow ? SemanticPalette.callActiveGreen : theme.mutedInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: width, alignment: .leading)
        .task(id: CinemaHistoryHelpers.stillTaskId(for: row)) { await CinemaHistoryHelpers.prefetchStill(for: row, cache: stillCache) }
    }

    private var posterStage: some View {
        ZStack {
            CachedRemoteImage(url: displayURL, maxPixelSize: 480) { $0.resizable().scaledToFill() } placeholder: {
                theme.surface2.overlay(Image(systemName: row.resolvedMediaType == .tv ? "tv" : "film").font(.system(size: 16)).foregroundStyle(theme.mutedInk))
            }
            .frame(width: width, height: stageHeight)
            .contentShape(Rectangle())
            .clipped()
            .animation(.easeOut(duration: 0.20), value: displayURL)

            LinearGradient(
                stops: [.init(color: Color.black.opacity(0.22), location: 0.0), .init(color: .clear, location: 0.36), .init(color: Color.black.opacity(0.76), location: 1.0)],
                startPoint: .top, endPoint: .bottom
            )

            Image(systemName: "play.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .offset(x: 1)
                .frame(width: 36, height: 36)
                .background(Color.black.opacity(0.54), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.80), lineWidth: 1.25))

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 4) {
                    HStack(spacing: 4) {
                        if isLiveNow { Circle().fill(SemanticPalette.callActiveGreen).frame(width: 6, height: 6) }
                        Text(isLiveNow ? "Live" : CinemaHistoryHelpers.shortUnitBadge(row))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                    Spacer(minLength: 4)

                    // Couple Chibi Indicator (Single or Stacked Pair)
                    HStack(spacing: -8) {
                        if let secProf = secondaryProfile {
                            CinemaMiniChibiBadge(
                                profile: secProf,
                                mood: store.latestMood(for: secProf),
                                size: 22,
                                ringColor: secProf == store.activeProfile ? theme.accent : theme.secondaryAccent
                            )
                        }
                        CinemaMiniChibiBadge(
                            profile: primaryProfile,
                            mood: store.latestMood(for: primaryProfile),
                            size: 24,
                            ringColor: activeTint
                        )
                    }
                }
                .padding(7)

                Spacer(minLength: 0)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(CinemaHistoryHelpers.compactMinuteReadout(row))
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 4)
                    if row.completed {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.white.opacity(0.9))
                    } else if let rem = CinemaHistoryHelpers.compactRemainingMinutes(row) {
                        Text(rem).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Color.white.opacity(0.84)).lineLimit(1)
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 5)
            }
        }
        .frame(width: width, height: stageHeight)
        .contentShape(Rectangle())
        .clipped()
    }

    private var cardActionFooter: some View {
        HStack(spacing: 0) {
            Button { Haptics.tap(); (onInfo ?? onPlay)() } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(theme.secondaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.t("Detail & Episode", en: "Details & Episodes"))

            Rectangle().fill(theme.separator.opacity(0.45)).frame(width: 0.5, height: 16)

            Button { Haptics.tap(); onWatchTogether() } label: {
                Image(systemName: "person.2")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.t("Nonton Bareng", en: "Watch Together"))

            if onRemove != nil || onInfo != nil {
                Rectangle().fill(theme.separator.opacity(0.45)).frame(width: 0.5, height: 16)

                Menu {
                    Button { Haptics.tap(); onPlay() } label: {
                        Label(AppStrings.t("Lanjutkan", en: "Resume"), systemImage: "play.fill")
                    }
                    if let onInfo {
                        Button { Haptics.tap(); onInfo() } label: {
                            Label(AppStrings.t("Detail & Episode", en: "Details & Episodes"), systemImage: "info.circle")
                        }
                    }
                    Button { Haptics.tap(); onWatchTogether() } label: {
                        Label(AppStrings.t("Nonton Bareng", en: "Watch Together"), systemImage: "person.2")
                    }
                    if let onRemove {
                        Divider()
                        Button(role: .destructive) { Haptics.tap(); onRemove() } label: {
                            Label(AppStrings.t("Hapus dari Riwayat", en: "Remove from History"), systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(AppStrings.t("Opsi lainnya", en: "More options"))
            }
        }
        .frame(height: 34)
        .background(theme.surface)
    }
}
typealias CinemaHistoryHorizontalCard = CinemaPosterHistoryCard

// MARK: - Flat Compact History Row (/nonton Tray — With Chibi Avatar & Colored Flush Bar)

struct CinemaHistoryCompactRow: View {
    let row: CinemaWatchProgressRow
    var secondaryRow: CinemaWatchProgressRow? = nil
    var isPartnerRow: Bool = false
    var isLiveNow: Bool = false
    let onPlay: () -> Void
    let onWatchTogether: () -> Void
    var onInfo: (() -> Void)? = nil

    @Environment(AppStore.self) private var store
    private var theme: ThemeEngine { ThemeEngine.shared }
    private var stillCache: CinemaEpisodeStillCache { CinemaEpisodeStillCache.shared }

    init(
        row: CinemaWatchProgressRow,
        secondaryRow: CinemaWatchProgressRow? = nil,
        isPartnerRow: Bool = false,
        isLiveNow: Bool = false,
        onPlay: @escaping () -> Void,
        onWatchTogether: @escaping () -> Void,
        onInfo: (() -> Void)? = nil
    ) {
        self.row = row; self.secondaryRow = secondaryRow; self.isPartnerRow = isPartnerRow
        self.isLiveNow = isLiveNow; self.onPlay = onPlay; self.onWatchTogether = onWatchTogether; self.onInfo = onInfo
    }

    var body: some View {
        let _ = theme.palette
        let prof = CoupleProfile(rawValue: row.profile) ?? .savero
        let isMine = prof == store.activeProfile
        let barColor: Color = isLiveNow ? SemanticPalette.callActiveGreen : (row.completed ? SemanticPalette.success : (isMine ? theme.accent : theme.secondaryAccent))
        let thumbURL = CinemaHistoryHelpers.resolvePosterURL(for: row, cachedStill: CinemaHistoryHelpers.cachedStill(for: row, cache: stillCache)?.stillURL)
        let meta = [isLiveNow ? "Live" : prof.rawValue, CinemaHistoryHelpers.compactMinuteReadout(row), isLiveNow ? nil : CinemaWatchStore.formatRelativeWatchedAt(row.updatedAt)].compactMap { $0 }.joined(separator: " · ")

        HStack(spacing: 12) {
            Button { Haptics.tap(); (onInfo ?? onPlay)() } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottom) {
                        CachedRemoteImage(url: thumbURL, maxPixelSize: 240) { $0.resizable().scaledToFill() } placeholder: {
                            theme.surface2.overlay(Image(systemName: row.resolvedMediaType == .tv ? "tv" : "film").font(.system(size: 12)).foregroundStyle(theme.mutedInk))
                        }
                        .frame(width: 96, height: 54)
                        .contentShape(Rectangle())
                        .clipped()

                        VStack(spacing: 0) {
                            HStack(alignment: .top) {
                                Text(CinemaHistoryHelpers.compactTag(row))
                                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4).padding(.vertical, 2)
                                    .background(Color.black.opacity(0.64), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                Spacer(minLength: 0)
                                CinemaMiniChibiBadge(profile: prof, mood: store.latestMood(for: prof), size: 18, ringColor: barColor)
                            }.padding(4)
                            Spacer(minLength: 0)
                            CinemaFlushProgressBar(fraction: CinemaHistoryHelpers.progressFraction(for: row), tint: barColor, height: 3, trackColor: Color.white.opacity(0.28))
                        }
                    }
                    .frame(width: 96, height: 54)
                    .contentShape(Rectangle())
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(meta).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(isLiveNow ? SemanticPalette.callActiveGreen : theme.secondaryInk).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)

            HStack(spacing: 6) {
                Button { Haptics.tap(); onWatchTogether() } label: {
                    Image(systemName: "person.2").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.secondaryInk).frame(width: 30, height: 30)
                }.buttonStyle(CinemaQuietPressStyle(scale: 0.92)).accessibilityLabel(AppStrings.t("Nonton Bareng", en: "Watch Together"))

                Button { Haptics.tap(); onPlay() } label: {
                    Image(systemName: "play.circle").font(.system(size: 26, weight: .light)).foregroundStyle(theme.ink)
                }.buttonStyle(CinemaQuietPressStyle(scale: 0.92)).accessibilityLabel(AppStrings.t("Putar", en: "Play"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .task(id: CinemaHistoryHelpers.stillTaskId(for: row)) { await CinemaHistoryHelpers.prefetchStill(for: row, cache: stillCache) }
    }
}

// MARK: - Netflix iOS Top-Indicator Tab Bar (Figma 77:3002 & Vibecode #114/#117/#118)

struct CinemaNetflixTopTabBar<Tab: Hashable & Identifiable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> String
    @Namespace private var tabNamespace
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(theme.separator.opacity(0.55)).frame(height: 0.5)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(tabs) { tab in
                        let isActive = selection == tab
                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.20)) { selection = tab }
                        } label: {
                            VStack(spacing: 8) {
                                ZStack {
                                    Color.clear.frame(height: 3)
                                    if isActive {
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .fill(theme.accent)
                                            .frame(height: 3)
                                            .matchedGeometryEffect(id: "cinema-top-tab-bar", in: tabNamespace)
                                    }
                                }
                                Text(title(tab))
                                    .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                                    .foregroundStyle(isActive ? theme.ink : theme.mutedInk)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.bottom, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Netflix iOS 16:9 Episode Row (Vibecode #117)

struct CinemaNetflixEpisodeRow: View {
    let episode: TmdbEpisodeItem
    var isCurrent: Bool = false
    var isWatched: Bool = false
    var progressFraction: Double? = nil
    let onPlay: () -> Void
    let onWatchTogether: () -> Void
    var onToggleWatched: (() -> Void)? = nil
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Button { Haptics.tap(); onPlay() } label: {
                    ZStack {
                        CachedRemoteImage(url: episode.stillURL, maxPixelSize: 320) { $0.resizable().scaledToFill() } placeholder: {
                            theme.surface2.overlay(Text("E\(episode.episodeNumber)").font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(theme.mutedInk))
                        }
                        .frame(width: 116, height: 65)
                        .contentShape(Rectangle())
                        .clipped()

                        Color.black.opacity(isCurrent ? 0.22 : 0.16)

                        Image(systemName: isCurrent ? "waveform" : "play.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isCurrent ? theme.accentInk : .white)
                            .offset(x: isCurrent ? 0 : 1)
                            .frame(width: 30, height: 30)
                            .background(isCurrent ? theme.accent : Color.black.opacity(0.56), in: Circle())
                            .overlay(Circle().strokeBorder(isCurrent ? Color.clear : Color.white.opacity(0.82), lineWidth: 1.2))

                        if let frac = progressFraction, frac > 0.02 {
                            VStack {
                                Spacer(minLength: 0)
                                CinemaFlushProgressBar(fraction: frac, tint: theme.accent, height: 3, trackColor: Color.white.opacity(0.28))
                            }
                        }
                    }
                    .frame(width: 116, height: 65)
                    .contentShape(Rectangle())
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(isCurrent ? theme.accent : theme.separator.opacity(0.55), lineWidth: isCurrent ? 1.25 : 0.5))
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.97))

                Button { Haptics.tap(); onPlay() } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(episode.episodeNumber). \(episode.name)")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(isCurrent ? theme.accent : theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if let rt = episode.runtime, rt > 0 {
                            Text("\(rt)m")
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 4) {
                    Button { Haptics.tap(); onWatchTogether() } label: {
                        Image(systemName: "person.2")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                    .accessibilityLabel(AppStrings.t("Nonton Bareng", en: "Watch Together"))

                    if let onToggleWatched {
                        Button { Haptics.selection(); onToggleWatched() } label: {
                            Image(systemName: isWatched ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 17, weight: .regular))
                                .foregroundStyle(isWatched ? theme.accent : theme.mutedInk)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let overview = episode.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !overview.isEmpty {
                Text(overview)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryInk)
                    .lineSpacing(2.5)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Netflix iOS 16:9 Quick Row (My List #165 & Pre-Search #188)

struct CinemaHorizontalQuickRow: View {
    let title: String
    var subtitle: String? = nil
    let imageURL: URL?
    var fallbackIcon: String = "film"
    var trailingBadge: String? = nil
    let onTapRow: () -> Void
    let onPlay: () -> Void
    var onWatchTogether: (() -> Void)? = nil
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 12) {
            Button { Haptics.tap(); onTapRow() } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomLeading) {
                        CachedRemoteImage(url: imageURL, maxPixelSize: 280) { $0.resizable().scaledToFill() } placeholder: {
                            theme.surface2.overlay(Image(systemName: fallbackIcon).font(.system(size: 14)).foregroundStyle(theme.mutedInk))
                        }
                        .frame(width: 108, height: 61)
                        .contentShape(Rectangle())
                        .clipped()

                        if let badge = trailingBadge, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .padding(4)
                        }
                    }
                    .frame(width: 108, height: 61)
                    .contentShape(Rectangle())
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                if let onWatchTogether {
                    Button { Haptics.tap(); onWatchTogether() } label: {
                        Image(systemName: "person.2")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                    .accessibilityLabel(AppStrings.t("Nonton Bareng", en: "Watch Together"))
                }

                Button { Haptics.tap(); onPlay() } label: {
                    Image(systemName: "play.circle")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(theme.ink)
                }
                .buttonStyle(CinemaQuietPressStyle(scale: 0.92))
                .accessibilityLabel(AppStrings.t("Putar", en: "Play"))
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - 2:3 Poster Tile (Hit-Test Bulletproof, Zero Overflow)

struct CinemaPosterGridTile: View {
    let title: String
    let posterURL: URL?
    var fallbackIcon: String = "film"
    var rating: Double? = nil
    var badge: String? = nil
    var showCaptionBelow: Bool = false
    let onTap: () -> Void
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        Button { Haptics.tap(); onTap() } label: {
            VStack(alignment: .leading, spacing: 4) {
                Color.clear
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .overlay {
                        CachedRemoteImage(url: posterURL, maxPixelSize: 320) { $0.resizable().scaledToFill() } placeholder: {
                            theme.surface2.overlay(
                                VStack(spacing: 6) {
                                    Image(systemName: fallbackIcon).font(.system(size: 16)).foregroundStyle(theme.mutedInk)
                                    Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(theme.secondaryInk).multilineTextAlignment(.center).lineLimit(3).padding(.horizontal, 6)
                                }
                            )
                        }
                    }
                    .overlay {
                        VStack {
                            HStack(spacing: 4) {
                                if let badge, !badge.isEmpty {
                                    Text(badge)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(theme.accentInk)
                                        .padding(.horizontal, 5).padding(.vertical, 2)
                                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                                Spacer(minLength: 0)
                                if let r = rating, r > 0 {
                                    Text(String(format: "★ %.1f", r))
                                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5).padding(.vertical, 2)
                                        .background(Color.black.opacity(0.64), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(5)
                    }
                    .contentShape(Rectangle())
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.5), lineWidth: 0.5))

                if showCaptionBelow {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
    }
}

// MARK: - Netflix iOS 3-Column "More Like This" Grid (#118 & #162)

struct CinemaRecommendationGrid: View {
    let items: [CinemaRecommendationItem]
    var isLoading: Bool = false
    let onSelect: (CinemaRecommendationItem) -> Void
    private var theme: ThemeEngine { ThemeEngine.shared }
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let _ = theme.palette
        if items.isEmpty && isLoading {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(0..<9, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.surface2)
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                }
            }
        } else if items.isEmpty {
            Text(AppStrings.t("Belum ada rekomendasi serupa", en: "No similar titles yet"))
                .font(.system(size: 13))
                .foregroundStyle(theme.mutedInk)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(items) { item in
                    CinemaPosterGridTile(
                        title: item.title,
                        posterURL: CinemaHistoryHelpers.resolveImageURL(item.posterURL, tmdbSize: "w342"),
                        fallbackIcon: item.mediaType == .tv ? "tv" : "film",
                        rating: item.rating,
                        badge: nil,
                        showCaptionBelow: false,
                        onTap: { onSelect(item) }
                    )
                }
            }
        }
    }
}

// MARK: - Horizontal 2:3 Poster Recommendations Rail (Cinema Home)

struct CinemaRecommendationRail: View {
    let title: String; let items: [CinemaRecommendationItem]; var isLoading: Bool = false; let onSelect: (CinemaRecommendationItem) -> Void
    private var theme: ThemeEngine { ThemeEngine.shared }

    init(title: String, items: [CinemaRecommendationItem], isLoading: Bool = false, onSelect: @escaping (CinemaRecommendationItem) -> Void) {
        self.title = title; self.items = items; self.isLoading = isLoading; self.onSelect = onSelect
    }

    var body: some View {
        let _ = theme.palette
        if !items.isEmpty || isLoading {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                    if isLoading { ProgressView().controlSize(.mini).tint(theme.mutedInk) }
                    Spacer(minLength: 4)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 8) {
                        if items.isEmpty && isLoading {
                            ForEach(0..<4, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.surface2).frame(width: 106, height: 158)
                            }
                        } else {
                            ForEach(items) { item in
                                CinemaPosterGridTile(
                                    title: item.title,
                                    posterURL: CinemaHistoryHelpers.resolveImageURL(item.posterURL, tmdbSize: "w342"),
                                    fallbackIcon: item.mediaType == .tv ? "tv" : "film",
                                    rating: item.rating,
                                    badge: nil,
                                    showCaptionBelow: true,
                                    onTap: { onSelect(item) }
                                )
                                .frame(width: 106)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Netflix iOS Top 10 Ranked Rail (#015 & Gogoflix Top10Row)

struct CinemaTop10Rail: View {
    let title: String
    let items: [CinemaRecommendationItem]
    var isLoading: Bool = false
    let onSelect: (CinemaRecommendationItem) -> Void
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        if !items.isEmpty || isLoading {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                    if isLoading { ProgressView().controlSize(.mini).tint(theme.mutedInk) }
                    Spacer()
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .bottom, spacing: 12) {
                        if items.isEmpty && isLoading {
                            ForEach(0..<4, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.surface2).frame(width: 120, height: 152)
                            }
                        } else {
                            ForEach(Array(items.prefix(10).enumerated()), id: \.element.id) { idx, item in
                                Button { Haptics.tap(); onSelect(item) } label: {
                                    HStack(alignment: .bottom, spacing: -12) {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                                            .foregroundStyle(theme.mutedInk.opacity(0.45))
                                            .frame(minWidth: idx == 9 ? 54 : 34, alignment: .trailing)
                                            .padding(.bottom, -6)

                                        CachedRemoteImage(url: CinemaHistoryHelpers.resolveImageURL(item.posterURL, tmdbSize: "w342"), maxPixelSize: 280) { $0.resizable().scaledToFill() } placeholder: {
                                            theme.surface2.overlay(Image(systemName: item.mediaType == .tv ? "tv" : "film").foregroundStyle(theme.mutedInk))
                                        }
                                        .frame(width: 100, height: 150)
                                        .contentShape(Rectangle())
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.5))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Netflix iOS Cast & Credits Sheet (#130)

struct CinemaCastCreditsSheet: View {
    let title: String
    let mediaType: CinemaMediaType
    let creator: String?
    let genres: [String]
    let statusText: String?
    let releaseDate: String?
    let durationText: String?
    let cast: [CinemaCastMember]

    @Environment(\.dismiss) private var dismiss
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if !cast.isEmpty {
                        creditGroup(
                            heading: mediaType == .anime ? AppStrings.t("Pengisi Suara", en: "Voice Cast") : AppStrings.t("Pemeran", en: "Cast"),
                            values: cast.map { member in
                                if let role = member.role?.trimmingCharacters(in: .whitespacesAndNewlines), !role.isEmpty {
                                    return "\(member.name) · \(role)"
                                }
                                return member.name
                            }
                        )
                    }
                    if let creator, !creator.isEmpty {
                        creditGroup(
                            heading: mediaType == .movie ? AppStrings.t("Sutradara", en: "Director") : (mediaType == .tv ? AppStrings.t("Kreator", en: "Creator") : "Studio"),
                            values: [creator]
                        )
                    }
                    if !genres.isEmpty { creditGroup(heading: "Genre", values: genres) }
                    let metaValues = [releaseDate, durationText, statusText].compactMap { $0 }.filter { !$0.isEmpty }
                    if !metaValues.isEmpty { creditGroup(heading: AppStrings.t("Detail", en: "Details"), values: metaValues) }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
            .scrollIndicators(.hidden)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Haptics.tap(); dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.ink)
                    }
                }
            }
        }
        .applyAppTheme()
    }

    private func creditGroup(heading: String, values: [String]) -> some View {
        VStack(spacing: 8) {
            Text(heading).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.ink)
            VStack(spacing: 4) {
                ForEach(values, id: \.self) { val in
                    Text(val).font(.system(size: 13.5)).foregroundStyle(theme.secondaryInk).multilineTextAlignment(.center)
                }
            }
        }
    }
}

// MARK: - Shared Flush Bar & Helpers

struct CinemaFlushProgressBar: View {
    let fraction: Double; let tint: Color; let height: CGFloat
    var trackColor: Color = Color.white.opacity(0.28)
    var body: some View {
        GeometryReader { p in
            ZStack(alignment: .leading) {
                Rectangle().fill(trackColor)
                Rectangle().fill(tint).frame(width: min(p.size.width, max(height, p.size.width * fraction)))
            }
        }.frame(height: height)
    }
}

@MainActor
enum CinemaHistoryHelpers {
    static func stillTaskId(for r: CinemaWatchProgressRow) -> String { "\(r.resolvedMediaType.rawValue):\(r.tmdbId ?? 0):\(r.season):\(r.episode)" }
    @MainActor static func cachedStill(for r: CinemaWatchProgressRow, cache: CinemaEpisodeStillCache) -> (stillURL: URL?, episodeName: String?)? { (r.resolvedMediaType == .tv && (r.tmdbId ?? 0) > 0) ? cache.cached(tmdbId: r.tmdbId ?? 0, season: r.season, episode: r.episode) : nil }
    @MainActor static func prefetchStill(for r: CinemaWatchProgressRow, cache: CinemaEpisodeStillCache) async { if r.resolvedMediaType == .tv, let id = r.tmdbId, id > 0 { await cache.resolve(tmdbId: id, season: r.season, episode: r.episode) } }
    static func resolvePosterURL(for r: CinemaWatchProgressRow, cachedStill: URL?) -> URL? { cachedStill ?? CinemaPlaybackItem.fromProgressRow(r).resolvedBackdropURL ?? CinemaPlaybackItem.fromProgressRow(r).resolvedPosterURL }
    static func progressFraction(for r: CinemaWatchProgressRow) -> Double { r.completed ? 1.0 : (r.durationSec > 1 ? min(1.0, max(0.04, r.positionSec / r.durationSec)) : (r.positionSec >= 5 ? 0.10 : 0.04)) }
    @MainActor static func barTint(for r: CinemaWatchProgressRow, isLiveNow: Bool, theme: ThemeEngine) -> Color { isLiveNow ? SemanticPalette.callActiveGreen : (r.completed ? SemanticPalette.success : theme.accent) }
    static func unitLabel(_ r: CinemaWatchProgressRow) -> String { r.resolvedMediaType == .tv ? "S\(r.season) E\(r.episode)" : (r.resolvedMediaType == .anime ? "Ep \(r.episode) \((r.animeAudio ?? "sub").uppercased())" : AppStrings.t("Film", en: "Movie")) }
    static func shortUnitBadge(_ r: CinemaWatchProgressRow) -> String { r.resolvedMediaType == .tv ? "S\(r.season) E\(r.episode)" : (r.resolvedMediaType == .anime ? "Ep \(r.episode)" : AppStrings.t("Film", en: "Movie")) }
    static func compactTag(_ r: CinemaWatchProgressRow) -> String { r.resolvedMediaType == .tv ? "S\(r.season)E\(r.episode)" : (r.resolvedMediaType == .anime ? "E\(r.episode)" : AppStrings.t("Film", en: "Movie")) }
    static func compactMinuteReadout(_ r: CinemaWatchProgressRow) -> String {
        if r.completed { return AppStrings.t("Selesai", en: "Finished") }
        if r.durationSec > 1 { return "\(CinemaWatchStore.formatTimestamp(r.positionSec)) / \(CinemaWatchStore.formatTimestamp(r.durationSec))" }
        return r.positionSec >= 5 ? CinemaWatchStore.formatTimestamp(r.positionSec) : AppStrings.t("Baru mulai", en: "Started")
    }
    static func compactRemainingMinutes(_ r: CinemaWatchProgressRow) -> String? { guard !r.completed, r.durationSec > 60 else { return nil }; return "\(max(1, Int(ceil((r.durationSec - r.positionSec) / 60.0))))m" }
    static func overlapSummary(_ r: CinemaWatchProgressRow) -> String {
        if r.completed { return AppStrings.t("Selesai", en: "Finished") }
        let t = r.positionSec >= 5 ? CinemaWatchStore.formatTimestamp(r.positionSec) : nil
        return r.resolvedMediaType == .tv ? (t.map { "S\(r.season)E\(r.episode) · \($0)" } ?? "S\(r.season)E\(r.episode)") : (r.resolvedMediaType == .anime ? (t.map { "Ep \(r.episode) · \($0)" } ?? "Ep \(r.episode)") : (t ?? AppStrings.t("Baru mulai", en: "Started")))
    }
    static func resolveImageURL(_ raw: String?, tmdbSize: String) -> URL? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.hasPrefix("http://") || s.hasPrefix("https://") {
            guard let url = URL(string: s) else { return nil }
            // Rewrite existing full TMDB URLs (e.g. stored `w500` or `original`) to the requested compact size tier!
            if url.host?.lowercased() == "image.tmdb.org", url.path.hasPrefix("/t/p/") {
                let rest = url.path.dropFirst("/t/p/".count)
                if let slashIdx = rest.firstIndex(of: "/") {
                    let filePart = String(rest[slashIdx...])
                    return URL(string: "https://image.tmdb.org/t/p/\(tmdbSize)\(filePart)") ?? url
                }
            }
            return url
        }
        return s.hasPrefix("/") ? URL(string: "https://image.tmdb.org/t/p/\(tmdbSize)\(s)") : nil
    }
    static func detailTarget(from row: CinemaWatchProgressRow) -> CinemaDetailTarget {
        CinemaDetailTarget(
            mediaType: row.resolvedMediaType,
            tmdbId: row.tmdbId,
            malId: row.malId,
            title: row.title,
            posterURL: row.posterPath
        )
    }
}
