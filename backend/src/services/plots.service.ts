import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { PlotsRepository } from "../repositories/plots.repository.js";
import { todayInIndia } from "../utils/dates.js";
import { newCustomerCode } from "./customers.service.js";
import type {
  CreatePlot,
  CreateProject,
  CreateStage,
  ListPlots,
  ListProjects,
  UpdatePlot,
  UpdateProject,
  UpdateStage,
} from "../validators/plots.js";

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const invalid = (field: string, message: string) =>
  new AppError(400, "VALIDATION_ERROR", "The request is not valid", [{ field: `body.${field}`, message }]);
const duplicatePlot = () => new AppError(409, "DUPLICATE", "A plot with this number or name already exists");

/** `null` clears a column, `undefined` leaves it alone. The money and area columns that cannot be null become 0. */
const zeroIfCleared = (value: string | null | undefined) => (value === null ? "0" : value);

function plotColumns(plot: UpdatePlot) {
  return {
    plot_name: plot.name,
    // The design has one field, "Plot number or name", so both columns hold it.
    plot_code: plot.name,
    location: plot.location,
    area_value: plot.areaValue,
    area_unit: plot.areaUnit,
    construction_budget: zeroIfCleared(plot.constructionBudget),
    final_estimate: plot.finalEstimate,
    status: plot.status,
    notes: plot.notes,
  };
}

type Dates = Record<string, unknown>;

/** Checks the pair on what the record will hold, so changing one date alone is checked too. */
function inOrder(record: Dates, start: string, end: string) {
  const from = record[start] as string | null | undefined;
  const to = record[end] as string | null | undefined;
  if (from && to && to < from) throw invalid(end, "cannot be before the start date");
}

function checkProject(record: Dates) {
  inOrder(record, "startDate", "expectedCompletionDate");
  inOrder(record, "startDate", "actualCompletionDate");
  if (record.actualCompletionDate && record.status !== "completed") {
    throw invalid("actualCompletionDate", "is only for a completed project");
  }
}

function checkStage(record: Dates) {
  inOrder(record, "plannedStartDate", "plannedEndDate");
  inOrder(record, "actualStartDate", "actualEndDate");
}

const projectColumns = (project: UpdateProject) => ({
  project_name: project.name,
  description: project.description,
  start_date: project.startDate,
  expected_completion_date: project.expectedCompletionDate,
  actual_completion_date: project.actualCompletionDate,
  status: project.status,
  notes: project.notes,
});

const stageColumns = (stage: UpdateStage) => ({
  title: stage.title,
  description: stage.description,
  status: stage.status,
  progress_percentage: stage.progressPercent,
  planned_start_date: stage.plannedStartDate,
  planned_end_date: stage.plannedEndDate,
  actual_start_date: stage.actualStartDate,
  actual_end_date: stage.actualEndDate,
  notes: stage.notes,
});

/** The values a record will hold after a change. */
const merged = (current: object, changes: object) => ({
  ...current,
  ...Object.fromEntries(Object.entries(changes).filter(([, value]) => value !== undefined)),
});

export class PlotsService {
  constructor(private readonly repository = new PlotsRepository()) {}

  /** Runs `work` on one connection, recorded as the signed-in admin's. */
  private write<T>(adminId: string, work: (repository: PlotsRepository) => Promise<T>) {
    return withTransaction((client) => work(new PlotsRepository(client)), { adminId });
  }

