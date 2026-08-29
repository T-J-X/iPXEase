import { describe, expect, it } from "vitest";

import { resolveFoundationRuntimeMode } from "@/foundation/vendor-mode";

describe("direct integration project source alias", () => {
  it("resolves production modules from the repository source root", () => {
    expect(resolveFoundationRuntimeMode("sandbox")).toEqual({
      mode: "sandbox",
      usesFakeGateways: false,
    });
  });
});
