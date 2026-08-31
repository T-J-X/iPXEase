import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import { fireEvent, render, screen, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { headerNavigation, resolveRoutePath, utilityNavigation } from "@/content/routes";

import { SiteHeader } from "./SiteHeader";

const mocks = vi.hoisted(() => ({
  pathname: vi.fn<() => string>(),
}));

vi.mock("next/navigation", () => ({ usePathname: mocks.pathname }));

describe("SiteHeader", () => {
  beforeEach(() => {
    mocks.pathname.mockReturnValue("/product");
  });

  it("renders the canonical brand and route-owned navigation destinations", () => {
    render(<SiteHeader />);

    const brandLink = screen.getByRole("link", { name: "IPXEase home" });
    expect(brandLink).toHaveAttribute("href", "/");
    expect(brandLink.querySelector("img")).toHaveAttribute(
      "src",
      expect.stringContaining("ipxease-navbar-logo.png"),
    );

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
    expect(within(desktopNavigation).getByRole("link", { name: "Product" })).toHaveAttribute(
      "aria-current",
      "page",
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
    expect(within(mobileNavigation).getByRole("link", { name: "Product" })).toHaveAttribute(
      "aria-current",
      "page",
    );
  });

  it("closes the native mobile disclosure and updates current-route state after navigation", () => {
    const { rerender } = render(<SiteHeader />);
    const summary = screen.getByText("Menu", { selector: "summary span" }).closest("summary");
    const details = summary?.closest("details");
    if (!(summary instanceof HTMLElement) || !(details instanceof HTMLDetailsElement)) {
      throw new Error("The mobile navigation must retain its native details and summary elements.");
    }

    details.open = true;
    const mobileNavigation = screen.getByRole("navigation", { name: "Site menu" });
    fireEvent.click(within(mobileNavigation).getByRole("link", { name: "Workflow" }));

    expect(details.open).toBe(false);
    expect(summary).toHaveFocus();

    details.open = true;
    mocks.pathname.mockReturnValue("/workflow");
    rerender(<SiteHeader />);

    const updatedDetails = screen
      .getByText("Menu", { selector: "summary span" })
      .closest("details");
    expect(updatedDetails).toHaveProperty("open", false);
    expect(screen.getAllByRole("link", { name: "Workflow" })).toHaveLength(2);
    for (const link of screen.getAllByRole("link", { name: "Workflow" })) {
      expect(link).toHaveAttribute("aria-current", "page");
    }
    for (const link of screen.getAllByRole("link", { name: "Product" })) {
      expect(link).not.toHaveAttribute("aria-current");
    }
  });

  it("keeps the shared header free of route-global marketing animation", () => {
    const source = readFileSync(
      resolve(process.cwd(), "src/components/site/site-header.module.css"),
      "utf8",
    );

    expect(source).not.toContain("animation-timeline");
    expect(source).not.toContain("site-scroll-progress");
    expect(source).not.toMatch(/\.header::after/);
  });

  it("keeps the navigation in a rounded, elevated shell with resilient mobile overflow", () => {
    const source = readFileSync(
      resolve(process.cwd(), "src/components/site/site-header.module.css"),
      "utf8",
    );

    expect(source).toMatch(/\.inner\s*\{[^}]*border-radius:\s*var\(--ipx-radius-panel\);/s);
    expect(source).toMatch(/\.inner::before\s*\{[^}]*background:\s*#071a35;/s);
    expect(source).toMatch(/\.inner::after\s*\{[^}]*box-shadow:\s*var\(--ipx-shadow-raised\);/s);
    expect(source).toMatch(
      /\.header\[data-condensed="true"\] \.inner\s*\{[^}]*border-radius:\s*var\(--ipx-radius-pill\);/s,
    );
    expect(source).toMatch(
      /\.primary a,\s*\.utility a\s*\{[^}]*border-radius:\s*var\(--ipx-radius-control\);/s,
    );
    expect(source).toMatch(/\.mobilePanel\s*\{[^}]*overscroll-behavior:\s*contain;/s);
    expect(source).toMatch(
      /@media \(forced-colors: active\)[\s\S]*?\.inner::before,[\s\S]*?border-color:\s*CanvasText;[\s\S]*?box-shadow:\s*none;/,
    );
  });

  it("uses the deep navy opening navigation on light routes", () => {
    const { container } = render(<SiteHeader />);

    expect(container.querySelector("[data-site-header]")).toHaveAttribute(
      "data-site-header-state",
      "navy",
    );
  });

  it("starts as the opaque navy navigation on Home before the scroll morph", () => {
    mocks.pathname.mockReturnValue("/");
    const { container } = render(<SiteHeader />);

    expect(container.querySelector("[data-site-header]")).toHaveAttribute(
      "data-site-header-state",
      "navy",
    );
  });
});
