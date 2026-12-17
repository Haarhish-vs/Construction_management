# Migration strategy

Status: `002` to `008` are applied to the live database and verified (2026-12-18). Stage 2 is complete.
`009` (Stage 3) is applied and verified too. The admin account is in `admin_users`; the duplicate `admins` table was removed by `004`.

## State before tracking

- No migration tracking existed for the application. The migration tables in the `auth`, `realtime` and `storage`
  schemas belong to Supabase.
- 26 tables were created outside this repository, probably in the Supabase SQL editor (not confirmed).
- `001_create_admins.sql` was applied by hand on 2026-12-17 and created the duplicate `admins` table.

## Historical versus future

| Kind | Where | Run against live? |
|---|---|---|
| Baseline snapshot of the existing schema | `database/schema/live_schema_2026-12-18.sql` | **Never** |
| Historical migration | `001_create_admins.sql` (already applied) | Never again |
| Future migrations | `database/migrations/002_*.sql` onwards | Once each, after approval |

The baseline is deliberately outside `database/migrations/`, so no runner can pick it up and try to recreate live tables.

`001_create_admins.sql` stays unedited as the record of what happened.

## Tracking

`public.schema_migrations` (version, SHA-256 checksum, time) records each applied file. It also lists the baseline
snapshot and `001`, which were not run by the runner. Only the backend can access it.

`backend/src/services/migrate.ts` (`npm run db:migrate`) lists pending files and applies one at a time, in order,
each in a transaction. It never runs `001`, and it stops if an applied file has changed.

## Rules for future migrations

1. Name files `NNN_short_description.sql`, numbered in order.
2. Never edit a file after it has been applied; add a new one.
3. One transaction per file, so a failure leaves nothing half done.
4. Back up and verify first (see `database-backup.md`).
5. Test on a local copy restored from that backup.
6. Get approval, apply to live, then record the version and checksum.
7. Destructive steps (`drop`, `truncate`, type changes) go in their own file with their own approval.

## Applying through the Supabase SQL Editor

`database/sql_editor/run_NNN.sql` wraps a migration in one transaction with its checks and tracking row. Run one
file at a time, as a whole, in number order, and check the result row before the next. On an error run `rollback;`
and stop. Never edit a script or migration to get past a check.

## Testing

`npm run db:test` (in `backend/`) builds a throwaway local server from the baseline and the migrations and runs
`database/tests/integrity.test.mjs` against it. It needs local PostgreSQL 17 or newer (`PG_BIN` if not in the
default folder) and never connects to the live database.

## Building a new environment

1. Start from a Supabase project, or create the roles listed in `database-backup.md` on a local server.
2. Apply the baseline snapshot to the empty database (it includes `create schema public`, so drop the empty one first).
3. Insert the 16 expense categories (no seed file exists yet; the snapshot has no rows).
4. Apply `002` and `003`, run `npm run seed:admin`, then apply `004` onwards (`004` stops if there is no active
   admin). Skip `001`: the snapshot already contains `admins`, and `004` removes it.

## Stage 2 progress

| Step | Change | Status |
|---|---|---|
| 1 | Backup `2026-12-18_003406`, restore-tested | Done |
| 2 | `002`: tracking table and baseline rows | Applied 2026-12-18 |
| 3 | `003`: single-admin unique index on `admin_users` | Applied 2026-12-18 |
| 4 | `seed-admin.ts` and `check-database.ts` use `admin_users` | Done |
| 5 | Create and verify the admin (`npm run seed:admin`) | Done 2026-12-18 |
| 6 | `004`: drop `admins` | Applied 2026-12-18 (SQL Editor), verified |
| 7 | `005`: payments and account integrity (D1-D3, D9) | Applied 2026-12-18 (SQL Editor), verified |
| 8 | `006`: plot workers, final estimate, opening date, date index (D4-D6, D13) | Applied 2026-12-18 (SQL Editor), verified |
| 9 | `007`: attendance rules (D4, D7, D8) | Applied 2026-12-18 (SQL Editor), verified |
| 10 | `008`: bill items and record locks (D10, D11) | Applied 2026-12-18 (SQL Editor), verified |

## Stage 3 progress

| Step | Change | Status |
|---|---|---|
| 1 | Financial rules and formulas (`financial_logic.md`) | Approved 2026-12-18 |
| 2 | `009`: expense checks, payment dates, reminder completion, opening-balance lock and adjustments | Applied 2026-12-18 (SQL Editor); verified read-only: schema and checksums match the repository |
