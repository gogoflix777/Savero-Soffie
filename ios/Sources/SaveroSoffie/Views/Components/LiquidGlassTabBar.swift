import SwiftUI

// MARK: - Silky 120Hz Zero-Ghost Liquid Glass Floating Tab Bar (Single-Row GPU-Offset Pill, Center Kita)

struct LiquidGlassTabBar: View {
    let tabs: [MainTab]
    @Binding var selectedTab: MainTab
    let isMinimized: Bool

    @State private var isScrubbing = false
    @State private var previewTab: MainTab? = nil
    @State private var dragOriginX: CGFloat? = nil
    @State private var dragCenterX: CGFloat? = nil
    @State private var stretchScaleX: CGFloat = 1.0
    @State private var lastDragX: CGFloat? = nil
    @State private var iconBounceCounts: [MainTab: Int] = [:]

    var body: some View {
        let th = ThemeEngine.shared
        let _ = th.palette
        let count = max(1, tabs.count)
        let activeIdx = tabs.firstIndex(of: selectedTab) ?? 0
        let highlightedTab = isScrubbing ? (previewTab ?? selectedTab) : selectedTab
        let barHeight: CGFloat = isMinimized ? 52 : 60
        let horizontalInset: CGFloat = 4
        let verticalInset: CGFloat = 4

        GeometryReader { geo in
            let totalWidth = geo.size.width
            let innerWidth = max(1, totalWidth - horizontalInset * 2)
            let slotWidth = innerWidth / CGFloat(count)
            let settledLeadingX = horizontalInset + slotWidth * CGFloat(activeIdx)
            let targetLeadingX: CGFloat = {
                if isScrubbing, let dragX = dragCenterX {
                    let raw = dragX - slotWidth * 0.5
                    return min(max(horizontalInset, raw), totalWidth - horizontalInset - slotWidth)
                }
                return settledLeadingX
            }()
            let pillWidth = isScrubbing ? min(slotWidth + 6, innerWidth) : slotWidth
            let pillHeight = isScrubbing ? (barHeight - 5) : (barHeight - verticalInset * 2)
            let pillOffsetX = targetLeadingX - (pillWidth - slotWidth) * 0.5

            let glideAnimation: Animation = isScrubbing
                ? .interactiveSpring(response: 0.16, dampingFraction: 0.84)
                : .spring(response: 0.34, dampingFraction: 0.80, blendDuration: 0.10)

            ZStack(alignment: .leading) {
                // 1. Concentric Liquid Glass Capsule Trough
                LiquidGlassTroughSurface()
                    .frame(width: totalWidth, height: barHeight)
                    .shadow(
                        color: Color.black.opacity(th.isLight ? 0.08 : 0.36),
                        radius: 16,
                        x: 0,
                        y: 6
                    )
                    .shadow(
                        color: Color.black.opacity(th.isLight ? 0.04 : 0.16),
                        radius: 4,
                        x: 0,
                        y: 2
                    )

                // 2. GPU-Offset Fluid Sliding Active Pill (Zero Offscreen Texture / Zero Dualtone Bleed!)
                ZStack {
                    Capsule()
                        .fill(th.isLight ? Color.white.opacity(0.94) : Color.white.opacity(0.14))

                    Capsule()
                        .strokeBorder(
                            th.isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.22),
                            lineWidth: 0.75
                        )
                }
                .frame(width: pillWidth, height: pillHeight)
                .shadow(
                    color: Color.black.opacity(th.isLight ? 0.07 : 0.24),
                    radius: isScrubbing ? 7 : 3,
                    x: 0,
                    y: 1.5
                )
                .scaleEffect(x: stretchScaleX, y: isScrubbing ? 0.97 : 1.0)
                .offset(x: pillOffsetX)
                .animation(glideAnimation, value: pillOffsetX)
                .animation(.spring(response: 0.24, dampingFraction: 0.80), value: isScrubbing)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: stretchScaleX)

                // 3. Single Precision Monochrome Tab Row (0% Double-Ghost Bleed, Locked 60/120fps)
                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        let isHighlighted = (tab == highlightedTab)
                        let bounceVal = iconBounceCounts[tab] ?? 0
                        let iconName = isHighlighted ? tab.activeSystemImage : tab.inactiveSystemImage

                        VStack(spacing: 3) {
                            Image(systemName: iconName)
                                .font(.system(size: isMinimized ? 18.5 : 17.5, weight: isHighlighted ? .semibold : .regular))
                                .symbolRenderingMode(.monochrome)
                                .symbolEffect(.bounce.up.byLayer, value: bounceVal)
                                .scaleEffect(isHighlighted ? 1.04 : 1.0)
                                .frame(width: 24, height: 21)

                            if !isMinimized {
                                Text(tab.label)
                                    .font(.system(size: 10, weight: isHighlighted ? .semibold : .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.86)
                            }
                        }
                        .foregroundStyle(isHighlighted ? th.accent : th.secondaryInk)
                        .animation(.easeOut(duration: 0.18), value: isHighlighted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                }
                .padding(.horizontal, horizontalInset)
                .allowsHitTesting(false)
            }
            .frame(height: barHeight)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = value.location.x
                        if dragOriginX == nil {
                            dragOriginX = x
                            lastDragX = x
                            previewTab = selectedTab
                        }
                        let travel = abs(x - (dragOriginX ?? x))
                        if !isScrubbing && travel > 6 {
                            isScrubbing = true
                            Haptics.tap()
                        }
                        guard isScrubbing else { return }

                        if let prev = lastDragX {
                            let speed = min(26, abs(x - prev))
                            stretchScaleX = 1.015 + speed * 0.004
                        }
                        lastDragX = x
                        dragCenterX = x

                        let idx = max(0, min(count - 1, Int(((x - horizontalInset) / innerWidth) * CGFloat(count))))
                        let candidate = tabs[idx]
                        if candidate != previewTab {
                            previewTab = candidate
                            Haptics.selection()
                        }
                    }
                    .onEnded { value in
                        let x = value.location.x
                        let idx = max(0, min(count - 1, Int(((x - horizontalInset) / innerWidth) * CGFloat(count))))
                        let target = tabs[idx]

                        isScrubbing = false
                        dragOriginX = nil
                        dragCenterX = nil
                        lastDragX = nil
                        previewTab = nil
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            stretchScaleX = 1.0
                        }
                        iconBounceCounts[target, default: 0] += 1

                        if target != selectedTab {
                            Haptics.tap()
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.80, blendDuration: 0.10)) {
                                selectedTab = target
                            }
                            SoundEngine.shared.playTap()
                        }
                    }
            )
        }
        .frame(height: barHeight)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .animation(GraviMotion.geo, value: isMinimized)
    }
}
