import { resolve } from "node:path";

import { defineProject } from "vitest/config";

// cspell:words unstub

const repositoryRoot = resolve(process.cwd());

export default defineProject({
  root: repositoryRoot,
  resolve: {
    alias: {
      "@": resolve(repositoryRoot, "src"),
    },
  },
  test: {
    name: "integration",
    environment: "node",
    include: [
      "tests/foundation/integration/**/*.test.{ts,tsx}",
      "tests/integration/**/*.test.{ts,tsx}",
      "src/**/*.integration.test.{ts,tsx}",
    ],
    setupFiles: ["tests/foundation/setup/integration.ts"],
    fileParallelism: false,
    sequence: {
      concurrent: false,
    },
    hookTimeout: 20_000,
    testTimeout: 20_000,
    clearMocks: true,
    restoreMocks: true,
    unstubEnvs: true,
    unstubGlobals: true,
  },
});
