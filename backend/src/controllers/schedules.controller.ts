import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { SchedulesService } from "../services/schedules.service.js";
import { sendSuccess } from "../utils/response.js";

type Input = { params: { id: string }; query: never; body: never };
type Locals = { session: Session; input: Input };
const locals = (response: { locals: unknown }) => response.locals as Locals;

const one =
  (status: number, work: (input: Input, adminId: string) => Promise<unknown>): RequestHandler =>
  async (_request, response) => {
    const { input, session } = locals(response);
    sendSuccess(response, await work(input, session.admin.id), status);
  };

export const schedulesController = (schedules: SchedulesService) => ({
  list: (async (_request, response) => {
    const { items, meta } = await schedules.list(locals(response).input.query);
    sendSuccess(response, items, 200, meta);
  }) as RequestHandler,
  summary: one(200, () => schedules.summary()),
  occurrences: one(200, ({ query }) => schedules.occurrences(query)),
  get: one(200, ({ params }) => schedules.get(params.id)),
  create: one(201, ({ body }, admin) => schedules.create(admin, body)),
  createSupplierReminder: one(201, ({ body }, admin) => schedules.createSupplierReminder(admin, body)),
  update: one(200, ({ params, body }, admin) => schedules.update(admin, params.id, body)),
  reschedule: one(200, ({ params, body }, admin) => schedules.reschedule(admin, params.id, body)),
  complete: one(200, ({ params }, admin) => schedules.complete(admin, params.id)),
  cancel: one(200, ({ params }, admin) => schedules.cancel(admin, params.id)),
});
