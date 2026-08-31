import { BillingError } from "../domain/errors";
import { cursorForEvent, eventCanAdvanceProjection } from "../domain/event-order";
import { entitlementTransitionMayApply } from "../domain/entitlement";
import type {
  AccountBillingContext,
  AccountBillingSnapshot,
  BillingHistoryPage,
  BillingHistoryRecord,
  BillingPrincipal,
  CheckoutReservation,
  EntitlementProjection,
  LaunchOffer,
  LaunchOfferCode,
  NormalizedPaddleEvent,
  ReconciliationCandidate,
  StoredMutationPreview,
  StoredPaddleEvent,
} from "../domain/types";
import {
  BILLING_ENTITLEMENT_CHANGED_V1,
  makeBillingEntitlementEventId,
  type BillingEntitlementEventV1,
} from "../public/billing-entitlement-event";
import { createBillingApplication } from "../application/create-billing-application";
import type {
  BillingDependencies,
  BillingStore,
  PaddleCataloguePrice,
  PaddleCommerceGateway,
  PaddleSubscriptionSnapshot,
  PaddleTransactionSnapshot,
  PaddleTransactionHistoryPage,
  ProjectionApplyResult,
  ProjectionCommand,
  ReconciliationApplyCommand,
  SafeBillingTelemetry,
} from "../application/ports";
import { normalizePaddleEvent } from "../server/normalize-paddle-event";
import { verifyPaddleSignatureHmac } from "../server/paddle-signature";
import { toBillingCurrentEntitlementProjection } from "../server/w05-billing-adapter";

export const FAKE_WEBHOOK_SECRET = "pdl_test_webhook_secret_123456789";
const FAKE_ENTITLEMENT_ID =
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- fixed valid UUID fixture branding
  "018f0000-0000-7000-8000-000000000016" as EntitlementProjection["entitlementId"];

export const fakeOffers: readonly LaunchOffer[] = [
  {
    code: "personal:one_time",
    offerKey: "personal",
    billingTerm: "one_time",
    displayName: "Personal",
    priceQualifier: "exact",
    vendorPriceId: "pri_sandbox_personal_fixture",
    expectedBasePrice: { amount: "9900", currencyCode: "GBP" },
    fallback: {
      formattedTotal: "£99.00",
      currencyCode: "GBP",
      taxDisclosure: "Tax calculated by Paddle",
    },
    availability: "available",
    entitlementPolicy: {
      offlineEntitlement: "not_allowed",
      maxDevices: 2,
      currentMajorVersion: 1,
    },
  },
  {
    code: "pro:monthly",
    offerKey: "pro",
    billingTerm: "monthly",
    displayName: "Pro monthly",
    priceQualifier: "exact",
    vendorPriceId: "pri_sandbox_pro_monthly_fixture",
    expectedBasePrice: { amount: "1500", currencyCode: "GBP" },
    fallback: {
      formattedTotal: "£15.00",
      currencyCode: "GBP",
      taxDisclosure: "Tax calculated by Paddle",
    },
    availability: "available",
    entitlementPolicy: {
      offlineEntitlement: "not_allowed",
      maxDevices: 5,
      currentMajorVersion: null,
    },
  },
  {
    code: "pro:annual",
    offerKey: "pro",
    billingTerm: "annual",
    displayName: "Pro annual",
    priceQualifier: "exact",
    vendorPriceId: "pri_sandbox_pro_annual_fixture",
    expectedBasePrice: { amount: "15000", currencyCode: "GBP" },
    fallback: {
      formattedTotal: "£150.00",
      currencyCode: "GBP",
      taxDisclosure: "Tax calculated by Paddle",
      formattedAnnualisedMonthly: "£180.00",
      formattedSavings: "£30.00",
    },
    availability: "available",
    entitlementPolicy: {
      offlineEntitlement: "not_allowed",
      maxDevices: 5,
      currentMajorVersion: null,
    },
  },
  {
    code: "business:annual",
    offerKey: "business",
    billingTerm: "annual",
    displayName: "Business",
    priceQualifier: "from",
    vendorPriceId: "pri_sandbox_business_annual_fixture",
    expectedBasePrice: { amount: "74900", currencyCode: "GBP" },
    fallback: {
      formattedTotal: "From £749.00",
      currencyCode: "GBP",
      taxDisclosure: "Tax calculated by Paddle",
    },
    availability: "available",
    entitlementPolicy: {
      offlineEntitlement: "allowed",
      maxDevices: 10,
      currentMajorVersion: null,
    },
  },
];

const initialSnapshot: AccountBillingSnapshot = {
  accountId: "acct_fixture_owner",
  offerCode: "pro:monthly",
  entitlementState: "active",
  subscriptionStatus: "active",
  currentPeriodEndsAt: "2026-09-29T12:00:00.000Z",
  nextBilledAt: "2026-09-29T12:00:00.000Z",
  cancelEffectiveAt: null,
  graceEndsAt: null,
  provisioningAttemptCount: 0,
  lastReconciledAt: "2026-08-28T12:00:00.000Z",
  projectionUpdatedAt: "2026-08-28T12:00:00.000Z",
};

