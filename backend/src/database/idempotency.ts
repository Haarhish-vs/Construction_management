import { createHash } from "node:crypto";

import type pg from "pg";

import { AppError } from "../errors/app-error.js";

export interface IdempotentRequest {
  adminId: string;
  /** One key per user action, reused when the app retries it. */
  key: string;
  operation: string;
  payload: unknown;
}

// Same content must give the same text whatever order the keys arrive in.
function canonical(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonical).join(",")}]`;
  if (value && typeof value === "object") {
    const entries = Object.entries(value).filter(([, v]) => v !== undefined);
    return `{${entries.sort(([a], [b]) => (a < b ? -1 : 1)).map(([k, v]) => `${JSON.stringify(k)}:${canonical(v)}`).join(",")}}`;
  }
  return JSON.stringify(value) ?? "null";
}

/**
 * financial_logic.md 5.5. Call inside withTransaction, so the key and the write succeed or fail together.
 * A repeated request returns the first result; a reused key with different content is refused.
 */
export async function runIdempotent<T>(
  client: pg.PoolClient,
  request: IdempotentRequest,
  work: () => Promise<T>,
): Promise<{ result: T; replayed: boolean }> {
  const hash = createHash("sha256").update(canonical(request.payload)).digest("hex");

  // A simultaneous duplicate waits here until the first transaction ends.
  const claim = await client.query(
    `insert into public.idempotency_keys (admin_id, idempotency_key, operation)
     values ($1, $2, $3) on conflict (admin_id, idempotency_key) do nothing`,
    [request.adminId, request.key, request.operation],
  );

  if (claim.rowCount === 0) {
    const { rows } = await client.query<{ operation: string; response_data: { hash: string; result: T } | null }>(
      "select operation, response_data from public.idempotency_keys where admin_id = $1 and idempotency_key = $2",
      [request.adminId, request.key],
    );
    const first = rows[0];
    if (!first?.response_data || first.operation !== request.operation || first.response_data.hash !== hash) {
      throw new AppError(409, "IDEMPOTENCY_KEY_REUSED", "This request key was already used for a different request");
    }
    return { result: first.response_data.result, replayed: true };
  }

  const result = await work();
  await client.query(
    `update public.idempotency_keys set status = 'completed', response_data = $3
     where admin_id = $1 and idempotency_key = $2`,
    [request.adminId, request.key, JSON.stringify({ hash, result })],
  );
  return { result, replayed: false };
}
