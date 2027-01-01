import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

interface GiphyRawItem {
  id?: string;
  title?: string;
  images?: {
    fixed_width_small?: { url?: string; width?: string; height?: string };
    fixed_width?: { url?: string; width?: string; height?: string };
  };
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const authorization = request.headers.get('Authorization');
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const giphyKey = Deno.env.get('GIPHY_API_KEY');
  if (!authorization || !supabaseUrl || !anonKey) return json({ error: 'Sesi tidak tersedia.' }, 401);
  if (!giphyKey) return json({ error: 'Secret GIPHY_API_KEY belum dipasang.' }, 503);

  const client = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false }
  });
  const { data: userResult, error: userError } = await client.auth.getUser();
  if (userError || !userResult.user) return json({ error: 'Harap login terlebih dahulu.' }, 401);
  const { data: isMember, error: memberError } = await client.rpc('is_couple_member');
  if (memberError || isMember !== true) return json({ error: 'Khusus anggota pasangan.' }, 403);

  let q = '';
  let limit = 18;
  try {
    const body = await request.json();
    if (body && typeof body.q === 'string') q = body.q.trim().slice(0, 80);
    if (body && typeof body.limit === 'number') limit = Math.max(1, Math.min(30, Math.floor(body.limit)));
  } catch {
    // default trending
  }

  const endpoint = q.length > 0
    ? `https://api.giphy.com/v1/stickers/search?api_key=${encodeURIComponent(giphyKey)}&q=${encodeURIComponent(q)}&limit=${limit}&rating=pg-13`
    : `https://api.giphy.com/v1/stickers/trending?api_key=${encodeURIComponent(giphyKey)}&limit=${limit}&rating=pg-13`;

  try {
    const res = await fetch(endpoint);
    if (!res.ok) return json({ error: `GIPHY HTTP ${res.status}` }, 502);
    const payload = await res.json();
    const items = Array.isArray(payload?.data)
      ? (payload.data as GiphyRawItem[])
          .map((item) => {
            const img = item.images?.fixed_width ?? item.images?.fixed_width_small;
            const thumb = item.images?.fixed_width_small ?? item.images?.fixed_width;
            return {
              id: item.id ?? '',
              title: item.title ?? '',
              url: img?.url ?? '',
              previewUrl: thumb?.url ?? img?.url ?? '',
              width: Number(img?.width ?? 200) || 200,
              height: Number(img?.height ?? 200) || 200
            };
          })
          .filter((x) => x.id && x.url)
      : [];
    return json({ items });
  } catch {
    return json({ error: 'Gagal menghubungi GIPHY.' }, 502);
  }
});
