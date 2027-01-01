import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// MARK: - 0ms Immediate Touch Gesture Recognizer (Immune to ScrollView Hijacking!)

private final class ImmediateHeartTouchRecognizer: UIGestureRecognizer {
    private var startPoint: CGPoint = .zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard touches.count == 1, let first = touches.first else {
            state = .failed
            return
        }
        startPoint = first.location(in: view)
        // Entering .began immediately claims the touch cleanly before UIScrollView pan starts!
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let first = touches.first else { return }
        let p = first.location(in: view)
        let dist = hypot(p.x - startPoint.x, p.y - startPoint.y)
        if dist > 64 {
            state = .cancelled
        } else {
            state = .changed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .cancelled
    }

    override func reset() {
        super.reset()
        startPoint = .zero
    }
}

private struct HeartTouchPad: UIViewRepresentable {
    let onDown: () -> Void
    let onUp: (_ cancelled: Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDown: onDown, onUp: onUp)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isExclusiveTouch = true
        view.isMultipleTouchEnabled = false
        let rec = ImmediateHeartTouchRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTouch(_:)))
        rec.cancelsTouchesInView = false
        view.addGestureRecognizer(rec)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onDown = onDown
        context.coordinator.onUp = onUp
    }

    @MainActor
    final class Coordinator: NSObject {
        var onDown: () -> Void
        var onUp: (_ cancelled: Bool) -> Void

        init(onDown: @escaping () -> Void, onUp: @escaping (_ cancelled: Bool) -> Void) {
            self.onDown = onDown
            self.onUp = onUp
        }

        @objc func handleTouch(_ recognizer: UIGestureRecognizer) {
            switch recognizer.state {
            case .began:
                onDown()
            case .ended:
                onUp(false)
            case .cancelled, .failed:
                onUp(true)
            default:
                break
            }
        }
    }
}

// MARK: - 60fps Reference-Type Jelly Spring & Liquid Slosh Engine (Zero Stale Struct Capture!)

@MainActor
private final class HeartPhysicsEngine {
    enum Mode { case daily, meeting, locked }
    enum LeakTarget { case daily, meeting }
    enum LeakPhase { case swing, draining }

    // Visual lerped liquid levels (smoothly chase targets at 60fps!)
    var visualDaily: Double = 0
    var targetDaily: Double = 0
    var visualMeeting: Double = 0
    var targetMeeting: Double = 0

    // Gravi 2.5ms Sub-Stepped Mass-Spring-Damper Physics for Jelly + Slosh!
    var scaleXSpring = SpringSolver.unit(1.0, stiffness: 360.0, damping: 20.5)
    var scaleYSpring = SpringSolver.unit(1.0, stiffness: 360.0, damping: 20.5)
    var sloshSpring = SpringSolver.slosh(0.0, stiffness: 135.0, damping: 9.2)
    var waveEnergy: Double = 1.0

    var scaleX: Double { max(0.86, min(1.16, scaleXSpring.value)) }
    var scaleY: Double { max(0.86, min(1.16, scaleYSpring.value)) }
    var sloshAngle: Double { max(-26.0, min(26.0, sloshSpring.value)) }

    // Post-Leak Reset Guards (prevents golden/daily liquid snapping back to 100% right after Hammer Leak!)
    var dailyResetGuardUntil: TimeInterval = 0
    var meetingResetGuardUntil: TimeInterval = 0

    // Continuous Wave Phases
    var wavePhaseFront: Double = 0
    var wavePhaseMid: Double = 1.2
    var wavePhaseBack: Double = 2.4
    var meetingPhaseFront: Double = 0
    var meetingPhaseBack: Double = 1.4

    // Touch & Hold State
    var isHolding = false
    var holdStartedAt: TimeInterval = 0
    var holdOriginDaily: Double = 0
    var holdOriginMeeting: Double = 0
    var holdMode: Mode = .daily
    var lastSoundTickAt: TimeInterval = 0
    var lastHapticTickAt: TimeInterval = 0
    var lastStorePushAt: TimeInterval = 0
    var didHit100DuringHold = false

    // Hammer Leak State
    var leakPhase: LeakPhase?
    var leakTarget: LeakTarget?
    var leakStartedAt: TimeInterval = 0
    var leakStartValue: Double = 0
    var leakDuration: Double = 1.4

    var isActivePhysics: Bool {
        isHolding || leakPhase != nil || !scaleXSpring.isSettled || !scaleYSpring.isSettled || !sloshSpring.isSettled || abs(visualDaily - targetDaily) > 0.25 || abs(visualMeeting - targetMeeting) > 0.25
    }

    var lastFrameTime: TimeInterval = 0
    var initialized = false

    func syncExternal(daily: Double, meeting: Double) {
        let now = Date().timeIntervalSinceReferenceDate
        if !initialized {
            initialized = true
            visualDaily = daily
            targetDaily = daily
            visualMeeting = meeting
            targetMeeting = meeting
            return
        }
        guard !isHolding && leakPhase == nil else { return }

        // Respect Post-Leak Reset Guards so stale external 100% never refills leaked heart!
        if now < dailyResetGuardUntil {
            if daily <= 0.5 {
                dailyResetGuardUntil = 0
                targetDaily = 0
            }
        } else {
            targetDaily = daily
        }

        if now < meetingResetGuardUntil {
            if meeting <= 0.5 {
                meetingResetGuardUntil = 0
                targetMeeting = 0
            }
        } else {
            targetMeeting = meeting
        }
    }

