import assert from "node:assert/strict";
import { chromium, firefox, webkit, type BrowserType, type Page } from "playwright";
import { describe, test } from "vitest";

const LIVE_BASE_URL = process.env.IPXEASE_LIVE_BASE_URL;
const HOME_HEADING = "Turn a Mac into a network-boot control room.";

const BROWSERS = [
  ["chromium", chromium],
  ["firefox", firefox],
  ["webkit", webkit],
] as const satisfies readonly (readonly [string, BrowserType])[];

const REQUIRED_VIEWPORTS = [
  { id: "V01", width: 320, height: 568 },
  { id: "V02", width: 390, height: 844 },
  { id: "V03", width: 768, height: 1024 },
  { id: "V04", width: 1024, height: 900 },
  { id: "V05", width: 1440, height: 1000 },
  { id: "V06", width: 1920, height: 1080 },
] as const;

const RESPONSIVE_CASES = REQUIRED_VIEWPORTS.map((viewport, index) => ({
  colorScheme: index % 2 === 0 ? ("light" as const) : ("dark" as const),
  viewport,
}));

interface BootSignalFlowMetrics {
  readonly contentBottom: number;
  readonly documentClientWidth: number;
  readonly documentScrollWidth: number;
  readonly hardwareContextCount: number;
  readonly meaningfulContentCount: number;
  readonly mediaCount: number;
  readonly sceneBottom: number;
  readonly sceneClientHeight: number;
  readonly sceneOverflow: string;
  readonly sceneScrollHeight: number;
  readonly stageCount: number;
  readonly terminalCount: number;
  readonly visibleMeaningfulContentCount: number;
  readonly visibleSceneCount: number;
}

interface AuthorityMapMetrics {
  readonly authorityContainerName: string;
  readonly authorityContainerType: string;
  readonly controlPlaneBottom: number;
  readonly documentClientWidth: number;
  readonly documentScrollWidth: number;
  readonly figureBottom: number;
  readonly figureClientHeight: number;
  readonly figureClientWidth: number;
  readonly figureScrollHeight: number;
  readonly figureScrollWidth: number;
  readonly figureTop: number;
  readonly headingBottom: number;
  readonly keyLabelOverlaps: readonly string[];
  readonly primaryActionBottom: number;
}

interface LiveRouteMetrics {
  readonly boundaryBackground: string;
  readonly documentClientWidth: number;
  readonly documentScrollWidth: number;
  readonly heroBackground: string;
  readonly outOfBoundsNodes: readonly string[];
  readonly sceneClientWidth: number;
  readonly sceneScrollWidth: number;
  readonly visibleNodeCount: number;
}

async function readLiveRouteMetrics(page: Page): Promise<LiveRouteMetrics> {
  return page
    .locator("main#main-content:visible [data-live-route-scene]:visible")
    .evaluate((scene) => {
      if (!(scene instanceof HTMLElement)) {
        throw new Error("The Home live-route scene is missing.");
      }
      const hero = scene.closest("section");
      const boundary = document.querySelector('[data-boundary-node="1"]')?.closest("section");
      if (!(hero instanceof HTMLElement) || !(boundary instanceof HTMLElement)) {
        throw new Error("The authored light and deep-ink scenes are missing.");
      }
      const sceneRectangle = scene.getBoundingClientRect();
      const nodes = [...scene.querySelectorAll<HTMLElement>("[data-route-node]")];
      const outOfBoundsNodes = nodes.flatMap((node) => {
        const rectangle = node.getBoundingClientRect();
        const id = node.dataset.routeNode ?? "unknown";
        return rectangle.left < sceneRectangle.left - 1 ||
          rectangle.right > sceneRectangle.right + 1
          ? [id]
          : [];
      });

      return {
        boundaryBackground: getComputedStyle(boundary).backgroundColor,
        documentClientWidth: document.documentElement.clientWidth,
        documentScrollWidth: document.documentElement.scrollWidth,
        heroBackground: getComputedStyle(hero).backgroundColor,
        outOfBoundsNodes,
        sceneClientWidth: scene.clientWidth,
        sceneScrollWidth: scene.scrollWidth,
        visibleNodeCount: nodes.filter((node) => {
          const rectangle = node.getBoundingClientRect();
          const style = getComputedStyle(node);
          return rectangle.width > 0 && rectangle.height > 0 && style.visibility !== "hidden";
        }).length,
      };
    });
}

