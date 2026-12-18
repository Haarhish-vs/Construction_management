// Labour and attendance against the throwaway local PostgreSQL from `npm run test:db`, with every database rule on.
// The database is shared with the other tests, so everything here is found by its "LB" names.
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

describe("labour and attendance against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let plotA: string;
  let plotB: string;
  let carpenter: string;
  let cement: string;
  let cash: string;
  let bank: string;
  let off: string;
  let w1: Json;
  let w2: Json;
  let w3: Json;
  let w4: Json;
  let w5: Json;
  let day1: Json;
  let day2: Json;
  let day3: Json;
  let day4: Json;
  let payment1: Json;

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
    await pool.query("delete from expense_categories where name = 'LB Carpenter Lbr'");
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
  const list = async (path: string) => {
    const response = await call("GET", path);
    assert.equal(response.status, 200, JSON.stringify(response.body));
    return { items: response.body.data as Json[], meta: response.body.meta as Json };
  };
  const refused = async (status: number, method: string, path: string, body?: unknown, pattern?: RegExp) => {
    const response = await call(method, path, body);
    assert.equal(response.status, status, JSON.stringify(response.body));
    if (pattern) assert.match(JSON.stringify(response.body.error), pattern);
    return response.body;
  };
  const balance = async (account: string) => (await pool.query("select public.account_balance($1)::text as b", [account])).rows[0].b as string;
  const worker = (name: string, plotId: string, dailyWage: string, extra: Json = {}) =>
    ok("POST", "/labour/workers", { name, phone: null, plotId, dailyWage, ...extra }, 201);
  const dayBody = (date: string, lines: Json[], extra: Json = {}) => ({
    plotId: plotA,
    date,
    paymentTerms: "pay_later",
    lines,
    action: "post",
    ...extra,
  });
  const mark = (w: Json, status: string, wage?: string) => ({ workerId: w.id, status, ...(wage && { wage }) });
  const lineOf = (day: Json, w: Json) => day.lines.find((line: Json) => line.workerId === w.id) as Json;
  const workerNow = async (w: Json) => ok("GET", `/labour/workers/${w.id}`);
  /** The definition in docs/financial_logic.md 4.3, straight from the tables. */
  const unpaidInDb = async (workerId: string) =>
    (
      await pool.query(
        `select (coalesce(sum(w.wage_amount), 0) - coalesce(sum(case
            when exists (select 1 from payment_allocations a join payments p on p.id = a.payment_id
                         where a.expense_id = e.id and p.status = 'posted' and p.payment_kind = 'wage' and p.party_id is null) then w.wage_amount
            else least(w.wage_amount, coalesce((select sum(a.allocated_amount) from payment_allocations a join payments p on p.id = a.payment_id
                         where a.expense_id = e.id and p.status = 'posted' and p.payment_kind = 'wage' and p.party_id = lw.party_id), 0)) end), 0))::text as u
         from labour_entry_workers w join labour_entries le on le.id = w.labour_entry_id join expenses e on e.id = le.expense_id
         join labour_workers lw on lw.id = w.worker_id where w.worker_id = $1 and e.status = 'posted'`,
        [workerId],
      )
    ).rows[0].u as string;

  it("sets up plots, accounts and categories", async () => {
    plotA = (await ok("POST", "/plots", { name: "LB Plot A", ownerName: "LB Owner", ownerPhone: "9840033331", status: "active" }, 201)).id;
    plotB = (await ok("POST", "/plots", { name: "LB Plot B", ownerName: "LB Owner B", ownerPhone: "9840033332", status: "active" }, 201)).id;
    // Added for this test and removed again, because other tests count the categories.
    carpenter = (await pool.query("insert into expense_categories (name, category_type) values ('LB Carpenter Lbr', 'labour') returning id")).rows[0].id;
    cement = (await pool.query("select id from expense_categories where name = 'Cement'")).rows[0].id;
    const opening = daysAgo(60);
    const account = async (name: string, type: string, amount: number, active = true) =>
      (await pool.query("insert into financial_accounts (account_name, account_type, opening_balance, opening_date, is_active) values ($1,$2,$3,$4,$5) returning id", [name, type, amount, opening, active])).rows[0].id as string;
    cash = await account("LB Cash", "cash", 10000);
    bank = await account("LB Bank", "bank", 300);
    off = await account("LB Closed", "cash", 5000, false);
  });

  it("needs a sign-in, and a request key on every money write", async () => {
    for (const path of ["/labour/workers", "/labour/summary", "/labour/days", "/labour/payments", "/labour/wages"]) {
      const response = await call("GET", path, undefined, { bearer: null });
      assert.equal(response.status, 401, path);
    }
    assert.equal((await call("POST", "/labour/workers", { name: "x" }, { bearer: null })).status, 401);
    assert.equal((await call("POST", "/labour/days", {}, { key: null })).status, 400);
    assert.equal((await call("POST", "/labour/payments", {}, { key: null })).status, 400);
    assert.equal((await call("POST", `/labour/days/${UNKNOWN}/post`, {}, { key: null })).status, 400);
    assert.equal((await call("POST", `/labour/payments/${UNKNOWN}/cancel`, undefined, { key: null })).status, 400);
  });

  it("registers and edits workers, refuses duplicates and bad input", async () => {
    w1 = await worker("LB Mason", plotA, "500.00", { phone: "9840011111", skill: "Mason", joiningDate: "2026-01-05" });
    assert.equal(w1.isActive, true);
    assert.equal(w1.dailyWage, "500.00");
    assert.equal(w1.plotName, "LB Plot A");
    assert.equal(w1.hasAttendance, false);
    assert.match(w1.code, /^WRK-/);
    w2 = await worker("LB Helper", plotA, "300.00", { phone: "9840011112" });
    w3 = await worker("LB Painter", plotA, "0.00", { phone: "9840011113", skill: "Painter" });
    w4 = await worker("LB Spare", plotA, "400.00");
    // The same person on another plot is a second record (3.2).
    w5 = await worker("LB Mason", plotB, "450.00", { phone: "9840011111" });

    await refused(409, "POST", "/labour/workers", { name: "lb mason", plotId: plotA, dailyWage: "100.00" }, /already exists/);
    await refused(409, "POST", "/labour/workers", { name: "Someone", phone: "9840011112", plotId: plotA, dailyWage: "100.00" }, /already exists/);
    await refused(400, "POST", "/labour/workers", { name: "", plotId: plotA, dailyWage: "100.00" });
    await refused(400, "POST", "/labour/workers", { name: "LB X", plotId: plotA });
    await refused(400, "POST", "/labour/workers", { name: "LB X", plotId: plotA, dailyWage: "-5" });
    await refused(400, "POST", "/labour/workers", { name: "LB X", plotId: plotA, dailyWage: "100.00", phone: "12" });
    await refused(400, "POST", "/labour/workers", { name: "LB X", plotId: plotA, dailyWage: "100.00", extra: 1 });
    await refused(400, "POST", "/labour/workers", { name: "LB X", plotId: UNKNOWN, dailyWage: "100.00" }, /plot was not found/);

    const edited = await ok("PATCH", `/labour/workers/${w2.id}`, { skill: "Helper", dailyWage: "320.00", notes: "Good" });
    assert.equal(edited.dailyWage, "320.00");
    assert.equal(edited.skill, "Helper");
    await ok("PATCH", `/labour/workers/${w2.id}`, { dailyWage: "300.00" });
    await refused(409, "PATCH", `/labour/workers/${w2.id}`, { name: "LB Mason" }, /already exists/);
    await refused(400, "PATCH", `/labour/workers/${w2.id}`, {});
    await refused(404, "PATCH", `/labour/workers/${UNKNOWN}`, { skill: "x" });
    await refused(404, "GET", `/labour/workers/${UNKNOWN}`);
  });

  it("lists workers with search, status, plot and paging, and keeps them out of the supplier list", async () => {
    const all = await list("/labour/workers?search=LB&limit=100");
    assert.equal(all.meta.total, 5);
    assert.equal((await list(`/labour/workers?plotId=${plotB}`)).items.length, 1);
    assert.equal((await list("/labour/workers?search=9840011112")).items[0]?.name, "LB Helper");
    assert.equal((await list("/labour/workers?search=Painter")).items[0]?.name, "LB Painter");
    const paged = await list("/labour/workers?search=LB&limit=2&page=3");
    assert.equal(paged.items.length, 1);
    assert.equal(paged.meta.total, 5);

    await ok("PATCH", `/labour/workers/${w4.id}`, { isActive: false });
    assert.equal((await list("/labour/workers?search=LB")).meta.total, 4);
    assert.equal((await list("/labour/workers?search=LB&status=inactive")).items[0]?.name, "LB Spare");
    assert.equal((await list("/labour/workers?search=LB&status=all")).meta.total, 5);
    await ok("PATCH", `/labour/workers/${w4.id}`, { isActive: true });

    const suppliers = await list("/suppliers?search=LB&status=all");
    assert.equal(suppliers.items.length, 0, "workers are not suppliers");
    await refused(400, "GET", "/labour/workers?status=bogus");
  });

  it("moves a worker to another plot only while they have no attendance", async () => {
    const moved = await ok("PATCH", `/labour/workers/${w4.id}`, { plotId: plotB });
    assert.equal(moved.plotId, plotB);
    await ok("PATCH", `/labour/workers/${w4.id}`, { plotId: plotA });
    assert.equal((await list("/labour/workers?attendance=none&search=LB")).items.some((w) => w.id === w4.id), true);
    await refused(400, "PATCH", `/labour/workers/${w4.id}`, { plotId: UNKNOWN }, /plot was not found/);
  });

  it("saves attendance as a draft with the wage rules of 3.2", async () => {
    const d = await ok("POST", "/labour/days", dayBody(daysAgo(5), [mark(w1, "full_day"), mark(w2, "half_day"), mark(w3, "full_day", "700.00")], { action: "draft" }), 201);
    assert.equal(d.status, "draft");
    assert.equal(d.total, "1350.00");
    assert.equal(lineOf(d, w1).wage, "500.00");
    assert.equal(lineOf(d, w2).wage, "150.00", "half a day is half the usual wage");
    assert.equal(lineOf(d, w3).wage, "700.00", "a worker with no daily wage is paid the wage typed");
    assert.equal(lineOf(d, w3).rate, "0.00");
    assert.deepEqual([d.full, d.half, d.absent], [2, 1, 0]);
    assert.equal((await workerNow(w1)).hasAttendance, true, "a draft already ties the worker to their plot");
    await refused(422, "PATCH", `/labour/workers/${w1.id}`, { plotId: plotB }, /already has attendance/);

    // A draft is replaced as a whole: a typed wage overrides the usual one, absent is always 0.
    const replaced = await ok("PUT", `/labour/days/${d.id}`, dayBody(daysAgo(5), [mark(w1, "full_day", "550.00"), mark(w2, "absent"), mark(w3, "half_day", "400.00")], { action: "draft" }));
    assert.equal(replaced.total, "950.00");
    assert.equal(lineOf(replaced, w2).wage, "0.00");
    assert.equal(lineOf(replaced, w2).units, 0);
    assert.equal(lineOf(replaced, w3).units, 0.5);
    day1 = await ok("PUT", `/labour/days/${d.id}`, dayBody(daysAgo(5), [mark(w1, "full_day"), mark(w2, "half_day"), mark(w3, "full_day", "700.00")], { action: "draft" }));
    assert.equal(day1.total, "1350.00");
    assert.equal(day1.number, d.number, "the same draft, not a copy");
  });

  it("refuses bad attendance and changes nothing", async () => {
    const before = (await pool.query("select count(*)::int as n from expenses")).rows[0].n;
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w3, "full_day")]), /no daily wage/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "absent", "100.00")]), /absent worker has no wage/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "full_day", "0.00")]), /more than zero/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "full_day"), mark(w1, "half_day")]), /appears twice/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), []), undefined);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "present")]));
    await refused(400, "POST", "/labour/days", dayBody("2999-01-01", [mark(w1, "full_day")]), /future/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "full_day")], { plotId: UNKNOWN }), /plot was not found/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark({ id: UNKNOWN }, "full_day")]), /worker was not found/);
    await refused(422, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w5, "full_day")]), /belongs to another plot/);
    await refused(422, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "full_day")], { categoryId: cement }), /not a labour category/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "full_day")], { categoryId: UNKNOWN }), /category was not found/);
    await ok("PATCH", `/labour/workers/${w4.id}`, { isActive: false });
    await refused(422, "POST", "/labour/days", dayBody(daysAgo(4), [mark(w4, "full_day")]), /switched off/);
    await ok("PATCH", `/labour/workers/${w4.id}`, { isActive: true });
    await refused(422, "POST", "/labour/days", dayBody(daysAgo(5), [mark(w1, "full_day")]), /already has attendance/);
    assert.equal((await pool.query("select count(*)::int as n from expenses")).rows[0].n, before, "nothing was saved");
  });

  it("posts a day so that wages equal attendance and are counted once", async () => {
    const posted = await ok("POST", `/labour/days/${day1.id}/post`, {});
    assert.equal(posted.status, "posted");
    assert.equal(posted.total, "1350.00");
    assert.equal(posted.paid, "0.00");
    assert.equal(posted.unpaid, "1350.00");
    const sum = (await pool.query("select sum(w.wage_amount)::text as s from labour_entry_workers w join labour_entries le on le.id = w.labour_entry_id where le.expense_id = $1", [day1.id])).rows[0].s;
    assert.equal(sum, "1350.00");
    assert.equal(posted.category, "Labour");
    await refused(422, "POST", `/labour/days/${day1.id}/post`, {}, /already posted/);

    day2 = await ok("POST", "/labour/days", dayBody(daysAgo(4), [mark(w1, "full_day"), mark(w2, "full_day")]), 201);
    assert.equal(day2.total, "800.00");
    assert.equal(day2.status, "posted");
    // A day can be saved under another labour category; the draft is deleted again.
    const trade = await ok("POST", "/labour/days", dayBody(daysAgo(6), [mark(w1, "full_day")], { categoryId: carpenter, action: "draft" }), 201);
    assert.equal(trade.category, "LB Carpenter Lbr");
    await ok("DELETE", `/labour/days/${trade.id}`);

    // It is an expense without a supplier, so the expense list and totals already hold it: no second copy exists.
    assert.equal((await pool.query("select count(*)::int as n from expenses where plot_id = $1 and status = 'posted'", [plotA])).rows[0].n, 2);
    const summary = await ok("GET", `/expenses/summary?plotId=${plotA}`);
    assert.equal(summary.totals.all, "2150.00");
    const expense = await ok("GET", `/expenses/${day1.id}`);
    assert.equal(expense.isLabour, true);
  });

  it("locks posted attendance in the database", async () => {
    const line = (await pool.query("select id from labour_entry_workers where labour_entry_id in (select id from labour_entries where expense_id = $1) limit 1", [day1.id])).rows[0].id;
    await assert.rejects(pool.query("update labour_entry_workers set wage_amount = 1 where id = $1", [line]), /Items and attendance can only be changed/);
    await assert.rejects(pool.query("delete from labour_entry_workers where id = $1", [line]), /Items and attendance can only be changed/);
    await refused(422, "PUT", `/labour/days/${day1.id}`, dayBody(daysAgo(5), [mark(w1, "full_day")]), /Cancel the day/);
    await refused(422, "DELETE", `/labour/days/${day1.id}`, undefined, /Only a draft/);
    await refused(404, "GET", `/labour/days/${UNKNOWN}`);
  });

  it("pays a day when it is entered, from an account that cannot go below zero", async () => {
    const before = await balance(cash);
    day3 = await ok("POST", "/labour/days", dayBody(daysAgo(3), [mark(w1, "half_day"), mark(w2, "absent")], { paymentTerms: "paid_now", accountId: cash }), 201);
    assert.equal(day3.total, "250.00");
    assert.equal(day3.paid, "250.00");
    assert.equal(day3.unpaid, "0.00");
    assert.equal(day3.payments.length, 1);
    assert.equal(day3.payments[0].workerName, null, "a whole day names nobody");
    assert.equal(Number(before) - Number(await balance(cash)), 250);
    const payment = (await pool.query("select payment_kind, party_id, amount::text as a from payments where id = $1", [day3.payments[0].id])).rows[0];
    assert.deepEqual([payment.payment_kind, payment.party_id, payment.a], ["wage", null, "250.00"]);
    const transaction = (await pool.query("select transaction_type from account_transactions where payment_id = $1", [day3.payments[0].id])).rows[0];
    assert.equal(transaction.transaction_type, "wage_payment");

    const dayCount = async () => (await pool.query("select count(*)::int as n from expenses where plot_id = $1", [plotB])).rows[0].n;
    await refused(422, "POST", "/labour/days", dayBody(daysAgo(5), [mark(w5, "full_day")], { plotId: plotB, paymentTerms: "paid_now", accountId: bank }), /Insufficient balance/);
    assert.equal(await dayCount(), 0, "the day was not saved either");
    await refused(422, "POST", "/labour/days", dayBody(daysAgo(5), [mark(w5, "full_day")], { plotId: plotB, paymentTerms: "paid_now", accountId: off }), /switched off/);
    await refused(422, "POST", "/labour/days", dayBody(daysAgo(5), [mark(w5, "full_day")], { plotId: plotB, paymentTerms: "paid_now", accountId: cash, paymentMethod: "bank" }), /cash account cannot pay by bank/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(5), [mark(w5, "full_day")], { plotId: plotB, paymentTerms: "paid_now" }), /Choose the account/);
    await refused(400, "POST", "/labour/days", dayBody(daysAgo(5), [mark(w5, "full_day")], { plotId: plotB, paymentTerms: "paid_now", accountId: UNKNOWN }), /account was not found/);
    assert.equal(await dayCount(), 0);
  });

  it("works out unpaid wages as posted wages minus valid payments", async () => {
    // W1: 500 + 500 + 250(paid whole). W2: 150 + 300 + 0. W3: 700.
    assert.equal((await workerNow(w1)).unpaid, "1000.00");
    assert.equal((await workerNow(w1)).wages, "1250.00");
    assert.equal((await workerNow(w1)).paid, "250.00");
    assert.equal((await workerNow(w2)).unpaid, "450.00");
    assert.equal((await workerNow(w3)).unpaid, "700.00");
    assert.equal((await workerNow(w1)).days, 2.5);
    for (const w of [w1, w2, w3]) assert.equal((await workerNow(w)).unpaid, await unpaidInDb(w.id));

    const owed = await ok("GET", `/labour/workers/${w1.id}/owed`);
    assert.equal(owed.owed, "1000.00");
    assert.deepEqual(owed.days.map((d: Json) => d.unpaid), ["500.00", "500.00"]);
  });

  it("pays a worker in part, oldest day first, and keeps every rupee allocated", async () => {
    const before = await balance(cash);
    const key = randomUUID();
    const body = { workerId: w1.id, accountId: cash, amount: "700.00", referenceNumber: "REF1" };
    const first = await call("POST", "/labour/payments", body, { key });
    assert.equal(first.status, 201, JSON.stringify(first.body));
    payment1 = first.body.data;
    assert.equal(payment1.amount, "700.00");
    assert.equal(payment1.wholeDay, false);
    assert.equal(payment1.workerName, "LB Mason");
    assert.deepEqual(payment1.allocations.map((a: Json) => [a.number, a.allocated]), [[day1.number, "500.00"], [day2.number, "200.00"]]);
    assert.equal(Number(before) - Number(await balance(cash)), 700);
    assert.equal((await workerNow(w1)).unpaid, "300.00");
    assert.equal((await workerNow(w1)).unpaid, await unpaidInDb(w1.id));

    // The same key and body is the same payment; the same key with another body is refused.
    const again = await call("POST", "/labour/payments", body, { key });
    assert.equal(again.body.data.id, payment1.id);
    assert.equal(Number(before) - Number(await balance(cash)), 700, "paid once");
    assert.equal((await call("POST", "/labour/payments", { ...body, amount: "701.00" }, { key })).status, 409);

    const ledger = (await pool.query("select entry_type, amount::text as a from account_ledger_entries where transaction_id = (select id from account_transactions where payment_id = $1)", [payment1.id])).rows;
    assert.deepEqual(ledger, [{ entry_type: "credit", a: "700.00" }]);
  });

  it("refuses overpayment, advances and wrong allocations", async () => {
    const pay = (extra: Json) => ({ workerId: w1.id, accountId: cash, amount: "100.00", ...extra });
    await refused(422, "POST", "/labour/payments", pay({ amount: "300.01" }), /owed ₹300.00.*advances are not supported/);
    await refused(422, "POST", "/labour/payments", pay({ workerId: w5.id }), /owed nothing/);
    await refused(400, "POST", "/labour/payments", pay({ allocations: [{ expenseId: day1.id, amount: "100.00" }] }), /not a day this worker is still owed for/);
    await refused(400, "POST", "/labour/payments", pay({ allocations: [{ expenseId: day3.id, amount: "100.00" }] }), /not a day this worker is still owed for/);
    await refused(422, "POST", "/labour/payments", pay({ allocations: [{ expenseId: day2.id, amount: "99.00" }] }), /Every rupee must be allocated/);
    await refused(422, "POST", "/labour/payments", pay({ amount: "400.00", allocations: [{ expenseId: day2.id, amount: "400.00" }] }), /owed|left to pay/);
    await refused(400, "POST", "/labour/payments", pay({ allocations: [{ expenseId: day2.id, amount: "50.00" }, { expenseId: day2.id, amount: "50.00" }] }), /appears twice/);
    await refused(400, "POST", "/labour/payments", pay({ workerId: UNKNOWN }), /worker was not found/);
    await refused(400, "POST", "/labour/payments", pay({ accountId: UNKNOWN }), /not an account/);
    await refused(422, "POST", "/labour/payments", pay({ accountId: off }), /switched off/);
    await refused(422, "POST", "/labour/payments", pay({ accountId: cash, paymentMethod: "cheque" }), /cash account cannot pay by cheque/);
    await refused(400, "POST", "/labour/payments", pay({ paymentDate: "2999-01-01" }), /future/);
    await refused(422, "POST", "/labour/payments", pay({ paymentDate: daysAgo(10) }), /before the day it pays/);
    await refused(400, "POST", "/labour/payments", { accountId: cash, amount: "100.00" });
    await refused(400, "POST", "/labour/payments", pay({ dayId: day2.id }));
    assert.equal((await workerNow(w1)).unpaid, "300.00", "none of those saved anything");
  });

  it("pays a whole day at once, only when nothing of it is paid", async () => {
    day4 = await ok("POST", "/labour/days", dayBody(daysAgo(2), [mark(w2, "full_day"), mark(w3, "full_day", "700.00")]), 201);
    assert.equal(day4.total, "1000.00");
    await refused(422, "POST", "/labour/payments", { dayId: day2.id, accountId: cash }, /already has wage payments/);
    await refused(422, "POST", "/labour/payments", { dayId: day3.id, accountId: cash }, /already has wage payments/);
    await refused(400, "POST", "/labour/payments", { dayId: UNKNOWN, accountId: cash }, /day was not found/);
    await refused(422, "POST", "/labour/payments", { dayId: day4.id, accountId: bank }, /Insufficient balance/);
    const before = await balance(cash);
    const whole = await ok("POST", "/labour/payments", { dayId: day4.id, accountId: cash, referenceNumber: "WHOLE" }, 201);
    assert.equal(whole.wholeDay, true);
    assert.equal(whole.amount, "1000.00");
    assert.equal(whole.partyId, null);
    assert.equal(Number(before) - Number(await balance(cash)), 1000);
    const detail = await ok("GET", `/labour/days/${day4.id}`);
    assert.equal(detail.paid, "1000.00");
    assert.equal(lineOf(detail, w2).unpaid, "0.00");
    assert.equal(lineOf(detail, w3).unpaid, "0.00");
    // Their other days are still owed; this day is not owed twice.
    assert.equal((await workerNow(w2)).unpaid, "450.00");
    assert.equal((await workerNow(w3)).unpaid, "700.00");
    for (const w of [w1, w2, w3]) assert.equal((await workerNow(w)).unpaid, await unpaidInDb(w.id));
    await refused(422, "POST", "/labour/payments", { workerId: w2.id, accountId: cash, amount: "451.00" }, /owed ₹450.00/);
    await refused(422, "POST", "/labour/payments", { dayId: day4.id, accountId: cash }, /already has wage payments/);
  });

  it("pays with the user's own split and keeps account balances above zero", async () => {
    const chosen = await ok("POST", "/labour/payments", { workerId: w2.id, accountId: cash, amount: "450.00", allocations: [{ expenseId: day2.id, amount: "300.00" }, { expenseId: day1.id, amount: "150.00" }] }, 201);
    assert.deepEqual(chosen.allocations.map((a: Json) => [a.number, a.allocated]), [[day1.number, "150.00"], [day2.number, "300.00"]]);
    assert.equal((await workerNow(w2)).unpaid, "0.00");
    const below = (await pool.query("select count(*)::int as n from financial_accounts where account_name like 'LB %' and public.account_balance(id) < 0")).rows[0].n;
    assert.equal(below, 0);
  });

  it("cancels a wage payment and puts the money and the wages back", async () => {
    const before = await balance(cash);
    const cancelled = await ok("POST", `/labour/payments/${payment1.id}/cancel`);
    assert.equal(cancelled.status, "reversed");
    assert.equal(Number(await balance(cash)) - Number(before), 700);
    assert.equal((await workerNow(w1)).unpaid, "1000.00");
    assert.equal((await workerNow(w1)).unpaid, await unpaidInDb(w1.id));
    const ledger = (await pool.query("select entry_type, amount::text as a from account_ledger_entries where transaction_id = (select id from account_transactions where payment_id = $1) order by created_at", [payment1.id])).rows;
    assert.deepEqual(ledger.map((l) => l.entry_type).sort(), ["credit", "debit"]);
    await refused(422, "POST", `/labour/payments/${payment1.id}/cancel`, undefined, /already cancelled/);
    await refused(404, "POST", `/labour/payments/${UNKNOWN}/cancel`);
    // A payment that settled a day paid when it was entered is undone by cancelling that day.
    await refused(422, "POST", `/labour/payments/${day3.payments[0].id}/cancel`, undefined, /Cancel that day instead/);
    // After it is cancelled the same worker can be paid again.
    const again = await ok("POST", "/labour/payments", { workerId: w1.id, accountId: cash, amount: "1000.00" }, 201);
    assert.equal(again.allocations.length, 2);
    assert.equal((await workerNow(w1)).unpaid, "0.00");
  });

  it("cancels a day: its payment is reversed, and a day with wage payments must wait", async () => {
    await refused(422, "POST", `/labour/days/${day1.id}/cancel`, undefined, /wage payments\. Cancel them first/);
    const before = await balance(cash);
    const cancelled = await ok("POST", `/labour/days/${day3.id}/cancel`);
    assert.equal(cancelled.status, "reversed");
    assert.equal(Number(await balance(cash)) - Number(before), 250);
    assert.equal((await workerNow(w1)).wages, "1000.00", "a cancelled day is no longer a wage");
    await refused(422, "POST", `/labour/days/${day3.id}/cancel`, undefined, /already cancelled/);
    // Correction: the same worker and date can be entered again.
    const again = await ok("POST", "/labour/days", dayBody(daysAgo(3), [mark(w1, "full_day"), mark(w2, "full_day")]), 201);
    assert.equal(again.total, "800.00");
    await refused(404, "POST", `/labour/days/${UNKNOWN}/cancel`);
  });

  it("adds a worker to a date in a new entry, and deletes only drafts", async () => {
    const draft = await ok("POST", "/labour/days", dayBody(daysAgo(5), [mark(w4, "full_day")], { action: "draft" }), 201);
    assert.equal(draft.total, "400.00");
    const gone = await ok("DELETE", `/labour/days/${draft.id}`);
    assert.equal(gone.deleted, true);
    assert.equal((await pool.query("select count(*)::int as n from expenses where id = $1", [draft.id])).rows[0].n, 0);
    await refused(404, "GET", `/labour/days/${draft.id}`);
    await refused(404, "DELETE", `/labour/days/${UNKNOWN}`);
  });

  it("shows attendance history, days, wage payments and filters", async () => {
    const history = await list(`/labour/workers/${w1.id}/attendance?limit=100&status=all`);
    assert.equal(history.meta.total, 4, "three posted days and the cancelled one");
    const posted = history.items.filter((item) => item.dayStatus === "posted");
    assert.equal(posted.length, 3);
    assert.equal(history.meta.totals.wages, "1500.00");
    assert.equal(history.meta.totals.paid, "1000.00");
    assert.equal(history.meta.totals.unpaid, await unpaidInDb(w1.id));
    const unpaid = await list(`/labour/workers/${w3.id}/attendance?state=unpaid`);
    assert.deepEqual(unpaid.items.map((item) => item.unpaid), ["700.00"]);
    assert.equal((await list(`/labour/workers/${w1.id}/attendance?from=${daysAgo(4)}&to=${daysAgo(4)}`)).items.length, 1);
    assert.equal((await list(`/labour/workers/${w1.id}/attendance?status=reversed`)).items.length, 1);

    const days = await list(`/labour/days?plotId=${plotA}&limit=100`);
    assert.equal(days.meta.total, 5);
    assert.equal((await list(`/labour/days?plotId=${plotA}&status=reversed`)).items[0].number, day3.number);
    assert.equal((await list(`/labour/days?workerId=${w3.id}`)).meta.total, 2);
    assert.equal((await list(`/labour/days?plotId=${plotB}`)).meta.total, 0);
    assert.equal((await list(`/labour/days?plotId=${plotA}&state=unpaid`)).items.every((d) => d.unpaid !== "0.00"), true);
    assert.equal((await list(`/labour/days?from=${daysAgo(2)}&to=${daysAgo(2)}`)).items.length, 1);

    const payments = await list("/labour/payments?limit=100");
    assert.ok(payments.items.every((p) => p.status === "posted"));
    const everything = await list("/labour/payments?status=all&limit=100");
    assert.ok(everything.items.some((p) => p.status === "reversed"));
    assert.equal(everything.meta.amount, payments.meta.amount, "cancelled payments are not totalled");
    assert.equal((await list(`/labour/payments?workerId=${w2.id}`)).items.length >= 2, true);
    assert.equal((await list(`/labour/payments?plotId=${plotB}`)).items.length, 0);
    const one = await ok("GET", `/labour/payments/${payments.items[0].id}`);
    assert.ok(one.transactionNumber);
    await refused(404, "GET", `/labour/payments/${UNKNOWN}`);
    await refused(404, "GET", `/payments/${payments.items[0].id}`);
  });

  it("totals labour per plot, per worker, per day and per month, and reconciles with the tables", async () => {
    const summary = await ok("GET", "/labour/summary");
    const sql = (await pool.query(
      `select coalesce(sum(w.wage_amount), 0)::text as wages, coalesce(sum(w.attendance_units), 0)::float8 as days
       from labour_entry_workers w join labour_entries le on le.id = w.labour_entry_id join expenses e on e.id = le.expense_id
       join labour_workers lw on lw.id = w.worker_id where e.status = 'posted' and lw.worker_code like 'WRK-%'
         and e.plot_id in ($1, $2)`, [plotA, plotB])).rows[0];
    const scoped = await ok("GET", `/labour/summary?plotId=${plotA}`);
    assert.equal(scoped.all.wages, sql.wages);
    assert.equal(scoped.all.days, sql.days);
    assert.equal(scoped.all.unpaid, (await pool.query(
      `select (sum(e.total_amount) - sum((select coalesce(sum(a.allocated_amount), 0) from payment_allocations a join payments p on p.id = a.payment_id where a.expense_id = e.id and p.status = 'posted')))::text as u
       from expenses e join labour_entries le on le.expense_id = e.id where e.status = 'posted' and e.plot_id = $1`, [plotA])).rows[0].u);
    assert.equal(scoped.workers.total, 4);
    assert.equal(scoped.byWorker.reduce((sum: number, w: Json) => sum + Number(w.wages), 0).toFixed(2), scoped.all.wages);
    assert.equal(scoped.byPlot.length, 0, "one plot has no plot comparison");
    assert.equal(summary.byPlot.find((p: Json) => p.plotId === plotA).wages, scoped.all.wages);
    assert.equal(summary.byPlot.reduce((sum: number, p: Json) => sum + Number(p.wages), 0).toFixed(2), summary.all.wages);
    assert.equal((await ok("GET", `/expenses/summary?plotId=${plotA}`)).totals.all, scoped.all.wages, "the expense totals hold each wage once");
    assert.equal(scoped.range.wages, scoped.all.wages);
    const present = await ok("GET", `/labour/summary?plotId=${plotA}&from=${daysAgo(4)}&to=${daysAgo(4)}`);
    assert.deepEqual([present.range.full, present.range.half, present.range.absent], [2, 0, 0]);

    const wages = await list(`/labour/wages?plotId=${plotA}&by=day`);
    assert.deepEqual(wages.items.map((row) => row.period), [daysAgo(2), daysAgo(3), daysAgo(4), daysAgo(5)]);
    assert.equal(wages.items[0].cumulative, scoped.all.wages, "the newest running total is everything");
    assert.equal(wages.items.at(-1)?.cumulative, wages.items.at(-1)?.wages);
    const months = await list(`/labour/wages?plotId=${plotA}&by=month`);
    assert.ok(months.items.length >= 1 && months.items.length <= 2);
    assert.equal(months.items.reduce((sum, row) => sum + Number(row.wages), 0).toFixed(2), scoped.all.wages);
    const mine = await ok("GET", `/labour/summary?workerId=${w1.id}`);
    assert.equal(mine.all.wages, (await workerNow(w1)).wages);
    const todays = await ok("GET", "/labour/summary");
    const marked = todays.today.full + todays.today.half + todays.today.absent;
    assert.equal(todays.today.notMarked, Math.max(todays.workers.active - marked, 0));
    assert.equal(todays.today.present, todays.today.full + todays.today.half);
    const first = await list(`/labour/wages?plotId=${plotA}&limit=2&page=2`);
    assert.equal(first.items.length, 2);
  });

  it("stops two requests marking one worker on one date, and two payments owing the same wages", async () => {
    const date = daysAgo(1);
    const results = await Promise.all([1, 2, 3].map(() => call("POST", "/labour/days", dayBody(date, [mark(w1, "full_day")]))));
    const statuses = results.map((r) => r.status).sort();
    assert.deepEqual(statuses, [201, 422, 422], JSON.stringify(results.map((r) => r.body)));
    assert.equal((await pool.query("select count(*)::int as n from labour_entry_workers w join labour_entries le on le.id = w.labour_entry_id join expenses e on e.id = le.expense_id where w.worker_id = $1 and le.entry_date = $2 and e.status <> 'reversed'", [w1.id, date])).rows[0].n, 1);

    // W3 is owed 700 (day 1); two payments of 500 together would pay 1000.
    const owedBefore = (await workerNow(w3)).unpaid;
    assert.equal(owedBefore, "700.00");
    const payments = await Promise.all([1, 2].map(() => call("POST", "/labour/payments", { workerId: w3.id, accountId: cash, amount: "500.00" })));
    assert.deepEqual(payments.map((r) => r.status).sort(), [201, 422], JSON.stringify(payments.map((r) => r.body)));
    assert.equal((await workerNow(w3)).unpaid, "200.00");
    assert.equal((await workerNow(w3)).unpaid, await unpaidInDb(w3.id));
  });

  it("keeps the books consistent", async () => {
    const wrong = [
      "select count(*)::int as n from financial_accounts where account_name like 'LB %' and public.account_balance(id) < 0",
      `select count(*)::int as n from payments p where p.status = 'posted' and p.payment_kind = 'wage'
         and p.amount <> (select coalesce(sum(a.allocated_amount), 0) from payment_allocations a where a.payment_id = p.id)`,
      `select count(*)::int as n from expenses e join labour_entries le on le.expense_id = e.id
         where e.status = 'posted' and e.total_amount <> (select coalesce(sum(w.wage_amount), 0) from labour_entry_workers w where w.labour_entry_id = le.id)`,
      `select count(*)::int as n from labour_entry_workers w join labour_entries le on le.id = w.labour_entry_id join expenses e on e.id = le.expense_id
         where e.status <> 'reversed' group by w.worker_id, le.entry_date having count(*) > 1`,
      `select count(*)::int as n from expenses e where e.status = 'posted' and e.payment_terms = 'paid_now' and e.id in (select expense_id from labour_entries)
         and e.total_amount <> (select coalesce(sum(a.allocated_amount), 0) from payment_allocations a join payments p on p.id = a.payment_id where a.expense_id = e.id and p.status = 'posted')`,
    ];
    for (const sql of wrong) assert.equal((await pool.query(sql)).rows[0]?.n ?? 0, 0, sql);
  });
});
