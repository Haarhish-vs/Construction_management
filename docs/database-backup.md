# Database backup

## Latest: `2026-12-18_014800`, taken after migration 008 (Stage 2 complete)

Checksums verified and `public` restored locally with structure and rows matching live.

## `2026-12-18_013732`, taken after migration 005

Checksums verified and `public` restored locally with structure and rows matching live. Base for testing `006`-`008`.

## `2026-12-18_012400`, taken before migration 005

Checksums verified and restored to an exact match.

## `2026-12-18_005857`, taken before migration 004

Checksums verified and `public` restored locally. It still contains `admins`.

## `2026-12-18_005049`, taken after migrations 002 and 003, before the admin was created

Checksums verified and `public` restored locally; only the `admin_users` row added afterwards differs from live.

## `2026-12-18_003406`, taken before migrations 002 and 003

Same folder, files and method as below. Checksums are in its `manifest.json`. Checksums verified, archive readable,
and `public` restored locally with structure and rows matching live. It holds the database **before** `002` and `003`.

## Backup taken 2026-12-18 00:25 IST

Location (outside the repository, on this computer only):

```
C:\Users\HAARHISH\Desktop\RD-Construction-DB-Backups\2026-12-18_002509\
```

| File | Contents | Bytes | SHA-256 |
|---|---|---|---|
| `full-database.dump` | Custom-format dump of the whole database as the `postgres` role sees it | 552,234 | `cdf0fc39374a4136041eae3ba657c4807ad04ce581b372b83b1249488c495507` |
| `public-schema-and-data.sql` | Plain SQL: `public` schema and rows | 101,274 | `cdc37693faf06b62a9048b4fdebb4177a547a044a82f2e9eda346186ef1a8d0f` |
| `manifest.json` | Time, row count per table, checksums | | |

**These files contain the admin password hash. Do not commit or share them.**

## Method

`pg_dump` 18.3 against PostgreSQL 17.12 through the Supabase session pooler with SSL. Connection values were read
from `backend/.env` and passed in environment variables, not on the command line.

```
pg_dump -Fc -f full-database.dump
pg_dump -n public -f public-schema-and-data.sql
```

Each run writes to a new timestamped folder and fails if the folder exists, so earlier backups are never overwritten.

## Verification

`public` was restored from `full-database.dump` into a temporary local PostgreSQL 18 server and compared with live:

| Compared | Result |
|---|---|
| Columns (249), constraints (118), indexes (98) | Match |
| Triggers (17), functions (3), RLS flags (27), policies (0) | Match |
| Row count and content hash for each of the 27 tables | Match |

`pg_restore --list` reads the archive (856 entries), including the `ensure_rls` event trigger.

## Limitations

- **`pg_attver`:** the dump contains 249 `ALTER COLUMN ... SET (pg_attver=...)` lines. Plain PostgreSQL rejects them,
  so they were removed for the local restore. Restoring into a new Supabase project has **not** been tested.
- Only the `public` schema was restore-tested. Supabase's own schemas are in the full dump but were not restored.
- Server-wide objects (roles, passwords) and Supabase project settings, API keys and auth settings are not included.
- One copy, unencrypted, on the same computer as the project. Copy it to a second, private place.
- Whether your Supabase plan keeps its own backups was not checked.

## Restoring for inspection (local server only)

Create the roles `anon`, `authenticated`, `service_role` and `supabase_admin`, then an empty database. Then:

```powershell
pg_restore -n public -f restore.sql full-database.dump
```

Delete the `SET (pg_attver=...)` lines from `restore.sql` and run it with `psql -v ON_ERROR_STOP=1 -f restore.sql`.

Never restore over the live database without a fresh backup and explicit approval.

## Before any future database change

Take a new backup, check it, and record it here.
