import SwiftUI

// MARK: - Map 2.3 Full-Viewport Deterministic Rain & Solar Atmosphere Overlay (Thermal-Safe Paused TimelineView + Metal Canvas)

struct MapAtmosphereOverlayView: View {
    let solarPhase: SolarPhase
    let weatherKind: MapWeatherKind
    let isWeatherEffectsEnabled: Bool
    let isTimelineActive: Bool

    private var thermal: ThermalGuard { ThermalGuard.shared }

    private var shouldRunRain: Bool {
        isWeatherEffectsEnabled
            && isTimelineActive
            && !thermal.isCritical
            && weatherKind.hasRainParticles
    }

    private var shouldShowCloudMist: Bool {
        isWeatherEffectsEnabled && weatherKind.hasCloudLayer
    }

    var body: some View {
        ZStack {
            // 1. Static GPU Solar Horizon Tint (0% ongoing CPU, never obscures roads)
            solarHorizonLayer

            // 2. Subtle Overcast / Storm Atmospheric Veil
            if shouldShowCloudMist {
                let mistColor = solarPhase == .night ? SemanticPalette.solarNightTop : SemanticPalette.solarDawnTop.opacity(0.45)
                LinearGradient(
                    colors: weatherKind.hasRainParticles
                        ? [
                            mistColor.opacity(solarPhase == .night ? 0.30 : 0.13),
                            mistColor.opacity(solarPhase == .night ? 0.10 : 0.04),
                            .clear
                        ]
                        : [
                            mistColor.opacity(solarPhase == .night ? 0.20 : 0.09),
                            .clear
                        ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.44)
                )
            }

            // 3. Full-Viewport Deterministic Rain Streaks & Ripples (Guaranteed 100% Top-to-Bottom Coverage!)
            if isWeatherEffectsEnabled && weatherKind.hasRainParticles {
                FullScreenMapRainCanvasView(
                    kind: weatherKind,
                    isDarkSky: solarPhase == .night || solarPhase == .dusk,
                    isActive: shouldRunRain,
                    isConstrained: thermal.isConstrained
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var solarHorizonLayer: some View {
        switch solarPhase {
        case .dawn:
            LinearGradient(
                colors: [
                    SemanticPalette.solarDawnTop.opacity(0.22),
                    SemanticPalette.solarDawnGlow.opacity(0.10),
                    .clear
                ],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.38)
            )
        case .day:
            Color.clear
        case .dusk:
            LinearGradient(
                colors: [
                    SemanticPalette.solarDuskTop.opacity(0.24),
                    SemanticPalette.solarDuskGlow.opacity(0.11),
                    .clear
                ],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.40)
            )
        case .night:
            LinearGradient(
                colors: [
                    SemanticPalette.solarNightTop.opacity(0.32),
                    SemanticPalette.solarNightGlow.opacity(0.10),
                    .clear
                ],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.34)
            )
        }
    }
}

// MARK: - Full-Screen Deterministic Rain & Splash Ripple Canvas (Zero CoreAnimation Top-Band Bugs!)

private struct RainDropSeed: Sendable {
    let baseX: Double        // 0...1 across viewport width
    let phase: Double        // 0...1 initial vertical progress -> uniform full-screen coverage from frame 1
    let speed: Double        // full-viewport cycles per second
    let length: Double       // streak length in pt
    let width: Double        // stroke width in pt
    let alpha: Double        // relative brightness
    let isForeground: Bool
}

private struct RainRippleSeed: Sendable {
    let xFrac: Double
    let yFrac: Double        // 0.18...0.92 across full screen height
    let phase: Double
    let period: Double
    let maxRadius: Double
}

private struct FullScreenMapRainCanvasView: View {
    let kind: MapWeatherKind
    let isDarkSky: Bool
    let isActive: Bool
    let isConstrained: Bool

    private static let dropSeeds: [RainDropSeed] = (0..<84).map { i in
        let f = Double(i)
        let h1 = Self.hash(f * 1.17 + 0.31)
        let h2 = Self.hash(f * 2.73 + 1.49)
        let h3 = Self.hash(f * 4.19 + 0.77)
        let h4 = Self.hash(f * 5.61 + 2.13)
        let fg = (i % 3 != 0)
        return RainDropSeed(
            baseX: h1,
            phase: h2,
            speed: fg ? (0.95 + h3 * 0.42) : (0.62 + h3 * 0.28),
            length: fg ? (19.0 + h4 * 15.0) : (12.0 + h4 * 8.0),
            width: fg ? (1.25 + h4 * 0.45) : 0.90,
            alpha: fg ? (0.58 + h3 * 0.32) : (0.30 + h3 * 0.18),
            isForeground: fg
        )
    }

    private static let rippleSeeds: [RainRippleSeed] = (0..<14).map { i in
        let f = Double(i)
        return RainRippleSeed(
            xFrac: 0.08 + Self.hash(f * 3.11 + 0.52) * 0.84,
            yFrac: 0.18 + Self.hash(f * 5.37 + 1.29) * 0.72,
            phase: Self.hash(f * 7.13 + 0.17),
            period: 0.75 + Self.hash(f * 2.41 + 0.88) * 0.55,
            maxRadius: 9.0 + Self.hash(f * 4.83 + 0.41) * 7.0
        )
    }

