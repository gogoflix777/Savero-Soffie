import { addDaysYMD, daysBetweenYMD, haversineKm } from '../_shared/cors.ts';
import {
  computeDeterministicCycleForecast,
  type CycleDailyLogRow,
  type CycleRecordPayload
} from '../_shared/cycleForecast.ts';
import { runGeminiGoogleSearchGrounding as runSharedGeminiGrounding } from '../_shared/geminiGrounding.ts';
import { fetchSemarangCinemaShowtimes } from './cinema.ts';
import { isSoffieIdentity, normalizeShiftEntry } from './parsers.ts';
import type { NormalizedShift, ToolContext } from './types.ts';

export const MIMO_TOOLS = [
  {
    functionDeclarations: [
      {
        name: 'shift_manage',
        description:
          'Manage Soffie shift roster (work_shifts). Use `import_soffie_schedule` whenever the user sends a photo, PDF, Excel, CSV, DOCX, or text of a shift/clinical rotation schedule. STRICT RULE: ONLY extract and pass Soffie\'s own row (e.g. "Soffie Aulia" / "Soffie"); completely ignore all other people/students on the table! Also supports `list` and `find_free_slots`.',
        parameters: {
          type: 'OBJECT',
          properties: {
            action: { type: 'STRING', enum: ['list', 'import_soffie_schedule', 'find_free_slots', 'delete_shift'] },
            matched_person_name: { type: 'STRING', description: 'Exact name matched from the roster row (must be Soffie, e.g., "Soffie Aulia").' },
            rotation_label: { type: 'STRING', description: 'Optional clinical rotation / unit / institution header.' },
            common_notes: { type: 'STRING', description: 'Optional shared notes for these shifts.' },
            days_ahead: { type: 'INTEGER', description: 'Number of upcoming days to inspect for list/find_free_slots (default 14).' },
            delete_date: { type: 'STRING', description: 'YYYY-MM-DD date to delete when action=delete_shift.' },
            shifts: {
              type: 'ARRAY',
              description: 'Array of Soffie shifts ONLY (never other students/nurses).',
              items: {
                type: 'OBJECT',
                properties: {
                  shift_date: { type: 'STRING', description: 'Exact date in YYYY-MM-DD format.' },
                  shift_code: { type: 'STRING', enum: ['pagi', 'siang', 'malam', 'lepas_jaga', 'libur', 'lainnya'] },
                  start_time: { type: 'STRING', description: 'Optional HH:mm start time.' },
                  end_time: { type: 'STRING', description: 'Optional HH:mm end time.' },
                  notes: { type: 'STRING', description: 'Optional day-specific note.' }
                },
                required: ['shift_date', 'shift_code']
              }
            }
          },
          required: ['action']
        }
      },
      {
        name: 'cycle_summary',
        description:
          'Clinical Bayesian menstrual cycle forecast (Bull 2019 + Li 2022 + Wilcox + Shift-Malam Soffie), OR logs a new period start, OR logs daily biomarkers/symptoms. ALWAYS call this instead of calculating menstrual dates yourself.',
        parameters: {
          type: 'OBJECT',
          properties: {
            action: { type: 'STRING', enum: ['summary', 'log_period', 'log_biomarker'] },
            start_date: { type: 'STRING', description: 'YYYY-MM-DD period start date or daily log date.' },
            period_length: { type: 'INTEGER', description: 'Days (default 5).' },
            flow: { type: 'STRING', enum: ['spotting', 'ringan', 'sedang', 'deras'] },
            pain: { type: 'STRING', enum: ['tidak_ada', 'ringan', 'sedang', 'parah'] },
            cervical_mucus: { type: 'STRING', enum: ['kering', 'lengket', 'creamy', 'egg_white'] },
            lh_test: { type: 'STRING', enum: ['negatif', 'positif'] },
            bbt_celsius: { type: 'NUMBER', description: 'Basal body temperature in Celsius (34.5-40.5).' },
            symptoms: { type: 'ARRAY', items: { type: 'STRING' } },
            notes: { type: 'STRING' }
          },
          required: ['action']
        }
      },
      {
        name: 'wishlist_manage',
        description: 'Read, add, or mark visited places in the shared couple wishlist_places.',
        parameters: {
          type: 'OBJECT',
          properties: {
            action: { type: 'STRING', enum: ['list', 'add', 'toggle_visited'] },
            name: { type: 'STRING' },
            category: { type: 'STRING', enum: ['kafe', 'restoran', 'pantai', 'gunung', 'rekreasi', 'bioskop', 'belanja', 'lainnya'] },
            area: { type: 'STRING' },
            budget_estimate: { type: 'STRING', enum: ['murah', 'sedang', 'mewah'] },
            priority: { type: 'STRING', enum: ['tinggi', 'sedang', 'rendah'] },
            notes: { type: 'STRING' }
          },
          required: ['action']
        }
      },
      {
        name: 'location_otw_resolve',
        description:
          'Check Savero & Soffie real-time locations, battery, known places (Rumah/Kos/RS), distance between them, or estimate where someone is heading (OTW) & ETA.',
        parameters: {
          type: 'OBJECT',
          properties: {
            destination_hint: { type: 'STRING' }
          }
        }
      },
      {
        name: 'places_and_hotel',
        description:
          'Search real-time cafes, newly opened spots, restaurants, hangout places, or hotels near Semarang using Google Places API + live Google Search Grounding, and generate pre-filled Agoda links for hotels.',
        parameters: {
          type: 'OBJECT',
          properties: {
            query: { type: 'STRING', description: 'What to search for, e.g. "kafe cozy nugas di Tembalang Semarang" or "hotel dekat Simpang Lima".' },
            kind: { type: 'STRING', enum: ['cafe', 'restaurant', 'hotel', 'hangout'] },
            checkin_date: { type: 'STRING' },
            nights: { type: 'INTEGER' }
          },
          required: ['query']
        }
      },
      {
        name: 'web_search',
        description:
          'Live Google Search Grounding for up-to-date public information: cafe/food reviews, opening hours, events, promos, ticket prices, weather, news, or general real-world facts. NEVER pass private couple messages or personal health data into query.',
        parameters: {
          type: 'OBJECT',
          properties: {
            query: { type: 'STRING', description: 'Clean public search query (Indonesian or English), e.g. "rekomendasi kafe estetik Semarang buka malam 2026".' }
          },
          required: ['query']
        }
      },
      {
        name: 'cinema_search_tix',
        description:
          'Search live movies currently playing TODAY in Semarang cinemas (XXI DP Mall, Paragon, Queen City, CGV, Cinepolis) with multi-movie showtimes & strict watchlist matching (`action: "live_showtimes"` — ALWAYS use this when asked about jadwal bioskop / film tayang hari ini), OR list the saved couple movie watchlist (`action: "watchlist"` — ONLY when explicitly asked to view saved watchlist).',
        parameters: {
          type: 'OBJECT',
          properties: {
            action: { type: 'STRING', enum: ['live_showtimes', 'watchlist'] },
            movie_query: { type: 'STRING', description: 'Optional Semarang cinema/mall name (e.g. "Paragon", "DP Mall", "Queen City", "Tentrem", "The Park", "Setiabudi", "Java") and/or specific movie title; leave empty for all movies playing today in Semarang.' }
          },
          required: ['action']
        }
      },
      {
        name: 'memory_search',
        description: 'Hermes on-demand FTS memory lookup across past chat messages, Semarang memory pins, and saved gallery memories.',
        parameters: {
          type: 'OBJECT',
          properties: {
            query: { type: 'STRING' }
          },
          required: ['query']
        }
      },
      {
        name: 'reminder_schedule',
        description: 'List, create, batch-create structured schedule cards with reminders, or complete shared reminders in couple_reminders.',
        parameters: {
          type: 'OBJECT',
          properties: {
            action: { type: 'STRING', enum: ['list', 'create', 'create_schedule_batch', 'complete'] },
            title: { type: 'STRING' },
            fire_at_iso: { type: 'STRING' },
            target_profile: { type: 'STRING', enum: ['Savero', 'Soffie', 'Berdua'] },
            repeat_rule: { type: 'STRING', enum: ['once', 'daily', 'weekly'] },
            reminder_id: { type: 'STRING' },
            schedule_title: { type: 'STRING' },
            items: {
              type: 'ARRAY',
              items: {
                type: 'OBJECT',
                properties: {
                  day_or_date: { type: 'STRING' },
                  label: { type: 'STRING' },
                  fire_at_iso: { type: 'STRING' },
                  repeat_rule: { type: 'STRING', enum: ['once', 'daily', 'weekly'] }
                },
                required: ['day_or_date', 'label']
              }
            }
          },
          required: ['action']
        }
      },
      {
        name: 'couple_action_log',
        description:
          'Check couple streak/heart/meeting status today, save a new known place, log a habit/temporary fact into Mimo memory, or prepare a 1-tap confirmation card.',
        parameters: {
          type: 'OBJECT',
          properties: {
            action: { type: 'STRING', enum: ['couple_status', 'save_known_place', 'add_active_fact', 'prepare_meeting_confirm'] },
            place_label: { type: 'STRING' },
            owner_scope: { type: 'STRING', enum: ['Savero', 'Soffie', 'Berdua'] },
            lat: { type: 'NUMBER' },
            lng: { type: 'NUMBER' },
            fact_text: { type: 'STRING' },
            fact_expires_ymd: { type: 'STRING' }
          },
          required: ['action']
        }
      }
    ]
  }
];

