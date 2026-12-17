import { AppError } from "./app-error.js";

interface PostgresError {
  code?: string;
  message: string;
  constraint?: string;
}

const UNREACHABLE = /ECONNREFUSED|ENOTFOUND|ETIMEDOUT|ECONNRESET|Connection terminated|timeout exceeded when trying to connect/i;

/**
 * Turns a database error into a client-safe one, or returns undefined to leave it as an internal error.
 * The migrations' own rules raise readable messages and set no constraint name; PostgreSQL's built-in
 * messages name tables and constraints, so those are replaced.
 */
export function fromDatabaseError(error: unknown): AppError | undefined {
  if (!(error instanceof Error)) return undefined;
  const { code, message, constraint } = error as PostgresError;
  const rule = (generic: string) => (constraint ? generic : message);

  switch (code) {
    case "23505":
      return new AppError(409, "DUPLICATE", rule("This record already exists"));
    case "23503":
      return new AppError(409, "REFERENCE_CONFLICT", rule("A related record is missing or still in use"));
    case "23514":
      return new AppError(422, "RULE_VIOLATION", rule("The data does not meet the rules for this record"));
    case "23001":
      return new AppError(409, "RECORD_LOCKED", rule("This record cannot be changed or deleted"));
    case "23502":
      return new AppError(422, "MISSING_VALUE", "A required value is missing");
    case "22P02":
    case "22007":
    case "22008":
    case "22003":
      return new AppError(400, "INVALID_VALUE", "A value has the wrong format or is out of range");
    case "40001":
    case "40P01":
      return new AppError(409, "BUSY", "Another change was being saved at the same time. Please try again");
  }
  if (UNREACHABLE.test(`${code ?? ""} ${message}`)) {
    return new AppError(503, "DATABASE_UNAVAILABLE", "The database cannot be reached");
  }
  return undefined;
}
