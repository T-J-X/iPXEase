import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { DecorativeIPXEaseMark, IPXEaseMark } from "./IPXEaseMark";
import { IPXEaseLockup, StackedIPXEaseLockup } from "./IPXEaseWordmark";

describe("IPXEaseMark", () => {
  it("uses the canonical product name by default", () => {
    render(<IPXEaseMark />);

    expect(screen.getByRole("img", { name: "IPXEase" })).toBeInTheDocument();
  });

  it("exposes a meaningful accessible name", () => {
    render(<IPXEaseMark label="IPXEase home" />);

    expect(screen.getByRole("img", { name: "IPXEase home" })).toBeInTheDocument();
  });

  it("keeps the decorative variant out of the accessibility tree", () => {
    const { container } = render(<DecorativeIPXEaseMark data-testid="mark" />);
    const mark = container.querySelector("svg");

    expect(mark).toHaveAttribute("aria-hidden", "true");
    expect(mark).toHaveAttribute("focusable", "false");
    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });

  it("uses visible wordmark text exactly once in a lockup", () => {
    render(<IPXEaseLockup />);

    expect(screen.getByText("IPXEase")).toBeInTheDocument();
    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });

  it("keeps the stacked lockup selectable while hiding its serial decoration", () => {
    render(<StackedIPXEaseLockup data-testid="stacked-lockup" />);

    expect(screen.getByTestId("stacked-lockup")).toHaveTextContent("IPXEase");
    expect(screen.getByText("BOOT SIGNAL / 01")).toHaveAttribute("aria-hidden", "true");
    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });
});
