import CoreLocation
import Foundation
import MapKit

// MARK: - Map 2.0 Zero-Card Multi-Source Place Search (Apple MapKit + OSM Photon + Auto Google Places Circuit-Breaker)

enum MapPlaceSource: String, Sendable {
    case google
    case apple
    case osm
    case applePOI
    case droppedPin

    var badgeLabel: String {
        switch self {
        case .google: return "Google"
        case .apple: return "Apple Maps"
        case .osm: return "OpenStreetMap"
        case .applePOI: return "POI Peta"
        case .droppedPin: return AppStrings.t("Pin Pilihan", en: "Dropped Pin")
        }
    }

    var priorityRank: Int {
        switch self {
        case .google: return 0
        case .applePOI: return 1
        case .apple: return 2
        case .osm: return 3
        case .droppedPin: return 4
        }
    }
}

struct MapPlaceResult: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let subtitle: String
    let lat: Double
    let lng: Double
    let categoryHint: String?
    let source: MapPlaceSource
    let rating: Double?
    let userRatingCount: Int?
    let isOpenNow: Bool?
    let googleMapsURL: URL?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    var fallbackGoogleMapsURL: URL? {
        if let googleMapsURL { return googleMapsURL }
        return URL(string: "https://www.google.com/maps/search/?api=1&query=\(lat),\(lng)")
    }
}

// MARK: - Wire DTOs

private struct GooglePlacesRequest: Encodable, Sendable {
    struct Circle: Encodable, Sendable {
        struct Center: Encodable, Sendable {
            let latitude: Double
            let longitude: Double
        }
        let center: Center
        let radius: Double
    }
    struct LocationBias: Encodable, Sendable {
        let circle: Circle
    }

    let textQuery: String
    let maxResultCount: Int
    let locationBias: LocationBias
}

private struct GooglePlacesResponse: Decodable, Sendable {
    struct DisplayName: Decodable, Sendable {
        let text: String?
    }
    struct LatLng: Decodable, Sendable {
        let latitude: Double?
        let longitude: Double?
    }
    struct OpeningHours: Decodable, Sendable {
        let openNow: Bool?
    }
    struct PlaceItem: Decodable, Sendable {
        let id: String?
        let displayName: DisplayName?
        let formattedAddress: String?
        let location: LatLng?
        let rating: Double?
        let userRatingCount: Int?
        let regularOpeningHours: OpeningHours?
        let googleMapsUri: String?
        let primaryType: String?
    }

    let places: [PlaceItem]?
}

private struct PhotonResponse: Decodable, Sendable {
    struct Geometry: Decodable, Sendable {
        let coordinates: [Double]?
    }
    struct Properties: Decodable, Sendable {
        let name: String?
        let street: String?
        let housenumber: String?
        let district: String?
        let city: String?
        let county: String?
        let state: String?
        let osm_value: String?
        let osm_key: String?
    }
    struct Feature: Decodable, Sendable {
        let geometry: Geometry?
        let properties: Properties?
    }

    let features: [Feature]?
}

// MARK: - Multi-Source Place Search Actor

