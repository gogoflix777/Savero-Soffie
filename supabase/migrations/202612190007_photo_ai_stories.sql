-- Nightly Mimo AI Photo Story Weaving (03:00 WIB pg_cron)
-- Adds nullable ai_story column to gallery memories & daily Instant check-ins
-- so Mimo can automatically write warm context-grounded stories from location, chat & shift schedule.

ALTER TABLE public.couple_gallery_memories
  ADD COLUMN IF NOT EXISTS ai_story text;

ALTER TABLE public.daily_checkins
  ADD COLUMN IF NOT EXISTS ai_story text;