  async listPlots({ page, limit, ...filter }: ListPlots) {
    const { items, total, active } = await this.repository.listPlots(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, active } };
  }

  async plot(id: string) {
    const plot = await this.repository.plot(id);
    if (!plot) throw notFound("The plot");
    const project = await this.repository.project("plot_id", id);
    return {
      ...plot,
      ...(await this.repository.budget(id)),
      spendingByCategory: await this.repository.spendingByCategory(id),
      project: project ? { ...project, stages: await this.repository.stages(id) } : null,
    };
  }

  private async owner(repository: PlotsRepository, name: string, phone: string) {
    const existing = await repository.findOwner(name, phone);
    if (!existing) return repository.addOwner(newCustomerCode(), name, phone);
    await repository.restoreOwner(existing);
    return existing;
  }

  async createPlot(adminId: string, input: CreatePlot) {
    if (input.areaValue && !input.areaUnit) throw invalid("areaUnit", "is required with an area");
    const id = await this.write(adminId, async (repository) => {
      await repository.lockNames();
      if (await repository.nameTaken(input.name, null)) throw duplicatePlot();
      return repository.insert("plots", {
        ...plotColumns(input),
        construction_budget: input.constructionBudget ?? "0",
        customer_id: await this.owner(repository, input.ownerName, input.ownerPhone),
      });
    });
    return this.plot(id);
  }

  async updatePlot(adminId: string, id: string, input: UpdatePlot) {
    await this.write(adminId, async (repository) => {
      await repository.lockNames();
      const owner = await repository.currentOwner(id);
      if (!owner) throw notFound("The plot");
      if (input.name && (await repository.nameTaken(input.name, id))) throw duplicatePlot();

      const after = merged(await repository.plot(id).then((plot) => plot ?? {}), input) as Dates;
      if (after.areaValue && !after.areaUnit) throw invalid("areaUnit", "is required with an area");

      let customerId: string | undefined;
      const name = input.ownerName ?? owner.name;
      const phone = input.ownerPhone ?? owner.phone;
      if (name !== owner.name || phone !== owner.phone) {
        const existing = await repository.findOwner(name, phone);
        if (existing) {
          await repository.restoreOwner(existing);
          customerId = existing;
        }
        // A spelling or number corrected on the only plot that record owns stays the same customer.
        else if (owner.plots === 1) await repository.correctOwner(owner.id, name, phone);
        else customerId = await this.owner(repository, name, phone);
      }
      await repository.update("plots", id, { ...plotColumns(input), customer_id: customerId });
    });
    return this.plot(id);
  }

  owners(search?: string) {
    return this.repository.owners(search);
  }

  async listProjects({ page, limit, ...filter }: ListProjects) {
    const { items, total } = await this.repository.listProjects(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total } };
  }

  async project(id: string) {
    const project = await this.repository.project("id", id);
    if (!project) throw notFound("The project");
    return { ...project, stages: await this.repository.stages(project.plotId) };
  }

  async createProject(adminId: string, input: CreateProject) {
    const completedOn =
      input.status === "completed" ? (input.actualCompletionDate ?? todayInIndia()) : input.actualCompletionDate;
    checkProject({ ...input, actualCompletionDate: completedOn });
    const id = await this.write(adminId, async (repository) => {
      const plot = await repository.plotStatus(input.plotId);
      if (!plot) throw invalid("plotId", "is not a plot");
      if (plot.status === "cancelled") {
        throw new AppError(422, "RULE_VIOLATION", "A cancelled plot cannot be given a project");
      }
      if (await repository.project("plot_id", input.plotId)) {
        throw new AppError(409, "DUPLICATE", "This plot already has a project");
      }
      return repository.insert("construction_projects", {
        ...projectColumns(input),
        actual_completion_date: completedOn,
        plot_id: input.plotId,
      });
    });
    return this.project(id);
  }

  async updateProject(adminId: string, id: string, input: UpdateProject) {
    await this.write(adminId, async (repository) => {
      const current = await repository.project("id", id);
      if (!current) throw notFound("The project");
      const changes = { ...input };
      const status = input.status ?? current.status;
      // Completing dates the project; reopening it removes that date.
      if (status === "completed" && !current.actualCompletionDate) changes.actualCompletionDate ??= todayInIndia();
      if (status !== "completed" && changes.actualCompletionDate === undefined) changes.actualCompletionDate = null;
      checkProject(merged(current, changes));
      await repository.update("construction_projects", id, projectColumns(changes));
    });
    return this.project(id);
  }

  async addStage(adminId: string, projectId: string, input: CreateStage) {
    checkStage(input);
    await this.write(adminId, async (repository) => {
      const project = await repository.project("id", projectId);
      if (!project) throw notFound("The project");
      await repository.insert("construction_schedules", {
        ...stageColumns(input),
        progress_percentage: input.status === "completed" ? 100 : input.progressPercent,
        plot_id: project.plotId,
      });
    });
    return this.project(projectId);
  }

  async updateStage(adminId: string, projectId: string, stageId: string, input: UpdateStage) {
    await this.write(adminId, async (repository) => {
      const project = await repository.project("id", projectId);
      if (!project) throw notFound("The project");
      const current = await repository.stage(project.plotId, stageId);
      if (!current) throw notFound("The stage");
      const after = merged(current, input) as Dates;
      checkStage(after);
      await repository.update("construction_schedules", stageId, {
        ...stageColumns(input),
        // A completed stage is done in full.
        progress_percentage: after.status === "completed" ? 100 : input.progressPercent,
      });
    });
    return this.project(projectId);
  }
}
