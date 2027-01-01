import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { json } from './cors.ts';

export type CoupleAuthResult =
  | { ok: true; client: SupabaseClient; isCronServiceCall: boolean; supabaseUrl: string; anonKey: string }
  | { ok: false; response: Response };

export async function requireCoupleOrCronAuth(
  request: Request,
  options: {
    allowCron?: boolean;
    unauthMessage?: string;
    forbiddenMessage?: string;
  } = {}
): Promise<CoupleAuthResult> {
  const authorization = request.headers.get('Authorization') ?? '';
  const cronHeader = request.headers.get('x-cron-secret') ?? '';
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const cronSecret = Deno.env.get('CRON_INTERNAL_SECRET');

  if (!supabaseUrl || !anonKey) {
    return { ok: false, response: json({ error: 'Konfigurasi Supabase tidak tersedia.' }, 500) };
  }

  const isCronServiceCall = Boolean(
    options.allowCron && (
      (serviceRoleKey && authorization === `Bearer ${serviceRoleKey}`) ||
      (cronSecret && cronHeader.length > 0 && cronHeader === cronSecret)
    )
  );

  if (isCronServiceCall) {
    if (!serviceRoleKey) {
      return { ok: false, response: json({ error: 'SUPABASE_SERVICE_ROLE_KEY tidak tersedia.' }, 500) };
    }
    const client = createClient(supabaseUrl, serviceRoleKey, { auth: { persistSession: false } });
    return { ok: true, client, isCronServiceCall: true, supabaseUrl, anonKey };
  }

  if (!authorization) {
    return { ok: false, response: json({ error: 'Sesi Supabase tidak tersedia.' }, 401) };
  }

  const client = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false }
  });

  const { data: userRes, error: uErr } = await client.auth.getUser();
  if (uErr || !userRes.user) {
    return {
      ok: false,
      response: json({ error: options.unauthMessage ?? 'Silakan masuk ke akun pasangan terlebih dahulu.' }, 401)
    };
  }

  const { data: isMember, error: mErr } = await client.rpc('is_couple_member');
  if (mErr || isMember !== true) {
    return {
      ok: false,
      response: json({ error: options.forbiddenMessage ?? 'Khusus anggota pasangan Savero & Soffie.' }, 403)
    };
  }

  return { ok: true, client, isCronServiceCall: false, supabaseUrl, anonKey };
}
