// Loads backend/.env before anything else reads process.env. Import this module first.
import { config } from "dotenv";
import { z } from "zod";

config({ path: new URL("../../.env", import.meta.url), quiet: true });

// Values copied unchanged from .env.example must not be accepted.
const required = z
  .string({ error: "is required" })
  .min(1, "is required")
  .refine((value) => !/URL_ENCODED_DATABASE_PASSWORD|GENERATE_A_SECURE|CHOOSE_A_STRONG|YOUR_/.test(value), {
    message: "still contains a placeholder value",
  });

const schema = z.object({
  NODE_ENV: z.enum(["development", "test", "production"]),
  PORT: z.coerce.number().int().min(1).max(65535),
  API_PREFIX: z.string().regex(/^(\/[a-z0-9-]+)+$/i, "must look like /api/v1"),
  TZ: required,
  LOG_LEVEL: z.enum(["fatal", "error", "warn", "info", "debug", "trace", "silent"]).default("info"),
  CORS_ORIGIN: z.string().optional(),
  DATABASE_URL: required.regex(/^postgres(ql)?:\/\//, "must be a postgresql:// URL"),
  SUPABASE_URL: required.pipe(z.url()),
  SUPABASE_SERVICE_ROLE_KEY: required,
  ADMIN_EMAIL: required.pipe(z.email()),
  // bcrypt ignores everything after the first 72 bytes.
  ADMIN_PASSWORD: required.refine(
    (value) => value.length >= 8 && Buffer.byteLength(value) <= 72,
    "must be 8 characters or more and at most 72 bytes",
  ),
  JWT_SECRET: required.pipe(z.string().min(32, "must be at least 32 characters")),
  JWT_EXPIRES_IN: z.string().regex(/^\d+[smhd]$/, "must look like 12h"),
  BCRYPT_SALT_ROUNDS: z.coerce.number().int().min(10).max(15),
});

const result = schema.safeParse(process.env);

if (!result.success) {
  // Report variable names and reasons only, never the values.
  const problems = result.error.issues.map((issue) => `  ${issue.path.join(".")}: ${issue.message}`);
  console.error(`Invalid environment configuration (backend/.env):\n${problems.join("\n")}`);
  process.exit(1);
}

export const env = result.data;
