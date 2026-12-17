// Database integrity tests for migrations 002-009. Start them with run.mjs (npm run db:test), which builds
// the throwaway local server they run against. The host is fixed to this computer on purpose.
import { createRequire } from "node:module";
const require = createRequire(new URL("../../backend/package.json", import.meta.url));
const pg = require("pg");

const config = { host: "127.0.0.1", port: Number(process.env.TEST_PG_PORT), user: "postgres", database: "rd_test" };
const connect = async () => { const c = new pg.Client(config); await c.connect(); return c; };
const db = await connect();
const one = async (sql, p = [], c = db) => (await c.query(sql, p)).rows[0];
const val = async (sql, p, c) => Object.values(await one(sql, p, c))[0];

let passed = 0, failed = 0;
const report = (ok, label, detail = "") => {
  ok ? passed++ : failed++;
  console.log(`${ok ? "PASS" : "FAIL"}  ${label}${detail ? `  [${detail}]` : ""}`);
};
const section = (name) => console.log(`\n== ${name}`);
const eq = (label, got, want) => report(String(got) === String(want), label, `${got}${String(got) === String(want) ? "" : `, expected ${want}`}`);

async function tx(work, c = db, isolation = "read committed") {
  await c.query(`begin isolation level ${isolation}`);
  try { const r = await work(c); await c.query("commit"); return r; }
  catch (e) { await c.query("rollback"); throw e; }
}
const counts = () => one(`select (select count(*) from expenses) e, (select count(*) from payments) p,
  (select count(*) from payment_allocations) a, (select count(*) from account_transactions) t,
  (select count(*) from account_ledger_entries) l, (select count(*) from idempotency_keys) k`);
async function refused(label, pattern, work) {
  const before = JSON.stringify(await counts());
  const balances = await val("select string_agg(account_balance(id)::text, ',' order by account_name) from financial_accounts");
  try {
    await tx(work);
    report(false, label, "was accepted");
  } catch (e) {
    const untouched = JSON.stringify(await counts()) === before &&
      (await val("select string_agg(account_balance(id)::text, ',' order by account_name) from financial_accounts")) === balances;
    report(pattern.test(e.message) && untouched, label, untouched ? e.message.slice(0, 95) : `left data behind: ${e.message}`);
  }
}

// ---- fixtures -------------------------------------------------------------------------------
const id = async (sql, p) => (await one(`${sql} returning id`, p)).id;
const customer = await id("insert into customers (customer_code, full_name, phone) values ('C1','Kumar','9000000000')");
const plot = await id("insert into plots (customer_id, plot_code, plot_name) values ($1,'P7','Plot 7')", [customer]);
const party = (code, name) => id("insert into parties (party_code, party_name) values ($1,$2)", [code, name]);
const murugan = await party("S1", "Sri Murugan Traders");
const cauvery = await party("S2", "Cauvery Cements");
const mason = await party("W1", "Murugan (mason)");
const helper = await party("W2", "Anbu (helper)");
const role = (p, r) => db.query("insert into party_role_assignments (party_id, role) values ($1,$2)", [p, r]);
for (const p of [murugan, cauvery]) await role(p, "supplier");
for (const p of [mason, helper]) await role(p, "worker");
const worker = (p, code, wage) => id("insert into labour_workers (party_id, worker_code, default_daily_wage, plot_id) values ($1,$2,$3,$4)", [p, code, wage, plot]);
const masonW = await worker(mason, "LW1", 900);
const helperW = await worker(helper, "LW2", 600);
const category = await val("select id from expense_categories limit 1");
const account = (name, type, opening) =>
  id("insert into financial_accounts (account_name, account_type, opening_balance, opening_date) values ($1,$2,$3,'2026-01-01')", [name, type, opening]);
const cash = await account("Cash in hand", "cash", 5000);
const bank = await account("Business bank", "bank", 104000);
const bank2 = await account("Second bank", "bank", 0);
const upi = await account("Business UPI", "upi", 1000);
const bal = async (a) => Number(await val("select account_balance($1)", [a]));
const methodOf = { [cash]: "cash", [bank]: "bank", [bank2]: "bank", [upi]: "upi" };
const txType = { supplier: "supplier_payment", wage: "wage_payment", direct: "expense_payment" };

// ---- what the backend will do ---------------------------------------------------------------
let n = 0;
const next = (prefix) => `${prefix}-${++n}`;
const today = await val("select to_char((now() at time zone 'Asia/Kolkata')::date, 'YYYY-MM-DD')");
const item = (c, e, quantity, price) => c.query(
  "insert into expense_items (expense_id, category_id, item_description, quantity, unit_price) values ($1,$2,'item',$3,$4)", [e, category, quantity, price]);
const draftExpense = async (c, { party = null, terms, amount, date = today, on = plot }) =>
  (await one(`insert into expenses (expense_number, plot_id, party_id, expense_date, total_amount, payment_terms)
     values ($1,$2,$3,$4,$5,$6) returning id`, [next("EXP"), on, party, date, amount, terms], c)).id;
const post = (c, e) => c.query("update expenses set status='posted', posted_at=now() where id=$1", [e]);
async function expense(c, options) {
  const e = await draftExpense(c, options);
  await item(c, e, 1, options.amount);
  await post(c, e);
  return e;
}
const line = (c, entry, w, status = "full_day", rate = 900, wage = null) => c.query(
  "insert into labour_entry_workers (labour_entry_id, worker_id, attendance_status, daily_wage_snapshot, wage_amount) values ($1,$2,$3,$4,$5)",
  [entry, w, status, rate, wage]);
// each labour day gets its own date, because a worker can only be marked once a day
let daysBack = 10;
const pastDate = () => val("select to_char((now() at time zone 'Asia/Kolkata')::date - $1::int, 'YYYY-MM-DD')", [++daysBack]);
async function labourDay(c, { terms, amount, date, on = plot, lines = [[masonW, "full_day", 900], [helperW, "full_day", 600]] }) {
  date ??= await pastDate();
  const e = await draftExpense(c, { terms, amount, date, on });
  const entry = (await one("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3) returning id", [e, category, date], c)).id;
  for (const l of lines) await line(c, entry, ...l);
  await post(c, e);
  return e;
}
async function pay(c, { kind, party = null, from, alloc, amount, method, type }) {
  amount ??= alloc.reduce((s, [, v]) => s + v, 0);
  const p = (await one(`insert into payments (payment_number, party_id, account_id, payment_date, amount, payment_method, status, posted_at, payment_kind)
     values ($1,$2,$3,$4,$5,$6,'posted',now(),$7) returning id`,
    [next("PAY"), party, from, today, amount, method ?? methodOf[from], kind], c)).id;
  for (const [e, v] of alloc) await c.query("insert into payment_allocations (payment_id, expense_id, allocated_amount) values ($1,$2,$3)", [p, e, v]);
  const t = (await one(`insert into account_transactions (transaction_number, transaction_type, payment_id, source_account_id, transaction_date, amount, status, posted_at)
     values ($1,$2,$3,$4,$5,$6,'posted',now()) returning id`, [next("TXN"), type ?? txType[kind], p, from, today, amount], c)).id;
  await ledger(c, t, from, "credit", amount);
  return p;
}
const ledger = (c, t, a, side, amount) =>
  c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,$3,$4,$5)", [t, a, side, amount, today]);
