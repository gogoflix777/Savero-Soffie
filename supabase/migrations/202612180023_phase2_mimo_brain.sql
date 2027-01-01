-- Migration 023: Phase 2 Mimo Brain (Token Usage RPC, Work Shift Rotation Metadata, Flo Shortcuts Tokens, Default Known Places, CSV Attachment MIME)

-- 1. Enrich work_shifts with optional rotation/stase metadata (e.g., "Stase Maternitas · CI: Ningsih")
alter table public.work_shifts
  add column if not exists rotation_label text;

-- 2. Allow CSV & image schedule uploads in chat-attachments bucket (keeping private RLS intact)
update storage.buckets
set allowed_mime_types = array[
  'audio/mp4', 'audio/m4a', 'audio/x-m4a', 'audio/aac', 'audio/mpeg',
  'video/mp4', 'video/quicktime', 'video/m4v',
  'application/pdf', 'text/plain', 'text/csv', 'text/tab-separated-values', 'application/zip',
  'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'image/jpeg', 'image/png', 'image/webp',
  'application/octet-stream'
]
where id = 'chat-attachments';

-- 3. Flo Apple Shortcuts Webhook Tokens (hashed SHA-256 — zero paid HealthKit entitlement needed!)
create table if not exists public.flo_sync_tokens (
  id uuid primary key default gen_random_uuid(),
  profile text not null default 'Soffie' check (profile in ('Soffie', 'Savero')),
  token_hash text not null unique,
  label text not null default 'Apple Shortcuts Flo Sync',
  last_used_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.flo_sync_tokens enable row level security;
revoke all on public.flo_sync_tokens from public, anon;
grant select, insert, delete on public.flo_sync_tokens to authenticated;

drop policy if exists "Couple members read flo sync tokens" on public.flo_sync_tokens;
create policy "Couple members read flo sync tokens"
  on public.flo_sync_tokens for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members create flo sync tokens" on public.flo_sync_tokens;
create policy "Couple members create flo sync tokens"
  on public.flo_sync_tokens for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members delete flo sync tokens" on public.flo_sync_tokens;
create policy "Couple members delete flo sync tokens"
  on public.flo_sync_tokens for delete to authenticated
  using ((select public.is_couple_member()));

-- 4. Atomic Daily Token Usage Increment RPC (SECURITY INVOKER — honors RLS on mimo_token_usage!)
create or replace function public.increment_mimo_token_usage(
  p_usage_date text,
  p_input int,
  p_output int,
  p_cached int
)
returns public.mimo_token_usage
language plpgsql
security invoker
set search_path = public
as $$
declare
  result_row public.mimo_token_usage;
begin
  if auth.uid() is not null and not (select public.is_couple_member()) then
    raise exception 'Akses akun pasangan diperlukan.';
  end if;

  insert into public.mimo_token_usage (
    usage_date,
    input_tokens,
    output_tokens,
    cached_tokens,
    daily_limit,
    requests_count,
    updated_at
  )
  values (
    p_usage_date,
    greatest(0, coalesce(p_input, 0)),
    greatest(0, coalesce(p_output, 0)),
    greatest(0, coalesce(p_cached, 0)),
    250000,
    1,
    now()
  )
  on conflict (usage_date) do update
  set input_tokens = public.mimo_token_usage.input_tokens + greatest(0, coalesce(p_input, 0)),
      output_tokens = public.mimo_token_usage.output_tokens + greatest(0, coalesce(p_output, 0)),
      cached_tokens = public.mimo_token_usage.cached_tokens + greatest(0, coalesce(p_cached, 0)),
      requests_count = public.mimo_token_usage.requests_count + 1,
      updated_at = now()
  returning * into result_row;

  return result_row;
end;
$$;

revoke all on function public.increment_mimo_token_usage(text, int, int, int) from public, anon;
grant execute on function public.increment_mimo_token_usage(text, int, int, int) to authenticated;

-- 5. Seed initial known_places (Rumah Savero, Rumah Soffie, Kos Soffie) only if table is empty
do $$
begin
  if not exists (select 1 from public.known_places limit 1) then
    insert into public.known_places (owner_scope, label, aliases, lat, lng, radius_m)
    values
      ('Savero', 'Rumah Savero', array['rumah savero', 'rumahku', 'pulang savero'], -7.0012, 110.3950, 120),
      ('Soffie', 'Rumah Soffie', array['rumah soffie', 'rumah fie', 'pulang rumah'], -6.9880, 110.4350, 120),
      ('Soffie', 'Kos Soffie', array['kos soffie', 'kosan', 'kos', 'turus asri', 'tembalang'], -7.057831, 110.447910, 120);
  end if;
end;
$$;

-- 6. Helpful index on chat_messages for nocturnal Hermes dreaming window scans
create index if not exists idx_chat_messages_created_sender
  on public.chat_messages (created_at desc, sender_role);
