import { expect, test } from "@playwright/test";

import { reflowMatrix, viewportMatrix } from "../config/viewport-matrix";
import { applyTextOnlyZoom, assertNoHorizontalOverflow } from "./support/quality-assertions";

test.describe("complete docs/09 viewport matrix", () => {
  for (const viewport of viewportMatrix) {
    test(`${viewport.label}: ${viewport.width}x${viewport.height}`, async ({ page }, testInfo) => {
      test.skip(testInfo.project.name !== "chromium-viewport-matrix");
      await page.setViewportSize({ width: viewport.width, height: viewport.height });
      await page.goto("/");
      await assertNoHorizontalOverflow(page);
      await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
      await expect(page.getByRole("button", { name: "Run synthetic check" })).toBeVisible();
    });
  }

  for (const reflow of reflowMatrix) {
    test(`${reflow.zoomPercent}% reflow equivalent at ${reflow.effectiveWidth}px`, async ({
      page,
    }, testInfo) => {
      test.skip(testInfo.project.name !== "chromium-viewport-matrix");
      await page.setViewportSize({ width: reflow.effectiveWidth, height: 800 });
      await page.goto("/");
      await assertNoHorizontalOverflow(page);
      await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    });
  }

  test("text-only zoom at 200% preserves content and controls", async ({ page }, testInfo) => {
    test.skip(testInfo.project.name !== "chromium-viewport-matrix");
    await page.setViewportSize({ width: 1280, height: 900 });
    await page.goto("/");
    await applyTextOnlyZoom(page, 200);
    await assertNoHorizontalOverflow(page);
    await expect(page.getByRole("button", { name: "Run synthetic check" })).toBeVisible();
  });
});

test("touch projects expose no-hover/coarse-pointer conditions", async ({ page }, testInfo) => {
  test.skip(
    !testInfo.project.name.includes("touch"),
    "Only touch/no-hover projects exercise this assertion.",
  );
  await page.goto("/");

  const media = await page.evaluate(() => ({
    coarse: matchMedia("(pointer: coarse)").matches,
    noHover: matchMedia("(hover: none)").matches,
  }));

  expect(media).toEqual({ coarse: true, noHover: true });
});

test("light and dark projects expose the configured colour scheme", async ({ page }, testInfo) => {
  const expectedScheme = testInfo.project.name.endsWith("-dark")
    ? "dark"
    : testInfo.project.name.endsWith("-light")
      ? "light"
      : undefined;
  test.skip(!expectedScheme, "Only explicit light/dark projects exercise this assertion.");
  await page.goto("/");

  expect(
    await page.evaluate(
      (scheme) => matchMedia(`(prefers-color-scheme: ${scheme})`).matches,
      expectedScheme,
    ),
  ).toBe(true);
});

test("reduced-motion project disables the synthetic signal animation", async ({
  page,
}, testInfo) => {
  test.skip(testInfo.project.name !== "chromium-reduced-motion");
  expect(testInfo.project.use.contextOptions?.reducedMotion).toBe("reduce");
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.goto("/");

  await expect(page.getByRole("img", { name: "Static packet signal test pattern" })).toHaveCSS(
    "animation-name",
    "none",
  );
});

test("forced-colour project exposes the platform contrast mode", async ({ page }, testInfo) => {
  test.skip(testInfo.project.name !== "chromium-forced-colours");
  expect(testInfo.project.use.contextOptions?.forcedColors).toBe("active");
  await page.emulateMedia({ contrast: "more", forcedColors: "active" });
  await page.goto("/");

  expect(await page.evaluate(() => matchMedia("(forced-colors: active)").matches)).toBe(true);
  await expect(page.getByRole("button", { name: "Run synthetic check" })).toBeVisible();
});

test("JavaScript-disabled project preserves the primary static content", async ({
  page,
}, testInfo) => {
  test.skip(testInfo.project.name !== "chromium-no-javascript");
  await page.goto("/");

  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
  await expect(page.getByRole("button", { name: "Run synthetic check" })).toBeVisible();
});
