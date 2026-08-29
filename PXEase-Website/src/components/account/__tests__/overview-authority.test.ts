import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { AccountEntitlementOverview } from "@/features/billing/public/get-account-entitlement-overview";

import { authoritativePresentationState } from "../server/overview-presentation";

function overview(
  entitlementState: AccountEntitlementOverview["entitlementState"],
): AccountEntitlementOverview {
  return {
    accessEndsAt: null,
    cancellationEffectiveAt: null,
    entitlement: { state: "not_entitled" },
    entitlementState,
    graceEndsAt: null,
    plan: null,
  };
}

describe("authoritative account entitlement presentation", () => {
  it("does not let a licence trial override restrictive W16 states", () => {
    for (const state of [
      "expired",
      "refunded",
      "revoked",
      "past_due_grace",
      "cancel_scheduled",
    ] as const) {
      expect(authoritativePresentationState(overview(state), true)).toBe(state);
    }
  });

  it("uses a trial label only for an authoritative active entitlement", () => {
    expect(authoritativePresentationState(overview("active"), true)).toBe(
      "trial",
    );
    expect(authoritativePresentationState(overview(null), true)).toBeNull();
  });
});
