import { AxeBuilder } from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

import { assertFocusedElementVisible } from "./support/quality-assertions";

test("axe reports no violations in the selected WCAG tags", async ({ page }, testInfo) => {
  test.skip(
    testInfo.project.use.javaScriptEnabled === false,
    "Axe injection requires JavaScript; the no-JavaScript project has separate static checks.",
  );
  await page.goto("/");
  const result = await new AxeBuilder({ page })
    .withTags(["wcag2a", "wcag2aa", "wcag22aa"])
    .analyze();
  expect(result.violations).toEqual([]);
});

test("keyboard focus is visible and remains in the viewport", async ({ browserName, page }) => {
  await page.goto("/");
  const interactiveStops = new Set<string>();
  const traversalKey = browserName === "webkit" ? "Alt+Tab" : "Tab";

  /* oxlint-disable no-await-in-loop -- Keyboard focus progression is intentionally sequential. */
  for (let index = 0; index < 8; index += 1) {
    await page.keyboard.press(traversalKey);
    const stop = await page.evaluate(() => {
      const element = document.activeElement;
      if (
        !(element instanceof HTMLElement) ||
        !element.matches("a, button, input, select, textarea, [tabindex]")
      ) {
        return null;
      }
      return `${element.tagName}:${element.id}:${element.textContent?.trim() ?? ""}`;
    });
    if (!stop) continue;

    await assertFocusedElementVisible(page);
    interactiveStops.add(stop);
  }
  /* oxlint-enable no-await-in-loop */

  expect(interactiveStops.size).toBeGreaterThanOrEqual(2);
});
