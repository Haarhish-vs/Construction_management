// Plots, their owners, projects and stages. Spending follows docs/financial_logic.md 4.4.
// `plots.purchase_amount` is deliberately never read or written here (section 2).
import { BaseRepository } from "./base.repository.js";

export const money = (expression: string) => `(${expression})::numeric(20,2)::text`;

export const spent = `coalesce((select sum(e.total_amount) from public.expenses e
                         where e.plot_id = p.id and e.status = 'posted'), 0)`;

// The same average as the dashboard: stages that are not cancelled.
const progress = `(select round(avg(s.progress_percentage))::int from public.construction_schedules s
                   where s.plot_id = p.id and s.status <> 'cancelled')`;

const PLOT = `
  p.id, p.plot_name as name, p.location, p.status,
  jsonb_build_object('id', c.id, 'name', c.full_name, 'phone', c.phone) as owner,
  p.area_value::text as "areaValue", p.area_unit as "areaUnit",
  ${money("p.construction_budget")} as "constructionBudget",
  case when p.final_estimate is not null then ${money("p.final_estimate")} end as "finalEstimate",
  ${money(spent)} as spent,
  pr.id as "projectId", pr.status as "projectStatus",
  ${progress} as "progressPercent"
from public.plots p
join public.customers c on c.id = p.customer_id
left join public.construction_projects pr on pr.plot_id = p.id`;

const PROJECT = `
  pr.id, pr.plot_id as "plotId", p.plot_name as "plotName", pr.project_name as name, pr.description,
  pr.start_date as "startDate", pr.expected_completion_date as "expectedCompletionDate",
  pr.actual_completion_date as "actualCompletionDate", pr.status, pr.notes,
  ${progress} as "progressPercent"
from public.construction_projects pr
join public.plots p on p.id = pr.plot_id`;

const STAGE = `
  s.id, s.title, s.description, s.status, round(s.progress_percentage)::int as "progressPercent",
  s.planned_start_date as "plannedStartDate", s.planned_end_date as "plannedEndDate",
  s.actual_start_date as "actualStartDate", s.actual_end_date as "actualEndDate", s.notes
from public.construction_schedules s`;

/** A search term as a LIKE pattern that matches it literally. */
export const like = (term: string | undefined) => (term ? `%${term.replace(/[\\%_]/g, "\\$&")}%` : null);

export interface PlotFilter {
  search?: string;
  status?: string;
  project?: string;
}

const PLOT_WHERE = `
  where ($1::text is null or p.plot_name ilike $1 or p.plot_code ilike $1 or p.location ilike $1
         or c.full_name ilike $1 or c.phone ilike $1)
    and ($2::text is null or p.status = $2)
    and ($3::text is null
         or ($3 = 'none' and pr.id is null) or ($3 = 'any' and pr.id is not null) or pr.status = $3)`;

export type Row = Record<string, unknown>;

/** Column values by column name. Only names listed here are ever written. */
export type Columns = Record<string, unknown>;

const WRITABLE = {
  plots: [
    "customer_id",
    "plot_code",
    "plot_name",
    "location",
    "area_value",
    "area_unit",
    "construction_budget",
    "final_estimate",
    "status",
    "notes",
  ],
  construction_projects: [
    "plot_id",
    "project_name",
    "description",
    "start_date",
    "expected_completion_date",
    "actual_completion_date",
    "status",
    "notes",
  ],
  construction_schedules: [
    "plot_id",
    "title",
    "description",
    "status",
    "progress_percentage",
    "planned_start_date",
    "planned_end_date",
    "actual_start_date",
    "actual_end_date",
    "notes",
  ],
} as const;

export class PlotsRepository extends BaseRepository {
  async listPlots({ search, status, project }: PlotFilter, limit: number, offset: number) {
    const filter = [like(search), status ?? null, project ?? null];
    const items = await this.many<Row>(
      `select ${PLOT} ${PLOT_WHERE} order by lower(p.plot_name), p.id limit $4 offset $5`,
      [...filter, limit, offset],
    );
    const counts = await this.one<{ total: number; active: number }>(
      `select (select count(*)::int from public.plots p join public.customers c on c.id = p.customer_id
               left join public.construction_projects pr on pr.plot_id = p.id ${PLOT_WHERE}) as total,
              (select count(*)::int from public.plots where status = 'active') as active`,
      filter,
    );
    return { items, total: counts?.total ?? 0, active: counts?.active ?? 0 };
  }

  plot(id: string) {
    return this.one<Row>(
      `select p.notes, c.alternate_phone as "ownerAlternatePhone", ${PLOT} where p.id = $1`,
      [id],
    );
  }

  spendingByCategory(plotId: string) {
    return this.many<Row>(
      `with posted as (select id, total_amount from public.expenses where plot_id = $1 and status = 'posted'),
       amounts as (
         select i.category_id, i.line_total as amount from public.expense_items i join posted e on e.id = i.expense_id
         union all
         select l.category_id, e.total_amount from public.labour_entries l join posted e on e.id = l.expense_id)
       select c.id, c.name, ${money("sum(a.amount)")} as amount
       from amounts a join public.expense_categories c on c.id = a.category_id
       group by c.id having sum(a.amount) > 0 order by sum(a.amount) desc, c.name`,
      [plotId],
    );
  }

