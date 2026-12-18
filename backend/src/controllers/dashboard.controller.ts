import type { RequestHandler } from "express";

import type { DashboardService } from "../services/dashboard.service.js";
import { sendSuccess } from "../utils/response.js";

export const dashboardController = (dashboard: DashboardService) => ({
  overview: (async (_request, response) => {
    sendSuccess(response, await dashboard.overview(response.locals.input.query));
  }) satisfies RequestHandler,

  transactions: (async (_request, response) => {
    const { items, meta } = await dashboard.transactions(response.locals.input.query);
    sendSuccess(response, items, 200, meta);
  }) satisfies RequestHandler,

  upcoming: (async (_request, response) => {
    const { items, meta } = await dashboard.upcoming(response.locals.input.query);
    sendSuccess(response, items, 200, meta);
  }) satisfies RequestHandler,
});
