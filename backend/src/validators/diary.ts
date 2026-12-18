import { z } from "zod";

import { calendarDate, notFutureDate, pagination, uuid } from "./common.js";

/** Optional text: left out keeps the value, null or empty clears it. */
const optional = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .nullish()
    .transform((value) => (value === "" ? null : value));

const content = {
  title: optional(150),
  workCompleted: optional(3000),
  issues: optional(3000),
  nextDayPlan: optional(3000),
  notes: optional(3000),
};

export const CONTENT_FIELDS = ["title", "workCompleted", "issues", "nextDayPlan", "notes"] as const;
export const EMPTY_ENTRY = "Write something: a title, the work done, issues, the plan for tomorrow or notes";

/** A diary entry is for one plot and one day that has begun. Something must be written. */
export const createDiaryBody = z
  .strictObject({ plotId: uuid, date: notFutureDate, ...content })
  .refine((value) => CONTENT_FIELDS.some((field) => value[field]), EMPTY_ENTRY);

/** Any of the fields, at least one. The plot cannot change: the entry stays with the plot it was written for. */
export const updateDiaryBody = z
  .strictObject({ date: notFutureDate, ...content })
  .partial()
  .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const listDiaryQuery = z
  .strictObject({
    ...pagination.shape,
    plotId: uuid.optional(),
    from: calendarDate.optional(),
    to: calendarDate.optional(),
    search: z.string().trim().max(100).optional(),
  })
  .refine((value) => !value.from || !value.to || value.from <= value.to, {
    message: "'from' cannot be after 'to'",
    path: ["from"],
  });

export type CreateDiary = z.infer<typeof createDiaryBody>;
export type UpdateDiary = z.infer<typeof updateDiaryBody>;
export type ListDiary = z.infer<typeof listDiaryQuery>;
