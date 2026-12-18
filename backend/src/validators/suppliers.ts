import { z } from "zod";

import { calendarDate, idempotencyKey, notFutureDate, pagination, positiveMoney, text, uuid } from "./common.js";
import { phone } from "./plots.js";

/** Optional text: left out keeps the value, null or empty clears it. */
const optional = <T extends z.ZodType<string, string>>(schema: T) =>
  z
    .union([z.literal("").transform(() => null), schema])
    .nullish()
    .transform((value) => value as string | null | undefined);

const shape = {
  name: text(120),
  phone: optional(phone),
  alternatePhone: optional(phone),
  email: optional(z.string().trim().max(254).pipe(z.email("must be an email address"))),
  address: optional(z.string().trim().max(300)),
  notes: optional(z.string().trim().max(1000)),
};

export const createSupplierBody = z.strictObject({ ...shape, role: z.enum(["supplier", "contractor"]).default("supplier") });

/** `isActive: false` switches a supplier off. Nothing is deleted: bills and payments keep pointing at them. */
export const updateSupplierBody = z
  .strictObject({ ...shape, isActive: z.boolean() })
  .partial()
  .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const listSuppliersQuery = z.strictObject({
  ...pagination.shape,
  search: z.string().trim().max(100).optional(),
  status: z.enum(["active", "inactive", "all"]).default("active"),
  /** `true` lists only suppliers that are owed money. */
  owing: z.enum(["true", "false"]).default("false").transform((value) => value === "true"),
  sort: z.enum(["name", "outstanding"]).default("name"),
});

export const supplierBillsQuery = z.strictObject({
  ...pagination.shape,
  /** `open` = unpaid or part paid, oldest first. */
  state: z.enum(["open", "paid", "all"]).default("all"),
  from: calendarDate.optional(),
  to: calendarDate.optional(),
});

export const supplierPaymentsQuery = z.strictObject({
  ...pagination.shape,
  status: z.enum(["posted", "reversed", "all"]).default("all"),
  from: calendarDate.optional(),
  to: calendarDate.optional(),
});

export const listPaymentsQuery = z.strictObject({
  ...pagination.shape,
  supplierId: uuid.optional(),
  accountId: uuid.optional(),
  status: z.enum(["posted", "reversed", "all"]).default("posted"),
  from: calendarDate.optional(),
  to: calendarDate.optional(),
  search: z.string().trim().max(100).optional(),
});

export const createPaymentBody = z.strictObject({
  supplierId: uuid,
  accountId: uuid,
  amount: positiveMoney,
  paymentDate: notFutureDate.optional(),
  paymentMethod: z.enum(["cash", "bank", "upi", "cheque", "other"]).optional(),
  referenceNumber: optional(z.string().trim().max(100)),
  notes: optional(z.string().trim().max(1000)),
  /** Left out, the oldest bills are paid first. Given, it must add up to `amount`. */
  allocations: z
    .array(z.strictObject({ expenseId: uuid, amount: positiveMoney }))
    .min(1)
    .max(100)
    .optional(),
});

export const keyHeaders = z.object({ "idempotency-key": idempotencyKey });

export type CreateSupplier = z.infer<typeof createSupplierBody>;
export type UpdateSupplier = z.infer<typeof updateSupplierBody>;
export type ListSuppliers = z.infer<typeof listSuppliersQuery>;
export type SupplierBillsQuery = z.infer<typeof supplierBillsQuery>;
export type SupplierPaymentsQuery = z.infer<typeof supplierPaymentsQuery>;
export type ListPayments = z.infer<typeof listPaymentsQuery>;
export type CreatePayment = z.infer<typeof createPaymentBody>;
