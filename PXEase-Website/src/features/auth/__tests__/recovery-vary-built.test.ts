import assert from "node:assert/strict";
import { chromium, firefox, webkit } from "playwright";
import { describe, test } from "vitest";

import { hasRecoverySecretResponsePolicy } from "../public/recovery-code-response";

const LIVE_BASE_URL = process.env.IPXEASE_LIVE_BASE_URL;
const ROUTE_PATHS = [
  "/api/auth/recovery-codes/reveal",
  "/api/auth/recovery-codes/reveal/status",
] as const;

interface ObservedResponse {
  readonly routePath: string;
  readonly status: number;
  readonly headers: readonly (readonly [string, string])[];
}

function assertAccepted(response: ObservedResponse): void {
  const headers = new Headers(response.headers.map(([name, value]) => [name, value]));
  assert.equal(hasRecoverySecretResponsePolicy(headers), true, response.routePath);
  const vary = headers.get("Vary")?.toLowerCase() ?? "";
  assert.equal(vary.includes("next-router-state-tree"), true);
  assert.equal(vary.includes("cookie"), true);
  assert.equal(vary.includes("authorization"), true);
}

describe.skipIf(LIVE_BASE_URL === undefined)("clean-built recovery response Vary policy", () => {
  test("accepts Fetch Headers from both live Next routes", async () => {
    assert.ok(LIVE_BASE_URL);
    const responses = await Promise.all(
      ROUTE_PATHS.map(async (routePath) => {
        const response = await fetch(new URL(routePath, LIVE_BASE_URL), {
          method: "POST",
          headers: {
            Origin: LIVE_BASE_URL,
            "Sec-Fetch-Site": "same-origin",
            "Content-Type": "application/json",
          },
          body: "{}",
        });
        return {
          routePath,
          status: response.status,
          headers: [...response.headers.entries()],
        } satisfies ObservedResponse;
      }),
    );
    responses.forEach(assertAccepted);
  });

  test.each([
    ["chromium", chromium],
    ["firefox", firefox],
    ["webkit", webkit],
  ] as const)("accepts both live routes through %s", async (_name, browserType) => {
    assert.ok(LIVE_BASE_URL);
    const browser = await browserType.launch({ headless: true });
    try {
      const page = await browser.newPage();
      await page.goto(LIVE_BASE_URL);
      const responses = await page.evaluate(
        async (routePaths) =>
          Promise.all(
            routePaths.map(async (routePath) => {
              const response = await fetch(routePath, {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: "{}",
              });
              return {
                routePath,
                status: response.status,
                headers: [...response.headers.entries()],
              };
            }),
          ),
        ROUTE_PATHS,
      );
      responses.forEach(assertAccepted);
    } finally {
      await browser.close();
    }
  });
});
