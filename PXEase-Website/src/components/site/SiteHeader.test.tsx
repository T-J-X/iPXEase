import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { headerNavigation, resolveRoutePath, utilityNavigation } from "@/content/routes";

import { SiteHeader } from "./SiteHeader";

describe("SiteHeader", () => {
  it("renders the canonical brand and route-owned navigation destinations", () => {
    render(<SiteHeader />);

    expect(screen.getByRole("link", { name: "IPXEase home" })).toHaveAttribute("href", "/");

    const desktopNavigation = screen.getByRole("navigation", { name: "Primary" });
    const expectedItems = [...headerNavigation, ...utilityNavigation];
    const links = within(desktopNavigation).getAllByRole("link");

    expect(links.map((link) => link.textContent)).toEqual(expectedItems.map((item) => item.label));
    expect(links.map((link) => link.getAttribute("href"))).toEqual(
      expectedItems.map((item) => resolveRoutePath(item.routeId)),
    );
    expect(within(desktopNavigation).getByRole("link", { name: "Download" })).toHaveAttribute(
      "data-publication-gate",
    );
  });

  it("keeps the complete site menu available without client JavaScript", () => {
    render(<SiteHeader />);

    expect(screen.getByText("Menu", { selector: "summary span" })).toBeInTheDocument();
    const mobileNavigation = screen.getByRole("navigation", { name: "Site menu" });
    const expectedItems = [...headerNavigation, ...utilityNavigation];
    const links = within(mobileNavigation).getAllByRole("link");

    expect(links.map((link) => link.textContent)).toEqual(expectedItems.map((item) => item.label));
    expect(links.map((link) => link.getAttribute("href"))).toEqual(
      expectedItems.map((item) => resolveRoutePath(item.routeId)),
    );
  });
});
