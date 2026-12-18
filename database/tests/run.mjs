// npm run db:test (from backend/)
// Builds a throwaway local PostgreSQL server from the schema snapshot and the migrations, runs the tests
// against it and deletes it. It never reads backend/.env, so it cannot reach the live database.
import { execFileSync, spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const require = createRequire(new URL("../../backend/package.json", import.meta.url));
const pg = require("pg");

const database = fileURLToPath(new URL("../", import.meta.url));
const BIN = process.env.PG_BIN ?? "C:/Program Files/PostgreSQL/18/bin";
const PORT = process.env.TEST_PG_PORT ?? "55434";
const work = mkdtempSync(join(tmpdir(), "rd-db-test-"));
const env = { ...process.env, PGHOST: "127.0.0.1", PGPORT: PORT, PGUSER: "postgres", PGSSLMODE: "disable" };
delete env.PGPASSWORD;
const run = (tool, args) => execFileSync(join(BIN, tool), args, { env, stdio: ["ignore", "pipe", "pipe"] });
const psql = (args) => run("psql", ["-d", "rd_test", "-v", "ON_ERROR_STOP=1", "-q", ...args]);
const migration = (name) => psql(["-1", "-f", join(database, "migrations", name)]);

let started = false;
try {
  run("initdb", ["-D", join(work, "data"), "-U", "postgres", "-A", "trust", "-E", "UTF8", "--no-locale"]);
  const start = spawnSync(
    join(BIN, "pg_ctl"),
    ["-D", join(work, "data"), "-o", `-p ${PORT} -c listen_addresses=127.0.0.1 -c TimeZone=Asia/Kolkata`, "-l", join(work, "server.log"), "-w", "start"],
    { stdio: "ignore", env },
  );
  if (start.status !== 0) throw new Error(`Could not start a local server on port ${PORT}`);
  started = true;

  for (const role of ["anon", "authenticated", "service_role", "supabase_admin"]) {
    run("psql", ["-d", "postgres", "-qc", `create role ${role}`]);
  }
  run("psql", ["-d", "postgres", "-qc", "create database rd_test"]);
  psql(["-c", "drop schema public"]);
  const snapshot = readFileSync(join(database, "schema", "live_schema_2026-12-18.sql"), "utf8")
    .split(/\r?\n/)
    .filter((line) => !/ SET \(pg_attver=/.test(line));
  writeFileSync(join(work, "baseline.sql"), snapshot.join("\n"));
  psql(["-f", join(work, "baseline.sql")]);

  migration("002_create_schema_migrations.sql");
  migration("003_single_admin_users.sql");
  psql(["-c", "set search_path = public; insert into admin_users (email, password_hash) values ('test@example.com', 'not-a-real-hash')"]);
  psql(["-c", "insert into public.expense_categories (name, category_type) values ('Labour', 'labour'), ('Cement', 'material')"]);
  for (const name of [
    "004_drop_obsolete_admins.sql",
    "005_payments_and_account_integrity.sql",
    "006_plot_workers_estimate_opening_date.sql",
    "007_attendance_rules.sql",
    "008_expense_items_and_record_locks.sql",
    "009_stage3_financial_rules.sql",
    "010_general_expenses.sql",
    "011_schedules_and_reminders.sql",
  ]) {
    migration(name);
  }

  // --backend runs the backend's integration tests against the same database instead.
  const backend = process.argv.includes("--backend");
  const tests = spawnSync(
    process.execPath,
    backend
      ? ["--import", "tsx", "--import", "./tests/env.ts", "--test", "--test-concurrency=1", "tests/integration/*.test.ts"]
      : [fileURLToPath(new URL("./integrity.test.mjs", import.meta.url))],
    {
      stdio: "inherit",
      cwd: backend ? fileURLToPath(new URL("../../backend/", import.meta.url)) : undefined,
      env: { ...env, TEST_PG_PORT: PORT },
    },
  );
  process.exitCode = tests.status ?? 1;
} catch (error) {
  console.error("Test setup failed:", error.stderr?.toString() || error.message);
  process.exitCode = 1;
} finally {
  if (started) spawnSync(join(BIN, "pg_ctl"), ["-D", join(work, "data"), "-m", "fast", "-w", "stop"], { stdio: "ignore", env });
  rmSync(work, { recursive: true, force: true });
}
