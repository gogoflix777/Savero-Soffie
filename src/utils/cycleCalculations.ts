import { CycleRecord, IntimateLog } from '../types';

export interface CycleStats {
  averageCycleLength: number;
  averagePeriodLength: number;
  totalCyclesTracked: number;
  lastPeriodStart: string | null;
  nextPredictedPeriod: string | null;
  nextPredictedOvulation: string | null;
  periodWindowStart?: string | null;
  periodWindowEnd?: string | null;
  stdDevDays?: number;
  daysUntilNextPeriod: number | null;
  isPeriodDelayed?: boolean;
  daysDelayed?: number;
  isLikelySkippedLog?: boolean;
  skippedHistoryGapsCount?: number;
  confidencePercent?: number;
}

export interface DayStatus {
  dateStr: string; // YYYY-MM-DD
  isRecordedPeriod: boolean; // Solid coral-pink
  isPredictedPeriod: boolean; // Dotted coral-pink
  isFertile: boolean; // Teal text
  isOvulation: boolean; // Dotted teal circle around teal text
  isDelayed?: boolean; // Dotted gray circle or Delay
  delayDaysCount?: number;
  intimateLogs: IntimateLog[];
  cycleDayNumber?: number;
}

// Helper to format date YYYY-MM-DD
export function formatDateKey(date: Date): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function parseDate(dateStr: string): Date {
  const [y, m, d] = dateStr.split('-').map(Number);
  return new Date(y, m - 1, d);
}

export function addDays(date: Date, days: number): Date {
  const result = new Date(date);
  result.setDate(result.getDate() + days);
  return result;
}

export function getDaysDiff(d1: Date, d2: Date): number {
  const diffTime = d2.getTime() - d1.getTime();
  return Math.round(diffTime / (1000 * 60 * 60 * 24));
}

// Clinical Bayesian Priors (Bull et al., 2019 npj Digital Medicine + Li et al., 2022 JAMIA)
const PRIOR_MEAN = 29.3;
const PRIOR_STD = 3.2;
const PRIOR_WEIGHT = 1.8;
const EMPIRICAL_LUTEAL_DAYS = 13;

