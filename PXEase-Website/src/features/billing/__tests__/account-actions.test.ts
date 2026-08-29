import assert from "node:assert/strict";
import test from "node:test";

import { BillingError } from "../domain/errors";
import { createFakeBillingHarness } from "../__fixtures__/fake-runtime";

void test("account overview and billing summary are principal-scoped and typed", async () => {
  const harness = createFakeBillingHarness();
  const overview = await harness.application.getAccountEntitlementOverview();
  assert.equal(overview.state, "ready");
  if (overview.state === "ready") {
    assert.equal(overview.overview.entitlement.state, "active");
    assert.equal(overview.overview.entitlementState, "active");
    assert.equal(overview.overview.plan?.offerKey, "pro");
  }
  const summary = await harness.application.getBillingSummary();
  assert.equal(summary.state, "ready");
  if (summary.state === "ready") {
    assert.equal(summary.summary.subscriptionStatus, "active");
    assert.deepEqual(summary.summary.recurringTotal, {
      formattedTotal: "£15.00",
      cadence: "month",
      taxDisclosure: "Tax calculated by Paddle",
    });
    assert.deepEqual(summary.summary.capabilities, {
      canOpenCustomerPortal: true,
      canPreviewPlanChange: true,
      allowedPlanChangeOfferCodes: ["pro:annual"],
      canPreviewCancellation: true,
    });
  }
});

void test("manual-review results retain authoritative state and account dates", async () => {
  const harness = createFakeBillingHarness();
  Object.assign(harness.store.snapshots.get(harness.context.accountId)!, {
    entitlementState: "chargeback_hold" as const,
    subscriptionStatus: "manual_review" as const,
    currentPeriodEndsAt: "2026-09-29T12:00:00.000Z",
    graceEndsAt: null,
    cancelEffectiveAt: null,
  });
  const overview = await harness.application.getAccountEntitlementOverview();
  assert.equal(overview.state, "manual_review");
  if (overview.state === "manual_review") {
    assert.equal(overview.overview.entitlementState, "chargeback_hold");
    assert.equal(overview.overview.entitlement.state, "manual_review");
    assert.equal(overview.overview.accessEndsAt, "2026-09-29T12:00:00.000Z");
  }
  const summary = await harness.application.getBillingSummary();
  assert.equal(summary.state, "manual_review");
  if (summary.state === "manual_review") {
    assert.equal(summary.summary.subscriptionStatus, "manual_review");
    assert.equal(summary.summary.recurringTotal, null);
    assert.deepEqual(summary.summary.capabilities, {
      canOpenCustomerPortal: false,
      canPreviewPlanChange: false,
      allowedPlanChangeOfferCodes: [],
      canPreviewCancellation: false,
    });
  }
});

void test("organisation billing context must match the authenticated principal", async () => {
  const harness = createFakeBillingHarness();
  harness.store.contexts.set(harness.context.accountId, {
    ...harness.context,
    organisationId: "org_fixture_foreign",
  });
  await assert.rejects(
    () => harness.application.getBillingSummary(),
    (error: unknown) => error instanceof BillingError && error.code === "access_denied",
  );
});

void test("Business billing exposes organisation-safe action capabilities", async () => {
  const harness = createFakeBillingHarness();
  harness.principal.organisationId = "org_fixture_owner";
  harness.store.contexts.set(harness.context.accountId, {
    ...harness.context,
    organisationId: harness.principal.organisationId,
    activeOfferCode: "business:annual",
  });
  Object.assign(harness.store.snapshots.get(harness.context.accountId)!, {
    offerCode: "business:annual" as const,
    entitlementState: "active" as const,
    subscriptionStatus: "active" as const,
  });
  const summary = await harness.application.getBillingSummary();
  assert.equal(summary.state, "ready");
  if (summary.state === "ready") {
    assert.equal(summary.summary.plan?.offerKey, "business");
    assert.deepEqual(summary.summary.capabilities, {
      canOpenCustomerPortal: true,
      canPreviewPlanChange: false,
      allowedPlanChangeOfferCodes: [],
      canPreviewCancellation: true,
    });
  }
});

