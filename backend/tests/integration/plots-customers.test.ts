// Customers and their plots against the throwaway local PostgreSQL from `npm run test:db`, with every database rule on.
// The database is shared with the other tests, so everything here is found by its "CU" names.
import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";

import bcrypt from "bcrypt";

import { pool } from "../../src/config/database.js";
import { AuthRepository } from "../../src/repositories/auth.repository.js";
import { start, testAuth } from "../helpers.js";

assert.ok(new URL(process.env.DATABASE_URL ?? "").hostname === "127.0.0.1", "integration tests run only on a local database");

const PASSWORD = "integration-test-only-Passw0rd";
const UNKNOWN = "00000000-0000-4000-8000-000000000000";

describe("customers against PostgreSQL", () => {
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
  const create = async (path: string, input: object) => {
    const response = await call("POST", path, input);
    assert.equal(response.status, 201, JSON.stringify(response.body));
    return response.body.data;
  };
  const names = async (query: string) =>
    (await call("GET", `/customers?${query}`)).body.data.map((c: { name: string }) => c.name);

  let ravi: { id: string };
  let meena: { id: string };
  let plot: { id: string };

  it("needs a sign-in on every endpoint", async () => {
    for (const [method, path] of [
      ["GET", "/customers"],
      ["POST", "/customers"],
      ["GET", `/customers/${UNKNOWN}`],
      ["PATCH", `/customers/${UNKNOWN}`],
      ["POST", `/customers/${UNKNOWN}/plots`],
      ["POST", `/customers/${UNKNOWN}/plots/${UNKNOWN}/unlink`],
    ] as const) {
      assert.equal((await call(method, path, undefined, null)).status, 401, `${method} ${path}`);
    }
  });

  it("creates a customer and keeps every field in the database", async () => {
    ravi = await create("/customers", {
      name: " CU Ravi ",
      phone: "98765 11111",
      alternatePhone: "0431-2400000",
      email: "ravi@example.com",
      address: "Anna Nagar",
      notes: "",
    });
    const row = (await pool.query("select * from customers where id = $1", [ravi.id])).rows[0];
    assert.deepEqual(
      [row.full_name, row.phone, row.alternate_phone, row.email, row.address, row.notes, row.is_active],
      ["CU Ravi", "9876511111", "04312400000", "ravi@example.com", "Anna Nagar", null, true],
    );
    assert.match(row.customer_code, /^CUS-[0-9A-F]{8}$/);
    meena = await create("/customers", { name: "CU Meena", phone: "9876522222" });
    assert.deepEqual((await call("GET", `/customers/${meena.id}`)).body.data.plots, []);
  });

  it("refuses the same name and number, even when sent together", async () => {
    const again = await call("POST", "/customers", { name: "cu ravi", phone: "9876-511111" });
    assert.deepEqual([again.status, again.body.error.code], [409, "DUPLICATE"]);
    const twice = { name: "CU Twice", phone: "9876533333" };
    const together = await Promise.all([1, 2].map(() => call("POST", "/customers", twice)));
    assert.deepEqual(together.map((r) => r.status).sort(), [201, 409]);
    // A shared family number is allowed.
    await create("/customers", { name: "CU Ravi Junior", phone: "9876511111" });
    assert.equal((await call("PATCH", `/customers/${meena.id}`, { name: "CU Ravi", phone: "9876511111" })).status, 409);
  });

  it("explains missing and malformed input", async () => {
    const good = { name: "CU X", phone: "9876544444" };
    for (const body of [
      {},
      { ...good, name: "  " },
      { ...good, phone: "12" },
      { ...good, email: "not-an-address" },
      { ...good, alternatePhone: "abc" },
      { ...good, address: "x".repeat(301) },
      { ...good, outstanding: "100" },
    ]) {
      assert.equal((await call("POST", "/customers", body)).status, 400, JSON.stringify(body));
    }
    assert.equal((await call("PATCH", `/customers/${ravi.id}`, {})).status, 400);
    assert.equal((await call("GET", "/customers/nope")).status, 400);
    assert.equal((await call("GET", `/customers/${UNKNOWN}`)).status, 404);
    assert.equal((await call("PATCH", `/customers/${UNKNOWN}`, { name: "CU Y" })).status, 404);
  });

  it("edits only what is sent and clears what is empty", async () => {
    const data = (await call("PATCH", `/customers/${ravi.id}`, { address: "KK Nagar", email: "" })).body.data;
    assert.deepEqual(
      [data.name, data.address, data.email, data.alternatePhone],
      ["CU Ravi", "KK Nagar", null, "04312400000"],
    );
  });

  it("searches by name, phone and email, and pages", async () => {
    await call("PATCH", `/customers/${meena.id}`, { email: "meena.cu@example.com" });
    assert.deepEqual(await names("search=cu%20ravi"), ["CU Ravi", "CU Ravi Junior"]);
    assert.deepEqual(await names("search=98765%2022222"), ["CU Meena"]);
    assert.deepEqual(await names("search=2400000"), ["CU Ravi"]);
    assert.deepEqual(await names("search=meena.cu%40"), ["CU Meena"]);
    assert.deepEqual(await names("search=%25"), []);
    const page = (await call("GET", "/customers?search=CU&limit=3&page=2")).body;
    assert.deepEqual([page.data.length, page.meta.total, page.meta.page], [1, 4, 2]);
    for (const query of ["status=deleted", "limit=101", "extra=1"]) {
      assert.equal((await call("GET", `/customers?${query}`)).status, 400, query);
    }
  });

  it("links several plots to one customer and refuses bad references", async () => {
    plot = await create("/plots", { name: "CU Plot 1", ownerName: "CU Ravi", ownerPhone: "9876511111" });
    const second = await create("/plots", { name: "CU Plot 2", ownerName: "CU Meena", ownerPhone: "9876522222" });
    const linked = (await call("POST", `/customers/${ravi.id}/plots`, { plotId: second.id })).body.data;
    assert.deepEqual(
      linked.plots.map((p: { name: string; spent: string }) => [p.name, p.spent]),
      [
        ["CU Plot 1", "0.00"],
        ["CU Plot 2", "0.00"],
      ],
    );
    assert.equal((await call("GET", `/plots/${second.id}`)).body.data.owner.id, ravi.id);
    assert.equal((await call("POST", `/customers/${ravi.id}/plots`, { plotId: second.id })).status, 409);
    assert.equal((await call("POST", `/customers/${ravi.id}/plots`, { plotId: UNKNOWN })).status, 400);
    assert.equal((await call("POST", `/customers/${UNKNOWN}/plots`, { plotId: second.id })).status, 404);
  });

  it("unlinks only by naming another owner", async () => {
    const unlink = (customer: string, newCustomerId?: string) =>
      call("POST", `/customers/${customer}/plots/${plot.id}/unlink`, newCustomerId ? { newCustomerId } : {});
    assert.equal((await unlink(ravi.id)).status, 400);
    assert.equal((await unlink(ravi.id, ravi.id)).status, 400);
    assert.equal((await unlink(ravi.id, UNKNOWN)).status, 400);
    assert.equal((await unlink(meena.id, ravi.id)).status, 404, "not this customer's plot");
    const after = await unlink(ravi.id, meena.id);
    assert.equal(after.status, 200, JSON.stringify(after.body));
    assert.deepEqual(after.body.data.plots.map((p: { name: string }) => p.name), ["CU Plot 2"]);
    assert.equal((await call("GET", `/plots/${plot.id}`)).body.data.owner.id, meena.id);
  });

  it("archives and restores, and an archived customer is not given plots", async () => {
    assert.equal((await call("PATCH", `/customers/${ravi.id}`, { isActive: false })).body.data.isActive, false);
    assert.ok(!(await names("search=CU")).includes("CU Ravi"));
    assert.deepEqual(await names("status=archived&search=CU"), ["CU Ravi"]);
    assert.ok((await names("status=all&search=CU")).includes("CU Ravi"));
    assert.equal((await call("GET", `/customers/${ravi.id}`)).body.data.plots.length, 1, "keeps the plot");
    assert.equal((await call("POST", `/customers/${ravi.id}/plots`, { plotId: plot.id })).status, 422);
    const other = `/customers/${meena.id}/plots/${plot.id}/unlink`;
    assert.equal((await call("POST", other, { newCustomerId: ravi.id })).status, 422);
    assert.ok(!(await call("GET", "/plots/owners?search=CU")).body.data.some((o: { name: string }) => o.name === "CU Ravi"));
    // Entering the same person on a new plot brings the record back rather than making a second one.
    const third = await create("/plots", { name: "CU Plot 3", ownerName: "CU Ravi", ownerPhone: "9876511111" });
    assert.equal(third.owner.id, ravi.id);
    assert.equal((await call("GET", `/customers/${ravi.id}`)).body.data.isActive, true);
  });
});
