import SwiftUI
import UIKit

// MARK: - Map 2.2.1 Crash-Free Pure CoreGraphics Retina Sprite Renderer for 3D Landmarks
// Zero SwiftUI.ImageRenderer (avoids re-entrant AttributeGraph crash inside MKMapView.updateUIView!)
// Zero UIHostingController per landmark -> silky 60fps panning on iPhone XR & iPhone 13!

enum ZenlyBuildingKind: Sendable {
    case house
    case kos
    case cafe
    case hospital
    case campus
    case gym
    case restaurant
    case generic

    static func resolve(for place: KnownPlace) -> ZenlyBuildingKind {
        let icon = (place.iconName ?? place.resolvedIconName).lowercased()
        let cat = (place.category ?? "").lowercased()
        let lbl = place.label.lowercased()

        if icon.contains("house") || cat.contains("rumah") || lbl.contains("rumah") { return .house }
        if icon.contains("bed") || cat.contains("kos") || lbl.contains("kos") || lbl.contains("kost") { return .kos }
        if icon.contains("cross") || lbl.contains("rs ") || lbl.hasPrefix("rs") || lbl.contains("rumah sakit") || lbl.contains("klinik") || lbl.contains("puskesmas") { return .hospital }
        if icon.contains("graduation") || lbl.contains("kampus") || lbl.contains("undip") || lbl.contains("unnes") || lbl.contains("udinus") || lbl.contains("univ") { return .campus }
        if icon.contains("cup") || cat.contains("kafe") || lbl.contains("kafe") || lbl.contains("cafe") || lbl.contains("kopi") || lbl.contains("coffee") || lbl.contains("kov") { return .cafe }
        if icon.contains("dumbbell") || lbl.contains("gym") || lbl.contains("fitness") { return .gym }
        if icon.contains("fork") || cat.contains("restoran") || lbl.contains("resto") || lbl.contains("warung") || lbl.contains("makan") { return .restaurant }
        return .generic
    }

    var primaryTint: Color {
        switch self {
        case .house: return SemanticPalette.landmarkHouse
        case .kos: return SemanticPalette.landmarkKos
        case .cafe: return SemanticPalette.landmarkCafe
        case .hospital: return SemanticPalette.landmarkHospital
        case .campus: return SemanticPalette.landmarkCampus
        case .gym: return SemanticPalette.landmarkGym
        case .restaurant: return SemanticPalette.landmarkResto
        case .generic: return SemanticPalette.landmarkGeneric
        }
    }

    var uiPrimaryTint: UIColor {
        switch self {
        case .house: return UIColor(red: 0.46, green: 0.40, blue: 0.94, alpha: 1)
        case .kos: return UIColor(red: 0.88, green: 0.36, blue: 0.58, alpha: 1)
        case .cafe: return UIColor(red: 0.90, green: 0.56, blue: 0.20, alpha: 1)
        case .hospital: return UIColor(red: 0.14, green: 0.72, blue: 0.56, alpha: 1)
        case .campus: return UIColor(red: 0.20, green: 0.54, blue: 0.96, alpha: 1)
        case .gym: return UIColor(red: 0.94, green: 0.34, blue: 0.34, alpha: 1)
        case .restaurant: return UIColor(red: 0.95, green: 0.46, blue: 0.22, alpha: 1)
        case .generic: return UIColor(red: 0.24, green: 0.64, blue: 0.96, alpha: 1)
        }
    }

    var badgeSymbol: String {
        switch self {
        case .house: return "house.fill"
        case .kos: return "bed.double.fill"
        case .cafe: return "cup.and.saucer.fill"
        case .hospital: return "cross.fill"
        case .campus: return "graduationcap.fill"
        case .gym: return "dumbbell.fill"
        case .restaurant: return "fork.knife"
        case .generic: return "mappin"
        }
    }
}

@MainActor
final class LandmarkSnapshotCache {
    static let shared = LandmarkSnapshotCache()
    private var cache: [String: UIImage] = [:]

