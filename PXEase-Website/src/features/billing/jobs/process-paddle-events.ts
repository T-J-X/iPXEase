/* oxlint-disable eslint/no-await-in-loop -- bounded sequential processing preserves per-owner event ordering */
import { transitionForPaddleEvent } from "../domain/entitlement";
import type { BillingDependencies } from "../application/ports";

export interface ProcessPaddleEventsResult {
  claimed: number;
  applied: number;
  staleOrDuplicate: number;
  ignored: number;
  manualReview: number;
  retryableFailures: number;
}

/**
 * W20 calls this processor from its durable job route. The store claim must use
 * FOR UPDATE SKIP LOCKED; projection + version check + outbox enqueue is one DB
 * transaction. No Paddle API request happens inside that transaction.
 */
export async function processPaddleEvents(
  dependencies: BillingDependencies,
  input: { workerId: string; limit?: number },
): Promise<ProcessPaddleEventsResult> {
  const events = await dependencies.store.claimPaddleEvents({
    workerId: input.workerId,
    limit: Math.min(Math.max(input.limit ?? 50, 1), 100),
  });
  const result: ProcessPaddleEventsResult = {
    claimed: events.length,
    applied: 0,
    staleOrDuplicate: 0,
    ignored: 0,
    manualReview: 0,
    retryableFailures: 0,
  };

  for (const event of events) {
    try {
      const transition = transitionForPaddleEvent(event);
      if (transition === null) {
        await dependencies.store.markPaddleEventProcessed(event.eventId);
        result.ignored += 1;
        continue;
      }
      const owner = await dependencies.store.resolveEventOwner(event);
      if (owner.state !== "resolved") {
        await dependencies.store.markPaddleEventForManualReview({
          eventId: event.eventId,
          supportReference: owner.supportReference,
        });
        result.manualReview += 1;
        continue;
      }
      if (
        (owner.offer === null || owner.offerEvidence !== "event") &&
        transition.reason === "payment_completed"
      ) {
        await dependencies.store.markPaddleEventForManualReview({
          eventId: event.eventId,
          supportReference: `catalogue-${event.eventId}`,
        });
        result.manualReview += 1;
        continue;
      }
      if (
        owner.offer !== null &&
        ((owner.offer.offerKey === "business" && owner.organisationId === null) ||
          (owner.offer.offerKey !== "business" && owner.organisationId !== null))
      ) {
        await dependencies.store.markPaddleEventForManualReview({
          eventId: event.eventId,
          supportReference: `owner-policy-${event.eventId}`,
        });
        result.manualReview += 1;
        continue;
      }
      const graceEndsAt =
        transition.entitlementState === "past_due_grace"
          ? new Date(
              Date.parse(event.occurredAt) + dependencies.pastDueGraceSeconds * 1_000,
            ).toISOString()
          : null;
      const applied = await dependencies.store.applyProjectionAndEnqueue({
        event,
        accountId: owner.accountId,
        organisationId: owner.organisationId,
        offer: owner.offer,
        currentProjection: owner.currentProjection,
        entitlementState: transition.entitlementState,
        subscriptionStatus: transition.subscriptionStatus,
        transitionReason: transition.reason,
        graceEndsAt,
      });
      await dependencies.store.markPaddleEventProcessed(event.eventId);
      if (applied.state === "applied") result.applied += 1;
      else result.staleOrDuplicate += 1;
    } catch {
      if (event.attemptCount >= 12) {
        await dependencies.store.markPaddleEventForManualReview({
          eventId: event.eventId,
          supportReference: dependencies.requests.requestId(),
        });
        dependencies.telemetry.error("billing.webhook_projection_exhausted", {
          eventType: event.eventType,
          attemptCount: event.attemptCount,
        });
        result.manualReview += 1;
        continue;
      }
      const retrySeconds = Math.min(2 ** Math.min(event.attemptCount, 8) * 5, 1_800);
      await dependencies.store.markPaddleEventRetryableFailure({
        eventId: event.eventId,
        retryAt: new Date(dependencies.clock.now().getTime() + retrySeconds * 1_000).toISOString(),
        supportReference: dependencies.requests.requestId(),
      });
      dependencies.telemetry.error("billing.webhook_projection_failed", {
        eventType: event.eventType,
        attemptCount: event.attemptCount,
      });
      result.retryableFailures += 1;
    }
  }
  return result;
}
