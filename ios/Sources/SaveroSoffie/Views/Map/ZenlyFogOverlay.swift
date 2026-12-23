import CoreLocation
import MapKit
import SwiftUI
import UIKit

// MARK: - 1. Map 2.0 Hardware-Cached Solar-Synced Fog-of-War & Warm Heatmap Overlay

enum MapFogDisplayMode: Int, CaseIterable, Identifiable, Sendable {
    case fogAndHeat = 0
    case heatOnly = 1
    case clean = 2

    var id: Int { rawValue }

    var next: MapFogDisplayMode {
        MapFogDisplayMode(rawValue: (rawValue + 1) % Self.allCases.count) ?? .clean
    }

    var systemImage: String {
        switch self {
        case .fogAndHeat: return "cloud.fog.fill"
        case .heatOnly: return "flame.fill"
        case .clean: return "map"
        }
    }

    var shortLabel: String {
        switch self {
        case .fogAndHeat: return AppStrings.t("Kabut + Heat", en: "Fog + Heat")
        case .heatOnly: return "Heatmap"
        case .clean: return AppStrings.t("Peta Bersih", en: "Clean Map")
        }
    }
}

struct Map3DCameraCommand: Equatable, Sendable {
    let lat: Double
    let lng: Double
    let distance: CLLocationDistance
    let pitch: CGFloat
    let heading: CLLocationDirection
    let token: Int

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }
}

final class FogOfWarOverlay: NSObject, MKOverlay, @unchecked Sendable {
    struct PointSample {
        let mapPoint: MKMapPoint
        let visitCount: Int
        let visitedTogether: Bool
    }

    let coordinate: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: -7.0051, longitude: 110.4381)
    let boundingMapRect: MKMapRect = .world
    let samples: [PointSample]
    let solarPhase: SolarPhase
    let showFogVeil: Bool
    let showHeatmapGlow: Bool

    init(
        cells: [VisitedFogCell],
        liveCoordinates: [CLLocationCoordinate2D],
        solarPhase: SolarPhase,
        showFogVeil: Bool = true,
        showHeatmapGlow: Bool = true
    ) {
        var pts: [PointSample] = cells.map {
            PointSample(
                mapPoint: MKMapPoint(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)),
                visitCount: max(1, $0.visitCount),
                visitedTogether: $0.visitedTogether
            )
        }
        for coord in liveCoordinates {
            pts.append(PointSample(mapPoint: MKMapPoint(coord), visitCount: 2, visitedTogether: false))
        }
        self.samples = pts
        self.solarPhase = solarPhase
        self.showFogVeil = showFogVeil
        self.showHeatmapGlow = showHeatmapGlow
        super.init()
    }
}

final class FogOfWarOverlayRenderer: MKOverlayRenderer {
    override init(overlay: any MKOverlay) {
        super.init(overlay: overlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let fogOverlay = self.overlay as? FogOfWarOverlay else { return }
        let drawRect = rect(for: mapRect)
        guard !drawRect.isEmpty else { return }

        // Physical clearing radius (~260m per cell) + smooth screen-space floor so cleared trails stay crisp when zoomed out
        let ptsPerMeter = MKMapPointsPerMeterAtLatitude(-7.0)
        let baseMapPointsRadius = max(260.0 * ptsPerMeter, Double(26.0 / max(zoomScale, 0.00015)))
        let expand = baseMapPointsRadius * 1.9
        let queryRect = mapRect.insetBy(dx: -expand, dy: -expand)

        let nearby = fogOverlay.samples.filter { queryRect.contains($0.mapPoint) }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let isDarkVeil = fogOverlay.solarPhase == .night

        context.saveGState()
        context.clip(to: drawRect)

        // 1. Seamless World-Space Sculpted Cloud Fog-of-War (Zero Tile Seams + Luminous Inner Rim!)
        if fogOverlay.showFogVeil {
            context.beginTransparencyLayer(in: drawRect, auxiliaryInfo: nil)

            let veilColor: UIColor
            let cloudHighlight: UIColor
            let cloudShadow: UIColor
            let rimColor: UIColor

            switch fogOverlay.solarPhase {
            case .dawn:
                veilColor = UIColor(red: 0.88, green: 0.83, blue: 0.89, alpha: 0.72)
                cloudHighlight = UIColor(red: 1.00, green: 0.90, blue: 0.86, alpha: 0.34)
                cloudShadow = UIColor(red: 0.68, green: 0.60, blue: 0.76, alpha: 0.22)
                rimColor = UIColor(red: 1.00, green: 0.82, blue: 0.72, alpha: 0.52)
            case .day:
                veilColor = UIColor(red: 0.84, green: 0.89, blue: 0.96, alpha: 0.74)
                cloudHighlight = UIColor(white: 1.0, alpha: 0.42)
                cloudShadow = UIColor(red: 0.66, green: 0.75, blue: 0.88, alpha: 0.24)
                rimColor = UIColor(white: 1.0, alpha: 0.62)
            case .dusk:
                veilColor = UIColor(red: 0.22, green: 0.16, blue: 0.29, alpha: 0.76)
                cloudHighlight = UIColor(red: 0.98, green: 0.62, blue: 0.46, alpha: 0.22)
                cloudShadow = UIColor(red: 0.10, green: 0.08, blue: 0.20, alpha: 0.30)
                rimColor = UIColor(red: 0.99, green: 0.68, blue: 0.44, alpha: 0.48)
            case .night:
                veilColor = UIColor(red: 0.032, green: 0.052, blue: 0.135, alpha: 0.80)
                cloudHighlight = UIColor(red: 0.20, green: 0.30, blue: 0.56, alpha: 0.26)
                cloudShadow = UIColor(red: 0.015, green: 0.025, blue: 0.075, alpha: 0.35)
                rimColor = UIColor(red: 0.38, green: 0.64, blue: 1.00, alpha: 0.42)
            }

            context.setFillColor(veilColor.cgColor)
            context.fill(drawRect)

            // Fast Seamless World-Space Cloud Clusters (capped <= 7x7 per tile -> 10x faster CPU draw, 0 tile seams!)
            let tileSpan = max(mapRect.width, mapRect.height)
            let cloudCell = max(920.0 * ptsPerMeter, tileSpan / 5.2)
            let minGX = Int(floor((mapRect.minX - cloudCell) / cloudCell))
            let maxGX = Int(ceil((mapRect.maxX + cloudCell) / cloudCell))
            let minGY = Int(floor((mapRect.minY - cloudCell) / cloudCell))
            let maxGY = Int(ceil((mapRect.maxY + cloudCell) / cloudCell))

            if mapRect.width.isFinite, mapRect.height.isFinite,
               minGX <= maxGX, minGY <= maxGY,
               (maxGX - minGX) <= 9, (maxGY - minGY) <= 9,
               let cloudGrad = CGGradient(
                colorsSpace: colorSpace,
                colors: [
                    cloudHighlight.cgColor,
                    cloudShadow.cgColor,
                    cloudShadow.withAlphaComponent(0.0).cgColor
                ] as CFArray,
                locations: [0.0, 0.58, 1.0]
               ) {
                for gx in minGX...maxGX {
                    for gy in minGY...maxGY {
                        let h1 = Self.worldHash(gx, gy, seed: 17)
                        let h2 = Self.worldHash(gx, gy, seed: 43)
                        let h3 = Self.worldHash(gx, gy, seed: 89)
                        let wx = (Double(gx) + 0.15 + h1 * 0.70) * cloudCell
                        let wy = (Double(gy) + 0.15 + h2 * 0.70) * cloudCell
                        let pt = point(for: MKMapPoint(x: wx, y: wy))
                        let radius = CGFloat(cloudCell * (0.62 + h3 * 0.42))
                        context.drawRadialGradient(cloudGrad, startCenter: pt, startRadius: 0, endCenter: pt, endRadius: radius, options: [])
                    }
                }
            }

            // Sculpted Luminous Inner Rim around explored territory edge (gives lifted Zenly cloud coast!)
            let rimColors = [
                rimColor.withAlphaComponent(0.0).cgColor,
                rimColor.cgColor,
                rimColor.withAlphaComponent(0.0).cgColor
            ] as CFArray
            let rimLocs: [CGFloat] = [0.60, 0.84, 1.0]
            if let rimGrad = CGGradient(colorsSpace: colorSpace, colors: rimColors, locations: rimLocs) {
                for sample in nearby {
                    let pt = point(for: sample.mapPoint)
                    let boost = 1.0 + min(0.55, Double(sample.visitCount - 1) * 0.09)
                    let r = CGFloat(baseMapPointsRadius * boost * 1.18)
                    context.drawRadialGradient(rimGrad, startCenter: pt, startRadius: 0, endCenter: pt, endRadius: r, options: [])
                }
            }

            // Organic Multi-Lobe Feathered Cutouts via `.destinationOut` (capped satellite lobes for 60fps on dense tiles)
            let clearColors = [
                UIColor(white: 0, alpha: 1.0).cgColor,
                UIColor(white: 0, alpha: 0.96).cgColor,
                UIColor(white: 0, alpha: 0.56).cgColor,
                UIColor(white: 0, alpha: 0.0).cgColor
            ] as CFArray
            let clearLocations: [CGFloat] = [0.0, 0.54, 0.80, 1.0]
            let drawLobes = nearby.count <= 36

            if let cutoutGrad = CGGradient(colorsSpace: colorSpace, colors: clearColors, locations: clearLocations) {
                context.setBlendMode(.destinationOut)
                for sample in nearby {
                    let pt = point(for: sample.mapPoint)
                    let boost = 1.0 + min(0.55, Double(sample.visitCount - 1) * 0.09)
                    let r = CGFloat(baseMapPointsRadius * boost)
                    context.drawRadialGradient(cutoutGrad, startCenter: pt, startRadius: 0, endCenter: pt, endRadius: r, options: [])

                    if drawLobes {
                        let gx = Int(sample.mapPoint.x / 500)
                        let gy = Int(sample.mapPoint.y / 500)
                        let a1 = Self.worldHash(gx, gy, seed: 31) * Double.pi * 2.0
                        let lobe1 = CGPoint(x: pt.x + CGFloat(cos(a1)) * r * 0.34, y: pt.y + CGFloat(sin(a1)) * r * 0.34)
                        context.drawRadialGradient(cutoutGrad, startCenter: lobe1, startRadius: 0, endCenter: lobe1, endRadius: r * 0.68, options: [])
                    }
                }
            }

            context.endTransparencyLayer()
        }

        // 2. Refined Couple Heatmap (Balanced luminance so street names & buildings remain crisp!)
        if fogOverlay.showHeatmapGlow && !nearby.isEmpty {
            context.saveGState()
            context.setBlendMode(isDarkVeil ? .plusLighter : .normal)

            for sample in nearby {
                let pt = point(for: sample.mapPoint)
                let boost = 1.0 + min(0.45, Double(sample.visitCount - 1) * 0.07)
                let heatRadius = CGFloat(baseMapPointsRadius * boost * 0.90)
                let density = min(1.0, 0.30 + Double(sample.visitCount) * 0.10)
                let aScale: CGFloat = isDarkVeil ? 0.44 : 0.36

                let colors: [CGColor]
                let locs: [CGFloat] = [0.0, 0.28, 0.58, 0.84, 1.0]

                if sample.visitedTogether {
                    // Couple Date Hotspot: Warm Rose-Gold -> Coral-Pink -> Amber -> Soft Violet
                    colors = [
                        UIColor(red: 1.00, green: 0.78, blue: 0.62, alpha: density * aScale * 0.85).cgColor,
                        UIColor(red: 1.00, green: 0.28, blue: 0.48, alpha: density * aScale * 0.72).cgColor,
                        UIColor(red: 0.99, green: 0.62, blue: 0.18, alpha: density * aScale * 0.42).cgColor,
                        UIColor(red: 0.56, green: 0.26, blue: 0.96, alpha: density * aScale * 0.18).cgColor,
                        UIColor(red: 0.56, green: 0.26, blue: 0.96, alpha: 0.0).cgColor
                    ]
                } else if sample.visitCount >= 4 {
                    // High-Frequency Spot: Amber -> Emerald Mint -> Electric Cyan -> Indigo
                    colors = [
                        UIColor(red: 0.98, green: 0.80, blue: 0.28, alpha: density * aScale * 0.78).cgColor,
                        UIColor(red: 0.16, green: 0.86, blue: 0.60, alpha: density * aScale * 0.58).cgColor,
                        UIColor(red: 0.14, green: 0.72, blue: 0.98, alpha: density * aScale * 0.32).cgColor,
                        UIColor(red: 0.24, green: 0.36, blue: 0.96, alpha: density * aScale * 0.14).cgColor,
                        UIColor(red: 0.24, green: 0.36, blue: 0.96, alpha: 0.0).cgColor
                    ]
                } else {
                    // Explored Solo Trail: Bright Cyan -> Teal-Aqua -> Deep Royal Blue
                    colors = [
                        UIColor(red: 0.28, green: 0.88, blue: 1.00, alpha: density * aScale * 0.68).cgColor,
                        UIColor(red: 0.14, green: 0.72, blue: 0.98, alpha: density * aScale * 0.46).cgColor,
                        UIColor(red: 0.22, green: 0.44, blue: 0.98, alpha: density * aScale * 0.22).cgColor,
                        UIColor(red: 0.36, green: 0.22, blue: 0.88, alpha: density * aScale * 0.10).cgColor,
                        UIColor(red: 0.36, green: 0.22, blue: 0.88, alpha: 0.0).cgColor
                    ]
                }

                if let heatGrad = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locs) {
                    context.drawRadialGradient(
                        heatGrad,
                        startCenter: pt,
                        startRadius: 0,
                        endCenter: pt,
                        endRadius: heatRadius,
                        options: []
                    )
                }
            }
            context.restoreGState()
        }

        context.restoreGState()
    }

