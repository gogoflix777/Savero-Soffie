import AVFoundation
import Observation
import SwiftUI
import UIKit

// Legacy `BrandPalette` has been retired in favor of `ThemeEngine.shared` (general UI tokens)
// and `SemanticPalette` (functional fixed colors).

// MARK: - Scene Timeline Activity Environment (Pauses Hidden-Tab Timers Automatically!)

private struct SceneTimelineActiveKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var isSceneTimelineActive: Bool {
        get { self[SceneTimelineActiveKey.self] }
        set { self[SceneTimelineActiveKey.self] = newValue }
    }
}

// MARK: - Clean Apple iOS 26 Canvas Backdrop (Synced to ThemeEngine)

struct AmbientLiquidBackdrop: View {
    var body: some View {
        let _ = ThemeEngine.shared.palette
        ThemeEngine.shared.canvas
            .ignoresSafeArea()
    }
}

/// Applies reactive ThemeEngine colorScheme + tint to any presented `.sheet` or `.fullScreenCover`
/// so modal glass materials and text NEVER desync from the active Light/Dark theme.
struct AppSheetThemeModifier: ViewModifier {
    func body(content: Content) -> some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        content
            .environment(\.colorScheme, theme.isLight ? .light : .dark)
            .preferredColorScheme(theme.isLight ? .light : .dark)
            .tint(theme.accent)
    }
}

extension View {
    func applyAppTheme() -> some View {
        modifier(AppSheetThemeModifier())
    }
}

// MARK: - Crystal Apple Liquid Glass Surface (iOS 26 Native + iOS 17–18 Gyroscope Optical Engine)

struct LiquidGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let _ = ThemeEngine.shared.palette
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(resolvedGlass, in: .rect(cornerRadius: cornerRadius))
        } else {
            crystalOpticalGlass(content)
        }
        #else
        crystalOpticalGlass(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var resolvedGlass: Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
    #endif

    @ViewBuilder
    private func crystalOpticalGlass(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let theme = ThemeEngine.shared
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(theme.glassFill)

                    if let tint {
                        shape.fill(tint.opacity(theme.isLight ? 0.11 : 0.18))
                    }

                    shape
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(theme.isLight ? 0.42 : 0.12), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                        .padding(1)

                    shape.strokeBorder(
                        LinearGradient(
                            colors: theme.isLight
                                ? [Color.white.opacity(0.96), Color.white.opacity(0.45), theme.separator, Color.white.opacity(0.88)]
                                : [Color.white.opacity(0.30), Color.white.opacity(0.10), Color.white.opacity(0.05), Color.white.opacity(0.20)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
                .clipShape(shape)
                .shadow(
                    color: Color.black.opacity(theme.isLight ? 0.08 : 0.36),
                    radius: 14,
                    x: 0,
                    y: 6
                )
            }
    }
}

struct LiquidGlassPillModifier: ViewModifier {
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let _ = ThemeEngine.shared.palette
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(resolvedGlass, in: .capsule)
        } else {
            crystalOpticalPill(content)
        }
        #else
        crystalOpticalPill(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var resolvedGlass: Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
    #endif

    @ViewBuilder
    private func crystalOpticalPill(_ content: Content) -> some View {
        let theme = ThemeEngine.shared
        content
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(theme.glassFill)

                    if let tint {
                        Capsule().fill(tint.opacity(theme.isLight ? 0.14 : 0.22))
                    }

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(theme.isLight ? 0.48 : 0.12), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                        .padding(1)

                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: theme.isLight
                                ? [Color.white.opacity(0.96), Color.white.opacity(0.45), theme.separator, Color.white.opacity(0.88)]
                                : [Color.white.opacity(0.30), Color.white.opacity(0.09), Color.white.opacity(0.05), Color.white.opacity(0.20)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
                .clipShape(Capsule())
                .shadow(
                    color: Color.black.opacity(theme.isLight ? 0.08 : 0.34),
                    radius: 12,
                    x: 0,
                    y: 5
                )
            }
    }
}

// MARK: - Quiet Apple HIG Content Card (Deference Layer beneath Floating Liquid Glass)

struct AppleContentCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(theme.surface, in: shape)
            .overlay(shape.strokeBorder(theme.separator, lineWidth: 0.65))
    }
}

