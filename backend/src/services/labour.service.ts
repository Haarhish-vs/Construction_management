// Workers, daily attendance and wages, following docs/financial_logic.md 3.2, 3.3 and 4.3.
// A labour day is an expense without a supplier: it is saved as a draft with its attendance, posted, and either paid
// when it is entered ("paid now", the whole day) or paid later, worker by worker or as a whole day.
import { randomUUID } from "node:crypto";

import { runIdempotent } from "../database/idempotency.js";
import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { ExpensesRepository } from "../repositories/expenses.repository.js";
import { LabourRepository } from "../repositories/labour.repository.js";
import { todayInIndia } from "../utils/dates.js";
import type {
  CreateDay,
  CreateWagePayment,
  CreateWorker,
  ListDays,
  ListWagePayments,
  ListWorkers,
  PostDay,
  SummaryQuery,
  UpdateWorker,
  WagesQuery,
  WorkerAttendanceQuery,
} from "../validators/labour.js";
import { cents, fromCents, methodFor } from "./expenses.service.js";

type Client = ConstructorParameters<typeof LabourRepository>[0];

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const invalid = (field: string, message: string) =>
  new AppError(400, "VALIDATION_ERROR", "The request is not valid", [{ field: `body.${field}`, message }]);
const rule = (message: string) => new AppError(422, "RULE_VIOLATION", message);
const duplicate = (name: string) =>
  new AppError(409, "DUPLICATE", `A worker with this name or phone number already exists on this plot (${name})`);

const rupees = (value: bigint) => `₹${fromCents(value)}`;
const newWorkerCode = () => `WRK-${randomUUID().slice(0, 8).toUpperCase()}`;
const UNITS = { full_day: 2n, half_day: 1n, absent: 0n } as const;

/** The usual wage for the attendance: rate x 1 or x 0.5, rounded to the paisa (half a paisa rounds up). */
const usualWage = (rate: bigint, status: keyof typeof UNITS) => (rate * UNITS[status] + 1n) / 2n;

export class LabourService {
  constructor(private readonly repository = new LabourRepository()) {}

  private write<T>(adminId: string, key: string, operation: string, payload: unknown, work: (client: Client) => Promise<T>) {
    return withTransaction(
      async (client) => {
        const { result } = await runIdempotent(client, { adminId, key, operation, payload }, () => work(client));
        return result;
      },
      { adminId },
    );
  }

  // ---- workers --------------------------------------------------------------------------------

