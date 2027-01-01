import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - RGB Color Value & Color Space Math (WCAG 2.1 Tonal Engine)

struct RGBColor: Codable, Equatable, Hashable, Sendable {
    var r: UInt8
    var g: UInt8
    var b: UInt8

    init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return nil }
        self.r = UInt8((val >> 16) & 0xFF)
        self.g = UInt8((val >> 8) & 0xFF)
        self.b = UInt8(val & 0xFF)
    }

    var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    var color: Color {
        Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
    }

    func color(opacity: Double) -> Color {
        color.opacity(opacity)
    }

    var relativeLuminance: Double {
        func linear(_ channel: UInt8) -> Double {
            let v = Double(channel) / 255.0
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    var hsv: (h: Double, s: Double, v: Double) {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0
        let mx = max(rf, gf, bf)
        let mn = min(rf, gf, bf)
        let d = mx - mn
        let s = mx <= 1e-6 ? 0.0 : d / mx
        var h = 0.0
        if d > 1e-6 {
            if mx == rf {
                h = 60.0 * (((gf - bf) / d).truncatingRemainder(dividingBy: 6.0))
            } else if mx == gf {
                h = 60.0 * (((bf - rf) / d) + 2.0)
            } else {
                h = 60.0 * (((rf - gf) / d) + 4.0)
            }
        }
        return ((h.truncatingRemainder(dividingBy: 360.0) + 360.0).truncatingRemainder(dividingBy: 360.0), s, mx)
    }

    var hsl: (h: Double, s: Double, l: Double) {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0
        let mx = max(rf, gf, bf)
        let mn = min(rf, gf, bf)
        let l = (mx + mn) * 0.5
        let d = mx - mn
        if d <= 1e-6 { return (0.0, 0.0, l) }
        let s = d / max(1e-6, 1.0 - abs(2.0 * l - 1.0))
        var h = 0.0
        if mx == rf {
            h = 60.0 * (((gf - bf) / d).truncatingRemainder(dividingBy: 6.0))
        } else if mx == gf {
            h = 60.0 * (((bf - rf) / d) + 2.0)
        } else {
            h = 60.0 * (((rf - gf) / d) + 4.0)
        }
        return ((h.truncatingRemainder(dividingBy: 360.0) + 360.0).truncatingRemainder(dividingBy: 360.0), s, l)
    }

    static func fromHSV(h: Double, s: Double, v: Double) -> RGBColor {
        let hh = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let c = v * s
        let x = c * (1.0 - abs(((hh / 60.0).truncatingRemainder(dividingBy: 2.0)) - 1.0))
        let m = v - c
        let (rf, gf, bf): (Double, Double, Double)
        switch hh {
        case 0..<60: (rf, gf, bf) = (c, x, 0)
        case 60..<120: (rf, gf, bf) = (x, c, 0)
        case 120..<180: (rf, gf, bf) = (0, c, x)
        case 180..<240: (rf, gf, bf) = (0, x, c)
        case 240..<300: (rf, gf, bf) = (x, 0, c)
        default: (rf, gf, bf) = (c, 0, x)
        }
        return RGBColor(
            UInt8(max(0, min(255, Int(round((rf + m) * 255.0))))),
            UInt8(max(0, min(255, Int(round((gf + m) * 255.0))))),
            UInt8(max(0, min(255, Int(round((bf + m) * 255.0)))))
        )
    }

    static func fromHSL(h: Double, s: Double, l: Double) -> RGBColor {
        let hh = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs(((hh / 60.0).truncatingRemainder(dividingBy: 2.0)) - 1.0))
        let m = l - c * 0.5
        let (rf, gf, bf): (Double, Double, Double)
        switch hh {
        case 0..<60: (rf, gf, bf) = (c, x, 0)
        case 60..<120: (rf, gf, bf) = (x, c, 0)
        case 120..<180: (rf, gf, bf) = (0, c, x)
        case 180..<240: (rf, gf, bf) = (0, x, c)
        case 240..<300: (rf, gf, bf) = (x, 0, c)
        default: (rf, gf, bf) = (c, 0, x)
        }
        return RGBColor(
            UInt8(max(0, min(255, Int(round((rf + m) * 255.0))))),
            UInt8(max(0, min(255, Int(round((gf + m) * 255.0))))),
            UInt8(max(0, min(255, Int(round((bf + m) * 255.0)))))
        )
    }

    static func mix(_ a: RGBColor, _ b: RGBColor, t: Double) -> RGBColor {
        let ct = max(0.0, min(1.0, t))
        return RGBColor(
            UInt8(round(Double(a.r) * (1 - ct) + Double(b.r) * ct)),
            UInt8(round(Double(a.g) * (1 - ct) + Double(b.g) * ct)),
            UInt8(round(Double(a.b) * (1 - ct) + Double(b.b) * ct))
        )
    }
}

