// Accounts and the money moved between them. Every rule about balances and dates (never below zero on any day, nothing
// before the opening date or after today, locked opening balance) is enforced by the database; this only writes.
import { BaseRepository } from "./base.repository.js";
import { like, type Row } from "./plots.repository.js";

const money = (expression: string) => `(${expression})::numeric(20,2)::text`;

const ACCOUNT = `
  a.id, a.account_name as name, a.account_type as type, a.institution_name as "institutionName",
  a.account_reference as "accountReference", a.notes, a.is_active as "isActive",
  ${money("a.opening_balance")} as "openingBalance", a.opening_date::text as "openingDate",
  ${money("public.account_balance(a.id)")} as balance,
  exists (select 1 from public.account_ledger_entries l where l.account_id = a.id) as "hasEntries"
from public.financial_accounts a`;

const COLUMNS = {
  name: "account_name",
  type: "account_type",
  institutionName: "institution_name",
  accountReference: "account_reference",
  notes: "notes",
  openingBalance: "opening_balance",
  openingDate: "opening_date",
  isActive: "is_active",
} as const;

export class AccountsRepository extends BaseRepository {
  list(status: string, search: string | undefined) {
    return this.many<Row>(
      `select ${ACCOUNT}
       where ($1 = 'all' or a.is_active = ($1 = 'active')) and ($2::text is null or a.account_name ilike $2)
       order by a.is_active desc, a.account_name, a.id`,
      [status, like(search)],
    );
  }

  /** The balance across every account, active or not (4.1), and across the active ones. */
  async totals() {
    return this.one<{ total: string; active: string }>(
      `select ${money("coalesce(sum(public.account_balance(id)), 0)")} as total,
              ${money("coalesce(sum(public.account_balance(id)) filter (where is_active), 0)")} as active
       from public.financial_accounts`,
    );
  }

  find(id: string, lock = false) {
    return this.one<Row>(`select ${ACCOUNT} where a.id = $1 ${lock ? "for update of a" : ""}`, [id]);
  }

  /** Locks accounts in a fixed order, so two opposite transfers cannot wait on each other. */
  lockMany(ids: string[]) {
    return this.many<{ id: string; name: string; isActive: boolean }>(
      `select id, account_name as name, is_active as "isActive" from public.financial_accounts
       where id = any($1::uuid[]) order by id for update`,
      [ids],
    );
  }

  nameTaken(name: string, exceptId: string | null) {
    return this.one<{ id: string }>(
      "select id from public.financial_accounts where lower(account_name) = lower($1) and ($2::uuid is null or id <> $2)",
      [name.trim(), exceptId],
    );
  }

  async lockNames() {
    await this.db.query("select pg_advisory_xact_lock(hashtext('accounts.names'))");
  }

  async insert(input: { name: string; type: string; institutionName?: string | null; accountReference?: string | null; notes?: string | null; openingBalance: string; openingDate?: string }) {
    const row = await this.one<{ id: string }>(
      `insert into public.financial_accounts (account_name, account_type, institution_name, account_reference, notes, opening_balance, opening_date)
       values ($1, $2, $3, $4, $5, $6, coalesce($7::date, (now() at time zone 'Asia/Kolkata')::date)) returning id`,
      [input.name, input.type, input.institutionName ?? null, input.accountReference ?? null, input.notes ?? null, input.openingBalance, input.openingDate ?? null],
    );
    return row?.id as string;
  }

  async update(id: string, input: Record<string, unknown>) {
    const sets: string[] = [];
    const values: unknown[] = [id];
    for (const [key, column] of Object.entries(COLUMNS)) {
      if (input[key] === undefined) continue;
      values.push(input[key]);
      sets.push(`${column} = $${values.length}`);
    }
    if (sets.length) await this.db.query(`update public.financial_accounts set ${sets.join(", ")} where id = $1`, values);
  }

