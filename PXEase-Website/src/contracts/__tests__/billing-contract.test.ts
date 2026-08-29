import { describe, expect, it } from "vitest";
import {
  BILLING_ENTITLEMENT_CHANGED_V1,
  BILLING_OFFER_KEYS,
  BILLING_TERMS,
  ENTITLEMENT_STATES,
  PADDLE_BILLING_EVENT_TYPES,
} from "../billing";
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
});
