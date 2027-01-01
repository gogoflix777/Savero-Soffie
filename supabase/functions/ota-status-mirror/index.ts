import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders, json } from '../_shared/cors.ts';

function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ba = enc.encode(a);
  const bb = enc.encode(b);
  if (ba.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ba.length; i++) {
    diff |= ba[i] ^ bb[i];
  }
  return diff === 0;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  const expectedSecret = (Deno.env.get('OTA_STB_WEBHOOK_SECRET') ?? '').trim();
  const providedSecret = (request.headers.get('x-ota-stb-secret') ?? '').trim();
  if (!expectedSecret || !providedSecret || !timingSafeEqual(expectedSecret, providedSecret)) {
    return json({ error: 'Unauthorized' }, 401);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  if (!supabaseUrl || !serviceKey) {
    return json({ error: 'Supabase env missing' }, 500);
  }

  let body: { devices?: Array<Record<string, unknown>> };
  try {
    body = await request.json();
  } catch {
    return json({ error: 'Invalid JSON' }, 400);
  }

  const devices = Array.isArray(body?.devices) ? body.devices : [];
  if (devices.length === 0 || devices.length > 6) {
    return json({ error: 'Expected 1..6 device status objects' }, 400);
  }

  const rows = devices
    .map((d) => {
      const udid = String(d.udid ?? '').trim();
      const profile = String(d.profile ?? '').trim();
      if (!udid || (profile !== 'Savero' && profile !== 'Soffie')) return null;
      return {
        udid,
        device_name: String(d.device_name ?? profile).slice(0, 80),
        profile,
        enabled: d.enabled !== false,
        latest_cdn_version: d.latest_cdn_version ? String(d.latest_cdn_version).slice(0, 32) : null,
        latest_cdn_build: d.latest_cdn_build ? String(d.latest_cdn_build).slice(0, 16) : null,
        installed_version: d.installed_version ? String(d.installed_version).slice(0, 32) : null,
        installed_build: d.installed_build ? String(d.installed_build).slice(0, 16) : null,
        phase: String(d.phase ?? 'idle').slice(0, 32),
        progress_pct: Math.max(0, Math.min(100, Math.round(Number(d.progress_pct ?? 0) || 0))),
        status_message: d.status_message ? String(d.status_message).slice(0, 240) : null,
        human_error: d.human_error ? String(d.human_error).slice(0, 240) : null,
        raw_error: d.raw_error ? String(d.raw_error).slice(0, 500) : null,
        connection_mode: d.connection_mode ? String(d.connection_mode).slice(0, 32) : null,
        lockdownd_open: Boolean(d.lockdownd_open),
        cert_expires_at: d.cert_expires_at ? String(d.cert_expires_at) : null,
        last_success_at: d.last_success_at ? String(d.last_success_at) : null,
        last_attempt_at: d.last_attempt_at ? String(d.last_attempt_at) : null,
        last_duration_sec: typeof d.last_duration_sec === 'number' ? Math.max(0, Math.round(d.last_duration_sec)) : null,
        stb_meta: typeof d.stb_meta === 'object' && d.stb_meta !== null ? d.stb_meta : {},
        updated_at: new Date().toISOString()
      };
    })
    .filter((r): r is NonNullable<typeof r> => r !== null);

  if (rows.length === 0) {
    return json({ error: 'No valid device rows' }, 400);
  }

  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });
  const { error } = await admin.from('ota_sync_status').upsert(rows, { onConflict: 'udid' });
  if (error) {
    return json({ error: error.message }, 500);
  }

  return json({ ok: true, count: rows.length });
});
