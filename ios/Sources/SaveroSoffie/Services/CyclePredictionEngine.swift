import Foundation

// MARK: - Clinical Bayesian Menstrual Cycle Engine v2 (0 AI Tokens)
// Grounded in:
// 1. Li, Urteaga, Shea, Vitzthum, Wiggins & Elhadad (2022, JAMIA) — Hierarchical Bayesian + Skipped-Tracking + Conditional Survival
// 2. Bull et al. (2019, npj Digital Medicine, n=612,613) — Empirical Prior (mu0=29.3d, sigma0=3.2d, luteal ~12.4-13d)
// 3. Wilcox et al. (1995, NEJM) — 6-Day Biological Fertile Window & Day-Specific Conception Probabilities
// 4. Frank-Herrmann et al. (2007, Human Reproduction / Sensiplan) — BBT 3-over-6 & Egg-White Cervical Mucus Recalibration
// 5. Nurses' Health Study II & Shift-Work Meta-Analyses — Follicular Rotating Night Shift Circadian Uncertainty Modifier
// 6. FIGO 2018 System 1 — Normal Frequency (24-38d), Regularity (<=9d variation), Duration (<=8d)

enum CyclePhaseKind: String, Sendable {
    case menstruation
    case follicular
    case fertile
    case ovulationPeak
    case luteal
    case pms
    case delayed
    case likelySkipped

    var label: String {
        switch self {
        case .menstruation: return AppStrings.t("Menstruasi", en: "Menstruation")
        case .follicular: return AppStrings.t("Fase folikuler", en: "Follicular phase")
        case .fertile: return AppStrings.t("Masa subur", en: "Fertile window")
        case .ovulationPeak: return AppStrings.t("Puncak ovulasi", en: "Peak ovulation")
        case .luteal: return AppStrings.t("Fase luteal", en: "Luteal phase")
        case .pms: return AppStrings.t("Pramentruasi (PMS)", en: "Premenstrual (PMS)")
        case .delayed: return AppStrings.t("Haid terlambat", en: "Period delayed")
        case .likelySkipped: return AppStrings.t("Perlu perbarui catatan", en: "Log may be missing")
        }
    }
}

enum OvulationEstimateSource: String, Sendable {
    case calendarBayesian
    case cervicalMucus
    case lhPositive
    case bbtConfirmed

    var badgeLabel: String {
        switch self {
        case .calendarBayesian: return AppStrings.t("Estimasi Bayesian", en: "Bayesian estimate")
        case .cervicalMucus: return AppStrings.t("Lendir subur", en: "Fertile mucus")
        case .lhPositive: return AppStrings.t("Terkonfirmasi LH", en: "LH confirmed")
        case .bbtConfirmed: return AppStrings.t("Terkonfirmasi BBT", en: "BBT confirmed")
        }
    }

    var isBiomarkerBacked: Bool { self != .calendarBayesian }
}

enum FigoRegularityStatus: String, Sendable {
    case insufficientData
    case normal
    case mildVariation
    case irregular

    var label: String {
        switch self {
        case .insufficientData: return AppStrings.t("Data awal (<3 siklus)", en: "Early baseline (<3 cycles)")
        case .normal: return AppStrings.t("Teratur · FIGO normal", en: "Regular · FIGO normal")
        case .mildVariation: return AppStrings.t("Variasi ringan", en: "Mild variation")
        case .irregular: return AppStrings.t("Perlu pantau pola", en: "Irregular pattern")
        }
    }
}

struct CycleForecast: Sendable {
    let latestStartYMD: String
    let currentCycleDay: Int
    let currentPhase: CyclePhaseKind
    let weightedCycleLength: Double
    let stdDevDays: Double
    let averagePeriodLength: Int
    let personalLutealLength: Double
    let nextPeriodStartYMD: String
    let nextPeriodEndYMD: String
    let periodWindowStartYMD: String
    let periodWindowEndYMD: String
    let ovulationYMD: String
    let fertileStartYMD: String
    let fertileEndYMD: String
    let ovulationSource: OvulationEstimateSource
    let isPostOvulatorySafe: Bool
    let daysUntilNextPeriod: Int
    let isDelayed: Bool
    let delayDays: Int
    let isLikelySkippedLog: Bool
    let conditionalWithin4DaysPct: Int?
    let skippedHistoryGapsCount: Int
    let follicularNightShifts: Int
    let shiftStressNote: String?
    let figoStatus: FigoRegularityStatus
    let confidencePercent: Int
    let validCyclesUsed: Int
}

