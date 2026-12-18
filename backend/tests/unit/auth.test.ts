import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";

import bcrypt from "bcrypt";
import { SignJWT } from "jose";

import { env } from "../../src/config/env.js";
import type { AdminRecord, AuthStore } from "../../src/repositories/auth.repository.js";
import { LOGIN_ATTEMPTS } from "../../src/routes/auth.routes.js";
import { start, testAuth } from "../helpers.js";

const PASSWORD = "unit-test-only-Passw0rd";

const admin: AdminRecord = {
  id: "11111111-1111-4111-8111-111111111111",
  email: "admin@example.test",
  password_hash: await bcrypt.hash(PASSWORD, 4),
  is_active: true,
  last_login_at: null,
};
const revoked = new Set<string>();
const store: AuthStore = {
  findByEmail: async (email) => (email === admin.email ? admin : undefined),
  findById: async (id) => (id === admin.id ? admin : undefined),
  recordLogin: async () => {},
  revoke: async (tokenId) => void revoked.add(tokenId),
  isRevoked: async (tokenId) => revoked.has(tokenId),
};

describe("admin authentication", () => {
  let app: Awaited<ReturnType<typeof start>>;
  before(async () => {
    app = await start({ auth: testAuth(store) });
  });
  after(() => app.close());

  const login = (body: unknown, url = app.url) =>
    fetch(`${url}/api/v1/auth/login`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: typeof body === "string" ? body : JSON.stringify(body),
    });
  const call = (path: string, token?: string, method = "GET") =>
    fetch(`${app.url}/api/v1/auth/${path}`, { method, headers: token ? { Authorization: `Bearer ${token}` } : {} });
  const signIn = async () =>
    (await (await login({ email: admin.email, password: PASSWORD })).json()).data.token as string;
  const code = async (response: Response) => [response.status, (await response.json()).error?.code];

  it("signs in, ignoring the case and spaces of the email, and never returns the hash", async () => {
    const response = await login({ email: "  Admin@Example.TEST ", password: PASSWORD });
    assert.equal(response.status, 200);
    assert.equal(response.headers.get("cache-control"), "no-store");
    const text = await response.text();
    assert.ok(!text.includes(admin.password_hash) && !text.includes(PASSWORD));
    const { data } = JSON.parse(text);
    assert.equal(data.tokenType, "Bearer");
    assert.deepEqual(data.admin, { id: admin.id, email: admin.email });
    assert.ok(new Date(data.expiresAt) > new Date());

    const me = await call("me", data.token);
    assert.equal(me.status, 200);
    const profile = await me.text();
    assert.ok(!profile.includes(admin.password_hash) && !profile.includes("password"));
    assert.equal(JSON.parse(profile).data.admin.email, admin.email);
  });

  it("gives the same answer for a wrong password and an unknown email", async () => {
    const wrong = await (await login({ email: admin.email, password: "nope" })).json();
    const unknown = await (await login({ email: "other@example.test", password: PASSWORD })).json();
    assert.deepEqual(wrong.error, unknown.error);
    assert.equal(wrong.error.code, "INVALID_CREDENTIALS");
  });

  it("refuses missing and malformed input", async () => {
    // A fresh app, so these do not use up the other tests' sign-in attempts.
    const fresh = await start({ auth: testAuth(store) });
    for (const body of [
      {},
      { email: admin.email },
      { password: PASSWORD },
      { email: "not-an-email", password: PASSWORD },
      { email: admin.email, password: "" },
      { email: admin.email, password: "x".repeat(73) },
      { email: admin.email, password: 12345678 },
      { email: admin.email, password: PASSWORD, role: "owner" },
    ]) {
      assert.deepEqual(await code(await login(body, fresh.url)), [400, "VALIDATION_ERROR"], JSON.stringify(body));
    }
    assert.deepEqual(await code(await login("{not json", fresh.url)), [400, "INVALID_JSON"]);
    await fresh.close();
  });

  it("refuses a missing, malformed, forged or expired token", async () => {
    const token = await signIn();
    const [header, payload] = token.split(".");
    const unsigned = `${Buffer.from('{"alg":"none"}').toString("base64url")}.${payload}.`;
    const sign = (secret: string, expires: string | number) =>
      new SignJWT(JSON.parse(Buffer.from(payload as string, "base64url").toString()))
        .setProtectedHeader({ alg: "HS256" })
        .setExpirationTime(expires)
        .sign(new TextEncoder().encode(secret));

    for (const bad of [
      undefined,
      "rubbish",
      `${header}.${payload}.AAAA`,
      unsigned,
      await sign("another-secret-of-at-least-32-characters", "1h"),
    ]) {
      assert.deepEqual(await code(await call("me", bad)), [401, "UNAUTHORIZED"], String(bad));
    }
    const expired = await sign(env.JWT_SECRET, Math.floor(Date.now() / 1000) - 60);
    assert.deepEqual(await code(await call("me", expired)), [401, "TOKEN_EXPIRED"]);
  });

  it("ends only that session on logout", async () => {
    const [first, second] = [await signIn(), await signIn()];
    assert.equal((await call("logout", first, "POST")).status, 200);
    assert.equal((await call("me", first)).status, 401);
    assert.equal((await call("logout", first, "POST")).status, 401);
    assert.equal((await call("me", second)).status, 200);
    assert.equal((await call("logout", undefined, "POST")).status, 401);
  });

  it("ends sessions when the password changes or the account is disabled", async () => {
    const token = await signIn();
    const original = admin.password_hash;
    admin.password_hash = await bcrypt.hash("changed", 4);
    assert.equal((await call("me", token)).status, 401);
    admin.password_hash = original;
    admin.is_active = false;
    assert.equal((await call("me", token)).status, 401);
    assert.deepEqual(await code(await login({ email: admin.email, password: PASSWORD })), [401, "INVALID_CREDENTIALS"]);
    admin.is_active = true;
  });

  it("limits repeated failures", async () => {
    const limited = await start({ auth: testAuth(store) });
    for (let i = 0; i < LOGIN_ATTEMPTS; i++) {
      assert.equal((await login({ email: admin.email, password: "nope" }, limited.url)).status, 401);
    }
    const blocked = await login({ email: admin.email, password: PASSWORD }, limited.url);
    assert.deepEqual(await code(blocked), [429, "TOO_MANY_ATTEMPTS"]);
    await limited.close();
  });
});
