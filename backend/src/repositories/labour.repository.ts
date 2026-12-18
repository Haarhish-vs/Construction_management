// Workers, attendance and wages. All figures follow docs/financial_logic.md 4.3: posted labour days only, wages from
// attendance, paid from posted wage payments. A labour day is an expense, so it is counted once and never duplicated.
import { BaseRepository } from "./base.repository.js";
import { like, money } from "./plots.repository.js";
import type {
  CreateWorker,
  ListDays,
  ListWagePayments,
  ListWorkers,
  UpdateWorker,
  WagesQuery,
  WorkerAttendanceQuery,
} from "../validators/labour.js";

/** What a worker has been paid on one labour day (aliases w, e, lw): the whole wage if the day was paid as a whole. */
const WORKER_PAID = `case when exists (
    select 1 from public.payment_allocations a join public.payments pm on pm.id = a.payment_id
    where a.expense_id = e.id and pm.status = 'posted' and pm.payment_kind = 'wage' and pm.party_id is null)
  then w.wage_amount
  else least(w.wage_amount, coalesce((
    select sum(a.allocated_amount) from public.payment_allocations a join public.payments pm on pm.id = a.payment_id
    where a.expense_id = e.id and pm.status = 'posted' and pm.payment_kind = 'wage' and pm.party_id = lw.party_id), 0))
  end`;

/** Everything paid on one labour day (alias e), whoever it was paid to. */
const PAID_OF_DAY = `coalesce((select sum(a.allocated_amount) from public.payment_allocations a
                       join public.payments pm on pm.id = a.payment_id
                       where a.expense_id = e.id and pm.status = 'posted'), 0)`;

const LINES = `from public.labour_entry_workers w
  join public.labour_entries le on le.id = w.labour_entry_id
  join public.expenses e on e.id = le.expense_id
  join public.labour_workers lw on lw.id = w.worker_id
  join public.parties pa on pa.id = lw.party_id`;

const must = <T>(row: T | undefined): T => {
  if (row === undefined) throw new Error("The database returned no row");
  return row;
};

// Money is handled in whole paise so that sums never drift.
const paise = (value: string) => BigInt(Math.round(Number(value) * 100));
const fromPaise = (value: bigint) => `${value / 100n}.${String(value % 100n).padStart(2, "0")}`;

const AGGREGATES = `count(*) filter (where w.attendance_status = 'full_day')::int as full,
  count(*) filter (where w.attendance_status = 'half_day')::int as half,
  count(*) filter (where w.attendance_status = 'absent')::int as absent,
  coalesce(sum(w.attendance_units), 0)::float8 as days,
  count(distinct w.worker_id)::int as workers,
  coalesce(sum(w.wage_amount), 0)::numeric(20,2)::text as wages,
  coalesce(sum(${WORKER_PAID}), 0)::numeric(20,2)::text as paid`;

export interface Totals {
  full: number;
  half: number;
  absent: number;
  days: number;
  workers: number;
  wages: string;
  paid: string;
  unpaid: string;
}

/** Adds the unpaid figure (wages - paid) to a row of aggregates. */
const withUnpaid = <T extends { wages: string; paid: string }>(row: T): T & { unpaid: string } => ({
  ...row,
  unpaid: fromPaise(paise(row.wages) - paise(row.paid)),
});

export interface WorkerRow {
  id: string;
  code: string;
  partyId: string;
  name: string;
  phone: string | null;
  address: string | null;
  skill: string | null;
  dailyWage: string;
  joiningDate: string | null;
  isActive: boolean;
  notes: string | null;
  plotId: string;
  plotName: string;
  hasAttendance: boolean;
  days: number;
  wages: string;
  paid: string;
  unpaid: string;
}

