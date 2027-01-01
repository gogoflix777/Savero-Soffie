import { requireCoupleOrCronAuth } from '../_shared/auth.ts';
import { addDaysYMD, corsHeaders, isoToJakartaYMD, jakartaTodayYMD, json } from '../_shared/cors.ts';
import { computeDeterministicCycleForecast, type CycleRecordPayload } from '../_shared/cycleForecast.ts';
import { GROQ_CHAT_MODELS, openGroqCompletion, parseGroqJsonResponse } from '../_shared/groq.ts';

interface PendingPhotoTarget {
  source: 'gallery' | 'checkin';
  id: string;
  dateYMD: string;
  author: string;
  caption: string;
  location: string;
  mood: string;
  sortKey: string;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const groqApiKey = Deno.env.get('GROQ_API_KEY')?.trim();
  const auth = await requireCoupleOrCronAuth(request, {
    allowCron: true,
    unauthMessage: 'Harap login terlebih dahulu.',
    forbiddenMessage: 'Khusus anggota pasangan.'
  });
  if (!auth.ok) return auth.response;

  const { client, isCronServiceCall } = auth;

  let force = false;
  try {
    const body = await request.json();
    force = Boolean(body?.force);
  } catch {
    // empty body ok
  }

  const todayYMD = jakartaTodayYMD();
  const tomorrowYMD = addDaysYMD(todayYMD, 1);

  const [
    { data: coreRow },
    { data: shiftRows },
    { data: cycleRows },
    { data: galleryPendingRows },
    { data: checkinPendingRows }
  ] = await Promise.all([
    client.from('couple_memory_core').select('*').eq('id', 'main').maybeSingle(),
    client
      .from('work_shifts')
      .select('shift_date,shift_code,rotation_label,notes')
      .eq('profile', 'Soffie')
      .gte('shift_date', todayYMD)
      .lte('shift_date', addDaysYMD(todayYMD, 6))
      .order('shift_date', { ascending: true }),
    client.from('cycle_records').select('payload').limit(12),
    client
      .from('couple_gallery_memories')
      .select('id,caption,location_label,saved_by,created_at')
      .is('ai_story', null)
      .order('created_at', { ascending: false })
      .limit(4),
    client
      .from('daily_checkins')
      .select('id,profile,log_date,expression,diary_text,photo_path,created_at')
      .not('photo_path', 'is', null)
      .is('ai_story', null)
      .order('log_date', { ascending: false })
      .limit(4)
  ]);

  const currentCoreMd = String(coreRow?.frozen_core_md ?? '').trim();
  const currentFacts: Array<{ fact?: string; expires_at?: string; added_by?: string }> = Array.isArray(coreRow?.active_facts_json)
    ? coreRow.active_facts_json
    : [];
  const validFacts = currentFacts.filter((f) => !f.expires_at || f.expires_at >= todayYMD);
  const sinceIso = coreRow?.last_dream_at ?? new Date(Date.now() - 24 * 3600 * 1000).toISOString();

  const pendingPhotos: PendingPhotoTarget[] = [
    ...(galleryPendingRows ?? []).map((g) => ({
      source: 'gallery' as const,
      id: String(g.id),
      dateYMD: isoToJakartaYMD(g.created_at),
      author: String(g.saved_by ?? 'Berdua'),
      caption: String(g.caption ?? '').trim(),
      location: String(g.location_label ?? '').trim(),
      mood: '',
      sortKey: String(g.created_at ?? '')
    })),
    ...(checkinPendingRows ?? []).map((c) => ({
      source: 'checkin' as const,
      id: String(c.id),
      dateYMD: String(c.log_date ?? isoToJakartaYMD(c.created_at)),
      author: String(c.profile ?? 'Berdua'),
      caption: String(c.diary_text ?? '').trim(),
      location: '',
      mood: String(c.expression ?? '').trim(),
      sortKey: String(c.created_at ?? c.log_date ?? '')
    }))
  ]
    .sort((a, b) => (b.sortKey > a.sortKey ? 1 : -1))
    .slice(0, 4);

  // PRIVACY FIREWALL: NEVER read private `couple` thread — ONLY Mimo assistant threads!
  const { data: newMsgs } = await client
    .from('chat_messages')
    .select('sender_role,body,created_at')
    .in('thread_id', ['mimo_savero', 'mimo_soffie'])
    .neq('sender_role', 'Mimo')
    .eq('deleted_for_everyone', false)
    .gt('created_at', sinceIso)
    .order('created_at', { ascending: true })
    .limit(40);

  const humanMsgs = (newMsgs ?? []).filter((m) => String(m.body ?? '').trim().length > 0);

