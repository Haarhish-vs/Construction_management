-- Records which migrations have been applied. Also registers the history that predates tracking.
create table public.schema_migrations (
  version    text primary key,
  checksum   text not null,
  applied_at timestamptz not null default now()
);

-- Only the backend (table owner) may read or change the history.
alter table public.schema_migrations enable row level security;
revoke all on table public.schema_migrations from anon, authenticated;

-- Already in the database: recorded here, never run again.
insert into public.schema_migrations (version, checksum, applied_at) values
  ('live_schema_2026-12-18.sql', '97f1137c9e12c57e0ed89ad7d36955ceb56be106b6a045f9c48c54a0e15cfe29', now()),
  ('001_create_admins.sql', '143cf9bfb665cd2e00ab4c2922b856a9b121d464bc3b06b382acd9c425c209a1', '2026-12-17 19:30:07+05:30');
