import { env } from "../config/env.js";

import bcrypt from "bcrypt";

import { pool } from "../config/database.js";

// Safe to run repeatedly: the database allows one admin row, and an existing row is never changed.
try {
  const email = env.ADMIN_EMAIL.toLowerCase();
  const passwordHash = await bcrypt.hash(env.ADMIN_PASSWORD, env.BCRYPT_SALT_ROUNDS);

  const inserted = await pool.query(
    "insert into public.admins (email, password_hash) values ($1, $2) on conflict do nothing",
    [email, passwordHash],
  );

  if (inserted.rowCount === 1) {
    console.log("Admin account created.");
  } else {
    const existing = await pool.query<{ email: string }>("select email from public.admins");
    if (existing.rows[0]?.email === email) {
      console.log("Admin account already exists. Nothing changed.");
    } else {
      console.error("A different admin already exists. Nothing changed: only one admin is allowed.");
      process.exitCode = 1;
    }
  }
} catch (error) {
  console.error("Admin seeding failed:", error instanceof Error ? error.message : error);
  process.exitCode = 1;
} finally {
  await pool.end();
}
