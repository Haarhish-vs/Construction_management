import type { RequestHandler } from "express";

import type { Session } from "../services/auth.service.js";
import type { CatalogService } from "../services/catalog.service.js";
import { sendSuccess } from "../utils/response.js";

export const catalogController = (catalog: CatalogService) => {
  // The validators have already checked these, so each handler reads only what its schema produced.
  type Input = { params: { id: string }; body: never };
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
    listCategories: paged((query) => catalog.listCategories(query)),
    category: handle(200, ({ params }) => catalog.category(params.id)),
    createCategory: handle(201, ({ body }, admin) => catalog.createCategory(admin, body)),
    updateCategory: handle(200, ({ params, body }, admin) => catalog.updateCategory(admin, params.id, body)),
    listMaterials: paged((query) => catalog.listMaterials(query)),
    units: handle(200, () => catalog.units()),
    material: handle(200, ({ params }) => catalog.material(params.id)),
    createMaterial: handle(201, ({ body }, admin) => catalog.createMaterial(admin, body)),
    updateMaterial: handle(200, ({ params, body }, admin) => catalog.updateMaterial(admin, params.id, body)),
  };
};
