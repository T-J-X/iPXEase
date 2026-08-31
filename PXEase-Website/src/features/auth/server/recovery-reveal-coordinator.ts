import "server-only";

import { createHash, randomBytes } from "node:crypto";

import type { AuditEvent } from "@/contracts/audit";
import type { AuthCeremonyId } from "@/contracts/auth";
import type {
  ClaimRecoveryRevealOperationCommand,
  CompleteRecoveryRevealOperationCommand,
  CreateRecoveryRevealOperationCommand,
  FailExpiredRecoveryRevealOperationCommand,
  GetRecoveryRevealOperationStatusQuery,
  RecoveryRevealOperationRepository,
  RecoveryRevealOperationId,
  RecoveryRevealOperationStatusDto,
} from "@/contracts/gateways/auth-state";
import type { IdGenerator } from "@/contracts/gateways/id-generator";
import type { IsoDateTime, RequestId, SessionId, Sha256Digest, UserId } from "@/contracts/shared";
import type { Database } from "@/db/client";
import {
  createRecoveryRevealOperationRepository,
  type RecoveryRevealDatabaseTransaction,
  type RecoveryRevealMutationContext,
} from "@/db/recovery-reveal";

import type { AuthRecoveryRevealOperationCoordinator } from "./ports";
import { isSafeRecoveryCodeSet } from "./validation";