    /// Deterministic [0, 1) world-space hash so cloud textures stitch seamlessly across MapKit tiles!
    private static func worldHash(_ x: Int, _ y: Int, seed: Int) -> Double {
        var h = Int64(x) &* 374761393 &+ Int64(y) &* 668265263 &+ Int64(seed) &* 1442695041
        h = (h ^ (h >> 13)) &* 1274126177
        h = h ^ (h >> 16)
        return Double(h & 0x7FFF) / Double(0x8000)
    }
}

// MARK: - 2. Custom Map Annotations & High-Contrast 2-Layer Cased Route / Replay Polylines

final class StyledRoutePolyline: MKPolyline {
    var routeKind: String = "savero" // "savero" | "soffie" | "walk" | "alternate" | "replay" | "replayRemaining" | "trailSavero" | "trailSoffie" | "historyTrip"
    var isLightMap: Bool = false
}

/// Apple Find My translucent GPS accuracy halo OR warm Love Aura midpoint ring
final class StyledAccuracyCircle: MKCircle {
    var isPartnerPink: Bool = false
    var isLoveAuraHalo: Bool = false
}

final class CasedRoutePolylineRenderer: MKPolylineRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        if self.path == nil {
            self.createPath()
        }
        guard let path = self.path else { return }
        let styled = self.polyline as? StyledRoutePolyline
        let routeKind = styled?.routeKind ?? "savero"
        let isLightMap = styled?.isLightMap ?? false
        let baseWidth = MKRoadWidthAtZoomScale(zoomScale)
        let screenWidth: CGFloat
        switch routeKind {
        case "alternate": screenWidth = 5.0
        case "replayRemaining": screenWidth = 3.2
        case "replay": screenWidth = 5.2
        case "walk": screenWidth = 5.5
        default: screenWidth = 6.2
        }
        let coreWidth = max(baseWidth * 0.42, screenWidth / max(zoomScale, 0.0001))
        let casingWidth = coreWidth + (4.2 / max(zoomScale, 0.0001))

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        if routeKind == "replayRemaining" {
            context.addPath(path)
            let aheadColor = isLightMap
                ? UIColor(red: 0.40, green: 0.44, blue: 0.56, alpha: 0.42)
                : UIColor(white: 1.0, alpha: 0.30)
            context.setStrokeColor(aheadColor.cgColor)
            context.setLineWidth(coreWidth)
            let dash = 7.0 / max(zoomScale, 0.0001)
            context.setLineDash(phase: 0, lengths: [dash, dash * 0.85])
            context.strokePath()
            context.restoreGState()
            return
        }

        if routeKind == "replay" {
            // Vivid lit progressive memory trail with crisp casing!
            let casing = isLightMap ? UIColor.white.withAlphaComponent(0.95) : UIColor(red: 0.30, green: 0.04, blue: 0.14, alpha: 0.92)
            context.addPath(path)
            context.setStrokeColor(casing.cgColor)
            context.setLineWidth(casingWidth)
            context.strokePath()

            context.addPath(path)
            context.setStrokeColor(UIColor(red: 0.94, green: 0.24, blue: 0.44, alpha: 0.98).cgColor)
            context.setLineWidth(coreWidth)
            context.strokePath()
            context.restoreGState()
            return
        }

        if routeKind == "alternate" {
            context.addPath(path)
            context.setStrokeColor((isLightMap ? UIColor.white : UIColor.black).withAlphaComponent(0.55).cgColor)
            context.setLineWidth(casingWidth * 0.92)
            context.strokePath()

            context.addPath(path)
            context.setStrokeColor(
                (isLightMap
                    ? UIColor(red: 0.42, green: 0.49, blue: 0.62, alpha: 0.72)
                    : UIColor(red: 0.56, green: 0.66, blue: 0.82, alpha: 0.62)
                ).cgColor
            )
            context.setLineWidth(coreWidth)
            context.strokePath()
            context.restoreGState()
            return
        }

        let coreColor: UIColor
        let casingColor: UIColor
        switch routeKind {
        case "historyTrip":
            coreColor = UIColor(red: 0.96, green: 0.62, blue: 0.14, alpha: 1.0)
            casingColor = isLightMap ? UIColor.white.withAlphaComponent(0.96) : UIColor(red: 0.28, green: 0.16, blue: 0.02, alpha: 0.92)
        case "trailSoffie":
            coreColor = UIColor(red: 0.98, green: 0.22, blue: 0.48, alpha: 1.0)
            casingColor = isLightMap ? UIColor.white.withAlphaComponent(0.98) : UIColor(red: 0.36, green: 0.04, blue: 0.16, alpha: 0.95)
        case "trailSavero":
            coreColor = UIColor(red: 0.10, green: 0.72, blue: 0.96, alpha: 1.0)
            casingColor = isLightMap ? UIColor.white.withAlphaComponent(0.98) : UIColor(red: 0.02, green: 0.18, blue: 0.30, alpha: 0.95)
        case "soffie":
            coreColor = UIColor(red: 1.00, green: 0.32, blue: 0.50, alpha: 1.0)
            casingColor = isLightMap ? UIColor.white.withAlphaComponent(0.95) : UIColor(red: 0.34, green: 0.05, blue: 0.16, alpha: 0.92)
        case "walk":
            coreColor = isLightMap ? UIColor(red: 0.08, green: 0.24, blue: 0.58, alpha: 1.0) : UIColor(red: 0.32, green: 0.78, blue: 1.00, alpha: 1.0)
            casingColor = isLightMap ? UIColor.white.withAlphaComponent(0.95) : UIColor(red: 0.03, green: 0.10, blue: 0.24, alpha: 0.92)
        default:
            coreColor = UIColor(red: 0.05, green: 0.52, blue: 1.00, alpha: 1.0)
            casingColor = isLightMap ? UIColor.white.withAlphaComponent(0.96) : UIColor(red: 0.03, green: 0.12, blue: 0.30, alpha: 0.92)
        }

        if routeKind == "walk" {
            let dotLen = 0.6 / max(zoomScale, 0.0001)
            let gapLen = 11.0 / max(zoomScale, 0.0001)
            context.addPath(path)
            context.setStrokeColor(casingColor.cgColor)
            context.setLineWidth(casingWidth)
            context.setLineDash(phase: 0, lengths: [dotLen, gapLen])
            context.strokePath()

            context.addPath(path)
            context.setStrokeColor(coreColor.cgColor)
            context.setLineWidth(coreWidth)
            context.setLineDash(phase: 0, lengths: [dotLen, gapLen])
            context.strokePath()
        } else {
            context.addPath(path)
            context.setStrokeColor(casingColor.cgColor)
            context.setLineWidth(casingWidth)
            context.strokePath()

            context.addPath(path)
            context.setStrokeColor(coreColor.cgColor)
            context.setLineWidth(coreWidth)
            context.strokePath()
        }

        context.restoreGState()
    }

    /// Deterministic [0, 1) world-space hash so cloud textures stitch seamlessly across MapKit tiles!
    private static func worldHash(_ x: Int, _ y: Int, seed: Int) -> Double {
        var h = Int64(x) &* 374761393 &+ Int64(y) &* 668265263 &+ Int64(seed) &* 1442695041
        h = (h ^ (h >> 13)) &* 1274126177
        h = h ^ (h >> 16)
        return Double(h & 0x7FFF) / Double(0x8000)
    }
}

