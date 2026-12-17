import express, { Router } from "express";
import type { Logger } from "pino";

import type { Env } from "./config/env.js";
import { errorHandler, notFound } from "./middleware/error-handler.js";
import { requestLogger } from "./middleware/request-logger.js";
import { sanitize } from "./middleware/sanitize.js";
import { corsPolicy, createRateLimiter, securityHeaders } from "./middleware/security.js";
import { type Services, v1Routes } from "./routes/v1.js";

export interface AppOptions {
  env: Env;
  logger: Logger;
  services: Services;
  /** Extra routes under the API prefix, used by tests. */
  extraRoutes?: Router;
}

/** Builds the app without listening, so tests can run it on any port. */
export function createApp({ env, logger, services, extraRoutes }: AppOptions) {
  const app = express();
  app.set("trust proxy", env.TRUST_PROXY);

  app.use(requestLogger(logger));
  app.use(securityHeaders());
  app.use(corsPolicy(env.CORS_ORIGIN));

  // For uptime monitors: no database, no rate limit.
  app.get("/health", (_request, response) => {
    response.json({ status: "ok" });
  });

  // The liveness check is not limited; the database check is, because it uses a connection.
  const limiter = createRateLimiter(env.RATE_LIMIT_WINDOW_MINUTES, env.RATE_LIMIT_MAX);
  app.use(env.API_PREFIX, (request, response, next) => {
    if (request.path === "/health") return next();
    limiter(request, response, next);
  });

  app.use(express.json({ limit: "100kb" }));
  app.use(sanitize);

  const api = Router();
  api.use(v1Routes(services));
  if (extraRoutes) api.use(extraRoutes);
  app.use(env.API_PREFIX, api);

  app.use(notFound);
  app.use(errorHandler);
  return app;
}
