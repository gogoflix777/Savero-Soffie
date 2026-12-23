import CoreLocation
import Foundation
import Observation

/// Owns live partner locations, known landmarks, watch alerts, memory pins, visited fog cells, and spatial distance/ETA metrics.
@MainActor
@Observable
final class LocationMapStore {
    var liveLocations: [CoupleProfile: LiveLocationRecord] = [:]
    var knownPlaces: [KnownPlace] = []
    var locationWatchAlerts: [LocationWatchAlert] = []
    var pins: [MemoryPin] = []
    var visitedFogCells: [VisitedFogCell] = []
    var otwTripHistory: [OtwTripRecord] = []
    var resolvedPinPhotoURLs: [String: URL] = [:]

    @ObservationIgnored private let session: AppSessionStore
    @ObservationIgnored var partnerDisplayNameProvider: (() -> String)?
    @ObservationIgnored private(set) var pinsLoaded = false

    init(session: AppSessionStore) {
        self.session = session
    }

    var visiblePins: [MemoryPin] {
        session.settings.isGuestMode ? pins.filter { !($0.isSensitive ?? false) } : pins
    }

    func resolvedPhotoURL(for raw: String) -> URL? {
        if let cached = resolvedPinPhotoURLs[raw] { return cached }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        return nil
    }

