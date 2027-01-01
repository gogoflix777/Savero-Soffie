-- 20261230194128_cinema_home_shelves_daily.sql
-- Savero & Soffie Daily Server-Cached Cinema Home Shelves:
-- Stores 1x-per-day pre-enriched JSONB snapshots (with titled backdrops, logos, trailer keys,
-- certifications, runtimes & genres) for:
--   - trending_movies, trending_tv, popular_anime
--   - seasonal:<active_season> (e.g. seasonal:christmas)
--   - platform:netflix, platform:prime, platform:disney, platform:appletv,
--     platform:max, platform:crunchyroll, platform:viu
--
-- Eliminates ~90-140 client TMDB API calls on every app launch while keeping DB footprint
-- strictly bounded (~11 rows, overwritten in-place daily, ~150 KB total).
-- 100% idempotent. Strict couple RLS using (SELECT public.is_couple_member()), zero anon access.

CREATE TABLE IF NOT EXISTS public.cinema_home_shelves (
  shelf_key TEXT PRIMARY KEY,
  season_id TEXT,
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  synced_day TEXT NOT NULL,
  synced_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cinema_home_shelves_synced
  ON public.cinema_home_shelves (synced_day DESC, synced_at DESC);

ALTER TABLE public.cinema_home_shelves ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_home_shelves FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON public.cinema_home_shelves FROM authenticated;
GRANT SELECT ON public.cinema_home_shelves TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema home shelves" ON public.cinema_home_shelves;
CREATE POLICY "Couple members read cinema home shelves"
  ON public.cinema_home_shelves
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((SELECT public.is_couple_member()));

-- Dedicated 1x/day pg_cron schedule at 05:30 WIB (22:30 UTC) for Home Shelves
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id FROM cron.job WHERE jobname = 'cinema-home-shelves-daily' LIMIT 1;
  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;
  PERFORM cron.schedule(
    'cinema-home-shelves-daily',
    '30 22 * * *',
    $cmd$SELECT private.invoke_edge_cron('cinema-catalog-sync', '{"mode":"shelves"}'::jsonb);$cmd$
  );
END $$;
