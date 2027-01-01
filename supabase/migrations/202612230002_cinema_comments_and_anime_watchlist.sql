-- Migration #45: Cinema Comments (Realtime Couple Discussion) + Anime Watchlist Support in shared_media_catalog

-- 1. Create public.cinema_comments table (idempotent)
CREATE TABLE IF NOT EXISTS public.cinema_comments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    profile text NOT NULL CHECK (profile IN ('Savero', 'Soffie')),
    media_type text NOT NULL CHECK (media_type IN ('movie', 'tv', 'anime')),
    external_id text NOT NULL,
    tmdb_id bigint,
    mal_id bigint,
    title text NOT NULL,
    poster_path text,
    backdrop_path text,
    season integer,
    episode integer,
    body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 600),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cinema_comments_target_created
    ON public.cinema_comments (media_type, external_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_cinema_comments_latest
    ON public.cinema_comments (created_at DESC);

ALTER TABLE public.cinema_comments ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cinema_comments FROM public, anon;
GRANT SELECT, INSERT, DELETE ON public.cinema_comments TO authenticated;

DROP POLICY IF EXISTS "Couple members read cinema comments" ON public.cinema_comments;
CREATE POLICY "Couple members read cinema comments"
    ON public.cinema_comments FOR SELECT TO authenticated
    USING (public.is_couple_member());

DROP POLICY IF EXISTS "Couple members insert cinema comments" ON public.cinema_comments;
CREATE POLICY "Couple members insert cinema comments"
    ON public.cinema_comments FOR INSERT TO authenticated
    WITH CHECK (public.is_couple_member());

DROP POLICY IF EXISTS "Couple members delete cinema comments" ON public.cinema_comments;
CREATE POLICY "Couple members delete cinema comments"
    ON public.cinema_comments FOR DELETE TO authenticated
    USING (public.is_couple_member());

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
       AND NOT EXISTS (
           SELECT 1 FROM pg_publication_tables
           WHERE pubname = 'supabase_realtime'
             AND schemaname = 'public'
             AND tablename = 'cinema_comments'
       ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.cinema_comments;
    END IF;
END;
$$;

-- 2. Extend shared_media_catalog.kind to also store saved Anime watchlist items (idempotent)
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'shared_media_catalog'
    ) THEN
        ALTER TABLE public.shared_media_catalog
            DROP CONSTRAINT IF EXISTS shared_media_catalog_kind_check;
        ALTER TABLE public.shared_media_catalog
            ADD CONSTRAINT shared_media_catalog_kind_check
            CHECK (kind IN ('movie', 'tv', 'person', 'anime'));
    END IF;
END;
$$;