enum ThemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return AppStrings.t("Otomatis iOS", en: "Auto iOS")
        case .light: return AppStrings.t("Terang", en: "Light")
        case .dark: return AppStrings.t("Gelap", en: "Dark")
        }
    }
}

enum EdgeBlurStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case softBlur
    case minimal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .softBlur: return AppStrings.t("Blur iOS 26", en: "iOS 26 Blur")
        case .minimal: return AppStrings.t("Minimal", en: "Minimal")
        }
    }
}

enum ChatWallpaperPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case softDoodle
    case twilight
    case sakuraSilk
    case oceanMist
    case forestCalm
    case warmSand
    case customPhoto

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return AppStrings.t("Polos", en: "Clean")
        case .softDoodle: return AppStrings.t("Pola Halus", en: "Subtle Pattern")
        case .twilight: return "Twilight"
        case .sakuraSilk: return "Sakura"
        case .oceanMist: return "Ocean"
        case .forestCalm: return "Forest"
        case .warmSand: return "Sand"
        case .customPhoto: return AppStrings.t("Foto Sendiri", en: "My Photo")
        }
    }
}

enum MimoEyeStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case classic
    case round
    case star
    case kawaii

    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: return AppStrings.t("Klasik", en: "Classic")
        case .round: return AppStrings.t("Bulat", en: "Round")
        case .star: return AppStrings.t("Bintang", en: "Star")
        case .kawaii: return "Kawaii"
        }
    }
}

enum MimoAuraStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case softHalo
    case sparkles
    case blush

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return AppStrings.t("Polos", en: "None")
        case .softHalo: return "Halo"
        case .sparkles: return "Sparkle"
        case .blush: return "Blush"
        }
    }
}

struct MimoPalette: Sendable {
    let body: RGBColor
    let eye: RGBColor
    let accent: RGBColor
    let keyboardChassis: RGBColor
    let keyboardLip: RGBColor
    let keyboardKey: RGBColor
}

struct ThemePreset: Identifiable, Sendable {
    let id: String
    let name: String
    let primary: RGBColor
    let accent: RGBColor
    let secondary: RGBColor
}

struct DerivedPalette: Sendable {
    let isLight: Bool
    let canvas: RGBColor
    let surface: RGBColor
    let surface2: RGBColor
    let ink: RGBColor
    let secondaryInk: RGBColor
    let mutedInk: RGBColor
    let accent: RGBColor
    let accentInk: RGBColor
    let secondaryAccent: RGBColor
    let secondaryAccentInk: RGBColor
    let incomingBubble: RGBColor
    let incomingInk: RGBColor
    let glassFillOpacity: Double
    let mimo: MimoPalette

