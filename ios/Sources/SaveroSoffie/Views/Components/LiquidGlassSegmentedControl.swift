import SwiftUI

// MARK: - Optical Apple Liquid Glass Segmented Menu (Gravi Spring Sliding Glass Lens + Zero Shadow Clipping)

struct LiquidGlassSegmentedControl<Item: Identifiable & Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var icon: ((Item) -> String)? = nil
    var scrollable: Bool = false

    @Environment(\.colorScheme) private var scheme
    @Namespace private var lensNamespace
    @State private var lensStretchX: CGFloat = 1.0
    @State private var lastDragIndex: Int?

    var body: some View {
        let _ = ThemeEngine.shared.palette
        Group {
            if scrollable {
                scrollableSegmentBar
            } else {
                equalWidthSegmentBar
            }
        }
    }

    // MARK: - Equal-Width Optical Liquid Glass Bar (with Finger Scrubbing!)

    @ViewBuilder
    private var equalWidthSegmentBar: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(items) { item in
                        let isSelected = item == selection
                        Button {
                            selectItem(item, impulse: false)
                        } label: {
                            segmentLabel(item: item, isSelected: isSelected)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(ThemeEngine.shared.accent.opacity(ThemeEngine.shared.isLight ? 0.16 : 0.24))
                                    .glassEffect(.regular.interactive(), in: .capsule)
                                    .glassEffectID("native-seg-lens", in: lensNamespace)
                            }
                        }
                    }
                }
                .padding(4)
                .glassEffect(.regular, in: .capsule)
            }
            .frame(height: 44)
        } else {
            legacyEqualWidthSegmentBar
        }
        #else
        legacyEqualWidthSegmentBar
        #endif
    }

    private var legacyEqualWidthSegmentBar: some View {
        let count = max(1, items.count)

        return GeometryReader { geo in
            let innerWidth = max(1, geo.size.width - 8)
            ZStack {
                HStack(spacing: 2) {
                    ForEach(items) { item in
                        let isSelected = item == selection
                        segmentLabel(item: item, isSelected: isSelected)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background {
                                if isSelected {
                                    slidingGlassLens
                                        .matchedGeometryEffect(id: "liquid-glass-lens", in: lensNamespace)
                                        .scaleEffect(x: lensStretchX, y: 1.0 / max(0.94, min(1.06, lensStretchX)))
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectItem(item)
                            }
                    }
                }
                .padding(4)
            }
            .frame(height: 44)
            .liquidGlassPill(interactive: false)
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let idx = max(0, min(count - 1, Int(((value.location.x - 4) / innerWidth) * CGFloat(count))))
                        if lastDragIndex != idx {
                            lastDragIndex = idx
                            selectItem(items[idx], impulse: true)
                        }
                    }
                    .onEnded { _ in
                        lastDragIndex = nil
                    }
            )
        }
        .frame(height: 44)
    }

    // MARK: - Scrollable Optical Liquid Glass Bar (5+ Tabs: Sinema, Romantis)

    private var scrollableSegmentBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(items) { item in
                        let isSelected = item == selection
                        Button {
                            selectItem(item)
                        } label: {
                            segmentLabel(item: item, isSelected: isSelected)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background {
                                    if isSelected {
                                        slidingGlassLens
                                            .matchedGeometryEffect(id: "liquid-glass-lens-scroll", in: lensNamespace)
                                            .scaleEffect(x: lensStretchX, y: 1.0 / max(0.94, min(1.06, lensStretchX)))
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
                .padding(4)
            }
            .clipShape(Capsule())
            .liquidGlassPill(interactive: false)
            .onChange(of: selection) { _, next in
                withAnimation(GraviMotion.ui) {
                    proxy.scrollTo(next.id, anchor: .center)
                }
            }
        }
    }

    // MARK: - Shared Optical Components

    @ViewBuilder
    private func segmentLabel(item: Item, isSelected: Bool) -> some View {
        let th = ThemeEngine.shared
        HStack(spacing: 5) {
            if let iconName = icon?(item) {
                Image(systemName: iconName)
                    .font(.system(size: 12, weight: isSelected ? .bold : .medium))
            }
            Text(title(item))
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .lineLimit(1)
        }
        .foregroundStyle(isSelected ? th.accent : th.secondaryInk)
        .scaleEffect(isSelected ? 1.03 : 1.0)
        .animation(GraviMotion.ui, value: isSelected)
    }

    private var slidingGlassLens: some View {
        let th = ThemeEngine.shared
        return ZStack {
            Capsule()
                .fill(th.isLight ? Color.white.opacity(0.88) : Color.white.opacity(0.16))

            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: th.isLight
                            ? [Color.white, Color.black.opacity(0.06)]
                            : [Color.white.opacity(0.30), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
        }
        .shadow(
            color: Color.black.opacity(th.isLight ? 0.08 : 0.24),
            radius: 6,
            x: 0,
            y: 2
        )
    }

    private func selectItem(_ item: Item, impulse: Bool = true) {
        guard item != selection else { return }
        Haptics.selection()
        SoundEngine.shared.playTap()
        withAnimation(GraviMotion.ui) {
            selection = item
            if impulse {
                lensStretchX = 1.08
            }
        }
        if impulse {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(GraviMotion.btn) {
                    lensStretchX = 1.0
                }
            }
        }
    }
}

// MARK: - Reusable Unclipped Optical Glass Trough Backing

struct LiquidGlassTroughSurface: View {
    var body: some View {
        let th = ThemeEngine.shared
        let _ = th.palette
        ZStack {
            Capsule().fill(.ultraThinMaterial)
            Capsule().fill(th.glassFill)

            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(th.isLight ? 0.44 : 0.10), .clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
                .padding(1)

            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: th.isLight
                            ? [Color.white.opacity(0.96), Color.white.opacity(0.45), th.separator, Color.white.opacity(0.86)]
                            : [Color.white.opacity(0.28), Color.white.opacity(0.08), Color.white.opacity(0.05), Color.white.opacity(0.18)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        }
        .clipShape(Capsule())
    }
}
