import Foundation
import Observation

/// Owns work shifts, couple reminders, Bayesian cycle records/daily biomarkers/intimate logs,
/// wishlist places, shared cinema catalog (movies, TV series, actors, movie night plans), favorite singers,
/// and Apple Calendar + local notification schedule syncing.
@MainActor
@Observable
final class AgendaCycleStore {
    var workShifts: [WorkShiftRecord] = []
    var reminders: [CoupleReminderItem] = []
    var cycleRecords: [CycleRecord] = []
    var cycleDailyLogs: [CycleDailyLog] = []
    var isExtractingFloHistory = false
    var intimateLogs: [IntimateLog] = []
    var wishlistPlaces: [WishlistPlace] = []
    var movies: [MovieItem] = []
    var tvSeries: [TvSeriesItem] = []
    var savedAnime: [SavedAnimeItem] = []
    var actors: [ActorItem] = []
    var movieNightPlan: MovieNightPlan?
    var favoriteSingers: [FavoriteSingerItem] = []
    var isLoadingTab = false

    @ObservationIgnored private let session: AppSessionStore
    @ObservationIgnored private let locationMap: LocationMapStore
    @ObservationIgnored private var loadedDomains: Set<String> = []
    @ObservationIgnored var partnerDisplayNameProvider: (() -> String)?
    @ObservationIgnored var chatEventMessagesProvider: (() -> [ChatMessageRecord])?

    init(session: AppSessionStore, locationMap: LocationMapStore) {
        self.session = session
        self.locationMap = locationMap
    }

    var cycleDailyLogsByDate: [String: CycleDailyLog] {
        Dictionary(uniqueKeysWithValues: cycleDailyLogs.map { ($0.logDate, $0) })
    }

    var currentCycleForecast: CycleForecast? {
        CyclePredictionEngine.forecast(
            from: cycleRecords,
            dailyLogs: cycleDailyLogs,
            workShifts: workShifts,
            todayYMD: session.todayJakarta
        )
    }

    // MARK: - Domain Loading & Cache Control

    func invalidateLoadedDomains() {
        loadedDomains.removeAll()
    }

    func clearOnSignOut() {
        loadedDomains.removeAll()
        workShifts = []
        reminders = []
        wishlistPlaces = []
        cycleRecords = []
        cycleDailyLogs = []
        intimateLogs = []
        movies = []
        tvSeries = []
        savedAnime = []
        actors = []
        movieNightPlan = nil
        favoriteSingers = []
    }

    func loadAgendaDomains(force: Bool = false) async {
        if force {
            loadedDomains.remove("siklus")
            loadedDomains.remove("wishlist")
            loadedDomains.remove("film")
        }
        isLoadingTab = true
        defer { isLoadingTab = false }

        if !loadedDomains.contains("siklus") {
            async let cyclesTask = SupabaseService.shared.loadCycleRecords()
            async let dailyCycleTask = SupabaseService.shared.loadCycleDailyLogs()
            async let intimateTask = SupabaseService.shared.loadIntimateLogs()
            async let shiftsTask = SupabaseService.shared.loadWorkShifts()
            async let remTask = SupabaseService.shared.loadReminders()
            if let c = try? await cyclesTask { cycleRecords = c }
            if let d = try? await dailyCycleTask { cycleDailyLogs = d }
            if let l = try? await intimateTask { intimateLogs = l }
            if let s = try? await shiftsTask { workShifts = s }
            if let r = try? await remTask { reminders = r }
            loadedDomains.insert("siklus")
        }
        if !loadedDomains.contains("wishlist") {
            if let fetched = try? await SupabaseService.shared.loadWishlistPlaces() {
                wishlistPlaces = fetched
                loadedDomains.insert("wishlist")
            }
        }
        if !loadedDomains.contains("film") {
            if let catalog = try? await SupabaseService.shared.loadSharedMediaCatalog() {
                movies = catalog.movies
                tvSeries = catalog.series
                actors = catalog.actors
                savedAnime = catalog.savedAnime
                loadedDomains.insert("film")
            }
        }
        syncDeviceSchedules()
    }

    func ensureSingersLoaded() async {
        if !loadedDomains.contains("romantis"),
           let singers = try? await SupabaseService.shared.loadFavoriteSingers() {
            favoriteSingers = singers
            loadedDomains.insert("romantis")
        }
    }

