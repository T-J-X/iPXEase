// cspell:words Enrollment Enrollments Pseudonymizer pseudonymised
import type {
  EmailIntent,
  EmailIntentKind,
  EmailPresentationByKind,
  PurposeBoundActionReference,
} from "@/contracts/email";
import type { AuthAssurance, FreshAuthContext, StepUpReason } from "@/contracts/auth";
import type {
  RecoveryRevealOperationStatusDto,
  RecoveryRevealPurpose,
} from "@/contracts/gateways/auth-state";
import type { OrganisationRole } from "@/contracts/organisations";
import type { EnqueueEmailIntent } from "@/features/email/public/enqueue-email-intent";
import type { AuthenticationAssurance } from "@/lib/security/fresh-auth";
import type {
  AtomicRateLimitStore,
  BetterAuthAtomicRateLimitStorage,
  OpaqueRateLimitSubject,
} from "@/lib/security/rate-limit";
import type { SecurityAuditSink } from "@/lib/security/audit";
import type { CsrfEvidence } from "@/lib/security/origin";
import type { BetterAuthOptions } from "better-auth";

import type {
  EmailVerificationStateDto,
  PasskeySummaryDto,
  PasswordResetStateDto,
  ProfileDto,
  SecondFactorChallengeDto,
  SecuritySummaryDto,
  SessionSummaryDto,
  TrustedRequestNetworkAddress,
} from "../public/models";

export type BetterAuthDatabase = NonNullable<BetterAuthOptions["database"]>;

export interface AuthTransportContext {
  readonly requestId: string;
  readonly method: string;
  readonly headers: Headers;
  readonly csrf: CsrfEvidence;
  readonly now: Date;
  readonly networkSubject: OpaqueRateLimitSubject;
  /** Validated per request by the trusted platform adapter; never a raw public header. */
  readonly trustedNetworkAddress: TrustedRequestNetworkAddress | null;
  /**
   * HMAC of the presented auth/ceremony cookie, without trusting its identity.
   * A Better Auth `two_factor` cookie is selected ahead of an account session
   * and pseudonymised through `AuthSubjectPseudonymizer.forResource`, matching
   * the subject bound when password sign-in creates the challenge.
   */
  readonly credentialSubject: OpaqueRateLimitSubject;
}

export interface AuthTransportContextProvider {
  /** Reads transport evidence only. It must not acquire a session. */
  read(request?: Request): Promise<AuthTransportContext>;
}

export type AuthCsrfPurpose =
  | "licence_reveal"
  | "recovery_codes_reveal:totp_enrolment"
  | "recovery_codes_reveal:rotation"
  | "recovery_codes_reveal:status";

export interface AuthCsrfTokenManager {
  issue(input: {
    readonly purpose: AuthCsrfPurpose;
    readonly credentialSubject: OpaqueRateLimitSubject;
    readonly now: Date;
  }): Promise<
    Readonly<{
      token: string;
      expiresAt: Date;
      setCookie: string;
    }>
  >;
  verify(input: {
    readonly purpose: AuthCsrfPurpose;
    readonly credentialSubject: OpaqueRateLimitSubject;
    readonly request: Request;
    readonly now: Date;
  }): Promise<CsrfEvidence>;
}

export interface AuthSubjectPseudonymizer {
  forAccount(email: string): Promise<OpaqueRateLimitSubject>;
  forPrincipal(userId: string): Promise<OpaqueRateLimitSubject>;
  forResource(value: string): Promise<OpaqueRateLimitSubject>;
}

export type AuthEnumerationOperation =
  "register" | "login" | "password_reset_request" | "verification_request";

/**
 * Pads account-sensitive identity lookups to a reviewed minimum duration.
 * Implementations use a monotonic clock and must not key timing by outcome.
 */
export interface AuthEnumerationTimingPolicy {
  start(): number;
  complete(input: {
    readonly operation: AuthEnumerationOperation;
    readonly startedAt: number;
  }): Promise<void>;
}