  // PHASE 3 (Deterministic REM Reflection via shared Bayesian engine — 0 tokens!)
  const remNotes: string[] = [];
  const cycleForecast = computeDeterministicCycleForecast(
    (cycleRows ?? []).map((r) => r.payload as CycleRecordPayload),
    todayYMD,
    [],
    (shiftRows ?? []) as Array<{ shift_date?: string; shift_code?: string }>
  );
  if (cycleForecast && !cycleForecast.isLikelySkippedLog && cycleForecast.daysUntilNextPeriod >= 0 && cycleForecast.daysUntilNextPeriod <= 2) {
    remNotes.push(
      `Perkiraan haid Soffie ${cycleForecast.daysUntilNextPeriod === 0 ? 'hari ini' : `${cycleForecast.daysUntilNextPeriod} hari lagi`} (${cycleForecast.nextPeriodStartYMD}) — siapkan perhatian hangat & minuman hangat.`
    );
  }
  const tomorrowShift = (shiftRows ?? []).find((s) => s.shift_date === tomorrowYMD);
  if (tomorrowShift) {
    if (tomorrowShift.shift_code === 'libur') {
      remNotes.push(`Besok (${tomorrowYMD}) Soffie libur — peluang bagus buat quality time berdua.`);
    } else if (tomorrowShift.shift_code === 'lepas_jaga') {
      remNotes.push(`Besok (${tomorrowYMD}) Soffie lepas jaga — beri waktu istirahat sampai sore.`);
    }
  }

  if ((humanMsgs.length === 0 && pendingPhotos.length === 0 && !force) || !groqApiKey) {
    const idleSummary = !groqApiKey
      ? (remNotes.length > 0
          ? `Mode lokal deterministik (GROQ_API_KEY belum dipasang). ${remNotes.join(' ')}`
          : 'Mode lokal deterministik — refleksi shift & siklus aktif tanpa AI cloud.')
      : (remNotes.length > 0
          ? `Hemat 0 token (belum ada pesan Mimo/foto baru). ${remNotes.join(' ')}`
          : 'Hemat 0 token — memori inti dan cerita foto sudah mutakhir.');

    await client
      .from('couple_memory_core')
      .update({
        active_facts_json: validFacts,
        last_dream_at: new Date().toISOString(),
        last_dream_summary: idleSummary,
        updated_at: new Date().toISOString()
      })
      .eq('id', 'main');

    return json({
      ok: true,
      skippedLLM: true,
      reason: !groqApiKey ? 'groq_key_not_configured' : 'no_new_activity',
      photoStoriesWritten: 0,
      tokens: { inputTokens: 0, outputTokens: 0, cachedTokens: 0 },
      summary: idleSummary,
      frozenCoreMd: currentCoreMd
    });
  }

