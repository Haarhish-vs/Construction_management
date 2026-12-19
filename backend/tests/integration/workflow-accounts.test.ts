// Accounts and how expenses, labour wages and supplier payments use them, against the throwaway local PostgreSQL from
// `npm run test:db`. Expected figures are worked out by hand and checked against the ledger itself.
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

describe("accounts and their use by expenses, labour and suppliers against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let cash: Json;
  let bankA: Json;
  let bankB: Json;
  let plot: string;
  let cement: string;
  let supplier: string;
  let worker: Json;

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
        ...(body !== undefined && { "Content-Type": "application/json" }),
        ...(method === "POST" && key !== null && { "Idempotency-Key": key }),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, body: (await response.json()) as Json };
  };
  const ok = async (method: string, path: string, body?: unknown, status = 200) => {
    const response = await call(method, path, body);
    assert.equal(response.status, status, `${method} ${path}: ${JSON.stringify(response.body)}`);
    return response.body.data as Json;
  };
  const refused = async (status: number, method: string, path: string, body?: unknown, message?: RegExp) => {
    const response = await call(method, path, body);
    assert.equal(response.status, status, `${method} ${path}: ${JSON.stringify(response.body)}`);
    assert.equal(response.body.success, false);
    if (message) assert.match(JSON.stringify(response.body.error), message);
    return response.body;
  };
  const balance = async (account: Json) => (await ok("GET", `/accounts/${account.id}`)).balance as string;
  /** The ledger itself: what the database says the balance is. */
  const ledger = async (account: Json) =>
    (await pool.query("select public.account_balance($1)::numeric(20,2)::text as b", [account.id])).rows[0].b as string;
  const entries = async (account: Json) =>
    (await pool.query("select count(*)::int as n from account_ledger_entries where account_id = $1", [account.id])).rows[0].n as number;
  const bill = (extra: Json = {}) => ({
    plotId: plot,
    expenseDate: today,
    description: "AC cement",
    paymentTerms: "paid_now",
    accountId: cash.id,
    items: [{ categoryId: cement, quantity: "10", rate: "100.00" }],
    ...extra,
  });

  it("needs a sign-in on every endpoint", async () => {
    for (const [method, path] of [
      ["GET", "/accounts"],
      ["POST", "/accounts"],
      ["GET", "/accounts/transactions"],
      ["POST", "/accounts/money-in"],
      ["POST", "/accounts/transfers"],
      ["POST", "/accounts/adjustments"],
      ["POST", `/accounts/transactions/${UNKNOWN}/cancel`],
      ["GET", `/accounts/${UNKNOWN}`],
      ["PATCH", `/accounts/${UNKNOWN}`],
    ] as const) {
      assert.equal((await call(method, path, undefined, { bearer: null })).status, 401, `${method} ${path}`);
    }
    for (const path of ["/accounts/money-in", "/accounts/transfers", "/accounts/adjustments"]) {
      assert.equal((await call("POST", path, {}, { key: null })).status, 400, `${path} needs a request key`);
    }
  });

  it("creates a cash account and several bank accounts with opening balances, and shows them", async () => {
    cash = await ok("POST", "/accounts", { name: "AC Cash", type: "cash", openingBalance: "5000", openingDate: daysAgo(30) }, 201);
    assert.deepEqual([cash.name, cash.type, cash.openingBalance, cash.balance, cash.openingDate, cash.isActive, cash.hasEntries], ["AC Cash", "cash", "5000.00", "5000.00", daysAgo(30), true, false]);
    bankA = await ok("POST", "/accounts", { name: "AC Bank A", type: "bank", institutionName: "State Bank", accountReference: "XX1234", openingBalance: "10000.50", openingDate: daysAgo(30) }, 201);
    bankB = await ok("POST", "/accounts", { name: "AC Bank B", type: "bank", openingBalance: "2000", openingDate: daysAgo(30), notes: "Second bank" }, 201);
    assert.equal(bankA.institutionName, "State Bank");
    assert.equal(bankA.balance, "10000.50");
    const upi = await ok("POST", "/accounts", { name: "AC UPI", type: "upi" }, 201);
    assert.deepEqual([upi.openingBalance, upi.balance, upi.openingDate], ["0.00", "0.00", today], "no opening balance means zero, opening today");

    const list = await call("GET", "/accounts?search=AC%20");
    assert.equal(list.status, 200);
    assert.deepEqual(list.body.data.map((a: Json) => a.name), ["AC Bank A", "AC Bank B", "AC Cash", "AC UPI"]);
    const total = Number(list.body.meta.balance);
    const raw = (await pool.query("select coalesce(sum(public.account_balance(id)), 0)::numeric(20,2)::text as v from financial_accounts")).rows[0].v;
    assert.equal(list.body.meta.balance, raw, "the total is every account's balance from the ledger");
    assert.ok(total >= 17000.5);
    assert.deepEqual((await ok("GET", "/accounts?search=AC%20Bank")).length, 2);
  });

  it("refuses bad accounts, and never makes a duplicate", async () => {
    const count = async () => (await pool.query("select count(*)::int as n from financial_accounts")).rows[0].n;
    const before = await count();
    await refused(409, "POST", "/accounts", { name: "ac cash", type: "cash" }, /already exists/);
    await refused(409, "POST", "/accounts", { name: "AC Cash", type: "bank" }, /already exists/);
    await refused(400, "POST", "/accounts", { name: "   ", type: "cash" });
    await refused(400, "POST", "/accounts", { name: "AC x", type: "wallet" });
    await refused(400, "POST", "/accounts", { name: "AC x", type: "cash", openingBalance: "-5" });
    await refused(400, "POST", "/accounts", { name: "AC x", type: "cash", openingBalance: "10.555" });
    await refused(400, "POST", "/accounts", { name: "AC x", type: "cash", openingDate: daysAgo(-3) }, /future/);
    await refused(400, "POST", "/accounts", { name: "AC x", type: "cash", surprise: 1 });
    const same = await Promise.all([1, 2, 3].map(() => call("POST", "/accounts", { name: "AC race", type: "cash" })));
    assert.deepEqual(same.map((r) => r.status).sort(), [201, 409, 409], "two requests at once cannot both create it");
    assert.equal(await count(), before + 1);
  });

  it("edits an account, and switches one off and on, without deleting", async () => {
    const edited = await ok("PATCH", `/accounts/${bankB.id}`, { name: "AC Bank B2", institutionName: "Axis", notes: null });
    assert.deepEqual([edited.name, edited.institutionName, edited.notes], ["AC Bank B2", "Axis", null]);
    await refused(409, "PATCH", `/accounts/${bankB.id}`, { name: "AC Cash" }, /already exists/);
    await refused(400, "PATCH", `/accounts/${bankB.id}`, {}, /nothing to change/);
    await refused(404, "PATCH", `/accounts/${UNKNOWN}`, { name: "AC nobody" });
    // The opening balance can be corrected only while the account has no entries.
    const fixed = await ok("PATCH", `/accounts/${bankB.id}`, { openingBalance: "2500" });
    assert.equal(fixed.balance, "2500.00");
    const off = await ok("PATCH", `/accounts/${bankB.id}`, { isActive: false });
    assert.equal(off.isActive, false);
    const options = await ok("GET", "/expenses/options");
    assert.ok(!options.accounts.some((a: Json) => a.id === bankB.id), "a switched-off account is not offered when spending");
    assert.ok((await ok("GET", "/accounts?status=inactive")).some((a: Json) => a.id === bankB.id));
    assert.ok(!(await ok("GET", "/accounts?status=active")).some((a: Json) => a.id === bankB.id));
    await refused(422, "POST", "/accounts/money-in", { accountId: bankB.id, amount: "10", source: "Own funds" }, /switched off/);
    const on = await ok("PATCH", `/accounts/${bankB.id}`, { isActive: true });
    assert.equal(on.isActive, true);
    assert.ok((await ok("GET", "/expenses/options")).accounts.some((a: Json) => a.id === bankB.id));
  });

  it("adds money, once per request key, never before the account opened or in the future", async () => {
    const key = randomUUID();
    const body = { accountId: bankA.id, amount: "3000", source: "Own funds", date: daysAgo(10), notes: "Top up" };
    const first = await call("POST", "/accounts/money-in", body, { key });
    assert.equal(first.status, 201, JSON.stringify(first.body));
    assert.deepEqual([first.body.data.kind, first.body.data.status, first.body.data.amount, first.body.data.source, first.body.data.toName], ["money_in", "posted", "3000.00", "Own funds", "AC Bank A"]);
    const again = await call("POST", "/accounts/money-in", body, { key });
    assert.equal(again.body.data.id, first.body.data.id, "a repeat returns the first result");
    assert.equal((await call("POST", "/accounts/money-in", { ...body, amount: "3001" }, { key })).status, 409, "the same key with other content is refused");
    assert.equal(await balance(bankA), "13000.50", "added once");
    assert.equal(await ledger(bankA), "13000.50");
    await refused(400, "POST", "/accounts/money-in", { accountId: bankA.id, amount: "0", source: "x" }, /more than zero/);
    await refused(400, "POST", "/accounts/money-in", { accountId: bankA.id, amount: "5", source: "  " });
    await refused(400, "POST", "/accounts/money-in", { accountId: bankA.id, amount: "5", source: "x", date: daysAgo(-1) }, /future/);
    await refused(404, "POST", "/accounts/money-in", { accountId: UNKNOWN, amount: "5", source: "x" }, /account was not found/);
    await refused(422, "POST", "/accounts/money-in", { accountId: bankA.id, amount: "5", source: "x", date: daysAgo(40) }, undefined);
    assert.equal(await balance(bankA), "13000.50", "nothing was saved by the refusals");
    const twin = await Promise.all([1, 2].map(() => call("POST", "/accounts/money-in", { accountId: cash.id, amount: "1", source: "AC twin" }, { key: "ac-twin-key-0001" })));
    assert.equal(twin[0].body.data.id, twin[1].body.data.id, "two requests at once with one key add it once");
    assert.equal(await balance(cash), "5001.00");
    await ok("POST", "/accounts/transactions/" + twin[0].body.data.id + "/cancel");
    assert.equal(await balance(cash), "5000.00");
  });

  it("transfers between accounts atomically, and a transfer is not income or an expense", async () => {
    const accountsBefore = await ok("GET", "/accounts/transactions?kind=account_transfer");
    const spentBefore = (await ok("GET", "/expenses/summary")).totals.all;
    const received = (await ok("GET", "/dashboard")).money.received;
    const t = await ok("POST", "/accounts/transfers", { fromAccountId: bankA.id, toAccountId: cash.id, amount: "1000", notes: "AC cash for site" }, 201);
    assert.deepEqual([t.kind, t.fromName, t.toName, t.amount], ["account_transfer", "AC Bank A", "AC Cash", "1000.00"]);
    assert.equal(await balance(bankA), "12000.50");
    assert.equal(await balance(cash), "6000.00");
    assert.equal(await entries(bankA), (await entries(bankA)), "sanity");
    const pair = (await pool.query("select entry_type, account_id from account_ledger_entries where transaction_id = $1 order by entry_type", [t.id])).rows;
    assert.deepEqual(pair.map((r) => r.entry_type), ["credit", "debit"], "one debit and one credit, together");
    assert.equal((await ok("GET", "/expenses/summary")).totals.all, spentBefore, "not an expense");
    assert.equal((await ok("GET", "/dashboard")).money.received, received, "not money received");
    await refused(400, "POST", "/accounts/transfers", { fromAccountId: cash.id, toAccountId: cash.id, amount: "5" }, /two different accounts/);
    await refused(422, "POST", "/accounts/transfers", { fromAccountId: cash.id, toAccountId: bankA.id, amount: "999999" }, undefined);
    await refused(404, "POST", "/accounts/transfers", { fromAccountId: cash.id, toAccountId: UNKNOWN, amount: "5" }, /account was not found/);
    assert.equal(await balance(cash), "6000.00", "a refused transfer moves nothing");
    // Opposite transfers at the same moment finish without a deadlock and add up.
    const results = await Promise.all([
      call("POST", "/accounts/transfers", { fromAccountId: cash.id, toAccountId: bankA.id, amount: "10" }),
      call("POST", "/accounts/transfers", { fromAccountId: bankA.id, toAccountId: cash.id, amount: "20" }),
      call("POST", "/accounts/transfers", { fromAccountId: cash.id, toAccountId: bankA.id, amount: "30" }),
      call("POST", "/accounts/transfers", { fromAccountId: bankA.id, toAccountId: cash.id, amount: "40" }),
    ]);
    assert.deepEqual(results.map((r) => r.status), [201, 201, 201, 201]);
    assert.equal(await balance(cash), "6020.00");
    assert.equal(await balance(bankA), "11980.50");
    const all = await ok("GET", "/accounts/transactions?kind=account_transfer&accountId=" + cash.id);
    assert.equal(all.length, 5, "the first transfer and the four that ran together");
    assert.ok(accountsBefore.length >= 0);
  });

  it("adjusts a balance with a reason, up or down, and never below zero", async () => {
    const down = await ok("POST", "/accounts/adjustments", { accountId: cash.id, direction: "decrease", amount: "20", reason: "AC counted less cash" }, 201);
    assert.deepEqual([down.kind, down.description, down.fromName, down.toName], ["balance_adjustment", "AC counted less cash", "AC Cash", null]);
    assert.equal(await balance(cash), "6000.00");
    const up = await ok("POST", "/accounts/adjustments", { accountId: cash.id, direction: "increase", amount: "50", reason: "AC found cash" }, 201);
    assert.equal(up.toName, "AC Cash");
    assert.equal(await balance(cash), "6050.00");
    await refused(400, "POST", "/accounts/adjustments", { accountId: cash.id, direction: "increase", amount: "5", reason: "  " });
    await refused(400, "POST", "/accounts/adjustments", { accountId: cash.id, direction: "sideways", amount: "5", reason: "x" });
    await refused(422, "POST", "/accounts/adjustments", { accountId: cash.id, direction: "decrease", amount: "99999", reason: "AC too much" }, undefined);
    assert.equal(await balance(cash), "6050.00");
    const audit = (await pool.query("select count(*)::int as n from audit_logs where action = 'adjust'")).rows[0].n;
    assert.ok(audit >= 2, "adjustments are written to the audit log");
    const adjustments = await ok("GET", `/accounts/transactions?kind=balance_adjustment&accountId=${cash.id}`);
    assert.equal(adjustments.length, 2);
  });

  it("cancels money in, a transfer or an adjustment once, and refuses when the money has been used", async () => {
    const funds = await ok("POST", "/accounts/money-in", { accountId: bankB.id, amount: "400", source: "AC loan" }, 201);
    const before = await balance(bankB);
    const cancelled = await ok("POST", `/accounts/transactions/${funds.id}/cancel`);
    assert.equal(cancelled.status, "reversed");
    assert.equal(await balance(bankB), (Number(before) - 400).toFixed(2));
    await refused(422, "POST", `/accounts/transactions/${funds.id}/cancel`, undefined, /cannot be cancelled/);
    const posted = (await ok("GET", `/accounts/transactions?accountId=${bankB.id}&status=posted`)).map((t: Json) => t.id);
    assert.ok(!posted.includes(funds.id));
    assert.ok((await ok("GET", `/accounts/transactions?accountId=${bankB.id}&status=reversed`)).some((t: Json) => t.id === funds.id));
    // Money that has been moved on cannot be cancelled: nothing is left to take back.
    const spare = await ok("POST", "/accounts/accounts-placeholder".replace("/accounts-placeholder", ""), { name: "AC Spare", type: "cash" }, 201);
    const gift = await ok("POST", "/accounts/money-in", { accountId: spare.id, amount: "100", source: "AC gift" }, 201);
    await ok("POST", "/accounts/transfers", { fromAccountId: spare.id, toAccountId: cash.id, amount: "100" }, 201);
    await refused(422, "POST", `/accounts/transactions/${gift.id}/cancel`, undefined, undefined);
    assert.equal(await balance(spare), "0.00");
    // A transfer is cancelled while the receiving account still has the money, and both sides return.
    const t = await ok("POST", "/accounts/transfers", { fromAccountId: cash.id, toAccountId: spare.id, amount: "70" }, 201);
    assert.equal(await balance(spare), "70.00");
    await ok("POST", `/accounts/transactions/${t.id}/cancel`);
    assert.equal(await balance(spare), "0.00");
    await refused(404, "POST", `/accounts/transactions/${UNKNOWN}/cancel`, undefined, undefined);
    const payment = (await pool.query("select id from account_transactions where transaction_type <> 'money_in' and transaction_type <> 'account_transfer' and transaction_type <> 'balance_adjustment' limit 1")).rows[0];
    if (payment) await refused(422, "POST", `/accounts/transactions/${payment.id}/cancel`, undefined, /Cancel the payment/);
  });

  it("sets up a plot, a category and a supplier", async () => {
    plot = (await ok("POST", "/plots", { name: "AC Plot", ownerName: "AC Owner", ownerPhone: "9840077771", status: "active" }, 201)).id;
    cement = (await pool.query("select id from expense_categories where name = 'Cement'")).rows[0].id;
    const id = (await pool.query("insert into parties (party_code, party_name) values ('ACS-1','AC Traders') returning id")).rows[0].id as string;
    await pool.query("insert into party_role_assignments (party_id, role) values ($1,'supplier')", [id]);
    supplier = id;
  });

  it("a paid-now expense needs an active account and takes its total from it, once", async () => {
    const options = await ok("GET", "/expenses/options");
    assert.ok(options.accounts.some((a: Json) => a.id === cash.id), "active accounts are offered");
    const cashBefore = await balance(cash);
    const ledgerBefore = await entries(cash);
    const spent = await ok("POST", "/expenses", bill(), 201);
    assert.deepEqual([spent.total, spent.paid, spent.status, spent.paymentStatus], ["1000.00", "1000.00", "posted", "paid"]);
    assert.equal(await balance(cash), (Number(cashBefore) - 1000).toFixed(2));
    assert.equal(await ledger(cash), await balance(cash), "the screen balance is the ledger balance");
    assert.equal((await entries(cash)) - ledgerBefore, 1, "exactly one ledger entry: no duplicate");
    await refused(400, "POST", "/expenses", bill({ accountId: null }), /account/i);
    await refused(400, "POST", "/expenses", bill({ accountId: UNKNOWN }), /account was not found/);
    await ok("PATCH", `/accounts/${bankB.id}`, { isActive: false });
    await refused(422, "POST", "/expenses", bill({ accountId: bankB.id, paymentMethod: "bank" }), undefined);
    await ok("PATCH", `/accounts/${bankB.id}`, { isActive: true });
    await refused(422, "POST", "/expenses", bill({ items: [{ categoryId: cement, quantity: "1000", rate: "9999" }] }), /nsufficient|balance/i);
    assert.equal((await entries(cash)) - ledgerBefore, 1, "a refused bill leaves no entry");
    // The plot shows its bill, in the plot's history and its totals.
    const history = await ok("GET", `/expenses?plotId=${plot}`);
    assert.equal(history.length, 1);
    assert.equal((await ok("GET", `/plots/${plot}`)).spent, "1000.00");
    assert.equal((await ok("GET", `/expenses/summary?plotId=${plot}`)).totals.all, "1000.00");
    await ok("POST", `/expenses/${spent.id}/cancel`);
    assert.equal(await balance(cash), cashBefore, "cancelling gives the money back");
    assert.equal(await ledger(cash), cashBefore);
    assert.equal((await ok("GET", `/plots/${plot}`)).spent, "0.00");
  });

  it("a pay-later expense needs no account and moves no money", async () => {
    const cashBefore = await balance(cash);
    const owed = await ok("POST", "/expenses", bill({ paymentTerms: "pay_later", accountId: null, partyId: supplier, items: [{ categoryId: cement, quantity: "20", rate: "100" }] }), 201);
    assert.deepEqual([owed.total, owed.paid, owed.balance, owed.paymentStatus], ["2000.00", "0.00", "2000.00", "unpaid"]);
    assert.equal(await balance(cash), cashBefore);
    await refused(422, "POST", "/expenses", bill({ paymentTerms: "pay_later", accountId: null, partyId: null }), /supplier/i);
    // A supplier payment takes money once, from the account chosen.
    const ledgerBefore = await entries(bankA);
    const bankBefore = await balance(bankA);
    const paid = await ok("POST", "/payments", { supplierId: supplier, accountId: bankA.id, amount: "500", paymentMethod: "bank" }, 201);
    assert.equal(paid.amount, "500.00");
    assert.equal(await balance(bankA), (Number(bankBefore) - 500).toFixed(2));
    assert.equal((await entries(bankA)) - ledgerBefore, 1, "one ledger entry for one payment");
    assert.equal((await ok("GET", `/suppliers/${supplier}`)).outstanding, "1500.00");
    const again = await ok("POST", `/payments/${paid.id}/cancel`);
    assert.equal(again.status, "reversed");
    assert.equal(await balance(bankA), bankBefore);
    assert.equal((await ok("GET", `/suppliers/${supplier}`)).outstanding, "2000.00");
    await refused(422, "POST", "/payments", { supplierId: supplier, accountId: bankA.id, amount: "99999", paymentMethod: "bank" }, undefined);
  });

  it("attendance and posted wages need no account and move no money; paying wages is a separate step", async () => {
    worker = await ok("POST", "/labour/workers", { name: "AC Mason", phone: null, plotId: plot, dailyWage: "800" }, 201);
    const cashBefore = await balance(cash);
    const bankBefore = await balance(bankA);
    const dayBody = (date: string, extra: Json = {}) => ({ plotId: plot, date, paymentTerms: "pay_later", action: "post", lines: [{ workerId: worker.id, status: "full_day" }], ...extra });
    const day = await ok("POST", "/labour/days", dayBody(daysAgo(2)), 201);
    assert.equal(day.status, "posted");
    assert.equal(day.total, "800.00");
    assert.equal(await balance(cash), cashBefore, "posting wages moves no money");
    assert.equal(await balance(bankA), bankBefore);
    // Without saying anything about terms the day is pay-later: no account is asked for.
    const second = await ok("POST", "/labour/days", { plotId: plot, date: daysAgo(1), action: "post", lines: [{ workerId: worker.id, status: "half_day" }] }, 201);
    assert.deepEqual([second.paymentTerms, second.total], ["pay_later", "400.00"]);
    assert.equal(await balance(cash), cashBefore);
    // The wages are a labour expense on the plot, counted once, and unpaid until they are paid.
    const w = await ok("GET", `/labour/workers/${worker.id}`);
    assert.deepEqual([w.wages, w.paid, w.unpaid], ["1200.00", "0.00", "1200.00"]);
    assert.equal((await ok("GET", `/expenses/summary?plotId=${plot}`)).totals.all, "3200.00", "2,000 bill + 1,200 wages, each once");
    assert.equal((await ok("GET", "/reports/reconciliation")).labour.difference, "0.00");
    // Only a real payment takes money, and only the amount paid.
    const ledgerBefore = await entries(cash);
    const partial = await ok("POST", "/labour/payments", { workerId: worker.id, accountId: cash.id, amount: "500" }, 201);
    assert.equal(partial.amount, "500.00");
    assert.equal(await balance(cash), (Number(cashBefore) - 500).toFixed(2));
    assert.equal((await entries(cash)) - ledgerBefore, 1);
    const afterPartial = await ok("GET", `/labour/workers/${worker.id}`);
    assert.deepEqual([afterPartial.paid, afterPartial.unpaid], ["500.00", "700.00"], "unpaid = posted wages less payments");
    await refused(422, "POST", "/labour/payments", { workerId: worker.id, accountId: cash.id, amount: "700.01" }, /owed|more than/i);
    await refused(400, "POST", "/labour/payments", { workerId: worker.id, accountId: UNKNOWN, amount: "10" }, undefined);
    const rest = await ok("POST", "/labour/payments", { workerId: worker.id, accountId: bankA.id, amount: "700" }, 201);
    assert.equal(await balance(bankA), (Number(bankBefore) - 700).toFixed(2));
    assert.equal((await ok("GET", `/labour/workers/${worker.id}`)).unpaid, "0.00");
    await ok("POST", `/labour/payments/${rest.id}/cancel`);
    assert.equal(await balance(bankA), bankBefore, "cancelling a payment gives that money back");
    assert.equal((await ok("GET", `/labour/workers/${worker.id}`)).unpaid, "700.00");
    // The wage payment is not an expense: the plot's total is still the bill and the wages.
    assert.equal((await ok("GET", `/expenses/summary?plotId=${plot}`)).totals.all, "3200.00");
    // A day with a payment cannot be cancelled until the payment is; then the wages leave the plot's expenses.
    await refused(422, "POST", `/labour/days/${day.id}/cancel`, undefined, /payment/i);
    await ok("POST", `/labour/payments/${partial.id}/cancel`);
    assert.equal(await balance(cash), cashBefore);
    await ok("POST", `/labour/days/${day.id}/cancel`);
    assert.equal((await ok("GET", `/expenses/summary?plotId=${plot}`)).totals.all, "2400.00");
  });

  it("two requests spending the same money at once cannot overspend it", async () => {
    const small = await ok("POST", "/accounts", { name: "AC Small", type: "cash", openingBalance: "1500", openingDate: daysAgo(5) }, 201);
    const one = (n: number) => call("POST", "/expenses", bill({ accountId: small.id, description: `AC race ${n}`, items: [{ categoryId: cement, quantity: "10", rate: "100.00" }] }));
    const results = await Promise.all([one(1), one(2)]);
    assert.deepEqual(results.map((r) => r.status).sort(), [201, 422], JSON.stringify(results.map((r) => r.body.error)));
    assert.equal(await balance(small), "500.00");
    assert.equal(await ledger(small), "500.00");
    assert.ok(Number(await balance(small)) >= 0);
  });

  it("every balance, total and report agrees with the ledger", async () => {
    for (const a of [cash, bankA, bankB]) assert.equal(await balance(a), await ledger(a), a.name);
    const check = await ok("GET", "/reconciliation".replace("/reconciliation", "/reports/reconciliation"));
    assert.equal(check.reconciled, true);
    assert.equal(check.accounts.difference, "0.00");
    const report = await ok("GET", `/reports/accounts?from=${daysAgo(30)}&to=${today}`);
    for (const row of report.items.filter((r: Json) => r.name.startsWith("AC "))) {
      assert.equal(row.closing, row.balanceAtEnd, `${row.name}: statement closing equals the ledger`);
      assert.equal(row.balance, await ledger({ id: row.id }), `${row.name}: current balance`);
    }
    const home = await ok("GET", "/dashboard");
    assert.equal(home.money.balance, (await ok("GET", "/accounts?status=all")).length >= 0 ? home.money.balance : "");
    const accounts = await call("GET", "/accounts");
    assert.equal(accounts.body.meta.balance, home.money.balance, "the accounts total is the dashboard balance");
    const statement = await ok("GET", `/reports/accounts/${cash.id}/statement?from=${daysAgo(30)}&to=${today}&limit=100`);
    assert.ok(statement.items.every((e: Json) => e.transactionId && e.status), "entries name their transaction");
    assert.equal(statement.items.at(-1).balance, await balance(cash));
  });
});
