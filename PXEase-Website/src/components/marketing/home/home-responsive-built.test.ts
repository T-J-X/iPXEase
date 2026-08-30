import assert from "node:assert/strict";
import { chromium, firefox, webkit, type BrowserType, type Page } from "playwright";
import { describe, test } from "vitest";

const LIVE_BASE_URL = process.env.IPXEASE_LIVE_BASE_URL;

const BROWSERS = [
  ["chromium", chromium],
  ["firefox", firefox],
  ["webkit", webkit],
] as const satisfies readonly (readonly [string, BrowserType])[];

const COMPACT_VIEWPORTS = [
  { id: "V01", width: 320, height: 568 },
  { id: "V02", width: 390, height: 844 },
  { id: "V03", width: 430, height: 932 },
] as const;

const COLOUR_SCHEMES = ["light", "dark"] as const;

const COMPACT_CASES = COMPACT_VIEWPORTS.flatMap((viewport) =>
  COLOUR_SCHEMES.map((colorScheme) => ({ colorScheme, viewport })),
);

interface IntrinsicMediaMetrics {
  readonly childClientHeight: number;
  readonly childScrollHeight: number;
  readonly childBottom: number;
  readonly documentClientWidth: number;
  readonly documentScrollWidth: number;
  readonly frameAspectRatio: string;
  readonly frameBottom: number;
  readonly frameClientHeight: number;
  readonly frameOverflow: string;
  readonly frameScrollHeight: number;
  readonly visibleFrameCount: number;
}

async function readIntrinsicMediaMetrics(page: Page): Promise<IntrinsicMediaMetrics> {
  return page.locator('[data-boot-media-layout="intrinsic"]').evaluateAll((frames) => {
    const visibleFrames = frames.filter((frame) => {
      const rectangle = frame.getBoundingClientRect();
      const style = getComputedStyle(frame);
      return rectangle.width > 0 && rectangle.height > 0 && style.visibility !== "hidden";
    });
    const frame = visibleFrames[0];
    if (!(frame instanceof HTMLElement)) {
      throw new Error("The visible intrinsic Boot Signal media frame is missing.");
    }
    const child = frame.firstElementChild;
    if (!(child instanceof HTMLElement)) {
      throw new Error("The intrinsic Boot Signal media child is missing.");
    }
    const frameRectangle = frame.getBoundingClientRect();
    const childRectangle = child.getBoundingClientRect();
    const frameStyle = getComputedStyle(frame);

    return {
      childClientHeight: child.clientHeight,
      childScrollHeight: child.scrollHeight,
      childBottom: childRectangle.bottom,
      documentClientWidth: document.documentElement.clientWidth,
      documentScrollWidth: document.documentElement.scrollWidth,
      frameAspectRatio: frameStyle.aspectRatio,
      frameBottom: frameRectangle.bottom,
      frameClientHeight: frame.clientHeight,
      frameOverflow: frameStyle.overflow,
      frameScrollHeight: frame.scrollHeight,
      visibleFrameCount: visibleFrames.length,
    };
  });
}

function assertIntrinsicMedia(metrics: IntrinsicMediaMetrics, label: string): void {
  assert.equal(metrics.visibleFrameCount, 1, `${label} visible frame count`);
  assert.equal(metrics.frameAspectRatio, "auto", `${label} aspect ratio`);
  assert.equal(metrics.frameOverflow, "visible", `${label} frame overflow`);
  assert.ok(
    metrics.childScrollHeight <= metrics.childClientHeight + 1,
    `${label} child content is clipped (${metrics.childClientHeight}/${metrics.childScrollHeight})`,
  );
  assert.ok(
    metrics.frameScrollHeight <= metrics.frameClientHeight + 1,
    `${label} frame content is clipped (${metrics.frameClientHeight}/${metrics.frameScrollHeight})`,
  );
  assert.ok(
    metrics.childBottom <= metrics.frameBottom + 1,
    `${label} child extends beyond the frame boundary`,
  );
}

function assertNoHorizontalPageOverflow(metrics: IntrinsicMediaMetrics, label: string): void {
  assert.ok(
    metrics.documentScrollWidth <= metrics.documentClientWidth + 1,
    `${label} introduces horizontal page overflow`,
  );
}

