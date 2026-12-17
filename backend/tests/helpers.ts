import type { AddressInfo } from "node:net";

import type { Router } from "express";
import { pino } from "pino";

import { createApp } from "../src/app.js";
import { type Env, env } from "../src/config/env.js";
import { HealthService } from "../src/services/health.service.js";

export interface StartOptions {
  env?: Partial<Env>;
  ping?: () => Promise<void>;
  routes?: Router;
}

/** Starts the real app on a free port. */
export async function start({ env: overrides, ping = async () => {}, routes }: StartOptions = {}) {
  const app = createApp({
    env: { ...env, ...overrides },
    logger: pino({ level: "silent" }),
    services: { health: new HealthService({ ping }) },
    extraRoutes: routes,
  });
  const server = app.listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const close = () => new Promise<void>((resolve) => server.close(() => resolve()));
  return { url, close, server };
}
