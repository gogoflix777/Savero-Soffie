import Foundation
import SwiftUI

// MARK: - Theme-Synced Palette Snapshot (1:1 Mirror of ThemeEngine.shared)

public struct WidgetThemeTokens: Codable, Equatable, Sendable {
    public var modeRaw: String // "system" | "light" | "dark"
    public var isLight: Bool
    public var canvasHex: String
    public var surfaceHex: String
    public var surface2Hex: String
    public var inkHex: String
    public var secondaryInkHex: String
    public var mutedInkHex: String
    public var accentHex: String
    public var accentInkHex: String
    public var secondaryAccentHex: String

    // Alternate polarity pair so `.system` mode smoothly adapts when iPhone flips Dark <-> Light between timeline reloads!
    public var lightCanvasHex: String?
    public var lightSurfaceHex: String?
    public var lightSurface2Hex: String?
    public var lightInkHex: String?
    public var lightSecondaryInkHex: String?
    public var lightMutedInkHex: String?

    public var darkCanvasHex: String?
    public var darkSurfaceHex: String?
    public var darkSurface2Hex: String?
    public var darkInkHex: String?
    public var darkSecondaryInkHex: String?
    public var darkMutedInkHex: String?

    public init(
        modeRaw: String = "system",
        isLight: Bool = false,
        canvasHex: String = "#141312",
        surfaceHex: String = "#1E1D1B",
        surface2Hex: String = "#292725",
        inkHex: String = "#F6F5F4",
        secondaryInkHex: String = "#ABA8A4",
        mutedInkHex: String = "#7D7A76",
        accentHex: String = "#EB5C72",
        accentInkHex: String = "#FFFFFF",
        secondaryAccentHex: String = "#DAA256",
        lightCanvasHex: String? = "#FAF7F2",
        lightSurfaceHex: String? = "#EFEAE2",
        lightSurface2Hex: String? = "#E5DED3",
        lightInkHex: String? = "#191716",
        lightSecondaryInkHex: String? = "#645F5A",
        lightMutedInkHex: String? = "#8E8882",
        darkCanvasHex: String? = "#141312",
        darkSurfaceHex: String? = "#1E1D1B",
        darkSurface2Hex: String? = "#292725",
        darkInkHex: String? = "#F6F5F4",
        darkSecondaryInkHex: String? = "#ABA8A4",
        darkMutedInkHex: String? = "#7D7A76"
    ) {
        self.modeRaw = modeRaw
        self.isLight = isLight
        self.canvasHex = canvasHex
        self.surfaceHex = surfaceHex
        self.surface2Hex = surface2Hex
        self.inkHex = inkHex
        self.secondaryInkHex = secondaryInkHex
        self.mutedInkHex = mutedInkHex
        self.accentHex = accentHex
        self.accentInkHex = accentInkHex
        self.secondaryAccentHex = secondaryAccentHex
        self.lightCanvasHex = lightCanvasHex
        self.lightSurfaceHex = lightSurfaceHex
        self.lightSurface2Hex = lightSurface2Hex
        self.lightInkHex = lightInkHex
        self.lightSecondaryInkHex = lightSecondaryInkHex
        self.lightMutedInkHex = lightMutedInkHex
        self.darkCanvasHex = darkCanvasHex
        self.darkSurfaceHex = darkSurfaceHex
        self.darkSurface2Hex = darkSurface2Hex
        self.darkInkHex = darkInkHex
        self.darkSecondaryInkHex = darkSecondaryInkHex
        self.darkMutedInkHex = darkMutedInkHex
    }

    public static let `default` = WidgetThemeTokens()

    public func resolvedIsLight(for systemScheme: ColorScheme) -> Bool {
        switch modeRaw {
        case "light": return true
        case "dark": return false
        default: return systemScheme == .light
        }
    }

    public func canvas(for systemScheme: ColorScheme) -> Color {
        if modeRaw == "system" {
            let hex = (systemScheme == .light ? lightCanvasHex : darkCanvasHex) ?? canvasHex
            return WidgetColorHex.color(hex, fallback: systemScheme == .light ? Color(red: 0.98, green: 0.97, blue: 0.95) : Color(red: 0.08, green: 0.075, blue: 0.07))
        }
        return WidgetColorHex.color(canvasHex, fallback: Color(red: 0.08, green: 0.075, blue: 0.07))
    }

    public func surface(for systemScheme: ColorScheme) -> Color {
        if modeRaw == "system" {
            let hex = (systemScheme == .light ? lightSurfaceHex : darkSurfaceHex) ?? surfaceHex
            return WidgetColorHex.color(hex, fallback: systemScheme == .light ? Color(red: 0.94, green: 0.92, blue: 0.89) : Color(red: 0.12, green: 0.115, blue: 0.11))
        }
        return WidgetColorHex.color(surfaceHex, fallback: Color(red: 0.12, green: 0.115, blue: 0.11))
    }

    public func surface2(for systemScheme: ColorScheme) -> Color {
        if modeRaw == "system" {
            let hex = (systemScheme == .light ? lightSurface2Hex : darkSurface2Hex) ?? surface2Hex
            return WidgetColorHex.color(hex, fallback: systemScheme == .light ? Color(red: 0.90, green: 0.87, blue: 0.83) : Color(red: 0.16, green: 0.155, blue: 0.15))
        }
        return WidgetColorHex.color(surface2Hex, fallback: Color(red: 0.16, green: 0.155, blue: 0.15))
    }

    public func ink(for systemScheme: ColorScheme) -> Color {
        if modeRaw == "system" {
            let hex = (systemScheme == .light ? lightInkHex : darkInkHex) ?? inkHex
            return WidgetColorHex.color(hex, fallback: systemScheme == .light ? Color(red: 0.10, green: 0.09, blue: 0.09) : Color(red: 0.96, green: 0.96, blue: 0.95))
        }
        return WidgetColorHex.color(inkHex, fallback: isLight ? Color.black : Color.white)
    }

