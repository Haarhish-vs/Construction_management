-- Migration 009 for the Supabase SQL Editor. Run the whole script at once.
-- Expected result: recorded 1, tables 27, columns 255, triggers 66.
-- One transaction: if anything fails, nothing is changed.
begin;
set local lock_timeout = '5s';

do $$
begin
  if not exists (select 1 from public.schema_migrations where version = '008_expense_items_and_record_locks.sql') then
    raise exception 'Run the previous migration first: 008_expense_items_and_record_locks.sql';
  end if;
  if exists (select 1 from public.schema_migrations where version = '009_stage3_financial_rules.sql') then
    raise exception 'Migration 009 is already recorded';
  end if;
  if exists (select 1 from public.expenses) or exists (select 1 from public.payments) or exists (select 1 from public.account_transactions) then
    raise exception 'Expected no rows in expenses, payments, account_transactions. Stop and review';
  end if;
end
$$;

-- ---- contents of 009_stage3_financial_rules.sql ----
-- Stage 3 rules: the four gaps found in the audit, supplier reminders that complete themselves, and opening balances
-- that are corrected by an adjustment instead of being edited.

-- 1. A bill cannot be dated in the future, be zero rupees, or be in a worker's name ----------------

-- Checked once, when the expense is posted. A labour day with everyone absent is the only zero total allowed.
create function public.check_new_expense() returns trigger
language plpgsql set search_path = '' as $$
declare
  e public.expenses%rowtype;
begin
  if tg_op = 'UPDATE' then
    if old.status <> 'draft' then return null; end if;
  end if;
  select * into e from public.expenses where id = new.id;
  if not found or e.status <> 'posted' then return null; end if;

  if e.expense_date > (now() at time zone 'Asia/Kolkata')::date then
    raise exception 'Expense %: an expense cannot be dated in the future', e.expense_number
      using errcode = 'check_violation';
  end if;
  if e.total_amount <= 0 and not exists (select 1 from public.labour_entries where expense_id = e.id) then
    raise exception 'Expense %: the amount of a bill must be more than zero', e.expense_number
      using errcode = 'check_violation';
  end if;
  if e.party_id is not null and not exists (
       select 1 from public.party_role_assignments
       where party_id = e.party_id and role in ('supplier', 'contractor')) then
    raise exception 'Expense %: a bill can only be in the name of a supplier or contractor', e.expense_number
      using errcode = 'check_violation';
  end if;
  return null;
end
$$;

create constraint trigger trg_expenses_new after insert or update on public.expenses
  deferrable initially deferred for each row execute function public.check_new_expense();

-- 2. A bill cannot be paid before its date, which would be a supplier advance ----------------------

create function public.check_payment_dates() returns trigger
language plpgsql set search_path = '' as $$
declare
  r record;
begin
  select p.payment_number, e.expense_number into r
    from public.payment_allocations a
    join public.payments p on p.id = a.payment_id
    join public.expenses e on e.id = a.expense_id
    where p.status = 'posted' and p.payment_date < e.expense_date
      and case tg_table_name
            when 'payments' then p.id = new.id
            when 'expenses' then e.id = new.id
            else a.id = new.id
          end
    limit 1;
  if found then
    raise exception 'Payment % is dated before the bill % it pays', r.payment_number, r.expense_number
      using errcode = 'check_violation';
  end if;
  return null;
end
$$;

create constraint trigger trg_payments_dates after insert or update on public.payments
  deferrable initially deferred for each row execute function public.check_payment_dates();
create constraint trigger trg_allocations_dates after insert or update on public.payment_allocations
  deferrable initially deferred for each row execute function public.check_payment_dates();
create constraint trigger trg_expenses_dates after insert or update on public.expenses
  deferrable initially deferred for each row execute function public.check_payment_dates();

-- 3. Supplier reminders complete themselves when nothing is owed -----------------------------------

-- Filled only when the database completed the reminder, so a cancelled payment can bring it back.
alter table public.scheduled_payments add column auto_completed_at timestamptz;

create function public.supplier_outstanding(p_party uuid) returns numeric
language sql stable set search_path = '' as $$
  select coalesce(sum(e.total_amount - coalesce((
           select sum(a.allocated_amount)
           from public.payment_allocations a join public.payments p on p.id = a.payment_id
           where a.expense_id = e.id and p.status = 'posted'), 0)), 0)
  from public.expenses e where e.party_id = p_party and e.status = 'posted'
$$;

create function public.complete_supplier_reminders(p_party uuid) returns void
language plpgsql set search_path = '' as $$
begin
  -- Updating the supplier row makes two operations that settle the last two bills wait for each other.
  update public.parties set updated_at = now() where id = p_party;
  if public.supplier_outstanding(p_party) = 0 then
    update public.scheduled_payments
      set status = 'paid', auto_completed_at = clock_timestamp(), updated_at = now()
      where party_id = p_party and status in ('pending', 'due');
  end if;
end
$$;

