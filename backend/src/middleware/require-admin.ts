import type { RequestHandler } from "express";

import { AppError } from "../errors/app-error.js";
import type { AuthService, Session } from "../services/auth.service.js";

/**
 * Lets a request through only with a valid `Authorization: Bearer <token>`, and puts the session in
 * response.locals.session. Every route with business data goes behind this.
 */
export const requireAdmin =
  (auth: AuthService): RequestHandler =>
  async (request, response, next) => {
    const token = /^Bearer (\S+)$/i.exec(request.headers.authorization ?? "")?.[1];
    if (!token) return next(new AppError(401, "UNAUTHORIZED", "Please sign in"));
    response.locals.session = (await auth.authenticate(token)) satisfies Session;
    next();
  };
