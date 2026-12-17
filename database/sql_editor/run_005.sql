-- Migration 005 for the Supabase SQL Editor. Run the whole script at once.
-- One transaction: if anything fails, nothing is changed.
begin;
set local lock_timeout = '5s';

do $$
begin
  if (select count(*) from public.schema_migrations
      where version in ('002_create_schema_migrations.sql', '003_single_admin_users.sql', '004_drop_obsolete_admins.sql')) <> 3 then
    raise exception 'Migrations 002 to 004 are not all recorded';
  end if;

  if exists (select 1 from public.schema_migrations where version = '005_payments_and_account_integrity.sql') then
    raise exception 'Migration 005 is already recorded';
  end if;

  if exists (select 1 from public.expenses) or exists (select 1 from public.payments)
     or exists (select 1 from public.payment_allocations) or exists (select 1 from public.account_transactions)
     or exists (select 1 from public.account_ledger_entries) or exists (select 1 from public.labour_entries) then
    raise exception 'Finance tables are no longer empty. Stop and review';
  end if;
end
$$;

-- ---- contents of 005_payments_and_account_integrity.sql ----
-- D1-D3: direct, wage and supplier payments, money added to accounts, and the rules that keep them consistent.
-- The finance tables are empty, so the new required columns need no backfill.

-- 1. Columns and constraints ---------------------------------------------------------------------

alter table public.expenses
  add column payment_terms text not null
    constraint expenses_payment_terms_check check (payment_terms in ('paid_now', 'pay_later'));

alter table public.payments
  alter column party_id drop not null,
  add column payment_kind text not null
    constraint payments_kind_check check (payment_kind in ('supplier', 'wage', 'direct')),
  -- supplier: has a supplier. direct: no party. wage: a worker, or nobody when a whole day is paid at once.
  add constraint payments_kind_party_check check (
    (payment_kind = 'supplier' and party_id is not null)
    or (payment_kind = 'direct' and party_id is null)
    or payment_kind = 'wage'
  );

alter table public.account_transactions
  alter column source_account_id drop not null,
  add column money_source text,
  drop constraint account_transactions_transaction_type_check,
  drop constraint account_transactions_check,
  add constraint account_transactions_transaction_type_check check (
    transaction_type in ('supplier_payment', 'wage_payment', 'expense_payment', 'account_transfer', 'money_in')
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
  );

-- 2. Balances ------------------------------------------------------------------------------------
-- A ledger 'debit' is money into the account, a 'credit' is money out of it.

create function public.account_balance(p_account uuid) returns numeric
language sql stable set search_path = '' as $$
  select a.opening_balance + coalesce((
           select sum(case l.entry_type when 'debit' then l.amount else -l.amount end)
           from public.account_ledger_entries l where l.account_id = a.id), 0)
  from public.financial_accounts a where a.id = p_account
$$;

-- The lowest end-of-day balance the account has ever had, so back-dated spending cannot overdraw an earlier day.
create function public.account_lowest_balance(p_account uuid) returns numeric
language sql stable set search_path = '' as $$
  select a.opening_balance + least(0, coalesce((
           select min(d.running) from (
             select sum(sum(case l.entry_type when 'debit' then l.amount else -l.amount end))
                      over (order by l.entry_date) as running
             from public.account_ledger_entries l where l.account_id = a.id
             group by l.entry_date) d), 0))
  from public.financial_accounts a where a.id = p_account
$$;

-- Updating the account row makes concurrent spending from one account wait its turn, at every isolation level.
create function public.guard_account_balance() returns trigger
language plpgsql set search_path = '' as $$
begin
  update public.financial_accounts set updated_at = now() where id = new.account_id;
  if public.account_lowest_balance(new.account_id) < 0 then
    raise exception 'Insufficient balance in account "%" on % or a later date',
      (select account_name from public.financial_accounts where id = new.account_id), new.entry_date
      using errcode = 'check_violation';
  end if;
  return null;
end
$$;

create trigger trg_ledger_balance after insert on public.account_ledger_entries
  for each row execute function public.guard_account_balance();

