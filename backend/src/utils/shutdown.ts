import type { Server } from "node:http";

import type { Logger } from "pino";

export interface ShutdownOptions {
  server: Server;
  closeDatabase: () => Promise<unknown>;
  logger: Logger;
  timeoutMs?: number;
  exit?: (code: number) => void;
}

/** Stops accepting requests, lets running ones finish, then closes the pool. Forces exit if that hangs. */
export function createShutdown({ server, closeDatabase, logger, timeoutMs = 10_000, exit = process.exit }: ShutdownOptions) {
  let started = false;
  return async (reason: string, code = 0) => {
    if (started) return;
    started = true;
    logger.info({ reason }, "Shutting down");
    const forced = setTimeout(() => {
      logger.error("Shutdown timed out");
      exit(1);
    }, timeoutMs);
    forced.unref();
    try {
      await new Promise<void>((resolve, reject) => {
        server.close((error) => (error ? reject(error) : resolve()));
        server.closeIdleConnections();
      });
      await closeDatabase();
    } catch (error) {
      logger.error({ err: error }, "Shutdown failed");
      code = 1;
    }
    clearTimeout(forced);
    exit(code);
  };
}
