// Categories and materials against the throwaway local PostgreSQL from `npm run test:db`, with every database rule on.
// The database is shared with the other tests, so everything here is found by its "CA" names.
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

describe("categories and materials against PostgreSQL", () => {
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
  const names = async (path: string, query: string) =>
    (await call("GET", `${path}?${query}`)).body.data.map((c: { name: string }) => c.name);

  let cement: Record<string, unknown> & { id: string };
  let wood: Record<string, unknown> & { id: string };
  let labour: Record<string, unknown> & { id: string };
  let sand: Record<string, unknown> & { id: string };

  it("needs a sign-in on every endpoint", async () => {
    for (const [method, path] of [
      ["GET", "/categories"],
      ["POST", "/categories"],
      ["GET", `/categories/${UNKNOWN}`],
      ["PATCH", `/categories/${UNKNOWN}`],
      ["GET", "/materials"],
      ["POST", "/materials"],
      ["GET", "/materials/units"],
      ["GET", `/materials/${UNKNOWN}`],
      ["PATCH", `/materials/${UNKNOWN}`],
    ] as const) {
      assert.equal((await call(method, path, undefined, null)).status, 401, `${method} ${path}`);
    }
  });

  it("creates categories and keeps them in the database", async () => {
    cement = await create("/categories", { name: " CA Cement ", type: "material" });
    wood = await create("/categories", { name: "CA Wood", type: "other" });
    labour = await create("/categories", { name: "CA Mason Labour", type: "labour" });
    assert.deepEqual(
      [cement.name, cement.type, cement.isActive, cement.isSystem, cement.materialCount, cement.usedCount],
      ["CA Cement", "material", true, false, 0, 0],
    );
    const row = (await pool.query("select * from expense_categories where id = $1", [cement.id])).rows[0];
    assert.deepEqual([row.name, row.category_type, row.is_system], ["CA Cement", "material", false]);
    assert.ok(Number(wood.displayOrder) > Number(cement.displayOrder), "new ones go to the end");
  });

  it("refuses duplicate and malformed categories", async () => {
    const same = await call("POST", "/categories", { name: "ca cement", type: "other" });
    assert.deepEqual([same.status, same.body.error.code], [409, "DUPLICATE"]);
    const together = await Promise.all([1, 2].map(() => call("POST", "/categories", { name: "CA Twice", type: "other" })));
    assert.deepEqual(together.map((r) => r.status).sort(), [201, 409]);
    for (const body of [{}, { name: "CA X" }, { name: " ", type: "other" }, { name: "CA X", type: "stone" }, { name: "CA X", type: "other", isSystem: false }]) {
      assert.equal((await call("POST", "/categories", body)).status, 400, JSON.stringify(body));
    }
    assert.equal((await call("PATCH", `/categories/${cement.id}`, {})).status, 400);
    assert.equal((await call("PATCH", `/categories/${cement.id}`, { name: "CA Wood" })).status, 409);
    assert.equal((await call("GET", "/categories/nope")).status, 400);
    assert.equal((await call("GET", `/categories/${UNKNOWN}`)).status, 404);
    assert.equal((await call("PATCH", `/categories/${UNKNOWN}`, { name: "CA Y" })).status, 404);
  });

  it("creates materials in a category, with a unit", async () => {
    sand = await create("/materials", { name: "CA M-Sand", categoryId: cement.id, unit: " units " });
    assert.deepEqual(
      [sand.name, sand.categoryName, sand.categoryActive, sand.unit, sand.isActive, sand.usedCount],
      ["CA M-Sand", "CA Cement", true, "units", true, 0],
    );
    const bare = await create("/materials", { name: "CA Plain", categoryId: cement.id });
    assert.equal(bare.unit, null);
    assert.equal((await call("GET", `/categories/${cement.id}`)).body.data.materialCount, 2);
    const row = (await pool.query("select default_unit from materials where id = $1", [sand.id])).rows[0];
    assert.equal(row.default_unit, "units");
  });

  it("refuses duplicate materials in a category, and bad categories", async () => {
    const same = await call("POST", "/materials", { name: "ca m-sand", categoryId: cement.id });
    assert.deepEqual([same.status, same.body.error.code], [409, "DUPLICATE"]);
    // The same name in another category is fine.
    await create("/materials", { name: "CA M-Sand", categoryId: wood.id, unit: "kg" });
    assert.equal((await call("POST", "/materials", { name: "CA X", categoryId: UNKNOWN })).status, 400);
    assert.equal((await call("POST", "/materials", { name: "CA X", categoryId: "nope" })).status, 400);
    assert.equal((await call("POST", "/materials", { name: "CA X", categoryId: labour.id })).status, 422);
    assert.equal((await call("POST", "/materials", { name: "CA X", categoryId: cement.id, unit: "x".repeat(21) })).status, 400);
    assert.equal((await call("POST", "/materials", { categoryId: cement.id })).status, 400);
    assert.equal((await call("PATCH", `/materials/${UNKNOWN}`, { name: "CA Y" })).status, 404);
    assert.equal((await call("PATCH", `/materials/${sand.id}`, { name: "CA Plain" })).status, 409);
  });

  it("edits only what is sent, moves a material and clears its unit", async () => {
    const edited = (await call("PATCH", `/materials/${sand.id}`, { name: "CA River Sand", unit: "" })).body.data;
    assert.deepEqual([edited.name, edited.unit, edited.categoryId], ["CA River Sand", null, cement.id]);
    const moved = await call("PATCH", `/materials/${sand.id}`, { categoryId: wood.id });
    assert.equal(moved.status, 200, JSON.stringify(moved.body));
    assert.equal(moved.body.data.categoryName, "CA Wood");
    assert.equal((await call("PATCH", `/materials/${sand.id}`, { categoryId: labour.id })).status, 422);
    assert.equal((await call("PATCH", `/materials/${sand.id}`, { categoryId: UNKNOWN })).status, 400);
    await call("PATCH", `/materials/${sand.id}`, { name: "CA M-Sand", categoryId: cement.id });
    assert.equal((await call("PATCH", `/categories/${cement.id}`, { name: "CA Cement & Sand" })).body.data.name, "CA Cement & Sand");
    await call("PATCH", `/categories/${cement.id}`, { name: "CA Cement" });
  });

  it("searches, filters and pages both lists", async () => {
    assert.deepEqual(await names("/categories", "search=ca%20&type=labour"), ["CA Mason Labour"]);
    assert.deepEqual(await names("/materials", `categoryId=${cement.id}`), ["CA M-Sand", "CA Plain"]);
    assert.deepEqual(await names("/materials", "search=ca%20wood"), ["CA M-Sand"], "also by category name");
    assert.deepEqual(await names("/materials", "search=%25"), [], "a % is searched for as itself");
    const page = (await call("GET", "/categories?search=CA&limit=2&page=2")).body;
    assert.deepEqual([page.data.length, page.meta.total, page.meta.page], [2, 4, 2]);
    for (const [path, query] of [
      ["/categories", "status=gone"],
      ["/categories", "type=stone"],
      ["/categories", "limit=101"],
      ["/materials", "categoryId=nope"],
      ["/materials", "extra=1"],
    ]) {
      assert.equal((await call("GET", `${path}?${query}`)).status, 400, `${path}?${query}`);
    }
    const units = (await call("GET", "/materials/units")).body.data;
    assert.ok(units.includes("kg") && units.includes("bags"), "used and common units");
    assert.equal(new Set(units).size, units.length);
  });

  it("switches off and on, and keeps what bills point at", async () => {
    await withTransaction(async (c) => {
      const party = (await c.query("insert into parties (party_code, party_name) values ('CA-S','CA Traders') returning id")).rows[0].id;
      await c.query("insert into party_role_assignments (party_id, role) values ($1,'supplier')", [party]);
      const plot = (
        await c.query("insert into customers (customer_code, full_name, phone) values ('CA-C','CA Owner','9840000099') returning id")
      ).rows[0].id;
      const plotId = (
        await c.query("insert into plots (customer_id, plot_code, plot_name) values ($1,'CA Plot','CA Plot') returning id", [plot])
      ).rows[0].id;
      const expense = (
        await c.query(
          "insert into expenses (expense_number, plot_id, party_id, expense_date, total_amount, payment_terms) values ('CA-1',$1,$2,$3,700,'pay_later') returning id",
          [plotId, party, todayInIndia()],
        )
      ).rows[0].id;
      await c.query(
        "insert into expense_items (expense_id, category_id, material_id, item_description, quantity, unit, unit_price) values ($1,$2,$3,'Sand',7,'units',100)",
        [expense, cement.id, sand.id],
      );
    });
    assert.deepEqual(
      [(await call("GET", `/categories/${cement.id}`)).body.data.usedCount, (await call("GET", `/materials/${sand.id}`)).body.data.usedCount],
      [1, 1],
    );
    assert.equal((await call("PATCH", `/categories/${cement.id}`, { type: "other" })).status, 422, "type is locked once used");
    assert.equal((await call("PATCH", `/categories/${wood.id}`, { type: "material" })).status, 200, "unused: free to change");
    assert.equal((await call("PATCH", `/categories/${wood.id}`, { type: "labour" })).status, 422, "has materials");

    assert.equal((await call("PATCH", `/materials/${sand.id}`, { isActive: false })).body.data.isActive, false);
    assert.equal((await call("PATCH", `/categories/${cement.id}`, { isActive: false })).body.data.isActive, false);
    // The bill still points at both, and they are still readable.
    const item = (await pool.query("select category_id, material_id from expense_items where category_id = $1", [cement.id])).rows[0];
    assert.deepEqual([item.category_id, item.material_id], [cement.id, sand.id]);
    assert.deepEqual(await names("/categories", "search=CA%20Cement&status=inactive"), ["CA Cement"]);
    assert.ok(!(await names("/categories", "status=active&search=CA")).includes("CA Cement"));
    assert.ok((await names("/materials", "status=inactive&search=CA")).includes("CA M-Sand"));
    assert.equal((await call("GET", `/materials/${sand.id}`)).body.data.categoryActive, false);

    // Nothing new can go into a switched-off category, and a material cannot be switched on inside one.
    assert.equal((await call("POST", "/materials", { name: "CA New", categoryId: cement.id })).status, 422);
    assert.equal((await call("PATCH", `/materials/${sand.id}`, { isActive: true })).status, 422);
    await call("PATCH", `/categories/${cement.id}`, { isActive: true });
    assert.equal((await call("PATCH", `/materials/${sand.id}`, { isActive: true })).body.data.isActive, true);
    // The database refuses removing anything bills use.
    await assert.rejects(pool.query("delete from materials where id = $1", [sand.id]), /foreign key|violates/i);
    await assert.rejects(pool.query("delete from expense_categories where id = $1", [cement.id]), /foreign key|violates/i);
  });
});
