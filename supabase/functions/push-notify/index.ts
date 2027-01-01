import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

interface PushNotifyRequest {
  action?: 'notify_partner' | 'test_self' | 'arrival_safe';
  senderProfile?: 'Savero' | 'Soffie';
  targetProfile?: 'Savero' | 'Soffie';
  title?: string;
  subtitle?: string;
  body?: string;
  deepLink?: string;
  group?: string;
  level?: 'active' | 'timeSensitive' | 'passive' | 'critical';
  isCall?: boolean;
  sound?: string;
  icon?: string;
  placeLabel?: string;
}

function randomAsciiIV(): string {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  let out = '';
  for (let i = 0; i < 16; i++) {
    out += chars[bytes[i] % chars.length];
  }
  return out;
}

function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary);
}

async function encryptBarkPayloadAES(payloadJson: string, rawKey: string): Promise<{ ciphertext: string; iv: string } | null> {
  const keyBytes = new TextEncoder().encode(rawKey);
  if (keyBytes.length !== 16 && keyBytes.length !== 24 && keyBytes.length !== 32) {
    return null;
  }
  const ivStr = randomAsciiIV();
  const ivBytes = new TextEncoder().encode(ivStr);
  const cryptoKey = await crypto.subtle.importKey(
    'raw',
    keyBytes,
    { name: 'AES-CBC' },
    false,
    ['encrypt']
  );
  const plainBytes = new TextEncoder().encode(payloadJson);
  const encryptedBuf = await crypto.subtle.encrypt(
    { name: 'AES-CBC', iv: ivBytes },
    cryptoKey,
    plainBytes
  );
  return {
    ciphertext: bytesToBase64(new Uint8Array(encryptedBuf)),
    iv: ivStr
  };
}

