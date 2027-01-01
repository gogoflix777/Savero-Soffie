-- Live Chat V12: Subtitle-Anchored Canonical Timeline (ms precision across providers),
-- Threaded Replies (@Tag), Pinned Moments (Sematkan), and Dynamic Comment Scene Timestamps.
-- Strictly preserves 100% independence between cinema_danmaku_messages and cinema_comments.

ALTER TABLE public.cinema_danmaku_messages
  ADD COLUMN IF NOT EXISTS canonical_time_sec DOUBLE PRECISION
    CHECK (canonical_time_sec IS NULL OR canonical_time_sec >= 0.0),
  ADD COLUMN IF NOT EXISTS reply_to_id TEXT,
  ADD COLUMN IF NOT EXISTS reply_to_profile TEXT,
  ADD COLUMN IF NOT EXISTS reply_preview TEXT,
  ADD COLUMN IF NOT EXISTS is_pinned BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.cinema_comments
  ADD COLUMN IF NOT EXISTS canonical_time_sec DOUBLE PRECISION
    CHECK (canonical_time_sec IS NULL OR canonical_time_sec >= 0.0);

-- Allow couple members to toggle is_pinned on live chat messages
GRANT UPDATE (is_pinned) ON public.cinema_danmaku_messages TO authenticated;

DROP POLICY IF EXISTS "couple_update_cinema_danmaku" ON public.cinema_danmaku_messages;
CREATE POLICY "couple_update_cinema_danmaku"
  ON public.cinema_danmaku_messages
  FOR UPDATE
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

CREATE INDEX IF NOT EXISTS idx_cinema_danmaku_pinned
  ON public.cinema_danmaku_messages (media_type, external_id, season, episode, is_pinned)
  WHERE is_pinned = TRUE;
