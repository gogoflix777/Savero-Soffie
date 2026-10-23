import React, { useState, useMemo, useEffect, useRef, useCallback } from 'react';
import { ManagedImage } from '../common/ManagedImage';
import { motion, AnimatePresence, LayoutGroup } from 'motion/react';
import {
  Film,
  Search,
  Heart,
  Star,
  Users,
  Calendar,
  Sparkles,
  Plus,
  Play,
  Tv,
  Layers,
  Clapperboard,
  ListFilter,
  CheckCircle,
  Bookmark,
  Trash2,
  Flame,
  Shuffle,
  RefreshCw,
  Check,
  Grid,
  LayoutGrid,
  Compass,
  Award,
  Globe,
  ChevronRight,
  ChevronLeft,
  ChevronDown,
  ChevronUp,
  Clock,
  MapPin,
  Video,
  Info,
  AlertCircle,
  Utensils,
  Eye,
  X
} from 'lucide-react';
import { CloseButton } from '../common/CloseButton';
import {
  MovieItem,
  MovieNightPlan,
  ActorItem,
  MovieCollection,
  TvSeries,
  MemoryPin,
  AppSettings
} from '../../types';
import { HeartRating } from '../common/AnimatedIcons';
import { getTmdbApiKey } from '../../config/env';
import {
  getMovieByTitle,
  getMovieFromTmdb,
  getPersonByName,
  getPersonFromTmdb,
  getTvByTitle,
  getTvFromTmdb,
  mapMovieSearchResult,
  mapPersonSearchResult,
  mapTvSearchResult,
  searchTmdb,
  TmdbSearchResult,
  getCachedTmdb,
  setCachedTmdb
} from '../../services/tmdbService';
import { soundManager } from '../../utils/audio';

interface MoviesSectionProps {
  movies: MovieItem[];
  tvSeries: TvSeries[];
  actors: ActorItem[];
  catalogSyncError: string | null;
  collections: MovieCollection[];
  pins: MemoryPin[];
  settings: AppSettings;
  activeProfile: 'Savero' | 'Soffie';
  movieNightPlan?: MovieNightPlan | null;
  onSaveMovieNightPlan?: (plan: MovieNightPlan | null) => void;
  onNavigateToHome?: () => void;
  onAddMovie: (movie: MovieItem) => Promise<void>;
  onUpdateMovie: (movie: MovieItem) => Promise<void>;
  onRemoveMovie: (movie: MovieItem) => Promise<void>;
  onAddTvSeries: (series: TvSeries) => Promise<void>;
  onUpdateTvSeries: (series: TvSeries) => Promise<void>;
  onRemoveTvSeries: (series: TvSeries) => Promise<void>;
  onUpdateActor: (actor: ActorItem) => Promise<void>;
  onAddActor: (actor: ActorItem) => Promise<void>;
  onRemoveActor?: (actor: ActorItem) => Promise<void>;
  onToggleActorLike: (actorId: string, likedBy: 'Savero' | 'Soffie' | 'Berdua') => Promise<void>;
  onUpdateCollections?: (collections: MovieCollection[]) => void;
}

type ExtendedTvSeries = TvSeries & {
  watchedEpisodeKeys?: string[];
};

type DiscoverCategory =
  | 'trending'
  | 'now_playing'
  | 'indo_popular'
  | 'top_rated'
  | 'tv_popular'
  | 'person_popular';

interface WatchProviderItem {
  provider_id: number;
  provider_name: string;
  logo_path: string;
}

interface TmdbCreditPerson {
  id: number;
  name: string;
  roleLabel: string;
  department: 'Directing' | 'Acting';
  photoUrl: string;
}

interface TmdbSeasonSummary {
  id: number;
  season_number: number;
  name: string;
  episode_count: number;
  poster_path?: string | null;
  air_date?: string | null;
}

interface TmdbEpisodeItem {
  id: number;
  episode_number: number;
  season_number: number;
  name: string;
  overview: string;
  still_path?: string | null;
  air_date?: string | null;
  runtime?: number | null;
  vote_average?: number;
}

interface TmdbExtraMediaInfo {
  youtubeKey: string | null;
  recommendations: TmdbSearchResult[];
  directors: TmdbCreditPerson[];
  castList: TmdbCreditPerson[];
  providers: WatchProviderItem[];
  seasons: TmdbSeasonSummary[];
}

interface InteractivePersonDetail {
  id: number;
  name: string;
  department: string;
  photoUrl: string;
  biography: string;
  birthDate?: string;
  birthPlace?: string;
  actingCredits: TmdbSearchResult[];
  directingCredits: TmdbSearchResult[];
}

const SNACK_PRESETS = [
  'Popcorn Caramel & Matcha Latte',
  'Dimsum Hangat & Es Kopi Susu',
  'Pizza Melted & Lemon Tea',
  'Ramyeon Pedas & Susu Strawberry',
  'Ice Cream & French Fries'
];

// Kamus referensi populer untuk mendeteksi typo pencarian seperti Google Search
const POPULAR_SEARCH_CORPUS = [
  'Avengers: Endgame',
  'Avengers: Infinity War',
  'Interstellar',
  'Inception',
  'Oppenheimer',
  'Spider-Man: No Way Home',
  'Spider-Man: Across the Spider-Verse',
  'The Batman',
  'The Dark Knight',
  'Dune: Part Two',
  'Avatar: The Way of Water',
  'Titanic',
  'La La Land',
  'About Time',
  'Your Name',
  'Weathering with You',
  'Suzume',
  'Spirited Away',
  'Howl Moving Castle',
  'Stranger Things',
  'Breaking Bad',
  'Game of Thrones',
  'House of the Dragon',
  'The Last of Us',
  'Queen of Tears',
  'Lovely Runner',
  'Crash Landing on You',
  'Hospital Playlist',
  'Reply 1988',
  'Twenty Five Twenty One',
  'Squid Game',
  'Moving',
  'Alchemy of Souls',
  'Descendants of the Sun',
  'Gadis Kretek',
  'Sore: Istri dari Masa Depan',
  'Agak Laen',
  'Pengabdi Setan',
  'Mencuri Raden Saleh',
  'Jatuh Cinta Seperti di Film-Film',
  'Christopher Nolan',
  'Cillian Murphy',
  'Robert Downey Jr.',
  'Tom Holland',
  'Zendaya',
  'Timothee Chalamet',
  'Florence Pugh',
  'Ryan Gosling',
  'Emma Stone',
  'Kim Soo-hyun',
  'Kim Ji-won',
  'Byeon Woo-seok',
  'Reza Rahadian',
  'Dian Sastrowardoyo',
  'Quentin Tarantino',
  'Steven Spielberg',
  'Makoto Shinkai',
  'Hayao Miyazaki',
  'Bong Joon-ho',
  'Joko Anwar',
  'Harry Potter',
  'The Conjuring',
  'Fast & Furious',
  'Mission: Impossible',
  'Deadpool & Wolverine',
  'Inside Out 2',
  'Toy Story',
  'Coco',
  'Parasite',
  'Train to Busan'
];

// Algoritma Levenshtein Distance untuk fitur "Mungkin maksud Anda..."
function levenshteinDistance(a: string, b: string): number {
  const s1 = a.toLowerCase().trim();
  const s2 = b.toLowerCase().trim();
  if (s1 === s2) return 0;
  if (!s1.length) return s2.length;
  if (!s2.length) return s1.length;

  const matrix: number[][] = Array.from({ length: s2.length + 1 }, (_, i) => [i]);
  for (let j = 0; j <= s1.length; j++) matrix[0][j] = j;

  for (let i = 1; i <= s2.length; i++) {
    for (let j = 1; j <= s1.length; j++) {
      const cost = s2[i - 1] === s1[j - 1] ? 0 : 1;
      matrix[i][j] = Math.min(
        matrix[i - 1][j] + 1,
        matrix[i][j - 1] + 1,
        matrix[i - 1][j - 1] + cost
      );
    }
  }
  return matrix[s2.length][s1.length];
}

function findDidYouMeanSuggestion(query: string, dynamicPool: string[]): string | null {
  const clean = query.trim().toLowerCase();
  if (clean.length < 3) return null;

  const allCandidates = Array.from(new Set([...POPULAR_SEARCH_CORPUS, ...dynamicPool]));
  let bestMatch: string | null = null;
  let bestScore = Infinity;

  for (const candidate of allCandidates) {
    const candLower = candidate.toLowerCase();
    if (candLower === clean) return null; // Sudah sama persis

    // Cek jarak terhadap judul utuh maupun kata pertama/utama
    const fullDist = levenshteinDistance(clean, candLower);
    const words = candLower.split(/[\s:,-]+/);
    let wordDist = Infinity;
    for (const w of words) {
      if (w.length >= 4) {
        const d = levenshteinDistance(clean, w);
        if (d < wordDist) wordDist = d;
      }
    }

    // Cek kemiripan awal kalimat (prefix)
    const sliceCand = candLower.slice(0, Math.min(candLower.length, clean.length + 2));
    const prefixDist =
      Math.abs(candLower.length - clean.length) <= 4
        ? levenshteinDistance(clean, sliceCand)
        : Infinity;

    const effectiveDist = Math.min(fullDist, wordDist, prefixDist);
    const maxAllowed = clean.length <= 5 ? 1 : clean.length <= 9 ? 2 : 3;

    if (effectiveDist > 0 && effectiveDist <= maxAllowed && effectiveDist < bestScore) {
      bestScore = effectiveDist;
      bestMatch = candidate;
    }
  }

  return bestMatch;
}

async function fetchTmdbDirect<T = unknown>(
  path: string,
  params: Record<string, string> = {},
  options: { forceRefresh?: boolean; ttlMs?: number } = {}
): Promise<T | null> {
  const { forceRefresh = false, ttlMs = 1000 * 60 * 60 * 24 } = options;

  if (!forceRefresh) {
    const cached = getCachedTmdb<T>(path, params);
    if (cached !== null) return cached;
  }

  const rawKey = getTmdbApiKey()?.trim();
  if (!rawKey) return null;

  const isBearer = rawKey.startsWith('eyJ');
  const url = new URL(`https://api.themoviedb.org/3${path}`);
  if (!isBearer) {
    url.searchParams.set('api_key', rawKey);
  }
  Object.entries(params).forEach(([k, v]) => url.searchParams.set(k, v));

  try {
    const res = await fetch(url.toString(), {
      headers: isBearer
        ? { Authorization: `Bearer ${rawKey}`, accept: 'application/json' }
        : { accept: 'application/json' }
    });

    if (!res.ok) return null;
    const data = (await res.json()) as T;
    setCachedTmdb(path, params, data, ttlMs);
    return data;
  } catch (err) {
    console.warn(`[TMDB] Network error on ${path}:`, err);
    return getCachedTmdb<T>(path, params);
  }
}

function extractYoutubeKey(urlOrKey?: string): string | null {
  if (!urlOrKey) return null;
  if (/^[a-zA-Z0-9_-]{11}$/.test(urlOrKey)) return urlOrKey;
  const match = urlOrKey.match(/(?:v=|youtu\.be\/|embed\/)([a-zA-Z0-9_-]{11})/);
  return match ? match[1] : null;
}

interface MoviePosterProps {
  src?: string | null;
  alt: string;
  className?: string;
  containerClassName?: string;
  photoKey?: string;
  fallbackTitle?: string;
  isPerson?: boolean;
  priority?: boolean;
}

const MoviePoster: React.FC<MoviePosterProps> = ({
  src,
  alt,
  className = '',
  containerClassName = '',
  photoKey,
  fallbackTitle,
  isPerson = false,
  priority = false
}) => {
  const [isLoaded, setIsLoaded] = useState(false);
  const [hasError, setHasError] = useState(false);
  const imgRef = useRef<HTMLImageElement>(null);

  useEffect(() => {
    setIsLoaded(false);
    setHasError(false);
  }, [src]);

  useEffect(() => {
    if (imgRef.current && imgRef.current.complete && imgRef.current.naturalWidth > 0) {
      setIsLoaded(true);
    }
  }, [src]);

  const showFallback = !src || hasError;

  return (
    <div className={`relative h-full w-full overflow-hidden bg-[#240a12]/30 dark:bg-black/40 ${containerClassName}`}>
      {/* Skeleton Shimmer Loading Placeholder */}
      {!isLoaded && !showFallback && (
        <div className="absolute inset-0 z-0 flex flex-col items-center justify-center bg-gradient-to-br from-rose-900/25 via-rose-950/40 to-black/50 animate-pulse pointer-events-none">
          <div className="flex flex-col items-center justify-center gap-1.5 opacity-60">
            {isPerson ? (
              <Users className="h-6 w-6 text-rose-300/70 animate-pulse" />
            ) : (
              <Film className="h-6 w-6 text-rose-300/70 animate-pulse" />
            )}
            <span className="text-[7.5px] font-bold tracking-widest text-rose-200/60 uppercase">
              Memuat...
            </span>
          </div>
        </div>
      )}

      {/* Actual Poster Image with Native Lazy Loading & Smooth Fade-in */}
      {!showFallback ? (
        <ManagedImage
          ref={imgRef}
          src={src}
          photoKey={photoKey}
          alt={alt}
          loading={priority ? 'eager' : 'lazy'}
          decoding="async"
          onLoad={() => setIsLoaded(true)}
          onError={() => setHasError(true)}
          className={`${className} transition-opacity duration-300 ${
            isLoaded ? 'opacity-100' : 'opacity-0'
          }`}
        />
      ) : (
        /* Fallback Placeholder when No Poster or Load Error */
        <div className="flex h-full w-full flex-col items-center justify-center p-2 text-center bg-gradient-to-br from-rose-950/45 via-rose-900/30 to-black/60 text-rose-300/70">
          {isPerson ? (
            <Users className="h-6 w-6 mb-1 opacity-60 text-rose-400" />
          ) : (
            <Film className="h-6 w-6 mb-1 opacity-60 text-rose-400" />
          )}
          <span className="line-clamp-2 text-[8.5px] font-bold text-rose-200/80 leading-tight">
            {fallbackTitle || alt || (isPerson ? 'No Photo' : 'No Poster')}
          </span>
        </div>
      )}
    </div>
  );
};

