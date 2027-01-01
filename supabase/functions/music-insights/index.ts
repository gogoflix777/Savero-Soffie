import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { jakartaTodayYMD } from '../_shared/cors.ts';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

interface LyricAnnotationItem {
  id: string;
  fragment: string;
  explanationId: string;
  geniusOriginal?: string | null;
  verified?: boolean;
  source: 'Genius' | 'Mimo';
}

interface GeniusLookupResult {
  songId: number;
  url: string;
  fullTitle: string;
  descriptionPlain: string;
  releaseDate: string | null;
  writers: string | null;
  producers: string | null;
  albumName: string | null;
  referents: Array<{
    id: number;
    fragment: string;
    annotationPlain: string;
    verified: boolean;
  }>;
}

function normalizeKey(title: string, artist: string): string {
  const clean = (s: string) =>
    s
      .toLowerCase()
      .replace(/\([^)]*\)/g, ' ')
      .replace(/\[[^\]]*\]/g, ' ')
      .replace(/[^a-z0-9]+/g, ' ')
      .trim();
  return `${clean(title)}::${clean(artist.split(',')[0] ?? artist)}`;
}

function cleanSongTerm(title: string): string {
  return title
    .replace(/\((?:official|audio|music video|lyric|lyrics|visualizer|live|remastered|feat\.?|ft\.?)[^)]*\)/gi, '')
    .replace(/\[[^\]]*\]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function primaryArtistName(artist: string): string {
  return artist
    .split(/,|&|\bfeat\.?\b|\bft\.?\b|•/i)[0]
    .trim();
}

function stripJsonFences(raw: string): string {
  const trimmed = raw.trim();
  const fenced = /^```(?:json)?\s*([\s\S]*?)\s*```$/i.exec(trimmed);
  return fenced ? fenced[1].trim() : trimmed;
}

async function fetchGeniusSongAndReferents(
  title: string,
  artist: string,
  token: string,
): Promise<GeniusLookupResult | null> {
  const cleanTitle = cleanSongTerm(title);
  const mainArtist = primaryArtistName(artist);
  const query = `${cleanTitle} ${mainArtist}`.trim();
  const headers = {
    Authorization: `Bearer ${token}`,
    Accept: 'application/json',
    'User-Agent': 'SaveroSoffie-iOS/1.5',
  };

  try {
    const searchRes = await fetch(
      `https://api.genius.com/search?q=${encodeURIComponent(query)}`,
      { headers, signal: AbortSignal.timeout(10000) },
    );
    if (!searchRes.ok) return null;
    const searchJson = await searchRes.json();
    const hits = searchJson?.response?.hits;
    if (!Array.isArray(hits) || hits.length === 0) return null;

    const targetTitle = cleanTitle.toLowerCase();
    const targetArtist = mainArtist.toLowerCase();

    const bestHit =
      hits.find((h: Record<string, unknown>) => {
        const res = h.result as Record<string, unknown> | undefined;
        const rTitle = String(res?.title ?? '').toLowerCase();
        const rArtist = String((res?.primary_artist as Record<string, unknown> | undefined)?.name ?? '').toLowerCase();
        return (
          (rTitle.includes(targetTitle) || targetTitle.includes(rTitle)) &&
          (rArtist.includes(targetArtist) || targetArtist.includes(rArtist))
        );
      }) ??
      hits.find((h: Record<string, unknown>) => {
        const res = h.result as Record<string, unknown> | undefined;
        const rArtist = String((res?.primary_artist as Record<string, unknown> | undefined)?.name ?? '').toLowerCase();
        return rArtist.includes(targetArtist) || targetArtist.includes(rArtist);
      }) ??
      hits[0];

    const songSummary = bestHit?.result;
    const songId = Number(songSummary?.id ?? 0);
    if (!songId) return null;

    const [songRes, refRes] = await Promise.all([
      fetch(`https://api.genius.com/songs/${songId}?text_format=plain`, { headers, signal: AbortSignal.timeout(10000) }),
      fetch(`https://api.genius.com/referents?song_id=${songId}&per_page=35&text_format=plain`, { headers, signal: AbortSignal.timeout(10000) }),
    ]);

    const songData = songRes.ok ? (await songRes.json())?.response?.song : null;
    const refData = refRes.ok ? (await refRes.json())?.response?.referents : [];

    const writersList = Array.isArray(songData?.writer_artists)
      ? songData.writer_artists.map((w: { name?: string }) => w.name).filter(Boolean).slice(0, 5)
      : [];
    const producersList = Array.isArray(songData?.producer_artists)
      ? songData.producer_artists.map((p: { name?: string }) => p.name).filter(Boolean).slice(0, 5)
      : [];

    const referents: GeniusLookupResult['referents'] = [];
    if (Array.isArray(refData)) {
      for (const r of refData) {
        const frag = String(r?.fragment ?? '').trim();
        const anns = Array.isArray(r?.annotations) ? r.annotations : [];
        const firstAnn = anns[0];
        const body = String(firstAnn?.body?.plain ?? '').trim();
        if (frag.length >= 4 && body.length >= 12) {
          referents.push({
            id: Number(r?.id ?? referents.length),
            fragment: frag,
            annotationPlain: body.slice(0, 900),
            verified: Boolean(firstAnn?.verified),
          });
        }
      }
    }

    const rawDesc = String(songData?.description?.plain ?? '').trim();
    const cleanedDesc = rawDesc === '?' ? '' : rawDesc;

    return {
      songId,
      url: String(songData?.url ?? songSummary?.url ?? ''),
      fullTitle: String(songData?.full_title ?? songSummary?.full_title ?? `${title} - ${artist}`),
      descriptionPlain: cleanedDesc.slice(0, 2200),
      releaseDate: songData?.release_date_for_display ? String(songData.release_date_for_display) : null,
      writers: writersList.length > 0 ? writersList.join(', ') : null,
      producers: producersList.length > 0 ? producersList.join(', ') : null,
      albumName: songData?.album?.name ? String(songData.album.name) : null,
      referents: referents.slice(0, 24),
    };
  } catch {
    return null;
  }
}

