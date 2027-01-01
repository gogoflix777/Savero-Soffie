import CoreLocation
import Foundation
import Network
import Observation
import Supabase

/// Granular domain refresh buckets dispatched by `RealtimeCoordinator` based on PostgreSQL table changes.
enum RealtimeSyncDomain: Hashable, Sendable {
    case calls
    case chat
    case location
    case coupleHub
    case agendaCycle
    case music
    case fullFallback
}

/// Owns the single Supabase Realtime (`postgres_changes`) socket, single Broadcast (`couple-ephemeral-chat`) socket,
/// `NWPathMonitor` Wi-Fi↔Cellular recovery, `SmartLocationEngine` wiring, and table-aware debounced domain dispatch.
@MainActor
@Observable
final class RealtimeCoordinator {
    @ObservationIgnored private let session: AppSessionStore
    @ObservationIgnored private let router: AppRouterState
    @ObservationIgnored private let chat: ChatStore
    @ObservationIgnored private let locationMap: LocationMapStore
    @ObservationIgnored private let coupleHub: CoupleHubStore
    @ObservationIgnored private let agendaCycle: AgendaCycleStore
    @ObservationIgnored private let musicLibrary: MusicLibraryStore

    @ObservationIgnored private var realtimeTask: Task<Void, Never>?
    @ObservationIgnored private var broadcastTask: Task<Void, Never>?
    @ObservationIgnored private var debouncedFlushTask: Task<Void, Never>?
    @ObservationIgnored private var pendingDomains: Set<RealtimeSyncDomain> = []
    @ObservationIgnored private var realtimeChannel: RealtimeChannelV2?
    @ObservationIgnored private var ephemeralChannel: RealtimeChannelV2?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var wasNetworkDisconnected = false
    @ObservationIgnored private var lastNetworkInterfaceKey = ""
    @ObservationIgnored private var lastRealtimeRecoveryAt: Date = .distantPast
    @ObservationIgnored private var lastPesanFullRefreshAt: Date = .distantPast

    init(
        session: AppSessionStore,
        router: AppRouterState,
        chat: ChatStore,
        locationMap: LocationMapStore,
        coupleHub: CoupleHubStore,
        agendaCycle: AgendaCycleStore,
        musicLibrary: MusicLibraryStore
    ) {
        self.session = session
        self.router = router
        self.chat = chat
        self.locationMap = locationMap
        self.coupleHub = coupleHub
        self.agendaCycle = agendaCycle
        self.musicLibrary = musicLibrary
        wireCrossStoreCallbacks()
    }

    private func wireCrossStoreCallbacks() {
        locationMap.partnerDisplayNameProvider = { [weak chat] in
            chat?.partnerDisplayName ?? ""
        }
        agendaCycle.partnerDisplayNameProvider = { [weak chat] in
            chat?.partnerDisplayName ?? ""
        }
        agendaCycle.chatEventMessagesProvider = { [weak chat] in
            chat?.allChatEventMessages ?? []
        }
        coupleHub.onAppendChatMessage = { [weak chat] msg in
            chat?.appendPersistedMessage(msg)
        }
        coupleHub.onClearChatSavedGalleryBadge = { [weak chat] galleryId in
            chat?.clearSavedGalleryLink(galleryId: galleryId)
        }
        coupleHub.onRefreshAfterStreakRestore = { [weak self] in
            await self?.refreshBerandaData()
        }
        coupleHub.onBroadcastInstantPosted = { [weak self] checkin in
            guard let bChannel = self?.ephemeralChannel else { return }
            Task {
                try? await bChannel.broadcast(event: "instant_posted", message: checkin)
            }
        }
        chat.onBroadcastEphemeral = { [weak self] item in
            guard let bChannel = self?.ephemeralChannel else { return }
            Task {
                try? await bChannel.broadcast(event: "ephemeral", message: item)
            }
        }
        musicLibrary.onBroadcastSongNote = { [weak self] note in
            guard let bChannel = self?.ephemeralChannel else { return }
            Task {
                try? await bChannel.broadcast(event: "music_song_note", message: note)
            }
        }
        musicLibrary.wireMusicPlayerCallbacks(
            onBroadcastJam: { [weak self] packet in
                guard let bChannel = self?.ephemeralChannel else { return }
                Task {
                    try? await bChannel.broadcast(event: "music_jam", message: packet)
                }
            },
            onBroadcastPresence: { [weak self] packet in
                guard let bChannel = self?.ephemeralChannel else { return }
                Task {
                    try? await bChannel.broadcast(event: "music_presence", message: packet)
                }
            }
        )
        wireCinemaWatchCallbacks()
        session.onGuestModeEnabled = { [weak router] in
            if router?.agendaSubTab == .siklus {
                router?.agendaSubTab = .jadwal
            }
        }
        session.onAccountHydrated = { [weak self] in
            guard let self else { return }
            self.agendaCycle.invalidateLoadedDomains()
            self.locationMap.invalidatePinsCache()
            // Start Realtime & Broadcast sockets FIRST so incoming messages/Instants arrive even during cold launch!
            self.startRealtimeListener()
            // Tier 1: Ultra-fast critical inbox/Instant/location/call data (~250ms)
            await self.refreshCriticalStartupData()
            // Tier 2: Deferred heavy history/music/fog/gallery in background (0 blocking!)
            Task { [weak self] in
                await self?.refreshDeferredBackgroundData()
            }
        }
        session.onProfileSwitched = { [weak self] in
            await self?.refreshMimoOSData()
        }
        session.onSignedOut = { [weak self] in
            guard let self else { return }
            self.stopRealtimeListener(stopNetworkMonitor: true)
            CinemaWatchStore.shared.closePlayer()
            CinemaWatchStore.shared.watchProgressList = []
            CinemaWatchStore.shared.partnerPresence = nil
            self.coupleHub.clearOnSignOut()
            self.locationMap.clearOnSignOut()
            self.agendaCycle.clearOnSignOut()
        }
    }

