-- Migration: Real-time STB OTA Sync Status Mirror for iOS Admin Lab & Multi-Device Monitoring
-- Read-only for authenticated couple members via RLS; written exclusively by STB via authenticated Edge Function.

create table if not exists public.ota_sync_status (
  udid text primary key,
  device_name text not null,
  profile text not null check (profile in ('Savero', 'Soffie')),
  enabled boolean not null default true,
  latest_cdn_version text,
  latest_cdn_build text,
  installed_version text,
  installed_build text,
  phase text not null default 'idle',
  progress_pct int not null default 0 check (progress_pct >= 0 and progress_pct <= 100),
  status_message text,
  human_error text,
  raw_error text,
  connection_mode text,
  lockdownd_open boolean not null default false,
  cert_expires_at timestamptz,
  last_success_at timestamptz,
  last_attempt_at timestamptz,
  last_duration_sec int,
  stb_meta jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.ota_sync_status enable row level security;

revoke all on public.ota_sync_status from public, anon;
grant select on public.ota_sync_status to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'ota_sync_status' and policyname = 'ota_sync_status_couple_read'
  ) then
    create policy ota_sync_status_couple_read
      on public.ota_sync_status for select to authenticated
      using ((select public.is_couple_member()));
  end if;
end;
$$;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'ota_sync_status'
  ) then
    alter publication supabase_realtime add table public.ota_sync_status;
  end if;
end;
$$;
