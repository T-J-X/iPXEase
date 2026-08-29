import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import {
  CompactTopologyTrace,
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
});
