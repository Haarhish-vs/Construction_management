// Sample records for the dashboard tests, written the way the feature modules will write them.
// Only ever run against a throwaway local database.
import type pg from "pg";

type Run = <T>(work: (client: pg.PoolClient) => Promise<T>) => Promise<T>;
type Side = "debit" | "credit";

/** Returns a function giving the date a number of days before `today`. */
export async function seedDashboard(run: Run, today: string) {
  const day = (ago: number) => new Date(Date.parse(`${today}T00:00:00Z`) - ago * 86_400_000).toISOString().slice(0, 10);
  let serial = 0;
  const next = (prefix: string) => `${prefix}-DASH-${++serial}`;

  await run(async (c) => {
    const id = async (sql: string, values: unknown[] = []) =>
      (await c.query(`${sql} returning id`, values)).rows[0].id as string;

    const customer = await id("insert into customers (customer_code, full_name, phone) values ('DASH-C','Kumar','9000000000')");
    const plot = (code: string, name: string, status: string) =>
      id("insert into plots (customer_id, plot_code, plot_name, status, construction_budget) values ($1,$2,$3,$4,500000)", [customer, code, name, status]);
    const plot7 = await plot("DASH-7", "Plot 7", "active");
    const plot5 = await plot("DASH-5", "Plot 5", "on_hold");
    const plot3 = await plot("DASH-3", "Plot 3", "completed");

    // A plot has one project.
    for (const [plotId, status] of [[plot7, "in_progress"], [plot5, "not_started"], [plot3, "cancelled"]]) {
      await c.query("insert into construction_projects (plot_id, project_name, status) values ($1,'House',$2)", [plotId, status]);
    }
    const stage = (title: string, status: string, percent: number, start: string | null, end: string | null) =>
      c.query(
        "insert into construction_schedules (plot_id, title, status, progress_percentage, planned_start_date, planned_end_date) values ($1,$2,$3,$4,$5,$6)",
        [plot7, title, status, percent, start, end],
      );
    await stage("Foundation", "in_progress", 60, day(20), day(2));
    await stage("Roof concrete", "pending", 0, day(-5), null);
    await stage("Site clearing", "completed", 100, day(60), day(50));
    await stage("Compound wall", "cancelled", 10, day(-1), null);

    const party = async (code: string, name: string, role: string) => {
      const party = await id("insert into parties (party_code, party_name) values ($1,$2)", [code, name]);
      await c.query("insert into party_role_assignments (party_id, role) values ($1,$2)", [party, role]);
      return party;
    };
    const murugan = await party("DASH-S1", "Sri Murugan Traders", "supplier");
    const cauvery = await party("DASH-S2", "Cauvery Cements", "supplier");
    const mason = await party("DASH-W1", "Murugan (mason)", "worker");
    const helper = await party("DASH-W2", "Anbu (helper)", "worker");
    const worker = (owner: string, code: string, wage: number) =>
      id("insert into labour_workers (party_id, worker_code, default_daily_wage, plot_id) values ($1,$2,$3,$4)", [owner, code, wage, plot7]);
    const masonWorker = await worker(mason, "DASH-LW1", 900);
    const helperWorker = await worker(helper, "DASH-LW2", 600);

    const category = async (type: string) =>
      (await c.query("select id from expense_categories where category_type = $1 limit 1", [type])).rows[0].id as string;
    const cement = await category("material");
    const labour = await category("labour");

    const account = (name: string, type: string, opening: number) =>
      id("insert into financial_accounts (account_name, account_type, opening_balance, opening_date) values ($1,$2,$3,$4)", [name, type, opening, day(100)]);
    const cash = await account("Cash in hand", "cash", 1000);
    const bank = await account("Business bank", "bank", 50000);

    const ledger = (transaction: string, accountId: string, side: Side, amount: number, on: string) =>
      c.query(
        "insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date) values ($1,$2,$3,$4,$5)",
        [transaction, accountId, side, amount, on],
      );
    const move = async (type: string, from: string | null, to: string | null, amount: number, on: string, source: string | null = null) => {
      const description = type === "balance_adjustment" ? "Counted cash" : null;
      const transaction = await id(
        "insert into account_transactions (transaction_number, transaction_type, source_account_id, destination_account_id, transaction_date, amount, status, posted_at, money_source, description) values ($1,$2,$3,$4,$5,$6,'posted',now(),$7,$8)",
        [next("TXN"), type, from, to, on, amount, source, description],
      );
      if (from) await ledger(transaction, from, "credit", amount, on);
      if (to) await ledger(transaction, to, "debit", amount, on);
      return transaction;
    };
    const reverse = async (transaction: string) => {
      await c.query("update account_transactions set status='reversed' where id=$1", [transaction]);
      await c.query(
        `insert into account_ledger_entries (transaction_id, account_id, entry_type, amount, entry_date)
         select transaction_id, account_id, case entry_type when 'debit' then 'credit' else 'debit' end, amount, $2
         from account_ledger_entries where transaction_id = $1`,
        [transaction, today],
      );
    };

    const draft = (amount: number, terms: string, supplier: string | null, on: string, plotId = plot7) =>
      id("insert into expenses (expense_number, plot_id, party_id, expense_date, total_amount, payment_terms) values ($1,$2,$3,$4,$5,$6)", [next("EXP"), plotId, supplier, on, amount, terms]);
    const line = (expense: string, amount: number, categoryId: string, text: string) =>
      c.query("insert into expense_items (expense_id, category_id, item_description, quantity, unit_price) values ($1,$2,$3,1,$4)", [expense, categoryId, text, amount]);
    const post = (expense: string) => c.query("update expenses set status='posted', posted_at=now() where id=$1", [expense]);
    const bill = async (amount: number, terms: string, supplier: string | null, on: string, text = "Cement 53 grade", categoryId = cement, plotId = plot7) => {
      const expense = await draft(amount, terms, supplier, on, plotId);
      await line(expense, amount, categoryId, text);
      await post(expense);
      return expense;
    };
    const labourDay = async (amount: number, terms: string, on: string, lines: [string, string, number][]) => {
      const expense = await draft(amount, terms, null, on);
      const entry = await id("insert into labour_entries (expense_id, category_id, entry_date) values ($1,$2,$3)", [expense, labour, on]);
      for (const [who, status, rate] of lines) {
        await c.query(
          "insert into labour_entry_workers (labour_entry_id, worker_id, attendance_status, daily_wage_snapshot) values ($1,$2,$3,$4)",
          [entry, who, status, rate],
        );
      }
      await post(expense);
      return expense;
    };
    const pay = async (kind: "supplier" | "wage" | "direct", owner: string | null, from: string, expense: string, amount: number, on = today) => {
      const payment = await id(
        "insert into payments (payment_number, party_id, account_id, payment_date, amount, payment_method, status, posted_at, payment_kind) values ($1,$2,$3,$4,$5,$6,'posted',now(),$7)",
        [next("PAY"), owner, from, on, amount, from === cash ? "cash" : "bank", kind],
      );
      await c.query("insert into payment_allocations (payment_id, expense_id, allocated_amount) values ($1,$2,$3)", [payment, expense, amount]);
      const type = { supplier: "supplier_payment", wage: "wage_payment", direct: "expense_payment" }[kind];
      const transaction = await id(
        "insert into account_transactions (transaction_number, transaction_type, payment_id, source_account_id, transaction_date, amount, status, posted_at) values ($1,$2,$3,$4,$5,$6,'posted',now())",
        [next("TXN"), type, payment, from, on, amount],
      );
      await ledger(transaction, from, "credit", amount, on);
      return { payment, transaction };
    };

    await move("money_in", null, bank, 20000, day(40), "Own funds");
    await move("money_in", null, cash, 5000, today, "Own funds");
    await move("account_transfer", bank, cash, 3000, today);
    await reverse(await move("money_in", null, cash, 999, today, "Entered by mistake"));
    await move("balance_adjustment", null, bank, 100, today);

    const a = await bill(1500, "paid_now", null, today);
    await pay("direct", null, cash, a, 1500);
    const b = await bill(10000, "pay_later", murugan, day(40));
    await pay("supplier", murugan, bank, b, 4000);
    const cancelled = await bill(2000, "pay_later", cauvery, today);
    await c.query("update expenses set status='reversed' where id=$1", [cancelled]);
    await bill(2500, "pay_later", cauvery, today, "Masonry contract", labour, plot5);
    const e = await labourDay(1200, "pay_later", today, [[masonWorker, "full_day", 900], [helperWorker, "half_day", 600]]);
    await pay("wage", mason, cash, e, 500);
    const f = await labourDay(600, "paid_now", day(3), [[helperWorker, "full_day", 600]]);
    await pay("wage", null, cash, f, 600, day(3));
    const g = await bill(800, "pay_later", murugan, day(3), "River sand");
    const undone = await pay("supplier", murugan, bank, g, 800);
    await c.query("update payments set status='reversed' where id=$1", [undone.payment]);
    await reverse(undone.transaction);
    await draft(7000, "pay_later", murugan, today);

    const remind = (amount: number, due: string, status: string) =>
      c.query("insert into scheduled_payments (party_id, amount, due_date, status) values ($1,$2,$3,$4)", [murugan, amount, due, status]);
    await remind(1000, day(1), "pending");
    await remind(2000, day(-2), "paid");
    await remind(3000, day(-3), "cancelled");
  });
  return day;
}
