import { z } from "zod";

import { pagination, text, uuid } from "./common.js";

export const CATEGORY_TYPES = ["material", "labour", "other"] as const;

/** A unit as printed on a bill: "bags", "kg", "nos". Empty clears it. */
const unit = z
  .string()
  .trim()
  .max(20)
  .nullish()
  .transform((value) => (value === "" ? null : value));

const categoryShape = { name: text(80), type: z.enum(CATEGORY_TYPES) };
const materialShape = { name: text(120), categoryId: uuid, unit };

/** A change: any of the fields, at least one. */
const change = <T extends z.ZodRawShape>(shape: T) =>
  z
    .strictObject({ ...shape, isActive: z.boolean() })
    .partial()
    .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const createCategoryBody = z.strictObject(categoryShape);
export const updateCategoryBody = change(categoryShape);
export const createMaterialBody = z.strictObject(materialShape);
export const updateMaterialBody = change(materialShape);

const status = z.enum(["active", "inactive", "all"]).default("all");
const search = z.string().trim().max(100).optional();

export const listCategoriesQuery = z.strictObject({
  ...pagination.shape,
  search,
  status,
  type: z.enum(CATEGORY_TYPES).optional(),
});
export const listMaterialsQuery = z.strictObject({ ...pagination.shape, search, status, categoryId: uuid.optional() });

export type CreateCategory = z.infer<typeof createCategoryBody>;
export type UpdateCategory = z.infer<typeof updateCategoryBody>;
export type CreateMaterial = z.infer<typeof createMaterialBody>;
export type UpdateMaterial = z.infer<typeof updateMaterialBody>;
export type ListCategories = z.infer<typeof listCategoriesQuery>;
export type ListMaterials = z.infer<typeof listMaterialsQuery>;
