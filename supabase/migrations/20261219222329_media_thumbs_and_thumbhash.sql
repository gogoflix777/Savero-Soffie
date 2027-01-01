-- Phase 6: Dual-Resolution Micro-Thumbnails (320px JPEG ~15KB) & 28-byte ThumbHash Placeholders
-- 100% backwards-compatible nullable columns for zero-wait Instant Album, Gallery & Chat media.

ALTER TABLE public.daily_checkins
  ADD COLUMN IF NOT EXISTS thumb_path text,
  ADD COLUMN IF NOT EXISTS thumb_hash text;

ALTER TABLE public.couple_gallery_memories
  ADD COLUMN IF NOT EXISTS thumb_path text,
  ADD COLUMN IF NOT EXISTS thumb_hash text;

ALTER TABLE public.chat_messages
  ADD COLUMN IF NOT EXISTS thumb_path text,
  ADD COLUMN IF NOT EXISTS thumb_hash text;
