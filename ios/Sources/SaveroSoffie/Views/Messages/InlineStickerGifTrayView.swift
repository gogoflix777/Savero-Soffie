import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - WhatsApp-Style Inline Keyboard-Height Sticker & GIF Tray (Zero Chat Resize, Long-Press Favorites/Sticker/Edit/Pin/Delete!)

private enum InlineTrayTab: Int, CaseIterable {
    case stickers = 0
    case favorites = 1
    case giphy = 2

    var icon: String {
        switch self {
        case .stickers: return "face.smiling"
        case .favorites: return "star.fill"
        case .giphy: return "play.square.stack.fill"
        }
    }

    var label: String {
        switch self {
        case .stickers: return AppStrings.t("Stiker", en: "Stickers")
        case .favorites: return AppStrings.t("Favorit", en: "Favorites")
        case .giphy: return "GIF"
        }
    }
}

struct InlineStickerGifTrayView: View {
    @Environment(AppStore.self) private var store

    let onSendGiphyGif: (GiphyStickerItem) -> Void
    let onSendGiphyAsSticker: (GiphyStickerItem) -> Void
    let onSendCustomSticker: (CustomStickerRecord) -> Void
    let onEditCustomSticker: (CustomStickerRecord) -> Void
    let onSwitchToKeyboard: () -> Void
    var onSearchFocusChanged: ((Bool) -> Void)? = nil

    @State private var activeTab: InlineTrayTab = .stickers
    @State private var giphyQuery = ""
    @State private var giphyItems: [GiphyStickerItem] = []
    @State private var isLoadingGiphy = false
    @State private var giphyError: String?
    @FocusState private var isGiphySearchFieldFocused: Bool

    @State private var isImporting = false
    @State private var importNote: String?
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

    private var visibleCustomStickers: [CustomStickerRecord] {
        if activeTab == .favorites {
            return store.chat.customStickers.filter(\.effectiveIsFavorite)
        }
        return store.chat.customStickers
    }

