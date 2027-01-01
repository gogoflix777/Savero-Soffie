import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { requireCoupleOrCronAuth } from '../_shared/auth.ts';
import { corsHeaders, jakartaTodayYMD, json } from '../_shared/cors.ts';

const TIX_SEMARANG_CITY_ID = '973818514206887936';
const VIDSRC_HOSTS = ['https://vidsrc.sh', 'https://vidsrc2.ru'];
const MIN_RELEASE_YEAR = 2024;
const MAX_RECENT_PER_TYPE = 24;
const PRUNE_AGE_DAYS = 14;
const MIN_SAFE_PRUNE_COUNT = 5;

interface VidsrcRawItem {
  imdb_id?: string | null;
  tmdb_id?: string | number | null;
  title?: string | null;
  show_title?: string | null;
  quality?: string | null;
  time_added?: string | null;
  season?: string | number | null;
  episode?: string | number | null;
}

interface TixCatalogEntry {
  title: string;
  normTitle: string;
  posterUrl: string | null;
  tixUrl: string;
}

interface RecentRow {
  media_type: 'movie' | 'tv';
  tmdb_id: number;
  imdb_id: string | null;
  title: string;
  original_title: string | null;
  overview: string;
  poster_path: string | null;
  backdrop_path: string | null;
  titled_backdrop_url: string | null;
  logo_url: string | null;
  release_date: string | null;
  release_year: number;
  vote_average: number;
  genre_ids: number[];
  quality_label: string | null;
  latest_season: number | null;
  latest_episode: number | null;
  source_provider: string;
  time_added: string;
  synced_at: string;
}

interface TheatricalRow {
  tmdb_id: number;
  title: string;
  original_title: string | null;
  poster_path: string | null;
  backdrop_path: string | null;
  release_date_id: string | null;
  earliest_digital_date: string | null;
  has_digital_provider: boolean;
  likely_cam: boolean;
  quality_label: string;
  tix_url: string | null;
  tix_title: string | null;
  synced_at: string;
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function decodeHtmlEntities(raw: string): string {
  return raw
    .replace(/&amp;/gi, '&')
    .replace(/&quot;/gi, '"')
    .replace(/&#039;|&apos;/gi, "'")
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&nbsp;/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function normalizeText(raw: string): string {
  return raw
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function appendSemarangCityParam(rawUrl: string): string {
  try {
    const u = new URL(rawUrl);
    if (u.hostname.toLowerCase() === 'app.tix.id') {
      u.searchParams.set('city_id', TIX_SEMARANG_CITY_ID);
      return u.toString();
    }
  } catch {
    // ignore malformed URL
  }
  return rawUrl;
}

function parseTixIdNowShowingHtml(html: string, todayYMD: string): TixCatalogEntry[] {
  const entries: TixCatalogEntry[] = [];
  const seen = new Set<string>();
  const slideRegex = /<li[^>]*class="[^"]*glide__slide[^"]*"[^>]*>([\s\S]*?)<\/li>/gi;
  let match: RegExpExecArray | null;

  while ((match = slideRegex.exec(html)) !== null) {
    const block = match[1];
    const urlMatch = /href="(https:\/\/app\.tix\.id\/movies\/[^"]+)"/i.exec(block);
    if (!urlMatch?.[1]) continue;

    let tixUrl = decodeHtmlEntities(urlMatch[1]).trim();
    if (/\/\d{4}-\d{2}-\d{2}$/.test(tixUrl)) {
      tixUrl = tixUrl.replace(/\/\d{4}-\d{2}-\d{2}$/, `/${todayYMD}`);
    }
    tixUrl = appendSemarangCityParam(tixUrl);

    const imgMatch = /<img[^>]*src="([^"]+)"/i.exec(block);
    const rawPoster = imgMatch?.[1] ? decodeHtmlEntities(imgMatch[1]).trim() : null;
    const posterUrl = rawPoster && rawPoster.startsWith('http') ? rawPoster : null;

    const titleMatches = Array.from(
      block.matchAll(/<a[^>]*href="https:\/\/app\.tix\.id\/movies\/[^"]+"[^>]*>([\s\S]*?)<\/a>/gi)
    );
    let title = '';
    for (const tm of titleMatches) {
      const stripped = decodeHtmlEntities(tm[1].replace(/<[^>]+>/g, ' ').trim());
      if (stripped.length >= 2) {
        title = stripped;
        break;
      }
    }
    if (!title) continue;

    const normTitle = normalizeText(title);
    if (!normTitle || seen.has(normTitle)) continue;
    seen.add(normTitle);
    entries.push({ title, normTitle, posterUrl, tixUrl });
  }

  return entries;
}

async function fetchTixIdCatalog(todayYMD: string): Promise<TixCatalogEntry[]> {
  try {
    const res = await fetch('https://www.tix.id/', {
      headers: {
        'User-Agent':
          'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1',
        Accept: 'text/html,application/xhtml+xml'
      },
      signal: AbortSignal.timeout(7000)
    });
    if (!res.ok) return [];
    const html = await res.text();
    return parseTixIdNowShowingHtml(html, todayYMD);
  } catch {
    return [];
  }
}

