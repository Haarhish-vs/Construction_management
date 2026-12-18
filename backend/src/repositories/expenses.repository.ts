// Expenses and their items, payments and ledger. All totals follow docs/financial_logic.md 4.2 and 4.4:
// posted records only, by expense date, paid or not.
import { BaseRepository } from "./base.repository.js";
import { like, money } from "./plots.repository.js";
import type { ExpenseItem, ListExpenses } from "../validators/expenses.js";

const PAID = `coalesce((select sum(a.allocated_amount) from public.payment_allocations a
                       join public.payments pm on pm.id = a.payment_id
                       where a.expense_id = e.id and pm.status = 'posted'), 0)`;

const IS_LABOUR = "exists (select 1 from public.labour_entries l where l.expense_id = e.id)";

export interface PlotScope {
  /** A plot id, `general` (no plot) or nothing (every plot and the company). */
  plotId?: string;
  from?: string;
  to?: string;
}

/** The WHERE clause shared by the list and its totals. Parameters are pushed in order. */
function listWhere(filter: Omit<ListExpenses, "page" | "limit">, parameters: unknown[]) {
  const where: string[] = [];
  const add = (value: unknown) => {
    parameters.push(value);
    return `$${parameters.length}`;
  };
  if (filter.status !== "all") where.push(`e.status = ${add(filter.status)}`);
  if (filter.plotId === "general") where.push("e.plot_id is null");
  else if (filter.plotId) where.push(`e.plot_id = ${add(filter.plotId)}`);
  if (filter.partyId) where.push(`e.party_id = ${add(filter.partyId)}`);
  if (filter.paymentTerms) where.push(`e.payment_terms = ${add(filter.paymentTerms)}`);
  if (filter.from) where.push(`e.expense_date >= ${add(filter.from)}`);
  if (filter.to) where.push(`e.expense_date <= ${add(filter.to)}`);
  if (filter.categoryId || filter.materialId) {
    const category = filter.categoryId ? add(filter.categoryId) : null;
    const material = filter.materialId ? add(filter.materialId) : null;
    const items = `exists (select 1 from public.expense_items i where i.expense_id = e.id
        ${category ? `and i.category_id = ${category}` : ""} ${material ? `and i.material_id = ${material}` : ""})`;
    const labour = !material && category
      ? ` or exists (select 1 from public.labour_entries l where l.expense_id = e.id and l.category_id = ${category})`
      : "";
    where.push(`(${items}${labour})`);
  }
  const pattern = like(filter.search);
  if (pattern) {
    const term = add(pattern);
    where.push(`(e.expense_number ilike ${term} or e.description ilike ${term} or pa.party_name ilike ${term}
      or p.plot_name ilike ${term} or e.invoice_number ilike ${term}
      or exists (select 1 from public.expense_items i where i.expense_id = e.id and i.item_description ilike ${term}))`);
  }
  return where.length ? `where ${where.join(" and ")}` : "";
}

const FROM = `from public.expenses e
  left join public.plots p on p.id = e.plot_id
  left join public.parties pa on pa.id = e.party_id`;

export interface ExpenseRow {
  id: string;
  number: string;
  date: string;
  plotId: string | null;
  plotName: string | null;
  partyId: string | null;
  partyName: string | null;
  description: string | null;
  status: "draft" | "posted" | "reversed";
  paymentTerms: "paid_now" | "pay_later";
  total: string;
  amount: string;
  paid: string;
  isLabour: boolean;
}

export interface ExpenseHead extends ExpenseRow {
  invoiceNumber: string | null;
  invoiceDate: string | null;
  notes: string | null;
  createdAt: string;
  postedAt: string | null;
}

const HEAD = `
  e.id, e.expense_number as number, to_char(e.expense_date, 'YYYY-MM-DD') as date,
  e.plot_id as "plotId", p.plot_name as "plotName", e.party_id as "partyId", pa.party_name as "partyName",
  e.description, e.status, e.payment_terms as "paymentTerms",
  ${money("e.total_amount")} as total, ${money(PAID)} as paid, ${IS_LABOUR} as "isLabour"`;

/** A write that returns its row always does; this only satisfies the types. */
const must = <T>(row: T | undefined): T => {
  if (row === undefined) throw new Error("The database returned no row");
  return row;
};

