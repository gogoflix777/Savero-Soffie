import SwiftUI

// MARK: - Otak Mimo Sheet (Live Token Usage & Quota Monitor, Core Memory, Nightly Summary & Shortcuts)

struct MimoBrainSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let onOpenSettings: () -> Void
    let onOpenTrophies: () -> Void

    @State private var memoryDraft = ""
    @State private var isEditingMemory = false
    @State private var morningBriefingEnabled = true

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var tokenUsage: MimoTokenUsageRecord {
        store.todayTokenUsage ?? MimoTokenUsageRecord.empty(for: store.todayJakarta)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // 1. Mimo Header Card
                    HStack(spacing: 14) {
                        MimoBlobView(mode: .idle, size: 60)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mimo")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(theme.ink)
                            Text(AppStrings.t(
                                "Asisten pribadi & penasihat untuk jadwal, peta, dan rencana berdua",
                                en: "Personal assistant & advisor for schedules, maps, and shared plans"
                            ))
                            .font(.system(size: 13))
                            .foregroundStyle(theme.secondaryInk)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.60), lineWidth: 0.6))

                    // 2. Real Split Daily Token Usage Monitor (GroqCloud Privat vs Gemini Publik)
                    tokenMonitorCard

                    // 3. Core Memory (Editable)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(AppStrings.t("Memori Inti", en: "Core Memory"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            if !isEditingMemory {
                                Button(AppStrings.t("Edit", en: "Edit")) {
                                    memoryDraft = store.mimoCoreMemory?.frozenCoreMd ?? ""
                                    isEditingMemory = true
                                }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(theme.accent)
                            }
                        }

                        if isEditingMemory {
                            TextEditor(text: $memoryDraft)
                                .font(.system(size: 13.5))
                                .frame(minHeight: 110)
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            HStack {
                                Button(AppStrings.cancel) {
                                    isEditingMemory = false
                                }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                                Spacer()
                                Button(AppStrings.save) {
                                    isEditingMemory = false
                                    Task { await store.updateMimoCoreMemory(memoryDraft) }
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.accent)
                            }
                        } else {
                            Text(store.mimoCoreMemory?.frozenCoreMd ?? AppStrings.t("Belum ada catatan", en: "No notes yet"))
                                .font(.system(size: 13.5))
                                .foregroundStyle(theme.secondaryInk)
                                .lineSpacing(3)
                        }
                    }
                    .padding(16)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // 3b. Morning Briefing 06:30 WIB Automation + Manual Trigger
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            HStack(spacing: 7) {
                                Image(systemName: "sun.horizon.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(SemanticPalette.warning)
                                Text(AppStrings.t("Briefing Pagi (06:30 WIB)", en: "Morning Briefing (06:30 WIB)"))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                            }
                            Spacer()
                            Toggle("", isOn: $morningBriefingEnabled)
                                .labelsHidden()
                                .tint(theme.accent)
                                .onChange(of: morningBriefingEnabled) { _, nextVal in
                                    Task {
                                        await PushNotifyService.shared.setBriefingEnabled(
                                            profile: store.activeProfile,
                                            enabled: nextVal
                                        )
                                    }
                                }
                        }

                        Text(AppStrings.t(
                            "Setiap pagi jam 06:30 WIB, Mimo merangkum cuaca, shift Soffie, pengingat, dan perhatian siklus secara personal ke chat Mimo & notifikasi Bark.",
                            en: "Every morning at 06:30 WIB, Mimo summarizes weather, shifts, reminders, and cycle care personally to Mimo chat & Bark push."
                        ))
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInk)

                        Button {
                            Haptics.tap()
                            Task { await store.triggerMorningBriefingNow(force: true) }
                        } label: {
                            HStack(spacing: 6) {
                                if store.isGeneratingBriefing {
                                    ProgressView().scaleEffect(0.75)
                                } else {
                                    Image(systemName: "sun.horizon")
                                        .font(.system(size: 12, weight: .medium))
                                }
                                Text(store.isGeneratingBriefing
                                     ? AppStrings.t("Menyusun briefing...", en: "Building briefing...")
                                     : AppStrings.t("Buat Briefing Pagi Sekarang", en: "Generate Briefing Now"))
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(theme.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isGeneratingBriefing)
                    }
                    .padding(16)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .task {
                        if let ep = await PushNotifyService.shared.loadEndpoint(for: store.activeProfile) {
                            morningBriefingEnabled = ep.briefingEnabled ?? true
                        }
                    }

                    // 4. Nightly Summary (Hermes 3-Phase Dreaming + Manual Trigger)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(AppStrings.t("Ringkasan Malam", en: "Nightly Summary"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            if store.isDreaming {
                                ProgressView()
                                    .scaleEffect(0.75)
                            } else {
                                Button {
                                    Haptics.tap()
                                    Task { await store.runMimoDream(force: true) }
                                } label: {
                                    Text(AppStrings.t("Jalankan Dreaming", en: "Run Dreaming"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(theme.accent)
                                }
                            }
                        }
                        Text(store.mimoCoreMemory?.lastDreamSummary ?? AppStrings.t(
                            "Memperbarui kebiasaan harian dan merangkai cerita foto secara otomatis setiap malam (03:00 WIB)",
                            en: "Updates daily habits and writes photo stories automatically each night (03:00 WIB)"
                        ))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInk)
                    }
                    .padding(16)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // 4b. Zero-Cost Apple Shortcuts -> Flo / Apple Health Sync
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(AppStrings.t("Sinkron Flo (Shortcuts)", en: "Flo Sync (Shortcuts)"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Button {
                                Haptics.tap()
                                Task { await store.generateFloSyncToken() }
                            } label: {
                                Text(AppStrings.t("Buat Token", en: "New Token"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        Text(AppStrings.t(
                            "Hubungkan Apple Shortcuts (Flo → Apple Health) ke webhook ini agar tanggal haid Soffie masuk otomatis gratis tanpa HealthKit berbayar.",
                            en: "Connect Apple Shortcuts (Flo → Apple Health) to sync Soffie's period dates automatically for free."
                        ))
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInk)

                        if let flo = store.latestFloTokenResponse, let tok = flo.token, let url = flo.webhookUrl {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("POST \(url)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(theme.secondaryInk)
                                    .lineLimit(1)
                                HStack {
                                    Text("x-flo-token: \(tok.prefix(18))...")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                    Spacer()
                                    Button(AppStrings.t("Salin", en: "Copy")) {
                                        UIPasteboard.general.string = "URL: \(url)\nHeader: x-flo-token: \(tok)\nBody: {\"startDate\":\"YYYY-MM-DD\",\"periodLength\":5}"
                                        Haptics.success()
                                        store.showBanner(AppStrings.t("Info webhook Flo disalin", en: "Flo webhook copied"))
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                }
                            }
                            .padding(10)
                            .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(16)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(AppStrings.t("Kemampuan", en: "Capabilities"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.ink)
                        Text("Wishlist · Siklus WMA · Shift OCR (Foto/PDF/Excel/Teks) · Peta & Rute · Sinema TIX ID · Hotel Agoda · Kafe · Memori Hermes · Pengingat")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.secondaryInk)
                            .lineSpacing(3)
                    }
                    .padding(16)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // 5. Account & Privacy Shortcuts
                    VStack(spacing: 0) {
                        actionRow(icon: "trophy.fill", tint: SemanticPalette.warning, title: AppStrings.t("Medali & Pencapaian 3D", en: "3D Medals & Badges")) {
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(200))
                                onOpenTrophies()
                            }
                        }
                        Divider().padding(.leading, 44)
                        actionRow(icon: "shield.lefthalf.filled", tint: store.settings.isGuestMode ? SemanticPalette.success : theme.secondaryInk, title: AppStrings.t("Mode Tamu (Privasi)", en: "Guest Privacy Mode"), trailing: store.settings.isGuestMode ? AppStrings.active : AppStrings.off) {
                            var s = store.settings
                            s.isGuestMode.toggle()
                            store.saveSettings(s)
                            Haptics.selection()
                        }
                        Divider().padding(.leading, 44)
                        actionRow(icon: "lock.fill", tint: theme.accent, title: AppStrings.t("Kunci Aplikasi (Face ID)", en: "Lock App (Face ID)")) {
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(150))
                                store.isLocked = true
                            }
                        }
                        Divider().padding(.leading, 44)
                        actionRow(icon: "gearshape.fill", tint: theme.secondaryInk, title: AppStrings.t("Pengaturan & Profil", en: "Settings & Profile")) {
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(200))
                                onOpenSettings()
                            }
                        }
                    }
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Otak Mimo", en: "Mimo Brain"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
            .task {
                if let fresh = try? await SupabaseService.shared.loadTodayTokenUsage(dateYMD: store.todayJakarta) {
                    store.todayTokenUsage = fresh
                }
            }
        }
    }

    // MARK: - Dual Real Daily Token Monitor (GroqCloud Private vs Gemini Public)

    private var tokenMonitorCard: some View {
        let u = tokenUsage

        return TimelineView(.animation(minimumInterval: 60, paused: ThermalGuard.shared.isCritical)) { ctx in
            let resetInfo = Self.timeUntilJakartaMidnight(from: ctx.date)

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(AppStrings.t("Token Harian Real", en: "Live Daily Tokens"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text(AppStrings.t(
                        "Reset \(resetInfo.hours)j \(resetInfo.minutes)m",
                        en: "Reset \(resetInfo.hours)h \(resetInfo.minutes)m"
                    ))
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                }

                // 1. GroqCloud (Privat — Chat Mimo, Voice, OCR Shift, Dreaming)
                providerTokenBlock(
                    name: "GroqCloud",
                    roleTag: AppStrings.t("Privat · Chat & OCR", en: "Private · Chat & OCR"),
                    used: u.groqTotalUsed,
                    limit: u.groqDailyLimit,
                    remaining: u.groqRemaining,
                    ratio: u.groqUsageRatio,
                    inputTokens: u.groqInputTokens,
                    outputTokens: u.groqOutputTokens,
                    requests: u.groqRequestsCount,
                    tint: theme.accent
                )

                // 2. Gemini (Publik — Jadwal Bioskop TIX ID & Wawasan Musik)
                providerTokenBlock(
                    name: "Gemini",
                    roleTag: AppStrings.t("Publik · Bioskop & Musik", en: "Public · Cinema & Music"),
                    used: u.geminiTotalUsed,
                    limit: u.geminiDailyLimit,
                    remaining: u.geminiRemaining,
                    ratio: u.geminiUsageRatio,
                    inputTokens: u.geminiInputTokens,
                    outputTokens: u.geminiOutputTokens,
                    requests: u.geminiRequestsCount,
                    tint: SemanticPalette.partnerSaveroBlue
                )

                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.2.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.mutedInk)
                    Text(AppStrings.t(
                        "Reset otomatis 00:00 WIB · Briefing pagi 0 token (lokal)",
                        en: "Auto-resets 00:00 WIB · Morning briefing uses 0 tokens"
                    ))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.mutedInk)
                }
            }
            .padding(16)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.separator.opacity(0.60), lineWidth: 0.6))
        }
    }

    private func providerTokenBlock(
        name: String,
        roleTag: String,
        used: Int,
        limit: Int,
        remaining: Int,
        ratio: Double,
        inputTokens: Int,
        outputTokens: Int,
        requests: Int,
        tint: Color
    ) -> some View {
        let pct = Int(round(ratio * 100))
        let barColor = ratio > 0.85 ? SemanticPalette.destructive : tint

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Text(roleTag)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(pct)%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(barColor)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Self.formatNumber(used))
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.ink)
                Text("/ \(Self.formatNumber(limit))")
                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                Spacer()
                Text("\(AppStrings.t("Sisa", en: "Left")) \(Self.formatNumber(remaining))")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(SemanticPalette.success)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.surface2)
                        .frame(height: 6)
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(used > 0 ? 8 : 0, geo.size.width * CGFloat(ratio)), height: 6)
                        .animation(GraviMotion.ui, value: ratio)
                }
            }
            .frame(height: 6)

            HStack(spacing: 8) {
                Text("In \(Self.formatNumber(inputTokens))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                Text("·")
                    .foregroundStyle(theme.mutedInk)
                Text("Out \(Self.formatNumber(outputTokens))")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                Spacer()
                Text("\(requests) req")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.mutedInk)
            }
        }
        .padding(12)
        .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6))
    }

    private func actionRow(icon: String, tint: Color, title: String, trailing: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(theme.ink)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private static func formatNumber(_ value: Int) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = "."
        return nf.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static func timeUntilJakartaMidnight(from now: Date) -> (hours: Int, minutes: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        let nextDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        let secs = max(0, Int(nextDay.timeIntervalSince(now)))
        return (secs / 3600, (secs % 3600) / 60)
    }
}
