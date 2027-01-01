-- Map 2.1: Partner OTW Live Breadcrumb Route Trail & Trip History (with duration & distance)
CREATE TABLE IF NOT EXISTS public.otw_trip_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  profile TEXT NOT NULL CHECK (profile IN ('Savero', 'Soffie')),
  origin_label TEXT NOT NULL DEFAULT '',
  origin_lat DOUBLE PRECISION NOT NULL,
  origin_lng DOUBLE PRECISION NOT NULL,
  destination_label TEXT NOT NULL,
  destination_lat DOUBLE PRECISION NOT NULL,
  destination_lng DOUBLE PRECISION NOT NULL,
  travel_mode TEXT NOT NULL DEFAULT 'two_wheeler',
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'arrived', 'canceled')),
  started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at TIMESTAMPTZ,
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  distance_meters INTEGER NOT NULL DEFAULT 0,
  planned_eta_minutes INTEGER,
  route_points JSONB NOT NULL DEFAULT '[]'::jsonb,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_otw_trip_history_started_at
  ON public.otw_trip_history (started_at DESC);

CREATE INDEX IF NOT EXISTS idx_otw_trip_history_profile_status
  ON public.otw_trip_history (profile, status, started_at DESC);

ALTER TABLE public.otw_trip_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Couple members read otw trip history" ON public.otw_trip_history;
CREATE POLICY "Couple members read otw trip history"
  ON public.otw_trip_history FOR SELECT TO authenticated
  USING ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members insert otw trip history" ON public.otw_trip_history;
CREATE POLICY "Couple members insert otw trip history"
  ON public.otw_trip_history FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members update otw trip history" ON public.otw_trip_history;
CREATE POLICY "Couple members update otw trip history"
  ON public.otw_trip_history FOR UPDATE TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

DROP POLICY IF EXISTS "Couple members delete otw trip history" ON public.otw_trip_history;
CREATE POLICY "Couple members delete otw trip history"
  ON public.otw_trip_history FOR DELETE TO authenticated
  USING ((SELECT public.is_couple_member()));

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'otw_trip_history'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.otw_trip_history;
  END IF;
END $$;
