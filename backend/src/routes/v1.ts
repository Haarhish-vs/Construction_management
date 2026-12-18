import { Router } from "express";

import type { AuthService } from "../services/auth.service.js";
import type { CustomersService } from "../services/customers.service.js";
import { requireAdmin } from "../middleware/require-admin.js";
import type { DashboardService } from "../services/dashboard.service.js";
import type { HealthService } from "../services/health.service.js";
import type { PlotsService } from "../services/plots.service.js";
import { authRoutes } from "./auth.routes.js";
import { customerRoutes } from "./customers.routes.js";
import { dashboardRoutes } from "./dashboard.routes.js";
import { healthRoutes } from "./health.routes.js";
import { plotRoutes, projectRoutes } from "./plots.routes.js";

export interface Services {
  health: HealthService;
  auth: AuthService;
  dashboard: DashboardService;
  plots: PlotsService;
  customers: CustomersService;
}

/** Version 1 of the API. Feature modules mount their routers here, behind `requireAdmin`. */
export function v1Routes(services: Services) {
  const router = Router();
  router.use("/health", healthRoutes(services.health));
  router.use("/auth", authRoutes(services.auth));
  router.use("/dashboard", requireAdmin(services.auth), dashboardRoutes(services.dashboard));
  router.use("/plots", requireAdmin(services.auth), plotRoutes(services.plots));
  router.use("/projects", requireAdmin(services.auth), projectRoutes(services.plots));
  router.use("/customers", requireAdmin(services.auth), customerRoutes(services.customers));
  return router;
}
