// Expense categories and the materials under them. Rows are never deleted: bills point at them for good.
import { BaseRepository } from "./base.repository.js";
import { like, type Row } from "./plots.repository.js";

// How many bill lines (and labour days) use a category, so the screens can say it is in use.
const CATEGORY_USE = `
  (select count(*)::int from public.expense_items i where i.category_id = c.id)
  + (select count(*)::int from public.labour_entries l where l.category_id = c.id)`;

const CATEGORY = `
  c.id, c.name, c.category_type as type, c.is_active as "isActive", c.is_system as "isSystem",
  c.display_order as "displayOrder",
  (select count(*)::int from public.materials m where m.category_id = c.id) as "materialCount",
  (${CATEGORY_USE}) as "usedCount"
from public.expense_categories c`;

const MATERIAL = `
  m.id, m.material_name as name, m.category_id as "categoryId", c.name as "categoryName",
  c.is_active as "categoryActive", m.default_unit as unit, m.is_active as "isActive",
  (select count(*)::int from public.expense_items i where i.material_id = m.id) as "usedCount"
from public.materials m
join public.expense_categories c on c.id = m.category_id`;

const COLUMNS = {
  categories: { name: "name", type: "category_type", isActive: "is_active" },
  materials: {
    name: "material_name",
    categoryId: "category_id",
    unit: "default_unit",
    isActive: "is_active",
  },
} as const;

export interface CategoryFilter {
  search?: string;
  status: string;
  type?: string;
}
export interface MaterialFilter {
  search?: string;
  status: string;
  categoryId?: string;
}

export class CatalogRepository extends BaseRepository {
  async listCategories(f: CategoryFilter, limit: number, offset: number) {
    const where = `where ($1::text is null or c.name ilike $1)
      and ($2 = 'all' or c.is_active = ($2 = 'active')) and ($3::text is null or c.category_type = $3)`;
    const filter = [like(f.search), f.status, f.type ?? null];
    const items = await this.many<Row>(
      `select ${CATEGORY} ${where} order by c.display_order, lower(c.name), c.id limit $4 offset $5`,
      [...filter, limit, offset],
    );
    const count = await this.one<{ total: number }>(
      `select count(*)::int as total from public.expense_categories c ${where}`,
      filter,
    );
    return { items, total: count?.total ?? 0 };
  }

  category(id: string, lock = false) {
    return this.one<Row & { name: string; type: string; isActive: boolean; usedCount: number }>(
      `select ${CATEGORY} where c.id = $1 ${lock ? "for update of c" : ""}`,
      [id],
    );
  }

  /** Held until the transaction ends, so two requests cannot both find a name free. */
  async lockNames() {
    await this.many("select pg_advisory_xact_lock(hashtext('catalog.names'))");
  }

  categoryNameTaken(name: string, exceptId: string | null) {
    return this.one(
      "select 1 from public.expense_categories where lower(name) = lower($1) and id is distinct from $2",
      [name, exceptId],
    );
  }

  materialNameTaken(name: string, categoryId: string, exceptId: string | null) {
    return this.one(
      `select 1 from public.materials
       where lower(material_name) = lower($1) and category_id = $2 and id is distinct from $3`,
      [name, categoryId, exceptId],
    );
  }

  async listMaterials(f: MaterialFilter, limit: number, offset: number) {
    const where = `where ($1::text is null or m.material_name ilike $1 or c.name ilike $1)
      and ($2 = 'all' or m.is_active = ($2 = 'active')) and ($3::uuid is null or m.category_id = $3)`;
    const filter = [like(f.search), f.status, f.categoryId ?? null];
    const items = await this.many<Row>(
      `select ${MATERIAL} ${where} order by c.display_order, lower(c.name), lower(m.material_name), m.id
       limit $4 offset $5`,
      [...filter, limit, offset],
    );
    const count = await this.one<{ total: number }>(
      `select count(*)::int as total from public.materials m
       join public.expense_categories c on c.id = m.category_id ${where}`,
      filter,
    );
    return { items, total: count?.total ?? 0 };
  }

  material(id: string, lock = false) {
    return this.one<Row & { name: string; categoryId: string; isActive: boolean }>(
      `select ${MATERIAL} where m.id = $1 ${lock ? "for update of m" : ""}`,
      [id],
    );
  }

  /** The units in use on materials and bill lines. */
  async units() {
    const rows = await this.many<{ unit: string }>(
      `select unit from (select default_unit as unit from public.materials
                         union select unit from public.expense_items) u
       where unit is not null and unit <> '' order by lower(unit)`,
    );
    return rows.map((row) => row.unit);
  }

  async insertCategory(name: string, type: string) {
    const row = await this.one<{ id: string }>(
      `insert into public.expense_categories (name, category_type, display_order, is_system)
       values ($1, $2, coalesce((select max(display_order) from public.expense_categories), 0) + 1, false)
       returning id`,
      [name, type],
    );
    return row?.id as string;
  }

  async insertMaterial(name: string, categoryId: string, unit: string | null) {
    const row = await this.one<{ id: string }>(
      "insert into public.materials (material_name, category_id, default_unit) values ($1, $2, $3) returning id",
      [name, categoryId, unit],
    );
    return row?.id as string;
  }

  /** Writes the fields given. Column names come from the lists above, never from the request. */
  async update(table: keyof typeof COLUMNS, id: string, values: Record<string, unknown>) {
    const columns = COLUMNS[table] as Record<string, string>;
    const fields = Object.entries(values).flatMap(([key, value]) => {
      const column = columns[key];
      return column && value !== undefined ? [[column, value] as const] : [];
    });
    if (!fields.length) return;
    const name = table === "categories" ? "expense_categories" : "materials";
    await this.many(
      `update public.${name} set ${fields.map(([column], i) => `${column} = $${i + 2}`).join(", ")} where id = $1`,
      [id, ...fields.map(([, value]) => value)],
    );
  }
}