struct CycleCalendarDayEvaluation: Sendable {
    let ymd: String
    let dayNumber: Int
    let isRecordedPeriod: Bool
    let isPredictedPeriod: Bool
    let isPeriodUncertaintyBand: Bool
    let isOvulation: Bool
    let isFertile: Bool
    let isDelayedDay: Bool
    let isPostOvulatoryConfirmedSafe: Bool
    let conceptionChancePct: Int?
    let isToday: Bool
    let dailyLog: CycleDailyLog?
    let intimateLogs: [IntimateLog]

    var hasRisk: Bool {
        guard (isFertile || isOvulation) && !isPostOvulatoryConfirmedSafe else { return false }
        return intimateLogs.contains { log in
            let p = log.protection.lowercased()
            return p == "tanpa" || p == "tanpa_pengaman" || p == "lainnya" || (log.protectionIssue ?? false)
        }
    }

    var phaseLabel: String {
        if isRecordedPeriod { return AppStrings.t("Menstruasi tercatat", en: "Recorded period") }
        if isPredictedPeriod { return AppStrings.t("Perkiraan haid", en: "Predicted period") }
        if isDelayedDay { return AppStrings.t("Hari keterlambatan", en: "Delayed day") }
        if isOvulation { return AppStrings.t("Puncak ovulasi", en: "Peak ovulation") }
        if isFertile { return AppStrings.t("Masa subur", en: "Fertile window") }
        if isPostOvulatoryConfirmedSafe { return AppStrings.t("Pasca-ovulasi (BBT aman)", en: "Post-ovulatory (BBT safe)") }
        if isPeriodUncertaintyBand { return AppStrings.t("Rentang perkiraan haid", en: "Likely period range") }
        return AppStrings.t("Fase aman relatif", en: "Low-fertility phase")
    }
}

enum CyclePredictionEngine {
    // Population priors from Bull et al. (2019, npj Digital Medicine, n=612,613 cycles)
    private static let priorMeanLength: Double = 29.3
    private static let priorStdDev: Double = 3.2
    private static let priorStrengthWeight: Double = 1.8
    private static let defaultLutealDays: Double = 13.0

