import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { PlotsService } from "../services/plots.service.js";
import { sendSuccess } from "../utils/response.js";

export const plotsController = (plots: PlotsService) => {
  // The validators have already checked these, so each handler reads only what its schema produced.
  type Input = { params: { id: string; stageId: string }; query: never; body: never };
  type Locals = { session: Session; input: Input };
  const handle =
    (status: number, work: (input: Input, adminId: string) => Promise<unknown>): RequestHandler =>
    async (_request, response) => {
      const { input, session } = response.locals as Locals;
      sendSuccess(response, await work(input, session.admin.id), status);
    };
  const paged =
    (work: (query: never) => Promise<{ items: unknown[]; meta: Record<string, unknown> }>): RequestHandler =>
    async (_request, response) => {
      const { items, meta } = await work(response.locals.input.query as never);
      sendSuccess(response, items, 200, meta);
    };

  return {
    listPlots: paged((query) => plots.listPlots(query)),
    plot: handle(200, ({ params }) => plots.plot(params.id)),
    createPlot: handle(201, ({ body }, admin) => plots.createPlot(admin, body)),
    updatePlot: handle(200, ({ params, body }, admin) => plots.updatePlot(admin, params.id, body)),
    owners: handle(200, ({ query }) => plots.owners((query as { search?: string }).search)),
    listProjects: paged((query) => plots.listProjects(query)),
    project: handle(200, ({ params }) => plots.project(params.id)),
    createProject: handle(201, ({ body }, admin) => plots.createProject(admin, body)),
    updateProject: handle(200, ({ params, body }, admin) => plots.updateProject(admin, params.id, body)),
    addStage: handle(201, ({ params, body }, admin) => plots.addStage(admin, params.id, body)),
    updateStage: handle(200, ({ params, body }, admin) => plots.updateStage(admin, params.id, params.stageId, body)),
  };
};
