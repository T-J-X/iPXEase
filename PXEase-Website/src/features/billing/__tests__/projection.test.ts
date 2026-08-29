import assert from "node:assert/strict";
import test from "node:test";

import { ingestPaddleWebhook } from "../application/webhook-ingress";
import { processPaddleEvents } from "../jobs/process-paddle-events";
import { createFakeBillingHarness } from "../__fixtures__/fake-runtime";
import { signedPaddleFixture } from "../__fixtures__/paddle-events";
import {
  isBillingEntitlementEventV1,
  parseBillingEntitlementEventV1,
} from "../public/billing-entitlement-event";

test("shuffled deliveries cannot let an older event overwrite newer state", async () => {
  const harness = createFakeBillingHarness();
  const newer = signedPaddleFixture({
    eventId: "evt_newer_fixture",
    eventType: "subscription.canceled",
    occurredAt: "2026-08-29T14:00:00.000Z",
    updatedAt: "2026-08-29T14:00:00.000Z",
    status: "canceled",
  });
  const older = signedPaddleFixture({
    eventId: "evt_older_fixture",
    eventType: "subscription.activated",
    occurredAt: "2026-08-29T13:00:00.000Z",
    updatedAt: "2026-08-29T13:00:00.000Z",
    status: "active",
  });
  await ingestPaddleWebhook(harness.dependencies, newer);
  await ingestPaddleWebhook(harness.dependencies, older);
  const result = await processPaddleEvents(harness.dependencies, {
    workerId: "worker_fixture",
  });
  assert.equal(result.applied, 1);
  assert.equal(result.staleOrDuplicate, 1);
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "expired",
  );
  assert.equal(harness.store.outbox.length, 1);
  assert.equal(harness.store.outbox[0]?.entitlement.status, "expired");
});

test("full refunds and chargebacks emit durable licensing transitions", async () => {
  const harness = createFakeBillingHarness();
  const refund = signedPaddleFixture({
    eventId: "evt_refund_fixture",
    eventType: "adjustment.updated",
    occurredAt: "2026-08-29T15:00:00.000Z",
    updatedAt: "2026-08-29T15:00:00.000Z",
    status: "approved",
    adjustmentAction: "refund",
    adjustmentType: "full",
  });
  await ingestPaddleWebhook(harness.dependencies, refund);
  await processPaddleEvents(harness.dependencies, {
    workerId: "worker_refund",
  });
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "refunded",
  );
  assert.equal(harness.store.outbox.at(-1)?.transition.reason, "refund");

  const chargeback = signedPaddleFixture({
    eventId: "evt_chargeback_fixture",
    eventType: "adjustment.updated",
    occurredAt: "2026-08-29T16:00:00.000Z",
    updatedAt: "2026-08-29T16:00:00.000Z",
    status: "approved",
    adjustmentAction: "chargeback",
    adjustmentType: "full",
  });
  await ingestPaddleWebhook(harness.dependencies, chargeback);
  await processPaddleEvents(harness.dependencies, {
    workerId: "worker_chargeback",
  });
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "chargeback_hold",
  );
  assert.equal(harness.store.outbox.at(-1)?.transition.reason, "chargeback");
});

test("a pending chargeback warning immediately holds entitlement", async () => {
  const harness = createFakeBillingHarness();
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_chargeback_warning_fixture",
      eventType: "adjustment.created",
      status: "pending_approval",
      adjustmentAction: "chargeback_warning",
      adjustmentType: "full",
    }),
  );
  await processPaddleEvents(harness.dependencies, {
    workerId: "worker_chargeback_warning",
  });
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "chargeback_hold",
  );
});

test("conflicting cross-account vendor identifiers go to manual review", async () => {
  const harness = createFakeBillingHarness();
  harness.store.contexts.set("acct_fixture_attacker", {
    accountId: "acct_fixture_attacker",
    organisationId: null,
    vendorCustomerId: "ctm_sandbox_fixture_attacker",
    vendorSubscriptionId: "sub_sandbox_fixture_attacker",
    subscriptionVersion: "2026-08-29T11:00:00.000Z",
    activeOfferCode: "pro:monthly",
    locale: "en-GB",
  });
  const tampered = signedPaddleFixture({
    eventId: "evt_cross_owner_fixture",
    customerId: "ctm_sandbox_fixture_attacker",
    subscriptionId: harness.context.vendorSubscriptionId,
    eventType: "transaction.completed",
    correlationId: null,
  });
  await ingestPaddleWebhook(harness.dependencies, tampered);
  const result = await processPaddleEvents(harness.dependencies, {
    workerId: "worker_tamper",
  });
  assert.equal(result.manualReview, 1);
  assert.equal(harness.store.outbox.length, 0);
  assert.equal(
    [...harness.store.webhookEvents.values()][0]?.processingState,
    "manual_review",
  );
});

