import { pino } from "pino";

import { env } from "../config/env.js";

export const logger = pino({
  level: env.LOG_LEVEL,
  // PostgreSQL puts row values in `detail` and `where`, so they are never written to logs.
  redact: [
    "req.headers.authorization",
    "req.headers.cookie",
    'res.headers["set-cookie"]',
    "err.detail",
    "err.where",
    "err.parameters",
    "*.password",
    "*.password_hash",
    "*.token",
  ],
});
