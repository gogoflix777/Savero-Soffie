import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Tab 4: Unified Agenda Hub (Calm, Exact, Intimate · 4pt Grid · Apple Calendar Sync · Permanent Shift Archive)

private enum AgendaActiveSheet: Identifiable {
    case editShift(WorkShiftRecord?)
    case textImport
    case addReminder

    var id: String {
        switch self {
        case .editShift(let rec): return "shift-\(rec?.id ?? "new")"
        case .textImport: return "text-import"
        case .addReminder: return "add-reminder"
        }
    }
}

private enum ShiftRosterScope: String, CaseIterable, Identifiable {
    case upcoming
    case history

    var id: String { rawValue }
}

struct AgendaHubView: View {
    @Environment(AppStore.self) private var store

    @State private var activeSheet: AgendaActiveSheet?
    @State private var shiftScope: ShiftRosterScope = .upcoming
    @State private var selectedHorizonYMD: String?
    @State private var showAllUpcomingShifts = false
    @State private var showPhotoSchedulePicker = false
    @State private var showFileScheduleImporter = false
    @State private var pickedSchedulePhoto: PhotosPickerItem?

    // Shift Editor state
    @State private var shiftDate = Date()
    @State private var shiftCode = "pagi"
    @State private var shiftRotation = ""
    @State private var shiftNotes = ""
    @State private var editingShiftOriginalDate: String?

    // Text Import state
    @State private var scheduleTextDraft = ""

    // Quick Reminder state
    @State private var reminderTitle = ""
    @State private var reminderDate = Date().addingTimeInterval(3600)
    @State private var reminderTarget = "Berdua"

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var calSync: AppleCalendarSyncService { AppleCalendarSyncService.shared }

    private var availableSubTabs: [AgendaSubTab] {
        if store.settings.isGuestMode {
            return [.jadwal, .wishlist]
        }
        return AgendaSubTab.allCases
    }

    private var soffieShifts: [WorkShiftRecord] {
        store.workShifts
            .filter { $0.profile == "Soffie" }
            .sorted { $0.shiftDate < $1.shiftDate }
    }

    private var upcomingShifts: [WorkShiftRecord] {
        soffieShifts.filter { $0.shiftDate >= store.todayJakarta }
    }

    private var archivedShifts: [WorkShiftRecord] {
        soffieShifts
            .filter { $0.shiftDate < store.todayJakarta }
            .sorted { $0.shiftDate > $1.shiftDate }
    }

    private var todayShift: WorkShiftRecord? {
        soffieShifts.first { $0.shiftDate == store.todayJakarta }
    }

    private var nextQualityTimeSlot: (dateYMD: String, detail: String)? {
        let horizon = JakartaDate.offsetDays(14, from: store.todayJakarta)
        for shift in upcomingShifts where shift.shiftDate <= horizon {
            if shift.shiftCode == "libur" {
                return (shift.shiftDate, AppStrings.t("Libur penuh", en: "Full day off"))
            }
            if shift.shiftCode == "lepas_jaga" {
                return (shift.shiftDate, AppStrings.t("Sore setelah lepas jaga", en: "Evening post-night"))
            }
            if shift.shiftCode == "pagi" {
                return (shift.shiftDate, AppStrings.t("Sore setelah 14:00", en: "Free after 14:00"))
            }
        }
        return nil
    }

    private var upcomingChatEvents: [ChatMessageRecord] {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return store.allChatEventMessages.filter { msg in
            guard let ev = msg.eventJson,
                  let dt = ChatMessageRecord.parseISO(ev.startsAt) else { return false }
            return dt >= startOfToday
        }
    }

    private var activeMoviePlan: MovieNightPlan? {
        guard let plan = store.movieNightPlan, plan.status != "cancelled" else { return nil }
        return plan
    }

    private var openReminders: [CoupleReminderItem] {
        store.reminders
            .filter { !$0.isDone }
            .sorted { $0.fireAt < $1.fireAt }
    }

