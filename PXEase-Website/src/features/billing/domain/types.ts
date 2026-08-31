import type { EntitlementId } from "@/contracts/billing";
import type { BillingCurrentEntitlementProjection } from "@/contracts/gateways/billing-repository";
import type { Sha256Digest } from "@/contracts/shared";

export const PUBLIC_OFFER_KEYS = ["personal", "pro", "business"] as const;

export type PublicOfferKey = (typeof PUBLIC_OFFER_KEYS)[number];

export const BILLING_TERMS = ["one_time", "monthly", "annual"] as const;

export type BillingTerm = (typeof BILLING_TERMS)[number];

export type LaunchOfferCode =
  "personal:one_time" | "pro:monthly" | "pro:annual" | "business:annual";

export type BillingEnvironment = "sandbox" | "live";

export interface MoneyAmount {
  /** Paddle minor units, represented as a decimal string. */
  amount: string;
  currencyCode: string;
}

export interface LaunchOffer {
  code: LaunchOfferCode;
  offerKey: PublicOfferKey;
  billingTerm: BillingTerm;
  displayName: string;
  priceQualifier: "exact" | "from";
  vendorPriceId: string;
  /** Base catalogue price projected from W03 for read-only vendor drift checks. */
  expectedBasePrice: MoneyAmount;
  fallback: {
    formattedTotal: string;
    currencyCode: string;
    taxDisclosure: string;
    formattedAnnualisedMonthly?: string;
    formattedSavings?: string;
  };
  availability: "available" | "contact_sales" | "prelaunch_disabled";
  /** Canonical policy projected from W03/W05, not authored by W16. */
  entitlementPolicy: {
    offlineEntitlement: "allowed" | "not_allowed";
    maxDevices: number;
    /** Purchased perpetual-major boundary; null for time-bound subscriptions. */
    currentMajorVersion: number | null;
  };
}

export interface BillingPrincipal {
  /** Stable application actor identifier; never supplied by a browser payload. */
  actorId: string;
  /** Stable account subject used for ownership checks. */
  accountId: string;
  organisationId: string | null;
  roles: readonly string[];
  authenticationTime: string;
}

export type BillingPermission = "billing:read" | "billing:manage";

export interface AccountBillingContext {
  accountId: string;
  organisationId: string | null;
  vendorCustomerId: string | null;
  vendorSubscriptionId: string | null;
  subscriptionVersion: string | null;
  activeOfferCode: LaunchOfferCode | null;
  locale: string;
}

export type EntitlementState =
  | "pending_payment"
  | "paid_provisioning"
  | "active"
  | "past_due_grace"
  | "cancel_scheduled"
  | "expired"
  | "refunded"
  | "chargeback_hold"
  | "revoked"
  | "manual_review";

export type BillingSubscriptionStatus =
  "none" | "trialing" | "active" | "past_due" | "paused" | "canceled" | "manual_review";

export interface AccountBillingSnapshot {
  accountId: string;
  offerCode: LaunchOfferCode | null;
  entitlementState: EntitlementState | null;
  subscriptionStatus: BillingSubscriptionStatus;
  currentPeriodEndsAt: string | null;
  nextBilledAt: string | null;
  cancelEffectiveAt: string | null;
  graceEndsAt: string | null;
  provisioningAttemptCount: number;
  lastReconciledAt: string | null;
  projectionUpdatedAt: string | null;
}

export interface BillingHistoryRecord {
  reference: string;
  occurredAt: string;
  description: string;
  status: "paid" | "completed" | "refunded" | "partially_refunded" | "disputed";
  total: MoneyAmount;
  formattedTotal: string;
  invoiceAvailable: boolean;
}

export interface BillingHistoryPage {
  records: readonly BillingHistoryRecord[];
  nextCursor: string | null;
}

export interface CheckoutReservation {
  correlationId: string;
  accountId: string;
  offerCode: LaunchOfferCode;
  idempotencyKeyDigest: Sha256Digest;
  status: "reserved" | "ready" | "pending_reconciliation" | "completed";
  checkoutUrl: string | null;
  vendorTransactionId: string | null;
  createdAt: string;
}

export interface StoredMutationPreview {
  token: string;
  kind: "plan_change" | "cancellation";
  accountId: string;
  subscriptionVersion: string;
  targetOfferCode: LaunchOfferCode | null;
  effectiveAt: string;
  expiresAt: string;
  consumedAt: string | null;
}

export type PaddleResourceKind = "transaction" | "subscription" | "adjustment" | "unknown";

export interface NormalizedPaddleResource {
  kind: PaddleResourceKind;
  id: string;
  updatedAt: string | null;
  status: string | null;
  customerId: string | null;
  subscriptionId: string | null;
  transactionId: string | null;
  priceIds: readonly string[];
  nextBilledAt: string | null;
  currentPeriodEndsAt: string | null;
  scheduledChangeAction: string | null;
  scheduledChangeEffectiveAt: string | null;
  adjustmentAction: string | null;
  adjustmentType: string | null;
  amount: MoneyAmount | null;
  correlationId: string | null;
}

export interface NormalizedPaddleEvent {
  provider: "paddle";
  environment: BillingEnvironment;
  eventId: string;
  eventType: string;
  occurredAt: string;
  notificationId: string | null;
  bodyDigest: string;
  resource: NormalizedPaddleResource;
}

export interface StoredPaddleEvent extends NormalizedPaddleEvent {
  receivedAt: string;
  processingState: "pending" | "processing" | "processed" | "manual_review";
  attemptCount: number;
}

export interface ProjectionCursor {
  occurredAt: string;
  resourceUpdatedAt: string | null;
  eventId: string;
}

export interface EntitlementProjection {
  entitlementId: EntitlementId;
  accountId: string;
  /** Original start of this entitlement lineage, preserved across later billing events. */
  validFrom: string;
  projectionVersion: bigint;
  currentMajorVersion: number | null;
  state: EntitlementState;
  subscriptionStatus: BillingSubscriptionStatus;
  offerCode: LaunchOfferCode | null;
  vendorCustomerId: string | null;
  vendorSubscriptionId: string | null;
  nextBilledAt: string | null;
  currentPeriodEndsAt: string | null;
  cancelEffectiveAt: string | null;
  graceEndsAt: string | null;
  sourceCursor: ProjectionCursor;
}

export interface ReconciliationCandidate {
  accountId: string;
  organisationId: string | null;
  vendorCustomerId?: string;
  vendorSubscriptionId?: string;
  vendorTransactionId?: string;
  checkoutCorrelationId?: string;
  currentProjection: BillingCurrentEntitlementProjection | null;
  reason: "scheduled" | "ambiguous_operation" | "webhook_gap" | "provider_drift" | "manual";
}
