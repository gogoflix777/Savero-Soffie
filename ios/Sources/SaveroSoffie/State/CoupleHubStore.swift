import CoreLocation
import Foundation
import Observation

/// Owns daily check-ins, streak restores, meeting confirmations, heart/meeting progress, instant replies,
/// gallery memories, collision overlay trigger, quick mood override, local drinks/letters/songs, and achievement badges.
@MainActor
@Observable
final class CoupleHubStore {
    var dailyCheckins: [DailyCheckin] = []
    var streakRestores: [StreakRestore] = []
    var meetingConfirmations: [MeetingConfirmation] = []
    var dailyHeartHistory: [DailyHeartProgress] = []
    var heartProgress: [CoupleProfile: Double] = [.savero: 0, .soffie: 0]
    var meetingFillProgress: [CoupleProfile: Double] = [.savero: 0, .soffie: 0]
    var instantReplies: [InstantReply] = []
    var galleryMemories: [GalleryMemoryItem] = []
    var collisionPlayToken: Int = 0
    var quickMoodOverride: [CoupleProfile: MoodExpression] = [:]

    // Local-enriched Couple Data (Drinks, Letters, Songs — intentionally kept local per PRD)
    var drinks: [DrinkReviewItem] = []
    var loveLetters: [LoveLetterItem] = []
    var coupleSongs: [CoupleSongItem] = []

    @ObservationIgnored private let session: AppSessionStore
    @ObservationIgnored private let drinksKey = "ss_ios_drinks_v1"
    @ObservationIgnored private let lettersKey = "ss_ios_letters_v1"
    @ObservationIgnored private let songsKey = "ss_ios_songs_v1"

    @ObservationIgnored private var lastHeartSyncAt: Date = .distantPast
    @ObservationIgnored private var lastMeetingSyncAt: Date = .distantPast
    @ObservationIgnored var heartResetGuardUntil: [CoupleProfile: Date] = [:]
    @ObservationIgnored var meetingResetGuardUntil: [CoupleProfile: Date] = [:]
    @ObservationIgnored private var heartMutationEpoch: [CoupleProfile: Int] = [:]
    @ObservationIgnored private var meetingMutationEpoch: [CoupleProfile: Int] = [:]

    @ObservationIgnored var onAppendChatMessage: ((ChatMessageRecord) -> Void)?
    @ObservationIgnored var onClearChatSavedGalleryBadge: ((String) -> Void)?
    @ObservationIgnored var onRefreshAfterStreakRestore: (() async -> Void)?
    @ObservationIgnored var onBroadcastInstantPosted: ((DailyCheckin) -> Void)?

    init(session: AppSessionStore) {
        self.session = session
        loadLocalStores()
    }

    // MARK: - Local Persistence

    private func loadLocalStores() {
        let dec = JSONDecoder()
        if let data = UserDefaults.standard.data(forKey: drinksKey),
           let decoded = try? dec.decode([DrinkReviewItem].self, from: data), !decoded.isEmpty {
            drinks = decoded
        } else {
            drinks = Self.defaultDrinks
        }
        if let data = UserDefaults.standard.data(forKey: lettersKey),
           let decoded = try? dec.decode([LoveLetterItem].self, from: data), !decoded.isEmpty {
            loveLetters = decoded
        } else {
            loveLetters = Self.defaultLetters
        }
        if let data = UserDefaults.standard.data(forKey: songsKey),
           let decoded = try? dec.decode([CoupleSongItem].self, from: data), !decoded.isEmpty {
            coupleSongs = decoded
        } else {
            coupleSongs = Self.defaultSongs
        }
    }

    func saveDrinks() {
        if let data = try? JSONEncoder().encode(drinks) {
            UserDefaults.standard.set(data, forKey: drinksKey)
        }
    }

    func saveLoveLetters() {
        if let data = try? JSONEncoder().encode(loveLetters) {
            UserDefaults.standard.set(data, forKey: lettersKey)
        }
    }

    func saveCoupleSongs() {
        if let data = try? JSONEncoder().encode(coupleSongs) {
            UserDefaults.standard.set(data, forKey: songsKey)
        }
    }

    func clearOnSignOut() {
        dailyCheckins = []
        streakRestores = []
        meetingConfirmations = []
        dailyHeartHistory = []
        heartProgress = [.savero: 0, .soffie: 0]
        meetingFillProgress = [.savero: 0, .soffie: 0]
        instantReplies = []
        galleryMemories = []
    }

