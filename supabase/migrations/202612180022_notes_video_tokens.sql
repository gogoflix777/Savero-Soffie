-- Migration 022: Video & Video Note Chat Messages, Instagram-Style Couple Notes (+ Music), and Mimo Token Usage Monitor

alter table public.chat_messages
  drop constraint if exists chat_messages_message_kind_check;

alter table public.chat_messages
  add constraint chat_messages_message_kind_check
  check (message_kind in ('text', 'voice', 'document', 'event', 'card', 'poll', 'video', 'video_note'));

update storage.buckets
set file_size_limit = 41943040,
    allowed_mime_types = array[
      'audio/mp4', 'audio/m4a', 'audio/x-m4a', 'audio/aac', 'audio/mpeg',
      'video/mp4', 'video/quicktime', 'video/m4v',
      'application/pdf', 'text/plain', 'application/zip',
      'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'application/octet-stream'
    ]
where id = 'chat-attachments';

-- Instagram-Style 24h Couple Notes (+ Optional Shared Music Track)
create table if not exists public.couple_notes (
  profile text primary key check (profile in ('Savero', 'Soffie')),
  note_text text not null default '' check (char_length(note_text) <= 80),
  music_title text,
  music_artist text,
  music_artwork_url text,
  music_preview_url text,
  expires_at timestamptz not null default (now() + interval '24 hours'),
  updated_at timestamptz not null default now()
);

alter table public.couple_notes enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='couple_notes' and policyname='couple_notes_all') then
    create policy couple_notes_all
      on public.couple_notes for all to authenticated
      using ((select public.is_couple_member()))
      with check ((select public.is_couple_member()));
  end if;
end;
$$;

grant select, insert, update, delete on public.couple_notes to authenticated;

-- Mimo Daily Token Usage & Quota Monitor
create table if not exists public.mimo_token_usage (
  usage_date text primary key,
  input_tokens int not null default 0,
  output_tokens int not null default 0,
  cached_tokens int not null default 0,
  daily_limit int not null default 250000,
  requests_count int not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.mimo_token_usage enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='mimo_token_usage' and policyname='mimo_token_usage_all') then
    create policy mimo_token_usage_all
      on public.mimo_token_usage for all to authenticated
      using ((select public.is_couple_member()))
      with check ((select public.is_couple_member()));
  end if;
end;
$$;

grant select, insert, update on public.mimo_token_usage to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'couple_notes'
  ) then
    alter publication supabase_realtime add table public.couple_notes;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'mimo_token_usage'
  ) then
    alter publication supabase_realtime add table public.mimo_token_usage;
  end if;
end;
$$;
