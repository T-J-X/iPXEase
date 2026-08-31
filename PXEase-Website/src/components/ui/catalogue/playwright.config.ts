import { defineConfig } from "@playwright/test";

export default defineConfig({
  fullyParallel: false,
  testDir: ".",
  testMatch: "catalogue.playwright.ts",
  use: {
    headless: true,
  },
});
