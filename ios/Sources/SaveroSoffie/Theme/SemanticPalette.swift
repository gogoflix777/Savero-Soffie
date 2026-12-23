import SwiftUI

/// Functional fixed colors whose meaning must remain constant regardless of the active
/// `ThemeEngine.shared` theme (Light/Dark or custom accent color).
///
/// Do NOT put general UI canvas, surface, card, ink, or brand accent colors here —
/// all general UI styling MUST come from `ThemeEngine.shared`.
enum SemanticPalette {
    // MARK: - General Status Feedback
    static let success = Color(red: 0.204, green: 0.659, blue: 0.431)          // #34A86E
    static let warning = Color(red: 0.851, green: 0.541, blue: 0.086)          // #D98A16
    static let warningBright = Color(red: 0.961, green: 0.737, blue: 0.259)    // #F5BC42
    static let destructive = Color(red: 0.882, green: 0.114, blue: 0.282)      // #E11D48
    static let info = Color(red: 0.129, green: 0.702, blue: 0.769)             // #21B3C4

    static func gold(isLight: Bool) -> Color {
        isLight ? warning : warningBright
    }

    // MARK: - Traffic & Battery Telemetry
    static let trafficSmooth = Color(red: 0.16, green: 0.78, blue: 0.48)
    static let trafficModerate = Color(red: 0.96, green: 0.66, blue: 0.16)
    static let trafficHeavy = Color(red: 0.92, green: 0.24, blue: 0.30)

    static let batteryHealthy = Color(red: 0.18, green: 0.78, blue: 0.46)
    static let batteryWarning = Color(red: 0.95, green: 0.64, blue: 0.14)
    static let batteryCritical = Color(red: 0.92, green: 0.22, blue: 0.28)

    // MARK: - Clinical Cycle & Shift Roster
    static let cyclePeriod = Color(red: 1.000, green: 0.361, blue: 0.467)      // #FF5C77
    static let cycleFertile = Color(red: 0.129, green: 0.702, blue: 0.769)     // #21B3C4
    static let cycleDelayed = Color(red: 0.88, green: 0.56, blue: 0.16)
    static let cycleSafe = success
    static let cycleNightShift = Color(red: 0.46, green: 0.38, blue: 0.88)

    static let shiftPagi = Color(red: 0.96, green: 0.64, blue: 0.16)
    static let shiftSiang = Color(red: 0.18, green: 0.66, blue: 0.88)
    static let shiftMalam = Color(red: 0.46, green: 0.38, blue: 0.88)
    static let shiftLepasJaga = Color(red: 0.20, green: 0.72, blue: 0.54)
    static let shiftLibur = Color(red: 0.56, green: 0.60, blue: 0.68)

    // MARK: - Couple Mood Aura (Semantic Emotional Tags)
    static let moodBahagia = Color(red: 1.00, green: 0.74, blue: 0.24)
    static let moodRindu = Color(red: 1.00, green: 0.36, blue: 0.52)
    static let moodTenang = Color(red: 0.28, green: 0.75, blue: 0.88)
    static let moodSemangat = Color(red: 0.24, green: 0.82, blue: 0.56)
    static let moodLelah = Color(red: 0.68, green: 0.54, blue: 0.96)
    static let moodSedih = Color(red: 0.44, green: 0.62, blue: 0.96)

    // MARK: - Map Pin Categories
    static let pinCafe = Color(red: 0.72, green: 0.52, blue: 0.36)
    static let pinRestaurant = Color(red: 0.882, green: 0.114, blue: 0.282)
    static let pinHotel = warning
    static let pinMotel = Color(red: 0.478, green: 0.063, blue: 0.157)
    static let pinRecreation = success
    static let pinRoute = cycleFertile

    // MARK: - Achievement Medal Metallics & Streak Flame Tiers
    static let medalRibbonEdge = Color(red: 0.478, green: 0.063, blue: 0.157)
    static let medalRibbonCenter = Color(red: 0.68, green: 0.11, blue: 0.24)
    static let medalHeartTint: [Color] = [
        Color(red: 1.0, green: 0.78, blue: 0.88),
        destructive,
        warningBright
    ]
    static let medalGoldTint: [Color] = [
        Color(red: 1.0, green: 0.94, blue: 0.68),
        warningBright,
        Color(red: 0.62, green: 0.36, blue: 0.04)
    ]
    static let medalSilverTint: [Color] = [
        Color(red: 0.94, green: 0.96, blue: 0.99),
        Color(red: 0.65, green: 0.70, blue: 0.77),
        Color(red: 0.36, green: 0.40, blue: 0.48)
    ]
    static let medalBronzeTint: [Color] = [
        Color(red: 0.94, green: 0.72, blue: 0.56),
        Color(red: 0.76, green: 0.45, blue: 0.25),
        Color(red: 0.44, green: 0.23, blue: 0.11)
    ]

