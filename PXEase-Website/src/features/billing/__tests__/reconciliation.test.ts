import assert from "node:assert/strict";
import test from "node:test";

import { reconcilePaddle } from "../jobs/reconcile-paddle";
import { createFakeBillingHarness } from "../__fixtures__/fake-runtime";

void test("reconciliation converges drift once and then becomes a no-op", async () => {
  const harness = createFakeBillingHarness();
  harness.store.reconciliationCandidates.push({
    accountId: harness.context.accountId,
    organisationId: null,
    vendorCustomerId: harness.context.vendorCustomerId!,
    vendorSubscriptionId: harness.context.vendorSubscriptionId!,
    currentProjection: null,
    reason: "webhook_gap",
  });
  const vendor = harness.paddle.subscriptions.get(harness.context.vendorSubscriptionId!)!;
  harness.paddle.subscriptions.set(harness.context.vendorSubscriptionId!, {
    ...vendor,
    status: "past_due",
  });
  const first = await reconcilePaddle(harness.dependencies, {});
  assert.equal(first.converged, 1);
  assert.equal(harness.store.projections.get(harness.context.accountId)?.state, "past_due_grace");
  assert.equal(harness.store.outbox.at(-1)?.transition.reason, "reconciliation");
  assert.equal(harness.store.webhookEvents.size, 0);
  assert.equal(
    harness.store.lastReconciliationSource?.reconciliationRunId,
    harness.store.outbox.at(-1)?.reconciliation.cursor,
  );
  assert.match(harness.store.lastReconciliationSource?.snapshotDigest ?? "", /^[a-f0-9]{64}$/);
  const second = await reconcilePaddle(harness.dependencies, {});
  assert.equal(second.unchanged, 1);
  assert.equal(harness.store.outbox.length, 1);
});

void test("ambiguous one-time checkout reconciles to provisioning, never active access", async () => {
  const harness = createFakeBillingHarness();
  harness.store.reconciliationCandidates.push({
    accountId: harness.context.accountId,
    organisationId: null,
    vendorCustomerId: harness.context.vendorCustomerId!,
    checkoutCorrelationId: "checkout_ambiguous_fixture",
    currentProjection: null,
    reason: "ambiguous_operation",
  });
  harness.paddle.transactions.set("txn_sandbox_ambiguous_fixture", {
    vendorTransactionId: "txn_sandbox_ambiguous_fixture",
    vendorCustomerId: harness.context.vendorCustomerId,
    vendorSubscriptionId: null,
    status: "completed",
    version: "2026-08-29T12:00:00.000Z",
    vendorPriceIds: ["pri_sandbox_personal_fixture"],
    correlationId: "checkout_ambiguous_fixture",
  });
  const result = await reconcilePaddle(harness.dependencies, {});
  assert.equal(result.converged, 1);
  assert.equal(
    harness.store.projections.get(harness.context.accountId)?.state,
    "paid_provisioning",
  );
  assert.notEqual(harness.store.projections.get(harness.context.accountId)?.state, "active");
});

void test("paused or unmapped vendor state reconciles to manual review", async () => {
  const harness = createFakeBillingHarness();
  harness.store.reconciliationCandidates.push({
    accountId: harness.context.accountId,
    organisationId: null,
    vendorCustomerId: harness.context.vendorCustomerId!,
    vendorSubscriptionId: harness.context.vendorSubscriptionId!,
    currentProjection: null,
    reason: "scheduled",
  });
  const subscription = harness.paddle.subscriptions.get(harness.context.vendorSubscriptionId!)!;
  harness.paddle.subscriptions.set(harness.context.vendorSubscriptionId!, {
    ...subscription,
    status: "paused",
    vendorPriceIds: ["pri_sandbox_unmapped_fixture"],
  });
  const result = await reconcilePaddle(harness.dependencies, {});
  assert.equal(result.converged, 1);
  assert.equal(harness.store.projections.get(harness.context.accountId)?.state, "manual_review");
});
