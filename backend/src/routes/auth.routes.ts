import { Router } from "express";
import { rateLimit } from "express-rate-limit";

import { authController } from "../controllers/auth.controller.js";
import { AppError } from "../errors/app-error.js";
import { requireAdmin } from "../middleware/require-admin.js";
import { validate } from "../middleware/validate.js";
import type { AuthService } from "../services/auth.service.js";
import { loginBody } from "../validators/auth.js";

/** Failed sign-ins allowed per client address in 15 minutes. Successful ones do not count. */
export const LOGIN_ATTEMPTS = 10;

export function authRoutes(auth: AuthService) {
  const controller = authController(auth);
  const signedIn = requireAdmin(auth);
  const attempts = rateLimit({
    windowMs: 15 * 60_000,
    limit: LOGIN_ATTEMPTS,
    skipSuccessfulRequests: true,
    standardHeaders: "draft-8",
    legacyHeaders: false,
    handler: (_request, _response, next) =>
      next(new AppError(429, "TOO_MANY_ATTEMPTS", "Too many sign-in attempts. Try again in 15 minutes")),
  });
  return Router()
    .use((_request, response, next) => {
      response.setHeader("Cache-Control", "no-store");
      next();
    })
    .post("/login", attempts, validate({ body: loginBody }), controller.login)
    .get("/me", signedIn, controller.me)
    .post("/logout", signedIn, controller.logout);
}
