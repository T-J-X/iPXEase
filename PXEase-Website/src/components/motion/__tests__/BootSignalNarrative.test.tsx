import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import { render, screen, within } from "@testing-library/react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

import { AuthorityToClientMap } from "@/components/brand/AuthorityToClientMap";

import {
  BootSignalNarrative,
  type BootSignalMediaLayout,
  type BootSignalMediaSizing,
} from "../BootSignalNarrative";
import {
  BootSignalFixture,
  bootSignalFixtureStages,
  bootSignalFixtureTerminal,
} from "../__fixtures__/BootSignalFixture";

const narrativeCss = readFileSync(
  resolve(process.cwd(), "src/components/motion/BootSignalNarrative.module.css"),
  "utf8",
);

function ruleBody(selector: string): string {
  const ruleStart = narrativeCss.indexOf(`${selector} {`);
  if (ruleStart < 0) {
    throw new Error(`Missing CSS rule ${selector}`);
  }
  const bodyStart = narrativeCss.indexOf("{", ruleStart) + 1;
  const bodyEnd = narrativeCss.indexOf("}", bodyStart);
  return narrativeCss.slice(bodyStart, bodyEnd);
}

interface EvidenceHarnessProps {
  layout: BootSignalMediaLayout;
  sizing: BootSignalMediaSizing;
}

function EvidenceHarness({ layout, sizing }: EvidenceHarnessProps) {
  const id = `boot-signal-${layout}-${sizing}`;

  return (
    <BootSignalNarrative
      id={id}
      eyebrow="Publication trace"
      title="A complete static control-plane path"
      summary="Visible HTML preserves every operational boundary."
      stages={bootSignalFixtureStages}
      terminal={bootSignalFixtureTerminal}
      hardwareContext={
        <AuthorityToClientMap
          describedBy={`${id}-summary`}
          labelledBy={`${id}-heading`}
          selectedRoute="linux"
        />
      }
      evidenceMedia={{
        caption: "Test-only reflow evidence; not approved product media.",
        content: (
          <article data-testid="intrinsic-evidence">
            <h4>Open HTML evidence</h4>
            <p>
              This deliberately expanded sentence verifies that text-rich evidence remains in normal
              flow through narrow widths, font fallback, text spacing overrides and content
              expansion without a crop or fixed-height viewport.
            </p>
          </article>
        ),
        layout,
        sizing,
      }}
    />
  );
}

