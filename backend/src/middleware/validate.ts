import type { RequestHandler } from "express";
import type { z } from "zod";

import { AppError, type ErrorDetail } from "../errors/app-error.js";

interface Schemas {
  body?: z.ZodType;
  params?: z.ZodType;
  query?: z.ZodType;
  /** Header names arrive in lower case. Use z.object (not strict): other headers are always present. */
  headers?: z.ZodType;
}

/**
 * Validates a request and puts the parsed values in response.locals.input. Controllers read only those.
 * Use z.strictObject for bodies, so unknown fields are refused.
 */
export function validate(schemas: Schemas): RequestHandler {
  return (request, response, next) => {
    const input: Record<string, unknown> = {};
    const details: ErrorDetail[] = [];
    for (const part of ["params", "query", "body", "headers"] as const) {
      const schema = schemas[part];
      if (!schema) continue;
      const result = schema.safeParse(request[part] ?? {});
      if (result.success) input[part] = result.data;
      else {
        for (const issue of result.error.issues) {
          details.push({ field: [part, ...issue.path].join("."), message: issue.message });
        }
      }
    }
    if (details.length) return next(new AppError(400, "VALIDATION_ERROR", "The request is not valid", details));
    response.locals.input = input;
    next();
  };
}