    func isDailyGuarded(now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> Bool {
        now < dailyResetGuardUntil
    }

    func isMeetingGuarded(now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> Bool {
        now < meetingResetGuardUntil
    }

    func impulseTap(towardRight: Bool = true) {
        scaleXSpring.kick(velocity: 2.3)
        scaleYSpring.kick(velocity: -2.1)
        sloshSpring.kick(velocity: towardRight ? 42.0 : -42.0)
        waveEnergy = min(2.8, waveEnergy + 0.95)
    }

    func impulseImpact() {
        scaleXSpring.kick(velocity: 3.4)
        scaleYSpring.kick(velocity: -3.0)
        sloshSpring.kick(velocity: 68.0)
        waveEnergy = 2.8
    }

    func step(
        now: TimeInterval,
        isMutualMeeting: Bool,
        onProgressPush: (Double, Bool) -> Void,
        onMeetingPush: (Double, Bool) -> Void,
        onHit100: () -> Void,
        onLeakComplete: (LeakTarget) -> Void
    ) {
        let dt: Double
        if lastFrameTime == 0 {
            dt = 1.0 / 60.0
        } else {
            dt = min(0.05, max(0.001, now - lastFrameTime))
        }
        lastFrameTime = now

        // 1. Active Hold Continuous Fill (0ms lag, frame-exact elapsed math)
        if isHolding && leakPhase == nil {
            let held = now - holdStartedAt
            if held >= 0.145 {
                let fillSec = held - 0.145
                scaleXSpring.target = 1.09 + sin(held * 22.0) * 0.022
                scaleYSpring.target = 0.91 - sin(held * 22.0) * 0.022
                waveEnergy = min(2.8, waveEnergy + 4.0 * dt)

                if holdMode == .daily && !didHit100DuringHold {
                    let next = min(100.0, holdOriginDaily + fillSec * 32.0)
                    targetDaily = next
                    if now - lastSoundTickAt >= 0.085 {
                        lastSoundTickAt = now
                        SoundEngine.shared.playBubbleTick(ratio: next / 100.0, viscous: false)
                    }
                    if now - lastHapticTickAt >= 0.25 {
                        lastHapticTickAt = now
                        Haptics.tap()
                    }
                    if next >= 100.0 {
                        didHit100DuringHold = true
                        isHolding = false
                        scaleXSpring.target = 1.0
                        scaleYSpring.target = 1.0
                        scaleXSpring.kick(velocity: 3.0)
                        scaleYSpring.kick(velocity: -2.6)
                        sloshSpring.kick(velocity: 55.0)
                        onProgressPush(100.0, true)
                        onHit100()
                    } else if now - lastStorePushAt >= 0.45 {
                        lastStorePushAt = now
                        onProgressPush(next, false)
                    }
                } else if holdMode == .meeting && !didHit100DuringHold {
                    let nextM = min(100.0, holdOriginMeeting + fillSec * 22.0)
                    targetMeeting = nextM
                    if now - lastSoundTickAt >= 0.095 {
                        lastSoundTickAt = now
                        SoundEngine.shared.playBubbleTick(ratio: nextM / 100.0, viscous: true)
                    }
                    if now - lastHapticTickAt >= 0.28 {
                        lastHapticTickAt = now
                        Haptics.tap()
                    }
                    if nextM >= 100.0 {
                        didHit100DuringHold = true
                        isHolding = false
                        scaleXSpring.target = 1.0
                        scaleYSpring.target = 1.0
                        scaleXSpring.kick(velocity: 3.2)
                        scaleYSpring.kick(velocity: -2.8)
                        sloshSpring.kick(velocity: 58.0)
                        onMeetingPush(100.0, true)
                        onHit100()
                    } else if now - lastStorePushAt >= 0.45 {
                        lastStorePushAt = now
                        onMeetingPush(nextM, false)
                    }
                }
            }
        }

        // 2. Active Hammer Draining Leak
        if leakPhase == .draining, let target = leakTarget {
            let p = min(1.0, (now - leakStartedAt) / max(0.2, leakDuration))
            let eased: Double = target == .meeting
                ? (p < 0.35 ? 1.4 * p * p : 1.0 - pow(1.0 - p, 2.2))
                : (1.0 - pow(1.0 - p, 1.65))
            let liveVal = max(0, leakStartValue * (1.0 - eased))
            waveEnergy = min(2.8, waveEnergy + 3.5 * dt)
            let shudder = sin(p * 36.0) * 0.025
            scaleXSpring.target = 0.96 + shudder
            scaleYSpring.target = 1.04 - shudder

            if target == .meeting {
                targetMeeting = liveVal
                visualMeeting = liveVal
            } else {
                targetDaily = liveVal
                visualDaily = liveVal
            }

            if p >= 1.0 {
                // CRITICAL: Lock reset guard & force exact 0.0 BEFORE clearing leakPhase!
                // Eliminates the 1-frame race where syncExternal() snapped leaked gold back to 100%!
                if target == .meeting {
                    targetMeeting = 0
                    visualMeeting = 0
                    meetingResetGuardUntil = now + 4.0
                } else {
                    targetDaily = 0
                    visualDaily = 0
                    dailyResetGuardUntil = now + 4.0
                }
                leakPhase = nil
                leakTarget = nil
                scaleXSpring.target = 1.0
                scaleYSpring.target = 1.0
                scaleXSpring.kick(velocity: 1.8)
                scaleYSpring.kick(velocity: -1.6)
                onLeakComplete(target)
            }
        }

        // 3. Smooth Liquid Level Lerp (Exact Web Physics!)
        let dailyLerp = min(1.0, dt * 10.0)
        visualDaily += (targetDaily - visualDaily) * dailyLerp
        if abs(targetDaily - visualDaily) < 0.05 { visualDaily = targetDaily }

        let meetingLerp = min(1.0, dt * 5.0) // Heavier viscous honey
        visualMeeting += (targetMeeting - visualMeeting) * meetingLerp
        if abs(targetMeeting - visualMeeting) < 0.05 { visualMeeting = targetMeeting }

        // 4. Gravi Sub-Stepped 2.5ms Jelly Spring + Heartbeat Pulse
        var beatPulse = 0.0
        if visualDaily >= 70 && !isHolding && leakPhase == nil {
            let speed = isMutualMeeting ? 6.0 : 4.5
            beatPulse = pow(max(0, sin(now * speed)), 8) * 0.048
        }

        let prevTargetX = scaleXSpring.target
        let prevTargetY = scaleYSpring.target
        scaleXSpring.target = prevTargetX + beatPulse
        scaleYSpring.target = prevTargetY + beatPulse
        scaleXSpring.step(dt: dt)
        scaleYSpring.step(dt: dt)
        scaleXSpring.target = prevTargetX
        scaleYSpring.target = prevTargetY

        // 5. Gravi Sub-Stepped Liquid Slosh & Wave Phase Progression
        sloshSpring.target = 0.0
        sloshSpring.step(dt: dt)

        if !isHolding && leakPhase != .draining {
            waveEnergy = max(1.0, waveEnergy - dt * 1.15)
        }
        let lvMult = visualDaily >= 70 ? 1.35 : (visualDaily >= 30 ? 1.15 : 1.0)
        wavePhaseFront += dt * (3.6 + waveEnergy * 1.35) * lvMult
        wavePhaseMid += dt * (2.8 + waveEnergy * 1.15) * lvMult
        wavePhaseBack -= dt * (2.5 + waveEnergy * 1.0) * lvMult

        let vMult = (leakPhase == .draining && leakTarget == .meeting) ? 1.65 : 1.0
        meetingPhaseFront += dt * (0.95 + waveEnergy * 0.25) * vMult
        meetingPhaseBack -= dt * (0.68 + waveEnergy * 0.18) * vMult
    }
}

// MARK: - Complete 4-Mode Romantic Interactive Liquid Heart (Exact Web Physics + Cute Gloss)

struct InteractiveLiquidHeartView: View {
    let profile: CoupleProfile
    let dailyPercentage: Double
    let meetingPercentage: Double
    let isMeetingLocked: Bool
    let isMutualMeeting: Bool
    var heartScale: CGFloat = 0.86
    let onProgressUpdate: (Double, Bool) -> Void
    let onMeetingUpdate: (Double, Bool) -> Void
    let onResetDaily: () -> Void
    let onCancelMeeting: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSceneTimelineActive) private var isTimelineActive

    @State private var engine = HeartPhysicsEngine()
    @State private var tapBursts: [HeartTapBurst] = []
    @State private var celebrating = false
    @State private var leakPhaseUI: HeartPhysicsEngine.LeakPhase?
    @State private var leakTargetUI: HeartPhysicsEngine.LeakTarget?
    @State private var hammerImpactFlash = false
    @State private var hammerGoldMorphSpin: Double = 0
    @State private var wasMeetingHammer = false
    @State private var tapToggleSide = false

    private var hammerTargetStage: HeartPhysicsEngine.LeakTarget? {
        let now = Date().timeIntervalSinceReferenceDate
        let hasMeeting = !engine.isMeetingGuarded(now: now) && (meetingPercentage > 0.5 || isMeetingLocked || engine.visualMeeting > 1.0)
        if hasMeeting { return .meeting }
        let hasDaily = !engine.isDailyGuarded(now: now) && (dailyPercentage > 0.5 || engine.visualDaily > 1.0)
        if hasDaily { return .daily }
        return nil
    }

    var body: some View {
        ZStack {
            // Soft Romantic Aura behind Heart when filling / full
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            (isMutualMeeting ? SemanticPalette.warningBright : ThemeEngine.shared.accent)
                                .opacity(scheme == .dark ? 0.30 : 0.26),
                            .clear
                        ],
                        center: .center,
                        startRadius: 12,
                        endRadius: 96
                    )
                )
                .frame(width: 192, height: 192)
                .offset(y: -16)
                .allowsHitTesting(false)

