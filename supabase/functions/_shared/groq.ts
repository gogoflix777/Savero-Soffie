// Shared OpenAI-compatible GroqCloud client for Zona 2 (Private, Contractual No-Training, ~500-1000 tok/s)

export const GROQ_CHAT_MODELS = [
  'openai/gpt-oss-120b',
  'qwen/qwen3.8-27b',
  'openai/gpt-oss-20b',
  'llama-3.3-70b-versatile'
];

export const GROQ_VOICE_MODELS = [
  'openai/gpt-oss-20b',
  'qwen/qwen3.8-27b',
  'llama-3.1-8b-instant'
];

export const GROQ_VISION_MODELS = [
  'qwen/qwen3.8-27b',
  'meta-llama/llama-4-scout-17b-16e-instruct'
];

export const GROQ_FAST_JSON_MODELS = [
  'openai/gpt-oss-20b',
  'llama-3.3-70b-versatile',
  'qwen/qwen3.8-27b'
];

export type GroqContentPart =
  | { type: 'text'; text: string }
  | { type: 'image_url'; image_url: { url: string } };

export interface GroqMessage {
  role: 'system' | 'user' | 'assistant' | 'tool';
  content: string | GroqContentPart[] | null;
  tool_calls?: Array<{
    id: string;
    type: 'function';
    function: { name: string; arguments: string };
  }>;
  tool_call_id?: string;
  name?: string;
}

export interface GroqToolCall {
  id: string;
  name: string;
  rawArguments: string;
  args: Record<string, unknown>;
}

export interface GroqUsage {
  promptTokens: number;
  completionTokens: number;
  cachedTokens: number;
}

export interface GroqTurnResult {
  text: string;
  toolCalls: GroqToolCall[];
  usage?: GroqUsage;
}

// Isolate-level model preference cache across warm Supabase Edge invocations
const cachedModelByBucket = new Map<string, string>();

function normalizeJsonSchema(node: unknown): unknown {
  if (Array.isArray(node)) {
    return node.map(normalizeJsonSchema);
  }
  if (!node || typeof node !== 'object') {
    return node;
  }
  const src = node as Record<string, unknown>;
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(src)) {
    if (k === 'type' && typeof v === 'string') {
      out[k] = v.toLowerCase();
    } else {
      out[k] = normalizeJsonSchema(v);
    }
  }
  return out;
}

export function geminiToolsToOpenAI(
  geminiTools: ReadonlyArray<{ functionDeclarations: ReadonlyArray<Record<string, unknown>> }> | undefined
): Array<Record<string, unknown>> | undefined {
  if (!geminiTools || geminiTools.length === 0) return undefined;
  const decls = geminiTools.flatMap((t) => t.functionDeclarations ?? []);
  if (decls.length === 0) return undefined;
  return decls.map((d) => ({
    type: 'function',
    function: {
      name: String(d.name ?? ''),
      description: String(d.description ?? ''),
      parameters: d.parameters ? normalizeJsonSchema(d.parameters) : { type: 'object', properties: {} }
    }
  }));
}

export function stripThinkTags(raw: string): string {
  return raw
    .replace(/<think>[\s\S]*?<\/think>/gi, '')
    .replace(/<\/?think>/gi, '')
    .trim();
}

function safeParseArgs(raw: string): Record<string, unknown> {
  const trimmed = raw.trim();
  if (!trimmed) return {};
  try {
    const parsed = JSON.parse(trimmed);
    return parsed && typeof parsed === 'object' ? (parsed as Record<string, unknown>) : {};
  } catch {
    const s = trimmed.indexOf('{');
    const e = trimmed.lastIndexOf('}');
    if (s >= 0 && e > s) {
      try {
        const parsed = JSON.parse(trimmed.slice(s, e + 1));
        return parsed && typeof parsed === 'object' ? (parsed as Record<string, unknown>) : {};
      } catch {
        return {};
      }
    }
    return {};
  }
}

