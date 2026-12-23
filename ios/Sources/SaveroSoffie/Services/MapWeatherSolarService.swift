import CoreLocation
import Foundation
import Observation

// MARK: - Map 2.0 Real-Time Solar Phase & Weather Engine (Open-Meteo — 100% Free, Zero API Key, Zero Card)

enum SolarPhase: String, CaseIterable, Identifiable, Sendable {
    case dawn
    case day
    case dusk
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dawn: return AppStrings.t("Fajar", en: "Dawn")
        case .day: return AppStrings.t("Siang", en: "Day")
        case .dusk: return AppStrings.t("Sore", en: "Golden Hour")
        case .night: return AppStrings.t("Malam", en: "Night")
        }
    }

    var systemImage: String {
        switch self {
        case .dawn: return "sunrise.fill"
        case .day: return "sun.max.fill"
        case .dusk: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }

    var prefersDarkMap: Bool {
        self == .night
    }

    var areBuildingLightsOn: Bool {
        self == .night || self == .dusk
    }

    /// Computes exact solar phase from today's Open-Meteo sunrise & sunset (with Asia/Jakarta clock fallback).
    static func resolve(now: Date = Date(), sunrise: Date?, sunset: Date?) -> SolarPhase {
        if let sunrise, let sunset, sunset > sunrise {
            let dawnStart = sunrise.addingTimeInterval(-35 * 60)
            let dawnEnd = sunrise.addingTimeInterval(45 * 60)
            let duskStart = sunset.addingTimeInterval(-50 * 60)
            let duskEnd = sunset.addingTimeInterval(35 * 60)

            if now >= dawnStart && now < dawnEnd { return .dawn }
            if now >= dawnEnd && now < duskStart { return .day }
            if now >= duskStart && now < duskEnd { return .dusk }
            return .night
        }

        // Deterministic Jakarta/Semarang solar clock fallback before first Open-Meteo response
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let mins = (comps.hour ?? 12) * 60 + (comps.minute ?? 0)
        if mins >= 315 && mins < 385 { return .dawn }      // 05:15 – 06:25
        if mins >= 385 && mins < 1025 { return .day }      // 06:25 – 17:05
        if mins >= 1025 && mins < 1100 { return .dusk }    // 17:05 – 18:20
        return .night
    }
}

enum SolarPreviewMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case dawn
    case day
    case dusk
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return AppStrings.t("Otomatis", en: "Auto")
        case .dawn: return AppStrings.t("Fajar", en: "Dawn")
        case .day: return AppStrings.t("Siang", en: "Day")
        case .dusk: return AppStrings.t("Sore", en: "Dusk")
        case .night: return AppStrings.t("Malam", en: "Night")
        }
    }

    var systemImage: String {
        switch self {
        case .auto: return "clock.badge.checkmark"
        case .dawn: return "sunrise.fill"
        case .day: return "sun.max.fill"
        case .dusk: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }

    func resolvedPhase(realPhase: SolarPhase) -> SolarPhase {
        switch self {
        case .auto: return realPhase
        case .dawn: return .dawn
        case .day: return .day
        case .dusk: return .dusk
        case .night: return .night
        }
    }
}

enum MapWeatherKind: String, Sendable {
    case clear
    case partlyCloudy
    case cloudy
    case fog
    case drizzle
    case rain
    case heavyRain
    case thunderstorm

    init(wmoCode: Int) {
        switch wmoCode {
        case 0: self = .clear
        case 1, 2: self = .partlyCloudy
        case 3: self = .cloudy
        case 45, 48: self = .fog
        case 51, 53, 55, 56, 57: self = .drizzle
        case 61, 63, 66, 80, 81: self = .rain
        case 65, 67, 82: self = .heavyRain
        case 95, 96, 99: self = .thunderstorm
        default: self = .partlyCloudy
        }
    }

    func symbolName(isNight: Bool) -> String {
        switch self {
        case .clear: return isNight ? "moon.stars.fill" : "sun.max.fill"
        case .partlyCloudy: return isNight ? "cloud.moon.fill" : "cloud.sun.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return "cloud.rain.fill"
        case .heavyRain: return "cloud.heavyrain.fill"
        case .thunderstorm: return "cloud.bolt.rain.fill"
        }
    }

