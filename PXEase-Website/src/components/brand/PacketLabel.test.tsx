import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { PacketLabel } from "./PacketLabel";

describe("PacketLabel", () => {
  it("keeps the textual state available without colour", () => {
    render(
      <PacketLabel kind="evidence" state="blocked">
        Blocked · qualification missing
      </PacketLabel>,
    );

    const label = screen.getByText("Blocked · qualification missing").closest("span[data-state]");
    expect(label).toHaveAttribute("data-kind", "evidence");
    expect(label).toHaveAttribute("data-state", "blocked");
  });

  it("marks the geometry as decorative", () => {
    const { container } = render(
      <PacketLabel>DHCPOFFER · 4011</PacketLabel>,
    );

    expect(container.querySelector("[aria-hidden='true']")).toBeInTheDocument();
    expect(screen.getByText("DHCPOFFER · 4011").closest("span[data-kind]")).toHaveAttribute(
      "data-kind",
      "packet",
    );
    expect(screen.getByText("DHCPOFFER · 4011")).toBeInTheDocument();
  });
});
