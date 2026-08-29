import { fileURLToPath } from "node:url";

import { defineConfig } from "vitest/config";

const repositoryRoot = fileURLToPath(new URL("../../../", import.meta.url));
const configRoot = fileURLToPath(new URL("./", import.meta.url));

export default defineConfig({
  root: repositoryRoot,
  resolve: {
    alias: {
      "@": fileURLToPath(new URL("../../../src/", import.meta.url)),
    },
  },
  test: {
    projects: [
      `${configRoot}vitest.unit.config.ts`,
      `${configRoot}vitest.integration.config.ts`,
      `${configRoot}vitest.contract.config.ts`,
    ],
    passWithNoTests: false,
    reporters: process.env.CI ? ["default", "junit"] : ["default"],
    outputFile: process.env.CI
      ? {
          junit:
            process.env.VITEST_JUNIT_OUTPUT_FILE ??
            `${process.env.IPXEASE_TEST_REPORT_DIR ?? "/tmp/ipxease-quality"}/vitest/junit.xml`,
        }
      : undefined,
  },
});