    static func derive(
        primary p: RGBColor,
        accent acc: RGBColor,
        secondary secAcc: RGBColor? = nil,
        surfaceOverride: RGBColor? = nil
    ) -> DerivedPalette {
        let isLight = p.relativeLuminance >= 0.34
        let (ph, ps, pl) = p.hsl
        let accentInk = acc.relativeLuminance > 0.48 ? RGBColor(15, 16, 20) : RGBColor(255, 255, 255)

        let resolvedSecondary: RGBColor = {
            if let secAcc { return secAcc }
            let (ah, asat, al) = acc.hsl
            return RGBColor.fromHSL(h: ah + 32.0, s: max(0.32, asat * 0.82), l: isLight ? max(0.38, min(0.56, al)) : max(0.54, min(0.72, al)))
        }()
        let secondaryAccentInk = resolvedSecondary.relativeLuminance > 0.48 ? RGBColor(15, 16, 20) : RGBColor(255, 255, 255)

        if isLight {
            let cs = min(0.42, ps * 0.65)
            let cl = pl >= 0.86 ? max(0.78, pl - 0.045) : min(0.95, pl + 0.062)
            let surf = surfaceOverride ?? RGBColor.fromHSL(h: ph, s: cs, l: cl)
            let (sh, ss, sl) = surf.hsl
            let surf2 = RGBColor.fromHSL(h: sh, s: ss, l: max(0.70, sl - 0.045))
            let ink = RGBColor.fromHSL(h: ph, s: min(0.14, ps * 0.20), l: 0.09)
            let sec = RGBColor.fromHSL(h: ph, s: min(0.16, ps * 0.22), l: 0.38)
            let mut = RGBColor.fromHSL(h: ph, s: min(0.14, ps * 0.16), l: 0.54)
            let body = pl > 0.94
                ? RGBColor(26, 27, 32)
                : RGBColor.fromHSL(h: ph, s: min(0.56, ps * 0.80), l: max(0.18, pl - 0.52))
            return DerivedPalette(
                isLight: true,
                canvas: p,
                surface: surf,
                surface2: surf2,
                ink: ink,
                secondaryInk: sec,
                mutedInk: mut,
                accent: acc,
                accentInk: accentInk,
                secondaryAccent: resolvedSecondary,
                secondaryAccentInk: secondaryAccentInk,
                incomingBubble: surf,
                incomingInk: ink,
                glassFillOpacity: 0.34,
                mimo: MimoPalette(
                    body: body,
                    eye: RGBColor(252, 252, 255),
                    accent: acc,
                    keyboardChassis: surf,
                    keyboardLip: surf2,
                    keyboardKey: RGBColor(255, 255, 255)
                )
            )
        } else {
            let cs = min(0.48, ps * 0.72)
            let cl = min(0.42, pl + 0.058 + 0.020 * (1.0 - pl))
            let surf = surfaceOverride ?? RGBColor.fromHSL(h: ph, s: cs, l: cl)
            let (sh, ss, sl) = surf.hsl
            let surf2 = RGBColor.fromHSL(h: sh, s: ss, l: min(0.50, sl + 0.055))
            let ink = RGBColor.fromHSL(h: ph, s: min(0.10, ps * 0.14), l: 0.96)
            let sec = RGBColor.fromHSL(h: ph, s: min(0.14, ps * 0.18), l: 0.66)
            let mut = RGBColor.fromHSL(h: ph, s: min(0.12, ps * 0.16), l: 0.48)
            let body = RGBColor.fromHSL(h: ph, s: min(0.62, ps * 0.86), l: min(0.34, pl + 0.08))
            return DerivedPalette(
                isLight: false,
                canvas: p,
                surface: surf,
                surface2: surf2,
                ink: ink,
                secondaryInk: sec,
                mutedInk: mut,
                accent: acc,
                accentInk: accentInk,
                secondaryAccent: resolvedSecondary,
                secondaryAccentInk: secondaryAccentInk,
                incomingBubble: surf,
                incomingInk: ink,
                glassFillOpacity: 0.22,
                mimo: MimoPalette(
                    body: body,
                    eye: RGBColor(252, 252, 255),
                    accent: acc,
                    keyboardChassis: surf,
                    keyboardLip: p,
                    keyboardKey: surf2
                )
            )
        }
    }
}

// MARK: - Observable Theme Engine (Auto-Follows Each Device's iOS Dark/Light + Custom Color + Chat Wallpaper)

@MainActor
@Observable
final class ThemeEngine {
    static let shared = ThemeEngine()

    static let primarySwatches: [RGBColor] = [
        RGBColor(255, 255, 255), // iOS White
        RGBColor(0, 0, 0),       // True OLED Black
        RGBColor(13, 27, 42),    // Midnight
        RGBColor(26, 17, 40),    // Plum
        RGBColor(14, 31, 25),    // Forest
        RGBColor(31, 23, 20),    // Espresso
        RGBColor(245, 246, 250), // Cloud
        RGBColor(244, 239, 230), // Sand
        RGBColor(255, 249, 244)  // Blush Cream
    ]

