-- PR-A: allow authenticated users to read their own staff role.
-- This fixes ensureRole() and the bookings policy that depends on staff_roles.

grant select on public.staff_roles to authenticated;

drop policy if exists staff_roles_self_read on public.staff_roles;

create policy staff_roles_self_read
on public.staff_roles
for select
to authenticated
using (user_id = auth.uid());