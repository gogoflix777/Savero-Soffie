import EventKit
import Foundation
import Observation
import UIKit

// MARK: - Native Apple Calendar (EventKit) Auto-Sync
// Dedicated "Savero & Soffie" calendar · Zero duplicates via [SS-SYNC:<key>] tag · 100% Free

@MainActor
@Observable
final class AppleCalendarSyncService {
    static let shared = AppleCalendarSyncService()

    private let eventStore = EKEventStore()
    private let calendarTitle = "Savero & Soffie"
    private let syncTagPrefix = "[SS-SYNC:"
    private let syncTagSuffix = "]"

    private let enabledKey = "ss.appleCalendarSyncEnabled.v1"
    private let calendarIdKey = "ss.appleCalendarIdentifier.v1"
    private let lastSyncCountKey = "ss.appleCalendarLastCount.v1"
    private let lastSyncAtKey = "ss.appleCalendarLastAt.v1"

    var isSyncEnabled: Bool {
        didSet { UserDefaults.standard.set(isSyncEnabled, forKey: enabledKey) }
    }
    var isSyncing = false
    var authorizationStatus: EKAuthorizationStatus
    var lastSyncedCount: Int
    var lastSyncedAt: Date?
    var lastError: String?

    private var jakartaCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current
        return cal
    }

    private init() {
        let ud = UserDefaults.standard
        self.isSyncEnabled = ud.bool(forKey: enabledKey)
        self.authorizationStatus = EKEventStore.authorizationStatus(for: .event)
        self.lastSyncedCount = ud.integer(forKey: lastSyncCountKey)
        if let ts = ud.object(forKey: lastSyncAtKey) as? TimeInterval, ts > 0 {
            self.lastSyncedAt = Date(timeIntervalSince1970: ts)
        } else {
            self.lastSyncedAt = nil
        }
    }

    var isAuthorized: Bool {
        refreshAuthorizationStatus()
        return authorizationStatus == .fullAccess
    }

    var statusLabel: String {
        refreshAuthorizationStatus()
        if !isSyncEnabled {
            return AppStrings.t("Belum aktif", en: "Off")
        }
        if !isAuthorized {
            return AppStrings.t("Butuh izin", en: "Needs access")
        }
        if isSyncing {
            return AppStrings.t("Menyinkronkan...", en: "Syncing...")
        }
        return AppStrings.t("Tersinkron · \(lastSyncedCount)", en: "Synced · \(lastSyncedCount)")
    }

    func refreshAuthorizationStatus() {
        authorizationStatus = EKEventStore.authorizationStatus(for: .event)
    }

    func requestFullAccess() async -> Bool {
        refreshAuthorizationStatus()
        if isAuthorized { return true }
        do {
            let granted = try await eventStore.requestFullAccessToEvents()
            refreshAuthorizationStatus()
            if !granted {
                lastError = AppStrings.t(
                    "Izin Kalender belum diberikan. Aktifkan di Pengaturan iOS > Privasi > Kalender.",
                    en: "Calendar access was not granted. Enable it in iOS Settings > Privacy > Calendars."
                )
            } else {
                lastError = nil
            }
            return granted
        } catch {
            refreshAuthorizationStatus()
            lastError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func enableAndSync(
        shifts: [WorkShiftRecord],
        reminders: [CoupleReminderItem],
        moviePlan: MovieNightPlan?,
        chatEvents: [ChatMessageRecord],
        cycleRecords: [CycleRecord],
        cycleDailyLogs: [CycleDailyLog] = [],
        partnerDisplayName: String,
        todayYMD: String = JakartaDate.todayString()
    ) async -> Bool {
        let granted = await requestFullAccess()
        guard granted else { return false }
        isSyncEnabled = true
        return performSync(
            shifts: shifts,
            reminders: reminders,
            moviePlan: moviePlan,
            chatEvents: chatEvents,
            cycleRecords: cycleRecords,
            cycleDailyLogs: cycleDailyLogs,
            partnerDisplayName: partnerDisplayName,
            todayYMD: todayYMD
        )
    }

    func syncIfEnabled(
        shifts: [WorkShiftRecord],
        reminders: [CoupleReminderItem],
        moviePlan: MovieNightPlan?,
        chatEvents: [ChatMessageRecord],
        cycleRecords: [CycleRecord],
        cycleDailyLogs: [CycleDailyLog] = [],
        partnerDisplayName: String,
        todayYMD: String = JakartaDate.todayString()
    ) {
        guard isSyncEnabled else { return }
        guard isAuthorized else { return }
        _ = performSync(
            shifts: shifts,
            reminders: reminders,
            moviePlan: moviePlan,
            chatEvents: chatEvents,
            cycleRecords: cycleRecords,
            cycleDailyLogs: cycleDailyLogs,
            partnerDisplayName: partnerDisplayName,
            todayYMD: todayYMD
        )
    }

    func disableSync(clearManagedEvents: Bool) {
        isSyncEnabled = false
        lastError = nil
        guard clearManagedEvents, isAuthorized, let cal = findExistingDedicatedCalendar() else { return }
        let calRef = jakartaCalendar
        let start = calRef.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let end = calRef.date(byAdding: .day, value: 120, to: Date()) ?? Date()
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [cal])
        let existing = eventStore.events(matching: predicate)
        for ev in existing where extractSyncKey(from: ev.notes) != nil {
            try? eventStore.remove(ev, span: .thisEvent, commit: false)
        }
        try? eventStore.commit()
        lastSyncedCount = 0
        UserDefaults.standard.set(0, forKey: lastSyncCountKey)
    }

    // MARK: - Core Deterministic Sync

    private struct ManagedEventSpec {
        let syncKey: String
        let title: String
        let startDate: Date
        let endDate: Date
        let isAllDay: Bool
        let location: String?
        let notesBody: String?
        let alarmMinutesBefore: Int?
    }

    @discardableResult
    private func performSync(
        shifts: [WorkShiftRecord],
        reminders: [CoupleReminderItem],
        moviePlan: MovieNightPlan?,
        chatEvents: [ChatMessageRecord],
        cycleRecords: [CycleRecord],
        cycleDailyLogs: [CycleDailyLog],
        partnerDisplayName: String,
        todayYMD: String
    ) -> Bool {
        guard !isSyncing else { return true }
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }

        guard let calendar = resolveOrCreateDedicatedCalendar() else {
            lastError = AppStrings.t(
                "Tidak menemukan sumber kalender iOS yang bisa ditulis.",
                en: "No writable iOS calendar source found."
            )
            return false
        }

        let windowStartYMD = JakartaDate.offsetDays(-7, from: todayYMD)
        let windowEndYMD = JakartaDate.offsetDays(65, from: todayYMD)
        let windowStart = jakartaDate(ymd: windowStartYMD, hour: 0, minute: 0) ?? Date().addingTimeInterval(-7 * 86400)
        let windowEnd = jakartaDate(ymd: windowEndYMD, hour: 23, minute: 59) ?? Date().addingTimeInterval(65 * 86400)

        var desired: [String: ManagedEventSpec] = [:]

        // 1. Soffie's Work Shifts
        for shift in shifts where shift.profile == "Soffie" && shift.shiftDate >= windowStartYMD && shift.shiftDate <= windowEndYMD {
            let key = "shift:\(shift.shiftDate)"
            let isAllDay = shift.shiftCode == "libur" || shift.shiftCode == "lepas_jaga"
            let title = "\(partnerDisplayName) · \(shift.displayLabel)"
            var noteParts: [String] = []
            if let rot = shift.rotationLabel, !rot.isEmpty { noteParts.append("Stase: \(rot)") }
            if let n = shift.notes, !n.isEmpty { noteParts.append(n) }

            if isAllDay {
                guard let dayStart = jakartaDate(ymd: shift.shiftDate, hour: 0, minute: 0),
                      let dayEnd = jakartaDate(ymd: shift.shiftDate, hour: 23, minute: 59) else { continue }
                desired[key] = ManagedEventSpec(
                    syncKey: key,
                    title: title,
                    startDate: dayStart,
                    endDate: dayEnd,
                    isAllDay: true,
                    location: shift.rotationLabel,
                    notesBody: noteParts.isEmpty ? nil : noteParts.joined(separator: "\n"),
                    alarmMinutesBefore: nil
                )
            } else {
                let (defaultStart, defaultEnd) = defaultShiftWindow(for: shift.shiftCode)
                let startHM = parseHM(shift.startTime) ?? defaultStart
                let endHM = parseHM(shift.endTime) ?? defaultEnd
                guard let startDate = jakartaDate(ymd: shift.shiftDate, hour: startHM.0, minute: startHM.1) else { continue }
                let crossesMidnight = endHM.0 < startHM.0 || (endHM.0 == startHM.0 && endHM.1 <= startHM.1)
                let endYMD = crossesMidnight ? JakartaDate.offsetDays(1, from: shift.shiftDate) : shift.shiftDate
                guard let endDate = jakartaDate(ymd: endYMD, hour: endHM.0, minute: endHM.1), endDate > startDate else { continue }
                desired[key] = ManagedEventSpec(
                    syncKey: key,
                    title: title,
                    startDate: startDate,
                    endDate: endDate,
                    isAllDay: false,
                    location: shift.rotationLabel,
                    notesBody: noteParts.isEmpty ? nil : noteParts.joined(separator: "\n"),
                    alarmMinutesBefore: 60
                )
            }
        }

        // 2. Active Couple Reminders
        for rem in reminders where !rem.isDone {
            guard let startDate = ChatMessageRecord.parseISO(rem.fireAt),
                  startDate >= windowStart, startDate <= windowEnd else { continue }
            let key = "rem:\(rem.id)"
            desired[key] = ManagedEventSpec(
                syncKey: key,
                title: rem.title,
                startDate: startDate,
                endDate: startDate.addingTimeInterval(30 * 60),
                isAllDay: false,
                location: nil,
                notesBody: AppStrings.t("Pengingat untuk \(rem.targetProfile)", en: "Reminder for \(rem.targetProfile)"),
                alarmMinutesBefore: 15
            )
        }

        // 3. Movie Night Plan
        if let plan = moviePlan, plan.status != "cancelled" {
            let startDate: Date? = ChatMessageRecord.parseISO(plan.scheduledAt)
                ?? jakartaDate(ymd: String(plan.scheduledAt.prefix(10)), hour: 19, minute: 30)
            if let startDate, startDate >= windowStart, startDate <= windowEnd {
                let key = "movie:\(plan.id)"
                var notes: [String] = []
                if let snacks = plan.snacks, !snacks.isEmpty { notes.append("Camilan: \(snacks)") }
                if let drinks = plan.drinks, !drinks.isEmpty { notes.append("Minuman: \(drinks)") }
                desired[key] = ManagedEventSpec(
                    syncKey: key,
                    title: AppStrings.t("Nonton · \(plan.movieTitle)", en: "Movie Night · \(plan.movieTitle)"),
                    startDate: startDate,
                    endDate: startDate.addingTimeInterval(120 * 60),
                    isAllDay: false,
                    location: nil,
                    notesBody: notes.isEmpty ? nil : notes.joined(separator: "\n"),
                    alarmMinutesBefore: 30
                )
            }
        }

        // 4. Chat Events (message_kind == "event")
        for msg in chatEvents where msg.effectiveKind == "event" && !msg.isDeletedForEveryone {
            guard let ev = msg.eventJson,
                  let startDate = ChatMessageRecord.parseISO(ev.startsAt),
                  startDate >= windowStart, startDate <= windowEnd else { continue }
            let endDate = ev.endsAt.flatMap(ChatMessageRecord.parseISO) ?? startDate.addingTimeInterval(90 * 60)
            let safeEnd = endDate > startDate ? endDate : startDate.addingTimeInterval(60 * 60)
            let key = "chatevt:\(msg.id)"
            desired[key] = ManagedEventSpec(
                syncKey: key,
                title: ev.title,
                startDate: startDate,
                endDate: safeEnd,
                isAllDay: false,
                location: ev.location,
                notesBody: ev.description,
                alarmMinutesBefore: ev.reminderMinutes ?? 30
            )
        }

        // 5. Predicted Menstrual Cycle (Bayesian + Biomarker + Shift-Aware H-0 window + H-2 prep note)
        if let forecast = CyclePredictionEngine.forecast(
            from: cycleRecords,
            dailyLogs: cycleDailyLogs,
            workShifts: shifts,
            todayYMD: todayYMD
        ), !forecast.isLikelySkippedLog {
            if forecast.nextPeriodStartYMD >= windowStartYMD && forecast.nextPeriodStartYMD <= windowEndYMD,
               let startDate = jakartaDate(ymd: forecast.nextPeriodStartYMD, hour: 0, minute: 0),
               let endDate = jakartaDate(ymd: forecast.nextPeriodEndYMD, hour: 23, minute: 59) {
                let key = "cycle:\(forecast.nextPeriodStartYMD)"
                desired[key] = ManagedEventSpec(
                    syncKey: key,
                    title: AppStrings.t("Perkiraan Haid \(partnerDisplayName)", en: "\(partnerDisplayName)'s Predicted Period"),
                    startDate: startDate,
                    endDate: max(startDate, endDate),
                    isAllDay: true,
                    location: nil,
                    notesBody: AppStrings.t(
                        "Estimasi siklus \(String(format: "%.1f", forecast.weightedCycleLength)) hari · Akurasi \(forecast.confidencePercent)%",
                        en: "Estimated \(String(format: "%.1f", forecast.weightedCycleLength))-day cycle · \(forecast.confidencePercent)% confidence"
                    ),
                    alarmMinutesBefore: nil
                )
            }

            let h2YMD = JakartaDate.offsetDays(-2, from: forecast.nextPeriodStartYMD)
            if h2YMD >= windowStartYMD && h2YMD <= windowEndYMD,
               let h2Start = jakartaDate(ymd: h2YMD, hour: 9, minute: 0) {
                let key = "cycle-prep:\(h2YMD)"
                desired[key] = ManagedEventSpec(
                    syncKey: key,
                    title: AppStrings.t("Persiapan H-2 Siklus \(partnerDisplayName)", en: "2 Days Before \(partnerDisplayName)'s Cycle"),
                    startDate: h2Start,
                    endDate: h2Start.addingTimeInterval(30 * 60),
                    isAllDay: false,
                    location: nil,
                    notesBody: AppStrings.t(
                        "Siapkan minuman hangat, kompres, dan perhatian ekstra untuk \(partnerDisplayName).",
                        en: "Keep warm drinks and extra care ready for \(partnerDisplayName)."
                    ),
                    alarmMinutesBefore: 0
                )
            }
        }

        // Fetch existing events in our dedicated calendar within window
        let predicate = eventStore.predicateForEvents(withStart: windowStart, end: windowEnd, calendars: [calendar])
        let existingEvents = eventStore.events(matching: predicate)

        var existingByKey: [String: EKEvent] = [:]
        var duplicateEvents: [EKEvent] = []
        for ev in existingEvents {
            guard let key = extractSyncKey(from: ev.notes) else { continue }
            if existingByKey[key] == nil {
                existingByKey[key] = ev
            } else {
                duplicateEvents.append(ev)
            }
        }

        var didMutate = false

        // Remove any accidental duplicates
        for dup in duplicateEvents {
            try? eventStore.remove(dup, span: .thisEvent, commit: false)
            didMutate = true
        }

        // Remove obsolete managed events no longer in desired set
        for (key, ev) in existingByKey where desired[key] == nil {
            try? eventStore.remove(ev, span: .thisEvent, commit: false)
            didMutate = true
        }

        // Upsert all desired specs
        for (key, spec) in desired {
            let fullNotes = buildTaggedNotes(body: spec.notesBody, syncKey: key)
            if let existing = existingByKey[key] {
                if needsUpdate(existing: existing, spec: spec, fullNotes: fullNotes) {
                    apply(spec: spec, fullNotes: fullNotes, to: existing, calendar: calendar)
                    try? eventStore.save(existing, span: .thisEvent, commit: false)
                    didMutate = true
                }
            } else {
                let fresh = EKEvent(eventStore: eventStore)
                apply(spec: spec, fullNotes: fullNotes, to: fresh, calendar: calendar)
                try? eventStore.save(fresh, span: .thisEvent, commit: false)
                didMutate = true
            }
        }

        do {
            if didMutate {
                try eventStore.commit()
            }
            let now = Date()
            lastSyncedCount = desired.count
            lastSyncedAt = now
            UserDefaults.standard.set(desired.count, forKey: lastSyncCountKey)
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastSyncAtKey)
            return true
        } catch {
            eventStore.reset()
            lastError = error.localizedDescription
            return false
        }
    }

    // MARK: - Helpers

    private func findExistingDedicatedCalendar() -> EKCalendar? {
        if let savedId = UserDefaults.standard.string(forKey: calendarIdKey),
           let cal = eventStore.calendar(withIdentifier: savedId),
           cal.allowsContentModifications {
            return cal
        }
        if let byTitle = eventStore.calendars(for: .event).first(where: {
            $0.title == calendarTitle && $0.allowsContentModifications
        }) {
            UserDefaults.standard.set(byTitle.calendarIdentifier, forKey: calendarIdKey)
            return byTitle
        }
        return nil
    }

    private func resolveOrCreateDedicatedCalendar() -> EKCalendar? {
        if let existing = findExistingDedicatedCalendar() {
            return existing
        }
        let cal = EKCalendar(for: .event, eventStore: eventStore)
        cal.title = calendarTitle
        cal.cgColor = UIColor(red: 0.90, green: 0.36, blue: 0.50, alpha: 1.0).cgColor

        let preferredSource: EKSource? = {
            if let def = eventStore.defaultCalendarForNewEvents?.source {
                return def
            }
            if let icloud = eventStore.sources.first(where: { $0.sourceType == .calDAV }) {
                return icloud
            }
            if let local = eventStore.sources.first(where: { $0.sourceType == .local }) {
                return local
            }
            return eventStore.sources.first
        }()

        guard let source = preferredSource else { return nil }
        cal.source = source
        do {
            try eventStore.saveCalendar(cal, commit: true)
            UserDefaults.standard.set(cal.calendarIdentifier, forKey: calendarIdKey)
            return cal
        } catch {
            // Fallback to default calendar if custom calendar creation is restricted (e.g. Exchange-only default)
            return eventStore.defaultCalendarForNewEvents
        }
    }

    private func buildTaggedNotes(body: String?, syncKey: String) -> String {
        let tag = "\(syncTagPrefix)\(syncKey)\(syncTagSuffix)"
        guard let body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return tag
        }
        return "\(body.trimmingCharacters(in: .whitespacesAndNewlines))\n\n\(tag)"
    }

    private func extractSyncKey(from notes: String?) -> String? {
        guard let notes,
              let startRange = notes.range(of: syncTagPrefix),
              let endRange = notes.range(of: syncTagSuffix, range: startRange.upperBound..<notes.endIndex) else {
            return nil
        }
        return String(notes[startRange.upperBound..<endRange.lowerBound])
    }

    private func needsUpdate(existing: EKEvent, spec: ManagedEventSpec, fullNotes: String) -> Bool {
        if existing.title != spec.title { return true }
        if existing.isAllDay != spec.isAllDay { return true }
        if (existing.location ?? "") != (spec.location ?? "") { return true }
        if (existing.notes ?? "") != fullNotes { return true }
        if abs(existing.startDate.timeIntervalSince(spec.startDate)) > 60 { return true }
        if abs(existing.endDate.timeIntervalSince(spec.endDate)) > 60 { return true }
        let existingAlarmOffset = existing.alarms?.first?.relativeOffset
        let desiredAlarmOffset = spec.alarmMinutesBefore.map { TimeInterval(-$0 * 60) }
        if existingAlarmOffset != desiredAlarmOffset { return true }
        return false
    }

    private func apply(spec: ManagedEventSpec, fullNotes: String, to event: EKEvent, calendar: EKCalendar) {
        event.calendar = calendar
        event.title = spec.title
        event.isAllDay = spec.isAllDay
        event.startDate = spec.startDate
        event.endDate = spec.endDate
        event.location = spec.location
        event.notes = fullNotes
        if let mins = spec.alarmMinutesBefore {
            event.alarms = [EKAlarm(relativeOffset: TimeInterval(-mins * 60))]
        } else {
            event.alarms = nil
        }
    }

    private func defaultShiftWindow(for code: String) -> ((Int, Int), (Int, Int)) {
        switch code {
        case "pagi": return ((7, 0), (14, 0))
        case "siang": return ((14, 0), (21, 0))
        case "malam": return ((21, 0), (7, 0))
        default: return ((8, 0), (15, 0))
        }
    }

    private func parseHM(_ raw: String?) -> (Int, Int)? {
        guard let raw else { return nil }
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".", with: ":")
            .split(separator: ":")
        guard parts.count >= 2,
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return (h, m)
    }

    private func jakartaDate(ymd: String, hour: Int, minute: Int) -> Date? {
        let parts = ymd.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var comps = DateComponents()
        comps.timeZone = TimeZone(identifier: "Asia/Jakarta")
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return jakartaCalendar.date(from: comps)
    }
}
