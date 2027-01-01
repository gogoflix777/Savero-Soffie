-- Phase 7 (Tahap 1): Full Couple Music Library, Shared Playlists & Notes Full-Track Chorus Clip
-- Zero advisor warnings: single RLS policy with (SELECT public.is_couple_member()) + Realtime enabled

CREATE TABLE IF NOT EXISTS public.couple_music_tracks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  playlist_name text NOT NULL DEFAULT 'Lagu Kita',
  youtube_video_id text NOT NULL,
  title text NOT NULL,
  artist text NOT NULL,
  album text,
  duration_seconds double precision NOT NULL DEFAULT 0,
  artwork_url text,
  added_by text NOT NULL,
  is_favorite boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_couple_music_playlist_video UNIQUE (playlist_name, youtube_video_id)
);

CREATE INDEX IF NOT EXISTS idx_couple_music_tracks_created_desc
  ON public.couple_music_tracks (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_couple_music_tracks_playlist
  ON public.couple_music_tracks (playlist_name, created_at DESC);

ALTER TABLE public.couple_music_tracks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Couple members manage couple music tracks" ON public.couple_music_tracks;
CREATE POLICY "Couple members manage couple music tracks"
  ON public.couple_music_tracks
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

ALTER TABLE public.couple_music_tracks REPLICA IDENTITY FULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'couple_music_tracks'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.couple_music_tracks;
  END IF;
END $$;

-- Backwards-compatible nullable columns on couple_notes for full YouTube Music track + custom 30s chorus start time
ALTER TABLE public.couple_notes
  ADD COLUMN IF NOT EXISTS music_video_id text,
  ADD COLUMN IF NOT EXISTS music_start_seconds double precision;
