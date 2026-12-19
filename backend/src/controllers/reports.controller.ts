import type { RequestHandler } from "express";

import type { ReportsService } from "../services/reports.service.js";
import { sendSuccess } from "../utils/response.js";

type Input = { params: { id: string }; query: never };
const input = (response: { locals: unknown }) => (response.locals as { input: Input }).input;

export const reportsController = (reports: ReportsService) => ({
  series: (async (_request, response) => {
    sendSuccess(response, await reports.series(input(response).query), 200);
  }) as RequestHandler,
  reconciliation: (async (_request, response) => {
    sendSuccess(response, await reports.reconciliation(input(response).query), 200);
  }) as RequestHandler,
  accounts: (async (_request, response) => {
    const result = await reports.accounts(input(response).query);
    sendSuccess(response, result, 200);
  }) as RequestHandler,
  statement: (async (_request, response) => {
    const { params, query } = input(response);
    const { items, meta, ...rest } = await reports.statement(params.id, query);
    sendSuccess(response, { ...rest, items }, 200, meta);
  }) as RequestHandler,
});