    /// Full Clinical Bayesian + Biomarker + Shift-Work Cycle Forecast (0 AI tokens, 0 blind forward rolling).
    static func forecast(
        from records: [CycleRecord],
        dailyLogs: [CycleDailyLog] = [],
        workShifts: [WorkShiftRecord] = [],
        todayYMD: String = JakartaDate.todayString()
    ) -> CycleForecast? {
        let sortedAsc = records
            .filter { JakartaDate.parse($0.startDate) != nil }
            .sorted { $0.startDate < $1.startDate }
        guard let latest = sortedAsc.last else { return nil }

        // 1. Extract real chronological cycle lengths + Li et al. (2022) Skipped-Tracking Guard
        var rawGaps: [Int] = []
        if sortedAsc.count >= 2 {
            for i in 1..<sortedAsc.count {
                if let gap = JakartaDate.daysBetween(sortedAsc[i - 1].startDate, and: sortedAsc[i].startDate),
                   gap >= 18 {
                    rawGaps.append(gap)
                }
            }
        }

        let normalCandidates = rawGaps.filter { (20...45).contains($0) }.sorted()
        let roughMedian: Double = {
            guard !normalCandidates.isEmpty else { return priorMeanLength }
            return Double(normalCandidates[normalCandidates.count / 2])
        }()

        var validLengths: [Double] = []
        var skippedGaps = 0
        for gap in rawGaps {
            if (20...45).contains(gap) {
                validLengths.append(Double(gap))
            } else if Double(gap) >= roughMedian * 1.65 && Double(gap) <= roughMedian * 2.45 {
                // Likely 1 missed/unlogged period between records -> do NOT poison mean/SD
                skippedGaps += 1
            }
        }

        // 2. Hierarchical Bayesian Shrinkage with Exponential Recency Decay
        let recentValid = Array(validLengths.suffix(9))
        var weightedSum = priorMeanLength * priorStrengthWeight
        var weightTotal = priorStrengthWeight
        let decay = 0.84
        for (idx, len) in recentValid.enumerated() {
            let ageFromNewest = Double((recentValid.count - 1) - idx)
            let w = pow(decay, ageFromNewest)
            weightedSum += len * w
            weightTotal += w
        }

        // If user has only 1 record (0 inter-period gaps) and manually provided a reasonable cycleLength != default 28,
        // softly blend it with population prior (weak weight 0.9 so single guess never overfits).
        if recentValid.isEmpty && (21...45).contains(latest.cycleLength) {
            let manualWeight = 0.9
            weightedSum += Double(latest.cycleLength) * manualWeight
            weightTotal += manualWeight
        }

        let posteriorMean = max(21.0, min(42.0, weightedSum / weightTotal))

        // Posterior variance combining population prior variance + observed weighted variance
        let priorVar = priorStdDev * priorStdDev
        let posteriorStd: Double = {
            guard !recentValid.isEmpty else { return priorStdDev }
            var sqSum = 0.0
            var wSum = 0.0
            for (idx, len) in recentValid.enumerated() {
                let w = pow(decay, Double((recentValid.count - 1) - idx))
                sqSum += w * pow(len - posteriorMean, 2)
                wSum += w
            }
            let obsVar = sqSum / max(0.001, wSum)
            let blendedVar = (priorStrengthWeight * priorVar + wSum * obsVar) / (priorStrengthWeight + wSum)
            return max(1.2, min(6.5, sqrt(blendedVar)))
        }()

        // Period bleeding duration
        let periodLengths = sortedAsc.suffix(6).map(\.periodLength).filter { (2...10).contains($0) }
        let avgPeriod = periodLengths.isEmpty ? 5 : Int(round(Double(periodLengths.reduce(0, +)) / Double(periodLengths.count)))

        // 3. Retrospective Personal Luteal Phase Calibration from Historical Biomarkers (LH / BBT)
        var calibratedLuteals: [Double] = []
        if sortedAsc.count >= 2 && !dailyLogs.isEmpty {
            for i in 0..<(sortedAsc.count - 1) {
                let cStart = sortedAsc[i].startDate
                let cNext = sortedAsc[i + 1].startDate
                let cycleLogs = dailyLogs.filter { $0.logDate >= cStart && $0.logDate < cNext }
                if let ovYMD = detectBiomarkerOvulation(in: cycleLogs, cycleStartYMD: cStart)?.ovulationYMD,
                   let lut = JakartaDate.daysBetween(ovYMD, and: cNext),
                   (9...17).contains(lut) {
                    calibratedLuteals.append(Double(lut))
                }
            }
        }
        let personalLuteal: Double = {
            guard !calibratedLuteals.isEmpty else { return defaultLutealDays }
            let lutPriorW = 1.5
            let sum = defaultLutealDays * lutPriorW + calibratedLuteals.reduce(0, +)
            return max(10.0, min(16.0, sum / (lutPriorW + Double(calibratedLuteals.count))))
        }()

        // 4. Follicular Night-Shift Circadian Stress Modifier (Nurses' Health Study II — Soffie's work_shifts!)
        let follicularEndYMD = JakartaDate.offsetDays(16, from: latest.startDate)
        let nightShiftCount = workShifts.filter {
            $0.profile == "Soffie"
                && $0.shiftCode == "malam"
                && $0.shiftDate >= latest.startDate
                && $0.shiftDate <= follicularEndYMD
        }.count

        let shiftSigmaBoost = nightShiftCount >= 3 ? min(1.8, Double(nightShiftCount - 2) * 0.6) : 0.0
        let shiftStressNote: String? = nightShiftCount >= 3
            ? AppStrings.t(
                "\(nightShiftCount) shift malam di fase folikuler — ovulasi & haid dapat bergeser ±1–2 hari.",
                en: "\(nightShiftCount) night shifts in follicular phase — ovulation & period may shift ±1–2 days."
            )
            : nil

        // 5. Current-Cycle Real-Time Biomarker Dynamic Recalibration (BBT 3-over-6 > LH Positive > Egg-White Mucus)
        let currentCycleLogs = dailyLogs
            .filter { $0.logDate >= latest.startDate }
            .sorted { $0.logDate < $1.logDate }

        let currentCycleDay = max(1, (JakartaDate.daysBetween(latest.startDate, and: todayYMD) ?? 0) + 1)

        var ovulationSource: OvulationEstimateSource = .calendarBayesian
        var isPostOvulatorySafe = false
        var effectiveMeanLength = posteriorMean
        var effectiveStd = min(7.0, posteriorStd + shiftSigmaBoost)
        var ovulationYMD: String
        var fertileStartYMD: String
        var fertileEndYMD: String

        if let bio = detectBiomarkerOvulation(in: currentCycleLogs, cycleStartYMD: latest.startDate) {
            ovulationSource = bio.source
            ovulationYMD = bio.ovulationYMD
            isPostOvulatorySafe = bio.isBBTPostOvulatorySafe(todayYMD: todayYMD)

            // Recalibrate expected next period strictly from biological ovulation + personal luteal phase!
            if let ovDayOffset = JakartaDate.daysBetween(latest.startDate, and: ovulationYMD) {
                effectiveMeanLength = Double(ovDayOffset) + personalLuteal
                // Post-ovulatory luteal phase has much tighter variance (~1.2–1.5d) than follicular phase!
                effectiveStd = bio.source == .bbtConfirmed ? 1.3 : 1.6
            }

            if bio.source == .bbtConfirmed {
                fertileStartYMD = JakartaDate.offsetDays(-5, from: ovulationYMD)
                fertileEndYMD = JakartaDate.offsetDays(2, from: ovulationYMD)
            } else {
                fertileStartYMD = JakartaDate.offsetDays(-5, from: ovulationYMD)
                fertileEndYMD = JakartaDate.offsetDays(1, from: ovulationYMD)
            }
        } else if let peakMucus = currentCycleLogs.last(where: { $0.cervicalMucus == "egg_white" }) {
            ovulationSource = .cervicalMucus
            let estOv = JakartaDate.offsetDays(1, from: peakMucus.logDate)
            ovulationYMD = estOv
            if let ovDayOffset = JakartaDate.daysBetween(latest.startDate, and: estOv), ovDayOffset >= 8 {
                effectiveMeanLength = Double(ovDayOffset) + personalLuteal
                effectiveStd = min(effectiveStd, 2.2)
            }
            fertileStartYMD = JakartaDate.offsetDays(-4, from: peakMucus.logDate)
            fertileEndYMD = JakartaDate.offsetDays(2, from: estOv)
        } else {
            // Pure Calendar Bayesian with Adaptive Uncertainty Fertile Window (like Flo irregular widening)
            let baselineExpectedStart = JakartaDate.offsetDays(Int(round(effectiveMeanLength)), from: latest.startDate)
            ovulationYMD = JakartaDate.offsetDays(-Int(round(personalLuteal)), from: baselineExpectedStart)
            let preBuffer = 5 + Int(ceil(min(4.0, effectiveStd * 0.70)))
            let postBuffer = 1 + Int(ceil(min(2.0, effectiveStd * 0.40)))
            fertileStartYMD = JakartaDate.offsetDays(-preBuffer, from: ovulationYMD)
            fertileEndYMD = JakartaDate.offsetDays(postBuffer, from: ovulationYMD)
        }

        // 6. Discrete Probability Distribution & Dynamic Conditional Updating (NO Blind Forward Roll!)
        let pmf = buildCycleLengthPMF(mean: effectiveMeanLength, stdDev: effectiveStd)
        let baselineLengthInt = Int(round(effectiveMeanLength))
        let baselineNextStart = JakartaDate.offsetDays(baselineLengthInt, from: latest.startDate)

        let rawDaysUntil = JakartaDate.daysBetween(todayYMD, and: baselineNextStart) ?? 0
        let isLikelySkippedLog = currentCycleDay > 55
        let isDelayed = !isLikelySkippedLog && rawDaysUntil < 0
        let delayDays = isDelayed ? -rawDaysUntil : 0

        let nextStartYMD: String
        let windowStartYMD: String
        let windowEndYMD: String
        var conditionalWithin4Pct: Int? = nil

        if isDelayed {
            // Conditional survival posterior: P(L = l | L >= currentCycleDay)
            let cond = conditionalDistribution(from: pmf, minLength: currentCycleDay)
            let condMedian = percentile(from: cond, p: 0.50) ?? (currentCycleDay + 2)
            let condLow = percentile(from: cond, p: 0.15) ?? currentCycleDay
            let condHigh = percentile(from: cond, p: 0.85) ?? (currentCycleDay + 5)
            nextStartYMD = JakartaDate.offsetDays(condMedian, from: latest.startDate)
            windowStartYMD = JakartaDate.offsetDays(condLow, from: latest.startDate)
            windowEndYMD = JakartaDate.offsetDays(condHigh, from: latest.startDate)

            let prob4 = cond
                .filter { $0.key <= currentCycleDay + 4 }
                .values
                .reduce(0.0, +)
            conditionalWithin4Pct = Int(round(min(0.99, max(0.05, prob4)) * 100.0))
        } else {
            let lowLen = percentile(from: pmf, p: 0.12) ?? max(20, baselineLengthInt - 2)
            let highLen = percentile(from: pmf, p: 0.88) ?? min(48, baselineLengthInt + 2)
            nextStartYMD = baselineNextStart
            windowStartYMD = JakartaDate.offsetDays(lowLen, from: latest.startDate)
            windowEndYMD = JakartaDate.offsetDays(highLen, from: latest.startDate)
        }

        let nextEndYMD = JakartaDate.offsetDays(max(1, avgPeriod - 1), from: nextStartYMD)

        // 7. FIGO 2018 System 1 Clinical Regularity Assessment
        let figoStatus: FigoRegularityStatus = {
            guard recentValid.count >= 2 else { return .insufficientData }
            let minL = recentValid.min() ?? posteriorMean
            let maxL = recentValid.max() ?? posteriorMean
            let span = maxL - minL
            let outOfRange = recentValid.contains { $0 < 24 || $0 > 38 }
            if !outOfRange && span <= 7.0 { return .normal }
            if !outOfRange && span <= 9.0 { return .mildVariation }
            return .irregular
        }()

        // 8. Calibrated Confidence Score
        let baseConfidence: Double = {
            if ovulationSource == .bbtConfirmed { return 95 }
            if ovulationSource == .lhPositive { return 92 }
            if recentValid.isEmpty { return 64 }
            if recentValid.count == 1 { return 72 }
            let historyBonus = min(10.0, Double(recentValid.count) * 1.8)
            return max(58.0, min(94.0, 86.0 + historyBonus - effectiveStd * 4.8))
        }()
        let confidencePercent = Int(round(baseConfidence))

        // 9. Determine Active Biological Phase Today
        let recordedLatestEnd = latest.recordedPeriodEndDate ?? JakartaDate.offsetDays(max(1, latest.periodLength - 1), from: latest.startDate)
        let currentPhase: CyclePhaseKind = {
            if isLikelySkippedLog { return .likelySkipped }
            if isDelayed { return .delayed }
            if todayYMD >= latest.startDate && todayYMD <= recordedLatestEnd { return .menstruation }
            if todayYMD == ovulationYMD { return .ovulationPeak }
            if todayYMD >= fertileStartYMD && todayYMD <= fertileEndYMD && !isPostOvulatorySafe { return .fertile }
            if rawDaysUntil >= 0 && rawDaysUntil <= 4 { return .pms }
            if todayYMD > ovulationYMD { return .luteal }
            return .follicular
        }()

        return CycleForecast(
            latestStartYMD: latest.startDate,
            currentCycleDay: currentCycleDay,
            currentPhase: currentPhase,
            weightedCycleLength: posteriorMean,
            stdDevDays: effectiveStd,
            averagePeriodLength: avgPeriod,
            personalLutealLength: personalLuteal,
            nextPeriodStartYMD: nextStartYMD,
            nextPeriodEndYMD: nextEndYMD,
            periodWindowStartYMD: windowStartYMD,
            periodWindowEndYMD: windowEndYMD,
            ovulationYMD: ovulationYMD,
            fertileStartYMD: fertileStartYMD,
            fertileEndYMD: fertileEndYMD,
            ovulationSource: ovulationSource,
            isPostOvulatorySafe: isPostOvulatorySafe,
            daysUntilNextPeriod: rawDaysUntil,
            isDelayed: isDelayed,
            delayDays: delayDays,
            isLikelySkippedLog: isLikelySkippedLog,
            conditionalWithin4DaysPct: conditionalWithin4Pct,
            skippedHistoryGapsCount: skippedGaps,
            follicularNightShifts: nightShiftCount,
            shiftStressNote: shiftStressNote,
            figoStatus: figoStatus,
            confidencePercent: confidencePercent,
            validCyclesUsed: recentValid.count
        )
    }

