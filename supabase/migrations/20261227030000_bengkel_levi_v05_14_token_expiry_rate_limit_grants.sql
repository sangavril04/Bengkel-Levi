create or replace function public.set_booking_token_expiry_v2()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  new.token_expires_at := ((new.service_date + 8)::timestamp at time zone 'Asia/Jakarta');
  return new;
end $$;
revoke all on function public.set_booking_token_expiry_v2() from public, anon, authenticated;

drop trigger if exists bookings_v2_token_expiry on public.bookings_v2;
create trigger bookings_v2_token_expiry
  before insert or update of token_hash, token_expires_at, service_date on public.bookings_v2
  for each row execute function public.set_booking_token_expiry_v2();

update public.bookings_v2 set token_expires_at = token_expires_at
where service_date >= (now() at time zone 'Asia/Jakarta')::date;

revoke all on function public.increment_booking_rate_limit(text, integer, timestamptz) from public, anon, authenticated;
grant execute on function public.increment_booking_rate_limit(text, integer, timestamptz) to service_role;
revoke all on function public.cleanup_booking_rate_limits() from public, anon, authenticated;
grant execute on function public.cleanup_booking_rate_limits() to service_role;
