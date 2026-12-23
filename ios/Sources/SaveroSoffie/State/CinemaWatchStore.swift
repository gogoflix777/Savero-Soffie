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
    @ObservationIgnored var onSendWatchInviteToChat: ((CinemaPlaybackItem, String, EmbedProviderID) async -> Void)?
    @ObservationIgnored var onShareTitleToChat: ((CinemaDetailTarget) async -> Bool)?
    @ObservationIgnored var onRequestPartnerVoiceCall: (() -> Void)?
    @ObservationIgnored var onMinimizeActiveCall: (() -> Void)?
    @ObservationIgnored var onShowGlobalBanner: ((String) -> Void)?

    // Live State
    var isPlayerPresented = false; var activeItem: CinemaPlaybackItem? = nil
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
    var availableAudioTracks: [CinemaMediaTrackOption] = []; var selectedAudioIndex: Int = 0
    var activeSubtitleCue: String = ""
    var subtitleStyle: CinemaSubtitleStyle = CinemaSubtitleStyle.load()
    var sleepTimerMinutes: Int? = nil; var sleepTimerEndOfEpisode = false; var sleepTimerRemainingSec: Int = 0
    var showNextEpisodePrompt = false
    var partnerPresence: CinemaWatchPresencePacket? = nil
    var watchProgressList: [CinemaWatchProgressRow] = []
    var latestComments: [CinemaCommentRow] = []
    var commentsByTargetKey: [String: [CinemaCommentRow]] = [:]
    var vidFastAvailable: Bool? = nil; var floatingReactions: [CinemaFloatingReaction] = []
    var statusToast: String? = nil; var nextEpisodeHint: (season: Int, episode: Int)? = nil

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
    @ObservationIgnored private var externalSubtitleCues: [CinemaSubtitleCue] = []
    @ObservationIgnored private var userManuallyDisabledSubtitles = false
    @ObservationIgnored private var lastPositionAnchorAt: Date = Date()
    @ObservationIgnored private var rateBeforeTemp2x: Double = 1.0
    @ObservationIgnored private var dismissedNextEpForCurrent = false
    @ObservationIgnored private var lastProgressSaveAt: Date = .distantPast
    @ObservationIgnored private var lastPresenceBroadcastAt: Date = .distantPast
    @ObservationIgnored private var lastRemotePositionSec: Double = 0
    @ObservationIgnored private var lastRemoteAnchorMs: Double = 0
    @ObservationIgnored private var lastRemoteIsPlaying = true

    private init() {
        webController.onBridgeEvent = { [weak self] event in self?.handleBridgeEvent(event) }
        webController.onLoadFinished = { [weak self] in self?.handleWebViewLoadFinished() }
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
        body: String
    ) async -> Bool {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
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
                body: trimmed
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

    func closePlayer() {
        if activeItem != nil { persistProgressToSupabase(force: true, completedOverride: nil) }
        if isWatchTogetherActive { broadcastSync(action: WatchTogetherPacket.Action.leave) }
        availabilityTask?.cancel(); remoteSyncGuardTask?.cancel(); toastTask?.cancel(); sleepTimerTask?.cancel()
        availabilityTask = nil; remoteSyncGuardTask = nil; toastTask = nil; sleepTimerTask = nil
        webController.teardown()
        AppOrientationController.shared.setCinemaLandscapeAllowed(false)
        currentEmbedURL = nil; isPlayerPresented = false; isWatchTogetherActive = false; activeSessionId = nil
        activeItem = nil; nextEpisodeHint = nil; vidFastAvailable = nil; floatingReactions = []
        localPositionSec = 0; localDurationSec = 0; localIsPlaying = true; isApplyingRemoteSync = false; awaitingInitialRemotePlayback = false; statusToast = nil
        resetNativePlaybackState(clearSleepTimer: true)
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

    func selectSubtitle(index: Int) {
        activeExternalSubtitleId = nil
        externalSubtitleCues = []
        externalSubtitleLoadTask?.cancel()
        externalSubtitleLoadTask = nil
        syncExternalSubtitleClock()

        selectedSubtitleIndex = index
        userManuallyDisabledSubtitles = (index < 0)
        if index < 0 { activeSubtitleCue = "" }
        webController.selectSubtitleTrack(index)
        if index < 0 {
            showToast(AppStrings.t("Subtitle mati", en: "Subtitles off"))
        } else if let track = availableSubtitles.first(where: { $0.index == index }) {
            showToast("Subtitle: \(track.label)")
        }
    }

    func selectExternalSubtitle(_ track: CinemaExternalSubtitleTrack, silent: Bool = false) {
        userManuallyDisabledSubtitles = false
        selectedSubtitleIndex = -1
        webController.selectSubtitleTrack(-1)
        activeExternalSubtitleId = track.id
        externalSubtitleCues = []
        activeSubtitleCue = ""
        isLoadingExternalSubtitles = true

        externalSubtitleLoadTask?.cancel()
        let expectedId = track.id
        externalSubtitleLoadTask = Task { [weak self] in
            let cues = await CinemaExternalSubtitleService.shared.loadCues(for: track)
            guard let self, !Task.isCancelled, self.activeExternalSubtitleId == expectedId else { return }
            self.isLoadingExternalSubtitles = false
            self.externalSubtitleCues = cues
            self.refreshExternalSubtitleCue(at: self.estimatedPlaybackSeconds())
            self.syncExternalSubtitleClock()
            if !cues.isEmpty && !silent {
                self.showToast(AppStrings.t("Subtitle API: \(track.label)", en: "API Subtitles: \(track.label)"))
            } else if cues.isEmpty && !silent {
                self.showToast(AppStrings.t("Gagal memuat file subtitle", en: "Failed to load subtitle file"))
            }
        }
    }

    func adjustSubtitleOffset(delta: Double) {
        let next = max(-5.0, min(5.0, ((subtitleOffsetSec + delta) * 4.0).rounded() / 4.0))
        subtitleOffsetSec = next
        refreshExternalSubtitleCue(at: estimatedPlaybackSeconds())
    }

    func resetSubtitleOffset() {
        subtitleOffsetSec = 0
        refreshExternalSubtitleCue(at: estimatedPlaybackSeconds())
    }

    private func loadExternalSubtitlesInBackground(for item: CinemaPlaybackItem) {
        externalSubtitleFetchTask?.cancel()
        externalSubtitleFallbackTask?.cancel()
        externalSubtitles = []
        isLoadingExternalSubtitles = true
        let expectedItemId = item.id
        let expectedSeason = item.season
        let expectedEpisode = item.episode

        externalSubtitleFetchTask = Task { [weak self] in
            let tracks = await CinemaExternalSubtitleService.shared.fetchTracks(for: item)
            guard let self, !Task.isCancelled,
                  self.activeItem?.id == expectedItemId,
                  self.activeItem?.season == expectedSeason,
                  self.activeItem?.episode == expectedEpisode else { return }
            self.externalSubtitles = tracks
            self.isLoadingExternalSubtitles = false
            self.maybeAutoActivateExternalSubtitle()
        }
    }

    private func scheduleExternalSubtitleFallbackCheck() {
        externalSubtitleFallbackTask?.cancel()
        externalSubtitleFallbackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            guard let self, !Task.isCancelled else { return }
            self.maybeAutoActivateExternalSubtitle()
        }
    }

    private func maybeAutoActivateExternalSubtitle() {
        guard isPlayerPresented,
              isVideoElementReady,
              !userManuallyDisabledSubtitles,
              availableSubtitles.isEmpty,
              selectedSubtitleIndex < 0,
              activeExternalSubtitleId == nil,
              !externalSubtitles.isEmpty else {
            return
        }
        // Auto-select Indonesian first, else English, else top available API track
        let preferred = externalSubtitles.first(where: { $0.languageCode == "id" })
            ?? externalSubtitles.first(where: { $0.languageCode == "en" })
            ?? externalSubtitles[0]
        selectExternalSubtitle(preferred, silent: false)
    }

    private func estimatedPlaybackSeconds() -> Double {
        guard localIsPlaying else { return localPositionSec }
        let elapsed = max(0, min(2.0, Date().timeIntervalSince(lastPositionAnchorAt)))
        let effRate = isTemp2xActive ? 2.0 : playbackRate
        return localPositionSec + elapsed * effRate
    }

    private func refreshExternalSubtitleCue(at seconds: Double) {
        guard activeExternalSubtitleId != nil, !externalSubtitleCues.isEmpty else { return }
        let cue = CinemaExternalSubtitleService.activeCueText(in: externalSubtitleCues, at: seconds + subtitleOffsetSec)
        if activeSubtitleCue != cue {
            activeSubtitleCue = cue
        }
    }

    private func syncExternalSubtitleClock() {
        let shouldRun = isPlayerPresented && localIsPlaying && activeExternalSubtitleId != nil && !externalSubtitleCues.isEmpty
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
    }

    private func resetNativePlaybackState(clearSleepTimer: Bool) {
        isVideoElementReady = false
        isBuffering = false
        isTemp2xActive = false
        rateBeforeTemp2x = playbackRate
        showWebControlsFallback = false
        availableSubtitles = []
        selectedSubtitleIndex = -1
        externalSubtitles = []
        activeExternalSubtitleId = nil
        isLoadingExternalSubtitles = false
        subtitleOffsetSec = 0.0
        externalSubtitleCues = []
        userManuallyDisabledSubtitles = false
        externalSubtitleFetchTask?.cancel(); externalSubtitleFetchTask = nil
        externalSubtitleLoadTask?.cancel(); externalSubtitleLoadTask = nil
        externalSubtitleClockTask?.cancel(); externalSubtitleClockTask = nil
        externalSubtitleFallbackTask?.cancel(); externalSubtitleFallbackTask = nil
        availableAudioTracks = []
        selectedAudioIndex = 0
        activeSubtitleCue = ""
        showNextEpisodePrompt = false
        dismissedNextEpForCurrent = false
        if clearSleepTimer {
            sleepTimerTask?.cancel()
            sleepTimerTask = nil
            sleepTimerMinutes = nil
            sleepTimerEndOfEpisode = false
            sleepTimerRemainingSec = 0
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
        loadExternalSubtitlesInBackground(for: item)
        showToast(item.mediaType == .anime ? "Ep \(item.episode) · \((item.animeAudio ?? .sub).label)" : "S\(item.season) E\(item.episode)")
        if broadcast && isWatchTogetherActive {
            broadcastSync(action: WatchTogetherPacket.Action.switchEpisode)
            patchActiveSession(season: item.season, episode: item.episode, animeAudio: item.animeAudio?.rawValue, positionSec: 0)
        }
    }

    func playNextEpisode() {
        guard let item = activeItem, item.mediaType != .movie else { return }
        if let h = nextEpisodeHint { selectEpisode(season: h.season, episode: h.episode) }
        else { selectEpisode(season: item.season, episode: item.episode + 1) }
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
        if event.event == "subtitle_cue" {
            // Only overwrite cue from WebView when external API subtitle is NOT active
            if activeExternalSubtitleId == nil {
                activeSubtitleCue = event.subtitleCue ?? ""
            }
            return
        }
        if let subs = event.subtitles { availableSubtitles = subs }
        if let selSub = event.selectedSubtitle, activeExternalSubtitleId == nil { selectedSubtitleIndex = selSub }
        if let auds = event.audioTracks { availableAudioTracks = auds }
        if let selAud = event.selectedAudio { selectedAudioIndex = selAud }
        if event.event == "tracks_update" { return }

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
            if becameReady {
                webController.setProviderChromeHidden(!showWebControlsFallback)
                if isAspectFill { webController.sendAspectFill(true) }
                if playbackRate != 1.0 && !isTemp2xActive { webController.sendPlaybackRate(playbackRate) }
                scheduleExternalSubtitleFallbackCheck()
            }
        }
        if let buf = event.isBuffering { isBuffering = buf }
        if let r = event.playbackRate, r > 0, !isTemp2xActive { playbackRate = r }
        if let t = event.currentTime, t >= 0 {
            localPositionSec = t
            lastPositionAnchorAt = Date()
            refreshExternalSubtitleCue(at: t)
        }
        if let d = event.duration, d > 0 { localDurationSec = d }
        if let p = event.isPlaying {
            localIsPlaying = p
            syncExternalSubtitleClock()
        }
        if var item = activeItem, item.mediaType != .movie {
            if let s = event.season, s > 0 { item.season = s }; if let e = event.episode, e > 0 { item.episode = e }; activeItem = item
            if localDurationSec > 120 && (localDurationSec - localPositionSec) <= 30 && !dismissedNextEpForCurrent {
                showNextEpisodePrompt = true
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
        case WatchTogetherPacket.Action.open: partnerPresence = makePresence(from: p)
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
        resetNativePlaybackState(clearSleepTimer: false)
        activeItem = item; activeProvider = provider; vidSrcMirrorIndex = 0; isWatchTogetherActive = isWatchTogether; activeSessionId = sessionId
        localPositionSec = max(0, item.startAtSeconds); localDurationSec = knownDurationSec(for: item); localIsPlaying = true; nextEpisodeHint = nil; vidFastAvailable = nil
        guard let url = buildEmbedURL(provider: provider, item: item, startAt: item.startAtSeconds >= 5 ? item.startAtSeconds : nil, waveServer: embedWaveServer, mirrorIndex: 0) else {
            showToast(AppStrings.t("Tautan streaming belum tersedia", en: "Stream link unavailable")); return
        }
        currentEmbedURL = url; isPlayerPresented = true; webController.reload(url: url, provider: provider)
        persistProgressToSupabase(force: true, completedOverride: false); broadcastPresence(); checkVidFastAvailability(for: item); enrichMetadataIfNeeded(for: item)
        loadExternalSubtitlesInBackground(for: item)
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
    private func broadcastSync(action: String, reactionEmoji: String? = nil) {
        guard let item = activeItem, let sid = activeSessionId else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        onBroadcastSync?(WatchTogetherPacket(sessionId: sid, action: action, mediaType: item.mediaType.rawValue, externalId: item.externalId, tmdbId: item.tmdbId, imdbId: item.imdbId, malId: item.malId, animeAudio: item.animeAudio?.rawValue, title: item.title, posterPath: item.posterPath, season: item.season, episode: item.episode, providerId: activeProvider.rawValue, positionSec: localPositionSec, anchorMs: nowMs, isPlaying: localIsPlaying, reactionEmoji: reactionEmoji, updatedBy: currentProfile.rawValue, sentAtMs: nowMs))
    }
    private func broadcastPresence() {
        guard let item = activeItem else { return }
        lastPresenceBroadcastAt = Date()
        onBroadcastPresence?(CinemaWatchPresencePacket(profile: currentProfile.rawValue, sessionId: activeSessionId, mediaType: item.mediaType.rawValue, externalId: item.externalId, title: item.title, season: item.season, episode: item.episode, providerId: activeProvider.rawValue, positionSec: localPositionSec, isPlaying: localIsPlaying, isInWatchTogether: isWatchTogetherActive, updatedAtMs: Date().timeIntervalSince1970 * 1000))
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
