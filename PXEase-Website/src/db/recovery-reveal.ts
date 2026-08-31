import "server-only";

// cspell:words hashtextextended xact

import { and, eq, or, sql } from "drizzle-orm";
import type { AuditEvent } from "../contracts/audit";
import type { AuthCeremonyId } from "../contracts/auth";
import type {
  ClaimRecoveryRevealOperationCommand,
  ClaimRecoveryRevealOperationResult,
  CompleteRecoveryRevealOperationCommand,
  CompleteRecoveryRevealOperationResult,
  CreateRecoveryRevealOperationCommand,
  CreateRecoveryRevealOperationResult,
  FailExpiredRecoveryRevealOperationCommand,
  GetRecoveryRevealOperationStatusQuery,
  RecoveryRevealOperationRepository,
  RecoveryRevealOperationId,
  RecoveryRevealOperationStatusDto,
  RecoveryRevealPurpose,
} from "../contracts/gateways/auth-state";
import { RECOVERY_REVEAL_LEASE_MAX_SECONDS } from "../contracts/gateways/auth-state";
import type { IsoDateTime, RequestId, SessionId, UserId } from "../contracts/shared";
import type { Database } from "./client";
import { authCeremonies, authRecoveryRevealOperations } from "./schema/auth-security";
import { auditEvents } from "./schema/operations";

export type RecoveryRevealDatabaseTransaction = Parameters<
  Parameters<Database["transaction"]>[0]
>[0];

export interface RecoveryRevealMutationContext {
  readonly operationId: RecoveryRevealOperationId;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly ceremonyId: AuthCeremonyId;
  readonly requestId: RequestId;
  readonly completedAt: IsoDateTime;
}

/**
 * W13 supplies these mutations over the received Drizzle transaction. Calling
 * Better Auth through an independent auth.api transaction is non-conforming.
 * Any one-time secret remains request-local to that adapter and is never
 * returned to or persisted by W05.
 */
export interface RecoveryRevealTransactionMutations {
  consumeTotpEnrolment(
    transaction: RecoveryRevealDatabaseTransaction,
    context: RecoveryRevealMutationContext,
  ): Promise<void>;
  rotateRecoveryCodes(
    transaction: RecoveryRevealDatabaseTransaction,
    context: RecoveryRevealMutationContext,
  ): Promise<void>;
}

function validDate(value: string, label: string): Date {
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) throw new TypeError(`${label} must be a valid date-time`);
  return date;
}

function asIsoDateTime(value: Date): IsoDateTime {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Date#toISOString branding boundary
  return value.toISOString() as IsoDateTime;
}

function asRecoveryRevealOperationId(value: string): RecoveryRevealOperationId {
  // PostgreSQL UUID columns are validated by the database driver and schema.
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- database UUID branding boundary
  return value as RecoveryRevealOperationId;
}

function asAuthCeremonyId(value: string): AuthCeremonyId {
  // PostgreSQL UUID columns are validated by the database driver and schema.
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- database UUID branding boundary
  return value as AuthCeremonyId;
}

function assertDigest(value: string, label: string): void {
  if (!/^[0-9a-f]{64}$/u.test(value)) throw new TypeError(`${label} must be a SHA-256 digest`);
}

async function persistAudit(
  transaction: RecoveryRevealDatabaseTransaction,
  event: AuditEvent,
): Promise<void> {
  await transaction.insert(auditEvents).values({
    id: event.id,
    occurredAt: new Date(event.occurredAt),
    requestId: event.requestId,
    actorKind: event.actor.kind,
    actorUserId: event.actor.kind === "user" ? event.actor.userId : null,
    actorSessionId: event.actor.kind === "user" ? (event.actor.sessionId ?? null) : null,
    actorOrganizationId:
      event.actor.kind === "user" ? (event.actor.activeOrganizationId ?? null) : null,
    actorComponent:
      event.actor.kind === "system"
        ? event.actor.component
        : event.actor.kind === "provider"
          ? event.actor.provider
          : null,
    action: event.action,
    targetType: event.target.type,
    targetOpaqueId: event.target.opaqueId ?? null,
    outcome: event.outcome,
    reasonCode: event.reasonCode ?? null,
    securityEventKind: event.securityEventKind ?? null,
    context: event.context ?? {},
  });
}

