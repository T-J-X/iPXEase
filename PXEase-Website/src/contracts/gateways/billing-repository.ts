import type { AuditEvent } from "../audit";
import type {
  BillingEntitlementEventV1,
  BillingEntitlementTransitionReason,
  BillingOfferKey,
  BillingOfferSelection,
  BillingSummaryDto,
  BillingTerm,
  EntitlementId,
  EntitlementState,
  PaddleBillingEvent,
} from "../billing";
import type { WebhookEventRecord } from "../jobs";
import type { IsoDateTime, OwnerRef, RequestId, Sha256Digest, WebhookEventId } from "../shared";

export interface BillingProjectionCursor {
  readonly sourceOccurredAt: IsoDateTime;
  readonly sourceResourceUpdatedAt?: IsoDateTime;
  readonly sourceEventId: string;
}

export interface BillingCheckoutReservation {
  readonly correlationId: string;
  readonly owner: OwnerRef;
  readonly offer: BillingOfferSelection;
  readonly idempotencyKeyDigest: Sha256Digest;
  readonly state: "reserved" | "ready" | "pending_reconciliation" | "completed" | "manual_review";
  readonly providerTransactionId?: string;
  readonly checkoutReference?: string;
  readonly createdAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
}

export type BillingEventOwnerResolution =
  | Readonly<{
      disposition: "resolved";
      owner: OwnerRef;
      offer: BillingOfferSelection | null;
      evidence: "checkout_correlation" | "customer" | "subscription" | "transaction";
    }>
  | Readonly<{
      disposition: "not_found" | "conflict";
      supportReference: string;
    }>;

export interface BillingEntitlementPolicyProjection {
  readonly plan: BillingOfferKey | null;
  readonly billingTerm: BillingTerm | null;
  readonly accessExpiresAt?: IsoDateTime;
  readonly offlineEntitlement: "allowed" | "not_allowed";
  readonly maxDevices: number;
}

export interface ApplyBillingProjectionCommand {
  readonly webhookEventId: WebhookEventId;
  readonly source: PaddleBillingEvent;
  readonly owner: OwnerRef;
  readonly entitlementId: EntitlementId;
  readonly previousState: EntitlementState | null;
  readonly targetState: EntitlementState;
  readonly transitionReason: BillingEntitlementTransitionReason;
  readonly policy: BillingEntitlementPolicyProjection;
  readonly expectedProjectionVersion: bigint;
  readonly cursor: BillingProjectionCursor;
  readonly reconciliationCursor: string;
  readonly outboxEvent: BillingEntitlementEventV1;
  readonly auditEvent: AuditEvent;
}

export type ApplyBillingProjectionResult =
  | Readonly<{
      disposition: "applied";
      resultingProjectionVersion: bigint;
      event: BillingEntitlementEventV1;
    }>
  | Readonly<{
      disposition: "duplicate" | "stale";
      resultingProjectionVersion: bigint;
    }>
  | Readonly<{
      disposition: "conflict";
      reason: "projection_version_changed" | "owner_mapping_changed" | "source_identity_conflict";
    }>;

export interface BillingReconciliationCandidate {
  readonly owner: OwnerRef;
  readonly entitlementId?: EntitlementId;
  readonly providerCustomerId: string;
  readonly providerSubscriptionId?: string;
  readonly providerTransactionId?: string;
  readonly checkoutCorrelationId?: string;
  readonly currentCursor?: BillingProjectionCursor;
  readonly reason:
    "scheduled" | "ambiguous_operation" | "webhook_gap" | "provider_drift" | "manual";
}

export interface ApplyBillingReconciliationCommand extends Omit<
  ApplyBillingProjectionCommand,
  "webhookEventId"
> {
  readonly reconciliationCheckedAt: IsoDateTime;
}

/** Query methods always receive a trusted owner derived from the principal. */
export interface BillingQueryRepository {
  getSummary(owner: OwnerRef, requestId: RequestId): Promise<BillingSummaryDto>;
  listReconciliationCandidates(input: {
    readonly limit: number;
    readonly before: IsoDateTime;
  }): Promise<readonly BillingReconciliationCandidate[]>;
}

export interface BillingCheckoutRepository {
  reserveCheckout(input: {
    readonly owner: OwnerRef;
    readonly offer: BillingOfferSelection;
    readonly idempotencyKeyDigest: Sha256Digest;
    readonly correlationId: string;
    readonly createdAt: IsoDateTime;
    readonly expiresAt: IsoDateTime;
  }): Promise<Readonly<{ reservation: BillingCheckoutReservation; created: boolean }>>;
  markCheckoutReady(input: {
    readonly correlationId: string;
    readonly providerTransactionId: string;
    readonly checkoutReference: string;
  }): Promise<BillingCheckoutReservation | undefined>;
  markCheckoutForReconciliation(input: {
    readonly correlationId: string;
    readonly reasonCode: string;
  }): Promise<boolean>;
}

export interface BillingWebhookRepository {
  claimVerifiedEvents(input: {
    readonly workerId: string;
    readonly limit: number;
    readonly leaseExpiresAt: IsoDateTime;
  }): Promise<readonly WebhookEventRecord[]>;
  resolveOwner(event: PaddleBillingEvent): Promise<BillingEventOwnerResolution>;
  markProcessed(id: WebhookEventId, processedAt: IsoDateTime): Promise<boolean>;
  markRetryable(input: {
    readonly id: WebhookEventId;
    readonly nextAttemptAt: IsoDateTime;
    readonly safeErrorCode: string;
  }): Promise<boolean>;
  markManualReview(input: {
    readonly id: WebhookEventId;
    readonly safeErrorCode: string;
  }): Promise<boolean>;
}

/** Projection mutation, outbox insert, and audit insert commit atomically. */
export interface BillingProjectionTransaction {
  applyAndEnqueue(command: ApplyBillingProjectionCommand): Promise<ApplyBillingProjectionResult>;
  applyReconciliation(
    command: ApplyBillingReconciliationCommand,
  ): Promise<ApplyBillingProjectionResult>;
}

/** Canonical lower-level W05 persistence port implemented by W16 at C1. */
export interface BillingStore
  extends
    BillingQueryRepository,
    BillingCheckoutRepository,
    BillingWebhookRepository,
    BillingProjectionTransaction {}
