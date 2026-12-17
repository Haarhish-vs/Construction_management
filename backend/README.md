# Backend

Node.js 22, Express 5 and TypeScript, with PostgreSQL on Supabase through `pg`. API prefix `/api/v1`, port 5000.
All financial writes go through this server. Money rules: [`docs/financial_logic.md`](../docs/financial_logic.md).
API conventions: [`docs/api_documentation.md`](../docs/api_documentation.md).

## Status

Stage 4 (backend foundation) is complete and approved, 2026-12-18. No feature modules and no login yet.

| Check, last run 2026-12-18 | Result |
|---|---|
| `npm run typecheck`, `lint`, `build` | Pass |
| `npm test` | 20 of 20 |
| `npm run test:db` | 12 of 12 |
| `npm run db:test` | 221 of 221 |
| `npm audit` | No findings |
| Flutter `analyze` and Android debug build | Pass (there are no Flutter tests yet) |

Open before production: save the database certificate (below), and reset any secret that has been shared in chat.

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
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | no | Not used by the server. Never put the key in Flutter |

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
  config/          environment rules, connection pool, Supabase client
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