    func refreshRomanticDomain() async {
        if let singers = try? await SupabaseService.shared.loadFavoriteSingers() {
            favoriteSingers = singers
        }
        if let p = try? await SupabaseService.shared.loadMemoryPins() {
            await locationMap.applyPins(p)
        }
    }

    // MARK: - Device Calendar & Local Notifications Sync

    func syncDeviceSchedules() {
        let pName = partnerDisplayNameProvider?() ?? session.activeProfile.partner.rawValue
        let events = chatEventMessagesProvider?() ?? []
        LocalReminderScheduler.syncAll(
            reminders: reminders,
            shifts: workShifts,
            cycleRecords: cycleRecords,
            cycleDailyLogs: cycleDailyLogs,
            partnerDisplayName: pName,
            todayYMD: session.todayJakarta
        )
        AppleCalendarSyncService.shared.syncIfEnabled(
            shifts: workShifts,
            reminders: reminders,
            moviePlan: movieNightPlan,
            chatEvents: events,
            cycleRecords: cycleRecords,
            cycleDailyLogs: cycleDailyLogs,
            partnerDisplayName: pName,
            todayYMD: session.todayJakarta
        )
    }

    func enableAndSyncAppleCalendar() async {
        let pName = partnerDisplayNameProvider?() ?? session.activeProfile.partner.rawValue
        let events = chatEventMessagesProvider?() ?? []
        let ok = await AppleCalendarSyncService.shared.enableAndSync(
            shifts: workShifts,
            reminders: reminders,
            moviePlan: movieNightPlan,
            chatEvents: events,
            cycleRecords: cycleRecords,
            cycleDailyLogs: cycleDailyLogs,
            partnerDisplayName: pName,
            todayYMD: session.todayJakarta
        )
        if ok {
            Haptics.success()
            let cnt = AppleCalendarSyncService.shared.lastSyncedCount
            session.showBanner(AppStrings.t("Apple Calendar tersinkron (\(cnt) jadwal)", en: "Apple Calendar synced (\(cnt) events)"))
        } else {
            Haptics.warning()
            session.showBanner(AppleCalendarSyncService.shared.lastError ?? AppStrings.t("Izin Apple Calendar diperlukan", en: "Calendar access needed"))
        }
    }

    // MARK: - Work Shifts & Reminders

    func saveWorkShift(
        profile: CoupleProfile,
        date: String,
        code: String,
        start: String?,
        end: String?,
        notes: String?,
        rotationLabel: String? = nil
    ) async {
        do {
            let saved = try await SupabaseService.shared.saveWorkShift(
                profile: profile,
                shiftDate: date,
                shiftCode: code,
                startTime: start,
                endTime: end,
                notes: notes,
                rotationLabel: rotationLabel
            )
            workShifts.removeAll { $0.profile == saved.profile && $0.shiftDate == saved.shiftDate }
            workShifts.append(saved)
            workShifts.sort { $0.shiftDate < $1.shiftDate }
            syncDeviceSchedules()
            Haptics.success()
            session.showBanner(AppStrings.t("Shift tersimpan", en: "Shift saved"))
        } catch {
            session.showBanner(AppStrings.t("Gagal menyimpan shift", en: "Failed to save shift"))
        }
    }

    func deleteWorkShift(profile: CoupleProfile, shiftDate: String) async {
        workShifts.removeAll { $0.profile == profile.rawValue && $0.shiftDate == shiftDate }
        do {
            try await SupabaseService.shared.deleteWorkShift(profile: profile, shiftDate: shiftDate)
            syncDeviceSchedules()
            Haptics.tap()
            session.showBanner(AppStrings.t("Shift dihapus", en: "Shift removed"))
        } catch {
            if let reloaded = try? await SupabaseService.shared.loadWorkShifts() {
                workShifts = reloaded
            }
            session.showBanner(AppStrings.t("Gagal menghapus shift", en: "Failed to delete shift"))
        }
    }