const WORKER_COLUMNS = `lw.id, lw.worker_code as code, lw.party_id as "partyId", pa.party_name as name, pa.phone, pa.address,
  lw.skill_category as skill, ${money("lw.default_daily_wage")} as "dailyWage", lw.joining_date::text as "joiningDate",
  lw.is_active as "isActive", lw.notes, lw.plot_id as "plotId", pl.plot_name as "plotName",
  exists (select 1 from public.labour_entry_workers x where x.worker_id = lw.id) as "hasAttendance",
  t.days, ${money("t.wages")} as wages, ${money("t.paid")} as paid, ${money("t.wages - t.paid")} as unpaid`;

const WORKER_FROM = `from public.labour_workers lw
  join public.parties pa on pa.id = lw.party_id
  join public.plots pl on pl.id = lw.plot_id
  left join lateral (
    select coalesce(sum(w.attendance_units), 0)::float8 as days, coalesce(sum(w.wage_amount), 0) as wages,
           coalesce(sum(${WORKER_PAID}), 0) as paid
    from public.labour_entry_workers w
    join public.labour_entries le on le.id = w.labour_entry_id
    join public.expenses e on e.id = le.expense_id
    where w.worker_id = lw.id and e.status = 'posted') t on true`;

const DAY_COLUMNS = `e.id, e.expense_number as number, e.expense_date::text as date, e.plot_id as "plotId",
  pl.plot_name as "plotName", e.status, e.payment_terms as "paymentTerms", e.description, c.name as category,
  le.category_id as "categoryId", ${money("e.total_amount")} as total, ${money(PAID_OF_DAY)} as paid,
  ${money(`case when e.status = 'posted' then e.total_amount - ${PAID_OF_DAY} else 0 end`)} as unpaid,
  (select count(*) from public.labour_entry_workers x where x.labour_entry_id = le.id and x.attendance_status = 'full_day')::int as full,
  (select count(*) from public.labour_entry_workers x where x.labour_entry_id = le.id and x.attendance_status = 'half_day')::int as half,
  (select count(*) from public.labour_entry_workers x where x.labour_entry_id = le.id and x.attendance_status = 'absent')::int as absent`;

const DAY_FROM = `from public.expenses e join public.labour_entries le on le.expense_id = e.id
  join public.plots pl on pl.id = e.plot_id left join public.expense_categories c on c.id = le.category_id`;

const PAYMENT_FROM = `from public.payments pm
  join public.financial_accounts fa on fa.id = pm.account_id left join public.parties wp on wp.id = pm.party_id`;

const PAYMENT_COLUMNS = `pm.id, pm.payment_number as number, pm.payment_date::text as date, pm.status,
  pm.payment_method as method, ${money("pm.amount")} as amount, fa.account_name as "accountName",
  pm.party_id as "partyId", wp.party_name as "workerName", (pm.party_id is null) as "wholeDay",
  pm.reference_number as "referenceNumber", pm.notes,
  (select count(*)::int from public.payment_allocations x where x.payment_id = pm.id) as "dayCount"`;

interface LineFilter {
  plotId?: string;
  workerId?: string;
  from?: string;
  to?: string;
}

export class LabourRepository extends BaseRepository {
  // ---- workers --------------------------------------------------------------------------------

