// Suppliers are parties with the supplier or contractor role. Outstanding follows docs/financial_logic.md 4.2:
// posted bills minus the allocations of posted payments. It is always calculated, never stored.
import { BaseRepository } from "./base.repository.js";
import { like, money } from "./plots.repository.js";
import type {
  CreateSupplier,
  ListSuppliers,
  SupplierBillsQuery,
  SupplierPaymentsQuery,
  UpdateSupplier,
} from "../validators/suppliers.js";

export const PAID_OF_BILL = `coalesce((select sum(a.allocated_amount) from public.payment_allocations a
                              join public.payments pm on pm.id = a.payment_id
                              where a.expense_id = e.id and pm.status = 'posted'), 0)`;

const IS_SUPPLIER = `exists (select 1 from public.party_role_assignments r where r.party_id = pa.id
                             and r.role in ('supplier', 'contractor'))`;

const TOTALS = `left join lateral (
  select coalesce(sum(e.total_amount), 0) as billed, coalesce(sum(${PAID_OF_BILL}), 0) as paid, count(*)::int as bills
  from public.expenses e where e.party_id = pa.id and e.status = 'posted') t on true`;

const COLUMNS = `pa.id, pa.party_code as code, pa.party_name as name, pa.phone, pa.alternate_phone as "alternatePhone",
  pa.email, pa.address, pa.notes, pa.is_active as "isActive", pa.created_at as "createdAt",
  (select array_agg(r.role order by r.role) from public.party_role_assignments r
    where r.party_id = pa.id and r.role in ('supplier', 'contractor')) as roles,
  ${money("t.billed")} as billed, ${money("t.paid")} as paid, ${money("greatest(t.billed - t.paid, 0)")} as outstanding,
  t.bills as "billCount"`;

export interface SupplierRow {
  id: string;
  name: string;
  isActive: boolean;
  outstanding: string;
}

function where(filter: Omit<ListSuppliers, "page" | "limit" | "sort">, parameters: unknown[]) {
  const clauses = [IS_SUPPLIER];
  if (filter.status !== "all") clauses.push(`pa.is_active = ${filter.status === "active"}`);
  if (filter.owing) clauses.push("t.billed - t.paid > 0");
  const pattern = like(filter.search);
  if (pattern) {
    parameters.push(pattern);
    const term = `$${parameters.length}`;
    clauses.push(`(pa.party_name ilike ${term} or pa.phone ilike ${term} or pa.email ilike ${term}
                   or pa.party_code ilike ${term})`);
  }
  return clauses.join(" and ");
}

export class SuppliersRepository extends BaseRepository {
  async list(filter: Omit<ListSuppliers, "page" | "limit">, limit: number, offset: number) {
    const parameters: unknown[] = [];
    const clause = where(filter, parameters);
    const order = filter.sort === "outstanding" ? "t.billed - t.paid desc, pa.party_name" : "pa.party_name, pa.id";
    const items = await this.many(
      `select ${COLUMNS} from public.parties pa ${TOTALS} where ${clause} order by ${order}
       limit ${limit} offset ${offset}`,
      parameters,
    );
    const totals = await this.one<{ total: number; due: string; owing: number }>(
      `select count(*)::int as total, ${money("coalesce(sum(greatest(t.billed - t.paid, 0)), 0)")} as due,
              (count(*) filter (where t.billed - t.paid > 0))::int as owing
       from public.parties pa ${TOTALS} where ${clause}`,
      parameters,
    );
    return { items, total: totals?.total ?? 0, due: totals?.due ?? "0.00", owing: totals?.owing ?? 0 };
  }

  find(id: string) {
    return this.one(`select ${COLUMNS} from public.parties pa ${TOTALS} where pa.id = $1 and ${IS_SUPPLIER}`, [id]);
  }

  /** Same name (in any case) or same phone, among suppliers and contractors. */
  similar(name: string, phone: string | null | undefined, exceptId: string | null) {
    return this.one<{ id: string; name: string; phone: string | null }>(
      `select pa.id, pa.party_name as name, pa.phone from public.parties pa
       where ${IS_SUPPLIER} and ($3::uuid is null or pa.id <> $3)
         and (lower(pa.party_name) = lower($1) or ($2::text is not null and pa.phone = $2))
       limit 1`,
      [name, phone ?? null, exceptId],
    );
  }

  async lockIdentities() {
    await this.many("select pg_advisory_xact_lock(hashtext('suppliers.identity'))");
  }

  async insert(code: string, input: CreateSupplier) {
    const row = await this.one<{ id: string }>(
      `insert into public.parties (party_code, party_name, phone, alternate_phone, email, address, notes)
       values ($1, $2, $3, $4, $5, $6, $7) returning id`,
      [code, input.name, input.phone ?? null, input.alternatePhone ?? null, input.email ?? null, input.address ?? null, input.notes ?? null],
    );
    const id = row?.id ?? "";
    await this.many("insert into public.party_role_assignments (party_id, role) values ($1, $2)", [id, input.role]);
    return id;
  }

