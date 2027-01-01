import { requireCoupleOrCronAuth } from '../_shared/auth.ts';
import { addDaysYMD, corsHeaders, isoToJakartaYMD, jakartaNowParts, json } from '../_shared/cors.ts';
import {
  computeDeterministicCycleForecast,
  type CycleDailyLogRow,
  type CycleRecordPayload
} from '../_shared/cycleForecast.ts';
import { runGeminiGoogleSearchGrounding } from '../_shared/geminiGrounding.ts';

type CoupleMember = 'Savero' | 'Soffie';

interface BriefingRequestBody {
  targetProfile?: 'Savero' | 'Soffie' | 'both';
  force?: boolean;
  sendPush?: boolean;
}

interface DailyWeatherSummary {
  tempNowC: number;
  tempMaxC: number;
  tempMinC: number;
  rainProbPct: number;
  weatherCode: number;
  labelId: string;
  adviceId: string;
}

function wmoToLabelAndAdvice(code: number, rainProb: number): { labelId: string; adviceId: string } {
  if ([95, 96, 99].includes(code)) {
    return { labelId: 'Berpotensi petir', adviceId: 'Siapkan jas hujan & hati-hati di jalan' };
  }
  if ([65, 67, 82].includes(code)) {
    return { labelId: 'Hujan deras', adviceId: 'Wajib bawa jas hujan atau payung' };
  }
  if ([61, 63, 66, 80, 81].includes(code) || rainProb >= 60) {
    return { labelId: 'Berpeluang hujan', adviceId: 'Sedia payung atau jas hujan ya' };
  }
  if ([51, 53, 55, 56, 57].includes(code) || rainProb >= 40) {
    return { labelId: 'Gerimis ringan', adviceId: 'Bawa jas hujan buat jaga-jaga' };
  }
  if ([45, 48].includes(code)) {
    return { labelId: 'Berkabut tipis', adviceId: 'Hati-hati berkendara pagi ini' };
  }
  if (code === 3) {
    return { labelId: 'Mendung nyaman', adviceId: 'Enak buat aktivitas, tetap bawa jaket tipis' };
  }
  if (code === 1 || code === 2) {
    return { labelId: 'Cerah berawan', adviceId: 'Cuaca cukup bersahabat hari ini' };
  }
  return { labelId: 'Cerah hangat', adviceId: 'Jangan lupa minum air cukup & sunscreen' };
}

async function fetchOpenMeteoDaily(lat: number, lng: number): Promise<DailyWeatherSummary | null> {
  try {
    const url =
      `https://api.open-meteo.com/v1/forecast?latitude=${lat.toFixed(4)}&longitude=${lng.toFixed(4)}` +
      '&current=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=Asia%2FJakarta&forecast_days=1';
    const res = await fetch(url, { signal: AbortSignal.timeout(6000) });
    if (!res.ok) return null;
    const j = await res.json();
    const tempNowC = Math.round(Number(j?.current?.temperature_2m ?? j?.daily?.temperature_2m_max?.[0] ?? 28));
    const tempMaxC = Math.round(Number(j?.daily?.temperature_2m_max?.[0] ?? tempNowC + 3));
    const tempMinC = Math.round(Number(j?.daily?.temperature_2m_min?.[0] ?? tempNowC - 3));
    const rainProbPct = Math.round(Number(j?.daily?.precipitation_probability_max?.[0] ?? 0));
    const weatherCode = Number(j?.daily?.weather_code?.[0] ?? j?.current?.weather_code ?? 1);
    const { labelId, adviceId } = wmoToLabelAndAdvice(weatherCode, rainProbPct);
    return { tempNowC, tempMaxC, tempMinC, rainProbPct, weatherCode, labelId, adviceId };
  } catch {
    return null;
  }
}

function shiftCodeLabel(code?: string | null): string {
  switch (code) {
    case 'pagi': return 'Shift Pagi (07:00–14:00)';
    case 'siang': return 'Shift Siang (14:00–21:00)';
    case 'malam': return 'Shift Malam (21:00–07:00)';
    case 'lepas_jaga': return 'Lepas Jaga (istirahat sampai sore)';
    case 'libur': return 'Libur penuh';
    default: return 'Belum tercatat';
  }
}