export class ExpensesRepository extends BaseRepository {
  async list(filter: Omit<ListExpenses, "page" | "limit">, limit: number, offset: number) {
    const parameters: unknown[] = [];
    const where = listWhere(filter, parameters);
    const category = filter.categoryId ?? null;
    const material = filter.materialId ?? null;
    parameters.push(category, material);
    const [c, m] = [`$${parameters.length - 1}::uuid`, `$${parameters.length}::uuid`];
    // A category or material filter shows a mixed bill with the amount of the matching lines only (4.4).
    const amount = `case when ${c} is null and ${m} is null then e.total_amount else
      coalesce((select sum(i.line_total) from public.expense_items i where i.expense_id = e.id
                and (${c} is null or i.category_id = ${c}) and (${m} is null or i.material_id = ${m})), 0)
      + case when ${m} is null and exists (select 1 from public.labour_entries l where l.expense_id = e.id and l.category_id = ${c})
             then e.total_amount else 0 end end`;
    parameters.push(limit, offset);
    const items = await this.many<ExpenseRow>(
      `select ${HEAD}, ${money(amount)} as amount ${FROM} ${where}
       order by e.expense_date desc, e.created_at desc, e.id
       limit $${parameters.length - 1} offset $${parameters.length}`,
      parameters,
    );
    const totals = await this.one<{ total: string; amount: string }>(
      `select count(*)::text as total, ${money(`coalesce(sum(case when e.status = 'posted' then ${amount} end), 0)`)} as amount
       ${FROM} ${where}`,
      parameters.slice(0, -2),
    );
    return { items, total: Number(totals?.total ?? 0), amount: totals?.amount ?? "0.00" };
  }

  async head(id: string, lock = false) {
    return this.one<ExpenseHead>(
      `select ${HEAD}, ${money("e.total_amount")} as amount, e.invoice_number as "invoiceNumber",
              to_char(e.invoice_date, 'YYYY-MM-DD') as "invoiceDate", e.notes,
              e.created_at as "createdAt", e.posted_at as "postedAt"
       ${FROM} where e.id = $1 ${lock ? "for update of e" : ""}`,
      [id],
    );
  }

  items(expenseId: string) {
    return this.many<{
      id: string;
      categoryId: string;
      categoryName: string;
      categoryType: string;
      materialId: string | null;
      materialName: string | null;
      description: string;
      quantity: string;
      unit: string | null;
      rate: string;
      lineTotal: string;
    }>(
      `select i.id, i.category_id as "categoryId", c.name as "categoryName", c.category_type as "categoryType",
              i.material_id as "materialId", m.material_name as "materialName", i.item_description as description,
              i.quantity::text as quantity, i.unit, ${money("i.unit_price")} as rate, ${money("i.line_total")} as "lineTotal"
       from public.expense_items i
       join public.expense_categories c on c.id = i.category_id
       left join public.materials m on m.id = i.material_id
       where i.expense_id = $1 order by i.created_at, i.id`,
      [expenseId],
    );
  }

  payments(expenseId: string) {
    return this.many<{
      id: string;
      number: string;
      date: string;
      status: string;
      method: string;
      accountId: string;
      accountName: string;
      amount: string;
    }>(
      `select pm.id, pm.payment_number as number, to_char(pm.payment_date, 'YYYY-MM-DD') as date, pm.status,
              pm.payment_method as method, pm.account_id as "accountId", fa.account_name as "accountName",
              ${money("a.allocated_amount")} as amount
       from public.payment_allocations a
       join public.payments pm on pm.id = a.payment_id
       join public.financial_accounts fa on fa.id = pm.account_id
       where a.expense_id = $1 order by pm.created_at`,
      [expenseId],
    );
  }

  // ---- what the form needs ------------------------------------------------------------------

  accounts() {
    return this.many<{ id: string; name: string; type: string; balance: string }>(
      `select id, account_name as name, account_type as type, ${money("public.account_balance(id)")} as balance
       from public.financial_accounts where is_active order by account_name`,
    );
  }

