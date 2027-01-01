import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

type TravelModeKey = 'TWO_WHEELER' | 'DRIVE' | 'WALK' | 'TRANSIT';

interface LatLngInput {
  lat: number;
  lng: number;
}

interface NormalizedStep {
  instruction: string;
  maneuver: string;
  distanceMeters: number;
  durationSeconds: number;
  travelMode: string;
}

interface NormalizedRoute {
  mode: TravelModeKey;
  index: number;
  summary: string;
  distanceMeters: number;
  durationSeconds: number;
  staticDurationSeconds: number;
  etaMinutes: number;
  trafficDelayMinutes: number;
  trafficLevel: 'smooth' | 'moderate' | 'heavy';
  encodedPolyline: string;
  steps: NormalizedStep[];
  isPrimary: boolean;
  provider: 'google_routes_v2' | 'google_directions_legacy';
}

function json(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

function parseDurationSeconds(raw: unknown): number {
  if (typeof raw === 'number' && Number.isFinite(raw)) return Math.max(0, Math.round(raw));
  if (typeof raw === 'string') {
    const m = raw.match(/([0-9]+(?:\.[0-9]+)?)s/);
    if (m) return Math.max(0, Math.round(Number(m[1])));
  }
  return 0;
}

function computeTrafficLevel(durationSec: number, staticSec: number): { delayMin: number; level: 'smooth' | 'moderate' | 'heavy' } {
  if (staticSec <= 0 || durationSec <= staticSec) {
    return { delayMin: 0, level: 'smooth' };
  }
  const diffSec = durationSec - staticSec;
  const delayMin = Math.round(diffSec / 60);
  const ratio = durationSec / staticSec;
  if (ratio >= 1.35 || delayMin >= 10) return { delayMin, level: 'heavy' };
  if (ratio >= 1.15 || delayMin >= 4) return { delayMin, level: 'moderate' };
  return { delayMin, level: 'smooth' };
}

function stripHtml(raw: string): string {
  return raw
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

async function fetchGoogleRoutesV2(
  apiKey: string,
  origin: LatLngInput,
  destination: LatLngInput,
  mode: TravelModeKey,
  languageCode: string,
  computeAlternatives: boolean
): Promise<{ routes: NormalizedRoute[]; status: number; errorMessage?: string }> {
  const payload: Record<string, unknown> = {
    origin: { location: { latLng: { latitude: origin.lat, longitude: origin.lng } } },
    destination: { location: { latLng: { latitude: destination.lat, longitude: destination.lng } } },
    travelMode: mode,
    computeAlternativeRoutes: computeAlternatives,
    languageCode,
    units: 'METRIC'
  };

  // Google Routes API v2 only accepts routingPreference for DRIVE and TWO_WHEELER
  if (mode === 'DRIVE' || mode === 'TWO_WHEELER') {
    payload.routingPreference = 'TRAFFIC_AWARE';
  }

  const fieldMask = [
    'routes.description',
    'routes.distanceMeters',
    'routes.duration',
    'routes.staticDuration',
    'routes.routeLabels',
    'routes.polyline.encodedPolyline',
    'routes.legs.distanceMeters',
    'routes.legs.duration',
    'routes.legs.steps.distanceMeters',
    'routes.legs.steps.staticDuration',
    'routes.legs.steps.navigationInstruction',
    'routes.legs.steps.travelMode'
  ].join(',');

  const res = await fetch('https://routes.googleapis.com/directions/v2:computeRoutes', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': apiKey,
      'X-Goog-FieldMask': fieldMask
    },
    body: JSON.stringify(payload),
    signal: AbortSignal.timeout(10000)
  });

  if (!res.ok) {
    const errText = await res.text().catch(() => '');
    let msg = `HTTP ${res.status}`;
    try {
      const parsed = JSON.parse(errText);
      msg = parsed?.error?.message || msg;
    } catch {
      if (errText) msg = errText.slice(0, 220);
    }
    return { routes: [], status: res.status, errorMessage: msg };
  }

  const data = await res.json().catch(() => ({}));
  const rawRoutes = Array.isArray(data?.routes) ? data.routes : [];

  const normalized: NormalizedRoute[] = rawRoutes.slice(0, 3).map((r: Record<string, unknown>, idx: number) => {
    const legs = Array.isArray(r.legs) ? (r.legs as Record<string, unknown>[]) : [];
    const primaryLeg = legs[0] || {};
    const distanceMeters = typeof r.distanceMeters === 'number'
      ? r.distanceMeters
      : (typeof primaryLeg.distanceMeters === 'number' ? primaryLeg.distanceMeters : 0);
    const durationSeconds = parseDurationSeconds(r.duration ?? primaryLeg.duration);
    const staticDurationSeconds = parseDurationSeconds(r.staticDuration) || durationSeconds;
    const { delayMin, level } = computeTrafficLevel(durationSeconds, staticDurationSeconds);
    const polyObj = (r.polyline ?? {}) as Record<string, unknown>;
    const encodedPolyline = typeof polyObj.encodedPolyline === 'string' ? polyObj.encodedPolyline : '';
    const labels = Array.isArray(r.routeLabels) ? (r.routeLabels as string[]) : [];

    const rawSteps = Array.isArray(primaryLeg.steps) ? (primaryLeg.steps as Record<string, unknown>[]) : [];
    const steps: NormalizedStep[] = rawSteps
      .map((s) => {
        const nav = (s.navigationInstruction ?? {}) as Record<string, unknown>;
        const instruction = typeof nav.instructions === 'string' ? nav.instructions.trim() : '';
        const maneuver = typeof nav.maneuver === 'string' ? nav.maneuver : 'STRAIGHT';
        return {
          instruction,
          maneuver,
          distanceMeters: typeof s.distanceMeters === 'number' ? s.distanceMeters : 0,
          durationSeconds: parseDurationSeconds(s.staticDuration),
          travelMode: typeof s.travelMode === 'string' ? s.travelMode : mode
        };
      })
      .filter((s) => s.instruction.length > 0 || s.distanceMeters >= 20)
      .slice(0, 35);

    const rawSummary = typeof r.description === 'string' ? r.description.trim() : '';
    const summary = rawSummary || (idx === 0 ? (languageCode === 'id' ? 'Rute Tercepat' : 'Fastest Route') : (languageCode === 'id' ? `Alternatif ${idx}` : `Alternative ${idx}`));

    return {
      mode,
      index: idx,
      summary,
      distanceMeters,
      durationSeconds,
      staticDurationSeconds,
      etaMinutes: Math.max(1, Math.round(durationSeconds / 60)),
      trafficDelayMinutes: delayMin,
      trafficLevel: level,
      encodedPolyline,
      steps,
      isPrimary: idx === 0 || labels.includes('DEFAULT_ROUTE'),
      provider: 'google_routes_v2'
    };
  }).filter((r: NormalizedRoute) => r.encodedPolyline.length > 0);

  return { routes: normalized, status: 200 };
}

