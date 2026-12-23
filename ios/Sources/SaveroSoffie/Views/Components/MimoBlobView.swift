import SwiftUI

// MARK: - Mimo Animated Liquid Avatar (Mobile Gyroscope + Auto-Saccade + Bongo Mini-Keyboard)

enum MimoRenderMode: Equatable, Sendable {
    case mini
    case idle
    case happy
    case typing
    case speaking
}

@MainActor
@Observable
final class MimoGazeBus {
    static let shared = MimoGazeBus()
    var isComposerFocused: Bool = false
    var glanceX: Double = 0
    var glanceY: Double = 0
    var glanceUntil: Date = .distantPast

    func glance(x: Double, y: Double, duration: TimeInterval = 0.9) {
        glanceX = max(-1, min(1, x))
        glanceY = max(-1, min(1, y))
        glanceUntil = Date().addingTimeInterval(duration)
    }
}

// MARK: - Custom Code-Drawn Vector Mimo Glyph (Crisp 0-FPS Signature Icon for Toolbars, Player & Lyrics!)

struct MimoSilhouetteShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Signature gentle organic drop-blob silhouette of Mimo (balanced, symmetrical, iconic at 16-24pt!)
        p.move(to: CGPoint(x: w * 0.50, y: h * 0.08))
        p.addCurve(
            to: CGPoint(x: w * 0.90, y: h * 0.56),
            control1: CGPoint(x: w * 0.74, y: h * 0.08),
            control2: CGPoint(x: w * 0.92, y: h * 0.30)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.92),
            control1: CGPoint(x: w * 0.89, y: h * 0.80),
            control2: CGPoint(x: w * 0.72, y: h * 0.92)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.10, y: h * 0.56),
            control1: CGPoint(x: w * 0.28, y: h * 0.92),
            control2: CGPoint(x: w * 0.11, y: h * 0.80)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.08),
            control1: CGPoint(x: w * 0.08, y: h * 0.30),
            control2: CGPoint(x: w * 0.26, y: h * 0.08)
        )
        p.closeSubpath()
        return p
    }
}

struct MimoGlyphIcon: View {
    var size: CGFloat = 18
    var bodyColor: Color? = nil
    var eyeColor: Color? = nil
    var useThemeMimoColors: Bool = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let fillCol: Color = {
            if let bodyColor { return bodyColor }
            return useThemeMimoColors ? theme.mimo.body.color : theme.ink
        }()
        let resolvedEye: Color = {
            if let eyeColor { return eyeColor }
            if useThemeMimoColors { return theme.mimo.eye.color }
            return theme.canvas
        }()

        ZStack {
            MimoSilhouetteShape()
                .fill(fillCol)

            // Signature calm eyes (respecting user's chosen MimoEyeStyle!)
            HStack(spacing: size * 0.17) {
                eyeMark(color: resolvedEye)
                eyeMark(color: resolvedEye)
            }
            .offset(y: size * 0.03)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Mimo")
    }

    @ViewBuilder
    private func eyeMark(color: Color) -> some View {
        switch theme.mimoEyeStyle {
        case .round:
            Circle()
                .fill(color)
                .frame(width: size * 0.145, height: size * 0.145)
        case .star:
            Image(systemName: "sparkle")
                .font(.system(size: max(4, size * 0.18), weight: .bold))
                .foregroundStyle(color)
        case .kawaii:
            Capsule()
                .fill(color)
                .frame(width: size * 0.16, height: size * 0.09)
        case .classic:
            Capsule()
                .fill(color)
                .frame(width: size * 0.115, height: size * 0.21)
        }
    }
}

struct MimoBlobView: View {
    var mode: MimoRenderMode = .idle
    var size: CGFloat = 64
    var animated: Bool = true

    @Environment(\.isSceneTimelineActive) private var isTimelineActive
    @State private var seed: Double = Double.random(in: 0..<100)

