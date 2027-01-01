import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const authorization = request.headers.get('Authorization') ?? '';
  const cronHeader = request.headers.get('x-cron-secret') ?? '';
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const cronSecret = Deno.env.get('CRON_INTERNAL_SECRET');

  if (!supabaseUrl || !anonKey) {
    return json({ error: 'Sesi Supabase tidak tersedia.' }, 500);
  }

  const isCronCall = Boolean(
    (serviceRoleKey && authorization === `Bearer ${serviceRoleKey}`) ||
    (cronSecret && cronHeader.length > 0 && cronHeader === cronSecret)
  );

  let userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false }
  });

  if (!isCronCall) {
    if (!authorization) return json({ error: 'Sesi Supabase tidak tersedia.' }, 401);
    const { data: userRes, error: uErr } = await userClient.auth.getUser();
    if (uErr || !userRes.user) return json({ error: 'Silakan masuk terlebih dahulu.' }, 401);
    const { data: isMember, error: mErr } = await userClient.rpc('is_couple_member');
    if (mErr || isMember !== true) return json({ error: 'Khusus anggota pasangan.' }, 403);
  }

  const adminClient = serviceRoleKey
    ? createClient(supabaseUrl, serviceRoleKey, { auth: { persistSession: false } })
    : userClient;

  const nowIso = new Date().toISOString();
  const { data: expiredRows, error: qErr } = await adminClient
    .from('chat_messages')
    .select('id,attachment_path')
    .eq('message_kind', 'photo')
    .not('attachment_path', 'is', null)
    .lt('expires_at', nowIso)
    .limit(50);

  if (qErr) return json({ error: qErr.message }, 500);
  if (!expiredRows || expiredRows.length === 0) {
    return json({ ok: true, cleaned: 0 });
  }

  const paths = expiredRows
    .map((r) => String(r.attachment_path ?? '').trim())
    .filter(Boolean);
  const ids = expiredRows.map((r) => String(r.id));

  if (paths.length > 0) {
    await adminClient.storage.from('chat-attachments').remove(paths);
  }
  await adminClient
    .from('chat_messages')
    .update({ attachment_path: null })
    .in('id', ids);

  return json({ ok: true, cleaned: ids.length });
});
