-- Bengkel Levi — Draft migration v0.5 core schema (expand/contract, v2 tables)
-- TARGET: staging only. THIS FILE HAS NOT BEEN APPLIED.
-- Does not rename or drop the live public.bookings table.
-- No backfill and no bookings_legacy_20261226 in this draft.
--
-- 8 core v2 tables:
--   customers_v2, vehicles_v2, bookings_v2, booking_events_v2,
--   service_history_v2, booking_cancellations_v2, notification_outbox,
--   cancellation_contact_tasks.
-- Retained old tables: waiting_list, staff_roles.
-- No booking_terminal_v2 and no booking_history_v2. Terminal state lives in
-- booking_cancellations_v2 (cancelled/no_show) or service_history_v2 (completed),
-- each carrying the idempotency key and token hash for retries/status lookups.
-- Final names after transition: drop the _v2 suffix during contract.

begin;

create extension if not exists pgcrypto;

create table public.customers_v2 (
  id uuid primary key default gen_random_uuid(),
  full_name text not null check (char_length(full_name) between 2 and 120),
  phone_raw text not null,
  phone_normalized text not null check (char_length(phone_normalized) between 8 and 20),
  -- No soft delete: status is active only. Retention deletes permanently.
  status text not null default 'active' check (status = 'active'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index customers_v2_phone_idx on public.customers_v2 (phone_normalized);

create table public.vehicles_v2 (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers_v2(id) on delete cascade,
  make text not null check (char_length(make) between 1 and 60),
  model text not null check (char_length(model) between 1 and 60),
  year integer not null check (year between 1950 and extract(year from now())::int + 1),
  plate_normalized text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index vehicles_v2_customer_idx on public.vehicles_v2 (customer_id);

create table public.bookings_v2 (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers_v2(id) on delete restrict,
  vehicle_id uuid references public.vehicles_v2(id) on delete restrict,
  service text not null,
  booking_status text not null default 'pending'
    check (booking_status in ('pending','confirmed')),
  phone_snapshot text,
  service_date date not null,
  scheduled_at timestamptz,
  notes text,
  source text not null default 'form',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  idempotency_key_hash text not null unique,
  token_hash text,
  token_expires_at timestamptz
);

create index bookings_v2_customer_idx on public.bookings_v2 (customer_id);
create index bookings_v2_vehicle_idx on public.bookings_v2 (vehicle_id);
create index bookings_v2_status_idx on public.bookings_v2 (booking_status);
create index bookings_v2_service_date_idx on public.bookings_v2 (service_date);

create table public.booking_events_v2 (
  id bigint generated always as identity primary key,
  booking_id uuid not null,
  event_type text not null,
  actor_type text not null default 'system',
  metadata jsonb not null default '{}',
  created_at timestamptz not null default now()
);

create index booking_events_v2_booking_idx on public.booking_events_v2 (booking_id, created_at desc);
create index booking_events_v2_type_idx on public.booking_events_v2 (event_type, created_at desc);
-- (no separate quota index: identical to type index; advisory duplicate_index)

create table public.service_history_v2 (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null,
  customer_id uuid not null references public.customers_v2(id) on delete cascade,
  vehicle_id uuid,
  service_date date not null,
  service_type text not null,
  description text,
  odometer integer check (odometer >= 0),
  cost numeric(12,2) check (cost >= 0),
  idempotency_key_hash text not null,
  token_hash text not null,
  created_at timestamptz not null default now()
);

create index service_history_v2_booking_idx on public.service_history_v2 (booking_id);
create index service_history_v2_customer_date_idx on public.service_history_v2 (customer_id, service_date desc);
create unique index service_history_v2_idem_uidx on public.service_history_v2 (idempotency_key_hash);

create table public.booking_cancellations_v2 (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null,
  customer_id uuid not null,
  service_date date not null,
  canceled_at timestamptz not null default now(),
  canceled_by_type text not null
    check (canceled_by_type in ('customer','staff','system')),
  reason_code text not null,
  outcome text not null check (outcome in ('cancelled','no_show')),
  idempotency_key_hash text not null,
  token_hash text not null,
  created_at timestamptz not null default now()
);

create unique index booking_cancellations_v2_booking_uidx
  on public.booking_cancellations_v2 (booking_id);
create unique index booking_cancellations_v2_idem_uidx
  on public.booking_cancellations_v2 (idempotency_key_hash);
create index booking_cancellations_v2_customer_idx
  on public.booking_cancellations_v2 (customer_id);
create index booking_cancellations_v2_canceled_at_idx
  on public.booking_cancellations_v2 (canceled_at);

create table public.notification_outbox (
  id bigint generated always as identity primary key,
  channel text not null check (channel in ('sms','email','wa')),
  recipient text not null,
  payload jsonb not null default '{}',
  status text not null default 'pending'
    check (status in ('pending','sent','failed')),
  attempts integer not null default 0 check (attempts >= 0),
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index notification_outbox_status_idx on public.notification_outbox (status, updated_at desc);
create index notification_outbox_recipient_idx on public.notification_outbox (recipient);

create table public.cancellation_contact_tasks (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null,
  customer_id uuid not null,
  cancellation_id uuid not null references public.booking_cancellations_v2(id) on delete cascade,
  channel text not null check (channel in ('sms','wa','email')),
  status text not null default 'open' check (status in ('open','done','skipped')),
  due_at timestamptz not null default now(),
  completed_at timestamptz,
  created_at timestamptz not null default now()
);

create index cancellation_contact_tasks_booking_idx
  on public.cancellation_contact_tasks (booking_id);
create index cancellation_contact_tasks_customer_idx
  on public.cancellation_contact_tasks (customer_id);
create index cancellation_contact_tasks_status_idx
  on public.cancellation_contact_tasks (status, due_at);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists customers_v2_set_updated_at on public.customers_v2;
create trigger customers_v2_set_updated_at
  before update on public.customers_v2
  for each row execute function public.set_updated_at();

drop trigger if exists vehicles_v2_set_updated_at on public.vehicles_v2;
create trigger vehicles_v2_set_updated_at
  before update on public.vehicles_v2
  for each row execute function public.set_updated_at();

drop trigger if exists bookings_v2_set_updated_at on public.bookings_v2;
create trigger bookings_v2_set_updated_at
  before update on public.bookings_v2
  for each row execute function public.set_updated_at();

drop trigger if exists notification_outbox_set_updated_at on public.notification_outbox;
create trigger notification_outbox_set_updated_at
  before update on public.notification_outbox
  for each row execute function public.set_updated_at();

-- Hard-delete guard: a customer may be permanently deleted only when it has
-- no quota_consumed event for service_date >= current date. Old quota events
-- are allowed; the retention job removes them after 2 years. This replaces
-- the old soft-delete path.
create or replace function public.block_customer_hard_delete_with_quota()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if exists (
    select 1
    from public.booking_events_v2 e
    where e.event_type = 'quota_consumed'
      and e.metadata->>'customer_id' = old.id::text
      and coalesce((e.metadata->>'service_date')::date, date '1900-01-01') >= current_date
  ) then
    raise exception 'Customer masih punya kuota untuk tanggal >= hari ini; tunggu masa simpan'
      using errcode = '23503';
  end if;
  return old;
end;
$$;

drop trigger if exists customers_v2_block_hard_delete on public.customers_v2;
create trigger customers_v2_block_hard_delete
  before delete on public.customers_v2
  for each row execute function public.block_customer_hard_delete_with_quota();

commit;