-- Disable the old bengkel-purge-old-bookings cron job idempotently.
-- The old purge job deletes bookings older than 1 month, not 7 days.
-- Safe when pg_cron is not installed.

DO $$
BEGIN
  IF to_regclass('cron.job') IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'bengkel-purge-old-bookings') THEN
      PERFORM cron.unschedule('bengkel-purge-old-bookings');
    END IF;
  END IF;
END
$$;
