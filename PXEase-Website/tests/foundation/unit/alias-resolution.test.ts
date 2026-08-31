import { describe, expect, it } from "vitest";

import { resolveFoundationRuntimeMode } from "@/foundation/vendor-mode";

describe("direct unit project source alias", () => {
  it("resolves production modules from the repository source root", () => {
    expect(resolveFoundationRuntimeMode("fake")).toEqual({
      mode: "fake",
      usesFakeGateways: true,
    });
  });
});
