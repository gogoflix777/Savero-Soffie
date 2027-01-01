import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

function base64UrlEncode(input: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < input.length; i++) {
    binary += String.fromCharCode(input[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function base64UrlJson(obj: Record<string, unknown>): string {
  return base64UrlEncode(new TextEncoder().encode(JSON.stringify(obj)));
}

async function signLiveKitJwt(params: {
  apiKey: string;
  apiSecret: string;
  identity: string;
  displayName: string;
  roomName: string;
  ttlSeconds?: number;
}): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const ttl = params.ttlSeconds ?? 7200;

  const header = { alg: 'HS256', typ: 'JWT' };
  const payload = {
    iss: params.apiKey,
    sub: params.identity,
    name: params.displayName,
    iat: now,
    nbf: now - 5,
    exp: now + ttl,
    jti: crypto.randomUUID(),
    video: {
      roomJoin: true,
      room: params.roomName,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
      canUpdateOwnMetadata: true
    }
  };

  const signingInput = `${base64UrlJson(header)}.${base64UrlJson(payload)}`;
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(params.apiSecret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const sigBuf = await crypto.subtle.sign(
    'HMAC',
    key,
    new TextEncoder().encode(signingInput)
  );
  return `${signingInput}.${base64UrlEncode(new Uint8Array(sigBuf))}`;
}

interface LiveKitTokenRequest {
  roomName?: string;
  profile?: 'Savero' | 'Soffie';
  displayName?: string;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const authorization = request.headers.get('Authorization');
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const livekitUrl = (Deno.env.get('LIVEKIT_URL') ?? '').trim();
  const livekitApiKey = (Deno.env.get('LIVEKIT_API_KEY') ?? '').trim();
  const livekitApiSecret = (Deno.env.get('LIVEKIT_API_SECRET') ?? '').trim();

  if (!authorization || !supabaseUrl || !anonKey) {
    return json({ error: 'Sesi Supabase tidak tersedia.' }, 401);
  }
  if (!livekitUrl || !livekitApiKey || !livekitApiSecret) {
    return json({ error: 'Secret LiveKit belum dikonfigurasi di Supabase.' }, 503);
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

  let body: LiveKitTokenRequest = {};
  try {
    body = (await request.json()) as LiveKitTokenRequest;
  } catch {
    body = {};
  }

  const profile: 'Savero' | 'Soffie' = body.profile === 'Soffie' ? 'Soffie' : 'Savero';
  const rawRoom = (body.roomName ?? 'savero-soffie-room').trim();
  const sanitizedRoom = rawRoom.replace(/[^a-zA-Z0-9_-]/g, '').slice(0, 72) || 'savero-soffie-room';
  const displayName = (body.displayName ?? profile).trim().slice(0, 48) || profile;

  try {
    const token = await signLiveKitJwt({
      apiKey: livekitApiKey,
      apiSecret: livekitApiSecret,
      identity: profile,
      displayName,
      roomName: sanitizedRoom,
      ttlSeconds: 7200
    });

    return json({
      ok: true,
      token,
      url: livekitUrl,
      roomName: sanitizedRoom,
      identity: profile,
      expiresIn: 7200
    });
  } catch (err) {
    return json({ error: err instanceof Error ? err.message : 'Gagal membuat token LiveKit.' }, 500);
  }
});