    static let accentSwatches: [RGBColor] = [
        RGBColor(0, 122, 255),   // iOS Blue
        RGBColor(255, 55, 95),   // Sakura Rose
        RGBColor(48, 209, 88),   // WhatsApp/Emerald Green
        RGBColor(191, 90, 242),  // Violet
        RGBColor(50, 210, 242),  // Cyan
        RGBColor(255, 107, 91),  // Coral
        RGBColor(255, 179, 0)    // Amber
    ]

    static let curatedPresets: [ThemePreset] = [
        ThemePreset(id: "warm-linen", name: "Linen Hangat", primary: RGBColor(250, 247, 242), accent: RGBColor(214, 72, 96), secondary: RGBColor(196, 134, 62)),
        ThemePreset(id: "warm-charcoal", name: "Charcoal", primary: RGBColor(20, 19, 18), accent: RGBColor(235, 92, 114), secondary: RGBColor(218, 162, 86)),
        ThemePreset(id: "ios-light", name: "Porcelain", primary: RGBColor(255, 255, 255), accent: RGBColor(0, 122, 255), secondary: RGBColor(88, 86, 214)),
        ThemePreset(id: "ios-dark", name: "Obsidian", primary: RGBColor(10, 10, 12), accent: RGBColor(10, 132, 255), secondary: RGBColor(94, 92, 230)),
        ThemePreset(id: "netflix", name: "Netflix", primary: RGBColor(20, 20, 20), accent: RGBColor(229, 9, 20), secondary: RGBColor(184, 29, 36)),
        ThemePreset(id: "spotify", name: "Spotify", primary: RGBColor(18, 18, 18), accent: RGBColor(29, 185, 84), secondary: RGBColor(30, 215, 96)),
        ThemePreset(id: "forest", name: "Pine", primary: RGBColor(16, 26, 22), accent: RGBColor(52, 199, 112), secondary: RGBColor(198, 154, 78)),
        ThemePreset(id: "sand", name: "Sandstone", primary: RGBColor(244, 239, 230), accent: RGBColor(208, 92, 72), secondary: RGBColor(74, 138, 118))
    ]

    static let mimoBodySwatches: [RGBColor] = [
        RGBColor(26, 27, 32),    // Obsidian
        RGBColor(42, 46, 62),    // Slate
        RGBColor(18, 42, 68),    // Deep Navy
        RGBColor(54, 24, 52),    // Plum
        RGBColor(22, 54, 44),    // Pine
        RGBColor(235, 92, 126),  // Sakura
        RGBColor(82, 146, 255),  // Sky
        RGBColor(138, 102, 246), // Lavender
        RGBColor(246, 178, 72)   // Honey
    ]

    static let mimoEyeSwatches: [RGBColor] = [
        RGBColor(252, 252, 255), // Crisp White
        RGBColor(134, 244, 255), // Ice Cyan
        RGBColor(255, 214, 228), // Soft Rose
        RGBColor(255, 236, 158), // Warm Gold
        RGBColor(168, 255, 206), // Mint
        RGBColor(222, 198, 255), // Lilac
        RGBColor(22, 24, 30)     // Ink Dark (for bright bodies!)
    ]

    /// Tracks the live iOS system Dark/Light mode automatically (read directly from hardware screen traits, never SwiftUI override!)
    var systemIsDark: Bool = ThemeEngine.currentHardwareIsDark() {
        didSet {
            if themeMode == .system && oldValue != systemIsDark {
                recompute()
            }
        }
    }

    /// `.system` automatically matches iPhone Dark/Light; `.light` or `.dark` overrides explicitly.
    var themeMode: ThemeMode {
        didSet {
            if themeMode == .system {
                systemIsDark = Self.currentHardwareIsDark()
            }
            persistAndRecompute()
        }
    }

    var edgeBlurStyle: EdgeBlurStyle {
        didSet { UserDefaults.standard.set(edgeBlurStyle.rawValue, forKey: edgeBlurKey) }
    }

    var lightPrimaryRGB: RGBColor {
        didSet { persistAndRecompute() }
    }

    var darkPrimaryRGB: RGBColor {
        didSet { persistAndRecompute() }
    }

    var accentRGB: RGBColor {
        didSet { persistAndRecompute() }
    }

    var secondaryAccentRGB: RGBColor {
        didSet { persistAndRecompute() }
    }

    var useCustomSurface: Bool {
        didSet { persistAndRecompute() }
    }

