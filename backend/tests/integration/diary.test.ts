// The construction diary against the throwaway local PostgreSQL from `npm run test:db`. The database is shared with
// the other tests, so everything here is found by its "DY" names.
import assert from "node:assert/strict";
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
const daysAhead = (days: number) => daysAgo(-days);

// biome-ignore lint/suspicious/noExplicitAny: JSON from the API
type Json = Record<string, any>;

describe("construction diary against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let plotA: string;
  let plotB: string;
  let dead: string;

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
  };
  const ids = async (query: string) => ((await call("GET", `/diary?${query}`)).body.data as Json[]).map((e) => e.title);

  it("needs a sign-in on every endpoint", async () => {
    for (const [method, path] of [
      ["GET", "/diary"],
      ["POST", "/diary"],
      ["GET", `/diary/${UNKNOWN}`],
      ["PATCH", `/diary/${UNKNOWN}`],
      ["DELETE", `/diary/${UNKNOWN}`],
    ]) {
      assert.equal((await call(method, path, undefined, null)).status, 401, `${method} ${path}`);
      assert.equal((await call(method, path, undefined, "not-a-token")).status, 401);
    }
  });

  it("sets up plots", async () => {
    plotA = (await ok("POST", "/plots", { name: "DY Plot A", ownerName: "DY Owner", ownerPhone: "9840044441", status: "active" }, 201)).id;
    plotB = (await ok("POST", "/plots", { name: "DY Plot B", ownerName: "DY Owner B", ownerPhone: "9840044442", status: "active" }, 201)).id;
    dead = (await ok("POST", "/plots", { name: "DY Plot Dead", ownerName: "DY Owner C", ownerPhone: "9840044443", status: "cancelled" }, 201)).id;
  });

  it("adds an entry for a plot and day, and reads it back", async () => {
    const made = await ok("POST", "/diary", {
      plotId: plotA,
      date: daysAgo(2),
      title: "DY foundation",
      workCompleted: "Footing concrete poured",
      issues: "Rain in the afternoon",
      nextDayPlan: "Curing",
      notes: "  Supervisor present  ",
    }, 201);
    assert.equal(made.plotId, plotA);
    assert.equal(made.plotName, "DY Plot A");
    assert.equal(made.date, daysAgo(2));
    assert.equal(made.title, "DY foundation");
    assert.equal(made.notes, "Supervisor present", "text is trimmed");
    assert.ok(made.createdAt && made.updatedAt);
    assert.deepEqual(await ok("GET", `/diary/${made.id}`), made);
  });

  it("accepts any one written field, and today's date", async () => {
    const onlyNotes = await ok("POST", "/diary", { plotId: plotA, date: today, notes: "DY only notes" }, 201);
    assert.equal(onlyNotes.title, null);
    assert.equal(onlyNotes.workCompleted, null);
    const emptyStrings = await ok("POST", "/diary", { plotId: plotA, date: today, title: "DY title only", issues: "" }, 201);
    assert.equal(emptyStrings.issues, null, "an empty text is stored as nothing");
  });

  it("refuses bad entries and saves nothing", async () => {
    const before = (await call("GET", "/diary?limit=100")).body.meta.total;
    await refused(400, "POST", "/diary", { plotId: plotA, date: daysAgo(1) }, /Write something/);
    await refused(400, "POST", "/diary", { plotId: plotA, date: daysAgo(1), title: "   ", notes: "" }, /Write something/);
    await refused(400, "POST", "/diary", { plotId: plotA, date: daysAhead(1), title: "DY tomorrow" }, /cannot be in the future/);
    await refused(400, "POST", "/diary", { plotId: plotA, date: "2026-13-40", title: "DY bad date" }, undefined);
    await refused(400, "POST", "/diary", { plotId: plotA, title: "DY no date" }, undefined);
    await refused(400, "POST", "/diary", { date: today, title: "DY no plot" }, undefined);
    await refused(400, "POST", "/diary", { plotId: "nope", date: today, title: "DY bad plot" }, undefined);
    await refused(400, "POST", "/diary", { plotId: plotA, date: today, title: "x".repeat(151) }, undefined);
    await refused(400, "POST", "/diary", { plotId: plotA, date: today, notes: "x".repeat(3001) }, undefined);
    await refused(400, "POST", "/diary", { plotId: plotA, date: today, title: "DY extra", amount: "5" }, undefined);
    await refused(404, "POST", "/diary", { plotId: UNKNOWN, date: today, title: "DY ghost plot" }, /plot was not found/);
    await refused(422, "POST", "/diary", { plotId: dead, date: today, title: "DY dead plot" }, /cancelled/);
    assert.equal((await call("GET", "/diary?limit=100")).body.meta.total, before, "nothing was saved");
  });

  it("edits an entry: some fields, a cleared field, and the date, but never the plot", async () => {
    const made = await ok("POST", "/diary", { plotId: plotA, date: daysAgo(3), title: "DY edit me", workCompleted: "Bricks", notes: "n" }, 201);
    const edited = await ok("PATCH", `/diary/${made.id}`, { title: "DY edited", workCompleted: null, date: daysAgo(4) });
    assert.equal(edited.title, "DY edited");
    assert.equal(edited.workCompleted, null, "null clears a field");
    assert.equal(edited.notes, "n", "left out keeps the value");
    assert.equal(edited.date, daysAgo(4));
    assert.equal(edited.plotId, plotA);
    assert.ok(new Date(edited.updatedAt) >= new Date(made.updatedAt));
    await refused(400, "PATCH", `/diary/${made.id}`, { plotId: plotB }, undefined);
    await refused(400, "PATCH", `/diary/${made.id}`, {}, /nothing to change/);
    await refused(400, "PATCH", `/diary/${made.id}`, { date: daysAhead(2) }, /cannot be in the future/);
    await refused(422, "PATCH", `/diary/${made.id}`, { title: "", notes: "" }, undefined);
    const emptied = await call("PATCH", `/diary/${made.id}`, { title: null, notes: null });
    assert.equal(emptied.status, 422, "an entry cannot be emptied out");
    assert.match(JSON.stringify(emptied.body.error), /Write something/);
    assert.equal((await ok("GET", `/diary/${made.id}`)).title, "DY edited", "the refused edit changed nothing");
    await refused(404, "PATCH", `/diary/${UNKNOWN}`, { title: "DY nobody" }, undefined);
    await refused(400, "PATCH", "/diary/not-an-id", { title: "DY bad id" }, undefined);
  });

  it("deletes an entry for good, once", async () => {
    const made = await ok("POST", "/diary", { plotId: plotB, date: daysAgo(1), title: "DY delete me" }, 201);
    assert.deepEqual(await ok("DELETE", `/diary/${made.id}`), { id: made.id, deleted: true });
    await refused(404, "GET", `/diary/${made.id}`, undefined, /was not found/);
    await refused(404, "DELETE", `/diary/${made.id}`, undefined, undefined);
    assert.equal((await pool.query("select count(*)::int as n from daily_notes where id = $1", [made.id])).rows[0].n, 0);
  });

  it("lists newest first and filters by plot, dates, today, this month and text", async () => {
    await ok("POST", "/diary", { plotId: plotB, date: daysAgo(10), title: "DY B ten days ago", workCompleted: "Plastering started" }, 201);
    await ok("POST", "/diary", { plotId: plotB, date: daysAgo(1), title: "DY B yesterday", issues: "Cement short" }, 201);
    const all = (await ids("search=DY&limit=100")) as string[];
    assert.ok(all.length >= 6);
    // Newest first: today's entries before older ones.
    const dates = ((await call("GET", "/diary?search=DY&limit=100")).body.data as Json[]).map((e) => e.date);
    assert.deepEqual(dates, [...dates].sort().reverse());

    assert.deepEqual((await ids(`plotId=${plotB}`)).sort(), ["DY B ten days ago", "DY B yesterday"].sort());
    assert.deepEqual(await ids(`plotId=${plotB}&from=${daysAgo(5)}`), ["DY B yesterday"]);
    assert.deepEqual(await ids(`plotId=${plotB}&to=${daysAgo(5)}`), ["DY B ten days ago"]);
    assert.deepEqual(await ids(`plotId=${plotB}&from=${daysAgo(10)}&to=${daysAgo(10)}`), ["DY B ten days ago"], "both ends included");
    assert.deepEqual(await ids(`plotId=${plotB}&from=${daysAgo(3)}&to=${daysAgo(2)}`), []);
    // Today and this month, as the app asks for them.
    const todays = await ids(`search=DY&from=${today}&to=${today}`);
    assert.ok(todays.includes("DY title only") && !todays.includes("DY B yesterday"));
    const month = await ids(`search=DY&from=${today.slice(0, 8)}01&to=${today}`);
    assert.ok(month.includes("DY title only"));
    // Text search covers every written field, and is not case sensitive.
    assert.deepEqual(await ids("search=plastering"), ["DY B ten days ago"]);
    assert.deepEqual(await ids("search=CEMENT%20SHORT"), ["DY B yesterday"]);
    assert.deepEqual(await ids("search=100%25"), [], "% is text, not a wildcard");
    await refused(400, "GET", `/diary?from=${daysAgo(1)}&to=${daysAgo(5)}`, undefined, /cannot be after/);
    await refused(400, "GET", "/diary?plotId=nope", undefined, undefined);
    await refused(400, "GET", "/diary?from=yesterday", undefined, undefined);
    await refused(400, "GET", "/diary?surprise=1", undefined, undefined);
  });

  it("pages the list and reports the total", async () => {
    const first = await call("GET", `/diary?search=DY&limit=2&page=1`);
    const second = await call("GET", `/diary?search=DY&limit=2&page=2`);
    assert.equal(first.body.data.length, 2);
    assert.equal(first.body.meta.limit, 2);
    assert.ok(first.body.meta.total >= 6);
    assert.notEqual(first.body.data[0].id, second.body.data[0].id);
    assert.equal((await call("GET", "/diary?limit=101")).status, 400);
  });

  it("keeps entries when a plot is cancelled, and reads them for a cancelled plot", async () => {
    const made = await ok("POST", "/diary", { plotId: plotB, date: today, title: "DY before cancel" }, 201);
    await ok("PATCH", `/plots/${plotB}`, { status: "cancelled" });
    assert.equal((await ok("GET", `/diary/${made.id}`)).plotStatus, "cancelled");
    assert.ok((await ids(`plotId=${plotB}`)).includes("DY before cancel"));
    // An old entry can still be corrected, but a new one cannot be added.
    assert.equal((await ok("PATCH", `/diary/${made.id}`, { notes: "DY corrected" })).notes, "DY corrected");
    await refused(422, "POST", "/diary", { plotId: plotB, date: today, title: "DY after cancel" }, /cancelled/);
  });

  it("does not touch any money or labour record", async () => {
    const summary = await ok("GET", "/expenses/summary");
    assert.ok(summary);
    const money = await pool.query("select count(*)::int as n from expenses where description ilike '%DY%'");
    assert.equal(money.rows[0].n, 0);
  });
});
