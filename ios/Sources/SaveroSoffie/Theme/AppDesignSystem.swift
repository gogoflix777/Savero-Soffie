import SwiftUI

// MARK: - Unified App Design System (Apple HIG · 4pt Grid · Dynamic Type · Strict 2-Tier Adaptive Liquid Glass)

enum AppSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let screenHorizontal: CGFloat = 16
}

enum AppRadius {
    static let control: CGFloat = 10
    static let compact: CGFloat = 12
    static let card: CGFloat = 16
    static let sheet: CGFloat = 24
}

enum AppType {
    static let screenTitle: Font = .title2.weight(.semibold)
    static let sectionTitle: Font = .headline.weight(.semibold)
    static let cardTitle: Font = .subheadline.weight(.semibold)
    static let rowTitle: Font = .subheadline.weight(.medium)
    static let body: Font = .subheadline
    static let secondary: Font = .footnote
    static let caption: Font = .caption
    static let micro: Font = .caption2.weight(.medium)
}

enum AppChromeShape {
    case capsule
    case roundedRect(CGFloat)
}

enum AppChromeEmphasis {
    /// Standard floating navigation / toolbar / pill chrome.
    case regular
    /// Elevated high-contrast floating chrome for unpredictable backdrops (e.g. bright daytime Apple Maps).
    case highContrast
}

// MARK: - Strict 2-Tier Adaptive Chrome Modifier
// Tier A (iOS 26+ / iPhone 13 A15+): Native Apple Liquid Glass (`.glassEffect`)
// Tier B (iOS 17–18 / iPhone XR A12): Crisp single-pass 60fps frosted chrome (zero stacked blur/shadow bloat)

struct AdaptiveAppChromeModifier: ViewModifier {
    let shape: AppChromeShape
    let tint: Color?
    let interactive: Bool
    let emphasis: AppChromeEmphasis

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var thermal: ThermalGuard { ThermalGuard.shared }
    private var isDarkContext: Bool { colorScheme == .dark || !theme.isLight }

    func body(content: Content) -> some View {
        let _ = theme.palette
        if reduceTransparency {
            opaqueAccessibleSurface(content)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                nativeLiquidGlass(content)
            } else {
                ios18CrispChrome(content)
            }
            #else
            ios18CrispChrome(content)
            #endif
        }
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    @ViewBuilder
    private func nativeLiquidGlass(_ content: Content) -> some View {
        let resolved: Glass = {
            var g = Glass.regular
            if let tint { g = g.tint(tint) }
            if interactive { g = g.interactive() }
            return g
        }()
        switch shape {
        case .capsule:
            content.glassEffect(resolved, in: .capsule)
        case .roundedRect(let r):
            content.glassEffect(resolved, in: .rect(cornerRadius: r))
        }
    }
    #endif

    @ViewBuilder
    private func opaqueAccessibleSurface(_ content: Content) -> some View {
        let bg = (isDarkContext && theme.isLight) ? Color(white: 0.14) : theme.surface
        let stroke = (isDarkContext && theme.isLight) ? Color.white.opacity(0.18) : theme.separator
        switch shape {
        case .capsule:
            content
                .background(bg, in: Capsule())
                .overlay(Capsule().strokeBorder(stroke, lineWidth: 0.7))
        case .roundedRect(let r):
            let rr = RoundedRectangle(cornerRadius: r, style: .continuous)
            content
                .background(bg, in: rr)
                .overlay(rr.strokeBorder(stroke, lineWidth: 0.7))
        }
    }

