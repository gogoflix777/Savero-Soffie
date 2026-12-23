import SwiftUI

// MARK: - Gravi 2.5ms Sub-Stepped Mass-Spring-Damper Physics Engine
// Ported directly from gravi/src/spring.rs (Apple Dynamic Island overshoot spring constants)

struct SpringSolver: Sendable {
    var value: Double
    var velocity: Double = 0
    var target: Double
    var stiffness: Double
    var damping: Double
    var epsilon: Double

    /// Pixel / geometry spring (k = 360, c = 23.6, ζ ≈ 0.62 — juicy ~8% overshoot)
    static func pixel(_ initial: Double, stiffness: Double = 360.0, damping: Double = 23.6) -> SpringSolver {
        SpringSolver(
            value: initial,
            velocity: 0,
            target: initial,
            stiffness: stiffness,
            damping: damping,
            epsilon: 0.05
        )
    }

    /// Normalized unit / scale / rotation spring (k = 460, c = 25.2, ζ ≈ 0.59)
    static func unit(_ initial: Double, stiffness: Double = 460.0, damping: Double = 25.2) -> SpringSolver {
        SpringSolver(
            value: initial,
            velocity: 0,
            target: initial,
            stiffness: stiffness,
            damping: damping,
            epsilon: 0.0004
        )
    }

    /// Snappy button / jelly squish spring (k = 540, c = 23.8, ζ ≈ 0.51)
    static func button(_ initial: Double = 1.0) -> SpringSolver {
        SpringSolver(
            value: initial,
            velocity: 0,
            target: initial,
            stiffness: 540.0,
            damping: 23.8,
            epsilon: 0.0005
        )
    }

    /// Viscous liquid slosh spring (low damping for organic fluid ripple)
    static func slosh(_ initial: Double = 0.0, stiffness: Double = 135.0, damping: Double = 9.2) -> SpringSolver {
        SpringSolver(
            value: initial,
            velocity: 0,
            target: initial,
            stiffness: stiffness,
            damping: damping,
            epsilon: 0.002
        )
    }

    mutating func snap(_ newValue: Double) {
        value = newValue
        target = newValue
        velocity = 0
    }

    mutating func kick(value newValue: Double? = nil, velocity addVelocity: Double) {
        if let newValue {
            value = newValue
        }
        velocity += addVelocity
    }

    /// Fixed-horizon sub-stepped semi-implicit Euler integration (max 2.5ms per substep, 100% stable at 60-120Hz)
    mutating func step(dt: Double) {
        let clampedDt = min(max(dt, 0.0), 0.05)
        guard clampedDt > 0 else { return }
        let substeps = min(20, max(1, Int(ceil(clampedDt / 0.0025))))
        let h = clampedDt / Double(substeps)

        for _ in 0..<substeps {
            let accel = (target - value) * stiffness - velocity * damping
            velocity += accel * h
            value += velocity * h
        }

        if abs(target - value) < epsilon && abs(velocity) < epsilon * 12.0 {
            value = target
            velocity = 0
        }
    }

    var isSettled: Bool {
        abs(target - value) < epsilon && abs(velocity) < epsilon * 12.0
    }
}

// MARK: - Gravi Calibrated SwiftUI Spring Presets (Zero Sluggish Linear Transitions)

enum GraviMotion {
    /// Critically-damped smooth page, sheet, and layout morphs — 120Hz silky without wobble
    static let geo = Animation.spring(response: 0.35, dampingFraction: 0.88)

    /// Sliding Liquid Glass lens pills, sub-tabs, segmented controls
    static let ui = Animation.spring(response: 0.28, dampingFraction: 0.78)

    /// Snappy tactile tap squish & pop-back bounce
    static let btn = Animation.spring(response: 0.24, dampingFraction: 0.64)

    /// Floating popovers, iMessage + menu bloom, reaction tapbacks
    static let pop = Animation.spring(response: 0.30, dampingFraction: 0.68)

    /// Crisp opacity & crossfade transitions (zero spring-tail stutter)
    static let alpha = Animation.easeOut(duration: 0.20)

    /// Real-time finger scrubbing along Liquid Glass tab bars and sliders
    static let drag = Animation.interactiveSpring(response: 0.14, dampingFraction: 0.78)

    /// Playful Chibi head wiggle recoil
    static let wiggle = Animation.spring(response: 0.24, dampingFraction: 0.52)
}
