// Plots and projects against the throwaway local PostgreSQL from `npm run test:db`, with every database rule on.
// The database is shared with the other tests, so everything here is found by its "PT" names.
import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";

import bcrypt from "bcrypt";

import { pool } from "../../src/config/database.js";
import { withTransaction } from "../../src/database/transaction.js";
import { AuthRepository } from "../../src/repositories/auth.repository.js";
import { todayInIndia } from "../../src/utils/dates.js";
import { start, testAuth } from "../helpers.js";

assert.ok(new URL(process.env.DATABASE_URL ?? "").hostname === "127.0.0.1", "integration tests run only on a local database");

const PASSWORD = "integration-test-only-Passw0rd";
const UNKNOWN = "00000000-0000-4000-8000-000000000000";

describe("plots and projects against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;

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
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, body: await response.json() };
  };
  const plot = (name: string, extra: object = {}) => ({
    name,
    ownerName: "PT Kumar",
    ownerPhone: "98400 00001",
    location: "Anna Nagar",
    ...extra,
  });
  const create = async (name: string, extra: object = {}) => {
    const response = await call("POST", "/plots", plot(name, extra));
    assert.equal(response.status, 201, JSON.stringify(response.body));
    return response.body.data;
  };

  let first: { id: string; owner: { id: string } };

  it("needs a sign-in on every endpoint", async () => {
    for (const [method, path] of [
      ["GET", "/plots"],
      ["POST", "/plots"],
      ["GET", "/plots/owners"],
      ["GET", `/plots/${UNKNOWN}`],
      ["PATCH", `/plots/${UNKNOWN}`],
      ["GET", "/projects"],
      ["POST", "/projects"],
      ["GET", `/projects/${UNKNOWN}`],
      ["PATCH", `/projects/${UNKNOWN}`],
      ["POST", `/projects/${UNKNOWN}/stages`],
      ["PATCH", `/projects/${UNKNOWN}/stages/${UNKNOWN}`],
    ] as const) {
      assert.equal((await call(method, path, undefined, null)).status, 401, `${method} ${path}`);
    }
  });

  it("creates a plot with its owner and keeps it in the database", async () => {
    first = await create("PT Plot A", {
      areaValue: "2400",
      areaUnit: "sq ft",
      constructionBudget: "500000",
      finalEstimate: "540000.50",
      notes: "Corner plot",
    });
    const detail = (await call("GET", `/plots/${first.id}`)).body.data;
    assert.deepEqual(
      [detail.name, detail.status, detail.constructionBudget, detail.finalEstimate, detail.areaValue, detail.spent],
      ["PT Plot A", "active", "500000.00", "540000.50", "2400.000", "0.00"],
    );
    assert.deepEqual([detail.owner.name, detail.owner.phone], ["PT Kumar", "9840000001"]);
    assert.deepEqual([detail.budgetLeft, detail.budgetUsedPercent, detail.project], ["500000.00", 0, null]);
    assert.ok(!("purchaseAmount" in detail));
    const row = (await pool.query("select plot_code, purchase_amount from plots where id = $1", [first.id])).rows[0];
    assert.deepEqual([row.plot_code, row.purchase_amount], ["PT Plot A", "0.00"]);
  });

  it("reuses an owner with the same name and number", async () => {
    const second = await create("PT Plot B", { ownerName: "pt kumar", ownerPhone: "9840000001", status: "on_hold" });
    assert.equal(second.owner.id, first.owner.id);
    assert.equal((await pool.query("select count(*)::int as n from customers where full_name ilike 'pt kumar'")).rows[0].n, 1);
    const owners = (await call("GET", "/plots/owners?search=PT%20Kum")).body.data;
    assert.deepEqual([owners.length, owners[0].plots], [1, 2]);
  });

  it("refuses a second plot of the same name, in any case, even when sent together", async () => {
    assert.equal((await call("POST", "/plots", plot("pt plot a"))).body.error.code, "DUPLICATE");
    const together = await Promise.all([1, 2].map(() => call("POST", "/plots", plot("PT Plot Twice"))));
    assert.deepEqual(together.map((r) => r.status).sort(), [201, 409]);
  });

  it("explains missing and malformed input", async () => {
    for (const body of [
      {},
      plot("  "),
      plot("PT X", { ownerName: "" }),
      plot("PT X", { ownerPhone: "12" }),
      plot("PT X", { constructionBudget: "-1" }),
      plot("PT X", { constructionBudget: 100 }),
      plot("PT X", { finalEstimate: "1.234" }),
      plot("PT X", { areaValue: "0", areaUnit: "cent" }),
      plot("PT X", { areaValue: "10" }),
      plot("PT X", { status: "sold" }),
      plot("PT X", { purchaseAmount: "1" }),
    ]) {
      const response = await call("POST", "/plots", body);
      assert.equal(response.status, 400, JSON.stringify(body));
    }
    assert.equal((await call("PATCH", `/plots/${first.id}`, {})).status, 400);
    assert.equal((await call("GET", "/plots/not-an-id")).status, 400);
    assert.equal((await call("GET", `/plots/${UNKNOWN}`)).status, 404);
    assert.equal((await call("PATCH", `/plots/${UNKNOWN}`, { name: "PT Y" })).status, 404);
  });

  it("edits only what is sent, clears what is null and can cancel", async () => {
    const changed = await call("PATCH", `/plots/${first.id}`, {
      location: "KK Nagar",
      finalEstimate: null,
      constructionBudget: null,
      status: "completed",
    });
    assert.equal(changed.status, 200, JSON.stringify(changed.body));
    const data = changed.body.data;
    assert.deepEqual(
      [data.name, data.location, data.notes, data.status, data.finalEstimate, data.constructionBudget, data.budgetLeft],
      ["PT Plot A", "KK Nagar", "Corner plot", "completed", null, "0.00", null],
    );
    assert.equal((await call("PATCH", `/plots/${first.id}`, { name: "PT Plot B" })).status, 409);
    await call("PATCH", `/plots/${first.id}`, { status: "active", constructionBudget: "1000" });
  });

  it("does not change another plot's owner when one plot's owner changes", async () => {
    const changed = (await call("PATCH", `/plots/${first.id}`, { ownerName: "PT Lakshmi", ownerPhone: "9840000002" })).body
      .data;
    assert.notEqual(changed.owner.id, first.owner.id);
    assert.equal((await call("GET", "/plots/owners?search=PT%20Kumar")).body.data[0].name, "PT Kumar");
    // Now the only plot of this owner, so a correction stays on the same record.
    const corrected = (await call("PATCH", `/plots/${first.id}`, { ownerName: "PT Lakshmi R" })).body.data;
    assert.equal(corrected.owner.id, changed.owner.id);
  });

  it("shows spending from posted expenses only, against the budget", async () => {
    await withTransaction(async (c) => {
      const category = (await c.query("select id from expense_categories where category_type = 'material' limit 1")).rows[0].id;
      const party = (await c.query("insert into parties (party_code, party_name) values ('PT-S','PT Traders') returning id")).rows[0].id;
      await c.query("insert into party_role_assignments (party_id, role) values ($1,'supplier')", [party]);
      for (const [number, amount, post] of [["PT-1", 1500, true], ["PT-2", 900, false]] as const) {
        const expense = (
          await c.query(
            "insert into expenses (expense_number, plot_id, party_id, expense_date, total_amount, payment_terms) values ($1,$2,$3,$4,$5,'pay_later') returning id",
            [number, first.id, party, todayInIndia(), amount],
          )
        ).rows[0].id;
        await c.query(
          "insert into expense_items (expense_id, category_id, item_description, quantity, unit_price) values ($1,$2,'Cement',1,$3)",
          [expense, category, amount],
        );
        if (post) await c.query("update expenses set status='posted', posted_at=now() where id=$1", [expense]);
      }
    });
    const detail = (await call("GET", `/plots/${first.id}`)).body.data;
    assert.deepEqual([detail.spent, detail.budgetLeft, detail.budgetUsedPercent], ["1500.00", "-500.00", 150]);
    assert.deepEqual(detail.spendingByCategory.map((c: { amount: string }) => c.amount), ["1500.00"]);
  });

  let project: { id: string; stages: { id: string }[] };

  it("links one project to a plot", async () => {
    for (const [body, status] of [
      [{ plotId: UNKNOWN, name: "PT House" }, 400],
      [{ plotId: first.id }, 400],
      [{ plotId: first.id, name: "PT House", startDate: "2026-02-01", expectedCompletionDate: "2026-01-01" }, 400],
      [{ plotId: first.id, name: "PT House", actualCompletionDate: "2026-01-01" }, 400],
    ] as const) {
      assert.equal((await call("POST", "/projects", body)).status, status, JSON.stringify(body));
    }
    const created = await call("POST", "/projects", { plotId: first.id, name: "PT House", startDate: "2026-02-01" });
    assert.equal(created.status, 201, JSON.stringify(created.body));
    project = created.body.data;
    const again = await call("POST", "/projects", { plotId: first.id, name: "PT Second" });
    assert.deepEqual([again.status, again.body.error.code], [409, "DUPLICATE"]);
    const detail = (await call("GET", `/plots/${first.id}`)).body.data;
    assert.deepEqual([detail.project.name, detail.project.status, detail.projectStatus], ["PT House", "not_started", "not_started"]);
    const cancelled = await create("PT Plot Cancelled", { status: "cancelled" });
    assert.equal((await call("POST", "/projects", { plotId: cancelled.id, name: "PT No" })).status, 422);
  });

  it("averages the stages into project progress, leaving out cancelled ones", async () => {
    const stages = `/projects/${project.id}/stages`;
    assert.equal((await call("POST", stages, { title: "PT Bad", progressPercent: 101 })).status, 400);
    assert.equal((await call("POST", stages, { title: "PT Bad", plannedStartDate: "2026-02-02", plannedEndDate: "2026-02-01" })).status, 400);
    await call("POST", stages, { title: "PT Foundation", status: "in_progress", progressPercent: 30 });
    const two = (await call("POST", stages, { title: "PT Walls", status: "completed", progressPercent: 10 })).body.data;
    assert.equal(two.progressPercent, 65, "a completed stage counts as 100");
    const walls = two.stages.find((s: { title: string }) => s.title === "PT Walls");
    const dropped = (await call("PATCH", `${stages}/${walls.id}`, { status: "cancelled" })).body.data;
    assert.equal(dropped.progressPercent, 30);
    assert.equal((await call("PATCH", `${stages}/${UNKNOWN}`, { title: "PT" })).status, 404);
    assert.equal((await call("PATCH", `/projects/${UNKNOWN}/stages/${walls.id}`, { title: "PT" })).status, 404);
  });

  it("completes and reopens a project", async () => {
    const done = (await call("PATCH", `/projects/${project.id}`, { status: "completed" })).body.data;
    assert.equal(done.actualCompletionDate, todayInIndia());
    const reopened = (await call("PATCH", `/projects/${project.id}`, { status: "in_progress" })).body.data;
    assert.deepEqual([reopened.status, reopened.actualCompletionDate, reopened.startDate], ["in_progress", null, "2026-02-01"]);
    assert.equal((await call("PATCH", `/projects/${project.id}`, { expectedCompletionDate: "2026-01-01" })).status, 400);
    assert.equal((await call("PATCH", `/projects/${UNKNOWN}`, { name: "PT" })).status, 404);
  });

  it("searches, filters and pages the lists", async () => {
    const names = async (query: string) => (await call("GET", `/plots?${query}`)).body.data.map((p: { name: string }) => p.name);
    assert.deepEqual(await names("search=pt%20plot"), ["PT Plot A", "PT Plot B", "PT Plot Cancelled", "PT Plot Twice"]);
    assert.deepEqual(await names("search=Lakshmi"), ["PT Plot A"]);
    assert.deepEqual(await names("search=PT%20Plot&status=on_hold"), ["PT Plot B"]);
    assert.deepEqual(await names("search=PT%20Plot&project=in_progress"), ["PT Plot A"]);
    assert.equal((await names("search=PT%20Plot&project=none")).length, 3);
    assert.deepEqual(await names("search=%25"), [], "a % is searched for as itself");
    const page = (await call("GET", "/plots?search=PT%20Plot&limit=3&page=2")).body;
    assert.deepEqual([page.data.length, page.meta.total, page.meta.page], [1, 4, 2]);
    assert.ok(page.meta.active >= 1);
    for (const query of ["status=sold", "project=maybe", "limit=101", "extra=1"]) {
      assert.equal((await call("GET", `/plots?${query}`)).status, 400, query);
    }
    const projects = (await call("GET", `/projects?search=PT&status=in_progress&plotId=${first.id}`)).body;
    assert.deepEqual([projects.data[0].name, projects.data[0].plotName, projects.meta.total], ["PT House", "PT Plot A", 1]);
    assert.equal((await call("GET", `/projects/${project.id}`)).body.data.stages.length, 2);
  });
});
