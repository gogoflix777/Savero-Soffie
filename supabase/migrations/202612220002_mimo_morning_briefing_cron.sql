-- Cycle 3: Automated 06:30 WIB Mimo Morning Briefing (pg_cron + per-profile opt-in toggle)
-- 06:30 WIB (Asia/Jakarta UTC+7) = 23:30 UTC daily

ALTER TABLE public.push_endpoints
  ADD COLUMN IF NOT EXISTS briefing_enabled boolean NOT NULL DEFAULT true;

DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id FROM cron.job WHERE jobname = 'mimo-morning-briefing-daily' LIMIT 1;
  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;
  PERFORM cron.schedule(
    'mimo-morning-briefing-daily',
    '30 23 * * *',
    $cmd$SELECT private.invoke_edge_cron('mimo-briefing', '{"targetProfile":"both","force":false,"sendPush":true}'::jsonb);$cmd$
  );
END $$;
