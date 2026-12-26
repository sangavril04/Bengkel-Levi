# v0.5 v2 local tests

These tests exercise the draft v2 schema/RPCs on a local PostgreSQL fixture.
They do not touch production and are not applied by CI yet.

## Prerequisites

- PostgreSQL 14+ with `pgcrypto` and `plpgsql`.
- `pg_cron` is **not** required for the functional tests. If it is missing,
  `v05_04_rpcs.sql` skips the cron schedule and raises a notice.

## Run

```bash
createdb bengkel_v2test
psql -d bengkel_v2test -v ON_ERROR_STOP=1 -f supabase/tests/fixtures/old_bookings_3rows.sql
psql -d bengkel_v2test -v ON_ERROR_STOP=1 -f supabase/tests/fixtures/base_minimal.sql
psql -d bengkel_v2test -v ON_ERROR_STOP=1 -f supabase/migrations/20261226_bengkel_levi_v05_01_core_tables.sql
psql -d bengkel_v2test -v ON_ERROR_STOP=1 -f supabase/migrations/20261226_bengkel_levi_v05_02_legacy_backfill.sql
psql -d bengkel_v2test -v ON_ERROR_STOP=1 -f supabase/migrations/20261226_bengkel_levi_v05_03_rls_grants.sql
psql -d bengkel_v2test -v ON_ERROR_STOP=1 -f supabase/migrations/20261226_bengkel_levi_v05_04_rpcs.sql
psql -d bengkel_v2test -v ON_ERROR_STOP=1 -f supabase/tests/test_v05_v2.sql
```

The fixture creates a minimal old `public.bookings` table with the three current
production test rows (2 owner rows + 1 `TEST LIVE HELLO` smoke row). The v2
migration does not backfill or rename it.

## Covered

- T1 global quota 20; 21st blocked.
- T2 new customer per booking; per-phone 5; cancel/complete delete booking and
  keep quota; 6th blocked.
- T3 idempotency retry/token rotation; cancel retry idempotent; create after
  cancel returns terminal.
- T4 confirm/complete deletes booking; completion retry idempotent; create after
  complete returns terminal.
- T5 anon cannot select v2 tables; only create/status/cancel RPCs; admin/
  maintenance RPCs denied; wrong token denied.
- T6 no-show 7 days deletes booking with cancellation/event/quota and keeps
  quota event; 3-day booking kept; no old 1-month purge.
- T7 old bookings untouched (3); v2 data present; no `booking_terminal_v2` /
  `booking_history_v2` / archive / legacy; `notification_outbox` and
  `cancellation_contact_tasks` exist; quota metadata uses `customer_id` +
  `service_date`, no `phone_normalized`.
- T8 no soft delete (`status='deleted'` fails check); hard delete blocked while
  a quota event exists for today/future; hard delete allowed when quota is old
  only; retention deletes old customer/history/vehicle and keeps recent.
- T9 customer cancel after confirmed works, cancel retry idempotent, create
  after cancel returns terminal, quota/contact task preserved.
- T10 staff cancel works and is idempotent; completed booking cannot be
  staff-cancelled; non-staff denied; phone history shows staff cancellation.
- T11 staff phone history includes completed/cancelled history; active bookings
  are excluded; non-staff denied.
- T12 retention windows: outbox 30 days after sent/failed (pending kept),
  cancellations 3 months, booking_events 2 years, customers/service history/
  vehicles 2 years since last service; recent rows kept.

## Known limitation

- Cron scheduling is not exercised locally because `pg_cron` is unavailable in
  the test image. `purge_no_shows_v2()` and `purge_retention_v2()` are called
  directly (T6/T12). Production has `pg_cron`, but the v0.5 cron jobs are not
  applied; the existing production `cron.job` only has `bengkel-admin-followups`.
- The v2 draft leaves old production RPCs/tables in place for expand/contract
  rollback. Contract removal is a separate, approved step.
- The `notification_outbox` has no send worker in this draft; rows are written
  as `pending` by cancellations and retention deletes only `sent`/`failed`
  older than 30 days.