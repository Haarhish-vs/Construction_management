// Schedules (public.schedules) and the supplier due-date reminders that already exist (public.scheduled_payments),
// read together as one feed. Nothing here touches a payment: a reminder only says that money is expected.
import { BaseRepository } from "./base.repository.js";
import { like, type Row } from "./plots.repository.js";

const FEED = `
  select 'schedule'::text as source, s.id, s.kind, s.title, s.description, s.plot_id as "plotId",
    p.plot_name as "plotName", s.due_date::text as "dueDate", to_char(s.due_time, 'HH24:MI') as "dueTime",
    s.priority, s.status, s.recurrence, s.recurrence_until::text as "recurrenceUntil",
    s.remind_before_minutes as "remindBeforeMinutes", s.last_completed_on::text as "lastCompletedOn",
    s.completed_at as "completedAt", s.cancelled_at as "cancelledAt", null::text as amount,
    null::uuid as "supplierId", null::text as "supplierName", false as auto,
    s.created_at as "createdAt", s.updated_at as "updatedAt"
  from public.schedules s left join public.plots p on p.id = s.plot_id
  union all
  select 'supplier', r.id, 'supplier_due', 'Pay ' || pa.party_name, r.description, null, null,
    r.due_date::text, null, 'normal',
    case r.status when 'paid' then 'completed' when 'cancelled' then 'cancelled' else 'pending' end,
    'none', null, 0, null, r.auto_completed_at, case when r.status = 'cancelled' then r.updated_at end,
    r.amount::text, r.party_id, pa.party_name, r.auto_completed_at is not null, r.created_at, r.updated_at
  from public.scheduled_payments r join public.parties pa on pa.id = r.party_id`;

// Overdue: still pending and the date has passed, or it is today with a time that has passed (all-day ones are not
// overdue until the day is over).
const overdue = (today: string, time: string) => `f.status = 'pending' and (f."dueDate"::date < ${today}::date
  or (f."dueDate"::date = ${today}::date and f."dueTime" is not null and f."dueTime" < ${time}))`;
const OVERDUE = overdue("$8", "$9");

const VIEW = {
  upcoming: `f.status = 'pending' and not (${OVERDUE})`,
  overdue: OVERDUE,
  completed: `f.status = 'completed'`,
  cancelled: `f.status = 'cancelled'`,
  all: "true",
} as const;

export interface ScheduleFilter {
  view: keyof typeof VIEW;
  kind?: string;
  plotId?: string;
  priority?: string;
  from?: string;
  to?: string;
  search?: string;
}

const where = (view: keyof typeof VIEW) => `where ($1::text is null or f.kind = $1)
  and ($2::text is null or ($2 = 'general' and f."plotId" is null) or f."plotId"::text = $2)
  and ($3::text is null or f.priority = $3)
  and ($4::date is null or f."dueDate"::date >= $4) and ($5::date is null or f."dueDate"::date <= $5)
  and ($6::text is null or concat_ws(' ', f.title, f.description, f."plotName", f."supplierName") ilike $6)
  and ($7::text = $7::text and $8::date is not null and $9::text is not null) and (${VIEW[view]})`;

export interface Now {
  today: string;
  time: string;
}

export interface ScheduleColumns {
  plotId?: string | null;
  kind?: string;
  title?: string;
  description?: string | null;
  dueDate?: string;
  dueTime?: string | null;
  priority?: string;
  recurrence?: string;
  recurrenceUntil?: string | null;
  recurrenceDay?: number | null;
  remindBeforeMinutes?: number;
}

const COLUMNS = {
  plotId: "plot_id",
  kind: "kind",
  title: "title",
  description: "description",
  dueDate: "due_date",
  dueTime: "due_time",
  priority: "priority",
  recurrence: "recurrence",
  recurrenceUntil: "recurrence_until",
  recurrenceDay: "recurrence_day",
  remindBeforeMinutes: "remind_before_minutes",
} as const;