    var body: some View {
        let _ = theme.palette

        VStack(spacing: 0) {
            // Compact Top Switcher Bar: [Stiker | Favorit | GIF] + Keyboard button
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(InlineTrayTab.allCases, id: \.self) { tab in
                        let selected = (activeTab == tab)
                        Button {
                            Haptics.selection()
                            if tab != .giphy && isGiphySearchFieldFocused {
                                isGiphySearchFieldFocused = false
                            }
                            withAnimation(.easeOut(duration: 0.16)) {
                                activeTab = tab
                            }
                            if tab == .giphy && giphyItems.isEmpty {
                                Task { await loadGiphy() }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(tab.label)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(selected ? theme.accentInk : theme.secondaryInk)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(selected ? theme.accent : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(theme.surface.opacity(0.9), in: Capsule())

                Spacer(minLength: 4)

                if activeTab != .giphy {
                    Button {
                        Haptics.tap()
                        showPhotoPicker = true
                    } label: {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 30, height: 30)
                            .background(theme.surface.opacity(0.9), in: Circle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))
                    .accessibilityLabel(AppStrings.t("Buat Stiker dari Foto", en: "Photo Cutout Sticker"))

                    Button {
                        Haptics.tap()
                        showFileImporter = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .frame(width: 30, height: 30)
                            .background(theme.surface.opacity(0.9), in: Circle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))
                    .accessibilityLabel(AppStrings.t("Import .wastickers", en: "Import Sticker Pack"))
                }

                Button {
                    Haptics.tap()
                    if isGiphySearchFieldFocused {
                        isGiphySearchFieldFocused = false
                    }
                    onSwitchToKeyboard()
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 30, height: 30)
                        .background(theme.surface.opacity(0.9), in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.90))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            if isImporting || importNote != nil {
                HStack(spacing: 6) {
                    if isImporting { ProgressView().scaleEffect(0.7).tint(theme.accent) }
                    Text(importNote ?? AppStrings.t("Memproses stiker...", en: "Processing stickers..."))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            }

            // Content Area
            if activeTab == .giphy {
                giphyGridSection
            } else {
                customStickersGridSection
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: isGiphySearchFieldFocused) { _, focused in
            onSearchFocusChanged?(focused)
        }
        .onDisappear {
            if isGiphySearchFieldFocused {
                isGiphySearchFieldFocused = false
            }
            onSearchFocusChanged?(false)
        }
        .task {
            await store.chat.loadCustomStickersIfNeeded(force: true)
            if giphyItems.isEmpty {
                await loadGiphy()
            }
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

    // MARK: - Stiker Kita & Favorit Grid

    private var customStickersGridSection: some View {
        Group {
            if visibleCustomStickers.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: activeTab == .favorites ? "star" : "face.smiling")
                        .font(.system(size: 26))
                        .foregroundStyle(theme.mutedInk)
                    Text(
                        activeTab == .favorites
                            ? AppStrings.t("Tahan GIF atau stiker untuk menyimpan ke favorit", en: "Hold any GIF or sticker to save to favorites")
                            : AppStrings.t("Tambah stiker dari foto atau impor file .wastickers", en: "Create from photo or import .wastickers")
                    )
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(visibleCustomStickers) { sticker in
                            Button {
                                Haptics.tap()
                                onSendCustomSticker(sticker)
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(theme.surface.opacity(0.85))
                                    if let url = URL(string: sticker.publicUrl) {
                                        AnimatedGIFView(url: url, maxPixelSize: 160, isPlaying: true)
                                            .padding(5)
                                    }
                                    if sticker.effectiveIsFavorite {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 9))
                                            .foregroundStyle(SemanticPalette.gold(isLight: theme.isLight))
                                            .padding(4)
                                    }
                                }
                                .aspectRatio(1, contentMode: .fit)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.92))
                            .contextMenu {
                                Button {
                                    Haptics.tap()
                                    onSendCustomSticker(sticker)
                                } label: {
                                    Label(AppStrings.t("Kirim Stiker", en: "Send Sticker"), systemImage: "paperplane.fill")
                                }
                                Button {
                                    Haptics.tap()
                                    onEditCustomSticker(sticker)
                                } label: {
                                    Label(AppStrings.t("Edit Stiker", en: "Edit Sticker"), systemImage: "pencil")
                                }
                                Button {
                                    Haptics.selection()
                                    Task { await store.chat.moveCustomStickerToTop(sticker) }
                                } label: {
                                    Label(AppStrings.t("Pindah ke Atas", en: "Move to top"), systemImage: "arrow.up.to.line")
                                }
                                Button {
                                    Haptics.selection()
                                    Task {
                                        await store.chat.updateCustomSticker(
                                            sticker,
                                            title: sticker.title,
                                            packName: sticker.packName,
                                            emoji: sticker.emoji,
                                            isFavorite: !sticker.effectiveIsFavorite
                                        )
                                    }
                                } label: {
                                    Label(
                                        sticker.effectiveIsFavorite
                                            ? AppStrings.t("Hapus dari Favorit", en: "Unfavorite")
                                            : AppStrings.t("Tambah ke Favorit", en: "Add to Favorites"),
                                        systemImage: sticker.effectiveIsFavorite ? "star.slash" : "star"
                                    )
                                }
                                Button(role: .destructive) {
                                    Task { await store.chat.deleteCustomSticker(sticker) }
                                } label: {
                                    Label(AppStrings.t("Hapus Stiker", en: "Remove"), systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
    }

    // MARK: - GIPHY Inline Grid (Tap = Send GIF, Long-Press = Add to Favorites / Send as Sticker / Send)

    private var giphyGridSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.mutedInk)
                TextField(AppStrings.t("Cari GIPHY...", en: "Search GIPHY..."), text: $giphyQuery)
                    .font(.system(size: 13.5))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(theme.ink)
                    .focused($isGiphySearchFieldFocused)
                    .onSubmit {
                        isGiphySearchFieldFocused = false
                        Task { await loadGiphy() }
                    }
                if !giphyQuery.isEmpty {
                    Button {
                        giphyQuery = ""
                        Task { await loadGiphy() }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.mutedInk)
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 12)

            if isLoadingGiphy {
                Spacer()
                ProgressView().tint(theme.accent)
                Spacer()
            } else if let giphyError {
                Spacer()
                Text(giphyError)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(giphyItems) { item in
                            Button {
                                Haptics.tap()
                                onSendGiphyGif(item)
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(theme.surface)
                                    if let url = URL(string: item.previewUrl) {
                                        AnimatedGIFView(url: url, maxPixelSize: 180, isPlaying: true)
                                            .padding(4)
                                    }
                                }
                                .aspectRatio(1, contentMode: .fit)
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.93))
                            .contextMenu {
                                Button {
                                    Haptics.selection()
                                    Task { await store.chat.addGiphyToFavorites(item) }
                                } label: {
                                    Label(AppStrings.t("Tambah ke Favorit", en: "Add to favorites"), systemImage: "star")
                                }
                                Button {
                                    Haptics.tap()
                                    onSendGiphyAsSticker(item)
                                } label: {
                                    Label(AppStrings.t("Kirim sebagai Stiker", en: "Send as sticker"), systemImage: "face.smiling")
                                }
                                Button {
                                    Haptics.tap()
                                    onSendGiphyGif(item)
                                } label: {
                                    Label(AppStrings.t("Kirim GIF", en: "Send"), systemImage: "paperplane.fill")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
    }

    // MARK: - Load & Import Helpers

    private func loadGiphy() async {
        isLoadingGiphy = true
        giphyError = nil
        defer { isLoadingGiphy = false }
        do {
            giphyItems = try await GiphyService.shared.fetchStickers(query: giphyQuery)
            if giphyItems.isEmpty {
                giphyError = AppStrings.t("GIF tidak ditemukan.", en: "No GIFs found.")
            }
        } catch {
            giphyError = AppStrings.t("Gagal memuat GIPHY.", en: "Failed to load GIPHY.")
        }
    }

    private func handlePhotoCutout(_ item: PhotosPickerItem) async {
        isImporting = true
        importNote = AppStrings.t("Memotong background foto otomatis...", en: "Cutting out subject...")
        defer { isImporting = false }

        guard let raw = try? await item.loadTransferable(type: Data.self),
              let uiImage = UIImage(data: raw),
              let prepared = await StickerImportEngine.makeCutoutSticker(from: uiImage) else {
            importNote = AppStrings.t("Gagal memproses foto.", en: "Photo cutout failed.")
            Haptics.error()
            return
        }
        importNote = AppStrings.t("Menyinkronkan stiker...", en: "Syncing sticker...")
        let ok = await store.chat.uploadAndAddCustomSticker(prepared)
        importNote = ok ? AppStrings.t("Stiker foto siap dipakai berdua ✓", en: "Photo sticker synced ✓") : AppStrings.t("Gagal mengunggah.", en: "Upload failed.")
        if ok { Haptics.success() } else { Haptics.error() }
    }

    private func handleImportedFiles(_ urls: [URL]) async {
        isImporting = true
        importNote = AppStrings.t("Membaca paket stiker...", en: "Reading sticker pack...")
        defer { isImporting = false }

        var count = 0
        for url in urls {
            if let extracted = try? await StickerImportEngine.extractStickers(from: url) {
                for asset in extracted {
                    importNote = AppStrings.t("Menyinkronkan (\(count + 1))...", en: "Syncing (\(count + 1))...")
                    if await store.chat.uploadAndAddCustomSticker(asset) {
                        count += 1
                    }
                }
            }
        }
        importNote = count > 0
            ? AppStrings.t("\(count) stiker tersinkron ✓", en: "\(count) stickers synced ✓")
            : AppStrings.t("Tidak ada file stiker valid (< 2 MB).", en: "No valid sticker files found.")
        if count > 0 { Haptics.success() } else { Haptics.error() }
    }
}

// MARK: - Edit Custom Sticker Sheet (Rename Title / Pack / Emoji / Favorite / Delete)

struct EditCustomStickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let sticker: CustomStickerRecord

    @State private var titleText = ""
    @State private var packText = ""
    @State private var emojiText = ""
    @State private var isFavorite = false
    @State private var isSaving = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        if let url = URL(string: sticker.publicUrl) {
                            AnimatedGIFView(url: url, maxPixelSize: 220, isPlaying: true)
                                .frame(width: 120, height: 120)
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section(AppStrings.t("Detail Stiker", en: "Sticker Details")) {
                    TextField(AppStrings.t("Nama stiker", en: "Sticker title"), text: $titleText)
                    TextField(AppStrings.t("Nama paket", en: "Pack name"), text: $packText)
                    TextField(AppStrings.t("Emoji", en: "Emoji"), text: $emojiText)
                    Toggle(AppStrings.t("Simpan di Favorit", en: "Save to Favorites"), isOn: $isFavorite)
                }

                Section {
                    Button(role: .destructive) {
                        Task {
                            await store.chat.deleteCustomSticker(sticker)
                            dismiss()
                        }
                    } label: {
                        Label(AppStrings.t("Hapus Stiker Permanen", en: "Delete Sticker"), systemImage: "trash")
                    }
                }
            }
            .navigationTitle(AppStrings.t("Edit Stiker", en: "Edit Sticker"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppStrings.cancel) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.t("Simpan", en: "Save")) {
                        Task {
                            isSaving = true
                            await store.chat.updateCustomSticker(
                                sticker,
                                title: titleText.isEmpty ? sticker.title : titleText,
                                packName: packText.isEmpty ? sticker.packName : packText,
                                emoji: emojiText.isEmpty ? sticker.emoji : emojiText,
                                isFavorite: isFavorite
                            )
                            isSaving = false
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }
            }
            .onAppear {
                titleText = sticker.title
                packText = sticker.packName
                emojiText = sticker.emoji
                isFavorite = sticker.effectiveIsFavorite
            }
        }
        .presentationDetents([.medium, .large])
    }
}
