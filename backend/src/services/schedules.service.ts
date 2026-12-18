import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { SchedulesRepository, type ScheduleColumns } from "../repositories/schedules.repository.js";
import { timeInIndia, todayInIndia } from "../utils/dates.js";
import type {
  CreateSchedule,
  CreateSupplierReminder,
  ListSchedules,
  OccurrencesQuery,
  Reschedule,
  UpdateSchedule,
} from "../validators/schedules.js";

const notFound = () => new AppError(404, "NOT_FOUND", "The schedule was not found");
const rule = (message: string) => new AppError(422, "RULE_VIOLATION", message);
const invalid = (field: string, message: string) =>
  new AppError(400, "VALIDATION_ERROR", "The request is not valid", [{ field: `body.${field}`, message }]);

type Row = Record<string, unknown>;
type Recurrence = "none" | "daily" | "weekly" | "monthly";

// ---- dates: plain calendar arithmetic on YYYY-MM-DD, never on the server's own time zone ---------------------------

const parse = (date: string) => new Date(`${date}T00:00:00Z`);
const format = (date: Date) => date.toISOString().slice(0, 10);
export const addDays = (date: string, days: number) => {
  const next = parse(date);
  next.setUTCDate(next.getUTCDate() + days);
  return format(next);
};
export const dayOfMonth = (date: string) => Number(date.slice(8, 10));

/** One step after [date] in a repeat. A monthly one keeps its day of the month, or the last day of a shorter month. */
export function step(date: string, recurrence: Recurrence, day: number | null): string {
  if (recurrence === "daily") return addDays(date, 1);
  if (recurrence === "weekly") return addDays(date, 7);
  if (recurrence === "monthly") {
    const from = parse(date);
    const year = from.getUTCFullYear() + Math.floor((from.getUTCMonth() + 1) / 12);
    const month = (from.getUTCMonth() + 1) % 12;
    const length = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    return format(new Date(Date.UTC(year, month, Math.min(day ?? dayOfMonth(date), length))));
  }
  throw new Error("not a repeating schedule");
}

/** The first date of the repeat that is after [after], counting from [due]. */
export function nextAfter(due: string, recurrence: Recurrence, day: number | null, after: string): string {
  let next = due;
  for (let i = 0; i < 5000 && next <= after; i++) next = step(next, recurrence, day);
  return next;
}

/** Every date a schedule falls on within [from, to], at most [limit] of them. */
export function datesBetween(row: Row, from: string, to: string, limit = 100): string[] {
  const due = row.dueDate as string;
  const recurrence = row.recurrence as Recurrence;
  if (recurrence === "none") return due >= from && due <= to ? [due] : [];
  const until = (row.recurrenceUntil as string | null) ?? "9999-12-31";
  const day = (row.recurrenceDay as number | null) ?? null;
  const dates: string[] = [];
  for (let date = due, i = 0; date <= to && date <= until && i < 5000 && dates.length < limit; i++) {
    if (date >= from) dates.push(date);
    date = step(date, recurrence, day);
  }
  return dates;
}

/** Where an item stands now: done, cancelled, late, due today, or still ahead. */
const withState = (row: Row, today: string, time: string): Row => {
  const date = row.dueDate as string;
  const dueTime = row.dueTime as string | null;
  const state =
    row.status !== "pending"
      ? row.status
      : date < today || (date === today && dueTime !== null && dueTime < time)
        ? "overdue"
        : date === today
          ? "today"
          : "upcoming";
  return { ...row, state };
};

const now = () => ({ today: todayInIndia(), time: timeInIndia() });

export class SchedulesService {
  constructor(private readonly repository = new SchedulesRepository()) {}

  private write<T>(adminId: string, work: (repository: SchedulesRepository) => Promise<T>) {
    return withTransaction((client) => work(new SchedulesRepository(client)), { adminId });
  }

  async list({ page, limit, ...filter }: ListSchedules) {
    const clock = now();
    const { items, total } = await this.repository.list(filter, clock, limit, (page - 1) * limit);
    return { items: items.map((row) => withState(row, clock.today, clock.time)), meta: { page, limit, total } };
  }

  async summary() {
    const clock = now();
    const counts = await this.repository.summary(clock, addDays(clock.today, 6));
    return { asOf: clock.today, time: clock.time, ...counts };
  }

  /** The dates in a range with something on them, repeats included, for the calendar. */
  async occurrences({ from, to, plotId }: OccurrencesQuery) {
    const clock = now();
    const rows = await this.repository.occurrenceRows(from, to, plotId);
    const items: Row[] = rows.flatMap((row) =>
      datesBetween(row, from, to).map((date) => ({
        ...withState({ ...row, dueDate: date }, clock.today, clock.time),
        occurrenceDate: date,
        isRepeat: row.recurrence !== "none",
      })),
    );
    items.sort(
      (a, b) =>
        String(a.occurrenceDate).localeCompare(String(b.occurrenceDate)) ||
        String(a.dueTime ?? "24:00").localeCompare(String(b.dueTime ?? "24:00")) ||
        String(a.title).localeCompare(String(b.title)),
    );
    return items;
  }

