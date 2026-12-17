import type pg from "pg";

import { pool } from "../config/database.js";

export type Queryable = Pick<pg.Pool, "query"> | Pick<pg.PoolClient, "query">;

const RETRYABLE = new Set(["40001", "40P01"]); // serialization failure, deadlock

export interface TransactionOptions {
  /** Recorded by the database in audit_logs. Required for every financial write. */
  adminId?: string;
  pool?: pg.Pool;
}

/**
 * Runs `work` in one transaction and retries it once after a serialization failure or deadlock.
 * `work` can therefore run twice: it must do nothing outside the given client.
 * Deferred database rules are checked at COMMIT, so errors can surface after `work` has returned.
 */
export async function withTransaction<T>(
  work: (client: pg.PoolClient) => Promise<T>,
  options: TransactionOptions = {},
): Promise<T> {
  for (let attempt = 1; ; attempt++) {
    const client = await (options.pool ?? pool).connect();
    let broken = false;
    try {
      await client.query("begin");
      if (options.adminId) await client.query("select set_config('app.admin_id', $1, true)", [options.adminId]);
      const result = await work(client);
      await client.query("commit");
      return result;
    } catch (error) {
      await client.query("rollback").catch(() => {
        broken = true;
      });
      if (attempt > 1 || !RETRYABLE.has((error as { code?: string }).code ?? "")) throw error;
    } finally {
      client.release(broken);
    }
  }
}
