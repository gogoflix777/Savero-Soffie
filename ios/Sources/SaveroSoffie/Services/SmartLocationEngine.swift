import CoreLocation
import Foundation
import MapKit
import Observation
import UIKit

// MARK: - Smart Find My Live + Zenly Love Aura Proximity (≤45–65m, 3m Dwell) + Fog Cell Tracker + Google Routes v2 & MapKit Multimodal Routing

enum OtwTravelMode: String, CaseIterable, Identifiable, Sendable {
    case twoWheeler = "TWO_WHEELER"
    case drive = "DRIVE"
    case walk = "WALK"
    case transit = "TRANSIT"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .twoWheeler: return AppStrings.t("Motor", en: "Moto")
        case .drive: return AppStrings.t("Mobil", en: "Car")
        case .walk: return AppStrings.t("Jalan", en: "Walk")
        case .transit: return AppStrings.t("Trans", en: "Transit")
        }
    }

    var systemImage: String {
        switch self {
        case .twoWheeler: return "scooter"
        case .drive: return "car.fill"
        case .walk: return "figure.walk"
        case .transit: return "bus.fill"
        }
    }

    var googleMapsDirFlag: String {
        switch self {
        case .twoWheeler: return "two-wheeler"
        case .drive: return "driving"
        case .walk: return "walking"
        case .transit: return "transit"
        }
    }

    var appleMapsDirFlag: String {
        switch self {
        case .twoWheeler, .drive: return "d"
        case .walk: return "w"
        case .transit: return "r"
        }
    }
}

enum RouteTrafficLevel: String, Sendable {
    case smooth
    case moderate
    case heavy

    var label: String {
        switch self {
        case .smooth: return AppStrings.t("Lancar", en: "Clear")
        case .moderate: return AppStrings.t("Padat", en: "Moderate")
        case .heavy: return AppStrings.t("Macet", en: "Heavy")
        }
    }
}

struct RouteStepSnapshot: Identifiable, Sendable {
    let id: String
    let instruction: String
    let maneuver: String
    let distanceMeters: Double
    let durationSeconds: Int

    var maneuverSymbol: String {
        let m = maneuver.uppercased()
        if m.contains("UTURN") { return "arrow.uturn.down" }
        if m.contains("ROUNDABOUT") { return "arrow.triangle.2.circlepath" }
        if m.contains("SLIGHT_LEFT") { return "arrow.up.left" }
        if m.contains("SLIGHT_RIGHT") { return "arrow.up.right" }
        if m.contains("SHARP_LEFT") || m.contains("TURN_LEFT") || m.contains("LEFT") { return "arrow.turn.up.left" }
        if m.contains("SHARP_RIGHT") || m.contains("TURN_RIGHT") || m.contains("RIGHT") { return "arrow.turn.up.right" }
        if m.contains("MERGE") { return "arrow.merge" }
        if m.contains("RAMP") || m.contains("FORK") { return "arrow.branch" }
        if m.contains("ARRIVE") || m.contains("DESTINATION") { return "mappin.and.ellipse" }
        return "arrow.up"
    }
}

struct RouteSnapshot: Identifiable, Sendable {
    let id: String
    let profile: CoupleProfile?
    let mode: OtwTravelMode
    let summary: String
    let distanceMeters: Double
    let etaMinutes: Int
    let trafficDelayMinutes: Int
    let trafficLevel: RouteTrafficLevel
    let destinationLabel: String
    let destinationCoordinate: CLLocationCoordinate2D
    let polylineCoordinates: [CLLocationCoordinate2D]
    let steps: [RouteStepSnapshot]
    let provider: String

    init(
        id: String = UUID().uuidString,
        profile: CoupleProfile?,
        mode: OtwTravelMode = .twoWheeler,
        summary: String = "",
        distanceMeters: Double,
        etaMinutes: Int,
        trafficDelayMinutes: Int = 0,
        trafficLevel: RouteTrafficLevel = .smooth,
        destinationLabel: String,
        destinationCoordinate: CLLocationCoordinate2D,
        polylineCoordinates: [CLLocationCoordinate2D],
        steps: [RouteStepSnapshot] = [],
        provider: String = "apple_mapkit"
    ) {
        self.id = id
        self.profile = profile
        self.mode = mode
        self.summary = summary
        self.distanceMeters = distanceMeters
        self.etaMinutes = etaMinutes
        self.trafficDelayMinutes = trafficDelayMinutes
        self.trafficLevel = trafficLevel
        self.destinationLabel = destinationLabel
        self.destinationCoordinate = destinationCoordinate
        self.polylineCoordinates = polylineCoordinates
        self.steps = steps
        self.provider = provider
    }
}

struct MultimodalRouteBundle: Sendable {
    let origin: CLLocationCoordinate2D
    let destination: CLLocationCoordinate2D
    let destinationLabel: String
    let destinationAddress: String
    let routesByMode: [OtwTravelMode: [RouteSnapshot]]
    let usedGoogleRoutes: Bool
    let googleWarning: String?
}

// MARK: - Google Routes Edge Function Wire Models

private struct GoogleRoutesRequestBody: Encodable, Sendable {
    struct LatLng: Encodable, Sendable {
        let lat: Double
        let lng: Double
    }
    let origin: LatLng
    let destination: LatLng
    let modes: [String]
    let language: String
    let computeAlternatives: Bool
}

private struct GoogleRoutesResponseBody: Decodable, Sendable {
    struct StepItem: Decodable, Sendable {
        let instruction: String?
        let maneuver: String?
        let distanceMeters: Double?
        let durationSeconds: Int?
    }
    struct RouteItem: Decodable, Sendable {
        let mode: String?
        let index: Int?
        let summary: String?
        let distanceMeters: Double?
        let durationSeconds: Int?
        let etaMinutes: Int?
        let trafficDelayMinutes: Int?
        let trafficLevel: String?
        let encodedPolyline: String?
        let steps: [StepItem]?
        let provider: String?
    }
    let ok: Bool?
    let provider: String?
    let routesByMode: [String: [RouteItem]]?
    let warnings: [String: String]?
    let error: String?
}

enum LocationTrackingTier: String, Sendable {
    case activeTracking
    case stationaryStandby
    case highFidelityOtwAura
}

@MainActor
@Observable
final class SmartLocationEngine: NSObject, CLLocationManagerDelegate {
    static let shared = SmartLocationEngine()

