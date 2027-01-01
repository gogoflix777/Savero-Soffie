-- Clinical Menstrual Biomarker & Daily Symptom Log Table (Bayesian v2 + Sensiplan + Wilcox)
-- Zero advisor warnings: single RLS policy with (SELECT public.is_couple_member()) + Realtime enabled

CREATE TABLE IF NOT EXISTS public.cycle_daily_logs (
  log_date text PRIMARY KEY,
  bleeding text CHECK (bleeding IS NULL OR bleeding IN ('spotting', 'ringan', 'sedang', 'deras')),
  cervical_mucus text CHECK (cervical_mucus IS NULL OR cervical_mucus IN ('kering', 'lengket', 'creamy', 'egg_white')),
  lh_test text CHECK (lh_test IS NULL OR lh_test IN ('negatif', 'positif')),
  bbt_celsius numeric(4,2) CHECK (bbt_celsius IS NULL OR (bbt_celsius >= 34.50 AND bbt_celsius <= 40.50)),
  symptoms text[] NOT NULL DEFAULT '{}',
  notes text,
  source text NOT NULL DEFAULT 'manual',
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cycle_daily_logs_date_desc
  ON public.cycle_daily_logs (log_date DESC);

ALTER TABLE public.cycle_daily_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Couple members manage cycle daily logs" ON public.cycle_daily_logs;
CREATE POLICY "Couple members manage cycle daily logs"
  ON public.cycle_daily_logs
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

ALTER TABLE public.cycle_daily_logs REPLICA IDENTITY FULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'cycle_daily_logs'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.cycle_daily_logs;
  END IF;
END $$;
