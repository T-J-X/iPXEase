import type { ExternalHandoffDecision } from "@/lib/security/origin";
import type {
  BillingCurrentEntitlementProjection,
  BillingReconciliationEvidence,
} from "@/contracts/gateways/billing-repository";
import type { Sha256Digest } from "@/contracts/shared";

import type {
  AccountBillingContext,
  AccountBillingSnapshot,
  BillingEnvironment,
  BillingHistoryPage,
  BillingHistoryRecord,
  BillingPermission,
  BillingPrincipal,
  CheckoutReservation,
  EntitlementProjection,
  LaunchOffer,
  LaunchOfferCode,
  MoneyAmount,
  NormalizedPaddleEvent,
  ReconciliationCandidate,
  StoredMutationPreview,
  StoredPaddleEvent,
} from "../domain/types";
import type {
  BillingEntitlementEventV1,
  BillingEntitlementTransitionReason,
} from "../public/billing-entitlement-event";

export interface Clock {
  now(): Date;
}

export interface IdGenerator {
  /** Production implementation must use a CSPRNG with at least 128 bits of entropy. */
  next(prefix: string): string;
}

export interface PrincipalProvider {
  /** W07-backed principal resolution from the authenticated server request. */
  requirePrincipal(): Promise<BillingPrincipal>;
}

export interface BillingAuthorizer {
  /** ASVS V4.1/V4.2: deny by default and evaluate ownership server-side. */
  requirePermission(
    principal: BillingPrincipal,
    permission: BillingPermission,
    options?: {
      freshAuthentication?: boolean;
      stepUpOperation?: "billing.change_subscription";
    },
  ): Promise<void>;
}

export interface RequestMetadataProvider {
  /** Server-side request correlation; browser payloads cannot replace it. */
  requestId(): string;
  /** Validated Idempotency-Key header or a server-generated request identity. */
  idempotencyKey(scope: string): string;
  /** Server-derived IP/customer location hint used only for non-binding previews. */
  pricingLocation(): Promise<{
    customerIpAddress?: string;
    countryCode?: string;
  }>;
}

export interface BillingHandoffUrlPolicy {
  /** W07 exact-purpose decision; checkout and portal policies are disjoint. */
  validateBrowserHandoff(
    url: string,
    purpose: "paddle.checkout" | "paddle.portal",
  ): ExternalHandoffDecision;
  /** Invoice links use Paddle's separate short-lived document-host policy. */
  isTrustedInvoice(url: string): boolean;
}

export interface LaunchCatalogue {
  supportedLocales(): readonly string[];
  launchOffers(locale: string): Promise<readonly LaunchOffer[]>;
}

export interface PaddlePricePreviewLine {
  vendorPriceId: string;
  total: MoneyAmount;
  formattedTotal: string;
  tax: MoneyAmount;
  formattedTax: string;
  taxRate: string;
}

export interface PaddlePricingPreview {
  currencyCode: string;
  lines: readonly PaddlePricePreviewLine[];
  generatedAt: string;
}

export interface PaddleCataloguePrice {
  vendorPriceId: string;
  status: "active" | "archived";
  unitPrice: MoneyAmount;
  billingCycle: {
    interval: "day" | "week" | "month" | "year";
    frequency: number;
  } | null;
  taxMode: string;
}

export interface PaddleCheckoutResult {
  vendorTransactionId: string;
  checkoutUrl: string;
}

export interface PaddleSubscriptionPreview {
  status: string;
  subscriptionVersion: string;
  effectiveAt: string;
  immediateCharge: {
    total: MoneyAmount;
    formattedTotal: string;
    taxDisclosure: string;
  } | null;
  nextCharge: {
    total: MoneyAmount;
    formattedTotal: string;
    taxDisclosure: string;
    at: string;
  } | null;
}

export interface PaddleSubscriptionSnapshot {
  vendorCustomerId: string;
  vendorSubscriptionId: string;
  status: string;
  version: string;
  vendorPriceIds: readonly string[];
  nextBilledAt: string | null;
  currentPeriodEndsAt: string | null;
  cancellationEffectiveAt: string | null;
  recurringTotal: {
    formattedTotal: string;
    taxDisclosure: string;
  } | null;
}

