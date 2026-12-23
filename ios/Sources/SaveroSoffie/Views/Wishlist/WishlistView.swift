import SwiftUI

private enum WishlistSubTab: String, CaseIterable, Identifiable {
    case tempat = "Tempat"
    case eksplor = "Eksplor"
    case minuman = "Minuman"
    case acak = "Acak"

    var id: String { rawValue }
}

private enum WishlistSortMode: String, CaseIterable {
    case belumPergi = "Belum pergi"
    case prioritas = "Prioritas"
    case terbaru = "Terbaru"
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
            VStack(spacing: 14) {
                // Compact Calm Inline Bar (Zero Double-Header Clutter inside Agenda!)
                HStack(alignment: .center, spacing: 10) {
                    Text("\(visitedCount)/\(store.wishlistPlaces.count) \(AppStrings.t("tercapai", en: "visited"))")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                    Spacer()
                    Menu {
                        Button { showAddPlace = true } label: {
                            Label("Tempat baru", systemImage: "mappin")
                        }
                        Button { showAddDrink = true } label: {
                            Label("Review minuman", systemImage: "cup.and.saucer")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                            Text(AppStrings.t("Tambah", en: "Add"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.accentInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(theme.accent, in: Capsule())
                    }
                }

                // Quiet Sub-Filter Pills (Avoids Stacked Double Segmented Bars under Agenda!)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(WishlistSubTab.allCases) { tab in
                            let sel = subTab == tab
                            Button {
                                Haptics.selection()
                                withAnimation(.easeOut(duration: 0.18)) { subTab = tab }
                            } label: {
                                Text(tab.rawValue)
                                    .font(.system(size: 12.5, weight: sel ? .semibold : .medium))
                                    .foregroundStyle(sel ? theme.accentInk : theme.secondaryInk)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 6.5)
                                    .background(sel ? theme.accent : theme.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(sel ? Color.clear : theme.separator.opacity(0.65), lineWidth: 0.6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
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
            .padding(.horizontal, 16)
            .padding(.top, 8)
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

    // MARK: - 1. Tempat

    private var placesSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(theme.mutedInk)
                    TextField("Cari tempat", text: $searchText)
                        .font(.system(size: 15))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .appleContentCard(cornerRadius: 12)
                .keyboardProtectedZone("wishlist-search")

                Menu {
                    ForEach(WishlistSortMode.allCases, id: \.self) { mode in
                        Button { sortMode = mode } label: {
                            Label(mode.rawValue, systemImage: sortMode == mode ? "checkmark" : "")
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 42, height: 42)
                        .appleContentCard(cornerRadius: 12)
                }
            }

            if filteredPlaces.isEmpty {
                Text("Belum ada tempat.")
                    .font(.system(size: 14))
                    .foregroundStyle(theme.secondaryInk)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .appleContentCard(cornerRadius: 18)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredPlaces.enumerated()), id: \.element.id) { idx, place in
                        let visited = place.isVisited ?? false
                        HStack(spacing: 12) {
                            Button {
                                Task { await store.toggleWishlistVisited(place) }
                            } label: {
                                Image(systemName: visited ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(visited ? SemanticPalette.success : theme.mutedInk)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(place.name)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .strikethrough(visited, color: theme.mutedInk)
                                    Circle()
                                        .fill(priorityColor(place.priority))
                                        .frame(width: 6, height: 6)
                                }
                                Text("\(place.area) · \(place.budgetEstimate)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.secondaryInk)
                            }

                            Spacer()

                            Button {
                                Haptics.tap()
                                store.openMapForWishlistPlace(place)
                            } label: {
                                Image(systemName: "map.fill")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 30, height: 30)
                                    .background(theme.accent.opacity(0.12), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AppStrings.t("Lihat di Peta", en: "Show on Map"))

                            Button(role: .destructive) {
                                Task { await store.deleteWishlistPlace(place) }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 13))
                                    .foregroundStyle(theme.mutedInk)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if idx < filteredPlaces.count - 1 {
                            Divider().padding(.leading, 48)
                        }
                    }
                }
                .appleContentCard(cornerRadius: 18)
            }
        }
    }

    // MARK: - 2. Eksplor

    private var exploreSection: some View {
        VStack(spacing: 0) {
            ForEach(Array(curatedSpots.enumerated()), id: \.element.id) { idx, spot in
                let saved = store.wishlistPlaces.contains { $0.name.localizedCaseInsensitiveCompare(spot.name) == .orderedSame }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spot.name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(theme.ink)
                        Text("\(spot.area) · \(spot.budget)")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                    }
                    Spacer()
                    Button {
                        guard !saved else { return }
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
                        Text(saved ? "Tersimpan" : "Tambah")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(saved ? theme.mutedInk : theme.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(saved)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                if idx < curatedSpots.count - 1 { Divider().padding(.leading, 16) }
            }
        }
        .appleContentCard(cornerRadius: 18)
    }

    // MARK: - 3. Minuman

    private var drinksSection: some View {
        let list = store.drinks
            .filter { drinkFilter == "semua" || $0.type == drinkFilter }
            .sorted { $0.rating > $1.rating }

        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                drinkChip("semua", "Semua")
                drinkChip("matcha", "Matcha Soffie")
                drinkChip("kopi", "Kopi Savero")
                Spacer()
            }

            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, drink in
                    HStack(spacing: 12) {
                        Text("\(idx + 1)")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.mutedInk)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(drink.name)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.ink)
                            Text("\(drink.venueName) · \(drink.forWhom)")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryInk)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Rp \(drink.price / 1000)k")
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(theme.ink)
                            Text("\(drink.rating)/5")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(SemanticPalette.gold(isLight: theme.isLight))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if idx < list.count - 1 { Divider().padding(.leading, 50) }
                }
            }
            .appleContentCard(cornerRadius: 18)
        }
    }

    private func drinkChip(_ id: String, _ label: String) -> some View {
        let active = drinkFilter == id
        return Button {
            Haptics.selection()
            drinkFilter = id
        } label: {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? .white : theme.secondaryInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(active ? theme.accent : theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? .clear : theme.separator, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Date Roulette

    private var rouletteSection: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(theme.surface2)
                    .frame(height: 112)

                if let current = rouletteWinner ?? rouletteCandidate {
                    VStack(spacing: 4) {
                        Text(current.name)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .multilineTextAlignment(.center)
                        Text("\(current.area) · \(current.budgetEstimate)")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.secondaryInk)
                    }
                    .padding(.horizontal, 16)
                } else {
                    Text("\(unvisitedPlaces.count) tempat belum dikunjungi")
                        .font(.system(size: 14))
                        .foregroundStyle(theme.secondaryInk)
                }
            }

            Button {
                spinRoulette()
            } label: {
                Text(isSpinning ? "Mengacak" : "Acak tujuan")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .liquidPrimaryButton()
            .disabled(isSpinning || unvisitedPlaces.isEmpty)

            if let winner = rouletteWinner {
                HStack(spacing: 10) {
                    Button("Buka Maps") {
                        let q = "\(winner.name) Semarang".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                        if let url = URL(string: "http://maps.apple.com/?q=\(q)") {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .liquidSecondaryButton()

                    Button("Tandai pergi") {
                        Task {
                            await store.toggleWishlistVisited(winner)
                            rouletteWinner = nil
                        }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .liquidSecondaryButton()
                }
            }
        }
        .padding(18)
        .appleContentCard(cornerRadius: 18)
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
                Section("Tempat") {
                    TextField("Nama tempat", text: $name)
                    TextField("Area", text: $area)
                    Picker("Kategori", selection: $category) {
                        ForEach(PinCategory.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Budget", text: $budget)
                    Picker("Prioritas", selection: $priority) {
                        Text("Tinggi").tag("Tinggi")
                        Text("Sedang").tag("Sedang")
                        Text("Santai").tag("Santai")
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("Tempat baru")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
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
                Section("Minuman") {
                    TextField("Nama menu", text: $name)
                    Picker("Jenis", selection: $type) {
                        Text("Matcha").tag("matcha")
                        Text("Kopi").tag("kopi")
                        Text("Non-kopi").tag("non-kopi")
                    }
                    .pickerStyle(.segmented)
                    TextField("Kafe", text: $venue)
                    Picker("Untuk", selection: $forWhom) {
                        Text("Soffie").tag("Soffie")
                        Text("Savero").tag("Savero")
                        Text("Berdua").tag("Berdua")
                    }
                    Stepper("Harga: Rp \(price / 1000)k", value: $price, in: 10000...150000, step: 2000)
                    Stepper("Rating: \(rating)/5", value: $rating, in: 1...5)
                }
            }
            .navigationTitle("Review minuman")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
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
