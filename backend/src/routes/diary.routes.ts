import { Router } from "express";

import { diaryController } from "../controllers/diary.controller.js";
import { validate } from "../middleware/validate.js";
import type { DiaryService } from "../services/diary.service.js";
import { createDiaryBody, listDiaryQuery, updateDiaryBody } from "../validators/diary.js";
import { idParams } from "../validators/plots.js";

/** Mounted behind `requireAdmin`. A diary entry is plain text with no money, so it can be deleted. */
export function diaryRoutes(diary: DiaryService) {
  const controller = diaryController(diary);
  return Router()
    .get("/", validate({ query: listDiaryQuery }), controller.list)
    .post("/", validate({ body: createDiaryBody }), controller.create)
    .get("/:id", validate({ params: idParams }), controller.entry)
    .patch("/:id", validate({ params: idParams, body: updateDiaryBody }), controller.update)
    .delete("/:id", validate({ params: idParams }), controller.remove);
}
