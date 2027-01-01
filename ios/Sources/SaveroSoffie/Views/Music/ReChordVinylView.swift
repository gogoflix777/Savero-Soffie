import SwiftUI
import UIKit

// MARK: - Dynamic Artwork Palette Extractor (Inspired by ReChord ArtworkPalette.kt)

struct VinylPalette: Equatable, Sendable {
    let bgDeep: Color
    let waxBase: Color
    let waxDark: Color
    let waxHighlight: Color
    let accent: Color

    static let obsidian = VinylPalette(
        bgDeep: Color(red: 0.06, green: 0.06, blue: 0.08),
        waxBase: Color(red: 0.12, green: 0.12, blue: 0.14),
        waxDark: Color(red: 0.05, green: 0.05, blue: 0.06),
        waxHighlight: Color(red: 0.34, green: 0.35, blue: 0.40),
        accent: Color(red: 0.92, green: 0.92, blue: 0.96)
    )

    static let emerald = VinylPalette(
        bgDeep: Color(red: 0.05, green: 0.13, blue: 0.11),
        waxBase: Color(red: 0.16, green: 0.40, blue: 0.32),
        waxDark: Color(red: 0.07, green: 0.21, blue: 0.17),
        waxHighlight: Color(red: 0.46, green: 0.78, blue: 0.65),
        accent: Color(red: 0.46, green: 0.88, blue: 0.72)
    )

    static let roseGold = VinylPalette(
        bgDeep: Color(red: 0.15, green: 0.07, blue: 0.10),
        waxBase: Color(red: 0.48, green: 0.20, blue: 0.29),
        waxDark: Color(red: 0.22, green: 0.08, blue: 0.13),
        waxHighlight: Color(red: 0.88, green: 0.54, blue: 0.64),
        accent: Color(red: 0.96, green: 0.56, blue: 0.68)
    )

    static let midnightBlue = VinylPalette(
        bgDeep: Color(red: 0.05, green: 0.08, blue: 0.16),
        waxBase: Color(red: 0.16, green: 0.26, blue: 0.48),
        waxDark: Color(red: 0.07, green: 0.12, blue: 0.24),
        waxHighlight: Color(red: 0.46, green: 0.66, blue: 0.94),
        accent: Color(red: 0.52, green: 0.74, blue: 1.0)
    )

    static func resolve(mode: VinylColorMode, artwork: UIImage?) -> VinylPalette {
        switch mode {
        case .classicBlack: return .obsidian
        case .roseGold: return .roseGold
        case .emerald: return .emerald
        case .midnightBlue: return .midnightBlue
        case .matchArtwork:
            guard let artwork else { return .emerald }
            return extract(from: artwork)
        }
    }

    static func extract(from image: UIImage) -> VinylPalette {
        guard let cg = image.cgImage else { return .emerald }
        let side = 18
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .emerald
        }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        var bestHue: CGFloat = 0.44
        var bestSat: CGFloat = 0.45
        var bestScore: CGFloat = -1

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let r = CGFloat(pixels[idx]) / 255.0
            let g = CGFloat(pixels[idx + 1]) / 255.0
            let b = CGFloat(pixels[idx + 2]) / 255.0
            let a = CGFloat(pixels[idx + 3]) / 255.0
            guard a > 0.6 else { continue }
            var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
            UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &br, alpha: &al)
            // Prefer rich, mid-bright musical colors over muddy grays or clipped whites
            let brightScore = 1.0 - abs(br - 0.58) * 1.4
            let score = s * 1.45 + max(0, brightScore) * 0.75
            if score > bestScore && br > 0.14 && br < 0.94 {
                bestScore = score
                bestHue = h
                bestSat = max(0.28, min(0.72, s))
            }
        }

        let deep = Color(hue: bestHue, saturation: min(0.60, bestSat * 0.85), brightness: 0.13)
        let base = Color(hue: bestHue, saturation: min(0.58, bestSat * 0.82), brightness: 0.40)
        let dark = Color(hue: bestHue, saturation: min(0.62, bestSat * 0.90), brightness: 0.20)
        let hi = Color(hue: bestHue, saturation: max(0.22, bestSat * 0.65), brightness: 0.78)
        let acc = Color(hue: bestHue, saturation: max(0.32, bestSat * 0.78), brightness: 0.88)
        return VinylPalette(bgDeep: deep, waxBase: base, waxDark: dark, waxHighlight: hi, accent: acc)
    }
}

