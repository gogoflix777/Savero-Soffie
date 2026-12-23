import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Shared Schedule Models for Import & Manual Correction Editor

enum ScheduleImportKind: String, CaseIterable, Identifiable {
    case shift = "Shift Dinas / Stase"
    case kuliah = "Jadwal Kuliah"
    case berdua = "Agenda Berdua"
    case lainnya = "Jadwal Lainnya"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .shift: return "stethoscope"
        case .kuliah: return "book.closed.fill"
        case .berdua: return "heart.fill"
        case .lainnya: return "calendar"
        }
    }

    @MainActor
    var tint: Color {
        switch self {
        case .shift: return SemanticPalette.info
        case .kuliah: return SemanticPalette.shiftMalam
        case .berdua: return ThemeEngine.shared.accent
        case .lainnya: return SemanticPalette.warning
        }
    }

    var shortLabel: String {
        switch self {
        case .shift: return AppStrings.t("Shift / Stase", en: "Shift / Roster")
        case .kuliah: return AppStrings.t("Kuliah", en: "Classes")
        case .berdua: return AppStrings.t("Agenda Berdua", en: "Couple Plan")
        case .lainnya: return AppStrings.t("Lainnya", en: "Other")
        }
    }
}

enum ScheduleOwnerScope: String, CaseIterable, Identifiable {
    case soffie = "Soffie"
    case savero = "Savero"
    case berdua = "Berdua"

    var id: String { rawValue }
}

struct EditableScheduleShiftRow: Identifiable, Equatable, Sendable {
    let id: UUID
    var shiftDate: String // YYYY-MM-DD
    var shiftCode: String // pagi | siang | malam | lepas_jaga | libur
    var startTime: String
    var endTime: String

    init(id: UUID = UUID(), shiftDate: String, shiftCode: String, startTime: String, endTime: String) {
        self.id = id
        self.shiftDate = shiftDate
        self.shiftCode = shiftCode
        self.startTime = startTime
        self.endTime = endTime
    }

    static func defaultTimes(for code: String) -> (String, String) {
        switch code {
        case "pagi": return ("07:00", "14:00")
        case "siang": return ("14:00", "21:00")
        case "malam": return ("21:00", "07:00")
        default: return ("", "")
        }
    }
}

struct EditableGenericScheduleRow: Identifiable, Equatable, Sendable {
    let id: UUID
    var dateLabel: String
    var detail: String

    init(id: UUID = UUID(), dateLabel: String, detail: String) {
        self.id = id
        self.dateLabel = dateLabel
        self.detail = detail
    }
}

// MARK: - Lightweight Native Camera Picker for Snapping Printed Schedules Directly