    var customSurfaceRGB: RGBColor {
        didSet { persistAndRecompute() }
    }

    /// Chat Wallpaper + Dimness/Brightness control (0.0 = bright, 0.72 = dark/dimmed)
    var chatWallpaper: ChatWallpaperPreset {
        didSet { UserDefaults.standard.set(chatWallpaper.rawValue, forKey: wallpaperKey) }
    }

    var wallpaperDimming: Double {
        didSet { UserDefaults.standard.set(wallpaperDimming, forKey: wallpaperDimKey) }
    }

    // Independent Mimo Avatar Customization Studio
    var mimoUseCustomColors: Bool {
        didSet { UserDefaults.standard.set(mimoUseCustomColors, forKey: mimoCustomKey) }
    }

    var mimoBodyRGB: RGBColor {
        didSet { UserDefaults.standard.set(mimoBodyRGB.hexString, forKey: mimoBodyKey) }
    }

    var mimoEyeRGB: RGBColor {
        didSet { UserDefaults.standard.set(mimoEyeRGB.hexString, forKey: mimoEyeKey) }
    }

    var mimoAccentRGB: RGBColor {
        didSet { UserDefaults.standard.set(mimoAccentRGB.hexString, forKey: mimoAccentKey) }
    }

    var mimoEyeStyle: MimoEyeStyle {
        didSet { UserDefaults.standard.set(mimoEyeStyle.rawValue, forKey: mimoEyeStyleKey) }
    }

    var mimoAuraStyle: MimoAuraStyle {
        didSet { UserDefaults.standard.set(mimoAuraStyle.rawValue, forKey: mimoAuraKey) }
    }

    var customWallpaperImage: UIImage?

    private(set) var palette: DerivedPalette

    private let modeKey = "ss_theme_mode_v2"
    private let edgeBlurKey = "ss_edge_blur_style_v1"
    private let lightPrimaryKey = "ss_theme_light_pri_v2"
    private let darkPrimaryKey = "ss_theme_dark_pri_v2"
    private let accentKey = "ss_theme_accent_hex_v1"
    private let secondaryAccentKey = "ss_theme_secondary_hex_v1"
    private let useCustomSurfaceKey = "ss_theme_custom_surf_flag_v1"
    private let customSurfaceKey = "ss_theme_custom_surf_hex_v1"
    private let wallpaperKey = "ss_chat_wallpaper_v1"
    private let wallpaperDimKey = "ss_chat_wallpaper_dim_v1"
    private let mimoCustomKey = "ss_mimo_custom_v1"
    private let mimoBodyKey = "ss_mimo_body_v1"
    private let mimoEyeKey = "ss_mimo_eye_v1"
    private let mimoAccentKey = "ss_mimo_accent_v1"
    private let mimoEyeStyleKey = "ss_mimo_eyestyle_v1"
    private let mimoAuraKey = "ss_mimo_aura_v1"

