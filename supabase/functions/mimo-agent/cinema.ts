import type { ChatRichCard, CinemaCardMovie, CinemaTheaterShowtime } from './types.ts';

interface SemarangTheater {
  id: string;
  name: string;
  shortName: string;
  url: string;
  aliases: string[];
  priority: number;
}

const TIX_SEMARANG_CITY_ID = '973818514206887936';
const TIX_UNIVERSAL_APP_URL = 'https://s.tix.id/AiBi';
const TIX_WEB_HOME_URL = `https://app.tix.id/home?city_id=${TIX_SEMARANG_CITY_ID}`;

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

interface TixCatalogEntry {
  title: string;
  normTitle: string;
  posterUrl: string | null;
  tixUrl: string;
}

const SEMARANG_THEATERS: SemarangTheater[] = [
  {
    id: 'dp-mall-xxi',
    name: 'DP Mall XXI',
    shortName: 'DP Mall XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/dp-mall-xxi-semarang.html',
    aliases: ['dp mall', 'dpmall', 'dp', 'pemuda'],
    priority: 1
  },
  {
    id: 'paragon-xxi',
    name: 'Paragon XXI',
    shortName: 'Paragon XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/paragon-xxi-semarang.html',
    aliases: ['paragon', 'pollux', 'mall paragon'],
    priority: 1
  },
  {
    id: 'queen-city-xxi',
    name: 'Queen City Mall XXI',
    shortName: 'Queen City XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/queen-city-mall-xxi-semarang.html',
    aliases: ['queen city', 'queencity', 'queen', 'qc'],
    priority: 1
  },
  {
    id: 'tentrem-xxi',
    name: 'Tentrem Mall XXI',
    shortName: 'Tentrem XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/tentrem-mall-xxi-semarang.html',
    aliases: ['tentrem', 'gajahmada'],
    priority: 1
  },
  {
    id: 'the-park-xxi',
    name: 'The Park Semarang XXI',
    shortName: 'The Park XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/the-park-semarang-xxi-semarang.html',
    aliases: ['the park', 'thepark', 'park', 'madukoro'],
    priority: 1
  },
  {
    id: 'java-cinepolis',
    name: 'Cinepolis Java Supermall',
    shortName: 'Java Cinepolis',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/cinemaxx-java-supermall-semarang-semarang.html',
    aliases: ['java', 'java mall', 'java supermall', 'cinepolis', 'cinemaxx'],
    priority: 2
  },
  {
    id: '23-semarang-xxi',
    name: '23 Semarang XXI',
    shortName: '23 Semarang XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/23-semarang-xxi-semarang.html',
    aliases: ['23 semarang', '23 mall', 'pojc', 'pearl of java', 'anjasmoro', '23'],
    priority: 1
  },
  {
    id: 'uptown-bsb-xxi',
    name: 'Uptown Mall BSB City XXI',
    shortName: 'Uptown BSB XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/uptown-mall-bsb-city-xxi-semarang.html',
    aliases: ['uptown', 'bsb', 'bsb city', 'mijen', 'uptown mall'],
    priority: 1
  },
  {
    id: 'transmart-setiabudi-xxi',
    name: 'Transmart Setiabudi XXI',
    shortName: 'Transmart Setiabudi',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/transmart-setiabudi-xxi-semarang.html',
    aliases: ['setiabudi', 'srondol', 'banyumanik', 'tembalang', 'transmart setiabudi'],
    priority: 2
  },
  {
    id: 'transmart-majapahit-xxi',
    name: 'Transmart Majapahit XXI',
    shortName: 'Transmart Majapahit',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/transmart-majapahit-xxi-semarang.html',
    aliases: ['majapahit', 'transmart majapahit', 'pedurungan'],
    priority: 2
  },
  {
    id: 'citra-xxi',
    name: 'Citra XXI',
    shortName: 'Citra XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/citra-xxi-semarang.html',
    aliases: ['citra', 'cl', 'ciputra', 'citraland', 'simpang lima'],
    priority: 2
  },
  {
    id: 'central-city-xxi',
    name: 'Central City XXI',
    shortName: 'Central City XXI',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/central-city-xxi-semarang.html',
    aliases: ['central city', 'central', 'penggaron'],
    priority: 3
  },
  {
    id: 'nsc-mangkang',
    name: 'NSC Mangkang',
    shortName: 'NSC Mangkang',
    url: 'https://jadwalnonton.com/bioskop/di-semarang/nsc-mangkang-semarang.html',
    aliases: ['nsc', 'mangkang'],
    priority: 3
  }
];