            // Celebration shockwave rings on 100%
            if celebrating {
                ForEach(0..<3, id: \.self) { idx in
                    Circle()
                        .stroke(
                            idx == 1 ? SemanticPalette.warningBright : ThemeEngine.shared.accent,
                            lineWidth: 2.8
                        )
                        .frame(width: 162, height: 162)
                        .scaleEffect(celebrating ? 1.56 + CGFloat(idx) * 0.24 : 0.60)
                        .opacity(celebrating ? 0 : 0.85)
                        .animation(.easeOut(duration: 1.0).delay(Double(idx) * 0.13), value: celebrating)
                        .offset(y: -16)
                }
                .allowsHitTesting(false)
            }

            // Adaptive 30fps idle / 60fps interactive Physics + Canvas Renderer (Zero per-frame GPU blur, ThermalGuard-aware!)
            let thermal = ThermalGuard.shared
            let heartInterval = thermal.animationInterval(
                normalFps: (engine.isActivePhysics || celebrating) ? 60.0 : 30.0,
                constrainedFps: (engine.isActivePhysics || celebrating) ? 30.0 : 15.0
            )
            TimelineView(.animation(minimumInterval: heartInterval, paused: !isTimelineActive || thermal.isCritical)) { timeline in
                let now = timeline.date.timeIntervalSinceReferenceDate
                let _ = stepPhysics(now: now)
                let floatY = sin(now * 2.1) * 5.5 + cos(now * 1.1) * 1.3
                let floatRot = sin(now * 1.3) * 1.6
                let prox = max(0, min(1, (floatY + 6.8) / 13.6))

                let dPct = engine.visualDaily
                let mPct = engine.visualMeeting

                ZStack {
                    // Dynamic Rosy / Golden Floor Light Reflection synced to floatY (soft RadialGradient — zero live Gaussian blur!)
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    (isMutualMeeting || mPct > 10 ? SemanticPalette.warningBright : ThemeEngine.shared.accent)
                                        .opacity(0.24 + prox * 0.42),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 4,
                                endRadius: 62
                            )
                        )
                        .frame(width: 122, height: 15)
                        .scaleEffect(x: (0.78 + prox * 0.28) * engine.scaleX, y: 0.76 + prox * 0.30)
                        .offset(y: 78)

                    // Heart + Triple Waves + Bubbles + Sparkles + Cracks + Leak Stream
                    Canvas { context, size in
                        drawHeartScene(
                            context: context,
                            size: size,
                            t: now,
                            floatY: floatY,
                            floatRot: floatRot,
                            dailyPct: dPct,
                            meetingPct: mPct
                        )
                    }
                    .frame(width: 224, height: 256)

