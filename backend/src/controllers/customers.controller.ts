import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { CustomersService } from "../services/customers.service.js";
import { sendSuccess } from "../utils/response.js";

export const customersController = (customers: CustomersService) => {
  // The validators have already checked these, so each handler reads only what its schema produced.
  type Input = { params: { id: string; plotId: string }; body: never };
  type Locals = { session: Session; input: Input };
  const handle =
    (status: number, work: (input: Input, adminId: string) => Promise<unknown>): RequestHandler =>
    async (_request, response) => {
      const { input, session } = response.locals as Locals;
      sendSuccess(response, await work(input, session.admin.id), status);
    };
  const list: RequestHandler = async (_request, response) => {
    const { items, meta } = await customers.list(response.locals.input.query as never);
    sendSuccess(response, items, 200, meta);
  };

  return {
    list,
    customer: handle(200, ({ params }) => customers.customer(params.id)),
    create: handle(201, ({ body }, admin) => customers.create(admin, body)),
    update: handle(200, ({ params, body }, admin) => customers.update(admin, params.id, body)),
    linkPlot: handle(200, ({ params, body }, admin) =>
      customers.linkPlot(admin, params.id, (body as { plotId: string }).plotId),
    ),
    unlinkPlot: handle(200, ({ params, body }, admin) =>
      customers.unlinkPlot(admin, params.id, params.plotId, (body as { newCustomerId: string }).newCustomerId),
    ),
  };
};