create function public.sync_reminders_for_payment() returns trigger
language plpgsql set search_path = '' as $$
declare
  p public.payments%rowtype;
  previous text;
begin
  if tg_op = 'UPDATE' then previous := old.status; end if;
  select * into p from public.payments where id = new.id;
  if not found or p.payment_kind <> 'supplier' then return null; end if;

  if p.status = 'posted' and coalesce(previous, 'draft') = 'draft' then
    -- A paid-now purchase never changed what was owed, so it leaves reminders alone.
    if exists (select 1 from public.payment_allocations a join public.expenses e on e.id = a.expense_id
               where a.payment_id = p.id and e.payment_terms = 'pay_later') then
      perform public.complete_supplier_reminders(p.party_id);
    end if;
  elsif p.status = 'reversed' and previous = 'posted' then
    update public.parties set updated_at = now() where id = p.party_id;
    if public.supplier_outstanding(p.party_id) > 0 then
      update public.scheduled_payments
        set status = 'pending', auto_completed_at = null, updated_at = now()
        where party_id = p.party_id and status = 'paid'
          and auto_completed_at >= coalesce(p.posted_at, p.created_at);
    end if;
  end if;
  return null;
end
$$;

create constraint trigger trg_payments_reminders after insert or update on public.payments
  deferrable initially deferred for each row execute function public.sync_reminders_for_payment();

create function public.sync_reminders_for_cancelled_bill() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.status = 'posted' and new.status = 'reversed'
     and new.payment_terms = 'pay_later' and new.party_id is not null then
    perform public.complete_supplier_reminders(new.party_id);
  end if;
  return null;
end
$$;

create constraint trigger trg_expenses_reminders after update on public.expenses
  deferrable initially deferred for each row execute function public.sync_reminders_for_cancelled_bill();

-- 4. Opening balances are locked once used; corrections are adjustments -----------------------------

create function public.guard_opening_balance_lock() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.opening_balance <> old.opening_balance
     and exists (select 1 from public.account_ledger_entries where account_id = old.id) then
    raise exception 'Account "%" has entries, so its opening balance is locked. Record a balance adjustment instead',
      old.account_name using errcode = 'restrict_violation';
  end if;
  return new;
end
$$;

create trigger trg_opening_balance_lock before update of opening_balance on public.financial_accounts
  for each row execute function public.guard_opening_balance_lock();

-- An adjustment moves one account up (destination) or down (source) and must say why.
alter table public.account_transactions
  drop constraint account_transactions_transaction_type_check,
  drop constraint account_transactions_check,
  add constraint account_transactions_transaction_type_check check (
    transaction_type in ('supplier_payment', 'wage_payment', 'expense_payment', 'account_transfer', 'money_in',
                         'balance_adjustment')
  ),
  add constraint account_transactions_check check (
    (transaction_type in ('supplier_payment', 'wage_payment', 'expense_payment')
      and payment_id is not null and source_account_id is not null
      and destination_account_id is null and money_source is null)
    or (transaction_type = 'account_transfer'
      and payment_id is null and source_account_id is not null and destination_account_id is not null
      and source_account_id <> destination_account_id and money_source is null)
    or (transaction_type = 'money_in'
      and payment_id is null and source_account_id is null and destination_account_id is not null
      and money_source is not null and btrim(money_source) <> '')
    or (transaction_type = 'balance_adjustment'
      and payment_id is null and money_source is null
      and (source_account_id is null) <> (destination_account_id is null)
      and description is not null and btrim(description) <> '')
  );

-- Cancelling and editing are already audited (005); this records the adjustment itself.
create function public.audit_balance_adjustment() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if old.status <> 'draft' then return null; end if;
  end if;
  if new.transaction_type = 'balance_adjustment' and new.status = 'posted' then
    insert into public.audit_logs (admin_id, action, entity_type, entity_id, new_values)
    values (nullif(current_setting('app.admin_id', true), '')::uuid, 'adjust', tg_table_name, new.id, to_jsonb(new));
  end if;
  return null;
end
$$;

create trigger trg_account_adjustment_audit after insert or update on public.account_transactions
  for each row execute function public.audit_balance_adjustment();

-- 5. Only the backend may call the helpers ----------------------------------------------------------

revoke execute on function public.supplier_outstanding(uuid), public.complete_supplier_reminders(uuid)
  from public, anon, authenticated;
-- ---- end of 009 ----

insert into public.schema_migrations (version, checksum)
values ('009_stage3_financial_rules.sql', '1898cd6bc6b1421da1302fdf4f2bb715dc64a99a0f4d07dab366bc743353c37c');

commit;

select (select count(*) from public.schema_migrations where version = '009_stage3_financial_rules.sql') as recorded,
       (select count(*) from pg_tables where schemaname = 'public') as tables,
       (select count(*) from information_schema.columns where table_schema = 'public') as columns,
       (select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid
          where c.relnamespace = 'public'::regnamespace and not t.tgisinternal) as triggers;
