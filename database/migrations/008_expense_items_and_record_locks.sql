-- D10 (expense total equals its items) and the rest of D11 (posted records cannot be edited or deleted).

-- Items and attendance can only be written while their expense is a draft. The backend therefore saves an
-- expense as a draft, adds its lines and then posts it, all in one transaction.
create function public.guard_expense_lines() returns trigger
language plpgsql set search_path = '' as $$
declare
  expense uuid;
  expense_status text;
  parents uuid[] := '{}';
begin
  if tg_table_name = 'labour_entry_workers' then
    if tg_op <> 'INSERT' then
      parents := parents || (select expense_id from public.labour_entries where id = old.labour_entry_id);
    end if;
    if tg_op <> 'DELETE' then
      parents := parents || (select expense_id from public.labour_entries where id = new.labour_entry_id);
    end if;
  else
    if tg_op <> 'INSERT' then parents := parents || old.expense_id; end if;
    if tg_op <> 'DELETE' then parents := parents || new.expense_id; end if;
  end if;

  foreach expense in array parents loop
    -- Locked, so the expense cannot be posted while a line is being written.
    select status into expense_status from public.expenses where id = expense for no key update;
    if expense_status <> 'draft' then
      raise exception 'Items and attendance can only be changed while the expense is a draft. Cancel a posted expense and enter it again'
        using errcode = 'restrict_violation';
    end if;
  end loop;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$$;

-- Replaces the narrower rule from 005, which did not cover new lines.
drop trigger trg_labour_entries_guard on public.labour_entries;
drop trigger trg_labour_entry_workers_guard on public.labour_entry_workers;
drop function public.guard_attendance();

create trigger trg_expense_items_guard before insert or update or delete on public.expense_items
  for each row execute function public.guard_expense_lines();
create trigger trg_labour_entries_guard before insert or update or delete on public.labour_entries
  for each row execute function public.guard_expense_lines();
create trigger trg_labour_entry_workers_guard before insert or update or delete on public.labour_entry_workers
  for each row execute function public.guard_expense_lines();

-- D10: a posted bill has at least one item and its amount is their sum. Labour is totalled from attendance (005).
create function public.check_expense_items(p_expense uuid) returns void
language plpgsql set search_path = '' as $$
declare
  e public.expenses%rowtype;
  item_count bigint;
  item_total numeric;
begin
  select * into e from public.expenses where id = p_expense;
  if not found or e.status <> 'posted' then return; end if;

  select count(*), coalesce(sum(line_total), 0) into item_count, item_total
    from public.expense_items where expense_id = p_expense;

  if exists (select 1 from public.labour_entries where expense_id = p_expense) then
    if item_count > 0 then
      raise exception 'Expense %: a labour expense cannot also have items', e.expense_number
        using errcode = 'check_violation';
    end if;
  elsif item_count = 0 then
    raise exception 'Expense %: a bill needs at least one item', e.expense_number using errcode = 'check_violation';
  elsif item_total <> e.total_amount then
    raise exception 'Expense %: the amount (%) differs from the total of its items (%)',
      e.expense_number, e.total_amount, item_total using errcode = 'check_violation';
  end if;
end
$$;

create function public.run_expense_items_check() returns trigger
language plpgsql set search_path = '' as $$
begin
  perform public.check_expense_items(new.id);
  return null;
end
$$;

create constraint trigger trg_expenses_items after insert or update on public.expenses
  deferrable initially deferred for each row execute function public.run_expense_items_check();

-- D11: the type of an account that has entries decides which payment methods its history used.
create function public.guard_account_type() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.account_type <> old.account_type
     and exists (select 1 from public.account_ledger_entries where account_id = old.id) then
    raise exception 'Account "%" has entries, so its type cannot change', old.account_name
      using errcode = 'restrict_violation';
  end if;
  return new;
end
$$;

create trigger trg_account_type before update of account_type on public.financial_accounts
  for each row execute function public.guard_account_type();

-- D11: TRUNCATE skips row triggers, so it needs its own guard.
create trigger trg_expenses_no_truncate before truncate on public.expenses
  for each statement execute function public.reject_change();
create trigger trg_expense_items_no_truncate before truncate on public.expense_items
  for each statement execute function public.reject_change();
create trigger trg_labour_entries_no_truncate before truncate on public.labour_entries
  for each statement execute function public.reject_change();
create trigger trg_labour_entry_workers_no_truncate before truncate on public.labour_entry_workers
  for each statement execute function public.reject_change();
create trigger trg_payments_no_truncate before truncate on public.payments
  for each statement execute function public.reject_change();
create trigger trg_payment_allocations_no_truncate before truncate on public.payment_allocations
  for each statement execute function public.reject_change();
create trigger trg_account_transactions_no_truncate before truncate on public.account_transactions
  for each statement execute function public.reject_change();
create trigger trg_ledger_no_truncate before truncate on public.account_ledger_entries
  for each statement execute function public.reject_change();
create trigger trg_audit_logs_no_truncate before truncate on public.audit_logs
  for each statement execute function public.reject_change();

revoke execute on function public.check_expense_items(uuid) from public, anon, authenticated;
