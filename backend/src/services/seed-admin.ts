import { env } from "../config/env.js";

import bcrypt from "bcrypt";

import { pool } from "../config/database.js";
import { adminSeedSchema, parseEnv } from "../config/env-schema.js";

// Safe to run repeatedly: the database allows one admin row, and an existing row is never changed.
try {
  const guard = await pool.query<{ index: string | null }>(
    "select to_regclass('public.admin_users_single_row')::text as index",
  );
  if (!guard.rows[0]?.index) throw new Error("The single-admin rule is missing. Run the migrations first.");

  const seed = parseEnv(adminSeedSchema, process.env);
  const email = seed.ADMIN_EMAIL.toLowerCase();
  const passwordHash = await bcrypt.hash(seed.ADMIN_PASSWORD, env.BCRYPT_SALT_ROUNDS);

  const inserted = await pool.query(
    "insert into public.admin_users (email, password_hash) values ($1, $2) on conflict do nothing",
    [email, passwordHash],
  );

  const { rows } = await pool.query<{ email: string; password_hash: string; is_active: boolean }>(
    "select email, password_hash, is_active from public.admin_users",
  );
  const admin = rows[0];

  if (!admin || admin.email.toLowerCase() !== email) {
    console.error("A different admin already exists. Nothing changed: only one admin is allowed.");
    process.exitCode = 1;
  } else {
    console.log(inserted.rowCount === 1 ? "Admin account created." : "Admin account already exists. Nothing changed.");
    const matches = await bcrypt.compare(seed.ADMIN_PASSWORD, admin.password_hash);
    console.log(`Active: ${admin.is_active ? "yes" : "no"}. Password in .env matches: ${matches ? "yes" : "no"}.`);
    if (!matches || !admin.is_active) process.exitCode = 1;
  }
} catch (error) {
  console.error("Admin seeding failed:", error instanceof Error ? error.message : error);
  process.exitCode = 1;
} finally {
  await pool.end();
}