export interface PaddleTransactionHistoryItem {
  vendorTransactionId: string;
  occurredAt: string;
  status: BillingHistoryRecord["status"];
  total: MoneyAmount;
  formattedTotal: string;
  invoiceAvailable: boolean;
  description: string;
}

export interface PaddleTransactionHistoryPage {
  items: readonly PaddleTransactionHistoryItem[];
  nextCursor: string | null;
}

export interface PaddleTransactionSnapshot {
  vendorTransactionId: string;
  vendorCustomerId: string | null;
  vendorSubscriptionId: string | null;
  status: string;
  version: string;
  vendorPriceIds: readonly string[];
}

export interface VerifiedPaddleWebhook {
  event: NormalizedPaddleEvent;
}

export interface PaddleCommerceGateway {
  environment: BillingEnvironment;
  readCataloguePrices(vendorPriceIds: readonly string[]): Promise<readonly PaddleCataloguePrice[]>;
  previewPrices(input: {
    vendorPriceIds: readonly string[];
    customerIpAddress?: string;
    countryCode?: string;
  }): Promise<PaddlePricingPreview>;
  createCheckout(input: {
    vendorCustomerId: string | null;
    vendorPriceId: string;
    correlationId: string;
  }): Promise<PaddleCheckoutResult>;
  createCustomerPortalSession(input: {
    vendorCustomerId: string;
    vendorSubscriptionId: string | null;
  }): Promise<{ url: string; expiresAt: string | null }>;
  listTransactions(input: {
    vendorCustomerId: string;
    cursor: string | null;
    perPage: number;
    locale: string;
  }): Promise<PaddleTransactionHistoryPage>;
  getInvoice(input: { vendorTransactionId: string }): Promise<{ url: string; expiresAt: string }>;
  findTransaction(input: {
    vendorCustomerId: string | null;
    vendorTransactionId: string | null;
    checkoutCorrelationId: string | null;
  }): Promise<PaddleTransactionSnapshot | null>;
  previewSubscriptionChange(input: {
    vendorSubscriptionId: string;
    vendorPriceId: string;
  }): Promise<PaddleSubscriptionPreview>;
  applySubscriptionChange(input: {
    vendorSubscriptionId: string;
    vendorPriceId: string;
  }): Promise<PaddleSubscriptionSnapshot>;
  cancelAtPeriodEnd(input: { vendorSubscriptionId: string }): Promise<PaddleSubscriptionSnapshot>;
  getSubscription(input: {
    vendorSubscriptionId: string;
    locale?: string;
  }): Promise<PaddleSubscriptionSnapshot>;
  verifyWebhook(input: {
    rawBody: string;
    signature: string;
    receivedAt: Date;
  }): Promise<VerifiedPaddleWebhook>;
}

export interface WebhookReceiptResult {
  state: "inserted" | "duplicate" | "conflict";
  receiptId: string;
}

export interface ResolvedEventOwner {
  state: "resolved";
  accountId: string;
  organisationId: string | null;
  offer: LaunchOffer | null;
  offerEvidence: "event" | "current_projection" | null;
  currentProjection: BillingCurrentEntitlementProjection | null;
}

export interface ConflictedEventOwner {
  state: "conflict" | "not_found";
  supportReference: string;
}

export interface ProjectionCommand {
  event: StoredPaddleEvent;
  accountId: string;
  organisationId: string | null;
  offer: LaunchOffer | null;
  currentProjection: BillingCurrentEntitlementProjection | null;
  entitlementState: EntitlementProjection["state"];
  subscriptionStatus: EntitlementProjection["subscriptionStatus"];
  transitionReason: BillingEntitlementTransitionReason;
  graceEndsAt: string | null;
}

export interface ProjectionApplyResult {
  state: "applied" | "stale" | "duplicate";
  projection: EntitlementProjection;
  outboxEvent: BillingEntitlementEventV1 | null;
}