  async listWorkers(filter: Omit<ListWorkers, "page" | "limit">, limit: number, offset: number) {
    const parameters: unknown[] = [];
    const clauses: string[] = [];
    const add = (value: unknown) => {
      parameters.push(value);
      return `$${parameters.length}`;
    };
    if (filter.status !== "all") clauses.push(`lw.is_active = ${filter.status === "active"}`);
    if (filter.plotId) clauses.push(`lw.plot_id = ${add(filter.plotId)}`);
    if (filter.attendance === "none") {
      clauses.push("not exists (select 1 from public.labour_entry_workers x where x.worker_id = lw.id)");
    }
    if (filter.wages === "owed") clauses.push("t.wages - t.paid > 0");
    const pattern = like(filter.search);
    if (pattern) {
      const term = add(pattern);
      clauses.push(`(pa.party_name ilike ${term} or pa.phone ilike ${term} or lw.worker_code ilike ${term}
        or lw.skill_category ilike ${term})`);
    }
    const where = clauses.length ? `where ${clauses.join(" and ")}` : "";
    const order = filter.sort === "unpaid" ? "t.wages - t.paid desc, pa.party_name, lw.id" : "pa.party_name, lw.id";
    const items = await this.many<WorkerRow>(
      `select ${WORKER_COLUMNS} ${WORKER_FROM} ${where} order by ${order} limit ${limit} offset ${offset}`,
      parameters,
    );
    const summary = await this.one<{ total: number; unpaid: string }>(
      `select count(*)::int as total, ${money("coalesce(sum(t.wages - t.paid), 0)")} as unpaid ${WORKER_FROM} ${where}`,
      parameters,
    );
    return { items, total: summary?.total ?? 0, unpaid: summary?.unpaid ?? "0.00" };
  }

  findWorker(id: string) {
    return this.one<WorkerRow>(`select ${WORKER_COLUMNS} ${WORKER_FROM} where lw.id = $1`, [id]);
  }

  /** Same name (in any case) or same phone, on the same plot. The same person on another plot is a second record. */
  similarWorker(name: string, phone: string | null | undefined, plotId: string, exceptId: string | null) {
    return this.one<{ id: string; name: string }>(
      `select lw.id, pa.party_name as name from public.labour_workers lw join public.parties pa on pa.id = lw.party_id
       where lw.plot_id = $3 and ($4::uuid is null or lw.id <> $4)
         and (lower(pa.party_name) = lower($1) or ($2::text is not null and pa.phone = $2))
       limit 1`,
      [name, phone ?? null, plotId, exceptId],
    );
  }

  async lockIdentities() {
    await this.many("select pg_advisory_xact_lock(hashtext('workers.identity'))");
  }

  async insertWorker(code: string, input: CreateWorker) {
    const party = must(
      await this.one<{ id: string }>(
        "insert into public.parties (party_code, party_name, phone, address) values ($1, $2, $3, $4) returning id",
        [code, input.name, input.phone ?? null, input.address ?? null],
      ),
    );
    await this.many("insert into public.party_role_assignments (party_id, role) values ($1, 'worker')", [party.id]);
    const worker = must(
      await this.one<{ id: string }>(
        `insert into public.labour_workers (party_id, worker_code, skill_category, default_daily_wage, joining_date, plot_id, notes)
         values ($1, $2, $3, $4, $5, $6, $7) returning id`,
        [party.id, code, input.skill ?? null, input.dailyWage, input.joiningDate ?? null, input.plotId, input.notes ?? null],
      ),
    );
    return worker.id;
  }

  async updateWorker(id: string, partyId: string, input: UpdateWorker) {
    const set = async (table: string, key: string, columns: Record<string, string>) => {
      const sets: string[] = [];
      const values: unknown[] = [key];
      for (const [field, column] of Object.entries(columns)) {
        const value = (input as Record<string, unknown>)[field];
        if (value === undefined) continue;
        values.push(value);
        sets.push(`${column} = $${values.length}`);
      }
      if (sets.length) await this.many(`update public.${table} set ${sets.join(", ")}, updated_at = now() where id = $1`, values);
    };
    await set("parties", partyId, { name: "party_name", phone: "phone", address: "address", isActive: "is_active" });
    await set("labour_workers", id, {
      skill: "skill_category",
      dailyWage: "default_daily_wage",
      joiningDate: "joining_date",
      notes: "notes",
      isActive: "is_active",
      plotId: "plot_id",
    });
  }

  /** Two requests about one worker run one after the other, so neither misses what the other wrote. */
  async lockWorkers(ids: string[]) {
    for (const id of [...ids].sort()) await this.many("select pg_advisory_xact_lock(hashtext($1))", [`labour-worker-${id}`]);
  }

