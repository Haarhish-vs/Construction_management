import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { DiaryRepository } from "../repositories/diary.repository.js";
import {
  CONTENT_FIELDS,
  type CreateDiary,
  EMPTY_ENTRY,
  type ListDiary,
  type UpdateDiary,
} from "../validators/diary.js";

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const rule = (message: string) => new AppError(422, "RULE_VIOLATION", message);

/** The construction diary: written notes per plot and day. Plain text only, no files, no money. */
export class DiaryService {
  constructor(private readonly repository = new DiaryRepository()) {}

  async list({ page, limit, ...filter }: ListDiary) {
    const { items, total } = await this.repository.list(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total } };
  }

  async entry(id: string) {
    const entry = await this.repository.entry(id);
    if (!entry) throw notFound("The diary entry");
    return entry;
  }

  async create(adminId: string, input: CreateDiary) {
    const id = await withTransaction(
      async (client) => {
        const repository = new DiaryRepository(client);
        const plot = await repository.plot(input.plotId);
        if (!plot) throw notFound("The plot");
        if (plot.status === "cancelled") throw rule("This plot is cancelled, so it cannot have new diary entries");
        return repository.insert(input.plotId, input);
      },
      { adminId },
    );
    return this.entry(id);
  }

  async update(adminId: string, id: string, input: UpdateDiary) {
    await withTransaction(
      async (client) => {
        const repository = new DiaryRepository(client);
        const current = await repository.entry(id, true);
        if (!current) throw notFound("The diary entry");
        // The entry as it will be: it must still say something.
        const after = { ...current, ...Object.fromEntries(Object.entries(input).filter(([, v]) => v !== undefined)) };
        if (!CONTENT_FIELDS.some((field) => after[field])) throw rule(EMPTY_ENTRY);
        await repository.update(id, input);
      },
      { adminId },
    );
    return this.entry(id);
  }

  async remove(adminId: string, id: string) {
    await withTransaction(
      async (client) => {
        const repository = new DiaryRepository(client);
        if (!(await repository.entry(id, true))) throw notFound("The diary entry");
        await repository.remove(id);
      },
      { adminId },
    );
    return { id, deleted: true };
  }
}
