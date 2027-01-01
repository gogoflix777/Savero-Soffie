import SwiftUI

private enum WishlistSubTab: String, CaseIterable, Identifiable {
    case tempat
    case eksplor
    case minuman
    case acak

    var id: String { rawValue }
    var label: String {
        switch self {
        case .tempat: return AppStrings.t("Tempat", en: "Places")
        case .eksplor: return AppStrings.t("Eksplor", en: "Explore")
        case .minuman: return AppStrings.t("Minuman", en: "Drinks")
        case .acak: return AppStrings.t("Acak", en: "Pick")
        }
    }
}

private enum WishlistSortMode: String, CaseIterable {
    case belumPergi
    case prioritas
    case terbaru

    var label: String {
        switch self {
        case .belumPergi: return AppStrings.t("Belum pergi", en: "Not visited")
        case .prioritas: return AppStrings.t("Prioritas", en: "Priority")
        case .terbaru: return AppStrings.t("Terbaru", en: "Newest")
        }
    }
}

private struct CuratedSemarangSpot: Identifiable {
    let id: String
    let name: String
    let area: String
    let category: PinCategory
    let budget: String
}

struct WishlistView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    @State private var subTab: WishlistSubTab = .tempat
    @State private var searchText = ""
    @State private var sortMode: WishlistSortMode = .belumPergi
    @State private var drinkFilter = "semua"

    @State private var isSpinning = false
    @State private var rouletteCandidate: WishlistPlace?
    @State private var rouletteWinner: WishlistPlace?

    @State private var showAddPlace = false
    @State private var showAddDrink = false

    private let curatedSpots: [CuratedSemarangSpot] = [
        CuratedSemarangSpot(id: "c1", name: "Kafe Unika Rooftop", area: "Bendan Duwur", category: .kafe, budget: "Rp 60k–110k"),
        CuratedSemarangSpot(id: "c2", name: "Bukit Gombel Night View", area: "Gombel", category: .rekreasi, budget: "Rp 40k–80k"),
        CuratedSemarangSpot(id: "c3", name: "Spiegel Bistro", area: "Kota Lama", category: .restoran, budget: "Rp 150k–250k"),
        CuratedSemarangSpot(id: "c4", name: "Pleburan Coffee", area: "Pleburan", category: .kafe, budget: "Rp 50k–90k"),
        CuratedSemarangSpot(id: "c5", name: "Pantai Marina", area: "Semarang Barat", category: .pantai, budget: "Rp 20k–50k"),
        CuratedSemarangSpot(id: "c6", name: "Umbul Sidomukti", area: "Bandungan", category: .gunung, budget: "Rp 120k–200k")
    ]

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var visitedCount: Int {
        store.wishlistPlaces.filter { $0.isVisited == true }.count
    }

    private var filteredPlaces: [WishlistPlace] {
        let base = store.wishlistPlaces.filter { place in
            let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
            guard !q.isEmpty else { return true }
            return place.name.lowercased().contains(q) || place.area.lowercased().contains(q)
        }
        switch sortMode {
        case .prioritas:
            return base.sorted { priorityRank($0.priority) > priorityRank($1.priority) }
        case .belumPergi:
            return base.sorted { ($0.isVisited ?? false) == false && ($1.isVisited ?? false) == true }
        case .terbaru:
            return base.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private var unvisitedPlaces: [WishlistPlace] {
        store.wishlistPlaces.filter { !($0.isVisited ?? false) }
    }

    var body: some View {
        let _ = ThemeEngine.shared.palette
        ScrollView {
            VStack(spacing: AppSpacing.md) {
                // Single Combined Sub-Filter + Add Row (Eliminates 5-Layer Chrome Stack Under Agenda!)
                HStack(spacing: AppSpacing.sm) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(WishlistSubTab.allCases) { tab in
                                let sel = subTab == tab
                                Button {
                                    Haptics.selection()
                                    withAnimation(.easeOut(duration: 0.18)) { subTab = tab }
                                } label: {
                                    Text(tab.label)
                                        .font(.footnote.weight(sel ? .semibold : .medium))
                                        .foregroundStyle(sel ? theme.accentInk : theme.secondaryInk)
                                        .padding(.horizontal, 13)
                                        .frame(height: 34)
                                        .background(sel ? theme.accent : theme.surface, in: Capsule())
                                        .overlay(Capsule().strokeBorder(sel ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.55))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Menu {
                        Button { showAddPlace = true } label: {
                            Label(AppStrings.t("Tempat baru", en: "New place"), systemImage: "mappin")
                        }
                        Button { showAddDrink = true } label: {
                            Label(AppStrings.t("Review minuman", en: "Drink review"), systemImage: "cup.and.saucer")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(theme.accentInk)
                            .frame(width: 34, height: 34)
                            .background(theme.accent, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(AppStrings.t("Tambah wishlist", en: "Add to wishlist"))
                }

                switch subTab {
                case .tempat:
                    placesSection
                case .eksplor:
                    exploreSection
                case .minuman:
                    drinksSection
                case .acak:
                    rouletteSection
                }
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.top, AppSpacing.xs)
            .tabContentBottomInset()
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeSoftEffect(.bottom)
        .refreshable { await store.loadAgendaDomains(force: true) }
        .sheet(isPresented: $showAddPlace) {
            AddWishlistPlaceSheet()
                .environment(store)
                .applyAppTheme()
        }
        .sheet(isPresented: $showAddDrink) {
            AddDrinkReviewSheet()
                .environment(store)
                .applyAppTheme()
        }
    }

    // MARK: - 1. Places

    private var placesSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(spacing: AppSpacing.sm) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.footnote)
                        .foregroundStyle(theme.mutedInk)
                    TextField(AppStrings.t("Cari tempat", en: "Search places"), text: $searchText)
                        .font(.subheadline)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .appQuietCard(cornerRadius: AppRadius.compact)
                .keyboardProtectedZone("wishlist-search")

                Menu {
                    ForEach(WishlistSortMode.allCases, id: \.self) { mode in
                        Button { sortMode = mode } label: {
                            Label(mode.label, systemImage: sortMode == mode ? "checkmark" : "")
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 40, height: 40)
                        .appQuietCard(cornerRadius: AppRadius.compact)
                }
                .accessibilityLabel(AppStrings.t("Urutkan tempat", en: "Sort places"))
            }

            HStack {
                Text(AppStrings.t("\(visitedCount) dari \(store.wishlistPlaces.count) tercapai", en: "\(visitedCount) of \(store.wishlistPlaces.count) visited"))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                Spacer()
                Text(AppStrings.t("Tahan baris untuk hapus", en: "Hold row to delete"))
                    .font(.caption2)
                    .foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 4)

            if filteredPlaces.isEmpty {
                Text(AppStrings.t("Belum ada tempat.", en: "No places yet."))
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryInk)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .appQuietCard(cornerRadius: AppRadius.card)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredPlaces.enumerated()), id: \.element.id) { idx, place in
                        let visited = place.isVisited ?? false
                        HStack(spacing: 10) {
                            Button {
                                Haptics.selection()
                                Task { await store.toggleWishlistVisited(place) }
                            } label: {
                                Image(systemName: visited ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(visited ? SemanticPalette.success : theme.mutedInk)
                                    .frame(width: 40, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(visited ? AppStrings.t("Tandai belum dikunjungi", en: "Mark unvisited") : AppStrings.t("Tandai sudah dikunjungi", en: "Mark visited"))

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(place.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(visited ? theme.secondaryInk : theme.ink)
                                        .strikethrough(visited, color: theme.mutedInk)
                                        .lineLimit(1)
                                    Circle()
                                        .fill(priorityColor(place.priority))
                                        .frame(width: 6, height: 6)
                                }
                                Text("\(place.area) · \(place.budgetEstimate)")
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryInk)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 6)

                            Button {
                                Haptics.tap()
                                store.openMapForWishlistPlace(place)
                            } label: {
                                Image(systemName: "map.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 36, height: 36)
                                    .background(theme.accent.opacity(0.12), in: Circle())
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AppStrings.t("Lihat di Peta", en: "Show on Map"))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button {
                                store.openMapForWishlistPlace(place)
                            } label: {
                                Label(AppStrings.t("Lihat di Peta", en: "Show on Map"), systemImage: "map")
                            }
                            Button {
                                Task { await store.toggleWishlistVisited(place) }
                            } label: {
                                Label(
                                    visited ? AppStrings.t("Tandai Belum Pergi", en: "Mark Unvisited") : AppStrings.t("Tandai Sudah Pergi", en: "Mark Visited"),
                                    systemImage: visited ? "circle" : "checkmark.circle"
                                )
                            }
                            Divider()
                            Button(role: .destructive) {
                                Task { await store.deleteWishlistPlace(place) }
                            } label: {
                                Label(AppStrings.t("Hapus Tempat", en: "Delete Place"), systemImage: "trash")
                            }
                        }

                        if idx < filteredPlaces.count - 1 {
                            Rectangle()
                                .fill(theme.separator.opacity(0.6))
                                .frame(height: 0.5)
                                .padding(.leading, 56)
                        }
                    }
                }
                .appQuietCard(cornerRadius: AppRadius.card)
            }
        }
    }

    // MARK: - 2. Explore

    private var exploreSection: some View {
        VStack(spacing: 0) {
            ForEach(Array(curatedSpots.enumerated()), id: \.element.id) { idx, spot in
                let saved = store.wishlistPlaces.contains { $0.name.localizedCaseInsensitiveCompare(spot.name) == .orderedSame }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spot.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.ink)
                        Text("\(spot.area) · \(spot.budget)")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryInk)
                    }
                    Spacer()
                    Button {
                        guard !saved else { return }
                        Haptics.tap()
                        let item = WishlistPlace(
                            id: "wish-\(UUID().uuidString.lowercased().prefix(8))",
                            name: spot.name,
                            category: spot.category,
                            mapUrl: nil,
                            area: spot.area,
                            budgetEstimate: spot.budget,
                            priority: "Tinggi",
                            requestedBy: store.activeProfile.rawValue,
                            notes: nil,
                            tags: [spot.category.label],
                            createdAt: ISO8601Cache.nowString(),
                            isVisited: false
                        )
                        Task { await store.addWishlistPlace(item) }
                    } label: {
                        Text(saved ? AppStrings.t("Tersimpan", en: "Saved") : AppStrings.t("Tambah", en: "Add"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(saved ? theme.mutedInk : theme.accent)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(saved ? Color.clear : theme.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(saved)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if idx < curatedSpots.count - 1 {
                    Rectangle()
                        .fill(theme.separator.opacity(0.6))
                        .frame(height: 0.5)
                        .padding(.leading, 16)
                }
            }
        }
        .appQuietCard(cornerRadius: AppRadius.card)
    }

    // MARK: - 3. Drinks

    private var drinksSection: some View {
        let list = store.drinks
            .filter { drinkFilter == "semua" || $0.type == drinkFilter }
            .sorted { $0.rating > $1.rating }

        return VStack(spacing: AppSpacing.md) {
            HStack(spacing: AppSpacing.sm) {
                drinkChip("semua", AppStrings.t("Semua", en: "All"))
                drinkChip("matcha", AppStrings.t("Matcha Soffie", en: "Soffie's Matcha"))
                drinkChip("kopi", AppStrings.t("Kopi Savero", en: "Savero's Coffee"))
                Spacer()
            }

            if list.isEmpty {
                Text(AppStrings.t("Belum ada review minuman.", en: "No drink reviews yet."))
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryInk)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .appQuietCard(cornerRadius: AppRadius.card)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, drink in
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                                .frame(width: 22)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(drink.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.ink)
                                Text("\(drink.venueName) · \(drink.forWhom)")
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryInk)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Rp \(drink.price / 1000)k")
                                    .font(.footnote.weight(.medium).monospacedDigit())
                                    .foregroundStyle(theme.ink)
                                HStack(spacing: 2) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 10))
                                    Text("\(drink.rating)/5")
                                        .font(.caption.monospacedDigit())
                                }
                                .foregroundStyle(SemanticPalette.gold(isLight: theme.isLight))
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if idx < list.count - 1 {
                            Rectangle()
                                .fill(theme.separator.opacity(0.6))
                                .frame(height: 0.5)
                                .padding(.leading, 50)
                        }
                    }
                }
                .appQuietCard(cornerRadius: AppRadius.card)
            }
        }
    }

    private func drinkChip(_ id: String, _ label: String) -> some View {
        let active = drinkFilter == id
        return Button {
            Haptics.selection()
            drinkFilter = id
        } label: {
            Text(label)
                .font(.footnote.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? theme.accentInk : theme.secondaryInk)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(active ? theme.accent : theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.55))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Date Roulette (Expressive Native Stage)

    private var rouletteSection: some View {
        VStack(spacing: AppSpacing.lg) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(theme.accent.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: rouletteWinner != nil ? "mappin.and.ellipse" : "dice.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(theme.accent)
                }

                if let current = rouletteWinner ?? rouletteCandidate {
                    Text(current.name)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                    Text("\(current.area) · \(current.budgetEstimate)")
                        .font(.footnote)
                        .foregroundStyle(theme.secondaryInk)
                } else {
                    Text(AppStrings.t("Bingung mau ke mana?", en: "Not sure where to go?"))
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(theme.ink)
                    Text(AppStrings.t(
                        "\(unvisitedPlaces.count) tempat siap diacak dari daftar kalian",
                        en: "\(unvisitedPlaces.count) unvisited spots ready to spin"
                    ))
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryInk)
                    .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .padding(.horizontal, 16)
            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Button {
                spinRoulette()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "shuffle")
                        .font(.footnote.weight(.semibold))
                    Text(isSpinning
                         ? AppStrings.t("Mengacak...", en: "Spinning...")
                         : AppStrings.t("Acak Tujuan", en: "Pick a Spot"))
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(theme.accentInk)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.97))
            .disabled(isSpinning || unvisitedPlaces.isEmpty)

            if let winner = rouletteWinner {
                HStack(spacing: 10) {
                    Button {
                        Haptics.tap()
                        store.openMapForWishlistPlace(winner)
                    } label: {
                        Label(AppStrings.t("Buka Peta", en: "Show on Map"), systemImage: "map")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(theme.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))

                    Button {
                        Haptics.success()
                        Task {
                            await store.toggleWishlistVisited(winner)
                            rouletteWinner = nil
                        }
                    } label: {
                        Label(AppStrings.t("Tandai Pergi", en: "Mark Visited"), systemImage: "checkmark.circle")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))
                }
            }
        }
        .padding(AppSpacing.lg)
        .appQuietCard(cornerRadius: AppRadius.card)
    }

    private func spinRoulette() {
        let pool = unvisitedPlaces
        guard !pool.isEmpty else { return }
        isSpinning = true
        rouletteWinner = nil
        Task {
            for step in 0..<14 {
                rouletteCandidate = pool[Int.random(in: 0..<pool.count)]
                Haptics.selection()
                SoundEngine.shared.playTap()
                try? await Task.sleep(for: .milliseconds(55 + step * 18))
            }
            rouletteWinner = pool.randomElement()
            isSpinning = false
            Haptics.success()
            SoundEngine.shared.playClimaxFanfare()
        }
    }

    private func priorityRank(_ p: String) -> Int {
        switch p.lowercased() {
        case "tinggi", "high": return 3
        case "sedang", "medium": return 2
        default: return 1
        }
    }

    private func priorityColor(_ p: String) -> Color {
        switch p.lowercased() {
        case "tinggi", "high": return theme.accent
        case "sedang", "medium": return SemanticPalette.gold(isLight: theme.isLight)
        default: return SemanticPalette.success
        }
    }
}

