import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import {
  CompactTopologyTrace,
  DecorativeCompactTopologyTrace,
  DecorativeTopologyTrace,
  TopologyTrace,
} from "./TopologyTrace";

describe("TopologyTrace", () => {
  it("describes the default current boundary", () => {
    render(<TopologyTrace />);

    expect(
      screen.getByRole("img", {
        name: "Boot Signal route: Discover is current; later stages are pending.",
      }),
    ).toBeInTheDocument();
  });

  it("exposes a concise equivalent name for a meaningful diagram", () => {
    render(
      <TopologyTrace
        label="Boot route is blocked after Publish because client evidence is missing."
        outcome="blocked"
        stage="observe"
      />,
    );

    expect(
      screen.getByRole("img", {
        name: "Boot route is blocked after Publish because client evidence is missing.",
      }),
    ).toBeInTheDocument();
    expect(screen.getByText("BLOCKED")).toBeInTheDocument();
  });

  it("generates an evidence-qualified fallback label at the observed boundary", () => {
    render(<TopologyTrace outcome="observed" stage="observe" />);

    expect(
      screen.getByRole("img", {
        name: "Boot Signal route: Discover, Prepare, and Publish reached; Observe is supported by observed evidence, but not proven.",
      }),
    ).toBeInTheDocument();
    expect(screen.getByText("EVIDENCE OBSERVED")).toBeInTheDocument();
  });

  it("preserves the same static reading order in the compact composition", () => {
    render(<CompactTopologyTrace outcome="pending" stage="prepare" />);

    const labels = ["Discover", "Prepare", "Publish", "Observe"];
    for (const label of labels) expect(screen.getByText(label)).toBeInTheDocument();
    expect(
      screen.getByRole("img", {
        name: "Boot Signal route: Prepare is current; later stages are pending.",
      }),
    ).toBeInTheDocument();
  });

  it("keeps the decorative variant out of the accessibility tree", () => {
    const { container } = render(<DecorativeTopologyTrace />);
    const trace = container.querySelector("svg");

    expect(trace).toHaveAttribute("aria-hidden", "true");
    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });

  it("keeps the compact decorative variant hidden with compact fallback geometry", () => {
    const { container } = render(<DecorativeCompactTopologyTrace />);
    const trace = container.querySelector("svg");

    expect(trace).toHaveAttribute("aria-hidden", "true");
    expect(trace).toHaveAttribute("focusable", "false");
    expect(trace).toHaveAttribute("viewBox", "0 0 320 680");
    expect(screen.getByText("AWAITING EVIDENCE")).toBeInTheDocument();
    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });

  it("exposes the publication station to the publication-only colour rule", () => {
    const { container } = render(<TopologyTrace stage="publish" />);
    const publicationStation = container.querySelector('[data-stage="publish"]');

    expect(publicationStation).toHaveAttribute("data-state", "current");
    expect(container.querySelectorAll('[data-stage="publish"]')).toHaveLength(1);
  });
});
