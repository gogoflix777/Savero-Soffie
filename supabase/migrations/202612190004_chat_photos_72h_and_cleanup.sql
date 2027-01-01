-- Phase 4A: 72-Hour Auto-Expiring Synced Chat Photos + Memory Unsave/Delete Support + pg_cron
-- Idempotent migration safe for linked production Supabase project.

ALTER TABLE public.chat_messages
  ADD COLUMN IF NOT EXISTS expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS saved_gallery_id uuid;

CREATE INDEX IF NOT EXISTS idx_chat_messages_expires_at
  ON public.chat_messages (expires_at)
  WHERE expires_at IS NOT NULL AND attachment_path IS NOT NULL;

-- Ensure couple members can cleanly delete their own or shared memories & chat photos
DROP POLICY IF EXISTS "Couple members manage gallery memories" ON public.couple_gallery_memories;
CREATE POLICY "Couple members manage gallery memories"
  ON public.couple_gallery_memories
  FOR ALL
  TO authenticated
  USING (public.is_couple_member())
  WITH CHECK (public.is_couple_member());

DROP POLICY IF EXISTS "Couple members delete couple memories storage" ON storage.objects;
CREATE POLICY "Couple members delete couple memories storage"
  ON storage.objects
  FOR DELETE
  TO authenticated
  USING (bucket_id IN ('couple-memories', 'chat-attachments') AND public.is_couple_member());
