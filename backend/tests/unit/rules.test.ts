import assert from "node:assert/strict";
import { createServer } from "node:http";
import { describe, it } from "node:test";

import { pino } from "pino";

import { adminSeedSchema, parseEnv, serverSchema } from "../../src/config/env-schema.js";
import { fromDatabaseError } from "../../src/errors/database-error.js";
import { todayInIndia } from "../../src/utils/dates.js";
import { createShutdown } from "../../src/utils/shutdown.js";
import { calendarDate, money, notFutureDate, positiveMoney } from "../../src/validators/common.js";

describe("environment", () => {
  const good = { NODE_ENV: "test", TZ: "Asia/Kolkata", DATABASE_URL: "postgresql://u@localhost/db", JWT_SECRET: "x".repeat(32) };

  it("starts without the admin password or Supabase keys", () => {
    const env = parseEnv(serverSchema, { ...good, SUPABASE_URL: "", CORS_ORIGIN: "" });
    assert.equal(env.PORT, 5000);
    assert.equal(env.API_PREFIX, "/api/v1");
    assert.equal(env.CORS_ORIGIN, undefined);
  });

  it("names bad variables without printing their values", () => {
    assert.throws(
      () => parseEnv(serverSchema, { ...good, JWT_SECRET: "shortvalue", DATABASE_URL: "mysql://topsecret" }),
      (error: Error) => /JWT_SECRET/.test(error.message) && /DATABASE_URL/.test(error.message) && !/shortvalue|topsecret/.test(error.message),
    );
    assert.throws(() => parseEnv(adminSeedSchema, { ADMIN_EMAIL: "a@b.co", ADMIN_PASSWORD: "CHOOSE_A_STRONG_PASSWORD" }), /placeholder/);
  });
});

describe("money and dates", () => {
  it("takes amounts as text with at most two decimals", () => {
    for (const value of ["0", "1250.5", "999999999999.99"]) assert.ok(money.safeParse(value).success, value);
    for (const value of [10, "-1", "1.005", "01", "1e3", "1,000", "1000000000000"]) assert.ok(!money.safeParse(value).success, String(value));
    assert.ok(!positiveMoney.safeParse("0.00").success);
  });

  it("uses the date in India, not in UTC", () => {
    assert.equal(todayInIndia(new Date("2026-12-17T18:29:00Z")), "2026-12-17");
    assert.equal(todayInIndia(new Date("2026-12-17T18:31:00Z")), "2026-12-18");
  });

  it("refuses impossible and future dates", () => {
    assert.ok(!calendarDate.safeParse("2026-02-30").success);
    assert.ok(notFutureDate.safeParse(todayInIndia()).success);
    assert.ok(!notFutureDate.safeParse("2999-01-01").success);
  });
});

describe("database errors", () => {
  const pgError = (code: string, message: string, constraint?: string) => Object.assign(new Error(message), { code, constraint });

  it("passes on the message of a business rule", () => {
    const error = fromDatabaseError(pgError("23514", 'Insufficient balance in account "Cash"'));
    assert.equal(error?.status, 422);
    assert.match(error?.message ?? "", /Insufficient balance/);
  });

  it("hides table and constraint names of built-in messages", () => {
    const error = fromDatabaseError(pgError("23505", 'duplicate key value violates "uq_x"', "uq_x"));
    assert.equal(error?.code, "DUPLICATE");
    assert.doesNotMatch(error?.message ?? "", /uq_x/);
  });

  it("recognises locks, busy and unreachable, and leaves the rest internal", () => {
    assert.equal(fromDatabaseError(pgError("23001", "locked"))?.status, 409);
    assert.equal(fromDatabaseError(pgError("40001", "x"))?.code, "BUSY");
    assert.equal(fromDatabaseError(new Error("connect ECONNREFUSED 127.0.0.1"))?.status, 503);
    assert.equal(fromDatabaseError(pgError("42601", "syntax error")), undefined);
  });
});

describe("graceful shutdown", () => {
  it("closes the server, then the database, and runs only once", async () => {
    const server = createServer().listen(0);
    await new Promise((resolve) => server.once("listening", resolve));
    const events: string[] = [];
    const shutdown = createShutdown({
      server,
      closeDatabase: async () => events.push(`database closed, listening=${server.listening}`),
      logger: pino({ level: "silent" }),
      exit: (code) => events.push(`exit ${code}`),
    });
    await Promise.all([shutdown("SIGTERM"), shutdown("SIGINT")]);
    assert.deepEqual(events, ["database closed, listening=false", "exit 0"]);
  });
});
