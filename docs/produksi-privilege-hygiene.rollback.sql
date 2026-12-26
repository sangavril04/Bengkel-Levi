-- Bengkel Levi — rollback for docs/produksi-privilege-hygiene.sql
-- Prepared only; DO NOT RUN. Restores the pre-change table and trigger grants.
-- Emergency rollback only; take a fresh backup first. Project: mvslizfzblssgcwohuty.

begin;

grant all on table public.bookings to anon, authenticated;
grant all on table public.waiting_list to anon, authenticated;
grant all on table public.staff_roles to anon, authenticated;

grant execute on function public.set_updated_at() to public, anon, authenticated;

alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant all on sequences to anon, authenticated;
alter default privileges in schema public grant all on functions to anon, authenticated;

commit;