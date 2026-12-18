import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { CatalogRepository } from "../repositories/catalog.repository.js";
import type {
  CreateCategory,
  CreateMaterial,
  ListCategories,
  ListMaterials,
  UpdateCategory,
  UpdateMaterial,
} from "../validators/catalog.js";

// Shown beside the units already used, so a new database still has something to pick from. Not a list of materials.
const COMMON_UNITS = ["bags", "kg", "nos", "units", "lot", "m", "sq ft", "litre", "load"];

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const invalid = (field: string, message: string) =>
  new AppError(400, "VALIDATION_ERROR", "The request is not valid", [{ field: `body.${field}`, message }]);
const rule = (message: string) => new AppError(422, "RULE_VIOLATION", message);

export class CatalogService {
  constructor(private readonly repository = new CatalogRepository()) {}

  private write<T>(adminId: string, work: (repository: CatalogRepository) => Promise<T>) {
    return withTransaction((client) => work(new CatalogRepository(client)), { adminId });
  }

  async listCategories({ page, limit, ...filter }: ListCategories) {
    const { items, total } = await this.repository.listCategories(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total } };
  }

  async category(id: string) {
    const category = await this.repository.category(id);
    if (!category) throw notFound("The category");
    return category;
  }

  async createCategory(adminId: string, input: CreateCategory) {
    const id = await this.write(adminId, async (repository) => {
      await repository.lockNames();
      if (await repository.categoryNameTaken(input.name, null)) {
        throw new AppError(409, "DUPLICATE", "A category with this name already exists");
      }
      return repository.insertCategory(input.name, input.type);
    });
    return this.category(id);
  }

  async updateCategory(adminId: string, id: string, input: UpdateCategory) {
    await this.write(adminId, async (repository) => {
      await repository.lockNames();
      const current = await repository.category(id, true);
      if (!current) throw notFound("The category");
      if (input.name && (await repository.categoryNameTaken(input.name, id))) {
        throw new AppError(409, "DUPLICATE", "A category with this name already exists");
      }
      // Labour totals are worked out from the type, so it cannot change under bills already written.
      if (input.type && input.type !== current.type && current.usedCount > 0) {
        throw rule("This category is already used on bills, so its type cannot be changed");
      }
      if (input.type && input.type === "labour" && input.type !== current.type && Number(current.materialCount) > 0) {
        throw rule("A category with materials cannot become a labour category");
      }
      await repository.update("categories", id, input);
    });
    return this.category(id);
  }

  async listMaterials({ page, limit, ...filter }: ListMaterials) {
    const { items, total } = await this.repository.listMaterials(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total } };
  }

  async material(id: string) {
    const material = await this.repository.material(id);
    if (!material) throw notFound("The material");
    return material;
  }

  async units() {
    const used = await this.repository.units();
    const lower = new Set(used.map((unit) => unit.toLowerCase()));
    return [...used, ...COMMON_UNITS.filter((unit) => !lower.has(unit))];
  }

  /** The category a material is going into: it must exist, be switched on, and not be a labour category. */
  private async placeIn(repository: CatalogRepository, categoryId: string) {
    const category = await repository.category(categoryId, true);
    if (!category) throw invalid("categoryId", "is not a category");
    if (!category.isActive) throw rule("This category is switched off. Switch it on first");
    if (category.type === "labour") throw rule("Materials cannot be added to a labour category");
  }

  async createMaterial(adminId: string, input: CreateMaterial) {
    const id = await this.write(adminId, async (repository) => {
      await repository.lockNames();
      await this.placeIn(repository, input.categoryId);
      if (await repository.materialNameTaken(input.name, input.categoryId, null)) {
        throw new AppError(409, "DUPLICATE", "This category already has a material with this name");
      }
      return repository.insertMaterial(input.name, input.categoryId, input.unit ?? null);
    });
    return this.material(id);
  }

  async updateMaterial(adminId: string, id: string, input: UpdateMaterial) {
    await this.write(adminId, async (repository) => {
      await repository.lockNames();
      const current = await repository.material(id, true);
      if (!current) throw notFound("The material");
      const categoryId = input.categoryId ?? current.categoryId;
      const moved = categoryId !== current.categoryId;
      if (moved) await this.placeIn(repository, categoryId);
      else if (input.isActive && !current.isActive && !(await repository.category(categoryId))?.isActive) {
        throw rule("Switch on the material's category first");
      }
      const name = input.name ?? current.name;
      if (
        (moved || input.name) &&
        (await repository.materialNameTaken(name, categoryId, id))
      ) {
        throw new AppError(409, "DUPLICATE", "This category already has a material with this name");
      }
      await repository.update("materials", id, input);
    });
    return this.material(id);
  }
}
