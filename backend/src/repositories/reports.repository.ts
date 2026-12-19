// The report figures that no other module already calculates. Everything else in the Reports screens comes from the
// existing endpoints (expenses summary, labour, suppliers, plots, schedules) so no rule is written twice.
// Every formula is in docs/financial_logic.md (4.1 accounts, 4.2 bills and suppliers, 4.3 wages, 4.4 spending).
import { BaseRepository } from "./base.repository.js";
import type { Row } from "./plots.repository.js";

const money = (expression: string) => `(${expression})::numeric(20,2)::text`;

// A ledger entry is a posting, or the reversal of one: the second entry on the same account of the same transaction.
const LEDGER = `
  select l.account_id, l.entry_type, l.amount, l.entry_date, l.created_at, l.id, l.transaction_id,
         t.transaction_type as ttype,
         row_number() over (partition by l.transaction_id, l.account_id order by l.created_at, l.id) > 1 as reversal
  from public.account_ledger_entries l join public.account_transactions t on t.id = l.transaction_id`;

export class ReportsRepository extends BaseRepository {
  /** Posted expenses by day or month of the expense date (not the payment date), paid or unpaid. */
  async series(by: "day" | "month", plotId: string | undefined, from: string | undefined, to: string | undefined) {
    const format = by === "day" ? "YYYY-MM-DD" : "YYYY-MM";
    return this.many<Row>(
      `select to_char(e.expense_date, '${format}') as period, ${money("sum(e.total_amount)")} as amount,
              count(*)::int as count
       from public.expenses e
       where e.status = 'posted'
         and ($1::text is null or ($1 = 'general' and e.plot_id is null) or e.plot_id::text = $1)
         and ($2::date is null or e.expense_date >= $2) and ($3::date is null or e.expense_date <= $3)
       group by 1 order by 1`,
      [plotId ?? null, from ?? null, to ?? null],
    );
  }

  /** Overall spending, and the same spending split into plots and the company, worked out apart from each other. */
  async spending(from: string | undefined, to: string | undefined) {
    const params = [from ?? null, to ?? null];
    const range = "e.status = 'posted' and ($1::date is null or e.expense_date >= $1) and ($2::date is null or e.expense_date <= $2)";
    const overall = await this.one<{ amount: string; count: number }>(
      `select ${money("coalesce(sum(e.total_amount), 0)")} as amount, count(*)::int as count from public.expenses e where ${range}`,
      params,
    );
    const plots = await this.many<{ plotId: string; name: string; amount: string; count: number }>(
      `select p.id as "plotId", p.plot_name as name, ${money("sum(e.total_amount)")} as amount, count(*)::int as count
       from public.expenses e join public.plots p on p.id = e.plot_id where ${range}
       group by p.id order by sum(e.total_amount) desc, p.plot_name`,
      params,
    );
    const general = await this.one<{ amount: string; count: number }>(
      `select ${money("coalesce(sum(e.total_amount), 0)")} as amount, count(*)::int as count
       from public.expenses e where ${range} and e.plot_id is null`,
      params,
    );
    return { overall, plots, general };
  }

  /** Labour counted two ways, which must agree: the labour days' totals, and the wages written on their workers. */
  labour(from: string | undefined, to: string | undefined) {
    return this.one<Row>(
      `select ${money("coalesce(sum(e.total_amount), 0)")} as "dayTotals",
              ${money(`coalesce(sum((select sum(w.wage_amount) from public.labour_entry_workers w
                                     join public.labour_entries l on l.id = w.labour_entry_id
                                     where l.expense_id = e.id)), 0)`)} as "workerWages",
              count(*)::int as days
       from public.expenses e
       where e.status = 'posted' and exists (select 1 from public.labour_entries l where l.expense_id = e.id)
         and ($1::date is null or e.expense_date >= $1) and ($2::date is null or e.expense_date <= $2)`,
      [from ?? null, to ?? null],
    );
  }

  /** Supplier figures from the bills and the allocated payments alone (4.2), all dates. */
  suppliers() {
    return this.one<Row>(
      `with bills as (
         select e.id, e.party_id, e.total_amount,
                coalesce((select sum(a.allocated_amount) from public.payment_allocations a
                          join public.payments p on p.id = a.payment_id
                          where a.expense_id = e.id and p.status = 'posted'), 0) as paid
         from public.expenses e
         where e.status = 'posted' and e.party_id is not null
           and not exists (select 1 from public.labour_entries l where l.expense_id = e.id)
       ),
       per as (select party_id, sum(total_amount) as billed, sum(paid) as paid from bills group by party_id)
       select ${money("coalesce(sum(billed), 0)")} as billed, ${money("coalesce(sum(paid), 0)")} as paid,
              ${money("coalesce(sum(billed - paid), 0)")} as outstanding,
              count(*) filter (where billed - paid > 0)::int as "suppliersToPay" from per`,
    );
  }

