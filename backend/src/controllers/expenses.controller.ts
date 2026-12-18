import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { ExpensesService } from "../services/expenses.service.js";
import { sendSuccess } from "../utils/response.js";

export const expensesController = (expenses: ExpensesService) => {
  type Input = { params: { id: string }; body: never; headers: { "idempotency-key": string } };
  type Locals = { session: Session; input: Input };
  const handle =
    (status: number, work: (input: Input, adminId: string) => Promise<unknown>): RequestHandler =>
    async (_request, response) => {
      const { input, session } = response.locals as Locals;
      sendSuccess(response, await work(input, session.admin.id), status);
    };

  return {
    list: (async (_request, response) => {
      const { items, meta } = await expenses.list(response.locals.input.query);
      sendSuccess(response, items, 200, meta);
    }) as RequestHandler,
    summary: handle(200, (input) => expenses.summary((input as unknown as { query: never }).query)),
    options: handle(200, () => expenses.options()),
    detail: handle(200, ({ params }) => expenses.detail(params.id)),
    create: handle(201, ({ body, headers }, admin) => expenses.create(admin, headers["idempotency-key"], body)),
    update: handle(200, ({ params, body, headers }, admin) =>
      expenses.update(admin, headers["idempotency-key"], params.id, body),
    ),
    post: handle(200, ({ params, body, headers }, admin) =>
      expenses.post(admin, headers["idempotency-key"], params.id, body),
    ),
    cancel: handle(200, ({ params, headers }, admin) => expenses.cancel(admin, headers["idempotency-key"], params.id)),
    discard: handle(200, ({ params }, admin) => expenses.discard(admin, params.id)),
  };
};
