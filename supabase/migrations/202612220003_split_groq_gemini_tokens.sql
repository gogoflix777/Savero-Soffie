-- Migration: Split real daily AI token tracking between GroqCloud (private) and Gemini (public search/music)
-- Keeps legacy combined columns in sync for backward compatibility with older app builds.

alter table public.mimo_token_usage
  add column if not exists groq_input_tokens int not null default 0,
  add column if not exists groq_output_tokens int not null default 0,
  add column if not exists groq_cached_tokens int not null default 0,
  add column if not exists groq_requests_count int not null default 0,
  add column if not exists groq_daily_limit int not null default 200000,
  add column if not exists gemini_input_tokens int not null default 0,
  add column if not exists gemini_output_tokens int not null default 0,
  add column if not exists gemini_cached_tokens int not null default 0,
  add column if not exists gemini_requests_count int not null default 0,
  add column if not exists gemini_daily_limit int not null default 250000;

-- Atomic per-provider daily token increment RPC (SECURITY INVOKER, honors RLS on mimo_token_usage)
create or replace function public.increment_provider_token_usage(
  p_usage_date text,
  p_provider text,
  p_input int,
  p_output int,
  p_cached int default 0
)
returns public.mimo_token_usage
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_provider text := lower(coalesce(p_provider, 'groq'));
  v_in int := greatest(0, coalesce(p_input, 0));
  v_out int := greatest(0, coalesce(p_output, 0));
  v_cached int := greatest(0, coalesce(p_cached, 0));
  v_is_groq boolean;
  v_is_gemini boolean;
  result_row public.mimo_token_usage;
begin
  if auth.uid() is not null and not (select public.is_couple_member()) then
    raise exception 'Akses akun pasangan diperlukan.';
  end if;

  if v_provider not in ('groq', 'gemini') then
    raise exception 'Provider AI tidak valid: %', p_provider;
  end if;

  v_is_groq := (v_provider = 'groq');
  v_is_gemini := (v_provider = 'gemini');

  insert into public.mimo_token_usage (
    usage_date,
    input_tokens,
    output_tokens,
    cached_tokens,
    daily_limit,
    requests_count,
    groq_input_tokens,
    groq_output_tokens,
    groq_cached_tokens,
    groq_requests_count,
    groq_daily_limit,
    gemini_input_tokens,
    gemini_output_tokens,
    gemini_cached_tokens,
    gemini_requests_count,
    gemini_daily_limit,
    updated_at
  )
  values (
    p_usage_date,
    v_in,
    v_out,
    v_cached,
    450000,
    1,
    case when v_is_groq then v_in else 0 end,
    case when v_is_groq then v_out else 0 end,
    case when v_is_groq then v_cached else 0 end,
    case when v_is_groq then 1 else 0 end,
    200000,
    case when v_is_gemini then v_in else 0 end,
    case when v_is_gemini then v_out else 0 end,
    case when v_is_gemini then v_cached else 0 end,
    case when v_is_gemini then 1 else 0 end,
    250000,
    now()
  )
  on conflict (usage_date) do update
  set input_tokens = public.mimo_token_usage.input_tokens + v_in,
      output_tokens = public.mimo_token_usage.output_tokens + v_out,
      cached_tokens = public.mimo_token_usage.cached_tokens + v_cached,
      requests_count = public.mimo_token_usage.requests_count + 1,
      groq_input_tokens = public.mimo_token_usage.groq_input_tokens + case when v_is_groq then v_in else 0 end,
      groq_output_tokens = public.mimo_token_usage.groq_output_tokens + case when v_is_groq then v_out else 0 end,
      groq_cached_tokens = public.mimo_token_usage.groq_cached_tokens + case when v_is_groq then v_cached else 0 end,
      groq_requests_count = public.mimo_token_usage.groq_requests_count + case when v_is_groq then 1 else 0 end,
      gemini_input_tokens = public.mimo_token_usage.gemini_input_tokens + case when v_is_gemini then v_in else 0 end,
      gemini_output_tokens = public.mimo_token_usage.gemini_output_tokens + case when v_is_gemini then v_out else 0 end,
      gemini_cached_tokens = public.mimo_token_usage.gemini_cached_tokens + case when v_is_gemini then v_cached else 0 end,
      gemini_requests_count = public.mimo_token_usage.gemini_requests_count + case when v_is_gemini then 1 else 0 end,
      updated_at = now()
  returning * into result_row;

  return result_row;
end;
$$;

revoke all on function public.increment_provider_token_usage(text, text, int, int, int) from public, anon;
grant execute on function public.increment_provider_token_usage(text, text, int, int, int) to authenticated;

-- Route legacy 4-arg RPC into groq provider cleanly so zero calls ever get dropped
create or replace function public.increment_mimo_token_usage(
  p_usage_date text,
  p_input int,
  p_output int,
  p_cached int
)
returns public.mimo_token_usage
language sql
security invoker
set search_path = public
as $$
  select public.increment_provider_token_usage(p_usage_date, 'groq', p_input, p_output, p_cached);
$$;

revoke all on function public.increment_mimo_token_usage(text, int, int, int) from public, anon;
grant execute on function public.increment_mimo_token_usage(text, int, int, int) to authenticated;
