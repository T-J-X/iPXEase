import { fileURLToPath } from "node:url";

import { defineConfig } from "vitest/config";

const repositoryRoot = fileURLToPath(new URL("../../../", import.meta.url));
const configRoot = fileURLToPath(new URL("./", import.meta.url));
const reportRoot = process.env.IPXEASE_TEST_REPORT_DIR ?? "/tmp/ipxease-quality";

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
