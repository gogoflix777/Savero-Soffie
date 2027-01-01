-- Phase 3A: Free Instant Push Notification Endpoints (Bark APNs + AES-CBC) & Safe Arrival Deduplication
-- Idempotent migration safe for linked production Supabase project.

CREATE TABLE IF NOT EXISTS public.push_endpoints (
  profile text PRIMARY KEY CHECK (profile IN ('Savero', 'Soffie')),
  bark_device_key text NOT NULL DEFAULT '',
  bark_server_url text NOT NULL DEFAULT 'https://api.day.app',
  bark_aes_key text,
  enabled boolean NOT NULL DEFAULT true,
  muted_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.push_endpoints ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Couple members manage push endpoints" ON public.push_endpoints;
CREATE POLICY "Couple members manage push endpoints"
  ON public.push_endpoints
  FOR ALL
  TO authenticated
  USING (public.is_couple_member())
  WITH CHECK (public.is_couple_member());

CREATE TABLE IF NOT EXISTS public.arrival_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile text NOT NULL CHECK (profile IN ('Savero', 'Soffie')),
  place_label text NOT NULL,
  event_type text NOT NULL DEFAULT 'arrived' CHECK (event_type IN ('arrived', 'departed')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_arrival_events_profile_place_created
  ON public.arrival_events (profile, place_label, created_at DESC);

ALTER TABLE public.arrival_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Couple members manage arrival events" ON public.arrival_events;
CREATE POLICY "Couple members manage arrival events"
  ON public.arrival_events
  FOR ALL
  TO authenticated
  USING (public.is_couple_member())
  WITH CHECK (public.is_couple_member());

-- Ensure initial rows exist cleanly for both profiles (empty device key until user links Bark in Settings)
INSERT INTO public.push_endpoints (profile, bark_device_key, enabled)
VALUES ('Savero', '', true), ('Soffie', '', true)
ON CONFLICT (profile) DO NOTHING;
