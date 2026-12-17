// Google Places API (New) Service for Semarang Cafe Recommendations

import { getGoogleMapsApiKey } from '../config/env';
import { supabase } from '../lib/supabase';

export interface GooglePlaceCafe {
  id: string;
  name: string;
  formattedAddress: string;
  area: string;
  lat: number;
  lng: number;
  rating?: number;
  userRatingCount?: number;
  photos: string[];
  primaryType?: string;
  isOpenNow?: boolean;
  weekdayDescriptions?: string[];
  nextOpenTime?: string;
  googleMapsUri?: string;
  priceLevel?: string;
  editorialSummary?: string;
  tag: 'terdekat' | 'sedang_tren' | 'baru_buka' | 'spesial_matcha' | 'spesial_kopi';
  tagLabel: string;
  isFromGoogleApi: boolean;
}

export interface GooglePlacesApiPlace {
  id?: string;
  displayName?: { text?: string } | string;
  formattedAddress?: string;
  location?: { latitude?: number; longitude?: number };
  rating?: number;
  userRatingCount?: number;
  photos?: Array<{ name?: string }>;
  regularOpeningHours?: {
    openNow?: boolean;
    weekdayDescriptions?: string[];
    nextOpenTime?: string;
  };
  googleMapsUri?: string;
  priceLevel?: string;
  primaryType?: string;
  editorialSummary?: { text?: string };
}

const GOOGLE_MAPS_API_KEY = getGoogleMapsApiKey();
const PLACES_CACHE_PREFIX = 'ss_places_cache_v1_';
const PLACES_CACHE_TTL_MS = 30 * 60_000;
const placesMemoryCache = new Map<string, { data: GooglePlacesApiPlace[]; expiresAt: number }>();

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function buildPlacesCacheKey(requestBody: {
  textQuery: string;
  maxResultCount: number;
  locationBias?: unknown;
}): string {
  let biasKey = 'default';
  if (isRecord(requestBody.locationBias) && isRecord(requestBody.locationBias.circle)) {
    const center = requestBody.locationBias.circle.center;
    if (isRecord(center) && typeof center.latitude === 'number' && typeof center.longitude === 'number') {
      biasKey = `${center.latitude.toFixed(2)},${center.longitude.toFixed(2)}`;
    }
  }
  return `${requestBody.textQuery.trim().toLowerCase()}|${requestBody.maxResultCount}|${biasKey}`;
}

export async function searchGooglePlaces(
  requestBody: {
    textQuery: string;
    maxResultCount: number;
    locationBias?: unknown;
  },
  options?: { forceRefresh?: boolean }
): Promise<GooglePlacesApiPlace[]> {
  const cacheKey = buildPlacesCacheKey(requestBody);
  const now = Date.now();

  if (!options?.forceRefresh) {
    const mem = placesMemoryCache.get(cacheKey);
    if (mem && mem.expiresAt > now) {
      return mem.data;
    }
    if (typeof window !== 'undefined') {
      try {
        const raw = localStorage.getItem(PLACES_CACHE_PREFIX + cacheKey);
        if (raw) {
          const parsed = JSON.parse(raw) as { data: GooglePlacesApiPlace[]; expiresAt: number };
          if (parsed.expiresAt > now && Array.isArray(parsed.data)) {
            placesMemoryCache.set(cacheKey, parsed);
            return parsed.data;
          }
          localStorage.removeItem(PLACES_CACHE_PREFIX + cacheKey);
        }
      } catch {
        // Ignore cache read error
      }
    }
  }

  let result: unknown;
  if (import.meta.env.DEV) {
    const response = await fetch('/api/places/search', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(requestBody)
    });
    if (!response.ok) throw new Error(`Google Places proxy merespons ${response.status}.`);
    result = await response.json();
  } else {
    if (!supabase) throw new Error('Supabase belum dikonfigurasi untuk pencarian Google Places.');
    const { data, error } = await supabase.functions.invoke('google-places', { body: requestBody });
    if (error) throw error;
    result = data;
  }

  if (!isRecord(result) || !Array.isArray(result.places)) {
    throw new Error('Respons Google Places tidak valid.');
  }
  const places = result.places.filter(isRecord) as GooglePlacesApiPlace[];
  const entry = { data: places, expiresAt: Date.now() + PLACES_CACHE_TTL_MS };
  placesMemoryCache.set(cacheKey, entry);
  if (typeof window !== 'undefined') {
    try {
      localStorage.setItem(PLACES_CACHE_PREFIX + cacheKey, JSON.stringify(entry));
    } catch {
      // Ignore storage quota errors
    }
  }
  return places;
}

export function googlePlacePhotoUrl(
  photoName: string,
  size: { maxWidthPx?: number; maxHeightPx?: number } = {}
): string {
  const maxWidthPx = String(size.maxWidthPx ?? 640);
  const maxHeightPx = String(size.maxHeightPx ?? 420);
  if (import.meta.env.DEV) return `/api/places/photo?name=${encodeURIComponent(photoName)}`;
  const params = new URLSearchParams({
    maxHeightPx,
    maxWidthPx,
    key: GOOGLE_MAPS_API_KEY
  });
  return `https://places.googleapis.com/v1/${photoName}/media?${params.toString()}`;
}