  async get(id: string) {
    const row = await this.repository.find(id);
    if (!row) throw notFound();
    const clock = now();
    return withState(row, clock.today, clock.time);
  }

  private async checkPlot(repository: SchedulesRepository, plotId: string | null | undefined) {
    if (!plotId) return;
    const plot = await repository.plot(plotId);
    if (!plot) throw new AppError(404, "NOT_FOUND", "The plot was not found");
    if (plot.status === "cancelled") throw rule("This plot is cancelled, so it cannot have new schedules");
  }

  async create(adminId: string, input: CreateSchedule) {
    const id = await this.write(adminId, async (repository) => {
      await repository.lockCreates();
      await this.checkPlot(repository, input.plotId);
      const plotId = input.plotId ?? null;
      const dueTime = input.dueTime ?? null;
      if (await repository.sameSchedule({ title: input.title, plotId, kind: input.kind, dueDate: input.dueDate, dueTime }, null)) {
        throw new AppError(409, "DUPLICATE", "This schedule already exists for the same plot, date and time");
      }
      return repository.insert({
        plotId,
        kind: input.kind,
        title: input.title,
        description: input.description ?? null,
        dueDate: input.dueDate,
        dueTime,
        priority: input.priority,
        recurrence: input.recurrence,
        recurrenceUntil: input.recurrence === "none" ? null : (input.recurrenceUntil ?? null),
        recurrenceDay: input.recurrence === "monthly" ? dayOfMonth(input.dueDate) : null,
        remindBeforeMinutes: input.remindBeforeMinutes,
      });
    });
    return this.get(id);
  }

  /** The schedule or the supplier reminder behind an id, locked for the change. */
  private async locate(repository: SchedulesRepository, id: string) {
    const schedule = await repository.lockSchedule(id);
    if (schedule) return { source: "schedule" as const, row: schedule };
    const reminder = await repository.lockReminder(id);
    if (reminder) return { source: "supplier" as const, row: reminder };
    throw notFound();
  }

  async update(adminId: string, id: string, input: UpdateSchedule) {
    await this.write(adminId, async (repository) => {
      await repository.lockCreates();
      const found = await this.locate(repository, id);
      if (found.source === "supplier") return this.updateReminder(repository, found.row, input);
      const current = found.row;
      if (current.status !== "pending") throw rule(`A ${current.status} schedule cannot be changed`);
      if (input.amount !== undefined) throw invalid("amount", "only a supplier reminder has an amount");
      const today = todayInIndia();
      const dueDate = input.dueDate ?? (current.dueDate as string);
      if (input.dueDate && input.dueDate !== current.dueDate && input.dueDate < today) {
        throw invalid("dueDate", "cannot be in the past");
      }
      const recurrence = (input.recurrence ?? current.recurrence) as Recurrence;
      const until =
        recurrence === "none" ? null : input.recurrenceUntil === undefined ? (current.recurrenceUntil as string | null) : input.recurrenceUntil;
      if (until && until < dueDate) throw invalid("recurrenceUntil", "cannot be before the first date");
      const moved = input.dueDate !== undefined && input.dueDate !== current.dueDate;
      const day =
        recurrence !== "monthly"
          ? null
          : moved || current.recurrence !== "monthly" || current.recurrenceDay === null
            ? dayOfMonth(dueDate)
            : (current.recurrenceDay as number);
      const plotId = input.plotId === undefined ? (current.plotId as string | null) : input.plotId;
      if (input.plotId !== undefined && input.plotId !== current.plotId) await this.checkPlot(repository, input.plotId);
      const title = input.title ?? (current.title as string);
      const kind = input.kind ?? (current.kind as string);
      const dueTime = input.dueTime === undefined ? (current.dueTime as string | null) : input.dueTime;
      if (await repository.sameSchedule({ title, plotId, kind, dueDate, dueTime }, id)) {
        throw new AppError(409, "DUPLICATE", "This schedule already exists for the same plot, date and time");
      }
      const columns: ScheduleColumns = {
        title: input.title,
        description: input.description,
        kind: input.kind,
        plotId: input.plotId,
        dueDate: input.dueDate,
        dueTime: input.dueTime,
        priority: input.priority,
        remindBeforeMinutes: input.remindBeforeMinutes,
        recurrence,
        recurrenceUntil: until,
        recurrenceDay: day,
      };
      await repository.update(id, columns);
    });
    return this.get(id);
  }

