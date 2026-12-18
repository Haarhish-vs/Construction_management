import { z } from "zod";

import { pagination, text, uuid } from "./common.js";
import { phone } from "./plots.js";

/** Optional text: left out keeps the value, null or empty clears it. */
const optional = <T extends z.ZodType<string, string>>(schema: T) =>
  z
    .union([z.literal("").transform(() => null), schema])
    .nullish()
    .transform((value) => value as string | null | undefined);

const shape = {
  name: text(120),
  phone,
  alternatePhone: optional(phone),
  email: optional(z.string().trim().max(254).pipe(z.email("must be an email address"))),
  address: optional(z.string().trim().max(300)),
  notes: optional(z.string().trim().max(1000)),
};

export const createCustomerBody = z.strictObject(shape);

/** `isActive: false` archives a customer. */
export const updateCustomerBody = z
  .strictObject({ ...shape, isActive: z.boolean() })
  .partial()
  .refine((value) => Object.values(value).some((field) => field !== undefined), "nothing to change");

export const listCustomersQuery = z.strictObject({
  ...pagination.shape,
  search: z.string().trim().max(100).optional(),
  status: z.enum(["active", "archived", "all"]).default("active"),
});

export const linkPlotBody = z.strictObject({ plotId: uuid });
export const unlinkPlotBody = z.strictObject({ newCustomerId: uuid });
export const customerPlotParams = z.strictObject({ id: uuid, plotId: uuid });

export type CreateCustomer = z.infer<typeof createCustomerBody>;
export type UpdateCustomer = z.infer<typeof updateCustomerBody>;
export type ListCustomers = z.infer<typeof listCustomersQuery>;
