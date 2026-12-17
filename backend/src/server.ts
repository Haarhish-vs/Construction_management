// Must stay first: loads and validates backend/.env.
import { env } from "./config/env.js";

import cors from "cors";
import express from "express";
import helmet from "helmet";
import { pino } from "pino";
import { pinoHttp } from "pino-http";

const logger = pino({ level: env.LOG_LEVEL });
const app = express();

app.use(pinoHttp({ logger, redact: ["req.headers.authorization", "req.headers.cookie"] }));
app.use(helmet());
// Cross-origin browser requests stay blocked unless an origin is configured.
app.use(cors({ origin: env.CORS_ORIGIN?.split(",") ?? false }));
app.use(express.json());

app.get(["/health", `${env.API_PREFIX}/health`], (_request, response) => {
  response.json({ status: "ok" });
});

app.listen(env.PORT, (error) => {
  if (error) {
    logger.fatal(error, "Server failed to start");
    process.exit(1);
  }
  logger.info(`Server listening on port ${env.PORT}`);
});
