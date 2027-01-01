-- 202612230001_cinema_watch_progress_and_sessions.sql
-- Cinema Streaming Core (Siklus 3B): per-user Continue Watching progress + shared Watch Together sessions
-- 100% idempotent, strict couple RLS via (SELECT public.is_couple_member()), Realtime-enabled.

-- 1. public.cinema_watch_progress
CREATE TABLE IF NOT EXISTS public.cinema_watch_progress (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  profile TEXT NOT NULL CHECK (profile IN ('Savero', 'Soffie')),
  media_type TEXT NOT NULL CHECK (media_type IN ('movie', 'tv', 'anime')),
  external_id TEXT NOT NULL,
  tmdb_id INT,
  imdb_id TEXT,
  mal_id INT,
  title TEXT NOT NULL,
  poster_path TEXT,
  season INT NOT NULL DEFAULT 1,
  episode INT NOT NULL DEFAULT 1,
  anime_audio TEXT CHECK (anime_audio IS NULL OR anime_audio IN ('sub', 'dub')),
  provider_id TEXT NOT NULL DEFAULT 'vidfast',
  position_sec DOUBLE PRECISION NOT NULL DEFAULT 0,
  duration_sec DOUBLE PRECISION NOT NULL DEFAULT 0,
  completed BOOLEAN NOT NULL DEFAULT FALSE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (profile, media_type, external_id)
);

CREATE INDEX IF NOT EXISTS idx_cinema_watch_progress_profile_updated
  ON public.cinema_watch_progress (profile, updated_at DESC);

ALTER TABLE public.cinema_watch_progress ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_watch_progress FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.cinema_watch_progress TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema watch progress" ON public.cinema_watch_progress;
CREATE POLICY "Couple members read cinema watch progress"
  ON public.cinema_watch_progress FOR SELECT TO authenticated
  USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert cinema watch progress" ON public.cinema_watch_progress;
CREATE POLICY "Couple members insert cinema watch progress"
  ON public.cinema_watch_progress FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members update cinema watch progress" ON public.cinema_watch_progress;
CREATE POLICY "Couple members update cinema watch progress"
  ON public.cinema_watch_progress FOR UPDATE TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members delete cinema watch progress" ON public.cinema_watch_progress;
CREATE POLICY "Couple members delete cinema watch progress"
  ON public.cinema_watch_progress FOR DELETE TO authenticated
  USING ((SELECT public.is_couple_member()));

-- 2. public.cinema_watch_sessions
CREATE TABLE IF NOT EXISTS public.cinema_watch_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  host_profile TEXT NOT NULL CHECK (host_profile IN ('Savero', 'Soffie')),
  media_type TEXT NOT NULL CHECK (media_type IN ('movie', 'tv', 'anime')),
  external_id TEXT NOT NULL,
  tmdb_id INT,
  imdb_id TEXT,
  mal_id INT,
  title TEXT NOT NULL,
  poster_path TEXT,
  season INT NOT NULL DEFAULT 1,
  episode INT NOT NULL DEFAULT 1,
  anime_audio TEXT CHECK (anime_audio IS NULL OR anime_audio IN ('sub', 'dub')),
  provider_id TEXT NOT NULL DEFAULT 'vidcore',
  position_sec DOUBLE PRECISION NOT NULL DEFAULT 0,
  is_playing BOOLEAN NOT NULL DEFAULT TRUE,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'ended')),
  started_from_call BOOLEAN NOT NULL DEFAULT FALSE,
  updated_by TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cinema_watch_sessions_status_updated
  ON public.cinema_watch_sessions (status, updated_at DESC);

ALTER TABLE public.cinema_watch_sessions ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_watch_sessions FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.cinema_watch_sessions TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema watch sessions" ON public.cinema_watch_sessions;
CREATE POLICY "Couple members read cinema watch sessions"
  ON public.cinema_watch_sessions FOR SELECT TO authenticated
  USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert cinema watch sessions" ON public.cinema_watch_sessions;
CREATE POLICY "Couple members insert cinema watch sessions"
  ON public.cinema_watch_sessions FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members update cinema watch sessions" ON public.cinema_watch_sessions;
CREATE POLICY "Couple members update cinema watch sessions"
  ON public.cinema_watch_sessions FOR UPDATE TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members delete cinema watch sessions" ON public.cinema_watch_sessions;
CREATE POLICY "Couple members delete cinema watch sessions"
  ON public.cinema_watch_sessions FOR DELETE TO authenticated
  USING ((SELECT public.is_couple_member()));

-- 3. Register both tables on supabase_realtime publication (idempotent)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'cinema_watch_progress'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.cinema_watch_progress;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'cinema_watch_sessions'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.cinema_watch_sessions;
    END IF;
  END IF;
END;
$$;

-- 4. Allow deterministic negative fallback IDs on shared_media_catalog for non-TMDB cinema items (idempotent)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'public' AND table_name = 'shared_media_catalog'
  ) THEN
    ALTER TABLE public.shared_media_catalog
      DROP CONSTRAINT IF EXISTS shared_media_catalog_tmdb_id_check;
    ALTER TABLE public.shared_media_catalog
      ADD CONSTRAINT shared_media_catalog_tmdb_id_check CHECK (tmdb_id <> 0);
  END IF;
END;
$$;
