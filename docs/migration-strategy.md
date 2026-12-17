# Migration strategy

Status: tracking is **in place**. `002`, `003` and `004` were applied on 2026-12-18. The admin account was created in `admin_users` on 2026-12-18. The duplicate `admins` table was removed by `004`,
run in the Supabase SQL Editor together with its tracking row.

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

A runner can be a short backend script using the existing `pg` package: it applies files not yet in
`schema_migrations` and stops if an applied file's checksum has changed.

## Building a new environment

1. Start from a Supabase project, or create the roles listed in `database-backup.md` on a local server.
2. Apply the baseline snapshot to the empty database (it includes `create schema public`, so drop the empty one first).
3. Insert the 16 expense categories from a seed file (to be written in Stage 2; the snapshot has no rows).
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

Schema changes for the app screens (D1-D13 in `database-audit.md`) follow as later migrations.
