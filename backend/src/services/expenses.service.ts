// Expenses follow docs/financial_logic.md: saved as a draft, then lines, then posted; paid now means a posted payment
// from one account in the same operation; a cancellation reverses it. Totals count posted records by expense date.
import { runIdempotent } from "../database/idempotency.js";
import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { ExpensesRepository, type PlotScope } from "../repositories/expenses.repository.js";
import { todayInIndia } from "../utils/dates.js";
import type {
  CreateExpense,
  ListExpenses,
  PostExpense,
  SummaryQuery,
  UpdateDraft,
  UpdatePosted,
} from "../validators/expenses.js";

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const invalid = (field: string, message: string) =>
  new AppError(400, "VALIDATION_ERROR", "The request is not valid", [{ field: `body.${field}`, message }]);
const rule = (message: string) => new AppError(422, "RULE_VIOLATION", message);

export const cents = (amount: string) => {
  const [whole = "0", fraction = ""] = amount.split(".");
  return BigInt(whole) * 100n + BigInt(fraction.padEnd(2, "0").slice(0, 2));
};
export const fromCents = (value: bigint) => {
  const text = (value < 0n ? -value : value).toString().padStart(3, "0");
  return `${value < 0n ? "-" : ""}${text.slice(0, -2)}.${text.slice(-2)}`;
};

type Draftable = Omit<CreateExpense, "action">;

/** Which payment method an account can pay with. A bank account may pay by bank transfer or cheque. */
export function methodFor(accountType: string, requested: string | null | undefined) {
  const allowed = { cash: ["cash"], upi: ["upi"], bank: ["bank", "cheque"], other: ["other"] }[accountType] ?? ["other"];
  if (requested && !allowed.includes(requested)) throw rule(`A ${accountType} account cannot pay by ${requested}`);
  return requested ?? allowed[0] ?? "other";
}

export class ExpensesService {
  constructor(private readonly repository = new ExpensesRepository()) {}

  private write<T>(adminId: string, key: string, operation: string, payload: unknown, work: (r: ExpensesRepository) => Promise<T>) {
    return withTransaction(
      async (client) => {
        const { result } = await runIdempotent(client, { adminId, key, operation, payload }, () => work(new ExpensesRepository(client)));
        return result;
      },
      { adminId },
    );
  }

