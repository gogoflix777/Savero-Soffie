import { requireCoupleOrCronAuth } from '../_shared/auth.ts';
import { corsHeaders, json } from '../_shared/cors.ts';
import { GROQ_FAST_JSON_MODELS, openGroqCompletion, parseGroqJsonResponse } from '../_shared/groq.ts';

interface CandidateCue {
  i: number;
  s: number;
  e: number;
  t: string;
}

interface SubtitleSyncRequest {
  audioBase64?: string;
  audioMime?: string;
  clipStartSec?: number;
  clipDurationSec?: number;
  cues?: CandidateCue[];
}

interface WhisperSegment {
  start: number;
  end: number;
  text: string;
  no_speech_prob?: number;
}

interface WhisperWord {
  start: number;
  end: number;
  word: string;
}

interface WhisperVerboseResponse {
  text?: string;
  language?: string;
  segments?: WhisperSegment[];
  words?: WhisperWord[];
}

interface MatchPair {
  segIndex: number;
  cueIndex: number;
  confidence: number;
}

interface AlignmentLlmResponse {
  matched?: boolean;
  matches?: MatchPair[];
  reason?: string;
}

const WHISPER_HALLUCINATIONS = [
  'thank you',
  'thanks for watching',
  'please subscribe',
  'subtitles by',
  'amara.org',
  'terima kasih telah menonton',
  'jangan lupa subscribe',
  'mbc',
  'you'
];

function decodeBase64Bytes(b64: string): Uint8Array {
  const clean = b64.replace(/^data:[^;]+;base64,/, '').replace(/\s+/g, '');
  const bin = atob(clean);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    out[i] = bin.charCodeAt(i);
  }
  return out;
}

function isLikelyHallucination(text: string): boolean {
  const norm = text
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (!norm || norm.length < 4) return true;
  if (WHISPER_HALLUCINATIONS.includes(norm)) return true;
  const words = norm.split(' ').filter((w) => w.length > 0);
  return words.length < 2;
}

function median(values: number[]): number {
  const sorted = [...values].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid];
}