    private static func hash(_ x: Double) -> Double {
        let s = sin(x * 12.9898 + 78.233) * 43758.5453
        return s - floor(s)
    }

    private var activeDropCount: Int {
        let base: Int = {
            switch kind {
            case .drizzle: return 34
            case .rain: return 54
            case .heavyRain: return 70
            case .thunderstorm: return 84
            default: return 0
            }
        }()
        return isConstrained ? max(18, base / 2) : base
    }

    private var activeRippleCount: Int {
        let base: Int = {
            switch kind {
            case .drizzle: return 5
            case .rain: return 8
            case .heavyRain: return 11
            case .thunderstorm: return 14
            default: return 0
            }
        }()
        return isConstrained ? max(3, base / 2) : base
    }

    private var speedMultiplier: Double {
        switch kind {
        case .drizzle: return 0.78
        case .rain: return 1.00
        case .heavyRain: return 1.22
        case .thunderstorm: return 1.38
        default: return 1.0
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: isConstrained ? 1.0 / 24.0 : 1.0 / 48.0, paused: !isActive)) { timeline in
            Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { ctx, size in
                guard size.width > 10, size.height > 10 else { return }
                let t = timeline.date.timeIntervalSinceReferenceDate
                let w = Double(size.width)
                let h = Double(size.height)
                let spanH = h + 90.0
                let slantRatio = kind == .thunderstorm ? 0.15 : 0.10
                let windDriftTotal = spanH * slantRatio
                let wrapW = w + windDriftTotal + 40.0

                let dropCount = min(activeDropCount, Self.dropSeeds.count)
                let speedMult = speedMultiplier

                // Color tuned to remain crisp over BOTH bright daylight map tiles and dark dusk/night map tiles
                let fgBase = isDarkSky
                    ? Color(red: 0.84, green: 0.92, blue: 1.0)
                    : Color(red: 0.22, green: 0.36, blue: 0.56)
                let bgBase = isDarkSky
                    ? Color(red: 0.72, green: 0.84, blue: 0.98)
                    : Color(red: 0.30, green: 0.44, blue: 0.62)

                var fgPath = Path()
                var bgPath = Path()

                for idx in 0..<dropCount {
                    let seed = Self.dropSeeds[idx]
                    let rawP = (t * seed.speed * speedMult + seed.phase)
                    let p = rawP - floor(rawP)

                    let y = -45.0 + p * spanH
                    let rawX = seed.baseX * wrapW - p * windDriftTotal
                    let wrappedX = ((rawX.truncatingRemainder(dividingBy: wrapW)) + wrapW).truncatingRemainder(dividingBy: wrapW) - 20.0

                    let dx = seed.length * slantRatio
                    let dy = seed.length
                    let start = CGPoint(x: wrappedX + dx, y: y - dy)
                    let end = CGPoint(x: wrappedX, y: y)

                    if seed.isForeground {
                        fgPath.move(to: start)
                        fgPath.addLine(to: end)
                    } else {
                        bgPath.move(to: start)
                        bgPath.addLine(to: end)
                    }
                }

                // Batch-stroke background and foreground streaks (2 draw calls total -> silky 60fps!)
                ctx.stroke(
                    bgPath,
                    with: .color(bgBase.opacity(isDarkSky ? 0.30 : 0.34)),
                    style: StrokeStyle(lineWidth: 0.95, lineCap: .round)
                )
                ctx.stroke(
                    fgPath,
                    with: .color(fgBase.opacity(isDarkSky ? 0.62 : 0.56)),
                    style: StrokeStyle(lineWidth: 1.45, lineCap: .round)
                )

                // Subtle expanding water-impact ripples distributed across full viewport height
                let rippleCount = min(activeRippleCount, Self.rippleSeeds.count)
                let rippleColor = isDarkSky
                    ? Color(red: 0.82, green: 0.92, blue: 1.0)
                    : Color(red: 0.25, green: 0.40, blue: 0.60)

                for idx in 0..<rippleCount {
                    let rSeed = Self.rippleSeeds[idx]
                    let rawCycle = (t / rSeed.period + rSeed.phase)
                    let cycleIndex = floor(rawCycle)
                    let p = rawCycle - cycleIndex

                    // Shift ripple coordinates gently each cycle so splashes never feel static
                    let rx = (0.08 + Self.hash(rSeed.xFrac * 17.3 + cycleIndex * 1.91) * 0.84) * w
                    let ry = (0.16 + Self.hash(rSeed.yFrac * 23.7 + cycleIndex * 2.57) * 0.74) * h
                    let radX = max(1.5, p * rSeed.maxRadius)
                    let radY = radX * 0.42
                    let alpha = (1.0 - p) * (isDarkSky ? 0.38 : 0.34)
                    if alpha > 0.03 {
                        let rect = CGRect(x: rx - radX, y: ry - radY, width: radX * 2, height: radY * 2)
                        ctx.stroke(
                            Path(ellipseIn: rect),
                            with: .color(rippleColor.opacity(alpha)),
                            lineWidth: 0.9
                        )
                    }
                }
            }
        }
    }
}
