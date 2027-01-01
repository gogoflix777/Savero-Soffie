import type { SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { haversineKm, json } from '../_shared/cors.ts';
import {
  GROQ_FAST_JSON_MODELS,
  GROQ_VISION_MODELS,
  openGroqCompletion,
  parseGroqJsonResponse,
  type GroqContentPart
} from '../_shared/groq.ts';
import type { AgentRequestBody } from './types.ts';

export async function handleResolveVenueDetail(
  client: SupabaseClient,
  body: AgentRequestBody,
  googleMapsApiKey: string | undefined
): Promise<Response> {
  const vLat = Number(body.venueLat);
  const vLng = Number(body.venueLng);
  if (!Number.isFinite(vLat) || !Number.isFinite(vLng)) {
    return json({ error: 'Koordinat venue tidak valid.' }, 400);
  }

  const { data: places } = await client
    .from('known_places')
    .select('label,category,lat,lng,radius_m');

  for (const p of places ?? []) {
    const distMeters = haversineKm(vLat, vLng, Number(p.lat), Number(p.lng)) * 1000;
    if (distMeters <= Math.max(120, Number(p.radius_m ?? 120))) {
      return json({
        ok: true,
        title: String(p.label),
        category: String(p.category ?? 'lainnya'),
        address: String(p.label),
        mapUrl: `https://maps.google.com/?q=${vLat},${vLng}`,
        source: 'known_place'
      });
    }
  }

  if (googleMapsApiKey) {
    try {
      const nearbyRes = await fetch('https://places.googleapis.com/v1/places:searchNearby', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-Goog-Api-Key': googleMapsApiKey,
          'X-Goog-FieldMask': 'places.displayName,places.formattedAddress,places.primaryType,places.types,places.googleMapsUri,places.location'
        },
        body: JSON.stringify({
          maxResultCount: 3,
          rankPreference: 'DISTANCE',
          locationRestriction: {
            circle: {
              center: { latitude: vLat, longitude: vLng },
              radius: 140.0
            }
          }
        })
      });
      if (nearbyRes.ok) {
        const nj = await nearbyRes.json();
        const top = Array.isArray(nj?.places) ? nj.places[0] : null;
        const placeName = String(top?.displayName?.text ?? '').trim();
        if (placeName) {
          const rawTypes: string[] = [
            String(top?.primaryType ?? ''),
            ...(Array.isArray(top?.types) ? top.types.map(String) : [])
          ].map((t) => t.toLowerCase());

          let category = 'lainnya';
          if (rawTypes.some((t) => t.includes('cafe') || t.includes('coffee') || t.includes('tea'))) category = 'kafe';
          else if (rawTypes.some((t) => t.includes('restaurant') || t.includes('food') || t.includes('bakery') || t.includes('meal'))) category = 'restoran';
          else if (rawTypes.some((t) => t.includes('hotel') || t.includes('lodging') || t.includes('resort'))) category = 'hotel';
          else if (rawTypes.some((t) => t.includes('movie') || t.includes('cinema'))) category = 'bioskop';
          else if (rawTypes.some((t) => t.includes('beach'))) category = 'pantai';
          else if (rawTypes.some((t) => t.includes('park') || t.includes('garden'))) category = 'taman';
          else if (rawTypes.some((t) => t.includes('gym') || t.includes('mall') || t.includes('amusement') || t.includes('tourist'))) category = 'rekreasi';

          return json({
            ok: true,
            title: placeName,
            category,
            address: String(top?.formattedAddress ?? '').trim() || placeName,
            mapUrl: String(top?.googleMapsUri ?? `https://maps.google.com/?q=${vLat},${vLng}`),
            source: 'google_places'
          });
        }
      }
    } catch {
      // fallback cleanly below
    }
  }

  return json({
    ok: true,
    title: '',
    category: 'lainnya',
    address: '',
    mapUrl: `https://maps.google.com/?q=${vLat},${vLng}`,
    source: 'fallback'
  });
}

