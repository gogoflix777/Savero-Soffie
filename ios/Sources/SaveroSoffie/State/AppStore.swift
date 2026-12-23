import CoreLocation
import Foundation
import Observation
import SwiftUI
import UIKit

/// Stateless root Dependency Injection container & thin compatibility facade over the 8 modular `@Observable` Domain Stores.
///
/// Every stored observable property lives strictly inside its dedicated Domain Store (`session`, `router`, `chat`,
/// `locationMap`, `coupleHub`, `agendaCycle`, `musicLibrary`, `realtime`), and all store references are `@ObservationIgnored`
/// so SwiftUI tracks invalidations ONLY on the exact domain store a view reads — zero cross-domain blast radius.
@MainActor
@Observable
final class AppStore {
    @ObservationIgnored let session: AppSessionStore
    @ObservationIgnored let router: AppRouterState
    @ObservationIgnored let locationMap: LocationMapStore
    @ObservationIgnored let musicLibrary: MusicLibraryStore
    @ObservationIgnored let coupleHub: CoupleHubStore
    @ObservationIgnored let agendaCycle: AgendaCycleStore
    @ObservationIgnored let chat: ChatStore
    @ObservationIgnored let realtime: RealtimeCoordinator

    init() {
        let session = AppSessionStore()
        let router = AppRouterState()
        let locationMap = LocationMapStore(session: session)
        let musicLibrary = MusicLibraryStore(session: session)
        let coupleHub = CoupleHubStore(session: session)
        let agendaCycle = AgendaCycleStore(session: session, locationMap: locationMap)
        let chat = ChatStore(session: session, locationMap: locationMap, coupleHub: coupleHub, agendaCycle: agendaCycle)
        let realtime = RealtimeCoordinator(
            session: session,
            router: router,
            chat: chat,
            locationMap: locationMap,
            coupleHub: coupleHub,
            agendaCycle: agendaCycle,
            musicLibrary: musicLibrary
        )
        self.session = session
        self.router = router
        self.locationMap = locationMap
        self.musicLibrary = musicLibrary
        self.coupleHub = coupleHub
        self.agendaCycle = agendaCycle
        self.chat = chat
        self.realtime = realtime
    }

    // MARK: - Session & Auth Forwarding (`AppSessionStore`)
    var isBootstrapping: Bool { get { session.isBootstrapping } set { session.isBootstrapping = newValue } }
    var isAuthenticated: Bool { get { session.isAuthenticated } set { session.isAuthenticated = newValue } }
    var isLocked: Bool { get { session.isLocked } set { session.isLocked = newValue } }
    var accountProfile: CoupleProfile? { get { session.accountProfile } set { session.accountProfile = newValue } }
    var activeProfile: CoupleProfile { get { session.activeProfile } set { session.activeProfile = newValue } }
    var isAdminAccount: Bool { get { session.isAdminAccount } set { session.isAdminAccount = newValue } }
    var adminModeEnabled: Bool { get { session.adminModeEnabled } set { session.adminModeEnabled = newValue } }
    var adminPreviewCollisionToken: Int { get { session.adminPreviewCollisionToken } set { session.adminPreviewCollisionToken = newValue } }
    var isAdminActive: Bool { session.isAdminActive }
    var authError: String? { get { session.authError } set { session.authError = newValue } }
    var bannerMessage: String? { get { session.bannerMessage } set { session.bannerMessage = newValue } }
    var settings: LocalSettings { get { session.settings } set { session.settings = newValue } }
    var todayJakarta: String { session.todayJakarta }

    func bootstrap() async { await session.bootstrap() }
    func signIn(email: String, password: String) async { await session.signIn(email: email, password: password) }
    func signInWithGoogle() async { await session.signInWithGoogle() }
    func claimProfile(_ profile: CoupleProfile) async { await session.claimProfile(profile) }
    func signOut() async { await session.signOut() }
    func authenticateWithBiometrics() async -> Bool { await session.authenticateWithBiometrics() }
    func saveSettings(_ updated: LocalSettings) { session.saveSettings(updated) }
    func showBanner(_ message: String) { session.showBanner(message) }
    func setAdminModeEnabled(_ enabled: Bool) { session.setAdminModeEnabled(enabled) }
    func switchAdminProfile(to target: CoupleProfile) async { await session.switchAdminProfile(to: target) }
    func adminTriggerLocalTestNotification() { session.adminTriggerLocalTestNotification() }
    func adminPreviewTwoHeartsOverlay() { session.adminPreviewTwoHeartsOverlay() }
    func adminClearImageCache() { session.adminClearImageCache() }

    // MARK: - Router Forwarding (`AppRouterState`)
    var selectedTab: MainTab { get { router.selectedTab } set { router.selectedTab = newValue } }
    var activeChatThread: ChatThreadKind? { get { router.activeChatThread } set { router.activeChatThread = newValue } }
    var agendaSubTab: AgendaSubTab { get { router.agendaSubTab } set { router.agendaSubTab = newValue } }
    var kitaSubTab: KitaSubTab { get { router.kitaSubTab } set { router.kitaSubTab = newValue } }
    var mapModeIndex: Int { get { router.mapModeIndex } set { router.mapModeIndex = newValue } }
    var isTabBarMinimized: Bool { get { router.isTabBarMinimized } set { router.isTabBarMinimized = newValue } }
    var deepLinkInstantProfile: CoupleProfile? { get { router.deepLinkInstantProfile } set { router.deepLinkInstantProfile = newValue } }
    var pendingDeepLinkURL: URL? { get { router.pendingDeepLinkURL } set { router.pendingDeepLinkURL = newValue } }
    var pendingMapWishlistPlace: WishlistPlace? { get { router.pendingMapWishlistPlace } set { router.pendingMapWishlistPlace = newValue } }
    var visibleTabs: [MainTab] { router.visibleTabs }