  suppliers() {
    return this.many<{ id: string; name: string; phone: string | null; roles: string[] }>(
      `select pa.id, pa.party_name as name, pa.phone,
              array_agg(r.role order by r.role) filter (where r.role in ('supplier', 'contractor')) as roles
       from public.parties pa join public.party_role_assignments r on r.party_id = pa.id
       where pa.is_active and r.role in ('supplier', 'contractor')
       group by pa.id order by pa.party_name`,
    );
  }

  // ---- checks used by the service ------------------------------------------------------------

  plot(id: string) {
    return this.one<{ id: string; status: string; name: string }>(
      "select id, status, plot_name as name from public.plots where id = $1",
      [id],
    );
  }

  supplier(id: string) {
    return this.one<{ id: string; name: string; active: boolean; isSupplier: boolean }>(
      `select pa.id, pa.party_name as name, pa.is_active as active,
              exists (select 1 from public.party_role_assignments r where r.party_id = pa.id
                      and r.role in ('supplier', 'contractor')) as "isSupplier"
       from public.parties pa where pa.id = $1`,
      [id],
    );
  }

  category(id: string) {
    return this.one<{ id: string; name: string; type: string; active: boolean }>(
      "select id, name, category_type as type, is_active as active from public.expense_categories where id = $1",
      [id],
    );
  }

  material(id: string) {
    return this.one<{ id: string; name: string; categoryId: string; unit: string | null; active: boolean }>(
      "select id, material_name as name, category_id as \"categoryId\", default_unit as unit, is_active as active from public.materials where id = $1",
      [id],
    );
  }

  account(id: string) {
    return this.one<{ id: string; name: string; type: string; active: boolean }>(
      "select id, account_name as name, account_type as type, is_active as active from public.financial_accounts where id = $1",
      [id],
    );
  }

  // ---- writes ---------------------------------------------------------------------------------

  /** One at a time, so two requests never take the same number. */
  async nextNumber(prefix: "EXP" | "PAY" | "TXN") {
    const table = { EXP: ["expenses", "expense_number"], PAY: ["payments", "payment_number"], TXN: ["account_transactions", "transaction_number"] }[prefix];
    await this.one("select pg_advisory_xact_lock(hashtext($1))", [`number-${prefix}`]);
    const row = await this.one<{ next: string }>(
      `select (coalesce(max(substring(${table[1]} from '[0-9]+$')::int), 0) + 1)::text as next
       from public.${table[0]} where ${table[1]} like $1`,
      [`${prefix}-%`],
    );
    return `${prefix}-${(row?.next ?? "1").padStart(6, "0")}`;
  }

  async insertDraft(number: string, fields: {
    plotId: string | null;
    partyId: string | null;
    expenseDate: string;
    description: string;
    invoiceNumber: string | null;
    invoiceDate: string | null;
    notes: string | null;
    paymentTerms: string;
  }) {
    const row = await this.one<{ id: string }>(
      `insert into public.expenses (expense_number, plot_id, party_id, expense_date, description, invoice_number,
                                    invoice_date, notes, payment_terms, total_amount)
       values ($1, $2, $3, $4, $5, $6, $7, $8, $9, 0) returning id`,
      [number, fields.plotId, fields.partyId, fields.expenseDate, fields.description, fields.invoiceNumber,
        fields.invoiceDate, fields.notes, fields.paymentTerms],
    );
    return must(row).id;
  }

  async updateDraft(id: string, fields: Parameters<ExpensesRepository["insertDraft"]>[1]) {
    await this.many(
      `update public.expenses set plot_id = $2, party_id = $3, expense_date = $4, description = $5, invoice_number = $6,
              invoice_date = $7, notes = $8, payment_terms = $9, updated_at = now() where id = $1`,
      [id, fields.plotId, fields.partyId, fields.expenseDate, fields.description, fields.invoiceNumber,
        fields.invoiceDate, fields.notes, fields.paymentTerms],
    );
  }

