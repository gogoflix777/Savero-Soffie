import SwiftUI
import UIKit

// MARK: - Official @thesvg/static (+ Wikimedia Viu/Vidio) Streaming Platform Logos (Offline @3x, Zero Glow)

extension CinemaStreamingPlatform {
    /// True when the official SVG asset is already a full brand wordmark (avoids redundant duplicate text next to the logo).
    var isWordmarkLogo: Bool {
        switch self {
        case .netflix, .paramount, .crunchyroll:
            return false
        case .prime, .disney, .appleTV, .max, .hulu, .viu, .vidio:
            return true
        }
    }

    var brandColor: Color {
        switch self {
        case .netflix: return Color(red: 0.90, green: 0.04, blue: 0.08)
        case .prime: return Color(red: 0.00, green: 0.66, blue: 0.88)
        case .disney: return Color(red: 0.17, green: 0.48, blue: 1.00)
        case .appleTV: return Color(red: 0.88, green: 0.90, blue: 0.93)
        case .max: return Color(red: 0.29, green: 0.48, blue: 1.00)
        case .paramount: return Color(red: 0.00, green: 0.39, blue: 1.00)
        case .hulu: return Color(red: 0.11, green: 0.91, blue: 0.51)
        case .viu: return Color(red: 0.96, green: 0.73, blue: 0.10)
        case .vidio: return Color(red: 0.99, green: 0.06, blue: 0.23)
        case .crunchyroll: return Color(red: 1.00, green: 0.37, blue: 0.00)
        }
    }

    var lightSurfaceTint: Color {
        switch self {
        case .hulu: return Color(red: 0.06, green: 0.66, blue: 0.35)
        default: return brandColor
        }
    }

    func bundledLogoAssetName(isLightSurface: Bool) -> String {
        switch self {
        case .netflix: return "platform-netflix"
        case .prime: return "platform-prime"
        case .disney: return isLightSurface ? "platform-disney-light" : "platform-disney-dark"
        case .appleTV: return "platform-appletv-tpl"
        case .max: return "platform-max-tpl"
        case .paramount: return "platform-paramount"
        case .hulu: return "platform-hulu-tpl"
        case .viu: return "platform-viu"
        case .vidio: return "platform-vidio"
        case .crunchyroll: return "platform-crunchyroll"
        }
    }

    var usesTemplateTint: Bool {
        switch self {
        case .appleTV, .max, .hulu: return true
        default: return false
        }
    }
}

// MARK: - Clean Zero-Glow Brand Logo View (Direct Official @thesvg/static Vector Raster)

struct CinemaPlatformLogoGlyph: View {
    let platform: CinemaStreamingPlatform
    var height: CGFloat = 17
    var onDarkSurface: Bool = true

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var isLightSurface: Bool { !onDarkSurface }

    private var templateColor: Color {
        switch platform {
        case .hulu:
            return isLightSurface ? platform.lightSurfaceTint : platform.brandColor
        case .appleTV, .max:
            return isLightSurface ? theme.ink : Color.white
        default:
            return platform.brandColor
        }
    }

    /// Fine optical height tuning so tall icons (Netflix N) and wide wordmarks (Max/Hulu) balance uniformly in pills.
    private var opticalHeight: CGFloat {
        switch platform {
        case .max: return height * 0.76
        case .hulu: return height * 0.80
        case .appleTV: return height * 0.92
        case .disney: return height * 1.12
        case .prime: return height * 1.06
        case .viu, .vidio: return height * 0.96
        default: return height
        }
    }

    var body: some View {
        let _ = theme.palette
        let assetName = platform.bundledLogoAssetName(isLightSurface: isLightSurface)
        if let uiImage = BundledImageCache.shared.image(named: assetName, ext: "png") {
            if platform.usesTemplateTint {
                Image(uiImage: uiImage)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(templateColor)
                    .frame(height: opticalHeight)
            } else {
                Image(uiImage: uiImage)
                    .renderingMode(.original)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(height: opticalHeight)
            }
        } else {
            Text(platform.label)
                .font(.system(size: height * 0.72, weight: .semibold))
                .foregroundStyle(theme.ink)
        }
    }
}

// MARK: - Platform Filter Pill (Home "Tayang di Platform" Rail — Clean Surface, Zero Glow)

struct CinemaPlatformLogoPill: View {
    let platform: CinemaStreamingPlatform
    let isSelected: Bool
    let onTap: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        Button { Haptics.selection(); onTap() } label: {
            HStack(spacing: 7) {
                CinemaPlatformLogoGlyph(
                    platform: platform,
                    height: platform.isWordmarkLogo ? 17 : 16,
                    onDarkSurface: !theme.isLight
                )
                if !platform.isWordmarkLogo {
                    Text(platform.label)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, platform.isWordmarkLogo ? 13 : 11)
            .frame(height: 36)
            .background(
                isSelected ? theme.accent.opacity(theme.isLight ? 0.12 : 0.18) : theme.surface,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? theme.accent : theme.separator.opacity(0.65),
                        lineWidth: isSelected ? 1.1 : 0.6
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(CinemaQuietPressStyle(scale: 0.96))
        .accessibilityLabel(platform.label)
    }
}

// MARK: - Compact Platform Badge Chip (Detail Modal & Chat Share Card — Clean Surface, Zero Glow)

struct CinemaPlatformBadgeChip: View {
    let platform: CinemaStreamingPlatform
    var compact: Bool = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        HStack(spacing: 5) {
            CinemaPlatformLogoGlyph(
                platform: platform,
                height: compact ? (platform.isWordmarkLogo ? 13 : 12.5) : 15,
                onDarkSurface: !theme.isLight
            )
            if !platform.isWordmarkLogo {
                Text(platform.label)
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, compact ? 8 : 10)
        .frame(height: compact ? 24 : 28)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.6)
        )
        .accessibilityLabel(platform.label)
    }
}
