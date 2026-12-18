// Every dashboard figure follows docs/financial_logic.md (sections 4 and 6). Money leaves PostgreSQL as text.
import { BaseRepository } from "./base.repository.js";

export interface DateRange {
  from: string | null;
  to: string | null;
}

/** A numeric column or expression as money text with two decimals. */
const money = (expression: string) => `(${expression})::numeric(20,2)::text`;

/** `$1` and `$2` are the period's first and last day; null leaves that end open. */
const within = (column: string) => `($1::date is null or ${column} >= $1) and ($2::date is null or ${column} <= $2)`;

// One statement, so every figure comes from the same instant and costs one round trip.
const OVERVIEW = `
with posted as (
  select e.id, e.plot_id, e.party_id, e.expense_date, e.total_amount,
         exists (select 1 from public.labour_entries l where l.expense_id = e.id) as labour_day,
         coalesce((select sum(a.allocated_amount)
                   from public.payment_allocations a join public.payments p on p.id = a.payment_id
                   where a.expense_id = e.id and p.status = 'posted'), 0) as paid
  from public.expenses e
  where e.status = 'posted'
),
in_period as (select * from posted where ${within("expense_date")}),
category_amounts as (
  select i.category_id, i.line_total as amount
  from public.expense_items i join in_period e on e.id = i.expense_id
  union all
  select l.category_id, e.total_amount
  from public.labour_entries l join in_period e on e.id = l.expense_id
),
balances as (
  select a.account_type, public.account_balance(a.id) as balance from public.financial_accounts a
),
attendance as (
  select w.worker_id, w.attendance_status, w.attendance_units, w.wage_amount, e.id as expense_id,
         e.expense_date,
         exists (select 1 from public.payment_allocations a join public.payments p on p.id = a.payment_id
                 where a.expense_id = e.id and p.status = 'posted' and p.party_id is null) as whole_day_paid,
         coalesce((select sum(a.allocated_amount)
                   from public.payment_allocations a join public.payments p on p.id = a.payment_id
                   join public.labour_workers lw on lw.party_id = p.party_id
                   where a.expense_id = e.id and p.status = 'posted' and lw.id = w.worker_id), 0) as paid
  from public.labour_entry_workers w
  join public.labour_entries l on l.id = w.labour_entry_id
  join posted e on e.id = l.expense_id
),
contractor as (
  select coalesce(sum(i.line_total), 0) as amount
  from public.expense_items i
  join in_period e on e.id = i.expense_id
  join public.expense_categories c on c.id = i.category_id
  where c.category_type = 'labour'
),
wages as (
  select coalesce(sum(total_amount), 0) as amount from in_period where labour_day
),
supplier_due as (
  select party_id, sum(total_amount - paid) as outstanding
  from posted where party_id is not null group by party_id
),
stages as (
  select s.status, s.progress_percentage
  from public.construction_schedules s join public.plots p on p.id = s.plot_id
  where s.status <> 'cancelled' and p.status <> 'cancelled'
)
select jsonb_build_object(
  'expenses', jsonb_build_object(
    'total', (select ${money("coalesce(sum(total_amount), 0)")} from in_period),
    'today', (select ${money("coalesce(sum(total_amount), 0)")} from posted where expense_date = $3::date),
    'thisMonth', (select ${money("coalesce(sum(total_amount), 0)")} from posted
                  where expense_date between date_trunc('month', $3::date)::date and $3::date),
    'byCategory', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'type', x.category_type,
                                  'amount', ${money("x.amount")}) order by x.amount desc, x.name), '[]'::jsonb)
                   from (select c.id, c.name, c.category_type, sum(a.amount) as amount
                         from category_amounts a join public.expense_categories c on c.id = a.category_id
                         group by c.id having sum(a.amount) > 0) x)
  ),
  'money', jsonb_build_object(
    'received', (select ${money("coalesce(sum(amount), 0)")} from public.account_transactions
                 where status = 'posted' and transaction_type = 'money_in' and ${within("transaction_date")}),
    'paidOut', (select ${money("coalesce(sum(amount), 0)")} from public.payments
                where status = 'posted' and ${within("payment_date")}),
    'balance', (select ${money("coalesce(sum(balance), 0)")} from balances),
    'balanceByType', (select coalesce(jsonb_agg(jsonb_build_object('type', x.account_type,
                                      'amount', ${money("x.amount")}) order by x.account_type), '[]'::jsonb)
                      from (select account_type, sum(balance) as amount from balances group by account_type) x)
  ),
  'plots', (select jsonb_build_object(
    'total', count(*),
    'active', count(*) filter (where status = 'active'),
    'onHold', count(*) filter (where status = 'on_hold'),
    'completed', count(*) filter (where status = 'completed'),
    'cancelled', count(*) filter (where status = 'cancelled')) from public.plots),
  'projects', (select jsonb_build_object(
    'total', count(*),
    'notStarted', count(*) filter (where status = 'not_started'),
    'inProgress', count(*) filter (where status = 'in_progress'),
    'onHold', count(*) filter (where status = 'on_hold'),
    'completed', count(*) filter (where status = 'completed'),
    'cancelled', count(*) filter (where status = 'cancelled')) from public.construction_projects),
  'progress', (select jsonb_build_object(
    'stages', count(*),
    'pending', count(*) filter (where status = 'pending'),
    'inProgress', count(*) filter (where status = 'in_progress'),
    'onHold', count(*) filter (where status = 'on_hold'),
    'completed', count(*) filter (where status = 'completed'),
    'averagePercent', round(avg(coalesce(progress_percentage, 0)))::int) from stages),
  'suppliers', (select jsonb_build_object(
    'outstanding', ${money("coalesce(sum(outstanding), 0)")},
    'count', count(*) filter (where outstanding > 0)) from supplier_due),
  'wages', jsonb_build_object(
    'unpaid', (select ${money("coalesce(sum(total_amount - paid), 0)")} from posted where labour_day),
    'workers', (select count(distinct worker_id) from attendance
                where not whole_day_paid and wage_amount > paid)
  ),
  'labour', jsonb_build_object(
    'total', (select ${money("wages.amount + contractor.amount")} from wages, contractor),
    'wages', (select ${money("amount")} from wages),
    'contractorBills', (select ${money("amount")} from contractor),
    'daysWorked', (select coalesce(sum(attendance_units), 0)::numeric(12,1)::text from attendance
                   where ${within("expense_date")}),
    'activeWorkers', (select count(*) from public.labour_workers where is_active),
    'presentToday', (select count(*) from attendance
                     where expense_date = $3::date and attendance_status <> 'absent')
  )
) as overview`;

