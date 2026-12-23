import SwiftUI
import UIKit

// MARK: - Map 2.2 Zero-CPU Hardware GPU Weather & Solar Atmosphere Overlay (CAEmitterLayer — 0% SwiftUI Tick Overhead!)

struct MapAtmosphereOverlayView: View {
    let solarPhase: SolarPhase
    let weatherKind: MapWeatherKind
    let isWeatherEffectsEnabled: Bool
    let isTimelineActive: Bool

    private var thermal: ThermalGuard { ThermalGuard.shared }

    private var shouldRunRainEmitter: Bool {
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
            // 1. Static GPU Solar Horizon Tint (0% ongoing CPU, never obscures roads!)
            solarHorizonLayer

            // 2. Subtle Overcast / Storm Atmospheric Veil (Full-screen gentle rain contrast so streaks stay clear top-to-bottom!)
            if shouldShowCloudMist {
                LinearGradient(
                    colors: weatherKind.hasRainParticles
                        ? [
                            (solarPhase == .night
                                ? Color(red: 0.06, green: 0.11, blue: 0.22).opacity(0.42)
                                : Color(red: 0.30, green: 0.39, blue: 0.52).opacity(0.24)),
                            (solarPhase == .night
                                ? Color(red: 0.06, green: 0.11, blue: 0.22).opacity(0.16)
                                : Color(red: 0.30, green: 0.39, blue: 0.52).opacity(0.10)),
                            (solarPhase == .night
                                ? Color(red: 0.06, green: 0.11, blue: 0.22).opacity(0.12)
                                : Color(red: 0.30, green: 0.39, blue: 0.52).opacity(0.08))
                        ]
                        : [
                            (solarPhase == .night
                                ? Color(red: 0.08, green: 0.13, blue: 0.25).opacity(0.26)
                                : Color(red: 0.42, green: 0.50, blue: 0.62).opacity(0.20)),
                            .clear
                        ],
                    startPoint: .top,
                    endPoint: weatherKind.hasRainParticles ? .bottom : UnitPoint(x: 0.5, y: 0.34)
                )
            }

            // 3. Hardware CoreAnimation GPU Rain Streaks + Ground Ripples (Zero SwiftUI TimelineView — Full-Screen 60fps!)
            if isWeatherEffectsEnabled && weatherKind.hasRainParticles {
                HardwareRainEmitterView(
                    kind: weatherKind,
                    isDarkSky: solarPhase == .night || solarPhase == .dusk,
                    isActive: shouldRunRainEmitter,
                    isConstrained: thermal.isConstrained
                )
            }
        }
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

// MARK: - CoreAnimation Hardware CAEmitterLayer Rain Engine (Runs on iOS RenderServer GPU — Zero Main-Thread CPU!)

private struct HardwareRainEmitterView: UIViewRepresentable {
    let kind: MapWeatherKind
    let isDarkSky: Bool
    let isActive: Bool
    let isConstrained: Bool

    func makeUIView(context: Context) -> RainEmitterHostUIView {
        let v = RainEmitterHostUIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        v.clipsToBounds = false
        v.apply(kind: kind, isDarkSky: isDarkSky, isActive: isActive, isConstrained: isConstrained)
        return v
    }

    func updateUIView(_ uiView: RainEmitterHostUIView, context: Context) {
        uiView.apply(kind: kind, isDarkSky: isDarkSky, isActive: isActive, isConstrained: isConstrained)
    }
}

private final class RainEmitterHostUIView: UIView {
    private let fallEmitter = CAEmitterLayer()
    private let splashEmitter = CAEmitterLayer()
    private var lastConfigKey: String = ""
    private var lastLaidOutSize: CGSize = .zero

    private var currentKind: MapWeatherKind = .clear
    private var currentIsDarkSky: Bool = false
    private var currentIsActive: Bool = false
    private var currentIsConstrained: Bool = false

    private static let lightDropSprite: CGImage? = makeRaindropSprite(isDarkSky: false)
    private static let darkDropSprite: CGImage? = makeRaindropSprite(isDarkSky: true)
    private static let lightSplashSprite: CGImage? = makeSplashRingSprite(isDarkSky: false)
    private static let darkSplashSprite: CGImage? = makeSplashRingSprite(isDarkSky: true)

