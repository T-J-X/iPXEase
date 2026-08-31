import { describe, expect, it } from "vitest";

import { getPublicRouteNavigationModel } from "./public-route-navigation";

describe("public route navigation model", () => {
  it("keeps Home free of a redundant breadcrumb", () => {
    expect(getPublicRouteNavigationModel("/")).toBeNull();
  });

  it("maps product hierarchy and real section targets", () => {
    const model = getPublicRouteNavigationModel("/product");

    expect(model?.breadcrumbs).toEqual([{ href: "/", label: "Home" }, { label: "Product" }]);
    expect(model?.sections).toEqual([
      { id: "product-short-answer", label: "What it controls" },
      { id: "product-control-boundaries", label: "Boundaries" },
      { id: "profile-recipe-title", label: "Profiles" },
      { id: "windows-path-title", label: "Windows route" },
      { id: "product-dossier-title", label: "Requirements" },
    ]);
  });

  it("preserves parent hierarchy for nested support and release routes", () => {
    expect(getPublicRouteNavigationModel("/support/contact/")?.breadcrumbs).toEqual([
      { href: "/", label: "Home" },
      { href: "/support", label: "Support" },
      { label: "Contact Support" },
    ]);
    expect(getPublicRouteNavigationModel("/release-notes/14.1")?.breadcrumbs).toEqual([
      { href: "/", label: "Home" },
      { href: "/release-notes", label: "Release Notes" },
      { label: "Release 14.1" },
    ]);
  });

  it("uses a non-link legal parent where no legal index exists", () => {
    expect(getPublicRouteNavigationModel("/legal/privacy")?.breadcrumbs).toEqual([
      { href: "/", label: "Home" },
      { label: "Legal" },
      { label: "Privacy" },
    ]);
  });
});
