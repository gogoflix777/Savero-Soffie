-- Sync Migration (Phase 2.1): Reproducible DDL for 7 production music & song insights tables
-- Matches exact production schema, constraints, indexes & RLS policies (100% idempotent)

-- 1. couple_music_playlists
CREATE TABLE IF NOT EXISTS public.couple_music_playlists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  description text,
  created_by text NOT NULL CHECK (created_by = ANY (ARRAY['Savero'::text, 'Soffie'::text])),
  artwork_url text,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.couple_music_playlists ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "couple_music_playlists_all" ON public.couple_music_playlists;
CREATE POLICY "couple_music_playlists_all"
  ON public.couple_music_playlists
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.couple_music_playlists TO authenticated;

-- 2. music_followed_artists
CREATE TABLE IF NOT EXISTS public.music_followed_artists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile text NOT NULL CHECK (profile = ANY (ARRAY['Savero'::text, 'Soffie'::text])),
  artist_browse_id text NOT NULL,
  name text NOT NULL,
  artwork_url text,
  monthly_listeners text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (profile, artist_browse_id)
);

ALTER TABLE public.music_followed_artists ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "couple_music_followed_artists_all" ON public.music_followed_artists;
CREATE POLICY "couple_music_followed_artists_all"
  ON public.music_followed_artists
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.music_followed_artists TO authenticated;

-- 3. music_listening_state
CREATE TABLE IF NOT EXISTS public.music_listening_state (
  profile text PRIMARY KEY CHECK (profile = ANY (ARRAY['Savero'::text, 'Soffie'::text])),
  youtube_video_id text NOT NULL,
  title text NOT NULL,
  artist text NOT NULL,
  album text,
  artwork_url text,
  duration_seconds double precision NOT NULL DEFAULT 0,
  is_playing boolean NOT NULL DEFAULT false,
  is_in_jam boolean NOT NULL DEFAULT false,
  session_id text,
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.music_listening_state ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "couple_music_listening_state_all" ON public.music_listening_state;
CREATE POLICY "couple_music_listening_state_all"
  ON public.music_listening_state
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.music_listening_state TO authenticated;

-- 4. music_play_history
CREATE TABLE IF NOT EXISTS public.music_play_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile text NOT NULL CHECK (profile = ANY (ARRAY['Savero'::text, 'Soffie'::text])),
  youtube_video_id text NOT NULL,
  title text NOT NULL,
  artist text NOT NULL,
  album text,
  artwork_url text,
  duration_seconds double precision NOT NULL DEFAULT 0,
  played_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_music_play_history_profile_time
  ON public.music_play_history USING btree (profile, played_at DESC);

CREATE INDEX IF NOT EXISTS idx_music_play_history_profile_vid
  ON public.music_play_history USING btree (profile, youtube_video_id);

ALTER TABLE public.music_play_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "couple_music_play_history_all" ON public.music_play_history;
CREATE POLICY "couple_music_play_history_all"
  ON public.music_play_history
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.music_play_history TO authenticated;

-- 5. music_song_notes
CREATE TABLE IF NOT EXISTS public.music_song_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  youtube_video_id text NOT NULL,
  song_title text NOT NULL,
  song_artist text NOT NULL,
  author_profile text NOT NULL CHECK (author_profile = ANY (ARRAY['Savero'::text, 'Soffie'::text])),
  body text NOT NULL,
  lyric_excerpt text,
  emoji text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_music_song_notes_vid_time
  ON public.music_song_notes USING btree (youtube_video_id, created_at DESC);

ALTER TABLE public.music_song_notes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "couple_music_song_notes_all" ON public.music_song_notes;
CREATE POLICY "couple_music_song_notes_all"
  ON public.music_song_notes
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.music_song_notes TO authenticated;

-- 6. music_taste_signals
CREATE TABLE IF NOT EXISTS public.music_taste_signals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile text NOT NULL CHECK (profile = ANY (ARRAY['Savero'::text, 'Soffie'::text])),
  youtube_video_id text NOT NULL,
  title text NOT NULL,
  artist text NOT NULL,
  bpm double precision,
  energy double precision,
  event_type text NOT NULL CHECK (event_type = ANY (ARRAY['complete'::text, 'skip_early'::text, 'like'::text, 'replay'::text, 'manual_play'::text])),
  weight double precision NOT NULL DEFAULT 1.0,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_music_taste_signals_profile_artist
  ON public.music_taste_signals USING btree (profile, artist);

CREATE INDEX IF NOT EXISTS idx_music_taste_signals_profile_time
  ON public.music_taste_signals USING btree (profile, created_at DESC);

ALTER TABLE public.music_taste_signals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "couple_music_taste_signals_all" ON public.music_taste_signals;
CREATE POLICY "couple_music_taste_signals_all"
  ON public.music_taste_signals
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.music_taste_signals TO authenticated;

-- 7. song_insights_cache
CREATE TABLE IF NOT EXISTS public.song_insights_cache (
  song_key text PRIMARY KEY,
  title text NOT NULL,
  artist text NOT NULL,
  genius_song_id bigint,
  genius_url text,
  story_summary text,
  release_date text,
  writers text,
  producers text,
  album_name text,
  source_badge text NOT NULL DEFAULT 'Mimo'::text,
  has_genius_data boolean NOT NULL DEFAULT false,
  annotations_json jsonb NOT NULL DEFAULT '[]'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.song_insights_cache ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "couple_song_insights_cache_all" ON public.song_insights_cache;
CREATE POLICY "couple_song_insights_cache_all"
  ON public.song_insights_cache
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.song_insights_cache TO authenticated;
