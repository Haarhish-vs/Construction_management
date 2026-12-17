// Runs against the throwaway local database built by `npm run test:db`. Never the live one.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { after, describe, it } from "node:test";

import { pool } from "../../src/config/database.js";
import { runIdempotent } from "../../src/database/idempotency.js";
import { withTransaction } from "../../src/database/transaction.js";
import { fromDatabaseError } from "../../src/errors/database-error.js";
import { HealthRepository } from "../../src/repositories/health.repository.js";

assert.ok(new URL(process.env.DATABASE_URL ?? "").hostname === "127.0.0.1", "integration tests run only on a local database");

const adminId: string = (await pool.query("select id from admin_users")).rows[0].id;
const count = async (sql: string) => Number((await pool.query(sql)).rows[0].count);
after(() => pool.end());

describe("database layer", () => {
  it("pings, and reads dates as text", async () => {
    await new HealthRepository().ping();
    assert.equal((await pool.query("select date '2026-12-18' as d")).rows[0].d, "2026-12-18");
  });

  it("sets the admin only for its own transaction", async () => {
    const read = "select current_setting('app.admin_id', true) as id";
    assert.equal(await withTransaction(async (c) => (await c.query(read)).rows[0].id, { adminId }), adminId);
    assert.ok(!(await pool.query(read)).rows[0].id);
  });

  it("rolls back everything on failure", async () => {
    const before = await count("select count(*) from parties");
    await assert.rejects(
      withTransaction(async (c) => {
        await c.query("insert into parties (party_code, party_name) values ('RB1','x')");
        throw new Error("stop");
      }),
      /stop/,
    );
    assert.equal(await count("select count(*) from parties"), before);
  });

  it("retries a serialization failure once", async () => {
    let attempts = 0;
    const result = await withTransaction(async (c) => {
      if (++attempts === 1) await c.query("do $$ begin raise exception using errcode = '40001'; end $$");
      return "done";
    });
    assert.deepEqual([result, attempts], ["done", 2]);
    attempts = 0;
    await assert.rejects(
      withTransaction(async (c) => {
        attempts++;
        await c.query("do $$ begin raise exception using errcode = '40P01'; end $$");
      }),
    );
    assert.equal(attempts, 2);
  });

  it("turns a real rule violation into a safe error", async () => {
    const error = await withTransaction((c) =>
      c.query("insert into financial_accounts (account_name, account_type, opening_date) values ('Later','cash','2999-01-01')"),
    ).catch(fromDatabaseError);
    assert.match((error as { message: string }).message, /cannot be in the future/);
  });
});

describe("duplicate requests", () => {
  const send = (key: string, payload: object, name: string) =>
    withTransaction((c) =>
      runIdempotent(c, { adminId, key, operation: "add_party", payload }, async () => {
        const { rows } = await c.query("insert into parties (party_code, party_name) values ($1,'x') returning party_code", [name]);
        return rows[0];
      }),
    );

  it("writes once and returns the first result again", async () => {
    const first = await send("key-aaaaaaaa", { a: 1, b: 2 }, "ID1");
    const again = await send("key-aaaaaaaa", { b: 2, a: 1 }, "ID2");
    assert.equal(again.replayed, true);
    assert.deepEqual(again.result, first.result);
    assert.equal(await count("select count(*) from parties where party_code in ('ID1','ID2')"), 1);
  });

  it("refuses the same key with different content", async () => {
    await assert.rejects(send("key-aaaaaaaa", { a: 2 }, "ID3"), { code: "IDEMPOTENCY_KEY_REUSED" });
  });

  it("writes once when two identical requests arrive together", async () => {
    const results = await Promise.all([send("key-bbbbbbbb", {}, "ID4"), send("key-bbbbbbbb", {}, "ID5")]);
    assert.equal(results.filter((r) => r.replayed).length, 1);
    assert.equal(await count("select count(*) from parties where party_code in ('ID4','ID5')"), 1);
  });

  it("keeps no key when the write fails", async () => {
    await assert.rejects(send("key-cccccccc", {}, "ID1"));
    assert.equal((await send("key-cccccccc", {}, "ID6")).replayed, false);
  });
});

describe("real server process", () => {
  it("starts, answers both health checks, and refuses to start without a database", async () => {
    const run = (port: string, url: string) => {
      const child = spawn(process.execPath, ["--import", "tsx", "src/server.ts"], {
        env: { ...process.env, PORT: port, DATABASE_URL: url, LOG_LEVEL: "info" },
        stdio: ["ignore", "pipe", "pipe"],
      });
      let output = "";
      child.stdout.on("data", (chunk) => (output += chunk));
      child.stderr.on("data", (chunk) => (output += chunk));
      return { child, output: () => output, exited: new Promise<number | null>((resolve) => child.once("exit", resolve)) };
    };

    const good = run("5099", process.env.DATABASE_URL ?? "");
    for (let i = 0; i < 100 && !good.output().includes("listening"); i++) await new Promise((r) => setTimeout(r, 100));
    const response = await fetch("http://127.0.0.1:5099/api/v1/health/database");
    assert.equal(response.status, 200);
    good.child.kill();
    await good.exited;

    const bad = run("5098", "postgresql://postgres@127.0.0.1:1/rd_test");
    assert.equal(await bad.exited, 1);
    assert.match(bad.output(), /Cannot connect to the database/);
  });
});

describe("existing scripts", () => {
  const script = async (file: string, extra: Record<string, string> = {}) => {
    const child = spawn(process.execPath, ["--import", "tsx", file], { env: { ...process.env, ...extra } });
    let output = "";
    child.stdout.on("data", (chunk) => (output += chunk));
    child.stderr.on("data", (chunk) => (output += chunk));
    const code = await new Promise<number | null>((resolve) => child.once("exit", resolve));
    return { code, output };
  };

  it("db:check still reports the admin table", async () => {
    const { code, output } = await script("src/services/check-database.ts");
    assert.equal(code, 0, output);
    assert.match(output, /Admin accounts: 1/);
  });

  it("seed:admin leaves an existing admin alone and needs its own variables", async () => {
    const same = await script("src/services/seed-admin.ts", { ADMIN_EMAIL: "test@example.com", ADMIN_PASSWORD: "a-test-password" });
    assert.match(same.output, /already exists. Nothing changed/);
    const missing = await script("src/services/seed-admin.ts");
    assert.equal(missing.code, 1);
    assert.match(missing.output, /ADMIN_PASSWORD: is required/);
  });
});