  async update(id: string, input: UpdateSupplier) {
    const columns: Record<string, string> = {
      name: "party_name",
      phone: "phone",
      alternatePhone: "alternate_phone",
      email: "email",
      address: "address",
      notes: "notes",
      isActive: "is_active",
    };
    const sets: string[] = [];
    const values: unknown[] = [id];
    for (const [key, column] of Object.entries(columns)) {
      const value = (input as Record<string, unknown>)[key];
      if (value === undefined) continue;
      values.push(value);
      sets.push(`${column} = $${values.length}`);
    }
    await this.many(`update public.parties set ${sets.join(", ")}, updated_at = now() where id = $1`, values);
  }

  /** Posted bills of one supplier, with what has been paid. */
  async bills(supplierId: string, filter: SupplierBillsQuery, limit: number, offset: number) {
    const parameters: unknown[] = [supplierId];
    const clauses = ["e.party_id = $1", "e.status = 'posted'"];
    const add = (value: unknown) => {
      parameters.push(value);
      return `$${parameters.length}`;
    };
    if (filter.from) clauses.push(`e.expense_date >= ${add(filter.from)}`);
    if (filter.to) clauses.push(`e.expense_date <= ${add(filter.to)}`);
    if (filter.state === "open") clauses.push(`e.total_amount - ${PAID_OF_BILL} > 0`);
    if (filter.state === "paid") clauses.push(`e.total_amount - ${PAID_OF_BILL} <= 0`);
    const clause = clauses.join(" and ");
    const order = filter.state === "open" ? "e.expense_date, e.created_at, e.id" : "e.expense_date desc, e.created_at desc, e.id";
    const items = await this.many(
      `select e.id, e.expense_number as number, e.expense_date::text as date, e.description,
              e.invoice_number as "invoiceNumber", e.payment_terms as "paymentTerms", pl.plot_name as "plotName",
              ${money("e.total_amount")} as total, ${money(PAID_OF_BILL)} as paid,
              ${money(`e.total_amount - ${PAID_OF_BILL}`)} as balance,
              case when ${PAID_OF_BILL} = 0 then 'unpaid' when ${PAID_OF_BILL} < e.total_amount then 'part_paid'
                   else 'paid' end as "paymentStatus"
       from public.expenses e left join public.plots pl on pl.id = e.plot_id
       where ${clause} order by ${order} limit ${limit} offset ${offset}`,
      parameters,
    );
    const totals = await this.one<{ total: number; amount: string; outstanding: string }>(
      `select count(*)::int as total, ${money("coalesce(sum(e.total_amount), 0)")} as amount,
              ${money(`coalesce(sum(e.total_amount - ${PAID_OF_BILL}), 0)`)} as outstanding
       from public.expenses e where ${clause}`,
      parameters,
    );
    return { items, total: totals?.total ?? 0, amount: totals?.amount ?? "0.00", outstanding: totals?.outstanding ?? "0.00" };
  }

  async payments(supplierId: string, filter: SupplierPaymentsQuery, limit: number, offset: number) {
    const parameters: unknown[] = [supplierId];
    const clauses = ["pm.party_id = $1", "pm.payment_kind = 'supplier'", "pm.status <> 'draft'"];
    const add = (value: unknown) => {
      parameters.push(value);
      return `$${parameters.length}`;
    };
    if (filter.status !== "all") clauses.push(`pm.status = ${add(filter.status)}`);
    if (filter.from) clauses.push(`pm.payment_date >= ${add(filter.from)}`);
    if (filter.to) clauses.push(`pm.payment_date <= ${add(filter.to)}`);
    const clause = clauses.join(" and ");
    const items = await this.many(
      `select pm.id, pm.payment_number as number, pm.payment_date::text as date, pm.status, pm.payment_method as method,
              ${money("pm.amount")} as amount, fa.account_name as "accountName",
              (select count(*)::int from public.payment_allocations x where x.payment_id = pm.id) as "billCount"
       from public.payments pm join public.financial_accounts fa on fa.id = pm.account_id
       where ${clause} order by pm.payment_date desc, pm.created_at desc, pm.id limit ${limit} offset ${offset}`,
      parameters,
    );
    const totals = await this.one<{ total: number; amount: string }>(
      `select count(*)::int as total, ${money("coalesce(sum(pm.amount) filter (where pm.status = 'posted'), 0)")} as amount
       from public.payments pm where ${clause}`,
      parameters,
    );
    return { items, total: totals?.total ?? 0, amount: totals?.amount ?? "0.00" };
  }
}
