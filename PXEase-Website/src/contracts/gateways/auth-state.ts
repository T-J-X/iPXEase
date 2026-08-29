// cspell:words enrollment

import type {
  AcceptTotpTimestepCommand,
  AuthAssuranceRecord,
  AuthCeremonyId,
  ConsumeEmailVerificationTokenCommand,
  ConsumePasskeyEnrollmentGrantCommand,
  ConsumePasswordResetCeremonyCommand,
  ExchangePasswordResetTokenCommand,
  RegisterEmailVerificationTokenCommand,
} from "../auth";
import type { AuditEvent } from "../audit";
import type { IsoDateTime, RequestId, SessionId, Sha256Digest, UserId, UUID } from "../shared";

export type SingleUseDisposition = "consumed" | "already_consumed" | "expired" | "not_found";

export interface PasswordResetExchangeResult {
  readonly disposition: SingleUseDisposition;
  readonly ceremonyId?: AuthCeremonyId;
  readonly userId?: UserId;
}

export interface AuthStateRepository {
  registerEmailVerificationToken(command: RegisterEmailVerificationTokenCommand): Promise<void>;
  consumeEmailVerificationToken(
    command: ConsumeEmailVerificationTokenCommand,
  ): Promise<SingleUseDisposition>;
  exchangePasswordResetToken(
    command: ExchangePasswordResetTokenCommand,
  ): Promise<PasswordResetExchangeResult>;
  consumePasswordResetCeremony(
    command: ConsumePasswordResetCeremonyCommand,
  ): Promise<SingleUseDisposition>;
  consumePasskeyEnrollmentGrant(
    command: ConsumePasskeyEnrollmentGrantCommand,
  ): Promise<SingleUseDisposition>;
  acceptTotpTimestep(command: AcceptTotpTimestepCommand): Promise<"accepted" | "replayed">;
  getSessionAssurance(sessionId: SessionId): Promise<AuthAssuranceRecord | undefined>;
  upsertSessionAssurance(record: AuthAssuranceRecord, expectedVersion?: bigint): Promise<boolean>;
  revokeSessionAssurance(sessionId: SessionId, revokedAt: IsoDateTime): Promise<void>;
}

export const RECOVERY_REVEAL_PURPOSES = ["totp_enrolment", "rotation"] as const;
export type RecoveryRevealPurpose = (typeof RECOVERY_REVEAL_PURPOSES)[number];

export const RECOVERY_REVEAL_STATES = ["not_started", "pending", "completed", "failed"] as const;
export type RecoveryRevealState = (typeof RECOVERY_REVEAL_STATES)[number];
export type RecoveryRevealOperationId = UUID & { readonly __recoveryRevealOperationId: true };

/** Pending work must complete quickly; pending operations are never reclaimed. */
export const RECOVERY_REVEAL_LEASE_MAX_SECONDS = 30 as const;

export interface CreateRecoveryRevealOperationCommand {
  readonly operationId: RecoveryRevealOperationId;
  readonly operationReferenceDigest: Sha256Digest;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly purpose: RecoveryRevealPurpose;
  readonly ceremonyId: AuthCeremonyId;
  readonly ceremonySecretDigest: Sha256Digest;
  readonly createdAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
  readonly requestId: RequestId;
}

export type CreateRecoveryRevealOperationResult =
  | Readonly<{ disposition: "created"; operationId: RecoveryRevealOperationId; version: bigint }>
  | Readonly<{
      disposition: "duplicate";
      operationId: RecoveryRevealOperationId;
      version: bigint;
    }>
  | Readonly<{ disposition: "binding_conflict" }>;

export interface ClaimRecoveryRevealOperationCommand {
  readonly operationReferenceDigest: Sha256Digest;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly claimedAt: IsoDateTime;
  readonly leaseExpiresAt: IsoDateTime;
  readonly requestId: RequestId;
  readonly expectedVersion: bigint;
}

export type ClaimRecoveryRevealOperationResult =
  | Readonly<{
      disposition: "acquired";
      operationId: RecoveryRevealOperationId;
      purpose: RecoveryRevealPurpose;
      ceremonyId: AuthCeremonyId;
      resultingVersion: bigint;
    }>
  | Readonly<{
      disposition: "busy" | "expired" | "failed" | "not_found" | "version_conflict";
    }>;

export interface CompleteRecoveryRevealOperationCommand {
  readonly operationId: RecoveryRevealOperationId;
  readonly operationReferenceDigest: Sha256Digest;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly purpose: RecoveryRevealPurpose;
  readonly ceremonyId: AuthCeremonyId;
  readonly completedAt: IsoDateTime;
  readonly requestId: RequestId;
  readonly expectedVersion: bigint;
  readonly auditEvent: AuditEvent;
}

export type CompleteRecoveryRevealOperationResult =
  | Readonly<{ disposition: "completed"; resultingVersion: bigint }>
  | Readonly<{
      disposition: "not_found" | "version_conflict" | "lease_expired" | "state_conflict";
    }>;

export interface GetRecoveryRevealOperationStatusQuery {
  readonly operationReferenceDigest: Sha256Digest;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly observedAt: IsoDateTime;
}

export type RecoveryRevealPublicStatus =
  "not_started" | "pending" | "completed_secret_lost" | "failed" | "expired" | "not_found";

export interface RecoveryRevealOperationStatusDto {
  readonly status: RecoveryRevealPublicStatus;
  readonly purpose?: RecoveryRevealPurpose;
  readonly expiresAt?: IsoDateTime;
  readonly version?: bigint;
}

export interface FailExpiredRecoveryRevealOperationCommand {
  readonly operationId: RecoveryRevealOperationId;
  readonly operationReferenceDigest: Sha256Digest;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly failedAt: IsoDateTime;
  readonly requestId: RequestId;
  readonly expectedVersion: bigint;
}

/**
 * Completion must invoke the configured transaction-bound mutation adapter and
 * persist completed state plus audit in that same transaction. Implementations
 * backed by an independent Better Auth API transaction are non-conforming.
 */
export interface RecoveryRevealOperationRepository {
  createWithCeremony(
    command: CreateRecoveryRevealOperationCommand,
  ): Promise<CreateRecoveryRevealOperationResult>;
  claim(command: ClaimRecoveryRevealOperationCommand): Promise<ClaimRecoveryRevealOperationResult>;
  complete(
    command: CompleteRecoveryRevealOperationCommand,
  ): Promise<CompleteRecoveryRevealOperationResult>;
  getStatus(
    query: GetRecoveryRevealOperationStatusQuery,
  ): Promise<RecoveryRevealOperationStatusDto>;
  failExpiredPending(command: FailExpiredRecoveryRevealOperationCommand): Promise<boolean>;
}
