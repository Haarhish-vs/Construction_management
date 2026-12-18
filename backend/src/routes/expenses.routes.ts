import { Router } from "express";

import { expensesController } from "../controllers/expenses.controller.js";
import { validate } from "../middleware/validate.js";
import type { ExpensesService } from "../services/expenses.service.js";
import {
  createExpenseBody,
  keyHeaders,
  listExpensesQuery,
  postExpenseBody,
  summaryQuery,
  updateDraftBody,
  updatePostedBody,
} from "../validators/expenses.js";
import { idParams } from "../validators/plots.js";

// An expense is cancelled (posted) or deleted (draft), never both and never silently: there is no other way out.

/** Mounted behind `requireAdmin`. Every money write needs an `Idempotency-Key` header. */
export function expenseRoutes(expenses: ExpensesService) {
  const controller = expensesController(expenses);
  // A draft takes every field; a posted expense takes only its text fields. The service tells them apart.
  const editBody = updateDraftBody.or(updatePostedBody);
  return Router()
    .get("/", validate({ query: listExpensesQuery }), controller.list)
    .get("/summary", validate({ query: summaryQuery }), controller.summary)
    .get("/options", controller.options)
    .post("/", validate({ body: createExpenseBody, headers: keyHeaders }), controller.create)
    .get("/:id", validate({ params: idParams }), controller.detail)
    .patch("/:id", validate({ params: idParams, body: editBody, headers: keyHeaders }), controller.update)
    .post("/:id/post", validate({ params: idParams, body: postExpenseBody, headers: keyHeaders }), controller.post)
    .post("/:id/cancel", validate({ params: idParams, headers: keyHeaders }), controller.cancel)
    .delete("/:id", validate({ params: idParams }), controller.discard);
}
