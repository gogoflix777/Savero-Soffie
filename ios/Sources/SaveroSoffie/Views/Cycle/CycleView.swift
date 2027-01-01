import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Clinical Bayesian Cycle View (Calendar + Biomarkers + Flo History Importer + FIGO/Wilcox)

private enum CycleSubTab: String, CaseIterable, Identifiable {
    case kalender = "Kalender"
    case ringkasan = "Ringkasan"
    case panduan = "Panduan"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .kalender: return AppStrings.t("Kalender", en: "Calendar")
        case .ringkasan: return AppStrings.t("Ringkasan", en: "Summary")
        case .panduan: return AppStrings.t("Panduan", en: "Guide")
        }
    }
}

private enum CycleActiveSheet: Identifiable {
    case addCycle
    case addBiomarker(String)
    case addIntimate
    case floTextImport
    case floImportReview(entries: [ExtractedFloCycleEntry], note: String?)

    var id: String {
        switch self {
        case .addCycle: return "add-cycle"
        case .addBiomarker(let ymd): return "bio-\(ymd)"
        case .addIntimate: return "add-intimate"
        case .floTextImport: return "flo-text"
        case .floImportReview: return "flo-review"
        }
    }
}

struct CycleView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    var embedded: Bool = false

    @State private var subTab: CycleSubTab = .kalender
    @State private var displayedMonth = Date()
    @State private var selectedYMD = JakartaDate.todayString()
    @State private var activeSheet: CycleActiveSheet?
    @State private var showFloScreenshotPicker = false
    @State private var showHealthFileImporter = false
    @State private var isImportingHealthFile = false
    @State private var pickedFloPhoto: PhotosPickerItem?
    @State private var showWipeConfirm = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var canEditCycle: Bool {
        store.activeProfile == .soffie || store.isAdminActive
    }

    private var sortedRecords: [CycleRecord] {
        store.cycleRecords.sorted { $0.startDate > $1.startDate }
    }

    private var forecast: CycleForecast? {
        store.currentCycleForecast
    }

    private var dailyLogsByDate: [String: CycleDailyLog] {
        store.cycleDailyLogsByDate
    }

    private var activeRiskLogs: [IntimateLog] {
        let twoWeeksAgo = JakartaDate.offsetDays(-14, from: store.todayJakarta)
        return store.intimateLogs.filter { log in
            log.date >= twoWeeksAgo && evaluateDay(for: log.date, dayNumber: 1).hasRisk
        }
    }

    var body: some View {
        let _ = theme.palette
        Group {
            if embedded {
                cycleBodyStack
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .tabContentBottomInset()
            } else {
                ScrollView {
                    cycleBodyStack
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .tabContentBottomInset()
                }
                .scrollIndicators(.hidden)
                .scrollEdgeSoftEffect(.bottom)
                .refreshable {
                    await store.loadAgendaDomains(force: true)
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .addCycle:
                    AddCycleRecordSheet(defaultStartYMD: selectedYMD)
                        .environment(store)
                case .addBiomarker(let ymd):
                    CycleDailyBiomarkerSheet(
                        dateYMD: ymd,
                        existing: dailyLogsByDate[ymd]
                    )
                    .environment(store)
                case .addIntimate:
                    AddIntimateLogSheet(defaultDateYMD: selectedYMD)
                        .environment(store)
                case .floTextImport:
                    FloTextHistoryImportSheet { entries, note in
                        activeSheet = nil
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(250))
                            activeSheet = .floImportReview(entries: entries, note: note)
                        }
                    }
                    .environment(store)
                case .floImportReview(let entries, let note):
                    FloHistoryImportReviewSheet(initialEntries: entries, aiNote: note)
                        .environment(store)
                }
            }
            .applyAppTheme()
        }
        .photosPicker(
            isPresented: $showFloScreenshotPicker,
            selection: $pickedFloPhoto,
            matching: .images
        )
        .fileImporter(
            isPresented: $showHealthFileImporter,
            allowedContentTypes: [.zip, .xml, .json, .commaSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let fileURL = urls.first else { return }
            Task {
                isImportingHealthFile = true
                let outcome = await AppleHealthCycleImporter.importFromFileURL(fileURL)
                isImportingHealthFile = false
                if outcome.entries.isEmpty {
                    store.showBanner(outcome.note)
                } else {
                    Haptics.success()
                    activeSheet = .floImportReview(entries: outcome.entries, note: outcome.note)
                }
            }
        }
        .onChange(of: pickedFloPhoto) { _, item in
            guard let item else { return }
            pickedFloPhoto = nil
            Task {
                if let raw = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: raw),
                   let jpeg = img.jpegData(compressionQuality: 0.84) {
                    let result = await store.extractFloCycleHistoryFromImage(jpegData: jpeg)
                    if result.entries.isEmpty {
                        store.showBanner(AppStrings.t(
                            "Tidak menemukan tanggal haid aktual di gambar. Coba screenshot halaman kalender atau riwayat siklus Flo.",
                            en: "No actual past period dates detected in image. Try a Flo calendar or cycle history screenshot."
                        ))
                    } else {
                        activeSheet = .floImportReview(entries: result.entries, note: result.note)
                    }
                }
            }
        }
        .confirmationDialog(
            AppStrings.t("Hapus semua data siklus, biomarker, dan intim?", en: "Delete all cycle, biomarker, and intimate records?"),
            isPresented: $showWipeConfirm,
            titleVisibility: .visible
        ) {
            Button(AppStrings.t("Hapus semua", en: "Delete all"), role: .destructive) {
                Task { await store.wipeAllCycleData() }
            }
            Button(AppStrings.cancel, role: .cancel) {}
        }
    }

    // MARK: - Main Stack

    private var cycleBodyStack: some View {
        VStack(spacing: 12) {
            cycleHeaderBar

            if sortedRecords.isEmpty && canEditCycle {
                emptyOnboardingCard
            }

            if embedded {
                // Lightweight Apple-style underline sub-tabs (eliminates double segmented control clutter under Agenda!)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(CycleSubTab.allCases) { tab in
                            let sel = subTab == tab
                            Button {
                                Haptics.selection()
                                withAnimation(.easeOut(duration: 0.18)) { subTab = tab }
                            } label: {
                                VStack(spacing: 8) {
                                    Text(tab.label)
                                        .font(.footnote.weight(sel ? .semibold : .medium))
                                        .foregroundStyle(sel ? theme.accent : theme.secondaryInk)
                                        .frame(maxWidth: .infinity)
                                    Rectangle()
                                        .fill(sel ? theme.accent : Color.clear)
                                        .frame(height: 2)
                                        .clipShape(Capsule())
                                }
                                .padding(.top, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Rectangle()
                        .fill(theme.separator.opacity(0.6))
                        .frame(height: 0.5)
                }
            } else {
                LiquidGlassSegmentedControl(
                    items: CycleSubTab.allCases,
                    selection: $subTab,
                    title: { $0.label }
                )
            }

            switch subTab {
            case .kalender:
                calendarSection
            case .ringkasan:
                summarySection
            case .panduan:
                educationSection
            }
        }
    }

    private var cycleHeaderBar: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(embedded ? AppStrings.t("Kalender Siklus", en: "Cycle Calendar") : AppStrings.t("Siklus", en: "Cycle"))
                    .font(.system(size: embedded ? 15 : 24, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Text(headerSubtitle)
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(forecast?.isDelayed == true ? SemanticPalette.cycleDelayed : theme.secondaryInk)
                    .lineLimit(1)
            }

            Spacer()

            if store.isExtractingFloHistory || isImportingHealthFile {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.75)
                    Text(isImportingHealthFile ? AppStrings.t("Membaca file...", en: "Reading file...") : AppStrings.t("Membaca Flo...", en: "Reading Flo..."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.accent)
                }
            } else if canEditCycle {
                Menu {
                    Button {
                        Haptics.tap()
                        activeSheet = .addCycle
                    } label: {
                        Label(AppStrings.t("Catat hari pertama haid", en: "Log period start"), systemImage: "drop.fill")
                    }
                    Button {
                        Haptics.tap()
                        activeSheet = .addBiomarker(selectedYMD)
                    } label: {
                        Label(AppStrings.t("Catat biomarker & gejala", en: "Log biomarkers & symptoms"), systemImage: "waveform.path.ecg")
                    }
                    Button {
                        Haptics.tap()
                        activeSheet = .addIntimate
                    } label: {
                        Label(AppStrings.t("Catat intim", en: "Log intimacy"), systemImage: "heart.fill")
                    }
                    Divider()
                    Button {
                        Haptics.tap()
                        showHealthFileImporter = true
                    } label: {
                        Label(AppStrings.t("Impor Apple Health (.zip/.xml) & File Flo", en: "Import Apple Health / Flo file"), systemImage: "doc.badge.arrow.up")
                    }
                    Button {
                        Haptics.tap()
                        showFloScreenshotPicker = true
                    } label: {
                        Label(AppStrings.t("Impor screenshot Flo", en: "Import Flo screenshot"), systemImage: "photo")
                    }
                    Button {
                        Haptics.tap()
                        activeSheet = .floTextImport
                    } label: {
                        Label(AppStrings.t("Impor teks tanggal Flo", en: "Import Flo dates text"), systemImage: "text.alignleft")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                        Text(AppStrings.t("Catat", en: "Log"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(theme.accent.opacity(0.10), in: Capsule())
                }
            } else {
                Text(AppStrings.t("Pantau", en: "View only"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(theme.surface, in: Capsule())
            }
        }
        .padding(.top, 4)
    }

    private var headerSubtitle: String {
        guard let f = forecast else {
            return canEditCycle
                ? AppStrings.t("Belum ada riwayat — catat atau impor dari Flo", en: "No history yet — log or import from Flo")
                : AppStrings.t("Belum ada data siklus", en: "No cycle data yet")
        }
        if f.isLikelySkippedLog {
            return AppStrings.t("Catatan terakhir >55 hari lalu · Perbarui log", en: "Last log >55 days ago · Update needed")
        }
        if f.isDelayed {
            let prob = f.conditionalWithin4DaysPct.map { " · \($0)% dalam 4h" } ?? ""
            return AppStrings.t("Hari ke-\(f.currentCycleDay) · Telat \(f.delayDays)h\(prob)", en: "Day \(f.currentCycleDay) · Late \(f.delayDays)d\(prob)")
        }
        return AppStrings.t("Hari ke-\(f.currentCycleDay) · \(f.currentPhase.label)", en: "Day \(f.currentCycleDay) · \(f.currentPhase.label)")
    }

    private var emptyOnboardingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppStrings.t("Mulai dari data asli Soffie", en: "Start with Soffie's real history"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.ink)
            Text(AppStrings.t(
                "Catat tanggal haid terakhir, impor export.zip dari Apple Health / file Flo, atau unggah screenshot kalender Flo agar prediksi Bayesian langsung terkalibrasi.",
                en: "Log the latest period start, import Apple Health export.zip / Flo file, or upload a Flo calendar screenshot."
            ))
            .font(.system(size: 12.5))
            .foregroundStyle(theme.secondaryInk)
            .lineSpacing(2)

            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    activeSheet = .addCycle
                } label: {
                    Text(AppStrings.t("Catat haid", en: "Log period"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))

                Menu {
                    Button {
                        Haptics.tap()
                        showHealthFileImporter = true
                    } label: {
                        Label(AppStrings.t("Apple Health (.zip / .xml) & File Flo", en: "Apple Health / Flo file"), systemImage: "doc.badge.arrow.up")
                    }
                    Button {
                        Haptics.tap()
                        showFloScreenshotPicker = true
                    } label: {
                        Label(AppStrings.t("Screenshot Kalender Flo", en: "Flo Calendar Screenshot"), systemImage: "photo")
                    }
                    Button {
                        Haptics.tap()
                        activeSheet = .floTextImport
                    } label: {
                        Label(AppStrings.t("Tempel Daftar Tanggal", en: "Paste Dates Text"), systemImage: "text.alignleft")
                    }
                } label: {
                    Text(AppStrings.t("Impor Riwayat", en: "Import History"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                        )
                }
            }
        }
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
        )
    }

    // MARK: - 1. Calendar Tab

    private var calendarSection: some View {
        VStack(spacing: 12) {
            VStack(spacing: 12) {
                HStack {
                    Button {
                        Haptics.tap()
                        shiftMonth(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 32, height: 32)
                    }

                    Spacer()

                    Text(monthYearTitle(for: displayedMonth))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)

                    Spacer()

                    Button {
                        Haptics.tap()
                        shiftMonth(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 32, height: 32)
                    }
                }

                let weekdays = AppStrings.isIndonesian
                    ? ["Sen", "Sel", "Rab", "Kam", "Jum", "Sab", "Min"]
                    : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                    ForEach(weekdays, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                    }
                    ForEach(monthGridCells(), id: \.id) { cell in
                        if let eval = cell.evaluation {
                            dayCellButton(eval)
                        } else {
                            Color.clear.frame(height: 44)
                        }
                    }
                }

                Rectangle()
                    .fill(theme.ink.opacity(0.08))
                    .frame(height: 0.75)

                HStack(spacing: 12) {
                    legendDot(SemanticPalette.cyclePeriod, AppStrings.t("Haid", en: "Period"))
                    legendDot(SemanticPalette.cycleFertile, AppStrings.t("Subur", en: "Fertile"))
                    legendDot(SemanticPalette.cycleDelayed, AppStrings.t("Telat", en: "Late"))
                    HStack(spacing: 4) {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 5, height: 5)
                        Text("Bio")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryInk)
                    }
                    Spacer()
                }
            }
            .padding(16)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
            )

            // Selected Day Inspector
            let selectedEval = evaluateDay(for: selectedYMD, dayNumber: 1)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(JakartaDate.formatDisplay(selectedYMD))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                        Text(selectedEval.phaseLabel)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(phaseTint(selectedEval))
                    }
                    Spacer()
                    if let chance = selectedEval.conceptionChancePct {
                        Text(AppStrings.t("Subur ~\(chance)%", en: "Fertile ~\(chance)%"))
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(SemanticPalette.cycleFertile)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(SemanticPalette.cycleFertile.opacity(0.12), in: Capsule())
                    }
                }

                // Daily Biomarker Summary (if logged on selected day)
                if let bio = selectedEval.dailyLog, bio.hasAnySignal {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            if let lh = bio.lhTest {
                                bioBadge(
                                    label: lh == "positif" ? "LH Positif" : "LH Negatif",
                                    tint: lh == "positif" ? SemanticPalette.cycleFertile : theme.secondaryInk
                                )
                            }
                            if let mucus = bio.cervicalMucus {
                                bioBadge(
                                    label: mucusLabel(mucus),
                                    tint: mucus == "egg_white" ? SemanticPalette.cycleFertile : theme.secondaryInk
                                )
                            }
                            if let bbt = bio.bbtCelsius {
                                bioBadge(
                                    label: String(format: "%.2f°C", bbt),
                                    tint: theme.ink
                                )
                            }
                            if let bleed = bio.bleeding {
                                bioBadge(
                                    label: bleed.capitalized,
                                    tint: SemanticPalette.cyclePeriod
                                )
                            }
                        }
                        if !bio.symptoms.isEmpty {
                            Text(bio.symptoms.map(symptomLabel).joined(separator: " · "))
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryInk)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                ForEach(selectedEval.intimateLogs) { log in
                    HStack {
                        Image(systemName: selectedEval.hasRisk ? "exclamationmark.triangle.fill" : "heart.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(selectedEval.hasRisk ? .red : theme.accent)
                        Text(protectionLabel(log.protection))
                            .font(.system(size: 13.5))
                            .foregroundStyle(theme.ink)
                        Spacer()
                        if let t = log.time, !t.isEmpty {
                            Text(t)
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                    }
                    .padding(12)
                    .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if canEditCycle {
                    HStack(spacing: 8) {
                        Button {
                            Haptics.tap()
                            activeSheet = .addBiomarker(selectedYMD)
                        } label: {
                            Text(selectedEval.dailyLog?.hasAnySignal == true
                                 ? AppStrings.t("Ubah bio", en: "Edit bio")
                                 : AppStrings.t("Biomarker", en: "Biomarker"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(theme.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))

                        Button {
                            Haptics.tap()
                            activeSheet = .addCycle
                        } label: {
                            Text(AppStrings.t("Haid", en: "Period"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(SemanticPalette.cyclePeriod)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(SemanticPalette.cyclePeriod.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))

                        Button {
                            Haptics.tap()
                            activeSheet = .addIntimate
                        } label: {
                            Text(AppStrings.t("Intim", en: "Intimate"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(theme.accentInk)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))
                    }
                }
            }
            .padding(16)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
            )
        }
    }

    private func dayCellButton(_ eval: CycleCalendarDayEvaluation) -> some View {
        let isSelected = eval.ymd == selectedYMD
        return Button {
            Haptics.selection()
            selectedYMD = eval.ymd
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    if eval.isRecordedPeriod {
                        Circle()
                            .fill(SemanticPalette.cyclePeriod)
                            .frame(width: 32, height: 32)
                    } else if eval.isPredictedPeriod {
                        Circle()
                            .strokeBorder(SemanticPalette.cyclePeriod.opacity(0.82), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                            .frame(width: 32, height: 32)
                    } else if eval.isDelayedDay {
                        Circle()
                            .strokeBorder(SemanticPalette.cycleDelayed, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                            .frame(width: 32, height: 32)
                    } else if eval.isOvulation {
                        Circle()
                            .fill(SemanticPalette.cycleFertile.opacity(0.16))
                            .frame(width: 32, height: 32)
                        Circle()
                            .strokeBorder(SemanticPalette.cycleFertile, lineWidth: 1.5)
                            .frame(width: 32, height: 32)
                    } else if eval.isFertile {
                        Circle()
                            .fill(SemanticPalette.cycleFertile.opacity(0.11))
                            .frame(width: 32, height: 32)
                    } else if eval.isPeriodUncertaintyBand {
                        Circle()
                            .fill(SemanticPalette.cyclePeriod.opacity(0.08))
                            .frame(width: 32, height: 32)
                    }

                    if isSelected {
                        Circle()
                            .strokeBorder(theme.ink, lineWidth: 1.5)
                            .frame(width: 35, height: 35)
                    }

                    Text("\(eval.dayNumber)")
                        .font(.system(size: 13, weight: eval.isToday || eval.isRecordedPeriod ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(
                            eval.isRecordedPeriod
                                ? .white
                                : (eval.isOvulation || eval.isFertile
                                   ? SemanticPalette.cycleFertile
                                   : (eval.isToday ? theme.accent : theme.ink))
                        )
                }

                HStack(spacing: 3) {
                    if !eval.intimateLogs.isEmpty {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(eval.hasRisk ? .red : theme.accent)
                    }
                    if eval.dailyLog?.hasAnySignal == true {
                        Circle()
                            .fill(eval.dailyLog?.lhTest == "positif" ? SemanticPalette.cycleFertile : theme.secondaryInk)
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(height: 8)
            }
            .frame(height: 44)
        }
        .buttonStyle(.plain)
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(theme.secondaryInk)
        }
    }

    private func bioBadge(label: String, tint: Color) -> some View {
        Text(label)
            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.10), in: Capsule())
    }

    // MARK: - 2. Summary Tab (Bayesian Clinical Metrics + History Archive)

    private var summarySection: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                statCell(
                    label: AppStrings.t("Rata Bayesian", en: "Bayesian mean"),
                    value: forecast.map {
                        AppStrings.t(
                            String(format: "%.1f±%.1fh", $0.weightedCycleLength, $0.stdDevDays),
                            en: String(format: "%.1f±%.1fd", $0.weightedCycleLength, $0.stdDevDays)
                        )
                    } ?? "—"
                )
                statCell(
                    label: AppStrings.t("Fase luteal", en: "Luteal phase"),
                    value: forecast.map {
                        AppStrings.t(
                            String(format: "%.0f hari", $0.personalLutealLength),
                            en: String(format: "%.0f days", $0.personalLutealLength)
                        )
                    } ?? AppStrings.t("13 hari", en: "13 days")
                )
                statCell(
                    label: "FIGO 2018",
                    value: forecast?.figoStatus.label ?? AppStrings.t("Belum ada", en: "No data"),
                    compactValue: true
                )
                statCell(
                    label: AppStrings.t("Shift malam folikuler", en: "Follicular night shifts"),
                    value: forecast.map {
                        AppStrings.t("\($0.follicularNightShifts) malam", en: "\($0.follicularNightShifts) nights")
                    } ?? AppStrings.t("0 malam", en: "0 nights")
                )
            }

            if let note = forecast?.shiftStressNote {
                clinicalNoticeRow(icon: "moon.stars", tint: SemanticPalette.cycleNightShift, text: note)
            }

            if let skipped = forecast?.skippedHistoryGapsCount, skipped > 0 {
                clinicalNoticeRow(
                    icon: "checkmark.shield",
                    tint: SemanticPalette.cycleSafe,
                    text: AppStrings.t(
                        "\(skipped) jeda panjang terdeteksi sebagai siklus yang belum sempat dicatat — otomatis diisolasi agar rata-rata tetap akurat.",
                        en: "\(skipped) long gap(s) isolated as skipped tracking so your averages stay accurate."
                    )
                )
            }

            // Recorded Cycle History with actual inter-cycle gaps & delete
            if !sortedRecords.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(AppStrings.t("Riwayat Haid (\(sortedRecords.count))", en: "Period History (\(sortedRecords.count))"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 8)

                    ForEach(Array(sortedRecords.enumerated()), id: \.element.id) { idx, record in
                        let actualGap: Int? = {
                            guard idx + 1 < sortedRecords.count else { return nil }
                            return JakartaDate.daysBetween(sortedRecords[idx + 1].startDate, and: record.startDate)
                        }()
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(JakartaDate.formatDisplay(record.startDate))
                                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                                    .foregroundStyle(theme.ink)
                                let gapText = actualGap.map { " · jeda \($0) hari" } ?? ""
                                Text("\(record.periodLength) hari haid\(gapText)")
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                            }
                            Spacer()
                            if let flow = record.flow, !flow.isEmpty {
                                Text(flow.capitalized)
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            if canEditCycle {
                                Button(role: .destructive) {
                                    Task { await store.deleteCycleRecord(record) }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13))
                                        .foregroundStyle(theme.mutedInk)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        if idx < sortedRecords.count - 1 {
                            Rectangle()
                                .fill(theme.ink.opacity(0.06))
                                .frame(height: 0.75)
                                .padding(.leading, 16)
                        }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                )
            }

            // Recent Biomarker Logs
            if !store.cycleDailyLogs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(AppStrings.t("Log Biomarker Terbaru", en: "Recent Biomarkers"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 8)

                    ForEach(Array(store.cycleDailyLogs.prefix(6).enumerated()), id: \.element.id) { idx, log in
                        Button {
                            if canEditCycle {
                                Haptics.tap()
                                activeSheet = .addBiomarker(log.logDate)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Text(JakartaDate.formatDisplay(log.logDate))
                                    .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(theme.ink)
                                Spacer()
                                Text(shortBiomarkerSummary(log))
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < min(store.cycleDailyLogs.count, 6) - 1 {
                            Rectangle()
                                .fill(theme.ink.opacity(0.06))
                                .frame(height: 0.75)
                                .padding(.leading, 16)
                        }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                )
            }

            // Intimate Logs
            if !store.intimateLogs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(AppStrings.t("Catatan Intim (\(store.intimateLogs.count))", en: "Intimate Logs (\(store.intimateLogs.count))"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 8)

                    ForEach(Array(store.intimateLogs.prefix(8).enumerated()), id: \.element.id) { idx, log in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(JakartaDate.formatDisplay(log.date))
                                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                                    .foregroundStyle(theme.ink)
                                Text(protectionLabel(log.protection))
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.secondaryInk)
                            }
                            Spacer()
                            if canEditCycle {
                                Button(role: .destructive) {
                                    Task { await store.deleteIntimateLog(log) }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13))
                                        .foregroundStyle(theme.mutedInk)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        if idx < min(store.intimateLogs.count, 8) - 1 {
                            Rectangle()
                                .fill(theme.ink.opacity(0.06))
                                .frame(height: 0.75)
                                .padding(.leading, 16)
                        }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                )
            }

            if canEditCycle && (!store.cycleRecords.isEmpty || !store.cycleDailyLogs.isEmpty || !store.intimateLogs.isEmpty) {
                Button(AppStrings.t("Hapus semua data siklus", en: "Clear all cycle data"), role: .destructive) {
                    showWipeConfirm = true
                }
                .font(.system(size: 13.5, weight: .medium))
                .padding(.top, 4)
            }
        }
    }

    private func statCell(label: String, value: String, compactValue: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.secondaryInk)
                .lineLimit(1)
            Text(value)
                .font(.system(size: compactValue ? 14 : 18, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
        )
    }

    private func clinicalNoticeRow(icon: String, tint: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondaryInk)
                .lineSpacing(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
        )
    }

    // MARK: - 3. Guide & Risk Tab

    private var educationSection: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(activeRiskLogs.isEmpty ? SemanticPalette.cycleSafe : .red)
                        .frame(width: 8, height: 8)
                    Text(activeRiskLogs.isEmpty
                         ? AppStrings.t("Status 14 hari aman", en: "14-day status clear")
                         : AppStrings.t("Perhatian risiko masa subur", en: "Fertile window alert"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(activeRiskLogs.isEmpty ? theme.ink : .red)
                }
                Text(activeRiskLogs.isEmpty
                     ? AppStrings.t("Tidak ada catatan tanpa pengaman yang bertepatan dengan masa subur terkalibrasi.", en: "No unprotected logs coincide with the calibrated fertile window.")
                     : AppStrings.t("Terdeteksi \(activeRiskLogs.count) catatan berisiko di masa subur. Pertimbangkan konsultasi dokter dalam 72 jam.", en: "\(activeRiskLogs.count) risky log(s) detected in the fertile window. Consider medical advice within 72h."))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryInk)
                    .lineSpacing(2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 8) {
                Text(AppStrings.t("Cara kerja kalibrasi Bayesian", en: "How Bayesian calibration works"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.ink)
                guideBullet(
                    AppStrings.t("Lendir bening elastis", en: "Clear stretchy cervical mucus"),
                    AppStrings.t("Penanda prospektif pembukaan masa subur (Wilcox 6 hari).", en: "Prospective marker signaling the 6-day Wilcox fertile window.")
                )
                guideBullet(
                    AppStrings.t("Tes LH positif", en: "Positive LH test"),
                    AppStrings.t("Mengunci ovulasi +1 hari dan langsung menggeser prediksi haid.", en: "Pins ovulation to +1 day and immediately recalibrates period forecast.")
                )
                guideBullet(
                    AppStrings.t("Suhu basal (BBT)", en: "Basal body temperature (BBT)"),
                    AppStrings.t("Kenaikan ≥0,2°C selama 3 hari mengonfirmasi fase pasca-ovulasi aman.", en: "A sustained ≥0.2°C rise over 3 days confirms the post-ovulatory safe phase.")
                )
                guideBullet(
                    AppStrings.t("Shift malam perawat", en: "Nurse night shifts"),
                    AppStrings.t("≥3 shift malam di fase folikuler otomatis memperlebar rentang prediksi.", en: "3 or more night shifts during the follicular phase widen the forecast band.")
                )
                Text(AppStrings.t(
                    "Catatan medis: pelacak siklus membantu mengenali pola tubuh, namun bukan alat kontrasepsi medis.",
                    en: "Medical note: cycle prediction tracks patterns and is not a medical contraceptive."
                ))
                .font(.caption2)
                .foregroundStyle(theme.mutedInk)
                .padding(.top, 4)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
            )

            VStack(spacing: 0) {
                faskesRow(name: "RS Nasional Diponegoro", area: "Tembalang", query: "RS Nasional Diponegoro Semarang")
                Rectangle().fill(theme.ink.opacity(0.06)).frame(height: 0.75).padding(.leading, 16)
                faskesRow(name: "RSUP Dr. Kariadi", area: "Semarang Selatan", query: "RSUP Dr Kariadi Semarang")
                Rectangle().fill(theme.ink.opacity(0.06)).frame(height: 0.75).padding(.leading, 16)
                faskesRow(name: "RS Telogorejo", area: "Semarang Tengah", query: "RS Telogorejo Semarang")
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
            )
        }
    }

    private func guideBullet(_ title: String, _ desc: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.ink)
            Text(desc)
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryInk)
        }
    }

    private func faskesRow(name: String, area: String, query: String) -> some View {
        Button {
            Haptics.tap()
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let url = URL(string: "http://maps.apple.com/?q=\(encoded)") {
                UIApplication.shared.open(url)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.ink)
                    Text(area)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInk)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private struct CalendarGridCell: Identifiable {
        let id: String
        let evaluation: CycleCalendarDayEvaluation?
    }

    private func shiftMonth(by delta: Int) {
        if let next = Calendar(identifier: .gregorian).date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
        }
    }

    private static let cachedMonthYearFormatterID: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "id_ID")
        df.dateFormat = "MMMM yyyy"
        return df
    }()

    private static let cachedMonthYearFormatterEN: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "MMMM yyyy"
        return df
    }()

    private func monthYearTitle(for date: Date) -> String {
        let fmt = AppStrings.isIndonesian ? Self.cachedMonthYearFormatterID : Self.cachedMonthYearFormatterEN
        return fmt.string(from: date).capitalized
    }

    private func monthGridCells() -> [CalendarGridCell] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        let comps = cal.dateComponents([.year, .month], from: displayedMonth)
        guard let first = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: first) else { return [] }
        let leading = (cal.component(.weekday, from: first) + 5) % 7
        var cells: [CalendarGridCell] = (0..<leading).map { CalendarGridCell(id: "e-\($0)", evaluation: nil) }
        for day in range {
            var dc = comps
            dc.day = day
            if let d = cal.date(from: dc) {
                let ymd = JakartaDate.todayString(from: d)
                cells.append(CalendarGridCell(id: ymd, evaluation: evaluateDay(for: ymd, dayNumber: day)))
            }
        }
        return cells
    }

    private func evaluateDay(for ymd: String, dayNumber: Int) -> CycleCalendarDayEvaluation {
        CyclePredictionEngine.evaluateDay(
            ymd: ymd,
            dayNumber: dayNumber,
            records: sortedRecords,
            dailyLogsByDate: dailyLogsByDate,
            forecast: forecast,
            intimateLogs: store.intimateLogs,
            todayYMD: store.todayJakarta
        )
    }

    private func phaseTint(_ eval: CycleCalendarDayEvaluation) -> Color {
        if eval.isRecordedPeriod || eval.isPredictedPeriod { return SemanticPalette.cyclePeriod }
        if eval.isDelayedDay { return SemanticPalette.cycleDelayed }
        if eval.isOvulation || eval.isFertile { return SemanticPalette.cycleFertile }
        if eval.isPostOvulatoryConfirmedSafe { return SemanticPalette.cycleSafe }
        return theme.secondaryInk
    }

    private func protectionLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "kondom": return AppStrings.t("Kondom", en: "Condom")
        case "pil": return AppStrings.t("Pil KB", en: "Birth control pill")
        case "iud": return AppStrings.t("IUD / KB", en: "IUD / Contraception")
        case "tanpa", "tanpa_pengaman": return AppStrings.t("Tanpa pengaman", en: "Unprotected")
        default: return AppStrings.t("Lainnya", en: "Other")
        }
    }

    private func mucusLabel(_ raw: String) -> String {
        switch raw {
        case "kering": return AppStrings.t("Kering", en: "Dry")
        case "lengket": return AppStrings.t("Lengket", en: "Sticky")
        case "creamy": return "Creamy"
        case "egg_white": return AppStrings.t("Bening elastis", en: "Egg white")
        default: return raw
        }
    }

    private func symptomLabel(_ raw: String) -> String {
        switch raw {
        case "kram": return AppStrings.t("Kram", en: "Cramps")
        case "payudara_sensitif": return AppStrings.t("Payudara sensitif", en: "Tender breasts")
        case "migrain": return AppStrings.t("Migrain", en: "Migraine")
        case "kembung": return AppStrings.t("Kembung", en: "Bloating")
        case "stres_tinggi": return AppStrings.t("Stres tinggi", en: "High stress")
        case "kurang_tidur": return AppStrings.t("Kurang tidur", en: "Poor sleep")
        case "mood_swing": return AppStrings.t("Mood sensitif", en: "Mood swings")
        case "jerawat": return AppStrings.t("Jerawat", en: "Breakouts")
        default: return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func shortBiomarkerSummary(_ log: CycleDailyLog) -> String {
        var parts: [String] = []
        if let lh = log.lhTest { parts.append(lh == "positif" ? "LH+" : "LH-") }
        if let m = log.cervicalMucus { parts.append(mucusLabel(m)) }
        if let bbt = log.bbtCelsius { parts.append(String(format: "%.2f°C", bbt)) }
        if let b = log.bleeding { parts.append(b.capitalized) }
        if parts.isEmpty && !log.symptoms.isEmpty {
            parts.append(log.symptoms.prefix(2).map(symptomLabel).joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Sheet 1: Log Actual Period Start (No Manual Cycle Length Guesswork!)

private struct AddCycleRecordSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let defaultStartYMD: String
    @State private var startDate = Date()
    @State private var periodLength = 5
    @State private var flow = "sedang"
    @State private var pain = "ringan"
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(AppStrings.t("Tanggal Aktual", en: "Actual Dates")) {
                    DatePicker(AppStrings.t("Hari pertama haid", en: "First day of period"), selection: $startDate, displayedComponents: .date)
                    Stepper(AppStrings.t("Durasi haid: \(periodLength) hari", en: "Duration: \(periodLength) days"), value: $periodLength, in: 2...10)
                }
                Section(AppStrings.t("Aliran & Gejala", en: "Flow & Pain")) {
                    Picker(AppStrings.t("Aliran", en: "Flow"), selection: $flow) {
                        Text("Ringan").tag("ringan")
                        Text("Sedang").tag("sedang")
                        Text("Deras").tag("deras")
                    }
                    Picker(AppStrings.t("Nyeri", en: "Pain"), selection: $pain) {
                        Text("Tidak ada").tag("tidak_ada")
                        Text("Ringan").tag("ringan")
                        Text("Sedang").tag("sedang")
                        Text("Berat").tag("parah")
                    }
                    TextField(AppStrings.t("Catatan (opsional)", en: "Notes (optional)"), text: $notes)
                }
            }
            .navigationTitle(AppStrings.t("Catat Haid", en: "Log Period"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppStrings.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let startYMD = JakartaDate.todayString(from: startDate)
                        // Automatically derive cycleLength from previous recorded cycle (never force user to guess!)
                        let prevRecord = store.cycleRecords
                            .filter { $0.startDate < startYMD }
                            .sorted { $0.startDate > $1.startDate }
                            .first
                        let computedGap = prevRecord.flatMap { JakartaDate.daysBetween($0.startDate, and: startYMD) }
                        let derivedCycleLen = (computedGap != nil && (20...45).contains(computedGap!)) ? computedGap! : 29

                        let record = CycleRecord(
                            id: "cycle-\(startYMD)",
                            startDate: startYMD,
                            endDate: JakartaDate.offsetDays(periodLength - 1, from: startYMD),
                            recordedPeriodEndDate: JakartaDate.offsetDays(periodLength - 1, from: startYMD),
                            fertileStartDate: nil,
                            fertileEndDate: nil,
                            ovulationDate: nil,
                            cycleLength: derivedCycleLen,
                            periodLength: periodLength,
                            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes,
                            flow: flow,
                            pain: pain,
                            mood: nil
                        )
                        Task {
                            await store.addCycleRecord(record)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let parsed = JakartaDate.parse(defaultStartYMD) { startDate = parsed }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Sheet 2: Daily Biomarker & Symptom Sheet (Dynamic Bayesian Recalibration)

private struct CycleDailyBiomarkerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let dateYMD: String
    let existing: CycleDailyLog?

    @State private var bleeding: String? = nil
    @State private var cervicalMucus: String? = nil
    @State private var lhTest: String? = nil
    @State private var bbtText: String = ""
    @State private var selectedSymptoms: Set<String> = []
    @State private var notes: String = ""

    private let allSymptoms: [(id: String, label: String)] = [
        ("kram", "Kram"),
        ("payudara_sensitif", "Payudara sensitif"),
        ("kembung", "Kembung"),
        ("migrain", "Migrain"),
        ("stres_tinggi", "Stres tinggi"),
        ("kurang_tidur", "Kurang tidur"),
        ("mood_swing", "Mood sensitif"),
        ("jerawat", "Jerawat")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section(AppStrings.t("Lendir Serviks (Prospektif)", en: "Cervical Mucus (Prospective)")) {
                    Picker(AppStrings.t("Jenis lendir", en: "Mucus"), selection: Binding(
                        get: { cervicalMucus ?? "" },
                        set: { cervicalMucus = $0.isEmpty ? nil : $0 }
                    )) {
                        Text(AppStrings.t("Tidak dicatat", en: "Not logged")).tag("")
                        Text("Kering").tag("kering")
                        Text("Lengket").tag("lengket")
                        Text("Creamy").tag("creamy")
                        Text("Bening elastis (Puncak subur)").tag("egg_white")
                    }
                }

                Section(AppStrings.t("Tes Ovulasi (LH) & Suhu Basal (BBT)", en: "LH Test & Basal Temperature (BBT)")) {
                    Picker(AppStrings.t("Tes LH / OPK", en: "LH Test"), selection: Binding(
                        get: { lhTest ?? "" },
                        set: { lhTest = $0.isEmpty ? nil : $0 }
                    )) {
                        Text(AppStrings.t("Tidak dicatat", en: "Not logged")).tag("")
                        Text("Negatif").tag("negatif")
                        Text("Positif (Puncak LH)").tag("positif")
                    }

                    HStack {
                        Text("BBT (°C)")
                        Spacer()
                        TextField("36.45", text: $bbtText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 96)
                    }
                }

                Section(AppStrings.t("Perdarahan / Flek", en: "Bleeding / Spotting")) {
                    Picker(AppStrings.t("Aliran", en: "Bleeding"), selection: Binding(
                        get: { bleeding ?? "" },
                        set: { bleeding = $0.isEmpty ? nil : $0 }
                    )) {
                        Text(AppStrings.t("Tidak ada", en: "None")).tag("")
                        Text("Flek (Spotting)").tag("spotting")
                        Text("Ringan").tag("ringan")
                        Text("Sedang").tag("sedang")
                        Text("Deras").tag("deras")
                    }
                }

                Section(AppStrings.t("Gejala & Faktor Stres", en: "Symptoms & Stress")) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                        ForEach(allSymptoms, id: \.id) { item in
                            let on = selectedSymptoms.contains(item.id)
                            Button {
                                Haptics.selection()
                                if on { selectedSymptoms.remove(item.id) } else { selectedSymptoms.insert(item.id) }
                            } label: {
                                Text(item.label)
                                    .font(.system(size: 12.5, weight: on ? .semibold : .regular))
                                    .foregroundStyle(on ? ThemeEngine.shared.accentInk : ThemeEngine.shared.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        on ? ThemeEngine.shared.accent : ThemeEngine.shared.canvas,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    TextField(AppStrings.t("Catatan singkat (opsional)", en: "Short note (optional)"), text: $notes)
                }
            }
            .navigationTitle(JakartaDate.formatDisplay(dateYMD))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppStrings.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let normalizedBbt = bbtText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
                        let parsedBbt: Double? = {
                            guard let val = Double(normalizedBbt), val >= 34.5, val <= 40.5 else { return nil }
                            return val
                        }()
                        let cleanNote = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        let payload = CycleDailyLog(
                            logDate: dateYMD,
                            bleeding: bleeding,
                            cervicalMucus: cervicalMucus,
                            lhTest: lhTest,
                            bbtCelsius: parsedBbt,
                            symptoms: Array(selectedSymptoms).sorted(),
                            notes: cleanNote.isEmpty ? nil : cleanNote,
                            source: "manual",
                            updatedAt: ISO8601Cache.nowString()
                        )
                        Task {
                            await store.saveCycleDailyLog(payload)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let ex = existing {
                    bleeding = ex.bleeding
                    cervicalMucus = ex.cervicalMucus
                    lhTest = ex.lhTest
                    bbtText = ex.bbtCelsius.map { String(format: "%.2f", $0) } ?? ""
                    selectedSymptoms = Set(ex.symptoms)
                    notes = ex.notes ?? ""
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Sheet 3: Paste Flo Dates Text Importer

private struct FloTextHistoryImportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let onExtracted: ([ExtractedFloCycleEntry], String?) -> Void

    @State private var draft = ""
    @State private var isReading = false

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppStrings.t(
                    "Tempel riwayat tanggal haid dari Flo atau catatan (contoh: \"12 Sep 5 hari, 11 Okt 5 hari, 9 Nov 6 hari\"). Mimo akan mengekstrak tanggal aktual untuk kamu periksa sebelum disimpan.",
                    en: "Paste past period dates from Flo or notes. Mimo extracts actual dates for your review before saving."
                ))
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryInk)

                TextEditor(text: $draft)
                    .font(.system(size: 14))
                    .frame(minHeight: 140)
                    .padding(12)
                    .scrollContentBackground(.hidden)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                    )

                Spacer()
            }
            .padding(16)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Impor Riwayat Flo", en: "Import Flo History"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppStrings.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        isReading = true
                        Task {
                            let res = await store.extractFloCycleHistoryFromText(draft)
                            isReading = false
                            if res.entries.isEmpty {
                                store.showBanner(AppStrings.t("Tidak ada tanggal valid terbaca.", en: "No valid dates detected."))
                            } else {
                                onExtracted(res.entries, res.note)
                            }
                        }
                    } label: {
                        if isReading {
                            ProgressView().scaleEffect(0.8)
                        } else {
                            Text(AppStrings.t("Ekstrak", en: "Extract"))
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isReading || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Sheet 4: Review & Edit Extracted Flo History Before Committing

private struct EditableFloImportRow: Identifiable {
    let id = UUID()
    var date: Date
    var periodLength: Int
    var notes: String
}

private struct FloHistoryImportReviewSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let initialEntries: [ExtractedFloCycleEntry]
    let aiNote: String?

    @State private var rows: [EditableFloImportRow] = []

    var body: some View {
        NavigationStack {
            List {
                if let aiNote, !aiNote.isEmpty {
                    Section {
                        Text(aiNote)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }

                Section(AppStrings.t("Periksa Tanggal Haid Aktual (\(rows.count))", en: "Review Actual Period Dates (\(rows.count))")) {
                    ForEach($rows) { $row in
                        VStack(alignment: .leading, spacing: 8) {
                            DatePicker(
                                AppStrings.t("Mulai haid", en: "Period start"),
                                selection: $row.date,
                                in: ...Date(),
                                displayedComponents: .date
                            )
                            Stepper(
                                AppStrings.t("Durasi: \(row.periodLength) hari", en: "Duration: \(row.periodLength) days"),
                                value: $row.periodLength,
                                in: 2...10
                            )
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        rows.remove(atOffsets: offsets)
                    }

                    Button {
                        rows.append(EditableFloImportRow(date: Date(), periodLength: 5, notes: "Impor riwayat Flo"))
                    } label: {
                        Label(AppStrings.t("Tambah tanggal lain", en: "Add another date"), systemImage: "plus")
                    }
                }
            }
            .navigationTitle(AppStrings.t("Konfirmasi Riwayat Flo", en: "Confirm Flo History"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppStrings.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.t("Simpan (\(rows.count))", en: "Save (\(rows.count))")) {
                        let entries = rows.map { r in
                            ExtractedFloCycleEntry(
                                startDate: JakartaDate.todayString(from: r.date),
                                periodLength: r.periodLength,
                                notes: r.notes
                            )
                        }
                        Task {
                            await store.commitImportedFloCycles(entries)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(rows.isEmpty)
                }
            }
            .onAppear {
                if rows.isEmpty {
                    rows = initialEntries.map { item in
                        EditableFloImportRow(
                            date: JakartaDate.parse(item.startDate) ?? Date(),
                            periodLength: item.periodLength,
                            notes: item.notes ?? "Impor riwayat Flo"
                        )
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Sheet 5: Intimate Log Sheet

private struct AddIntimateLogSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let defaultDateYMD: String
    @State private var date = Date()
    @State private var protection = "kondom"
    @State private var protectionIssue = false
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(AppStrings.t("Detail", en: "Details")) {
                    DatePicker(AppStrings.t("Tanggal", en: "Date"), selection: $date, displayedComponents: .date)
                    Picker(AppStrings.t("Pengaman", en: "Protection"), selection: $protection) {
                        Text("Kondom").tag("kondom")
                        Text("Pil KB").tag("pil")
                        Text("IUD / KB").tag("iud")
                        Text("Tanpa pengaman").tag("tanpa_pengaman")
                        Text("Lainnya").tag("lainnya")
                    }
                    if protection == "kondom" {
                        Toggle(AppStrings.t("Ada kendala pengaman?", en: "Protection issue?"), isOn: $protectionIssue)
                    }
                    TextField(AppStrings.t("Catatan (opsional)", en: "Notes (optional)"), text: $notes)
                }
            }
            .navigationTitle(AppStrings.t("Catat Intim", en: "Log Intimacy"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppStrings.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let ymd = JakartaDate.todayString(from: date)
                        let df = DateFormatter()
                        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
                        df.dateFormat = "HH:mm"
                        let log = IntimateLog(
                            id: "int-\(UUID().uuidString.lowercased().prefix(8))",
                            date: ymd,
                            time: df.string(from: Date()),
                            protection: protection,
                            protectionIssue: protectionIssue,
                            otherMethodDetails: nil,
                            mood: nil,
                            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes,
                            pinId: nil,
                            createdAt: ISO8601Cache.nowString()
                        )
                        Task {
                            await store.addIntimateLog(log)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let parsed = JakartaDate.parse(defaultDateYMD) { date = parsed }
            }
        }
        .presentationDetents([.medium])
    }
}