  let photoContextBlock = '(tidak ada foto baru yang belum punya cerita)';
  if (pendingPhotos.length > 0) {
    const uniqueDates = Array.from(new Set(pendingPhotos.map((p) => p.dateYMD))).sort();
    const minDate = uniqueDates[0];
    const maxDate = uniqueDates[uniqueDates.length - 1];
    const minIso = `${addDaysYMD(minDate, -1)}T17:00:00.000Z`;
    const maxIso = `${addDaysYMD(maxDate, 1)}T17:00:00.000Z`;

    const [{ data: photoShifts }, { data: photoMeetings }, { data: photoChats }, { data: photoFog }] = await Promise.all([
      client
        .from('work_shifts')
        .select('shift_date,shift_code,rotation_label,notes')
        .eq('profile', 'Soffie')
        .in('shift_date', uniqueDates),
      client
        .from('meeting_confirmations')
        .select('meeting_date,profile')
        .in('meeting_date', uniqueDates),
      client
        .from('chat_messages')
        .select('sender_role,body,created_at')
        .in('thread_id', ['mimo_savero', 'mimo_soffie'])
        .neq('sender_role', 'Mimo')
        .eq('deleted_for_everyone', false)
        .gte('created_at', minIso)
        .lte('created_at', maxIso)
        .order('created_at', { ascending: true })
        .limit(45),
      client
        .from('visited_fog_cells')
        .select('area_name,visited_together,last_visited_at')
        .not('area_name', 'is', null)
        .order('last_visited_at', { ascending: false })
        .limit(20)
    ]);

    const shiftByDate = new Map<string, string>();
    for (const s of photoShifts ?? []) {
      shiftByDate.set(
        String(s.shift_date),
        `${s.shift_code}${s.rotation_label ? ` (${s.rotation_label})` : ''}`
      );
    }

    const metDates = new Set<string>();
    const meetCounts = new Map<string, number>();
    for (const m of photoMeetings ?? []) {
      const d = String(m.meeting_date);
      meetCounts.set(d, (meetCounts.get(d) ?? 0) + 1);
      if ((meetCounts.get(d) ?? 0) >= 2) metDates.add(d);
    }

    const chatsByDate = new Map<string, string[]>();
    for (const msg of photoChats ?? []) {
      const text = String(msg.body ?? '').trim();
      if (!text) continue;
      const ymd = isoToJakartaYMD(msg.created_at);
      const list = chatsByDate.get(ymd) ?? [];
      if (list.length < 6) {
        list.push(`${msg.sender_role}: ${text.slice(0, 90)}`);
        chatsByDate.set(ymd, list);
      }
    }

    const fogByDate = new Map<string, string[]>();
    for (const f of photoFog ?? []) {
      const area = String(f.area_name ?? '').trim();
      if (!area) continue;
      const ymd = isoToJakartaYMD(f.last_visited_at);
      const list = fogByDate.get(ymd) ?? [];
      if (!list.includes(area) && list.length < 3) {
        list.push(f.visited_together ? `${area} (berdua)` : area);
        fogByDate.set(ymd, list);
      }
    }

    photoContextBlock = pendingPhotos
      .map((p) => {
        const parts: string[] = [
          `source=${p.source}`,
          `id=${p.id}`,
          `tanggal=${p.dateYMD}`,
          `oleh=${p.author}`
        ];
        if (p.location) parts.push(`lokasi=${p.location}`);
        if (p.mood) parts.push(`mood=${p.mood}`);
        if (p.caption) parts.push(`caption="${p.caption.slice(0, 120)}"`);
        const sh = shiftByDate.get(p.dateYMD);
        if (sh) parts.push(`shift_soffie=${sh}`);
        if (metDates.has(p.dateYMD)) parts.push('bertemu_hari_itu=ya');
        const areas = fogByDate.get(p.dateYMD);
        if (areas && areas.length > 0) parts.push(`area_peta=${areas.join(', ')}`);
        const ch = chatsByDate.get(p.dateYMD);
        if (ch && ch.length > 0) parts.push(`cuplikan_chat=[${ch.join(' | ')}]`);
        return `- ${parts.join(' ; ')}`;
      })
      .join('\n');
  }

  const transcriptLines = humanMsgs
    .map((m) => `[${m.sender_role}]: ${String(m.body).slice(0, 200)}`)
    .join('\n');
  const shiftLines = (shiftRows ?? [])
    .map((s) => `${s.shift_date}: ${s.shift_code}${s.rotation_label ? ` (${s.rotation_label})` : ''}`)
    .join(', ');

  const dreamPrompt = [
    'Kamu menjalankan siklus Dreaming malam hari (Hermes Memory Consolidation + Penulis Cerita Foto Harian) untuk Mimo, asisten pribadi & penasihat pasangan Savero & Soffie.',
    'ATURAN PERSONA: Gunakan nada netral, dewasa, dan objektif. DILARANG memakai panggilan romantis ("sayang", "beb", "cinta") atau emoji romantis.',
    'Tugasmu:',
    '1. Pertahankan fakta inti penting & tambahkan kebiasaan/preferensi baru yang benar-benar bertahan lama dari obrolan Mimo terbaru ke `updated_core_md` (WAJIB <= 1400 karakter, format bullet singkat bahasa Indonesia).',
    '2. Simpan info jangka pendek (rencana minggu ini, stase sekarang, target jalan) ke `active_facts` dengan `expires_at` (YYYY-MM-DD).',
    '3. Jika ada item di `Foto Tanpa Cerita`, tulis `photo_stories` berisi satu catatan 2-3 kalimat bahasa Indonesia untuk setiap foto, tenang, jujur, dan spesifik (TANPA klise AI seperti "tak terlupakan", "momen indah", "sungguh", "sebuah perjalanan"). Hanya gunakan fakta nyata dari konteks foto & tanggal itu; jangan mengarang detail yang tidak ada.',
    '4. Tulis `dream_summary` 1-2 kalimat ringkas bahasa Indonesia tentang memori & cerita foto yang baru dirapikan malam ini.',
    'Kembalikan HANYA JSON valid: {"updated_core_md":"...","active_facts":[{"fact":"...","expires_at":"YYYY-MM-DD"}],"photo_stories":[{"source":"gallery","id":"...","story":"..."}],"dream_summary":"..."}',
    '',
    `Tanggal Jakarta hari ini: ${todayYMD}`,
    `Memori Inti Saat Ini:\n${currentCoreMd}`,
    `Fakta Aktif Saat Ini: ${JSON.stringify(validFacts)}`,
    `Shift Soffie 7 Hari: ${shiftLines || 'belum tercatat'}`,
    `Obrolan Mimo Baru (${humanMsgs.length} pesan):\n${transcriptLines || '(tidak ada pesan baru)'}`,
    `Foto Tanpa Cerita (${pendingPhotos.length} foto):\n${photoContextBlock}`
  ].join('\n');

