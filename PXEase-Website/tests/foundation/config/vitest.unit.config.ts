import { fileURLToPath } from "node:url";

import { defineProject } from "vitest/config";

// cspell:words unstub

const repositoryRoot = fileURLToPath(new URL("../../../", import.meta.url));

export default defineProject({
  root: repositoryRoot,
  test: {
    name: "unit",
    environment: "jsdom",
    include: [
      "tests/foundation/unit/**/*.test.{ts,tsx}",
      "tests/unit/**/*.test.{ts,tsx}",
      "src/**/*.unit.test.{ts,tsx}",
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