create function public.guard_opening_balance() returns trigger
language plpgsql set search_path = '' as $$
begin
  if public.account_lowest_balance(new.id) < 0 then
    raise exception 'This opening balance would make account "%" negative', new.account_name
      using errcode = 'check_violation';
  end if;
  return null;
end
$$;

create trigger trg_opening_balance after update of opening_balance on public.financial_accounts
  for each row execute function public.guard_opening_balance();

-- Lock both accounts of a transfer in a fixed order, so opposite transfers cannot deadlock.
create function public.lock_transaction_accounts() returns trigger
language plpgsql set search_path = '' as $$
begin
  perform 1 from public.financial_accounts
    where id in (new.source_account_id, new.destination_account_id)
    order by id for no key update;
  return new;
end
$$;

create trigger trg_account_transactions_lock before insert or update on public.account_transactions
  for each row execute function public.lock_transaction_accounts();

-- Two payments against one bill must not both see the old remaining amount.
create function public.lock_allocated_expense() returns trigger
language plpgsql set search_path = '' as $$
begin
  update public.expenses set updated_at = now() where id = new.expense_id;
  return new;
end
$$;

create trigger trg_allocations_lock before insert or update on public.payment_allocations
  for each row execute function public.lock_allocated_expense();

-- 3. History cannot be rewritten ------------------------------------------------------------------

create function public.reject_change() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception '% records cannot be changed or deleted', tg_table_name using errcode = 'restrict_violation';
end
$$;

create trigger trg_ledger_append_only before update or delete on public.account_ledger_entries
  for each row execute function public.reject_change();
create trigger trg_audit_logs_append_only before update or delete on public.audit_logs
  for each row execute function public.reject_change();

-- Drafts are free to change. A posted record may only be reversed, or have its text fields (the argument) edited.
create function public.guard_posted_record() returns trigger
language plpgsql set search_path = '' as $$
declare
  editable text[];
begin
  if tg_op = 'INSERT' then
    if new.status = 'reversed' then
      raise exception 'A record cannot be created as reversed' using errcode = 'restrict_violation';
    end if;
    return new;
  end if;

  if old.status = 'draft' then
    if tg_op = 'DELETE' then return old; end if;
    if new.status = 'reversed' then
      raise exception 'A draft cannot be reversed' using errcode = 'restrict_violation';
    end if;
    return new;
  end if;

  if tg_op = 'DELETE' then
    raise exception 'A % record in % cannot be deleted', old.status, tg_table_name using errcode = 'restrict_violation';
  end if;

  if new.status <> old.status and not (old.status = 'posted' and new.status = 'reversed') then
    raise exception 'Status cannot change from % to %', old.status, new.status using errcode = 'restrict_violation';
  end if;

  editable := array['status', 'updated_at'] || tg_argv[0]::text[];
  if (to_jsonb(new) - editable) is distinct from (to_jsonb(old) - editable) then
    raise exception 'Financial details of a % record in % cannot be changed', old.status, tg_table_name
      using errcode = 'restrict_violation';
  end if;
  return new;
end
$$;

create trigger trg_expenses_guard before insert or update or delete on public.expenses
  for each row execute function public.guard_posted_record('{notes,description,invoice_number,invoice_date}');
create trigger trg_payments_guard before insert or update or delete on public.payments
  for each row execute function public.guard_posted_record('{notes,description,reference_number}');
create trigger trg_account_transactions_guard before insert or update or delete on public.account_transactions
  for each row execute function public.guard_posted_record('{description}');

create function public.guard_allocation() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op <> 'INSERT' then
    if exists (select 1 from public.payments where id = old.payment_id and status <> 'draft') then
      raise exception 'Allocations of a posted payment cannot be changed or deleted' using errcode = 'restrict_violation';
    end if;
    if tg_op = 'DELETE' then return old; end if;
  end if;
  if exists (select 1 from public.payments where id = new.payment_id and status = 'reversed') then
    raise exception 'Nothing can be allocated to a cancelled payment' using errcode = 'restrict_violation';
  end if;
  return new;
end
$$;

create trigger trg_allocations_guard before insert or update or delete on public.payment_allocations
  for each row execute function public.guard_allocation();

-- Wages are paid against attendance, so the attendance of a posted or cancelled day is locked.
create function public.guard_attendance() returns trigger
language plpgsql set search_path = '' as $$
declare
  expense uuid;