  /** Budget left and used, worked out here so the app never calculates them. Nothing when there is no budget. */
  budget(plotId: string) {
    return this.one<{ budgetLeft: string | null; budgetUsedPercent: number | null }>(
      `select case when p.construction_budget > 0 then ${money(`p.construction_budget - ${spent}`)} end as "budgetLeft",
              case when p.construction_budget > 0
                   then round(${spent} / p.construction_budget * 100)::int end as "budgetUsedPercent"
       from public.plots p where p.id = $1`,
      [plotId],
    );
  }

  /** Held until the transaction ends, so two requests cannot both find a name free. */
  async lockNames() {
    await this.many("select pg_advisory_xact_lock(hashtext('plots.name'))");
  }

  nameTaken(name: string, exceptId: string | null) {
    return this.one(
      `select 1 from public.plots
       where (lower(plot_name) = lower($1) or lower(plot_code) = lower($1)) and id is distinct from $2`,
      [name, exceptId],
    );
  }

  async findOwner(name: string, phone: string) {
    await this.many("select pg_advisory_xact_lock(hashtext('customers.identity'))");
    const row = await this.one<{ id: string }>(
      `select id from public.customers
       where lower(full_name) = lower($1) and regexp_replace(phone, '[\\s()-]', '', 'g') = $2
       order by created_at limit 1`,
      [name, phone],
    );
    return row?.id;
  }

  async restoreOwner(id: string) {
    await this.many("update public.customers set is_active = true where id = $1 and not is_active", [id]);
  }

  async addOwner(code: string, name: string, phone: string) {
    const row = await this.one<{ id: string }>(
      "insert into public.customers (customer_code, full_name, phone) values ($1, $2, $3) returning id",
      [code, name, phone],
    );
    return row?.id as string;
  }

  /** The plot's owner and how many plots that record owns. */
  currentOwner(plotId: string) {
    return this.one<{ id: string; name: string; phone: string; plots: number }>(
      `select c.id, c.full_name as name, c.phone,
              (select count(*)::int from public.plots x where x.customer_id = c.id) as plots
       from public.plots p join public.customers c on c.id = p.customer_id where p.id = $1 for update of p`,
      [plotId],
    );
  }

  async correctOwner(id: string, name: string, phone: string) {
    await this.many("update public.customers set full_name = $2, phone = $3 where id = $1", [id, name, phone]);
  }

  owners(search: string | undefined) {
    return this.many<Row>(
      `select c.id, c.full_name as name, c.phone, count(p.id)::int as plots
       from public.customers c left join public.plots p on p.customer_id = c.id
       where c.is_active and ($1::text is null or c.full_name ilike $1 or c.phone ilike $1)
       group by c.id order by lower(c.full_name), c.id limit 20`,
      [like(search)],
    );
  }

  async listProjects(filter: { search?: string; status?: string; plotId?: string }, limit: number, offset: number) {
    const where = `where ($1::text is null or pr.project_name ilike $1 or p.plot_name ilike $1)
                     and ($2::text is null or pr.status = $2) and ($3::uuid is null or pr.plot_id = $3)`;
    const values = [like(filter.search), filter.status ?? null, filter.plotId ?? null];
    const items = await this.many<Row>(
      `select ${PROJECT} ${where} order by lower(pr.project_name), pr.id limit $4 offset $5`,
      [...values, limit, offset],
    );
    const count = await this.one<{ total: number }>(
      `select count(*)::int as total from public.construction_projects pr
       join public.plots p on p.id = pr.plot_id ${where}`,
      values,
    );
    return { items, total: count?.total ?? 0 };
  }

  project(where: "id" | "plot_id", value: string) {
    return this.one<Row & { plotId: string }>(`select ${PROJECT} where pr.${where} = $1`, [value]);
  }

  plotStatus(id: string) {
    return this.one<{ status: string }>("select status from public.plots where id = $1 for update", [id]);
  }

  stages(plotId: string) {
    return this.many<Row>(
      `select ${STAGE} where s.plot_id = $1
       order by s.status = 'cancelled', s.planned_start_date nulls last, s.created_at, s.id`,
      [plotId],
    );
  }

  stage(plotId: string, stageId: string) {
    return this.one<Row>(`select ${STAGE} where s.plot_id = $1 and s.id = $2 for update`, [plotId, stageId]);
  }

  async insert(table: keyof typeof WRITABLE, values: Columns) {
    const columns = this.writable(table, values);
    const row = await this.one<{ id: string }>(
      `insert into public.${table} (${columns.join(", ")})
       values (${columns.map((_, i) => `$${i + 1}`).join(", ")}) returning id`,
      columns.map((column) => values[column]),
    );
    return row?.id as string;
  }

  async update(table: keyof typeof WRITABLE, id: string, values: Columns) {
    const columns = this.writable(table, values);
    if (!columns.length) return;
    await this.many(
      `update public.${table} set ${columns.map((column, i) => `${column} = $${i + 2}`).join(", ")} where id = $1`,
      [id, ...columns.map((column) => values[column])],
    );
  }

  /** The columns that have a value. Column names go into SQL text, so they must be on the list. */
  private writable(table: keyof typeof WRITABLE, values: Columns) {
    const allowed: readonly string[] = WRITABLE[table];
    return Object.keys(values).filter((column) => allowed.includes(column) && values[column] !== undefined);
  }
}
