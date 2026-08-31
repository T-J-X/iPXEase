import assert from "node:assert/strict";
import test from "node:test";

import type {
  EntitlementState,
  NormalizedPaddleEvent,
  NormalizedPaddleResource,
} from "../domain/types";
import {
  findLaunchOffer,
  parseLaunchOfferCode,
  validateLaunchCatalogue,
} from "../domain/catalogue";
import { BillingError } from "../domain/errors";
import { entitlementTransitionMayApply, transitionForPaddleEvent } from "../domain/entitlement";
import { compareProjectionCursors, eventCanAdvanceProjection } from "../domain/event-order";
import { ingestPaddleWebhook } from "../application/webhook-ingress";
import { processPaddleEvents } from "../jobs/process-paddle-events";
import { reconcilePaddle } from "../jobs/reconcile-paddle";
import { validatePaddleCatalogue } from "../jobs/validate-paddle-catalogue";
import { createFakeBillingHarness, fakeOffers } from "../__fixtures__/fake-runtime";
import { signedPaddleFixture } from "../__fixtures__/paddle-events";

function paddleEvent(
  eventType: string,
  resource: Partial<NormalizedPaddleResource> = {},
): NormalizedPaddleEvent {
  return {
    provider: "paddle",
    environment: "sandbox",
    eventId: `evt_${eventType.replaceAll(".", "_")}_fixture`,
    eventType,
    occurredAt: "2026-08-29T12:00:00.000Z",
    notificationId: "ntf_state_matrix_fixture",
    bodyDigest: "a".repeat(64),
    resource: {
      kind: eventType.startsWith("subscription.")
        ? "subscription"
        : eventType.startsWith("transaction.")
          ? "transaction"
          : eventType.startsWith("adjustment.")
            ? "adjustment"
            : "unknown",
      id: "resource_state_matrix_fixture",
      updatedAt: "2026-08-29T12:00:00.000Z",
      status: "active",
      customerId: "ctm_sandbox_fixture_owner",
      subscriptionId: "sub_sandbox_fixture_owner",
      transactionId: null,
      priceIds: ["pri_sandbox_pro_monthly_fixture"],
      nextBilledAt: "2026-09-29T12:00:00.000Z",
      currentPeriodEndsAt: "2026-09-29T12:00:00.000Z",
      scheduledChangeAction: null,
      scheduledChangeEffectiveAt: null,
      adjustmentAction: null,
      adjustmentType: null,
      amount: null,
      correlationId: null,
      ...resource,
    },
  };
}

