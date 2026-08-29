import { expect, test } from "@playwright/test";

import { assertHttpStatus } from "./support/quality-assertions";

test("not-found probe returns 404 and announces the state", async ({ page, request }) => {
  await assertHttpStatus(request, "/this-route-must-never-exist-w06", 404);
  const response = await page.goto("/this-route-must-never-exist-w06");

  expect(response?.status()).toBe(404);
  await expect(page).toHaveTitle(/No boot route for this address/);
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(
    "No boot route for this address",
  );
});

test("global error probe returns 500 without implementation details", async ({ page, request }) => {
  await assertHttpStatus(request, "/__quality__/global-error", 500);
  const response = await page.goto("/__quality__/global-error");

  expect(response?.status()).toBe(500);
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Safe global error");
  await expect(page.locator("body")).not.toContainText(/stack|exception|database|token/i);
});
