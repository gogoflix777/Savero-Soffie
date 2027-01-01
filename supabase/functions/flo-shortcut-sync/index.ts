import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info, x-flo-token',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

async function sha256Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const hash = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(hash))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function addDaysYMD(ymd: string, delta: number): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(ymd);
  if (!m) return ymd;
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]) + delta));
  return d.toISOString().slice(0, 10);
}

function jakartaTodayYMD(): string {
  const fmt = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Jakarta',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  });
  const p = Object.fromEntries(fmt.formatToParts(new Date()).map((x) => [x.type, x.value]));
  return `${p.year}-${p.month}-${p.day}`;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: 'Konfigurasi server Supabase belum lengkap.' }, 500);
  }

  let body: Record<string, unknown> = {};
  try {
    body = (await request.json()) as Record<string, unknown>;
  } catch {
    return json({ error: 'Body JSON tidak valid.' }, 400);
  }

  // ROUTE 1: Generate a new Apple Shortcuts sync token (authenticated couple member only!)
  if (body.action === 'create_token') {
    const authHeader = request.headers.get('Authorization');
    if (!authHeader) return json({ error: 'Login diperlukan.' }, 401);
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false }
    });
    const { data: userRes, error: uErr } = await userClient.auth.getUser();
    if (uErr || !userRes.user) return json({ error: 'Sesi login tidak valid.' }, 401);
    const { data: isMember, error: mErr } = await userClient.rpc('is_couple_member');
    if (mErr || isMember !== true) return json({ error: 'Khusus akun pasangan.' }, 403);

    const rawBytes = new Uint8Array(24);
    crypto.getRandomValues(rawBytes);
    const plainToken = 'flo_' + Array.from(rawBytes).map((b) => b.toString(16).padStart(2, '0')).join('');
    const tokenHash = await sha256Hex(plainToken);

    const { error: insErr } = await userClient.from('flo_sync_tokens').insert({
      profile: 'Soffie',
      token_hash: tokenHash,
      label: typeof body.label === 'string' && body.label.trim() ? body.label.trim().slice(0, 60) : 'Apple Shortcuts Flo Sync'
    });
    if (insErr) return json({ error: insErr.message }, 500);

    return json({
      ok: true,
      token: plainToken,
      webhookUrl: `${supabaseUrl}/functions/v1/flo-shortcut-sync`,
      headerName: 'x-flo-token',
      sampleBody: { startDate: jakartaTodayYMD(), periodLength: 5, flow: 'sedang', pain: 'ringan' }
    });
  }

  // ROUTE 2: Incoming Apple Shortcuts webhook (Flo -> Apple Health -> Shortcuts -> Supabase cycle_records)
  const presentedToken =
    request.headers.get('x-flo-token')?.trim() ||
    (request.headers.get('Authorization')?.replace(/^Bearer\s+/i, '').trim() ?? '');

  if (!presentedToken || !presentedToken.startsWith('flo_')) {
    return json({ error: 'Token sinkron Flo tidak valid.' }, 401);
  }

  const tokenHash = await sha256Hex(presentedToken);
  const adminClient = createClient(supabaseUrl, serviceRoleKey, { auth: { persistSession: false } });

  const { data: tokenRow, error: tokErr } = await adminClient
    .from('flo_sync_tokens')
    .select('id,profile')
    .eq('token_hash', tokenHash)
    .maybeSingle();

  if (tokErr || !tokenRow) {
    return json({ error: 'Token sinkron Flo tidak dikenali.' }, 401);
  }

  const startDateRaw = typeof body.startDate === 'string' ? body.startDate.trim().slice(0, 10) : jakartaTodayYMD();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(startDateRaw)) {
    return json({ error: 'Format startDate harus YYYY-MM-DD.' }, 400);
  }

  const periodLength = Math.max(2, Math.min(10, Number(body.periodLength ?? 5) || 5));
  const flow = ['ringan', 'sedang', 'banyak'].includes(String(body.flow)) ? String(body.flow) : 'sedang';
  const pain = ['tidak_ada', 'ringan', 'sedang', 'parah'].includes(String(body.pain)) ? String(body.pain) : 'ringan';
  const notes = typeof body.notes === 'string' && body.notes.trim()
    ? body.notes.trim().slice(0, 240)
    : 'Tersinkron otomatis dari Flo / Apple Health via Shortcuts.';

  const id = `cycle-${startDateRaw}`;
  const payload = {
    id,
    startDate: startDateRaw,
    endDate: addDaysYMD(startDateRaw, periodLength - 1),
    cycleLength: 26,
    periodLength,
    flow,
    pain,
    mood: 'tenang',
    notes
  };

  const { error: upsertErr } = await adminClient
    .from('cycle_records')
    .upsert({ id, payload }, { onConflict: 'id' });

  if (upsertErr) {
    return json({ error: `Gagal simpan siklus: ${upsertErr.message}` }, 500);
  }

  await adminClient
    .from('flo_sync_tokens')
    .update({ last_used_at: new Date().toISOString() })
    .eq('id', tokenRow.id);

  return json({ ok: true, synced: payload });
});