begin
  if tg_table_name = 'labour_entries' then
    expense := old.expense_id;
  else
    select expense_id into expense from public.labour_entries where id = old.labour_entry_id;
  end if;
  if exists (select 1 from public.expenses where id = expense and status <> 'draft') then
    raise exception 'Attendance of a posted day cannot be changed or deleted. Cancel the expense and enter it again'
      using errcode = 'restrict_violation';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$$;

create trigger trg_labour_entries_guard before update or delete on public.labour_entries
  for each row execute function public.guard_attendance();
create trigger trg_labour_entry_workers_guard before update or delete on public.labour_entry_workers
  for each row execute function public.guard_attendance();

-- Every reversal and every later edit is written to audit_logs. The backend sets app.admin_id.
create function public.audit_financial_change() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.status <> 'draft' and (to_jsonb(new) - 'updated_at') is distinct from (to_jsonb(old) - 'updated_at') then
    insert into public.audit_logs (admin_id, action, entity_type, entity_id, old_values, new_values)
    values (
      nullif(current_setting('app.admin_id', true), '')::uuid,
      case when new.status <> old.status then 'reverse' else 'edit' end,
      tg_table_name, new.id, to_jsonb(old), to_jsonb(new)
    );
  end if;
  return null;
end
$$;

create trigger trg_expenses_audit after update on public.expenses
  for each row execute function public.audit_financial_change();
create trigger trg_payments_audit after update on public.payments
  for each row execute function public.audit_financial_change();
create trigger trg_account_transactions_audit after update on public.account_transactions
  for each row execute function public.audit_financial_change();

-- 4. Rules checked at commit, when the whole operation is in place ---------------------------------

create function public.check_expense(p_id uuid) returns void
language plpgsql set search_path = '' as $$
declare
  e public.expenses%rowtype;
  is_labour boolean;
  paid numeric;
begin
  select * into e from public.expenses where id = p_id;
  if not found then return; end if;

  is_labour := exists (select 1 from public.labour_entries where expense_id = p_id);
  select coalesce(sum(a.allocated_amount), 0) into paid
    from public.payment_allocations a join public.payments p on p.id = a.payment_id
    where a.expense_id = p_id and p.status = 'posted';

  if is_labour and e.party_id is not null then
    raise exception 'Expense %: a labour expense cannot have a supplier', e.expense_number using errcode = 'check_violation';
  end if;

  if e.status <> 'posted' then
    if paid <> 0 then
      raise exception 'Expense % is % but still has posted payments', e.expense_number, e.status
        using errcode = 'check_violation';
    end if;
    return;
  end if;

  if is_labour and e.total_amount <> (
       select coalesce(sum(w.wage_amount), 0)
       from public.labour_entries le join public.labour_entry_workers w on w.labour_entry_id = le.id
       where le.expense_id = p_id) then
    raise exception 'Expense %: the amount differs from the total of its wage lines', e.expense_number
      using errcode = 'check_violation';
  end if;

  if paid > e.total_amount then
    raise exception 'Expense %: payments (%) exceed the amount (%)', e.expense_number, paid, e.total_amount
      using errcode = 'check_violation';
  end if;
  if e.payment_terms = 'paid_now' and paid <> e.total_amount then
    raise exception 'Expense % is marked paid now but % of % is paid', e.expense_number, paid, e.total_amount
      using errcode = 'check_violation';
  end if;
  if e.payment_terms = 'pay_later' and e.party_id is null and not is_labour then
    raise exception 'Expense %: pay later needs a supplier, unless it is labour', e.expense_number
      using errcode = 'check_violation';
  end if;
end
$$;

create function public.check_payment(p_id uuid) returns void
language plpgsql set search_path = '' as $$
declare
  p public.payments%rowtype;
  t public.account_transactions%rowtype;
  account_kind text;
  allocated numeric;
  r record;