  async replaceItems(expenseId: string, items: (Omit<ExpenseItem, "description" | "unit"> & { description: string; unit: string | null })[]) {
    await this.many("delete from public.expense_items where expense_id = $1", [expenseId]);
    // clock_timestamp, not now(): the lines keep the order they were entered in.
    for (const item of items) {
      await this.many(
        `insert into public.expense_items (expense_id, category_id, material_id, item_description, quantity, unit, unit_price, created_at)
         values ($1, $2, $3, $4, $5, $6, $7, clock_timestamp())`,
        [expenseId, item.categoryId, item.materialId ?? null, item.description, item.quantity, item.unit, item.rate],
      );
    }
    // The total is the sum of the line totals the database worked out.
    const row = await this.one<{ total: string }>(
      `update public.expenses set total_amount = coalesce((select sum(line_total) from public.expense_items where expense_id = $1), 0)
       where id = $1 returning total_amount::text as total`,
      [expenseId],
    );
    return must(row).total;
  }

  async markPosted(id: string) {
    await this.many("update public.expenses set status = 'posted', posted_at = now() where id = $1", [id]);
  }

  async markReversed(id: string) {
    await this.many("update public.expenses set status = 'reversed' where id = $1", [id]);
  }

  async editText(id: string, fields: { description?: string; invoiceNumber?: string | null; invoiceDate?: string | null; notes?: string | null }) {
    await this.many(
      `update public.expenses set description = case when $2::boolean then $3 else description end,
              invoice_number = case when $4::boolean then $5 else invoice_number end,
              invoice_date = case when $6::boolean then $7::date else invoice_date end,
              notes = case when $8::boolean then $9 else notes end, updated_at = now() where id = $1`,
      [id, fields.description !== undefined, fields.description ?? null, fields.invoiceNumber !== undefined,
        fields.invoiceNumber ?? null, fields.invoiceDate !== undefined, fields.invoiceDate ?? null,
        fields.notes !== undefined, fields.notes ?? null],
    );
  }

  async deleteDraft(id: string) {
    await this.many("delete from public.expense_items where expense_id = $1", [id]);
    await this.many("delete from public.expenses where id = $1", [id]);
  }

  /** Payment, its single allocation, the account transaction and the ledger entry, written in this order. */
  async pay(fields: {
    paymentNumber: string;
    transactionNumber: string;
    partyId: string | null;
    accountId: string;
    date: string;
    amount: string;
    method: string;
    expenseId: string;
    description: string;
  }) {
    const kind = fields.partyId ? "supplier" : "direct";
    const payment = await this.one<{ id: string }>(
      `insert into public.payments (payment_number, party_id, account_id, payment_date, amount, payment_method, status,
                                    posted_at, payment_kind, description)
       values ($1, $2, $3, $4, $5, $6, 'posted', now(), $7, $8) returning id`,
      [fields.paymentNumber, fields.partyId, fields.accountId, fields.date, fields.amount, fields.method, kind, fields.description],
    );
    await this.many(
      "insert into public.payment_allocations (payment_id, expense_id, allocated_amount) values ($1, $2, $3)",
      [must(payment).id, fields.expenseId, fields.amount],
    );
    const transaction = await this.one<{ id: string }>(
      `insert into public.account_transactions (transaction_number, transaction_type, payment_id, source_account_id,
                                                transaction_date, amount, status, posted_at, description)
       values ($1, $2, $3, $4, $5, $6, 'posted', now(), $7) returning id`,
      [fields.transactionNumber, kind === "supplier" ? "supplier_payment" : "expense_payment", must(payment).id,
        fields.accountId, fields.date, fields.amount, fields.description],
    );
    await this.many(
      `insert into public.account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date, description)
       values ($1, $2, 'credit', $3, $4, $5)`,
      [must(transaction).id, fields.accountId, fields.amount, fields.date, fields.description],
    );
  }

  /** Posted payments that pay this expense, with every expense each one pays. */
  postedPayments(expenseId: string) {
    return this.many<{ id: string; allocations: number }>(
      `select pm.id, (select count(*)::int from public.payment_allocations x where x.payment_id = pm.id) as allocations
       from public.payments pm join public.payment_allocations a on a.payment_id = pm.id
       where a.expense_id = $1 and pm.status = 'posted'`,
      [expenseId],
    );
  }