  workers(ids: string[]) {
    return this.many<{ id: string; partyId: string; name: string; code: string; plotId: string; active: boolean; dailyWage: string }>(
      `select lw.id, lw.party_id as "partyId", pa.party_name as name, lw.worker_code as code, lw.plot_id as "plotId",
              lw.is_active as active, ${money("lw.default_daily_wage")} as "dailyWage"
       from public.labour_workers lw join public.parties pa on pa.id = lw.party_id where lw.id = any($1::uuid[])`,
      [ids],
    );
  }

  /** Workers who already have attendance on that date in a day that is not cancelled. */
  clashes(workerIds: string[], date: string, exceptExpense: string | null) {
    return this.many<{ name: string; number: string }>(
      `select pa.party_name as name, e.expense_number as number ${LINES}
       where w.worker_id = any($1::uuid[]) and le.entry_date = $2 and e.status <> 'reversed'
         and ($3::uuid is null or e.id <> $3)`,
      [workerIds, date, exceptExpense],
    );
  }

  // ---- attendance history ---------------------------------------------------------------------

  async attendance(workerId: string, filter: Omit<WorkerAttendanceQuery, "page" | "limit">, limit: number, offset: number) {
    const parameters: unknown[] = [workerId];
    const clauses = ["w.worker_id = $1"];
    const add = (value: unknown) => {
      parameters.push(value);
      return `$${parameters.length}`;
    };
    if (filter.from) clauses.push(`e.expense_date >= ${add(filter.from)}`);
    if (filter.to) clauses.push(`e.expense_date <= ${add(filter.to)}`);
    if (filter.state === "unpaid") clauses.push(`e.status = 'posted' and w.wage_amount - ${WORKER_PAID} > 0`);
    const sameDays = clauses.join(" and ");
    if (filter.status !== "all") clauses.push(`e.status = ${add(filter.status)}`);
    const where = clauses.join(" and ");
    const order = filter.state === "unpaid" ? "e.expense_date, e.created_at, e.id" : "e.expense_date desc, e.created_at desc, e.id";
    const items = await this.many(
      `select w.id, e.id as "expenseId", e.expense_number as number, e.expense_date::text as date, e.status as "dayStatus",
              e.plot_id as "plotId", pl.plot_name as "plotName", c.name as category, w.attendance_status as status,
              w.attendance_units::float8 as units, ${money("w.daily_wage_snapshot")} as rate, ${money("w.wage_amount")} as wage,
              ${money(`case when e.status = 'posted' then ${WORKER_PAID} else 0 end`)} as paid,
              ${money(`case when e.status = 'posted' then w.wage_amount - ${WORKER_PAID} else 0 end`)} as unpaid
       ${LINES} join public.plots pl on pl.id = e.plot_id left join public.expense_categories c on c.id = le.category_id
       where ${where} order by ${order} limit ${limit} offset ${offset}`,
      parameters,
    );
    // Totals count posted days only, whatever status is being listed.
    const sums = must(
      await this.one<Omit<Totals, "unpaid">>(
        `select ${AGGREGATES} ${LINES} where ${sameDays} and e.status = 'posted'`,
        parameters.slice(0, parameters.length - (filter.status === "all" ? 0 : 1)),
      ),
    );
    const count = await this.one<{ total: number }>(`select count(*)::int as total ${LINES} where ${where}`, parameters);
    return { items, total: count?.total ?? 0, totals: withUnpaid(sums) };
  }

  // ---- labour days ----------------------------------------------------------------------------