async function fetchWikipediaSummary(title: string, artist: string): Promise<string | null> {
  const cleanTitle = cleanSongTerm(title);
  const candidates = [
    `https://id.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(cleanTitle.replace(/\s+/g, '_'))}`,
    `https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(cleanTitle.replace(/\s+/g, '_'))}`,
    `https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(`${cleanTitle} (song)`.replace(/\s+/g, '_'))}`,
  ];
  const lowerArtist = primaryArtistName(artist).toLowerCase();

  for (const url of candidates) {
    try {
      const res = await fetch(url, {
        headers: { 'User-Agent': 'SaveroSoffie-iOS/1.5 (private couple music app)' },
        signal: AbortSignal.timeout(7000),
      });
      if (!res.ok) continue;
      const data = await res.json();
      const extract = String(data?.extract ?? '').trim();
      if (extract.length < 40) continue;
      const lowerExt = extract.toLowerCase();
      if (
        lowerExt.includes(lowerArtist) ||
        lowerExt.includes('song') ||
        lowerExt.includes('lagu') ||
        lowerExt.includes('single') ||
        lowerExt.includes('album')
      ) {
        return extract.slice(0, 1200);
      }
    } catch {
      continue;
    }
  }
  return null;
}

async function discoverFallbackFlashModel(apiKey: string, tried: Set<string>): Promise<string | null> {
  try {
    const mRes = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models?key=${encodeURIComponent(apiKey)}`,
      { signal: AbortSignal.timeout(8000) },
    );
    if (!mRes.ok) return null;
    const mj = await mRes.json();
    const models: Array<{ name?: string; supportedGenerationMethods?: string[] }> = Array.isArray(mj?.models) ? mj.models : [];
    const usable = models
      .filter((m) => Array.isArray(m.supportedGenerationMethods) && m.supportedGenerationMethods.includes('generateContent'))
      .map((m) => String(m.name ?? '').replace(/^models\//, ''))
      .filter((id) =>
        id.includes('flash') &&
        !id.includes('tts') &&
        !id.includes('image') &&
        !id.includes('audio') &&
        !id.includes('embedding') &&
        !id.startsWith('gemini-1.') &&
        !id.startsWith('gemini-2.') &&
        !tried.has(id),
      );
    usable.sort().reverse();
    return usable[0] ?? null;
  } catch {
    return null;
  }
}

async function callGeminiText(
  apiKey: string,
  systemInstruction: string,
  userPrompt: string,
  expectJSON: boolean,
  useWebSearch = false,
  supabase?: SupabaseClient,
): Promise<{ text: string | null; modelUsed?: string; usedWebSearch?: boolean; lastError?: string }> {
  // Strict live Gemini 3.x chain (NEVER retired gemini-2.5!) + dynamic /v1beta/models fallback discovery
  const models = ['gemini-3.5-flash-lite', 'gemini-3.5-flash', 'gemini-3.8-flash', 'gemini-3.6-flash'];
  const tried = new Set<string>();
  let lastError = '';

  const attemptModel = async (
    model: string,
    withSearch: boolean,
  ): Promise<{ text: string; usedWebSearch: boolean } | null> => {
    tried.add(`${model}:${withSearch ? 'web' : 'plain'}`);
    try {
      const genConfig: Record<string, unknown> = {
        temperature: expectJSON ? 0.35 : 0.6,
        maxOutputTokens: expectJSON ? 2400 : 750,
      };
      if (expectJSON) {
        genConfig.responseMimeType = 'application/json';
      }
      if (model.startsWith('gemini-3')) {
        genConfig.thinkingConfig = { thinkingLevel: 'MINIMAL' };
      }

      const body: Record<string, unknown> = {
        systemInstruction: { parts: [{ text: systemInstruction }] },
        contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
        generationConfig: genConfig,
      };
      if (withSearch && !expectJSON) {
        body.tools = [{ google_search: {} }];
      }

      const res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${encodeURIComponent(apiKey)}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          signal: AbortSignal.timeout(22000),
          body: JSON.stringify(body),
        },
      );
      if (!res.ok) {
        const errTxt = (await res.text()).slice(0, 180);
        lastError = `${model} HTTP ${res.status}: ${errTxt}`;
        return null;
      }
      const payload = await res.json();
      const um = payload?.usageMetadata;
      if (supabase && um) {
        const pIn = Number(um.promptTokenCount ?? 0);
        const pOut = Number(um.candidatesTokenCount ?? 0);
        const pCached = Number(um.cachedContentTokenCount ?? 0);
        if (pIn > 0 || pOut > 0) {
          await supabase.rpc('increment_provider_token_usage', {
            p_usage_date: jakartaTodayYMD(),
            p_provider: 'gemini',
            p_input: pIn,
            p_output: pOut,
            p_cached: pCached,
          }).catch(() => null);
        }
      }
      const cand = payload?.candidates?.[0];
      const text = cand?.content?.parts
        ?.map((p: { text?: string }) => p.text ?? '')
        .join('')
        .trim();
      if (!text) return null;
      const webQueries = cand?.groundingMetadata?.webSearchQueries;
      const usedWeb = Boolean(withSearch && Array.isArray(webQueries) && webQueries.length > 0);
      return { text, usedWebSearch: usedWeb };
    } catch (e) {
      lastError = `${model}: ${e instanceof Error ? e.message : String(e)}`;
      return null;
    }
  };

  for (const model of models) {
    if (useWebSearch && !expectJSON) {
      const withWeb = await attemptModel(model, true);
      if (withWeb) return { text: withWeb.text, modelUsed: model, usedWebSearch: withWeb.usedWebSearch };
    }
    const plain = await attemptModel(model, false);
    if (plain) return { text: plain.text, modelUsed: model, usedWebSearch: false };
  }

  const discovered = await discoverFallbackFlashModel(apiKey, new Set(models));
  if (discovered) {
    const out = await attemptModel(discovered, false);
    if (out) return { text: out.text, modelUsed: discovered, usedWebSearch: false };
  }

  return { text: null, lastError };
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
    const geminiApiKey = Deno.env.get('GEMINI_API_KEY') ?? '';
    const geniusToken = (Deno.env.get('GENIUS_ACCESS_TOKEN') ?? '').trim();
    const authHeader = req.headers.get('Authorization') ?? '';

    if (!supabaseUrl || !anonKey || !authHeader) {
      return json({ error: 'Unauthorized' }, 401);
    }

    const supabase = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const body = await req.json();
    const action = String(body?.action ?? 'get_insights');

    // =========================================================================
    // ACTION 1: GET SONG STORY + PER-LYRIC BREAKDOWN (Genius API + Wiki + Mimo)
    // =========================================================================
    if (action === 'get_insights') {
      const title = String(body?.title ?? '').trim();
      const artist = String(body?.artist ?? '').trim();
      const lyricsLines: string[] = Array.isArray(body?.lyricsLines)
        ? body.lyricsLines.map((x: unknown) => String(x)).filter((s: string) => s.trim().length > 0).slice(0, 90)
        : [];
      const forceRefresh = Boolean(body?.forceRefresh);

      if (!title || !artist) {
        return json({ error: 'Missing title or artist' }, 400);
      }

      const songKey = normalizeKey(title, artist);
      const geniusConfigured = geniusToken.length > 10;

      if (!forceRefresh) {
        const { data: cached } = await supabase
          .from('song_insights_cache')
          .select('*')
          .eq('song_key', songKey)
          .maybeSingle();

        const cachedAnns = Array.isArray(cached?.annotations_json) ? cached.annotations_json : [];
        const hasUsefulCache = Boolean(cached && (cached.story_summary || cachedAnns.length > 0));
        if (hasUsefulCache && (!geniusConfigured || cached.has_genius_data)) {
          return json({
            ok: true,
            cached: true,
            geniusConfigured,
            songKey,
            geniusSongId: cached.genius_song_id,
            geniusUrl: cached.genius_url,
            storySummary: cached.story_summary,
            releaseDate: cached.release_date,
            writers: cached.writers,
            producers: cached.producers,
            albumName: cached.album_name,
            sourceBadge: cached.source_badge,
            hasGeniusData: cached.has_genius_data,
            annotations: cachedAnns,
          });
        }
      }

      const [genius, wiki] = await Promise.all([
        geniusConfigured ? fetchGeniusSongAndReferents(title, artist, geniusToken) : Promise.resolve(null),
        fetchWikipediaSummary(title, artist),
      ]);

      // Start with safe raw Genius/Wiki defaults so real Genius data is NEVER discarded if Gemini hiccups!
      let storySummary = genius?.descriptionPlain || wiki || '';
      let annotations: LyricAnnotationItem[] = (genius?.referents ?? []).slice(0, 20).map((r) => ({
        id: `g-${r.id}`,
        fragment: r.fragment,
        explanationId: r.annotationPlain,
        geniusOriginal: r.annotationPlain,
        verified: r.verified,
        source: 'Genius' as const,
      }));
      let sourceBadge = genius ? 'Genius + Mimo' : wiki ? 'Wikipedia + Mimo' : 'Mimo';

      if (geminiApiKey) {
        if (genius && genius.referents.length > 0) {
          const refPromptList = genius.referents.slice(0, 18).map((r, i) => ({
            idx: i,
            fragment: r.fragment,
            geniusNote: r.annotationPlain.slice(0, 500),
            verified: r.verified,
          }));

          const sys =
            'Kamu adalah kurator musik & editor lirik berbahasa Indonesia yang hangat, akurat, dan ringkas. Gunakan HANYA fakta dari Genius & Wikipedia yang diberikan — jangan mengarang fakta sejarah. Kembalikan JSON valid persis sesuai skema.';
          const prompt = `Lagu: "${title}" oleh ${artist}
Deskripsi Genius: ${genius.descriptionPlain || '(kosong)'}
Ringkasan Wikipedia: ${wiki || '(kosong)'}
Daftar Anotasi Genius (referents):
${JSON.stringify(refPromptList)}

Tugasmu:
1. Tulis "storySummary" (2-4 kalimat hangat & informatif dalam Bahasa Indonesia tentang latar belakang dan tema lagu ini).
2. Untuk setiap item di daftar referents, tulis "explanationId" (1-3 kalimat ringkas & natural dalam Bahasa Indonesia yang menjelaskan makna lirik berdasarkan catatan Genius tersebut).

Kembalikan JSON dengan format persis:
{
  "storySummary": "...",
  "items": [
    { "idx": 0, "explanationId": "..." }
  ]
}`;
          const res = await callGeminiText(geminiApiKey, sys, prompt, true, false, supabase);
          if (res.text) {
            try {
              const parsed = JSON.parse(stripJsonFences(res.text));
              if (typeof parsed?.storySummary === 'string' && parsed.storySummary.trim().length > 10) {
                storySummary = parsed.storySummary.trim();
              }
              const byIdx = new Map<number, string>();
              if (Array.isArray(parsed?.items)) {
                for (const it of parsed.items) {
                  if (typeof it?.idx === 'number' && typeof it?.explanationId === 'string' && it.explanationId.trim().length > 4) {
                    byIdx.set(it.idx, it.explanationId.trim());
                  }
                }
              }
              annotations = genius.referents.slice(0, 18).map((r, i) => ({
                id: `g-${r.id}`,
                fragment: r.fragment,
                explanationId: byIdx.get(i) || r.annotationPlain,
                geniusOriginal: r.annotationPlain,
                verified: r.verified,
                source: 'Genius' as const,
              }));
            } catch {
              // Keep raw Genius defaults safely!
            }
          }
        } else {
          const lyricsSample = lyricsLines.slice(0, 48).join('\n');
          const sys =
            'Kamu adalah kurator musik & analis lirik berbahasa Indonesia yang hangat, puitis tapi membumi, dan jujur. Jangan mengarang fakta sejarah yang tidak yakin; fokus membedah makna lirik yang benar-benar ada. Kembalikan JSON valid.';
          const prompt = `Lagu: "${title}" oleh ${artist}
Deskripsi Genius: ${genius?.descriptionPlain || '(tidak tersedia)'}
Ringkasan Wikipedia: ${wiki || '(tidak tersedia)'}
Potongan Lirik Asli:
${lyricsSample || '(lirik tidak dikirim)'}

Tugasmu:
1. Tulis "storySummary" (2-3 kalimat natural dalam Bahasa Indonesia tentang kisah/nuansa utama lagu ini).
2. Jika potongan lirik tersedia, pilih 6-10 baris/penggalan lirik paling bermakna (PERSIS seperti teks di Potongan Lirik Asli agar bisa dicocokkan otomatis dengan baris lirik!) lalu jelaskan maknanya secara ringkas (1-2 kalimat) dalam Bahasa Indonesia.

Kembalikan JSON persis:
{
  "storySummary": "...",
  "items": [
    { "fragment": "baris lirik persis", "explanationId": "penjelasan makna..." }
  ]
}`;
          const res = await callGeminiText(geminiApiKey, sys, prompt, true, false, supabase);
          if (res.text) {
            try {
              const parsed = JSON.parse(stripJsonFences(res.text));
              if (typeof parsed?.storySummary === 'string' && parsed.storySummary.trim().length > 10) {
                storySummary = parsed.storySummary.trim();
              }
              if (Array.isArray(parsed?.items)) {
                const aiAnns = parsed.items
                  .filter((it: { fragment?: string; explanationId?: string }) =>
                    typeof it?.fragment === 'string' && it.fragment.trim().length > 3 &&
                    typeof it?.explanationId === 'string' && it.explanationId.trim().length > 8,
                  )
                  .slice(0, 12)
                  .map((it: { fragment: string; explanationId: string }, idx: number) => ({
                    id: `m-${idx}`,
                    fragment: it.fragment.trim(),
                    explanationId: it.explanationId.trim(),
                    geniusOriginal: null,
                    verified: false,
                    source: 'Mimo' as const,
                  }));
                if (aiAnns.length > 0) annotations = aiAnns;
              }
            } catch {
              // Keep safe raw Genius/Wiki summary
            }
          }
        }
      }

      const hasGeniusData = Boolean(genius && (genius.referents.length > 0 || genius.descriptionPlain.length > 0));
      if (!hasGeniusData && !wiki) sourceBadge = 'Mimo';

      const cacheRow = {
        song_key: songKey,
        title,
        artist,
        genius_song_id: genius?.songId ?? null,
        genius_url: genius?.url ?? null,
        story_summary: storySummary || null,
        release_date: genius?.releaseDate ?? null,
        writers: genius?.writers ?? null,
        producers: genius?.producers ?? null,
        album_name: genius?.albumName ?? null,
        source_badge: sourceBadge,
        has_genius_data: hasGeniusData,
        annotations_json: annotations,
        updated_at: new Date().toISOString(),
      };

      if (storySummary || annotations.length > 0) {
        await supabase.from('song_insights_cache').upsert(cacheRow, { onConflict: 'song_key' });
      }

      return json({
        ok: true,
        cached: false,
        geniusConfigured,
        songKey,
        geniusSongId: cacheRow.genius_song_id,
        geniusUrl: cacheRow.genius_url,
        storySummary: cacheRow.story_summary,
        releaseDate: cacheRow.release_date,
        writers: cacheRow.writers,
        producers: cacheRow.producers,
        albumName: cacheRow.album_name,
        sourceBadge: cacheRow.source_badge,
        hasGeniusData: cacheRow.has_genius_data,
        annotations,
      });
    }

    // =========================================================================
    // ACTION 2: ASK MIMO WITH FULL GENIUS + LYRICS CONTEXT (Interactive Q&A!)
    // =========================================================================
    if (action === 'ask_mimo') {
      if (!geminiApiKey) {
        return json({ error: 'GEMINI_API_KEY belum tersedia' }, 503);
      }
      const title = String(body?.title ?? '').trim();
      const artist = String(body?.artist ?? '').trim();
      const senderProfile = String(body?.senderProfile ?? 'Savero');
      const question = String(body?.question ?? '').trim();
      const selectedLyric = String(body?.selectedLyric ?? '').trim();
      const storySummary = String(body?.storySummary ?? '').trim();
      const geniusUrl = String(body?.geniusUrl ?? '').trim();
      const lyricsExcerpt = String(body?.lyricsExcerpt ?? '').trim().slice(0, 2200);
      const annotations: LyricAnnotationItem[] = Array.isArray(body?.annotations) ? body.annotations.slice(0, 14) : [];
      const history: Array<{ role: string; text: string }> = Array.isArray(body?.history)
        ? body.history.slice(-6)
        : [];

      if (!question) {
        return json({ error: 'Pertanyaan kosong' }, 400);
      }

      const geniusBlock = annotations
        .map((a, i) => `${i + 1}. [${a.source}${a.verified ? ' · Verified Artist' : ''}] "${a.fragment}"\n   Makna: ${a.explanationId}${a.geniusOriginal ? `\n   Catatan Genius Asli: ${a.geniusOriginal.slice(0, 320)}` : ''}`)
        .join('\n');

      const historyText = history
        .map((h) => `${h.role === 'user' ? senderProfile : 'Mimo'}: ${h.text}`)
        .join('\n');

      const sys = `Kamu adalah Mimo, teman AI pribadi milik pasangan Savero & Soffie yang hangat, cerdas, dan jago musik.
Kamu sedang ngobrol singkat dengan ${senderProfile} tentang lagu yang sedang diputar.
Kamu punya akses ke catatan Genius di bawah ini DAN pencarian web Google (gunakan web search bila data Genius kosong/kurang lengkap, misalnya untuk lagu Indonesia atau rilis baru).

Aturan gaya & format jawaban (WAJIB DIPATUHI):
- SINGKAT, JELAS, dan GAMPANG DIMENGERTI: maksimal 1 paragraf pembuka singkat (2-3 kalimat) lalu maksimal 3 poin kunci bila perlu. Jangan bertele-tele!
- Gunakan Bahasa Indonesia yang natural dan santai, tanpa emoji berlebihan.
- Untuk poin, awali dengan "• " (bullet bulat) diikuti judul poin + tanda " — " + penjelasan singkat 1 kalimat (contoh: "• Simbol Payphone — telepon umum jadi metafora usaha sia-sia menghubungi masa lalu.").
- JANGAN pernah memakai simbol markdown mentah seperti *, **, _, #, atau \`\`\`. Tulis teks bersih yang langsung enak dibaca!
- Jangan mengarang fakta; sebutkan singkat bila info berasal dari catatan Genius atau info web.`;

      const userPrompt = `Lagu yang sedang diputar: "${title}" — ${artist}
${geniusUrl ? `Sumber Genius: ${geniusUrl}` : ''}
${storySummary ? `Ringkasan Lagu: ${storySummary}` : ''}
${selectedLyric ? `Baris lirik yang diketuk ${senderProfile}: "${selectedLyric}"` : ''}

Anotasi Genius & Breakdown Lirik yang tersedia:
${geniusBlock || '(Belum ada anotasi Genius — silakan gunakan pencarian web jika perlu untuk fakta lagu ini)'}

${lyricsExcerpt ? `Konteks Lirik:\n${lyricsExcerpt}` : ''}
${historyText ? `\nPercakapan Sebelumnya:\n${historyText}` : ''}

Pertanyaan ${senderProfile}: ${question}`;

      const res = await callGeminiText(geminiApiKey, sys, userPrompt, false, true, supabase);
      if (!res.text) {
        return json({ error: `Mimo sedang sibuk (${res.lastError || 'retry sebentar lagi'})` }, 502);
      }
      return json({
        ok: true,
        reply: res.text,
        model: res.modelUsed,
        usedGeniusContext: annotations.some((a) => a.source === 'Genius') || storySummary.length > 0,
        usedWebSearch: Boolean(res.usedWebSearch),
      });
    }

    // =========================================================================
    // ACTION 3: SPOTIFY-STYLE AI SMART SHUFFLE & AUTOPLAY RECOMMENDATIONS (BaRT!)
    // =========================================================================
    if (action === 'recommend_next') {
      if (!geminiApiKey) {
        return json({ ok: true, recommendations: [] });
      }
      const currentTitle = String(body?.currentTitle ?? '').trim();
      const currentArtist = String(body?.currentArtist ?? '').trim();
      const currentBpm = typeof body?.currentBpm === 'number' ? Math.round(body.currentBpm) : null;
      const currentEnergy = typeof body?.currentEnergy === 'number' ? Number(body.currentEnergy).toFixed(2) : null;
      const topArtists: string[] = Array.isArray(body?.topArtists) ? body.topArtists.map(String).slice(0, 12) : [];
      const likedSongs: string[] = Array.isArray(body?.likedSongs) ? body.likedSongs.map(String).slice(0, 15) : [];
      const skippedArtists: string[] = Array.isArray(body?.skippedArtists) ? body.skippedArtists.map(String).slice(0, 10) : [];
      const excludeTitles: string[] = Array.isArray(body?.excludeTitles) ? body.excludeTitles.map(String).slice(0, 40) : [];
      const timeOfDay = String(body?.timeOfDay ?? 'malam');

      const sys =
        'Kamu adalah mesin rekomendasi musik ala Spotify Smart Shuffle (BaRT + Acoustic Vibe Sequencing). Pilih lagu NYATA yang benar-benar ada di YouTube Music, cocok dengan genre, nuansa, bahasa, tempo/BPM, dan selera pendengar, SERTA hindari artis yang baru saja di-skip. Kembalikan JSON valid saja.';

      const userPrompt = `Lagu sedang diputar: "${currentTitle}" oleh ${currentArtist}${currentBpm ? ` (~${currentBpm} BPM)` : ''}${currentEnergy ? ` (energi ${currentEnergy})` : ''}
Waktu saat ini: ${timeOfDay}
Artis yang paling disukai & sering didengar sampai selesai: ${topArtists.join(', ') || '(belum banyak data)'}
Lagu favorit / selesai didengar: ${likedSongs.join(' | ') || '(kosong)'}
Artis yang baru di-skip cepat (HINDARI ini): ${skippedArtists.join(', ') || '(tidak ada)'}
Jangan ulangi lagu-lagu ini: ${excludeTitles.join(' | ') || '(kosong)'}

Tugasmu:
Pilih 8 lagu NYATA yang sangat menyatu secara genre, nada, nuansa, tempo, dan selera user (campuran ~60% artis serupa/familiar dan ~40% eksplorasi segar yang se-vibe, tanpa 2 lagu berturut-turut dari artis yang sama).

Kembalikan JSON persis:
{
  "recommendations": [
    { "title": "Judul Lagu Persis", "artist": "Nama Artis", "reason": "alasan singkat 4-7 kata" }
  ]
}`;

      const res = await callGeminiText(geminiApiKey, sys, userPrompt, true, false, supabase);
      if (!res.text) {
        return json({ ok: true, recommendations: [] });
      }
      try {
        const parsed = JSON.parse(stripJsonFences(res.text));
        const list = Array.isArray(parsed?.recommendations)
          ? parsed.recommendations
              .filter((r: { title?: string; artist?: string }) => typeof r?.title === 'string' && typeof r?.artist === 'string')
              .slice(0, 8)
          : [];
        return json({ ok: true, model: res.modelUsed, recommendations: list });
      } catch {
        return json({ ok: true, recommendations: [] });
      }
    }

    return json({ error: `Unknown action: ${action}` }, 400);
  } catch (err) {
    return json({ error: err instanceof Error ? err.message : String(err) }, 500);
  }
});
