import { describe, expect, it } from "vitest";

import { readCapabilitySwitches } from "./capability-switches";

describe("independent capability switches", () => {
  it("fails closed when values are missing or malformed", () => {
    const decisions = readCapabilitySwitches({
      IPXEASE_CHECKOUT_ENABLED: "TRUE",
      IPXEASE_DOWNLOADS_ENABLED: "false",
    });
    expect(decisions.checkout).toMatchObject({
      enabled: false,
      reason: "invalid",
    });
    expect(decisions.downloads).toMatchObject({
      enabled: false,
      reason: "disabled",
    });
    expect(decisions.licensing).toMatchObject({
      enabled: false,
      reason: "disabled",
    });
  });

  it("allows each capability to be disabled independently", () => {
    const decisions = readCapabilitySwitches({
      IPXEASE_CHECKOUT_ENABLED: "true",
      IPXEASE_DOWNLOADS_ENABLED: "false",
      IPXEASE_LICENSING_ENABLED: "true",
    });
    expect(decisions.checkout.enabled).toBe(true);
    expect(decisions.downloads.enabled).toBe(false);
    expect(decisions.licensing.enabled).toBe(true);
  });
});
