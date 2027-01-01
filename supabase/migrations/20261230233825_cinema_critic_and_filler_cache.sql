-- 20261230233825_cinema_critic_and_filler_cache.sql
-- Savero & Soffie Shared Couple Caches for Fase 3:
--   1. public.cinema_critic_cache       (Wikidata CC0 RT/Metacritic + Wikipedia Reception + TMDB Reviews)
--   2. public.cinema_anime_filler_cache (ARM Multi-MAL + Jikan v4 + AnimeFillerList per-episode flags)
--
-- 100% idempotent, strict couple-only RLS using (SELECT public.is_couple_member()),
-- zero anon access, excluded from supabase_realtime.

-- ============================================================================
-- 1. public.cinema_critic_cache
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.cinema_critic_cache (
  media_type TEXT NOT NULL CHECK (media_type IN ('movie', 'tv', 'anime')),
  tmdb_id BIGINT NOT NULL CHECK (tmdb_id > 0),
  imdb_id TEXT,
  rotten_tomatoes_pct SMALLINT
    CHECK (rotten_tomatoes_pct IS NULL OR (rotten_tomatoes_pct >= 0 AND rotten_tomatoes_pct <= 100)),
  rotten_tomatoes_audience_pct SMALLINT
    CHECK (rotten_tomatoes_audience_pct IS NULL OR (rotten_tomatoes_audience_pct >= 0 AND rotten_tomatoes_audience_pct <= 100)),
  metacritic_score SMALLINT
    CHECK (metacritic_score IS NULL OR (metacritic_score >= 0 AND metacritic_score <= 100)),
  imdb_rating DOUBLE PRECISION
    CHECK (imdb_rating IS NULL OR (imdb_rating >= 0.0 AND imdb_rating <= 10.0)),
  wikipedia_url TEXT,
  wikipedia_summary TEXT,
  tmdb_reviews JSONB NOT NULL DEFAULT '[]'::jsonb,
  fetched_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (media_type, tmdb_id)
);

CREATE INDEX IF NOT EXISTS idx_cinema_critic_cache_fetched
  ON public.cinema_critic_cache (fetched_at DESC);

ALTER TABLE public.cinema_critic_cache ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_critic_cache FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.cinema_critic_cache TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema critic cache" ON public.cinema_critic_cache;
CREATE POLICY "Couple members read cinema critic cache"
  ON public.cinema_critic_cache
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert cinema critic cache" ON public.cinema_critic_cache;
CREATE POLICY "Couple members insert cinema critic cache"
  ON public.cinema_critic_cache
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members update cinema critic cache" ON public.cinema_critic_cache;
CREATE POLICY "Couple members update cinema critic cache"
  ON public.cinema_critic_cache
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members delete cinema critic cache" ON public.cinema_critic_cache;
CREATE POLICY "Couple members delete cinema critic cache"
  ON public.cinema_critic_cache
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((SELECT public.is_couple_member()));

-- ============================================================================
-- 2. public.cinema_anime_filler_cache
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.cinema_anime_filler_cache (
  tmdb_id BIGINT PRIMARY KEY CHECK (tmdb_id > 0),
  mal_ids JSONB NOT NULL DEFAULT '[]'::jsonb,
  source TEXT NOT NULL DEFAULT 'jikan',
  episodes JSONB NOT NULL DEFAULT '[]'::jsonb,
  canon_count INT NOT NULL DEFAULT 0 CHECK (canon_count >= 0),
  filler_count INT NOT NULL DEFAULT 0 CHECK (filler_count >= 0),
  mixed_count INT NOT NULL DEFAULT 0 CHECK (mixed_count >= 0),
  recap_count INT NOT NULL DEFAULT 0 CHECK (recap_count >= 0),
  fetched_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cinema_anime_filler_cache_fetched
  ON public.cinema_anime_filler_cache (fetched_at DESC);

ALTER TABLE public.cinema_anime_filler_cache ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_anime_filler_cache FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.cinema_anime_filler_cache TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema anime filler cache" ON public.cinema_anime_filler_cache;
CREATE POLICY "Couple members read cinema anime filler cache"
  ON public.cinema_anime_filler_cache
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert cinema anime filler cache" ON public.cinema_anime_filler_cache;
CREATE POLICY "Couple members insert cinema anime filler cache"
  ON public.cinema_anime_filler_cache
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members update cinema anime filler cache" ON public.cinema_anime_filler_cache;
CREATE POLICY "Couple members update cinema anime filler cache"
  ON public.cinema_anime_filler_cache
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members delete cinema anime filler cache" ON public.cinema_anime_filler_cache;
CREATE POLICY "Couple members delete cinema anime filler cache"
  ON public.cinema_anime_filler_cache
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((SELECT public.is_couple_member()));
