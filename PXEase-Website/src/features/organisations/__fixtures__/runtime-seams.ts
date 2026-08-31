/**
 * Compile-only runtime producer doubles. Phase A maps missing canonical imports
 * to this ordinary module so the root TypeScript project never receives
 * ambient declarations that could narrow real producer modules.
 */
import type {
  AuthenticatedPrincipal,
  FreshAuthContext,
  OrganisationRateLimitActorContext,
  OrganisationTransactionGateway,
} from "./contracts/organisations";
import type {
  AtomicRateLimitStore,
  RateLimitSubjects,
  SecurityAuditSink,
} from "./contracts/security";

export interface OrganisationRateLimitSubjectResolver {
  resolveSubjects(
    input:
      | Readonly<{
          operation: "organisation.create";
          actor: OrganisationRateLimitActorContext;
          networkAddress: string;
        }>
      | Readonly<{
          operation: "organisation.invitation.manage";
          actor: OrganisationRateLimitActorContext;
          organisationId: string;
          recipient:
            | Readonly<{ kind: "address"; address: string }>
            | Readonly<{ kind: "invitation"; invitationId: string }>;
        }>
      | Readonly<{
          operation: "organisation.invitation.accept";
          actor: OrganisationRateLimitActorContext;
          networkAddress: string;
          invitationId: string;
        }>,
  ): Promise<RateLimitSubjects>;
}

export interface OrganisationInfrastructure {
  readonly database: unknown;
  readonly transactionGateway: OrganisationTransactionGateway;
  readonly securityAuditSink: SecurityAuditSink;
  readonly rateLimitStore: AtomicRateLimitStore;
  readonly rateLimitSubjectResolver: OrganisationRateLimitSubjectResolver;
}

export declare function getOrganisationInfrastructure(): OrganisationInfrastructure;

export type TrustedRequestNetworkAddress = string & {
  readonly __trustedRequestNetworkAddress: true;
};

export type CurrentAuthenticatedPrincipalResult =
  | Readonly<{ state: "authenticated"; principal: AuthenticatedPrincipal }>
  | Readonly<{
      state: "anonymous" | "expired" | "verification_required" | "degraded";
      requestId: string;
    }>;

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

export type CurrentTrustedRequestNetworkResult =
  | Readonly<{
      state: "resolved";
      requestId: string;
      networkAddress: TrustedRequestNetworkAddress;
    }>
  | Readonly<{ state: "degraded"; requestId: string }>;

export declare function resolveCurrentAuthenticatedPrincipal(): Promise<CurrentAuthenticatedPrincipalResult>;

export declare function resolveCurrentOrganisationFreshAuth(
  operation: "organisation.transfer_ownership" | "organisation.delete",
): Promise<CurrentOrganisationFreshAuthResult>;

export declare function resolveCurrentTrustedRequestNetwork(): Promise<CurrentTrustedRequestNetworkResult>;

export declare function createRequestId(): string;

export declare function getOrganisationLicensingLinks(): Promise<
  | Readonly<{
      state: "success";
      data: Readonly<{
        organisationId: string;
        links: Readonly<{
          licence?: "/account/licence";
          devices?: "/account/devices";
        }>;
      }>;
    }>
  | Readonly<{
      state:
        | "access_denied"
        | "authentication_required"
        | "conflict"
        | "error"
        | "fresh_auth_required"
        | "mfa_required"
        | "rate_limited"
        | "session_expired"
        | "validation_error";
    }>
>;
