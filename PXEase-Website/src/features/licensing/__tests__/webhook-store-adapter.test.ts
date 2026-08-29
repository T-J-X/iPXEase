// @vitest-environment node
// oxlint-disable typescript/no-unsafe-type-assertion -- Synthetic branded W05 identifiers are validated by the adapter under test.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { WebhookRepository } from "@/contracts/gateways/webhook-repository";
import { createAuditContext } from "@/lib/security/audit";

import { TEST_ENVIRONMENT_ID, testKeygenConfig } from "../__fixtures__/keygen";
import { createCanonicalKeygenWebhookStore } from "../server/keygen-webhook-store-adapter";
import type { VerifiedKeygenWebhookReceipt } from "../webhooks/keygen-webhook";

const RECEIPT: VerifiedKeygenWebhookReceipt = {
  provider: "keygen",
  environmentId: TEST_ENVIRONMENT_ID,
  providerEventId: "00000000-0000-4000-8000-000000000061",
  idempotencyTokenSha256: "1111111111111111111111111111111111111111111111111111111111111111",
  eventType: "license.updated",
  occurredAt: "2026-08-29T12:00:00.000Z",
  resourceType: "licenses",
  resourceId: "00000000-0000-4000-8000-000000000041",
  resourceUpdatedAt: "2026-08-29T11:59:00.000Z",
  reconciliationLicenceId: "00000000-0000-4000-8000-000000000041",
  rawBodySha256: "2222222222222222222222222222222222222222222222222222222222222222",
  receivedAt: "2026-08-29T12:00:01.000Z",
};

const ACCEPTANCE_AUDIT = createAuditContext({
  eventId: "00000000-0000-4000-8000-000000000071",
  requestId: "00000000-0000-4000-8000-000000000072",
  event: "webhook.accept",
  outcome: "succeeded",
  reason: "allowed",
  targetType: "webhook",
  authenticationMethod: "webhook_signature",
  occurredAt: new Date("2026-08-29T12:00:01.000Z"),
});

function insertedResult(): Awaited<ReturnType<WebhookRepository["persistKeygenAcceptance"]>> {
  return {
    disposition: "inserted",
    eventId: "00000000-0000-4000-8000-000000000081",
    auditEventId: "00000000-0000-4000-8000-000000000071",
    reconciliationJobId: "00000000-0000-4000-8000-000000000082",
  } as Awaited<ReturnType<WebhookRepository["persistKeygenAcceptance"]>>;
}