async function runGeminiGoogleSearchGrounding(params: {
  geminiApiKey: string | undefined;
  prompt: string;
  ctx: ToolContext;
}): Promise<{
  ok: boolean;
  summary: string;
  sources: Array<{ title: string; uri: string }>;
  searchQueries: string[];
  modelUsed?: string | null;
  error?: string;
}> {
  const res = await runSharedGeminiGrounding({
    geminiApiKey: params.geminiApiKey,
    prompt: params.prompt,
    maxOutputTokens: 900,
    temperature: 0.25,
    timeoutMs: 16000
  });
  params.ctx.geminiTokens.inputTokens += res.usage.inputTokens;
  params.ctx.geminiTokens.outputTokens += res.usage.outputTokens;
  params.ctx.geminiTokens.cachedTokens += res.usage.cachedTokens;
  return {
    ok: res.ok,
    summary: res.summary,
    sources: res.sources,
    searchQueries: res.searchQueries,
    modelUsed: res.modelUsed,
    error: res.error
  };
}

function extractFirstRecommendedPlaceName(summary: string): string | null {
  const lines = summary.split('\n').map((l) => l.trim()).filter(Boolean);
  for (const line of lines) {
    const m = line.match(/^(?:[-•*]|\d+[.)])\s*(?:\*\*)?([^(*:\n–—-]{3,52})/);
    if (m && m[1]) {
      const cleaned = m[1].replace(/\*\*/g, '').trim();
      if (cleaned.length >= 3 && !/^rekomendasi|^berikut|^pilihan|^sumber/i.test(cleaned)) {
        return cleaned;
      }
    }
  }
  return null;
}

