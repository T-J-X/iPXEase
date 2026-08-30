import "server-only";

import { createHash } from "node:crypto";
import { and, eq, sql } from "drizzle-orm";
import type {
  ActivationClaimInput,
  ActivationClaimPayloadV1,
  ActivationClaim,
  ActivationReplayMachine,
  ActivationStore,
  ActivationTerminalDenial,
  DurableActivationClaim,
} from "../contracts/gateways/licensing-repository";
import {
  ACTIVATION_CLAIM_CANONICALIZATION,
  LICENSING_RETRY_DELAY_MAX_SECONDS,
} from "../contracts/gateways/licensing-repository";
import type { IsoDateTime, Sha256Digest } from "../contracts/shared";
import type { Database } from "./client";
import {
  deviceLabels,
  licenseActivations,
  licenses,
  licensingOperationReceipts,
} from "./schema/licensing";

const ACTIVATION_LEASE_MILLISECONDS = 2 * 60 * 1_000;

function sha256(value: string): Sha256Digest {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- SHA-256 hex branding boundary
  return createHash("sha256").update(value, "utf8").digest("hex") as Sha256Digest;
}

function storedSha256(value: string, label: string): Sha256Digest {
  if (!/^[0-9a-f]{64}$/u.test(value)) throw new Error(`${label} is invalid`);
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated digest branding boundary
  return value as Sha256Digest;
}

function boundedText<Value extends string>(value: Value, maximum: number, label: string): Value {
  if (value.length < 1 || value.length > maximum || /[\r\n\0]/u.test(value)) {
    throw new TypeError(`${label} is invalid`);
  }
  return value;
}

function canonicalActivationPayload(input: ActivationClaimInput): ActivationClaimPayloadV1 {
  const payload = input.payload;
  if (
    payload.schemaVersion !== 1 ||
    payload.canonicalization !== ACTIVATION_CLAIM_CANONICALIZATION ||
    payload.action !== "activate_device"
  ) {
    throw new TypeError("Activation claim contract is invalid");
  }
  if (payload.actor.kind !== "user" && payload.actor.kind !== "system") {
    throw new TypeError("Activation actor is invalid");
  }
  const actor =
    payload.actor.kind === "user"
      ? {
          kind: "user" as const,
          userId: boundedText(payload.actor.userId, 255, "Activation actor user ID"),
          ...(payload.actor.sessionId !== undefined
            ? {
                sessionId: boundedText(payload.actor.sessionId, 255, "Activation actor session ID"),
              }
            : {}),
          ...(payload.actor.activeOrganizationId !== undefined
            ? {
                activeOrganizationId: boundedText(
                  payload.actor.activeOrganizationId,
                  255,
                  "Activation actor organisation ID",
                ),
              }
            : {}),
        }
      : {
          kind: "system" as const,
          component: boundedText(payload.actor.component, 120, "Activation actor component"),
        };
  const deviceBindingPseudonym = payload.device.deviceBindingPseudonym;
  if (!/^[A-Za-z0-9_-]{43}$/u.test(deviceBindingPseudonym)) {
    throw new TypeError("Activation device binding must be an HMAC-SHA-256 base64url pseudonym");
  }
  const architecture = payload.device.architecture;
  if (architecture !== null) boundedText(architecture, 64, "Activation architecture");
  if (payload.device.platform !== "macos") {
    throw new TypeError("Activation platform is invalid");
  }
  if (!(["test", "sandbox", "production"] as const).includes(payload.environment)) {
    throw new TypeError("Activation environment is invalid");
  }
  return {
    schemaVersion: 1,
    canonicalization: ACTIVATION_CLAIM_CANONICALIZATION,
    actor,
    action: "activate_device",
    resource: {
      localLicenceId: boundedText(
        payload.resource.localLicenceId,
        255,
        "Activation local licence ID",
      ),
      externalLicenceId: boundedText(
        payload.resource.externalLicenceId,
        255,
        "Activation external licence ID",
      ),
    },
    environment: payload.environment,
    device: {
      deviceBindingPseudonym,
      label: boundedText(payload.device.label, 255, "Activation label"),
      platform: "macos",
      architecture,
    },
  };
}

function activationPayloadDigest(payload: ActivationClaimPayloadV1): Sha256Digest {
  return sha256(JSON.stringify(payload));
}

function parseActivationPayload(value: unknown): ActivationClaimPayloadV1 {
  if (!value || typeof value !== "object") {
    throw new Error("Activation claim payload is unavailable");
  }
  // Canonicalisation performs all runtime field checks and reconstructs field order.
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated immediately below
  const payload = value as ActivationClaimPayloadV1;
  return canonicalActivationPayload({
    requestKey: "validated-request-key",
    payload,
  });
}

function validDate(value: string, label: string): Date {
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) {
    throw new TypeError(`${label} must be a valid date-time`);
  }
  return date;
}