async function fetchLegacyDirectionsFallback(
  apiKey: string,
  origin: LatLngInput,
  destination: LatLngInput,
  mode: TravelModeKey,
  languageCode: string,
  computeAlternatives: boolean
): Promise<NormalizedRoute[]> {
  if (mode === 'TWO_WHEELER') return []; // Legacy Directions API does not support motorcycle mode
  const legacyMode = mode === 'WALK' ? 'walking' : (mode === 'TRANSIT' ? 'transit' : 'driving');
  const params = new URLSearchParams({
    origin: `${origin.lat},${origin.lng}`,
    destination: `${destination.lat},${destination.lng}`,
    mode: legacyMode,
    alternatives: computeAlternatives ? 'true' : 'false',
    language: languageCode,
    departure_time: 'now',
    key: apiKey
  });
  const res = await fetch(`https://maps.googleapis.com/maps/api/directions/json?${params.toString()}`, {
    signal: AbortSignal.timeout(10000)
  });
  if (!res.ok) return [];
  const data = await res.json().catch(() => ({}));
  if (data?.status !== 'OK' || !Array.isArray(data?.routes)) return [];

  return data.routes.slice(0, 3).map((r: Record<string, unknown>, idx: number) => {
    const legs = Array.isArray(r.legs) ? (r.legs as Record<string, unknown>[]) : [];
    const leg = legs[0] || {};
    const distObj = (leg.distance ?? {}) as Record<string, unknown>;
    const durObj = (leg.duration ?? {}) as Record<string, unknown>;
    const durTrafficObj = (leg.duration_in_traffic ?? durObj) as Record<string, unknown>;
    const distanceMeters = typeof distObj.value === 'number' ? distObj.value : 0;
    const staticDurationSeconds = typeof durObj.value === 'number' ? durObj.value : 0;
    const durationSeconds = typeof durTrafficObj.value === 'number' ? durTrafficObj.value : staticDurationSeconds;
    const { delayMin, level } = computeTrafficLevel(durationSeconds, staticDurationSeconds);
    const polyObj = (r.overview_polyline ?? {}) as Record<string, unknown>;
    const encodedPolyline = typeof polyObj.points === 'string' ? polyObj.points : '';
    const rawSteps = Array.isArray(leg.steps) ? (leg.steps as Record<string, unknown>[]) : [];

    const steps: NormalizedStep[] = rawSteps.slice(0, 35).map((s) => {
      const sd = (s.distance ?? {}) as Record<string, unknown>;
      const st = (s.duration ?? {}) as Record<string, unknown>;
      return {
        instruction: typeof s.html_instructions === 'string' ? stripHtml(s.html_instructions) : '',
        maneuver: typeof s.maneuver === 'string' ? s.maneuver.toUpperCase() : 'STRAIGHT',
        distanceMeters: typeof sd.value === 'number' ? sd.value : 0,
        durationSeconds: typeof st.value === 'number' ? st.value : 0,
        travelMode: mode
      };
    }).filter((s) => s.instruction.length > 0);

    return {
      mode,
      index: idx,
      summary: typeof r.summary === 'string' && r.summary.trim() ? r.summary.trim() : (idx === 0 ? 'Rute Tercepat' : `Alternatif ${idx}`),
      distanceMeters,
      durationSeconds,
      staticDurationSeconds,
      etaMinutes: Math.max(1, Math.round(durationSeconds / 60)),
      trafficDelayMinutes: delayMin,
      trafficLevel: level,
      encodedPolyline,
      steps,
      isPrimary: idx === 0,
      provider: 'google_directions_legacy'
    };
  }).filter((r: NormalizedRoute) => r.encodedPolyline.length > 0);
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'Metode tidak diizinkan.' }, 405);

  const authorization = request.headers.get('Authorization');
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const googleMapsApiKey = Deno.env.get('GOOGLE_MAPS_API_KEY');
  if (!authorization || !supabaseUrl || !anonKey) return json({ error: 'Sesi Supabase tidak tersedia.' }, 401);
  if (!googleMapsApiKey) return json({ error: 'Secret GOOGLE_MAPS_API_KEY belum dipasang pada Supabase.' }, 503);

  const client = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false }
  });
  const { data: userResult, error: userError } = await client.auth.getUser();
  if (userError || !userResult.user) return json({ error: 'Silakan masuk ke akun pasangan terlebih dahulu.' }, 401);
  const { data: isMember, error: memberError } = await client.rpc('is_couple_member');
  if (memberError || isMember !== true) return json({ error: 'Rute hanya untuk anggota pasangan.' }, 403);

  let body: Record<string, unknown>;
  try {
    body = (await request.json()) as Record<string, unknown>;
  } catch {
    return json({ error: 'Isi permintaan tidak valid.' }, 400);
  }

  const originObj = (body.origin ?? {}) as Record<string, unknown>;
  const destObj = (body.destination ?? {}) as Record<string, unknown>;
  const origin: LatLngInput = { lat: Number(originObj.lat), lng: Number(originObj.lng) };
  const destination: LatLngInput = { lat: Number(destObj.lat), lng: Number(destObj.lng) };

  if (!Number.isFinite(origin.lat) || !Number.isFinite(origin.lng) || !Number.isFinite(destination.lat) || !Number.isFinite(destination.lng)) {
    return json({ error: 'Koordinat asal/tujuan tidak valid.' }, 400);
  }

  const allowedModes: TravelModeKey[] = ['TWO_WHEELER', 'DRIVE', 'WALK', 'TRANSIT'];
  const requestedRaw = Array.isArray(body.modes) ? body.modes : ['TWO_WHEELER', 'DRIVE', 'WALK'];
  const modes: TravelModeKey[] = requestedRaw
    .map((m) => String(m).toUpperCase() as TravelModeKey)
    .filter((m) => allowedModes.includes(m));
  const uniqueModes: TravelModeKey[] = Array.from(new Set(modes.length ? modes : ['TWO_WHEELER', 'DRIVE', 'WALK']));
  const languageCode = typeof body.language === 'string' && body.language.toLowerCase().startsWith('en') ? 'en' : 'id';
  const computeAlternatives = body.computeAlternatives !== false;

  const byMode: Record<string, NormalizedRoute[]> = {};
  const warnings: Record<string, string> = {};

  await Promise.all(
    uniqueModes.map(async (mode) => {
      try {
        const v2 = await fetchGoogleRoutesV2(googleMapsApiKey, origin, destination, mode, languageCode, computeAlternatives);
        if (v2.routes.length > 0) {
          byMode[mode] = v2.routes;
          return;
        }
        if (v2.errorMessage) {
          warnings[mode] = v2.errorMessage;
        }
        // Fallback to legacy Directions API for DRIVE/WALK if Routes v2 is not enabled yet
        if (v2.status === 403 || v2.status === 404) {
          const legacy = await fetchLegacyDirectionsFallback(googleMapsApiKey, origin, destination, mode, languageCode, computeAlternatives);
          if (legacy.length > 0) {
            byMode[mode] = legacy;
            return;
          }
        }
        byMode[mode] = [];
      } catch (err) {
        warnings[mode] = err instanceof Error ? err.message : 'Timeout';
        byMode[mode] = [];
      }
    })
  );

  const anyRoutes = Object.values(byMode).some((arr) => arr.length > 0);
  return json({
    ok: anyRoutes,
    provider: anyRoutes ? (Object.values(byMode).flat()[0]?.provider ?? 'google_routes_v2') : 'none',
    routesByMode: byMode,
    warnings: Object.keys(warnings).length > 0 ? warnings : undefined
  });
});
