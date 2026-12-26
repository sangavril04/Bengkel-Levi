-- Bengkel Levi — staging: rate limit + revoke anon create RPC (PREPARE / NOT APPLIED)
-- Apply only after supabase/functions/create-booking is deployed and verified.
-- Production SQL must be adapted separately; do not run here.
-- Rate limit: 3 per 10 minutes and 10 per 24 hours per IP (SHA-256 hash).
-- Retention: hashed IP rows expire after 1 day; delete rows with expires_at < now().
begin;

create table if not exists public.booking_rate_limits (
  id bigint generated always as identity primary key,
  ip_hash text not null,
  window_start timestamptz not null,
  window_seconds integer not null,
  attempts integer not null default 1,
  expires_at timestamptz not null default now() + interval '1 day',
  unique (ip_hash, window_start, window_seconds)
);

create or replace function public.increment_booking_rate_limit(
  p_ip_hash text,
  p_window_seconds integer,
  p_window_start timestamptz
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_attempts integer;
begin
  insert into public.booking_rate_limits (ip_hash, window_start, window_seconds, attempts)
  values (p_ip_hash, p_window_start, p_window_seconds, 1)
  on conflict (ip_hash, window_start, window_seconds)
  do update set attempts = public.booking_rate_limits.attempts + 1
  returning attempts into v_attempts;

  if p_window_seconds = 600 and v_attempts > 3 then
    return false;
  end if;
  if p_window_seconds = 86400 and v_attempts > 10 then
    return false;
  end if;
  return true;
end;
$$;

create or replace function public.cleanup_booking_rate_limits()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted integer;
begin
  delete from public.booking_rate_limits
  where expires_at < now();
  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

revoke all on table public.booking_rate_limits from anon, authenticated;
revoke execute on function public.increment_booking_rate_limit(text, integer, timestamptz) from anon, authenticated;
revoke execute on function public.cleanup_booking_rate_limits() from anon, authenticated;
revoke execute on function public.create_booking_v2(jsonb) from public, anon, authenticated;

alter table public.booking_rate_limits enable row level security;
grant all on table public.booking_rate_limits to service_role;
grant execute on function public.increment_booking_rate_limit(text, integer, timestamptz) to service_role;
grant execute on function public.cleanup_booking_rate_limits() to service_role;

select cron.schedule(
  'cleanup_booking_rate_limits',
  '* * * * *',
  $$select public.cleanup_booking_rate_limits();$$
);

alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;

commit;
grant execute on function public.create_booking_v2(jsonb) to service_role;
