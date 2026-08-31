import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { ScrollingRail } from "./ScrollingRail";

describe("ScrollingRail", () => {
  it("duplicates visual content accessibly without adding rail controls", () => {
    const { container } = render(
      <ScrollingRail label="Synthetic features">
        <li>Inspect</li>
        <li>Publish</li>
      </ScrollingRail>,
    );

    expect(screen.getByRole("list", { name: "Synthetic features" })).toBeVisible();
    expect(screen.getByRole("region", { name: "Synthetic features rail" })).toBeVisible();
    expect(screen.getAllByRole("listitem")).toHaveLength(2);
    expect(container.querySelectorAll("ul")).toHaveLength(2);
    expect(container.querySelector("ul[aria-hidden='true']")).not.toBeNull();
    expect(screen.queryByRole("button")).not.toBeInTheDocument();
    expect(container.querySelector("[data-scrolling-rail]")).not.toHaveAttribute("data-paused");
  });
});