// Posted expenses, plus payments made later against pay-later bills (section 6.1).
const RECENT = `
with rows as (
  select 'expense' as kind, e.id, e.expense_date as date, e.created_at, e.total_amount as amount,
         case when l.id is not null then 'Labour wages' else coalesce(i.title, 'Expense') end as title,
         p.plot_name as plot, s.party_name as party, acc.account_name as account,
         case when paid.amount >= e.total_amount then 'paid' when paid.amount > 0 then 'part_paid'
              else 'unpaid' end as status
  from public.expenses e
  join public.plots p on p.id = e.plot_id
  left join public.parties s on s.id = e.party_id
  left join public.labour_entries l on l.expense_id = e.id
  left join lateral (
    select (array_agg(item_description order by created_at, id))[1]
           || case when count(*) > 1 then ' +' || (count(*) - 1) || ' more' else '' end as title
    from public.expense_items where expense_id = e.id having count(*) > 0
  ) i on true
  left join lateral (
    select coalesce(sum(a.allocated_amount), 0) as amount
    from public.payment_allocations a join public.payments y on y.id = a.payment_id
    where a.expense_id = e.id and y.status = 'posted'
  ) paid on true
  left join lateral (
    select fa.account_name
    from public.payment_allocations a
    join public.payments y on y.id = a.payment_id
    join public.financial_accounts fa on fa.id = y.account_id
    where a.expense_id = e.id and y.status = 'posted' and e.payment_terms = 'paid_now'
    limit 1
  ) acc on true
  where e.status = 'posted' and ${within("e.expense_date")}
  union all
  select 'payment', y.id, y.payment_date, y.created_at, y.amount,
         case y.payment_kind when 'supplier' then 'Supplier payment' when 'wage' then 'Wage payment'
              else 'Bill payment' end,
         null, s.party_name, fa.account_name, 'paid'
  from public.payments y
  join public.financial_accounts fa on fa.id = y.account_id
  left join public.parties s on s.id = y.party_id
  where y.status = 'posted' and ${within("y.payment_date")}
    and exists (select 1 from public.payment_allocations a join public.expenses e on e.id = a.expense_id
                where a.payment_id = y.id and e.payment_terms = 'pay_later')
)
`;

