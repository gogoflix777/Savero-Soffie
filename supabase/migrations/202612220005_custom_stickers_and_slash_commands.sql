-- Migration: Synced Custom Stickers (WhatsApp .wastickers/.webp/.gif + Vision Cutout) & Telegram-Style Slash Commands

-- 1. Allow 'photo' and 'sticker' in chat_messages.message_kind
ALTER TABLE public.chat_messages
  DROP CONSTRAINT IF EXISTS chat_messages_message_kind_check;

ALTER TABLE public.chat_messages
  ADD CONSTRAINT chat_messages_message_kind_check
  CHECK (message_kind IN ('text', 'voice', 'document', 'event', 'card', 'poll', 'video', 'video_note', 'photo', 'sticker'));

-- 2. Synced Custom Stickers table (shared between Savero & Soffie)
CREATE TABLE IF NOT EXISTS public.custom_stickers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pack_name text NOT NULL DEFAULT 'Stiker Kita',
  title text NOT NULL DEFAULT 'Stiker',
  emoji text NOT NULL DEFAULT '✨',
  storage_path text NOT NULL,
  public_url text NOT NULL,
  mime_type text NOT NULL DEFAULT 'image/webp',
  is_animated boolean NOT NULL DEFAULT false,
  created_by text NOT NULL CHECK (created_by IN ('Savero', 'Soffie')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_custom_stickers_created_at
  ON public.custom_stickers (created_at DESC);

ALTER TABLE public.custom_stickers ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'custom_stickers' AND policyname = 'custom_stickers_couple_all'
  ) THEN
    CREATE POLICY custom_stickers_couple_all
      ON public.custom_stickers FOR ALL TO authenticated
      USING ((SELECT public.is_couple_member()))
      WITH CHECK ((SELECT public.is_couple_member()));
  END IF;
END;
$$;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.custom_stickers TO authenticated;

-- 3. Public-read bucket for couple stickers (< 2 MB, supports animated GIF/WebP & transparent PNG)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'couple-stickers',
  'couple-stickers',
  true,
  2097152,
  ARRAY['image/webp', 'image/gif', 'image/png', 'image/jpeg']
)
ON CONFLICT (id) DO UPDATE
SET public = true,
    file_size_limit = 2097152,
    allowed_mime_types = ARRAY['image/webp', 'image/gif', 'image/png', 'image/jpeg'];

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'couple_stickers_select') THEN
    CREATE POLICY couple_stickers_select ON storage.objects FOR SELECT TO public USING (bucket_id = 'couple-stickers');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'couple_stickers_insert') THEN
    CREATE POLICY couple_stickers_insert ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'couple-stickers' AND (SELECT public.is_couple_member()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'couple_stickers_update') THEN
    CREATE POLICY couple_stickers_update ON storage.objects FOR UPDATE TO authenticated USING (bucket_id = 'couple-stickers' AND (SELECT public.is_couple_member())) WITH CHECK (bucket_id = 'couple-stickers' AND (SELECT public.is_couple_member()));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'couple_stickers_delete') THEN
    CREATE POLICY couple_stickers_delete ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'couple-stickers' AND (SELECT public.is_couple_member()));
  END IF;
END;
$$;

-- 4. Telegram-Style Customizable Slash Commands (0 AI Tokens, synced between Savero & Soffie)
CREATE TABLE IF NOT EXISTS public.chat_slash_commands (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  command text NOT NULL UNIQUE CHECK (command ~ '^[a-z0-9_]{2,24}$'),
  title text NOT NULL,
  description text NOT NULL DEFAULT '',
  icon_name text NOT NULL DEFAULT 'bolt.fill',
  action_kind text NOT NULL DEFAULT 'template' CHECK (action_kind IN ('template', 'remind_streak', 'remind_heart', 'open_route')),
  message_template text NOT NULL DEFAULT '',
  target_route text,
  send_push boolean NOT NULL DEFAULT true,
  created_by text NOT NULL DEFAULT 'Savero' CHECK (created_by IN ('Savero', 'Soffie')),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.chat_slash_commands ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'chat_slash_commands' AND policyname = 'chat_slash_commands_couple_all'
  ) THEN
    CREATE POLICY chat_slash_commands_couple_all
      ON public.chat_slash_commands FOR ALL TO authenticated
      USING ((SELECT public.is_couple_member()))
      WITH CHECK ((SELECT public.is_couple_member()));
  END IF;
END;
$$;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.chat_slash_commands TO authenticated;

-- Seed 2 helpful editable custom command examples (can be edited or deleted anytime in app)
INSERT INTO public.chat_slash_commands (command, title, description, icon_name, action_kind, message_template, target_route, send_push, created_by)
VALUES
  ('minum', 'Ingatkan Minum', 'Kirim pengingat minum air putih + push notif', 'drop.fill', 'template', 'Jangan lupa minum air putih dulu ya, biar gak dehidrasi 💧', NULL, true, 'Savero'),
  ('kangen', 'Kirim Kangen', 'Kirim ping kangen + tombol langsung ke tab Kita', 'heart.text.square.fill', 'open_route', 'Lagi kangen nih, yuk isi hati bareng hari ini!', 'kita', true, 'Savero')
ON CONFLICT (command) DO NOTHING;

-- Enable Realtime on both new tables
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'custom_stickers'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.custom_stickers;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'chat_slash_commands'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.chat_slash_commands;
  END IF;
END;
$$;