    func openMusicTab() { router.openMusicTab() }
    func openMapForWishlistPlace(_ place: WishlistPlace) { router.openMapForWishlistPlace(place) }

    func handleIncomingURL(_ url: URL) async {
        await router.handleIncomingURL(
            url,
            isAuthenticated: session.isAuthenticated,
            isLocked: session.isLocked,
            activeProfile: session.activeProfile,
            onAuthCallback: { [weak session] u in await session?.handleAuthCallbackURL(u) },
            onCallDeepLink: { [weak chat] sid, peer, isVideo in
                await chat?.handleCallDeepLink(sessionId: sid, peer: peer, isVideo: isVideo)
            }
        )
    }

    func flushPendingDeepLinkIfReady() {
        router.flushPendingDeepLinkIfReady(
            isAuthenticated: session.isAuthenticated,
            isLocked: session.isLocked,
            activeProfile: session.activeProfile,
            onCallDeepLink: { [weak chat] sid, peer, isVideo in
                await chat?.handleCallDeepLink(sessionId: sid, peer: peer, isVideo: isVideo)
            }
        )
    }

    // MARK: - Realtime & Coordinated Sync Forwarding (`RealtimeCoordinator`)
    func refreshBerandaData() async { await realtime.refreshBerandaData() }
    func refreshMimoOSData() async { await realtime.refreshMimoOSData() }
    func ensureTabLoaded(_ tab: MainTab) async { await realtime.ensureTabLoaded(tab) }
    func startRealtimeListener() { realtime.startRealtimeListener() }
    func stopRealtimeListener(stopNetworkMonitor: Bool = false) { realtime.stopRealtimeListener(stopNetworkMonitor: stopNetworkMonitor) }
    func ensureRealtimeConnectedAndResync(reason: String, forceReconnect: Bool = false) async {
        await realtime.ensureRealtimeConnectedAndResync(reason: reason, forceReconnect: forceReconnect)
    }
    func adminHardResyncAll() async { await realtime.adminHardResyncAll() }

    // MARK: - Location & Map Forwarding (`LocationMapStore`)
    var liveLocations: [CoupleProfile: LiveLocationRecord] { get { locationMap.liveLocations } set { locationMap.liveLocations = newValue } }
    var knownPlaces: [KnownPlace] { get { locationMap.knownPlaces } set { locationMap.knownPlaces = newValue } }
    var locationWatchAlerts: [LocationWatchAlert] { get { locationMap.locationWatchAlerts } set { locationMap.locationWatchAlerts = newValue } }
    var pins: [MemoryPin] { get { locationMap.pins } set { locationMap.pins = newValue } }
    var visitedFogCells: [VisitedFogCell] { get { locationMap.visitedFogCells } set { locationMap.visitedFogCells = newValue } }
    var otwTripHistory: [OtwTripRecord] { get { locationMap.otwTripHistory } set { locationMap.otwTripHistory = newValue } }
    var resolvedPinPhotoURLs: [String: URL] { get { locationMap.resolvedPinPhotoURLs } set { locationMap.resolvedPinPhotoURLs = newValue } }
    var visiblePins: [MemoryPin] { locationMap.visiblePins }
    var coupleDirectDistanceMeters: Double? { locationMap.coupleDirectDistanceMeters }
    var isCoupleNearbyNow: Bool { locationMap.isCoupleNearbyNow }
    var coupleDistanceAndEtaText: (distance: String, etaMinutes: Int)? { locationMap.coupleDistanceAndEtaText }
    var partnerDistanceText: String { locationMap.partnerDistanceText }

