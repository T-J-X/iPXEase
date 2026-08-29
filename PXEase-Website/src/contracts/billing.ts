import type { AuthenticatedPrincipal, PrincipalScopedQuery } from "./auth";
import type { CataloguePlanKey } from "./catalogue";
import type { ActionResult } from "./problem";
// cspell:words trialing

import type {
  CurrencyCode,
  IsoDateTime,
  MoneyMinor,
  OwnerRef,
  RequestId,
  Sha256Digest,
  UUID,
  VersionedProjection,
} from "./shared";

export type BillingCustomerId = UUID & { readonly __billingCustomerId: true };
export type TransactionId = UUID & { readonly __transactionId: true };
export type SubscriptionId = UUID & { readonly __subscriptionId: true };
export type EntitlementId = UUID & { readonly __entitlementId: true };
export type PaddleEnvironment = "sandbox" | "live";

export const BILLING_OFFER_KEYS = ["personal", "pro", "business"] as const;
export type BillingOfferKey = (typeof BILLING_OFFER_KEYS)[number];

export const BILLING_TERMS = ["one_time", "monthly", "annual"] as const;
export type BillingTerm = (typeof BILLING_TERMS)[number];

/** Only launch combinations backed by the frozen catalogue are representable. */
export type BillingOfferSelection =
  | Readonly<{ offerKey: "personal"; billingTerm: "one_time" }>
  | Readonly<{ offerKey: "pro"; billingTerm: "monthly" | "annual" }>
  | Readonly<{ offerKey: "business"; billingTerm: "annual" }>;

export const TRIAL_STATES = [
  "eligible",
  "pending_activation",
  "active",
  "expired",
  "converted",
  "revoked",
] as const;
export type TrialState = (typeof TRIAL_STATES)[number];

export const TRANSACTION_STATES = [
  "draft",
  "ready",
  "billed",
  "paid",
  "completed",
  "canceled",
  "past_due",
  "partially_refunded",
  "refunded",
  "chargeback",
] as const;
export type TransactionState = (typeof TRANSACTION_STATES)[number];

export const SUBSCRIPTION_STATES = [
  "trialing",
  "active",
  "past_due",
  "paused",
  "canceled",
] as const;
export type SubscriptionState = (typeof SUBSCRIPTION_STATES)[number];

export const ENTITLEMENT_STATES = [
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
] as const;
export type EntitlementState = (typeof ENTITLEMENT_STATES)[number];

export interface EntitlementSummaryDto extends VersionedProjection {
  readonly id: EntitlementId;
  readonly plan: CataloguePlanKey;
  readonly state: EntitlementState;
  readonly validFrom: IsoDateTime;
  readonly validUntil?: IsoDateTime;
  readonly activationLimit: number;
  readonly memberLimit: number;
  readonly billingTerm?: BillingTerm;
  readonly offlineEntitlement: "allowed" | "not_allowed";
  readonly currentMajorVersion?: number;
  readonly catalogueVersion: bigint;
}

export interface BillingTransactionDto {
  readonly id: TransactionId;
  readonly state: TransactionState;
  readonly totalMinor: MoneyMinor;
  readonly currency: CurrencyCode;
  readonly occurredAt: IsoDateTime;
  readonly receiptAvailable: boolean;
}

export interface BillingSubscriptionDto extends VersionedProjection {
  readonly id: SubscriptionId;
  readonly state: SubscriptionState;
  readonly plan: CataloguePlanKey;
  readonly currentPeriodStartsAt: IsoDateTime;
  readonly currentPeriodEndsAt: IsoDateTime;
  readonly cancelAtPeriodEnd: boolean;
  readonly scheduledChangeAt?: IsoDateTime;
}

export interface BillingSummaryDto {
  readonly subscription?: BillingSubscriptionDto;
  readonly recentTransactions: readonly BillingTransactionDto[];
  readonly managementAvailable: boolean;
  readonly projectionUpdatedAt?: IsoDateTime;
  readonly reconciliationPending: boolean;
}

export interface GetBillingSummaryQuery extends PrincipalScopedQuery {}
export interface GetEntitlementsQuery extends PrincipalScopedQuery {}

export interface StartTrialCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly requestId: RequestId;
}

export type StartTrialResult = ActionResult<EntitlementSummaryDto>;

export type StartCheckoutCommand = BillingOfferSelection &
  Readonly<{
    readonly principal: AuthenticatedPrincipal;
    readonly requestId: RequestId;
    /** Trusted server-derived digest; requestId is correlation only. */
    readonly idempotencyKeyDigest: Sha256Digest;
  }>;

