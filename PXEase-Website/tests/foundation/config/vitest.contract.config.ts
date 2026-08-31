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
    name: "contract",
    environment: "node",
    include: [
      "tests/foundation/contract/**/*.test.ts",
      "tests/contract/**/*.test.ts",
      "src/**/*.contract.test.ts",
    ],
    setupFiles: ["tests/foundation/setup/deterministic.ts"],
    clearMocks: true,
    restoreMocks: true,
    unstubEnvs: true,
    unstubGlobals: true,
  },
});
