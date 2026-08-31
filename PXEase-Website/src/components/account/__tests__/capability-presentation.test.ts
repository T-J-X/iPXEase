import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { LaunchOfferCode } from "@/features/billing/public/offer-selection";
import { getSensitiveResponsePolicy } from "@/lib/security/cache-policy";

import { toBillingViewModel } from "../server/billing-presentation";
import { toLicencePageModel } from "../server/licensing-presentation";

function billingModel(
  allowedPlanChangeOfferCodes: readonly LaunchOfferCode[],
  canPreviewPlanChange = true,
) {
  return toBillingViewModel(
    {
      state: "ready",
      summary: {
        capabilities: {
          allowedPlanChangeOfferCodes,
          canOpenCustomerPortal: true,
          canPreviewCancellation: true,
          canPreviewPlanChange,
        },
        cancellationEffectiveAt: null,
        currentPeriodEndsAt: "2030-02-15T10:30:00.000Z",
        lastReconciledAt: "2030-01-15T10:30:00.000Z",
        nextBilledAt: "2030-02-15T10:30:00.000Z",
        plan: {
          billingTerm: "monthly",
          displayName: "Current plan",
          offerKey: "pro",
        },
        recurringTotal: {
          cadence: "month",
          formattedTotal: "£10.00",
          taxDisclosure: "Tax included",
        },
        subscriptionStatus: "active",
      },
    },
    { items: [], nextCursor: null, source: "projection", state: "ready" },
    {
      generatedAt: "2030-01-15T10:30:00.000Z",
      locale: "en-GB",
      offers: [
        {
          annualComparison: null,
          availability: "available",
          billingTerm: "annual",
          cadence: "year",
          currencyCode: "GBP",
          displayName: "Candidate plan",
          formattedTotal: "£100.00",
          offerKey: "pro",
          priceQualifier: "exact",
          taxDisclosure: { inclusive: true, label: "Tax included" },
        },
      ],
      source: "paddle",
      state: "success",
    },
    {
      overview: {
        accessEndsAt: null,
        cancellationEffectiveAt: null,
        entitlement: { state: "active" },
        entitlementState: "active",
        graceEndsAt: null,
        plan: {
          billingTerm: "monthly",
          displayName: "Current plan",
          offerKey: "pro",
        },
      },
      state: "ready",
    },
  );
}

describe("principal-scoped capability presentation", () => {
  it("uses W17's distinct principal-scoped licence capabilities", () => {
    const result = toLicencePageModel(
      {
        data: {
          capabilities: {
            canReveal: true,
            canRevoke: true,
            canRotate: true,
          },
          responsePolicy: getSensitiveResponsePolicy("account"),
          summary: {
            activeDevices: 1,
            expiresAt: null,
            issuedAt: "2030-01-15T10:30:00.000Z",
            lastReconciledAt: "2030-01-15T10:30:00.000Z",
            licenceId: "opaque-licence-reference",
            maskedKey: "MASK-••••-TAIL",
            maxDevices: 2,
            offlineAccess: true,
            plan: "pro",
            provisioningMessage: null,
            state: "active",
            updateCoverageEndsAt: null,
          },
        },
        requestId: "synthetic-licence-summary",
        state: "success",
      },
      "/account/licence",
    );

    expect(result.state).toBe("ready");
    if (result.state !== "ready") {
      throw new Error("Expected the synthetic licence model to be ready.");
    }
    expect(result.model.revealAllowed).toBe(true);
    expect(result.model.rotateAllowed).toBe(true);
  });

  it("keeps public offers disabled without an account target allowlist", () => {
    const model = billingModel([]);

    expect(model.canChangePlan).toBe(false);
    expect(model.planChangeOptions).toHaveLength(1);
    expect(model.planChangeOptions[0]?.disabled).toBe(true);
  });

  it("enables only an exact server-allowed plan target", () => {
    const model = billingModel(["pro:annual"]);

    expect(model.canChangePlan).toBe(true);
    expect(model.planChangeOptions).toHaveLength(1);
    expect(model.planChangeOptions[0]).toMatchObject({
      disabled: false,
      value: "pro:annual",
    });
  });

  it("fails closed when the coarse plan-change capability is false", () => {
    const model = billingModel(["pro:annual"], false);

    expect(model.canChangePlan).toBe(false);
    expect(model.planChangeOptions[0]?.disabled).toBe(true);
  });
});