void test("entitlement transitions cover mature, grace, cancellation and review states", () => {
  assert.deepEqual(
    transitionForPaddleEvent(
      paddleEvent("subscription.updated", {
        status: "active",
        scheduledChangeAction: "cancel",
      }),
    ),
    {
      entitlementState: "cancel_scheduled",
      subscriptionStatus: "active",
      reason: "subscription_changed",
    },
  );
  assert.equal(
    transitionForPaddleEvent(paddleEvent("subscription.updated", { status: "past_due" }))
      ?.entitlementState,
    "past_due_grace",
  );
  assert.equal(
    transitionForPaddleEvent(paddleEvent("subscription.updated", { status: "canceled" }))
      ?.entitlementState,
    "expired",
  );
  assert.equal(
    transitionForPaddleEvent(paddleEvent("subscription.activated", { status: "paused" }))
      ?.entitlementState,
    "manual_review",
  );
  assert.equal(
    transitionForPaddleEvent(paddleEvent("subscription.past_due"))?.entitlementState,
    "past_due_grace",
  );
  assert.equal(
    transitionForPaddleEvent(paddleEvent("transaction.past_due", { subscriptionId: null }))
      ?.entitlementState,
    "pending_payment",
  );
  assert.equal(
    transitionForPaddleEvent(paddleEvent("transaction.payment_failed"))?.entitlementState,
    "past_due_grace",
  );
  assert.equal(
    transitionForPaddleEvent(
      paddleEvent("adjustment.updated", {
        status: "pending_approval",
        adjustmentAction: "refund",
        adjustmentType: "full",
      }),
    ),
    null,
  );
  assert.deepEqual(
    transitionForPaddleEvent(
      paddleEvent("adjustment.updated", {
        status: "approved",
        adjustmentAction: "refund",
        adjustmentType: "full",
        subscriptionId: null,
      }),
    ),
    {
      entitlementState: "refunded",
      subscriptionStatus: "none",
      reason: "refund",
    },
  );
  assert.equal(
    transitionForPaddleEvent(
      paddleEvent("adjustment.updated", {
        status: "approved",
        adjustmentAction: "refund",
        adjustmentType: "partial",
      }),
    )?.entitlementState,
    "manual_review",
  );
  assert.equal(transitionForPaddleEvent(paddleEvent("transaction.created")), null);

  assert.equal(
    entitlementTransitionMayApply({
      current: "active",
      next: "paid_provisioning",
      eventType: "transaction.completed",
      reason: "payment_completed",
    }),
    false,
  );
  assert.equal(
    entitlementTransitionMayApply({
      current: "active",
      next: "pending_payment",
      eventType: "transaction.payment_failed",
      reason: "subscription_past_due",
    }),
    false,
  );
  assert.equal(
    entitlementTransitionMayApply({
      current: "refunded",
      next: "active",
      eventType: "subscription.updated",
      reason: "subscription_changed",
    }),
    false,
  );
  assert.equal(
    entitlementTransitionMayApply({
      current: "refunded",
      next: "chargeback_hold",
      eventType: "adjustment.updated",
      reason: "chargeback",
    }),
    true,
  );
  assert.equal(
    entitlementTransitionMayApply({
      current: "expired",
      next: "active",
      eventType: "subscription.updated",
      reason: "subscription_changed",
    }),
    false,
  );
  assert.equal(
    entitlementTransitionMayApply({
      current: "expired",
      next: "active",
      eventType: "subscription.resumed",
      reason: "subscription_changed",
    }),
    true,
  );
  assert.equal(
    entitlementTransitionMayApply({
      current: "expired",
      next: "active",
      eventType: "reconciliation",
      reason: "reconciliation",
    }),
    true,
  );
});

void test("projection ordering uses resource time, occurrence time and stable identity", () => {
  const base = {
    occurredAt: "2026-08-29T12:00:00.000Z",
    resourceUpdatedAt: null,
    eventId: "evt_b_fixture",
  };
  assert(compareProjectionCursors(base, { ...base, eventId: "evt_c_fixture" }) < 0);
  assert(
    compareProjectionCursors(
      { ...base, resourceUpdatedAt: "2026-08-29T13:00:00.000Z" },
      { ...base, occurredAt: "2026-08-29T12:30:00.000Z" },
    ) > 0,
  );
  assert(
    compareProjectionCursors(
      { ...base, occurredAt: "2026-08-29T11:00:00.000Z" },
      { ...base, occurredAt: "2026-08-29T12:00:00.000Z" },
    ) < 0,
  );
  assert.equal(eventCanAdvanceProjection(null, paddleEvent("subscription.updated")), true);
  assert.equal(
    eventCanAdvanceProjection(
      { ...base, occurredAt: "2026-08-29T13:00:00.000Z" },
      paddleEvent("subscription.updated"),
    ),
    false,
  );
  assert.throws(
    () => compareProjectionCursors({ ...base, occurredAt: "invalid" }, base),
    TypeError,
  );
});

