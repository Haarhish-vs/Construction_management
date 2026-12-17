import type { Response } from "express";

import type { ErrorDetail } from "../errors/app-error.js";

export interface SuccessBody<T> {
  success: true;
  data: T;
  meta?: Record<string, unknown>;
}

export interface ErrorBody {
  success: false;
  error: { code: string; message: string; details?: ErrorDetail[] };
  requestId: string;
}

export function sendSuccess<T>(response: Response, data: T, status = 200, meta?: Record<string, unknown>) {
  const body: SuccessBody<T> = { success: true, data, ...(meta && { meta }) };
  response.status(status).json(body);
}