    // MARK: - Mood & Computed Couple Metrics (Asia/Jakarta)

    func latestMood(for profile: CoupleProfile) -> MoodExpression {
        if let ov = quickMoodOverride[profile] { return ov }
        return dailyCheckins.first(where: { $0.profile == profile })?.mood ?? (profile == .savero ? .bahagia : .rindu)
    }

    func setQuickMood(_ mood: MoodExpression, for profile: CoupleProfile? = nil) {
        let target = profile ?? session.activeProfile
        quickMoodOverride[target] = mood
        Haptics.selection()
    }

    func todayCheckin(for profile: CoupleProfile) -> DailyCheckin? {
        dailyCheckins.first(where: { $0.profile == profile && $0.logDate == session.todayJakarta })
    }

    func checkins(for profile: CoupleProfile) -> [DailyCheckin] {
        dailyCheckins
            .filter { $0.profile == profile }
            .sorted { $0.createdDate > $1.createdDate }
    }

    func todayInstants(for profile: CoupleProfile) -> [DailyCheckin] {
        checkins(for: profile).filter { $0.logDate == session.todayJakarta && $0.photoURL != nil }
    }

    func todayInstant(for profile: CoupleProfile) -> DailyCheckin? {
        todayInstants(for: profile).first
    }

    func replies(for checkin: DailyCheckin) -> [InstantReply] {
        instantReplies.filter { reply in
            guard !reply.isExpired else { return false }
            return reply.checkinId == checkin.id
        }
    }

    func latestReply(authoredBy profile: CoupleProfile) -> InstantReply? {
        instantReplies.first(where: { $0.authorProfile == profile && !$0.isExpired })
    }

    func mergeLatestCheckins(_ latest: [DailyCheckin]) {
        guard !latest.isEmpty else { return }
        var byId: [String: DailyCheckin] = [:]
        for item in dailyCheckins { byId[item.id] = item }
        for item in latest { byId[item.id] = item }
        dailyCheckins = byId.values.sorted { $0.createdDate > $1.createdDate }
        RemoteImageCache.shared.prefetchThumbnails(
            urls: latest.compactMap { $0.thumbURL ?? $0.photoURL },
            maxPixelSize: 320,
            limit: 12
        )
    }

    func receiveBroadcastInstant(_ item: DailyCheckin) {
        mergeLatestCheckins([item])
    }

    var todayMeetingProfiles: Set<CoupleProfile> {
        Set(meetingConfirmations.filter { $0.meetingDate == session.todayJakarta }.map(\.profile))
    }

    var isMyMeetingLockedToday: Bool {
        todayMeetingProfiles.contains(session.activeProfile) || (meetingFillProgress[session.activeProfile] ?? 0) >= 100
    }

    var isMutualMeetingToday: Bool {
        (todayMeetingProfiles.contains(.savero) && todayMeetingProfiles.contains(.soffie))
            || ((meetingFillProgress[.savero] ?? 0) >= 100 && (meetingFillProgress[.soffie] ?? 0) >= 100)
    }

    var daysSinceLastMeeting: Int? {
        guard let latest = meetingConfirmations.map(\.meetingDate).max() else { return nil }
        return max(0, JakartaDate.daysBetween(latest, and: session.todayJakarta) ?? 0)
    }

    var isTodayQualified: Bool {
        let saveroReady = (heartProgress[.savero] ?? 0) >= 100 && todayCheckin(for: .savero) != nil
        let soffieReady = (heartProgress[.soffie] ?? 0) >= 100 && todayCheckin(for: .soffie) != nil
        return saveroReady && soffieReady
    }

    private func qualifiedDateSets() -> (
        checkins: [CoupleProfile: Set<String>],
        hearts: [CoupleProfile: Set<String>],
        restores: Set<String>
    ) {
        var checkinDates: [CoupleProfile: Set<String>] = [.savero: [], .soffie: []]
        for entry in dailyCheckins {
            checkinDates[entry.profile, default: []].insert(entry.logDate)
        }
        var heartFull: [CoupleProfile: Set<String>] = [.savero: [], .soffie: []]
        for entry in dailyHeartHistory where entry.percentage >= 100 {
            heartFull[entry.profile, default: []].insert(entry.progressDate)
        }
        if (heartProgress[.savero] ?? 0) >= 100 { heartFull[.savero, default: []].insert(session.todayJakarta) }
        if (heartProgress[.soffie] ?? 0) >= 100 { heartFull[.soffie, default: []].insert(session.todayJakarta) }
        let restores = Set(streakRestores.map(\.missedDate))
        return (checkinDates, heartFull, restores)
    }

