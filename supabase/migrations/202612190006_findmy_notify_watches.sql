-- Find My "Notify Me" 1-Tap Arrival / Departure Geofence Watch Alerts
-- Zero advisor warnings: single RLS policy using (select public.is_couple_member()) + Realtime enabled

CREATE TABLE IF NOT EXISTS public.location_watch_alerts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  watcher_profile text NOT NULL CHECK (watcher_profile IN ('Savero', 'Soffie')),
  target_profile text NOT NULL CHECK (target_profile IN ('Savero', 'Soffie')),
  event_type text NOT NULL CHECK (event_type IN ('leave_current', 'arrive_place')),
  place_label text NOT NULL,
  lat double precision NOT NULL,
  lng double precision NOT NULL,
  radius_m integer NOT NULL DEFAULT 180 CHECK (radius_m BETWEEN 80 AND 1000),
  is_active boolean NOT NULL DEFAULT true,
  triggered_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_location_watch_alerts_active_target
  ON public.location_watch_alerts (target_profile, is_active, created_at DESC)
  WHERE is_active = true;

ALTER TABLE public.location_watch_alerts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Couple members manage location watch alerts" ON public.location_watch_alerts;
CREATE POLICY "Couple members manage location watch alerts"
  ON public.location_watch_alerts
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

ALTER TABLE public.location_watch_alerts REPLICA IDENTITY FULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'location_watch_alerts'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.location_watch_alerts;
  END IF;
END $$;