describe("BootSignalNarrative static contract", () => {
  it("serializes the complete GUI path and terminal before any client code runs", () => {
    const markup = renderToStaticMarkup(<BootSignalFixture id="boot-signal-server" />);
    const stageOffsets = bootSignalFixtureStages.map((stage) =>
      markup.indexOf(`data-boot-stage-id="${stage.id}"`),
    );
    const terminalOffset = markup.indexOf('data-boot-terminal-id="stop-reconcile"');

    expect(markup).toContain('data-boot-motion-mode="static"');
    expect(markup).toContain('data-boot-hardware-context=""');
    expect(stageOffsets.every((offset) => offset >= 0)).toBe(true);
    expect(stageOffsets).toEqual(stageOffsets.toSorted((a, b) => a - b));
    expect(terminalOffset).toBeGreaterThan(stageOffsets.at(-1) ?? -1);
    expect(markup).toContain("One selected illustration · not a concurrent-client claim.");
    expect(markup).not.toContain("data-boot-media=");
    expect(markup).not.toContain("opacity:0");
    expect(markup).not.toContain("<script");
  });

  it("keeps the hardware figure semantic, unnested and labelled by the narrative", () => {
    render(<BootSignalFixture id="boot-signal-test" />);

    const region = screen.getByRole("region", {
      name: "The Mac GUI turns one prepared profile into an evidenced route.",
    });
    const hardwareFigure = within(region).getByRole("figure", {
      name: "The Mac GUI turns one prepared profile into an evidenced route.",
    });
    const list = within(region).getByRole("list", { name: "Boot evidence path" });
    const headings = within(list).getAllByRole("heading", { level: 3 });

    expect(region).toHaveAttribute("data-boot-motion-mode", "static");
    expect(region).toHaveAttribute("aria-describedby", "boot-signal-test-summary");
    expect(hardwareFigure.parentElement).toHaveAttribute("data-boot-hardware-context", "");
    expect(hardwareFigure.parentElement?.closest("figure")).toBeNull();
    expect(headings.map((heading) => heading.textContent)).toEqual(
      bootSignalFixtureStages.map((stage) => stage.label),
    );
    expect(list.querySelectorAll("[data-boot-stage]")).toHaveLength(4);
    expect(
      within(region).getByRole("heading", { level: 3, name: "Stop and reconcile" }),
    ).toBeVisible();
    expect(region.querySelectorAll("[data-boot-acquisition-segment]")).toHaveLength(5);
    expect(region.querySelector("[hidden]")).not.toBeInTheDocument();
  });

  it("omits the entire optional media figure when no approved record exists", () => {
    const { container } = render(<BootSignalFixture />);

    expect(container.querySelector("[data-boot-media]")).not.toBeInTheDocument();
    expect(screen.getAllByRole("figure")).toHaveLength(1);
    expect(container).not.toHaveTextContent(/product preview|pass 09/i);
  });

  it.each<BootSignalMediaLayout>(["contained", "full-bleed"])(
    "keeps %s text-rich media atomic, captioned and intrinsic",
    (layout) => {
      const { container } = render(<EvidenceHarness layout={layout} sizing="intrinsic" />);
      const media = container.querySelector("[data-boot-media]");
      const mediaFrame = container.querySelector("[data-boot-media-sizing]");

      expect(media?.tagName).toBe("FIGURE");
      expect(media).toHaveAttribute("data-boot-media-layout", layout);
      expect(mediaFrame).toHaveAttribute("data-boot-media-sizing", "intrinsic");
      expect(screen.getByTestId("intrinsic-evidence")).toBeVisible();
      expect(media?.querySelector("figcaption")).toHaveTextContent(
        "Test-only reflow evidence; not approved product media.",
      );
      expect(media?.querySelector("[hidden]")).not.toBeInTheDocument();
    },
  );

  it("distinguishes fixed replaced media from intrinsic HTML without coupling layout to geometry", () => {
    const { container, rerender } = render(<EvidenceHarness layout="contained" sizing="fixed" />);

    expect(container.querySelector("[data-boot-media-sizing]")).toHaveAttribute(
      "data-boot-media-sizing",
      "fixed",
    );

    rerender(<EvidenceHarness layout="full-bleed" sizing="intrinsic" />);

    expect(container.querySelector("[data-boot-media]")).toHaveAttribute(
      "data-boot-media-layout",
      "full-bleed",
    );
    expect(container.querySelector("[data-boot-media-sizing]")).toHaveAttribute(
      "data-boot-media-sizing",
      "intrinsic",
    );

    for (const layout of ["contained", "full-bleed"] as const) {
      const layoutRule = ruleBody(`.media[data-boot-media-layout="${layout}"]`);
      expect(layoutRule).toMatch(/padding:/);
      expect(layoutRule).not.toMatch(/aspect-ratio|block-size|max-block-size|overflow/);
    }

    const intrinsicRule = ruleBody('.mediaFrame[data-boot-media-sizing="intrinsic"]');
    expect(intrinsicRule).toMatch(/block-size:\s*auto/);
    expect(intrinsicRule).toMatch(/max-block-size:\s*none/);
    expect(intrinsicRule).toMatch(/aspect-ratio:\s*auto/);
    expect(intrinsicRule).toMatch(/overflow:\s*visible/);
    expect(intrinsicRule).not.toMatch(/overflow:\s*(?:clip|hidden)/);
  });

  it("composes the integrator class on the semantic root", () => {
    render(<BootSignalFixture className="home-boot-signal-slot" />);

    expect(
      screen.getByRole("region", {
        name: "The Mac GUI turns one prepared profile into an evidenced route.",
      }),
    ).toHaveClass("home-boot-signal-slot");
  });
});
