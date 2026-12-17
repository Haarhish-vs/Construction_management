-- Allows at most one row in admin_users: every row has the same index value.
create unique index admin_users_single_row on public.admin_users ((true));
