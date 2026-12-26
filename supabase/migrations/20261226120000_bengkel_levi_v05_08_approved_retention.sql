-- Bengkel Levi — approved retention additions (staging)
-- Contact tasks: due +1 day (set by 04), expire after 7 days.
-- Customers with no service history: delete after 3 months only if no active
-- booking and no quota event for a date >= current_date.
-- waiting_list: delete 30 days after the requested date (or created_at if null).
-- notification_outbox pending: delete after 30 days.
-- Email sender is not implemented; outbox remains storage only.
begin;

alter table public.cancellation_contact_tasks
  drop constraint if exists cancellation_contact_tasks_status_check;
alter table public.cancellation_contact_tasks
  add constraint cancellation_contact_tasks_status_check
  check (status in ('open','done','skipped','expired'));

create or replace function public.expire_contact_tasks_v2()
returns integer
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_count integer;
begin
  update public.cancellation_contact_tasks
  set status = 'expired',
      completed_at = now()
  where status = 'open'
    and created_at < now() - interval '7 days';

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.purge_customers_no_history_v2()
returns integer
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_count integer;
begin
  delete from public.customers_v2 c
  where c.created_at < now() - interval '3 months'
    and not exists (
      select 1 from public.service_history_v2 sh
      where sh.customer_id = c.id
    )
    and not exists (
      select 1 from public.bookings_v2 b
      where b.customer_id = c.id
    )
    and not exists (
      select 1 from public.booking_events_v2 e
      where e.event_type = 'quota_consumed'
        and e.metadata->>'customer_id' = c.id::text
        and coalesce((e.metadata->>'service_date')::date, date '1900-01-01') >= current_date
    );

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.purge_waiting_list_v2()
returns integer
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_count integer;
begin
  delete from public.waiting_list
  where (preferred_date is not null
         and preferred_date < current_date - 30)
     or (preferred_date is null
         and created_at < now() - interval '30 days');

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.purge_outbox_pending_v2()
returns integer
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_count integer;
begin
  delete from public.notification_outbox
  where status = 'pending'
    and created_at < now() - interval '30 days';

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.purge_retention_v2()
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_outbox integer;
  v_cancellations integer;
  v_events integer;
  v_history integer;
  v_customers integer;
  v_contact integer;
  v_customers_no_history integer;
  v_waiting integer;
  v_outbox_pending integer;
begin
  delete from public.notification_outbox
  where status in ('sent','failed')
    and updated_at < now() - interval '30 days';
  get diagnostics v_outbox = row_count;

  delete from public.booking_cancellations_v2
  where canceled_at < now() - interval '3 months';
  get diagnostics v_cancellations = row_count;

  delete from public.booking_events_v2
  where created_at < now() - interval '2 years';
  get diagnostics v_events = row_count;

  v_contact := public.expire_contact_tasks_v2();

  v_customers_no_history := public.purge_customers_no_history_v2();

  v_waiting := public.purge_waiting_list_v2();

  v_outbox_pending := public.purge_outbox_pending_v2();

  drop table if exists pg_temp.retention_customers;
  create temp table retention_customers on commit drop as
  select c.id
  from public.customers_v2 c
  where exists (
    select 1 from public.service_history_v2 sh
    where sh.customer_id = c.id
  )
  and not exists (
    select 1 from public.service_history_v2 sh
    where sh.customer_id = c.id
      and sh.service_date >= now() - interval '2 years'
  )
  and not exists (
    select 1 from public.booking_events_v2 e
    where e.event_type = 'quota_consumed'
      and e.metadata->>'customer_id' = c.id::text
      and coalesce((e.metadata->>'service_date')::date, date '1900-01-01') >= current_date
  );

  delete from public.customers_v2 c
  using retention_customers r
  where c.id = r.id;
  get diagnostics v_customers = row_count;

  delete from public.service_history_v2 sh
  using retention_customers r
  where sh.customer_id = r.id;
  get diagnostics v_history = row_count;

  return jsonb_build_object(
    'notification_outbox_deleted', v_outbox,
    'cancellations_deleted', v_cancellations,
    'booking_events_deleted', v_events,
    'customers_deleted', v_customers,
    'service_history_deleted', v_history,
    'contact_tasks_expired', v_contact,
    'customers_no_history_deleted', v_customers_no_history,
    'waiting_list_deleted', v_waiting,
    'outbox_pending_deleted', v_outbox_pending
  );
end;
$$;

revoke all on function public.expire_contact_tasks_v2() from public, anon, authenticated;
grant execute on function public.expire_contact_tasks_v2() to service_role;

revoke all on function public.purge_customers_no_history_v2() from public, anon, authenticated;
grant execute on function public.purge_customers_no_history_v2() to service_role;

revoke all on function public.purge_waiting_list_v2() from public, anon, authenticated;
grant execute on function public.purge_waiting_list_v2() to service_role;

revoke all on function public.purge_outbox_pending_v2() from public, anon, authenticated;
grant execute on function public.purge_outbox_pending_v2() to service_role;

revoke all on function public.purge_retention_v2() from public, anon, authenticated;
grant execute on function public.purge_retention_v2() to service_role;

commit;