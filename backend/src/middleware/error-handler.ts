import type { ErrorRequestHandler, RequestHandler } from "express";

import { AppError } from "../errors/app-error.js";
import { fromDatabaseError } from "../errors/database-error.js";
import type { ErrorBody } from "../utils/response.js";

export const notFound: RequestHandler = (_request, _response, next) => {
  next(new AppError(404, "NOT_FOUND", "This address does not exist"));
};

// Errors thrown by express.json().
const BODY_ERRORS: Record<string, AppError> = {
  "entity.parse.failed": new AppError(400, "INVALID_JSON", "The request body is not valid JSON"),
  "entity.too.large": new AppError(413, "PAYLOAD_TOO_LARGE", "The request body is too large"),
};

export const errorHandler: ErrorRequestHandler = (error, request, response, next) => {
  if (response.headersSent) return next(error);

  const type = (error as { type?: string }).type;
  const status = (error as { status?: number }).status ?? 500;
  const known =
    error instanceof AppError
      ? error
      : (BODY_ERRORS[type ?? ""] ??
        fromDatabaseError(error) ??
        (status >= 400 && status < 500 ? new AppError(status, "BAD_REQUEST", "The request could not be read") : undefined));
  const failure = known ?? new AppError(500, "INTERNAL_ERROR", "Something went wrong");

  if (failure.status >= 500) request.log.error({ err: error }, "Request failed");

  const body: ErrorBody = {
    success: false,
    error: { code: failure.code, message: failure.message, ...(failure.details && { details: failure.details }) },
    requestId: String(request.id),
  };
  response.status(failure.status).json(body);
};