    private func isDayQualified(_ ymd: String) -> Bool {
        let sets = qualifiedDateSets()
        if sets.restores.contains(ymd) { return true }
        let sOk = sets.checkins[.savero, default: []].contains(ymd) && sets.hearts[.savero, default: []].contains(ymd)
        let fOk = sets.checkins[.soffie, default: []].contains(ymd) && sets.hearts[.soffie, default: []].contains(ymd)
        return sOk && fOk
    }

    var streakDays: Int {
        var count = 0
        var cursor = isDayQualified(session.todayJakarta)
            ? session.todayJakarta
            : JakartaDate.offsetDays(-1, from: session.todayJakarta)

        for _ in 0..<400 {
            if isDayQualified(cursor) {
                count += 1
                cursor = JakartaDate.offsetDays(-1, from: cursor)
            } else {
                break
            }
        }
        return count
    }

    var isStreakRestoreAvailable: Bool {
        let yesterday = JakartaDate.offsetDays(-1, from: session.todayJakarta)
        let twoDaysAgo = JakartaDate.offsetDays(-2, from: session.todayJakarta)
        let restoredSet = Set(streakRestores.map(\.missedDate))
        guard !restoredSet.contains(yesterday), !isDayQualified(yesterday), isDayQualified(twoDaysAgo) else {
            return false
        }
        if let latestRestore = streakRestores.map(\.missedDate).max(),
           let gap = JakartaDate.daysBetween(latestRestore, and: session.todayJakarta),
           gap < 7 {
            return false
        }
        return true
    }

    var currentStreakTier: StreakTier {
        StreakTier.tier(for: max(1, streakDays))
    }

