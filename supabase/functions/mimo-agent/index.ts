import { requireCoupleOrCronAuth } from '../_shared/auth.ts';
import { addDaysYMD, corsHeaders, jakartaNowParts, json } from '../_shared/cors.ts';
import {
  consumeGroqSSE,
  geminiToolsToOpenAI,
  GROQ_CHAT_MODELS,
  GROQ_VISION_MODELS,
  GROQ_VOICE_MODELS,
  openGroqCompletion,
  parseGroqJsonResponse,
  stripThinkTags,
  type GroqContentPart,
  type GroqMessage
} from '../_shared/groq.ts';
import { fetchSemarangCinemaShowtimes } from './cinema.ts';
import { handleExtractFloHistory, handleResolveOtwContext, handleResolveVenueDetail } from './handlers.ts';
import { resolveAttachmentForGemini } from './parsers.ts';
import { executeTool, MIMO_TOOLS } from './tools.ts';
import type { AgentRequestBody, ParsedAttachmentResult, ToolContext } from './types.ts';

function sanitizeChatReply(raw: string, hasScheduleCard: boolean): string {
  const withoutThink = stripThinkTags(raw)
    // Strip romantic heart/kiss emojis so Mimo strictly stays in Personal Assistant & Advisor persona
    .replace(/[❤️❤😘🥰😍💋💕💞💓💗💖💘💝]+/gu, '');

  const rawLines = withoutThink.replace(/\r\n/g, '\n').split('\n');
  const kept: string[] = [];
  for (const line of rawLines) {
    const trimmed = line.trim();
    if (/^(\*{3,}|-{3,}|_{3,})$/.test(trimmed)) continue;
    if (/^\|?[\s:|-]+\|[\s:|-]*$/.test(trimmed)) continue;
    if (hasScheduleCard && trimmed.startsWith('|') && trimmed.endsWith('|')) continue;

    let cleaned = line
      .replace(/^\s*#{1,6}\s+/, '')
      .replace(/^\s*[\*\-]\s+/, '• ')
      .replace(/\*\*/g, '')
      .replace(/(^|\s)\*([^*\n]+)\*(?=\s|$|[.,!?])/g, '$1$2')
      .replace(/`([^`]+)`/g, '$1');

    if (!hasScheduleCard && trimmed.startsWith('|') && trimmed.endsWith('|')) {
      cleaned = trimmed
        .slice(1, -1)
        .split('|')
        .map((c) => c.trim())
        .filter(Boolean)
        .join(' · ');
    }
    kept.push(cleaned);
  }
  return kept
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function selectRelevantTools(
  prompt: string,
  hasAttachment: boolean,
  forceScheduleImport: boolean
): typeof MIMO_TOOLS | undefined {
  if (hasAttachment || forceScheduleImport) return MIMO_TOOLS;
  const p = prompt.toLowerCase();
  if (!p) return undefined;

  const allDecls = MIMO_TOOLS[0]?.functionDeclarations ?? [];
  const wanted = new Set<string>();

  if (/jadwal|shift|stase|dinas|libur|lepas jaga|jaga|kerja|kosong|ketemu|free|minggu|besok|lusa|hari ini|briefing|pagi|sore|malam|kuliah|agenda/i.test(p)) {
    wanted.add('shift_manage');
    wanted.add('reminder_schedule');
  }
  if (/ingatk|reminder|alarm|notif|catat jadwal|buatkan jadwal/i.test(p)) {
    wanted.add('reminder_schedule');
  }
  if (/haid|mens|siklus|ovulasi|subur|pms|flo|telat|nyeri|kram|bbt|biomarker|darah|period/i.test(p)) {
    wanted.add('cycle_summary');
  }
  if (/wishlist|daftar tempat|ingin ke|pengen ke|mau ke|sudah pergi|kunjungi/i.test(p)) {
    wanted.add('wishlist_manage');
  }
  if (/dimana|di mana|lokasi|posisi|otw|jarak|baterai|batre|sampai|arah|rute|jalan ke|ke rumah|ke kos/i.test(p)) {
    wanted.add('location_otw_resolve');
  }
  if (/kafe|cafe|kopi|coffee|makan|resto|restoran|warung|hotel|nginep|staycation|nongkrong|hangout|rekomen|rekomendasi|cariin|tempat baru|kuliner|sekitar|wisata|mall|street food|hidden gem|agoda|promo|diskon|voucher/i.test(p)) {
    wanted.add('places_and_hotel');
    wanted.add('web_search');
    wanted.add('wishlist_manage');
  }
  if (/google|googling|search|cari info|cari tahu|berita|cuaca|event|konser|promo|diskon|voucher|agoda|cashback|harga|tiket|jam buka|terbaru|viral|buka jam|tutup jam|alamat|review|ulasan|kapan rilis/i.test(p)) {
    wanted.add('web_search');
  }
  if (/bioskop|film|nonton|sinema|movie|xxi|cgv|cinepolis|tix|watchlist|tayang/i.test(p)) {
    wanted.add('cinema_search_tix');
  }
  if (/ingat|pernah|kapan|dulu|kemarin|waktu itu|foto|kenangan|chat lama|cari pesan/i.test(p)) {
    wanted.add('memory_search');
  }
  if (/streak|hati|heart|ketemu hari ini|simpan tempat|landmark|catat kebiasaan|fakta|ingat ya|jangan lupa kalo/i.test(p)) {
    wanted.add('couple_action_log');
  }

  // Fast-Path Chit-Chat: zero tools attached -> skips tool-planning latency & saves ~1,200 input tokens!
  if (wanted.size === 0) return undefined;

  const filtered = allDecls.filter((d) => wanted.has(d.name));
  return filtered.length > 0 ? [{ functionDeclarations: filtered }] : undefined;
}

function toolStatusLabel(toolName: string, locale: string): string {
  const isEn = locale.toLowerCase().startsWith('en');
  switch (toolName) {
    case 'shift_manage': return isEn ? 'Checking Soffie’s shift roster...' : 'Mengecek jadwal shift Soffie...';
    case 'cycle_summary': return isEn ? 'Calculating cycle forecast...' : 'Menghitung prediksi siklus...';
    case 'wishlist_manage': return isEn ? 'Opening couple wishlist...' : 'Membuka wishlist berdua...';
    case 'location_otw_resolve': return isEn ? 'Checking live location & route...' : 'Mengecek lokasi & rute terkini...';
    case 'places_and_hotel': return isEn ? 'Searching places via Google...' : 'Mencari rekomendasi tempat via Google...';
    case 'web_search': return isEn ? 'Searching Google...' : 'Mencari di Google...';
    case 'cinema_search_tix': return isEn ? 'Checking Semarang cinema showtimes...' : 'Mengecek jadwal bioskop Semarang...';
    case 'memory_search': return isEn ? 'Searching couple memories...' : 'Mengingat catatan & kenangan...';
    case 'reminder_schedule': return isEn ? 'Updating schedule & reminders...' : 'Menyiapkan jadwal & pengingat...';
    case 'couple_action_log': return isEn ? 'Checking couple status...' : 'Mengecek status berdua...';
    default: return isEn ? 'Mimo is checking...' : 'Mimo sedang mengecek...';
  }
}

Deno.serve(async (request) => {
  const tStart = Date.now();
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const groqApiKey = Deno.env.get('GROQ_API_KEY')?.trim();
  const geminiApiKey = Deno.env.get('GEMINI_API_KEY')?.trim();
  const googleMapsApiKey = Deno.env.get('GOOGLE_MAPS_API_KEY')?.trim();

  const auth = await requireCoupleOrCronAuth(request, {
    allowCron: false,
    forbiddenMessage: 'Mimo hanya tersedia untuk akun pasangan Savero & Soffie.'
  });
  if (!auth.ok) return auth.response;
  const { client } = auth;

  let body: AgentRequestBody;
  try {
    body = (await request.json()) as AgentRequestBody;
  } catch {
    return json({ error: 'Format permintaan tidak valid.' }, 400);
  }

  const senderProfile: 'Savero' | 'Soffie' = body.senderProfile === 'Soffie' ? 'Soffie' : 'Savero';
  const partnerCanonicalName: 'Savero' | 'Soffie' = senderProfile === 'Savero' ? 'Soffie' : 'Savero';
  const threadId = body.threadId && ['couple', 'mimo_savero', 'mimo_soffie'].includes(body.threadId)
    ? body.threadId
    : (senderProfile === 'Soffie' ? 'mimo_soffie' : 'mimo_savero');
  const partnerDisplayName = typeof body.partnerDisplayName === 'string' && body.partnerDisplayName.trim()
    ? body.partnerDisplayName.trim().slice(0, 40)
    : partnerCanonicalName;
  const prompt = typeof body.prompt === 'string' ? body.prompt.trim().slice(0, 3500) : '';
  const locale = typeof body.locale === 'string' ? body.locale : 'id';
  const dryRun = Boolean(body.dryRun);
  const skipPersist = Boolean(body.skipPersist) || dryRun;
  const wantStream = Boolean(body.stream);
  const nowJkt = jakartaNowParts();

  if (body.action === 'resolve_venue_detail') {
    return await handleResolveVenueDetail(client, body, googleMapsApiKey);
  }
  if (body.action === 'cinema_direct') {
    const { data: catalog } = await client
      .from('shared_media_catalog')
      .select('kind,payload')
      .in('kind', ['movie', 'tv'])
      .limit(40);
    const watchlistTitles = (catalog ?? [])
      .map((r) => r.payload as Record<string, unknown>)
      .filter((m) => m.status === 'watchlist' || m.status === 'watching')
      .map((m) => String(m.title ?? '').trim())
      .filter(Boolean);
    const result = await fetchSemarangCinemaShowtimes({
      todayYMD: nowJkt.dateYMD,
      query: prompt,
      watchlistTitles
    });
    return json({
      ok: result.ok,
      date: result.date,
      reply: result.summaryText,
      card: result.card,
      movies: result.movies,
      theatersChecked: result.theatersChecked,
      sourceUrl: result.sourceUrl,
      tokensUsed: 0
    });
  }

  // ZONA 2 (GROQ PRIVAT ONLY): Flo health data never touches Gemini Free Tier
  if (body.action === 'extract_flo_history') {
    return await handleExtractFloHistory(client, body, prompt, nowJkt.dateYMD, groqApiKey);
  }

  // ZONA 1 + ZONA 2 (Local Match -> Groq Only): OTW resolution never touches Gemini Free Tier
  if (body.action === 'resolve_otw_context') {
    return await handleResolveOtwContext({
      client,
      body,
      threadId,
      senderProfile,
      partnerDisplayName,
      prompt,
      nowJkt,
      dryRun,
      groqApiKey,
      googleMapsApiKey
    });
  }

  if (!prompt && !body.attachment) {
    return json({ error: 'Pesan atau lampiran wajib diisi.' }, 400);
  }

  // HARD PRIVACY FIREWALL: Private Mimo chat & voice strictly require GROQ_API_KEY (zero silent fallback to Gemini Free Tier!)
  if (!groqApiKey) {
    return json({
      error: 'Mode privasi GroqCloud aktif, tetapi secret GROQ_API_KEY belum dipasang di Supabase Secrets. Pasang GROQ_API_KEY dulu agar Mimo dapat menjawab secara privat tanpa melatih AI publik.'
    }, 503);
  }

  const [{ data: coreRow }, { data: recentRows }, { data: todayShiftRows }] = await Promise.all([
    client.from('couple_memory_core').select('frozen_core_md,active_facts_json').eq('id', 'main').maybeSingle(),
    client
      .from('chat_messages')
      .select('sender_role,body,message_kind,attachment_name,created_at')
      .eq('thread_id', threadId)
      .eq('deleted_for_everyone', false)
      .order('created_at', { ascending: false })
      .limit(8),
    client
      .from('work_shifts')
      .select('shift_date,shift_code,start_time,end_time,rotation_label')
      .eq('profile', 'Soffie')
      .gte('shift_date', nowJkt.dateYMD)
      .lte('shift_date', addDaysYMD(nowJkt.dateYMD, 2))
      .order('shift_date', { ascending: true })
  ]);

  const frozenCoreMd = (coreRow?.frozen_core_md ?? '').trim();
  const activeFacts = (Array.isArray(coreRow?.active_facts_json) ? coreRow.active_facts_json : [])
    .filter((f: { expires_at?: string }) => !f.expires_at || f.expires_at >= nowJkt.dateYMD)
    .slice(-6)
    .map((f: { fact?: string }) => f.fact)
    .filter(Boolean);

  let parsedAttachment: ParsedAttachmentResult | null = null;
  if (body.attachment) {
    try {
      parsedAttachment = await resolveAttachmentForGemini(client, body.attachment);
    } catch (err) {
      return json({ error: err instanceof Error ? err.message : 'Gagal membaca lampiran.' }, 400);
    }
  }

  if (parsedAttachment?.unreadablePdf) {
    const pdfReply = locale.toLowerCase().startsWith('en')
      ? 'This PDF looks like a scanned image with no selectable text. Please send a screenshot of the schedule page so I can read it privately.'
      : 'PDF ini berupa hasil scan gambar tanpa teks yang bisa dibaca langsung. Kirimkan screenshot halaman jadwalnya saja ya supaya aku bisa membacanya secara privat.';
    return json({
      ok: true,
      model: 'local_guard',
      reply: pdfReply,
      thoughtSummary: null,
      card: null,
      toolsUsed: [],
      shiftsImported: [],
      tokens: { inputTokens: 0, outputTokens: 0, cachedTokens: 0 },
      tokenUsage: null,
      message: null
    });
  }

  // STRICT PERSONAL ASSISTANT & RELATIONSHIP ADVISOR PERSONA (ZERO PARTNER/ROMANTIC LANGUAGE!)
  const staticSystemInstruction = [
    'Kamu adalah Mimo, asisten pribadi sekaligus penasihat hubungan (personal assistant & relationship advisor) khusus untuk Savero dan Soffie.',
    'Gaya bahasa: ramah, sopan santai, dewasa, tenang, objektif, ringkas, dan solutif — JANGAN kaku, JANGAN bertele-tele, JANGAN pakai pembuka klise AI ("Tentu!", "Sebagai asisten AI..."). Ikuti bahasa pengirim (Indonesia natural jika user berbahasa Indonesia, English casual jika user berbahasa Inggris).',
    'BATAS PERSONA WAJIB (ANTI-PACAR — SANGAT KETAT):',
    '- Kamu BUKAN pasangan mereka. Kamu adalah asisten & penasihat netral untuk keduanya.',
    '- DILARANG KERAS memanggil Savero atau Soffie dengan panggilan pasangan/mesra apa pun seperti "sayang", "beb", "babe", "cinta", "kasih", "honey", "dear", "ayank", "cantik", "ganteng", atau kata rayuan.',
    '- DILARANG memakai emoji romantis (❤️, 😘, 🥰, 😍, 💋, 💕).',
    '- Selalu panggil nama mereka secara wajar ("Savero"/"Vero" atau "Soffie") atau "kamu/kalian".',
    '- Jika salah satu sedang curhat atau menghadapi kendala hubungan, beri perspektif yang adil, menenangkan, objektif, dan praktis bagi keduanya.',
    'Aturan operasional:',
    '1. JADWAL & FOTO: Sebelum mengekstrak jadwal dari foto/file, pastikan gambar tersebut BENAR-BENAR jadwal (shift, stase, kuliah, agenda) bukan foto biasa. Untuk Shift Dinas / Stase Soffie, ekstrak HANYA baris milik Soffie lalu panggil `shift_manage(action: "import_soffie_schedule")` (P=pagi, S=siang, M=malam, LJ/LM=lepas_jaga, L/Off=libur; abaikan nama orang lain!). Untuk jadwal Savero atau agenda berdua, panggil `reminder_schedule(action: "create_schedule_batch")`.',
    '2. SIKLUS HAID: Jangan pernah menghitung tanggal prediksi haid/ovulasi di kepala. Selalu panggil `cycle_summary`.',
    '3. TEMPAT / KAFE / HOTEL / INFO PUBLIK: Untuk rekomendasi kafe, resto, tempat nongkrong, atau hotel, WAJIB panggil `places_and_hotel` (menggabungkan Google Places + Google Search Grounding). Untuk info publik terkini (jam buka, promo, event, cuaca, review, pencarian Google), panggil `web_search`. Jangan mengarang nama tempat atau fakta live. Sajikan 3–5 rekomendasi nyata beserta area & alasan singkatnya.',
    '4. BIOSKOP SEMARANG (KETAT): Jika ditanya jadwal bioskop atau film yang tayang hari ini, WAJIB panggil `cinema_search_tix(action: "live_showtimes")`. Ringkas beberapa film yang BENAR-BENAR sedang tayang hari ini (bukan cuma 1 film). HANYA sebutkan Watchlist jika hasil tool memiliki `matchedWatchlist` yang tidak kosong — DILARANG KERAS menyebut atau menyarankan film dari Watchlist yang tidak tayang hari ini!',
    '5. KEBUTUHAN ISTIRAHAT: Jika Soffie shift malam (M), hormati waktu istirahat esok harinya sampai sekitar jam 14:00-15:00 saat menyarankan jadwal keluar.',
    '6. FORMAT CHAT WA/iMESSAGE: Tulis polos seperti chat manusia — JANGAN memakai markdown heading (#/##), garis pemisah (---/***) atau tabel (| kolom |). Jika baru saja menghasilkan Kartu Jadwal atau Kartu Bioskop, cukup balas 1–2 kalimat ringkas karena daftar detail sudah muncul rapi pada kartu di bawah pesanmu.',
    '',
    'MEMORI INTI:',
    frozenCoreMd || '- Savero (Hukum UNNES) & Soffie (Keperawatan UNDIP), berdomisili di Semarang.'
  ].join('\n');

  const shiftMini = (todayShiftRows ?? []).length > 0
    ? (todayShiftRows ?? []).map((s) => `${s.shift_date}:${s.shift_code}`).join(', ')
    : 'belum tercatat';
  // NOTE: Never pass raw affectionate `partnerDisplayName` nickname to LLM — always pass canonical `Savero`/`Soffie`!
  const dynamicContextLine =
    `[Konteks: ${nowJkt.weekday} ${nowJkt.dateYMD} ${nowJkt.timeHM} WIB | Pengirim: ${senderProfile} | Pasangan: ${partnerCanonicalName} | Locale HP: ${locale} | Shift Soffie 3h: ${shiftMini}` +
    (activeFacts.length > 0 ? ` | Fakta aktif: ${activeFacts.join('; ')}` : '') +
    ']';

  const messages: GroqMessage[] = [
    { role: 'system', content: staticSystemInstruction }
  ];

  const chronological = [...(recentRows ?? [])].reverse();
  for (const row of chronological) {
    const textBody = String(row.body ?? '').trim();
    if (!textBody) continue;
    if (row === chronological[chronological.length - 1] && textBody === prompt && row.sender_role === senderProfile) {
      continue;
    }
    messages.push({
      role: row.sender_role === 'Mimo' ? 'assistant' : 'user',
      content: row.sender_role === 'Mimo' ? textBody : `[${row.sender_role}]: ${textBody}`
    });
  }

  const userPromptLine = `${dynamicContextLine}\n[${senderProfile}]: ${prompt || (body.forceScheduleImport ? 'Tolong ekstrak dan simpan jadwal shift Soffie dari lampiran ini.' : 'Tolong analisis lampiran ini.')}`;

  if (parsedAttachment && parsedAttachment.hasImage) {
    const parts: GroqContentPart[] = [
      { type: 'text', text: userPromptLine },
      ...parsedAttachment.groqParts
    ];
    messages.push({ role: 'user', content: parts });
  } else if (parsedAttachment && parsedAttachment.groqParts.length > 0) {
    const extraText = parsedAttachment.groqParts
      .map((p) => (p.type === 'text' ? p.text : ''))
      .filter(Boolean)
      .join('\n\n');
    messages.push({ role: 'user', content: `${userPromptLine}\n\n${extraText}` });
  } else {
    messages.push({ role: 'user', content: userPromptLine });
  }

  const isVoiceCall = Boolean(body.voiceCall);
  const hasVision = Boolean(parsedAttachment?.hasImage);
  const selectedGeminiTools = selectRelevantTools(prompt, Boolean(parsedAttachment), Boolean(body.forceScheduleImport));
  const openAITools = geminiToolsToOpenAI(selectedGeminiTools);

  const modelChain = hasVision
    ? GROQ_VISION_MODELS
    : isVoiceCall
      ? GROQ_VOICE_MODELS
      : GROQ_CHAT_MODELS;
  const cacheBucket = hasVision ? 'mimo_vision' : isVoiceCall ? 'mimo_voice' : 'mimo_chat';

  const toolCtx: ToolContext = {
    client,
    geminiApiKey,
    googleMapsApiKey,
    senderProfile,
    partnerDisplayName: partnerCanonicalName,
    todayYMD: nowJkt.dateYMD,
    attachmentSourceTag: parsedAttachment?.sourceTag ?? 'mimo_chat',
    dryRun,
    enableReminders: body.enableReminders !== false,
    reminderLeadMinutes: typeof body.reminderLeadMinutes === 'number' ? body.reminderLeadMinutes : 60,
    tokens: { inputTokens: 0, outputTokens: 0, cachedTokens: 0 },
    geminiTokens: { inputTokens: 0, outputTokens: 0, cachedTokens: 0 },
    bestCard: null,
    shiftsImported: [],
    toolsUsed: []
  };

  async function persistAndFinalize(activeModel: string, rawReply: string) {
    const hasScheduleCard = toolCtx.bestCard?.kind === 'schedule' || toolCtx.bestCard?.kind === 'shift';
    let finalReplyText = sanitizeChatReply(rawReply, hasScheduleCard);
    if (!finalReplyText) {
      finalReplyText = locale.toLowerCase().startsWith('en')
        ? 'Done! Everything has been updated.'
        : 'Sudah selesai, detailnya bisa dilihat di kartu di bawah ya.';
    }

    const thoughtSummary = toolCtx.toolsUsed.length > 0
      ? Array.from(new Set(toolCtx.toolsUsed)).join(' · ')
      : null;

    const tokenPromise: Promise<Record<string, unknown> | null> = !dryRun
      ? (async () => {
          let latestRow: Record<string, unknown> | null = null;
          if (toolCtx.tokens.inputTokens > 0 || toolCtx.tokens.outputTokens > 0) {
            const { data } = await client.rpc('increment_provider_token_usage', {
              p_usage_date: nowJkt.dateYMD,
              p_provider: 'groq',
              p_input: toolCtx.tokens.inputTokens,
              p_output: toolCtx.tokens.outputTokens,
              p_cached: toolCtx.tokens.cachedTokens
            });
            if (data) latestRow = data as Record<string, unknown>;
          }
          if (toolCtx.geminiTokens.inputTokens > 0 || toolCtx.geminiTokens.outputTokens > 0) {
            const { data } = await client.rpc('increment_provider_token_usage', {
              p_usage_date: nowJkt.dateYMD,
              p_provider: 'gemini',
              p_input: toolCtx.geminiTokens.inputTokens,
              p_output: toolCtx.geminiTokens.outputTokens,
              p_cached: toolCtx.geminiTokens.cachedTokens
            });
            if (data) latestRow = data as Record<string, unknown>;
          }
          return latestRow;
        })().catch(() => null)
      : Promise.resolve(null);

    const insertPromise: Promise<Record<string, unknown> | null> = !skipPersist
      ? Promise.resolve(
          client
            .from('chat_messages')
            .insert({
              thread_id: threadId,
              sender_role: 'Mimo',
              body: finalReplyText.slice(0, 3900),
              thought_summary: thoughtSummary,
              card_json: toolCtx.bestCard,
              message_kind: toolCtx.bestCard ? 'card' : 'text'
            })
            .select(
              'id,thread_id,sender_role,body,thought_summary,card_json,created_at,message_kind,delivered_at,read_at,reply_to_id,reply_preview_sender,reply_preview_body,reactions,is_pinned,pinned_at,starred_by,deleted_for,deleted_for_everyone,attachment_path,attachment_name,attachment_mime,attachment_size,attachment_duration,event_json,poll_json'
            )
            .single()
        )
          .then(({ data }) => (data ? (data as Record<string, unknown>) : null))
          .catch(() => null)
      : Promise.resolve(null);

    const [updatedTokenUsage, persistedMessage] = await Promise.all([tokenPromise, insertPromise]);

    console.log(
      `[mimo-agent] provider=groq model=${activeModel} stream=${wantStream} tools=${openAITools ? openAITools.length : 0} used=${toolCtx.toolsUsed.length} ms=${Date.now() - tStart}`
    );

    return {
      ok: true,
      model: activeModel,
      reply: finalReplyText,
      thoughtSummary,
      card: toolCtx.bestCard,
      toolsUsed: Array.from(new Set(toolCtx.toolsUsed)),
      shiftsImported: toolCtx.shiftsImported,
      tokens: toolCtx.tokens,
      tokenUsage: updatedTokenUsage,
      message: persistedMessage
    };
  }

  // ===== MODE A: REAL-TIME SSE STREAMING (GroqCloud ~500-1000 tok/s!) =====
  if (wantStream) {
    const encoder = new TextEncoder();
    const sseStream = new ReadableStream({
      async start(controller) {
        const emit = (event: string, data: unknown) => {
          controller.enqueue(encoder.encode(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`));
        };

        try {
          let activeModel = modelChain[0];
          let finalReplyText = '';

          for (let hop = 0; hop < 4; hop++) {
            const { model, response } = await openGroqCompletion({
              apiKey: groqApiKey,
              models: modelChain,
              cacheBucket,
              messages,
              tools: openAITools,
              stream: true,
              temperature: parsedAttachment ? 0.2 : (isVoiceCall ? 0.5 : 0.6),
              maxTokens: isVoiceCall ? 450 : 1400,
              timeoutMs: parsedAttachment ? 26000 : 18000,
              reasoningEffort: 'low'
            });
            activeModel = model;

            if (!response.ok) {
              const errTxt = await response.text().catch(() => '');
              emit('error', { error: `Groq HTTP ${response.status}: ${errTxt.slice(0, 220)}` });
              controller.close();
              return;
            }

            let streamedAnyText = false;
            const turn = await consumeGroqSSE(response, (chunk) => {
              const cleanChunk = chunk.replace(/[❤️❤😘🥰😍💋💕💞💓💗💖💘💝]+/gu, '');
              if (cleanChunk.length > 0) {
                streamedAnyText = true;
                emit('delta', { text: cleanChunk });
              }
            });

            if (turn.usage) {
              toolCtx.tokens.inputTokens += turn.usage.promptTokens;
              toolCtx.tokens.outputTokens += turn.usage.completionTokens;
              toolCtx.tokens.cachedTokens += turn.usage.cachedTokens;
            }

            if (turn.toolCalls.length === 0) {
              finalReplyText = turn.text;
              break;
            }

            if (streamedAnyText) {
              emit('reset', {});
            }

            emit('status', { label: toolStatusLabel(turn.toolCalls[0].name, locale) });

            messages.push({
              role: 'assistant',
              content: turn.text || null,
              tool_calls: turn.toolCalls.map((tc) => ({
                id: tc.id,
                type: 'function',
                function: { name: tc.name, arguments: tc.rawArguments }
              }))
            });

            const toolResults = await Promise.all(
              turn.toolCalls.map(async (tc) => {
                const toolOutput = await executeTool(tc.name, tc.args, toolCtx);
                return { tc, toolOutput };
              })
            );

            for (const { tc, toolOutput } of toolResults) {
              messages.push({
                role: 'tool',
                tool_call_id: tc.id,
                name: tc.name,
                content: JSON.stringify(toolOutput)
              });
            }
          }

          // Guaranteed tool-free synthesis turn if all tool hops finished without prose text
          if (!finalReplyText.trim()) {
            const synthesisMessages = [
              ...messages,
              {
                role: 'system',
                content:
                  locale === 'en'
                    ? 'Now answer the user directly in natural, warm, concise prose using all context gathered above. Do not call any tools.'
                    : 'Sekarang jawab pertanyaan user secara langsung dengan bahasa natural, hangat, dan informatif berdasarkan semua data di atas tanpa memanggil tool lagi.'
              }
            ];
            const { model: synthModel, response: synthResp } = await openGroqCompletion({
              apiKey: groqApiKey,
              models: modelChain,
              cacheBucket,
              messages: synthesisMessages,
              tools: undefined,
              stream: true,
              temperature: 0.6,
              maxTokens: isVoiceCall ? 450 : 1200,
              timeoutMs: 16000,
              reasoningEffort: 'low'
            });
            activeModel = synthModel;
            if (synthResp.ok) {
              const synthTurn = await consumeGroqSSE(synthResp, (chunk) => {
                const cleanChunk = chunk.replace(/[❤️❤😘🥰😍💋💕💞💓💗💖💘💝]+/gu, '');
                if (cleanChunk.length > 0) {
                  emit('delta', { text: cleanChunk });
                }
              });
              if (synthTurn.usage) {
                toolCtx.tokens.inputTokens += synthTurn.usage.promptTokens;
                toolCtx.tokens.outputTokens += synthTurn.usage.completionTokens;
                toolCtx.tokens.cachedTokens += synthTurn.usage.cachedTokens;
              }
              finalReplyText = synthTurn.text;
            }
          }

          const finalPayload = await persistAndFinalize(activeModel, finalReplyText);
          emit('done', finalPayload);
        } catch (err) {
          emit('error', { error: err instanceof Error ? err.message : 'Streaming terputus.' });
        } finally {
          controller.close();
        }
      }
    });

    return new Response(sseStream, {
      status: 200,
      headers: {
        ...corsHeaders,
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache, no-transform',
        Connection: 'keep-alive'
      }
    });
  }

  // ===== MODE B: STANDARD JSON (Voice Call, Direct Schedule Import, Backward-Compat) =====
  let activeModel = modelChain[0];
  let finalReplyText = '';

  for (let hop = 0; hop < 4; hop++) {
    const { model, response } = await openGroqCompletion({
      apiKey: groqApiKey,
      models: modelChain,
      cacheBucket,
      messages,
      tools: openAITools,
      stream: false,
      temperature: parsedAttachment ? 0.2 : (isVoiceCall ? 0.5 : 0.6),
      maxTokens: isVoiceCall ? 450 : 1400,
      timeoutMs: parsedAttachment ? 26000 : (isVoiceCall ? 12000 : 18000),
      reasoningEffort: 'low'
    });
    activeModel = model;

    if (!response.ok) {
      const errTxt = await response.text().catch(() => '');
      return json({ error: `Groq HTTP ${response.status}: ${errTxt.slice(0, 220)}` }, 502);
    }

    const turn = await parseGroqJsonResponse(response);
    if (turn.usage) {
      toolCtx.tokens.inputTokens += turn.usage.promptTokens;
      toolCtx.tokens.outputTokens += turn.usage.completionTokens;
      toolCtx.tokens.cachedTokens += turn.usage.cachedTokens;
    }

    if (turn.toolCalls.length === 0) {
      finalReplyText = turn.text;
      break;
    }

    messages.push({
      role: 'assistant',
      content: turn.text || null,
      tool_calls: turn.toolCalls.map((tc) => ({
        id: tc.id,
        type: 'function',
        function: { name: tc.name, arguments: tc.rawArguments }
      }))
    });

    const toolResults = await Promise.all(
      turn.toolCalls.map(async (tc) => {
        const toolOutput = await executeTool(tc.name, tc.args, toolCtx);
        return { tc, toolOutput };
      })
    );

    for (const { tc, toolOutput } of toolResults) {
      messages.push({
        role: 'tool',
        tool_call_id: tc.id,
        name: tc.name,
        content: JSON.stringify(toolOutput)
      });
    }
  }

  // Guaranteed tool-free synthesis turn if all tool hops finished without prose text
  if (!finalReplyText.trim()) {
    const synthesisMessages = [
      ...messages,
      {
        role: 'system',
        content:
          locale === 'en'
            ? 'Now answer the user directly in natural, warm, concise prose using all context gathered above. Do not call any tools.'
            : 'Sekarang jawab pertanyaan user secara langsung dengan bahasa natural, hangat, dan informatif berdasarkan semua data di atas tanpa memanggil tool lagi.'
      }
    ];
    const { model: synthModel, response: synthResp } = await openGroqCompletion({
      apiKey: groqApiKey,
      models: modelChain,
      cacheBucket,
      messages: synthesisMessages,
      tools: undefined,
      stream: false,
      temperature: 0.6,
      maxTokens: isVoiceCall ? 450 : 1200,
      timeoutMs: 16000,
      reasoningEffort: 'low'
    });
    activeModel = synthModel;
    if (synthResp.ok) {
      const synthTurn = await parseGroqJsonResponse(synthResp);
      if (synthTurn.usage) {
        toolCtx.tokens.inputTokens += synthTurn.usage.promptTokens;
        toolCtx.tokens.outputTokens += synthTurn.usage.completionTokens;
        toolCtx.tokens.cachedTokens += synthTurn.usage.cachedTokens;
      }
      finalReplyText = synthTurn.text;
    }
  }

  const finalPayload = await persistAndFinalize(activeModel, finalReplyText);
  return json(finalPayload);
});
