-- Phase 2B: Zenly Fog-of-War Heatmap, Love Aura Proximity Sync, Multi-Turn OTW Route Sync & Landmark Icons
-- Idempotent migration safe for linked production Supabase project.

-- 1. Live Locations: add destination coordinates, GPS accuracy & mutual proximity start timestamp
ALTER TABLE public.live_locations
  ADD COLUMN IF NOT EXISTS destination_lat double precision,
  ADD COLUMN IF NOT EXISTS destination_lng double precision,
  ADD COLUMN IF NOT EXISTS horizontal_accuracy double precision,
  ADD COLUMN IF NOT EXISTS together_since timestamptz;

-- 2. Known Places (Landmarks): add customizable SF Symbol icon & category
ALTER TABLE public.known_places
  ADD COLUMN IF NOT EXISTS icon_name text NOT NULL DEFAULT 'mappin.circle.fill',
  ADD COLUMN IF NOT EXISTS category text NOT NULL DEFAULT 'lainnya';

-- Update seeded landmarks with crisp default icons where still generic
UPDATE public.known_places
SET icon_name = CASE
      WHEN lower(label) LIKE '%rumah%' THEN 'house.fill'
      WHEN lower(label) LIKE '%kos%' THEN 'bed.double.fill'
      WHEN lower(label) LIKE '%gym%' THEN 'dumbbell.fill'
      WHEN lower(label) LIKE '%kampus%' OR lower(label) LIKE '%undip%' OR lower(label) LIKE '%unnes%' THEN 'graduationcap.fill'
      WHEN lower(label) LIKE '%rs%' OR lower(label) LIKE '%rumah sakit%' THEN 'cross.case.fill'
      WHEN lower(label) LIKE '%kafe%' OR lower(label) LIKE '%kopi%' OR lower(label) LIKE '%kov%' THEN 'cup.and.saucer.fill'
      ELSE icon_name
    END,
    category = CASE
      WHEN lower(label) LIKE '%rumah%' THEN 'rumah'
      WHEN lower(label) LIKE '%kos%' THEN 'kos'
      WHEN lower(label) LIKE '%gym%' THEN 'rekreasi'
      WHEN lower(label) LIKE '%kafe%' OR lower(label) LIKE '%kopi%' OR lower(label) LIKE '%kov%' THEN 'kafe'
      ELSE category
    END
WHERE icon_name = 'mappin.circle.fill';