function formatIndoDate(ymd: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(ymd);
  if (!m) return ymd;
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), 5, 0, 0));
  const days = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return `${days[d.getUTCDay()]}, ${Number(m[3])} ${months[Number(m[2]) - 1]}`;
}

function randomAsciiIV(): string {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  let out = '';
  for (let i = 0; i < 16; i++) out += chars[bytes[i] % chars.length];
  return out;
}

function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary);
}

async function encryptBarkPayloadAES(payloadJson: string, rawKey: string): Promise<{ ciphertext: string; iv: string } | null> {
  const keyBytes = new TextEncoder().encode(rawKey);
  if (keyBytes.length !== 16 && keyBytes.length !== 24 && keyBytes.length !== 32) return null;
  const ivStr = randomAsciiIV();
  const ivBytes = new TextEncoder().encode(ivStr);
  const cryptoKey = await crypto.subtle.importKey('raw', keyBytes, { name: 'AES-CBC' }, false, ['encrypt']);
  const encryptedBuf = await crypto.subtle.encrypt({ name: 'AES-CBC', iv: ivBytes }, cryptoKey, new TextEncoder().encode(payloadJson));
  return { ciphertext: bytesToBase64(new Uint8Array(encryptedBuf)), iv: ivStr };
}

function sanitizeServerUrl(raw: string | null | undefined): string {
  const trimmed = (raw ?? '').trim().replace(/\/+$/, '');
  if (!trimmed || (!trimmed.startsWith('https://') && !trimmed.startsWith('http://'))) {
    return 'https://api.day.app';
  }
  return trimmed;
}