function pickExtension(mime: string): string {
  const lower = mime.toLowerCase();
  if (lower.includes('ogg')) return 'ogg';
  if (lower.includes('mp4') || lower.includes('m4a')) return 'm4a';
  if (lower.includes('wav')) return 'wav';
  if (lower.includes('mp3') || lower.includes('mpeg')) return 'mp3';
  return 'webm';
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return json({ ok: false, error: 'Method tidak didukung.' }, 405);
  }

  const auth = await requireCoupleOrCronAuth(request, { allowCron: false });
  if (!auth.ok) return auth.response;

  const groqApiKey = Deno.env.get('GROQ_API_KEY')?.trim();
  if (!groqApiKey) {
    return json({ ok: false, error: 'Secret GROQ_API_KEY belum tersedia di Supabase.' }, 503);
  }

  let body: SubtitleSyncRequest;
  try {
    body = (await request.json()) as SubtitleSyncRequest;
  } catch {
    return json({ ok: false, error: 'Payload JSON tidak valid.' }, 400);
  }

  const audioBase64 = String(body.audioBase64 ?? '').trim();
  const audioMime = String(body.audioMime ?? 'audio/webm').split(';')[0].trim() || 'audio/webm';
  const clipStartSec = Number(body.clipStartSec ?? 0);
  const clipDurationSec = Number(body.clipDurationSec ?? 11);
  const rawCues = Array.isArray(body.cues) ? body.cues : [];

  if (!audioBase64 || audioBase64.length < 200 || audioBase64.length > 3_200_000) {
    return json({ ok: false, error: 'Klip audio kosong atau terlalu besar.' }, 400);
  }
  if (!Number.isFinite(clipStartSec) || clipStartSec < 0) {
    return json({ ok: false, error: 'Timestamp klip tidak valid.' }, 400);
  }
  if (rawCues.length === 0) {
    return json({ ok: false, error: 'Daftar kandidat subtitle kosong.' }, 400);
  }

  const cues = rawCues
    .filter(
      (c) =>
        c &&
        Number.isFinite(Number(c.s)) &&
        Number.isFinite(Number(c.e)) &&
        typeof c.t === 'string' &&
        c.t.trim().length > 0
    )
    .slice(0, 120)
    .map((c, idx) => ({
      i: Number.isFinite(Number(c.i)) ? Number(c.i) : idx,
      s: Number(c.s),
      e: Number(c.e),
      t: c.t.replace(/\s+/g, ' ').trim().slice(0, 140)
    }));

  // 1. Transcribe live movie audio via Groq whisper-large-v3-turbo (~0.4s)
  let audioBytes: Uint8Array;
  try {
    audioBytes = decodeBase64Bytes(audioBase64);
  } catch {
    return json({ ok: false, error: 'Encoding base64 audio tidak valid.' }, 400);
  }

  const form = new FormData();
  const ext = pickExtension(audioMime);
  form.append('file', new Blob([audioBytes], { type: audioMime }), `clip.${ext}`);
  form.append('model', 'whisper-large-v3-turbo');
  form.append('response_format', 'verbose_json');
  form.append('timestamp_granularities[]', 'segment');
  form.append('timestamp_granularities[]', 'word');
  form.append('temperature', '0');

  let whisperRes: Response;
  try {
    whisperRes = await fetch('https://api.groq.com/openai/v1/audio/transcriptions', {
      method: 'POST',
      headers: { Authorization: `Bearer ${groqApiKey}` },
      body: form,
      signal: AbortSignal.timeout(15000)
    });
  } catch {
    return json({ ok: false, error: 'Groq Whisper tidak dapat dihubungi.' }, 502);
  }

  if (!whisperRes.ok) {
    const errTxt = await whisperRes.text().catch(() => '');
    return json(
      { ok: false, error: `Groq Whisper gagal (HTTP ${whisperRes.status}): ${errTxt.slice(0, 420)}` },
      502
    );
  }

  const whisperJson = (await whisperRes.json()) as WhisperVerboseResponse;
  const rawSegments = Array.isArray(whisperJson.segments) ? whisperJson.segments : [];
  const rawWords = Array.isArray(whisperJson.words) ? whisperJson.words : [];

  const normToken = (s: string): string =>
    s
      .toLowerCase()
      .replace(/[^\p{L}\p{N}]/gu, '')
      .trim();

  // Sanitize Whisper's leading-silence stretch: when a single word spans > 0.60s
  // (e.g. "I" stretched 0.00s -> 1.08s or "You" stretched 0.00s -> 5.75s across silence),
  // anchor its true onset right before `word.end`!
  const cleanWords = rawWords
    .map((w) => {
      const start = Number(w.start ?? 0);
      const end = Number(w.end ?? start);
      const word = String(w.word ?? '').trim();
      const tok = normToken(word);
      const dur = end - start;
      const silenceThresh = tok.length <= 4 ? 0.42 : 0.6;
      const trueStart =
        dur > silenceThresh
          ? Math.max(start, end - Math.min(0.42, Math.max(0.14, tok.length * 0.065)))
          : start;
      return { word, tok, rawStart: start, start: trueStart, end };
    })
    .filter((w) => w.tok.length > 0 && Number.isFinite(w.start) && Number.isFinite(w.end));

  // Align every Whisper segment's text sequentially onto `cleanWords` by word-token cursor!
  // CRITICAL: Groq's whisper-large-v3-turbo sometimes quantizes `segments[].start/end` to fixed
  // 2.00s chunks (0, 2, 4, 6...), whereas `words[]` holds exact ~20ms speech timestamps.
  let wordCursor = 0;
  const alignSegmentToWords = (
    segText: string,
    fallbackStart: number,
    fallbackEnd: number
  ): { relStart: number; relEnd: number; wordAnchored: boolean } => {
    const tokens = segText
      .split(/\s+/)
      .map(normToken)
      .filter((t) => t.length > 0);
    if (tokens.length === 0 || cleanWords.length === 0) {
      return { relStart: fallbackStart, relEnd: fallbackEnd, wordAnchored: false };
    }
    const maxLook = Math.min(cleanWords.length, wordCursor + 12);
    let foundIdx = -1;
    for (let i = wordCursor; i < maxLook; i++) {
      if (cleanWords[i].tok === tokens[0]) {
        if (tokens.length === 1 || i + 1 >= cleanWords.length || cleanWords[i + 1].tok === tokens[1]) {
          foundIdx = i;
          break;
        }
        if (foundIdx < 0) foundIdx = i;
      }
    }
    if (foundIdx < 0) {
      // Secondary search: match token[1] if token[0] was split/hyphenated differently
      if (tokens.length >= 2) {
        for (let i = wordCursor; i < maxLook; i++) {
          if (cleanWords[i].tok === tokens[1] && i > 0) {
            foundIdx = i - 1;
            break;
          }
        }
      }
    }
    if (foundIdx >= 0) {
      const endIdx = Math.min(cleanWords.length - 1, foundIdx + tokens.length - 1);
      const relStart = cleanWords[foundIdx].start;
      const relEnd = cleanWords[endIdx].end;
      wordCursor = Math.min(cleanWords.length, foundIdx + tokens.length);
      return { relStart, relEnd, wordAnchored: true };
    }
    return { relStart: fallbackStart, relEnd: fallbackEnd, wordAnchored: false };
  };

  const spokenSegments = rawSegments
    .filter((seg) => {
      const nsp = typeof seg.no_speech_prob === 'number' ? seg.no_speech_prob : 0;
      const txt = String(seg.text ?? '').trim();
      const dur = Number(seg.end ?? 0) - Number(seg.start ?? 0);
      return nsp < 0.72 && dur >= 0.25 && !isLikelyHallucination(txt);
    })
    .map((seg, idx) => {
      const segStart = Number(seg.start ?? 0);
      const segEnd = Number(seg.end ?? 0);
      const text = String(seg.text ?? '').replace(/\s+/g, ' ').trim();
      const aligned = alignSegmentToWords(text, segStart, segEnd);
      return {
        segIndex: idx,
        relStart: Number(aligned.relStart.toFixed(3)),
        relEnd: Number(aligned.relEnd.toFixed(3)),
        wordAnchored: aligned.wordAnchored,
        videoStart: Number((clipStartSec + aligned.relStart).toFixed(2)),
        videoEnd: Number((clipStartSec + aligned.relEnd).toFixed(2)),
        text
      };
    });

  if (spokenSegments.length === 0) {
    return json({
      ok: true,
      status: 'no_speech',
      transcript: String(whisperJson.text ?? '').trim(),
      clipDurationSec
    });
  }

  // 2. Semantic cross-lingual matching (English/Japanese/Korean audio <-> Indonesian/English SRT cues)
  const spokenLines = spokenSegments
    .map((s) => `[S${s.segIndex}] @${s.videoStart.toFixed(2)}s: "${s.text}"`)
    .join('\n');
  const cueLines = cues
    .map((c) => `[C${c.i}] @${c.s.toFixed(2)}s: "${c.t}"`)
    .join('\n');

  const systemPrompt =
    'You are a precision movie subtitle synchronization engine. ' +
    'You receive spoken dialogue segments transcribed from a movie clip (with exact video timestamps) and candidate subtitle cues (which may be translated into Indonesian or another language and shifted earlier or later by up to 65 seconds). ' +
    'Match each spoken segment S to the EXACT subtitle cue C that conveys the same dialogue line (same meaning, names, numbers, or phrasing). Ignore sound effects like [music] or [engine]. ' +
    'If a spoken segment does not clearly match any cue in the list, do NOT guess—omit it. ' +
    'Respond strictly in JSON: {"matched": boolean, "matches": [{"segIndex": number, "cueIndex": number, "confidence": number}], "reason": string}. ' +
    'Confidence must be between 0.0 and 1.0 (use >=0.85 only for unmistakable semantic matches).';

  const userPrompt =
    `Spoken audio segments (detected language: ${whisperJson.language ?? 'unknown'}):\n${spokenLines}\n\n` +
    `Candidate subtitle cues:\n${cueLines}\n\n` +
    'Return exact JSON matches.';

  let llmMatch: AlignmentLlmResponse | null = null;
  try {
    const { response } = await openGroqCompletion({
      apiKey: groqApiKey,
      models: GROQ_FAST_JSON_MODELS,
      cacheBucket: 'subtitle-sync-align',
      messages: [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userPrompt }
      ],
      temperature: 0,
      maxTokens: 450,
      jsonMode: true,
      timeoutMs: 12000,
      reasoningEffort: 'low'
    });
    const parsed = await parseGroqJsonResponse(response);
    if (parsed.text) {
      llmMatch = JSON.parse(parsed.text) as AlignmentLlmResponse;
    }
  } catch {
    return json({ ok: false, error: 'Gagal mencocokkan dialog dengan subtitle.' }, 502);
  }

  const cueMap = new Map<number, CandidateCue>(cues.map((c) => [c.i, c]));
  const segMap = new Map(spokenSegments.map((s) => [s.segIndex, s]));

  interface VerifiedDelta {
    delta: number;
    confidence: number;
    spoken: string;
    cue: string;
    words: number;
  }

  const verified: VerifiedDelta[] = [];
  for (const m of llmMatch?.matches ?? []) {
    const seg = segMap.get(Number(m.segIndex));
    const cue = cueMap.get(Number(m.cueIndex));
    const conf = Number(m.confidence ?? 0);
    if (!seg || !cue || !Number.isFinite(conf) || conf < 0.78) continue;
    const delta = cue.s - seg.videoStart;
    if (!Number.isFinite(delta) || Math.abs(delta) > 70.0) continue;
    const words = seg.text.split(/\s+/).filter(Boolean).length;
    verified.push({ delta, confidence: conf, spoken: seg.text, cue: cue.t, words });
  }

  if (verified.length === 0) {
    return json({
      ok: true,
      status: 'no_match',
      transcript: spokenSegments.map((s) => s.text).join(' '),
      reason: llmMatch?.reason ?? 'Dialog belum cocok dengan kandidat cue'
    });
  }

  // Deterministic consensus filter: reject outliers so a single accidental match never locks a wrong offset!
  let accepted: VerifiedDelta[] = [];
  if (verified.length >= 2) {
    const med = median(verified.map((v) => v.delta));
    const cluster = verified.filter((v) => Math.abs(v.delta - med) <= 1.6);
    if (cluster.length >= 2) {
      accepted = cluster;
    } else {
      // Fall back to highest-confidence distinctive multi-word line (>=4 words, >=0.90)
      const best = [...verified].sort((a, b) => b.confidence - a.confidence)[0];
      if (best && best.confidence >= 0.90 && best.words >= 4) {
        accepted = [best];
      }
    }
  } else {
    const only = verified[0];
    if (only.confidence >= 0.88 && only.words >= 4) {
      accepted = [only];
    }
  }

  if (accepted.length === 0) {
    return json({
      ok: true,
      status: 'low_confidence',
      transcript: spokenSegments.map((s) => s.text).join(' '),
      reason: 'Butuh dialog lebih jelas untuk kunci 100%'
    });
  }

  const finalOffset = Math.round(median(accepted.map((a) => a.delta)) * 20) / 20;
  const avgConf = accepted.reduce((acc, a) => acc + a.confidence, 0) / accepted.length;
  const bestSample = accepted[0];

  return json({
    ok: true,
    status: 'locked',
    offsetSec: finalOffset,
    confidence: Number(avgConf.toFixed(2)),
    matchedCount: accepted.length,
    sampleSpoken: bestSample.spoken,
    sampleCue: bestSample.cue,
    language: whisperJson.language ?? 'unknown'
  });
});
