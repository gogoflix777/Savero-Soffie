-- Phase 4: Database Security Hardening, RLS InitPlan Optimization, Duplicate Policy Cleanup & pg_cron Automation
-- Idempotent & production-safe for Savero & Soffie (eyrppqphxnsikzqhcbcg)

-- ============================================================================
-- 1. Fix Function Search Path Mutable (public.jakarta_today)
-- ============================================================================
ALTER FUNCTION public.jakarta_today() SET search_path = public;

-- ============================================================================
-- 2. Revoke PUBLIC & anon EXECUTE on ALL SECURITY DEFINER functions in public
--    + Revoke authenticated EXECUTE on internal BEFORE-trigger functions
--      (Triggers execute automatically as table/function owner, never via /rpc)
-- ============================================================================

-- 2A. User-callable RPCs: REVOKE from PUBLIC & anon, KEEP authenticated
REVOKE EXECUTE ON FUNCTION public.admin_cancel_meeting_confirmation(text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_confirm_meeting(text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_set_meeting_fill_progress(text, numeric) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_set_profile_heart_progress(text, numeric) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.cancel_my_meeting_confirmation() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.claim_couple_profile(text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.delete_daily_checkin(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_app_admin() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_couple_member() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.reserve_musicbrainz_request() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.restore_couple_streak() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.set_my_heart_progress(numeric) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.set_my_meeting_fill_progress(numeric) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.update_daily_checkin(uuid, text, smallint, text, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.admin_cancel_meeting_confirmation(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_confirm_meeting(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_meeting_fill_progress(text, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_profile_heart_progress(text, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_my_meeting_confirmation() TO authenticated;
GRANT EXECUTE ON FUNCTION public.claim_couple_profile(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_daily_checkin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_app_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_couple_member() TO authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_musicbrainz_request() TO authenticated;
GRANT EXECUTE ON FUNCTION public.restore_couple_streak() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_my_heart_progress(numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_my_meeting_fill_progress(numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_daily_checkin(uuid, text, smallint, text, text) TO authenticated;

-- 2B. Internal Trigger Functions: REVOKE from PUBLIC, anon, AND authenticated (not callable via PostgREST /rpc)
REVOKE EXECUTE ON FUNCTION public.enforce_cycle_record_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_daily_checkin_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_favorite_singer_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_intimate_log_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_meeting_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_memory_pin_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_movie_night_plan_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_reply_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_shared_media_identity() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.enforce_wishlist_place_identity() FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- 3. Fix ALL auth_rls_initplan (11) & multiple_permissive_policies (4)
--    Wrap auth.uid() -> (select auth.uid()) and deduplicate overlapping policies
-- ============================================================================

-- 3A. public.app_photos (remove redundant SELECT policy + initplan fix)
DROP POLICY IF EXISTS "Signed-in users can read photo library" ON public.app_photos;
DROP POLICY IF EXISTS "Signed-in users can manage photo library" ON public.app_photos;
CREATE POLICY "Signed-in users can manage photo library"
  ON public.app_photos
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT auth.uid()) IS NOT NULL)
  WITH CHECK ((SELECT auth.uid()) IS NOT NULL);

-- 3B. public.couple_gallery_memories (drop 3 duplicate per-action policies, keep single unified ALL policy)
DROP POLICY IF EXISTS "couple_gallery_memories_select" ON public.couple_gallery_memories;
DROP POLICY IF EXISTS "couple_gallery_memories_insert" ON public.couple_gallery_memories;
DROP POLICY IF EXISTS "couple_gallery_memories_delete" ON public.couple_gallery_memories;
DROP POLICY IF EXISTS "Couple members manage gallery memories" ON public.couple_gallery_memories;
CREATE POLICY "Couple members manage gallery memories"
  ON public.couple_gallery_memories
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((SELECT public.is_couple_member()))
  WITH CHECK ((SELECT public.is_couple_member()));

-- 3C. public.daily_checkin_replies
DROP POLICY IF EXISTS "Authors or admin can delete instant replies" ON public.daily_checkin_replies;
CREATE POLICY "Authors or admin can delete instant replies"
  ON public.daily_checkin_replies
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((user_id = (SELECT auth.uid())) OR (SELECT public.is_app_admin()));

-- 3D. public.daily_checkins
DROP POLICY IF EXISTS "Users create their own checkin" ON public.daily_checkins;
CREATE POLICY "Users create their own checkin"
  ON public.daily_checkins
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK (
    ((user_id = (SELECT auth.uid())) AND (SELECT public.is_couple_member()))
    OR (
      (SELECT public.is_app_admin())
      AND EXISTS (
        SELECT 1 FROM public.couple_profiles p
        WHERE p.profile_name = daily_checkins.profile
          AND p.user_id = daily_checkins.user_id
      )
    )
  );

DROP POLICY IF EXISTS "Users edit their own checkin" ON public.daily_checkins;
CREATE POLICY "Users edit their own checkin"
  ON public.daily_checkins
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_app_admin())
    OR EXISTS (
      SELECT 1 FROM public.couple_profiles cp
      WHERE cp.user_id = (SELECT auth.uid())
        AND cp.profile_name = daily_checkins.profile
    )
  )
  WITH CHECK (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_app_admin())
    OR EXISTS (
      SELECT 1 FROM public.couple_profiles cp
      WHERE cp.user_id = (SELECT auth.uid())
        AND cp.profile_name = daily_checkins.profile
    )
  );

DROP POLICY IF EXISTS "Users delete their own checkin" ON public.daily_checkins;
CREATE POLICY "Users delete their own checkin"
  ON public.daily_checkins
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_app_admin())
    OR EXISTS (
      SELECT 1 FROM public.couple_profiles cp
      WHERE cp.user_id = (SELECT auth.uid())
        AND cp.profile_name = daily_checkins.profile
    )
  );

-- 3E. public.favorite_singers
DROP POLICY IF EXISTS "Profiles add own favorite singers" ON public.favorite_singers;
CREATE POLICY "Profiles add own favorite singers"
  ON public.favorite_singers
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.is_couple_member())
    AND (
      EXISTS (
        SELECT 1 FROM public.couple_profiles
        WHERE couple_profiles.user_id = (SELECT auth.uid())
          AND couple_profiles.profile_name = favorite_singers.profile
      )
      OR (
        (SELECT public.is_app_admin())
        AND EXISTS (
          SELECT 1 FROM public.couple_profiles
          WHERE couple_profiles.profile_name = favorite_singers.profile
        )
      )
    )
  );

DROP POLICY IF EXISTS "Profiles update own favorite singers" ON public.favorite_singers;
CREATE POLICY "Profiles update own favorite singers"
  ON public.favorite_singers
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.couple_profiles
      WHERE couple_profiles.user_id = (SELECT auth.uid())
        AND couple_profiles.profile_name = favorite_singers.profile
    )
    OR (
      (SELECT public.is_app_admin())
      AND EXISTS (
        SELECT 1 FROM public.couple_profiles
        WHERE couple_profiles.profile_name = favorite_singers.profile
      )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.couple_profiles
      WHERE couple_profiles.user_id = (SELECT auth.uid())
        AND couple_profiles.profile_name = favorite_singers.profile
    )
    OR (
      (SELECT public.is_app_admin())
      AND EXISTS (
        SELECT 1 FROM public.couple_profiles
        WHERE couple_profiles.profile_name = favorite_singers.profile
      )
    )
  );

DROP POLICY IF EXISTS "Profiles remove own favorite singers" ON public.favorite_singers;
CREATE POLICY "Profiles remove own favorite singers"
  ON public.favorite_singers
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.couple_profiles
      WHERE couple_profiles.user_id = (SELECT auth.uid())
        AND couple_profiles.profile_name = favorite_singers.profile
    )
    OR (
      (SELECT public.is_app_admin())
      AND EXISTS (
        SELECT 1 FROM public.couple_profiles
        WHERE couple_profiles.profile_name = favorite_singers.profile
      )
    )
  );