void test("organisation billing batch resolves one principal and exposes its binding", async () => {
  const harness = createFakeBillingHarness();
  harness.principal.organisationId = "org_fixture_owner";
  harness.store.contexts.set(harness.context.accountId, {
    ...harness.context,
    organisationId: "org_fixture_owner",
    activeOfferCode: "business:annual",
  });
  Object.assign(harness.store.snapshots.get(harness.context.accountId)!, {
    offerCode: "business:annual" as const,
  });
  let principalResolutions = 0;
  harness.dependencies.principals.requirePrincipal = async () => {
    principalResolutions += 1;
    return principalResolutions === 1
      ? { ...harness.principal }
      : {
          ...harness.principal,
          accountId: "acct_fixture_switched",
          organisationId: "org_fixture_switched",
        };
  };

  const projection = await harness.application.getOrganisationBillingProjection({});

  assert.equal(principalResolutions, 1);
  assert.equal(projection.state, "ready");
  if (projection.state !== "ready") return;
  assert.equal(projection.organisationId, "org_fixture_owner");
  assert.equal(projection.summary.plan?.offerKey, "business");
  assert.equal(projection.history.state, "ready");
});

void test("personal principal cannot request an organisation billing batch", async () => {
  const harness = createFakeBillingHarness();
  await assert.rejects(
    () => harness.application.getOrganisationBillingProjection({}),
    (error: unknown) => error instanceof BillingError && error.code === "access_denied",
  );
});

void test("stale subscription state exposes no plan-change targets", async () => {
  const harness = createFakeBillingHarness();
  Object.assign(harness.store.snapshots.get(harness.context.accountId)!, {
    entitlementState: "cancel_scheduled" as const,
    cancelEffectiveAt: "2026-09-29T12:00:00.000Z",
  });
  const summary = await harness.application.getBillingSummary();
  assert.equal(summary.state, "ready");
  if (summary.state !== "ready") return;
  assert.equal(summary.summary.capabilities.canPreviewPlanChange, false);
  assert.deepEqual(summary.summary.capabilities.allowedPlanChangeOfferCodes, []);
});

void test("account-owned subscriptions cannot preview an organisation offer", async () => {
  const harness = createFakeBillingHarness();
  assert.deepEqual(
    await harness.application.previewPlanChange({
      offerKey: "business",
      billingTerm: "annual",
    }),
    { state: "not_available", reason: "unsupported_change" },
  );
});

void test("portal derives customer/subscription from principal and requires fresh auth", async () => {
  const harness = createFakeBillingHarness();
  const result = await harness.application.createCustomerPortalHandoff();
  assert.equal(result.state, "ready");
  assert.deepEqual(harness.paddle.lastPortalInput, {
    vendorCustomerId: harness.context.vendorCustomerId,
    vendorSubscriptionId: harness.context.vendorSubscriptionId,
  });
  assert(
    harness.authorizations.some(
      (authorization) =>
        authorization.permission === "billing:manage" &&
        authorization.freshAuthentication &&
        authorization.stepUpOperation === "billing.change_subscription",
    ),
  );
});

void test("unauthorised billing context cannot obtain target eligibility", async () => {
  const harness = createFakeBillingHarness();
  harness.store.contexts.set(harness.context.accountId, {
    ...harness.context,
    accountId: "acct_fixture_attacker",
  });
  await assert.rejects(
    () => harness.application.getBillingSummary(),
    (error: unknown) => error instanceof BillingError && error.code === "access_denied",
  );
});