    @ViewBuilder
    private func ios18CrispChrome(_ content: Content) -> some View {
        let constrained = thermal.isConstrained
        let darkSheetInLightTheme = isDarkContext && theme.isLight
        let surfaceBackingOpacity: Double = {
            if emphasis == .highContrast {
                return isDarkContext ? 0.84 : 0.90
            }
            return constrained ? (isDarkContext ? 0.90 : 0.94) : (isDarkContext ? 0.44 : 0.56)
        }()
        let backingColor: Color = darkSheetInLightTheme
            ? Color(white: 0.12).opacity(max(0.60, surfaceBackingOpacity))
            : (emphasis == .highContrast ? theme.surface.opacity(surfaceBackingOpacity) : theme.glassFill.opacity(constrained ? 1.0 : 0.72))

        let borderColor: Color = isDarkContext
            ? Color.white.opacity(emphasis == .highContrast ? 0.18 : 0.14)
            : theme.separator.opacity(0.85)

        let shadowOpacity: Double = isDarkContext ? (emphasis == .highContrast ? 0.34 : 0.22) : 0.07
        let shadowRadius: CGFloat = constrained ? 4 : (emphasis == .highContrast ? 10 : 7)

        switch shape {
        case .capsule:
            content
                .background {
                    if constrained {
                        Capsule().fill(darkSheetInLightTheme ? Color(white: 0.13).opacity(0.92) : theme.surface.opacity(0.94))
                    } else {
                        ZStack {
                            Capsule().fill(emphasis == .highContrast ? .regularMaterial : .thinMaterial)
                            Capsule().fill(backingColor)
                            if let tint {
                                Capsule().fill(tint.opacity(isDarkContext ? 0.20 : 0.14))
                            }
                        }
                    }
                }
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: 0.65))
                .shadow(color: Color.black.opacity(shadowOpacity), radius: shadowRadius, y: 3)

        case .roundedRect(let r):
            let rr = RoundedRectangle(cornerRadius: r, style: .continuous)
            content
                .background {
                    if constrained {
                        rr.fill(darkSheetInLightTheme ? Color(white: 0.13).opacity(0.92) : theme.surface.opacity(0.94))
                    } else {
                        ZStack {
                            rr.fill(emphasis == .highContrast ? .regularMaterial : .thinMaterial)
                            rr.fill(backingColor)
                            if let tint {
                                rr.fill(tint.opacity(isDarkContext ? 0.18 : 0.12))
                            }
                        }
                    }
                }
                .overlay(rr.strokeBorder(borderColor, lineWidth: 0.65))
                .shadow(color: Color.black.opacity(shadowOpacity), radius: shadowRadius, y: 4)
        }
    }
}

/// Groups sibling Liquid Glass elements in `GlassEffectContainer` on iOS 26+ (zero-cost pass-through on iOS 17–18).
struct AdaptiveChromeGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(spacing: CGFloat = 8, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if reduceTransparency {
            content()
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: spacing) {
                    content()
                }
            } else {
                content()
            }
            #else
            content()
            #endif
        }
    }
}

private struct AdaptiveChromeMorphIDModifier: ViewModifier {
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Quiet Inset-Grouped Apple Content Card (Content Layer Beneath Floating Chrome)

struct AppQuietCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let theme = ThemeEngine.shared
        let _ = theme.palette
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(theme.surface, in: shape)
            .overlay(shape.strokeBorder(theme.separator.opacity(0.65), lineWidth: 0.55))
    }
}

// MARK: - Apple HIG 44x44pt Chrome Icon Button (Crisp 38pt Visual Disc Inside Full 44pt Touch Target)

struct AppIconChromeButton: View {
    let systemName: String
    let accessibilityLabel: String
    var isActive: Bool = false
    var activeTint: Color? = nil
    var emphasis: AppChromeEmphasis = .regular
    let action: () -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        let iconTint = isActive ? (activeTint ?? theme.accent) : theme.ink
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(iconTint)
                .frame(width: 38, height: 38)
                .adaptiveAppChrome(
                    shape: .capsule,
                    tint: isActive ? (activeTint ?? theme.accent).opacity(0.24) : nil,
                    interactive: true,
                    emphasis: emphasis
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.94))
        .accessibilityLabel(accessibilityLabel)
    }
}

extension View {
    func adaptiveAppChrome(
        shape: AppChromeShape = .capsule,
        tint: Color? = nil,
        interactive: Bool = true,
        emphasis: AppChromeEmphasis = .regular
    ) -> some View {
        modifier(AdaptiveAppChromeModifier(shape: shape, tint: tint, interactive: interactive, emphasis: emphasis))
    }

    func adaptiveChromeMorphID(_ id: String, in namespace: Namespace.ID) -> some View {
        modifier(AdaptiveChromeMorphIDModifier(id: id, namespace: namespace))
    }

    func appQuietCard(cornerRadius: CGFloat = AppRadius.card) -> some View {
        modifier(AppQuietCardModifier(cornerRadius: cornerRadius))
    }
}