    func addCoupleReminder(title: String, fireAt: Date, targetProfile: String = "Berdua") async {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            let saved = try await SupabaseService.shared.addReminder(
                title: clean,
                fireAt: fireAt,
                targetProfile: targetProfile,
                createdBy: session.activeProfile.rawValue
            )
            reminders.append(saved)
            reminders.sort { $0.fireAt < $1.fireAt }
            syncDeviceSchedules()
            Haptics.success()
            session.showBanner(AppStrings.t("Pengingat tersimpan", en: "Reminder saved"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan pengingat", en: "Failed to save reminder"))
        }
    }

    func completeReminder(_ item: CoupleReminderItem) async {
        reminders.removeAll { $0.id == item.id }
        Haptics.success()
        do {
            try await SupabaseService.shared.markReminderDone(id: item.id, isDone: true)
            syncDeviceSchedules()
        } catch {
            if let reloaded = try? await SupabaseService.shared.loadReminders() {
                reminders = reloaded
            }
        }
    }

    // MARK: - Wishlist (with Auto-Pin!)

    func addWishlistPlace(_ place: WishlistPlace) async {
        wishlistPlaces.insert(place, at: 0)
        do {
            try await SupabaseService.shared.saveWishlistPlace(place)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner("Wishlist \"\(place.name)\" tersimpan.")
        } catch {
            session.showBanner("Wishlist gagal disimpan.")
        }
    }

    func toggleWishlistVisited(_ place: WishlistPlace) async {
        let nowVisited = !(place.isVisited ?? false)
        var updated = place
        updated.isVisited = nowVisited
        if let idx = wishlistPlaces.firstIndex(where: { $0.id == place.id }) {
            wishlistPlaces[idx] = updated
        }
        Haptics.success()
        try? await SupabaseService.shared.saveWishlistPlace(updated)

        if nowVisited && !locationMap.pins.contains(where: { $0.title.localizedCaseInsensitiveCompare(place.name) == .orderedSame }) {
            let newPin = MemoryPin(
                id: "pin-wish-\(UUID().uuidString.lowercased().prefix(8))",
                title: place.name,
                date: session.todayJakarta,
                time: nil,
                description: place.notes ?? "Wishlist tercapai di \(place.area)!",
                photos: [],
                rating: 5,
                tags: ["Wishlist Tercapai", place.category.label],
                category: place.category,
                lat: -7.0051 + Double.random(in: -0.02...0.02),
                lng: 110.4381 + Double.random(in: -0.02...0.02),
                mapUrl: place.mapUrl,
                status: "visited",
                addedBy: session.activeProfile.rawValue,
                isSensitive: false
            )
            locationMap.pins.insert(newPin, at: 0)
            try? await SupabaseService.shared.saveMemoryPin(newPin)
            session.showBanner("Tercapai! \"\(place.name)\" otomatis masuk Peta Kenangan.")
        }
    }

    func deleteWishlistPlace(_ place: WishlistPlace) async {
        wishlistPlaces.removeAll { $0.id == place.id }
        try? await SupabaseService.shared.deleteWishlistPlace(id: place.id)
    }

    // MARK: - Clinical Cycle, Biomarkers, Flo Importer & Intimate Logs

    func addCycleRecord(_ record: CycleRecord) async {
        cycleRecords.removeAll { $0.id == record.id || $0.startDate == record.startDate }
        cycleRecords.insert(record, at: 0)
        cycleRecords.sort { $0.startDate > $1.startDate }
        do {
            try await SupabaseService.shared.saveCycleRecord(record)
            syncDeviceSchedules()
            Haptics.success()
            session.showBanner(AppStrings.t("Catatan siklus tersimpan", en: "Cycle record saved"))
        } catch {
            session.showBanner(AppStrings.t("Catatan siklus gagal disimpan", en: "Failed to save cycle"))
        }
    }

    func deleteCycleRecord(_ record: CycleRecord) async {
        cycleRecords.removeAll { $0.id == record.id }
        do {
            try await SupabaseService.shared.deleteCycleRecord(id: record.id)
            syncDeviceSchedules()
            Haptics.tap()
            session.showBanner(AppStrings.t("Catatan siklus dihapus", en: "Cycle record removed"))
        } catch {
            if let reloaded = try? await SupabaseService.shared.loadCycleRecords() {
                cycleRecords = reloaded
            }
        }
    }

    func saveCycleDailyLog(_ log: CycleDailyLog) async {
        do {
            if log.hasAnySignal {
                let saved = try await SupabaseService.shared.upsertCycleDailyLog(log)
                cycleDailyLogs.removeAll { $0.logDate == saved.logDate }
                cycleDailyLogs.insert(saved, at: 0)
                cycleDailyLogs.sort { $0.logDate > $1.logDate }
            } else {
                cycleDailyLogs.removeAll { $0.logDate == log.logDate }
                try await SupabaseService.shared.deleteCycleDailyLog(logDate: log.logDate)
            }
            syncDeviceSchedules()
            Haptics.success()
            session.showBanner(AppStrings.t("Biomarker & gejala diperbarui", en: "Biomarkers & symptoms updated"))
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal menyimpan biomarker", en: "Failed to save biomarker"))
        }
    }

    func extractFloCycleHistoryFromImage(jpegData: Data) async -> (entries: [ExtractedFloCycleEntry], note: String?) {
        isExtractingFloHistory = true
        defer { isExtractingFloHistory = false }
        let att = MimoAttachmentPayload(
            kind: "image",
            mimeType: "image/jpeg",
            fileName: "flo-history.jpg",
            base64Data: jpegData.base64EncodedString(),
            storagePath: nil,
            textContent: nil
        )
        do {
            let res = try await MimoService.shared.extractFloCycleHistory(prompt: "", attachment: att)
            return (res.cycles ?? [], res.note)
        } catch {
            session.showBanner(AppStrings.t("Gagal membaca screenshot Flo", en: "Failed to read Flo screenshot"))
            return ([], nil)
        }
    }

    func extractFloCycleHistoryFromText(_ rawText: String) async -> (entries: [ExtractedFloCycleEntry], note: String?) {
        let clean = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return ([], nil) }
        isExtractingFloHistory = true
        defer { isExtractingFloHistory = false }
        do {
            let res = try await MimoService.shared.extractFloCycleHistory(prompt: clean, attachment: nil)
            return (res.cycles ?? [], res.note)
        } catch {
            session.showBanner(AppStrings.t("Gagal membaca teks riwayat Flo", en: "Failed to read Flo history text"))
            return ([], nil)
        }
    }

