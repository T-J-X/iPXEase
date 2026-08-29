import { describe, expect, it } from "vitest";

import { createSafeProblem } from "@/lib/security/safe-problem";

import { entitlementStates } from "../__fixtures__/account-fixtures";
import {
  describeStepUp,
  formatAccountDateTime,
  formatBytes,
  getActionAnnouncement,
  getEntitlementPresentation,
  getSafeInternalPath,
  getSafeMaskedSecret,
  getSafeRevealedSecret,
} from "../presentation";

describe("account entitlement presentation", () => {
  it("has explicit copy and a non-colour label for every frozen state", () => {
    for (const state of entitlementStates) {
      const presentation = getEntitlementPresentation(state);

      expect(presentation.label.length).toBeGreaterThan(0);
      expect(presentation.summary.length).toBeGreaterThan(0);
      expect(["neutral", "positive", "warning", "danger"]).toContain(
        presentation.tone,
      );
    }
  });

  it("does not claim success for payment or provisioning states", () => {
    expect(getEntitlementPresentation("pending_payment").summary).toContain(
      "not been confirmed",
    );
    expect(getEntitlementPresentation("paid_provisioning").summary).toContain(
      "still reconciling",
    );
  });

  it("states that a trial starts with activation", () => {
    expect(getEntitlementPresentation("trial").summary).toContain(
      "first successful activation",
    );
  });
});

describe("licence-key masking defence", () => {
  it("allows a bounded masked label", () => {
    expect(getSafeMaskedSecret("MASK-••••-TAIL")).toBe("MASK-••••-TAIL");
  });

  it("fails closed for an unmasked value", () => {
    expect(getSafeMaskedSecret("UNMASKED-SENTINEL")).toBe("Key unavailable");
  });

  it("fails closed for control characters or oversized input", () => {
    expect(getSafeMaskedSecret("MASK-••••\n-TAIL")).toBe("Key unavailable");
    expect(getSafeMaskedSecret(`MASK-••••-${"X".repeat(80)}`)).toBe(
      "Key unavailable",
    );
  });

  it("bounds revealed values before they can enter the DOM", () => {
    expect(getSafeRevealedSecret("printable-test-sentinel")).toBe(
      "printable-test-sentinel",
    );
    expect(getSafeRevealedSecret("line\nbreak")).toBeNull();
    expect(getSafeRevealedSecret("x".repeat(257))).toBeNull();
  });
});

describe("safe action navigation", () => {
  it("allows a plain same-origin path", () => {
    expect(getSafeInternalPath("/release-notes/1.0")).toBe(
      "/release-notes/1.0",
    );
  });

  it("rejects external, protocol-relative and backslash paths", () => {
    expect(getSafeInternalPath("https://example.invalid")).toBeNull();
    expect(getSafeInternalPath("//example.invalid/path")).toBeNull();
    expect(getSafeInternalPath("/safe\\unexpected")).toBeNull();
  });
});

describe("action announcements", () => {
  it("adds the exact step-up requirement", () => {
    expect(describeStepUp("fresh_auth_and_mfa")).toContain(
      "multi-factor authentication",
    );
    const problem = createSafeProblem(
      "fresh_auth_required",
      "synthetic-request-reference",
    );
    expect(
      getActionAnnouncement({
        state: "fresh_auth_required",
        requestId: problem.requestId,
        problem,
      }),
    ).toContain("Confirm it is you");
  });

  it("returns safe server copy for errors", () => {
    const problem = createSafeProblem(
      "internal_error",
      "synthetic-request-reference",
    );
    expect(
      getActionAnnouncement({
        state: "error",
        requestId: problem.requestId,
        problem,
      }),
    ).toContain("Something went wrong");
  });
});

describe("locale-aware formatting", () => {
  it("handles absent and invalid dates", () => {
    expect(formatAccountDateTime(null)).toBe("Not available");
    expect(formatAccountDateTime("not-a-date")).toBe("Not available");
  });

  it("formats byte counts without hard-coded grouping", () => {
    expect(formatBytes(999, "en-GB")).toBe("999 bytes");
    expect(formatBytes(12_500, "en-GB")).toBe("12.5 kB");
    expect(formatBytes(-1, "en-GB")).toBe("Size unavailable");
  });
});
