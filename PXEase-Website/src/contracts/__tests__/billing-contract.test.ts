import { describe, expect, expectTypeOf, it } from "vitest";
import {
  BILLING_ENTITLEMENT_CHANGED_V1,
  BILLING_OFFER_KEYS,
  BILLING_TERMS,
  ENTITLEMENT_STATES,
  PADDLE_BILLING_EVENT_TYPES,
  type BillingEntitlementEventV1,
  type StartCheckoutCommand,
} from "../billing";
import type {
  ApplyBillingReconciliationCommand,
  BillingEventOwnerResolution,
  BillingReconciliationCandidate,
} from "../gateways/billing-repository";
import type { Sha256Digest } from "../shared";
import { SYNTHETIC_PADDLE_EVENTS } from "../../db/fixtures/events";

describe("billing contract", () => {
  it("freezes the launch offer and entitlement vocabularies", () => {
    expect(BILLING_OFFER_KEYS).toEqual(["personal", "pro", "business"]);
    expect(BILLING_TERMS).toEqual(["one_time", "monthly", "annual"]);
    expect(ENTITLEMENT_STATES).toEqual([
      "pending_payment",
      "paid_provisioning",
      "active",
      "past_due_grace",
      "cancel_scheduled",
      "expired",
      "refunded",
      "chargeback_hold",
      "revoked",
      "manual_review",
    ]);
    expect(BILLING_ENTITLEMENT_CHANGED_V1).toBe("billing.entitlement.changed.v1");
  });

  it("covers failure and chargeback warning normalizer inputs", () => {
    expect(PADDLE_BILLING_EVENT_TYPES).toContain("transaction.payment_failed");
    expect(PADDLE_BILLING_EVENT_TYPES).toContain("subscription.past_due");
    expect(PADDLE_BILLING_EVENT_TYPES).toContain("adjustment.updated");
  });

  it("keeps authoritative ownership out of verified Paddle ingress fixtures", () => {
    for (const event of SYNTHETIC_PADDLE_EVENTS) {
      expect(event).not.toHaveProperty("owner");
    }
  });

  it("carries licensing rights and distinct reconciliation evidence", () => {
    expectTypeOf<BillingEntitlementEventV1["entitlement"]>().toHaveProperty("validFrom");
    expectTypeOf<BillingEntitlementEventV1["entitlement"]>().toHaveProperty("currentMajorVersion");
    expectTypeOf<ApplyBillingReconciliationCommand["source"]["reconciliationRunId"]>().toBeString();
    expectTypeOf<StartCheckoutCommand["idempotencyKeyDigest"]>().toEqualTypeOf<Sha256Digest>();
    expectTypeOf<BillingReconciliationCandidate["providerCustomerId"]>().toEqualTypeOf<
      string | undefined
    >();
    expectTypeOf<Extract<BillingEventOwnerResolution, { disposition: "resolved" }>>()
      .toHaveProperty("currentProjection")
      .toEqualTypeOf<
        Extract<BillingEventOwnerResolution, { disposition: "resolved" }>["currentProjection"]
      >();
  });
});
