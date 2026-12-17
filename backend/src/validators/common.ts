// Shared request field rules. Feature modules build their schemas from these.
import { z } from "zod";

import { todayInIndia } from "../utils/dates.js";

export const uuid = z.uuid();

/** Trimmed, non-empty text. Never use it for passwords. */
export const text = (max = 500) => z.string().trim().min(1, "is required").max(max);

// Money is sent as text ("1250.50"), so it never passes through floating point. Matches numeric(14,2).
export const money = z
  .string({ error: 'must be a text amount such as "1250.50"' })
  .regex(/^(0|[1-9]\d{0,11})(\.\d{1,2})?$/, "must be a non-negative amount with at most 2 decimals");

export const positiveMoney = money.refine((value) => /[1-9]/.test(value), "must be more than zero");

export const calendarDate = z.iso.date("must be a date as YYYY-MM-DD");

export const notFutureDate = calendarDate.refine((value) => value <= todayInIndia(), "cannot be in the future");

export const pagination = z.object({
  page: z.coerce.number().int().min(1).default(1),
  limit: z.coerce.number().int().min(1).max(100).default(25),
});

/** Header `Idempotency-Key`, required on every money write. */
export const idempotencyKey = z.string().regex(/^[A-Za-z0-9_-]{8,128}$/, "must be 8 to 128 letters, digits, - or _");