    static let flameTier1 = (
        outerStart: Color(red: 1.00, green: 0.81, blue: 0.25),
        outerEnd: Color(red: 0.96, green: 0.62, blue: 0.04),
        core: Color(red: 1.00, green: 0.97, blue: 0.80)
    )
    static let flameTier2 = (
        outerStart: Color(red: 1.00, green: 0.67, blue: 0.11),
        outerEnd: Color(red: 0.98, green: 0.34, blue: 0.00),
        core: Color(red: 1.00, green: 0.94, blue: 0.60)
    )
    static let flameTier3 = (
        outerStart: Color(red: 1.00, green: 0.48, blue: 0.16),
        outerEnd: Color(red: 0.92, green: 0.16, blue: 0.08),
        core: Color(red: 1.00, green: 0.88, blue: 0.51)
    )
    static let flameTier4 = (
        outerStart: Color(red: 1.00, green: 0.36, blue: 0.47),
        outerEnd: Color(red: 0.88, green: 0.11, blue: 0.28),
        core: Color(red: 1.00, green: 0.80, blue: 0.84)
    )
    static let flameTier5 = (
        outerStart: Color(red: 1.00, green: 0.40, blue: 0.80),
        outerEnd: Color(red: 0.86, green: 0.15, blue: 0.47),
        core: Color(red: 1.00, green: 0.84, blue: 0.94)
    )
    static let flameTier6 = (
        outerStart: Color(red: 0.75, green: 0.52, blue: 0.99),
        outerEnd: Color(red: 0.49, green: 0.13, blue: 0.81),
        core: Color(red: 0.95, green: 0.91, blue: 1.00)
    )

    // MARK: - Media & Camera Dark Stage Backdrop
    static let mediaDarkBackdrop = Color(red: 0.06, green: 0.06, blue: 0.08)
    static let callActiveGreen = Color(red: 0.18, green: 0.82, blue: 0.45)
    static let callEndRed = Color(red: 0.94, green: 0.24, blue: 0.28)

    // MARK: - Map 2.0 Solar, Weather & 3D Isometric Landmarks
    static let solarDawnTop = Color(red: 0.98, green: 0.62, blue: 0.56)
    static let solarDawnGlow = Color(red: 1.00, green: 0.80, blue: 0.54)
    static let solarDuskTop = Color(red: 0.94, green: 0.44, blue: 0.34)
    static let solarDuskGlow = Color(red: 0.99, green: 0.72, blue: 0.36)
    static let solarNightTop = Color(red: 0.05, green: 0.09, blue: 0.22)
    static let solarNightGlow = Color(red: 0.16, green: 0.24, blue: 0.46)
    static let weatherRainLight = Color(red: 0.34, green: 0.58, blue: 0.88)
    static let weatherRainDark = Color(red: 0.68, green: 0.84, blue: 1.00)
    static let windowNightWarm = Color(red: 1.00, green: 0.88, blue: 0.52)

    static let landmarkHouse = Color(red: 0.46, green: 0.40, blue: 0.94)
    static let landmarkKos = Color(red: 0.88, green: 0.36, blue: 0.58)
    static let landmarkCafe = Color(red: 0.90, green: 0.56, blue: 0.20)
    static let landmarkHospital = Color(red: 0.14, green: 0.72, blue: 0.56)
    static let landmarkCampus = Color(red: 0.20, green: 0.54, blue: 0.96)
    static let landmarkGym = Color(red: 0.94, green: 0.34, blue: 0.34)
    static let landmarkResto = Color(red: 0.95, green: 0.46, blue: 0.22)
    static let landmarkGeneric = Color(red: 0.24, green: 0.64, blue: 0.96)
    static let partnerSaveroBlue = Color(red: 0.08, green: 0.50, blue: 1.00)
}
