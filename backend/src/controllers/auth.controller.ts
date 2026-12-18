import type { RequestHandler } from "express";

import type { AuthService, Session } from "../services/auth.service.js";
import { sendSuccess } from "../utils/response.js";

export const authController = (auth: AuthService) => ({
  login: (async (_request, response) => {
    const { email, password } = response.locals.input.body;
    sendSuccess(response, await auth.login(email, password));
  }) satisfies RequestHandler,

  me: ((_request, response) => {
    const { admin, expiresAt } = response.locals.session as Session;
    sendSuccess(response, { admin, expiresAt: new Date(expiresAt * 1000).toISOString() });
  }) satisfies RequestHandler,

  logout: (async (_request, response) => {
    await auth.logout(response.locals.session as Session);
    sendSuccess(response, { loggedOut: true });
  }) satisfies RequestHandler,
});
