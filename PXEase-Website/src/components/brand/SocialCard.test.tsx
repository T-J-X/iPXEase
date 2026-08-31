import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { SocialCard } from "./SocialCard";

describe("SocialCard", () => {
  it("renders the evidence-route defaults without exposing decorative art", () => {
    const { container } = render(<SocialCard title="Boot evidence, made legible." />);
    const card = container.firstElementChild;

    expect(card).toHaveAttribute("data-tone", "dark");
    expect(screen.getByText("IPXEase / Network boot from macOS")).toBeInTheDocument();
    expect(screen.getByText("Boot evidence, made legible.")).toBeInTheDocument();
    expect(
      screen.getByText("Swift-native Mac GUI and control plane. The router keeps DHCP leases."),
    ).toBeInTheDocument();
    expect(
      screen.getByText("One selected Windows or Linux x86 route · not concurrent-client evidence"),
    ).toBeInTheDocument();
    expect(container.querySelectorAll("svg")).toHaveLength(2);
    for (const drawing of container.querySelectorAll("svg")) {
      expect(drawing).toHaveAttribute("aria-hidden", "true");
    }
    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });

  it("accepts a light, editorial composition while forwarding container attributes", () => {
    render(
      <SocialCard
        className="campaign-card"
        data-testid="social-card"
        eyebrow="Release evidence / 04"
        footer={<span>Proven against candidate 04</span>}
        summary="Every public claim has a visible evidence boundary."
        title="Publish only what the network can prove."
        tone="light"
      />,
    );

    const card = screen.getByTestId("social-card");
    expect(card).toHaveAttribute("data-tone", "light");
    expect(card).toHaveClass("campaign-card");
    expect(screen.getByText("Release evidence / 04")).toBeInTheDocument();
    expect(screen.getByText("Publish only what the network can prove.")).toBeInTheDocument();
    expect(
      screen.getByText("Every public claim has a visible evidence boundary."),
    ).toBeInTheDocument();
    expect(screen.getByText("Proven against candidate 04")).toBeInTheDocument();
  });
});
