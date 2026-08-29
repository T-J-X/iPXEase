import { describe, expect, expectTypeOf, it } from "vitest";
import {
  ACTIVATION_CLAIM_CANONICALIZATION,
  type ActivationClaimInput,
  type ActivationStore,
  LICENCE_ROTATION_MANUAL_REVIEW_REASONS,
  LICENSING_RETRY_DELAY_FALLBACK_SECONDS,
  LICENSING_RETRY_DELAY_MAX_SECONDS,
} from "../gateways/licensing-repository";
import {
  ORGANISATION_MEMBER_DEVICE_DEACTIVATION_JOB_CONTRACT,
  ORGANISATION_MEMBER_LICENSING_CONSEQUENCE_CONTRACT,
} from "../licensing";
import type { PersistWebhookEventResult } from "../jobs";
import type { IsoDateTime } from "../shared";
import type {
  PersistKeygenWebhookAcceptanceCommand,
  PersistKeygenWebhookAcceptanceResult,
  WebhookPersistenceOptions,
  WebhookRepository,
} from "../gateways/webhook-repository";

describe("licensing persistence contract", () => {
  it("binds activation idempotency to the durable secret-free payload", () => {
    expect(ACTIVATION_CLAIM_CANONICALIZATION).toBe("ipxease.activation-claim.v1+ordered-json");
    expectTypeOf<ActivationStore["claim"]>().parameter(0).toEqualTypeOf<ActivationClaimInput>();
    expectTypeOf<Awaited<ReturnType<ActivationStore["claim"]>>>().toMatchTypeOf<
      | { readonly status: "payload_mismatch" }
      | { readonly status: Exclude<string, "payload_mismatch"> }
    >();
  });

  it("requires a bounded absolute activation retry schedule", () => {
    expect(LICENSING_RETRY_DELAY_FALLBACK_SECONDS).toBe(30);
    expect(LICENSING_RETRY_DELAY_MAX_SECONDS).toBe(3_600);
    expectTypeOf<ActivationStore["queue"]>()
      .parameter(0)
      .toHaveProperty("retryAt")
      .toEqualTypeOf<IsoDateTime>();
  });

  it("keeps member licensing consequences producer-owned", () => {
    expect(ORGANISATION_MEMBER_LICENSING_CONSEQUENCE_CONTRACT).toBe(
      "ipxease.organisation-member-licensing-consequence.v1",
    );
    expect(ORGANISATION_MEMBER_DEVICE_DEACTIVATION_JOB_CONTRACT).toBe(
      "ipxease.organisation-member-device-deactivation.v1",
    );
    expect(LICENCE_ROTATION_MANUAL_REVIEW_REASONS).toContain("successor_policy_mismatch");
    expectTypeOf<
      Extract<PersistWebhookEventResult, { disposition: "duplicate" }>["matchedIdentity"]
    >().toEqualTypeOf<"provider_event_id" | "idempotency_key">();
  });

  it("makes Keygen receipt, audit, and reconciliation acceptance atomic", () => {
    expectTypeOf<WebhookRepository["persist"]>()
      .parameter(0)
      .toMatchTypeOf<{ readonly provider: "paddle" }>();
    expectTypeOf<WebhookRepository["persistKeygenAcceptance"]>()
      .parameter(0)
      .toEqualTypeOf<PersistKeygenWebhookAcceptanceCommand>();
    expectTypeOf<WebhookRepository["persistKeygenAcceptance"]>()
      .parameter(1)
      .toEqualTypeOf<WebhookPersistenceOptions | undefined>();
    expectTypeOf<
      PersistKeygenWebhookAcceptanceCommand["auditIntent"]["action"]
    >().toEqualTypeOf<"webhook.keygen.accepted">();
    expectTypeOf<
      Extract<PersistKeygenWebhookAcceptanceResult, { disposition: "duplicate" }>
    >().toHaveProperty("reconciliationJobId");
  });
});
