import { addDaysYMD, daysBetweenYMD } from './cors.ts';

// Deterministic Clinical Bayesian Cycle Forecast (Single Backend Source of Truth)
// 1:1 Parity with CyclePredictionEngine.swift (Bull 2019 + Li 2022 + Wilcox 1995 + Shift-Malam Soffie)

export interface CycleRecordPayload {
  id?: string;
  startDate?: string;
  endDate?: string;
  cycleLength?: number;
  periodLength?: number;
  flow?: string;
  pain?: string;
  mood?: string;
  notes?: string;
}

export interface CycleDailyLogRow {
  log_date: string;
  bleeding?: string | null;
  cervical_mucus?: string | null;
  lh_test?: string | null;
  bbt_celsius?: number | null;
  symptoms?: string[] | null;
}

export interface CycleForecastSummary {
  latestPeriodStart: string;
  currentCycleDay: number;
  currentPhase: string;
  weightedCycleLength: number;
  stdDevDays: number;
  personalLutealDays: number;
  averagePeriodLength: number;
  nextPeriodStartYMD: string;
  nextPeriodEndYMD: string;
  periodWindow80Pct: { start: string; end: string };
  ovulationYMD: string;
  ovulationSource: string;
  fertileWindow: { start: string; end: string };
  daysUntilNextPeriod: number;
  isDelayed: boolean;
  delayDays: number;
  isLikelySkippedLog: boolean;
  skippedHistoryGapsCount: number;
  follicularNightShifts: number;
  confidencePercent: number;
  recordsCount: number;
}

