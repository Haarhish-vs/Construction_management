import { pool } from "../config/database.js";

try {
  const { rows } = await pool.query<{ database: string; admins: string | null }>(
    "select current_database() as database, to_regclass('public.admins')::text as admins",
  );
  console.log(`Connected to database "${rows[0]?.database}".`);
  console.log(rows[0]?.admins ? "Admins table: present." : "Admins table: missing. Apply database/migrations first.");
} catch (error) {
  console.error("Database connection failed:", error instanceof Error ? error.message : error);
  process.exitCode = 1;
} finally {
  await pool.end();
}
