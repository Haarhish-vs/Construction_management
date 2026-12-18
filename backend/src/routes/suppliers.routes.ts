import { Router } from "express";

import { paymentsController, suppliersController } from "../controllers/suppliers.controller.js";
import { validate } from "../middleware/validate.js";
import type { PaymentsService } from "../services/payments.service.js";
import type { SuppliersService } from "../services/suppliers.service.js";
import { idParams } from "../validators/plots.js";
import {
  createPaymentBody,
  createSupplierBody,
  keyHeaders,
  listPaymentsQuery,
  listSuppliersQuery,
  supplierBillsQuery,
  supplierPaymentsQuery,
  updateSupplierBody,
} from "../validators/suppliers.js";

// Suppliers are switched off, never deleted, and payments are cancelled, never deleted: there is no DELETE.

/** Mounted behind `requireAdmin`. */
export function supplierRoutes(suppliers: SuppliersService) {
  const controller = suppliersController(suppliers);
  return Router()
    .get("/", validate({ query: listSuppliersQuery }), controller.list)
    .post("/", validate({ body: createSupplierBody }), controller.create)
    .get("/:id", validate({ params: idParams }), controller.detail)
    .patch("/:id", validate({ params: idParams, body: updateSupplierBody }), controller.update)
    .get("/:id/bills", validate({ params: idParams, query: supplierBillsQuery }), controller.bills)
    .get("/:id/payments", validate({ params: idParams, query: supplierPaymentsQuery }), controller.payments);
}

/** Mounted behind `requireAdmin`. Every write needs an `Idempotency-Key` header. */
export function paymentRoutes(payments: PaymentsService) {
  const controller = paymentsController(payments);
  return Router()
    .get("/", validate({ query: listPaymentsQuery }), controller.list)
    .post("/", validate({ body: createPaymentBody, headers: keyHeaders }), controller.create)
    .get("/:id", validate({ params: idParams }), controller.detail)
    .post("/:id/cancel", validate({ params: idParams, headers: keyHeaders }), controller.cancel);
}
