import { AppError } from "../errors/app-error.js";
import type { HealthRepository } from "../repositories/health.repository.js";
import { logger } from "../utils/logger.js";

export class HealthService {
  constructor(private readonly repository: Pick<HealthRepository, "ping">) {}

  async database() {
    const started = performance.now();
    try {
      await this.repository.ping();
    } catch (error) {
      logger.error({ err: error }, "Database health check failed");
      throw new AppError(503, "DATABASE_UNAVAILABLE", "The database cannot be reached");
    }
    return { status: "ok", latencyMs: Math.round(performance.now() - started) };
  }
}