export async function executeTool(
  name: string,
  args: Record<string, unknown>,
  ctx: ToolContext
): Promise<Record<string, unknown>> {
  ctx.toolsUsed.push(name);

  switch (name) {
    case 'shift_manage': {
      const action = String(args.action ?? 'list');
      if (action === 'import_soffie_schedule') {
        const matchedName = typeof args.matched_person_name === 'string' ? args.matched_person_name.trim() : 'Soffie';
        if (!isSoffieIdentity(matchedName, ctx.partnerDisplayName)) {
          return {
            ok: false,
            error: `Ditolak: nama "${matchedName}" bukan Soffie. Hanya jadwal milik Soffie yang boleh diinput.`
          };
        }

        const rawShifts = Array.isArray(args.shifts) ? (args.shifts as Record<string, unknown>[]) : [];
        const defaultRotation = typeof args.rotation_label === 'string' && args.rotation_label.trim()
          ? args.rotation_label.trim().slice(0, 120)
          : null;
        const defaultNotes = typeof args.common_notes === 'string' && args.common_notes.trim()
          ? args.common_notes.trim().slice(0, 240)
          : null;

        const dedup = new Map<string, NormalizedShift>();
        for (const item of rawShifts) {
          const norm = normalizeShiftEntry(item, defaultRotation, defaultNotes, ctx.attachmentSourceTag);
          if (norm) dedup.set(norm.shift_date, norm);
        }
        const normalized = Array.from(dedup.values()).sort((a, b) => a.shift_date.localeCompare(b.shift_date));
        if (normalized.length === 0) {
          return { ok: false, error: 'Tidak ditemukan tanggal shift Soffie yang valid (format YYYY-MM-DD).' };
        }

        for (let i = 1; i < normalized.length; i++) {
          const prev = normalized[i - 1];
          const curr = normalized[i];
          if (prev.shift_code === 'malam' && daysBetweenYMD(prev.shift_date, curr.shift_date) === 1 && curr.shift_code === 'libur' && !curr.rest_until) {
            curr.rest_until = '14:00';
          }
        }

        if (!ctx.dryRun) {
          const { error } = await ctx.client
            .from('work_shifts')
            .upsert(normalized, { onConflict: 'profile,shift_date' });
          if (error) {
            return { ok: false, error: `Gagal simpan shift ke database: ${error.message}` };
          }
        }

        ctx.shiftsImported.push(...normalized);
        const monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
        const formatShortDate = (ymd: string) => {
          const mm = Number(ymd.slice(5, 7));
          const dd = Number(ymd.slice(8, 10));
          return `${dd} ${monthShort[Math.max(0, Math.min(11, mm - 1))] ?? ''}`;
        };
        const shiftPretty = (s: NormalizedShift) => {
          const label =
            s.shift_code === 'pagi' ? 'Pagi'
            : s.shift_code === 'siang' ? 'Siang'
            : s.shift_code === 'malam' ? 'Malam'
            : s.shift_code === 'lepas_jaga' ? 'Lepas Jaga'
            : s.shift_code === 'libur' ? 'Libur'
            : 'Shift';
          const range = s.start_time && s.end_time ? ` · ${s.start_time}–${s.end_time}` : '';
          return `${formatShortDate(s.shift_date)}|${label}${range}`;
        };

        let remindersCreated = 0;
        if (!ctx.dryRun && ctx.enableReminders) {
          const leadMin = Math.max(15, Math.min(180, ctx.reminderLeadMinutes ?? 60));
          for (const s of normalized) {
            if (s.shift_code === 'libur' || s.shift_code === 'lepas_jaga' || !s.start_time) continue;
            if (s.shift_date < ctx.todayYMD) continue;
            const startIso = `${s.shift_date}T${s.start_time}:00+07:00`;
            const startMs = Date.parse(startIso);
            if (!Number.isFinite(startMs)) continue;
            const fireMs = startMs - leadMin * 60 * 1000;
            if (fireMs <= Date.now()) continue;
            const label = s.shift_code === 'pagi' ? 'Shift Pagi' : s.shift_code === 'siang' ? 'Shift Siang' : s.shift_code === 'malam' ? 'Shift Malam' : 'Shift';
            const { error: rErr } = await ctx.client.from('couple_reminders').insert({
              title: `${label} Soffie (${s.start_time})${defaultRotation ? ` · ${defaultRotation}` : ''}`.slice(0, 160),
              fire_at: new Date(fireMs).toISOString(),
              target_profile: 'Berdua',
              repeat_rule: 'once',
              is_done: false,
              created_by: ctx.senderProfile
            });
            if (!rErr) remindersCreated++;
          }
        }

        const formattedLines = normalized.slice(0, 14).map(shiftPretty);
        if (defaultNotes && defaultNotes.trim()) {
          formattedLines.push(`NOTE|${defaultNotes.trim().slice(0, 110)}`);
        }
        const firstDate = normalized[0].shift_date;
        const lastDate = normalized[normalized.length - 1].shift_date;
        const cleanRotTitle = defaultRotation
          ? defaultRotation.replace(/\s*\([^)]*\)\s*$/, '').trim().slice(0, 44)
          : 'Jadwal Shift Soffie';

        ctx.bestCard = {
          kind: 'schedule',
          kickerLeft: `Jadwal Soffie · ${normalized.length} hari`,
          kickerRight: remindersCreated > 0 ? `🔔 ${remindersCreated} Pengingat` : (ctx.enableReminders ? '🔔 Pengingat Aktif' : 'Tersimpan'),
          title: `${cleanRotTitle} (${formatShortDate(firstDate)} – ${formatShortDate(lastDate)})`,
          subtitle: formattedLines.join('\n'),
          actionLabel: 'Buka Agenda',
          actionTarget: `agenda|${firstDate}|${lastDate}`,
          actionURL: null
        };

        return {
          ok: true,
          dryRun: ctx.dryRun,
          profile: 'Soffie',
          matchedPerson: matchedName,
          rotationLabel: defaultRotation,
          savedCount: normalized.length,
          remindersCreated,
          shifts: normalized.map((s) => ({
            date: s.shift_date,
            code: s.shift_code,
            time: s.start_time && s.end_time ? `${s.start_time}-${s.end_time}` : null,
            restUntil: s.rest_until
          }))
        };
      }

      if (action === 'delete_shift') {
        const delDate = typeof args.delete_date === 'string' ? args.delete_date.trim() : '';
        if (!/^\d{4}-\d{2}-\d{2}$/.test(delDate)) return { ok: false, error: 'Tanggal tidak valid.' };
        if (!ctx.dryRun) {
          await ctx.client.from('work_shifts').delete().eq('profile', 'Soffie').eq('shift_date', delDate);
        }
        return { ok: true, deletedDate: delDate };
      }

      const daysAhead = Math.max(3, Math.min(31, Number(args.days_ahead ?? 14) || 14));
      const endDate = addDaysYMD(ctx.todayYMD, daysAhead);
      const { data: rows } = await ctx.client
        .from('work_shifts')
        .select('shift_date,shift_code,start_time,end_time,rest_until,rotation_label,notes,source')
        .eq('profile', 'Soffie')
        .gte('shift_date', addDaysYMD(ctx.todayYMD, -1))
        .lte('shift_date', endDate)
        .order('shift_date', { ascending: true });

      const shifts = rows ?? [];
      const freeSlots = shifts.map((s) => {
        if (s.shift_code === 'pagi') return { date: s.shift_date, shift: 'pagi', freeWindow: '15:00–21:30 (sore–malam setelah dinas pagi)' };
        if (s.shift_code === 'siang') return { date: s.shift_date, shift: 'siang', freeWindow: '08:30–12:30 (pagi–brunch sebelum dinas siang)' };
        if (s.shift_code === 'malam') return { date: s.shift_date, shift: 'malam', freeWindow: '10:00–17:00 (istirahat sebelum jaga malam, hindari capek)' };
        if (s.shift_code === 'lepas_jaga') return { date: s.shift_date, shift: 'lepas_jaga', freeWindow: '16:00–21:30 (setelah tidur pulih lepas jaga sampai ~15:00)' };
        if (s.shift_code === 'libur') {
          const rest = s.rest_until ? `setelah istirahat ${s.rest_until}` : 'seharian bebas (Golden Slot!)';
          return { date: s.shift_date, shift: 'libur', freeWindow: rest };
        }
        return { date: s.shift_date, shift: s.shift_code, freeWindow: 'cek catatan' };
      });

      return { ok: true, profile: 'Soffie', today: ctx.todayYMD, shifts, freeSlots };
    }

    case 'cycle_summary': {
      const action = String(args.action ?? 'summary');
      if (action === 'log_period') {
        const startDate = typeof args.start_date === 'string' ? args.start_date.trim() : ctx.todayYMD;
        if (!/^\d{4}-\d{2}-\d{2}$/.test(startDate)) return { ok: false, error: 'Format start_date harus YYYY-MM-DD.' };
        const periodLength = Math.max(2, Math.min(10, Number(args.period_length ?? 5) || 5));

        const { data: prevRows } = await ctx.client.from('cycle_records').select('payload').limit(24);
        const prevDates = (prevRows ?? [])
          .map((r) => String((r.payload as CycleRecordPayload)?.startDate ?? ''))
          .filter((d) => /^\d{4}-\d{2}-\d{2}$/.test(d) && d < startDate)
          .sort();
        const prevStart = prevDates[prevDates.length - 1];
        const computedGap = prevStart ? daysBetweenYMD(prevStart, startDate) : null;
        const derivedLen = computedGap !== null && computedGap >= 20 && computedGap <= 45 ? computedGap : 29;

        const id = `cycle-${startDate}`;
        const payload = {
          id,
          startDate,
          endDate: addDaysYMD(startDate, periodLength - 1),
          recordedPeriodEndDate: addDaysYMD(startDate, periodLength - 1),
          cycleLength: derivedLen,
          periodLength,
          flow: typeof args.flow === 'string' ? args.flow : 'sedang',
          pain: typeof args.pain === 'string' ? args.pain : 'ringan',
          mood: 'tenang',
          notes: typeof args.notes === 'string' && args.notes.trim() ? args.notes.trim() : 'Dicatat lewat Mimo.'
        };
        if (!ctx.dryRun) {
          const { error } = await ctx.client.from('cycle_records').upsert({ id, payload }, { onConflict: 'id' });
          if (error) return { ok: false, error: error.message };
        }
        return { ok: true, logged: payload };
      }

      if (action === 'log_biomarker') {
        const logDate = typeof args.start_date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(args.start_date.trim())
          ? args.start_date.trim()
          : ctx.todayYMD;
        const row: Record<string, unknown> = {
          log_date: logDate,
          source: 'mimo',
          updated_at: new Date().toISOString()
        };
        if (typeof args.flow === 'string') row.bleeding = args.flow;
        if (typeof args.cervical_mucus === 'string') row.cervical_mucus = args.cervical_mucus;
        if (typeof args.lh_test === 'string') row.lh_test = args.lh_test;
        if (typeof args.bbt_celsius === 'number' && args.bbt_celsius >= 34.5 && args.bbt_celsius <= 40.5) {
          row.bbt_celsius = Number(args.bbt_celsius.toFixed(2));
        }
        if (Array.isArray(args.symptoms)) {
          row.symptoms = args.symptoms.map((s) => String(s).trim()).filter(Boolean).slice(0, 12);
        }
        if (typeof args.notes === 'string' && args.notes.trim()) row.notes = args.notes.trim().slice(0, 300);

        if (!ctx.dryRun) {
          const { error } = await ctx.client.from('cycle_daily_logs').upsert(row, { onConflict: 'log_date' });
          if (error) return { ok: false, error: error.message };
        }
        return { ok: true, biomarkerLogged: row };
      }

      const [{ data: cycleRows }, { data: dailyRows }, { data: shiftRows }] = await Promise.all([
        ctx.client.from('cycle_records').select('payload').limit(36),
        ctx.client
          .from('cycle_daily_logs')
          .select('log_date,bleeding,cervical_mucus,lh_test,bbt_celsius,symptoms')
          .order('log_date', { ascending: false })
          .limit(120),
        ctx.client
          .from('work_shifts')
          .select('shift_date,shift_code')
          .eq('profile', 'Soffie')
          .gte('shift_date', addDaysYMD(ctx.todayYMD, -60))
          .limit(90)
      ]);
      const records = (cycleRows ?? []).map((r) => r.payload as CycleRecordPayload);
      const forecast = computeDeterministicCycleForecast(
        records,
        ctx.todayYMD,
        (dailyRows ?? []) as CycleDailyLogRow[],
        (shiftRows ?? []) as Array<{ shift_date?: string; shift_code?: string }>
      );
      if (!forecast) return { ok: true, hasData: false, message: 'Belum ada riwayat siklus tercatat.' };
      return { ok: true, hasData: true, today: ctx.todayYMD, forecast };
    }

    case 'wishlist_manage': {
      const action = String(args.action ?? 'list');
      const { data: rows } = await ctx.client.from('wishlist_places').select('id,payload').limit(60);
      const places = (rows ?? []).map((r) => r.payload as Record<string, unknown>);

      if (action === 'add') {
        const placeName = typeof args.name === 'string' ? args.name.trim() : '';
        if (!placeName) return { ok: false, error: 'Nama tempat wajib diisi.' };
        const id = `wplace-${Date.now()}`;
        const payload = {
          id,
          name: placeName.slice(0, 100),
          category: typeof args.category === 'string' ? args.category : 'kafe',
          area: typeof args.area === 'string' && args.area.trim() ? args.area.trim() : 'Semarang',
          budgetEstimate: typeof args.budget_estimate === 'string' ? args.budget_estimate : 'sedang',
          priority: typeof args.priority === 'string' ? args.priority : 'sedang',
          requestedBy: ctx.senderProfile,
          notes: typeof args.notes === 'string' ? args.notes.trim() : '',
          tags: ['Mimo'],
          createdAt: ctx.todayYMD,
          isVisited: false
        };
        if (!ctx.dryRun) {
          const { error } = await ctx.client.from('wishlist_places').insert({ id, payload });
          if (error) return { ok: false, error: error.message };
        }
        ctx.bestCard = {
          kind: 'wishlist',
          kickerLeft: 'Wishlist Baru',
          kickerRight: String(payload.area),
          title: payload.name,
          subtitle: payload.notes || `Ditambahkan oleh ${ctx.senderProfile}`,
          actionLabel: 'Buka Wishlist',
          actionTarget: 'wishlist',
          actionURL: null
        };
        return { ok: true, added: payload };
      }

      if (action === 'toggle_visited') {
        const q = String(args.name ?? '').toLowerCase().trim();
        const hit = places.find((p) => String(p.name ?? '').toLowerCase().includes(q));
        if (!hit) return { ok: false, error: `Tempat "${args.name}" tidak ditemukan di wishlist.` };
        const updated = { ...hit, isVisited: !Boolean(hit.isVisited) };
        if (!ctx.dryRun) {
          await ctx.client.from('wishlist_places').update({ payload: updated }).eq('id', String(hit.id));
        }
        return { ok: true, updated };
      }

      return {
        ok: true,
        total: places.length,
        unvisited: places.filter((p) => !p.isVisited).map((p) => ({
          name: p.name,
          area: p.area,
          category: p.category,
          priority: p.priority,
          budget: p.budgetEstimate
        })),
        visitedCount: places.filter((p) => Boolean(p.isVisited)).length
      };
    }

    case 'location_otw_resolve': {
      const [{ data: locs }, { data: places }] = await Promise.all([
        ctx.client.from('live_locations').select('*'),
        ctx.client.from('known_places').select('label,owner_scope,aliases,lat,lng')
      ]);
      const saveroLoc = (locs ?? []).find((l) => l.profile === 'Savero');
      const soffieLoc = (locs ?? []).find((l) => l.profile === 'Soffie');
      let distanceKm: number | null = null;
      if (saveroLoc && soffieLoc && !saveroLoc.ghost_mode && !soffieLoc.ghost_mode) {
        distanceKm = Number(haversineKm(saveroLoc.lat, saveroLoc.lng, soffieLoc.lat, soffieLoc.lng).toFixed(2));
      }

      const hint = String(args.destination_hint ?? '').toLowerCase().trim();
      const senderLoc = ctx.senderProfile === 'Savero' ? saveroLoc : soffieLoc;
      const partnerLoc = ctx.senderProfile === 'Savero' ? soffieLoc : saveroLoc;

      let resolvedTarget: { label: string; lat: number; lng: number; distKm?: number; etaMin?: number } | null = null;
      if (hint) {
        const knownHit = (places ?? []).find((p) =>
          String(p.label).toLowerCase().includes(hint) ||
          (Array.isArray(p.aliases) && p.aliases.some((a: string) => hint.includes(a.toLowerCase()) || a.toLowerCase().includes(hint)))
        );
        if (knownHit) {
          resolvedTarget = { label: knownHit.label, lat: knownHit.lat, lng: knownHit.lng };
        } else if (partnerLoc && !partnerLoc.ghost_mode && (hint.includes('soffie') || hint.includes('savero') || hint.includes('ketemu') || hint.includes('pacar') || hint.includes('sayang'))) {
          resolvedTarget = { label: ctx.partnerDisplayName, lat: partnerLoc.lat, lng: partnerLoc.lng };
        }
      }

      if (resolvedTarget && senderLoc) {
        const d = haversineKm(senderLoc.lat, senderLoc.lng, resolvedTarget.lat, resolvedTarget.lng);
        const roadKm = d * 1.28;
        const etaMin = Math.max(3, Math.round((roadKm / 26) * 60));
        resolvedTarget.distKm = Number(roadKm.toFixed(1));
        resolvedTarget.etaMin = etaMin;
        ctx.bestCard = {
          kind: 'route',
          kickerLeft: 'Estimasi Rute',
          kickerRight: `~${etaMin} mnt`,
          title: `${resolvedTarget.label} · ${resolvedTarget.distKm} km`,
          subtitle: 'Ketuk untuk lihat rute langsung di Peta',
          actionLabel: 'Buka Peta',
          actionTarget: 'peta',
          actionURL: null
        };
      }

      return {
        ok: true,
        savero: saveroLoc && !saveroLoc.ghost_mode
          ? { area: saveroLoc.area_label, battery: saveroLoc.battery_pct, moving: saveroLoc.is_moving_vehicle, destination: saveroLoc.destination_label, updatedAt: saveroLoc.updated_at }
          : { status: 'ghost_or_unavailable' },
        soffie: soffieLoc && !soffieLoc.ghost_mode
          ? { area: soffieLoc.area_label, battery: soffieLoc.battery_pct, moving: soffieLoc.is_moving_vehicle, destination: soffieLoc.destination_label, updatedAt: soffieLoc.updated_at }
          : { status: 'ghost_or_unavailable' },
        distanceBetweenKm: distanceKm,
        knownPlaces: (places ?? []).map((p) => ({ label: p.label, scope: p.owner_scope })),
        resolvedTarget
      };
    }

    case 'places_and_hotel': {
      const query = String(args.query ?? '').trim();
      const kind = String(args.kind ?? 'cafe');
      if (!query) return { ok: false, error: 'Query pencarian kosong.' };

      const checkin = typeof args.checkin_date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(args.checkin_date)
        ? args.checkin_date
        : ctx.todayYMD;
      const nights = Math.max(1, Math.min(7, Number(args.nights ?? 1) || 1));
      const checkout = addDaysYMD(checkin, nights);
      const agodaUrl = `https://www.agoda.com/search?city=19109&checkIn=${checkin}&checkOut=${checkout}&rooms=1&adults=2&los=${nights}`;
      const localizedQuery = query.toLowerCase().includes('semarang') || query.toLowerCase().includes('ungaran') || query.toLowerCase().includes('salatiga') || query.toLowerCase().includes('jogja') || query.toLowerCase().includes('solo') || query.toLowerCase().includes('jakarta') || query.toLowerCase().includes('bandung')
        ? query
        : `${query} Semarang`;

      let places: Array<{
        name: string;
        address: unknown;
        rating: unknown;
        reviews: unknown;
        openNow: unknown;
        summary: unknown;
        mapsUrl: unknown;
      }> = [];
      let placesError: string | null = null;

      if (ctx.googleMapsApiKey) {
        try {
          const { data: locs } = await ctx.client
            .from('live_locations')
            .select('profile,lat,lng')
            .eq('profile', ctx.senderProfile)
            .limit(1);
          const centerLat = locs?.[0]?.lat ?? -7.0051;
          const centerLng = locs?.[0]?.lng ?? 110.4381;

          const res = await fetch('https://places.googleapis.com/v1/places:searchText', {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': ctx.googleMapsApiKey,
              'X-Goog-FieldMask': 'places.displayName,places.formattedAddress,places.rating,places.userRatingCount,places.regularOpeningHours.openNow,places.googleMapsUri,places.editorialSummary'
            },
            signal: AbortSignal.timeout(9000),
            body: JSON.stringify({
              textQuery: localizedQuery,
              maxResultCount: 6,
              locationBias: {
                circle: { center: { latitude: centerLat, longitude: centerLng }, radius: 15000 }
              }
            })
          });

          if (res.ok) {
            const data = await res.json();
            places = (Array.isArray(data?.places) ? data.places : []).map((p: Record<string, unknown>) => ({
              name: (p.displayName as { text?: string } | undefined)?.text ?? '',
              address: p.formattedAddress ?? '',
              rating: p.rating ?? null,
              reviews: p.userRatingCount ?? 0,
              openNow: (p.regularOpeningHours as { openNow?: boolean } | undefined)?.openNow ?? null,
              summary: (p.editorialSummary as { text?: string } | undefined)?.text ?? null,
              mapsUrl: p.googleMapsUri ?? null
            }));
          } else {
            placesError = `Google Places HTTP ${res.status}`;
          }
        } catch (err) {
          placesError = err instanceof Error ? err.message : 'Google Places error';
        }
      }

      const wantsGroundedVibe =
        places.length === 0 ||
        /rekomen|cozy|estetik|hits|baru|nugas|date|enak|terbaik|hidden gem|viral|instagramable|murah|24 jam|buka malam|view|sunset|romantis|staycation|promo|diskon|agoda|voucher|cashback/i.test(query);

      let groundedSummary: string | null = null;
      let groundedSources: Array<{ title: string; uri: string }> = [];
      let groundingError: string | null = null;

      if (wantsGroundedVibe && ctx.geminiApiKey) {
        const groundingPrompt = [
          `Cari menggunakan Google Search rekomendasi nyata dan masih buka untuk: "${localizedQuery}".`,
          'Berikan 4 sampai 5 tempat terbaik yang benar-benar ada (jangan mengarang).',
          'Format tiap baris dengan ringkas: - Nama Tempat (Area/Jalan): keunggulan/suasana singkat, perkiraan jam buka atau harga bila ada.',
          'Jawab langsung dalam Bahasa Indonesia ringkas tanpa basa-basi.'
        ].join('\n');

        const grounded = await runGeminiGoogleSearchGrounding({
          geminiApiKey: ctx.geminiApiKey,
          prompt: groundingPrompt,
          ctx
        });
        if (grounded.ok) {
          groundedSummary = grounded.summary;
          groundedSources = grounded.sources;
        } else {
          groundingError = grounded.error ?? 'Google Search Grounding gagal';
        }
      }

      if (places.length > 0) {
        const top = places[0];
        ctx.bestCard = {
          kind: kind === 'hotel' ? 'hotel' : 'place',
          kickerLeft: kind === 'hotel' ? 'Rekomendasi Hotel' : 'Rekomendasi Tempat',
          kickerRight: top.rating ? `★ ${top.rating}` : null,
          title: top.name,
          subtitle: String(top.address).slice(0, 90),
          actionLabel: kind === 'hotel' ? 'Cek Agoda' : 'Buka Maps',
          actionTarget: kind === 'hotel' ? 'agoda' : null,
          actionURL: kind === 'hotel' ? agodaUrl : (top.mapsUrl ? String(top.mapsUrl) : null)
        };
      } else if (groundedSummary) {
        const topName = extractFirstRecommendedPlaceName(groundedSummary) ?? localizedQuery;
        const mapsSearchUrl = `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(
          topName.toLowerCase().includes('semarang') ? topName : `${topName} Semarang`
        )}`;
        ctx.bestCard = {
          kind: kind === 'hotel' ? 'hotel' : 'place',
          kickerLeft: kind === 'hotel' ? 'Rekomendasi Hotel' : 'Rekomendasi · Google Search',
          kickerRight: groundedSources.length > 0 ? `${groundedSources.length} sumber` : 'Live',
          title: topName,
          subtitle: 'Ketuk untuk lihat lokasi & ulasan langsung di Google Maps',
          actionLabel: kind === 'hotel' ? 'Cek Agoda' : 'Buka Maps',
          actionTarget: kind === 'hotel' ? 'agoda' : null,
          actionURL: kind === 'hotel' ? agodaUrl : mapsSearchUrl
        };
      }

      const succeeded = places.length > 0 || Boolean(groundedSummary);
      return {
        ok: succeeded,
        source: places.length > 0 && groundedSummary
          ? 'google_places+google_search'
          : (places.length > 0 ? 'google_places' : (groundedSummary ? 'google_search_grounding' : 'none')),
        places,
        groundedSummary,
        sources: groundedSources,
        agodaUrl: kind === 'hotel' ? agodaUrl : null,
        error: succeeded ? undefined : (groundingError || placesError || 'Tidak ditemukan hasil tempat.')
      };
    }

    case 'web_search': {
      const query = String(args.query ?? '').trim();
      if (!query) return { ok: false, error: 'Query pencarian web kosong.' };

      const groundingPrompt = [
        `Lakukan pencarian Google Search yang akurat dan terbaru (hari ini ${ctx.todayYMD}) untuk: "${query}".`,
        'Ringkas fakta penting, nama tempat/acara, alamat/waktu, atau rekomendasi secara padat, jelas, dan faktual dalam Bahasa Indonesia tanpa mengarang.'
      ].join('\n');

      const grounded = await runGeminiGoogleSearchGrounding({
        geminiApiKey: ctx.geminiApiKey,
        prompt: groundingPrompt,
        ctx
      });

      if (!grounded.ok) {
        return { ok: false, error: grounded.error ?? 'Pencarian Google belum tersedia saat ini.' };
      }

      if (!ctx.bestCard && grounded.sources.length > 0) {
        const firstSource = grounded.sources[0];
        ctx.bestCard = {
          kind: 'place',
          kickerLeft: 'Google Search',
          kickerRight: `${grounded.sources.length} sumber`,
          title: firstSource.title.slice(0, 64),
          subtitle: query.slice(0, 80),
          actionLabel: 'Buka Sumber',
          actionTarget: null,
          actionURL: firstSource.uri
        };
      }

      return {
        ok: true,
        source: 'google_search_grounding',
        summary: grounded.summary,
        sources: grounded.sources,
        searchQueries: grounded.searchQueries
      };
    }

    case 'cinema_search_tix': {
      const action = String(args.action ?? 'live_showtimes');
      const { data: catalog } = await ctx.client
        .from('shared_media_catalog')
        .select('kind,payload')
        .in('kind', ['movie', 'tv'])
        .limit(40);

      const watchlist = (catalog ?? [])
        .map((r) => r.payload as Record<string, unknown>)
        .filter((m) => m.status === 'watchlist' || m.status === 'watching')
        .slice(0, 20)
        .map((m) => ({
          title: String(m.title ?? '').trim(),
          year: m.year ?? null,
          status: String(m.status ?? 'watchlist'),
          rating: m.rating ?? null
        }))
        .filter((m) => m.title.length > 0);

      const cinemaWebUrl = 'https://jadwalnonton.com/bioskop/di-semarang/';

      if (action === 'live_showtimes') {
        const movieQuery = String(args.movie_query ?? '').trim();
        const result = await fetchSemarangCinemaShowtimes({
          todayYMD: ctx.todayYMD,
          query: movieQuery,
          watchlistTitles: watchlist.map((w) => w.title)
        });

        ctx.bestCard = result.card;

        if (result.ok && result.movies.length > 0) {
          return {
            ok: true,
            mode: 'live_showtimes',
            date: result.date,
            theatersChecked: result.theatersChecked,
            count: result.movies.length,
            nowPlaying: result.movies.map((m) => ({
              title: m.title,
              details: m.details,
              price: m.price,
              inWatchlist: m.inWatchlist
            })),
            matchedWatchlist: result.matchedWatchlist.map((m) => m.title),
            watchlistNote: result.matchedWatchlist.length > 0
              ? `Ada ${result.matchedWatchlist.length} film dari Watchlist yang benar-benar sedang tayang hari ini: ${result.matchedWatchlist.map((m) => m.title).join(', ')}.`
              : 'Tidak ada film dari Watchlist yang sedang tayang hari ini — DILARANG menyebut film Watchlist yang tidak tayang.',
            sourceUrl: result.sourceUrl
          };
        }

        return {
          ok: false,
          mode: 'live_showtimes',
          date: result.date,
          error: 'Jadwal tayang live Semarang belum sempat ditarik saat ini. Sarankan user membuka tombol jadwal bioskop pada kartu (JANGAN menyebut film dari Watchlist).',
          sourceUrl: result.sourceUrl
        };
      }

      // Explicit `action === 'watchlist'` ONLY when user specifically asks for their saved Watchlist
      const wlRows = watchlist.slice(0, 8).map((w) => {
        const meta = [w.year ? String(w.year) : '', w.status === 'watching' ? 'Sedang ditonton' : 'Watchlist']
          .filter(Boolean)
          .join(' · ');
        return `MOVIE|${w.title}|${meta}|WATCHLIST`;
      });

      ctx.bestCard = {
        kind: 'cinema',
        kickerLeft: 'Watchlist Berdua',
        kickerRight: `${watchlist.length} film`,
        title: watchlist.length > 0 ? 'Daftar Watchlist Tersimpan' : 'Watchlist Masih Kosong',
        subtitle: wlRows.length > 0
          ? wlRows.join('\n')
          : 'Belum ada film di watchlist. Tambahkan lewat tab Agenda → Sinema.',
        actionLabel: 'Lihat Jadwal Bioskop Semarang',
        actionTarget: 'cinema_web',
        actionURL: cinemaWebUrl
      };
      return { ok: true, mode: 'watchlist', watchlist, sourceUrl: cinemaWebUrl };
    }

    case 'memory_search': {
      const q = String(args.query ?? '').trim();
      if (!q) return { ok: true, messages: [], pins: [] };

      const [{ data: msgs }, { data: pins }, { data: gallery }] = await Promise.all([
        ctx.client
          .from('chat_messages')
          .select('sender_role,body,created_at')
          .ilike('body', `%${q.slice(0, 60)}%`)
          .order('created_at', { ascending: false })
          .limit(10),
        ctx.client.from('memory_pins').select('payload').limit(40),
        ctx.client.from('couple_gallery_memories').select('caption,location_label,created_at').order('created_at', { ascending: false }).limit(20)
      ]);

      const lowerQ = q.toLowerCase();
      const matchedPins = (pins ?? [])
        .map((p) => p.payload as Record<string, unknown>)
        .filter((p) =>
          String(p.title ?? '').toLowerCase().includes(lowerQ) ||
          String(p.description ?? '').toLowerCase().includes(lowerQ) ||
          (Array.isArray(p.tags) && p.tags.some((t: string) => t.toLowerCase().includes(lowerQ)))
        )
        .slice(0, 6)
        .map((p) => ({ title: p.title, date: p.date, description: String(p.description ?? '').slice(0, 160) }));

      return {
        ok: true,
        matchedMessages: msgs ?? [],
        matchedPins,
        recentGallery: (gallery ?? []).slice(0, 5)
      };
    }

    case 'reminder_schedule': {
      const action = String(args.action ?? 'list');
      if (action === 'create') {
        const title = String(args.title ?? '').trim().slice(0, 180);
        const fireAt = String(args.fire_at_iso ?? '').trim();
        if (!title || !fireAt) return { ok: false, error: 'Judul dan waktu pengingat wajib diisi.' };
        const target = ['Savero', 'Soffie', 'Berdua'].includes(String(args.target_profile))
          ? String(args.target_profile)
          : 'Berdua';
        const repeat = ['once', 'daily', 'weekly'].includes(String(args.repeat_rule))
          ? String(args.repeat_rule)
          : 'once';
        if (!ctx.dryRun) {
          const { error } = await ctx.client.from('couple_reminders').insert({
            title,
            fire_at: fireAt,
            target_profile: target,
            repeat_rule: repeat,
            created_by: 'Mimo'
          });
          if (error) return { ok: false, error: error.message };
        }
        ctx.bestCard = {
          kind: 'reminder',
          kickerLeft: 'Pengingat Aktif',
          kickerRight: target,
          title,
          subtitle: fireAt.replace('T', ' ').slice(0, 16) + ' WIB',
          actionLabel: 'Lihat Agenda',
          actionTarget: 'agenda',
          actionURL: null
        };
        return { ok: true, created: { title, fireAt, target, repeat } };
      }

      if (action === 'create_schedule_batch') {
        const scheduleTitle = String(args.schedule_title ?? args.title ?? 'Jadwal Rapi').trim().slice(0, 60);
        const target = ['Savero', 'Soffie', 'Berdua'].includes(String(args.target_profile))
          ? String(args.target_profile)
          : 'Berdua';
        const rawItems = Array.isArray(args.items) ? (args.items as Array<Record<string, unknown>>) : [];
        if (rawItems.length === 0) return { ok: false, error: 'Daftar jadwal kosong.' };

        const lines: string[] = [];
        let remindersCreated = 0;
        const leadMin = Math.max(15, Math.min(180, ctx.reminderLeadMinutes ?? 60));

        for (const it of rawItems.slice(0, 14)) {
          const dayLbl = String(it.day_or_date ?? '').trim().slice(0, 24);
          const textLbl = String(it.label ?? '').trim().slice(0, 70);
          if (!dayLbl || !textLbl) continue;
          lines.push(`${dayLbl}|${textLbl}`);

          if (!ctx.dryRun && ctx.enableReminders && typeof it.fire_at_iso === 'string' && it.fire_at_iso.trim()) {
            const startMs = Date.parse(it.fire_at_iso.trim());
            if (Number.isFinite(startMs)) {
              const fireMs = startMs - leadMin * 60 * 1000;
              const rep = ['once', 'daily', 'weekly'].includes(String(it.repeat_rule)) ? String(it.repeat_rule) : 'once';
              if (fireMs > Date.now() || rep !== 'once') {
                const { error: rErr } = await ctx.client.from('couple_reminders').insert({
                  title: `${textLbl} (${target})`.slice(0, 160),
                  fire_at: new Date(Math.max(Date.now() + 60000, fireMs)).toISOString(),
                  target_profile: target,
                  repeat_rule: rep,
                  is_done: false,
                  created_by: 'Mimo'
                });
                if (!rErr) remindersCreated++;
              }
            }
          }
        }

        if (lines.length === 0) return { ok: false, error: 'Tidak ada baris jadwal yang valid.' };

        ctx.bestCard = {
          kind: 'schedule',
          kickerLeft: `Jadwal ${target} · ${lines.length} item`,
          kickerRight: remindersCreated > 0 ? `🔔 ${remindersCreated} pengingat` : (ctx.enableReminders ? '🔔 Pengingat Aktif' : 'Tersimpan'),
          title: scheduleTitle,
          subtitle: lines.join('\n'),
          actionLabel: 'Buka Agenda & Pengingat',
          actionTarget: 'agenda',
          actionURL: null
        };
        return { ok: true, savedCount: lines.length, remindersCreated, target, scheduleTitle };
      }

      if (action === 'complete' && typeof args.reminder_id === 'string') {
        if (!ctx.dryRun) {
          await ctx.client.from('couple_reminders').update({ is_done: true }).eq('id', args.reminder_id);
        }
        return { ok: true, completedId: args.reminder_id };
      }

      const { data: rems } = await ctx.client
        .from('couple_reminders')
        .select('id,title,fire_at,target_profile,repeat_rule')
        .eq('is_done', false)
        .order('fire_at', { ascending: true })
        .limit(15);
      return { ok: true, reminders: rems ?? [] };
    }

    case 'couple_action_log': {
      const action = String(args.action ?? 'couple_status');
      if (action === 'save_known_place') {
        const label = String(args.place_label ?? '').trim();
        const lat = Number(args.lat);
        const lng = Number(args.lng);
        if (!label || !Number.isFinite(lat) || !Number.isFinite(lng)) {
          return { ok: false, error: 'Label, lat, dan lng valid diperlukan.' };
        }
        const scope = ['Savero', 'Soffie', 'Berdua'].includes(String(args.owner_scope)) ? String(args.owner_scope) : 'Berdua';
        if (!ctx.dryRun) {
          await ctx.client.from('known_places').insert({
            owner_scope: scope,
            label: label.slice(0, 80),
            aliases: [label.toLowerCase()],
            lat,
            lng,
            radius_m: 120
          });
        }
        return { ok: true, savedPlace: { label, scope, lat, lng } };
      }

      if (action === 'add_active_fact') {
        const fact = String(args.fact_text ?? '').trim();
        if (!fact) return { ok: false, error: 'fact_text kosong.' };
        const expires = typeof args.fact_expires_ymd === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(args.fact_expires_ymd)
          ? args.fact_expires_ymd
          : addDaysYMD(ctx.todayYMD, 7);
        if (!ctx.dryRun) {
          const { data: mem } = await ctx.client.from('couple_memory_core').select('active_facts_json').eq('id', 'main').single();
          const current = Array.isArray(mem?.active_facts_json) ? mem.active_facts_json : [];
          const next = [
            ...current.filter((f: { expires_at?: string }) => !f.expires_at || f.expires_at >= ctx.todayYMD).slice(-14),
            { fact: fact.slice(0, 160), expires_at: expires, added_by: ctx.senderProfile }
          ];
          await ctx.client.from('couple_memory_core').update({ active_facts_json: next, updated_at: new Date().toISOString() }).eq('id', 'main');
        }
        return { ok: true, savedFact: fact, expires };
      }

      if (action === 'prepare_meeting_confirm') {
        ctx.bestCard = {
          kind: 'confirm',
          kickerLeft: 'Konfirmasi Pertemuan',
          kickerRight: ctx.todayYMD,
          title: 'Catat Pertemuan Hari Ini',
          subtitle: 'Ketuk untuk membuka Hati Cair & kunci streak bertemu hari ini',
          actionLabel: 'Buka Kita',
          actionTarget: 'kita',
          actionURL: null
        };
        return { ok: true, prepared: true };
      }

      // Fixed column names: profile_daily_heart_progress(progress_date) & meeting_confirmations(meeting_date)
      const [{ data: hearts }, { data: meetings }] = await Promise.all([
        ctx.client
          .from('profile_daily_heart_progress')
          .select('profile,percentage,updated_at')
          .eq('progress_date', ctx.todayYMD),
        ctx.client
          .from('meeting_confirmations')
          .select('profile,meeting_date,confirmed_at')
          .eq('meeting_date', ctx.todayYMD)
      ]);
      return {
        ok: true,
        today: ctx.todayYMD,
        heartProgressToday: hearts ?? [],
        meetingConfirmationsToday: meetings ?? []
      };
    }

    default:
      return { ok: false, error: `Tool ${name} tidak dikenal.` };
  }
}