function eventKey(event: NormalizedPaddleEvent): string {
  return `${event.provider}:${event.environment}:${event.eventId}`;
}

function cloneSnapshot(snapshot: AccountBillingSnapshot): AccountBillingSnapshot {
  return { ...snapshot };
}

function outboxFor(
  command: ProjectionCommand,
  previousState: EntitlementProjection["state"] | null,
  projection: EntitlementProjection,
  projectionVersion: string,
): BillingEntitlementEventV1 {
  const ownerKind = command.organisationId === null ? "account" : "organisation";
  const ownerId = command.organisationId ?? command.accountId;
  const eventId = makeBillingEntitlementEventId({
    environment: command.event.environment,
    sourceEventId: command.event.eventId,
    ownerKind,
    ownerId,
    projectionVersion,
  });
  return {
    schemaVersion: 1,
    topic: BILLING_ENTITLEMENT_CHANGED_V1,
    eventId,
    idempotencyKey: eventId,
    occurredAt: command.event.occurredAt,
    owner: { kind: ownerKind, id: ownerId },
    entitlement: {
      id: `entitlement:${ownerKind}:${ownerId}`,
      status: projection.state,
      plan: command.offer?.offerKey ?? null,
      billingTerm: command.offer?.billingTerm ?? null,
      validFrom: projection.validFrom,
      accessExpiresAt:
        command.offer?.billingTerm === "one_time" ? null : projection.currentPeriodEndsAt,
      currentMajorVersion: command.offer?.entitlementPolicy.currentMajorVersion ?? null,
      offlineEntitlement: command.offer?.entitlementPolicy.offlineEntitlement ?? "not_allowed",
      maxDevices: command.offer?.entitlementPolicy.maxDevices ?? 0,
    },
    transition: {
      reason: command.transitionReason,
      previousStatus: previousState,
    },
    ordering: {
      projectionVersion,
      sourceOccurredAt: command.event.occurredAt,
      sourceResourceUpdatedAt: command.event.resource.updatedAt,
      sourceEventId: command.event.eventId,
    },
    source: { provider: "paddle", environment: command.event.environment },
    reconciliation: {
      cursor: `${command.event.environment}:${command.event.eventId}`,
      reconciledAt: command.transitionReason === "reconciliation" ? command.event.occurredAt : null,
    },
  };
}

function outboxForReconciliation(
  command: ReconciliationApplyCommand,
  previousState: EntitlementProjection["state"] | null,
  projection: EntitlementProjection,
): BillingEntitlementEventV1 {
  const ownerKind = command.candidate.organisationId === null ? "account" : "organisation";
  const ownerId = command.candidate.organisationId ?? command.candidate.accountId;
  const sourceEventId = `reconciliation:${command.source.reconciliationRunId}`;
  const projectionVersion = projection.projectionVersion.toString();
  const eventId = makeBillingEntitlementEventId({
    environment: command.source.environment,
    sourceEventId,
    ownerKind,
    ownerId,
    projectionVersion,
  });
  return {
    schemaVersion: 1,
    topic: BILLING_ENTITLEMENT_CHANGED_V1,
    eventId,
    idempotencyKey: eventId,
    occurredAt: command.source.observedAt,
    owner: { kind: ownerKind, id: ownerId },
    entitlement: {
      id: `entitlement:${ownerKind}:${ownerId}`,
      status: projection.state,
      plan: command.offer?.offerKey ?? null,
      billingTerm: command.offer?.billingTerm ?? null,
      validFrom: projection.validFrom,
      accessExpiresAt:
        command.offer?.billingTerm === "one_time" ? null : projection.currentPeriodEndsAt,
      currentMajorVersion: projection.currentMajorVersion,
      offlineEntitlement: command.offer?.entitlementPolicy.offlineEntitlement ?? "not_allowed",
      maxDevices: command.offer?.entitlementPolicy.maxDevices ?? 0,
    },
    transition: {
      reason: "reconciliation",
      previousStatus: previousState,
    },
    ordering: {
      projectionVersion,
      sourceOccurredAt: command.source.observedAt,
      sourceResourceUpdatedAt: command.source.resourceUpdatedAt ?? null,
      sourceEventId,
    },
    source: {
      provider: "paddle",
      environment: command.source.environment,
    },
    reconciliation: {
      cursor: command.reconciliationCursor,
      reconciledAt: command.checkedAt,
    },
  };
}

export class InMemoryBillingStore implements BillingStore {
  readonly contexts = new Map<string, AccountBillingContext>();
  readonly snapshots = new Map<string, AccountBillingSnapshot>();
  readonly reservationsByIdempotency = new Map<string, CheckoutReservation>();
  readonly reservationsByCorrelation = new Map<string, CheckoutReservation>();
  readonly mutationPreviews = new Map<string, StoredMutationPreview>();
  readonly webhookEvents = new Map<string, StoredPaddleEvent>();
  readonly projections = new Map<string, EntitlementProjection>();
  readonly resourceCursors = new Map<string, EntitlementProjection["sourceCursor"]>();
  readonly outbox: BillingEntitlementEventV1[] = [];
  readonly historyByAccount = new Map<string, BillingHistoryPage>();
  readonly invoiceReferences = new Map<
    string,
    { accountId: string; vendorTransactionId: string }
  >();
  readonly reconciliationCandidates: ReconciliationCandidate[] = [];
  readonly retryAtByEvent = new Map<string, string>();
  lastReconciliationSource: ReconciliationApplyCommand["source"] | null = null;