enum MapZoomLOD: Int, Sendable {
    case far = 0      // City-wide (> ~6 km span): crisp anti-clutter micro dots
    case medium = 1   // District (~2.5–6 km span): compact mini-thumbnail & compact pill badge
    case close = 2    // Neighborhood / street (< ~2.5 km span): full Polaroid poster & full 3D diorama

    static func resolve(latitudeDelta: Double) -> MapZoomLOD {
        if latitudeDelta > 0.055 { return .far }
        if latitudeDelta > 0.022 { return .medium }
        return .close
    }
}

final class ZenlyMapAnnotation: NSObject, MKAnnotation, @unchecked Sendable {
    enum Kind {
        case togetherPod(minutes: Int, confirmedToday: Bool, saveroMood: MoodExpression, soffieMood: MoodExpression, isTimelineActive: Bool)
        case livePerson(profile: CoupleProfile, displayName: String, mood: MoodExpression, batteryPct: Int, isCharging: Bool, destinationLabel: String?, etaMinutes: Int?, weatherSymbol: String?, weatherTemp: String?)
        case memoryPin(pin: MemoryPin, photoURL: URL?, isSelected: Bool, zoomLOD: MapZoomLOD)
        case landmark(place: KnownPlace, isSelected: Bool, isNightLit: Bool, zoomLOD: MapZoomLOD)
        case droppedPlace(place: MapPlaceResult)
        case routeEndpoint(isStart: Bool, label: String)
        case routeEtaPill(routeIndex: Int, etaMinutes: Int, trafficLevel: RouteTrafficLevel, isSelected: Bool)
    }

    let stableId: String
    @objc dynamic var coordinate: CLLocationCoordinate2D
    @objc var title: String?
    var kind: Kind
    var renderSignature: String

    init(stableId: String, coordinate: CLLocationCoordinate2D, title: String?, kind: Kind, renderSignature: String = "") {
        self.stableId = stableId
        self.coordinate = coordinate
        self.title = title
        self.kind = kind
        self.renderSignature = renderSignature
        super.init()
    }
}

// MARK: - 3. SwiftUI Visual Components Rendered Inside Native MapKit Annotations

struct ZenlyLoveAuraPodView: View {
    let minutes: Int
    let confirmedToday: Bool
    let saveroMood: MoodExpression
    let soffieMood: MoodExpression
    let isTimelineActive: Bool

    @State private var pulse = false
    @State private var floatUp = false

    private var shouldAnimate: Bool {
        isTimelineActive && !ThermalGuard.shared.isConstrained
    }

    var body: some View {
        let th = ThemeEngine.shared
        ZStack {
            // Outer Expanding Warm Love Aura Ring
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            th.accent.opacity(0.42),
                            th.secondaryAccent.opacity(0.20),
                            .clear
                        ],
                        center: .center,
                        startRadius: 12,
                        endRadius: 56
                    )
                )
                .frame(width: 112, height: 112)
                .scaleEffect(pulse ? 1.16 : 0.92)
                .opacity(pulse ? 0.58 : 0.90)

            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [th.accent.opacity(0.88), th.secondaryAccent.opacity(0.72)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
                .frame(width: 82, height: 82)
                .scaleEffect(pulse ? 1.22 : 0.90)
                .opacity(pulse ? 0.12 : 0.72)

            // Subtle Rising Heart Embers (only when active & device cool)
            if shouldAnimate {
                ZStack {
                    emberHeart(x: -22, size: 10, delay: 0.0)
                    emberHeart(x: 0, size: 12, delay: 0.45)
                    emberHeart(x: 22, size: 10, delay: 0.90)
                }
                .offset(y: -26)
            }

            // Side-by-Side Merged Chibi Couple Pod
            VStack(spacing: 3) {
                ZStack {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [th.surface.opacity(0.95), th.surface2.opacity(0.92)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 86, height: 50)
                        .overlay(
                            Capsule().strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.90), th.accent.opacity(0.65)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.6
                            )
                        )
                        .shadow(color: th.accent.opacity(0.40), radius: 10, y: 4)

                    HStack(spacing: -10) {
                        BundledImage(saveroMood.bundledHeadAssetName(for: .savero))
                            .scaledToFit()
                            .frame(width: 44, height: 44)
                            .shadow(color: .black.opacity(0.20), radius: 3, y: 2)
                        BundledImage(soffieMood.bundledHeadAssetName(for: .soffie))
                            .scaledToFit()
                            .frame(width: 44, height: 44)
                            .shadow(color: .black.opacity(0.20), radius: 3, y: 2)
                    }
                }

                // Live Together Duration Pill
                HStack(spacing: 4) {
                    Image(systemName: confirmedToday ? "heart.fill" : "heart.circle.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(th.accentInk)
                    Text(minutes > 0 ? "Bersama · \(minutes) mnt" : "Bersama ♡")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(th.accentInk)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(th.accent, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.45), lineWidth: 0.8))
                .shadow(color: th.accent.opacity(0.38), radius: 6, y: 2)
            }
        }
        .frame(width: 128, height: 122)
        .onAppear { syncAnimations() }
        .onChange(of: shouldAnimate) { _, _ in syncAnimations() }
    }

    private func syncAnimations() {
        if shouldAnimate {
            withAnimation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true)) {
                pulse = true
            }
            withAnimation(.easeOut(duration: 1.9).repeatForever(autoreverses: false)) {
                floatUp = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                pulse = false
                floatUp = false
            }
        }
    }

    private func emberHeart(x: CGFloat, size: CGFloat, delay: Double) -> some View {
        let th = ThemeEngine.shared
        return Image(systemName: "heart.fill")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(
                LinearGradient(
                    colors: [th.accent, th.secondaryAccent],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .offset(x: x, y: floatUp ? -28 : 4)
            .scaleEffect(floatUp ? 0.6 : 1.0)
            .opacity(floatUp ? 0.0 : 0.90)
            .animation(
                shouldAnimate ? .easeOut(duration: 1.9).repeatForever(autoreverses: false).delay(delay) : .default,
                value: floatUp
            )
    }
}

struct LivePersonMapPinView: View {
    let profile: CoupleProfile
    let displayName: String
    let mood: MoodExpression
    let batteryPct: Int
    let isCharging: Bool
    let destinationLabel: String?
    let etaMinutes: Int?
    let weatherSymbol: String?
    let weatherTemp: String?

    var body: some View {
        let th = ThemeEngine.shared
        let ringColor: Color = profile == .soffie ? th.accent : SemanticPalette.partnerSaveroBlue
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .fill(th.surface)
                    .frame(width: 52, height: 52)
                    .overlay {
                        BundledImage(mood.bundledHeadAssetName(for: profile))
                            .scaledToFit()
                            .frame(width: 46, height: 46)
                    }
                    .overlay(Circle().strokeBorder(ringColor, lineWidth: 2.3))
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 4)

                // Top-right Battery Micro Badge
                HStack(spacing: 1.5) {
                    if isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(SemanticPalette.success)
                    }
                    Text("\(batteryPct)%")
                        .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.76), in: Capsule())
                .offset(x: 24, y: -20)

                // Top-left Live Local Weather Micro Badge (Open-Meteo per partner!)
                if let weatherSymbol, let weatherTemp {
                    HStack(spacing: 2) {
                        Image(systemName: weatherSymbol)
                            .font(.system(size: 8, weight: .semibold))
                            .symbolRenderingMode(.multicolor)
                        Text(weatherTemp)
                            .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(th.ink)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(th.surface.opacity(0.95), in: Capsule())
                    .overlay(Capsule().strokeBorder(th.separator, lineWidth: 0.7))
                    .offset(x: -26, y: -20)
                }
            }

            VStack(spacing: 1) {
                Text(displayName)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(th.ink)
                if let dest = destinationLabel, !dest.isEmpty {
                    Text(etaMinutes.map { "→ \(dest) · \($0)m" } ?? "→ \(dest)")
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(th.accent)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(th.surface.opacity(0.94), in: Capsule())
            .overlay(Capsule().strokeBorder(th.separator, lineWidth: 0.75))
            .shadow(color: .black.opacity(0.16), radius: 3.5, y: 1.5)
        }
        .frame(width: 124, height: 88)
    }
}

