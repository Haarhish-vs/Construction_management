import { AppError } from "../errors/app-error.js";
import { ReportsRepository } from "../repositories/reports.repository.js";
import { todayInIndia } from "../utils/dates.js";
import type { AccountsReportQuery, ReconciliationQuery, SeriesQuery, StatementQuery } from "../validators/reports.js";

const cents = (value: string) => BigInt(value.replace(".", ""));
const fromCents = (value: bigint) => {
  const sign = value < 0n ? "-" : "";
  const digits = (value < 0n ? -value : value).toString().padStart(3, "0");
  return `${sign}${digits.slice(0, -2)}.${digits.slice(-2)}`;
};

/** The period of an account report: this month up to today unless given. */
const period = (from: string | undefined, to: string | undefined) => {
  const today = todayInIndia();
  return { from: from ?? `${today.slice(0, 8)}01`, to: to ?? today };
};

/**
 * Reports that cross modules. The Reports screens take everything else from the endpoints that already own the
 * calculation (expenses summary, labour, suppliers, plots, schedules), so no rule exists twice.
 */
export class ReportsService {
  constructor(private readonly repository = new ReportsRepository()) {}

  async series({ by, plotId, from, to }: SeriesQuery) {
    const items = await this.repository.series(by, plotId, from, to);
    const total = items.reduce((sum, row) => sum + cents(row.amount as string), 0n);
    return {
      scope: { by, plotId: plotId ?? null, from: from ?? null, to: to ?? null },
      total: fromCents(total),
      count: items.reduce((sum, row) => sum + (row.count as number), 0),
      items,
    };
  }

  /**
   * Checks that the figures agree: overall expenses against plots plus the company, labour days against the wages written
   * on them, suppliers and wages against the bills and payments, and the account balances against the ledger.
   */
  async reconciliation({ from, to }: ReconciliationQuery) {
    const [spending, labour, suppliers, wages, balances] = await Promise.all([
      this.repository.spending(from, to),
      this.repository.labour(from, to),
      this.repository.suppliers(),
      this.repository.wages(),
      this.repository.balances(),
    ]);
    const plotTotal = spending.plots.reduce((sum, row) => sum + cents(row.amount), 0n);
    const overall = cents(spending.overall?.amount ?? "0.00");
    const general = cents(spending.general?.amount ?? "0.00");
    const accounted = plotTotal + general;
    const dayTotals = cents(labour?.dayTotals as string);
    const workerWages = cents(labour?.workerWages as string);
    const bookTotal = cents(balances?.total as string);
    const ledgerTotal = cents(balances?.fromLedger as string);
    return {
      scope: { from: from ?? null, to: to ?? null },
      expenses: {
        overall: spending.overall?.amount ?? "0.00",
        count: spending.overall?.count ?? 0,
        plots: fromCents(plotTotal),
        general: spending.general?.amount ?? "0.00",
        difference: fromCents(overall - accounted),
        byPlot: spending.plots,
      },
      labour: {
        days: labour?.days ?? 0,
        dayTotals: labour?.dayTotals,
        workerWages: labour?.workerWages,
        difference: fromCents(dayTotals - workerWages),
      },
      suppliers,
      wages,
      accounts: { total: balances?.total, fromLedger: balances?.fromLedger, difference: fromCents(bookTotal - ledgerTotal) },
      reconciled: overall === accounted && dayTotals === workerWages && bookTotal === ledgerTotal,
    };
  }

  /** Every account for a period, and the totals across them, which leave out transfers (4.1). */
  async accounts({ from, to }: AccountsReportQuery) {
    const range = period(from, to);
    const items = await this.repository.accounts(range.from, range.to);
    const sum = (key: string) => items.reduce((total, row) => total + cents(row[key] as string), 0n);
    const moneyIn = sum("moneyIn") - sum("transferIn");
    const moneyOut = sum("moneyOut") - sum("transferOut");
    return {
      scope: range,
      totals: {
        opening: fromCents(sum("opening")),
        moneyIn: fromCents(moneyIn),
        moneyOut: fromCents(moneyOut),
        adjustments: fromCents(sum("adjustments")),
        closing: fromCents(sum("closing")),
        balance: fromCents(sum("balance")),
      },
      items,
    };
  }

  async statement(id: string, { page, limit, from, to }: StatementQuery) {
    const account = await this.repository.account(id);
    if (!account) throw new AppError(404, "NOT_FOUND", "The account was not found");
    const range = period(from, to);
    const { items, total } = await this.repository.statement(id, range.from, range.to, limit, (page - 1) * limit);
    return { account, scope: range, items, meta: { page, limit, total } };
  }
}
