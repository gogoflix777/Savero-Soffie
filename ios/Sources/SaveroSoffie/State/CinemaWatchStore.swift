import Foundation
import Observation
import SwiftUI

// MARK: - Thermal-Safe Finite Floating Reaction & Playback Conversions

struct CinemaFloatingReaction: Identifiable, Equatable, Sendable {
    let id: UUID; let emoji: String; let senderProfile: String
    let horizontalFraction: CGFloat; let createdAt: Date

    init(id: UUID = UUID(), emoji: String, senderProfile: String, horizontalFraction: CGFloat = CGFloat.random(in: 0.16...0.84), createdAt: Date = Date()) {
        self.id = id; self.emoji = emoji; self.senderProfile = senderProfile
        self.horizontalFraction = horizontalFraction; self.createdAt = createdAt
    }
}

extension CinemaPlaybackItem {
    static func fromProgressRow(_ r: CinemaWatchProgressRow) -> CinemaPlaybackItem {
        CinemaPlaybackItem(mediaType: r.resolvedMediaType, tmdbId: r.tmdbId, imdbId: r.imdbId, malId: r.malId, title: r.title, posterPath: r.posterPath, season: r.season, episode: r.episode, animeAudio: r.animeAudio.flatMap(AnimeAudioTrack.init(rawValue:)), startAtSeconds: r.completed ? 0 : r.positionSec)
    }
    static func fromSessionRow(_ r: CinemaWatchSessionRow) -> CinemaPlaybackItem {
        CinemaPlaybackItem(mediaType: CinemaMediaType(rawValue: r.mediaType) ?? .movie, tmdbId: r.tmdbId, imdbId: r.imdbId, malId: r.malId, title: r.title, posterPath: r.posterPath, season: r.season, episode: r.episode, animeAudio: r.animeAudio.flatMap(AnimeAudioTrack.init(rawValue:)), startAtSeconds: r.positionSec)
    }
    static func fromPacket(_ p: WatchTogetherPacket) -> CinemaPlaybackItem {
        CinemaPlaybackItem(mediaType: CinemaMediaType(rawValue: p.mediaType) ?? .movie, tmdbId: p.tmdbId, imdbId: p.imdbId, malId: p.malId, title: p.title, posterPath: p.posterPath, season: p.season, episode: p.episode, animeAudio: p.animeAudio.flatMap(AnimeAudioTrack.init(rawValue:)), startAtSeconds: p.positionSec)
    }
}

// MARK: - Cinema Watch Store (Solo, Watch Together Sync & In-Call Auto-Together)

@MainActor
@Observable
final class CinemaWatchStore {
    static let shared = CinemaWatchStore()

    // External Integration Callbacks (Wired by RootView & RealtimeCoordinator)
    @ObservationIgnored var activeProfileProvider: (() -> CoupleProfile)?
    @ObservationIgnored var onBroadcastSync: ((WatchTogetherPacket) -> Void)?
    @ObservationIgnored var onBroadcastPresence: ((CinemaWatchPresencePacket) -> Void)?
    @ObservationIgnored var onBroadcastDanmaku: ((CinemaDanmakuRow) -> Void)?
    @ObservationIgnored var onBroadcastDanmakuDelete: ((String) -> Void)?
    @ObservationIgnored var onBroadcastDanmakuClear: ((String, String, String, Int, Int) -> Void)?
    @ObservationIgnored var onBroadcastDanmakuPin: ((String, Bool) -> Void)?
    @ObservationIgnored var onSendWatchInviteToChat: ((CinemaPlaybackItem, String, EmbedProviderID) async -> Void)?
    @ObservationIgnored var onShareTitleToChat: ((CinemaDetailTarget) async -> Bool)?
    @ObservationIgnored var onRequestPartnerVoiceCall: (() -> Void)?
    @ObservationIgnored var onMinimizeActiveCall: (() -> Void)?
    @ObservationIgnored var onShowGlobalBanner: ((String) -> Void)?

