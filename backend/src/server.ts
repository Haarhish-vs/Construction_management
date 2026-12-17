// Must stay first: loads and validates backend/.env.
import { env } from "./config/env.js";

import { createApp } from "./app.js";
import { checkConnection, isTlsVerified, pool } from "./config/database.js";
import { HealthRepository } from "./repositories/health.repository.js";
import { HealthService } from "./services/health.service.js";
import { logger } from "./utils/logger.js";
import { createShutdown } from "./utils/shutdown.js";

// Refuse to start on a wrong connection string instead of failing on the first request.
try {
  await checkConnection();
  logger.info("Database connection verified");
} catch (error) {
  logger.fatal({ err: error }, "Cannot connect to the database. Check DATABASE_URL in backend/.env");
  await pool.end();
  process.exit(1);
}

if (env.NODE_ENV === "production" && !isTlsVerified()) {
  logger.warn("The database certificate is not verified. Save it as backend/supabase-ca.crt");
}

const app = createApp({ env, logger, services: { health: new HealthService(new HealthRepository()) } });

const server = app.listen(env.PORT, (error) => {
  if (error) {
    logger.fatal({ err: error }, "Server failed to start");
    process.exit(1);
  }
  logger.info(`Server listening on port ${env.PORT}`);
});

const shutdown = createShutdown({ server, closeDatabase: () => pool.end(), logger });
process.on("SIGINT", () => void shutdown("SIGINT"));
process.on("SIGTERM", () => void shutdown("SIGTERM"));
process.on("uncaughtException", (error) => {
  logger.fatal({ err: error }, "Uncaught exception");
  void shutdown("uncaughtException", 1);
});
process.on("unhandledRejection", (reason) => {
  logger.fatal({ err: reason }, "Unhandled rejection");
  void shutdown("unhandledRejection", 1);
});