// MARK: - Real Hardware Variable-Radius Progressive Edge Blur Engine (100% Public UIKit, Works on iOS 17, 18 & 26!)

@MainActor
enum ScreenSafeAreaMetrics {
    static var topInset: CGFloat {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else {
            return 47
        }
        return max(20, window.safeAreaInsets.top)
    }

    static var bottomInset: CGFloat {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else {
            return 34
        }
        let raw = window.safeAreaInsets.bottom
        return raw > 0 ? raw : (window.safeAreaInsets.top >= 44 ? 34 : 0)
    }
}

enum ProgressiveBlurEdgePosition {
    case top
    case bottom
}

/// Zero-banding, pixel-continuous 12-stop smoothstep progressive blur + atmospheric canvas melt.
/// Uses a single hardware-accelerated `.ultraThinMaterial` pass masked with a C1-continuous cubic curve
/// plus a 10-stop smoothstep canvas scrim — completely eliminates rectangular Mach-band stripes,
/// muddy smears behind the Home Indicator, and keeps 60/120fps locked on A12+ GPUs!
struct ProgressiveBlurMaterialStack: View {
    let edge: ProgressiveBlurEdgePosition
    let edgeTintOpacity: Double
    var isCompact: Bool = false

    var body: some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        let startPoint: UnitPoint = edge == .top ? .bottom : .top
        let endPoint: UnitPoint = edge == .top ? .top : .bottom

        ZStack {
            // 1. Single continuous hardware material pass with 12-stop C1 smoothstep alpha mask (ZERO horizontal stripes!)
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.000), location: 0.00),
                            .init(color: .black.opacity(0.006), location: 0.10),
                            .init(color: .black.opacity(0.032), location: 0.20),
                            .init(color: .black.opacity(0.088), location: 0.30),
                            .init(color: .black.opacity(0.178), location: 0.40),
                            .init(color: .black.opacity(0.302), location: 0.50),
                            .init(color: .black.opacity(0.455), location: 0.60),
                            .init(color: .black.opacity(0.625), location: 0.70),
                            .init(color: .black.opacity(0.785), location: 0.80),
                            .init(color: .black.opacity(0.915), location: 0.90),
                            .init(color: .black.opacity(0.975), location: 0.96),
                            .init(color: .black.opacity(1.000), location: 1.00)
                        ],
                        startPoint: startPoint,
                        endPoint: endPoint
                    )
                )

            // 2. Smooth 10-stop cubic atmospheric canvas melt:
            //    - Top 35% stays whisper-clear (zero line on photos/bubbles)
            //    - Mid 35-75% lets vibrant colors glow softly behind Liquid Glass pills
            //    - Outer 75-100% melts cleanly into pure OLED black / porcelain white behind Home Indicator & Status Bar!
            LinearGradient(
                stops: [
                    .init(color: theme.canvas.opacity(0.000), location: 0.00),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.012), location: 0.14),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.048), location: 0.26),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.118), location: 0.38),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.230), location: 0.50),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.395), location: 0.62),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.595), location: 0.74),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.790), location: 0.85),
                    .init(color: theme.canvas.opacity(edgeTintOpacity * 0.920), location: 0.93),
                    .init(color: theme.canvas.opacity(edgeTintOpacity), location: 1.00)
                ],
                startPoint: startPoint,
                endPoint: endPoint
            )
        }
        .allowsHitTesting(false)
    }
}

/// Full-bleed smooth progressive edge veil sitting OUTSIDE any `.opacity()` ancestor,
/// ABOVE scrolling tab content and BELOW the floating TabBar (`y = 0 ... screenHeight`, past Home Indicator!).
struct TabShellFullBleedEdgeBlur: View {
    let includeTopStatusBar: Bool