test("outbox identity and ordering data are stable and licensing-complete", async () => {
  const harness = createFakeBillingHarness();
  const paid = signedPaddleFixture({
    eventId: "evt_paid_fixture",
    eventType: "transaction.completed",
    subscriptionId: null,
    priceId: "pri_sandbox_personal_fixture",
    correlationId: null,
  });
  await ingestPaddleWebhook(harness.dependencies, paid);
  await processPaddleEvents(harness.dependencies, { workerId: "worker_paid" });
  const event = harness.store.outbox[0]!;
  assert.equal(event.idempotencyKey, event.eventId);
  assert.equal(event.topic, "billing.entitlement.changed.v1");
  assert.equal(event.entitlement.plan, "personal");
  assert.equal(event.entitlement.billingTerm, "one_time");
  assert.equal(event.entitlement.validFrom, event.occurredAt);
  assert.equal(event.entitlement.accessExpiresAt, null);
  assert.equal(event.entitlement.currentMajorVersion, 1);
  assert.equal(event.entitlement.offlineEntitlement, "not_allowed");
  assert.equal(event.entitlement.maxDevices, 2);
  assert.equal(event.ordering.sourceEventId, "evt_paid_fixture");
  assert.match(event.reconciliation.cursor, /evt_paid_fixture/);
  assert.deepEqual(
    parseBillingEntitlementEventV1(JSON.stringify(event)),
    event,
  );
  assert.equal(isBillingEntitlementEventV1(event), true);

  const enlargedRights = structuredClone(event) as unknown as {
    entitlement: { offlineEntitlement: string; maxDevices: number };
  };
  enlargedRights.entitlement.offlineEntitlement = "allowed";
  enlargedRights.entitlement.maxDevices = 25;
  assert.throws(
    () => parseBillingEntitlementEventV1(enlargedRights),
    TypeError,
  );

  const unorderedVersion = structuredClone(event) as unknown as {
    ordering: { projectionVersion: string };
  };
  unorderedVersion.ordering.projectionVersion = "latest";
  assert.throws(
    () => parseBillingEntitlementEventV1(unorderedVersion),
    TypeError,
  );
});

test("Business projection is organisation-owned and capped at the launch policy", async () => {
  const harness = createFakeBillingHarness();
  harness.store.contexts.set(harness.context.accountId, {
    ...harness.context,
    organisationId: "org_fixture_owner",
    activeOfferCode: "business:annual",
  });
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_business_paid_fixture",
      eventType: "transaction.completed",
      priceId: "pri_sandbox_business_annual_fixture",
      correlationId: null,
    }),
  );
  const result = await processPaddleEvents(harness.dependencies, {
    workerId: "worker_business_paid",
  });
  assert.equal(result.applied, 1);
  const event = parseBillingEntitlementEventV1(harness.store.outbox[0]);
  assert.deepEqual(event.owner, {
    kind: "organisation",
    id: "org_fixture_owner",
  });
  assert.equal(event.entitlement.plan, "business");
  assert.equal(event.entitlement.billingTerm, "annual");
  assert.equal(event.entitlement.currentMajorVersion, null);
  assert.equal(event.entitlement.offlineEntitlement, "allowed");
  assert.equal(event.entitlement.maxDevices, 10);
});

test("later transitions preserve the original entitlement validity start", async () => {
  const harness = createFakeBillingHarness();
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_entitlement_started_fixture",
      eventType: "subscription.activated",
      occurredAt: "2026-08-29T12:00:00.000Z",
      updatedAt: "2026-08-29T12:00:00.000Z",
    }),
  );
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_entitlement_changed_fixture",
      eventType: "subscription.updated",
      occurredAt: "2026-08-29T13:00:00.000Z",
      updatedAt: "2026-08-29T13:00:00.000Z",
    }),
  );
  await processPaddleEvents(harness.dependencies, {
    workerId: "worker_valid_from",
  });
  assert.equal(harness.store.outbox.length, 2);
  assert.equal(
    harness.store.outbox[1]?.entitlement.validFrom,
    harness.store.outbox[0]?.entitlement.validFrom,
  );
});

