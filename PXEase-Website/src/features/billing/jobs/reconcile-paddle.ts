/* oxlint-disable eslint/no-await-in-loop -- bounded sequential reads prevent vendor and database fan-out */
import type {
  BillingDependencies,
  PaddleSubscriptionSnapshot,
  PaddleTransactionSnapshot,
} from "../application/ports";
import type { BillingSubscriptionStatus, EntitlementState } from "../domain/types";
import { createBillingReconciliationEvidence } from "../server/w05-billing-adapter";

export interface ReconcilePaddleResult {
  inspected: number;
  converged: number;
  unchanged: number;
  failed: number;
}

function reconciliationTarget(input: {
  subscription: PaddleSubscriptionSnapshot | null;
  transaction: PaddleTransactionSnapshot | null;
  offerMapped: boolean;
}): {
  entitlementState: EntitlementState;
  subscriptionStatus: BillingSubscriptionStatus;
} {
  if (input.subscription !== null) {
    if (!input.offerMapped) {
      return {
        entitlementState: "manual_review",
        subscriptionStatus: "manual_review",
      };
    }
    switch (input.subscription.status) {
      case "active":
        return input.subscription.cancellationEffectiveAt === null
          ? { entitlementState: "active", subscriptionStatus: "active" }
          : {
              entitlementState: "cancel_scheduled",
              subscriptionStatus: "active",
            };
      case "past_due":
        return {
          entitlementState: "past_due_grace",
          subscriptionStatus: "past_due",
        };
      case "canceled":
        return {
          entitlementState: "expired",
          subscriptionStatus: "canceled",
        };
      default:
        return {
          entitlementState: "manual_review",
          subscriptionStatus: "manual_review",
        };
    }
  }
  if (input.transaction?.status === "completed") {
    return input.offerMapped
      ? {
          entitlementState: "paid_provisioning",
          subscriptionStatus: "none",
        }
      : {
          entitlementState: "manual_review",
          subscriptionStatus: "manual_review",
        };
  }
  return { entitlementState: "pending_payment", subscriptionStatus: "none" };
}

/** Scheduled/nightly and operator-invoked through W20's protected job seam. */
export async function reconcilePaddle(
  dependencies: BillingDependencies,
  input: { limit?: number },
): Promise<ReconcilePaddleResult> {
  const candidates = await dependencies.store.listReconciliationCandidates({
    limit: Math.min(Math.max(input.limit ?? 100, 1), 500),
  });
  const result: ReconcilePaddleResult = {
    inspected: candidates.length,
    converged: 0,
    unchanged: 0,
    failed: 0,
  };

  for (const candidate of candidates) {
    try {
      const vendorSubscription =
        candidate.vendorSubscriptionId === undefined
          ? null
          : await dependencies.paddle.getSubscription({
              vendorSubscriptionId: candidate.vendorSubscriptionId,
            });
      const vendorTransaction =
        candidate.vendorTransactionId === undefined && candidate.checkoutCorrelationId === undefined
          ? null
          : await dependencies.paddle.findTransaction({
              vendorCustomerId: candidate.vendorCustomerId ?? null,
              vendorTransactionId: candidate.vendorTransactionId ?? null,
              checkoutCorrelationId: candidate.checkoutCorrelationId ?? null,
            });
      if (vendorSubscription === null && vendorTransaction === null) {
        result.unchanged += 1;
        continue;
      }
      const offers = await dependencies.catalogue.launchOffers(
        dependencies.catalogue.supportedLocales()[0] ?? "en-GB",
      );
      const observedPriceIds = new Set(
        vendorSubscription?.vendorPriceIds ?? vendorTransaction?.vendorPriceIds ?? [],
      );
      const offer =
        offers.find((candidateOffer) => observedPriceIds.has(candidateOffer.vendorPriceId)) ?? null;
      const checkedAt = dependencies.clock.now().toISOString();
      const target = reconciliationTarget({
        subscription: vendorSubscription,
        transaction: vendorTransaction,
        offerMapped: offer !== null,
      });
      const graceEndsAt =
        target.entitlementState === "past_due_grace"
          ? new Date(Date.parse(checkedAt) + dependencies.pastDueGraceSeconds * 1_000).toISOString()
          : null;
      const reconciliationCursor = dependencies.ids.next("reconcile");
      const applied = await dependencies.store.applyReconciliation({
        candidate,
        vendorSubscription,
        vendorTransaction,
        offer,
        ...target,
        graceEndsAt,
        checkedAt,
        reconciliationCursor,
        source: createBillingReconciliationEvidence({
          environment: dependencies.paddle.environment,
          reconciliationRunId: reconciliationCursor,
          observedAt: checkedAt,
          subscription: vendorSubscription,
          transaction: vendorTransaction,
        }),
      });
      if (applied.state === "applied") result.converged += 1;
      else result.unchanged += 1;
    } catch {
      dependencies.telemetry.error("billing.reconciliation_failed", {
        reason: candidate.reason,
        environment: dependencies.paddle.environment,
      });
      result.failed += 1;
    }
  }
  return result;
}
