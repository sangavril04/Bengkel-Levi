-- Bengkel Levi — allow system no-show cancellations without a customer token (staging)
-- purge_no_shows_v2 inserts booking_cancellations_v2 with token_hash null for
-- system no-shows, but the core migration declared token_hash NOT NULL. Make the
-- column nullable so system no-show rows can be written; customer/staff cancellations
-- still carry their token hash when one exists.
begin;

alter table public.booking_cancellations_v2
  alter column token_hash drop not null;

commit;