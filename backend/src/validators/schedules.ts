import { z } from "zod";

import { todayInIndia } from "../utils/dates.js";
import { calendarDate, money, pagination, uuid } from "./common.js";

export const KINDS = ["construction_activity", "site_visit", "inspection", "task"] as const;
export const PRIORITIES = ["low", "normal", "high"] as const;
export const RECURRENCES = ["none", "daily", "weekly", "monthly"] as const;
export const VIEWS = ["upcoming", "overdue", "completed", "cancelled", "all"] as const;

const futureOrToday = calendarDate.refine((value) => value >= todayInIndia(), "cannot be in the past");

/** A wall-clock time in India as HH:MM. null (or left out) means "all day". */
const time = z
  .string()
  .regex(/^([01]\d|2[0-3]):[0-5]\d$/, "must be a time as HH:MM")
  .nullish();

const optionalText = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .nullish()
    .transform((value) => (value === "" ? null : value));

const title = z.string().trim().min(1, "is required").max(150);

const shape = {
  title,
  description: optionalText(2000),
  kind: z.enum(KINDS),
  plotId: uuid.nullish(),
  dueDate: futureOrToday,
  dueTime: time,
  priority: z.enum(PRIORITIES),
  recurrence: z.enum(RECURRENCES),
  recurrenceUntil: calendarDate.nullish(),
  remindBeforeMinutes: z.number().int().min(0).max(10080),
};

export const createScheduleBody = z
  .strictObject({
    ...shape,
    description: shape.description.optional(),
    kind: shape.kind.default("task"),
    priority: shape.priority.default("normal"),
    recurrence: shape.recurrence.default("none"),
    remindBeforeMinutes: shape.remindBeforeMinutes.default(0),
  })
  .refine((v) => v.recurrence !== "none" || !v.recurrenceUntil, {
    message: "only a repeating schedule has an end date",
    path: ["recurrenceUntil"],
  })
  .refine((v) => !v.recurrenceUntil || v.recurrenceUntil >= v.dueDate, {
    message: "cannot be before the first date",
    path: ["recurrenceUntil"],
  });

// An edit may leave a date that is already past as it is, so the date rule is checked in the service.
export const updateScheduleBody = z
  .strictObject({
    title: shape.title,
    description: shape.description,
    kind: shape.kind,
    plotId: shape.plotId,
    dueDate: calendarDate,
    dueTime: shape.dueTime,
    priority: shape.priority,
    recurrence: shape.recurrence,
    recurrenceUntil: shape.recurrenceUntil,
    remindBeforeMinutes: shape.remindBeforeMinutes,
    amount: money,
  })
  .partial()
  .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const rescheduleBody = z.strictObject({ dueDate: futureOrToday, dueTime: time });

export const createSupplierReminderBody = z.strictObject({
  supplierId: uuid,
  amount: money.refine((value) => /[1-9]/.test(value), "must be more than zero"),
  dueDate: futureOrToday,
  description: optionalText(500).optional(),
});

export const listSchedulesQuery = z
  .strictObject({
    ...pagination.shape,
    view: z.enum(VIEWS).default("all"),
    kind: z.enum([...KINDS, "supplier_due"]).optional(),
    plotId: z.union([uuid, z.literal("general")]).optional(),
    priority: z.enum(PRIORITIES).optional(),
    from: calendarDate.optional(),
    to: calendarDate.optional(),
    search: z.string().trim().max(100).optional(),
  })
  .refine((value) => !value.from || !value.to || value.from <= value.to, {
    message: "'from' cannot be after 'to'",
    path: ["from"],
  });

export const occurrencesQuery = z
  .strictObject({
    from: calendarDate,
    to: calendarDate,
    plotId: z.union([uuid, z.literal("general")]).optional(),
  })
  .refine((value) => value.from <= value.to, { message: "'from' cannot be after 'to'", path: ["from"] })
  .refine(
    (value) => (Date.parse(value.to) - Date.parse(value.from)) / 86_400_000 <= 93,
    { message: "ask for at most 93 days", path: ["to"] },
  );

export type CreateSchedule = z.infer<typeof createScheduleBody>;
export type UpdateSchedule = z.infer<typeof updateScheduleBody>;
export type Reschedule = z.infer<typeof rescheduleBody>;
export type CreateSupplierReminder = z.infer<typeof createSupplierReminderBody>;
export type ListSchedules = z.infer<typeof listSchedulesQuery>;
export type OccurrencesQuery = z.infer<typeof occurrencesQuery>;
