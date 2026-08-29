// @vitest-environment jsdom

import { beforeAll, describe, expect, it, vi } from "vitest";

type RegisteredBrowserTest = {
  run: (...args: never[]) => unknown;
  title: string;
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

  return { expect: vi.fn<() => void>(), test };
});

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
    expect(titles).toHaveLength(23);
    expect(titles.filter((title) => title.includes("has no horizontal overflow"))).toHaveLength(18);
    expect(titles).toEqual(
      expect.arrayContaining([
        "320px · dark has no horizontal overflow",
        "768px · high-contrast has no horizontal overflow",
        "1440px · font-fallback has no horizontal overflow",
        "has no serious or critical axe findings",
        "password composition has one id and an unambiguous label",
        "native dialog closes with Escape and restores trigger focus",
        "forced colours at 200% zoom-equivalent reflow preserve all content",
        "forced colours at 400% zoom-equivalent reflow preserve all content",
      ]),
    );
    expect(browserContract.registered.every((entry) => typeof entry.run === "function")).toBe(true);
  });
});
