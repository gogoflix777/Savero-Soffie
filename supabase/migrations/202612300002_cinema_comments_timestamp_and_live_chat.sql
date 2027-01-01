-- 202612300002_cinema_comments_timestamp_and_live_chat.sql
-- Adds nullable `video_time_sec` timestamp indicator on `public.cinema_comments` so Live Chat messages
-- sent via "Kirim ke Komentar" preserve exact clickable playback timestamps while remaining 100%
-- independent from `public.cinema_danmaku_messages` (ZERO foreign keys; deleting either never affects the other).
-- Also optimizes RLS policies on both tables with `(SELECT public.is_couple_member())` initplan caching.

ALTER TABLE public.cinema_comments
    ADD COLUMN IF NOT EXISTS video_time_sec DOUBLE PRECISION
    CHECK (video_time_sec IS NULL OR video_time_sec >= 0.0);

-- Optimize RLS initplan on cinema_comments (idempotent)
DROP POLICY IF EXISTS "Couple members read cinema comments" ON public.cinema_comments;
CREATE POLICY "Couple members read cinema comments"
    ON public.cinema_comments FOR SELECT TO authenticated
    USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert cinema comments" ON public.cinema_comments;
CREATE POLICY "Couple members insert cinema comments"
    ON public.cinema_comments FOR INSERT TO authenticated
    WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members delete cinema comments" ON public.cinema_comments;
CREATE POLICY "Couple members delete cinema comments"
    ON public.cinema_comments FOR DELETE TO authenticated
    USING ((SELECT public.is_couple_member()));

-- Optimize RLS initplan on cinema_danmaku_messages (idempotent)
DROP POLICY IF EXISTS "Couple members read cinema danmaku" ON public.cinema_danmaku_messages;
CREATE POLICY "Couple members read cinema danmaku"
    ON public.cinema_danmaku_messages FOR SELECT TO authenticated
    USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert own cinema danmaku" ON public.cinema_danmaku_messages;
CREATE POLICY "Couple members insert own cinema danmaku"
    ON public.cinema_danmaku_messages FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_couple_member())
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
    USING ((SELECT public.is_couple_member()));
