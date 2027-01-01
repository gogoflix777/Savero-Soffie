-- Migration 019: Mimo OS Foundation (Chat, Nicknames, Find My Live, Known Places, Gallery Memories, Hermes Core Memory, Work Shifts, Reminders)

-- 1. Chat Messages (Text & Rich Cards ONLY — GIPHY & ephemeral chat photos are NEVER stored here!)
create table if not exists public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id text not null check (thread_id in ('couple', 'mimo_savero', 'mimo_soffie')),
  sender_role text not null check (sender_role in ('Savero', 'Soffie', 'Mimo')),
  body text not null default '' check (char_length(body) <= 4000),
  thought_summary text,
  card_json jsonb,
  created_at timestamptz not null default now(),
  tsv tsvector generated always as (to_tsvector('simple', coalesce(body, ''))) stored
);

create index if not exists idx_chat_messages_thread_created
  on public.chat_messages (thread_id, created_at desc);

create index if not exists idx_chat_messages_tsv
  on public.chat_messages using gin (tsv);

alter table public.chat_messages enable row level security;

drop policy if exists "Couple members can read chat messages" on public.chat_messages;
create policy "Couple members can read chat messages"
  on public.chat_messages for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can insert chat messages" on public.chat_messages;
create policy "Couple members can insert chat messages"
  on public.chat_messages for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can delete chat messages" on public.chat_messages;
create policy "Couple members can delete chat messages"
  on public.chat_messages for delete to authenticated
  using ((select public.is_couple_member()));

grant select, insert, delete on public.chat_messages to authenticated;

-- 2. Custom Partner Nicknames (each person can rename their partner freely)
create table if not exists public.partner_nicknames (
  owner_profile text primary key check (owner_profile in ('Savero', 'Soffie')),
  partner_display_name text not null check (char_length(trim(partner_display_name)) between 1 and 40),
  updated_at timestamptz not null default now()
);

alter table public.partner_nicknames enable row level security;

drop policy if exists "Couple members can read nicknames" on public.partner_nicknames;
create policy "Couple members can read nicknames"
  on public.partner_nicknames for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can upsert nicknames" on public.partner_nicknames;
create policy "Couple members can upsert nicknames"
  on public.partner_nicknames for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can update nicknames" on public.partner_nicknames;
create policy "Couple members can update nicknames"
  on public.partner_nicknames for update to authenticated
  using ((select public.is_couple_member()))
  with check ((select public.is_couple_member()));

grant select, insert, update on public.partner_nicknames to authenticated;

-- 3. Live Locations (Find My Live + OTW Destination Tracking)
create table if not exists public.live_locations (
  profile text primary key check (profile in ('Savero', 'Soffie')),
  lat double precision not null,
  lng double precision not null,
  course double precision not null default -1,
  speed_mps double precision not null default 0,
  battery_pct int not null default 100 check (battery_pct between 0 and 100),
  is_charging boolean not null default false,
  is_moving_vehicle boolean not null default false,
  ghost_mode boolean not null default false,
  area_label text,
  destination_label text,
  eta_minutes int,
  updated_at timestamptz not null default now()
);

alter table public.live_locations enable row level security;

drop policy if exists "Couple members can read live locations" on public.live_locations;
create policy "Couple members can read live locations"
  on public.live_locations for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can insert live locations" on public.live_locations;
create policy "Couple members can insert live locations"
  on public.live_locations for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can update live locations" on public.live_locations;
create policy "Couple members can update live locations"
  on public.live_locations for update to authenticated
  using ((select public.is_couple_member()))
  with check ((select public.is_couple_member()));

grant select, insert, update on public.live_locations to authenticated;

-- 4. Known Places (Kos Soffie, Kos Savero, Rumah, RS/Tempat Kerja, Kampus)
create table if not exists public.known_places (
  id uuid primary key default gen_random_uuid(),
  owner_scope text not null check (owner_scope in ('Savero', 'Soffie', 'Berdua')),
  label text not null check (char_length(trim(label)) between 1 and 80),
  aliases text[] not null default '{}',
  lat double precision not null,
  lng double precision not null,
  radius_m int not null default 100 check (radius_m between 30 and 1000),
  created_at timestamptz not null default now()
);

create index if not exists idx_known_places_scope on public.known_places (owner_scope);

alter table public.known_places enable row level security;

