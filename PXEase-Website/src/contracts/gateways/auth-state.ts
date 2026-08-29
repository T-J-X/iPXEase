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
import type { IsoDateTime, SessionId, UserId } from "../shared";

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
