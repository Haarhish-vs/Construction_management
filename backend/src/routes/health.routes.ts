import { Router } from "express";

import { healthController } from "../controllers/health.controller.js";
import type { HealthService } from "../services/health.service.js";

export function healthRoutes(service: HealthService) {
  const controller = healthController(service);
  return Router().get("/", controller.live).get("/database", controller.database);
}