  constructor(context: AccountBillingContext, snapshot: AccountBillingSnapshot = initialSnapshot) {
    this.contexts.set(context.accountId, { ...context });
    this.snapshots.set(
      context.accountId,
      cloneSnapshot({ ...snapshot, accountId: context.accountId }),
    );
  }

  async getAccountContext(principal: BillingPrincipal): Promise<AccountBillingContext> {
    const context = this.contexts.get(principal.accountId);
    if (context === undefined) {
      throw new BillingError("access_denied", "No owned billing account", {
        httpStatus: 403,
      });
    }
    return { ...context };
  }

  async getAccountSnapshot(accountId: string): Promise<AccountBillingSnapshot> {
    const snapshot = this.snapshots.get(accountId);
    if (snapshot === undefined) throw new Error("Missing account snapshot");
    return cloneSnapshot(snapshot);
  }

  async reserveCheckout(input: {
    accountId: string;
    offerCode: LaunchOfferCode;
    idempotencyKeyDigest: CheckoutReservation["idempotencyKeyDigest"];
    correlationId: string;
    createdAt: string;
  }): Promise<{ reservation: CheckoutReservation; created: boolean }> {
    const key = `${input.accountId}:${input.idempotencyKeyDigest}`;
    const existing = this.reservationsByIdempotency.get(key);
    if (existing !== undefined) return { reservation: { ...existing }, created: false };
    const reservation: CheckoutReservation = {
      ...input,
      status: "reserved",
      checkoutUrl: null,
      vendorTransactionId: null,
    };
    this.reservationsByIdempotency.set(key, reservation);
    this.reservationsByCorrelation.set(input.correlationId, reservation);
    return { reservation: { ...reservation }, created: true };
  }

  async markCheckoutReady(input: {
    correlationId: string;
    vendorTransactionId: string;
    checkoutUrl: string;
  }): Promise<CheckoutReservation> {
    const reservation = this.reservationsByCorrelation.get(input.correlationId);
    if (reservation === undefined) throw new Error("Unknown checkout correlation");
    Object.assign(reservation, input, { status: "ready" as const });
    return { ...reservation };
  }

  async markCheckoutAmbiguous(correlationId: string): Promise<void> {
    const reservation = this.reservationsByCorrelation.get(correlationId);
    if (reservation === undefined) throw new Error("Unknown checkout correlation");
    reservation.status = "pending_reconciliation";
    const context = this.contexts.get(reservation.accountId);
    if (context === undefined) throw new Error("Missing checkout account");
    this.reconciliationCandidates.push({
      accountId: reservation.accountId,
      organisationId: context.organisationId,
      ...(context.vendorCustomerId === null ? {} : { vendorCustomerId: context.vendorCustomerId }),
      ...(reservation.vendorTransactionId === null
        ? {}
        : { vendorTransactionId: reservation.vendorTransactionId }),
      checkoutCorrelationId: reservation.correlationId,
      currentProjection: toBillingCurrentEntitlementProjection(
        this.projections.get(reservation.accountId) ?? null,
      ),
      reason: "ambiguous_operation",
    });
  }

  async saveMutationPreview(preview: StoredMutationPreview): Promise<void> {
    this.mutationPreviews.set(preview.token, { ...preview });
  }

  async consumeMutationPreview(input: {
    token: string;
    kind: StoredMutationPreview["kind"];
    accountId: string;
    now: string;
    expectedSubscriptionVersion: string;
  }): Promise<StoredMutationPreview | null> {
    const preview = this.mutationPreviews.get(input.token);
    if (
      preview === undefined ||
      preview.kind !== input.kind ||
      preview.accountId !== input.accountId ||
      preview.subscriptionVersion !== input.expectedSubscriptionVersion ||
      preview.consumedAt !== null ||
      Date.parse(preview.expiresAt) <= Date.parse(input.now)
    ) {
      return null;
    }
    preview.consumedAt = input.now;
    const context = this.contexts.get(input.accountId);
    if (
      context === undefined ||
      context.vendorCustomerId === null ||
      context.vendorSubscriptionId === null
    ) {
      throw new Error("Missing mutation reconciliation context");
    }
    this.reconciliationCandidates.push({
      accountId: input.accountId,
      organisationId: context.organisationId,
      vendorCustomerId: context.vendorCustomerId,
      vendorSubscriptionId: context.vendorSubscriptionId,
      currentProjection: toBillingCurrentEntitlementProjection(
        this.projections.get(input.accountId) ?? null,
      ),
      reason: "ambiguous_operation",
    });
    return { ...preview };
  }

