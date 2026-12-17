import { pool } from "../config/database.js";

try {
  const { rows } = await pool.query<{ database: string; admin_users: string | null; rule: string | null }>(
    `select current_database() as database,
            to_regclass('public.admin_users')::text as admin_users,
            to_regclass('public.admin_users_single_row')::text as rule`,
  );
  const state = rows[0];
  console.log(`Connected to database "${state?.database}".`);
  if (!state?.admin_users) {
    console.log("admin_users table: missing. See database/README.md.");
    process.exitCode = 1;
  } else {
    const count = await pool.query<{ n: number }>("select count(*)::int as n from public.admin_users");
    console.log("admin_users table: present.");
    console.log(`Single-admin rule: ${state.rule ? "present" : "missing"}.`);
    console.log(`Admin accounts: ${count.rows[0]?.n}.`);
  }
} catch (error) {
  console.error("Database connection failed:", error instanceof Error ? error.message : error);
  process.exitCode = 1;
} finally {
  await pool.end();
}