    var body: some View {
        let thermal = ThermalGuard.shared
        Group {
            if animated {
                // Smooth 30fps cap (18fps mini), automatically throttled on thermal/low-power
                let interval = thermal.animationInterval(
                    normalFps: mode == .mini ? 18.0 : 30.0,
                    constrainedFps: mode == .mini ? 12.0 : 15.0
                )
                TimelineView(.animation(minimumInterval: interval, paused: !isTimelineActive || thermal.isCritical)) { timeline in
                    renderBlob(t: timeline.date.timeIntervalSinceReferenceDate)
                }
            } else {
                renderBlob(t: 0)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Mimo")
    }

    @ViewBuilder
    private func renderBlob(t: Double) -> some View {
        let engine = ThemeEngine.shared
        let theme = engine.mimo
        let eyeStyle = engine.mimoEyeStyle
        let auraStyle = engine.mimoAuraStyle
        let gaze = MimoGazeBus.shared

        Canvas { ctx, canvasSize in
            drawMimo(
                ctx: &ctx,
                size: canvasSize,
                t: t,
                theme: theme,
                eyeStyle: eyeStyle,
                auraStyle: auraStyle,
                composerFocused: animated ? gaze.isComposerFocused : false,
                explicitGlance: (animated && Date() < gaze.glanceUntil) ? (gaze.glanceX, gaze.glanceY) : nil
            )
        }
    }

    private func rot3D(_ x: Double, _ y: Double, _ z: Double, yaw: Double, pitch: Double) -> (Double, Double, Double) {
        let sy = sin(yaw), cy = cos(yaw)
        let x1 = x * cy + z * sy
        let z1 = -x * sy + z * cy
        let sp = sin(pitch), cp = cos(pitch)
        let y2 = y * cp - z1 * sp
        let z2 = y * sp + z1 * cp
        return (x1, y2, z2)
    }

    private func drawMimo(
        ctx: inout GraphicsContext,
        size: CGSize,
        t: Double,
        theme: MimoPalette,
        eyeStyle: MimoEyeStyle,
        auraStyle: MimoAuraStyle,
        composerFocused: Bool,
        explicitGlance: (Double, Double)?
    ) {
        let cw = Double(size.width)
        let ch = Double(size.height)
        let isTyping = mode == .typing
        let isSpeaking = mode == .speaking
        let isMini = mode == .mini
        let sc = isMini ? (cw / 102.0) : (isTyping ? (cw / 118.0) : (cw / 152.0))
        let voiceAmp = isSpeaking ? (0.5 + 0.5 * sin(t * 9.5) * cos(t * 4.1)) : 0.0

        // Gravi Bongo-Symbiote rhythmic typing cadence (alternating rapid burst + brief thoughtful pause!)
        let beatRate = 6.8
        let beatPos = t * beatRate
        let beatIdx = Int(floor(beatPos))
        let beatFrac = beatPos - floor(beatPos)
        let typingPulse = isTyping ? pow(max(0.0, 1.0 - beatFrac * 1.9), 1.4) : 0.0
        let typingBob = isTyping ? (sin(t * 14.5) * 1.15 * sc + typingPulse * 0.9 * sc) : 0.0

        let bx = cw * 0.5 + (isTyping ? sin(t * 3.4) * 1.2 * sc : 0.0)
        let by = (isTyping ? ch * 0.39 : ch * 0.50) + sin(t * 2.4 + seed) * 1.8 * sc + typingBob
        let baseR = (isTyping ? (39.5 + typingPulse * 0.9) : (43.0 + voiceAmp * 2.1)) * sc

        func surfaceRadius(_ angle: Double) -> Double {
            let squashX = isTyping ? (1.0 + typingPulse * 0.022 * cos(angle * 2.0)) : 1.0
            return baseR * squashX * (1.0 + sin(angle * 3.0 + t * 2.8) * 0.022 + cos(angle * 2.0 - t * 2.1) * 0.018)
        }

        // Optional voice-reactive outer halo or customized Soft Halo / Sparkle aura
        if isSpeaking || auraStyle == .softHalo {
            let amp = isSpeaking ? max(0.35, voiceAmp) : (0.55 + 0.25 * sin(t * 2.2))
            let haloR = baseR * (isSpeaking ? 1.48 : 1.32)
            let haloRect = CGRect(x: bx - haloR, y: by - haloR, width: haloR * 2, height: haloR * 2)
            ctx.fill(
                Path(ellipseIn: haloRect),
                with: .radialGradient(
                    Gradient(colors: [theme.accent.color(opacity: 0.34 * amp), theme.accent.color(opacity: 0)]),
                    center: CGPoint(x: bx, y: by),
                    startRadius: baseR * 0.78,
                    endRadius: haloR
                )
            )
        }

        if auraStyle == .sparkles && !isMini {
            for i in 0..<3 {
                let ang = t * 0.9 + Double(i) * (2.0 * .pi / 3.0)
                let sr = baseR * 1.18
                let sx = bx + cos(ang) * sr
                let sy = by + sin(ang) * sr * 0.78
                let twinkle = 0.45 + 0.55 * sin(t * 4.2 + Double(i) * 1.9)
                let d = 3.8 * sc * (0.7 + 0.3 * twinkle)
                var star = Path()
                star.move(to: CGPoint(x: sx, y: sy - d))
                star.addQuadCurve(to: CGPoint(x: sx + d, y: sy), control: CGPoint(x: sx, y: sy))
                star.addQuadCurve(to: CGPoint(x: sx, y: sy + d), control: CGPoint(x: sx, y: sy))
                star.addQuadCurve(to: CGPoint(x: sx - d, y: sy), control: CGPoint(x: sx, y: sy))
                star.addQuadCurve(to: CGPoint(x: sx, y: sy - d), control: CGPoint(x: sx, y: sy))
                star.closeSubpath()
                ctx.fill(star, with: .color(theme.accent.color(opacity: 0.85 * twinkle)))
            }
        }

        // 1. 24-node smooth liquid blob silhouette
        var bodyPath = Path()
        let steps = 44
        for i in 0...steps {
            let a = (Double(i) / Double(steps)) * .pi * 2.0
            let rr = surfaceRadius(a)
            let pt = CGPoint(x: bx + cos(a) * rr, y: by + sin(a) * rr)
            if i == 0 { bodyPath.move(to: pt) } else { bodyPath.addLine(to: pt) }
        }
        bodyPath.closeSubpath()
        ctx.fill(bodyPath, with: .color(theme.body.color))

        // 2. Tapered Liquid Crescent Specular Reflection (205°..258°) + 189.5° Dewdrop Pill (gentle organic drift, zero gyro!)
        let sheenDrift = sin(t * 0.9 + seed) * 0.045
        let a0 = (205.0 * .pi / 180.0) + sheenDrift
        let a1 = (258.0 * .pi / 180.0) + sheenDrift
        let inset = 7.4 * sc
        let maxHalfW = 3.1 * sc
        let arcSteps = 16
        var outerPts: [CGPoint] = []
        var innerPts: [CGPoint] = []
        var midPts: [CGPoint] = []
        for i in 0...arcSteps {
            let u = Double(i) / Double(arcSteps)
            let ag = a0 + (a1 - a0) * u
            let rm = surfaceRadius(ag) - inset
            let hw = maxHalfW * pow(max(0, sin(u * .pi)), 0.55)
            let ca = cos(ag), sa = sin(ag)
            midPts.append(CGPoint(x: bx + ca * rm, y: by + sa * rm))
            outerPts.append(CGPoint(x: bx + ca * (rm + hw), y: by + sa * (rm + hw)))
            innerPts.append(CGPoint(x: bx + ca * (rm - hw), y: by + sa * (rm - hw)))
        }
        var crescent = Path()
        crescent.move(to: midPts[0])
        for i in 1..<arcSteps { crescent.addLine(to: outerPts[i]) }
        crescent.addLine(to: midPts[arcSteps])
        for i in stride(from: arcSteps - 1, through: 1, by: -1) { crescent.addLine(to: innerPts[i]) }
        crescent.closeSubpath()
        ctx.fill(crescent, with: .color(.white.opacity(0.23)))

        let dewAngle = (189.5 * .pi / 180.0) + sheenDrift
        let dewR = surfaceRadius(dewAngle) - inset
        let dewCenter = CGPoint(x: bx + cos(dewAngle) * dewR, y: by + sin(dewAngle) * dewR)
        var dewCtx = ctx
        dewCtx.translateBy(x: dewCenter.x, y: dewCenter.y)
        dewCtx.rotate(by: .radians(dewAngle + .pi * 0.5))
        let dewRect = CGRect(x: -2.9 * sc, y: -1.75 * sc, width: 5.8 * sc, height: 3.5 * sc)
        dewCtx.fill(Path(roundedRect: dewRect, cornerRadius: 1.75 * sc), with: .color(.white.opacity(0.22)))

        // 3. Smooth Organic Saccade + Composer Focus + Explicit Glance (Zero Gyro Jitter!)
        let saccX = sin((t + seed) * 0.72) * 0.22 + sin((t + seed) * 1.48) * 0.08
        let saccY = cos((t + seed) * 0.56) * 0.12

        let yaw: Double
        let pitch: Double
        if isTyping {
            // Exact Gravi blob.rs typing gaze: focused downward keyboard glances alternating with brief rightward bubble glance!
            let kbGlanceWave = sin(t * 2.9)
            let kbGlance = max(0.0, min(1.0, (kbGlanceWave - 0.15) / 0.70))
            yaw = 0.16 * (1.0 - 0.45 * kbGlance) + sin(t * 7.8) * 0.08 * typingPulse
            pitch = -0.18 - 0.24 * kbGlance - 0.08 * typingPulse
        } else if isSpeaking {
            yaw = sin(t * 1.7) * 0.09
            pitch = 0.04
        } else if let eg = explicitGlance {
            yaw = eg.0 * 0.40
            pitch = eg.1 * 0.30
        } else {
            yaw = max(-0.42, min(0.42, saccX))
            pitch = composerFocused ? -0.32 : max(-0.28, min(0.26, saccY))
        }

        // Natural double-blink waveform (deterministic periodic with quick secondary blink)
        let blinkCycle = (t + seed * 0.7).truncatingRemainder(dividingBy: 4.6)
        let eyeOpen: Double
        if blinkCycle < 0.14 {
            eyeOpen = 1.0 - 0.92 * sin((blinkCycle / 0.14) * .pi)
        } else if blinkCycle > 0.24 && blinkCycle < 0.36 {
            eyeOpen = 1.0 - 0.85 * sin(((blinkCycle - 0.24) / 0.12) * .pi)
        } else {
            eyeOpen = 1.0
        }

        // 4. 3D Spherical Tangent-Plane Affine Jacobian Eyes (R=33.5, D_CAM=3.6, eye_lon=22°)
        let rSp = 33.5 * sc
        let lon0 = 22.0 * .pi / 180.0
        let dCam = 3.6
        let pRef = dCam - cos(lon0)

        let fc = rot3D(0, 0, 1, yaw: yaw, pitch: pitch)
        let fP = pRef / max(1.2, dCam - fc.2)
        let glowCenter = CGPoint(x: bx + fc.0 * rSp * fP, y: by + fc.1 * rSp * fP)
        let glowR = 33.0 * sc
        ctx.fill(
            Path(ellipseIn: CGRect(x: glowCenter.x - glowR, y: glowCenter.y - glowR, width: glowR * 2, height: glowR * 2)),
            with: .radialGradient(
                Gradient(colors: [theme.accent.color(opacity: 0.28), theme.accent.color(opacity: 0)]),
                center: glowCenter,
                startRadius: 0,
                endRadius: glowR
            )
        )

        let ew = 12.4 * sc
        let eh = max(2.6 * sc, (19.6 + voiceAmp * 2.0) * sc * eyeOpen)

        for lon in [-lon0, lon0] {
            let sl = sin(lon), cl = cos(lon)
            let p3 = rot3D(sl, 0, cl, yaw: yaw, pitch: pitch)
            let tu = rot3D(cl, 0, -sl, yaw: yaw, pitch: pitch)
            let tv = rot3D(0, 1, 0, yaw: yaw, pitch: pitch)
            let pr = pRef / max(1.2, dCam - p3.2)

            var eyeCtx = ctx
            let transform = CGAffineTransform(
                a: tu.0 * pr, b: tu.1 * pr,
                c: tv.0 * pr, d: tv.1 * pr,
                tx: bx + p3.0 * rSp * pr, ty: by + p3.1 * rSp * pr
            )
            eyeCtx.concatenate(transform)

            if mode == .happy || eyeStyle == .kawaii {
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: 0, y: 3.0 * sc),
                    radius: ew * 0.62,
                    startAngle: .radians(.pi * 1.12),
                    endAngle: .radians(.pi * 1.88),
                    clockwise: false
                )
                eyeCtx.stroke(
                    arc,
                    with: .color(theme.eye.color),
                    style: StrokeStyle(lineWidth: 3.6 * sc, lineCap: .round)
                )
            } else if eyeStyle == .round {
                let d = max(2.8 * sc, 15.2 * sc * eyeOpen)
                let rect = CGRect(x: -15.2 * sc * 0.5, y: -d * 0.5, width: 15.2 * sc, height: d)
                eyeCtx.fill(Path(ellipseIn: rect), with: .color(theme.eye.color))
                if eyeOpen > 0.6 {
                    let glintR = 2.6 * sc
                    eyeCtx.fill(
                        Path(ellipseIn: CGRect(x: -3.2 * sc, y: -4.2 * sc, width: glintR * 2, height: glintR * 2)),
                        with: .color(theme.body.color.opacity(0.24))
                    )
                }
            } else if eyeStyle == .star {
                let rx = ew * 0.68
                let ry = max(2.4 * sc, eh * 0.56)
                var star = Path()
                star.move(to: CGPoint(x: 0, y: -ry))
                star.addQuadCurve(to: CGPoint(x: rx, y: 0), control: CGPoint(x: rx * 0.18, y: -ry * 0.18))
                star.addQuadCurve(to: CGPoint(x: 0, y: ry), control: CGPoint(x: rx * 0.18, y: ry * 0.18))
                star.addQuadCurve(to: CGPoint(x: -rx, y: 0), control: CGPoint(x: -rx * 0.18, y: ry * 0.18))
                star.addQuadCurve(to: CGPoint(x: 0, y: -ry), control: CGPoint(x: -rx * 0.18, y: -ry * 0.18))
                star.closeSubpath()
                eyeCtx.fill(star, with: .color(theme.eye.color))
            } else {
                let rect = CGRect(x: -ew * 0.5, y: -eh * 0.5, width: ew, height: eh)
                eyeCtx.fill(
                    Path(roundedRect: rect, cornerRadius: min(ew, eh) * 0.48),
                    with: .color(theme.eye.color)
                )
            }

            if auraStyle == .blush {
                let blushRect = CGRect(x: -ew * 0.55, y: eh * 0.52 + 2.0 * sc, width: ew * 1.1, height: 5.2 * sc)
                eyeCtx.fill(
                    Path(ellipseIn: blushRect),
                    with: .color(Color(red: 1.0, green: 0.48, blue: 0.64).opacity(0.42))
                )
            }
        }

        // 5. Exact Gravi Opsi A Bongo-Symbiote Mini-Keyboard + 2 Volume-Conserving Liquid Nubs (Shadow, Rim, Key Halo, Rebound Arc & Specular!)
        if isTyping {
            let kcx = bx
            let kcy = by + 39.5 * sc
            let kw = 64.0 * sc
            let kh = 18.2 * sc
            let kr = 5.0 * sc
            let kx = kcx - kw * 0.5
            let ky = kcy - kh * 0.5
            let isLight = ThemeEngine.shared.isLight

            // 5a. Soft 2-layer ambient drop shadow under keyboard deck
            ctx.fill(
                Path(roundedRect: CGRect(x: kx - 1.2 * sc, y: ky + 3.0 * sc, width: kw + 2.4 * sc, height: kh + 1.8 * sc), cornerRadius: kr + 1.0 * sc),
                with: .color(.black.opacity(isLight ? 0.06 : 0.18))
            )
            ctx.fill(
                Path(roundedRect: CGRect(x: kx - 0.3 * sc, y: ky + 1.9 * sc, width: kw + 0.6 * sc, height: kh + 0.8 * sc), cornerRadius: kr + 0.3 * sc),
                with: .color(.black.opacity(isLight ? 0.11 : 0.34))
            )

            // 5b. Front desk lip + main chassis + crisp rim border
            ctx.fill(
                Path(roundedRect: CGRect(x: kx, y: ky + 1.9 * sc, width: kw, height: kh), cornerRadius: kr),
                with: .color(theme.keyboardLip.color)
            )
            let chassisPath = Path(roundedRect: CGRect(x: kx, y: ky, width: kw, height: kh), cornerRadius: kr)
            ctx.fill(chassisPath, with: .color(theme.keyboardChassis.color))
            ctx.stroke(
                chassisPath,
                with: .color(.white.opacity(isLight ? 0.45 : 0.16)),
                style: StrokeStyle(lineWidth: 0.9 * sc)
            )

            // 5c. Two crisp rows of flat rounded keycaps with accent glow halo & depression
            let px = 4.0 * sc
            let py = 2.9 * sc
            let gap = 1.85 * sc
            let keyH = 5.25 * sc
            let keyR = 1.6 * sc

            // Deterministic lively typing key sequence (alternates left-hand & right-hand keys + spacebar!)
            let keySequence = [1, 8, 4, 2, 9, 0, 8, 5, 3, 7, 6, 10]
            let activeKeyIdx = keySequence[abs(beatIdx) % keySequence.count]
            let prevKeyIdx = keySequence[abs(beatIdx - 1) % keySequence.count]
            let primaryGlow = max(0.0, 1.0 - beatFrac * 1.75)
            let trailGlow = max(0.0, 0.48 - beatFrac * 1.2)

            func drawKey(x: Double, y: Double, w: Double, idx: Int) {
                let g: Double = (idx == activeKeyIdx) ? primaryGlow : ((idx == prevKeyIdx) ? trailGlow : 0.0)
                let dep = 0.85 * g * sc
                let keyCol = RGBColor.mix(theme.keyboardKey, theme.accent, t: g * 0.92)
                if g > 0.08 {
                    let haloRect = CGRect(x: x - 1.1 * sc, y: y + dep - 1.0 * sc, width: w + 2.2 * sc, height: keyH + 2.0 * sc)
                    ctx.fill(
                        Path(roundedRect: haloRect, cornerRadius: keyR + 0.9 * sc),
                        with: .color(theme.accent.color(opacity: g * (isLight ? 0.24 : 0.38)))
                    )
                }
                ctx.fill(
                    Path(roundedRect: CGRect(x: x, y: y + dep, width: w, height: keyH), cornerRadius: keyR),
                    with: .color(keyCol.color)
                )
            }

            // Row 1 (top row facing Mimo: 2 left keys + wide center spacebar + 2 right keys)
            let topWidths: [Double] = [7.5, 7.5, 18.6, 7.5, 7.5]
            var cx = kx + px
            for (i, wu) in topWidths.enumerated() {
                drawKey(x: cx, y: ky + py, w: wu * sc, idx: 6 + i)
                cx += wu * sc + gap
            }
            // Row 2 (bottom row: 6 evenly spaced keys)
            let kw2 = 7.78 * sc
            for i in 0..<6 {
                drawKey(x: kx + px + Double(i) * (kw2 + gap), y: ky + py + keyH + 1.85 * sc, w: kw2, idx: i)
            }

            // 5d. Two Bongo-Symbiote Liquid Droplet Nubs (exact Gravi smoothstep strike + rebound lift + contact shadow + accent bounce + specular!)
            let rightTurn = (abs(beatIdx) % 2 == 1)
            let leftTap = rightTurn ? max(0.0, 0.35 - beatFrac * 0.9) : max(0.0, 1.0 - beatFrac * 1.45)
            let rightTap = rightTurn ? max(0.0, 1.0 - beatFrac * 1.45) : max(0.0, 0.35 - beatFrac * 0.9)

            func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
                let u = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
                return u * u * (3.0 - 2.0 * u)
            }

            let nubSpecs: [(Double, Double, Double)] = [
                (-16.0, leftTap, 0.0),
                (16.0, rightTap, 1.8)
            ]
            for (sideX, tapRaw, phase) in nubSpecs {
                let tap = max(0.0, min(1.0, tapRaw))
                let strike = smoothstep(0.32, 0.95, tap)
                let reboundLift = max(0.0, sin(tap * .pi)) * (1.0 - strike) * 2.8
                let idleBob = sin(t * 7.2 + phase) * 0.75
                let reachX = sin(Double(beatIdx) * 1.9 + phase) * 2.8 * strike

                let nx = kcx + (sideX + reachX) * sc
                let ny = (ky - 1.2 * sc) + (strike * 5.0 - reboundLift + idleBob) * sc

                let squashW = 1.0 + 0.17 * strike - 0.07 * (reboundLift / 2.8)
                let squashH = 1.0 - 0.16 * strike + 0.08 * (reboundLift / 2.8)
                let nw = 11.8 * sc * squashW
                let nh = 8.6 * sc * squashH
                let nr = min(nw, nh) * 0.48

                // Contact shadow directly on keycap under nub
                ctx.fill(
                    Path(roundedRect: CGRect(x: nx - nw * 0.46, y: ny + nh * 0.20, width: nw * 0.92, height: nh * 0.44), cornerRadius: nh * 0.22),
                    with: .color(.black.opacity((0.20 + 0.28 * strike) * (isLight ? 0.35 : 0.58)))
                )

                // Liquid droplet nub + crisp rim
                let nubRect = CGRect(x: nx - nw * 0.5, y: ny - nh * 0.5, width: nw, height: nh)
                let nubPath = Path(roundedRect: nubRect, cornerRadius: nr)
                ctx.fill(nubPath, with: .color(theme.body.color))
                ctx.stroke(
                    nubPath,
                    with: .color(.white.opacity(isLight ? 0.38 : 0.18)),
                    style: StrokeStyle(lineWidth: 0.95 * sc)
                )

                // Accent key-bounce underglow on strike
                if strike > 0.12 {
                    ctx.fill(
                        Path(roundedRect: CGRect(x: nx - nw * 0.34, y: ny + nh * 0.24, width: nw * 0.68, height: 1.6 * sc), cornerRadius: 0.8 * sc),
                        with: .color(theme.accent.color(opacity: strike * (isLight ? 0.50 : 0.68)))
                    )
                }

                // Subtle top specular highlight droplet
                ctx.fill(
                    Path(ellipseIn: CGRect(x: nx - nw * 0.26, y: ny - nh * 0.30, width: nw * 0.42, height: nh * 0.24)),
                    with: .color(.white.opacity(isLight ? 0.45 : 0.22))
                )
            }
        }
    }
}