begin
  select * into p from public.payments where id = p_id;
  if not found then return; end if;
  select * into t from public.account_transactions where payment_id = p_id;

  if p.status = 'draft' then
    if t.id is not null and t.status <> 'draft' then
      raise exception 'Payment % is a draft but its transaction is %', p.payment_number, t.status
        using errcode = 'check_violation';
    end if;
    return;
  end if;

  if t.id is null
     or t.status <> p.status
     or t.source_account_id <> p.account_id
     or t.amount <> p.amount
     or t.transaction_date <> p.payment_date
     or t.transaction_type <> (case p.payment_kind
          when 'supplier' then 'supplier_payment' when 'wage' then 'wage_payment' else 'expense_payment' end) then
    raise exception 'Payment % does not match its account transaction', p.payment_number using errcode = 'check_violation';
  end if;

  -- The rest applies to money that is being spent. A cancellation must never be blocked by later edits.
  if p.status = 'reversed' then return; end if;

  select account_type into account_kind from public.financial_accounts where id = p.account_id;
  if not (case account_kind
       when 'cash' then p.payment_method = 'cash'
       when 'upi' then p.payment_method = 'upi'
       when 'bank' then p.payment_method in ('bank', 'cheque')
       else p.payment_method = 'other'
     end) then
    raise exception 'Payment %: method "%" does not fit a % account', p.payment_number, p.payment_method, account_kind
      using errcode = 'check_violation';
  end if;

  select coalesce(sum(allocated_amount), 0) into allocated from public.payment_allocations where payment_id = p_id;
  if allocated <> p.amount then
    raise exception 'Payment %: % allocated of %', p.payment_number, allocated, p.amount using errcode = 'check_violation';
  end if;

  for r in
    select a.allocated_amount, e.id, e.party_id, e.total_amount, e.expense_number,
           exists (select 1 from public.labour_entries le where le.expense_id = e.id) as is_labour
    from public.payment_allocations a join public.expenses e on e.id = a.expense_id
    where a.payment_id = p_id
  loop
    if p.payment_kind = 'supplier' and r.party_id is distinct from p.party_id then
      raise exception 'Payment %: expense % belongs to another supplier or none', p.payment_number, r.expense_number
        using errcode = 'check_violation';
    elsif p.payment_kind = 'direct' and (r.party_id is not null or r.is_labour) then
      raise exception 'Payment %: a direct payment cannot pay a supplier bill or wages', p.payment_number
        using errcode = 'check_violation';
    elsif p.payment_kind = 'wage' then
      if not r.is_labour then
        raise exception 'Payment %: a wage payment can only pay a labour expense', p.payment_number
          using errcode = 'check_violation';
      end if;
      if p.party_id is null then
        if r.allocated_amount <> r.total_amount then
          raise exception 'Payment %: without a named worker the whole day must be paid', p.payment_number
            using errcode = 'check_violation';
        end if;
      elsif (
        select coalesce(sum(a2.allocated_amount), 0)
        from public.payment_allocations a2 join public.payments p2 on p2.id = a2.payment_id
        where a2.expense_id = r.id and p2.party_id = p.party_id and p2.payment_kind = 'wage' and p2.status = 'posted'
      ) > (
        select coalesce(sum(w.wage_amount), 0)
        from public.labour_entries le
        join public.labour_entry_workers w on w.labour_entry_id = le.id
        join public.labour_workers lw on lw.id = w.worker_id
        where le.expense_id = r.id and lw.party_id = p.party_id
      ) then
        raise exception 'Payment %: more than this worker''s unpaid wage', p.payment_number using errcode = 'check_violation';
      end if;
    end if;
  end loop;
end
$$;

-- The ledger must hold exactly the entries the transaction calls for: posting, plus their opposites if reversed.
create function public.check_transaction(p_id uuid) returns void
language plpgsql set search_path = '' as $$
declare
  t public.account_transactions%rowtype;
  wrong boolean;