export async function openGroqCompletion(params: {
  apiKey: string;
  models: string[];
  cacheBucket: string;
  messages: GroqMessage[];
  tools?: Array<Record<string, unknown>>;
  stream?: boolean;
  temperature?: number;
  maxTokens?: number;
  jsonMode?: boolean;
  timeoutMs?: number;
  reasoningEffort?: 'low' | 'medium' | 'high';
}): Promise<{ model: string; response: Response }> {
  const {
    apiKey,
    models,
    cacheBucket,
    messages,
    tools,
    stream = false,
    temperature = 0.5,
    maxTokens = 1200,
    jsonMode = false,
    timeoutMs = 18000,
    reasoningEffort
  } = params;

  const cached = cachedModelByBucket.get(cacheBucket);
  const ordered = cached && models.includes(cached)
    ? [cached, ...models.filter((m) => m !== cached)]
    : models;

  async function attempt(model: string, includeOptionalFlags: boolean): Promise<Response> {
    const payload: Record<string, unknown> = {
      model,
      messages,
      temperature,
      max_completion_tokens: maxTokens,
      stream
    };
    if (stream && includeOptionalFlags) {
      payload.stream_options = { include_usage: true };
    }
    if (tools && tools.length > 0) {
      payload.tools = tools;
      payload.tool_choice = 'auto';
    }
    if (jsonMode && includeOptionalFlags) {
      payload.response_format = { type: 'json_object' };
    }
    if (reasoningEffort && includeOptionalFlags && model.startsWith('openai/gpt-oss')) {
      payload.reasoning_effort = reasoningEffort;
    }

    try {
      const res = await fetch('https://api.groq.com/openai/v1/chat/completions', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${apiKey}`
        },
        signal: AbortSignal.timeout(timeoutMs),
        body: JSON.stringify(payload)
      });
      if (res.status === 400 && includeOptionalFlags) {
        return await attempt(model, false);
      }
      return res;
    } catch {
      return new Response('Groq request timed out', { status: 504 });
    }
  }

  let lastModel = ordered[0];
  let lastRes: Response = new Response('No Groq models configured', { status: 503 });

  for (const model of ordered) {
    lastModel = model;
    const res = await attempt(model, true);
    lastRes = res;
    if (res.ok) {
      cachedModelByBucket.set(cacheBucket, model);
      return { model, response: res };
    }
    // Auth errors won't improve on another model
    if (res.status === 401 || res.status === 403) {
      return { model, response: res };
    }
  }

  return { model: lastModel, response: lastRes };
}

export async function consumeGroqSSE(
  res: Response,
  onDelta: (chunk: string) => void
): Promise<GroqTurnResult> {
  const reader = res.body?.getReader();
  if (!reader) return { text: '', toolCalls: [] };

  const decoder = new TextDecoder();
  let buffer = '';
  let accVisible = '';
  let inThinkBlock = false;
  let tagCarry = '';
  let usage: GroqUsage | undefined = undefined;

  const tcMap = new Map<number, { id: string; name: string; rawArguments: string }>();

  const flushSafeVisible = (incoming: string) => {
    let text = tagCarry + incoming;
    tagCarry = '';

    while (text.length > 0) {
      if (inThinkBlock) {
        const closeIdx = text.toLowerCase().indexOf('</think>');
        if (closeIdx === -1) {
          // Retain tail in case `</think>` spans chunks
          tagCarry = text.slice(-8);
          return;
        }
        inThinkBlock = false;
        text = text.slice(closeIdx + 8);
      } else {
        const openIdx = text.toLowerCase().indexOf('<think>');
        if (openIdx !== -1) {
          const before = text.slice(0, openIdx);
          if (before.length > 0) {
            accVisible += before;
            onDelta(before);
          }
          inThinkBlock = true;
          text = text.slice(openIdx + 7);
        } else {
          // Hold back up to 6 trailing chars if they look like the start of `<think>`
          const ltIdx = text.lastIndexOf('<');
          if (ltIdx !== -1 && text.length - ltIdx < 7 && '<think>'.startsWith(text.slice(ltIdx).toLowerCase())) {
            const safe = text.slice(0, ltIdx);
            if (safe.length > 0) {
              accVisible += safe;
              onDelta(safe);
            }
            tagCarry = text.slice(ltIdx);
            return;
          }
          accVisible += text;
          onDelta(text);
          return;
        }
      }
    }
  };

  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });

    const lines = buffer.split('\n');
    buffer = lines.pop() ?? '';

    for (const rawLine of lines) {
      const line = rawLine.trim();
      if (!line.startsWith('data:')) continue;
      const jsonStr = line.slice(5).trim();
      if (!jsonStr || jsonStr === '[DONE]') continue;

      let parsed: Record<string, unknown>;
      try {
        parsed = JSON.parse(jsonStr);
      } catch {
        continue;
      }

      const rawUsage = (parsed.usage ?? (parsed.x_groq as Record<string, unknown> | undefined)?.usage) as
        | { prompt_tokens?: number; completion_tokens?: number; prompt_tokens_details?: { cached_tokens?: number } }
        | undefined;
      if (rawUsage) {
        usage = {
          promptTokens: Number(rawUsage.prompt_tokens ?? 0),
          completionTokens: Number(rawUsage.completion_tokens ?? 0),
          cachedTokens: Number(rawUsage.prompt_tokens_details?.cached_tokens ?? 0)
        };
      }

      const choices = parsed.choices as Array<{
        delta?: {
          content?: string | null;
          tool_calls?: Array<{
            index?: number;
            id?: string;
            function?: { name?: string; arguments?: string };
          }>;
        };
      }> | undefined;

      const delta = choices?.[0]?.delta;
      if (!delta) continue;

      if (typeof delta.content === 'string' && delta.content.length > 0) {
        flushSafeVisible(delta.content);
      }

      if (Array.isArray(delta.tool_calls)) {
        for (const tc of delta.tool_calls) {
          const idx = typeof tc.index === 'number' ? tc.index : 0;
          const prev = tcMap.get(idx) ?? { id: `call_${idx}_${Date.now()}`, name: '', rawArguments: '' };
          if (tc.id) prev.id = tc.id;
          if (tc.function?.name) prev.name += tc.function.name;
          if (tc.function?.arguments) prev.rawArguments += tc.function.arguments;
          tcMap.set(idx, prev);
        }
      }
    }
  }

  if (!inThinkBlock && tagCarry.length > 0) {
    accVisible += tagCarry;
    onDelta(tagCarry);
  }

  const toolCalls: GroqToolCall[] = Array.from(tcMap.entries())
    .sort((a, b) => a[0] - b[0])
    .filter(([, tc]) => tc.name.trim().length > 0)
    .map(([, tc]) => ({
      id: tc.id,
      name: tc.name.trim(),
      rawArguments: tc.rawArguments || '{}',
      args: safeParseArgs(tc.rawArguments)
    }));

  return {
    text: stripThinkTags(accVisible),
    toolCalls,
    usage
  };
}

export async function parseGroqJsonResponse(res: Response): Promise<GroqTurnResult> {
  const payload = await res.json();
  const rawUsage = (payload?.usage ?? payload?.x_groq?.usage) as
    | { prompt_tokens?: number; completion_tokens?: number; prompt_tokens_details?: { cached_tokens?: number } }
    | undefined;
  const usage: GroqUsage | undefined = rawUsage
    ? {
        promptTokens: Number(rawUsage.prompt_tokens ?? 0),
        completionTokens: Number(rawUsage.completion_tokens ?? 0),
        cachedTokens: Number(rawUsage.prompt_tokens_details?.cached_tokens ?? 0)
      }
    : undefined;

  const message = payload?.choices?.[0]?.message as {
    content?: string | null;
    tool_calls?: Array<{
      id?: string;
      function?: { name?: string; arguments?: string };
    }>;
  } | undefined;

  const text = stripThinkTags(typeof message?.content === 'string' ? message.content : '');
  const toolCalls: GroqToolCall[] = (Array.isArray(message?.tool_calls) ? message!.tool_calls! : [])
    .filter((tc) => Boolean(tc?.function?.name))
    .map((tc, idx) => {
      const rawArgs = String(tc.function?.arguments ?? '{}');
      return {
        id: String(tc.id ?? `call_${idx}_${Date.now()}`),
        name: String(tc.function?.name ?? '').trim(),
        rawArguments: rawArgs,
        args: safeParseArgs(rawArgs)
      };
    });

  return { text, toolCalls, usage };
}