function findTixMatch(candidates: Array<string | null | undefined>, catalog: TixCatalogEntry[]): TixCatalogEntry | null {
  if (catalog.length === 0) return null;
  const norms = candidates
    .map((c) => (c ? normalizeText(c) : ''))
    .filter((n) => n.length >= 2);
  if (norms.length === 0) return null;

  // 1. Exact normalized match
  for (const norm of norms) {
    const exact = catalog.find((c) => c.normTitle === norm);
    if (exact) return exact;
  }

  // 2. Clean substring containment for specific titles (>= 5 chars)
  for (const norm of norms) {
    if (norm.length < 5) continue;
    const sub = catalog.find(
      (c) =>
        c.normTitle.length >= 5 &&
        (c.normTitle === norm ||
          c.normTitle.startsWith(`${norm} `) ||
          norm.startsWith(`${c.normTitle} `))
    );
    if (sub) return sub;
  }

  // 3. Strong token overlap (handles "Part 3" vs "Part Three" / subtitle tweaks)
  let best: TixCatalogEntry | null = null;
  let bestScore = 0;
  for (const norm of norms) {
    const tokensA = new Set(norm.split(' ').filter((w) => w.length >= 2));
    if (tokensA.size === 0) continue;
    for (const c of catalog) {
      const tokensB = new Set(c.normTitle.split(' ').filter((w) => w.length >= 2));
      if (tokensB.size === 0) continue;
      let common = 0;
      for (const w of tokensA) {
        if (tokensB.has(w)) common++;
      }
      const denom = Math.max(tokensA.size, tokensB.size);
      const score = common / denom;
      if (common >= 2 && score >= 0.72 && score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
  }
  return best;
}

function parsePositiveInt(val: string | number | null | undefined): number | null {
  if (typeof val === 'number' && Number.isFinite(val) && val > 0) return Math.trunc(val);
  if (typeof val === 'string') {
    const n = Number.parseInt(val.trim(), 10);
    if (Number.isFinite(n) && n > 0) return n;
  }
  return null;
}

function normalizeQualityLabel(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const cleaned = raw.trim();
  if (!cleaned) return null;
  const lower = cleaned.toLowerCase();
  if (
    lower.includes('cam') ||
    lower.includes('hdts') ||
    lower.includes('telesync') ||
    lower === 'ts' ||
    lower === 'tc'
  ) {
    return 'CAM';
  }
  if (lower.includes('2160') || lower.includes('4k')) return '4K';
  if (lower.includes('1080')) return '1080p';
  if (lower.includes('720')) return '720p';
  if (lower === 'hd' || lower.includes('webrip') || lower.includes('web-dl') || lower.includes('bluray')) {
    return 'HD';
  }
  if (lower === 'dvd' || lower.includes('dvd')) return 'DVD';
  if (lower === 'sd' || lower.includes('480')) return 'SD';
  return cleaned.slice(0, 18);
}

function parseTimeAddedIso(raw: string | null | undefined, fallbackIso: string): string {
  if (!raw) return fallbackIso;
  const trimmed = raw.trim();
  if (!trimmed) return fallbackIso;
  // vidsrc format: "2026-12-29 14:22:01" -> treat as UTC ISO
  const normalized = trimmed.includes('T') ? trimmed : `${trimmed.replace(' ', 'T')}Z`;
  const dt = new Date(normalized);
  if (Number.isNaN(dt.getTime())) return fallbackIso;
  return dt.toISOString();
}

function parseYearFromDate(raw: string | null | undefined): number | null {
  if (!raw || raw.length < 4) return null;
  const y = Number.parseInt(raw.slice(0, 4), 10);
  return Number.isFinite(y) && y >= 1900 && y <= 2100 ? y : null;
}

async function fetchVidsrcJson(path: string): Promise<{ host: string; items: VidsrcRawItem[] }> {
  for (const host of VIDSRC_HOSTS) {
    try {
      const res = await fetch(`${host}${path}`, {
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          Accept: 'application/json'
        },
        signal: AbortSignal.timeout(7000)
      });
      if (!res.ok) continue;
      const body = await res.json();
      const items = Array.isArray(body?.result) ? (body.result as VidsrcRawItem[]) : [];
      if (items.length > 0) {
        return { host: host.replace('https://', ''), items };
      }
    } catch {
      // failover to next host
    }
  }
  return { host: 'vidsrc.sh', items: [] };
}

class TmdbClient {
  private readonly key: string;
  private readonly isBearer: boolean;

  constructor(rawKey: string) {
    this.key = rawKey.trim();
    this.isBearer = this.key.length > 60 && this.key.startsWith('eyJ');
  }

  async get<T = Record<string, unknown>>(path: string, params: Record<string, string> = {}): Promise<T | null> {
    try {
      const url = new URL(`https://api.themoviedb.org/3${path}`);
      if (!this.isBearer) {
        url.searchParams.set('api_key', this.key);
      }
      for (const [k, v] of Object.entries(params)) {
        url.searchParams.set(k, v);
      }
      const headers: Record<string, string> = { Accept: 'application/json' };
      if (this.isBearer) {
        headers.Authorization = `Bearer ${this.key}`;
      }
      const res = await fetch(url.toString(), { headers, signal: AbortSignal.timeout(6500) });
      if (!res.ok) return null;
      return (await res.json()) as T;
    } catch {
      return null;
    }
  }
}

async function mapWithConcurrency<T, R>(
  items: T[],
  limit: number,
  worker: (item: T, index: number) => Promise<R>
): Promise<R[]> {
  const results = new Array<R>(items.length);
  let cursor = 0;
  const workers = Array.from({ length: Math.min(limit, items.length) }, async () => {
    while (cursor < items.length) {
      const idx = cursor++;
      results[idx] = await worker(items[idx], idx);
    }
  });
  await Promise.all(workers);
  return results;
}

interface TmdbImageAsset {
  file_path?: string;
  iso_639_1?: string | null;
  aspect_ratio?: number;
  vote_average?: number;
  width?: number;
}

function pickTitledBackdropAndLogo(images: {
  backdrops?: TmdbImageAsset[];
  logos?: TmdbImageAsset[];
} | null | undefined): { titledBackdropUrl: string | null; logoUrl: string | null } {
  const backdrops = images?.backdrops ?? [];
  const logos = images?.logos ?? [];

  const titledPool = backdrops
    .filter((b) => {
      const fp = b.file_path ?? '';
      const lang = (b.iso_639_1 ?? '').toLowerCase();
      return fp.startsWith('/') && (lang === 'en' || lang === 'id') && (b.aspect_ratio ?? 1.77) >= 1.45;
    })
    .sort((a, b) => {
      const langBonusA = a.iso_639_1 === 'en' ? 10 : 5;
      const langBonusB = b.iso_639_1 === 'en' ? 10 : 5;
      return (langBonusB + (b.vote_average ?? 0)) - (langBonusA + (a.vote_average ?? 0));
    });

  const logoPool = logos
    .filter((l) => {
      const fp = l.file_path ?? '';
      const lang = (l.iso_639_1 ?? '').toLowerCase();
      return fp.startsWith('/') && !fp.toLowerCase().endsWith('.svg') && (lang === 'en' || lang === 'id' || lang === '');
    })
    .sort((a, b) => {
      const score = (x: TmdbImageAsset) =>
        (x.iso_639_1 === 'en' ? 20 : x.iso_639_1 === 'id' ? 15 : 5) +
        (x.file_path?.toLowerCase().endsWith('.png') ? 8 : 0) +
        (x.vote_average ?? 0);
      return score(b) - score(a);
    });

  return {
    titledBackdropUrl: titledPool[0]?.file_path
      ? `https://image.tmdb.org/t/p/w780${titledPool[0].file_path}`
      : null,
    logoUrl: logoPool[0]?.file_path
      ? `https://image.tmdb.org/t/p/w500${logoPool[0].file_path}`
      : null
  };
}

interface ReleaseDatesPayload {
  results?: Array<{
    iso_3166_1?: string;
    release_dates?: Array<{
      type?: number;
      release_date?: string;
    }>;
  }>;
}

interface WatchProvidersPayload {
  results?: Record<
    string,
    {
      flatrate?: unknown[];
      rent?: unknown[];
      buy?: unknown[];
    }
  >;
}

function analyzeDigitalAvailability(
  releaseDates: ReleaseDatesPayload | null | undefined,
  watchProviders: WatchProvidersPayload | null | undefined,
  todayYMD: string
): {
  releaseDateId: string | null;
  earliestDigitalDate: string | null;
  hasDigitalRelease: boolean;
  hasDigitalProvider: boolean;
} {
  let releaseDateId: string | null = null;
  let fallbackTheatrical: string | null = null;
  let earliestDigitalDate: string | null = null;

  for (const country of releaseDates?.results ?? []) {
    const cc = (country.iso_3166_1 ?? '').toUpperCase();
    for (const rd of country.release_dates ?? []) {
      const ymd = (rd.release_date ?? '').slice(0, 10);
      if (!/^\d{4}-\d{2}-\d{2}$/.test(ymd)) continue;
      if (rd.type === 3) {
        if (cc === 'ID' && (!releaseDateId || ymd < releaseDateId)) {
          releaseDateId = ymd;
        }
        if (!fallbackTheatrical || ymd < fallbackTheatrical) {
          fallbackTheatrical = ymd;
        }
      } else if (rd.type === 4 || rd.type === 5) {
        if (!earliestDigitalDate || ymd < earliestDigitalDate) {
          earliestDigitalDate = ymd;
        }
      }
    }
  }

  const regions = watchProviders?.results ?? {};
  const checkRegion = (cc: string): boolean => {
    const r = regions[cc];
    if (!r) return false;
    return (
      (Array.isArray(r.flatrate) && r.flatrate.length > 0) ||
      (Array.isArray(r.rent) && r.rent.length > 0) ||
      (Array.isArray(r.buy) && r.buy.length > 0)
    );
  };
  const hasDigitalProvider = checkRegion('ID') || checkRegion('US');
  const hasDigitalRelease = Boolean(earliestDigitalDate && earliestDigitalDate <= todayYMD);

  return {
    releaseDateId: releaseDateId ?? fallbackTheatrical,
    earliestDigitalDate,
    hasDigitalRelease,
    hasDigitalProvider
  };
}

// ============================================================================
// DAILY HOME SHELVES SERVER CACHE (1x/day enriched Trending, 7 Studios, Anime & Seasonal)
// ============================================================================

interface ShelfCatalogItem {
  tmdb_id: number;
  media_type: 'movie' | 'tv' | 'anime';
  title: string;
  overview: string;
  poster_path: string | null;
  backdrop_path: string | null;
  release_year: number | null;
  vote_average: number;
  genre_ids: number[];
  titled_backdrop_url: string | null;
  logo_url: string | null;
  trailer_youtube_key: string | null;
  certification: string | null;
  runtime_minutes: number | null;
  seasons_count: number | null;
  genres: string[];
}

interface TmdbRawDiscoverRow {
  id?: number;
  title?: string;
  name?: string;
  overview?: string;
  poster_path?: string | null;
  backdrop_path?: string | null;
  release_date?: string | null;
  first_air_date?: string | null;
  vote_average?: number;
  genre_ids?: number[];
  original_language?: string;
}

function parseTmdbShelfRows(
  rows: TmdbRawDiscoverRow[] | undefined,
  forcedMediaType: 'movie' | 'tv' | 'anime'
): ShelfCatalogItem[] {
  const out: ShelfCatalogItem[] = [];
  const seen = new Set<number>();
  for (const r of rows ?? []) {
    const id = typeof r?.id === 'number' && r.id > 0 ? Math.trunc(r.id) : 0;
    const title = (r?.title ?? r?.name ?? '').trim();
    if (!id || !title || seen.has(id)) continue;
    seen.add(id);
    const gids = Array.isArray(r.genre_ids)
      ? r.genre_ids.filter((g): g is number => typeof g === 'number')
      : [];
    const mediaType: 'movie' | 'tv' | 'anime' =
      forcedMediaType === 'tv' && gids.includes(16) && (r.original_language ?? '').toLowerCase() === 'ja'
        ? 'anime'
        : forcedMediaType;
    out.push({
      tmdb_id: id,
      media_type: mediaType,
      title,
      overview: (r.overview ?? '').trim(),
      poster_path: r.poster_path ?? null,
      backdrop_path: r.backdrop_path ?? null,
      release_year: parseYearFromDate(r.release_date ?? r.first_air_date),
      vote_average: typeof r.vote_average === 'number' ? Number(r.vote_average.toFixed(1)) : 0,
      genre_ids: gids,
      titled_backdrop_url: null,
      logo_url: null,
      trailer_youtube_key: null,
      certification: null,
      runtime_minutes: null,
      seasons_count: null,
      genres: []
    });
  }
  return out;
}

function detectActiveSeasonFromYmd(ymd: string): { id: string; keyword?: string; genres: string; lang?: string } | null {
  const m = Number.parseInt(ymd.slice(5, 7), 10);
  const d = Number.parseInt(ymd.slice(8, 10), 10);
  if (!Number.isFinite(m) || !Number.isFinite(d)) return null;
  if (m === 12 && d >= 15) return { id: 'christmas', keyword: '207317', genres: '10751|35|14' };
  if (m === 1 && d <= 5) return { id: 'new_year', keyword: '613', genres: '35|12|10751' };
  if (m === 2 && d >= 10 && d <= 16) return { id: 'valentines', keyword: '9840', genres: '10749|18' };
  if (m === 8 && d >= 15 && d <= 19) return { id: 'independence_day', genres: '18|28|36', lang: 'id' };
  if ((m === 10 && d >= 22) || (m === 11 && d <= 2)) return { id: 'halloween', keyword: '3335', genres: '27|53|9648' };
  return null;
}

function pickYoutubeTrailerKey(videos: { results?: Array<{ site?: string; type?: string; key?: string; official?: boolean }> } | null | undefined): string | null {
  const list = (videos?.results ?? []).filter(
    (v) => (v.site ?? '').toLowerCase() === 'youtube' && typeof v.key === 'string' && v.key.trim().length > 0
  );
  if (list.length === 0) return null;
  list.sort((a, b) => {
    const score = (x: { type?: string; official?: boolean }) =>
      ((x.type ?? '').toLowerCase() === 'trailer' ? 20 : (x.type ?? '').toLowerCase() === 'teaser' ? 12 : 4) +
      (x.official ? 8 : 0);
    return score(b) - score(a);
  });
  return list[0].key!.trim();
}

function pickCertification(
  isMovie: boolean,
  releaseDates?: { results?: Array<{ iso_3166_1?: string; release_dates?: Array<{ certification?: string }> }> },
  contentRatings?: { results?: Array<{ iso_3166_1?: string; rating?: string }> }
): string | null {
  const pref = ['ID', 'US', 'GB'];
  if (isMovie) {
    for (const cc of pref) {
      const hit = (releaseDates?.results ?? []).find((r) => (r.iso_3166_1 ?? '').toUpperCase() === cc);
      const cert = (hit?.release_dates ?? []).find((d) => (d.certification ?? '').trim().length > 0)?.certification?.trim();
      if (cert) return cert;
    }
    return null;
  }
  for (const cc of pref) {
    const hit = (contentRatings?.results ?? []).find((r) => (r.iso_3166_1 ?? '').toUpperCase() === cc && (r.rating ?? '').trim().length > 0);
    if (hit?.rating) return hit.rating.trim();
  }
  return null;
}

function interleaveDedup(a: ShelfCatalogItem[], b: ShelfCatalogItem[], limit: number): ShelfCatalogItem[] {
  const out: ShelfCatalogItem[] = [];
  const seen = new Set<string>();
  const maxLen = Math.max(a.length, b.length);
  for (let i = 0; i < maxLen && out.length < limit; i++) {
    for (const src of [a[i], b[i]]) {
      if (!src || out.length >= limit) continue;
      const k = `${src.media_type}:${src.tmdb_id}`;
      if (seen.has(k)) continue;
      seen.add(k);
      out.push(src);
    }
  }
  return out;
}

async function fetchPlatformShelf(tmdb: TmdbClient, platformId: string): Promise<ShelfCatalogItem[]> {
  const tvParamsByPlat: Record<string, { params: Record<string, string>; mt: 'tv' | 'anime' }> = {
    netflix: { params: { with_networks: '213', sort_by: 'popularity.desc', page: '1' }, mt: 'tv' },
    prime: { params: { with_networks: '1024', sort_by: 'popularity.desc', page: '1' }, mt: 'tv' },
    disney: { params: { with_networks: '2739', sort_by: 'popularity.desc', page: '1' }, mt: 'tv' },
    appletv: { params: { with_networks: '2552', sort_by: 'popularity.desc', page: '1' }, mt: 'tv' },
    max: { params: { with_networks: '49|3186', sort_by: 'popularity.desc', page: '1' }, mt: 'tv' },
    crunchyroll: {
      params: { with_genres: '16', with_original_language: 'ja', with_watch_providers: '283', watch_region: 'US', sort_by: 'popularity.desc', page: '1' },
      mt: 'anime'
    },
    viu: {
      params: { with_watch_providers: '158', watch_region: 'ID', without_genres: '16', sort_by: 'popularity.desc', page: '1' },
      mt: 'tv'
    }
  };
  const mvProviderByPlat: Record<string, { providers: string; region: string; extra?: Record<string, string> }> = {
    netflix: { providers: '8', region: 'US' },
    prime: { providers: '9|119', region: 'US' },
    disney: { providers: '337', region: 'US' },
    appletv: { providers: '350', region: 'US' },
    max: { providers: '1899', region: 'US' },
    crunchyroll: { providers: '283', region: 'US', extra: { with_genres: '16', with_original_language: 'ja' } },
    viu: { providers: '158', region: 'ID', extra: { without_genres: '16' } }
  };

  const tvCfg = tvParamsByPlat[platformId] ?? tvParamsByPlat.netflix;
  const mvCfg = mvProviderByPlat[platformId] ?? mvProviderByPlat.netflix;

  const [tvRes, mvRes] = await Promise.all([
    tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/discover/tv', { language: 'en-US', ...tvCfg.params }),
    platformId === 'crunchyroll'
      ? Promise.resolve(null)
      : tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/discover/movie', {
          language: 'en-US',
          with_watch_providers: mvCfg.providers,
          watch_region: mvCfg.region,
          with_watch_monetization_types: 'flatrate',
          sort_by: 'popularity.desc',
          page: '1',
          ...(mvCfg.extra ?? {})
        })
  ]);

  let tvItems = parseTmdbShelfRows(tvRes?.results, tvCfg.mt);
  if (platformId === 'crunchyroll' && tvItems.length < 8) {
    const fb = await tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/discover/tv', {
      language: 'en-US',
      with_genres: '16',
      with_original_language: 'ja',
      sort_by: 'popularity.desc',
      page: '1'
    });
    tvItems = interleaveDedup(tvItems, parseTmdbShelfRows(fb?.results, 'anime'), 14);
  } else if (platformId === 'viu' && tvItems.length < 8) {
    const fb = await tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/discover/tv', {
      language: 'en-US',
      with_original_language: 'ko',
      without_genres: '16',
      sort_by: 'popularity.desc',
      page: '1'
    });
    tvItems = interleaveDedup(tvItems, parseTmdbShelfRows(fb?.results, 'tv'), 14);
  }

  const mvItems = parseTmdbShelfRows(mvRes?.results, 'movie');
  if (platformId === 'crunchyroll') return tvItems.slice(0, 14);
  return interleaveDedup(tvItems, mvItems, 14);
}

