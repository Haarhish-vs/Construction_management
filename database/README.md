# Database

PostgreSQL is hosted on Supabase. The backend connects with `DATABASE_URL` from
`backend/.env` (see `backend/.env.example`). The mobile app's local database will use Drift (SQLite).

## Setup

1. Run `migrations/001_create_admins.sql` in the Supabase SQL editor.
2. In `backend/`, run `npm run db:check`, then `npm run seed:admin`.

The seed files in `seeds/` are empty placeholders.
