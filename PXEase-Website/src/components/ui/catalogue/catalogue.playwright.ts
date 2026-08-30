import { AxeBuilder } from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";

const catalogueUrl = process.env.IPXEASE_COMPONENT_CATALOGUE_URL;

const modes = [
  { name: "dark", attributes: { theme: "dark" } },
  { name: "light", attributes: { theme: "light" } },
  {
    name: "high-contrast",
    attributes: { contrast: "more", theme: "dark" },
  },
  {
    name: "reduced-transparency",
    attributes: { theme: "dark", transparency: "reduced" },
  },
  { name: "reduced-motion", attributes: { motion: "reduced", theme: "dark" } },
  { name: "font-fallback", attributes: { font: "fallback", theme: "dark" } },
] as const;

const widths = [320, 768, 1440] as const;
const screenshotStyle = "nextjs-portal { display: none !important; }";
const shadowTokens = [
  "--ipx-shadow-raised",
  "--ipx-shadow-dialog",
  "--ipx-shadow-earned-key",
  "--ipx-shadow-earned-ambient",
  "--ipx-shadow-earned-card",
] as const;

async function waitForCatalogueHydration(page: Page) {
  const trigger = page.getByRole("button", { name: "Open account notice" });
  const dialog = page.getByRole("dialog", { name: "Session boundary changed" });

  await trigger.click();
  await expect(dialog).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(dialog).not.toBeVisible();
  await page.evaluate(() => {
    const activeElement = document.activeElement;

    if (activeElement instanceof HTMLElement) {
      activeElement.blur();
    }
  });
}

test.describe("IPXEase component catalogue", () => {
  test.skip(
    !catalogueUrl,
    "Set IPXEASE_COMPONENT_CATALOGUE_URL after W01 assigns the catalogue route.",
  );

  for (const width of widths) {
    for (const mode of modes) {
      test(`${width}px · ${mode.name} has no horizontal overflow`, async ({ page }, testInfo) => {
        await page.setViewportSize({ height: 900, width });
        await page.goto(catalogueUrl!);
        await waitForCatalogueHydration(page);
        await page.evaluate((attributes) => {
          const root = document.documentElement;
          delete root.dataset.contrast;
          delete root.dataset.font;
          delete root.dataset.motion;
          delete root.dataset.theme;
          delete root.dataset.transparency;
          Object.assign(root.dataset, attributes);
        }, mode.attributes);

        await expect(page.locator("[data-component-catalogue]")).toBeVisible();
        await expect
          .poll(() =>
            page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),
          )
          .toBe(true);

        await page.screenshot({
          animations: "disabled",
          fullPage: true,
          path: testInfo.outputPath(`catalogue-${width}-${mode.name}.png`),
          style: screenshotStyle,
        });
      });
    }
  }

  test("has no serious or critical axe findings", async ({ page }) => {
    await page.setViewportSize({ height: 900, width: 768 });
    await page.goto(catalogueUrl!);

    const results = await new AxeBuilder({ page }).analyze();
    const blocking = results.violations.filter((violation) =>
      ["critical", "serious"].includes(violation.impact ?? ""),
    );

    expect(blocking).toEqual([]);
  });

  test("password composition has one id and an unambiguous label", async ({ page }) => {
    await page.goto(catalogueUrl!);

    const password = page.locator("#catalogue-password");

    await expect(password).toHaveCount(1);
    await expect(page.getByLabel("Current password")).toHaveAttribute("id", "catalogue-password");
    await expect(page.getByRole("button", { name: "Show password" })).toHaveAttribute(
      "aria-controls",
      "catalogue-password",
    );
  });

  test("native dialog closes with Escape and restores trigger focus", async ({ page }) => {
    await page.goto(catalogueUrl!);

    const trigger = page.getByRole("button", { name: "Open account notice" });
    await trigger.focus();
    await trigger.press("Enter");

    const dialog = page.getByRole("dialog", {
      name: "Session boundary changed",
    });
    await expect(dialog).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(dialog).not.toBeVisible();
    await expect(trigger).toBeFocused();
  });

  test("complete shadow tokens resolve in authored modes and disappear in forced colours", async ({
    page,
  }) => {
    await page.goto(catalogueUrl!);
    await page.evaluate((tokens) => {
      const host = document.createElement("div");
      host.dataset.shadowProbes = "";
      host.style.position = "fixed";
      host.style.insetInlineStart = "-100vw";

      for (const token of tokens) {
        const probe = document.createElement("div");
        probe.dataset.shadowToken = token;
        probe.style.boxShadow = `var(${token})`;
        host.append(probe);
      }

      document.body.append(host);
    }, shadowTokens);

    const computedShadows = () =>
      page.locator("[data-shadow-token]").evaluateAll((probes) =>
        probes.map((probe) => ({
          shadow: getComputedStyle(probe).boxShadow,
          token: probe.getAttribute("data-shadow-token"),
        })),
      );

    const shadowsByMode = await page.locator("[data-shadow-token]").evaluateAll((probes) =>
      (["light", "dark"] as const).map((theme) => {
        document.documentElement.dataset.theme = theme;

        return {
          shadows: probes.map((probe) => ({
            shadow: getComputedStyle(probe).boxShadow,
            token: probe.getAttribute("data-shadow-token"),
          })),
          theme,
        };
      }),
    );

    for (const { shadows } of shadowsByMode) {
      expect(shadows.map(({ token }) => token)).toEqual(shadowTokens);
      expect(shadows.every(({ shadow }) => shadow !== "none")).toBe(true);
      expect(shadows.every(({ shadow }) => !shadow.includes("light-dark"))).toBe(true);
    }

    expect(shadowsByMode[0]?.shadows).not.toEqual(shadowsByMode[1]?.shadows);

    await page.emulateMedia({ forcedColors: "active" });
    expect((await computedShadows()).every(({ shadow }) => shadow === "none")).toBe(true);
  });

  for (const [zoom, width] of [
    [200, 640],
    [400, 320],
  ] as const) {
    test(`forced colours at ${zoom}% zoom-equivalent reflow preserve all content`, async ({
      page,
    }, testInfo) => {
      await page.emulateMedia({
        forcedColors: "active",
        reducedMotion: "reduce",
      });
      await page.setViewportSize({ height: 900, width });
      await page.goto(catalogueUrl!);
      await expect
        .poll(() => page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth))
        .toBe(true);
      await page.screenshot({
        animations: "disabled",
        fullPage: true,
        path: testInfo.outputPath(`catalogue-forced-colours-${zoom}-percent.png`),
        style: screenshotStyle,
      });
    });
  }
});
