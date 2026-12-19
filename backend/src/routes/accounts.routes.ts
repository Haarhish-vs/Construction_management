import { Router } from "express";

import { accountsController } from "../controllers/accounts.controller.js";
import { validate } from "../middleware/validate.js";
import type { AccountsService } from "../services/accounts.service.js";
import {
  adjustmentBody,
  createAccountBody,
  keyHeaders,
  listAccountsQuery,
  moneyInBody,
  transactionsQuery,
  transferBody,
  updateAccountBody,
} from "../validators/accounts.js";
import { idParams } from "../validators/plots.js";

// An account is switched off, never deleted; money movements are cancelled, never edited or deleted. Customer payments
// and collections do not exist here: "money in" only records money the business puts in or receives from its own sources.

/** Mounted behind `requireAdmin`. */
export function accountRoutes(accounts: AccountsService) {
  const controller = accountsController(accounts);
  return Router()
    .get("/", validate({ query: listAccountsQuery }), controller.list)
    .post("/", validate({ body: createAccountBody }), controller.create)
    .get("/transactions", validate({ query: transactionsQuery }), controller.transactions)
    .post("/money-in", validate({ body: moneyInBody, headers: keyHeaders }), controller.moneyIn)
    .post("/transfers", validate({ body: transferBody, headers: keyHeaders }), controller.transfer)
    .post("/adjustments", validate({ body: adjustmentBody, headers: keyHeaders }), controller.adjust)
    .post("/transactions/:id/cancel", validate({ params: idParams, headers: keyHeaders }), controller.cancel)
    .get("/:id", validate({ params: idParams }), controller.detail)
    .patch("/:id", validate({ params: idParams, body: updateAccountBody }), controller.update);
}
