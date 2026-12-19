// Accounts follow docs/financial_logic.md 3.4 to 3.6 and 5: money in, transfers and balance adjustments are posted with
// their ledger entries in one transaction; a mistake is cancelled (reversed), never edited or deleted. The database
// refuses any balance below zero, any date before the account opened or after today, and any locked change.
import { runIdempotent } from "../database/idempotency.js";
import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { AccountsRepository } from "../repositories/accounts.repository.js";
import { todayInIndia } from "../utils/dates.js";
import type { Adjustment, CreateAccount, ListAccounts, MoneyIn, Transfer, TransactionsQuery, UpdateAccount } from "../validators/accounts.js";

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const rule = (message: string) => new AppError(422, "RULE_VIOLATION", message);
const duplicate = () => new AppError(409, "DUPLICATE", "An account with this name already exists");

type Client = ConstructorParameters<typeof AccountsRepository>[0];

export class AccountsService {
  constructor(private readonly repository = new AccountsRepository()) {}

  private write<T>(adminId: string, work: (repository: AccountsRepository) => Promise<T>) {
    return withTransaction((client) => work(new AccountsRepository(client)), { adminId });
  }

  /** A money write: one key per user action, stored in the same transaction as the write. */
  private money<T>(adminId: string, key: string, operation: string, payload: unknown, work: (client: NonNullable<Client>) => Promise<T>) {
    return withTransaction(
      async (client) => {
        const { result } = await runIdempotent(client, { adminId, key, operation, payload }, () => work(client));
        return result;
      },
      { adminId },
    );
  }

  async list({ status, search }: ListAccounts) {
    const [items, totals] = await Promise.all([this.repository.list(status, search), this.repository.totals()]);
    return { items, meta: { total: items.length, balance: totals?.total ?? "0.00", activeBalance: totals?.active ?? "0.00" } };
  }

  async detail(id: string) {
    const account = await this.repository.find(id);
    if (!account) throw notFound("The account");
    return account;
  }

  async create(adminId: string, input: CreateAccount) {
    const id = await this.write(adminId, async (repository) => {
      await repository.lockNames();
      if (await repository.nameTaken(input.name, null)) throw duplicate();
      return repository.insert(input);
    });
    return this.detail(id);
  }

  async update(adminId: string, id: string, input: UpdateAccount) {
    await this.write(adminId, async (repository) => {
      await repository.lockNames();
      if (!(await repository.find(id, true))) throw notFound("The account");
      if (input.name && (await repository.nameTaken(input.name, id))) throw duplicate();
      await repository.update(id, input);
    });
    return this.detail(id);
  }

  private async activeAccounts(repository: AccountsRepository, ids: string[]) {
    const found = await repository.lockMany([...new Set(ids)]);
    if (found.length !== new Set(ids).size) throw notFound("The account");
    const closed = found.find((a) => !a.isActive);
    if (closed) throw rule(`Account "${closed.name}" is switched off. Switch it on first`);
  }

  async moneyIn(adminId: string, key: string, input: MoneyIn) {
    const id = await this.money(adminId, key, "account.money_in", input, async (client) => {
      const repository = new AccountsRepository(client);
      await this.activeAccounts(repository, [input.accountId]);
      return repository.move({
        number: await repository.nextNumber(),
        type: "money_in",
        from: null,
        to: input.accountId,
        amount: input.amount,
        date: input.date ?? todayInIndia(),
        source: input.source,
        description: input.notes ?? null,
      });
    });
    return this.movement(id);
  }

  async transfer(adminId: string, key: string, input: Transfer) {
    const id = await this.money(adminId, key, "account.transfer", input, async (client) => {
      const repository = new AccountsRepository(client);
      await this.activeAccounts(repository, [input.fromAccountId, input.toAccountId]);
      return repository.move({
        number: await repository.nextNumber(),
        type: "account_transfer",
        from: input.fromAccountId,
        to: input.toAccountId,
        amount: input.amount,
        date: input.date ?? todayInIndia(),
        description: input.notes ?? null,
      });
    });
    return this.movement(id);
  }

  async adjust(adminId: string, key: string, input: Adjustment) {
    const id = await this.money(adminId, key, "account.adjustment", input, async (client) => {
      const repository = new AccountsRepository(client);
      await this.activeAccounts(repository, [input.accountId]);
      const up = input.direction === "increase";
      return repository.move({
        number: await repository.nextNumber(),
        type: "balance_adjustment",
        from: up ? null : input.accountId,
        to: up ? input.accountId : null,
        amount: input.amount,
        date: input.date ?? todayInIndia(),
        description: input.reason,
      });
    });
    return this.movement(id);
  }

  /** Cancels money in, a transfer or an adjustment. Payments are cancelled with the bill or payment they belong to. */
  async cancel(adminId: string, key: string, id: string) {
    await this.money(adminId, key, "account.cancel", { id }, async (client) => {
      const repository = new AccountsRepository(client);
      const current = await repository.transaction(id, true);
      if (!current) throw notFound("The transaction");
      if (!["money_in", "account_transfer", "balance_adjustment"].includes(current.kind as string)) {
        throw rule("This is a payment. Cancel the payment, bill or labour day it belongs to instead");
      }
      if (current.status !== "posted") throw rule(`A ${current.status} transaction cannot be cancelled`);
      await repository.reverse(id, todayInIndia());
      return { id };
    });
    return this.movement(id);
  }

  async movement(id: string) {
    const { items } = await this.repository.transactions({ id, status: "all" }, 1, 0);
    if (!items[0]) throw notFound("The transaction");
    return items[0];
  }

  async transactions({ page, limit, ...filter }: TransactionsQuery) {
    const { items, total } = await this.repository.transactions(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total } };
  }
}
