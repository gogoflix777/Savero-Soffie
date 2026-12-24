-- Migration #47: Timestamped Live Floating Chibi Danmaku Chat for Cinema (Desktop Rust + iOS SwiftUI)
-- Syncs per (media_type, external_id, season, episode) at exact video_time_sec with strict couple RLS.

CREATE TABLE IF NOT EXISTS public.cinema_danmaku_messages (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    profile text NOT NULL CHECK (profile IN ('Savero', 'Soffie')),
    media_type text NOT NULL CHECK (media_type IN ('movie', 'tv', 'anime')),
    external_id text NOT NULL,
    season integer NOT NULL DEFAULT 1 CHECK (season >= 1),
    episode integer NOT NULL DEFAULT 1 CHECK (episode >= 1),
    video_time_sec double precision NOT NULL CHECK (video_time_sec >= 0.0),
    body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 220),
    mood text NOT NULL DEFAULT 'bahagia',
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cinema_danmaku_episode_time
    ON public.cinema_danmaku_messages (media_type, external_id, season, episode, video_time_sec ASC);

ALTER TABLE public.cinema_danmaku_messages ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_danmaku_messages FROM public, anon;
GRANT SELECT, INSERT, DELETE ON public.cinema_danmaku_messages TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema danmaku" ON public.cinema_danmaku_messages;
CREATE POLICY "Couple members read cinema danmaku"
    ON public.cinema_danmaku_messages FOR SELECT TO authenticated
    USING (public.is_couple_member());

DROP POLICY IF EXISTS "Couple members insert own cinema danmaku" ON public.cinema_danmaku_messages;
CREATE POLICY "Couple members insert own cinema danmaku"
    ON public.cinema_danmaku_messages FOR INSERT TO authenticated
    WITH CHECK (
        public.is_couple_member()
        AND EXISTS (
            SELECT 1
            FROM public.couple_profiles cp
            WHERE cp.user_id = (SELECT auth.uid())
              AND cp.profile_name = cinema_danmaku_messages.profile
        )
    );

DROP POLICY IF EXISTS "Couple members delete cinema danmaku" ON public.cinema_danmaku_messages;
CREATE POLICY "Couple members delete cinema danmaku"
    ON public.cinema_danmaku_messages FOR DELETE TO authenticated
    USING (public.is_couple_member());

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
       AND NOT EXISTS (
           SELECT 1 FROM pg_publication_tables
           WHERE pubname = 'supabase_realtime'
             AND schemaname = 'public'
             AND tablename = 'cinema_danmaku_messages'
       ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.cinema_danmaku_messages;
    END IF;
END;
$$;