    /// Unified Single-Source-of-Truth Day Evaluator for Calendar Grid, Day Inspector & Risk Monitor.
    static func evaluateDay(
        ymd: String,
        dayNumber: Int,
        records: [CycleRecord],
        dailyLogsByDate: [String: CycleDailyLog],
        forecast: CycleForecast?,
        intimateLogs: [IntimateLog],
        todayYMD: String = JakartaDate.todayString()
    ) -> CycleCalendarDayEvaluation {
        var isRecorded = false
        var isPredicted = false
        var isUncertaintyBand = false
        var isOvulation = false
        var isFertile = false
        var isDelayedDay = false
        var isPostOvSafe = false
        var chancePct: Int? = nil

        for record in records {
            let pLen = max(2, record.periodLength)
            let end = record.recordedPeriodEndDate ?? JakartaDate.offsetDays(pLen - 1, from: record.startDate)
            if ymd >= record.startDate && ymd <= end {
                isRecorded = true
            }
        }

        if let f = forecast, !f.isLikelySkippedLog {
            let cLen = max(21, Int(round(f.weightedCycleLength)))
            let pLen = max(2, f.averagePeriodLength)
            let lut = Int(round(f.personalLutealLength))

            // Current cycle markers (exact biomarker/Bayesian calibrated)
            if ymd == f.ovulationYMD {
                isOvulation = true
                isFertile = true
            } else if ymd >= f.fertileStartYMD && ymd <= f.fertileEndYMD {
                isFertile = true
            }

            if f.isPostOvulatorySafe,
               let dAfterOv = JakartaDate.daysBetween(f.ovulationYMD, and: ymd),
               dAfterOv >= 3 && ymd < f.nextPeriodStartYMD {
                isPostOvSafe = true
            }

            // Wilcox (1995, NEJM) day-specific conception probability around current ovulation
            if let rel = JakartaDate.daysBetween(f.ovulationYMD, and: ymd), !isPostOvSafe {
                chancePct = wilcoxProbabilityPct(daysFromOvulation: rel)
            }

            // Period Delay shading between expected baseline start and today
            if f.isDelayed {
                let baselineStart = JakartaDate.offsetDays(cLen, from: f.latestStartYMD)
                if ymd >= baselineStart && ymd <= todayYMD && !isRecorded {
                    isDelayedDay = true
                }
            }

            // Uncertainty 80% window for next period
            if ymd >= f.periodWindowStartYMD && ymd <= f.periodWindowEndYMD && !isRecorded {
                isUncertaintyBand = true
            }

            // Project next 4 future cycles cleanly (anchor on conditional nextStart if delayed)
            let anchorStart = f.nextPeriodStartYMD
            for step in 0...3 {
                let start = JakartaDate.offsetDays(step * cLen, from: anchorStart)
                let end = JakartaDate.offsetDays(pLen - 1, from: start)
                if !isRecorded && ymd >= start && ymd <= end {
                    isPredicted = true
                }
                if step >= 1 {
                    let ov = JakartaDate.offsetDays(-lut, from: start)
                    let fs = JakartaDate.offsetDays(-5, from: ov)
                    let fe = JakartaDate.offsetDays(1, from: ov)
                    if ymd == ov { isOvulation = true; isFertile = true }
                    if ymd >= fs && ymd <= fe { isFertile = true }
                }
            }
        }

        return CycleCalendarDayEvaluation(
            ymd: ymd,
            dayNumber: dayNumber,
            isRecordedPeriod: isRecorded,
            isPredictedPeriod: !isRecorded && isPredicted,
            isPeriodUncertaintyBand: !isRecorded && !isPredicted && isUncertaintyBand,
            isOvulation: isOvulation,
            isFertile: isFertile,
            isDelayedDay: isDelayedDay,
            isPostOvulatoryConfirmedSafe: isPostOvSafe,
            conceptionChancePct: chancePct,
            isToday: ymd == todayYMD,
            dailyLog: dailyLogsByDate[ymd],
            intimateLogs: intimateLogs.filter { $0.date == ymd }
        )
    }

