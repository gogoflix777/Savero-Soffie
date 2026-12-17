import React, { useState, useEffect, useRef, lazy, Suspense, startTransition, useCallback, useMemo } from 'react';
import { motion, AnimatePresence } from 'motion/react';
import { Heart, Moon, Sun, MapPin } from 'lucide-react';
import {
  AppSettings,
  MemoryPin,
  CycleRecord,
  IntimateLog,
  MovieItem,
  ActorItem,
  TvSeries,
  MovieCollection,
  WishlistPlace,
  WishlistDrink,
  AchievementBadge,
  LockedLetter,
  LoveSong,
  FavoriteSinger,
  CoupleMoodLog,
  MoodExpression,
  MoodDiaryEntry,
  CoupleProfile,
  DailyCheckin,
  DailyHeartProgress,
  MeetingConfirmation,
  StreakRestore
} from './types';
import { appStorage } from './utils/storage';
import { soundManager } from './utils/audio';

const localDateKey = () => {
  const today = new Date();
  return `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, '0')}-${String(today.getDate()).padStart(2, '0')}`;
};

// Visual Effects & Backgrounds
import { FloatingHearts } from './components/effects/FloatingHearts';
import { ChibiPageDecorations } from './components/effects/ChibiPageDecorations';

// Layout & Navigation
import { Header } from './components/layout/Header';
import { BottomNav } from './components/layout/BottomNav';
import { MarqueeTicker } from './components/layout/MarqueeTicker';

// Core Home Sections (Eagerly Loaded for Immediate First Paint)
import { HeroSection } from './components/hero/HeroSection';
import { IntroSection } from './components/hero/IntroSection';
import { MovieNightCard } from './components/home/MovieNightCard';

// Code-split Lazy Loaded Sections & Modals (Loaded on demand for ultra-light bundle)
const loadMemoryMapSection = () => import('./components/map/MemoryMapSection');
const loadTimelineSection = () => import('./components/timeline/TimelineSection');
const loadFloCycleSection = () => import('./components/cycle/FloCycleSection');
const loadMoviesSection = () => import('./components/movies/MoviesSection');
const loadWishlistSection = () => import('./components/wishlist/WishlistSection');
const loadTrophyCabinetSection = () => import('./components/badges/TrophyCabinetSection');
const loadRomanticExtrasSection = () => import('./components/romantic/RomanticExtrasSection');
const loadSettingsModal = () => import('./components/settings/SettingsModal');

const MemoryMapSection = lazy(() => loadMemoryMapSection().then(m => ({ default: m.MemoryMapSection })));
const TimelineSection = lazy(() => loadTimelineSection().then(m => ({ default: m.TimelineSection })));
const FloCycleSection = lazy(() => loadFloCycleSection().then(m => ({ default: m.FloCycleSection })));
const MoviesSection = lazy(() => loadMoviesSection().then(m => ({ default: m.MoviesSection })));
const WishlistSection = lazy(() => loadWishlistSection().then(m => ({ default: m.WishlistSection })));
const TrophyCabinetSection = lazy(() => loadTrophyCabinetSection().then(m => ({ default: m.TrophyCabinetSection })));
const RomanticExtrasSection = lazy(() => loadRomanticExtrasSection().then(m => ({ default: m.RomanticExtrasSection })));
const SettingsModal = lazy(() => loadSettingsModal().then(m => ({ default: m.SettingsModal })));
const PinModal = lazy(() => import('./components/auth/PinModal').then(m => ({ default: m.PinModal })));

const prefetchedSections = new Set<string>();
const prefetchSectionChunk = (sectionId: string) => {
  if (prefetchedSections.has(sectionId)) return;
  prefetchedSections.add(sectionId);
  switch (sectionId) {
    case 'beranda':
      void loadMemoryMapSection();
      void loadTimelineSection();
      break;
    case 'siklus':
      void loadFloCycleSection();
      break;
    case 'film':
      void loadMoviesSection();
      break;
    case 'wishlist':
      void loadWishlistSection();
      break;
    case 'piala':
      void loadTrophyCabinetSection();
      break;
    case 'romantis':
      void loadRomanticExtrasSection();
      break;
    case 'settings':
      void loadSettingsModal();
      break;
  }
};

const SectionLoadingFallback: React.FC = () => (
  <div className="flex min-h-[45vh] w-full flex-col items-center justify-center gap-3 p-6 select-none" aria-live="polite">
    <div className="relative flex h-12 w-12 items-center justify-center rounded-2xl bg-gradient-to-tr from-rose-400 via-pink-300 to-amber-200 p-0.5 shadow-md animate-pulse">
      <div className="flex h-full w-full items-center justify-center rounded-[14px] bg-white dark:bg-[#2b121c]">
        <Heart className="h-5 w-5 fill-rose-500 text-rose-500 animate-bounce" />
      </div>
    </div>
    <span className="text-[11px] font-black tracking-wider uppercase text-rose-600/80 dark:text-rose-300/80">
      Menyiapkan Ruang Cinta...
    </span>
  </div>
);
const SupabaseLogin = lazy(() => import('./components/auth/SupabaseLogin').then(m => ({ default: m.SupabaseLogin })));
import { invalidateManagedPhoto, isSupabaseConfigured, supabase } from './lib/supabase';
import { deleteInstantReply, cancelMeetingConfirmation, confirmMeeting, extractTodayHeartProgress, getAppAdminStatus, getBoundProfile, getJakartaDate, loadCoupleDaily, loadDailyHeartProgress, loadInstantReplies, loadMeetingFillProgress, loadProfileHeartProgress, restoreStreak, saveAdminHeartProgress, saveAdminMeetingFillProgress, saveDailyCheckin, saveInstantReply, saveMyHeartProgress, saveMyMeetingFillProgress } from './lib/coupleDaily';
import { loadSharedMediaCatalog, removeSharedMediaItem, saveSharedMediaItem, seedSharedMediaCatalog } from './lib/sharedMediaCatalog';
import { deleteMemoryPin, loadMemoryPins, saveMemoryPin } from './lib/memoryPins';
import { deleteWishlistPlace, loadWishlistPlaces, saveWishlistPlace, seedWishlistPlaces } from './lib/wishlistPlaces';
import { deleteCycleRecord, deleteIntimateLog, loadCycleRecords, loadIntimateLogs, saveCycleRecord, saveIntimateLog, seedCycleRecords, seedIntimateLogs, wipeCycleAndIntimateRecords } from './lib/cycleRecords';
const CoupleProfileSetup = lazy(() => import('./components/auth/CoupleProfileSetup').then(m => ({ default: m.CoupleProfileSetup })));
import { deleteFavoriteSinger, loadFavoriteSingers, saveFavoriteSinger } from './lib/favoriteSingers';
import { deleteMovieNightPlan, loadMovieNightPlan, saveMovieNightPlan } from './lib/movieNightPlans';
import { InAppToastContainer } from './components/common/InAppToastContainer';
import { ErrorBoundary } from './components/common/ErrorBoundary';
import { triggerNotification } from './utils/notifications';
import { InstantReply, MovieNightPlan } from './types';
import { AppSplashScreen } from './components/common/AppSplashScreen';
import { SmoothScrollProvider } from './components/common/SmoothScrollProvider';
import { scrollToTop, scrollToElement } from './utils/smoothScroll';

