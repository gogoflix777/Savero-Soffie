import { createClient } from '@supabase/supabase-js';

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL?.trim();
export const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY?.trim();

// Migrasikan sesi yang sebelumnya tersimpan di sessionStorage ke localStorage agar pengguna tidak logout otomatis saat tab/browser ditutup
if (typeof window !== 'undefined') {
  try {
    for (let i = 0; i < window.sessionStorage.length; i++) {
      const key = window.sessionStorage.key(i);
      if (key && (key.startsWith('sb-') || key.includes('-auth-token'))) {
        const val = window.sessionStorage.getItem(key);
        if (val && !window.localStorage.getItem(key)) {
          window.localStorage.setItem(key, val);
        }
      }
    }
  } catch {
    // Ignore storage access errors (private mode / cookies blocked)
  }
}

export const isSupabaseConfigured = Boolean(supabaseUrl && supabaseAnonKey);
export const supabase = isSupabaseConfigured
  ? createClient(supabaseUrl!, supabaseAnonKey!, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true,
        storage: typeof window !== 'undefined' ? window.localStorage : undefined
      }
    })
  : null;

export const PHOTO_BUCKET = 'app-photos';

export interface ManagedPhoto {
  id: string;
  title: string;
  category: string;
  photo_key: string;
  storage_path: string;
  public_url: string;
  created_at: string;
}

const PHOTO_INDEX_TTL_MS = 5 * 60_000;
const SIGNED_URL_TTL_MS = 55 * 60_000;

const photoUrlCache = new Map<string, { url: string; expiresAt: number }>();
const pendingSignedUrlPromises = new Map<string, Promise<string>>();
let photoIndexMap: Map<string, string> | null = null;
let photoIndexLoadedAt = 0;
let photoIndexPromise: Promise<Map<string, string>> | null = null;

async function loadManagedPhotoIndex(): Promise<Map<string, string>> {
  if (!supabase) return new Map();
  const now = Date.now();
  if (photoIndexMap && now - photoIndexLoadedAt < PHOTO_INDEX_TTL_MS) {
    return photoIndexMap;
  }
  if (photoIndexPromise) {
    return photoIndexPromise;
  }
  photoIndexPromise = (async () => {
    try {
      const { data, error } = await supabase
        .from('app_photos')
        .select('photo_key, storage_path');
      if (error) {
        return photoIndexMap ?? new Map<string, string>();
      }
      const next = new Map<string, string>();
      for (const row of data ?? []) {
        if (row.photo_key && row.storage_path) {
          next.set(row.photo_key, row.storage_path);
        }
      }
      photoIndexMap = next;
      photoIndexLoadedAt = Date.now();
      return next;
    } finally {
      photoIndexPromise = null;
    }
  })();
  return photoIndexPromise;
}

export function getCachedManagedPhotoUrl(photoKey: string, fallback: string): string | null {
  if (!supabase || !photoKey) return fallback;
  const now = Date.now();
  const cached = photoUrlCache.get(photoKey);
  if (cached && cached.expiresAt > now) return cached.url;
  if (photoIndexMap && now - photoIndexLoadedAt < PHOTO_INDEX_TTL_MS && !photoIndexMap.has(photoKey)) {
    return fallback;
  }
  return null;
}

export function invalidateManagedPhoto(photoKey?: string): void {
  if (photoKey) {
    photoUrlCache.delete(photoKey);
    pendingSignedUrlPromises.delete(photoKey);
  } else {
    photoUrlCache.clear();
  }
  photoIndexLoadedAt = 0;
  if (photoKey && typeof window !== 'undefined') {
    window.dispatchEvent(new CustomEvent('managed-photo-updated', { detail: { photoKey } }));
  }
}

export async function getManagedPhotoUrl(photoKey: string, fallback: string): Promise<string> {
  if (!supabase || !photoKey) return fallback;
  const now = Date.now();
  const cached = photoUrlCache.get(photoKey);
  if (cached && cached.expiresAt > now) return cached.url;

  const index = await loadManagedPhotoIndex();
  const storagePath = index.get(photoKey);
  if (!storagePath) {
    return fallback;
  }

  const inflight = pendingSignedUrlPromises.get(photoKey);
  if (inflight) return inflight;

  const signPromise = (async () => {
    try {
      const { data: signed } = await supabase.storage.from(PHOTO_BUCKET).createSignedUrl(storagePath, 3600);
      const url = signed?.signedUrl || fallback;
      photoUrlCache.set(photoKey, { url, expiresAt: Date.now() + (signed ? SIGNED_URL_TTL_MS : 60_000) });
      return url;
    } finally {
      pendingSignedUrlPromises.delete(photoKey);
    }
  })();
  pendingSignedUrlPromises.set(photoKey, signPromise);
  return signPromise;
}
