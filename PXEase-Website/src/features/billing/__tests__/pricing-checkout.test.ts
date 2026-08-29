import assert from "node:assert/strict";
import test from "node:test";

import { createBillingApplication } from "../application/create-billing-application";
import { BillingError } from "../domain/errors";
import { reconcilePaddle } from "../jobs/reconcile-paddle";
import { readStrictJson } from "../server/http";
import { createFakeBillingHarness, fakeOffers } from "../__fixtures__/fake-runtime";

void test("public pricing returns localized Paddle totals without raw vendor identifiers", async () => {
  const harness = createFakeBillingHarness();
  const result = await harness.application.getPublicPricing({
    locale: "en-GB",
  });
  assert.equal(result.state, "success");
  if (result.state !== "success") return;
  assert.equal(result.offers.length, 4);
  const annual = result.offers.find(
    (offer) => offer.offerKey === "pro" && offer.billingTerm === "annual",
  );
  assert.equal(annual?.annualComparison?.formattedAnnualisedMonthly, "£180.00");
  assert.equal(annual?.annualComparison?.formattedSavings, "£30.00");
  assert.equal(
    result.offers.find((offer) => offer.offerKey === "business")?.priceQualifier,
    "from",
  );
  const serialized = JSON.stringify(result);
  assert.equal(serialized.includes("pri_sandbox"), false);
  assert.equal(serialized.includes("ctm_sandbox"), false);
});

void test("unsupported locale is discriminated and Paddle failure uses canonical fallback", async () => {
  const harness = createFakeBillingHarness();
  assert.deepEqual(await harness.application.getPublicPricing({ locale: "fr-FR" }), {
    state: "unsupported_locale",
    requestedLocale: "fr-FR",
    supportedLocales: ["en-GB", "en-US"],
  });
  harness.paddle.pricePreviewFailure = new Error("synthetic outage");
  const fallback = await harness.application.getPublicPricing({
    locale: "en-GB",
  });
  assert.equal(fallback.state, "fallback");
  if (fallback.state === "fallback") {
    assert.equal(fallback.source, "catalogue");
    assert.equal(fallback.offers[0]?.formattedTotal, "£99.00");
  }
});