drop policy if exists "Couple members can read known places" on public.known_places;
create policy "Couple members can read known places"
  on public.known_places for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can insert known places" on public.known_places;
create policy "Couple members can insert known places"
  on public.known_places for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can update known places" on public.known_places;
create policy "Couple members can update known places"
  on public.known_places for update to authenticated
  using ((select public.is_couple_member()))
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can delete known places" on public.known_places;
create policy "Couple members can delete known places"
  on public.known_places for delete to authenticated
  using ((select public.is_couple_member()));

grant select, insert, update, delete on public.known_places to authenticated;

-- 5. Couple Gallery Memories (ONLY photos explicitly promoted via Hold -> Simpan sebagai Memori)
create table if not exists public.couple_gallery_memories (
  id uuid primary key default gen_random_uuid(),
  photo_path text not null,
  caption text not null default '',
  location_label text,
  saved_by text not null check (saved_by in ('Savero', 'Soffie')),
  created_at timestamptz not null default now()
);

create index if not exists idx_couple_gallery_memories_created
  on public.couple_gallery_memories (created_at desc);

alter table public.couple_gallery_memories enable row level security;

drop policy if exists "Couple members can read gallery memories" on public.couple_gallery_memories;
create policy "Couple members can read gallery memories"
  on public.couple_gallery_memories for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can insert gallery memories" on public.couple_gallery_memories;
create policy "Couple members can insert gallery memories"
  on public.couple_gallery_memories for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can delete gallery memories" on public.couple_gallery_memories;
create policy "Couple members can delete gallery memories"
  on public.couple_gallery_memories for delete to authenticated
  using ((select public.is_couple_member()));

grant select, insert, delete on public.couple_gallery_memories to authenticated;

-- 6. Hermes-style Capped Core Memory & Dreaming State (~350 tokens max)
create table if not exists public.couple_memory_core (
  id text primary key default 'main' check (id = 'main'),
  frozen_core_md text not null default '' check (char_length(frozen_core_md) <= 1800),
  active_facts_json jsonb not null default '[]'::jsonb,
  last_dream_at timestamptz,
  last_dream_summary text,
  updated_at timestamptz not null default now()
);

alter table public.couple_memory_core enable row level security;

drop policy if exists "Couple members can read core memory" on public.couple_memory_core;
create policy "Couple members can read core memory"
  on public.couple_memory_core for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can update core memory" on public.couple_memory_core;
create policy "Couple members can update core memory"
  on public.couple_memory_core for update to authenticated
  using ((select public.is_couple_member()))
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can insert core memory" on public.couple_memory_core;
create policy "Couple members can insert core memory"
  on public.couple_memory_core for insert to authenticated
  with check ((select public.is_couple_member()));

grant select, insert, update on public.couple_memory_core to authenticated;

insert into public.couple_memory_core (id, frozen_core_md, last_dream_summary)
values (
  'main',
  E'- Savero (Hukum UNNES, Semarang) dan Soffie (Keperawatan UNDIP, Semarang) adalah pasangan yang mulai bersama 26 Agu 2026 (pertemuan pertama 24 Mar 2026 di Mie Gacoan).\n- Soffie bekerja dengan jadwal shift berubah-ubah (pagi/siang/malam/lepas jaga/libur) dan suka matcha hangat.\n- Savero suka kopi dan jalan sore / bioskop di Semarang.\n- Prioritaskan bahasa hangat, natural, tidak kaku, dan hormati waktu istirahat Soffie setelah shift malam.',
  'Memori inti awal siap. Siklus Dreaming otomatis berjalan tiap 03:00 WIB.'
)
on conflict (id) do nothing;

-- 7. Work Shifts (Soffie variable shifts + Savero schedule)
create table if not exists public.work_shifts (
  id uuid primary key default gen_random_uuid(),
  profile text not null check (profile in ('Savero', 'Soffie')),
  shift_date date not null,
  shift_code text not null check (shift_code in ('pagi', 'siang', 'malam', 'lepas_jaga', 'libur', 'lainnya')),
  start_time text,
  end_time text,
  rest_until text,
  notes text,
  source text not null default 'manual',
  created_at timestamptz not null default now(),
  unique (profile, shift_date)
);

create index if not exists idx_work_shifts_profile_date
  on public.work_shifts (profile, shift_date asc);

