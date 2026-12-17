// Loads backend/.env before anything else reads process.env. Import this module first.
import { config } from "dotenv";
import type { z } from "zod";

import { parseEnv, serverSchema } from "./env-schema.js";

// Tests supply their own variables, so they can never pick up the real database from .env.
if (process.env.NODE_ENV !== "test") {
  config({ path: new URL("../../.env", import.meta.url), quiet: true });
}

function load() {
  try {
    return parseEnv(serverSchema, process.env);
  } catch (error) {
    console.error((error as Error).message);
    process.exit(1);
  }
}

export type Env = z.output<typeof serverSchema>;
export const env: Env = load();
