import { z } from "zod";

export const loginBody = z.strictObject({
  email: z
    .string({ error: "is required" })
    .trim()
    .toLowerCase()
    .min(1, "is required")
    .max(254)
    .pipe(z.email("must be a valid email address")),
  // Not trimmed: spaces can be part of a password. bcrypt ignores everything after 72 bytes.
  password: z
    .string({ error: "is required" })
    .min(1, "is required")
    .refine((value) => Buffer.byteLength(value) <= 72, "is too long"),
});