    public func secondaryInk(for systemScheme: ColorScheme) -> Color {
        if modeRaw == "system" {
            let hex = (systemScheme == .light ? lightSecondaryInkHex : darkSecondaryInkHex) ?? secondaryInkHex
            return WidgetColorHex.color(hex, fallback: systemScheme == .light ? Color(red: 0.39, green: 0.37, blue: 0.35) : Color(red: 0.67, green: 0.66, blue: 0.64))
        }
        return WidgetColorHex.color(secondaryInkHex, fallback: Color.secondary)
    }

    public func mutedInk(for systemScheme: ColorScheme) -> Color {
        if modeRaw == "system" {
            let hex = (systemScheme == .light ? lightMutedInkHex : darkMutedInkHex) ?? mutedInkHex
            return WidgetColorHex.color(hex, fallback: systemScheme == .light ? Color(red: 0.56, green: 0.53, blue: 0.51) : Color(red: 0.49, green: 0.48, blue: 0.46))
        }
        return WidgetColorHex.color(mutedInkHex, fallback: Color.secondary.opacity(0.75))
    }

    public var accent: Color {
        WidgetColorHex.color(accentHex, fallback: Color(red: 0.92, green: 0.36, blue: 0.45))
    }

    public var accentInk: Color {
        WidgetColorHex.color(accentInkHex, fallback: .white)
    }

    public var secondaryAccent: Color {
        WidgetColorHex.color(secondaryAccentHex, fallback: Color(red: 0.85, green: 0.64, blue: 0.34))
    }

    public func hairline(for systemScheme: ColorScheme) -> Color {
        resolvedIsLight(for: systemScheme) ? Color.black.opacity(0.08) : Color.white.opacity(0.10)
    }
}

public enum WidgetColorHex {
    public static func color(_ hex: String, fallback: Color) -> Color {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return fallback }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Live Couple Widget Snapshot (Written by Main App -> Read by Home/Lock/Control Widgets)

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var activeProfile: String
    public var partnerName: String
    public var streakDays: Int
    public var isTodayQualified: Bool
    public var saveroHeartPct: Int
    public var soffieHeartPct: Int
    public var partnerDistanceKm: Double?
    public var partnerAreaLabel: String?
    public var partnerBatteryPct: Int?
    public var partnerIsNearby: Bool
    public var lastChatSender: String?
    public var lastChatBody: String?
    public var lastChatTimeLabel: String?
    public var instantAuthor: String?
    public var instantCaption: String?
    public var instantTimeLabel: String?
    public var instantHasPhoto: Bool
    public var theme: WidgetThemeTokens
    public var updatedAt: Date

    public init(
        activeProfile: String,
        partnerName: String,
        streakDays: Int,
        isTodayQualified: Bool,
        saveroHeartPct: Int,
        soffieHeartPct: Int,
        partnerDistanceKm: Double?,
        partnerAreaLabel: String?,
        partnerBatteryPct: Int?,
        partnerIsNearby: Bool,
        lastChatSender: String?,
        lastChatBody: String?,
        lastChatTimeLabel: String?,
        instantAuthor: String?,
        instantCaption: String?,
        instantTimeLabel: String?,
        instantHasPhoto: Bool,
        theme: WidgetThemeTokens,
        updatedAt: Date = Date()
    ) {
        self.activeProfile = activeProfile
        self.partnerName = partnerName
        self.streakDays = streakDays
        self.isTodayQualified = isTodayQualified
        self.saveroHeartPct = saveroHeartPct
        self.soffieHeartPct = soffieHeartPct
        self.partnerDistanceKm = partnerDistanceKm
        self.partnerAreaLabel = partnerAreaLabel
        self.partnerBatteryPct = partnerBatteryPct
        self.partnerIsNearby = partnerIsNearby
        self.lastChatSender = lastChatSender
        self.lastChatBody = lastChatBody
        self.lastChatTimeLabel = lastChatTimeLabel
        self.instantAuthor = instantAuthor
        self.instantCaption = instantCaption
        self.instantTimeLabel = instantTimeLabel
        self.instantHasPhoto = instantHasPhoto
        self.theme = theme
        self.updatedAt = updatedAt
    }

    public var combinedHeartPct: Int {
        min(100, max(0, (saveroHeartPct + soffieHeartPct) / 2))
    }

    public var formattedDistance: String? {
        if partnerIsNearby {
            return "Dekat"
        }
        guard let km = partnerDistanceKm, km.isFinite, km >= 0 else { return nil }
        if km < 1.0 {
            let meters = max(10, Int((km * 1000.0).rounded()))
            return "\(meters) m"
        }
        if km < 10.0 {
            return String(format: "%.1f km", km)
        }
        return "\(Int(km.rounded())) km"
    }

    public static let placeholder = WidgetSnapshot(
        activeProfile: "Savero",
        partnerName: "Soffie",
        streakDays: 24,
        isTodayQualified: true,
        saveroHeartPct: 100,
        soffieHeartPct: 80,
        partnerDistanceKm: 4.2,
        partnerAreaLabel: "Tembalang",
        partnerBatteryPct: 78,
        partnerIsNearby: false,
        lastChatSender: "Soffie",
        lastChatBody: "Jangan lupa makan malam ya, nanti kabari kalau sudah sampai",
        lastChatTimeLabel: "19:42",
        instantAuthor: "Soffie",
        instantCaption: "Lagi santai habis jaga",
        instantTimeLabel: "18:20",
        instantHasPhoto: false,
        theme: .default,
        updatedAt: Date()
    )
}
