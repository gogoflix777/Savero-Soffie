import CoreLocation
import MapKit
import PhotosUI
import SwiftUI
import UIKit

// MARK: - Multi-Source Place Autocomplete Helper (Used inside Landmark / Memory Pin Editor Sheets)

@MainActor
@Observable
final class PlaceSearchHelper {
    var query: String = ""
    var results: [MapPlaceResult] = []
    var isSearching: Bool = false

    private var searchTask: Task<Void, Never>?

    func search(_ text: String, near center: CLLocationCoordinate2D? = nil) {
        query = text
        searchTask?.cancel()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 2 else {
            results = []
            isSearching = false
            return
        }

        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(260))
            if Task.isCancelled { return }
            let anchor = center ?? CLLocationCoordinate2D(latitude: -7.0051, longitude: 110.4381)
            let items = await MapPlaceSearchService.shared.search(query: cleaned, near: anchor, limit: 8)
            if !Task.isCancelled {
                self.results = items
            }
            self.isSearching = false
        }
    }
}

// MARK: - 1. Add Landmark Sheet (Rumah, Kos, Gym, Kampus, Kafe Langganan — Used by Mimo Smart OTW!)

struct AddLandmarkSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let initialTitle: String?
    let initialAddress: String?
    let initialCoordinate: CLLocationCoordinate2D?

    @State private var searcher = PlaceSearchHelper()
    @State private var label = ""
    @State private var aliasesText = ""
    @State private var ownerScope = "Berdua"
    @State private var selectedIcon = "mappin.circle.fill"
    @State private var selectedCategory = "lainnya"
    @State private var pickedCoord: CLLocationCoordinate2D?
    @State private var pickedAddress: String?

    init(
        initialTitle: String? = nil,
        initialAddress: String? = nil,
        initialCoordinate: CLLocationCoordinate2D? = nil
    ) {
        self.initialTitle = initialTitle
        self.initialAddress = initialAddress
        self.initialCoordinate = initialCoordinate
        _label = State(initialValue: initialTitle ?? "")
        _pickedCoord = State(initialValue: initialCoordinate)
        _pickedAddress = State(initialValue: initialAddress)
    }

    private var theme: ThemeEngine { ThemeEngine.shared }

    private let iconOptions: [(icon: String, name: String, cat: String)] = [
        ("house.fill", "Rumah", "rumah"),
        ("bed.double.fill", "Kos", "kos"),
        ("dumbbell.fill", "Gym", "rekreasi"),
        ("cup.and.saucer.fill", "Kafe", "kafe"),
        ("graduationcap.fill", "Kampus", "lainnya"),
        ("cross.case.fill", "RS / Klinik", "lainnya"),
        ("fork.knife", "Resto", "restoran"),
        ("mappin.circle.fill", "Lainnya", "lainnya")
    ]

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            Form {
                Section(AppStrings.t("Lokasi Landmark (atau Pakai Posisi Sekarang)", en: "Landmark Location (or Use Current GPS)")) {
                    TextField(AppStrings.t("Cari mis. KOV BSB, Gym, UNDIP...", en: "Search e.g. KOV BSB, Gym..."), text: Binding(
                        get: { searcher.query },
                        set: { searcher.search($0, near: SmartLocationEngine.shared.currentLocation?.coordinate) }
                    ))

                    if searcher.isSearching {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.8)
                            Text(AppStrings.t("Mencari tempat...", en: "Searching places..."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    ForEach(searcher.results) { item in
                        Button {
                            Haptics.selection()
                            pickedCoord = item.coordinate
                            pickedAddress = item.subtitle.isEmpty ? item.name : item.subtitle
                            if label.isEmpty {
                                label = item.name
                            }
                            searcher.results = []
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.ink)
                                    if !item.subtitle.isEmpty {
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(theme.secondaryInk)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                Text(item.source.badgeLabel)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.secondaryInk)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(theme.surface2, in: Capsule())
                            }
                        }
                    }

                    Button {
                        Haptics.tap()
                        if let loc = SmartLocationEngine.shared.currentLocation?.coordinate {
                            pickedCoord = loc
                            pickedAddress = SmartLocationEngine.shared.currentAreaLabel
                        }
                    } label: {
                        Label(
                            pickedAddress ?? AppStrings.t("Gunakan Posisi GPS Sekarang", en: "Use Current GPS Position"),
                            systemImage: "location.fill"
                        )
                        .foregroundStyle(theme.accent)
                    }
                }

                Section(AppStrings.t("Detail Landmark 3D", en: "3D Landmark Details")) {
                    TextField(AppStrings.t("Nama Landmark (mis. Gym, Kos Soffie)", en: "Landmark name"), text: $label)
                    TextField(AppStrings.t("Kata kunci OTW (mis. gym, ngegym, latihan)", en: "OTW aliases (comma-separated)"), text: $aliasesText)

                    Picker(AppStrings.t("Pemilik", en: "Owner"), selection: $ownerScope) {
                        Text("Berdua").tag("Berdua")
                        Text("Savero").tag("Savero")
                        Text("Soffie").tag("Soffie")
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(iconOptions, id: \.icon) { opt in
                                let sel = selectedIcon == opt.icon
                                Button {
                                    Haptics.selection()
                                    selectedIcon = opt.icon
                                    selectedCategory = opt.cat
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: opt.icon)
                                            .font(.system(size: 12, weight: .semibold))
                                        Text(opt.name)
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundStyle(sel ? theme.accentInk : theme.ink)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(sel ? theme.accent : theme.surface2, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle(AppStrings.t("Simpan Landmark 3D", en: "Save 3D Landmark"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let coord = pickedCoord
                            ?? SmartLocationEngine.shared.currentLocation?.coordinate
                            ?? CLLocationCoordinate2D(latitude: -7.0505, longitude: 110.4381)
                        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanLabel.isEmpty else { return }
                        var aliases = aliasesText
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        if aliases.isEmpty { aliases = [cleanLabel.lowercased()] }
                        dismiss()
                        Task {
                            await store.addKnownPlace(
                                label: cleanLabel,
                                ownerScope: ownerScope,
                                aliases: aliases,
                                lat: coord.latitude,
                                lng: coord.longitude,
                                iconName: selectedIcon,
                                category: selectedCategory
                            )
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .applyAppTheme()
    }
}

// MARK: - 2. Create & Edit Polaroid Memory Pin Sheet (Multi-Photo + Date & Time + Tags + Location!)

private struct LocalPickedMemoryPhoto: Identifiable {
    let id = UUID()
    let preview: UIImage
    let jpegData: Data
}

struct AddMemoryPinSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let existingPin: MemoryPin?
    let initialTitle: String?
    let initialAddress: String?
    let initialCoordinate: CLLocationCoordinate2D?

    @State private var searcher = PlaceSearchHelper()
    @State private var title: String
    @State private var description: String
    @State private var tagsText: String
    @State private var category: PinCategory
    @State private var rating: Int
    @State private var isSensitive: Bool
    @State private var memoryDate: Date
    @State private var includeTime: Bool
    @State private var memoryTime: Date
    @State private var pickedCoord: CLLocationCoordinate2D?
    @State private var pickedAddress: String?

    // Multi-photo support (existing uploaded refs + newly added local photos)
    @State private var keptPhotoRefs: [String]
    @State private var newlyPickedPhotos: [LocalPickedMemoryPhoto] = []
    @State private var pickedPhotoItems: [PhotosPickerItem] = []
    @State private var isLoadingPhotos = false
    @State private var isSaving = false

    init(
        existingPin: MemoryPin? = nil,
        initialTitle: String? = nil,
        initialAddress: String? = nil,
        initialCoordinate: CLLocationCoordinate2D? = nil
    ) {
        self.existingPin = existingPin
        self.initialTitle = initialTitle
        self.initialAddress = initialAddress
        self.initialCoordinate = initialCoordinate

        let now = Date()
        if let pin = existingPin {
            _title = State(initialValue: pin.title)
            _description = State(initialValue: pin.description)
            _tagsText = State(initialValue: pin.tags.joined(separator: ", "))
            _category = State(initialValue: pin.category)
            _rating = State(initialValue: max(1, min(5, pin.rating)))
            _isSensitive = State(initialValue: pin.isSensitive ?? false)
            _memoryDate = State(initialValue: Self.parseJakartaYMD(pin.date) ?? now)
            if let hm = pin.time, let parsedT = Self.parseJakartaHM(hm) {
                _includeTime = State(initialValue: true)
                _memoryTime = State(initialValue: parsedT)
            } else {
                _includeTime = State(initialValue: false)
                _memoryTime = State(initialValue: now)
            }
            _pickedCoord = State(initialValue: CLLocationCoordinate2D(latitude: pin.lat, longitude: pin.lng))
            _pickedAddress = State(initialValue: String(format: "%.5f, %.5f", pin.lat, pin.lng))
            _keptPhotoRefs = State(initialValue: pin.photos)
        } else {
            _title = State(initialValue: initialTitle ?? "")
            _description = State(initialValue: "")
            _tagsText = State(initialValue: "")
            _category = State(initialValue: .kafe)
            _rating = State(initialValue: 5)
            _isSensitive = State(initialValue: false)
            _memoryDate = State(initialValue: now)
            _includeTime = State(initialValue: true)
            _memoryTime = State(initialValue: now)
            _pickedCoord = State(initialValue: initialCoordinate)
            _pickedAddress = State(initialValue: initialAddress)
            _keptPhotoRefs = State(initialValue: [])
        }
    }

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var isEditing: Bool { existingPin != nil }
    private var totalPhotoCount: Int { keptPhotoRefs.count + newlyPickedPhotos.count }
    private var remainingPhotoSlots: Int { max(1, 6 - totalPhotoCount) }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            Form {
                // 1. Multi-Photo Polaroid Gallery Section
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        if !keptPhotoRefs.isEmpty || !newlyPickedPhotos.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    // Existing uploaded cloud photos
                                    ForEach(keptPhotoRefs, id: \.self) { ref in
                                        ZStack(alignment: .topTrailing) {
                                            Group {
                                                if let url = store.resolvedPhotoURL(for: ref) {
                                                    CachedRemoteImage(url: url, maxPixelSize: 220) { img in
                                                        img.resizable().scaledToFill()
                                                    } placeholder: {
                                                        theme.surface2
                                                    }
                                                } else {
                                                    theme.surface2
                                                }
                                            }
                                            .frame(width: 78, height: 78)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                            Button {
                                                Haptics.tap()
                                                keptPhotoRefs.removeAll { $0 == ref }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.system(size: 18))
                                                    .foregroundStyle(.white, SemanticPalette.destructive)
                                            }
                                            .buttonStyle(.plain)
                                            .offset(x: 5, y: -5)
                                        }
                                        .padding(.top, 5)
                                        .padding(.trailing, 4)
                                    }

                                    // Newly added local photos (pending upload)
                                    ForEach(newlyPickedPhotos) { item in
                                        ZStack(alignment: .topTrailing) {
                                            Image(uiImage: item.preview)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 78, height: 78)
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .strokeBorder(theme.accent, lineWidth: 1.5)
                                                )

                                            Button {
                                                Haptics.tap()
                                                newlyPickedPhotos.removeAll { $0.id == item.id }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.system(size: 18))
                                                    .foregroundStyle(.white, SemanticPalette.destructive)
                                            }
                                            .buttonStyle(.plain)
                                            .offset(x: 5, y: -5)
                                        }
                                        .padding(.top, 5)
                                        .padding(.trailing, 4)
                                    }
                                }
                            }
                        }

                        if totalPhotoCount < 6 {
                            let pickAccent = theme.accent
                            let pickSecInk = theme.secondaryInk
                            let photoCount = totalPhotoCount
                            let hasAny = photoCount > 0
                            let loadingNow = isLoadingPhotos
                            let slots = remainingPhotoSlots
                            PhotosPicker(
                                selection: $pickedPhotoItems,
                                maxSelectionCount: slots,
                                matching: .images
                            ) {
                                HStack(spacing: 10) {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(pickAccent)
                                        .frame(width: 42, height: 42)
                                        .background(pickAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(hasAny
                                             ? AppStrings.t("Tambah Foto Lagi (\(photoCount)/6)", en: "Add More Photos (\(photoCount)/6)")
                                             : AppStrings.t("Pilih Foto Kenangan (maks 6)", en: "Pick Memory Photos (up to 6)"))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(pickAccent)
                                        Text(AppStrings.t("Akan tampil sebagai Pin Polaroid & galeri", en: "Appears as a Polaroid Pin & gallery"))
                                            .font(.caption)
                                            .foregroundStyle(pickSecInk)
                                    }

                                    Spacer()
                                    if loadingNow {
                                        ProgressView().scaleEffect(0.8)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text(AppStrings.t("Foto Polaroid Kenangan", en: "Polaroid Memory Photos"))
                }

                // 2. Date & Time Section (Tanggal & Jam Kenangan!)
                Section(AppStrings.t("Waktu Momen", en: "Date & Time")) {
                    DatePicker(
                        AppStrings.t("Tanggal", en: "Date"),
                        selection: $memoryDate,
                        displayedComponents: .date
                    )
                    .tint(theme.accent)

                    Toggle(AppStrings.t("Catat Jam", en: "Include Time"), isOn: $includeTime)
                        .tint(theme.accent)

                    if includeTime {
                        DatePicker(
                            AppStrings.t("Jam", en: "Time"),
                            selection: $memoryTime,
                            displayedComponents: .hourAndMinute
                        )
                        .tint(theme.accent)
                    }
                }

                // 3. Location Section
                Section(AppStrings.t("Lokasi Kenangan", en: "Location")) {
                    TextField(AppStrings.t("Cari atau ganti tempat...", en: "Search or change location..."), text: Binding(
                        get: { searcher.query },
                        set: { searcher.search($0, near: SmartLocationEngine.shared.currentLocation?.coordinate) }
                    ))

                    ForEach(searcher.results) { item in
                        Button {
                            Haptics.selection()
                            pickedCoord = item.coordinate
                            pickedAddress = item.subtitle.isEmpty ? item.name : item.subtitle
                            if title.isEmpty { title = item.name }
                            searcher.results = []
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.ink)
                                    if !item.subtitle.isEmpty {
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(theme.secondaryInk)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                Text(item.source.badgeLabel)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.secondaryInk)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(theme.surface2, in: Capsule())
                            }
                        }
                    }

                    Button {
                        Haptics.tap()
                        if let loc = SmartLocationEngine.shared.currentLocation?.coordinate {
                            pickedCoord = loc
                            pickedAddress = SmartLocationEngine.shared.currentAreaLabel
                        }
                    } label: {
                        Label(
                            pickedAddress ?? AppStrings.t("Pakai Lokasi GPS Saat Ini", en: "Use Current GPS Location"),
                            systemImage: "location.fill"
                        )
                        .foregroundStyle(theme.accent)
                    }
                }

                // 4. Memory Story & Metadata Section
                Section(AppStrings.t("Cerita & Detail", en: "Story & Details")) {
                    TextField(AppStrings.t("Judul kenangan", en: "Memory title"), text: $title)

                    Picker(AppStrings.t("Kategori", en: "Category"), selection: $category) {
                        ForEach(PinCategory.allCases) { cat in
                            Label(cat.label, systemImage: cat.systemImage).tag(cat)
                        }
                    }

                    Stepper(
                        AppStrings.t("Rating Hati: \(rating) / 5", en: "Heart Rating: \(rating) / 5"),
                        value: $rating,
                        in: 1...5
                    )

                    TextField(AppStrings.t("Tag (pisahkan koma, mis. Kencan, Malam)", en: "Tags (comma-separated)"), text: $tagsText)

                    TextField(AppStrings.t("Cerita singkat berdua...", en: "Short story together..."), text: $description, axis: .vertical)
                        .lineLimit(3...6)

                    Toggle(AppStrings.t("Sembunyikan di Mode Tamu", en: "Hide in Guest Mode"), isOn: $isSensitive)
                        .tint(theme.accent)
                }
            }
            .navigationTitle(isEditing
                             ? AppStrings.t("Edit Pin Kenangan", en: "Edit Memory Pin")
                             : AppStrings.t("Tambah Pin Kenangan", en: "Add Memory Pin"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.cancel) { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? AppStrings.t("Menyimpan...", en: "Saving...") : AppStrings.save) {
                        saveMemory()
                    }
                    .fontWeight(.semibold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving || isLoadingPhotos)
                }
            }
            .onChange(of: pickedPhotoItems) { _, items in
                guard !items.isEmpty else { return }
                isLoadingPhotos = true
                Task {
                    var loaded: [LocalPickedMemoryPhoto] = []
                    for item in items {
                        if let raw = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: raw) {
                            let resized = Self.downscaleImage(img, maxSide: 1200)
                            if let jpg = resized.jpegData(compressionQuality: 0.80) {
                                loaded.append(LocalPickedMemoryPhoto(preview: resized, jpegData: jpg))
                            }
                        }
                    }
                    newlyPickedPhotos.append(contentsOf: loaded)
                    pickedPhotoItems = []
                    isLoadingPhotos = false
                }
            }
        }
        .applyAppTheme()
    }

    private func saveMemory() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        isSaving = true

        let coord = pickedCoord
            ?? SmartLocationEngine.shared.currentLocation?.coordinate
            ?? CLLocationCoordinate2D(latitude: -7.0051, longitude: 110.4381)

        let dateStr = Self.formatJakartaYMD(memoryDate)
        let timeStr: String? = includeTime ? Self.formatJakartaHM(memoryTime) : nil
        var parsedTags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if parsedTags.isEmpty {
            parsedTags = [category.label]
        }

        let newDataList = newlyPickedPhotos.map(\.jpegData)

        if let existing = existingPin {
            let updated = MemoryPin(
                id: existing.id,
                title: cleanTitle,
                date: dateStr,
                time: timeStr,
                description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                photos: keptPhotoRefs,
                rating: rating,
                tags: parsedTags,
                category: category,
                lat: coord.latitude,
                lng: coord.longitude,
                mapUrl: "https://maps.google.com/?q=\(coord.latitude),\(coord.longitude)",
                status: existing.status,
                addedBy: existing.addedBy,
                isSensitive: isSensitive
            )
            Task {
                await store.updateMemoryPinWithPhotos(updated, keptPhotoRefs: keptPhotoRefs, newJpegDataList: newDataList)
                isSaving = false
                dismiss()
            }
        } else {
            let pin = MemoryPin(
                id: "pin-\(UUID().uuidString.lowercased().prefix(8))",
                title: cleanTitle,
                date: dateStr,
                time: timeStr,
                description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                photos: [],
                rating: rating,
                tags: parsedTags,
                category: category,
                lat: coord.latitude,
                lng: coord.longitude,
                mapUrl: "https://maps.google.com/?q=\(coord.latitude),\(coord.longitude)",
                status: "visited",
                addedBy: store.activeProfile.rawValue,
                isSensitive: isSensitive
            )
            Task {
                await store.addMemoryPinWithPhotos(pin, newJpegDataList: newDataList)
                isSaving = false
                dismiss()
            }
        }
    }

    private static func downscaleImage(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let m = max(image.size.width, image.size.height)
        guard m > maxSide else { return image }
        let s = maxSide / m
        let sz = CGSize(width: image.size.width * s, height: image.size.height * s)
        return UIGraphicsImageRenderer(size: sz).image { _ in
            image.draw(in: CGRect(origin: .zero, size: sz))
        }
    }

    private static func formatJakartaYMD(_ date: Date) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Jakarta")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func formatJakartaHM(_ date: Date) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Jakarta")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private static func parseJakartaYMD(_ ymd: String) -> Date? {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Jakarta")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: ymd)
    }

    private static func parseJakartaHM(_ hm: String) -> Date? {
        let parts = hm.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        return cal.date(bySettingHour: h, minute: m, second: 0, of: Date())
    }
}

