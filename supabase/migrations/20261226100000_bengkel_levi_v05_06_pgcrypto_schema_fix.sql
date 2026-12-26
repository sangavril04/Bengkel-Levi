-- Bengkel Levi — v0.5 pgcrypto schema fix (staging only)
-- Supabase installs pgcrypto in the extensions schema. The v2 functions set
-- search_path to public,pg_temp, so digest()/gen_random_bytes() were missing.
-- Include extensions so the RPCs can resolve pgcrypto without changing the
-- application logic.
begin;

alter function public.create_booking_v2(jsonb)
  set search_path = public, extensions, pg_temp;
alter function public.get_booking_status_v2(uuid, text)
  set search_path = public, extensions, pg_temp;
alter function public.cancel_booking_v2(uuid, text, text)
  set search_path = public, extensions, pg_temp;
alter function public.cancel_booking_staff_v2(uuid, text)
  set search_path = public, extensions, pg_temp;
alter function public.service_completion_v2(uuid, uuid, date, text, text, integer, numeric)
  set search_path = public, extensions, pg_temp;
alter function public.confirm_booking_v2(uuid)
  set search_path = public, extensions, pg_temp;
alter function public.admin_bookings_v2()
  set search_path = public, extensions, pg_temp;
alter function public.purge_no_shows_v2()
  set search_path = public, extensions, pg_temp;
alter function public.purge_retention_v2()
  set search_path = public, extensions, pg_temp;
alter function public.staff_phone_history_v2(text)
  set search_path = public, extensions, pg_temp;

commit;