  async recordWebhookReceipt(input: { event: NormalizedPaddleEvent; receivedAt: string }): Promise<{
    state: "inserted" | "duplicate" | "conflict";
    receiptId: string;
  }> {
    const key = eventKey(input.event);
    const existing = this.webhookEvents.get(key);
    if (existing !== undefined) {
      if (existing.bodyDigest !== input.event.bodyDigest) {
        existing.processingState = "manual_review";
        return { state: "conflict", receiptId: `receipt:${key}` };
      }
      return { state: "duplicate", receiptId: `receipt:${key}` };
    }
    this.webhookEvents.set(key, {
      ...input.event,
      receivedAt: input.receivedAt,
      processingState: "pending",
      attemptCount: 0,
    });
    return { state: "inserted", receiptId: `receipt:${key}` };
  }

  async claimPaddleEvents(input: {
    limit: number;
    workerId: string;
  }): Promise<readonly StoredPaddleEvent[]> {
    const claimed: StoredPaddleEvent[] = [];
    for (const event of this.webhookEvents.values()) {
      if (claimed.length >= input.limit) break;
      if (event.processingState !== "pending") continue;
      const retryAt = this.retryAtByEvent.get(event.eventId);
      if (retryAt !== undefined && Date.parse(retryAt) > Date.now()) continue;
      event.processingState = "processing";
      event.attemptCount += 1;
      claimed.push({ ...event, resource: { ...event.resource } });
    }
    return claimed;
  }

  async resolveEventOwner(event: StoredPaddleEvent) {
    const candidates = new Set<string>();
    for (const context of this.contexts.values()) {
      if (
        event.resource.customerId !== null &&
        context.vendorCustomerId === event.resource.customerId
      ) {
        candidates.add(context.accountId);
      }
      if (
        event.resource.subscriptionId !== null &&
        context.vendorSubscriptionId === event.resource.subscriptionId
      ) {
        candidates.add(context.accountId);
      }
    }
    const reservation =
      event.resource.correlationId === null
        ? undefined
        : this.reservationsByCorrelation.get(event.resource.correlationId);
    if (reservation !== undefined) {
      if (
        event.resource.transactionId !== null &&
        reservation.vendorTransactionId !== null &&
        reservation.vendorTransactionId !== event.resource.transactionId
      ) {
        return {
          state: "conflict" as const,
          supportReference: `owner-conflict-${event.eventId}`,
        };
      }
      candidates.add(reservation.accountId);
    }
    if (candidates.size !== 1) {
      return {
        state: candidates.size === 0 ? ("not_found" as const) : ("conflict" as const),
        supportReference: `owner-${event.eventId}`,
      };
    }
    const accountId = [...candidates][0]!;
    const context = this.contexts.get(accountId)!;
    const matchedOffers = fakeOffers.filter((offer) =>
      event.resource.priceIds.includes(offer.vendorPriceId),
    );
    if (matchedOffers.length > 1) {
      return {
        state: "conflict" as const,
        supportReference: `offer-conflict-${event.eventId}`,
      };
    }
    const eventOffer = matchedOffers[0] ?? null;
    const currentOffer =
      context.activeOfferCode === null
        ? null
        : (fakeOffers.find((offer) => offer.code === context.activeOfferCode) ?? null);
    return {
      state: "resolved" as const,
      accountId,
      organisationId: context.organisationId,
      offer: eventOffer ?? currentOffer,
      offerEvidence:
        eventOffer !== null
          ? ("event" as const)
          : currentOffer !== null
            ? ("current_projection" as const)
            : null,
      currentProjection: toBillingCurrentEntitlementProjection(
        this.projections.get(accountId) ?? null,
      ),
    };
  }

