-- 202612300001_cinema_catalog_theatrical_and_sub_sync.sql
-- Savero & Soffie Cinema V10 Backend Foundation:
-- 1. public.cinema_recently_added (server-synced modern >=2024 ring-buffer: max 24 movies + 24 series)
-- 2. public.cinema_theatrical_id (live Indonesia theatrical catalog + TIX ID deep links + CAM intelligence)
-- 3. public.cinema_subtitle_sync (shared 1-row Last-Write-Wins subtitle offset/track record per episode & provider)
-- 4. pg_cron schedule: cinema-catalog-sync-3x-daily (06:00, 14:00, 21:00 WIB)
--
-- 100% idempotent. Strict couple RLS using (SELECT public.is_couple_member()), zero anon/public access.
-- Intentionally NOT added to supabase_realtime publication to conserve WebSocket quota.

-- ============================================================================
-- 1. public.cinema_recently_added
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.cinema_recently_added (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  media_type TEXT NOT NULL CHECK (media_type IN ('movie', 'tv')),
  tmdb_id INT NOT NULL CHECK (tmdb_id > 0),
  imdb_id TEXT,
  title TEXT NOT NULL,
  original_title TEXT,
  overview TEXT NOT NULL DEFAULT '',
  poster_path TEXT,
  backdrop_path TEXT,
  titled_backdrop_url TEXT,
  logo_url TEXT,
  release_date TEXT,
  release_year INT NOT NULL CHECK (release_year >= 2024),
  vote_average DOUBLE PRECISION NOT NULL DEFAULT 0,
  genre_ids INT[] NOT NULL DEFAULT '{}',
  quality_label TEXT,
  latest_season INT CHECK (latest_season IS NULL OR latest_season >= 1),
  latest_episode INT CHECK (latest_episode IS NULL OR latest_episode >= 1),
  source_provider TEXT NOT NULL DEFAULT 'vidsrc.sh',
  time_added TIMESTAMPTZ NOT NULL DEFAULT now(),
  synced_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (media_type, tmdb_id)
);

CREATE INDEX IF NOT EXISTS idx_cinema_recently_added_type_time
  ON public.cinema_recently_added (media_type, time_added DESC, synced_at DESC);

ALTER TABLE public.cinema_recently_added ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_recently_added FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.cinema_recently_added FROM authenticated;
GRANT SELECT ON public.cinema_recently_added TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema recently added" ON public.cinema_recently_added;
CREATE POLICY "Couple members read cinema recently added"
  ON public.cinema_recently_added
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((SELECT public.is_couple_member()));

-- ============================================================================
-- 2. public.cinema_theatrical_id
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.cinema_theatrical_id (
  tmdb_id INT PRIMARY KEY CHECK (tmdb_id > 0),
  title TEXT NOT NULL,
  original_title TEXT,
  poster_path TEXT,
  backdrop_path TEXT,
  release_date_id TEXT,
  earliest_digital_date TEXT,
  has_digital_provider BOOLEAN NOT NULL DEFAULT FALSE,
  likely_cam BOOLEAN NOT NULL DEFAULT TRUE,
  quality_label TEXT NOT NULL DEFAULT 'Kemungkinan CAM',
  tix_url TEXT,
  tix_title TEXT,
  synced_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cinema_theatrical_id_synced
  ON public.cinema_theatrical_id (synced_at DESC);

ALTER TABLE public.cinema_theatrical_id ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_theatrical_id FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.cinema_theatrical_id FROM authenticated;
GRANT SELECT ON public.cinema_theatrical_id TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema theatrical id" ON public.cinema_theatrical_id;
CREATE POLICY "Couple members read cinema theatrical id"
  ON public.cinema_theatrical_id
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((SELECT public.is_couple_member()));

-- ============================================================================
-- 3. public.cinema_subtitle_sync (Shared 1-row Last-Write-Wins across Savero & Soffie)
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.cinema_subtitle_sync (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  media_type TEXT NOT NULL CHECK (media_type IN ('movie', 'tv', 'anime')),
  external_id TEXT NOT NULL,
  season INT NOT NULL DEFAULT 1 CHECK (season >= 0),
  episode INT NOT NULL DEFAULT 1 CHECK (episode >= 0),
  provider_id TEXT NOT NULL,
  subtitle_mode TEXT NOT NULL DEFAULT 'external'
    CHECK (subtitle_mode IN ('native', 'synced_native', 'external')),
  subtitle_source TEXT NOT NULL DEFAULT 'opensubtitles'
    CHECK (subtitle_source IN ('provider', 'opensubtitles', 'vidfast', 'subsense', 'paired')),
  subtitle_track_id TEXT,
  subtitle_url TEXT,
  subtitle_label TEXT,
  subtitle_lang TEXT NOT NULL DEFAULT 'id',
  subtitle_fingerprint TEXT NOT NULL DEFAULT '',
  offset_sec DOUBLE PRECISION NOT NULL DEFAULT 0
    CHECK (offset_sec >= -60.0 AND offset_sec <= 60.0),
  scale DOUBLE PRECISION NOT NULL DEFAULT 1.0
    CHECK (scale >= 0.85 AND scale <= 1.15),
  sync_origin TEXT NOT NULL DEFAULT 'manual'
    CHECK (sync_origin IN ('ai', 'manual', 'alass')),
  updated_by TEXT NOT NULL CHECK (updated_by IN ('Savero', 'Soffie')),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (media_type, external_id, season, episode, provider_id)
);

CREATE INDEX IF NOT EXISTS idx_cinema_subtitle_sync_lookup
  ON public.cinema_subtitle_sync (media_type, external_id, season, episode, provider_id);

CREATE INDEX IF NOT EXISTS idx_cinema_subtitle_sync_updated
  ON public.cinema_subtitle_sync (updated_at DESC);

ALTER TABLE public.cinema_subtitle_sync ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_subtitle_sync FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.cinema_subtitle_sync TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema subtitle sync" ON public.cinema_subtitle_sync;
CREATE POLICY "Couple members read cinema subtitle sync"
  ON public.cinema_subtitle_sync
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert cinema subtitle sync" ON public.cinema_subtitle_sync;
CREATE POLICY "Couple members insert cinema subtitle sync"
  ON public.cinema_subtitle_sync
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members update cinema subtitle sync" ON public.cinema_subtitle_sync;
CREATE POLICY "Couple members update cinema subtitle sync"
  ON public.cinema_subtitle_sync
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members delete cinema subtitle sync" ON public.cinema_subtitle_sync;
CREATE POLICY "Couple members delete cinema subtitle sync"
  ON public.cinema_subtitle_sync
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((SELECT public.is_couple_member()));

-- ============================================================================
-- 4. pg_cron schedule: 3x daily (06:00, 14:00, 21:00 WIB = 23:00, 07:00, 14:00 UTC)
-- ============================================================================
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id FROM cron.job WHERE jobname = 'cinema-catalog-sync-3x-daily' LIMIT 1;
  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;
  PERFORM cron.schedule(
    'cinema-catalog-sync-3x-daily',
    '0 23,7,14 * * *',
    $cmd$SELECT private.invoke_edge_cron('cinema-catalog-sync', '{}'::jsonb);$cmd$
  );
END $$;
