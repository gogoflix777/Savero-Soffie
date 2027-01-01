-- 202612220007_multi_instant_scoped_replies.sql
-- Allow multiple Instants per day per profile + scope Instant replies strictly to each Instant with 24h expiry + cascade delete!

-- 1. Drop 1-per-day unique constraint on daily_checkins so couple can share multiple Instants per day
ALTER TABLE public.daily_checkins
  DROP CONSTRAINT IF EXISTS daily_checkins_user_id_log_date_key;

CREATE INDEX IF NOT EXISTS idx_daily_checkins_profile_created
  ON public.daily_checkins (profile, log_date DESC, created_at DESC);

-- 2. Bind each reply to a specific daily_checkins row (ON DELETE CASCADE) + 24h auto-expiry
ALTER TABLE public.daily_checkin_replies
  ADD COLUMN IF NOT EXISTS checkin_id uuid REFERENCES public.daily_checkins(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS expires_at timestamptz NOT NULL DEFAULT (now() + interval '24 hours');

-- Clean up legacy unlinked replies older than 24h so old stuck replies never linger
DELETE FROM public.daily_checkin_replies
WHERE checkin_id IS NULL
  AND created_at < (now() - interval '24 hours');

CREATE INDEX IF NOT EXISTS idx_daily_checkin_replies_checkin
  ON public.daily_checkin_replies (checkin_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_daily_checkin_replies_expires
  ON public.daily_checkin_replies (expires_at DESC);