  async listWorkers({ page, limit, ...filter }: ListWorkers) {
    const { items, total, unpaid } = await this.repository.listWorkers(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, unpaid } };
  }

  async worker(id: string) {
    const worker = await this.repository.findWorker(id);
    if (!worker) throw notFound("The worker");
    return worker;
  }

  async createWorker(adminId: string, input: CreateWorker) {
    const id = await withTransaction(
      async (client) => {
        const r = new LabourRepository(client);
        const plot = await new ExpensesRepository(client).plot(input.plotId);
        if (!plot) throw invalid("plotId", "The plot was not found");
        if (plot.status === "cancelled") throw rule("A cancelled plot cannot take workers");
        await r.lockIdentities();
        const same = await r.similarWorker(input.name, input.phone, input.plotId, null);
        if (same) throw duplicate(same.name);
        return r.insertWorker(newWorkerCode(), input);
      },
      { adminId },
    );
    return this.worker(id);
  }

  async updateWorker(adminId: string, id: string, input: UpdateWorker) {
    await withTransaction(
      async (client) => {
        const r = new LabourRepository(client);
        await r.lockIdentities();
        const current = await r.findWorker(id);
        if (!current) throw notFound("The worker");
        const plotId = input.plotId ?? current.plotId;
        if (input.plotId && input.plotId !== current.plotId) {
          // Attendance keeps a worker on their plot (3.2). To work on another plot they need a second record.
          if (current.hasAttendance) {
            throw rule(
              `${current.name} already has attendance on ${current.plotName}, so cannot be moved. Add them as a new worker on the other plot`,
            );
          }
          const plot = await new ExpensesRepository(client).plot(input.plotId);
          if (!plot) throw invalid("plotId", "The plot was not found");
          if (plot.status === "cancelled") throw rule("A cancelled plot cannot take workers");
        }
        const name = input.name ?? current.name;
        const phone = input.phone === undefined ? current.phone : input.phone;
        if (
          (name !== current.name || phone !== current.phone || plotId !== current.plotId) &&
          (await r.similarWorker(name, phone, plotId, id))
        ) {
          throw duplicate(name);
        }
        await r.updateWorker(id, current.partyId, input);
      },
      { adminId },
    );
    return this.worker(id);
  }

  async attendance(id: string, { page, limit, ...filter }: WorkerAttendanceQuery) {
    await this.worker(id);
    const { items, total, totals } = await this.repository.attendance(id, filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, totals } };
  }

  // ---- labour days ----------------------------------------------------------------------------

  async listDays({ page, limit, ...filter }: ListDays) {
    const { items, total, wages, paid } = await this.repository.listDays(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, wages, paid } };
  }

  async day(id: string) {
    const head = await this.repository.dayHead(id);
    if (!head) throw notFound("The labour day");
    const [lines, payments] = await Promise.all([this.repository.dayLines(id), this.repository.dayPayments(id)]);
    return { ...head, lines, payments };
  }

  async createDay(adminId: string, key: string, input: CreateDay) {
    const id = await this.write(adminId, key, "labour.create", input, async (client) => {
      const id = await this.saveDraft(client, null, input);
      if (input.action === "post") await this.postDraft(client, id, input);
      return id;
    });
    return this.day(id);
  }

  /** A draft is replaced as a whole (and may be posted). A posted day cannot be changed: cancel it and enter it again. */
  async updateDay(adminId: string, key: string, id: string, input: CreateDay) {
    await this.write(adminId, key, "labour.update", { id, ...input }, async (client) => {
      const head = await new LabourRepository(client).dayHead(id, true);
      if (!head) throw notFound("The labour day");
      if (head.status !== "draft") {
        throw rule("Attendance of a posted day cannot be changed. Cancel the day and enter it again");
      }
      await this.saveDraft(client, id, input);
      if (input.action === "post") await this.postDraft(client, id, input);
    });
    return this.day(id);
  }

  async postDay(adminId: string, key: string, id: string, input: PostDay) {
    await this.write(adminId, key, "labour.post", { id, ...input }, (client) => this.postDraft(client, id, input));
    return this.day(id);
  }

  async cancelDay(adminId: string, key: string, id: string) {
    await this.write(adminId, key, "labour.cancel", { id }, async (client) => {
      const r = new LabourRepository(client);
      const expenses = new ExpensesRepository(client);
      const head = await r.dayHead(id, true);
      if (!head) throw notFound("The labour day");
      if (head.status === "draft") throw rule("A draft has no effect. Delete it instead");
      if (head.status === "reversed") throw rule("This labour day is already cancelled");
      const payments = await expenses.postedPayments(id);
      if (head.paymentTerms === "pay_later" && payments.length > 0) {
        throw rule("This day has wage payments. Cancel them first");
      }
      for (const payment of payments) {
        if (payment.allocations > 1) throw rule("A payment of this day also pays other days. Cancel that payment first");
        await expenses.reversePayment(payment.id, todayInIndia());
      }
      await expenses.markReversed(id);
    });
    return this.day(id);
  }

  async discardDay(adminId: string, id: string) {
    await withTransaction(
      async (client) => {
        const r = new LabourRepository(client);
        const head = await r.dayHead(id, true);
        if (!head) throw notFound("The labour day");
        if (head.status !== "draft") throw rule("Only a draft can be deleted. Cancel a posted day instead");
        await r.deleteDay(id);
      },
      { adminId },
    );
    return { id, deleted: true };
  }

  /** Checks every reference and rule, then writes the day as a draft with its attendance. Returns the expense id. */
  private async saveDraft(client: Client, id: string | null, input: CreateDay) {
    const r = new LabourRepository(client);
    const expenses = new ExpensesRepository(client);
    const plot = await expenses.plot(input.plotId);
    if (!plot) throw invalid("plotId", "The plot was not found");
    if (plot.status === "cancelled") throw rule("A cancelled plot cannot take new expenses");

    const category = input.categoryId ? await expenses.category(input.categoryId) : null;
    if (input.categoryId) {
      if (!category) throw invalid("categoryId", "The category was not found");
      if (category.type !== "labour") throw rule(`"${category.name}" is not a labour category`);
      if (!category.active) throw rule(`The category "${category.name}" is switched off`);
    }
    const categoryId = category?.id ?? (await r.defaultCategory())?.id;
    if (!categoryId) throw rule("There is no active labour category. Switch one on under Categories first");

    const ids = input.lines.map((line) => line.workerId);
    const seen = new Set<string>();
    for (const [index, workerId] of ids.entries()) {
      if (seen.has(workerId)) throw invalid(`lines.${index}.workerId`, "appears twice");
      seen.add(workerId);
    }
    // One worker is handled by one request at a time, so two requests cannot both mark them for the same date.
    await r.lockWorkers(ids);
    const workers = new Map((await r.workers(ids)).map((worker) => [worker.id, worker]));
    const lines = [];
    for (const [index, line] of input.lines.entries()) {
      const worker = workers.get(line.workerId);
      if (!worker) throw invalid(`lines.${index}.workerId`, "The worker was not found");
      if (worker.plotId !== input.plotId) throw rule(`${worker.name} belongs to another plot`);
      if (!worker.active) throw rule(`${worker.name} is switched off`);
      const rate = cents(worker.dailyWage);
      let wage: bigint;
      if (line.status === "absent") {
        if (line.wage !== undefined && cents(line.wage) !== 0n) throw invalid(`lines.${index}.wage`, "An absent worker has no wage");
        wage = 0n;
      } else if (line.wage !== undefined) {
        wage = cents(line.wage);
      } else if (rate > 0n) {
        wage = usualWage(rate, line.status);
      } else {
        throw invalid(`lines.${index}.wage`, `Type the wage for ${worker.name}: they have no daily wage set`);
      }
      if (line.status !== "absent" && wage <= 0n) throw invalid(`lines.${index}.wage`, `The wage for ${worker.name} must be more than zero`);
      lines.push({
        workerId: worker.id,
        status: line.status,
        rate: fromCents(rate),
        wage: fromCents(wage),
        notes: line.notes ?? null,
      });
    }
    const clash = (await r.clashes(ids, input.date, id))[0];
    if (clash) throw rule(`${clash.name} already has attendance on ${input.date} (${clash.number})`);

    const fields = {
      plotId: input.plotId,
      partyId: null,
      expenseDate: input.date,
      description: input.description ?? `Labour at ${plot.name}`,
      invoiceNumber: null,
      invoiceDate: null,
      notes: input.notes ?? null,
      paymentTerms: input.paymentTerms,
    };
    let expenseId = id;
    if (expenseId) await expenses.updateDraft(expenseId, fields);
    else expenseId = await expenses.insertDraft(await expenses.nextNumber("EXP"), fields);
    await r.saveAttendance(
      expenseId,
      { categoryId, date: input.date, description: input.description ?? null, notes: input.notes ?? null },
      lines,
    );
    return expenseId;
  }

  /** Posts a draft and, when it is paid now, pays the whole day from the chosen account. */
  private async postDraft(client: Client, id: string, input: PostDay) {
    const r = new LabourRepository(client);
    const expenses = new ExpensesRepository(client);
    const head = await r.dayHead(id, true);
    if (!head) throw notFound("The labour day");
    if (head.status !== "draft") throw rule("This labour day is already posted or cancelled");
    if (head.date > todayInIndia()) throw rule("A labour day cannot be dated in the future");
    const lines = (await r.dayLines(id)) as { name: string; workerId: string }[];
    const workers = await r.workers(lines.map((line) => line.workerId));
    const off = workers.find((worker) => !worker.active);
    if (off) throw rule(`${off.name} is switched off`);

    const total = cents(head.total);
    let account = null;
    if (head.paymentTerms === "paid_now" && total > 0n) {
      if (!input.accountId) throw invalid("accountId", "Choose the account the wages are paid from");
      account = await expenses.account(input.accountId);
      if (!account) throw invalid("accountId", "The account was not found");
      if (!account.active) throw rule(`The account "${account.name}" is switched off`);
    }
    const method = account ? methodFor(account.type, input.paymentMethod) : null;
    await expenses.markPosted(id);
    if (account && method) {
      await r.insertWagePayment({
        paymentNumber: await expenses.nextNumber("PAY"),
        transactionNumber: await expenses.nextNumber("TXN"),
        partyId: null,
        accountId: account.id,
        date: head.date,
        amount: head.total,
        method,
        reference: null,
        notes: null,
        allocations: [{ expenseId: id, amount: head.total }],
        description: `Wages paid for ${head.number}`,
      });
    }
  }

  // ---- summaries ------------------------------------------------------------------------------

  async summary(query: SummaryQuery) {
    const today = todayInIndia();
    const monthStart = `${today.slice(0, 8)}01`;
    const scope = { plotId: query.plotId, workerId: query.workerId };
    const [workers, todayTotals, month, all, range, byPlot, byWorker] = await Promise.all([
      this.repository.workerCounts(query.plotId),
      this.repository.aggregate({ ...scope, from: today, to: today }),
      this.repository.aggregate({ ...scope, from: monthStart, to: today }),
      this.repository.aggregate(scope),
      this.repository.aggregate({ ...scope, from: query.from, to: query.to }),
      query.plotId || query.workerId ? Promise.resolve([]) : this.repository.byPlot({ from: query.from, to: query.to }),
      query.workerId ? Promise.resolve([]) : this.repository.byWorker({ plotId: query.plotId, from: query.from, to: query.to }),
    ]);
    const marked = todayTotals.full + todayTotals.half + todayTotals.absent;
    return {
      scope: { plotId: query.plotId ?? null, workerId: query.workerId ?? null, from: query.from ?? null, to: query.to ?? null },
      asOf: today,
      workers,
      today: {
        ...todayTotals,
        present: todayTotals.full + todayTotals.half,
        notMarked: Math.max(workers.active - marked, 0),
      },
      thisMonth: month,
      all,
      range,
      byPlot,
      byWorker,
    };
  }

  async wages({ page, limit, ...filter }: WagesQuery) {
    const rows = await this.repository.wages(filter);
    const start = (page - 1) * limit;
    return { items: rows.slice(start, start + limit), meta: { page, limit, total: rows.length, by: filter.by } };
  }

  // ---- wage payments --------------------------------------------------------------------------

  async listPayments({ page, limit, ...filter }: ListWagePayments) {
    const { items, total, amount } = await this.repository.listPayments(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, amount } };
  }

  async payment(id: string) {
    const payment = await this.repository.paymentDetail(id);
    if (!payment) throw notFound("The wage payment");
    return payment;
  }

  /** The worker's unpaid days, oldest first, and what is owed in all: the figures a payment is checked against. */
  async owed(workerId: string) {
    await this.worker(workerId);
    const days = await this.repository.openDays(workerId);
    return { days, owed: fromCents(days.reduce((sum, day) => sum + cents(day.unpaid), 0n)) };
  }

  async createPayment(adminId: string, key: string, input: CreateWagePayment) {
    const id = await this.write(adminId, key, "wage_payment", input, async (client) => {
      const r = new LabourRepository(client);
      const expenses = new ExpensesRepository(client);
      const account = await expenses.account(input.accountId);
      if (!account) throw invalid("accountId", "is not an account");
      if (!account.active) throw rule(`The account "${account.name}" is switched off`);
      const method = methodFor(account.type, input.paymentMethod);
      const date = input.paymentDate ?? todayInIndia();

      let partyId: string | null = null;
      let amount: bigint;
      let allocations: { expenseId: string; amount: string }[];
      let description: string;

      if ("dayId" in input) {
        const day = await r.dayHead(input.dayId, true);
        if (!day) throw invalid("dayId", "The labour day was not found");
        if (day.status !== "posted") throw rule("Only a posted labour day can be paid");
        if (cents(day.paid) !== 0n) {
          throw rule("This day already has wage payments. Pay the workers who are still owed one by one");
        }
        if (cents(day.total) <= 0n) throw rule("This day has no wages to pay");
        if (date < day.date) throw rule(`The payment cannot be dated before the day it pays (${day.date})`);
        amount = cents(day.total);
        allocations = [{ expenseId: day.id, amount: day.total }];
        description = `Wages paid for ${day.number}`;
      } else {
        const worker = (await r.workers([input.workerId]))[0];
        if (!worker) throw invalid("workerId", "The worker was not found");
        // One payment to a worker at a time: the second one sees what the first has paid.
        await r.lockWorkers([worker.id]);
        for (const day of [...(await r.openDays(worker.id))].sort((a, b) => (a.expenseId < b.expenseId ? -1 : 1))) {
          await r.dayHead(day.expenseId, true);
        }
        const open = await r.openDays(worker.id);
        const owed = open.reduce((sum, day) => sum + cents(day.unpaid), 0n);
        amount = cents(input.amount);
        if (amount > owed) {
          throw rule(
            owed === 0n
              ? `${worker.name} is owed nothing. Wage advances are not supported`
              : `${worker.name} is owed ${rupees(owed)}. A payment cannot be more than that: wage advances are not supported`,
          );
        }
        allocations = input.allocations ? this.chosen(input.allocations, open, amount) : this.oldestFirst(open, amount);
        const latest = open.filter((day) => allocations.some((line) => line.expenseId === day.expenseId)).map((day) => day.date).sort().pop();
        if (latest && date < latest) throw rule(`The payment cannot be dated before the day it pays (${latest})`);
        partyId = worker.partyId;
        description = `Wages paid to ${worker.name}`;
      }

      return r.insertWagePayment({
        paymentNumber: await expenses.nextNumber("PAY"),
        transactionNumber: await expenses.nextNumber("TXN"),
        partyId,
        accountId: account.id,
        date,
        amount: fromCents(amount),
        method,
        reference: input.referenceNumber ?? null,
        notes: input.notes ?? null,
        allocations,
        description,
      });
    });
    return this.payment(id);
  }

  /** The whole payment is cancelled, with every allocation; its days become unpaid again. */
  async cancelPayment(adminId: string, key: string, id: string) {
    await this.write(adminId, key, "wage_payment_cancel", { id }, async (client) => {
      const r = new LabourRepository(client);
      const head = await r.paymentHead(id, true);
      if (!head) throw notFound("The wage payment");
      if (head.status !== "posted") throw rule("This payment is already cancelled");
      if (await r.paysPaidNowDay(id)) {
        throw rule("This payment settles a day that was paid when it was entered. Cancel that day instead");
      }
      await new ExpensesRepository(client).reversePayment(id, todayInIndia());
    });
    return this.payment(id);
  }

  /** The user's own split: every day must be one the worker is still owed for, none beyond what is owed, total = amount. */
  private chosen(
    allocations: { expenseId: string; amount: string }[],
    open: { expenseId: string; number: string; unpaid: string }[],
    amount: bigint,
  ) {
    const seen = new Set<string>();
    let sum = 0n;
    for (const [index, line] of allocations.entries()) {
      const day = open.find((candidate) => candidate.expenseId === line.expenseId);
      if (!day) throw invalid(`allocations.${index}.expenseId`, "is not a day this worker is still owed for");
      if (seen.has(line.expenseId)) throw invalid(`allocations.${index}.expenseId`, "appears twice");
      seen.add(line.expenseId);
      if (cents(line.amount) > cents(day.unpaid)) {
        throw rule(`Day ${day.number} has only ${rupees(cents(day.unpaid))} left to pay for this worker`);
      }
      sum += cents(line.amount);
    }
    if (sum !== amount) {
      throw rule(`The days add up to ${rupees(sum)} but the payment is ${rupees(amount)}. Every rupee must be allocated`);
    }
    return allocations;
  }

  /** The app's suggestion, used when no split is given: the oldest days first, the last one part paid if needed. */
  private oldestFirst(open: { expenseId: string; unpaid: string }[], amount: bigint) {
    const lines: { expenseId: string; amount: string }[] = [];
    let left = amount;
    for (const day of open) {
      if (left <= 0n) break;
      // biome-ignore lint/complexity/useMathMinMax: Math.min does not take bigint
      const part = cents(day.unpaid) < left ? cents(day.unpaid) : left;
      lines.push({ expenseId: day.expenseId, amount: fromCents(part) });
      left -= part;
    }
    return lines;
  }
}