async function syncDailyHomeShelves(
  admin: ReturnType<typeof createClient>,
  tmdb: TmdbClient,
  nowIso: string,
  todayYMD: string,
  force: boolean
): Promise<{ skipped: boolean; shelvesSynced: number; uniqueEnriched: number; seasonId: string | null; errors: string[] }> {
  if (!force) {
    const { data: existing } = await admin
      .from('cinema_home_shelves')
      .select('shelf_key, synced_day')
      .eq('shelf_key', 'trending_movies')
      .maybeSingle();
    if (existing && existing.synced_day === todayYMD) {
      return { skipped: true, shelvesSynced: 0, uniqueEnriched: 0, seasonId: null, errors: [] };
    }
  }

  const season = detectActiveSeasonFromYmd(todayYMD);
  const platformIds = ['netflix', 'prime', 'disney', 'appletv', 'max', 'crunchyroll', 'viu'];

  const [trMoviesRes, trTvRes, animeRes, seasonMvRes, seasonTvRes, ...platLists] = await Promise.all([
    tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/trending/movie/week', { language: 'en-US', page: '1' }),
    tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/trending/tv/week', { language: 'en-US', page: '1' }),
    tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/discover/tv', {
      language: 'en-US',
      with_genres: '16',
      with_original_language: 'ja',
      sort_by: 'popularity.desc',
      page: '1'
    }),
    season
      ? tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/discover/movie', {
          language: 'en-US',
          sort_by: 'popularity.desc',
          'vote_count.gte': '50',
          'vote_average.gte': '6.2',
          ...(season.keyword ? { with_keywords: season.keyword } : { with_genres: season.genres }),
          ...(season.lang ? { with_original_language: season.lang } : {}),
          page: '1'
        })
      : Promise.resolve(null),
    season
      ? tmdb.get<{ results?: TmdbRawDiscoverRow[] }>('/discover/tv', {
          language: 'en-US',
          sort_by: 'popularity.desc',
          'vote_count.gte': '35',
          'vote_average.gte': '6.4',
          ...(season.keyword ? { with_keywords: season.keyword } : { with_genres: season.genres }),
          ...(season.lang ? { with_original_language: season.lang } : {}),
          page: '1'
        })
      : Promise.resolve(null),
    ...platformIds.map((pid) => fetchPlatformShelf(tmdb, pid))
  ]);

  const shelves = new Map<string, { seasonId: string | null; items: ShelfCatalogItem[] }>();
  const trMovies = parseTmdbShelfRows(trMoviesRes?.results, 'movie').slice(0, 16);
  const trTv = parseTmdbShelfRows(trTvRes?.results, 'tv').slice(0, 16);
  const anime = parseTmdbShelfRows(animeRes?.results, 'anime').slice(0, 16);

  if (trMovies.length > 0) shelves.set('trending_movies', { seasonId: null, items: trMovies });
  if (trTv.length > 0) shelves.set('trending_tv', { seasonId: null, items: trTv });
  if (anime.length > 0) shelves.set('popular_anime', { seasonId: null, items: anime });

  if (season) {
    const seasItems = interleaveDedup(
      parseTmdbShelfRows(seasonMvRes?.results, 'movie'),
      parseTmdbShelfRows(seasonTvRes?.results, 'tv'),
      14
    );
    if (seasItems.length > 0) {
      shelves.set(`seasonal:${season.id}`, { seasonId: season.id, items: seasItems });
    }
  }

  for (let i = 0; i < platformIds.length; i++) {
    const items = platLists[i] ?? [];
    if (items.length > 0) {
      shelves.set(`platform:${platformIds[i]}`, { seasonId: null, items });
    }
  }

  // Deduplicate ALL unique (endpointKind, tmdb_id) across the 11 shelves so every title is
  // enriched ONCE with images + videos + certification + runtime + genres!
  const uniqueTargets = new Map<string, { isMovie: boolean; tmdbId: number }>();
  for (const { items } of shelves.values()) {
    for (const it of items) {
      const isMovie = it.media_type === 'movie';
      const k = `${isMovie ? 'movie' : 'tv'}:${it.tmdb_id}`;
      if (!uniqueTargets.has(k)) {
        uniqueTargets.set(k, { isMovie, tmdbId: it.tmdb_id });
      }
    }
  }

  interface EnrichedMeta {
    titledBackdropUrl: string | null;
    logoUrl: string | null;
    trailerKey: string | null;
    certification: string | null;
    runtimeMinutes: number | null;
    seasonsCount: number | null;
    genres: string[];
  }
  const enrichedMap = new Map<string, EnrichedMeta>();
  const targetList = Array.from(uniqueTargets.entries());

  await mapWithConcurrency(targetList, 10, async ([k, t]) => {
    const append = t.isMovie ? 'images,videos,release_dates' : 'images,videos,content_ratings';
    const d = await tmdb.get<{
      runtime?: number;
      number_of_seasons?: number;
      genres?: Array<{ name?: string }>;
      images?: { backdrops?: TmdbImageAsset[]; logos?: TmdbImageAsset[] };
      videos?: { results?: Array<{ site?: string; type?: string; key?: string; official?: boolean }> };
      release_dates?: { results?: Array<{ iso_3166_1?: string; release_dates?: Array<{ certification?: string }> }> };
      content_ratings?: { results?: Array<{ iso_3166_1?: string; rating?: string }> };
    }>(`/${t.isMovie ? 'movie' : 'tv'}/${t.tmdbId}`, {
      language: 'en-US',
      append_to_response: append,
      include_image_language: 'en,id,null'
    });
    if (!d) return;
    const assets = pickTitledBackdropAndLogo(d.images);
    enrichedMap.set(k, {
      titledBackdropUrl: assets.titledBackdropUrl,
      logoUrl: assets.logoUrl,
      trailerKey: pickYoutubeTrailerKey(d.videos),
      certification: pickCertification(t.isMovie, d.release_dates, d.content_ratings),
      runtimeMinutes: typeof d.runtime === 'number' && d.runtime > 0 ? Math.trunc(d.runtime) : null,
      seasonsCount: typeof d.number_of_seasons === 'number' && d.number_of_seasons > 0 ? Math.trunc(d.number_of_seasons) : null,
      genres: (d.genres ?? []).map((g) => (g.name ?? '').trim()).filter(Boolean).slice(0, 4)
    });
  });

  const rowsToUpsert: Array<{
    shelf_key: string;
    season_id: string | null;
    items: ShelfCatalogItem[];
    synced_day: string;
    synced_at: string;
  }> = [];

  for (const [shelfKey, { seasonId, items }] of shelves.entries()) {
    const stamped = items.map((it) => {
      const k = `${it.media_type === 'movie' ? 'movie' : 'tv'}:${it.tmdb_id}`;
      const meta = enrichedMap.get(k);
      if (!meta) return it;
      return {
        ...it,
        titled_backdrop_url: meta.titledBackdropUrl,
        logo_url: meta.logoUrl,
        trailer_youtube_key: meta.trailerKey,
        certification: meta.certification,
        runtime_minutes: meta.runtimeMinutes,
        seasons_count: meta.seasonsCount,
        genres: meta.genres
      };
    });
    rowsToUpsert.push({
      shelf_key: shelfKey,
      season_id: seasonId,
      items: stamped,
      synced_day: todayYMD,
      synced_at: nowIso
    });
  }

  const errors: string[] = [];
  if (rowsToUpsert.length > 0) {
    const { error } = await admin
      .from('cinema_home_shelves')
      .upsert(rowsToUpsert, { onConflict: 'shelf_key' });
    if (error) errors.push(`home_shelves upsert: ${error.message}`);

    // Keep table lean: remove any outdated seasonal:* shelf row when holiday changes
    const activeSeasonalKey = season ? `seasonal:${season.id}` : null;
    const { data: oldSeasonals } = await admin
      .from('cinema_home_shelves')
      .select('shelf_key')
      .like('shelf_key', 'seasonal:%');
    if (oldSeasonals) {
      const staleKeys = oldSeasonals
        .map((r) => r.shelf_key)
        .filter((k) => k !== activeSeasonalKey);
      if (staleKeys.length > 0) {
        await admin.from('cinema_home_shelves').delete().in('shelf_key', staleKeys);
      }
    }
  }

  return {
    skipped: false,
    shelvesSynced: rowsToUpsert.length,
    uniqueEnriched: enrichedMap.size,
    seasonId: season?.id ?? null,
    errors
  };
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return json({ ok: false, error: 'Method tidak didukung.' }, 405);
  }

  const auth = await requireCoupleOrCronAuth(request, { allowCron: true });
  if (!auth.ok) return auth.response;

  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')?.trim();
  if (!serviceRoleKey) {
    return json({ ok: false, error: 'SUPABASE_SERVICE_ROLE_KEY tidak tersedia.' }, 500);
  }
  const tmdbKey = (
    Deno.env.get('TMDB_API_KEY') ??
    Deno.env.get('SAVERO_TMDB_API_KEY') ??
    Deno.env.get('VITE_TMDB_API_KEY') ??
    ''
  ).trim();
  if (!tmdbKey) {
    return json({ ok: false, error: 'Secret TMDB_API_KEY belum tersedia di Supabase.' }, 503);
  }

  const admin = createClient(auth.supabaseUrl, serviceRoleKey, { auth: { persistSession: false } });
  const tmdb = new TmdbClient(tmdbKey);
  const nowIso = new Date().toISOString();
  const todayYMD = jakartaTodayYMD();

  let reqMode: 'all' | 'shelves' | 'recent' = 'all';
  let forceShelves = false;
  try {
    const parsed = await request.json();
    if (parsed && typeof parsed === 'object') {
      if (parsed.mode === 'shelves' || parsed.mode === 'recent' || parsed.mode === 'all') {
        reqMode = parsed.mode;
      }
      if (parsed.force === true || parsed.force_shelves === true) {
        forceShelves = true;
      }
    }
  } catch {
    // empty body defaults to 'all'
  }

  // Dedicated fast 1x/day Home Shelves mode (called by daily 05:30 WIB pg_cron or manual force)
  if (reqMode === 'shelves') {
    const shelfRes = await syncDailyHomeShelves(admin, tmdb, nowIso, todayYMD, forceShelves);
    return json({
      ok: shelfRes.errors.length === 0,
      mode: 'shelves',
      syncedAt: nowIso,
      todayYMD,
      ...shelfRes
    });
  }

  // Also ensure today's Home Shelves snapshot exists when running 'all' (no-op if already synced today!)
  const shelfRes =
    reqMode === 'all'
      ? await syncDailyHomeShelves(admin, tmdb, nowIso, todayYMD, forceShelves)
      : { skipped: true, shelvesSynced: 0, uniqueEnriched: 0, seasonId: null, errors: [] };

  // ==========================================================================
  // PHASE A: Fetch Vidsrc Feeds (Sequentially Staggered >= 380ms) + TIX ID Live
  // ==========================================================================
  const tixPromise = fetchTixIdCatalog(todayYMD);

  const moviesP1 = await fetchVidsrcJson('/movies/latest/page-1.json');
  await sleep(380);
  const moviesP2 = await fetchVidsrcJson('/movies/latest/page-2.json');
  await sleep(380);
  const tvP1 = await fetchVidsrcJson('/tvshows/latest/page-1.json');
  await sleep(380);
  const tvP2 = await fetchVidsrcJson('/tvshows/latest/page-2.json');
  await sleep(380);
  const epP1 = await fetchVidsrcJson('/episodes/latest/page-1.json');
  await sleep(380);
  const epP2 = await fetchVidsrcJson('/episodes/latest/page-2.json');

  const tixCatalog = await tixPromise;

  // Build movie quality map from vidsrc (also informs CAM intelligence!)
  const movieQualityByTmdb = new Map<number, string>();
  const movieCandidates = new Map<
    string,
    {
      tmdbId: number | null;
      imdbId: string | null;
      quality: string | null;
      timeAdded: string;
      sourceHost: string;
    }
  >();

  for (const batch of [moviesP1, moviesP2]) {
    for (const item of batch.items) {
      const tmdbId = parsePositiveInt(item.tmdb_id);
      const imdbId = item.imdb_id?.trim() || null;
      if (!tmdbId && !imdbId) continue;
      const key = tmdbId ? `t:${tmdbId}` : `i:${imdbId}`;
      const quality = normalizeQualityLabel(item.quality);
      if (tmdbId && quality && !movieQualityByTmdb.has(tmdbId)) {
        movieQualityByTmdb.set(tmdbId, quality);
      }
      const timeAdded = parseTimeAddedIso(item.time_added, nowIso);
      const existing = movieCandidates.get(key);
      if (!existing || timeAdded > existing.timeAdded) {
        movieCandidates.set(key, {
          tmdbId,
          imdbId,
          quality: quality ?? existing?.quality ?? null,
          timeAdded,
          sourceHost: batch.host
        });
      }
    }
  }

  // Deduplicate latest episodes per show -> highest (season, episode)
  const latestEpByShowKey = new Map<
    string,
    {
      tmdbId: number | null;
      imdbId: string | null;
      season: number;
      episode: number;
      quality: string | null;
      timeAdded: string;
      sourceHost: string;
    }
  >();

  for (const batch of [epP1, epP2]) {
    for (const item of batch.items) {
      const tmdbId = parsePositiveInt(item.tmdb_id);
      const imdbId = item.imdb_id?.trim() || null;
      const season = parsePositiveInt(item.season);
      const episode = parsePositiveInt(item.episode);
      if ((!tmdbId && !imdbId) || !season || !episode) continue;
      const key = tmdbId ? `t:${tmdbId}` : `i:${imdbId}`;
      const timeAdded = parseTimeAddedIso(item.time_added, nowIso);
      const quality = normalizeQualityLabel(item.quality);
      const prev = latestEpByShowKey.get(key);
      const isHigherEp =
        !prev ||
        season > prev.season ||
        (season === prev.season && episode > prev.episode);
      if (isHigherEp) {
        latestEpByShowKey.set(key, {
          tmdbId: tmdbId ?? prev?.tmdbId ?? null,
          imdbId: imdbId ?? prev?.imdbId ?? null,
          season,
          episode,
          quality: quality ?? prev?.quality ?? null,
          timeAdded: prev && prev.timeAdded > timeAdded ? prev.timeAdded : timeAdded,
          sourceHost: batch.host
        });
      }
    }
  }

  // Merge tvshows/latest + episodes/latest into unified recent TV candidates
  const tvCandidates = new Map<
    string,
    {
      tmdbId: number | null;
      imdbId: string | null;
      quality: string | null;
      latestSeason: number | null;
      latestEpisode: number | null;
      timeAdded: string;
      sourceHost: string;
    }
  >();

  for (const batch of [tvP1, tvP2]) {
    for (const item of batch.items) {
      const tmdbId = parsePositiveInt(item.tmdb_id);
      const imdbId = item.imdb_id?.trim() || null;
      if (!tmdbId && !imdbId) continue;
      const key = tmdbId ? `t:${tmdbId}` : `i:${imdbId}`;
      const timeAdded = parseTimeAddedIso(item.time_added, nowIso);
      const epInfo = latestEpByShowKey.get(key) ?? (imdbId ? latestEpByShowKey.get(`i:${imdbId}`) : undefined);
      const existing = tvCandidates.get(key);
      if (!existing || timeAdded > existing.timeAdded) {
        tvCandidates.set(key, {
          tmdbId,
          imdbId,
          quality: normalizeQualityLabel(item.quality) ?? epInfo?.quality ?? existing?.quality ?? null,
          latestSeason: epInfo?.season ?? existing?.latestSeason ?? null,
          latestEpisode: epInfo?.episode ?? existing?.latestEpisode ?? null,
          timeAdded: epInfo && epInfo.timeAdded > timeAdded ? epInfo.timeAdded : timeAdded,
          sourceHost: batch.host
        });
      }
    }
  }

  // Also add shows from episodes/latest that have fresh episode drops
  for (const [key, epInfo] of latestEpByShowKey.entries()) {
    const existing = tvCandidates.get(key);
    if (!existing) {
      tvCandidates.set(key, {
        tmdbId: epInfo.tmdbId,
        imdbId: epInfo.imdbId,
        quality: epInfo.quality,
        latestSeason: epInfo.season,
        latestEpisode: epInfo.episode,
        timeAdded: epInfo.timeAdded,
        sourceHost: epInfo.sourceHost
      });
    } else if (
      !existing.latestSeason ||
      epInfo.season > existing.latestSeason ||
      (epInfo.season === existing.latestSeason && epInfo.episode > (existing.latestEpisode ?? 0))
    ) {
      existing.latestSeason = epInfo.season;
      existing.latestEpisode = epInfo.episode;
      if (epInfo.timeAdded > existing.timeAdded) existing.timeAdded = epInfo.timeAdded;
    }
  }

  // ==========================================================================
  // PHASE B: Enrich Recent Movies & Series via TMDB (Filter release_year >= 2024)
  // ==========================================================================
  const sortedMovieCands = Array.from(movieCandidates.values())
    .sort((a, b) => b.timeAdded.localeCompare(a.timeAdded))
    .slice(0, 60);

  const enrichedMoviesRaw = await mapWithConcurrency(sortedMovieCands, 8, async (cand): Promise<RecentRow | null> => {
    let tmdbId = cand.tmdbId;
    if (!tmdbId && cand.imdbId) {
      const found = await tmdb.get<{ movie_results?: Array<{ id?: number }> }>(`/find/${cand.imdbId}`, {
        external_source: 'imdb_id'
      });
      tmdbId = found?.movie_results?.[0]?.id ?? null;
    }
    if (!tmdbId) return null;

    const detail = await tmdb.get<{
      id?: number;
      title?: string;
      original_title?: string;
      overview?: string;
      poster_path?: string | null;
      backdrop_path?: string | null;
      release_date?: string | null;
      vote_average?: number;
      genres?: Array<{ id?: number }>;
      imdb_id?: string | null;
      images?: { backdrops?: TmdbImageAsset[]; logos?: TmdbImageAsset[] };
    }>(`/movie/${tmdbId}`, {
      language: 'en-US',
      append_to_response: 'images',
      include_image_language: 'en,id,null'
    });
    if (!detail?.id || !detail.title) return null;

    const year = parseYearFromDate(detail.release_date);
    if (!year || year < MIN_RELEASE_YEAR) return null;
    if (!detail.poster_path && !detail.backdrop_path) return null;

    const { titledBackdropUrl, logoUrl } = pickTitledBackdropAndLogo(detail.images);
    const quality = cand.quality ?? movieQualityByTmdb.get(detail.id) ?? null;

    return {
      media_type: 'movie',
      tmdb_id: detail.id,
      imdb_id: detail.imdb_id ?? cand.imdbId,
      title: detail.title.trim(),
      original_title: detail.original_title?.trim() || null,
      overview: (detail.overview ?? '').trim(),
      poster_path: detail.poster_path ?? null,
      backdrop_path: detail.backdrop_path ?? null,
      titled_backdrop_url: titledBackdropUrl,
      logo_url: logoUrl,
      release_date: detail.release_date ?? null,
      release_year: year,
      vote_average: Number(detail.vote_average ?? 0),
      genre_ids: (detail.genres ?? [])
        .map((g) => g.id)
        .filter((id): id is number => typeof id === 'number'),
      quality_label: quality,
      latest_season: null,
      latest_episode: null,
      source_provider: cand.sourceHost,
      time_added: cand.timeAdded,
      synced_at: nowIso
    };
  });

  const freshMovies = Array.from(
    new Map(
      enrichedMoviesRaw
        .filter((r): r is RecentRow => r !== null)
        .map((r) => [r.tmdb_id, r])
    ).values()
  )
    .sort((a, b) => b.time_added.localeCompare(a.time_added))
    .slice(0, MAX_RECENT_PER_TYPE);

  const sortedTvCands = Array.from(tvCandidates.values())
    .sort((a, b) => b.timeAdded.localeCompare(a.timeAdded))
    .slice(0, 65);

  const enrichedTvRaw = await mapWithConcurrency(sortedTvCands, 8, async (cand): Promise<RecentRow | null> => {
    let tmdbId = cand.tmdbId;
    if (!tmdbId && cand.imdbId) {
      const found = await tmdb.get<{ tv_results?: Array<{ id?: number }> }>(`/find/${cand.imdbId}`, {
        external_source: 'imdb_id'
      });
      tmdbId = found?.tv_results?.[0]?.id ?? null;
    }
    if (!tmdbId) return null;

    const detail = await tmdb.get<{
      id?: number;
      name?: string;
      original_name?: string;
      overview?: string;
      poster_path?: string | null;
      backdrop_path?: string | null;
      first_air_date?: string | null;
      last_air_date?: string | null;
      vote_average?: number;
      genres?: Array<{ id?: number }>;
      last_episode_to_air?: { season_number?: number; episode_number?: number } | null;
      external_ids?: { imdb_id?: string | null };
      images?: { backdrops?: TmdbImageAsset[]; logos?: TmdbImageAsset[] };
    }>(`/tv/${tmdbId}`, {
      language: 'en-US',
      append_to_response: 'images,external_ids',
      include_image_language: 'en,id,null'
    });
    if (!detail?.id || !detail.name) return null;

    // For series, accept if first_air_date >= 2024 OR active modern season (last_air_date >= 2024)
    const firstYear = parseYearFromDate(detail.first_air_date);
    const lastYear = parseYearFromDate(detail.last_air_date);
    const effectiveYear = Math.max(firstYear ?? 0, lastYear ?? 0);
    if (effectiveYear < MIN_RELEASE_YEAR) return null;
    if (!detail.poster_path && !detail.backdrop_path) return null;

    const { titledBackdropUrl, logoUrl } = pickTitledBackdropAndLogo(detail.images);
    const latestSeason =
      cand.latestSeason ??
      (detail.last_episode_to_air?.season_number && detail.last_episode_to_air.season_number >= 1
        ? detail.last_episode_to_air.season_number
        : null);
    const latestEpisode =
      cand.latestEpisode ??
      (detail.last_episode_to_air?.episode_number && detail.last_episode_to_air.episode_number >= 1
        ? detail.last_episode_to_air.episode_number
        : null);

    return {
      media_type: 'tv',
      tmdb_id: detail.id,
      imdb_id: detail.external_ids?.imdb_id ?? cand.imdbId,
      title: detail.name.trim(),
      original_title: detail.original_name?.trim() || null,
      overview: (detail.overview ?? '').trim(),
      poster_path: detail.poster_path ?? null,
      backdrop_path: detail.backdrop_path ?? null,
      titled_backdrop_url: titledBackdropUrl,
      logo_url: logoUrl,
      release_date: detail.last_air_date ?? detail.first_air_date ?? null,
      release_year: effectiveYear,
      vote_average: Number(detail.vote_average ?? 0),
      genre_ids: (detail.genres ?? [])
        .map((g) => g.id)
        .filter((id): id is number => typeof id === 'number'),
      quality_label: cand.quality,
      latest_season: latestSeason,
      latest_episode: latestEpisode,
      source_provider: cand.sourceHost,
      time_added: cand.timeAdded,
      synced_at: nowIso
    };
  });

  const freshTv = Array.from(
    new Map(
      enrichedTvRaw
        .filter((r): r is RecentRow => r !== null)
        .map((r) => [r.tmdb_id, r])
    ).values()
  )
    .sort((a, b) => b.time_added.localeCompare(a.time_added))
    .slice(0, MAX_RECENT_PER_TYPE);

  // ==========================================================================
  // PHASE C: Indonesian Theatrical + TIX ID Deep Links + CAM Intelligence
  // ==========================================================================
  const [nowPlayingP1, nowPlayingP2] = await Promise.all([
    tmdb.get<{
      results?: Array<{
        id: number;
        title?: string;
        original_title?: string;
        poster_path?: string | null;
        backdrop_path?: string | null;
        release_date?: string | null;
      }>;
    }>('/movie/now_playing', { region: 'ID', language: 'en-US', page: '1' }),
    tmdb.get<{
      results?: Array<{
        id: number;
        title?: string;
        original_title?: string;
        poster_path?: string | null;
        backdrop_path?: string | null;
        release_date?: string | null;
      }>;
    }>('/movie/now_playing', { region: 'ID', language: 'en-US', page: '2' })
  ]);

  const theatricalMap = new Map<
    number,
    {
      tmdbId: number;
      title: string;
      originalTitle: string | null;
      posterPath: string | null;
      backdropPath: string | null;
      tixMatch: TixCatalogEntry | null;
    }
  >();

  const matchedTixNorms = new Set<string>();
  for (const item of [...(nowPlayingP1?.results ?? []), ...(nowPlayingP2?.results ?? [])]) {
    if (!item?.id || !item.title || theatricalMap.has(item.id)) continue;
    const tixMatch = findTixMatch([item.original_title, item.title], tixCatalog);
    if (tixMatch) matchedTixNorms.add(tixMatch.normTitle);
    theatricalMap.set(item.id, {
      tmdbId: item.id,
      title: item.title.trim(),
      originalTitle: item.original_title?.trim() || null,
      posterPath: item.poster_path ?? null,
      backdropPath: item.backdrop_path ?? null,
      tixMatch
    });
  }

  // Also resolve top unmatched TIX ID movies (especially Indonesian theatrical films) via TMDB search
  const unmatchedTix = tixCatalog.filter((c) => !matchedTixNorms.has(c.normTitle)).slice(0, 18);
  await mapWithConcurrency(unmatchedTix, 6, async (tix) => {
    const searchRes = await tmdb.get<{
      results?: Array<{
        id: number;
        title?: string;
        original_title?: string;
        poster_path?: string | null;
        backdrop_path?: string | null;
        release_date?: string | null;
      }>;
    }>('/search/movie', {
      query: tix.title,
      language: 'en-US',
      include_adult: 'false'
    });
    const best = (searchRes?.results ?? []).find((r) => {
      const y = parseYearFromDate(r.release_date);
      if (y && y < 2024) return false;
      return findTixMatch([r.original_title, r.title], [tix]) !== null;
    });
    if (best && !theatricalMap.has(best.id)) {
      theatricalMap.set(best.id, {
        tmdbId: best.id,
        title: (best.title ?? tix.title).trim(),
        originalTitle: best.original_title?.trim() || null,
        posterPath: best.poster_path ?? null,
        backdropPath: best.backdrop_path ?? null,
        tixMatch: tix
      });
    }
  });

  // Prioritize movies that matched live TIX ID first, then TMDB now_playing?region=ID
  const theatricalCandidates = Array.from(theatricalMap.values())
    .sort((a, b) => Number(Boolean(b.tixMatch)) - Number(Boolean(a.tixMatch)))
    .slice(0, 48);

  const theatricalRowsRaw = await mapWithConcurrency(theatricalCandidates, 6, async (cand): Promise<TheatricalRow | null> => {
    const detail = await tmdb.get<{
      id?: number;
      title?: string;
      original_title?: string;
      poster_path?: string | null;
      backdrop_path?: string | null;
      release_dates?: ReleaseDatesPayload;
      'watch/providers'?: WatchProvidersPayload;
    }>(`/movie/${cand.tmdbId}`, {
      language: 'en-US',
      append_to_response: 'release_dates,watch/providers'
    });

    const avail = analyzeDigitalAvailability(detail?.release_dates, detail?.['watch/providers'], todayYMD);
    const vidsrcQual = movieQualityByTmdb.get(cand.tmdbId) ?? null;

    let likelyCam: boolean;
    let qualityLabel: string;
    if (vidsrcQual === 'CAM') {
      likelyCam = true;
      qualityLabel = 'CAM';
    } else if (avail.hasDigitalRelease || avail.hasDigitalProvider) {
      likelyCam = false;
      qualityLabel = vidsrcQual ?? 'HD';
    } else {
      likelyCam = true;
      qualityLabel = 'Kemungkinan CAM';
    }

    return {
      tmdb_id: cand.tmdbId,
      title: (detail?.title ?? cand.title).trim(),
      original_title: (detail?.original_title ?? cand.originalTitle)?.trim() || null,
      poster_path: detail?.poster_path ?? cand.posterPath,
      backdrop_path: detail?.backdrop_path ?? cand.backdropPath,
      release_date_id: avail.releaseDateId,
      earliest_digital_date: avail.earliestDigitalDate,
      has_digital_provider: avail.hasDigitalProvider,
      likely_cam: likelyCam,
      quality_label: qualityLabel,
      tix_url: cand.tixMatch?.tixUrl ?? null,
      tix_title: cand.tixMatch?.title ?? null,
      synced_at: nowIso
    };
  });

  const theatricalRows = theatricalRowsRaw.filter((r): r is TheatricalRow => r !== null);

  // ==========================================================================
  // PHASE D: Upsert + Safe Ring-Buffer Prune (never prune on empty upstream!)
  // ==========================================================================
  const errors: string[] = [];
  let prunedMovies = 0;
  let prunedTv = 0;
  let prunedTheatrical = 0;

  const pruneCutoffIso = new Date(Date.now() - PRUNE_AGE_DAYS * 86_400_000).toISOString();

  if (freshMovies.length > 0) {
    const { error } = await admin
      .from('cinema_recently_added')
      .upsert(freshMovies, { onConflict: 'media_type,tmdb_id' });
    if (error) errors.push(`movies upsert: ${error.message}`);

    if (!error && freshMovies.length >= MIN_SAFE_PRUNE_COUNT) {
      const { data: existingMovies } = await admin
        .from('cinema_recently_added')
        .select('id, time_added')
        .eq('media_type', 'movie')
        .order('time_added', { ascending: false })
        .order('synced_at', { ascending: false });

      if (existingMovies && existingMovies.length > 0) {
        const dropIds = existingMovies
          .filter((row, idx) => idx >= MAX_RECENT_PER_TYPE || row.time_added < pruneCutoffIso)
          .map((row) => row.id);
        if (dropIds.length > 0) {
          const { error: delErr } = await admin
            .from('cinema_recently_added')
            .delete()
            .in('id', dropIds);
          if (delErr) errors.push(`movies prune: ${delErr.message}`);
          else prunedMovies = dropIds.length;
        }
      }
    }
  }

  if (freshTv.length > 0) {
    const { error } = await admin
      .from('cinema_recently_added')
      .upsert(freshTv, { onConflict: 'media_type,tmdb_id' });
    if (error) errors.push(`tv upsert: ${error.message}`);

    if (!error && freshTv.length >= MIN_SAFE_PRUNE_COUNT) {
      const { data: existingTv } = await admin
        .from('cinema_recently_added')
        .select('id, time_added')
        .eq('media_type', 'tv')
        .order('time_added', { ascending: false })
        .order('synced_at', { ascending: false });

      if (existingTv && existingTv.length > 0) {
        const dropIds = existingTv
          .filter((row, idx) => idx >= MAX_RECENT_PER_TYPE || row.time_added < pruneCutoffIso)
          .map((row) => row.id);
        if (dropIds.length > 0) {
          const { error: delErr } = await admin
            .from('cinema_recently_added')
            .delete()
            .in('id', dropIds);
          if (delErr) errors.push(`tv prune: ${delErr.message}`);
          else prunedTv = dropIds.length;
        }
      }
    }
  }

  if (theatricalRows.length > 0) {
    const { error } = await admin
      .from('cinema_theatrical_id')
      .upsert(theatricalRows, { onConflict: 'tmdb_id' });
    if (error) errors.push(`theatrical upsert: ${error.message}`);

    if (!error && theatricalRows.length >= MIN_SAFE_PRUNE_COUNT) {
      const keepIds = new Set(theatricalRows.map((r) => r.tmdb_id));
      const staleCutoffIso = new Date(Date.now() - 2 * 86_400_000).toISOString();
      const { data: existingTheatrical } = await admin
        .from('cinema_theatrical_id')
        .select('tmdb_id, synced_at');
      if (existingTheatrical) {
        const staleIds = existingTheatrical
          .filter((r) => !keepIds.has(r.tmdb_id) && r.synced_at < staleCutoffIso)
          .map((r) => r.tmdb_id);
        if (staleIds.length > 0) {
          const { error: delErr } = await admin
            .from('cinema_theatrical_id')
            .delete()
            .in('tmdb_id', staleIds);
          if (delErr) errors.push(`theatrical prune: ${delErr.message}`);
          else prunedTheatrical = staleIds.length;
        }
      }
    }
  }

  return json({
    ok: errors.length === 0 && shelfRes.errors.length === 0,
    mode: reqMode,
    syncedAt: nowIso,
    todayYMD,
    homeShelves: shelfRes,
    tixCatalogCount: tixCatalog.length,
    recentMoviesSynced: freshMovies.length,
    recentTvSynced: freshTv.length,
    theatricalSynced: theatricalRows.length,
    theatricalWithTixLink: theatricalRows.filter((r) => Boolean(r.tix_url)).length,
    theatricalLikelyCam: theatricalRows.filter((r) => r.likely_cam).length,
    pruned: { movies: prunedMovies, tv: prunedTv, theatrical: prunedTheatrical },
    errors: [...shelfRes.errors, ...errors]
  });
});
