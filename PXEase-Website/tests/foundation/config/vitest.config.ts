import { resolve } from "node:path";

import { defineConfig } from "vitest/config";

import contractProject from "./vitest.contract.config";
import integrationProject from "./vitest.integration.config";
import unitProject from "./vitest.unit.config";

const repositoryRoot = resolve(process.cwd());

export default defineConfig({
  root: repositoryRoot,
  resolve: {
    alias: {
      "@": resolve(repositoryRoot, "src"),
    },
  },
  test: {
    projects: [unitProject, integrationProject, contractProject],
    passWithNoTests: false,
    reporters: process.env.CI ? ["default", "junit"] : ["default"],
    ...(process.env.CI
      ? {
          outputFile: {
            junit:
              process.env.VITEST_JUNIT_OUTPUT_FILE ??
              `${process.env.IPXEASE_TEST_REPORT_DIR ?? "/tmp/ipxease-quality"}/vitest/junit.xml`,
          },
        }
      : {}),
  },
});
