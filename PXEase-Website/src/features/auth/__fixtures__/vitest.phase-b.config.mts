// cspell:words unstub
import { resolve } from "node:path";

import { defineConfig } from "vitest/config";

const websiteRoot = resolve(import.meta.dirname, "../../../..");

export default defineConfig({
  root: websiteRoot,
  resolve: {
    alias: [{ find: "@", replacement: resolve(websiteRoot, "src") }],
  },
  test: {
    name: "auth",
    environment: "node",
    include: [
      "src/features/auth/__tests__/**/*.test.ts",
      "src/components/auth/__tests__/**/*.test.ts",
    ],
    clearMocks: true,
    restoreMocks: true,
    unstubEnvs: true,
    unstubGlobals: true,
  },
});