    func resolvedLocationLabel(for profile: CoupleProfile) -> String { locationMap.resolvedLocationLabel(for: profile) }
    func resolvedPhotoURL(for raw: String) -> URL? { locationMap.resolvedPhotoURL(for: raw) }
    func addMemoryPin(_ pin: MemoryPin) async { await locationMap.addMemoryPin(pin) }
    func deleteMemoryPin(_ pin: MemoryPin) async { await locationMap.deleteMemoryPin(pin) }
    func addMemoryPinWithPhoto(_ pin: MemoryPin, jpegData: Data?) async { await locationMap.addMemoryPinWithPhoto(pin, jpegData: jpegData) }
    func addMemoryPinWithPhotos(_ pin: MemoryPin, newJpegDataList: [Data]) async {
        await locationMap.addMemoryPinWithPhotos(pin, newJpegDataList: newJpegDataList)
    }
    func updateMemoryPinWithPhotos(_ pin: MemoryPin, keptPhotoRefs: [String], newJpegDataList: [Data]) async {
        await locationMap.updateMemoryPinWithPhotos(pin, keptPhotoRefs: keptPhotoRefs, newJpegDataList: newJpegDataList)
    }
    func activeOtwTrip(for profile: CoupleProfile) -> OtwTripRecord? { locationMap.activeOtwTrip(for: profile) }
    func deleteOtwTrip(_ trip: OtwTripRecord) async { await locationMap.deleteOtwTrip(trip) }
    func addKnownPlace(label: String, ownerScope: String, aliases: [String], lat: Double, lng: Double, iconName: String = "mappin.circle.fill", category: String = "lainnya") async {
        await locationMap.addKnownPlace(label: label, ownerScope: ownerScope, aliases: aliases, lat: lat, lng: lng, iconName: iconName, category: category)
    }
    func deleteKnownPlace(_ place: KnownPlace) async { await locationMap.deleteKnownPlace(place) }
    func promoteMemoryPinToLandmark(_ pin: MemoryPin) async { await locationMap.promoteMemoryPinToLandmark(pin) }
    func addLocationWatchAlert(isDeparture: Bool, placeLabel: String, lat: Double, lng: Double) async {
        await locationMap.addLocationWatchAlert(isDeparture: isDeparture, placeLabel: placeLabel, lat: lat, lng: lng)
    }
    func removeLocationWatchAlert(_ alert: LocationWatchAlert) async { await locationMap.removeLocationWatchAlert(alert) }
    func recordFogCellVisit(lat: Double, lng: Double, together: Bool, areaName: String?) async {
        await locationMap.recordFogCellVisit(lat: lat, lng: lng, together: together, areaName: areaName)
    }
    func autoLogTogetherPhotoMemory(jpegData: Data, caption: String) async {
        await locationMap.autoLogTogetherPhotoMemory(jpegData: jpegData, caption: caption)
    }

    // MARK: - Couple Hub Forwarding (`CoupleHubStore`)
    var dailyCheckins: [DailyCheckin] { get { coupleHub.dailyCheckins } set { coupleHub.dailyCheckins = newValue } }
    var streakRestores: [StreakRestore] { get { coupleHub.streakRestores } set { coupleHub.streakRestores = newValue } }
    var meetingConfirmations: [MeetingConfirmation] { get { coupleHub.meetingConfirmations } set { coupleHub.meetingConfirmations = newValue } }
    var dailyHeartHistory: [DailyHeartProgress] { get { coupleHub.dailyHeartHistory } set { coupleHub.dailyHeartHistory = newValue } }
    var heartProgress: [CoupleProfile: Double] { get { coupleHub.heartProgress } set { coupleHub.heartProgress = newValue } }
    var meetingFillProgress: [CoupleProfile: Double] { get { coupleHub.meetingFillProgress } set { coupleHub.meetingFillProgress = newValue } }
    var instantReplies: [InstantReply] { get { coupleHub.instantReplies } set { coupleHub.instantReplies = newValue } }
    var galleryMemories: [GalleryMemoryItem] { get { coupleHub.galleryMemories } set { coupleHub.galleryMemories = newValue } }
    var collisionPlayToken: Int { get { coupleHub.collisionPlayToken } set { coupleHub.collisionPlayToken = newValue } }
    var quickMoodOverride: [CoupleProfile: MoodExpression] { get { coupleHub.quickMoodOverride } set { coupleHub.quickMoodOverride = newValue } }
    var drinks: [DrinkReviewItem] { get { coupleHub.drinks } set { coupleHub.drinks = newValue } }
    var loveLetters: [LoveLetterItem] { get { coupleHub.loveLetters } set { coupleHub.loveLetters = newValue } }
    var coupleSongs: [CoupleSongItem] { get { coupleHub.coupleSongs } set { coupleHub.coupleSongs = newValue } }

    var todayMeetingProfiles: Set<CoupleProfile> { coupleHub.todayMeetingProfiles }
    var isMyMeetingLockedToday: Bool { coupleHub.isMyMeetingLockedToday }
    var isMutualMeetingToday: Bool { coupleHub.isMutualMeetingToday }
    var daysSinceLastMeeting: Int? { coupleHub.daysSinceLastMeeting }
    var isTodayQualified: Bool { coupleHub.isTodayQualified }
    var streakDays: Int { coupleHub.streakDays }
    var isStreakRestoreAvailable: Bool { coupleHub.isStreakRestoreAvailable }
    var currentStreakTier: StreakTier { coupleHub.currentStreakTier }
    var achievementBadges: [AchievementBadge] {
        coupleHub.achievementBadges(
            visiblePinCount: locationMap.visiblePins.count,
            togetherMoviesCount: agendaCycle.movies.filter { $0.status == "together" }.count,
            wishlistPlaces: agendaCycle.wishlistPlaces
        )
    }

