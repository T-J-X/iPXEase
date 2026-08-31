import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

import { createHash } from "node:crypto";

import type { WebhookRepository } from "@/contracts/gateways/webhook-repository";
import type { AuditEventId, IsoDateTime, RequestId, Sha256Digest } from "@/contracts/shared";

import type { KeygenConfig } from "./keygen/config";
import type { KeygenWebhookStore, VerifiedKeygenWebhookReceipt } from "../webhooks/keygen-webhook";

const RECONCILIATION_MAX_ATTEMPTS = 8;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;
const SHA256 = /^[0-9a-f]{64}$/u;

/** Binds the W17 verified receipt to W05's one-transaction persistence seam. */
export function createCanonicalKeygenWebhookStore(
  config: KeygenConfig,
  repository: Pick<WebhookRepository, "persistKeygenAcceptance">,
): KeygenWebhookStore {
  const environment = config.mode === "sandbox" ? "sandbox" : "production";
  return Object.freeze({
    async persistReceiptAndEnqueueReconciliation(
      input: Parameters<KeygenWebhookStore["persistReceiptAndEnqueueReconciliation"]>[0],
      signal?: AbortSignal,
    ): Promise<"inserted" | "duplicate" | "conflict"> {
      if (signal?.aborted) {
        throw new Error("Keygen webhook persistence was cancelled");
      }
      assertReceiptForConfiguration(config, input.receipt);
      const result = await repository.persistKeygenAcceptance(
        {
          receipt: {
            provider: "keygen",
            environment,
            providerEventId: input.receipt.providerEventId,
            eventType: input.receipt.eventType,
            occurredAt: asIsoDateTime(input.receipt.occurredAt, "webhook occurredAt"),
            resourceType: input.receipt.resourceType,
            resourceId: input.receipt.resourceId,
            ...(input.receipt.resourceUpdatedAt === null
              ? {}
              : {
                  resourceUpdatedAt: asIsoDateTime(
                    input.receipt.resourceUpdatedAt,
                    "webhook resourceUpdatedAt",
                  ),
                }),
            payloadDigest: asSha256(input.receipt.rawBodySha256, "webhook payload digest"),
            idempotencyKeyDigest: asSha256(
              input.receipt.idempotencyTokenSha256,
              "webhook idempotency digest",
            ),
            normalizedPayload: Object.freeze({
              eventType: input.receipt.eventType,
              resourceType: input.receipt.resourceType,
              resourceId: input.receipt.resourceId,
              resourceUpdatedAt: input.receipt.resourceUpdatedAt,
              reconciliationLicenceId: input.receipt.reconciliationLicenceId,
            }),
            receivedAt: asIsoDateTime(input.receipt.receivedAt, "webhook receivedAt"),
          },
          auditIntent: {
            id: asAuditEventId(input.acceptanceAudit.eventId, "webhook audit event ID"),
            occurredAt: asIsoDateTime(input.acceptanceAudit.occurredAt, "webhook audit occurredAt"),
            requestId: asRequestId(input.acceptanceAudit.requestId, "webhook request ID"),
            actor: { kind: "provider", provider: "keygen" },
            action: "webhook.keygen.accepted",
            outcome: "succeeded",
          },
          reconciliation: {
            dedupeKeyDigest: reconciliationDedupeKey(
              environment,
              input.receipt.idempotencyTokenSha256,
            ),
            availableAt: asIsoDateTime(
              input.receipt.receivedAt,
              "webhook reconciliation availableAt",
            ),
            maxAttempts: RECONCILIATION_MAX_ATTEMPTS,
          },
        },
        signal === undefined ? undefined : { signal },
      );
      return result.disposition;
    },
  });
}

function assertReceiptForConfiguration(
  config: KeygenConfig,
  receipt: VerifiedKeygenWebhookReceipt,
): void {
  if (receipt.provider !== "keygen" || receipt.environmentId !== config.environmentId) {
    throw new TypeError("Keygen webhook receipt configuration mismatch");
  }
  assertUuid(receipt.providerEventId, "webhook provider event ID");
  asSha256(receipt.idempotencyTokenSha256, "webhook idempotency digest");
  asSha256(receipt.rawBodySha256, "webhook payload digest");
}

function reconciliationDedupeKey(
  environment: "sandbox" | "production",
  idempotencyDigest: string,
): Sha256Digest {
  const digest = createHash("sha256")
    .update("keygen-reconciliation-v1\0", "utf8")
    .update(environment, "utf8")
    .update("\0", "utf8")
    .update(idempotencyDigest, "utf8")
    .digest("hex");
  return asSha256(digest, "webhook reconciliation digest");
}

function asIsoDateTime(value: string, label: string): IsoDateTime {
  if (!Number.isFinite(Date.parse(value))) {
    throw new TypeError(`${label} is invalid`);
  }
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded scalar boundary.
  return value as IsoDateTime;
}

function asSha256(value: string, label: string): Sha256Digest {
  if (!SHA256.test(value)) throw new TypeError(`${label} is invalid`);
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded scalar boundary.
  return value as Sha256Digest;
}

function assertUuid(value: string, label: string): void {
  if (!UUID.test(value)) throw new TypeError(`${label} is invalid`);
}

function asAuditEventId(value: string, label: string): AuditEventId {
  assertUuid(value, label);
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded scalar boundary.
  return value as AuditEventId;
}

function asRequestId(value: string, label: string): RequestId {
  assertUuid(value, label);
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded scalar boundary.
  return value as RequestId;
}
