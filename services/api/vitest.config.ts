import { defineConfig } from 'vitest/config';

// Integration tests share one Postgres and compile the OpenAPI validator per app;
// under parallel load the first request can exceed vitest's 5 s default.
export default defineConfig({
  test: { testTimeout: 20000, hookTimeout: 30000 },
});