// Authentic high-quality fallback photo gallery for Semarang cafes
const SEMARANG_CAFE_STOCK_PHOTOS: Record<string, string[]> = {
  matcha: [
    'https://images.unsplash.com/photo-1536256263959-770b48d82b0a?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1576092768241-dec231879fc3?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1515823662972-da6a2e4d3002?w=1000&auto=format&fit=crop&q=85'
  ],
  coffee: [
    'https://images.unsplash.com/photo-1501339847302-ac426a4a7cbb?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1495474472287-4d71bcdd2085?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1442512595331-e89e73853f31?w=1000&auto=format&fit=crop&q=85'
  ],
  botanical: [
    'https://images.unsplash.com/photo-1554118811-1e0d58224f24?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1517248135467-4c7edcad34c4?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1525610553991-2bede1a236e2?w=1000&auto=format&fit=crop&q=85'
  ],
  aesthetic: [
    'https://images.unsplash.com/photo-1559925393-8be0ec4767c8?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1600093463592-8e36ae95ef56?w=1000&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1521017432531-fbd92d768814?w=1000&auto=format&fit=crop&q=85'
  ]
};

function getFallbackPhoto(name: string, types?: string): string[] {
  const lower = (name + ' ' + (types || '')).toLowerCase();
  if (lower.includes('matcha') || lower.includes('tea')) {
    return SEMARANG_CAFE_STOCK_PHOTOS.matcha;
  }
  if (lower.includes('glass') || lower.includes('garden') || lower.includes('green') || lower.includes('bistro')) {
    return SEMARANG_CAFE_STOCK_PHOTOS.botanical;
  }
  if (lower.includes('roast') || lower.includes('espresso') || lower.includes('coffee') || lower.includes('kopi')) {
    return SEMARANG_CAFE_STOCK_PHOTOS.coffee;
  }
  return SEMARANG_CAFE_STOCK_PHOTOS.aesthetic;
}

export async function fetchGooglePlacesCafes(params: {
  category: 'terdekat' | 'sedang_tren' | 'baru_buka' | 'spesial_matcha' | 'spesial_kopi' | 'semua';
  query?: string;
  userLat?: number;
  userLng?: number;
}): Promise<GooglePlaceCafe[]> {
  const { category, query, userLat = -6.9932, userLng = 110.4203 } = params;

  let textQuery = 'cafe Semarang';
  let tag: GooglePlaceCafe['tag'] = 'sedang_tren';
  let tagLabel = '🔥 Populer di Google Maps';

  if (query && query.trim()) {
    textQuery = `${query.trim()} Semarang`;
    tag = 'sedang_tren';
    tagLabel = `🔍 Hasil Google Places: "${query}"`;
  } else {
    switch (category) {
      case 'baru_buka':
        textQuery = 'cafe baru buka hits aesthetic Semarang';
        tag = 'baru_buka';
        tagLabel = '✨ Kafe Baru di Semarang';
        break;
      case 'terdekat':
        textQuery = 'cafe coffee shop enak terdekat Semarang';
        tag = 'terdekat';
        tagLabel = '📍 Kafe Terdekat Anda';
        break;
      case 'spesial_matcha':
        textQuery = 'matcha artisan tea cafe dessert Semarang';
        tag = 'spesial_matcha';
        tagLabel = '🍵 Rekomendasi Matcha Soffie';
        break;
      case 'spesial_kopi':
        textQuery = 'specialty coffee roastery manual brew cafe Semarang';
        tag = 'spesial_kopi';
        tagLabel = '☕ Rekomendasi Kopi Savero';
        break;
      case 'sedang_tren':
      case 'semua':
      default:
        textQuery = 'cafe hits viral populer terbaik Semarang';
        tag = 'sedang_tren';
        tagLabel = '🔥 Trending di Google Places';
        break;
    }
  }

  try {
    const places = await searchGooglePlaces({
      textQuery,
      maxResultCount: 16,
      locationBias: {
        circle: {
          center: { latitude: userLat, longitude: userLng },
          radius: 8000.0
        }
      }
    });

    return places.map((p, idx) => {
      const placeId = p.id || `gplace-${idx}-${Date.now()}`;
      const name = typeof p.displayName === 'string' ? p.displayName : p.displayName?.text || 'Kafe Semarang';
      const address = p.formattedAddress || 'Semarang, Jawa Tengah';
      
      // Extract district/area
      let area = 'Semarang';
      const parts = address.split(',');
      if (parts.length > 2) {
        area = parts[parts.length - 4]?.trim() || parts[1]?.trim() || 'Semarang';
      }

      const lat = p.location?.latitude ?? userLat;
      const lng = p.location?.longitude ?? userLng;

      // Extract real photos
      const photoUrls: string[] = [];
      if (p.photos && Array.isArray(p.photos) && p.photos.length > 0) {
        p.photos.slice(0, 4).forEach((ph: any) => {
          if (ph.name) {
            photoUrls.push(googlePlacePhotoUrl(ph.name));
          }
        });
      }

      const weekdayDescriptions = p.regularOpeningHours?.weekdayDescriptions || [];
      const isOpenNow = p.regularOpeningHours?.openNow;
      const nextOpenTime = p.regularOpeningHours?.nextOpenTime;

      return {
        id: placeId,
        name,
        formattedAddress: address,
        area,
        lat,
        lng,
        rating: p.rating || 4.7,
        userRatingCount: p.userRatingCount || 100,
        photos: photoUrls,
        primaryType: p.primaryType || 'cafe',
        isOpenNow,
        weekdayDescriptions,
        nextOpenTime,
        googleMapsUri:
          p.googleMapsUri ||
          `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(name + ' Semarang')}`,
        priceLevel: p.priceLevel || 'PRICE_LEVEL_MODERATE',
        editorialSummary: p.editorialSummary?.text,
        tag,
        tagLabel,
        isFromGoogleApi: true
      };
    });
  } catch (err) {
    console.warn('Google Places API proxy error, falling back:', err);
    return [];
  }
}
