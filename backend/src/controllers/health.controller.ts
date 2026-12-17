import type { RequestHandler } from "express";

import type { HealthService } from "../services/health.service.js";
import { sendSuccess } from "../utils/response.js";

// Controllers translate HTTP to service calls and nothing else. Express 5 forwards rejected promises.
export function healthController(service: HealthService) {
  const live: RequestHandler = (_request, response) => {
    sendSuccess(response, { status: "ok", uptimeSeconds: Math.round(process.uptime()) });
  };
  const database: RequestHandler = async (_request, response) => {
    sendSuccess(response, await service.database());
  };
  return { live, database };
}