  private dayWhere(filter: Omit<ListDays, "page" | "limit">, parameters: unknown[]) {
    const clauses = ["true"];
    const add = (value: unknown) => {
      parameters.push(value);
      return `$${parameters.length}`;
    };
    if (filter.status !== "all") clauses.push(`e.status = ${add(filter.status)}`);
    if (filter.plotId) clauses.push(`e.plot_id = ${add(filter.plotId)}`);
    if (filter.from) clauses.push(`e.expense_date >= ${add(filter.from)}`);
    if (filter.to) clauses.push(`e.expense_date <= ${add(filter.to)}`);
    if (filter.workerId) {
      clauses.push(
        `exists (select 1 from public.labour_entry_workers x where x.labour_entry_id = le.id and x.worker_id = ${add(filter.workerId)})`,
      );
    }
    if (filter.state === "unpaid") clauses.push(`e.status = 'posted' and e.total_amount - ${PAID_OF_DAY} > 0`);
    return clauses.join(" and ");
  }

  async listDays(filter: Omit<ListDays, "page" | "limit">, limit: number, offset: number) {
    const parameters: unknown[] = [];
    const where = this.dayWhere(filter, parameters);
    const items = await this.many(
      `select ${DAY_COLUMNS} ${DAY_FROM} where ${where}
       order by e.expense_date desc, e.created_at desc, e.id limit ${limit} offset ${offset}`,
      parameters,
    );
    const sums = await this.one<{ total: number; wages: string; paid: string }>(
      `select count(*)::int as total,
              ${money("coalesce(sum(e.total_amount) filter (where e.status = 'posted'), 0)")} as wages,
              ${money(`coalesce(sum(${PAID_OF_DAY}) filter (where e.status = 'posted'), 0)`)} as paid
       ${DAY_FROM} where ${where}`,
      parameters,
    );
    return { items, total: sums?.total ?? 0, wages: sums?.wages ?? "0.00", paid: sums?.paid ?? "0.00" };
  }

  dayHead(id: string, lock = false) {
    return this.one<{ id: string; status: string; paymentTerms: string; date: string; plotId: string; total: string; paid: string; number: string }>(
      `select ${DAY_COLUMNS}, e.notes, e.created_at as "createdAt", e.posted_at as "postedAt"
       ${DAY_FROM} where e.id = $1 ${lock ? "for update of e" : ""}`,
      [id],
    );
  }

  dayLines(id: string) {
    return this.many(
      `select w.id, lw.id as "workerId", pa.party_name as name, lw.worker_code as code, lw.skill_category as skill,
              w.attendance_status as status, w.attendance_units::float8 as units, ${money("w.daily_wage_snapshot")} as rate,
              ${money("w.wage_amount")} as wage, w.notes,
              ${money(`case when e.status = 'posted' then ${WORKER_PAID} else 0 end`)} as paid,
              ${money(`case when e.status = 'posted' then w.wage_amount - ${WORKER_PAID} else 0 end`)} as unpaid
       ${LINES} where e.id = $1 order by pa.party_name, w.created_at, w.id`,
      [id],
    );
  }

  dayPayments(id: string) {
    return this.many(
      `select pm.id, pm.payment_number as number, pm.payment_date::text as date, pm.status, pm.payment_method as method,
              ${money("a.allocated_amount")} as amount, fa.account_name as "accountName", wp.party_name as "workerName"
       from public.payment_allocations a join public.payments pm on pm.id = a.payment_id
       join public.financial_accounts fa on fa.id = pm.account_id left join public.parties wp on wp.id = pm.party_id
       where a.expense_id = $1 order by pm.payment_date, pm.created_at`,
      [id],
    );
  }

  /** The labour category a day is saved under when none is chosen. */
  defaultCategory() {
    return this.one<{ id: string }>(
      `select id from public.expense_categories where category_type = 'labour' and is_active
       order by (name = 'Labour') desc, display_order, name limit 1`,
    );
  }

