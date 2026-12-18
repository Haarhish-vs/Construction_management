import { Router } from "express";

import { catalogController } from "../controllers/catalog.controller.js";
import { validate } from "../middleware/validate.js";
import type { CatalogService } from "../services/catalog.service.js";
import {
  createCategoryBody,
  createMaterialBody,
  listCategoriesQuery,
  listMaterialsQuery,
  updateCategoryBody,
  updateMaterialBody,
} from "../validators/catalog.js";
import { idParams } from "../validators/plots.js";

// Categories and materials are switched off, never deleted: bills point at them for good, so there is no DELETE.

/** Mounted behind `requireAdmin`. */
export function categoryRoutes(catalog: CatalogService) {
  const controller = catalogController(catalog);
  return Router()
    .get("/", validate({ query: listCategoriesQuery }), controller.listCategories)
    .post("/", validate({ body: createCategoryBody }), controller.createCategory)
    .get("/:id", validate({ params: idParams }), controller.category)
    .patch("/:id", validate({ params: idParams, body: updateCategoryBody }), controller.updateCategory);
}

/** Mounted behind `requireAdmin`. */
export function materialRoutes(catalog: CatalogService) {
  const controller = catalogController(catalog);
  return Router()
    .get("/", validate({ query: listMaterialsQuery }), controller.listMaterials)
    .post("/", validate({ body: createMaterialBody }), controller.createMaterial)
    .get("/units", controller.units)
    .get("/:id", validate({ params: idParams }), controller.material)
    .patch("/:id", validate({ params: idParams, body: updateMaterialBody }), controller.updateMaterial);
}