export interface CheckoutStartedDto {
  readonly transactionId: TransactionId;
  readonly checkoutReference: string;
  readonly expiresAt: IsoDateTime;
}

export type StartCheckoutResult = ActionResult<CheckoutStartedDto>;

export interface CancelSubscriptionCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly effective: "period_end";
  readonly requestId: RequestId;
}

export type CancelSubscriptionResult = ActionResult<BillingSubscriptionDto>;

export type ChangeSubscriptionCommand = Exclude<
  BillingOfferSelection,
  Readonly<{ offerKey: "personal"; billingTerm: "one_time" }>
> &
  Readonly<{
    readonly principal: AuthenticatedPrincipal;
    readonly requestId: RequestId;
  }>;

export type ChangeSubscriptionResult = ActionResult<BillingSubscriptionDto>;

export const PADDLE_BILLING_EVENT_TYPES = [
  "transaction.created",
  "transaction.updated",
  "transaction.paid",
  "transaction.completed",
  "transaction.canceled",
  "transaction.past_due",
  "transaction.payment_failed",
  "subscription.created",
  "subscription.updated",
  "subscription.activated",
  "subscription.paused",
  "subscription.resumed",
  "subscription.past_due",
  "subscription.canceled",
  "adjustment.created",
  "adjustment.updated",
] as const;
export type PaddleBillingEventType = (typeof PADDLE_BILLING_EVENT_TYPES)[number];

export const PADDLE_ADJUSTMENT_ACTIONS = [
  "refund",
  "credit",
  "chargeback",
  "chargeback_warning",
] as const;
export type PaddleAdjustmentAction = (typeof PADDLE_ADJUSTMENT_ACTIONS)[number];

/** Verified, normalized event. The signed raw request is intentionally not retained. */
export interface PaddleBillingEvent {
  readonly provider: "paddle";
  readonly environment: PaddleEnvironment;
  readonly providerEventId: string;
  readonly eventType: PaddleBillingEventType;
  readonly occurredAt: IsoDateTime;
  readonly resourceType: "transaction" | "subscription" | "adjustment";
  readonly resourceId: string;
  readonly resourceUpdatedAt?: IsoDateTime;
  readonly adjustmentAction?: PaddleAdjustmentAction;
  readonly payloadDigest: Sha256Digest;
  readonly receivedAt: IsoDateTime;
}

export const BILLING_ENTITLEMENT_CHANGED_V1 = "billing.entitlement.changed.v1" as const;

export type BillingEntitlementTransitionReason =
  | "payment_completed"
  | "subscription_changed"
  | "subscription_past_due"
  | "subscription_canceled"
  | "refund"
  | "chargeback"
  | "reconciliation"
  | "manual_review";

/** JSON-safe durable W16 -> W17 outbox payload. */
export interface BillingEntitlementEventV1 {
  readonly schemaVersion: 1;
  readonly topic: typeof BILLING_ENTITLEMENT_CHANGED_V1;
  readonly eventId: string;
  readonly idempotencyKey: string;
  readonly occurredAt: string;
  readonly owner: Readonly<{
    kind: "account" | "organisation";
    id: string;
  }>;
  readonly entitlement: Readonly<{
    id: string;
    status: EntitlementState;
    plan: BillingOfferKey | null;
    billingTerm: BillingTerm | null;
    validFrom: string;
    accessExpiresAt: string | null;
    currentMajorVersion: number | null;
    offlineEntitlement: "allowed" | "not_allowed";
    maxDevices: number;
  }>;
  readonly transition: Readonly<{
    reason: BillingEntitlementTransitionReason;
    previousStatus: EntitlementState | null;
  }>;
  readonly ordering: Readonly<{
    projectionVersion: string;
    sourceOccurredAt: string;
    sourceResourceUpdatedAt: string | null;
    sourceEventId: string;
  }>;
  readonly source: Readonly<{
    provider: "paddle";
    environment: PaddleEnvironment;
  }>;
  readonly reconciliation: Readonly<{
    cursor: string;
    reconciledAt: string | null;
  }>;
}

export type EntitlementProjectionEvent =
  | BillingEntitlementEventV1
  | Readonly<{
      kind: "entitlement_reconciliation_requested";
      owner: OwnerRef;
      reason: "missing_order" | "projection_gap" | "provider_drift";
      sourceEventId?: string;
      requestedAt: IsoDateTime;
    }>;
