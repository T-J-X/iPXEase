import type { OrganisationRole } from "./organisations";
// cspell:words enrollment

import type {
  IsoDateTime,
  OrganizationId,
  RequestId,
  SessionId,
  Sha256Digest,
  UserId,
  UUID,
} from "./shared";
import type { ActionResult } from "./problem";

export const AUTH_ASSURANCE_LEVELS = ["aal1", "aal2", "phishing_resistant"] as const;
export type AuthAssuranceLevel = (typeof AUTH_ASSURANCE_LEVELS)[number];

export const AUTH_METHODS = ["password", "totp", "passkey", "recovery_code"] as const;
export type AuthMethod = (typeof AUTH_METHODS)[number];

export interface AuthAssurance {
  readonly level: AuthAssuranceLevel;
  readonly methods: readonly AuthMethod[];
  readonly authenticatedAt: IsoDateTime;
  readonly lastStepUpAt?: IsoDateTime;
  readonly freshUntil: IsoDateTime;
}

export interface AnonymousPrincipal {
  readonly kind: "anonymous";
  readonly requestId: RequestId;
}

export interface AuthenticatedPrincipal {
  readonly kind: "authenticated";
  readonly requestId: RequestId;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly emailVerified: boolean;
  readonly activeOrganisation?: Readonly<{
    id: OrganizationId;
    role: OrganisationRole;
  }>;
  readonly assurance: AuthAssurance;
}

export type CurrentPrincipal = AnonymousPrincipal | AuthenticatedPrincipal;

export interface PrincipalScopedQuery {
  readonly principal: AuthenticatedPrincipal;
}

export const STEP_UP_REASONS = [
  "licence_reveal",
  "device_deactivation",
  "email_change",
  "password_change",
  "session_revocation",
  "organisation_administration",
  "organisation_ownership_transfer",
  "billing_change",
] as const;
export type StepUpReason = (typeof STEP_UP_REASONS)[number];

export interface FreshAuthRequirement {
  readonly reason: StepUpReason;
  readonly minimumAssurance: AuthAssuranceLevel;
  readonly maxAgeSeconds: number;
  readonly requiresMfa: boolean;
}

/** Server-issued proof reference. It is not a bearer secret and is never client authority. */
export interface FreshAuthContext {
  readonly verificationId: string;
  readonly verifiedAt: IsoDateTime;
  readonly validUntil: IsoDateTime;
  readonly assurance: AuthAssuranceLevel;
  readonly methods: readonly AuthMethod[];
}

export interface StepUpChallengeDto {
  readonly challengeId: string;
  readonly reason: StepUpReason;
  readonly allowedMethods: readonly Exclude<AuthMethod, "recovery_code">[];
  readonly minimumAssurance: AuthAssuranceLevel;
  readonly expiresAt: IsoDateTime;
  readonly enrolmentRequired: boolean;
}

export interface SessionSummaryDto {
  readonly id: SessionId;
  readonly createdAt: IsoDateTime;
  readonly lastSeenAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
  readonly deviceLabel: string;
  readonly approximateLocation?: string;
  readonly isCurrent: boolean;
  readonly assurance: AuthAssuranceLevel;
}

export interface SecuritySummaryDto {
  readonly emailVerified: boolean;
  readonly passwordConfigured: boolean;
  readonly mfaEnabled: boolean;
  readonly passkeyCount: number;
  readonly recoveryCodesRemaining?: number;
  readonly currentAssurance: AuthAssuranceLevel;
  readonly sessions: readonly SessionSummaryDto[];
  readonly lastSensitiveChangeAt?: IsoDateTime;
}

export interface GetSecuritySummaryQuery extends PrincipalScopedQuery {}
export interface ListSessionsQuery extends PrincipalScopedQuery {}

export interface RevokeSessionCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly sessionId: SessionId;
  readonly freshAuth?: FreshAuthContext;
}

export type RevokeSessionResult = ActionResult<{
  readonly revokedSessionId: SessionId;
  readonly revokedAt: IsoDateTime;
}>;

export interface RevokeOtherSessionsCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly freshAuth: FreshAuthContext;
}

export type RevokeOtherSessionsResult = ActionResult<{
  readonly revokedCount: number;
  readonly revokedAt: IsoDateTime;
}>;

export const AUTH_SECURITY_EVENT_KINDS = [
  "sign_in_succeeded",
  "sign_in_failed",
  "step_up_succeeded",
  "step_up_failed",
  "password_changed",
  "email_changed",
  "passkey_added",
  "passkey_removed",
  "mfa_enabled",
  "mfa_disabled",
  "recovery_codes_regenerated",
  "recovery_code_used",
  "sessions_revoked",
] as const;
export type AuthSecurityEventKind = (typeof AUTH_SECURITY_EVENT_KINDS)[number];

export type AuthCeremonyId = UUID & { readonly __authCeremonyId: true };

export const AUTH_CEREMONY_PURPOSES = [
  "password_reset",
  "passkey_enrollment",
  "email_change",
  "fresh_auth",
] as const;
export type AuthCeremonyPurpose = (typeof AUTH_CEREMONY_PURPOSES)[number];

export interface RegisterEmailVerificationTokenCommand {
  readonly userId: UserId;
  readonly tokenDigest: Sha256Digest;
  readonly emailDigest: Sha256Digest;
  readonly expiresAt: IsoDateTime;
  readonly registeredAt: IsoDateTime;
}

export interface ConsumeEmailVerificationTokenCommand {
  readonly tokenDigest: Sha256Digest;
  readonly emailDigest: Sha256Digest;
  readonly consumedAt: IsoDateTime;
  readonly requestId: RequestId;
}

export interface ExchangePasswordResetTokenCommand {
  readonly resetTokenDigest: Sha256Digest;
  readonly ceremonySecretDigest: Sha256Digest;
  readonly exchangedAt: IsoDateTime;
  readonly ceremonyExpiresAt: IsoDateTime;
  readonly requestId: RequestId;
}

export interface ConsumePasswordResetCeremonyCommand {
  readonly ceremonyId: AuthCeremonyId;
  readonly ceremonySecretDigest: Sha256Digest;
  readonly consumedAt: IsoDateTime;
  readonly requestId: RequestId;
}

export interface ConsumePasskeyEnrollmentGrantCommand {
  readonly ceremonyId: AuthCeremonyId;
  readonly ceremonySecretDigest: Sha256Digest;
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly consumedAt: IsoDateTime;
  readonly requestId: RequestId;
}

export interface AcceptTotpTimestepCommand {
  readonly userId: UserId;
  readonly sessionId: SessionId;
  readonly timestep: bigint;
  readonly acceptedAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
  readonly requestId: RequestId;
}

export interface AuthAssuranceRecord {
  readonly sessionId: SessionId;
  readonly userId: UserId;
  readonly level: AuthAssuranceLevel;
  readonly methods: readonly AuthMethod[];
  readonly authenticatedAt: IsoDateTime;
  readonly lastStepUpAt?: IsoDateTime;
  readonly freshUntil: IsoDateTime;
  readonly version: bigint;
}