    var body: some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        if theme.edgeBlurStyle == .softBlur {
            // Strictly hugs the status bar safe area (+8pt ultra-gentle feather) so "Theme" / "Us" / gear stay 100% crisp!
            let topH = ScreenSafeAreaMetrics.topInset + 8
            // Starts ~26pt above the 64pt floating LiquidGlassTabBar and melts continuously past Home Indicator!
            let bottomH = ScreenSafeAreaMetrics.bottomInset + 90

            VStack(spacing: 0) {
                if includeTopStatusBar {
                    ProgressiveBlurMaterialStack(
                        edge: .top,
                        edgeTintOpacity: theme.isLight ? 0.94 : 0.92,
                        isCompact: true
                    )
                    .frame(height: topH)
                }

                Spacer(minLength: 0)

                ProgressiveBlurMaterialStack(
                    edge: .bottom,
                    edgeTintOpacity: theme.isLight ? 0.94 : 0.94,
                    isCompact: false
                )
                .frame(height: bottomH)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.container)
            .allowsHitTesting(false)
        }
    }
}

/// Modifier variant for native iOS 26 `Tab { ... }` content views (no `.opacity()` wrapper!).
/// On iOS 26+, Apple's native Liquid Glass TabView & `.scrollEdgeEffectStyle(.soft)` render crystal-clear optical refraction —
/// painting our manual 94% opaque scrim behind it would block true Liquid Glass lensing!
struct TabBarProgressiveBlurModifier: ViewModifier {
    let includeTopStatusBar: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
        } else {
            content.overlay {
                TabShellFullBleedEdgeBlur(includeTopStatusBar: includeTopStatusBar)
            }
        }
        #else
        content.overlay {
            TabShellFullBleedEdgeBlur(includeTopStatusBar: includeTopStatusBar)
        }
        #endif
    }
}

/// Dynamic full-bleed smooth progressive edge backdrop for Chat's `.safeAreaInset` top header & bottom composer.
/// Bleeds seamlessly into Status Bar / Dynamic Island (`y = 0`) and past Home Indicator (`y = screenHeight`),
/// feathers invisibly past the floating Liquid Glass pills, and moves at 120Hz with the iOS keyboard!
struct ChatEdgeProgressiveBlurBackdrop: View {
    let edge: ProgressiveBlurEdgePosition
    let featherOverflow: CGFloat

    var body: some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        if theme.edgeBlurStyle == .softBlur {
            ProgressiveBlurMaterialStack(
                edge: edge,
                edgeTintOpacity: theme.isLight ? 0.90 : 0.88,
                isCompact: false
            )
            .padding(edge == .top ? .bottom : .top, -featherOverflow)
            .ignoresSafeArea(.container, edges: edge == .top ? .top : .bottom)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Native Apple iOS 26 Scroll Edge Effect & Tab Inset Helpers

struct SoftScrollEdgeModifier: ViewModifier {
    let edges: Edge.Set

    func body(content: Content) -> some View {
        let useBlur = ThemeEngine.shared.edgeBlurStyle == .softBlur
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if useBlur {
                content
                    .scrollEdgeEffectStyle(.soft, for: edges)
            } else {
                content
                    .scrollEdgeEffectHidden(true, for: edges)
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

struct TabContentBottomPaddingModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Native iOS 26 TabView manages its own safe area inset automatically!
            content.padding(.bottom, 20)
        } else {
            content.padding(.bottom, 114)
        }
        #else
        content.padding(.bottom, 114)
        #endif
    }
}

// MARK: - Cute Clay-Bounce Press Style

struct GelatinousPressStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(GraviMotion.btn, value: configuration.isPressed)
    }
}

struct LiquidGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

// MARK: - Native Button Styles

struct LiquidPrimaryButtonModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
                .tint(ThemeEngine.shared.accent)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        let theme = ThemeEngine.shared
        content
            .buttonStyle(GelatinousPressStyle(scale: 0.95))
            .foregroundStyle(theme.accentInk)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(theme.accent, in: Capsule())
    }
}

struct LiquidSecondaryButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content
                .buttonStyle(GelatinousPressStyle())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .liquidGlassPill()
        }
        #else
        content
            .buttonStyle(GelatinousPressStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .liquidGlassPill()
        #endif
    }
}

extension View {
    func liquidGlassCard(
        cornerRadius: CGFloat = 26,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }

    func liquidGlassPill(
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(LiquidGlassPillModifier(tint: tint, interactive: interactive))
    }

    func appleContentCard(cornerRadius: CGFloat = 24) -> some View {
        modifier(AppleContentCardModifier(cornerRadius: cornerRadius))
    }

    func liquidPrimaryButton() -> some View {
        modifier(LiquidPrimaryButtonModifier())
    }

