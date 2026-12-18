// Expenses against the throwaway local PostgreSQL from `npm run test:db`, with every database rule on.
// The database is shared with the other tests, so everything here is found by its "EX" names.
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

describe("expenses against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let plotA: string;
  let plotB: string;
  let cement: Json;
  let labourCategory: Json;
  let inactiveCategory: Json;
  let opc: Json;
  let cash: string;
  let bank: string;
  let supplier: string;
  let worker: string;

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

  const call = async (method: string, path: string, body?: unknown, options: { key?: string | null; bearer?: string | null } = {}) => {
    const key = options.key === undefined ? randomUUID() : options.key;
    const bearer = options.bearer === undefined ? token : options.bearer;
    const response = await fetch(`${app.url}/api/v1${path}`, {
      method,
      headers: {
        ...(bearer !== null && { Authorization: `Bearer ${bearer}` }),
        ...(key !== null && { "Idempotency-Key": key }),
        ...(body !== undefined && { "Content-Type": "application/json" }),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, body: (await response.json()) as Json };
  };
  const ok = async (method: string, path: string, body?: unknown, status = 200) => {
    const response = await call(method, path, body);
    assert.equal(response.status, status, JSON.stringify(response.body));
    return response.body.data as Json;
  };
  const refused = async (status: number, method: string, path: string, body?: unknown, pattern?: RegExp) => {
    const response = await call(method, path, body);
    assert.equal(response.status, status, JSON.stringify(response.body));
    if (pattern) assert.match(JSON.stringify(response.body.error), pattern);
    return response.body;
  };
  const balance = async (account: string) => (await pool.query("select public.account_balance($1)::text as b", [account])).rows[0].b as string;
  const item = (extra: Json = {}) => ({ categoryId: cement.id, quantity: "10", rate: "400.00", ...extra });
  const bill = (extra: Json = {}) => ({
    plotId: plotA,
    expenseDate: today,
    description: "EX cement for slab",
    paymentTerms: "paid_now",
    accountId: cash,
    items: [item()],
    ...extra,
  });

  it("sets up a plot, categories, materials, accounts and a supplier", async () => {
    plotA = (await ok("POST", "/plots", { name: "EX Plot A", ownerName: "EX Owner", ownerPhone: "9840011111", status: "active" }, 201)).id;
    plotB = (await ok("POST", "/plots", { name: "EX Plot B", ownerName: "EX Owner", ownerPhone: "9840011111", status: "active" }, 201)).id;
    cement = (await pool.query("select id, name from expense_categories where name = 'Cement'")).rows[0];
    labourCategory = (await pool.query("select id, name from expense_categories where name = 'Labour'")).rows[0];
    inactiveCategory = (await ok("POST", "/categories", { name: "EX Old", type: "other" }, 201)) as Json;
    await ok("PATCH", `/categories/${inactiveCategory.id}`, { isActive: false });
    opc = await ok("POST", "/materials", { name: "EX OPC", categoryId: cement.id, unit: "bags" }, 201);

    const opening = daysAgo(60);
    const account = async (name: string, type: string, amount: number) =>
      (await pool.query("insert into financial_accounts (account_name, account_type, opening_balance, opening_date) values ($1,$2,$3,$4) returning id", [name, type, amount, opening])).rows[0].id as string;
    cash = await account("EX Cash", "cash", 10000);
    bank = await account("EX Bank", "bank", 500);
    const party = async (name: string, code: string, role: string) => {
      const id = (await pool.query("insert into parties (party_code, party_name) values ($1,$2) returning id", [code, name])).rows[0].id as string;
      await pool.query("insert into party_role_assignments (party_id, role) values ($1,$2)", [id, role]);
      return id;
    };
    supplier = await party("EX Supplier", "EXS1", "supplier");
    worker = await party("EX Worker", "EXW1", "worker");
  });

  it("needs a sign-in, and a request key on every money write", async () => {
    for (const [method, path] of [
      ["GET", "/expenses"],
      ["GET", "/expenses/summary"],
      ["GET", "/expenses/options"],
      ["POST", "/expenses"],
      ["GET", `/expenses/${UNKNOWN}`],
      ["PATCH", `/expenses/${UNKNOWN}`],
      ["POST", `/expenses/${UNKNOWN}/post`],
      ["POST", `/expenses/${UNKNOWN}/cancel`],
      ["DELETE", `/expenses/${UNKNOWN}`],
    ] as const) {
      assert.equal((await call(method, path, undefined, { bearer: null })).status, 401, `${method} ${path}`);
    }
    assert.equal((await call("POST", "/expenses", bill(), { key: null })).status, 400);
    assert.equal((await call("POST", `/expenses/${UNKNOWN}/cancel`, undefined, { key: "short" })).status, 400);
  });

  it("offers accounts with their balance and the suppliers", async () => {
    const options = await ok("GET", "/expenses/options");
    const mine = options.accounts.find((a: Json) => a.name === "EX Cash");
    assert.deepEqual([mine.type, mine.balance], ["cash", "10000.00"]);
    assert.ok(options.suppliers.some((s: Json) => s.id === supplier));
    assert.ok(!options.suppliers.some((s: Json) => s.id === worker), "a worker is not a supplier");
  });

  let paidNow: Json;
  it("saves a paid-now expense with its items, payment and ledger entry", async () => {
    paidNow = await ok(
      "POST",
      "/expenses",
      bill({ items: [item({ materialId: opc.id, quantity: "10", rate: "400.00" }), item({ quantity: "2.5", rate: "100.10", description: "Binding wire" })] }),
      201,
    );
    assert.match(paidNow.number, /^EXP-\d{6}$/);
    // 10 x 400.00 = 4000.00; 2.5 x 100.10 = 250.25 (round half away from zero).
    assert.deepEqual([paidNow.total, paidNow.paid, paidNow.balance, paidNow.paymentStatus, paidNow.status], ["4250.25", "4250.25", "0.00", "paid", "posted"]);
    assert.deepEqual(paidNow.items.map((i: Json) => [i.description, i.unit, i.lineTotal]), [["EX OPC", "bags", "4000.00"], ["Binding wire", null, "250.25"]]);
    assert.equal(paidNow.payments[0].accountName, "EX Cash");
    assert.equal(paidNow.payments[0].method, "cash");
    assert.equal(await balance(cash), "5749.75");

    const stored = await pool.query(
      `select e.total_amount::text, e.payment_terms, p.payment_kind, p.payment_date::text, t.transaction_type, l.entry_type, l.amount::text
       from expenses e join payment_allocations a on a.expense_id = e.id join payments p on p.id = a.payment_id
       join account_transactions t on t.payment_id = p.id join account_ledger_entries l on l.transaction_id = t.id where e.id = $1`,
      [paidNow.id],
    );
    assert.deepEqual(stored.rows[0], { total_amount: "4250.25", payment_terms: "paid_now", payment_kind: "direct", payment_date: today, transaction_type: "expense_payment", entry_type: "credit", amount: "4250.25" });
  });

  let payLater: Json;
  it("saves a pay-later expense in a supplier's name, unpaid", async () => {
    payLater = await ok("POST", "/expenses", bill({ plotId: plotB, paymentTerms: "pay_later", accountId: null, partyId: supplier, expenseDate: daysAgo(3), invoiceNumber: "INV-9", items: [item({ quantity: "5", rate: "300" })] }), 201);
    assert.deepEqual([payLater.total, payLater.paid, payLater.balance, payLater.paymentStatus, payLater.partyName], ["1500.00", "0.00", "1500.00", "unpaid", "EX Supplier"]);
    assert.equal(payLater.payments.length, 0);
    assert.equal(await balance(cash), "5749.75", "no money moves");
  });

  let general: Json;
  it("saves a general company expense with no plot", async () => {
    general = await ok("POST", "/expenses", bill({ plotId: null, description: "EX office tools", expenseDate: daysAgo(1), accountId: bank, paymentMethod: "cheque", items: [item({ categoryId: labourCategory.id, quantity: "1", rate: "250" })] }), 201);
    assert.equal(general.plotId, null);
    assert.equal(general.payments[0].method, "cheque");
    assert.equal(await balance(bank), "250.00");
  });

  it("refuses bad input with clear messages and writes nothing", async () => {
    const before = (await pool.query("select count(*)::int as n from expenses")).rows[0].n;
    const cases: [string, Json, number, RegExp][] = [
      ["zero quantity", bill({ items: [item({ quantity: "0" })] }), 400, /more than zero/],
      ["negative rate", bill({ items: [item({ rate: "-5" })] }), 400, /rate/],
      ["too many decimals", bill({ items: [item({ quantity: "1.2345" })] }), 400, /3 decimals/],
      ["no items", bill({ items: [] }), 400, /at least one/],
      ["no description", bill({ description: "" }), 400, /description/],
      ["future date", bill({ expenseDate: "2999-01-01" }), 400, /future/],
      ["no plot field", (({ plotId, ...rest }) => rest)(bill()), 400, /plotId/],
      ["unknown plot", bill({ plotId: UNKNOWN }), 400, /plot was not found/],
      ["unknown category", bill({ items: [item({ categoryId: UNKNOWN })] }), 400, /category was not found/],
      ["switched-off category", bill({ items: [item({ categoryId: inactiveCategory.id })] }), 422, /switched off/],
      ["material of another category", bill({ items: [item({ categoryId: labourCategory.id, materialId: opc.id })] }), 400, /not in this category/],
      ["pay later without supplier", bill({ paymentTerms: "pay_later", accountId: null }), 422, /needs a supplier/],
      ["paid now without account", bill({ accountId: null }), 400, /account/],
      ["a worker as supplier", bill({ partyId: worker }), 422, /not a supplier/],
      ["cheque from a cash account", bill({ paymentMethod: "cheque" }), 422, /cannot pay by cheque/],
      ["invoice after the expense", bill({ invoiceDate: today, expenseDate: daysAgo(2) }), 400, /invoiceDate|expense date/],
      ["more than the account holds", bill({ items: [item({ quantity: "1", rate: "99999" })] }), 422, /Insufficient balance/],
      ["unknown field", { ...bill(), total: "1" }, 400, /./],
    ];
    for (const [label, body, status, pattern] of cases) {
      const response = await call("POST", "/expenses", body);
      assert.equal(response.status, status, `${label}: ${JSON.stringify(response.body)}`);
      assert.match(JSON.stringify(response.body.error), pattern, label);
    }
    assert.equal((await pool.query("select count(*)::int as n from expenses")).rows[0].n, before, "nothing was left behind");
    assert.equal(await balance(cash), "5749.75");
  });

  it("answers a repeated request once, and refuses a reused key for other content", async () => {
    const key = randomUUID();
    const body = bill({ description: "EX once", items: [item({ quantity: "1", rate: "10" })] });
    const first = await call("POST", "/expenses", body, { key });
    const again = await call("POST", "/expenses", body, { key });
    assert.equal(first.status, 201);
    assert.equal(again.body.data.id, first.body.data.id);
    assert.equal((await pool.query("select count(*)::int as n from expenses where description = 'EX once'")).rows[0].n, 1);
    assert.equal(await balance(cash), "5739.75", "paid once");
    const other = await call("POST", "/expenses", { ...body, description: "EX other" }, { key });
    assert.equal(other.status, 409);
    assert.equal(other.body.error.code, "IDEMPOTENCY_KEY_REUSED");
    const [a, b] = await Promise.all([call("POST", "/expenses", { ...body, description: "EX twin" }, { key: "twin-key-12345" }), call("POST", "/expenses", { ...body, description: "EX twin" }, { key: "twin-key-12345" })]);
    assert.equal(a.body.data.id, b.body.data.id);
  });

  it("saves a draft that counts for nothing, edits it, posts it, and deletes another", async () => {
    const draft = await ok("POST", "/expenses", bill({ action: "draft", accountId: null, description: "EX draft", items: [item({ quantity: "2", rate: "50" })] }), 201);
    assert.deepEqual([draft.status, draft.total, draft.paid], ["draft", "100.00", "0.00"]);
    const before = await balance(cash);
    const edited = await ok("PATCH", `/expenses/${draft.id}`, bill({ action: "draft", accountId: null, description: "EX draft edited", items: [item({ quantity: "3", rate: "50" }), item({ quantity: "1", rate: "5" })] }));
    assert.deepEqual([edited.total, edited.items.length, edited.description], ["155.00", 2, "EX draft edited"]);

    const summaryBefore = await ok("GET", `/expenses/summary?plotId=${plotA}`);
    const posted = await ok("POST", `/expenses/${draft.id}/post`, { accountId: cash });
    assert.deepEqual([posted.status, posted.paid], ["posted", "155.00"]);
    assert.equal(await balance(cash), (Number(before) - 155).toFixed(2));
    const summaryAfter = await ok("GET", `/expenses/summary?plotId=${plotA}`);
    assert.equal((Number(summaryAfter.totals.all) - Number(summaryBefore.totals.all)).toFixed(2), "155.00", "a draft is not counted until posted");

    await refused(422, "POST", `/expenses/${draft.id}/post`, { accountId: cash }, /already posted/);
    await refused(422, "DELETE", `/expenses/${draft.id}`, undefined, /Only a draft/);
    const second = await ok("POST", "/expenses", bill({ action: "draft", accountId: null, description: "EX discard" }), 201);
    assert.deepEqual((await ok("DELETE", `/expenses/${second.id}`)).deleted, true);
    await refused(404, "GET", `/expenses/${second.id}`);
  });

  it("allows only text edits once posted, and never the money", async () => {
    const edited = await ok("PATCH", `/expenses/${payLater.id}`, { description: "EX cement (corrected)", notes: "checked" });
    assert.deepEqual([edited.description, edited.notes, edited.total], ["EX cement (corrected)", "checked", "1500.00"]);
    await refused(422, "PATCH", `/expenses/${payLater.id}`, bill(), /posted expense cannot be changed/);
    await refused(400, "PATCH", `/expenses/${payLater.id}`, { total: "5" });
    await refused(400, "PATCH", `/expenses/${payLater.id}`, {}, undefined);
  });

  it("lists with pagination, filters, search and a category's own amount", async () => {
    const mixed = await ok("POST", "/expenses", bill({ description: "EX mixed bill", items: [item({ quantity: "1", rate: "700" }), item({ categoryId: labourCategory.id, quantity: "1", rate: "300" })] }), 201);
    const list = async (query: string) => (await call("GET", `/expenses?${query}`)).body;
    assert.deepEqual((await list(`search=EX mixed`)).data.map((e: Json) => e.id), [mixed.id]);
    const byCategory = await list(`categoryId=${labourCategory.id}&plotId=${plotA}`);
    const row = byCategory.data.find((e: Json) => e.id === mixed.id);
    assert.deepEqual([row.total, row.amount], ["1000.00", "300.00"], "a mixed bill shows the category's own amount");
    assert.equal(byCategory.meta.amount, "300.00");
    assert.ok((await list(`materialId=${opc.id}`)).data.every((e: Json) => e.id === paidNow.id));
    assert.deepEqual((await list(`partyId=${supplier}`)).data.map((e: Json) => e.id), [payLater.id]);
    assert.ok((await list(`plotId=general`)).data.every((e: Json) => e.plotId === null));
    assert.ok((await list(`plotId=${plotB}`)).data.every((e: Json) => e.plotId === plotB));
    assert.deepEqual((await list(`from=${daysAgo(4)}&to=${daysAgo(2)}&plotId=${plotB}`)).data.map((e: Json) => e.id), [payLater.id]);
    assert.ok((await list(`paymentTerms=pay_later&search=EX`)).data.every((e: Json) => e.paymentTerms === "pay_later"));
    const page1 = await list("search=EX&limit=2&page=1");
    const page2 = await list("search=EX&limit=2&page=2");
    assert.equal(page1.data.length, 2);
    assert.ok(page1.meta.total >= 4 && page2.data.length >= 1);
    assert.ok(!page2.data.some((e: Json) => page1.data.some((f: Json) => f.id === e.id)));
    assert.equal((await call("GET", "/expenses?from=2026-12-31&to=2026-01-01")).status, 400);
    // Newest expense date first.
    const dates = (await list("search=EX&limit=100")).data.map((e: Json) => e.date);
    assert.deepEqual(dates, [...dates].sort().reverse());
  });

  it("totals by plot, category, material and period, and they reconcile", async () => {
    // A labour day with attendance, entered the way the backend will: one expense, one labour entry, one wage line.
    const day = daysAgo(2);
    const labourDay = (await pool.query(
      "insert into expenses (expense_number, plot_id, expense_date, description, payment_terms, total_amount) values ('EXP-LAB-1', $1, $2, 'EX labour day', 'pay_later', 0) returning id",
      [plotA, day],
    )).rows[0].id;
    const entry = (await pool.query("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3) returning id", [labourDay, labourCategory.id, day])).rows[0].id;
    const labourWorker = (await pool.query("insert into labour_workers (party_id, worker_code, plot_id, default_daily_wage) values ($1,'EXW-1',$2,900) returning id", [worker, plotA])).rows[0].id;
    await pool.query("insert into labour_entry_workers (labour_entry_id, worker_id, attendance_status, daily_wage_snapshot, wage_amount) values ($1,$2,'full_day',900,900)", [entry, labourWorker]);
    await pool.query("update expenses set total_amount = 900, status = 'posted', posted_at = now() where id = $1", [labourDay]);

    const all = await ok("GET", "/expenses/summary");
    const plot = await ok("GET", `/expenses/summary?plotId=${plotA}`);
    const general = await ok("GET", "/expenses/summary?plotId=general");
    const cents = (v: string) => Math.round(Number(v) * 100);
    const sum = (rows: Json[]) => rows.reduce((s, r) => s + cents(r.amount), 0);

    for (const [label, summary] of [["all", all], ["plot", plot], ["general", general]] as const) {
      assert.equal(sum(summary.byCategory), cents(summary.totals.all), `${label}: categories add up to the total`);
    }
    assert.equal(sum(all.byPlot), cents(all.totals.all), "plots plus general company expenses make the business total");
    assert.ok(all.byPlot.some((p: Json) => p.plotId === null && p.name === "General company expenses"));
    assert.equal(cents(all.totals.all), cents(plot.totals.all) + cents(general.totals.all) + cents((await ok("GET", `/expenses/summary?plotId=${plotB}`)).totals.all) + sum(all.byPlot.filter((p: Json) => p.plotId && ![plotA, plotB].includes(p.plotId))));
    assert.equal(plot.byPlot, null, "a plot's own summary has no plot breakdown");

    // The labour day's wages count once, under Labour, beside the item bill in the same category.
    const labourRow = plot.byCategory.find((c: Json) => c.name === "Labour");
    assert.equal(labourRow.amount, "1200.00", "900 attendance wages + 300 labour item");
    assert.equal(plot.byCategory.find((c: Json) => c.name === "Cement").amount, (cents(plot.totals.all) / 100 - 1200).toFixed(2));
    assert.ok(plot.byCategory.length >= 2 && plot.byCategory.some((c: Json) => c.amount === "0.00"), "categories with nothing spent are still listed");
    assert.ok(plot.byCategory.every((c: Json) => c.type && c.name));

    const material = plot.byMaterial.find((m: Json) => m.name === "EX OPC");
    assert.deepEqual([material.amount, material.quantities], ["4000.00", [{ unit: "bags", quantity: "10.000" }]]);

    assert.equal(plot.totals.today, "5425.25", "today's expenses on plot A (by expense date)");
    const range = await ok("GET", `/expenses/summary?plotId=${plotA}&from=${day}&to=${day}`);
    assert.equal(range.totals.range, "900.00");
    assert.equal(range.totals.all, plot.totals.all, "the cumulative total ignores the range");
    assert.equal(sum(range.byCategory), 90000);

    // A bill paid later still counts on its own date: pay-later and paid-now bills are both in the totals.
    assert.equal((await ok("GET", `/expenses/summary?plotId=${plotB}`)).totals.all, "1500.00");
    await refused(400, "GET", "/expenses/summary?plotId=nope");
  });

  it("keeps attendance with a plot, not the company", async () => {
    const orphan = (await pool.query("insert into expenses (expense_number, plot_id, expense_date, description, payment_terms) values ('EXP-LAB-2', null, $1, 'EX bad', 'pay_later') returning id", [today])).rows[0].id;
    await assert.rejects(
      pool.query("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3)", [orphan, labourCategory.id, today]),
      /must belong to a plot/,
    );
  });

  it("cancels: returns the money, drops the expense from totals, and refuses repeats", async () => {
    const target = await ok("POST", "/expenses", bill({ description: "EX to cancel", items: [item({ quantity: "1", rate: "1000" })] }), 201);
    const money = await balance(cash);
    const totalBefore = (await ok("GET", `/expenses/summary?plotId=${plotA}`)).totals.all;
    const cancelled = await ok("POST", `/expenses/${target.id}/cancel`);
    assert.equal(cancelled.status, "reversed");
    assert.equal(cancelled.payments[0].status, "reversed");
    assert.equal(await balance(cash), (Number(money) + 1000).toFixed(2));
    assert.equal((Number(totalBefore) - Number((await ok("GET", `/expenses/summary?plotId=${plotA}`)).totals.all)).toFixed(2), "1000.00");
    await refused(422, "POST", `/expenses/${target.id}/cancel`, undefined, /already cancelled/);
    await refused(422, "PATCH", `/expenses/${target.id}`, { description: "x" }, /cancelled/);
    assert.ok(!(await ok("GET", "/expenses?search=EX to cancel")).length, "cancelled is hidden from the default list");
    assert.equal((await call("GET", "/expenses?status=reversed&search=EX to cancel")).body.data.length, 1);

    // A pay-later expense with a payment against it must have the payment cancelled first (financial_logic.md 3.6).
    const client = await pool.connect();
    try {
      await client.query("begin");
      const payment = (await client.query(
        `insert into payments (payment_number, party_id, account_id, payment_date, amount, payment_method, status, posted_at, payment_kind)
         values ('PAY-EXT-1', $1, $2, $3, 500, 'cash', 'posted', now(), 'supplier') returning id`,
        [supplier, cash, today],
      )).rows[0].id;
      await client.query("insert into payment_allocations (payment_id, expense_id, allocated_amount) values ($1,$2,500)", [payment, payLater.id]);
      const tx = (await client.query(
        `insert into account_transactions (transaction_number, transaction_type, payment_id, source_account_id, transaction_date, amount, status, posted_at)
         values ('TXN-EXT-1', 'supplier_payment', $1, $2, $3, 500, 'posted', now()) returning id`,
        [payment, cash, today],
      )).rows[0].id;
      await client.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,'credit',500,$3)", [tx, cash, today]);
      await client.query("commit");
    } finally {
      client.release();
    }
    const partly = await ok("GET", `/expenses/${payLater.id}`);
    assert.deepEqual([partly.paid, partly.balance, partly.paymentStatus], ["500.00", "1000.00", "part_paid"]);
    await refused(422, "POST", `/expenses/${payLater.id}/cancel`, undefined, /Cancel them first/);
  });

  it("refuses unknown expenses and bad ids", async () => {
    await refused(404, "GET", `/expenses/${UNKNOWN}`);
    await refused(404, "POST", `/expenses/${UNKNOWN}/cancel`);
    await refused(404, "POST", `/expenses/${UNKNOWN}/post`, {});
    await refused(400, "GET", "/expenses/not-an-id");
  });
});