async function move(c, { type, from = null, to = null, amount, source = null }) {
  const t = (await one(`insert into account_transactions (transaction_number, transaction_type, source_account_id, destination_account_id, transaction_date, amount, status, posted_at, money_source)
     values ($1,$2,$3,$4,$5,$6,'posted',now(),$7) returning id`, [next("TXN"), type, from, to, today, amount, source], c)).id;
  if (from) await ledger(c, t, from, "credit", amount);
  if (to) await ledger(c, t, to, "debit", amount);
  return t;
}
async function reverseTx(c, t) {
  await c.query("update account_transactions set status='reversed' where id=$1", [t]);
  await c.query(`insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date)
     select transaction_id, account_id, case entry_type when 'debit' then 'credit' else 'debit' end, amount, greatest(current_date, entry_date)
     from account_ledger_entries where transaction_id=$1`, [t]);
}
async function reversePayment(c, p) {
  await c.query("update payments set status='reversed' where id=$1", [p]);
  await reverseTx(c, await val("select id from account_transactions where payment_id=$1", [p], c));
}
const reverseExpense = (c, e) => c.query("update expenses set status='reversed' where id=$1", [e]);

// Supplier outstanding: that supplier's posted bills minus posted payments allocated to them.
const outstanding = async (s) => Number(await val(`select coalesce(sum(e.total_amount - coalesce((select sum(a.allocated_amount)
   from payment_allocations a join payments p on p.id=a.payment_id where a.expense_id=e.id and p.status='posted'),0)),0)
   from expenses e where e.party_id=$1 and e.status='posted'`, [s]));
const supplierReport = async () => Number(await val(`select coalesce(sum(amount),0) from payments where status='posted' and payment_kind='supplier'`));

// ---- 1. transaction types -------------------------------------------------------------------
section("Transaction types and balances");
const added = await tx((c) => move(c, { type: "money_in", to: bank, amount: 50000, source: "Own funds" }));
eq("money_in: bank 104000 + 50000", await bal(bank), 154000);
const moved = await tx((c) => move(c, { type: "account_transfer", from: bank, to: cash, amount: 10000 }));
eq("account_transfer: bank", await bal(bank), 144000);
eq("account_transfer: cash", await bal(cash), 15000);
const sand = await tx(async (c) => { const e = await expense(c, { terms: "paid_now", amount: 9000 }); await pay(c, { kind: "direct", from: bank, alloc: [[e, 9000]] }); return e; });
eq("expense_payment (no supplier): bank", await bal(bank), 135000);
const bill1 = await tx((c) => expense(c, { party: murugan, terms: "pay_later", amount: 20000 }));
const bill2 = await tx((c) => expense(c, { party: murugan, terms: "pay_later", amount: 10000 }));
eq("pay_later: outstanding", await outstanding(murugan), 30000);
eq("pay_later: bank unchanged", await bal(bank), 135000);
const supPay = await tx((c) => pay(c, { kind: "supplier", party: murugan, from: bank, alloc: [[bill1, 10000], [bill2, 2000]] }));
eq("supplier_payment across two bills: outstanding", await outstanding(murugan), 18000);
eq("supplier_payment across two bills: bank", await bal(bank), 123000);
await tx(async (c) => { const e = await expense(c, { party: cauvery, terms: "paid_now", amount: 3500 }); await pay(c, { kind: "supplier", party: cauvery, from: upi === null ? cash : cash, alloc: [[e, 3500]] }); });
eq("supplier bill paid now: outstanding stays 0", await outstanding(cauvery), 0);
const reportBefore = await supplierReport();
const paidDay = await tx(async (c) => { const e = await labourDay(c, { terms: "paid_now", amount: 1500 }); await pay(c, { kind: "wage", from: cash, alloc: [[e, 1500]] }); return e; });
const unpaidDay = await tx((c) => labourDay(c, { terms: "pay_later", amount: 1500 }));
const masonPay = await tx((c) => pay(c, { kind: "wage", party: mason, from: cash, alloc: [[unpaidDay, 900]] }));
eq("wage_payment (day + one worker): cash", await bal(cash), 15000 - 3500 - 1500 - 900);
eq("worker payments leave supplier payment report unchanged", await supplierReport(), reportBefore);
eq("worker payments leave supplier outstanding unchanged", (await outstanding(murugan)) + (await outstanding(cauvery)), 18000);
eq("no worker party appears in supplier outstanding", (await outstanding(mason)) + (await outstanding(helper)), 0);

section("Draft payment, then posting it");
const cashNow = await bal(cash);
const draft = await tx((c) => c.query(`insert into payments (payment_number, party_id, account_id, payment_date, amount, payment_method, payment_kind)
   values ('D1',$1,$2,$3,100,'cash','supplier') returning id`, [murugan, cash, today]).then((r) => r.rows[0].id));
eq("draft payment moves no money", await bal(cash), cashNow);
await tx(async (c) => {
  await c.query("insert into payment_allocations (payment_id, expense_id, allocated_amount) values ($1,$2,100)", [draft, bill1]);
  await c.query("update payments set status='posted', posted_at=now() where id=$1", [draft]);
  const t = (await one(`insert into account_transactions (transaction_number, transaction_type, payment_id, source_account_id, transaction_date, amount, status)
     values ('D1T','supplier_payment',$1,$2,$3,100,'posted') returning id`, [draft, cash, today], c)).id;
  await ledger(c, t, cash, "credit", 100);
});
eq("posted draft takes the money", await bal(cash), cashNow - 100);
await tx((c) => reversePayment(c, draft));

// ---- 2. constraints and allocations ---------------------------------------------------------
section("Refused: allocation rules");
await refused("over-allocating a bill", /exceed the amount/, (c) => pay(c, { kind: "supplier", party: murugan, from: bank, alloc: [[bill1, 10001]] }));
await refused("another supplier's bill", /another supplier/, (c) => pay(c, { kind: "supplier", party: cauvery, from: bank, alloc: [[bill1, 100]] }));
await refused("partly allocated payment", /allocated of/, (c) => pay(c, { kind: "supplier", party: murugan, from: bank, alloc: [[bill1, 100]], amount: 200 }));
await refused("supplier payment on wages", /another supplier/, (c) => pay(c, { kind: "supplier", party: mason, from: bank, alloc: [[unpaidDay, 100]] }));
await refused("wage payment on a supplier bill", /only pay a labour/, (c) => pay(c, { kind: "wage", party: mason, from: bank, alloc: [[bill1, 100]] }));
await refused("worker paid more than their wage", /unpaid wage/, (c) => pay(c, { kind: "wage", party: mason, from: bank, alloc: [[unpaidDay, 100]] }));
const outsider = await party("W3", "Not on this day");
await refused("wage to a worker who did not work that day", /unpaid wage/, (c) => pay(c, { kind: "wage", party: outsider, from: bank, alloc: [[unpaidDay, 100]] }));
await refused("part of a day with no worker named", /whole day/, (c) => pay(c, { kind: "wage", from: bank, alloc: [[unpaidDay, 100]] }));
await refused("direct payment on a supplier bill", /direct payment cannot/, (c) => pay(c, { kind: "direct", from: bank, alloc: [[bill1, 100]] }));

section("Refused: expense rules");
await refused("paid_now with no payment", /marked paid now/, (c) => expense(c, { terms: "paid_now", amount: 100 }));
await refused("pay_later with no supplier, not labour", /needs a supplier/, (c) => expense(c, { terms: "pay_later", amount: 100 }));
await refused("missing payment_terms", /payment_terms/, (c) => expense(c, { terms: null, amount: 100 }));

