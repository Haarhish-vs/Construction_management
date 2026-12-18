// Customers are identity, contact details and the plots they own. There is no customer money of any kind.
import { BaseRepository } from "./base.repository.js";
import { like, money, type Row, spent } from "./plots.repository.js";

const CUSTOMER = `
  c.id, c.full_name as name, c.phone, c.alternate_phone as "alternatePhone", c.email, c.address, c.notes,
  c.is_active as "isActive"
from public.customers c`;

const WHERE = `
  where ($1::text is null or c.full_name ilike $1 or c.email ilike $1 or c.phone ilike $1 or c.alternate_phone ilike $1
         or ($2::text is not null and (c.phone like $2 or c.alternate_phone like $2)))
    and ($3 = 'all' or c.is_active = ($3 = 'active'))`;

const COLUMNS: Record<string, string> = {
  name: "full_name",
  phone: "phone",
  alternatePhone: "alternate_phone",
  email: "email",
  address: "address",
  notes: "notes",
  isActive: "is_active",
};

export class CustomersRepository extends BaseRepository {
  async list({ search, status }: { search?: string; status: string }, limit: number, offset: number) {
    // A number typed with spaces or dashes still finds the stored digits.
    const digits = search && /^\+?[\d\s()-]{3,}$/.test(search) ? search.replace(/[\s()-]/g, "") : undefined;
    const filter = [like(search), like(digits), status];
    const items = await this.many<Row>(
      `select (select coalesce(jsonb_agg(jsonb_build_object('name', p.plot_name, 'location', p.location)
                                         order by lower(p.plot_name)), '[]')
               from public.plots p where p.customer_id = c.id) as plots, ${CUSTOMER} ${WHERE}
       order by lower(c.full_name), c.id limit $4 offset $5`,
      [...filter, limit, offset],
    );
    const count = await this.one<{ total: number }>(
      `select count(*)::int as total from public.customers c ${WHERE}`,
      filter,
    );
    return { items, total: count?.total ?? 0 };
  }

  customer(id: string, lock = false) {
    return this.one<Row & { name: string; phone: string; isActive: boolean }>(
      `select ${CUSTOMER} where c.id = $1 ${lock ? "for update" : ""}`,
      [id],
    );
  }

  plots(customerId: string) {
    return this.many<Row>(
      `select p.id, p.plot_name as name, p.location, p.status, ${money(spent)} as spent
       from public.plots p where p.customer_id = $1 order by lower(p.plot_name), p.id`,
      [customerId],
    );
  }

  /** Held until the transaction ends, so two requests cannot both find the same person missing. */
  async lockIdentities() {
    await this.many("select pg_advisory_xact_lock(hashtext('customers.identity'))");
  }

  /** The same name (in any case) with the same number is the same person. */
  sameIdentity(name: string, phone: string, exceptId: string | null) {
    return this.one(
      `select 1 from public.customers
       where lower(full_name) = lower($1) and regexp_replace(phone, '[\\s()-]', '', 'g') = $2
         and id is distinct from $3`,
      [name, phone, exceptId],
    );
  }

  async insert(code: string, values: Record<string, unknown>) {
    const fields = this.fields(values);
    const row = await this.one<{ id: string }>(
      `insert into public.customers (customer_code, ${fields.map(([column]) => column).join(", ")})
       values ($1, ${fields.map((_, i) => `$${i + 2}`).join(", ")}) returning id`,
      [code, ...fields.map(([, value]) => value)],
    );
    return row?.id as string;
  }

  async update(id: string, values: Record<string, unknown>) {
    const fields = this.fields(values);
    if (!fields.length) return;
    await this.many(
      `update public.customers set ${fields.map(([column], i) => `${column} = $${i + 2}`).join(", ")} where id = $1`,
      [id, ...fields.map(([, value]) => value)],
    );
  }

  plotOwner(plotId: string) {
    return this.one<{ customerId: string }>(
      `select customer_id as "customerId" from public.plots where id = $1 for update`,
      [plotId],
    );
  }

  async setOwner(plotId: string, customerId: string) {
    await this.many("update public.plots set customer_id = $2 where id = $1", [plotId, customerId]);
  }

  /** Column and value for each field given. Only the columns listed above are ever written. */
  private fields(values: Record<string, unknown>) {
    return Object.entries(values).flatMap(([key, value]) => {
      const column = COLUMNS[key];
      return column && value !== undefined ? [[column, value] as const] : [];
    });
  }
}
