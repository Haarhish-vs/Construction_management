// Suppliers and contractors are parties with that role. They are never deleted; a supplier can be switched off.
import { randomUUID } from "node:crypto";

import { withTransaction } from "../database/transaction.js";
import { AppError } from "../errors/app-error.js";
import { SuppliersRepository } from "../repositories/suppliers.repository.js";
import type {
  CreateSupplier,
  ListSuppliers,
  SupplierBillsQuery,
  SupplierPaymentsQuery,
  UpdateSupplier,
} from "../validators/suppliers.js";

const notFound = () => new AppError(404, "NOT_FOUND", "The supplier was not found");
const duplicate = (name: string) =>
  new AppError(409, "DUPLICATE", `A supplier with this name or phone number already exists (${name})`);

const newSupplierCode = () => `SUP-${randomUUID().slice(0, 8).toUpperCase()}`;

export class SuppliersService {
  constructor(private readonly repository = new SuppliersRepository()) {}

  private write<T>(adminId: string, work: (repository: SuppliersRepository) => Promise<T>) {
    return withTransaction((client) => work(new SuppliersRepository(client)), { adminId });
  }

  async list({ page, limit, ...filter }: ListSuppliers) {
    const { items, total, due, owing } = await this.repository.list(filter, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, due, owing } };
  }

  async detail(id: string) {
    const supplier = await this.repository.find(id);
    if (!supplier) throw notFound();
    return supplier;
  }

  async create(adminId: string, input: CreateSupplier) {
    const id = await this.write(adminId, async (repository) => {
      await repository.lockIdentities();
      const same = await repository.similar(input.name, input.phone, null);
      if (same) throw duplicate(same.name);
      return repository.insert(newSupplierCode(), input);
    });
    return this.detail(id);
  }

  async update(adminId: string, id: string, input: UpdateSupplier) {
    await this.write(adminId, async (repository) => {
      await repository.lockIdentities();
      const current = (await repository.find(id)) as { name: string; phone: string | null } | undefined;
      if (!current) throw notFound();
      const name = input.name ?? current.name;
      const phone = input.phone === undefined ? current.phone : input.phone;
      // Only checked when it changes, so an older pair of records can still be edited.
      if ((name !== current.name || phone !== current.phone) && (await repository.similar(name, phone, id))) {
        throw duplicate(name);
      }
      await repository.update(id, input);
    });
    return this.detail(id);
  }

  async bills(id: string, { page, limit, ...filter }: SupplierBillsQuery) {
    await this.detail(id);
    const { items, total, amount, outstanding } = await this.repository.bills(id, { page, limit, ...filter }, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, amount, outstanding } };
  }

  async payments(id: string, { page, limit, ...filter }: SupplierPaymentsQuery) {
    await this.detail(id);
    const { items, total, amount } = await this.repository.payments(id, { page, limit, ...filter }, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total, amount } };
  }
}