export interface ReconciliationApplyCommand {
  candidate: ReconciliationCandidate;
  vendorSubscription: PaddleSubscriptionSnapshot | null;
  vendorTransaction: PaddleTransactionSnapshot | null;
  offer: LaunchOffer | null;
  entitlementState: EntitlementProjection["state"];
  subscriptionStatus: EntitlementProjection["subscriptionStatus"];
  graceEndsAt: string | null;
  checkedAt: string;
  reconciliationCursor: string;
  source: BillingReconciliationEvidence;
}

export interface BillingStore {
  /** Must enforce principal/account/organisation mapping in the query itself. */
  getAccountContext(principal: BillingPrincipal): Promise<AccountBillingContext>;
  getAccountSnapshot(accountId: string): Promise<AccountBillingSnapshot>;
  reserveCheckout(input: {
    accountId: string;
    offerCode: LaunchOfferCode;
    idempotencyKeyDigest: Sha256Digest;
    correlationId: string;
    createdAt: string;
  }): Promise<{ reservation: CheckoutReservation; created: boolean }>;
  markCheckoutReady(input: {
    correlationId: string;
    vendorTransactionId: string;
    checkoutUrl: string;
  }): Promise<CheckoutReservation>;
  /** Atomically marks the reservation pending and enqueues reconciliation. */
  markCheckoutAmbiguous(correlationId: string): Promise<void>;
  saveMutationPreview(preview: StoredMutationPreview): Promise<void>;
  /**
   * Atomically consumes the one-use token and records an in-flight mutation
   * reconciliation candidate before the vendor call.
   */
  consumeMutationPreview(input: {
    token: string;
    kind: StoredMutationPreview["kind"];
    accountId: string;
    now: string;
    expectedSubscriptionVersion: string;
  }): Promise<StoredMutationPreview | null>;
  recordWebhookReceipt(input: {
    event: NormalizedPaddleEvent;
    receivedAt: string;
  }): Promise<WebhookReceiptResult>;
  claimPaddleEvents(input: {
    limit: number;
    workerId: string;
  }): Promise<readonly StoredPaddleEvent[]>;
  resolveEventOwner(event: StoredPaddleEvent): Promise<ResolvedEventOwner | ConflictedEventOwner>;
  /**
   * Atomically checks the per-resource Paddle cursor, applies the guarded state
   * transition, increments projection version, and inserts the outbox event.
   */
  applyProjectionAndEnqueue(command: ProjectionCommand): Promise<ProjectionApplyResult>;
  markPaddleEventProcessed(eventId: string): Promise<void>;
  markPaddleEventForManualReview(input: {
    eventId: string;
    supportReference: string;
  }): Promise<void>;
  markPaddleEventRetryableFailure(input: {
    eventId: string;
    retryAt: string;
    supportReference: string;
  }): Promise<void>;
  readBillingHistory(input: {
    accountId: string;
    vendorCustomerId: string;
    cursor: string | null;
    perPage: number;
  }): Promise<BillingHistoryPage | null>;
  cacheBillingHistory(input: {
    accountId: string;
    vendorCustomerId: string;
    page: PaddleTransactionHistoryPage;
  }): Promise<BillingHistoryPage>;
  resolveInvoiceReference(input: {
    accountId: string;
    reference: string;
  }): Promise<{ vendorTransactionId: string } | null>;
  listReconciliationCandidates(input: {
    limit: number;
  }): Promise<readonly ReconciliationCandidate[]>;
  applyReconciliation(command: ReconciliationApplyCommand): Promise<ProjectionApplyResult>;
}

export interface SafeBillingTelemetry {
  count(name: string, attributes: Record<string, string | number | boolean>): void;
  timing(
    name: string,
    milliseconds: number,
    attributes: Record<string, string | number | boolean>,
  ): void;
  error(name: string, attributes: Record<string, string | number | boolean>): void;
}

export interface BillingDependencies {
  clock: Clock;
  ids: IdGenerator;
  principals: PrincipalProvider;
  authorizer: BillingAuthorizer;
  requests: RequestMetadataProvider;
  handoffUrls: BillingHandoffUrlPolicy;
  catalogue: LaunchCatalogue;
  paddle: PaddleCommerceGateway;
  store: BillingStore;
  telemetry: SafeBillingTelemetry;
  previewTtlSeconds: number;
  pastDueGraceSeconds: number;
}