export const MoviesSection: React.FC<MoviesSectionProps> = ({
  movies,
  tvSeries,
  actors,
  catalogSyncError,
  collections,
  activeProfile,
  movieNightPlan,
  onSaveMovieNightPlan,
  onNavigateToHome,
  onAddMovie,
  onRemoveMovie,
  onAddTvSeries,
  onUpdateTvSeries,
  onRemoveTvSeries,
  onUpdateMovie,
  onUpdateActor,
  onAddActor,
  onRemoveActor,
  onToggleActorLike,
  onUpdateCollections
}) => {
  // Navigation & Filter States
  const [activeTab, setActiveTab] = useState<'film' | 'serial' | 'aktor' | 'koleksi' | 'planner'>('film');
  const [movieFilter, setMovieFilter] = useState<'all' | 'together' | 'savero' | 'soffie' | 'watchlist'>('all');
  const [selectedGenre, setSelectedGenre] = useState<string>('Semua');
  const [localFilterQuery, setLocalFilterQuery] = useState<string>('');
  const [showLocalSearch, setShowLocalSearch] = useState<boolean>(false);
  const [sortBy, setSortBy] = useState<'date' | 'rating' | 'title'>('date');
  const [compactGrid, setCompactGrid] = useState<boolean>(true);
  const [spotlightIndex, setSpotlightIndex] = useState<number>(0);

  // Modals for Saved Items
  const [selectedMovie, setSelectedMovie] = useState<MovieItem | null>(null);
  const [selectedSeries, setSelectedSeries] = useState<ExtendedTvSeries | null>(null);
  const [showInlineTrailer, setShowInlineTrailer] = useState<boolean>(false);

  // Interactive Person (Actor / Director) Profile Modal
  const [activePersonModal, setActivePersonModal] = useState<InteractivePersonDetail | null>(null);
  const [personModalLoading, setPersonModalLoading] = useState<boolean>(false);
  const [personCreditTab, setPersonCreditTab] = useState<'acting' | 'directing'>('acting');

  // Interactive Season & Episode Tracker State (inside TV Series Modal / Catalog TV Modal)
  const [activeSeasonNumber, setActiveSeasonNumber] = useState<number>(1);
  const [seasonEpisodes, setSeasonEpisodes] = useState<TmdbEpisodeItem[]>([]);
  const [episodesLoading, setEpisodesLoading] = useState<boolean>(false);

  // Local Collections State
  const [localCollections, setLocalCollections] = useState<MovieCollection[]>(collections);
  useEffect(() => {
    setLocalCollections(collections);
  }, [collections]);

  // TMDB Search & Smart Spellcheck States ("Mungkin maksud Anda..." & "Tetap telusuri...")
  const hasTmdbKey = Boolean(getTmdbApiKey());
  const allTmdbMetadataReady =
    movies.every((movie) => movie.tmdbMetadataFetched) &&
    actors.every((actor) => actor.tmdbMetadataFetched) &&
    tvSeries.every((series) => series.tmdbMetadataFetched);
  const hydrationStarted = useRef(false);

  const [catalogQuery, setCatalogQuery] = useState('');
  const [catalogType, setCatalogType] = useState<'movie' | 'tv' | 'person'>('movie');
  const [catalogResults, setCatalogResults] = useState<TmdbSearchResult[]>([]);
  const [catalogKind, setCatalogKind] = useState<'movie' | 'tv' | 'person' | null>(null);
  const [catalogLoading, setCatalogLoading] = useState(false);
  const [catalogError, setCatalogError] = useState('');
  const [addingCatalogId, setAddingCatalogId] = useState<number | null>(null);
  const catalogSearchRequest = useRef(0);

  // Google-Style Search Correction States
  const [didYouMeanSuggestion, setDidYouMeanSuggestion] = useState<string | null>(null);
  const [autoCorrectedFrom, setAutoCorrectedFrom] = useState<string | null>(null);
  const [autoCorrectedTo, setAutoCorrectedTo] = useState<string | null>(null);
  const [forceOriginalQuery, setForceOriginalQuery] = useState<boolean>(false);

  // TMDB Discover Carousel States (Loaded from cache immediately to prevent layout shift & jitter)
  const [showDiscoverFeed, setShowDiscoverFeed] = useState<boolean>(false);
  const [discoverCategory, setDiscoverCategory] = useState<DiscoverCategory>('trending');
  const [discoverItems, setDiscoverItems] = useState<TmdbSearchResult[]>(() => {
    const cached = getCachedTmdb<{ results?: TmdbSearchResult[] }>('/trending/movie/week', { language: 'id-ID' });
    return cached?.results?.slice(0, 15) || [];
  });
  const [discoverLoading, setDiscoverLoading] = useState<boolean>(() => {
    const cached = getCachedTmdb<{ results?: TmdbSearchResult[] }>('/trending/movie/week', { language: 'id-ID' });
    return !cached?.results?.length;
  });

  // Selected TMDB Result Modal & Extra Details
  const [selectedCatalogResult, setSelectedCatalogResult] = useState<{
    kind: 'movie' | 'tv' | 'person';
    result: TmdbSearchResult;
  } | null>(null);
  const [selectedCatalogDetails, setSelectedCatalogDetails] = useState<
    MovieItem | TvSeries | ActorItem | null
  >(null);
  const [catalogDetailsLoading, setCatalogDetailsLoading] = useState(false);
  const [catalogActionError, setCatalogActionError] = useState('');
  const [extraTmdbInfo, setExtraTmdbInfo] = useState<TmdbExtraMediaInfo>({
    youtubeKey: null,
    recommendations: [],
    directors: [],
    castList: [],
    providers: [],
    seasons: []
  });

  // Random Gacha State
  const [isSpinningRandom, setIsSpinningRandom] = useState<boolean>(false);

  const [metadataSyncState, setMetadataSyncState] = useState<
    'loading' | 'ready' | 'missing-key' | 'error'
  >(hasTmdbKey ? (allTmdbMetadataReady ? 'ready' : 'loading') : 'missing-key');

  // Dynamic Vocabulary Pool for Spellchecker
  const dynamicVocabulary = useMemo(() => {
    const titles: string[] = [];
    movies.forEach((m) => titles.push(m.title));
    tvSeries.forEach((s) => titles.push(s.title));
    actors.forEach((a) => titles.push(a.name));
    discoverItems.forEach((d) => {
      if (d.title) titles.push(d.title);
      if (d.name) titles.push(d.name);
    });
    return titles;
  }, [movies, tvSeries, actors, discoverItems]);

  // 1. Hydrate Metadata Otomatis dari TMDB
  const triggerMetadataRefresh = useCallback(
    async (forceAll = false) => {
      if (!hasTmdbKey) {
        setMetadataSyncState('missing-key');
        return;
      }
      setMetadataSyncState('loading');
      let metadataLoadFailed = false;

      const [movieMetadata, actorMetadata, seriesMetadata] = await Promise.all([
        Promise.all(
          movies.map(async (movie) => {
            if (movie.tmdbMetadataFetched && !forceAll) return movie;
            try {
              const metadata = movie.tmdbId
                ? await getMovieFromTmdb(movie.tmdbId)
                : await getMovieByTitle(movie.title);
              if (!metadata) metadataLoadFailed = true;
              return metadata
                ? { ...movie, ...metadata, tmdbMetadataFetched: true, status: movie.status }
                : movie;
            } catch {
              metadataLoadFailed = true;
              return movie;
            }
          })
        ),
        Promise.all(
          actors.map(async (actor) => {
            if (actor.tmdbMetadataFetched && !forceAll) return actor;
            try {
              const metadata = actor.tmdbId
                ? await getPersonFromTmdb(actor.tmdbId)
                : await getPersonByName(actor.name);
              if (!metadata) metadataLoadFailed = true;
              return metadata
                ? { ...actor, ...metadata, tmdbMetadataFetched: true, likedBy: actor.likedBy }
                : actor;
            } catch {
              metadataLoadFailed = true;
              return actor;
            }
          })
        ),
        Promise.all(
          tvSeries.map(async (series) => {
            if (series.tmdbMetadataFetched && !forceAll) return series;
            try {
              const metadata = series.tmdbId
                ? await getTvFromTmdb(series.tmdbId)
                : await getTvByTitle(series.title);
              if (!metadata) metadataLoadFailed = true;
              return metadata
                ? {
                    ...series,
                    ...metadata,
                    tmdbMetadataFetched: true,
                    watchedEpisodes: Math.min(
                      series.watchedEpisodes,
                      metadata.totalEpisodes ?? series.totalEpisodes
                    ),
                    status: series.status,
                    notes: series.notes
                  }
                : series;
            } catch {
              metadataLoadFailed = true;
              return series;
            }
          })
        )
      ]);

      movieMetadata.forEach((movie, index) => {
        if (JSON.stringify(movie) !== JSON.stringify(movies[index])) void onUpdateMovie(movie);
      });
      actorMetadata.forEach((actor, index) => {
        if (JSON.stringify(actor) !== JSON.stringify(actors[index])) void onUpdateActor(actor);
      });
      seriesMetadata.forEach((series, index) => {
        if (JSON.stringify(series) !== JSON.stringify(tvSeries[index]))
          void onUpdateTvSeries(series);
      });
      setMetadataSyncState(metadataLoadFailed ? 'error' : 'ready');
    },
    [hasTmdbKey, movies, actors, tvSeries, onUpdateMovie, onUpdateActor, onUpdateTvSeries]
  );

  useEffect(() => {
    if (!hasTmdbKey) {
      setMetadataSyncState('missing-key');
      return;
    }
    if (!movies.length && !actors.length && !tvSeries.length) {
      setMetadataSyncState('ready');
      return;
    }
    if (allTmdbMetadataReady) {
      setMetadataSyncState('ready');
      hydrationStarted.current = true;
      return;
    }
    if (hydrationStarted.current) return;
    hydrationStarted.current = true;
    void triggerMetadataRefresh(false);
  }, [
    hasTmdbKey,
    allTmdbMetadataReady,
    movies.length,
    actors.length,
    tvSeries.length,
    triggerMetadataRefresh
  ]);

  // 2. Fetch TMDB Discover / Trending Feed
  useEffect(() => {
    if (!hasTmdbKey) return;
    let alive = true;
    const loadDiscover = async () => {
      setDiscoverLoading(true);
      try {
        let endpoint = '/trending/movie/week';
        let params: Record<string, string> = { language: 'id-ID' };

        if (discoverCategory === 'trending') {
          endpoint = '/trending/movie/week';
        } else if (discoverCategory === 'now_playing') {
          endpoint = '/movie/now_playing';
          params = { language: 'id-ID', region: 'ID' };
        } else if (discoverCategory === 'indo_popular') {
          endpoint = '/discover/movie';
          params = {
            with_original_language: 'id',
            sort_by: 'popularity.desc',
            language: 'id-ID'
          };
        } else if (discoverCategory === 'top_rated') {
          endpoint = '/movie/top_rated';
        } else if (discoverCategory === 'tv_popular') {
          endpoint = '/trending/tv/week';
        } else if (discoverCategory === 'person_popular') {
          endpoint = '/person/popular';
        }

        let data = await fetchTmdbDirect<{ results?: TmdbSearchResult[] }>(endpoint, params);
        if (!data?.results?.length) {
          data = await fetchTmdbDirect<{ results?: TmdbSearchResult[] }>(endpoint, {
            ...params,
            language: 'en-US'
          });
        }
        if (alive && data?.results) {
          setDiscoverItems(data.results.slice(0, 15));
        }
      } catch (err) {
        console.warn('Gagal memuat feed TMDB Discover:', err);
      } finally {
        if (alive) setDiscoverLoading(false);
      }
    };
    void loadDiscover();
    return () => {
      alive = false;
    };
  }, [hasTmdbKey, discoverCategory]);

  // 3. Fetch Season Episodes dari TMDB ketika Season dipilih
  const loadSeasonEpisodes = useCallback(
    async (tvTmdbId: number, seasonNum: number) => {
      if (!hasTmdbKey || !tvTmdbId) return;
      setEpisodesLoading(true);
      try {
        let data = await fetchTmdbDirect<{ episodes?: TmdbEpisodeItem[] }>(
          `/tv/${tvTmdbId}/season/${seasonNum}`,
          { language: 'id-ID' }
        );
        if (!data?.episodes?.length) {
          data = await fetchTmdbDirect<{ episodes?: TmdbEpisodeItem[] }>(
            `/tv/${tvTmdbId}/season/${seasonNum}`,
            { language: 'en-US' }
          );
        }
        setSeasonEpisodes(data?.episodes || []);
      } catch (err) {
        console.warn('Gagal memuat episode season:', err);
        setSeasonEpisodes([]);
      } finally {
        setEpisodesLoading(false);
      }
    },
    [hasTmdbKey]
  );

  // 4. Fetch Extra TMDB Info (Videos, Recommendations, Credits [Directors + Cast], Providers, Seasons)
  const loadExtraTmdbData = useCallback(
    async (kind: 'movie' | 'tv' | 'person', tmdbId?: number, existingTrailer?: string) => {
      setShowInlineTrailer(false);
      const fallbackKey = extractYoutubeKey(existingTrailer);
      setExtraTmdbInfo({
        youtubeKey: fallbackKey,
        recommendations: [],
        directors: [],
        castList: [],
        providers: [],
        seasons: []
      });
      setSeasonEpisodes([]);
      setActiveSeasonNumber(1);

      if (!hasTmdbKey || !tmdbId) return;
      try {
        if (kind === 'movie' || kind === 'tv') {
          const [videosRes, recRes, provRes, creditsRes, tvDetailRes] = await Promise.all([
            fetchTmdbDirect<{
              results?: Array<{ key: string; site: string; type: string; official?: boolean }>;
            }>(`/${kind}/${tmdbId}/videos`, { language: 'en-US' }),
            fetchTmdbDirect<{ results?: TmdbSearchResult[] }>(
              `/${kind}/${tmdbId}/recommendations`,
              { language: 'en-US' }
            ),
            fetchTmdbDirect<{
              results?: Record<
                string,
                { flatrate?: WatchProviderItem[]; buy?: WatchProviderItem[] }
              >;
            }>(`/${kind}/${tmdbId}/watch/providers`),
            fetchTmdbDirect<{
              cast?: Array<{
                id: number;
                name: string;
                character?: string;
                profile_path?: string | null;
              }>;
              crew?: Array<{
                id: number;
                name: string;
                job?: string;
                department?: string;
                profile_path?: string | null;
              }>;
            }>(`/${kind}/${tmdbId}/credits`, { language: 'en-US' }),
            kind === 'tv'
              ? fetchTmdbDirect<{
                  seasons?: TmdbSeasonSummary[];
                  created_by?: Array<{ id: number; name: string; profile_path?: string | null }>;
                }>(`/tv/${tmdbId}`, { language: 'en-US' })
              : Promise.resolve(null)
          ]);

          const ytVideos = (videosRes?.results || []).filter((v) => v.site === 'YouTube');
          const bestTrailer =
            ytVideos.find((v) => v.type === 'Trailer' && v.official) ||
            ytVideos.find((v) => v.type === 'Trailer') ||
            ytVideos[0];

          const regionProv = provRes?.results?.ID || provRes?.results?.US;
          const flatrate = regionProv?.flatrate || regionProv?.buy || [];
          const uniqueProviders = Array.from(
            new Map(flatrate.map((p) => [p.provider_id, p])).values()
          ).slice(0, 5);

          // Extract Directors & Creators
          const rawDirectors: TmdbCreditPerson[] = [];
          if (tvDetailRes?.created_by?.length) {
            tvDetailRes.created_by.forEach((creator) => {
              rawDirectors.push({
                id: creator.id,
                name: creator.name,
                roleLabel: 'Kreator Serial',
                department: 'Directing',
                photoUrl: creator.profile_path
                  ? `https://image.tmdb.org/t/p/w342${creator.profile_path}`
                  : ''
              });
            });
          }
          (creditsRes?.crew || [])
            .filter(
              (c) =>
                c.job === 'Director' ||
                c.job === 'Series Director' ||
                c.job === 'Executive Producer'
            )
            .forEach((d) => {
              if (!rawDirectors.some((existing) => existing.id === d.id)) {
                rawDirectors.push({
                  id: d.id,
                  name: d.name,
                  roleLabel: d.job === 'Director' ? 'Sutradara' : d.job || 'Sutradara',
                  department: 'Directing',
                  photoUrl: d.profile_path
                    ? `https://image.tmdb.org/t/p/w342${d.profile_path}`
                    : ''
                });
              }
            });

          // Extract Cast with Posters
          const mappedCast: TmdbCreditPerson[] = (creditsRes?.cast || []).slice(0, 14).map((c) => ({
            id: c.id,
            name: c.name,
            roleLabel: c.character || 'Pemeran',
            department: 'Acting',
            photoUrl: c.profile_path ? `https://image.tmdb.org/t/p/w342${c.profile_path}` : ''
          }));

          // Extract Valid Seasons for TV
          const validSeasons = (tvDetailRes?.seasons || []).filter(
            (s) => s.season_number > 0 && s.episode_count > 0
          );

          setExtraTmdbInfo({
            youtubeKey: bestTrailer?.key || fallbackKey,
            recommendations: (recRes?.results || []).slice(0, 10),
            directors: rawDirectors.slice(0, 4),
            castList: mappedCast,
            providers: uniqueProviders,
            seasons: validSeasons
          });

          if (kind === 'tv' && validSeasons.length > 0) {
            const firstSeason = validSeasons[0].season_number;
            setActiveSeasonNumber(firstSeason);
            void loadSeasonEpisodes(tmdbId, firstSeason);
          }
        }
      } catch (err) {
        console.warn('Gagal memuat info tambahan TMDB:', err);
      }
    },
    [hasTmdbKey, loadSeasonEpisodes]
  );

  // Trigger extra info when local movie or series modal opens
  useEffect(() => {
    if (selectedMovie) {
      void loadExtraTmdbData('movie', selectedMovie.tmdbId, selectedMovie.trailerUrl);
    }
  }, [selectedMovie?.id, selectedMovie?.tmdbId, loadExtraTmdbData]);

  useEffect(() => {
    if (selectedSeries) {
      void loadExtraTmdbData('tv', selectedSeries.tmdbId);
    }
  }, [selectedSeries?.id, selectedSeries?.tmdbId, loadExtraTmdbData]);

  // 5. Buka Modal Profil Aktor / Sutradara Interaktif (Dari Klik Poster Cast / Director)
  const openInteractivePersonModal = async (
    personId: number,
    fallbackName = '',
    fallbackPhoto = '',
    preferredDept: 'Acting' | 'Directing' = 'Acting'
  ) => {
    soundManager.playTap();
    setPersonModalLoading(true);
    setPersonCreditTab(preferredDept === 'Directing' ? 'directing' : 'acting');
    setActivePersonModal({
      id: personId,
      name: fallbackName || 'Memuat Profil...',
      department: preferredDept === 'Directing' ? 'Sutradara & Kreator' : 'Aktor / Aktris',
      photoUrl: fallbackPhoto,
      biography: '',
      actingCredits: [],
      directingCredits: []
    });

    try {
      const [personBasic, combinedCredits] = await Promise.all([
        getPersonFromTmdb(personId),
        fetchTmdbDirect<{
          cast?: TmdbSearchResult[];
          crew?: Array<TmdbSearchResult & { job?: string; department?: string }>;
        }>(`/person/${personId}/combined_credits`, { language: 'en-US' })
      ]);

      const actingList = Array.from(
        new Map(
          (combinedCredits?.cast || [])
            .filter((c) => c.poster_path && (c.title || c.name))
            .map((c) => [c.id, c])
        ).values()
      )
        .sort((a, b) => (b.vote_average || 0) - (a.vote_average || 0))
        .slice(0, 16);

      const directingList = Array.from(
        new Map(
          (combinedCredits?.crew || [])
            .filter(
              (c) =>
                c.poster_path &&
                (c.job === 'Director' || c.department === 'Directing' || c.job === 'Creator')
            )
            .map((c) => [c.id, c])
        ).values()
      )
        .sort((a, b) => (b.vote_average || 0) - (a.vote_average || 0))
        .slice(0, 16);

      setActivePersonModal({
        id: personId,
        name: personBasic?.name || fallbackName,
        department:
          directingList.length > actingList.length ? 'Sutradara / Pembuat Film' : 'Aktor / Pemeran',
        photoUrl: personBasic?.photoUrl || fallbackPhoto,
        biography:
          personBasic?.biography ||
          'Tokoh perfilman populer di database TMDB. Klik salah satu poster di bawah untuk melihat detail karya film atau serialnya.',
        birthDate: personBasic?.birthDate,
        birthPlace: personBasic?.birthPlace,
        actingCredits: actingList,
        directingCredits: directingList
      });

      if (preferredDept === 'Directing' && directingList.length > 0) {
        setPersonCreditTab('directing');
      } else if (actingList.length > 0) {
        setPersonCreditTab('acting');
      } else if (directingList.length > 0) {
        setPersonCreditTab('directing');
      }
    } catch (err) {
      console.warn('Gagal memuat detail aktor/sutradara:', err);
    } finally {
      setPersonModalLoading(false);
    }
  };

  // 6. Toggle Status Tontonan Per Episode untuk Serial TV (Termasuk Wishlist!)
  const getSeriesWatchedKeys = (series: ExtendedTvSeries): string[] => {
    if (Array.isArray(series.watchedEpisodeKeys)) {
      return series.watchedEpisodeKeys;
    }
    // Kompatibilitas mundur jika sebelumnya hanya punya angka watchedEpisodes
    if (series.watchedEpisodes > 0) {
      return Array.from({ length: series.watchedEpisodes }, (_, idx) => `S1E${idx + 1}`);
    }
    return [];
  };

  const handleToggleEpisodeWatched = async (
    targetSeries: ExtendedTvSeries,
    seasonNum: number,
    episodeNum: number
  ) => {
    soundManager.playTap();
    const epKey = `S${seasonNum}E${episodeNum}`;
    const currentKeys = getSeriesWatchedKeys(targetSeries);
    const exists = currentKeys.includes(epKey);
    const nextKeys = exists
      ? currentKeys.filter((k) => k !== epKey)
      : [...currentKeys, epKey];

    const totalEps = targetSeries.totalEpisodes || seasonEpisodes.length || 1;
    const nextCount = nextKeys.length;
    const nextStatus: TvSeries['status'] =
      nextCount === 0
        ? targetSeries.status
        : nextCount >= totalEps
        ? 'completed'
        : 'watching';

    const updatedSeries: ExtendedTvSeries = {
      ...targetSeries,
      watchedEpisodeKeys: nextKeys,
      watchedEpisodes: nextCount,
      status: nextStatus
    };

    setSelectedSeries(updatedSeries);
    await onUpdateTvSeries(updatedSeries);
  };

  const handleToggleEntireSeasonWatched = async (
    targetSeries: ExtendedTvSeries,
    seasonNum: number,
    episodesInSeason: TmdbEpisodeItem[]
  ) => {
    if (!episodesInSeason.length) return;
    soundManager.playSuccess();
    const currentKeys = getSeriesWatchedKeys(targetSeries);
    const seasonKeys = episodesInSeason.map((ep) => `S${seasonNum}E${ep.episode_number}`);
    const allSeasonWatched = seasonKeys.every((k) => currentKeys.includes(k));

    const nextKeys = allSeasonWatched
      ? currentKeys.filter((k) => !seasonKeys.includes(k))
      : Array.from(new Set([...currentKeys, ...seasonKeys]));

    const totalEps = targetSeries.totalEpisodes || episodesInSeason.length || 1;
    const nextCount = nextKeys.length;
    const nextStatus: TvSeries['status'] =
      nextCount === 0
        ? 'watchlist'
        : nextCount >= totalEps
        ? 'completed'
        : 'watching';

    const updatedSeries: ExtendedTvSeries = {
      ...targetSeries,
      watchedEpisodeKeys: nextKeys,
      watchedEpisodes: nextCount,
      status: nextStatus
    };

    setSelectedSeries(updatedSeries);
    await onUpdateTvSeries(updatedSeries);
  };

  // 7. Mesin Pencarian Pintar TMDB ("Mungkin maksud Anda..." & "Tetap telusuri...")
  const handleCatalogSearch = async (
    kind: 'movie' | 'tv' | 'person',
    customQuery?: string,
    bypassAutoCorrect = false
  ) => {
    const rawQuery = (customQuery ?? catalogQuery).trim();
    if (!rawQuery) {
      catalogSearchRequest.current += 1;
      setCatalogResults([]);
      setCatalogKind(null);
      setCatalogError('');
      setDidYouMeanSuggestion(null);
      setAutoCorrectedFrom(null);
      setAutoCorrectedTo(null);
      return;
    }
    if (!hasTmdbKey) {
      setCatalogError(
        'TMDB API key belum dikonfigurasi. Tambahkan VITE_TMDB_API_KEY di .env lalu mulai ulang aplikasi.'
      );
      return;
    }

    setCatalogLoading(true);
    setCatalogError('');
    setCatalogKind(kind);
    const requestId = ++catalogSearchRequest.current;

    try {
      const suggestion = findDidYouMeanSuggestion(rawQuery, dynamicVocabulary);
      let results = await searchTmdb(kind, rawQuery);
      if (requestId !== catalogSearchRequest.current) return;

      // Jika hasil 0 dan ada saran perbaikan typo (dan user tidak memaksa "Tetap telusuri")
      if (results.length === 0 && suggestion && !bypassAutoCorrect) {
        const correctedResults = await searchTmdb(kind, suggestion);
        if (requestId !== catalogSearchRequest.current) return;
        if (correctedResults.length > 0) {
          setCatalogResults(correctedResults);
          setAutoCorrectedFrom(rawQuery);
          setAutoCorrectedTo(suggestion);
          setDidYouMeanSuggestion(null);
          return;
        }
      }

      // Fallback tambahan: jika masih 0 hasil dan kata >= 5 huruf, coba telusuri 4 huruf pertama di TMDB
      if (results.length === 0 && rawQuery.length >= 5 && !bypassAutoCorrect) {
        const prefixQuery = rawQuery.slice(0, 4);
        const prefixResults = await searchTmdb(kind, prefixQuery);
        if (requestId !== catalogSearchRequest.current) return;

        if (prefixResults.length > 0) {
          const topTitle = prefixResults[0].title || prefixResults[0].name || prefixQuery;
          setCatalogResults(prefixResults);
          setAutoCorrectedFrom(rawQuery);
          setAutoCorrectedTo(topTitle);
          setDidYouMeanSuggestion(null);
          return;
        }
      }

      // Jika ada hasil, tapi terdeteksi kemungkinan typo dari kamus populer
      setAutoCorrectedFrom(null);
      setAutoCorrectedTo(null);
      setDidYouMeanSuggestion(suggestion);
      setCatalogResults(results);

      if (!results.length) {
        setCatalogError(`Tidak ditemukan hasil untuk "${rawQuery}" di TMDB.`);
      }
    } catch (error) {
      if (requestId !== catalogSearchRequest.current) return;
      setCatalogError(
        error instanceof Error
          ? `Pencarian TMDB gagal: ${error.message}`
          : 'Pencarian TMDB gagal. Coba lagi sebentar.'
      );
    } finally {
      if (requestId === catalogSearchRequest.current) setCatalogLoading(false);
    }
  };

  useEffect(() => {
    if (!catalogQuery.trim()) {
      catalogSearchRequest.current += 1;
      setCatalogResults([]);
      setCatalogKind(null);
      setCatalogError('');
      setCatalogLoading(false);
      setDidYouMeanSuggestion(null);
      setAutoCorrectedFrom(null);
      setAutoCorrectedTo(null);
      setForceOriginalQuery(false);
      return;
    }
    const timeout = window.setTimeout(
      () => void handleCatalogSearch(catalogType, catalogQuery, forceOriginalQuery),
      320
    );
    return () => window.clearTimeout(timeout);
  }, [catalogQuery, catalogType, hasTmdbKey, forceOriginalQuery]);

  const openCatalogResult = async (kind: 'movie' | 'tv' | 'person', result: TmdbSearchResult) => {
    soundManager.playTap();
    if (kind === 'person') {
      void openInteractivePersonModal(
        result.id,
        result.name || result.title || 'Tokoh Film',
        result.profile_path ? `https://image.tmdb.org/t/p/w500${result.profile_path}` : '',
        'Acting'
      );
      return;
    }

    // Jika film/serial sudah ada di koleksi kita, langsung buka modal koleksi penuh!
    if (kind === 'movie') {
      const existingMovie = movies.find((m) => m.tmdbId === result.id);
      if (existingMovie) {
        setSelectedMovie(existingMovie);
        return;
      }
    } else if (kind === 'tv') {
      const existingTv = tvSeries.find((s) => s.tmdbId === result.id);
      if (existingTv) {
        setSelectedSeries(existingTv);
        return;
      }
    }

    setSelectedCatalogResult({ kind, result });
    setSelectedCatalogDetails(null);
    setCatalogDetailsLoading(true);
    setCatalogActionError('');
    void loadExtraTmdbData(kind, result.id);

    try {
      const details =
        kind === 'movie'
          ? { ...mapMovieSearchResult(result), ...(await getMovieFromTmdb(result.id)) }
          : { ...mapTvSearchResult(result), ...(await getTvFromTmdb(result.id)) };
      setSelectedCatalogDetails(details);
    } catch (error) {
      setCatalogActionError(
        error instanceof Error ? error.message : 'Detail dari TMDB gagal dimuat.'
      );
    } finally {
      setCatalogDetailsLoading(false);
    }
  };

  const quickAddFromTmdb = async (
    kind: 'movie' | 'tv' | 'person',
    result: TmdbSearchResult,
    targetStatus: 'watchlist' | 'together' = 'watchlist'
  ) => {
    soundManager.playTap();
    setAddingCatalogId(result.id);
    setCatalogActionError('');
    try {
      if (kind === 'movie') {
        const full = { ...mapMovieSearchResult(result), ...(await getMovieFromTmdb(result.id)) };
        await onAddMovie({
          ...full,
          id: `tmdb-${result.id}`,
          tmdbId: result.id,
          status: targetStatus,
          watchedDate:
            targetStatus === 'together' ? new Date().toISOString().slice(0, 10) : undefined,
          addedBy: activeProfile,
          tmdbMetadataFetched: true
        });
      } else if (kind === 'tv') {
        const full = { ...mapTvSearchResult(result), ...(await getTvFromTmdb(result.id)) };
        await onAddTvSeries({
          ...full,
          id: `series-tmdb-${result.id}`,
          tmdbId: result.id,
          watchedEpisodes: 0,
          status: targetStatus === 'together' ? 'watching' : 'watchlist',
          tmdbMetadataFetched: true
        });
      } else {
        const full = { ...mapPersonSearchResult(result), ...(await getPersonFromTmdb(result.id)) };
        await onAddActor({
          ...full,
          id: `actor-tmdb-${result.id}`,
          tmdbId: result.id,
          likedBy: activeProfile,
          tmdbMetadataFetched: true
        });
      }
      soundManager.playSuccess();
    } catch (err) {
      setCatalogActionError(err instanceof Error ? err.message : 'Gagal menambahkan dari TMDB.');
    } finally {
      setAddingCatalogId(null);
    }
  };

  const saveSelectedCatalogResult = async (
    targetStatus: 'watchlist' | 'together' = 'watchlist'
  ) => {
    if (!selectedCatalogResult || !selectedCatalogDetails) return;
    const { kind, result } = selectedCatalogResult;
    setAddingCatalogId(result.id);
    setCatalogActionError('');
    try {
      if (kind === 'movie') {
        await onAddMovie({
          ...(selectedCatalogDetails as MovieItem),
          id: `tmdb-${result.id}`,
          tmdbId: result.id,
          status: targetStatus,
          watchedDate:
            targetStatus === 'together' ? new Date().toISOString().slice(0, 10) : undefined,
          addedBy: activeProfile,
          tmdbMetadataFetched: true
        });
      } else if (kind === 'tv') {
        const details = selectedCatalogDetails as TvSeries;
        const newSeries: ExtendedTvSeries = {
          ...details,
          id: `series-tmdb-${result.id}`,
          tmdbId: result.id,
          watchedEpisodes: 0,
          watchedEpisodeKeys: [],
          status: targetStatus === 'together' ? 'watching' : 'watchlist',
          tmdbMetadataFetched: true
        };
        await onAddTvSeries(newSeries);
      }
      soundManager.playSuccess();
      setSelectedCatalogResult(null);
      setSelectedCatalogDetails(null);
    } catch (error) {
      setCatalogActionError(
        error instanceof Error ? error.message : 'Item gagal ditambahkan ke daftar bersama.'
      );
    } finally {
      setAddingCatalogId(null);
    }
  };

  // 8. Random Watchlist Picker
  const handlePickRandomMovie = () => {
    const pool = movies.filter((m) => m.status === 'watchlist');
    const sourcePool = pool.length > 0 ? pool : movies;
    if (!sourcePool.length) return;

    soundManager.playTap();
    setIsSpinningRandom(true);
    window.setTimeout(() => {
      const randomIndex = Math.floor(Math.random() * sourcePool.length);
      const chosen = sourcePool[randomIndex];
      setIsSpinningRandom(false);
      soundManager.playSuccess();
      setSelectedMovie(chosen);
    }, 450);
  };

  // 9. Movie Night Planner State
  const getDynamicDefaultDate = () => {
    const d = new Date();
    d.setHours(20, 0, 0, 0);
    const pad = (n: number) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T20:00`;
  };

  const [plannedMovieId, setPlannedMovieId] = useState<string>(
    movieNightPlan?.movieId || movies[0]?.id || ''
  );
  const [plannedDate, setPlannedDate] = useState<string>(
    movieNightPlan?.scheduledAt || getDynamicDefaultDate()
  );
  const [plannedSnack, setPlannedSnack] = useState<string>(movieNightPlan?.snacks || '');
  const [plannedDrink, setPlannedDrink] = useState<string>(movieNightPlan?.drinks || '');
  const [plannedBy, setPlannedBy] = useState<'Savero' | 'Soffie' | 'Berdua'>(
    movieNightPlan?.plannedBy || activeProfile || 'Berdua'
  );
  const [confirmNotice, setConfirmNotice] = useState<string | null>(null);

  useEffect(() => {
    if (movieNightPlan) {
      if (movieNightPlan.movieId) setPlannedMovieId(movieNightPlan.movieId);
      if (movieNightPlan.scheduledAt) setPlannedDate(movieNightPlan.scheduledAt);
      if (movieNightPlan.snacks) setPlannedSnack(movieNightPlan.snacks);
      if (movieNightPlan.drinks) setPlannedDrink(movieNightPlan.drinks);
      if (movieNightPlan.plannedBy) setPlannedBy(movieNightPlan.plannedBy);
    }
  }, [movieNightPlan]);

  const plannedMovie = movies.find((movie) => movie.id === plannedMovieId) ?? movies[0];

  const handleConfirmPlan = () => {
    const targetMovie = movies.find((m) => m.id === plannedMovieId) ?? movies[0];
    const newPlan: MovieNightPlan = {
      id: movieNightPlan?.id || `mnp-${Date.now()}`,
      movieId: targetMovie?.id || '',
      movieTitle: targetMovie?.title || 'Film Kencan',
      posterUrl: targetMovie?.posterUrl,
      scheduledAt: plannedDate,
      snacks: plannedSnack,
      drinks: plannedDrink,
      plannedBy: plannedBy,
      confirmedBySavero: true,
      confirmedBySoffie: true,
      status: 'confirmed',
      createdAt: movieNightPlan?.createdAt || new Date().toISOString(),
      updatedAt: new Date().toISOString()
    };

    soundManager.playSuccess();
    onSaveMovieNightPlan?.(newPlan);
    setConfirmNotice(
      'Jadwal kencan nonton berhasil dikonfirmasi dan kini tampil di Beranda.'
    );
    setTimeout(() => setConfirmNotice(null), 6500);
  };

  const handleCancelPlan = () => {
    soundManager.playPop();
    onSaveMovieNightPlan?.(null);
    setConfirmNotice('Jadwal kencan nonton telah dibatalkan.');
    setTimeout(() => setConfirmNotice(null), 3500);
  };

  const handleQuickPlanMovie = (movie: MovieItem) => {
    soundManager.playTap();
    setPlannedMovieId(movie.id);
    setSelectedMovie(null);
    setActiveTab('planner');
  };

  const handleToggleCollectionTarget = (colId: string) => {
    soundManager.playTap();
    const updated = localCollections.map((c) =>
      c.id === colId ? { ...c, isTargetThisYear: !c.isTargetThisYear } : c
    );
    setLocalCollections(updated);
    onUpdateCollections?.(updated);
  };

  // 10. Spotlight Candidates & Filtered Movies
  const spotlightCandidates = useMemo(() => {
    const withBackdrop = movies.filter((m) => m.backdropUrl || m.posterUrl);
    return withBackdrop.slice(0, 6);
  }, [movies]);

  const currentSpotlight =
    spotlightCandidates[spotlightIndex % Math.max(1, spotlightCandidates.length)] || null;

  const availableGenres = useMemo(() => {
    const genreSet = new Set<string>();
    movies.forEach((m) => (m.genres || []).forEach((g) => genreSet.add(g)));
    return ['Semua', ...Array.from(genreSet).slice(0, 10)];
  }, [movies]);

  const movieCounts = useMemo(() => {
    return {
      all: movies.length,
      together: movies.filter((m) => m.status === 'together').length,
      savero: movies.filter((m) => m.status === 'savero').length,
      soffie: movies.filter((m) => m.status === 'soffie').length,
      watchlist: movies.filter((m) => m.status === 'watchlist').length
    };
  }, [movies]);

  const filteredMovies = useMemo(() => {
    const q = localFilterQuery.trim().toLowerCase();
    return movies
      .filter((m) => {
        if (movieFilter !== 'all' && m.status !== movieFilter) return false;
        if (selectedGenre !== 'Semua' && !(m.genres || []).includes(selectedGenre)) return false;
        if (q && !m.title.toLowerCase().includes(q)) return false;
        return true;
      })
      .sort((a, b) => {
        if (sortBy === 'title') return a.title.localeCompare(b.title);
        if (sortBy === 'rating') {
          const aRate = Math.max(a.ratingSavero || 0, a.ratingSoffie || 0, a.tmdbRating || 0);
          const bRate = Math.max(b.ratingSavero || 0, b.ratingSoffie || 0, b.tmdbRating || 0);
          return bRate - aRate;
        }
        return (b.watchedDate || '0').localeCompare(a.watchedDate || '0');
      });
  }, [movies, movieFilter, selectedGenre, localFilterQuery, sortBy]);

  // Helpers for Catalog Modal
  const selectedResult = selectedCatalogResult?.result;
  const selectedIsMovie = selectedCatalogResult?.kind === 'movie';
  const selectedIsTv = selectedCatalogResult?.kind === 'tv';
  const selectedTitle = selectedCatalogDetails
    ? 'title' in selectedCatalogDetails
      ? selectedCatalogDetails.title
      : selectedCatalogDetails.name
    : selectedResult?.title || selectedResult?.name || '';
  const selectedPoster = selectedCatalogDetails
    ? 'posterUrl' in selectedCatalogDetails
      ? selectedCatalogDetails.posterUrl
      : selectedCatalogDetails.photoUrl
    : selectedResult?.poster_path
    ? `https://image.tmdb.org/t/p/w500${selectedResult.poster_path}`
    : '';
  const selectedBackdrop =
    selectedCatalogDetails &&
    'backdropUrl' in selectedCatalogDetails &&
    selectedCatalogDetails.backdropUrl
      ? selectedCatalogDetails.backdropUrl
      : selectedResult?.backdrop_path
      ? `https://image.tmdb.org/t/p/w780${selectedResult.backdrop_path}`
      : '';
  const selectedOverview =
    selectedCatalogDetails && 'overview' in selectedCatalogDetails
      ? selectedCatalogDetails.overview
      : '';
  const selectedGenres =
    selectedCatalogDetails && 'genres' in selectedCatalogDetails
      ? selectedCatalogDetails.genres || []
      : [];
  const savedSelectedMovie =
    selectedResult && selectedIsMovie
      ? movies.find((item) => item.tmdbId === selectedResult.id)
      : undefined;
  const savedSelectedSeries =
    selectedResult && selectedIsTv
      ? tvSeries.find((item) => item.tmdbId === selectedResult.id)
      : undefined;
  const selectedAlreadySaved = Boolean(savedSelectedMovie || savedSelectedSeries);

  const discoverKind: 'movie' | 'tv' | 'person' =
    discoverCategory === 'tv_popular'
      ? 'tv'
      : discoverCategory === 'person_popular'
      ? 'person'
      : 'movie';

  // Reusable Cast & Director Rail Component inside Modals
  const renderCastAndDirectorsSection = () => {
    if (!extraTmdbInfo.directors.length && !extraTmdbInfo.castList.length) return null;

    return (
      <div className="mt-3.5 space-y-2.5 border-t border-rose-200/40 pt-3 dark:border-white/10">
        <div className="flex items-center justify-between">
          <span className="flex items-center gap-1.5 text-[10px] font-black uppercase tracking-wider text-[#8c4f60] dark:text-rose-300">
            <Users className="h-3 w-3 text-rose-500" />
            <span>Sutradara & Pemeran (Klik untuk Profil & Karya)</span>
          </span>
        </div>

        <div className="cinema-snap-carousel flex gap-2 overflow-x-auto pb-1.5 pt-0.5 scrollbar-none">
          {/* Directors First */}
          {extraTmdbInfo.directors.map((dir) => (
            <button
              key={`dir-${dir.id}`}
              type="button"
              onClick={() =>
                void openInteractivePersonModal(dir.id, dir.name, dir.photoUrl, 'Directing')
              }
              className="clay-subcard-3d cinema-snap-item group relative flex w-22 shrink-0 flex-col overflow-hidden rounded-2xl p-1.5 text-left transition hover:-translate-y-0.5"
            >
              <div className="relative aspect-[3/4] w-full overflow-hidden rounded-xl bg-black/15">
                <MoviePoster
                  src={dir.photoUrl}
                  alt={dir.name}
                  fallbackTitle={dir.name}
                  isPerson
                  className="h-full w-full object-cover object-top transition-transform duration-300 group-hover:scale-105"
                />
                <span className="absolute bottom-1 left-1 right-1 truncate rounded-md bg-gradient-to-r from-[#FF5C77] to-[#d9386a] px-1.5 py-0.5 text-center text-[7px] font-black uppercase text-white shadow-2xs z-10">
                  {dir.roleLabel}
                </span>
              </div>
              <p className="mt-1 line-clamp-1 text-[9.5px] font-black text-[#4a1623] group-hover:text-rose-600 dark:text-rose-50">
                {dir.name}
              </p>
              <span className="text-[7.5px] font-bold text-[#8c4f60] dark:text-rose-200/70">
                Lihat Profil
              </span>
            </button>
          ))}

          {/* Actors / Cast */}
          {extraTmdbInfo.castList.map((actor) => (
            <button
              key={`cast-${actor.id}`}
              type="button"
              onClick={() =>
                void openInteractivePersonModal(actor.id, actor.name, actor.photoUrl, 'Acting')
              }
              className="clay-subcard-3d cinema-snap-item group relative flex w-22 shrink-0 flex-col overflow-hidden rounded-2xl p-1.5 text-left transition hover:-translate-y-0.5"
            >
              <div className="relative aspect-[3/4] w-full overflow-hidden rounded-xl bg-black/15">
                <MoviePoster
                  src={actor.photoUrl}
                  alt={actor.name}
                  fallbackTitle={actor.name}
                  isPerson
                  className="h-full w-full object-cover object-top transition-transform duration-300 group-hover:scale-105"
                />
              </div>
              <p className="mt-1 line-clamp-1 text-[9.5px] font-black text-[#4a1623] group-hover:text-rose-600 dark:text-rose-50">
                {actor.name}
              </p>
              <p className="line-clamp-1 text-[8px] font-bold text-[#8c4f60] dark:text-rose-200/70">
                {actor.roleLabel}
              </p>
            </button>
          ))}
        </div>
      </div>
    );
  };

  return (
    <section
      id="film-aktor"
      className="min-h-[70vh] bg-[#fffaf0] px-3.5 py-5 transition-colors dark:bg-[#21151a] sm:px-5 sm:py-9"
    >
      <div className="mx-auto max-w-5xl">
        {/* ====================================================================
            1. HEADER UTAMA (TANPA CONTAINER BOX, SESUAI UKURAN LAMAN LAIN)
           ==================================================================== */}
        <div className="mb-4 flex flex-col gap-3">
          <div className="flex items-center justify-between gap-3 text-left">
            <div className="min-w-0 flex-1 space-y-1">
              <div className="inline-flex items-center gap-1.5 rounded-full border border-rose-200/80 bg-rose-50/80 px-2.5 py-0.5 text-[9.5px] font-bold tracking-[0.16em] uppercase text-[#b84661] shadow-2xs backdrop-blur-xs dark:border-rose-900/60 dark:bg-rose-950/40 dark:text-rose-300">
                <Film className="h-3 w-3" />
                <span>SINEMA & FILMOGRAFI</span>
              </div>
              <h2 className="text-xl font-black tracking-tight text-[#4a1623] dark:text-rose-50 sm:text-3xl">
                Film & Movie Night
              </h2>
              <p className="text-xs text-[#8c5a67] dark:text-rose-300/80 sm:text-sm">
                Koleksi film, serial favorit, dan rencana kencan nonton kita berdua
              </p>
            </div>
            <div className="shrink-0">
              <img
                src="/characters/berdua/Cozy Chibi Cinema Date.webp"
                alt="Cozy Chibi Cinema Date"
                className="h-28 w-28 sm:h-36 sm:w-36 md:h-44 md:w-44 object-contain drop-shadow-xl hover:scale-105 transition-transform duration-300"
                loading="lazy"
              />
            </div>
          </div>

          {/* Segmented Navigation Bar dengan Smooth Spring Pill */}
          <LayoutGroup id="cinema-main-tabs">
            <div className="clay-pill-dock-3d grid grid-cols-5 gap-0.5 sm:gap-1 rounded-full p-1 w-full max-w-md">
              {[
                { id: 'film', label: 'Film', count: movies.length },
                { id: 'serial', label: 'Serial', count: tvSeries.length },
                { id: 'aktor', label: 'Aktor', count: actors.length },
                { id: 'koleksi', label: 'Koleksi', count: localCollections.length },
                { id: 'planner', label: 'Nonton' }
              ].map((tab) => {
                const active = activeTab === tab.id;
                return (
                  <button
                    key={tab.id}
                    type="button"
                    onClick={() => {
                      soundManager.playTap();
                      setActiveTab(tab.id as any);
                      if (tab.id === 'film') {
                        setCatalogType('movie');
                        setDiscoverCategory('trending');
                      } else if (tab.id === 'serial') {
                        setCatalogType('tv');
                        setDiscoverCategory('tv_popular');
                      } else if (tab.id === 'aktor') {
                        setCatalogType('person');
                        setDiscoverCategory('person_popular');
                      }
                    }}
                    className={`relative z-10 flex items-center justify-center gap-0.5 rounded-full py-1 sm:py-1.5 px-1 sm:px-2 text-[9.5px] sm:text-[10.5px] font-extrabold transition-colors ${
                      active
                        ? 'text-white'
                        : 'text-[#753546] hover:text-[#4a1623] dark:text-rose-200/80'
                    }`}
                  >
                    {active && (
                      <motion.span
                        layoutId="cinema-active-pill"
                        transition={{ type: 'spring', stiffness: 420, damping: 30 }}
                        className="absolute inset-0 -z-10 rounded-full bg-gradient-to-r from-[#FF5C77] to-[#d9386a] shadow-xs"
                      />
                    )}
                    <span className="truncate">{tab.label}</span>
                    {tab.count !== undefined && (
                      <span className="text-[8.5px] opacity-80">({tab.count})</span>
                    )}
                  </button>
                );
              })}
            </div>
          </LayoutGroup>
        </div>

        {/* Status Alerts */}
        {metadataSyncState === 'missing-key' && (
          <div className="mb-3 flex items-center gap-2 rounded-2xl bg-amber-100/70 px-3.5 py-2 text-[10.5px] font-bold text-amber-900 dark:bg-amber-950/40 dark:text-amber-200">
            <AlertCircle className="h-4 w-4 shrink-0" />
            <span>
              TMDB API key belum dikonfigurasi. Tambahkan <code>VITE_TMDB_API_KEY</code> ke file{' '}
              <code>.env</code> agar poster & sinopsis aktif.
            </span>
          </div>
        )}
        {catalogSyncError && (
          <div className="mb-3 flex items-center gap-2 rounded-2xl bg-rose-100/70 px-3.5 py-2 text-[10.5px] font-bold text-rose-800 dark:bg-rose-950/40 dark:text-rose-200">
            <AlertCircle className="h-4 w-4 shrink-0" />
            <span>Sinkronisasi katalog gagal: {catalogSyncError}</span>
          </div>
        )}

        {/* ====================================================================
            2. COMPACT SMART TMDB SEARCH & DISCOVERY BAR (FOR FILM, SERIAL & AKTOR)
           ==================================================================== */}
        {(activeTab === 'film' || activeTab === 'serial' || activeTab === 'aktor') && (
          <div className="clay-card-3d mb-3 sm:mb-4 rounded-2xl p-2.5 sm:p-3 transition-all">
            {/* Elevated Search Bar with Integrated Jelajahi Button */}
            <form
              className="relative"
              onSubmit={(e) => {
                e.preventDefault();
                void handleCatalogSearch(catalogType, catalogQuery, forceOriginalQuery);
              }}
            >
              <div className="relative flex items-center gap-1.5 sm:gap-2">
                <div className="relative flex-1 flex items-center">
                  <Search className="pointer-events-none absolute left-3 sm:left-3.5 h-3.5 sm:h-4 w-3.5 sm:w-4 text-rose-400" />
                  <input
                    type="text"
                    value={catalogQuery}
                    onChange={(e) => {
                      setForceOriginalQuery(false);
                      setCatalogQuery(e.target.value);
                    }}
                    placeholder={
                      catalogType === 'person'
                        ? 'Cari nama aktor / sutradara di TMDB...'
                        : catalogType === 'tv'
                        ? 'Cari serial TV / drakor di TMDB...'
                        : 'Cari & tambah film dari TMDB...'
                    }
                    className="h-9 sm:h-10 w-full rounded-xl border border-rose-200/90 bg-white/95 pl-9 sm:pl-10 pr-16 text-xs font-bold text-[#4a1623] shadow-inner placeholder:text-[#8c4f60]/55 focus:border-rose-400 focus:outline-none dark:border-white/15 dark:bg-black/35 dark:text-rose-50 dark:placeholder:text-rose-200/40"
                  />
                  {catalogQuery && (
                    <button
                      type="button"
                      onClick={() => {
                        setCatalogQuery('');
                        setForceOriginalQuery(false);
                      }}
                      className="absolute right-2.5 flex h-5 w-5 items-center justify-center rounded-full bg-rose-100 text-rose-600 hover:bg-rose-200 dark:bg-white/10 dark:text-rose-200"
                      title="Bersihkan"
                    >
                      <X className="h-3 w-3" />
                    </button>
                  )}
                </div>

                <button
                  type="submit"
                  className="flex h-9 sm:h-10 items-center justify-center gap-1 rounded-xl bg-gradient-to-r from-[#FF5C77] to-[#d9386a] px-3 sm:px-4 text-xs font-black text-white shadow-2xs active:scale-95 shrink-0"
                >
                  <Search className="h-3.5 w-3.5 sm:hidden" />
                  <span className="hidden sm:inline">Cari</span>
                </button>

                {hasTmdbKey && (
                  <button
                    type="button"
                    onClick={() => {
                      soundManager.playTap();
                      setShowDiscoverFeed((prev) => !prev);
                    }}
                    title={showDiscoverFeed ? 'Tutup Rekomendasi' : 'Jelajahi Tren & Rekomendasi TMDB'}
                    className={`flex h-9 sm:h-10 items-center gap-1 rounded-xl px-2 sm:px-3 text-[10px] sm:text-xs font-black transition-all active:scale-95 shrink-0 ${
                      showDiscoverFeed
                        ? 'bg-rose-500 text-white shadow-xs'
                        : 'clay-subcard-3d text-[#7a3444] dark:text-rose-200'
                    }`}
                  >
                    <Compass className="h-3 w-3 sm:h-3.5 sm:w-3.5" />
                    <span className="hidden xs:inline">Jelajahi</span>
                    {showDiscoverFeed ? (
                      <ChevronUp className="h-2.5 w-2.5 sm:h-3 sm:w-3" />
                    ) : (
                      <ChevronDown className="h-2.5 w-2.5 sm:h-3 sm:w-3" />
                    )}
                  </button>
                )}
              </div>
            </form>

            {/* Sub-bar: Catalog Type Selector & Live Sync Badge */}
            <div className="mt-2 flex items-center justify-between gap-2 flex-wrap">
              <div className="flex items-center gap-1 overflow-x-auto scrollbar-none">
                {[
                  { id: 'movie', label: 'Film', icon: Film },
                  { id: 'tv', label: 'Serial TV', icon: Tv },
                  { id: 'person', label: 'Aktor & Sutradara', icon: Users }
                ].map((type) => {
                  const active = catalogType === type.id;
                  const Icon = type.icon;
                  return (
                    <button
                      key={type.id}
                      type="button"
                      onClick={() => {
                        soundManager.playTap();
                        setCatalogType(type.id as any);
                        setForceOriginalQuery(false);
                      }}
                      className={`flex shrink-0 items-center gap-1 rounded-full px-2.5 py-0.5 text-[9px] font-extrabold transition-all active:scale-95 ${
                        active
                          ? 'bg-rose-500/20 text-rose-700 dark:bg-rose-500/30 dark:text-rose-200 font-black ring-1 ring-rose-400/50'
                          : 'text-[#8c4f60] hover:bg-rose-500/10 dark:text-rose-200/70'
                      }`}
                    >
                      <Icon className="h-2.5 w-2.5" />
                      <span>{type.label}</span>
                    </button>
                  );
                })}
              </div>

              <div className="flex items-center gap-1.5 text-[8.5px] font-bold text-[#8c4f60] dark:text-rose-300/80">
                <button
                  type="button"
                  onClick={() => {
                    soundManager.playTap();
                    void triggerMetadataRefresh(true);
                  }}
                  title="Sinkronkan ulang metadata TMDB"
                  className="inline-flex items-center gap-1 rounded-full bg-emerald-500/15 px-1.5 py-0.5 font-black text-emerald-700 hover:bg-emerald-500/25 dark:text-emerald-300"
                >
                  <RefreshCw
                    className={`h-2 w-2 ${
                      metadataSyncState === 'loading' || catalogLoading ? 'animate-spin' : ''
                    }`}
                  />
                  <span>{catalogLoading ? 'Mencari...' : 'TMDB Tersambung'}</span>
                </button>
              </div>
            </div>

          {/* GOOGLE-STYLE SMART SPELLCHECK BANNER ("Mungkin maksud Anda..." & "Tetap telusuri...") */}
          <AnimatePresence>
            {(autoCorrectedTo || didYouMeanSuggestion) && (
              <motion.div
                initial={{ opacity: 0, y: -4 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, y: -4 }}
                className="mt-2 flex flex-wrap items-center justify-between gap-2 rounded-xl border border-rose-200/60 bg-rose-50/70 px-3 py-1.5 text-[10.5px] dark:border-white/10 dark:bg-white/5"
              >
                {autoCorrectedTo && autoCorrectedFrom ? (
                  <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                    <span className="font-semibold text-[#6e2438] dark:text-rose-200">
                      Menampilkan hasil untuk{' '}
                      <button
                        type="button"
                        onClick={() => {
                          soundManager.playTap();
                          setCatalogQuery(autoCorrectedTo);
                          setForceOriginalQuery(false);
                        }}
                        className="font-black italic text-rose-600 underline decoration-rose-400 decoration-2 underline-offset-2 dark:text-rose-300"
                      >
                        {autoCorrectedTo}
                      </button>
                    </span>
                    <span className="text-[10px] font-semibold text-[#8c4f60] dark:text-rose-300/80">
                      Tetap telusuri untuk:{' '}
                      <button
                        type="button"
                        onClick={() => {
                          soundManager.playTap();
                          setForceOriginalQuery(true);
                          void handleCatalogSearch(catalogType, autoCorrectedFrom, true);
                        }}
                        className="font-extrabold text-[#4a1623] underline hover:text-rose-600 dark:text-rose-100"
                      >
                        {autoCorrectedFrom}
                      </button>
                    </span>
                  </div>
                ) : didYouMeanSuggestion ? (
                  <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                    <span className="font-semibold text-[#6e2438] dark:text-rose-200">
                      Mungkin maksud Anda:{' '}
                      <button
                        type="button"
                        onClick={() => {
                          soundManager.playTap();
                          setCatalogQuery(didYouMeanSuggestion);
                          setForceOriginalQuery(false);
                        }}
                        className="font-black italic text-rose-600 underline decoration-rose-400 decoration-2 underline-offset-2 dark:text-rose-300"
                      >
                        {didYouMeanSuggestion}
                      </button>
                    </span>
                    {!forceOriginalQuery && (
                      <span className="text-[10px] text-[#8c4f60] dark:text-rose-300/75">
                        Tetap telusuri:{' '}
                        <button
                          type="button"
                          onClick={() => {
                            soundManager.playTap();
                            setDidYouMeanSuggestion(null);
                            setForceOriginalQuery(true);
                          }}
                          className="font-extrabold underline"
                        >
                          {catalogQuery}
                        </button>
                      </span>
                    )}
                  </div>
                ) : null}
              </motion.div>
            )}
          </AnimatePresence>

          {catalogError && (
            <div className="mt-2 flex items-center justify-between gap-2 rounded-xl bg-red-500/10 px-3 py-1.5 text-[10.5px] font-bold text-red-600 dark:text-red-300">
              <span>{catalogError}</span>
              {didYouMeanSuggestion && (
                <button
                  type="button"
                  onClick={() => {
                    setCatalogQuery(didYouMeanSuggestion);
                    setForceOriginalQuery(false);
                  }}
                  className="shrink-0 rounded-full bg-rose-600 px-2.5 py-0.5 text-[9.5px] font-black text-white"
                >
                  Cari "{didYouMeanSuggestion}"
                </button>
              )}
            </div>
          )}

          {/* Live Search Results Rail */}
          <AnimatePresence>
            {catalogKind && catalogResults.length > 0 && (
              <motion.div
                initial={{ opacity: 0, height: 0 }}
                animate={{ opacity: 1, height: 'auto' }}
                exit={{ opacity: 0, height: 0 }}
                className="mt-3 overflow-hidden border-t border-rose-200/40 pt-2.5 dark:border-white/10"
              >
                <div className="mb-2 flex items-center justify-between text-[10px] font-black uppercase text-[#8c4f60] dark:text-rose-300">
                  <span>Hasil Pencarian TMDB ({catalogResults.length})</span>
                  <button
                    type="button"
                    onClick={() => {
                      setCatalogResults([]);
                      setCatalogQuery('');
                    }}
                    className="rounded-full bg-rose-500/10 px-2.5 py-0.5 text-[9px] hover:bg-rose-500/20"
                  >
                    Tutup Hasil
                  </button>
                </div>

                <div className="cinema-snap-carousel flex gap-2.5 overflow-x-auto pb-1.5 pt-0.5 scrollbar-none">
                  {catalogResults.map((result) => {
                    const isMovie = catalogKind === 'movie';
                    const isTv = catalogKind === 'tv';
                    const movie = isMovie ? mapMovieSearchResult(result) : null;
                    const series = isTv ? mapTvSearchResult(result) : null;
                    const person = !isMovie && !isTv ? mapPersonSearchResult(result) : null;
                    const title = movie?.title ?? series?.title ?? person?.name ?? '';
                    const image = movie?.posterUrl ?? series?.posterUrl ?? person?.photoUrl ?? '';
                    const year =
                      movie?.year ??
                      (result.first_air_date ? Number(result.first_air_date.slice(0, 4)) : undefined);
                    const alreadySaved =
                      (isMovie && movies.some((m) => m.tmdbId === result.id)) ||
                      (isTv && tvSeries.some((s) => s.tmdbId === result.id)) ||
                      (!isMovie && !isTv && actors.some((a) => a.tmdbId === result.id));

                    return (
                      <div
                        key={result.id}
                        onClick={() => void openCatalogResult(catalogKind, result)}
                        className="clay-subcard-3d cinema-snap-item group relative flex w-24 sm:w-28 shrink-0 cursor-pointer flex-col overflow-hidden rounded-2xl p-1.5 text-left transition hover:-translate-y-0.5"
                      >
                        <div className="relative aspect-[2/3] w-full overflow-hidden rounded-xl bg-black/15">
                          <MoviePoster
                            src={image}
                            alt={title}
                            fallbackTitle={title}
                            isPerson={!isMovie && !isTv}
                            className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                          />
                          {result.vote_average ? (
                            <span className="absolute top-1 left-1 flex items-center gap-0.5 rounded-full bg-black/70 px-1.5 py-0.5 text-[7.5px] font-black text-amber-300 backdrop-blur-xs">
                              <Star className="h-2 w-2 fill-amber-400 text-amber-400" />
                              {result.vote_average.toFixed(1)}
                            </span>
                          ) : null}

                          <button
                            type="button"
                            disabled={alreadySaved || addingCatalogId === result.id}
                            onClick={(e) => {
                              e.stopPropagation();
                              if (!alreadySaved)
                                void quickAddFromTmdb(catalogKind, result, 'watchlist');
                            }}
                            title={alreadySaved ? 'Sudah tersimpan' : 'Tambah ke Koleksi'}
                            className={`absolute bottom-1 right-1 flex h-6 w-6 items-center justify-center rounded-full shadow-md transition active:scale-90 ${
                              alreadySaved
                                ? 'bg-emerald-500 text-white'
                                : 'bg-gradient-to-b from-[#ff6b98] to-[#d9386a] text-white'
                            }`}
                          >
                            {alreadySaved ? (
                              <Check className="h-3 w-3 stroke-[3]" />
                            ) : (
                              <Plus className="h-3 w-3 stroke-[3]" />
                            )}
                          </button>
                        </div>
                        <div className="p-1">
                          <p className="line-clamp-1 text-[10px] font-black text-[#4a1623] dark:text-rose-50">
                            {title}
                          </p>
                          <span className="text-[8.5px] font-bold text-[#8c4f60] dark:text-rose-200/70">
                            {year || (catalogKind === 'person' ? 'Profil Tokoh' : 'TMDB')}
                          </span>
                        </div>
                      </div>
                    );
                  })}
                </div>
              </motion.div>
            )}
          </AnimatePresence>

          {/* Streaming Discovery Rails (Trending / Bioskop / Indo / Top Rated / Serial / Aktor) */}
          <AnimatePresence>
            {showDiscoverFeed && !catalogResults.length && hasTmdbKey && (
              <motion.div
                initial={{ opacity: 0, height: 0 }}
                animate={{ opacity: 1, height: 'auto' }}
                exit={{ opacity: 0, height: 0 }}
                className="mt-2.5 overflow-hidden border-t border-rose-200/40 pt-2.5 dark:border-white/10"
              >
                <div className="mb-2 flex items-center gap-1 overflow-x-auto pb-0.5 scrollbar-none">
                  {[
                    { id: 'trending', label: 'Trending Minggu Ini', icon: Flame },
                    { id: 'now_playing', label: 'Tayang di Bioskop', icon: Film },
                    { id: 'indo_popular', label: 'Sinema Indonesia', icon: Globe },
                    { id: 'top_rated', label: 'Rating Tertinggi', icon: Award },
                    { id: 'tv_popular', label: 'Serial Populer', icon: Tv },
                    { id: 'person_popular', label: 'Aktor & Sutradara', icon: Users }
                  ].map((cat) => {
                    const active = discoverCategory === cat.id;
                    const Icon = cat.icon;
                    return (
                      <button
                        key={cat.id}
                        type="button"
                        onClick={() => {
                          soundManager.playTap();
                          setDiscoverCategory(cat.id as DiscoverCategory);
                        }}
                        className={`flex shrink-0 items-center gap-1 rounded-full px-2.5 py-1 text-[9px] font-extrabold transition-all ${
                          active
                            ? 'bg-gradient-to-r from-[#FF5C77] to-[#d9386a] text-white shadow-2xs'
                            : 'bg-rose-500/10 text-[#6e2438] hover:bg-rose-500/20 dark:bg-white/5 dark:text-rose-200'
                        }`}
                      >
                        <Icon className="h-2.5 w-2.5" />
                        <span>{cat.label}</span>
                      </button>
                    );
                  })}
                </div>

                {discoverLoading ? (
                  <div className="flex gap-2 overflow-x-hidden pb-1 pt-0.5">
                    {Array.from({ length: 6 }).map((_, i) => (
                      <div
                        key={i}
                        className="h-[172px] w-[88px] sm:w-[104px] shrink-0 animate-pulse rounded-2xl bg-rose-200/40 dark:bg-white/5"
                      />
                    ))}
                  </div>
                ) : (
                  <div className="cinema-snap-carousel flex gap-2 overflow-x-auto pb-1 pt-0.5 scrollbar-none">
                    {discoverItems.map((item) => {
                      const title = item.title || item.name || 'TMDB';
                      const imgPath =
                        discoverKind === 'person' ? item.profile_path : item.poster_path;
                      const imgUrl = imgPath ? `https://image.tmdb.org/t/p/w342${imgPath}` : '';
                      const year = (item.release_date || item.first_air_date || '').slice(0, 4);
                      const alreadySaved =
                        (discoverKind === 'movie' && movies.some((m) => m.tmdbId === item.id)) ||
                        (discoverKind === 'tv' && tvSeries.some((s) => s.tmdbId === item.id)) ||
                        (discoverKind === 'person' && actors.some((a) => a.tmdbId === item.id));

                      return (
                        <div
                          key={item.id}
                          onClick={() => void openCatalogResult(discoverKind, item)}
                          className="clay-subcard-3d cinema-snap-item group relative w-[88px] sm:w-[104px] shrink-0 cursor-pointer overflow-hidden rounded-2xl p-1 text-left transition-transform hover:-translate-y-0.5"
                        >
                          <div className="relative aspect-[2/3] w-full overflow-hidden rounded-xl bg-black/15">
                            <MoviePoster
                              src={imgUrl}
                              alt={title}
                              fallbackTitle={title}
                              isPerson={discoverKind === 'person'}
                              className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                            />

                            {item.vote_average ? (
                              <span className="absolute top-1 left-1 flex items-center gap-0.5 rounded-full bg-black/70 px-1 py-0.5 text-[7.5px] font-black text-amber-300 backdrop-blur-xs">
                                <Star className="h-2 w-2 fill-amber-400 text-amber-400" />
                                {item.vote_average.toFixed(1)}
                              </span>
                            ) : null}

                            <button
                              type="button"
                              disabled={alreadySaved || addingCatalogId === item.id}
                              onClick={(e) => {
                                e.stopPropagation();
                                if (!alreadySaved)
                                  void quickAddFromTmdb(discoverKind, item, 'watchlist');
                              }}
                              title={alreadySaved ? 'Sudah ada di koleksi' : 'Tambah ke Wishlist'}
                              className={`absolute bottom-1 right-1 flex h-5 w-5 items-center justify-center rounded-full shadow-md transition active:scale-90 ${
                                alreadySaved
                                  ? 'bg-emerald-500 text-white'
                                  : 'bg-gradient-to-b from-[#ff6b98] to-[#d9386a] text-white'
                              }`}
                            >
                              {alreadySaved ? (
                                <Check className="h-2.5 w-2.5 stroke-[3]" />
                              ) : (
                                <Plus className="h-2.5 w-2.5 stroke-[3]" />
                              )}
                            </button>
                          </div>
                          <div className="mt-1 px-0.5">
                            <p className="line-clamp-1 text-[9px] font-black text-[#4a1623] dark:text-rose-50">
                              {title}
                            </p>
                            {year && (
                              <span className="block text-[7.5px] font-bold text-[#8c4f60] dark:text-rose-200/65">
                                {year}
                              </span>
                            )}
                          </div>
                        </div>
                      );
                    })}
                  </div>
                )}
              </motion.div>
            )}
          </AnimatePresence>
        </div>
      )}

        {/* ====================================================================
            3. TAB CONTENT (STREAMING LAYOUT)
           ==================================================================== */}
        <AnimatePresence mode="wait">
          {/* ==================== TAB 1: FILM LIST ==================== */}
          {activeTab === 'film' && (
            <motion.div
              key="tab-film"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.15 }}
              className="space-y-3"
            >
              {/* Netflix / Disney+ Style Compact Spotlight Hero Banner */}
              {currentSpotlight && movieFilter === 'all' && !localFilterQuery && (
                <div className="relative overflow-hidden rounded-[1.6rem] border border-rose-200/60 bg-[#230912] text-white shadow-lg dark:border-white/10">
                  <div className="relative h-44 sm:h-52 w-full overflow-hidden">
                    <MoviePoster
                      src={currentSpotlight.backdropUrl || currentSpotlight.posterUrl}
                      alt={currentSpotlight.title}
                      priority
                      className="h-full w-full object-cover object-center opacity-65 transition-all duration-700"
                    />
                    <div className="absolute inset-0 bg-gradient-to-t from-[#1a050d] via-[#1a050d]/55 to-transparent pointer-events-none" />
                    <div className="absolute inset-0 bg-gradient-to-r from-[#1a050d]/90 via-[#1a050d]/40 to-transparent pointer-events-none" />
                  </div>

                  <div className="absolute inset-0 flex flex-col justify-end p-3.5 sm:p-5 text-left">
                    <div className="flex items-center gap-1.5">
                      <span className="inline-flex items-center gap-1 rounded-md bg-rose-600 px-2 py-0.5 text-[8px] font-black uppercase tracking-wider text-white">
                        <Sparkles className="h-2.5 w-2.5" />
                        <span>Sorotan Koleksi</span>
                      </span>
                      {currentSpotlight.tmdbRating && (
                        <span className="inline-flex items-center gap-0.5 rounded-md bg-black/60 px-1.5 py-0.5 text-[8.5px] font-black text-amber-300 backdrop-blur-xs">
                          <Star className="h-2.5 w-2.5 fill-amber-400 text-amber-400" />
                          <span>{currentSpotlight.tmdbRating.toFixed(1)}</span>
                        </span>
                      )}
                      {currentSpotlight.year && (
                        <span className="text-[9.5px] font-bold text-rose-100/80">
                          {currentSpotlight.year}
                        </span>
                      )}
                    </div>

                    <h3 className="mt-1 line-clamp-1 text-base sm:text-xl font-black tracking-tight text-white">
                      {currentSpotlight.title}
                    </h3>
                    <p className="mt-0.5 max-w-xl line-clamp-2 text-[10px] sm:text-xs font-medium text-rose-100/85">
                      {currentSpotlight.overview ||
                        'Klik untuk melihat pemeran, sutradara, trailer resmi, dan beri rating bersama.'}
                    </p>

                    <div className="mt-2.5 flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2">
                        <button
                          type="button"
                          onClick={() => {
                            soundManager.playTap();
                            setSelectedMovie(currentSpotlight);
                          }}
                          className="inline-flex items-center gap-1.5 rounded-full bg-white px-3.5 py-1.5 text-[10px] font-black text-[#3b0a18] shadow-md transition active:scale-95 hover:bg-rose-50"
                        >
                          <Play className="h-3 w-3 fill-current" />
                          <span>Detail & Trailer</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => handleQuickPlanMovie(currentSpotlight)}
                          className="inline-flex items-center gap-1 rounded-full border border-white/30 bg-white/15 px-3 py-1.5 text-[10px] font-extrabold text-white backdrop-blur-xs transition active:scale-95 hover:bg-white/25"
                        >
                          <Calendar className="h-3 w-3" />
                          <span>Jadwalkan</span>
                        </button>
                      </div>

                      {spotlightCandidates.length > 1 && (
                        <div className="flex items-center gap-1">
                          <button
                            type="button"
                            onClick={() =>
                              setSpotlightIndex(
                                (i) =>
                                  (i - 1 + spotlightCandidates.length) % spotlightCandidates.length
                              )
                            }
                            className="flex h-6 w-6 items-center justify-center rounded-full bg-black/50 text-white hover:bg-black/75"
                          >
                            <ChevronLeft className="h-3.5 w-3.5" />
                          </button>
                          <button
                            type="button"
                            onClick={() =>
                              setSpotlightIndex((i) => (i + 1) % spotlightCandidates.length)
                            }
                            className="flex h-6 w-6 items-center justify-center rounded-full bg-black/50 text-white hover:bg-black/75"
                          >
                            <ChevronRight className="h-3.5 w-3.5" />
                          </button>
                        </div>
                      )}
                    </div>
                  </div>
                </div>
              )}

              {/* Refined Filter & Control Toolbar */}
              <div className="clay-subcard-3d flex flex-col gap-2 rounded-2xl p-2 sm:p-2.5 shadow-2xs">
                {/* Row 1: Watcher Tabs with Dynamic Counts + Quick Actions */}
                <div className="flex items-center justify-between gap-1.5 flex-wrap sm:flex-nowrap">
                  <div className="flex items-center gap-1 overflow-x-auto pb-0.5 scrollbar-none">
                    {[
                      { id: 'all', label: 'Semua', count: movieCounts.all },
                      { id: 'together', label: 'Berdua', count: movieCounts.together },
                      { id: 'savero', label: 'Savero', count: movieCounts.savero },
                      { id: 'soffie', label: 'Soffie', count: movieCounts.soffie },
                      { id: 'watchlist', label: 'Watchlist', count: movieCounts.watchlist }
                    ].map((f) => {
                      const active = movieFilter === f.id;
                      return (
                        <button
                          key={f.id}
                          type="button"
                          onClick={() => {
                            soundManager.playTap();
                            setMovieFilter(f.id as any);
                          }}
                          className={`flex shrink-0 items-center gap-1 rounded-full px-2.5 py-1 text-[10px] font-extrabold transition-all active:scale-95 ${
                            active
                              ? 'bg-gradient-to-r from-[#FF5C77] to-[#d9386a] text-white shadow-2xs'
                              : 'bg-rose-500/10 text-[#6e2438] hover:bg-rose-500/15 dark:bg-white/5 dark:text-rose-100'
                          }`}
                        >
                          {f.id === 'together' && (
                            <div className="flex items-center -space-x-1.5">
                              <img
                                src="/characters/expressions/savero/bahagia.webp"
                                alt=""
                                className="h-3.5 w-3.5 rounded-full object-cover object-top scale-125"
                              />
                              <img
                                src="/characters/expressions/soffie/gemas-sayang.webp"
                                alt=""
                                className="h-3.5 w-3.5 rounded-full object-cover object-top scale-125"
                              />
                            </div>
                          )}
                          {f.id === 'savero' && (
                            <img
                              src="/characters/expressions/savero/bahagia.webp"
                              alt="Savero"
                              className="h-3.5 w-3.5 rounded-full object-cover object-top scale-125"
                            />
                          )}
                          {f.id === 'soffie' && (
                            <img
                              src="/characters/expressions/soffie/gemas-sayang.webp"
                              alt="Soffie"
                              className="h-3.5 w-3.5 rounded-full object-cover object-top scale-125"
                            />
                          )}
                          {f.id === 'watchlist' && (
                            <Bookmark className="h-2.5 w-2.5 fill-current" />
                          )}
                          <span>{f.label}</span>
                          <span className={`text-[8.5px] font-black ${active ? 'opacity-90' : 'opacity-60'}`}>
                            ({f.count})
                          </span>
                        </button>
                      );
                    })}
                  </div>

                  {/* Right Actions: Randomizer + Sort + Grid Density + Local Search Toggle */}
                  <div className="flex items-center gap-1 shrink-0 ml-auto sm:ml-0">
                    <button
                      type="button"
                      onClick={() => {
                        soundManager.playTap();
                        setShowLocalSearch((p) => !p);
                      }}
                      title="Saring koleksi tersimpan"
                      className={`flex h-6 sm:h-7 items-center justify-center gap-1 rounded-full px-2 text-[9.5px] font-black transition-all active:scale-95 ${
                        showLocalSearch || localFilterQuery
                          ? 'bg-rose-600 text-white shadow-2xs'
                          : 'bg-rose-500/10 text-rose-700 hover:bg-rose-500/20 dark:bg-white/10 dark:text-rose-200'
                      }`}
                    >
                      <Search className="h-3 w-3" />
                      <span className="hidden md:inline">Saring</span>
                    </button>

                    <button
                      type="button"
                      onClick={handlePickRandomMovie}
                      disabled={!movies.length || isSpinningRandom}
                      title="Pilih acak film dari Watchlist"
                      className="flex h-6 sm:h-7 items-center gap-1 rounded-full bg-rose-500/15 px-2 sm:px-2.5 text-[9.5px] font-black text-rose-700 hover:bg-rose-500/25 active:scale-95 dark:bg-rose-500/25 dark:text-rose-200"
                    >
                      <Shuffle className={`h-2.5 w-2.5 ${isSpinningRandom ? 'animate-spin' : ''}`} />
                      <span className="hidden xs:inline">Acak</span>
                    </button>

                    <div className="flex h-6 sm:h-7 items-center gap-1 rounded-full bg-white/80 dark:bg-white/10 px-2 text-[9.5px] font-extrabold text-[#7a3444] dark:text-rose-200 shrink-0 shadow-2xs">
                      <ListFilter className="h-2.5 w-2.5 text-rose-500" />
                      <select
                        value={sortBy}
                        onChange={(e) => setSortBy(e.target.value as any)}
                        className="bg-transparent font-extrabold text-[#4a1623] focus:outline-none dark:text-rose-50 cursor-pointer text-[9.5px]"
                      >
                        <option value="date" className="dark:bg-[#2b0c16]">
                          Tanggal
                        </option>
                        <option value="rating" className="dark:bg-[#2b0c16]">
                          Rating
                        </option>
                        <option value="title" className="dark:bg-[#2b0c16]">
                          Judul
                        </option>
                      </select>
                    </div>

                    <button
                      type="button"
                      onClick={() => {
                        soundManager.playTap();
                        setCompactGrid((p) => !p);
                      }}
                      title={compactGrid ? 'Tampilan 2 Kolom' : 'Tampilan 3 Kolom Compact'}
                      className="flex h-6 sm:h-7 w-6 sm:w-7 items-center justify-center rounded-full bg-white/80 text-[#7a3444] shadow-2xs dark:bg-white/10 dark:text-rose-200 sm:hidden"
                    >
                      {compactGrid ? (
                        <Grid className="h-3 w-3" />
                      ) : (
                        <LayoutGrid className="h-3 w-3" />
                      )}
                    </button>
                  </div>
                </div>

                {/* Row 2: Local Search Input (Expandable) */}
                <AnimatePresence>
                  {(showLocalSearch || localFilterQuery) && (
                    <motion.div
                      initial={{ opacity: 0, height: 0 }}
                      animate={{ opacity: 1, height: 'auto' }}
                      exit={{ opacity: 0, height: 0 }}
                      className="relative flex items-center overflow-hidden border-t border-rose-200/40 pt-1.5 dark:border-white/10"
                    >
                      <Search className="pointer-events-none absolute left-3 h-3.5 w-3.5 text-rose-400" />
                      <input
                        type="text"
                        value={localFilterQuery}
                        onChange={(e) => setLocalFilterQuery(e.target.value)}
                        placeholder="Saring judul film di koleksi kita..."
                        autoFocus={showLocalSearch && !localFilterQuery}
                        className="h-7 w-full rounded-full border border-rose-200/70 bg-white/90 pl-8 pr-8 text-[10px] font-bold text-[#4a1623] placeholder:text-[#8c4f60]/50 focus:border-rose-400 focus:outline-none dark:border-white/10 dark:bg-black/30 dark:text-rose-100"
                      />
                      {localFilterQuery && (
                        <button
                          type="button"
                          onClick={() => setLocalFilterQuery('')}
                          className="absolute right-2.5 flex h-4 w-4 items-center justify-center rounded-full bg-rose-200/70 text-rose-700 hover:bg-rose-300 dark:bg-white/10 dark:text-rose-300"
                          title="Hapus saringan"
                        >
                          <X className="h-2.5 w-2.5" />
                        </button>
                      )}
                    </motion.div>
                  )}
                </AnimatePresence>

                {/* Row 3: Genre Chips (Smooth full-width scrollable rail) */}
                {availableGenres.length > 1 && (
                  <div className="flex items-center gap-1 overflow-x-auto border-t border-rose-200/30 pt-1.5 scrollbar-none dark:border-white/5">
                    <span className="text-[8px] font-black uppercase tracking-wider text-[#8c4f60] dark:text-rose-300/70 shrink-0 mr-0.5">
                      Genre:
                    </span>
                    {availableGenres.map((genre) => {
                      const active = selectedGenre === genre;
                      return (
                        <button
                          key={genre}
                          type="button"
                          onClick={() => {
                            soundManager.playTap();
                            setSelectedGenre(genre);
                          }}
                          className={`shrink-0 rounded-full px-2.5 py-0.5 text-[8.5px] font-extrabold transition-all active:scale-95 ${
                            active
                              ? 'bg-[#4a1623] text-white shadow-2xs dark:bg-rose-200 dark:text-[#210710]'
                              : 'bg-rose-500/10 text-[#7a3444] hover:bg-rose-500/15 dark:bg-white/5 dark:text-rose-200/80'
                          }`}
                        >
                          {genre}
                        </button>
                      );
                    })}
                  </div>
                )}
              </div>

              {/* Poster Grid */}
              <div
                className={`grid gap-2 sm:gap-3 ${
                  compactGrid
                    ? 'grid-cols-3 sm:grid-cols-4 md:grid-cols-5 lg:grid-cols-6'
                    : 'grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6'
                }`}
              >
                {filteredMovies.map((movie) => {
                  const isTogether = movie.status === 'together';
                  const isSavero = movie.status === 'savero';
                  const isSoffie = movie.status === 'soffie';
                  const coupleAvg =
                    movie.ratingSavero && movie.ratingSoffie
                      ? ((movie.ratingSavero + movie.ratingSoffie) / 2).toFixed(1)
                      : movie.ratingSavero || movie.ratingSoffie || null;

                  return (
                    <div
                      key={movie.id}
                      onClick={() => {
                        soundManager.playTap();
                        setSelectedMovie(movie);
                      }}
                      className="clay-card-3d group relative flex cursor-pointer flex-col justify-between overflow-hidden rounded-[1.25rem] p-1.5 transition-all duration-300 hover:-translate-y-1 shadow-2xs hover:shadow-md"
                    >
                      <div className="relative aspect-[2/3] w-full overflow-hidden rounded-[1rem] bg-black/15 shadow-inner">
                        <MoviePoster
                          src={movie.posterUrl}
                          alt={movie.title}
                          fallbackTitle={movie.title}
                          className="h-full w-full object-cover transition-transform duration-500 group-hover:scale-105"
                        />

                        <div className="pointer-events-none absolute inset-0 bg-gradient-to-t from-black/75 via-transparent to-black/25" />

                        {/* Status Badges */}
                        <div className="absolute top-1.5 left-1.5 flex items-center gap-1">
                          {isTogether && (
                            <div
                              className="flex items-center -space-x-1.5 drop-shadow-md"
                              title="Ditonton Berdua"
                            >
                              <div className="h-5 w-5 overflow-hidden rounded-full border border-white bg-amber-50">
                                <img
                                  src="/characters/expressions/savero/bahagia.webp"
                                  alt="Savero"
                                  className="h-full w-full object-cover object-top scale-125"
                                />
                              </div>
                              <div className="h-5 w-5 overflow-hidden rounded-full border border-white bg-rose-50">
                                <img
                                  src="/characters/expressions/soffie/gemas-sayang.webp"
                                  alt="Soffie"
                                  className="h-full w-full object-cover object-top scale-125"
                                />
                              </div>
                            </div>
                          )}
                          {isSavero && (
                            <div
                              className="h-5 w-5 overflow-hidden rounded-full border border-white bg-emerald-50 shadow-xs"
                              title="Ditonton Savero"
                            >
                              <img
                                src="/characters/expressions/savero/bahagia.webp"
                                alt="Savero"
                                className="h-full w-full object-cover object-top scale-125"
                              />
                            </div>
                          )}
                          {isSoffie && (
                            <div
                              className="h-5 w-5 overflow-hidden rounded-full border border-white bg-rose-50 shadow-xs"
                              title="Ditonton Soffie"
                            >
                              <img
                                src="/characters/expressions/soffie/gemas-sayang.webp"
                                alt="Soffie"
                                className="h-full w-full object-cover object-top scale-125"
                              />
                            </div>
                          )}
                          {movie.status === 'watchlist' && (
                            <span className="flex h-4.5 items-center gap-0.5 rounded-full bg-gradient-to-r from-amber-500 to-amber-600 px-1.5 text-[7px] font-black uppercase text-white shadow-xs">
                              <Bookmark className="h-2 w-2 fill-current" />
                              <span>Wishlist</span>
                            </span>
                          )}
                        </div>

                        {movie.tmdbRating && (
                          <div className="absolute top-1.5 right-1.5 flex items-center gap-0.5 rounded-full bg-black/65 px-1.5 py-0.5 text-[8px] font-black text-amber-300 backdrop-blur-xs">
                            <Star className="h-2 w-2 fill-amber-400 text-amber-400" />
                            <span>{movie.tmdbRating.toFixed(1)}</span>
                          </div>
                        )}

                        {coupleAvg && (
                          <div className="absolute bottom-1.5 left-1.5 flex items-center gap-0.5 rounded-full bg-rose-600/85 px-1.5 py-0.5 text-[8px] font-black text-white backdrop-blur-xs">
                            <Heart className="h-2 w-2 fill-white" />
                            <span>{coupleAvg}</span>
                          </div>
                        )}
                      </div>

                      <div className="p-1 pt-1.5 text-left">
                        <h4 className="line-clamp-1 text-[10.5px] sm:text-xs font-black text-[#4a1623] group-hover:text-rose-600 dark:text-rose-50">
                          {movie.title}
                        </h4>
                        <div className="mt-0.5 flex items-center justify-between text-[8.5px] font-bold text-[#8c4f60] dark:text-rose-200/75">
                          <span>{movie.year || 'Film'}</span>
                          {movie.genres?.[0] && (
                            <span className="truncate max-w-[60%] opacity-80">
                              {movie.genres[0]}
                            </span>
                          )}
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>

              {filteredMovies.length === 0 && (
                <div className="clay-card-3d rounded-[2rem] p-8 text-center">
                  <Film className="mx-auto mb-2 h-8 w-8 text-rose-400" />
                  <h4 className="text-sm font-black text-[#4a1623] dark:text-rose-50">
                    Belum ada film yang sesuai
                  </h4>
                  <p className="mt-0.5 text-xs text-[#8c4f60] dark:text-rose-200/75">
                    Gunakan kotak Pencarian Pintar TMDB di atas untuk menambahkan film.
                  </p>
                </div>
              )}
            </motion.div>
          )}

          {/* ==================== TAB 2: SERIAL TV (DENGAN EPISODE TRACKER) ==================== */}
          {activeTab === 'serial' && (
            <motion.div
              key="tab-serial"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.15 }}
              className="space-y-3"
            >
              {tvSeries.length === 0 ? (
                <div className="clay-card-3d rounded-[2rem] p-8 text-center">
                  <Tv className="mx-auto mb-2 h-8 w-8 text-rose-400" />
                  <h4 className="text-sm font-black text-[#4a1623] dark:text-rose-50">
                    Belum ada serial TV
                  </h4>
                  <p className="mt-0.5 text-xs text-[#8c4f60] dark:text-rose-200/75">
                    Cari serial TV di TMDB untuk melacak daftar episode per season bersama.
                  </p>
                </div>
              ) : (
                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
                  {tvSeries.map((rawSeries) => {
                    const series = rawSeries as ExtendedTvSeries;
                    const watchedCount = series.watchedEpisodeKeys
                      ? series.watchedEpisodeKeys.length
                      : series.watchedEpisodes;
                    const pct = series.totalEpisodes
                      ? Math.min(100, Math.round((watchedCount / series.totalEpisodes) * 100))
                      : 0;
                    const isCompleted =
                      series.totalEpisodes > 0 && watchedCount >= series.totalEpisodes;

                    return (
                      <div
                        key={series.id}
                        onClick={() => {
                          soundManager.playTap();
                          setSelectedSeries(series);
                        }}
                        className="clay-card-3d group flex cursor-pointer flex-col justify-between rounded-[1.6rem] p-3.5 transition hover:-translate-y-0.5"
                      >
                        <div className="flex gap-3">
                          <div className="relative h-28 w-20 shrink-0 overflow-hidden rounded-xl bg-black/15 shadow-sm">
                            <MoviePoster
                              src={series.posterUrl}
                              alt={series.title}
                              fallbackTitle={series.title}
                              className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                            />
                            {series.tmdbRating && (
                              <span className="absolute top-1 left-1 flex items-center gap-0.5 rounded-full bg-black/70 px-1.5 py-0.5 text-[7.5px] font-black text-amber-300">
                                <Star className="h-2 w-2 fill-amber-400 text-amber-400" />
                                {series.tmdbRating.toFixed(1)}
                              </span>
                            )}
                          </div>

                          <div className="min-w-0 flex-1 text-left">
                            <div className="flex items-center justify-between gap-1">
                              <span className="text-[8.5px] font-black uppercase text-rose-600 dark:text-rose-300">
                                {series.totalSeasons} Season • {series.totalEpisodes} Ep
                              </span>
                              <span
                                className={`rounded-full px-2 py-0.5 text-[8px] font-extrabold uppercase ${
                                  series.status === 'watchlist'
                                    ? 'bg-amber-100 text-amber-800 dark:bg-amber-950 dark:text-amber-300'
                                    : isCompleted
                                    ? 'bg-emerald-100 text-emerald-800 dark:bg-emerald-950 dark:text-emerald-300'
                                    : 'bg-rose-100 text-rose-700 dark:bg-rose-950 dark:text-rose-300'
                                }`}
                              >
                                {series.status === 'watchlist'
                                  ? 'Wishlist'
                                  : isCompleted
                                  ? 'Tamat'
                                  : 'Ditonton'}
                              </span>
                            </div>

                            <h4 className="mt-0.5 line-clamp-1 text-sm font-black text-[#4a1623] group-hover:text-rose-600 dark:text-rose-50">
                              {series.title}
                            </h4>
                            <p className="mt-0.5 line-clamp-2 text-[10px] font-medium text-[#6b3140] dark:text-rose-200/80">
                              {series.overview || 'Klik untuk membuka daftar semua episode.'}
                            </p>

                            <div className="mt-2 space-y-1">
                              <div className="flex justify-between text-[9.5px] font-extrabold text-[#4a1623] dark:text-rose-50">
                                <span>
                                  {watchedCount} / {series.totalEpisodes || '?'} Episode
                                </span>
                                <span>{pct}%</span>
                              </div>
                              <div className="h-1.5 w-full overflow-hidden rounded-full bg-rose-200/60 dark:bg-white/10">
                                <div
                                  className="h-full rounded-full bg-gradient-to-r from-rose-500 to-amber-400 transition-all duration-300"
                                  style={{ width: `${pct}%` }}
                                />
                              </div>
                            </div>
                          </div>
                        </div>

                        <div className="mt-2.5 flex items-center justify-between gap-2 border-t border-rose-200/40 pt-2 dark:border-white/10">
                          <span className="inline-flex items-center gap-1 text-[9.5px] font-extrabold text-rose-600 dark:text-rose-300">
                            <Layers className="h-3 w-3" />
                            <span>Buka Daftar Episode & Pemeran</span>
                          </span>
                          <ChevronRight className="h-3.5 w-3.5 text-rose-500 transition-transform group-hover:translate-x-0.5" />
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </motion.div>
          )}

          {/* ==================== TAB 3: AKTOR & SUTRADARA FAVORIT ==================== */}
          {activeTab === 'aktor' && (
            <motion.div
              key="tab-aktor"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.15 }}
            >
              {actors.length === 0 ? (
                <div className="clay-card-3d rounded-[2rem] p-8 text-center">
                  <Users className="mx-auto mb-2 h-8 w-8 text-rose-400" />
                  <h4 className="text-sm font-black text-[#4a1623] dark:text-rose-50">
                    Belum ada aktor atau sutradara
                  </h4>
                  <p className="mt-0.5 text-xs text-[#8c4f60] dark:text-rose-200/75">
                    Klik poster pemeran/sutradara di dalam detail film atau cari di TMDB.
                  </p>
                </div>
              ) : (
                <div className="grid grid-cols-3 gap-2.5 sm:grid-cols-4 md:grid-cols-5">
                  {actors.map((actor) => (
                    <div
                      key={actor.id}
                      onClick={() => {
                        if (actor.tmdbId) {
                          void openInteractivePersonModal(
                            actor.tmdbId,
                            actor.name,
                            actor.photoUrl,
                            'Acting'
                          );
                        }
                      }}
                      className="clay-card-3d group flex cursor-pointer flex-col justify-between rounded-[1.4rem] p-2 transition hover:-translate-y-0.5"
                    >
                      <div>
                        <div className="relative mb-1.5 aspect-[3/4] w-full overflow-hidden rounded-[1rem] bg-black/15">
                          <MoviePoster
                            src={actor.photoUrl}
                            alt={actor.name}
                            fallbackTitle={actor.name}
                            isPerson
                            className="h-full w-full object-cover object-top transition-transform duration-300 group-hover:scale-105"
                          />
                        </div>
                        <h4 className="line-clamp-1 text-[10.5px] sm:text-xs font-black text-[#4a1623] group-hover:text-rose-600 dark:text-rose-50">
                          {actor.name}
                        </h4>
                        <p className="line-clamp-1 text-[8.5px] font-semibold text-[#8c4f60] dark:text-rose-200/70">
                          {actor.birthPlace || 'Klik untuk filmografi'}
                        </p>
                      </div>

                      <div
                        className="mt-2 flex items-center justify-between border-t border-rose-200/40 pt-1.5 dark:border-white/10"
                        onClick={(e) => e.stopPropagation()}
                      >
                        <span className="text-[8.5px] font-black text-[#5c2432] dark:text-rose-100">
                          {actor.likedBy || 'Berdua'}
                        </span>
                        <div className="flex items-center gap-1">
                          <button
                            type="button"
                            onClick={() => {
                              soundManager.playPop();
                              const nextLikedBy =
                                actor.likedBy === 'Berdua'
                                  ? 'Savero'
                                  : actor.likedBy === 'Savero'
                                  ? 'Soffie'
                                  : 'Berdua';
                              void onToggleActorLike(actor.id, nextLikedBy);
                            }}
                            className="clay-subcard-3d flex h-5 items-center gap-0.5 rounded-full px-1.5 text-rose-500 active:scale-90"
                            title="Ganti penyuka"
                          >
                            <Heart className="h-2.5 w-2.5 fill-rose-500" />
                          </button>
                          {onRemoveActor && (
                            <button
                              type="button"
                              onClick={() => {
                                if (window.confirm(`Hapus "${actor.name}" dari daftar favorit?`)) {
                                  soundManager.playClose();
                                  void onRemoveActor(actor);
                                }
                              }}
                              className="flex h-5 w-5 items-center justify-center rounded-full bg-red-50 text-red-500 dark:bg-red-950/40 dark:text-red-300"
                            >
                              <Trash2 className="h-2.5 w-2.5" />
                            </button>
                          )}
                        </div>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </motion.div>
          )}

          {/* ==================== TAB 4: KOLEKSI FRANCHISE ==================== */}
          {activeTab === 'koleksi' && (
            <motion.div
              key="tab-koleksi"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.15 }}
              className="grid grid-cols-1 gap-3.5 sm:grid-cols-2 lg:grid-cols-3"
            >
              {localCollections.map((col) => {
                const total = col.movieTitles.length;
                const watched = col.movieTitles.filter((t) =>
                  movies.some(
                    (m) => m.title.toLowerCase().includes(t.toLowerCase()) && m.status === 'together'
                  )
                ).length;
                const pct = total ? Math.round((watched / total) * 100) : 0;

                return (
                  <div
                    key={col.id}
                    className="clay-card-3d flex flex-col justify-between rounded-[1.8rem] p-4"
                  >
                    <div>
                      <div className="mb-1.5 flex items-center justify-between">
                        <span className="text-[9.5px] font-black uppercase tracking-wider text-rose-600 dark:text-rose-300">
                          Franchise Marathon
                        </span>
                        {col.isTargetThisYear && (
                          <span className="inline-flex items-center gap-1 rounded-full bg-amber-400 px-2.5 py-0.5 text-[8.5px] font-black text-amber-950 uppercase">
                            <Award className="h-2.5 w-2.5" />
                            <span>Target</span>
                          </span>
                        )}
                      </div>
                      <h4 className="text-base font-black text-[#4a1623] dark:text-rose-50">
                        {col.name}
                      </h4>
                      <p className="mt-1 text-xs font-semibold text-[#8c4f60] dark:text-rose-200/80">
                        {col.description}
                      </p>

                      <div className="my-3 space-y-1">
                        <div className="flex justify-between text-[11px] font-extrabold text-[#4a1623] dark:text-rose-50">
                          <span>
                            {watched} dari {total} film
                          </span>
                          <span>{pct}%</span>
                        </div>
                        <div className="h-2 w-full overflow-hidden rounded-full bg-rose-200/60 dark:bg-white/10">
                          <div
                            className="h-full rounded-full bg-gradient-to-r from-rose-500 to-amber-400"
                            style={{ width: `${pct}%` }}
                          />
                        </div>
                      </div>

                      <ul className="space-y-1 text-xs font-semibold text-[#6b3140] dark:text-rose-100/80">
                        {col.movieTitles.map((t, idx) => {
                          const matchedMovie = movies.find((m) =>
                            m.title.toLowerCase().includes(t.toLowerCase())
                          );
                          const isDone = matchedMovie?.status === 'together';

                          return (
                            <li
                              key={idx}
                              onClick={() => {
                                if (matchedMovie) {
                                  setSelectedMovie(matchedMovie);
                                } else {
                                  setCatalogType('movie');
                                  setCatalogQuery(t);
                                  void handleCatalogSearch('movie', t);
                                }
                              }}
                              className="flex cursor-pointer items-center justify-between gap-1.5 rounded-lg px-1.5 py-1 hover:bg-rose-500/10"
                            >
                              <div className="flex min-w-0 items-center gap-1.5">
                                {isDone ? (
                                  <CheckCircle className="h-3.5 w-3.5 shrink-0 text-emerald-500" />
                                ) : (
                                  <span className="text-[9.5px] font-black text-rose-400">
                                    {idx + 1}.
                                  </span>
                                )}
                                <span
                                  className={`truncate ${isDone ? 'line-through opacity-70' : ''}`}
                                >
                                  {t}
                                </span>
                              </div>
                              <span className="shrink-0 text-[8.5px] font-extrabold text-rose-500">
                                {matchedMovie ? 'Detail' : 'Cari TMDB'}
                              </span>
                            </li>
                          );
                        })}
                      </ul>
                    </div>

                    <button
                      type="button"
                      onClick={() => handleToggleCollectionTarget(col.id)}
                      className={`mt-4 w-full rounded-full py-2 text-xs font-extrabold shadow-xs transition active:scale-95 ${
                        col.isTargetThisYear
                          ? 'clay-subcard-3d text-[#7a3444] dark:text-rose-200'
                          : 'bg-gradient-to-b from-[#ff6b98] to-[#d9386a] text-white'
                      }`}
                    >
                      {col.isTargetThisYear ? 'Batalkan Target Tahun Ini' : 'Jadikan Target Tahun Ini'}
                    </button>
                  </div>
                );
              })}
            </motion.div>
          )}

          {/* ==================== TAB 5: MOVIE NIGHT PLANNER ==================== */}
          {activeTab === 'planner' && (
            <motion.div
              key="tab-planner"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.15 }}
              className="clay-card-3d mx-auto max-w-lg rounded-[2.2rem] p-5 sm:p-6 text-center"
            >
              <span className="text-[9.5px] font-black tracking-[0.2em] uppercase text-rose-500 dark:text-rose-300">
                KENCAN BIOSKOP & RUMAH
              </span>
              <h3 className="mt-0.5 text-xl font-black text-[#4a1623] dark:text-rose-50">
                Movie Night Planner
              </h3>
              <p className="mt-0.5 mb-4 text-xs font-semibold text-[#8c4f60] dark:text-rose-200/80">
                Atur jadwal, camilan, dan minuman untuk kencan nonton berdua.
              </p>

              {movieNightPlan && movieNightPlan.status === 'confirmed' && (
                <div className="mb-4 flex items-center justify-between rounded-2xl border border-emerald-400/40 bg-emerald-50/70 p-2.5 text-left dark:border-emerald-500/20 dark:bg-emerald-950/30">
                  <div className="flex items-center gap-2">
                    <span className="flex h-6 w-6 items-center justify-center rounded-lg bg-emerald-500 text-white shadow-2xs">
                      <CheckCircle className="h-3.5 w-3.5" />
                    </span>
                    <div>
                      <span className="block text-[8.5px] font-black uppercase text-emerald-800 dark:text-emerald-300">
                        JADWAL SAAT INI TERKONFIRMASI
                      </span>
                      <span className="block text-[11px] font-extrabold text-[#2a131b] dark:text-rose-100">
                        {movieNightPlan.movieTitle}
                      </span>
                    </div>
                  </div>

                  <button
                    type="button"
                    onClick={handleCancelPlan}
                    className="rounded-full bg-red-500/10 px-2.5 py-1 text-[9.5px] font-black text-red-600 hover:bg-red-500/20 dark:bg-red-500/20 dark:text-red-300 transition"
                  >
                    Batalkan
                  </button>
                </div>
              )}

              <div className="space-y-3.5 text-left text-xs">
                <div>
                  <label className="mb-1 block font-extrabold text-[#4a1623] dark:text-rose-100">
                    Film Target
                  </label>
                  <select
                    value={plannedMovie?.id ?? ''}
                    onChange={(e) => setPlannedMovieId(e.target.value)}
                    className="w-full rounded-2xl border border-rose-200/80 bg-white px-3.5 py-2 font-bold text-[#4a1623] dark:border-white/15 dark:bg-[#1f070f] dark:text-rose-100 focus:outline-none focus:border-rose-400"
                  >
                    {!movies.length && <option value="">Tambahkan film terlebih dahulu</option>}
                    {movies.map((m) => (
                      <option key={m.id} value={m.id}>
                        {m.title}
                      </option>
                    ))}
                  </select>

                  {plannedMovie && (
                    <div className="mt-2 flex items-center gap-3 rounded-2xl border border-rose-200/50 bg-white/70 p-2 shadow-2xs dark:border-white/10 dark:bg-black/20">
                      <div className="h-16 w-11 shrink-0 overflow-hidden rounded-xl bg-black/10 shadow-xs">
                        <MoviePoster
                          src={plannedMovie.posterUrl}
                          alt={plannedMovie.title}
                          fallbackTitle={plannedMovie.title}
                          className="h-full w-full object-cover"
                        />
                      </div>
                      <div className="min-w-0 flex-1">
                        <p className="truncate text-xs font-black text-[#4a1623] dark:text-rose-50">
                          {plannedMovie.title}
                        </p>
                        <div className="flex items-center gap-1.5 text-[10px] font-bold text-[#8c4f60] dark:text-rose-200/75">
                          <span>{plannedMovie.year || 'Film'}</span>
                          {plannedMovie.tmdbRating && (
                            <span className="inline-flex items-center gap-0.5 text-amber-600 dark:text-amber-300">
                              <Star className="h-2.5 w-2.5 fill-current" />
                              {plannedMovie.tmdbRating.toFixed(1)}
                            </span>
                          )}
                        </div>
                      </div>
                    </div>
                  )}
                </div>

                <div>
                  <label className="mb-1 block font-extrabold text-[#4a1623] dark:text-rose-100">
                    Jadwal Tanggal & Waktu
                  </label>
                  <input
                    type="datetime-local"
                    value={plannedDate}
                    onChange={(e) => setPlannedDate(e.target.value)}
                    className="w-full rounded-2xl border border-rose-200/80 bg-white px-3.5 py-2 font-bold text-[#4a1623] dark:border-white/15 dark:bg-[#1f070f] dark:text-rose-100 focus:outline-none focus:border-rose-400"
                  />
                </div>

                <div>
                  <label className="mb-1 block font-extrabold text-[#4a1623] dark:text-rose-100">
                    Camilan & Minuman
                  </label>
                  <input
                    type="text"
                    value={plannedSnack}
                    onChange={(e) => setPlannedSnack(e.target.value)}
                    placeholder="Popcorn & Matcha Latte"
                    className="w-full rounded-2xl border border-rose-200/80 bg-white px-3.5 py-2 font-bold text-[#4a1623] dark:border-rose-200/15 dark:bg-[#1f070f] dark:text-rose-100 focus:outline-none focus:border-rose-400"
                  />
                  <div className="mt-1.5 flex gap-1 overflow-x-auto pb-0.5 scrollbar-none">
                    {SNACK_PRESETS.map((preset) => (
                      <button
                        key={preset}
                        type="button"
                        onClick={() => setPlannedSnack(preset)}
                        className="inline-flex shrink-0 items-center gap-1 rounded-full bg-rose-500/10 px-2.5 py-0.5 text-[9px] font-bold text-[#6e2438] hover:bg-rose-500/20 dark:bg-white/10 dark:text-rose-200"
                      >
                        <Utensils className="h-2.5 w-2.5 text-rose-500" />
                        <span>{preset}</span>
                      </button>
                    ))}
                  </div>
                </div>

                <div>
                  <label className="mb-1.5 block font-extrabold text-[#4a1623] dark:text-rose-100">
                    Direncanakan Oleh
                  </label>
                  <div className="grid grid-cols-3 gap-2">
                    {[
                      { id: 'Berdua', label: 'Berdua' },
                      { id: 'Savero', label: 'Savero' },
                      { id: 'Soffie', label: 'Soffie' }
                    ].map((p) => {
                      const active = plannedBy === p.id;
                      return (
                        <button
                          key={p.id}
                          type="button"
                          onClick={() => {
                            soundManager.playTap();
                            setPlannedBy(p.id as any);
                          }}
                          className={`flex items-center justify-center gap-1.5 rounded-xl p-2 font-extrabold text-[10.5px] transition-all active:scale-95 border ${
                            active
                              ? 'bg-rose-500/15 border-rose-400 text-rose-600 dark:bg-rose-500/25 dark:text-rose-300'
                              : 'border-rose-200/50 bg-white/60 text-[#6e2438] hover:bg-rose-50 dark:border-white/10 dark:bg-white/5 dark:text-rose-200'
                          }`}
                        >
                          <span>{p.label}</span>
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div className="pt-2">
                  <button
                    type="button"
                    onClick={handleConfirmPlan}
                    className="w-full flex items-center justify-center gap-2 rounded-full bg-gradient-to-r from-[#FF5C77] to-[#d9386a] py-3 text-xs font-black text-white shadow-md transition active:scale-95"
                  >
                    <Sparkles className="h-4 w-4" />
                    <span>
                      {movieNightPlan && movieNightPlan.status === 'confirmed'
                        ? 'Perbarui Konfirmasi Jadwal Kencan'
                        : 'Konfirmasi Jadwal Kencan Nonton'}
                    </span>
                  </button>
                </div>

                {confirmNotice && (
                  <motion.div
                    initial={{ opacity: 0, y: 8 }}
                    animate={{ opacity: 1, y: 0 }}
                    className="mt-3 flex flex-col items-center gap-2 rounded-2xl bg-emerald-500/15 p-3 text-center text-[11px] font-extrabold text-emerald-800 dark:bg-emerald-500/20 dark:text-emerald-200 border border-emerald-500/30"
                  >
                    <div className="flex items-center gap-1.5">
                      <CheckCircle className="h-4 w-4 shrink-0 text-emerald-600 dark:text-emerald-400" />
                      <span>{confirmNotice}</span>
                    </div>
                    {onNavigateToHome && (
                      <button
                        type="button"
                        onClick={() => {
                          soundManager.playTap();
                          onNavigateToHome();
                        }}
                        className="inline-flex items-center gap-1 rounded-full bg-emerald-600 px-3.5 py-1 text-[10.5px] font-black text-white shadow-2xs"
                      >
                        <span>Lihat Hasil di Beranda</span>
                        <ChevronRight className="h-3 w-3" />
                      </button>
                    )}
                  </motion.div>
                )}
              </div>
            </motion.div>
          )}
        </AnimatePresence>

        {/* ====================================================================
            MODAL 1: TMDB ITEM DETAILS (DENGAN CAST, DIRECTOR & SEASON PREVIEW)
           ==================================================================== */}
        <AnimatePresence>
          {selectedCatalogResult && (
            <motion.div
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/75 p-3 backdrop-blur-md"
              onClick={() => setSelectedCatalogResult(null)}
            >
              <motion.div
                initial={{ scale: 0.92, y: 18 }}
                animate={{ scale: 1, y: 0 }}
                exit={{ scale: 0.92, y: 18 }}
                onClick={(e) => e.stopPropagation()}
                className="clay-card-3d relative my-auto max-h-[88vh] w-full max-w-lg overflow-y-auto rounded-[2.2rem] p-5 text-left shadow-2xl scrollbar-none"
              >
                <CloseButton
                  onClick={() => setSelectedCatalogResult(null)}
                  className="absolute right-3.5 top-3.5 z-20"
                />

                {selectedBackdrop && (
                  <div className="relative -mx-5 -mt-5 mb-3.5 h-40 overflow-hidden rounded-t-[2.2rem] bg-black/30">
                    <MoviePoster
                      src={selectedBackdrop}
                      alt={selectedTitle}
                      priority
                      className="h-full w-full object-cover opacity-85"
                    />
                    <div className="absolute inset-0 bg-gradient-to-t from-[#fffaf0] via-transparent to-black/35 dark:from-[#2c0d18] pointer-events-none" />
                  </div>
                )}

                <div className="flex gap-3.5">
                  <div className="h-36 w-24 shrink-0 overflow-hidden rounded-2xl bg-black/15 shadow-md">
                    <MoviePoster
                      src={selectedPoster}
                      alt={selectedTitle}
                      fallbackTitle={selectedTitle}
                      className="h-full w-full object-cover"
                    />
                  </div>
                  <div className="min-w-0 flex-1 pr-6">
                    <span className="inline-flex items-center gap-1 rounded-full bg-rose-500/15 px-2 py-0.5 text-[8.5px] font-black uppercase tracking-wider text-rose-600 dark:bg-rose-400/20 dark:text-rose-300">
                      <CheckCircle className="h-2.5 w-2.5" />
                      <span>TMDB Resmi</span>
                    </span>
                    <h3 className="mt-1 text-base font-black text-[#4a1623] dark:text-rose-50 sm:text-lg">
                      {selectedTitle}
                    </h3>
                    {catalogDetailsLoading && (
                      <p className="text-[10.5px] text-rose-400">Memuat metadata...</p>
                    )}

                    <div className="mt-1 flex flex-wrap items-center gap-2 text-[10.5px] font-bold text-[#8c4f60] dark:text-rose-200/75">
                      {selectedCatalogDetails && 'year' in selectedCatalogDetails && (
                        <span>{selectedCatalogDetails.year}</span>
                      )}
                      {selectedCatalogDetails &&
                        'tmdbRating' in selectedCatalogDetails &&
                        selectedCatalogDetails.tmdbRating && (
                          <span className="inline-flex items-center gap-0.5 text-amber-600 dark:text-amber-300">
                            <Star className="h-3 w-3 fill-current" />
                            {selectedCatalogDetails.tmdbRating.toFixed(1)}
                          </span>
                        )}
                      {selectedCatalogDetails &&
                        'durationMinutes' in selectedCatalogDetails &&
                        selectedCatalogDetails.durationMinutes && (
                          <span className="inline-flex items-center gap-0.5">
                            <Clock className="h-3 w-3" />
                            {selectedCatalogDetails.durationMinutes}m
                          </span>
                        )}
                    </div>

                    {selectedGenres.length > 0 && (
                      <div className="mt-1.5 flex flex-wrap gap-1">
                        {selectedGenres.slice(0, 4).map((g) => (
                          <span
                            key={g}
                            className="rounded-full bg-rose-500/10 px-2 py-0.5 text-[8px] font-extrabold text-[#6e2438] dark:bg-white/10 dark:text-rose-200"
                          >
                            {g}
                          </span>
                        ))}
                      </div>
                    )}

                    {extraTmdbInfo.providers.length > 0 && (
                      <div className="mt-2 flex items-center gap-1.5">
                        <span className="text-[8.5px] font-extrabold text-[#8c4f60] dark:text-rose-200/75">
                          Tersedia di:
                        </span>
                        <div className="flex items-center gap-1">
                          {extraTmdbInfo.providers.map((p) => (
                            <img
                              key={p.provider_id}
                              src={`https://image.tmdb.org/t/p/w92${p.logo_path}`}
                              alt={p.provider_name}
                              title={p.provider_name}
                              className="h-4.5 w-4.5 rounded-md object-cover shadow-2xs"
                            />
                          ))}
                        </div>
                      </div>
                    )}

                    {extraTmdbInfo.youtubeKey && (
                      <button
                        type="button"
                        onClick={() => setShowInlineTrailer((prev) => !prev)}
                        className="mt-2 inline-flex items-center gap-1 rounded-full bg-red-600 px-3 py-1 text-[9.5px] font-black text-white shadow-xs active:scale-95"
                      >
                        <Play className="h-2.5 w-2.5 fill-white" />
                        <span>{showInlineTrailer ? 'Tutup Trailer' : 'Putar Trailer'}</span>
                      </button>
                    )}
                  </div>
                </div>

                {showInlineTrailer && extraTmdbInfo.youtubeKey && (
                  <div className="mt-3 aspect-video w-full overflow-hidden rounded-2xl bg-black shadow-md">
                    <iframe
                      src={`https://www.youtube.com/embed/${extraTmdbInfo.youtubeKey}?autoplay=1`}
                      title="TMDB Trailer"
                      className="h-full w-full"
                      allowFullScreen
                    />
                  </div>
                )}

                <p className="mt-3 text-[11px] font-medium leading-relaxed text-[#5c2432] dark:text-rose-100/85">
                  {selectedOverview || 'Sinopsis belum tersedia.'}
                </p>

                {/* Sutradara & Pemeran Interaktif */}
                {renderCastAndDirectorsSection()}

                {/* Daftar Episode Preview untuk Serial TV di Katalog TMDB */}
                {selectedIsTv && extraTmdbInfo.seasons.length > 0 && (
                  <div className="mt-3.5 border-t border-rose-200/40 pt-3 dark:border-white/10">
                    <div className="mb-2 flex items-center justify-between gap-2">
                      <span className="flex items-center gap-1.5 text-[10px] font-black uppercase text-[#8c4f60] dark:text-rose-300">
                        <Tv className="h-3 w-3 text-rose-500" />
                        <span>Daftar Episode ({seasonEpisodes.length} Ep)</span>
                      </span>
                      <div className="flex gap-1 overflow-x-auto scrollbar-none">
                        {extraTmdbInfo.seasons.map((s) => (
                          <button
                            key={s.id}
                            type="button"
                            onClick={() => {
                              setActiveSeasonNumber(s.season_number);
                              if (selectedResult?.id) {
                                void loadSeasonEpisodes(selectedResult.id, s.season_number);
                              }
                            }}
                            className={`shrink-0 rounded-full px-2 py-0.5 text-[8.5px] font-extrabold ${
                              activeSeasonNumber === s.season_number
                                ? 'bg-gradient-to-r from-[#FF5C77] to-[#d9386a] text-white'
                                : 'clay-subcard-3d text-[#6e2438] dark:text-rose-200'
                            }`}
                          >
                            S{s.season_number}
                          </button>
                        ))}
                      </div>
                    </div>

                    <div className="max-h-48 space-y-1.5 overflow-y-auto pr-1 scrollbar-none">
                      {seasonEpisodes.map((ep) => (
                        <div
                          key={ep.id}
                          className="clay-subcard-3d flex items-center gap-2.5 rounded-xl p-1.5"
                        >
                          <div className="relative h-12 w-20 shrink-0 overflow-hidden rounded-lg bg-black/20">
                            <MoviePoster
                              src={ep.still_path ? `https://image.tmdb.org/t/p/w300${ep.still_path}` : undefined}
                              alt={ep.name}
                              fallbackTitle={`Ep ${ep.episode_number}`}
                              className="h-full w-full object-cover"
                            />
                          </div>
                          <div className="min-w-0 flex-1">
                            <p className="truncate text-[10px] font-black text-[#4a1623] dark:text-rose-50">
                              {ep.episode_number}. {ep.name}
                            </p>
                            <p className="line-clamp-1 text-[8.5px] text-[#8c4f60] dark:text-rose-200/75">
                              {ep.overview || 'Episode serial TV'}
                            </p>
                          </div>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                {catalogActionError && (
                  <p className="mt-3 text-[11px] font-bold text-red-600">{catalogActionError}</p>
                )}

                <div className="mt-4 flex flex-wrap items-center justify-end gap-2 border-t border-rose-200/50 pt-3 dark:border-white/10">
                  {selectedAlreadySaved ? (
                    <span className="inline-flex items-center gap-1 text-xs font-bold text-emerald-600 dark:text-emerald-400">
                      <CheckCircle className="h-4 w-4" />
                      <span>Sudah ada di koleksi</span>
                    </span>
                  ) : (
                    <>
                      {selectedCatalogResult.kind === 'movie' && (
                        <button
                          type="button"
                          disabled={
                            catalogDetailsLoading ||
                            addingCatalogId === selectedCatalogResult.result.id
                          }
                          onClick={() => void saveSelectedCatalogResult('together')}
                          className="clay-subcard-3d rounded-full px-3.5 py-2 text-xs font-extrabold text-[#6e2438] dark:text-rose-100 active:scale-95"
                        >
                          + Ditonton Berdua
                        </button>
                      )}
                      <button
                        type="button"
                        disabled={
                          catalogDetailsLoading ||
                          addingCatalogId === selectedCatalogResult.result.id
                        }
                        onClick={() => void saveSelectedCatalogResult('watchlist')}
                        className="flex items-center gap-1.5 rounded-full bg-gradient-to-b from-[#ff6b98] to-[#d9386a] px-5 py-2 text-xs font-extrabold text-white shadow-md active:scale-95 disabled:opacity-50"
                      >
                        <Plus className="h-3.5 w-3.5 stroke-[2.75]" />
                        <span>
                          {addingCatalogId ? 'Menyimpan...' : 'Tambah ke Wishlist'}
                        </span>
                      </button>
                    </>
                  )}
                </div>
              </motion.div>
            </motion.div>
          )}
        </AnimatePresence>

        {/* ====================================================================
            MODAL 2: SAVED MOVIE DETAIL MODAL (DENGAN CAST, DIRECTOR & SIMILAR)
           ==================================================================== */}
        <AnimatePresence>
          {selectedMovie && (
            <motion.div
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/75 p-3 backdrop-blur-md"
              onClick={() => setSelectedMovie(null)}
            >
              <motion.div
                initial={{ scale: 0.92, y: 18 }}
                animate={{ scale: 1, y: 0 }}
                exit={{ scale: 0.92, y: 18 }}
                onClick={(e) => e.stopPropagation()}
                className="clay-card-3d relative my-auto max-h-[88vh] w-full max-w-lg overflow-y-auto rounded-[2.2rem] p-5 text-left shadow-2xl scrollbar-none"
              >
                <CloseButton
                  onClick={() => setSelectedMovie(null)}
                  className="absolute right-3.5 top-3.5 z-20"
                />

                {selectedMovie.backdropUrl && (
                  <div className="relative -mx-5 -mt-5 mb-3.5 h-36 overflow-hidden rounded-t-[2.2rem] bg-black/30">
                    <MoviePoster
                      src={selectedMovie.backdropUrl}
                      alt={selectedMovie.title}
                      priority
                      className="h-full w-full object-cover opacity-85"
                    />
                    <div className="absolute inset-0 bg-gradient-to-t from-[#fffaf0] via-transparent to-black/35 dark:from-[#2c0d18] pointer-events-none" />
                  </div>
                )}

                <div className="flex gap-3.5">
                  <div className="h-36 w-24 shrink-0 overflow-hidden rounded-2xl bg-black/15 shadow-md">
                    <MoviePoster
                      src={selectedMovie.posterUrl}
                      alt={selectedMovie.title}
                      fallbackTitle={selectedMovie.title}
                      className="h-full w-full object-cover"
                    />
                  </div>
                  <div className="min-w-0 flex-1 pr-6">
                    <h3 className="text-base font-black text-[#4a1623] dark:text-rose-50 sm:text-lg">
                      {selectedMovie.title}
                    </h3>
                    <div className="mt-0.5 flex flex-wrap items-center gap-2 text-[10.5px] font-bold text-[#8c4f60] dark:text-rose-200/75">
                      <span>{selectedMovie.year || 'Film'}</span>
                      {selectedMovie.tmdbRating && (
                        <span className="inline-flex items-center gap-0.5 text-amber-600 dark:text-amber-300">
                          <Star className="h-3 w-3 fill-current" />
                          {selectedMovie.tmdbRating.toFixed(1)}
                        </span>
                      )}
                      {selectedMovie.durationMinutes && (
                        <span className="inline-flex items-center gap-0.5">
                          <Clock className="h-3 w-3" />
                          {selectedMovie.durationMinutes}m
                        </span>
                      )}
                    </div>

                    {extraTmdbInfo.providers.length > 0 && (
                      <div className="mt-1.5 flex items-center gap-1.5">
                        <span className="text-[8.5px] font-extrabold text-[#8c4f60] dark:text-rose-200/75">
                          Streaming:
                        </span>
                        <div className="flex items-center gap-1">
                          {extraTmdbInfo.providers.map((p) => (
                            <img
                              key={p.provider_id}
                              src={`https://image.tmdb.org/t/p/w92${p.logo_path}`}
                              alt={p.provider_name}
                              title={p.provider_name}
                              className="h-4.5 w-4.5 rounded-md object-cover shadow-2xs"
                            />
                          ))}
                        </div>
                      </div>
                    )}

                    <div className="mt-2 flex flex-wrap items-center gap-1.5">
                      {extraTmdbInfo.youtubeKey && (
                        <button
                          type="button"
                          onClick={() => setShowInlineTrailer((prev) => !prev)}
                          className="inline-flex items-center gap-1 rounded-full bg-red-600 px-2.5 py-1 text-[9.5px] font-black text-white shadow-2xs active:scale-95"
                        >
                          <Play className="h-2.5 w-2.5 fill-white" />
                          <span>{showInlineTrailer ? 'Tutup Trailer' : 'Trailer'}</span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => handleQuickPlanMovie(selectedMovie)}
                        className="inline-flex items-center gap-1 rounded-full bg-amber-500/20 px-2.5 py-1 text-[9.5px] font-black text-amber-900 dark:text-amber-200 active:scale-95"
                      >
                        <Calendar className="h-2.5 w-2.5" />
                        <span>Jadwalkan Nonton</span>
                      </button>
                    </div>
                  </div>
                </div>

                {showInlineTrailer && extraTmdbInfo.youtubeKey && (
                  <div className="mt-3 aspect-video w-full overflow-hidden rounded-2xl bg-black shadow-md">
                    <iframe
                      src={`https://www.youtube.com/embed/${extraTmdbInfo.youtubeKey}?autoplay=1`}
                      title={selectedMovie.title}
                      className="h-full w-full"
                      allowFullScreen
                    />
                  </div>
                )}

                <p className="mt-2.5 text-[11px] font-medium leading-relaxed text-[#5c2432] dark:text-rose-100/85">
                  {selectedMovie.overview || 'Sinopsis belum tersedia.'}
                </p>

                {/* Sutradara & Pemeran Interaktif (Bisa Diklik) */}
                {renderCastAndDirectorsSection()}

                {/* Status, Rating & Catatan */}
                <div className="mt-4 space-y-3 text-xs border-t border-rose-200/50 pt-3 dark:border-white/10">
                  <div>
                    <label className="mb-1.5 block font-extrabold text-[#4a1623] dark:text-rose-100">
                      Status Nonton
                    </label>
                    <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
                      {[
                        { id: 'together', label: 'Berdua', isTogether: true },
                        { id: 'savero', label: 'Savero', isSavero: true },
                        { id: 'soffie', label: 'Soffie', isSoffie: true },
                        { id: 'watchlist', label: 'Wishlist', isWatchlist: true }
                      ].map((st) => {
                        const active = selectedMovie.status === st.id;
                        return (
                          <button
                            key={st.id}
                            type="button"
                            onClick={() => {
                              soundManager.playTap();
                              setSelectedMovie({
                                ...selectedMovie,
                                status: st.id as any,
                                watchedDate:
                                  st.id !== 'watchlist' && !selectedMovie.watchedDate
                                    ? new Date().toISOString().slice(0, 10)
                                    : selectedMovie.watchedDate
                              });
                            }}
                            className={`flex items-center justify-center gap-1.5 rounded-xl p-2 font-extrabold text-[10.5px] transition-all active:scale-95 border ${
                              active
                                ? 'bg-gradient-to-r from-rose-500/20 to-pink-500/20 border-rose-400 text-rose-600 dark:bg-rose-500/30 dark:text-rose-200'
                                : 'border-rose-200/50 bg-white/60 text-[#6e2438] hover:bg-rose-50 dark:border-white/10 dark:bg-white/5 dark:text-rose-200'
                            }`}
                          >
                            {st.isWatchlist && (
                              <Bookmark className="h-3.5 w-3.5 fill-amber-500 text-amber-500" />
                            )}
                            <span>{st.label}</span>
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  <div className="grid grid-cols-2 gap-2.5">
                    <div className="rounded-2xl border border-rose-200/50 bg-rose-50/50 p-2.5 dark:border-white/10 dark:bg-white/5">
                      <div className="mb-1.5 flex items-center gap-1.5">
                        <div className="h-5 w-5 overflow-hidden rounded-full border border-emerald-400 bg-emerald-50">
                          <img
                            src="/characters/expressions/savero/bahagia.webp"
                            alt="Savero"
                            className="h-full w-full object-cover object-top scale-125"
                          />
                        </div>
                        <span className="text-[10.5px] font-black text-[#4a1623] dark:text-rose-100">
                          Rating Savero
                        </span>
                      </div>
                      <HeartRating
                        rating={selectedMovie.ratingSavero || 0}
                        interactive
                        size={16}
                        onChange={(val) =>
                          setSelectedMovie({ ...selectedMovie, ratingSavero: val })
                        }
                      />
                    </div>

                    <div className="rounded-2xl border border-rose-200/50 bg-rose-50/50 p-2.5 dark:border-white/10 dark:bg-white/5">
                      <div className="mb-1.5 flex items-center gap-1.5">
                        <div className="h-5 w-5 overflow-hidden rounded-full border border-rose-400 bg-rose-50">
                          <img
                            src="/characters/expressions/soffie/gemas-sayang.webp"
                            alt="Soffie"
                            className="h-full w-full object-cover object-top scale-125"
                          />
                        </div>
                        <span className="text-[10.5px] font-black text-[#4a1623] dark:text-rose-100">
                          Rating Soffie
                        </span>
                      </div>
                      <HeartRating
                        rating={selectedMovie.ratingSoffie || 0}
                        interactive
                        size={16}
                        onChange={(val) =>
                          setSelectedMovie({ ...selectedMovie, ratingSoffie: val })
                        }
                      />
                    </div>
                  </div>

                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                    <div>
                      <label className="mb-1 block font-extrabold">Tanggal Nonton</label>
                      <input
                        type="date"
                        value={selectedMovie.watchedDate || ''}
                        onChange={(e) =>
                          setSelectedMovie({ ...selectedMovie, watchedDate: e.target.value })
                        }
                        className="w-full rounded-xl border border-rose-200/80 bg-white px-3 py-2 font-bold text-[#4a1623] dark:border-white/15 dark:bg-[#1f070f] dark:text-rose-100"
                      />
                    </div>
                    <div>
                      <label className="mb-1 block font-extrabold">Catatan & Kesan Nonton</label>
                      <input
                        type="text"
                        value={selectedMovie.notes || ''}
                        onChange={(e) =>
                          setSelectedMovie({ ...selectedMovie, notes: e.target.value })
                        }
                        placeholder="Bagian paling seru..."
                        className="w-full rounded-xl border border-rose-200/80 bg-white px-3 py-2 font-bold text-[#4a1623] dark:border-white/15 dark:bg-[#1f070f] dark:text-rose-100"
                      />
                    </div>
                  </div>
                </div>

                <div className="mt-4 flex flex-wrap items-center justify-between gap-2 border-t border-rose-200/50 pt-3 dark:border-white/10">
                  <button
                    type="button"
                    onClick={async () => {
                      if (window.confirm(`Hapus "${selectedMovie.title}" dari koleksi?`)) {
                        soundManager.playClose();
                        await onRemoveMovie(selectedMovie);
                        setSelectedMovie(null);
                      }
                    }}
                    className="flex items-center gap-1.5 rounded-full border border-red-200 bg-red-50/90 px-3.5 py-2 text-xs font-extrabold text-red-600 dark:border-red-500/20 dark:bg-red-950/40 dark:text-red-300"
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                    <span>Hapus</span>
                  </button>

                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => setSelectedMovie(null)}
                      className="clay-subcard-3d rounded-full px-4 py-2 text-xs font-extrabold text-[#7a3444] dark:text-rose-200"
                    >
                      Batal
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        soundManager.playSuccess();
                        void onUpdateMovie(selectedMovie);
                        setSelectedMovie(null);
                      }}
                      className="rounded-full bg-gradient-to-b from-[#ff6b98] to-[#d9386a] px-5 py-2 text-xs font-extrabold text-white shadow-md active:scale-95"
                    >
                      Simpan Perubahan
                    </button>
                  </div>
                </div>
              </motion.div>
            </motion.div>
          )}
        </AnimatePresence>

        {/* ====================================================================
            MODAL 3: SAVED TV SERIES DETAIL & PER-EPISODE INTERACTIVE TRACKER
           ==================================================================== */}
        <AnimatePresence>
          {selectedSeries && (
            <motion.div
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/75 p-3 backdrop-blur-md"
              onClick={() => setSelectedSeries(null)}
            >
              <motion.div
                initial={{ scale: 0.92, y: 18 }}
                animate={{ scale: 1, y: 0 }}
                exit={{ scale: 0.92, y: 18 }}
                onClick={(e) => e.stopPropagation()}
                className="clay-card-3d relative my-auto max-h-[88vh] w-full max-w-lg overflow-y-auto rounded-[2.2rem] p-5 text-left shadow-2xl scrollbar-none"
              >
                <CloseButton
                  onClick={() => setSelectedSeries(null)}
                  className="absolute right-3.5 top-3.5 z-20"
                />

                <div className="flex gap-3.5">
                  <div className="h-36 w-24 shrink-0 overflow-hidden rounded-2xl bg-black/15 shadow-md">
                    <MoviePoster
                      src={selectedSeries.posterUrl}
                      alt={selectedSeries.title}
                      fallbackTitle={selectedSeries.title}
                      className="h-full w-full object-cover"
                    />
                  </div>
                  <div className="min-w-0 flex-1 pr-6">
                    <span className="inline-flex items-center gap-1 rounded-full bg-rose-500/15 px-2 py-0.5 text-[8.5px] font-black uppercase text-rose-600 dark:text-rose-300">
                      <Tv className="h-2.5 w-2.5" />
                      <span>
                        {selectedSeries.totalSeasons} Season • {selectedSeries.totalEpisodes} Episode
                      </span>
                    </span>
                    <h3 className="mt-1 text-base font-black text-[#4a1623] dark:text-rose-50 sm:text-lg">
                      {selectedSeries.title}
                    </h3>
                    <p className="mt-1 line-clamp-2 text-[10.5px] font-medium text-[#5c2432] dark:text-rose-100/80">
                      {selectedSeries.overview || 'Pilih season di bawah untuk menandai episode.'}
                    </p>

                    {extraTmdbInfo.youtubeKey && (
                      <button
                        type="button"
                        onClick={() => setShowInlineTrailer((p) => !p)}
                        className="mt-2 inline-flex items-center gap-1 rounded-full bg-red-600 px-2.5 py-1 text-[9.5px] font-black text-white"
                      >
                        <Play className="h-2.5 w-2.5 fill-white" />
                        <span>{showInlineTrailer ? 'Tutup Trailer' : 'Trailer Serial'}</span>
                      </button>
                    )}
                  </div>
                </div>

                {showInlineTrailer && extraTmdbInfo.youtubeKey && (
                  <div className="mt-3 aspect-video w-full overflow-hidden rounded-2xl bg-black">
                    <iframe
                      src={`https://www.youtube.com/embed/${extraTmdbInfo.youtubeKey}?autoplay=1`}
                      title={selectedSeries.title}
                      className="h-full w-full"
                      allowFullScreen
                    />
                  </div>
                )}

                {/* Sutradara & Pemeran Serial TV */}
                {renderCastAndDirectorsSection()}

                {/* DAFTAR EPISODE LENGKAP PER SEASON (BISA DICENTANG SATU PER SATU) */}
                <div className="mt-4 border-t border-rose-200/50 pt-3.5 dark:border-white/10">
                  <div className="mb-2.5 flex flex-wrap items-center justify-between gap-2">
                    <div>
                      <h4 className="flex items-center gap-1.5 text-xs font-black text-[#4a1623] dark:text-rose-50">
                        <Layers className="h-3.5 w-3.5 text-rose-500" />
                        <span>Daftar Episode & Pelacak Tontonan</span>
                      </h4>
                      <p className="text-[9.5px] font-bold text-[#8c4f60] dark:text-rose-200/75">
                        Total Ditonton: {getSeriesWatchedKeys(selectedSeries).length} dari{' '}
                        {selectedSeries.totalEpisodes || seasonEpisodes.length} Episode
                      </p>
                    </div>

                    {seasonEpisodes.length > 0 && (
                      <button
                        type="button"
                        onClick={() =>
                          void handleToggleEntireSeasonWatched(
                            selectedSeries,
                            activeSeasonNumber,
                            seasonEpisodes
                          )
                        }
                        className="rounded-full bg-rose-500/15 px-3 py-1 text-[9.5px] font-black text-rose-700 hover:bg-rose-500/25 dark:bg-rose-500/25 dark:text-rose-200"
                      >
                        Tandai Semua Season {activeSeasonNumber}
                      </button>
                    )}
                  </div>

                  {/* Season Tabs */}
                  {extraTmdbInfo.seasons.length > 0 && (
                    <div className="mb-2.5 flex gap-1.5 overflow-x-auto pb-1 scrollbar-none">
                      {extraTmdbInfo.seasons.map((season) => {
                        const active = activeSeasonNumber === season.season_number;
                        const watchedInThisSeason = getSeriesWatchedKeys(selectedSeries).filter(
                          (k) => k.startsWith(`S${season.season_number}E`)
                        ).length;

                        return (
                          <button
                            key={season.id}
                            type="button"
                            onClick={() => {
                              soundManager.playTap();
                              setActiveSeasonNumber(season.season_number);
                              if (selectedSeries.tmdbId) {
                                void loadSeasonEpisodes(selectedSeries.tmdbId, season.season_number);
                              }
                            }}
                            className={`flex shrink-0 items-center gap-1 rounded-full px-3 py-1 text-[10px] font-extrabold transition ${
                              active
                                ? 'bg-gradient-to-r from-[#FF5C77] to-[#d9386a] text-white shadow-2xs'
                                : 'clay-subcard-3d text-[#6e2438] dark:text-rose-100'
                            }`}
                          >
                            <span>Season {season.season_number}</span>
                            <span className="text-[8.5px] opacity-85">
                              ({watchedInThisSeason}/{season.episode_count})
                            </span>
                          </button>
                        );
                      })}
                    </div>
                  )}

                  {/* Episode List Drawer */}
                  {episodesLoading ? (
                    <div className="space-y-2 py-2">
                      {Array.from({ length: 4 }).map((_, i) => (
                        <div
                          key={i}
                          className="h-16 w-full animate-pulse rounded-2xl bg-rose-200/40 dark:bg-white/5"
                        />
                      ))}
                    </div>
                  ) : seasonEpisodes.length > 0 ? (
                    <div className="max-h-64 space-y-2 overflow-y-auto pr-1 scrollbar-none">
                      {seasonEpisodes.map((ep) => {
                        const epKey = `S${activeSeasonNumber}E${ep.episode_number}`;
                        const isWatched = getSeriesWatchedKeys(selectedSeries).includes(epKey);

                        return (
                          <div
                            key={ep.id}
                            onClick={() =>
                              void handleToggleEpisodeWatched(
                                selectedSeries,
                                activeSeasonNumber,
                                ep.episode_number
                              )
                            }
                            className={`flex cursor-pointer items-center gap-2.5 rounded-2xl border p-2 transition-all active:scale-[0.99] ${
                              isWatched
                                ? 'border-emerald-400/50 bg-emerald-50/70 dark:border-emerald-500/30 dark:bg-emerald-950/25'
                                : 'clay-subcard-3d hover:border-rose-300'
                            }`}
                          >
                            {/* Episode Thumbnail */}
                            <div className="relative h-14 w-24 shrink-0 overflow-hidden rounded-xl bg-black/20">
                              <MoviePoster
                                src={ep.still_path ? `https://image.tmdb.org/t/p/w300${ep.still_path}` : undefined}
                                alt={ep.name}
                                fallbackTitle={`Ep ${ep.episode_number}`}
                                className="h-full w-full object-cover"
                              />
                              <span className="absolute bottom-1 left-1 rounded bg-black/75 px-1.5 py-0.5 text-[7.5px] font-black text-white z-10">
                                E{ep.episode_number}
                              </span>
                            </div>

                            {/* Episode Info */}
                            <div className="min-w-0 flex-1">
                              <div className="flex items-center justify-between gap-1">
                                <p
                                  className={`truncate text-[10.5px] font-black ${
                                    isWatched
                                      ? 'line-through text-emerald-900 dark:text-emerald-200'
                                      : 'text-[#4a1623] dark:text-rose-50'
                                  }`}
                                >
                                  {ep.episode_number}. {ep.name}
                                </p>
                                {ep.runtime && (
                                  <span className="shrink-0 text-[8px] font-bold text-[#8c4f60] dark:text-rose-300/70">
                                    {ep.runtime}m
                                  </span>
                                )}
                              </div>
                              <p className="mt-0.5 line-clamp-2 text-[9px] text-[#6b3140] dark:text-rose-200/75">
                                {ep.overview || 'Klik untuk menandai episode ini sudah ditonton.'}
                              </p>
                            </div>

                            {/* Check Button */}
                            <button
                              type="button"
                              onClick={(e) => {
                                e.stopPropagation();
                                void handleToggleEpisodeWatched(
                                  selectedSeries,
                                  activeSeasonNumber,
                                  ep.episode_number
                                );
                              }}
                              className={`flex h-7 w-7 shrink-0 items-center justify-center rounded-full border transition ${
                                isWatched
                                  ? 'border-emerald-500 bg-emerald-500 text-white shadow-2xs'
                                  : 'border-rose-300 bg-white/80 text-rose-400 hover:border-rose-500 dark:border-white/20 dark:bg-white/10'
                              }`}
                              title={isWatched ? 'Sudah ditonton' : 'Tandai sudah ditonton'}
                            >
                              <Check className="h-3.5 w-3.5 stroke-[3]" />
                            </button>
                          </div>
                        );
                      })}
                    </div>
                  ) : (
                    <p className="py-3 text-center text-[10.5px] text-[#8c4f60]">
                      Detail daftar episode belum tersedia untuk season ini.
                    </p>
                  )}
                </div>

                <div className="mt-4 flex items-center justify-between gap-2 border-t border-rose-200/50 pt-3 dark:border-white/10">
                  <button
                    type="button"
                    onClick={async () => {
                      if (window.confirm(`Hapus serial "${selectedSeries.title}"?`)) {
                        soundManager.playClose();
                        await onRemoveTvSeries(selectedSeries);
                        setSelectedSeries(null);
                      }
                    }}
                    className="flex items-center gap-1 rounded-full bg-red-50 px-3.5 py-2 text-xs font-extrabold text-red-600 dark:bg-red-950/40 dark:text-red-300"
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                    <span>Hapus Serial</span>
                  </button>

                  <button
                    type="button"
                    onClick={() => setSelectedSeries(null)}
                    className="rounded-full bg-gradient-to-b from-[#ff6b98] to-[#d9386a] px-5 py-2 text-xs font-extrabold text-white shadow-md"
                  >
                    Selesai
                  </button>
                </div>
              </motion.div>
            </motion.div>
          )}
        </AnimatePresence>

        {/* ====================================================================
            MODAL 4: INTERACTIVE PERSON (ACTOR / DIRECTOR) PROFILE & FILMOGRAPHY
           ==================================================================== */}
        <AnimatePresence>
          {activePersonModal && (
            <motion.div
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              className="fixed inset-0 z-[60] flex items-center justify-center overflow-y-auto bg-black/80 p-3 backdrop-blur-md"
              onClick={() => setActivePersonModal(null)}
            >
              <motion.div
                initial={{ scale: 0.92, y: 20 }}
                animate={{ scale: 1, y: 0 }}
                exit={{ scale: 0.92, y: 20 }}
                onClick={(e) => e.stopPropagation()}
                className="clay-card-3d relative my-auto max-h-[88vh] w-full max-w-lg overflow-y-auto rounded-[2.2rem] p-5 text-left shadow-2xl scrollbar-none"
              >
                <CloseButton
                  onClick={() => setActivePersonModal(null)}
                  className="absolute right-3.5 top-3.5 z-20"
                />

                <div className="flex gap-3.5">
                  <div className="h-32 w-24 shrink-0 overflow-hidden rounded-2xl bg-black/15 shadow-md">
                    <MoviePoster
                      src={activePersonModal.photoUrl}
                      alt={activePersonModal.name}
                      fallbackTitle={activePersonModal.name}
                      isPerson
                      className="h-full w-full object-cover object-top"
                    />
                  </div>
                  <div className="min-w-0 flex-1 pr-6">
                    <span className="inline-flex items-center gap-1 rounded-full bg-rose-500/15 px-2.5 py-0.5 text-[8.5px] font-black uppercase text-rose-600 dark:text-rose-300">
                      <Video className="h-2.5 w-2.5" />
                      <span>{activePersonModal.department}</span>
                    </span>
                    <h3 className="mt-1 text-base sm:text-lg font-black text-[#4a1623] dark:text-rose-50">
                      {activePersonModal.name}
                    </h3>
                    {personModalLoading && (
                      <p className="text-[10px] font-bold text-rose-400">
                        Memuat biografi & daftar karya...
                      </p>
                    )}
                    {activePersonModal.birthPlace && (
                      <p className="mt-0.5 flex items-center gap-1 text-[10px] font-bold text-[#8c4f60] dark:text-rose-200/75">
                        <MapPin className="h-3 w-3 shrink-0 text-rose-500" />
                        <span className="truncate">{activePersonModal.birthPlace}</span>
                      </p>
                    )}
                    {activePersonModal.birthDate && (
                      <p className="mt-0.5 flex items-center gap-1 text-[10px] font-bold text-[#8c4f60] dark:text-rose-200/75">
                        <Calendar className="h-3 w-3 shrink-0 text-rose-500" />
                        <span>{activePersonModal.birthDate}</span>
                      </p>
                    )}

                    {/* Tombol Simpan ke Aktor/Sutradara Favorit */}
                    <div className="mt-2">
                      {actors.some((a) => a.tmdbId === activePersonModal.id) ? (
                        <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/15 px-2.5 py-0.5 text-[9px] font-black text-emerald-700 dark:text-emerald-300">
                          <CheckCircle className="h-3 w-3" />
                          <span>Tersimpan di Favorit</span>
                        </span>
                      ) : (
                        <button
                          type="button"
                          onClick={async () => {
                            soundManager.playSuccess();
                            await onAddActor({
                              id: `actor-tmdb-${activePersonModal.id}`,
                              tmdbId: activePersonModal.id,
                              name: activePersonModal.name,
                              photoUrl: activePersonModal.photoUrl,
                              biography: activePersonModal.biography,
                              birthDate: activePersonModal.birthDate,
                              birthPlace: activePersonModal.birthPlace,
                              likedBy: activeProfile,
                              tmdbMetadataFetched: true
                            });
                          }}
                          className="inline-flex items-center gap-1 rounded-full bg-gradient-to-r from-[#FF5C77] to-[#d9386a] px-3 py-1 text-[9.5px] font-black text-white shadow-2xs active:scale-95"
                        >
                          <Heart className="h-2.5 w-2.5 fill-white" />
                          <span>Simpan ke Tokoh Favorit</span>
                        </button>
                      )}
                    </div>
                  </div>
                </div>

                <p className="mt-3 max-h-28 overflow-y-auto text-[10.5px] font-medium leading-relaxed text-[#5c2432] dark:text-rose-100/85 scrollbar-none">
                  {activePersonModal.biography}
                </p>

                {/* Tabs Karya Sebagai Pemeran vs Sutradara */}
                <div className="mt-3.5 border-t border-rose-200/40 pt-3 dark:border-white/10">
                  <div className="mb-2.5 flex items-center justify-between gap-2">
                    <div className="flex items-center gap-1.5">
                      {activePersonModal.actingCredits.length > 0 && (
                        <button
                          type="button"
                          onClick={() => setPersonCreditTab('acting')}
                          className={`rounded-full px-3 py-1 text-[9.5px] font-extrabold transition ${
                            personCreditTab === 'acting'
                              ? 'bg-gradient-to-r from-[#FF5C77] to-[#d9386a] text-white'
                              : 'clay-subcard-3d text-[#6e2438] dark:text-rose-200'
                          }`}
                        >
                          Pemeran ({activePersonModal.actingCredits.length})
                        </button>
                      )}
                      {activePersonModal.directingCredits.length > 0 && (
                        <button
                          type="button"
                          onClick={() => setPersonCreditTab('directing')}
                          className={`rounded-full px-3 py-1 text-[9.5px] font-extrabold transition ${
                            personCreditTab === 'directing'
                              ? 'bg-gradient-to-r from-[#FF5C77] to-[#d9386a] text-white'
                              : 'clay-subcard-3d text-[#6e2438] dark:text-rose-200'
                          }`}
                        >
                          Sutradara ({activePersonModal.directingCredits.length})
                        </button>
                      )}
                    </div>
                    <span className="text-[8.5px] font-bold text-[#8c4f60] dark:text-rose-200/70">
                      Klik poster untuk buka film
                    </span>
                  </div>

                  <div className="grid grid-cols-3 sm:grid-cols-4 gap-2 max-h-60 overflow-y-auto pr-1 scrollbar-none">
                    {(personCreditTab === 'directing'
                      ? activePersonModal.directingCredits
                      : activePersonModal.actingCredits
                    ).map((credit) => {
                      const title = credit.title || credit.name || 'Film';
                      const isTvCredit = Boolean(credit.first_air_date && !credit.release_date);

                      return (
                        <button
                          key={`${personCreditTab}-${credit.id}`}
                          type="button"
                          onClick={() => {
                            setActivePersonModal(null);
                            setSelectedMovie(null);
                            setSelectedSeries(null);
                            void openCatalogResult(isTvCredit ? 'tv' : 'movie', credit);
                          }}
                          className="clay-subcard-3d group flex flex-col overflow-hidden rounded-xl p-1 text-left transition hover:-translate-y-0.5"
                        >
                          <div className="relative aspect-[2/3] w-full overflow-hidden rounded-lg bg-black/15">
                            <MoviePoster
                              src={credit.poster_path ? `https://image.tmdb.org/t/p/w342${credit.poster_path}` : undefined}
                              alt={title}
                              fallbackTitle={title}
                              className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
                            />
                            {credit.vote_average ? (
                              <span className="absolute top-1 left-1 flex items-center gap-0.5 rounded-full bg-black/70 px-1 py-0.5 text-[7px] font-black text-amber-300">
                                <Star className="h-2 w-2 fill-amber-400 text-amber-400" />
                                {credit.vote_average.toFixed(1)}
                              </span>
                            ) : null}
                          </div>
                          <p className="mt-1 line-clamp-1 text-[8.5px] font-black text-[#4a1623] dark:text-rose-50">
                            {title}
                          </p>
                        </button>
                      );
                    })}
                  </div>
                </div>
              </motion.div>
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </section>
  );
};