    func latestMood(for profile: CoupleProfile) -> MoodExpression { coupleHub.latestMood(for: profile) }
    func setQuickMood(_ mood: MoodExpression, for profile: CoupleProfile? = nil) { coupleHub.setQuickMood(mood, for: profile) }
    func todayCheckin(for profile: CoupleProfile) -> DailyCheckin? { coupleHub.todayCheckin(for: profile) }
    func checkins(for profile: CoupleProfile) -> [DailyCheckin] { coupleHub.checkins(for: profile) }
    func todayInstants(for profile: CoupleProfile) -> [DailyCheckin] { coupleHub.todayInstants(for: profile) }
    func todayInstant(for profile: CoupleProfile) -> DailyCheckin? { coupleHub.todayInstant(for: profile) }
    func replies(for checkin: DailyCheckin) -> [InstantReply] { coupleHub.replies(for: checkin) }
    func latestReply(authoredBy profile: CoupleProfile) -> InstantReply? { coupleHub.latestReply(authoredBy: profile) }
    func saveDrinks() { coupleHub.saveDrinks() }
    func saveLoveLetters() { coupleHub.saveLoveLetters() }
    func saveCoupleSongs() { coupleHub.saveCoupleSongs() }
    func updateMyHeartProgress(_ nextValue: Double, forceSync: Bool = false) { coupleHub.updateMyHeartProgress(nextValue, forceSync: forceSync) }
    func updateMyMeetingFill(_ nextValue: Double, forceSync: Bool = false) { coupleHub.updateMyMeetingFill(nextValue, forceSync: forceSync) }
    func cancelMyMeetingViaHammer() { coupleHub.cancelMyMeetingViaHammer() }
    func resetMyDailyHeartViaHammer() { coupleHub.resetMyDailyHeartViaHammer() }
    func restoreYesterdayStreak() async { await coupleHub.restoreYesterdayStreak() }
    func confirmAutoProximityMeeting(at coord: CLLocationCoordinate2D) async {
        await coupleHub.confirmAutoProximityMeeting(at: coord, locationMap: locationMap)
    }
    func submitDailyCheckin(expression: MoodExpression, rating: Int, diaryText: String, jpegPhotoData: Data?) async throws {
        try await coupleHub.submitDailyCheckin(expression: expression, rating: rating, diaryText: diaryText, jpegPhotoData: jpegPhotoData)
    }
    func deleteDailyCheckin(_ item: DailyCheckin) async { await coupleHub.deleteDailyCheckin(item) }
    func sendInstantReply(to target: CoupleProfile, checkinId: String? = nil, text: String, emoji: String? = nil, instantCaption: String? = nil) async {
        await coupleHub.sendInstantReply(to: target, checkinId: checkinId, text: text, emoji: emoji, instantCaption: instantCaption)
    }
    func deleteInstantReply(_ reply: InstantReply) async { await coupleHub.deleteInstantReply(reply) }
    func deleteGalleryMemory(_ item: GalleryMemoryItem) async { await coupleHub.deleteGalleryMemory(item) }

    // MARK: - Agenda, Cycle, Wishlist & Cinema Forwarding (`AgendaCycleStore`)
    var workShifts: [WorkShiftRecord] { get { agendaCycle.workShifts } set { agendaCycle.workShifts = newValue } }
    var reminders: [CoupleReminderItem] { get { agendaCycle.reminders } set { agendaCycle.reminders = newValue } }
    var cycleRecords: [CycleRecord] { get { agendaCycle.cycleRecords } set { agendaCycle.cycleRecords = newValue } }
    var cycleDailyLogs: [CycleDailyLog] { get { agendaCycle.cycleDailyLogs } set { agendaCycle.cycleDailyLogs = newValue } }
    var isExtractingFloHistory: Bool { get { agendaCycle.isExtractingFloHistory } set { agendaCycle.isExtractingFloHistory = newValue } }
    var intimateLogs: [IntimateLog] { get { agendaCycle.intimateLogs } set { agendaCycle.intimateLogs = newValue } }
    var wishlistPlaces: [WishlistPlace] { get { agendaCycle.wishlistPlaces } set { agendaCycle.wishlistPlaces = newValue } }
    var movies: [MovieItem] { get { agendaCycle.movies } set { agendaCycle.movies = newValue } }
    var tvSeries: [TvSeriesItem] { get { agendaCycle.tvSeries } set { agendaCycle.tvSeries = newValue } }
    var savedAnime: [SavedAnimeItem] { get { agendaCycle.savedAnime } set { agendaCycle.savedAnime = newValue } }
    var actors: [ActorItem] { get { agendaCycle.actors } set { agendaCycle.actors = newValue } }
    var pendingSharedCinemaDetail: CinemaDetailTarget? { get { router.pendingSharedCinemaDetail } set { router.pendingSharedCinemaDetail = newValue } }
    var movieNightPlan: MovieNightPlan? { get { agendaCycle.movieNightPlan } set { agendaCycle.movieNightPlan = newValue } }
    var favoriteSingers: [FavoriteSingerItem] { get { agendaCycle.favoriteSingers } set { agendaCycle.favoriteSingers = newValue } }
    var isLoadingTab: Bool { get { agendaCycle.isLoadingTab } set { agendaCycle.isLoadingTab = newValue } }
    var cycleDailyLogsByDate: [String: CycleDailyLog] { agendaCycle.cycleDailyLogsByDate }
    var currentCycleForecast: CycleForecast? { agendaCycle.currentCycleForecast }