-- 3. Zenly Fog-of-War & Heatmap Visited Cells (~133m spatial grid cells)
CREATE TABLE IF NOT EXISTS public.visited_fog_cells (
  cell_key text PRIMARY KEY,
  lat double precision NOT NULL,
  lng double precision NOT NULL,
  visit_count integer NOT NULL DEFAULT 1,
  visited_together boolean NOT NULL DEFAULT false,
  visited_by text NOT NULL DEFAULT 'Berdua',
  area_name text,
  first_visited_at timestamptz NOT NULL DEFAULT now(),
  last_visited_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_visited_fog_cells_last_visited
  ON public.visited_fog_cells (last_visited_at DESC);

ALTER TABLE public.visited_fog_cells ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Couple members manage visited fog cells" ON public.visited_fog_cells;
CREATE POLICY "Couple members manage visited fog cells"
  ON public.visited_fog_cells
  FOR ALL
  TO authenticated
  USING (public.is_couple_member())
  WITH CHECK (public.is_couple_member());

-- Atomic Fog-of-War Cell Visit RPC (Zero race conditions, increments heatmap intensity!)
CREATE OR REPLACE FUNCTION public.record_fog_cell_visit(
  p_lat double precision,
  p_lng double precision,
  p_profile text DEFAULT 'Berdua',
  p_together boolean DEFAULT false,
  p_area_name text DEFAULT NULL
)
RETURNS public.visited_fog_cells
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_step CONSTANT double precision := 0.0012;
  v_lat_idx bigint;
  v_lng_idx bigint;
  v_key text;
  v_center_lat double precision;
  v_center_lng double precision;
  v_row public.visited_fog_cells;
BEGIN
  IF NOT public.is_couple_member() THEN
    RAISE EXCEPTION 'Forbidden: couple membership required';
  END IF;

  IF p_lat IS NULL OR p_lng IS NULL OR p_lat < -90 OR p_lat > 90 OR p_lng < -180 OR p_lng > 180 THEN
    RAISE EXCEPTION 'Invalid coordinates';
  END IF;

  v_lat_idx := floor(p_lat / v_step);
  v_lng_idx := floor(p_lng / v_step);
  v_key := v_lat_idx::text || ':' || v_lng_idx::text;
  v_center_lat := (v_lat_idx::double precision + 0.5) * v_step;
  v_center_lng := (v_lng_idx::double precision + 0.5) * v_step;

  INSERT INTO public.visited_fog_cells (
    cell_key, lat, lng, visit_count, visited_together, visited_by, area_name, first_visited_at, last_visited_at
  )
  VALUES (
    v_key,
    v_center_lat,
    v_center_lng,
    1,
    COALESCE(p_together, false),
    CASE WHEN COALESCE(p_together, false) THEN 'Berdua' ELSE COALESCE(NULLIF(trim(p_profile), ''), 'Berdua') END,
    NULLIF(trim(COALESCE(p_area_name, '')), ''),
    now(),
    now()
  )
  ON CONFLICT (cell_key) DO UPDATE SET
    visit_count = CASE
      WHEN public.visited_fog_cells.last_visited_at < now() - interval '15 minutes'
        THEN LEAST(public.visited_fog_cells.visit_count + 1, 999)
      ELSE public.visited_fog_cells.visit_count
    END,
    visited_together = public.visited_fog_cells.visited_together OR EXCLUDED.visited_together,
    visited_by = CASE
      WHEN public.visited_fog_cells.visited_together OR EXCLUDED.visited_together THEN 'Berdua'
      WHEN public.visited_fog_cells.visited_by <> EXCLUDED.visited_by THEN 'Berdua'
      ELSE public.visited_fog_cells.visited_by
    END,
    area_name = COALESCE(EXCLUDED.area_name, public.visited_fog_cells.area_name),
    last_visited_at = now()
  RETURNING * INTO v_row;

  RETURN v_row;
END;
$$;

REVOKE ALL ON FUNCTION public.record_fog_cell_visit(double precision, double precision, text, boolean, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.record_fog_cell_visit(double precision, double precision, text, boolean, text) TO authenticated;

-- 4. Seed initial Fog-of-War cells from existing Memory Pins, Known Places & Live Locations
INSERT INTO public.visited_fog_cells (cell_key, lat, lng, visit_count, visited_together, visited_by, area_name)
SELECT
  floor(((payload->>'lat')::double precision) / 0.0012)::bigint::text || ':' ||
  floor(((payload->>'lng')::double precision) / 0.0012)::bigint::text AS cell_key,
  (floor(((payload->>'lat')::double precision) / 0.0012) + 0.5) * 0.0012 AS lat,
  (floor(((payload->>'lng')::double precision) / 0.0012) + 0.5) * 0.0012 AS lng,
  3 AS visit_count,
  true AS visited_together,
  'Berdua' AS visited_by,
  NULLIF(trim(payload->>'title'), '') AS area_name
FROM public.memory_pins
WHERE (payload->>'lat') IS NOT NULL AND (payload->>'lng') IS NOT NULL
ON CONFLICT (cell_key) DO NOTHING;

INSERT INTO public.visited_fog_cells (cell_key, lat, lng, visit_count, visited_together, visited_by, area_name)
SELECT
  floor(lat / 0.0012)::bigint::text || ':' || floor(lng / 0.0012)::bigint::text AS cell_key,
  (floor(lat / 0.0012) + 0.5) * 0.0012 AS lat,
  (floor(lng / 0.0012) + 0.5) * 0.0012 AS lng,
  4 AS visit_count,
  (owner_scope = 'Berdua') AS visited_together,
  owner_scope AS visited_by,
  label AS area_name
FROM public.known_places
ON CONFLICT (cell_key) DO NOTHING;

INSERT INTO public.visited_fog_cells (cell_key, lat, lng, visit_count, visited_together, visited_by, area_name)
SELECT
  floor(lat / 0.0012)::bigint::text || ':' || floor(lng / 0.0012)::bigint::text AS cell_key,
  (floor(lat / 0.0012) + 0.5) * 0.0012 AS lat,
  (floor(lng / 0.0012) + 0.5) * 0.0012 AS lng,
  2 AS visit_count,
  false AS visited_together,
  profile AS visited_by,
  area_label AS area_name
FROM public.live_locations
WHERE NOT ghost_mode
ON CONFLICT (cell_key) DO NOTHING;

-- 5. Enable Realtime for visited_fog_cells
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'visited_fog_cells'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.visited_fog_cells;
  END IF;
END $$;
