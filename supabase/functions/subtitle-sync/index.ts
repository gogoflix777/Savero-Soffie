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
  originalLanguage?: string;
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
  // English / Indonesian
  'thank you',
  'thanks for watching',
  'please subscribe',
  'subtitles by',
  'amara.org',
  'terima kasih telah menonton',
  'jangan lupa subscribe',
  'mbc',
  'you',
  // Japanese (common Whisper silence/music hallucinations)
  'ご視聴ありがとうございました',
  'ご視聴ありがとうございます',
  'チャンネル登録よろしくお願いします',
  'チャンネル登録お願いします',
  '高評価よろしくお願いします',
  'お疲れ様でした',
  '字幕',
  'おやすみなさい',
  // Korean
  '시청해주셔서 감사합니다',
  '시청해 주셔서 감사합니다',
  '구독과 좋아요',
  '구독과 좋아요 부탁드립니다',
  '다음 영상에서 만나요',
  '영상 시청해주셔서 감사합니다',
  'mbc 뉴스',
  // Chinese (Simplified / Traditional)
  '谢谢观看',
  '感谢观看',
  '请订阅',
  '请不吝点赞订阅转发打赏支持明镜与点点栏目',
  '字幕由',
  '謝謝觀看',
  '感謝觀看',
  // Thai / Spanish / French
  'ขอบคุณที่รับชม',
  'gracias por ver',
  'suscríbete',
  'merci d avoir regardé',
  'sous titres'
];

// Scripts that do NOT separate words with spaces (CJK + Southeast Asian script families)
const NO_SPACE_SCRIPT_RE =
  /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]/u;
const NO_SPACE_CHAR_GLOBAL_RE =
  /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]/gu;

function hasNoSpaceScript(text: string): boolean {
  return NO_SPACE_SCRIPT_RE.test(text);
}

/**
 * Language-agnostic spoken information unit counter:
 * - Space-delimited languages (EN/ID/KO/ES/FR/AR/HI/RU/...): counts words.
 * - Unspaced scripts (JA/ZH/YUE/TH/LO/KM/MY): ~2.2 characters ≈ 1 spoken word
 *   (so e.g. 5 Japanese/Chinese chars = 3 units, 9 chars = 5 units).
 * - Mixed sentences (e.g. Japanese + English loanword): sums both fairly.
 */