void test("checkout derives customer and amount authority on the server", async () => {
  const harness = createFakeBillingHarness();
  const before = await harness.store.getAccountSnapshot(harness.context.accountId);
  const result = await harness.application.initiateCheckout({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.equal(result.state, "ready");
  assert.equal(
    harness.paddle.lastCheckoutInput?.vendorCustomerId,
    harness.context.vendorCustomerId,
  );
  assert.equal(
    harness.paddle.lastCheckoutInput?.vendorPriceId,
    fakeOffers.find((offer) => offer.code === "pro:annual")?.vendorPriceId,
  );
  assert.equal(JSON.stringify(result).includes("vendorTransactionId"), false);
  assert.deepEqual(await harness.store.getAccountSnapshot(harness.context.accountId), before);
  assert(
    harness.authorizations.some(
      (authorization) =>
        authorization.permission === "billing:manage" &&
        authorization.freshAuthentication &&
        authorization.stepUpOperation === "billing.change_subscription",
    ),
  );

  const replay = await harness.application.initiateCheckout({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.deepEqual(replay, result);
  assert.equal(harness.store.reservationsByIdempotency.size, 1);
  const reservation = [...harness.store.reservationsByIdempotency.values()][0]!;
  assert.match(reservation.idempotencyKeyDigest, /^[a-f0-9]{64}$/);
  assert.notEqual(reservation.idempotencyKeyDigest, "request_fixture_000001");
});

void test("ambiguous checkout timeout becomes pending reconciliation, never entitlement", async () => {
  const harness = createFakeBillingHarness();
  harness.paddle.checkoutFailure = new BillingError(
    "ambiguous_vendor_result",
    "Synthetic timeout after send",
    { retryable: true, httpStatus: 503 },
  );
  const before = await harness.store.getAccountSnapshot(harness.context.accountId);
  const result = await harness.application.initiateCheckout({
    offerKey: "personal",
    billingTerm: "one_time",
  });
  assert.equal(result.state, "pending_reconciliation");
  assert.equal(harness.store.reconciliationCandidates.length, 1);
  assert.deepEqual(await harness.store.getAccountSnapshot(harness.context.accountId), before);
});

void test("new-customer ambiguous checkout is recoverable by server correlation", async () => {
  const harness = createFakeBillingHarness();
  harness.store.contexts.set(harness.context.accountId, {
    ...harness.context,
    vendorCustomerId: null,
  });
  harness.paddle.checkoutFailure = new BillingError(
    "ambiguous_vendor_result",
    "Synthetic timeout after send",
    { retryable: true, httpStatus: 503 },
  );
  const pending = await harness.application.initiateCheckout({
    offerKey: "personal",
    billingTerm: "one_time",
  });
  assert.equal(pending.state, "pending_reconciliation");
  if (pending.state !== "pending_reconciliation") return;
  harness.paddle.transactions.set("txn_new_customer_ambiguous_fixture", {
    vendorTransactionId: "txn_new_customer_ambiguous_fixture",
    vendorCustomerId: "ctm_created_by_checkout_fixture",
    vendorSubscriptionId: null,
    status: "completed",
    version: "2026-08-29T12:00:00.000Z",
    vendorPriceIds: ["pri_sandbox_personal_fixture"],
    correlationId: pending.correlationId,
  });
  const reconciled = await reconcilePaddle(harness.dependencies, {});
  assert.equal(reconciled.converged, 1);
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "paid_provisioning",
  );
});

void test("concurrent checkout retry cannot create two Paddle transactions", async () => {
  const harness = createFakeBillingHarness();
  let releaseCheckout!: () => void;
  let signalEntered!: () => void;
  const entered = new Promise<void>((resolve) => {
    signalEntered = resolve;
  });
  const release = new Promise<void>((resolve) => {
    releaseCheckout = resolve;
  });
  harness.paddle.createCheckout = async (input) => {
    signalEntered();
    await release;
    return {
      vendorTransactionId: `txn_sandbox_${input.correlationId}`,
      checkoutUrl: `https://sandbox-checkout.paddle.com/${input.correlationId}`,
    };
  };
  const firstPromise = harness.application.initiateCheckout({
    offerKey: "pro",
    billingTerm: "annual",
  });
  await entered;
  const second = await harness.application.initiateCheckout({
    offerKey: "pro",
    billingTerm: "annual",
  });
  releaseCheckout();
  const first = await firstPromise;
  assert.equal(first.state, "ready");
  assert.equal(second.state, "pending_reconciliation");
  assert.equal(harness.store.reservationsByIdempotency.size, 1);
});

void test("untrusted checkout handoff is withheld and reconciled", async () => {
  const harness = createFakeBillingHarness();
  harness.paddle.createCheckout = async () => ({
    vendorTransactionId: "txn_sandbox_fixture_host_check",
    checkoutUrl: "https://paddle.com.attacker.example/checkout",
  });
  const result = await harness.application.initiateCheckout({
    offerKey: "personal",
    billingTerm: "one_time",
  });
  assert.equal(result.state, "pending_reconciliation");
  assert.equal(harness.store.reconciliationCandidates.length, 1);
});

void test("account checkout cannot select an organisation-owned Business offer", async () => {
  const harness = createFakeBillingHarness();
  const result = await harness.application.initiateCheckout({
    offerKey: "business",
    billingTerm: "annual",
  });
  assert.equal(result.state, "unavailable");
  assert.equal(harness.paddle.lastCheckoutInput, null);
});

void test("prelaunch catalogue state blocks checkout before Paddle is called", async () => {
  const harness = createFakeBillingHarness();
  harness.dependencies.catalogue.launchOffers = async () =>
    fakeOffers.map((offer) =>
      offer.code === "personal:one_time"
        ? { ...offer, availability: "prelaunch_disabled" as const }
        : offer,
    );
  const app = createBillingApplication(harness.dependencies);
  assert.deepEqual(
    await app.initiateCheckout({
      offerKey: "personal",
      billingTerm: "one_time",
    }),
    { state: "prelaunch_disabled" },
  );
  assert.equal(harness.paddle.lastCheckoutInput, null);
});

void test("HTTP input validation rejects browser owner, customer, amount, and Paddle ids", async () => {
  const request = new Request("https://ipxease.test/api/billing/checkout", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      offerKey: "pro",
      billingTerm: "annual",
      amount: "1",
      customerId: "ctm_attacker",
      organisationId: "org_attacker",
      priceId: "pri_attacker",
    }),
  });
  await assert.rejects(
    () => readStrictJson(request, ["offerKey", "billingTerm"]),
    (error: unknown) => error instanceof BillingError && error.code === "invalid_input",
  );
});
