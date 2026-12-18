// Suppliers and payments against the throwaway local PostgreSQL from `npm run test:db`, with every database rule on.
// The database is shared with the other tests, so everything here is found by its "SP" names.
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

describe("suppliers and payments against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let plot: string;
  let cement: string;
  let cash: string;
  let bank: string;
  let off: string;
  let supplier: Json;
  let other: Json;
  let worker: string;
  let b1: Json;
  let b2: Json;
  let b3: Json;
  let bx: Json;
  let paidNowBill: Json;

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
  /** The definition in docs/financial_logic.md 4.2, straight from the tables. */
  const owed = async (supplierId: string) =>
    (
      await pool.query(
        `select (coalesce(sum(e.total_amount), 0) - coalesce(sum((select sum(a.allocated_amount) from payment_allocations a
                  join payments p on p.id = a.payment_id where a.expense_id = e.id and p.status = 'posted')), 0))::text as o
         from expenses e where e.party_id = $1 and e.status = 'posted'`,
        [supplierId],
      )
    ).rows[0].o as string;
  const supplierBill = (partyId: string, amount: string, date: string, extra: Json = {}) => ({
    plotId: plot,
    expenseDate: date,
    description: "SP bill",
    paymentTerms: "pay_later",
    partyId,
    items: [{ categoryId: cement, quantity: "1", rate: amount }],
    ...extra,
  });
  const pay = (extra: Json = {}) => ({ supplierId: supplier.id, accountId: cash, amount: "100.00", ...extra });

  it("sets up a plot, accounts, suppliers and bills", async () => {
    plot = (await ok("POST", "/plots", { name: "SP Plot", ownerName: "SP Owner", ownerPhone: "9840022222", status: "active" }, 201)).id;
    cement = (await pool.query("select id from expense_categories where name = 'Cement'")).rows[0].id;
    const opening = daysAgo(60);
    const account = async (name: string, type: string, amount: number, active = true) =>
      (await pool.query("insert into financial_accounts (account_name, account_type, opening_balance, opening_date, is_active) values ($1,$2,$3,$4,$5) returning id", [name, type, amount, opening, active])).rows[0].id as string;
    cash = await account("SP Cash", "cash", 10000);
    bank = await account("SP Bank", "bank", 500);
    off = await account("SP Closed", "cash", 5000, false);
    worker = (await pool.query("insert into parties (party_code, party_name) values ('SPW1', 'SP Worker') returning id")).rows[0].id;
    await pool.query("insert into party_role_assignments (party_id, role) values ($1, 'worker')", [worker]);
  });

  it("needs a sign-in, and a request key on every money write", async () => {
    for (const [method, path] of [
      ["GET", "/suppliers"],
      ["POST", "/suppliers"],
      ["GET", `/suppliers/${UNKNOWN}`],
      ["PATCH", `/suppliers/${UNKNOWN}`],
      ["GET", `/suppliers/${UNKNOWN}/bills`],
      ["GET", `/suppliers/${UNKNOWN}/payments`],
      ["GET", "/payments"],
      ["POST", "/payments"],
      ["GET", `/payments/${UNKNOWN}`],
      ["POST", `/payments/${UNKNOWN}/cancel`],
    ] as const) {
      assert.equal((await call(method, path, undefined, { bearer: null })).status, 401, `${method} ${path}`);
    }
    assert.equal((await call("POST", "/payments", { supplierId: UNKNOWN, accountId: UNKNOWN, amount: "1.00" }, { key: null })).status, 400);
    assert.equal((await call("POST", `/payments/${UNKNOWN}/cancel`, undefined, { key: "short" })).status, 400);
  });

  it("adds and edits suppliers, and refuses duplicates and bad input", async () => {
    supplier = await ok("POST", "/suppliers", { name: "SP Cauvery Traders", phone: "9840033331", address: "Salem" }, 201);
    assert.deepEqual([supplier.roles, supplier.isActive, supplier.billed, supplier.outstanding], [["supplier"], true, "0.00", "0.00"]);
    assert.match(supplier.code, /^SUP-/);
    other = await ok("POST", "/suppliers", { name: "SP Other Metals", phone: "9840033332", role: "contractor", email: "metals@example.com" }, 201);
    assert.deepEqual(other.roles, ["contractor"]);

    await refused(409, "POST", "/suppliers", { name: "sp cauvery traders" }, /DUPLICATE/);
    await refused(409, "POST", "/suppliers", { name: "SP Different", phone: "9840033331" }, /DUPLICATE/);
    await refused(400, "POST", "/suppliers", { name: "" });
    await refused(400, "POST", "/suppliers", { name: "SP Bad", phone: "12" });
    await refused(400, "POST", "/suppliers", { name: "SP Bad", email: "nope" });
    await refused(400, "POST", "/suppliers", { name: "SP Bad", extra: 1 });

    const edited = await ok("PATCH", `/suppliers/${supplier.id}`, { address: "Salem, Tamil Nadu", notes: "Pays in 30 days" });
    assert.deepEqual([edited.address, edited.notes, edited.name], ["Salem, Tamil Nadu", "Pays in 30 days", "SP Cauvery Traders"]);
    await refused(409, "PATCH", `/suppliers/${supplier.id}`, { name: "SP Other Metals" }, /DUPLICATE/);
    await refused(400, "PATCH", `/suppliers/${supplier.id}`, {});
    await refused(404, "PATCH", `/suppliers/${UNKNOWN}`, { name: "x" });
    await refused(404, "GET", `/suppliers/${worker}`, undefined, /NOT_FOUND/);
  });

  it("lists suppliers with search, status and paging, and leaves workers out", async () => {
    const found = await ok("GET", "/suppliers?search=SP%20Cauvery");
    assert.deepEqual(found.map((s: Json) => s.id), [supplier.id]);
    assert.equal((await ok("GET", "/suppliers?search=9840033332"))[0].id, other.id);
    assert.equal((await ok("GET", "/suppliers?search=metals@example"))[0].id, other.id);
    const all = await call("GET", "/suppliers?search=SP&limit=1&page=2");
    assert.equal(all.body.data.length, 1);
    assert.deepEqual([all.body.meta.page, all.body.meta.limit, all.body.meta.total], [2, 1, 2]);
    assert.equal((await ok("GET", "/suppliers?search=SP%20Worker")).length, 0, "a worker is not a supplier");

    await ok("PATCH", `/suppliers/${other.id}`, { isActive: false });
    assert.ok(!(await ok("GET", "/suppliers?search=SP")).some((s: Json) => s.id === other.id), "inactive are hidden by default");
    assert.deepEqual((await ok("GET", "/suppliers?search=SP&status=inactive")).map((s: Json) => s.id), [other.id]);
    assert.equal((await ok("GET", "/suppliers?search=SP&status=all")).length, 2);
    await ok("PATCH", `/suppliers/${other.id}`, { isActive: true });
    await refused(400, "GET", "/suppliers?limit=500");
  });

  it("calculates what is owed: posted bills minus valid allocated payments", async () => {
    b1 = await ok("POST", "/expenses", supplierBill(supplier.id, "4000.00", daysAgo(10)), 201);
    b2 = await ok("POST", "/expenses", supplierBill(supplier.id, "3000.00", daysAgo(5)), 201);
    b3 = await ok("POST", "/expenses", supplierBill(supplier.id, "2000.00", today), 201);
    bx = await ok("POST", "/expenses", supplierBill(other.id, "700.00", daysAgo(3)), 201);
    await ok("POST", "/expenses", supplierBill(supplier.id, "9999.00", today, { action: "draft" }), 201); // a draft is not owed
    // A bill paid when it was entered adds to billed and to paid, so it adds nothing to what is owed.
    paidNowBill = await ok("POST", "/expenses", supplierBill(supplier.id, "500.00", today, { paymentTerms: "paid_now", partyId: supplier.id, accountId: cash }), 201);

    const detail = await ok("GET", `/suppliers/${supplier.id}`);
    assert.deepEqual([detail.billed, detail.paid, detail.outstanding, detail.billCount], ["9500.00", "500.00", "9000.00", 4]);
    assert.equal(await owed(supplier.id), "9000.00", "the same as the definition in the rules");
    assert.equal(await balance(cash), "9500.00");

    const owing = await call("GET", "/suppliers?search=SP&owing=true&sort=outstanding");
    assert.deepEqual(owing.body.data.map((s: Json) => s.id), [supplier.id, other.id], "most owed first");
    assert.deepEqual([owing.body.meta.due, owing.body.meta.owing], ["9700.00", 2]);

    // A cancelled bill is not owed.
    const cancelled = await ok("POST", "/expenses", supplierBill(other.id, "123.00", today), 201);
    assert.equal((await ok("GET", `/suppliers/${other.id}`)).outstanding, "823.00");
    await ok("POST", `/expenses/${cancelled.id}/cancel`);
    assert.equal((await ok("GET", `/suppliers/${other.id}`)).outstanding, "700.00");
  });

  it("shows a supplier's bills with what is left on each", async () => {
    const open = await call("GET", `/suppliers/${supplier.id}/bills?state=open`);
    assert.deepEqual(open.body.data.map((b: Json) => [b.id, b.balance, b.paymentStatus]), [
      [b1.id, "4000.00", "unpaid"],
      [b2.id, "3000.00", "unpaid"],
      [b3.id, "2000.00", "unpaid"],
    ]);
    assert.deepEqual([open.body.meta.total, open.body.meta.outstanding], [3, "9000.00"]);
    const paid = await ok("GET", `/suppliers/${supplier.id}/bills?state=paid`);
    assert.deepEqual(paid.map((b: Json) => [b.id, b.paymentStatus]), [[paidNowBill.id, "paid"]]);
    const window = await ok("GET", `/suppliers/${supplier.id}/bills?from=${daysAgo(6)}&to=${daysAgo(4)}`);
    assert.deepEqual(window.map((b: Json) => b.id), [b2.id]);
    await refused(404, "GET", `/suppliers/${UNKNOWN}/bills`);
  });

  it("refuses a payment that breaks a rule, and saves nothing", async () => {
    const before = { cash: await balance(cash), bank: await balance(bank), owed: await owed(supplier.id) };
    const count = async () => (await pool.query("select count(*)::int as n from payments where payment_kind = 'supplier'")).rows[0].n as number;
    const payments = await count();

    await refused(422, "POST", "/payments", pay({ amount: "9000.01" }), /owed|more than/i); // more than owed: no advances
    await refused(422, "POST", "/payments", pay({ supplierId: other.id, amount: "700.01" }), /owed/);
    await refused(400, "POST", "/payments", pay({ supplierId: worker }), /not a supplier/);
    await refused(400, "POST", "/payments", pay({ supplierId: UNKNOWN }), /not a supplier/);
    await refused(400, "POST", "/payments", pay({ accountId: UNKNOWN }), /not an account/);
    await refused(422, "POST", "/payments", pay({ accountId: off }), /switched off/);
    await refused(422, "POST", "/payments", pay({ paymentMethod: "bank" }), /cannot pay by/);
    await refused(400, "POST", "/payments", pay({ amount: "0" }));
    await refused(400, "POST", "/payments", pay({ amount: "-5" }));
    await refused(400, "POST", "/payments", pay({ amount: "10.123" }));
    await refused(400, "POST", "/payments", pay({ paymentDate: daysAgo(-1) }), /future/);
    await refused(400, "POST", "/payments", pay({ surprise: true }));
    await refused(422, "POST", "/payments", pay({ paymentDate: daysAgo(20), amount: "100.00" }), /dated before/);

    // Allocations: another supplier's bill, a bill beyond its balance, a total that does not match, a repeated bill.
    await refused(400, "POST", "/payments", pay({ allocations: [{ expenseId: bx.id, amount: "100.00" }] }), /not an unpaid bill of this supplier/);
    await refused(400, "POST", "/payments", pay({ allocations: [{ expenseId: UNKNOWN, amount: "100.00" }] }), /not an unpaid bill/);
    await refused(400, "POST", "/payments", pay({ allocations: [{ expenseId: paidNowBill.id, amount: "100.00" }] }), /not an unpaid bill/);
    await refused(422, "POST", "/payments", pay({ amount: "5000.00", allocations: [{ expenseId: b3.id, amount: "5000.00" }] }), /left to pay/);
    await refused(422, "POST", "/payments", pay({ amount: "300.00", allocations: [{ expenseId: b1.id, amount: "100.00" }, { expenseId: b2.id, amount: "100.00" }] }), /Every rupee/);
    await refused(422, "POST", "/payments", pay({ amount: "100.00", allocations: [{ expenseId: b1.id, amount: "150.00" }] }), /Every rupee|left to pay/);
    await refused(400, "POST", "/payments", pay({ amount: "200.00", allocations: [{ expenseId: b1.id, amount: "100.00" }, { expenseId: b1.id, amount: "100.00" }] }), /twice/);
    await refused(400, "POST", "/payments", pay({ allocations: [] }));

    // The bank account holds 500: paying 1000 would take it below zero.
    await refused(422, "POST", "/payments", pay({ accountId: bank, amount: "1000.00", paymentMethod: "cheque" }), /Insufficient balance/);

    assert.deepEqual({ cash: await balance(cash), bank: await balance(bank), owed: await owed(supplier.id), count: await count() }, { ...before, count: payments });
  });

  let first: Json;
  let second: Json;
  it("pays part of the oldest bill by default, and moves the account and ledger", async () => {
    const key = randomUUID();
    const response = await call("POST", "/payments", pay({ amount: "2500.00", referenceNumber: "UTR1", notes: "Part payment" }), { key });
    assert.equal(response.status, 201, JSON.stringify(response.body));
    first = response.body.data;
    assert.deepEqual([first.status, first.amount, first.method, first.supplierName, first.accountName, first.referenceNumber], ["posted", "2500.00", "cash", "SP Cauvery Traders", "SP Cash", "UTR1"]);
    assert.deepEqual(first.allocations.map((a: Json) => [a.expenseId, a.allocated, a.total]), [[b1.id, "2500.00", "4000.00"]]);
    assert.match(first.number, /^PAY-/);
    assert.match(first.transactionNumber, /^TXN-/);

    assert.equal(await balance(cash), "7000.00");
    assert.equal(await owed(supplier.id), "6500.00");
    assert.equal((await ok("GET", `/suppliers/${supplier.id}`)).outstanding, "6500.00");
    const bills = await ok("GET", `/suppliers/${supplier.id}/bills?state=open`);
    assert.deepEqual([bills[0].id, bills[0].balance, bills[0].paymentStatus], [b1.id, "1500.00", "part_paid"]);

    const ledger = (await pool.query("select e.entry_type, e.amount::text as amount, e.entry_date::text as date, t.transaction_type, t.status from account_ledger_entries e join account_transactions t on t.id = e.transaction_id where t.payment_id = $1", [first.id])).rows;
    assert.deepEqual(ledger, [{ entry_type: "credit", amount: "2500.00", date: today, transaction_type: "supplier_payment", status: "posted" }]);

    // The same key and the same body is the same payment, once.
    const again = await call("POST", "/payments", pay({ amount: "2500.00", referenceNumber: "UTR1", notes: "Part payment" }), { key });
    assert.equal(again.status, 201);
    assert.equal(again.body.data.id, first.id);
    assert.equal(await balance(cash), "7000.00", "money moved once");
    const clash = await call("POST", "/payments", pay({ amount: "2501.00" }), { key });
    assert.equal(clash.status, 409);
    assert.match(JSON.stringify(clash.body), /IDEMPOTENCY_KEY_REUSED/);
  });

  it("spreads one payment across several bills, oldest first", async () => {
    second = await ok("POST", "/payments", pay({ amount: "5000.00" }), 201);
    assert.deepEqual(second.allocations.map((a: Json) => [a.expenseId, a.allocated]), [[b1.id, "1500.00"], [b2.id, "3000.00"], [b3.id, "500.00"]]);
    assert.equal(second.allocations.reduce((sum: number, a: Json) => sum + Number(a.allocated), 0), 5000, "every rupee is allocated");
    assert.equal(await balance(cash), "2000.00");
    assert.equal(await owed(supplier.id), "1500.00");
  });

  it("pays the bills the user picks, in the amounts the user picks", async () => {
    const third = await ok("POST", "/payments", pay({ amount: "1000.00", allocations: [{ expenseId: b3.id, amount: "1000.00" }], paymentMethod: "cash" }), 201);
    assert.deepEqual(third.allocations.map((a: Json) => [a.expenseId, a.allocated]), [[b3.id, "1000.00"]]);
    assert.equal(third.date, today);
    assert.equal(await balance(cash), "1000.00");
    assert.equal(await owed(supplier.id), "500.00");
    const detail = await ok("GET", `/suppliers/${supplier.id}`);
    assert.deepEqual([detail.billed, detail.paid, detail.outstanding], ["9500.00", "9000.00", "500.00"]);
  });

  it("pays a contractor through a bank account by cheque", async () => {
    await pool.query("update financial_accounts set opening_balance = 2000 where id = $1", [bank]);
    const paid = await ok("POST", "/payments", { supplierId: other.id, accountId: bank, amount: "200.00", paymentMethod: "cheque" }, 201);
    assert.deepEqual([paid.method, paid.accountType], ["cheque", "bank"]);
    assert.equal(await owed(other.id), "500.00");
    assert.equal(await balance(bank), "1800.00");
  });

  it("cancels a payment completely, and only once", async () => {
    const cancelled = await ok("POST", `/payments/${second.id}/cancel`);
    assert.equal(cancelled.status, "reversed");
    assert.equal(await balance(cash), "6000.00", "the money goes back");
    assert.equal(await owed(supplier.id), "5500.00", "its bills are unpaid again");
    const bills = await ok("GET", `/suppliers/${supplier.id}/bills?state=open`);
    assert.deepEqual(bills.map((b: Json) => [b.id, b.balance]), [[b1.id, "1500.00"], [b2.id, "3000.00"], [b3.id, "1000.00"]]);
    const ledger = (await pool.query("select e.entry_type, e.amount::text as amount from account_ledger_entries e join account_transactions t on t.id = e.transaction_id where t.payment_id = $1 order by e.created_at", [second.id])).rows;
    assert.deepEqual(ledger, [{ entry_type: "credit", amount: "5000.00" }, { entry_type: "debit", amount: "5000.00" }]);

    await refused(422, "POST", `/payments/${second.id}/cancel`, undefined, /already cancelled/);
    await refused(404, "POST", `/payments/${UNKNOWN}/cancel`);
    assert.equal(await balance(cash), "6000.00", "a second cancel changes nothing");

    // A payment that settles a bill paid when it was entered goes with its bill.
    const settling = (await ok("GET", `/payments?supplierId=${supplier.id}&search=${paidNowBill.number}`)) as Json[];
    assert.equal(settling.length, 0);
    const paidNowPayment = (await pool.query("select p.id from payments p join payment_allocations a on a.payment_id = p.id where a.expense_id = $1", [paidNowBill.id])).rows[0].id;
    await refused(422, "POST", `/payments/${paidNowPayment}/cancel`, undefined, /Cancel that bill instead/);
  });

  it("lists and opens payments, filtered by supplier, account, dates and status", async () => {
    const mine = await call("GET", `/payments?supplierId=${supplier.id}`);
    assert.equal(mine.body.meta.total, 3, "the cancelled one is left out by default, the paid-when-entered one is a supplier payment");
    assert.ok(mine.body.data.every((p: Json) => p.supplierId === supplier.id && p.status === "posted"));
    assert.equal(mine.body.meta.amount, "4000.00", "2500 + 1000 + 500 from the bill paid when entered");
    const everything = await ok("GET", `/payments?supplierId=${supplier.id}&status=all`);
    assert.ok(everything.some((p: Json) => p.id === second.id && p.status === "reversed"));
    assert.deepEqual((await ok("GET", `/payments?supplierId=${supplier.id}&status=reversed`)).map((p: Json) => p.id), [second.id]);
    assert.deepEqual((await ok("GET", `/payments?accountId=${bank}`)).map((p: Json) => p.supplierId), [other.id]);
    assert.equal((await ok("GET", `/payments?supplierId=${supplier.id}&from=${daysAgo(3)}&to=${daysAgo(1)}`)).length, 0);
    assert.equal((await ok("GET", `/payments?supplierId=${supplier.id}&from=${today}&to=${today}`)).length, 3);
    assert.equal((await ok("GET", `/payments?search=UTR1`))[0].id, first.id);
    assert.equal((await ok("GET", `/payments?search=${first.number}`))[0].id, first.id);
    assert.equal((await ok("GET", `/payments?limit=1&page=2&supplierId=${supplier.id}`)).length, 1);

    const opened = await ok("GET", `/payments/${first.id}`);
    assert.deepEqual([opened.number, opened.allocations[0].number, opened.notes], [first.number, b1.number, "Part payment"]);
    await refused(404, "GET", `/payments/${UNKNOWN}`);
    await refused(400, "GET", "/payments/not-an-id");

    const history = await call("GET", `/suppliers/${supplier.id}/payments`);
    assert.equal(history.body.meta.total, 4, "all of them, cancelled too");
    assert.equal(history.body.meta.amount, "4000.00");
    assert.ok(history.body.data.some((p: Json) => p.status === "reversed"));
  });

  it("lets only one of two simultaneous payments through when they would owe too much", async () => {
    assert.equal(await owed(supplier.id), "5500.00");
    const results = await Promise.all([
      call("POST", "/payments", pay({ amount: "5500.00" })),
      call("POST", "/payments", pay({ amount: "5500.00" })),
    ]);
    const statuses = results.map((r) => r.status).sort();
    assert.deepEqual(statuses, [201, 422], JSON.stringify(results.map((r) => r.body)));
    assert.equal(await owed(supplier.id), "0.00");
    assert.equal(await balance(cash), "500.00");
    const overpaid = (await pool.query("select count(*)::int as n from expenses e where e.party_id = $1 and (select coalesce(sum(a.allocated_amount), 0) from payment_allocations a join payments p on p.id = a.payment_id where a.expense_id = e.id and p.status = 'posted') > e.total_amount", [supplier.id])).rows[0].n;
    assert.equal(overpaid, 0, "no bill is paid beyond its total");

    await refused(422, "POST", "/payments", pay({ amount: "1.00" }), /no unpaid bills|advances/i);
    assert.equal((await ok("GET", `/suppliers?search=SP%20Cauvery&owing=true`)).length, 0);
  });

  it("keeps every account and ledger consistent", async () => {
    // Each posted payment has one posted transaction and one credit; each cancelled one is netted to zero.
    const rows = (await pool.query(`select p.status, p.amount::text as amount,
        (select count(*)::int from account_ledger_entries e join account_transactions t on t.id = e.transaction_id where t.payment_id = p.id and e.entry_type = 'credit') as credits,
        (select count(*)::int from account_ledger_entries e join account_transactions t on t.id = e.transaction_id where t.payment_id = p.id and e.entry_type = 'debit') as debits,
        (select coalesce(sum(a.allocated_amount), 0)::text from payment_allocations a where a.payment_id = p.id) as allocated
       from payments p where p.payment_kind = 'supplier' and p.party_id in ($1, $2)`, [supplier.id, other.id])).rows;
    assert.ok(rows.length >= 5);
    for (const row of rows) {
      assert.equal(row.allocated, row.amount, "amount = sum(allocations)");
      assert.deepEqual([row.credits, row.debits], row.status === "posted" ? [1, 0] : [1, 1]);
    }
  });
});