function countSpeechUnits(text: string): number {
  const norm = text
    .toLowerCase()
    .replace(/[^\p{L}\p{M}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (!norm) return 0;

  const noSpaceChars = norm.match(NO_SPACE_CHAR_GLOBAL_RE)?.length ?? 0;
  const spacedOnly = norm
    .replace(NO_SPACE_CHAR_GLOBAL_RE, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  const spacedWords = spacedOnly ? spacedOnly.split(' ').filter((w) => w.length > 0).length : 0;
  const unspacedUnits = noSpaceChars > 0 ? Math.ceil(noSpaceChars / 2.2) : 0;
  return spacedWords + unspacedUnits;
}

function isRepetitiveLoopHallucination(compact: string): boolean {
  if (compact.length < 6) return false;
  // Detect single character or 2-3 char syllable repeated endlessly (e.g. "ああああああ", "ㅋㅋㅋㅋㅋㅋ")
  if (/^(.)\1{4,}$/u.test(compact)) return true;
  if (/^(.{1,3})\1{3,}$/u.test(compact)) return true;
  return false;
}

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
    .replace(/[^\p{L}\p{M}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (!norm) return true;
  const compact = norm.replace(/\s+/g, '');
  if (WHISPER_HALLUCINATIONS.includes(norm) || WHISPER_HALLUCINATIONS.includes(compact)) {
    return true;
  }
  if (isRepetitiveLoopHallucination(compact)) {
    return true;
  }
  // Unspaced scripts (JA/ZH/TH): >= 3 meaningful characters is already a real spoken clause
  if (hasNoSpaceScript(norm)) {
    return compact.length < 3;
  }
  if (norm.length < 4) return true;
  return countSpeechUnits(norm) < 2;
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
  const originalLanguageHint = String(body.originalLanguage ?? '').trim().slice(0, 24);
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
      .replace(/[^\p{L}\p{M}\p{N}]/gu, '')
      .trim();

  // Sanitize Whisper's leading-silence stretch: when a single word spans > 0.60s
  // (e.g. "I" stretched 0.00s -> 1.08s or "You" stretched 0.00s -> 5.75s across silence),
  // anchor its true onset right before `word.end`!
  // For unspaced scripts (CJK/Thai), each character carries a full syllable, so scale char duration accordingly.
  const cleanWords = rawWords
    .map((w) => {
      const start = Number(w.start ?? 0);
      const end = Number(w.end ?? start);
      const word = String(w.word ?? '').trim();
      const tok = normToken(word);
      const dur = end - start;
      const isUnspacedTok = hasNoSpaceScript(tok);
      const charCount = [...tok].length;
      const silenceThresh = isUnspacedTok
        ? Math.max(0.55, charCount * 0.28)
        : charCount <= 4
        ? 0.42
        : 0.6;
      const estSpokenDur = isUnspacedTok
        ? Math.min(0.95, Math.max(0.22, charCount * 0.17))
        : Math.min(0.42, Math.max(0.14, charCount * 0.065));
      const trueStart = dur > silenceThresh ? Math.max(start, end - estSpokenDur) : start;
      return { word, tok, rawStart: start, start: trueStart, end };
    })
    .filter((w) => w.tok.length > 0 && Number.isFinite(w.start) && Number.isFinite(w.end));

  // Align every Whisper segment's text sequentially onto `cleanWords` by cursor!
  // CRITICAL: Groq's whisper-large-v3-turbo sometimes quantizes `segments[].start/end` to fixed
  // 2.00s chunks (0, 2, 4, 6...), whereas `words[]` holds exact ~20ms speech timestamps.
  // Supports BOTH space-delimited languages (EN/ID/KO/ES/...) and unspaced scripts (JA/ZH/TH/...).
  let wordCursor = 0;
  const alignSegmentToWords = (
    segText: string,
    fallbackStart: number,
    fallbackEnd: number
  ): { relStart: number; relEnd: number; wordAnchored: boolean } => {
    if (cleanWords.length === 0) {
      return { relStart: fallbackStart, relEnd: fallbackEnd, wordAnchored: false };
    }

    // Unspaced script alignment (Japanese / Mandarin / Cantonese / Thai / Khmer / Lao / Myanmar):
    // Stitch upcoming word tokens into a continuous character stream and locate the segment prefix.
    if (hasNoSpaceScript(segText)) {
      const segNorm = normToken(segText);
      const segChars = [...segNorm];
      if (segChars.length === 0) {
        return { relStart: fallbackStart, relEnd: fallbackEnd, wordAnchored: false };
      }
      const maxLook = Math.min(cleanWords.length, wordCursor + 36);
      const charOwners: number[] = [];
      let stream = '';
      for (let i = wordCursor; i < maxLook; i++) {
        const chars = [...cleanWords[i].tok];
        stream += cleanWords[i].tok;
        for (let k = 0; k < chars.length; k++) {
          charOwners.push(i);
        }
      }
      const probeLen = Math.min(segChars.length, 4);
      const probe = segChars.slice(0, probeLen).join('');
      let pos = stream.indexOf(probe);
      if (pos < 0 && segChars.length >= 2) {
        pos = stream.indexOf(segChars.slice(0, 2).join(''));
      }
      if (pos < 0 && segChars.length >= 3) {
        pos = stream.indexOf(segChars.slice(1, 3).join(''));
      }
      if (pos >= 0 && pos < charOwners.length) {
        const startIdx = charOwners[pos];
        const endCharPos = Math.min(charOwners.length - 1, pos + segChars.length - 1);
        const endIdx = charOwners[endCharPos];
        wordCursor = Math.min(cleanWords.length, endIdx + 1);
        return {
          relStart: cleanWords[startIdx].start,
          relEnd: cleanWords[endIdx].end,
          wordAnchored: true
        };
      }
      // Time-overlap fallback: pick first & last cleanWord inside [fallbackStart - 0.35, fallbackEnd + 0.35]
      const timeMatched = cleanWords.filter(
        (w) => w.end >= fallbackStart - 0.25 && w.start <= fallbackEnd + 0.25
      );
      if (timeMatched.length > 0) {
        return {
          relStart: timeMatched[0].start,
          relEnd: timeMatched[timeMatched.length - 1].end,
          wordAnchored: true
        };
      }
      return { relStart: fallbackStart, relEnd: fallbackEnd, wordAnchored: false };
    }

    const tokens = segText
      .split(/\s+/)
      .map(normToken)
      .filter((t) => t.length > 0);
    if (tokens.length === 0) {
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
      language: whisperJson.language ?? 'unknown',
      clipDurationSec
    });
  }

  // 2. Semantic cross-lingual matching (ANY spoken language: EN/JA/KO/ZH/ID/TH/ES/FR/HI/AR/RU <-> ANY subtitle language)
  const spokenLines = spokenSegments
    .map((s) => `[S${s.segIndex}] @${s.videoStart.toFixed(2)}s: "${s.text}"`)
    .join('\n');
  const cueLines = cues
    .map((c) => `[C${c.i}] @${c.s.toFixed(2)}s: "${c.t}"`)
    .join('\n');

  const systemPrompt =
    'You are a precision multilingual movie and anime subtitle synchronization engine. ' +
    'You receive spoken dialogue segments transcribed in ANY language (e.g. English, Japanese, Korean, Mandarin, Cantonese, Indonesian, Thai, Spanish, French, Hindi, Arabic, Russian, etc.) with exact video timestamps, and candidate subtitle cues (which may be translated into Indonesian, English, or any other language and shifted earlier or later by up to 65 seconds). ' +
    'Match each spoken segment S to the EXACT subtitle cue C that conveys the same dialogue line — account for natural cross-lingual translation, anime/drama phrasing, honorifics, and transliterated character names (e.g. ルフィ / 루피 / Luffy). Ignore sound effects like [music] or [engine]. ' +
    'If a spoken segment does not clearly match any cue in the list, do NOT guess—omit it. ' +
    'Respond strictly in JSON: {"matched": boolean, "matches": [{"segIndex": number, "cueIndex": number, "confidence": number}], "reason": string}. ' +
    'Confidence must be between 0.0 and 1.0 (use >=0.85 only for unmistakable semantic matches).';

  const origLangCtx = originalLanguageHint ? `, title original language: ${originalLanguageHint}` : '';
  const userPrompt =
    `Spoken audio segments (detected audio language: ${whisperJson.language ?? 'unknown'}${origLangCtx}):\n${spokenLines}\n\n` +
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
    const units = countSpeechUnits(seg.text);
    verified.push({ delta, confidence: conf, spoken: seg.text, cue: cue.t, words: units });
  }

  if (verified.length === 0) {
    return json({
      ok: true,
      status: 'no_match',
      transcript: spokenSegments.map((s) => s.text).join(' '),
      language: whisperJson.language ?? 'unknown',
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
      // Fall back to highest-confidence distinctive multi-unit line (works for EN/ID/KO/JA/ZH/TH alike)
      const best = [...verified].sort((a, b) => b.confidence - a.confidence)[0];
      if (best && ((best.confidence >= 0.90 && best.words >= 4) || (best.confidence >= 0.92 && best.words >= 3))) {
        accepted = [best];
      }
    }
  } else {
    const only = verified[0];
    if ((only.confidence >= 0.88 && only.words >= 4) || (only.confidence >= 0.92 && only.words >= 3)) {
      accepted = [only];
    }
  }

  if (accepted.length === 0) {
    return json({
      ok: true,
      status: 'low_confidence',
      transcript: spokenSegments.map((s) => s.text).join(' '),
      language: whisperJson.language ?? 'unknown',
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
