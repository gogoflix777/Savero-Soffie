import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Unified Moving GIPHY + Synced Custom Stickers Picker (.wastickers / .webp / .gif + Vision 1-Tap Photo Cutout)

private enum StickerSheetTab: Int, CaseIterable {
    case giphy = 0
    case custom = 1

    var label: String {
        switch self {
        case .giphy: return "GIPHY"
        case .custom: return AppStrings.t("Stiker Kita", en: "Our Stickers")
        }
    }
}

struct GiphyPickerSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let onSelectGiphy: (GiphyStickerItem) -> Void
    let onSelectCustom: (CustomStickerRecord) -> Void

    @State private var activeTab: StickerSheetTab = .giphy
    @State private var query = ""
    @State private var giphyItems: [GiphyStickerItem] = []
    @State private var isLoadingGiphy = false
    @State private var giphyError: String?

    @State private var isImporting = false
    @State private var importStatus: String?
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?

    private var theme: ThemeEngine { ThemeEngine.shared }

    private static let stickerUTTypes: [UTType] = {
        var types: [UTType] = [.gif, .webP, .png, .jpeg, .zip]
        if let wastickers = UTType(filenameExtension: "wastickers") {
            types.append(wastickers)
        }
        return types
    }()

    var body: some View {
        let _ = theme.palette

        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $activeTab) {
                    ForEach(StickerSheetTab.allCases, id: \.self) { tab in
                        Text(tab.label).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if activeTab == .giphy {
                    giphyTabBody
                } else {
                    customStickersTabBody
                }
            }
            .padding(.top, 8)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Stiker & GIF", en: "Stickers & GIFs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .foregroundStyle(theme.accent)
                }
            }
            .task {
                async let g: Void = loadGiphy()
                async let c: Void = store.chat.loadCustomStickersIfNeeded(force: true)
                _ = await (g, c)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: Self.stickerUTTypes,
                allowsMultipleSelection: true
            ) { result in
                if case let .success(urls) = result, !urls.isEmpty {
                    Task { await handleImportedFiles(urls) }
                }
            }
            .photosPicker(
                isPresented: $showPhotoPicker,
                selection: $selectedPhotoItem,
                matching: .images
            )
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                selectedPhotoItem = nil
                Task { await handlePhotoCutout(item) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Tab 1: Moving GIPHY Stickers

    private var giphyTabBody: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(theme.mutedInk)
                TextField(AppStrings.t("Cari GIF & stiker bergerak", en: "Search animated stickers"), text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(theme.ink)
                    .onSubmit { Task { await loadGiphy() } }
                if !query.isEmpty {
                    Button {
                        query = ""
                        Task { await loadGiphy() }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.mutedInk)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)

            if isLoadingGiphy {
                Spacer()
                ProgressView().tint(theme.accent)
                Spacer()
            } else if let giphyError {
                Spacer()
                Text(giphyError)
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .padding(24)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(giphyItems) { sticker in
                            Button {
                                Haptics.tap()
                                onSelectGiphy(sticker)
                                dismiss()
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(theme.surface)
                                    if let url = URL(string: sticker.previewUrl) {
                                        AnimatedGIFView(url: url, maxPixelSize: 200)
                                            .padding(6)
                                    }
                                }
                                .aspectRatio(1, contentMode: .fit)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.92))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    // MARK: - Tab 2: Synced Custom Couple Stickers (.wastickers / .webp / .gif + Vision Photo Cutout)

    private var customStickersTabBody: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    showPhotoPicker = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(AppStrings.t("Foto Auto-Potong", en: "Photo Cutout"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(theme.accentInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(theme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.95))
                .disabled(isImporting)

                Button {
                    Haptics.tap()
                    showFileImporter = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(AppStrings.t("Import .wastickers", en: "Import Pack"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.7))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.95))
                .disabled(isImporting)
            }
            .padding(.horizontal, 16)

            if isImporting || importStatus != nil {
                HStack(spacing: 8) {
                    if isImporting {
                        ProgressView().scaleEffect(0.75).tint(theme.accent)
                    }
                    Text(importStatus ?? AppStrings.t("Memproses & menyinkronkan stiker...", en: "Processing & syncing stickers..."))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                }
                .padding(.horizontal, 16)
            }

            if store.chat.customStickers.isEmpty && !isImporting {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 34))
                        .foregroundStyle(theme.mutedInk)
                    Text(AppStrings.t("Belum ada stiker berdua", en: "No shared stickers yet"))
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Text(AppStrings.t(
                        "Buat stiker 1-tap dari foto (hapus background otomatis), atau impor file .wastickers / .webp / .gif dari Sticker Maker. Semua otomatis sinkron ke Savero & Soffie.",
                        en: "Create 1-tap cutout stickers from photos, or import .wastickers / .webp / .gif files. Automatically synced to both phones."
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(store.chat.customStickers) { sticker in
                            Button {
                                Haptics.tap()
                                onSelectCustom(sticker)
                                dismiss()
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(theme.surface)
                                    if let url = URL(string: sticker.publicUrl) {
                                        AnimatedGIFView(url: url, maxPixelSize: 180)
                                            .padding(6)
                                    }
                                    if sticker.isAnimated {
                                        Text("GIF")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.black.opacity(0.55), in: Capsule())
                                            .padding(4)
                                    }
                                }
                                .aspectRatio(1, contentMode: .fit)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.92))
                            .contextMenu {
                                Button(role: .destructive) {
                                    Task { await store.chat.deleteCustomSticker(sticker) }
                                } label: {
                                    Label(AppStrings.t("Hapus Stiker", en: "Delete Sticker"), systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    // MARK: - Actions

    private func loadGiphy() async {
        isLoadingGiphy = true
        giphyError = nil
        defer { isLoadingGiphy = false }
        do {
            giphyItems = try await GiphyService.shared.fetchStickers(query: query)
            if giphyItems.isEmpty {
                giphyError = AppStrings.t("Stiker tidak ditemukan. Coba kata kunci lain.", en: "No stickers found. Try another keyword.")
            }
        } catch {
            giphyError = AppStrings.t("Gagal memuat GIPHY: \(error.localizedDescription)", en: "Failed to load GIPHY: \(error.localizedDescription)")
        }
    }

    private func handlePhotoCutout(_ item: PhotosPickerItem) async {
        isImporting = true
        importStatus = AppStrings.t("Memotong background foto otomatis...", en: "Lifting subject from photo...")
        defer { isImporting = false }

        guard let raw = try? await item.loadTransferable(type: Data.self),
              let uiImage = UIImage(data: raw),
              let prepared = await StickerImportEngine.makeCutoutSticker(from: uiImage) else {
            importStatus = AppStrings.t("Gagal memproses foto menjadi stiker.", en: "Could not process photo.")
            Haptics.error()
            return
        }

        importStatus = AppStrings.t("Mengunggah & menyinkronkan...", en: "Uploading & syncing...")
        let ok = await store.chat.uploadAndAddCustomSticker(prepared)
        if ok {
            Haptics.success()
            importStatus = AppStrings.t("Stiker baru tersinkron untuk berdua!", en: "New sticker synced for both!")
        } else {
            Haptics.error()
            importStatus = AppStrings.t("Gagal mengunggah stiker.", en: "Sticker upload failed.")
        }
    }

    private func handleImportedFiles(_ urls: [URL]) async {
        isImporting = true
        importStatus = AppStrings.t("Membaca paket stiker...", en: "Extracting sticker pack...")
        defer { isImporting = false }

        var uploadedCount = 0
        for url in urls {
            if let extracted = try? await StickerImportEngine.extractStickers(from: url) {
                for asset in extracted {
                    importStatus = AppStrings.t("Menyinkronkan stiker (\(uploadedCount + 1))...", en: "Syncing sticker (\(uploadedCount + 1))...")
                    if await store.chat.uploadAndAddCustomSticker(asset) {
                        uploadedCount += 1
                    }
                }
            }
        }

        if uploadedCount > 0 {
            Haptics.success()
            importStatus = AppStrings.t("\(uploadedCount) stiker berhasil diimpor & tersinkron!", en: "\(uploadedCount) stickers imported & synced!")
        } else {
            Haptics.error()
            importStatus = AppStrings.t("Tidak ditemukan gambar .webp / .gif / .png valid (< 2 MB).", en: "No valid .webp / .gif / .png stickers found.")
        }
    }
}
