-- PR-B: security and booking capacity fixes.
-- Run after PR-A. No customer data is changed by this migration.

-- 1) Maintenance functions: no PUBLIC/anon/authenticated execute.
revoke all on function public.run_admin_followups() from public, anon, authenticated;
revoke all on function public.purge_old_bookings() from public, anon, authenticated;

-- 2) Waiting-list creation is disabled until the waiting-list form exists.
revoke all on function public.create_waiting_list(jsonb) from public, anon, authenticated;

-- 3) Make the booking ACL explicit: no PUBLIC execute, then restore only the
--    web roles that should be able to submit a booking.
revoke all on function public.create_booking(jsonb) from public;