struct PolaroidMemoryPinView: View {
    let pin: MemoryPin
    let photoURL: URL?
    let isSelected: Bool
    let zoomLOD: MapZoomLOD

    private var effectiveLOD: MapZoomLOD {
        isSelected ? .close : zoomLOD
    }

    private var organicTilt: Double {
        if isSelected || effectiveLOD != .close { return 0 }
        let h = abs(pin.id.hashValue)
        return Double(h % 11) - 5.0
    }

    var body: some View {
        switch effectiveLOD {
        case .far:
            // City-Wide Anti-Clutter Dot (visible from afar, zero poster crowding, zero remote decode!)
            ZStack {
                Circle()
                    .fill(pin.category.tintColor)
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 1.8))
                    .shadow(color: .black.opacity(0.24), radius: 3, y: 1.5)
                Image(systemName: pin.photos.isEmpty ? pin.category.systemImage : "photo.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 26, height: 26)

        case .medium:
            // Mid-Zoom Mini Polaroid Thumbnail (shows photo cue cleanly without cluttering title text)
            VStack(spacing: 0) {
                if let photoURL {
                    CachedRemoteImage(url: photoURL, maxPixelSize: 120) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        ZStack {
                            pin.category.tintColor.opacity(0.25)
                            Image(systemName: pin.category.systemImage)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(pin.category.tintColor)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .padding(2.5)
                    .padding(.bottom, 2)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.6)
                    )
                    .shadow(color: .black.opacity(0.24), radius: 4, y: 2)

                    PinPointerTriangle()
                        .fill(Color.white)
                        .frame(width: 7, height: 4)
                        .offset(y: -1)
                } else {
                    ZStack {
                        Circle()
                            .fill(pin.category.tintColor)
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 1.8))
                            .shadow(color: .black.opacity(0.22), radius: 3.5, y: 1.5)
                        Image(systemName: pin.category.systemImage)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(width: 36, height: 42)

        case .close:
            VStack(spacing: 0) {
                if let photoURL {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 3) {
                            CachedRemoteImage(url: photoURL, maxPixelSize: 180) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                ZStack {
                                    pin.category.tintColor.opacity(0.25)
                                    Image(systemName: pin.category.systemImage)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(pin.category.tintColor)
                                }
                            }
                            .frame(width: isSelected ? 54 : 38, height: isSelected ? 54 : 38)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                            Text(pin.title)
                                .font(.system(size: isSelected ? 8.2 : 7, weight: .semibold))
                                .foregroundStyle(Color(white: 0.14))
                                .lineLimit(1)
                                .frame(maxWidth: isSelected ? 54 : 38)
                        }
                        .padding(isSelected ? 4 : 3)
                        .padding(.bottom, 2)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? ThemeEngine.shared.accent : Color.black.opacity(0.10), lineWidth: isSelected ? 2 : 0.6)
                        )
                        .shadow(color: (isSelected ? ThemeEngine.shared.accent : .black).opacity(isSelected ? 0.42 : 0.28), radius: isSelected ? 10 : 5, y: 3)

                        if pin.photos.count > 1 {
                            Text("\(pin.photos.count)")
                                .font(.system(size: 8, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1.5)
                                .background(ThemeEngine.shared.accent, in: Capsule())
                                .overlay(Capsule().strokeBorder(.white, lineWidth: 1))
                                .offset(x: 5, y: -5)
                        }
                    }
                    .rotationEffect(.degrees(organicTilt))

                    PinPointerTriangle()
                        .fill(Color.white)
                        .frame(width: 9, height: 5)
                        .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                        .offset(y: -1)
                } else {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [pin.category.tintColor, pin.category.tintColor.opacity(0.76)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: isSelected ? 40 : 30, height: isSelected ? 40 : 30)
                            .overlay(Circle().strokeBorder(.white, lineWidth: isSelected ? 2.4 : 1.8))
                            .shadow(color: pin.category.tintColor.opacity(0.42), radius: 6, y: 2)

                        Image(systemName: pin.category.systemImage)
                            .font(.system(size: isSelected ? 15 : 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    PinPointerTriangle()
                        .fill(.white)
                        .frame(width: 8, height: 5)
                        .offset(y: -1)
                }
            }
            .scaleEffect(isSelected ? 1.10 : 1.0)
            .frame(width: isSelected ? 74 : 56, height: isSelected ? 84 : 66)
        }
    }
}

struct DroppedPlacePinView: View {
    let place: MapPlaceResult

    var body: some View {
        let th = ThemeEngine.shared
        VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(th.accent)
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.4))
                    .shadow(color: th.accent.opacity(0.45), radius: 8, y: 3)

                Image(systemName: place.source == .droppedPin ? "mappin" : "sparkles")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(th.accentInk)
            }

            PinPointerTriangle()
                .fill(th.accent)
                .frame(width: 10, height: 6)
                .offset(y: -2)

            Text(place.name)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(th.ink)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(th.surface.opacity(0.95), in: Capsule())
                .overlay(Capsule().strokeBorder(th.separator, lineWidth: 0.75))
                .shadow(color: .black.opacity(0.18), radius: 3.5, y: 1.5)
        }
        .frame(width: 136, height: 68)
    }
}

private struct PinPointerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

struct ZenlyRouteEndpointView: View {
    let isStart: Bool
    let label: String

    var body: some View {
        let bgColor: Color = isStart ? SemanticPalette.partnerSaveroBlue : ThemeEngine.shared.accent
        VStack(spacing: 0) {
            Text(label)
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(bgColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.white.opacity(0.65), lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.28), radius: 6, y: 3)

            PinPointerTriangle()
                .fill(bgColor)
                .frame(width: 10, height: 6)
                .offset(y: -1)

            Circle()
                .fill(bgColor)
                .frame(width: 12, height: 12)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .padding(.top, 2)
        }
        .frame(width: 112, height: 52)
    }
}

struct ZenlyRouteEtaPillView: View {
    let etaMinutes: Int
    let trafficLevel: RouteTrafficLevel
    let isSelected: Bool

    private var trafficDotColor: Color {
        switch trafficLevel {
        case .smooth: return SemanticPalette.trafficSmooth
        case .moderate: return SemanticPalette.trafficModerate
        case .heavy: return SemanticPalette.trafficHeavy
        }
    }

    var body: some View {
        let th = ThemeEngine.shared
        HStack(spacing: 4) {
            Circle()
                .fill(isSelected ? .white.opacity(0.92) : trafficDotColor)
                .frame(width: 6, height: 6)
            Text(SmartLocationEngine.formatDurationMinutes(etaMinutes))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(isSelected ? .white : th.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            isSelected
                ? SemanticPalette.partnerSaveroBlue
                : th.surface.opacity(0.94),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected ? .white.opacity(0.28) : th.ink.opacity(0.10),
                    lineWidth: 0.75
                )
        )
        .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
    }
}

// MARK: - 4. Hosting MKAnnotationView Wrapper

private final class SwiftUIHostingAnnotationView: MKAnnotationView {
    private var hostController: UIHostingController<AnyView>?

    func configure<Content: View>(rootView: Content, size: CGSize, centerOffset: CGPoint) {
        frame = CGRect(origin: .zero, size: size)
        self.centerOffset = centerOffset
        backgroundColor = .clear

        let wrapped = AnyView(rootView)
        if let hc = hostController {
            hc.rootView = wrapped
            hc.view.frame = bounds
        } else {
            let hc = UIHostingController(rootView: wrapped)
            hc.view.backgroundColor = .clear
            hc.view.frame = bounds
            hc.view.isUserInteractionEnabled = false
            addSubview(hc.view)
            hostController = hc
        }
    }
}

// MARK: - 5. Unified Native Map 2.0 Interactive 3D MKMapView Representable

enum MapLayerMode: Int, CaseIterable, Identifiable {
    case all = 0
    case live = 1
    case memories = 2
    case landmarks = 3

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .all: return AppStrings.t("Semua", en: "All")
        case .live: return "Live"
        case .memories: return AppStrings.memories
        case .landmarks: return "Landmark"
        }
    }
}

