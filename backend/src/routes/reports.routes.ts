import { Router } from "express";

import { reportsController } from "../controllers/reports.controller.js";
import { validate } from "../middleware/validate.js";
import type { ReportsService } from "../services/reports.service.js";
import { idParams } from "../validators/plots.js";
import { accountsReportQuery, reconciliationQuery, seriesQuery, statementQuery } from "../validators/reports.js";

// Reports only read. Nothing here writes, posts or cancels anything.

/** Mounted behind `requireAdmin`. */
export function reportsRoutes(reports: ReportsService) {
  const controller = reportsController(reports);
  return Router()
    .get("/expenses/series", validate({ query: seriesQuery }), controller.series)
    .get("/reconciliation", validate({ query: reconciliationQuery }), controller.reconciliation)
    .get("/accounts", validate({ query: accountsReportQuery }), controller.accounts)
    .get("/accounts/:id/statement", validate({ params: idParams, query: statementQuery }), controller.statement);
}
