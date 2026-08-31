// @vitest-environment jsdom

import { beforeAll, describe, expect, it, vi } from "vitest";

type RegisteredBrowserTest = {
  run: (...args: unknown[]) => unknown;
  title: string;
};

type VisibilityAssertions = {
  not: { toBeVisible: () => Promise<void> };
  toBeVisible: () => Promise<void>;
};

const browserContract = vi.hoisted(() => ({
  describes: [] as string[],
  registered: [] as RegisteredBrowserTest[],
  skips: [] as unknown[][],
}));

vi.mock("@axe-core/playwright", () => ({
  AxeBuilder: class AxeBuilder {
    readonly mocked = true;
  },
}));

vi.mock("@playwright/test", () => {
  const playwrightExpect = Object.assign(
    vi.fn<(value: unknown) => VisibilityAssertions>(() => ({
      not: { toBeVisible: () => Promise.resolve() },
      toBeVisible: () => Promise.resolve(),
    })),
    {
      poll: vi.fn<(check: () => unknown) => { toBe: () => Promise<void> }>((check) => ({
        toBe: () => Promise.resolve(check()).then(() => undefined),
      })),
    },
  );
  const test = Object.assign(
    (title: string, run: RegisteredBrowserTest["run"]) => {
      browserContract.registered.push({ run, title });
    },
    {
      describe: (title: string, register: () => void) => {
        browserContract.describes.push(title);
        register();
      },
      skip: (...args: unknown[]) => {
        browserContract.skips.push(args);
      },
    },
  );

  return { expect: playwrightExpect, test };
});

function createPageDouble() {
  const execution = {
    navigations: [] as string[],
    keys: [] as string[],
    locatorSelectors: [] as string[],
    roleNames: [] as string[],
    screenshots: [] as Array<{
      animations: string;
      fullPage: boolean;
      path: string;
      style: string;
    }>,
    viewports: [] as Array<{ height: number; width: number }>,
  };
  const locator = {
    click: () => Promise.resolve(),
  };
  const page = {
    evaluate: (callback: (argument?: unknown) => unknown, argument?: unknown) =>
      Promise.resolve(callback(argument)),
    getByRole: (_role: string, options?: { name?: string }) => {
      if (options?.name) execution.roleNames.push(options.name);
      return locator;
    },
    goto: (url: string) => {
      execution.navigations.push(url);
      return Promise.resolve();
    },
    keyboard: {
      press: (key: string) => {
        execution.keys.push(key);
        return Promise.resolve();
      },
    },
    locator: (selector: string) => {
      execution.locatorSelectors.push(selector);
      return locator;
    },
    screenshot: (options: (typeof execution.screenshots)[number]) => {
      execution.screenshots.push(options);
      return Promise.resolve();
    },
    setViewportSize: (viewport: { height: number; width: number }) => {
      execution.viewports.push(viewport);
      return Promise.resolve();
    },
  };

  return { execution, page };
}

beforeAll(async () => {
  vi.stubEnv("IPXEASE_COMPONENT_CATALOGUE_URL", "http://localhost:43107/component-catalogue");
  await import("../catalogue/catalogue.playwright");
});

describe("catalogue browser evidence contract", () => {
  it("registers the complete width, mode, accessibility, interaction, and reflow matrix", () => {
    const titles = browserContract.registered.map((entry) => entry.title);

    expect(browserContract.describes).toEqual(["IPXEase component catalogue"]);
    expect(browserContract.skips).toEqual([
      [false, "Set IPXEASE_COMPONENT_CATALOGUE_URL after W01 assigns the catalogue route."],
    ]);
    expect(titles).toHaveLength(24);
    expect(titles.filter((title) => title.includes("has no horizontal overflow"))).toHaveLength(18);
    expect(titles).toEqual(
      expect.arrayContaining([
        "320px · dark has no horizontal overflow",
        "768px · high-contrast has no horizontal overflow",
        "1440px · font-fallback has no horizontal overflow",
        "has no serious or critical axe findings",
        "password composition has one id and an unambiguous label",
        "native dialog closes with Escape and restores trigger focus",
        "complete shadow tokens resolve in authored modes and disappear in forced colours",
        "forced colours at 200% zoom-equivalent reflow preserve all content",
        "forced colours at 400% zoom-equivalent reflow preserve all content",
      ]),
    );
    expect(browserContract.registered.every((entry) => typeof entry.run === "function")).toBe(true);
  });

  it("executes a capture case through hydration, mode reset, overflow polling, and screenshot", async () => {
    const capture = browserContract.registered.find(
      (entry) => entry.title === "320px · dark has no horizontal overflow",
    );
    if (!capture) {
      throw new Error("Expected the compact dark capture contract to be registered");
    }

    document.documentElement.dataset.contrast = "more";
    document.documentElement.dataset.font = "fallback";
    document.documentElement.dataset.motion = "reduced";
    document.documentElement.dataset.transparency = "reduced";

    const { execution, page } = createPageDouble();
    const outputPaths: string[] = [];
    await capture.run(
      { page },
      {
        outputPath: (filename: string) => {
          outputPaths.push(filename);
          return `/tmp/${filename}`;
        },
      },
    );

    expect(execution.viewports).toEqual([{ height: 900, width: 320 }]);
    expect(execution.navigations).toEqual(["http://localhost:43107/component-catalogue"]);
    expect(execution.roleNames).toEqual(["Open account notice", "Session boundary changed"]);
    expect(execution.keys).toEqual(["Escape"]);
    expect(execution.locatorSelectors).toEqual(["[data-component-catalogue]"]);
    expect(document.documentElement.dataset.theme).toBe("dark");
    expect(document.documentElement.dataset.contrast).toBeUndefined();
    expect(document.documentElement.dataset.font).toBeUndefined();
    expect(document.documentElement.dataset.motion).toBeUndefined();
    expect(document.documentElement.dataset.transparency).toBeUndefined();
    expect(outputPaths).toEqual(["catalogue-320-dark.png"]);
    expect(execution.screenshots).toEqual([
      {
        animations: "disabled",
        fullPage: true,
        path: "/tmp/catalogue-320-dark.png",
        style: "nextjs-portal { display: none !important; }",
      },
    ]);
  });
});
