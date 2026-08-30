import assert from "node:assert/strict";
import { chromium, firefox, webkit } from "playwright";
import { describe, test } from "vitest";

const LIVE_BASE_URL = process.env.IPXEASE_LIVE_BASE_URL;

const AUTH_ROUTES = [
  { path: "/login", heading: "Sign in calmly", requiresForm: true },
  { path: "/register", heading: "Create your IPXEase account", requiresForm: true },
  { path: "/verify-email", heading: "Verify your email address", requiresForm: true },
  { path: "/forgot-password", heading: "Recover password access", requiresForm: true },
  { path: "/reset-password", heading: "Set a new password", requiresForm: false },
  { path: "/two-factor", heading: "Complete sign-in", requiresForm: false },
  { path: "/recovery-code", heading: "Recover this sign-in", requiresForm: false },
  { path: "/passkey/setup", heading: "Add a passkey", requiresForm: false },
  { path: "/oauth/consent", heading: "Allow app access?", requiresForm: false },
  { path: "/oauth/result", heading: "App access result", requiresForm: false },
  { path: "/session-expired", heading: "Your session ended", requiresForm: false },
  { path: "/access-denied", heading: "Access isn’t available", requiresForm: false },
] as const;

const VIEWPORTS = [
  { id: "V01", width: 320, height: 568 },
  { id: "V09", width: 1440, height: 900 },
] as const;

const BROWSER_MATRIX = [
  ["chromium", chromium, "V01", VIEWPORTS[0]],
  ["chromium", chromium, "V09", VIEWPORTS[1]],
  ["firefox", firefox, "V01", VIEWPORTS[0]],
  ["firefox", firefox, "V09", VIEWPORTS[1]],
  ["webkit", webkit, "V01", VIEWPORTS[0]],
  ["webkit", webkit, "V09", VIEWPORTS[1]],
] as const;

const SUBMISSION_BROWSER_MATRIX = [
  ["chromium", chromium],
  ["firefox", firefox],
  ["webkit", webkit],
] as const;

describe.skipIf(LIVE_BASE_URL === undefined)("clean-built auth routes without JavaScript", () => {
  test.each(BROWSER_MATRIX)(
    "renders final route content and progressive actions in %s at %s",
    async (_name, type, _viewportId, viewport) => {
      assert.ok(LIVE_BASE_URL);
      const browser = await type.launch({ headless: true });
      try {
        const context = await browser.newContext({
          javaScriptEnabled: false,
          viewport,
        });
        try {
          await Promise.all(
            AUTH_ROUTES.map(async (route) => {
              const page = await context.newPage();
              try {
                const response = await page.goto(new URL(route.path, LIVE_BASE_URL).href, {
                  waitUntil: "load",
                });
                assert.equal(response?.status(), 200, `${route.path} ${viewport.id}`);
                await assert.doesNotReject(
                  page.getByRole("heading", { level: 1, name: route.heading }).waitFor(),
                  `${route.path} ${viewport.id}`,
                );
                assert.equal(
                  await page.getByRole("heading", { level: 1, name: "One moment" }).count(),
                  0,
                  `${route.path} ${viewport.id}`,
                );
                assert.equal(
                  await page.getByText("Loading account access…", { exact: true }).count(),
                  0,
                  `${route.path} ${viewport.id}`,
                );
                const visibleForms = page.locator("form:visible");
                if (route.requiresForm) {
                  assert.ok((await visibleForms.count()) > 0, `${route.path} ${viewport.id}`);
                  const contracts = await Promise.all(
                    (await visibleForms.all()).map(async (form) => ({
                      action: await form.getAttribute("action"),
                      method: await form.getAttribute("method"),
                      actionReferences: await form
                        .locator('input[type="hidden"][name^="$ACTION_"]')
                        .count(),
                    })),
                  );
                  assert.ok(
                    contracts.every(
                      ({ action, method, actionReferences }) =>
                        action !== null && method?.toLowerCase() === "post" && actionReferences > 0,
                    ),
                    `${route.path} ${viewport.id} progressive action`,
                  );
                } else {
                  assert.ok(
                    (await page
                      .locator('a[href]:visible, button:visible, input[type="submit"]:visible')
                      .count()) > 0,
                    `${route.path} ${viewport.id} recovery action`,
                  );
                }
              } finally {
                await page.close();
              }
            }),
          );
        } finally {
          await context.close();
        }
      } finally {
        await browser.close();
      }
    },
  );

  test.each(SUBMISSION_BROWSER_MATRIX)(
    "submits the password fallback with a same-origin request in %s",
    async (_name, type) => {
      assert.ok(LIVE_BASE_URL);
      const browser = await type.launch({ headless: true });
      try {
        const context = await browser.newContext({
          javaScriptEnabled: false,
          viewport: { width: 390, height: 844 },
        });
        try {
          const page = await context.newPage();
          const loginUrl = new URL("/login", LIVE_BASE_URL);
          const initialResponse = await page.goto(loginUrl.href, { waitUntil: "load" });

          assert.equal(initialResponse?.status(), 200);
          assert.equal(initialResponse.headers()["referrer-policy"], "no-referrer");
          assert.equal(
            await page.locator('meta[name="referrer"]').getAttribute("content"),
            "same-origin",
          );

          await page.getByLabel("Email address").fill("person@example.test");
          await page.getByLabel("Password", { exact: true }).fill("synthetic-password");

          const postResponsePromise = page.waitForResponse(
            (response) =>
              response.request().method() === "POST" &&
              new URL(response.url()).pathname === loginUrl.pathname,
          );
          await page.getByRole("button", { name: "Sign in with password" }).click({
            noWaitAfter: true,
          });
          const postResponse = await postResponsePromise;
          await page.waitForLoadState("load");

          assert.equal(postResponse.request().headers().origin, loginUrl.origin);
          assert.equal(postResponse.status(), 200);
          assert.match(postResponse.headers()["content-type"] ?? "", /^text\/html\b/);
          assert.equal(new URL(page.url()).pathname, "/login");
          assert.equal(new URL(page.url()).search, "");
          assert.equal(new URL(page.url()).hash, "");
          await assert.doesNotReject(
            page.getByRole("heading", { level: 1, name: "Sign in calmly" }).waitFor(),
          );
          assert.equal(
            await page.getByText("Invalid Server Actions request", { exact: false }).count(),
            0,
          );
          assert.ok((await page.locator("form:visible").count()) > 0);
        } finally {
          await context.close();
        }
      } finally {
        await browser.close();
      }
    },
  );
});