    func achievementBadges(visiblePinCount: Int, togetherMoviesCount: Int, wishlistPlaces: [WishlistPlace]) -> [AchievementBadge] {
        let allBadges: [AchievementBadge] = [
            AchievementBadge(id: "b1", title: "Malam Pertama Gacoan", description: "Awal perjalanan Savero & Soffie di Semarang (24 Mar 2026).", category: "Cinta", tier: "emas", systemImage: "heart.fill", isUnlocked: true, isSecret: false, isSensitive: false, progressCurrent: 1, progressTarget: 1),
            AchievementBadge(id: "b2", title: "Hati Fusi 100%", description: "Saling mengonfirmasi bertemu penuh 100% di hari yang sama.", category: "Cinta", tier: "hati", systemImage: "sparkles", isUnlocked: isMutualMeetingToday || !meetingConfirmations.isEmpty, isSecret: false, isSensitive: false, progressCurrent: meetingConfirmations.isEmpty ? 0 : 1, progressTarget: 1),
            AchievementBadge(id: "b3", title: "Streak 7 Hari Menyala", description: "Menjaga Instant & Hati 100% berdua selama 7 hari berturut.", category: "Cinta", tier: "perunggu", systemImage: "flame.fill", isUnlocked: streakDays >= 7, isSecret: false, isSensitive: false, progressCurrent: min(streakDays, 7), progressTarget: 7),
            AchievementBadge(id: "b4", title: "Streak 30 Hari Ruby", description: "Konsistensi satu bulan penuh menjaga api cinta.", category: "Cinta", tier: "emas", systemImage: "flame.circle.fill", isUnlocked: streakDays >= 30, isSecret: false, isSensitive: false, progressCurrent: min(streakDays, 30), progressTarget: 30),
            AchievementBadge(id: "b5", title: "Penjelajah Semarang", description: "Menyimpan minimal 5 pin kenangan di Peta Semarang.", category: "Tempat", tier: "perak", systemImage: "mappin.and.ellipse", isUnlocked: visiblePinCount >= 5, isSecret: false, isSensitive: false, progressCurrent: min(visiblePinCount, 5), progressTarget: 5),
            AchievementBadge(id: "b6", title: "Kolektor 15 Sudut Kota", description: "15 lokasi kenangan berdua tercatat di peta.", category: "Tempat", tier: "emas", systemImage: "map.fill", isUnlocked: visiblePinCount >= 15, isSecret: false, isSensitive: false, progressCurrent: min(visiblePinCount, 15), progressTarget: 15),
            AchievementBadge(id: "b7", title: "Matcha Queen Soffie", description: "Mencicipi & menilai matcha favorit di Semarang.", category: "Minuman", tier: "perak", systemImage: "leaf.fill", isUnlocked: drinks.contains(where: { $0.type == "matcha" }), isSecret: false, isSensitive: false, progressCurrent: drinks.filter { $0.type == "matcha" }.count, progressTarget: 1),
            AchievementBadge(id: "b8", title: "Coffee Connoisseur Savero", description: "Menemukan kopi terbaik di sudut kota.", category: "Minuman", tier: "perak", systemImage: "cup.and.saucer.fill", isUnlocked: drinks.contains(where: { $0.type == "kopi" }), isSecret: false, isSensitive: false, progressCurrent: drinks.filter { $0.type == "kopi" }.count, progressTarget: 1),
            AchievementBadge(id: "b9", title: "Cinema Lovers", description: "Menonton minimal 5 film bersama.", category: "Film", tier: "perak", systemImage: "film.fill", isUnlocked: togetherMoviesCount >= 5, isSecret: false, isSensitive: false, progressCurrent: min(togetherMoviesCount, 5), progressTarget: 5),
            AchievementBadge(id: "b10", title: "Hukum & Keperawatan", description: "Dua dunia kampus UNNES & UNDIP bersatu.", category: "Spesial", tier: "hati", systemImage: "stethoscope", isUnlocked: true, isSecret: false, isSensitive: false, progressCurrent: 1, progressTarget: 1),
            AchievementBadge(id: "b11", title: "Album Locket 10 Momen", description: "Mengabadikan 10 foto Instant harian.", category: "Cinta", tier: "emas", systemImage: "camera.fill", isUnlocked: dailyCheckins.count >= 10, isSecret: false, isSensitive: false, progressCurrent: min(dailyCheckins.count, 10), progressTarget: 10),
            AchievementBadge(id: "b12", title: "Wishlist Tercapai", description: "Menuntaskan tempat kencan dari daftar Wishlist.", category: "Tempat", tier: "perunggu", systemImage: "checkmark.seal.fill", isUnlocked: wishlistPlaces.contains(where: { $0.isVisited == true }), isSecret: false, isSensitive: false, progressCurrent: wishlistPlaces.filter { $0.isVisited == true }.count, progressTarget: 1),
            AchievementBadge(id: "b13", title: "Malam Romantis Gombel", description: "Momen spesial berdua di perbukitan Semarang.", category: "Spesial", tier: "hati", systemImage: "moon.stars.fill", isUnlocked: true, isSecret: true, isSensitive: true, progressCurrent: 1, progressTarget: 1),
            AchievementBadge(id: "b14", title: "100 Hari Neon Magenta", description: "Rahasia tersembunyi — capai 100 hari streak.", category: "Spesial", tier: "hati", systemImage: "crown.fill", isUnlocked: streakDays >= 100, isSecret: true, isSensitive: false, progressCurrent: min(streakDays, 100), progressTarget: 100)
        ]
        return session.settings.isGuestMode ? allBadges.filter { !$0.isSensitive } : allBadges
    }

    // MARK: - Sync Hydration

    func applyDailyPayload(
        logs: [DailyCheckin],
        restores: [StreakRestore],
        meetings: [MeetingConfirmation],
        heartHistory: [DailyHeartProgress],
        meetingFills: [CoupleProfile: Double],
        replies: [InstantReply]?
    ) {
        dailyCheckins = logs
        streakRestores = restores
        RemoteImageCache.shared.prefetchThumbnails(
            urls: logs.compactMap { $0.thumbURL ?? $0.photoURL },
            maxPixelSize: 240,
            limit: 42
        )

        let now = Date()
        meetingConfirmations = meetings.filter { row in
            if row.meetingDate == session.todayJakarta,
               let guardUntil = meetingResetGuardUntil[row.profile],
               now < guardUntil {
                return false
            }
            return true
        }

        dailyHeartHistory = heartHistory
        var mergedHearts = extractTodayHeartProgress(from: heartHistory)
        var mergedMeetings = meetingFills

        for p in CoupleProfile.allCases {
            if let guardUntil = heartResetGuardUntil[p], now < guardUntil {
                mergedHearts[p] = 0
            }
            if let guardUntil = meetingResetGuardUntil[p], now < guardUntil {
                mergedMeetings[p] = 0
            }
        }

        if now.timeIntervalSince(lastHeartSyncAt) < 3.0,
           now >= (heartResetGuardUntil[session.activeProfile] ?? .distantPast) {
            let localVal = heartProgress[session.activeProfile] ?? 0
            if localVal > 0 {
                mergedHearts[session.activeProfile] = max(localVal, mergedHearts[session.activeProfile] ?? 0)
            }
        }
        heartProgress = mergedHearts

        if now.timeIntervalSince(lastMeetingSyncAt) < 3.0,
           now >= (meetingResetGuardUntil[session.activeProfile] ?? .distantPast) {
            let localM = meetingFillProgress[session.activeProfile] ?? 0
            if localM > 0 {
                mergedMeetings[session.activeProfile] = max(localM, mergedMeetings[session.activeProfile] ?? 0)
            }
        }
        meetingFillProgress = mergedMeetings
        if let replies { instantReplies = replies }
    }

