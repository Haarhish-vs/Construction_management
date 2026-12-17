import { env } from "./env.js";

import { createClient } from "@supabase/supabase-js";

/** Server-side Supabase client. The key bypasses row level security, so it stays on the backend. */
export function getSupabaseClient() {
  return createClient(env.SUPABASE_URL, env.SUPABASE_SERVICE_ROLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