test("Business payment without an organisation fails closed for manual review", async () => {
  const harness = createFakeBillingHarness();
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_business_wrong_owner_fixture",
      eventType: "transaction.completed",
      priceId: "pri_sandbox_business_annual_fixture",
      correlationId: null,
    }),
  );
  const result = await processPaddleEvents(harness.dependencies, {
    workerId: "worker_business_wrong_owner",
  });
  assert.equal(result.manualReview, 1);
  assert.equal(harness.store.outbox.length, 0);
});

test("a later transaction event cannot regress an active subscription", async () => {
  const harness = createFakeBillingHarness();
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_active_cross_resource",
      eventType: "subscription.activated",
      occurredAt: "2026-08-29T12:00:00.000Z",
      updatedAt: "2026-08-29T12:00:00.000Z",
    }),
  );
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_paid_cross_resource",
      eventType: "transaction.completed",
      occurredAt: "2026-08-29T12:01:00.000Z",
      updatedAt: "2026-08-29T12:01:00.000Z",
    }),
  );
  const result = await processPaddleEvents(harness.dependencies, {
    workerId: "worker_cross_resource",
  });
  assert.equal(result.applied, 1);
  assert.equal(result.staleOrDuplicate, 1);
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "active",
  );
});

test("payment for an unknown vendor price cannot use the account's current offer", async () => {
  const harness = createFakeBillingHarness();
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_unknown_price_fixture",
      eventType: "transaction.completed",
      priceId: "pri_sandbox_unmapped_fixture",
      correlationId: null,
    }),
  );
  const result = await processPaddleEvents(harness.dependencies, {
    workerId: "worker_unknown_price",
  });
  assert.equal(result.manualReview, 1);
  assert.equal(harness.store.outbox.length, 0);
});

test("failed initial payment cannot create grace or regress active access", async () => {
  const initial = createFakeBillingHarness();
  await ingestPaddleWebhook(
    initial.dependencies,
    signedPaddleFixture({
      eventId: "evt_initial_payment_failed_fixture",
      eventType: "transaction.payment_failed",
      subscriptionId: null,
      priceId: "pri_sandbox_personal_fixture",
      correlationId: null,
      status: "past_due",
    }),
  );
  await processPaddleEvents(initial.dependencies, {
    workerId: "worker_initial_payment_failed",
  });
  assert.equal(
    initial.store.projections.get(initial.context.accountId)?.state,
    "pending_payment",
  );

  const mature = createFakeBillingHarness();
  await ingestPaddleWebhook(
    mature.dependencies,
    signedPaddleFixture({
      eventId: "evt_active_before_failed_fixture",
      eventType: "subscription.activated",
      occurredAt: "2026-08-29T12:00:00.000Z",
      updatedAt: "2026-08-29T12:00:00.000Z",
    }),
  );
  await ingestPaddleWebhook(
    mature.dependencies,
    signedPaddleFixture({
      eventId: "evt_failed_after_active_fixture",
      eventType: "transaction.payment_failed",
      subscriptionId: null,
      priceId: "pri_sandbox_personal_fixture",
      correlationId: null,
      status: "past_due",
      occurredAt: "2026-08-29T13:00:00.000Z",
      updatedAt: "2026-08-29T13:00:00.000Z",
    }),
  );
  const result = await processPaddleEvents(mature.dependencies, {
    workerId: "worker_failed_after_active",
  });
  assert.equal(result.applied, 1);
  assert.equal(result.staleOrDuplicate, 1);
  assert.equal(
    mature.store.projections.get(mature.context.accountId)?.state,
    "active",
  );
});

test("unsupported subscription status cannot project active access", async () => {
  const harness = createFakeBillingHarness();
  await ingestPaddleWebhook(
    harness.dependencies,
    signedPaddleFixture({
      eventId: "evt_paused_subscription_fixture",
      eventType: "subscription.updated",
      status: "paused",
    }),
  );
  await processPaddleEvents(harness.dependencies, {
    workerId: "worker_paused_subscription",
  });
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "manual_review",
  );
  assert.equal(harness.store.outbox[0]?.entitlement.status, "manual_review");
});