struct ZenlyInteractiveMapView: UIViewRepresentable {
    let layerMode: MapLayerMode
    let mapStyleIndex: Int // 0=Standard 3D, 1=Hybrid Satellite 3D, 2=Imagery Satellite 3D
    let is3DMode: Bool
    let solarPhase: SolarPhase
    let fogDisplayMode: MapFogDisplayMode
    let isRouteFocusMode: Bool
    let isTimelineActive: Bool
    let fogCells: [VisitedFogCell]
    let liveLocations: [CoupleProfile: LiveLocationRecord]
    let weatherByProfile: [CoupleProfile: MapWeatherSnapshot]
    let activeProfile: CoupleProfile
    let partnerDisplayName: String
    let moods: [CoupleProfile: MoodExpression]
    let isTogetherNow: Bool
    let togetherMinutes: Int
    let togetherMidpoint: CLLocationCoordinate2D?
    let isMeetingConfirmedToday: Bool
    let routesByProfile: [CoupleProfile: RouteSnapshot]
    let activeOtwTrailsByProfile: [CoupleProfile: [CLLocationCoordinate2D]]
    let selectedHistoryTrip: OtwTripRecord?
    let previewRoutes: [RouteSnapshot]
    let selectedPreviewRouteIndex: Int
    let routeDestinationCoord: CLLocationCoordinate2D?
    let routeDestinationLabel: String?
    let routeDestinationIsPartner: Bool
    let memoryPins: [MemoryPin]
    let resolvedPhotoURLs: [String: URL]
    let selectedPinId: String?
    let landmarks: [KnownPlace]
    let selectedLandmarkId: String?
    let selectedProfile: CoupleProfile?
    let droppedOrSelectedPlace: MapPlaceResult?
    let replayCompletedCoords: [CLLocationCoordinate2D]
    let replayRemainingCoords: [CLLocationCoordinate2D]
    let cameraTargetRegion: MKCoordinateRegion?
    let cameraCommandToken: Int
    let camera3DCommand: Map3DCameraCommand?
    let routeCameraCoords: [CLLocationCoordinate2D]
    let routeCameraBottomPadding: CGFloat
    let routeCameraToken: Int

    let onSelectMemoryPin: (MemoryPin) -> Void
    let onSelectLandmark: (KnownPlace) -> Void
    let onSelectLivePerson: (CoupleProfile) -> Void
    let onSelectPreviewRouteIndex: (Int) -> Void
    let onSelectNativePOI: (String, CLLocationCoordinate2D) -> Void
    let onLongPressCoordinate: (CLLocationCoordinate2D) -> Void
    let onTapEmptyMap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        map.delegate = context.coordinator
        map.showsCompass = false // Cleaner HUD; pitch/north reset handled cleanly via controls
        map.showsScale = false
        map.isRotateEnabled = true
        map.isPitchEnabled = true
        map.selectableMapFeatures = [.pointsOfInterest]

        applyMapConfiguration(to: map, styleIndex: mapStyleIndex, is3D: is3DMode)
        map.overrideUserInterfaceStyle = solarPhase.prefersDarkMap ? .dark : .light

