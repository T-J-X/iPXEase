import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { headerNavigation, resolveRoutePath, utilityNavigation } from "@/content/routes";

import { SiteHeader } from "./SiteHeader";

describe("SiteHeader", () => {
  it("renders the canonical brand and route-owned navigation destinations", () => {
    render(<SiteHeader />);

    expect(screen.getByRole("link", { name: "IPXEase home" })).toHaveAttribute("href", "/");

    const desktopNavigation = screen.getByRole("navigation", { name: "Primary" });
    for (const item of [...headerNavigation, ...utilityNavigation]) {
      expect(within(desktopNavigation).getByRole("link", { name: item.label })).toHaveAttribute(
        "href",
        resolveRoutePath(item.routeId),
      );
    }
  });

  it("keeps the complete site menu available without client JavaScript", () => {
    render(<SiteHeader />);

    expect(screen.getByText("Menu", { selector: "summary" })).toBeInTheDocument();
    const mobileNavigation = screen.getByRole("navigation", { name: "Site menu" });
    expect(within(mobileNavigation).getAllByRole("link")).toHaveLength(
      headerNavigation.length + utilityNavigation.length,
    );
  });
});
