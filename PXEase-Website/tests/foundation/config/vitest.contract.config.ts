import { fileURLToPath } from "node:url";

import { defineProject } from "vitest/config";

// cspell:words unstub

const repositoryRoot = fileURLToPath(new URL("../../../", import.meta.url));

export default defineProject({
  root: repositoryRoot,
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
