-- Phase 3A Polish: Dedicated public read-only bucket strictly for static Bark push avatar icons
-- (savero.png, soffie.png, couple.png). Never stores private user photos.

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'push-icons',
  'push-icons',
  true,
  524288,
  ARRAY['image/png', 'image/jpeg']
)
ON CONFLICT (id) DO UPDATE
SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Public read static push icons" ON storage.objects;
CREATE POLICY "Public read static push icons"
  ON storage.objects
  FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'push-icons');

DROP POLICY IF EXISTS "Couple members insert push icons" ON storage.objects;
CREATE POLICY "Couple members insert push icons"
  ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (bucket_id = 'push-icons' AND public.is_couple_member());

DROP POLICY IF EXISTS "Couple members update push icons" ON storage.objects;
CREATE POLICY "Couple members update push icons"
  ON storage.objects
  FOR UPDATE
  TO authenticated
  USING (bucket_id = 'push-icons' AND public.is_couple_member())
  WITH CHECK (bucket_id = 'push-icons' AND public.is_couple_member());

DROP POLICY IF EXISTS "Couple members delete push icons" ON storage.objects;
CREATE POLICY "Couple members delete push icons"
  ON storage.objects
  FOR DELETE
  TO authenticated
  USING (bucket_id = 'push-icons' AND public.is_couple_member());
