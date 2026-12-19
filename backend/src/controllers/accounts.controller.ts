import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { AccountsService } from "../services/accounts.service.js";
import { sendSuccess } from "../utils/response.js";

type Input = { params: { id: string }; query: never; body: never; headers: { "idempotency-key": string } };
type Locals = { session: Session; input: Input };
const locals = (response: { locals: unknown }) => response.locals as Locals;

const one =
  (status: number, work: (input: Input, adminId: string) => Promise<unknown>): RequestHandler =>
  async (_request, response) => {
    const { input, session } = locals(response);
    sendSuccess(response, await work(input, session.admin.id), status);
  };

const paged =
  (work: (input: Input) => Promise<{ items: unknown; meta: Record<string, unknown> }>): RequestHandler =>
  async (_request, response) => {
    const { items, meta } = await work(locals(response).input);
    sendSuccess(response, items, 200, meta);
  };

export const accountsController = (accounts: AccountsService) => ({
  list: paged(({ query }) => accounts.list(query)),
  detail: one(200, ({ params }) => accounts.detail(params.id)),
  create: one(201, ({ body }, admin) => accounts.create(admin, body)),
  update: one(200, ({ params, body }, admin) => accounts.update(admin, params.id, body)),
  moneyIn: one(201, ({ body, headers }, admin) => accounts.moneyIn(admin, headers["idempotency-key"], body)),
  transfer: one(201, ({ body, headers }, admin) => accounts.transfer(admin, headers["idempotency-key"], body)),
  adjust: one(201, ({ body, headers }, admin) => accounts.adjust(admin, headers["idempotency-key"], body)),
  cancel: one(200, ({ params, headers }, admin) => accounts.cancel(admin, headers["idempotency-key"], params.id)),
  transactions: paged(({ query }) => accounts.transactions(query)),
});
