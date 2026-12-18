import { z } from "zod";

import { calendarDate, money, notFutureDate, pagination, text, uuid } from "./common.js";

export const PLOT_STATUSES = ["active", "on_hold", "completed", "cancelled"] as const;
export const PROJECT_STATUSES = ["not_started", "in_progress", "on_hold", "completed", "cancelled"] as const;
export const STAGE_STATUSES = ["pending", "in_progress", "completed", "on_hold", "cancelled"] as const;

/** Optional text: left out keeps the value, null or empty clears it. */
const optionalText = (max: number) =>
  z
    .string()
    .trim()
    .max(max)
    .nullish()
    .transform((value) => (value === "" ? null : value));

/** A mobile or landline number, stored as its digits with an optional leading +. */
export const phone = z
  .string()
  .transform((value) => value.replace(/[\s()-]/g, ""))
  .pipe(z.string().regex(/^\+?\d{7,15}$/, "must be a phone number of 7 to 15 digits"));

// numeric(12,3)
const area = z
  .string({ error: 'must be a text number such as "2400"' })
  .regex(/^(0|[1-9]\d{0,8})(\.\d{1,3})?$/, "must be a number with at most 3 decimals")
  .refine((value) => /[1-9]/.test(value), "must be more than zero");

const plotShape = {
  name: text(80),
  ownerName: text(120),
  ownerPhone: phone,
  location: optionalText(300),
  areaValue: area.nullish(),
  areaUnit: optionalText(20),
  constructionBudget: money.nullish(),
  finalEstimate: money.nullish(),
  status: z.enum(PLOT_STATUSES),
  notes: optionalText(1000),
};

const projectShape = {
  name: text(120),
  description: optionalText(1000),
  startDate: calendarDate.nullish(),
  expectedCompletionDate: calendarDate.nullish(),
  actualCompletionDate: notFutureDate.nullish(),
  status: z.enum(PROJECT_STATUSES),
  notes: optionalText(1000),
};

const stageShape = {
  title: text(120),
  description: optionalText(1000),
  status: z.enum(STAGE_STATUSES),
  progressPercent: z.number().int().min(0).max(100),
  plannedStartDate: calendarDate.nullish(),
  plannedEndDate: calendarDate.nullish(),
  actualStartDate: notFutureDate.nullish(),
  actualEndDate: notFutureDate.nullish(),
  notes: optionalText(1000),
};

/** A change: any of the fields, at least one. */
const change = <T extends z.ZodRawShape>(shape: T) =>
  z
    .strictObject(shape)
    .partial()
    .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const createPlotBody = z.strictObject({ ...plotShape, status: plotShape.status.default("active") });
export const updatePlotBody = change(plotShape);

export const createProjectBody = z.strictObject({
  plotId: uuid,
  ...projectShape,
  status: projectShape.status.default("not_started"),
});
export const updateProjectBody = change(projectShape);

export const createStageBody = z.strictObject({
  ...stageShape,
  status: stageShape.status.default("pending"),
  progressPercent: stageShape.progressPercent.default(0),
});
export const updateStageBody = change(stageShape);

const search = z.string().trim().max(100).optional();

export const listPlotsQuery = z.strictObject({
  ...pagination.shape,
  search,
  status: z.enum(PLOT_STATUSES).optional(),
  // `none` and `any` are about having a project at all.
  project: z.enum(["none", "any", ...PROJECT_STATUSES]).optional(),
});
export const listProjectsQuery = z.strictObject({
  ...pagination.shape,
  search,
  status: z.enum(PROJECT_STATUSES).optional(),
  plotId: uuid.optional(),
});
export const ownersQuery = z.strictObject({ search });

export const idParams = z.strictObject({ id: uuid });
export const stageParams = z.strictObject({ id: uuid, stageId: uuid });

export type CreatePlot = z.infer<typeof createPlotBody>;
export type UpdatePlot = z.infer<typeof updatePlotBody>;
export type CreateProject = z.infer<typeof createProjectBody>;
export type UpdateProject = z.infer<typeof updateProjectBody>;
export type CreateStage = z.infer<typeof createStageBody>;
export type UpdateStage = z.infer<typeof updateStageBody>;
export type ListPlots = z.infer<typeof listPlotsQuery>;
export type ListProjects = z.infer<typeof listProjectsQuery>;
