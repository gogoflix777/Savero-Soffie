// Shared Gemini 3+/4+ Live Google Search Grounding Engine (STRICTLY ZERO gemini-1.x / 2.0 / 2.5!)
// Only accepts sanitized PUBLIC queries (cafes, Agoda promos, weather, events, public web info).

export interface GroundingSource {
  title: string;
  uri: string;
}

export interface GroundingUsage {
  inputTokens: number;
  outputTokens: number;
  cachedTokens: number;
}

export interface GeminiGroundingResult {
  ok: boolean;
  modelUsed: string | null;
  summary: string;
  sources: GroundingSource[];
  searchQueries: string[];
  usage: GroundingUsage;
  error?: string;
}

// Verified live Gemini 3.x Flash chain (NEVER include retired gemini-2.5 / 2.0 / 1.5!)
const PREFERRED_GROUNDING_MODELS = [
  'gemini-3.5-flash-lite',
  'gemini-3.5-flash',
  'gemini-3.8-flash',
  'gemini-3.6-flash',
  'gemini-3.1-flash-lite'
];

// Isolate-level warm cache so subsequent calls hit the proven live model on attempt #1
let cachedWorkingGroundingModel: string | null = null;
let cachedDiscoveredModels: string[] | null = null;
let discoveredAtMs = 0;

function isAllowedModernGeminiModel(id: string): boolean {
  const lower = id.toLowerCase();
  if (lower.startsWith('gemini-1.') || lower.startsWith('gemini-2.')) return false;
  if (!lower.startsWith('gemini-')) return false;
  if (
    lower.includes('tts') ||
    lower.includes('image') ||
    lower.includes('audio') ||
    lower.includes('embedding') ||
    lower.includes('aqa') ||
    lower.includes('nano-banana') ||
    lower.includes('robotics') ||
    lower.includes('veo') ||
    lower.includes('imagen')
  ) {
    return false;
  }
  return true;
}

