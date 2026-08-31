const os = require("node:os");
const path = require("node:path");

const reportRoot = process.env.IPXEASE_TEST_REPORT_DIR || path.join(os.tmpdir(), "ipxease-quality");
const baseUrl = process.env.LHCI_BASE_URL || "http://127.0.0.1:4173";
const usesSyntheticFixture = !process.env.LHCI_BASE_URL;
const routeClass = process.env.LHCI_ROUTE_CLASS || "marketing";
const routePaths = (process.env.LHCI_ROUTES || "/")
  .split(",")
  .map((route) => route.trim())
  .filter(Boolean);
const lcpBudget = routeClass === "account" ? 2_200 : 1_800;

module.exports = {
  ci: {
    collect: {
      url: routePaths.map((route) => new URL(route, baseUrl).toString()),
      numberOfRuns: 3,
      startServerCommand: process.env.LHCI_BASE_URL
        ? undefined
        : "node tests/foundation/fixtures/site/server.mjs",
      startServerReadyPattern: "IPXEase quality fixture ready",
      startServerReadyTimeout: 20_000,
      settings: {
        formFactor: "mobile",
        screenEmulation: {
          mobile: true,
          width: 390,
          height: 844,
          deviceScaleFactor: 2,
          disabled: false,
        },
        throttlingMethod: "simulate",
        budgets: [
          {
            path: "/*",
            resourceSizes: [
              { resourceType: "script", budget: 150 },
              { resourceType: "stylesheet", budget: 60 },
              { resourceType: "font", budget: 110 },
              { resourceType: "image", budget: 250 },
            ],
          },
        ],
      },
    },
    assert: {
      assertions: {
        "categories:performance": ["error", { minScore: 0.9 }],
        "categories:accessibility": ["error", { minScore: 1 }],
        "categories:best-practices": ["error", { minScore: 0.95 }],
        "categories:seo": [usesSyntheticFixture ? "warn" : "error", { minScore: 0.9 }],
        "largest-contentful-paint": ["error", { maxNumericValue: lcpBudget }],
        "cumulative-layout-shift": ["error", { maxNumericValue: 0.05 }],
        "total-blocking-time": ["error", { maxNumericValue: 150 }],
        "uses-long-cache-ttl": "warn",
      },
    },
    upload: {
      target: "filesystem",
      outputDir: `${reportRoot}/lighthouse`,
    },
  },
};