    private static let stationaryAnchorRegionId = "stationary-anchor"

    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var currentLocation: CLLocation?
    var currentAreaLabel: String = "Semarang"
    var isGhostMode: Bool = false
    var activeRoute: RouteSnapshot?
    var routesByProfile: [CoupleProfile: RouteSnapshot] = [:]
    var isTracking: Bool = false
    var isBackgroundMonitoringActive: Bool = false
    var trackingTier: LocationTrackingTier = .activeTracking
    private(set) var isMapTabActive: Bool = false

    var isAlwaysAuthorized: Bool {
        authorizationStatus == .authorizedAlways
    }

    // Active outgoing OTW destination (synced to live_locations + otw_trip_history so partner sees exact route taken!)
    var activeDestinationLabel: String?
    var activeDestinationCoord: CLLocationCoordinate2D?
    var activeDestinationEtaMinutes: Int?
    var activeTravelMode: OtwTravelMode = .twoWheeler
    var activeTripId: UUID?
    var activeOtwStartedAt: Date?
    var activeTripPoints: [OtwRoutePoint] = []
    var activeTripDistanceMeters: Double = 0

    var activeOtwElapsedMinutes: Int? {
        guard let started = activeOtwStartedAt, activeDestinationCoord != nil else { return nil }
        return max(1, Int(Date().timeIntervalSince(started) / 60.0))
    }

    // Zenly Love Aura Proximity State (45m base, up to 65m indoor accuracy tolerance, 3-minute continuous dwell!)
    var isTogetherNow: Bool = false
    var togetherSince: Date?
    var togetherDistanceMeters: Double?
    var togetherMidpoint: CLLocationCoordinate2D?
    var togetherDwellSeconds: Double = 0

    var togetherMinutes: Int {
        guard let since = togetherSince else { return 0 }
        return max(1, Int(Date().timeIntervalSince(since) / 60.0))
    }

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastUploadAt: Date = .distantPast
    private var lastTripSyncAt: Date = .distantPast
    private var lastGeocodeAt: Date = .distantPast
    private var lastRouteAtByProfile: [CoupleProfile: Date] = [:]
    private var lastCanceledOtwAt: Date = .distantPast
    private var lastFogCellKey: String?
    private var lastFogRecordedAt: Date = .distantPast
    private var outOfRangeGraceCount: Int = 0
    private var autoConfirmedDateYMD: String?
    private var hasRequestedAlwaysUpgrade: Bool = false
    private var monitoredGeofenceLabels: [String: String] = [:]
    private var monitoredWatchAlerts: [String: LocationWatchAlert] = [:]
    private var triggeredWatchIds: Set<UUID> = []
    private var lastAnchorLocation: CLLocation?
    private var stationarySince: Date?
    private var isStationaryLowPower: Bool = false