        let initialCenter: CLLocationCoordinate2D = {
            if let r = cameraTargetRegion { return r.center }
            let coords = CoupleProfile.allCases.compactMap { p -> CLLocationCoordinate2D? in
                guard let rec = liveLocations[p], !(rec.ghostMode && p != activeProfile) else { return nil }
                return CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)
            }
            if coords.count == 2 {
                return CLLocationCoordinate2D(
                    latitude: (coords[0].latitude + coords[1].latitude) * 0.5,
                    longitude: (coords[0].longitude + coords[1].longitude) * 0.5
                )
            }
            return coords.first ?? CLLocationCoordinate2D(latitude: -7.0150, longitude: 110.4200)
        }()
        let initialCamera = MKMapCamera(
            lookingAtCenter: initialCenter,
            fromDistance: 5200,
            pitch: is3DMode ? 36 : 0,
            heading: 0
        )
        map.setCamera(initialCamera, animated: false)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleBackgroundTap(_:)))
        tap.cancelsTouchesInView = false
        map.addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.48
        map.addGestureRecognizer(longPress)

        return map
    }

    private func applyMapConfiguration(to map: MKMapView, styleIndex: Int, is3D: Bool) {
        let elevation: MKMapConfiguration.ElevationStyle = is3D ? .realistic : .flat
        switch styleIndex {
        case 1:
            let cfg = MKHybridMapConfiguration(elevationStyle: elevation)
            cfg.pointOfInterestFilter = .includingAll
            map.preferredConfiguration = cfg
        case 2:
            let cfg = MKImageryMapConfiguration(elevationStyle: elevation)
            map.preferredConfiguration = cfg
        default:
            let cfg = MKStandardMapConfiguration(elevationStyle: elevation, emphasisStyle: .default)
            cfg.pointOfInterestFilter = .includingAll
            cfg.showsTraffic = isRouteFocusMode
            map.preferredConfiguration = cfg
        }
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
        let isLightMap = !solarPhase.prefersDarkMap

        // 1. Map Configuration (3D Realistic Elevation + Style + Traffic during OTW)
        let configSig = "\(mapStyleIndex)|\(is3DMode)|\(isRouteFocusMode)"
        if context.coordinator.lastConfigSignature != configSig {
            let was3D = context.coordinator.lastIs3DMode
            context.coordinator.lastConfigSignature = configSig
            context.coordinator.lastIs3DMode = is3DMode
            applyMapConfiguration(to: map, styleIndex: mapStyleIndex, is3D: is3DMode)

            if was3D != is3DMode {
                let cam = map.camera.copy() as? MKMapCamera ?? MKMapCamera()
                cam.pitch = is3DMode ? 38 : 0
                map.setCamera(cam, animated: true)
            }
        }

        // 2. Real-Time Solar Interface Style (Night -> Dark Map, Dawn/Day/Dusk -> Light Map)
        let targetUIStyle: UIUserInterfaceStyle = solarPhase.prefersDarkMap ? .dark : .light
        if map.overrideUserInterfaceStyle != targetUIStyle {
            map.overrideUserInterfaceStyle = targetUIStyle
        }

        // 3. Camera Commands (Priority: Cinematic 3D Camera -> Route Framing -> Region Framing)
        if let cam3D = camera3DCommand, context.coordinator.last3DCameraToken != cam3D.token {
            context.coordinator.last3DCameraToken = cam3D.token
            let cam = MKMapCamera(
                lookingAtCenter: cam3D.coordinate,
                fromDistance: cam3D.distance,
                pitch: is3DMode ? cam3D.pitch : 0,
                heading: cam3D.heading
            )
            map.setCamera(cam, animated: true)
        } else if routeCameraCoords.count >= 2, context.coordinator.lastRouteCameraToken != routeCameraToken {
            context.coordinator.lastRouteCameraToken = routeCameraToken
            var minX = Double.greatestFiniteMagnitude
            var maxX = -Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude
            var maxY = -Double.greatestFiniteMagnitude
            for c in routeCameraCoords {
                let p = MKMapPoint(c)
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            let minSpan = 900.0 * MKMapPointsPerMeterAtLatitude(-7.0)
            let w = max(maxX - minX, minSpan)
            let h = max(maxY - minY, minSpan)
            let cx = (minX + maxX) * 0.5
            let cy = (minY + maxY) * 0.5
            let rect = MKMapRect(x: cx - w * 0.5, y: cy - h * 0.5, width: w, height: h)
            map.setVisibleMapRect(
                rect,
                edgePadding: UIEdgeInsets(top: 112, left: 46, bottom: routeCameraBottomPadding, right: 46),
                animated: true
            )
        } else if let region = cameraTargetRegion, context.coordinator.lastCameraToken != cameraCommandToken {
            context.coordinator.lastCameraToken = cameraCommandToken
            map.setRegion(region, animated: true)
        }

        // 4. Overlays (Fog-of-War, Heatmap, Love Aura Halo, GPS Accuracy Circle, Routes, Progressive Replay)
        let shouldShowFogOverlay = !isRouteFocusMode && fogDisplayMode != .clean
        let selProfileAccSig: String = {
            guard let sp = selectedProfile, let rec = liveLocations[sp] else { return "none" }
            return "\(sp.rawValue):\(String(format: "%.5f,%.5f", rec.lat, rec.lng)):\(Int(rec.horizontalAccuracy ?? 28))"
        }()
        let auraSig = isTogetherNow ? (togetherMidpoint.map { String(format: "%.4f,%.4f", $0.latitude, $0.longitude) } ?? "none") : "off"
        let fogFingerprint = "\(shouldShowFogOverlay)|\(fogDisplayMode.rawValue)|\(solarPhase.rawValue)|\(fogCells.count)|\(fogCells.first?.cellKey ?? "")|\(fogCells.first?.visitCount ?? 0)|\(liveLocations.count)|acc:\(selProfileAccSig)|aura:\(auraSig)"
        let previewFingerprint = previewRoutes.enumerated().map { "\($0.offset):\($0.element.id):\($0.element.polylineCoordinates.count)" }.joined(separator: ",") + "|sel:\(selectedPreviewRouteIndex)|focus:\(isRouteFocusMode)"
        let trailSig = activeOtwTrailsByProfile.map { "\($0.key.rawValue):\($0.value.count)" }.sorted().joined(separator: ",")
        let histSig = selectedHistoryTrip.map { "\($0.id.uuidString):\($0.routePoints.count)" } ?? "none"
        let routeFingerprint = routesByProfile.map { "\($0.key.rawValue):\($0.value.destinationLabel):\($0.value.mode.rawValue):\($0.value.polylineCoordinates.count)" }.sorted().joined(separator: ";") + "|rp:\(replayCompletedCoords.count)/\(replayRemainingCoords.count)|tr:\(trailSig)|ht:\(histSig)|\(previewFingerprint)"

        if context.coordinator.lastOverlayFingerprint != "\(fogFingerprint)#\(routeFingerprint)" {
            context.coordinator.lastOverlayFingerprint = "\(fogFingerprint)#\(routeFingerprint)"
            map.removeOverlays(map.overlays)

            // Layer A (.aboveRoads): Solar Fog & Thermal Heatmap sit UNDER street names & routes
            if shouldShowFogOverlay {
                var liveCoords: [CLLocationCoordinate2D] = []
                for (p, rec) in liveLocations where !(rec.ghostMode && p != activeProfile) {
                    liveCoords.append(CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng))
                }
                let fog = FogOfWarOverlay(
                    cells: fogCells,
                    liveCoordinates: liveCoords,
                    solarPhase: solarPhase,
                    showFogVeil: fogDisplayMode == .fogAndHeat,
                    showHeatmapGlow: true
                )
                map.addOverlay(fog, level: .aboveRoads)
            }

            // Warm Concentric Love Aura Halo on Map when Couple is Together
            if isTogetherNow && !isRouteFocusMode, let mid = togetherMidpoint {
                let outer = StyledAccuracyCircle(center: mid, radius: 130)
                outer.isLoveAuraHalo = true
                map.addOverlay(outer, level: .aboveRoads)
            }

            // Translucent GPS Accuracy Halo around Focused Profile
            if let sp = selectedProfile, let rec = liveLocations[sp], !(rec.ghostMode && sp != activeProfile) {
                let accRadius = max(22.0, min(140.0, rec.horizontalAccuracy ?? 32.0))
                let circle = StyledAccuracyCircle(
                    center: CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng),
                    radius: accRadius
                )
                circle.isPartnerPink = (sp == .soffie)
                map.addOverlay(circle, level: .aboveRoads)
            }

            // Layer B (.aboveLabels): Routes & Progressive Replay Trail draw crisp ON TOP
            if !previewRoutes.isEmpty {
                for (idx, route) in previewRoutes.enumerated() where idx != selectedPreviewRouteIndex && route.polylineCoordinates.count >= 2 {
                    var coords = route.polylineCoordinates
                    let poly = StyledRoutePolyline(coordinates: &coords, count: coords.count)
                    poly.routeKind = "alternate"
                    poly.isLightMap = isLightMap
                    map.addOverlay(poly, level: .aboveLabels)
                }
                let safeIdx = previewRoutes.indices.contains(selectedPreviewRouteIndex) ? selectedPreviewRouteIndex : 0
                if previewRoutes.indices.contains(safeIdx), previewRoutes[safeIdx].polylineCoordinates.count >= 2 {
                    let route = previewRoutes[safeIdx]
                    var coords = route.polylineCoordinates
                    let poly = StyledRoutePolyline(coordinates: &coords, count: coords.count)
                    poly.routeKind = route.mode == .walk ? "walk" : (activeProfile == .soffie ? "soffie" : "savero")
                    poly.isLightMap = isLightMap
                    map.addOverlay(poly, level: .aboveLabels)
                }
            } else if layerMode == .all || layerMode == .live || isRouteFocusMode {
                for (profile, route) in routesByProfile where route.polylineCoordinates.count >= 2 {
                    var coords = route.polylineCoordinates
                    let poly = StyledRoutePolyline(coordinates: &coords, count: coords.count)
                    poly.routeKind = route.mode == .walk ? "walk" : (profile == .soffie ? "soffie" : "savero")
                    poly.isLightMap = isLightMap
                    map.addOverlay(poly, level: .aboveLabels)
                }
            }

            // Actual recorded GPS breadcrumb trail taken by Savero / Soffie while OTW!
            for (profile, trailCoords) in activeOtwTrailsByProfile where trailCoords.count >= 2 {
                var coords = trailCoords
                let poly = StyledRoutePolyline(coordinates: &coords, count: coords.count)
                poly.routeKind = profile == .soffie ? "trailSoffie" : "trailSavero"
                poly.isLightMap = isLightMap
                map.addOverlay(poly, level: .aboveLabels)
            }

            // Selected Past OTW Trip History Route!
            if let trip = selectedHistoryTrip {
                var coords = trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                if coords.count < 2 {
                    coords = [
                        CLLocationCoordinate2D(latitude: trip.originLat, longitude: trip.originLng),
                        CLLocationCoordinate2D(latitude: trip.destinationLat, longitude: trip.destinationLng)
                    ]
                }
                let poly = StyledRoutePolyline(coordinates: &coords, count: coords.count)
                poly.routeKind = "historyTrip"
                poly.isLightMap = isLightMap
                map.addOverlay(poly, level: .aboveLabels)
            }

            // Progressive 3D Putar Jejak Trail (Ahead dashed + Completed vivid solid!)
            if replayRemainingCoords.count >= 2 {
                var coords = replayRemainingCoords
                let poly = StyledRoutePolyline(coordinates: &coords, count: coords.count)
                poly.routeKind = "replayRemaining"
                poly.isLightMap = isLightMap
                map.addOverlay(poly, level: .aboveLabels)
            }
            if replayCompletedCoords.count >= 2 {
                var coords = replayCompletedCoords
                let poly = StyledRoutePolyline(coordinates: &coords, count: coords.count)
                poly.routeKind = "replay"
                poly.isLightMap = isLightMap
                map.addOverlay(poly, level: .aboveLabels)
            }
        }

        // 5. Incremental Annotations Diff with 3-Tier Zoom LOD (Uncluttered dots when far, full Polaroids & 3D Landmarks when zoomed in!)
        let currentLOD = MapZoomLOD.resolve(latitudeDelta: map.region.span.latitudeDelta)
        context.coordinator.currentZoomLOD = currentLOD

        let showLive = isRouteFocusMode || layerMode == .all || layerMode == .live
        let showMem = !isRouteFocusMode && (layerMode == .all || layerMode == .memories)
        let showLand = !isRouteFocusMode && (layerMode == .all || layerMode == .landmarks)
        let weatherSig = weatherByProfile.map { "\($0.key.rawValue):\($0.value.roundedTempText):\($0.value.symbolName)" }.sorted().joined(separator: ",")
        let dropSig = droppedOrSelectedPlace.map { "\($0.id):\($0.name)" } ?? "none"
        let histAnnSig = selectedHistoryTrip?.id.uuidString ?? "none"

        let annFingerprint = [
            "LOD:\(currentLOD.rawValue)",
            "F:\(isRouteFocusMode):\(selectedPreviewRouteIndex):\(previewRoutes.map(\.id).joined(separator: ","))",
            "D:\(routeDestinationLabel ?? ""):\(routeDestinationIsPartner):\(routeDestinationCoord.map { String(format: "%.4f,%.4f", $0.latitude, $0.longitude) } ?? "")",
            "L:\(showLive):\(isTogetherNow):\(togetherMinutes):\(isMeetingConfirmedToday):\(isTimelineActive)",
            liveLocations.map { "\($0.key.rawValue):\(String(format: "%.5f,%.5f", $0.value.lat, $0.value.lng)):\($0.value.batteryPct):\($0.value.ghostMode):\($0.value.destinationLabel ?? ""):\($0.value.etaMinutes ?? 0)" }.sorted().joined(separator: ","),
            "W:\(weatherSig)",
            "M:\(showMem):\(memoryPins.count):\(selectedPinId ?? ""):\(resolvedPhotoURLs.count):\(memoryPins.map { "\($0.id)-\($0.photos.count)-\($0.title)" }.joined(separator: ","))",
            "K:\(showLand):\(landmarks.count):\(selectedLandmarkId ?? ""):\(solarPhase.areBuildingLightsOn)",
            "P:\(dropSig)",
            "H:\(histAnnSig)"
        ].joined(separator: "|")

        if context.coordinator.lastAnnotationFingerprint != annFingerprint {
            context.coordinator.lastAnnotationFingerprint = annFingerprint
            syncAnnotations(
                on: map,
                coordinator: context.coordinator,
                showLive: showLive,
                showMem: showMem,
                showLand: showLand
            )
        }
    }

    private func syncAnnotations(
        on map: MKMapView,
        coordinator: Coordinator,
        showLive: Bool,
        showMem: Bool,
        showLand: Bool
    ) {
        let existingCustom = map.annotations.compactMap { $0 as? ZenlyMapAnnotation }
        let existingById = Dictionary(existingCustom.map { ($0.stableId, $0) }, uniquingKeysWith: { first, _ in first })

        var desiredIds: Set<String> = []
        var toAdd: [ZenlyMapAnnotation] = []

        func upsert(
            id: String,
            coordinate: CLLocationCoordinate2D,
            title: String?,
            kind: ZenlyMapAnnotation.Kind,
            sig: String,
            smoothGlide: Bool = false
        ) {
            guard !desiredIds.contains(id) else { return }
            desiredIds.insert(id)
            if let existing = existingById[id] {
                if smoothGlide {
                    let prev = existing.coordinate
                    let jumpDist = CLLocation(latitude: prev.latitude, longitude: prev.longitude)
                        .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
                    if jumpDist > 1.5 && jumpDist < 5000 {
                        UIView.animate(withDuration: 0.95, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                            existing.coordinate = coordinate
                        }
                    } else if jumpDist >= 5000 {
                        existing.coordinate = coordinate
                    }
                } else if abs(existing.coordinate.latitude - coordinate.latitude) > 0.00001 || abs(existing.coordinate.longitude - coordinate.longitude) > 0.00001 {
                    existing.coordinate = coordinate
                }

                // Only reconfigure view if its visual signature actually changed (ZERO redundant UIHostingController rebuilds!)
                if existing.renderSignature != sig {
                    existing.title = title
                    existing.kind = kind
                    existing.renderSignature = sig
                    if let view = map.view(for: existing) {
                        coordinator.configureAnnotationView(view, for: existing)
                    }
                }
            } else {
                toAdd.append(ZenlyMapAnnotation(
                    stableId: id,
                    coordinate: coordinate,
                    title: title,
                    kind: kind,
                    renderSignature: sig
                ))
            }
        }

        let zoomLOD = coordinator.currentZoomLOD

        if showLand {
            let nightLit = solarPhase.areBuildingLightsOn
            let isLightTheme = ThemeEngine.shared.isLight
            for place in landmarks {
                let isSel = selectedLandmarkId == place.id
                let sig = "land|\(zoomLOD.rawValue)|\(place.label)|\(place.resolvedIconName)|\(isSel)|\(nightLit)|\(isLightTheme)"
                upsert(
                    id: "land-\(place.id)",
                    coordinate: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lng),
                    title: place.label,
                    kind: .landmark(place: place, isSelected: isSel, isNightLit: nightLit, zoomLOD: zoomLOD),
                    sig: sig
                )
            }
        }

        if showMem {
            for pin in memoryPins {
                let firstURL = pin.photos.first.flatMap { resolvedPhotoURLs[$0] ?? URL(string: $0) }
                let isSel = selectedPinId == pin.id
                let sig = "pin|\(zoomLOD.rawValue)|\(pin.title)|\(pin.photos.count)|\(firstURL?.absoluteString ?? "")|\(isSel)"
                upsert(
                    id: "pin-\(pin.id)",
                    coordinate: CLLocationCoordinate2D(latitude: pin.lat, longitude: pin.lng),
                    title: pin.title,
                    kind: .memoryPin(pin: pin, photoURL: firstURL, isSelected: isSel, zoomLOD: zoomLOD),
                    sig: sig
                )
            }
        }

        if let place = droppedOrSelectedPlace, !isRouteFocusMode {
            upsert(
                id: "dropped-place-\(place.id)",
                coordinate: place.coordinate,
                title: place.name,
                kind: .droppedPlace(place: place),
                sig: "drop|\(place.name)"
            )
        }

        if showLive {
            if isTogetherNow && !isRouteFocusMode, let mid = togetherMidpoint {
                let sMood = moods[.savero] ?? .bahagia
                let fMood = moods[.soffie] ?? .rindu
                upsert(
                    id: "couple-together-pod",
                    coordinate: mid,
                    title: "Savero & Soffie",
                    kind: .togetherPod(
                        minutes: togetherMinutes,
                        confirmedToday: isMeetingConfirmedToday,
                        saveroMood: sMood,
                        soffieMood: fMood,
                        isTimelineActive: isTimelineActive
                    ),
                    sig: "tog|\(togetherMinutes)|\(isMeetingConfirmedToday)|\(sMood.rawValue)|\(fMood.rawValue)|\(isTimelineActive)"
                )
            } else {
                for profile in CoupleProfile.allCases {
                    guard let rec = liveLocations[profile], !(rec.ghostMode && profile != activeProfile) else { continue }
                    if isRouteFocusMode && !routeDestinationIsPartner && profile != activeProfile {
                        continue
                    }
                    let name = profile == activeProfile.partner ? partnerDisplayName : profile.rawValue
                    let newCoord = CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng)
                    let destLbl = isRouteFocusMode ? nil : rec.destinationLabel
                    let etaMin = isRouteFocusMode ? nil : rec.etaMinutes
                    let moodVal = moods[profile] ?? .bahagia
                    let wSnap = weatherByProfile[profile]
                    let sig = "live|\(name)|\(moodVal.rawValue)|\(rec.batteryPct)|\(rec.isCharging)|\(destLbl ?? "")|\(etaMin ?? -1)|\(wSnap?.symbolName ?? "")|\(wSnap?.roundedTempText ?? "")"
                    upsert(
                        id: "live-\(profile.rawValue)",
                        coordinate: newCoord,
                        title: name,
                        kind: .livePerson(
                            profile: profile,
                            displayName: name,
                            mood: moodVal,
                            batteryPct: rec.batteryPct,
                            isCharging: rec.isCharging,
                            destinationLabel: destLbl,
                            etaMinutes: etaMin,
                            weatherSymbol: wSnap?.symbolName,
                            weatherTemp: wSnap?.roundedTempText
                        ),
                        sig: sig,
                        smoothGlide: true
                    )
                }
            }
        }

        if let trip = selectedHistoryTrip {
            let startLabel = trip.originLabel.isEmpty ? AppStrings.t("Berangkat", en: "Start") : String(trip.originLabel.prefix(15))
            let endLabel = "\(String(trip.destinationLabel.prefix(12))) · \(trip.formattedDuration)"
            upsert(
                id: "hist-start-\(trip.id.uuidString)",
                coordinate: CLLocationCoordinate2D(latitude: trip.originLat, longitude: trip.originLng),
                title: startLabel,
                kind: .routeEndpoint(isStart: true, label: startLabel),
                sig: "hs|\(startLabel)"
            )
            upsert(
                id: "hist-end-\(trip.id.uuidString)",
                coordinate: CLLocationCoordinate2D(latitude: trip.destinationLat, longitude: trip.destinationLng),
                title: endLabel,
                kind: .routeEndpoint(isStart: false, label: endLabel),
                sig: "he|\(endLabel)"
            )
        }

        if isRouteFocusMode, !routeDestinationIsPartner, let destCoord = routeDestinationCoord {
            let lbl = (routeDestinationLabel?.isEmpty == false) ? (routeDestinationLabel ?? "Tujuan") : AppStrings.t("Tujuan", en: "End")
            let clipped = String(lbl.prefix(16))
            upsert(
                id: "route-end-pin",
                coordinate: destCoord,
                title: clipped,
                kind: .routeEndpoint(isStart: false, label: clipped),
                sig: "re|\(clipped)"
            )
        }

        if !previewRoutes.isEmpty {
            let ratios: [Double] = [0.50, 0.34, 0.66]
            for (idx, route) in previewRoutes.enumerated() where route.polylineCoordinates.count >= 2 {
                let ratio = ratios[min(idx, ratios.count - 1)]
                let coordIdx = min(
                    route.polylineCoordinates.count - 1,
                    max(1, Int(Double(route.polylineCoordinates.count - 1) * ratio))
                )
                let pillCoord = route.polylineCoordinates[coordIdx]
                let isSel = idx == selectedPreviewRouteIndex
                upsert(
                    id: "route-eta-\(idx)",
                    coordinate: pillCoord,
                    title: nil,
                    kind: .routeEtaPill(
                        routeIndex: idx,
                        etaMinutes: route.etaMinutes,
                        trafficLevel: route.trafficLevel,
                        isSelected: isSel
                    ),
                    sig: "eta|\(route.etaMinutes)|\(route.trafficLevel.rawValue)|\(isSel)"
                )
            }
        }

        let stale = existingCustom.filter { !desiredIds.contains($0.stableId) }
        if !stale.isEmpty {
            map.removeAnnotations(stale)
        }
        if !toAdd.isEmpty {
            map.addAnnotations(toAdd)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: ZenlyInteractiveMapView
        var lastConfigSignature: String = ""
        var lastIs3DMode: Bool = true
        var lastCameraToken: Int = -1
        var last3DCameraToken: Int = -1
        var lastRouteCameraToken: Int = -1
        var lastOverlayFingerprint: String = ""
        var lastAnnotationFingerprint: String = ""
        var lastAnnotationSelectTime: Date = .distantPast
        var currentZoomLOD: MapZoomLOD = .medium

        init(parent: ZenlyInteractiveMapView) {
            self.parent = parent
        }

        nonisolated func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            MainActor.assumeIsolated {
                let nextLOD = MapZoomLOD.resolve(latitudeDelta: mapView.region.span.latitudeDelta)
                guard nextLOD != currentZoomLOD else { return }
                currentZoomLOD = nextLOD

                // Only update existing landmark & memory annotations in-place when crossing a zoom threshold (zero pan lag!)
                for case let custom as ZenlyMapAnnotation in mapView.annotations {
                    switch custom.kind {
                    case let .memoryPin(pin, photoURL, isSelected, _):
                        custom.kind = .memoryPin(pin: pin, photoURL: photoURL, isSelected: isSelected, zoomLOD: nextLOD)
                        custom.renderSignature = "pin|\(nextLOD.rawValue)|\(pin.title)|\(pin.photos.count)|\(photoURL?.absoluteString ?? "")|\(isSelected)"
                        if let view = mapView.view(for: custom) {
                            configureAnnotationView(view, for: custom)
                        }
                    case let .landmark(place, isSelected, isNightLit, _):
                        custom.kind = .landmark(place: place, isSelected: isSelected, isNightLit: isNightLit, zoomLOD: nextLOD)
                        custom.renderSignature = "land|\(nextLOD.rawValue)|\(place.label)|\(place.resolvedIconName)|\(isSelected)|\(isNightLit)|\(ThemeEngine.shared.isLight)"
                        if let view = mapView.view(for: custom) {
                            configureAnnotationView(view, for: custom)
                        }
                    default:
                        break
                    }
                }
            }
        }

        @MainActor
        @objc func handleBackgroundTap(_ gesture: UITapGestureRecognizer) {
            guard let map = gesture.view as? MKMapView else { return }
            if Date().timeIntervalSince(lastAnnotationSelectTime) < 0.18 { return }
            let pt = gesture.location(in: map)
            if let hit = map.hitTest(pt, with: nil), hit is MKAnnotationView || hit.superview is MKAnnotationView {
                return
            }
            parent.onTapEmptyMap()
        }

        @MainActor
        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let map = gesture.view as? MKMapView else { return }
            let pt = gesture.location(in: map)
            let coord = map.convert(pt, toCoordinateFrom: map)
            Haptics.medium()
            parent.onLongPressCoordinate(coord)
        }

        @MainActor
        func configureAnnotationView(_ view: MKAnnotationView, for custom: ZenlyMapAnnotation) {
            view.annotation = custom
            view.canShowCallout = false

            if case let .landmark(place, isSelected, isNightLit, zoomLOD) = custom.kind {
                let effectiveLOD: MapZoomLOD = isSelected ? .close : zoomLOD
                view.displayPriority = .required
                view.zPriority = isSelected ? MKAnnotationViewZPriority(rawValue: 840) : MKAnnotationViewZPriority(rawValue: 560)
                view.image = LandmarkSnapshotCache.shared.image(
                    for: place,
                    isSelected: isSelected,
                    isNightLit: isNightLit,
                    zoomLOD: effectiveLOD
                )
                switch effectiveLOD {
                case .far:
                    view.centerOffset = .zero
                case .medium:
                    view.centerOffset = CGPoint(x: 0, y: -4)
                case .close:
                    view.centerOffset = CGPoint(x: 0, y: isSelected ? -30 : -24)
                }
                return
            }

            guard let host = view as? SwiftUIHostingAnnotationView else { return }
            switch custom.kind {
            case let .togetherPod(minutes, confirmedToday, saveroMood, soffieMood, isTimelineActive):
                host.displayPriority = .required
                host.zPriority = .max
                host.configure(
                    rootView: ZenlyLoveAuraPodView(
                        minutes: minutes,
                        confirmedToday: confirmedToday,
                        saveroMood: saveroMood,
                        soffieMood: soffieMood,
                        isTimelineActive: isTimelineActive
                    ),
                    size: CGSize(width: 128, height: 122),
                    centerOffset: CGPoint(x: 0, y: -12)
                )

            case let .livePerson(profile, displayName, mood, batteryPct, isCharging, destinationLabel, etaMinutes, weatherSymbol, weatherTemp):
                host.displayPriority = .required
                host.zPriority = MKAnnotationViewZPriority(rawValue: 920)
                host.configure(
                    rootView: LivePersonMapPinView(
                        profile: profile,
                        displayName: displayName,
                        mood: mood,
                        batteryPct: batteryPct,
                        isCharging: isCharging,
                        destinationLabel: destinationLabel,
                        etaMinutes: etaMinutes,
                        weatherSymbol: weatherSymbol,
                        weatherTemp: weatherTemp
                    ),
                    size: CGSize(width: 124, height: 88),
                    centerOffset: CGPoint(x: 0, y: -18)
                )

            case let .memoryPin(pin, photoURL, isSelected, zoomLOD):
                let effectiveLOD: MapZoomLOD = isSelected ? .close : zoomLOD
                host.displayPriority = .required
                host.zPriority = isSelected ? MKAnnotationViewZPriority(rawValue: 860) : MKAnnotationViewZPriority(rawValue: 680)
                let pinSize: CGSize
                let pinOffset: CGPoint
                switch effectiveLOD {
                case .far:
                    pinSize = CGSize(width: 26, height: 26)
                    pinOffset = .zero
                case .medium:
                    pinSize = CGSize(width: 36, height: 42)
                    pinOffset = CGPoint(x: 0, y: -16)
                case .close:
                    pinSize = isSelected ? CGSize(width: 74, height: 84) : CGSize(width: 56, height: 66)
                    pinOffset = CGPoint(x: 0, y: isSelected ? -34 : -26)
                }
                host.configure(
                    rootView: PolaroidMemoryPinView(
                        pin: pin,
                        photoURL: photoURL,
                        isSelected: isSelected,
                        zoomLOD: effectiveLOD
                    ),
                    size: pinSize,
                    centerOffset: pinOffset
                )

            case .landmark:
                break

            case let .droppedPlace(place):
                host.displayPriority = .required
                host.zPriority = MKAnnotationViewZPriority(rawValue: 900)
                host.configure(
                    rootView: DroppedPlacePinView(place: place),
                    size: CGSize(width: 136, height: 68),
                    centerOffset: CGPoint(x: 0, y: -22)
                )

            case let .routeEndpoint(isStart, label):
                host.displayPriority = .required
                host.zPriority = MKAnnotationViewZPriority(rawValue: 940)
                host.configure(
                    rootView: ZenlyRouteEndpointView(isStart: isStart, label: label),
                    size: CGSize(width: 112, height: 52),
                    centerOffset: CGPoint(x: 0, y: -20)
                )

            case let .routeEtaPill(_, etaMinutes, trafficLevel, isSelected):
                host.displayPriority = .required
                host.zPriority = isSelected ? MKAnnotationViewZPriority(rawValue: 960) : MKAnnotationViewZPriority(rawValue: 880)
                host.configure(
                    rootView: ZenlyRouteEtaPillView(
                        etaMinutes: etaMinutes,
                        trafficLevel: trafficLevel,
                        isSelected: isSelected
                    ),
                    size: CGSize(width: 82, height: 28),
                    centerOffset: .zero
                )
            }
        }

        nonisolated func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let fog = overlay as? FogOfWarOverlay {
                return FogOfWarOverlayRenderer(overlay: fog)
            }
            if let acc = overlay as? StyledAccuracyCircle {
                let renderer = MKCircleRenderer(circle: acc)
                if acc.isLoveAuraHalo {
                    let warm = UIColor(red: 1.0, green: 0.34, blue: 0.52, alpha: 1.0)
                    renderer.fillColor = warm.withAlphaComponent(0.14)
                    renderer.strokeColor = warm.withAlphaComponent(0.45)
                    renderer.lineWidth = 1.6
                } else {
                    let base = acc.isPartnerPink
                        ? UIColor(red: 1.0, green: 0.34, blue: 0.52, alpha: 1.0)
                        : UIColor(red: 0.08, green: 0.50, blue: 1.0, alpha: 1.0)
                    renderer.fillColor = base.withAlphaComponent(0.11)
                    renderer.strokeColor = base.withAlphaComponent(0.36)
                    renderer.lineWidth = 1.25
                }
                return renderer
            }
            if let poly = overlay as? StyledRoutePolyline {
                let renderer = CasedRoutePolylineRenderer(polyline: poly)
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        nonisolated func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let custom = annotation as? ZenlyMapAnnotation else { return nil }
            return MainActor.assumeIsolated {
                // Ultra-fast native MKAnnotationView.image sprite for 3D Landmarks (0 UIHostingController!)
                if case .landmark = custom.kind {
                    let reuseId = "zenly-landmark-sprite"
                    let view = mapView.dequeueReusableAnnotationView(withIdentifier: reuseId)
                        ?? MKAnnotationView(annotation: custom, reuseIdentifier: reuseId)
                    configureAnnotationView(view, for: custom)
                    return view
                }

                let reuseId: String
                switch custom.kind {
                case .togetherPod: reuseId = "zenly-together"
                case .livePerson: reuseId = "zenly-live"
                case .memoryPin: reuseId = "zenly-memory-polaroid"
                case .landmark: reuseId = "zenly-landmark-sprite"
                case .droppedPlace: reuseId = "zenly-dropped-place"
                case .routeEndpoint: reuseId = "zenly-route-endpoint"
                case .routeEtaPill: reuseId = "zenly-route-eta"
                }

                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: reuseId) as? SwiftUIHostingAnnotationView)
                    ?? SwiftUIHostingAnnotationView(annotation: custom, reuseIdentifier: reuseId)
                configureAnnotationView(view, for: custom)
                return view
            }
        }

        nonisolated func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            MainActor.assumeIsolated {
                lastAnnotationSelectTime = Date()
                mapView.deselectAnnotation(view.annotation, animated: false)

                if let custom = view.annotation as? ZenlyMapAnnotation {
                    switch custom.kind {
                    case let .memoryPin(pin, _, _, _):
                        Haptics.tap()
                        parent.onSelectMemoryPin(pin)
                    case let .landmark(place, _, _, _):
                        Haptics.tap()
                        parent.onSelectLandmark(place)
                    case let .livePerson(profile, _, _, _, _, _, _, _, _):
                        Haptics.tap()
                        parent.onSelectLivePerson(profile)
                    case let .routeEtaPill(routeIndex, _, _, _):
                        Haptics.selection()
                        parent.onSelectPreviewRouteIndex(routeIndex)
                    default:
                        break
                    }
                    return
                }

                // Native Apple Maps POI tap (cafes, malls, hospitals, parks directly on the 3D map!)
                if let feature = view.annotation as? MKMapFeatureAnnotation {
                    Haptics.tap()
                    let name = feature.title ?? AppStrings.t("Tempat di Peta", en: "Map Place")
                    parent.onSelectNativePOI(name, feature.coordinate)
                }
            }
        }
    }
}
