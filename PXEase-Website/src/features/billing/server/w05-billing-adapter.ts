import { createHash } from "node:crypto";

import type {
  BillingCurrentEntitlementProjection,
  BillingReconciliationEvidence,
} from "@/contracts/gateways/billing-repository";
import type { IsoDateTime, Sha256Digest } from "@/contracts/shared";

import type { BillingEnvironment, EntitlementProjection } from "../domain/types";
import type { PaddleSubscriptionSnapshot, PaddleTransactionSnapshot } from "../application/ports";

function sha256(value: string): Sha256Digest {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- createHash emits a 64-character SHA-256 hex digest
  return createHash("sha256").update(value, "utf8").digest("hex") as Sha256Digest;
}

function isIsoDateTime(value: string): boolean {
  return (
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(value) &&
    Number.isFinite(Date.parse(value))
  );
}

function isoDateTime(value: string): IsoDateTime {
  if (!isIsoDateTime(value)) {
    throw new TypeError("Invalid trusted billing timestamp");
  }
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated ISO date-time branding boundary
  return value as IsoDateTime;
}

/** Hashes trusted request metadata; request correlation is never idempotency. */
export function digestTrustedBillingIdempotencyKey(value: string): Sha256Digest {
  if (value.length < 16 || value.length > 512) {
    throw new TypeError("Invalid trusted billing idempotency key");
  }
  return sha256(value);
}

/** Exact W16 projection -> W05 optimistic-concurrency snapshot mapping. */
export function toBillingCurrentEntitlementProjection(
  projection: EntitlementProjection | null,
): BillingCurrentEntitlementProjection | null {
  if (projection === null) return null;
  return {
    entitlementId: projection.entitlementId,
    state: projection.state,
    projectionVersion: projection.projectionVersion,
    validFrom: isoDateTime(projection.validFrom),
    currentMajorVersion: projection.currentMajorVersion,
    cursor: {
      sourceOccurredAt: isoDateTime(projection.sourceCursor.occurredAt),
      ...(projection.sourceCursor.resourceUpdatedAt === null
        ? {}
        : {
            sourceResourceUpdatedAt: isoDateTime(projection.sourceCursor.resourceUpdatedAt),
          }),
      sourceEventId: projection.sourceCursor.eventId,
    },
  };
}

function reconciliationSnapshot(input: {
  subscription: PaddleSubscriptionSnapshot | null;
  transaction: PaddleTransactionSnapshot | null;
}): {
  resourceType: "subscription" | "transaction";
  resourceId: string;
  version: string;
  digestInput: string;
} {
  if (input.subscription !== null) {
    const snapshot = input.subscription;
    return {
      resourceType: "subscription",
      resourceId: snapshot.vendorSubscriptionId,
      version: snapshot.version,
      digestInput: JSON.stringify({
        resourceType: "subscription",
        resourceId: snapshot.vendorSubscriptionId,
        customerId: snapshot.vendorCustomerId,
        status: snapshot.status,
        version: snapshot.version,
        priceIds: snapshot.vendorPriceIds.toSorted(),
        nextBilledAt: snapshot.nextBilledAt,
        currentPeriodEndsAt: snapshot.currentPeriodEndsAt,
        cancellationEffectiveAt: snapshot.cancellationEffectiveAt,
      }),
    };
  }
  if (input.transaction !== null) {
    const snapshot = input.transaction;
    return {
      resourceType: "transaction",
      resourceId: snapshot.vendorTransactionId,
      version: snapshot.version,
      digestInput: JSON.stringify({
        resourceType: "transaction",
        resourceId: snapshot.vendorTransactionId,
        customerId: snapshot.vendorCustomerId,
        subscriptionId: snapshot.vendorSubscriptionId,
        status: snapshot.status,
        version: snapshot.version,
        priceIds: snapshot.vendorPriceIds.toSorted(),
      }),
    };
  }
  throw new TypeError("Billing reconciliation requires provider evidence");
}

/** Creates distinct provider-read evidence; this never fabricates a webhook. */
export function createBillingReconciliationEvidence(input: {
  environment: BillingEnvironment;
  reconciliationRunId: string;
  observedAt: string;
  subscription: PaddleSubscriptionSnapshot | null;
  transaction: PaddleTransactionSnapshot | null;
}): BillingReconciliationEvidence {
  const snapshot = reconciliationSnapshot(input);
  const updatedAt = isIsoDateTime(snapshot.version) ? isoDateTime(snapshot.version) : null;
  return {
    provider: "paddle",
    environment: input.environment,
    reconciliationRunId: input.reconciliationRunId,
    sourceId: snapshot.resourceId,
    observedAt: isoDateTime(input.observedAt),
    resourceType: snapshot.resourceType,
    resourceId: snapshot.resourceId,
    ...(updatedAt === null ? {} : { resourceUpdatedAt: updatedAt }),
    snapshotDigest: sha256(snapshot.digestInput),
  };
}