section("Refused: shape and consistency");
await refused("money_in without a source", /account_transactions_check/, (c) => move(c, { type: "money_in", to: bank, amount: 1 }));
await refused("money_in with a blank source", /account_transactions_check/, (c) => move(c, { type: "money_in", to: bank, amount: 1, source: "  " }));
await refused("money_in with a source account", /account_transactions_check/, (c) => move(c, { type: "money_in", from: cash, to: bank, amount: 1, source: "x" }));
await refused("transfer to the same account", /account_transactions_check|uq_ledger/, (c) => move(c, { type: "account_transfer", from: bank, to: bank, amount: 1 }));
await refused("unknown transaction type", /transaction_type_check|account_transactions_check/, (c) => move(c, { type: "other", to: bank, amount: 1 }));
await refused("supplier kind without a supplier", /payments_kind_party_check/, (c) => pay(c, { kind: "supplier", from: bank, alloc: [[bill1, 1]] }));
await refused("wage payment typed as supplier_payment", /does not match/, (c) => pay(c, { kind: "wage", party: helper, from: bank, alloc: [[unpaidDay, 100]], type: "supplier_payment" }));
await refused("UPI method on a bank account", /does not fit/, (c) => pay(c, { kind: "supplier", party: murugan, from: bank, method: "upi", alloc: [[bill1, 1]] }));
await refused("payment with no account", /account_id|source_account_id/, (c) => pay(c, { kind: "supplier", party: murugan, from: null, method: "bank", alloc: [[bill1, 1]] }));
await refused("posted transaction with no ledger entry", /Ledger entries/, (c) =>
  c.query("insert into account_transactions (transaction_number, transaction_type, destination_account_id, transaction_date, amount, status, money_source) values ('X1','money_in',$1,$2,5,'posted','x')", [bank, today]));
await refused("ledger amount differs from transaction", /Ledger entries/, async (c) => {
  const t = (await one("insert into account_transactions (transaction_number, transaction_type, destination_account_id, transaction_date, amount, status, money_source) values ('X2','money_in',$1,$2,5,'posted','x') returning id", [bank, today], c)).id;
  await ledger(c, t, bank, "debit", 500);
});

section("Selected account is the one charged (two bank accounts)");
await tx((c) => move(c, { type: "money_in", to: bank2, amount: 2000, source: "Bank loan" }));
const before1 = await bal(bank);
await tx((c) => pay(c, { kind: "supplier", party: murugan, from: bank2, alloc: [[bill1, 1500]] }));
eq("second bank charged", await bal(bank2), 500);
eq("first bank untouched", await bal(bank), before1);

// ---- 3. negative balances -------------------------------------------------------------------
section("Refused: negative balance");
await refused("spend more than the account holds", /Insufficient balance/, (c) => pay(c, { kind: "supplier", party: murugan, from: bank2, alloc: [[bill1, 501]] }));
await refused("transfer more than the account holds", /Insufficient balance/, (c) => move(c, { type: "account_transfer", from: bank2, to: cash, amount: 501 }));
const spare = await account("Spare cash", "cash", 1000);
methodOf[spare] = "cash";
await tx((c) => move(c, { type: "account_transfer", from: spare, to: cash, amount: 800 }));
await refused("lower opening balance of a used account", /opening balance is locked/, (c) => c.query("update financial_accounts set opening_balance = 500 where id=$1", [spare]));
const spentIn = await tx((c) => move(c, { type: "money_in", to: upi, amount: 700, source: "Own funds" }));
await tx((c) => move(c, { type: "account_transfer", from: upi, to: cash, amount: 1700 }));
await refused("cancel money_in that was already spent", /Insufficient balance/, (c) => reverseTx(c, spentIn));

// ---- 4. cancellation ------------------------------------------------------------------------
section("Refused: partial cancellation and rewriting history");
const sandPay = await val("select payment_id from payment_allocations where expense_id=$1", [sand]);
const sandTxn = await val("select id from account_transactions where payment_id=$1", [sandPay]);
await refused("cancel paid_now expense but not its payment", /still has posted payments/, (c) => reverseExpense(c, sand));
await refused("cancel its payment but not the expense", /marked paid now/, (c) => reversePayment(c, sandPay));
await refused("cancel payment without ledger reversal", /Ledger entries|different statuses|does not match/, (c) => c.query("update payments set status='reversed' where id=$1", [sandPay]));
await refused("cancel transaction without its payment", /does not match|different statuses/, (c) => reverseTx(c, sandTxn));
await refused("cancel pay_later bill that has payments", /still has posted payments/, (c) => reverseExpense(c, bill1));
await refused("delete a posted expense", /cannot be deleted/, (c) => c.query("delete from expenses where id=$1", [sand]));
await refused("delete a posted payment", /cannot be deleted/, (c) => c.query("delete from payments where id=$1", [supPay]));
await refused("change a posted amount", /cannot be changed/, (c) => c.query("update expenses set total_amount=1 where id=$1", [sand]));
await refused("delete a ledger entry", /cannot be changed or deleted/, (c) => c.query("delete from account_ledger_entries where transaction_id=$1", [sandTxn]));
await refused("edit a ledger entry", /cannot be changed or deleted/, (c) => c.query("update account_ledger_entries set amount=1 where transaction_id=$1", [sandTxn]));
await refused("delete an allocation", /cannot be changed or deleted/, (c) => c.query("delete from payment_allocations where payment_id=$1", [supPay]));

section("Complete cancellation");
const bankBefore = await bal(bank);
const audits = async () => Number(await val("select count(*) from audit_logs where action='reverse'"));
const auditsBefore = await audits();
await tx(async (c) => { await c.query("set local app.admin_id = ''"); await reversePayment(c, sandPay); await reverseExpense(c, sand); });
eq("direct expense cancelled: money returned", await bal(bank), bankBefore + 9000);
eq("original and reversal ledger entries both kept", await val("select count(*) from account_ledger_entries where transaction_id=$1", [sandTxn]), 2);
eq("new audit rows: expense, payment, transaction", (await audits()) - auditsBefore, 3);
const owedBefore = await outstanding(murugan);
await tx((c) => reversePayment(c, supPay));
eq("supplier payment cancelled: outstanding returns", await outstanding(murugan), owedBefore + 12000);
await tx((c) => reversePayment(c, masonPay));
let b1 = await bal(bank);
await tx((c) => reverseTx(c, added));
eq("money_in cancelled", await bal(bank), b1 - 50000);
b1 = await bal(bank);
const c0 = await bal(cash);
await tx((c) => reverseTx(c, moved));
eq("transfer cancelled: both sides restored", `${await bal(bank)} ${await bal(cash)}`, `${b1 + 10000} ${c0 - 10000}`);
const cashBefore = await bal(cash);
const paidDayPay = await val("select payment_id from payment_allocations where expense_id=$1", [paidDay]);
await tx(async (c) => { await reversePayment(c, paidDayPay); await reverseExpense(c, paidDay); });
eq("paid labour day cancelled: wages returned", await bal(cash), cashBefore + 1500);
await refused("cancel twice", /Status cannot|cannot be changed|duplicate key|Ledger entries/, (c) => reverseTx(c, sandTxn));
await refused("un-cancel", /Status cannot change/, (c) => c.query("update expenses set status='posted' where id=$1", [sand]));
await refused("audit log cannot be erased", /cannot be changed or deleted/, (c) => c.query("delete from audit_logs"));

