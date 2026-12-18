// Dashboard figures against the throwaway local PostgreSQL from `npm run test:db`, with every database rule on.
// The expected values are worked out by hand from docs/financial_logic.md.
import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";

import bcrypt from "bcrypt";
import type pg from "pg";

import { pool } from "../../src/config/database.js";
import { withTransaction } from "../../src/database/transaction.js";
import { AuthRepository } from "../../src/repositories/auth.repository.js";
import { periodRange } from "../../src/services/dashboard.service.js";
import { todayInIndia } from "../../src/utils/dates.js";
import { start, testAuth } from "../helpers.js";
import { seedDashboard } from "../seed-dashboard.js";

assert.ok(new URL(process.env.DATABASE_URL ?? "").hostname === "127.0.0.1", "integration tests run only on a local database");

const PASSWORD = "integration-test-only-Passw0rd";
const today = todayInIndia();
type Row = Record<string, string>;

describe("dashboard against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let day: (ago: number) => string;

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

  const get = async (path: string, bearer: string | null = token) => {
    const response = await fetch(`${app.url}/api/v1/dashboard${path}`, {
      headers: bearer === null ? {} : { Authorization: `Bearer ${bearer}` },
    });
    return { status: response.status, body: await response.json() };
  };
  const overview = async (query = "") => (await get(query)).body.data;

  it("needs a sign-in on every endpoint", async () => {
    for (const path of ["", "/transactions", "/upcoming"]) {
      assert.equal((await get(path, null)).status, 401, path);
      assert.equal((await get(path, "not-a-token")).status, 401, path);
    }
  });

  it("refuses unknown and incomplete filters", async () => {
    for (const query of [
      "?period=week",
      "?period=custom",
      "?period=custom&from=2026-02-02&to=2026-02-01",
      "?from=2026-01-01",
      "?period=custom&from=2026-02-30&to=2026-03-01",
      "?extra=1",
      "/transactions?limit=101",
      "/upcoming?page=0",
    ]) {
      assert.equal((await get(query)).status, 400, query);
    }
  });

  it("shows zeroes and empty lists for an empty database", async () => {
    const data = await overview();
    assert.deepEqual(data.expenses, { total: "0.00", today: "0.00", thisMonth: "0.00", byCategory: [] });
    assert.deepEqual(data.money, { received: "0.00", paidOut: "0.00", balance: "0.00", balanceByType: [] });
    assert.deepEqual(data.suppliers, { outstanding: "0.00", count: 0 });
    assert.deepEqual(data.wages, { unpaid: "0.00", workers: 0 });
    assert.equal(data.labour.total, "0.00");
    assert.equal(data.plots.total, 0);
    assert.equal(data.projects.total, 0);
    assert.deepEqual([data.progress.stages, data.progress.averagePercent], [0, null]);
    for (const path of ["/transactions", "/upcoming"]) {
      const { body } = await get(path);
      assert.deepEqual([body.data, body.meta.total], [[], 0]);
    }
  });

  describe("with records", () => {
    before(async () => {
      day = await seedDashboard(<T>(work: (client: pg.PoolClient) => Promise<T>) => withTransaction(work), today);
    });

    it("totals expenses by expense date, leaving out drafts and cancelled bills", async () => {
      const { expenses } = await overview();
      // A 1500 + B 10000 + D 2500 + E 1200 + F 600 + G 800; cancelled C (2000) and the draft (7000) are left out.
      assert.equal(expenses.total, "16600.00");
      assert.equal(expenses.today, "5200.00");
      const byCategory = Object.fromEntries(expenses.byCategory.map((c: Row) => [c.name, c.amount]));
      assert.deepEqual(byCategory, { Cement: "12300.00", Labour: "4300.00" });
    });

    it("separates money received, money paid and balances", async () => {
      const { money } = await overview();
      // received: 20000 + 5000; the cancelled 999, the transfer and the adjustment are not money received
      assert.equal(money.received, "25000.00");
      // paid: A 1500 + B 4000 + E 500 + F 600; G's cancelled 800 is left out
      assert.equal(money.paidOut, "6600.00");
      // openings 51000 + received 25000 - paid 6600 + adjustment 100
      assert.equal(money.balance, "69500.00");
      assert.deepEqual(money.balanceByType, [
        { type: "bank", amount: "63100.00" },
        { type: "cash", amount: "6400.00" },
      ]);
    });

    it("works out supplier outstanding without wages or cancelled payments", async () => {
      // B 10000 - 4000, D 2500, G 800 (its payment was cancelled); two suppliers
      assert.deepEqual((await overview()).suppliers, { outstanding: "9300.00", count: 2 });
    });

    it("works out unpaid wages and counts each labour cost once", async () => {
      const data = await overview();
      // E: mason 900 - 500, helper 300; F was paid as a whole day
      assert.deepEqual(data.wages, { unpaid: "700.00", workers: 2 });
      // attendance wages 1200 + 600, contractor labour item 2500
      assert.deepEqual(
        [data.labour.total, data.labour.wages, data.labour.contractorBills, data.labour.daysWorked],
        ["4300.00", "1800.00", "2500.00", "2.5"],
      );
      assert.deepEqual([data.labour.activeWorkers, data.labour.presentToday], [2, 2]);
    });

    it("counts plots, projects and stages", async () => {
      const data = await overview();
      assert.deepEqual(data.plots, { total: 3, active: 1, onHold: 1, completed: 1, cancelled: 0 });
      assert.deepEqual([data.projects.total, data.projects.inProgress, data.projects.cancelled], [3, 1, 1]);
      // 60, 0 and 100; the cancelled stage is left out
      assert.deepEqual([data.progress.stages, data.progress.averagePercent], [3, 53]);
    });

    it("applies date filters to period figures and not to balances or dues", async () => {
      const old = await overview(`?period=custom&from=${day(40)}&to=${day(40)}`);
      assert.equal(old.expenses.total, "10000.00");
      assert.deepEqual([old.money.received, old.money.paidOut], ["20000.00", "0.00"]);
      assert.deepEqual([old.money.balance, old.suppliers.outstanding, old.wages.unpaid], ["69500.00", "9300.00", "700.00"]);
      const now = await overview("?period=today");
      assert.deepEqual(now.period, { key: "today", from: today, to: today });
      assert.equal(now.expenses.total, "5200.00");
      assert.deepEqual([now.money.received, now.money.paidOut], ["5000.00", "6000.00"]);
      assert.equal(now.labour.total, "3700.00");
      const threeDaysAgo = await overview(`?period=custom&from=${day(3)}&to=${day(3)}`);
      // the labour day F (600) and bill G (800)
      assert.deepEqual([threeDaysAgo.expenses.total, threeDaysAgo.labour.daysWorked], ["1400.00", "1.0"]);
    });

    it("lists posted expenses and later payments, newest first, a page at a time", async () => {
      const { body } = await get("/transactions");
      // expenses A, B, D, E, F, G; later payments for B and for E's mason
      assert.equal(body.meta.total, 8);
      const rows = body.data as Row[];
      assert.deepEqual(rows.map((r) => r.date), rows.map((r) => r.date).sort().reverse());
      assert.ok(!rows.some((r) => ["2000.00", "7000.00"].includes(r.amount)));
      const supplierPayment = rows.find((r) => r.title === "Supplier payment");
      assert.deepEqual(
        [supplierPayment?.amount, supplierPayment?.party, supplierPayment?.account],
        ["4000.00", "Sri Murugan Traders", "Business bank"],
      );
      const wages = rows.find((r) => r.kind === "expense" && r.amount === "1200.00");
      assert.deepEqual([wages?.title, wages?.status, wages?.account], ["Labour wages", "part_paid", null]);
      const cash = rows.find((r) => r.amount === "1500.00");
      assert.deepEqual([cash?.title, cash?.status, cash?.account], ["Cement 53 grade", "paid", "Cash in hand"]);

      const pages = [];
      for (const page of [1, 2, 3]) pages.push(...(await get(`/transactions?limit=3&page=${page}`)).body.data);
      assert.deepEqual(pages.map((r: Row) => r.id), rows.map((r) => r.id));
      assert.equal((await get("/transactions?period=today")).body.meta.total, 5);
    });

    it("lists pending reminders and planned work, nearest first", async () => {
      const { body } = await get("/upcoming");
      assert.deepEqual(
        body.data.map((r: Row) => [r.kind, r.title, r.amount, r.overdue]),
        [
          ["work", "Foundation", null, true],
          ["payment", "Sri Murugan Traders", "1000.00", true],
          ["work", "Roof concrete", null, false],
        ],
      );
      assert.equal(body.meta.total, 3);
      assert.equal((await get("/upcoming?limit=2&page=2")).body.data.length, 1);
    });
  });

  it("starts the month and the financial year on the right day", () => {
    const from = (period: "month" | "year", on: string) => periodRange({ period }, on).from;
    assert.equal(from("month", "2026-12-18"), "2026-12-01");
    assert.equal(from("year", "2026-12-18"), "2026-04-01");
    assert.equal(from("year", "2026-03-31"), "2025-04-01");
    assert.equal(from("year", "2026-04-01"), "2026-04-01");
  });
});