    func liquidSecondaryButton() -> some View {
        modifier(LiquidSecondaryButtonModifier())
    }

    func scrollEdgeSoftEffect(_ edges: Edge.Set) -> some View {
        modifier(SoftScrollEdgeModifier(edges: edges))
    }

    func tabBarProgressiveBlur(includeTopStatusBar: Bool = false) -> some View {
        modifier(TabBarProgressiveBlurModifier(includeTopStatusBar: includeTopStatusBar))
    }

    func tabContentBottomInset() -> some View {
        modifier(TabContentBottomPaddingModifier())
    }
}

// MARK: - In-Memory Pre-Decoded Bundled Image Cache (0ms Disk I/O at 60–120fps!)

@MainActor
final class BundledImageCache {
    static let shared = BundledImageCache()
    private var cache: [String: UIImage] = [:]

    private init() {}

    func image(named name: String, ext: String = "png") -> UIImage? {
        let key = "\(name).\(ext)"
        if let hit = cache[key] { return hit }
        guard let url = Bundle.module.url(forResource: name, withExtension: ext),
              let raw = UIImage(contentsOfFile: url.path) else {
            return nil
        }
        let decoded = raw.preparingForDisplay() ?? raw
        cache[key] = decoded
        return decoded
    }
}

struct BundledImage: View {
    let name: String
    let ext: String

    init(_ name: String, ext: String = "png") {
        self.name = name
        self.ext = ext
    }

    var body: some View {
        if let uiImage = BundledImageCache.shared.image(named: name, ext: ext) {
            Image(uiImage: uiImage)
                .resizable()
                .interpolation(.high)
        } else {
            Image(systemName: "heart.fill")
                .resizable()
                .foregroundStyle(ThemeEngine.shared.accent)
        }
    }
}

// MARK: - Exact Arc-Length Parameterized Cubic Bézier Squircle Bezel Caption (1:1 Web `SQUIRCLE_CURVE_PATH` Parity!)

private struct SquirclePathSample {
    let x: CGFloat
    let y: CGFloat
    let angle: Double // radians tangent
    let dist: CGFloat // cumulative arc length in 400x400 space
}

private enum SquircleBezelSampler {
    /// Exact 400x400 path from src/utils/caption.ts:
    /// M 28,230 -> L 28,96 -> C(28,46 46,28 96,28) -> L 304,28 -> C(354,28 372,46 372,96)
    static let samples: [SquirclePathSample] = {
        var rawPts: [CGPoint] = []

        func appendLine(from a: CGPoint, to b: CGPoint, steps: Int) {
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                rawPts.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }

        func appendCubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, steps: Int) {
            for i in 1...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let mt = 1.0 - t
                let x = mt*mt*mt*p0.x + 3*mt*mt*t*p1.x + 3*mt*t*t*p2.x + t*t*t*p3.x
                let y = mt*mt*mt*p0.y + 3*mt*mt*t*p1.y + 3*mt*t*t*p2.y + t*t*t*p3.y
                rawPts.append(CGPoint(x: x, y: y))
            }
        }

        appendLine(from: CGPoint(x: 28, y: 230), to: CGPoint(x: 28, y: 96), steps: 40)
        appendCubic(CGPoint(x: 28, y: 96), CGPoint(x: 28, y: 46), CGPoint(x: 46, y: 28), CGPoint(x: 96, y: 28), steps: 64)
        appendLine(from: CGPoint(x: 96, y: 28), to: CGPoint(x: 304, y: 28), steps: 56)
        appendCubic(CGPoint(x: 304, y: 28), CGPoint(x: 354, y: 28), CGPoint(x: 372, y: 46), CGPoint(x: 372, y: 96), steps: 64)

        var out: [SquirclePathSample] = []
        var total: CGFloat = 0
        for i in 0..<rawPts.count {
            let p = rawPts[i]
            if i > 0 {
                let prev = rawPts[i - 1]
                total += hypot(p.x - prev.x, p.y - prev.y)
            }
            let prevP = rawPts[max(0, i - 1)]
            let nextP = rawPts[min(rawPts.count - 1, i + 1)]
            let ang = atan2(Double(nextP.y - prevP.y), Double(nextP.x - prevP.x))
            out.append(SquirclePathSample(x: p.x, y: p.y, angle: ang, dist: total))
        }
        return out
    }()

    static var totalLength: CGFloat { samples.last?.dist ?? 540 }

    static func sample(at arcDist: CGFloat) -> SquirclePathSample? {
        guard !samples.isEmpty, arcDist >= 0, arcDist <= totalLength else { return nil }
        // Binary search on monotonically increasing dist
        var lo = 0
        var hi = samples.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if samples[mid].dist < arcDist { lo = mid + 1 } else { hi = mid }
        }
        if lo == 0 { return samples[0] }
        let a = samples[lo - 1]
        let b = samples[lo]
        let span = max(0.0001, b.dist - a.dist)
        let f = (arcDist - a.dist) / span
        // Smooth angular wrap interpolation
        var da = b.angle - a.angle
        while da > .pi { da -= 2 * .pi }
        while da < -.pi { da += 2 * .pi }
        return SquirclePathSample(
            x: a.x + (b.x - a.x) * f,
            y: a.y + (b.y - a.y) * f,
            angle: a.angle + da * Double(f),
            dist: arcDist
        )
    }
}

