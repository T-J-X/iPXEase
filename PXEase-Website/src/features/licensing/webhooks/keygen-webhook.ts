import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { createHash } from "node:crypto";

import { z } from "zod";
import { KEYGEN_LICENSING_EVENT_TYPES, type KeygenLicensingEventType } from "@/contracts/licensing";
import type { SecurityAuditContext } from "@/lib/security/audit";

import type { KeygenConfig } from "../server/keygen/config";
import { verifyKeygenMessageSignature } from "../server/keygen/signatures";

const isoTimestamp = z.string().datetime({ offset: true });
const resourceIdentifier = z.object({
  id: z.string().uuid(),
  type: z.string().min(1).max(64),
});

const webhookEnvelopeSchema = z.object({
  data: z.object({
    id: z.string().uuid(),
    type: z.literal("webhook-events"),
    meta: z.object({
      idempotencyToken: z
        .string()
        .min(32)
        .max(255)
        .regex(/^[A-Za-z0-9._-]+$/u),
    }),
    attributes: z.object({
      event: z.enum(KEYGEN_LICENSING_EVENT_TYPES),
      payload: z.string().min(2).max(1_000_000),
      created: isoTimestamp,
      updated: isoTimestamp,
    }),
    relationships: z.object({
      account: z.object({ data: resourceIdentifier }),
      environment: z.object({ data: resourceIdentifier }),
    }),
  }),
});

const webhookPayloadSchema = z.object({
  data: z.object({
    id: z.string().min(1).max(255),
    type: z.string().min(1).max(64),
    attributes: z
      .object({
        updated: isoTimestamp.optional(),
      })
      .passthrough(),
    relationships: z
      .object({
        license: z.object({ data: resourceIdentifier.nullable() }).optional(),
      })
      .passthrough()
      .optional(),
  }),
});

export interface VerifiedKeygenWebhookReceipt {
  readonly provider: "keygen";
  readonly environmentId: string;
  readonly providerEventId: string;
  readonly idempotencyTokenSha256: string;
  readonly eventType: KeygenLicensingEventType;
  readonly occurredAt: string;
  readonly resourceType: string;
  readonly resourceId: string;
  readonly resourceUpdatedAt: string | null;
  readonly reconciliationLicenceId: string | null;
  readonly rawBodySha256: string;
  readonly receivedAt: string;
}

export interface KeygenWebhookStore {
  /**
   * One transaction must insert the receipt, acceptance audit, and
   * reconciliation outbox item. Duplicate means either the provider event ID
   * or provider/environment/idempotency-token digest already exists with the
   * same payload digest. Reuse with a different digest is a conflict and must
   * not append the supplied success audit or reconciliation item.
   */
  persistReceiptAndEnqueueReconciliation(
    input: Readonly<{
      receipt: VerifiedKeygenWebhookReceipt;
      acceptanceAudit: SecurityAuditContext;
    }>,
    signal?: AbortSignal,
  ): Promise<"inserted" | "duplicate" | "conflict">;
}

export type ProcessKeygenWebhookResult = Readonly<{
  status: "accepted" | "duplicate" | "conflict";
  eventType: string;
}>;

export class KeygenWebhookVerificationError extends Error {
  readonly code: string;

  constructor(code: string) {
    super("Keygen webhook verification failed");
    this.name = "KeygenWebhookVerificationError";
    this.code = code;
  }
}

export async function processKeygenWebhook(
  dependencies: Readonly<{
    config: KeygenConfig;
    store: KeygenWebhookStore;
    now: () => Date;
  }>,
  input: Readonly<{
    rawBody: Uint8Array;
    contentType: string | null;
    dateHeader: string | null;
    digestHeader: string | null;
    signatureHeader: string | null;
    requestTarget: string;
    acceptanceAudit: SecurityAuditContext;
    signal?: AbortSignal;
  }>,
): Promise<ProcessKeygenWebhookResult> {
  const receipt = verifyAndSanitizeKeygenWebhook(dependencies.config, input, dependencies.now());
  const persisted = await dependencies.store.persistReceiptAndEnqueueReconciliation(
    { receipt, acceptanceAudit: input.acceptanceAudit },
    input.signal,
  );
  return {
    status:
      persisted === "inserted" ? "accepted" : persisted === "duplicate" ? "duplicate" : "conflict",
    eventType: receipt.eventType,
  };
}