    func applyGalleryMemories(_ items: [GalleryMemoryItem]) {
        galleryMemories = items
        RemoteImageCache.shared.prefetchThumbnails(
            urls: items.compactMap { $0.thumbURL ?? $0.photoURL },
            maxPixelSize: 360,
            limit: 24
        )
    }

    private func extractTodayHeartProgress(from history: [DailyHeartProgress]) -> [CoupleProfile: Double] {
        var progress: [CoupleProfile: Double] = [.savero: 0, .soffie: 0]
        let today = session.todayJakarta
        for entry in history where entry.progressDate == today {
            progress[entry.profile] = max(progress[entry.profile] ?? 0, entry.percentage)
        }
        return progress
    }

    // MARK: - Heart, Meeting, Hammer Cancel & Streak Actions

    func updateMyHeartProgress(_ nextValue: Double, forceSync: Bool = false) {
        let clamped = max(0, min(100, nextValue))
        let targetProfile = session.activeProfile
        if clamped <= 0 {
            heartProgress[targetProfile] = 0
        } else {
            heartResetGuardUntil[targetProfile] = nil
            heartProgress[targetProfile] = max(heartProgress[targetProfile] ?? 0, clamped)
        }

        let now = Date()
        guard forceSync || clamped >= 100 || clamped <= 0 || now.timeIntervalSince(lastHeartSyncAt) > 0.55 else { return }
        lastHeartSyncAt = now
        let valueToSave = heartProgress[targetProfile] ?? clamped
        let epoch = heartMutationEpoch[targetProfile] ?? 0
        let useAdminRpc = session.isAdminAccount && session.accountProfile != targetProfile

        Task {
            do {
                let saved: Double
                if useAdminRpc {
                    saved = try await SupabaseService.shared.saveAdminHeartProgress(profile: targetProfile, percentage: valueToSave)
                } else {
                    saved = try await SupabaseService.shared.saveMyHeartProgress(valueToSave)
                }
                guard (heartMutationEpoch[targetProfile] ?? 0) == epoch else { return }
                if let guardUntil = heartResetGuardUntil[targetProfile], Date() < guardUntil { return }

                if valueToSave <= 0 {
                    heartProgress[targetProfile] = 0
                } else {
                    heartProgress[targetProfile] = max(heartProgress[targetProfile] ?? valueToSave, saved)
                }
            } catch {
                if (heartMutationEpoch[targetProfile] ?? 0) == epoch {
                    session.showBanner("Progres hati gagal tersimpan")
                }
            }
        }
    }

