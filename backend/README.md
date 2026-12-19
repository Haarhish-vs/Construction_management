# Backend

Node.js 22, Express 5 and TypeScript, with PostgreSQL on Supabase through `pg`. API prefix `/api/v1`, port 5000.
All financial writes go through this server. Money rules: [`docs/financial_logic.md`](../docs/financial_logic.md).
API conventions: [`docs/api_documentation.md`](../docs/api_documentation.md).

## Status

Feature 1 (admin sign-in): `POST /auth/login`, `GET /auth/me` and `POST /auth/logout` are in place.
Feature 2 (dashboard): `GET /dashboard`, `/dashboard/transactions` and `/dashboard/upcoming`, read only. See `docs/api_documentation.md`.
Feature 3 (plots and projects): `/plots` and `/projects`, including construction stages.
Feature 4 (customers): `/customers`, with plot linking and archiving.
Feature 5 (categories and materials): `/categories` and `/materials`. Nothing is deleted; switch off instead.

## Stopping the server

Press `Ctrl+C` in the terminal running `npm run dev` or `npm start`. On `SIGINT` or `SIGTERM` the server stops taking
requests, finishes the running ones and closes the database pool, waiting at most 10 seconds.

## Setup

1. Install Node.js 22 or newer. The database tests also need local PostgreSQL 17 or newer (`PG_BIN` if it is not in
   `C:/Program Files/PostgreSQL/18/bin`).
2. In `backend/`, run `npm install`.
3. Copy `.env.example` to `.env` and fill it in. Never commit `.env`.
4. Set up the database as described in [`database/README.md`](../database/README.md).
5. Run `npm run dev`.

The server stops at startup, naming the problem, if a variable is wrong or the database cannot be reached.

## Environment variables

| Name | Required | Purpose |
|---|---|---|
| `NODE_ENV` | yes | `development`, `test` or `production` |
| `TZ` | yes | `Asia/Kolkata` |
| `DATABASE_URL` | yes | PostgreSQL connection string (Supabase session pooler) |
| `JWT_SECRET` | yes | At least 32 random characters |
| `PORT` | no (5000) | |
| `API_PREFIX` | no (`/api/v1`) | |
| `DATABASE_POOL_MAX` | no (10) | Connections in the pool, at most 20 |
| `LOG_LEVEL` | no (`info`) | |
| `CORS_ORIGIN` | no | Allowed browser origins, comma separated. Empty blocks all |
| `TRUST_PROXY` | no (0) | Number of reverse proxies in front of the server |
| `RATE_LIMIT_WINDOW_MINUTES`, `RATE_LIMIT_MAX` | no (15, 300) | Per client address |
| `JWT_EXPIRES_IN` | no (`12h`) | Used by the login module |
| `BCRYPT_SALT_ROUNDS` | no (12) | |
| `ADMIN_EMAIL`, `ADMIN_PASSWORD` | `seed:admin` only | The server does not need them |

The database connection is encrypted. To also verify the server's identity, save the certificate from Supabase
(Database settings) as `backend/supabase-ca.crt`. Do this before production.

## Commands

| Command | Does |
|---|---|
| `npm run dev` | Start with reload |
| `npm run build`, `npm start` | Compile and run |
| `npm run typecheck`, `npm run lint` | TypeScript (source and tests), Biome |
| `npm test` | Unit and HTTP tests, no database |
| `npm run test:db` | Backend tests against a throwaway local database |
| `npm run db:test` | Database rule tests |
| `npm run check` | All of the above checks |
| `npm run db:check`, `db:migrate`, `seed:admin` | See `database/README.md`. These use the database in `.env` |

Tests never read `.env` and cannot reach the live database. Biome is used for linting because `typescript-eslint`
does not support TypeScript 7.

## Architecture

```
src/
  server.ts        startup, connection check, graceful shutdown
  app.ts           middleware order and routes (no listening, so tests can use it)
  config/          environment rules, connection pool
  routes/          URL to controller; v1.ts is API version 1
  controllers/     HTTP in and out only
  services/        business operations (also the database scripts)
  repositories/    SQL, always parameterised
  database/        withTransaction, runIdempotent
  middleware/      logging, security, sanitising, validation, errors
  validators/      shared field rules
  errors/          AppError, database error mapping
  utils/           logger, responses, India date, shutdown
  modules/         feature modules (empty)
tests/             unit/ and integration/
```

