import SwiftUI
import UIKit

// MARK: - Hybrid 2.5D Layered Animated Chibi Rig (60fps Breathing + Natural Blinking + Seamless Mood Cross-Morph)

private struct EyeRegion: Sendable {
    let x: Double
    let y: Double
    let rx: Double
    let ry: Double
    let rot: Double
}

private struct ChibiEyeRig: Sendable {
    let skin: Color
    let lash: Color
    let left: EyeRegion
    let right: EyeRegion
}

struct AnimatedChibiView: View {
    let profile: CoupleProfile
    let mood: MoodExpression
    var size: CGFloat = 72
    var showParticles: Bool = false
    var interactive: Bool = true
    var onTap: (() -> Void)? = nil

    @Environment(\.isSceneTimelineActive) private var isTimelineActive

    @State private var previousMood: MoodExpression?
    @State private var transitionStart: Date = .distantPast
    @State private var tapSquishStart: Date = .distantPast
    @State private var phaseOffset: Double = Double.random(in: 0..<6.28)

    var body: some View {
        let thermal = ThermalGuard.shared
        let interval = thermal.animationInterval(
            normalFps: size < 44 ? 20.0 : 30.0,
            constrainedFps: 15.0
        )
        TimelineView(.animation(minimumInterval: interval, paused: !isTimelineActive || thermal.isCritical)) { timeline in
            let now = timeline.date
            let t = now.timeIntervalSinceReferenceDate

            let brSpeed: Double = mood == .lelah ? 1.3 : (mood == .semangat ? 2.45 : 1.85)
            let breath = sin(t * brSpeed + phaseOffset)

            // Seamless 220ms mood transition + elastic spring squish impulse
            let transElapsed = now.timeIntervalSince(transitionStart)
            let blend = min(1.0, max(0.0, transElapsed / 0.22))
            let squishElapsed = min(transElapsed, now.timeIntervalSince(tapSquishStart))
            let squishWave: Double = squishElapsed < 0.45
                ? exp(-squishElapsed * 8.5) * sin(squishElapsed * 24.0) * 0.14
                : 0.0

            let scaleX = (1.0 - breath * 0.011) * (1.0 + squishWave)
            let scaleY = (1.0 + breath * 0.020) * (1.0 - squishWave * 0.85)
            let offsetY = -breath * (Double(size) * 0.014)
            let swayDeg = sin(t * 1.05 + phaseOffset) * 1.6

            // Natural blinking waveform (145ms sweep + occasional double-blink + drowsy lids when .lelah)
            let period = mood == .lelah ? 3.0 : 4.2
            let cyc = (t + phaseOffset * 0.9).truncatingRemainder(dividingBy: period)
            let blinkAmt: Double = {
                if cyc < 0.145 { return sin((cyc / 0.145) * .pi) }
                if cyc > 0.24 && cyc < 0.36 && Int(t / period) % 3 == 0 {
                    return sin(((cyc - 0.24) / 0.12) * .pi)
                }
                return mood == .lelah ? (0.20 + 0.08 * sin(t * 1.4)) : 0.0
            }()

            ZStack {
                ZStack {
                    if let prev = previousMood, blend < 1.0 {
                        chibiImage(for: prev)
                            .opacity(1.0 - blend)
                    }

                    chibiImage(for: mood)
                        .opacity(previousMood != nil ? blend : 1.0)

                    // Natural calibrated eyelid blink overlay (only when eyes are open)
                    if blend > 0.72, blinkAmt > 0.02, let rig = eyeRig(for: profile, mood: mood) {
                        Canvas { ctx, sz in
                            drawEyelids(ctx: &ctx, size: sz, rig: rig, amount: blinkAmt)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .scaleEffect(x: scaleX, y: scaleY, anchor: .bottom)
                .offset(y: offsetY)
                .rotationEffect(.degrees(swayDeg))
                .clipShape(Circle())

                // Subtle mood micro-particles on hero / call / info stage
                if showParticles {
                    Canvas { ctx, sz in
                        drawMoodParticles(ctx: &ctx, size: sz, t: t)
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .onTapGesture {
            guard interactive else { return }
            Haptics.tap()
            tapSquishStart = Date()
            onTap?()
        }
        .onChange(of: mood) { oldValue, _ in
            previousMood = oldValue
            transitionStart = Date()
        }
    }

    @ViewBuilder
    private func chibiImage(for expression: MoodExpression) -> some View {
        BundledImage(expression.bundledHeadAssetName(for: profile))
            .scaledToFit()
            .padding(size * 0.04)
    }

    private func eyeRig(for profile: CoupleProfile, mood: MoodExpression) -> ChibiEyeRig? {
        switch profile {
        case .soffie:
            let skin = Color(red: 0.973, green: 0.800, blue: 0.722)
            let lash = Color(red: 0.231, green: 0.137, blue: 0.110)
            switch mood {
            case .bahagia:
                return nil // Laughing closed-eye happy smile!
            case .rindu:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.36, y: 0.515, rx: 0.088, ry: 0.068, rot: -0.16), right: EyeRegion(x: 0.60, y: 0.465, rx: 0.088, ry: 0.068, rot: -0.16))
            case .semangat:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.355, y: 0.465, rx: 0.088, ry: 0.066, rot: -0.12), right: EyeRegion(x: 0.575, y: 0.432, rx: 0.088, ry: 0.066, rot: -0.12))
            case .lelah:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.385, y: 0.485, rx: 0.086, ry: 0.052, rot: 0.12), right: EyeRegion(x: 0.625, y: 0.515, rx: 0.086, ry: 0.052, rot: 0.12))
            case .sedih:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.435, y: 0.535, rx: 0.086, ry: 0.064, rot: 0.06), right: EyeRegion(x: 0.665, y: 0.542, rx: 0.086, ry: 0.064, rot: 0.06))
            case .tenang:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.385, y: 0.502, rx: 0.088, ry: 0.068, rot: -0.18), right: EyeRegion(x: 0.625, y: 0.452, rx: 0.088, ry: 0.068, rot: -0.18))
            }
        case .savero:
            let skin = Color(red: 0.949, green: 0.749, blue: 0.671)
            let lash = Color(red: 0.165, green: 0.102, blue: 0.086)
            switch mood {
            case .bahagia:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.365, y: 0.485, rx: 0.082, ry: 0.052, rot: -0.16), right: EyeRegion(x: 0.575, y: 0.445, rx: 0.082, ry: 0.052, rot: -0.16))
            case .rindu:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.38, y: 0.49, rx: 0.082, ry: 0.056, rot: -0.12), right: EyeRegion(x: 0.60, y: 0.46, rx: 0.082, ry: 0.056, rot: -0.12))
            case .semangat:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.38, y: 0.48, rx: 0.082, ry: 0.056, rot: -0.10), right: EyeRegion(x: 0.60, y: 0.45, rx: 0.082, ry: 0.056, rot: -0.10))
            case .lelah:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.40, y: 0.50, rx: 0.080, ry: 0.048, rot: 0.06), right: EyeRegion(x: 0.61, y: 0.50, rx: 0.080, ry: 0.048, rot: 0.06))
            case .sedih:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.445, y: 0.53, rx: 0.082, ry: 0.056, rot: -0.20), right: EyeRegion(x: 0.655, y: 0.475, rx: 0.082, ry: 0.056, rot: -0.20))
            case .tenang:
                return ChibiEyeRig(skin: skin, lash: lash, left: EyeRegion(x: 0.39, y: 0.49, rx: 0.082, ry: 0.054, rot: -0.08), right: EyeRegion(x: 0.61, y: 0.47, rx: 0.082, ry: 0.054, rot: -0.08))
            }
        }
    }

    private func drawEyelids(ctx: inout GraphicsContext, size: CGSize, rig: ChibiEyeRig, amount: Double) {
        let s = Double(min(size.width, size.height))
        let pad = s * 0.04
        let inner = s - pad * 2.0

        for eye in [rig.left, rig.right] {
            let cx = pad + eye.x * inner
            let cy = pad + eye.y * inner
            let w = eye.rx * inner
            let h = eye.ry * inner
            let coverH = h * 2.15 * amount

            var lidCtx = ctx
            lidCtx.translateBy(x: cx, y: cy)
            lidCtx.rotate(by: .radians(eye.rot))

            let lidRect = CGRect(
                x: -w * 1.06,
                y: -h,
                width: w * 2.12,
                height: max(1.0, coverH * 1.08)
            )
            lidCtx.fill(Path(ellipseIn: lidRect), with: .color(rig.skin))

            let lashY = -h + coverH * 0.92
            var lashPath = Path()
            lashPath.move(to: CGPoint(x: -w * 0.85, y: lashY - h * 0.12))
            lashPath.addQuadCurve(
                to: CGPoint(x: w * 0.85, y: lashY - h * 0.08),
                control: CGPoint(x: 0, y: lashY + h * (0.28 * amount))
            )
            lidCtx.stroke(
                lashPath,
                with: .color(rig.lash),
                style: StrokeStyle(lineWidth: max(1.1, inner * 0.016), lineCap: .round)
            )
        }
    }

    private func drawMoodParticles(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = Double(size.width)
        let h = Double(size.height)
        for i in 0..<3 {
            let u = (t * 0.34 + Double(i) * 0.33 + phaseOffset * 0.15).truncatingRemainder(dividingBy: 1.0)
            let alpha = sin(u * .pi) * 0.85
            let px = w * (0.78 + sin(u * 5.0 + Double(i)) * 0.08)
            let py = mood == .sedih ? h * (0.22 + u * 0.26) : h * (0.34 - u * 0.26)

            switch mood {
            case .rindu:
                let txt = Text("♥").font(.system(size: w * 0.11, weight: .bold)).foregroundStyle(ThemeEngine.shared.accent.opacity(alpha))
                ctx.draw(txt, at: CGPoint(x: px, y: py))
            case .lelah:
                let txt = Text("z").font(.system(size: w * (0.09 + u * 0.04), weight: .bold, design: .rounded)).foregroundStyle(Color.indigo.opacity(alpha))
                ctx.draw(txt, at: CGPoint(x: px, y: py))
            case .bahagia, .semangat:
                let r = w * 0.024 * (1.0 - u * 0.4)
                let col: Color = mood == .bahagia ? SemanticPalette.warningBright : SemanticPalette.success
                ctx.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)), with: .color(col.opacity(alpha)))
            case .sedih:
                let r = w * 0.022
                ctx.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)), with: .color(Color.cyan.opacity(alpha)))
            case .tenang:
                break
            }
        }
    }
}