    func image(for place: KnownPlace, isSelected: Bool, isNightLit: Bool, zoomLOD: MapZoomLOD = .close) -> UIImage {
        let th = ThemeEngine.shared
        let rgb = th.accentRGB
        let effectiveLOD: MapZoomLOD = isSelected ? .close : zoomLOD
        let key = "\(effectiveLOD.rawValue)|\(place.id)|\(place.label)|\(place.resolvedIconName)|\(isSelected)|\(isNightLit)|\(th.isLight)|\(rgb.hexString)"
        if let hit = cache[key] { return hit }

        let kind = ZenlyBuildingKind.resolve(for: place)
        let lblLower = place.label.lowercased()
        let accentUI: UIColor = {
            if lblLower.contains("soffie") || lblLower.contains("sofi") {
                return UIColor(
                    red: CGFloat(rgb.r) / 255.0,
                    green: CGFloat(rgb.g) / 255.0,
                    blue: CGFloat(rgb.b) / 255.0,
                    alpha: 1
                )
            }
            if lblLower.contains("savero") || lblLower.contains("vero") {
                return UIColor(red: 0.08, green: 0.50, blue: 1.00, alpha: 1)
            }
            return kind.uiPrimaryTint
        }()

        let surfaceUI = th.isLight
            ? UIColor(white: 1.0, alpha: 0.95)
            : UIColor(red: 0.12, green: 0.14, blue: 0.19, alpha: 0.95)
        let inkUI = th.isLight
            ? UIColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1.0)
            : UIColor(white: 0.96, alpha: 1.0)

