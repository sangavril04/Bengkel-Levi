-- Bengkel Levi — v0.5 validation fix (staging only)
-- The booking RPC/UI must accept only the four scheduled services and only
-- Monday-Saturday 08:00-17:00 Jakarta time. This trigger enforces the policy
-- on bookings_v2 insert/update, including direct RPC calls.
begin;

create or replace function public.validate_booking_v2()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_local time;
begin
  if new.service not in (
    'Perawatan & Servis Berkala',
    'Perbaikan Mesin & Transmisi',
    'Sistem Kelistrikan',
    'Ganti Oli & Pelumas'
  ) then
    raise exception 'Layanan tidak valid' using errcode = '22023';
  end if;

  if new.service_date < (now() at time zone 'Asia/Jakarta')::date
    or new.service_date > (now() at time zone 'Asia/Jakarta')::date + 90 then
    raise exception 'Tanggal servis tidak valid' using errcode = '22023';
  end if;

  if extract(isodow from new.service_date) > 6 then
    raise exception 'Layanan hanya Senin-Sabtu' using errcode = '22023';
  end if;

  if new.scheduled_at is null then
    raise exception 'Jam layanan wajib' using errcode = '22023';
  end if;

  v_local := new.scheduled_at at time zone 'Asia/Jakarta';
  if v_local::time < time '08:00' or v_local::time > time '17:00' then
    raise exception 'Jam layanan hanya 08.00-17.00' using errcode = '22023';
  end if;

  return new;
end;
$$;

drop trigger if exists bookings_v2_validate on public.bookings_v2;
create trigger bookings_v2_validate
  before insert or update on public.bookings_v2
  for each row execute function public.validate_booking_v2();

commit;