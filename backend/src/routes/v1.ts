import { Router } from "express";

import type { HealthService } from "../services/health.service.js";
import { healthRoutes } from "./health.routes.js";

export interface Services {
  health: HealthService;
}

/** Version 1 of the API. Feature modules mount their routers here, behind authentication. */
export function v1Routes(services: Services) {
  const router = Router();
  router.use("/health", healthRoutes(services.health));
  return router;
}