export interface AuthRuntimePrincipal {
  readonly userId: string;
  readonly sessionId: string;
  readonly email: string;
  readonly emailVerified: boolean;
  readonly displayName: string;
  readonly activeOrganisationId: string | null;
  /** Freshly loaded membership role, never a client/session role claim. */
  readonly role: OrganisationRole | null;
  readonly assurance: AuthenticationAssurance;
  /** Canonical W05 assurance loaded from the same authoritative session row. */
  readonly canonicalAssurance: AuthAssurance;
}

export type PrincipalResolution =
  | Readonly<{ state: "authenticated"; principal: AuthRuntimePrincipal }>
  | Readonly<{ state: "anonymous" }>
  | Readonly<{ state: "expired" }>;

export interface AuthPrincipalResolver {
  /** Must query authoritative session state on every invocation. */
  resolve(headers: Headers): Promise<PrincipalResolution>;
}

export type AuthGatewayFailure =
  | "invalid_credentials"
  | "invalid_or_expired"
  | "verification_required"
  | "second_factor_required"
  | "password_rejected"
  | "already_exists"
  | "not_found_or_forbidden"
  | "conflict"
  | "rate_limited"
  | "dependency_unavailable"
  | "internal";

export type AuthGatewayResult<Value> =
  | Readonly<{
      ok: true;
      value: Value;
      /** Set-Cookie values only; reviewed before they reach Next's cookie jar. */
      setCookies: readonly string[];
    }>
  | Readonly<{ ok: false; failure: AuthGatewayFailure }>;

export interface PasswordRegistrationInput {
  readonly name: string;
  readonly email: string;
  readonly password: string;
  readonly returnPath: string;
  readonly headers: Headers;
}

