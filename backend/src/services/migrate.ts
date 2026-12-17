// Lists pending migrations, or applies exactly one:
//   npm run db:migrate
//   npm run db:migrate -- --apply 002_create_schema_migrations.sql
import { createHash } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";

import { pool } from "../config/database.js";

const directory = new URL("../../../database/migrations/", import.meta.url);

// Applied by hand before tracking existed. Never executed by this script.
const HISTORICAL = new Set(["001_create_admins.sql"]);
const TRACKING = "002_create_schema_migrations.sql";

const read = (file: string) => readFileSync(new URL(file, directory), "utf8").replace(/\r\n/g, "\n");
const checksum = (sql: string) => createHash("sha256").update(sql).digest("hex");

const applyIndex = process.argv.indexOf("--apply");
const requested = applyIndex === -1 ? undefined : process.argv[applyIndex + 1];

const client = await pool.connect();
try {
  const tracked = (await client.query("select to_regclass('public.schema_migrations') as t")).rows[0]?.t;
  const applied = new Map<string, string>();
  if (tracked) {
    const { rows } = await client.query<{ version: string; checksum: string }>(
      "select version, checksum from public.schema_migrations",
    );
    for (const row of rows) applied.set(row.version, row.checksum);
  }

  const files = readdirSync(directory).filter((file) => /^\d{3}_.+\.sql$/.test(file)).sort();
  for (const file of files) {
    const recorded = applied.get(file);
    if (recorded && recorded !== checksum(read(file))) {
      throw new Error(`${file} was changed after it was applied. Add a new migration instead.`);
    }
  }
  const pending = files.filter((file) => !applied.has(file) && !HISTORICAL.has(file));

  if (applyIndex === -1) {
    console.log(pending.length ? `Pending migrations:\n  ${pending.join("\n  ")}` : "No pending migrations.");
  } else {
    if (!requested || requested !== pending[0]) {
      throw new Error(`Only the next pending migration can be applied: ${pending[0] ?? "none pending"}`);
    }
    if (!tracked && requested !== TRACKING) throw new Error(`Apply ${TRACKING} first.`);

    const sql = read(requested);
    try {
      await client.query("begin");
      await client.query("set local lock_timeout = '5s'");
      await client.query(sql);
      await client.query("insert into public.schema_migrations (version, checksum) values ($1, $2)", [
        requested,
        checksum(sql),
      ]);
      await client.query("commit");
      console.log(`Applied ${requested}.`);
    } catch (error) {
      await client.query("rollback");
      throw error;
    }
  }
} catch (error) {
  console.error("Migration stopped:", error instanceof Error ? error.message : error);
  process.exitCode = 1;
} finally {
  client.release();
  await pool.end();
}