    var shortLabel: String {
        switch self {
        case .clear: return AppStrings.t("Cerah", en: "Clear")
        case .partlyCloudy: return AppStrings.t("Berawan Cerah", en: "Partly Cloudy")
        case .cloudy: return AppStrings.t("Mendung", en: "Overcast")
        case .fog: return AppStrings.t("Berkabut", en: "Misty")
        case .drizzle: return AppStrings.t("Gerimis", en: "Drizzle")
        case .rain: return AppStrings.t("Hujan", en: "Rain")
        case .heavyRain: return AppStrings.t("Hujan Deras", en: "Heavy Rain")
        case .thunderstorm: return AppStrings.t("Hujan Petir", en: "Thunderstorm")
        }
    }

    var rainDropCount: Int {
        switch self {
        case .drizzle: return 18
        case .rain: return 30
        case .heavyRain, .thunderstorm: return 42
        default: return 0
        }
    }

    var hasRainParticles: Bool { rainDropCount > 0 }
    var hasCloudLayer: Bool { self == .cloudy || self == .fog || hasRainParticles }
    var hasLightning: Bool { self == .thunderstorm }
}

struct MapWeatherSnapshot: Equatable, Sendable {
    let temperatureC: Double
    let weatherCode: Int
    let kind: MapWeatherKind
    let cloudCoverPct: Int
    let precipitationMm: Double
    let isDay: Bool
    let sunrise: Date?
    let sunset: Date?
    let fetchedAt: Date
    let gridKey: String

    var roundedTempText: String {
        "\(Int(round(temperatureC)))°"
    }

    var currentSolarPhase: SolarPhase {
        SolarPhase.resolve(now: Date(), sunrise: sunrise, sunset: sunset)
    }

    var symbolName: String {
        kind.symbolName(isNight: currentSolarPhase == .night)
    }
}

// MARK: - Open-Meteo Network Actor (Cached 15 Minutes per ~2 km Grid)

private struct OpenMeteoResponse: Decodable, Sendable {
    struct CurrentBlock: Decodable, Sendable {
        let temperature_2m: Double?
        let weather_code: Int?
        let cloud_cover: Double?
        let precipitation: Double?
        let is_day: Int?
    }

    struct DailyBlock: Decodable, Sendable {
        let sunrise: [String]?
        let sunset: [String]?
    }

    let current: CurrentBlock?
    let daily: DailyBlock?
}

actor MapWeatherSolarClient {
    static let shared = MapWeatherSolarClient()

    private let session: URLSession
    private var cache: [String: MapWeatherSnapshot] = [:]
    private let cacheTTL: TimeInterval = 15 * 60

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 8
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
    }

    func fetchWeather(for coordinate: CLLocationCoordinate2D, force: Bool = false) async -> MapWeatherSnapshot? {
        let gridKey = String(format: "%.2f,%.2f", coordinate.latitude, coordinate.longitude)
        let now = Date()
        if !force, let cached = cache[gridKey], now.timeIntervalSince(cached.fetchedAt) < cacheTTL {
            return cached
        }

        let latStr = String(format: "%.4f", coordinate.latitude)
        let lngStr = String(format: "%.4f", coordinate.longitude)
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(latStr)&longitude=\(lngStr)&current=temperature_2m,weather_code,cloud_cover,precipitation,is_day&daily=sunrise,sunset&timezone=Asia%2FJakarta&forecast_days=1"
        guard let url = URL(string: urlStr) else { return cache[gridKey] }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return cache[gridKey]
            }
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            guard let cur = decoded.current else { return cache[gridKey] }

            let code = cur.weather_code ?? 0
            let sunrise = decoded.daily?.sunrise?.first.flatMap(Self.parseJakartaLocalDateTime)
            let sunset = decoded.daily?.sunset?.first.flatMap(Self.parseJakartaLocalDateTime)

            let snap = MapWeatherSnapshot(
                temperatureC: cur.temperature_2m ?? 29.0,
                weatherCode: code,
                kind: MapWeatherKind(wmoCode: code),
                cloudCoverPct: Int(round(cur.cloud_cover ?? 0)),
                precipitationMm: cur.precipitation ?? 0,
                isDay: (cur.is_day ?? 1) == 1,
                sunrise: sunrise,
                sunset: sunset,
                fetchedAt: now,
                gridKey: gridKey
            )
            cache[gridKey] = snap
            return snap
        } catch {
            return cache[gridKey]
        }
    }

    /// Parses Open-Meteo local time `"YYYY-MM-DDTHH:mm"` directly into Asia/Jakarta `Date` without allocating ISO8601DateFormatter.
    private static func parseJakartaLocalDateTime(_ raw: String) -> Date? {
        let parts = raw.split(separator: "T")
        guard parts.count == 2 else { return nil }
        let dateParts = parts[0].split(separator: "-")
        let timeParts = parts[1].split(separator: ":")
        guard dateParts.count == 3, timeParts.count >= 2,
              let y = Int(dateParts[0]),
              let m = Int(dateParts[1]),
              let d = Int(dateParts[2]),
              let hh = Int(timeParts[0]),
              let mm = Int(timeParts[1]) else {
            return nil
        }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = hh
        comps.minute = mm
        comps.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = comps.timeZone ?? .current
        return cal.date(from: comps)
    }
}