    func commitImportedFloCycles(_ entries: [ExtractedFloCycleEntry]) async {
        let sorted = entries
            .filter { JakartaDate.parse($0.startDate) != nil && $0.startDate <= session.todayJakarta }
            .sorted { $0.startDate < $1.startDate }
        guard !sorted.isEmpty else { return }

        var savedCount = 0
        for (idx, item) in sorted.enumerated() {
            let derivedCycleLen: Int = {
                if idx > 0, let gap = JakartaDate.daysBetween(sorted[idx - 1].startDate, and: item.startDate), (20...45).contains(gap) {
                    return gap
                }
                if idx + 1 < sorted.count, let gap = JakartaDate.daysBetween(item.startDate, and: sorted[idx + 1].startDate), (20...45).contains(gap) {
                    return gap
                }
                return 29
            }()
            let pLen = max(2, min(10, item.periodLength))
            let rec = CycleRecord(
                id: "cycle-\(item.startDate)",
                startDate: item.startDate,
                endDate: JakartaDate.offsetDays(pLen - 1, from: item.startDate),
                recordedPeriodEndDate: JakartaDate.offsetDays(pLen - 1, from: item.startDate),
                fertileStartDate: nil,
                fertileEndDate: nil,
                ovulationDate: nil,
                cycleLength: derivedCycleLen,
                periodLength: pLen,
                notes: (item.notes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? item.notes : "Impor riwayat Flo",
                flow: "sedang",
                pain: "ringan",
                mood: nil
            )
            do {
                try await SupabaseService.shared.saveCycleRecord(rec)
                cycleRecords.removeAll { $0.id == rec.id || $0.startDate == rec.startDate }
                cycleRecords.append(rec)
                savedCount += 1
            } catch {
                continue
            }
        }
        cycleRecords.sort { $0.startDate > $1.startDate }
        syncDeviceSchedules()
        Haptics.success()
        session.showBanner(AppStrings.t("\(savedCount) riwayat siklus tersimpan & dikalibrasi", en: "\(savedCount) cycle records saved & calibrated"))
    }

    func addIntimateLog(_ log: IntimateLog) async {
        intimateLogs.insert(log, at: 0)
        do {
            try await SupabaseService.shared.saveIntimateLog(log)
            Haptics.success()
            session.showBanner("Catatan intim tersimpan.")
        } catch {
            session.showBanner("Catatan intim gagal disimpan.")
        }
    }

    func deleteIntimateLog(_ log: IntimateLog) async {
        intimateLogs.removeAll { $0.id == log.id }
        try? await SupabaseService.shared.deleteIntimateLog(id: log.id)
    }

    func wipeAllCycleData() async {
        cycleRecords = []
        cycleDailyLogs = []
        intimateLogs = []
        try? await SupabaseService.shared.wipeCycleAndIntimateRecords()
        syncDeviceSchedules()
        Haptics.warning()
        session.showBanner("Seluruh data siklus, biomarker & intim telah dihapus.")
    }

    // MARK: - Shared Cinema Catalog & Favorite Singers

    private func normalizedMovieForPersistence(_ movie: MovieItem) -> MovieItem {
        guard movie.tmdbId == nil || movie.tmdbId == 0 else { return movie }
        var copy = movie
        let trimmedId = copy.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let seed = trimmedId.isEmpty ? copy.title : trimmedId
        copy.tmdbId = CinemaStableHash.negativeTmdbFallbackId(for: seed)
        return copy
    }

    func updateMovie(_ movie: MovieItem) async {
        let normalized = normalizedMovieForPersistence(movie)
        if let idx = movies.firstIndex(where: { $0.id == normalized.id }) {
            movies[idx] = normalized
        } else {
            movies.insert(normalized, at: 0)
        }
        try? await SupabaseService.shared.saveMovieItem(normalized)
        Haptics.tap()
    }

    func addMovie(_ movie: MovieItem) async {
        let normalized = normalizedMovieForPersistence(movie)
        movies.removeAll { $0.id == normalized.id || (normalized.tmdbId != nil && $0.tmdbId == normalized.tmdbId) }
        movies.insert(normalized, at: 0)
        do {
            try await SupabaseService.shared.saveMovieItem(normalized)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner("\(normalized.title) ditambahkan")
        } catch {
            session.showBanner("Film gagal tersimpan")
        }
    }

    func removeMovie(_ movie: MovieItem) async {
        movies.removeAll { $0.id == movie.id }
        try? await SupabaseService.shared.deleteMediaCatalogByStableId(
            kind: "movie",
            id: movie.id,
            tmdbId: movie.tmdbId
        )
        Haptics.tap()
    }

    func addTvSeries(_ series: TvSeriesItem) async {
        tvSeries.removeAll { $0.id == series.id || (series.tmdbId != nil && $0.tmdbId == series.tmdbId) }
        tvSeries.insert(series, at: 0)
        do {
            try await SupabaseService.shared.saveTvSeriesItem(series)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner("\(series.title) ditambahkan")
        } catch {
            session.showBanner("Serial gagal tersimpan")
        }
    }

    func removeTvSeries(_ series: TvSeriesItem) async {
        tvSeries.removeAll { $0.id == series.id }
        try? await SupabaseService.shared.deleteMediaCatalogByStableId(
            kind: "tv",
            id: series.id,
            tmdbId: series.tmdbId
        )
        Haptics.tap()
    }

    func addSavedAnime(_ anime: SavedAnimeItem) async {
        var normalized = anime
        normalized.tmdbId = anime.malId
        savedAnime.removeAll { $0.malId == normalized.malId || $0.id == normalized.id }
        savedAnime.insert(normalized, at: 0)
        do {
            try await SupabaseService.shared.saveAnimeItem(normalized)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner("\(normalized.title) ditambahkan")
        } catch {
            session.showBanner("Anime gagal tersimpan")
        }
    }

    func updateSavedAnime(_ anime: SavedAnimeItem) async {
        var normalized = anime
        normalized.tmdbId = anime.malId
        if let idx = savedAnime.firstIndex(where: { $0.malId == normalized.malId || $0.id == normalized.id }) {
            savedAnime[idx] = normalized
        } else {
            savedAnime.insert(normalized, at: 0)
        }
        try? await SupabaseService.shared.saveAnimeItem(normalized)
        Haptics.tap()
    }

    func removeSavedAnime(_ anime: SavedAnimeItem) async {
        savedAnime.removeAll { $0.malId == anime.malId || $0.id == anime.id }
        try? await SupabaseService.shared.deleteMediaCatalogByStableId(
            kind: "anime",
            id: anime.id,
            tmdbId: anime.malId
        )
        Haptics.tap()
    }

    func addActor(_ actor: ActorItem) async {
        actors.removeAll { $0.id == actor.id || (actor.tmdbId != nil && $0.tmdbId == actor.tmdbId) }
        actors.insert(actor, at: 0)
        do {
            try await SupabaseService.shared.saveActorItem(actor)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner("\(actor.name) ditambahkan")
        } catch {
            session.showBanner("Aktor gagal tersimpan")
        }
    }

    func toggleSeriesEpisode(_ series: TvSeriesItem, key: String) async {
        var updated = series
        var keys = Set(updated.watchedEpisodeKeys ?? [])
        if keys.contains(key) {
            keys.remove(key)
        } else {
            keys.insert(key)
        }
        updated.watchedEpisodeKeys = Array(keys).sorted()
        updated.watchedEpisodes = keys.count
        if let total = updated.totalEpisodes, total > 0, keys.count >= total {
            updated.status = "completed"
        } else if !keys.isEmpty {
            updated.status = "watching"
        }
        if let idx = tvSeries.firstIndex(where: { $0.id == series.id }) {
            tvSeries[idx] = updated
        }
        Haptics.tap()
        try? await SupabaseService.shared.saveTvSeriesItem(updated)
    }

    func scheduleMovieNight(movie: MovieItem, date: Date, snacks: String) async {
        let iso = ISO8601Cache.string(from: date)
        let nowIso = ISO8601Cache.nowString()
        let plan = MovieNightPlan(
            id: movieNightPlan?.id ?? "mn-\(UUID().uuidString.lowercased().prefix(8))",
            movieId: movie.id,
            movieTitle: movie.title,
            posterUrl: movie.posterUrl,
            scheduledAt: iso,
            snacks: snacks,
            drinks: nil,
            plannedBy: session.activeProfile.rawValue,
            confirmedBySavero: true,
            confirmedBySoffie: true,
            status: "confirmed",
            createdAt: nowIso,
            updatedAt: nowIso
        )
        movieNightPlan = plan
        do {
            try await SupabaseService.shared.saveMovieNightPlan(plan)
            syncDeviceSchedules()
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner("Movie Night \"\(movie.title)\" terjadwal di Beranda.")
        } catch {
            session.showBanner("Gagal menyimpan jadwal Movie Night.")
        }
    }

    func completeMovieNight() async {
        guard var plan = movieNightPlan else { return }
        if let idx = movies.firstIndex(where: { $0.id == plan.movieId || $0.title == plan.movieTitle }) {
            movies[idx].status = "together"
            movies[idx].watchedDate = session.todayJakarta
            let normalized = normalizedMovieForPersistence(movies[idx])
            movies[idx] = normalized
            try? await SupabaseService.shared.saveMovieItem(normalized)
        }
        plan.status = "cancelled"
        movieNightPlan = nil
        try? await SupabaseService.shared.saveMovieNightPlan(plan)
        syncDeviceSchedules()
        Haptics.success()
        session.showBanner("Movie Night selesai — film ditandai ditonton berdua!")
    }

    func addFavoriteSinger(name: String, description: String) async {
        let item = FavoriteSingerItem(
            id: "singer-\(UUID().uuidString.lowercased().prefix(8))",
            profile: session.activeProfile.rawValue,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            photoUrl: nil,
            createdAt: ISO8601Cache.nowString()
        )
        favoriteSingers.insert(item, at: 0)
        try? await SupabaseService.shared.saveFavoriteSinger(item)
        Haptics.success()
        session.showBanner("Penyanyi \"\(item.name)\" tersimpan.")
    }

    func deleteFavoriteSinger(_ item: FavoriteSingerItem) async {
        favoriteSingers.removeAll { $0.id == item.id }
        try? await SupabaseService.shared.deleteFavoriteSinger(id: item.id)
    }
}