// MARK: - Oversized ReChord Interactive Vinyl + DJ Platter Spin + Draggable Tonearm

struct ReChordVinylStageView: View {
    let track: MusicTrack
    let palette: VinylPalette
    let finish: VinylFinish
    let isPlaying: Bool
    let progress: Double
    let durationSeconds: Double
    let currentTimeSeconds: Double
    let onScrubLive: (Double, Bool) -> Void

    // DJ Platter angular scrub state
    @State private var isDraggingPlatter = false
    @State private var platterLastAngle: Double? = nil
    @State private var platterManualDegrees: Double = 0
    @State private var platterScrubStartSeconds: Double = 0
    @State private var platterScrubTargetSeconds: Double = 0
    @State private var hapticAccumulatorDeg: Double = 0

    // Tonearm drag scrub state
    @State private var isDraggingTonearm = false
    @State private var tonearmDraftProgress: Double = 0

    private let hapticLight = UIImpactFeedbackGenerator(style: .light)
    private let hapticSoft = UIImpactFeedbackGenerator(style: .soft)

    private var displayedProgress: Double {
        if isDraggingTonearm { return tonearmDraftProgress }
        if isDraggingPlatter, durationSeconds > 0.5 {
            return min(1.0, max(0.0, platterScrubTargetSeconds / durationSeconds))
        }
        return progress
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let radius = min(w * 0.43, h * 0.47)
            let center = CGPoint(x: max(radius + 10, w * 0.41), y: h * 0.51)

            // Exact turntable kinematics: pivot sits beside upper-right platter rim & stylus sweeps strictly from outer groove (0.89r) to inner run-out (0.50r)!
            let pivot = CGPoint(x: min(w - 30, center.x + radius + 34), y: max(36, center.y - radius * 0.78))
            let pivotToCenterDist = max(1.0, hypot(center.x - pivot.x, center.y - pivot.y))
            let pivotToCenterRad = atan2(center.y - pivot.y, center.x - pivot.x)

            // Fixed effective tonearm length cleanly intersecting both outer (0.89r) & inner (0.50r) groove radii
            let effectiveArmLen = max(radius * 0.92, hypot(center.x + radius * 0.68 - pivot.x, center.y + radius * 0.30 - pivot.y))
            let headshellBend: CGFloat = 14.0
            let straightReach = sqrt(max(100.0, effectiveArmLen * effectiveArmLen - headshellBend * headshellBend))
            let bendCorrectionDeg = Double(atan2(headshellBend, straightReach) * 180.0 / .pi)

            let grooveTipAngleDeg: (CGFloat) -> Double = { targetGrooveR in
                let num = (pivotToCenterDist * pivotToCenterDist) + (effectiveArmLen * effectiveArmLen) - (targetGrooveR * targetGrooveR)
                let den = max(1.0, 2.0 * pivotToCenterDist * effectiveArmLen)
                let cosAlpha = min(0.998, max(-0.998, num / den))
                let alpha = acos(cosAlpha)
                return Double((pivotToCenterRad - alpha) * 180.0 / .pi)
            }

            let outerTipDeg = grooveTipAngleDeg(radius * 0.89)
            let innerTipDeg = grooveTipAngleDeg(radius * 0.50)
            let outerAngleDeg = outerTipDeg - bendCorrectionDeg
            let innerAngleDeg = innerTipDeg - bendCorrectionDeg
            let activeArmAngle = outerAngleDeg + (innerAngleDeg - outerAngleDeg) * displayedProgress
            let restAngle = outerAngleDeg - 13.0
            let currentArmAngle = (isPlaying || isDraggingTonearm || isDraggingPlatter) ? activeArmAngle : restAngle

            let thermal = ThermalGuard.shared

            ZStack(alignment: .topLeading) {
                // Static platter drop shadow hoisted OUTSIDE the 60fps TimelineView (eliminates 60x/sec live radius-24 GPU Gaussian blur!)
                Circle()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: radius * 2.02, height: radius * 2.02)
                    .blur(radius: 20)
                    .offset(x: 8, y: 14)
                    .position(center)
                    .allowsHitTesting(false)

                // 1. Spinning Interactive Vinyl Record Platter
                TimelineView(.animation(minimumInterval: thermal.animationInterval(normalFps: 60.0, constrainedFps: 30.0), paused: !isPlaying || isDraggingPlatter || thermal.isCritical)) { timeline in
                    let autoSpinDeg = isPlaying
                        ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10.8) * (360.0 / 10.8)
                        : 0.0
                    let totalRotation = autoSpinDeg + platterManualDegrees

                    ZStack {
                        // Wax + Grooves + Finish (rasterized via drawingGroup so rotation is a pure GPU matrix transform!)
                        VinylRecordCanvas(
                            finish: finish,
                            palette: palette,
                            radius: radius,
                            artworkURL: track.resolvedArtworkURL
                        )
                        .frame(width: radius * 2, height: radius * 2)
                        .drawingGroup()
                        .rotationEffect(.degrees(totalRotation))

                        // Glowing Active Groove Ring under Tonearm tip during scrub
                        let activeGrooveR = radius * (0.91 - 0.36 * displayedProgress)
                        Circle()
                            .trim(from: 0.03, to: isDraggingTonearm || isDraggingPlatter ? 0.22 : 0.10)
                            .stroke(
                                palette.accent.opacity(isDraggingTonearm || isDraggingPlatter ? 0.92 : 0.35),
                                style: StrokeStyle(lineWidth: isDraggingTonearm || isDraggingPlatter ? 2.6 : 1.2, lineCap: .round)
                            )
                            .frame(width: activeGrooveR * 2, height: activeGrooveR * 2)
                            .rotationEffect(.degrees(38))
                            .shadow(color: palette.accent.opacity(0.65), radius: 6)

                        // Center Album Label
                        if finish != .pictureDisc {
                            let labelD = radius * 0.82
                            Color(white: 0.14)
                                .frame(width: labelD, height: labelD)
                                .overlay {
                                    if let u = MusicPlayerEngine.shared.currentHDArtworkURL ?? track.resolvedArtworkURL {
                                        CachedRemoteImage(url: u, maxPixelSize: 1200) { img in
                                            img.resizable().scaledToFill()
                                        } placeholder: {
                                            palette.waxDark
                                        }
                                    } else {
                                        palette.waxDark
                                    }
                                }
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(.black.opacity(0.42), lineWidth: 2.5))
                                .rotationEffect(.degrees(totalRotation))
                        }

                        // Metallic Center Spindle Hole
                        Circle()
                            .fill(Color(white: 0.09))
                            .frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.2))
                    }
                    .position(center)
                    .contentShape(Circle().size(width: radius * 2, height: radius * 2).offset(x: center.x - radius, y: center.y - radius))
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { value in
                                let loc = value.location
                                let angle = atan2(loc.y - center.y, loc.x - center.x)
                                if !isDraggingPlatter {
                                    isDraggingPlatter = true
                                    platterLastAngle = angle
                                    platterScrubStartSeconds = currentTimeSeconds
                                    platterScrubTargetSeconds = currentTimeSeconds
                                    hapticAccumulatorDeg = 0
                                    hapticLight.prepare()
                                    hapticSoft.impactOccurred(intensity: 0.7)
                                }
                                if let prev = platterLastAngle {
                                    var delta = angle - prev
                                    if delta > .pi { delta -= 2 * .pi }
                                    if delta < -.pi { delta += 2 * .pi }
                                    let deltaDeg = delta * 180.0 / .pi
                                    platterManualDegrees += deltaDeg
                                    platterLastAngle = angle

                                    // 360° clockwise turn = +18s forward; counter-clockwise = rewind (authentic DJ jog feel!)
                                    let deltaSec = (deltaDeg / 360.0) * 18.0
                                    let maxDur = max(1.0, durationSeconds)
                                    platterScrubTargetSeconds = min(maxDur, max(0, platterScrubTargetSeconds + deltaSec))

                                    hapticAccumulatorDeg += abs(deltaDeg)
                                    if hapticAccumulatorDeg >= 14.0 {
                                        hapticAccumulatorDeg = 0
                                        hapticLight.impactOccurred(intensity: 0.45)
                                    }
                                    onScrubLive(platterScrubTargetSeconds, false)
                                }
                            }
                            .onEnded { _ in
                                let finalSec = platterScrubTargetSeconds
                                isDraggingPlatter = false
                                platterLastAngle = nil
                                hapticSoft.impactOccurred(intensity: 0.85)
                                onScrubLive(finalSec, true)
                            }
                    )
                }

                // 2. Curved Metallic S-Tonearm (Mathematically Exact Groove Tracking 0% -> 100% + Draggable!)
                tonearmLayer(
                    pivot: pivot,
                    reach: straightReach,
                    headshellBend: headshellBend,
                    angleDeg: currentArmAngle,
                    isLifted: !isPlaying && !isDraggingTonearm,
                    isDragging: isDraggingTonearm
                )
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if !isDraggingTonearm {
                                isDraggingTonearm = true
                                hapticLight.prepare()
                                hapticSoft.impactOccurred(intensity: 0.65)
                            }
                            let dx = value.location.x - pivot.x
                            let dy = value.location.y - pivot.y
                            let dragTipDeg = atan2(dy, dx) * 180.0 / .pi
                            let low = min(outerTipDeg, innerTipDeg)
                            let high = max(outerTipDeg, innerTipDeg)
                            let clamped = min(high, max(low, dragTipDeg))
                            let frac = (clamped - outerTipDeg) / max(1.0, innerTipDeg - outerTipDeg)
                            let boundedFrac = min(1.0, max(0.0, frac))
                            if abs(boundedFrac - tonearmDraftProgress) >= 0.03 {
                                hapticLight.impactOccurred(intensity: 0.40)
                            }
                            tonearmDraftProgress = boundedFrac
                            onScrubLive(boundedFrac * max(1.0, durationSeconds), false)
                        }
                        .onEnded { _ in
                            let target = tonearmDraftProgress * max(1.0, durationSeconds)
                            isDraggingTonearm = false
                            hapticSoft.impactOccurred(intensity: 0.85)
                            onScrubLive(target, true)
                        }
                )

                // 3. Floating DJ Scrub Time Pill (shows exact timestamp + +/- delta while spinning Vinyl or Tonearm!)
                if isDraggingPlatter || isDraggingTonearm {
                    let targetSec = isDraggingTonearm ? tonearmDraftProgress * max(1.0, durationSeconds) : platterScrubTargetSeconds
                    let deltaSec = targetSec - (isDraggingTonearm ? currentTimeSeconds : platterScrubStartSeconds)
                    let sign = deltaSec >= 0 ? "+" : "-"
                    HStack(spacing: 6) {
                        Image(systemName: isDraggingPlatter ? "record.circle.fill" : "dial.medium.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.accent)
                        Text(isDraggingPlatter ? "Vinyl" : "Tonearm")
                            .font(.system(size: 11, weight: .semibold))
                        Text("·")
                        Text(Self.formatSec(targetSec))
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                        Text("(\(sign)\(Int(abs(round(deltaSec))))d)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(palette.accent)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.74), in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.accent.opacity(0.55), lineWidth: 0.8))
                    .position(x: w * 0.50, y: 24)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }

    // MARK: - Brushed Metallic S-Tonearm Drawing

    private func tonearmLayer(
        pivot: CGPoint,
        reach: CGFloat,
        headshellBend: CGFloat,
        angleDeg: Double,
        isLifted: Bool,
        isDragging: Bool
    ) -> some View {
        ZStack(alignment: .topLeading) {
            // Tonearm Base Gimbal Mount (Top-Right)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.45))
                .frame(width: 46, height: 66)
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.8))
                .position(x: pivot.x, y: pivot.y + 6)

            // Rotating Arm Assembly (Inward Headshell Bend + Exact Stylus Tip Geometry)
            Canvas { ctx, _ in
                let rad = angleDeg * .pi / 180.0
                let dir = CGPoint(x: cos(rad), y: sin(rad))
                // +perp points inward (toward the platter spindle) so headshell aligns along the groove tangent
                let perp = CGPoint(x: -dir.y, y: dir.x)

                let tail = CGPoint(x: pivot.x - dir.x * 24, y: pivot.y - dir.y * 24)
                let mid1 = CGPoint(x: pivot.x + dir.x * (reach * 0.64) - perp.x * 3, y: pivot.y + dir.y * (reach * 0.64) - perp.x * 3)
                let elbow = CGPoint(x: pivot.x + dir.x * (reach * 0.84) + perp.x * (headshellBend * 0.42), y: pivot.y + dir.y * (reach * 0.84) + perp.y * (headshellBend * 0.42))
                let tip = CGPoint(x: pivot.x + dir.x * reach + perp.x * headshellBend, y: pivot.y + dir.y * reach + perp.y * headshellBend)

                // Soft shadow underneath arm (expands when lifted!)
                var shadowPath = Path()
                shadowPath.move(to: tail)
                shadowPath.addLine(to: mid1)
                shadowPath.addQuadCurve(to: tip, control: elbow)
                ctx.stroke(
                    shadowPath.offsetBy(dx: isLifted ? 6 : 3, dy: isLifted ? 10 : 5),
                    with: .color(.black.opacity(isLifted ? 0.36 : 0.45)),
                    style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)
                )

                // Brushed aluminum arm tube
                var armPath = Path()
                armPath.move(to: tail)
                armPath.addLine(to: mid1)
                armPath.addQuadCurve(to: tip, control: elbow)
                ctx.stroke(
                    armPath,
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.92), Color(white: 0.62), Color(white: 0.86)]),
                        startPoint: pivot,
                        endPoint: tip
                    ),
                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                )

                // Counterweight barrel behind pivot
                var cwPath = Path()
                cwPath.move(to: tail)
                cwPath.addLine(to: CGPoint(x: pivot.x - dir.x * 12, y: pivot.y - dir.y * 12))
                ctx.stroke(cwPath, with: .color(Color(white: 0.78)), style: StrokeStyle(lineWidth: 12, lineCap: .butt))

                // Cartridge Headshell aligned to stylus tip
                let hsStart = CGPoint(x: pivot.x + dir.x * (reach - 22) + perp.x * (headshellBend * 0.58), y: pivot.y + dir.y * (reach - 22) + perp.y * (headshellBend * 0.58))
                var hsPath = Path()
                hsPath.move(to: hsStart)
                hsPath.addLine(to: tip)
                ctx.stroke(
                    hsPath,
                    with: .color(isDragging ? palette.accent : Color(white: 0.14)),
                    style: StrokeStyle(lineWidth: 12, lineCap: .round)
                )

                // Tiny white stylus screws + stylus pinpoint indicator
                let dotPos = CGPoint(x: (hsStart.x + tip.x) * 0.5, y: (hsStart.y + tip.y) * 0.5)
                ctx.fill(Path(ellipseIn: CGRect(x: dotPos.x - 1.6, y: dotPos.y - 1.6, width: 3.2, height: 3.2)), with: .color(.white.opacity(0.88)))
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 1.8, y: tip.y - 1.8, width: 3.6, height: 3.6)), with: .color(palette.accent.opacity(0.92)))

                // Pivot Gimbal Bearing Cap
                ctx.fill(Path(ellipseIn: CGRect(x: pivot.x - 13, y: pivot.y - 13, width: 26, height: 26)), with: .color(Color(white: 0.82)))
                ctx.fill(Path(ellipseIn: CGRect(x: pivot.x - 6, y: pivot.y - 6, width: 12, height: 12)), with: .color(Color(white: 0.25)))
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.80), value: angleDeg)
            .animation(.spring(response: 0.35, dampingFraction: 0.82), value: isLifted)
        }
    }

    private static func formatSec(_ s: Double) -> String {
        let v = max(0, Int(round(s)))
        return String(format: "%d:%02d", v / 60, v % 60)
    }
}

