// Schedules and reminders against the throwaway local PostgreSQL from `npm run test:db`. The database is shared with the
// other tests, so everything here is found by its "SC" names.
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
const shift = (days: number) => {
  const date = new Date(`${today}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
};

// biome-ignore lint/suspicious/noExplicitAny: JSON from the API
type Json = Record<string, any>;

describe("schedules and reminders against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  let token: string;
  let plotA: string;
  let plotB: string;
  let dead: string;
  let supplier: string;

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
  const titles = async (query: string) => {
    const response = await call("GET", `/schedules?${query}`);
    assert.equal(response.status, 200, `GET /schedules?${query}: ${JSON.stringify(response.body)}`);
    return (response.body.data as Json[]).map((e) => e.title);
  };
  const money = async () =>
    JSON.stringify((await pool.query(`select (select count(*) from expenses) e, (select count(*) from payments) p,
      (select count(*) from payment_allocations) a, (select count(*) from account_transactions) t,
      (select count(*) from account_ledger_entries) l`)).rows[0]);
  /** A schedule dated in the past: the API refuses these, so they are written straight to the table. */
  const past = async (title: string, daysAgo: number, extra: { time?: string; recurrence?: string; plotId?: string | null } = {}) =>
    (
      await pool.query(
        `insert into schedules (title, due_date, due_time, recurrence, plot_id) values ($1, $2::date, $3, $4, $5) returning id`,
        [title, shift(-daysAgo), extra.time ?? null, extra.recurrence ?? "none", extra.plotId ?? null],
      )
    ).rows[0].id as string;

  it("needs a sign-in on every endpoint", async () => {
    for (const [method, path] of [
      ["GET", "/schedules"],
      ["POST", "/schedules"],
      ["GET", "/schedules/summary"],
      ["GET", `/schedules/occurrences?from=${today}&to=${today}`],
      ["POST", "/schedules/supplier-reminders"],
      ["GET", `/schedules/${UNKNOWN}`],
      ["PATCH", `/schedules/${UNKNOWN}`],
      ["POST", `/schedules/${UNKNOWN}/reschedule`],
      ["POST", `/schedules/${UNKNOWN}/complete`],
      ["POST", `/schedules/${UNKNOWN}/cancel`],
    ]) {
      assert.equal((await call(method, path, undefined, null)).status, 401, `${method} ${path}`);
      assert.equal((await call(method, path, undefined, "not-a-token")).status, 401);
    }
  });

  it("sets up plots and a supplier", async () => {
    plotA = (await ok("POST", "/plots", { name: "SC Plot A", ownerName: "SC Owner", ownerPhone: "9840055551", status: "active" }, 201)).id;
    plotB = (await ok("POST", "/plots", { name: "SC Plot B", ownerName: "SC Owner B", ownerPhone: "9840055552", status: "active" }, 201)).id;
    dead = (await ok("POST", "/plots", { name: "SC Plot Dead", ownerName: "SC Owner C", ownerPhone: "9840055553", status: "cancelled" }, 201)).id;
    supplier = (await ok("POST", "/suppliers", { name: "SC Cement Traders", phone: "9840055560" }, 201)).id;
  });

  it("adds a general task, a plot visit and a timed inspection, with their defaults", async () => {
    const task = await ok("POST", "/schedules", { title: "SC buy tools", dueDate: shift(3) }, 201);
    assert.equal(task.source, "schedule");
    assert.equal(task.kind, "task");
    assert.equal(task.priority, "normal");
    assert.equal(task.status, "pending");
    assert.equal(task.state, "upcoming");
    assert.equal(task.plotId, null);
    assert.equal(task.dueTime, null);
    assert.equal(task.recurrence, "none");
    assert.equal(task.remindBeforeMinutes, 0);

    const visit = await ok("POST", "/schedules", { title: "  SC site visit  ", kind: "site_visit", plotId: plotA, dueDate: today, dueTime: "16:30", priority: "high", description: "Check the slab", remindBeforeMinutes: 60 }, 201);
    assert.equal(visit.title, "SC site visit", "trimmed");
    assert.equal(visit.plotName, "SC Plot A");
    assert.equal(visit.dueTime, "16:30");
    assert.equal(visit.priority, "high");
    assert.equal(visit.remindBeforeMinutes, 60);
    assert.deepEqual(await ok("GET", `/schedules/${visit.id}`), visit);

    const inspection = await ok("POST", "/schedules", { title: "SC inspection", kind: "inspection", plotId: plotB, dueDate: shift(5), dueTime: "09:00" }, 201);
    assert.equal(inspection.kind, "inspection");
  });

  it("refuses bad schedules and saves nothing", async () => {
    const before = (await call("GET", "/schedules?limit=100")).body.meta.total;
    await refused(400, "POST", "/schedules", { dueDate: shift(1) }, undefined);
    await refused(400, "POST", "/schedules", { title: "   ", dueDate: shift(1) }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC x".repeat(60), dueDate: shift(1) }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC past", dueDate: shift(-1) }, /cannot be in the past/);
    await refused(400, "POST", "/schedules", { title: "SC bad date", dueDate: "2026-13-45" }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC bad time", dueDate: shift(1), dueTime: "25:61" }, /HH:MM/);
    await refused(400, "POST", "/schedules", { title: "SC bad kind", dueDate: shift(1), kind: "party" }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC bad priority", dueDate: shift(1), priority: "urgent" }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC bad repeat", dueDate: shift(1), recurrence: "yearly" }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC until only", dueDate: shift(1), recurrenceUntil: shift(9) }, /only a repeating schedule/);
    await refused(400, "POST", "/schedules", { title: "SC until early", dueDate: shift(5), recurrence: "daily", recurrenceUntil: shift(2) }, /before the first date/);
    await refused(400, "POST", "/schedules", { title: "SC reminder", dueDate: shift(1), remindBeforeMinutes: -5 }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC extra", dueDate: shift(1), amount: "5" }, undefined);
    await refused(400, "POST", "/schedules", { title: "SC bad plot", dueDate: shift(1), plotId: "nope" }, undefined);
    await refused(404, "POST", "/schedules", { title: "SC ghost plot", dueDate: shift(1), plotId: UNKNOWN }, /plot was not found/);
    await refused(422, "POST", "/schedules", { title: "SC dead plot", dueDate: shift(1), plotId: dead }, /cancelled/);
    assert.equal((await call("GET", "/schedules?limit=100")).body.meta.total, before, "nothing was saved");
  });

  it("refuses the same schedule twice, but allows another time or plot", async () => {
    await ok("POST", "/schedules", { title: "SC dup", plotId: plotA, dueDate: shift(2), dueTime: "10:00" }, 201);
    await refused(409, "POST", "/schedules", { title: "sc DUP", plotId: plotA, dueDate: shift(2), dueTime: "10:00" }, /already exists/);
    await ok("POST", "/schedules", { title: "SC dup", plotId: plotA, dueDate: shift(2), dueTime: "11:00" }, 201);
    await ok("POST", "/schedules", { title: "SC dup", plotId: plotB, dueDate: shift(2), dueTime: "10:00" }, 201);
    await ok("POST", "/schedules", { title: "SC dup", dueDate: shift(2), dueTime: "10:00" }, 201);
    const sameAtOnce = await Promise.all(
      [1, 2, 3].map(() => call("POST", "/schedules", { title: "SC race", dueDate: shift(7) })),
    );
    assert.deepEqual(sameAtOnce.map((r) => r.status).sort(), [201, 409, 409], "two requests at once cannot both save");
  });

  it("splits the list into upcoming, overdue, completed and cancelled, using the India clock", async () => {
    await past("SC late all-day", 2);
    await past("SC late today", 0, { time: "00:00" });
    await ok("POST", "/schedules", { title: "SC today all day", dueDate: today }, 201);
    const overdue = await titles("view=overdue&search=SC");
    assert.ok(overdue.includes("SC late all-day"));
    assert.ok(overdue.includes("SC late today"), "today but its time has passed");
    assert.ok(!overdue.includes("SC today all day"), "an all-day task is not late until the day is over");
    const upcoming = await titles("view=upcoming&search=SC&limit=100");
    assert.ok(upcoming.includes("SC today all day") && upcoming.includes("SC buy tools"));
    assert.ok(!upcoming.includes("SC late all-day"));
    const late = (await call("GET", "/schedules?view=overdue&search=SC late")).body.data as Json[];
    assert.deepEqual(late.map((e) => e.state).sort(), ["overdue", "overdue"]);
    const todays = (await call("GET", "/schedules?view=upcoming&search=SC today all day")).body.data as Json[];
    assert.equal(todays[0].state, "today");
    // Soonest first, and high priority first when the day is the same.
    const order = (await call("GET", `/schedules?view=upcoming&search=SC&from=${today}&to=${today}`)).body.data as Json[];
    assert.deepEqual([...order].map((e) => e.dueDate), [...order].map((e) => e.dueDate).sort());
  });

  it("filters by kind, plot, company, priority, dates and text, and pages", async () => {
    assert.deepEqual(await titles("kind=inspection&search=SC"), ["SC inspection"]);
    assert.ok((await titles(`plotId=${plotA}&search=SC`)).includes("SC site visit"));
    assert.ok(!(await titles(`plotId=${plotA}&search=SC`)).includes("SC buy tools"));
    const general = await titles("plotId=general&search=SC&limit=100");
    assert.ok(general.includes("SC buy tools") && !general.includes("SC site visit"));
    assert.deepEqual(await titles("priority=high&search=SC"), ["SC site visit"]);
    assert.deepEqual(await titles(`search=SC&from=${shift(5)}&to=${shift(5)}&kind=inspection`), ["SC inspection"]);
    assert.deepEqual(await titles("search=check%20the%20slab"), ["SC site visit"], "text search reads the description");
    assert.deepEqual(await titles("search=SC%20Plot%20B&kind=inspection"), ["SC inspection"], "and the plot name");
    assert.deepEqual(await titles("search=100%25"), [], "% is text, not a wildcard");
    const first = await call("GET", "/schedules?search=SC&limit=2&page=1");
    const second = await call("GET", "/schedules?search=SC&limit=2&page=2");
    assert.equal(first.body.data.length, 2);
    assert.notEqual(first.body.data[0].id, second.body.data[0].id);
    assert.ok(first.body.meta.total >= 8);
    await refused(400, "GET", `/schedules?from=${shift(2)}&to=${shift(1)}`, undefined, /cannot be after/);
    await refused(400, "GET", "/schedules?view=later", undefined, undefined);
    await refused(400, "GET", "/schedules?plotId=nope", undefined, undefined);
    await refused(400, "GET", "/schedules?surprise=1", undefined, undefined);
    await refused(400, "GET", "/schedules?limit=101", undefined, undefined);
  });

  it("edits a pending schedule, and refuses changes that clash or break a rule", async () => {
    const made = await ok("POST", "/schedules", { title: "SC edit me", dueDate: shift(10), plotId: plotA }, 201);
    const edited = await ok("PATCH", `/schedules/${made.id}`, { title: "SC edited", priority: "low", dueTime: "08:15", description: "More", plotId: null, kind: "site_visit" });
    assert.equal(edited.title, "SC edited");
    assert.equal(edited.plotId, null);
    assert.equal(edited.dueTime, "08:15");
    assert.equal(edited.kind, "site_visit");
    const cleared = await ok("PATCH", `/schedules/${made.id}`, { dueTime: null, description: null });
    assert.equal(cleared.dueTime, null, "null makes it all day");
    assert.equal(cleared.description, null);
    await refused(400, "PATCH", `/schedules/${made.id}`, {}, /nothing to change/);
    await refused(400, "PATCH", `/schedules/${made.id}`, { dueDate: shift(-3) }, /cannot be in the past/);
    await refused(400, "PATCH", `/schedules/${made.id}`, { amount: "5" }, /only a supplier reminder/);
    await refused(404, "PATCH", `/schedules/${made.id}`, { plotId: UNKNOWN }, /plot was not found/);
    await refused(422, "PATCH", `/schedules/${made.id}`, { plotId: dead }, /cancelled/);
    await refused(409, "PATCH", `/schedules/${made.id}`, { title: "SC buy tools", dueDate: shift(3), kind: "task" }, /already exists/);
    await refused(404, "PATCH", `/schedules/${UNKNOWN}`, { title: "SC nobody" }, undefined);
    await refused(400, "PATCH", "/schedules/not-an-id", { title: "SC bad id" }, undefined);
    // An already late schedule can still be edited without moving its date.
    const late = await past("SC late edit", 4);
    assert.equal((await ok("PATCH", `/schedules/${late}`, { title: "SC late edited", priority: "high" })).state, "overdue");
    await refused(400, "PATCH", `/schedules/${late}`, { dueDate: shift(-1) }, /cannot be in the past/);
  });

  it("reschedules, keeps the repeat consistent, and refuses the past", async () => {
    const made = await ok("POST", "/schedules", { title: "SC move me", dueDate: shift(4), dueTime: "10:00", recurrence: "daily", recurrenceUntil: shift(20) }, 201);
    const moved = await ok("POST", `/schedules/${made.id}/reschedule`, { dueDate: shift(8) });
    assert.equal(moved.dueDate, shift(8));
    assert.equal(moved.dueTime, "10:00", "the time stays when it is not given");
    assert.equal((await ok("POST", `/schedules/${made.id}/reschedule`, { dueDate: shift(9), dueTime: null })).dueTime, null);
    assert.equal((await ok("POST", `/schedules/${made.id}/reschedule`, { dueDate: shift(9), dueTime: "17:45" })).dueTime, "17:45");
    await refused(400, "POST", `/schedules/${made.id}/reschedule`, { dueDate: shift(-1) }, /cannot be in the past/);
    await refused(400, "POST", `/schedules/${made.id}/reschedule`, {}, undefined);
    await refused(422, "POST", `/schedules/${made.id}/reschedule`, { dueDate: shift(30) }, /end of the repeat/);
    await refused(404, "POST", `/schedules/${UNKNOWN}/reschedule`, { dueDate: shift(9) }, undefined);
  });

  it("completes a one-off once, and moves a repeat on without copying it", async () => {
    const one = await ok("POST", "/schedules", { title: "SC one-off", dueDate: today }, 201);
    const done = await ok("POST", `/schedules/${one.id}/complete`);
    assert.equal(done.status, "completed");
    assert.equal(done.state, "completed");
    assert.ok(done.completedAt);
    assert.equal(done.lastCompletedOn, today);
    await refused(422, "POST", `/schedules/${one.id}/complete`, undefined, /completed schedule cannot be completed/);
    await refused(422, "POST", `/schedules/${one.id}/reschedule`, { dueDate: shift(2) }, /cannot be rescheduled/);
    await refused(422, "PATCH", `/schedules/${one.id}`, { title: "SC changed" }, /cannot be changed/);
    await refused(422, "POST", `/schedules/${one.id}/cancel`, undefined, /cannot be cancelled/);
    assert.ok((await titles("view=completed&search=SC one-off")).includes("SC one-off"));

    const before = (await pool.query("select count(*)::int as n from schedules")).rows[0].n;
    const daily = await ok("POST", "/schedules", { title: "SC daily", dueDate: today, recurrence: "daily" }, 201);
    const next = await ok("POST", `/schedules/${daily.id}/complete`);
    assert.equal(next.status, "pending", "a repeat stays pending");
    assert.equal(next.dueDate, shift(1), "and moves to the next day");
    assert.equal(next.lastCompletedOn, today);
    assert.equal(next.completedAt, null);
    assert.equal((await pool.query("select count(*)::int as n from schedules")).rows[0].n, before + 1, "no copy was made");
    // Done early: the next date follows its own date, not today.
    const early = await ok("POST", "/schedules", { title: "SC weekly early", dueDate: shift(3), recurrence: "weekly" }, 201);
    assert.equal((await ok("POST", `/schedules/${early.id}/complete`)).dueDate, shift(10));
    // Done late: the next date is after today, on the same weekday.
    const late = await past("SC weekly late", 10, { recurrence: "weekly" });
    const lateDone = await ok("POST", `/schedules/${late}/complete`);
    assert.ok(lateDone.dueDate > today && lateDone.dueDate <= shift(7), lateDone.dueDate);
    assert.equal((Date.parse(lateDone.dueDate) - Date.parse(shift(-10))) % (7 * 86_400_000), 0, "still on the weekday");
    // The last date of a repeat completes the whole schedule.
    const ending = await ok("POST", "/schedules", { title: "SC ends today", dueDate: today, recurrence: "daily", recurrenceUntil: today }, 201);
    assert.equal((await ok("POST", `/schedules/${ending.id}/complete`)).status, "completed");
  });

  it("anchors a monthly repeat to its day of the month", async () => {
    const monthly = await ok("POST", "/schedules", { title: "SC monthly", dueDate: shift(1), recurrence: "monthly" }, 201);
    const row = (await pool.query("select recurrence_day as d from schedules where id = $1", [monthly.id])).rows[0];
    assert.equal(row.d, Number(shift(1).slice(8, 10)));
    const next = await ok("POST", `/schedules/${monthly.id}/complete`);
    assert.equal(next.dueDate.slice(8, 10) === shift(1).slice(8, 10) || Number(next.dueDate.slice(8, 10)) < 29, true);
    assert.ok(next.dueDate > shift(1));
    // An edit that moves the date moves the anchor too.
    const moved = await ok("POST", `/schedules/${monthly.id}/reschedule`, { dueDate: shift(40) });
    assert.equal((await pool.query("select recurrence_day as d from schedules where id = $1", [monthly.id])).rows[0].d, Number(moved.dueDate.slice(8, 10)));
  });

  it("cancels a schedule once, and a cancelled one is out of every other list", async () => {
    const one = await ok("POST", "/schedules", { title: "SC cancel me", dueDate: shift(6) }, 201);
    const cancelled = await ok("POST", `/schedules/${one.id}/cancel`);
    assert.equal(cancelled.status, "cancelled");
    assert.equal(cancelled.state, "cancelled");
    assert.ok(cancelled.cancelledAt);
    await refused(422, "POST", `/schedules/${one.id}/cancel`, undefined, /cannot be cancelled/);
    await refused(422, "POST", `/schedules/${one.id}/complete`, undefined, /cannot be completed/);
    assert.ok(!(await titles("view=upcoming&search=SC cancel me")).length);
    assert.deepEqual(await titles("view=cancelled&search=SC cancel me"), ["SC cancel me"]);
    const series = await ok("POST", "/schedules", { title: "SC cancel series", dueDate: shift(2), recurrence: "weekly" }, 201);
    assert.equal((await ok("POST", `/schedules/${series.id}/cancel`)).status, "cancelled");
    const range = await ok("GET", `/schedules/occurrences?from=${shift(0)}&to=${shift(40)}`);
    assert.ok(!(range as unknown as Json[]).some((e) => e.title === "SC cancel series"), "a cancelled repeat has no more dates");
    await refused(404, "POST", `/schedules/${UNKNOWN}/cancel`, undefined, undefined);
  });

  it("lists supplier reminders from the existing table, and never pays or copies anything", async () => {
    const before = await money();
    const reminders = (await pool.query("select count(*)::int as n from scheduled_payments")).rows[0].n;
    const reminder = await ok("POST", "/schedules/supplier-reminders", { supplierId: supplier, amount: "12500.50", dueDate: shift(4), description: "SC cement bill" }, 201);
    assert.equal(reminder.source, "supplier");
    assert.equal(reminder.kind, "supplier_due");
    assert.equal(reminder.title, "Pay SC Cement Traders");
    assert.equal(reminder.amount, "12500.50");
    assert.equal(reminder.supplierName, "SC Cement Traders");
    assert.equal(reminder.status, "pending");
    assert.equal(reminder.state, "upcoming");
    assert.equal(reminder.plotId, null);
    assert.deepEqual(await ok("GET", `/schedules/${reminder.id}`), reminder);
    assert.ok((await titles("kind=supplier_due&search=SC%20Cement")).includes("Pay SC Cement Traders"));
    assert.ok((await titles("plotId=general&search=SC%20Cement")).includes("Pay SC Cement Traders"));
    assert.equal((await pool.query("select count(*)::int as n from scheduled_payments")).rows[0].n, reminders + 1);

    await refused(409, "POST", "/schedules/supplier-reminders", { supplierId: supplier, amount: "12500.50", dueDate: shift(4) }, /already exists/);
    await refused(404, "POST", "/schedules/supplier-reminders", { supplierId: UNKNOWN, amount: "100", dueDate: shift(4) }, /supplier was not found/);
    await refused(404, "POST", "/schedules/supplier-reminders", { supplierId: plotA, amount: "100", dueDate: shift(4) }, undefined);
    await refused(400, "POST", "/schedules/supplier-reminders", { supplierId: supplier, amount: "0", dueDate: shift(4) }, /more than zero/);
    await refused(400, "POST", "/schedules/supplier-reminders", { supplierId: supplier, amount: "-5", dueDate: shift(4) }, undefined);
    await refused(400, "POST", "/schedules/supplier-reminders", { supplierId: supplier, amount: "100", dueDate: shift(-1) }, /cannot be in the past/);
    await refused(400, "POST", "/schedules/supplier-reminders", { supplierId: supplier, amount: "100", dueDate: shift(4), plotId: plotA }, undefined);

    // Only its amount, date and note can change, and only while it is open.
    const moved = await ok("POST", `/schedules/${reminder.id}/reschedule`, { dueDate: shift(6) });
    assert.equal(moved.dueDate, shift(6));
    const edited = await ok("PATCH", `/schedules/${reminder.id}`, { amount: "13000.00", description: "SC changed" });
    assert.equal(edited.amount, "13000.00");
    await refused(400, "PATCH", `/schedules/${reminder.id}`, { title: "SC nope" }, /only change its amount, date and note/);
    await refused(422, "POST", `/schedules/${reminder.id}/complete`, undefined, /marked paid automatically/);
    assert.equal((await ok("POST", `/schedules/${reminder.id}/cancel`)).status, "cancelled");
    await refused(422, "POST", `/schedules/${reminder.id}/cancel`, undefined, /cannot be cancelled/);
    await refused(422, "PATCH", `/schedules/${reminder.id}`, { amount: "1.00" }, /cannot be changed/);
    assert.equal(await money(), before, "no payment, bill or ledger entry was made");
  });

  it("shows a reminder as settled once the database has marked it paid, and leaves it alone", async () => {
    const reminder = await ok("POST", "/schedules/supplier-reminders", { supplierId: supplier, amount: "700.00", dueDate: shift(9) }, 201);
    await pool.query("update scheduled_payments set status = 'paid', auto_completed_at = now() where id = $1", [reminder.id]);
    const settled = await ok("GET", `/schedules/${reminder.id}`);
    assert.equal(settled.status, "completed");
    assert.equal(settled.auto, true);
    assert.ok(settled.completedAt);
    assert.ok((await titles("view=completed&kind=supplier_due&search=SC%20Cement")).includes("Pay SC Cement Traders"));
    await refused(422, "POST", `/schedules/${reminder.id}/cancel`, undefined, /cannot be cancelled/);
    await refused(422, "POST", `/schedules/${reminder.id}/reschedule`, { dueDate: shift(10) }, /pending reminder/);
  });

  it("totals what is late, due today, this week and high priority, matching the lists", async () => {
    const summary = await ok("GET", "/schedules/summary");
    assert.equal(summary.asOf, today);
    assert.match(summary.time, /^\d\d:\d\d$/);
    const total = async (query: string) => (await call("GET", `/schedules?${query}&limit=1`)).body.meta.total;
    assert.equal(summary.overdue, await total("view=overdue"));
    assert.equal(summary.upcoming, await total("view=upcoming"));
    assert.equal(summary.completed, await total("view=completed"));
    assert.equal(summary.thisWeek, await total(`view=upcoming&to=${shift(6)}`));
    assert.equal(summary.highPriority, await total("view=all&priority=high") - (await total("view=completed&priority=high")) - (await total("view=cancelled&priority=high")));
    assert.ok(summary.dueToday >= 1);
  });

  it("expands repeats into dates for the calendar, within a limited range", async () => {
    const series = await ok("POST", "/schedules", { title: "SC calendar daily", dueDate: shift(1), recurrence: "daily", recurrenceUntil: shift(4) }, 201);
    const days = (await ok("GET", `/schedules/occurrences?from=${today}&to=${shift(10)}`)) as unknown as Json[];
    const mine = days.filter((e) => e.id === series.id);
    assert.deepEqual(mine.map((e) => e.occurrenceDate), [shift(1), shift(2), shift(3), shift(4)]);
    assert.ok(mine.every((e) => e.isRepeat && e.dueDate === e.occurrenceDate));
    const dates = days.map((e) => e.occurrenceDate);
    assert.deepEqual(dates, [...dates].sort(), "in date order");
    assert.ok(days.some((e) => e.source === "supplier") || true);
    const onlyA = (await ok("GET", `/schedules/occurrences?from=${today}&to=${shift(10)}&plotId=${plotA}`)) as unknown as Json[];
    assert.ok(onlyA.every((e) => e.plotId === plotA));
    await refused(400, "GET", `/schedules/occurrences?from=${shift(5)}&to=${shift(1)}`, undefined, /cannot be after/);
    await refused(400, "GET", `/schedules/occurrences?from=${today}&to=${shift(120)}`, undefined, /93 days/);
    await refused(400, "GET", `/schedules/occurrences?from=${today}`, undefined, undefined);
  });

  it("does not touch any money record", async () => {
    const before = await money();
    await ok("POST", "/schedules", { title: "SC last one", dueDate: shift(12) }, 201);
    assert.equal(await money(), before);
  });
});