export class SchedulesRepository extends BaseRepository {
  async list(f: ScheduleFilter, now: Now, limit: number, offset: number) {
    const filter = [f.kind ?? null, f.plotId ?? null, f.priority ?? null, f.from ?? null, f.to ?? null, like(f.search), f.view, now.today, now.time];
    const order =
      f.view === "completed" || f.view === "cancelled"
        ? `coalesce(f."completedAt", f."cancelledAt", f."updatedAt") desc, f.id`
        : `f."dueDate", coalesce(f."dueTime", '24:00'), case f.priority when 'high' then 0 when 'normal' then 1 else 2 end, f.title, f.id`;
    const items = await this.many<Row>(
      `select f.* from (${FEED}) f ${where(f.view)} order by ${order} limit $10 offset $11`,
      [...filter, limit, offset],
    );
    const count = await this.one<{ total: number }>(
      `select count(*)::int as total from (${FEED}) f ${where(f.view)}`,
      filter,
    );
    return { items, total: count?.total ?? 0 };
  }

  /** Counts for the header of the schedules screen. */
  async summary(now: Now, weekEnd: string) {
    const late = overdue("$1", "$2");
    return this.one<Row>(
      `select
         count(*) filter (where ${late})::int as overdue,
         count(*) filter (where f.status = 'pending' and f."dueDate"::date = $1::date and not (${late}))::int as "dueToday",
         count(*) filter (where f.status = 'pending' and not (${late}) and f."dueDate"::date <= $3::date)::int as "thisWeek",
         count(*) filter (where f.status = 'pending' and not (${late}))::int as upcoming,
         count(*) filter (where f.status = 'completed')::int as completed,
         count(*) filter (where f.status = 'pending' and f.priority = 'high')::int as "highPriority"
       from (${FEED}) f`,
      [now.today, now.time, weekEnd],
    );
  }

  /** Every active schedule that can fall in a range: each repeating one is expanded by the service. */
  occurrenceRows(from: string, to: string, plotId: string | undefined) {
    return this.many<Row>(
      `select f.* from (${FEED}) f
       where f.status <> 'cancelled' and ($3::text is null or ($3 = 'general' and f."plotId" is null) or f."plotId"::text = $3)
         and ((f.recurrence = 'none' and f."dueDate"::date between $1::date and $2::date)
           or (f.recurrence <> 'none' and f.status = 'pending' and f."dueDate"::date <= $2::date
               and (f."recurrenceUntil" is null or f."recurrenceUntil"::date >= $1::date)))
       order by f."dueDate", f.id`,
      [from, to, plotId ?? null],
    );
  }

  find(id: string) {
    return this.one<Row>(`select f.* from (${FEED}) f where f.id = $1`, [id]);
  }

  /** The raw schedule row, locked, with the columns the service needs for its own rules. */
  lockSchedule(id: string) {
    return this.one<Row>(
      `select id, plot_id as "plotId", kind, title, due_date::text as "dueDate", to_char(due_time, 'HH24:MI') as "dueTime",
         status, recurrence, recurrence_until::text as "recurrenceUntil", recurrence_day as "recurrenceDay"
       from public.schedules where id = $1 for update`,
      [id],
    );
  }

  lockReminder(id: string) {
    return this.one<Row>(
      `select id, party_id as "partyId", amount::text as amount, due_date::text as "dueDate", status
       from public.scheduled_payments where id = $1 for update`,
      [id],
    );
  }

  /** Stops two requests from adding the same schedule or reminder at once. */
  async lockCreates() {
    await this.db.query("select pg_advisory_xact_lock(hashtext('schedules.create'))");
  }

  plot(id: string) {
    return this.one<{ id: string; status: string }>("select id, status from public.plots where id = $1", [id]);
  }

