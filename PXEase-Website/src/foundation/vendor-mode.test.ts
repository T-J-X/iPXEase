import { describe, expect, it } from "vitest";

import { resolveFoundationRuntimeMode } from "./vendor-mode";

describe("resolveFoundationRuntimeMode", () => {
  it("keeps local development fake-backed by default", () => {
    expect(resolveFoundationRuntimeMode("fake")).toEqual({
      mode: "fake",
      usesFakeGateways: true,
    });
  });

  it.each(["sandbox", "live"] as const)("does not label %s gateways as fake", (mode) => {
    expect(resolveFoundationRuntimeMode(mode).usesFakeGateways).toBe(false);
  });
});