  private async updateReminder(repository: SchedulesRepository, current: Row, input: UpdateSchedule) {
    if (current.status !== "pending" && current.status !== "due") {
      throw rule(`A ${current.status === "paid" ? "settled" : "cancelled"} supplier reminder cannot be changed`);
    }
    const allowed = new Set(["amount", "dueDate", "description"]);
    for (const key of Object.keys(input)) {
      if (input[key as keyof UpdateSchedule] !== undefined && !allowed.has(key)) {
        throw invalid(key, "a supplier reminder can only change its amount, date and note");
      }
    }
    const dueDate = input.dueDate ?? (current.dueDate as string);
    if (input.dueDate && input.dueDate !== current.dueDate && input.dueDate < todayInIndia()) {
      throw invalid("dueDate", "cannot be in the past");
    }
    const amount = input.amount ?? (current.amount as string);
    if (input.amount !== undefined && !/[1-9]/.test(input.amount)) throw invalid("amount", "must be more than zero");
    if (await repository.sameReminder(current.partyId as string, amount, dueDate, current.id as string)) {
      throw new AppError(409, "DUPLICATE", "A reminder for this supplier, amount and date already exists");
    }
    await repository.updateReminder(current.id as string, {
      amount: input.amount,
      dueDate: input.dueDate,
      description: input.description,
    });
  }

  async reschedule(adminId: string, id: string, input: Reschedule) {
    await this.write(adminId, async (repository) => {
      await repository.lockCreates();
      const found = await this.locate(repository, id);
      const current = found.row;
      if (found.source === "supplier") {
        if (current.status !== "pending" && current.status !== "due") throw rule("Only a pending reminder can be rescheduled");
        if (await repository.sameReminder(current.partyId as string, current.amount as string, input.dueDate, id)) {
          throw new AppError(409, "DUPLICATE", "A reminder for this supplier, amount and date already exists");
        }
        return repository.updateReminder(id, { dueDate: input.dueDate });
      }
      if (current.status !== "pending") throw rule(`A ${current.status} schedule cannot be rescheduled`);
      const until = current.recurrenceUntil as string | null;
      if (until && until < input.dueDate) throw rule("The new date is after the end of the repeat. Change the end date first");
      const dueTime = input.dueTime === undefined ? (current.dueTime as string | null) : input.dueTime;
      if (await repository.sameSchedule({ title: current.title as string, plotId: current.plotId as string | null, kind: current.kind as string, dueDate: input.dueDate, dueTime }, id)) {
        throw new AppError(409, "DUPLICATE", "This schedule already exists for the same plot, date and time");
      }
      await repository.update(id, {
        dueDate: input.dueDate,
        dueTime,
        recurrenceDay: current.recurrence === "monthly" ? dayOfMonth(input.dueDate) : undefined,
      });
    });
    return this.get(id);
  }

  /** Marks the schedule done. A repeating one moves on to its next date instead of being copied. */
  async complete(adminId: string, id: string) {
    await this.write(adminId, async (repository) => {
      const found = await this.locate(repository, id);
      if (found.source === "supplier") {
        throw rule("A supplier payment reminder is marked paid automatically when the supplier's bills are paid");
      }
      const current = found.row;
      if (current.status !== "pending") throw rule(`A ${current.status} schedule cannot be completed`);
      const due = current.dueDate as string;
      const recurrence = current.recurrence as Recurrence;
      if (recurrence === "none") return repository.finishOccurrence(id, due, null);
      // Done early, the next one follows this date; done late, it follows today.
      const [, base] = [due, todayInIndia()].sort();
      const next = nextAfter(due, recurrence, (current.recurrenceDay as number | null) ?? null, base);
      const until = current.recurrenceUntil as string | null;
      await repository.finishOccurrence(id, due, until && next > until ? null : next);
    });
    return this.get(id);
  }

  async cancel(adminId: string, id: string) {
    await this.write(adminId, async (repository) => {
      const found = await this.locate(repository, id);
      const current = found.row;
      const open = found.source === "supplier" ? current.status === "pending" || current.status === "due" : current.status === "pending";
      if (!open) throw rule(`A ${current.status === "paid" ? "settled" : current.status} item cannot be cancelled`);
      if (found.source === "supplier") await repository.cancelReminder(id);
      else await repository.cancelSchedule(id);
    });
    return this.get(id);
  }

  /** A reminder that money is expected by a date. It never pays anything and never copies a bill. */
  async createSupplierReminder(adminId: string, input: CreateSupplierReminder) {
    const id = await this.write(adminId, async (repository) => {
      await repository.lockCreates();
      const supplier = await repository.supplier(input.supplierId);
      if (!supplier) throw new AppError(404, "NOT_FOUND", "The supplier was not found");
      if (await repository.sameReminder(input.supplierId, input.amount, input.dueDate, null)) {
        throw new AppError(409, "DUPLICATE", "A reminder for this supplier, amount and date already exists");
      }
      return repository.insertReminder(input.supplierId, input.amount, input.dueDate, input.description ?? null);
    });
    return this.get(id);
  }
}
