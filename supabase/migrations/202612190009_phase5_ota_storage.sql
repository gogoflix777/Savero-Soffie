-- Fase 5: Zero-Cable SideStore OTA Distribution Bucket (ota-releases)
-- Public CDN read (served under a private unguessable folder slug) + Admin-only write/delete.

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ota-releases',
  'ota-releases',
  true,
  52428800,
  ARRAY['application/json', 'application/octet-stream', 'application/zip', 'image/png']
)
ON CONFLICT (id) DO UPDATE
SET public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Admin manage OTA releases" ON storage.objects;
CREATE POLICY "Admin manage OTA releases"
  ON storage.objects
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING (bucket_id = 'ota-releases' AND (SELECT public.is_app_admin()))
  WITH CHECK (bucket_id = 'ota-releases' AND (SELECT public.is_app_admin()));