    private func wireCinemaWatchCallbacks() {
        let cinema = CinemaWatchStore.shared
        cinema.activeProfileProvider = { [weak session] in
            session?.activeProfile ?? .savero
        }
        cinema.onBroadcastSync = { [weak self] packet in
            guard let bChannel = self?.ephemeralChannel else { return }
            Task {
                try? await bChannel.broadcast(event: "cinema_watch_sync", message: packet)
            }
        }
        cinema.onBroadcastPresence = { [weak self] packet in
            guard let bChannel = self?.ephemeralChannel else { return }
            Task {
                try? await bChannel.broadcast(event: "cinema_watch_presence", message: packet)
            }
        }
        cinema.onBroadcastDanmaku = { [weak self] row in
            guard let bChannel = self?.ephemeralChannel else { return }
            Task {
                try? await bChannel.broadcast(event: "cinema_danmaku", message: row)
            }
        }
        cinema.onBroadcastDanmakuDelete = { [weak self] id in
            guard let bChannel = self?.ephemeralChannel else { return }
            struct DeletePacket: Codable, Sendable { let id: String }
            Task {
                try? await bChannel.broadcast(event: "cinema_danmaku_delete", message: DeletePacket(id: id))
            }
        }
        cinema.onBroadcastDanmakuClear = { [weak self] profile, mediaType, externalId, season, episode in
            guard let bChannel = self?.ephemeralChannel else { return }
            struct ClearPacket: Codable, Sendable {
                let profile, media_type, external_id: String
                let season, episode: Int
            }
            Task {
                try? await bChannel.broadcast(
                    event: "cinema_danmaku_clear_profile",
                    message: ClearPacket(profile: profile, media_type: mediaType, external_id: externalId, season: season, episode: episode)
                )
            }
        }
        cinema.onBroadcastDanmakuPin = { [weak self] id, isPinned in
            guard let bChannel = self?.ephemeralChannel else { return }
            struct PinPacket: Codable, Sendable { let id: String; let is_pinned: Bool }
            Task {
                try? await bChannel.broadcast(event: "cinema_danmaku_pin", message: PinPacket(id: id, is_pinned: isPinned))
            }
        }
        cinema.onSendWatchInviteToChat = { [weak self] item, sessionId, provider in
            await self?.sendWatchInviteToChat(item: item, sessionId: sessionId, provider: provider)
        }
        cinema.onShareTitleToChat = { [weak self] target in
            guard let self else { return false }
            return await self.sendCinemaShareCardToChat(target: target)
        }
        cinema.onShowGlobalBanner = { [weak session] message in
            session?.showBanner(message)
        }
    }

    private func sendCinemaShareCardToChat(target: CinemaDetailTarget) async -> Bool {
        let sender = session.activeProfile
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: sender)

