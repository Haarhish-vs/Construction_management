-- Migration 010 for the Supabase SQL Editor. Run the whole script at once.
-- What it does: lets an expense have no plot (general company expenses). Nothing is deleted or rewritten.
-- Expected result: recorded 1, plot_required false (the plot is now optional), triggers 68.
-- One transaction: if anything fails, nothing is changed.
begin;
set local lock_timeout = '5s';

do $$
begin
  if not exists (select 1 from public.schema_migrations where version = '009_stage3_financial_rules.sql') then
    raise exception 'Run the previous migration first: 009_stage3_financial_rules.sql';
  end if;
  if exists (select 1 from public.schema_migrations where version = '010_general_expenses.sql') then
    raise exception 'Migration 010 is already recorded';
  end if;
end
$$;

-- Feature 6: a general company expense has no plot (office rent, tools, fuel), so plot_id may be empty.
-- Every other rule is unchanged. Attendance still belongs to a plot, so a labour day always has one.

alter table public.expenses alter column plot_id drop not null;

create function public.check_labour_day_has_plot() returns trigger
language plpgsql set search_path = '' as $$
declare
  p_expense uuid;
begin
  -- Two statements, not one CASE: each table has only one of the two columns.
  if tg_table_name = 'expenses' then
    p_expense := new.id;
  else
    p_expense := new.expense_id;
  end if;
  if exists (select 1 from public.expenses e where e.id = p_expense and e.plot_id is null)
     and exists (select 1 from public.labour_entries l where l.expense_id = p_expense) then
    raise exception 'A labour day with attendance must belong to a plot, not to the company'
      using errcode = 'check_violation';
  end if;
  return null;
end
$$;

create constraint trigger trg_expenses_labour_plot after insert or update on public.expenses
  deferrable initially deferred for each row execute function public.check_labour_day_has_plot();
create constraint trigger trg_labour_entries_plot after insert or update on public.labour_entries
  deferrable initially deferred for each row execute function public.check_labour_day_has_plot();
-- ---- end of 010 ----

insert into public.schema_migrations (version, checksum)
values ('010_general_expenses.sql', 'fc1325df48ceaf5f633891b5543e43aa002bea30eb1542720c9b74a71bf70769');

commit;

select (select count(*) from public.schema_migrations where version = '010_general_expenses.sql') as recorded,
       (select is_nullable = 'NO' from information_schema.columns
          where table_schema = 'public' and table_name = 'expenses' and column_name = 'plot_id') as plot_required,
       (select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid
          where c.relnamespace = 'public'::regnamespace and not t.tgisinternal) as triggers;