enum WeatherPreviewMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case clear
    case rain
    case storm

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return AppStrings.t("Otomatis", en: "Auto")
        case .clear: return AppStrings.t("Cerah", en: "Clear")
        case .rain: return AppStrings.t("Hujan", en: "Rain")
        case .storm: return AppStrings.t("Badai", en: "Storm")
        }
    }

    var systemImage: String {
        switch self {
        case .auto: return "clock.badge.checkmark"
        case .clear: return "sun.max.fill"
        case .rain: return "cloud.rain.fill"
        case .storm: return "cloud.bolt.rain.fill"
        }
    }

    func resolvedKind(realKind: MapWeatherKind) -> MapWeatherKind {
        switch self {
        case .auto: return realKind
        case .clear: return .clear
        case .rain: return .rain
        case .storm: return .thunderstorm
        }
    }
}

// MARK: - Observable Store for Map Weather & Real-Time Solar Cycle

@MainActor
@Observable
final class MapWeatherSolarStore {
    static let shared = MapWeatherSolarStore()

    var weatherByProfile: [CoupleProfile: MapWeatherSnapshot] = [:]
    var fallbackWeather: MapWeatherSnapshot?
    var solarOverride: SolarPreviewMode = .auto
    var weatherOverride: WeatherPreviewMode = .auto
    var isWeatherEffectsEnabled: Bool = true
    var isRefreshing: Bool = false

    private var refreshTask: Task<Void, Never>?

    private init() {}

    func weather(for profile: CoupleProfile) -> MapWeatherSnapshot? {
        weatherByProfile[profile] ?? fallbackWeather
    }

    func primaryWeather(activeProfile: CoupleProfile) -> MapWeatherSnapshot? {
        weatherByProfile[activeProfile] ?? weatherByProfile[activeProfile.partner] ?? fallbackWeather
    }

    func effectiveSolarPhase(activeProfile: CoupleProfile) -> SolarPhase {
        let real = primaryWeather(activeProfile: activeProfile)?.currentSolarPhase
            ?? SolarPhase.resolve(sunrise: nil, sunset: nil)
        return solarOverride.resolvedPhase(realPhase: real)
    }

    func effectiveWeatherKind(activeProfile: CoupleProfile) -> MapWeatherKind {
        let real = primaryWeather(activeProfile: activeProfile)?.kind ?? .clear
        return weatherOverride.resolvedKind(realKind: real)
    }

    func refreshIfNeeded(
        liveLocations: [CoupleProfile: LiveLocationRecord],
        fallbackCoordinate: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: -7.0051, longitude: 110.4381),
        force: Bool = false
    ) {
        refreshTask?.cancel()
        refreshTask = Task {
            isRefreshing = true
            defer { isRefreshing = false }

            var targets: [(CoupleProfile?, CLLocationCoordinate2D)] = []
            for profile in CoupleProfile.allCases {
                if let rec = liveLocations[profile] {
                    targets.append((profile, CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)))
                }
            }
            if targets.isEmpty {
                targets.append((nil, fallbackCoordinate))
            }

            for (profile, coord) in targets {
                if Task.isCancelled { return }
                if let snap = await MapWeatherSolarClient.shared.fetchWeather(for: coord, force: force) {
                    if let profile {
                        weatherByProfile[profile] = snap
                    } else {
                        fallbackWeather = snap
                    }
                }
            }
        }
    }
}