  supplier(id: string) {
    return this.one<{ id: string; name: string }>(
      `select pa.id, pa.party_name as name from public.parties pa
       where pa.id = $1 and exists (select 1 from public.party_role_assignments r
                                    where r.party_id = pa.id and r.role in ('supplier', 'contractor'))`,
      [id],
    );
  }

  sameSchedule(f: { title: string; plotId: string | null; kind: string; dueDate: string; dueTime: string | null }, exceptId: string | null) {
    return this.one<{ id: string }>(
      `select id from public.schedules
       where status = 'pending' and lower(btrim(title)) = lower($1) and plot_id is not distinct from $2::uuid
         and kind = $3 and due_date = $4::date and to_char(due_time, 'HH24:MI') is not distinct from $5
         and ($6::uuid is null or id <> $6)`,
      [f.title.trim(), f.plotId, f.kind, f.dueDate, f.dueTime, exceptId],
    );
  }

  sameReminder(supplierId: string, amount: string, dueDate: string, exceptId: string | null) {
    return this.one<{ id: string }>(
      `select id from public.scheduled_payments
       where party_id = $1 and amount = $2::numeric and due_date = $3::date and status in ('pending', 'due')
         and ($4::uuid is null or id <> $4)`,
      [supplierId, amount, dueDate, exceptId],
    );
  }

  async insert(input: ScheduleColumns & { title: string; dueDate: string }) {
    const columns = Object.entries(COLUMNS).filter(([key]) => (input as unknown as Record<string, unknown>)[key] !== undefined);
    const row = await this.one<{ id: string }>(
      `insert into public.schedules (${columns.map(([, c]) => c).join(", ")})
       values (${columns.map((_, i) => `$${i + 1}`).join(", ")}) returning id`,
      columns.map(([key]) => (input as unknown as Record<string, unknown>)[key]),
    );
    return row?.id as string;
  }

  async update(id: string, input: ScheduleColumns) {
    const sets: string[] = [];
    const values: unknown[] = [id];
    for (const [key, column] of Object.entries(COLUMNS)) {
      const value = (input as unknown as Record<string, unknown>)[key];
      if (value === undefined) continue;
      values.push(value);
      sets.push(`${column} = $${values.length}`);
    }
    if (sets.length) await this.db.query(`update public.schedules set ${sets.join(", ")} where id = $1`, values);
  }

  /** A single occurrence is done: the series moves on (nextDate) or ends (nextDate null). */
  async finishOccurrence(id: string, doneOn: string, nextDate: string | null) {
    if (nextDate) {
      await this.db.query(
        "update public.schedules set last_completed_on = $2::date, due_date = $3::date where id = $1",
        [id, doneOn, nextDate],
      );
    } else {
      await this.db.query(
        "update public.schedules set last_completed_on = $2::date, status = 'completed', completed_at = now() where id = $1",
        [id, doneOn],
      );
    }
  }

  async cancelSchedule(id: string) {
    await this.db.query("update public.schedules set status = 'cancelled', cancelled_at = now() where id = $1", [id]);
  }

  async insertReminder(supplierId: string, amount: string, dueDate: string, description: string | null) {
    const row = await this.one<{ id: string }>(
      `insert into public.scheduled_payments (party_id, amount, due_date, description) values ($1, $2, $3, $4) returning id`,
      [supplierId, amount, dueDate, description],
    );
    return row?.id as string;
  }

  async updateReminder(id: string, input: { amount?: string; dueDate?: string; description?: string | null }) {
    const sets: string[] = [];
    const values: unknown[] = [id];
    for (const [key, column] of [["amount", "amount"], ["dueDate", "due_date"], ["description", "description"]] as const) {
      if (input[key] === undefined) continue;
      values.push(input[key]);
      sets.push(`${column} = $${values.length}`);
    }
    if (sets.length) await this.db.query(`update public.scheduled_payments set ${sets.join(", ")} where id = $1`, values);
  }

  async cancelReminder(id: string) {
    await this.db.query("update public.scheduled_payments set status = 'cancelled' where id = $1", [id]);
  }
}