// Pending payment reminders and planned site work (section 6.1), nearest first.
// A stage that has not started is dated by its planned start; a running one by its planned end.
const UPCOMING = `
with rows as (
  select 'payment' as kind, r.id, r.due_date as date, s.party_name as title,
         coalesce(nullif(r.description, ''), 'Supplier payment') as detail, r.amount, r.status
  from public.scheduled_payments r join public.parties s on s.id = r.party_id
  where r.status in ('pending', 'due')
  union all
  select 'work', c.id,
         case when c.status = 'in_progress' then coalesce(c.planned_end_date, c.planned_start_date)
              else coalesce(c.planned_start_date, c.planned_end_date) end,
         c.title, p.plot_name, null, c.status
  from public.construction_schedules c join public.plots p on p.id = c.plot_id
  where c.status in ('pending', 'in_progress') and p.status not in ('cancelled', 'completed')
    and coalesce(c.planned_start_date, c.planned_end_date) is not null
)
`;

export interface TransactionRow {
  kind: "expense" | "payment";
  id: string;
  date: string;
  amount: string;
  title: string;
  plot: string | null;
  party: string | null;
  account: string | null;
  status: "paid" | "part_paid" | "unpaid";
}

export interface UpcomingRow {
  kind: "payment" | "work";
  id: string;
  date: string;
  title: string;
  detail: string;
  amount: string | null;
  status: string;
}

export class DashboardRepository extends BaseRepository {
  async overview({ from, to }: DateRange, today: string): Promise<Record<string, unknown>> {
    const row = await this.one<{ overview: Record<string, unknown> }>(OVERVIEW, [from, to, today]);
    return row?.overview ?? {};
  }

  async transactions({ from, to }: DateRange, limit: number, offset: number) {
    const [items, total] = await Promise.all([
      this.many<TransactionRow>(
        `${RECENT} select kind, id, date, ${money("amount")} as amount, title, plot, party, account, status
         from rows order by date desc, created_at desc, id limit $3 offset $4`,
        [from, to, limit, offset],
      ),
      this.one<{ total: number }>(`${RECENT} select count(*)::int as total from rows`, [from, to]),
    ]);
    return { items, total: total?.total ?? 0 };
  }

  async upcoming(limit: number, offset: number) {
    const [items, total] = await Promise.all([
      this.many<UpcomingRow>(
        `${UPCOMING} select kind, id, date, title, detail,
                case when amount is not null then ${money("amount")} end as amount, status
         from rows order by date, kind, title, id limit $1 offset $2`,
        [limit, offset],
      ),
      this.one<{ total: number }>(`${UPCOMING} select count(*)::int as total from rows`),
    ]);
    return { items, total: total?.total ?? 0 };
  }
}