    func resolvedLocationLabel(for profile: CoupleProfile) -> String {
        let coord: CLLocationCoordinate2D?
        let fallbackArea: String?

        if profile == session.activeProfile {
            if let live = SmartLocationEngine.shared.currentLocation {
                coord = live.coordinate
                fallbackArea = SmartLocationEngine.shared.currentAreaLabel
            } else if let rec = liveLocations[profile] {
                coord = CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)
                fallbackArea = rec.areaLabel
            } else {
                coord = nil
                fallbackArea = SmartLocationEngine.shared.currentAreaLabel
            }
        } else {
            guard let rec = liveLocations[profile], !rec.ghostMode else {
                return AppStrings.t("Terjeda", en: "Paused")
            }
            coord = CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)
            fallbackArea = rec.areaLabel
        }

        if let c = coord {
            let loc = CLLocation(latitude: c.latitude, longitude: c.longitude)
            var bestPlace: (label: String, dist: Double)?
            for place in knownPlaces {
                let d = loc.distance(from: CLLocation(latitude: place.lat, longitude: place.lng))
                let threshold = max(120.0, Double(place.radiusM))
                if d <= threshold, bestPlace == nil || d < bestPlace!.dist {
                    bestPlace = (place.label, d)
                }
            }
            if let matched = bestPlace {
                return matched.label
            }
        }

        let cleaned = (fallbackArea ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Semarang" : cleaned
    }

    var coupleDirectDistanceMeters: Double? {
        guard let partnerLoc = liveLocations[session.activeProfile.partner], !partnerLoc.ghostMode else {
            return nil
        }
        let myCoord: CLLocationCoordinate2D?
        if let live = SmartLocationEngine.shared.currentLocation {
            myCoord = live.coordinate
        } else if let myRec = liveLocations[session.activeProfile] {
            myCoord = CLLocationCoordinate2D(latitude: myRec.lat, longitude: myRec.lng)
        } else {
            myCoord = nil
        }
        guard let mine = myCoord else { return nil }
        return CLLocation(latitude: mine.latitude, longitude: mine.longitude)
            .distance(from: CLLocation(latitude: partnerLoc.lat, longitude: partnerLoc.lng))
    }

    var isCoupleNearbyNow: Bool {
        if SmartLocationEngine.shared.isTogetherNow { return true }
        guard let d = coupleDirectDistanceMeters else { return false }
        return d <= 55.0
    }

    var coupleDistanceAndEtaText: (distance: String, etaMinutes: Int)? {
        guard let meters = coupleDirectDistanceMeters else { return nil }
        let pName = partnerDisplayNameProvider?() ?? session.activeProfile.partner.rawValue
        if let route = SmartLocationEngine.shared.activeRoute,
           route.destinationLabel.lowercased() == pName.lowercased()
            || route.destinationLabel.lowercased() == session.activeProfile.partner.rawValue.lowercased() {
            return (SmartLocationEngine.formatDistanceKm(route.distanceMeters), max(1, route.etaMinutes))
        }
        let roadMeters = meters * 1.25
        let etaMin = max(1, Int(round((roadMeters / 1000.0) / 26.0 * 60.0)))
        return (SmartLocationEngine.formatDistanceKm(meters), etaMin)
    }

    var partnerDistanceText: String {
        guard let partnerLoc = liveLocations[session.activeProfile.partner], !partnerLoc.ghostMode else {
            return AppStrings.t("Lokasi terjeda", en: "Location paused")
        }
        if let d = coupleDirectDistanceMeters {
            return SmartLocationEngine.formatDistanceKm(d)
        }
        return partnerLoc.areaLabel ?? "Semarang"
    }

    // MARK: - Refresh Helpers

    func applyLiveLocations(_ l: [CoupleProfile: LiveLocationRecord]) {
        liveLocations = l
        SmartLocationEngine.shared.evaluateProximity(
            myRecord: l[session.activeProfile],
            partnerRecord: l[session.activeProfile.partner]
        )
        Task { await SmartLocationEngine.shared.syncRoutesFromLiveLocations(l) }
    }

    func applyKnownPlaces(_ p: [KnownPlace]) {
        knownPlaces = p
        SmartLocationEngine.shared.syncLandmarkGeofences(p)
    }

    func applyWatchAlerts(_ w: [LocationWatchAlert]) {
        locationWatchAlerts = w
        SmartLocationEngine.shared.syncLocationWatchAlerts(w, for: session.activeProfile)
    }

    func applyPins(_ fetched: [MemoryPin]) async {
        pins = fetched
        pinsLoaded = true
        let resolvedMap = await SupabaseService.shared.resolveManagedPinPhotos(for: fetched)
        resolvedPinPhotoURLs.merge(resolvedMap) { _, new in new }
    }

    func refreshLiveLocationOnly() async {
        if let l = try? await SupabaseService.shared.loadLiveLocations() {
            applyLiveLocations(l)
        }
    }

    func activeOtwTrip(for profile: CoupleProfile) -> OtwTripRecord? {
        otwTripHistory.first { $0.profile == profile.rawValue && $0.isActive }
    }

    func refreshOtwTrips() async {
        if let trips = try? await SupabaseService.shared.loadOtwTripHistory(limit: 40) {
            otwTripHistory = trips
        }
    }

    func deleteOtwTrip(_ trip: OtwTripRecord) async {
        otwTripHistory.removeAll { $0.id == trip.id }
        try? await SupabaseService.shared.deleteOtwTrip(id: trip.id)
        Haptics.tap()
    }

    func loadMapTab(forcePins: Bool = false) async {
        async let locTask = SupabaseService.shared.loadLiveLocations()
        async let placesTask = SupabaseService.shared.loadKnownPlaces()
        async let watchesTask = SupabaseService.shared.loadLocationWatchAlerts()
        async let fogTask = SupabaseService.shared.loadVisitedFogCells()
        async let tripsTask = SupabaseService.shared.loadOtwTripHistory(limit: 40)
        if (forcePins || !pinsLoaded),
           let fetched = try? await SupabaseService.shared.loadMemoryPins() {
            await applyPins(fetched)
        }
        if let l = try? await locTask { applyLiveLocations(l) }
        if let p = try? await placesTask { applyKnownPlaces(p) }
        if let w = try? await watchesTask { applyWatchAlerts(w) }
        if let fog = try? await fogTask { visitedFogCells = fog }
        if let trips = try? await tripsTask { otwTripHistory = trips }
    }

    func clearOnSignOut() {
        pinsLoaded = false
        pins = []
        liveLocations = [:]
        knownPlaces = []
        locationWatchAlerts = []
        visitedFogCells = []
        otwTripHistory = []
        resolvedPinPhotoURLs = [:]
    }

    func invalidatePinsCache() {
        pinsLoaded = false
    }

    // MARK: - Mutations (Pins, Landmarks, Watches, Fog-of-War)

    func addMemoryPin(_ pin: MemoryPin) async {
        pins.insert(pin, at: 0)
        do {
            try await SupabaseService.shared.saveMemoryPin(pin)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            session.showBanner("Pin \"\(pin.title)\" ditambahkan ke peta.")
        } catch {
            session.showBanner("Pin gagal disimpan.")
        }
    }

    func deleteMemoryPin(_ pin: MemoryPin) async {
        pins.removeAll { $0.id == pin.id }
        try? await SupabaseService.shared.deleteMemoryPin(id: pin.id)
        Haptics.tap()
    }

    func addMemoryPinWithPhoto(_ pin: MemoryPin, jpegData: Data?) async {
        await addMemoryPinWithPhotos(pin, newJpegDataList: jpegData.map { [$0] } ?? [])
    }

    func addMemoryPinWithPhotos(_ pin: MemoryPin, newJpegDataList: [Data]) async {
        var finalPin = pin
        var uploadedRefs: [String] = pin.photos
        var failedUploads = 0

        for (idx, jpegData) in newJpegDataList.enumerated() {
            do {
                let uploaded = try await SupabaseService.shared.uploadMemoryPinPhoto(
                    pinId: pin.id,
                    jpegData: jpegData,
                    index: uploadedRefs.count + idx
                )
                uploadedRefs.append(uploaded.managedRef)
                if let u = uploaded.signedURL {
                    resolvedPinPhotoURLs[uploaded.managedRef] = u
                }
            } catch {
                failedUploads += 1
            }
        }

        finalPin.photos = uploadedRefs
        await addMemoryPin(finalPin)
        if failedUploads > 0 {
            session.showBanner(AppStrings.t(
                "Pin tersimpan, tapi \(failedUploads) foto gagal diunggah. Coba edit pin untuk ulang.",
                en: "Pin saved, but \(failedUploads) photo(s) failed to upload. Edit pin to retry."
            ))
        }
        await recordFogCellVisit(lat: finalPin.lat, lng: finalPin.lng, together: true, areaName: finalPin.title)
    }

    func updateMemoryPinWithPhotos(
        _ pin: MemoryPin,
        keptPhotoRefs: [String],
        newJpegDataList: [Data]
    ) async {
        var updatedPin = pin
        var finalPhotos = keptPhotoRefs
        var failedUploads = 0

        for (idx, jpegData) in newJpegDataList.enumerated() {
            do {
                let uploaded = try await SupabaseService.shared.uploadMemoryPinPhoto(
                    pinId: pin.id,
                    jpegData: jpegData,
                    index: finalPhotos.count + idx
                )
                finalPhotos.append(uploaded.managedRef)
                if let u = uploaded.signedURL {
                    resolvedPinPhotoURLs[uploaded.managedRef] = u
                }
            } catch {
                failedUploads += 1
            }
        }

        updatedPin.photos = finalPhotos
        if let idx = pins.firstIndex(where: { $0.id == updatedPin.id }) {
            pins[idx] = updatedPin
        } else {
            pins.insert(updatedPin, at: 0)
        }

        do {
            try await SupabaseService.shared.saveMemoryPin(updatedPin)
            Haptics.success()
            SoundEngine.shared.playSuccess()
            if failedUploads > 0 {
                session.showBanner(AppStrings.t(
                    "Kenangan diperbarui, tapi \(failedUploads) foto gagal diunggah.",
                    en: "Memory updated, but \(failedUploads) photo(s) failed to upload."
                ))
            } else {
                session.showBanner(AppStrings.t(
                    "Kenangan \"\(updatedPin.title)\" berhasil diperbarui.",
                    en: "Memory \"\(updatedPin.title)\" updated."
                ))
            }
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal memperbarui kenangan.", en: "Failed to update memory."))
        }
    }

    func addKnownPlace(
        label: String,
        ownerScope: String,
        aliases: [String],
        lat: Double,
        lng: Double,
        iconName: String = "mappin.circle.fill",
        category: String = "lainnya"
    ) async {
        do {
            let added = try await SupabaseService.shared.addKnownPlace(
                ownerScope: ownerScope,
                label: label,
                aliases: aliases,
                lat: lat,
                lng: lng,
                iconName: iconName,
                category: category
            )
            knownPlaces.append(added)
            SmartLocationEngine.shared.syncLandmarkGeofences(knownPlaces)
            await recordFogCellVisit(lat: lat, lng: lng, together: ownerScope == "Berdua", areaName: label)
            Haptics.success()
            session.showBanner("\(label) \(AppStrings.t("tersimpan sebagai Landmark", en: "saved as Landmark"))")
        } catch {
            session.showBanner(AppStrings.t("Gagal menambah lokasi", en: "Failed to add place"))
        }
    }

    func deleteKnownPlace(_ place: KnownPlace) async {
        knownPlaces.removeAll { $0.id == place.id }
        SmartLocationEngine.shared.syncLandmarkGeofences(knownPlaces)
        try? await SupabaseService.shared.deleteKnownPlace(id: place.id)
        Haptics.tap()
    }

    func promoteMemoryPinToLandmark(_ pin: MemoryPin) async {
        if knownPlaces.contains(where: { $0.label.lowercased() == pin.title.lowercased() }) {
            session.showBanner(AppStrings.t("\(pin.title) sudah ada di Landmark", en: "\(pin.title) is already a Landmark"))
            return
        }
        await addKnownPlace(
            label: pin.title,
            ownerScope: "Berdua",
            aliases: [pin.title.lowercased()],
            lat: pin.lat,
            lng: pin.lng,
            iconName: pin.category.systemImage,
            category: pin.category.rawValue
        )
    }

    func addLocationWatchAlert(isDeparture: Bool, placeLabel: String, lat: Double, lng: Double) async {
        let pName = partnerDisplayNameProvider?() ?? session.activeProfile.partner.rawValue
        do {
            let created = try await SupabaseService.shared.createLocationWatchAlert(
                watcher: session.activeProfile,
                target: session.activeProfile.partner,
                isDeparture: isDeparture,
                placeLabel: placeLabel,
                lat: lat,
                lng: lng
            )
            locationWatchAlerts.insert(created, at: 0)
            Haptics.success()
            let msg = isDeparture
                ? AppStrings.t("Notif aktif: saat \(pName) berangkat", en: "Notify set: when \(pName) leaves")
                : AppStrings.t("Notif aktif: saat sampai \(placeLabel)", en: "Notify set: when arriving at \(placeLabel)")
            session.showBanner(msg)
        } catch {
            Haptics.error()
            session.showBanner(AppStrings.t("Gagal memasang notifikasi lokasi", en: "Failed to set location alert"))
        }
    }

    func removeLocationWatchAlert(_ alert: LocationWatchAlert) async {
        locationWatchAlerts.removeAll { $0.id == alert.id }
        try? await SupabaseService.shared.deleteLocationWatchAlert(id: alert.id)
        Haptics.tap()
        session.showBanner(AppStrings.t("Notifikasi lokasi dibatalkan", en: "Location alert removed"))
    }

    func recordFogCellVisit(lat: Double, lng: Double, together: Bool, areaName: String?) async {
        do {
            let cell = try await SupabaseService.shared.recordFogCellVisit(
                lat: lat,
                lng: lng,
                profile: session.activeProfile,
                together: together,
                areaName: areaName
            )
            if let idx = visitedFogCells.firstIndex(where: { $0.cellKey == cell.cellKey }) {
                visitedFogCells[idx] = cell
            } else {
                visitedFogCells.insert(cell, at: 0)
            }
        } catch {
            // Non-blocking background sync
        }
    }

    /// Auto-logs or updates today's Memory Pin with real Google Places venue details when a photo is sent while together.
    func autoLogTogetherPhotoMemory(jpegData: Data, caption: String) async {
        let coord: CLLocationCoordinate2D
        if let mid = SmartLocationEngine.shared.togetherMidpoint {
            coord = mid
        } else if let myLoc = SmartLocationEngine.shared.currentLocation {
            coord = myLoc.coordinate
        } else if let rec = liveLocations[session.activeProfile] {
            coord = CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)
        } else {
            return
        }

        let venue = try? await MimoService.shared.resolveVenueDetail(lat: coord.latitude, lng: coord.longitude)
        let fallbackArea = resolvedLocationLabel(for: session.activeProfile)
        let venueTitle = (venue?.title?.isEmpty == false ? venue!.title! : fallbackArea)
        let venueCategory = PinCategory(rawValue: venue?.category ?? "") ?? .rekreasi
        let venueAddress = venue?.address ?? fallbackArea
        let venueMapUrl = venue?.mapUrl ?? "https://maps.google.com/?q=\(coord.latitude),\(coord.longitude)"

        let timeFmt = DateFormatter()
        timeFmt.timeZone = TimeZone(identifier: "Asia/Jakarta")
        timeFmt.dateFormat = "HH:mm"
        let nowHM = timeFmt.string(from: Date())
        let today = session.todayJakarta

        let currentCLLoc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        let existingIdx = pins.firstIndex { pin in
            guard pin.date == today else { return false }
            let d = currentCLLoc.distance(from: CLLocation(latitude: pin.lat, longitude: pin.lng))
            return d <= 180.0 || pin.title.lowercased() == venueTitle.lowercased()
        }

        do {
            if let idx = existingIdx {
                var updated = pins[idx]
                let upload = try await SupabaseService.shared.uploadMemoryPinPhoto(
                    pinId: updated.id,
                    jpegData: jpegData,
                    index: updated.photos.count
                )
                updated.photos.append(upload.managedRef)
                if let u = upload.signedURL {
                    resolvedPinPhotoURLs[upload.managedRef] = u
                }
                updated.time = nowHM
                if !caption.isEmpty && !updated.description.contains(caption) {
                    updated.description = updated.description.isEmpty ? caption : "\(updated.description) · \(caption)"
                }
                try await SupabaseService.shared.saveMemoryPin(updated)
                pins[idx] = updated
                session.showBanner(AppStrings.t("♡ Foto ditambahkan ke Pin \(updated.title)", en: "♡ Added photo to \(updated.title) Pin"))
            } else {
                let pinId = "pin-auto-\(UUID().uuidString.lowercased().prefix(8))"
                let upload = try await SupabaseService.shared.uploadMemoryPinPhoto(
                    pinId: pinId,
                    jpegData: jpegData,
                    index: 0
                )
                if let u = upload.signedURL {
                    resolvedPinPhotoURLs[upload.managedRef] = u
                }
                let descText = caption.isEmpty
                    ? "Momen otomatis bersama di \(venueAddress)"
                    : "\(caption) · \(venueAddress)"
                let newPin = MemoryPin(
                    id: pinId,
                    title: venueTitle,
                    date: today,
                    time: nowHM,
                    description: descText,
                    photos: [upload.managedRef],
                    rating: 5,
                    tags: ["Auto", "Bersama", venueCategory.label],
                    category: venueCategory,
                    lat: coord.latitude,
                    lng: coord.longitude,
                    mapUrl: venueMapUrl,
                    status: "visited",
                    addedBy: session.activeProfile.rawValue,
                    isSensitive: false
                )
                try await SupabaseService.shared.saveMemoryPin(newPin)
                pins.insert(newPin, at: 0)
                session.showBanner(AppStrings.t("♡ Pin Kenangan dibuat: \(venueTitle)", en: "♡ Memory Pin created: \(venueTitle)"))
            }

            await recordFogCellVisit(lat: coord.latitude, lng: coord.longitude, together: true, areaName: venueTitle)
        } catch {
            // Non-blocking background sync
        }
    }
}
