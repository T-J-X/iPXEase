import { AxeBuilder } from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

import { assertNoHorizontalOverflow } from "./support/quality-assertions";

test.describe("@intentional-failure browser gate proofs", () => {
  test.skip(
    process.env.IPXEASE_RUN_FAILURE_PROOFS !== "1",
    "Run only through the failure-proof wrapper.",
  );

  test("@intentional-failure overflow gate rejects a broken fixture", async ({ page }) => {
    await page.goto("/?failure=overflow");
    await assertNoHorizontalOverflow(page);
  });

  test("@intentional-failure axe gate rejects an unlabelled control", async ({ page }) => {
    await page.goto("/?failure=axe");
    const result = await new AxeBuilder({ page })
      .withTags(["wcag2a", "wcag2aa", "wcag22aa"])
      .analyze();
    expect(result.violations).toEqual([]);
  });
});