        let img: UIImage
        switch effectiveLOD {
        case .far:
            img = Self.renderCompactDotSprite(kind: kind, accent: accentUI)
        case .medium:
            img = Self.renderCompactBadgeSprite(
                label: place.label,
                kind: kind,
                accent: accentUI,
                surfaceColor: surfaceUI,
                inkColor: inkUI
            )
        case .close:
            img = Self.renderDioramaSprite(
                label: place.label,
                kind: kind,
                accent: accentUI,
                surfaceColor: surfaceUI,
                inkColor: inkUI,
                isSelected: isSelected,
                isNightLit: isNightLit
            )
        }
        if cache.count > 140 { cache.removeAll() }
        cache[key] = img
        return img
    }

    // MARK: - Zoomed-Out Anti-Clutter CoreGraphics Sprites (Far Dot & Medium Badge)

    private static func renderCompactDotSprite(kind: ZenlyBuildingKind, accent: UIColor) -> UIImage {
        let size = CGSize(width: 28, height: 28)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = UIScreen.main.scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let badgeBg = kind == .hospital ? UIColor(red: 0.88, green: 0.11, blue: 0.28, alpha: 1) : accent
            let circleRect = CGRect(x: 4, y: 4, width: 20, height: 20)

            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3.5, color: UIColor.black.withAlphaComponent(0.24).cgColor)
            cg.setFillColor(badgeBg.cgColor)
            cg.fillEllipse(in: circleRect)
            cg.restoreGState()

            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(1.8)
            cg.strokeEllipse(in: circleRect)

            let symCfg = UIImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
            if let symImg = UIImage(systemName: kind.badgeSymbol, withConfiguration: symCfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let sz = symImg.size
                symImg.draw(in: CGRect(x: size.width * 0.5 - sz.width * 0.5, y: size.height * 0.5 - sz.height * 0.5, width: sz.width, height: sz.height))
            }
        }
    }

    private static func renderCompactBadgeSprite(
        label: String,
        kind: ZenlyBuildingKind,
        accent: UIColor,
        surfaceColor: UIColor,
        inkColor: UIColor
    ) -> UIImage {
        let font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: inkColor]
        let shortTitle = label.count > 13 ? String(label.prefix(12)) + "…" : label
        let textSize = (shortTitle as NSString).size(withAttributes: attrs)
        let pillW = min(108, max(54, textSize.width + 32))
        let pillH: CGFloat = 24
        let canvas = CGSize(width: pillW + 8, height: pillH + 10)

        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = UIScreen.main.scale
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let badgeBg = kind == .hospital ? UIColor(red: 0.88, green: 0.11, blue: 0.28, alpha: 1) : accent
            let pillRect = CGRect(x: 4, y: 3, width: pillW, height: pillH)
            let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillH * 0.5)

            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.18).cgColor)
            cg.setFillColor(surfaceColor.cgColor)
            cg.addPath(pillPath.cgPath)
            cg.fillPath()
            cg.restoreGState()

            cg.setStrokeColor(accent.withAlphaComponent(0.45).cgColor)
            cg.setLineWidth(0.9)
            cg.addPath(pillPath.cgPath)
            cg.strokePath()

            let iconRect = CGRect(x: pillRect.minX + 3, y: pillRect.midY - 9, width: 18, height: 18)
            cg.setFillColor(badgeBg.cgColor)
            cg.fillEllipse(in: iconRect)

            let symCfg = UIImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
            if let symImg = UIImage(systemName: kind.badgeSymbol, withConfiguration: symCfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let sz = symImg.size
                symImg.draw(in: CGRect(x: iconRect.midX - sz.width * 0.5, y: iconRect.midY - sz.height * 0.5, width: sz.width, height: sz.height))
            }

            let textX = iconRect.maxX + 5
            let textW = max(12, pillRect.maxX - textX - 7)
            let textRect = CGRect(x: textX, y: pillRect.midY - textSize.height * 0.5, width: textW, height: textSize.height)
            (shortTitle as NSString).draw(in: textRect, withAttributes: attrs)
        }
    }

    // MARK: - Pure CoreGraphics Isometric Diorama + Pill Label Renderer (< 0.2ms, 0 SwiftUI Graph Re-Entrancy!)

    private static func renderDioramaSprite(
        label: String,
        kind: ZenlyBuildingKind,
        accent: UIColor,
        surfaceColor: UIColor,
        inkColor: UIColor,
        isSelected: Bool,
        isNightLit: Bool
    ) -> UIImage {
        let totalW: CGFloat = 128
        let totalH: CGFloat = isSelected ? 96 : 82
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = UIScreen.main.scale

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: totalW, height: totalH), format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()

            let cx = totalW * 0.50
            let dioramaH: CGFloat = isSelected ? 68 : 56
            let plinthY = dioramaH * 0.78
            let plinthW: CGFloat = isSelected ? 32 : 26
            let plinthIsoY = plinthW * 0.46
            let plinthThick: CGFloat = 4.2

            // 1. Soft Ambient Occlusion Drop Shadow under diorama
            let shadowRect = CGRect(
                x: cx - plinthW * 1.15,
                y: plinthY - plinthIsoY * 0.45 + plinthThick,
                width: plinthW * 2.30,
                height: plinthIsoY * 1.85
            )
            if let shGrad = CGGradient(
                colorsSpace: cs,
                colors: [UIColor.black.withAlphaComponent(isSelected ? 0.34 : 0.26).cgColor, UIColor.clear.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                cg.saveGState()
                cg.addEllipse(in: shadowRect)
                cg.clip()
                let sc = CGPoint(x: cx, y: shadowRect.midY)
                cg.drawRadialGradient(shGrad, startCenter: sc, startRadius: 2, endCenter: sc, endRadius: plinthW * 1.15, options: [])
                cg.restoreGState()
            }

            // 2. 3D Isometric Base Plinth (Sidewalk / Garden Platform with Bevel Depth)
            let pBottom = CGPoint(x: cx, y: plinthY + plinthIsoY)
            let pLeft = CGPoint(x: cx - plinthW, y: plinthY)
            let pRight = CGPoint(x: cx + plinthW, y: plinthY)
            let pBack = CGPoint(x: cx, y: plinthY - plinthIsoY)

            let plinthLeftCol = isNightLit ? UIColor(red: 0.14, green: 0.19, blue: 0.28, alpha: 1) : UIColor(red: 0.74, green: 0.79, blue: 0.76, alpha: 1)
            let plinthRightCol = isNightLit ? UIColor(red: 0.09, green: 0.13, blue: 0.21, alpha: 1) : UIColor(red: 0.60, green: 0.66, blue: 0.64, alpha: 1)
            let plinthTopCol = isNightLit
                ? UIColor(red: 0.19, green: 0.25, blue: 0.35, alpha: 1)
                : (kind == .house || kind == .campus ? UIColor(red: 0.66, green: 0.87, blue: 0.66, alpha: 1) : UIColor(red: 0.91, green: 0.92, blue: 0.90, alpha: 1))

            fillQuad(cg, [pLeft, pBottom, pBottom.shifted(0, plinthThick), pLeft.shifted(0, plinthThick)], color: plinthLeftCol)
            fillQuad(cg, [pBottom, pRight, pRight.shifted(0, plinthThick), pBottom.shifted(0, plinthThick)], color: plinthRightCol)
            fillQuad(cg, [pBack, pRight, pBottom, pLeft], color: plinthTopCol)
            strokePoly(cg, [pBack, pRight, pBottom, pLeft], closed: true, color: UIColor.white.withAlphaComponent(isNightLit ? 0.18 : 0.65), width: 0.75)

            // Warm night spill light onto sidewalk plinth
            let warmGold = UIColor(red: 1.00, green: 0.88, blue: 0.52, alpha: 1)
            if isNightLit, let glowGrad = CGGradient(
                colorsSpace: cs,
                colors: [warmGold.withAlphaComponent(0.32).cgColor, UIColor.clear.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                let gc = CGPoint(x: cx, y: plinthY + plinthIsoY * 0.15)
                cg.drawRadialGradient(glowGrad, startCenter: gc, startRadius: 2, endCenter: gc, endRadius: plinthW * 0.78, options: [])
            }

            // 3. Sculpted Building Walls with Directional Lighting Gradients
            let bw = plinthW * 0.72
            let bIsoY = bw * 0.48
            let baseY = plinthY - 0.5
            let wallH: CGFloat = {
                switch kind {
                case .kos, .hospital, .generic: return dioramaH * 0.40
                case .campus: return dioramaH * 0.34
                default: return dioramaH * 0.31
                }
            }()

            let bBottom = CGPoint(x: cx, y: baseY + bIsoY)
            let bLeft = CGPoint(x: cx - bw, y: baseY)
            let bRight = CGPoint(x: cx + bw, y: baseY)
            let bTopMid = bBottom.shifted(0, -wallH)
            let bLeftTop = bLeft.shifted(0, -wallH)
            let bRightTop = bRight.shifted(0, -wallH)
            let bBackTop = CGPoint(x: cx, y: bTopMid.y - bIsoY * 2.0)

            let leftTopCol = isNightLit ? UIColor(red: 0.34, green: 0.38, blue: 0.48, alpha: 1) : UIColor(red: 1.00, green: 0.99, blue: 0.97, alpha: 1)
            let leftBotCol = isNightLit ? UIColor(red: 0.22, green: 0.26, blue: 0.36, alpha: 1) : UIColor(red: 0.91, green: 0.89, blue: 0.86, alpha: 1)
            let rightTopCol = isNightLit ? UIColor(red: 0.22, green: 0.25, blue: 0.34, alpha: 1) : UIColor(red: 0.85, green: 0.84, blue: 0.85, alpha: 1)
            let rightBotCol = isNightLit ? UIColor(red: 0.14, green: 0.17, blue: 0.25, alpha: 1) : UIColor(red: 0.73, green: 0.73, blue: 0.76, alpha: 1)

            fillQuadGradient(cg, cs: cs, [bLeft, bBottom, bTopMid, bLeftTop], from: bLeftTop, to: bBottom, c1: leftTopCol, c2: leftBotCol)
            fillQuadGradient(cg, cs: cs, [bBottom, bRight, bRightTop, bTopMid], from: bTopMid, to: bRight, c1: rightTopCol, c2: rightBotCol)
            strokePoly(cg, [bBottom, bTopMid], closed: false, color: UIColor.white.withAlphaComponent(isNightLit ? 0.20 : 0.72), width: 0.85)

            // 4. Category-Specific Facade Architecture
            let winFill = isNightLit ? warmGold : accent.withAlphaComponent(0.46)
            let winFrame = isNightLit ? UIColor.black.withAlphaComponent(0.35) : UIColor.white.withAlphaComponent(0.85)

            switch kind {
            case .house:
                let doorP = isoLerp(bLeft, bBottom, u: 0.34, dy: -wallH * 0.44)
                let doorRect = CGRect(x: doorP.x - 3.0, y: doorP.y, width: 6.0, height: wallH * 0.44)
                let doorCol = isNightLit ? UIColor(red: 0.48, green: 0.30, blue: 0.18, alpha: 1) : UIColor(red: 0.56, green: 0.35, blue: 0.22, alpha: 1)
                cg.setFillColor(doorCol.cgColor)
                cg.addPath(UIBezierPath(roundedRect: doorRect, cornerRadius: 2.2).cgPath)
                cg.fillPath()

                drawWindow(cg, center: isoLerp(bLeft, bBottom, u: 0.74, dy: -wallH * 0.48), size: CGSize(width: 5.5, height: 5.5), fill: winFill, frame: winFrame, glow: isNightLit)
                drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.32, dy: -wallH * 0.50), size: CGSize(width: 5.0, height: 5.2), fill: winFill.withAlphaComponent(0.92), frame: winFrame, glow: isNightLit)
                drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.72, dy: -wallH * 0.50), size: CGSize(width: 5.0, height: 5.2), fill: winFill.withAlphaComponent(0.88), frame: winFrame, glow: isNightLit)
                drawBush(cg, at: bLeft.shifted(-2.5, 1.5), isNightLit: isNightLit)
                drawBush(cg, at: bRight.shifted(2.0, 1.2), isNightLit: isNightLit)

            case .kos:
                for f in 0..<2 {
                    let yOff = -wallH * (f == 0 ? 0.28 : 0.72)
                    drawWindow(cg, center: isoLerp(bLeft, bBottom, u: 0.30, dy: yOff), size: CGSize(width: 4.8, height: 4.6), fill: winFill, frame: winFrame, glow: isNightLit)
                    drawWindow(cg, center: isoLerp(bLeft, bBottom, u: 0.72, dy: yOff), size: CGSize(width: 4.8, height: 4.6), fill: winFill, frame: winFrame, glow: isNightLit)
                    drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.34, dy: yOff), size: CGSize(width: 4.6, height: 4.6), fill: winFill.withAlphaComponent(0.90), frame: winFrame, glow: isNightLit)
                    drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.72, dy: yOff), size: CGSize(width: 4.6, height: 4.6), fill: winFill.withAlphaComponent(0.86), frame: winFrame, glow: isNightLit)
                }
                strokePoly(cg, [bLeft.shifted(-1.5, -wallH * 0.50), bBottom.shifted(-0.5, -wallH * 0.50)], closed: false, color: accent, width: 2.0)

            case .cafe, .restaurant:
                let gBL = isoLerp(bLeft, bBottom, u: 0.16, dy: -2.0)
                let gBR = isoLerp(bLeft, bBottom, u: 0.86, dy: -2.0)
                let glassCol = isNightLit ? warmGold.withAlphaComponent(0.92) : UIColor(red: 0.65, green: 0.86, blue: 0.96, alpha: 1)
                fillQuad(cg, [gBL, gBR, gBR.shifted(0, -wallH * 0.48), gBL.shifted(0, -wallH * 0.48)], color: glassCol)
                for s in 0..<4 {
                    let u0 = 0.08 + CGFloat(s) * 0.21
                    let a0 = isoLerp(bLeft, bBottom, u: u0, dy: -wallH * 0.56)
                    let a1 = isoLerp(bLeft, bBottom, u: u0 + 0.21, dy: -wallH * 0.56)
                    fillQuad(cg, [a0, a1, a1.shifted(-3.2, 4.2), a0.shifted(-3.2, 4.2)], color: s.isMultiple(of: 2) ? accent : UIColor(white: 0.98, alpha: 1))
                }
                drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.50, dy: -wallH * 0.45), size: CGSize(width: 7.5, height: 5.5), fill: winFill.withAlphaComponent(0.90), frame: winFrame, glow: isNightLit)

            case .hospital:
                let hospWin = isNightLit ? warmGold : UIColor(red: 0.14, green: 0.72, blue: 0.56, alpha: 0.50)
                for f in 0..<2 {
                    let yOff = -wallH * (f == 0 ? 0.30 : 0.70)
                    drawWindow(cg, center: isoLerp(bLeft, bBottom, u: 0.30, dy: yOff), size: CGSize(width: 5.0, height: 4.5), fill: hospWin, frame: winFrame, glow: isNightLit)
                    drawWindow(cg, center: isoLerp(bLeft, bBottom, u: 0.70, dy: yOff), size: CGSize(width: 5.0, height: 4.5), fill: hospWin, frame: winFrame, glow: isNightLit)
                    drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.50, dy: yOff), size: CGSize(width: 8.5, height: 4.5), fill: hospWin.withAlphaComponent(0.88), frame: winFrame, glow: isNightLit)
                }

            case .campus:
                let colColor = isNightLit ? UIColor(white: 0.74, alpha: 1) : UIColor.white
                for p in 0..<3 {
                    let baseP = isoLerp(bLeft, bBottom, u: 0.20 + CGFloat(p) * 0.30, dy: -1.5)
                    strokePoly(cg, [baseP, baseP.shifted(0, -wallH * 0.76)], closed: false, color: colColor, width: 2.8)
                }
                drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.34, dy: -wallH * 0.50), size: CGSize(width: 4.6, height: 6.5), fill: winFill, frame: winFrame, glow: isNightLit)
                drawWindow(cg, center: isoLerp(bBottom, bRight, u: 0.70, dy: -wallH * 0.50), size: CGSize(width: 4.6, height: 6.5), fill: winFill, frame: winFrame, glow: isNightLit)

            case .gym, .generic:
                for row in 0..<2 {
                    let yOff = -wallH * (row == 0 ? 0.30 : 0.68)
                    strokePoly(cg, [isoLerp(bLeft, bBottom, u: 0.12, dy: yOff), isoLerp(bLeft, bBottom, u: 0.88, dy: yOff)], closed: false, color: winFill, width: 3.4)
                    strokePoly(cg, [isoLerp(bBottom, bRight, u: 0.14, dy: yOff), isoLerp(bBottom, bRight, u: 0.86, dy: yOff)], closed: false, color: winFill.withAlphaComponent(0.84), width: 3.4)
                }
            }

            // 5. Sculpted 3D Roof (Pitched Overhang Gable vs Terraced Architectural Rooftop)
            switch kind {
            case .house, .restaurant, .campus:
                let ridgeH = dioramaH * 0.21
                let over: CGFloat = 2.6
                let ridgeFront = CGPoint(x: cx - bw * 0.10, y: bTopMid.y - ridgeH)
                let ridgeBack = CGPoint(x: cx + bw * 0.22, y: bBackTop.y - ridgeH * 0.42)

                strokePoly(cg, [bLeftTop, bTopMid, bRightTop], closed: false, color: UIColor.black.withAlphaComponent(0.18), width: 2.2)
                fillQuad(cg, [bLeftTop.shifted(-over, 1.8), bTopMid.shifted(0, 2.2), ridgeFront, ridgeBack], color: accent)
                fillQuad(cg, [bTopMid.shifted(0, 2.2), bRightTop.shifted(over, 1.8), ridgeBack, ridgeFront], color: accent.withAlphaComponent(0.75))
                strokePoly(cg, [ridgeFront, ridgeBack], closed: false, color: UIColor.white.withAlphaComponent(0.65), width: 1.2)

                if kind == .house {
                    let chim = CGRect(x: ridgeBack.x - 4, y: ridgeBack.y - 3, width: 4.5, height: 6.5)
                    cg.setFillColor((isNightLit ? UIColor(white: 0.35, alpha: 1) : UIColor(red: 0.72, green: 0.36, blue: 0.28, alpha: 1)).cgColor)
                    cg.addPath(UIBezierPath(roundedRect: chim, cornerRadius: 1.0).cgPath)
                    cg.fillPath()
                }

            default:
                let roofPts = [bTopMid.shifted(0, 1.2), bLeftTop.shifted(-1.5, 0.5), bBackTop.shifted(0, -1.0), bRightTop.shifted(1.5, 0.5)]
                fillQuad(cg, roofPts, color: accent)
                strokePoly(cg, roofPts, closed: true, color: UIColor.white.withAlphaComponent(0.55), width: 0.9)

                let insetPts = [bTopMid.shifted(0, -3.5), bLeftTop.shifted(4.5, 0), bBackTop.shifted(0, 3.5), bRightTop.shifted(-4.5, 0)]
                fillQuad(cg, insetPts, color: UIColor.white.withAlphaComponent(kind == .hospital ? 0.28 : 0.16))

                if kind == .hospital {
                    let heli = CGRect(x: cx - 5.5, y: bBackTop.y + bIsoY - 3.2, width: 11, height: 6.4)
                    cg.setStrokeColor(UIColor.white.withAlphaComponent(0.85).cgColor)
                    cg.setLineWidth(1.1)
                    cg.strokeEllipse(in: heli)
                }
            }

            // 6. Crisp Rooftop Category Emblem Crest
            let badgeSize: CGFloat = isSelected ? 17 : 15
            let badgeCenter = CGPoint(x: cx + (isSelected ? 17 : 14), y: (isSelected ? 16 : 14))
            let badgeRect = CGRect(x: badgeCenter.x - badgeSize * 0.5, y: badgeCenter.y - badgeSize * 0.5, width: badgeSize, height: badgeSize)
            let badgeBg = kind == .hospital ? UIColor(red: 0.88, green: 0.11, blue: 0.28, alpha: 1) : accent
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3, color: UIColor.black.withAlphaComponent(0.24).cgColor)
            cg.setFillColor(badgeBg.cgColor)
            cg.fillEllipse(in: badgeRect)
            cg.restoreGState()
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(1.25)
            cg.strokeEllipse(in: badgeRect)

            let symCfg = UIImage.SymbolConfiguration(pointSize: isSelected ? 8.5 : 7.2, weight: .bold)
            if let symImg = UIImage(systemName: kind.badgeSymbol, withConfiguration: symCfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let sz = symImg.size
                symImg.draw(in: CGRect(x: badgeCenter.x - sz.width * 0.5, y: badgeCenter.y - sz.height * 0.5, width: sz.width, height: sz.height))
            }

            // 7. Grounded Crisp Floating Pill Label
            let font = UIFont.systemFont(ofSize: isSelected ? 10.5 : 9.5, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: isSelected ? UIColor.white : inkColor
            ]
            let displayTitle = label.count > 16 ? String(label.prefix(15)) + "…" : label
            let textSize = (displayTitle as NSString).size(withAttributes: attrs)
            let pillW = min(totalW - 6, textSize.width + 16)
            let pillH = textSize.height + 6
            let pillRect = CGRect(x: cx - pillW * 0.5, y: dioramaH - 1, width: pillW, height: pillH)
            let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillH * 0.5)

            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.22).cgColor)
            cg.setFillColor((isSelected ? accent : surfaceColor).cgColor)
            cg.addPath(pillPath.cgPath)
            cg.fillPath()
            cg.restoreGState()

            cg.setStrokeColor((isSelected ? UIColor.white.withAlphaComponent(0.80) : accent.withAlphaComponent(0.50)).cgColor)
            cg.setLineWidth(isSelected ? 1.2 : 0.85)
            cg.addPath(pillPath.cgPath)
            cg.strokePath()

            let drawTextW = min(textSize.width, pillW - 12)
            let textRect = CGRect(
                x: pillRect.midX - drawTextW * 0.5,
                y: pillRect.midY - textSize.height * 0.5,
                width: drawTextW,
                height: textSize.height
            )
            (displayTitle as NSString).draw(in: textRect, withAttributes: attrs)
        }
    }

    // MARK: - CoreGraphics Drawing Primitives

    private static func isoLerp(_ a: CGPoint, _ b: CGPoint, u: CGFloat, dy: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u + dy)
    }

    private static func fillQuad(_ cg: CGContext, _ pts: [CGPoint], color: UIColor) {
        guard pts.count >= 3 else { return }
        cg.beginPath()
        cg.move(to: pts[0])
        for p in pts.dropFirst() { cg.addLine(to: p) }
        cg.closePath()
        cg.setFillColor(color.cgColor)
        cg.fillPath()
    }

    private static func fillQuadGradient(_ cg: CGContext, cs: CGColorSpace, _ pts: [CGPoint], from: CGPoint, to: CGPoint, c1: UIColor, c2: UIColor) {
        guard pts.count >= 3,
              let grad = CGGradient(colorsSpace: cs, colors: [c1.cgColor, c2.cgColor] as CFArray, locations: [0.0, 1.0]) else { return }
        cg.saveGState()
        cg.beginPath()
        cg.move(to: pts[0])
        for p in pts.dropFirst() { cg.addLine(to: p) }
        cg.closePath()
        cg.clip()
        cg.drawLinearGradient(grad, start: from, end: to, options: [])
        cg.restoreGState()
    }

    private static func strokePoly(_ cg: CGContext, _ pts: [CGPoint], closed: Bool, color: UIColor, width: CGFloat) {
        guard pts.count >= 2 else { return }
        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.beginPath()
        cg.move(to: pts[0])
        for p in pts.dropFirst() { cg.addLine(to: p) }
        if closed { cg.closePath() }
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        cg.strokePath()
        cg.restoreGState()
    }

    private static func drawWindow(_ cg: CGContext, center: CGPoint, size: CGSize, fill: UIColor, frame: UIColor, glow: Bool) {
        let rect = CGRect(x: center.x - size.width * 0.5, y: center.y - size.height * 0.5, width: size.width, height: size.height)
        if glow {
            cg.setFillColor(UIColor(red: 1.00, green: 0.88, blue: 0.52, alpha: 0.30).cgColor)
            cg.addPath(UIBezierPath(roundedRect: rect.insetBy(dx: -2.0, dy: -2.0), cornerRadius: 2.2).cgPath)
            cg.fillPath()
        }
        let path = UIBezierPath(roundedRect: rect, cornerRadius: 1.2).cgPath
        cg.setFillColor(fill.cgColor)
        cg.addPath(path)
        cg.fillPath()
        cg.setStrokeColor(frame.cgColor)
        cg.setLineWidth(0.65)
        cg.addPath(path)
        cg.strokePath()
    }

    private static func drawBush(_ cg: CGContext, at pt: CGPoint, isNightLit: Bool) {
        let col = isNightLit ? UIColor(red: 0.16, green: 0.44, blue: 0.34, alpha: 1) : UIColor(red: 0.24, green: 0.72, blue: 0.42, alpha: 1)
        let hi = isNightLit ? UIColor(red: 0.22, green: 0.54, blue: 0.42, alpha: 1) : UIColor(red: 0.44, green: 0.86, blue: 0.54, alpha: 1)
        cg.setFillColor(col.cgColor)
        cg.fillEllipse(in: CGRect(x: pt.x - 4.2, y: pt.y - 3.6, width: 8.4, height: 6.2))
        cg.setFillColor(hi.cgColor)
        cg.fillEllipse(in: CGRect(x: pt.x - 3.2, y: pt.y - 4.4, width: 5.0, height: 3.8))
    }
}

private extension CGPoint {
    func shifted(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
        CGPoint(x: x + dx, y: y + dy)
    }
}
