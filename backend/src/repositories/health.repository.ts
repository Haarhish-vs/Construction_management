import { BaseRepository } from "./base.repository.js";

export class HealthRepository extends BaseRepository {
  async ping(): Promise<void> {
    await this.one("select 1");
  }
}
