import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { LabourService } from "../services/labour.service.js";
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

export const labourController = (labour: LabourService) => ({
  summary: one(200, ({ query }) => labour.summary(query)),
  wages: paged(({ query }) => labour.wages(query)),
  listWorkers: paged(({ query }) => labour.listWorkers(query)),
  createWorker: one(201, ({ body }, admin) => labour.createWorker(admin, body)),
  worker: one(200, ({ params }) => labour.worker(params.id)),
  updateWorker: one(200, ({ params, body }, admin) => labour.updateWorker(admin, params.id, body)),
  attendance: paged(({ params, query }) => labour.attendance(params.id, query)),
  owed: one(200, ({ params }) => labour.owed(params.id)),
  listDays: paged(({ query }) => labour.listDays(query)),
  createDay: one(201, ({ body, headers }, admin) => labour.createDay(admin, headers["idempotency-key"], body)),
  day: one(200, ({ params }) => labour.day(params.id)),
  updateDay: one(200, ({ params, body, headers }, admin) => labour.updateDay(admin, headers["idempotency-key"], params.id, body)),
  postDay: one(200, ({ params, body, headers }, admin) => labour.postDay(admin, headers["idempotency-key"], params.id, body)),
  cancelDay: one(200, ({ params, headers }, admin) => labour.cancelDay(admin, headers["idempotency-key"], params.id)),
  discardDay: one(200, ({ params }, admin) => labour.discardDay(admin, params.id)),
  listPayments: paged(({ query }) => labour.listPayments(query)),
  createPayment: one(201, ({ body, headers }, admin) => labour.createPayment(admin, headers["idempotency-key"], body)),
  payment: one(200, ({ params }) => labour.payment(params.id)),
  cancelPayment: one(200, ({ params, headers }, admin) => labour.cancelPayment(admin, headers["idempotency-key"], params.id)),
});