export async function handleExtractFloHistory(
  client: SupabaseClient,
  body: AgentRequestBody,
  prompt: string,
  todayYMD: string,
  groqApiKey: string | undefined
): Promise<Response> {
  if (!groqApiKey) {
    return json({
      ok: false,
      error: 'Secret GROQ_API_KEY belum dipasang di Supabase. Data siklus kesehatan privat hanya diproses lewat GroqCloud (no-training).'
    }, 503);
  }

  const contentParts: GroqContentPart[] = [];
  let hasImage = false;

  if (body.attachment) {
    const att = body.attachment;
    if (att.base64Data && att.base64Data.length > 0) {
      const rawMime = (att.mimeType ?? '').toLowerCase();
      if (rawMime === 'application/pdf' || att.kind === 'pdf') {
        return json({
          ok: false,
          error: 'Untuk menjaga privasi data siklus, kirimkan screenshot gambar riwayat Flo (JPG/PNG) atau tempel teks tanggalnya.'
        }, 400);
      }
      const cleanB64 = att.base64Data.includes(',') ? att.base64Data.split(',').pop()! : att.base64Data;
      const effectiveMime = rawMime.startsWith('image/') ? rawMime : 'image/jpeg';
      contentParts.push({
        type: 'image_url',
        image_url: { url: `data:${effectiveMime};base64,${cleanB64}` }
      });
      hasImage = true;
    }
    if (att.textContent && att.textContent.trim().length > 0) {
      contentParts.push({ type: 'text', text: `[TEKS RIWAYAT FLO]\n${att.textContent.slice(0, 12000)}` });
    }
  }

  const extractPrompt = [
    'Kamu mengekstrak RIWAYAT TANGGAL HAID AKTUAL (hanya hari haid yang sudah benar-benar terjadi, BUKAN prediksi garis putus-putus / masa depan!) dari screenshot aplikasi Flo, Clue, Apple Health, atau daftar teks yang diberikan pengguna.',
    `Tanggal hari ini (Jakarta WIB): ${todayYMD}. Tahun sekarang: ${todayYMD.slice(0, 4)}.`,
    'ATURAN KETAT:',
    '1. Ambil HANYA tanggal mulai haid yang AKTUAL (lingkaran penuh / merah solid di Flo, atau daftar riwayat siklus lampau). ABAIKAN tanggal prediksi garis putus-putus dan ABAIKAN tanggal masa depan > hari ini!',
    '2. Untuk setiap siklus, tentukan `startDate` (YYYY-MM-DD) dan `periodLength` (integer 2..10, default 5 bila durasi tidak tampak jelas).',
    '3. Jika tahun tidak tertulis di screenshot, inferensikan tahun yang paling masuk akal terhadap tanggal hari ini (jangan pernah menebak tanggal di masa depan!).',
    '4. Kembalikan HANYA JSON valid: {"cycles":[{"startDate":"YYYY-MM-DD","periodLength":5,"notes":"Impor riwayat Flo"}],"note":"Ringkasan singkat 1 kalimat"}',
    prompt ? `\nCatatan/teks pengguna:\n${prompt}` : ''
  ].join('\n');

  contentParts.push({ type: 'text', text: extractPrompt });

  const { response: gRes } = await openGroqCompletion({
    apiKey: groqApiKey,
    models: hasImage ? GROQ_VISION_MODELS : GROQ_FAST_JSON_MODELS,
    cacheBucket: hasImage ? 'flo_vision' : 'flo_text',
    messages: [
      { role: 'system', content: 'Ekstraktor data siklus medis yang akurat. Kembalikan HANYA JSON valid tanpa markdown.' },
      { role: 'user', content: hasImage ? contentParts : contentParts.map((p) => (p.type === 'text' ? p.text : '')).join('\n\n') }
    ],
    stream: false,
    temperature: 0.1,
    maxTokens: 1100,
    jsonMode: true,
    timeoutMs: 24000,
    reasoningEffort: 'low'
  });

  if (!gRes.ok) {
    return json({ ok: false, error: `Gagal membaca riwayat Flo lewat Groq (HTTP ${gRes.status}).` }, 502);
  }

  const turn = await parseGroqJsonResponse(gRes);
  if (turn.usage && (turn.usage.promptTokens > 0 || turn.usage.completionTokens > 0)) {
    await client.rpc('increment_provider_token_usage', {
      p_usage_date: todayYMD,
      p_provider: 'groq',
      p_input: turn.usage.promptTokens,
      p_output: turn.usage.completionTokens,
      p_cached: turn.usage.cachedTokens
    });
  }

  const rawText = turn.text;

  let parsed: { cycles?: Array<{ startDate?: string; periodLength?: number; notes?: string }>; note?: string } = {};
  try {
    parsed = JSON.parse(rawText);
  } catch {
    const s = rawText.indexOf('{');
    const e = rawText.lastIndexOf('}');
    if (s >= 0 && e > s) {
      try { parsed = JSON.parse(rawText.slice(s, e + 1)); } catch { /* ignore */ }
    }
  }

  const seen = new Set<string>();
  const cleanCycles = (Array.isArray(parsed.cycles) ? parsed.cycles : [])
    .map((c) => ({
      startDate: String(c?.startDate ?? '').trim(),
      periodLength: Math.max(2, Math.min(10, Math.round(Number(c?.periodLength ?? 5) || 5))),
      notes: typeof c?.notes === 'string' && c.notes.trim() ? c.notes.trim().slice(0, 140) : 'Impor riwayat Flo'
    }))
    .filter((c) => /^\d{4}-\d{2}-\d{2}$/.test(c.startDate) && c.startDate <= todayYMD && !seen.has(c.startDate) && (seen.add(c.startDate), true))
    .sort((a, b) => a.startDate.localeCompare(b.startDate));

  return json({
    ok: true,
    cycles: cleanCycles,
    note: typeof parsed.note === 'string' ? parsed.note.trim() : null
  });
}

