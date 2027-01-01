-- Migration 020: Rich iMessage x WhatsApp Chat Metadata (Read Receipts, Replies, Reactions, Pin, Star, Soft Delete, Voice Notes, Documents, Events)

alter table public.chat_messages
  add column if not exists message_kind text not null default 'text' check (message_kind in ('text', 'voice', 'document', 'event', 'card')),
  add column if not exists delivered_at timestamptz default now(),
  add column if not exists read_at timestamptz,
  add column if not exists reply_to_id uuid,
  add column if not exists reply_preview_sender text,
  add column if not exists reply_preview_body text,
  add column if not exists reactions jsonb not null default '{}'::jsonb,
  add column if not exists is_pinned boolean not null default false,
  add column if not exists pinned_at timestamptz,
  add column if not exists starred_by text[] not null default '{}',
  add column if not exists deleted_for text[] not null default '{}',
  add column if not exists deleted_for_everyone boolean not null default false,
  add column if not exists attachment_path text,
  add column if not exists attachment_name text,
  add column if not exists attachment_mime text,
  add column if not exists attachment_size int,
  add column if not exists attachment_duration double precision,
  add column if not exists event_json jsonb;

create index if not exists idx_chat_messages_pinned
  on public.chat_messages (thread_id, is_pinned, pinned_at desc)
  where is_pinned = true;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'chat_messages' and policyname = 'chat_messages_update'
  ) then
    create policy chat_messages_update
      on public.chat_messages for update to authenticated
      using ((select public.is_couple_member()))
      with check ((select public.is_couple_member()));
  end if;
end;
$$;

grant update on public.chat_messages to authenticated;

-- Private storage bucket for Voice Notes & Chat Documents (GIPHY & ordinary photos stay 0-KB!)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'chat-attachments',
  'chat-attachments',
  false,
  20971520,
  array[
    'audio/mp4', 'audio/m4a', 'audio/x-m4a', 'audio/aac', 'audio/mpeg',
    'application/pdf', 'text/plain', 'application/zip',
    'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/octet-stream'
  ]
)
on conflict (id) do update
set public = false,
    file_size_limit = 20971520;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='chat_attachments_select') then
    create policy chat_attachments_select on storage.objects for select to authenticated using (bucket_id = 'chat-attachments' and (select public.is_couple_member()));
  end if;
  if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='chat_attachments_insert') then
    create policy chat_attachments_insert on storage.objects for insert to authenticated with check (bucket_id = 'chat-attachments' and (select public.is_couple_member()));
  end if;
  if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='chat_attachments_update') then
    create policy chat_attachments_update on storage.objects for update to authenticated using (bucket_id = 'chat-attachments' and (select public.is_couple_member())) with check (bucket_id = 'chat-attachments' and (select public.is_couple_member()));
  end if;
  if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='chat_attachments_delete') then
    create policy chat_attachments_delete on storage.objects for delete to authenticated using (bucket_id = 'chat-attachments' and (select public.is_couple_member()));
  end if;
end;
$$;