export function verifyAndSanitizeKeygenWebhook(
  config: KeygenConfig,
  input: Readonly<{
    rawBody: Uint8Array;
    contentType: string | null;
    dateHeader: string | null;
    digestHeader: string | null;
    signatureHeader: string | null;
    requestTarget: string;
  }>,
  now: Date,
): VerifiedKeygenWebhookReceipt {
  if (input.rawBody.byteLength < 2 || input.rawBody.byteLength > 1_000_000) {
    throw new KeygenWebhookVerificationError("WEBHOOK_BODY_SIZE_INVALID");
  }
  if (!isAcceptedWebhookContentType(input.contentType)) {
    throw new KeygenWebhookVerificationError("WEBHOOK_CONTENT_TYPE_INVALID");
  }
  if (input.requestTarget !== config.webhookPath) {
    throw new KeygenWebhookVerificationError("WEBHOOK_TARGET_INVALID");
  }

  try {
    verifyKeygenMessageSignature({
      method: "POST",
      requestTarget: input.requestTarget,
      host: config.webhookHost,
      rawBody: input.rawBody,
      dateHeader: input.dateHeader,
      digestHeader: input.digestHeader,
      signatureHeader: input.signatureHeader,
      expectedKeyId: config.accountId,
      expectedAlgorithm: config.signatureAlgorithm,
      publicKey: config.signaturePublicKey,
      now,
    });
  } catch {
    throw new KeygenWebhookVerificationError("WEBHOOK_SIGNATURE_INVALID");
  }

  let decoded: string;
  let rawEnvelope: unknown;
  try {
    decoded = new TextDecoder("utf-8", { fatal: true }).decode(input.rawBody);
    rawEnvelope = JSON.parse(decoded);
  } catch {
    throw new KeygenWebhookVerificationError("WEBHOOK_JSON_INVALID");
  }
  const envelopeResult = webhookEnvelopeSchema.safeParse(rawEnvelope);
  if (!envelopeResult.success) {
    throw new KeygenWebhookVerificationError("WEBHOOK_ENVELOPE_INVALID");
  }
  const envelope = envelopeResult.data.data;
  if (
    envelope.relationships.account.data.type !== "accounts" ||
    envelope.relationships.account.data.id !== config.accountId ||
    envelope.relationships.environment.data.type !== "environments" ||
    envelope.relationships.environment.data.id !== config.environmentId
  ) {
    throw new KeygenWebhookVerificationError("WEBHOOK_TENANT_MISMATCH");
  }

  let rawPayload: unknown;
  try {
    rawPayload = JSON.parse(envelope.attributes.payload);
  } catch {
    throw new KeygenWebhookVerificationError("WEBHOOK_PAYLOAD_JSON_INVALID");
  }
  const payloadResult = webhookPayloadSchema.safeParse(rawPayload);
  if (!payloadResult.success) {
    throw new KeygenWebhookVerificationError("WEBHOOK_PAYLOAD_INVALID");
  }
  const payload = payloadResult.data.data;
  assertEventResourceMatch(envelope.attributes.event, payload.type);
  assertWebhookTimestamps(envelope.attributes.created, payload.attributes.updated, now);

  const relatedLicence = payload.relationships?.license?.data;
  if (
    relatedLicence !== undefined &&
    relatedLicence !== null &&
    relatedLicence.type !== "licenses"
  ) {
    throw new KeygenWebhookVerificationError("WEBHOOK_LICENCE_RELATIONSHIP_INVALID");
  }
  const reconciliationLicenceId =
    payload.type === "licenses"
      ? payload.id
      : payload.type === "machines" && relatedLicence?.type === "licenses"
        ? relatedLicence.id
        : null;

  return Object.freeze({
    provider: "keygen",
    environmentId: config.environmentId,
    providerEventId: envelope.id,
    idempotencyTokenSha256: createHash("sha256")
      .update(envelope.meta.idempotencyToken, "utf8")
      .digest("hex"),
    eventType: envelope.attributes.event,
    occurredAt: envelope.attributes.created,
    resourceType: payload.type,
    resourceId: payload.id,
    resourceUpdatedAt: payload.attributes.updated ?? null,
    reconciliationLicenceId,
    rawBodySha256: createHash("sha256").update(input.rawBody).digest("hex"),
    receivedAt: now.toISOString(),
  });
}

function assertWebhookTimestamps(
  occurredAt: string,
  resourceUpdatedAt: string | undefined,
  now: Date,
): void {
  const maximumFutureTime = now.getTime() + 5 * 60 * 1_000;
  if (
    Date.parse(occurredAt) > maximumFutureTime ||
    (resourceUpdatedAt !== undefined && Date.parse(resourceUpdatedAt) > maximumFutureTime)
  ) {
    throw new KeygenWebhookVerificationError("WEBHOOK_TIMESTAMP_IN_FUTURE");
  }
}

function assertEventResourceMatch(eventType: string, resourceType: string): void {
  if (
    (eventType.startsWith("license.") && resourceType !== "licenses") ||
    (eventType.startsWith("machine.") && resourceType !== "machines")
  ) {
    throw new KeygenWebhookVerificationError("WEBHOOK_RESOURCE_TYPE_MISMATCH");
  }
}

function isAcceptedWebhookContentType(value: string | null): boolean {
  const mediaType = value?.split(";", 1)[0]?.trim().toLowerCase();
  return mediaType === "application/vnd.api+json" || mediaType === "application/json";
}
