// The real HTTP app, repository and bcrypt against the throwaway local PostgreSQL from `npm run test:db`.
import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";

import bcrypt from "bcrypt";

import { pool } from "../../src/config/database.js";
import { AuthRepository } from "../../src/repositories/auth.repository.js";
import { start, testAuth } from "../helpers.js";

assert.ok(new URL(process.env.DATABASE_URL ?? "").hostname === "127.0.0.1", "integration tests run only on a local database");

const PASSWORD = "integration-test-only-Passw0rd";
const EMAIL = "test@example.com"; // the admin that run.mjs inserts

describe("authentication against PostgreSQL", () => {
  let app: Awaited<ReturnType<typeof start>>;
  before(async () => {
    await pool.query("update admin_users set password_hash = $1", [await bcrypt.hash(PASSWORD, 10)]);
    app = await start({ auth: testAuth(new AuthRepository()) });
  });
  after(async () => {
    await app.close();
    await pool.end();
  });

  const login = (password: string) =>
    fetch(`${app.url}/api/v1/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: EMAIL, password }),
    });
  const call = (path: string, token: string, method = "GET") =>
    fetch(`${app.url}/api/v1/auth/${path}`, { method, headers: { Authorization: `Bearer ${token}` } });
  const revoked = async () =>
    (await pool.query("select setting_value from app_settings where setting_key = 'auth.revoked_tokens'")).rows[0]
      ?.setting_value ?? {};

  it("signs in the stored admin and records the time", async () => {
    assert.equal((await login("wrong")).status, 401);
    assert.equal((await pool.query("select last_login_at from admin_users")).rows[0].last_login_at, null);
    const response = await login(PASSWORD);
    assert.equal(response.status, 200);
    const { data } = await response.json();
    const me = await (await call("me", data.token)).json();
    assert.equal(me.data.admin.email, EMAIL);
    assert.ok(me.data.admin.lastLoginAt);
  });

  it("remembers a logout in the database and forgets expired ones", async () => {
    await pool.query(
      `insert into app_settings (setting_key, setting_value) values ('auth.revoked_tokens', '{"old": 1000}')`,
    );
    const first = (await (await login(PASSWORD)).json()).data.token;
    const second = (await (await login(PASSWORD)).json()).data.token;
    assert.equal((await call("logout", first, "POST")).status, 200);
    assert.equal(Object.keys(await revoked()).length, 1, "the expired entry was removed");
    assert.equal((await call("me", first)).status, 401);
    assert.equal((await call("me", second)).status, 200);
    assert.equal((await call("logout", second, "POST")).status, 200);
    assert.equal(Object.keys(await revoked()).length, 2);
    // A new server process still refuses it.
    const restarted = await start({ auth: testAuth(new AuthRepository()) });
    const response = await fetch(`${restarted.url}/api/v1/auth/me`, { headers: { Authorization: `Bearer ${first}` } });
    assert.equal(response.status, 401);
    await restarted.close();
  });

  it("still allows only one admin", async () => {
    await assert.rejects(
      pool.query("insert into admin_users (email, password_hash) values ('second@example.com', 'x')"),
      /admin_users_single_row/,
    );
  });
});
