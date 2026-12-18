import { Router } from "express";

import { plotsController } from "../controllers/plots.controller.js";
import { validate } from "../middleware/validate.js";
import type { PlotsService } from "../services/plots.service.js";
import {
  createPlotBody,
  createProjectBody,
  createStageBody,
  idParams,
  listPlotsQuery,
  listProjectsQuery,
  ownersQuery,
  stageParams,
  updatePlotBody,
  updateProjectBody,
  updateStageBody,
} from "../validators/plots.js";

// Plots are cancelled and stages cancelled, never deleted: there is no DELETE.

/** Mounted behind `requireAdmin`. */
export function plotRoutes(plots: PlotsService) {
  const controller = plotsController(plots);
  return Router()
    .get("/", validate({ query: listPlotsQuery }), controller.listPlots)
    .post("/", validate({ body: createPlotBody }), controller.createPlot)
    .get("/owners", validate({ query: ownersQuery }), controller.owners)
    .get("/:id", validate({ params: idParams }), controller.plot)
    .patch("/:id", validate({ params: idParams, body: updatePlotBody }), controller.updatePlot);
}

/** Mounted behind `requireAdmin`. */
export function projectRoutes(plots: PlotsService) {
  const controller = plotsController(plots);
  return Router()
    .get("/", validate({ query: listProjectsQuery }), controller.listProjects)
    .post("/", validate({ body: createProjectBody }), controller.createProject)
    .get("/:id", validate({ params: idParams }), controller.project)
    .patch("/:id", validate({ params: idParams, body: updateProjectBody }), controller.updateProject)
    .post("/:id/stages", validate({ params: idParams, body: createStageBody }), controller.addStage)
    .patch("/:id/stages/:stageId", validate({ params: stageParams, body: updateStageBody }), controller.updateStage);
}
