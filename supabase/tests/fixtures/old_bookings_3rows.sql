-- Local fixture only: mimics the production old bookings shape and the three
-- current production test rows (2 owner rows + 1 "TEST LIVE HELLO" smoke row).
-- This is NOT applied to production. Run the old schema migrations first if you
-- need the full old objects; this file creates a minimal bookings table.

drop table if exists public.bookings;

create table public.bookings (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  customer_name text not null,
  phone text not null,
  vehicle_make text,
  vehicle_model text,
  vehicle_year integer,
  service text not null,
  preferred_date date,
  preferred_time time,
  notes text,
  status text not null default 'menunggu',
  source text not null default 'form',
  consent boolean not null,
  admin_notes text,
  confirmed_at timestamptz,
  started_at timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz,
  follow_up_admin_at timestamptz,
  updated_at timestamptz not null default now(),
  admin_alert_30_at timestamptz
);

insert into public.bookings (
  id, created_at, customer_name, phone, vehicle_make, vehicle_model, vehicle_year,
  service, preferred_date, preferred_time, notes, status, source, consent
) values
  ('3527d158-5e9b-4cfc-96cd-8839f254d297', '2026-12-25 10:09:38.861277+00',
   'Avril Irvan Faradilach', '6285750213885', 'Honda', 'Jazz', 2025,
   'Perawatan & Servis Berkala', current_date + 10, '12:00:00', 'test',
   'menunggu', 'form', true),
  ('9827185f-8823-41ba-8129-0683be40f986', '2026-12-25 10:20:58.265271+00',
   'Avril Irvan Faradilach', '6285750213885', 'Honda', 'Jazz', 2025,
   'Perawatan & Servis Berkala', current_date + 11, '12:30:00', 'test',
   'menunggu', 'form', true),
  ('1e3aea85-f654-48ae-9d78-f0ac35d3c81d', '2026-12-26 05:29:28.70789+00',
   'TEST LIVE HELLO', '6281200000099', 'Honda', 'Jazz', 2025,
   'Perawatan & Servis Berkala', current_date + 4, '10:00:00', 'live smoke test',
   'menunggu', 'form', true);