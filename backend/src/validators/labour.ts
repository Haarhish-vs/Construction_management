import { z } from "zod";

import { calendarDate, idempotencyKey, money, notFutureDate, pagination, positiveMoney, text, uuid } from "./common.js";
import { phone } from "./plots.js";

/** Optional text: left out keeps the value, null or empty clears it. */
const optional = <T extends z.ZodType<string, string>>(schema: T) =>
  z
    .union([z.literal("").transform(() => null), schema])
    .nullish()
    .transform((value) => value as string | null | undefined);

const workerShape = {
  name: text(120),
  phone: optional(phone),
  address: optional(z.string().trim().max(300)),
  skill: optional(z.string().trim().max(80)),
  /** The usual wage for a full day. 0 means "none": the wage is then typed for each present worker. */
  dailyWage: money,
  joiningDate: optional(calendarDate),
  notes: optional(z.string().trim().max(1000)),
};

export const createWorkerBody = z.strictObject({ ...workerShape, plotId: uuid });

/** `isActive: false` switches a worker off. Nothing is deleted: attendance keeps pointing at them. */
export const updateWorkerBody = z
  .strictObject({ ...workerShape, plotId: uuid, isActive: z.boolean() })
  .partial()
  .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

const range = { from: calendarDate.optional(), to: calendarDate.optional() };

export const listWorkersQuery = z.strictObject({
  ...pagination.shape,
  search: z.string().trim().max(100).optional(),
  status: z.enum(["active", "inactive", "all"]).default("active"),
  plotId: uuid.optional(),
  /** `none` lists only workers without attendance, who can still be moved to another plot. */
  attendance: z.enum(["any", "none"]).default("any"),
  /** `owed` lists only workers with unpaid wages. */
  wages: z.enum(["any", "owed"]).default("any"),
  sort: z.enum(["name", "unpaid"]).default("name"),
});

export const workerAttendanceQuery = z.strictObject({
  ...pagination.shape,
  ...range,
  /** `unpaid` = posted days with wages still to pay, oldest first. */
  state: z.enum(["all", "unpaid"]).default("all"),
  status: z.enum(["posted", "draft", "reversed", "all"]).default("posted"),
});

export const listDaysQuery = z.strictObject({
  ...pagination.shape,
  ...range,
  plotId: uuid.optional(),
  workerId: uuid.optional(),
  status: z.enum(["draft", "posted", "reversed", "all"]).default("all"),
  /** `unpaid` lists posted days with wages still to pay. */
  state: z.enum(["all", "unpaid"]).default("all"),
});

export const summaryQuery = z.strictObject({ plotId: uuid.optional(), workerId: uuid.optional(), ...range });

export const wagesQuery = z.strictObject({
  ...pagination.shape,
  ...range,
  by: z.enum(["day", "month"]).default("day"),
  plotId: uuid.optional(),
  workerId: uuid.optional(),
});

const attendanceLine = z.strictObject({
  workerId: uuid,
  status: z.enum(["full_day", "half_day", "absent"]),
  /** Left out, the wage is the worker's usual wage x 1 (full) or 0.5 (half). Absent is always 0. */
  wage: money.optional(),
  notes: optional(z.string().trim().max(300)),
});

export const dayShape = {
  plotId: uuid,
  date: notFutureDate,
  /** A labour category (Labour, Carpenter Lbr, ...). Left out: "Labour". */
  categoryId: uuid.optional(),
  description: optional(z.string().trim().max(300)),
  notes: optional(z.string().trim().max(1000)),
  paymentTerms: z.enum(["paid_now", "pay_later"]).default("pay_later"),
  lines: z.array(attendanceLine).min(1, "mark at least one worker").max(200),
};

/** `draft` saves for later; `post` posts at once and, when paid now, pays the wages from `accountId`. */
export const createDayBody = z.strictObject({
  ...dayShape,
  action: z.enum(["draft", "post"]).default("draft"),
  accountId: uuid.optional(),
  paymentMethod: z.enum(["cash", "bank", "upi", "cheque", "other"]).optional(),
});

export const postDayBody = z.strictObject({
  accountId: uuid.optional(),
  paymentMethod: z.enum(["cash", "bank", "upi", "cheque", "other"]).optional(),
});

const wagePayment = {
  accountId: uuid,
  paymentDate: notFutureDate.optional(),
  paymentMethod: z.enum(["cash", "bank", "upi", "cheque", "other"]).optional(),
  referenceNumber: optional(z.string().trim().max(100)),
  notes: optional(z.string().trim().max(1000)),
};

/**
 * Pays one worker's unpaid wages (`workerId`, any part of what is owed, oldest days first unless `allocations` is given),
 * or a whole day at once (`dayId`, every worker of that day, nothing yet paid).
 */
export const createWagePaymentBody = z.union([
  z.strictObject({
    ...wagePayment,
    workerId: uuid,
    amount: positiveMoney,
    allocations: z.array(z.strictObject({ expenseId: uuid, amount: positiveMoney })).min(1).max(100).optional(),
  }),
  z.strictObject({ ...wagePayment, dayId: uuid }),
]);

export const listWagePaymentsQuery = z.strictObject({
  ...pagination.shape,
  ...range,
  workerId: uuid.optional(),
  plotId: uuid.optional(),
  status: z.enum(["posted", "reversed", "all"]).default("posted"),
});

export const keyHeaders = z.object({ "idempotency-key": idempotencyKey });

export type CreateWorker = z.infer<typeof createWorkerBody>;
export type UpdateWorker = z.infer<typeof updateWorkerBody>;
export type ListWorkers = z.infer<typeof listWorkersQuery>;
export type WorkerAttendanceQuery = z.infer<typeof workerAttendanceQuery>;
export type ListDays = z.infer<typeof listDaysQuery>;
export type SummaryQuery = z.infer<typeof summaryQuery>;
export type WagesQuery = z.infer<typeof wagesQuery>;
export type CreateDay = z.infer<typeof createDayBody>;
export type PostDay = z.infer<typeof postDayBody>;
export type CreateWagePayment = z.infer<typeof createWagePaymentBody>;
export type ListWagePayments = z.infer<typeof listWagePaymentsQuery>;
export type AttendanceLine = z.infer<typeof attendanceLine>;
