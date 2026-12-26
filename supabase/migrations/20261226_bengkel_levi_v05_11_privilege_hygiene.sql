-- Bengkel Levi — privilege hygiene (staging)
-- Revoke unnecessary anon/authenticated table privileges (including TRUNCATE),
-- keep only staff_roles SELECT for authenticated, revoke validate_booking_v2 /
-- set_updated_at execute, and stop default privileges granting those roles.
-- RPCs used by the app keep their execute grants: create_booking_v2 (anon/auth),
-- get_booking_status_v2/cancel_booking_v2 (anon/auth), confirm_booking_v2 and
-- admin/staff/service RPCs (authenticated), is_staff (authenticated for RLS).
begin;

do $$
declare
  r record;
begin
  for r in
    select tablename
    from pg_tables
    where schemaname = 'public'
  loop
    if r.tablename <> 'staff_roles' then
      execute format('revoke all on table public.%I from anon, authenticated', r.tablename);
    end if;
  end loop;

  revoke all on table public.staff_roles from anon, authenticated;
  grant select on table public.staff_roles to authenticated;

  revoke all on function public.validate_booking_v2() from public, anon, authenticated;
  revoke all on function public.set_updated_at() from public, anon, authenticated;
end;
$$;

alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;

commit;