import type { DashboardRepository, DateRange } from "../repositories/dashboard.repository.js";
import { todayInIndia } from "../utils/dates.js";
import type { PeriodKey } from "../validators/dashboard.js";

export interface PeriodQuery {
  period: PeriodKey;
  from?: string;
  to?: string;
}

export interface Page {
  page: number;
  limit: number;
}

/** The dates a period covers (financial_logic.md 6.2). Named periods end today; the year starts on 1 April. */
export function periodRange({ period, from, to }: PeriodQuery, today: string): DateRange {
  const year = Number(today.slice(0, 4));
  switch (period) {
    case "all":
      return { from: null, to: null };
    case "today":
      return { from: today, to: today };
    case "month":
      return { from: `${today.slice(0, 7)}-01`, to: today };
    case "year":
      return { from: `${today.slice(5, 7) >= "04" ? year : year - 1}-04-01`, to: today };
    case "custom":
      return { from: from ?? null, to: to ?? null };
  }
}

export class DashboardService {
  constructor(
    private readonly repository: DashboardRepository,
    private readonly today: () => string = todayInIndia,
  ) {}

  async overview(query: PeriodQuery) {
    const today = this.today();
    const range = periodRange(query, today);
    return { today, period: { key: query.period, ...range }, ...(await this.repository.overview(range, today)) };
  }

  async transactions({ page, limit, ...query }: PeriodQuery & Page) {
    const range = periodRange(query, this.today());
    const { items, total } = await this.repository.transactions(range, limit, (page - 1) * limit);
    return { items, meta: { page, limit, total } };
  }

  async upcoming({ page, limit }: Page) {
    const today = this.today();
    const { items, total } = await this.repository.upcoming(limit, (page - 1) * limit);
    return { items: items.map((item) => ({ ...item, overdue: item.date < today })), meta: { page, limit, total } };
  }
}