    func updateMyMeetingFill(_ nextValue: Double, forceSync: Bool = false) {
        let wasMutual = isMutualMeetingToday
        let clamped = max(0, min(100, nextValue))
        let targetProfile = session.activeProfile
        if clamped <= 0 {
            meetingFillProgress[targetProfile] = 0
        } else {
            meetingResetGuardUntil[targetProfile] = nil
            meetingFillProgress[targetProfile] = max(meetingFillProgress[targetProfile] ?? 0, clamped)
        }

        let now = Date()
        guard forceSync || clamped >= 100 || clamped <= 0 || now.timeIntervalSince(lastMeetingSyncAt) > 0.45 else { return }
        lastMeetingSyncAt = now
        let valueToSave = meetingFillProgress[targetProfile] ?? clamped
        let epoch = meetingMutationEpoch[targetProfile] ?? 0
        let useAdminRpc = session.isAdminAccount && session.accountProfile != targetProfile

        Task {
            do {
                let saved: Double
                if useAdminRpc {
                    saved = try await SupabaseService.shared.saveAdminMeetingFillProgress(profile: targetProfile, percentage: valueToSave)
                } else {
                    saved = try await SupabaseService.shared.saveMyMeetingFillProgress(valueToSave)
                }
                guard (meetingMutationEpoch[targetProfile] ?? 0) == epoch else { return }
                if let guardUntil = meetingResetGuardUntil[targetProfile], Date() < guardUntil { return }

                if valueToSave <= 0 {
                    meetingFillProgress[targetProfile] = 0
                } else {
                    meetingFillProgress[targetProfile] = max(meetingFillProgress[targetProfile] ?? valueToSave, saved)
                }
                if saved >= 100 && !todayMeetingProfiles.contains(targetProfile) {
                    let confirmed = try await SupabaseService.shared.confirmMeeting(
                        profile: targetProfile,
                        useAdminRpc: useAdminRpc
                    )
                    guard (meetingMutationEpoch[targetProfile] ?? 0) == epoch else { return }
                    if let guardUntil = meetingResetGuardUntil[targetProfile], Date() < guardUntil { return }

                    meetingConfirmations.removeAll { $0.id == confirmed.id }
                    meetingConfirmations.insert(confirmed, at: 0)
                    Haptics.success()
                    SoundEngine.shared.playClimaxFanfare()
                    if !wasMutual && isMutualMeetingToday {
                        collisionPlayToken += 1
                        session.showBanner("Bertemu hari ini — kedua hati menyatu")
                    } else {
                        session.showBanner("Terkonfirmasi — menunggu \(targetProfile.partner.rawValue)")
                    }
                }
            } catch {
                if (meetingMutationEpoch[targetProfile] ?? 0) == epoch {
                    session.showBanner("Konfirmasi bertemu gagal disimpan")
                }
            }
        }
    }

    func cancelMyMeetingViaHammer() {
        let profile = session.activeProfile
        let useAdminRpc = session.isAdminAccount && session.accountProfile != profile
        let nextEpoch = (meetingMutationEpoch[profile] ?? 0) + 1
        meetingMutationEpoch[profile] = nextEpoch
        meetingResetGuardUntil[profile] = Date().addingTimeInterval(6.0)
        meetingFillProgress[profile] = 0
        meetingConfirmations.removeAll { $0.profile == profile && $0.meetingDate == session.todayJakarta }

        Task {
            do {
                try await SupabaseService.shared.cancelMeetingConfirmation(
                    profile: profile,
                    useAdminRpc: useAdminRpc
                )
                if (meetingMutationEpoch[profile] ?? 0) == nextEpoch {
                    meetingFillProgress[profile] = 0
                    meetingConfirmations.removeAll { $0.profile == profile && $0.meetingDate == session.todayJakarta }
                    session.showBanner("Konfirmasi bertemu dibatalkan ke 0%.")
                }
            } catch {
                if useAdminRpc {
                    _ = try? await SupabaseService.shared.saveAdminMeetingFillProgress(profile: profile, percentage: 0)
                } else {
                    _ = try? await SupabaseService.shared.saveMyMeetingFillProgress(0)
                }
                if (meetingMutationEpoch[profile] ?? 0) == nextEpoch {
                    meetingFillProgress[profile] = 0
                    meetingConfirmations.removeAll { $0.profile == profile && $0.meetingDate == session.todayJakarta }
                    session.showBanner("Hati emas dibocorkan ke 0%.")
                }
            }
        }
    }

    func resetMyDailyHeartViaHammer() {
        let profile = session.activeProfile
        let useAdminRpc = session.isAdminAccount && session.accountProfile != profile
        let nextEpoch = (heartMutationEpoch[profile] ?? 0) + 1
        heartMutationEpoch[profile] = nextEpoch
        heartResetGuardUntil[profile] = Date().addingTimeInterval(6.0)
        heartProgress[profile] = 0
        dailyHeartHistory.removeAll { $0.profile == profile && $0.progressDate == session.todayJakarta }

        Task {
            if useAdminRpc {
                _ = try? await SupabaseService.shared.saveAdminHeartProgress(profile: profile, percentage: 0)
            } else {
                _ = try? await SupabaseService.shared.saveMyHeartProgress(0)
            }
            if (heartMutationEpoch[profile] ?? 0) == nextEpoch {
                heartProgress[profile] = 0
                session.showBanner("Hati harian dibocorkan ke 0%.")
            }
        }
    }