void test("plan change must consume a short-lived account-bound preview", async () => {
  const harness = createFakeBillingHarness();
  const preview = await harness.application.previewPlanChange({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.equal(preview.state, "ready");
  if (preview.state !== "ready") return;
  assert.equal(preview.chargeNow?.formattedTotal, "£12.50");
  const applied = await harness.application.changePlan({
    previewToken: preview.previewToken,
  });
  assert.equal(applied.state, "applied");
  assert(
    harness.authorizations.some(
      (authorization) =>
        authorization.permission === "billing:manage" &&
        authorization.freshAuthentication &&
        authorization.stepUpOperation === "billing.change_subscription",
    ),
  );
  assert.deepEqual(
    await harness.application.changePlan({
      previewToken: preview.previewToken,
    }),
    { state: "preview_expired" },
  );
});

void test("expired or cross-account preview tokens cannot mutate a subscription", async () => {
  const harness = createFakeBillingHarness();
  const preview = await harness.application.previewPlanChange({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.equal(preview.state, "ready");
  if (preview.state !== "ready") return;
  harness.store.mutationPreviews.get(preview.previewToken)!.accountId = "acct_fixture_attacker";
  assert.deepEqual(
    await harness.application.changePlan({
      previewToken: preview.previewToken,
    }),
    {
      state: "preview_expired",
    },
  );

  const second = await harness.application.previewPlanChange({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.equal(second.state, "ready");
  if (second.state !== "ready") return;
  harness.setNow("2026-08-29T12:11:00.000Z");
  assert.deepEqual(await harness.application.changePlan({ previewToken: second.previewToken }), {
    state: "preview_expired",
  });
});

void test("cancellation previews and applies only at the current period end", async () => {
  const harness = createFakeBillingHarness();
  const preview = await harness.application.previewCancellation();
  assert.equal(preview.state, "ready");
  if (preview.state !== "ready") return;
  assert.equal(preview.effect, "cancel_at_period_end");
  assert.equal(preview.effectiveAt, "2026-09-29T12:00:00.000Z");
  const applied = await harness.application.cancelSubscription({
    previewToken: preview.previewToken,
  });
  assert.deepEqual(applied, {
    state: "applied",
    effectiveAt: "2026-09-29T12:00:00.000Z",
  });
  assert.equal(
    harness.paddle.subscriptions.get(harness.context.vendorSubscriptionId!)
      ?.cancellationEffectiveAt,
    "2026-09-29T12:00:00.000Z",
  );
});

void test("ambiguous plan mutation is a typed pending outcome", async () => {
  const harness = createFakeBillingHarness();
  const preview = await harness.application.previewPlanChange({
    offerKey: "pro",
    billingTerm: "annual",
  });
  assert.equal(preview.state, "ready");
  if (preview.state !== "ready") return;
  harness.paddle.mutationFailure = new BillingError(
    "ambiguous_vendor_result",
    "Synthetic timeout",
    { retryable: true, httpStatus: 503 },
  );
  const result = await harness.application.changePlan({
    previewToken: preview.previewToken,
  });
  assert.equal(result.state, "pending");
  assert.equal(harness.store.reconciliationCandidates.length, 1);
});

void test("history, invoice and customer filtering never accept browser vendor ids", async () => {
  const harness = createFakeBillingHarness();
  harness.paddle.transactionPage = {
    items: [
      {
        vendorTransactionId: "txn_sandbox_owned_fixture",
        occurredAt: "2026-08-29T10:00:00.000Z",
        status: "paid",
        total: { amount: "1500", currencyCode: "GBP" },
        formattedTotal: "£15.00",
        invoiceAvailable: true,
        description: "IPXEase Pro",
      },
    ],
    nextCursor: null,
  };
  const history = await harness.application.getBillingHistory({});
  assert.equal(history.state, "ready");
  if (history.state !== "ready") return;
  assert.equal(harness.paddle.lastHistoryInput?.vendorCustomerId, harness.context.vendorCustomerId);
  const invoice = await harness.application.getInvoiceHandoff({
    reference: history.items[0]!.reference,
  });
  assert.equal(invoice.state, "ready");

  harness.store.invoiceReferences.set("billing_ref_foreign_0000", {
    accountId: "acct_fixture_attacker",
    vendorTransactionId: "txn_sandbox_foreign_fixture",
  });
  assert.deepEqual(
    await harness.application.getInvoiceHandoff({
      reference: "billing_ref_foreign_0000",
    }),
    { state: "not_found" },
  );
});

void test("billing history falls back to the principal-scoped durable projection", async () => {
  const harness = createFakeBillingHarness();
  harness.paddle.transactionPage = {
    items: [
      {
        vendorTransactionId: "txn_sandbox_cached_fixture",
        occurredAt: "2026-08-29T10:00:00.000Z",
        status: "paid",
        total: { amount: "1500", currencyCode: "GBP" },
        formattedTotal: "£15.00",
        invoiceAvailable: true,
        description: "IPXEase Pro",
      },
    ],
    nextCursor: null,
  };
  const fresh = await harness.application.getBillingHistory({});
  assert.equal(fresh.state === "ready" ? fresh.source : null, "paddle");
  harness.paddle.listTransactions = async () => {
    throw new Error("synthetic Paddle outage");
  };
  const fallback = await harness.application.getBillingHistory({});
  assert.equal(fallback.state === "ready" ? fallback.source : null, "projection");
  assert.equal(fallback.state === "ready" ? fallback.items.length : 0, 1);
});