    override init(frame: CGRect) {
        super.init(frame: frame)
        fallEmitter.emitterShape = .line
        fallEmitter.renderMode = .unordered
        layer.addSublayer(fallEmitter)

        splashEmitter.emitterShape = .rectangle
        splashEmitter.renderMode = .unordered
        layer.addSublayer(splashEmitter)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 10, bounds.height > 10 else { return }
        let sizeChanged = abs(bounds.width - lastLaidOutSize.width) > 1 || abs(bounds.height - lastLaidOutSize.height) > 1
        lastLaidOutSize = bounds.size

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fallEmitter.frame = bounds
        fallEmitter.emitterPosition = CGPoint(x: bounds.midX + 64, y: -32)
        fallEmitter.emitterSize = CGSize(width: bounds.width + 220, height: 1)

        splashEmitter.frame = bounds
        splashEmitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.height * 0.56)
        splashEmitter.emitterSize = CGSize(width: bounds.width * 0.96, height: bounds.height * 0.80)
        CATransaction.commit()

        if sizeChanged {
            rebuildEmitterCells(forcePrewarm: true)
        }
    }

    func apply(kind: MapWeatherKind, isDarkSky: Bool, isActive: Bool, isConstrained: Bool) {
        currentKind = kind
        currentIsDarkSky = isDarkSky
        currentIsActive = isActive
        currentIsConstrained = isConstrained

        let key = "\(kind.rawValue)|\(isDarkSky)|\(isActive)|\(isConstrained)"
        guard key != lastConfigKey else { return }
        lastConfigKey = key

        // Defer cell creation until real viewport bounds exist so CoreAnimation never spawns at (0,0)!
        guard bounds.width > 10, bounds.height > 10 else { return }
        rebuildEmitterCells(forcePrewarm: true)
    }

    private func rebuildEmitterCells(forcePrewarm: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard currentIsActive, bounds.height > 10 else {
            fallEmitter.birthRate = 0
            fallEmitter.speed = 0
            splashEmitter.birthRate = 0
            splashEmitter.speed = 0
            return
        }

        let dropSprite = currentIsDarkSky ? Self.darkDropSprite : Self.lightDropSprite
        let splashSprite = currentIsDarkSky ? Self.darkSplashSprite : Self.lightSplashSprite
        let densityScale: Float = currentIsConstrained ? 0.55 : 1.0
        let baseBirth: Float = {
            switch currentKind {
            case .drizzle: return 38
            case .rain: return 68
            case .heavyRain: return 104
            case .thunderstorm: return 126
            default: return 0
            }
        }()

        // Guarantee every particle crosses 100% of screen height + generous margin (zero mid-screen vanishing!)
        let minTravelDistance = max(bounds.height + 160, 1100)
        let fgVelocity: CGFloat = currentKind == .drizzle ? 760 : (currentKind == .rain ? 960 : 1180)
        let bgVelocity: CGFloat = currentKind == .drizzle ? 560 : (currentKind == .rain ? 720 : 880)
        let fgLifetime = Float(minTravelDistance / max(fgVelocity - 120, 420)) + 0.35
        let bgLifetime = Float(minTravelDistance / max(bgVelocity - 90, 340)) + 0.45

        // Layer 1: Crisp Full-Height Foreground Rain Streaks (angled to match 9° wind slant)
        let foreground = CAEmitterCell()
        foreground.name = "fgRain"
        foreground.contents = dropSprite
        foreground.birthRate = baseBirth * densityScale
        foreground.lifetime = fgLifetime
        foreground.lifetimeRange = 0.25
        foreground.velocity = fgVelocity
        foreground.velocityRange = 140
        foreground.yAcceleration = 180
        foreground.emissionLongitude = CGFloat.pi * 0.55 // Downward + 9° natural wind slant
        foreground.scale = currentKind == .drizzle ? 0.86 : 1.04
        foreground.scaleRange = 0.22
        foreground.alphaSpeed = 0 // Stay crisp all the way to the bottom edge!

        // Layer 2: Mid-Depth Parallax Rain Streaks covering full screen height
        let background = CAEmitterCell()
        background.name = "bgRain"
        background.contents = dropSprite
        background.birthRate = baseBirth * 0.72 * densityScale
        background.lifetime = bgLifetime
        background.lifetimeRange = 0.30
        background.velocity = bgVelocity
        background.velocityRange = 100
        background.yAcceleration = 120
        background.emissionLongitude = CGFloat.pi * 0.55
        background.scale = 0.66
        background.scaleRange = 0.16
        background.color = UIColor.white.withAlphaComponent(currentIsDarkSky ? 0.68 : 0.78).cgColor
        background.alphaSpeed = 0

        // Layer 3: Subtle Map-Surface Raindrop Splash Ripples across middle & bottom 80% of screen
        let splash = CAEmitterCell()
        splash.name = "rainSplash"
        splash.contents = splashSprite
        splash.birthRate = (baseBirth * 0.28) * densityScale
        splash.lifetime = 0.44
        splash.lifetimeRange = 0.12
        splash.velocity = 0
        splash.scale = 0.22
        splash.scaleRange = 0.10
        splash.scaleSpeed = 1.45
        splash.alphaSpeed = -2.1

        if forcePrewarm {
            // Pre-warm beginTime in the past so full top-to-bottom rain curtains appear immediately on frame 1!
            fallEmitter.beginTime = CACurrentMediaTime() - Double(bgLifetime)
            splashEmitter.beginTime = CACurrentMediaTime() - 0.5
        }

        fallEmitter.emitterCells = [background, foreground]
        fallEmitter.birthRate = 1.0
        fallEmitter.speed = 1.0

        splashEmitter.emitterCells = [splash]
        splashEmitter.birthRate = 1.0
        splashEmitter.speed = 1.0
    }