    func restoreYesterdayStreak() async {
        do {
            try await SupabaseService.shared.restoreStreak()
            Haptics.success()
            SoundEngine.shared.playClimaxFanfare()
            await onRefreshAfterStreakRestore?()
            session.showBanner("Streak kemarin berhasil dipulihkan!")
        } catch {
            Haptics.error()
            session.showBanner("Gagal memulihkan streak: \(error.localizedDescription)")
        }
    }

    func confirmAutoProximityMeeting(at coord: CLLocationCoordinate2D, locationMap: LocationMapStore) async {
        if let guardUntil = meetingResetGuardUntil[session.activeProfile], Date() < guardUntil { return }
        guard !isMyMeetingLockedToday else { return }

        updateMyMeetingFill(100, forceSync: true)
        Haptics.success()
        SoundEngine.shared.playSuccess()
        session.showBanner(AppStrings.t("Bertemu hari ini tercatat", en: "Today's meetup logged"))

        let sender = session.activeProfile
        let area = locationMap.resolvedLocationLabel(for: session.activeProfile)
        Task {
            await PushNotifyService.shared.notifyPartner(
                sender: sender,
                title: "Bertemu Hari Ini",
                subtitle: area,
                body: "Pertemuan kalian hari ini otomatis tercatat",
                deepLink: "saverosoffie://map",
                group: "SaveroSoffie-Map",
                level: "timeSensitive"
            )
        }

        await locationMap.recordFogCellVisit(
            lat: coord.latitude,
            lng: coord.longitude,
            together: true,
            areaName: area
        )
    }

    // MARK: - Instant Check-in, Replies & Gallery