void test("catalogue validation rejects malformed rights and reports every vendor drift class", async () => {
  assert.deepEqual(parseLaunchOfferCode("personal:one_time"), {
    offerKey: "personal",
    billingTerm: "one_time",
  });
  assert.deepEqual(parseLaunchOfferCode("pro:annual"), {
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.deepEqual(parseLaunchOfferCode("business:annual"), {
    offerKey: "business",
    billingTerm: "annual",
  });
  assert.equal(findLaunchOffer(fakeOffers, "personal", "monthly"), null);

  const emptyVendor = fakeOffers.map((offer) =>
    offer.code === "personal:one_time" ? { ...offer, vendorPriceId: " " } : offer,
  );
  assert(
    validateLaunchCatalogue(emptyVendor).issues.some(
      (issue) => issue.code === "empty_vendor_price",
    ),
  );
  const identityMismatch = fakeOffers.map((offer) =>
    offer.code === "personal:one_time" ? { ...offer, code: "pro:annual" as const } : offer,
  );
  assert(
    validateLaunchCatalogue(identityMismatch).issues.some(
      (issue) => issue.code === "offer_identity_mismatch",
    ),
  );
  const invalidPrice = fakeOffers.map((offer) =>
    offer.code === "pro:monthly"
      ? { ...offer, expectedBasePrice: { amount: "0", currencyCode: "gbp" } }
      : offer,
  );
  assert(
    validateLaunchCatalogue(invalidPrice).issues.some(
      (issue) => issue.code === "invalid_expected_price",
    ),
  );

  const local = createFakeBillingHarness();
  local.dependencies.catalogue.launchOffers = async () => [];
  const localDrift = await validatePaddleCatalogue(local.dependencies);
  assert.equal(localDrift.valid, false);
  assert(localDrift.drift.every((issue) => issue.code === "local_mapping_invalid"));

  const vendor = createFakeBillingHarness();
  const prices = await vendor.paddle.readCataloguePrices(
    fakeOffers.map((offer) => offer.vendorPriceId),
  );
  vendor.paddle.readCataloguePrices = async () =>
    prices.slice(1).map((price, index) =>
      index === 0
        ? {
            ...price,
            status: "archived" as const,
            unitPrice: { amount: "1", currencyCode: "USD" },
            billingCycle: { interval: "week" as const, frequency: 2 },
          }
        : price,
    );
  const vendorDrift = await validatePaddleCatalogue(vendor.dependencies);
  assert.equal(vendorDrift.valid, false);
  assert.deepEqual(
    new Set(vendorDrift.drift.map((issue) => issue.code)),
    new Set([
      "vendor_price_missing",
      "vendor_price_archived",
      "base_price_mismatch",
      "billing_cycle_mismatch",
    ]),
  );
});

void test("event processing acknowledges ignored events and separates retry from exhaustion", async () => {
  const ignored = createFakeBillingHarness();
  await ingestPaddleWebhook(
    ignored.dependencies,
    signedPaddleFixture({
      eventId: "evt_ignored_state_fixture",
      eventType: "transaction.created",
    }),
  );
  assert.deepEqual(
    await processPaddleEvents(ignored.dependencies, {
      workerId: "worker_ignored",
    }),
    {
      claimed: 1,
      applied: 0,
      staleOrDuplicate: 0,
      ignored: 1,
      manualReview: 0,
      retryableFailures: 0,
    },
  );

  const retryable = createFakeBillingHarness();
  await ingestPaddleWebhook(
    retryable.dependencies,
    signedPaddleFixture({ eventId: "evt_retryable_state_fixture" }),
  );
  retryable.store.resolveEventOwner = async () => {
    throw new Error("synthetic projection storage outage");
  };
  const retryResult = await processPaddleEvents(retryable.dependencies, {
    workerId: "worker_retryable",
    limit: 0,
  });
  assert.equal(retryResult.retryableFailures, 1);
  assert.equal([...retryable.store.webhookEvents.values()][0]?.processingState, "pending");

  const exhausted = createFakeBillingHarness();
  await ingestPaddleWebhook(
    exhausted.dependencies,
    signedPaddleFixture({ eventId: "evt_exhausted_state_fixture" }),
  );
  const stored = [...exhausted.store.webhookEvents.values()][0];
  assert(stored !== undefined);
  stored.attemptCount = 11;
  exhausted.store.resolveEventOwner = async () => {
    throw new Error("synthetic persistent projection failure");
  };
  const exhaustedResult = await processPaddleEvents(exhausted.dependencies, {
    workerId: "worker_exhausted",
    limit: 1_000,
  });
  assert.equal(exhaustedResult.manualReview, 1);
  assert.equal(stored.processingState, "manual_review");
});

void test("reconciliation converges each subscription status and fails closed on vendor errors", async () => {
  const cases: ReadonlyArray<{
    status: string;
    cancellationEffectiveAt: string | null;
    expected: EntitlementState;
  }> = [
    { status: "active", cancellationEffectiveAt: null, expected: "active" },
    {
      status: "active",
      cancellationEffectiveAt: "2026-09-29T12:00:00.000Z",
      expected: "cancel_scheduled",
    },
    { status: "canceled", cancellationEffectiveAt: null, expected: "expired" },
  ];
  await Promise.all(
    cases.map(async (item) => {
      const harness = createFakeBillingHarness();
      harness.store.reconciliationCandidates.push({
        accountId: harness.context.accountId,
        organisationId: null,
        vendorCustomerId: harness.context.vendorCustomerId!,
        vendorSubscriptionId: harness.context.vendorSubscriptionId!,
        currentProjection: null,
        reason: "scheduled",
      });
      const current = harness.paddle.subscriptions.get(harness.context.vendorSubscriptionId!);
      assert(current !== undefined);
      harness.paddle.subscriptions.set(harness.context.vendorSubscriptionId!, {
        ...current,
        status: item.status,
        cancellationEffectiveAt: item.cancellationEffectiveAt,
      });
      const result = await reconcilePaddle(harness.dependencies, { limit: 0 });
      assert.equal(result.converged, 1);
      assert.equal(harness.store.projections.get(harness.context.accountId)?.state, item.expected);
    }),
  );

  const absent = createFakeBillingHarness();
  absent.store.reconciliationCandidates.push({
    accountId: absent.context.accountId,
    organisationId: null,
    currentProjection: null,
    reason: "manual",
  });
  assert.equal((await reconcilePaddle(absent.dependencies, { limit: 999 })).unchanged, 1);

  const failed = createFakeBillingHarness();
  failed.store.reconciliationCandidates.push({
    accountId: failed.context.accountId,
    organisationId: null,
    vendorSubscriptionId: "sub_sandbox_missing_fixture",
    currentProjection: null,
    reason: "provider_drift",
  });
  assert.equal((await reconcilePaddle(failed.dependencies, {})).failed, 1);
});

void test("public account projections expose every entitlement outcome without inference", async () => {
  const cases: ReadonlyArray<{
    state: EntitlementState | null;
    outcome: "not_entitled" | "provisioning" | "active" | "manual_review";
    result: "ready" | "manual_review";
  }> = [
    { state: null, outcome: "not_entitled", result: "ready" },
    { state: "pending_payment", outcome: "not_entitled", result: "ready" },
    { state: "expired", outcome: "not_entitled", result: "ready" },
    { state: "refunded", outcome: "not_entitled", result: "ready" },
    { state: "revoked", outcome: "not_entitled", result: "ready" },
    { state: "paid_provisioning", outcome: "provisioning", result: "ready" },
    { state: "active", outcome: "active", result: "ready" },
    { state: "past_due_grace", outcome: "active", result: "ready" },
    { state: "cancel_scheduled", outcome: "active", result: "ready" },
    {
      state: "chargeback_hold",
      outcome: "manual_review",
      result: "manual_review",
    },
    {
      state: "manual_review",
      outcome: "manual_review",
      result: "manual_review",
    },
  ];
  await Promise.all(
    cases.map(async (item) => {
      const harness = createFakeBillingHarness();
      const snapshot = harness.store.snapshots.get(harness.context.accountId);
      assert(snapshot !== undefined);
      snapshot.entitlementState = item.state;
      snapshot.subscriptionStatus = item.result === "manual_review" ? "manual_review" : "active";
      const projection = await harness.application.getAccountEntitlementOverview();
      assert.equal(projection.state, item.result);
      assert.equal(projection.overview.entitlementState, item.state);
      assert.equal(projection.overview.entitlement.state, item.outcome);
    }),
  );

  const noPlanHarness = createFakeBillingHarness();
  const noPlanSnapshot = noPlanHarness.store.snapshots.get(noPlanHarness.context.accountId);
  assert(noPlanSnapshot !== undefined);
  noPlanSnapshot.offerCode = null;
  const noPlan = await noPlanHarness.application.getAccountEntitlementOverview();
  assert.notEqual(noPlan.state, "degraded");
  if (noPlan.state !== "degraded") assert.equal(noPlan.overview.plan, null);

  const failed = createFakeBillingHarness();
  failed.dependencies.principals.requirePrincipal = async () => {
    throw new Error("synthetic principal store outage");
  };
  assert.equal((await failed.application.getAccountEntitlementOverview()).state, "degraded");
  assert.equal((await failed.application.getBillingSummary()).state, "degraded");
});

void test("pricing, history, invoice and portal reads fail closed on incomplete authority", async () => {
  const malformedLocale = createFakeBillingHarness();
  assert.equal(
    (
      await malformedLocale.application.getPublicPricing({
        locale: "not_@@_a_locale",
      })
    ).state,
    "unsupported_locale",
  );

  const invalidCatalogue = createFakeBillingHarness();
  invalidCatalogue.dependencies.catalogue.launchOffers = async () => [];
  assert.deepEqual(await invalidCatalogue.application.getPublicPricing({ locale: "en-GB" }), {
    state: "error",
    retryable: false,
    supportReference: "request_fixture_000001",
  });

  const failedCatalogue = createFakeBillingHarness();
  failedCatalogue.dependencies.catalogue.launchOffers = async () => {
    throw new Error("synthetic catalogue outage");
  };
  assert.equal(
    (await failedCatalogue.application.getPublicPricing({ locale: "en-GB" })).state,
    "error",
  );

  const omittedPrice = createFakeBillingHarness();
  const originalPreview = omittedPrice.paddle.previewPrices.bind(omittedPrice.paddle);
  omittedPrice.paddle.previewPrices = async (input) => {
    const preview = await originalPreview(input);
    return { ...preview, lines: preview.lines.slice(1) };
  };
  assert.equal(
    (await omittedPrice.application.getPublicPricing({ locale: "en-GB" })).state,
    "fallback",
  );

  const summary = createFakeBillingHarness();
  summary.paddle.getSubscription = async () => {
    throw new Error("synthetic subscription read outage");
  };
  const summaryResult = await summary.application.getBillingSummary();
  assert.equal(summaryResult.state, "ready");
  if (summaryResult.state === "ready") assert.equal(summaryResult.summary.recurringTotal, null);

  const noCustomer = createFakeBillingHarness();
  noCustomer.store.contexts.set(noCustomer.context.accountId, {
    ...noCustomer.context,
    vendorCustomerId: null,
  });
  const emptyHistory = await noCustomer.application.getBillingHistory({});
  assert.equal(emptyHistory.state, "ready");
  if (emptyHistory.state === "ready") assert.equal(emptyHistory.source, "projection");
  assert.equal((await noCustomer.application.createCustomerPortalHandoff()).state, "not_available");

  const failedHistory = createFakeBillingHarness();
  failedHistory.paddle.listTransactions = async () => {
    throw new Error("synthetic history outage");
  };
  failedHistory.store.readBillingHistory = async () => {
    throw new Error("synthetic projection outage");
  };
  assert.equal((await failedHistory.application.getBillingHistory({})).state, "degraded");
  await assert.rejects(
    () => failedHistory.application.getBillingHistory({ cursor: "bad" }),
    (error: unknown) => error instanceof BillingError && error.code === "invalid_input",
  );

  await assert.rejects(
    () => failedHistory.application.getInvoiceHandoff({ reference: "bad" }),
    (error: unknown) => error instanceof BillingError && error.code === "invalid_input",
  );
  assert.equal(
    (
      await failedHistory.application.getInvoiceHandoff({
        reference: "billing_ref_missing",
      })
    ).state,
    "not_found",
  );
  failedHistory.store.invoiceReferences.set("billing_ref_owned_fixture", {
    accountId: failedHistory.context.accountId,
    vendorTransactionId: "txn_sandbox_owned_fixture",
  });
  failedHistory.dependencies.handoffUrls.isTrustedInvoice = () => false;
  assert.equal(
    (
      await failedHistory.application.getInvoiceHandoff({
        reference: "billing_ref_owned_fixture",
      })
    ).state,
    "degraded",
  );

  const reviewPortal = createFakeBillingHarness();
  const reviewSnapshot = reviewPortal.store.snapshots.get(reviewPortal.context.accountId);
  assert(reviewSnapshot !== undefined);
  reviewSnapshot.entitlementState = "manual_review";
  assert.equal(
    (await reviewPortal.application.createCustomerPortalHandoff()).state,
    "manual_review",
  );

  const invalidPortal = createFakeBillingHarness();
  invalidPortal.dependencies.handoffUrls.validateBrowserHandoff = (_url, purpose) => ({
    allowed: false,
    purpose,
    reason: "origin_denied",
  });
  assert.equal((await invalidPortal.application.createCustomerPortalHandoff()).state, "degraded");
});

void test("subscription previews and applies reject stale state and ambiguous authority", async () => {
  const samePlan = createFakeBillingHarness();
  assert.deepEqual(
    await samePlan.application.previewPlanChange({
      offerKey: "pro",
      billingTerm: "monthly",
    }),
    { state: "not_available", reason: "same_plan" },
  );

  const scheduled = createFakeBillingHarness();
  const scheduledSnapshot = scheduled.store.snapshots.get(scheduled.context.accountId);
  assert(scheduledSnapshot !== undefined);
  scheduledSnapshot.cancelEffectiveAt = "2026-09-29T12:00:00.000Z";
  assert.equal(
    (
      await scheduled.application.previewPlanChange({
        offerKey: "pro",
        billingTerm: "annual",
      })
    ).state,
    "not_available",
  );
  assert.deepEqual(await scheduled.application.previewCancellation(), {
    state: "not_available",
    reason: "already_scheduled",
  });

  const inactive = createFakeBillingHarness();
  const inactiveSnapshot = inactive.store.snapshots.get(inactive.context.accountId);
  assert(inactiveSnapshot !== undefined);
  inactiveSnapshot.entitlementState = "expired";
  assert.deepEqual(
    await inactive.application.previewPlanChange({
      offerKey: "pro",
      billingTerm: "annual",
    }),
    { state: "not_available", reason: "no_subscription" },
  );
  assert.deepEqual(await inactive.application.previewCancellation(), {
    state: "not_available",
    reason: "no_subscription",
  });
  assert.equal(
    (
      await inactive.application.changePlan({
        previewToken: "missing_preview_token_0000",
      })
    ).state,
    "manual_review",
  );
  assert.equal(
    (
      await inactive.application.cancelSubscription({
        previewToken: "missing_preview_token_0000",
      })
    ).state,
    "manual_review",
  );

  const stale = createFakeBillingHarness();
  const subscription = stale.paddle.subscriptions.get(stale.context.vendorSubscriptionId!);
  assert(subscription !== undefined);
  stale.paddle.subscriptions.set(stale.context.vendorSubscriptionId!, {
    ...subscription,
    version: "2026-08-29T11:30:00.000Z",
  });
  assert.equal(
    (
      await stale.application.previewPlanChange({
        offerKey: "pro",
        billingTerm: "annual",
      })
    ).state,
    "degraded",
  );
  assert.equal((await stale.application.previewCancellation()).state, "degraded");

  const noCharges = createFakeBillingHarness();
  noCharges.dependencies.paddle.previewSubscriptionChange = async () => ({
    status: "active",
    subscriptionVersion: noCharges.context.subscriptionVersion!,
    effectiveAt: "2026-09-29T12:00:00.000Z",
    immediateCharge: null,
    nextCharge: null,
  });
  const noChargePreview = await noCharges.application.previewPlanChange({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.equal(noChargePreview.state, "ready");
  if (noChargePreview.state === "ready") {
    assert.equal(noChargePreview.chargeNow, null);
    assert.equal(noChargePreview.nextCharge, null);
  }

  const vendorFailure = createFakeBillingHarness();
  const preview = await vendorFailure.application.previewPlanChange({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.equal(preview.state, "ready");
  if (preview.state !== "ready") return;
  vendorFailure.paddle.mutationFailure = new Error("synthetic mutation failure");
  assert.equal(
    (
      await vendorFailure.application.changePlan({
        previewToken: preview.previewToken,
      })
    ).state,
    "degraded",
  );

  const cancellationFailure = createFakeBillingHarness();
  const cancellation = await cancellationFailure.application.previewCancellation();
  assert.equal(cancellation.state, "ready");
  if (cancellation.state !== "ready") return;
  cancellationFailure.paddle.mutationFailure = new Error("synthetic cancellation failure");
  assert.equal(
    (
      await cancellationFailure.application.cancelSubscription({
        previewToken: cancellation.previewToken,
      })
    ).state,
    "degraded",
  );

  await assert.rejects(
    () => samePlan.application.changePlan({ previewToken: "short" }),
    (error: unknown) => error instanceof BillingError && error.code === "invalid_input",
  );
  await assert.rejects(
    () => samePlan.application.cancelSubscription({ previewToken: "short" }),
    (error: unknown) => error instanceof BillingError && error.code === "invalid_input",
  );
  await assert.rejects(
    () =>
      samePlan.application.previewPlanChange({
        offerKey: "personal",
        billingTerm: "monthly",
      }),
    (error: unknown) => error instanceof BillingError && error.code === "invalid_input",
  );
});
