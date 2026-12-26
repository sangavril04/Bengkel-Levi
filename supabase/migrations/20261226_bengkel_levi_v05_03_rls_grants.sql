-- Bengkel Levi — Draft migration v0.5 RLS + grants (v2 tables)
-- TARGET: staging only. THIS FILE HAS NOT BEEN APPLIED.
-- Public writes go through SECURITY DEFINER RPCs. No direct client writes.
-- Internal outbox/contact tables are service_role only; staff history is via
-- the staff_phone_history_v2 RPC. waiting_list and staff_roles remain.
begin;

create or replace function public.is_staff()
returns boolean
language sql
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.staff_roles sr
    where sr.user_id = auth.uid()
  );
$$;

revoke all on function public.is_staff() from public, anon;
grant execute on function public.is_staff() to authenticated;

alter table public.customers_v2 enable row level security;
alter table public.vehicles_v2 enable row level security;
alter table public.bookings_v2 enable row level security;
alter table public.booking_events_v2 enable row level security;
alter table public.service_history_v2 enable row level security;
alter table public.booking_cancellations_v2 enable row level security;
alter table public.notification_outbox enable row level security;
alter table public.cancellation_contact_tasks enable row level security;

-- Staff read-only policies for operational tables. No insert/update/delete
-- policies for authenticated: writes must use SECURITY DEFINER RPCs.
drop policy if exists customers_v2_staff_select on public.customers_v2;
create policy customers_v2_staff_select
  on public.customers_v2 for select
  to authenticated
  using (public.is_staff());

drop policy if exists vehicles_v2_staff_select on public.vehicles_v2;
create policy vehicles_v2_staff_select
  on public.vehicles_v2 for select
  to authenticated
  using (public.is_staff());

drop policy if exists bookings_v2_staff_select on public.bookings_v2;
create policy bookings_v2_staff_select
  on public.bookings_v2 for select
  to authenticated
  using (public.is_staff());

drop policy if exists booking_events_v2_staff_select on public.booking_events_v2;
create policy booking_events_v2_staff_select
  on public.booking_events_v2 for select
  to authenticated
  using (public.is_staff());

drop policy if exists service_history_v2_staff_select on public.service_history_v2;
create policy service_history_v2_staff_select
  on public.service_history_v2 for select
  to authenticated
  using (public.is_staff());

drop policy if exists booking_cancellations_v2_staff_select on public.booking_cancellations_v2;
create policy booking_cancellations_v2_staff_select
  on public.booking_cancellations_v2 for select
  to authenticated
  using (public.is_staff());

-- notification_outbox and cancellation_contact_tasks are internal; no client
-- select policy. staff_phone_history_v2 and the retention RPC run as definer.

revoke all on public.customers_v2 from anon;
revoke all on public.vehicles_v2 from anon;
revoke all on public.bookings_v2 from anon;
revoke all on public.booking_events_v2 from anon;
revoke all on public.service_history_v2 from anon;
revoke all on public.booking_cancellations_v2 from anon;
revoke all on public.notification_outbox from anon;
revoke all on public.cancellation_contact_tasks from anon;

-- Cover the foreign key and the legacy waiting_list FK noted by the
-- performance advisor; the v2 outbox/tasks intentionally have no client policy.
create index if not exists cancellation_contact_tasks_cancellation_id_idx
  on public.cancellation_contact_tasks (cancellation_id);
create index if not exists waiting_list_converted_booking_id_idx
  on public.waiting_list (converted_booking_id);

revoke all on function public.block_customer_hard_delete_with_quota()
  from public, anon, authenticated;

grant select on public.customers_v2 to authenticated;
grant select on public.vehicles_v2 to authenticated;
grant select on public.bookings_v2 to authenticated;
grant select on public.booking_events_v2 to authenticated;
grant select on public.service_history_v2 to authenticated;
grant select on public.booking_cancellations_v2 to authenticated;

revoke insert, update, delete on public.customers_v2 from authenticated;
revoke insert, update, delete on public.vehicles_v2 from authenticated;
revoke insert, update, delete on public.bookings_v2 from authenticated;
revoke insert, update, delete on public.booking_events_v2 from authenticated;
revoke insert, update, delete on public.service_history_v2 from authenticated;
revoke insert, update, delete on public.booking_cancellations_v2 from authenticated;
revoke all on public.notification_outbox from authenticated;
revoke all on public.cancellation_contact_tasks from authenticated;

-- Service role/backend/cron retains full privileges.
grant all on public.customers_v2 to service_role;
grant all on public.vehicles_v2 to service_role;
grant all on public.bookings_v2 to service_role;
grant all on public.booking_events_v2 to service_role;
grant all on public.service_history_v2 to service_role;
grant all on public.booking_cancellations_v2 to service_role;
grant all on public.notification_outbox to service_role;
grant all on public.cancellation_contact_tasks to service_role;

commit;