export function calculateCycleStats(cycles: CycleRecord[]): CycleStats {
  if (cycles.length === 0) {
    return {
      averageCycleLength: 29,
      averagePeriodLength: 5,
      totalCyclesTracked: 0,
      lastPeriodStart: null,
      nextPredictedPeriod: null,
      nextPredictedOvulation: null,
      periodWindowStart: null,
      periodWindowEnd: null,
      stdDevDays: PRIOR_STD,
      daysUntilNextPeriod: null,
      isPeriodDelayed: false,
      daysDelayed: 0,
      isLikelySkippedLog: false,
      skippedHistoryGapsCount: 0,
      confidencePercent: 0
    };
  }

  const sorted = [...cycles].sort((a, b) => a.startDate.localeCompare(b.startDate));
  const totalPeriodDays = sorted.slice(-6).reduce((acc, c) => acc + (c.periodLength || 5), 0);
  const avgPeriod = Math.round(totalPeriodDays / Math.min(6, sorted.length)) || 5;

  // 1. Chronological real cycle gaps + Li et al. (2022) Skipped-Tracking Guard
  const rawGaps: number[] = [];
  for (let i = 1; i < sorted.length; i++) {
    const diff = getDaysDiff(parseDate(sorted[i - 1].startDate), parseDate(sorted[i].startDate));
    if (diff >= 18) rawGaps.push(diff);
  }
  const normalCandidates = rawGaps.filter((g) => g >= 20 && g <= 45).sort((a, b) => a - b);
  const roughMedian = normalCandidates.length > 0
    ? normalCandidates[Math.floor(normalCandidates.length / 2)]
    : PRIOR_MEAN;

  const validGaps: number[] = [];
  let skippedGaps = 0;
  for (const g of rawGaps) {
    if (g >= 20 && g <= 45) {
      validGaps.push(g);
    } else if (g >= roughMedian * 1.65 && g <= roughMedian * 2.45) {
      skippedGaps += 1;
    }
  }

  // 2. Hierarchical Bayesian Shrinkage + Exponential Recency Decay
  const recent = validGaps.slice(-9);
  let weightedSum = PRIOR_MEAN * PRIOR_WEIGHT;
  let weightTotal = PRIOR_WEIGHT;
  for (let idx = 0; idx < recent.length; idx++) {
    const w = Math.pow(0.84, recent.length - 1 - idx);
    weightedSum += recent[idx] * w;
    weightTotal += w;
  }

  const lastCycle = sorted[sorted.length - 1];
  if (recent.length === 0 && lastCycle.cycleLength >= 21 && lastCycle.cycleLength <= 45) {
    weightedSum += lastCycle.cycleLength * 0.9;
    weightTotal += 0.9;
  }

  const posteriorMean = Math.max(21, Math.min(42, weightedSum / weightTotal));
  let posteriorStd = PRIOR_STD;
  if (recent.length > 0) {
    let sqSum = 0;
    let wSum = 0;
    for (let idx = 0; idx < recent.length; idx++) {
      const w = Math.pow(0.84, recent.length - 1 - idx);
      sqSum += w * Math.pow(recent[idx] - posteriorMean, 2);
      wSum += w;
    }
    const obsVar = sqSum / Math.max(0.001, wSum);
    const blendedVar = (PRIOR_WEIGHT * PRIOR_STD * PRIOR_STD + wSum * obsVar) / (PRIOR_WEIGHT + wSum);
    posteriorStd = Math.max(1.2, Math.min(6.5, Math.sqrt(blendedVar)));
  }

  const avgCycle = Math.round(posteriorMean);
  const lastStart = parseDate(lastCycle.startDate);
  const nextPeriod = addDays(lastStart, avgCycle);
  const nextOvulation = addDays(nextPeriod, -EMPIRICAL_LUTEAL_DAYS);
  const windowHalf = Math.max(1, Math.round(posteriorStd * 1.15));
  const periodWindowStart = formatDateKey(addDays(nextPeriod, -windowHalf));
  const periodWindowEnd = formatDateKey(addDays(nextPeriod, windowHalf));

  const today = new Date();
  today.setHours(0, 0, 0, 0);

  const currentCycleDay = getDaysDiff(lastStart, today) + 1;
  const isLikelySkippedLog = currentCycleDay > 55;
  const daysUntilNext = getDaysDiff(today, nextPeriod);
  const isDelayed = !isLikelySkippedLog && today > nextPeriod && !sorted.some((c) => c.startDate >= formatDateKey(nextPeriod));
  const daysDelayed = isDelayed ? getDaysDiff(nextPeriod, today) : 0;

  const confidencePercent = recent.length === 0
    ? 64
    : recent.length === 1
      ? 72
      : Math.max(58, Math.min(94, Math.round(86 + Math.min(10, recent.length * 1.8) - posteriorStd * 4.8)));

  return {
    averageCycleLength: avgCycle,
    averagePeriodLength: avgPeriod,
    totalCyclesTracked: cycles.length,
    lastPeriodStart: lastCycle.startDate,
    nextPredictedPeriod: formatDateKey(nextPeriod),
    nextPredictedOvulation: formatDateKey(nextOvulation),
    periodWindowStart,
    periodWindowEnd,
    stdDevDays: Number(posteriorStd.toFixed(1)),
    daysUntilNextPeriod: daysUntilNext,
    isPeriodDelayed: isDelayed,
    daysDelayed,
    isLikelySkippedLog,
    skippedHistoryGapsCount: skippedGaps,
    confidencePercent
  };
}

