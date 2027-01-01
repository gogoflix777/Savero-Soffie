import SwiftUI

// MARK: - Perfected Volumetric 3D Metallic Medals & Badges Cabinet

struct TrophyCabinetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum StatusFilter: String, CaseIterable, Identifiable {
        case all
        case unlocked
        case locked
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: return AppStrings.t("Semua", en: "All")
            case .unlocked: return AppStrings.t("Terbuka", en: "Unlocked")
            case .locked: return AppStrings.t("Terkunci", en: "Locked")
            }
        }
    }

    private func localizedTier(_ raw: String) -> String {
        switch raw.lowercased() {
        case "emas", "gold": return AppStrings.t("Emas", en: "Gold")
        case "perak", "silver": return AppStrings.t("Perak", en: "Silver")
        case "perunggu", "bronze": return AppStrings.t("Perunggu", en: "Bronze")
        case "berlian", "diamond": return AppStrings.t("Berlian", en: "Diamond")
        default: return raw.capitalized
        }
    }

    @State private var filter: StatusFilter = .all
    @State private var selectedId: String = "b1"
    @State private var rotY: Double = 0
    @State private var rotX: Double = 0
    @State private var dragStartRotY: Double = 0
    @State private var celebrationToken: Int = 0

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var filtered: [AchievementBadge] {
        store.achievementBadges.filter { b in
            switch filter {
            case .all: return true
            case .unlocked: return b.isUnlocked
            case .locked: return !b.isUnlocked
            }
        }
    }

    private var featured: AchievementBadge {
        store.achievementBadges.first(where: { $0.id == selectedId }) ?? store.achievementBadges[0]
    }

    private var unlockedCount: Int {
        store.achievementBadges.filter(\.isUnlocked).count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 1. Volumetric 3D Interactive Medal Podium
                    VStack(spacing: 14) {
                        ZStack {
                            // Subtle grounded podium shadow ellipse
                            Ellipse()
                                .fill(Color.black.opacity(theme.isLight ? 0.14 : 0.42))
                                .frame(width: 112, height: 18)
                                .blur(radius: 8)
                                .offset(y: 92)

                            // Golden burst ring on Celebrate
                            if celebrationToken > 0 {
                                CelebrationBurstOverlay(trigger: celebrationToken, tint: featured.tierColors.first ?? SemanticPalette.warning)
                            }

                            Volumetric3DMedalView(
                                badge: featured,
                                rotY: rotY,
                                rotX: rotX
                            )
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { val in
                                        rotY = dragStartRotY + Double(val.translation.width) * 1.15
                                        rotX = max(-26, min(26, Double(-val.translation.height) * 0.36))
                                    }
                                    .onEnded { val in
                                        // Smooth momentum inertia flick!
                                        let momentum = Double(val.predictedEndTranslation.width - val.translation.width) * 0.45
                                        let targetY = rotY + max(-220, min(220, momentum))
                                        dragStartRotY = targetY
                                        withAnimation(.spring(response: 0.62, dampingFraction: 0.78)) {
                                            rotY = targetY
                                            rotX = 0
                                        }
                                    }
                            )
                        }
                        .frame(height: 214)

                        VStack(spacing: 5) {
                            HStack(spacing: 6) {
                                Text(localizedTier(featured.tier).uppercased())
                                    .font(.caption2.weight(.bold))
                                    .tracking(1.0)
                                    .foregroundStyle(featured.isUnlocked ? (featured.tierColors.first ?? theme.accent) : theme.mutedInk)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3)
                                    .background(theme.canvas, in: Capsule())

                                Text("\(featured.progressCurrent)/\(featured.progressTarget)")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                            }

                            Text(featured.isSecret && !featured.isUnlocked ? AppStrings.t("Misteri Terkunci", en: "Locked Mystery") : featured.title)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(theme.ink)

                            Text(featured.isSecret && !featured.isUnlocked
                                 ? AppStrings.t("Terus kumpulkan kenangan berdua untuk membuka medali ini", en: "Keep making memories together to unlock this medal")
                                 : featured.description)
                                .font(.system(size: 13))
                                .foregroundStyle(theme.secondaryInk)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                        }

                        HStack(spacing: 10) {
                            Button {
                                Haptics.medium()
                                SoundEngine.shared.playTap()
                                withAnimation(.spring(response: 0.62, dampingFraction: 0.76)) {
                                    rotY += 180
                                    dragStartRotY = rotY
                                }
                            } label: {
                                Label(AppStrings.t("Balik Sisi", en: "Flip"), systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(theme.canvas, in: Capsule())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.94))

                            if featured.isUnlocked {
                                Button {
                                    Haptics.success()
                                    SoundEngine.shared.playClimaxFanfare()
                                    celebrationToken += 1
                                    withAnimation(.spring(response: 0.72, dampingFraction: 0.72)) {
                                        rotY += 360
                                        dragStartRotY = rotY
                                    }
                                } label: {
                                    Label(AppStrings.t("Putar 360°", en: "Spin 360°"), systemImage: "trophy.fill")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(theme.accentInk)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 10)
                                        .background(theme.accent, in: Capsule())
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.94))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))

                    // 2. Clean Filter Bar + Progress Summary
                    HStack {
                        Text("\(unlockedCount) / \(store.achievementBadges.count) \(AppStrings.t("terbuka", en: "unlocked"))")
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                        Spacer()
                    }
                    .padding(.horizontal, 4)

                    LiquidGlassSegmentedControl(
                        items: StatusFilter.allCases,
                        selection: $filter,
                        title: \.label
                    )

                    // 3. 2-Column Sculpted Medal Shelf
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(filtered) { badge in
                            let isSel = badge.id == featured.id
                            let pct = min(1.0, Double(badge.progressCurrent) / Double(max(1, badge.progressTarget)))
                            Button {
                                Haptics.selection()
                                withAnimation(GraviMotion.geo) {
                                    selectedId = badge.id
                                    rotY = 0
                                    rotX = 0
                                    dragStartRotY = 0
                                }
                            } label: {
                                VStack(spacing: 9) {
                                    miniMedalDisc(badge: badge)

                                    Text(badge.isSecret && !badge.isUnlocked ? "???" : badge.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)

                                    VStack(spacing: 4) {
                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(theme.canvas).frame(height: 4)
                                                Capsule()
                                                    .fill(badge.isUnlocked ? (badge.tierColors.first ?? theme.accent) : theme.mutedInk.opacity(0.45))
                                                    .frame(width: geo.size.width * CGFloat(pct), height: 4)
                                            }
                                        }
                                        .frame(height: 4)

                                        Text("\(badge.progressCurrent)/\(badge.progressTarget) · \(localizedTier(badge.tier))")
                                            .font(.caption2.weight(.medium).monospacedDigit())
                                            .foregroundStyle(theme.secondaryInk)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 138)
                                .padding(13)
                                .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(isSel ? theme.accent : theme.separator.opacity(0.5), lineWidth: isSel ? 2 : 0.6)
                                )
                                .opacity(badge.isUnlocked ? 1 : 0.72)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.96))
                        }
                    }
                }
                .padding(18)
            }
            .scrollIndicators(.hidden)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Medali & Pencapaian", en: "Medals & Badges"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
        }
    }

    private func miniMedalDisc(badge: AchievementBadge) -> some View {
        let colors = badge.isUnlocked ? badge.tierColors : [Color.gray.opacity(0.42), Color.gray.opacity(0.24)]
        return ZStack {
            // Outer beveled metallic rim
            Circle()
                .fill(LinearGradient(colors: [.white.opacity(0.85), colors.last ?? .gray, colors.first ?? .gray], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 58, height: 58)
                .shadow(color: (badge.isUnlocked ? colors[0] : .black).opacity(0.26), radius: 6, y: 3)

            // Recessed brushed face
            Circle()
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 50, height: 50)
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))

            Image(systemName: badge.isSecret && !badge.isUnlocked ? "questionmark" : badge.systemImage)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(badge.isUnlocked ? .white : .secondary)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
    }
}