export async function handleResolveOtwContext(params: {
  client: SupabaseClient;
  body: AgentRequestBody;
  threadId: string;
  senderProfile: 'Savero' | 'Soffie';
  partnerDisplayName: string;
  prompt: string;
  nowJkt: { dateYMD: string; timeHM: string; weekday: string };
  dryRun: boolean;
  groqApiKey: string | undefined;
  googleMapsApiKey: string | undefined;
}): Promise<Response> {
  const { client, body, threadId, senderProfile, partnerDisplayName, prompt, nowJkt, dryRun, groqApiKey, googleMapsApiKey } = params;
  if (!prompt) return json({ ok: true, status: 'not_travel' });

  const lowerPrompt = prompt.toLowerCase().trim();

  // ZONA 1 FAST-PATH: Deterministic local non-travel filter (0 tokens, 0 AI calls!)
  if (
    !body.pendingOtwContext &&
    (/otw\s+(tidur|mandi|mimpi|makan|belajar|nangis|kaya|rebahan|bobok|bobo|sholat|solat|wudhu)/i.test(lowerPrompt) ||
      /(besok|nanti|kemarin|tadi\s+udah|jangan\s+otw|gak\s+jadi|nggak\s+jadi|belum\?|\?$)/i.test(lowerPrompt))
  ) {
    return json({ ok: true, status: 'not_travel' });
  }

  const [{ data: recentMsgs }, { data: places }, { data: locs }] = await Promise.all([
    client
      .from('chat_messages')
      .select('sender_role,body,created_at')
      .eq('thread_id', threadId)
      .eq('deleted_for_everyone', false)
      .order('created_at', { ascending: false })
      .limit(7),
    client.from('known_places').select('label,aliases,owner_scope,lat,lng,radius_m'),
    client.from('live_locations').select('profile,lat,lng,area_label,ghost_mode,speed_mps')
  ]);

  const partnerNameCanonical = senderProfile === 'Savero' ? 'Soffie' : 'Savero';
  const partnerLoc = (locs ?? []).find((l) => l.profile === partnerNameCanonical);
  const senderLocRow = (locs ?? []).find((l) => l.profile === senderProfile);
  const originLat = Number.isFinite(Number(body.senderLat)) ? Number(body.senderLat) : Number(senderLocRow?.lat ?? -7.0051);
  const originLng = Number.isFinite(Number(body.senderLng)) ? Number(body.senderLng) : Number(senderLocRow?.lng ?? 110.4381);
  const speedMps = Number.isFinite(Number(body.senderSpeedMps)) ? Number(body.senderSpeedMps) : Number(senderLocRow?.speed_mps ?? 0);

  // ZONA 1 DETERMINISTIC LOCAL MATCH: resolve known_places & partner directly without touching AI!
  const hasTravelVerb = Boolean(body.pendingOtwContext) || /\b(otw|berangkat|meluncur|jalan ke|menuju|jemput|ke arah)\b/i.test(lowerPrompt);
  if (hasTravelVerb) {
    const localKnown = (places ?? []).find((p) => {
      const lbl = String(p.label ?? '').toLowerCase().trim();
      const aliases = Array.isArray(p.aliases) ? p.aliases.map((a: string) => String(a).toLowerCase().trim()).filter(Boolean) : [];
      if (lbl.length >= 3 && lowerPrompt.includes(lbl)) return true;
      return aliases.some((a) => a.length >= 3 && lowerPrompt.includes(a));
    });
    if (localKnown) {
      return json({
        ok: true,
        status: 'resolved',
        destinationLabel: String(localKnown.label),
        lat: Number(localKnown.lat),
        lng: Number(localKnown.lng),
        address: String(localKnown.label)
      });
    }

    const headingToPartner =
      /\b(ke kamu|jemput kamu|ke tempatmu|jemput|otw kamu|otw soffie|otw savero|otw vero)\b/i.test(lowerPrompt) ||
      (partnerDisplayName.length >= 3 && lowerPrompt.includes(`ke ${partnerDisplayName.toLowerCase()}`));
    if (headingToPartner && partnerLoc && !partnerLoc.ghost_mode) {
      return json({
        ok: true,
        status: 'resolved',
        destinationLabel: partnerNameCanonical,
        lat: Number(partnerLoc.lat),
        lng: Number(partnerLoc.lng),
        address: String(partnerLoc.area_label ?? partnerNameCanonical)
      });
    }
  }

  // PRIVACY FIREWALL: Never send private couple OTW messages to Gemini Free Tier — Groq ONLY!
  if (!groqApiKey) {
    return json({ ok: true, status: 'not_travel' });
  }

  const recentText = [...(recentMsgs ?? [])]
    .reverse()
    .map((m) => `[${m.sender_role}]: ${String(m.body ?? '').slice(0, 160)}`)
    .join('\n');

  const knownPlacesBrief = (places ?? []).map((p) => ({
    label: p.label,
    owner: p.owner_scope,
    aliases: p.aliases
  }));

  const otwClassifierPrompt = [
    'Kamu adalah penganalisis konteks perjalanan real-time untuk Savero & Soffie di Semarang.',
    'Tugasmu: tentukan apakah pesan terbaru pengirim benar-benar berarti dia SEDANG BERANGKAT / MENUJU suatu lokasi SEKARANG.',
    '',
    'ATURAN PENTING (ANTI SALAH DETEKSI):',
    '- Pilih intent="not_travel" jika:',
    '  * Metafora/candaan: "otw tidur", "otw mandi", "otw mimpi", "otw makan", "otw belajar", "otw nangis", "otw kaya".',
    '  * Rencana masa depan: "besok otw jam 7", "nanti malam otw", "bentar lagi baru otw", "minggu depan ke kafe".',
    '  * Lampau: "tadi udah otw", "kemarin otw rumah".',
    '  * Pertanyaan ke pasangan: "kamu udah otw belum?", "jadi otw gak?".',
    '  * Larangan/batal: "jangan otw dulu hujan", "gak jadi otw".',
    '- Pilih intent="resolved_known_place" jika tujuannya jelas cocok dengan salah satu Landmark di `known_places`.',
    '- Pilih intent="resolved_partner" jika tujuannya menuju lokasi pasangan ("otw kamu", "jemput", "ke tempatmu").',
    '- Pilih intent="resolved_place_query" jika tujuannya adalah NAMA TEMPAT SPESIFIK (mis. "KOV BSB", "DP Mall", "Paragon", "Mie Gacoan Tembalang", "RS Kariadi").',
    '- Pilih intent="needs_clarification" HANYA jika pengirim jelas sedang berangkat SEKARANG TETAPI nama tempat spesifiknya BELUM jelas. Buat `question_text` singkat, netral seperti asisten pribadi (tanpa panggilan romantis).',
    '',
    `Waktu Jakarta: ${nowJkt.weekday} ${nowJkt.dateYMD} ${nowJkt.timeHM} WIB`,
    `Pengirim: ${senderProfile} (kecepatan GPS: ${speedMps.toFixed(1)} m/s)`,
    `Pasangan: ${partnerNameCanonical} (${partnerLoc && !partnerLoc.ghost_mode ? `lokasi: ${partnerLoc.area_label ?? 'Semarang'}` : 'lokasi dijeda'})`,
    `Sedang menunggu jawaban lanjutan OTW sebelumnya?: ${body.pendingOtwContext ? `YA ("${body.pendingOtwContext}")` : 'TIDAK'}`,
    `Daftar Landmark (known_places): ${JSON.stringify(knownPlacesBrief)}`,
    `Riwayat 6 Pesan Terakhir:\n${recentText || '(kosong)'}`,
    `Pesan Terbaru dari ${senderProfile}: "${prompt}"`,
    '',
    'Kembalikan HANYA JSON valid:',
    '{"intent":"not_travel"|"resolved_known_place"|"resolved_partner"|"resolved_place_query"|"needs_clarification","known_place_label":"...","place_query":"...","question_text":"...","suggested_choices":["..."]}'
  ].join('\n');

  const { response: otwRes } = await openGroqCompletion({
    apiKey: groqApiKey,
    models: GROQ_FAST_JSON_MODELS,
    cacheBucket: 'otw_json',
    messages: [
      { role: 'system', content: 'Klasifikator intent OTW real-time. Kembalikan HANYA JSON valid.' },
      { role: 'user', content: otwClassifierPrompt }
    ],
    stream: false,
    temperature: 0.1,
    maxTokens: 320,
    jsonMode: true,
    timeoutMs: 10000,
    reasoningEffort: 'low'
  });

  if (!otwRes.ok) {
    return json({ ok: true, status: 'not_travel' });
  }

  const otwTurn = await parseGroqJsonResponse(otwRes);
  if (!dryRun && otwTurn.usage && (otwTurn.usage.promptTokens > 0 || otwTurn.usage.completionTokens > 0)) {
    await client.rpc('increment_provider_token_usage', {
      p_usage_date: nowJkt.dateYMD,
      p_provider: 'groq',
      p_input: otwTurn.usage.promptTokens,
      p_output: otwTurn.usage.completionTokens,
      p_cached: otwTurn.usage.cachedTokens
    });
  }

  const rawOtwText = otwTurn.text;

  let parsedOtw: {
    intent?: string;
    known_place_label?: string;
    place_query?: string;
    question_text?: string;
    suggested_choices?: string[];
  } = {};
  try {
    parsedOtw = JSON.parse(rawOtwText);
  } catch {
    const s = rawOtwText.indexOf('{');
    const e = rawOtwText.lastIndexOf('}');
    if (s >= 0 && e > s) {
      try { parsedOtw = JSON.parse(rawOtwText.slice(s, e + 1)); } catch { /* ignore */ }
    }
  }

  const intent = String(parsedOtw.intent ?? 'not_travel');

  if (intent === 'not_travel') {
    return json({ ok: true, status: 'not_travel' });
  }

  if (intent === 'resolved_partner' && partnerLoc && !partnerLoc.ghost_mode) {
    return json({
      ok: true,
      status: 'resolved',
      destinationLabel: partnerDisplayName,
      lat: Number(partnerLoc.lat),
      lng: Number(partnerLoc.lng),
      address: String(partnerLoc.area_label ?? partnerDisplayName)
    });
  }

  if (intent === 'resolved_known_place') {
    const want = String(parsedOtw.known_place_label ?? '').toLowerCase().trim();
    const matched = (places ?? []).find((p) => {
      const lbl = String(p.label ?? '').toLowerCase();
      const als = Array.isArray(p.aliases) ? p.aliases.map((a: string) => a.toLowerCase()) : [];
      return lbl === want || lbl.includes(want) || want.includes(lbl) || als.some((a) => want.includes(a));
    });
    if (matched) {
      return json({
        ok: true,
        status: 'resolved',
        destinationLabel: String(matched.label),
        lat: Number(matched.lat),
        lng: Number(matched.lng),
        address: String(matched.label)
      });
    }
  }

  if (intent === 'resolved_place_query' && googleMapsApiKey) {
    const q = String(parsedOtw.place_query ?? prompt).trim();
    if (q) {
      try {
        const pRes = await fetch('https://places.googleapis.com/v1/places:searchText', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-Goog-Api-Key': googleMapsApiKey,
            'X-Goog-FieldMask': 'places.displayName,places.formattedAddress,places.location'
          },
          body: JSON.stringify({
            textQuery: q.toLowerCase().includes('semarang') ? q : `${q} Semarang`,
            maxResultCount: 3,
            locationBias: {
              circle: {
                center: { latitude: originLat, longitude: originLng },
                radius: 25000
              }
            }
          })
        });
        if (pRes.ok) {
          const pj = await pRes.json();
          const top = Array.isArray(pj?.places) ? pj.places[0] : null;
          const lat = Number(top?.location?.latitude);
          const lng = Number(top?.location?.longitude);
          const title = String(top?.displayName?.text ?? '').trim();
          if (title && Number.isFinite(lat) && Number.isFinite(lng)) {
            return json({
              ok: true,
              status: 'resolved',
              destinationLabel: title,
              lat,
              lng,
              address: String(top?.formattedAddress ?? title)
            });
          }
        }
      } catch {
        // fall through to clarification
      }
    }
  }

  if (intent === 'needs_clarification') {
    const defaultChoices: string[] = [];
    if (partnerLoc && !partnerLoc.ghost_mode) defaultChoices.push(`Ke ${partnerDisplayName}`);
    for (const p of (places ?? []).slice(0, 3)) {
      defaultChoices.push(String(p.label));
    }
    const choices = Array.isArray(parsedOtw.suggested_choices) && parsedOtw.suggested_choices.length > 0
      ? parsedOtw.suggested_choices.slice(0, 4).map(String)
      : defaultChoices.slice(0, 4);

    return json({
      ok: true,
      status: 'needs_clarification',
      questionText: String(parsedOtw.question_text ?? '').trim() || 'OTW ke mana nih?',
      suggestedChoices: choices
    });
  }

  return json({ ok: true, status: 'not_travel' });
}