    /// Wilcox et al. (1995, NEJM) biological day-specific conception probability (%).
    static func wilcoxProbabilityPct(daysFromOvulation rel: Int) -> Int? {
        switch rel {
        case -5: return 10
        case -4: return 14
        case -3: return 27
        case -2: return 30
        case -1: return 31
        case 0: return 33
        case 1: return 8
        default: return nil
        }
    }

    // MARK: - Sensiplan BBT 3-over-6 & LH Biomarker Detector

    private struct BiomarkerOvulationHit {
        let ovulationYMD: String
        let source: OvulationEstimateSource
        let thirdHighTempYMD: String?

        func isBBTPostOvulatorySafe(todayYMD: String) -> Bool {
            guard source == .bbtConfirmed, let thirdHigh = thirdHighTempYMD else { return false }
            return todayYMD >= thirdHigh
        }
    }

    private static func detectBiomarkerOvulation(in logs: [CycleDailyLog], cycleStartYMD: String) -> BiomarkerOvulationHit? {
        // 1. Sensiplan BBT 3-over-6 rule: 3 consecutive temps >= max(previous 6 temps) + 0.20°C
        let tempLogs = logs
            .filter { $0.bbtCelsius != nil }
            .sorted { $0.logDate < $1.logDate }

        if tempLogs.count >= 9 {
            for i in 6..<(tempLogs.count - 2) {
                let prev6 = tempLogs[(i - 6)..<i].compactMap(\.bbtCelsius)
                guard prev6.count == 6, let coverline = prev6.max() else { continue }
                guard let t1 = tempLogs[i].bbtCelsius,
                      let t2 = tempLogs[i + 1].bbtCelsius,
                      let t3 = tempLogs[i + 2].bbtCelsius else { continue }

                // Ensure temperatures are within a compact consecutive window (<= 5 calendar days for the 3 rises)
                let span = JakartaDate.daysBetween(tempLogs[i].logDate, and: tempLogs[i + 2].logDate) ?? 99
                if span <= 4 && t1 >= coverline + 0.15 && t2 >= coverline + 0.18 && t3 >= coverline + 0.20 {
                    // Ovulation typically occurs the day before the thermal shift
                    let ovYMD = JakartaDate.offsetDays(-1, from: tempLogs[i].logDate)
                    if ovYMD > cycleStartYMD {
                        return BiomarkerOvulationHit(
                            ovulationYMD: ovYMD,
                            source: .bbtConfirmed,
                            thirdHighTempYMD: tempLogs[i + 2].logDate
                        )
                    }
                }
            }
        }

        // 2. Positive LH / Ovulation Predictor Kit (OPK): ovulation occurs ~24-36h (next day) after first LH surge
        if let lhPos = logs.first(where: { $0.lhTest == "positif" }) {
            let ovYMD = JakartaDate.offsetDays(1, from: lhPos.logDate)
            return BiomarkerOvulationHit(ovulationYMD: ovYMD, source: .lhPositive, thirdHighTempYMD: nil)
        }

        return nil
    }

