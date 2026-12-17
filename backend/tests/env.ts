// Preloaded by every test run. Fixed dummy values: NODE_ENV=test also stops backend/.env being read.
Object.assign(process.env, {
  NODE_ENV: "test",
  TZ: "Asia/Kolkata",
  LOG_LEVEL: "silent",
  DATABASE_URL: `postgresql://postgres@127.0.0.1:${process.env.TEST_PG_PORT ?? "1"}/rd_test`,
  JWT_SECRET: "test-only-secret-that-is-not-used-anywhere",
});