// MARK: - 12 Vinyl Studio Finishes Renderer (Reusable for Full Player + Mini Preview Grid)

struct VinylRecordCanvas: View {
    let finish: VinylFinish
    let palette: VinylPalette
    let radius: CGFloat
    let artworkURL: URL?

    var body: some View {
        ZStack {
            if finish == .pictureDisc {
                Color(white: 0.12)
                    .overlay {
                        if let artworkURL = MusicPlayerEngine.shared.currentHDArtworkURL ?? artworkURL {
                            CachedRemoteImage(url: artworkURL, maxPixelSize: 1200) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                palette.waxBase
                            }
                        } else {
                            palette.waxBase
                        }
                    }
                    .clipShape(Circle())
            }

            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) / 2
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                let discPath = Path(ellipseIn: rect)

                // 1. Base Vinyl Wax Finish
                if finish != .pictureDisc {
                    switch finish {
                    case .goldRecord:
                        ctx.fill(discPath, with: .conicGradient(
                            Gradient(colors: [
                                Color(red: 0.65, green: 0.50, blue: 0.18),
                                Color(red: 0.96, green: 0.84, blue: 0.42),
                                Color(red: 0.54, green: 0.39, blue: 0.12),
                                Color(red: 0.94, green: 0.80, blue: 0.38),
                                Color(red: 0.65, green: 0.50, blue: 0.18)
                            ]),
                            center: c
                        ))
                    case .split:
                        ctx.fill(discPath, with: .conicGradient(
                            Gradient(stops: [
                                .init(color: palette.waxBase, location: 0.0),
                                .init(color: palette.waxBase, location: 0.495),
                                .init(color: palette.waxHighlight, location: 0.505),
                                .init(color: palette.waxHighlight, location: 1.0)
                            ]),
                            center: c
                        ))
                    case .pinwheel:
                        var stops: [Gradient.Stop] = []
                        let slices = 8
                        for i in 0..<slices {
                            let a = Double(i) / Double(slices)
                            let b = Double(i + 1) / Double(slices)
                            let col = (i % 2 == 0) ? palette.waxBase : palette.waxHighlight.opacity(0.82)
                            stops.append(.init(color: col, location: a + 0.002))
                            stops.append(.init(color: col, location: b - 0.002))
                        }
                        ctx.fill(discPath, with: .conicGradient(Gradient(stops: stops), center: c))
                    case .metallic:
                        ctx.fill(discPath, with: .conicGradient(
                            Gradient(colors: [
                                palette.waxDark, palette.waxHighlight, palette.waxDark,
                                palette.waxHighlight.opacity(0.9), palette.waxDark, palette.waxHighlight, palette.waxDark
                            ]),
                            center: c
                        ))
                    case .galaxy:
                        ctx.fill(discPath, with: .radialGradient(
                            Gradient(colors: [
                                palette.waxHighlight.opacity(0.75),
                                Color(red: 0.24, green: 0.14, blue: 0.38),
                                Color(red: 0.08, green: 0.09, blue: 0.18),
                                Color.black
                            ]),
                            center: CGPoint(x: c.x - r * 0.25, y: c.y - r * 0.20),
                            startRadius: r * 0.05,
                            endRadius: r * 1.15
                        ))
                        // Subtle stardust specs
                        for i in 0..<42 {
                            let ang = Double(i) * 2.39996
                            let dist = r * (0.44 + 0.50 * Double((i * 37) % 100) / 100.0)
                            let sx = c.x + cos(ang) * dist
                            let sy = c.y + sin(ang) * dist
                            let sz: CGFloat = (i % 4 == 0) ? 2.2 : 1.2
                            ctx.fill(Path(ellipseIn: CGRect(x: sx, y: sy, width: sz, height: sz)), with: .color(.white.opacity(0.65)))
                        }
                    case .translucent:
                        ctx.fill(discPath, with: .radialGradient(
                            Gradient(colors: [palette.waxHighlight.opacity(0.55), palette.waxBase.opacity(0.70), palette.waxDark.opacity(0.88)]),
                            center: c,
                            startRadius: r * 0.25,
                            endRadius: r
                        ))
                    case .smoked:
                        ctx.fill(discPath, with: .radialGradient(
                            Gradient(colors: [palette.waxHighlight.opacity(0.45), palette.waxDark.opacity(0.92), Color.black.opacity(0.96)]),
                            center: c,
                            startRadius: r * 0.30,
                            endRadius: r
                        ))
                    default:
                        ctx.fill(discPath, with: .radialGradient(
                            Gradient(colors: [palette.waxBase, palette.waxDark, palette.waxBase.opacity(0.92), palette.waxDark]),
                            center: c,
                            startRadius: r * 0.22,
                            endRadius: r
                        ))
                    }

                    // 2. Signature Pattern Overlays (Organic Marbled / Swirl / Splatter)
                    if finish == .marbled {
                        ctx.clip(to: discPath)
                        // Soft organic pressed-wax marbling clouds + subtle curved veins
                        let clouds: [(dx: CGFloat, dy: CGFloat, rad: CGFloat, op: Double, light: Bool)] = [
                            (-0.34, -0.26, 0.56, 0.24, true),
                            (0.32, 0.28, 0.62, 0.20, true),
                            (-0.18, 0.42, 0.48, 0.30, false),
                            (0.42, -0.22, 0.52, 0.26, false),
                            (0.05, -0.46, 0.42, 0.18, true),
                        ]
                        for cl in clouds {
                            let pt = CGPoint(x: c.x + r * cl.dx, y: c.y + r * cl.dy)
                            ctx.fill(
                                discPath,
                                with: .radialGradient(
                                    Gradient(colors: [
                                        (cl.light ? palette.waxHighlight : palette.waxDark).opacity(cl.op),
                                        .clear
                                    ]),
                                    center: pt,
                                    startRadius: 2,
                                    endRadius: r * cl.rad
                                )
                            )
                        }
                        for vein in 0..<4 {
                            let ang = Double(vein) * 1.48 + 0.4
                            var vp = Path()
                            let sPt = CGPoint(x: c.x + cos(ang) * r * 0.44, y: c.y + sin(ang) * r * 0.44)
                            let ePt = CGPoint(x: c.x + cos(ang + 1.05) * r * 0.96, y: c.y + sin(ang + 1.05) * r * 0.96)
                            let ctrl = CGPoint(x: c.x + cos(ang + 0.52) * r * 0.74, y: c.y + sin(ang + 0.52) * r * 0.74)
                            vp.move(to: sPt)
                            vp.addQuadCurve(to: ePt, control: ctrl)
                            ctx.stroke(
                                vp,
                                with: .color(palette.waxHighlight.opacity(0.14)),
                                style: StrokeStyle(lineWidth: r * 0.032, lineCap: .round)
                            )
                        }
                    } else if finish == .swirl {
                        ctx.clip(to: discPath)
                        for arm in 0..<4 {
                            let baseAngle = Double(arm) * (.pi / 2.0)
                            var sp = Path()
                            for step in 0...28 {
                                let t = Double(step) / 28.0
                                let rad = r * (0.28 + 0.72 * t)
                                let ang = baseAngle + t * 2.4
                                let pt = CGPoint(x: c.x + cos(ang) * rad, y: c.y + sin(ang) * rad)
                                if step == 0 { sp.move(to: pt) } else { sp.addLine(to: pt) }
                            }
                            ctx.stroke(sp, with: .color(palette.waxHighlight.opacity(0.34)), style: StrokeStyle(lineWidth: r * 0.09, lineCap: .round))
                        }
                    } else if finish == .splatter {
                        ctx.clip(to: discPath)
                        for i in 0..<28 {
                            let ang = Double(i) * 0.224399 * 2.0 + Double(i % 3) * 0.15
                            let len = r * (0.48 + 0.46 * Double((i * 53) % 100) / 100.0)
                            var p = Path()
                            p.move(to: CGPoint(x: c.x + cos(ang) * r * 0.35, y: c.y + sin(ang) * r * 0.35))
                            p.addLine(to: CGPoint(x: c.x + cos(ang) * len, y: c.y + sin(ang) * len))
                            ctx.stroke(p, with: .color(palette.waxHighlight.opacity(0.42)), style: StrokeStyle(lineWidth: CGFloat(1 + i % 4), lineCap: .round))
                        }
                    }
                }

