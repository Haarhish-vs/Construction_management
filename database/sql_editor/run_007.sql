-- Migration 007 for the Supabase SQL Editor. Run the whole script at once.
-- One transaction: if anything fails, nothing is changed.
begin;
set local lock_timeout = '5s';

do $$
begin
  if not exists (select 1 from public.schema_migrations where version = '006_plot_workers_estimate_opening_date.sql') then
    raise exception 'Run the previous migration first: 006_plot_workers_estimate_opening_date.sql';
  end if;
  if exists (select 1 from public.schema_migrations where version = '007_attendance_rules.sql') then
    raise exception 'Migration 007 is already recorded';
  end if;
  if exists (select 1 from public.labour_entry_workers) then
    raise exception 'Expected no rows in labour_entry_workers. Stop and review';
  end if;
end
$$;

-- ---- contents of 007_attendance_rules.sql ----
-- D7 (wage can be edited) and D8 (no duplicate attendance), plus the worker-plot rule for D4.

-- D7: wage_amount stops being calculated by the database and becomes a stored, editable amount.
-- daily_wage_snapshot keeps the worker's rate; attendance_units stays calculated.
alter table public.labour_entry_workers
  alter column wage_amount drop expression,
  alter column wage_amount set not null,
  add constraint labour_entry_workers_wage_amount_check check (
    wage_amount >= 0 and (attendance_status <> 'absent' or wage_amount = 0)
  );

-- Fills in the usual wage when none is given. Also takes a lock on the worker for the duplicate check.
create function public.prepare_attendance_line() returns trigger
language plpgsql set search_path = '' as $$
declare
  usual numeric := round(new.daily_wage_snapshot
    * case new.attendance_status when 'full_day' then 1 when 'half_day' then 0.5 else 0 end, 2);
begin
  if tg_op = 'INSERT' then
    new.wage_amount := coalesce(new.wage_amount, usual);
  elsif new.wage_amount is null
     or (new.wage_amount = old.wage_amount
         and (new.attendance_status, new.daily_wage_snapshot)
             is distinct from (old.attendance_status, old.daily_wage_snapshot)) then
    new.wage_amount := usual;
  end if;
  -- Two entries for one worker must not be written at the same time.
  update public.labour_workers set updated_at = now() where id = new.worker_id;
  return new;
end
$$;

create trigger trg_labour_entry_workers_prepare before insert or update on public.labour_entry_workers
  for each row execute function public.prepare_attendance_line();

-- A worker's plot and identity are part of their attendance history.
create function public.guard_worker_history() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (new.plot_id <> old.plot_id or new.party_id <> old.party_id)
     and exists (select 1 from public.labour_entry_workers where worker_id = old.id) then
    raise exception 'Worker % has attendance, so their plot and identity cannot change', old.worker_code
      using errcode = 'restrict_violation';
  end if;
  return new;
end
$$;

create trigger trg_labour_workers_history before update of plot_id, party_id on public.labour_workers
  for each row execute function public.guard_worker_history();

create function public.check_attendance(p_expense uuid) returns void
language plpgsql set search_path = '' as $$
declare
  e public.expenses%rowtype;
  l public.labour_entries%rowtype;
  r record;
begin
  select * into e from public.expenses where id = p_expense;
  if not found or e.status = 'reversed' then return; end if;
  select * into l from public.labour_entries where expense_id = p_expense;
  if not found then return; end if;

  if l.entry_date <> e.expense_date then
    raise exception 'Expense %: the attendance date differs from the expense date', e.expense_number
      using errcode = 'check_violation';
  end if;

  for r in
    select w.worker_id, lw.worker_code, lw.plot_id
    from public.labour_entry_workers w join public.labour_workers lw on lw.id = w.worker_id
    where w.labour_entry_id = l.id
  loop
    if r.plot_id <> e.plot_id then
      raise exception 'Worker % belongs to another plot', r.worker_code using errcode = 'check_violation';
    end if;
    if exists (
      select 1
      from public.labour_entry_workers w2
      join public.labour_entries l2 on l2.id = w2.labour_entry_id
      join public.expenses e2 on e2.id = l2.expense_id
      where w2.worker_id = r.worker_id and l2.entry_date = l.entry_date and l2.id <> l.id and e2.status <> 'reversed'
    ) then
      raise exception 'Worker % already has attendance on %', r.worker_code, l.entry_date
        using errcode = 'check_violation';
    end if;
  end loop;
end
$$;

create function public.run_attendance_check() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_table_name = 'expenses' then
    perform public.check_attendance(new.id);
  elsif tg_table_name = 'labour_entries' then
    perform public.check_attendance(new.expense_id);
  else
    perform public.check_attendance(expense_id) from public.labour_entries where id = new.labour_entry_id;
  end if;
  return null;
end
$$;

create constraint trigger trg_expenses_attendance after insert or update on public.expenses
  deferrable initially deferred for each row execute function public.run_attendance_check();
create constraint trigger trg_labour_entries_attendance after insert or update on public.labour_entries
  deferrable initially deferred for each row execute function public.run_attendance_check();
create constraint trigger trg_labour_entry_workers_attendance after insert or update on public.labour_entry_workers
  deferrable initially deferred for each row execute function public.run_attendance_check();

revoke execute on function public.check_attendance(uuid) from public, anon, authenticated;
-- ---- end of 007 ----

insert into public.schema_migrations (version, checksum)
values ('007_attendance_rules.sql', 'f2475884fb715861ec44d97ae55b3ef226b362e1ad8481eeff95ed35d4945deb');

commit;

select (select count(*) from public.schema_migrations where version = '007_attendance_rules.sql') as recorded,
       (select count(*) from pg_tables where schemaname = 'public') as tables,
       (select count(*) from information_schema.columns where table_schema = 'public') as columns,
       (select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid
          where c.relnamespace = 'public'::regnamespace and not t.tgisinternal) as triggers;