private struct ScheduleCameraPicker: UIViewControllerRepresentable {
    let onCaptured: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ScheduleCameraPicker
        init(parent: ScheduleCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onCaptured(img)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Polished iOS 26 "+ Jadwal" Composer Sheet (Camera / Photo / File / Text -> Neat Card + Echo Photo + Reminders)

struct ScheduleImportSheetView: View {
    @Environment(\.dismiss) private var dismiss

    let partnerDisplayName: String
    let activeProfile: CoupleProfile
    let onSubmit: (MimoAttachmentPayload, ScheduleImportKind, ScheduleOwnerScope, Bool, Int, String) -> Void

    @State private var selectedKind: ScheduleImportKind = .shift
    @State private var selectedOwner: ScheduleOwnerScope = .soffie
    @State private var enableReminders: Bool = true
    @State private var reminderLeadMinutes: Int = 60
    @State private var customNote: String = ""

    @State private var sourceMode: Int = 0 // 0 = Foto/File, 1 = Teks
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var showCameraPicker = false
    @State private var showFileImporter = false
    @State private var attachedPayload: MimoAttachmentPayload?
    @State private var previewImage: UIImage?
    @State private var attachedLabel: String?
    @State private var pastedScheduleText: String = ""
    @State private var isReadingAsset = false
    @State private var errorHint: String?

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var canSubmit: Bool {
        if sourceMode == 1 {
            return !pastedScheduleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return attachedPayload != nil && !isReadingAsset
    }

    var body: some View {
        let inkColor = theme.ink
        let secondaryInk = theme.secondaryInk
        let surfaceColor = theme.surface
        let sepColor = theme.separator.opacity(0.6)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Compact Mimo Hero Strip
                    HStack(spacing: 12) {
                        MimoBlobView(mode: .happy, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AppStrings.t("Rapikan Jadwal dengan Mimo", en: "Organize Schedule with Mimo"))
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(inkColor)
                            Text(AppStrings.t("Foto ikut tampil di chat untuk cek manual · bisa diedit kapan saja", en: "Photo also posts in chat to cross-check · editable anytime"))
                                .font(.system(size: 12))
                                .foregroundStyle(secondaryInk)
                        }
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(surfaceColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(sepColor, lineWidth: 0.6))

                    // 1. Source Picker Card (Camera / Gallery / File / Text)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(AppStrings.t("Sumber Jadwal", en: "Schedule Source"), systemImage: "tray.and.arrow.up.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(secondaryInk)
                            Spacer()
                        }

                        Picker("", selection: $sourceMode) {
                            Text(AppStrings.t("Foto / Dokumen", en: "Photo / File")).tag(0)
                            Text(AppStrings.t("Ketik / Tempel", en: "Type / Paste")).tag(1)
                        }
                        .pickerStyle(.segmented)

                        if sourceMode == 0 {
                            if let label = attachedLabel {
                                HStack(spacing: 12) {
                                    if let img = previewImage {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 62, height: 62)
                                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.8))
                                    } else {
                                        Image(systemName: "doc.text.fill")
                                            .font(.system(size: 24))
                                            .foregroundStyle(theme.accent)
                                            .frame(width: 62, height: 62)
                                            .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(label)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(inkColor)
                                            .lineLimit(1)
                                        HStack(spacing: 5) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 11))
                                                .foregroundStyle(SemanticPalette.success)
                                            Text(AppStrings.t("Siap dibaca Mimo", en: "Ready for Mimo"))
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(SemanticPalette.success)
                                        }
                                    }
                                    Spacer()
                                    Button {
                                        Haptics.tap()
                                        withAnimation(GraviMotion.ui) {
                                            attachedPayload = nil
                                            attachedLabel = nil
                                            previewImage = nil
                                            pickedPhotoItem = nil
                                        }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 21))
                                            .foregroundStyle(theme.mutedInk)
                                    }
                                }
                                .padding(11)
                                .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(SemanticPalette.success.opacity(0.45), lineWidth: 1))
                                .transition(.scale(scale: 0.94).combined(with: .opacity))
                            } else {
                                let tileBg = theme.canvas.opacity(theme.isLight ? 0.65 : 0.45)
                                HStack(spacing: 9) {
                                    Button {
                                        Haptics.tap()
                                        showCameraPicker = true
                                    } label: {
                                        sourceActionTile(icon: "camera.fill", title: AppStrings.t("Kamera", en: "Camera"), tint: Color(red: 0.36, green: 0.44, blue: 0.96), ink: inkColor, bg: tileBg, border: sepColor)
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.95))

                                    PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                                        VStack(spacing: 7) {
                                            Image(systemName: "photo.fill")
                                                .font(.system(size: 18, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .frame(width: 40, height: 40)
                                                .background(Color(red: 0.14, green: 0.54, blue: 1.0), in: Circle())
                                            Text(AppStrings.t("Galeri", en: "Gallery"))
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(inkColor)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(tileBg, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(sepColor, lineWidth: 0.7))
                                    }

                                    Button {
                                        Haptics.tap()
                                        showFileImporter = true
                                    } label: {
                                        sourceActionTile(icon: "doc.fill", title: AppStrings.t("PDF / Excel", en: "PDF / Excel"), tint: Color(red: 0.60, green: 0.36, blue: 0.96), ink: inkColor, bg: tileBg, border: sepColor)
                                    }
                                    .buttonStyle(GelatinousPressStyle(scale: 0.95))
                                }
                            }

                            if isReadingAsset {
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.85)
                                    Text(AppStrings.t("Menyiapkan lampiran...", en: "Preparing file..."))
                                        .font(.caption)
                                        .foregroundStyle(secondaryInk)
                                }
                            }
                        } else {
                            TextEditor(text: $pastedScheduleText)
                                .font(.system(size: 14.5))
                                .frame(minHeight: 110)
                                .padding(10)
                                .scrollContentBackground(.hidden)
                                .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(sepColor, lineWidth: 0.7))
                                .overlay(alignment: .topLeading) {
                                    if pastedScheduleText.isEmpty {
                                        Text(AppStrings.t("Contoh: 20 Des Pagi, 21 Des Siang, 22 Des Malam, 23 Des Libur...", en: "Example: Dec 20 Morning, Dec 21 Afternoon, Dec 22 Night..."))
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(theme.mutedInk)
                                            .padding(.horizontal, 15)
                                            .padding(.vertical, 18)
                                            .allowsHitTesting(false)
                                    }
                                }
                        }

                        if let errorHint {
                            Text(errorHint)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(14)
                    .background(surfaceColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(sepColor, lineWidth: 0.6))

                    // 2. Schedule Kind ("Ini jadwal apa?")
                    VStack(alignment: .leading, spacing: 10) {
                        Text(AppStrings.t("Ini jadwal apa?", en: "What kind of schedule?"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(secondaryInk)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                            ForEach(ScheduleImportKind.allCases) { kind in
                                let active = selectedKind == kind
                                Button {
                                    Haptics.selection()
                                    withAnimation(GraviMotion.btn) {
                                        selectedKind = kind
                                        if kind == .shift { selectedOwner = .soffie }
                                        else if kind == .berdua { selectedOwner = .berdua }
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: kind.icon)
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(active ? .white : kind.tint)
                                            .frame(width: 28, height: 28)
                                            .background(active ? .white.opacity(0.22) : kind.tint.opacity(0.15), in: Circle())
                                        Text(kind.shortLabel)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(active ? theme.accentInk : inkColor)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 9)
                                    .background(active ? theme.accent : surfaceColor, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(active ? Color.clear : sepColor, lineWidth: 0.7))
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.96))
                            }
                        }
                    }

                    // 3. Owner Scope ("Untuk siapa?") with Chibi Micro-Avatars!
                    VStack(alignment: .leading, spacing: 10) {
                        Text(AppStrings.t("Untuk siapa?", en: "Who is this for?"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(secondaryInk)

                        HStack(spacing: 8) {
                            ForEach(ScheduleOwnerScope.allCases) { owner in
                                let active = selectedOwner == owner
                                let label: String = {
                                    if owner == .soffie && activeProfile == .savero { return partnerDisplayName }
                                    if owner == .savero && activeProfile == .soffie { return partnerDisplayName }
                                    return owner.rawValue
                                }()
                                Button {
                                    Haptics.selection()
                                    withAnimation(GraviMotion.btn) { selectedOwner = owner }
                                } label: {
                                    HStack(spacing: 6) {
                                        if owner == .soffie {
                                            BundledImage("soffie-head-bahagia").scaledToFill().frame(width: 22, height: 22).clipShape(Circle())
                                        } else if owner == .savero {
                                            BundledImage("savero-head-bahagia").scaledToFill().frame(width: 22, height: 22).clipShape(Circle())
                                        } else {
                                            Image(systemName: "heart.fill")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(active ? ThemeEngine.shared.accentInk : ThemeEngine.shared.accent)
                                        }
                                        Text(label)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(active ? theme.accentInk : inkColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(active ? theme.accent : surfaceColor, in: Capsule())
                                    .overlay(Capsule().strokeBorder(active ? Color.clear : sepColor, lineWidth: 0.7))
                                }
                                .buttonStyle(GelatinousPressStyle(scale: 0.95))
                            }
                        }
                    }

                    // 4. Automatic Reminders Toggle + Lead Time + Optional Note
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: $enableReminders) {
                            HStack(spacing: 10) {
                                Image(systemName: "bell.badge.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(SemanticPalette.success, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(AppStrings.t("Pengingat Otomatis", en: "Automatic Reminders"))
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(inkColor)
                                    Text(AppStrings.t("Ingatkan di iPhone sebelum jam mulai", en: "Alert on iPhone before start time"))
                                        .font(.caption)
                                        .foregroundStyle(secondaryInk)
                                }
                            }
                        }
                        .tint(theme.accent)

                        if enableReminders {
                            Picker(AppStrings.t("Waktu Ingatkan", en: "Lead Time"), selection: $reminderLeadMinutes) {
                                Text(AppStrings.t("30 menit", en: "30 min")).tag(30)
                                Text(AppStrings.t("1 jam", en: "1 hour")).tag(60)
                                Text(AppStrings.t("2 jam", en: "2 hours")).tag(120)
                            }
                            .pickerStyle(.segmented)
                            .transition(.opacity)
                        }

                        Rectangle().fill(sepColor).frame(height: 0.5)

                        TextField(
                            AppStrings.t("Catatan opsional (mis. Stase Maternitas · CI Ningsih)", en: "Optional note (e.g., Maternity Rotation)"),
                            text: $customNote
                        )
                        .font(.system(size: 14))
                    }
                    .padding(14)
                    .background(surfaceColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(sepColor, lineWidth: 0.6))
                    .animation(GraviMotion.ui, value: enableReminders)

                    // Primary Submit CTA
                    Button {
                        submitSchedule()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 15, weight: .semibold))
                            Text(AppStrings.t("Rapikan & Kirim ke Chat", en: "Organize & Send to Chat"))
                                .font(.system(size: 15.5, weight: .bold))
                        }
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(canSubmit ? theme.accent : theme.mutedInk.opacity(0.32), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        .shadow(color: canSubmit ? theme.accent.opacity(0.30) : .clear, radius: 12, y: 4)
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))
                    .disabled(!canSubmit)
                }
                .padding(16)
            }
            .navigationTitle(AppStrings.t("Tambah Jadwal", en: "Add Schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.t("Batal", en: "Cancel")) { dismiss() }
                }
            }
            .onChange(of: pickedPhotoItem) { _, item in
                guard let item else { return }
                Task { await loadPickedPhoto(item) }
            }
            .fullScreenCover(isPresented: $showCameraPicker) {
                ScheduleCameraPicker { img in
                    attachUIImage(img, label: AppStrings.t("Foto Kamera Jadwal", en: "Camera Schedule Photo"))
                }
                .ignoresSafeArea()
                .applyAppTheme()
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.pdf, .plainText, .commaSeparatedText, .spreadsheet, .text, .data, .content],
                allowsMultipleSelection: false
            ) { result in
                if case let .success(urls) = result, let first = urls.first {
                    loadPickedFile(first)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func sourceActionTile(icon: String, title: String, tint: Color, ink: Color, bg: Color, border: Color) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(tint, in: Circle())
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
        .background(bg, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(border, lineWidth: 0.7))
    }

    private func attachUIImage(_ img: UIImage, label: String) {
        let maxSide: CGFloat = 1400
        let longest = max(img.size.width, img.size.height)
        let jpegData: Data
        if longest > maxSide, longest > 0 {
            let ratio = maxSide / longest
            let sz = CGSize(width: round(img.size.width * ratio), height: round(img.size.height * ratio))
            let renderer = UIGraphicsImageRenderer(size: sz)
            let scaled = renderer.image { _ in img.draw(in: CGRect(origin: .zero, size: sz)) }
            jpegData = scaled.jpegData(compressionQuality: 0.80) ?? (img.jpegData(compressionQuality: 0.80) ?? Data())
        } else {
            jpegData = img.jpegData(compressionQuality: 0.80) ?? Data()
        }
        withAnimation(GraviMotion.ui) {
            previewImage = img
            attachedLabel = label
            attachedPayload = MimoAttachmentPayload(
                kind: "image",
                mimeType: "image/jpeg",
                fileName: "jadwal-chat.jpg",
                base64Data: jpegData.base64EncodedString(),
                storagePath: nil,
                textContent: nil
            )
        }
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem) async {
        isReadingAsset = true
        errorHint = nil
        defer { isReadingAsset = false }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let img = UIImage(data: data) else {
            errorHint = AppStrings.t("Foto tidak terbaca.", en: "Could not read photo.")
            return
        }
        attachUIImage(img, label: AppStrings.t("Foto Jadwal", en: "Schedule Photo"))
    }

    private func loadPickedFile(_ fileURL: URL) {
        errorHint = nil
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: fileURL), data.count <= 12 * 1024 * 1024 else {
            errorHint = AppStrings.t("File gagal dibaca atau > 12 MB.", en: "File unreadable or > 12 MB.")
            return
        }
        let name = fileURL.lastPathComponent
        let ext = fileURL.pathExtension.lowercased()
        let kind: String = {
            if ext == "pdf" { return "pdf" }
            if ["xlsx", "xls", "csv", "tsv", "ods"].contains(ext) { return "excel" }
            if ext == "docx" { return "docx" }
            if ["jpg", "jpeg", "png", "webp"].contains(ext) { return "image" }
            return "text"
        }()
        let mime: String = {
            switch ext {
            case "pdf": return "application/pdf"
            case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            case "xls": return "application/vnd.ms-excel"
            case "csv": return "text/csv"
            case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            case "jpg", "jpeg": return "image/jpeg"
            case "png": return "image/png"
            default: return "text/plain"
            }
        }()

        withAnimation(GraviMotion.ui) {
            previewImage = (kind == "image") ? UIImage(data: data) : nil
            attachedLabel = name
            attachedPayload = MimoAttachmentPayload(
                kind: kind,
                mimeType: mime,
                fileName: name,
                base64Data: kind == "text" ? nil : data.base64EncodedString(),
                storagePath: nil,
                textContent: kind == "text" ? String(data: data, encoding: .utf8) : nil
            )
        }
    }

    private func submitSchedule() {
        let payload: MimoAttachmentPayload
        if sourceMode == 1 {
            let cleanText = pastedScheduleText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanText.isEmpty else { return }
            payload = MimoAttachmentPayload(
                kind: "text",
                mimeType: "text/plain",
                fileName: "jadwal.txt",
                base64Data: nil,
                storagePath: nil,
                textContent: cleanText
            )
        } else {
            guard let attachedPayload else { return }
            payload = attachedPayload
        }

        Haptics.medium()
        dismiss()
        onSubmit(payload, selectedKind, selectedOwner, enableReminders, reminderLeadMinutes, customNote.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

// MARK: - Interactive Manual Schedule Editor Sheet (Fix AI OCR Mistakes in 2 Seconds -> Syncs Web, Agenda & Chat Card!)

struct ScheduleEditorSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let message: ChatMessageRecord

    @State private var titleDraft: String = ""
    @State private var noteDraft: String = ""
    @State private var isShiftRoster: Bool = true
    @State private var shiftRows: [EditableScheduleShiftRow] = []
    @State private var deletedShiftDates: [String] = []
    @State private var genericRows: [EditableGenericScheduleRow] = []
    @State private var isSaving = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    private static let shiftOptions: [(code: String, label: String, color: Color)] = [
        ("pagi", "Pagi", SemanticPalette.shiftPagi),
        ("siang", "Siang", SemanticPalette.shiftSiang),
        ("malam", "Malam", SemanticPalette.shiftMalam),
        ("lepas_jaga", "Lepas", SemanticPalette.shiftLepasJaga),
        ("libur", "Libur", SemanticPalette.shiftLibur)
    ]

    var body: some View {
        let ink = theme.ink
        let secondary = theme.secondaryInk
        let surface = theme.surface
        let sep = theme.separator.opacity(0.6)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Header Title & Note Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text(AppStrings.t("Judul & Catatan", en: "Title & Notes"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(secondary)

                        TextField(AppStrings.t("Judul Jadwal", en: "Schedule Title"), text: $titleDraft)
                            .font(.system(size: 15.5, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        TextField(AppStrings.t("Catatan (mis. CI: Ningsih · Penugasan)", en: "Notes (optional)"), text: $noteDraft)
                            .font(.system(size: 14))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(14)
                    .background(surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(sep, lineWidth: 0.6))

                    // Editable Day Rows
                    if isShiftRoster {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(AppStrings.t("Daftar Shift Soffie", en: "Soffie's Shift List"))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(secondary)
                                Spacer()
                                Button {
                                    addNextShiftDay()
                                } label: {
                                    Label(AppStrings.t("Tambah Hari", en: "Add Day"), systemImage: "plus.circle.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.accent)
                                }
                            }

                            ForEach($shiftRows) { $row in
                                shiftRowEditorCard(row: $row, ink: ink, secondary: secondary, surface: surface, sep: sep)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(AppStrings.t("Daftar Jadwal", en: "Schedule Items"))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(secondary)
                                Spacer()
                                Button {
                                    Haptics.tap()
                                    withAnimation(GraviMotion.ui) {
                                        genericRows.append(EditableGenericScheduleRow(dateLabel: "", detail: ""))
                                    }
                                } label: {
                                    Label(AppStrings.t("Tambah Baris", en: "Add Row"), systemImage: "plus.circle.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.accent)
                                }
                            }

                            ForEach($genericRows) { $row in
                                HStack(spacing: 8) {
                                    TextField("Hari / Tgl", text: $row.dateLabel)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .frame(width: 86)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 9)
                                        .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                                    TextField("Kegiatan · Jam", text: $row.detail)
                                        .font(.system(size: 13.5))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 9)
                                        .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                                    Button {
                                        Haptics.tap()
                                        withAnimation(GraviMotion.ui) {
                                            genericRows.removeAll { $0.id == row.id }
                                        }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 14))
                                            .foregroundStyle(.red.opacity(0.8))
                                            .frame(width: 32, height: 32)
                                    }
                                }
                                .padding(10)
                                .background(surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(sep, lineWidth: 0.6))
                            }
                        }
                    }

                    // Save CTA
                    Button {
                        Task { await commitEdits() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView().tint(theme.accentInk).scaleEffect(0.85)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            Text(isSaving
                                 ? AppStrings.t("Menyimpan...", en: "Saving...")
                                 : AppStrings.t("Simpan Perubahan Jadwal", en: "Save Schedule Changes"))
                                .font(.system(size: 15.5, weight: .bold))
                        }
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))
                    .disabled(isSaving)
                }
                .padding(16)
            }
            .navigationTitle(AppStrings.t("Edit Jadwal", en: "Edit Schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.t("Batal", en: "Cancel")) { dismiss() }
                }
            }
            .onAppear { hydrateEditorState() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func shiftRowEditorCard(
        row: Binding<EditableScheduleShiftRow>,
        ink: Color,
        secondary: Color,
        surface: Color,
        sep: Color
    ) -> some View {
        let currentCode = row.wrappedValue.shiftCode
        let showHours = currentCode == "pagi" || currentCode == "siang" || currentCode == "malam" || currentCode == "lainnya"
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Self.prettyFullDate(row.wrappedValue.shiftDate))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ink)
                Spacer()
                if shiftRows.count > 1 {
                    Button {
                        Haptics.tap()
                        let dateToRemove = row.wrappedValue.shiftDate
                        withAnimation(GraviMotion.ui) {
                            deletedShiftDates.append(dateToRemove)
                            shiftRows.removeAll { $0.id == row.wrappedValue.id }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.red.opacity(0.8))
                    }
                }
            }

            // 1-Tap Shift Code Pills (Instant correction!)
            HStack(spacing: 6) {
                ForEach(Self.shiftOptions, id: \.code) { opt in
                    let active = currentCode == opt.code
                    Button {
                        Haptics.selection()
                        withAnimation(GraviMotion.btn) {
                            row.wrappedValue.shiftCode = opt.code
                            let times = EditableScheduleShiftRow.defaultTimes(for: opt.code)
                            row.wrappedValue.startTime = times.0
                            row.wrappedValue.endTime = times.1
                        }
                    } label: {
                        Text(opt.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(active ? .white : ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7.5)
                            .background(active ? opt.color : theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: Capsule())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                }
            }

            if showHours {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 12))
                        .foregroundStyle(secondary)
                    TextField("07:00", text: row.startTime)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .multilineTextAlignment(.center)
                        .frame(width: 68)
                        .padding(.vertical, 6)
                        .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Text("–")
                        .foregroundStyle(secondary)
                    TextField("14:00", text: row.endTime)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .multilineTextAlignment(.center)
                        .frame(width: 68)
                        .padding(.vertical, 6)
                        .background(theme.canvas.opacity(theme.isLight ? 0.65 : 0.45), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Spacer()
                }
            }
        }
        .padding(12)
        .background(surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(sep, lineWidth: 0.6))
    }

    private func hydrateEditorState() {
        guard let card = message.cardJson else { return }
        titleDraft = card.title

        let rawLines = card.subtitle.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var bodyLines: [String] = []
        for line in rawLines {
            if line.hasPrefix("NOTE|") {
                noteDraft = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else {
                bodyLines.append(line)
            }
        }

        let isSoffieCard = card.kind == "shift" || card.kickerLeft.lowercased().contains("soffie")
        if isSoffieCard {
            isShiftRoster = true
            // Try matching exact range encoded in actionTarget ("agenda|YYYY-MM-DD|YYYY-MM-DD")
            let targetParts = (card.actionTarget ?? "").components(separatedBy: "|")
            var matchedShifts: [WorkShiftRecord] = []
            if targetParts.count == 3 {
                let startYMD = targetParts[1]
                let endYMD = targetParts[2]
                matchedShifts = store.workShifts.filter { $0.shiftDate >= startYMD && $0.shiftDate <= endYMD }
            }
            if matchedShifts.isEmpty {
                // Fallback: load all current Soffie shifts in store
                matchedShifts = store.workShifts.filter { $0.profile.lowercased() == "soffie" }
            }
            if !matchedShifts.isEmpty {
                if noteDraft.isEmpty, let firstNote = matchedShifts.first(where: { !($0.notes ?? "").isEmpty })?.notes {
                    noteDraft = firstNote
                }
                shiftRows = matchedShifts.map { s in
                    EditableScheduleShiftRow(
                        shiftDate: s.shiftDate,
                        shiftCode: s.shiftCode,
                        startTime: s.startTime ?? "",
                        endTime: s.endTime ?? ""
                    )
                }
                return
            }
        }

        // Generic schedule rows fallback (Savero kuliah / Berdua agenda / older card without range)
        isShiftRoster = false
        genericRows = bodyLines.map { line in
            let parts = line.components(separatedBy: "|")
            if parts.count >= 2 {
                return EditableGenericScheduleRow(
                    dateLabel: parts[0].trimmingCharacters(in: .whitespaces),
                    detail: parts.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespaces)
                )
            }
            return EditableGenericScheduleRow(dateLabel: "", detail: line)
        }
    }

    private func addNextShiftDay() {
        Haptics.tap()
        let lastYMD = shiftRows.last?.shiftDate ?? store.todayJakarta
        let nextYMD = JakartaDate.offsetDays(1, from: lastYMD)
        withAnimation(GraviMotion.ui) {
            shiftRows.append(EditableScheduleShiftRow(shiftDate: nextYMD, shiftCode: "pagi", startTime: "07:00", endTime: "14:00"))
        }
    }

    private func commitEdits() async {
        isSaving = true
        defer { isSaving = false }
        if isShiftRoster {
            await store.saveEditedShiftSchedule(
                sourceMessage: message,
                title: titleDraft,
                note: noteDraft,
                entries: shiftRows,
                deletedDates: deletedShiftDates
            )
        } else {
            await store.saveEditedGenericSchedule(
                sourceMessage: message,
                title: titleDraft,
                note: noteDraft,
                rows: genericRows
            )
        }
        dismiss()
    }

    private static func prettyFullDate(_ ymd: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        guard let date = df.date(from: ymd) else { return ymd }
        let out = DateFormatter()
        out.locale = Locale(identifier: AppStrings.isIndonesian ? "id_ID" : "en_US")
        out.timeZone = TimeZone(identifier: "Asia/Jakarta")
        out.dateFormat = "EEE, d MMM yyyy"
        return out.string(from: date)
    }
}