// ---- 5. duplicates and rollback -------------------------------------------------------------
section("Duplicate requests and rollback");
const admin = await val("select id from admin_users");
async function request(c, key, work) {
  return tx(async () => {
    await c.query("insert into idempotency_keys (admin_id, idempotency_key, operation, status) values ($1,$2,'money_in','completed')", [admin, key]);
    return work(c);
  }, c);
}
const money = (c, amount = 100) => move(c, { type: "money_in", to: bank, amount, source: "Own funds" });
let start = await bal(bank);
await request(db, "key-1", money);
await request(db, "key-1", money).then(() => report(false, "repeated request"), (e) => report(/uq_admin_idempotency_key/.test(e.message), "repeated request refused"));
eq("money added once", await bal(bank), start + 100);
const c1 = await connect(), c2 = await connect();
start = await bal(bank);
const twin = await Promise.allSettled([request(c1, "key-2", money), request(c2, "key-2", money)]);
eq("two simultaneous identical requests: succeeded", twin.filter((r) => r.status === "fulfilled").length, 1);
eq("money added once", await bal(bank), start + 100);
await request(db, "key-3", (c) => move(c, { type: "account_transfer", from: bank2, to: cash, amount: 99999 })).catch(() => {});
eq("failed request leaves no key behind", await val("select count(*) from idempotency_keys where idempotency_key='key-3'"), 0);
await request(db, "key-3", money);
report(true, "same key can be retried after a failure");
await refused("error halfway through a payment", /division by zero/, async (c) => {
  await pay(c, { kind: "supplier", party: murugan, from: bank, alloc: [[bill2, 500]] });
  await c.query("select 1/0");
});

// ---- 6. concurrency -------------------------------------------------------------------------
section("Concurrent transactions");
for (const isolation of ["read committed", "repeatable read", "serializable"]) {
  const drained = await account(`Race ${isolation}`, "cash", 1000);
  methodOf[drained] = "cash";
  const spend = (c) => tx(async () => {
    await c.query("select count(*) from account_ledger_entries"); // take the snapshot before the other commits
    await move(c, { type: "account_transfer", from: drained, to: cash, amount: 700 });
    await c.query("select pg_sleep(0.4)");
  }, c, isolation);
  const r = await Promise.allSettled([spend(c1), spend(c2)]);
  eq(`${isolation}: two spends of 700 from 1000, succeeded`, r.filter((x) => x.status === "fulfilled").length, 1);
  eq(`${isolation}: balance never negative`, await bal(drained), 300);

  const bill = await tx((c) => expense(c, { party: cauvery, terms: "pay_later", amount: 100 }));
  const settle = (c) => tx(async () => {
    await c.query("select count(*) from payment_allocations");
    await pay(c, { kind: "supplier", party: cauvery, from: bank, alloc: [[bill, 100]] });
    await c.query("select pg_sleep(0.4)");
  }, c, isolation);
  const s = await Promise.allSettled([settle(c1), settle(c2)]);
  eq(`${isolation}: two full payments of one bill, succeeded`, s.filter((x) => x.status === "fulfilled").length, 1);
  eq(`${isolation}: outstanding`, await outstanding(cauvery), 0);
}
const a = await account("Pair A", "cash", 1000), b = await account("Pair B", "cash", 1000);
const opposite = await Promise.allSettled([
  tx(async () => { await move(c1, { type: "account_transfer", from: a, to: b, amount: 100 }); await c1.query("select pg_sleep(0.3)"); }, c1),
  tx(async () => { await move(c2, { type: "account_transfer", from: b, to: a, amount: 100 }); await c2.query("select pg_sleep(0.3)"); }, c2),
]);
eq("opposite transfers both succeed (no deadlock)", opposite.filter((r) => r.status === "fulfilled").length, 2);

// ---- review findings ------------------------------------------------------------------------
section("Review findings");
const day = (offset) => val("select to_char((now() at time zone 'Asia/Kolkata')::date + $1::int, 'YYYY-MM-DD')", [offset]);
const tomorrow = await day(1), yesterday = await day(-1);
const gone = await val("select id from payments where status='reversed' limit 1");
await refused("allocation added to a cancelled payment", /cancelled payment/, (c) =>
  c.query("insert into payment_allocations (payment_id, expense_id, allocated_amount) values ($1,$2,1)", [gone, bill2]));
const lines = "labour_entry_id = (select id from labour_entries where expense_id=$1)";
await refused("edit a wage on a posted day", /while the expense is a draft/, (c) => c.query(`update labour_entry_workers set daily_wage_snapshot=1 where ${lines}`, [unpaidDay]));
await refused("delete attendance of a posted day", /while the expense is a draft/, (c) => c.query(`delete from labour_entry_workers where ${lines}`, [unpaidDay]));
await refused("delete a posted day's labour entry", /while the expense is a draft|foreign key/i, (c) => c.query("delete from labour_entries where expense_id=$1", [unpaidDay]));
const extraW = await worker(await party("W4", "Extra"), "LW4", 900);
await refused("add a worker line after posting", /while the expense is a draft/, (c) => c.query(
  "insert into labour_entry_workers (labour_entry_id, worker_id, attendance_status, daily_wage_snapshot) select id,$2,'full_day',900 from labour_entries where expense_id=$1", [unpaidDay, extraW]));
await refused("labour total differs from its wage lines", /wage lines/, (c) => labourDay(c, { terms: "pay_later", amount: 5000 }));
await refused("money_in dated in the future", /future/, async (c) => {
  const t = (await one("insert into account_transactions (transaction_number, transaction_type, destination_account_id, transaction_date, amount, status, money_source) values ('F1','money_in',$1,$2,5,'posted','x') returning id", [bank, tomorrow], c)).id;
  await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,'debit',5,$3)", [t, bank, tomorrow]);
});
const late = await account("Late entry", "cash", 0);
const lateIn = await tx((c) => move(c, { type: "money_in", to: late, amount: 500, source: "Own funds" }));
await refused("back-dated spend before the money arrived", /Insufficient balance/, async (c) => {
  const t = (await one("insert into account_transactions (transaction_number, transaction_type, source_account_id, destination_account_id, transaction_date, amount, status) values ('B1','account_transfer',$1,$2,$3,100,'posted') returning id", [late, cash, yesterday], c)).id;
  for (const [a2, side] of [[late, "credit"], [cash, "debit"]])
    await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,$3,100,$4)", [t, a2, side, yesterday]);
});
const funded = await account("Funded", "cash", 1000);
const fundedIn = await tx((c) => move(c, { type: "money_in", to: funded, amount: 500, source: "x" }));
await refused("cancellation dated before the original", /dated before/, async (c) => {
  await c.query("update account_transactions set status='reversed' where id=$1", [fundedIn]);
  await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,'credit',500,$3)", [fundedIn, funded, yesterday]);
});

async function race(label, first, second) {
  const run = (c, work) => tx(async () => { await work(c); await c.query("select pg_sleep(0.4)"); }, c);
  const r = await Promise.allSettled([run(c1, first), new Promise((go) => setTimeout(go, 100)).then(() => run(c2, second))]);
  eq(`${label}: exactly one succeeds`, r.filter((x) => x.status === "fulfilled").length, 1);
}
for (const cancelFirst of [true, false]) {
  const bill = await tx((c) => expense(c, { party: cauvery, terms: "pay_later", amount: 50 }));
  const cancel = (c) => reverseExpense(c, bill);
  const settle = (c) => pay(c, { kind: "supplier", party: cauvery, from: bank, alloc: [[bill, 50]] });
  await race(cancelFirst ? "cancel bill, then pay it" : "pay bill, then cancel it", cancelFirst ? cancel : settle, cancelFirst ? settle : cancel);
}
const twice = await tx((c) => move(c, { type: "money_in", to: bank, amount: 40, source: "x" }));
await race("cancel one transaction twice", (c) => reverseTx(c, twice), (c) => reverseTx(c, twice));