  async applyProjectionAndEnqueue(command: ProjectionCommand): Promise<ProjectionApplyResult> {
    const previous = this.projections.get(command.accountId) ?? null;
    const resourceKey = `${command.accountId}:${command.event.resource.kind}:${command.event.resource.id}`;
    const resourceCursor =
      this.resourceCursors.get(resourceKey) ??
      (command.currentProjection === null
        ? null
        : {
            occurredAt: command.currentProjection.cursor.sourceOccurredAt,
            resourceUpdatedAt: command.currentProjection.cursor.sourceResourceUpdatedAt ?? null,
            eventId: command.currentProjection.cursor.sourceEventId,
          });
    if (!eventCanAdvanceProjection(resourceCursor, command.event)) {
      return { state: "stale", projection: previous!, outboxEvent: null };
    }
    this.resourceCursors.set(resourceKey, cursorForEvent(command.event));
    if (
      !entitlementTransitionMayApply({
        current: previous?.state ?? command.currentProjection?.state ?? null,
        next: command.entitlementState,
        eventType: command.event.eventType,
        reason: command.transitionReason,
      })
    ) {
      return { state: "stale", projection: previous!, outboxEvent: null };
    }
    const projectionVersion =
      (command.currentProjection?.projectionVersion ?? previous?.projectionVersion ?? 0n) + 1n;
    const projection: EntitlementProjection = {
      entitlementId:
        previous?.entitlementId ?? command.currentProjection?.entitlementId ?? FAKE_ENTITLEMENT_ID,
      accountId: command.accountId,
      validFrom:
        previous?.validFrom ?? command.currentProjection?.validFrom ?? command.event.occurredAt,
      projectionVersion,
      currentMajorVersion:
        command.offer?.entitlementPolicy.currentMajorVersion ??
        previous?.currentMajorVersion ??
        command.currentProjection?.currentMajorVersion ??
        null,
      state: command.entitlementState,
      subscriptionStatus: command.subscriptionStatus,
      offerCode: command.offer?.code ?? previous?.offerCode ?? null,
      vendorCustomerId: command.event.resource.customerId ?? previous?.vendorCustomerId ?? null,
      vendorSubscriptionId:
        command.event.resource.subscriptionId ?? previous?.vendorSubscriptionId ?? null,
      nextBilledAt: command.event.resource.nextBilledAt ?? previous?.nextBilledAt ?? null,
      currentPeriodEndsAt:
        command.event.resource.currentPeriodEndsAt ?? previous?.currentPeriodEndsAt ?? null,
      cancelEffectiveAt:
        command.event.resource.scheduledChangeAction === "cancel"
          ? command.event.resource.scheduledChangeEffectiveAt
          : command.entitlementState === "expired"
            ? null
            : (previous?.cancelEffectiveAt ?? null),
      graceEndsAt: command.graceEndsAt,
      sourceCursor: cursorForEvent(command.event),
    };
    const version = projectionVersion.toString();
    const outbox = outboxFor(
      command,
      previous?.state ?? command.currentProjection?.state ?? null,
      projection,
      version,
    );
    this.projections.set(command.accountId, projection);
    this.outbox.push(outbox);
    const snapshot = this.snapshots.get(command.accountId);
    if (snapshot !== undefined) {
      Object.assign(snapshot, {
        offerCode: projection.offerCode,
        entitlementState: projection.state,
        subscriptionStatus: projection.subscriptionStatus,
        currentPeriodEndsAt: projection.currentPeriodEndsAt,
        nextBilledAt: projection.nextBilledAt,
        cancelEffectiveAt: projection.cancelEffectiveAt,
        graceEndsAt: projection.graceEndsAt,
        projectionUpdatedAt: command.event.occurredAt,
      });
    }
    return { state: "applied", projection, outboxEvent: outbox };
  }

  async markPaddleEventProcessed(eventId: string): Promise<void> {
    const event = [...this.webhookEvents.values()].find(
      (candidate) => candidate.eventId === eventId,
    );
    if (event !== undefined) event.processingState = "processed";
  }

  async markPaddleEventForManualReview(input: {
    eventId: string;
    supportReference: string;
  }): Promise<void> {
    const event = [...this.webhookEvents.values()].find(
      (candidate) => candidate.eventId === input.eventId,
    );
    if (event !== undefined) event.processingState = "manual_review";
  }

  async markPaddleEventRetryableFailure(input: {
    eventId: string;
    retryAt: string;
    supportReference: string;
  }): Promise<void> {
    const event = [...this.webhookEvents.values()].find(
      (candidate) => candidate.eventId === input.eventId,
    );
    if (event !== undefined) event.processingState = "pending";
    this.retryAtByEvent.set(input.eventId, input.retryAt);
  }

  async readBillingHistory(input: {
    accountId: string;
    vendorCustomerId: string;
    cursor: string | null;
    perPage: number;
  }): Promise<BillingHistoryPage | null> {
    return this.historyByAccount.get(input.accountId) ?? null;
  }

  async cacheBillingHistory(input: {
    accountId: string;
    vendorCustomerId: string;
    page: PaddleTransactionHistoryPage;
  }): Promise<BillingHistoryPage> {
    const records = input.page.items.map((item, index): BillingHistoryRecord => {
      const reference = `billing_ref_${input.accountId}_${index}`;
      this.invoiceReferences.set(reference, {
        accountId: input.accountId,
        vendorTransactionId: item.vendorTransactionId,
      });
      return {
        reference,
        occurredAt: item.occurredAt,
        description: item.description,
        status: item.status,
        total: item.total,
        formattedTotal: item.formattedTotal,
        invoiceAvailable: item.invoiceAvailable,
      };
    });
    const result = { records, nextCursor: input.page.nextCursor };
    this.historyByAccount.set(input.accountId, result);
    return result;
  }

  async resolveInvoiceReference(input: { accountId: string; reference: string }) {
    const mapping = this.invoiceReferences.get(input.reference);
    return mapping?.accountId === input.accountId
      ? { vendorTransactionId: mapping.vendorTransactionId }
      : null;
  }

  async listReconciliationCandidates(input: {
    limit: number;
  }): Promise<readonly ReconciliationCandidate[]> {
    return this.reconciliationCandidates.slice(0, input.limit);
  }