        var comps = URLComponents()
        comps.scheme = "saverosoffie"
        comps.host = "cinema"
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "detail", value: "1"),
            URLQueryItem(name: "type", value: target.mediaType.rawValue),
            URLQueryItem(name: "title", value: target.title)
        ]
        if let tmdb = target.tmdbId, tmdb > 0 { queryItems.append(URLQueryItem(name: "tmdb", value: String(tmdb))) }
        if let mal = target.malId, mal > 0 { queryItems.append(URLQueryItem(name: "mal", value: String(mal))) }
        if let poster = target.posterURL, !poster.isEmpty { queryItems.append(URLQueryItem(name: "poster", value: poster)) }
        if let backdrop = target.backdropURL, !backdrop.isEmpty { queryItems.append(URLQueryItem(name: "backdrop", value: backdrop)) }
        if let year = target.year, year > 1900 { queryItems.append(URLQueryItem(name: "year", value: String(year))) }
        if let rating = target.rating, rating > 0 { queryItems.append(URLQueryItem(name: "rating", value: String(format: "%.1f", rating))) }
        if let dur = target.durationText?.trimmingCharacters(in: .whitespacesAndNewlines), !dur.isEmpty {
            queryItems.append(URLQueryItem(name: "duration", value: dur))
        }
        if let studio = target.studioName?.trimmingCharacters(in: .whitespacesAndNewlines), !studio.isEmpty {
            queryItems.append(URLQueryItem(name: "studio", value: studio))
        }
        if !target.platforms.isEmpty {
            let rawList = target.platforms.prefix(3).map(\.rawValue).joined(separator: ",")
            queryItems.append(URLQueryItem(name: "platforms", value: rawList))
        }
        if let ov = target.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !ov.isEmpty {
            let trimmedOv = ov.count > 180 ? String(ov.prefix(177)) + "…" : ov
            queryItems.append(URLQueryItem(name: "overview", value: trimmedOv))
        }
        comps.queryItems = queryItems

        let metaParts = [
            target.mediaType.label,
            target.year.flatMap { $0 > 1900 ? "\($0)" : nil },
            target.durationText.flatMap { $0.isEmpty ? nil : $0 },
            target.rating.flatMap { $0 > 0 ? String(format: "★ %.1f", $0) : nil }
        ].compactMap { $0 }
        let subtitle = metaParts.joined(separator: " · ")

        let card = ChatRichCard(
            kind: "cinema_share",
            kickerLeft: AppStrings.t("Rekomendasi Sinema", en: "Cinema Share"),
            kickerRight: target.mediaType.label,
            title: target.title,
            subtitle: subtitle.isEmpty ? AppStrings.t("Ketuk untuk lihat detail & tonton", en: "Tap to view details & watch") : subtitle,
            actionLabel: AppStrings.t("Lihat Detail", en: "View Details"),
            actionTarget: "cinema_share|\(target.id)",
            actionURL: comps.url?.absoluteString
        )

        do {
            let saved = try await SupabaseService.shared.sendChatMessage(
                threadId: coupleTid,
                senderRole: sender.rawValue,
                body: AppStrings.t("Bagikan tontonan: \(target.title)", en: "Shared title: \(target.title)"),
                thoughtSummary: "cinema_share:\(target.id)",
                card: card,
                kind: "card"
            )
            chat.appendPersistedMessage(saved)
            await PushNotifyService.shared.notifyPartner(
                sender: sender,
                title: AppStrings.t("\(sender.rawValue) · Sinema", en: "\(sender.rawValue) · Cinema"),
                subtitle: target.title,
                body: AppStrings.t("Membagikan \"\(target.title)\" ke chat. Ketuk untuk lihat detail!", en: "Shared \"\(target.title)\" in chat. Tap to view details!"),
                deepLink: comps.url?.absoluteString ?? "saverosoffie://cinema",
                group: "SaveroSoffie-Cinema"
            )
            return true
        } catch {
            return false
        }
    }

    private func sendWatchInviteToChat(
        item: CinemaPlaybackItem,
        sessionId: String,
        provider: EmbedProviderID
    ) async {
        let sender = session.activeProfile
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: sender)

        var comps = URLComponents()
        comps.scheme = "saverosoffie"
        comps.host = "cinema"
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "watch", value: sessionId),
            URLQueryItem(name: "type", value: item.mediaType.rawValue),
            URLQueryItem(name: "id", value: item.externalId),
            URLQueryItem(name: "s", value: String(item.season)),
            URLQueryItem(name: "e", value: String(item.episode)),
            URLQueryItem(name: "provider", value: provider.rawValue)
        ]
        if let tmdbId = item.tmdbId {
            queryItems.append(URLQueryItem(name: "tmdb", value: String(tmdbId)))
        }
        if let imdbId = item.imdbId, !imdbId.isEmpty {
            queryItems.append(URLQueryItem(name: "imdb", value: imdbId))
        }
        if let malId = item.malId {
            queryItems.append(URLQueryItem(name: "mal", value: String(malId)))
        }
        if let animeAudio = item.animeAudio {
            queryItems.append(URLQueryItem(name: "audio", value: animeAudio.rawValue))
        }
        if let posterPath = item.posterPath, !posterPath.isEmpty {
            queryItems.append(URLQueryItem(name: "poster", value: posterPath))
        }
        comps.queryItems = queryItems

        let episodeSummary: String = {
            switch item.mediaType {
            case .movie:
                return AppStrings.t("Film · \(provider.capability.label)", en: "Movie · \(provider.capability.label)")
            case .tv:
                return "S\(item.season) E\(item.episode) · \(provider.capability.label)"
            case .anime:
                return "Ep \(item.episode) · \((item.animeAudio ?? .sub).label) · \(provider.capability.label)"
            }
        }()

        let bodyPreview: String = {
            switch item.mediaType {
            case .movie:
                return AppStrings.t("Nonton bareng: \(item.title)", en: "Watch Together: \(item.title)")
            case .tv:
                return AppStrings.t("Nonton bareng: \(item.title) (S\(item.season) E\(item.episode))", en: "Watch Together: \(item.title) (S\(item.season) E\(item.episode))")
            case .anime:
                return AppStrings.t("Nonton bareng: \(item.title) (Ep \(item.episode))", en: "Watch Together: \(item.title) (Ep \(item.episode))")
            }
        }()

        let card = ChatRichCard(
            kind: "watch_together",
            kickerLeft: AppStrings.t("Nonton Bareng", en: "Watch Together"),
            kickerRight: provider.displayName,
            title: item.title,
            subtitle: episodeSummary,
            actionLabel: AppStrings.t("Gabung Nonton", en: "Join Watch"),
            actionTarget: "watch_together|\(sessionId)",
            actionURL: comps.url?.absoluteString ?? "saverosoffie://cinema?watch=\(sessionId)"
        )

        if let saved = try? await SupabaseService.shared.sendChatMessage(
            threadId: coupleTid,
            senderRole: sender.rawValue,
            body: bodyPreview,
            thoughtSummary: "watch_together:\(sessionId)",
            card: card,
            kind: "card"
        ) {
            chat.appendPersistedMessage(saved)
        }

        await PushNotifyService.shared.notifyPartner(
            sender: sender,
            title: AppStrings.t("\(sender.rawValue) · Nonton Bareng", en: "\(sender.rawValue) · Watch Together"),
            subtitle: item.title,
            body: AppStrings.t(
                "Ngajak nonton \"\(item.title)\" bareng di \(provider.displayName). Ketuk untuk langsung gabung!",
                en: "Invited you to watch \"\(item.title)\" together on \(provider.displayName). Tap to join!"
            ),
            deepLink: "saverosoffie://cinema?watch=\(sessionId)",
            group: "SaveroSoffie-Cinema"
        )
    }

    // MARK: - Coordinated Tiered Domain Hydration (Sub-Second Startup + Fast Delta Sync)

    func refreshCriticalStartupData() async {
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: session.activeProfile)
        let mimoTid = ChatThreadKind.mimo.dbThreadId(for: session.activeProfile)

        async let checkinsTask = SupabaseService.shared.loadLatestDailyCheckins(limit: 40)
        async let repliesTask = SupabaseService.shared.loadInstantReplies()
        async let heartTask = SupabaseService.shared.loadDailyHeartProgress()
        async let nickTask = SupabaseService.shared.loadPartnerNicknames()
        async let coupleChatTask = SupabaseService.shared.loadChatMessages(threadId: coupleTid, limit: 30)
        async let mimoChatTask = SupabaseService.shared.loadChatMessages(threadId: mimoTid, limit: 30)
        async let locTask = SupabaseService.shared.loadLiveLocations()
        async let notesTask = SupabaseService.shared.loadCoupleNotes()
        async let callTask = CallService.shared.fetchLatestOpenSession()

        if let latestLogs = try? await checkinsTask { coupleHub.mergeLatestCheckins(latestLogs) }
        if let replies = try? await repliesTask { coupleHub.instantReplies = replies }
        if let history = try? await heartTask {
            coupleHub.dailyHeartHistory = history
            var progress: [CoupleProfile: Double] = [.savero: 0, .soffie: 0]
            let today = session.todayJakarta
            for entry in history where entry.progressDate == today {
                progress[entry.profile] = max(progress[entry.profile] ?? 0, entry.percentage)
            }
            coupleHub.heartProgress = progress
        }
        if let n = try? await nickTask { chat.partnerNicknames = n }
        if let c = try? await coupleChatTask { chat.mergeLatestMessages(threadId: coupleTid, latestBatch: c) }
        if let m = try? await mimoChatTask { chat.mergeLatestMessages(threadId: mimoTid, latestBatch: m) }
        if let l = try? await locTask { locationMap.applyLiveLocations(l) }
        if let notes = try? await notesTask { chat.coupleNotes = notes }
        let latestCall = await callTask
        chat.applySyncedCallSession(latestCall)
        lastPesanFullRefreshAt = Date()
    }

    func refreshDeferredBackgroundData() async {
        await refreshBerandaData()
    }

    func refreshInstantsFast() async {
        async let checkinsTask = SupabaseService.shared.loadLatestDailyCheckins(limit: 16)
        async let repliesTask = SupabaseService.shared.loadInstantReplies()
        if let latest = try? await checkinsTask {
            coupleHub.mergeLatestCheckins(latest)
        }
        if let replies = try? await repliesTask {
            coupleHub.instantReplies = replies
        }
    }

    func refreshBerandaData() async {
        do {
            async let dailyTask = SupabaseService.shared.loadCoupleDaily()
            async let heartTask = SupabaseService.shared.loadDailyHeartProgress()
            async let meetingFillTask = SupabaseService.shared.loadMeetingFillProgress()
            async let repliesTask = SupabaseService.shared.loadInstantReplies()
            async let movieNightTask = SupabaseService.shared.loadMovieNightPlan()
            async let pinsTask = SupabaseService.shared.loadMemoryPins()

            let daily = try await dailyTask
            let history = try await heartTask
            let meetingFills = try await meetingFillTask
            let replies = try? await repliesTask

            coupleHub.applyDailyPayload(
                logs: daily.logs,
                restores: daily.restores,
                meetings: daily.meetings,
                heartHistory: history,
                meetingFills: meetingFills,
                replies: replies
            )
            agendaCycle.movieNightPlan = try? await movieNightTask
            if let fetchedPins = try? await pinsTask {
                await locationMap.applyPins(fetchedPins)
            }

            await refreshMimoOSData()
        } catch {
            session.showBanner("Sinkronisasi tertunda: \(error.localizedDescription)")
        }
    }

    func refreshMimoOSData() async {
        let coupleTid = ChatThreadKind.partner.dbThreadId(for: session.activeProfile)
        let mimoTid = ChatThreadKind.mimo.dbThreadId(for: session.activeProfile)
        async let nickTask = SupabaseService.shared.loadPartnerNicknames()
        async let coupleChatTask = SupabaseService.shared.loadChatMessages(threadId: coupleTid, limit: 30)
        async let mimoChatTask = SupabaseService.shared.loadChatMessages(threadId: mimoTid, limit: 30)
        async let locTask = SupabaseService.shared.loadLiveLocations()
        async let placesTask = SupabaseService.shared.loadKnownPlaces()
        async let watchesTask = SupabaseService.shared.loadLocationWatchAlerts()
        async let galleryTask = SupabaseService.shared.loadGalleryMemories()
        async let shiftsTask = SupabaseService.shared.loadWorkShifts()
        async let remTask = SupabaseService.shared.loadReminders()
        async let coreTask = SupabaseService.shared.loadMimoCoreMemory()
        async let notesTask = SupabaseService.shared.loadCoupleNotes()
        async let tokenTask = SupabaseService.shared.loadTodayTokenUsage(dateYMD: session.todayJakarta)
        async let fogTask = SupabaseService.shared.loadVisitedFogCells()
        async let musicTask = SupabaseService.shared.loadCoupleMusicTracks()
        async let playlistsTask = SupabaseService.shared.loadCoupleMusicPlaylists()
        async let tasteTask = SupabaseService.shared.loadMusicTasteSignals(limit: 200)
        async let listenStatesTask = SupabaseService.shared.loadMusicListeningStates()
        async let playHistoryTask = SupabaseService.shared.loadMusicPlayHistory(limit: 120)
        async let followedArtistsTask = SupabaseService.shared.loadFollowedArtists()
        async let songNotesTask = SupabaseService.shared.loadRecentMusicSongNotes(limit: 30)
        async let callTask = CallService.shared.fetchLatestOpenSession()

        if let n = try? await nickTask { chat.partnerNicknames = n }
        if let c = try? await coupleChatTask { chat.mergeLatestMessages(threadId: coupleTid, latestBatch: c) }
        if let m = try? await mimoChatTask { chat.mergeLatestMessages(threadId: mimoTid, latestBatch: m) }
        if let l = try? await locTask { locationMap.applyLiveLocations(l) }
        if let p = try? await placesTask { locationMap.applyKnownPlaces(p) }
        if let w = try? await watchesTask { locationMap.applyWatchAlerts(w) }
        if let g = try? await galleryTask { coupleHub.applyGalleryMemories(g) }
        if let s = try? await shiftsTask { agendaCycle.workShifts = s }
        if let r = try? await remTask { agendaCycle.reminders = r }
        if let core = try? await coreTask { chat.mimoCoreMemory = core }
        if let notes = try? await notesTask { chat.coupleNotes = notes }
        if let tok = try? await tokenTask { chat.todayTokenUsage = tok }
        if let fog = try? await fogTask { locationMap.visitedFogCells = fog }

        let tracks = try? await musicTask
        let playlists = try? await playlistsTask
        let signals = try? await tasteTask
        let states = try? await listenStatesTask
        let history = try? await playHistoryTask
        let artists = try? await followedArtistsTask
        let songNotes = try? await songNotesTask
        musicLibrary.applyHydratedMusic(
            tracks: tracks,
            playlists: playlists,
            signals: signals,
            states: states,
            history: history,
            artists: artists,
            songNotes: songNotes
        )

        let latestCall = await callTask
        chat.applySyncedCallSession(latestCall)

        agendaCycle.syncDeviceSchedules()
        chat.runStartupMaintenanceIfNeeded()
        await CinemaWatchStore.shared.loadWatchProgress()
    }

    func ensureTabLoaded(_ tab: MainTab) async {
        switch tab {
        case .pesan:
            let now = Date()
            if now.timeIntervalSince(lastPesanFullRefreshAt) > 45 {
                lastPesanFullRefreshAt = now
                await refreshCriticalStartupData()
            }
        case .peta:
            await locationMap.loadMapTab()
        case .hiburan:
            async let musicTracksTask = SupabaseService.shared.loadCoupleMusicTracks()
            async let agendaTask: Void = agendaCycle.loadAgendaDomains()
            async let cinemaProgressTask: Void = CinemaWatchStore.shared.loadWatchProgress()
            async let singersTask: Void = agendaCycle.ensureSingersLoaded()
            if let tracks = try? await musicTracksTask {
                musicLibrary.coupleMusicTracks = tracks
            }
            _ = await (agendaTask, cinemaProgressTask, singersTask)
        case .kita:
            if let g = try? await SupabaseService.shared.loadGalleryMemories() {
                coupleHub.applyGalleryMemories(g)
            }
        case .agenda:
            await agendaCycle.loadAgendaDomains()
        }
    }

    func adminHardResyncAll() async {
        guard session.isAdminActive else { return }
        agendaCycle.invalidateLoadedDomains()
        locationMap.invalidatePinsCache()
        await ensureRealtimeConnectedAndResync(reason: "admin_hard_resync", forceReconnect: true)
        await refreshBerandaData()
        await agendaCycle.loadAgendaDomains(force: true)
        agendaCycle.syncDeviceSchedules()
        Haptics.success()
        session.showBanner(AppStrings.t("Seluruh data, Realtime & Kalender tersinkron ulang", en: "All data, Realtime & Calendar resynced"))
    }

    // MARK: - Realtime Listener, Broadcast & Network Recovery

    func startRealtimeListener() {
        stopRealtimeListener()

        SmartLocationEngine.shared.configure(
            profileProvider: { [weak session] in session?.activeProfile },
            partnerLocationProvider: { [weak self] in
                guard let self else { return nil }
                return self.locationMap.liveLocations[self.session.activeProfile.partner]
            },
            onUploaded: { [weak self] record in
                guard let self else { return }
                if let p = CoupleProfile(rawValue: record.profile) {
                    self.locationMap.liveLocations[p] = record
                }
                SmartLocationEngine.shared.evaluateProximity(
                    myRecord: self.locationMap.liveLocations[self.session.activeProfile],
                    partnerRecord: self.locationMap.liveLocations[self.session.activeProfile.partner]
                )
            },
            onProximityAutoMeeting: { [weak self] coord in
                guard let self else { return }
                Task { await self.coupleHub.confirmAutoProximityMeeting(at: coord, locationMap: self.locationMap) }
            },
            onEnteredFogCell: { [weak self] lat, lng, together, area in
                Task { await self?.locationMap.recordFogCellVisit(lat: lat, lng: lng, together: together, areaName: area) }
            },
            onArrivedAtDestination: { [weak self] label in
                Haptics.success()
                self?.session.showBanner(AppStrings.t("Sudah sampai di \(label) ✓", en: "Arrived at \(label) ✓"))
                if let sender = self?.session.activeProfile {
                    Task {
                        await PushNotifyService.shared.notifySafeArrival(sender: sender, placeLabel: label)
                    }
                }
            },
            onArrivedAtLandmark: { [weak self] label in
                guard let sender = self?.session.activeProfile else { return }
                Task {
                    await PushNotifyService.shared.notifySafeArrival(sender: sender, placeLabel: label)
                }
            },
            onLocationWatchTriggered: { [weak self] alert in
                guard let self else { return }
                let sender = self.session.activeProfile
                self.locationMap.locationWatchAlerts.removeAll { $0.id == alert.id }
                Task {
                    try? await SupabaseService.shared.markLocationWatchTriggered(id: alert.id)
                    await PushNotifyService.shared.notifyLocationWatchTriggered(
                        sender: sender,
                        isDeparture: alert.isDeparture,
                        placeLabel: alert.placeLabel
                    )
                }
            },
            onLowBatteryWarning: { [weak self] pct, area in
                guard let sender = self?.session.activeProfile else { return }
                Task {
                    await PushNotifyService.shared.notifyLowBattery(sender: sender, batteryPct: pct, areaLabel: area)
                }
            }
        )

        realtimeTask = Task { [weak self] in
            guard let client = SupabaseService.shared.client else { return }
            let channel = client.realtimeV2.channel("ios-couple-live")
            let changes = channel.postgresChange(AnyAction.self, schema: "public")
            try? await channel.subscribeWithError()
            await MainActor.run { self?.realtimeChannel = channel }

            for await action in changes {
                if Task.isCancelled { break }
                let tableName = Self.extractTableName(from: action)
                await MainActor.run { [weak self] in
                    self?.handlePostgresChange(tableName: tableName)
                }
            }
        }

        broadcastTask = Task { [weak self] in
            guard let client = SupabaseService.shared.client else { return }
            let bChannel = client.realtimeV2.channel("couple-ephemeral-chat")
            let ephemeralStream = bChannel.broadcastStream(event: "ephemeral")
            let instantStream = bChannel.broadcastStream(event: "instant_posted")
            let jamStream = bChannel.broadcastStream(event: "music_jam")
            let presenceStream = bChannel.broadcastStream(event: "music_presence")
            let songNoteStream = bChannel.broadcastStream(event: "music_song_note")
            let cinemaSyncStream = bChannel.broadcastStream(event: "cinema_watch_sync")
            let cinemaPresenceStream = bChannel.broadcastStream(event: "cinema_watch_presence")
            let cinemaDanmakuStream = bChannel.broadcastStream(event: "cinema_danmaku")
            let cinemaDanmakuDeleteStream = bChannel.broadcastStream(event: "cinema_danmaku_delete")
            let cinemaDanmakuClearStream = bChannel.broadcastStream(event: "cinema_danmaku_clear_profile")
            let cinemaDanmakuPinStream = bChannel.broadcastStream(event: "cinema_danmaku_pin")
            try? await bChannel.subscribeWithError()
            await MainActor.run {
                self?.ephemeralChannel = bChannel
                MusicPlayerEngine.shared.broadcastPresence()
            }

            await withTaskGroup(of: Void.self) { group in
                group.addTask { [weak self] in
                    let decoder = JSONDecoder()
                    for await message in instantStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let checkin = try? decoder.decode(DailyCheckin.self, from: data),
                           let coordinator = self {
                            await coordinator.handleBroadcastInstant(checkin)
                        }
                    }
                }
                group.addTask { [weak self] in
                    let decoder = JSONDecoder()
                    for await message in ephemeralStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let item = try? decoder.decode(EphemeralChatItem.self, from: data),
                           let coordinator = self {
                            await coordinator.handleBroadcastEphemeral(item)
                        }
                    }
                }
                group.addTask {
                    let decoder = JSONDecoder()
                    for await message in jamStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let packet = try? decoder.decode(ListenTogetherPacket.self, from: data) {
                            await MainActor.run {
                                MusicPlayerEngine.shared.handleIncomingJamPacket(packet)
                            }
                        }
                    }
                }
                group.addTask { [weak self] in
                    let decoder = JSONDecoder()
                    for await message in presenceStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let packet = try? decoder.decode(ListeningPresencePacket.self, from: data) {
                            if let coordinator = self {
                                await coordinator.handleBroadcastPresence(packet)
                            } else {
                                await MainActor.run {
                                    MusicPlayerEngine.shared.handleIncomingPresence(packet)
                                }
                            }
                        }
                    }
                }
                group.addTask { [weak self] in
                    let decoder = JSONDecoder()
                    for await message in songNoteStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let note = try? decoder.decode(MusicSongNoteRow.self, from: data),
                           let coordinator = self {
                            await coordinator.handleBroadcastSongNote(note)
                        }
                    }
                }
                group.addTask {
                    let decoder = JSONDecoder()
                    for await message in cinemaSyncStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let packet = try? decoder.decode(WatchTogetherPacket.self, from: data) {
                            await MainActor.run {
                                CinemaWatchStore.shared.handleIncomingSyncPacket(packet)
                            }
                        }
                    }
                }
                group.addTask {
                    let decoder = JSONDecoder()
                    for await message in cinemaPresenceStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let packet = try? decoder.decode(CinemaWatchPresencePacket.self, from: data) {
                            await MainActor.run {
                                CinemaWatchStore.shared.handleIncomingPresence(packet)
                            }
                        }
                    }
                }
                group.addTask {
                    let decoder = JSONDecoder()
                    for await message in cinemaDanmakuStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let row = try? decoder.decode(CinemaDanmakuRow.self, from: data) {
                            await MainActor.run {
                                CinemaWatchStore.shared.receiveDanmaku(row)
                            }
                        }
                    }
                }
                group.addTask {
                    struct DeletePacket: Decodable { let id: String }
                    let decoder = JSONDecoder()
                    for await message in cinemaDanmakuDeleteStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let pkt = try? decoder.decode(DeletePacket.self, from: data) {
                            await MainActor.run {
                                CinemaWatchStore.shared.receiveDanmakuDelete(id: pkt.id)
                            }
                        }
                    }
                }
                group.addTask {
                    struct ClearPacket: Decodable {
                        let profile, media_type, external_id: String
                        let season, episode: Int
                    }
                    let decoder = JSONDecoder()
                    for await message in cinemaDanmakuClearStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let pkt = try? decoder.decode(ClearPacket.self, from: data) {
                            await MainActor.run {
                                CinemaWatchStore.shared.receiveDanmakuClear(
                                    profile: pkt.profile,
                                    mediaType: pkt.media_type,
                                    externalId: pkt.external_id,
                                    season: pkt.season,
                                    episode: pkt.episode
                                )
                            }
                        }
                    }
                }
                group.addTask {
                    struct PinPacket: Decodable { let id: String; let is_pinned: Bool }
                    let decoder = JSONDecoder()
                    for await message in cinemaDanmakuPinStream {
                        if Task.isCancelled { break }
                        if let payloadObj = message["payload"],
                           let data = try? JSONEncoder().encode(payloadObj),
                           let pkt = try? decoder.decode(PinPacket.self, from: data) {
                            await MainActor.run {
                                CinemaWatchStore.shared.receiveDanmakuPin(id: pkt.id, isPinned: pkt.is_pinned)
                            }
                        }
                    }
                }
            }
        }

        startNetworkRecoveryMonitorIfNeeded()
    }

    private func handleBroadcastInstant(_ checkin: DailyCheckin) {
        coupleHub.receiveBroadcastInstant(checkin)
    }

    private func handleBroadcastEphemeral(_ item: EphemeralChatItem) {
        chat.receiveBroadcastEphemeral(item)
    }

    private func handleBroadcastPresence(_ packet: ListeningPresencePacket) {
        MusicPlayerEngine.shared.handleIncomingPresence(packet)
        if let tr = packet.track {
            musicLibrary.musicListeningStates[packet.profile] = MusicListeningStateRow(
                profile: packet.profile,
                youtubeVideoId: tr.youtubeVideoId ?? tr.id,
                title: tr.title,
                artist: tr.artist,
                album: tr.album,
                artworkUrl: tr.artworkUrl,
                durationSeconds: tr.durationSeconds,
                isPlaying: packet.isPlaying,
                isInJam: packet.isInJam,
                sessionId: packet.sessionId,
                updatedAt: ISO8601Cache.nowString()
            )
        }
    }

    private func handleBroadcastSongNote(_ note: MusicSongNoteRow) {
        musicLibrary.receiveSongNote(note)
    }

    private nonisolated static func extractTableName(from action: AnyAction) -> String? {
        if let table = action.rawMessage.payload["data"]?.objectValue?["table"]?.stringValue {
            return table
        }
        return action.rawMessage.payload["table"]?.stringValue
    }

    private func handlePostgresChange(tableName: String?) {
        let lower = tableName?.lowercased()
        let domain = Self.domain(forTable: lower)
        if domain == .calls {
            // Incoming/ended calls bypass debounce for instant ringing & hangup!
            Task { [weak self] in
                let latest = await CallService.shared.fetchLatestOpenSession()
                await MainActor.run { self?.chat.applySyncedCallSession(latest) }
            }
            return
        }

        // Sub-second fast paths for Instant photos, Instant replies, and Chat messages (0ms debounce!)
        if lower == "daily_checkins" || lower == "daily_checkin_replies" {
            Task { [weak self] in
                await self?.refreshInstantsFast()
            }
            return
        }
        if lower == "chat_messages" {
            Task { [weak self] in
                await self?.chat.refreshChatMessagesOnly()
            }
            return
        }
        if lower == "cinema_watch_progress" {
            Task {
                await CinemaWatchStore.shared.loadWatchProgress()
            }
            return
        }
        if lower == "cinema_comments" {
            Task {
                await CinemaWatchStore.shared.loadLatestComments()
                if let item = CinemaWatchStore.shared.activeItem {
                    await CinemaWatchStore.shared.loadComments(mediaType: item.mediaType, externalId: item.externalId)
                }
            }
            return
        }
        if lower == "cinema_danmaku_messages" {
            Task {
                if let item = CinemaWatchStore.shared.activeItem {
                    await CinemaWatchStore.shared.loadDanmaku(for: item)
                }
            }
            return
        }

        pendingDomains.insert(domain)
        debouncedFlushTask?.cancel()
        debouncedFlushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.flushPendingRealtimeDomains()
        }
    }

    private static func domain(forTable table: String?) -> RealtimeSyncDomain {
        guard let t = table?.lowercased() else { return .fullFallback }
        switch t {
        case "call_sessions":
            return .calls
        case "chat_messages", "partner_nicknames", "couple_notes", "couple_memory_core", "mimo_token_usage":
            return .chat
        case "live_locations", "known_places", "location_watch_alerts", "memory_pins", "visited_fog_cells", "arrival_events", "otw_trip_history":
            return .location
        case "daily_checkins", "daily_checkin_replies", "streak_restores", "meeting_confirmations",
             "profile_heart_progress", "profile_daily_heart_progress", "meeting_fill_progress", "couple_gallery_memories":
            return .coupleHub
        case "work_shifts", "couple_reminders", "cycle_records", "cycle_daily_logs", "intimate_logs",
             "wishlist_places", "shared_media_catalog", "movie_night_plans", "favorite_singers",
             "cinema_watch_progress", "cinema_watch_sessions", "cinema_comments":
            return .agendaCycle
        case "couple_music_tracks", "couple_music_playlists", "music_listening_state",
             "music_play_history", "music_song_notes", "music_followed_artists", "music_taste_signals":
            return .music
        default:
            return .fullFallback
        }
    }

    private func flushPendingRealtimeDomains() async {
        let batch = pendingDomains
        pendingDomains.removeAll()
        guard !batch.isEmpty else { return }

        if batch.contains(.fullFallback) {
            await refreshBerandaData()
            if router.selectedTab != .pesan {
                agendaCycle.invalidateLoadedDomains()
                await ensureTabLoaded(router.selectedTab)
            }
            return
        }

        if batch.contains(.chat) {
            await chat.refreshChatMessagesOnly()
            async let nTask = SupabaseService.shared.loadPartnerNicknames()
            async let notesTask = SupabaseService.shared.loadCoupleNotes()
            async let coreTask = SupabaseService.shared.loadMimoCoreMemory()
            async let tokTask = SupabaseService.shared.loadTodayTokenUsage(dateYMD: session.todayJakarta)
            if let n = try? await nTask { chat.partnerNicknames = n }
            if let notes = try? await notesTask { chat.coupleNotes = notes }
            if let core = try? await coreTask { chat.mimoCoreMemory = core }
            if let tok = try? await tokTask { chat.todayTokenUsage = tok }
        }
        if batch.contains(.location) {
            await locationMap.loadMapTab(forcePins: router.selectedTab == .peta)
        }
        if batch.contains(.coupleHub) {
            async let dailyTask = SupabaseService.shared.loadCoupleDaily()
            async let heartTask = SupabaseService.shared.loadDailyHeartProgress()
            async let meetingFillTask = SupabaseService.shared.loadMeetingFillProgress()
            async let repliesTask = SupabaseService.shared.loadInstantReplies()
            async let galleryTask = SupabaseService.shared.loadGalleryMemories()
            if let daily = try? await dailyTask,
               let history = try? await heartTask,
               let meetingFills = try? await meetingFillTask {
                let replies = try? await repliesTask
                coupleHub.applyDailyPayload(
                    logs: daily.logs,
                    restores: daily.restores,
                    meetings: daily.meetings,
                    heartHistory: history,
                    meetingFills: meetingFills,
                    replies: replies
                )
            }
            if let g = try? await galleryTask { coupleHub.applyGalleryMemories(g) }
        }
        if batch.contains(.agendaCycle) {
            agendaCycle.movieNightPlan = try? await SupabaseService.shared.loadMovieNightPlan()
            if router.selectedTab == .agenda {
                await agendaCycle.loadAgendaDomains(force: true)
            } else {
                agendaCycle.invalidateLoadedDomains()
                if let s = try? await SupabaseService.shared.loadWorkShifts() { agendaCycle.workShifts = s }
                if let r = try? await SupabaseService.shared.loadReminders() { agendaCycle.reminders = r }
                agendaCycle.syncDeviceSchedules()
            }
        }
        if batch.contains(.music) {
            await musicLibrary.refreshSharedMusicExperience()
        }
    }

    private func startNetworkRecoveryMonitorIfNeeded() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        let queue = DispatchQueue(label: "com.saverosoffie.netmonitor", qos: .utility)
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = (path.status == .satisfied)
            let ifaceKey: String = {
                if path.usesInterfaceType(.wifi) { return "wifi" }
                if path.usesInterfaceType(.cellular) { return "cellular" }
                if path.usesInterfaceType(.wiredEthernet) { return "eth" }
                return "other"
            }()
            Task { @MainActor [weak self] in
                guard let self, self.session.isAuthenticated else { return }
                if !isSatisfied {
                    self.wasNetworkDisconnected = true
                    return
                }
                let switchedInterface = !self.lastNetworkInterfaceKey.isEmpty && self.lastNetworkInterfaceKey != ifaceKey
                self.lastNetworkInterfaceKey = ifaceKey
                if self.wasNetworkDisconnected || switchedInterface {
                    self.wasNetworkDisconnected = false
                    await self.ensureRealtimeConnectedAndResync(reason: switchedInterface ? "interface-switch" : "network-restored", forceReconnect: true)
                }
            }
        }
        monitor.start(queue: queue)
        pathMonitor = monitor
    }

    func ensureRealtimeConnectedAndResync(reason: String, forceReconnect: Bool = false) async {
        guard session.isAuthenticated, session.accountProfile != nil || session.isAdminAccount else { return }
        let now = Date()
        if now.timeIntervalSince(lastRealtimeRecoveryAt) < 2.5 {
            return
        }
        lastRealtimeRecoveryAt = now

        let liveStale = (realtimeChannel == nil || realtimeChannel?.status != .subscribed)
        let broadcastStale = (ephemeralChannel == nil || ephemeralChannel?.status != .subscribed)
        if forceReconnect || liveStale || broadcastStale {
            startRealtimeListener()
        }

        // Fast critical refresh first (Instant/chat/notes appear within ~200ms), then deferred full sync if needed
        await refreshCriticalStartupData()
        if router.selectedTab != .pesan {
            agendaCycle.invalidateLoadedDomains()
            await ensureTabLoaded(router.selectedTab)
        }
    }

    func stopRealtimeListener(stopNetworkMonitor: Bool = false) {
        if stopNetworkMonitor {
            pathMonitor?.cancel()
            pathMonitor = nil
            wasNetworkDisconnected = false
            lastNetworkInterfaceKey = ""
        }
        debouncedFlushTask?.cancel()
        debouncedFlushTask = nil
        pendingDomains.removeAll()
        realtimeTask?.cancel()
        realtimeTask = nil
        broadcastTask?.cancel()
        broadcastTask = nil
        if let channel = realtimeChannel {
            realtimeChannel = nil
            Task {
                if let client = SupabaseService.shared.client {
                    await client.realtimeV2.removeChannel(channel)
                }
            }
        }
        if let bChannel = ephemeralChannel {
            ephemeralChannel = nil
            Task {
                if let client = SupabaseService.shared.client {
                    await client.realtimeV2.removeChannel(bChannel)
                }
            }
        }
    }
}