  const { response: groqRes } = await openGroqCompletion({
    apiKey: groqApiKey,
    models: GROQ_CHAT_MODELS,
    cacheBucket: 'dream_json',
    messages: [
      { role: 'system', content: 'Kamu adalah mesin konsolidasi memori JSON untuk asisten pribadi Mimo. Kembalikan HANYA objek JSON valid.' },
      { role: 'user', content: dreamPrompt }
    ],
    stream: false,
    temperature: 0.3,
    maxTokens: 1300,
    jsonMode: true,
    timeoutMs: 20000,
    reasoningEffort: 'low'
  });

  if (!groqRes.ok) {
    const errTxt = await groqRes.text().catch(() => '');
    return json({ error: `Groq Dreaming HTTP ${groqRes.status}: ${errTxt.slice(0, 180)}` }, 502);
  }

  const groqTurn = await parseGroqJsonResponse(groqRes);
  const tokens = {
    inputTokens: groqTurn.usage?.promptTokens ?? 0,
    outputTokens: groqTurn.usage?.completionTokens ?? 0,
    cachedTokens: groqTurn.usage?.cachedTokens ?? 0
  };
  const rawText = groqTurn.text;

  let parsed: {
    updated_core_md?: string;
    active_facts?: Array<{ fact?: string; expires_at?: string }>;
    photo_stories?: Array<{ source?: string; id?: string; story?: string }>;
    dream_summary?: string;
  } = {};
  try {
    parsed = JSON.parse(rawText);
  } catch {
    const start = rawText.indexOf('{');
    const end = rawText.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try { parsed = JSON.parse(rawText.slice(start, end + 1)); } catch { /* keep fallback */ }
    }
  }

  let photoStoriesWritten = 0;
  if (Array.isArray(parsed.photo_stories) && pendingPhotos.length > 0) {
    const validTargets = new Map<string, PendingPhotoTarget>();
    for (const p of pendingPhotos) {
      validTargets.set(`${p.source}:${p.id}`, p);
      validTargets.set(p.id, p);
    }
    for (const entry of parsed.photo_stories) {
      const id = String(entry?.id ?? '').trim();
      const story = String(entry?.story ?? '').trim().slice(0, 420);
      if (!id || story.length < 10) continue;
      const target = validTargets.get(`${entry?.source ?? ''}:${id}`) ?? validTargets.get(id);
      if (!target) continue;
      const table = target.source === 'gallery' ? 'couple_gallery_memories' : 'daily_checkins';
      const { error: uErr } = await client
        .from(table)
        .update({ ai_story: story })
        .eq('id', target.id);
      if (!uErr) {
        photoStoriesWritten += 1;
      }
    }
  }

  const nextCoreMd = typeof parsed.updated_core_md === 'string' && parsed.updated_core_md.trim().length >= 30
    ? parsed.updated_core_md.trim().slice(0, 1650)
    : currentCoreMd;

  const nextFacts = Array.isArray(parsed.active_facts)
    ? parsed.active_facts
        .filter((f) => typeof f?.fact === 'string' && f.fact.trim().length > 0 && (!f.expires_at || f.expires_at >= todayYMD))
        .slice(0, 15)
    : validFacts;

  const baseSummary = typeof parsed.dream_summary === 'string' && parsed.dream_summary.trim()
    ? parsed.dream_summary.trim()
    : 'Memori inti & kebiasaan terbaru berhasil dirapikan.';
  const storySuffix = photoStoriesWritten > 0 ? ` ${photoStoriesWritten} cerita foto tersimpan.` : '';
  const finalSummary = `${baseSummary}${storySuffix}${remNotes.length > 0 ? ` ${remNotes.join(' ')}` : ''}`.trim();

  await client
    .from('couple_memory_core')
    .update({
      frozen_core_md: nextCoreMd,
      active_facts_json: nextFacts,
      last_dream_at: new Date().toISOString(),
      last_dream_summary: finalSummary.slice(0, 500),
      updated_at: new Date().toISOString()
    })
    .eq('id', 'main');

  if (!isCronServiceCall && (tokens.inputTokens > 0 || tokens.outputTokens > 0)) {
    await client.rpc('increment_provider_token_usage', {
      p_usage_date: todayYMD,
      p_provider: 'groq',
      p_input: tokens.inputTokens,
      p_output: tokens.outputTokens,
      p_cached: tokens.cachedTokens
    });
  }

  return json({
    ok: true,
    skippedLLM: false,
    messagesProcessed: humanMsgs.length,
    photoStoriesWritten,
    tokens,
    summary: finalSummary,
    frozenCoreMd: nextCoreMd
  });
});