function sameBinding(
  row: Readonly<{
    operationReferenceDigest: string;
    ceremonySecretDigest: string;
    userId: string;
    sessionId: string;
    purpose: string;
    ceremonyId: string;
  }>,
  command: CreateRecoveryRevealOperationCommand,
): boolean {
  return (
    row.operationReferenceDigest === command.operationReferenceDigest &&
    row.ceremonySecretDigest === command.ceremonySecretDigest &&
    row.userId === command.userId &&
    row.sessionId === command.sessionId &&
    row.purpose === command.purpose &&
    row.ceremonyId === command.ceremonyId
  );
}

async function lockCreateIdentity(
  transaction: RecoveryRevealDatabaseTransaction,
  command: CreateRecoveryRevealOperationCommand,
): Promise<void> {
  const identities = [
    `recovery-reveal-ceremony:${command.ceremonyId}`,
    `recovery-reveal-operation:${command.operationReferenceDigest}`,
  ].toSorted();
  for (const identity of identities) {
    // oxlint-disable-next-line no-await-in-loop -- one transaction connection must lock in order
    await transaction.execute(sql`select pg_advisory_xact_lock(hashtextextended(${identity}, 0))`);
  }
}

function mutationContext(
  command: CompleteRecoveryRevealOperationCommand,
): RecoveryRevealMutationContext {
  return {
    operationId: command.operationId,
    userId: command.userId,
    sessionId: command.sessionId,
    ceremonyId: command.ceremonyId,
    requestId: command.requestId,
    completedAt: command.completedAt,
  };
}