  async list({ page, limit, ...filter }: ListExpenses) {
    const { items, total, amount } = await this.repository.list(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, amount } };
  }

  async detail(id: string) {
    const head = await this.repository.head(id);
    if (!head) throw notFound("The expense");
    const [items, payments] = await Promise.all([this.repository.items(id), this.repository.payments(id)]);
    const balance = fromCents(cents(head.total) - cents(head.paid));
    const paymentStatus =
      head.status !== "posted" ? null : cents(head.paid) === 0n ? "unpaid" : cents(head.paid) < cents(head.total) ? "part_paid" : "paid";
    return { ...head, balance, paymentStatus, items, payments };
  }

  /** Accounts to pay from and suppliers to name on a bill; plots and categories come from their own endpoints. */
  async options() {
    const [accounts, suppliers] = await Promise.all([this.repository.accounts(), this.repository.suppliers()]);
    return { accounts, suppliers };
  }

  async summary(query: SummaryQuery) {
    const scope: PlotScope = { plotId: query.plotId, from: query.from, to: query.to };
    const today = todayInIndia();
    const [periods, categories, materialRows, plots] = await Promise.all([
      this.repository.periods(scope, today, `${today.slice(0, 8)}01`),
      this.repository.byCategory(scope),
      this.repository.byMaterial(scope),
      query.plotId ? Promise.resolve(null) : this.repository.byPlot(scope),
    ]);

    // One row per material and unit comes back; quantities of different units are never added (4.4).
    const materials = new Map<string, { id: string; name: string; categoryName: string; amount: bigint; quantities: { unit: string | null; quantity: string }[] }>();
    for (const row of materialRows) {
      const entry = materials.get(row.id) ?? { id: row.id, name: row.name, categoryName: row.categoryName, amount: 0n, quantities: [] };
      entry.amount += cents(row.amount);
      entry.quantities.push({ unit: row.unit, quantity: row.quantity });
      materials.set(row.id, entry);
    }
    return {
      scope: { plotId: query.plotId ?? null, from: query.from ?? null, to: query.to ?? null },
      asOf: today,
      totals: {
        all: periods.all,
        today: periods.today,
        thisMonth: periods.month,
        range: periods.range,
        count: Number(periods.count),
      },
      byCategory: categories,
      byMaterial: [...materials.values()]
        .map((m) => ({ ...m, amount: fromCents(m.amount) }))
        .sort((a, b) => (cents(b.amount) > cents(a.amount) ? 1 : cents(b.amount) < cents(a.amount) ? -1 : a.name.localeCompare(b.name))),
      byPlot: plots,
    };
  }

  // ---- writes -------------------------------------------------------------------------------

  async create(adminId: string, key: string, input: CreateExpense) {
    const id = await this.write(adminId, key, "expense.create", input, async (r) => {
      const id = await this.saveDraft(r, null, input);
      if (input.action === "post") await this.postDraft(r, id, input);
      return id;
    });
    return this.detail(id);
  }

  /** A draft is replaced as a whole (and may be posted); a posted expense takes only its text fields. */
  async update(adminId: string, key: string, id: string, input: UpdateDraft | UpdatePosted) {
    await this.write(adminId, key, "expense.update", { id, ...input }, async (r) => {
      const head = await r.head(id, true);
      if (!head) throw notFound("The expense");
      if (head.status === "reversed") throw rule("A cancelled expense cannot be changed");
      if (head.status === "draft") {
        if (!("items" in input)) throw invalid("items", "A draft is saved with all its fields and items");
        await this.saveDraft(r, id, input);
        if (input.action === "post") await this.postDraft(r, id, input);
        return;
      }
      if ("items" in input) throw rule("A posted expense cannot be changed except its description, notes and invoice. Cancel it and enter it again");
      if (input.invoiceDate && input.invoiceDate > head.date) throw invalid("invoiceDate", "cannot be after the expense date");
      await r.editText(id, input);
    });
    return this.detail(id);
  }

  async post(adminId: string, key: string, id: string, input: PostExpense) {
    await this.write(adminId, key, "expense.post", { id, ...input }, (r) => this.postDraft(r, id, input));
    return this.detail(id);
  }

  async cancel(adminId: string, key: string, id: string) {
    await this.write(adminId, key, "expense.cancel", { id }, async (r) => {
      const head = await r.head(id, true);
      if (!head) throw notFound("The expense");
      if (head.status === "draft") throw rule("A draft has no effect. Delete it instead");
      if (head.status === "reversed") throw rule("This expense is already cancelled");
      const payments = await r.postedPayments(id);
      if (head.paymentTerms === "pay_later" && payments.length > 0) {
        throw rule("This expense has payments. Cancel them first");
      }
      for (const payment of payments) {
        if (payment.allocations > 1) throw rule("A payment of this expense also pays other expenses. Cancel that payment first");
        await r.reversePayment(payment.id, todayInIndia());
      }
      await r.markReversed(id);
    });
    return this.detail(id);
  }

  async discard(adminId: string, id: string) {
    await withTransaction(
      async (client) => {
        const r = new ExpensesRepository(client);
        const head = await r.head(id, true);
        if (!head) throw notFound("The expense");
        if (head.status !== "draft") throw rule("Only a draft can be deleted. Cancel a posted expense instead");
        await r.deleteDraft(id);
      },
      { adminId },
    );
    return { id, deleted: true };
  }

  // ---- steps shared by the writes --------------------------------------------------------------

  /** Checks every reference, then writes the expense as a draft with its items. Returns the expense id. */
  private async saveDraft(r: ExpensesRepository, id: string | null, input: Draftable) {
    if (input.plotId) {
      const plot = await r.plot(input.plotId);
      if (!plot) throw invalid("plotId", "The plot was not found");
      if (plot.status === "cancelled") throw rule("A cancelled plot cannot take new expenses");
    }
    if (input.partyId) await this.checkSupplier(r, input.partyId, "partyId");
    if (input.invoiceDate && input.invoiceDate > input.expenseDate) throw invalid("invoiceDate", "cannot be after the expense date");

    const items = [];
    for (const [n, item] of input.items.entries()) {
      const category = await r.category(item.categoryId);
      if (!category) throw invalid(`items.${n}.categoryId`, "The category was not found");
      if (!category.active) throw rule(`The category "${category.name}" is switched off`);
      const material = item.materialId ? await r.material(item.materialId) : null;
      if (item.materialId) {
        if (!material) throw invalid(`items.${n}.materialId`, "The material was not found");
        if (material.categoryId !== category.id) throw invalid(`items.${n}.materialId`, "The material is not in this category");
        if (!material.active) throw rule(`The material "${material.name}" is switched off`);
      }
      items.push({
        ...item,
        description: item.description || material?.name || category.name,
        unit: item.unit || material?.unit || null,
      });
    }

    const fields = {
      plotId: input.plotId,
      partyId: input.partyId ?? null,
      expenseDate: input.expenseDate,
      description: input.description,
      invoiceNumber: input.invoiceNumber ?? null,
      invoiceDate: input.invoiceDate ?? null,
      notes: input.notes ?? null,
      paymentTerms: input.paymentTerms,
    };
    let expenseId = id;
    if (expenseId) await r.updateDraft(expenseId, fields);
    else expenseId = await r.insertDraft(await r.nextNumber("EXP"), fields);
    await r.replaceItems(expenseId, items);
    return expenseId;
  }

  private async checkSupplier(r: ExpensesRepository, partyId: string, field: string) {
    const supplier = await r.supplier(partyId);
    if (!supplier) throw invalid(field, "The supplier was not found");
    if (!supplier.isSupplier) throw rule(`${supplier.name} is not a supplier or contractor`);
    if (!supplier.active) throw rule(`${supplier.name} is switched off`);
  }

  /** Posts a draft and, when it is paid now, pays it in full from the chosen account. */
  private async postDraft(r: ExpensesRepository, id: string, payment: PostExpense) {
    const head = await r.head(id, true);
    if (!head) throw notFound("The expense");
    if (head.status !== "draft") throw rule("This expense is already posted or cancelled");
    if (cents(head.total) <= 0n) throw rule("The amount must be more than zero");
    if (head.paymentTerms === "pay_later" && !head.partyId) {
      throw rule("Pay later needs a supplier. Choose a supplier, or pay now");
    }
    if (head.partyId) await this.checkSupplier(r, head.partyId, "partyId");

    let account = null;
    if (head.paymentTerms === "paid_now") {
      if (!payment.accountId) throw invalid("accountId", "Choose the account the money is paid from");
      account = await r.account(payment.accountId);
      if (!account) throw invalid("accountId", "The account was not found");
      if (!account.active) throw rule(`The account "${account.name}" is switched off`);
    }
    const method = account ? methodFor(account.type, payment.paymentMethod) : null;

    await r.markPosted(id);
    if (account && method) {
      await r.pay({
        paymentNumber: await r.nextNumber("PAY"),
        transactionNumber: await r.nextNumber("TXN"),
        partyId: head.partyId,
        accountId: account.id,
        date: head.date,
        amount: head.total,
        method,
        expenseId: id,
        description: `Paid for ${head.number}`,
      });
    }
  }
}