    var body: some View {
        let _ = theme.palette
        let selectionBinding = Binding<AgendaSubTab>(
            get: {
                if store.settings.isGuestMode && store.agendaSubTab == .siklus {
                    return .jadwal
                }
                return store.agendaSubTab
            },
            set: { store.agendaSubTab = $0 }
        )

        ZStack {
            theme.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar(selectionBinding: selectionBinding)

                Group {
                    switch selectionBinding.wrappedValue {
                    case .jadwal:
                        jadwalView
                    case .siklus:
                        siklusView
                    case .wishlist:
                        WishlistView()
                            .environment(store)
                    }
                }
            }
        }
        .task {
            await store.loadAgendaDomains()
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .editShift(let existing):
                    shiftEditorSheet(existing: existing)
                case .textImport:
                    textScheduleImportSheet
                case .addReminder:
                    addReminderSheet
                }
            }
            .applyAppTheme()
        }
        .photosPicker(
            isPresented: $showPhotoSchedulePicker,
            selection: $pickedSchedulePhoto,
            matching: .images
        )
        .onChange(of: pickedSchedulePhoto) { _, item in
            guard let item else { return }
            pickedSchedulePhoto = nil
            Task {
                if let raw = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: raw),
                   let jpeg = img.jpegData(compressionQuality: 0.82) {
                    await store.importSoffieScheduleFromImage(jpegData: jpeg)
                }
            }
        }
        .fileImporter(
            isPresented: $showFileScheduleImporter,
            allowedContentTypes: [.pdf, .plainText, .commaSeparatedText, .spreadsheet, .text, .image, .data, .content],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let first = urls.first {
                Task { await store.importSoffieScheduleFromFile(fileURL: first) }
            }
        }
    }

    // MARK: - Quiet Header Bar (4pt Grid, Weights 400–600)

    private func headerBar(selectionBinding: Binding<AgendaSubTab>) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(AppStrings.tabAgenda)
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(-0.35)
                    .foregroundStyle(theme.ink)

                Spacer()

                // Quiet Apple Calendar Sync Pill
                Button {
                    Haptics.tap()
                    Task { await store.enableAndSyncAppleCalendar() }
                } label: {
                    HStack(spacing: 6) {
                        if calSync.isSyncing {
                            ProgressView()
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: calSync.isSyncEnabled && calSync.isAuthorized ? "calendar.badge.checkmark" : "calendar")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(calSync.isSyncEnabled && calSync.isAuthorized ? SemanticPalette.success : theme.secondaryInk)
                        }
                        Text(calSync.isSyncEnabled && calSync.isAuthorized
                             ? "\(calSync.lastSyncedCount)"
                             : AppStrings.t("Kalender", en: "Calendar"))
                            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.ink)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .liquidGlassPill(interactive: true)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))
                .disabled(calSync.isSyncing)

                // Quiet Mimo Shortcut
                Button {
                    Haptics.tap()
                    store.activeChatThread = .mimo
                } label: {
                    MimoBlobView(mode: .idle, size: 22)
                        .frame(width: 36, height: 36)
                        .liquidGlassPill(interactive: true)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))
                .accessibilityLabel(AppStrings.t("Tanya Mimo", en: "Ask Mimo"))
            }

            LiquidGlassSegmentedControl(
                items: availableSubTabs,
                selection: selectionBinding,
                title: \.title
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    // MARK: - Sub-Tab 1: Jadwal (Hari Ini, Rencana & Pengingat, Shift Soffie + Riwayat Stase)

    private var jadwalView: some View {
        ScrollView {
            VStack(spacing: 12) {
                todayOverviewCard
                combinedHorizonStripCard
                upcomingPlansCard
                soffieShiftRosterCard
            }
            .padding(.top, 4)
            .tabContentBottomInset()
        }
        .scrollIndicators(.hidden)
        .scrollEdgeSoftEffect(.bottom)
        .refreshable {
            await store.loadAgendaDomains(force: true)
        }
    }

    // Combined 10-Day Couple Overview Strip (Shift Soffie + Cycle + Planned Events -> Spot Best Date Days at a Glance!)
    private var combinedHorizonStripCard: some View {
        let today = store.todayJakarta
        let shiftByDate = Dictionary(soffieShifts.map { ($0.shiftDate, $0) }, uniquingKeysWith: { first, _ in first })
        let reminderDates: Set<String> = Set(openReminders.compactMap { rem in
            ChatMessageRecord.parseISO(rem.fireAt).map { JakartaDate.todayString(from: $0) }
        })
        let eventDates: Set<String> = Set(upcomingChatEvents.compactMap { msg in
            msg.eventJson.flatMap { ChatMessageRecord.parseISO($0.startsAt) }.map { JakartaDate.todayString(from: $0) }
        })
        let forecast = store.settings.isGuestMode ? nil : store.currentCycleForecast

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppStrings.t("10 Hari Ke Depan", en: "Next 10 Days"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.ink)
                Spacer()
                HStack(spacing: 8) {
                    horizonLegendDot(SemanticPalette.success, AppStrings.t("Luang", en: "Free"))
                    horizonLegendDot(theme.accent, AppStrings.t("Agenda", en: "Plan"))
                    if !store.settings.isGuestMode {
                        horizonLegendDot(SemanticPalette.destructive, AppStrings.t("Haid", en: "Period"))
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(0..<10, id: \.self) { offset in
                        let ymd = JakartaDate.offsetDays(offset, from: today)
                        let shift = shiftByDate[ymd]
                        let isFreeSlot = shift?.shiftCode == "libur" || shift?.shiftCode == "pagi"
                        let hasPlan = reminderDates.contains(ymd) || eventDates.contains(ymd)
                        let isPredictedPeriod: Bool = {
                            guard let f = forecast else { return false }
                            return ymd >= f.nextPeriodStartYMD && ymd <= JakartaDate.offsetDays(4, from: f.nextPeriodStartYMD)
                        }()
                        let parts = ymd.split(separator: "-")
                        let dayNum = parts.count == 3 ? String(parts[2]) : ymd
                        let isToday = offset == 0
                        let isSelected = selectedHorizonYMD == ymd

                        Button {
                            Haptics.selection()
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedHorizonYMD = isSelected ? nil : ymd
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Text(shortWeekdayToken(ymd))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(isToday || isSelected ? theme.accent : theme.mutedInk)
                                Text(dayNum)
                                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(isToday ? theme.accentInk : theme.ink)
                                    .frame(width: 28, height: 28)
                                    .background(isToday ? theme.accent : (isSelected ? theme.accent.opacity(0.16) : Color.clear), in: Circle())
                                Text(compactShiftBadge(shift?.shiftCode))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(shift != nil ? shiftColor(shift!.shiftCode) : theme.mutedInk.opacity(0.6))
                                HStack(spacing: 3) {
                                    if isFreeSlot { Circle().fill(SemanticPalette.success).frame(width: 4.5, height: 4.5) }
                                    if hasPlan { Circle().fill(theme.accent).frame(width: 4.5, height: 4.5) }
                                    if isPredictedPeriod { Circle().fill(SemanticPalette.destructive).frame(width: 4.5, height: 4.5) }
                                    if !isFreeSlot && !hasPlan && !isPredictedPeriod {
                                        Circle().fill(Color.clear).frame(width: 4.5, height: 4.5)
                                    }
                                }
                            }
                            .frame(width: 46)
                            .padding(.vertical, 8)
                            .background(
                                isSelected
                                    ? theme.accent.opacity(0.12)
                                    : (isFreeSlot ? SemanticPalette.success.opacity(0.08) : theme.canvas.opacity(0.55)),
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? theme.accent : (isToday ? theme.accent.opacity(0.45) : theme.separator.opacity(0.45)),
                                        lineWidth: isSelected ? 1.3 : 0.65
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let pickedYMD = selectedHorizonYMD {
                let pickedShift = shiftByDate[pickedYMD]
                let dayReminders = openReminders.filter { rem in
                    ChatMessageRecord.parseISO(rem.fireAt).map { JakartaDate.todayString(from: $0) } == pickedYMD
                }
                let dayEvents = upcomingChatEvents.filter { msg in
                    msg.eventJson.flatMap { ChatMessageRecord.parseISO($0.startsAt) }.map { JakartaDate.todayString(from: $0) } == pickedYMD
                }
                let isPeriodDay: Bool = {
                    guard let f = forecast else { return false }
                    return pickedYMD >= f.nextPeriodStartYMD && pickedYMD <= JakartaDate.offsetDays(4, from: f.nextPeriodStartYMD)
                }()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(shortDateWithWeekday(pickedYMD))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)

                        if let sh = pickedShift {
                            HStack(spacing: 4) {
                                Circle().fill(shiftColor(sh.shiftCode)).frame(width: 6, height: 6)
                                Text(shortShiftLabel(sh))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                if let tm = shiftTimeSummary(sh) {
                                    Text("· \(tm)")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(theme.secondaryInk)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.canvas, in: Capsule())
                        } else {
                            Text(AppStrings.t("Belum ada shift", en: "No shift"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.mutedInk)
                        }

                        Spacer(minLength: 4)

                        Button {
                            Haptics.tap()
                            openShiftEditor(for: pickedShift, defaultDateYMD: pickedYMD)
                        } label: {
                            Text(pickedShift == nil ? AppStrings.t("Catat", en: "Log") : AppStrings.t("Ubah", en: "Edit"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.accent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(theme.accent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    if isPeriodDay {
                        HStack(spacing: 5) {
                            Circle().fill(SemanticPalette.destructive).frame(width: 5.5, height: 5.5)
                            Text(AppStrings.t("Prakiraan hari haid Soffie", en: "Predicted period day"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(SemanticPalette.destructive)
                        }
                    }

                    ForEach(dayEvents.prefix(2)) { evMsg in
                        if let ev = evMsg.eventJson {
                            Text("· \(ev.title)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(1)
                        }
                    }

                    ForEach(dayReminders.prefix(2)) { rem in
                        Text("· \(rem.title)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                }
                .padding(11)
                .background(theme.canvas.opacity(0.75), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6)
                )
                .transition(.opacity)
            }
        }
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6))
        .padding(.horizontal, 16)
    }

    private func horizonLegendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5.5, height: 5.5)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.secondaryInk)
        }
    }

    private func shortWeekdayToken(_ ymd: String) -> String {
        guard let d = JakartaDate.parse(ymd) else { return "" }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        let wd = cal.component(.weekday, from: d)
        let labels = ["", "Min", "Sen", "Sel", "Rab", "Kam", "Jum", "Sab"]
        return labels.indices.contains(wd) ? labels[wd] : ""
    }

    private func compactShiftBadge(_ code: String?) -> String {
        switch code {
        case "pagi": return "P"
        case "siang": return "S"
        case "malam": return "M"
        case "lepas_jaga": return "LJ"
        case "libur": return "Lib"
        default: return "·"
        }
    }

    // MARK: - Sub-Tab 2: Siklus (Prakiraan Bayesian 80%, Kalender Siklus, Biomarker, Impor Flo & FIGO)

    private var siklusView: some View {
        ScrollView {
            VStack(spacing: 12) {
                cycleForecastStripCard

                CycleView(embedded: true)
                    .environment(store)
            }
            .padding(.top, 4)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeSoftEffect(.bottom)
        .refreshable {
            await store.loadAgendaDomains(force: true)
        }
    }

    // MARK: - 1. Today & Quality-Time Overview + Apple Calendar Status

    private var todayOverviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                // Today's Shift
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppStrings.t("Hari ini", en: "Today"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)

                    if let today = todayShift {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(shiftColor(today.shiftCode))
                                .frame(width: 7, height: 7)
                            Text(shortShiftLabel(today))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                        }
                        if let time = shiftTimeSummary(today) {
                            Text(time)
                                .font(.system(size: 12, weight: .regular).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                        } else if let rot = today.rotationLabel, !rot.isEmpty {
                            Text(rot)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(1)
                        }
                    } else {
                        Text(AppStrings.t("Belum tercatat", en: "Not logged"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                        Text(JakartaDate.formatDisplay(store.todayJakarta))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(theme.ink.opacity(0.08))
                    .frame(width: 0.75, height: 48)

                // Next Free / Quality Time Window
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppStrings.t("Waktu luang terdekat", en: "Next free window"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)

                    if let slot = nextQualityTimeSlot {
                        Text(slot.dateYMD == store.todayJakarta
                             ? AppStrings.t("Hari ini", en: "Today")
                             : shortDateWithWeekday(slot.dateYMD))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(slot.detail)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    } else {
                        Text(AppStrings.t("Belum ada jadwal", en: "No shifts ahead"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.mutedInk)
                        Text(AppStrings.t("Impor jadwal shift", en: "Import roster"))
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Rectangle()
                .fill(theme.ink.opacity(0.08))
                .frame(height: 0.75)

            // Quiet Apple Calendar Row
            HStack(spacing: 8) {
                Image(systemName: calSync.isSyncEnabled && calSync.isAuthorized ? "checkmark.circle.fill" : "calendar")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(calSync.isSyncEnabled && calSync.isAuthorized ? SemanticPalette.success : theme.secondaryInk)

                Text(calSync.isSyncEnabled && calSync.isAuthorized
                     ? AppStrings.t("Apple Calendar · \(calSync.lastSyncedCount) jadwal tersinkron", en: "Apple Calendar · \(calSync.lastSyncedCount) events synced")
                     : AppStrings.t("Hubungkan ke Apple Calendar", en: "Connect to Apple Calendar"))
                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)

                Spacer()

                Button {
                    Haptics.tap()
                    Task { await store.enableAndSyncAppleCalendar() }
                } label: {
                    Text(calSync.isSyncEnabled && calSync.isAuthorized
                         ? AppStrings.t("Sinkronkan", en: "Sync")
                         : AppStrings.t("Aktifkan", en: "Enable"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
                .disabled(calSync.isSyncing)
            }
        }
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6)
        )
        .padding(.horizontal, 16)
    }

    // MARK: - 2. Upcoming Plans (Movie Night + Chat Events + Couple Reminders)

    private var upcomingPlansCard: some View {
        let totalItems = (activeMoviePlan == nil ? 0 : 1) + upcomingChatEvents.count + openReminders.count

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Text(AppStrings.t("Rencana & Pengingat", en: "Upcoming & Reminders"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    if totalItems > 0 {
                        Text("\(totalItems)")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                    }
                }
                Spacer()
                Button {
                    Haptics.tap()
                    reminderTitle = ""
                    reminderDate = Date().addingTimeInterval(3600)
                    reminderTarget = "Berdua"
                    activeSheet = .addReminder
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 28, height: 28)
                        .background(theme.accent.opacity(0.10), in: Circle())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.94))
                .accessibilityLabel(AppStrings.t("Tambah pengingat", en: "Add reminder"))
            }

            if totalItems == 0 {
                Text(AppStrings.t(
                    "Belum ada rencana atau pengingat. Ketuk + untuk menambahkan jadwal baru.",
                    en: "No upcoming plans or reminders. Tap + to add one."
                ))
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryInk)
            } else {
                VStack(spacing: 0) {
                    if let movie = activeMoviePlan {
                        upcomingPlanRow(
                            icon: "film",
                            iconColor: theme.accent,
                            title: movie.movieTitle,
                            subtitle: movieSubtitle(movie),
                            trailing: AppStrings.t("Nonton", en: "Movie")
                        )
                        if !upcomingChatEvents.isEmpty || !openReminders.isEmpty {
                            hairlineRowDivider
                        }
                    }

                    ForEach(Array(upcomingChatEvents.prefix(4).enumerated()), id: \.element.id) { idx, msg in
                        if let ev = msg.eventJson {
                            upcomingPlanRow(
                                icon: "calendar",
                                iconColor: SemanticPalette.shiftSiang,
                                title: ev.title,
                                subtitle: eventSubtitle(ev),
                                trailing: AppStrings.t("Acara", en: "Event")
                            )
                            if idx < min(4, upcomingChatEvents.count) - 1 || !openReminders.isEmpty {
                                hairlineRowDivider
                            }
                        }
                    }

                    ForEach(Array(openReminders.prefix(6).enumerated()), id: \.element.id) { idx, rem in
                        HStack(spacing: 12) {
                            Button {
                                Task { await store.completeReminder(rem) }
                            } label: {
                                Image(systemName: "circle")
                                    .font(.system(size: 18, weight: .regular))
                                    .foregroundStyle(theme.secondaryInk)
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AppStrings.t("Tandai selesai", en: "Mark complete"))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(rem.title)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(2)
                                Text(reminderSubtitle(rem))
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                            }

                            Spacer(minLength: 8)

                            Text(rem.targetProfile)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                        }
                        .padding(.vertical, 8)

                        if idx < min(6, openReminders.count) - 1 {
                            hairlineRowDivider
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6)
        )
        .padding(.horizontal, 16)
    }

    private func upcomingPlanRow(icon: String, iconColor: Color, title: String, subtitle: String, trailing: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(trailing)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.secondaryInk)
        }
        .padding(.vertical, 8)
    }

    // MARK: - 3. Soffie's Shift Roster (Upcoming + Permanent "Riwayat Stase" Archive)

    private var soffieShiftRosterCard: some View {
        let activeRotation = upcomingShifts.first(where: { !($0.rotationLabel?.isEmpty ?? true) })?.rotationLabel
            ?? archivedShifts.first(where: { !($0.rotationLabel?.isEmpty ?? true) })?.rotationLabel

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppStrings.t("Shift Soffie", en: "Soffie's Shifts"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    if let rot = activeRotation {
                        Text(rot)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if store.isImportingSchedule {
                    HStack(spacing: 6) {
                        ProgressView()
                            .scaleEffect(0.75)
                        Text(AppStrings.t("Membaca...", en: "Reading..."))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.accent)
                    }
                } else {
                    Menu {
                        Button {
                            Haptics.tap()
                            showPhotoSchedulePicker = true
                        } label: {
                            Label(AppStrings.t("Foto jadwal", en: "Schedule photo"), systemImage: "photo")
                        }
                        Button {
                            Haptics.tap()
                            showFileScheduleImporter = true
                        } label: {
                            Label(AppStrings.t("File PDF / Excel / CSV", en: "PDF / Excel / CSV"), systemImage: "doc.text")
                        }
                        Button {
                            Haptics.tap()
                            activeSheet = .textImport
                        } label: {
                            Label(AppStrings.t("Tempel teks jadwal", en: "Paste schedule text"), systemImage: "text.alignleft")
                        }
                        Divider()
                        Button {
                            Haptics.tap()
                            openShiftEditor(for: nil)
                        } label: {
                            Label(AppStrings.t("Catat manual", en: "Add manually"), systemImage: "plus")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .semibold))
                            Text(AppStrings.t("Impor", en: "Import"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(theme.accent.opacity(0.10), in: Capsule())
                    }
                }
            }

            // Clean Inline Switcher: Upcoming vs Archived Stase History
            HStack(spacing: 4) {
                scopePill(
                    title: AppStrings.t("Akan datang", en: "Upcoming"),
                    count: upcomingShifts.count,
                    selected: shiftScope == .upcoming
                ) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        shiftScope = .upcoming
                    }
                }
                scopePill(
                    title: AppStrings.t("Riwayat stase", en: "History"),
                    count: archivedShifts.count,
                    selected: shiftScope == .history
                ) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        shiftScope = .history
                    }
                }
            }
            .padding(4)
            .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if shiftScope == .upcoming {
                upcomingShiftsList
            } else {
                archivedShiftsList
            }
        }
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6)
        )
        .padding(.horizontal, 16)
    }

    private func scopePill(title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(selected ? theme.ink.opacity(0.72) : theme.mutedInk)
            }
            .foregroundStyle(selected ? theme.ink : theme.secondaryInk)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(selected ? theme.surface : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var upcomingShiftsList: some View {
        if upcomingShifts.isEmpty {
            Text(AppStrings.t(
                "Belum ada jadwal mendatang. Impor foto, PDF, atau Excel jadwal stase baru di atas — jadwal lama tetap tersimpan rapi di Riwayat.",
                en: "No upcoming shifts. Import a new photo, PDF, or Excel schedule above — past rotations remain saved in History."
            ))
            .font(.system(size: 13))
            .foregroundStyle(theme.secondaryInk)
            .lineSpacing(2)
        } else {
            let visible = showAllUpcomingShifts ? upcomingShifts : Array(upcomingShifts.prefix(7))
            VStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { idx, shift in
                    shiftRowButton(shift)
                    if idx < visible.count - 1 {
                        hairlineRowDivider
                    }
                }
            }

            if upcomingShifts.count > 7 {
                Button {
                    Haptics.selection()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        showAllUpcomingShifts.toggle()
                    }
                } label: {
                    Text(showAllUpcomingShifts
                         ? AppStrings.t("Tampilkan lebih ringkas", en: "Show less")
                         : AppStrings.t("Lihat semua (\(upcomingShifts.count) hari)", en: "Show all (\(upcomingShifts.count) days)"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var archivedShiftsList: some View {
        if archivedShifts.isEmpty {
            Text(AppStrings.t(
                "Riwayat stase yang sudah lewat akan otomatis tersimpan di sini sebagai arsip kenangan.",
                en: "Past shifts and rotations are automatically preserved here as an archive."
            ))
            .font(.system(size: 13))
            .foregroundStyle(theme.secondaryInk)
            .lineSpacing(2)
        } else {
            let grouped = groupedArchivedRotations()
            VStack(alignment: .leading, spacing: 12) {
                ForEach(grouped, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(group.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.secondaryInk)
                            Spacer()
                            Text("\(group.items.count) \(AppStrings.days.lowercased())")
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(theme.mutedInk)
                        }
                        .padding(.top, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(group.items.enumerated()), id: \.element.id) { idx, shift in
                                shiftRowButton(shift)
                                if idx < group.items.count - 1 {
                                    hairlineRowDivider
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func shiftRowButton(_ shift: WorkShiftRecord) -> some View {
        let isToday = shift.shiftDate == store.todayJakarta
        return Button {
            Haptics.tap()
            openShiftEditor(for: shift)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(shortDateWithWeekday(shift.shiftDate))
                            .font(.system(size: 14, weight: isToday ? .semibold : .medium).monospacedDigit())
                            .foregroundStyle(theme.ink)
                        if isToday {
                            Text(AppStrings.t("Hari ini", en: "Today"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.accent)
                        }
                    }
                    if let note = shift.notes, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.mutedInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(shiftColor(shift.shiftCode))
                            .frame(width: 7, height: 7)
                        Text(shortShiftLabel(shift))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                    }
                    if let time = shiftTimeSummary(shift) {
                        Text(time)
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                    }
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Quiet Clinical Bayesian Cycle Forecast Strip

    @ViewBuilder
    private var cycleForecastStripCard: some View {
        if let forecast = store.currentCycleForecast {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(AppStrings.t("Prakiraan Siklus", en: "Cycle Forecast"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    if forecast.ovulationSource.isBiomarkerBacked {
                        Text(forecast.ovulationSource.badgeLabel)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(SemanticPalette.cycleFertile)
                    } else {
                        Text(AppStrings.t("Akurasi \(forecast.confidencePercent)%", en: "\(forecast.confidencePercent)% confidence"))
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(SemanticPalette.success)
                    }
                }

                if forecast.isLikelySkippedLog {
                    Text(AppStrings.t(
                        "Catatan haid terakhir sudah lebih dari 55 hari lalu. Catat haid terbaru atau impor riwayat dari Flo di bawah agar prediksi kembali aktif.",
                        en: "Last period log was over 55 days ago. Log the latest period or import Flo history below to resume predictions."
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryInk)
                    .lineSpacing(2)
                } else {
                    HStack(spacing: 12) {
                        cycleMetricTile(
                            label: forecast.isDelayed
                                ? AppStrings.t("Haid terlambat", en: "Period delayed")
                                : AppStrings.t("Rentang haid (80%)", en: "Period range (80%)"),
                            value: forecast.isDelayed
                                ? AppStrings.t("Telat \(forecast.delayDays) hari", en: "Late \(forecast.delayDays)d")
                                : compactDateRange(forecast.periodWindowStartYMD, forecast.periodWindowEndYMD),
                            caption: forecast.isDelayed
                                ? (forecast.conditionalWithin4DaysPct.map { AppStrings.t("\($0)% dalam 4 hari", en: "\($0)% within 4 days") } ?? JakartaDate.formatDisplay(forecast.nextPeriodStartYMD))
                                : (forecast.daysUntilNextPeriod == 0
                                   ? AppStrings.t("Hari ini", en: "Today")
                                   : AppStrings.t("~\(forecast.daysUntilNextPeriod) hari lagi", en: "In ~\(forecast.daysUntilNextPeriod) days"))
                        )

                        Rectangle()
                            .fill(theme.ink.opacity(0.08))
                            .frame(width: 0.75, height: 44)

                        cycleMetricTile(
                            label: forecast.isPostOvulatorySafe
                                ? AppStrings.t("Pasca-ovulasi", en: "Post-ovulatory")
                                : AppStrings.t("Puncak ovulasi", en: "Peak ovulation"),
                            value: JakartaDate.formatDisplay(forecast.ovulationYMD),
                            caption: "\(String(format: "%.1f±%.1f", forecast.weightedCycleLength, forecast.stdDevDays))h · \(forecast.figoStatus.label)"
                        )
                    }

                    if let shiftNote = forecast.shiftStressNote {
                        Rectangle()
                            .fill(theme.ink.opacity(0.08))
                            .frame(height: 0.75)
                        HStack(spacing: 6) {
                            Image(systemName: "moon.stars")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(SemanticPalette.shiftMalam)
                            Text(shiftNote)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(2)
                        }
                    }
                }
            }
            .padding(16)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.separator.opacity(0.55), lineWidth: 0.6)
            )
            .padding(.horizontal, 16)
        }
    }

    private func compactDateRange(_ startYMD: String, _ endYMD: String) -> String {
        guard let d1 = JakartaDate.parse(startYMD), let d2 = JakartaDate.parse(endYMD) else {
            return JakartaDate.formatDisplay(startYMD)
        }
        let dfDay = DateFormatter()
        dfDay.locale = Locale(identifier: "id_ID")
        dfDay.timeZone = TimeZone(identifier: "Asia/Jakarta")
        dfDay.dateFormat = "d"
        let dfFull = DateFormatter()
        dfFull.locale = Locale(identifier: "id_ID")
        dfFull.timeZone = TimeZone(identifier: "Asia/Jakarta")
        dfFull.dateFormat = "d MMM"
        let m1 = String(startYMD.prefix(7))
        let m2 = String(endYMD.prefix(7))
        if m1 == m2 {
            return "\(dfDay.string(from: d1))–\(dfFull.string(from: d2))"
        }
        return "\(dfFull.string(from: d1))–\(dfFull.string(from: d2))"
    }

    private func cycleMetricTile(label: String, value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.secondaryInk)
            Text(value)
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.ink)
                .lineLimit(1)
            Text(caption)
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(theme.mutedInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hairlineRowDivider: some View {
        Rectangle()
            .fill(theme.ink.opacity(0.06))
            .frame(height: 0.75)
    }

    // MARK: - Sheets (Edit/Add Shift, Text Import, Add Reminder)

    private func openShiftEditor(for existing: WorkShiftRecord?, defaultDateYMD: String? = nil) {
        if let existing {
            shiftDate = JakartaDate.parse(existing.shiftDate) ?? Date()
            shiftCode = existing.shiftCode
            shiftRotation = existing.rotationLabel ?? ""
            shiftNotes = existing.notes ?? ""
            editingShiftOriginalDate = existing.shiftDate
        } else {
            shiftDate = defaultDateYMD.flatMap { JakartaDate.parse($0) } ?? Date()
            shiftCode = "pagi"
            shiftRotation = upcomingShifts.first?.rotationLabel ?? ""
            shiftNotes = ""
            editingShiftOriginalDate = nil
        }
        activeSheet = .editShift(existing)
    }

    private func shiftEditorSheet(existing: WorkShiftRecord?) -> some View {
        NavigationStack {
            Form {
                DatePicker(AppStrings.t("Tanggal", en: "Date"), selection: $shiftDate, displayedComponents: .date)
                Picker(AppStrings.t("Jenis Shift", en: "Shift Type"), selection: $shiftCode) {
                    Text(AppStrings.t("Shift Pagi (07:00–14:00)", en: "Morning (07:00–14:00)")).tag("pagi")
                    Text(AppStrings.t("Shift Siang (14:00–21:00)", en: "Afternoon (14:00–21:00)")).tag("siang")
                    Text(AppStrings.t("Shift Malam (21:00–07:00)", en: "Night (21:00–07:00)")).tag("malam")
                    Text(AppStrings.t("Lepas Jaga (Istirahat)", en: "Post-Night Rest")).tag("lepas_jaga")
                    Text(AppStrings.t("Libur", en: "Day Off")).tag("libur")
                }
                TextField(AppStrings.t("Nama Stase / Ruang (opsional)", en: "Rotation / Ward (optional)"), text: $shiftRotation)
                TextField(AppStrings.t("Catatan (opsional)", en: "Notes (optional)"), text: $shiftNotes)

                if let original = editingShiftOriginalDate {
                    Section {
                        Button(role: .destructive) {
                            activeSheet = nil
                            Task {
                                await store.deleteWorkShift(profile: .soffie, shiftDate: original)
                            }
                        } label: {
                            Label(AppStrings.t("Hapus Shift Ini", en: "Delete Shift"), systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(existing == nil
                             ? AppStrings.t("Catat Shift Soffie", en: "Log Soffie's Shift")
                             : AppStrings.t("Ubah Shift Soffie", en: "Edit Soffie's Shift"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.cancel) { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let ymd = JakartaDate.todayString(from: shiftDate)
                        let (start, end): (String?, String?) = {
                            switch shiftCode {
                            case "pagi": return ("07:00", "14:00")
                            case "siang": return ("14:00", "21:00")
                            case "malam": return ("21:00", "07:00")
                            default: return (nil, nil)
                            }
                        }()
                        let cleanRot = shiftRotation.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanNotes = shiftNotes.trimmingCharacters(in: .whitespacesAndNewlines)
                        let prevDate = editingShiftOriginalDate
                        activeSheet = nil
                        Task {
                            if let prevDate, prevDate != ymd {
                                await store.deleteWorkShift(profile: .soffie, shiftDate: prevDate)
                            }
                            await store.saveWorkShift(
                                profile: .soffie,
                                date: ymd,
                                code: shiftCode,
                                start: start,
                                end: end,
                                notes: cleanNotes.isEmpty ? nil : cleanNotes,
                                rotationLabel: cleanRot.isEmpty ? nil : cleanRot
                            )
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var textScheduleImportSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppStrings.t(
                    "Tempel daftar jadwal (WA, tabel teks, atau catatan). Mimo otomatis hanya mengambil baris milik Soffie dan tetap menyimpan riwayat stase lama.",
                    en: "Paste any schedule text. Mimo extracts only Soffie's shifts and preserves older rotations in history."
                ))
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryInk)

                TextEditor(text: $scheduleTextDraft)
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
            .navigationTitle(AppStrings.t("Impor Teks Jadwal", en: "Import Schedule Text"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.cancel) { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.t("Ekstrak", en: "Extract")) {
                        let draft = scheduleTextDraft
                        scheduleTextDraft = ""
                        activeSheet = nil
                        Task { await store.importSoffieScheduleFromText(draft) }
                    }
                    .fontWeight(.semibold)
                    .disabled(scheduleTextDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var addReminderSheet: some View {
        NavigationStack {
            Form {
                TextField(AppStrings.t("Judul rencana atau pengingat", en: "Reminder or plan title"), text: $reminderTitle)
                DatePicker(AppStrings.t("Waktu", en: "Time"), selection: $reminderDate)
                Picker(AppStrings.t("Untuk", en: "For"), selection: $reminderTarget) {
                    Text("Berdua").tag("Berdua")
                    Text("Savero").tag("Savero")
                    Text("Soffie").tag("Soffie")
                }
            }
            .navigationTitle(AppStrings.t("Pengingat Baru", en: "New Reminder"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppStrings.cancel) { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppStrings.save) {
                        let title = reminderTitle
                        let date = reminderDate
                        let target = reminderTarget
                        activeSheet = nil
                        Task {
                            await store.addCoupleReminder(title: title, fireAt: date, targetProfile: target)
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(reminderTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Formatting & Grouping Helpers

    private struct ArchivedRotationGroup {
        let title: String
        let items: [WorkShiftRecord]
    }

    private func groupedArchivedRotations() -> [ArchivedRotationGroup] {
        var order: [String] = []
        var dict: [String: [WorkShiftRecord]] = [:]
        for shift in archivedShifts {
            let key: String = {
                if let rot = shift.rotationLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !rot.isEmpty {
                    return rot
                }
                return monthYearLabel(for: shift.shiftDate)
            }()
            if dict[key] == nil { order.append(key) }
            dict[key, default: []].append(shift)
        }
        return order.map { ArchivedRotationGroup(title: $0, items: dict[$0] ?? []) }
    }

    private func shiftColor(_ code: String) -> Color {
        switch code {
        case "pagi": return SemanticPalette.shiftPagi
        case "siang": return SemanticPalette.shiftSiang
        case "malam": return SemanticPalette.shiftMalam
        case "libur": return SemanticPalette.shiftLibur
        default: return SemanticPalette.shiftLepasJaga
        }
    }

    private func shortShiftLabel(_ shift: WorkShiftRecord) -> String {
        switch shift.shiftCode {
        case "pagi": return AppStrings.t("Pagi", en: "Morning")
        case "siang": return AppStrings.t("Siang", en: "Afternoon")
        case "malam": return AppStrings.t("Malam", en: "Night")
        case "lepas_jaga": return AppStrings.t("Lepas Jaga", en: "Post-Night")
        case "libur": return AppStrings.t("Libur", en: "Day Off")
        default: return shift.notes ?? AppStrings.t("Jadwal", en: "Shift")
        }
    }

    private func shiftTimeSummary(_ shift: WorkShiftRecord) -> String? {
        if shift.shiftCode == "libur" || shift.shiftCode == "lepas_jaga" { return nil }
        if let st = shift.startTime, let en = shift.endTime, !st.isEmpty, !en.isEmpty {
            return "\(st)–\(en)"
        }
        switch shift.shiftCode {
        case "pagi": return "07:00–14:00"
        case "siang": return "14:00–21:00"
        case "malam": return "21:00–07:00"
        default: return nil
        }
    }

    private func shortDateWithWeekday(_ ymd: String) -> String {
        guard let date = JakartaDate.parse(ymd) else { return JakartaDate.formatDisplay(ymd) }
        let df = DateFormatter()
        df.locale = Locale(identifier: "id_ID")
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "EEE, d MMM"
        return df.string(from: date)
    }

    private func monthYearLabel(for ymd: String) -> String {
        guard let date = JakartaDate.parse(ymd) else { return ymd }
        let df = DateFormatter()
        df.locale = Locale(identifier: "id_ID")
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "MMMM yyyy"
        return df.string(from: date).capitalized
    }

    private func formatJakartaDateTime(_ iso: String) -> String {
        guard let dt = ChatMessageRecord.parseISO(iso) else { return JakartaDate.formatDisplay(String(iso.prefix(10))) }
        let df = DateFormatter()
        df.locale = Locale(identifier: "id_ID")
        df.timeZone = TimeZone(identifier: "Asia/Jakarta")
        df.dateFormat = "EEE, d MMM · HH:mm"
        return df.string(from: dt)
    }

    private func movieSubtitle(_ plan: MovieNightPlan) -> String {
        let timeStr = formatJakartaDateTime(plan.scheduledAt)
        if let snacks = plan.snacks, !snacks.isEmpty {
            return "\(timeStr) · \(snacks)"
        }
        return timeStr
    }

    private func eventSubtitle(_ ev: ChatEventPayload) -> String {
        let timeStr = formatJakartaDateTime(ev.startsAt)
        if let loc = ev.location, !loc.isEmpty {
            return "\(timeStr) · \(loc)"
        }
        return timeStr
    }

    private func reminderSubtitle(_ rem: CoupleReminderItem) -> String {
        formatJakartaDateTime(rem.fireAt)
    }
}
