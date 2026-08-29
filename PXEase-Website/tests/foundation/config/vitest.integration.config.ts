import { fileURLToPath } from "node:url";

import { defineProject } from "vitest/config";

// cspell:words unstub

const repositoryRoot = fileURLToPath(new URL("../../../", import.meta.url));

export default defineProject({
  root: repositoryRoot,
  test: {
    name: "integration",
    environment: "node",
    include: [
      "tests/foundation/integration/**/*.test.ts",
      "tests/integration/**/*.test.ts",
      "src/**/*.integration.test.ts",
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
