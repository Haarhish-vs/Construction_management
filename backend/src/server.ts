// Must stay first: loads and validates backend/.env.
import { env } from "./config/env.js";

import { createApp } from "./app.js";
import { checkConnection, isTlsVerified, pool } from "./config/database.js";
import { AuthRepository } from "./repositories/auth.repository.js";
import { DashboardRepository } from "./repositories/dashboard.repository.js";
import { HealthRepository } from "./repositories/health.repository.js";
import { AuthService } from "./services/auth.service.js";
import { DashboardService } from "./services/dashboard.service.js";
import { CatalogService } from "./services/catalog.service.js";
import { ExpensesService } from "./services/expenses.service.js";
import { DiaryService } from "./services/diary.service.js";
import { AccountsService } from "./services/accounts.service.js";
import { ReportsService } from "./services/reports.service.js";
import { SchedulesService } from "./services/schedules.service.js";
import { LabourService } from "./services/labour.service.js";
import { PaymentsService } from "./services/payments.service.js";
import { SuppliersService } from "./services/suppliers.service.js";
import { CustomersService } from "./services/customers.service.js";
import { HealthService } from "./services/health.service.js";
import { PlotsService } from "./services/plots.service.js";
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

const auth = new AuthService(new AuthRepository(), {
  secret: env.JWT_SECRET,
  expiresIn: env.JWT_EXPIRES_IN,
  saltRounds: env.BCRYPT_SALT_ROUNDS,
});
const app = createApp({
  env,
  logger,
  services: {
    health: new HealthService(new HealthRepository()),
    auth,
    dashboard: new DashboardService(new DashboardRepository()),
    plots: new PlotsService(),
    customers: new CustomersService(),
    catalog: new CatalogService(),
    expenses: new ExpensesService(),
    suppliers: new SuppliersService(),
    payments: new PaymentsService(),
    diary: new DiaryService(),
    labour: new LabourService(),
    schedules: new SchedulesService(),
    reports: new ReportsService(),
    accounts: new AccountsService(),
  },
});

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
