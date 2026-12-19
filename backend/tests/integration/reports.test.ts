// Reports against the throwaway local PostgreSQL from `npm run test:db`. Every expected figure is worked out by hand from
// the records this test creates (found by their "RP" names) or straight from the tables, never from the code under test.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, before, describe, it } from "node:test";

import bcrypt from "bcrypt";

import { pool } from "../../src/config/database.js";
import { AuthRepository } from "../../src/repositories/auth.repository.js";
import { todayInIndia } from "../../src/utils/dates.js";
import { start, testAuth } from "../helpers.js";

assert.ok(new URL(process.env.DATABASE_URL ?? "").hostname === "127.0.0.1", "integration tests run only on a local database");

const PASSWORD = "integration-test-only-Passw0rd";
const UNKNOWN = "00000000-0000-4000-8000-000000000000";
const today = todayInIndia();
const daysAgo = (days: number) => {
  const date = new Date(`${today}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() - days);
  return date.toISOString().slice(0, 10);
};

// biome-ignore lint/suspicious/noExplicitAny: JSON from the API
type Json = Record<string, any>;

describe("reports against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let plotA: string;
  let plotB: string;
  let cash: string;
  let bank: string;
  let cement: string;
  let supplier: string;
  let pairId: string;

  before(async () => {
    await pool.query("update admin_users set password_hash = $1", [await bcrypt.hash(PASSWORD, 10)]);
    app = await start({ auth: testAuth(new AuthRepository()) });
    const response = await fetch(`${app.url}/api/v1/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: "test@example.com", password: PASSWORD }),
    });
    token = (await response.json()).data.token;
  });
  after(async () => {
    await app.close();
    await pool.end();
  });

  const call = async (method: string, path: string, body?: unknown, bearer: string | null = token) => {
    const response = await fetch(`${app.url}/api/v1${path}`, {
      method,
      headers: {
        ...(bearer !== null && { Authorization: `Bearer ${bearer}` }),
        ...(body !== undefined && { "Content-Type": "application/json" }),
        ...(method === "POST" && { "Idempotency-Key": randomUUID() }),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, body: (await response.json()) as Json, meta: undefined };
  };
  const ok = async (method: string, path: string, body?: unknown, status = 200) => {
    const response = await call(method, path, body);
    assert.equal(response.status, status, `${method} ${path}: ${JSON.stringify(response.body)}`);
    return response.body.data as Json;
  };
  const refused = async (status: number, path: string, message?: RegExp) => {
    const response = await call("GET", path);
    assert.equal(response.status, status, `GET ${path}: ${JSON.stringify(response.body)}`);
    if (message) assert.match(JSON.stringify(response.body.error), message);
  };
  const value = async (sql: string, params: unknown[] = []) => (await pool.query(sql, params)).rows[0].v as string;
  const counts = async () =>
    JSON.stringify((await pool.query(`select (select count(*) from expenses) e, (select count(*) from payments) p,
      (select count(*) from account_transactions) t, (select count(*) from account_ledger_entries) l,
      (select count(*) from schedules) s`)).rows[0]);

  /** Money in, a transfer or an adjustment written the way the database tests write them. */
  let nextNumber = 0;
  const move = async (
    type: "money_in" | "account_transfer" | "balance_adjustment",
    fields: { from?: string; to?: string; amount: string; date: string; source?: string; reason?: string },
  ) => {
    const client = await pool.connect();
    try {
      await client.query("begin");
      const id = (
        await client.query(
          `insert into account_transactions (transaction_number, transaction_type, source_account_id, destination_account_id,
             transaction_date, amount, status, posted_at, money_source, description)
           values ($1,$2,$3,$4,$5,$6,'posted',now(),$7,$8) returning id`,
          [`RPT-${++nextNumber}-${randomUUID().slice(0, 6)}`, type, fields.from ?? null, fields.to ?? null, fields.date, fields.amount, fields.source ?? null, fields.reason ?? null],
        )
      ).rows[0].id as string;
      for (const [account, direction] of [[fields.from, "credit"], [fields.to, "debit"]] as const) {
        if (account) {
          await client.query(
            "insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,$3,$4,$5)",
            [id, account, direction, fields.amount, fields.date],
          );
          await new Promise((resolve) => setTimeout(resolve, 5));
        }
      }
      await client.query("commit");
      return id;
    } catch (error) {
      await client.query("rollback");
      throw error;
    } finally {
      client.release();
    }
  };
  const reverse = async (id: string, date: string) => {
    const client = await pool.connect();
    try {
      await client.query("begin");
      await client.query("update account_transactions set status = 'reversed' where id = $1", [id]);
      await client.query(
        `insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date)
         select transaction_id, account_id, case entry_type when 'debit' then 'credit' else 'debit' end, amount, $2
         from account_ledger_entries where transaction_id = $1`,
        [id, date],
      );
      await client.query("commit");
    } finally {
      client.release();
    }
  };

  it("needs a sign-in on every report", async () => {
    for (const path of [
      `/reports/expenses/series?from=${today}&to=${today}`,
      "/reports/reconciliation",
      "/reports/accounts",
      `/reports/accounts/${UNKNOWN}/statement`,
    ]) {
      assert.equal((await call("GET", path, undefined, null)).status, 401, path);
      assert.equal((await call("GET", path, undefined, "not-a-token")).status, 401, path);
    }
  });

  it("sets up plots, accounts, a supplier and the records the figures come from", async () => {
    plotA = (await ok("POST", "/plots", { name: "RP Plot A", ownerName: "RP Owner", ownerPhone: "9840066661", status: "active" }, 201)).id;
    plotB = (await ok("POST", "/plots", { name: "RP Plot B", ownerName: "RP Owner B", ownerPhone: "9840066662", status: "active" }, 201)).id;
    cement = (await pool.query("select id from expense_categories where name = 'Cement'")).rows[0].id;
    const opening = daysAgo(60);
    const account = async (name: string, type: string, amount: number) =>
      (await pool.query("insert into financial_accounts (account_name, account_type, opening_balance, opening_date) values ($1,$2,$3,$4) returning id", [name, type, amount, opening])).rows[0].id as string;
    cash = await account("RP Cash", "cash", 10000);
    bank = await account("RP Bank", "bank", 5000);
    const party = (await pool.query("insert into parties (party_code, party_name) values ('RPS-1','RP Traders') returning id")).rows[0].id as string;
    await pool.query("insert into party_role_assignments (party_id, role) values ($1,'supplier')", [party]);
    supplier = party;

    const bill = (extra: Json) => ({ plotId: plotA, expenseDate: today, description: "RP bill", paymentTerms: "paid_now", accountId: cash, items: [{ categoryId: cement, quantity: "10", rate: "400.00" }], ...extra });
    await ok("POST", "/expenses", bill({}), 201); // plot A, paid now from cash: 4,000 today
    const owed = await ok("POST", "/expenses", bill({ plotId: plotB, paymentTerms: "pay_later", accountId: null, partyId: supplier, expenseDate: daysAgo(3), items: [{ categoryId: cement, quantity: "5", rate: "300" }] }), 201); // plot B, unpaid: 1,500
    await ok("POST", "/expenses", bill({ plotId: null, expenseDate: daysAgo(1), accountId: bank, paymentMethod: "cheque", description: "RP office", items: [{ categoryId: cement, quantity: "1", rate: "250" }] }), 201); // general: 250
    const cancelled = await ok("POST", "/expenses", bill({ paymentTerms: "pay_later", accountId: null, partyId: supplier, expenseDate: daysAgo(40), items: [{ categoryId: cement, quantity: "4", rate: "200" }] }), 201); // 800, cancelled below
    await ok("POST", `/expenses/${cancelled.id}/cancel`);
    // A labour day on plot A: one worker at 600 a day, unpaid.
    const worker = await ok("POST", "/labour/workers", { name: "RP Mason", phone: null, plotId: plotA, dailyWage: "600" }, 201);
    await ok("POST", "/labour/days", { plotId: plotA, date: daysAgo(2), paymentTerms: "pay_later", action: "post", lines: [{ workerId: worker.id, status: "full_day" }] }, 201);
    // The supplier is paid 1,000 of the 1,500, from cash.
    await ok("POST", "/payments", { supplierId: supplier, accountId: cash, amount: "1000.00", paymentDate: today }, 201);
    assert.equal(owed.paymentTerms, "pay_later");
    // Money moves, in the order of the entries: an adjustment, money in that is cancelled again, money in, a transfer.
    await move("balance_adjustment", { to: cash, amount: "200.00", date: daysAgo(5), reason: "RP count correction" });
    pairId = await move("money_in", { to: cash, amount: "700.00", date: daysAgo(3), source: "RP loan" });
    await reverse(pairId, daysAgo(2));
    await move("money_in", { to: bank, amount: "3000.00", date: daysAgo(1), source: "RP funds" });
    await move("account_transfer", { from: cash, to: bank, amount: "1000.00", date: today });
  });

  it("totals expenses by day and by month on the expense date, paid or not, without cancelled bills", async () => {
    const days = await ok("GET", `/reports/expenses/series?plotId=${plotA}`);
    assert.deepEqual(
      days.items.map((r: Json) => [r.period, r.amount, r.count]),
      [[daysAgo(2), "600.00", 1], [today, "4000.00", 1]],
      "the labour day counts once, and the cancelled 800 not at all",
    );
    assert.equal(days.total, "4600.00");
    assert.equal(days.count, 2);
    const planB = await ok("GET", `/reports/expenses/series?plotId=${plotB}`);
    assert.deepEqual(planB.items.map((r: Json) => [r.period, r.amount]), [[daysAgo(3), "1500.00"]], "an unpaid bill counts by its own date");
    const general = await ok("GET", "/reports/expenses/series?plotId=general");
    assert.ok(general.items.some((r: Json) => r.period === daysAgo(1) && Number(r.amount) >= 250));
    const range = await ok("GET", `/reports/expenses/series?plotId=${plotA}&from=${daysAgo(1)}&to=${today}`);
    assert.deepEqual(range.items.map((r: Json) => r.period), [today], "the range keeps its end days");
    const months = await ok("GET", `/reports/expenses/series?by=month&plotId=${plotA}`);
    assert.equal(months.total, "4600.00");
    assert.ok(months.items.every((r: Json) => /^\d{4}-\d\d$/.test(r.period)));
    assert.equal(months.items.reduce((s: number, r: Json) => s + Number(r.amount), 0), 4600);
    const everything = await ok("GET", "/reports/expenses/series");
    assert.equal(everything.total, `${await value("select coalesce(sum(total_amount), 0)::numeric(20,2)::text as v from expenses where status = 'posted'")}`);
    await refused(400, `/reports/expenses/series?from=${today}&to=${daysAgo(1)}`, /cannot be after/);
    await refused(400, `/reports/expenses/series?from=${daysAgo(400)}&to=${today}`, /at most 366 days/);
    await refused(400, "/reports/expenses/series?by=week");
    await refused(400, "/reports/expenses/series?plotId=nope");
    await refused(400, "/reports/expenses/series?surprise=1");
    assert.equal((await call("GET", `/reports/expenses/series?by=month&from=${daysAgo(400)}&to=${today}`)).status, 200, "months may span longer");
  });

  it("reconciles overall expenses with the plots plus the company, labour, suppliers, wages and balances", async () => {
    const all = await ok("GET", "/reports/reconciliation");
    assert.equal(all.reconciled, true);
    assert.equal(all.expenses.difference, "0.00");
    assert.equal(all.expenses.overall, await value("select coalesce(sum(total_amount), 0)::numeric(20,2)::text as v from expenses where status = 'posted'"));
    const sum = Number(all.expenses.plots) + Number(all.expenses.general);
    assert.equal(sum.toFixed(2), all.expenses.overall);
    const mine = Object.fromEntries(all.expenses.byPlot.filter((p: Json) => p.name.startsWith("RP ")).map((p: Json) => [p.name, p.amount]));
    assert.deepEqual(mine, { "RP Plot A": "4600.00", "RP Plot B": "1500.00" });
    assert.equal(all.labour.difference, "0.00");
    assert.equal(all.labour.dayTotals, all.labour.workerWages);
    assert.equal(all.accounts.difference, "0.00");
    // Supplier outstanding = posted bills less valid allocated payments: this supplier owes 1,500 - 1,000.
    const mineS = await ok("GET", `/suppliers/${supplier}`);
    assert.equal(mineS.outstanding, "500.00");
    assert.equal(mineS.billed, "1500.00", "the cancelled 800 is not a bill");
    const owing = await value(`select coalesce(sum(greatest(b.total - b.paid, 0)), 0)::numeric(20,2)::text as v from (
      select e.id, e.total_amount as total, coalesce((select sum(a.allocated_amount) from payment_allocations a join payments p on p.id = a.payment_id
        where a.expense_id = e.id and p.status = 'posted'), 0) as paid
      from expenses e where e.status = 'posted' and e.party_id is not null and not exists (select 1 from labour_entries l where l.expense_id = e.id)) b`);
    assert.equal(all.suppliers.outstanding, owing);
    const home = await ok("GET", "/dashboard");
    assert.equal(all.suppliers.outstanding, home.suppliers.outstanding, "the same figure as Home");
    assert.equal(all.wages.unpaid, home.wages.unpaid, "and the same unpaid wages");
    // Unpaid wages = posted wages less valid payments: the 600 day is unpaid, and the report agrees with the labour module.
    const summary = await ok("GET", "/labour/summary");
    assert.equal(all.wages.unpaid, summary.all.unpaid);
    assert.equal(all.wages.wages, summary.all.wages);
    // A period narrows the expenses, never the balances.
    const day = await ok("GET", `/reports/reconciliation?from=${today}&to=${today}`);
    assert.equal(day.reconciled, true);
    assert.equal(day.expenses.overall, await value("select coalesce(sum(total_amount), 0)::numeric(20,2)::text as v from expenses where status = 'posted' and expense_date = $1", [today]));
    assert.equal(day.accounts.total, all.accounts.total);
    await refused(400, `/reports/reconciliation?from=${today}&to=${daysAgo(1)}`, /cannot be after/);
  });

  it("gives each account its opening, money in and out, adjustments and closing for a period", async () => {
    const week = await ok("GET", `/reports/accounts?from=${daysAgo(7)}&to=${today}`);
    const row = (name: string) => week.items.find((a: Json) => a.name === name) as Json;
    // Cash: 10,000 + 200 adjustment. The 700 that came in and was cancelled in the same period is left out.
    const c = row("RP Cash");
    assert.deepEqual(
      [c.opening, c.moneyIn, c.moneyOut, c.transferIn, c.transferOut, c.adjustments, c.closing, c.balanceAtEnd, c.balance],
      ["10000.00", "0.00", "6000.00", "0.00", "1000.00", "200.00", "4200.00", "4200.00", "4200.00"],
      "out = 4,000 bill + 1,000 supplier + 1,000 transfer",
    );
    const b = row("RP Bank");
    assert.deepEqual(
      [b.opening, b.moneyIn, b.moneyOut, b.transferIn, b.transferOut, b.adjustments, b.closing, b.balance],
      ["5000.00", "4000.00", "250.00", "1000.00", "0.00", "0.00", "8750.00", "8750.00"],
      "in = 3,000 money in + 1,000 transfer",
    );
    // Across the accounts a transfer is neither money in nor money out.
    const mine = week.items.filter((a: Json) => a.name.startsWith("RP "));
    const net = (key: string) => mine.reduce((s: number, a: Json) => s + Number(a[key]), 0);
    assert.equal(net("moneyIn") - net("transferIn"), 3000);
    assert.equal(net("moneyOut") - net("transferOut"), 5250);
    assert.equal(net("closing"), 12950);
    for (const a of week.items) assert.equal(a.closing, a.balanceAtEnd, `${a.name}: period closing equals the ledger balance at its end`);
    const parts = (key: string) => week.items.reduce((s: number, a: Json) => s + Number(a[key]), 0);
    assert.equal(Number(week.totals.moneyIn), Number((parts("moneyIn") - parts("transferIn")).toFixed(2)));
    assert.equal(Number(week.totals.moneyOut), Number((parts("moneyOut") - parts("transferOut")).toFixed(2)));
    assert.equal(Number(week.totals.closing), Number(parts("closing").toFixed(2)));

    // A later period starts from the balance at the end of the day before.
    const todayOnly = await ok("GET", `/reports/accounts?from=${today}&to=${today}`);
    const b2 = todayOnly.items.find((a: Json) => a.name === "RP Bank");
    assert.deepEqual([b2.opening, b2.moneyIn, b2.moneyOut, b2.closing], ["7750.00", "1000.00", "0.00", "8750.00"]);
    const c2 = todayOnly.items.find((a: Json) => a.name === "RP Cash");
    assert.deepEqual([c2.opening, c2.moneyOut, c2.closing], ["10200.00", "6000.00", "4200.00"], "the adjustment now falls before the period");
    // Cancelled on its own day, the 700 is kept in a period that holds only its posting.
    const onlyPosting = await ok("GET", `/reports/accounts?from=${daysAgo(3)}&to=${daysAgo(3)}`);
    assert.equal(onlyPosting.items.find((a: Json) => a.name === "RP Cash").moneyIn, "700.00");
    const onlyReversal = await ok("GET", `/reports/accounts?from=${daysAgo(2)}&to=${daysAgo(2)}`);
    assert.equal(onlyReversal.items.find((a: Json) => a.name === "RP Cash").moneyOut, "700.00");
    // With no dates it is this month up to today.
    const month = await ok("GET", "/reports/accounts");
    assert.equal(month.scope.to, today);
    assert.equal(month.scope.from, `${today.slice(0, 8)}01`);
    await refused(400, `/reports/accounts?from=${today}&to=${daysAgo(1)}`, /cannot be after/);
    await refused(400, "/reports/accounts?from=soon");
    await refused(400, "/reports/accounts?x=1");
  });

  it("lists an account's entries with the balance after each", async () => {
    const statement = await ok("GET", `/reports/accounts/${cash}/statement?from=${daysAgo(7)}&to=${today}`);
    assert.equal(statement.account.name, "RP Cash");
    assert.deepEqual(
      statement.items.map((e: Json) => [e.date, e.kind, e.direction, e.amount, e.balance, e.reversal]),
      [
        [daysAgo(5), "balance_adjustment", "debit", "200.00", "10200.00", false],
        [daysAgo(3), "money_in", "debit", "700.00", "10900.00", false],
        [daysAgo(2), "money_in", "credit", "700.00", "10200.00", true],
        [today, "expense_payment", "credit", "4000.00", "6200.00", false],
        [today, "supplier_payment", "credit", "1000.00", "5200.00", false],
        [today, "account_transfer", "credit", "1000.00", "4200.00", false],
      ],
    );
    assert.equal(statement.items.at(-1).balance, await value("select public.account_balance($1)::numeric(20,2)::text as v", [cash]));
    const paged = await call("GET", `/reports/accounts/${cash}/statement?from=${daysAgo(7)}&to=${today}&limit=2&page=2`);
    assert.equal(paged.body.data.items.length, 2);
    assert.equal(paged.body.meta.total, 6);
    assert.equal(paged.body.data.items[0].amount, "700.00");
    const narrow = await ok("GET", `/reports/accounts/${cash}/statement?from=${today}&to=${today}`);
    assert.equal(narrow.items.length, 3);
    assert.equal(narrow.items[0].balance, "6200.00", "the running balance carries on from earlier days");
    await refused(404, `/reports/accounts/${UNKNOWN}/statement`, /account was not found/);
    await refused(400, "/reports/accounts/not-an-id/statement");
    await refused(400, `/reports/accounts/${cash}/statement?limit=101`);
  });

  it("reads only: no report changes a record", async () => {
    const before = await counts();
    for (const path of [
      "/reports/expenses/series",
      "/reports/reconciliation",
      "/reports/accounts",
      `/reports/accounts/${bank}/statement`,
    ]) {
      await ok("GET", path);
    }
    assert.equal(await counts(), before);
    for (const method of ["POST", "PATCH", "DELETE"]) {
      assert.equal((await call(method, "/reports/accounts", {})).status, 404, `${method} is not a report`);
    }
  });
});