  /** Writes the attendance of a draft day and its total (the sum of its wage lines). */
  async saveAttendance(
    expenseId: string,
    entry: { categoryId: string; date: string; description: string | null; notes: string | null },
    lines: { workerId: string; status: string; rate: string; wage: string; notes: string | null }[],
  ) {
    const existing = await this.one<{ id: string }>("select id from public.labour_entries where expense_id = $1", [expenseId]);
    let entryId = existing?.id;
    if (entryId) {
      await this.many("delete from public.labour_entry_workers where labour_entry_id = $1", [entryId]);
      await this.many(
        "update public.labour_entries set category_id = $2, entry_date = $3, description = $4, notes = $5 where id = $1",
        [entryId, entry.categoryId, entry.date, entry.description, entry.notes],
      );
    } else {
      entryId = must(
        await this.one<{ id: string }>(
          `insert into public.labour_entries (expense_id, category_id, entry_date, description, notes)
           values ($1, $2, $3, $4, $5) returning id`,
          [expenseId, entry.categoryId, entry.date, entry.description, entry.notes],
        ),
      ).id;
    }
    for (const line of lines) {
      await this.many(
        `insert into public.labour_entry_workers (labour_entry_id, worker_id, attendance_status, daily_wage_snapshot, wage_amount, notes, created_at)
         values ($1, $2, $3, $4, $5, $6, clock_timestamp())`,
        [entryId, line.workerId, line.status, line.rate, line.wage, line.notes],
      );
    }
    const total = must(
      await this.one<{ total: string }>(
        `update public.expenses set total_amount = coalesce((select sum(wage_amount) from public.labour_entry_workers where labour_entry_id = $2), 0),
                updated_at = now() where id = $1 returning total_amount::text as total`,
        [expenseId, entryId],
      ),
    );
    return total.total;
  }

  async deleteDay(expenseId: string) {
    await this.many(
      "delete from public.labour_entry_workers where labour_entry_id in (select id from public.labour_entries where expense_id = $1)",
      [expenseId],
    );
    await this.many("delete from public.labour_entries where expense_id = $1", [expenseId]);
    await this.many("delete from public.expenses where id = $1", [expenseId]);
  }

  // ---- summaries ------------------------------------------------------------------------------

  private lineWhere(filter: LineFilter, parameters: unknown[]) {
    const clauses = ["e.status = 'posted'"];
    const add = (value: unknown) => {
      parameters.push(value);
      return `$${parameters.length}`;
    };
    if (filter.plotId) clauses.push(`e.plot_id = ${add(filter.plotId)}`);
    if (filter.workerId) clauses.push(`w.worker_id = ${add(filter.workerId)}`);
    if (filter.from) clauses.push(`e.expense_date >= ${add(filter.from)}`);
    if (filter.to) clauses.push(`e.expense_date <= ${add(filter.to)}`);
    return clauses.join(" and ");
  }

  /** One row of totals for the filter. */
  async aggregate(filter: LineFilter): Promise<Totals> {
    const parameters: unknown[] = [];
    const where = this.lineWhere(filter, parameters);
    return withUnpaid(must(await this.one<Omit<Totals, "unpaid">>(`select ${AGGREGATES} ${LINES} where ${where}`, parameters)));
  }

  async workerCounts(plotId?: string) {
    return must(
      await this.one<{ total: number; active: number }>(
        `select count(*)::int as total, (count(*) filter (where is_active))::int as active
         from public.labour_workers where ($1::uuid is null or plot_id = $1)`,
        [plotId ?? null],
      ),
    );
  }

  async byPlot(filter: LineFilter) {
    const parameters: unknown[] = [];
    const where = this.lineWhere(filter, parameters);
    const rows = await this.many<Omit<Totals, "unpaid"> & { plotId: string; plotName: string }>(
      `select e.plot_id as "plotId", pl.plot_name as "plotName", ${AGGREGATES}
       ${LINES} join public.plots pl on pl.id = e.plot_id where ${where}
       group by e.plot_id, pl.plot_name order by sum(w.wage_amount) desc, pl.plot_name`,
      parameters,
    );
    return rows.map(withUnpaid);
  }