    // Live State
    var isPlayerPresented = false; var isMinimized = false; var activeItem: CinemaPlaybackItem? = nil
    var activeProvider: EmbedProviderID = .vidfast; var embedWaveServer: EmbedWaveServer = .nxsha
    var vidSrcMirrorIndex = 0; var currentEmbedURL: URL? = nil
    var webController = CinemaWebViewController()
    var isWatchTogetherActive = false; var activeSessionId: String? = nil; var isPartnerCallActive = false
    var localPositionSec: Double = 0; var localDurationSec: Double = 0; var localIsPlaying = true
    var isVideoElementReady = false; var isBuffering = false
    var playbackRate: Double = 1.0; var isTemp2xActive = false
    var isAspectFill = false; var showWebControlsFallback = false
    var availableSubtitles: [CinemaMediaTrackOption] = []; var selectedSubtitleIndex: Int = -1
    var externalSubtitles: [CinemaExternalSubtitleTrack] = []; var activeExternalSubtitleId: String? = nil
    var isLoadingExternalSubtitles = false; var subtitleOffsetSec: Double = 0.0
    var subtitlePreference: CinemaSubtitlePreference = CinemaSubtitlePreference.load()
    var availableAudioTracks: [CinemaMediaTrackOption] = []; var selectedAudioIndex: Int = 0
    var availableQualities: [CinemaVideoQualityOption] = CinemaVideoQualityOption.fallbackPresets
    var preferredQualityHeight: Int = CinemaQualityPreferenceStore.loadPreferredHeight()
    var detectedVideoHeight: Int = 0
    var activeSubtitleCue: String = ""
    var subtitleStyle: CinemaSubtitleStyle = CinemaSubtitleStyle.load()
    var sleepTimerMinutes: Int? = nil; var sleepTimerEndOfEpisode = false; var sleepTimerRemainingSec: Int = 0
    var showNextEpisodePrompt = false
    var partnerPresence: CinemaWatchPresencePacket? = nil
    var watchProgressList: [CinemaWatchProgressRow] = []
    var latestComments: [CinemaCommentRow] = []
    var recentlyAddedMovies: [CinemaRecentlyAddedRow] = []
    var recentlyAddedSeries: [CinemaRecentlyAddedRow] = []
    var theatricalIDByTmdb: [Int: CinemaTheatricalEntry] = [:]
    var activeCloudSubSync: CinemaSubtitleSyncRecord? = nil
    var commentsByTargetKey: [String: [CinemaCommentRow]] = [:]
    var danmakuMessages: [CinemaDanmakuRow] = []
    var liveChatEnabled: Bool = {
        if UserDefaults.standard.object(forKey: "savero_cinema_lc_enabled_v12") == nil { return true }
        return UserDefaults.standard.bool(forKey: "savero_cinema_lc_enabled_v12")
    }()
    var liveChatAnchor: LiveChatAnchor = {
        if let raw = UserDefaults.standard.string(forKey: "savero_cinema_lc_anchor_v12"),
           let parsed = LiveChatAnchor(rawValue: raw) {
            return parsed
        }
        return .right
    }()
    var liveChatShowTimestampsInReplay: Bool = {
        UserDefaults.standard.bool(forKey: "savero_cinema_lc_ts_replay_v12")
    }()
    var liveChatColorSeed: UInt64 = UInt64.random(in: 1...UInt64.max)
    var liveChatReplyTarget: CinemaDanmakuRow? = nil
    var liveChatMode: LiveChatDisplayMode = {
        if let raw = UserDefaults.standard.string(forKey: "savero_cinema_lc_mode_v1"),
           let parsed = LiveChatDisplayMode(rawValue: raw) {
            return parsed
        }
        if UserDefaults.standard.object(forKey: "savero_cinema_danmaku_enabled_v1") != nil {
            return UserDefaults.standard.bool(forKey: "savero_cinema_danmaku_enabled_v1") ? .both : .off
        }
        return .both
    }()
    var liveChatScope: LiveChatHistoryScope = .replaySynced
    var liveChatAuthorFilter: LiveChatAuthorFilter = {
        if let raw = UserDefaults.standard.string(forKey: "savero_cinema_lc_author_v1"),
           let parsed = LiveChatAuthorFilter(rawValue: raw) {
            return parsed
        }
        return .all
    }()
    var liveChatOpacityPct: Int = {
        let v = UserDefaults.standard.integer(forKey: "savero_cinema_lc_opacity_v1")
        return (35...100).contains(v) ? v : 72
    }()
    var liveChatSpeedSec: Double = {
        let v = UserDefaults.standard.double(forKey: "savero_cinema_lc_speed_v1")
        return (5.0...14.0).contains(v) ? v : 9.0
    }()
    var liveChatAutoScroll: Bool = {
        if UserDefaults.standard.object(forKey: "savero_cinema_lc_autoscroll_v1") == nil { return true }
        return UserDefaults.standard.bool(forKey: "savero_cinema_lc_autoscroll_v1")
    }()
    var liveChatSessionStartIso: String = ISO8601Cache.nowString()
    var isDanmakuEnabled: Bool = {
        if let raw = UserDefaults.standard.string(forKey: "savero_cinema_lc_mode_v1"),
           let parsed = LiveChatDisplayMode(rawValue: raw) {
            return parsed.showsFloating
        }
        if UserDefaults.standard.object(forKey: "savero_cinema_danmaku_enabled_v1") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "savero_cinema_danmaku_enabled_v1")
    }()
    var vidFastAvailable: Bool? = nil; var floatingReactions: [CinemaFloatingReaction] = []
    var statusToast: String? = nil; var nextEpisodeHint: (season: Int, episode: Int)? = nil

    // Desktop-Parity Player & Metadata State (Skip Intro/Credits, Double Sub, AI Sync, Picture/Audio, Show Themes, Critic Reviews, Anime Filler, Watch Party)
    var providerBlockedMessage: String? = nil
    var needsUserTapToStart = false
    var activeEpisodeStillURL: URL? = nil
    var capturedHlsStream: CinemaHlsCapturedStream? = nil
    var startupSlowWarning = false
    var bufferingSlowWarning = false
    var skipSegments: MediaSkipSegments = .empty
    var activeSkipPrompt: ActiveSkipPrompt? = nil
    var autoSkipIntro: Bool = UserDefaults.standard.bool(forKey: "savero_cinema_autoskip_intro_v1")
    var autoNextEpisode: Bool = {
        if UserDefaults.standard.object(forKey: "savero_cinema_autonext_v1") == nil { return true }
        return UserDefaults.standard.bool(forKey: "savero_cinema_autonext_v1")
    }()
    var autoNextCountdownSec: Int? = nil
    var secondaryExternalSubtitleId: String? = nil
    var activeSecondarySubtitleCue: String = ""
    var secondarySubtitlePosition: SecondarySubtitlePosition = {
        if let raw = UserDefaults.standard.string(forKey: "savero_cinema_sub2_pos_v1"),
           let parsed = SecondarySubtitlePosition(rawValue: raw) {
            return parsed
        }
        return .topCenter
    }()
    var isAISyncBusy = false
    var aiSyncPct: Int = 0
    var aiSyncStatus: String = ""
    var aiSyncDetectedLang: String? = nil
    var aiSyncLocked = false
    var isTranslatingSubtitles = false
    var isSubtitleTranslatedToID = false
    var pictureAudioConfig: PlayerPictureAudioConfig = PlayerPictureAudioConfig.load()
    var activeShowTheme: ShowThemeKind? = nil
    var hogwartsHouse: HogwartsHouse = HogwartsHouse.load()
    var criticReviewsByKey: [String: CinemaCriticReviews] = [:]
    var loadingCriticKeys: Set<String> = []
    var animeFillerByTmdb: [Int: CinemaAnimeFillerData] = [:]
    var loadingAnimeFillerTmdbs: Set<Int> = []
    var hideAnimeFiller: Bool = UserDefaults.standard.bool(forKey: "savero_cinema_hide_filler_v1")
    var autoSkipAnimeFiller: Bool = UserDefaults.standard.bool(forKey: "savero_cinema_autoskip_filler_v1")
    var watchPartyAutoWaitBuffering: Bool = {
        if UserDefaults.standard.object(forKey: "savero_cinema_wp_autowait_v1") == nil { return true }
        return UserDefaults.standard.bool(forKey: "savero_cinema_wp_autowait_v1")
    }()
    var partnerBufferingName: String? = nil
    var watchPartyInviteBanner: WatchTogetherPacket? = nil
    var watchPartyRttMs: Int? = nil

    // Internal Throttling & Anti-Echo Guards
    @ObservationIgnored private var isApplyingRemoteSync = false
    @ObservationIgnored private var awaitingInitialRemotePlayback = false
    @ObservationIgnored private var remoteSyncGuardTask: Task<Void, Never>?
    @ObservationIgnored private var availabilityTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTimerTask: Task<Void, Never>?
    @ObservationIgnored private var externalSubtitleFetchTask: Task<Void, Never>?
    @ObservationIgnored private var externalSubtitleLoadTask: Task<Void, Never>?
    @ObservationIgnored private var externalSubtitleClockTask: Task<Void, Never>?
    @ObservationIgnored private var externalSubtitleFallbackTask: Task<Void, Never>?
    @ObservationIgnored private var webSubtitleWatchdogTask: Task<Void, Never>?
    @ObservationIgnored private var subtitleSyncSaveTask: Task<Void, Never>?
    @ObservationIgnored private var closeCleanupTask: Task<Void, Never>?
    @ObservationIgnored private var lastWebSubtitleCueAt: Date? = nil
    @ObservationIgnored var externalSubtitleCues: [CinemaSubtitleCue] = []
    @ObservationIgnored var secondarySubtitleCues: [CinemaSubtitleCue] = []
    @ObservationIgnored var skipSegmentsTask: Task<Void, Never>?
    @ObservationIgnored var autoNextCountdownTask: Task<Void, Never>?
    @ObservationIgnored var startupWatchdogTask: Task<Void, Never>?
    @ObservationIgnored var bufferingWatchdogTask: Task<Void, Never>?
    @ObservationIgnored var secondarySubtitleLoadTask: Task<Void, Never>?
    @ObservationIgnored var aiSyncTask: Task<Void, Never>?
    @ObservationIgnored var inviteBannerTask: Task<Void, Never>?
    @ObservationIgnored var episodeStillTask: Task<Void, Never>?
    @ObservationIgnored var didAutoSkipIntroForCurrent = false
    @ObservationIgnored var didAutoWaitPauseForPartner = false
    @ObservationIgnored var lastSentBufferingState = false
    @ObservationIgnored private var userManuallyDisabledSubtitles = false
    @ObservationIgnored private var didPrewarmPlayback = false
    @ObservationIgnored private var appliedQualityForCurrentLoad = false
    @ObservationIgnored private var lastPositionAnchorAt: Date = Date()
    @ObservationIgnored private var rateBeforeTemp2x: Double = 1.0
    @ObservationIgnored var dismissedNextEpForCurrent = false
    @ObservationIgnored private var lastProgressSaveAt: Date = .distantPast
    @ObservationIgnored private var lastPresenceBroadcastAt: Date = .distantPast
    @ObservationIgnored private var lastRemotePositionSec: Double = 0
    @ObservationIgnored private var lastRemoteAnchorMs: Double = 0
    @ObservationIgnored private var lastRemoteIsPlaying = true

    private init() {
        userManuallyDisabledSubtitles = subtitlePreference.isDisabled
        webController.onBridgeEvent = { [weak self] event in self?.handleBridgeEvent(event) }
        webController.onLoadFinished = { [weak self] in self?.handleWebViewLoadFinished() }
    }

    /// Pre-compiles WKContentRuleList + warms TLS/DNS connections to primary embed & subtitle hosts so Play starts fast on iPhone XR.
    func prewarmForFastPlayback() {
        CinemaEmbedWebView.prewarmContentRuleList()
        guard !didPrewarmPlayback else { return }
        didPrewarmPlayback = true
        let warmURLs = [
            "https://player.vidfast.vc/favicon.ico",
            "https://vidcore.to/favicon.ico",
            "https://opensubtitles-v3.strem.io/manifest.json"
        ].compactMap(URL.init(string:))
        Task.detached(priority: .utility) {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 4
            let session = URLSession(configuration: cfg)
            for u in warmURLs {
                var req = URLRequest(url: u)
                req.httpMethod = "HEAD"
                _ = try? await session.data(for: req)
            }
            session.finishTasksAndInvalidate()
        }
    }

    // MARK: - Derived Helpers & Progress CRUD

    var currentProfile: CoupleProfile { activeProfileProvider?() ?? .savero }
    var myWatchHistory: [CinemaWatchProgressRow] { watchProgressList.filter { $0.profile == currentProfile.rawValue } }
    var partnerWatchHistory: [CinemaWatchProgressRow] { watchProgressList.filter { $0.profile == currentProfile.partner.rawValue } }
    var partnerLatestWatched: CinemaWatchProgressRow? { partnerWatchHistory.first }
    var continueWatchingMine: [CinemaWatchProgressRow] { myWatchHistory.filter { !$0.completed } }

    func myProgress(for externalId: String, mediaType: CinemaMediaType) -> CinemaWatchProgressRow? {
        watchProgressList.first { $0.profile == currentProfile.rawValue && $0.externalId == externalId && $0.mediaType == mediaType.rawValue }
    }
    func partnerProgress(for externalId: String, mediaType: CinemaMediaType) -> CinemaWatchProgressRow? {
        watchProgressList.first { $0.profile == currentProfile.partner.rawValue && $0.externalId == externalId && $0.mediaType == mediaType.rawValue }
    }

    var partnerLiveTimestampSec: Double? {
        let nowMs = Date().timeIntervalSince1970 * 1000
        if let p = partnerPresence, (nowMs - p.updatedAtMs) / 1000.0 < 600 {
            let age = (nowMs - p.updatedAtMs) / 1000.0
            return max(0, p.positionSec + (p.isPlaying ? max(0, min(10.0, age)) : 0))
        }
        if isWatchTogetherActive && lastRemoteAnchorMs > 0 {
            let age = (nowMs - lastRemoteAnchorMs) / 1000.0
            if age < 600 { return max(0, lastRemotePositionSec + (lastRemoteIsPlaying ? max(0, min(10.0, age)) : 0)) }
        }
        return nil
    }

    static func formatTimestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    static func formatMinuteProgress(positionSec: Double, durationSec: Double, completed: Bool) -> String {
        if completed {
            return durationSec > 60
                ? "\(AppStrings.t("Selesai", en: "Finished")) · \(formatTimestamp(durationSec))"
                : AppStrings.t("Selesai", en: "Finished")
        }
        if durationSec > 1 {
            return "\(formatTimestamp(positionSec)) / \(formatTimestamp(durationSec))"
        }
        if positionSec >= 5 {
            return AppStrings.t("Menit \(formatTimestamp(positionSec))", en: "At \(formatTimestamp(positionSec))")
        }
        return AppStrings.t("Baru mulai", en: "Just started")
    }

    static func formatRemainingLabel(positionSec: Double, durationSec: Double, completed: Bool) -> String? {
        if completed { return "100%" }
        guard durationSec > 60 else { return nil }
        let rem = max(1, Int(ceil((durationSec - positionSec) / 60.0)))
        let pct = Int((min(1, max(0, positionSec / durationSec)) * 100).rounded())
        return AppStrings.t("Sisa \(rem)m · \(pct)%", en: "\(rem)m left · \(pct)%")
    }

    static func formatRelativeWatchedAt(_ isoString: String?) -> String? {
        guard let raw = isoString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let date = ISO8601Cache.date(from: raw) else {
            return nil
        }
        let elapsed = max(0, Date().timeIntervalSince(date))
        if elapsed < 60 { return AppStrings.t("Baru saja", en: "Just now") }
        let minutes = Int(elapsed / 60)
        if minutes < 60 { return AppStrings.t("\(minutes)m lalu", en: "\(minutes)m ago") }
        let hours = Int(elapsed / 3600)
        if hours < 24 { return AppStrings.t("\(hours)j lalu", en: "\(hours)h ago") }
        let days = Int(elapsed / 86_400)
        if days == 1 { return AppStrings.t("Kemarin", en: "Yesterday") }
        return AppStrings.t("\(days)h lalu", en: "\(days)d ago")
    }

    func loadWatchProgress() async {
        if let rows = try? await SupabaseService.shared.loadCinemaWatchProgress(limit: 40) { watchProgressList = rows }
    }
    func removeWatchProgress(_ row: CinemaWatchProgressRow) async {
        watchProgressList.removeAll { $0.id == row.id }
        try? await SupabaseService.shared.deleteCinemaWatchProgress(profile: row.profile, mediaType: row.mediaType, externalId: row.externalId)
    }

    // MARK: - Unified Continue Watching (1 Merged Row for Savero & Soffie with Chibi Badges)

    func unifiedContinueWatching(filter: CoupleProfile? = nil) -> [CinemaUnifiedContinueItem] {
        var allRows = watchProgressList
        if let live = partnerPresence {
            let ageSec = (Date().timeIntervalSince1970 * 1000 - live.updatedAtMs) / 1000.0
            if ageSec >= -5 && ageSec < 600 {
                let livePos = partnerLiveTimestampSec ?? live.positionSec
                if let idx = allRows.firstIndex(where: { $0.profile == live.profile && $0.externalId == live.externalId && $0.mediaType == live.mediaType }) {
                    var updated = allRows[idx]
                    updated.positionSec = max(updated.positionSec, livePos)
                    updated.season = live.season; updated.episode = live.episode; updated.providerId = live.providerId
                    updated.updatedAt = ISO8601Cache.nowString()
                    allRows[idx] = updated
                } else {
                    let tmdbId = live.externalId.hasPrefix("tmdb:") ? Int(live.externalId.dropFirst(5)) : nil
                    let imdbId = live.externalId.hasPrefix("imdb:") ? String(live.externalId.dropFirst(5)) : nil
                    let malId = live.externalId.hasPrefix("mal:") ? Int(live.externalId.dropFirst(4)) : nil
                    allRows.insert(CinemaWatchProgressRow(
                        id: "live:\(live.profile):\(live.mediaType):\(live.externalId)",
                        profile: live.profile, mediaType: live.mediaType, externalId: live.externalId,
                        tmdbId: tmdbId, imdbId: imdbId, malId: malId, title: live.title, posterPath: nil,
                        season: live.season, episode: live.episode, animeAudio: nil, providerId: live.providerId,
                        positionSec: livePos, durationSec: 0, completed: false, updatedAt: ISO8601Cache.nowString()
                    ), at: 0)
                }
            }
        }

        let filtered = filter.map { prof in allRows.filter { $0.profile == prof.rawValue } } ?? allRows
        var grouped: [String: (savero: CinemaWatchProgressRow?, soffie: CinemaWatchProgressRow?, latestDate: Date)] = [:]
        var orderKeys: [String] = []
        for row in filtered {
            let key = "\(row.mediaType):\(row.externalId)"
            let rowDate = row.updatedAt.flatMap { ISO8601Cache.date(from: $0) } ?? .distantPast
            if grouped[key] == nil { orderKeys.append(key) }
            var bucket = grouped[key] ?? (nil, nil, .distantPast)
            if row.profile == CoupleProfile.savero.rawValue {
                if bucket.savero == nil { bucket.savero = row }
            } else {
                if bucket.soffie == nil { bucket.soffie = row }
            }
            if rowDate > bucket.latestDate { bucket.latestDate = rowDate }
            grouped[key] = bucket
        }

        let partnerLiveKey: String? = {
            guard let live = partnerPresence, live.isPlaying else { return nil }
            let ageSec = (Date().timeIntervalSince1970 * 1000 - live.updatedAtMs) / 1000.0
            return (ageSec >= -5 && ageSec < 600) ? "\(live.mediaType):\(live.externalId)" : nil
        }()

        let me = currentProfile
        return orderKeys.compactMap { key -> (CinemaUnifiedContinueItem, Date)? in
            guard let b = grouped[key] else { return nil }
            let isLive = (partnerLiveKey == key)
            let primary: CinemaWatchProgressRow?
            if let filter {
                primary = (filter == .savero) ? b.savero : b.soffie
            } else if isLive {
                primary = (me.partner == .savero) ? (b.savero ?? b.soffie) : (b.soffie ?? b.savero)
            } else {
                let sDate = b.savero?.updatedAt.flatMap { ISO8601Cache.date(from: $0) } ?? .distantPast
                let fDate = b.soffie?.updatedAt.flatMap { ISO8601Cache.date(from: $0) } ?? .distantPast
                primary = (sDate >= fDate) ? (b.savero ?? b.soffie) : (b.soffie ?? b.savero)
            }
            guard let primary else { return nil }
            return (
                CinemaUnifiedContinueItem(id: key, primaryRow: primary, saveroRow: b.savero, soffieRow: b.soffie, isPartnerLive: isLive),
                isLive ? Date() : b.latestDate
            )
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }

    // MARK: - Cinema Comments CRUD & Share Title to Chat

    static func commentTargetKey(mediaType: CinemaMediaType, externalId: String) -> String {
        "\(mediaType.rawValue):\(externalId)"
    }

    func comments(for mediaType: CinemaMediaType, externalId: String) -> [CinemaCommentRow] {
        commentsByTargetKey[Self.commentTargetKey(mediaType: mediaType, externalId: externalId)] ?? []
    }

    func loadLatestComments() async {
        if let rows = try? await SupabaseService.shared.loadLatestCinemaComments(limit: 24) {
            latestComments = rows
        }
    }

    func loadRecentlyAddedAndTheatrical() async {
        async let recentTask = try? SupabaseService.shared.loadCinemaRecentlyAdded()
        async let theatricalTask = try? SupabaseService.shared.loadCinemaTheatricalID()
        let (recent, theatrical) = await (recentTask, theatricalTask)
        if let recent {
            if !recent.movies.isEmpty { recentlyAddedMovies = recent.movies }
            if !recent.series.isEmpty { recentlyAddedSeries = recent.series }
        }
        if let theatrical, !theatrical.isEmpty {
            theatricalIDByTmdb = Dictionary(uniqueKeysWithValues: theatrical.map { ($0.tmdbId, $0) })
        }
    }

    func theatricalEntry(forTmdbId tmdbId: Int?) -> CinemaTheatricalEntry? {
        guard let tid = tmdbId, tid > 0 else { return nil }
        return theatricalIDByTmdb[tid]
    }

    func isLikelyCam(tmdbId: Int?, qualityHint: String?) -> Bool {
        if let q = qualityHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), q.contains("cam") {
            return true
        }
        if let entry = theatricalEntry(forTmdbId: tmdbId) {
            return entry.likelyCam || entry.qualityLabel.lowercased().contains("cam")
        }
        if let tid = tmdbId, tid > 0,
           let recent = recentlyAddedMovies.first(where: { $0.tmdbId == tid }),
           recent.isExplicitCam {
            return true
        }
        return false
    }

    func loadComments(mediaType: CinemaMediaType, externalId: String) async {
        let key = Self.commentTargetKey(mediaType: mediaType, externalId: externalId)
        if let rows = try? await SupabaseService.shared.loadCinemaComments(mediaType: mediaType.rawValue, externalId: externalId, limit: 40) {
            commentsByTargetKey[key] = rows
        }
    }

    @discardableResult
    func postComment(
        mediaType: CinemaMediaType,
        externalId: String,
        tmdbId: Int?,
        malId: Int?,
        title: String,
        posterPath: String?,
        backdropPath: String?,
        season: Int?,
        episode: Int?,
        body: String,
        videoTimeSec: Double? = nil,
        canonicalTimeSec: Double? = nil
    ) async -> Bool {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let resolvedCanon = canonicalTimeSec ?? videoTimeSec.map { CinemaLiveChatEngine.videoToCanonical($0, subOffset: subtitleOffsetSec) }
        do {
            let inserted = try await SupabaseService.shared.insertCinemaComment(
                profile: currentProfile,
                mediaType: mediaType,
                externalId: externalId,
                tmdbId: tmdbId,
                malId: malId,
                title: title,
                posterPath: posterPath,
                backdropPath: backdropPath,
                season: season,
                episode: episode,
                body: trimmed,
                videoTimeSec: videoTimeSec,
                canonicalTimeSec: resolvedCanon
            )
            let key = Self.commentTargetKey(mediaType: mediaType, externalId: externalId)
            var list = commentsByTargetKey[key] ?? []
            list.removeAll { $0.id == inserted.id }
            list.insert(inserted, at: 0)
            commentsByTargetKey[key] = list

            latestComments.removeAll { $0.id == inserted.id }
            latestComments.insert(inserted, at: 0)
            Haptics.success()
            return true
        } catch {
            onShowGlobalBanner?(AppStrings.t("Komentar gagal dikirim", en: "Failed to post comment"))
            return false
        }
    }

    func deleteComment(_ comment: CinemaCommentRow) async {
        let key = Self.commentTargetKey(mediaType: comment.resolvedMediaType, externalId: comment.externalId)
        commentsByTargetKey[key]?.removeAll { $0.id == comment.id }
        latestComments.removeAll { $0.id == comment.id }
        try? await SupabaseService.shared.deleteCinemaComment(id: comment.id)
        Haptics.tap()
    }

    func shareTitleToChat(_ target: CinemaDetailTarget) async -> Bool {
        guard let handler = onShareTitleToChat else {
            onShowGlobalBanner?(AppStrings.t("Gagal mengirim ke chat", en: "Failed to share to chat"))
            return false
        }
        let ok = await handler(target)
        if ok {
            Haptics.success()
            onShowGlobalBanner?(AppStrings.t("Judul dikirim ke chat pasangan", en: "Title shared to couple chat"))
        } else {
            onShowGlobalBanner?(AppStrings.t("Gagal mengirim ke chat", en: "Failed to share to chat"))
        }
        return ok
    }

    // MARK: - Core Playback Actions

    func playFromHistory(_ row: CinemaWatchProgressRow, watchTogether: Bool = false, sendChatInvite: Bool = false) {
        let item = CinemaPlaybackItem.fromProgressRow(row)
        let isPartnerRow = row.profile != currentProfile.rawValue
        if watchTogether {
            let preferred: EmbedProviderID? = (row.resolvedProvider.capability == .twoWayLiveSync || item.mediaType == .anime) ? row.resolvedProvider : nil
            startWatchTogether(item, preferredProvider: preferred, fromActiveCall: isPartnerCallActive, sendChatInvite: sendChatInvite)
        } else {
            let preferred: EmbedProviderID? = (isPartnerRow && item.startAtSeconds >= 5 && row.resolvedProvider.capability == .roomStateOnly) ? nil : row.resolvedProvider
            playSolo(item, preferredProvider: preferred)
        }
    }

    func playSolo(_ item: CinemaPlaybackItem, preferredProvider: EmbedProviderID? = nil) {
        if isPartnerCallActive {
            startWatchTogether(item, preferredProvider: preferredProvider, fromActiveCall: true, sendChatInvite: false); return
        }
        var resolved = item
        let saved = myProgress(for: item.externalId, mediaType: item.mediaType)
        let hasExplicitStart = resolved.startAtSeconds > 0
        if !hasExplicitStart, let saved, !saved.completed, saved.positionSec >= 5,
           resolved.mediaType == .movie || (saved.season == resolved.season && saved.episode == resolved.episode) {
            resolved.startAtSeconds = saved.positionSec
        }
        let pref = preferredProvider ?? (hasExplicitStart ? nil : saved?.resolvedProvider) ?? EmbedProviderID.defaultProvider(for: resolved.mediaType, isWatchTogether: false)
        openInternal(item: resolved, provider: resolveWorkingProvider(preferred: pref, item: resolved, isWatchTogether: false), isWatchTogether: false, sessionId: nil)
    }

    func startWatchTogether(_ item: CinemaPlaybackItem, preferredProvider: EmbedProviderID? = nil, fromActiveCall: Bool = false, sendChatInvite: Bool = false) {
        let pref = preferredProvider ?? EmbedProviderID.defaultProvider(for: item.mediaType, isWatchTogether: true)
        let provider = resolveWorkingProvider(preferred: pref, item: item, isWatchTogether: true)
        let sid = UUID().uuidString.lowercased()
        openInternal(item: item, provider: provider, isWatchTogether: true, sessionId: sid)
        if fromActiveCall { onMinimizeActiveCall?() }
        broadcastSync(action: fromActiveCall ? WatchTogetherPacket.Action.autoOpenCall : WatchTogetherPacket.Action.open)

        let me = currentProfile.rawValue
        let row = CinemaWatchSessionRow(
            id: sid, hostProfile: me, mediaType: item.mediaType.rawValue, externalId: item.externalId,
            tmdbId: item.tmdbId, imdbId: item.imdbId, malId: item.malId, title: item.title, posterPath: item.posterPath,
            season: item.season, episode: item.episode, animeAudio: item.animeAudio?.rawValue, providerId: provider.rawValue,
            positionSec: max(0, item.startAtSeconds), isPlaying: true, status: "active",
            startedFromCall: fromActiveCall, updatedBy: me, createdAt: nil, updatedAt: nil
        )
        Task { _ = try? await SupabaseService.shared.createCinemaWatchSession(row) }
        if sendChatInvite && !fromActiveCall {
            Task { await onSendWatchInviteToChat?(item, sid, provider) }
            showToast(AppStrings.t("Undangan nonton bareng dikirim ke chat", en: "Watch Together invite sent to chat"))
        } else if fromActiveCall {
            showToast(AppStrings.t("Nonton bareng aktif dengan pasangan", en: "Watch Together active with partner"))
        }
    }

    func joinWatchTogether(sessionId: String, fallbackItem: CinemaPlaybackItem? = nil, provider: EmbedProviderID? = nil) {
        if let fb = fallbackItem {
            let chosen = resolveWorkingProvider(preferred: provider ?? EmbedProviderID.defaultProvider(for: fb.mediaType, isWatchTogether: true), item: fb, isWatchTogether: true)
            openInternal(item: fb, provider: chosen, isWatchTogether: true, sessionId: sessionId)
            broadcastSync(action: WatchTogetherPacket.Action.requestSync)
        }
        Task {
            guard let row = try? await SupabaseService.shared.fetchCinemaWatchSession(id: sessionId) else {
                if fallbackItem == nil {
                    let msg = AppStrings.t("Sesi nonton tidak ditemukan", en: "Watch session not found")
                    showToast(msg)
                    onShowGlobalBanner?(msg)
                }
                return
            }
            let item = CinemaPlaybackItem.fromSessionRow(row)
            let pref = provider ?? EmbedProviderID(rawValue: row.providerId) ?? EmbedProviderID.defaultProvider(for: item.mediaType, isWatchTogether: true)
            let resolved = resolveWorkingProvider(preferred: pref, item: item, isWatchTogether: true)
            let same = isPlayerPresented && activeSessionId == row.id && activeItem?.id == item.id && activeItem?.season == item.season && activeItem?.episode == item.episode && activeProvider == resolved
            if !same {
                enterRemoteSyncGuard(durationMs: 8000, waitForLoad: true)
                openInternal(item: item, provider: resolved, isWatchTogether: true, sessionId: row.id)
            }
            localIsPlaying = row.isPlaying; broadcastSync(action: WatchTogetherPacket.Action.requestSync)
        }
    }

    func shareCurrentWatchInviteToChat() {
        guard var item = activeItem else { return }
        item.startAtSeconds = localPositionSec
        if isWatchTogetherActive, let sid = activeSessionId {
            Task { await onSendWatchInviteToChat?(item, sid, activeProvider) }
            showToast(AppStrings.t("Undangan dikirim ulang ke chat", en: "Invite re-sent to chat"))
        } else {
            startWatchTogether(item, preferredProvider: nil, fromActiveCall: false, sendChatInvite: true)
        }
    }

    func minimizePlayer() {
        guard isPlayerPresented, !isMinimized else { return }
        AppOrientationController.shared.setCinemaLandscapeAllowed(false)
        AppOrientationController.shared.requestOrientation(.portrait)
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            isMinimized = true
        }
    }

    func expandPlayer() {
        guard isPlayerPresented, isMinimized else { return }
        AppOrientationController.shared.setCinemaLandscapeAllowed(true)
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            isMinimized = false
        }
    }

    func closePlayer() {
        if activeItem != nil { persistProgressToSupabase(force: true, completedOverride: nil) }
        if isWatchTogetherActive { broadcastSync(action: WatchTogetherPacket.Action.leave) }
        availabilityTask?.cancel(); remoteSyncGuardTask?.cancel(); toastTask?.cancel(); sleepTimerTask?.cancel()
        availabilityTask = nil; remoteSyncGuardTask = nil; toastTask = nil; sleepTimerTask = nil
        webSubtitleWatchdogTask?.cancel(); webSubtitleWatchdogTask = nil
        // Pause immediately so audio stops at 0ms while the view smoothly fades/scales out in-place (ZERO snap-to-fullscreen glitch!)
        webController.sendPause()
        AppOrientationController.shared.setCinemaLandscapeAllowed(false)

        withAnimation(.easeOut(duration: 0.22)) {
            isPlayerPresented = false
        }

        // Defer tearing down URL & resetting `isMinimized` until AFTER the 220ms exit transition finishes
        closeCleanupTask?.cancel()
        closeCleanupTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled, !self.isPlayerPresented else { return }
            self.webController.teardown()
            self.currentEmbedURL = nil
            self.isMinimized = false
            self.isWatchTogetherActive = false
            self.activeSessionId = nil
            self.activeItem = nil
            self.nextEpisodeHint = nil
            self.vidFastAvailable = nil
            self.floatingReactions = []
            self.localPositionSec = 0
            self.localDurationSec = 0
            self.localIsPlaying = true
            self.isApplyingRemoteSync = false
            self.awaitingInitialRemotePlayback = false
            self.statusToast = nil
            self.resetNativePlaybackState(clearSleepTimer: true)
        }
    }

    // MARK: - Native App Playback Controls (Direct All-Frames <video> Control + Netflix Subtitle Engine)

    var hasSleepTimerActive: Bool { sleepTimerMinutes != nil || sleepTimerEndOfEpisode }

    var sleepTimerShortLabel: String? {
        if sleepTimerEndOfEpisode { return AppStrings.t("Akhir Ep", en: "End Ep") }
        guard sleepTimerMinutes != nil, sleepTimerRemainingSec > 0 else { return nil }
        let mins = max(1, Int(ceil(Double(sleepTimerRemainingSec) / 60.0)))
        return "\(mins)m"
    }

    var hasActiveSubtitle: Bool {
        selectedSubtitleIndex >= 0 || activeExternalSubtitleId != nil
    }

    func togglePlayPause() {
        if localIsPlaying {
            localIsPlaying = false
            webController.sendPause()
        } else {
            localIsPlaying = true
            webController.sendPlay()
        }
        lastPositionAnchorAt = Date()
        syncExternalSubtitleClock()
        broadcastPresence()
        if isWatchTogetherActive && !isApplyingRemoteSync {
            broadcastSync(action: WatchTogetherPacket.Action.sync)
            patchActiveSession(positionSec: localPositionSec, isPlaying: localIsPlaying)
        }
    }

    func seekBy(seconds delta: Double) {
        let upper = localDurationSec > 1 ? localDurationSec : max(localPositionSec + abs(delta) + 60, 0)
        let target = max(0, min(upper, localPositionSec + delta))
        localPositionSec = target
        lastPositionAnchorAt = Date()
        refreshExternalSubtitleCue(at: target)
        if localDurationSec > 1 {
            webController.sendSeek(seconds: target)
        } else {
            webController.sendSeekDelta(delta)
        }
        broadcastPresence()
        if isWatchTogetherActive && !isApplyingRemoteSync {
            broadcastSync(action: WatchTogetherPacket.Action.sync)
            patchActiveSession(positionSec: target, isPlaying: localIsPlaying)
        }
    }

    func seekTo(seconds target: Double) {
        let clamped = localDurationSec > 1 ? max(0, min(localDurationSec, target)) : max(0, target)
        localPositionSec = clamped
        lastPositionAnchorAt = Date()
        refreshExternalSubtitleCue(at: clamped)
        webController.sendSeek(seconds: clamped)
        broadcastPresence()
        if isWatchTogetherActive && !isApplyingRemoteSync {
            broadcastSync(action: WatchTogetherPacket.Action.sync)
            patchActiveSession(positionSec: clamped, isPlaying: localIsPlaying)
        }
    }

    func setPlaybackRate(_ rate: Double) {
        let clamped = max(0.5, min(2.0, rate))
        isTemp2xActive = false
        playbackRate = clamped
        rateBeforeTemp2x = clamped
        webController.sendPlaybackRate(clamped)
        let label = clamped == floor(clamped) ? "\(Int(clamped))×" : String(format: "%.2g×", clamped)
        showToast(AppStrings.t("Kecepatan \(label)", en: "Speed \(label)"))
    }

    func setTemporary2xSpeed(_ active: Bool) {
        if active {
            guard !isTemp2xActive else { return }
            rateBeforeTemp2x = playbackRate
            isTemp2xActive = true
            webController.sendPlaybackRate(2.0)
        } else {
            guard isTemp2xActive else { return }
            isTemp2xActive = false
            webController.sendPlaybackRate(rateBeforeTemp2x)
        }
    }

    func toggleAspectFill() {
        setAspectFill(!isAspectFill)
    }

    func setAspectFill(_ fill: Bool) {
        guard isAspectFill != fill else { return }
        isAspectFill = fill
        webController.sendAspectFill(fill)
        showToast(fill ? AppStrings.t("Isi Layar (Fill)", en: "Zoom to Fill") : AppStrings.t("Sesuai Layar (Fit)", en: "Original Fit"))
    }

    var currentQualityShortLabel: String {
        if preferredQualityHeight > 0 {
            return CinemaVideoQualityOption.labelForHeight(preferredQualityHeight)
        }
        return "Auto"
    }

    var currentQualityDetailLabel: String {
        if preferredQualityHeight > 0 {
            return CinemaVideoQualityOption.labelForHeight(preferredQualityHeight)
        }
        if detectedVideoHeight >= 180 {
            return "Auto (\(CinemaVideoQualityOption.labelForHeight(detectedVideoHeight)))"
        }
        return "Auto"
    }

    func selectQuality(height: Int) {
        let clamped = max(0, height)
        preferredQualityHeight = clamped
        appliedQualityForCurrentLoad = true
        CinemaQualityPreferenceStore.savePreferredHeight(clamped)
        webController.selectQuality(height: clamped)
        let label = clamped == 0 ? "Auto" : CinemaVideoQualityOption.labelForHeight(clamped)
        showToast(AppStrings.t("Kualitas: \(label)", en: "Quality: \(label)"))
    }

    private func inferLanguageCode(from track: CinemaMediaTrackOption) -> String {
        let probe = "\(track.language) \(track.label)".lowercased()
        if probe.contains("indo") || probe == "id" || probe.hasPrefix("id-") || probe.contains(" id") { return "id" }
        if probe.contains("eng") || probe == "en" || probe.hasPrefix("en-") || probe.contains(" en") { return "en" }
        if probe.contains("malay") || probe.contains("msa") || probe == "ms" { return "ms" }
        if probe.contains("jpn") || probe.contains("japan") || probe == "ja" { return "ja" }
        if probe.contains("kor") || probe == "ko" { return "ko" }
        if probe.contains("zho") || probe.contains("chin") || probe == "zh" { return "zh" }
        return subtitlePreference.languageCode
    }

    func selectSubtitle(index: Int) {
        activeExternalSubtitleId = nil
        externalSubtitleCues = []
        externalSubtitleLoadTask?.cancel()
        externalSubtitleLoadTask = nil
        syncExternalSubtitleClock()
        webController.setExternalSubtitleActive(false)

        selectedSubtitleIndex = index
        userManuallyDisabledSubtitles = (index < 0)
        if index < 0 {
            activeSubtitleCue = ""
            var pref = subtitlePreference
            pref.isDisabled = true
            subtitlePreference = pref
            pref.save()
        } else if let track = availableSubtitles.first(where: { $0.index == index }) {
            let lang = inferLanguageCode(from: track)
            let pref = CinemaSubtitlePreference(languageCode: lang, preferExternalAPI: false, isDisabled: false)
            subtitlePreference = pref
            pref.save()
            webController.setPreferredSubtitleLang(lang)
        }
        webController.selectSubtitleTrack(index)
        if index < 0 {
            showToast(AppStrings.t("Subtitle mati", en: "Subtitles off"))
        } else if let track = availableSubtitles.first(where: { $0.index == index }) {
            showToast("Subtitle: \(track.label)")
        }
    }

    func selectExternalSubtitle(_ track: CinemaExternalSubtitleTrack, silent: Bool = false, allowAutoFailover: Bool = false, persistPreference: Bool = true) {
        userManuallyDisabledSubtitles = false
        selectedSubtitleIndex = -1
        webController.setExternalSubtitleActive(true)
        webController.selectSubtitleTrack(-1)
        activeExternalSubtitleId = track.id
        externalSubtitleCues = []
        activeSubtitleCue = ""
        isLoadingExternalSubtitles = true

        if persistPreference {
            let pref = CinemaSubtitlePreference(languageCode: track.languageCode, preferExternalAPI: true, isDisabled: false)
            subtitlePreference = pref
            pref.save()
        }

        externalSubtitleLoadTask?.cancel()
        let expectedId = track.id
        externalSubtitleLoadTask = Task { [weak self] in
            guard let self else { return }
            let candidates: [CinemaExternalSubtitleTrack]
            if allowAutoFailover {
                let tail = self.externalSubtitles.filter { $0.id != track.id }
                candidates = Array(([track] + tail).prefix(4))
            } else {
                candidates = [track]
            }

            for candidate in candidates {
                guard !Task.isCancelled else { return }
                let cues = await CinemaExternalSubtitleService.shared.loadCues(for: candidate)
                guard !Task.isCancelled else { return }
                if !cues.isEmpty {
                    self.activeExternalSubtitleId = candidate.id
                    self.isLoadingExternalSubtitles = false
                    self.externalSubtitleCues = cues
                    self.refreshExternalSubtitleCue(at: self.estimatedPlaybackSeconds())
                    self.syncExternalSubtitleClock()
                    if !silent {
                        self.showToast(AppStrings.t("Subtitle: \(candidate.label)", en: "Subtitles: \(candidate.label)"))
                    }
                    return
                }
            }

            guard !Task.isCancelled, self.activeExternalSubtitleId == expectedId else { return }
            self.activeExternalSubtitleId = nil
            self.isLoadingExternalSubtitles = false
            self.webController.setExternalSubtitleActive(false)
            if !silent {
                self.showToast(AppStrings.t("Gagal memuat file subtitle", en: "Failed to load subtitle file"))
            }
        }
    }

    func adjustSubtitleOffset(delta: Double) {
        let clamped = max(-CinemaSubtitleTimingParser.maxOffsetSec, min(CinemaSubtitleTimingParser.maxOffsetSec, subtitleOffsetSec + delta))
        let rounded = (clamped * 1000.0).rounded() / 1000.0
        subtitleOffsetSec = abs(rounded) < 0.0005 ? 0.0 : rounded
        refreshExternalSubtitleCue(at: estimatedPlaybackSeconds())
        scheduleSaveSubtitleSync(origin: "manual")
    }

    func setSubtitleOffset(_ seconds: Double) {
        guard seconds.isFinite else { return }
        let clamped = max(-CinemaSubtitleTimingParser.maxOffsetSec, min(CinemaSubtitleTimingParser.maxOffsetSec, seconds))
        let rounded = (clamped * 1000.0).rounded() / 1000.0
        subtitleOffsetSec = abs(rounded) < 0.0005 ? 0.0 : rounded
        refreshExternalSubtitleCue(at: estimatedPlaybackSeconds())
        scheduleSaveSubtitleSync(origin: "manual")
    }

    func resetSubtitleOffset() {
        subtitleOffsetSec = 0.0
        refreshExternalSubtitleCue(at: estimatedPlaybackSeconds())
        scheduleSaveSubtitleSync(origin: "manual")
    }

    private func scheduleSaveSubtitleSync(origin: String, debounceMs: UInt64 = 800) {
        guard let item = activeItem else { return }
        let profileName = activeProfileProvider?().rawValue ?? CoupleProfile.savero.rawValue
        let matchedTrack = activeExternalSubtitleId.flatMap { aid in externalSubtitles.first(where: { $0.id == aid }) }
        let mode = matchedTrack != nil ? "external" : "native"
        let source = matchedTrack?.source ?? "provider"
        let fingerprint = !externalSubtitleCues.isEmpty ? CinemaSubtitleTimingParser.computeFingerprint(externalSubtitleCues) : ""

        let record = CinemaSubtitleSyncRecord(
            mediaType: item.mediaType.rawValue,
            externalId: item.externalId,
            season: max(1, item.season),
            episode: max(1, item.episode),
            providerId: activeProvider.rawValue,
            subtitleMode: mode,
            subtitleSource: source,
            subtitleTrackId: matchedTrack?.id,
            subtitleUrl: matchedTrack?.url.absoluteString,
            subtitleLabel: matchedTrack?.label,
            subtitleLang: matchedTrack?.languageCode ?? subtitlePreference.languageCode,
            subtitleFingerprint: fingerprint,
            offsetSec: subtitleOffsetSec,
            scale: 1.0,
            syncOrigin: origin,
            updatedBy: profileName,
            updatedAt: ISO8601Cache.nowString()
        )
        activeCloudSubSync = record
        subtitleSyncSaveTask?.cancel()
        subtitleSyncSaveTask = Task {
            if debounceMs > 0 {
                try? await Task.sleep(for: .milliseconds(debounceMs))
            }
            guard !Task.isCancelled else { return }
            try? await SupabaseService.shared.upsertCinemaSubtitleSync(record)
        }
    }

    private func loadExternalSubtitlesInBackground(for item: CinemaPlaybackItem) {
        externalSubtitleFetchTask?.cancel()
        externalSubtitleFallbackTask?.cancel()
        externalSubtitleFallbackTask = nil
        webSubtitleWatchdogTask?.cancel()
        webSubtitleWatchdogTask = nil
        externalSubtitles = []
        activeCloudSubSync = nil
        isLoadingExternalSubtitles = true
        let expectedItemId = item.id
        let expectedSeason = item.season
        let expectedEpisode = item.episode
        let expectedProvider = activeProvider

        externalSubtitleFetchTask = Task { [weak self] in
            async let tracksTask = CinemaExternalSubtitleService.shared.fetchTracks(for: item)
            async let cloudSyncTask = try? SupabaseService.shared.loadCinemaSubtitleSync(
                mediaType: item.mediaType.rawValue,
                externalId: item.externalId,
                season: max(1, item.season),
                episode: max(1, item.episode),
                providerId: expectedProvider.rawValue
            )
            let (tracks, cloudRecBoxed) = await (tracksTask, cloudSyncTask)
            let cloudRec = cloudRecBoxed ?? nil
            guard let self, !Task.isCancelled,
                  self.activeItem?.id == expectedItemId,
                  self.activeItem?.season == expectedSeason,
                  self.activeItem?.episode == expectedEpisode,
                  self.activeProvider == expectedProvider else { return }
            self.externalSubtitles = tracks
            self.isLoadingExternalSubtitles = false

            // Apply shared Last-Write-Wins Cloud Subtitle Sync record if present for this exact `(episode, provider)`!
            if let rec = cloudRec {
                self.activeCloudSubSync = rec
                let shouldLoadExternalForCloud = rec.subtitleMode == "external"
                    || (rec.subtitleMode == "synced_native" && abs(rec.offsetSec) >= 0.05)
                if shouldLoadExternalForCloud, !tracks.isEmpty {
                    let matched = rec.subtitleTrackId.flatMap { cid in tracks.first(where: { $0.id == cid }) }
                        ?? rec.subtitleUrl.flatMap { cu in tracks.first(where: { $0.url.absoluteString == cu }) }
                        ?? self.preferredExternalTrack(from: tracks)
                    if let pick = matched {
                        let cues = await CinemaExternalSubtitleService.shared.loadCues(for: pick)
                        guard !Task.isCancelled,
                              self.activeItem?.id == expectedItemId,
                              self.activeProvider == expectedProvider else { return }
                        if !cues.isEmpty {
                            let fp = CinemaSubtitleTimingParser.computeFingerprint(cues)
                            let fpOk = rec.subtitleFingerprint.isEmpty
                                || fp == rec.subtitleFingerprint
                                || rec.subtitleMode == "synced_native"
                            self.selectedSubtitleIndex = -1
                            self.webController.setExternalSubtitleActive(true)
                            self.webController.selectSubtitleTrack(-1)
                            self.activeExternalSubtitleId = pick.id
                            self.externalSubtitleCues = cues
                            if fpOk {
                                self.subtitleOffsetSec = max(-CinemaSubtitleTimingParser.maxOffsetSec, min(CinemaSubtitleTimingParser.maxOffsetSec, rec.offsetSec))
                            }
                            self.refreshExternalSubtitleCue(at: self.estimatedPlaybackSeconds())
                            self.syncExternalSubtitleClock()
                            return
                        }
                    }
                }
            }

            // Proactively pre-download & cache the #1 preferred subtitle file in the background so fallback is 0ms instant!
            if let preferred = self.preferredExternalTrack(from: tracks) {
                Task.detached(priority: .utility) {
                    _ = await CinemaExternalSubtitleService.shared.loadCues(for: preferred)
                }
            }
            self.maybeAutoActivateExternalSubtitle(allowStalledProviderOverride: false)

            // Quietly pre-warm Episode N+1 subtitle list in background so Next Episode auto-selects in <200ms!
            if item.mediaType != .movie {
                var nextItem = item
                nextItem.episode = item.episode + 1
                Task.detached(priority: .utility) {
                    _ = await CinemaExternalSubtitleService.shared.fetchTracks(for: nextItem)
                }
            }
        }
    }

    private func preferredExternalTrack(from tracks: [CinemaExternalSubtitleTrack]) -> CinemaExternalSubtitleTrack? {
        let want = subtitlePreference.languageCode.lowercased()
        return tracks.first(where: { $0.languageCode == want })
            ?? tracks.first(where: { $0.languageCode == "id" })
            ?? tracks.first(where: { $0.languageCode == "en" })
            ?? tracks.first(where: { $0.languageCode == "ms" })
            ?? tracks.first
    }

    private func webTrackMatchesPreferredLanguage(_ track: CinemaMediaTrackOption) -> Bool {
        let want = subtitlePreference.languageCode.lowercased()
        return inferLanguageCode(from: track) == want
    }

    private func scheduleExternalSubtitleFallbackCheck() {
        externalSubtitleFallbackTask?.cancel()
        externalSubtitleFallbackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1600))
            guard let self, !Task.isCancelled else { return }
            self.externalSubtitleFallbackTask = nil
            self.maybeAutoActivateExternalSubtitle(allowStalledProviderOverride: false)
        }

        // Background Stalled-Web-Subtitle Watchdog (6s):
        // If provider claims an active subtitle track yet emits ZERO cues during playback, auto-switch to pre-fetched OpenSubtitles API!
        webSubtitleWatchdogTask?.cancel()
        webSubtitleWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, !Task.isCancelled else { return }
            self.webSubtitleWatchdogTask = nil
            if self.lastWebSubtitleCueAt == nil && self.localPositionSec >= 4.0 {
                self.maybeAutoActivateExternalSubtitle(allowStalledProviderOverride: true)
            }
        }
    }

    private func maybeAutoActivateExternalSubtitle(allowStalledProviderOverride: Bool) {
        guard isPlayerPresented,
              !subtitlePreference.isDisabled,
              !userManuallyDisabledSubtitles,
              activeExternalSubtitleId == nil,
              !externalSubtitles.isEmpty else {
            return
        }

        // If user previously picked OpenSubtitles API, activate immediately across every episode!
        if subtitlePreference.preferExternalAPI {
            if let preferred = preferredExternalTrack(from: externalSubtitles) {
                selectExternalSubtitle(preferred, silent: true, allowAutoFailover: true, persistPreference: false)
            }
            return
        }

        guard isVideoElementReady || localPositionSec >= 0.8 else { return }

        // If web provider has already delivered real subtitle cues in the user's preferred language, respect it
        if lastWebSubtitleCueAt != nil { return }

        let activeWebTrack = availableSubtitles.first(where: { $0.index == selectedSubtitleIndex })
        let providerHasMatchingPreferredTrack = activeWebTrack.map(webTrackMatchesPreferredLanguage) ?? false

        // If provider has NO track matching user's preferred language (e.g. VidFast has 0 Indonesian tracks), activate API right away!
        if providerHasMatchingPreferredTrack && !allowStalledProviderOverride { return }

        if let preferred = preferredExternalTrack(from: externalSubtitles) {
            selectExternalSubtitle(preferred, silent: false, allowAutoFailover: true, persistPreference: false)
        }
    }

    func estimatedPlaybackSeconds() -> Double {
        guard localIsPlaying else { return localPositionSec }
        let elapsed = max(0, min(2.0, Date().timeIntervalSince(lastPositionAnchorAt)))
        let effRate = isTemp2xActive ? 2.0 : playbackRate
        return localPositionSec + elapsed * effRate
    }

    func refreshExternalSubtitleCue(at seconds: Double) {
        if activeExternalSubtitleId != nil, !externalSubtitleCues.isEmpty {
            let cue = CinemaExternalSubtitleService.activeCueText(in: externalSubtitleCues, at: seconds + subtitleOffsetSec)
            if activeSubtitleCue != cue {
                activeSubtitleCue = cue
            }
        }
        if secondaryExternalSubtitleId != nil, !secondarySubtitleCues.isEmpty {
            let cue2 = CinemaExternalSubtitleService.activeCueText(in: secondarySubtitleCues, at: seconds + subtitleOffsetSec)
            if activeSecondarySubtitleCue != cue2 {
                activeSecondarySubtitleCue = cue2
            }
        } else if !activeSecondarySubtitleCue.isEmpty {
            activeSecondarySubtitleCue = ""
        }
    }

    func syncExternalSubtitleClock() {
        let hasPrimary = activeExternalSubtitleId != nil && !externalSubtitleCues.isEmpty
        let hasSecondary = secondaryExternalSubtitleId != nil && !secondarySubtitleCues.isEmpty
        let shouldRun = isPlayerPresented && localIsPlaying && (hasPrimary || hasSecondary)
        if shouldRun {
            guard externalSubtitleClockTask == nil else { return }
            externalSubtitleClockTask = Task { [weak self] in
                while let self, !Task.isCancelled {
                    self.refreshExternalSubtitleCue(at: self.estimatedPlaybackSeconds())
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        } else {
            externalSubtitleClockTask?.cancel()
            externalSubtitleClockTask = nil
        }
    }

    func selectAudio(index: Int) {
        selectedAudioIndex = index
        webController.selectAudioTrack(index)
        if let track = availableAudioTracks.first(where: { $0.index == index }) {
            showToast("Audio: \(track.label)")
        }
    }

    func updateSubtitleStyle(_ style: CinemaSubtitleStyle) {
        subtitleStyle = style
        style.save()
    }

    func toggleWebControlsFallback() {
        showWebControlsFallback.toggle()
        webController.setProviderChromeHidden(!showWebControlsFallback)
        showToast(showWebControlsFallback
            ? AppStrings.t("Mode Kontrol Web aktif", en: "Web Controls mode on")
            : AppStrings.t("Kontrol Native aktif", en: "Native Controls active"))
    }

    func setSleepTimer(minutes: Int?, endOfEpisode: Bool) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerMinutes = minutes
        sleepTimerEndOfEpisode = endOfEpisode
        if endOfEpisode {
            sleepTimerRemainingSec = 0
            showToast(AppStrings.t("Sleep timer: Akhir episode", en: "Sleep timer: End of episode"))
            return
        }
        guard let minutes, minutes > 0 else {
            sleepTimerRemainingSec = 0
            showToast(AppStrings.t("Sleep timer dimatikan", en: "Sleep timer off"))
            return
        }
        sleepTimerRemainingSec = minutes * 60
        showToast(AppStrings.t("Sleep timer: \(minutes) menit", en: "Sleep timer: \(minutes) min"))
        sleepTimerTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.sleepTimerRemainingSec > 0 {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                self.sleepTimerRemainingSec = max(0, self.sleepTimerRemainingSec - 15)
                if self.sleepTimerRemainingSec == 0 {
                    self.sleepTimerMinutes = nil
                    if self.localIsPlaying {
                        self.localIsPlaying = false
                        self.webController.sendPause()
                    }
                    self.showToast(AppStrings.t("Sleep timer selesai · Video dijeda", en: "Sleep timer ended · Paused"))
                    return
                }
            }
        }
    }

    func triggerPictureInPicture() {
        webController.triggerPictureInPicture()
    }

    func dismissNextEpisodePrompt() {
        dismissedNextEpForCurrent = true
        showNextEpisodePrompt = false
        cancelAutoNextCountdown()
    }

    private func resetNativePlaybackState(clearSleepTimer: Bool) {
        isVideoElementReady = false
        isBuffering = false
        isTemp2xActive = false
        rateBeforeTemp2x = playbackRate
        showWebControlsFallback = false
        providerBlockedMessage = nil
        needsUserTapToStart = false
        capturedHlsStream = nil
        startupSlowWarning = false
        bufferingSlowWarning = false
        skipSegments = .empty
        activeSkipPrompt = nil
        didAutoSkipIntroForCurrent = false
        cancelAutoNextCountdown()
        startupWatchdogTask?.cancel(); startupWatchdogTask = nil
        bufferingWatchdogTask?.cancel(); bufferingWatchdogTask = nil
        skipSegmentsTask?.cancel(); skipSegmentsTask = nil
        episodeStillTask?.cancel(); episodeStillTask = nil
        secondaryExternalSubtitleId = nil
        secondarySubtitleCues = []
        activeSecondarySubtitleCue = ""
        secondarySubtitleLoadTask?.cancel(); secondarySubtitleLoadTask = nil
        aiSyncTask?.cancel(); aiSyncTask = nil
        isAISyncBusy = false
        aiSyncPct = 0
        aiSyncStatus = ""
        aiSyncDetectedLang = nil
        aiSyncLocked = false
        isTranslatingSubtitles = false
        isSubtitleTranslatedToID = false
        partnerBufferingName = nil
        didAutoWaitPauseForPartner = false
        lastSentBufferingState = false
        availableSubtitles = []
        selectedSubtitleIndex = -1
        externalSubtitles = []
        activeExternalSubtitleId = nil
        activeCloudSubSync = nil
        isLoadingExternalSubtitles = false
        subtitleOffsetSec = 0.0
        externalSubtitleCues = []
        userManuallyDisabledSubtitles = subtitlePreference.isDisabled
        externalSubtitleFetchTask?.cancel(); externalSubtitleFetchTask = nil
        externalSubtitleLoadTask?.cancel(); externalSubtitleLoadTask = nil
        externalSubtitleClockTask?.cancel(); externalSubtitleClockTask = nil
        externalSubtitleFallbackTask?.cancel(); externalSubtitleFallbackTask = nil
        webSubtitleWatchdogTask?.cancel(); webSubtitleWatchdogTask = nil
        subtitleSyncSaveTask?.cancel(); subtitleSyncSaveTask = nil
        lastWebSubtitleCueAt = nil
        availableAudioTracks = []
        selectedAudioIndex = 0
        availableQualities = CinemaVideoQualityOption.fallbackPresets
        detectedVideoHeight = 0
        appliedQualityForCurrentLoad = false
        activeSubtitleCue = ""
        showNextEpisodePrompt = false
        dismissedNextEpForCurrent = false
        if clearSleepTimer {
            sleepTimerTask?.cancel()
            sleepTimerTask = nil
            sleepTimerMinutes = nil
            sleepTimerEndOfEpisode = false
            sleepTimerRemainingSec = 0
            activeEpisodeStillURL = nil
            activeShowTheme = nil
            watchPartyRttMs = nil
        }
    }

    // MARK: - Provider Switching, Failover, Episodes & Resync

    func switchProvider(_ provider: EmbedProviderID, mirrorIndex: Int = 0, waveServer: EmbedWaveServer? = nil, startAt: Double? = nil, broadcast: Bool = true) {
        guard let item = activeItem else { return }
        let nextWave = waveServer ?? embedWaveServer
        let effectiveStart = startAt ?? (localPositionSec >= 5 ? localPositionSec : nil)
        guard let url = buildEmbedURL(provider: provider, item: item, startAt: effectiveStart, waveServer: nextWave, mirrorIndex: mirrorIndex) else {
            showToast(AppStrings.t("Server ini belum mendukung judul ini", en: "This server doesn't support this title")); return
        }
        resetNativePlaybackState(clearSleepTimer: false)
        activeProvider = provider; vidSrcMirrorIndex = mirrorIndex; embedWaveServer = nextWave
        currentEmbedURL = url; webController.reload(url: url, provider: provider)
        startStartupSlowWatchdog()
        loadSkipSegmentsInBackground(for: item)
        loadExternalSubtitlesInBackground(for: item)
        showToast("\(provider.displayName)\(provider == .vidsrcSh && mirrorIndex > 0 ? " #\(mirrorIndex + 1)" : "")")
        if broadcast && isWatchTogetherActive {
            broadcastSync(action: WatchTogetherPacket.Action.switchProvider)
            patchActiveSession(providerId: provider.rawValue, positionSec: localPositionSec)
        }
    }

    func failoverNextProvider() {
        guard let item = activeItem else { return }
        if activeProvider == .vidsrcSh && vidSrcMirrorIndex + 1 < EmbedProviderRegistry.vidSrcShHosts.count {
            switchProvider(.vidsrcSh, mirrorIndex: vidSrcMirrorIndex + 1); return
        }
        let ordered = EmbedProviderID.orderedProviders(for: item.mediaType, isWatchTogether: isWatchTogetherActive)
        let idx = ordered.firstIndex(of: activeProvider) ?? 0
        for step in 1...ordered.count {
            let c = ordered[(idx + step) % ordered.count]
            if buildEmbedURL(provider: c, item: item, startAt: nil, waveServer: embedWaveServer, mirrorIndex: 0) != nil {
                switchProvider(c, mirrorIndex: 0); return
            }
        }
    }

    func selectEpisode(season: Int, episode: Int, animeAudio: AnimeAudioTrack? = nil, broadcast: Bool = true) {
        guard var item = activeItem else { return }
        item.season = max(1, season); item.episode = max(1, episode); item.startAtSeconds = 0
        if let animeAudio { item.animeAudio = animeAudio }
        resetNativePlaybackState(clearSleepTimer: false)
        activeItem = item; localPositionSec = 0; localDurationSec = 0; nextEpisodeHint = nil
        let prov = resolveWorkingProvider(preferred: activeProvider, item: item, isWatchTogether: isWatchTogetherActive)
        if let url = buildEmbedURL(provider: prov, item: item, startAt: 0, waveServer: embedWaveServer, mirrorIndex: vidSrcMirrorIndex) {
            activeProvider = prov; currentEmbedURL = url; webController.reload(url: url, provider: prov)
        }
        persistProgressToSupabase(force: true, completedOverride: false); checkVidFastAvailability(for: item)
        startStartupSlowWatchdog()
        loadSkipSegmentsInBackground(for: item)
        loadActiveEpisodeStill(for: item)
        loadExternalSubtitlesInBackground(for: item)
        danmakuMessages = []
        liveChatReplyTarget = nil
        liveChatColorSeed = UInt64.random(in: 1...UInt64.max)
        liveChatSessionStartIso = ISO8601Cache.nowString()
        Task { await loadDanmaku(for: item) }
        showToast(item.mediaType == .anime ? "Ep \(item.episode) · \((item.animeAudio ?? .sub).label)" : "S\(item.season) E\(item.episode)")
        if broadcast && isWatchTogetherActive {
            broadcastSync(action: WatchTogetherPacket.Action.switchEpisode)
            patchActiveSession(season: item.season, episode: item.episode, animeAudio: item.animeAudio?.rawValue, positionSec: 0)
        }
    }

    func playNextEpisode() {
        guard let item = activeItem, item.mediaType != .movie else { return }
        cancelAutoNextCountdown()
        let targetSeason = nextEpisodeHint?.season ?? item.season
        var targetEpisode = nextEpisodeHint?.episode ?? (item.episode + 1)
        if autoSkipAnimeFiller, let tid = item.tmdbId, let filler = animeFillerByTmdb[tid] {
            var skipped = 0
            while skipped < 24 {
                if let kind = filler.kind(forSeason: targetSeason, episode: targetEpisode), kind.isSkippableFiller {
                    targetEpisode += 1
                    skipped += 1
                } else {
                    break
                }
            }
            if skipped > 0 {
                showToast(AppStrings.t("Melewati \(skipped) episode filler → Ep \(targetEpisode)", en: "Skipped \(skipped) filler ep(s) → Ep \(targetEpisode)"))
            }
        }
        selectEpisode(season: targetSeason, episode: targetEpisode)
    }

    func resyncToPartnerTimestamp() {
        guard let target = partnerLiveTimestampSec else {
            showToast(AppStrings.t("Belum ada posisi waktu pasangan", en: "No partner timestamp yet")); return
        }
        let fmt = Self.formatTimestamp(target)
        if isVideoElementReady || activeProvider.capability == .twoWayLiveSync {
            enterRemoteSyncGuard(); webController.sendSeek(seconds: target); localPositionSec = target
            if lastRemoteIsPlaying { webController.sendPlay() } else { webController.sendPause() }
            localIsPlaying = lastRemoteIsPlaying; showToast(AppStrings.t("Disamakan ke \(fmt)", en: "Synced to \(fmt)"))
            return
        }
        switch activeProvider.capability {
        case .twoWayLiveSync:
            enterRemoteSyncGuard(); webController.sendSeek(seconds: target); localPositionSec = target
            if lastRemoteIsPlaying { webController.sendPlay() } else { webController.sendPause() }
            localIsPlaying = lastRemoteIsPlaying; showToast(AppStrings.t("Disamakan ke \(fmt)", en: "Synced to \(fmt)"))
        case .telemetryAndStartAt:
            enterRemoteSyncGuard(); switchProvider(activeProvider, mirrorIndex: vidSrcMirrorIndex, startAt: target, broadcast: false)
            showToast(AppStrings.t("Memuat ulang di \(fmt)", en: "Reloading at \(fmt)"))
        case .roomStateOnly:
            showToast(AppStrings.t("Pasangan di \(fmt) — pindah ke VidCore untuk Live Sync", en: "Partner at \(fmt) — switch to VidCore for Live Sync"))
        }
    }

    func toggleLiveChatEnabled() {
        liveChatEnabled.toggle()
        isDanmakuEnabled = liveChatEnabled && liveChatAnchor.isFloating
        UserDefaults.standard.set(liveChatEnabled, forKey: "savero_cinema_lc_enabled_v12")
        UserDefaults.standard.set(isDanmakuEnabled, forKey: "savero_cinema_danmaku_enabled_v1")
        showToast(liveChatEnabled
            ? AppStrings.t("Live Chat aktif · \(liveChatAnchor.shortLabel)", en: "Live Chat on · \(liveChatAnchor.shortLabel)")
            : AppStrings.t("Live Chat dimatikan", en: "Live Chat off"))
    }

    func setLiveChatAnchor(_ anchor: LiveChatAnchor) {
        liveChatAnchor = anchor
        liveChatEnabled = true
        isDanmakuEnabled = anchor.isFloating
        UserDefaults.standard.set(anchor.rawValue, forKey: "savero_cinema_lc_anchor_v12")
        UserDefaults.standard.set(true, forKey: "savero_cinema_lc_enabled_v12")
        UserDefaults.standard.set(isDanmakuEnabled, forKey: "savero_cinema_danmaku_enabled_v1")
        showToast(AppStrings.t("Live Chat: \(anchor.label)", en: "Live Chat: \(anchor.label)"))
    }

    func setLiveChatShowTimestampsInReplay(_ show: Bool) {
        liveChatShowTimestampsInReplay = show
        UserDefaults.standard.set(show, forKey: "savero_cinema_lc_ts_replay_v12")
    }

    func setLiveChatMode(_ mode: LiveChatDisplayMode) {
        liveChatMode = mode
        isDanmakuEnabled = mode.showsFloating
        UserDefaults.standard.set(mode.rawValue, forKey: "savero_cinema_lc_mode_v1")
        UserDefaults.standard.set(isDanmakuEnabled, forKey: "savero_cinema_danmaku_enabled_v1")
        showToast(AppStrings.t("Mode Live Chat: \(mode.label)", en: "Live Chat: \(mode.label)"))
    }

    func setLiveChatAuthorFilter(_ filter: LiveChatAuthorFilter) {
        liveChatAuthorFilter = filter
        UserDefaults.standard.set(filter.rawValue, forKey: "savero_cinema_lc_author_v1")
    }

    func setLiveChatOpacityPct(_ pct: Int) {
        let clamped = max(35, min(100, pct))
        liveChatOpacityPct = clamped
        UserDefaults.standard.set(clamped, forKey: "savero_cinema_lc_opacity_v1")
    }

    func setLiveChatSpeedSec(_ sec: Double) {
        let clamped = max(5.0, min(14.0, sec))
        liveChatSpeedSec = clamped
        UserDefaults.standard.set(clamped, forKey: "savero_cinema_lc_speed_v1")
    }

    func setLiveChatAutoScroll(_ enabled: Bool) {
        liveChatAutoScroll = enabled
        UserDefaults.standard.set(enabled, forKey: "savero_cinema_lc_autoscroll_v1")
    }

    func toggleDanmaku() {
        toggleLiveChatEnabled()
    }

    func filteredLiveChatRows(
        at curSec: Double,
        scopeOverride: LiveChatHistoryScope? = nil,
        replayWindowSec: Double? = nil,
        searchQuery: String = ""
    ) -> [CinemaDanmakuRow] {
        let effectiveScope = scopeOverride ?? liveChatScope
        let me = currentProfile.rawValue.lowercased()
        let cur = max(0, curSec)
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let subOff = subtitleOffsetSec

        return danmakuMessages
            .compactMap { dm -> (CinemaDanmakuRow, Double)? in
                let eff = dm.effectiveVideoSec(subOffset: subOff)
                let isMine = dm.profile.lowercased() == me
                let passScope: Bool
                switch effectiveScope {
                case .mineOnly:
                    passScope = isMine
                case .replaySynced:
                    if eff > cur + 0.35 { return nil }
                    if let win = replayWindowSec, eff < max(0, cur - max(5.0, win)) { return nil }
                    passScope = matchesLiveChatAuthorFilter(dm, isMine: isMine)
                case .allHistory:
                    passScope = matchesLiveChatAuthorFilter(dm, isMine: isMine)
                }
                guard passScope else { return nil }
                if !q.isEmpty {
                    let hit = dm.body.lowercased().contains(q)
                        || dm.profile.lowercased().contains(q)
                        || (dm.replyToProfile?.lowercased().contains(q) ?? false)
                    if !hit { return nil }
                }
                return (dm, eff)
            }
            .sorted { a, b in a.1 == b.1 ? a.0.id < b.0.id : a.1 < b.1 }
            .map(\.0)
    }

    private func matchesLiveChatAuthorFilter(_ dm: CinemaDanmakuRow, isMine: Bool) -> Bool {
        switch liveChatAuthorFilter {
        case .all: return true
        case .mine: return isMine
        case .partner: return !isMine
        case .sessionOnly:
            guard !liveChatSessionStartIso.isEmpty else { return true }
            return (dm.createdAt ?? "") >= liveChatSessionStartIso
        }
    }

    func loadDanmaku(for item: CinemaPlaybackItem) async {
        if let rows = try? await SupabaseService.shared.loadCinemaDanmaku(
            mediaType: item.mediaType.rawValue,
            externalId: item.externalId,
            season: item.season,
            episode: item.episode
        ) {
            guard activeItem?.id == item.id, activeItem?.season == item.season, activeItem?.episode == item.episode else { return }
            danmakuMessages = rows
        }
    }

    func sendDanmaku(body: String, mood: String = "bahagia", alsoSendToComments: Bool = false) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let item = activeItem else { return }
        let profile = currentProfile
        let tSec = max(0, estimatedPlaybackSeconds())
        let canonSec = CinemaLiveChatEngine.videoToCanonical(tSec, subOffset: subtitleOffsetSec)
        let reply = liveChatReplyTarget
        liveChatReplyTarget = nil
        let replyPrev = reply.map { r in r.body.count > 48 ? String(r.body.prefix(48)) + "…" : r.body }
        let localId = "local-\(UUID().uuidString.lowercased())"
        let optimistic = CinemaDanmakuRow(
            id: localId,
            profile: profile.rawValue,
            mediaType: item.mediaType.rawValue,
            externalId: item.externalId,
            season: max(1, item.season),
            episode: max(1, item.episode),
            videoTimeSec: tSec,
            canonicalTimeSec: canonSec,
            replyToId: reply?.id,
            replyToProfile: reply?.profile,
            replyPreview: replyPrev,
            isPinned: false,
            body: trimmed,
            mood: mood,
            createdAt: ISO8601Cache.nowString()
        )
        receiveDanmaku(optimistic)
        onBroadcastDanmaku?(optimistic)

        Task {
            if let saved = try? await SupabaseService.shared.insertCinemaDanmaku(
                profile: profile,
                mediaType: item.mediaType,
                externalId: item.externalId,
                season: item.season,
                episode: item.episode,
                videoTimeSec: tSec,
                canonicalTimeSec: canonSec,
                replyToId: reply?.id,
                replyToProfile: reply?.profile,
                replyPreview: replyPrev,
                body: trimmed,
                mood: mood
            ) {
                danmakuMessages.removeAll { $0.id == localId || $0.id == saved.id }
                danmakuMessages.append(saved)
                danmakuMessages.sort { $0.effectiveVideoSec(subOffset: subtitleOffsetSec) < $1.effectiveVideoSec(subOffset: subtitleOffsetSec) }
            }
        }

        if alsoSendToComments {
            sendDanmakuToComments(optimistic)
        }
    }

    func toggleDanmakuPin(_ row: CinemaDanmakuRow) {
        guard let idx = danmakuMessages.firstIndex(where: { $0.id == row.id }) else { return }
        let nextPin = !danmakuMessages[idx].isPinned
        danmakuMessages[idx].isPinned = nextPin
        onBroadcastDanmakuPin?(row.id, nextPin)
        if !row.id.hasPrefix("local-") {
            Task { try? await SupabaseService.shared.setCinemaDanmakuPinned(id: row.id, isPinned: nextPin) }
        }
        Haptics.selection()
        showToast(nextPin ? AppStrings.t("Momen disematkan", en: "Moment pinned") : AppStrings.t("Sematan dilepas", en: "Unpinned"))
    }

    func receiveDanmakuPin(id: String, isPinned: Bool) {
        if let idx = danmakuMessages.firstIndex(where: { $0.id == id }) {
            danmakuMessages[idx].isPinned = isPinned
        }
    }

    /// Creates a brand-new, strictly independent comment in `cinema_comments` preserving canonical scene time.
    func sendDanmakuToComments(_ row: CinemaDanmakuRow) {
        let trimmed = row.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let item = activeItem else { return }
        let effSec = row.effectiveVideoSec(subOffset: subtitleOffsetSec)
        let canonSec = row.canonicalTimeSec ?? CinemaLiveChatEngine.videoToCanonical(effSec, subOffset: subtitleOffsetSec)
        let tsText = Self.formatTimestamp(effSec)
        showToast(AppStrings.t("Dikirim ke Komentar (\(tsText))", en: "Sent to Comments (\(tsText))"))
        Task {
            _ = await postComment(
                mediaType: item.mediaType,
                externalId: item.externalId,
                tmdbId: item.tmdbId,
                malId: item.malId,
                title: item.title,
                posterPath: item.posterPath,
                backdropPath: item.backdropPath,
                season: item.mediaType == .movie ? nil : item.season,
                episode: item.mediaType == .movie ? nil : item.episode,
                body: trimmed,
                videoTimeSec: effSec,
                canonicalTimeSec: canonSec
            )
        }
    }

    /// Deletes strictly from `cinema_danmaku_messages`; Comments remain 100% untouched.
    func deleteDanmaku(_ row: CinemaDanmakuRow) {
        danmakuMessages.removeAll { $0.id == row.id }
        onBroadcastDanmakuDelete?(row.id)
        if !row.id.hasPrefix("local-") {
            Task { try? await SupabaseService.shared.deleteCinemaDanmaku(id: row.id) }
        }
        Haptics.tap()
        showToast(AppStrings.t("Live chat dihapus (komentar tetap aman)", en: "Live chat deleted (comments untouched)"))
    }

    /// Deletes all Live Chat messages of the current user for the active episode (Comments stay untouched).
    func clearMyDanmakuForCurrentEpisode() {
        guard let item = activeItem else { return }
        let me = currentProfile
        let before = danmakuMessages.count
        danmakuMessages.removeAll { $0.profile.caseInsensitiveCompare(me.rawValue) == .orderedSame }
        let removed = max(0, before - danmakuMessages.count)
        onBroadcastDanmakuClear?(me.rawValue, item.mediaType.rawValue, item.externalId, max(1, item.season), max(1, item.episode))
        Task {
            try? await SupabaseService.shared.deleteMyCinemaDanmaku(
                profile: me,
                mediaType: item.mediaType.rawValue,
                externalId: item.externalId,
                season: item.season,
                episode: item.episode
            )
        }
        Haptics.tap()
        showToast(removed > 0
            ? AppStrings.t("\(removed) live chat-mu dihapus (komentar aman)", en: "Deleted \(removed) live chats (comments safe)")
            : AppStrings.t("Tidak ada live chat-mu di episode ini", en: "No live chats of yours in this episode"))
    }

    func receiveDanmakuDelete(id: String) {
        danmakuMessages.removeAll { $0.id == id }
    }

    func receiveDanmakuClear(profile: String, mediaType: String, externalId: String, season: Int, episode: Int) {
        guard let item = activeItem,
              mediaType == item.mediaType.rawValue,
              externalId == item.externalId,
              season == max(1, item.season),
              episode == max(1, item.episode) else { return }
        danmakuMessages.removeAll { $0.profile.caseInsensitiveCompare(profile) == .orderedSame }
    }

    func receiveDanmaku(_ row: CinemaDanmakuRow) {
        guard let item = activeItem,
              row.mediaType == item.mediaType.rawValue,
              row.externalId == item.externalId,
              row.season == max(1, item.season),
              row.episode == max(1, item.episode) else { return }
        if !danmakuMessages.contains(where: { $0.id == row.id }) {
            danmakuMessages.append(row)
            danmakuMessages.sort { $0.videoTimeSec < $1.videoTimeSec }
        }
    }

    func sendQuickReaction(_ emoji: String) {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        spawnFloatingReaction(emoji: trimmed, sender: currentProfile.rawValue)
        if isWatchTogetherActive { broadcastSync(action: WatchTogetherPacket.Action.reaction, reactionEmoji: trimmed) }
    }

    func requestPartnerVoiceCall() { onRequestPartnerVoiceCall?() }

    // MARK: - Bridge Telemetry, Realtime Sync & Deep Links

    func handleBridgeEvent(_ event: CinemaPlayerBridgeEvent) {
        if event.event == "request_fullscreen" {
            AppOrientationController.shared.requestOrientation(.landscapeRight)
            return
        }
        if event.event == "captured_hls" {
            if let hlsUrl = event.capturedHlsUrl, !hlsUrl.isEmpty {
                let ref = event.capturedHlsReferer ?? ""
                let origin: String = {
                    guard let u = URL(string: ref), let s = u.scheme, let h = u.host else { return "" }
                    return "\(s)://\(h)"
                }()
                capturedHlsStream = CinemaHlsCapturedStream(
                    url: hlsUrl,
                    manifestBody: event.capturedHlsManifest,
                    referer: ref,
                    origin: origin
                )
            }
            return
        }
        if event.event == "provider_blocked" || event.providerBlocked == true {
            providerBlockedMessage = AppStrings.t("Server ini sedang sibuk atau diblokir. Pindah ke server lain.", en: "This server is busy or blocked. Switch to another server.")
            startupSlowWarning = true
            showToast(AppStrings.t("\(activeProvider.displayName) sibuk · Coba pindah server", en: "\(activeProvider.displayName) busy · Try switching server"))
            return
        }
        if event.event == "needs_user_play" || event.needsUserPlay == true {
            if !isVideoElementReady {
                needsUserTapToStart = true
            }
            return
        }
        if event.event == "subtitle_cue" {
            // Only overwrite cue from WebView when external API subtitle is NOT active
            if activeExternalSubtitleId == nil {
                let cueText = event.subtitleCue ?? ""
                activeSubtitleCue = cueText
                if !cueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    lastWebSubtitleCueAt = Date()
                }
            }
            return
        }
        if let subs = event.subtitles { availableSubtitles = subs }
        if let selSub = event.selectedSubtitle, activeExternalSubtitleId == nil { selectedSubtitleIndex = selSub }
        if let auds = event.audioTracks { availableAudioTracks = auds }
        if let selAud = event.selectedAudio { selectedAudioIndex = selAud }
        if let quals = event.qualities, !quals.isEmpty {
            availableQualities = quals
            if preferredQualityHeight > 0 && !appliedQualityForCurrentLoad {
                appliedQualityForCurrentLoad = true
                webController.selectQuality(height: preferredQualityHeight)
            }
        }
        if let vh = event.videoHeight, vh >= 144 { detectedVideoHeight = vh }
        if event.event == "qualities_update" { return }
        if event.event == "tracks_update" {
            if !subtitlePreference.isDisabled && activeExternalSubtitleId == nil {
                maybeAutoActivateExternalSubtitle(allowStalledProviderOverride: false)
            }
            return
        }

        if event.event == "next_episode_available" {
            let s = event.nextSeason ?? activeItem?.season ?? 1, e = event.nextEpisode ?? ((activeItem?.episode ?? 1) + 1)
            nextEpisodeHint = (s, e)
            if !dismissedNextEpForCurrent { showNextEpisodePrompt = true }
            showToast(AppStrings.t("Episode berikutnya siap (S\(s) E\(e))", en: "Next episode ready (S\(s) E\(e))"))
            return
        }
        if let ready = event.videoReady, ready {
            let becameReady = !isVideoElementReady
            isVideoElementReady = true
            needsUserTapToStart = false
            providerBlockedMessage = nil
            startupSlowWarning = false
            startupWatchdogTask?.cancel(); startupWatchdogTask = nil
            if becameReady {
                webController.setProviderChromeHidden(!showWebControlsFallback)
                webController.setPreferredSubtitleLang(subtitlePreference.languageCode)
                if subtitlePreference.isDisabled {
                    webController.selectSubtitleTrack(-1)
                }
                if isAspectFill { webController.sendAspectFill(true) }
                applyPictureAudioToWebView()
                if playbackRate != 1.0 && !isTemp2xActive { webController.sendPlaybackRate(playbackRate) }
                if preferredQualityHeight > 0 && !appliedQualityForCurrentLoad {
                    appliedQualityForCurrentLoad = true
                    webController.selectQuality(height: preferredQualityHeight)
                }
                scheduleExternalSubtitleFallbackCheck()
                maybeAutoActivateExternalSubtitle(allowStalledProviderOverride: false)
            }
        }
        if let buf = event.isBuffering {
            let changed = (isBuffering != buf)
            isBuffering = buf
            if changed {
                handleBufferingStateChange(buf)
            }
        }
        if let r = event.playbackRate, r > 0, !isTemp2xActive { playbackRate = r }
        if let t = event.currentTime, t >= 0 {
            localPositionSec = t
            lastPositionAnchorAt = Date()
            refreshExternalSubtitleCue(at: t)
            evaluateSkipAndCredits(at: t)
            if t >= 1.0 && activeExternalSubtitleId == nil && !userManuallyDisabledSubtitles && externalSubtitleFallbackTask == nil && webSubtitleWatchdogTask == nil && lastWebSubtitleCueAt == nil {
                maybeAutoActivateExternalSubtitle(allowStalledProviderOverride: false)
            }
        }
        if let d = event.duration, d > 0 { localDurationSec = d }
        if let p = event.isPlaying {
            localIsPlaying = p
            syncExternalSubtitleClock()
        }
        if var item = activeItem, item.mediaType != .movie {
            let prevS = item.season
            let prevE = item.episode
            if let s = event.season, s > 0 { item.season = s }
            if let e = event.episode, e > 0 { item.episode = e }
            activeItem = item
            // If embed provider auto-advanced internally (e.g. VidFast autoNext -> Ep N+1), immediately reload subtitles & re-apply quality!
            if item.season != prevS || item.episode != prevE {
                activeExternalSubtitleId = nil
                externalSubtitleCues = []
                activeSubtitleCue = ""
                lastWebSubtitleCueAt = nil
                appliedQualityForCurrentLoad = false
                webController.setExternalSubtitleActive(false)
                loadSkipSegmentsInBackground(for: item)
                loadActiveEpisodeStill(for: item)
                loadExternalSubtitlesInBackground(for: item)
                scheduleExternalSubtitleFallbackCheck()
                if preferredQualityHeight > 0 {
                    appliedQualityForCurrentLoad = true
                    webController.selectQuality(height: preferredQualityHeight)
                }
            }
        }
        if event.event == "ended" {
            if sleepTimerEndOfEpisode {
                sleepTimerEndOfEpisode = false
                localIsPlaying = false
                webController.sendPause()
                showToast(AppStrings.t("Sleep timer: Akhir episode · Dijeda", en: "Sleep timer: End of episode · Paused"))
            } else if activeItem?.mediaType != .movie {
                showNextEpisodePrompt = true
            }
        }
        let isTerminal = event.event == "pause" || event.event == "ended"
        if isTerminal || Date().timeIntervalSince(lastProgressSaveAt) >= 12.0 {
            persistProgressToSupabase(force: isTerminal, completedOverride: event.event == "ended" || (localDurationSec > 60 && (localPositionSec / localDurationSec) >= 0.94))
        }
        let isControl = event.event == "play" || event.event == "pause" || event.event == "seeked"
        if isControl || Date().timeIntervalSince(lastPresenceBroadcastAt) >= 5.0 { broadcastPresence() }
        if isWatchTogetherActive && !isApplyingRemoteSync && !awaitingInitialRemotePlayback && !webController.isLoading && isControl {
            broadcastSync(action: WatchTogetherPacket.Action.sync); patchActiveSession(positionSec: localPositionSec, isPlaying: localIsPlaying)
        }
    }

    func handleIncomingSyncPacket(_ p: WatchTogetherPacket) {
        guard p.updatedBy != currentProfile.rawValue else { return }
        lastRemotePositionSec = p.positionSec; lastRemoteAnchorMs = p.anchorMs; lastRemoteIsPlaying = p.isPlaying
        switch p.action {
        case WatchTogetherPacket.Action.autoOpenCall:
            partnerPresence = makePresence(from: p)
            guard isPartnerCallActive else { return }
            let item = CinemaPlaybackItem.fromPacket(p)
            let pref = EmbedProviderID(rawValue: p.providerId) ?? EmbedProviderID.defaultProvider(for: item.mediaType, isWatchTogether: true)
            enterRemoteSyncGuard(durationMs: 8000, waitForLoad: true)
            openInternal(item: item, provider: resolveWorkingProvider(preferred: pref, item: item, isWatchTogether: true), isWatchTogether: true, sessionId: p.sessionId)
            onMinimizeActiveCall?()
            showToast(AppStrings.t("\(p.updatedBy) memulai nonton bareng", en: "\(p.updatedBy) started Watch Together"))
        case WatchTogetherPacket.Action.open:
            partnerPresence = makePresence(from: p)
            if !(isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId) {
                presentWatchPartyInviteBanner(p)
            }
        case WatchTogetherPacket.Action.buffering:
            guard isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId else { return }
            partnerBufferingName = p.updatedBy
            if watchPartyAutoWaitBuffering && localIsPlaying {
                didAutoWaitPauseForPartner = true
                localIsPlaying = false
                webController.sendPause()
            }
        case WatchTogetherPacket.Action.ready:
            guard isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId else { return }
            partnerBufferingName = nil
            if didAutoWaitPauseForPartner {
                didAutoWaitPauseForPartner = false
                localIsPlaying = true
                webController.sendPlay()
            }
        case WatchTogetherPacket.Action.ping:
            guard isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId else { return }
            broadcastSync(action: WatchTogetherPacket.Action.pong, anchorMsOverride: p.sentAtMs)
        case WatchTogetherPacket.Action.pong:
            guard isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId else { return }
            let rtt = Int((Date().timeIntervalSince1970 * 1000) - p.anchorMs)
            if rtt >= 1 && rtt < 15_000 { watchPartyRttMs = rtt }
        case WatchTogetherPacket.Action.requestSync:
            if isPlayerPresented && isWatchTogetherActive && (activeSessionId == nil || activeSessionId == p.sessionId) { broadcastSync(action: WatchTogetherPacket.Action.sync) }
        case WatchTogetherPacket.Action.leave:
            if activeSessionId == p.sessionId {
                showToast(AppStrings.t("\(p.updatedBy) keluar dari sesi", en: "\(p.updatedBy) left the session"))
                if partnerPresence?.sessionId == p.sessionId { partnerPresence = nil }
            }
        case WatchTogetherPacket.Action.reaction:
            if let emoji = p.reactionEmoji, !emoji.isEmpty { spawnFloatingReaction(emoji: emoji, sender: p.updatedBy) }
        case WatchTogetherPacket.Action.switchProvider:
            guard isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId,
                  let nextProv = EmbedProviderID(rawValue: p.providerId), nextProv != activeProvider else { return }
            enterRemoteSyncGuard(durationMs: 8000, waitForLoad: true); switchProvider(nextProv, startAt: p.positionSec >= 3 ? p.positionSec : nil, broadcast: false)
        case WatchTogetherPacket.Action.switchEpisode:
            guard isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId else { return }
            enterRemoteSyncGuard(durationMs: 8000, waitForLoad: true); selectEpisode(season: p.season, episode: p.episode, animeAudio: p.animeAudio.flatMap(AnimeAudioTrack.init(rawValue:)), broadcast: false)
        case WatchTogetherPacket.Action.sync:
            partnerPresence = makePresence(from: p)
            guard isPlayerPresented && isWatchTogetherActive && activeSessionId == p.sessionId else { return }
            let nowMs = Date().timeIntervalSince1970 * 1000
            let targetSec = max(0, p.positionSec + (p.isPlaying ? max(0, min(6.0, (nowMs - p.anchorMs) / 1000.0)) : 0))
            enterRemoteSyncGuard()
            if isVideoElementReady || activeProvider.capability == .twoWayLiveSync {
                if abs(localPositionSec - targetSec) >= 2.0 { webController.sendSeek(seconds: targetSec); localPositionSec = targetSec }
                if p.isPlaying != localIsPlaying { if p.isPlaying { webController.sendPlay() } else { webController.sendPause() }; localIsPlaying = p.isPlaying }
            }
        default: break
        }
    }

    func handleIncomingPresence(_ packet: CinemaWatchPresencePacket) {
        guard packet.profile != currentProfile.rawValue, (Date().timeIntervalSince1970 * 1000 - packet.updatedAtMs) / 1000.0 < 600 else { return }
        partnerPresence = packet
    }

    func openFromDeepLink(sessionId: String?, mediaType: CinemaMediaType?, externalId: String?, season: Int?, episode: Int?, provider: EmbedProviderID?) {
        if let sessionId, !sessionId.isEmpty { joinWatchTogether(sessionId: sessionId, fallbackItem: nil, provider: provider); return }
        guard let externalId, !externalId.isEmpty else { return }
        let resolvedType = mediaType ?? (externalId.hasPrefix("mal:") ? .anime : .movie)
        var tmdbId: Int?; var imdbId: String?; var malId: Int?
        if externalId.hasPrefix("tmdb:") { tmdbId = Int(externalId.dropFirst(5)) }
        else if externalId.hasPrefix("mal:") { malId = Int(externalId.dropFirst(4)) }
        else if externalId.hasPrefix("imdb:") { imdbId = String(externalId.dropFirst(5)) }
        else if let num = Int(externalId) { if resolvedType == .anime { malId = num } else { tmdbId = num } }
        playSolo(CinemaPlaybackItem(mediaType: resolvedType, tmdbId: tmdbId, imdbId: imdbId, malId: malId, title: AppStrings.t("Memuat judul...", en: "Loading title..."), season: season ?? 1, episode: episode ?? 1), preferredProvider: provider)
    }

    // MARK: - Internal Helpers

    private func openInternal(item: CinemaPlaybackItem, provider: EmbedProviderID, isWatchTogether: Bool, sessionId: String?) {
        closeCleanupTask?.cancel(); closeCleanupTask = nil
        resetNativePlaybackState(clearSleepTimer: false)
        activeItem = item; activeProvider = provider; vidSrcMirrorIndex = 0; isWatchTogetherActive = isWatchTogether; activeSessionId = sessionId
        localPositionSec = max(0, item.startAtSeconds); localDurationSec = knownDurationSec(for: item); localIsPlaying = true; nextEpisodeHint = nil; vidFastAvailable = nil
        guard let url = buildEmbedURL(provider: provider, item: item, startAt: item.startAtSeconds >= 5 ? item.startAtSeconds : nil, waveServer: embedWaveServer, mirrorIndex: 0) else {
            showToast(AppStrings.t("Tautan streaming belum tersedia", en: "Stream link unavailable")); return
        }
        currentEmbedURL = url; isMinimized = false; isPlayerPresented = true; webController.reload(url: url, provider: provider)
        activeShowTheme = ShowThemeKind.detect(mediaType: item.mediaType, tmdbId: item.tmdbId, title: item.title)
        startStartupSlowWatchdog()
        loadSkipSegmentsInBackground(for: item)
        loadActiveEpisodeStill(for: item)
        persistProgressToSupabase(force: true, completedOverride: false); broadcastPresence(); checkVidFastAvailability(for: item); enrichMetadataIfNeeded(for: item)
        loadExternalSubtitlesInBackground(for: item)
        if let tid = item.tmdbId, tid > 0 {
            ensureCriticReviewsLoaded(mediaType: item.mediaType, tmdbId: tid, imdbId: item.imdbId, title: item.title, releaseYear: nil)
            if item.mediaType == .anime || item.mediaType == .tv {
                ensureAnimeFillerLoaded(tmdbId: tid, title: item.title, totalSeasons: item.totalSeasons ?? 1)
            }
        }
        danmakuMessages = []
        liveChatReplyTarget = nil
        liveChatColorSeed = UInt64.random(in: 1...UInt64.max)
        liveChatSessionStartIso = ISO8601Cache.nowString()
        Task { await loadDanmaku(for: item) }
    }

    private func knownDurationSec(for item: CinemaPlaybackItem) -> Double {
        let candidates = [
            myProgress(for: item.externalId, mediaType: item.mediaType),
            partnerProgress(for: item.externalId, mediaType: item.mediaType)
        ].compactMap { $0 }
        for row in candidates where row.durationSec > 60 {
            if item.mediaType == .movie || (row.season == item.season && row.episode == item.episode) {
                return row.durationSec
            }
        }
        return 0
    }

    private func resolveWorkingProvider(preferred: EmbedProviderID, item: CinemaPlaybackItem, isWatchTogether: Bool) -> EmbedProviderID {
        if buildEmbedURL(provider: preferred, item: item, startAt: nil, waveServer: embedWaveServer, mirrorIndex: 0) != nil { return preferred }
        return EmbedProviderID.orderedProviders(for: item.mediaType, isWatchTogether: isWatchTogether).first {
            buildEmbedURL(provider: $0, item: item, startAt: nil, waveServer: embedWaveServer, mirrorIndex: 0) != nil
        } ?? preferred
    }

    private func buildEmbedURL(provider: EmbedProviderID, item: CinemaPlaybackItem, startAt: Double?, waveServer: EmbedWaveServer, mirrorIndex: Int) -> URL? {
        EmbedProviderRegistry.buildURL(provider: provider, item: item, accentColor: ThemeEngine.shared.accent, secondaryColor: ThemeEngine.shared.surface, autoPlay: true, startAtSeconds: startAt, embedWaveServer: waveServer, vidSrcShMirrorIndex: mirrorIndex)
    }

    private func handleWebViewLoadFinished() {
        guard isPlayerPresented && isWatchTogetherActive && awaitingInitialRemotePlayback else { return }
        awaitingInitialRemotePlayback = false
        enterRemoteSyncGuard(durationMs: 2200, waitForLoad: false)
        broadcastSync(action: WatchTogetherPacket.Action.requestSync)
    }

    private func enterRemoteSyncGuard(durationMs: Int = 1800, waitForLoad: Bool = false) {
        isApplyingRemoteSync = true
        if waitForLoad { awaitingInitialRemotePlayback = true }
        remoteSyncGuardTask?.cancel()
        remoteSyncGuardTask = Task {
            try? await Task.sleep(for: .milliseconds(durationMs))
            if !Task.isCancelled {
                isApplyingRemoteSync = false
                awaitingInitialRemotePlayback = false
            }
        }
    }

    private func checkVidFastAvailability(for item: CinemaPlaybackItem) {
        availabilityTask?.cancel()
        guard let tmdbId = item.tmdbId, tmdbId > 0 else { vidFastAvailable = nil; return }
        let targetId = item.id
        availabilityTask = Task { let res = await VidFastAvailabilityService.shared.checkAvailability(for: item); if !Task.isCancelled && activeItem?.id == targetId { vidFastAvailable = res } }
    }

    private func enrichMetadataIfNeeded(for item: CinemaPlaybackItem) {
        guard let tmdbId = item.tmdbId, tmdbId > 0 else { return }
        let needsTitle = item.title == AppStrings.t("Memuat judul...", en: "Loading title...")
        let needsMovieDuration = item.mediaType == .movie && localDurationSec < 60
        guard (item.imdbId?.isEmpty ?? true) || needsTitle || needsMovieDuration else { return }
        let targetId = item.id
        Task {
            if item.mediaType == .movie, let ext = await TmdbService.shared.fetchMovieExtended(tmdbId: tmdbId), var cur = activeItem, cur.id == targetId {
                cur.imdbId = cur.imdbId ?? ext.imdbId; cur.posterPath = cur.posterPath ?? ext.posterPath; if needsTitle { cur.title = ext.title }; activeItem = cur
                if let runtime = ext.runtime, runtime > 0, localDurationSec < 60 {
                    localDurationSec = Double(runtime * 60)
                    persistProgressToSupabase(force: true, completedOverride: nil)
                }
            } else if item.mediaType == .tv, let ext = await TmdbService.shared.fetchTvExtended(tmdbId: tmdbId), var cur = activeItem, cur.id == targetId {
                cur.imdbId = cur.imdbId ?? ext.imdbId; cur.posterPath = cur.posterPath ?? ext.posterPath; if needsTitle { cur.title = ext.title }; cur.totalSeasons = ext.numberOfSeasons; cur.totalEpisodes = ext.numberOfEpisodes; activeItem = cur
            }
        }
    }

    private func upsertLocalProgress(_ row: CinemaWatchProgressRow) {
        watchProgressList.removeAll { $0.profile == row.profile && $0.mediaType == row.mediaType && $0.externalId == row.externalId }
        watchProgressList.insert(row, at: 0)
    }

    private func persistProgressToSupabase(force: Bool, completedOverride: Bool?) {
        guard let item = activeItem else { return }
        let now = Date(); if !force && now.timeIntervalSince(lastProgressSaveAt) < 12.0 { return }
        lastProgressSaveAt = now; let mine = currentProfile.rawValue
        let done = completedOverride ?? (localDurationSec > 60 && (localPositionSec / localDurationSec) >= 0.94)
        let row = CinemaWatchProgressRow(id: "\(mine):\(item.mediaType.rawValue):\(item.externalId)", profile: mine, mediaType: item.mediaType.rawValue, externalId: item.externalId, tmdbId: item.tmdbId, imdbId: item.imdbId, malId: item.malId, title: item.title, posterPath: item.posterPath, season: item.season, episode: item.episode, animeAudio: item.animeAudio?.rawValue, providerId: activeProvider.rawValue, positionSec: localPositionSec, durationSec: localDurationSec, completed: done, updatedAt: ISO8601Cache.nowString())
        upsertLocalProgress(row)
        Task { if let saved = try? await SupabaseService.shared.upsertCinemaWatchProgress(row) { upsertLocalProgress(saved) } }
    }
    private func patchActiveSession(providerId: String? = nil, season: Int? = nil, episode: Int? = nil, animeAudio: String? = nil, positionSec: Double? = nil, isPlaying: Bool? = nil) {
        guard let sid = activeSessionId else { return }
        let updater = currentProfile.rawValue
        Task { _ = try? await SupabaseService.shared.updateCinemaWatchSession(id: sid, providerId: providerId, season: season, episode: episode, animeAudio: animeAudio, positionSec: positionSec, isPlaying: isPlaying, status: nil, updatedBy: updater) }
    }
    func broadcastSync(action: String, reactionEmoji: String? = nil, isBufferingOverride: Bool? = nil, anchorMsOverride: Double? = nil) {
        guard let item = activeItem, let sid = activeSessionId else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        onBroadcastSync?(WatchTogetherPacket(sessionId: sid, action: action, mediaType: item.mediaType.rawValue, externalId: item.externalId, tmdbId: item.tmdbId, imdbId: item.imdbId, malId: item.malId, animeAudio: item.animeAudio?.rawValue, title: item.title, posterPath: item.posterPath, season: item.season, episode: item.episode, providerId: activeProvider.rawValue, positionSec: localPositionSec, anchorMs: anchorMsOverride ?? nowMs, isPlaying: localIsPlaying, isBuffering: isBufferingOverride, reactionEmoji: reactionEmoji, updatedBy: currentProfile.rawValue, sentAtMs: nowMs))
    }
    private func broadcastPresence() {
        guard let item = activeItem else { return }
        lastPresenceBroadcastAt = Date()
        onBroadcastPresence?(CinemaWatchPresencePacket(profile: currentProfile.rawValue, sessionId: activeSessionId, mediaType: item.mediaType.rawValue, externalId: item.externalId, title: item.title, season: item.season, episode: item.episode, providerId: activeProvider.rawValue, positionSec: localPositionSec, isPlaying: localIsPlaying, isInWatchTogether: isWatchTogetherActive, updatedAtMs: Date().timeIntervalSince1970 * 1000, isBuffering: isBuffering))
    }
    private func makePresence(from p: WatchTogetherPacket) -> CinemaWatchPresencePacket {
        CinemaWatchPresencePacket(profile: p.updatedBy, sessionId: p.sessionId, mediaType: p.mediaType, externalId: p.externalId, title: p.title, season: p.season, episode: p.episode, providerId: p.providerId, positionSec: p.positionSec, isPlaying: p.isPlaying, isInWatchTogether: true, updatedAtMs: p.sentAtMs)
    }
    private func spawnFloatingReaction(emoji: String, sender: String) {
        guard !ThermalGuard.shared.isCritical else { return }
        let item = CinemaFloatingReaction(emoji: emoji, senderProfile: sender)
        if floatingReactions.count >= 6 { floatingReactions.removeFirst() }
        floatingReactions.append(item); let id = item.id
        Task { try? await Task.sleep(for: .milliseconds(1500)); floatingReactions.removeAll { $0.id == id } }
    }
    func showToast(_ message: String) {
        statusToast = message; toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .milliseconds(2600)); if !Task.isCancelled && statusToast == message { statusToast = nil } }
    }
}
