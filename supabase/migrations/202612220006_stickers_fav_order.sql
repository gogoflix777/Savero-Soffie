-- Migration: Custom Stickers Favorites & Sort Ordering (Move-to-Top & Edit Sticker Metadata)

ALTER TABLE public.custom_stickers
  ADD COLUMN IF NOT EXISTS is_favorite boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS sort_order bigint NOT NULL DEFAULT 0;

CREATE INDEX IF NOT EXISTS idx_custom_stickers_order
  ON public.custom_stickers (sort_order DESC, created_at DESC);