  async byWorker(filter: LineFilter) {
    const parameters: unknown[] = [];
    const where = this.lineWhere(filter, parameters);
    const rows = await this.many<Omit<Totals, "unpaid"> & { workerId: string; name: string; code: string }>(
      `select lw.id as "workerId", pa.party_name as name, lw.worker_code as code, ${AGGREGATES}
       ${LINES} where ${where} group by lw.id, pa.party_name, lw.worker_code
       order by sum(w.wage_amount) desc, pa.party_name`,
      parameters,
    );
    return rows.map(withUnpaid);
  }

  /** Wages per day or per month with a running total, newest first, for the filter. */
  async wages(filter: Omit<WagesQuery, "page" | "limit">) {
    const parameters: unknown[] = [];
    const where = this.lineWhere(filter, parameters);
    const period = filter.by === "month" ? "to_char(e.expense_date, 'YYYY-MM')" : "e.expense_date::text";
    const rows = await this.many<Omit<Totals, "unpaid"> & { period: string; cumulative: string }>(
      `select g.*, (sum(g.wages::numeric) over (order by g.period))::numeric(20,2)::text as cumulative from (
         select ${period} as period, ${AGGREGATES} ${LINES} where ${where} group by 1) g
       order by g.period desc`,
      parameters,
    );
    return rows.map(withUnpaid);
  }

  // ---- wage payments --------------------------------------------------------------------------

  /** Posted days with something still to pay for this worker, oldest first. */
  openDays(workerId: string) {
    return this.many<{ expenseId: string; number: string; date: string; plotName: string; wage: string; paid: string; unpaid: string }>(
      `select e.id as "expenseId", e.expense_number as number, e.expense_date::text as date, pl.plot_name as "plotName",
              ${money("w.wage_amount")} as wage, ${money(WORKER_PAID)} as paid, ${money(`w.wage_amount - ${WORKER_PAID}`)} as unpaid
       ${LINES} join public.plots pl on pl.id = e.plot_id
       where w.worker_id = $1 and e.status = 'posted' and w.wage_amount - ${WORKER_PAID} > 0
       order by e.expense_date, e.created_at, e.id`,
      [workerId],
    );
  }

  /** A payment, its allocations, the account transaction and the ledger entry, written in this order. */
  async insertWagePayment(fields: {
    paymentNumber: string;
    transactionNumber: string;
    partyId: string | null;
    accountId: string;
    date: string;
    amount: string;
    method: string;
    reference: string | null;
    notes: string | null;
    allocations: { expenseId: string; amount: string }[];
    description: string;
  }) {
    const payment = must(
      await this.one<{ id: string }>(
        `insert into public.payments (payment_number, party_id, account_id, payment_date, amount, payment_method, status,
                                      posted_at, payment_kind, reference_number, notes, description)
         values ($1, $2, $3, $4, $5, $6, 'posted', now(), 'wage', $7, $8, $9) returning id`,
        [fields.paymentNumber, fields.partyId, fields.accountId, fields.date, fields.amount, fields.method,
          fields.reference, fields.notes, fields.description],
      ),
    );
    for (const line of fields.allocations) {
      await this.many("insert into public.payment_allocations (payment_id, expense_id, allocated_amount) values ($1, $2, $3)", [
        payment.id,
        line.expenseId,
        line.amount,
      ]);
    }
    const transaction = must(
      await this.one<{ id: string }>(
        `insert into public.account_transactions (transaction_number, transaction_type, payment_id, source_account_id,
                                                  transaction_date, amount, status, posted_at, description)
         values ($1, 'wage_payment', $2, $3, $4, $5, 'posted', now(), $6) returning id`,
        [fields.transactionNumber, payment.id, fields.accountId, fields.date, fields.amount, fields.description],
      ),
    );
    await this.many(
      `insert into public.account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date, description)
       values ($1, $2, 'credit', $3, $4, $5)`,
      [transaction.id, fields.accountId, fields.amount, fields.date, fields.description],
    );
    return payment.id;
  }

