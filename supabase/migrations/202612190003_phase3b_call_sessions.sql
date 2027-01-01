-- Phase 3B: Real-Time Audio/Video Call Signaling & LiveKit Sessions
-- Idempotent migration safe for linked production Supabase project.

CREATE TABLE IF NOT EXISTS public.call_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_name text NOT NULL,
  caller_profile text NOT NULL CHECK (caller_profile IN ('Savero', 'Soffie')),
  callee_profile text NOT NULL CHECK (callee_profile IN ('Savero', 'Soffie')),
  is_video boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'ringing' CHECK (status IN ('ringing', 'active', 'ended', 'missed', 'declined')),
  mimo_joined boolean NOT NULL DEFAULT false,
  started_at timestamptz NOT NULL DEFAULT now(),
  answered_at timestamptz,
  ended_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_call_sessions_status_started
  ON public.call_sessions (status, started_at DESC);

ALTER TABLE public.call_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.call_sessions REPLICA IDENTITY FULL;

DROP POLICY IF EXISTS "Couple members manage call sessions" ON public.call_sessions;
CREATE POLICY "Couple members manage call sessions"
  ON public.call_sessions
  FOR ALL
  TO authenticated
  USING (public.is_couple_member())
  WITH CHECK (public.is_couple_member());

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'call_sessions'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.call_sessions;
  END IF;
END $$;
