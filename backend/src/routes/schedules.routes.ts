import { Router } from "express";

import { schedulesController } from "../controllers/schedules.controller.js";
import { validate } from "../middleware/validate.js";
import type { SchedulesService } from "../services/schedules.service.js";
import { idParams } from "../validators/plots.js";
import {
  createScheduleBody,
  createSupplierReminderBody,
  listSchedulesQuery,
  occurrencesQuery,
  rescheduleBody,
  updateScheduleBody,
} from "../validators/schedules.js";

// A schedule is cancelled, never deleted. Nothing here pays a supplier or changes a financial record.

/** Mounted behind `requireAdmin`. */
export function schedulesRoutes(schedules: SchedulesService) {
  const controller = schedulesController(schedules);
  return Router()
    .get("/", validate({ query: listSchedulesQuery }), controller.list)
    .post("/", validate({ body: createScheduleBody }), controller.create)
    .get("/summary", controller.summary)
    .get("/occurrences", validate({ query: occurrencesQuery }), controller.occurrences)
    .post("/supplier-reminders", validate({ body: createSupplierReminderBody }), controller.createSupplierReminder)
    .get("/:id", validate({ params: idParams }), controller.get)
    .patch("/:id", validate({ params: idParams, body: updateScheduleBody }), controller.update)
    .post("/:id/reschedule", validate({ params: idParams, body: rescheduleBody }), controller.reschedule)
    .post("/:id/complete", validate({ params: idParams }), controller.complete)
    .post("/:id/cancel", validate({ params: idParams }), controller.cancel);
}
