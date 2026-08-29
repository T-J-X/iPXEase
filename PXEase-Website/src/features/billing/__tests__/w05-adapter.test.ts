import assert from "node:assert/strict";
import test from "node:test";

import {
  BILLING_ENTITLEMENT_CHANGED_V1 as W05_BILLING_ENTITLEMENT_CHANGED_V1,
  type BillingEntitlementEventV1 as W05BillingEntitlementEventV1,
} from "@/contracts/billing";

import type { EntitlementProjection } from "../domain/types";
import {
  BILLING_ENTITLEMENT_CHANGED_V1,
  type BillingEntitlementEventV1,
} from "../public/billing-entitlement-event";
import { customerPortalHandoffUrlFromDecision } from "../server/customer-portal-handoff-url";
import {
  createBillingReconciliationEvidence,
  digestTrustedBillingIdempotencyKey,
  toBillingCurrentEntitlementProjection,
} from "../server/w05-billing-adapter";

void test("public entitlement event authority is the canonical W05 contract", () => {
  assert.equal(BILLING_ENTITLEMENT_CHANGED_V1, W05_BILLING_ENTITLEMENT_CHANGED_V1);
  const canonicalEvent: BillingEntitlementEventV1 | null = null;
  const publicEvent: W05BillingEntitlementEventV1 | null = canonicalEvent;
  assert.equal(publicEvent, null);
});

void test("trusted idempotency is digested independently from request correlation", () => {
  const trustedKey = "trusted_billing_idempotency_fixture_000001";
  const digest = digestTrustedBillingIdempotencyKey(trustedKey);
  assert.match(digest, /^[a-f0-9]{64}$/);
  assert.equal(digest, digestTrustedBillingIdempotencyKey(trustedKey));
  assert.notEqual(digest, "request_fixture_000001");
  assert.throws(
    () => digestTrustedBillingIdempotencyKey("too-short"),
    /Invalid trusted billing idempotency key/,
  );
});

void test("current projection maps every W05 concurrency and ordering field", () => {
  const projection: EntitlementProjection = {
    entitlementId:
      // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- fixed valid UUID fixture branding
      "018f0000-0000-7000-8000-000000000016" as EntitlementProjection["entitlementId"],
    accountId: "acct_fixture_owner",
    validFrom: "2026-08-29T12:00:00.000Z",
    projectionVersion: 7n,
    currentMajorVersion: 1,
    state: "active",
    subscriptionStatus: "active",
    offerCode: "personal:one_time",
    vendorCustomerId: "ctm_sandbox_fixture_owner",
    vendorSubscriptionId: null,
    nextBilledAt: null,
    currentPeriodEndsAt: null,
    cancelEffectiveAt: null,
    graceEndsAt: null,
    sourceCursor: {
      occurredAt: "2026-08-29T12:00:00.000Z",
      resourceUpdatedAt: "2026-08-29T12:00:01.000Z",
      eventId: "evt_sandbox_fixture_000001",
    },
  };
  assert.deepEqual(toBillingCurrentEntitlementProjection(projection), {
    entitlementId: projection.entitlementId,
    state: "active",
    projectionVersion: 7n,
    validFrom: "2026-08-29T12:00:00.000Z",
    currentMajorVersion: 1,
    cursor: {
      sourceOccurredAt: "2026-08-29T12:00:00.000Z",
      sourceResourceUpdatedAt: "2026-08-29T12:00:01.000Z",
      sourceEventId: "evt_sandbox_fixture_000001",
    },
  });
});

void test("reconciliation evidence is a provider read, never a fabricated webhook", () => {
  const evidence = createBillingReconciliationEvidence({
    environment: "sandbox",
    reconciliationRunId: "reconcile_fixture_000001",
    observedAt: "2026-08-29T12:00:02.000Z",
    subscription: {
      vendorCustomerId: "ctm_sandbox_fixture_owner",
      vendorSubscriptionId: "sub_sandbox_fixture_owner",
      status: "active",
      version: "2026-08-29T12:00:01.000Z",
      vendorPriceIds: ["pri_sandbox_pro_monthly_fixture"],
      nextBilledAt: "2026-09-29T12:00:00.000Z",
      currentPeriodEndsAt: "2026-09-29T12:00:00.000Z",
      cancellationEffectiveAt: null,
      recurringTotal: null,
    },
    transaction: null,
  });
  assert.deepEqual(
    {
      provider: evidence.provider,
      environment: evidence.environment,
      reconciliationRunId: evidence.reconciliationRunId,
      sourceId: evidence.sourceId,
      resourceType: evidence.resourceType,
      resourceId: evidence.resourceId,
      resourceUpdatedAt: evidence.resourceUpdatedAt,
    },
    {
      provider: "paddle",
      environment: "sandbox",
      reconciliationRunId: "reconcile_fixture_000001",
      sourceId: "sub_sandbox_fixture_owner",
      resourceType: "subscription",
      resourceId: "sub_sandbox_fixture_owner",
      resourceUpdatedAt: "2026-08-29T12:00:01.000Z",
    },
  );
  assert.match(evidence.snapshotDigest, /^[a-f0-9]{64}$/);
  assert.equal("providerEventId" in evidence, false);
  assert.equal("eventType" in evidence, false);
});

void test("portal handoff brand is minted only from an allowed portal decision", () => {
  const portalUrl = "https://sandbox-customer-portal.paddle.com/session/fixture";
  assert.equal(
    customerPortalHandoffUrlFromDecision({
      allowed: true,
      purpose: "paddle.portal",
      url: portalUrl,
    }),
    portalUrl,
  );
  assert.equal(
    customerPortalHandoffUrlFromDecision({
      allowed: true,
      purpose: "paddle.checkout",
      url: portalUrl,
    }),
    null,
  );
  assert.equal(
    customerPortalHandoffUrlFromDecision({
      allowed: false,
      purpose: "paddle.portal",
      reason: "origin_denied",
    }),
    null,
  );
});
