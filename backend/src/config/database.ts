import { env } from "./env.js";

import { existsSync, readFileSync } from "node:fs";
import pg from "pg";

import { logger } from "../utils/logger.js";

// A `date` is a calendar day without a time. Keep it as text so no time-zone conversion can move it.
pg.types.setTypeParser(pg.types.builtins.DATE, (value) => value);

// Optional: save the certificate from Supabase > Database settings as backend/supabase-ca.crt
// to verify the server's identity. Without it the connection is encrypted but not verified.
const caFile = new URL("../../supabase-ca.crt", import.meta.url);

function sslOptions() {
  const { hostname } = new URL(env.DATABASE_URL);
  if (hostname === "localhost" || hostname === "127.0.0.1") return false;
  if (existsSync(caFile)) return { ca: readFileSync(caFile, "utf8"), rejectUnauthorized: true };
  return { rejectUnauthorized: false };
}

/** Shared connection pool. All database writes go through the backend. */
export const pool = new pg.Pool({
  connectionString: env.DATABASE_URL,
  ssl: sslOptions(),
  max: env.DATABASE_POOL_MAX,
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 10_000,
});

// An idle client can be dropped by the server; without this handler the process would crash.
pool.on("error", (error) => logger.error({ err: error }, "Idle database connection failed"));

/** Fails fast when the database cannot be reached. Reads nothing and changes nothing. */
export async function checkConnection(): Promise<void> {
  await pool.query("select 1");
}

export const isTlsVerified = () => existsSync(caFile);