actor MapPlaceSearchService {
    static let shared = MapPlaceSearchService()

    private let session: URLSession
    private var googleBlockedUntil: Date?

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 6
        self.session = URLSession(configuration: cfg)
    }

    func search(
        query: String,
        near center: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: -7.0051, longitude: 110.4381),
        limit: Int = 12
    ) async -> [MapPlaceResult] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 2 else { return [] }

        let tryGoogle = (googleBlockedUntil == nil) || Date() >= (googleBlockedUntil ?? .distantPast)

        let combined: [MapPlaceResult] = await withTaskGroup(of: [MapPlaceResult].self) { group in
            group.addTask {
                await Self.searchAppleMapKit(query: cleaned, near: center)
            }
            group.addTask {
                await self.searchPhotonOSM(query: cleaned, near: center)
            }
            if tryGoogle {
                group.addTask {
                    await self.searchGooglePlacesEdge(query: cleaned, near: center)
                }
            }

            var all: [MapPlaceResult] = []
            for await batch in group {
                all.append(contentsOf: batch)
            }
            return all
        }

        return Self.deduplicateAndRank(combined, query: cleaned, near: center, limit: limit)
    }

    func reverseGeocode(coordinate: CLLocationCoordinate2D) async -> MapPlaceResult {
        let fallbackName = AppStrings.t("Titik Peta Pilihan", en: "Selected Map Spot")
        let fallbackCoordStr = String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)

        let loc = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let placemarks = try? await CLGeocoder().reverseGeocodeLocation(loc),
           let pm = placemarks.first {
            let primary = pm.name ?? pm.thoroughfare ?? pm.subLocality ?? fallbackName
            let subParts = [pm.thoroughfare, pm.subLocality, pm.locality, pm.administrativeArea]
                .compactMap { $0 }
                .filter { !$0.isEmpty && $0 != primary }
            let subtitle = subParts.isEmpty ? fallbackCoordStr : Array(NSOrderedSet(array: subParts)).compactMap { $0 as? String }.joined(separator: ", ")
            return MapPlaceResult(
                id: "drop-\(String(format: "%.5f,%.5f", coordinate.latitude, coordinate.longitude))",
                name: primary,
                subtitle: subtitle,
                lat: coordinate.latitude,
                lng: coordinate.longitude,
                categoryHint: nil,
                source: .droppedPin,
                rating: nil,
                userRatingCount: nil,
                isOpenNow: nil,
                googleMapsURL: nil
            )
        }

        return MapPlaceResult(
            id: "drop-\(String(format: "%.5f,%.5f", coordinate.latitude, coordinate.longitude))",
            name: fallbackName,
            subtitle: fallbackCoordStr,
            lat: coordinate.latitude,
            lng: coordinate.longitude,
            categoryHint: nil,
            source: .droppedPin,
            rating: nil,
            userRatingCount: nil,
            isOpenNow: nil,
            googleMapsURL: nil
        )
    }

    // MARK: - Provider 1: Native Apple MKLocalSearch (Zero Cost, Zero Card)

    private static func searchAppleMapKit(query: String, near center: CLLocationCoordinate2D) async -> [MapPlaceResult] {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = query
        req.region = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: 0.28, longitudeDelta: 0.28)
        )
        do {
            let res = try await MKLocalSearch(request: req).start()
            return res.mapItems.prefix(8).enumerated().map { idx, item in
                let coord = item.placemark.coordinate
                let name = item.name ?? item.placemark.thoroughfare ?? "Lokasi"
                let subtitle = item.placemark.title ?? ""
                return MapPlaceResult(
                    id: "apple-\(idx)-\(String(format: "%.4f,%.4f", coord.latitude, coord.longitude))",
                    name: name,
                    subtitle: subtitle,
                    lat: coord.latitude,
                    lng: coord.longitude,
                    categoryHint: item.pointOfInterestCategory?.rawValue,
                    source: .apple,
                    rating: nil,
                    userRatingCount: nil,
                    isOpenNow: nil,
                    googleMapsURL: nil
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - Provider 2: OpenStreetMap Photon (100% Free, Zero Key, Strong Semarang Local Names & Alleys)

    private func searchPhotonOSM(query: String, near center: CLLocationCoordinate2D) async -> [MapPlaceResult] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        let latStr = String(format: "%.4f", center.latitude)
        let lngStr = String(format: "%.4f", center.longitude)
        let urlStr = "https://photon.komoot.io/api/?q=\(encoded)&lat=\(latStr)&lon=\(lngStr)&limit=8&location_bias_scale=0.35"
        guard let url = URL(string: urlStr) else { return [] }

        var req = URLRequest(url: url)
        req.timeoutInterval = 5.5
        req.setValue("SaveroSoffie-iOS/2.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(PhotonResponse.self, from: data)
            let features = decoded.features ?? []

            return features.enumerated().compactMap { idx, feat in
                guard let coords = feat.geometry?.coordinates, coords.count >= 2 else { return nil }
                let lng = coords[0]
                let lat = coords[1]
                let props = feat.properties
                let primaryName = props?.name ?? props?.street
                guard let name = primaryName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return nil
                }

                let subParts = [props?.street, props?.district, props?.city ?? props?.county, props?.state]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty && $0 != name }
                let subtitle = subParts.joined(separator: ", ")

                return MapPlaceResult(
                    id: "osm-\(idx)-\(String(format: "%.4f,%.4f", lat, lng))",
                    name: name,
                    subtitle: subtitle.isEmpty ? "Semarang, Jawa Tengah" : subtitle,
                    lat: lat,
                    lng: lng,
                    categoryHint: props?.osm_value ?? props?.osm_key,
                    source: .osm,
                    rating: nil,
                    userRatingCount: nil,
                    isOpenNow: nil,
                    googleMapsURL: nil
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - Provider 3: Optional Supabase `google-places` Edge Function (Auto Circuit-Breaker if Billing Off)

    private func searchGooglePlacesEdge(query: String, near center: CLLocationCoordinate2D) async -> [MapPlaceResult] {
        let payload = GooglePlacesRequest(
            textQuery: query,
            maxResultCount: 8,
            locationBias: .init(
                circle: .init(
                    center: .init(latitude: center.latitude, longitude: center.longitude),
                    radius: 18000
                )
            )
        )
        do {
            let (data, http) = try await EdgeFunctionClient.shared.postRaw(
                slug: "google-places",
                body: payload,
                timeout: 4.5
            )
            guard (200..<300).contains(http.statusCode) else {
                // Circuit-breaker for 10 minutes so broken/unbilled key NEVER slows down searches
                googleBlockedUntil = Date().addingTimeInterval(600)
                return []
            }
            let decoded = try JSONDecoder().decode(GooglePlacesResponse.self, from: data)
            return (decoded.places ?? []).compactMap { item in
                guard let name = item.displayName?.text, !name.isEmpty,
                      let lat = item.location?.latitude,
                      let lng = item.location?.longitude else { return nil }
                return MapPlaceResult(
                    id: "g-\(item.id ?? UUID().uuidString)",
                    name: name,
                    subtitle: item.formattedAddress ?? "",
                    lat: lat,
                    lng: lng,
                    categoryHint: item.primaryType,
                    source: .google,
                    rating: item.rating,
                    userRatingCount: item.userRatingCount,
                    isOpenNow: item.regularOpeningHours?.openNow,
                    googleMapsURL: item.googleMapsUri.flatMap(URL.init(string:))
                )
            }
        } catch {
            googleBlockedUntil = Date().addingTimeInterval(600)
            return []
        }
    }

    // MARK: - Spatial Deduplication & Relevance Ranking

    private static func deduplicateAndRank(
        _ items: [MapPlaceResult],
        query: String,
        near center: CLLocationCoordinate2D,
        limit: Int
    ) -> [MapPlaceResult] {
        let qLower = query.lowercased()
        let centerLoc = CLLocation(latitude: center.latitude, longitude: center.longitude)

        // Sort higher-richness providers first so dedup keeps Google > Apple > OSM
        let prioritized = items.sorted { a, b in
            if a.source.priorityRank != b.source.priorityRank {
                return a.source.priorityRank < b.source.priorityRank
            }
            let da = centerLoc.distance(from: CLLocation(latitude: a.lat, longitude: a.lng))
            let db = centerLoc.distance(from: CLLocation(latitude: b.lat, longitude: b.lng))
            return da < db
        }

        var unique: [MapPlaceResult] = []
        for candidate in prioritized {
            let candLoc = CLLocation(latitude: candidate.lat, longitude: candidate.lng)
            let isDup = unique.contains { existing in
                let dist = candLoc.distance(from: CLLocation(latitude: existing.lat, longitude: existing.lng))
                let sameName = existing.name.lowercased() == candidate.name.lowercased()
                return (dist < 65) && (sameName || dist < 30)
            }
            if !isDup {
                unique.append(candidate)
            }
        }

        let ranked = unique.sorted { a, b in
            let scoreA = relevanceScore(a, queryLower: qLower, center: centerLoc)
            let scoreB = relevanceScore(b, queryLower: qLower, center: centerLoc)
            return scoreA > scoreB
        }

        return Array(ranked.prefix(limit))
    }

    private static func relevanceScore(_ item: MapPlaceResult, queryLower: String, center: CLLocation) -> Double {
        let nameLower = item.name.lowercased()
        var score: Double = 0
        if nameLower == queryLower { score += 50 }
        else if nameLower.hasPrefix(queryLower) { score += 32 }
        else if nameLower.contains(queryLower) { score += 18 }

        if item.source == .google { score += 14 }
        else if item.source == .apple { score += 6 }
        else if item.source == .osm { score += 4 }

        let distKm = center.distance(from: CLLocation(latitude: item.lat, longitude: item.lng)) / 1000.0
        score -= min(28.0, distKm * 0.45)
        return score
    }
}