// MARK: - Genuine Volumetric Extruded 3D Metallic Medal (7-Layer Thickness + Dynamic Fresnel Specular + V-Fold Silk Ribbon)

private struct Volumetric3DMedalView: View {
    let badge: AchievementBadge
    let rotY: Double
    let rotX: Double

    private var normalizedY: Double {
        ((rotY.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
    }

    private var isBackside: Bool {
        normalizedY > 90 && normalizedY < 270
    }

    var body: some View {
        let angleRad = rotY * .pi / 180.0
        let sinY = sin(angleRad)
        let sheenShift = max(-1.0, min(1.0, sinY * 0.90 + (rotX / 26.0) * 0.25))
        let colors = badge.isUnlocked ? badge.tierColors : [Color(white: 0.48), Color(white: 0.30)]
        let rimDark = badge.isUnlocked ? (colors.last ?? .orange).opacity(0.85) : Color(white: 0.28)
        let rimBright = badge.isUnlocked ? Color.white.opacity(0.85) : Color(white: 0.65)

        VStack(spacing: -14) {
                // Sculpted V-Fold Silk Ribbon + Metallic Clasp Ring
                ZStack(alignment: .bottom) {
                    VFoldRibbonShape()
                        .fill(
                            LinearGradient(
                                colors: [SemanticPalette.medalRibbonEdge, SemanticPalette.medalRibbonCenter, SemanticPalette.medalRibbonEdge],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 78, height: 52)
                        .overlay {
                            VFoldRibbonShape()
                                .strokeBorder(.white.opacity(0.20), lineWidth: 0.8)
                        }
                        .overlay {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [SemanticPalette.warningBright, SemanticPalette.warning, SemanticPalette.warningBright],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: 8, height: 48)
                                .mask(VFoldRibbonShape().frame(width: 78, height: 52))
                        }
                        .opacity(badge.isUnlocked ? 1 : 0.42)

                    // Metallic O-Ring Clasp linking Ribbon to Coin
                    Circle()
                        .strokeBorder(
                            LinearGradient(colors: [rimBright, rimDark], startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 3.5
                        )
                        .frame(width: 18, height: 18)
                        .offset(y: 9)
                }
                .zIndex(1)

                // Extruded 7-Layer Volumetric 3D Metallic Coin!
                ZStack {
                    // Extruded milled-edge depth slices (true 3D coin thickness at every rotation angle!)
                    ForEach(0..<7, id: \.self) { slice in
                        let depth = Double(slice - 3) * 1.9
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [rimBright, rimDark, rimBright.opacity(0.7), rimDark],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 138, height: 138)
                            .rotation3DEffect(.degrees(rotY), axis: (x: 0, y: 1, z: 0), perspective: 0.42)
                            .rotation3DEffect(.degrees(rotX), axis: (x: 1, y: 0, z: 0), perspective: 0.42)
                            .offset(x: -CGFloat(sinY * depth))
                    }

                    // Front / Back Brushed Metallic Sculpted Face
                    ZStack {
                        // Outer raised beveled rim
                        Circle()
                            .fill(
                                AngularGradient(
                                    colors: [colors[0], rimBright, colors.last ?? colors[0], colors[0], rimBright.opacity(0.8), colors[0]],
                                    center: .center,
                                    angle: .degrees(sheenShift * 55)
                                )
                            )
                            .frame(width: 138, height: 138)

                        // Recessed brushed inner medallion
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [colors[0], colors.last ?? colors[0]],
                                    startPoint: UnitPoint(x: 0.15 + sheenShift * 0.25, y: 0.1),
                                    endPoint: UnitPoint(x: 0.85 + sheenShift * 0.25, y: 0.9)
                                )
                            )
                            .frame(width: 122, height: 122)
                            .overlay(
                                Circle().strokeBorder(Color.black.opacity(0.22), lineWidth: 2)
                            )

                        // Engraved micro-beaded inner ring
                        Circle()
                            .strokeBorder(.white.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 4.5]))
                            .frame(width: 110, height: 110)

                        // Dynamic Fresnel diagonal specular highlight sweep
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [.clear, .white.opacity(0.42), .white.opacity(0.12), .clear],
                                    startPoint: UnitPoint(x: -0.2 + sheenShift * 0.65, y: 0.0),
                                    endPoint: UnitPoint(x: 0.55 + sheenShift * 0.65, y: 1.0)
                                )
                            )
                            .frame(width: 136, height: 136)
                            .blendMode(.overlay)

