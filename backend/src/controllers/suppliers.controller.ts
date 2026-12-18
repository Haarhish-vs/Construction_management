import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { PaymentsService } from "../services/payments.service.js";
import type { SuppliersService } from "../services/suppliers.service.js";
import { sendSuccess } from "../utils/response.js";

type Locals = {
  session: Session;
  input: { params: { id: string }; query: never; body: never; headers: { "idempotency-key": string } };
};
const locals = (response: { locals: unknown }) => response.locals as Locals;

const one =
  (status: number, work: (input: Locals["input"], adminId: string) => Promise<unknown>): RequestHandler =>
  async (_request, response) => {
    const { input, session } = locals(response);
    sendSuccess(response, await work(input, session.admin.id), status);
  };

const paged =
  (work: (input: Locals["input"]) => Promise<{ items: unknown; meta: Record<string, unknown> }>): RequestHandler =>
  async (_request, response) => {
    const { items, meta } = await work(locals(response).input);
    sendSuccess(response, items, 200, meta);
  };

export const suppliersController = (suppliers: SuppliersService) => ({
  list: paged(({ query }) => suppliers.list(query)),
  create: one(201, ({ body }, admin) => suppliers.create(admin, body)),
  detail: one(200, ({ params }) => suppliers.detail(params.id)),
  update: one(200, ({ params, body }, admin) => suppliers.update(admin, params.id, body)),
  bills: paged(({ params, query }) => suppliers.bills(params.id, query)),
  payments: paged(({ params, query }) => suppliers.payments(params.id, query)),
});

export const paymentsController = (payments: PaymentsService) => ({
  list: paged(({ query }) => payments.list(query)),
  create: one(201, ({ body, headers }, admin) => payments.create(admin, headers["idempotency-key"], body)),
  detail: one(200, ({ params }) => payments.detail(params.id)),
  cancel: one(200, ({ params, headers }, admin) => payments.cancel(admin, headers["idempotency-key"], params.id)),
});
