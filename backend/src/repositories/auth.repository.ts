import { BaseRepository } from "./base.repository.js";

export interface AdminRecord {
  id: string;
  email: string;
  password_hash: string;
  is_active: boolean;
  last_login_at: Date | null;
}

export interface AuthStore {
  findByEmail(email: string): Promise<AdminRecord | undefined>;
  findById(id: string): Promise<AdminRecord | undefined>;
  recordLogin(id: string): Promise<void>;
  /** Refuses the token with this id from now on. `expiresAt` (epoch seconds) says when it can be forgotten. */
  revoke(tokenId: string, expiresAt: number): Promise<void>;
  isRevoked(tokenId: string): Promise<boolean>;
}

const COLUMNS = "id, email, password_hash, is_active, last_login_at";

// Signed-out tokens live in one app_settings row, {"<token id>": <expiry>}, so no schema change is needed.
const REVOKED = "auth.revoked_tokens";

export class AuthRepository extends BaseRepository implements AuthStore {
  findByEmail(email: string) {
    return this.one<AdminRecord>(`select ${COLUMNS} from public.admin_users where lower(email) = $1`, [email]);
  }

  findById(id: string) {
    return this.one<AdminRecord>(`select ${COLUMNS} from public.admin_users where id = $1`, [id]);
  }

  async recordLogin(id: string): Promise<void> {
    await this.one("update public.admin_users set last_login_at = now() where id = $1", [id]);
  }

  async revoke(tokenId: string, expiresAt: number): Promise<void> {
    // One statement, so two sign-outs cannot overwrite each other. Expired entries are dropped on the way.
    await this.one(
      `insert into public.app_settings as s (setting_key, setting_value, description)
       values ($1, jsonb_build_object($2::text, $3::bigint), 'Signed-out admin tokens, until they expire')
       on conflict (setting_key) do update set
         updated_at = now(),
         setting_value = coalesce(
           (select jsonb_object_agg(e.key, e.value) from jsonb_each(s.setting_value) as e
             where (e.value #>> '{}')::bigint > extract(epoch from now())),
           '{}'::jsonb
         ) || excluded.setting_value`,
      [REVOKED, tokenId, expiresAt],
    );
  }

  async isRevoked(tokenId: string): Promise<boolean> {
    const row = await this.one<{ revoked: boolean }>(
      "select setting_value ? $2 as revoked from public.app_settings where setting_key = $1",
      [REVOKED, tokenId],
    );
    return row?.revoked ?? false;
  }
}
