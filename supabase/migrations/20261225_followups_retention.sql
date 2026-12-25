alter table public.bookings add column if not exists admin_alert_30_at timestamptz;

create or replace function public.run_admin_followups()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_30 int := 0;
  v_60 int := 0;
begin
  update public.bookings
  set admin_alert_30_at = now()
  where status in ('menunggu','belum_dikonfirmasi')
    and admin_alert_30_at is null
    and created_at <= now() - interval '30 minutes';
  get diagnostics v_30 = row_count;

  update public.bookings
  set follow_up_admin_at = now()
  where status in ('menunggu','belum_dikonfirmasi')
    and follow_up_admin_at is null
    and created_at <= now() - interval '1 hour';
  get diagnostics v_60 = row_count;

  return v_30 + v_60;
end;
$$;

create or replace function public.purge_old_bookings()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_count int := 0;
begin
  delete from public.bookings
  where created_at < now() - interval '1 month';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

select cron.schedule('bengkel-admin-followups', '*/5 * * * *', 'select public.run_admin_followups()');
select cron.schedule('bengkel-purge-old-bookings', '0 19 * * *', 'select public.purge_old_bookings()');