    /// Pre-renders ONE crisp high-contrast slanted raindrop streak sprite (rotated 9° to align with velocity vector).
    private static func makeRaindropSprite(isDarkSky: Bool) -> CGImage? {
        let size = CGSize(width: 14, height: 54)
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()

            // Align sprite angle with `emissionLongitude = 0.55 * pi` (~9° slant toward bottom-left)
            cg.translateBy(x: size.width * 0.5, y: size.height * 0.5)
            cg.rotate(by: CGFloat.pi * 0.05)
            cg.translateBy(x: -size.width * 0.5, y: -size.height * 0.5)

            // High-contrast rain-slate outline on daytime light maps so streaks stay clearly visible over white roads!
            let outerColors: [CGColor] = isDarkSky
                ? [
                    UIColor(red: 0.45, green: 0.78, blue: 1.00, alpha: 0.0).cgColor,
                    UIColor(red: 0.58, green: 0.86, blue: 1.00, alpha: 0.62).cgColor,
                    UIColor(red: 0.85, green: 0.96, blue: 1.00, alpha: 0.92).cgColor
                ]
                : [
                    UIColor(red: 0.10, green: 0.28, blue: 0.58, alpha: 0.0).cgColor,
                    UIColor(red: 0.12, green: 0.34, blue: 0.66, alpha: 0.74).cgColor,
                    UIColor(red: 0.08, green: 0.24, blue: 0.50, alpha: 0.94).cgColor
                ]
            if let grad = CGGradient(colorsSpace: cs, colors: outerColors as CFArray, locations: [0.0, 0.62, 1.0]) {
                cg.saveGState()
                let outerPath = UIBezierPath(roundedRect: CGRect(x: 4.5, y: 2.0, width: 5.0, height: 50.0), cornerRadius: 2.5)
                cg.addPath(outerPath.cgPath)
                cg.clip()
                cg.drawLinearGradient(grad, start: CGPoint(x: 7, y: 2), end: CGPoint(x: 7, y: 52), options: [])
                cg.restoreGState()
            }

            // Bright glistening raindrop core highlight
            let coreColors: [CGColor] = [
                UIColor(white: 1.0, alpha: 0.0).cgColor,
                UIColor(red: 0.86, green: 0.95, blue: 1.0, alpha: isDarkSky ? 0.84 : 0.86).cgColor,
                UIColor(white: 1.0, alpha: 0.98).cgColor
            ]
            if let coreGrad = CGGradient(colorsSpace: cs, colors: coreColors as CFArray, locations: [0.0, 0.70, 1.0]) {
                cg.saveGState()
                let corePath = UIBezierPath(roundedRect: CGRect(x: 6.0, y: 4.0, width: 2.0, height: 47.0), cornerRadius: 1.0)
                cg.addPath(corePath.cgPath)
                cg.clip()
                cg.drawLinearGradient(coreGrad, start: CGPoint(x: 7, y: 4), end: CGPoint(x: 7, y: 51), options: [])
                cg.restoreGState()
            }
        }
        return img.cgImage
    }

    /// Subtle concentric raindrop impact ripple for lower/mid map viewport depth.
    private static func makeSplashRingSprite(isDarkSky: Bool) -> CGImage? {
        let size = CGSize(width: 24, height: 14)
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let stroke = isDarkSky
                ? UIColor(red: 0.75, green: 0.90, blue: 1.0, alpha: 0.72)
                : UIColor(red: 0.14, green: 0.36, blue: 0.68, alpha: 0.56)
            cg.setStrokeColor(stroke.cgColor)
            cg.setLineWidth(1.5)
            cg.strokeEllipse(in: CGRect(x: 2, y: 2, width: 20, height: 10))
        }
        return img.cgImage
    }
}