describe("canonical Keygen webhook persistence adapter", () => {
  it("maps only redacted verified facts into W05's atomic command", async () => {
    const persistKeygenAcceptance = vi.fn<WebhookRepository["persistKeygenAcceptance"]>(async () =>
      insertedResult(),
    );
    const store = createCanonicalKeygenWebhookStore(testKeygenConfig(), {
      persistKeygenAcceptance,
    });
    const controller = new AbortController();

    await expect(
      store.persistReceiptAndEnqueueReconciliation(
        { receipt: RECEIPT, acceptanceAudit: ACCEPTANCE_AUDIT },
        controller.signal,
      ),
    ).resolves.toBe("inserted");

    expect(persistKeygenAcceptance).toHaveBeenCalledWith(
      expect.objectContaining({
        receipt: expect.objectContaining({
          provider: "keygen",
          environment: "sandbox",
          providerEventId: RECEIPT.providerEventId,
          payloadDigest: RECEIPT.rawBodySha256,
          idempotencyKeyDigest: RECEIPT.idempotencyTokenSha256,
          normalizedPayload: expect.objectContaining({
            reconciliationLicenceId: RECEIPT.reconciliationLicenceId,
          }),
        }),
        auditIntent: expect.objectContaining({
          actor: { kind: "provider", provider: "keygen" },
          action: "webhook.keygen.accepted",
        }),
        reconciliation: expect.objectContaining({ maxAttempts: 8 }),
      }),
      { signal: controller.signal },
    );
    expect(JSON.stringify(persistKeygenAcceptance.mock.calls)).not.toContain("licence-key");
  });

  it("preserves W05 conflict and rejects mismatched or cancelled input", async () => {
    const persistKeygenAcceptance = vi.fn<WebhookRepository["persistKeygenAcceptance"]>(
      async () => ({
        ...insertedResult(),
        disposition: "conflict" as const,
        matchedIdentity: "idempotency_key" as const,
      }),
    );
    const store = createCanonicalKeygenWebhookStore(testKeygenConfig(), {
      persistKeygenAcceptance,
    });
    await expect(
      store.persistReceiptAndEnqueueReconciliation({
        receipt: RECEIPT,
        acceptanceAudit: ACCEPTANCE_AUDIT,
      }),
    ).resolves.toBe("conflict");

    await expect(
      store.persistReceiptAndEnqueueReconciliation({
        receipt: { ...RECEIPT, environmentId: "different-environment" },
        acceptanceAudit: ACCEPTANCE_AUDIT,
      }),
    ).rejects.toThrow("configuration mismatch");

    const controller = new AbortController();
    controller.abort();
    await expect(
      store.persistReceiptAndEnqueueReconciliation(
        { receipt: RECEIPT, acceptanceAudit: ACCEPTANCE_AUDIT },
        controller.signal,
      ),
    ).rejects.toThrow("cancelled");
  });

  it("maps live authority to production and omits an absent resource update time", async () => {
    const persistKeygenAcceptance = vi.fn<WebhookRepository["persistKeygenAcceptance"]>(async () =>
      insertedResult(),
    );
    const store = createCanonicalKeygenWebhookStore(
      testKeygenConfig({
        mode: "live",
        environmentCode: "production",
        liveMutationsEnabled: true,
      }),
      { persistKeygenAcceptance },
    );
    await store.persistReceiptAndEnqueueReconciliation({
      receipt: { ...RECEIPT, resourceUpdatedAt: null },
      acceptanceAudit: ACCEPTANCE_AUDIT,
    });
    expect(persistKeygenAcceptance).toHaveBeenCalledWith(
      expect.objectContaining({
        receipt: expect.not.objectContaining({ resourceUpdatedAt: expect.anything() }),
        reconciliation: expect.objectContaining({ maxAttempts: 8 }),
      }),
      undefined,
    );
    expect(persistKeygenAcceptance.mock.calls[0]?.[0].receipt.environment).toBe("production");
  });

  it.each([
    ["provider event ID", { receipt: { ...RECEIPT, providerEventId: "invalid" } }],
    ["idempotency digest", { receipt: { ...RECEIPT, idempotencyTokenSha256: "invalid" } }],
    ["payload digest", { receipt: { ...RECEIPT, rawBodySha256: "invalid" } }],
    ["occurred time", { receipt: { ...RECEIPT, occurredAt: "invalid" } }],
    ["received time", { receipt: { ...RECEIPT, receivedAt: "invalid" } }],
    ["audit event ID", { receipt: RECEIPT, audit: { ...ACCEPTANCE_AUDIT, eventId: "invalid" } }],
    [
      "audit request ID",
      { receipt: RECEIPT, audit: { ...ACCEPTANCE_AUDIT, requestId: "invalid" } },
    ],
  ] as const)("rejects an invalid %s before W05 persistence", async (_label, candidate) => {
    const persistKeygenAcceptance = vi.fn<WebhookRepository["persistKeygenAcceptance"]>(async () =>
      insertedResult(),
    );
    const store = createCanonicalKeygenWebhookStore(testKeygenConfig(), {
      persistKeygenAcceptance,
    });
    await expect(
      store.persistReceiptAndEnqueueReconciliation({
        receipt: candidate.receipt,
        acceptanceAudit: "audit" in candidate ? candidate.audit : ACCEPTANCE_AUDIT,
      }),
    ).rejects.toThrow("invalid");
    expect(persistKeygenAcceptance).not.toHaveBeenCalled();
  });
});
