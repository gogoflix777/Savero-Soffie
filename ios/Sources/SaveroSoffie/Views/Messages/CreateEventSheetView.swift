import SwiftUI

// MARK: - WhatsApp-Style Create Event Sheet (with Reminder -> Native iOS Local Notification!)

struct CreateEventSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let activeProfile: CoupleProfile
    let onCreate: (ChatEventPayload) -> Void

    @State private var title = ""
    @State private var details = ""
    @State private var startsAt = Date().addingTimeInterval(3600)
    @State private var includeEndTime = false
    @State private var endsAt = Date().addingTimeInterval(7200)
    @State private var location = ""
    @State private var reminderMinutes: Int = 60

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(AppStrings.t("Nama acara", en: "Event name"), text: $title)
                        .font(.system(size: 16, weight: .semibold))
                    TextField(AppStrings.t("Deskripsi (opsional)", en: "Description (optional)"), text: $details, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section {
                    DatePicker(AppStrings.t("Mulai", en: "Starts"), selection: $startsAt, displayedComponents: [.date, .hourAndMinute])
                    Toggle(AppStrings.t("Sertakan waktu selesai", en: "Include end time"), isOn: $includeEndTime)
                    if includeEndTime {
                        DatePicker(AppStrings.t("Selesai", en: "Ends"), selection: $endsAt, in: startsAt..., displayedComponents: [.date, .hourAndMinute])
                    }
                }

                Section {
                    TextField(AppStrings.t("Tambah lokasi (opsional)", en: "Add location (optional)"), text: $location)
                    Picker(AppStrings.t("Pengingat", en: "Reminder"), selection: $reminderMinutes) {
                        Text(AppStrings.t("Tanpa pengingat", en: "None")).tag(0)
                        Text(AppStrings.t("15 menit sebelum", en: "15 minutes before")).tag(15)
                        Text(AppStrings.t("1 jam sebelum", en: "1 hour before")).tag(60)
                        Text(AppStrings.t("1 hari sebelum", en: "1 day before")).tag(1440)
                    }
                }
            }
            .navigationTitle(AppStrings.t("Buat Acara", en: "Create Event"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.t("Kirim", en: "Send")) {
                        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanDesc = details.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanLoc = location.trimmingCharacters(in: .whitespacesAndNewlines)
                        let payload = ChatEventPayload(
                            title: cleanTitle,
                            description: cleanDesc.isEmpty ? nil : cleanDesc,
                            startsAt: ISO8601Cache.string(from: startsAt),
                            endsAt: includeEndTime ? ISO8601Cache.string(from: endsAt) : nil,
                            location: cleanLoc.isEmpty ? nil : cleanLoc,
                            reminderMinutes: reminderMinutes > 0 ? reminderMinutes : nil,
                            rsvp: [activeProfile.rawValue: "going"]
                        )
                        onCreate(payload)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