// ---- D4 to D13 ------------------------------------------------------------------------------
const q = (sql, p) => (c) => c.query(sql, p);
const exists = async (sql, p) => Boolean(await val(`select exists (${sql})`, p));
const otherPlot = await id("insert into plots (customer_id, plot_code, plot_name) values ($1,'P3','Plot 3')", [customer]);
const newWorker = async (code, on = plot) => id("insert into labour_workers (party_id, worker_code, plot_id) values ($1,$2,$3)", [await party(code, code), code, on]);

section("D4 workers belong to a plot");
await refused("worker without a plot", /plot_id/, async (c) => c.query("insert into labour_workers (party_id, worker_code) values ($1,'NP')", [await party("NP", "no plot")]));
const away = await newWorker("AW", otherPlot);
await refused("worker from another plot on this plot's day", /another plot/, (c) => labourDay(c, { terms: "pay_later", amount: 500, lines: [[away, "full_day", 500]] }));
await refused("move a worker who has attendance", /cannot change/, q("update labour_workers set plot_id=$1 where id=$2", [otherPlot, masonW]));
const idle = await newWorker("IDLE");
await tx(q("update labour_workers set plot_id=$1 where id=$2", [otherPlot, idle]));
report(true, "a worker with no attendance can be moved");
await refused("delete a plot that has workers", /foreign key/, q("delete from plots where id=$1", [otherPlot]));

section("D5 final estimate");
await tx(q("update plots set final_estimate=540000 where id=$1", [plot]));
eq("final estimate saved", await val("select final_estimate from plots where id=$1", [plot]), "540000.00");
eq("not given stays empty", await val("select final_estimate is null from plots where id=$1", [otherPlot]), true);
await refused("negative estimate", /plots_final_estimate_check/, q("update plots set final_estimate=-1 where id=$1", [plot]));

section("D6 account opening date");
const todays = await id("insert into financial_accounts (account_name, account_type, opening_balance) values ('New today','cash',100)");
eq("defaults to today in India", await val("select opening_date = (now() at time zone 'Asia/Kolkata')::date from financial_accounts where id=$1", [todays]), true);
await refused("entry before the account opened", /opened on/, async (c) => {
  const t = (await one("insert into account_transactions (transaction_number, transaction_type, destination_account_id, transaction_date, amount, status, money_source) values ('OD1','money_in',$1,$2,5,'posted','x') returning id", [todays, yesterday], c)).id;
  await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,'debit',5,$3)", [t, todays, yesterday]);
});
await refused("opening date in the future", /future/, q("update financial_accounts set opening_date=$2 where id=$1", [todays, tomorrow]));
const old = await account("Old", "cash", 0);
await tx(async (c) => {
  const t = (await one("insert into account_transactions (transaction_number, transaction_type, destination_account_id, transaction_date, amount, status, money_source) values ('OLD1','money_in',$1,$2,5,'posted','x') returning id", [old, yesterday], c)).id;
  await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,'debit',5,$3)", [t, old, yesterday]);
});
await refused("opening date moved past existing entries", /already has entries/, q("update financial_accounts set opening_date=$2 where id=$1", [old, today]));

section("D7 editable wage");
const w1 = await newWorker("W71"), w2 = await newWorker("W72"), w3 = await newWorker("W73");
const edited = await tx((c) => labourDay(c, { terms: "pay_later", amount: 1250, lines: [[w1, "full_day", 900, 950], [w2, "half_day", 600], [w3, "absent", 600]] }));
const wages = await val("select string_agg(w.wage_amount::text, ',' order by lw.worker_code) from labour_entry_workers w join labour_entries l on l.id=w.labour_entry_id join labour_workers lw on lw.id=w.worker_id where l.expense_id=$1", [edited]);
eq("edited, half-day and absent wages", wages, "950.00,300.00,0.00");
await refused("pay a worker more than the edited wage", /unpaid wage/, async (c) => pay(c, { kind: "wage", party: await val("select party_id from labour_workers where id=$1", [w1], c), from: bank, alloc: [[edited, 951]] }));
await tx(async (c) => pay(c, { kind: "wage", party: await val("select party_id from labour_workers where id=$1", [w1], c), from: bank, alloc: [[edited, 950]] }));
report(true, "the edited wage can be paid in full");
await refused("absent worker with a wage", /wage_amount_check/, (c) => labourDay(c, { terms: "pay_later", amount: 10, lines: [[w3, "absent", 600, 10]] }));
await refused("negative wage", /wage_amount_check/, (c) => labourDay(c, { terms: "pay_later", amount: 0, lines: [[w3, "full_day", 600, -5]] }));
await tx(async (c) => {
  const date = await pastDate();
  const e = await draftExpense(c, { terms: "pay_later", amount: 300, date });
  const entry = (await one("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3) returning id", [e, category, date], c)).id;
  await line(c, entry, w3, "full_day", 600);
  await c.query("update labour_entry_workers set attendance_status='half_day' where labour_entry_id=$1", [entry]);
  await post(c, e);
});
report(true, "changing a draft line to half day recalculates the wage");

section("D8 one attendance per worker per day");
const date8 = await pastDate();
const first = await tx((c) => labourDay(c, { terms: "pay_later", amount: 900, date: date8, lines: [[w1, "full_day", 900]] }));
await refused("same worker, same date, second entry", /already has attendance/, (c) => labourDay(c, { terms: "pay_later", amount: 900, date: date8, lines: [[w1, "full_day", 900]] }));
await tx((c) => labourDay(c, { terms: "pay_later", amount: 600, date: date8, lines: [[w2, "full_day", 600]] }));
report(true, "another worker can be added for the same date");
await tx((c) => reverseExpense(c, first));
await tx((c) => labourDay(c, { terms: "pay_later", amount: 450, date: date8, lines: [[w1, "half_day", 900]] }));
report(true, "after cancelling, the day can be entered again");
await refused("attendance date differs from expense date", /differs from the expense date/, async (c) => {
  const e = await draftExpense(c, { terms: "pay_later", amount: 0, date: date8 });
  await c.query("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3)", [e, category, today]);
});
const date8b = await pastDate();
await race("same attendance saved twice at once",
  (c) => labourDay(c, { terms: "pay_later", amount: 600, date: date8b, lines: [[w3, "full_day", 600]] }),
  (c) => labourDay(c, { terms: "pay_later", amount: 600, date: date8b, lines: [[w3, "full_day", 600]] }));

section("D9 allocations");
const d9 = await tx((c) => expense(c, { party: murugan, terms: "pay_later", amount: 100 }));
await refused("two allocations adding up to more than the bill", /exceed the amount/, async (c) => {
  await pay(c, { kind: "supplier", party: murugan, from: bank, alloc: [[d9, 60]] });
  await pay(c, { kind: "supplier", party: murugan, from: bank, alloc: [[d9, 60]] });
});
await refused("allocations larger than the payment", /allocated of/, (c) => pay(c, { kind: "supplier", party: murugan, from: bank, alloc: [[d9, 60]], amount: 50 }));

