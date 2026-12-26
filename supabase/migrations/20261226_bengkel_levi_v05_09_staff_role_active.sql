-- Bengkel Levi — staff_roles.active for the approved admin model (staging)
-- The base staff_roles table had user_id/role/created_at only. Add active and
-- make is_staff() respect it. The test admin row is inserted separately with
-- role='admin', active=true; the non-staff account is not inserted.
begin;

alter table public.staff_roles
  add column if not exists active boolean not null default true;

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
      and sr.active
  );
$$;

revoke all on function public.is_staff() from public, anon;
grant execute on function public.is_staff() to authenticated;

commit;