function assertLiveRoute(metrics: LiveRouteMetrics, label: string): void {
  assert.equal(metrics.visibleNodeCount, 5, `${label} visible route node count`);
  assert.deepEqual(metrics.outOfBoundsNodes, [], `${label} route nodes remain inside the scene`);
  assert.ok(
    metrics.sceneScrollWidth <= metrics.sceneClientWidth + 1,
    `${label} live route has horizontal clipping`,
  );
  assert.ok(
    metrics.documentScrollWidth <= metrics.documentClientWidth + 1,
    `${label} introduces horizontal page overflow`,
  );
  assert.equal(metrics.heroBackground, "rgb(243, 247, 252)", `${label} authored light hero`);
  assert.equal(metrics.boundaryBackground, "rgb(7, 17, 31)", `${label} deep-ink boundary`);
}

async function readAuthorityMapMetrics(page: Page): Promise<AuthorityMapMetrics> {
  return page.locator('[data-home-authority-layout="intrinsic"]').evaluateAll((figures) => {
    const figure = figures.find((candidate) => {
      const rectangle = candidate.getBoundingClientRect();
      const style = getComputedStyle(candidate);
      return rectangle.width > 0 && rectangle.height > 0 && style.visibility !== "hidden";
    });
    if (!(figure instanceof HTMLElement)) {
      throw new Error("The intrinsic Home authority map is missing.");
    }
    const heading = [...document.querySelectorAll("h1#home-title")].find((candidate) => {
      const rectangle = candidate.getBoundingClientRect();
      return rectangle.width > 0 && rectangle.height > 0;
    });
    if (!(heading instanceof HTMLElement)) {
      throw new Error("The Home heading is missing.");
    }
    const primaryAction = [...document.querySelectorAll("a")].find(
      (candidate) =>
        candidate.textContent?.trim() === "Join the trial list" &&
        candidate.getBoundingClientRect().width > 0,
    );
    if (!(primaryAction instanceof HTMLElement)) {
      throw new Error("The Home primary action is missing.");
    }
    const figureRectangle = figure.getBoundingClientRect();
    const headingRectangle = heading.getBoundingClientRect();
    const primaryActionRectangle = primaryAction.getBoundingClientRect();
    const authorityStyle = getComputedStyle(figure);
    const keyLabels = [
      "Control plane",
      "DHCP leases",
      "One selected illustration · not a concurrent-client claim.",
      "Windows x86 route",
      "Linux x86 route",
      "Stop / reconcile",
    ];
    const labelRectangles = keyLabels.map((label) => {
      const element = [...figure.querySelectorAll("*")].find(
        (candidate) =>
          candidate.childElementCount === 0 && candidate.textContent?.trim().startsWith(label),
      );
      if (!(element instanceof HTMLElement)) {
        throw new Error(`The Home authority map is missing its ${label} label.`);
      }
      const rectangle = element.getBoundingClientRect();

      return {
        bottom: rectangle.bottom,
        label,
        left: rectangle.left,
        right: rectangle.right,
        top: rectangle.top,
      };
    });
    const keyLabelOverlaps: string[] = [];
    labelRectangles.forEach((first, firstIndex) => {
      labelRectangles.slice(firstIndex + 1).forEach((second) => {
        if (
          first.left < second.right &&
          first.right > second.left &&
          first.top < second.bottom &&
          first.bottom > second.top
        ) {
          keyLabelOverlaps.push(`${first.label} / ${second.label}`);
        }
      });
    });
    const controlPlane = labelRectangles.find(({ label }) => label === "Control plane");
    if (!controlPlane) {
      throw new Error("The Home authority map is missing the Control plane answer.");
    }

    return {
      authorityContainerName: authorityStyle.containerName,
      authorityContainerType: authorityStyle.containerType,
      controlPlaneBottom: controlPlane.bottom,
      documentClientWidth: document.documentElement.clientWidth,
      documentScrollWidth: document.documentElement.scrollWidth,
      figureBottom: figureRectangle.bottom,
      figureClientHeight: figure.clientHeight,
      figureClientWidth: figure.clientWidth,
      figureScrollHeight: figure.scrollHeight,
      figureScrollWidth: figure.scrollWidth,
      figureTop: figureRectangle.top,
      headingBottom: headingRectangle.bottom,
      keyLabelOverlaps,
      primaryActionBottom: primaryActionRectangle.bottom,
    };
  });
}