section("D10 total equals items");
await refused("bill without items", /at least one item/, async (c) => post(c, await draftExpense(c, { party: murugan, terms: "pay_later", amount: 100 })));
await refused("total differs from items", /total of its items/, async (c) => {
  const e = await draftExpense(c, { party: murugan, terms: "pay_later", amount: 100 });
  await item(c, e, 1, 99); await post(c, e);
});
await refused("items on a labour expense", /cannot also have items/, async (c) => {
  const date = await pastDate();
  const e = await draftExpense(c, { terms: "pay_later", amount: 0, date });
  await c.query("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3)", [e, category, date]);
  await item(c, e, 1, 0); await post(c, e);
});
await tx(async (c) => {
  const e = await draftExpense(c, { party: murugan, terms: "pay_later", amount: 10000 });
  await item(c, e, 10, 350); await item(c, e, 100, 65); await post(c, e);
});
report(true, "two items totalling 10000 accepted");
await tx(async (c) => {
  const e = await draftExpense(c, { party: murugan, terms: "pay_later", amount: 1.01 });
  await item(c, e, 0.333, 3.03); await post(c, e);
});
report(true, "a line is rounded to paise before summing");

section("D11 posted and cancelled records");
const locked = /while the expense is a draft/;
await refused("add an item to a posted bill", locked, (c) => item(c, d9, 1, 1));
await refused("edit an item of a posted bill", locked, q("update expense_items set unit_price=1 where expense_id=$1", [d9]));
await refused("delete an item of a posted bill", locked, q("delete from expense_items where expense_id=$1", [d9]));
await tx((c) => reverseExpense(c, d9));
await refused("edit an item of a cancelled bill", locked, q("update expense_items set unit_price=1 where expense_id=$1", [d9]));
await refused("add a zero-wage absent line to a posted day", locked, q("insert into labour_entry_workers (labour_entry_id, worker_id, attendance_status, daily_wage_snapshot) select id,$2,'absent',0 from labour_entries where expense_id=$1", [edited, idle]));
await refused("turn a posted bill into labour", locked, q("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3)", [bill2, category, today]));
const spareDraft = await tx(async (c) => { const e = await draftExpense(c, { terms: "pay_later", party: murugan, amount: 5 }); await item(c, e, 1, 5); return e; });
await tx(async (c) => { await c.query("delete from expense_items where expense_id=$1", [spareDraft]); await c.query("delete from expenses where id=$1", [spareDraft]); });
report(true, "a draft and its items can still be deleted");
for (const t of ["expenses", "expense_items", "labour_entries", "labour_entry_workers", "payments", "payment_allocations", "account_transactions", "account_ledger_entries", "audit_logs"]) {
  await refused(`truncate ${t}`, /cannot be changed or deleted/, q(`truncate ${t} cascade`));
}
await refused("change the type of a used account", /type cannot change/, q("update financial_accounts set account_type='upi' where id=$1", [bank]));
const racing = await tx(async (c) => { const e = await draftExpense(c, { party: murugan, terms: "pay_later", amount: 10 }); await item(c, e, 1, 10); return e; });
await race("post a bill while an item is added", (c) => post(c, racing), (c) => item(c, racing, 1, 1));

section("D12 and D13");
await refused("a second admin", /admin_users_single_row/, q("insert into admin_users (email, password_hash) values ('second@example.com','x')"));
eq("expense date index exists", await exists("select 1 from pg_indexes where indexname='idx_expenses_date'"), true);

section("Relationships");
await refused("delete a category used by items", /foreign key/, q("delete from expense_categories where id=$1", [category]));
await refused("delete an account with entries", /foreign key/, q("delete from financial_accounts where id=$1", [bank]));
await refused("delete a supplier with bills", /foreign key/, q("delete from parties where id=$1", [murugan]));
await refused("delete a worker with attendance", /foreign key/, q("delete from labour_workers where id=$1", [masonW]));
for (const fn of ["check_attendance(uuid)", "check_expense_items(uuid)"]) {
  eq(`anon cannot call ${fn}`, await val("select has_function_privilege('anon', $1, 'execute')", ["public." + fn]), false);
}
eq("no table holds customer payments or dues", await val("select count(*) from information_schema.columns where table_schema='public' and table_name='customers' and column_name ~* 'amount|balance|due|paid'"), 0);

// ---- migration 009 --------------------------------------------------------------------------
const ago = (n) => day(-n);
const bill = (extra) => (c) => expense(c, { party: murugan, terms: "pay_later", amount: 100, ...extra });
async function payOn(c, { date, party, from, alloc, kind = "supplier" }) {
  const amount = alloc.reduce((s, [, v]) => s + v, 0);
  const p = (await one(`insert into payments (payment_number, party_id, account_id, payment_date, amount, payment_method, status, posted_at, payment_kind)
     values ($1,$2,$3,$4,$5,$6,'posted',now(),$7) returning id`, [next("PAY"), party, from, date, amount, methodOf[from], kind], c)).id;
  for (const [e, v] of alloc) await c.query("insert into payment_allocations (payment_id, expense_id, allocated_amount) values ($1,$2,$3)", [p, e, v]);
  const x = (await one(`insert into account_transactions (transaction_number, transaction_type, payment_id, source_account_id, transaction_date, amount, status, posted_at)
     values ($1,$2,$3,$4,$5,$6,'posted',now()) returning id`, [next("TXN"), txType[kind], p, from, date, amount], c)).id;
  await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,'credit',$3,$4)", [x, from, amount, date]);
  return p;
}

section("009 gap 1: no future-dated expense");
await refused("bill dated tomorrow", /dated in the future/, bill({ date: tomorrow }));
await refused("labour day dated tomorrow", /dated in the future/, (c) => labourDay(c, { terms: "pay_later", amount: 1500, date: tomorrow }));
await refused("draft posted with a future date", /dated in the future/, async (c) => {
  const e = await draftExpense(c, { party: murugan, terms: "pay_later", amount: 5, date: tomorrow });
  await item(c, e, 1, 5); await post(c, e);
});
await tx(bill({ date: today }));
report(true, "a bill dated today is accepted");

section("009 gap 2: no zero bill");
await refused("bill of zero rupees", /more than zero/, bill({ amount: 0 }));
const w4 = await newWorker("W74");
await tx((c) => labourDay(c, { terms: "pay_later", amount: 0, lines: [[w4, "absent", 600]] }));
report(true, "a labour day with everyone absent is still accepted");

section("009 gap 3: bills only in a supplier's or contractor's name");
await refused("bill in a worker's name", /supplier or contractor/, bill({ party: mason }));
await refused("bill in the name of a party with no role", /supplier or contractor/, bill({ party: await party("NR", "No role") }));
const contractor = await party("C9", "Kumar Contractor");
await role(contractor, "contractor");
await tx(bill({ party: contractor }));
report(true, "a contractor's bill is accepted");
const both = await party("B9", "Works and supplies");
await role(both, "worker"); await role(both, "supplier");
await tx(bill({ party: both }));
report(true, "a party that is worker and supplier is accepted");
const former = await tx(bill({ party: contractor }));
await db.query("delete from party_role_assignments where party_id=$1", [contractor]);
await tx(q("update expenses set notes='checked' where id=$1", [former]));
report(true, "notes can still be edited after the role is removed");

