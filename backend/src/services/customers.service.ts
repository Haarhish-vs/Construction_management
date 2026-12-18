import { randomUUID } from "node:crypto";

import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { CustomersRepository } from "../repositories/customers.repository.js";
import type { CreateCustomer, ListCustomers, UpdateCustomer } from "../validators/customers.js";

const notFound = (what: string) => new AppError(404, "NOT_FOUND", `${what} was not found`);
const duplicate = () => new AppError(409, "DUPLICATE", "A customer with this name and phone number already exists");
const invalid = (field: string, message: string) =>
  new AppError(400, "VALIDATION_ERROR", "The request is not valid", [{ field: `body.${field}`, message }]);

export const newCustomerCode = () => `CUS-${randomUUID().slice(0, 8).toUpperCase()}`;

export class CustomersService {
  constructor(private readonly repository = new CustomersRepository()) {}

  private write<T>(adminId: string, work: (repository: CustomersRepository) => Promise<T>) {
    return withTransaction((client) => work(new CustomersRepository(client)), { adminId });
  }

  async list({ page, limit, ...filter }: ListCustomers) {
    const { items, total } = await this.repository.list(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total } };
  }

  async customer(id: string) {
    const customer = await this.repository.customer(id);
    if (!customer) throw notFound("The customer");
    return { ...customer, plots: await this.repository.plots(id) };
  }

  async create(adminId: string, input: CreateCustomer) {
    const id = await this.write(adminId, async (repository) => {
      await repository.lockIdentities();
      if (await repository.sameIdentity(input.name, input.phone, null)) throw duplicate();
      return repository.insert(newCustomerCode(), input);
    });
    return this.customer(id);
  }

  async update(adminId: string, id: string, input: UpdateCustomer) {
    await this.write(adminId, async (repository) => {
      await repository.lockIdentities();
      const current = await repository.customer(id, true);
      if (!current) throw notFound("The customer");
      const name = input.name ?? current.name;
      const phone = input.phone ?? current.phone;
      // Only checked when it changes, so an older pair of records can still be edited.
      const renamed = name !== current.name || phone !== current.phone;
      if (renamed && (await repository.sameIdentity(name, phone, id))) throw duplicate();
      await repository.update(id, input);
    });
    return this.customer(id);
  }

  /** Makes this customer the plot's owner. A plot has exactly one, so it leaves the previous owner. */
  async linkPlot(adminId: string, id: string, plotId: string) {
    await this.write(adminId, async (repository) => {
      await this.receiving(repository, id);
      const plot = await repository.plotOwner(plotId);
      if (!plot) throw invalid("plotId", "is not a plot");
      if (plot.customerId === id) throw new AppError(409, "DUPLICATE", "This plot is already linked to the customer");
      await repository.setOwner(plotId, id);
    });
    return this.customer(id);
  }

  /** A plot cannot be left without an owner, so unlinking names who takes it over. */
  async unlinkPlot(adminId: string, id: string, plotId: string, newCustomerId: string) {
    if (newCustomerId === id) throw invalid("newCustomerId", "must be a different customer");
    await this.write(adminId, async (repository) => {
      if (!(await repository.customer(id))) throw notFound("The customer");
      const plot = await repository.plotOwner(plotId);
      if (plot?.customerId !== id) throw notFound("That plot on this customer");
      await this.receiving(repository, newCustomerId, "newCustomerId");
      await repository.setOwner(plotId, newCustomerId);
    });
    return this.customer(id);
  }

  /** The customer a plot is about to go to: must exist and not be archived. */
  private async receiving(repository: CustomersRepository, id: string, field?: string) {
    const customer = await repository.customer(id, true);
    if (!customer) throw field ? invalid(field, "is not a customer") : notFound("The customer");
    if (!customer.isActive) {
      throw new AppError(422, "RULE_VIOLATION", "An archived customer cannot be given a plot. Restore them first");
    }
  }
}