function assertAuthorityMap(metrics: AuthorityMapMetrics, label: string): void {
  assert.equal(
    metrics.authorityContainerName,
    "authority-to-client-map",
    `${label} authority container name`,
  );
  assert.equal(metrics.authorityContainerType, "inline-size", `${label} authority container type`);
  assert.ok(metrics.figureClientWidth > 0, `${label} authority map width`);
  assert.ok(metrics.figureClientHeight > 0, `${label} authority map height`);
  assert.ok(
    metrics.figureScrollWidth <= metrics.figureClientWidth + 1,
    `${label} authority map has horizontal clipping`,
  );
  assert.ok(
    metrics.figureScrollHeight <= metrics.figureClientHeight + 1,
    `${label} authority map has vertical clipping`,
  );
  assert.ok(metrics.figureBottom > metrics.figureTop, `${label} authority map bounds`);
  assert.deepEqual(metrics.keyLabelOverlaps, [], `${label} authority labels overlap`);
  assert.ok(
    metrics.documentScrollWidth <= metrics.documentClientWidth + 1,
    `${label} introduces horizontal page overflow`,
  );
}

async function readBootSignalFlowMetrics(page: Page): Promise<BootSignalFlowMetrics> {
  return page.locator("[data-boot-signal-scene]").evaluateAll((scenes) => {
    const visibleScenes = scenes.filter((scene) => {
      const rectangle = scene.getBoundingClientRect();
      const style = getComputedStyle(scene);
      return rectangle.width > 0 && rectangle.height > 0 && style.visibility !== "hidden";
    });
    const scene = visibleScenes[0];
    if (!(scene instanceof HTMLElement)) {
      throw new Error("The visible intrinsic Boot Signal scene is missing.");
    }
    const sceneRectangle = scene.getBoundingClientRect();
    const sceneStyle = getComputedStyle(scene);
    const meaningfulContent = [
      ...scene.querySelectorAll(
        [
          "[data-boot-stage-copy] > div:nth-child(2) > div",
          "[data-boot-stage-copy] > div:last-child",
          "[data-boot-terminal] > div:nth-child(2) > div",
          "[data-boot-terminal] > div:last-child",
        ].join(","),
      ),
    ];
    const contentBottom = [...scene.children].reduce((bottom, child) => {
      const rectangle = child.getBoundingClientRect();
      return Math.max(bottom, rectangle.bottom);
    }, sceneRectangle.top);

    return {
      contentBottom,
      documentClientWidth: document.documentElement.clientWidth,
      documentScrollWidth: document.documentElement.scrollWidth,
      hardwareContextCount: scene.querySelectorAll("[data-boot-hardware-context]").length,
      meaningfulContentCount: meaningfulContent.length,
      mediaCount: scene.querySelectorAll("[data-boot-media]").length,
      sceneBottom: sceneRectangle.bottom,
      sceneClientHeight: scene.clientHeight,
      sceneOverflow: sceneStyle.overflow,
      sceneScrollHeight: scene.scrollHeight,
      stageCount: scene.querySelectorAll("[data-boot-stage-id]").length,
      terminalCount: scene.querySelectorAll('[data-boot-terminal-id="stop-reconcile"]').length,
      visibleMeaningfulContentCount: meaningfulContent.filter((element) => {
        const rectangle = element.getBoundingClientRect();
        const style = getComputedStyle(element);
        return rectangle.width > 0 && rectangle.height > 0 && style.visibility !== "hidden";
      }).length,
      visibleSceneCount: visibleScenes.length,
    };
  });
}

function assertIntrinsicBootSignal(metrics: BootSignalFlowMetrics, label: string): void {
  assert.equal(metrics.visibleSceneCount, 1, `${label} visible scene count`);
  assert.equal(metrics.hardwareContextCount, 1, `${label} hardware context count`);
  assert.equal(metrics.stageCount, 4, `${label} acquisition stage count`);
  assert.equal(metrics.terminalCount, 1, `${label} terminal count`);
  assert.equal(metrics.meaningfulContentCount, 10, `${label} meaningful content count`);
  assert.equal(
    metrics.visibleMeaningfulContentCount,
    metrics.meaningfulContentCount,
    `${label} stage descriptions and evidence must remain visible`,
  );
  assert.equal(metrics.mediaCount, 0, `${label} unavailable native media must stay omitted`);
  assert.equal(metrics.sceneOverflow, "visible", `${label} scene overflow`);
  assert.ok(
    metrics.sceneScrollHeight <= metrics.sceneClientHeight + 1,
    `${label} scene content is clipped (${metrics.sceneClientHeight}/${metrics.sceneScrollHeight})`,
  );
  assert.ok(
    metrics.contentBottom <= metrics.sceneBottom + 1,
    `${label} content extends beyond the scene boundary`,
  );
}