section("009 gap 4: no payment before the bill");
const d5 = await ago(5), d6 = await ago(6), d4 = await ago(4);
const dated = await tx(bill({ date: d5 }));
await refused("payment dated a day before the bill", /dated before the bill/, (c) => payOn(c, { date: d6, party: murugan, from: bank, alloc: [[dated, 10]] }));
await tx((c) => payOn(c, { date: d5, party: murugan, from: bank, alloc: [[dated, 10]] }));
await tx((c) => payOn(c, { date: d4, party: murugan, from: bank, alloc: [[dated, 10]] }));
report(true, "payment on the bill date or later is accepted");
await refused("draft payment posted with an early date", /dated before the bill/, async (c) => {
  const p = (await one("insert into payments (payment_number, party_id, account_id, payment_date, amount, payment_method, payment_kind) values ('E1',$1,$2,$3,10,'bank','supplier') returning id", [murugan, bank, d6], c)).id;
  await c.query("insert into payment_allocations (payment_id, expense_id, allocated_amount) values ($1,$2,10)", [p, dated]);
  await c.query("update payments set status='posted' where id=$1", [p]);
  const x = (await one("insert into account_transactions (transaction_number, transaction_type, payment_id, source_account_id, transaction_date, amount, status) values ('E1T','supplier_payment',$1,$2,$3,10,'posted') returning id", [p, bank, d6], c)).id;
  await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,'credit',10,$3)", [x, bank, d6]);
});
const early = await tx((c) => labourDay(c, { terms: "pay_later", amount: 1500, date: d5 }));
await refused("wages paid before the day was worked", /dated before the bill/, (c) => payOn(c, { date: d6, party: null, from: bank, kind: "wage", alloc: [[early, 1500]] }));

section("009 supplier reminders");
const vel = await party("S3", "Vel Electricals");
await role(vel, "supplier");
const remind = async (p, expenseId = null) => id("insert into scheduled_payments (party_id, expense_id, amount, due_date) values ($1,$2,100,current_date + 3)", [p, expenseId]);
const state = async (r) => val("select status || case when auto_completed_at is null then '' else ' (auto)' end from scheduled_payments where id=$1", [r]);
const settleVel = (e, v) => tx((c) => pay(c, { kind: "supplier", party: vel, from: bank, alloc: [[e, v]] }));
const v1 = await tx(bill({ party: vel })), v2 = await tx(bill({ party: vel }));
const r1 = await remind(vel, v1), r2 = await remind(vel);
const cancelledByUser = await remind(vel), other = await remind(murugan);
await db.query("update scheduled_payments set status='cancelled' where id=$1", [cancelledByUser]);
const p1 = await settleVel(v1, 100);
eq("one bill still owed: reminder stays", await state(r1), "pending");
const p2 = await settleVel(v2, 40);
eq("part paid: reminder stays", await state(r2), "pending");
const p3 = await settleVel(v2, 60);
eq("nothing owed: both reminders completed", `${await state(r1)}, ${await state(r2)}`, "paid (auto), paid (auto)");
eq("a cancelled reminder is left alone", await state(cancelledByUser), "cancelled");
eq("another supplier's reminder is left alone", await state(other), "pending");
await tx((c) => reversePayment(c, p3));
eq("payment cancelled: reminders come back", `${await state(r1)}, ${await state(r2)}`, "pending, pending");
await settleVel(v2, 60);
await tx((c) => reversePayment(c, p1));
eq("cancelling an earlier payment also brings them back", await state(r1), "pending");
await settleVel(v1, 100);
eq("paid again: completed again", await state(r1), "paid (auto)");

const byHand = await remind(vel);
await db.query("update scheduled_payments set status='paid' where id=$1", [byHand]);
const waiting = await remind(vel);
await tx(async (c) => { const e = await expense(c, { party: vel, terms: "paid_now", amount: 70 }); await pay(c, { kind: "supplier", party: vel, from: bank, alloc: [[e, 70]] }); });
eq("a paid-now purchase completes nothing", await state(waiting), "pending");
const v3 = await tx(bill({ party: vel }));
const p4 = await settleVel(v3, 100);
await tx((c) => reversePayment(c, p4));
eq("a reminder marked paid by hand never comes back", await state(byHand), "paid");
const forCancelled = await remind(vel, v3);
await tx((c) => reverseExpense(c, v3));
eq("last unpaid bill cancelled: reminder completed", await state(forCancelled), "paid (auto)");

for (const isolation of ["read committed", "repeatable read", "serializable"]) {
  const s = await party(`RC ${isolation}`, `Race ${isolation}`);
  await role(s, "supplier");
  const e1 = await tx(bill({ party: s })), e2 = await tx(bill({ party: s }));
  const r = await remind(s);
  // two different accounts, so only the reminder rule can make them wait for each other
  const settle = (c, e, from) => tx(async () => { await c.query("select count(*) from payments"); await pay(c, { kind: "supplier", party: s, from, alloc: [[e, 100]] }); await c.query("select pg_sleep(0.4)"); }, c, isolation);
  const results = await Promise.allSettled([settle(c1, e1, bank), settle(c2, e2, bank2)]);
  // at the stricter levels the second one is rejected, and the backend retries it once
  for (const [i, x] of results.entries()) if (x.status === "rejected") await settle(db, i ? e2 : e1, i ? bank2 : bank);
  eq(`${isolation}: last two bills paid at once, reminder completed`, await state(r), "paid (auto)");
}

section("009 locked opening balance and adjustments");
const locked9 = /opening balance is locked/;
const fresh = await account("Fresh", "cash", 100);
methodOf[fresh] = "cash";
await tx(q("update financial_accounts set opening_balance=250 where id=$1", [fresh]));
eq("unused account: opening balance can be edited", await bal(fresh), 250);
const use = await tx((c) => move(c, { type: "money_in", to: fresh, amount: 50, source: "x" }));
await refused("used account: opening balance raised", locked9, q("update financial_accounts set opening_balance=300 where id=$1", [fresh]));
await refused("used account: opening balance lowered", locked9, q("update financial_accounts set opening_balance=200 where id=$1", [fresh]));
await tx((c) => reverseTx(c, use));
await refused("still locked after the only entry is cancelled", locked9, q("update financial_accounts set opening_balance=300 where id=$1", [fresh]));
await tx(q("update financial_accounts set account_name='Fresh cash', opening_balance=250 where id=$1", [fresh]));
report(true, "other fields can be edited when the balance is unchanged");

for (const isolation of ["read committed", "repeatable read", "serializable"]) {
  const busy = await account(`First entry ${isolation}`, "cash", 100);
  const entry = tx(async () => { await move(c1, { type: "money_in", to: busy, amount: 5, source: "x" }); await c1.query("select pg_sleep(0.4)"); }, c1);
  const edit = new Promise((go) => setTimeout(go, 100)).then(() => tx(() => c2.query("update financial_accounts set opening_balance=999 where id=$1", [busy]), c2, isolation));
  const r = await Promise.allSettled([entry, edit]);
  eq(`${isolation}: balance edit during the first entry is refused`, `${r[0].status} ${r[1].status}`, "fulfilled rejected");
}

