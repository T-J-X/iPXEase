// cspell:words Enrollment
import type {
  OrganisationRateLimitActorContext,
  OrganisationRole,
} from "@/contracts/organisations";
import type { AuthenticatedPrincipal, FreshAuthContext } from "@/contracts/auth";
import type { AuthorizationPrincipal } from "@/lib/security/authorize";
import type { AuthenticationAssurance } from "@/lib/security/fresh-auth";

export type AuthIsoDateTime = string;

export interface EmailVerificationStateDto {
  readonly state: "pending" | "verified" | "expired";
  readonly maskedEmail: string | null;
}

export interface PasswordResetStateDto {
  readonly state: "ready" | "expired" | "consumed";
}

export interface SecondFactorChallengeDto {
  readonly state: "required" | "not_required" | "expired";
  readonly methods: readonly ("totp" | "recovery_code")[];
  readonly expiresAt: AuthIsoDateTime | null;
}

export interface TotpEnrollmentSetupDto {
  readonly provisioningUri: string;
  readonly manualKey: string;
}

export interface TotpEnrollmentStateDto {
  readonly state: "ready";
  readonly requiresPassword: boolean;
}

export interface PasskeySetupStateDto {
  readonly state: "ready";
}

export interface PasskeySummaryDto {
  readonly id: string;
  readonly name: string;
  readonly createdAt: AuthIsoDateTime;
  readonly lastUsedAt: AuthIsoDateTime | null;
}

export interface SessionSummaryDto {
  readonly id: string;
  readonly label: string;
  readonly browser: string;
  readonly platform: string;
  readonly approximateLocation: string | null;
  readonly firstSeenAt: AuthIsoDateTime;
  readonly lastSeenAt: AuthIsoDateTime;
  readonly expiresAt: AuthIsoDateTime;
  readonly isCurrent: boolean;
}

export interface ProfileDto {
  readonly displayName: string;
  readonly maskedEmail: string;
  readonly locale: string;
  readonly emailVerified: boolean;
  readonly productUpdatesEnabled: boolean;
  readonly securityNoticesRequired: true;
  readonly createdAt: AuthIsoDateTime;
  readonly updatedAt: AuthIsoDateTime;
}

export interface EmailChangeHandoffDto {
  readonly state: "verification_sent";
  readonly maskedNewEmail: string;
}

export interface TotpSummaryDto {
  readonly enabled: boolean;
  readonly enrolledAt: AuthIsoDateTime | null;
}

export interface RecoveryCodeSummaryDto {
  readonly remaining: number | null;
  readonly lastRegeneratedAt: AuthIsoDateTime | null;
}

export interface SecuritySummaryDto {
  readonly passwordConfigured: boolean;
  readonly passkeys: readonly PasskeySummaryDto[];
  readonly totp: TotpSummaryDto;
  readonly recoveryCodes: RecoveryCodeSummaryDto;
}

export interface OrganisationActorContext extends OrganisationRateLimitActorContext {
  readonly principal: AuthorizationPrincipal;
  readonly sessionId: string;
  readonly emailVerified: boolean;
  readonly mfaEnrolled: boolean;
  readonly assurance: AuthenticationAssurance;
}

export interface OrganisationSummaryDto {
  readonly id: string;
  readonly name: string;
  readonly slug: string;
  readonly role: OrganisationRole;
}

export interface OrganisationInvitationDto {
  readonly id: string;
  readonly organisationId: string;
  readonly maskedEmail: string;
  readonly role: Exclude<OrganisationRole, "owner">;
  readonly expiresAt: AuthIsoDateTime;
}

export type OrganisationInvitationAcceptOutcome =
  Readonly<{ state: "accepted"; organisationId: string }> | Readonly<{ state: "unavailable" }>;

export interface OAuthScopeDto {
  /** Server-allowlisted scope identifier; never copied from a request query. */
  readonly id: string;
  readonly label: string;
  readonly description: string;
  readonly required: boolean;
  readonly selectedByDefault: boolean;
}

export type OAuthConsentRequestDto =
  | Readonly<{ state: "disabled" }>
  | Readonly<{
      state: "ready";
      applicationName: string;
      applicationDescription: string;
      accountLabel: string;
      grantDurationLabel: string;
      scopes: readonly OAuthScopeDto[];
    }>
  | Readonly<{ state: "expired" }>;

export type OAuthResultDto = Readonly<{
  state: "disabled" | "approved" | "cancelled" | "expired";
}>;

export interface OAuthConsentDecisionDto {
  readonly state: "approved" | "cancelled";
  readonly navigation: Readonly<{ kind: "internal"; path: "/oauth/result" }>;
}

export type CurrentAuthPrincipalResult =
  | Readonly<{
      state: "authenticated";
      principal: AuthorizationPrincipal;
      emailVerified: true;
      assurance: AuthenticationAssurance;
    }>
  | Readonly<{ state: "anonymous" }>
  | Readonly<{ state: "expired" }>
  | Readonly<{ state: "verification_required" }>
  | Readonly<{ state: "degraded"; requestId: string }>;

export type CurrentAuthenticatedPrincipalResult =
  | Readonly<{
      state: "authenticated";
      principal: AuthenticatedPrincipal;
    }>
  | Readonly<{
      state: "anonymous" | "expired" | "verification_required" | "degraded";
      requestId: string;
    }>;

export type OrganisationFreshAuthOperation =
  "organisation.transfer_ownership" | "organisation.delete";

export type CurrentOrganisationFreshAuthResult =
  | Readonly<{
      state: "verified";
      principal: AuthenticatedPrincipal;
      freshAuth: FreshAuthContext;
    }>
  | Readonly<{
      state:
        | "authentication_required"
        | "session_expired"
        | "verification_required"
        | "fresh_auth_required"
        | "mfa_required"
        | "degraded";
      requestId: string;
    }>;

declare const trustedRequestNetworkAddress: unique symbol;

/** Canonical address selected by the trusted platform/request adapter. */
export type TrustedRequestNetworkAddress = string & {
  readonly [trustedRequestNetworkAddress]: true;
};

export type CurrentTrustedRequestNetworkResult =
  | Readonly<{
      state: "resolved";
      requestId: string;
      networkAddress: TrustedRequestNetworkAddress;
    }>
  | Readonly<{ state: "degraded"; requestId: string }>;
