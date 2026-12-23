import SwiftUI

// MARK: - Cinematic Mutual 100% Two-Hearts Orbital Collision (Exact Web Sequence)

struct TwoHeartsCollisionOverlay: View {
    @Binding var isPlaying: Bool

    @State private var startedAt: Date = .now
    @State private var impactTriggered = false
    @State private var shards: [CollisionShard] = []
    @State private var screenFlashOpacity: Double = 0
    @State private var showBars = false

    private let flightDuration: Double = 2.10
    private let impactTime: Double = 2.20
    private let totalDuration: Double = 3.65

    var body: some View {
        ZStack {
            // Radial Cinematic Vignette
            RadialGradient(
                colors: [.clear, Color(red: 0.05, green: 0.0, blue: 0.02).opacity(0.80)],
                center: .center,
                startRadius: 60,
                endRadius: 420
            )
            .ignoresSafeArea()
            .opacity(showBars ? 1 : 0)
            .animation(.easeInOut(duration: 0.65), value: showBars)

            // 60fps Orbital Hearts + Additive Light Trails + Solar Rays + Shockwaves (throttled under thermal pressure)
            TimelineView(.animation(minimumInterval: ThermalGuard.shared.animationInterval(normalFps: 60.0, constrainedFps: 30.0), paused: !isPlaying || ThermalGuard.shared.isCritical)) { tl in
                let elapsed = tl.date.timeIntervalSince(startedAt)

                Canvas { context, size in
                    let cx = size.width * 0.5
                    let cy = size.height * 0.42

                    if elapsed < impactTime {
                        let q = min(1.0, max(0.0, elapsed / flightDuration))
                        let r0: Double = min(Double(size.width) * 0.37, 152)
                        let r1 = r0 * 0.62
                        let rEnd = 22.0
                        let r: Double
                        if q < 0.78 {
                            r = r0 + (r1 - r0) * easeInOutSine(q / 0.78)
                        } else {
                            r = r1 + (rEnd - r1) * pow((q - 0.78) / 0.22, 3.2)
                        }
                        let spin = Double.pi * 2.0 * easeInOutSine(q)
                        let jitter = elapsed > flightDuration ? Double.random(in: -2.2...2.2) : 0

                        // Draw fading orbital ribbon trails
                        for step in 0..<24 {
                            let pastQ = max(0, q - Double(step) * 0.012)
                            let pastR = pastQ < 0.78
                                ? r0 + (r1 - r0) * easeInOutSine(pastQ / 0.78)
                                : r1 + (rEnd - r1) * pow((pastQ - 0.78) / 0.22, 3.2)
                            let pastSpin = Double.pi * 2.0 * easeInOutSine(pastQ)
                            let fade = pow(1.0 - Double(step) / 24.0, 2.0)

                            let pLx = cx + pastR * cos(.pi + pastSpin)
                            let pLy = cy + pastR * 0.42 * sin(.pi + pastSpin)
                            let pRx = cx + pastR * cos(pastSpin)
                            let pRy = cy + pastR * 0.42 * sin(pastSpin)
                            let dotR = 4.0 + 11.0 * fade

                            context.fill(
                                Path(ellipseIn: CGRect(x: pLx - dotR, y: pLy - dotR, width: dotR * 2, height: dotR * 2)),
                                with: .color(Color(red: 1.0, green: 0.55, blue: 0.75).opacity(fade * 0.36))
                            )
                            context.fill(
                                Path(ellipseIn: CGRect(x: pRx - dotR, y: pRy - dotR, width: dotR * 2, height: dotR * 2)),
                                with: .color(Color(red: 0.90, green: 0.14, blue: 0.38).opacity(fade * 0.38))
                            )
                        }

                        // Orbiting Left (Soffie) & Right (Savero) Hearts
                        let lx = cx + r * cos(.pi + spin) + jitter
                        let ly = cy + r * 0.42 * sin(.pi + spin) + jitter
                        let rx = cx + r * cos(spin) - jitter
                        let ry = cy + r * 0.42 * sin(spin) - jitter

                        let scaleL = (0.38 + 0.14 * q) * (1.0 + 0.15 * sin(.pi + spin))
                        let scaleR = (0.38 + 0.14 * q) * (1.0 + 0.15 * sin(spin))

                        drawOrbitalHeart(context: context, center: CGPoint(x: lx, y: ly), scale: scaleL, fill: Color(red: 1.0, green: 0.49, blue: 0.71), stroke: .white)
                        drawOrbitalHeart(context: context, center: CGPoint(x: rx, y: ry), scale: scaleR, fill: Color(red: 0.88, green: 0.12, blue: 0.35), stroke: SemanticPalette.warningBright)
                    } else {
                        // Post-impact expanding 3 shockwave rings + solar burst
                        let after = elapsed - impactTime
                        for idx in 0..<3 {
                            let local = after - Double(idx) * 0.14
                            if local > 0 && local < 1.15 {
                                let p = local / 1.15
                                let radius = 36.0 + p * 180.0
                                let rect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
                                context.stroke(
                                    Path(ellipseIn: rect),
                                    with: .color((idx == 1 ? ThemeEngine.shared.accent : SemanticPalette.warningBright).opacity(1.0 - p)),
                                    lineWidth: 3.5 * (1.0 - p * 0.5)
                                )
                            }
                        }
                    }
                }
                .ignoresSafeArea()
            }

            // 30 Flying Crystal Shards with Gravity & Spin
            ForEach(shards) { shard in
                RoundedRectangle(cornerRadius: 3)
                    .fill(shard.color)
                    .frame(width: shard.size, height: shard.size * 1.15)
                    .rotationEffect(.degrees(shard.rotation))
                    .offset(x: shard.x, y: shard.y)
                    .opacity(shard.opacity)
            }

            // Fullscreen Radial Flash
            RadialGradient(
                colors: [.white, SemanticPalette.warningBright.opacity(0.85), ThemeEngine.shared.accent.opacity(0.45)],
                center: .center,
                startRadius: 10,
                endRadius: 480
            )
            .ignoresSafeArea()
            .opacity(screenFlashOpacity)

            // Top & Bottom Cinema Letterbox Bars
            VStack {
                Rectangle()
                    .fill(Color(red: 0.02, green: 0.0, blue: 0.01))
                    .frame(height: 62)
                    .offset(y: showBars ? 0 : -68)
                Spacer()
                Rectangle()
                    .fill(Color(red: 0.02, green: 0.0, blue: 0.01))
                    .frame(height: 62)
                    .offset(y: showBars ? 0 : 68)
            }
            .ignoresSafeArea()
            .animation(.spring(response: 0.62, dampingFraction: 0.86), value: showBars)
        }
        .allowsHitTesting(false)
        .onAppear {
            runSequence()
        }
    }