describe.skipIf(LIVE_BASE_URL === undefined)("clean-built Home responsive remediation", () => {
  test.each(BROWSERS)(
    "removes compact hero collisions in %s",
    async (_browserName, browserType) => {
      assert.ok(LIVE_BASE_URL);
      const browser = await browserType.launch({ headless: true });
      try {
        await Promise.all(
          COMPACT_CASES.map(async ({ colorScheme, viewport }) => {
            const context = await browser.newContext({ colorScheme, hasTouch: true, viewport });
            try {
              const page = await context.newPage();
              const response = await page.goto(LIVE_BASE_URL, { waitUntil: "load" });
              assert.equal(response?.status(), 200, `${viewport.id} ${colorScheme}`);
              await assert.doesNotReject(
                page
                  .getByRole("heading", {
                    level: 1,
                    name: "Make network boot make sense",
                  })
                  .waitFor(),
              );
              await assert.doesNotReject(
                page.locator('[aria-label="Current IPXEase release state"]:visible').waitFor(),
              );
              const signalDisplays = await page
                .locator("[data-home-hero-signal]")
                .evaluateAll((signals) =>
                  signals.map((signal) => getComputedStyle(signal).display),
                );
              assert.ok(signalDisplays.length > 0, `${viewport.id} ${colorScheme} signal field`);
              assert.ok(
                signalDisplays.every((display) => display === "none"),
                `${viewport.id} ${colorScheme} signal field must be removed from layout`,
              );
              const pageWidth = await page.evaluate(() => ({
                client: document.documentElement.clientWidth,
                scroll: document.documentElement.scrollWidth,
              }));
              assert.ok(
                pageWidth.scroll <= pageWidth.client + 1,
                `${viewport.id} ${colorScheme} horizontal overflow`,
              );
            } finally {
              await context.close();
            }
          }),
        );
      } finally {
        await browser.close();
      }
    },
    120_000,
  );

  test.each(BROWSERS)(
    "keeps text-rich Boot Signal media intrinsic in %s",
    async (_browserName, browserType) => {
      assert.ok(LIVE_BASE_URL);
      const browser = await browserType.launch({ headless: true });
      try {
        const context = await browser.newContext({
          colorScheme: "light",
          hasTouch: true,
          reducedMotion: "reduce",
          viewport: { width: 320, height: 900 },
        });
        await context.addInitScript(() => {
          Reflect.deleteProperty(globalThis, "IntersectionObserver");
        });
        await context.route(/\.(?:woff2?|ttf)(?:\?|$)/i, (route) => route.abort());
        try {
          const page = await context.newPage();
          const response = await page.goto(LIVE_BASE_URL, { waitUntil: "load" });
          assert.equal(response?.status(), 200);
          assert.equal(await page.evaluate(() => "IntersectionObserver" in globalThis), false);
          assert.equal(
            await page
              .locator("[data-boot-signal-root]:visible")
              .getAttribute("data-boot-motion-mode"),
            "static",
          );
          const baselineMetrics = await readIntrinsicMediaMetrics(page);
          assertIntrinsicMedia(baselineMetrics, "400% equivalent 320px reflow");
          assertNoHorizontalPageOverflow(baselineMetrics, "400% equivalent 320px reflow");

          const spacingStyle = await page.addStyleTag({
            content: `
              *:not(svg):not(svg *) {
                line-height: 1.5 !important;
                letter-spacing: 0.12em !important;
                word-spacing: 0.16em !important;
              }
              p { margin-block-end: 2em !important; }
            `,
          });
          const spacingMetrics = await readIntrinsicMediaMetrics(page);
          assertIntrinsicMedia(spacingMetrics, "WCAG text spacing");
          assertNoHorizontalPageOverflow(spacingMetrics, "WCAG text spacing");
          await spacingStyle.evaluate((element) => element.parentNode?.removeChild(element));

          const fallbackFontStyle = await page.addStyleTag({
            content: `
              html {
                --ipx-font-sans: Arial, sans-serif !important;
                --ipx-font-mono: monospace !important;
              }
            `,
          });
          const visibleMediaFrame = page.locator('[data-boot-media-layout="intrinsic"]:visible');
          assert.match(
            await visibleMediaFrame.evaluate((frame) => getComputedStyle(frame).fontFamily),
            /Arial/i,
          );
          const fallbackFontMetrics = await readIntrinsicMediaMetrics(page);
          assertIntrinsicMedia(fallbackFontMetrics, "font failure fallback");
          assertNoHorizontalPageOverflow(fallbackFontMetrics, "font failure fallback");
          await fallbackFontStyle.evaluate((element) => element.parentNode?.removeChild(element));

          const expansion = await visibleMediaFrame.evaluate((frame) => {
            const leaves = [...frame.querySelectorAll<HTMLElement>("*")].filter(
              (element) => element.childElementCount === 0 && element.textContent?.trim(),
            );
            const originalCharacters = leaves.reduce(
              (total, element) => total + (element.textContent?.trim().length ?? 0),
              0,
            );
            leaves.forEach((element) => {
              const text = element.textContent?.trim() ?? "";
              const extraCharacters = Math.max(1, Math.ceil(text.length * 0.3));
              element.append(document.createTextNode(` ${text.slice(0, extraCharacters)}`));
            });
            return {
              expandedCharacters: leaves.reduce(
                (total, element) => total + (element.textContent?.trim().length ?? 0),
                0,
              ),
              originalCharacters,
            };
          });
          assert.ok(
            expansion.expandedCharacters >= expansion.originalCharacters * 1.25,
            "the content-expansion probe must add at least 25% visible text",
          );
          const expandedMetrics = await readIntrinsicMediaMetrics(page);
          assertIntrinsicMedia(expandedMetrics, "30% content expansion");
          assertNoHorizontalPageOverflow(expandedMetrics, "30% content expansion");
        } finally {
          await context.close();
        }

        const noJavaScriptContext = await browser.newContext({
          javaScriptEnabled: false,
          viewport: { width: 320, height: 900 },
        });
        try {
          const page = await noJavaScriptContext.newPage();
          const response = await page.goto(LIVE_BASE_URL, { waitUntil: "load" });
          assert.equal(response?.status(), 200);
          const noJavaScriptMetrics = await readIntrinsicMediaMetrics(page);
          assertIntrinsicMedia(noJavaScriptMetrics, "no-JavaScript reflow");
          assertNoHorizontalPageOverflow(noJavaScriptMetrics, "no-JavaScript reflow");
        } finally {
          await noJavaScriptContext.close();
        }
      } finally {
        await browser.close();
      }
    },
    120_000,
  );
});