function sanitizeServerUrl(raw: string | null | undefined): string {
  const trimmed = (raw ?? '').trim().replace(/\/+$/, '');
  if (!trimmed || (!trimmed.startsWith('https://') && !trimmed.startsWith('http://'))) {
    return 'https://api.day.app';
  }
  return trimmed;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const authorization = request.headers.get('Authorization');
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');

  if (!authorization || !supabaseUrl || !anonKey) {
    return json({ error: 'Sesi Supabase tidak tersedia.' }, 401);
  }

  const client = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false }
  });

  const { data: userRes, error: uErr } = await client.auth.getUser();
  if (uErr || !userRes.user) {
    return json({ error: 'Silakan masuk terlebih dahulu.' }, 401);
  }
  const { data: isMember, error: mErr } = await client.rpc('is_couple_member');
  if (mErr || isMember !== true) {
    return json({ error: 'Khusus anggota pasangan Savero & Soffie.' }, 403);
  }

  let reqBody: PushNotifyRequest;
  try {
    reqBody = (await request.json()) as PushNotifyRequest;
  } catch {
    return json({ error: 'Format payload tidak valid.' }, 400);
  }

  const action = reqBody.action ?? 'notify_partner';
  const senderProfile: 'Savero' | 'Soffie' = reqBody.senderProfile === 'Soffie' ? 'Soffie' : 'Savero';
  const targetProfile: 'Savero' | 'Soffie' =
    action === 'test_self'
      ? senderProfile
      : (reqBody.targetProfile === 'Savero' || reqBody.targetProfile === 'Soffie'
          ? reqBody.targetProfile
          : (senderProfile === 'Savero' ? 'Soffie' : 'Savero'));

  // Deduplicate safe-arrival notifications (max 1 notification per place per 30 minutes)
  if (action === 'arrival_safe') {
    const placeLabel = (reqBody.placeLabel ?? '').trim().slice(0, 80);
    if (!placeLabel) return json({ ok: true, skipped: true, reason: 'empty_place' });
    const cutoffIso = new Date(Date.now() - 30 * 60 * 1000).toISOString();
    const { data: recent } = await client
      .from('arrival_events')
      .select('id')
      .eq('profile', senderProfile)
      .eq('place_label', placeLabel)
      .eq('event_type', 'arrived')
      .gte('created_at', cutoffIso)
      .limit(1);
    if (recent && recent.length > 0) {
      return json({ ok: true, skipped: true, reason: 'deduplicated_30m' });
    }
    await client.from('arrival_events').insert({
      profile: senderProfile,
      place_label: placeLabel,
      event_type: 'arrived'
    });
  }

  const { data: endpoint, error: epErr } = await client
    .from('push_endpoints')
    .select('profile,bark_device_key,bark_server_url,bark_aes_key,enabled,muted_until')
    .eq('profile', targetProfile)
    .maybeSingle();

  if (epErr || !endpoint) {
    return json({ ok: true, skipped: true, reason: 'no_endpoint' });
  }

  const deviceKey = String(endpoint.bark_device_key ?? '').trim();
  if (!endpoint.enabled || !deviceKey) {
    return json({ ok: true, skipped: true, reason: 'disabled_or_missing_key' });
  }

  if (action !== 'test_self' && endpoint.muted_until) {
    const mutedUntilDate = new Date(String(endpoint.muted_until));
    if (mutedUntilDate.getTime() > Date.now()) {
      return json({ ok: true, skipped: true, reason: 'muted' });
    }
  }

  const isTestSelf = action === 'test_self';
  const title = (isTestSelf
    ? 'Savero & Soffie'
    : (reqBody.title ?? senderProfile)
  ).trim().slice(0, 80);
  const body = (isTestSelf
    ? `Notifikasi aktif untuk ${senderProfile}. Ketuk untuk membuka aplikasi.`
    : (reqBody.body ?? 'Pesan baru')
  ).trim().slice(0, 320);
  const deepLink = (reqBody.deepLink ?? 'saverosoffie://chat?thread=partner').trim();
  const group = (reqBody.group ?? 'SaveroSoffie').trim().slice(0, 48);
  const level = isTestSelf
    ? 'active'
    : (reqBody.isCall
        ? 'critical'
        : (reqBody.level ?? (action === 'arrival_safe' ? 'timeSensitive' : 'active')));

  const baseStorageUrl = supabaseUrl.replace(/\/+$/, '') + '/storage/v1/object/public/push-icons';
  const defaultIconUrl = isTestSelf || title.toLowerCase().includes('savero & soffie')
    ? `${baseStorageUrl}/couple.png`
    : (senderProfile === 'Soffie' ? `${baseStorageUrl}/soffie.png` : `${baseStorageUrl}/savero.png`);
  const resolvedIcon = (reqBody.icon && reqBody.icon.trim().startsWith('https://'))
    ? reqBody.icon.trim()
    : defaultIconUrl;

  const barkPayload: Record<string, unknown> = {
    title,
    body,
    icon: resolvedIcon,
    url: deepLink,
    group,
    level
  };
  if (!isTestSelf && reqBody.subtitle && reqBody.subtitle.trim()) {
    barkPayload.subtitle = reqBody.subtitle.trim().slice(0, 80);
  }
  if (reqBody.sound && reqBody.sound.trim()) {
    barkPayload.sound = reqBody.sound.trim();
  }
  if (reqBody.isCall) {
    barkPayload.call = '1';
    barkPayload.level = 'critical';
    barkPayload.volume = 8;
    barkPayload.sound = reqBody.sound ?? 'ringtone';
  }

  const serverUrl = sanitizeServerUrl(endpoint.bark_server_url);
  const aesKey = String(endpoint.bark_aes_key ?? '').trim();

  let requestBody: Record<string, unknown>;
  let encrypted = false;
  if (aesKey.length === 16 || aesKey.length === 24 || aesKey.length === 32) {
    const enc = await encryptBarkPayloadAES(JSON.stringify(barkPayload), aesKey);
    if (enc) {
      requestBody = {
        device_key: deviceKey,
        ciphertext: enc.ciphertext,
        iv: enc.iv
      };
      encrypted = true;
    } else {
      requestBody = { device_key: deviceKey, ...barkPayload };
    }
  } else {
    requestBody = { device_key: deviceKey, ...barkPayload };
  }

  try {
    const pushRes = await fetch(`${serverUrl}/push`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
      body: JSON.stringify(requestBody)
    });
    const resText = await pushRes.text().catch(() => '');
    if (!pushRes.ok) {
      return json({ ok: false, error: `Bark HTTP ${pushRes.status}: ${resText.slice(0, 160)}` }, 502);
    }
    return json({ ok: true, targetProfile, encrypted, status: pushRes.status });
  } catch (err) {
    return json({ ok: false, error: err instanceof Error ? err.message : 'Gagal menghubungi server Bark.' }, 502);
  }
});
