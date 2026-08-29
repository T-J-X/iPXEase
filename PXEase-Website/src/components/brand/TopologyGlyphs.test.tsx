import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { GateGlyph, InterfaceGlyph, LinkGlyph, NodeGlyph, ObservedGlyph } from "./TopologyGlyphs";

describe("topology glyphs", () => {
  it("keeps every utility glyph decorative and preserves its intended coordinate field", () => {
    render(
      <>
        <NodeGlyph data-testid="node" />
        <LinkGlyph data-testid="link" />
        <InterfaceGlyph data-testid="interface" />
        <GateGlyph data-testid="gate" />
        <ObservedGlyph data-testid="observed" />
      </>,
    );

    const glyphs = [
      ["node", "0 0 24 24"],
      ["link", "0 0 64 24"],
      ["interface", "0 0 48 24"],
      ["gate", "0 0 32 32"],
      ["observed", "0 0 32 32"],
    ] as const;

    for (const [testId, viewBox] of glyphs) {
      const glyph = screen.getByTestId(testId);
      expect(glyph).toHaveAttribute("aria-hidden", "true");
      expect(glyph).toHaveAttribute("focusable", "false");
      expect(glyph).toHaveAttribute("viewBox", viewBox);
    }

    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });
});