function assertNoHorizontalPageOverflow(
  metrics: Pick<BootSignalFlowMetrics, "documentClientWidth" | "documentScrollWidth">,
  label: string,
): void {
  assert.ok(
    metrics.documentScrollWidth <= metrics.documentClientWidth + 1,
    `${label} introduces horizontal page overflow`,
  );
}

describe.skipIf(LIVE_BASE_URL === undefined)("clean-built Home responsive remediation", () => {
  test.each(BROWSERS)(
    "keeps the authored buyer journey readable at every required width in %s",
    async (_browserName, browserType) => {
      assert.ok(LIVE_BASE_URL);
      const browser = await browserType.launch({ headless: true });
      try {
        await Promise.all(
          RESPONSIVE_CASES.map(async ({ colorScheme, viewport }) => {
            const context = await browser.newContext({
              colorScheme,
              hasTouch: viewport.width <= 768,
              reducedMotion: "reduce",
              viewport,
            });
            try {
              const page = await context.newPage();
              const response = await page.goto(LIVE_BASE_URL, { waitUntil: "load" });
              assert.equal(response?.status(), 200, `${viewport.id} ${colorScheme}`);
              await assert.doesNotReject(
                page.getByRole("heading", { level: 1, name: HOME_HEADING }).waitFor(),
              );
              await assert.doesNotReject(
                page
                  .locator("main#main-content:visible")
                  .getByText(
                    "A native Mac control plane for preparing, publishing and observing bounded network-boot routes to separate x86 targets.",
                  )
                  .waitFor(),
              );
              await assert.doesNotReject(
                page.locator('[aria-label="Current IPXEase release state"]:visible').waitFor(),
              );
              await assert.doesNotReject(
                page.getByRole("link", { name: "See the workflow" }).waitFor(),
              );
              await assert.doesNotReject(
                page.getByText("Join the trial list", { exact: true }).first().waitFor(),
              );
              assertLiveRoute(
                await readLiveRouteMetrics(page),
                `${viewport.id} ${colorScheme} live route`,
              );
              const authorityMetrics = await readAuthorityMapMetrics(page);
              assertAuthorityMap(authorityMetrics, `${viewport.id} ${colorScheme}`);
              assert.ok(
                authorityMetrics.figureTop >= authorityMetrics.primaryActionBottom,
                `${viewport.id} ${colorScheme} map must stay in normal flow after the primary action`,
              );
              if (viewport.width <= 479) {
                assert.ok(
                  authorityMetrics.primaryActionBottom <= 540,
                  `${viewport.id} ${colorScheme} manifest action must finish by y=540 (actual ${authorityMetrics.primaryActionBottom})`,
                );
              } else if (viewport.width >= 1024) {
                assert.ok(
                  authorityMetrics.primaryActionBottom <= 500,
                  `${viewport.id} ${colorScheme} manifest action must finish by y=500 (actual ${authorityMetrics.primaryActionBottom})`,
                );
              }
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
    "keeps the product answer immediate and every buyer scene present in %s",
    async (_browserName, browserType) => {
      assert.ok(LIVE_BASE_URL);
      const browser = await browserType.launch({ headless: true });
      try {
        const context = await browser.newContext({
          colorScheme: "light",
          viewport: { width: 1440, height: 1000 },
        });
        try {
          const page = await context.newPage();
          const response = await page.goto(LIVE_BASE_URL, { waitUntil: "load" });
          assert.equal(response?.status(), 200);
          await page.getByRole("heading", { level: 1, name: HOME_HEADING }).waitFor();
          const authorityMetrics = await readAuthorityMapMetrics(page);
          assertAuthorityMap(authorityMetrics, `${_browserName} 1440`);
          const productPreview = await page
            .locator("[data-home-product-preview]:visible")
            .evaluate((preview) => {
              const rectangle = preview.getBoundingClientRect();

              return {
                bottom: rectangle.bottom,
                height: rectangle.height,
                top: rectangle.top,
              };
            });
          const visiblePreviewHeight =
            Math.min(productPreview.bottom, 1000) - Math.max(productPreview.top, 0);
          assert.ok(
            visiblePreviewHeight >= 500,
            `${_browserName} must devote the first scan to the product control-room preview`,
          );
          assert.ok(
            productPreview.height >= 500,
            `${_browserName} product preview must retain its technical depth`,
          );
          assert.ok(
            authorityMetrics.figureTop >= productPreview.bottom,
            `${_browserName} detailed authority evidence must follow the first-view preview`,
          );
          assert.ok(
            authorityMetrics.headingBottom <= 1000 && authorityMetrics.primaryActionBottom <= 1000,
            `${_browserName} heading and primary action must remain in the first scan`,
          );
          const routeShape = await page.locator("main#main-content:visible").evaluate((main) => ({
            directSections: main.querySelectorAll(":scope > section").length,
            downloadLinks: main.querySelectorAll('a[href*="download" i]').length,
            figures: main.querySelectorAll("figure").length,
            headings: main.querySelectorAll("h1, h2, h3, h4, h5, h6").length,
          }));
          assert.equal(routeShape.directSections, 9, `${_browserName} complete scene count`);
          assert.equal(routeShape.downloadLinks, 1, `${_browserName} release-authority link count`);
          assert.equal(routeShape.figures, 2, `${_browserName} meaningful figure count`);
          assert.ok(routeShape.headings >= 30, `${_browserName} complete semantic story`);
          await page
            .getByRole("heading", {
              level: 2,
              name: "Two Retained Virtual Routes, Clearly Bounded",
            })
            .waitFor();
          await page
            .getByRole("heading", { level: 2, name: "Choose a Rights Path, Not a Checkout Button" })
            .waitFor();
          await page.getByRole("link", { name: "Read the Release Status" }).waitFor();
        } finally {
          await context.close();
        }
      } finally {
        await browser.close();
      }
    },
    120_000,
  );

  test.each(BROWSERS)(
    "keeps the complete Boot Signal flow intrinsic in %s",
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
          await page.getByRole("heading", { level: 1, name: HOME_HEADING }).waitFor();
          assert.equal(await page.evaluate(() => "IntersectionObserver" in globalThis), false);
          assert.equal(
            await page
              .locator("[data-boot-signal-root]:visible")
              .getAttribute("data-boot-motion-mode"),
            "static",
          );
          const baselineMetrics = await readBootSignalFlowMetrics(page);
          assertIntrinsicBootSignal(baselineMetrics, "400% equivalent 320px reflow");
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
          const spacingMetrics = await readBootSignalFlowMetrics(page);
          assertIntrinsicBootSignal(spacingMetrics, "WCAG text spacing");
          assertNoHorizontalPageOverflow(spacingMetrics, "WCAG text spacing");
          assertAuthorityMap(await readAuthorityMapMetrics(page), "WCAG text spacing");
          await spacingStyle.evaluate((element) => element.parentNode?.removeChild(element));

          const fallbackFontStyle = await page.addStyleTag({
            content: `
              html {
                --ipx-font-sans: Arial, sans-serif !important;
                --ipx-font-mono: monospace !important;
              }
            `,
          });
          const visibleBootSignalHeading = page.locator(
            "[data-boot-signal-root]:visible > [data-boot-signal-frame] > header > h2",
          );
          assert.match(
            await visibleBootSignalHeading.evaluate(
              (heading) => getComputedStyle(heading).fontFamily,
            ),
            /Arial/i,
          );
          const fallbackFontMetrics = await readBootSignalFlowMetrics(page);
          assertIntrinsicBootSignal(fallbackFontMetrics, "font failure fallback");
          assertNoHorizontalPageOverflow(fallbackFontMetrics, "font failure fallback");
          assertAuthorityMap(await readAuthorityMapMetrics(page), "font failure fallback");
          await fallbackFontStyle.evaluate((element) => element.parentNode?.removeChild(element));

          const visibleBootSignalScene = page.locator("[data-boot-signal-scene]:visible");
          const expansion = await visibleBootSignalScene.evaluate((scene) => {
            const leaves = [...scene.querySelectorAll<HTMLElement>("*")].filter(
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
          const expandedMetrics = await readBootSignalFlowMetrics(page);
          assertIntrinsicBootSignal(expandedMetrics, "30% content expansion");
          assertNoHorizontalPageOverflow(expandedMetrics, "30% content expansion");
          assertAuthorityMap(await readAuthorityMapMetrics(page), "30% content expansion");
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
          await page.getByRole("heading", { level: 1, name: HOME_HEADING }).waitFor();
          const authorityMetrics = await readAuthorityMapMetrics(page);
          assertAuthorityMap(authorityMetrics, "no-JavaScript authority map");
          const noJavaScriptMetrics = await readBootSignalFlowMetrics(page);
          assertIntrinsicBootSignal(noJavaScriptMetrics, "no-JavaScript reflow");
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
