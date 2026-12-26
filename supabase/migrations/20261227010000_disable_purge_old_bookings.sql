-- Disable the old bengkel-purge-old-bookings cron job idempotently.
-- This prevents the legacy purge from deleting confirmed bookings after 7 days.
-- Safe to run on empty databases and on databases that never had the job.

do $$
begin
  delete from cron.job where jobname = 'bengkel-purge-old-bookings';
exception when others then
  null;
end $$;