                    // Cute Rounded Center Readout
                    VStack(spacing: 1) {
                        if engine.leakPhase == .draining {
                            Text("\(Int(round(engine.leakTarget == .meeting ? mPct : dPct)))%")
                                .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                            Text(engine.leakTarget == .meeting
                                 ? AppStrings.t("Membatalkan...", en: "Clearing...")
                                 : AppStrings.t("Mereset hati...", en: "Resetting..."))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.94))
                        } else if isMutualMeeting {
                            Image(systemName: "sparkles")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                            Text(AppStrings.t("100% Bertemu", en: "100% Together"))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.26), radius: 2, y: 1)
                        } else if dPct >= 99.5 {
                            if isMeetingLocked {
                                Text("100%")
                                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                                Text(AppStrings.t("Tunggu \(profile.partner.rawValue)", en: "Waiting \(profile.partner.rawValue)"))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.95))
                            } else if mPct > 0.5 || engine.isHolding {
                                Text("\(Int(round(mPct)))%")
                                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                                Text(AppStrings.t("Mengisi bertemu...", en: "Filling meetup..."))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.95))
                            } else {
                                Text("100%")
                                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                                Text(AppStrings.t("Tahan bertemu", en: "Hold to meet"))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.95))
                            }
                        } else {
                            let isFilledMid = dPct > 45
                            Text("\(Int(round(dPct)))%")
                                .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(isFilledMid ? .white : ThemeEngine.shared.accent)
                                .shadow(color: .black.opacity(isFilledMid ? 0.22 : 0), radius: 3, y: 1)
                            Text(engine.isHolding
                                 ? AppStrings.t("Mengisi...", en: "Filling...")
                                 : AppStrings.t("Hati \(profile.rawValue)", en: "\(profile.rawValue)'s Heart"))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(isFilledMid ? .white.opacity(0.92) : ThemeEngine.shared.secondaryInk)
                        }
                    }
                    .scaleEffect(x: engine.scaleX, y: engine.scaleY)
                    .offset(y: -10 + floatY)
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                HeartTouchPad(
                    onDown: { beginTouch() },
                    onUp: { cancelled in endTouch(cancelled: cancelled) }
                )
                .frame(width: 184, height: 184)
                .offset(y: -18)
            }

            // Cute Tap Burst Particles
            ForEach(tapBursts) { burst in
                Image(systemName: burst.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(burst.color)
                    .offset(x: burst.dx, y: burst.dy - 18)
                    .opacity(burst.opacity)
                    .scaleEffect(burst.scale)
                    .allowsHitTesting(false)
            }

            // Hammer Impact Flash
            if hammerImpactFlash {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.white, SemanticPalette.warningBright, .clear],
                            center: .center,
                            startRadius: 2,
                            endRadius: 56
                        )
                    )
                    .frame(width: 112, height: 112)
                    .offset(y: -16)
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
            }

            // Swinging Hammer Actor during Smash
            if let phase = leakPhaseUI {
                HammerIconGraphic(isGold: leakTargetUI == .meeting)
                    .frame(width: 56, height: 56)
                    .rotationEffect(.degrees(phase == .swing ? 52 : -44))
                    .offset(
                        x: phase == .swing ? 66 : 16,
                        y: phase == .swing ? -46 : 8
                    )
                    .opacity(phase == .swing ? 1.0 : 0.0)
                    .animation(.spring(response: 0.24, dampingFraction: 0.62), value: phase)
                    .allowsHitTesting(false)
            }

            // Cute 3D Steel / Gold Hammer Reset Button (Bottom-Right of Heart)
            if let stage = hammerTargetStage, leakPhaseUI == nil {
                Button {
                    triggerHammerSmash(target: stage)
                } label: {
                    HammerIconGraphic(isGold: stage == .meeting)
                        .frame(width: 24, height: 24)
                        .padding(9)
                        .liquidGlassPill(
                            tint: stage == .meeting ? SemanticPalette.warningBright : ThemeEngine.shared.accent.opacity(0.35),
                            interactive: true
                        )
                        .rotationEffect(.degrees(hammerGoldMorphSpin))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
                .accessibilityLabel(stage == .meeting
                    ? AppStrings.t("Batalkan konfirmasi bertemu", en: "Cancel meetup confirmation")
                    : AppStrings.t("Reset hati harian", en: "Reset daily heart"))
                .offset(x: 68, y: 54)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 224, height: 256)
        .scaleEffect(heartScale)
        .frame(width: 204 * heartScale, height: 228 * heartScale)
        .onAppear {
            engine.syncExternal(daily: dailyPercentage, meeting: meetingPercentage)
        }
        .onChange(of: profile) { _, _ in
            engine.dailyResetGuardUntil = 0
            engine.meetingResetGuardUntil = 0
            engine.isHolding = false
            engine.leakPhase = nil
            engine.leakTarget = nil
            engine.initialized = false
            leakPhaseUI = nil
            leakTargetUI = nil
            engine.syncExternal(daily: dailyPercentage, meeting: meetingPercentage)
        }
        .onChange(of: dailyPercentage) { _, newVal in
            engine.syncExternal(daily: newVal, meeting: meetingPercentage)
        }
        .onChange(of: meetingPercentage) { _, newVal in
            engine.syncExternal(daily: dailyPercentage, meeting: newVal)
        }
        .onChange(of: hammerTargetStage == .meeting) { _, nowMeeting in
            if nowMeeting && !wasMeetingHammer {
                withAnimation(.spring(response: 0.62, dampingFraction: 0.62)) {
                    hammerGoldMorphSpin += 360
                }
                Haptics.medium()
                SoundEngine.shared.playSingleHeart100()
            }
            wasMeetingHammer = nowMeeting
        }
    }

    // MARK: - Per-Frame Physics Step

    private func stepPhysics(now: TimeInterval) {
        engine.step(
            now: now,
            isMutualMeeting: isMutualMeeting,
            onProgressPush: { pct, force in
                Task { @MainActor in onProgressUpdate(pct, force) }
            },
            onMeetingPush: { pct, force in
                Task { @MainActor in onMeetingUpdate(pct, force) }
            },
            onHit100: {
                Task { @MainActor in triggerDaily100Celebration() }
            },
            onLeakComplete: { finishedTarget in
                Task { @MainActor in
                    leakPhaseUI = nil
                    leakTargetUI = nil
                    if finishedTarget == .meeting {
                        onCancelMeeting()
                    } else {
                        onResetDaily()
                    }
                }
            }
        )
    }

    // MARK: - 60Hz Canvas Renderer (Centered Transform — Zero Clipping!)

    private func drawHeartScene(
        context: GraphicsContext,
        size: CGSize,
        t: Double,
        floatY: Double,
        floatRot: Double,
        dailyPct: Double,
        meetingPct: Double
    ) {
        // Shift coordinate system so exact 200x200 heart sits centered inside 224x256 canvas with room to bounce
        let originX: Double = 12.0
        let originY: Double = 10.0 + floatY

        // 1. Liquid Leak Discharge Stream BELOW Heart Tip
        if engine.leakPhase == .draining {
            let tipX = originX + 100.0
            let tipY = originY + 174.0
            if engine.leakTarget == .meeting {
                let stretch = sin(t * 8.2) * 5.0
                var column = Path()
                column.move(to: CGPoint(x: tipX - 4, y: tipY))
                column.addQuadCurve(to: CGPoint(x: tipX - 3, y: tipY + 46 + stretch), control: CGPoint(x: tipX, y: tipY + 22))
                column.addQuadCurve(to: CGPoint(x: tipX + 3, y: tipY + 46 + stretch), control: CGPoint(x: tipX, y: tipY + 60))
                column.addQuadCurve(to: CGPoint(x: tipX + 4, y: tipY), control: CGPoint(x: tipX, y: tipY + 22))
                column.closeSubpath()

                let honeyGrad = Gradient(colors: [
                    Color(red: 1.0, green: 0.97, blue: 0.84),
                    SemanticPalette.warningBright,
                    Color(red: 0.70, green: 0.33, blue: 0.04)
                ])
                context.fill(
                    column,
                    with: .linearGradient(honeyGrad, startPoint: CGPoint(x: tipX, y: tipY), endPoint: CGPoint(x: tipX, y: tipY + 64))
                )
                for i in 0..<3 {
                    let k = (t * 1.15 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0)
                    let r = (6.0 - Double(i) * 0.7) * (1.0 - k * 0.25)
                    let cx = tipX + Double(i - 1) * 2.8
                    let cy = tipY + 4.0 + k * 54.0
                    context.fill(
                        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                        with: .color(SemanticPalette.warningBright)
                    )
                }
            } else {
                let jetColor = profile == .soffie ? ThemeEngine.shared.accent : ThemeEngine.shared.accent
                for (idx, dx) in [-8.0, 0.0, 8.0].enumerated() {
                    var jet = Path()
                    jet.move(to: CGPoint(x: tipX, y: tipY))
                    jet.addLine(to: CGPoint(x: tipX + dx, y: tipY + (idx == 1 ? 60 : 52)))
                    context.stroke(
                        jet,
                        with: .color(jetColor.opacity(0.86)),
                        style: StrokeStyle(lineWidth: 2.8, lineCap: .round, dash: [8, 7], dashPhase: CGFloat(-t * 96))
                    )
                }
            }
        }

        // 2. Apply Jelly Scale & Gentle Float Tilt around EXACT optical center of Heart!
        var heartCtx = context
        let center = CGPoint(x: originX + 100, y: originY + 96)
        heartCtx.translateBy(x: center.x, y: center.y)
        heartCtx.rotate(by: .degrees(floatRot))
        heartCtx.scaleBy(x: engine.scaleX, y: engine.scaleY)
        heartCtx.translateBy(x: -center.x, y: -center.y)

        let heartOrigin = CGPoint(x: originX, y: originY)
        let heartPath = exactWebHeartPath(offset: heartOrigin)

        // Translucent Blush-Crystal Blown Glass Shell
        let shellGrad = Gradient(colors: [
            Color.white.opacity(scheme == .dark ? 0.18 : 0.88),
            ThemeEngine.shared.accent.opacity(0.35).opacity(scheme == .dark ? 0.18 : 0.34),
            Color.white.opacity(scheme == .dark ? 0.08 : 0.54)
        ])
        heartCtx.fill(
            heartPath,
            with: .linearGradient(
                shellGrad,
                startPoint: heartOrigin,
                endPoint: CGPoint(x: heartOrigin.x + 200, y: heartOrigin.y + 200)
            )
        )

        // Internal Clipped Liquid, Bubbles, Sparkles & Cracks
        heartCtx.drawLayer { layer in
            layer.clip(to: heartPath)
            let slosh = engine.sloshAngle * 0.45

            // Stage 1: Triple-Layer Daily Liquid
            if dailyPct > 0.3 {
                let liqY = heartOrigin.y + 184.0 - (dailyPct / 100.0) * 172.0
                let amp = (3.4 + engine.waveEnergy * 2.1) * (dailyPct > 98.5 ? 0.30 : 1.0)
                let isSof = profile == .soffie

                let backPath = wavePolygon(yLevel: liqY - 4.5, amp: amp * 1.15, freq: 0.036, phase: engine.wavePhaseBack, slosh: -slosh * 0.7, originX: originX, bottom: originY + 210)
                layer.fill(backPath, with: .color(isSof ? Color(red: 1.0, green: 0.83, blue: 0.90).opacity(0.72) : Color(red: 1.0, green: 0.62, blue: 0.76).opacity(0.64)))

                let midPath = wavePolygon(yLevel: liqY - 2.0, amp: amp * 0.92, freq: 0.041, phase: engine.wavePhaseMid, slosh: slosh * 0.85, originX: originX, bottom: originY + 210)
                layer.fill(midPath, with: .color(isSof ? Color(red: 0.88, green: 0.21, blue: 0.47).opacity(0.76) : Color(red: 0.62, green: 0.02, blue: 0.21).opacity(0.76)))

                let frontPath = wavePolygon(yLevel: liqY, amp: amp, freq: 0.046, phase: engine.wavePhaseFront, slosh: slosh, originX: originX, bottom: originY + 210)
                let frontGrad: Gradient
                if isMutualMeeting {
                    frontGrad = Gradient(colors: [
                        Color(red: 1.0, green: 0.96, blue: 0.72),
                        Color(red: 1.0, green: 0.46, blue: 0.66),
                        Color(red: 0.85, green: 0.02, blue: 0.28),
                        Color(red: 0.41, green: 0.01, blue: 0.13)
                    ])
                } else if isSof {
                    frontGrad = Gradient(colors: [
                        Color(red: 1.0, green: 0.77, blue: 0.85),
                        Color(red: 1.0, green: 0.36, blue: 0.59),
                        Color(red: 0.72, green: 0.08, blue: 0.32)
                    ])
                } else {
                    frontGrad = Gradient(colors: [
                        Color(red: 1.0, green: 0.44, blue: 0.64),
                        Color(red: 0.86, green: 0.05, blue: 0.30),
                        Color(red: 0.42, green: 0.02, blue: 0.14)
                    ])
                }
                layer.fill(
                    frontPath,
                    with: .linearGradient(frontGrad, startPoint: CGPoint(x: originX + 100, y: liqY), endPoint: CGPoint(x: originX + 100, y: heartOrigin.y + 186))
                )

                if dailyPct > 3 && dailyPct < 98.5 {
                    let crest = waveCrestLine(yLevel: liqY, amp: amp, freq: 0.046, phase: engine.wavePhaseFront, slosh: slosh, originX: originX)
                    layer.stroke(crest, with: .color(.white.opacity(0.72)), lineWidth: 2.3)
                }

                // 16 Rising (or Reverse-Draining) Bubbles
                let reverseDir = engine.leakPhase == .draining
                for i in 0..<16 {
                    let seed = Double(i) * 1.61803
                    let cycleSpeed = (0.34 + Double(i % 5) * 0.08) * (engine.isHolding ? 2.1 : 1.0)
                    let frac = (t * cycleSpeed + seed).truncatingRemainder(dividingBy: 1.0)
                    let span = max(8.0, (heartOrigin.y + 182.0) - (liqY + 6.0))
                    let by = reverseDir ? (liqY + 6.0 + frac * span) : (heartOrigin.y + 182.0 - frac * span)
                    let bx = heartOrigin.x + 40.0 + Double((i * 37) % 120) + sin(t * 2.3 + seed) * 4.5
                    let r = 1.6 + Double(i % 4) * 0.85
                    layer.fill(
                        Path(ellipseIn: CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)),
                        with: .color(.white.opacity(0.45))
                    )
                }

                // Cute Floating Sparkle Diamonds inside liquid (>= 25%, matching Web characterParticles)
                if dailyPct >= 25 {
                    for i in 0..<7 {
                        let seed = Double(i) * 2.31
                        let frac = (t * 0.24 + seed).truncatingRemainder(dividingBy: 1.0)
                        let span = max(12.0, (heartOrigin.y + 178.0) - (liqY + 12.0))
                        let py = heartOrigin.y + 178.0 - frac * span
                        let px = heartOrigin.x + 48.0 + Double((i * 43) % 104) + cos(t * 1.8 + seed) * 5.0
                        let s = 3.2 + Double(i % 3) * 1.1
                        var star = Path()
                        star.move(to: CGPoint(x: px, y: py - s))
                        star.addLine(to: CGPoint(x: px + s * 0.35, y: py - s * 0.35))
                        star.addLine(to: CGPoint(x: px + s, y: py))
                        star.addLine(to: CGPoint(x: px + s * 0.35, y: py + s * 0.35))
                        star.addLine(to: CGPoint(x: px, y: py + s))
                        star.addLine(to: CGPoint(x: px - s * 0.35, y: py + s * 0.35))
                        star.addLine(to: CGPoint(x: px - s, y: py))
                        star.addLine(to: CGPoint(x: px - s * 0.35, y: py - s * 0.35))
                        star.closeSubpath()
                        layer.fill(star, with: .color(.white.opacity(0.55)))
                    }
                }
            }

            // Stage 2: Viscous Golden Honey Meeting Layer
            if meetingPct > 0.3 {
                let my = heartOrigin.y + 184.0 - (meetingPct / 100.0) * 172.0
                let mAmp = (2.1 + min(1.6, engine.waveEnergy * 0.5)) * (meetingPct > 98.5 ? 0.28 : 1.0)
                let viscousSlosh = slosh * 0.42

                let backGold = wavePolygon(yLevel: my - 3.0, amp: mAmp * 1.1, freq: 0.026, phase: engine.meetingPhaseBack, slosh: -viscousSlosh * 0.65, originX: originX, bottom: originY + 210)
                layer.fill(backGold, with: .color(Color(red: 1.0, green: 0.98, blue: 0.90).opacity(0.72)))

                let frontGold = wavePolygon(yLevel: my, amp: mAmp, freq: 0.032, phase: engine.meetingPhaseFront, slosh: viscousSlosh, originX: originX, bottom: originY + 210)
                let goldGrad = Gradient(colors: [
                    Color(red: 1.0, green: 0.97, blue: 0.84).opacity(0.97),
                    SemanticPalette.warningBright.opacity(0.95),
                    Color(red: 0.71, green: 0.33, blue: 0.04).opacity(0.96)
                ])
                layer.fill(frontGold, with: .linearGradient(goldGrad, startPoint: CGPoint(x: originX + 100, y: my), endPoint: CGPoint(x: originX + 100, y: heartOrigin.y + 186)))

                if meetingPct > 3 && meetingPct < 98.5 {
                    let gCrest = waveCrestLine(yLevel: my, amp: mAmp, freq: 0.032, phase: engine.meetingPhaseFront, slosh: viscousSlosh, originX: originX)
                    layer.stroke(gCrest, with: .color(Color(red: 1.0, green: 0.98, blue: 0.84).opacity(0.88)), lineWidth: 2.6)
                }
            }

            // Upwelling Core Glow during hold
            if engine.isHolding {
                let rad = 54.0 + sin(t * 20.0) * 10.0
                let ug = Gradient(colors: [
                    Color(red: 1.0, green: 0.95, blue: 0.76).opacity(0.72),
                    Color(red: 1.0, green: 0.54, blue: 0.72).opacity(0.32),
                    .clear
                ])
                layer.fill(
                    Path(ellipseIn: CGRect(x: heartOrigin.x + 100 - rad, y: heartOrigin.y + 172 - rad, width: rad * 2, height: rad * 2)),
                    with: .radialGradient(ug, center: CGPoint(x: heartOrigin.x + 100, y: heartOrigin.y + 172), startRadius: 4, endRadius: rad)
                )
            }

            // Cute Puffy Glass Specular Highlights
            var gloss = Path(ellipseIn: CGRect(x: heartOrigin.x + 44, y: heartOrigin.y + 39, width: 38, height: 21))
            let gc = CGPoint(x: heartOrigin.x + 63, y: heartOrigin.y + 49.5)
            gloss = gloss.applying(CGAffineTransform(translationX: gc.x, y: gc.y).rotated(by: -28 * .pi / 180).translatedBy(x: -gc.x, y: -gc.y))
            layer.fill(gloss, with: .color(.white.opacity(0.68)))
            layer.fill(Path(ellipseIn: CGRect(x: heartOrigin.x + 48, y: heartOrigin.y + 68, width: 9, height: 9)), with: .color(.white.opacity(0.50)))

            var rightArc = Path()
            rightArc.move(to: CGPoint(x: heartOrigin.x + 142, y: heartOrigin.y + 48))
            rightArc.addCurve(to: CGPoint(x: heartOrigin.x + 154, y: heartOrigin.y + 112), control1: CGPoint(x: heartOrigin.x + 158, y: heartOrigin.y + 64), control2: CGPoint(x: heartOrigin.x + 162, y: heartOrigin.y + 88))
            layer.stroke(rightArc, with: .color(.white.opacity(0.50)), style: StrokeStyle(lineWidth: 5, lineCap: .round))

            // Crystal Fracture Lines during Hammer Leak
            if engine.leakPhase == .draining {
                var cracks = Path()
                let ox = heartOrigin.x
                let oy = heartOrigin.y
                cracks.move(to: CGPoint(x: ox + 100, y: oy + 174))
                cracks.addLine(to: CGPoint(x: ox + 82, y: oy + 144))
                cracks.addLine(to: CGPoint(x: ox + 91, y: oy + 126))
                cracks.move(to: CGPoint(x: ox + 100, y: oy + 174))
                cracks.addLine(to: CGPoint(x: ox + 122, y: oy + 142))
                cracks.addLine(to: CGPoint(x: ox + 114, y: oy + 122))
                cracks.move(to: CGPoint(x: ox + 100, y: oy + 174))
                cracks.addLine(to: CGPoint(x: ox + 68, y: oy + 160))
                cracks.move(to: CGPoint(x: ox + 100, y: oy + 174))
                cracks.addLine(to: CGPoint(x: ox + 132, y: oy + 158))
                layer.stroke(cracks, with: .color(Color(red: 1.0, green: 0.98, blue: 0.84)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            }
        }

        // 3. Cute Glossy Pearl-Rose Outer Rim Stroke
        let rimGradient = Gradient(colors: [
            Color.white.opacity(0.96),
            (meetingPct > 5 || isMutualMeeting ? SemanticPalette.warningBright : ThemeEngine.shared.accent).opacity(0.65),
            Color.white.opacity(0.88)
        ])
        heartCtx.stroke(
            heartPath,
            with: .linearGradient(rimGradient, startPoint: heartOrigin, endPoint: CGPoint(x: heartOrigin.x + 200, y: heartOrigin.y + 200)),
            lineWidth: 3.4
        )
    }

    // MARK: - Touch Actions

    private func beginTouch() {
        guard engine.leakPhase == nil, !engine.isHolding else { return }

        let now = Date().timeIntervalSinceReferenceDate
        // Respect post-leak guard so touching right after leak starts cleanly at 0% instead of stale 100%!
        let startD = engine.isDailyGuarded(now: now) ? engine.targetDaily : max(dailyPercentage, engine.targetDaily)
        let startM = engine.isMeetingGuarded(now: now) ? engine.targetMeeting : max(meetingPercentage, engine.targetMeeting)
        let effectiveMeetingLocked = engine.isMeetingGuarded(now: now) ? false : isMeetingLocked

        // User intentionally touching heart to fill -> lift reset guards cleanly
        engine.dailyResetGuardUntil = 0
        engine.meetingResetGuardUntil = 0

        engine.holdOriginDaily = startD
        engine.holdOriginMeeting = startM
        engine.holdMode = startD < 100 ? .daily : (!effectiveMeetingLocked ? .meeting : .locked)
        engine.holdStartedAt = now
        engine.lastSoundTickAt = now
        engine.lastHapticTickAt = now
        engine.lastStorePushAt = now
        engine.didHit100DuringHold = false
        engine.isHolding = true
        engine.scaleXSpring.target = 1.085
        engine.scaleYSpring.target = 0.915
        engine.waveEnergy = min(2.8, engine.waveEnergy + 0.85)
        Haptics.tap()
    }

    private func endTouch(cancelled: Bool) {
        guard engine.isHolding else { return }
        let now = Date().timeIntervalSinceReferenceDate
        let heldFor = now - engine.holdStartedAt
        let mode = engine.holdMode
        let originD = engine.holdOriginDaily
        let originM = engine.holdOriginMeeting
        let hit100 = engine.didHit100DuringHold

        engine.isHolding = false
        engine.scaleXSpring.target = 1.0
        engine.scaleYSpring.target = 1.0
        tapToggleSide.toggle()
        engine.impulseTap(towardRight: tapToggleSide)

        guard !hit100 else { return }

        if !cancelled && heldFor < 0.16 {
            if mode == .daily {
                let next = min(100.0, originD + 5.0)
                engine.targetDaily = next
                onProgressUpdate(next, true)
                SoundEngine.shared.playHeartTap(ratio: next / 100.0)
                spawnTapBurstParticles()
                if next >= 100.0 {
                    triggerDaily100Celebration()
                }
            } else if mode == .meeting {
                let nextM = min(100.0, originM + 6.0)
                engine.targetMeeting = nextM
                onMeetingUpdate(nextM, true)
                SoundEngine.shared.playBubbleTick(ratio: nextM / 100.0, viscous: true)
                spawnTapBurstParticles()
                if nextM >= 100.0 {
                    triggerDaily100Celebration()
                }
            }
            return
        }

        if mode == .daily {
            onProgressUpdate(engine.targetDaily, true)
        } else if mode == .meeting {
            onMeetingUpdate(engine.targetMeeting, true)
        }
    }

    private func triggerDaily100Celebration() {
        Haptics.success()
        SoundEngine.shared.playSingleHeart100()
        celebrating = false
        withAnimation { celebrating = true }
        Task {
            try? await Task.sleep(for: .seconds(1.25))
            celebrating = false
        }
    }

    private func spawnTapBurstParticles() {
        let symbols = ["heart.fill", "sparkle", "star.fill", "heart.fill", "sparkle"]
        var batch: [HeartTapBurst] = []
        for idx in 0..<5 {
            let angle = (Double(idx) / 5.0) * .pi * 2.0 + Double.random(in: -0.3...0.3)
            batch.append(
                HeartTapBurst(
                    symbol: symbols[idx],
                    color: idx % 2 == 0 ? ThemeEngine.shared.accent : SemanticPalette.warningBright,
                    dx: 0,
                    dy: 0,
                    targetDx: CGFloat(cos(angle) * Double.random(in: 52...80)),
                    targetDy: CGFloat(sin(angle) * Double.random(in: 46...74) - 22),
                    opacity: 1,
                    scale: 0.65
                )
            )
        }
        tapBursts.append(contentsOf: batch)
        let ids = Set(batch.map(\.id))

        withAnimation(.easeOut(duration: 0.72)) {
            for idx in tapBursts.indices where ids.contains(tapBursts[idx].id) {
                tapBursts[idx].dx = tapBursts[idx].targetDx
                tapBursts[idx].dy = tapBursts[idx].targetDy
                tapBursts[idx].opacity = 0
                tapBursts[idx].scale = 1.25
            }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(760))
            tapBursts.removeAll { ids.contains($0.id) }
        }
    }

    private func triggerHammerSmash(target: HeartPhysicsEngine.LeakTarget) {
        guard engine.leakPhase == nil else { return }
        engine.isHolding = false
        engine.scaleXSpring.target = 1.0
        engine.scaleYSpring.target = 1.0
        let startVal = target == .meeting
            ? max(15, max(meetingPercentage, engine.visualMeeting))
            : max(10, max(dailyPercentage, engine.visualDaily))

        engine.leakTarget = target
        engine.leakStartValue = startVal
        engine.leakDuration = target == .meeting ? 2.15 : 1.35
        engine.leakPhase = .swing
        leakTargetUI = target
        leakPhaseUI = .swing
        Haptics.medium()

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            guard engine.leakPhase == .swing else { return }
            Haptics.heavy()
            SoundEngine.shared.playHammerImpact()
            withAnimation(GraviMotion.btn) {
                hammerImpactFlash = true
            }
            engine.impulseImpact()
            engine.leakStartedAt = Date().timeIntervalSinceReferenceDate
            engine.leakPhase = .draining
            leakPhaseUI = .draining

            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeOut(duration: 0.22)) {
                hammerImpactFlash = false
            }
        }
    }

    // MARK: - Heart & Wave Geometry

    private func exactWebHeartPath(offset o: CGPoint) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: o.x + 100, y: o.y + 178))
        p.addCurve(to: CGPoint(x: o.x + 22, y: o.y + 68), control1: CGPoint(x: o.x + 100, y: o.y + 178), control2: CGPoint(x: o.x + 22, y: o.y + 126))
        p.addCurve(to: CGPoint(x: o.x + 74, y: o.y + 16), control1: CGPoint(x: o.x + 22, y: o.y + 36), control2: CGPoint(x: o.x + 47, y: o.y + 16))
        p.addCurve(to: CGPoint(x: o.x + 100, y: o.y + 36), control1: CGPoint(x: o.x + 91, y: o.y + 16), control2: CGPoint(x: o.x + 100, y: o.y + 28))
        p.addCurve(to: CGPoint(x: o.x + 126, y: o.y + 16), control1: CGPoint(x: o.x + 100, y: o.y + 28), control2: CGPoint(x: o.x + 109, y: o.y + 16))
        p.addCurve(to: CGPoint(x: o.x + 178, y: o.y + 68), control1: CGPoint(x: o.x + 153, y: o.y + 16), control2: CGPoint(x: o.x + 178, y: o.y + 36))
        p.addCurve(to: CGPoint(x: o.x + 100, y: o.y + 178), control1: CGPoint(x: o.x + 178, y: o.y + 126), control2: CGPoint(x: o.x + 100, y: o.y + 178))
        p.closeSubpath()
        return p
    }

    private func wavePolygon(
        yLevel: Double,
        amp: Double,
        freq: Double,
        phase: Double,
        slosh: Double,
        originX: Double,
        bottom: Double
    ) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: originX - 20, y: bottom))
        path.addLine(to: CGPoint(x: originX - 20, y: yLevel))
        var lx: Double = -20
        while lx <= 220 {
            let tiltOffset = ((lx - 100.0) / 100.0) * slosh
            let y = yLevel + tiltOffset + sin(lx * freq + phase) * amp + cos(lx * freq * 1.8 - phase * 0.7) * (amp * 0.28)
            path.addLine(to: CGPoint(x: originX + lx, y: y))
            lx += 8
        }
        path.addLine(to: CGPoint(x: originX + 220, y: bottom))
        path.closeSubpath()
        return path
    }

    private func waveCrestLine(yLevel: Double, amp: Double, freq: Double, phase: Double, slosh: Double, originX: Double) -> Path {
        var path = Path()
        var started = false
        var lx: Double = 14
        while lx <= 186 {
            let tiltOffset = ((lx - 100.0) / 100.0) * slosh
            let y = yLevel + tiltOffset + sin(lx * freq + phase) * amp + cos(lx * freq * 1.8 - phase * 0.7) * (amp * 0.28)
            if !started {
                path.move(to: CGPoint(x: originX + lx, y: y))
                started = true
            } else {
                path.addLine(to: CGPoint(x: originX + lx, y: y))
            }
            lx += 6
        }
        return path
    }
}

