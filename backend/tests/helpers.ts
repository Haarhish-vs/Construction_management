import type { AddressInfo } from "node:net";

import type { Router } from "express";
import { pino } from "pino";

import { createApp } from "../src/app.js";
import { type Env, env } from "../src/config/env.js";
import type { AuthStore } from "../src/repositories/auth.repository.js";
import { DashboardRepository } from "../src/repositories/dashboard.repository.js";
import { AuthService } from "../src/services/auth.service.js";
import { DashboardService } from "../src/services/dashboard.service.js";
import { CatalogService } from "../src/services/catalog.service.js";
import { ExpensesService } from "../src/services/expenses.service.js";
import { DiaryService } from "../src/services/diary.service.js";
import { AccountsService } from "../src/services/accounts.service.js";
import { ReportsService } from "../src/services/reports.service.js";
import { SchedulesService } from "../src/services/schedules.service.js";
import { LabourService } from "../src/services/labour.service.js";
import { PaymentsService } from "../src/services/payments.service.js";
import { SuppliersService } from "../src/services/suppliers.service.js";
import { CustomersService } from "../src/services/customers.service.js";
import { HealthService } from "../src/services/health.service.js";
import { PlotsService } from "../src/services/plots.service.js";

export interface StartOptions {
  env?: Partial<Env>;
  ping?: () => Promise<void>;
  routes?: Router;
  auth?: AuthService;
}

const noAdmin: AuthStore = {
  findByEmail: async () => undefined,
  findById: async () => undefined,
  recordLogin: async () => {},
  revoke: async () => {},
  isRevoked: async () => false,
};

/** The real auth service with a cheap bcrypt cost, over the given storage. */
export const testAuth = (store: AuthStore, expiresIn = "1h") =>
  new AuthService(store, { secret: env.JWT_SECRET, expiresIn, saltRounds: 4 });

/** Starts the real app on a free port. */
export async function start({ env: overrides, ping = async () => {}, routes, auth }: StartOptions = {}) {
  const app = createApp({
    env: { ...env, ...overrides },
    logger: pino({ level: "silent" }),
    services: {
      health: new HealthService({ ping }),
      auth: auth ?? testAuth(noAdmin),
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
    extraRoutes: routes,
  });
  const server = app.listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const close = () => new Promise<void>((resolve) => server.close(() => resolve()));
  return { url, close, server };
}
