-- Local test only: minimal legacy staff_roles/waiting_list for v0.5 migrations
-- 03/04. This is NOT the production base schema and has no auth.users FK so
-- the fixture stays isolated. The staging base is applied from the real old
-- migrations; this file only makes the local test self-contained.

create schema if not exists auth;

create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
$$;

create table if not exists public.staff_roles (
  user_id uuid primary key,
  role text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.waiting_list (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  customer_name text not null,
  phone text not null,
  service text,
  preferred_date date,
  notes text,
  consent boolean not null,
  status text not null default 'menunggu',
  expires_at date not null default current_date + 7,
  converted_booking_id uuid,
  updated_at timestamptz not null default now()
);