                        if isBackside {
                            VStack(spacing: 4) {
                                Text("S & S")
                                    .font(.system(size: 26, weight: .black, design: .serif))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.32), radius: 2, y: 1.5)

                                Rectangle()
                                    .fill(.white.opacity(0.55))
                                    .frame(width: 44, height: 1)

                                Text("SEMARANG · 2026")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .tracking(1.6)
                                    .foregroundStyle(.white.opacity(0.88))

                                Text(badge.tier.uppercased())
                                    .font(.system(size: 9, weight: .semibold))
                                    .tracking(1.2)
                                    .foregroundStyle(.white.opacity(0.76))
                                    .padding(.top, 2)
                            }
                            .scaleEffect(x: -1, y: 1)
                        } else {
                            // Embossed 3D Center Emblem (Highlight + Drop Shadow Relief!)
                            ZStack {
                                Image(systemName: badge.isSecret && !badge.isUnlocked ? "questionmark" : badge.systemImage)
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundStyle(.black.opacity(0.30))
                                    .offset(x: 1.5, y: 2.5)
                                    .blur(radius: 1.5)

                                Image(systemName: badge.isSecret && !badge.isUnlocked ? "questionmark" : badge.systemImage)
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [.white, .white.opacity(0.82)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                            }
                        }
                    }
                    .rotation3DEffect(.degrees(rotY), axis: (x: 0, y: 1, z: 0), perspective: 0.42)
                    .rotation3DEffect(.degrees(rotX), axis: (x: 1, y: 0, z: 0), perspective: 0.42)
                    .offset(x: -CGFloat(sinY * 6.5))
                    .shadow(color: (badge.isUnlocked ? colors[0] : .black).opacity(0.32), radius: 18, y: 10)
                }
                .zIndex(2)
        }
    }
}