    func loadAgendaDomains(force: Bool = false) async { await agendaCycle.loadAgendaDomains(force: force) }
    func refreshRomanticDomain() async { await agendaCycle.refreshRomanticDomain() }
    func syncDeviceSchedules() { agendaCycle.syncDeviceSchedules() }
    func enableAndSyncAppleCalendar() async { await agendaCycle.enableAndSyncAppleCalendar() }
    func saveWorkShift(profile: CoupleProfile, date: String, code: String, start: String?, end: String?, notes: String?, rotationLabel: String? = nil) async {
        await agendaCycle.saveWorkShift(profile: profile, date: date, code: code, start: start, end: end, notes: notes, rotationLabel: rotationLabel)
    }
    func deleteWorkShift(profile: CoupleProfile, shiftDate: String) async { await agendaCycle.deleteWorkShift(profile: profile, shiftDate: shiftDate) }
    func addCoupleReminder(title: String, fireAt: Date, targetProfile: String = "Berdua") async {
        await agendaCycle.addCoupleReminder(title: title, fireAt: fireAt, targetProfile: targetProfile)
    }
    func completeReminder(_ item: CoupleReminderItem) async { await agendaCycle.completeReminder(item) }
    func addWishlistPlace(_ place: WishlistPlace) async { await agendaCycle.addWishlistPlace(place) }
    func toggleWishlistVisited(_ place: WishlistPlace) async { await agendaCycle.toggleWishlistVisited(place) }
    func deleteWishlistPlace(_ place: WishlistPlace) async { await agendaCycle.deleteWishlistPlace(place) }
    func addCycleRecord(_ record: CycleRecord) async { await agendaCycle.addCycleRecord(record) }
    func deleteCycleRecord(_ record: CycleRecord) async { await agendaCycle.deleteCycleRecord(record) }
    func saveCycleDailyLog(_ log: CycleDailyLog) async { await agendaCycle.saveCycleDailyLog(log) }
    func extractFloCycleHistoryFromImage(jpegData: Data) async -> (entries: [ExtractedFloCycleEntry], note: String?) {
        await agendaCycle.extractFloCycleHistoryFromImage(jpegData: jpegData)
    }
    func extractFloCycleHistoryFromText(_ rawText: String) async -> (entries: [ExtractedFloCycleEntry], note: String?) {
        await agendaCycle.extractFloCycleHistoryFromText(rawText)
    }
    func commitImportedFloCycles(_ entries: [ExtractedFloCycleEntry]) async { await agendaCycle.commitImportedFloCycles(entries) }
    func addIntimateLog(_ log: IntimateLog) async { await agendaCycle.addIntimateLog(log) }
    func deleteIntimateLog(_ log: IntimateLog) async { await agendaCycle.deleteIntimateLog(log) }
    func wipeAllCycleData() async { await agendaCycle.wipeAllCycleData() }
    func updateMovie(_ movie: MovieItem) async { await agendaCycle.updateMovie(movie) }
    func addMovie(_ movie: MovieItem) async { await agendaCycle.addMovie(movie) }
    func removeMovie(_ movie: MovieItem) async { await agendaCycle.removeMovie(movie) }
    func addTvSeries(_ series: TvSeriesItem) async { await agendaCycle.addTvSeries(series) }
    func removeTvSeries(_ series: TvSeriesItem) async { await agendaCycle.removeTvSeries(series) }
    func addSavedAnime(_ anime: SavedAnimeItem) async { await agendaCycle.addSavedAnime(anime) }
    func updateSavedAnime(_ anime: SavedAnimeItem) async { await agendaCycle.updateSavedAnime(anime) }
    func removeSavedAnime(_ anime: SavedAnimeItem) async { await agendaCycle.removeSavedAnime(anime) }
    func addActor(_ actor: ActorItem) async { await agendaCycle.addActor(actor) }
    func toggleSeriesEpisode(_ series: TvSeriesItem, key: String) async { await agendaCycle.toggleSeriesEpisode(series, key: key) }
    func scheduleMovieNight(movie: MovieItem, date: Date, snacks: String) async { await agendaCycle.scheduleMovieNight(movie: movie, date: date, snacks: snacks) }
    func completeMovieNight() async { await agendaCycle.completeMovieNight() }
    func addFavoriteSinger(name: String, description: String) async { await agendaCycle.addFavoriteSinger(name: name, description: description) }
    func deleteFavoriteSinger(_ item: FavoriteSingerItem) async { await agendaCycle.deleteFavoriteSinger(item) }

