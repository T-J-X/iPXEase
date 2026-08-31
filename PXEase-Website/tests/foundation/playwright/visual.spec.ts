import { expect, test } from "@playwright/test";

const visualProjects = new Set([
  "chromium-desktop-light",
  "chromium-desktop-dark",
  "chromium-mobile-touch",
  "chromium-reduced-motion",
  "webkit-desktop",
]);

test("visual baseline for representative theme, size, motion, and engine", async ({
  page,
}, testInfo) => {
  test.skip(!visualProjects.has(testInfo.project.name), "Representative visual projects only.");
  await page.goto("/");
  await expect(page).toHaveScreenshot("foundation-page.png", { fullPage: true });
});
