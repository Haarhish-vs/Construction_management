import { Router } from "express";

import type { AuthService } from "../services/auth.service.js";
import type { CatalogService } from "../services/catalog.service.js";
import type { CustomersService } from "../services/customers.service.js";
import { requireAdmin } from "../middleware/require-admin.js";
import type { ExpensesService } from "../services/expenses.service.js";
import type { DiaryService } from "../services/diary.service.js";
import type { AccountsService } from "../services/accounts.service.js";
import type { ReportsService } from "../services/reports.service.js";
import type { SchedulesService } from "../services/schedules.service.js";
import type { LabourService } from "../services/labour.service.js";
import type { PaymentsService } from "../services/payments.service.js";
import type { SuppliersService } from "../services/suppliers.service.js";
import type { DashboardService } from "../services/dashboard.service.js";
import type { HealthService } from "../services/health.service.js";
import type { PlotsService } from "../services/plots.service.js";
import { authRoutes } from "./auth.routes.js";
import { categoryRoutes, materialRoutes } from "./catalog.routes.js";
import { customerRoutes } from "./customers.routes.js";
import { dashboardRoutes } from "./dashboard.routes.js";
import { expenseRoutes } from "./expenses.routes.js";
import { diaryRoutes } from "./diary.routes.js";
import { labourRoutes } from "./labour.routes.js";
import { accountRoutes } from "./accounts.routes.js";
import { reportsRoutes } from "./reports.routes.js";
import { schedulesRoutes } from "./schedules.routes.js";
import { paymentRoutes, supplierRoutes } from "./suppliers.routes.js";
import { healthRoutes } from "./health.routes.js";
import { plotRoutes, projectRoutes } from "./plots.routes.js";

export interface Services {
  health: HealthService;
  auth: AuthService;
  dashboard: DashboardService;
  plots: PlotsService;
  customers: CustomersService;
  catalog: CatalogService;
  expenses: ExpensesService;
  suppliers: SuppliersService;
  payments: PaymentsService;
  diary: DiaryService;
  labour: LabourService;
  schedules: SchedulesService;
  reports: ReportsService;
  accounts: AccountsService;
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
  router.use("/categories", requireAdmin(services.auth), categoryRoutes(services.catalog));
  router.use("/expenses", requireAdmin(services.auth), expenseRoutes(services.expenses));
  router.use("/suppliers", requireAdmin(services.auth), supplierRoutes(services.suppliers));
  router.use("/payments", requireAdmin(services.auth), paymentRoutes(services.payments));
  router.use("/diary", requireAdmin(services.auth), diaryRoutes(services.diary));
  router.use("/accounts", requireAdmin(services.auth), accountRoutes(services.accounts));
  router.use("/reports", requireAdmin(services.auth), reportsRoutes(services.reports));
  router.use("/schedules", requireAdmin(services.auth), schedulesRoutes(services.schedules));
  router.use("/labour", requireAdmin(services.auth), labourRoutes(services.labour));
  router.use("/materials", requireAdmin(services.auth), materialRoutes(services.catalog));
  return router;
}
