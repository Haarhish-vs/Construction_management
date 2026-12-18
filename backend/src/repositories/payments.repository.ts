// Supplier payments: the payment, what it pays (allocations), the account transaction and the ledger entry.
// Cancelling is done by ExpensesRepository.reversePayment, which Feature 6 already uses.
import { BaseRepository } from "./base.repository.js";
import { like, money } from "./plots.repository.js";
import { PAID_OF_BILL } from "./suppliers.repository.js";
import type { ListPayments } from "../validators/suppliers.js";

export interface OpenBill {
  id: string;
  number: string;
  date: string;
  total: string;
  balance: string;
}

function where(filter: Omit<ListPayments, "page" | "limit">, parameters: unknown[]) {
  const clauses = ["pm.payment_kind = 'supplier'", "pm.status <> 'draft'"];
  const add = (value: unknown) => {
    parameters.push(value);
    return `$${parameters.length}`;
  };
  if (filter.status !== "all") clauses.push(`pm.status = ${add(filter.status)}`);
  if (filter.supplierId) clauses.push(`pm.party_id = ${add(filter.supplierId)}`);
  if (filter.accountId) clauses.push(`pm.account_id = ${add(filter.accountId)}`);
  if (filter.from) clauses.push(`pm.payment_date >= ${add(filter.from)}`);
  if (filter.to) clauses.push(`pm.payment_date <= ${add(filter.to)}`);
  const pattern = like(filter.search);
  if (pattern) {
    const term = add(pattern);
    clauses.push(`(pm.payment_number ilike ${term} or pa.party_name ilike ${term} or pm.reference_number ilike ${term})`);
  }
  return clauses.join(" and ");
}

const HEAD = `pm.id, pm.payment_number as number, pm.payment_date::text as date, pm.status, pm.payment_method as method,
  pm.reference_number as "referenceNumber", pm.notes, ${money("pm.amount")} as amount, pm.party_id as "supplierId",
  pa.party_name as "supplierName", pm.account_id as "accountId", fa.account_name as "accountName",
  fa.account_type as "accountType", pm.created_at as "createdAt",
  (select count(*)::int from public.payment_allocations x where x.payment_id = pm.id) as "billCount"`;

const FROM = `public.payments pm join public.parties pa on pa.id = pm.party_id
  join public.financial_accounts fa on fa.id = pm.account_id`;

export class PaymentsRepository extends BaseRepository {
  async list(filter: ListPayments, limit: number, offset: number) {
    const parameters: unknown[] = [];
    const clause = where(filter, parameters);
    const items = await this.many(
      `select ${HEAD} from ${FROM} where ${clause}
       order by pm.payment_date desc, pm.created_at desc, pm.id limit ${limit} offset ${offset}`,
      parameters,
    );
    const totals = await this.one<{ total: number; amount: string }>(
      `select count(*)::int as total, ${money("coalesce(sum(pm.amount) filter (where pm.status = 'posted'), 0)")} as amount
       from ${FROM} where ${clause}`,
      parameters,
    );
    return { items, total: totals?.total ?? 0, amount: totals?.amount ?? "0.00" };
  }

  /** The payment's own row is locked when `lock` is set, so two cancellations run one after the other. */
  head(id: string, lock = false) {
    return this.one<{ id: string; status: string; supplierId: string; accountId: string; date: string }>(
      `select ${HEAD} from ${FROM} where pm.id = $1 and pm.payment_kind = 'supplier'${lock ? " for update of pm" : ""}`,
      [id],
    );
  }

  async detail(id: string) {
    const head = await this.one(
      `select ${HEAD}, (select tx.transaction_number from public.account_transactions tx where tx.payment_id = pm.id limit 1)
              as "transactionNumber"
       from ${FROM} where pm.id = $1 and pm.payment_kind = 'supplier'`,
      [id],
    );
    if (!head) return undefined;
    const allocations = await this.many(
      `select e.id as "expenseId", e.expense_number as number, e.expense_date::text as date, e.description,
              e.payment_terms as "paymentTerms", pl.plot_name as "plotName", ${money("e.total_amount")} as total,
              ${money("a.allocated_amount")} as allocated
       from public.payment_allocations a join public.expenses e on e.id = a.expense_id
       left join public.plots pl on pl.id = e.plot_id
       where a.payment_id = $1 order by e.expense_date, e.expense_number`,
      [id],
    );
    return { ...head, allocations };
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

  account(id: string) {
    return this.one<{ id: string; name: string; type: string; active: boolean }>(
      "select id, account_name as name, account_type as type, is_active as active from public.financial_accounts where id = $1",
      [id],
    );
  }

  /** Two payments to one supplier run one after the other, so the second sees what the first paid. */
  async lockSupplier(supplierId: string) {
    await this.many("select pg_advisory_xact_lock(hashtext($1))", [`supplier-payment-${supplierId}`]);
  }

  /** Posted bills that still owe money, oldest first. */
  openBills(supplierId: string) {
    return this.many<OpenBill>(
      `select e.id, e.expense_number as number, e.expense_date::text as date, ${money("e.total_amount")} as total,
              ${money(`e.total_amount - ${PAID_OF_BILL}`)} as balance
       from public.expenses e where e.party_id = $1 and e.status = 'posted' and e.total_amount - ${PAID_OF_BILL} > 0
       order by e.expense_date, e.created_at, e.id`,
      [supplierId],
    );
  }

  async insertPayment(fields: {
    paymentNumber: string;
    transactionNumber: string;
    supplierId: string;
    accountId: string;
    date: string;
    amount: string;
    method: string;
    reference: string | null;
    notes: string | null;
    allocations: { expenseId: string; amount: string }[];
    description: string;
  }) {
    const payment = await this.one<{ id: string }>(
      `insert into public.payments (payment_number, party_id, account_id, payment_date, amount, payment_method, status,
                                    posted_at, payment_kind, reference_number, notes, description)
       values ($1, $2, $3, $4, $5, $6, 'posted', now(), 'supplier', $7, $8, $9) returning id`,
      [fields.paymentNumber, fields.supplierId, fields.accountId, fields.date, fields.amount, fields.method,
        fields.reference, fields.notes, fields.description],
    );
    const id = payment?.id ?? "";
    for (const line of fields.allocations) {
      await this.many(
        "insert into public.payment_allocations (payment_id, expense_id, allocated_amount) values ($1, $2, $3)",
        [id, line.expenseId, line.amount],
      );
    }
    const transaction = await this.one<{ id: string }>(
      `insert into public.account_transactions (transaction_number, transaction_type, payment_id, source_account_id,
                                                transaction_date, amount, status, posted_at, description)
       values ($1, 'supplier_payment', $2, $3, $4, $5, 'posted', now(), $6) returning id`,
      [fields.transactionNumber, id, fields.accountId, fields.date, fields.amount, fields.description],
    );
    await this.many(
      `insert into public.account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date, description)
       values ($1, $2, 'credit', $3, $4, $5)`,
      [transaction?.id, fields.accountId, fields.amount, fields.date, fields.description],
    );
    return id;
  }

  /** Does this payment settle a bill that was paid when it was entered? Those are cancelled with their bill. */
  async paysPaidNowBill(paymentId: string) {
    const row = await this.one(
      `select 1 from public.payment_allocations a join public.expenses e on e.id = a.expense_id
       where a.payment_id = $1 and e.payment_terms = 'paid_now' limit 1`,
      [paymentId],
    );
    return Boolean(row);
  }
}
