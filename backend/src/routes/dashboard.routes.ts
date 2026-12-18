import { Router } from "express";

import { dashboardController } from "../controllers/dashboard.controller.js";
import { validate } from "../middleware/validate.js";
import type { DashboardService } from "../services/dashboard.service.js";
import { overviewQuery, transactionsQuery, upcomingQuery } from "../validators/dashboard.js";

/** Read only. Mounted behind `requireAdmin`. */
export function dashboardRoutes(dashboard: DashboardService) {
  const controller = dashboardController(dashboard);
  return Router()
    .use((_request, response, next) => {
      response.setHeader("Cache-Control", "no-store");
      next();
    })
    .get("/", validate({ query: overviewQuery }), controller.overview)
    .get("/transactions", validate({ query: transactionsQuery }), controller.transactions)
    .get("/upcoming", validate({ query: upcomingQuery }), controller.upcoming);
}
