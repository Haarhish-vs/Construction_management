import { z } from "zod";

// Values copied unchanged from .env.example must not be accepted.
const required = z
  .string({ error: "is required" })
  .min(1, "is required")
  .refine((value) => !/URL_ENCODED_DATABASE_PASSWORD|GENERATE_A_SECURE|CHOOSE_A_STRONG|YOUR_/.test(value), {
    message: "still contains a placeholder value",
  });

// An empty line in .env means "not set".
const optional = <T extends z.ZodType>(type: T) => z.preprocess((value) => (value === "" ? undefined : value), type.optional());

export const serverSchema = z.object({
  NODE_ENV: z.enum(["development", "test", "production"]),
  PORT: z.coerce.number().int().min(1).max(65535).default(5000),
  API_PREFIX: z.string().regex(/^(\/[a-z0-9-]+)+$/i, "must look like /api/v1").default("/api/v1"),
  // Dates are computed for India in code (utils/dates.ts), whatever the host sets here.
  TZ: required,
  LOG_LEVEL: z.enum(["fatal", "error", "warn", "info", "debug", "trace", "silent"]).default("info"),
  CORS_ORIGIN: optional(z.string()),
  // Number of reverse proxies in front of the server, so rate limiting sees the real client address.
  TRUST_PROXY: z.coerce.number().int().min(0).max(5).default(0),
  RATE_LIMIT_WINDOW_MINUTES: z.coerce.number().int().min(1).max(60).default(15),
  RATE_LIMIT_MAX: z.coerce.number().int().min(1).default(300),
  DATABASE_URL: required.regex(/^postgres(ql)?:\/\//, "must be a postgresql:// URL"),
  DATABASE_POOL_MAX: z.coerce.number().int().min(1).max(20).default(10),
  // Not used by the server: all data goes through DATABASE_URL.
  SUPABASE_URL: optional(z.url()),
  SUPABASE_SERVICE_ROLE_KEY: optional(required),
  JWT_SECRET: required.pipe(z.string().min(32, "must be at least 32 characters")),
  JWT_EXPIRES_IN: z.string().regex(/^\d+[smhd]$/, "must look like 12h").default("12h"),
  BCRYPT_SALT_ROUNDS: z.coerce.number().int().min(10).max(15).default(12),
});

/** Needed only by `npm run seed:admin`, so the running server never requires the admin password. */
export const adminSeedSchema = z.object({
  ADMIN_EMAIL: required.pipe(z.email()),
  // bcrypt ignores everything after the first 72 bytes.
  ADMIN_PASSWORD: required.refine(
    (value) => value.length >= 8 && Buffer.byteLength(value) <= 72,
    "must be 8 characters or more and at most 72 bytes",
  ),
});

/** Parses variables and reports names and reasons only, never the values. */
export function parseEnv<T extends z.ZodType>(schema: T, source: NodeJS.ProcessEnv): z.output<T> {
  const result = schema.safeParse(source);
  if (result.success) return result.data;
  const problems = result.error.issues.map((issue) => `  ${issue.path.join(".")}: ${issue.message}`);
  throw new Error(`Invalid environment configuration (backend/.env):\n${problems.join("\n")}`);
}