  /** One at a time, so two requests never take the same number. */
  async nextNumber() {
    await this.one("select pg_advisory_xact_lock(hashtext('number-TXN'))");
    const row = await this.one<{ next: string }>(
      `select (coalesce(max(substring(transaction_number from '[0-9]+$')::int), 0) + 1)::text as next
       from public.account_transactions where transaction_number like 'TXN-%'`,
    );
    return `TXN-${(row?.next ?? "1").padStart(6, "0")}`;
  }

  /** A posted movement and its ledger entries. `from` loses the amount, `to` gains it. */
  async move(input: {
    number: string;
    type: "money_in" | "account_transfer" | "balance_adjustment";
    from: string | null;
    to: string | null;
    amount: string;
    date: string;
    source?: string | null;
    description?: string | null;
  }) {
    const row = await this.one<{ id: string }>(
      `insert into public.account_transactions (transaction_number, transaction_type, source_account_id, destination_account_id,
         transaction_date, amount, status, posted_at, money_source, description)
       values ($1, $2, $3, $4, $5, $6, 'posted', now(), $7, $8) returning id`,
      [input.number, input.type, input.from, input.to, input.date, input.amount, input.source ?? null, input.description ?? null],
    );
    const id = row?.id as string;
    // Money out first, so a rule that looks at the order of entries sees the same thing the account statement shows.
    if (input.from) await this.entry(id, input.from, "credit", input.amount, input.date, input.description ?? null);
    if (input.to) await this.entry(id, input.to, "debit", input.amount, input.date, input.description ?? null);
    return id;
  }

  private entry(id: string, account: string, type: "debit" | "credit", amount: string, date: string, description: string | null) {
    return this.db.query(
      `insert into public.account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date, description)
       values ($1, $2, $3, $4, $5, $6)`,
      [id, account, type, amount, date, description],
    );
  }

  transaction(id: string, lock = false) {
    return this.one<Row>(
      `select t.id, t.transaction_number as number, t.transaction_type as kind, t.status, t.amount::text as amount,
              t.transaction_date::text as date
       from public.account_transactions t where t.id = $1 ${lock ? "for update of t" : ""}`,
      [id],
    );
  }

  /** Cancels: the status first, then the opposite entries, dated today or the original date if later (3.6). */
  async reverse(id: string, today: string) {
    await this.db.query("update public.account_transactions set status = 'reversed' where id = $1", [id]);
    await this.db.query(
      `insert into public.account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date, description)
       select transaction_id, account_id, case entry_type when 'debit' then 'credit' else 'debit' end, amount,
              greatest($2::date, entry_date), 'Cancelled'
       from public.account_ledger_entries where transaction_id = $1`,
      [id, today],
    );
  }

  /** Money in, transfers and adjustments, newest first, for one account or all. */
  async transactions(f: { id?: string; accountId?: string; kind?: string; status: string }, limit: number, offset: number) {
    const where = `where t.transaction_type in ('money_in', 'account_transfer', 'balance_adjustment')
      and ($1::uuid is null or t.source_account_id = $1 or t.destination_account_id = $1)
      and ($2::text is null or t.transaction_type = $2) and ($3 = 'all' or t.status = $3)
      and ($4::uuid is null or t.id = $4)`;
    const params = [f.accountId ?? null, f.kind ?? null, f.status, f.id ?? null];
    const items = await this.many<Row>(
      `select t.id, t.transaction_number as number, t.transaction_type as kind, t.status, ${money("t.amount")} as amount,
              t.transaction_date::text as date, t.money_source as source, t.description,
              s.account_name as "fromName", d.account_name as "toName", t.created_at as "createdAt"
       from public.account_transactions t
       left join public.financial_accounts s on s.id = t.source_account_id
       left join public.financial_accounts d on d.id = t.destination_account_id
       ${where} order by t.transaction_date desc, t.created_at desc, t.id limit $5 offset $6`,
      [...params, limit, offset],
    );
    const count = await this.one<{ total: number }>(
      `select count(*)::int as total from public.account_transactions t ${where}`,
      params,
    );
    return { items, total: count?.total ?? 0 };
  }
}