  async listPayments(filter: Omit<ListWagePayments, "page" | "limit">, limit: number, offset: number) {
    const parameters: unknown[] = [];
    const clauses = ["pm.payment_kind = 'wage'", "pm.status <> 'draft'"];
    const add = (value: unknown) => {
      parameters.push(value);
      return `$${parameters.length}`;
    };
    if (filter.status !== "all") clauses.push(`pm.status = ${add(filter.status)}`);
    if (filter.from) clauses.push(`pm.payment_date >= ${add(filter.from)}`);
    if (filter.to) clauses.push(`pm.payment_date <= ${add(filter.to)}`);
    if (filter.workerId) {
      // A whole-day payment names nobody, so a worker's history also shows the days they worked that were paid whole.
      const id = add(filter.workerId);
      clauses.push(`(pm.party_id = (select party_id from public.labour_workers where id = ${id}) or (pm.party_id is null and exists (
        select 1 from public.payment_allocations x join public.labour_entries le on le.expense_id = x.expense_id
        join public.labour_entry_workers lw2 on lw2.labour_entry_id = le.id
        where x.payment_id = pm.id and lw2.worker_id = ${id})))`);
    }
    if (filter.plotId) {
      clauses.push(`exists (select 1 from public.payment_allocations x join public.expenses e on e.id = x.expense_id
                            where x.payment_id = pm.id and e.plot_id = ${add(filter.plotId)})`);
    }
    const where = clauses.join(" and ");
    const items = await this.many(
      `select ${PAYMENT_COLUMNS} ${PAYMENT_FROM} where ${where}
       order by pm.payment_date desc, pm.created_at desc, pm.id limit ${limit} offset ${offset}`,
      parameters,
    );
    const sums = await this.one<{ total: number; amount: string }>(
      `select count(*)::int as total, ${money("coalesce(sum(pm.amount) filter (where pm.status = 'posted'), 0)")} as amount
       ${PAYMENT_FROM} where ${where}`,
      parameters,
    );
    return { items, total: sums?.total ?? 0, amount: sums?.amount ?? "0.00" };
  }

  paymentHead(id: string, lock = false) {
    return this.one<{ id: string; status: string; partyId: string | null; date: string; amount: string }>(
      `select ${PAYMENT_COLUMNS} ${PAYMENT_FROM}
       where pm.id = $1 and pm.payment_kind = 'wage' ${lock ? "for update of pm" : ""}`,
      [id],
    );
  }

  async paymentDetail(id: string) {
    const head = await this.one(
      `select ${PAYMENT_COLUMNS},
              (select tx.transaction_number from public.account_transactions tx where tx.payment_id = pm.id limit 1) as "transactionNumber"
       ${PAYMENT_FROM} where pm.id = $1 and pm.payment_kind = 'wage'`,
      [id],
    );
    if (!head) return undefined;
    const allocations = await this.many(
      `select e.id as "expenseId", e.expense_number as number, e.expense_date::text as date, pl.plot_name as "plotName",
              ${money("e.total_amount")} as total, ${money("a.allocated_amount")} as allocated
       from public.payment_allocations a join public.expenses e on e.id = a.expense_id
       join public.plots pl on pl.id = e.plot_id where a.payment_id = $1 order by e.expense_date, e.expense_number`,
      [id],
    );
    return { ...head, allocations };
  }

  /** True when the payment settles a day that was paid when it was entered; that day must be cancelled instead. */
  async paysPaidNowDay(paymentId: string) {
    const row = await this.one<{ found: boolean }>(
      `select exists (select 1 from public.payment_allocations a join public.expenses e on e.id = a.expense_id
                      where a.payment_id = $1 and e.payment_terms = 'paid_now') as found`,
      [paymentId],
    );
    return row?.found ?? false;
  }
}

export { fromPaise, paise };