-- 3F. public.meeting_confirmations
DROP POLICY IF EXISTS "Users confirm their own meeting" ON public.meeting_confirmations;
CREATE POLICY "Users confirm their own meeting"
  ON public.meeting_confirmations
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK (
    ((user_id = (SELECT auth.uid())) AND (SELECT public.is_couple_member()))
    OR (
      (SELECT public.is_app_admin())
      AND EXISTS (
        SELECT 1 FROM public.couple_profiles p
        WHERE p.profile_name = meeting_confirmations.profile
          AND p.user_id = meeting_confirmations.user_id
      )
    )
  );

DROP POLICY IF EXISTS "Users update their own meeting confirmation" ON public.meeting_confirmations;
CREATE POLICY "Users update their own meeting confirmation"
  ON public.meeting_confirmations
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((user_id = (SELECT auth.uid())) OR (SELECT public.is_app_admin()))
  WITH CHECK (
    (user_id = (SELECT auth.uid()))
    OR (
      (SELECT public.is_app_admin())
      AND EXISTS (
        SELECT 1 FROM public.couple_profiles p
        WHERE p.profile_name = meeting_confirmations.profile
          AND p.user_id = meeting_confirmations.user_id
      )
    )
  );

-- Drop redundant duplicate index on work_shifts (already covered by unique index work_shifts_profile_shift_date_key)
DROP INDEX IF EXISTS public.idx_work_shifts_profile_date;

