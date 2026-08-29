import { resolve } from "node:path";

import { defineConfig } from "vitest/config";

import contractProject from "./vitest.contract.config";
import integrationProject from "./vitest.integration.config";
import unitProject from "./vitest.unit.config";

const repositoryRoot = resolve(process.cwd());
const reportRoot = process.env.IPXEASE_TEST_REPORT_DIR ?? "/tmp/ipxease-quality";

export default defineConfig({
  root: repositoryRoot,
  resolve: {
    alias: {
      "@": resolve(repositoryRoot, "src"),
    },
  },
  test: {
    projects: [unitProject, integrationProject, contractProject],
    coverage: {
      provider: "v8",
      enabled: true,
      include: ["src/**/*.{ts,tsx}"],
      exclude: ["src/**/*.d.ts", "src/**/__fixtures__/**", "src/**/__mocks__/**"],
      reportsDirectory: `${reportRoot}/coverage`,
      reporter: ["text-summary", "json-summary", "lcov"],
      reportOnFailure: true,
      thresholds: {
        branches: 85,
        functions: 85,
        lines: 85,
        statements: 85,
      },
    },
    passWithNoTests: false,
  },
});
