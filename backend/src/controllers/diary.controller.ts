import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { DiaryService } from "../services/diary.service.js";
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

export const diaryController = (diary: DiaryService) => ({
  list: (async (_request, response) => {
    const { items, meta } = await diary.list(locals(response).input.query);
    sendSuccess(response, items, 200, meta);
  }) as RequestHandler,
  create: one(201, ({ body }, admin) => diary.create(admin, body)),
  entry: one(200, ({ params }) => diary.entry(params.id)),
  update: one(200, ({ params, body }, admin) => diary.update(admin, params.id, body)),
  remove: one(200, ({ params }, admin) => diary.remove(admin, params.id)),
});
