# Database audit

Date: 2026-12-18. Source: the live Supabase PostgreSQL 17.12 database, read with catalog queries and `pg_dump`.
No schema or data was changed during the audit.

> **Status on 2026-12-19:** this is a historical record. The duplicate `admins` table it describes was removed by
> migration `004`; `seed-admin.ts` and `check-database.ts` now use `admin_users`, which has the single-admin rule and
> holds the one administrator. `database/seeds/expense_categories.sql` is the only seed file; the empty seed placeholders
> mentioned below were deleted. Migrations `002` to `011` are in `database/migrations/`; `010` and `011` are applied by
> hand in the Supabase SQL Editor (`database/sql_editor/run_010.sql`, `run_011.sql`). Current rules are in
> [financial_logic.md](financial_logic.md) and the table definitions in
> [`database/schema/live_schema_2026-12-18.sql`](../database/schema/live_schema_2026-12-18.sql).

> **Update 2026-12-18:** the text below is the audit as first made, before any change. Migrations `002` to `008` are
> applied to the live database and verified. Status of D1-D13 is in
> [D1-D13 resolution](#d1-d13-resolution) at the end.

## Summary

- **27 tables** in `public` (confirmed), 249 columns, 118 constraints, 98 indexes, 17 triggers, 3 functions, 1 sequence, no views.
- Row level security is enabled on all 27 tables. There are **no policies**.
- Only two tables hold rows: `expense_categories` (16) and `admins` (1).
- `auth.users`, `storage.buckets` and `storage.objects` are empty.
- The full definition is in [`database/schema/live_schema_2026-12-18.sql`](../database/schema/live_schema_2026-12-18.sql).

## What the repository references

| File | Database objects |
|---|---|
| `backend/src/config/database.ts` | Connection pool only (`DATABASE_URL`) |
| `backend/src/services/check-database.ts` (`npm run db:check`) | `public.admins` |
| `backend/src/services/seed-admin.ts` (`npm run seed:admin`) | `public.admins` (inserts) |
| `backend/src/server.ts` | No tables (health only) |
| `database/migrations/001_create_admins.sql` | Creates `public.admins` |
| `database/README.md` | Tells the reader to run migration 001 (outdated, see below) |
| `database/seeds/*.sql` | Empty files |

The other 26 tables, including `admin_users`, are not referenced anywhere in the repository or its Git history.

## `admins` compared with `admin_users`

| | `admin_users` | `admins` |
|---|---|---|
| Primary key | `id uuid`, `gen_random_uuid()` | `id bigint` identity (`admins_id_seq`) |
| Columns | `email`, `password_hash`, `is_active`, `last_login_at`, `created_at`, `updated_at` | `email`, `password_hash`, `created_at` |
| Email rule | Unique on `lower(email)` | `CHECK (email = lower(email))`, no unique index on email |
| Single-admin rule | **None** | Unique index on `((true))`: one row only |
| Triggers | `trg_admin_users_updated_at` | None |
| Referenced by foreign keys | `audit_logs.admin_id`, `idempotency_keys.admin_id`, `sync_devices.admin_id` | None |
| Used by functions or views | None | None |
| Used by application code | None | `seed-admin.ts`, `check-database.ts` |
| Rows | **0** | **1** (email equals `ADMIN_EMAIL`, password is a bcrypt hash, created 2026-12-17 19:30 IST) |

### Why the duplicate exists

The assistant working on the project created it. `001_create_admins.sql` was written during environment setup on
2026-12-17 without first inspecting the live database, then applied to it and followed by `npm run seed:admin`.
The admin row's creation time and the table's object ID (the highest in `public`) agree with this.
`admin_users` already existed.

### Recommended resolution (Stage 2, needs approval)

Keep `admin_users`: it belongs to the original design and three foreign keys use it, with matching `uuid` IDs.

1. Point `seed-admin.ts` and `check-database.ts` at `admin_users`.
2. Add a single-admin rule to `admin_users` with a new migration.
3. Seed `admin_users` from `backend/.env` (a fresh hash, so nothing is copied out of `admins`).
4. Check the row, then drop `admins` with a separate migration.

Until then, `npm run seed:admin` still writes to `admins`, so do not run it.

## Table inventory

`RO` = rows. Columns marked `?` allow null. `*` marks generated columns.

| Table | RO | Columns | References |
|---|---|---|---|
| `account_ledger_entries` | 0 | id uuid, transaction_id uuid, account_id uuid, entry_type text, amount numeric, entry_date date, description text?, created_at timestamptz | account_transactions, financial_accounts |
| `account_transactions` | 0 | id uuid, transaction_number text, transaction_type text, payment_id uuid?, source_account_id uuid, destination_account_id uuid?, transaction_date date, amount numeric, description text?, status text, posted_at timestamptz?, created_at timestamptz, updated_at timestamptz | financial_accounts, payments |
| `admin_users` | 0 | id uuid, email text, password_hash text, is_active boolean, last_login_at timestamptz?, created_at timestamptz, updated_at timestamptz | - |
| `admins` | 1 | id bigint, email text, password_hash text, created_at timestamptz | - |
| `app_settings` | 0 | id uuid, setting_key text, setting_value jsonb, description text?, updated_at timestamptz | - |
| `audit_logs` | 0 | id uuid, admin_id uuid?, action text, entity_type text, entity_id uuid?, old_values jsonb?, new_values jsonb?, ip_address inet?, user_agent text?, created_at timestamptz | admin_users |
| `construction_projects` | 0 | id uuid, plot_id uuid, project_name text, description text?, start_date date?, expected_completion_date date?, actual_completion_date date?, status text, notes text?, created_at timestamptz, updated_at timestamptz | plots |
| `construction_schedules` | 0 | id uuid, plot_id uuid, title text, description text?, planned_start_date date?, planned_end_date date?, actual_start_date date?, actual_end_date date?, progress_percentage numeric, status text, notes text?, created_at timestamptz, updated_at timestamptz | plots |
| `customers` | 0 | id uuid, customer_code text, full_name text, phone text, alternate_phone text?, email text?, address text?, notes text?, is_active boolean, created_at timestamptz, updated_at timestamptz | - |
| `daily_notes` | 0 | id uuid, plot_id uuid, note_date date, title text?, work_completed text?, issues text?, next_day_plan text?, notes text?, created_at timestamptz, updated_at timestamptz | plots |
| `expense_attachments` | 0 | id uuid, expense_id uuid, file_name text, file_path text, file_type text?, file_size_bytes bigint?, uploaded_at timestamptz | expenses |
| `expense_categories` | 16 | id uuid, name text, category_type text, display_order int, is_system boolean, is_active boolean, created_at timestamptz, updated_at timestamptz | - |
| `expense_items` | 0 | id uuid, expense_id uuid, category_id uuid, material_id uuid?, item_description text, quantity numeric, unit text?, unit_price numeric, line_total numeric?*, created_at timestamptz | expense_categories, expenses, materials |
| `expenses` | 0 | id uuid, expense_number text, plot_id uuid, party_id uuid?, expense_date date, invoice_number text?, invoice_date date?, description text?, total_amount numeric, status text, posted_at timestamptz?, notes text?, created_at timestamptz, updated_at timestamptz | parties, plots |
| `financial_accounts` | 0 | id uuid, account_name text, account_type text, institution_name text?, account_reference text?, opening_balance numeric, is_active boolean, notes text?, created_at timestamptz, updated_at timestamptz | - |
| `idempotency_keys` | 0 | id uuid, admin_id uuid, idempotency_key text, operation text, response_data jsonb?, status text, created_at timestamptz, expires_at timestamptz? | admin_users |
| `labour_entries` | 0 | id uuid, expense_id uuid, category_id uuid, entry_date date, description text?, notes text?, created_at timestamptz, updated_at timestamptz | expense_categories, expenses |
| `labour_entry_workers` | 0 | id uuid, labour_entry_id uuid, worker_id uuid, attendance_status text, daily_wage_snapshot numeric, attendance_units numeric?*, wage_amount numeric?*, notes text?, created_at timestamptz | labour_entries, labour_workers |
| `labour_workers` | 0 | id uuid, party_id uuid, worker_code text, skill_category text?, default_daily_wage numeric, joining_date date?, is_active boolean, notes text?, created_at timestamptz, updated_at timestamptz | parties |
| `materials` | 0 | id uuid, category_id uuid, material_name text, default_unit text?, is_active boolean, created_at timestamptz, updated_at timestamptz | expense_categories |
| `parties` | 0 | id uuid, party_code text, party_name text, phone text?, alternate_phone text?, email text?, address text?, notes text?, is_active boolean, created_at timestamptz, updated_at timestamptz | - |
| `party_role_assignments` | 0 | id uuid, party_id uuid, role text, created_at timestamptz | parties |
| `payment_allocations` | 0 | id uuid, payment_id uuid, expense_id uuid, allocated_amount numeric, created_at timestamptz | expenses, payments |
| `payments` | 0 | id uuid, payment_number text, party_id uuid, account_id uuid, payment_date date, amount numeric, payment_method text, reference_number text?, description text?, status text, posted_at timestamptz?, notes text?, created_at timestamptz, updated_at timestamptz | financial_accounts, parties |
| `plots` | 0 | id uuid, customer_id uuid, plot_code text, plot_name text, location text?, area_value numeric?, area_unit text?, purchase_amount numeric, construction_budget numeric, status text, notes text?, created_at timestamptz, updated_at timestamptz | customers |
| `scheduled_payments` | 0 | id uuid, party_id uuid, expense_id uuid?, amount numeric, due_date date, status text, description text?, notes text?, created_at timestamptz, updated_at timestamptz | expenses, parties |
| `sync_devices` | 0 | id uuid, admin_id uuid, device_name text?, device_token_hash text, platform text, last_synced_at timestamptz?, is_active boolean, created_at timestamptz, updated_at timestamptz | admin_users |

## Database-level objects

- Extensions: `pgcrypto` 1.3, `uuid-ossp` 1.1, `pg_stat_statements` 1.11, `supabase_vault` 0.3.2, `plpgsql`.
- Functions: `set_updated_at` (used by the 17 triggers), `rls_auto_enable`, `current_timestamp_ist`.
- Event trigger `ensure_rls` turns on row level security for every new `public` table.
- Database time zone: `Asia/Kolkata`.

## Findings to address later

Nothing here was changed.

| Severity | Finding |
|---|---|
| High | The schema existed only in the live database; the repository could not rebuild it. The snapshot now records it. |
| High | Two admin tables; the one the code uses is not the one the schema relates to. |
| Medium | `admin_users` does not enforce a single admin. |
| Medium | `anon` and `authenticated` hold all privileges on all 27 tables. RLS with no policies blocks row access, but RLS does not cover `TRUNCATE`. |
| Medium | No integrity rules for expense totals against items, or allocations against payment and bill amounts. |
| Low | `current_timestamp_ist()` returns plain `NOW()`. |
| Low | `expense_attachments` supports file uploads, which the product rules exclude. |
| Info | 249 columns carry a Supabase-specific `pg_attver` option that plain PostgreSQL rejects. |

## Gaps against the app screens

From the review of the 46-page `RD Homes app screens.pdf` (page numbers in brackets):

| # | Gap |
|---|---|
| D1 | No way to record money paid for an expense with no supplier: `payments.party_id` is required and `account_transactions` allows only supplier payments and transfers (9) |
| D2 | `expenses` does not store how it was paid (8-10) |
| D3 | No "add money" transaction type or source field (24, 26) |
| D4 | No link between workers and plots (16, 18) |
| D5 | `plots` has no final estimate (6, 7) |
| D6 | `financial_accounts` has no opening date (23) |
| D7 | `labour_entry_workers.wage_amount` is generated, but the screen lets the wage be edited (19) |
| D8 | Attendance can be entered twice for one plot and date (19) |
| D9 | Allocations are not limited to payment or bill amounts, or to the same supplier (14) |
| D10 | Expense total is not tied to the sum of its items (9) |
| D11 | Posted records can be edited or deleted (10, 15, 26) |
| D12 | Single-admin rule missing on `admin_users` |
| D13 | No index on `expenses(expense_date)` (8, 32) |

## D1-D13 resolution

| # | Resolution | Migration | Live |
|---|---|---|---|
| D1 | `payments.party_id` optional; `payment_kind` separates supplier, wage and direct payments | `005` | Applied |
| D2 | `expenses.payment_terms`; the account used is on the payment | `005` | Applied |
| D3 | `money_in` transaction type with `money_source` | `005` | Applied |
| D4 | `labour_workers.plot_id`; attendance only on the worker's plot | `006`, `007` | Applied |
| D5 | `plots.final_estimate`, optional | `006` | Applied |
| D6 | `financial_accounts.opening_date`; no entry before it | `006` | Applied |
| D7 | `wage_amount` is a stored, editable amount | `007` | Applied |
| D8 | One attendance per worker per date, ignoring cancelled days | `007` | Applied |
| D9 | Allocations limited to the payment, the bill and the same supplier or worker | `005` | Applied |
| D10 | A posted bill has items and its amount is their sum | `008` | Applied |
| D11 | Posted and cancelled records locked, including items, attendance and `TRUNCATE` | `005`, `008` | Applied |
| D12 | One row only in `admin_users` | `003` | Applied |
| D13 | Index `idx_expenses_date` on `expenses (expense_date)` | `006` | Applied |

## Stage 3 findings

| Finding | Resolution | Migration | Live |
|---|---|---|---|
| Future-dated, zero or worker-named bills were accepted | Checked when the expense is posted | `009` | Applied |
| A payment could be dated before its bill | Refused | `009` | Applied |
| A payment could come from an inactive account | Backend rule | - | - |
| A used account's opening balance could be edited | Locked; audited balance adjustments | `009` | Applied |

