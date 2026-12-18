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