    func submitDailyCheckin(
        expression: MoodExpression,
        rating: Int,
        diaryText: String,
        jpegPhotoData: Data?
    ) async throws {
        let saved = try await SupabaseService.shared.saveDailyCheckin(
            profile: session.activeProfile,
            expression: expression,
            rating: rating,
            diaryText: diaryText,
            jpegPhotoData: jpegPhotoData
        )
        dailyCheckins.removeAll { $0.id == saved.id }
        dailyCheckins.insert(saved, at: 0)
        onBroadcastInstantPosted?(saved)
        Haptics.success()
        SoundEngine.shared.playSuccess()
        session.showBanner(AppStrings.t("Instant berhasil dibagikan", en: "Instant shared"))

        let sender = session.activeProfile
        let cap = diaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await PushNotifyService.shared.notifyPartner(
                sender: sender,
                title: "\(sender.rawValue) · Instant Baru",
                subtitle: expression.label,
                body: cap.isEmpty ? "Baru mengirim foto Instant — ketuk untuk melihat" : cap,
                deepLink: "saverosoffie://instant",
                group: "SaveroSoffie-Instant"
            )
        }
    }

    func deleteDailyCheckin(_ item: DailyCheckin) async {
        dailyCheckins.removeAll { $0.id == item.id }
        instantReplies.removeAll { $0.checkinId == item.id }
        try? await SupabaseService.shared.deleteDailyCheckin(
            id: item.id,
            photoPath: item.photoPath,
            thumbPath: item.thumbPath
        )
        Haptics.tap()
        session.showBanner(AppStrings.t("Instant dihapus", en: "Instant deleted"))
    }

    func sendInstantReply(
        to target: CoupleProfile,
        checkinId: String? = nil,
        text: String,
        emoji: String? = nil,
        instantCaption: String? = nil
    ) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let resolvedCheckinId = checkinId ?? todayInstant(for: target)?.id
        do {
            let reply = try await SupabaseService.shared.saveInstantReply(
                checkinId: resolvedCheckinId,
                author: session.activeProfile,
                target: target,
                text: trimmed,
                emoji: emoji
            )
            instantReplies.insert(reply, at: 0)

            let coupleTid = ChatThreadKind.partner.dbThreadId(for: session.activeProfile)
            let previewText = (instantCaption?.isEmpty == false)
                ? "Instant \(target.rawValue): \(instantCaption!)"
                : "Instant \(target.rawValue)"
            let syntheticQuote = ChatMessageRecord(
                id: UUID().uuidString.lowercased(),
                threadId: coupleTid,
                senderRole: target.rawValue,
                body: previewText,
                thoughtSummary: nil,
                cardJson: nil,
                createdAt: ISO8601Cache.nowString()
            )
            if let chatMsg = try? await SupabaseService.shared.sendChatMessage(
                threadId: coupleTid,
                senderRole: session.activeProfile.rawValue,
                body: trimmed,
                replyTo: syntheticQuote
            ) {
                onAppendChatMessage?(chatMsg)
                let sender = session.activeProfile
                Task {
                    await PushNotifyService.shared.notifyPartner(
                        sender: sender,
                        title: sender.rawValue,
                        body: trimmed,
                        deepLink: "saverosoffie://chat?thread=partner",
                        group: "SaveroSoffie-Chat"
                    )
                }
            }

            Haptics.tap()
            SoundEngine.shared.playTap()
            session.showBanner(AppStrings.t("Balasan terkirim ke chat", en: "Reply sent to chat"))
        } catch {
            session.showBanner(AppStrings.t("Balasan gagal dikirim", en: "Failed to send reply"))
        }
    }

    func deleteInstantReply(_ reply: InstantReply) async {
        instantReplies.removeAll { $0.id == reply.id }
        try? await SupabaseService.shared.deleteInstantReply(id: reply.id)
        Haptics.tap()
    }

    func deleteGalleryMemory(_ item: GalleryMemoryItem) async {
        galleryMemories.removeAll { $0.id == item.id }
        onClearChatSavedGalleryBadge?(item.id)
        do {
            try await SupabaseService.shared.deleteGalleryMemory(
                id: item.id,
                photoPath: item.photoPath,
                thumbPath: item.thumbPath
            )
            Haptics.warning()
            session.showBanner(AppStrings.t("Foto dihapus dari Memori", en: "Photo deleted from Memories"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menghapus foto", en: "Failed to delete photo"))
        }
    }

    // MARK: - Seed Defaults (Matcha/Kopi, Love Letters, Couple Songs)

    private static let defaultDrinks: [DrinkReviewItem] = [
        DrinkReviewItem(id: "d1", name: "Uji Ceremonial Matcha", type: "matcha", venueName: "Kafe Unika Semarang", price: 38000, rating: 5, forWhom: "Soffie", tastingNotes: "Creamy, umami lembut, tidak pahit."),
        DrinkReviewItem(id: "d2", name: "Dirty Matcha Oat", type: "matcha", venueName: "Tembalang Coffee", price: 34000, rating: 4, forWhom: "Soffie", tastingNotes: "Perpaduan oat milk & espresso pas buat sore."),
        DrinkReviewItem(id: "d3", name: "V60 Gayo Honey", type: "kopi", venueName: "Pleburan Roastery", price: 32000, rating: 5, forWhom: "Savero", tastingNotes: "Clean, aroma floral manis, aftertaste panjang."),
        DrinkReviewItem(id: "d4", name: "Es Kopi Susu Gula Aren", type: "kopi", venueName: "Kopi Nako Tembalang", price: 26000, rating: 5, forWhom: "Savero", tastingNotes: "Balance kopi & manis aren untuk begadang tugas.")
    ]

    private static let defaultLetters: [LoveLetterItem] = [
        LoveLetterItem(id: "l1", sender: "Savero", recipient: "Soffie", title: "Dari Malam Pertama di Mie Gacoan", unlockDate: "2026-08-26", content: "Terima kasih sudah selalu membuat setiap sudut Semarang — dari Pleburan sampai subuh berkabut di Jangli — terasa seperti rumah paling hangat.", isOpened: true),
        LoveLetterItem(id: "l2", sender: "Soffie", recipient: "Savero", title: "Untuk Hari Anniversary Pertama Kita", unlockDate: "2027-08-26", content: "Kalau surat ini sudah bisa dibuka, artinya satu tahun penuh sudah kita lewati bersama dengan segala tawa, kopi, matcha, dan rindu.", isOpened: false)
    ]

    private static let defaultSongs: [CoupleSongItem] = [
        CoupleSongItem(id: "s1", title: "Sempurna", artist: "Andra & The Backbone", album: "Andra & The Backbone", durationLabel: "4:27", memoryNote: "Lagu yang selalu bikin inget malam pertama ngobrol panjang."),
        CoupleSongItem(id: "s2", title: "Best Part", artist: "Daniel Caesar ft. H.E.R.", album: "Freudian", durationLabel: "3:29", memoryNote: "Soundtrack santai hujan sore di Semarang."),
        CoupleSongItem(id: "s3", title: "About You", artist: "The 1975", album: "Being Funny in a Foreign Language", durationLabel: "5:26", memoryNote: "Diputar pelan tiap pulang malam dari Undip.")
    ]
}