function asIsoDateTime(value: Date): IsoDateTime {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Date#toISOString branding boundary
  return value.toISOString() as IsoDateTime;
}

function isNullableString(value: unknown): value is string | null {
  return value === null || typeof value === "string";
}

function isActivationReplayMachine(value: unknown): value is ActivationReplayMachine {
  if (!value || typeof value !== "object") return false;
  return (
    "externalMachineId" in value &&
    typeof value.externalMachineId === "string" &&
    "externalLicenceId" in value &&
    typeof value.externalLicenceId === "string" &&
    "label" in value &&
    typeof value.label === "string" &&
    "platform" in value &&
    isNullableString(value.platform) &&
    "architecture" in value &&
    isNullableString(value.architecture) &&
    "activatedAt" in value &&
    typeof value.activatedAt === "string" &&
    "lastSeenAt" in value &&
    isNullableString(value.lastSeenAt) &&
    "updatedAt" in value &&
    typeof value.updatedAt === "string"
  );
}

function validateRequestKey(requestKey: string): Sha256Digest {
  if (requestKey.length < 16 || requestKey.length > 512 || /[\r\n\0]/u.test(requestKey)) {
    throw new TypeError("Activation request key is invalid");
  }
  return sha256(requestKey);
}

function normalizeArchitecture(value: string | null): "arm64" | "x86_64" | "universal" | "unknown" {
  return value === "arm64" || value === "x86_64" || value === "universal" ? value : "unknown";
}

function terminalDuplicate(
  status: string,
  outcome: string | null,
  providerProjection: unknown,
): ActivationClaim | undefined {
  if (
    status === "succeeded" &&
    outcome === "activated" &&
    isActivationReplayMachine(providerProjection)
  ) {
    return {
      status: "duplicate",
      outcome: { status: "activated", machine: providerProjection },
    };
  }
  if (status === "denied" && (outcome === "limit_reached" || outcome === "fingerprint_conflict")) {
    return { status: "duplicate", outcome: { status: outcome } };
  }
  return undefined;
}

