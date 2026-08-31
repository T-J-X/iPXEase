import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import MarketingLayout from "@/app/(marketing)/layout";
import DownloadLayout from "@/app/download/layout";
import ReleaseNotesLayout from "@/app/release-notes/layout";
import { footerNavigation, resolveRoutePath } from "@/content/routes";

import { SiteFooter } from "./SiteFooter";

describe("SiteFooter", () => {
  it("renders the canonical public footer navigation and release boundary", () => {
    render(<SiteFooter />);

    const footer = screen.getByRole("contentinfo");
    const navigation = within(footer).getByRole("navigation", { name: "Footer" });

    for (const group of footerNavigation) {
      expect(within(navigation).getByRole("heading", { name: group.label })).toBeVisible();
      for (const link of group.links) {
        expect(within(navigation).getByRole("link", { name: link.label })).toHaveAttribute(
          "href",
          resolveRoutePath(link.routeId),
        );
      }
    }

    expect(within(footer).getByText("Release information")).toBeVisible();
    expect(
      within(footer).getByRole("link", { name: "Check current availability" }),
    ).toHaveAttribute("href", "/download");
    expect(
      within(footer).getByText(
        "The Download page is the authority for public-release state and artifact evidence.",
      ),
    ).toBeVisible();
    expect(footer).not.toHaveTextContent("prepared media");
    expect(footer).not.toHaveTextContent("network-boot services");
    expect(footer).not.toHaveTextContent("session evidence");
    expect(within(footer).getByRole("link", { name: "IPXEase home" })).toHaveAttribute("href", "/");
  });

  it("composes the footer only into public marketing and release route groups", () => {
    for (const Layout of [MarketingLayout, DownloadLayout, ReleaseNotesLayout]) {
      const { unmount } = render(
        <Layout>
          <main>Route content</main>
        </Layout>,
      );
      expect(screen.getByRole("contentinfo")).toBeInTheDocument();
      unmount();
    }

    const rootLayout = readFileSync(resolve(process.cwd(), "src/app/layout.tsx"), "utf8");
    expect(rootLayout).not.toContain("SiteFooter");
    expect(rootLayout).toContain("SiteHeader");
  });
});
