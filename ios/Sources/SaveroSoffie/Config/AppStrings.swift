import Foundation

// MARK: - Automatic Device-Locale Strings (Follows iPhone System Language Automatically)

enum AppStrings {
    static var isIndonesian: Bool {
        let code = Locale.current.language.languageCode?.identifier.lowercased() ?? "id"
        return code == "id" || code == "ms"
    }

    static var localeTag: String {
        isIndonesian ? "id-ID" : "en-US"
    }

    static func t(_ idText: String, en enText: String) -> String {
        isIndonesian ? idText : enText
    }

    // Tabs
    static var tabMessages: String { t("Pesan", en: "Messages") }
    static var tabMap: String { t("Peta", en: "Map") }
    static var tabUs: String { t("Kita", en: "Us") }
    static var tabAgenda: String { t("Agenda", en: "Agenda") }

    // Common Actions
    static var theme: String { t("Tema", en: "Theme") }
    static var done: String { t("Selesai", en: "Done") }
    static var cancel: String { t("Batal", en: "Cancel") }
    static var save: String { t("Simpan", en: "Save") }
    static var reset: String { t("Reset", en: "Reset") }
    static var active: String { t("Aktif", en: "Active") }
    static var off: String { t("Mati", en: "Off") }
    static var readStatus: String { t("Dibaca", en: "Read") }
    static var sentStatus: String { t("Terkirim", en: "Delivered") }

    // Map
    static var findMyLive: String { t("Find My Live", en: "Find My Live") }
    static var memories: String { t("Kenangan", en: "Memories") }
    static var ghostMode: String { t("Mode Hantu", en: "Ghost Mode") }

    // Kita
    static var timeTogether: String { t("Waktu bersama sejak", en: "Time together since") }
    static var days: String { t("Hari", en: "Days") }
    static var hours: String { t("Jam", en: "Hours") }
    static var minutes: String { t("Menit", en: "Min") }
    static var seconds: String { t("Detik", en: "Sec") }
    static var memoryGallery: String { t("Galeri Kenangan & Memori", en: "Memories Gallery") }

    // Agenda
    static var cycleAndShift: String { t("Siklus & Shift", en: "Cycle & Shift") }
    static var wishlist: String { t("Wishlist", en: "Wishlist") }
    static var cinema: String { t("Sinema", en: "Cinema") }

    // Chat & Mimo
    static var chatPlaceholderCouple: String { t("Pesan", en: "Message") }
    static var chatPlaceholderMimo: String { t("Tanya Mimo", en: "Ask Mimo") }
    static var saveAsMemory: String { t("Simpan ke Galeri", en: "Save to Gallery") }
    static var localPhotoTag: String { t("Foto", en: "Photo") }
    static var savedToGalleryTag: String { t("Tersimpan", en: "Saved") }
    static var giphyNotice: String { "" }
}