  async applyReconciliation(command: ReconciliationApplyCommand): Promise<ProjectionApplyResult> {
    this.lastReconciliationSource = command.source;
    const existing = this.projections.get(command.candidate.accountId) ?? null;
    if (
      existing !== null &&
      existing.state === command.entitlementState &&
      existing.nextBilledAt === (command.vendorSubscription?.nextBilledAt ?? null)
    ) {
      return { state: "duplicate", projection: existing, outboxEvent: null };
    }
    const projectionVersion =
      (command.candidate.currentProjection?.projectionVersion ??
        existing?.projectionVersion ??
        0n) + 1n;
    const projection: EntitlementProjection = {
      entitlementId:
        existing?.entitlementId ??
        command.candidate.currentProjection?.entitlementId ??
        FAKE_ENTITLEMENT_ID,
      accountId: command.candidate.accountId,
      validFrom:
        existing?.validFrom ?? command.candidate.currentProjection?.validFrom ?? command.checkedAt,
      projectionVersion,
      currentMajorVersion:
        command.offer?.entitlementPolicy.currentMajorVersion ??
        existing?.currentMajorVersion ??
        command.candidate.currentProjection?.currentMajorVersion ??
        null,
      state: command.entitlementState,
      subscriptionStatus: command.subscriptionStatus,
      offerCode: command.offer?.code ?? existing?.offerCode ?? null,
      vendorCustomerId:
        command.vendorSubscription?.vendorCustomerId ??
        command.vendorTransaction?.vendorCustomerId ??
        command.candidate.vendorCustomerId ??
        existing?.vendorCustomerId ??
        null,
      vendorSubscriptionId:
        command.vendorSubscription?.vendorSubscriptionId ??
        command.vendorTransaction?.vendorSubscriptionId ??
        command.candidate.vendorSubscriptionId ??
        existing?.vendorSubscriptionId ??
        null,
      nextBilledAt: command.vendorSubscription?.nextBilledAt ?? null,
      currentPeriodEndsAt: command.vendorSubscription?.currentPeriodEndsAt ?? null,
      cancelEffectiveAt: command.vendorSubscription?.cancellationEffectiveAt ?? null,
      graceEndsAt: command.graceEndsAt,
      sourceCursor: {
        occurredAt: command.source.observedAt,
        resourceUpdatedAt: command.source.resourceUpdatedAt ?? null,
        eventId: `reconciliation:${command.source.reconciliationRunId}`,
      },
    };
    const outbox = outboxForReconciliation(
      command,
      existing?.state ?? command.candidate.currentProjection?.state ?? null,
      projection,
    );
    this.projections.set(command.candidate.accountId, projection);
    this.outbox.push(outbox);
    const snapshot = this.snapshots.get(command.candidate.accountId);
    if (snapshot !== undefined) {
      Object.assign(snapshot, {
        offerCode: projection.offerCode,
        entitlementState: projection.state,
        subscriptionStatus: projection.subscriptionStatus,
        currentPeriodEndsAt: projection.currentPeriodEndsAt,
        nextBilledAt: projection.nextBilledAt,
        cancelEffectiveAt: projection.cancelEffectiveAt,
        graceEndsAt: projection.graceEndsAt,
        lastReconciledAt: command.checkedAt,
        projectionUpdatedAt: command.checkedAt,
      });
    }
    return { state: "applied", projection, outboxEvent: outbox };
  }
}

function camelKey(value: string): string {
  return value.replace(/_([a-z])/g, (_match, character: string) => character.toUpperCase());
}

function camelize(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(camelize);
  if (typeof value !== "object" || value === null) return value;
  return Object.fromEntries(
    Object.entries(value).map(([key, nested]) => [camelKey(key), camelize(nested)]),
  );
}

export class FakePaddleGateway implements PaddleCommerceGateway {
  readonly environment = "sandbox" as const;
  readonly subscriptions = new Map<string, PaddleSubscriptionSnapshot>();
  readonly transactions = new Map<
    string,
    PaddleTransactionSnapshot & { correlationId: string | null }
  >();
  pricePreviewFailure: unknown = null;
  checkoutFailure: unknown = null;
  mutationFailure: unknown = null;
  transactionPage: PaddleTransactionHistoryPage = {
    items: [],
    nextCursor: null,
  };
  lastCheckoutInput: Parameters<PaddleCommerceGateway["createCheckout"]>[0] | null = null;
  lastPortalInput: Parameters<PaddleCommerceGateway["createCustomerPortalSession"]>[0] | null =
    null;
  lastHistoryInput: Parameters<PaddleCommerceGateway["listTransactions"]>[0] | null = null;

  async readCataloguePrices(
    vendorPriceIds: readonly string[],
  ): Promise<readonly PaddleCataloguePrice[]> {
    return fakeOffers
      .filter((offer) => vendorPriceIds.includes(offer.vendorPriceId))
      .map((offer) => ({
        vendorPriceId: offer.vendorPriceId,
        status: "active",
        unitPrice: offer.expectedBasePrice,
        billingCycle:
          offer.billingTerm === "one_time"
            ? null
            : {
                interval: offer.billingTerm === "monthly" ? "month" : "year",
                frequency: 1,
              },
        taxMode: "account_setting",
      }));
  }