/** PostgreSQL implementation of the W17-compatible durable activation store. */
export function createActivationStore(
  database: Database,
  clock: () => Date = () => new Date(),
): ActivationStore {
  return Object.freeze({
    async claim(input: ActivationClaimInput): Promise<ActivationClaim> {
      const requestKeyDigest = validateRequestKey(input.requestKey);
      const requestPayload = canonicalActivationPayload(input);
      const requestPayloadDigest = activationPayloadDigest(requestPayload);
      const now = clock();
      if (!Number.isFinite(now.getTime())) {
        throw new TypeError("Activation clock must return a valid date");
      }
      const leaseExpiresAt = new Date(now.getTime() + ACTIVATION_LEASE_MILLISECONDS);
      return database.transaction(async (tx) => {
        const inserted = await tx
          .insert(licensingOperationReceipts)
          .values({
            kind: "activate_device",
            requestKeyDigest,
            requestPayloadDigest,
            requestPayload,
            licenseId: requestPayload.resource.localLicenceId,
            bindingPseudonymDigest: sha256(requestPayload.device.deviceBindingPseudonym),
            status: "processing",
            leaseExpiresAt,
            updatedAt: now,
          })
          .onConflictDoNothing()
          .returning({ id: licensingOperationReceipts.id });
        if (inserted[0]) {
          return {
            status: "acquired",
            operationId: inserted[0].id,
            payloadDigest: requestPayloadDigest,
          };
        }

        const rows = await tx
          .select({
            id: licensingOperationReceipts.id,
            status: licensingOperationReceipts.status,
            outcome: licensingOperationReceipts.outcome,
            requestPayloadDigest: licensingOperationReceipts.requestPayloadDigest,
            providerProjection: licensingOperationReceipts.providerProjection,
            availableAt: licensingOperationReceipts.availableAt,
            leaseExpiresAt: licensingOperationReceipts.leaseExpiresAt,
          })
          .from(licensingOperationReceipts)
          .where(
            and(
              eq(licensingOperationReceipts.kind, "activate_device"),
              eq(licensingOperationReceipts.requestKeyDigest, requestKeyDigest),
            ),
          )
          .for("update");
        const existing = rows[0];
        if (!existing) throw new Error("Activation receipt disappeared");
        if (existing.requestPayloadDigest !== requestPayloadDigest) {
          return { status: "payload_mismatch" };
        }
        const duplicate = terminalDuplicate(
          existing.status,
          existing.outcome,
          existing.providerProjection,
        );
        if (duplicate) return duplicate;
        if (
          (existing.status === "queued" && existing.availableAt <= now) ||
          (existing.status === "processing" &&
            existing.leaseExpiresAt &&
            existing.leaseExpiresAt <= now)
        ) {
          await tx
            .update(licensingOperationReceipts)
            .set({
              status: "processing",
              outcome: null,
              availableAt: now,
              leaseExpiresAt,
              version: sql`${licensingOperationReceipts.version} + 1`,
              updatedAt: now,
            })
            .where(eq(licensingOperationReceipts.id, existing.id));
          return {
            status: "acquired",
            operationId: existing.id,
            payloadDigest: requestPayloadDigest,
          };
        }
        return { status: "busy" };
      });
    },

    async getDurableClaim(operationId: string): Promise<DurableActivationClaim | undefined> {
      const rows = await database
        .select({
          id: licensingOperationReceipts.id,
          state: licensingOperationReceipts.status,
          payloadDigest: licensingOperationReceipts.requestPayloadDigest,
          payload: licensingOperationReceipts.requestPayload,
          availableAt: licensingOperationReceipts.availableAt,
        })
        .from(licensingOperationReceipts)
        .where(
          and(
            eq(licensingOperationReceipts.id, operationId),
            eq(licensingOperationReceipts.kind, "activate_device"),
          ),
        )
        .limit(1);
      const row = rows[0];
      if (!row) return undefined;
      if (
        row.state !== "processing" &&
        row.state !== "queued" &&
        row.state !== "succeeded" &&
        row.state !== "denied" &&
        row.state !== "manual_review"
      ) {
        throw new Error("Activation claim state is invalid");
      }
      return {
        operationId: row.id,
        payloadDigest: storedSha256(row.payloadDigest, "Activation payload digest"),
        payload: parseActivationPayload(row.payload),
        state: row.state,
        availableAt: asIsoDateTime(row.availableAt),
      };
    },

    async complete(input: Parameters<ActivationStore["complete"]>[0]): Promise<void> {
      const activatedAt = validDate(input.machine.activatedAt, "activatedAt");
      const providerUpdatedAt = validDate(input.machine.updatedAt, "updatedAt");
      const lastSeenAt = input.machine.lastSeenAt
        ? validDate(input.machine.lastSeenAt, "lastSeenAt")
        : null;
      const now = clock();
      await database.transaction(async (tx) => {
        const receiptRows = await tx
          .select({
            payload: licensingOperationReceipts.requestPayload,
          })
          .from(licensingOperationReceipts)
          .where(
            and(
              eq(licensingOperationReceipts.id, input.operationId),
              eq(licensingOperationReceipts.kind, "activate_device"),
              eq(licensingOperationReceipts.status, "processing"),
            ),
          )
          .for("update");
        const receipt = receiptRows[0];
        if (!receipt) throw new Error("Activation claim is no longer active");
        const claimPayload = parseActivationPayload(receipt.payload);
        if (input.machine.externalLicenceId !== claimPayload.resource.externalLicenceId) {
          throw new Error("Activation provider licence does not match its durable claim");
        }
        const licenceRows = await tx
          .select({ id: licenses.id, environment: licenses.environment })
          .from(licenses)
          .where(
            and(
              eq(licenses.id, claimPayload.resource.localLicenceId),
              eq(licenses.environment, claimPayload.environment),
              eq(licenses.keygenLicenseId, claimPayload.resource.externalLicenceId),
            ),
          )
          .for("update");
        const licence = licenceRows[0];
        if (!licence || licenceRows.length !== 1) {
          throw new Error("Activation licence mapping is unavailable");
        }
        const activationRows = await tx
          .insert(licenseActivations)
          .values({
            licenseId: licence.id,
            environment: licence.environment,
            keygenMachineId: input.machine.externalMachineId,
            deviceBindingDigest: sha256(claimPayload.device.deviceBindingPseudonym),
            status: "active",
            platform: claimPayload.device.platform,
            architecture: normalizeArchitecture(
              claimPayload.device.architecture ?? input.machine.architecture,
            ),
            activatedAt,
            lastSeenAt,
            providerUpdatedAt,
            lastEventOccurredAt: providerUpdatedAt,
            sourceEventId: `activation-operation:${input.operationId}`,
            projectionVersion: 1n,
            updatedAt: now,
          })
          .onConflictDoUpdate({
            target: [licenseActivations.environment, licenseActivations.keygenMachineId],
            set: {
              deviceBindingDigest: sha256(claimPayload.device.deviceBindingPseudonym),
              status: "active",
              architecture: normalizeArchitecture(
                claimPayload.device.architecture ?? input.machine.architecture,
              ),
              activatedAt,
              lastSeenAt,
              deactivatedAt: null,
              providerUpdatedAt,
              lastEventOccurredAt: providerUpdatedAt,
              sourceEventId: `activation-operation:${input.operationId}`,
              projectionVersion: sql`${licenseActivations.projectionVersion} + 1`,
              updatedAt: now,
            },
          })
          .returning({
            id: licenseActivations.id,
            licenseId: licenseActivations.licenseId,
          });
        const activation = activationRows[0];
        if (!activation || activation.licenseId !== licence.id) {
          throw new Error("Activation provider identity is already mapped elsewhere");
        }
        await tx
          .insert(deviceLabels)
          .values({
            activationId: activation.id,
            label: claimPayload.device.label,
            updatedAt: now,
          })
          .onConflictDoUpdate({
            target: deviceLabels.activationId,
            set: {
              label: claimPayload.device.label,
              version: sql`${deviceLabels.version} + 1`,
              updatedAt: now,
            },
          });
        await tx
          .update(licenses)
          .set({
            activeActivationCount: sql`(
              select count(*)::integer
              from ${licenseActivations}
              where ${licenseActivations.licenseId} = ${licence.id}
                and ${licenseActivations.status} = 'active'
            )`,
            projectionVersion: sql`${licenses.projectionVersion} + 1`,
            updatedAt: now,
          })
          .where(eq(licenses.id, licence.id));
        const completed = await tx
          .update(licensingOperationReceipts)
          .set({
            status: "succeeded",
            outcome: "activated",
            licenseId: licence.id,
            activationId: activation.id,
            providerProjection: input.machine,
            bindingPseudonymDigest: sha256(claimPayload.device.deviceBindingPseudonym),
            leaseExpiresAt: null,
            completedAt: now,
            version: sql`${licensingOperationReceipts.version} + 1`,
            updatedAt: now,
          })
          .where(
            and(
              eq(licensingOperationReceipts.id, input.operationId),
              eq(licensingOperationReceipts.kind, "activate_device"),
              eq(licensingOperationReceipts.status, "processing"),
            ),
          )
          .returning({ id: licensingOperationReceipts.id });
        if (!completed[0]) throw new Error("Activation claim is no longer active");
      });
    },

    async completeDenied(
      input: Readonly<{
        operationId: string;
        outcome: ActivationTerminalDenial;
      }>,
    ): Promise<void> {
      const now = clock();
      const rows = await database
        .update(licensingOperationReceipts)
        .set({
          status: "denied",
          outcome: input.outcome,
          leaseExpiresAt: null,
          completedAt: now,
          version: sql`${licensingOperationReceipts.version} + 1`,
          updatedAt: now,
        })
        .where(
          and(
            eq(licensingOperationReceipts.id, input.operationId),
            eq(licensingOperationReceipts.kind, "activate_device"),
            eq(licensingOperationReceipts.status, "processing"),
          ),
        )
        .returning({ id: licensingOperationReceipts.id });
      if (!rows[0]) throw new Error("Activation claim is no longer active");
    },

    async queue(input: Parameters<ActivationStore["queue"]>[0]): Promise<void> {
      const now = clock();
      if (!Number.isFinite(now.getTime())) {
        throw new TypeError("Activation clock must return a valid date");
      }
      const retryAt = validDate(input.retryAt, "retryAt");
      const maximumRetryAt = new Date(now.getTime() + LICENSING_RETRY_DELAY_MAX_SECONDS * 1_000);
      if (retryAt <= now || retryAt > maximumRetryAt) {
        throw new RangeError(
          `retryAt must be after now and no more than ${LICENSING_RETRY_DELAY_MAX_SECONDS} seconds ahead`,
        );
      }
      const rows = await database
        .update(licensingOperationReceipts)
        .set({
          status: "queued",
          outcome: input.reason,
          availableAt: retryAt,
          leaseExpiresAt: null,
          version: sql`${licensingOperationReceipts.version} + 1`,
          updatedAt: now,
        })
        .where(
          and(
            eq(licensingOperationReceipts.id, input.operationId),
            eq(licensingOperationReceipts.kind, "activate_device"),
            eq(licensingOperationReceipts.status, "processing"),
          ),
        )
        .returning({ id: licensingOperationReceipts.id });
      if (!rows[0]) throw new Error("Activation claim is no longer active");
    },

    async markManualReview(
      input: Parameters<ActivationStore["markManualReview"]>[0],
    ): Promise<void> {
      const now = clock();
      const rows = await database
        .update(licensingOperationReceipts)
        .set({
          status: "manual_review",
          outcome: "ambiguous_machines",
          providerProjection: {
            externalMachineIds: [...input.externalMachineIds],
          },
          leaseExpiresAt: null,
          completedAt: now,
          version: sql`${licensingOperationReceipts.version} + 1`,
          updatedAt: now,
        })
        .where(
          and(
            eq(licensingOperationReceipts.id, input.operationId),
            eq(licensingOperationReceipts.kind, "activate_device"),
            eq(licensingOperationReceipts.status, "processing"),
          ),
        )
        .returning({ id: licensingOperationReceipts.id });
      if (!rows[0]) throw new Error("Activation claim is no longer active");
    },
  });
}