export function computeDeterministicCycleForecast(
  records: CycleRecordPayload[],
  todayYMD: string,
  dailyLogs: CycleDailyLogRow[] = [],
  soffieShifts: Array<{ shift_date?: string; shift_code?: string }> = []
): CycleForecastSummary | null {
  const sortedAsc = [...records]
    .filter((r): r is CycleRecordPayload & { startDate: string } =>
      typeof r?.startDate === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(r.startDate)
    )
    .sort((a, b) => (a.startDate > b.startDate ? 1 : a.startDate < b.startDate ? -1 : 0));

  if (sortedAsc.length === 0) return null;
  const latest = sortedAsc[sortedAsc.length - 1];

  const priorMean = 29.3;
  const priorStd = 3.2;
  const priorWeight = 1.8;

  const rawGaps: number[] = [];
  for (let i = 1; i < sortedAsc.length; i++) {
    const gap = daysBetweenYMD(sortedAsc[i - 1].startDate, sortedAsc[i].startDate);
    if (gap !== null && gap >= 18) rawGaps.push(gap);
  }
  const normalCandidates = rawGaps.filter((g) => g >= 20 && g <= 45).sort((a, b) => a - b);
  const roughMedian = normalCandidates.length > 0 ? normalCandidates[Math.floor(normalCandidates.length / 2)] : priorMean;

  const validLengths: number[] = [];
  let skippedHistoryGapsCount = 0;
  for (const gap of rawGaps) {
    if (gap >= 20 && gap <= 45) validLengths.push(gap);
    else if (gap >= roughMedian * 1.65 && gap <= roughMedian * 2.45) skippedHistoryGapsCount += 1;
  }

  const recentValid = validLengths.slice(-9);
  let weightedSum = priorMean * priorWeight;
  let weightTotal = priorWeight;
  recentValid.forEach((len, idx) => {
    const w = Math.pow(0.84, recentValid.length - 1 - idx);
    weightedSum += len * w;
    weightTotal += w;
  });
  if (recentValid.length === 0 && typeof latest.cycleLength === 'number' && latest.cycleLength >= 21 && latest.cycleLength <= 45) {
    weightedSum += latest.cycleLength * 0.9;
    weightTotal += 0.9;
  }

  const posteriorMean = Math.max(21, Math.min(42, weightedSum / weightTotal));
  let posteriorStd = priorStd;
  if (recentValid.length > 0) {
    let sqSum = 0;
    let wSum = 0;
    recentValid.forEach((len, idx) => {
      const w = Math.pow(0.84, recentValid.length - 1 - idx);
      sqSum += w * (len - posteriorMean) ** 2;
      wSum += w;
    });
    const obsVar = sqSum / Math.max(0.001, wSum);
    posteriorStd = Math.max(1.2, Math.min(6.5, Math.sqrt((priorWeight * priorStd * priorStd + wSum * obsVar) / (priorWeight + wSum))));
  }

  const pLens = sortedAsc
    .slice(-6)
    .map((r) => Number(r.periodLength ?? 5))
    .filter((v) => v >= 2 && v <= 10);
  const avgPeriod = pLens.length > 0 ? Math.round(pLens.reduce((a, b) => a + b, 0) / pLens.length) : 5;

  const follicularEnd = addDaysYMD(latest.startDate, 16);
  const follicularNightShifts = soffieShifts.filter(
    (s) => s.shift_code === 'malam' && String(s.shift_date ?? '') >= latest.startDate && String(s.shift_date ?? '') <= follicularEnd
  ).length;
  const shiftSigmaBoost = follicularNightShifts >= 3 ? Math.min(1.8, (follicularNightShifts - 2) * 0.6) : 0;

  const currLogs = dailyLogs
    .filter((l) => l.log_date >= latest.startDate)
    .sort((a, b) => a.log_date.localeCompare(b.log_date));
  const personalLuteal = 13;
  let effectiveMean = posteriorMean;
  let effectiveStd = Math.min(7.0, posteriorStd + shiftSigmaBoost);
  let ovulationSource = 'calendar_bayesian';
  let ovulation: string;

  const lhPos = currLogs.find((l) => l.lh_test === 'positif');
  const peakMucus = [...currLogs].reverse().find((l) => l.cervical_mucus === 'egg_white');
  if (lhPos) {
    ovulationSource = 'lh_confirmed';
    ovulation = addDaysYMD(lhPos.log_date, 1);
    const ovOffset = daysBetweenYMD(latest.startDate, ovulation) ?? 15;
    effectiveMean = ovOffset + personalLuteal;
    effectiveStd = 1.6;
  } else if (peakMucus) {
    ovulationSource = 'cervical_mucus';
    ovulation = addDaysYMD(peakMucus.log_date, 1);
    const ovOffset = daysBetweenYMD(latest.startDate, ovulation) ?? 15;
    if (ovOffset >= 8) effectiveMean = ovOffset + personalLuteal;
    effectiveStd = Math.min(effectiveStd, 2.2);
  } else {
    const baseNext = addDaysYMD(latest.startDate, Math.round(effectiveMean));
    ovulation = addDaysYMD(baseNext, -personalLuteal);
  }

  const preBuf = ovulationSource === 'lh_confirmed' ? 5 : 5 + Math.ceil(Math.min(4, effectiveStd * 0.7));
  const postBuf = ovulationSource === 'lh_confirmed' ? 1 : 1 + Math.ceil(Math.min(2, effectiveStd * 0.4));
  const fertileStart = addDaysYMD(ovulation, -preBuf);
  const fertileEnd = addDaysYMD(ovulation, postBuf);

  const roundedLen = Math.max(21, Math.min(45, Math.round(effectiveMean)));
  const baselineNextStart = addDaysYMD(latest.startDate, roundedLen);
  const currentCycleDay = Math.max(1, (daysBetweenYMD(latest.startDate, todayYMD) ?? 0) + 1);
  const daysUntil = daysBetweenYMD(todayYMD, baselineNextStart) ?? 0;
  const isLikelySkippedLog = currentCycleDay > 55;
  const isDelayed = !isLikelySkippedLog && daysUntil < 0;
  const delayDays = isDelayed ? -daysUntil : 0;

  const nextStart = isDelayed ? addDaysYMD(todayYMD, 2) : baselineNextStart;
  const nextEnd = addDaysYMD(nextStart, Math.max(1, avgPeriod - 1));
  const halfWin = Math.max(1, Math.round(effectiveStd * 1.15));
  const periodWindowStart = isDelayed ? todayYMD : addDaysYMD(baselineNextStart, -halfWin);
  const periodWindowEnd = isDelayed ? addDaysYMD(todayYMD, 5) : addDaysYMD(baselineNextStart, halfWin);

  const confidence = ovulationSource === 'lh_confirmed'
    ? 92
    : recentValid.length === 0
      ? 64
      : recentValid.length === 1
        ? 72
        : Math.max(58, Math.min(94, Math.round(86 + Math.min(10, recentValid.length * 1.8) - effectiveStd * 4.8)));

  let currentPhase = 'follicular';
  if (isLikelySkippedLog) currentPhase = 'likely_skipped_log';
  else if (isDelayed) currentPhase = 'period_delayed';
  else if (currentCycleDay <= avgPeriod) currentPhase = 'menstruation';
  else if (todayYMD === ovulation) currentPhase = 'ovulation_peak';
  else if (todayYMD >= fertileStart && todayYMD <= fertileEnd) currentPhase = 'fertile_window';
  else if (daysUntil >= 0 && daysUntil <= 4) currentPhase = 'pms_premenstrual';
  else if (todayYMD > ovulation) currentPhase = 'luteal';

  return {
    latestPeriodStart: latest.startDate,
    currentCycleDay,
    currentPhase,
    weightedCycleLength: Number(effectiveMean.toFixed(1)),
    stdDevDays: Number(effectiveStd.toFixed(1)),
    personalLutealDays: personalLuteal,
    averagePeriodLength: avgPeriod,
    nextPeriodStartYMD: nextStart,
    nextPeriodEndYMD: nextEnd,
    periodWindow80Pct: { start: periodWindowStart, end: periodWindowEnd },
    ovulationYMD: ovulation,
    ovulationSource,
    fertileWindow: { start: fertileStart, end: fertileEnd },
    daysUntilNextPeriod: daysUntil,
    isDelayed,
    delayDays,
    isLikelySkippedLog,
    skippedHistoryGapsCount,
    follicularNightShifts,
    confidencePercent: confidence,
    recordsCount: sortedAsc.length
  };
}