    // MARK: - Chat, Calls & Mimo Forwarding (`ChatStore`)
    var partnerNicknames: [CoupleProfile: String] { get { chat.partnerNicknames } set { chat.partnerNicknames = newValue } }
    var chatMessages: [String: [ChatMessageRecord]] { get { chat.chatMessages } set { chat.chatMessages = newValue } }
    var hasMoreOlderMessages: [String: Bool] { get { chat.hasMoreOlderMessages } set { chat.hasMoreOlderMessages = newValue } }
    var isLoadingOlderMessages: [String: Bool] { get { chat.isLoadingOlderMessages } set { chat.isLoadingOlderMessages = newValue } }
    var ephemeralItems: [String: [EphemeralChatItem]] { get { chat.ephemeralItems } set { chat.ephemeralItems = newValue } }
    var isMimoTyping: Bool { get { chat.isMimoTyping } set { chat.isMimoTyping = newValue } }
    var mimoStreamingThreadId: String? { chat.mimoStreamingThreadId }
    var mimoStreamingText: String { chat.mimoStreamingText }
    var mimoStreamingStatus: String? { chat.mimoStreamingStatus }
    var isGeneratingBriefing: Bool { chat.isGeneratingBriefing }
    var todayMorningBriefing: ChatMessageRecord? { chat.todayMorningBriefing }
    var shouldShowInboxMorningBriefingCard: Bool { chat.shouldShowInboxMorningBriefingCard }
    var isImportingSchedule: Bool { get { chat.isImportingSchedule } set { chat.isImportingSchedule = newValue } }
    var isDreaming: Bool { get { chat.isDreaming } set { chat.isDreaming = newValue } }
    var latestFloTokenResponse: FloSyncTokenResponse? { get { chat.latestFloTokenResponse } set { chat.latestFloTokenResponse = newValue } }
    var mimoCoreMemory: MimoCoreMemoryRecord? { get { chat.mimoCoreMemory } set { chat.mimoCoreMemory = newValue } }
    var coupleNotes: [CoupleProfile: CoupleNoteRecord] { get { chat.coupleNotes } set { chat.coupleNotes = newValue } }
    var todayTokenUsage: MimoTokenUsageRecord? { get { chat.todayTokenUsage } set { chat.todayTokenUsage = newValue } }
    var activeCallPeer: ChatThreadKind? { get { chat.activeCallPeer } set { chat.activeCallPeer = newValue } }
    var activeCallIsVideo: Bool { get { chat.activeCallIsVideo } set { chat.activeCallIsVideo = newValue } }
    var activeCallSession: CallSessionRecord? { get { chat.activeCallSession } set { chat.activeCallSession = newValue } }
    var incomingCallSession: CallSessionRecord? { get { chat.incomingCallSession } set { chat.incomingCallSession = newValue } }
    var pendingOtwContext: String? { get { chat.pendingOtwContext } set { chat.pendingOtwContext = newValue } }
    var pendingOtwAskedAt: Date? { get { chat.pendingOtwAskedAt } set { chat.pendingOtwAskedAt = newValue } }
    var pendingOtwChoices: [String] { get { chat.pendingOtwChoices } set { chat.pendingOtwChoices = newValue } }
    var pendingScheduleThreadId: String? { get { chat.pendingScheduleThreadId } set { chat.pendingScheduleThreadId = newValue } }
    var pendingSchedulePhotoData: Data? { get { chat.pendingSchedulePhotoData } set { chat.pendingSchedulePhotoData = newValue } }
    var pendingScheduleAskedAt: Date? { get { chat.pendingScheduleAskedAt } set { chat.pendingScheduleAskedAt = newValue } }
    var pendingScheduleChoices: [String] { get { chat.pendingScheduleChoices } set { chat.pendingScheduleChoices = newValue } }
    var partnerDisplayName: String { chat.partnerDisplayName }
    var allChatEventMessages: [ChatMessageRecord] { chat.allChatEventMessages }

