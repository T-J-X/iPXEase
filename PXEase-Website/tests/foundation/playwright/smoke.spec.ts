import { expect, test } from "@playwright/test";

import { assertNoHorizontalOverflow } from "./support/quality-assertions";

test("renders the credential-free harness in every configured engine", async ({ page }) => {
  await page.goto("/");

  await expect(page.getByRole("heading", { level: 1 })).toHaveText("IPXEase quality fixture");
  await expect(page.getByRole("navigation", { name: "Main" })).toBeVisible();
  await expect(page.getByRole("img", { name: "Static packet signal test pattern" })).toBeVisible();
  await assertNoHorizontalOverflow(page);
});
