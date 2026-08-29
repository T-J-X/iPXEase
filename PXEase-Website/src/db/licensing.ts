import "server-only";

import { createHash } from "node:crypto";
import { and, eq, sql } from "drizzle-orm";
import type {
  ActivationClaim,
  ActivationReplayMachine,
  ActivationStore,
  ActivationTerminalDenial,
} from "../contracts/gateways/licensing-repository";
import type { Database } from "./client";
import { deviceLabels, licenseActivations, licenses, licensingOperationReceipts } from "./schema";

const ACTIVATION_LEASE_MILLISECONDS = 2 * 60 * 1_000;

function sha256(value: string): string {
  return createHash("sha256").update(value, "utf8").digest("hex");
}

function validDate(value: string, label: string): Date {
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) {
    throw new TypeError(`${label} must be a valid date-time`);
  }
  return date;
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

function validateRequestKey(requestKey: string): string {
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
    async claim(requestKey: string): Promise<ActivationClaim> {
      const requestKeyDigest = validateRequestKey(requestKey);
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
            status: "processing",
            leaseExpiresAt,
            updatedAt: now,
          })
          .onConflictDoNothing()
          .returning({ id: licensingOperationReceipts.id });
        if (inserted[0]) {
          return { status: "acquired", operationId: inserted[0].id };
        }

        const rows = await tx
          .select({
            id: licensingOperationReceipts.id,
            status: licensingOperationReceipts.status,
            outcome: licensingOperationReceipts.outcome,
            providerProjection: licensingOperationReceipts.providerProjection,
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
        const duplicate = terminalDuplicate(
          existing.status,
          existing.outcome,
          existing.providerProjection,
        );
        if (duplicate) return duplicate;
        if (
          existing.status === "processing" &&
          existing.leaseExpiresAt &&
          existing.leaseExpiresAt <= now
        ) {
          await tx
            .update(licensingOperationReceipts)
            .set({
              leaseExpiresAt,
              version: sql`${licensingOperationReceipts.version} + 1`,
              updatedAt: now,
            })
            .where(eq(licensingOperationReceipts.id, existing.id));
          return { status: "acquired", operationId: existing.id };
        }
        return { status: "busy" };
      });
    },

    async complete(input: Parameters<ActivationStore["complete"]>[0]): Promise<void> {
      if (input.machine.label.length < 1 || input.machine.label.length > 255) {
        throw new TypeError("Activation label is invalid");
      }
      const activatedAt = validDate(input.machine.activatedAt, "activatedAt");
      const providerUpdatedAt = validDate(input.machine.updatedAt, "updatedAt");
      const lastSeenAt = input.machine.lastSeenAt
        ? validDate(input.machine.lastSeenAt, "lastSeenAt")
        : null;
      const now = clock();
      await database.transaction(async (tx) => {
        const licenceRows = await tx
          .select({ id: licenses.id, environment: licenses.environment })
          .from(licenses)
          .where(eq(licenses.keygenLicenseId, input.machine.externalLicenceId))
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
            deviceBindingDigest: sha256(input.fingerprintPseudonym),
            status: "active",
            platform: "macos",
            architecture: normalizeArchitecture(input.machine.architecture),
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
              deviceBindingDigest: sha256(input.fingerprintPseudonym),
              status: "active",
              architecture: normalizeArchitecture(input.machine.architecture),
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
            label: input.machine.label,
            updatedAt: now,
          })
          .onConflictDoUpdate({
            target: deviceLabels.activationId,
            set: {
              label: input.machine.label,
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
            bindingPseudonymDigest: sha256(input.fingerprintPseudonym),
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
      const rows = await database
        .update(licensingOperationReceipts)
        .set({
          status: "queued",
          outcome: input.reason,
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