    func displayName(for profile: CoupleProfile) -> String { chat.displayName(for: profile) }
    func timeline(for thread: ChatThreadKind) -> [ChatTimelineEntry] { chat.timeline(for: thread) }
    func pinnedMessage(for thread: ChatThreadKind) -> ChatMessageRecord? { chat.pinnedMessage(for: thread) }
    func starredMessages(for thread: ChatThreadKind) -> [ChatMessageRecord] { chat.starredMessages(for: thread) }
    func sharedDocuments(for thread: ChatThreadKind) -> [ChatMessageRecord] { chat.sharedDocuments(for: thread) }
    func sharedLinks(for thread: ChatThreadKind) -> [SharedLinkItem] { chat.sharedLinks(for: thread) }
    func localChatPhotos(for thread: ChatThreadKind) -> [EphemeralChatItem] { chat.localChatPhotos(for: thread) }
    @discardableResult func loadOlderMessages(for thread: ChatThreadKind) async -> Int { await chat.loadOlderMessages(for: thread) }
    func startOutgoingCall(peer: ChatThreadKind, isVideo: Bool) async { await chat.startOutgoingCall(peer: peer, isVideo: isVideo) }
    func acceptIncomingCall() async { await chat.acceptIncomingCall() }
    func declineIncomingCall() async { await chat.declineIncomingCall() }
    func endActiveCall() async { await chat.endActiveCall() }
    func saveCoupleNote(text: String, music: ItunesMusicTrack?) async { await chat.saveCoupleNote(text: text, music: music) }
    func clearCoupleNote() async { await chat.clearCoupleNote() }
    func replyToCoupleNote(author: CoupleProfile, note: CoupleNoteRecord, replyText: String) async {
        await chat.replyToCoupleNote(author: author, note: note, replyText: replyText)
    }
    func replyToMapProfile(target: CoupleProfile, locationLabel: String, replyText: String) async {
        await chat.replyToMapProfile(target: target, locationLabel: locationLabel, replyText: replyText)
    }
    func renamePartner(to newName: String) async { await chat.renamePartner(to: newName) }
    func markThreadAsRead(_ thread: ChatThreadKind) async { await chat.markThreadAsRead(thread) }
    func sendTextMessage(thread: ChatThreadKind, text: String, replyTo: ChatMessageRecord? = nil) async {
        await chat.sendTextMessage(thread: thread, text: text, replyTo: replyTo)
    }
    func sendVideoMessage(thread: ChatThreadKind, videoData: Data, duration: TimeInterval, isVideoNote: Bool, caption: String = "", replyTo: ChatMessageRecord? = nil, posterThumbData: Data? = nil, thumbHash: String? = nil) async {
        await chat.sendVideoMessage(thread: thread, videoData: videoData, duration: duration, isVideoNote: isVideoNote, caption: caption, replyTo: replyTo, posterThumbData: posterThumbData, thumbHash: thumbHash)
    }
    func sendVoiceNote(thread: ChatThreadKind, audioData: Data, duration: TimeInterval, replyTo: ChatMessageRecord? = nil) async {
        await chat.sendVoiceNote(thread: thread, audioData: audioData, duration: duration, replyTo: replyTo)
    }
    func sendDocumentFile(thread: ChatThreadKind, fileURL: URL, replyTo: ChatMessageRecord? = nil) async {
        await chat.sendDocumentFile(thread: thread, fileURL: fileURL, replyTo: replyTo)
    }
    func sendEventMessage(thread: ChatThreadKind, event: ChatEventPayload) async { await chat.sendEventMessage(thread: thread, event: event) }
    func rsvpEvent(message: ChatMessageRecord, status: String) async { await chat.rsvpEvent(message: message, status: status) }
    func sendPollMessage(thread: ChatThreadKind, poll: ChatPollPayload, replyTo: ChatMessageRecord? = nil) async {
        await chat.sendPollMessage(thread: thread, poll: poll, replyTo: replyTo)
    }
    func votePoll(message: ChatMessageRecord, optionId: String) async { await chat.votePoll(message: message, optionId: optionId) }
    func toggleReaction(message: ChatMessageRecord, emoji: String) async { await chat.toggleReaction(message: message, emoji: emoji) }
    func togglePin(message: ChatMessageRecord) async { await chat.togglePin(message: message) }
    func toggleStar(message: ChatMessageRecord) async { await chat.toggleStar(message: message) }
    func deleteMessageForMe(_ message: ChatMessageRecord) async { await chat.deleteMessageForMe(message) }
    func deleteMessageForEveryone(_ message: ChatMessageRecord) async { await chat.deleteMessageForEveryone(message) }
    func toggleSaveChatPhotoToGallery(_ message: ChatMessageRecord) async { await chat.toggleSaveChatPhotoToGallery(message) }
    func askMimoAboutMessage(thread: ChatThreadKind, message: ChatMessageRecord) async { await chat.askMimoAboutMessage(thread: thread, message: message) }
    func updateMimoCoreMemory(_ text: String) async { await chat.updateMimoCoreMemory(text) }
    func dismissPendingOtwChoices() { chat.dismissPendingOtwChoices() }
    func dismissPendingSchedulePrompt() { chat.dismissPendingSchedulePrompt() }
    func askMimoAgent(threadId: String, prompt: String, attachment: MimoAttachmentPayload? = nil, forceScheduleImport: Bool = false, enableReminders: Bool = true, reminderLeadMinutes: Int? = 60) async {
        await chat.askMimoAgent(threadId: threadId, prompt: prompt, attachment: attachment, forceScheduleImport: forceScheduleImport, enableReminders: enableReminders, reminderLeadMinutes: reminderLeadMinutes)
    }
    func importSoffieScheduleFromImage(jpegData: Data) async { await chat.importSoffieScheduleFromImage(jpegData: jpegData) }
    func importSoffieScheduleFromFile(fileURL: URL) async { await chat.importSoffieScheduleFromFile(fileURL: fileURL) }
    func importSoffieScheduleFromText(_ rawText: String) async { await chat.importSoffieScheduleFromText(rawText) }
    func runMimoDream(force: Bool = true) async { await chat.runMimoDream(force: force) }
    func dismissTodayMorningBriefingCard() { chat.dismissTodayMorningBriefingCard() }
    func triggerMorningBriefingNow(force: Bool = true) async { await chat.triggerMorningBriefingNow(force: force) }
    func generateFloSyncToken() async { await chat.generateFloSyncToken() }
    func sendGiphySticker(thread: ChatThreadKind, sticker: GiphyStickerItem) async { await chat.sendGiphySticker(thread: thread, sticker: sticker) }
    func sendEphemeralPhoto(thread: ChatThreadKind, jpegData: Data, caption: String = "", profile: PhotoCompressionProfile = .standard) async {
        await chat.sendEphemeralPhoto(thread: thread, jpegData: jpegData, caption: caption, profile: profile)
    }
    func resolvePendingScheduleChoice(thread: ChatThreadKind, choice: String) async { await chat.resolvePendingScheduleChoice(thread: thread, choice: choice) }
    func importChatScheduleWithMimo(thread: ChatThreadKind, attachment: MimoAttachmentPayload, kind: ScheduleImportKind, owner: ScheduleOwnerScope, enableReminders: Bool, leadMinutes: Int, customNote: String, echoPhotoInChat: Bool = true) async {
        await chat.importChatScheduleWithMimo(thread: thread, attachment: attachment, kind: kind, owner: owner, enableReminders: enableReminders, leadMinutes: leadMinutes, customNote: customNote, echoPhotoInChat: echoPhotoInChat)
    }
    func saveEditedShiftSchedule(sourceMessage: ChatMessageRecord, title: String, note: String, entries: [EditableScheduleShiftRow], deletedDates: [String]) async {
        await chat.saveEditedShiftSchedule(sourceMessage: sourceMessage, title: title, note: note, entries: entries, deletedDates: deletedDates)
    }
    func saveEditedGenericSchedule(sourceMessage: ChatMessageRecord, title: String, note: String, rows: [EditableGenericScheduleRow]) async {
        await chat.saveEditedGenericSchedule(sourceMessage: sourceMessage, title: title, note: note, rows: rows)
    }
    func promoteEphemeralPhotoToGallery(_ item: EphemeralChatItem) async { await chat.promoteEphemeralPhotoToGallery(item) }