  async previewPrices(input: Parameters<PaddleCommerceGateway["previewPrices"]>[0]) {
    if (this.pricePreviewFailure !== null) throw this.pricePreviewFailure;
    return {
      currencyCode: "GBP",
      generatedAt: "2026-08-29T12:00:00.000Z",
      lines: fakeOffers
        .filter((offer) => input.vendorPriceIds.includes(offer.vendorPriceId))
        .map((offer) => ({
          vendorPriceId: offer.vendorPriceId,
          total: offer.expectedBasePrice,
          formattedTotal: offer.fallback.formattedTotal.replace("From ", ""),
          tax: { amount: "0", currencyCode: "GBP" },
          formattedTax: "£0.00",
          taxRate: "0",
        })),
    };
  }

  async createCheckout(input: Parameters<PaddleCommerceGateway["createCheckout"]>[0]) {
    this.lastCheckoutInput = input;
    if (this.checkoutFailure !== null) throw this.checkoutFailure;
    return {
      vendorTransactionId: `txn_fixture_${input.correlationId}`,
      checkoutUrl: `https://sandbox-checkout.paddle.com/checkout/${input.correlationId}`,
    };
  }

  async createCustomerPortalSession(
    input: Parameters<PaddleCommerceGateway["createCustomerPortalSession"]>[0],
  ) {
    this.lastPortalInput = input;
    return {
      url: "https://sandbox-login.paddle.com/customer/fixture",
      expiresAt: "2026-08-29T12:05:00.000Z",
    };
  }

  async listTransactions(input: Parameters<PaddleCommerceGateway["listTransactions"]>[0]) {
    this.lastHistoryInput = input;
    return this.transactionPage;
  }

  async getInvoice(input: { vendorTransactionId: string }) {
    return {
      url: `https://sandbox-invoice.paddle.com/${input.vendorTransactionId}.pdf`,
      expiresAt: "2026-08-29T12:05:00.000Z",
    };
  }

  async findTransaction(input: {
    vendorCustomerId: string | null;
    vendorTransactionId: string | null;
    checkoutCorrelationId: string | null;
  }): Promise<PaddleTransactionSnapshot | null> {
    const transaction =
      input.vendorTransactionId === null
        ? [...this.transactions.values()].find(
            (candidate) => candidate.correlationId === input.checkoutCorrelationId,
          )
        : this.transactions.get(input.vendorTransactionId);
    if (
      transaction === undefined ||
      (input.vendorCustomerId === null
        ? input.checkoutCorrelationId === null ||
          transaction.correlationId !== input.checkoutCorrelationId
        : transaction.vendorCustomerId !== input.vendorCustomerId)
    ) {
      return null;
    }
    const { correlationId: _correlationId, ...snapshot } = transaction;
    return snapshot;
  }

  async previewSubscriptionChange(input: { vendorSubscriptionId: string; vendorPriceId: string }) {
    const subscription = this.subscriptions.get(input.vendorSubscriptionId);
    if (subscription === undefined) throw new Error("Unknown subscription");
    return {
      status: subscription.status,
      subscriptionVersion: subscription.version,
      effectiveAt: "2026-08-29T12:00:00.000Z",
      immediateCharge: {
        total: { amount: "1250", currencyCode: "GBP" },
        formattedTotal: "£12.50",
        taxDisclosure: "Includes tax where required",
      },
      nextCharge: {
        total: { amount: "15000", currencyCode: "GBP" },
        formattedTotal: "£150.00",
        taxDisclosure: "Includes tax where required",
        at: subscription.nextBilledAt ?? "2026-09-29T12:00:00.000Z",
      },
    };
  }

  async applySubscriptionChange(input: { vendorSubscriptionId: string; vendorPriceId: string }) {
    if (this.mutationFailure !== null) throw this.mutationFailure;
    const subscription = this.subscriptions.get(input.vendorSubscriptionId);
    if (subscription === undefined) throw new Error("Unknown subscription");
    const updated = { ...subscription, vendorPriceIds: [input.vendorPriceId] };
    this.subscriptions.set(input.vendorSubscriptionId, updated);
    return updated;
  }

  async cancelAtPeriodEnd(input: { vendorSubscriptionId: string }) {
    if (this.mutationFailure !== null) throw this.mutationFailure;
    const subscription = this.subscriptions.get(input.vendorSubscriptionId);
    if (subscription === undefined) throw new Error("Unknown subscription");
    const updated = {
      ...subscription,
      cancellationEffectiveAt: subscription.currentPeriodEndsAt,
    };
    this.subscriptions.set(input.vendorSubscriptionId, updated);
    return updated;
  }

  async getSubscription(input: { vendorSubscriptionId: string }) {
    const subscription = this.subscriptions.get(input.vendorSubscriptionId);
    if (subscription === undefined) throw new Error("Unknown subscription");
    return { ...subscription };
  }

  async verifyWebhook(input: { rawBody: string; signature: string; receivedAt: Date }) {
    verifyPaddleSignatureHmac({
      rawBody: input.rawBody,
      secret: FAKE_WEBHOOK_SECRET,
      signatureHeader: input.signature,
      receivedAt: input.receivedAt,
    });
    return {
      event: normalizePaddleEvent({
        event: camelize(JSON.parse(input.rawBody)),
        rawBody: input.rawBody,
        environment: this.environment,
      }),
    };
  }
}

