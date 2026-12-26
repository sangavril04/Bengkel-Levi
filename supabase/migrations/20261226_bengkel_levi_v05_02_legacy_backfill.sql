-- Bengkel Levi — Draft migration v0.5: NO BACKFILL / NO LEGACY TABLE
-- TARGET: staging only. THIS FILE HAS NOT BEEN APPLIED.
--
-- Decision: the three current production bookings are owner test rows
-- (2 owner rows + 1 "TEST LIVE HELLO" smoke row). The v2 schema starts empty.
-- Production-only cleanup: delete the single TEST LIVE HELLO row
-- (1e3aea85-f654-48ae-9d78-f0ac35d3c81d), then leave the remaining two rows
-- untouched. Do not copy, rename, or archive old bookings.
-- public.bookings is left untouched during expand/contract except that one
-- approved test-row deletion.
--
-- This file intentionally has no data movement. It only records the current
-- old-table count in a notice so the operator can confirm nothing was copied.

begin;

do $$
declare
  n bigint;
begin
  select count(*) into n from public.bookings;
  raise notice 'NO BACKFILL: public.bookings left untouched (% old rows)', n;
end;
$$;

commit;