/** Secret-free recovery reveal lifecycle with one transaction-bound completion mutation. */
export function createRecoveryRevealOperationRepository(
  database: Database,
  mutations: RecoveryRevealTransactionMutations,
): RecoveryRevealOperationRepository {
  return Object.freeze({
    async createWithCeremony(
      command: CreateRecoveryRevealOperationCommand,
    ): Promise<CreateRecoveryRevealOperationResult> {
      assertDigest(command.operationReferenceDigest, "Operation reference");
      assertDigest(command.ceremonySecretDigest, "Ceremony secret");
      const createdAt = validDate(command.createdAt, "createdAt");
      const expiresAt = validDate(command.expiresAt, "expiresAt");
      if (expiresAt <= createdAt) throw new RangeError("expiresAt must be after createdAt");

      return database.transaction(async (transaction) => {
        await lockCreateIdentity(transaction, command);
        const existingRows = await transaction
          .select({
            id: authRecoveryRevealOperations.id,
            operationReferenceDigest: authRecoveryRevealOperations.operationReferenceDigest,
            ceremonySecretDigest: authCeremonies.secretDigest,
            userId: authRecoveryRevealOperations.userId,
            sessionId: authRecoveryRevealOperations.sessionId,
            purpose: authRecoveryRevealOperations.purpose,
            ceremonyId: authRecoveryRevealOperations.ceremonyId,
            version: authRecoveryRevealOperations.version,
          })
          .from(authRecoveryRevealOperations)
          .innerJoin(authCeremonies, eq(authCeremonies.id, authRecoveryRevealOperations.ceremonyId))
          .where(
            or(
              eq(
                authRecoveryRevealOperations.operationReferenceDigest,
                command.operationReferenceDigest,
              ),
              eq(authRecoveryRevealOperations.ceremonyId, command.ceremonyId),
            ),
          )
          .for("update");
        const existing = existingRows[0];
        if (existing) {
          return sameBinding(existing, command)
            ? {
                disposition: "duplicate",
                operationId: asRecoveryRevealOperationId(existing.id),
                version: existing.version,
              }
            : { disposition: "binding_conflict" };
        }

        await transaction.insert(authCeremonies).values({
          id: command.ceremonyId,
          purpose: "recovery_reveal",
          state: "pending",
          userId: command.userId,
          sessionId: command.sessionId,
          secretDigest: command.ceremonySecretDigest,
          createdAt,
          expiresAt,
        });
        await transaction.insert(authRecoveryRevealOperations).values({
          id: command.operationId,
          operationReferenceDigest: command.operationReferenceDigest,
          userId: command.userId,
          sessionId: command.sessionId,
          purpose: command.purpose,
          ceremonyId: command.ceremonyId,
          state: "not_started",
          expiresAt,
          createdAt,
          updatedAt: createdAt,
        });
        return { disposition: "created", operationId: command.operationId, version: 0n };
      });
    },

    async claim(
      command: ClaimRecoveryRevealOperationCommand,
    ): Promise<ClaimRecoveryRevealOperationResult> {
      assertDigest(command.operationReferenceDigest, "Operation reference");
      const claimedAt = validDate(command.claimedAt, "claimedAt");
      const leaseExpiresAt = validDate(command.leaseExpiresAt, "leaseExpiresAt");
      const maximumLease = new Date(
        claimedAt.getTime() + RECOVERY_REVEAL_LEASE_MAX_SECONDS * 1_000,
      );
      if (leaseExpiresAt <= claimedAt || leaseExpiresAt > maximumLease) {
        throw new RangeError(
          `Recovery reveal lease must be positive and no more than ${RECOVERY_REVEAL_LEASE_MAX_SECONDS} seconds`,
        );
      }

      return database.transaction(async (transaction) => {
        const rows = await transaction
          .select()
          .from(authRecoveryRevealOperations)
          .where(
            and(
              eq(
                authRecoveryRevealOperations.operationReferenceDigest,
                command.operationReferenceDigest,
              ),
              eq(authRecoveryRevealOperations.userId, command.userId),
              eq(authRecoveryRevealOperations.sessionId, command.sessionId),
            ),
          )
          .for("update");
        const operation = rows[0];
        if (!operation) return { disposition: "not_found" };
        if (operation.version !== command.expectedVersion)
          return { disposition: "version_conflict" };
        if (operation.expiresAt <= claimedAt) return { disposition: "expired" };
        if (operation.state === "failed") return { disposition: "failed" };
        if (operation.state !== "not_started") return { disposition: "busy" };
        if (leaseExpiresAt > operation.expiresAt) return { disposition: "expired" };

        const updated = await transaction
          .update(authRecoveryRevealOperations)
          .set({
            state: "pending",
            startedAt: claimedAt,
            leaseExpiresAt,
            startedRequestId: command.requestId,
            version: sql`${authRecoveryRevealOperations.version} + 1`,
            updatedAt: claimedAt,
          })
          .where(
            and(
              eq(authRecoveryRevealOperations.id, operation.id),
              eq(authRecoveryRevealOperations.state, "not_started"),
              eq(authRecoveryRevealOperations.version, command.expectedVersion),
            ),
          )
          .returning({ version: authRecoveryRevealOperations.version });
        if (!updated[0]) return { disposition: "version_conflict" };
        return {
          disposition: "acquired",
          operationId: asRecoveryRevealOperationId(operation.id),
          purpose: operation.purpose,
          ceremonyId: asAuthCeremonyId(operation.ceremonyId),
          resultingVersion: updated[0].version,
        };
      });
    },

    async complete(
      command: CompleteRecoveryRevealOperationCommand,
    ): Promise<CompleteRecoveryRevealOperationResult> {
      assertDigest(command.operationReferenceDigest, "Operation reference");
      const completedAt = validDate(command.completedAt, "completedAt");
      return database.transaction(async (transaction) => {
        const rows = await transaction
          .select()
          .from(authRecoveryRevealOperations)
          .where(
            and(
              eq(authRecoveryRevealOperations.id, command.operationId),
              eq(
                authRecoveryRevealOperations.operationReferenceDigest,
                command.operationReferenceDigest,
              ),
              eq(authRecoveryRevealOperations.userId, command.userId),
              eq(authRecoveryRevealOperations.sessionId, command.sessionId),
              eq(authRecoveryRevealOperations.purpose, command.purpose),
              eq(authRecoveryRevealOperations.ceremonyId, command.ceremonyId),
            ),
          )
          .for("update");
        const operation = rows[0];
        if (!operation) return { disposition: "not_found" };
        if (operation.version !== command.expectedVersion)
          return { disposition: "version_conflict" };
        if (operation.state !== "pending" || !operation.leaseExpiresAt) {
          return { disposition: "state_conflict" };
        }
        if (operation.leaseExpiresAt <= completedAt) return { disposition: "lease_expired" };

        const ceremonyRows = await transaction
          .select({ id: authCeremonies.id })
          .from(authCeremonies)
          .where(
            and(
              eq(authCeremonies.id, command.ceremonyId),
              eq(authCeremonies.userId, command.userId),
              eq(authCeremonies.sessionId, command.sessionId),
              eq(authCeremonies.purpose, "recovery_reveal"),
              eq(authCeremonies.state, "pending"),
            ),
          )
          .for("update");
        if (!ceremonyRows[0]) return { disposition: "state_conflict" };

        const updated = await transaction
          .update(authRecoveryRevealOperations)
          .set({
            state: "completed",
            leaseExpiresAt: null,
            completedAt,
            completedRequestId: command.requestId,
            version: sql`${authRecoveryRevealOperations.version} + 1`,
            updatedAt: completedAt,
          })
          .where(
            and(
              eq(authRecoveryRevealOperations.id, operation.id),
              eq(authRecoveryRevealOperations.state, "pending"),
              eq(authRecoveryRevealOperations.version, command.expectedVersion),
            ),
          )
          .returning({ version: authRecoveryRevealOperations.version });
        if (!updated[0]) throw new Error("Recovery reveal completion CAS failed under row lock");

        const context = mutationContext(command);
        if (command.purpose === "totp_enrolment") {
          await mutations.consumeTotpEnrolment(transaction, context);
        } else {
          await mutations.rotateRecoveryCodes(transaction, context);
        }
        const consumedCeremony = await transaction
          .update(authCeremonies)
          .set({
            state: "consumed",
            consumedAt: completedAt,
            consumedRequestId: command.requestId,
            version: sql`${authCeremonies.version} + 1`,
          })
          .where(
            and(eq(authCeremonies.id, command.ceremonyId), eq(authCeremonies.state, "pending")),
          )
          .returning({ id: authCeremonies.id });
        if (!consumedCeremony[0]) {
          throw new Error("Recovery reveal ceremony CAS failed under row lock");
        }
        await persistAudit(transaction, command.auditEvent);
        return { disposition: "completed", resultingVersion: updated[0].version };
      });
    },

    async getStatus(
      query: GetRecoveryRevealOperationStatusQuery,
    ): Promise<RecoveryRevealOperationStatusDto> {
      assertDigest(query.operationReferenceDigest, "Operation reference");
      const observedAt = validDate(query.observedAt, "observedAt");
      const rows = await database
        .select({
          state: authRecoveryRevealOperations.state,
          purpose: authRecoveryRevealOperations.purpose,
          expiresAt: authRecoveryRevealOperations.expiresAt,
          version: authRecoveryRevealOperations.version,
        })
        .from(authRecoveryRevealOperations)
        .where(
          and(
            eq(
              authRecoveryRevealOperations.operationReferenceDigest,
              query.operationReferenceDigest,
            ),
            eq(authRecoveryRevealOperations.userId, query.userId),
            eq(authRecoveryRevealOperations.sessionId, query.sessionId),
          ),
        )
        .limit(1);
      const row = rows[0];
      if (!row) return { status: "not_found" };
      const status =
        row.state === "completed"
          ? "completed_secret_lost"
          : row.state === "failed"
            ? "failed"
            : row.expiresAt <= observedAt
              ? "expired"
              : row.state;
      return {
        status,
        purpose: row.purpose,
        expiresAt: asIsoDateTime(row.expiresAt),
        version: row.version,
      };
    },

    async failExpiredPending(command: FailExpiredRecoveryRevealOperationCommand): Promise<boolean> {
      assertDigest(command.operationReferenceDigest, "Operation reference");
      const failedAt = validDate(command.failedAt, "failedAt");
      return database.transaction(async (transaction) => {
        const rows = await transaction
          .select({
            id: authRecoveryRevealOperations.id,
            state: authRecoveryRevealOperations.state,
            leaseExpiresAt: authRecoveryRevealOperations.leaseExpiresAt,
            version: authRecoveryRevealOperations.version,
          })
          .from(authRecoveryRevealOperations)
          .where(
            and(
              eq(authRecoveryRevealOperations.id, command.operationId),
              eq(
                authRecoveryRevealOperations.operationReferenceDigest,
                command.operationReferenceDigest,
              ),
              eq(authRecoveryRevealOperations.userId, command.userId),
              eq(authRecoveryRevealOperations.sessionId, command.sessionId),
            ),
          )
          .for("update");
        const operation = rows[0];
        if (
          !operation ||
          operation.state !== "pending" ||
          operation.version !== command.expectedVersion ||
          !operation.leaseExpiresAt ||
          operation.leaseExpiresAt > failedAt
        ) {
          return false;
        }
        const updated = await transaction
          .update(authRecoveryRevealOperations)
          .set({
            state: "failed",
            leaseExpiresAt: null,
            failedAt,
            failedRequestId: command.requestId,
            version: sql`${authRecoveryRevealOperations.version} + 1`,
            updatedAt: failedAt,
          })
          .where(
            and(
              eq(authRecoveryRevealOperations.id, operation.id),
              eq(authRecoveryRevealOperations.state, "pending"),
              eq(authRecoveryRevealOperations.version, command.expectedVersion),
            ),
          )
          .returning({ id: authRecoveryRevealOperations.id });
        return Boolean(updated[0]);
      });
    },
  });
}

export type { RecoveryRevealPurpose };