    // MARK: - Music Library Forwarding (`MusicLibraryStore`)
    var coupleMusicTracks: [CoupleMusicTrackRow] { get { musicLibrary.coupleMusicTracks } set { musicLibrary.coupleMusicTracks = newValue } }
    var coupleMusicPlaylists: [CoupleMusicPlaylistRow] { get { musicLibrary.coupleMusicPlaylists } set { musicLibrary.coupleMusicPlaylists = newValue } }
    var musicTasteSignals: [MusicTasteSignalRow] { get { musicLibrary.musicTasteSignals } set { musicLibrary.musicTasteSignals = newValue } }
    var musicListeningStates: [String: MusicListeningStateRow] { get { musicLibrary.musicListeningStates } set { musicLibrary.musicListeningStates = newValue } }
    var musicPlayHistory: [MusicPlayHistoryRow] { get { musicLibrary.musicPlayHistory } set { musicLibrary.musicPlayHistory = newValue } }
    var followedArtists: [MusicFollowedArtistRow] { get { musicLibrary.followedArtists } set { musicLibrary.followedArtists = newValue } }
    var musicSongNotesByVideo: [String: [MusicSongNoteRow]] { get { musicLibrary.musicSongNotesByVideo } set { musicLibrary.musicSongNotesByVideo = newValue } }
    var recentMusicSongNotes: [MusicSongNoteRow] { get { musicLibrary.recentMusicSongNotes } set { musicLibrary.recentMusicSongNotes = newValue } }
    var couplePlaylistNames: [String] { musicLibrary.couplePlaylistNames }
    var defaultSavePlaylistName: String { musicLibrary.defaultSavePlaylistName }
    var partnerMusicState: MusicListeningStateRow? { musicLibrary.partnerMusicState }
    var partnerPlayHistory: [MusicPlayHistoryRow] { musicLibrary.partnerPlayHistory }
    var myPlayHistory: [MusicPlayHistoryRow] { musicLibrary.myPlayHistory }
    var sharedTasteTracks: [MusicTrack] { musicLibrary.sharedTasteTracks }
    var partnerTopTracks: [(track: MusicTrack, playCount: Int)] { musicLibrary.partnerTopTracks }

    func playlistRow(named name: String) -> CoupleMusicPlaylistRow? { musicLibrary.playlistRow(named: name) }
    func playlistCoverURL(named name: String) -> URL? { musicLibrary.playlistCoverURL(named: name) }
    func playlistTotalDurationText(named name: String) -> String { musicLibrary.playlistTotalDurationText(named: name) }
    @discardableResult func createCustomPlaylist(name: String, description: String? = nil, artworkUrl: String? = nil) async -> String? {
        await musicLibrary.createCustomPlaylist(name: name, description: description, artworkUrl: artworkUrl)
    }
    func updateCustomPlaylistArtwork(name: String, image: UIImage) async { await musicLibrary.updateCustomPlaylistArtwork(name: name, image: image) }
    func deleteCustomPlaylist(name: String) async { await musicLibrary.deleteCustomPlaylist(name: name) }
    func isTrackSavedInCoupleLibrary(_ track: MusicTrack, playlistName: String? = nil) -> Bool {
        musicLibrary.isTrackSavedInCoupleLibrary(track, playlistName: playlistName)
    }
    func saveTrackToCouplePlaylist(_ track: MusicTrack, playlistName: String? = nil, isFavorite: Bool = true) async {
        await musicLibrary.saveTrackToCouplePlaylist(track, playlistName: playlistName, isFavorite: isFavorite)
    }
    func toggleTrackSavedInCoupleLibrary(_ track: MusicTrack, playlistName: String? = nil) async {
        await musicLibrary.toggleTrackSavedInCoupleLibrary(track, playlistName: playlistName)
    }
    func removeTrackFromCouplePlaylist(_ row: CoupleMusicTrackRow) async { await musicLibrary.removeTrackFromCouplePlaylist(row) }
    func saveTracksBatchToCouplePlaylist(_ tracks: [MusicTrack], playlistName: String, artworkUrl: String? = nil, isFavorite: Bool = true) async -> Int {
        await musicLibrary.saveTracksBatchToCouplePlaylist(tracks, playlistName: playlistName, artworkUrl: artworkUrl, isFavorite: isFavorite)
    }
    func refreshSharedMusicExperience() async { await musicLibrary.refreshSharedMusicExperience() }
    func loadSongNotes(for videoId: String) async { await musicLibrary.loadSongNotes(for: videoId) }
    func sendSongNote(track: MusicTrack, body: String, lyricExcerpt: String? = nil, emoji: String? = nil) async {
        await musicLibrary.sendSongNote(track: track, body: body, lyricExcerpt: lyricExcerpt, emoji: emoji)
    }
    func isFollowingArtist(browseId: String, profile: CoupleProfile? = nil) -> Bool {
        musicLibrary.isFollowingArtist(browseId: browseId, profile: profile)
    }
    func toggleFollowArtist(browseId: String, name: String, artworkUrl: String?, monthlyListeners: String?) async {
        await musicLibrary.toggleFollowArtist(browseId: browseId, name: name, artworkUrl: artworkUrl, monthlyListeners: monthlyListeners)
    }
}
