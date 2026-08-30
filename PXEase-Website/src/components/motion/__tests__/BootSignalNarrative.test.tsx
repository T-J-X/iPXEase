// oxlint-disable-next-line import/no-unassigned-import -- Registers DOM matchers by side effect.
import "@testing-library/jest-dom/vitest";

import { render, screen, within } from "@testing-library/react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";

import { BootSignalFixture, bootSignalFixtureStages } from "../__fixtures__/BootSignalFixture";

vi.mock("../BootSignalLoader", () => ({
  BootSignalLoader: () => null,
}));

describe("BootSignalNarrative static contract", () => {
  it("serializes the complete ordered narrative before any client code runs", () => {
    const markup = renderToStaticMarkup(<BootSignalFixture id="boot-signal-server" />);
    const stageOffsets = bootSignalFixtureStages.map((stage) =>
      markup.indexOf(`data-boot-stage-id="${stage.id}"`),
    );

    expect(markup).toContain('data-boot-motion-mode="static"');
    expect(markup).toContain('data-boot-media-layout="intrinsic"');
    expect(stageOffsets.every((offset) => offset >= 0)).toBe(true);
    expect(stageOffsets).toEqual(stageOffsets.toSorted((a, b) => a - b));
    expect(markup).toContain("Product preview · synthetic test fixture, not release evidence");
    expect(markup).not.toContain("opacity:0");
  });

  it("renders the complete evidence path in document order before enhancement", () => {
    render(<BootSignalFixture id="boot-signal-test" />);

    const region = screen.getByRole("region", {
      name: "Follow one request from source to evidence.",
    });
    const list = within(region).getByRole("list", {
      name: "Boot evidence path",
    });
    const headings = within(list).getAllByRole("heading", { level: 3 });

    expect(region).toHaveAttribute("data-boot-motion-mode", "static");
    expect(region).toHaveAttribute("aria-describedby", "boot-signal-test-summary");
    expect(headings.map((heading) => heading.textContent)).toEqual(
      bootSignalFixtureStages.map((stage) => stage.label),
    );
    expect(list.querySelectorAll("[data-boot-stage]")).toHaveLength(4);
    expect(within(region).getByText("Product preview")).toBeVisible();
    expect(
      within(region).getByText("Product preview · synthetic test fixture, not release evidence"),
    ).toBeVisible();
  });

  it("keeps content and media semantics independent from the decorative aperture", () => {
    const { container } = render(<BootSignalFixture />);
    const aperture = container.querySelector("[data-boot-aperture]");
    const media = container.querySelector("[data-boot-media]");
    const mediaFrame = container.querySelector("[data-boot-media-layout]");

    expect(aperture).toHaveAttribute("aria-hidden", "true");
    expect(media?.tagName).toBe("FIGURE");
    expect(mediaFrame).toHaveAttribute("data-boot-media-layout", "intrinsic");
    expect(media?.querySelector("figcaption")).toHaveTextContent(
      "Product preview · synthetic test fixture, not release evidence",
    );
    expect(container.querySelector("[hidden]")).not.toBeInTheDocument();
  });

  it("composes the integrator class on the semantic root", () => {
    render(<BootSignalFixture className="home-boot-signal-slot" />);

    expect(
      screen.getByRole("region", {
        name: "Follow one request from source to evidence.",
      }),
    ).toHaveClass("home-boot-signal-slot");
  });
});
