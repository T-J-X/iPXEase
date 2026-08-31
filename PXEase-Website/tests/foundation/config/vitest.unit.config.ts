import { resolve } from "node:path";

import { configDefaults, defineProject } from "vitest/config";

// cspell:words unstub

const repositoryRoot = resolve(process.cwd());

export default defineProject({
  root: repositoryRoot,
  resolve: {
    alias: {
      "@": resolve(repositoryRoot, "src"),
      "node:test": resolve(repositoryRoot, "tests/foundation/setup/node-test-adapter.ts"),
    },
  },
  test: {
    name: "unit",
    environment: "jsdom",
    include: [
      "tests/foundation/unit/**/*.test.{ts,tsx}",
      "tests/unit/**/*.test.{ts,tsx}",
      "src/**/*.test.{ts,tsx}",
    ],
    exclude: [
      ...configDefaults.exclude,
      "src/**/*.integration.test.{ts,tsx}",
      "src/**/*.contract.test.{ts,tsx}",
    ],
    setupFiles: [
      "tests/foundation/setup/testing-library.ts",
      "tests/foundation/setup/deterministic.ts",
    ],
    clearMocks: true,
    restoreMocks: true,
    unstubEnvs: true,
    unstubGlobals: true,
  },
});
