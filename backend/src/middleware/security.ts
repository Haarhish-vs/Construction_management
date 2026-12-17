import cors from "cors";
import type { RequestHandler } from "express";
import { rateLimit } from "express-rate-limit";
import helmet from "helmet";

import { AppError } from "../errors/app-error.js";

export const securityHeaders = (): RequestHandler => helmet();

/** Browsers are blocked unless their origin is listed. The Android app is not affected by CORS. */
export const corsPolicy = (origins: string | undefined): RequestHandler =>
  cors({
    origin: origins ? origins.split(",").map((origin) => origin.trim()) : false,
    allowedHeaders: ["Content-Type", "Authorization", "Idempotency-Key", "X-Request-Id"],
    exposedHeaders: ["X-Request-Id"],
  });

/** Per client address, counted in memory. Login (Feature Module 1) needs its own stricter limiter. */
export const createRateLimiter = (windowMinutes: number, limit: number): RequestHandler =>
  rateLimit({
    windowMs: windowMinutes * 60_000,
    limit,
    standardHeaders: "draft-8",
    legacyHeaders: false,
    handler: (_request, _response, next) =>
      next(new AppError(429, "TOO_MANY_REQUESTS", "Too many requests. Please try again later")),
  });