                // 3. Authentic Micro-Grooves + Specular Conic Vinyl Sheen
                let grooveCount = r > 90 ? 22 : 8
                for i in 0..<grooveCount {
                    let frac = 0.45 + 0.51 * CGFloat(i) / CGFloat(max(1, grooveCount - 1))
                    let gr = r * frac
                    let gRect = CGRect(x: c.x - gr, y: c.y - gr, width: gr * 2, height: gr * 2)
                    let isTrackGap = (i == grooveCount / 3 || i == (grooveCount * 2) / 3)
                    ctx.stroke(
                        Path(ellipseIn: gRect),
                        with: .color(.white.opacity(isTrackGap ? 0.14 : 0.055)),
                        lineWidth: isTrackGap ? 1.1 : 0.55
                    )
                }

                // Twin diagonal specular light reflection cones (gives realistic vinyl plastic sheen!)
                ctx.fill(discPath, with: .conicGradient(
                    Gradient(stops: [
                        .init(color: .clear, location: 0.00),
                        .init(color: .white.opacity(0.14), location: 0.12),
                        .init(color: .clear, location: 0.24),
                        .init(color: .clear, location: 0.50),
                        .init(color: .white.opacity(0.14), location: 0.62),
                        .init(color: .clear, location: 0.74),
                        .init(color: .clear, location: 1.00)
                    ]),
                    center: c
                ))