export interface ParsedCinemaMovie {
  title: string;
  posterUrl: string | null;
  tixUrl: string | null;
  rating: string | null;
  genreDuration: string | null;
  price: string | null;
  showtimesByTheater: CinemaTheaterShowtime[];
  details: string;
  inWatchlist: boolean;
}

export interface CinemaShowtimeResult {
  ok: boolean;
  date: string;
  theaterFilter: string | null;
  movieFilter: string | null;
  sourceUrl: string;
  sourceLabel: string;
  theatersChecked: string[];
  movies: ParsedCinemaMovie[];
  matchedWatchlist: ParsedCinemaMovie[];
  card: ChatRichCard;
  summaryText: string;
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

interface RawStudioGroup {
  studio: string | null; // e.g. "Reguler 2D", "IMAX 2D", "Premiere 2D", "3D"
  price: string | null;
  times: string[];
}

interface RawTheaterItem {
  title: string;
  posterUrl: string | null;
  rating: string | null;
  genreDuration: string | null;
  price: string | null;
  groups: RawStudioGroup[];
}

function normalizeImageUrl(raw: string | null | undefined, baseHost: string): string | null {
  if (!raw) return null;
  const trimmed = decodeHtmlEntities(raw).trim();
  if (!trimmed) return null;
  if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) return trimmed;
  if (trimmed.startsWith('//')) return `https:${trimmed}`;
  if (trimmed.startsWith('/')) return `${baseHost}${trimmed}`;
  return null;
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

    // Ensure the date suffix matches todayYMD and ALWAYS lock city_id to Semarang (973818514206887936)
    let tixUrl = decodeHtmlEntities(urlMatch[1]).trim();
    if (/\/\d{4}-\d{2}-\d{2}$/.test(tixUrl)) {
      tixUrl = tixUrl.replace(/\/\d{4}-\d{2}-\d{2}$/, `/${todayYMD}`);
    }
    tixUrl = appendSemarangCityParam(tixUrl);

