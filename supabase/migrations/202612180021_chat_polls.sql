-- Migration 021: Interactive Chat Polls (Question, Multi-Option, Multiple Answers, Real-Time Votes)

alter table public.chat_messages
  add column if not exists poll_json jsonb;

alter table public.chat_messages
  drop constraint if exists chat_messages_message_kind_check;

alter table public.chat_messages
  add constraint chat_messages_message_kind_check
  check (message_kind in ('text', 'voice', 'document', 'event', 'card', 'poll'));