export class FakeTelemetry implements SafeBillingTelemetry {
  readonly events: Array<{ type: "count" | "timing" | "error"; name: string }> = [];
  count(name: string): void {
    this.events.push({ type: "count", name });
  }
  timing(name: string): void {
    this.events.push({ type: "timing", name });
  }
  error(name: string): void {
    this.events.push({ type: "error", name });
  }
}

export interface FakeBillingHarness {
  dependencies: BillingDependencies;
  application: ReturnType<typeof createBillingApplication>;
  store: InMemoryBillingStore;
  paddle: FakePaddleGateway;
  telemetry: FakeTelemetry;
  principal: BillingPrincipal;
  context: AccountBillingContext;
  authorizations: Array<{
    permission: string;
    freshAuthentication: boolean;
    stepUpOperation: string | null;
  }>;
  setNow(value: string): void;
}

export function createFakeBillingHarness(): FakeBillingHarness {
  const principal: BillingPrincipal = {
    actorId: "usr_fixture_owner",
    accountId: "acct_fixture_owner",
    organisationId: null,
    roles: ["owner"],
    authenticationTime: "2026-08-29T11:59:00.000Z",
  };
  const context: AccountBillingContext = {
    accountId: principal.accountId,
    organisationId: null,
    vendorCustomerId: "ctm_sandbox_fixture_owner",
    vendorSubscriptionId: "sub_sandbox_fixture_owner",
    subscriptionVersion: "2026-08-29T11:00:00.000Z",
    activeOfferCode: "pro:monthly",
    locale: "en-GB",
  };
  const store = new InMemoryBillingStore(context);
  const paddle = new FakePaddleGateway();
  paddle.subscriptions.set(context.vendorSubscriptionId!, {
    vendorCustomerId: context.vendorCustomerId!,
    vendorSubscriptionId: context.vendorSubscriptionId!,
    status: "active",
    version: context.subscriptionVersion!,
    vendorPriceIds: [fakeOffers[1]!.vendorPriceId],
    nextBilledAt: "2026-09-29T12:00:00.000Z",
    currentPeriodEndsAt: "2026-09-29T12:00:00.000Z",
    cancellationEffectiveAt: null,
    recurringTotal: {
      formattedTotal: "£15.00",
      taxDisclosure: "Tax calculated by Paddle",
    },
  });
  const telemetry = new FakeTelemetry();
  const authorizations: FakeBillingHarness["authorizations"] = [];
  let now = new Date("2026-08-29T12:00:00.000Z");
  let id = 0;
  const dependencies: BillingDependencies = {
    clock: { now: () => new Date(now) },
    ids: {
      next(prefix) {
        id += 1;
        return `${prefix}_${id.toString().padStart(6, "0")}_fixture_token`;
      },
    },
    principals: { requirePrincipal: async () => principal },
    authorizer: {
      async requirePermission(candidate, permission, options) {
        if (candidate.actorId !== principal.actorId) {
          throw new BillingError("access_denied", "Denied", {
            httpStatus: 403,
          });
        }
        authorizations.push({
          permission,
          freshAuthentication: options?.freshAuthentication ?? false,
          stepUpOperation: options?.stepUpOperation ?? null,
        });
      },
    },
    requests: {
      requestId: () => "request_fixture_000001",
      idempotencyKey: (scope) => `idempotency_${scope}_fixture_000001`,
      pricingLocation: async () => ({ countryCode: "GB" }),
    },
    handoffUrls: {
      validateBrowserHandoff(value, purpose) {
        try {
          const url = new URL(value);
          const trusted =
            url.protocol === "https:" &&
            (purpose === "paddle.checkout"
              ? url.hostname === "ipxease.test" ||
                url.hostname === "paddle.com" ||
                url.hostname.endsWith(".paddle.com")
              : url.hostname === "paddle.com" || url.hostname.endsWith(".paddle.com"));
          return trusted
            ? { allowed: true, purpose, url: url.toString() }
            : { allowed: false, purpose, reason: "origin_denied" };
        } catch {
          return { allowed: false, purpose, reason: "invalid_url" };
        }
      },
      isTrustedInvoice(value) {
        try {
          const url = new URL(value);
          return (
            url.protocol === "https:" &&
            (url.hostname === "paddle.com" ||
              url.hostname.endsWith(".paddle.com") ||
              /^paddle-(?:sandbox|production)-invoice-service-pdfs\.s3\.amazonaws\.com$/.test(
                url.hostname,
              ))
          );
        } catch {
          return false;
        }
      },
    },
    catalogue: {
      supportedLocales: () => ["en-GB", "en-US"],
      launchOffers: async () => fakeOffers,
    },
    paddle,
    store,
    telemetry,
    previewTtlSeconds: 600,
    pastDueGraceSeconds: 7 * 24 * 60 * 60,
  };
  return {
    dependencies,
    application: createBillingApplication(dependencies),
    store,
    paddle,
    telemetry,
    principal,
    context,
    authorizations,
    setNow(value) {
      now = new Date(value);
    },
  };
}