async function adjust(c, { from = null, to = null, amount, reason = "Opening balance was entered wrongly", date = today }) {
  const x = (await one(`insert into account_transactions (transaction_number, transaction_type, source_account_id, destination_account_id, transaction_date, amount, status, posted_at, description)
     values ($1,'balance_adjustment',$2,$3,$4,$5,'posted',now(),$6) returning id`, [next("ADJ"), from, to, date, amount, reason], c)).id;
  for (const [a2, side] of [[from, "credit"], [to, "debit"]])
    if (a2) await c.query("insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,$3,$4,$5)", [x, a2, side, amount, date]);
  return x;
}
const adjustments = async () => Number(await val("select count(*) from audit_logs where action='adjust'"));
const beforeAudit = await adjustments();
const up = await tx(async (c) => { await c.query("select set_config('app.admin_id', $1, true)", [admin]); return adjust(c, { to: fresh, amount: 30 }); });
eq("adjustment upwards", await bal(fresh), 280);
await tx((c) => adjust(c, { from: fresh, amount: 80 }));
eq("adjustment downwards", await bal(fresh), 200);
eq("opening balance itself is unchanged", await val("select opening_balance from financial_accounts where id=$1", [fresh]), "250.00");
eq("each adjustment is in the audit log", (await adjustments()) - beforeAudit, 2);
eq("audit row names the admin", await val("select admin_id from audit_logs where action='adjust' and entity_id=$1", [up]), admin);
await refused("adjustment without a reason", /account_transactions_check/, (c) => adjust(c, { to: fresh, amount: 1, reason: null }));
await refused("adjustment with a blank reason", /account_transactions_check/, (c) => adjust(c, { to: fresh, amount: 1, reason: "  " }));
await refused("adjustment with two accounts", /account_transactions_check/, (c) => adjust(c, { from: fresh, to: cash, amount: 1 }));
await refused("adjustment with no account", /account_transactions_check/, (c) => adjust(c, { amount: 1 }));
await refused("adjustment of zero", /amount_check/, (c) => adjust(c, { to: fresh, amount: 0 }));
await refused("adjustment below zero balance", /Insufficient balance/, (c) => adjust(c, { from: fresh, amount: 201 }));
await refused("adjustment dated tomorrow", /future/, (c) => adjust(c, { to: fresh, amount: 1, date: tomorrow }));
await refused("adjustment without ledger entries", /Ledger entries/, q("insert into account_transactions (transaction_number, transaction_type, destination_account_id, transaction_date, amount, status, description) values ('ADJX','balance_adjustment',$1,$2,1,'posted','x')", [fresh, today]));
await refused("change a posted adjustment", /cannot be changed/, q("update account_transactions set amount=1 where id=$1", [up]));
await refused("blank the reason afterwards", /account_transactions_check/, q("update account_transactions set description='' where id=$1", [up]));
await tx((c) => reverseTx(c, up));
eq("a cancelled adjustment is reversed", await bal(fresh), 170);

section("009 report formulas");
const rep = await account("Report", "cash", 1000);
methodOf[rep] = "cash";
await tx((c) => adjust(c, { to: rep, amount: 200 }));
await tx((c) => move(c, { type: "money_in", to: rep, amount: 500, source: "x" }));
await tx((c) => move(c, { type: "account_transfer", from: rep, to: cash, amount: 300 }));
const flows = await one(`select coalesce(sum(l.amount) filter (where t.transaction_type<>'balance_adjustment' and l.entry_type='debit'),0) i,
   coalesce(sum(l.amount) filter (where t.transaction_type<>'balance_adjustment' and l.entry_type='credit'),0) o,
   coalesce(sum(case l.entry_type when 'debit' then l.amount else -l.amount end) filter (where t.transaction_type='balance_adjustment'),0) adj
   from account_ledger_entries l join account_transactions t on t.id=l.transaction_id where l.account_id=$1`, [rep]);
eq("money in / out / adjustments", `${flows.i} / ${flows.o} / ${flows.adj}`, "500.00 / 300.00 / 200.00");
eq("opening + in - out + adjustments = closing", 1000 + +flows.i - +flows.o + +flows.adj, await bal(rep));

const site = await id("insert into plots (customer_id, plot_code, plot_name, construction_budget) values ($1,'P9','Plot 9',500000)", [customer]);
const labourCat = category, material = await val("select id from expense_categories where id <> $1 limit 1", [category]);
const hand = await newWorker("W90", site);
await tx((c) => labourDay(c, { terms: "pay_later", amount: 900, on: site, lines: [[hand, "full_day", 900]] }));
await tx(async (c) => {
  const e = await draftExpense(c, { party: both, terms: "pay_later", amount: 5100, on: site });
  for (const [cat, value] of [[labourCat, 5000], [material, 100]])
    await c.query("insert into expense_items (expense_id, category_id, item_description, quantity, unit_price) values ($1,$2,'x',1,$3)", [e, cat, value]);
  await post(c, e);
});
await db.query("update expense_categories set category_type = case when id=$1 then 'labour' else 'material' end where id in ($1,$2)", [labourCat, material]);
const homeLabour = `select coalesce((select sum(e.total_amount) from expenses e join labour_entries l on l.expense_id=e.id where e.status='posted' and e.plot_id=$1),0)
  + coalesce((select sum(i.line_total) from expense_items i join expenses e on e.id=i.expense_id join expense_categories k on k.id=i.category_id
     where e.status='posted' and k.category_type='labour' and e.plot_id=$1),0)`;
eq("Home labour = attendance 900 + contractor 5000", await val(homeLabour, [site]), "5900.00");
eq("plot spent counts each rupee once", await val("select sum(total_amount) from expenses where status='posted' and plot_id=$1", [site]), "6000.00");
const week = async (d) => val("select to_char(date_trunc('week', $1::date),'Dy DD Mon') || ' - ' || to_char(date_trunc('week', $1::date) + interval '6 days','Dy DD Mon')", [d]);
eq("week runs Monday to Sunday", await week("2026-12-20"), "Mon 14 Dec - Sun 20 Dec");
const fy = (d) => val("select to_char(($1::date - interval '3 months'),'YYYY')", [d]);
eq("financial year of 31 March / 1 April", `${await fy("2027-03-31")} ${await fy("2027-04-01")}`, "2026 2027");

for (const fn of ["supplier_outstanding(uuid)", "complete_supplier_reminders(uuid)"]) {
  eq(`anon cannot call ${fn}`, await val("select has_function_privilege('anon', $1, 'execute')", ["public." + fn]), false);
}

// ---- 7. whole-database consistency ----------------------------------------------------------
section("Final consistency");
eq("accounts below zero on any day", await val("select count(*) from financial_accounts where account_lowest_balance(id) < 0"), 0);
eq("posted payments not fully allocated", await val("select count(*) from payments p where status='posted' and amount <> (select coalesce(sum(allocated_amount),0) from payment_allocations where payment_id=p.id)"), 0);
eq("reversed transactions that do not net to zero", await val("select count(*) from (select t.id from account_transactions t join account_ledger_entries l on l.transaction_id=t.id where t.status='reversed' group by t.id, l.account_id having sum(case l.entry_type when 'debit' then l.amount else -l.amount end) <> 0) x"), 0);
await tx(async (c) => { for (const q of ["select check_expense(id) from expenses", "select check_payment(id) from payments", "select check_transaction(id) from account_transactions", "select check_attendance(id) from expenses", "select check_expense_items(id) from expenses"]) await c.query(q); });
report(true, "every expense, payment and transaction passes its checks again");
for (const role of ["anon", "authenticated"]) {
  eq(`${role} cannot call account_balance`, await val("select has_function_privilege($1, 'public.account_balance(uuid)', 'execute')", [role]), false);
}

console.log(`\n${passed} passed, ${failed} failed`);
for (const c of [c1, c2, db]) await c.end();
process.exitCode = failed ? 1 : 0;
