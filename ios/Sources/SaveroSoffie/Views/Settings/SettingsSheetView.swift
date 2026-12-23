import CoreLocation
import SwiftUI
import UIKit

struct SettingsSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var onOpenTheme: (() -> Void)? = nil
    var onOpenMimoBrain: (() -> Void)? = nil

    @State private var pinDraft = ""
    @State private var useFaceID = true
    @State private var isGuestMode = false

    // Bark Instant Push Configuration (moved into clean sub-page!)
    @State private var barkKeyInput = ""
    @State private var barkAesKeyInput = ""
    @State private var barkEnabled = true
    @State private var morningBriefingEnabled = true
    @State private var isLoadingBark = false
    @State private var isTestingBark = false
    @State private var barkStatusMessage: String?
    @State private var barkStatusIsError = false
    @State private var otaStatuses: [OtaDeviceSyncStatus] = []
    @State private var isLoadingOtaStatus = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var locEngine: SmartLocationEngine { SmartLocationEngine.shared }
    private var calSync: AppleCalendarSyncService { AppleCalendarSyncService.shared }

    private var isBarkConfigured: Bool {
        barkEnabled && !barkKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        @Bindable var bindableTheme = ThemeEngine.shared
        let _ = theme.palette

        NavigationStack {
            Form {
                // MARK: - 1. Tampilan & Mimo
                Section(AppStrings.t("Tampilan & Mimo", en: "Appearance & Mimo")) {
                    Picker(AppStrings.t("Tema", en: "Theme"), selection: $bindableTheme.themeMode) {
                        ForEach(ThemeMode.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }

                    if let onOpenTheme {
                        Button {
                            Haptics.tap()
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(160))
                                onOpenTheme()
                            }
                        } label: {
                            Label(AppStrings.t("Studio Warna & Wallpaper", en: "Color Studio & Wallpaper"), systemImage: "paintpalette")
                        }
                    }

                    Toggle(isOn: $morningBriefingEnabled) {
                        Label(AppStrings.t("Briefing Pagi (06:30)", en: "Morning Briefing (06:30)"), systemImage: "sun.horizon")
                    }
                    .onChange(of: morningBriefingEnabled) { _, nextVal in
                        Task {
                            await PushNotifyService.shared.setBriefingEnabled(
                                profile: store.activeProfile,
                                enabled: nextVal
                            )
                        }
                    }

                    if let onOpenMimoBrain {
                        Button {
                            Haptics.tap()
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(160))
                                onOpenMimoBrain()
                            }
                        } label: {
                            HStack {
                                Label(AppStrings.t("Otak Mimo & Token AI", en: "Mimo Brain & AI Tokens"), systemImage: "cpu")
                                Spacer()
                                let u = store.todayTokenUsage ?? MimoTokenUsageRecord.empty(for: store.todayJakarta)
                                Text("G \(Self.compactCount(u.groqTotalUsed)) · M \(Self.compactCount(u.geminiTotalUsed))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                            }
                        }
                    }
                }

                // MARK: - 2. Koneksi & Sinkronisasi (Clean Drill-Down Sub-Pages)
                Section(AppStrings.t("Koneksi & Izin", en: "Connections & Access")) {
                    NavigationLink {
                        barkSetupView
                    } label: {
                        HStack {
                            Label(AppStrings.t("Notifikasi Push", en: "Push Notifications"), systemImage: "bell")
                            Spacer()
                            Text(isBarkConfigured ? AppStrings.t("Aktif", en: "Active") : AppStrings.t("Belum diatur", en: "Not set"))
                                .font(.subheadline)
                                .foregroundStyle(isBarkConfigured ? SemanticPalette.success : theme.secondaryInk)
                        }
                    }

                    NavigationLink {
                        locationSetupView
                    } label: {
                        HStack {
                            Label(AppStrings.t("Lokasi Latar Belakang", en: "Background Location"), systemImage: "location")
                            Spacer()
                            Text(locationPermissionLabel)
                                .font(.subheadline)
                                .foregroundStyle(locEngine.isAlwaysAuthorized ? SemanticPalette.success : .orange)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { calSync.isSyncEnabled },
                        set: { next in
                            if next {
                                Task { await store.enableAndSyncAppleCalendar() }
                            } else {
                                calSync.disableSync(clearManagedEvents: true)
                                Haptics.tap()
                            }
                        }
                    )) {
                        Label("Apple Calendar", systemImage: "calendar")
                    }

                    if calSync.isSyncEnabled {
                        Button {
                            Haptics.tap()
                            Task { await store.enableAndSyncAppleCalendar() }
                        } label: {
                            HStack {
                                Label(
                                    calSync.isSyncing
                                        ? AppStrings.t("Menyinkronkan...", en: "Syncing...")
                                        : AppStrings.t("Sinkronkan Kalender Sekarang", en: "Sync Calendar Now"),
                                    systemImage: "arrow.triangle.2.circlepath"
                                )
                                Spacer()
                                if calSync.isSyncing {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Text(calSync.statusLabel)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(calSync.isAuthorized ? SemanticPalette.success : .orange)
                                }
                            }
                        }
                        .disabled(calSync.isSyncing)
                    }
                }

                // MARK: - 3. Keamanan & Privasi
                Section(AppStrings.t("Keamanan & Privasi", en: "Security & Privacy")) {
                    Toggle(AppStrings.t("Buka dengan Face ID", en: "Unlock with Face ID"), isOn: $useFaceID)
                        .onChange(of: useFaceID) { _, next in
                            var updated = store.settings
                            updated.useFaceID = next
                            store.saveSettings(updated)
                        }

                    Toggle(AppStrings.t("Mode Tamu", en: "Guest Mode"), isOn: $isGuestMode)
                        .onChange(of: isGuestMode) { _, next in
                            var updated = store.settings
                            updated.isGuestMode = next
                            store.saveSettings(updated)
                        }

                    HStack {
                        Text(AppStrings.t("PIN 4 Digit", en: "4-Digit PIN"))
                        Spacer()
                        TextField("2608", text: $pinDraft)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                            .frame(width: 72)
                            .onChange(of: pinDraft) { _, next in
                                let filtered = String(next.filter(\.isNumber).prefix(4))
                                if filtered != next { pinDraft = filtered }
                                if filtered.count == 4 {
                                    var updated = store.settings
                                    updated.pin = filtered
                                    store.saveSettings(updated)
                                }
                            }
                    }
                }

                // MARK: - 4. Akun (Admin Lab tucked inside NavigationLink!)
                Section(AppStrings.t("Akun", en: "Account")) {
                    LabeledContent(AppStrings.t("Profil", en: "Profile"), value: store.activeProfile.rawValue)
                    LabeledContent("Anniversary", value: JakartaDate.formatDisplay(store.settings.anniversaryDate))

                    if store.isAdminAccount {
                        NavigationLink {
                            adminLabView
                        } label: {
                            HStack {
                                Label(AppStrings.t("Lab Uji Admin", en: "Admin Test Lab"), systemImage: "wrench.and.screwdriver")
                                Spacer()
                                Text(store.adminModeEnabled ? AppStrings.t("Aktif", en: "On") : AppStrings.t("Nonaktif", en: "Off"))
                                    .font(.subheadline)
                                    .foregroundStyle(store.adminModeEnabled ? theme.accent : theme.secondaryInk)
                            }
                        }
                    }

                    Button {
                        Haptics.tap()
                        dismiss()
                        store.isLocked = true
                    } label: {
                        Label(AppStrings.t("Kunci Aplikasi", en: "Lock App"), systemImage: "lock")
                    }

                    Button(role: .destructive) {
                        Task {
                            dismiss()
                            await store.signOut()
                        }
                    } label: {
                        Label(AppStrings.t("Keluar", en: "Sign Out"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle(AppStrings.t("Pengaturan", en: "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.done) { dismiss() }
                }
            }
            .onAppear {
                pinDraft = store.settings.pin
                useFaceID = store.settings.useFaceID
                isGuestMode = store.settings.isGuestMode
            }
            .task(id: store.activeProfile) {
                isLoadingBark = true
                if let ep = await PushNotifyService.shared.loadEndpoint(for: store.activeProfile) {
                    barkKeyInput = ep.barkDeviceKey
                    barkAesKeyInput = ep.barkAesKey ?? ""
                    barkEnabled = ep.enabled
                    morningBriefingEnabled = ep.briefingEnabled ?? true
                }
                if let tok = try? await SupabaseService.shared.loadTodayTokenUsage(dateYMD: store.todayJakarta) {
                    store.todayTokenUsage = tok
                }
                isLoadingBark = false
            }
        }
        .applyAppTheme()
    }

    // MARK: - Sub-Page: Bark Push Notifications Setup

    private var barkSetupView: some View {
        Form {
            Section {
                Toggle(AppStrings.t("Aktifkan Bark Push", en: "Enable Bark Push"), isOn: $barkEnabled)

                TextField(
                    AppStrings.t("Bark Key atau URL (api.day.app/...)", en: "Bark Key or URL"),
                    text: $barkKeyInput
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 14, design: .monospaced))

                SecureField(
                    AppStrings.t("Kunci AES opsional (16/32 huruf)", en: "Optional AES Key (16/32 chars)"),
                    text: $barkAesKeyInput
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 14, design: .monospaced))

                Button {
                    Task { await saveAndTestBarkPush() }
                } label: {
                    HStack {
                        if isTestingBark {
                            ProgressView().scaleEffect(0.85)
                        } else {
                            Image(systemName: "bell.badge")
                                .foregroundStyle(theme.accent)
                        }
                        Text(isTestingBark
                             ? AppStrings.t("Menyimpan & Menguji...", en: "Saving & Testing...")
                             : AppStrings.t("Simpan & Kirim Tes", en: "Save & Send Test"))
                            .fontWeight(.medium)
                    }
                }
                .disabled(isTestingBark || isLoadingBark)

                if let msg = barkStatusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(barkStatusIsError ? .red : SemanticPalette.success)
                }
            } footer: {
                Text(AppStrings.t(
                    "Tempel Device Key Bark untuk profil \(store.activeProfile.rawValue). Ketuk notifikasi akan langsung membuka aplikasi ini.",
                    en: "Paste the Bark Device Key for \(store.activeProfile.rawValue). Tapping any notification opens this app directly."
                ))
            }

            Section {
                Button {
                    if let url = URL(string: "https://apps.apple.com/app/bark-customed-notifications/id1403753865") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label(AppStrings.t("Unduh Bark di App Store", en: "Get Bark on App Store"), systemImage: "arrow.down.app")
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .navigationTitle(AppStrings.t("Notifikasi Push", en: "Push Notifications"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sub-Page: Always-On Location & Geofences

    private var locationSetupView: some View {
        Form {
            Section {
                LabeledContent(AppStrings.t("Status Izin", en: "Permission")) {
                    Text(locationPermissionLabel)
                        .foregroundStyle(locEngine.isAlwaysAuthorized ? SemanticPalette.success : .orange)
                }

                LabeledContent(
                    AppStrings.t("Geofence \"Sudah Sampai\"", en: "Safe-Arrival Geofences"),
                    value: "\(min(15, store.knownPlaces.count)) Landmark"
                )

                if !locEngine.isAlwaysAuthorized {
                    Button {
                        Haptics.tap()
                        if locEngine.authorizationStatus == .notDetermined || locEngine.authorizationStatus == .authorizedWhenInUse {
                            locEngine.requestAlwaysPermission()
                        }
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(settingsURL)
                        }
                    } label: {
                        Label(AppStrings.t("Ubah ke \"Selalu\" di Pengaturan iOS", en: "Set to \"Always\" in iOS Settings"), systemImage: "gear")
                            .foregroundStyle(theme.accent)
                    }
                }
            } footer: {
                Text(AppStrings.t(
                    "Izin \"Selalu\" menjaga lokasi live, rute OTW, dan kabar otomatis saat tiba di Kos atau Rumah tetap aktif walau layar mati.",
                    en: "\"Always\" access keeps live location, OTW routes, and safe-arrival alerts running in the background."
                ))
            }
        }
        .navigationTitle(AppStrings.t("Lokasi", en: "Location"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sub-Page: Admin Test Lab (Strictly Savero Only)

    private var adminLabView: some View {
        Form {
            Section {
                Toggle(
                    AppStrings.t("Mode Admin", en: "Admin Mode"),
                    isOn: Binding(
                        get: { store.adminModeEnabled },
                        set: { store.setAdminModeEnabled($0) }
                    )
                )

                if store.adminModeEnabled {
                    Picker(AppStrings.t("Simulasi Profil", en: "Simulate Profile"), selection: Binding(
                        get: { store.activeProfile },
                        set: { next in
                            Task { await store.switchAdminProfile(to: next) }
                        }
                    )) {
                        ForEach(CoupleProfile.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            } footer: {
                Text(AppStrings.t(
                    "Khusus akun Savero. Membuka edit penuh siklus dan alat pengujian tanpa tampil di HP Soffie.",
                    en: "Savero account only. Unlocks cycle editing and test tools without showing on Soffie's device."
                ))
            }

            if store.adminModeEnabled {
                Section {
                    if otaStatuses.isEmpty {
                        HStack(spacing: 8) {
                            if isLoadingOtaStatus {
                                ProgressView().scaleEffect(0.8)
                            }
                            Text(isLoadingOtaStatus
                                 ? AppStrings.t("Memuat status OTA STB...", en: "Loading STB OTA status...")
                                 : AppStrings.t("Belum ada data status dari STB.", en: "No STB status mirrored yet."))
                                .font(.subheadline)
                                .foregroundStyle(theme.secondaryInk)
                        }
                    } else {
                        ForEach(otaStatuses) { dev in
                            otaDeviceStatusRow(dev)
                        }
                    }

                    Button {
                        Haptics.tap()
                        Task { await refreshOtaStatuses() }
                    } label: {
                        HStack {
                            Label(AppStrings.t("Muat Ulang Status OTA", en: "Refresh OTA Status"), systemImage: "arrow.clockwise")
                            if isLoadingOtaStatus {
                                Spacer()
                                ProgressView().scaleEffect(0.8)
                            }
                        }
                    }
                    .disabled(isLoadingOtaStatus)

                    if let stbURL = AppConfig.stbControlCenterURL {
                        Button {
                            Haptics.tap()
                            UIApplication.shared.open(stbURL)
                        } label: {
                            Label(AppStrings.t("Buka Web GUI Control Center STB", en: "Open STB Web GUI Control Center"), systemImage: "safari")
                                .foregroundStyle(theme.accent)
                        }
                    }
                } header: {
                    Text(AppStrings.t("OTA Monitor (STB)", en: "OTA Monitor (STB)"))
                } footer: {
                    Text(AppStrings.t(
                        "Status disinkron otomatis dari STB ke cloud (bisa dicek walau Tailscale mati). Buka Web GUI saat Tailscale/Wi-Fi rumah aktif untuk live log & tombol paksa sync.",
                        en: "Status mirrors automatically from the STB so you can monitor both iPhones even when Tailscale is off."
                    ))
                }

                Section(AppStrings.t("Uji Fitur", en: "Feature Tests")) {
                    Button {
                        Haptics.tap()
                        Task { await store.triggerMorningBriefingNow(force: true) }
                    } label: {
                        Label(
                            store.isGeneratingBriefing
                                ? AppStrings.t("Menyusun briefing...", en: "Building briefing...")
                                : AppStrings.t("Kirim Briefing Pagi Sekarang", en: "Run Morning Briefing Now"),
                            systemImage: "sun.horizon"
                        )
                    }
                    .disabled(store.isGeneratingBriefing)

                    Button {
                        store.adminTriggerLocalTestNotification()
                    } label: {
                        Label(AppStrings.t("Tes Notifikasi Lokal (3 detik)", en: "Test Local Notification (3s)"), systemImage: "bell.badge")
                    }

                    Button {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(240))
                            store.adminPreviewTwoHeartsOverlay()
                        }
                    } label: {
                        Label(AppStrings.t("Tes Animasi Hati 100%", en: "Preview Two-Hearts Overlay"), systemImage: "heart.circle")
                    }

                    Button {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(240))
                            store.activeCallIsVideo = false
                            store.activeCallPeer = .mimo
                        }
                    } label: {
                        Label(AppStrings.t("Tes Panggilan Suara Mimo", en: "Test Mimo Voice Call"), systemImage: "phone")
                    }

                    Button {
                        Haptics.tap()
                        Task { await store.runMimoDream(force: true) }
                    } label: {
                        HStack {
                            Label(
                                store.isDreaming
                                    ? AppStrings.t("Menjalankan Dreaming...", en: "Running Dreaming...")
                                    : AppStrings.t("Jalankan Mimo Dreaming", en: "Run Mimo Dreaming"),
                                systemImage: "moon.stars"
                            )
                            if store.isDreaming {
                                Spacer()
                                ProgressView().scaleEffect(0.8)
                            }
                        }
                    }
                    .disabled(store.isDreaming)

                    Button {
                        Haptics.tap()
                        Task { await store.adminHardResyncAll() }
                    } label: {
                        Label(AppStrings.t("Hard Resync Data & Realtime", en: "Hard Resync Data & Realtime"), systemImage: "arrow.triangle.2.circlepath")
                    }

                    Button {
                        store.adminClearImageCache()
                    } label: {
                        Label(AppStrings.t("Bersihkan Cache Gambar", en: "Clear Image Cache"), systemImage: "trash")
                    }
                }

                Section(AppStrings.t("Ringkasan Data", en: "Diagnostics")) {
                    let usage = store.todayTokenUsage ?? MimoTokenUsageRecord.empty(for: store.todayJakarta)
                    LabeledContent("Groq (Privat)") {
                        Text("\(usage.groqTotalUsed) / \(usage.groqDailyLimit)")
                            .monospacedDigit()
                    }
                    LabeledContent("Gemini (Publik)") {
                        Text("\(usage.geminiTotalUsed) / \(usage.geminiDailyLimit)")
                            .monospacedDigit()
                    }
                    LabeledContent(AppStrings.t("Siklus & Biomarker", en: "Cycles & Biomarkers")) {
                        Text("\(store.cycleRecords.count) siklus · \(store.cycleDailyLogs.count) bio")
                            .monospacedDigit()
                    }
                    LabeledContent(AppStrings.t("Shift Soffie", en: "Soffie Shifts")) {
                        Text("\(store.workShifts.count) hari")
                            .monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle(AppStrings.t("Lab Uji Admin", en: "Admin Test Lab"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await refreshOtaStatuses()
        }
    }

    @ViewBuilder
    private func otaDeviceStatusRow(_ dev: OtaDeviceSyncStatus) -> some View {
        let badgeColor: Color = {
            if dev.isRunning { return theme.accent }
            if dev.phase == "error" { return SemanticPalette.destructive }
            if dev.phase == "offline" { return .orange }
            return dev.isUpToDate ? SemanticPalette.success : .orange
        }()

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(dev.deviceName)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text(dev.phaseBadgeText)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(badgeColor.opacity(0.14), in: Capsule())
            }

            HStack(spacing: 8) {
                Text("v\(dev.installedVersion ?? "—")")
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.ink)
                if let cdn = dev.latestCdnVersion {
                    Text("/ CDN v\(cdn)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                }
                Spacer()
                if let rem = dev.certRemainingDays {
                    Text(String(format: "%.1f hari", rem))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(rem < 1.5 ? SemanticPalette.destructive : (rem < 3.0 ? .orange : SemanticPalette.success))
                }
            }

            if dev.isRunning {
                ProgressView(value: Double(dev.progressPct), total: 100)
                    .tint(theme.accent)
            }

            if let err = dev.humanError, !err.isEmpty {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(dev.phase == "offline" ? .orange : SemanticPalette.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let msg = dev.statusMessage, !msg.isEmpty {
                Text(msg)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(2)
            }

            HStack {
                Text(dev.connectionMode ?? "Offline")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.mutedInk)
                Spacer()
                Text(dev.formattedUpdatedTime)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(theme.mutedInk)
            }
        }
        .padding(.vertical, 4)
    }

    private func refreshOtaStatuses() async {
        isLoadingOtaStatus = true
        defer { isLoadingOtaStatus = false }
        if let rows = try? await SupabaseService.shared.loadOtaSyncStatuses() {
            otaStatuses = rows
        }
    }

    private var locationPermissionLabel: String {
        switch locEngine.authorizationStatus {
        case .authorizedAlways:
            return AppStrings.t("Selalu Aktif", en: "Always On")
        case .authorizedWhenInUse:
            return AppStrings.t("Saat Dibuka", en: "While Using")
        case .denied, .restricted:
            return AppStrings.t("Nonaktif", en: "Disabled")
        default:
            return AppStrings.t("Belum Diizinkan", en: "Not Set")
        }
    }

    private static func compactCount(_ value: Int) -> String {
        if value >= 1000 {
            return String(format: "%.1fk", Double(value) / 1000.0)
        }
        return "\(value)"
    }

    private func saveAndTestBarkPush() async {
        isTestingBark = true
        barkStatusMessage = nil
        barkStatusIsError = false
        defer { isTestingBark = false }

        let aesTrimmed = barkAesKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !aesTrimmed.isEmpty && aesTrimmed.count != 16 && aesTrimmed.count != 24 && aesTrimmed.count != 32 {
            barkStatusIsError = true
            barkStatusMessage = AppStrings.t("Kunci AES opsional harus 16, 24, atau 32 karakter (atau kosongkan).", en: "Optional AES key must be 16, 24, or 32 characters (or leave blank).")
            Haptics.error()
            return
        }

        do {
            let saved = try await PushNotifyService.shared.saveEndpoint(
                profile: store.activeProfile,
                rawKeyOrUrl: barkKeyInput,
                aesKey: aesTrimmed.isEmpty ? nil : aesTrimmed,
                enabled: barkEnabled
            )
            barkKeyInput = saved.barkDeviceKey

            guard barkEnabled && !saved.barkDeviceKey.isEmpty else {
                barkStatusMessage = AppStrings.t("Pengaturan disimpan.", en: "Settings saved.")
                Haptics.success()
                return
            }

            let res = try await PushNotifyService.shared.sendTestSelf(profile: store.activeProfile)
            if res.ok == true && res.skipped != true {
                let encTag = res.encrypted == true ? " (AES terenkripsi)" : ""
                barkStatusMessage = AppStrings.t("Notifikasi tes terkirim ke \(store.activeProfile.rawValue)\(encTag).", en: "Test push sent to \(store.activeProfile.rawValue)\(encTag).")
                Haptics.success()
            } else {
                barkStatusIsError = true
                barkStatusMessage = res.error ?? AppStrings.t("Notifikasi dilewati (\(res.reason ?? "cek Bark key")).", en: "Skipped (\(res.reason ?? "check key")).")
                Haptics.warning()
            }
        } catch {
            barkStatusIsError = true
            barkStatusMessage = error.localizedDescription
            Haptics.error()
        }
    }
}