  /** Unpaid wages (4.3): the posted wages less what was paid, whole day or by worker. */
  wages() {
    return this.one<Row>(
      `with days as (
         select e.id, e.total_amount,
                coalesce((select sum(a.allocated_amount) from public.payment_allocations a
                          join public.payments p on p.id = a.payment_id
                          where a.expense_id = e.id and p.status = 'posted'), 0) as paid
         from public.expenses e
         where e.status = 'posted' and exists (select 1 from public.labour_entries l where l.expense_id = e.id)
       )
       select ${money("coalesce(sum(total_amount), 0)")} as wages, ${money("coalesce(sum(paid), 0)")} as paid,
              ${money("coalesce(sum(total_amount - paid), 0)")} as unpaid from days`,
    );
  }

  /** Total balance two ways: the balance function, and the opening balances with every ledger entry added. */
  async balances() {
    return this.one<Row>(
      `select ${money("coalesce(sum(public.account_balance(a.id)), 0)")} as total,
              ${money(`coalesce(sum(a.opening_balance), 0) + coalesce((select sum(case entry_type when 'debit' then amount else -amount end)
                                                                     from public.account_ledger_entries), 0)`)} as "fromLedger"
       from public.financial_accounts a`,
    );
  }

  /** Each account for a period: opening, money in and out, adjustments and closing (4.1). */
  accounts(from: string, to: string) {
    return this.many<Row>(
      `with ledger as (${LEDGER}),
       pairs as (
         select transaction_id from ledger where entry_date between $1::date and $2::date
         group by transaction_id having bool_or(not reversal) and bool_or(reversal)
       ),
       counted as (
         select * from ledger
         where entry_date between $1::date and $2::date and transaction_id not in (select transaction_id from pairs)
       ),
       sums as (
         select account_id,
           sum(amount) filter (where entry_type = 'debit' and ttype <> 'balance_adjustment') as money_in,
           sum(amount) filter (where entry_type = 'credit' and ttype <> 'balance_adjustment') as money_out,
           sum(amount) filter (where entry_type = 'debit' and ttype = 'account_transfer') as transfer_in,
           sum(amount) filter (where entry_type = 'credit' and ttype = 'account_transfer') as transfer_out,
           sum(case entry_type when 'debit' then amount else -amount end) filter (where ttype = 'balance_adjustment') as adjustments
         from counted group by account_id
       )
       select a.id, a.account_name as name, a.account_type as type, a.is_active as "isActive",
         ${money(`a.opening_balance + coalesce((select sum(case entry_type when 'debit' then amount else -amount end)
                                                 from ledger where account_id = a.id and entry_date < $1::date), 0)`)} as opening,
         ${money("coalesce(s.money_in, 0)")} as "moneyIn", ${money("coalesce(s.money_out, 0)")} as "moneyOut",
         ${money("coalesce(s.transfer_in, 0)")} as "transferIn", ${money("coalesce(s.transfer_out, 0)")} as "transferOut",
         ${money("coalesce(s.adjustments, 0)")} as adjustments,
         ${money(`a.opening_balance + coalesce((select sum(case entry_type when 'debit' then amount else -amount end)
                                                 from ledger where account_id = a.id and entry_date < $1::date), 0)
                  + coalesce(s.money_in, 0) - coalesce(s.money_out, 0) + coalesce(s.adjustments, 0)`)} as closing,
         ${money(`a.opening_balance + coalesce((select sum(case entry_type when 'debit' then amount else -amount end)
                                                 from ledger where account_id = a.id and entry_date <= $2::date), 0)`)} as "balanceAtEnd",
         ${money("public.account_balance(a.id)")} as balance
       from public.financial_accounts a left join sums s on s.account_id = a.id
       order by a.is_active desc, a.account_name, a.id`,
      [from, to],
    );
  }

  account(id: string) {
    return this.one<{ id: string; name: string; type: string; openingBalance: string }>(
      `select id, account_name as name, account_type as type, opening_balance::text as "openingBalance"
       from public.financial_accounts where id = $1`,
      [id],
    );
  }

  /** One account's entries for a period with the balance after each (4.1: money in before money out on a day). */
  async statement(id: string, from: string, to: string, limit: number, offset: number) {
    const base = `
      with entries as (
        select l.id, l.entry_date, l.entry_type, l.amount, l.created_at, t.transaction_number as number,
               t.id as transaction_id, t.status as transaction_status,
               t.transaction_type as kind, t.description, t.money_source as source,
               row_number() over (partition by l.transaction_id order by l.created_at, l.id) > 1 as reversal,
               a.opening_balance + sum(case l.entry_type when 'debit' then l.amount else -l.amount end)
                 over (order by l.entry_date, case l.entry_type when 'debit' then 0 else 1 end, l.created_at, l.id) as running
        from public.account_ledger_entries l
        join public.account_transactions t on t.id = l.transaction_id
        join public.financial_accounts a on a.id = l.account_id
        where l.account_id = $1
      )`;
    const window = "entry_date between $2::date and $3::date";
    const items = await this.many<Row>(
      `${base} select id, entry_date::text as date, entry_type as direction, ${money("amount")} as amount, number, kind,
              transaction_id as "transactionId", transaction_status as status,
              description, source, reversal, ${money("running")} as balance
       from entries where ${window}
       order by entry_date, case entry_type when 'debit' then 0 else 1 end, created_at, id limit $4 offset $5`,
      [id, from, to, limit, offset],
    );
    const count = await this.one<{ total: number }>(`${base} select count(*)::int as total from entries where ${window}`, [id, from, to]);
    return { items, total: count?.total ?? 0 };
  }
}