    private init() {
        let mode = UserDefaults.standard.string(forKey: modeKey).flatMap(ThemeMode.init(rawValue:)) ?? .system
        let eBlur = UserDefaults.standard.string(forKey: edgeBlurKey).flatMap(EdgeBlurStyle.init(rawValue:)) ?? .softBlur
        let lPri = UserDefaults.standard.string(forKey: lightPrimaryKey).flatMap(RGBColor.init(hex:)) ?? RGBColor(250, 247, 242)
        let dPri = UserDefaults.standard.string(forKey: darkPrimaryKey).flatMap(RGBColor.init(hex:)) ?? RGBColor(20, 19, 18)
        let acc = UserDefaults.standard.string(forKey: accentKey).flatMap(RGBColor.init(hex:)) ?? RGBColor(214, 72, 96)
        let secAcc = UserDefaults.standard.string(forKey: secondaryAccentKey).flatMap(RGBColor.init(hex:)) ?? RGBColor(196, 134, 62)
        let useSurf = UserDefaults.standard.bool(forKey: useCustomSurfaceKey)
        let cSurf = UserDefaults.standard.string(forKey: customSurfaceKey).flatMap(RGBColor.init(hex:)) ?? RGBColor(30, 29, 28)
        let wp = UserDefaults.standard.string(forKey: wallpaperKey).flatMap(ChatWallpaperPreset.init(rawValue:)) ?? .none
        let dim = UserDefaults.standard.object(forKey: wallpaperDimKey) as? Double ?? 0.20

        let mCustom = UserDefaults.standard.bool(forKey: mimoCustomKey)
        let mBody = UserDefaults.standard.string(forKey: mimoBodyKey).flatMap(RGBColor.init(hex:)) ?? RGBColor(26, 27, 32)
        let mEye = UserDefaults.standard.string(forKey: mimoEyeKey).flatMap(RGBColor.init(hex:)) ?? RGBColor(252, 252, 255)
        let mAcc = UserDefaults.standard.string(forKey: mimoAccentKey).flatMap(RGBColor.init(hex:)) ?? acc
        let mEyeStyle = UserDefaults.standard.string(forKey: mimoEyeStyleKey).flatMap(MimoEyeStyle.init(rawValue:)) ?? .classic
        let mAura = UserDefaults.standard.string(forKey: mimoAuraKey).flatMap(MimoAuraStyle.init(rawValue:)) ?? .none

        self.themeMode = mode
        self.edgeBlurStyle = eBlur
        self.lightPrimaryRGB = lPri
        self.darkPrimaryRGB = dPri
        self.accentRGB = acc
        self.secondaryAccentRGB = secAcc
        self.useCustomSurface = useSurf
        self.customSurfaceRGB = cSurf
        self.chatWallpaper = wp
        self.wallpaperDimming = dim
        self.mimoUseCustomColors = mCustom
        self.mimoBodyRGB = mBody
        self.mimoEyeRGB = mEye
        self.mimoAccentRGB = mAcc
        self.mimoEyeStyle = mEyeStyle
        self.mimoAuraStyle = mAura

        let effectiveDark = (mode == .dark) || (mode == .system && Self.currentHardwareIsDark())
        self.palette = DerivedPalette.derive(
            primary: effectiveDark ? dPri : lPri,
            accent: acc,
            secondary: secAcc,
            surfaceOverride: useSurf ? cSurf : nil
        )
        self.customWallpaperImage = Self.loadCustomWallpaperImage()
        Task { @MainActor [weak self] in
            self?.applyWindowInterfaceStyle()
        }
    }

    var isCurrentlyDark: Bool {
        switch themeMode {
        case .system: return systemIsDark
        case .light: return false
        case .dark: return true
        }
    }

    var primaryRGB: RGBColor {
        get { isCurrentlyDark ? darkPrimaryRGB : lightPrimaryRGB }
        set {
            // Strictly update the active appearance's background WITHOUT ever silently flipping Dark <-> Light mode!
            if isCurrentlyDark {
                darkPrimaryRGB = newValue
            } else {
                lightPrimaryRGB = newValue
            }
        }
    }

    /// Reads true hardware iOS appearance (unaffected by UIWindow overrides or background snapshot .light glitches).
    func syncSystemAppearanceFromHardware() {
        guard themeMode == .system else {
            applyWindowInterfaceStyle()
            return
        }
        let nextDark = Self.currentHardwareIsDark()
        if systemIsDark != nextDark {
            systemIsDark = nextDark
        }
        applyWindowInterfaceStyle()
    }

    private static func currentHardwareIsDark() -> Bool {
        if let screen = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first?.screen {
            let style = screen.traitCollection.userInterfaceStyle
            if style != .unspecified {
                return style == .dark
            }
        }
        return UIScreen.main.traitCollection.userInterfaceStyle == .dark
    }