private struct VFoldRibbonShape: InsettableShape {
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> VFoldRibbonShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 6, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 6, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 18, y: r.maxY - 6))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + 18, y: r.maxY - 6))
        p.closeSubpath()
        return p
    }
}

private struct CelebrationBurstOverlay: View {
    let trigger: Int
    let tint: Color

    @State private var burst = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(burst ? 0 : 0.75), lineWidth: burst ? 1 : 4)
                .frame(width: 150, height: 150)
                .scaleEffect(burst ? 1.55 : 0.72)

            ForEach(0..<12, id: \.self) { i in
                let angle = Double(i) * (.pi * 2.0 / 12.0)
                let dist: CGFloat = burst ? 96 : 24
                Circle()
                    .fill(i % 2 == 0 ? tint : .white)
                    .frame(width: i % 2 == 0 ? 7 : 5, height: i % 2 == 0 ? 7 : 5)
                    .offset(x: cos(angle) * dist, y: sin(angle) * dist)
                    .opacity(burst ? 0 : 1)
                    .scaleEffect(burst ? 0.3 : 1.1)
            }
        }
        .onAppear { fire() }
        .onChange(of: trigger) { _, _ in fire() }
    }

    private func fire() {
        burst = false
        withAnimation(.easeOut(duration: 0.78)) {
            burst = true
        }
    }
}
