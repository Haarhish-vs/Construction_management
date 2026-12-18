// Supplier payments follow docs/financial_logic.md 3.3 and 3.6: a payment pays a supplier's posted bills in full
// (every rupee allocated), never more than is owed, from one active account that cannot go below zero.
import { runIdempotent } from "../database/idempotency.js";
import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { ExpensesRepository } from "../repositories/expenses.repository.js";
import { PaymentsRepository } from "../repositories/payments.repository.js";
import { todayInIndia } from "../utils/dates.js";
import type { CreatePayment, ListPayments } from "../validators/suppliers.js";
import { cents, fromCents, methodFor } from "./expenses.service.js";

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const invalid = (field: string, message: string) =>
  new AppError(400, "VALIDATION_ERROR", "The request is not valid", [{ field: `body.${field}`, message }]);
const rule = (message: string) => new AppError(422, "RULE_VIOLATION", message);

const rupees = (value: bigint) => `₹${fromCents(value)}`;

export class PaymentsService {
  constructor(private readonly repository = new PaymentsRepository()) {}

  private write<T>(adminId: string, key: string, operation: string, payload: unknown, work: (client: ConstructorParameters<typeof PaymentsRepository>[0]) => Promise<T>) {
    return withTransaction(
      async (client) => {
        const { result } = await runIdempotent(client, { adminId, key, operation, payload }, () => work(client));
        return result;
      },
      { adminId },
    );
  }

  async list({ page, limit, ...filter }: ListPayments) {
    const { items, total, amount } = await this.repository.list({ page, limit, ...filter }, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, amount } };
  }

  async detail(id: string) {
    const payment = await this.repository.detail(id);
    if (!payment) throw notFound("The payment");
    return payment;
  }

  async create(adminId: string, key: string, input: CreatePayment) {
    const id = await this.write(adminId, key, "supplier_payment", input, async (client) => {
      const repository = new PaymentsRepository(client);
      const supplier = await repository.supplier(input.supplierId);
      if (!supplier?.isSupplier) throw invalid("supplierId", "is not a supplier");
      const account = await repository.account(input.accountId);
      if (!account) throw invalid("accountId", "is not an account");
      if (!account.active) throw rule(`The account "${account.name}" is switched off`);
      const method = methodFor(account.type, input.paymentMethod);
      const date = input.paymentDate ?? todayInIndia();

      // One payment to a supplier at a time: the second one sees what the first has paid.
      await repository.lockSupplier(input.supplierId);
      const bills = await repository.openBills(input.supplierId);
      const owed = bills.reduce((sum, bill) => sum + cents(bill.balance), 0n);
      const amount = cents(input.amount);
      if (amount > owed) {
        throw rule(
          owed === 0n
            ? `${supplier.name} has no unpaid bills. Advances to suppliers are not supported`
            : `${supplier.name} is owed ${rupees(owed)}. A payment cannot be more than that`,
        );
      }

      const lines = input.allocations
        ? this.chosen(input.allocations, bills, amount)
        : this.oldestFirst(bills, amount);
      for (const line of lines) {
        const bill = bills.find((candidate) => candidate.id === line.expenseId);
        if (bill && bill.date > date) {
          throw rule(`The payment is dated before bill ${bill.number} (${bill.date}), which it pays`);
        }
      }

      const numbers = new ExpensesRepository(client);
      const description = `Payment to ${supplier.name}`;
      return repository.insertPayment({
        paymentNumber: await numbers.nextNumber("PAY"),
        transactionNumber: await numbers.nextNumber("TXN"),
        supplierId: input.supplierId,
        accountId: input.accountId,
        date,
        amount: input.amount,
        method,
        reference: input.referenceNumber ?? null,
        notes: input.notes ?? null,
        allocations: lines,
        description,
      });
    });
    return this.detail(id);
  }

  /** The user's own split: every bill must be this supplier's and open, none paid beyond its balance, total = amount. */
  private chosen(
    allocations: { expenseId: string; amount: string }[],
    bills: { id: string; number: string; balance: string }[],
    amount: bigint,
  ) {
    const seen = new Set<string>();
    let sum = 0n;
    for (const [index, line] of allocations.entries()) {
      const bill = bills.find((candidate) => candidate.id === line.expenseId);
      if (!bill) throw invalid(`allocations.${index}.expenseId`, "is not an unpaid bill of this supplier");
      if (seen.has(line.expenseId)) throw invalid(`allocations.${index}.expenseId`, "appears twice");
      seen.add(line.expenseId);
      if (cents(line.amount) > cents(bill.balance)) {
        throw rule(`Bill ${bill.number} has only ${rupees(cents(bill.balance))} left to pay`);
      }
      sum += cents(line.amount);
    }
    if (sum !== amount) {
      throw rule(`The bills add up to ${rupees(sum)} but the payment is ${rupees(amount)}. Every rupee must be allocated`);
    }
    return allocations;
  }

  /** The app's suggestion, used when no split is given: the oldest bills first, the last one part paid if needed. */
  private oldestFirst(bills: { id: string; balance: string }[], amount: bigint) {
    const lines: { expenseId: string; amount: string }[] = [];
    let left = amount;
    for (const bill of bills) {
      if (left <= 0n) break;
      // biome-ignore lint/complexity/useMathMinMax: Math.min does not take bigint
      const part = cents(bill.balance) < left ? cents(bill.balance) : left;
      lines.push({ expenseId: bill.id, amount: fromCents(part) });
      left -= part;
    }
    return lines;
  }

  /** The whole payment is cancelled, with every allocation; its bills become unpaid again. */
  async cancel(adminId: string, key: string, id: string) {
    await this.write(adminId, key, "supplier_payment_cancel", { id }, async (client) => {
      const repository = new PaymentsRepository(client);
      const head = await repository.head(id, true);
      if (!head) throw notFound("The payment");
      if (head.status !== "posted") throw rule("This payment is already cancelled");
      if (await repository.paysPaidNowBill(id)) {
        throw rule("This payment settles a bill that was paid when it was entered. Cancel that bill instead");
      }
      await new ExpensesRepository(client).reversePayment(id, todayInIndia());
    });
    return this.detail(id);
  }
}
