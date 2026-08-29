import type {
  BillingSubscriptionStatus,
  EntitlementState,
  NormalizedPaddleEvent,
} from "./types";

export interface EntitlementTransition {
  entitlementState: EntitlementState;
  subscriptionStatus: BillingSubscriptionStatus;
  reason:
    | "payment_completed"
    | "subscription_changed"
    | "subscription_past_due"
    | "subscription_canceled"
    | "refund"
    | "chargeback"
    | "manual_review";
}

function manualReviewTransition(): EntitlementTransition {
  return {
    entitlementState: "manual_review",
    subscriptionStatus: "manual_review",
    reason: "manual_review",
  };
}

export function transitionForPaddleEvent(
  event: NormalizedPaddleEvent,
): EntitlementTransition | null {
  switch (event.eventType) {
    case "transaction.completed":
    case "transaction.paid":
      return {
        entitlementState: "paid_provisioning",
        subscriptionStatus:
          event.resource.subscriptionId === null ? "none" : "active",
        reason: "payment_completed",
      };
    case "subscription.activated":
    case "subscription.created":
    case "subscription.resumed":
      return event.resource.status === "active"
        ? {
            entitlementState: "active",
            subscriptionStatus: "active",
            reason: "subscription_changed",
          }
        : manualReviewTransition();
    case "subscription.updated": {
      switch (event.resource.status) {
        case "active":
          return event.resource.scheduledChangeAction === "cancel"
            ? {
                entitlementState: "cancel_scheduled",
                subscriptionStatus: "active",
                reason: "subscription_changed",
              }
            : {
                entitlementState: "active",
                subscriptionStatus: "active",
                reason: "subscription_changed",
              };
        case "past_due":
          return {
            entitlementState: "past_due_grace",
            subscriptionStatus: "past_due",
            reason: "subscription_past_due",
          };
        case "canceled":
          return {
            entitlementState: "expired",
            subscriptionStatus: "canceled",
            reason: "subscription_canceled",
          };
        default:
          return manualReviewTransition();
      }
    }
    case "subscription.past_due":
      return {
        entitlementState: "past_due_grace",
        subscriptionStatus: "past_due",
        reason: "subscription_past_due",
      };
    case "transaction.past_due":
    case "transaction.payment_failed":
      return event.resource.subscriptionId === null
        ? {
            entitlementState: "pending_payment",
            subscriptionStatus: "none",
            reason: "subscription_past_due",
          }
        : {
            entitlementState: "past_due_grace",
            subscriptionStatus: "past_due",
            reason: "subscription_past_due",
          };
    case "subscription.canceled":
      return {
        entitlementState: "expired",
        subscriptionStatus: "canceled",
        reason: "subscription_canceled",
      };
    case "adjustment.created":
    case "adjustment.updated": {
      if (
        event.resource.adjustmentAction === "chargeback" ||
        event.resource.adjustmentAction === "chargeback_warning"
      ) {
        return {
          entitlementState: "chargeback_hold",
          subscriptionStatus: "manual_review",
          reason: "chargeback",
        };
      }
      if (event.resource.status !== "approved") return null;
      if (
        event.resource.adjustmentAction === "refund" &&
        event.resource.adjustmentType === "full"
      ) {
        return {
          entitlementState: "refunded",
          subscriptionStatus:
            event.resource.subscriptionId === null ? "none" : "manual_review",
          reason: "refund",
        };
      }
      return {
        entitlementState: "manual_review",
        subscriptionStatus: "manual_review",
        reason: "manual_review",
      };
    }
    default:
      return null;
  }
}

/**
 * Guards the account aggregate across independent Paddle resources. Resource
 * versions are compared separately by the store; these rules prevent a newer
 * transaction notification from semantically regressing a mature entitlement.
 */
export function entitlementTransitionMayApply(input: {
  current: EntitlementState | null;
  next: EntitlementState;
  eventType: string;
  reason: EntitlementTransition["reason"] | "reconciliation";
}): boolean {
  if (input.current === null || input.current === input.next) return true;
  if (
    input.next === "paid_provisioning" &&
    [
      "active",
      "past_due_grace",
      "cancel_scheduled",
      "expired",
      "refunded",
      "chargeback_hold",
      "revoked",
    ].includes(input.current)
  ) {
    return false;
  }
  if (input.next === "pending_payment" && input.current !== "pending_payment") {
    return false;
  }
  if (
    ["refunded", "chargeback_hold", "revoked"].includes(input.current) &&
    input.reason !== "reconciliation" &&
    input.reason !== "manual_review"
  ) {
    if (input.current === "refunded" && input.next === "chargeback_hold")
      return true;
    return false;
  }
  if (
    input.current === "expired" &&
    input.next === "active" &&
    input.eventType !== "subscription.resumed" &&
    input.reason !== "reconciliation"
  ) {
    return false;
  }
  return true;
}