    const imgMatch = /<img[^>]*src="([^"]+)"/i.exec(block);
    const posterUrl = normalizeImageUrl(imgMatch?.[1], 'https://asset.tix.id');

    // Second anchor carries the movie title text
    const titleMatches = Array.from(block.matchAll(/<a[^>]*href="https:\/\/app\.tix\.id\/movies\/[^"]+"[^>]*>([\s\S]*?)<\/a>/gi));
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

async function fetchTixIdNowShowingCatalog(todayYMD: string): Promise<TixCatalogEntry[]> {
  try {
    const res = await fetch('https://www.tix.id/', {
      headers: {
        'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1',
        Accept: 'text/html,application/xhtml+xml'
      },
      signal: AbortSignal.timeout(5500)
    });
    if (!res.ok) return [];
    const html = await res.text();
    return parseTixIdNowShowingHtml(html, todayYMD);
  } catch {
    return [];
  }
}

function findTixMatch(title: string, catalog: TixCatalogEntry[]): TixCatalogEntry | null {
  const norm = normalizeText(title);
  if (norm.length < 2 || catalog.length === 0) return null;

  // 1. Exact normalized match
  const exact = catalog.find((c) => c.normTitle === norm);
  if (exact) return exact;

  // 2. Clean substring containment for sufficiently specific titles
  if (norm.length >= 4) {
    const sub = catalog.find(
      (c) => (c.normTitle.length >= 4 && (c.normTitle.includes(norm) || norm.includes(c.normTitle)))
    );
    if (sub) return sub;
  }

  // 3. Token overlap fallback (handles punctuation/subtitle differences like "Part 3" vs "Part Three")
  const tokensA = new Set(norm.split(' ').filter((w) => w.length >= 2));
  if (tokensA.size === 0) return null;
  let best: TixCatalogEntry | null = null;
  let bestScore = 0;
  for (const c of catalog) {
    const tokensB = new Set(c.normTitle.split(' ').filter((w) => w.length >= 2));
    if (tokensB.size === 0) continue;
    let common = 0;
    for (const w of tokensA) {
      if (tokensB.has(w)) common++;
    }
    const ratio = common / Math.min(tokensA.size, tokensB.size);
    if (ratio >= 0.7 && ratio > bestScore) {
      bestScore = ratio;
      best = c;
    }
  }
  return best;
}

function parseJadwalNontonTheaterHtml(html: string): RawTheaterItem[] {
  const items: RawTheaterItem[] = [];
  const blocks = html.split(/<div class="item">/i).slice(1);

  for (const block of blocks) {
    const titleMatch = /<h2>\s*<a[^>]*>([^<]+)<\/a>(?:\s*<span[^>]*class="[^"]*rating[^"]*"[^>]*>([^<]+)<\/span>)?/i.exec(block);
    if (!titleMatch?.[1]) continue;

    const title = decodeHtmlEntities(titleMatch[1]);
    if (title.length < 2) continue;
    const rating = titleMatch[2] ? decodeHtmlEntities(titleMatch[2]) : null;

    const posterMatch = /<img[^>]*class="[^"]*poster[^"]*"[^>]*src="([^"]+)"/i.exec(block)
      ?? /<img[^>]*src="([^"]+)"[^>]*class="[^"]*poster[^"]*"/i.exec(block);
    const posterUrl = normalizeImageUrl(posterMatch?.[1], 'https://www.jadwalnonton.com');

    const genreMatch = /<\/h2>\s*<p>([^<]+)<\/p>/i.exec(block);
    const genreDuration = genreMatch?.[1] ? decodeHtmlEntities(genreMatch[1]) : null;

    // Parse each studio group (`<span class="showgroup">...</span><span class="htm">...</span><ul class="usch">...</ul>`)
    // so IMAX 2D, Premiere 2D, 3D, and Reguler 2D stay cleanly separated with their own prices!
    const groups: RawStudioGroup[] = [];
    const groupRegex = /(?:<span[^>]*class="[^"]*showgroup[^"]*"[^>]*>([^<]+)<\/span>\s*)?(?:<span[^>]*class="[^"]*htm[^"]*"[^>]*>[\s\S]*?(Rp\s?[\d.,]+)[\s\S]*?<\/span>\s*)?<ul[^>]*class="[^"]*usch[^"]*"[^>]*>([\s\S]*?)<\/ul>/gi;
    let gm: RegExpExecArray | null;
    while ((gm = groupRegex.exec(block)) !== null) {
      const studio = gm[1] ? decodeHtmlEntities(gm[1]) : null;
      const gPrice = gm[2] ? decodeHtmlEntities(gm[2]) : null;
      const ulHtml = gm[3] ?? '';
      const gTimes: string[] = [];
      const seenTime = new Set<string>();
      for (const li of ulHtml.matchAll(/<li[^>]*>\s*([0-2]\d:[0-5]\d)\s*<\/li>/gi)) {
        const t = li[1].trim();
        if (!seenTime.has(t)) {
          seenTime.add(t);
          gTimes.push(t);
        }
      }
      if (gTimes.length > 0) {
        groups.push({ studio, price: gPrice, times: gTimes });
      }
    }

    if (groups.length === 0) continue;
    const price = groups.find((g) => g.price)?.price ?? null;
    items.push({ title, posterUrl, rating, genreDuration, price, groups });
  }

  return items;
}

async function fetchOneTheater(theater: SemarangTheater): Promise<{ theater: SemarangTheater; items: RawTheaterItem[] }> {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const res = await fetch(theater.url, {
        headers: {
          'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1',
          Accept: 'text/html,application/xhtml+xml'
        },
        signal: AbortSignal.timeout(attempt === 0 ? 6500 : 8000)
      });
      if (!res.ok) {
        if (attempt === 0) continue;
        return { theater, items: [] };
      }
      const html = await res.text();
      const parsed = parseJadwalNontonTheaterHtml(html);
      if (parsed.length > 0 || attempt === 1) {
        return { theater, items: parsed };
      }
    } catch {
      if (attempt === 1) return { theater, items: [] };
    }
  }
  return { theater, items: [] };
}

async function fetchTheatersBatched(targets: SemarangTheater[], batchSize = 5): Promise<Array<{ theater: SemarangTheater; items: RawTheaterItem[] }>> {
  const results: Array<{ theater: SemarangTheater; items: RawTheaterItem[] }> = [];
  for (let i = 0; i < targets.length; i += batchSize) {
    const chunk = targets.slice(i, i + batchSize);
    const chunkRes = await Promise.all(chunk.map(fetchOneTheater));
    results.push(...chunkRes);
  }
  return results;
}

