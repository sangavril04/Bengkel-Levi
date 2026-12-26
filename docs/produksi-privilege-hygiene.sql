-- Bengkel Levi — production privilege hygiene (PREPARE ONLY — DO NOT RUN)
-- Project: mvslizfzblssgcwohuty
-- Production schema is the old schema (bookings, staff_roles, waiting_list).
-- Run only after v2/Edge cutover and a fresh backup. This file is not applied.
-- Production SQL is prepared alongside the same migration tested on staging;
-- it intentionally does not create/alter tables or data.

begin;

revoke all on table public.bookings from anon, authenticated;
revoke all on table public.waiting_list from anon, authenticated;

revoke all on table public.staff_roles from anon, authenticated;
grant select on table public.staff_roles to authenticated;

revoke all on function public.set_updated_at() from public, anon, authenticated;

alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;

commit;