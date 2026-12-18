import { Router } from "express";

import { customersController } from "../controllers/customers.controller.js";
import { validate } from "../middleware/validate.js";
import type { CustomersService } from "../services/customers.service.js";
import {
  createCustomerBody,
  customerPlotParams,
  linkPlotBody,
  listCustomersQuery,
  unlinkPlotBody,
  updateCustomerBody,
} from "../validators/customers.js";
import { idParams } from "../validators/plots.js";

// Customers are archived, never deleted: there is no DELETE.

/** Mounted behind `requireAdmin`. */
export function customerRoutes(customers: CustomersService) {
  const controller = customersController(customers);
  return Router()
    .get("/", validate({ query: listCustomersQuery }), controller.list)
    .post("/", validate({ body: createCustomerBody }), controller.create)
    .get("/:id", validate({ params: idParams }), controller.customer)
    .patch("/:id", validate({ params: idParams, body: updateCustomerBody }), controller.update)
    .post("/:id/plots", validate({ params: idParams, body: linkPlotBody }), controller.linkPlot)
    .post(
      "/:id/plots/:plotId/unlink",
      validate({ params: customerPlotParams, body: unlinkPlotBody }),
      controller.unlinkPlot,
    );
}