const CLAIM_LEASE_MILLISECONDS = 25_000;
const BOUNDED_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,199}$/u;
const REQUEST_ID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[47][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;
const OPERATION_REFERENCE_PATTERN = /^[A-Za-z0-9_-]{32,256}$/u;

function asUserId(value: string): UserId {
  if (!BOUNDED_ID_PATTERN.test(value)) throw new TypeError("Invalid recovery-reveal user binding");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated Better Auth opaque identifier to W05 brand
  return value as UserId;
}

function asSessionId(value: string): SessionId {
  if (!BOUNDED_ID_PATTERN.test(value)) {
    throw new TypeError("Invalid recovery-reveal session binding");
  }
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated Better Auth opaque identifier to W05 brand
  return value as SessionId;
}

function asRequestId(value: string): RequestId {
  if (!REQUEST_ID_PATTERN.test(value)) throw new TypeError("Invalid recovery-reveal request ID");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated UUID v4/v7 to W05 request ID brand
  return value as RequestId;
}

function asIsoDateTime(value: Date): IsoDateTime {
  if (!Number.isFinite(value.getTime())) throw new TypeError("Invalid recovery-reveal date-time");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Date#toISOString canonicalisation to W05 brand
  return value.toISOString() as IsoDateTime;
}

function digest(value: string): Sha256Digest {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- createHash emits an exact lower-case SHA-256 hex digest
  return createHash("sha256").update(value, "utf8").digest("hex") as Sha256Digest;
}

function createOpaqueOperationReference(): string {
  return randomBytes(32).toString("base64url");
}

function asRecoveryRevealOperationId(ids: IdGenerator): RecoveryRevealOperationId {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- canonical W05 UUID generator to purpose-specific UUID brand
  return ids.uuid() as RecoveryRevealOperationId;
}

function asAuthCeremonyId(ids: IdGenerator): AuthCeremonyId {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- canonical W05 UUID generator to purpose-specific UUID brand
  return ids.uuid() as AuthCeremonyId;
}

export interface RecoveryRevealCommandFactory {
  create(input: {
    readonly purpose: CreateRecoveryRevealOperationCommand["purpose"];
    readonly userId: string;
    readonly sessionId: string;
    readonly requestId: string;
    readonly now: Date;
    readonly expiresAt: Date;
  }): Promise<
    Readonly<{
      operationReference: string;
      command: CreateRecoveryRevealOperationCommand;
    }>
  >;
  status(input: {
    readonly operationReference: string;
    readonly userId: string;
    readonly sessionId: string;
    readonly now: Date;
  }): Promise<GetRecoveryRevealOperationStatusQuery>;
  claim(input: {
    readonly operationReference: string;
    readonly userId: string;
    readonly sessionId: string;
    readonly requestId: string;
    readonly now: Date;
    readonly leaseExpiresAt: Date;
    readonly expectedVersion: bigint;
  }): Promise<ClaimRecoveryRevealOperationCommand>;
  complete(input: {
    readonly operationReference: string;
    readonly userId: string;
    readonly sessionId: string;
    readonly requestId: string;
    readonly now: Date;
    readonly claim: Extract<
      Awaited<ReturnType<RecoveryRevealOperationRepository["claim"]>>,
      { disposition: "acquired" }
    >;
  }): Promise<CompleteRecoveryRevealOperationCommand>;
  failExpired(input: {
    readonly operationReference: string;
    readonly userId: string;
    readonly sessionId: string;
    readonly requestId: string;
    readonly failedAt: Date;
    readonly claim: Extract<
      Awaited<ReturnType<RecoveryRevealOperationRepository["claim"]>>,
      { disposition: "acquired" }
    >;
  }): Promise<FailExpiredRecoveryRevealOperationCommand>;
}

/** Builds every W05 command from validated server facts and fresh random references. */
export function createRecoveryRevealCommandFactory(ids: IdGenerator): RecoveryRevealCommandFactory {
  const factory: RecoveryRevealCommandFactory = {
    async create(input) {
      const reference = createOpaqueOperationReference();
      const ceremonySecret = createOpaqueOperationReference();
      return Object.freeze({
        operationReference: reference,
        command: Object.freeze({
          operationId: asRecoveryRevealOperationId(ids),
          operationReferenceDigest: digest(reference),
          userId: asUserId(input.userId),
          sessionId: asSessionId(input.sessionId),
          purpose: input.purpose,
          ceremonyId: asAuthCeremonyId(ids),
          ceremonySecretDigest: digest(ceremonySecret),
          createdAt: asIsoDateTime(input.now),
          expiresAt: asIsoDateTime(input.expiresAt),
          requestId: asRequestId(input.requestId),
        }),
      });
    },

    async status(input) {
      if (!OPERATION_REFERENCE_PATTERN.test(input.operationReference)) {
        throw new TypeError("Invalid recovery-reveal operation reference");
      }
      return Object.freeze({
        operationReferenceDigest: digest(input.operationReference),
        userId: asUserId(input.userId),
        sessionId: asSessionId(input.sessionId),
        observedAt: asIsoDateTime(input.now),
      });
    },

    async claim(input) {
      if (!OPERATION_REFERENCE_PATTERN.test(input.operationReference)) {
        throw new TypeError("Invalid recovery-reveal operation reference");
      }
      return Object.freeze({
        operationReferenceDigest: digest(input.operationReference),
        userId: asUserId(input.userId),
        sessionId: asSessionId(input.sessionId),
        claimedAt: asIsoDateTime(input.now),
        leaseExpiresAt: asIsoDateTime(input.leaseExpiresAt),
        requestId: asRequestId(input.requestId),
        expectedVersion: input.expectedVersion,
      });
    },

    async complete(input) {
      if (!OPERATION_REFERENCE_PATTERN.test(input.operationReference)) {
        throw new TypeError("Invalid recovery-reveal operation reference");
      }
      const userId = asUserId(input.userId);
      const sessionId = asSessionId(input.sessionId);
      const requestId = asRequestId(input.requestId);
      const occurredAt = asIsoDateTime(input.now);
      const auditEvent: AuditEvent = Object.freeze({
        id: ids.auditEventId(),
        occurredAt,
        requestId,
        actor: Object.freeze({ kind: "user" as const, userId, sessionId }),
        action:
          input.claim.purpose === "rotation"
            ? "auth.recovery_codes.rotate"
            : "auth.totp_enrolment.consume",
        target: Object.freeze({ type: "recovery_reveal_operation" }),
        outcome: "succeeded",
        securityEventKind:
          input.claim.purpose === "rotation" ? "recovery_codes_regenerated" : "mfa_enabled",
      });
      return Object.freeze({
        operationId: input.claim.operationId,
        operationReferenceDigest: digest(input.operationReference),
        userId,
        sessionId,
        purpose: input.claim.purpose,
        ceremonyId: input.claim.ceremonyId,
        completedAt: occurredAt,
        requestId,
        expectedVersion: input.claim.resultingVersion,
        auditEvent,
      });
    },

    async failExpired(input) {
      if (!OPERATION_REFERENCE_PATTERN.test(input.operationReference)) {
        throw new TypeError("Invalid recovery-reveal operation reference");
      }
      return Object.freeze({
        operationId: input.claim.operationId,
        operationReferenceDigest: digest(input.operationReference),
        userId: asUserId(input.userId),
        sessionId: asSessionId(input.sessionId),
        failedAt: asIsoDateTime(input.failedAt),
        requestId: asRequestId(input.requestId),
        expectedVersion: input.claim.resultingVersion,
      });
    },
  };
  return Object.freeze(factory);
}

export interface RecoveryRevealTransactionAdapter {
  consumeTotpEnrolment(
    transaction: RecoveryRevealDatabaseTransaction,
    context: RecoveryRevealMutationContext,
  ): Promise<readonly string[]>;
  rotateRecoveryCodes(
    transaction: RecoveryRevealDatabaseTransaction,
    context: RecoveryRevealMutationContext,
  ): Promise<readonly string[]>;
}

export interface TransactionBoundRecoveryRevealCoordinatorInput {
  readonly database: Database;
  readonly commands: RecoveryRevealCommandFactory;
  readonly mutations: RecoveryRevealTransactionAdapter;
}

function jsonSafeStatus(
  operation: RecoveryRevealOperationStatusDto,
): RecoveryRevealOperationStatusDto {
  return Object.freeze({
    status: operation.status,
    ...(operation.purpose === undefined ? {} : { purpose: operation.purpose }),
    ...(operation.expiresAt === undefined ? {} : { expiresAt: operation.expiresAt }),
    ...(operation.version === undefined ? {} : { version: operation.version }),
  });
}

/**
 * Binds W05's lifecycle repository to transaction-native auth mutations. Each
 * completion gets a fresh repository whose callback closure holds the codes
 * only until this request returns. The callback runs on W05's supplied Drizzle
 * transaction; a Better Auth auth.api implementation is non-conforming.
 */
export function createTransactionBoundRecoveryRevealCoordinator(
  input: TransactionBoundRecoveryRevealCoordinatorInput,
): AuthRecoveryRevealOperationCoordinator {
  function repositoryWithRequestCapture() {
    let recoveryCodes: readonly string[] | null = null;
    const capture = (codes: readonly string[]) => {
      if (!isSafeRecoveryCodeSet(codes)) throw new Error("Invalid transaction recovery-code set");
      recoveryCodes = Object.freeze([...codes]);
    };
    const repository = createRecoveryRevealOperationRepository(input.database, {
      async consumeTotpEnrolment(transaction, context) {
        capture(await input.mutations.consumeTotpEnrolment(transaction, context));
      },
      async rotateRecoveryCodes(transaction, context) {
        capture(await input.mutations.rotateRecoveryCodes(transaction, context));
      },
    });
    return Object.freeze({
      repository,
      readRecoveryCodes: () => recoveryCodes,
    });
  }

  async function getStatus(
    operationReference: string,
    userId: string,
    sessionId: string,
    now: Date,
  ) {
    const binding = repositoryWithRequestCapture();
    const query = await input.commands.status({
      operationReference,
      userId,
      sessionId,
      now,
    });
    return jsonSafeStatus(await binding.repository.getStatus(query));
  }

  const coordinator: AuthRecoveryRevealOperationCoordinator = {
    async create(commandInput) {
      const prepared = await input.commands.create(commandInput);
      const binding = repositoryWithRequestCapture();
      const created = await binding.repository.createWithCeremony(prepared.command);
      if (created.disposition === "binding_conflict") {
        return Object.freeze({ state: "unavailable" as const });
      }
      return Object.freeze({
        state: "created" as const,
        operationReference: prepared.operationReference,
        expiresAt: commandInput.expiresAt,
      });
    },

    async claimAndComplete(commandInput) {
      const binding = repositoryWithRequestCapture();
      const initial = await getStatus(
        commandInput.operationReference,
        commandInput.userId,
        commandInput.sessionId,
        commandInput.now,
      );
      if (
        initial.status !== "not_started" ||
        initial.version === undefined ||
        initial.purpose !== commandInput.purpose
      ) {
        return Object.freeze({ state: "status" as const, operation: initial });
      }
      const claimCommand = await input.commands.claim({
        operationReference: commandInput.operationReference,
        userId: commandInput.userId,
        sessionId: commandInput.sessionId,
        requestId: commandInput.requestId,
        now: commandInput.now,
        leaseExpiresAt: new Date(commandInput.now.getTime() + CLAIM_LEASE_MILLISECONDS),
        expectedVersion: initial.version,
      });
      const claim = await binding.repository.claim(claimCommand);
      if (claim.disposition !== "acquired" || claim.purpose !== commandInput.purpose) {
        return Object.freeze({
          state: "status" as const,
          operation: await getStatus(
            commandInput.operationReference,
            commandInput.userId,
            commandInput.sessionId,
            commandInput.now,
          ),
        });
      }
      const completeCommand = await input.commands.complete({
        operationReference: commandInput.operationReference,
        userId: commandInput.userId,
        sessionId: commandInput.sessionId,
        requestId: commandInput.requestId,
        now: commandInput.now,
        claim,
      });
      const completed = await binding.repository.complete(completeCommand);
      if (completed.disposition === "completed") {
        const recoveryCodes = binding.readRecoveryCodes();
        return recoveryCodes === null
          ? Object.freeze({ state: "unavailable" as const })
          : Object.freeze({ state: "revealed" as const, recoveryCodes });
      }
      if (completed.disposition === "lease_expired") {
        const failCommand = await input.commands.failExpired({
          operationReference: commandInput.operationReference,
          userId: commandInput.userId,
          sessionId: commandInput.sessionId,
          requestId: commandInput.requestId,
          failedAt: commandInput.now,
          claim,
        });
        await binding.repository.failExpiredPending(failCommand);
      }
      return Object.freeze({
        state: "status" as const,
        operation: await getStatus(
          commandInput.operationReference,
          commandInput.userId,
          commandInput.sessionId,
          commandInput.now,
        ),
      });
    },

    async getStatus(commandInput) {
      return getStatus(
        commandInput.operationReference,
        commandInput.userId,
        commandInput.sessionId,
        commandInput.now,
      );
    },
  };
  return Object.freeze(coordinator);
}