async function sendBarkBriefingPush(params: {
  endpoint: Record<string, unknown> | undefined;
  supabaseUrl: string;
  title: string;
  subtitle: string;
  body: string;
}): Promise<boolean> {
  const { endpoint, supabaseUrl, title, subtitle, body } = params;
  if (!endpoint) return false;
  const enabled = endpoint.enabled !== false;
  const briefingEnabled = endpoint.briefing_enabled !== false;
  const deviceKey = String(endpoint.bark_device_key ?? '').trim();
  if (!enabled || !briefingEnabled || !deviceKey) return false;

  if (endpoint.muted_until) {
    const muted = new Date(String(endpoint.muted_until));
    if (muted.getTime() > Date.now()) return false;
  }

  const baseStorageUrl = supabaseUrl.replace(/\/+$/, '') + '/storage/v1/object/public/push-icons';
  const barkPayload: Record<string, unknown> = {
    title: title.slice(0, 72),
    subtitle: subtitle.slice(0, 72),
    body: body.slice(0, 260),
    icon: `${baseStorageUrl}/couple.png`,
    url: 'saverosoffie://chat?thread=mimo',
    group: 'MimoBriefing',
    level: 'active'
  };

  const serverUrl = sanitizeServerUrl(endpoint.bark_server_url as string | null);
  const aesKey = String(endpoint.bark_aes_key ?? '').trim();
  let requestBody: Record<string, unknown>;
  if (aesKey.length === 16 || aesKey.length === 24 || aesKey.length === 32) {
    const enc = await encryptBarkPayloadAES(JSON.stringify(barkPayload), aesKey);
    requestBody = enc ? { device_key: deviceKey, ciphertext: enc.ciphertext, iv: enc.iv } : { device_key: deviceKey, ...barkPayload };
  } else {
    requestBody = { device_key: deviceKey, ...barkPayload };
  }

  try {
    const res = await fetch(`${serverUrl}/push`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
      signal: AbortSignal.timeout(8000),
      body: JSON.stringify(requestBody)
    });
    return res.ok;
  } catch {
    return false;
  }
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const auth = await requireCoupleOrCronAuth(request, {
    allowCron: true,
    unauthMessage: 'Harap login terlebih dahulu.',
    forbiddenMessage: 'Khusus anggota pasangan Savero & Soffie.'
  });
  if (!auth.ok) return auth.response;

  const { client, isCronServiceCall, supabaseUrl } = auth;

  let reqBody: BriefingRequestBody = {};
  try {
    reqBody = (await request.json()) as BriefingRequestBody;
  } catch {
    // empty body allowed for cron
  }

  const targetList: CoupleMember[] =
    reqBody.targetProfile === 'Savero'
      ? ['Savero']
      : reqBody.targetProfile === 'Soffie'
        ? ['Soffie']
        : ['Savero', 'Soffie'];
  const force = Boolean(reqBody.force);
  const sendPush = reqBody.sendPush !== false;

  const nowJkt = jakartaNowParts();
  const todayYMD = nowJkt.dateYMD;
  const tomorrowYMD = addDaysYMD(todayYMD, 1);
  const dateDisplay = formatIndoDate(todayYMD);
  const todayStartIso = `${todayYMD}T00:00:00+07:00`;

  // Gather ALL live couple data in ONE parallel round-trip!
  const [
    { data: shiftRows },
    { data: cycleRows },
    { data: dailyLogRows },
    { data: reminderRows },
    { data: moviePlanRow },
    { data: liveLocRows },
    { data: eventRows },
    { data: coreRow },
    { data: endpointRows },
    { data: existingBriefings }
  ] = await Promise.all([
    client
      .from('work_shifts')
      .select('shift_date,shift_code,start_time,end_time,rotation_label,notes')
      .eq('profile', 'Soffie')
      .gte('shift_date', todayYMD)
      .lte('shift_date', addDaysYMD(todayYMD, 3))
      .order('shift_date', { ascending: true }),
    client.from('cycle_records').select('payload').limit(12),
    client.from('cycle_daily_logs').select('log_date,cervical_mucus,lh_test,bbt_celsius,pain,flow,symptoms').order('log_date', { ascending: false }).limit(21),
    client
      .from('couple_reminders')
      .select('id,title,fire_at,target_profile,is_done')
      .eq('is_done', false)
      .gte('fire_at', todayStartIso)
      .lte('fire_at', `${tomorrowYMD}T23:59:59+07:00`)
      .order('fire_at', { ascending: true })
      .limit(8),
    client.from('movie_night_plans').select('movie_title,scheduled_for,status').neq('status', 'cancelled').order('updated_at', { ascending: false }).limit(1).maybeSingle(),
    client.from('live_locations').select('profile,lat,lng,area_label'),
    client
      .from('chat_messages')
      .select('event_json,created_at')
      .eq('message_kind', 'event')
      .eq('deleted_for_everyone', false)
      .order('created_at', { ascending: false })
      .limit(10),
    client.from('couple_memory_core').select('active_facts_json').eq('id', 'main').maybeSingle(),
    client.from('push_endpoints').select('profile,bark_device_key,bark_server_url,bark_aes_key,enabled,briefing_enabled,muted_until'),
    client
      .from('chat_messages')
      .select('id,thread_id,card_json,created_at')
      .in('thread_id', ['mimo_savero', 'mimo_soffie'])
      .eq('sender_role', 'Mimo')
      .eq('message_kind', 'card')
      .gte('created_at', todayStartIso)
      .order('created_at', { ascending: false })
      .limit(8)
  ]);

  const endpointByProfile = new Map<string, Record<string, unknown>>();
  for (const ep of endpointRows ?? []) {
    endpointByProfile.set(String(ep.profile), ep as Record<string, unknown>);
  }

  // Filter out profiles that opted out of scheduled cron briefing OR already received today's briefing
  const existingThreadsToday = new Set<string>(
    (existingBriefings ?? [])
      .filter((r) => (r.card_json as { kind?: string } | null)?.kind === 'briefing')
      .map((r) => String(r.thread_id))
  );

  const activeTargets = targetList.filter((member) => {
    const threadId = member === 'Savero' ? 'mimo_savero' : 'mimo_soffie';
    if (!force && existingThreadsToday.has(threadId)) return false;
    if (isCronServiceCall) {
      const ep = endpointByProfile.get(member);
      if (ep && ep.briefing_enabled === false) return false;
    }
    return true;
  });

  if (activeTargets.length === 0) {
    return json({ ok: true, skipped: true, reason: 'already_sent_or_disabled', dateYMD: todayYMD });
  }

  // Fetch free Open-Meteo daily forecast for Semarang / actual live coordinates
  const locByProfile = new Map<string, { lat: number; lng: number; area: string }>();
  for (const row of liveLocRows ?? []) {
    const lat = Number(row.lat);
    const lng = Number(row.lng);
    if (Number.isFinite(lat) && Number.isFinite(lng)) {
      locByProfile.set(String(row.profile), {
        lat,
        lng,
        area: String(row.area_label ?? 'Semarang')
      });
    }
  }
  const defaultCoord = { lat: -7.0051, lng: 110.4381, area: 'Semarang' };
  const saveroCoord = locByProfile.get('Savero') ?? defaultCoord;
  const soffieCoord = locByProfile.get('Soffie') ?? saveroCoord;

  const sameArea =
    Math.abs(saveroCoord.lat - soffieCoord.lat) < 0.08 &&
    Math.abs(saveroCoord.lng - soffieCoord.lng) < 0.08;

  // Public-only Daily Google Search Grounding (Cafes in Semarang + Active Agoda / Dining Promos)
  // Strictly ZERO private couple data leaves Supabase — only public Semarang & promo queries!
  const geminiApiKey = Deno.env.get('GEMINI_API_KEY')?.trim();
  const [saveroWeather, soffieWeatherRaw, dailyDiscover] = await Promise.all([
    fetchOpenMeteoDaily(saveroCoord.lat, saveroCoord.lng),
    sameArea ? Promise.resolve(null) : fetchOpenMeteoDaily(soffieCoord.lat, soffieCoord.lng),
    geminiApiKey
      ? runGeminiGoogleSearchGrounding({
          geminiApiKey,
          prompt: [
            `Hari ini ${dateDisplay} (${todayYMD}). Cari info publik terbaru lewat Google Search:`,
            '1) Satu rekomendasi kafe atau tempat makan cozy/hits yang sedang ramai di Semarang (sebut nama tempat + area + 1 keunggulan singkat).',
            '2) Satu promo aktif hari ini dari Agoda hotel Indonesia/Semarang atau promo kopi/makan populer (sebut detail diskon/promo singkat).',
            'Jawab WAJIB tepat 2 baris polos tanpa markdown:',
            'KAFE: <isi maksimal 95 karakter>',
            'PROMO: <isi maksimal 95 karakter>'
          ].join('\n'),
          maxOutputTokens: 260,
          temperature: 0.3,
          timeoutMs: 11000
        }).catch(() => null)
      : Promise.resolve(null)
  ]);
  const soffieWeather = sameArea ? saveroWeather : (soffieWeatherRaw ?? saveroWeather);

  let groundedCafeLine = '';
  let groundedPromoLine = '';
  if (dailyDiscover?.ok && dailyDiscover.summary) {
    const cleanLines = dailyDiscover.summary
      .replace(/\*\*/g, '')
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean);
    for (const ln of cleanLines) {
      const mCafe = ln.match(/^KAFE\s*[:\-]\s*(.+)$/i);
      if (mCafe && !groundedCafeLine) groundedCafeLine = mCafe[1].trim().slice(0, 120);
      const mPromo = ln.match(/^PROMO\s*[:\-]\s*(.+)$/i);
      if (mPromo && !groundedPromoLine) groundedPromoLine = mPromo[1].trim().slice(0, 120);
    }
  }

  // Deterministic Shift, Cycle & Agenda context
  const todayShift = (shiftRows ?? []).find((s) => s.shift_date === todayYMD);
  const tomorrowShift = (shiftRows ?? []).find((s) => s.shift_date === tomorrowYMD);
  const todayShiftText = todayShift
    ? `${shiftCodeLabel(todayShift.shift_code)}${todayShift.rotation_label ? ` · ${todayShift.rotation_label}` : ''}`
    : 'Belum ada jadwal shift tercatat';
  const tomorrowShiftText = tomorrowShift ? shiftCodeLabel(tomorrowShift.shift_code) : null;

  let qualityTimeHint = 'Cari waktu senggang sore/malam buat ngobrol hangat.';
  if (todayShift?.shift_code === 'libur') qualityTimeHint = 'Soffie libur penuh hari ini — pas banget buat quality time!';
  else if (todayShift?.shift_code === 'pagi') qualityTimeHint = 'Soffie lepas shift Pagi jam 14:00 — sore cocok buat ketemu!';
  else if (todayShift?.shift_code === 'lepas_jaga') qualityTimeHint = 'Soffie lepas jaga — kasih waktu istirahat sampai sore dulu ya.';
  else if (todayShift?.shift_code === 'malam') qualityTimeHint = 'Soffie shift Malam (21:00) — bisa ketemu siang/sore sebelum berangkat.';
  else if (todayShift?.shift_code === 'siang') qualityTimeHint = 'Soffie shift Siang (14:00–21:00) — pagi atau malam habis pulang bisa call.';

  const forecast = computeDeterministicCycleForecast(
    (cycleRows ?? []).map((r) => r.payload as CycleRecordPayload),
    todayYMD,
    (dailyLogRows ?? []) as CycleDailyLogRow[],
    (shiftRows ?? []) as Array<{ shift_date?: string; shift_code?: string }>
  );

  let cycleHintSavero = '';
  let cycleHintSoffie = '';
  if (forecast && !forecast.isLikelySkippedLog) {
    if (forecast.isCurrentlyOnPeriod) {
      cycleHintSavero = `Soffie sedang haid (hari ke-${forecast.cycleDay}) — siapin perhatian ekstra & minuman hangat.`;
      cycleHintSoffie = `Hari ke-${forecast.cycleDay} siklus — jangan lupa kompres hangat, air cukup, dan jangan terlalu capek ya.`;
    } else if (forecast.daysUntilNextPeriod >= 0 && forecast.daysUntilNextPeriod <= 3) {
      const when = forecast.daysUntilNextPeriod === 0 ? 'hari ini' : `${forecast.daysUntilNextPeriod} hari lagi`;
      cycleHintSavero = `Perkiraan haid Soffie ${when} — mulai siapkan perhatian hangat & sabar ekstra.`;
      cycleHintSoffie = `Perkiraan haid sekitar ${when} — mulai jaga istirahat & siapin keperluan di tas ya.`;
    }
  }

  const todayReminders = (reminderRows ?? []).filter((r) => isoToJakartaYMD(r.fire_at) === todayYMD);
  const todayEvents = (eventRows ?? [])
    .map((r) => r.event_json as { title?: string; startsAt?: string; location?: string } | null)
    .filter((ev): ev is { title: string; startsAt: string; location?: string } => Boolean(ev?.title && ev?.startsAt && isoToJakartaYMD(ev.startsAt) === todayYMD));

  const agendaSummaryFor = (member: CoupleMember): string => {
    const items: string[] = [];
    for (const ev of todayEvents) items.push(ev.title);
    for (const r of todayReminders) {
      const tp = String(r.target_profile ?? 'Berdua');
      if (tp === 'Berdua' || tp === member) items.push(String(r.title));
    }
    if (moviePlanRow?.movie_title && isoToJakartaYMD(moviePlanRow.scheduled_for) === todayYMD) {
      items.push(`Nonton ${moviePlanRow.movie_title}`);
    }
    return items.length > 0 ? items.slice(0, 3).join(' · ') : 'Belum ada pengingat khusus hari ini';
  };

  const activeFacts = (Array.isArray(coreRow?.active_facts_json) ? coreRow.active_facts_json : [])
    .filter((f: { expires_at?: string }) => !f.expires_at || f.expires_at >= todayYMD)
    .slice(-4)
    .map((f: { fact?: string }) => String(f.fact ?? '').trim())
    .filter(Boolean);

  const tokenUsage = {
    inputTokens: dailyDiscover?.usage.inputTokens ?? 0,
    outputTokens: dailyDiscover?.usage.outputTokens ?? 0,
    cachedTokens: dailyDiscover?.usage.cachedTokens ?? 0
  };
  if (tokenUsage.inputTokens > 0 || tokenUsage.outputTokens > 0) {
    await client.rpc('increment_provider_token_usage', {
      p_usage_date: todayYMD,
      p_provider: 'gemini',
      p_input: tokenUsage.inputTokens,
      p_output: tokenUsage.outputTokens,
      p_cached: tokenUsage.cachedTokens
    }).catch(() => null);
  }
  const results: Array<{ profile: CoupleMember; messageId: string | null; pushed: boolean }> = [];

  for (const member of activeTargets) {
    const isSavero = member === 'Savero';
    const threadId = isSavero ? 'mimo_savero' : 'mimo_soffie';
    const w = isSavero ? saveroWeather : soffieWeather;
    const weatherChip = w ? `${w.tempNowC}°C · ${w.labelId}` : 'Semarang';
    const weatherLine = w
      ? `${w.tempNowC}°–${w.tempMaxC}°C · ${w.labelId}${w.rainProbPct >= 30 ? ` (hujan ${w.rainProbPct}%)` : ''} — ${w.adviceId}`
      : 'Data cuaca belum tersedia';
    const agendaLine = agendaSummaryFor(member);
    const cycleNote = isSavero ? cycleHintSavero : cycleHintSoffie;

    const weatherPart = w
      ? `Cuaca Semarang ${w.labelId.toLowerCase()} sekitar ${w.tempNowC}°C${w.rainProbPct >= 40 ? ` (peluang hujan ${w.rainProbPct}%, ${w.adviceId.toLowerCase()})` : ''}.`
      : 'Semoga aktivitas hari ini berjalan lancar.';

    const bodyText = isSavero
      ? `Selamat pagi, Savero. ${weatherPart} ${qualityTimeHint}`
      : `Selamat pagi, Soffie. ${todayShift ? `Jadwal hari ini: ${todayShiftText}.` : 'Belum ada jadwal shift tercatat hari ini.'} ${weatherPart}`;

    const factHint = activeFacts.length > 0 ? activeFacts[activeFacts.length - 1] : '';
    const noteLine = cycleNote || factHint || qualityTimeHint;

    const subtitleParts = [
      `CUACA|${weatherLine}`,
      `SHIFT|${todayShiftText}`,
      `AGENDA|${agendaLine}`
    ];
    if (groundedCafeLine) subtitleParts.push(`KAFE|${groundedCafeLine}`);
    if (groundedPromoLine) subtitleParts.push(`PROMO|${groundedPromoLine}`);
    subtitleParts.push(`CATATAN|${noteLine}`);
    const subtitleLines = subtitleParts.join('\n');

    const cardJson = {
      kind: 'briefing',
      kickerLeft: `Briefing Pagi · ${dateDisplay}`,
      kickerRight: weatherChip,
      title: isSavero ? 'Ringkasan Pagi untuk Savero' : 'Ringkasan Pagi untuk Soffie',
      subtitle: subtitleLines,
      actionLabel: 'Buka Agenda Hari Ini',
      actionTarget: 'agenda',
      actionURL: null
    };

    const { data: inserted } = await client
      .from('chat_messages')
      .insert({
        thread_id: threadId,
        sender_role: 'Mimo',
        body: bodyText.slice(0, 1200),
        thought_summary: 'morning_briefing_local',
        card_json: cardJson,
        message_kind: 'card'
      })
      .select('id,thread_id,sender_role,body,thought_summary,card_json,created_at,message_kind')
      .single();

    let pushed = false;
    if (sendPush) {
      pushed = await sendBarkBriefingPush({
        endpoint: endpointByProfile.get(member),
        supabaseUrl,
        title: `Briefing Pagi Mimo · ${weatherChip}`,
        subtitle: todayShift ? `Shift Soffie: ${shiftCodeLabel(todayShift.shift_code)}` : dateDisplay,
        body: bodyText
      });
    }

    results.push({
      profile: member,
      messageId: inserted ? String(inserted.id) : null,
      pushed
    });
  }

  return json({
    ok: true,
    mode: dailyDiscover?.ok ? `local_plus_grounding:${dailyDiscover.modelUsed ?? 'gemini-3'}` : 'deterministic_local',
    dateYMD: todayYMD,
    sent: results,
    tokens: tokenUsage
  });
});