begin
  select * into t from public.account_transactions where id = p_id;
  if not found then return; end if;

  with posting(account_id, entry_type) as (
    select t.source_account_id, 'credit' where t.source_account_id is not null
    union all
    select t.destination_account_id, 'debit' where t.destination_account_id is not null
  ),
  expected as (
    select account_id, entry_type, t.amount as amount from posting where t.status <> 'draft'
    union all
    select account_id, case entry_type when 'debit' then 'credit' else 'debit' end, t.amount
    from posting where t.status = 'reversed'
  ),
  actual as (
    select account_id, entry_type, amount from public.account_ledger_entries where transaction_id = t.id
  )
  select exists (select * from expected except select * from actual)
      or exists (select * from actual except select * from expected)
      or exists (
        select 1 from public.account_ledger_entries l join posting s using (account_id, entry_type)
        where l.transaction_id = t.id and l.entry_date <> t.transaction_date)
  into wrong;

  if wrong then
    raise exception 'Ledger entries of transaction % do not match its % status', t.transaction_number, t.status
      using errcode = 'check_violation';
  end if;

  if t.status = 'posted' and t.transaction_date > (now() at time zone 'Asia/Kolkata')::date then
    raise exception 'Transaction %: money cannot be posted with a future date', t.transaction_number
      using errcode = 'check_violation';
  end if;

  if exists (
       select 1 from public.account_ledger_entries l
       where l.transaction_id = t.id and l.entry_date < t.transaction_date) then
    raise exception 'Transaction %: a cancellation cannot be dated before the original', t.transaction_number
      using errcode = 'check_violation';
  end if;

  if t.payment_id is not null
     and (select status from public.payments where id = t.payment_id) <> t.status then
    raise exception 'Transaction % and its payment have different statuses', t.transaction_number
      using errcode = 'check_violation';
  end if;
end
$$;

create function public.run_financial_checks() returns trigger
language plpgsql set search_path = '' as $$
declare
  payment uuid;
begin
  case tg_table_name
    when 'expenses' then
      perform public.check_expense(new.id);
    when 'labour_entries' then
      perform public.check_expense(new.expense_id);
    when 'labour_entry_workers' then
      perform public.check_expense(expense_id) from public.labour_entries where id = new.labour_entry_id;
    when 'account_ledger_entries' then
      perform public.check_transaction(new.transaction_id);
    when 'payment_allocations' then
      perform public.check_payment(new.payment_id);
      perform public.check_expense(new.expense_id);
    else
      if tg_table_name = 'payments' then
        payment := new.id;
      else
        perform public.check_transaction(new.id);
        payment := new.payment_id;
      end if;
      perform public.check_payment(payment);
      perform public.check_expense(expense_id) from public.payment_allocations where payment_id = payment;
  end case;
  return null;
end
$$;

create constraint trigger trg_expenses_check after insert or update on public.expenses
  deferrable initially deferred for each row execute function public.run_financial_checks();
create constraint trigger trg_labour_entries_check after insert or update on public.labour_entries
  deferrable initially deferred for each row execute function public.run_financial_checks();
create constraint trigger trg_labour_entry_workers_check after insert or update on public.labour_entry_workers
  deferrable initially deferred for each row execute function public.run_financial_checks();
create constraint trigger trg_payments_check after insert or update on public.payments
  deferrable initially deferred for each row execute function public.run_financial_checks();
create constraint trigger trg_allocations_check after insert or update on public.payment_allocations
  deferrable initially deferred for each row execute function public.run_financial_checks();
create constraint trigger trg_account_transactions_check after insert or update on public.account_transactions
  deferrable initially deferred for each row execute function public.run_financial_checks();
create constraint trigger trg_ledger_check after insert on public.account_ledger_entries
  deferrable initially deferred for each row execute function public.run_financial_checks();

-- 5. Only the backend may call the helpers ---------------------------------------------------------

revoke execute on function public.account_balance(uuid), public.account_lowest_balance(uuid), public.check_expense(uuid),
  public.check_payment(uuid), public.check_transaction(uuid) from public, anon, authenticated;
-- ---- end of 005 ----

insert into public.schema_migrations (version, checksum)
values ('005_payments_and_account_integrity.sql', 'd3eef7b282f3c91e241c20d0e339beeb971d9bf95b5034c64c35627f6ab8d2fa');

commit;

select (select count(*) from public.schema_migrations where version like '005%') as recorded,
       (select count(*) from pg_tables where schemaname = 'public') as tables,
       (select count(*) from information_schema.columns where table_schema = 'public'
          and column_name in ('payment_terms', 'payment_kind', 'money_source')) as new_columns,
       (select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid
          where c.relnamespace = 'public'::regnamespace and not t.tgisinternal) as triggers;
