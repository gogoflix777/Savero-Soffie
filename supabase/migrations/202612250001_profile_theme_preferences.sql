-- Per-account theme & chat wallpaper persistence for Savero and Soffie
-- Syncs seamlessly between Desktop and iOS, isolated per couple_profiles owner via strict RLS.

create table if not exists public.profile_theme_preferences (
  profile text primary key check (profile in ('Savero', 'Soffie')),
  preset_id text not null default 'warm-charcoal',
  theme_mode text not null default 'dark' check (theme_mode in ('system', 'light', 'dark')),
  light_primary_hex text not null default '#FAF7F2',
  dark_primary_hex text not null default '#141312',
  accent_hex text not null default '#EB5C72',
  secondary_accent_hex text not null default '#DAA256',
  use_custom_surface boolean not null default false,
  custom_surface_hex text,
  chat_wallpaper text not null default 'none',
  wallpaper_dimming double precision not null default 0.20 check (wallpaper_dimming >= 0.0 and wallpaper_dimming <= 0.75),
  updated_at timestamptz not null default now()
);

alter table public.profile_theme_preferences enable row level security;

revoke all on public.profile_theme_preferences from anon;
grant select, insert, update on public.profile_theme_preferences to authenticated;

drop policy if exists "Own profile can read theme preference" on public.profile_theme_preferences;
create policy "Own profile can read theme preference"
  on public.profile_theme_preferences
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.couple_profiles cp
      where cp.user_id = (select auth.uid())
        and cp.profile_name = profile_theme_preferences.profile
    )
  );

drop policy if exists "Own profile can insert theme preference" on public.profile_theme_preferences;
create policy "Own profile can insert theme preference"
  on public.profile_theme_preferences
  for insert
  to authenticated
  with check (
    exists (
      select 1
      from public.couple_profiles cp
      where cp.user_id = (select auth.uid())
        and cp.profile_name = profile_theme_preferences.profile
    )
  );

drop policy if exists "Own profile can update theme preference" on public.profile_theme_preferences;
create policy "Own profile can update theme preference"
  on public.profile_theme_preferences
  for update
  to authenticated
  using (
    exists (
      select 1
      from public.couple_profiles cp
      where cp.user_id = (select auth.uid())
        and cp.profile_name = profile_theme_preferences.profile
    )
  )
  with check (
    exists (
      select 1
      from public.couple_profiles cp
      where cp.user_id = (select auth.uid())
        and cp.profile_name = profile_theme_preferences.profile
    )
  );

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'profile_theme_preferences'
  ) then
    alter publication supabase_realtime add table public.profile_theme_preferences;
  end if;
end $$;