async function discoverLiveGeminiModels(apiKey: string): Promise<string[]> {
  const now = Date.now();
  if (cachedDiscoveredModels && now - discoveredAtMs < 15 * 60 * 1000) {
    return cachedDiscoveredModels;
  }

  try {
    const res = await fetch('https://generativelanguage.googleapis.com/v1beta/models', {
      headers: { 'x-goog-api-key': apiKey },
      signal: AbortSignal.timeout(7000)
    });
    if (!res.ok) return [];
    const data = await res.json();
    const rawModels: Array<{ name?: string; supportedGenerationMethods?: string[] }> = Array.isArray(data?.models)
      ? data.models
      : [];

    const candidates = rawModels
      .filter(
        (m) =>
          Array.isArray(m.supportedGenerationMethods) &&
          m.supportedGenerationMethods.includes('generateContent')
      )
      .map((m) => String(m.name ?? '').replace(/^models\//, '').trim())
      .filter(isAllowedModernGeminiModel);

    // Rank fast flash-lite / flash models ahead of heavier pro/experimental variants
    candidates.sort((a, b) => {
      const score = (id: string): number => {
        let s = 0;
        if (id.includes('flash-lite')) s += 40;
        else if (id.includes('flash')) s += 30;
        else if (id.includes('helium') || id.includes('carbon')) s += 20;
        if (id.startsWith('gemini-3.8')) s += 18;
        else if (id.startsWith('gemini-3.6')) s += 16;
        else if (id.startsWith('gemini-3.5')) s += 15;
        else if (id.startsWith('gemini-4')) s += 14;
        else if (id.startsWith('gemini-3')) s += 12;
        if (id.includes('preview') || id.includes('exp')) s -= 5;
        return s;
      };
      return score(b) - score(a);
    });

    cachedDiscoveredModels = candidates;
    discoveredAtMs = now;
    return candidates;
  } catch {
    return [];
  }
}

export async function runGeminiGoogleSearchGrounding(params: {
  geminiApiKey: string | undefined;
  prompt: string;
  maxOutputTokens?: number;
  temperature?: number;
  timeoutMs?: number;
}): Promise<GeminiGroundingResult> {
  const {
    geminiApiKey,
    prompt,
    maxOutputTokens = 900,
    temperature = 0.25,
    timeoutMs = 15000
  } = params;

  const emptyUsage: GroundingUsage = { inputTokens: 0, outputTokens: 0, cachedTokens: 0 };

  if (!geminiApiKey) {
    return {
      ok: false,
      modelUsed: null,
      summary: '',
      sources: [],
      searchQueries: [],
      usage: emptyUsage,
      error: 'GEMINI_API_KEY tidak tersedia.'
    };
  }

  const orderedBase: string[] = [];
  if (cachedWorkingGroundingModel && isAllowedModernGeminiModel(cachedWorkingGroundingModel)) {
    orderedBase.push(cachedWorkingGroundingModel);
  }
  for (const m of PREFERRED_GROUNDING_MODELS) {
    if (!orderedBase.includes(m)) orderedBase.push(m);
  }

  const tried = new Set<string>();
  const totalUsage: GroundingUsage = { inputTokens: 0, outputTokens: 0, cachedTokens: 0 };
  let lastError = 'Google Search Grounding gagal.';

  const attempt = async (model: string, includeThinking: boolean): Promise<GeminiGroundingResult | null> => {
    try {
      const genConfig: Record<string, unknown> = {
        temperature,
        maxOutputTokens
      };
      if (includeThinking && model.startsWith('gemini-3')) {
        genConfig.thinkingConfig = { thinkingLevel: 'MINIMAL' };
      }

      const res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': geminiApiKey
          },
          signal: AbortSignal.timeout(timeoutMs),
          body: JSON.stringify({
            contents: [{ role: 'user', parts: [{ text: prompt }] }],
            tools: [{ google_search: {} }],
            generationConfig: genConfig
          })
        }
      );

      if (!res.ok) {
        const errTxt = (await res.text().catch(() => '')).slice(0, 180);
        if (res.status === 400 && includeThinking) {
          return await attempt(model, false);
        }
        lastError = `${model} HTTP ${res.status}: ${errTxt}`;
        return null;
      }

      const data = await res.json();
      const usage = data?.usageMetadata;
      if (usage) {
        totalUsage.inputTokens += Number(usage.promptTokenCount ?? 0);
        totalUsage.outputTokens += Number(usage.candidatesTokenCount ?? 0);
        totalUsage.cachedTokens += Number(usage.cachedContentTokenCount ?? 0);
      }

      const cand = Array.isArray(data?.candidates) ? data.candidates[0] : null;
      const parts = Array.isArray(cand?.content?.parts) ? cand.content.parts : [];
      const summary = parts
        .map((p: { text?: string }) => (typeof p?.text === 'string' ? p.text : ''))
        .join('\n')
        .trim();

      const gm = cand?.groundingMetadata ?? {};
      const rawChunks = Array.isArray(gm.groundingChunks) ? gm.groundingChunks : [];
      const seenUris = new Set<string>();
      const sources: GroundingSource[] = [];
      for (const ch of rawChunks) {
        const uri = typeof ch?.web?.uri === 'string' ? ch.web.uri.trim() : '';
        const title = typeof ch?.web?.title === 'string' ? ch.web.title.trim() : '';
        if (uri && !seenUris.has(uri)) {
          seenUris.add(uri);
          sources.push({ title: title || uri, uri });
          if (sources.length >= 6) break;
        }
      }
      const searchQueries = Array.isArray(gm.webSearchQueries)
        ? gm.webSearchQueries.filter((q: unknown): q is string => typeof q === 'string')
        : [];

      if (summary) {
        cachedWorkingGroundingModel = model;
        return {
          ok: true,
          modelUsed: model,
          summary,
          sources,
          searchQueries,
          usage: totalUsage
        };
      }
      lastError = `${model} mengembalikan respons kosong.`;
      return null;
    } catch (err) {
      lastError = `${model}: ${err instanceof Error ? err.message : 'timeout'}`;
      return null;
    }
  };

  // Phase 1: Try preferred verified Gemini 3.x models
  for (const model of orderedBase) {
    tried.add(model);
    const res = await attempt(model, true);
    if (res) return res;
  }

  // Phase 2: Live model discovery from /v1beta/models (strictly excluding retired Gemini 1.x/2.x!)
  const discovered = await discoverLiveGeminiModels(geminiApiKey);
  for (const model of discovered) {
    if (tried.has(model)) continue;
    tried.add(model);
    const res = await attempt(model, true);
    if (res) return res;
    if (tried.size >= orderedBase.length + 3) break;
  }

  return {
    ok: false,
    modelUsed: null,
    summary: '',
    sources: [],
    searchQueries: [],
    usage: totalUsage,
    error: lastError
  };
}
