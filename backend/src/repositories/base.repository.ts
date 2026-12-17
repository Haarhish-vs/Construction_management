import type { QueryResultRow } from "pg";

import { pool } from "../config/database.js";
import type { Queryable } from "../database/transaction.js";

/**
 * SQL lives only in repositories, always with $n parameters. Pass a transaction's client to make
 * the repository's statements part of that transaction.
 */
export abstract class BaseRepository {
  constructor(protected readonly db: Queryable = pool) {}

  protected async many<T extends QueryResultRow>(sql: string, parameters: unknown[] = []): Promise<T[]> {
    return (await this.db.query<T>(sql, parameters)).rows;
  }

  protected async one<T extends QueryResultRow>(sql: string, parameters: unknown[] = []): Promise<T | undefined> {
    return (await this.many<T>(sql, parameters))[0];
  }
}
