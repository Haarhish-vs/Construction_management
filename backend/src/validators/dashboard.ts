import { z } from "zod";

import { calendarDate, pagination } from "./common.js";

export const PERIODS = ["all", "today", "month", "year", "custom"] as const;
export type PeriodKey = (typeof PERIODS)[number];

const periodShape = {
  period: z.enum(PERIODS).default("all"),
  from: calendarDate.optional(),
  to: calendarDate.optional(),
};

// A custom period needs both ends; the named ones work out their own.
const withDates = <T extends z.ZodType<{ period: PeriodKey; from?: string; to?: string }>>(schema: T) =>
  schema.superRefine(({ period, from, to }, context) => {
    const issue = (path: string, message: string) => context.addIssue({ code: "custom", path: [path], message });
    if (period !== "custom") {
      if (from) issue("from", "is used only with period=custom");
      if (to) issue("to", "is used only with period=custom");
    } else {
      if (!from) issue("from", "is required");
      if (!to) issue("to", "is required");
      if (from && to && from > to) issue("to", "cannot be before from");
    }
  });

export const overviewQuery = withDates(z.strictObject(periodShape));
export const transactionsQuery = withDates(z.strictObject({ ...periodShape, ...pagination.shape }));
export const upcomingQuery = z.strictObject(pagination.shape);
