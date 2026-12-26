create table if not exists public.bookings (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  customer_name text not null check (char_length(customer_name) between 2 and 120),
  phone text not null check (phone ~ '^[0-9+]{8,20}$'),
  vehicle_make text,
  vehicle_model text,
  vehicle_year integer check (vehicle_year between 1950 and 2100),
  service text not null check (char_length(service) between 2 and 120),
  preferred_date date,
  preferred_time time,
  notes text check (char_length(coalesce(notes, '')) <= 1000),
  status text not null default 'menunggu' check (status in ('menunggu','belum_dikonfirmasi','sudah_dikonfirmasi','sedang_dikerjakan','selesai','dibatalkan')),
  source text not null default 'form',
  consent boolean not null check (consent = true),
  admin_notes text,
  confirmed_at timestamptz,
  started_at timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz,
  follow_up_admin_at timestamptz,
  updated_at timestamptz not null default now()
);

create index if not exists bookings_created_at_idx on public.bookings (created_at desc);
create index if not exists bookings_preferred_date_idx on public.bookings (preferred_date, status);
create index if not exists bookings_phone_idx on public.bookings (phone);

create table if not exists public.waiting_list (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  customer_name text not null check (char_length(customer_name) between 2 and 120),
  phone text not null check (phone ~ '^[0-9+]{8,20}$'),
  service text,
  preferred_date date,
  notes text check (char_length(coalesce(notes, '')) <= 1000),
  consent boolean not null check (consent = true),
  status text not null default 'menunggu' check (status in ('menunggu','dikonfirmasi','dibatalkan','expired')),
  expires_at date not null default (current_date + interval '7 days')::date,
  converted_booking_id uuid references public.bookings(id) on delete set null,
  updated_at timestamptz not null default now()
);

create index if not exists waiting_list_expires_idx on public.waiting_list (expires_at);

create table if not exists public.staff_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('admin','owner')),
  created_at timestamptz not null default now()
);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists bookings_set_updated_at on public.bookings;
create trigger bookings_set_updated_at before update on public.bookings
for each row execute function public.set_updated_at();

drop trigger if exists waiting_list_set_updated_at on public.waiting_list;
create trigger waiting_list_set_updated_at before update on public.waiting_list
for each row execute function public.set_updated_at();

alter table public.bookings enable row level security;
alter table public.waiting_list enable row level security;
alter table public.staff_roles enable row level security;

drop policy if exists "bookings_staff_read" on public.bookings;
create policy "bookings_staff_read" on public.bookings
for select to authenticated
using (exists (select 1 from public.staff_roles sr where sr.user_id = auth.uid()));

drop policy if exists "bookings_staff_update" on public.bookings;
create policy "bookings_staff_update" on public.bookings
for update to authenticated
using (exists (select 1 from public.staff_roles sr where sr.user_id = auth.uid()))
with check (exists (select 1 from public.staff_roles sr where sr.user_id = auth.uid()));

drop policy if exists "waiting_staff_read" on public.waiting_list;
create policy "waiting_staff_read" on public.waiting_list
for select to authenticated
using (exists (select 1 from public.staff_roles sr where sr.user_id = auth.uid()));

drop policy if exists "waiting_staff_update" on public.waiting_list;
create policy "waiting_staff_update" on public.waiting_list
for update to authenticated
using (exists (select 1 from public.staff_roles sr where sr.user_id = auth.uid()))
with check (exists (select 1 from public.staff_roles sr where sr.user_id = auth.uid()));

grant select, update on public.bookings to authenticated;
grant select, update on public.waiting_list to authenticated;
revoke insert, delete on public.bookings from anon, authenticated;
revoke insert, delete on public.waiting_list from anon, authenticated;