export async function fetchSemarangCinemaShowtimes(options: {
  todayYMD: string;
  query?: string;
  watchlistTitles?: string[];
}): Promise<CinemaShowtimeResult> {
  const safeTodayYMD = (options.todayYMD ?? '').trim() || new Date(Date.now() + 7 * 3600_000).toISOString().slice(0, 10);
  const rawQuery = (options.query ?? '').trim();
  const normQuery = normalizeText(rawQuery);
  const watchlistNorms = (options.watchlistTitles ?? [])
    .map((t) => normalizeText(t))
    .filter((t) => t.length >= 3);

  const matchesWatchlist = (title: string): boolean => {
    const normT = normalizeText(title);
    if (normT.length < 3) return false;
    return watchlistNorms.some((w) => {
      if (normT === w) return true;
      if (w.length >= 5 && normT.includes(w)) return true;
      if (normT.length >= 5 && w.includes(normT)) return true;
      return false;
    });
  };

  // Detect if user asked for a specific Semarang mall/theater
  const matchedTheaters = normQuery
    ? SEMARANG_THEATERS.filter((t) =>
        t.aliases.some((alias) => normQuery.includes(normalizeText(alias))) ||
        normQuery.includes(normalizeText(t.shortName))
      )
    : [];

  // Strip matched theater words to see if user ALSO filtered a specific movie title
  let movieQuery = normQuery;
  for (const t of matchedTheaters) {
    for (const a of t.aliases) {
      movieQuery = movieQuery.replace(new RegExp(`\\b${normalizeText(a)}\\b`, 'g'), ' ');
    }
  }
  movieQuery = movieQuery
    .replace(/\b(jadwal|bioskop|film|nonton|tayang|hari|ini|semarang|xxi|cgv|cinepolis|di|mall|mal|yang|apa|aja|dong|cek)\b/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();

  // Query ALL 13 Semarang cinema pages (covering all 16 TIX ID Semarang studios incl. IMAX & Premiere) in polite batches with retry
  const targets: SemarangTheater[] = matchedTheaters.length > 0
    ? matchedTheaters.slice(0, 4)
    : SEMARANG_THEATERS;

  const [fetched, tixCatalog] = await Promise.all([
    fetchTheatersBatched(targets, 5),
    fetchTixIdNowShowingCatalog(safeTodayYMD)
  ]);
  const theatersChecked = fetched.filter((f) => f.items.length > 0).map((f) => f.theater.shortName);

  const formatTheaterStudioLabel = (theaterShort: string, studio: string | null): string => {
    if (!studio) return theaterShort;
    const norm = studio.toLowerCase();
    // Only append studio suffix for special/distinct formats (IMAX, Premiere, 3D, VIP, Macro, Junior, Luxe)
    if (norm.includes('imax') || norm.includes('premiere') || norm.includes('3d') || norm.includes('vip') || norm.includes('macro') || norm.includes('luxe') || norm.includes('junior')) {
      return `${theaterShort} · ${studio}`;
    }
    return theaterShort;
  };

  // Merge by movie title across ALL 13 Semarang theaters + studio types
  const merged = new Map<string, ParsedCinemaMovie>();
  for (const { theater, items } of fetched) {
    for (const item of items) {
      const key = normalizeText(item.title);
      const studioEntries: CinemaTheaterShowtime[] = item.groups.map((g) => ({
        theater: formatTheaterStudioLabel(theater.shortName, g.studio),
        times: g.times,
        price: g.price
      }));

      const existing = merged.get(key);
      if (existing) {
        for (const entry of studioEntries) {
          if (!existing.showtimesByTheater.some((s) => s.theater === entry.theater)) {
            existing.showtimesByTheater.push(entry);
          }
        }
        if (!existing.price && item.price) existing.price = item.price;
        if (!existing.posterUrl && item.posterUrl) existing.posterUrl = item.posterUrl;
      } else {
        const tixMatch = findTixMatch(item.title, tixCatalog);
        merged.set(key, {
          title: item.title,
          posterUrl: tixMatch?.posterUrl ?? item.posterUrl ?? null,
          tixUrl: tixMatch?.tixUrl ?? TIX_WEB_HOME_URL,
          rating: item.rating,
          genreDuration: item.genreDuration,
          price: item.price,
          showtimesByTheater: studioEntries,
          details: '',
          inWatchlist: matchesWatchlist(item.title)
        });
      }
    }
  }

  // Sort each movie's Semarang studios alphabetically so every mall is easy to scan
  for (const movie of merged.values()) {
    movie.showtimesByTheater.sort((a, b) => a.theater.localeCompare(b.theater, 'id'));
  }

  const singleTheaterMode = matchedTheaters.length === 1;
  const activeMovieFilter = movieQuery.length >= 2 ? movieQuery : null;

  let movies = Array.from(merged.values());

  // Also include TIX ID Pre-Sale / Now Showing titles not yet listed on today's JadwalNonton schedule
  if (!singleTheaterMode && tixCatalog.length > 0) {
    const existingKeys = new Set(Array.from(merged.keys()));
    for (const c of tixCatalog) {
      if (existingKeys.has(c.normTitle)) continue;
      // Avoid duplicates when a slight title variant already matched via findTixMatch
      const alreadyMatched = movies.some((m) => m.tixUrl && m.tixUrl === c.tixUrl);
      if (alreadyMatched) continue;
      movies.push({
        title: c.title,
        posterUrl: c.posterUrl,
        tixUrl: c.tixUrl,
        rating: null,
        genreDuration: 'Pre-Sale / TIX ID Semarang',
        price: null,
        showtimesByTheater: [],
        details: 'Pre-Sale · Cek jadwal & beli di TIX ID Semarang',
        inWatchlist: matchesWatchlist(c.title)
      });
    }
  }

  // Apply optional movie title filter if user asked for a specific movie
  if (activeMovieFilter) {
    const filtered = movies.filter((m) => normalizeText(m.title).includes(activeMovieFilter));
    if (filtered.length > 0) {
      movies = filtered;
    }
  }

  // Sort: watchlist matches first, then movies with live today showtimes (most Semarang studios first), then Pre-Sale
  movies.sort((a, b) => {
    if (a.inWatchlist !== b.inWatchlist) return a.inWatchlist ? -1 : 1;
    if ((a.showtimesByTheater.length > 0) !== (b.showtimesByTheater.length > 0)) {
      return a.showtimesByTheater.length > 0 ? -1 : 1;
    }
    return b.showtimesByTheater.length - a.showtimesByTheater.length;
  });

  movies = movies.slice(0, 24).map((m) => {
    if (m.showtimesByTheater.length === 0) {
      return m;
    }
    let details = '';
    if (singleTheaterMode) {
      const summaryParts = m.showtimesByTheater.slice(0, 2).map((st) => {
        const prefix = st.theater.includes(' · ') ? `${st.theater.split(' · ')[1]}: ` : '';
        const timeStr = st.times.slice(0, 6).join(', ');
        const pricePart = st.price ? ` (${st.price})` : '';
        return `${prefix}${timeStr}${pricePart}`;
      });
      details = summaryParts.join(' · ');
    } else {
      const parts = m.showtimesByTheater.slice(0, 2).map((st) => `${st.theater} (${st.times.slice(0, 3).join(', ')})`);
      const more = m.showtimesByTheater.length > 2 ? ` +${m.showtimesByTheater.length - 2} studio` : '';
      const pricePart = m.price ? ` · ${m.price}` : '';
      details = `${parts.join(' · ')}${more}${pricePart}`;
    }
    return { ...m, details: details.slice(0, 160) };
  });

  const primaryUrl = TIX_WEB_HOME_URL;
  const sourceLabel = 'Buka TIX ID Semarang';
  const matchedWatchlist = movies.filter((m) => m.inWatchlist);

  // Count total unique Semarang studio entries discovered across all checked theaters
  const uniqueStudios = new Set<string>();
  for (const m of movies) {
    for (const s of m.showtimesByTheater) uniqueStudios.add(s.theater);
  }
  const studioCount = Math.max(theatersChecked.length, uniqueStudios.size);

  if (movies.length > 0) {
    const subtitleRows = movies
      .map((m) => `MOVIE|${m.title}|${m.details}|${m.inWatchlist ? 'WATCHLIST' : ''}`)
      .join('\n');

    const cinemaMovies: CinemaCardMovie[] = movies.map((m) => ({
      title: m.title,
      posterUrl: m.posterUrl,
      tixUrl: m.tixUrl,
      ageRating: m.rating,
      genreDuration: m.genreDuration,
      price: m.price,
      details: m.details,
      inWatchlist: m.inWatchlist,
      showtimes: m.showtimesByTheater
    }));

    const titleHeader = matchedTheaters.length === 1
      ? `Jadwal ${matchedTheaters[0].name}`
      : (activeMovieFilter ? `Tayang Hari Ini · ${rawQuery}` : 'Sedang Tayang di Semarang');

    const card: ChatRichCard = {
      kind: 'cinema',
      kickerLeft: `Bioskop Semarang · ${safeTodayYMD.slice(5)}`,
      kickerRight: matchedTheaters.length === 1
        ? `${movies.length} film`
        : `${movies.length} film · ${studioCount} studio`,
      title: titleHeader,
      subtitle: subtitleRows,
      actionLabel: sourceLabel,
      actionTarget: 'tixid_web',
      actionURL: primaryUrl,
      cinemaMovies
    };

    const summaryLines = movies.slice(0, 6).map((m) => `• ${m.title}${m.inWatchlist ? ' (Watchlist)' : ''}: ${m.details}`);
    const summaryText = matchedTheaters.length === 1
      ? `Jadwal tayang hari ini (${safeTodayYMD}) di ${matchedTheaters[0].name}:\n${summaryLines.join('\n')}`
      : `Film yang sedang tayang hari ini (${safeTodayYMD}) di bioskop Semarang (${theatersChecked.slice(0, 4).join(', ')}):\n${summaryLines.join('\n')}`;

    return {
      ok: true,
      date: safeTodayYMD,
      theaterFilter: matchedTheaters.length > 0 ? matchedTheaters.map((t) => t.name).join(', ') : null,
      movieFilter: activeMovieFilter,
      sourceUrl: primaryUrl,
      sourceLabel,
      theatersChecked,
      movies,
      matchedWatchlist,
      card,
      summaryText
    };
  }

  if (movies.length === 0 && tixCatalog.length > 0) {
    const tixFallbackMovies: CinemaCardMovie[] = tixCatalog.slice(0, 9).map((c) => ({
      title: c.title,
      posterUrl: c.posterUrl,
      tixUrl: c.tixUrl,
      ageRating: null,
      genreDuration: null,
      price: null,
      details: 'Ketuk untuk lihat detail TMDB & jadwal di TIX ID',
      inWatchlist: matchesWatchlist(c.title),
      showtimes: []
    }));

    const tixFallbackCard: ChatRichCard = {
      kind: 'cinema',
      kickerLeft: `Bioskop Semarang · ${safeTodayYMD.slice(5)}`,
      kickerRight: `${tixFallbackMovies.length} film tayang`,
      title: 'Sedang Tayang di TIX ID',
      subtitle: tixFallbackMovies
        .map((m) => `MOVIE|${m.title}|${m.details}|${m.inWatchlist ? 'WATCHLIST' : ''}`)
        .join('\n'),
      actionLabel: sourceLabel,
      actionTarget: 'tixid_app',
      actionURL: primaryUrl,
      cinemaMovies: tixFallbackMovies
    };

    return {
      ok: true,
      date: safeTodayYMD,
      theaterFilter: matchedTheaters.length > 0 ? matchedTheaters.map((t) => t.name).join(', ') : null,
      movieFilter: activeMovieFilter,
      sourceUrl: primaryUrl,
      sourceLabel,
      theatersChecked: ['TIX ID'],
      movies: [],
      matchedWatchlist: [],
      card: tixFallbackCard,
      summaryText: `Sedang tayang di bioskop (${safeTodayYMD}): ${tixFallbackMovies.slice(0, 6).map((m) => m.title).join(', ')}.`
    };
  }

  const fallbackCard: ChatRichCard = {
    kind: 'cinema',
    kickerLeft: `Bioskop Semarang · ${safeTodayYMD.slice(5)}`,
    kickerRight: 'TIX ID',
    title: 'Jadwal Bioskop Semarang',
    subtitle: 'Jadwal live belum sempat terbaca saat ini. Buka aplikasi TIX ID untuk lihat jadwal lengkap hari ini.',
    actionLabel: sourceLabel,
    actionTarget: 'tixid_app',
    actionURL: primaryUrl
  };

  return {
    ok: false,
    date: safeTodayYMD,
    theaterFilter: matchedTheaters.length > 0 ? matchedTheaters.map((t) => t.name).join(', ') : null,
    movieFilter: activeMovieFilter,
    sourceUrl: primaryUrl,
    sourceLabel,
    theatersChecked,
    movies: [],
    matchedWatchlist: [],
    card: fallbackCard,
    summaryText: 'Jadwal bioskop live belum sempat ditarik saat ini. Kamu bisa langsung buka aplikasi TIX ID dari tombol di bawah.'
  };
}
