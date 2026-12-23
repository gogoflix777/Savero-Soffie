import SwiftUI

// MARK: - Tab 3: Hiburan (Entertainment Hub — Musik First/Left, Sinema Second/Right, Zero Reload on Switch)

struct HiburanHubView: View {
    @Environment(AppStore.self) private var store

    @State private var hasVisitedMusic = true
    @State private var hasVisitedCinema = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var activeSubTab: HiburanSubTab {
        store.router.hiburanSubTab
    }

    var body: some View {
        let _ = theme.palette
        let selectionBinding = Binding<HiburanSubTab>(
            get: { store.router.hiburanSubTab },
            set: { next in
                if next == .musik { hasVisitedMusic = true }
                if next == .sinema { hasVisitedCinema = true }
                withAnimation(.easeOut(duration: 0.18)) {
                    store.router.hiburanSubTab = next
                }
            }
        )

        ZStack {
            theme.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Text(MainTab.hiburan.label)
                            .font(.system(size: 26, weight: .semibold))
                            .tracking(-0.35)
                            .foregroundStyle(theme.ink)

                        Spacer()
                    }

                    LiquidGlassSegmentedControl(
                        items: HiburanSubTab.allCases,
                        selection: selectionBinding,
                        title: \.title
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)

                ZStack {
                    if hasVisitedMusic {
                        MusicHubContentView(isEmbedded: true)
                            .environment(store)
                            .opacity(activeSubTab == .musik ? 1 : 0)
                            .allowsHitTesting(activeSubTab == .musik)
                    }

                    if hasVisitedCinema {
                        MoviesView()
                            .environment(store)
                            .opacity(activeSubTab == .sinema ? 1 : 0)
                            .allowsHitTesting(activeSubTab == .sinema)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if activeSubTab == .sinema { hasVisitedCinema = true }
            if activeSubTab == .musik { hasVisitedMusic = true }
        }
        .onChange(of: store.router.hiburanSubTab) { _, next in
            if next == .musik { hasVisitedMusic = true }
            if next == .sinema { hasVisitedCinema = true }
        }
        .task {
            await store.loadAgendaDomains()
        }
    }
}
