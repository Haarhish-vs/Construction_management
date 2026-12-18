-- OPTIONAL. Run only if Add expense shows "No accounts yet" or "No suppliers yet".
-- Accounts and suppliers get their own screens in Feature 7; until then this adds one of each so a bill can be paid now
-- (needs an account) or paid later (needs a supplier).
--
-- EDIT the three values marked EDIT first. The opening balance is real money: use your true cash-in-hand figure, or 0.
-- Safe to run twice: it adds nothing if an account or supplier with that name already exists.
-- It only inserts rows; it changes no table and deletes nothing.

begin;

insert into public.financial_accounts (account_name, account_type, opening_balance, opening_date)
select 'Cash in hand',          -- EDIT: account name
       'cash',
       0,                       -- EDIT: opening balance in rupees (true figure, or 0)
       current_date
where not exists (select 1 from public.financial_accounts where lower(account_name) = lower('Cash in hand'));

with new_party as (
  insert into public.parties (party_code, party_name, phone)
  select 'SUP-0001', 'First supplier', null        -- EDIT: supplier name (and phone, or null)
  where not exists (select 1 from public.parties where lower(party_name) = lower('First supplier'))
  returning id
)
insert into public.party_role_assignments (party_id, role)
select id, 'supplier' from new_party;

commit;

select (select count(*) from public.financial_accounts) as accounts,
       (select count(*) from public.party_role_assignments where role = 'supplier') as suppliers;
