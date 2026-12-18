// The construction diary: `daily_notes`, one row per entry, always for a plot. Not financial, so an entry can be edited
// or deleted at any time.
import { BaseRepository } from "./base.repository.js";
import { like, type Row } from "./plots.repository.js";

const ENTRY = `
  d.id, d.plot_id as "plotId", p.plot_name as "plotName", p.status as "plotStatus", d.note_date::text as date,
  d.title, d.work_completed as "workCompleted", d.issues, d.next_day_plan as "nextDayPlan", d.notes,
  d.created_at as "createdAt", d.updated_at as "updatedAt"
from public.daily_notes d
join public.plots p on p.id = d.plot_id`;

const COLUMNS = {
  date: "note_date",
  title: "title",
  workCompleted: "work_completed",
  issues: "issues",
  nextDayPlan: "next_day_plan",
  notes: "notes",
} as const;

export interface DiaryFilter {
  plotId?: string;
  from?: string;
  to?: string;
  search?: string;
}

export class DiaryRepository extends BaseRepository {
  async list(f: DiaryFilter, limit: number, offset: number) {
    const where = `where ($1::uuid is null or d.plot_id = $1) and ($2::date is null or d.note_date >= $2)
      and ($3::date is null or d.note_date <= $3)
      and ($4::text is null or concat_ws(' ', d.title, d.work_completed, d.issues, d.next_day_plan, d.notes) ilike $4)`;
    const filter = [f.plotId ?? null, f.from ?? null, f.to ?? null, like(f.search)];
    const items = await this.many<Row>(
      `select ${ENTRY} ${where} order by d.note_date desc, d.created_at desc, d.id limit $5 offset $6`,
      [...filter, limit, offset],
    );
    const count = await this.one<{ total: number }>(
      `select count(*)::int as total from public.daily_notes d ${where}`,
      filter,
    );
    return { items, total: count?.total ?? 0 };
  }

  entry(id: string, lock = false) {
    return this.one<Row>(`select ${ENTRY} where d.id = $1 ${lock ? "for update of d" : ""}`, [id]);
  }

  plot(id: string) {
    return this.one<{ id: string; name: string; status: string }>(
      "select id, plot_name as name, status from public.plots where id = $1",
      [id],
    );
  }

  async insert(plotId: string, input: Record<string, unknown>) {
    const row = await this.one<{ id: string }>(
      `insert into public.daily_notes (plot_id, note_date, title, work_completed, issues, next_day_plan, notes)
       values ($1, $2, $3, $4, $5, $6, $7) returning id`,
      [
        plotId,
        input.date,
        input.title ?? null,
        input.workCompleted ?? null,
        input.issues ?? null,
        input.nextDayPlan ?? null,
        input.notes ?? null,
      ],
    );
    return row?.id as string;
  }

  /** Only the fields given are written; a null clears one. */
  async update(id: string, input: Record<string, unknown>) {
    const sets: string[] = [];
    const values: unknown[] = [id];
    for (const [key, column] of Object.entries(COLUMNS)) {
      if (input[key] === undefined) continue;
      values.push(input[key]);
      sets.push(`${column} = $${values.length}`);
    }
    if (sets.length) await this.db.query(`update public.daily_notes set ${sets.join(", ")} where id = $1`, values);
  }

  remove(id: string) {
    return this.db.query("delete from public.daily_notes where id = $1", [id]);
  }
}