                // Outer lip rim highlight
                ctx.stroke(discPath, with: .color(.white.opacity(0.20)), lineWidth: 1.2)
            }
        }
        .clipShape(Circle())
    }
}

// MARK: - Vinyl Studio Picker Sheet (Inspired by ReChord vinyl-studio.jpg)

struct VinylStudioSheetView: View {
    @Environment(\.dismiss) private var dismiss
    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }

    private var previewPalette: VinylPalette {
        VinylPalette.resolve(mode: music.vinylColorMode, artwork: music.currentArtworkUIImage)
    }

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Record Color Mode
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AppStrings.t("Warna Piringan", en: "Record Color"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.70))

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(VinylColorMode.allCases) { mode in
                                    let sel = music.vinylColorMode == mode
                                    Button {
                                        Haptics.selection()
                                        withAnimation(GraviMotion.ui) {
                                            music.setVinylColorMode(mode)
                                        }
                                    } label: {
                                        Text(mode.label)
                                            .font(.system(size: 12.5, weight: sel ? .bold : .medium))
                                            .foregroundStyle(sel ? .black : .white.opacity(0.84))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(sel ? Color.white : Color.white.opacity(0.11), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // 2. 12 Finishes Grid (Marbled, Swirl, Galaxy, Gold Record, Picture Disc, ...)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(AppStrings.t("Tekstur Piringan (12 Finish)", en: "Record Finish (12 Styles)"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.70))

                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(VinylFinish.allCases) { fin in
                                let sel = music.vinylFinish == fin
                                Button {
                                    Haptics.selection()
                                    withAnimation(GraviMotion.ui) {
                                        music.setVinylFinish(fin)
                                        if music.selectedSkin != .vinyl {
                                            music.setSkin(.vinyl)
                                        }
                                    }
                                } label: {
                                    VStack(spacing: 8) {
                                        ZStack {
                                            VinylRecordCanvas(
                                                finish: fin,
                                                palette: previewPalette,
                                                radius: 34,
                                                artworkURL: music.currentTrack?.resolvedArtworkURL
                                            )
                                            .frame(width: 68, height: 68)

                                            if fin != .pictureDisc {
                                                Circle()
                                                    .fill(previewPalette.accent.opacity(0.75))
                                                    .frame(width: 24, height: 24)
                                                    .overlay(Circle().fill(Color.black.opacity(0.6)).frame(width: 6, height: 6))
                                            }
                                        }

                                        Text(fin.label)
                                            .font(.system(size: 11.5, weight: sel ? .bold : .medium))
                                            .foregroundStyle(.white.opacity(sel ? 1.0 : 0.78))
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white.opacity(sel ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(sel ? Color.white : Color.white.opacity(0.10), lineWidth: sel ? 1.6 : 0.7)
                                    )
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.95))
                            }
                        }
                    }

                    Text(AppStrings.t("Tip DJ: Putar piringan Vinyl langsung pakai jari untuk maju/mundur detik lagu, atau geser jarum Tonearm untuk lompat cepat.", en: "DJ Tip: Spin the Vinyl platter with your finger to scrub live, or drag the Tonearm needle."))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.top, 4)
                }
                .padding(18)
            }
            .background(Color(red: 0.06, green: 0.06, blue: 0.08).ignoresSafeArea())
            .navigationTitle("Vinyl Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }
}
