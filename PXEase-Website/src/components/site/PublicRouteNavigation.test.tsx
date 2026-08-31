import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { PublicRouteNavigation } from "./PublicRouteNavigation";

const mocks = vi.hoisted(() => ({
  pathname: vi.fn<() => string>(),
}));

vi.mock("next/navigation", () => ({ usePathname: mocks.pathname }));

describe("PublicRouteNavigation", () => {
  beforeEach(() => {
    mocks.pathname.mockReturnValue("/product");
    Object.defineProperty(window, "scrollY", { configurable: true, value: 0 });
  });

  it("renders a breadcrumb and one shared section navigation", () => {
    const { container } = render(<PublicRouteNavigation />);

    const breadcrumb = screen.getByRole("navigation", { name: "Breadcrumb" });
    expect(within(breadcrumb).getByRole("link", { name: "Home" })).toHaveAttribute("href", "/");
    expect(within(breadcrumb).getByText("Product")).toHaveAttribute("aria-current", "page");

    const sections = screen.getByRole("navigation", { name: "On this page" });
    expect(within(sections).getByRole("link", { name: "Profiles" })).toHaveAttribute(
      "href",
      "#profile-recipe-title",
    );
    expect(within(sections).getByRole("link", { name: "What it controls" })).toHaveAttribute(
      "aria-current",
      "location",
    );
    expect(container.querySelectorAll("[data-route-navigation]")).toHaveLength(1);
  });

  it("morphs into the sticky pill state after the opening scroll threshold", async () => {
    const { container } = render(<PublicRouteNavigation />);
    const sticky = container.querySelector("[data-route-navigation][data-condensed]");
    expect(sticky).toHaveAttribute("data-condensed", "false");

    Object.defineProperty(window, "scrollY", { configurable: true, value: 48 });
    fireEvent.scroll(window);
    await waitFor(() => expect(sticky).toHaveAttribute("data-condensed", "true"));

    Object.defineProperty(window, "scrollY", { configurable: true, value: 0 });
    fireEvent.scroll(window);
    await waitFor(() => expect(sticky).toHaveAttribute("data-condensed", "false"));
  });

  it("does not invent a breadcrumb on Home", () => {
    mocks.pathname.mockReturnValue("/");
    const { container } = render(<PublicRouteNavigation />);

    expect(container).toBeEmptyDOMElement();
    expect(screen.queryByRole("navigation", { name: "Breadcrumb" })).not.toBeInTheDocument();
  });
});