  /** Cancels a payment: statuses first, then the opposite ledger entries, dated today or the original date if later. */
  async reversePayment(paymentId: string, today: string) {
    await this.many("update public.payments set status = 'reversed' where id = $1", [paymentId]);
    const transaction = await this.one<{ id: string }>(
      "update public.account_transactions set status = 'reversed' where payment_id = $1 returning id",
      [paymentId],
    );
    await this.many(
      `insert into public.account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date, description)
       select transaction_id, account_id, case entry_type when 'debit' then 'credit' else 'debit' end, amount,
              greatest($2::date, entry_date), 'Cancelled'
       from public.account_ledger_entries where transaction_id = $1`,
      [must(transaction).id, today],
    );
  }

  // ---- summaries (4.4) -----------------------------------------------------------------------

  /** Totals for today, this month and all dates, for the plot filter, plus the chosen range. */
  async periods(scope: PlotScope, today: string, monthStart: string) {
    const row = await this.one<{ all: string; today: string; month: string; range: string; count: string }>(
      `select ${money("coalesce(sum(e.total_amount), 0)")} as "all",
              ${money("coalesce(sum(e.total_amount) filter (where e.expense_date = $2), 0)")} as today,
              ${money("coalesce(sum(e.total_amount) filter (where e.expense_date >= $3 and e.expense_date <= $2), 0)")} as month,
              ${money("coalesce(sum(e.total_amount) filter (where ($4::date is null or e.expense_date >= $4) and ($5::date is null or e.expense_date <= $5)), 0)")} as range,
              count(*) filter (where ($4::date is null or e.expense_date >= $4) and ($5::date is null or e.expense_date <= $5))::text as count
       from public.expenses e
       where e.status = 'posted' and ($1::text is null or ($1 = 'general' and e.plot_id is null) or e.plot_id::text = $1)`,
      [scope.plotId ?? null, today, monthStart, scope.from ?? null, scope.to ?? null],
    );
    return must(row);
  }

  /** Every category, with zero where nothing was spent. Labour days count under their day's category. */
  byCategory(scope: PlotScope) {
    return this.many<{ id: string; name: string; type: string; active: boolean; amount: string; count: number }>(
      `with lines as (
         select e.id as expense_id, i.category_id, i.line_total as amount
         from public.expenses e join public.expense_items i on i.expense_id = e.id where ${RANGE}
         union all
         select e.id, l.category_id, e.total_amount
         from public.expenses e join public.labour_entries l on l.expense_id = e.id where ${RANGE}
       )
       select c.id, c.name, c.category_type as type, c.is_active as active,
              ${money("coalesce(sum(x.amount), 0)")} as amount, count(distinct x.expense_id)::int as count
       from public.expense_categories c left join lines x on x.category_id = c.id
       group by c.id having c.is_active or coalesce(sum(x.amount), 0) > 0
       order by c.display_order, c.name`,
      rangeParameters(scope),
    );
  }

  byMaterial(scope: PlotScope) {
    return this.many<{ id: string; name: string; categoryName: string; unit: string | null; quantity: string; amount: string }>(
      `select m.id, m.material_name as name, c.name as "categoryName", i.unit, sum(i.quantity)::text as quantity,
              ${money("sum(i.line_total)")} as amount
       from public.expenses e
       join public.expense_items i on i.expense_id = e.id
       join public.materials m on m.id = i.material_id
       join public.expense_categories c on c.id = m.category_id
       where ${RANGE}
       group by m.id, c.name, i.unit order by sum(i.line_total) desc, m.material_name`,
      rangeParameters(scope),
    );
  }

  byPlot(scope: PlotScope) {
    return this.many<{ plotId: string | null; name: string; amount: string; count: number }>(
      `select e.plot_id as "plotId", coalesce(p.plot_name, 'General company expenses') as name,
              ${money("sum(e.total_amount)")} as amount, count(*)::int as count
       from public.expenses e left join public.plots p on p.id = e.plot_id
       where ${RANGE}
       group by e.plot_id, p.plot_name order by sum(e.total_amount) desc, name`,
      rangeParameters(scope),
    );
  }
}

// $1 plot (uuid text, 'general' or null), $2 from, $3 to.
const RANGE = `e.status = 'posted'
  and ($1::text is null or ($1 = 'general' and e.plot_id is null) or e.plot_id::text = $1)
  and ($2::date is null or e.expense_date >= $2) and ($3::date is null or e.expense_date <= $3)`;
const rangeParameters = (scope: PlotScope) => [scope.plotId ?? null, scope.from ?? null, scope.to ?? null];
