import { env } from "./env.js";

import { existsSync, readFileSync } from "node:fs";
import pg from "pg";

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
  max: 10,
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 10_000,
});

// An idle client can be dropped by the server; without this handler the process would crash.
pool.on("error", (error) => console.error("Idle database connection failed:", error.message));