    private var activeProfileProvider: (() -> CoupleProfile?)?
    private var partnerLocationProvider: (() -> LiveLocationRecord?)?
    private var onLocationUploaded: ((LiveLocationRecord) -> Void)?
    private var onProximityAutoMeeting: ((CLLocationCoordinate2D) -> Void)?
    private var onEnteredFogCell: ((Double, Double, Bool, String?) -> Void)?
    private var onArrivedAtDestination: ((String) -> Void)?
    private var onArrivedAtLandmark: ((String) -> Void)?
    private var onLocationWatchTriggered: ((LocationWatchAlert) -> Void)?
    private var onLowBatteryWarning: ((Int, String) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 35
        manager.pausesLocationUpdatesAutomatically = true
        authorizationStatus = manager.authorizationStatus
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    /// Called by RootView when user enters or leaves the Map tab so live view wakes GPS without keeping it on 24/7.
    func setMapTabActive(_ active: Bool) {
        guard isMapTabActive != active else { return }
        isMapTabActive = active
        guard isTracking else { return }
        if active && trackingTier == .stationaryStandby {
            isStationaryLowPower = false
            stationarySince = nil
        }
        applyAdaptiveAccuracy()
    }

    func configure(
        profileProvider: @escaping () -> CoupleProfile?,
        partnerLocationProvider: @escaping () -> LiveLocationRecord?,
        onUploaded: @escaping (LiveLocationRecord) -> Void,
        onProximityAutoMeeting: @escaping (CLLocationCoordinate2D) -> Void,
        onEnteredFogCell: @escaping (Double, Double, Bool, String?) -> Void,
        onArrivedAtDestination: @escaping (String) -> Void,
        onArrivedAtLandmark: @escaping (String) -> Void,
        onLocationWatchTriggered: ((LocationWatchAlert) -> Void)? = nil,
        onLowBatteryWarning: ((Int, String) -> Void)? = nil
    ) {
        self.activeProfileProvider = profileProvider
        self.partnerLocationProvider = partnerLocationProvider
        self.onLocationUploaded = onUploaded
        self.onProximityAutoMeeting = onProximityAutoMeeting
        self.onEnteredFogCell = onEnteredFogCell
        self.onArrivedAtDestination = onArrivedAtDestination
        self.onArrivedAtLandmark = onArrivedAtLandmark
        self.onLocationWatchTriggered = onLocationWatchTriggered
        self.onLowBatteryWarning = onLowBatteryWarning
    }

    func requestPermissionAndStart() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
            return
        }
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            enableAlwaysOnBackgroundTracking()
            if status == .authorizedWhenInUse && !hasRequestedAlwaysUpgrade {
                hasRequestedAlwaysUpgrade = true
                manager.requestAlwaysAuthorization()
            }
        }
    }

    func requestAlwaysPermission() {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }

    private func enableAlwaysOnBackgroundTracking() {
        isTracking = true
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = false
        if CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
            isBackgroundMonitoringActive = true
        }
        manager.startMonitoringVisits()
        applyAdaptiveAccuracy()
    }

    private func installStationaryExitAnchor(at coord: CLLocationCoordinate2D) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self),
              CLLocationCoordinate2DIsValid(coord) else { return }
        removeStationaryExitAnchor()
        let region = CLCircularRegion(
            center: coord,
            radius: 120.0,
            identifier: Self.stationaryAnchorRegionId
        )
        region.notifyOnEntry = false
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
    }

    private func removeStationaryExitAnchor() {
        for region in manager.monitoredRegions where region.identifier == Self.stationaryAnchorRegionId {
            manager.stopMonitoring(for: region)
        }
    }

    private func applyAdaptiveAccuracy() {
        guard isTracking else { return }
        let speed = currentLocation?.speed ?? 0
        let isFastMoving = speed > 2.8
        let thermallyConstrained = ThermalGuard.shared.isConstrained

        let nextTier: LocationTrackingTier
        if activeDestinationCoord != nil || isTogetherNow {
            nextTier = .highFidelityOtwAura
        } else if isStationaryLowPower && !isMapTabActive && !isFastMoving {
            nextTier = .stationaryStandby
        } else {
            nextTier = .activeTracking
        }

        let previousTier = trackingTier
        trackingTier = nextTier

        switch nextTier {
        case .highFidelityOtwAura:
            isStationaryLowPower = false
            removeStationaryExitAnchor()
            manager.pausesLocationUpdatesAutomatically = false
            manager.desiredAccuracy = thermallyConstrained ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyNearestTenMeters
            manager.distanceFilter = thermallyConstrained ? 35 : 15
            manager.startUpdatingLocation()

        case .activeTracking:
            removeStationaryExitAnchor()
            manager.pausesLocationUpdatesAutomatically = true
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            if thermallyConstrained {
                manager.distanceFilter = 100
            } else if speed > 4.0 {
                manager.distanceFilter = 75
            } else {
                manager.distanceFilter = 35
            }
            manager.startUpdatingLocation()

        case .stationaryStandby:
            // Deep-sleep continuous GPS while stationary >= 5 min:
            // Hardware geofences (stationary-anchor 120m + kp-* landmarks + watch-* alerts) + SLC + CLVisit remain 100% active!
            manager.stopUpdatingLocation()
            if let anchor = currentLocation ?? lastAnchorLocation {
                installStationaryExitAnchor(at: anchor.coordinate)
                if previousTier != .stationaryStandby {
                    Task { await uploadLocation(anchor, force: true) }
                }
            }
        }
    }

    func syncLocationWatchAlerts(_ alerts: [LocationWatchAlert], for myProfile: CoupleProfile) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        guard manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse else { return }

        for region in manager.monitoredRegions where region.identifier.hasPrefix("watch-") {
            manager.stopMonitoring(for: region)
        }
        monitoredWatchAlerts.removeAll()

        let myWatches = alerts.filter { $0.isActive && $0.targetProfile == myProfile.rawValue && !triggeredWatchIds.contains($0.id) }
        for alert in myWatches.prefix(5) {
            let regionId = "watch-\(alert.id.uuidString)"
            let radius = max(100.0, min(500.0, Double(alert.radiusM)))
            let region = CLCircularRegion(
                center: CLLocationCoordinate2D(latitude: alert.lat, longitude: alert.lng),
                radius: radius,
                identifier: regionId
            )
            region.notifyOnEntry = !alert.isDeparture
            region.notifyOnExit = alert.isDeparture
            monitoredWatchAlerts[regionId] = alert
            manager.startMonitoring(for: region)
        }
    }

    func syncLandmarkGeofences(_ places: [KnownPlace]) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        guard manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse else { return }

        // Remove stale landmark regions first (keep max 14 of Apple's 20 slots: 14 kp-* + 5 watch-* + 1 stationary-anchor = 20)
        for region in manager.monitoredRegions where region.identifier.hasPrefix("kp-") {
            manager.stopMonitoring(for: region)
        }
        monitoredGeofenceLabels.removeAll()

        for place in places.prefix(14) {
            let regionId = "kp-\(place.id)"
            let radius = max(100.0, min(300.0, Double(place.radiusM)))
            let region = CLCircularRegion(
                center: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lng),
                radius: radius,
                identifier: regionId
            )
            region.notifyOnEntry = true
            region.notifyOnExit = false
            monitoredGeofenceLabels[regionId] = place.label
            manager.startMonitoring(for: region)
        }
    }

    func stop() {
        isTracking = false
        isBackgroundMonitoringActive = false
        removeStationaryExitAnchor()
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.stopMonitoringVisits()
    }

    func toggleGhostMode() {
        isGhostMode.toggle()
        if isGhostMode {
            resetProximityState()
        }
        if let loc = currentLocation {
            Task { await uploadLocation(loc, force: true) }
        }
    }

    func setActiveOtwDestination(label: String, coordinate: CLLocationCoordinate2D, etaMinutes: Int) {
        let isNewTrip = activeDestinationCoord == nil
            || activeDestinationLabel?.lowercased() != label.lowercased()
            || activeTripId == nil
        activeDestinationLabel = label
        activeDestinationCoord = coordinate
        activeDestinationEtaMinutes = etaMinutes
        applyAdaptiveAccuracy()

        if isNewTrip, let profile = activeProfileProvider?() {
            let originCoord = currentLocation?.coordinate ?? coordinate
            let originName = currentAreaLabel.isEmpty ? "Semarang" : currentAreaLabel
            let tripId = UUID()
            let now = Date()
            let firstPt = OtwRoutePoint(
                lat: originCoord.latitude,
                lng: originCoord.longitude,
                t: now.timeIntervalSince1970
            )
            activeTripId = tripId
            activeOtwStartedAt = now
            activeTripPoints = [firstPt]
            activeTripDistanceMeters = 0
            lastTripSyncAt = now
            let modeRaw = activeTravelMode.rawValue
            Task {
                try? await SupabaseService.shared.createOtwTrip(
                    id: tripId,
                    profile: profile,
                    originLabel: originName,
                    originLat: originCoord.latitude,
                    originLng: originCoord.longitude,
                    destinationLabel: label,
                    destinationLat: coordinate.latitude,
                    destinationLng: coordinate.longitude,
                    travelMode: modeRaw,
                    plannedEtaMinutes: etaMinutes,
                    initialPoints: [firstPt]
                )
            }
        }

        if let loc = currentLocation {
            Task { await uploadLocation(loc, force: true) }
        }
    }

    func clearActiveOtwDestination() {
        lastCanceledOtwAt = Date()
        let finishingTripId = activeTripId
        let startedAt = activeOtwStartedAt
        let pts = activeTripPoints
        let distM = activeTripDistanceMeters

        activeDestinationLabel = nil
        activeDestinationCoord = nil
        activeDestinationEtaMinutes = nil
        activeRoute = nil
        activeTripId = nil
        activeOtwStartedAt = nil
        activeTripPoints = []
        activeTripDistanceMeters = 0
        applyAdaptiveAccuracy()

        if let tripId = finishingTripId {
            let elapsedSec = startedAt.map { max(0, Int(Date().timeIntervalSince($0))) } ?? 0
            Task {
                if elapsedSec < 60 && distM < 150 {
                    // Clean up trivial accidental OTW start/cancel so history stays tidy
                    try? await SupabaseService.shared.deleteOtwTrip(id: tripId)
                } else {
                    try? await SupabaseService.shared.updateOtwTrip(
                        id: tripId,
                        status: "canceled",
                        endedAt: ISO8601Cache.nowString(),
                        durationSeconds: elapsedSec,
                        distanceMeters: Int(round(distM)),
                        routePoints: pts
                    )
                }
            }
        }

        if let profile = activeProfileProvider?() {
            routesByProfile.removeValue(forKey: profile)
            Task {
                try? await SupabaseService.shared.clearLiveDestination(for: profile)
            }
        }
        if let loc = currentLocation {
            Task { await uploadLocation(loc, force: true) }
        }
    }

    // MARK: - Zenly Love Aura Proximity Evaluator (≤45–65m Indoor-Safe + 3-Min Dwell + 2-Sample Drift Grace!)

    func evaluateProximity(myRecord: LiveLocationRecord?, partnerRecord: LiveLocationRecord?) {
        guard !isGhostMode,
              let partner = partnerRecord,
              !partner.ghostMode else {
            resetProximityState()
            return
        }

        let myCoord: CLLocationCoordinate2D
        let myAcc: Double
        let mySpeed: Double

        if let live = currentLocation,
           live.horizontalAccuracy >= 0,
           live.horizontalAccuracy <= 65,
           Date().timeIntervalSince(live.timestamp) <= 45 {
            myCoord = live.coordinate
            myAcc = live.horizontalAccuracy
            mySpeed = max(0, live.speed)
        } else if let rec = myRecord {
            myCoord = CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)
            myAcc = min(65, max(10, rec.horizontalAccuracy ?? 20))
            mySpeed = max(0, rec.speedMps)
        } else {
            return
        }

        let partnerAcc = min(65, max(10, partner.horizontalAccuracy ?? 20))
        if partnerAcc > 65 { return }

        let partnerCoord = CLLocationCoordinate2D(latitude: partner.lat, longitude: partner.lng)
        let dist = CLLocation(latitude: myCoord.latitude, longitude: myCoord.longitude)
            .distance(from: CLLocation(latitude: partnerCoord.latitude, longitude: partnerCoord.longitude))

        // Indoor-safe threshold: base 45m, expands smoothly up to 65m when indoor Wi-Fi accuracy circles overlap
        let safeThreshold = max(45.0, min(65.0, (myAcc + partnerAcc) * 0.65 + 20.0))
        let calmSpeed = mySpeed < 2.0 && partner.speedMps < 2.0

        if dist <= safeThreshold && calmSpeed {
            outOfRangeGraceCount = 0
            togetherDistanceMeters = dist
            togetherMidpoint = CLLocationCoordinate2D(
                latitude: (myCoord.latitude + partnerCoord.latitude) * 0.5,
                longitude: (myCoord.longitude + partnerCoord.longitude) * 0.5
            )
            if !isTogetherNow {
                isTogetherNow = true
                // Honor partner's earlier together_since timestamp if already synced
                if let iso = partner.togetherSince, let parsed = ChatMessageRecord.parseISO(iso), Date().timeIntervalSince(parsed) < 12 * 3600 {
                    togetherSince = parsed
                } else {
                    togetherSince = Date()
                }
            }
            if let since = togetherSince {
                togetherDwellSeconds = max(0, Date().timeIntervalSince(since))
                // 3-minute continuous dwell (180s) -> Auto-Confirm Meeting (once per Jakarta day!)
                let today = JakartaDate.todayString()
                if togetherDwellSeconds >= 180.0 && autoConfirmedDateYMD != today {
                    autoConfirmedDateYMD = today
                    if let mid = togetherMidpoint {
                        onProximityAutoMeeting?(mid)
                    }
                }
            }
        } else if isTogetherNow {
            // Grace buffer of 2 consecutive outlier GPS fixes so indoor bounce never breaks a real hangout
            outOfRangeGraceCount += 1
            if outOfRangeGraceCount >= 3 || dist > 160 {
                resetProximityState()
            }
        }
    }

    private func resetProximityState() {
        isTogetherNow = false
        togetherSince = nil
        togetherDistanceMeters = nil
        togetherMidpoint = nil
        togetherDwellSeconds = 0
        outOfRangeGraceCount = 0
    }

    func setActiveOtwRoute(_ route: RouteSnapshot) {
        let profile = activeProfileProvider?() ?? .savero
        activeTravelMode = route.mode
        activeRoute = route
        routesByProfile[profile] = route
        lastRouteAtByProfile[profile] = Date()
        setActiveOtwDestination(
            label: route.destinationLabel,
            coordinate: route.destinationCoordinate,
            etaMinutes: route.etaMinutes
        )
    }

    // MARK: - Google Routes API v2 (Motor / Mobil / Jalan + Live Traffic + Alternates) + MapKit Fallback

    func fetchMultimodalRoutes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        destinationLabel: String,
        fallbackAddress: String? = nil
    ) async -> MultimodalRouteBundle {
        let profile = activeProfileProvider?()
        async let addressTask = resolveStreetAddress(for: destination, fallback: fallbackAddress ?? destinationLabel)
        async let googleTask = requestGoogleRoutesEdge(
            origin: origin,
            destination: destination,
            modes: [.twoWheeler, .drive, .walk],
            computeAlternatives: true,
            destinationLabel: destinationLabel,
            profile: profile
        )

        let (resolvedAddress, googleResult) = await (addressTask, googleTask)
        var byMode: [OtwTravelMode: [RouteSnapshot]] = googleResult.routesByMode
        let usedGoogle = byMode.values.contains { !$0.isEmpty }

        // Automatically fill any missing travel mode via Apple MapKit MKDirections (0% failure!)
        let needDrive = (byMode[.drive] ?? []).isEmpty
        let needMotor = (byMode[.twoWheeler] ?? []).isEmpty
        let needWalk = (byMode[.walk] ?? []).isEmpty

        if needDrive || needMotor {
            let carRoutes = await computeAppleMapKitRoutes(
                from: origin,
                to: destination,
                transportType: .automobile,
                mode: .drive,
                destinationLabel: destinationLabel,
                profile: profile
            )
            if needDrive && !carRoutes.isEmpty {
                byMode[.drive] = carRoutes
            }
            if needMotor && !carRoutes.isEmpty {
                // Derive urban Indonesian motorcycle ETA (~0.80x car traffic time) from road geometry if Google TWO_WHEELER unavailable
                byMode[.twoWheeler] = carRoutes.map { r in
                    RouteSnapshot(
                        id: "moto-\(r.id)",
                        profile: r.profile,
                        mode: .twoWheeler,
                        summary: r.summary,
                        distanceMeters: r.distanceMeters,
                        etaMinutes: max(1, Int(round(Double(r.etaMinutes) * 0.80))),
                        trafficDelayMinutes: max(0, r.trafficDelayMinutes - 2),
                        trafficLevel: r.trafficLevel,
                        destinationLabel: r.destinationLabel,
                        destinationCoordinate: r.destinationCoordinate,
                        polylineCoordinates: r.polylineCoordinates,
                        steps: r.steps,
                        provider: r.provider
                    )
                }
            }
        }

        if needWalk {
            let walkRoutes = await computeAppleMapKitRoutes(
                from: origin,
                to: destination,
                transportType: .walking,
                mode: .walk,
                destinationLabel: destinationLabel,
                profile: profile
            )
            if !walkRoutes.isEmpty {
                byMode[.walk] = walkRoutes
            }
        }

        return MultimodalRouteBundle(
            origin: origin,
            destination: destination,
            destinationLabel: destinationLabel,
            destinationAddress: resolvedAddress,
            routesByMode: byMode,
            usedGoogleRoutes: usedGoogle,
            googleWarning: googleResult.warning
        )
    }

    private func resolveStreetAddress(for coord: CLLocationCoordinate2D, fallback: String) async -> String {
        let loc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        if let pm = try? await CLGeocoder().reverseGeocodeLocation(loc).first {
            let parts = [pm.thoroughfare, pm.subThoroughfare, pm.subLocality, pm.locality]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !parts.isEmpty {
                return parts.prefix(3).joined(separator: ", ")
            }
        }
        return fallback
    }

    private func requestGoogleRoutesEdge(
        origin: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        modes: [OtwTravelMode],
        computeAlternatives: Bool,
        destinationLabel: String,
        profile: CoupleProfile?
    ) async -> (routesByMode: [OtwTravelMode: [RouteSnapshot]], warning: String?) {
        let payload = GoogleRoutesRequestBody(
            origin: .init(lat: origin.latitude, lng: origin.longitude),
            destination: .init(lat: destination.latitude, lng: destination.longitude),
            modes: modes.map(\.rawValue),
            language: AppStrings.isIndonesian ? "id" : "en",
            computeAlternatives: computeAlternatives
        )

        do {
            let (data, http) = try await EdgeFunctionClient.shared.postRaw(
                slug: "google-routes",
                body: payload,
                timeout: 11
            )
            guard (200..<300).contains(http.statusCode) else {
                return ([:], "HTTP \(http.statusCode)")
            }
            let decoded = try JSONDecoder().decode(GoogleRoutesResponseBody.self, from: data)
            var out: [OtwTravelMode: [RouteSnapshot]] = [:]

            for mode in modes {
                let items = decoded.routesByMode?[mode.rawValue] ?? []
                let mapped: [RouteSnapshot] = items.enumerated().compactMap { idx, item in
                    guard let encoded = item.encodedPolyline, !encoded.isEmpty else { return nil }
                    let coords = Self.decodeGooglePolyline(encoded)
                    guard coords.count >= 2 else { return nil }

                    let steps: [RouteStepSnapshot] = (item.steps ?? []).enumerated().compactMap { sIdx, st in
                        let text = (st.instruction ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return nil }
                        return RouteStepSnapshot(
                            id: "\(mode.rawValue)-\(idx)-\(sIdx)",
                            instruction: text,
                            maneuver: st.maneuver ?? "STRAIGHT",
                            distanceMeters: st.distanceMeters ?? 0,
                            durationSeconds: st.durationSeconds ?? 0
                        )
                    }

                    let dist = item.distanceMeters ?? 0
                    let eta = max(1, item.etaMinutes ?? Int(round(Double(item.durationSeconds ?? 60) / 60.0)))
                    let level = RouteTrafficLevel(rawValue: item.trafficLevel ?? "smooth") ?? .smooth

                    return RouteSnapshot(
                        id: "g-\(mode.rawValue)-\(idx)-\(Int(dist))",
                        profile: profile,
                        mode: mode,
                        summary: item.summary ?? (idx == 0 ? AppStrings.t("Rute Tercepat", en: "Fastest Route") : AppStrings.t("Alternatif \(idx)", en: "Alternative \(idx)")),
                        distanceMeters: dist,
                        etaMinutes: eta,
                        trafficDelayMinutes: max(0, item.trafficDelayMinutes ?? 0),
                        trafficLevel: level,
                        destinationLabel: destinationLabel,
                        destinationCoordinate: destination,
                        polylineCoordinates: coords,
                        steps: steps,
                        provider: item.provider ?? "google_routes_v2"
                    )
                }
                if !mapped.isEmpty {
                    out[mode] = mapped
                }
            }

            let firstWarn = decoded.warnings?.values.first
            return (out, firstWarn)
        } catch {
            return ([:], error.localizedDescription)
        }
    }

    private func computeAppleMapKitRoutes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        transportType: MKDirectionsTransportType,
        mode: OtwTravelMode,
        destinationLabel: String,
        profile: CoupleProfile?
    ) async -> [RouteSnapshot] {
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        req.transportType = transportType
        req.requestsAlternateRoutes = true

        do {
            let response = try await MKDirections(request: req).calculate()
            let mapped: [RouteSnapshot] = response.routes.prefix(3).enumerated().map { idx, route in
                let count = route.polyline.pointCount
                var coords = Array(repeating: CLLocationCoordinate2D(), count: count)
                route.polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))

                let steps: [RouteStepSnapshot] = route.steps.enumerated().compactMap { sIdx, st in
                    let text = st.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return nil }
                    return RouteStepSnapshot(
                        id: "mk-\(mode.rawValue)-\(idx)-\(sIdx)",
                        instruction: text,
                        maneuver: Self.inferManeuver(from: text),
                        distanceMeters: st.distance,
                        durationSeconds: max(5, Int(round(st.distance / (mode == .walk ? 1.3 : 8.5))))
                    )
                }

                let name = route.name.trimmingCharacters(in: .whitespacesAndNewlines)
                return RouteSnapshot(
                    id: "mk-\(mode.rawValue)-\(idx)-\(Int(route.distance))",
                    profile: profile,
                    mode: mode,
                    summary: name.isEmpty ? (idx == 0 ? AppStrings.t("Rute Utama", en: "Main Route") : AppStrings.t("Alternatif \(idx)", en: "Alternative \(idx)")) : name,
                    distanceMeters: route.distance,
                    etaMinutes: max(1, Int(round(route.expectedTravelTime / 60.0))),
                    trafficDelayMinutes: 0,
                    trafficLevel: .smooth,
                    destinationLabel: destinationLabel,
                    destinationCoordinate: destination,
                    polylineCoordinates: coords,
                    steps: steps,
                    provider: "apple_mapkit"
                )
            }
            if !mapped.isEmpty { return mapped }
        } catch {
            // Fallback straight-line estimate below
        }

        let d = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
            .distance(from: CLLocation(latitude: destination.latitude, longitude: destination.longitude))
        let kmh: Double = mode == .walk ? 4.8 : (mode == .twoWheeler ? 30.0 : 25.0)
        return [
            RouteSnapshot(
                id: "fallback-\(mode.rawValue)",
                profile: profile,
                mode: mode,
                summary: AppStrings.t("Estimasi Rute", en: "Estimated Route"),
                distanceMeters: d,
                etaMinutes: max(1, Int(round((d / 1000.0) / kmh * 60.0))),
                destinationLabel: destinationLabel,
                destinationCoordinate: destination,
                polylineCoordinates: [origin, destination],
                provider: "apple_mapkit"
            )
        ]
    }

    @discardableResult
    func computeRoadRoute(
        for profile: CoupleProfile? = nil,
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        destinationLabel: String,
        mode: OtwTravelMode? = nil,
        force: Bool = false
    ) async -> RouteSnapshot? {
        let keyProfile = profile ?? activeProfileProvider?() ?? .savero
        let chosenMode = mode ?? (keyProfile == activeProfileProvider?() ? activeTravelMode : .twoWheeler)
        if !force,
           let lastAt = lastRouteAtByProfile[keyProfile],
           Date().timeIntervalSince(lastAt) < 18,
           let existing = routesByProfile[keyProfile],
           existing.destinationLabel == destinationLabel {
            return existing
        }
        lastRouteAtByProfile[keyProfile] = Date()

        // Try fast single-mode Google Routes API first (real Motor/Mobil traffic!)
        let googleRes = await requestGoogleRoutesEdge(
            origin: origin,
            destination: destination,
            modes: [chosenMode],
            computeAlternatives: false,
            destinationLabel: destinationLabel,
            profile: profile
        )
        let snap: RouteSnapshot
        if let firstGoogle = googleRes.routesByMode[chosenMode]?.first {
            snap = firstGoogle
        } else {
            let mkType: MKDirectionsTransportType = chosenMode == .walk ? .walking : .automobile
            let mkList = await computeAppleMapKitRoutes(
                from: origin,
                to: destination,
                transportType: mkType,
                mode: chosenMode,
                destinationLabel: destinationLabel,
                profile: profile
            )
            guard let firstMk = mkList.first else { return nil }
            snap = firstMk
        }

        routesByProfile[keyProfile] = snap
        if profile == nil || profile == activeProfileProvider?() {
            activeRoute = snap
        }
        return snap
    }

    /// Standard Google Encoded Polyline Decoder (Precision 1e-5, zero dependencies)
    static func decodeGooglePolyline(_ encoded: String) -> [CLLocationCoordinate2D] {
        let bytes = Array(encoded.utf8)
        let len = bytes.count
        var index = 0
        var lat = 0
        var lng = 0
        var coords: [CLLocationCoordinate2D] = []
        coords.reserveCapacity(max(8, len / 4))

        while index < len {
            var b = 0
            var shift = 0
            var result = 0
            repeat {
                guard index < len else { return coords }
                b = Int(bytes[index]) - 63
                index += 1
                result |= (b & 0x1f) << shift
                shift += 5
            } while b >= 0x20
            let dLat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lat += dLat

            shift = 0
            result = 0
            repeat {
                guard index < len else { return coords }
                b = Int(bytes[index]) - 63
                index += 1
                result |= (b & 0x1f) << shift
                shift += 5
            } while b >= 0x20
            let dLng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lng += dLng

            let coord = CLLocationCoordinate2D(latitude: Double(lat) / 1e5, longitude: Double(lng) / 1e5)
            if CLLocationCoordinate2DIsValid(coord) {
                coords.append(coord)
            }
        }
        return coords
    }

    private static func inferManeuver(from instruction: String) -> String {
        let lower = instruction.lowercased()
        if lower.contains("putar balik") || lower.contains("u-turn") { return "UTURN_LEFT" }
        if lower.contains("bundaran") || lower.contains("roundabout") { return "ROUNDABOUT" }
        if lower.contains("kiri") || lower.contains("left") { return "TURN_LEFT" }
        if lower.contains("kanan") || lower.contains("right") { return "TURN_RIGHT" }
        if lower.contains("tiba") || lower.contains("arrive") || lower.contains("destination") { return "ARRIVE" }
        return "STRAIGHT"
    }

    /// Syncs real road polyline for any profile whose `live_locations` has an active OTW destination!
    func syncRoutesFromLiveLocations(_ locations: [CoupleProfile: LiveLocationRecord]) async {
        let myProfile = activeProfileProvider?()
        for profile in CoupleProfile.allCases {
            guard let rec = locations[profile], !rec.ghostMode else {
                routesByProfile.removeValue(forKey: profile)
                if profile == myProfile { activeRoute = nil }
                continue
            }
            if profile == myProfile && Date().timeIntervalSince(lastCanceledOtwAt) < 12 {
                routesByProfile.removeValue(forKey: profile)
                activeRoute = nil
                continue
            }
            if rec.hasActiveDestination,
               let dLat = rec.destinationLat,
               let dLng = rec.destinationLng,
               let dLabel = rec.destinationLabel {
                let origin = CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)
                let dest = CLLocationCoordinate2D(latitude: dLat, longitude: dLng)
                if profile == myProfile && activeDestinationCoord == nil {
                    activeDestinationLabel = dLabel
                    activeDestinationCoord = dest
                    activeDestinationEtaMinutes = rec.etaMinutes
                }
                _ = await computeRoadRoute(
                    for: profile,
                    from: origin,
                    to: dest,
                    destinationLabel: dLabel,
                    force: false
                )
            } else if profile != myProfile || activeDestinationCoord == nil {
                routesByProfile.removeValue(forKey: profile)
                if profile == myProfile { activeRoute = nil }
            }
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.enableAlwaysOnBackgroundTracking()
                if status == .authorizedWhenInUse && !self.hasRequestedAlwaysUpgrade {
                    self.hasRequestedAlwaysUpgrade = true
                    self.manager.requestAlwaysAuthorization()
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let coord = visit.coordinate
        let acc = visit.horizontalAccuracy
        let didDepart = visit.departureDate != Date.distantFuture
        Task { @MainActor in
            guard !self.isGhostMode, CLLocationCoordinate2DIsValid(coord), acc <= 100 else { return }
            let loc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
            self.currentLocation = loc
            if didDepart && self.trackingTier == .stationaryStandby {
                self.isStationaryLowPower = false
                self.stationarySince = nil
                self.applyAdaptiveAccuracy()
            }
            await self.reverseGeocodeIfNeeded(loc)
            self.evaluateProximity(myRecord: nil, partnerRecord: self.partnerLocationProvider?())
            self.recordFogCellIfNeeded(loc)
            await self.uploadLocation(loc, force: true)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let regionId = region.identifier
        Task { @MainActor in
            guard !self.isGhostMode else { return }
            if let alert = self.monitoredWatchAlerts[regionId], !alert.isDeparture {
                self.fireWatchAlertIfNeeded(alert, regionId: regionId)
                return
            }
            if let label = self.monitoredGeofenceLabels[regionId] {
                if let loc = self.currentLocation {
                    await self.uploadLocation(loc, force: true)
                }
                self.onArrivedAtLandmark?(label)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let regionId = region.identifier
        Task { @MainActor in
            if regionId == Self.stationaryAnchorRegionId {
                self.isStationaryLowPower = false
                self.stationarySince = nil
                self.lastAnchorLocation = nil
                self.applyAdaptiveAccuracy()
                return
            }
            guard !self.isGhostMode else { return }
            if let alert = self.monitoredWatchAlerts[regionId], alert.isDeparture {
                self.fireWatchAlertIfNeeded(alert, regionId: regionId)
            }
        }
    }

    private func fireWatchAlertIfNeeded(_ alert: LocationWatchAlert, regionId: String) {
        guard !triggeredWatchIds.contains(alert.id) else { return }
        triggeredWatchIds.insert(alert.id)
        monitoredWatchAlerts.removeValue(forKey: regionId)
        for reg in manager.monitoredRegions where reg.identifier == regionId {
            manager.stopMonitoring(for: reg)
        }
        if let loc = currentLocation {
            Task { await uploadLocation(loc, force: true) }
        }
        onLocationWatchTriggered?(alert)
    }

    private func evaluateWatchAlertsByGPS(at loc: CLLocation) {
        guard !isGhostMode, !monitoredWatchAlerts.isEmpty else { return }
        for (regionId, alert) in monitoredWatchAlerts {
            let center = CLLocation(latitude: alert.lat, longitude: alert.lng)
            let dist = loc.distance(from: center)
            let rad = Double(max(100, alert.radiusM))
            if alert.isDeparture && dist > rad + 45 {
                fireWatchAlertIfNeeded(alert, regionId: regionId)
            } else if !alert.isDeparture && dist <= rad {
                fireWatchAlertIfNeeded(alert, regionId: regionId)
            }
        }
    }

    private func updateStationaryAdaptiveState(with loc: CLLocation) {
        if loc.speed > 2.8 || activeDestinationCoord != nil || isTogetherNow {
            lastAnchorLocation = loc
            stationarySince = nil
            if isStationaryLowPower {
                isStationaryLowPower = false
                applyAdaptiveAccuracy()
            } else {
                applyAdaptiveAccuracy()
            }
            return
        }

        if let anchor = lastAnchorLocation {
            if loc.distance(from: anchor) > 28 {
                lastAnchorLocation = loc
                stationarySince = Date()
                if isStationaryLowPower {
                    isStationaryLowPower = false
                    applyAdaptiveAccuracy()
                }
            } else if let since = stationarySince, Date().timeIntervalSince(since) > 300 {
                if !isStationaryLowPower {
                    isStationaryLowPower = true
                    applyAdaptiveAccuracy()
                }
            }
        } else {
            lastAnchorLocation = loc
            stationarySince = Date()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            // Reject invalid or wildly inaccurate readings (> 80m) or stale cached samples (> 30s)
            guard latest.horizontalAccuracy >= 0,
                  latest.horizontalAccuracy <= 80,
                  Date().timeIntervalSince(latest.timestamp) <= 30 else { return }

            self.currentLocation = latest
            self.updateStationaryAdaptiveState(with: latest)
            self.recordActiveOtwBreadcrumb(at: latest)
            await self.reverseGeocodeIfNeeded(latest)
            self.checkAutoArrival(at: latest)
            self.evaluateWatchAlertsByGPS(at: latest)
            self.evaluateProximity(myRecord: nil, partnerRecord: self.partnerLocationProvider?())
            self.recordFogCellIfNeeded(latest)
            await self.uploadLocation(latest, force: false)
        }
    }

    private func recordActiveOtwBreadcrumb(at loc: CLLocation) {
        guard let tripId = activeTripId,
              activeDestinationCoord != nil,
              loc.horizontalAccuracy >= 0,
              loc.horizontalAccuracy <= 55 else { return }

        let now = Date()
        if let prev = activeTripPoints.last {
            let d = loc.distance(from: CLLocation(latitude: prev.lat, longitude: prev.lng))
            guard d >= 25.0 else { return }
            activeTripDistanceMeters += d
        }

        let pt = OtwRoutePoint(
            lat: loc.coordinate.latitude,
            lng: loc.coordinate.longitude,
            t: now.timeIntervalSince1970
        )
        activeTripPoints.append(pt)
        if activeTripPoints.count > 260 {
            // Preserve start + recent high-detail points by thinning middle every other sample
            let head = activeTripPoints.prefix(1)
            let mid = activeTripPoints.dropFirst().dropLast(80).enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil }
            let tail = activeTripPoints.suffix(80)
            activeTripPoints = Array(head) + mid + Array(tail)
        }

        guard now.timeIntervalSince(lastTripSyncAt) >= 18 else { return }
        lastTripSyncAt = now
        let elapsedSec = activeOtwStartedAt.map { max(0, Int(now.timeIntervalSince($0))) } ?? 0
        let snapshotPts = activeTripPoints
        let distInt = Int(round(activeTripDistanceMeters))
        Task {
            try? await SupabaseService.shared.updateOtwTrip(
                id: tripId,
                status: "active",
                endedAt: nil,
                durationSeconds: elapsedSec,
                distanceMeters: distInt,
                routePoints: snapshotPts
            )
        }
    }

    private func checkAutoArrival(at loc: CLLocation) {
        guard let destCoord = activeDestinationCoord,
              let destLabel = activeDestinationLabel else { return }
        let dist = loc.distance(from: CLLocation(latitude: destCoord.latitude, longitude: destCoord.longitude))
        if dist <= 65.0 {
            let arrivedLabel = destLabel
            let finishedTripId = activeTripId
            let startedAt = activeOtwStartedAt
            var finalPts = activeTripPoints
            let endPt = OtwRoutePoint(
                lat: loc.coordinate.latitude,
                lng: loc.coordinate.longitude,
                t: Date().timeIntervalSince1970
            )
            if let last = finalPts.last {
                let tailDist = loc.distance(from: CLLocation(latitude: last.lat, longitude: last.lng))
                if tailDist >= 5 {
                    activeTripDistanceMeters += tailDist
                    finalPts.append(endPt)
                }
            } else {
                finalPts = [endPt]
            }
            let elapsedSec = startedAt.map { max(1, Int(Date().timeIntervalSince($0))) } ?? 0
            let finalDistM = Int(round(activeTripDistanceMeters))
            let durationMins = max(1, Int(round(Double(elapsedSec) / 60.0)))

            activeDestinationLabel = nil
            activeDestinationCoord = nil
            activeDestinationEtaMinutes = nil
            activeTripId = nil
            activeOtwStartedAt = nil
            activeTripPoints = []
            activeTripDistanceMeters = 0
            if let profile = activeProfileProvider?() {
                routesByProfile.removeValue(forKey: profile)
            }
            activeRoute = nil

            if let tripId = finishedTripId {
                Task {
                    try? await SupabaseService.shared.updateOtwTrip(
                        id: tripId,
                        status: "arrived",
                        endedAt: ISO8601Cache.nowString(),
                        durationSeconds: elapsedSec,
                        distanceMeters: finalDistM,
                        routePoints: finalPts
                    )
                }
            }

            Task { await uploadLocation(loc, force: true) }
            onArrivedAtDestination?("\(arrivedLabel) (\(durationMins) mnt)")
        }
    }

    private func recordFogCellIfNeeded(_ loc: CLLocation) {
        guard !isGhostMode, loc.horizontalAccuracy <= 65 else { return }
        let step = 0.0012
        let key = "\(Int(floor(loc.coordinate.latitude / step))):\(Int(floor(loc.coordinate.longitude / step)))"
        let now = Date()
        if key == lastFogCellKey && now.timeIntervalSince(lastFogRecordedAt) < 15 * 60 {
            return
        }
        lastFogCellKey = key
        lastFogRecordedAt = now
        onEnteredFogCell?(loc.coordinate.latitude, loc.coordinate.longitude, isTogetherNow, currentAreaLabel)
    }

    private func reverseGeocodeIfNeeded(_ loc: CLLocation) async {
        guard Date().timeIntervalSince(lastGeocodeAt) > 45 else { return }
        lastGeocodeAt = Date()
        if let place = try? await geocoder.reverseGeocodeLocation(loc).first {
            let sub = place.subLocality ?? place.thoroughfare ?? place.locality ?? "Semarang"
            currentAreaLabel = sub
        }
    }

    private func uploadLocation(_ loc: CLLocation, force: Bool) async {
        guard let profile = activeProfileProvider?() else { return }
        let minInterval: TimeInterval = {
            if activeDestinationCoord != nil || loc.speed > 2.8 { return 8 }
            if isStationaryLowPower { return 60 }
            return 14
        }()
        guard force || Date().timeIntervalSince(lastUploadAt) > minInterval else { return }
        lastUploadAt = Date()

        let rawBat = UIDevice.current.batteryLevel
        let batteryPct = rawBat >= 0 ? Int(round(rawBat * 100)) : 100
        let charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full

        // Apple Find My Smart Critical Low-Battery Last-Known Location Alert (<= 15%, max 1x / 2h)
        let lowBatKey = "ss_last_low_bat_alert_ts"
        if charging || batteryPct >= 25 {
            UserDefaults.standard.removeObject(forKey: lowBatKey)
        } else if batteryPct > 0 && batteryPct <= 15 && !isGhostMode {
            let lastTs = UserDefaults.standard.double(forKey: lowBatKey)
            let nowTs = Date().timeIntervalSince1970
            if nowTs - lastTs > 7200 {
                UserDefaults.standard.set(nowTs, forKey: lowBatKey)
                onLowBatteryWarning?(batteryPct, currentAreaLabel)
            }
        }

        let record = LiveLocationRecord(
            profile: profile.rawValue,
            lat: loc.coordinate.latitude,
            lng: loc.coordinate.longitude,
            course: loc.course,
            speedMps: max(0, loc.speed),
            batteryPct: max(0, min(100, batteryPct)),
            isCharging: charging,
            isMovingVehicle: loc.speed > 3.5,
            ghostMode: isGhostMode,
            areaLabel: currentAreaLabel,
            destinationLabel: activeDestinationLabel,
            destinationLat: activeDestinationCoord?.latitude,
            destinationLng: activeDestinationCoord?.longitude,
            etaMinutes: activeDestinationEtaMinutes ?? activeRoute?.etaMinutes,
            horizontalAccuracy: loc.horizontalAccuracy,
            togetherSince: togetherSince.map { ISO8601Cache.string(from: $0) },
            updatedAt: ISO8601Cache.nowString()
        )
        try? await SupabaseService.shared.upsertLiveLocation(record)
        onLocationUploaded?(record)
    }

    static func bearingDegrees(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    static func formatDistanceKm(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(round(meters))) m"
        }
        return String(format: "%.1f km", meters / 1000.0).replacingOccurrences(of: ".", with: AppStrings.isIndonesian ? "," : ".")
    }

    static func formatDurationMinutes(_ minutes: Int) -> String {
        let m = max(1, minutes)
        if m < 60 {
            return "\(m) \(AppStrings.t("mnt", en: "min"))"
        }
        let h = m / 60
        let rem = m % 60
        if rem == 0 {
            return "\(h) \(AppStrings.t("jam", en: "hr"))"
        }
        return "\(h)\(AppStrings.t("j", en: "h")) \(rem)\(AppStrings.t("m", en: "m"))"
    }
}
