-- The single administrator account. Passwords are stored as bcrypt hashes.
create table if not exists public.admins (
  id bigint generated always as identity primary key,
  email text not null check (email = lower(email)),
  password_hash text not null,
  created_at timestamptz not null default now()
);

-- Every row has the same index value, so a second admin cannot be inserted.
create unique index if not exists admins_single_row on public.admins ((true));

-- No policies: Supabase's public API cannot read this table. The backend connects as the table owner.
alter table public.admins enable row level security;
