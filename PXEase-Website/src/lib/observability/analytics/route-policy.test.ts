import { describe, expect, it } from "vitest";

import { classifyPublicTelemetryPath, filterPublicTelemetryEvent } from "./route-policy";

describe("public telemetry route policy", () => {
  it.each(["/account", "/login", "/api/health/live", "/support/contact", "/unknown-personal-path"])(
    "excludes sensitive and unknown route %s",
    (pathname) => {
      expect(classifyPublicTelemetryPath(pathname).allowed).toBe(false);
    },
  );

  it("maps release notes to a low-cardinality template", () => {
    expect(classifyPublicTelemetryPath("/release-notes/2.4.1")).toEqual({
      allowed: true,
      route: "/release-notes/[slug]",
    });
  });

  it.each([
    "pricing",
    "//product",
    ["/product%", "2F", "private"].join(""),
    ["/product", "private"].join(String.fromCharCode(92)),
  ])("rejects malformed pathname %s", (pathname) => {
    expect(classifyPublicTelemetryPath(pathname)).toEqual({ allowed: false });
  });

  it("normalizes root and one trailing slash without widening the allowlist", () => {
    expect(classifyPublicTelemetryPath("/")).toEqual({
      allowed: true,
      route: "/",
    });
    expect(classifyPublicTelemetryPath("/product/")).toEqual({
      allowed: true,
      route: "/product",
    });
  });

  it("removes query data before sending an allowed event", () => {
    expect(
      filterPublicTelemetryEvent(
        {
          type: "pageview",
          url: "https://ipxease.test/pricing?email=person@example.com",
        },
        "https://ipxease.test",
      ),
    ).toEqual({ type: "pageview", url: "https://ipxease.test/pricing" });
  });

  it("rejects cross-origin and sensitive events", () => {
    expect(
      filterPublicTelemetryEvent(
        { type: "pageview", url: "https://tracker.test/product" },
        "https://ipxease.test",
      ),
    ).toBeNull();
    expect(
      filterPublicTelemetryEvent(
        { type: "pageview", url: "https://ipxease.test/account" },
        "https://ipxease.test",
      ),
    ).toBeNull();
  });

  it("rewrites an existing route field and rejects malformed URLs", () => {
    expect(
      filterPublicTelemetryEvent(
        {
          route: "/release-notes/private-value",
          url: "/release-notes/2.4.1",
        },
        "https://ipxease.test",
      ),
    ).toEqual({
      route: "/release-notes/[slug]",
      url: "https://ipxease.test/release-notes/[slug]",
    });
    expect(filterPublicTelemetryEvent({ url: "/product" }, "not an origin")).toBeNull();
  });
});
