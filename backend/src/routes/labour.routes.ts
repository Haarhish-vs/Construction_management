import { Router } from "express";

import { labourController } from "../controllers/labour.controller.js";
import { validate } from "../middleware/validate.js";
import type { LabourService } from "../services/labour.service.js";
import {
  createDayBody,
  createWagePaymentBody,
  createWorkerBody,
  keyHeaders,
  listDaysQuery,
  listWagePaymentsQuery,
  listWorkersQuery,
  postDayBody,
  summaryQuery,
  updateWorkerBody,
  wagesQuery,
  workerAttendanceQuery,
} from "../validators/labour.js";
import { idParams } from "../validators/plots.js";

// Workers are switched off, never deleted. A posted day and a payment are cancelled, never edited or deleted;
// only a draft day can be replaced or deleted.

/** Mounted behind `requireAdmin`. Every money write needs an `Idempotency-Key` header. */
export function labourRoutes(labour: LabourService) {
  const controller = labourController(labour);
  return Router()
    .get("/summary", validate({ query: summaryQuery }), controller.summary)
    .get("/wages", validate({ query: wagesQuery }), controller.wages)
    .get("/workers", validate({ query: listWorkersQuery }), controller.listWorkers)
    .post("/workers", validate({ body: createWorkerBody }), controller.createWorker)
    .get("/workers/:id", validate({ params: idParams }), controller.worker)
    .patch("/workers/:id", validate({ params: idParams, body: updateWorkerBody }), controller.updateWorker)
    .get("/workers/:id/attendance", validate({ params: idParams, query: workerAttendanceQuery }), controller.attendance)
    .get("/workers/:id/owed", validate({ params: idParams }), controller.owed)
    .get("/days", validate({ query: listDaysQuery }), controller.listDays)
    .post("/days", validate({ body: createDayBody, headers: keyHeaders }), controller.createDay)
    .get("/days/:id", validate({ params: idParams }), controller.day)
    .put("/days/:id", validate({ params: idParams, body: createDayBody, headers: keyHeaders }), controller.updateDay)
    .delete("/days/:id", validate({ params: idParams }), controller.discardDay)
    .post("/days/:id/post", validate({ params: idParams, body: postDayBody, headers: keyHeaders }), controller.postDay)
    .post("/days/:id/cancel", validate({ params: idParams, headers: keyHeaders }), controller.cancelDay)
    .get("/payments", validate({ query: listWagePaymentsQuery }), controller.listPayments)
    .post("/payments", validate({ body: createWagePaymentBody, headers: keyHeaders }), controller.createPayment)
    .get("/payments/:id", validate({ params: idParams }), controller.payment)
    .post("/payments/:id/cancel", validate({ params: idParams, headers: keyHeaders }), controller.cancelPayment);
}
