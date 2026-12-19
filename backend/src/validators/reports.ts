import { z } from "zod";

import { calendarDate, pagination, uuid } from "./common.js";

const range = (value: { from?: string; to?: string }) => !value.from || !value.to || value.from <= value.to;
const rangeError = { message: "'from' cannot be after 'to'", path: ["from"] };

const plotId = z.union([uuid, z.literal("general")]).optional();

/** The expenses by day or by month, for a plot, the company ("general") or everything. At most a year of days. */
export const seriesQuery = z
  .strictObject({
    by: z.enum(["day", "month"]).default("day"),
    plotId,
    from: calendarDate.optional(),
    to: calendarDate.optional(),
  })
  .refine(range, rangeError)
  .refine(
    (v) => v.by === "month" || !v.from || !v.to || (Date.parse(v.to) - Date.parse(v.from)) / 86_400_000 <= 366,
    { message: "ask for at most 366 days, or by month", path: ["to"] },
  );

export const reconciliationQuery = z.strictObject({ from: calendarDate.optional(), to: calendarDate.optional() }).refine(range, rangeError);

export const accountsReportQuery = z.strictObject({ from: calendarDate.optional(), to: calendarDate.optional() }).refine(range, rangeError);

export const statementQuery = z
  .strictObject({ ...pagination.shape, from: calendarDate.optional(), to: calendarDate.optional() })
  .refine(range, rangeError);

export type SeriesQuery = z.infer<typeof seriesQuery>;
export type ReconciliationQuery = z.infer<typeof reconciliationQuery>;
export type AccountsReportQuery = z.infer<typeof accountsReportQuery>;
export type StatementQuery = z.infer<typeof statementQuery>;