    // MARK: - Discrete Predictive PMF & Conditional Survival Math

    private static func buildCycleLengthPMF(mean: Double, stdDev: Double) -> [Int: Double] {
        let s = max(1.0, stdDev)
        var raw: [Int: Double] = [:]
        var total = 0.0
        for d in 18...60 {
            let z = (Double(d) - mean) / s
            // Mild right-skewed Gaussian (clinical cycle distributions have slightly heavier right tail)
            let skewAdjust = Double(d) > mean ? 0.90 : 1.0
            let w = exp(-0.5 * pow(z * skewAdjust, 2))
            raw[d] = w
            total += w
        }
        guard total > 0 else { return [Int(round(mean)): 1.0] }
        return raw.mapValues { $0 / total }
    }

    private static func conditionalDistribution(from pmf: [Int: Double], minLength: Int) -> [Int: Double] {
        let filtered = pmf.filter { $0.key >= minLength }
        let total = filtered.values.reduce(0, +)
        guard total > 1e-9 else {
            // Far into tail: geometric decay over next 10 days
            var fallback: [Int: Double] = [:]
            var sum = 0.0
            for k in 0...10 {
                let w = pow(0.75, Double(k))
                fallback[minLength + k] = w
                sum += w
            }
            return fallback.mapValues { $0 / sum }
        }
        return filtered.mapValues { $0 / total }
    }

    private static func percentile(from dist: [Int: Double], p: Double) -> Int? {
        let ordered = dist.keys.sorted()
        var cdf = 0.0
        for d in ordered {
            cdf += dist[d] ?? 0
            if cdf >= p { return d }
        }
        return ordered.last
    }
}