export interface AuthIdentityGateway {
  registerWithPassword(input: PasswordRegistrationInput): Promise<
    AuthGatewayResult<{
      readonly userId: string;
      readonly email: string;
    }>
  >;
  signInWithPassword(input: {
    readonly email: string;
    readonly password: string;
    readonly headers: Headers;
  }): Promise<
    AuthGatewayResult<
      | Readonly<{
          userId: string;
          sessionId: string;
          secondFactorRequired: false;
        }>
      | Readonly<{
          userId: null;
          sessionId: null;
          secondFactorRequired: true;
        }>
    >
  >;
  requestVerificationEmail(input: {
    readonly email: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly accepted: true }>>;
  requestPasswordReset(input: {
    readonly email: string;
    readonly returnPath: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly accepted: true }>>;
  verifyEmailToken(input: {
    readonly token: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly verified: true }>>;
  resetPassword(input: {
    readonly token: string;
    readonly password: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly completed: true }>>;
  changePassword(input: {
    readonly currentPassword: string;
    readonly newPassword: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly changed: true }>>;
  requestEmailChange(input: {
    readonly newEmail: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly maskedNewEmail: string }>>;
  signOut(input: {
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly signedOut: true }>>;

  verifyTotp(input: {
    readonly code: string;
    readonly headers: Headers;
    readonly trustDevice: false;
    readonly now: Date;
  }): Promise<
    AuthGatewayResult<{
      readonly userId: string;
      readonly sessionId: string | null;
      /** Exact counter matched by the server-side ±1 verification window. */
      readonly acceptedTimeStep: number;
    }>
  >;
  verifyRecoveryCode(input: {
    readonly code: string;
    readonly headers: Headers;
    readonly trustDevice: false;
  }): Promise<
    AuthGatewayResult<{
      readonly userId: string;
      readonly sessionId: string | null;
    }>
  >;
  beginTotpEnrollment(input: { readonly password?: string; readonly headers: Headers }): Promise<
    AuthGatewayResult<{
      readonly provisioningUri: string;
      readonly recoveryCodes: readonly string[];
    }>
  >;
  disableTotp(input: {
    readonly password?: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly disabled: true }>>;
  regenerateRecoveryCodes(input: {
    readonly password?: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly recoveryCodes: readonly string[] }>>;

  listSessions(input: {
    readonly currentSessionId: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<readonly SessionSummaryDto[]>>;
  revokeSession(input: {
    readonly sessionId: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly revoked: boolean }>>;
  revokeOtherSessions(input: {
    readonly currentSessionId: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly revokedCount: number }>>;

  listPasskeys(input: {
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<readonly PasskeySummaryDto[]>>;
  renamePasskey(input: {
    readonly passkeyId: string;
    readonly name: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<PasskeySummaryDto>>;
  deletePasskey(input: {
    readonly passkeyId: string;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<{ readonly deleted: boolean }>>;

  readProfile(input: {
    readonly principal: AuthRuntimePrincipal;
  }): Promise<AuthGatewayResult<ProfileDto>>;
  updateProfile(input: {
    readonly principal: AuthRuntimePrincipal;
    readonly displayName: string;
    readonly locale: string;
    readonly productUpdatesEnabled: boolean;
  }): Promise<AuthGatewayResult<ProfileDto>>;
  readSecuritySummary(input: {
    readonly principal: AuthRuntimePrincipal;
    readonly headers: Headers;
  }): Promise<AuthGatewayResult<SecuritySummaryDto>>;
}

export interface AuthCookieWriter {
  writeReviewed(setCookies: readonly string[]): Promise<void>;
  setOpaqueCeremonyCookie(input: {
    readonly name: AuthCeremonyCookieName;
    readonly value: string;
    readonly expiresAt: Date;
  }): Promise<void>;
  readOpaqueCeremonyCookie(name: AuthCeremonyCookieName): Promise<string | null>;
  clearCeremonyCookie(name: AuthCeremonyCookieName): Promise<void>;
}

export type AuthCeremonyCookieName =
  | "email_verification"
  | "password_reset"
  | "second_factor"
  | "passkey_enrolment"
  | "totp_enrolment";

export type AuthActionGrantPurpose =
  "verify_email" | "reset_password" | "confirm_email_change" | "accept_organisation_invitation";

export type ActionGrantConsumeResult =
  | Readonly<{
      state: "consumed";
      userId: string;
      secret: string;
      expiresAt: Date;
    }>
  | Readonly<{ state: "unavailable" }>;

export type BrowserCeremonyConsumeResult =
  | Readonly<{
      state: "consumed";
      userId: string;
      secret: string;
    }>
  | Readonly<{ state: "unavailable" }>;

export interface AuthActionGrantStore {
  create(input: {
    readonly purpose: AuthActionGrantPurpose;
    readonly userId: string;
    readonly secret: string;
    readonly expiresAt: Date;
  }): Promise<PurposeBoundActionReference>;
  consume(input: {
    readonly purpose: AuthActionGrantPurpose;
    readonly referenceId: string;
    readonly now: Date;
  }): Promise<ActionGrantConsumeResult>;
  exchangeForBrowserCeremony(input: {
    readonly purpose: "reset_password" | "confirm_email_change";
    readonly referenceId: string;
    readonly now: Date;
    readonly ceremonyExpiresAt: Date;
  }): Promise<
    | Readonly<{ state: "created"; ceremonyId: string; expiresAt: Date }>
    | Readonly<{ state: "unavailable" }>
  >;
  consumeBrowserCeremony(input: {
    readonly purpose: "reset_password" | "confirm_email_change";
    readonly ceremonyId: string;
    readonly now: Date;
  }): Promise<BrowserCeremonyConsumeResult>;
  createOutcomeCeremony(input: {
    readonly purpose: "email_verification";
    readonly userId: string;
    readonly state: "verified";
    readonly expiresAt: Date;
  }): Promise<Readonly<{ ceremonyId: string }>>;
}

export interface AuthCeremonyStateStore {
  readEmailVerification(input: {
    readonly ceremonyId: string | null;
    readonly now: Date;
  }): Promise<EmailVerificationStateDto>;
  readPasswordReset(input: {
    readonly ceremonyId: string | null;
    readonly now: Date;
  }): Promise<PasswordResetStateDto>;
  readSecondFactor(input: {
    readonly ceremonyId: string | null;
    readonly now: Date;
  }): Promise<SecondFactorChallengeDto>;
}

export interface TotpEnrollmentStore {
  create(input: {
    readonly userId: string;
    readonly sessionId: string;
    readonly recoveryCodes: readonly string[];
    readonly expiresAt: Date;
  }): Promise<Readonly<{ ceremonyId: string }>>;
  markVerified(input: {
    readonly ceremonyId: string;
    readonly userId: string;
    /** Session that was bound to the enrolment ceremony before Better Auth rotated it. */
    readonly sessionId: string;
    /** Newly authenticated session that owns reveal and acknowledgement after rotation. */
    readonly authenticatedSessionId: string;
    readonly now: Date;
  }): Promise<Readonly<{ state: "verified" }> | Readonly<{ state: "unavailable" }>>;
  complete(input: {
    readonly ceremonyId: string;
    readonly userId: string;
    readonly sessionId: string;
  }): Promise<boolean>;
}

export interface AuthRecoveryRevealOperationCoordinator {
  /**
   * Creates W05's digest-only operation and recovery_reveal ceremony. The raw
   * reference is returned once for the browser handoff and is never persisted.
   */
  create(input: {
    readonly purpose: RecoveryRevealPurpose;
    readonly userId: string;
    readonly sessionId: string;
    readonly requestId: string;
    readonly now: Date;
    readonly expiresAt: Date;
  }): Promise<
    | Readonly<{
        state: "created";
        operationReference: string;
        expiresAt: Date;
      }>
    | Readonly<{ state: "unavailable" }>
  >;
  /**
   * Claim and completion must use W05's repository and supplied Drizzle
   * transaction. The transaction-bound mutation may capture the new codes in
   * this request only; an independent Better Auth auth.api call is forbidden.
   */
  claimAndComplete(input: {
    readonly operationReference: string;
    readonly purpose: RecoveryRevealPurpose;
    readonly userId: string;
    readonly sessionId: string;
    readonly requestId: string;
    readonly now: Date;
  }): Promise<
    | Readonly<{ state: "revealed"; recoveryCodes: readonly string[] }>
    | Readonly<{ state: "status"; operation: RecoveryRevealOperationStatusDto }>
    | Readonly<{ state: "unavailable" }>
  >;
  getStatus(input: {
    readonly operationReference: string;
    readonly userId: string;
    readonly sessionId: string;
    readonly now: Date;
  }): Promise<RecoveryRevealOperationStatusDto>;
}

export interface SecondFactorCeremonyStore {
  create(input: {
    /** Pseudonym of the server-presented Better Auth challenge cookie. */
    readonly challengeSubject: OpaqueRateLimitSubject;
    readonly returnPath: string;
    readonly expiresAt: Date;
  }): Promise<Readonly<{ ceremonyId: string }>>;
  completeTotp(input: {
    readonly ceremonyId: string;
    readonly challengeSubject: OpaqueRateLimitSubject;
    readonly userId: string;
    readonly now: Date;
  }): Promise<
    Readonly<{ state: "completed"; returnPath: string }> | Readonly<{ state: "unavailable" }>
  >;
  markRecoveryUsed(input: {
    readonly ceremonyId: string;
    readonly challengeSubject: OpaqueRateLimitSubject;
    readonly userId: string;
    readonly now: Date;
  }): Promise<Readonly<{ state: "replacement_required" }> | Readonly<{ state: "unavailable" }>>;
}

export interface TotpReplayStore {
  /** A database uniqueness constraint must make this atomic across workers. */
  reserveAcceptedStep(input: {
    readonly userId: string;
    readonly timeStep: number;
    readonly acceptedAt: Date;
  }): Promise<boolean>;
}

export interface PasskeyEnrollmentGrantStore {
  create(input: {
    readonly userId: string;
    readonly sessionId: string;
    readonly expiresAt: Date;
  }): Promise<Readonly<{ grantId: string }>>;
  verify(input: {
    readonly grantId: string;
    readonly userId: string;
    readonly sessionId: string;
    readonly now: Date;
  }): Promise<boolean>;
  consume(input: {
    readonly grantId: string;
    readonly userId: string;
    readonly sessionId: string;
    readonly now: Date;
  }): Promise<boolean>;
}

export interface AuthAssuranceStore {
  recordPrimaryAuthentication(input: {
    readonly sessionId: string;
    readonly method: "password" | "passkey";
    readonly authenticatedAt: Date;
  }): Promise<void>;
  recordMfaAuthentication(input: {
    readonly sessionId: string;
    readonly method: "totp" | "recovery_code";
    readonly authenticatedAt: Date;
  }): Promise<void>;
  rotateSessionAfterSensitiveChange(input: {
    readonly userId: string;
    readonly currentSessionId: string | null;
    readonly reason: "password_reset" | "password_change" | "recovery_code";
  }): Promise<void>;
}

export const AUTH_SECURITY_EMAIL_KINDS = [
  "verification_requested",
  "password_reset_requested",
  "password_reset_completed",
  "password_changed",
  "email_change_requested",
  "email_change_completed",
  "passkey_added",
  "passkey_removed",
  "mfa_enabled",
  "mfa_disabled",
  "recovery_codes_regenerated",
  "recovery_code_used",
  "suspicious_sign_in",
  "sessions_revoked",
  "organisation_invitation_created",
] as const satisfies readonly EmailIntentKind[];

export type AuthSecurityEmailKind = (typeof AUTH_SECURITY_EMAIL_KINDS)[number];

export interface AuthEmailIntentDraft<Kind extends AuthSecurityEmailKind = AuthSecurityEmailKind> {
  readonly kind: Kind;
  readonly recipient: Readonly<{ address: string; displayName?: string }>;
  readonly locale: string;
  readonly occurredAt: Date;
  readonly expiresAt?: Date;
  readonly action?: PurposeBoundActionReference;
  readonly semanticEventReference: string;
  readonly presentation: EmailPresentationByKind[Kind];
}

/** Transaction-scoped: grant/event/outbox changes commit or roll back together. */
export interface AuthSecurityTransaction {
  readonly grants: AuthActionGrantStore;
  readonly secondFactorCeremonies: SecondFactorCeremonyStore;
  readonly totpEnrollments: TotpEnrollmentStore;
  readonly totpReplay: TotpReplayStore;
  readonly passkeyGrants: PasskeyEnrollmentGrantStore;
  readonly assurance: AuthAssuranceStore;
  readonly enqueueEmailIntent: EnqueueEmailIntent;
  /** W05 transaction-scoped generator; never derived from recipient or token. */
  createSecurityEventReference(): Promise<string>;
  createEmailIntent<Kind extends AuthSecurityEmailKind>(
    draft: AuthEmailIntentDraft<Kind>,
  ): Promise<EmailIntent>;
}

export interface AuthSecurityUnitOfWork {
  transaction<Value>(
    work: (transaction: AuthSecurityTransaction) => Promise<Value>,
  ): Promise<Value>;
  readonly ceremonies: AuthCeremonyStateStore;
  readonly freshAuthProofs: AuthFreshAuthProofResolver;
}

export interface AuthFreshAuthProofResolver {
  /**
   * Resolves a server-issued proof for this exact session and purpose. The
   * implementation must never accept a proof identifier from browser input.
   */
  resolve(input: {
    readonly userId: string;
    readonly sessionId: string;
    readonly reason: StepUpReason;
    readonly now: Date;
  }): Promise<FreshAuthContext | null>;
}

export interface AuthIdGenerator {
  create(kind: "audit_event"): Promise<string>;
}

export interface AuthRuntimeDependencies {
  readonly database: BetterAuthDatabase;
  readonly betterAuthRateLimit: BetterAuthAtomicRateLimitStorage;
  readonly rateLimits: AtomicRateLimitStore;
  readonly audit: SecurityAuditSink;
  readonly ids: AuthIdGenerator;
  readonly transport: AuthTransportContextProvider;
  readonly subjects: AuthSubjectPseudonymizer;
  readonly enumerationTiming: AuthEnumerationTimingPolicy;
  readonly principals: AuthPrincipalResolver;
  readonly identity: AuthIdentityGateway;
  readonly cookies: AuthCookieWriter;
  readonly csrf: AuthCsrfTokenManager;
  readonly security: AuthSecurityUnitOfWork;
  readonly recoveryRevealOperations: AuthRecoveryRevealOperationCoordinator;
}