private struct AddWishlistPlaceSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var area = "Tembalang"
    @State private var category: PinCategory = .kafe
    @State private var budget = "Rp 50k–100k"
    @State private var priority = "Tinggi"

    var body: some View {
        NavigationStack {
            Form {
                Section(AppStrings.t("Tempat", en: "Place")) {
                    TextField(AppStrings.t("Nama tempat", en: "Place name"), text: $name)
                    TextField(AppStrings.t("Area", en: "Area"), text: $area)
                    Picker(AppStrings.t("Kategori", en: "Category"), selection: $category) {
                        ForEach(PinCategory.allCases) { Text($0.label).tag($0) }
                    }
                    TextField(AppStrings.t("Budget", en: "Budget"), text: $budget)
                    Picker(AppStrings.t("Prioritas", en: "Priority"), selection: $priority) {
                        Text(AppStrings.t("Tinggi", en: "High")).tag("Tinggi")
                        Text(AppStrings.t("Sedang", en: "Medium")).tag("Sedang")
                        Text(AppStrings.t("Santai", en: "Low")).tag("Santai")
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(AppStrings.t("Tempat Baru", en: "New Place"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppStrings.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let place = WishlistPlace(
                            id: "wish-\(UUID().uuidString.lowercased().prefix(8))",
                            name: name.trimmingCharacters(in: .whitespaces),
                            category: category,
                            mapUrl: nil,
                            area: area,
                            budgetEstimate: budget,
                            priority: priority,
                            requestedBy: store.activeProfile.rawValue,
                            notes: nil,
                            tags: [category.label],
                            createdAt: ISO8601Cache.nowString(),
                            isVisited: false
                        )
                        Task {
                            await store.addWishlistPlace(place)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct AddDrinkReviewSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var type = "matcha"
    @State private var venue = ""
    @State private var price = 32000
    @State private var rating = 5
    @State private var forWhom = "Soffie"

    var body: some View {
        NavigationStack {
            Form {
                Section(AppStrings.t("Minuman", en: "Drink")) {
                    TextField(AppStrings.t("Nama menu", en: "Drink name"), text: $name)
                    Picker(AppStrings.t("Jenis", en: "Type"), selection: $type) {
                        Text("Matcha").tag("matcha")
                        Text(AppStrings.t("Kopi", en: "Coffee")).tag("kopi")
                        Text(AppStrings.t("Non-kopi", en: "Non-coffee")).tag("non-kopi")
                    }
                    .pickerStyle(.segmented)
                    TextField(AppStrings.t("Kafe", en: "Cafe"), text: $venue)
                    Picker(AppStrings.t("Untuk", en: "For"), selection: $forWhom) {
                        Text("Soffie").tag("Soffie")
                        Text("Savero").tag("Savero")
                        Text(AppStrings.t("Berdua", en: "Both")).tag("Berdua")
                    }
                    Stepper("\(AppStrings.t("Harga", en: "Price")): Rp \(price / 1000)k", value: $price, in: 10000...150000, step: 2000)
                    Stepper("Rating: \(rating)/5", value: $rating, in: 1...5)
                }
            }
            .navigationTitle(AppStrings.t("Review Minuman", en: "Drink Review"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppStrings.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let drink = DrinkReviewItem(
                            id: "drk-\(UUID().uuidString.lowercased().prefix(8))",
                            name: name.trimmingCharacters(in: .whitespaces),
                            type: type,
                            venueName: venue.isEmpty ? "Semarang" : venue,
                            price: price,
                            rating: rating,
                            forWhom: forWhom,
                            tastingNotes: ""
                        )
                        store.drinks.insert(drink, at: 0)
                        store.saveDrinks()
                        Haptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
