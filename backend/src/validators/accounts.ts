import { z } from "zod";

import { idempotencyKey, money, notFutureDate, pagination, positiveMoney, text, uuid } from "./common.js";

export const ACCOUNT_TYPES = ["cash", "bank", "upi"] as const;

const optionalText = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .nullish()
    .transform((value) => (value === "" ? null : value));

const shape = {
  name: text(80),
  type: z.enum(ACCOUNT_TYPES),
  institutionName: optionalText(120),
  accountReference: optionalText(60),
  notes: optionalText(500),
  openingBalance: money,
  openingDate: notFutureDate,
};

export const createAccountBody = z.strictObject({
  ...shape,
  openingBalance: shape.openingBalance.default("0.00"),
  openingDate: shape.openingDate.optional(),
  institutionName: shape.institutionName.optional(),
  accountReference: shape.accountReference.optional(),
  notes: shape.notes.optional(),
});

/** Any of the fields, at least one. The database refuses a type or opening balance change once the account has entries. */
export const updateAccountBody = z
  .strictObject({ ...shape, isActive: z.boolean() })
  .partial()
  .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const listAccountsQuery = z.strictObject({
  status: z.enum(["active", "inactive", "all"]).default("all"),
  search: z.string().trim().max(100).optional(),
});

const date = notFutureDate.optional();
const note = optionalText(300).optional();

export const moneyInBody = z.strictObject({
  accountId: uuid,
  amount: positiveMoney,
  source: text(120),
  date,
  notes: note,
});

export const transferBody = z
  .strictObject({ fromAccountId: uuid, toAccountId: uuid, amount: positiveMoney, date, notes: note })
  .refine((value) => value.fromAccountId !== value.toAccountId, {
    message: "choose two different accounts",
    path: ["toAccountId"],
  });

export const adjustmentBody = z.strictObject({
  accountId: uuid,
  direction: z.enum(["increase", "decrease"]),
  amount: positiveMoney,
  reason: text(200),
  date,
});

export const transactionsQuery = z.strictObject({
  ...pagination.shape,
  accountId: uuid.optional(),
  kind: z.enum(["money_in", "account_transfer", "balance_adjustment"]).optional(),
  status: z.enum(["posted", "reversed", "all"]).default("all"),
});

export const keyHeaders = z.object({ "idempotency-key": idempotencyKey });

export type CreateAccount = z.infer<typeof createAccountBody>;
export type UpdateAccount = z.infer<typeof updateAccountBody>;
export type ListAccounts = z.infer<typeof listAccountsQuery>;
export type MoneyIn = z.infer<typeof moneyInBody>;
export type Transfer = z.infer<typeof transferBody>;
export type Adjustment = z.infer<typeof adjustmentBody>;
export type TransactionsQuery = z.infer<typeof transactionsQuery>;
