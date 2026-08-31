import { describe, expect, it } from "vitest";

import { resolveFoundationRuntimeMode } from "@/foundation/vendor-mode";

describe("direct contract project source alias", () => {
  it("resolves production modules from the repository source root", () => {
    expect(resolveFoundationRuntimeMode("live")).toEqual({
      mode: "live",
      usesFakeGateways: false,
    });
  });
});