Request flow: route → `validate` → controller → service → repository → PostgreSQL.

`health` shows the pattern: `health.routes.ts`, `health.controller.ts`, `health.service.ts`, `health.repository.ts`.

### Writing money (for feature modules)

```ts
const { result } = await withTransaction(
  (client) =>
    runIdempotent(client, { adminId, key, operation: "money_in", payload }, async () => {
      // repositories built with `client`; return JSON-safe data
    }),
  { adminId },
);
```

- `withTransaction` records the admin for `audit_logs` and retries once after a deadlock or serialization failure.
  The work can run twice, so it must do nothing outside the database.
- `runIdempotent` applies `financial_logic.md` 5.5 and requires the same payload for a repeated key.
- Keep amounts as text from request to SQL. `date` columns arrive as `YYYY-MM-DD` text.
- Database rules are the last line of defence. Never work around a refusal.

## Expenses

`/api/v1/expenses` (see `docs/api_documentation.md`) is the first module that moves money. Bills are saved draft, items, post,
then payment, all in one transaction inside `runIdempotent`, so a repeated request changes nothing twice. The payment
(`payments`, `payment_allocations`, `account_transactions`, ledger entry) is written by `ExpensesRepository.pay` and
reversed by `reversePayment` when a bill is cancelled. Summaries read posted bills by expense date and add attendance
days by their own category; they never add a bill's labour item and the same attendance twice.

## Suppliers and payments

`/api/v1/suppliers` and `/api/v1/payments` (see `docs/api_documentation.md`). Suppliers reuse `parties` and
`party_role_assignments`; payments reuse `payments`, `payment_allocations`, `account_transactions` and the ledger, so no
migration was needed. `PaymentsService` locks the supplier (advisory lock), checks the amount against what is owed,
allocates oldest bills first or as given, and writes the payment, allocations, account transaction and ledger entry in
one database transaction behind an idempotency key. Cancelling uses `ExpensesRepository.reversePayment`.

## Labour and attendance

`/api/v1/labour` (see `docs/api_documentation.md`). Workers reuse `parties`, `party_role_assignments` and
`labour_workers`; an attendance day is one `expenses` row with a `labour_entries` row and `labour_entry_workers` lines;
wage payments are `payments` of kind `wage`, so no migration was needed. `LabourService` marks, posts and cancels days,
and `createPayment` locks the worker (advisory lock) and their unpaid days, checks the amount against what is owed,
and writes the payment, allocations, account transaction and ledger entry in one transaction behind an idempotency key.
The triggers from migrations 005 to 010 enforce one attendance per worker per date, locked posted days, balances that
never go below zero and the plot on every labour day. Attendance wages are the labour expense: they are counted once
in plot spending, the dashboard and `/expenses/summary`.

## Construction diary

`/api/v1/diary` (see `docs/api_documentation.md`) reads and writes `daily_notes` through `DiaryService` and `DiaryRepository`.
Not financial, so entries can be edited and deleted. No migration.

## Schedules and reminders

`/api/v1/schedules` (see `docs/api_documentation.md`). `SchedulesService` and `SchedulesRepository` read `public.schedules`
(migration 011) and `public.scheduled_payments` as one feed. The repeat arithmetic (`step`, `nextAfter`, `datesBetween`) is
plain calendar maths on `YYYY-MM-DD` and the clock helpers read Asia/Kolkata, so neither depends on the server's time zone.
Creating and editing take an advisory lock so two requests cannot add the same schedule. Nothing here writes to a payment,
bill or ledger table.

## Reports

`/api/v1/reports` (see `docs/api_documentation.md`) adds only what no module calculated: expenses by day or month, a
reconciliation that works each figure out a second way from the raw tables, and the account report and statement. It
writes nothing. The Reports screens read every other figure from the existing endpoints.