// MARK: - 3. Polaroid Memory Pin Detail Sheet (Photo Carousel + Live Edit + Promote to Landmark + Delete)

struct MemoryPinDetailModal: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let pin: MemoryPin
    @State private var showEditSheet = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    /// Always reads latest live state so edits immediately reflect inside the modal!
    private var livePin: MemoryPin {
        store.pins.first(where: { $0.id == pin.id }) ?? pin
    }

    var body: some View {
        let _ = theme.palette
        let current = livePin
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !current.photos.isEmpty {
                        TabView {
                            ForEach(current.photos, id: \.self) { raw in
                                Group {
                                    if let url = store.resolvedPhotoURL(for: raw) {
                                        CachedRemoteImage(url: url, maxPixelSize: 960) { img in
                                            img.resizable().scaledToFill()
                                        } placeholder: {
                                            theme.surface2
                                        }
                                    } else {
                                        theme.surface2
                                    }
                                }
                                .frame(height: 248)
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .padding(.horizontal, 2)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: current.photos.count > 1 ? .automatic : .never))
                        .frame(height: 256)
                    }

                    HStack {
                        Label(current.category.label, systemImage: current.category.systemImage)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(current.category.tintColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(current.category.tintColor.opacity(0.14), in: Capsule())

                        Spacer()

                        HStack(spacing: 2.5) {
                            ForEach(0..<max(1, min(5, current.rating)), id: \.self) { _ in
                                Image(systemName: "heart.fill")
                                    .font(.caption2)
                                    .foregroundStyle(ThemeEngine.shared.accent)
                            }
                        }
                    }

                    Text(current.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(theme.ink)

                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.caption)
                            .foregroundStyle(theme.accent)
                        Text("\(JakartaDate.formatDisplay(current.date))\(current.time.map { " · \($0) WIB" } ?? "") · Oleh \(current.addedBy)")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryInk)
                    }

                    if !current.tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(current.tags, id: \.self) { tag in
                                    Text("#\(tag)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(theme.secondaryInk)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(theme.surface2, in: Capsule())
                                }
                            }
                        }
                    }

                    if !current.description.isEmpty {
                        Text(current.description)
                            .font(.body)
                            .foregroundStyle(theme.ink)
                    }

                    HStack(spacing: 10) {
                        Button {
                            Haptics.tap()
                            showEditSheet = true
                        } label: {
                            Label(AppStrings.t("Edit", en: "Edit"), systemImage: "pencil")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .liquidPrimaryButton()

                        Button {
                            Haptics.tap()
                            Task { await store.promoteMemoryPinToLandmark(current) }
                        } label: {
                            Label(AppStrings.t("Landmark 3D", en: "3D Landmark"), systemImage: "building.2.crop.circle")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .liquidSecondaryButton()
                    }
                    .padding(.top, 4)

                    Button {
                        let lat = current.lat, lng = current.lng
                        if let appURL = URL(string: "comgooglemaps://?q=\(lat),\(lng)"),
                           UIApplication.shared.canOpenURL(appURL) {
                            UIApplication.shared.open(appURL)
                        } else {
                            let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)))
                            item.name = current.title
                            item.openInMaps()
                        }
                    } label: {
                        Label(AppStrings.t("Buka di Google / Apple Maps", en: "Open in Maps"), systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .liquidSecondaryButton()

                    Button(role: .destructive) {
                        Task {
                            await store.deleteMemoryPin(current)
                            dismiss()
                        }
                    } label: {
                        Label(AppStrings.t("Hapus Pin Kenangan Ini", en: "Delete This Memory Pin"), systemImage: "trash")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                }
                .padding(20)
            }
            .background { AmbientLiquidBackdrop() }
            .navigationTitle(AppStrings.t("Detail Kenangan", en: "Memory Details"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppStrings.t("Edit", en: "Edit")) {
                        Haptics.tap()
                        showEditSheet = true
                    }
                    .foregroundStyle(theme.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            AddMemoryPinSheetView(existingPin: current)
                .environment(store)
                .applyAppTheme()
        }
        .presentationDetents([.medium, .large])
        .applyAppTheme()
    }
}