    private func runSequence() {
        startedAt = Date()
        impactTriggered = false
        showBars = true
        Haptics.medium()

        Task {
            try? await Task.sleep(for: .milliseconds(Int(impactTime * 1000)))
            guard !Task.isCancelled else { return }
            impactTriggered = true
            showBars = false
            Haptics.heavy()
            SoundEngine.shared.playCollisionImpact()

            screenFlashOpacity = 0.92
            withAnimation(.easeOut(duration: 0.55)) {
                screenFlashOpacity = 0
            }

            // Spawn 30 Crystal Shards
            var initial: [CollisionShard] = []
            for i in 0..<30 {
                let ang = (Double(i) / 30.0) * .pi * 2.0 + Double.random(in: -0.22...0.22)
                let dist = Double.random(in: 72...195)
                initial.append(
                    CollisionShard(
                        color: i % 3 == 0 ? SemanticPalette.warningBright : (i % 2 == 0 ? ThemeEngine.shared.secondaryAccent : ThemeEngine.shared.accent),
                        size: CGFloat.random(in: 8...18),
                        x: 0,
                        y: -48,
                        targetX: CGFloat(cos(ang) * dist),
                        targetY: CGFloat(sin(ang) * dist + 70),
                        rotation: 0,
                        targetRotation: Double.random(in: -320...320),
                        opacity: 1
                    )
                )
            }
            shards = initial
            withAnimation(.easeOut(duration: 1.35)) {
                for i in shards.indices {
                    shards[i].x = shards[i].targetX
                    shards[i].y = shards[i].targetY
                    shards[i].rotation = shards[i].targetRotation
                    shards[i].opacity = 0
                }
            }

            try? await Task.sleep(for: .milliseconds(Int((totalDuration - impactTime) * 1000)))
            isPlaying = false
        }
    }

    private func easeInOutSine(_ x: Double) -> Double {
        -(cos(.pi * x) - 1.0) / 2.0
    }

    private func drawOrbitalHeart(
        context: GraphicsContext,
        center: CGPoint,
        scale: Double,
        fill: Color,
        stroke: Color
    ) {
        var p = Path()
        p.move(to: CGPoint(x: 100, y: 178))
        p.addCurve(to: CGPoint(x: 22, y: 68), control1: CGPoint(x: 100, y: 178), control2: CGPoint(x: 22, y: 126))
        p.addCurve(to: CGPoint(x: 74, y: 16), control1: CGPoint(x: 22, y: 36), control2: CGPoint(x: 47, y: 16))
        p.addCurve(to: CGPoint(x: 100, y: 36), control1: CGPoint(x: 91, y: 16), control2: CGPoint(x: 100, y: 28))
        p.addCurve(to: CGPoint(x: 126, y: 16), control1: CGPoint(x: 100, y: 28), control2: CGPoint(x: 109, y: 16))
        p.addCurve(to: CGPoint(x: 178, y: 68), control1: CGPoint(x: 153, y: 16), control2: CGPoint(x: 178, y: 36))
        p.addCurve(to: CGPoint(x: 100, y: 178), control1: CGPoint(x: 178, y: 126), control2: CGPoint(x: 100, y: 178))
        p.closeSubpath()

        let transform = CGAffineTransform(translationX: center.x, y: center.y)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -100, y: -100)
        let mapped = p.applying(transform)
        context.fill(mapped, with: .color(fill))
        context.stroke(mapped, with: .color(stroke), lineWidth: 3)
    }
}

private struct CollisionShard: Identifiable {
    let id = UUID()
    let color: Color
    let size: CGFloat
    var x: CGFloat
    var y: CGFloat
    let targetX: CGFloat
    let targetY: CGFloat
    var rotation: Double
    let targetRotation: Double
    var opacity: Double
}
