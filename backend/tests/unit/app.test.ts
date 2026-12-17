import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";

import { Router } from "express";
import { z } from "zod";

import { validate } from "../../src/middleware/validate.js";
import { sendSuccess } from "../../src/utils/response.js";
import { money } from "../../src/validators/common.js";
import { start } from "../helpers.js";

const routes = Router()
  .post("/echo", validate({ body: z.strictObject({ amount: money }) }), (_request, response) => {
    sendSuccess(response, response.locals.input.body, 201);
  })
  .get("/boom", async () => {
    throw new Error("secret internal detail");
  });

describe("application", () => {
  let app: Awaited<ReturnType<typeof start>>;
  before(async () => {
    app = await start({ routes, env: { CORS_ORIGIN: "https://admin.example" } });
  });
  after(() => app.close());

  const get = (path: string, headers?: Record<string, string>) => fetch(app.url + path, { headers });
  const post = (body: string) =>
    fetch(`${app.url}/api/v1/echo`, { method: "POST", headers: { "Content-Type": "application/json" }, body });

  it("answers both health checks", async () => {
    assert.deepEqual(await (await get("/health")).json(), { status: "ok" });
    const response = await get("/api/v1/health");
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.equal(body.success, true);
    assert.equal(body.data.status, "ok");
    const database = await (await get("/api/v1/health/database")).json();
    assert.equal(database.data.status, "ok");
  });

  it("uses one error shape, with the request id", async () => {
    const response = await get("/api/v1/nothing");
    assert.equal(response.status, 404);
    const body = await response.json();
    assert.equal(body.error.code, "NOT_FOUND");
    assert.equal(body.requestId, response.headers.get("x-request-id"));
  });

  it("keeps a sensible request id from the client and replaces an unsafe one", async () => {
    assert.equal((await get("/api/v1/health", { "X-Request-Id": "abc12345" })).headers.get("x-request-id"), "abc12345");
    assert.notEqual((await get("/api/v1/health", { "X-Request-Id": "<script>" })).headers.get("x-request-id"), "<script>");
  });

  it("accepts a valid body", async () => {
    const response = await post('{"amount":"1250.50"}');
    assert.equal(response.status, 201);
    assert.deepEqual((await response.json()).data, { amount: "1250.50" });
  });

  it("reports invalid and unknown fields", async () => {
    const response = await post('{"amount":1250.5,"extra":1}');
    assert.equal(response.status, 400);
    const { error } = await response.json();
    assert.equal(error.code, "VALIDATION_ERROR");
    assert.equal(error.details.length, 2);
  });

  it("refuses broken, unsafe and oversized bodies", async () => {
    for (const [body, code, status] of [
      ["{", "INVALID_JSON", 400],
      ['{"__proto__":{"a":1}}', "INVALID_INPUT", 400],
      ['{"amount":"1\\u0000"}', "INVALID_INPUT", 400],
      [JSON.stringify({ amount: "1".repeat(200_000) }), "PAYLOAD_TOO_LARGE", 413],
    ] as const) {
      const response = await post(body);
      assert.equal(response.status, status, code);
      assert.equal((await response.json()).error.code, code);
    }
  });

  it("hides internal error details", async () => {
    const response = await get("/api/v1/boom");
    assert.equal(response.status, 500);
    const text = await response.text();
    assert.match(text, /INTERNAL_ERROR/);
    assert.doesNotMatch(text, /secret/);
  });

  it("sets security headers", async () => {
    const response = await get("/api/v1/health");
    assert.equal(response.headers.get("x-powered-by"), null);
    assert.equal(response.headers.get("x-content-type-options"), "nosniff");
    assert.ok(response.headers.get("strict-transport-security"));
  });

  it("allows only the configured origin", async () => {
    const allowed = await get("/api/v1/health", { Origin: "https://admin.example" });
    assert.equal(allowed.headers.get("access-control-allow-origin"), "https://admin.example");
    const refused = await get("/api/v1/health", { Origin: "https://evil.example" });
    assert.equal(refused.headers.get("access-control-allow-origin"), null);
  });
});

describe("rate limit and unreachable database", () => {
  it("limits the API but not the health checks", async () => {
    const app = await start({ env: { RATE_LIMIT_MAX: 2 } });
    const statuses = [];
    for (let i = 0; i < 3; i++) statuses.push((await fetch(`${app.url}/api/v1/health/database`)).status);
    assert.deepEqual(statuses, [200, 200, 429]);
    assert.equal((await fetch(`${app.url}/api/v1/health`)).status, 200);
    assert.equal((await fetch(`${app.url}/health`)).status, 200);
    await app.close();
  });

  it("answers 503 without leaking the reason", async () => {
    const app = await start({
      ping: async () => {
        throw new Error("password authentication failed for user postgres.abc");
      },
    });
    const response = await fetch(`${app.url}/api/v1/health/database`);
    assert.equal(response.status, 503);
    const text = await response.text();
    assert.match(text, /DATABASE_UNAVAILABLE/);
    assert.doesNotMatch(text, /password/);
    await app.close();
  });
});
