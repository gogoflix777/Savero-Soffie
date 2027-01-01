import SwiftUI

// MARK: - Animated Vector / SVG-Style Multi-Layer Couple Streak Flame (Thermal-Safe Paused TimelineView, Zero .blur() Inside Loop)

struct AnimatedStreakFlameView: View {
    let tier: StreakTier
    var isLit: Bool = true
    var size: CGFloat = 20

    @Environment(\.isSceneTimelineActive) private var isTimelineActive
    private var thermal: ThermalGuard { ThermalGuard.shared }

    private var shouldAnimate: Bool {
        isLit && isTimelineActive && !thermal.isCritical
    }

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: thermal.animationInterval(normalFps: 30.0, constrainedFps: 15.0),
                paused: !shouldAnimate
            )
        ) { timeline in
            let t = shouldAnimate ? timeline.date.timeIntervalSinceReferenceDate : 0.0
            Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { ctx, canvasSize in
                let w = canvasSize.width
                let h = canvasSize.height
                guard w > 2, h > 2 else { return }

                // Smooth harmonic flicker curves (authentic living vector SVG flame motion)
                let sway = sin(t * 4.6) * 0.055 + sin(t * 7.9) * 0.025
                let stretch = 1.0 + sin(t * 5.8 + 0.8) * 0.045
                let sidePulse = sin(t * 6.4 + 1.4) * 0.04

                let outerTopColor: Color = isLit ? tier.outerStart : Color(white: 0.62)
                let outerBotColor: Color = isLit ? tier.outerEnd : Color(white: 0.42)
                let coreColor: Color = isLit ? tier.coreColor : Color(white: 0.80)

                // 1. Outer Organic Flame Silhouette (Bezier Vector Path)
                let tipX = w * (0.50 + sway)
                let tipY = h * max(0.03, 0.08 - (stretch - 1.0) * 0.55)

                var outer = Path()
                outer.move(to: CGPoint(x: w * 0.50, y: h * 0.96))
                outer.addCurve(
                    to: CGPoint(x: w * 0.14, y: h * 0.62),
                    control1: CGPoint(x: w * 0.24, y: h * 0.96),
                    control2: CGPoint(x: w * 0.12, y: h * 0.80)
                )
                outer.addCurve(
                    to: CGPoint(x: w * (0.31 - sidePulse * 0.5), y: h * 0.34),
                    control1: CGPoint(x: w * 0.16, y: h * 0.48),
                    control2: CGPoint(x: w * 0.25, y: h * 0.44)
                )
                // Left secondary lick (classic TikTok flame notch)
                outer.addCurve(
                    to: CGPoint(x: tipX, y: tipY),
                    control1: CGPoint(x: w * 0.34, y: h * 0.43),
                    control2: CGPoint(x: w * (0.38 + sway * 0.6), y: h * 0.22)
                )
                outer.addCurve(
                    to: CGPoint(x: w * (0.76 + sidePulse * 0.5), y: h * 0.40),
                    control1: CGPoint(x: w * (0.64 + sway * 0.6), y: h * 0.21),
                    control2: CGPoint(x: w * 0.72, y: h * 0.32)
                )
                outer.addCurve(
                    to: CGPoint(x: w * 0.86, y: h * 0.64),
                    control1: CGPoint(x: w * 0.82, y: h * 0.47),
                    control2: CGPoint(x: w * 0.88, y: h * 0.54)
                )
                outer.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.96),
                    control1: CGPoint(x: w * 0.85, y: h * 0.82),
                    control2: CGPoint(x: w * 0.75, y: h * 0.96)
                )
                outer.closeSubpath()

                ctx.fill(
                    outer,
                    with: .linearGradient(
                        Gradient(colors: [outerTopColor, outerBotColor]),
                        startPoint: CGPoint(x: w * 0.5, y: tipY),
                        endPoint: CGPoint(x: w * 0.5, y: h * 0.96)
                    )
                )

                // 2. Inner Dancing Tongue (Warm Mid Layer)
                let midTipX = w * (0.50 - sway * 0.75)
                let midTipY = h * (0.36 - (stretch - 1.0) * 0.35)
                var mid = Path()
                mid.move(to: CGPoint(x: w * 0.50, y: h * 0.92))
                mid.addCurve(
                    to: CGPoint(x: w * 0.28, y: h * 0.68),
                    control1: CGPoint(x: w * 0.34, y: h * 0.91),
                    control2: CGPoint(x: w * 0.27, y: h * 0.80)
                )
                mid.addCurve(
                    to: CGPoint(x: midTipX, y: midTipY),
                    control1: CGPoint(x: w * 0.29, y: h * 0.55),
                    control2: CGPoint(x: w * (0.41 - sway * 0.4), y: h * 0.46)
                )
                mid.addCurve(
                    to: CGPoint(x: w * 0.72, y: h * 0.69),
                    control1: CGPoint(x: w * (0.61 - sway * 0.4), y: h * 0.48),
                    control2: CGPoint(x: w * 0.73, y: h * 0.57)
                )
                mid.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.92),
                    control1: CGPoint(x: w * 0.71, y: h * 0.81),
                    control2: CGPoint(x: w * 0.65, y: h * 0.91)
                )
                mid.closeSubpath()

                ctx.fill(
                    mid,
                    with: .linearGradient(
                        Gradient(colors: [coreColor.opacity(0.95), outerTopColor.opacity(0.85)]),
                        startPoint: CGPoint(x: w * 0.5, y: midTipY),
                        endPoint: CGPoint(x: w * 0.5, y: h * 0.92)
                    )
                )

                // 3. Bright Incandescent Teardrop Core
                let coreTipX = w * (0.50 + sway * 0.45)
                let coreTipY = h * (0.58 - (stretch - 1.0) * 0.20)
                var core = Path()
                core.move(to: CGPoint(x: w * 0.50, y: h * 0.89))
                core.addCurve(
                    to: CGPoint(x: coreTipX, y: coreTipY),
                    control1: CGPoint(x: w * 0.37, y: h * 0.85),
                    control2: CGPoint(x: w * 0.40, y: h * 0.68)
                )
                core.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.89),
                    control1: CGPoint(x: w * 0.60, y: h * 0.68),
                    control2: CGPoint(x: w * 0.63, y: h * 0.85)
                )
                core.closeSubpath()

                ctx.fill(core, with: .color(Color.white.opacity(isLit ? 0.78 : 0.35)))

                // 4. Tiny Rising Sparks for Higher Tiers (Level 3+ & Larger Hero Sizes)
                if isLit && (tier.level >= 3 || size >= 34) {
                    let sparkCount = tier.level >= 4 ? 3 : 2
                    for i in 0..<sparkCount {
                        let phase = (t * 0.95 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1.0)
                        let sx = w * (0.34 + Double(i) * 0.16 + sin(t * 3.8 + Double(i) * 2.1) * 0.08)
                        let sy = h * (0.30 - phase * 0.26)
                        let r = max(0.8, w * 0.045 * (1.0 - phase * 0.65))
                        let alpha = sin(phase * .pi) * 0.85
                        if alpha > 0.05 {
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)),
                                with: .color(coreColor.opacity(alpha))
                            )
                        }
                    }
                }
            }
        }
        .frame(width: size, height: size * 1.15)
        .accessibilityHidden(true)
    }
}

// MARK: - TikTok-Style Compact Animated Streak Pill (Partner Chat Header & Messages Inbox Row)

struct StreakFlameBadgePill: View {
    let days: Int
    let tier: StreakTier
    let isLit: Bool
    var compact: Bool = false

    private var accentColor: Color {
        isLit ? tier.outerEnd : ThemeEngine.shared.mutedInk
    }

    var body: some View {
        HStack(spacing: compact ? 2.5 : 3.5) {
            AnimatedStreakFlameView(
                tier: tier,
                isLit: isLit,
                size: compact ? 12.5 : 14
            )
            Text("\(days)")
                .font(.system(size: compact ? 11.5 : 12.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(accentColor)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, compact ? 6 : 7.5)
        .padding(.vertical, compact ? 2 : 3)
        .background(
            accentColor.opacity(isLit ? 0.14 : 0.10),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(accentColor.opacity(isLit ? 0.28 : 0.14), lineWidth: 0.6)
        )
        .accessibilityLabel(AppStrings.t("Streak \(days) hari", en: "\(days) day streak"))
    }
}
