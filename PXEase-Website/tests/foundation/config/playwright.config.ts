import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

import { defineConfig, devices } from "@playwright/test";

const reportRoot = process.env.IPXEASE_TEST_REPORT_DIR ?? join(tmpdir(), "ipxease-quality");
const externalBaseUrl = process.env.PLAYWRIGHT_BASE_URL;
const baseURL = externalBaseUrl ?? "http://127.0.0.1:4173";
const retainLocalDiagnostics = !process.env.CI;

const infrastructureRetries = Number.parseInt(process.env.PW_INFRA_RETRIES ?? "0", 10);
if (
  !Number.isInteger(infrastructureRetries) ||
  infrastructureRetries < 0 ||
  infrastructureRetries > 1
) {
  throw new Error("PW_INFRA_RETRIES must be 0 or 1; retries may diagnose infrastructure only.");
}

export default defineConfig({
  testDir: "../playwright",
  outputDir: `${reportRoot}/playwright/artifacts`,
  snapshotPathTemplate: "{testDir}/__screenshots__/{platform}/{projectName}/{arg}{ext}",
  fullyParallel: true,
  forbidOnly: Boolean(process.env.CI),
  retries: infrastructureRetries,
  ...(process.env.CI ? { workers: 2 } : {}),
  updateSnapshots: "none",
  timeout: 30_000,
  expect: {
    timeout: 7_500,
    toHaveScreenshot: {
      animations: "disabled",
      caret: "hide",
      maxDiffPixelRatio: 0.005,
    },
  },
  reporter: process.env.CI
    ? [
        ["line"],
        ["junit", { outputFile: `${reportRoot}/playwright/junit.xml` }],
        ["json", { outputFile: `${reportRoot}/playwright/results.json` }],
        ["html", { outputFolder: `${reportRoot}/playwright/html`, open: "never" }],
      ]
    : [["list"], ["html", { outputFolder: `${reportRoot}/playwright/html`, open: "never" }]],
  use: {
    baseURL,
    locale: "en-GB",
    timezoneId: "Europe/London",
    trace: retainLocalDiagnostics ? "retain-on-failure" : "off",
    screenshot: "only-on-failure",
    video: retainLocalDiagnostics ? "retain-on-failure" : "off",
    serviceWorkers: "block",
  },
  ...(externalBaseUrl
    ? {}
    : {
        webServer: {
          command: "node tests/foundation/fixtures/site/server.mjs",
          cwd: resolve(process.cwd()),
          url: `${baseURL}/__quality__/health`,
          timeout: 20_000,
          reuseExistingServer: !process.env.CI,
          stdout: "pipe",
          stderr: "pipe",
        },
      }),
  projects: [
    {
      name: "chromium-desktop-light",
      use: {
        ...devices["Desktop Chrome"],
        viewport: { width: 1440, height: 900 },
        colorScheme: "light",
      },
    },
    {
      name: "chromium-desktop-dark",
      use: {
        ...devices["Desktop Chrome"],
        viewport: { width: 1440, height: 900 },
        colorScheme: "dark",
      },
    },
    {
      name: "chromium-reduced-motion",
      use: {
        ...devices["Desktop Chrome"],
        viewport: { width: 1280, height: 720 },
        contextOptions: { reducedMotion: "reduce" },
      },
    },
    {
      name: "chromium-forced-colours",
      use: {
        ...devices["Desktop Chrome"],
        viewport: { width: 1280, height: 720 },
        contextOptions: { forcedColors: "active", contrast: "more" },
      },
    },
    {
      name: "chromium-mobile-touch",
      use: {
        ...devices["Pixel 5"],
        viewport: { width: 390, height: 844 },
        colorScheme: "light",
      },
    },
    {
      name: "chromium-tablet-touch",
      use: {
        browserName: "chromium",
        viewport: { width: 768, height: 1024 },
        hasTouch: true,
        isMobile: true,
        colorScheme: "light",
      },
    },
    {
      name: "chromium-viewport-matrix",
      use: { ...devices["Desktop Chrome"], viewport: { width: 1440, height: 900 } },
    },
    {
      name: "chromium-no-javascript",
      use: {
        ...devices["Desktop Chrome"],
        viewport: { width: 1280, height: 720 },
        javaScriptEnabled: false,
      },
    },
    {
      name: "firefox-desktop",
      use: { ...devices["Desktop Firefox"], viewport: { width: 1440, height: 900 } },
    },
    {
      name: "webkit-desktop",
      use: { ...devices["Desktop Safari"], viewport: { width: 1440, height: 900 } },
    },
    {
      name: "webkit-mobile-touch",
      use: { ...devices["iPhone 13"], viewport: { width: 390, height: 844 } },
    },
  ],
});
