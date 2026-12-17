import type { RequestHandler } from "express";

import { AppError } from "../errors/app-error.js";

const FORBIDDEN_KEYS = new Set(["__proto__", "constructor", "prototype"]);

function isUnsafe(value: unknown, depth = 0): boolean {
  if (typeof value === "string") return value.includes("\u0000");
  if (!value || typeof value !== "object") return false;
  if (depth > 10) return true;
  return Object.entries(value).some(([key, item]) => FORBIDDEN_KEYS.has(key) || isUnsafe(key) || isUnsafe(item, depth + 1));
}

/**
 * Refuses input that could corrupt objects or that PostgreSQL cannot store. Values are not rewritten:
 * trimming and length limits belong to each schema, and SQL is always parameterised.
 */
export const sanitize: RequestHandler = (request, _response, next) => {
  if (isUnsafe(request.body) || isUnsafe(request.query)) {
    return next(new AppError(400, "INVALID_INPUT", "The request contains characters or fields that are not allowed"));
  }
  next();
};
