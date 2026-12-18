import { z } from "zod";

import { calendarDate, idempotencyKey, money, notFutureDate, pagination, text, uuid } from "./common.js";

// Quantity is numeric(12,3) and must be above zero; rate is a non-negative amount.
const quantity = z
  .string({ error: 'must be a text quantity such as "12.5"' })
  .regex(/^(0|[1-9]\d{0,8})(\.\d{1,3})?$/, "must be a number with at most 3 decimals")
  .refine((value) => /[1-9]/.test(value), "must be more than zero");

/** Optional text: left out keeps the value, null or empty clears it. */
const optional = (max: number) =>
  z
    .union([z.literal("").transform(() => null), z.string().trim().max(max)])
    .nullish()
    .transform((value) => value as string | null | undefined);

const item = z.strictObject({
  categoryId: uuid,
  materialId: uuid.nullish(),
  /** Defaults to the material, or else the category, name. */
  description: optional(200),
  quantity,
  unit: optional(20),
  rate: money,
});

const expenseShape = {
  /** `null` is a general company expense, which belongs to no plot. */
  plotId: uuid.nullable(),
  expenseDate: notFutureDate,
  description: text(500),
  partyId: uuid.nullish(),
  invoiceNumber: optional(60),
  invoiceDate: notFutureDate.nullish(),
  notes: optional(1000),
  paymentTerms: z.enum(["paid_now", "pay_later"]),
  /** Paid now: the account the money leaves. Its type decides the method unless a bank account is paid by cheque. */
  accountId: uuid.nullish(),
  paymentMethod: z.enum(["cash", "bank", "upi", "cheque"]).nullish(),
  items: z.array(item).min(1, "needs at least one item").max(50),
};

/** `action: "draft"` saves without any effect on totals or accounts; `"post"` makes it count. */
export const createExpenseBody = z.strictObject({ ...expenseShape, action: z.enum(["draft", "post"]).default("post") });

/** A draft is replaced as a whole; a posted expense takes only the four text fields (financial_logic.md 3.7). */
export const updateDraftBody = z.strictObject({ ...expenseShape, action: z.enum(["draft", "post"]).default("draft") });
export const updatePostedBody = z
  .strictObject({
    description: text(500),
    invoiceNumber: optional(60),
    invoiceDate: calendarDate.nullish(),
    notes: optional(1000),
  })
  .partial()
  .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const postExpenseBody = z.strictObject({
  accountId: uuid.nullish(),
  paymentMethod: z.enum(["cash", "bank", "upi", "cheque"]).nullish(),
});

export const keyHeaders = z.object({ "idempotency-key": idempotencyKey });

const filters = {
  /** `general` lists company expenses without a plot. */
  plotId: z.union([uuid, z.literal("general")]).optional(),
  categoryId: uuid.optional(),
  materialId: uuid.optional(),
  partyId: uuid.optional(),
  from: calendarDate.optional(),
  to: calendarDate.optional(),
};
const range = (value: { from?: string; to?: string }) => !value.from || !value.to || value.from <= value.to;

export const listExpensesQuery = z
  .strictObject({
    ...pagination.shape,
    ...filters,
    search: z.string().trim().max(100).optional(),
    status: z.enum(["draft", "posted", "reversed", "all"]).default("posted"),
    paymentTerms: z.enum(["paid_now", "pay_later"]).optional(),
  })
  .refine(range, { message: "from must not be after to", path: ["from"] });

export const summaryQuery = z
  .strictObject({ plotId: filters.plotId, from: filters.from, to: filters.to })
  .refine(range, { message: "from must not be after to", path: ["from"] });

export type CreateExpense = z.infer<typeof createExpenseBody>;
export type UpdateDraft = z.infer<typeof updateDraftBody>;
export type UpdatePosted = z.infer<typeof updatePostedBody>;
export type PostExpense = z.infer<typeof postExpenseBody>;
export type ListExpenses = z.infer<typeof listExpensesQuery>;
export type SummaryQuery = z.infer<typeof summaryQuery>;
export type ExpenseItem = z.infer<typeof item>;