    /// Synchronizes UIKit UIWindow.overrideUserInterfaceStyle across all active windows & sheets
    /// so `.ultraThinMaterial`, NavigationBars, Forms, Alerts, and Modals NEVER desync from ThemeEngine!
    func applyWindowInterfaceStyle() {
        let style: UIUserInterfaceStyle
        switch themeMode {
        case .system:
            style = .unspecified
        case .light:
            style = .light
        case .dark:
            style = .dark
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                if window.overrideUserInterfaceStyle != style {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }
    }

    private func recompute() {
        let activePrimary = isCurrentlyDark ? darkPrimaryRGB : lightPrimaryRGB
        palette = DerivedPalette.derive(
            primary: activePrimary,
            accent: accentRGB,
            secondary: secondaryAccentRGB,
            surfaceOverride: useCustomSurface ? customSurfaceRGB : nil
        )
        applyWindowInterfaceStyle()
    }

    private func persistAndRecompute() {
        UserDefaults.standard.set(themeMode.rawValue, forKey: modeKey)
        UserDefaults.standard.set(lightPrimaryRGB.hexString, forKey: lightPrimaryKey)
        UserDefaults.standard.set(darkPrimaryRGB.hexString, forKey: darkPrimaryKey)
        UserDefaults.standard.set(accentRGB.hexString, forKey: accentKey)
        UserDefaults.standard.set(secondaryAccentRGB.hexString, forKey: secondaryAccentKey)
        UserDefaults.standard.set(useCustomSurface, forKey: useCustomSurfaceKey)
        UserDefaults.standard.set(customSurfaceRGB.hexString, forKey: customSurfaceKey)
        recompute()
    }

    func applyPreset(_ preset: ThemePreset) {
        useCustomSurface = false
        accentRGB = preset.accent
        secondaryAccentRGB = preset.secondary
        if preset.primary.relativeLuminance < 0.34 {
            darkPrimaryRGB = preset.primary
            themeMode = .dark
        } else {
            lightPrimaryRGB = preset.primary
            themeMode = .light
        }
    }

    func resetToSystemAuto() {
        themeMode = .system
        useCustomSurface = false
        lightPrimaryRGB = RGBColor(250, 247, 242)
        darkPrimaryRGB = RGBColor(20, 19, 18)
        accentRGB = RGBColor(214, 72, 96)
        secondaryAccentRGB = RGBColor(196, 134, 62)
    }

    func saveCustomWallpaper(_ image: UIImage) {
        let maxSide: CGFloat = 1440
        let scale = min(1.0, maxSide / max(image.size.width, image.size.height))
        let sz = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let rendered = UIGraphicsImageRenderer(size: sz).image { _ in
            image.draw(in: CGRect(origin: .zero, size: sz))
        }
        if let data = rendered.jpegData(compressionQuality: 0.82),
           let url = Self.customWallpaperURL() {
            try? data.write(to: url)
            customWallpaperImage = rendered
            chatWallpaper = .customPhoto
        }
    }

    private static func customWallpaperURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first.map { dir in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("chat_wallpaper.jpg")
        }
    }

    private static func loadCustomWallpaperImage() -> UIImage? {
        guard let url = customWallpaperURL(), let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    var pairCode: String {
        "\(primaryRGB.hexString)/\(accentRGB.hexString)"
    }

    var preferredColorSchemeOverride: ColorScheme? {
        switch themeMode {
        case .system: return nil // Follows native iOS Light/Dark per iPhone!
        case .light: return .light
        case .dark: return .dark
        }
    }

    var isLight: Bool { palette.isLight }
    var canvas: Color { palette.canvas.color }
    var surface: Color { palette.surface.color }
    var surface2: Color { palette.surface2.color }
    var ink: Color { palette.ink.color }
    var secondaryInk: Color { palette.secondaryInk.color }
    var mutedInk: Color { palette.mutedInk.color }
    var accent: Color { palette.accent.color }
    var accentInk: Color { palette.accentInk.color }
    var secondaryAccent: Color { palette.secondaryAccent.color }
    var secondaryAccentInk: Color { palette.secondaryAccentInk.color }
    var incomingBubble: Color { palette.incomingBubble.color }
    var incomingInk: Color { palette.incomingInk.color }
    var separator: Color { palette.isLight ? Color.black.opacity(0.085) : Color.white.opacity(0.11) }
    var glassFill: Color {
        palette.isLight
            ? palette.canvas.color(opacity: palette.glassFillOpacity)
            : palette.surface.color(opacity: palette.glassFillOpacity)
    }
    var glassBorder: Color {
        palette.isLight ? Color.white.opacity(0.92) : Color.white.opacity(0.18)
    }
    var mimo: MimoPalette {
        if mimoUseCustomColors {
            return MimoPalette(
                body: mimoBodyRGB,
                eye: mimoEyeRGB,
                accent: mimoAccentRGB,
                keyboardChassis: palette.mimo.keyboardChassis,
                keyboardLip: palette.mimo.keyboardLip,
                keyboardKey: palette.mimo.keyboardKey
            )
        }
        return palette.mimo
    }
}
