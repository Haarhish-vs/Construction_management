# Database

PostgreSQL is hosted on Supabase. The backend connects with `DATABASE_URL` from `backend/.env`
(see `backend/.env.example`). The mobile app's local database will use Drift (SQLite).

## Layout

| Path | Purpose |
|---|---|
| `schema/live_schema_2026-12-18.sql` | Baseline snapshot of the schema that predates tracking. **Never run it on the live database.** |
| `migrations/001_create_admins.sql` | Historical. Already applied by hand. **Never run it again**; it created the duplicate `admins` table. |
| `migrations/002_*.sql` onwards | Tracked in `public.schema_migrations`, applied once each. |
| `migrations/010_general_expenses.sql` | Lets an expense have no plot (general company expenses) and keeps attendance days on a plot. Run `sql_editor/run_010.sql` once, by hand. |
| `sql_editor/` | The same migrations wrapped for the Supabase SQL Editor. |
| `tests/` | Integrity tests; `npm run db:test` in `backend/`. |
| `seeds/` | Empty placeholders. |

## Changing the live database

1. Back up outside the repository and test the backup (`docs/database-backup.md`).
2. Add a new numbered file in `migrations/`. No `begin` or `commit`: the runner wraps each file in a transaction.
3. Never edit a file that has been applied.
4. Review the SQL, test it on a restored local copy and get approval.
5. From `backend/`:

```powershell
npm run db:migrate
```

```powershell
npm run db:migrate -- --apply NNN_name.sql
```

The first command only lists pending migrations.

## Admin account

There is one admin, stored in `public.admin_users`. After the migrations, from `backend/`:

```powershell
npm run db:check
```

```powershell
npm run seed:admin
```

Seeding never changes an existing account. The duplicate `public.admins` table was removed by `004`.

## New environment

The baseline expects Supabase's roles (`anon`, `authenticated`, `service_role`). On an empty database:
drop the empty `public` schema, run the baseline snapshot, apply `002` and `003` with the runner,
run `npm run seed:admin`, then apply `004` onwards (`004` stops if there is no active admin).
The snapshot has no rows, so the 16 expense categories still need a seed file (not written yet).

On such a database `002` records `001` as applied although it is not run; the snapshot already contains `admins`,
which `004` then removes.

Feature 7 (suppliers and payments) needs no migration: the existing tables and triggers already enforce the payment rules.

Feature 8 (labour and attendance) needs no migration either: workers, attendance days, wages and wage payments use the existing
`labour_workers`, `labour_entries`, `labour_entry_workers`, `expenses`, `payments` and ledger tables and their triggers.

Feature 11 (schedules and reminders) needs ONE migration: `migrations/011_schedules_and_reminders.sql` adds a new table,
`public.schedules`. Nothing existing is changed. Run `sql_editor/run_011.sql` once in the Supabase SQL Editor, after 010.
