import Foundation
import UserNotifications

// MARK: - Zero-Cost Native iOS Local Notification Scheduler (Couple Reminders, Soffie Shifts & H-2 Cycle Care)

@MainActor
enum LocalReminderScheduler {
    private static let managedPrefixes = ["mimo-rem-", "mimo-shift-", "mimo-cycle-"]

    static func syncAll(
        reminders: [CoupleReminderItem],
        shifts: [WorkShiftRecord],
        cycleRecords: [CycleRecord],
        cycleDailyLogs: [CycleDailyLog] = [],
        partnerDisplayName: String,
        todayYMD: String = JakartaDate.todayString()
    ) {
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            var authorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            if settings.authorizationStatus == .notDetermined {
                authorized = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            }
            guard authorized else { return }

            // Clear previously scheduled Mimo notifications to avoid duplicates
            let pending = await center.pendingNotificationRequests()
            let staleIds = pending
                .map(\.identifier)
                .filter { id in managedPrefixes.contains(where: { id.hasPrefix($0) }) }
            if !staleIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: staleIds)
            }

            let now = Date()
            var jakartaCal = Calendar(identifier: .gregorian)
            jakartaCal.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .current

            // 1. Couple Reminders
            for rem in reminders where !rem.isDone {
                guard let fireDate = ChatMessageRecord.parseISO(rem.fireAt), fireDate > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Mimo · \(rem.targetProfile)"
                content.body = rem.title
                content.sound = .default

                let repeats = rem.repeatRule == "daily" || rem.repeatRule == "weekly"
                let comps: DateComponents = {
                    switch rem.repeatRule {
                    case "daily":
                        return jakartaCal.dateComponents([.hour, .minute], from: fireDate)
                    case "weekly":
                        return jakartaCal.dateComponents([.weekday, .hour, .minute], from: fireDate)
                    default:
                        return jakartaCal.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                    }
                }()
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: repeats)
                try? await center.add(UNNotificationRequest(identifier: "mimo-rem-\(rem.id)", content: content, trigger: trigger))
            }

            // 2. Upcoming Soffie Work Shifts (next 7 days, 1 hour before duty!)
            let soffieUpcoming = shifts
                .filter { $0.profile == "Soffie" && $0.shiftDate >= todayYMD }
                .prefix(7)
            for shift in soffieUpcoming {
                guard let baseDate = JakartaDate.parse(shift.shiftDate) else { continue }
                let alertHM: (Int, Int)? = {
                    switch shift.shiftCode {
                    case "pagi": return (6, 0)
                    case "siang": return (12, 30)
                    case "malam": return (19, 30)
                    case "libur": return (9, 0)
                    default: return nil
                    }
                }()
                guard let (hour, minute) = alertHM else { continue }
                var comps = jakartaCal.dateComponents([.year, .month, .day], from: baseDate)
                comps.hour = hour
                comps.minute = minute
                guard let fireDate = jakartaCal.date(from: comps), fireDate > now else { continue }

                let content = UNMutableNotificationContent()
                content.title = AppStrings.t("Jadwal \(partnerDisplayName)", en: "\(partnerDisplayName)'s Shift")
                let unitSuffix = shift.rotationLabel.map { " · \($0)" } ?? ""
                content.body = shift.shiftCode == "libur"
                    ? AppStrings.t("\(partnerDisplayName) libur hari ini", en: "\(partnerDisplayName) is off today")
                    : "\(shift.displayLabel)\(shift.startTime.map { " (\($0))" } ?? "")\(unitSuffix)"
                content.sound = .default

                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: "mimo-shift-\(shift.shiftDate)", content: content, trigger: trigger))
            }

            // 3. Deterministic H-2 Menstrual Care Reminder (Bayesian + Biomarker + Shift-Aware, 0 AI tokens!)
            if let forecast = CyclePredictionEngine.forecast(
                from: cycleRecords,
                dailyLogs: cycleDailyLogs,
                workShifts: shifts,
                todayYMD: todayYMD
            ), !forecast.isLikelySkippedLog {
                let h2YMD = JakartaDate.offsetDays(-2, from: forecast.nextPeriodStartYMD)
                if let h2Date = JakartaDate.parse(h2YMD) {
                    var comps = jakartaCal.dateComponents([.year, .month, .day], from: h2Date)
                    comps.hour = 9
                    comps.minute = 0
                    if let fireDate = jakartaCal.date(from: comps), fireDate > now {
                        let content = UNMutableNotificationContent()
                        content.title = AppStrings.t("Pengingat Siklus", en: "Cycle Reminder")
                        content.body = AppStrings.t(
                            "Perkiraan haid \(partnerDisplayName) 2 hari lagi (\(JakartaDate.formatDisplay(forecast.nextPeriodStartYMD)))",
                            en: "\(partnerDisplayName)'s period is estimated in 2 days (\(JakartaDate.formatDisplay(forecast.nextPeriodStartYMD)))"
                        )
                        content.sound = .default
                        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                        try? await center.add(UNNotificationRequest(identifier: "mimo-cycle-h2-\(forecast.nextPeriodStartYMD)", content: content, trigger: trigger))
                    }
                }
            }
        }
    }
}