alter table public.work_shifts enable row level security;

drop policy if exists "Couple members can read work shifts" on public.work_shifts;
create policy "Couple members can read work shifts"
  on public.work_shifts for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can insert work shifts" on public.work_shifts;
create policy "Couple members can insert work shifts"
  on public.work_shifts for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can update work shifts" on public.work_shifts;
create policy "Couple members can update work shifts"
  on public.work_shifts for update to authenticated
  using ((select public.is_couple_member()))
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can delete work shifts" on public.work_shifts;
create policy "Couple members can delete work shifts"
  on public.work_shifts for delete to authenticated
  using ((select public.is_couple_member()));

grant select, insert, update, delete on public.work_shifts to authenticated;

-- 8. Couple Reminders (Synced to iOS UNUserNotificationCenter)
create table if not exists public.couple_reminders (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(trim(title)) between 1 and 200),
  fire_at timestamptz not null,
  target_profile text not null default 'Berdua' check (target_profile in ('Savero', 'Soffie', 'Berdua')),
  repeat_rule text not null default 'once' check (repeat_rule in ('once', 'daily', 'weekly')),
  created_by text not null default 'Mimo',
  is_done boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_couple_reminders_fire_at
  on public.couple_reminders (is_done, fire_at asc);

alter table public.couple_reminders enable row level security;

drop policy if exists "Couple members can read reminders" on public.couple_reminders;
create policy "Couple members can read reminders"
  on public.couple_reminders for select to authenticated
  using ((select public.is_couple_member()));

drop policy if exists "Couple members can insert reminders" on public.couple_reminders;
create policy "Couple members can insert reminders"
  on public.couple_reminders for insert to authenticated
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can update reminders" on public.couple_reminders;
create policy "Couple members can update reminders"
  on public.couple_reminders for update to authenticated
  using ((select public.is_couple_member()))
  with check ((select public.is_couple_member()));

drop policy if exists "Couple members can delete reminders" on public.couple_reminders;
create policy "Couple members can delete reminders"
  on public.couple_reminders for delete to authenticated
  using ((select public.is_couple_member()));

grant select, insert, update, delete on public.couple_reminders to authenticated;

-- 9. Private Storage Bucket for Promoted Chat Memories (Hold -> Simpan sebagai Memori)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'couple-memories',
  'couple-memories',
  false,
  8388608,
  array['image/webp', 'image/png', 'image/jpeg']
)
on conflict (id) do update
set public = false,
    file_size_limit = 8388608,
    allowed_mime_types = array['image/webp', 'image/png', 'image/jpeg'];

drop policy if exists "Couple members read couple-memories" on storage.objects;
create policy "Couple members read couple-memories"
  on storage.objects for select to authenticated
  using (bucket_id = 'couple-memories' and (select public.is_couple_member()));

drop policy if exists "Couple members insert couple-memories" on storage.objects;
create policy "Couple members insert couple-memories"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'couple-memories' and (select public.is_couple_member()));

drop policy if exists "Couple members update couple-memories" on storage.objects;
create policy "Couple members update couple-memories"
  on storage.objects for update to authenticated
  using (bucket_id = 'couple-memories' and (select public.is_couple_member()))
  with check (bucket_id = 'couple-memories' and (select public.is_couple_member()));

drop policy if exists "Couple members delete couple-memories" on storage.objects;
create policy "Couple members delete couple-memories"
  on storage.objects for delete to authenticated
  using (bucket_id = 'couple-memories' and (select public.is_couple_member()));

-- 10. Enable REPLICA IDENTITY FULL + Realtime Publication
alter table public.chat_messages replica identity full;
alter table public.partner_nicknames replica identity full;
alter table public.live_locations replica identity full;
alter table public.known_places replica identity full;
alter table public.couple_gallery_memories replica identity full;
alter table public.couple_memory_core replica identity full;
alter table public.work_shifts replica identity full;
alter table public.couple_reminders replica identity full;

do $$
declare
  tbl text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach tbl in array array[
      'chat_messages',
      'partner_nicknames',
      'live_locations',
      'known_places',
      'couple_gallery_memories',
      'couple_memory_core',
      'work_shifts',
      'couple_reminders'
    ] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = tbl
      ) then
        execute format('alter publication supabase_realtime add table public.%I', tbl);
      end if;
    end loop;
  end if;
end;
$$;