-- ============================================================================
-- 4. Enable pg_cron & pg_net + Private Vault-Backed Cron Dispatcher
-- ============================================================================
CREATE EXTENSION IF NOT EXISTS pg_cron;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.invoke_edge_cron(fn_slug text, payload jsonb DEFAULT '{}'::jsonb)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private, vault, net, public
AS $$
DECLARE
  v_secret text;
  v_req_id bigint;
BEGIN
  SELECT decrypted_secret
  INTO v_secret
  FROM vault.decrypted_secrets
  WHERE name = 'cron_internal_secret'
  LIMIT 1;

  IF v_secret IS NULL OR length(v_secret) < 16 THEN
    RAISE NOTICE 'cron_internal_secret not configured in vault.secrets; skipping %', fn_slug;
    RETURN NULL;
  END IF;

  SELECT net.http_post(
    url := 'https://eyrppqphxnsikzqhcbcg.supabase.co/functions/v1/' || fn_slug,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', v_secret
    ),
    body := COALESCE(payload, '{}'::jsonb)
  ) INTO v_req_id;

  RETURN v_req_id;
END;
$$;

REVOKE ALL ON FUNCTION private.invoke_edge_cron(text, jsonb) FROM PUBLIC, anon, authenticated;

-- Schedule Hermes Nightly Dreaming (03:00 WIB = 20:00 UTC daily; 0 tokens when no new chat!)
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  SELECT jobid INTO v_job_id FROM cron.job WHERE jobname = 'mimo-dream-nightly' LIMIT 1;
  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;
  PERFORM cron.schedule(
    'mimo-dream-nightly',
    '0 20 * * *',
    $cmd$SELECT private.invoke_edge_cron('mimo-dream', '{"force": false}'::jsonb);$cmd$
  );

  SELECT jobid INTO v_job_id FROM cron.job WHERE jobname = 'cleanup-expired-chat-photos-daily' LIMIT 1;
  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;
  PERFORM cron.schedule(
    'cleanup-expired-chat-photos-daily',
    '15 20 * * *',
    $cmd$SELECT private.invoke_edge_cron('cleanup-expired-chat-photos', '{}'::jsonb);$cmd$
  );
END $$;