export function getDayStatus(
  date: Date,
  cycles: CycleRecord[],
  intimateLogs: IntimateLog[],
  stats: CycleStats
): DayStatus {
  const dateStr = formatDateKey(date);
  const dateObj = new Date(date);
  dateObj.setHours(0, 0, 0, 0);
  const today = new Date();
  today.setHours(0, 0, 0, 0);

  let isRecordedPeriod = false;
  let isPredictedPeriod = false;
  let isFertile = false;
  let isOvulation = false;
  let isDelayed = false;
  let delayDaysCount = 0;

  // 1. Recorded periods only (never overwrite with stale manual ovulation dates unless explicitly logged)
  for (const c of cycles) {
    const start = parseDate(c.startDate);
    const periodDays = c.periodLength || stats.averagePeriodLength || 5;
    const periodEnd = c.recordedPeriodEndDate
      ? parseDate(c.recordedPeriodEndDate)
      : addDays(start, periodDays - 1);

    if (dateObj >= start && dateObj <= periodEnd) {
      isRecordedPeriod = true;
    }
  }

  // 2. Calibrated Bayesian Projection (no blind forward skipping when likely skipped!)
  if (stats.lastPeriodStart && !stats.isLikelySkippedLog) {
    const lastStart = parseDate(stats.lastPeriodStart);
    const avgCycle = stats.averageCycleLength || 29;
    const avgPeriod = stats.averagePeriodLength || 5;
    const sd = stats.stdDevDays ?? PRIOR_STD;
    const preBuffer = 5 + Math.ceil(Math.min(4, sd * 0.7));
    const postBuffer = 1 + Math.ceil(Math.min(2, sd * 0.4));

    const anchorBase = stats.isPeriodDelayed ? addDays(today, 2) : addDays(lastStart, avgCycle);

    // Current cycle fertile window
    const currOv = addDays(addDays(lastStart, avgCycle), -EMPIRICAL_LUTEAL_DAYS);
    const currFertStart = addDays(currOv, -preBuffer);
    const currFertEnd = addDays(currOv, postBuffer);
    if (formatDateKey(currOv) === dateStr) {
      isOvulation = true;
      isFertile = true;
    } else if (dateObj >= currFertStart && dateObj <= currFertEnd) {
      isFertile = true;
    }

    // Future 4 projected cycles
    for (let i = 0; i <= 3; i++) {
      const predPeriodStart = addDays(anchorBase, avgCycle * i);
      const predPeriodEnd = addDays(predPeriodStart, avgPeriod - 1);
      if (dateObj >= predPeriodStart && dateObj <= predPeriodEnd && !isRecordedPeriod) {
        isPredictedPeriod = true;
      }
      if (i >= 1) {
        const predOv = addDays(predPeriodStart, -EMPIRICAL_LUTEAL_DAYS);
        const fStart = addDays(predOv, -5);
        const fEnd = addDays(predOv, 1);
        if (formatDateKey(predOv) === dateStr) {
          isOvulation = true;
          isFertile = true;
        } else if (dateObj >= fStart && dateObj <= fEnd) {
          isFertile = true;
        }
      }
    }

    // 3. Period Delay indicator (honest delay shading, never faking a new period!)
    if (stats.isPeriodDelayed && stats.nextPredictedPeriod) {
      const nextPeriodDate = parseDate(stats.nextPredictedPeriod);
      if (dateObj >= nextPeriodDate && dateObj <= today && !isRecordedPeriod && !isPredictedPeriod) {
        isDelayed = true;
        delayDaysCount = getDaysDiff(nextPeriodDate, dateObj) + 1;
      }
    }
  }

  const logsForDay = intimateLogs.filter((log) => log.date === dateStr);

  return {
    dateStr,
    isRecordedPeriod,
    isPredictedPeriod,
    isFertile,
    isOvulation,
    isDelayed,
    delayDaysCount,
    intimateLogs: logsForDay
  };
}

export interface IntimateHealthAlert {
  log: IntimateLog;
  reason: 'fertile_window_unprotected' | 'condom_issue_fertile' | 'unprotected_general';
  message: string;
}

export function checkIntimateHealthRisk(
  logs: IntimateLog[],
  cycles: CycleRecord[],
  stats: CycleStats
): IntimateHealthAlert[] {
  const alerts: IntimateHealthAlert[] = [];

  logs.forEach((log) => {
    const logDate = parseDate(log.date);
    const status = getDayStatus(logDate, cycles, logs, stats);

    const isUnprotected = log.protection === 'tanpa_pengaman';
    const isCondomBroke = log.protection === 'kondom' && log.protectionIssue;

    if (status.isFertile || status.isOvulation) {
      if (isUnprotected) {
        alerts.push({
          log,
          reason: 'fertile_window_unprotected',
          message: `Terdeteksi aktivitas intim tanpa pengaman pada ${log.date} di ${status.isOvulation ? 'puncak ovulasi' : 'masa subur'}.`
        });
      } else if (isCondomBroke) {
        alerts.push({
          log,
          reason: 'condom_issue_fertile',
          message: `Terdeteksi kendala pengaman pada ${log.date} di ${status.isOvulation ? 'puncak ovulasi' : 'masa subur'}. Pertimbangkan konsultasi dokter dalam 72 jam.`
        });
      }
    } else if (isUnprotected) {
      alerts.push({
        log,
        reason: 'unprotected_general',
        message: `Catatan intim tanpa pengaman pada ${log.date}. Ingat bahwa kalender bukan alat kontrasepsi medis.`
      });
    }
  });

  return alerts;
}

export function getIntimateStats(logs: IntimateLog[]) {
  const total = logs.length;
  const protectedCount = logs.filter((l) => l.protection !== 'tanpa_pengaman' && !l.protectionIssue).length;
  const protectionRate = total > 0 ? Math.round((protectedCount / total) * 100) : 100;
  return { total, protectedCount, protectionRate };
}