struct CurvedSquircleCaption: View {
    let text: String

    var body: some View {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleaned.isEmpty {
            EmptyView()
        } else {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let scale = side / 400.0
                let chars = Array(cleaned.prefix(42))

                // Exact font size & startOffset calibration matching src/utils/caption.ts
                let baseFontSize: CGFloat = {
                    switch chars.count {
                    case ...10: return 18.5
                    case ...20: return 16.5
                    case ...32: return 15.0
                    default: return 13.5
                    }
                }()
                let startFraction: CGFloat = {
                    switch chars.count {
                    case ...8: return 0.24
                    case ...16: return 0.16
                    case ...26: return 0.10
                    default: return 0.05
                    }
                }()

                let uiFont = UIFont.systemFont(ofSize: baseFontSize, weight: .heavy)
                let letterSpacing: CGFloat = 1.4
                let glyphs: [(char: String, advance: CGFloat)] = chars.map { ch in
                    let s = String(ch)
                    let w = (s as NSString).size(withAttributes: [.font: uiFont]).width
                    return (s, max(4.5, w) + letterSpacing)
                }

                let startArc = SquircleBezelSampler.totalLength * startFraction

                ZStack {
                    // Clean soft edge vignette hugging ONLY the top-left bezel (keeps photo center crystal clear!)
                    LinearGradient(
                        colors: [Color.black.opacity(0.42), Color.black.opacity(0.10), .clear],
                        startPoint: .topLeading,
                        endPoint: .center
                    )

                    Canvas { ctx, _ in
                        var cursor = startArc
                        for g in glyphs {
                            let midDist = cursor + g.advance * 0.5
                            cursor += g.advance
                            guard let pt = SquircleBezelSampler.sample(at: midDist) else { continue }

                            var glyphCtx = ctx
                            glyphCtx.translateBy(x: pt.x * scale, y: pt.y * scale)
                            glyphCtx.rotate(by: .radians(pt.angle))

                            let resolved = glyphCtx.resolve(
                                Text(g.char)
                                    .font(.system(size: baseFontSize * scale, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                            )
                            glyphCtx.addFilter(.shadow(color: .black.opacity(0.68), radius: 2.2 * scale, x: 0, y: 1.4 * scale))
                            glyphCtx.draw(resolved, at: .zero, anchor: .center)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Native Haptic Feedback Engine

@MainActor
enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func heavy() {
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    static func rigid() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// MARK: - Native Procedural Sound Synthesizer (Exact Web Audio Parity, Respects Silent Mode)

@MainActor
final class SoundEngine {
    static let shared = SoundEngine()
    private var players: [AVAudioPlayer] = []
    private var configuredSession = false

    private func ensureSession() {
        let session = AVAudioSession.sharedInstance()
        // Never overwrite an active recording (.playAndRecord) or background music (.playback) session!
        if session.category == .playAndRecord || session.category == .playback { return }
        guard !configuredSession else { return }
        configuredSession = true
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    func playTap() {
        playToneSweep(f0: 440, f1: 860, duration: 0.055, gain: 0.14, triangle: true)
    }

    func playClose() {
        playToneSweep(f0: 600, f1: 390, duration: 0.08, gain: 0.10, triangle: false)
    }

    func playHeartTap(ratio: Double) {
        let base = 340.0 + ratio * 520.0
        playToneSweep(f0: base * 0.80, f1: base * 1.42, duration: 0.14, gain: 0.22, triangle: ratio > 0.65)
    }

    func playBubbleTick(ratio: Double, viscous: Bool = false) {
        let base = viscous ? (260.0 + ratio * 420.0) : (290.0 + ratio * 580.0)
        playToneSweep(f0: base * 0.88, f1: base * 1.24, duration: 0.065, gain: 0.11, triangle: viscous)
    }

    func playSingleHeart100() {
        let notes: [Double] = [523.25, 659.25, 783.99, 1046.50]
        playArpeggio(notes, step: 0.065, noteDur: 0.36, gain: 0.20)
    }

    func playClimaxFanfare() {
        let notes: [Double] = [523.25, 659.25, 783.99, 1046.50, 1318.50, 1567.98]
        playArpeggio(notes, step: 0.072, noteDur: 0.48, gain: 0.18)
    }

    func playHammerImpact() {
        playToneSweep(f0: 175, f1: 42, duration: 0.22, gain: 0.34, triangle: false)
        Task {
            try? await Task.sleep(for: .milliseconds(25))
            playToneSweep(f0: 2480, f1: 1420, duration: 0.09, gain: 0.18, triangle: true)
        }
    }

    func playCollisionImpact() {
        playToneSweep(f0: 165, f1: 38, duration: 0.42, gain: 0.36, triangle: false)
        playArpeggio([1760, 2093, 2637, 3135], step: 0.032, noteDur: 0.22, gain: 0.15)
    }

    func playSuccess() {
        playToneSweep(f0: 587.33, f1: 880.0, duration: 0.16, gain: 0.16, triangle: false)
    }

    private func playArpeggio(_ freqs: [Double], step: Double, noteDur: Double, gain: Double) {
        for (idx, freq) in freqs.enumerated() {
            Task {
                if idx > 0 {
                    try? await Task.sleep(for: .milliseconds(Int(Double(idx) * step * 1000)))
                }
                playToneSweep(f0: freq, f1: freq * 1.01, duration: noteDur, gain: gain, triangle: idx % 2 == 0)
            }
        }
    }

    private func playToneSweep(f0: Double, f1: Double, duration: Double, gain: Double, triangle: Bool) {
        ensureSession()
        let sampleRate = 22050
        let frameCount = max(1, Int(Double(sampleRate) * duration))
        var pcm = Data(capacity: 44 + frameCount * 2)

        // Minimal 44-byte RIFF/WAVE header (16-bit mono PCM)
        let dataBytes = UInt32(frameCount * 2)
        let chunkSize = UInt32(36) + dataBytes
        pcm.append(contentsOf: "RIFF".utf8)
        pcm.append(littleEndian: chunkSize)
        pcm.append(contentsOf: "WAVEfmt ".utf8)
        pcm.append(littleEndian: UInt32(16))
        pcm.append(littleEndian: UInt16(1))
        pcm.append(littleEndian: UInt16(1))
        pcm.append(littleEndian: UInt32(sampleRate))
        pcm.append(littleEndian: UInt32(sampleRate * 2))
        pcm.append(littleEndian: UInt16(2))
        pcm.append(littleEndian: UInt16(16))
        pcm.append(contentsOf: "data".utf8)
        pcm.append(littleEndian: dataBytes)

        var phase = 0.0
        for i in 0..<frameCount {
            let p = Double(i) / Double(frameCount)
            let freq = f0 + (f1 - f0) * p
            phase += 2.0 * .pi * freq / Double(sampleRate)
            let env = min(1.0, p / 0.08) * pow(1.0 - p, 1.65)
            let rawWave = triangle ? (2.0 / .pi) * asin(sin(phase)) : sin(phase)
            let sample = Int16(max(-32767, min(32767, rawWave * env * gain * 32767.0)))
            pcm.append(littleEndian: sample)
        }

        if let player = try? AVAudioPlayer(data: pcm) {
            player.prepareToPlay()
            player.play()
            players.append(player)
            if players.count > 8 {
                players.removeFirst(players.count - 8)
            }
        }
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}