private struct HeartTapBurst: Identifiable {
    let id = UUID()
    let symbol: String
    let color: Color
    var dx: CGFloat
    var dy: CGFloat
    let targetDx: CGFloat
    let targetDy: CGFloat
    var opacity: Double
    var scale: CGFloat
}

// MARK: - 3D Steel -> Gold Hammer Vector Graphic

struct HammerIconGraphic: View {
    let isGold: Bool

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let s = min(w, h) / 40.0

            var handle = Path(roundedRect: CGRect(x: 17 * s, y: 16 * s, width: 6 * s, height: 22 * s), cornerRadius: 3 * s)
            handle = handle.applying(CGAffineTransform(translationX: 20 * s, y: 20 * s).rotated(by: -0.62).translatedBy(x: -20 * s, y: -20 * s))
            let handleGrad = Gradient(colors: isGold
                ? [Color(red: 0.72, green: 0.42, blue: 0.12), Color(red: 0.45, green: 0.22, blue: 0.04)]
                : [Color(red: 0.58, green: 0.36, blue: 0.20), Color(red: 0.34, green: 0.19, blue: 0.09)]
            )
            ctx.fill(handle, with: .linearGradient(handleGrad, startPoint: CGPoint(x: 10 * s, y: 12 * s), endPoint: CGPoint(x: 34 * s, y: 36 * s)))

            var head = Path(roundedRect: CGRect(x: 7 * s, y: 7 * s, width: 22 * s, height: 11 * s), cornerRadius: 3.5 * s)
            head = head.applying(CGAffineTransform(translationX: 18 * s, y: 13 * s).rotated(by: -0.62).translatedBy(x: -18 * s, y: -13 * s))
            let headGrad = Gradient(colors: isGold
                ? [Color(red: 1.0, green: 0.96, blue: 0.72), SemanticPalette.warningBright, Color(red: 0.64, green: 0.34, blue: 0.04)]
                : [Color(red: 0.94, green: 0.96, blue: 0.99), Color(red: 0.62, green: 0.68, blue: 0.76), Color(red: 0.34, green: 0.38, blue: 0.46)]
            )
            ctx.fill(head, with: .linearGradient(headGrad, startPoint: CGPoint(x: 6 * s, y: 6 * s), endPoint: CGPoint(x: 28 * s, y: 20 * s)))
            ctx.stroke(head, with: .color(.white.opacity(0.65)), lineWidth: 1.0 * s)
        }
    }
}
