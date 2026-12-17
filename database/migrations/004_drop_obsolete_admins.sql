-- Removes public.admins, the duplicate created by 001. The real account lives in public.admin_users.
-- Stops without changing anything if a check fails.
do $$
begin
  if not exists (select 1 from public.admin_users where is_active) then
    raise exception 'No active admin in admin_users';
  end if;

  if (select count(*) from public.admins) > 1 then
    raise exception 'admins holds more rows than expected';
  end if;

  if exists (select 1 from pg_constraint where confrelid = 'public.admins'::regclass) then
    raise exception 'A foreign key references admins';
  end if;

  if exists (select 1 from pg_trigger where tgrelid = 'public.admins'::regclass and not tgisinternal) then
    raise exception 'admins has a trigger';
  end if;

  -- Function bodies are plain text, so DROP ... RESTRICT cannot see them.
  if exists (select 1 from pg_proc where prosrc ~* '\madmins\M') then
    raise exception 'A function mentions admins';
  end if;
end
$$;

-- RESTRICT also refuses if a view or any other object depends on the table.
drop table public.admins restrict;