export default function App() {
  const [isSplashDone, setIsSplashDone] = useState(false);
  const [authReady, setAuthReady] = useState(false);
  const [authenticated, setAuthenticated] = useState(false);
  const [profileReady, setProfileReady] = useState(false);
  const [authUserId, setAuthUserId] = useState<string | null>(null);
  const [profileLoadError, setProfileLoadError] = useState<string | null>(null);
  const [profileLoadAttempt, setProfileLoadAttempt] = useState(0);
  const authUserIdRef = useRef<string | null>(null);
  const [accountProfile, setAccountProfile] = useState<CoupleProfile | null>(null);
  const [isAdminAccount, setIsAdminAccount] = useState(false);
  const [adminMode, setAdminMode] = useState(false);
  // Application Data States initialized from Local Storage
  const [settings, setSettings] = useState<AppSettings>(() => appStorage.getSettings());
  const [activeProfile, setActiveProfile] = useState<'Savero' | 'Soffie'>(() => appStorage.getActiveProfile());
  const [coupleMoodLog, setCoupleMoodLog] = useState<CoupleMoodLog>(() => appStorage.getCoupleMoodLog());
  const [moodDiary, setMoodDiary] = useState<MoodDiaryEntry[]>(() => appStorage.getMoodDiary());
  const [dailyCheckins, setDailyCheckins] = useState<DailyCheckin[]>(() => appStorage.getDailyCheckins());
  const [streakRestores, setStreakRestores] = useState<StreakRestore[]>(() => appStorage.getStreakRestores());
  const [meetingConfirmations, setMeetingConfirmations] = useState<MeetingConfirmation[]>(() => appStorage.getMeetingConfirmations());
  const [dailyHeartProgress, setDailyHeartProgress] = useState<DailyHeartProgress[]>(() => appStorage.getDailyHeartProgress());
  const [heartProgress, setHeartProgress] = useState<Record<CoupleProfile, number>>(() =>
    extractTodayHeartProgress(dailyHeartProgress)
  );
  const [meetingFillProgress, setMeetingFillProgress] = useState<Record<CoupleProfile, number>>(() => appStorage.getMeetingFillProgress(getJakartaDate()));
  const [dailyActionError, setDailyActionError] = useState<string | null>(null);
  const [mediaCatalogError, setMediaCatalogError] = useState<string | null>(null);
  const [memoryPinsError, setMemoryPinsError] = useState<string | null>(null);
  const [pins, setPins] = useState<MemoryPin[]>(() => appStorage.getPins());
  const [cycles, setCycles] = useState<CycleRecord[]>(() => appStorage.getCycles());
  const [intimateLogs, setIntimateLogs] = useState<IntimateLog[]>(() => appStorage.getIntimateLogs());
  const [movies, setMovies] = useState<MovieItem[]>(() => appStorage.getMovies());
  const [actors, setActors] = useState<ActorItem[]>(() => appStorage.getActors());
  const [tvSeries, setTvSeries] = useState<TvSeries[]>(() => appStorage.getTvSeries());
  const [collections, setCollections] = useState<MovieCollection[]>(() => appStorage.getCollections());
  const [movieNightPlan, setMovieNightPlan] = useState<MovieNightPlan | null>(() => appStorage.getMovieNightPlan());
  const [wishlistPlaces, setWishlistPlaces] = useState<WishlistPlace[]>(() => appStorage.getWishlistPlaces());
  const [wishlistPlacesError, setWishlistPlacesError] = useState<string | null>(null);
  const [wishlistDrinks, setWishlistDrinks] = useState<WishlistDrink[]>(() => appStorage.getWishlistDrinks());
  const [badges, setBadges] = useState<AchievementBadge[]>(() => appStorage.getBadges());
  const [letters, setLetters] = useState<LockedLetter[]>(() => appStorage.getLetters());
  const [songs, setSongs] = useState<LoveSong[]>(() => appStorage.getSongs());
  const [favoriteSingers, setFavoriteSingers] = useState<FavoriteSinger[]>([]);
  const [favoriteSingersError, setFavoriteSingersError] = useState<string | null>(null);
  const [instantReplies, setInstantReplies] = useState<InstantReply[]>(() => appStorage.getInstantReplies());

  // Navigation & Modals: Individual Dedicated Pages
  const [activeSection, setActiveSection] = useState<string>('beranda');
  const [isLocked, setIsLocked] = useState<boolean>(true);
  const [isSettingsOpen, setIsSettingsOpen] = useState<boolean>(false);
  const [selectedPinIdForMap, setSelectedPinIdForMap] = useState<string | null>(null);
  const [isBelowFoldReady, setIsBelowFoldReady] = useState<boolean>(false);
  const [themeNotice, setThemeNotice] = useState<string | null>(null);
  const belowFoldSentinelRef = useRef<HTMLDivElement | null>(null);
  const loadedDomainsRef = useRef<Set<string>>(new Set());
  const loadingDomainsRef = useRef<Set<string>>(new Set());
  const activeProfileRef = useRef(activeProfile);
  activeProfileRef.current = activeProfile;
  const notificationsRef = useRef(settings.notifications);
  notificationsRef.current = settings.notifications;
  const realtimeChannelRef = useRef<ReturnType<NonNullable<typeof supabase>['channel']> | null>(null);
  const lastWakeSyncAtRef = useRef<number>(0);

  const sendCoupleBroadcast = useCallback((event: string, payload: unknown) => {
    const ch = realtimeChannelRef.current;
    if (!ch) return;
    void ch.send({ type: 'broadcast', event, payload }).catch(() => {});
  }, []);

  // Muat bawah-fold Beranda (Peta Leaflet & Timeline) hanya saat mendekati viewport atau diklik
  useEffect(() => {
    if (activeSection !== 'beranda' || isLocked) {
      setIsBelowFoldReady(false);
      return;
    }

    if (selectedPinIdForMap) {
      setIsBelowFoldReady(true);
      return;
    }

    const sentinel = belowFoldSentinelRef.current;
    if (!sentinel || typeof IntersectionObserver === 'undefined') {
      return;
    }

    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting)) {
          setIsBelowFoldReady(true);
          observer.disconnect();
        }
      },
      { rootMargin: '450px 0px' }
    );
    observer.observe(sentinel);

    return () => observer.disconnect();
  }, [activeSection, isLocked, selectedPinIdForMap]);

  useEffect(() => {
    if (!supabase) {
      setAuthReady(true);
      return;
    }
    let alive = true;
    void supabase.auth.getSession().then(({ data }) => {
      if (!alive) return;
      const userId = data.session?.user.id ?? null;
      authUserIdRef.current = userId;
      setAuthUserId(userId);
      setAuthenticated(Boolean(data.session));
      setProfileReady(!data.session);
      setAuthReady(true);
    }).catch((error: unknown) => {
      if (!alive) return;
      setProfileLoadError(error instanceof Error ? error.message : 'Sesi Supabase gagal diperiksa.');
      setProfileReady(true);
      setAuthReady(true);
    });
    const { data: listener } = supabase.auth.onAuthStateChange((_event, session) => {
      const userId = session?.user.id ?? null;
      const identityChanged = authUserIdRef.current !== userId;
      authUserIdRef.current = userId;
      setAuthenticated(Boolean(session));
      if (identityChanged) {
        setAuthUserId(userId);
        setAccountProfile(null);
        setIsAdminAccount(false);
        setAdminMode(false);
        setProfileLoadError(null);
        setProfileReady(!session);
      }
      setAuthReady(true);
    });
    return () => { alive = false; listener.subscription.unsubscribe(); };
  }, []);

  const loadDomainData = useCallback(async (domain: 'mediaCatalog' | 'favoriteSingers' | 'wishlistPlaces' | 'cycles' | 'intimateLogs') => {
    if (!isSupabaseConfigured || !supabase) return;
    if (loadedDomainsRef.current.has(domain) || loadingDomainsRef.current.has(domain)) return;
    loadingDomainsRef.current.add(domain);
    try {
      if (domain === 'mediaCatalog') {
        try {
          let sharedCatalog = await loadSharedMediaCatalog();
          if (!sharedCatalog.movies.length && !sharedCatalog.tvSeries.length && !sharedCatalog.actors.length) {
            await seedSharedMediaCatalog({
              movies: appStorage.getMovies(),
              tvSeries: appStorage.getTvSeries(),
              actors: appStorage.getActors()
            });
            sharedCatalog = await loadSharedMediaCatalog();
          }
          setMovies(sharedCatalog.movies);
          setActors(sharedCatalog.actors);
          setTvSeries(sharedCatalog.tvSeries);
          appStorage.saveMovies(sharedCatalog.movies);
          appStorage.saveActors(sharedCatalog.actors);
          appStorage.saveTvSeries(sharedCatalog.tvSeries);
          setMediaCatalogError(null);
          loadedDomainsRef.current.add(domain);
        } catch (error) {
          const message = error instanceof Error ? error.message : 'Katalog film/serial/aktor bersama gagal dimuat.';
          setMediaCatalogError(message);
        }
      } else if (domain === 'favoriteSingers') {
        try {
          const singers = await loadFavoriteSingers();
          setFavoriteSingers(singers);
          setFavoriteSingersError(null);
          loadedDomainsRef.current.add(domain);
        } catch (error) {
          setFavoriteSingersError(error instanceof Error ? error.message : 'Penyanyi favorit gagal dimuat.');
        }
      } else if (domain === 'wishlistPlaces') {
        try {
          let sharedPlaces = await loadWishlistPlaces();
          if (!sharedPlaces.length) {
            const localPlaces = appStorage.getWishlistPlaces();
            if (localPlaces.length) {
              await seedWishlistPlaces(localPlaces);
              sharedPlaces = await loadWishlistPlaces();
            }
          }
          if (sharedPlaces.length) {
            setWishlistPlaces(sharedPlaces);
            appStorage.saveWishlistPlaces(sharedPlaces);
          }
          setWishlistPlacesError(null);
          loadedDomainsRef.current.add(domain);
        } catch (error) {
          console.warn('Wishlist tempat gagal disinkronkan dari Supabase:', error);
        }
      } else if (domain === 'cycles') {
        try {
          let sharedCycles = await loadCycleRecords();
          if (!sharedCycles.length) {
            const localCycles = appStorage.getCycles();
            if (localCycles.length) {
              await seedCycleRecords(localCycles);
              sharedCycles = await loadCycleRecords();
            }
          }
          if (sharedCycles.length) {
            setCycles(sharedCycles);
            appStorage.saveCycles(sharedCycles);
          }
          loadedDomainsRef.current.add(domain);
        } catch (error) {
          console.warn('Data siklus menstruasi gagal disinkronkan dari Supabase:', error);
        }
      } else if (domain === 'intimateLogs') {
        try {
          let sharedIntimateLogs = await loadIntimateLogs();
          if (!sharedIntimateLogs.length) {
            const localLogs = appStorage.getIntimateLogs();
            if (localLogs.length) {
              await seedIntimateLogs(localLogs);
              sharedIntimateLogs = await loadIntimateLogs();
            }
          }
          if (sharedIntimateLogs.length) {
            setIntimateLogs(sharedIntimateLogs);
            appStorage.saveIntimateLogs(sharedIntimateLogs);
          }
          loadedDomainsRef.current.add(domain);
        } catch (error) {
          console.warn('Data keintiman gagal disinkronkan dari Supabase:', error);
        }
      }
    } finally {
      loadingDomainsRef.current.delete(domain);
    }
  }, []);

  useEffect(() => {
    if (!isSupabaseConfigured || !supabase || !authReady || !authenticated || !authUserId) return;
    let alive = true;
    loadedDomainsRef.current.clear();
    loadingDomainsRef.current.clear();
    setProfileReady(false);
    setProfileLoadError(null);
    const loadAccountData = async () => {
      try {
        const [profileResult, adminResult] = await Promise.allSettled([getBoundProfile(authUserId), getAppAdminStatus()]);
        if (!alive) return;
        if (profileResult.status === 'rejected') throw profileResult.reason;
        const profile = profileResult.value;
        const isAdmin = adminResult.status === 'fulfilled' && adminResult.value;
        setAccountProfile(profile);
        setIsAdminAccount(isAdmin);
        if (profile) {
          setActiveProfile(profile);
          appStorage.saveActiveProfile(profile);
        }
        // Bebaskan splash segera (data awal sudah ter-hidrasi dari localStorage)
        setProfileReady(true);

        if (profile || isAdmin) {
          // Muat hanya data inti Beranda secara paralel di latar belakang
          const [
            dailyResult,
            dailyHeartResult,
            meetingFillResult,
            instantRepliesResult,
            pinsResult,
            movieNightResult
          ] = await Promise.allSettled([
            loadCoupleDaily(),
            loadDailyHeartProgress(),
            loadMeetingFillProgress(),
            loadInstantReplies(),
            loadMemoryPins(),
            loadMovieNightPlan()
          ]);
          if (!alive) return;
          const loadErrors: string[] = [];
          if (adminResult.status === 'rejected') {
            loadErrors.push('Status admin gagal diverifikasi. Jalankan migration admin terbaru.');
          }
          if (dailyResult.status === 'fulfilled') {
            const logs = dailyResult.value.logs;
            setDailyCheckins(logs);
            setStreakRestores(dailyResult.value.restores);
            setMeetingConfirmations(dailyResult.value.meetings);
            appStorage.saveDailyCheckins(logs);
            appStorage.saveStreakRestores(dailyResult.value.restores);
            appStorage.saveMeetingConfirmations(dailyResult.value.meetings);

            const latestSavero = logs.find((l) => l.profile === 'Savero');
            const latestSoffie = logs.find((l) => l.profile === 'Soffie');
            setCoupleMoodLog((curr) => {
              const updated = { ...curr };
              if (latestSavero) updated.Savero = { expression: latestSavero.expression, updatedAt: latestSavero.created_at };
              if (latestSoffie) updated.Soffie = { expression: latestSoffie.expression, updatedAt: latestSoffie.created_at };
              appStorage.saveCoupleMoodLog(updated);
              return updated;
            });
          } else {
            loadErrors.push(dailyResult.reason instanceof Error ? dailyResult.reason.message : 'Data harian gagal dimuat.');
          }
          if (dailyHeartResult.status === 'fulfilled') {
            setDailyHeartProgress(dailyHeartResult.value);
            setHeartProgress(extractTodayHeartProgress(dailyHeartResult.value));
            appStorage.saveDailyHeartProgress(dailyHeartResult.value);
          } else {
            loadErrors.push(dailyHeartResult.reason instanceof Error ? dailyHeartResult.reason.message : 'Riwayat progres hati gagal dimuat.');
          }
          if (meetingFillResult.status === 'fulfilled') {
            setMeetingFillProgress(meetingFillResult.value);
            appStorage.saveMeetingFillProgress(getJakartaDate(), meetingFillResult.value);
          } else {
            loadErrors.push(meetingFillResult.reason instanceof Error ? meetingFillResult.reason.message : 'Progres konfirmasi bertemu gagal dimuat.');
          }
          if (instantRepliesResult.status === 'fulfilled' && instantRepliesResult.value.length > 0) {
            setInstantReplies((prev) => {
              const combined = [...instantRepliesResult.value, ...prev];
              const uniqueMap = new Map<string, InstantReply>();
              for (const item of combined) {
                if (!uniqueMap.has(item.id)) {
                  uniqueMap.set(item.id, item);
                }
              }
              const merged = Array.from(uniqueMap.values()).slice(0, 50);
              appStorage.saveInstantReplies(merged);
              return merged;
            });
          }
          if (pinsResult.status === 'fulfilled') {
            setPins(pinsResult.value);
            appStorage.savePins(pinsResult.value);
            setMemoryPinsError(null);
          } else {
            const message = pinsResult.reason instanceof Error ? pinsResult.reason.message : 'Pin peta bersama gagal dimuat.';
            setMemoryPinsError(message);
            loadErrors.push(message);
          }
          if (movieNightResult.status === 'fulfilled' && movieNightResult.value) {
            setMovieNightPlan(movieNightResult.value);
            appStorage.saveMovieNightPlan(movieNightResult.value);
          }
          setDailyActionError(loadErrors.length ? loadErrors.join(' ') : null);
        } else if (adminResult.status === 'rejected') {
          setDailyActionError('Status admin gagal diverifikasi. Jalankan migration admin terbaru.');
        }
      } catch (error) {
        if (alive) {
          setProfileLoadError(error instanceof Error ? error.message : 'Profil gagal dimuat dari Supabase.');
          setDailyActionError(error instanceof Error ? error.message : 'Data harian gagal dimuat.');
          setProfileReady(true);
        }
      }
    };
    void loadAccountData();
    return () => { alive = false; };
  }, [authReady, authenticated, authUserId, profileLoadAttempt]);

  // Sinkronkan domain non-Beranda secara lazy hanya saat tab terkait dibuka
  useEffect(() => {
    if (!authenticated || (!accountProfile && !isAdminAccount) || isLocked) return;
    if (activeSection === 'film') {
      void loadDomainData('mediaCatalog');
    } else if (activeSection === 'romantis') {
      void loadDomainData('mediaCatalog');
      void loadDomainData('favoriteSingers');
    } else if (activeSection === 'wishlist') {
      void loadDomainData('wishlistPlaces');
    } else if (activeSection === 'siklus') {
      void loadDomainData('cycles');
      void loadDomainData('intimateLogs');
    }
  }, [activeSection, authenticated, accountProfile, isAdminAccount, isLocked, loadDomainData]);

  useEffect(() => {
    const realtimeClient = supabase;
    if (!realtimeClient || (!accountProfile && !isAdminAccount) || !authenticated) return;
    const refreshDaily = async () => {
      try {
        const daily = await loadCoupleDaily();
        setDailyCheckins(daily.logs);
        setStreakRestores(daily.restores);
        setMeetingConfirmations(daily.meetings);
        appStorage.saveDailyCheckins(daily.logs);
        appStorage.saveStreakRestores(daily.restores);
        appStorage.saveMeetingConfirmations(daily.meetings);

        const latestSavero = daily.logs.find((l) => l.profile === 'Savero');
        const latestSoffie = daily.logs.find((l) => l.profile === 'Soffie');
        setCoupleMoodLog((curr) => {
          const updated = { ...curr };
          if (latestSavero) updated.Savero = { expression: latestSavero.expression, updatedAt: latestSavero.created_at };
          if (latestSoffie) updated.Soffie = { expression: latestSoffie.expression, updatedAt: latestSoffie.created_at };
          appStorage.saveCoupleMoodLog(updated);
          return updated;
        });
      } catch (error) {
        setDailyActionError(error instanceof Error ? error.message : 'Data harian gagal diperbarui.');
      }
    };
    const refreshHeartProgress = async () => {
      try {
        setHeartProgress(await loadProfileHeartProgress());
      } catch (error) {
        setDailyActionError(error instanceof Error ? error.message : 'Progres hati gagal diperbarui.');
      }
    };
    const refreshMeetingFillProgress = async () => {
      try {
        const progress = await loadMeetingFillProgress();
        setMeetingFillProgress(progress);
        appStorage.saveMeetingFillProgress(getJakartaDate(), progress);
      } catch (error) {
        setDailyActionError(error instanceof Error ? error.message : 'Progres konfirmasi bertemu gagal diperbarui.');
      }
    };
    const refreshTimers = new Map<string, number>();
    const scheduleRefresh = (key: string, fn: () => Promise<void>, delayMs = 280) => {
      const existing = refreshTimers.get(key);
      if (existing !== undefined) window.clearTimeout(existing);
      refreshTimers.set(
        key,
        window.setTimeout(() => {
          refreshTimers.delete(key);
          void fn();
        }, delayMs)
      );
    };

    const refreshDailyHeartProgress = async () => {
      try {
        const history = await loadDailyHeartProgress();
        setHeartProgress(extractTodayHeartProgress(history));
        setDailyHeartProgress(history);
        appStorage.saveDailyHeartProgress(history);
      } catch (error) {
        setDailyActionError(error instanceof Error ? error.message : 'Progres hati harian gagal diperbarui.');
      }
    };
    const refreshSharedMediaCatalog = async () => {
      try {
        const catalog = await loadSharedMediaCatalog();
        setMovies(catalog.movies);
        setActors(catalog.actors);
        setTvSeries(catalog.tvSeries);
        appStorage.saveMovies(catalog.movies);
        appStorage.saveActors(catalog.actors);
        appStorage.saveTvSeries(catalog.tvSeries);
      } catch (error) {
        setMediaCatalogError(error instanceof Error ? error.message : 'Katalog bersama gagal diperbarui.');
      }
    };
    const refreshFavoriteSingers = async () => {
      try {
        setFavoriteSingers(await loadFavoriteSingers());
        setFavoriteSingersError(null);
      } catch (error) {
        setFavoriteSingersError(error instanceof Error ? error.message : 'Penyanyi favorit gagal diperbarui.');
      }
    };
    const refreshMemoryPins = async () => {
      try {
        const sharedPins = await loadMemoryPins();
        setPins(sharedPins);
        appStorage.savePins(sharedPins);
        setMemoryPinsError(null);
      } catch (error) {
        setMemoryPinsError(error instanceof Error ? error.message : 'Pin peta bersama gagal diperbarui.');
      }
    };
    const refreshWishlistPlaces = async () => {
      try {
        const sharedPlaces = await loadWishlistPlaces();
        setWishlistPlaces(sharedPlaces);
        appStorage.saveWishlistPlaces(sharedPlaces);
        setWishlistPlacesError(null);
      } catch (error) {
        setWishlistPlacesError(error instanceof Error ? error.message : 'Wishlist tempat bersama gagal diperbarui.');
      }
    };
    const refreshCycleRecords = async () => {
      try {
        const sharedCycles = await loadCycleRecords();
        setCycles(sharedCycles);
        appStorage.saveCycles(sharedCycles);
      } catch (error) {
        console.warn('Gagal memuat ulang data siklus dari Supabase realtime:', error);
      }
    };
    const refreshIntimateLogs = async () => {
      try {
        const sharedLogs = await loadIntimateLogs();
        setIntimateLogs(sharedLogs);
        appStorage.saveIntimateLogs(sharedLogs);
      } catch (error) {
        console.warn('Gagal memuat ulang data keintiman dari Supabase realtime:', error);
      }
    };
    const refreshMovieNightPlan = async () => {
      try {
        const remotePlan = await loadMovieNightPlan();
        setMovieNightPlan(remotePlan);
        appStorage.saveMovieNightPlan(remotePlan);
      } catch (error) {
        console.warn('Gagal memuat ulang jadwal Movie Night dari Supabase realtime:', error);
      }
    };
    const channel = realtimeClient.channel('couple-daily-live')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'movie_night_plans' }, (payload) => {
        scheduleRefresh('movieNight', refreshMovieNightPlan);
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = (payload.new || {}) as { payload?: MovieNightPlan; planned_by?: string; movie_title?: string };
        const plan = row.payload;
        const plannedBy = plan?.plannedBy || row.planned_by;
        const movieTitle = plan?.movieTitle || row.movie_title;
        if (payload.eventType === 'INSERT' && plannedBy && plannedBy !== currentProfile) {
          triggerNotification({
            category: 'movie',
            title: `${plannedBy} Menambahkan Jadwal Nonton 🎬`,
            message: movieTitle ? `Kencan nonton "${movieTitle}" telah dikonfirmasi oleh ${plannedBy}!` : `${plannedBy} menambahkan jadwal kencan nonton baru!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'cycle_records' }, (payload) => {
        if (loadedDomainsRef.current.has('cycles')) {
          scheduleRefresh('cycles', refreshCycleRecords);
        }
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        if (currentProfile === 'Savero' && (payload.eventType === 'INSERT' || payload.eventType === 'UPDATE')) {
          const row = (payload.new || {}) as { payload?: { mood?: string; notes?: string } };
          const moodInfo = row.payload?.mood ? ` (Mood: ${row.payload.mood})` : '';
          triggerNotification({
            category: 'notes',
            title: 'Soffie Menambahkan Catatan Siklus 🌸',
            message: `Soffie baru saja mencatat siklus & mood hari ini${moodInfo}. Berikan perhatian manis dan pelukan hangat ya!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'intimate_logs' }, (payload) => {
        if (loadedDomainsRef.current.has('intimateLogs')) {
          scheduleRefresh('intimate', refreshIntimateLogs);
        }
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        if (payload.eventType === 'INSERT') {
          const partner = currentProfile === 'Savero' ? 'Soffie' : 'Savero';
          triggerNotification({
            category: 'notes',
            title: `${partner} Menambahkan Catatan Momen Mesra 💋`,
            message: `${partner} baru saja menambahkan catatan momen spesial berdua ke log intim.`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'daily_checkins' }, (payload) => {
        scheduleRefresh('daily', refreshDaily);
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = payload.new as { profile?: string; diary_text?: string } | undefined;
        if (row && row.profile && row.profile !== currentProfile) {
          triggerNotification({
            category: 'photo',
            title: `${row.profile} Menambahkan Foto & Instant Baru 📸`,
            message: row.diary_text ? `"${row.diary_text}"` : `${row.profile} baru saja mengunggah foto dan momen hari ini!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'streak_restores' }, (payload) => {
        scheduleRefresh('daily', refreshDaily);
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = (payload.new || {}) as { restored_by?: string };
        const restoredBy = row.restored_by || (currentProfile === 'Savero' ? 'Soffie' : 'Savero');
        if (restoredBy !== currentProfile && payload.eventType === 'INSERT') {
          triggerNotification({
            category: 'streak',
            title: `${restoredBy} Memulihkan Streak Cinta 🔥`,
            message: `Streak cinta Savero & Soffie telah kembali menyala berkat ${restoredBy}!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'meeting_confirmations' }, (payload) => {
        scheduleRefresh('daily', refreshDaily);
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = (payload.new || payload.old) as { profile?: string } | undefined;
        if (payload.eventType === 'INSERT' && row && row.profile && row.profile !== currentProfile) {
          triggerNotification({
            category: 'streak',
            title: `${row.profile} Mengonfirmasi Bertemu Hari Ini 💞`,
            message: `${row.profile} telah mengisi hati penuh & mengonfirmasi pertemuan berdua hari ini!`,
            settings: notifSettings
          });
        } else if (payload.eventType === 'DELETE' && row && row.profile && row.profile !== currentProfile) {
          triggerNotification({
            category: 'hammer',
            title: `${row.profile} Membocorkan Konfirmasi Temu 🔨`,
            message: `${row.profile} membatalkan status pertemuan hari ini dengan palu.`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'profile_heart_progress' }, () => { scheduleRefresh('heart', refreshHeartProgress); })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'profile_daily_heart_progress' }, () => { scheduleRefresh('dailyHeart', refreshDailyHeartProgress); })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'meeting_fill_progress' }, () => { scheduleRefresh('meetingFill', refreshMeetingFillProgress); })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'shared_media_catalog' }, (payload) => {
        if (loadedDomainsRef.current.has('mediaCatalog')) {
          scheduleRefresh('mediaCatalog', refreshSharedMediaCatalog);
        }
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        if (payload.eventType === 'INSERT') {
          const partner = currentProfile === 'Savero' ? 'Soffie' : 'Savero';
          const row = payload.new as { kind?: string; payload?: { title?: string; name?: string; addedBy?: string } } | undefined;
          const mediaCreator = row?.payload?.addedBy || partner;
          if (mediaCreator !== currentProfile) {
            const mediaTitle = row?.payload?.title || row?.payload?.name;
            triggerNotification({
              category: 'movie',
              title: `${mediaCreator} Menambahkan Koleksi Tontonan Baru 🎬`,
              message: mediaTitle
                ? `${mediaCreator} menambahkan "${mediaTitle}" ke katalog tontonan bersama!`
                : `${mediaCreator} menambahkan tontonan baru ke katalog bersama!`,
              settings: notifSettings
            });
          }
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'favorite_singers' }, (payload) => {
        if (loadedDomainsRef.current.has('favoriteSingers')) {
          scheduleRefresh('favoriteSingers', refreshFavoriteSingers);
        }
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = payload.new as { profile?: string; payload?: { name?: string } } | undefined;
        if (payload.eventType === 'INSERT' && row && row.profile && row.profile !== currentProfile) {
          const singerName = row.payload?.name || 'seorang artis';
          triggerNotification({
            category: 'notes',
            title: `${row.profile} Menambahkan Artis Favorit Baru 🎵`,
            message: `${row.profile} menambahkan "${singerName}" ke daftar musik favorit cinta!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'app_photos' }, (payload) => {
        const changedKey = ((payload.new || payload.old) as { photo_key?: string } | undefined)?.photo_key;
        invalidateManagedPhoto(changedKey);
        if (payload.eventType === 'INSERT') {
          const currentProfile = activeProfileRef.current;
          const notifSettings = notificationsRef.current;
          const partner = currentProfile === 'Savero' ? 'Soffie' : 'Savero';
          const row = payload.new as { title?: string } | undefined;
          const photoTitle = row?.title;
          triggerNotification({
            category: 'photo',
            title: `${partner} Menambahkan Foto Kenangan Baru 🖼️`,
            message: photoTitle
              ? `${partner} mengunggah foto "${photoTitle}" ke album kenangan bersama!`
              : `${partner} baru saja menambahkan foto baru ke album kenangan bersama!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'memory_pins' }, (payload) => {
        scheduleRefresh('memoryPins', refreshMemoryPins);
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = (payload.new || {}) as { title?: string; addedBy?: string; payload?: { title?: string; addedBy?: string } };
        const pinData = row.payload || row;
        const addedBy = pinData.addedBy || (currentProfile === 'Savero' ? 'Soffie' : 'Savero');
        const title = pinData.title;
        if (payload.eventType === 'INSERT' && addedBy && addedBy !== currentProfile) {
          triggerNotification({
            category: 'pin',
            title: `${addedBy} Menambahkan Pin Kenangan Baru 📍`,
            message: title ? `Pin "${title}" telah ditambahkan ke peta kenangan cinta!` : `${addedBy} menambahkan lokasi kenangan baru di peta!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'wishlist_places' }, (payload) => {
        if (loadedDomainsRef.current.has('wishlistPlaces')) {
          scheduleRefresh('wishlistPlaces', refreshWishlistPlaces);
        }
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = (payload.new || {}) as { payload?: { name?: string; requestedBy?: string; isVisited?: boolean }; name?: string; requestedBy?: string; isVisited?: boolean };
        const place = row.payload || row;
        const placeName = place?.name;
        const requestedBy = place?.requestedBy || (currentProfile === 'Savero' ? 'Soffie' : 'Savero');
        if (payload.eventType === 'INSERT' && requestedBy !== currentProfile && placeName) {
          triggerNotification({
            category: 'wishlist',
            title: `${requestedBy} Menambahkan Wishlist Kencan 💖`,
            message: `Tempat kencan "${placeName}" telah ditambahkan ke wishlist impian kalian!`,
            settings: notifSettings
          });
        } else if (payload.eventType === 'UPDATE' && place?.isVisited) {
          const partner = currentProfile === 'Savero' ? 'Soffie' : 'Savero';
          triggerNotification({
            category: 'wishlist',
            title: `${partner} Menandai Wishlist Terwujud! 🎉`,
            message: `Tempat kencan "${placeName || 'impian'}" ditandai sudah dikunjungi bersama!`,
            settings: notifSettings
          });
        }
      })
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'daily_checkin_replies' }, (payload) => {
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const row = payload.new as {
          id: string;
          author_profile: string;
          target_profile: string;
          text: string;
          emoji?: string | null;
          created_at: string;
        } | undefined;
        if (!row || !row.id) return;
        const incomingReply: InstantReply = {
          id: String(row.id),
          targetProfile: row.target_profile as CoupleProfile,
          authorProfile: row.author_profile as CoupleProfile,
          text: row.text,
          emoji: row.emoji || undefined,
          createdAt: row.created_at
        };
        setInstantReplies((prev) => {
          if (prev.some((r) => r.id === incomingReply.id)) return prev;
          const updated = [incomingReply, ...prev].slice(0, 50);
          appStorage.saveInstantReplies(updated);
          return updated;
        });
        if (incomingReply.authorProfile !== currentProfile) {
          triggerNotification({
            category: 'reply',
            title: `${incomingReply.authorProfile} Memberikan Balasan Cinta 💬`,
            message: incomingReply.emoji ? `${incomingReply.emoji} "${incomingReply.text}"` : `"${incomingReply.text}"`,
            settings: notifSettings
          });
        }
      })
      .on('broadcast', { event: 'instant_reply' }, ({ payload }) => {
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const reply = payload as InstantReply;
        if (reply && reply.authorProfile !== currentProfile) {
          setInstantReplies((prev) => {
            if (prev.some((r) => r.id === reply.id)) return prev;
            const updated = [reply, ...prev].slice(0, 50);
            appStorage.saveInstantReplies(updated);
            return updated;
          });
          triggerNotification({
            category: 'reply',
            title: `${reply.authorProfile} Memberikan Balasan Cinta 💬`,
            message: reply.emoji ? `${reply.emoji} "${reply.text}"` : `"${reply.text}"`,
            settings: notifSettings
          });
        }
      })
      .on('broadcast', { event: 'delete_reply' }, ({ payload }) => {
        const data = payload as { id?: string };
        if (data?.id) {
          setInstantReplies((prev) => {
            const updated = prev.filter((r) => r.id !== data.id);
            appStorage.saveInstantReplies(updated);
            return updated;
          });
        }
      })
      .on('broadcast', { event: 'couple_event' }, ({ payload }) => {
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        if (payload && payload.sender !== currentProfile) {
          triggerNotification({
            category: payload.category,
            title: payload.title,
            message: payload.body,
            settings: notifSettings
          });
        }
        if ((payload?.category === 'wishlist' || payload?.type === 'wishlist_update') && loadedDomainsRef.current.has('wishlistPlaces')) {
          scheduleRefresh('wishlistPlaces', refreshWishlistPlaces);
        }
      })
      .on('broadcast', { event: 'movie_night_update' }, ({ payload }) => {
        const currentProfile = activeProfileRef.current;
        const notifSettings = notificationsRef.current;
        const plan = (payload ?? null) as MovieNightPlan | null;
        setMovieNightPlan(plan);
        appStorage.saveMovieNightPlan(plan);
        if (plan && plan.plannedBy !== currentProfile) {
          triggerNotification({
            category: 'movie',
            title: `${plan.plannedBy} Menambahkan Jadwal Nonton 🎬`,
            message: `Kencan nonton "${plan.movieTitle}" telah dikonfirmasi oleh ${plan.plannedBy}!`,
            settings: notifSettings
          });
        }
      })
      .subscribe();

    realtimeChannelRef.current = channel;

    // Auto catch-up sync dengan cooldown 20 detik (mencegah badai request saat visibilitychange + focus berurutan)
    const handleCatchUpOnWake = () => {
      if (typeof document === 'undefined' || document.visibilityState !== 'visible') return;
      const now = Date.now();
      if (now - lastWakeSyncAtRef.current < 20_000) return;
      lastWakeSyncAtRef.current = now;

      void refreshDaily();
      void refreshDailyHeartProgress();
      void refreshMeetingFillProgress();
      void refreshMemoryPins();
      void refreshMovieNightPlan();
      if (loadedDomainsRef.current.has('cycles')) void refreshCycleRecords();
      if (loadedDomainsRef.current.has('intimateLogs')) void refreshIntimateLogs();
      if (loadedDomainsRef.current.has('wishlistPlaces')) void refreshWishlistPlaces();
    };
    document.addEventListener('visibilitychange', handleCatchUpOnWake);
    window.addEventListener('focus', handleCatchUpOnWake);

    return () => {
      for (const timerId of refreshTimers.values()) {
        window.clearTimeout(timerId);
      }
      refreshTimers.clear();
      document.removeEventListener('visibilitychange', handleCatchUpOnWake);
      window.removeEventListener('focus', handleCatchUpOnWake);
      if (realtimeChannelRef.current === channel) {
        realtimeChannelRef.current = null;
      }
      void realtimeClient.removeChannel(channel);
    };
  }, [accountProfile, isAdminAccount, authenticated]);

  useEffect(() => {
    if (isSupabaseConfigured && (!authenticated || (!accountProfile && !isAdminAccount))) return;
    let lastDay = getJakartaDate();
    const timer = window.setInterval(() => {
      const today = getJakartaDate();
      if (today === lastDay) return;
      lastDay = today;
      if (!supabase) {
        const progress = { Savero: 0, Soffie: 0 };
        setMeetingFillProgress(progress);
        appStorage.saveMeetingFillProgress(today, progress);
        setHeartProgress(progress);
        return;
      }
      void Promise.all([loadMeetingFillProgress(), loadProfileHeartProgress()]).then(([meetingProgress, dailyProgress]) => {
        setMeetingFillProgress(meetingProgress);
        appStorage.saveMeetingFillProgress(today, meetingProgress);
        setHeartProgress(dailyProgress);
      }).catch((error: unknown) => {
        setDailyActionError(error instanceof Error ? error.message : 'Progres konfirmasi bertemu gagal dimuat ulang.');
      });
    }, 60_000);
    return () => window.clearInterval(timer);
  }, [accountProfile, isAdminAccount, authenticated]);

  useEffect(() => {
    if (!themeNotice) return;
    const noticeTimer = window.setTimeout(() => setThemeNotice(null), 2300);
    return () => window.clearTimeout(noticeTimer);
  }, [themeNotice]);

  useEffect(() => {
    const playForInteractiveTarget = (event: MouseEvent) => {
      const target = event.target;
      if (!(target instanceof Element)) return;
      const appRoot = target.closest('.app-clay-theme');
      const interactive = target.closest('button, a, [role="button"], input[type="checkbox"], input[type="radio"], select, [class~="cursor-pointer"]');
      if (!appRoot || !interactive || interactive.matches(':disabled, [aria-disabled="true"]')) return;
      if (interactive.matches('.profile-progress-heart')) return;
      if (soundManager.wasPlayedRecently()) return;

      const closeButton = interactive.matches('button') && (
        interactive.classList.contains('app-close-button') ||
        /close|tutup|batal/i.test(`${interactive.getAttribute('aria-label') ?? ''} ${interactive.getAttribute('title') ?? ''}`)
      );
      if (closeButton) soundManager.playClose();
      else soundManager.playTap();
    };

    document.addEventListener('click', playForInteractiveTarget);
    return () => document.removeEventListener('click', playForInteractiveTarget);
  }, []);

  // Inactivity Auto-Lock Timer (15 minutes)
  const inactivityTimerRef = useRef<NodeJS.Timeout | null>(null);

  const resetInactivityTimer = () => {
    if (inactivityTimerRef.current) clearTimeout(inactivityTimerRef.current);
    inactivityTimerRef.current = setTimeout(() => {
      setIsLocked(true);
    }, 15 * 60 * 1000);
  };

  useEffect(() => {
    let lastReset = Date.now();
    const handleActivity = () => {
      const now = Date.now();
      if (now - lastReset > 10_000) {
        lastReset = now;
        resetInactivityTimer();
      }
    };
    window.addEventListener('mousemove', handleActivity, { passive: true });
    window.addEventListener('keydown', handleActivity, { passive: true });
    window.addEventListener('touchstart', handleActivity, { passive: true });

    resetInactivityTimer();

    return () => {
      if (inactivityTimerRef.current) clearTimeout(inactivityTimerRef.current);
      window.removeEventListener('mousemove', handleActivity);
      window.removeEventListener('keydown', handleActivity);
      window.removeEventListener('touchstart', handleActivity);
    };
  }, []);

  // Sync Dark Mode class to <html> element
  useEffect(() => {
    if (settings.darkMode) {
      document.documentElement.classList.add('dark');
    } else {
      document.documentElement.classList.remove('dark');
    }
  }, [settings.darkMode]);

  // If in guest mode and activeSection is sensitive, redirect to beranda
  useEffect(() => {
    if (settings.isGuestMode && activeSection === 'siklus') {
      setActiveSection('beranda');
    }
  }, [settings.isGuestMode, activeSection]);

  // Handlers for state updates
  const handleUpdateSettings = (newSettings: AppSettings) => {
    if (settings.darkMode !== newSettings.darkMode) {
      setThemeNotice(newSettings.darkMode ? 'Mode malam aktif' : 'Mode terang aktif');
      soundManager.playChime();
    }
    setSettings(newSettings);
    appStorage.saveSettings(newSettings);
  };

  const handleToggleGuestMode = () => {
    const nextMode = !settings.isGuestMode;
    const updated = { ...settings, isGuestMode: nextMode };
    handleUpdateSettings(updated);
    soundManager.playTap();
  };

  const handleToggleDarkMode = () => {
    const updated = { ...settings, darkMode: !settings.darkMode };
    handleUpdateSettings(updated);
  };

  const handleSelectProfile = (profile: 'Savero' | 'Soffie') => {
    if (accountProfile && !adminMode) return;
    if (isAdminAccount && !adminMode) return;
    setActiveProfile(profile);
    appStorage.saveActiveProfile(profile);
  };

  const handleToggleAdminMode = () => {
    if (!isAdminAccount) return;
    if (adminMode && accountProfile) {
      setActiveProfile(accountProfile);
      appStorage.saveActiveProfile(accountProfile);
    }
    setAdminMode((enabled) => !enabled);
  };

  const handleProfileSetupComplete = async (profile: CoupleProfile) => {
    setAccountProfile(profile);
    setActiveProfile(profile);
    appStorage.saveActiveProfile(profile);
    setProfileReady(false);
    try {
      const [dailyResult, progressResult] = await Promise.allSettled([loadCoupleDaily(), loadProfileHeartProgress()]);
      const loadErrors: string[] = [];
      if (dailyResult.status === 'fulfilled') {
        setDailyCheckins(dailyResult.value.logs);
        setStreakRestores(dailyResult.value.restores);
        setMeetingConfirmations(dailyResult.value.meetings);
        appStorage.saveDailyCheckins(dailyResult.value.logs);
        appStorage.saveStreakRestores(dailyResult.value.restores);
        appStorage.saveMeetingConfirmations(dailyResult.value.meetings);
      } else {
        loadErrors.push(dailyResult.reason instanceof Error ? dailyResult.reason.message : 'Data harian gagal dimuat.');
      }
      if (progressResult.status === 'fulfilled') {
        setHeartProgress(progressResult.value);
      } else {
        loadErrors.push(progressResult.reason instanceof Error ? progressResult.reason.message : 'Progres hati gagal dimuat.');
      }
      try {
        const sharedPins = await loadMemoryPins();
        setPins(sharedPins);
        appStorage.savePins(sharedPins);
        setMemoryPinsError(null);
      } catch (error) {
        const message = error instanceof Error ? error.message : 'Pin peta bersama gagal dimuat.';
        setMemoryPinsError(message);
        loadErrors.push(message);
      }
      try {
        const sharedPlaces = await loadWishlistPlaces();
        if (sharedPlaces.length) {
          setWishlistPlaces(sharedPlaces);
          appStorage.saveWishlistPlaces(sharedPlaces);
        }
        setWishlistPlacesError(null);
      } catch (error) {
        console.warn('Wishlist tempat gagal dimuat dari Supabase:', error);
      }
      setDailyActionError(loadErrors.length ? loadErrors.join(' ') : null);
    } catch (error) {
      setDailyActionError(error instanceof Error ? error.message : 'Data profil gagal dimuat.');
    } finally {
      setProfileReady(true);
    }
  };

  const handleUpdateMood = (profile: 'Savero' | 'Soffie', expression: MoodExpression) => {
    setCoupleMoodLog((current) => {
      const updated = { ...current, [profile]: { expression, updatedAt: new Date().toISOString() } };
      appStorage.saveCoupleMoodLog(updated);
      return updated;
    });
  };

  const handleSaveMoodDiary = (profile: 'Savero' | 'Soffie', expression: MoodExpression, content: string) => {
    const now = new Date().toISOString();
    const date = localDateKey();
    setMoodDiary((current) => {
      const existing = current.find((entry) => entry.profile === profile && entry.date === date);
      const entry: MoodDiaryEntry = {
        id: existing?.id ?? `diary-${profile.toLowerCase()}-${date}`,
        profile,
        date,
        expression,
        content: content.trim(),
        createdAt: existing?.createdAt ?? now,
        updatedAt: now
      };
      const updated = existing
        ? current.map((item) => item.id === existing.id ? entry : item)
        : [entry, ...current];
      appStorage.saveMoodDiary(updated);
      return updated;
    });
    sendCoupleBroadcast('couple_event', {
      category: 'notes',
      sender: profile,
      title: `Catatan Baru dari ${profile} 📝`,
      body: content.trim() || 'Catatan perasaan baru telah ditulis.'
    });
  };

  const handleSaveDailyCheckin = async (input: { expression: MoodExpression; rating: number; diaryText: string; photo?: Blob | null }) => {
    const date = getJakartaDate();
    try {
      if (supabase && isAdminAccount && !accountProfile && !adminMode) {
        throw new Error('Aktifkan Mode Admin sebelum mengubah data profil.');
      }
      const entry = supabase && (accountProfile || adminMode)
        ? await saveDailyCheckin({ ...input, profile: adminMode ? activeProfile : accountProfile!, adminMode })
        : {
            id: `local-${activeProfile}-${date}`, user_id: `local-${activeProfile}`, profile: activeProfile,
            log_date: date, expression: input.expression, rating: input.rating, diary_text: input.diaryText.trim() || null,
            photo_path: null, photo_url: input.photo ? URL.createObjectURL(input.photo) : null,
            expires_at: new Date(Date.now() + 100 * 365 * 24 * 60 * 60 * 1000).toISOString(),
            created_at: new Date().toISOString(), updated_at: new Date().toISOString()
          } satisfies DailyCheckin;
      setCoupleMoodLog((current) => {
        const updated = { ...current, [activeProfile]: { expression: input.expression, updatedAt: new Date().toISOString() } };
        appStorage.saveCoupleMoodLog(updated);
        return updated;
      });
      setDailyCheckins((current) => {
        const updated = [entry, ...current.filter((item) => !(item.profile === entry.profile && item.log_date === entry.log_date))];
        appStorage.saveDailyCheckins(updated);
        return updated;
      });
      setDailyActionError(null);
      sendCoupleBroadcast('couple_event', {
        category: 'photo',
        sender: activeProfile,
        title: `Instant Cinta Baru dari ${activeProfile} 📸`,
        body: input.diaryText.trim() || 'Foto baru telah dibagikan!'
      });
    } catch (error) {
      setDailyActionError(error instanceof Error ? error.message : 'Log harian gagal disimpan. Coba lagi.');
      throw error;
    }
  };

  const handleRestoreStreak = async () => {
    if (!supabase) {
      const restoredAt = new Date().toISOString();
      const latest = streakRestores[0];
      if (latest && Date.now() - new Date(latest.restored_at).getTime() < 7 * 86400000) throw new Error('Pemulihan tersedia kembali setelah masa 7 hari.');
      const entry = { missed_date: getJakartaDate(new Date(Date.now() - 86400000)), restored_by: `local-${activeProfile}`, restored_at: restoredAt };
      setStreakRestores((current) => { const updated = [entry, ...current]; appStorage.saveStreakRestores(updated); return updated; });
      return;
    }
    await restoreStreak();
    const daily = await loadCoupleDaily();
    setDailyCheckins(daily.logs); setStreakRestores(daily.restores); setMeetingConfirmations(daily.meetings);
    appStorage.saveDailyCheckins(daily.logs); appStorage.saveStreakRestores(daily.restores); appStorage.saveMeetingConfirmations(daily.meetings);
  };

  const handleConfirmMeeting = async () => {
    if (supabase && isAdminAccount && !accountProfile && !adminMode) {
      throw new Error('Aktifkan Mode Admin sebelum mengubah data profil.');
    }
    if (supabase && adminMode) {
      const entry = await confirmMeeting(activeProfile, true);
      setMeetingConfirmations((current) => { const updated = [entry, ...current.filter((item) => !(item.profile === entry.profile && item.meeting_date === entry.meeting_date))]; appStorage.saveMeetingConfirmations(updated); return updated; });
      return;
    }
    if (!supabase) {
      const entry: MeetingConfirmation = { id: `local-${activeProfile}-${getJakartaDate()}`, user_id: `local-${activeProfile}`, profile: activeProfile, meeting_date: getJakartaDate(), confirmed_at: new Date().toISOString() };
      setMeetingConfirmations((current) => { const updated = [entry, ...current.filter((item) => !(item.profile === entry.profile && item.meeting_date === entry.meeting_date))]; appStorage.saveMeetingConfirmations(updated); return updated; });
      return;
    }
    const entry = await confirmMeeting();
    setMeetingConfirmations((current) => { const updated = [entry, ...current.filter((item) => item.id !== entry.id)]; appStorage.saveMeetingConfirmations(updated); return updated; });
  };

  const handleCancelMeeting = async () => {
    if (supabase && isAdminAccount && !accountProfile && !adminMode) {
      throw new Error('Aktifkan Mode Admin sebelum mengubah data profil.');
    }
    const profile = adminMode ? activeProfile : accountProfile ?? activeProfile;
    if (supabase) await cancelMeetingConfirmation(profile, adminMode);
    const today = getJakartaDate();
    setMeetingConfirmations((current) => {
      const updated = current.filter((item) => !(item.profile === profile && item.meeting_date === today));
      appStorage.saveMeetingConfirmations(updated);
      return updated;
    });
    setMeetingFillProgress((current) => {
      const updated = { ...current, [profile]: 0 };
      appStorage.saveMeetingFillProgress(today, updated);
      return updated;
    });
    setDailyActionError(null);
  };

  const handleSendInstantReply = async (targetProfile: CoupleProfile, text: string, emoji?: string) => {
    const trimmed = text.trim();
    if (!trimmed) return;

    let persistedReply: InstantReply | null = null;
    if (supabase) {
      persistedReply = await saveInstantReply({
        targetProfile,
        authorProfile: activeProfile,
        text: trimmed,
        emoji,
        adminMode
      });
    }

    const replyToSave: InstantReply = persistedReply || {
      id: `reply-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      targetProfile,
      authorProfile: activeProfile,
      text: trimmed,
      emoji,
      createdAt: new Date().toISOString()
    };

    setInstantReplies((prev) => {
      if (prev.some((r) => r.id === replyToSave.id)) return prev;
      const updated = [replyToSave, ...prev].slice(0, 50);
      appStorage.saveInstantReplies(updated);
      return updated;
    });

    sendCoupleBroadcast('instant_reply', replyToSave);
  };

  const handleDeleteInstantReply = async (replyId: string) => {
    setInstantReplies((prev) => {
      const updated = prev.filter((r) => r.id !== replyId);
      appStorage.saveInstantReplies(updated);
      return updated;
    });

    void deleteInstantReply(replyId);

    sendCoupleBroadcast('delete_reply', { id: replyId });
  };

  const recordDailyHeartProgress = (profile: CoupleProfile, percentage: number) => {
    const progressDate = getJakartaDate();
    const isReset = percentage <= 0;
    setDailyHeartProgress((current) => {
      const existing = current.find(
        (entry) => entry.profile === profile && entry.progress_date === progressDate
      );
      const value = isReset ? 0 : Math.max(existing?.percentage ?? 0, percentage);
      const updated = existing
        ? current.map((entry) => (entry === existing ? { ...entry, percentage: value } : entry))
        : [{ profile, progress_date: progressDate, percentage: value }, ...current];
      appStorage.saveDailyHeartProgress(updated);
      return updated;
    });
  };

  const handleHeartProgressChange = async (percentage: number) => {
    if (supabase && isAdminAccount && !accountProfile && !adminMode) {
      setDailyActionError('Aktifkan Mode Admin sebelum mengubah progres profil.');
      return;
    }
    const profile = adminMode ? activeProfile : accountProfile ?? activeProfile;
    const isReset = percentage <= 0;

    setHeartProgress((current) => ({
      ...current,
      [profile]: isReset ? 0 : Math.max(current[profile], percentage)
    }));
    recordDailyHeartProgress(profile, percentage);

    if (!supabase || (!accountProfile && !adminMode)) return;
    try {
      const savedPercentage = adminMode
        ? await saveAdminHeartProgress(profile, isReset ? 0 : percentage)
        : await saveMyHeartProgress(isReset ? 0 : percentage);
      const nextVal = isReset ? 0 : Math.max(percentage, savedPercentage);
      setHeartProgress((current) => ({
        ...current,
        [profile]: nextVal
      }));
      recordDailyHeartProgress(profile, nextVal);
      setDailyActionError(null);
    } catch (error) {
      const message = error instanceof Error ? error.message : 'Progres hati gagal disimpan.';
      setDailyActionError(message);
    }
  };

  const handleMeetingFillProgressChange = async (percentage: number) => {
    if (supabase && isAdminAccount && !accountProfile && !adminMode) {
      setDailyActionError('Aktifkan Mode Admin sebelum mengubah progres profil.');
      return;
    }
    const profile = adminMode ? activeProfile : accountProfile ?? activeProfile;
    const isReset = percentage <= 0;

    setMeetingFillProgress((current) => {
      const updated = {
        ...current,
        [profile]: isReset ? 0 : Math.max(current[profile], percentage)
      };
      appStorage.saveMeetingFillProgress(getJakartaDate(), updated);
      return updated;
    });

    if (!supabase || (!accountProfile && !adminMode)) return;
    try {
      const savedPercentage = adminMode
        ? await saveAdminMeetingFillProgress(profile, isReset ? 0 : percentage)
        : await saveMyMeetingFillProgress(isReset ? 0 : percentage);
      setMeetingFillProgress((current) => {
        const updated = {
          ...current,
          [profile]: isReset ? 0 : Math.max(current[profile], savedPercentage)
        };
        appStorage.saveMeetingFillProgress(getJakartaDate(), updated);
        return updated;
      });
      setDailyActionError(null);
    } catch (error) {
      const message =
        error instanceof Error ? error.message : 'Progres konfirmasi bertemu gagal disimpan.';
      setDailyActionError(message);
    }
  };

  const handleAddPin = async (pin: MemoryPin) => {
    try {
      if (isSupabaseConfigured) await saveMemoryPin(pin);
    } catch (error) {
      setMemoryPinsError(error instanceof Error ? error.message : 'Pin gagal disimpan ke Supabase.');
      throw error;
    }
    setPins((current) => {
      const updated = [pin, ...current.filter((item) => item.id !== pin.id)];
      appStorage.savePins(updated);
      return updated;
    });
    setMemoryPinsError(null);
    sendCoupleBroadcast('couple_event', {
      category: 'pin',
      sender: activeProfile,
      title: `Pin Baru dari ${activeProfile} 📍`,
      body: `Pin "${pin.title}" telah ditambahkan ke peta kenangan!`
    });
  };

  const handleUpdatePin = async (pin: MemoryPin) => {
    try {
      if (isSupabaseConfigured) await saveMemoryPin(pin);
    } catch (error) {
      setMemoryPinsError(error instanceof Error ? error.message : 'Perubahan pin gagal disimpan ke Supabase.');
      throw error;
    }
    setPins((current) => {
      const updated = current.map((item) => item.id === pin.id ? pin : item);
      appStorage.savePins(updated);
      return updated;
    });
    setMemoryPinsError(null);
  };

  const handleDeletePin = async (pinId: string) => {
    try {
      if (isSupabaseConfigured) await deleteMemoryPin(pinId);
    } catch (error) {
      setMemoryPinsError(error instanceof Error ? error.message : 'Pin gagal dihapus dari Supabase.');
      throw error;
    }
    setPins((current) => {
      const updated = current.filter((pin) => pin.id !== pinId);
      appStorage.savePins(updated);
      return updated;
    });
    setMemoryPinsError(null);
  };

  const handleOpenPinInMap = (pin: MemoryPin) => {
    setSelectedPinIdForMap(pin.id);
    setIsBelowFoldReady(true);
    handleSelectSection('beranda');
    scrollToElement('#peta-kenangan');
  };

  const handleAddCycle = (cycle: CycleRecord) => {
    const updated = [cycle, ...cycles.filter((c) => c.id !== cycle.id)];
    setCycles(updated);
    appStorage.saveCycles(updated);
    if (isSupabaseConfigured) {
      void saveCycleRecord(cycle).catch((err) => console.warn('Supabase save cycle failed:', err));
    }
  };

  const handleUpdateCycle = (cycle: CycleRecord) => {
    const updated = cycles.map((c) => (c.id === cycle.id ? cycle : c));
    setCycles(updated);
    appStorage.saveCycles(updated);
    if (isSupabaseConfigured) {
      void saveCycleRecord(cycle).catch((err) => console.warn('Supabase update cycle failed:', err));
    }
  };

  const handleAddIntimateLog = (log: IntimateLog) => {
    const updated = [log, ...intimateLogs.filter((l) => l.id !== log.id)];
    setIntimateLogs(updated);
    appStorage.saveIntimateLogs(updated);
    if (isSupabaseConfigured) {
      void saveIntimateLog(log).catch((err) => console.warn('Supabase save intimate log failed:', err));
    }
  };

  const handleDeleteIntimateLog = (id: string) => {
    const updated = intimateLogs.filter((l) => l.id !== id);
    setIntimateLogs(updated);
    appStorage.saveIntimateLogs(updated);
    if (isSupabaseConfigured) {
      void deleteIntimateLog(id).catch((err) => console.warn('Supabase delete intimate log failed:', err));
    }
  };

  const persistMediaItem = async (kind: 'movie' | 'tv' | 'person', item: MovieItem | TvSeries | ActorItem) => {
    if (isSupabaseConfigured) {
      try {
        await saveSharedMediaItem(kind, item);
        setMediaCatalogError(null);
      } catch (error) {
        setMediaCatalogError(error instanceof Error ? error.message : 'Katalog bersama gagal disimpan.');
        throw error;
      }
    }
  };

  const handleAddMovie = async (movie: MovieItem) => {
    await persistMediaItem('movie', movie);
    const updated = [movie, ...movies.filter((item) => item.tmdbId !== movie.tmdbId)];
    setMovies(updated);
    appStorage.saveMovies(updated);
  };

  const handleUpdateMovie = async (movie: MovieItem) => {
    await persistMediaItem('movie', movie);
    setMovies((current) => {
      const updated = current.map((item) => item.tmdbId === movie.tmdbId ? movie : item);
      appStorage.saveMovies(updated);
      return updated;
    });
  };

  const handleSaveMovieNightPlan = async (plan: MovieNightPlan | null) => {
    setMovieNightPlan(plan);
    appStorage.saveMovieNightPlan(plan);

    if (isSupabaseConfigured && supabase) {
      try {
        if (plan) {
          await saveMovieNightPlan(plan);
        } else if (movieNightPlan?.id) {
          await deleteMovieNightPlan(movieNightPlan.id);
        }
      } catch (err) {
        console.warn('Gagal menyinkronkan jadwal movie night ke Supabase:', err);
      }

      // Broadcast realtime event ke pasangan
      sendCoupleBroadcast('movie_night_update', plan);
    }
  };

  const handleCompleteMovieNightPlan = async () => {
    if (!movieNightPlan) return;
    const planId = movieNightPlan.id;
    const targetMovie = movies.find(
      (m) => m.id === movieNightPlan.movieId || m.title.toLowerCase() === movieNightPlan.movieTitle.toLowerCase()
    );
    if (targetMovie) {
      await handleUpdateMovie({
        ...targetMovie,
        status: 'together',
        watchedDate: new Date().toISOString().slice(0, 10)
      });
    }

    setMovieNightPlan(null);
    appStorage.saveMovieNightPlan(null);

    if (isSupabaseConfigured && supabase) {
      try {
        await deleteMovieNightPlan(planId);
      } catch (err) {
        console.warn('Gagal menyelesaikan jadwal movie night di Supabase:', err);
      }

      // Broadcast realtime clear event ke pasangan
      sendCoupleBroadcast('movie_night_update', null);
    }
  };

  const handleRemoveMovie = async (movie: MovieItem): Promise<void> => {
    // 1. Local-first immediate removal: works offline or without Supabase
    setMovies((current) => {
      const remainingMovies = current.filter((item) => {
        if (movie.id && item.id === movie.id) return false;
        if (movie.tmdbId && item.tmdbId === movie.tmdbId) return false;
        return true;
      });
      appStorage.saveMovies(remainingMovies);
      return remainingMovies;
    });
    setMediaCatalogError(null);

    // 2. Cloud sync if Supabase is connected and tmdbId is present
    if (isSupabaseConfigured && movie.tmdbId) {
      try {
        await removeSharedMediaItem('movie', movie.tmdbId);
      } catch (err) {
        console.warn('Gagal menghapus film dari Supabase, namun tetap berhasil dihapus dari penyimpanan lokal:', err);
      }
    }
  };

  const handleAddTvSeries = async (series: TvSeries) => {
    await persistMediaItem('tv', series);
    const updated = [series, ...tvSeries.filter((item) => item.tmdbId !== series.tmdbId)];
    setTvSeries(updated);
    appStorage.saveTvSeries(updated);
  };

  const handleUpdateTvSeries = async (series: TvSeries) => {
    await persistMediaItem('tv', series);
    setTvSeries((current) => {
      const updated = current.map((item) => item.tmdbId === series.tmdbId ? series : item);
      appStorage.saveTvSeries(updated);
      return updated;
    });
  };

  const handleRemoveTvSeries = async (series: TvSeries): Promise<void> => {
    // 1. Local-first immediate removal: works offline or without Supabase
    setTvSeries((current) => {
      const remainingTvSeries = current.filter((item) => {
        if (series.id && item.id === series.id) return false;
        if (series.tmdbId && item.tmdbId === series.tmdbId) return false;
        return true;
      });
      appStorage.saveTvSeries(remainingTvSeries);
      return remainingTvSeries;
    });
    setMediaCatalogError(null);

    // 2. Cloud sync if Supabase is connected and tmdbId is present
    if (isSupabaseConfigured && series.tmdbId) {
      try {
        await removeSharedMediaItem('tv', series.tmdbId);
      } catch (err) {
        console.warn('Gagal menghapus serial TV dari Supabase, namun tetap berhasil dihapus dari penyimpanan lokal:', err);
      }
    }
  };

  const handleToggleActorLike = async (actorId: string, likedBy: 'Savero' | 'Soffie' | 'Berdua') => {
    const actor = actors.find((item) => item.id === actorId);
    if (!actor) return;
    const updatedActor = { ...actor, likedBy };
    await persistMediaItem('person', updatedActor);
    setActors((current) => {
      const updated = current.map((item) => item.id === actorId ? updatedActor : item);
      appStorage.saveActors(updated);
      return updated;
    });
  };

  const handleUpdateActor = async (actor: ActorItem) => {
    await persistMediaItem('person', actor);
    setActors((current) => {
      const updated = current.map((item) => item.id === actor.id ? actor : item);
      appStorage.saveActors(updated);
      return updated;
    });
  };

  const handleAddActor = async (actor: ActorItem) => {
    await persistMediaItem('person', actor);
    setActors((current) => {
      const updated = [actor, ...current.filter((item) => item.tmdbId !== actor.tmdbId)];
      appStorage.saveActors(updated);
      return updated;
    });
  };

  const handleRemoveActor = async (actor: ActorItem) => {
    // 1. Hapus langsung dari state & penyimpanan lokal
    setActors((current) => {
      const updated = current.filter((item) => {
        if (actor.id && item.id === actor.id) return false;
        if (actor.tmdbId && item.tmdbId === actor.tmdbId) return false;
        return true;
      });
      appStorage.saveActors(updated);
      return updated;
    });
    setMediaCatalogError(null);

    // 2. Sinkronkan penghapusan ke Supabase (tabel shared_media_catalog)
    if (isSupabaseConfigured && actor.tmdbId) {
      try {
        await removeSharedMediaItem('person', actor.tmdbId);
      } catch (err) {
        console.warn('Gagal menghapus aktor dari Supabase, namun sudah terhapus di lokal:', err);
      }
    }
  };

  const handleUpdateCollections = (updatedCollections: MovieCollection[]) => {
    setCollections(updatedCollections);
    appStorage.saveCollections(updatedCollections);
  };

  const handleAddWishlistPlace = async (place: WishlistPlace) => {
    try {
      if (isSupabaseConfigured) await saveWishlistPlace(place);
      setWishlistPlacesError(null);
    } catch (error) {
      console.warn('Gagal menyimpan wishlist ke Supabase:', error);
      setWishlistPlacesError(error instanceof Error ? error.message : 'Wishlist gagal disimpan ke Supabase.');
    }
    const updated = [place, ...wishlistPlaces.filter((item) => item.id !== place.id)];
    setWishlistPlaces(updated);
    appStorage.saveWishlistPlaces(updated);
    sendCoupleBroadcast('couple_event', {
      category: 'wishlist',
      sender: activeProfile,
      title: `Wishlist Baru dari ${activeProfile} 💖`,
      body: `Tempat "${place.name}" ditambahkan ke wishlist!`
    });
  };

  const handleUpdateWishlistPlace = async (place: WishlistPlace) => {
    try {
      if (isSupabaseConfigured) await saveWishlistPlace(place);
      setWishlistPlacesError(null);
    } catch (error) {
      console.warn('Gagal memperbarui wishlist di Supabase:', error);
      setWishlistPlacesError(error instanceof Error ? error.message : 'Perubahan wishlist gagal disimpan ke Supabase.');
    }
    const updated = wishlistPlaces.map((item) => item.id === place.id ? place : item);
    setWishlistPlaces(updated);
    appStorage.saveWishlistPlaces(updated);
    sendCoupleBroadcast('couple_event', {
      category: 'wishlist',
      sender: activeProfile,
      title: `Wishlist Diperbarui oleh ${activeProfile} ✨`,
      body: `Detail "${place.name}" diperbarui!`
    });
  };

  const handleDeleteWishlistPlace = async (placeId: string) => {
    const place = wishlistPlaces.find((p) => p.id === placeId);
    try {
      if (isSupabaseConfigured) await deleteWishlistPlace(placeId);
      setWishlistPlacesError(null);
    } catch (error) {
      console.warn('Gagal menghapus wishlist dari Supabase:', error);
      setWishlistPlacesError(error instanceof Error ? error.message : 'Wishlist gagal dihapus dari Supabase.');
    }
    const updated = wishlistPlaces.filter((item) => item.id !== placeId);
    setWishlistPlaces(updated);
    appStorage.saveWishlistPlaces(updated);
    sendCoupleBroadcast('couple_event', {
      category: 'wishlist',
      sender: activeProfile,
      title: `Wishlist Dihapus oleh ${activeProfile} 🗑️`,
      body: place ? `Tempat "${place.name}" dihapus dari wishlist.` : 'Satu tempat dihapus dari wishlist.'
    });
  };

  const handleMarkPlaceVisited = async (place: WishlistPlace) => {
    const updatedPlace: WishlistPlace = { ...place, isVisited: !place.isVisited };
    try {
      if (isSupabaseConfigured) await saveWishlistPlace(updatedPlace);
      setWishlistPlacesError(null);
    } catch (error) {
      console.warn('Gagal mengubah status kunjungan di Supabase:', error);
      setWishlistPlacesError(error instanceof Error ? error.message : 'Status kunjungan gagal disimpan ke Supabase.');
    }
    const updatedPlaces = wishlistPlaces.map((p) =>
      p.id === place.id ? updatedPlace : p
    );
    setWishlistPlaces(updatedPlaces);
    appStorage.saveWishlistPlaces(updatedPlaces);
    sendCoupleBroadcast('couple_event', {
      category: 'wishlist',
      sender: activeProfile,
      title: updatedPlace.isVisited ? `Wishlist Tercapai! 🎉` : `Status Wishlist Diubah`,
      body: `${activeProfile} menandai "${place.name}" ${updatedPlace.isVisited ? 'sudah dikunjungi!' : 'belum dikunjungi.'}`
    });

    if (!place.isVisited) {
      const newPin: MemoryPin = {
        id: 'pin-' + Date.now(),
        title: place.name,
        date: new Date().toISOString().split('T')[0],
        time: '20:00',
        description: `Kunjungan pertama wishlist kita di ${place.name} (${place.area}). ${place.notes || ''}`,
        photos: [],
        rating: 5,
        tags: [place.category, 'Wishlist Tercapai', place.area],
        category: place.category,
        lat: -6.995 + (Math.random() - 0.5) * 0.05,
        lng: 110.42 + (Math.random() - 0.5) * 0.05,
        mapUrl: place.mapUrl,
        status: 'visited',
        addedBy: place.requestedBy,
        isSensitive: false
      };
      void handleAddPin(newPin);
    }
  };

  const handleAddWishlistDrink = (drink: WishlistDrink) => {
    const updated = [drink, ...wishlistDrinks];
    setWishlistDrinks(updated);
    appStorage.saveWishlistDrinks(updated);
  };

  const handleUpdateWishlistDrink = (drink: WishlistDrink) => {
    const updated = wishlistDrinks.map((d) => (d.id === drink.id ? drink : d));
    setWishlistDrinks(updated);
    appStorage.saveWishlistDrinks(updated);
  };

  const handleAddLetter = (letter: LockedLetter) => {
    const updated = [letter, ...letters];
    setLetters(updated);
    appStorage.saveLetters(updated);
  };

  const handleUpdateLetter = (letter: LockedLetter) => {
    const updated = letters.map((item) => (item.id === letter.id ? letter : item));
    setLetters(updated);
    appStorage.saveLetters(updated);
  };

  const handleDeleteLetter = (letterId: string) => {
    const updated = letters.filter((letter) => letter.id !== letterId);
    setLetters(updated);
    appStorage.saveLetters(updated);
  };

  const handleOpenLetter = (letterId: string) => {
    const updated = letters.map((l) => (l.id === letterId ? { ...l, isOpened: true } : l));
    setLetters(updated);
    appStorage.saveLetters(updated);
  };

  const handleAddSong = (song: LoveSong) => {
    const updated = [song, ...songs];
    setSongs(updated);
    appStorage.saveSongs(updated);
  };

  const handleUpdateSong = (song: LoveSong) => {
    const updated = songs.map((item) => (item.id === song.id ? song : item));
    setSongs(updated);
    appStorage.saveSongs(updated);
  };

  const handleDeleteSong = (songId: string) => {
    const updated = songs.filter((song) => song.id !== songId);
    setSongs(updated);
    appStorage.saveSongs(updated);
  };

  const handleSaveFavoriteSinger = async (singer: FavoriteSinger) => {
    await saveFavoriteSinger(singer);
    setFavoriteSingers((current) => [
      singer,
      ...current.filter((item) => !(item.profile === singer.profile && item.musicBrainzId === singer.musicBrainzId))
    ]);
    setFavoriteSingersError(null);
  };

  const handleDeleteFavoriteSinger = async (profile: CoupleProfile, musicBrainzId: string) => {
    await deleteFavoriteSinger(profile, musicBrainzId);
    setFavoriteSingers((current) => current.filter((item) =>
      item.profile !== profile || item.musicBrainzId !== musicBrainzId
    ));
    setFavoriteSingersError(null);
  };

  const handleWipeCycleData = () => {
    appStorage.wipeCycleData();
    setCycles([]);
    setIntimateLogs([]);
    if (isSupabaseConfigured) {
      void wipeCycleAndIntimateRecords().catch((err) => console.warn('Supabase wipe cycle data failed:', err));
    }
  };

  const handleSelectSection = useCallback((sectionId: string) => {
    soundManager.playTap();
    if (sectionId === activeSection) {
      scrollToTop(true);
      return;
    }
    startTransition(() => {
      setActiveSection(sectionId);
    });
    // Defer reset scroll agar tidak terjadi layout thrashing saat mounting halaman baru
    requestAnimationFrame(() => {
      scrollToTop(false);
    });
  }, [activeSection]);

  const handleExploreClick = useCallback(() => {
    setIsBelowFoldReady(true);
    scrollToElement('#peta-kenangan');
  }, []);

  const handleAddMemoryClick = useCallback(() => {
    setIsBelowFoldReady(true);
    scrollToElement('#peta-kenangan');
  }, []);

  const heartProgressHandlerRef = useRef(handleHeartProgressChange);
  heartProgressHandlerRef.current = handleHeartProgressChange;

  const meetingFillProgressHandlerRef = useRef(handleMeetingFillProgressChange);
  meetingFillProgressHandlerRef.current = handleMeetingFillProgressChange;

  const handleHeartProgressChangeCallback = useCallback((percentage: number) => {
    void heartProgressHandlerRef.current(percentage);
  }, []);

  const handleMeetingFillProgressChangeCallback = useCallback((percentage: number) => {
    void meetingFillProgressHandlerRef.current(percentage);
  }, []);

  const handleSplashFinish = useCallback(() => {
    setIsSplashDone(true);
  }, []);

  const marqueePins = useMemo(
    () => (settings.isGuestMode ? pins.filter((pin) => !pin.isSensitive) : pins),
    [pins, settings.isGuestMode]
  );

  const handleMarqueePinClick = useCallback((pin: MemoryPin) => {
    setSelectedPinIdForMap(pin.id);
    setIsBelowFoldReady(true);
    scrollToElement('#peta-kenangan');
  }, []);
  const authClient = supabase;
  const handleSignOut = authClient ? () => { void authClient.auth.signOut(); } : undefined;

  if (!isSupabaseConfigured) {
    return (
      <div className="fixed inset-0 grid place-items-center bg-[#fff7f1] px-5 text-center text-[#57202c] dark:bg-[#21151a] dark:text-rose-50">
        <div className="max-w-md">
          <p className="text-lg font-bold">Konfigurasi login belum tersedia</p>
          <p className="mt-2 text-sm text-[#80646a] dark:text-rose-100/70">
            Akses aplikasi dikunci sampai VITE_SUPABASE_URL dan VITE_SUPABASE_ANON_KEY dipasang pada environment build hosting, lalu aplikasi di-build dan di-deploy ulang.
          </p>
        </div>
      </div>
    );
  }
  const renderAppContent = () => {
    // 1. Wait until auth session check resolves (covered by AppSplashScreen)
    if (!authReady) {
      return null;
    }

    // 2. Unauthenticated -> Login View (only after splash exits)
    if (!authenticated) {
      return isSplashDone ? (
        <Suspense fallback={null}>
          <SupabaseLogin />
        </Suspense>
      ) : null;
    }

    // 3. Profile Load Error View
    if (profileLoadError) {
      return isSplashDone ? (
        <div className="fixed inset-0 grid place-items-center bg-[#fff7f1] px-5 text-[#57202c] dark:bg-[#21151a] dark:text-rose-50">
          <div className="max-w-md text-center">
            <p className="text-lg font-bold">Profil belum berhasil dimuat</p>
            <p className="mt-2 text-sm text-[#80646a] dark:text-rose-100/70">{profileLoadError}</p>
            <button
              type="button"
              onClick={() => {
                setProfileLoadError(null);
                setProfileReady(false);
                setProfileLoadAttempt((attempt) => attempt + 1);
              }}
              className="mt-5 rounded-xl bg-[#7A1018] px-5 py-2.5 text-sm font-bold text-white transition hover:bg-[#5e0a11]"
            >
              Coba muat ulang profil
            </button>
          </div>
        </div>
      ) : null;
    }

    // 4. Waiting for profile lookup
    if (!profileReady) {
      return null;
    }

    // 5. New User Profile Setup (if account profile not yet selected)
    if (!accountProfile && !isAdminAccount) {
      return isSplashDone ? (
        <Suspense fallback={null}>
          <CoupleProfileSetup onComplete={(profile) => { void handleProfileSetupComplete(profile); }} />
        </Suspense>
      ) : null;
    }

    // 6. Main Application Tree (Only mounts heavy sections after PIN unlock)
    return (
      <div className="app-clay-theme relative flex min-h-screen flex-col overflow-x-hidden bg-[#fffaf0] font-sans-clean text-[#57202c] selection:bg-[#f4b6c2] selection:text-[#7a1018] transition-colors duration-300 dark:bg-[#21151a] dark:text-rose-50">
      <AnimatePresence>
        {themeNotice && (
          <motion.div
            key={themeNotice}
            role="status"
            aria-live="polite"
            initial={{ opacity: 0, y: -18, scale: 0.94 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: -10, scale: 0.97 }}
            transition={{ type: 'spring', stiffness: 420, damping: 28 }}
            className="theme-toast fixed left-1/2 top-[max(1rem,env(safe-area-inset-top))] z-[90] flex -translate-x-1/2 items-center gap-3 rounded-2xl px-4 py-3"
          >
            <span className="theme-toast-icon flex h-10 w-10 shrink-0 items-center justify-center rounded-xl" aria-hidden="true">
              {settings.darkMode ? <Moon className="h-5 w-5" /> : <Sun className="h-5 w-5" />}
            </span>
            <span className="min-w-[150px]">
              <span className="block text-[10px] font-bold uppercase tracking-[0.16em] text-[var(--theme-muted)]">Tema diperbarui</span>
              <span className="mt-0.5 block text-sm font-extrabold text-[var(--theme-ink)]">{themeNotice}</span>
            </span>
            <span className="theme-toast-swatch ml-1 h-8 w-8 rounded-full" aria-hidden="true" />
          </motion.div>
        )}
      </AnimatePresence>

      {/* PIN Security Modal if locked */}
      <AnimatePresence>
        {isLocked && (
          <Suspense fallback={null}>
            <PinModal
              correctPin={settings.pin}
              onSuccess={() => setIsLocked(false)}
              onEnterGuestMode={() => {
                handleUpdateSettings({ ...settings, isGuestMode: true });
                setIsLocked(false);
              }}
            />
          </Suspense>
        )}
      </AnimatePresence>

      {/* Realtime In-App Romantic Toasts */}
      <InAppToastContainer />

      {/* Protected Main App View (Only mounted when unlocked: 0 hidden animations/DOM/tiles while locked) */}
      {!isLocked && (
      <>
      {/* Floating Ethereal Particles & Petals */}
      <FloatingHearts />
      <ChibiPageDecorations />

      <div className="flex-1 flex flex-col">
        {/* Top Mobile App Bar (No Top Navigation Tabs) */}
        <Header
        settings={settings}
        activeProfile={activeProfile}
        onSelectProfile={handleSelectProfile}
        activeSection={activeSection}
        onToggleGuestMode={handleToggleGuestMode}
        onLockApp={() => setIsLocked(true)}
        onOpenSettings={() => {
          prefetchSectionChunk('settings');
          setIsSettingsOpen(true);
        }}
        onToggleDarkMode={handleToggleDarkMode}
        onGoHome={() => handleSelectSection('beranda')}
        onOpenBadges={() => handleSelectSection('piala')}
        onPrefetchSection={prefetchSectionChunk}
        onSignOut={handleSignOut}
        profileLocked={(Boolean(accountProfile) || isAdminAccount) && !adminMode}
      />

      {/* Page Content Viewport Container */}
      <main className="flex-1 pb-24 sm:pb-28">
          {/* PAGE 1: BERANDA (HOME) */}
          {activeSection === 'beranda' && (
            <motion.div
              key="page-beranda"
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.2, ease: [0.22, 1, 0.36, 1] }}
            >
              {/* Cinematic Marquee Ribbon */}
              <MarqueeTicker
                pins={marqueePins}
                onPinClick={handleMarqueePinClick}
              />

              {/* Hero Section with Error Boundary */}
              <ErrorBoundary>
                <HeroSection
                  settings={settings}
                  activeProfile={activeProfile}
                  coupleMoodLog={coupleMoodLog}
                  moodDiary={moodDiary}
                  dailyCheckins={dailyCheckins}
                  streakRestores={streakRestores}
                  meetingConfirmations={meetingConfirmations}
                  heartProgress={heartProgress}
                  dailyHeartProgress={dailyHeartProgress}
                  meetingFillProgress={meetingFillProgress}
                  dailyActionError={dailyActionError}
                  instantReplies={instantReplies}
                  onSendReply={handleSendInstantReply}
                  onDeleteReply={handleDeleteInstantReply}
                  onMoodChange={handleUpdateMood}
                  onSaveMoodDiary={handleSaveMoodDiary}
                  onSaveDailyCheckin={handleSaveDailyCheckin}
                  onRestoreStreak={handleRestoreStreak}
                  onConfirmMeeting={handleConfirmMeeting}
                  onCancelMeeting={handleCancelMeeting}
                  onHeartProgressChange={handleHeartProgressChangeCallback}
                  onMeetingFillProgressChange={handleMeetingFillProgressChangeCallback}
                  onExploreClick={handleExploreClick}
                  onAddMemoryClick={handleAddMemoryClick}
                />
              </ErrorBoundary>

              {/* Hasil Konfirmasi Movie Night di Beranda */}
              <MovieNightCard
                plan={movieNightPlan}
                onNavigateToCinema={() => handleSelectSection('film')}
                onCompletePlan={handleCompleteMovieNightPlan}
                onCancelPlan={() => handleSaveMovieNightPlan(null)}
              />

              {/* Intro Section: Savero & Soffie */}
              <IntroSection settings={settings} />

              {/* Peta Kenangan & Timeline Cinta — Dimuat secara deferred agar Beranda terbuka instan tanpa lag */}
              {isBelowFoldReady ? (
                <>
                  <Suspense fallback={<SectionLoadingFallback />}>
                    <MemoryMapSection
                      pins={pins}
                      syncError={memoryPinsError}
                      settings={settings}
                      activeProfile={activeProfile}
                      onAddPin={handleAddPin}
                      onUpdatePin={handleUpdatePin}
                      onDeletePin={handleDeletePin}
                      selectedPinId={selectedPinIdForMap}
                    />
                  </Suspense>

                  <Suspense fallback={null}>
                    <TimelineSection
                      pins={pins}
                      settings={settings}
                      onOpenPinInMap={(pin) => {
                        setSelectedPinIdForMap(pin.id);
                        scrollToElement('#peta-kenangan');
                      }}
                    />
                  </Suspense>
                </>
              ) : (
                <div ref={belowFoldSentinelRef} id="peta-kenangan" className="mx-auto my-10 max-w-5xl px-4 sm:px-6">
                  <div className="relative flex min-h-[360px] w-full flex-col items-center justify-center rounded-3xl border border-rose-200/50 bg-white/40 p-8 text-center backdrop-blur-sm dark:border-rose-900/30 dark:bg-rose-950/20">
                    <div className="relative mb-3 flex h-14 w-14 items-center justify-center rounded-2xl bg-rose-100/70 text-rose-500 shadow-sm dark:bg-rose-900/40 dark:text-rose-300">
                      <MapPin className="h-7 w-7 animate-pulse" />
                    </div>
                    <p className="font-sans-clean text-sm font-bold text-rose-700 dark:text-rose-200">
                      Menyiapkan Peta Kenangan Kita...
                    </p>
                    <p className="mt-1 text-xs text-rose-500/80 dark:text-rose-400/70">
                      Menghubungkan jejak momen indah Savero &amp; Soffie
                    </p>
                  </div>
                </div>
              )}

            </motion.div>
          )}

          {/* PAGE 4: SIKLUS & INTIM (FLO & MEDICAL LOGS) */}
          {activeSection === 'siklus' && !settings.isGuestMode && (
            <motion.div
              key="page-siklus"
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.2, ease: [0.22, 1, 0.36, 1] }}
            >
              <Suspense fallback={<SectionLoadingFallback />}>
                <FloCycleSection
                cycles={cycles}
                intimateLogs={intimateLogs}
                pins={pins}
                settings={settings}
                canEdit={activeProfile === 'Soffie'}
                onAddCycle={handleAddCycle}
                onUpdateCycle={handleUpdateCycle}
                onAddIntimateLog={handleAddIntimateLog}
                onDeleteIntimateLog={handleDeleteIntimateLog}
                onOpenSettings={() => setIsSettingsOpen(true)}
                onWipeData={handleWipeCycleData}
                />
              </Suspense>
            </motion.div>
          )}

          {/* PAGE 5: FILM & AKTOR (MOVIES) */}
          {activeSection === 'film' && (
            <motion.div
              key="page-film"
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.2, ease: [0.22, 1, 0.36, 1] }}
            >
              <Suspense fallback={<SectionLoadingFallback />}>
                <MoviesSection
                movies={movies}
                tvSeries={tvSeries}
                actors={actors}
                catalogSyncError={mediaCatalogError}
                collections={collections}
                pins={pins}
                settings={settings}
                activeProfile={activeProfile}
                movieNightPlan={movieNightPlan}
                onSaveMovieNightPlan={handleSaveMovieNightPlan}
                onNavigateToHome={() => handleSelectSection('beranda')}
                onAddMovie={(movie) => handleAddMovie({ ...movie, addedBy: activeProfile })}
                onUpdateMovie={handleUpdateMovie}
                onRemoveMovie={handleRemoveMovie}
                onAddTvSeries={handleAddTvSeries}
                onUpdateTvSeries={handleUpdateTvSeries}
                onRemoveTvSeries={handleRemoveTvSeries}
                onUpdateActor={handleUpdateActor}
                onAddActor={handleAddActor}
                onRemoveActor={handleRemoveActor}
                onToggleActorLike={handleToggleActorLike}
                onUpdateCollections={handleUpdateCollections}
                />
              </Suspense>
            </motion.div>
          )}

          {/* PAGE 6: WISHLIST TEMPAT & MINUMAN */}
          {activeSection === 'wishlist' && (
            <motion.div
              key="page-wishlist"
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.2, ease: [0.22, 1, 0.36, 1] }}
            >
              <Suspense fallback={<SectionLoadingFallback />}>
                <WishlistSection
                places={wishlistPlaces}
                drinks={wishlistDrinks}
                pins={pins}
                settings={settings}
                activeProfile={activeProfile}
                onAddPlace={handleAddWishlistPlace}
                onUpdatePlace={handleUpdateWishlistPlace}
                onDeletePlace={handleDeleteWishlistPlace}
                onMarkPlaceVisited={handleMarkPlaceVisited}
                onAddDrink={handleAddWishlistDrink}
                onUpdateDrink={handleUpdateWishlistDrink}
                />
              </Suspense>
            </motion.div>
          )}

          {/* PAGE 7: LEMARI PIALA & MEDALI 3D */}
          {activeSection === 'piala' && (
            <motion.div
              key="page-piala"
              initial={{ opacity: 0, scale: 0.98 }}
              animate={{ opacity: 1, scale: 1 }}
              transition={{ duration: 0.2, ease: [0.22, 1, 0.36, 1] }}
            >
              <Suspense fallback={<SectionLoadingFallback />}>
                <TrophyCabinetSection
                badges={badges}
                settings={settings}
                />
              </Suspense>
            </motion.div>
          )}

          {/* PAGE 8: SURAT TERKUNCI & LOVE WRAPPED */}
          {activeSection === 'romantis' && (
            <motion.div
              key="page-romantis"
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.2, ease: [0.22, 1, 0.36, 1] }}
            >
              <Suspense fallback={<SectionLoadingFallback />}>
                <RomanticExtrasSection
                letters={letters}
                songs={songs}
                favoriteSingers={favoriteSingers}
                favoriteSingersError={favoriteSingersError}
                favoriteSingersCanEdit={Boolean(supabase) && (Boolean(accountProfile) || adminMode)}
                activeProfile={accountProfile ?? activeProfile}
                pins={pins}
                movies={movies}
                settings={settings}
                onAddLetter={handleAddLetter}
                onUpdateLetter={handleUpdateLetter}
                onDeleteLetter={handleDeleteLetter}
                onAddSong={handleAddSong}
                onUpdateSong={handleUpdateSong}
                onDeleteSong={handleDeleteSong}
                onSaveFavoriteSinger={handleSaveFavoriteSinger}
                onDeleteFavoriteSinger={handleDeleteFavoriteSinger}
                onOpenLetter={handleOpenLetter}
                />
              </Suspense>
            </motion.div>
          )}
      </main>

      {/* Persistent Mobile Bottom Navigation Bar (With Icons) */}
      <BottomNav
        activeSection={activeSection}
        onSelectSection={handleSelectSection}
        onPrefetchSection={prefetchSectionChunk}
        settings={settings}
      />

      {/* Settings Modal */}
      <AnimatePresence>
        {isSettingsOpen && (
          <Suspense fallback={null}>
            <SettingsModal
              settings={settings}
              isAdminAccount={isAdminAccount}
              adminMode={adminMode}
              onSaveSettings={handleUpdateSettings}
              onToggleAdminMode={handleToggleAdminMode}
              onClose={() => setIsSettingsOpen(false)}
              onWipeCycleData={handleWipeCycleData}
            />
          </Suspense>
        )}
      </AnimatePresence>

      {/* Footer Note */}
      <footer className="site-footer relative z-10 mb-16 px-5 py-8 text-center sm:mb-20 sm:py-10">
        <div className="mx-auto max-w-xl">
          <Heart className="mx-auto mb-2 h-5 w-5 fill-current text-[var(--theme-brand)]" aria-hidden="true" />
          <div className="font-sans-clean text-sm font-extrabold tracking-[0.16em] text-[var(--theme-ink)] sm:text-base">
            SAVERO & SOFFIE
          </div>
          <p className="mx-auto mt-3 max-w-lg font-sans-clean text-xs leading-relaxed text-[var(--theme-muted)] sm:text-sm">
            “Keadilan hukum di meja hijau, ketulusan stetoskop di ruang rawat, dan satu cinta abadi di sudut Semarang.”
          </p>
          <div className="site-footer-meta mt-5 border-t pt-3 font-sans-clean text-[10px] font-bold tracking-[0.12em] text-[var(--theme-muted)] sm:text-[11px]">
            Dibuat secara privat <span aria-hidden="true">•</span> Semarang, Jawa Tengah <span aria-hidden="true">•</span> EST. 2026
          </div>
        </div>
      </footer>
      </div>
      </>
      )}
    </div>
    );
  };

  return (
    <SmoothScrollProvider isLocked={isLocked}>
      <AnimatePresence>
        {!isSplashDone && (
          <AppSplashScreen
            authReady={authReady}
            authenticated={authenticated}
            profileReady={profileReady}
            profileError={profileLoadError}
            onFinish={handleSplashFinish}
          />
        )}
      </AnimatePresence>
      {renderAppContent()}
    </SmoothScrollProvider>
  );
}
