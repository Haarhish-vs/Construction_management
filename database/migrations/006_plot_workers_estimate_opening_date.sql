-- D4 (workers belong to a plot), D5 (final estimate), D6 (account opening date), D13 (expense date index).

-- D4: a worker is added to one plot. There are no workers yet, so the column can be required at once.
alter table public.labour_workers
  add column plot_id uuid not null
    constraint labour_workers_plot_id_fkey references public.plots (id) on delete restrict;
create index idx_labour_workers_plot on public.labour_workers (plot_id);

-- D5: optional, so empty means "not given" rather than zero.
alter table public.plots
  add column final_estimate numeric(14, 2)
    constraint plots_final_estimate_check check (final_estimate >= 0);

-- D6: the date the opening balance applies from. Existing and new accounts default to today (India time).
alter table public.financial_accounts
  add column opening_date date not null default ((now() at time zone 'Asia/Kolkata')::date);

create function public.guard_opening_date() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.opening_date > (now() at time zone 'Asia/Kolkata')::date then
    raise exception 'The opening date of account "%" cannot be in the future', new.account_name
      using errcode = 'check_violation';
  end if;
  if exists (select 1 from public.account_ledger_entries
             where account_id = new.id and entry_date < new.opening_date) then
    raise exception 'Account "%" already has entries before %', new.account_name, new.opening_date
      using errcode = 'check_violation';
  end if;
  return new;
end
$$;

create trigger trg_opening_date before insert or update of opening_date on public.financial_accounts
  for each row execute function public.guard_opening_date();

-- Money cannot move in an account before the account was opened.
create function public.guard_entry_date() returns trigger
language plpgsql set search_path = '' as $$
declare
  a public.financial_accounts%rowtype;
begin
  -- Locked so that the opening date cannot be moved while this entry is being written.
  select * into a from public.financial_accounts where id = new.account_id for no key update;
  if new.entry_date < a.opening_date then
    raise exception 'Account "%" opened on %; an entry cannot be dated %', a.account_name, a.opening_date, new.entry_date
      using errcode = 'check_violation';
  end if;
  return new;
end
$$;

create trigger trg_ledger_entry_date before insert on public.account_ledger_entries
  for each row execute function public.guard_entry_date();

-- D13: date filters across all plots. The existing (plot_id, expense_date) index only helps within one plot.
create index idx_expenses_date on public.expenses (expense_date desc);
