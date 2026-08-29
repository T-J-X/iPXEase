/**
 * Compile-only declarations for Phase A producer paths. Production imports the
 * canonical modules; this file is included only by tsconfig.full-phase-a.json.
 */
declare module "server-only";

declare module "@/server/composition/organisations" {
  interface OrganisationRateLimitSubjectResolver {
    resolveSubjects(
      input:
        | Readonly<{
            operation: "organisation.create";
            actor: import("@/contracts/organisations").OrganisationRateLimitActorContext;
            networkAddress: string;
          }>
        | Readonly<{
            operation: "organisation.invitation.manage";
            actor: import("@/contracts/organisations").OrganisationRateLimitActorContext;
            organisationId: string;
            recipient:
              | Readonly<{ kind: "address"; address: string }>
              | Readonly<{ kind: "invitation"; invitationId: string }>;
          }>
        | Readonly<{
            operation: "organisation.invitation.accept";
            actor: import("@/contracts/organisations").OrganisationRateLimitActorContext;
            networkAddress: string;
            invitationId: string;
          }>,
    ): Promise<import("@/lib/security/rate-limit").RateLimitSubjects>;
  }
  export interface OrganisationInfrastructure {
    readonly database: unknown;
    readonly transactionGateway: import("@/contracts/gateways/organisation-transaction").OrganisationTransactionGateway;
    readonly securityAuditSink: import("@/lib/security/audit").SecurityAuditSink;
    readonly rateLimitStore: import("@/lib/security/rate-limit").AtomicRateLimitStore;
    readonly rateLimitSubjectResolver: OrganisationRateLimitSubjectResolver;
  }
  export function getOrganisationInfrastructure(): OrganisationInfrastructure;
}

declare module "@/features/auth/public/transaction-authority" {
  type AuthenticatedPrincipal = import("@/contracts/auth").AuthenticatedPrincipal;
  type FreshAuthContext = import("@/contracts/auth").FreshAuthContext;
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
          | "anonymous"
          | "expired"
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
  export function resolveCurrentAuthenticatedPrincipal(): Promise<CurrentAuthenticatedPrincipalResult>;
  export function resolveCurrentOrganisationFreshAuth(
    operation: "organisation.transfer_ownership" | "organisation.delete",
  ): Promise<CurrentOrganisationFreshAuthResult>;
  export function resolveCurrentTrustedRequestNetwork(): Promise<CurrentTrustedRequestNetworkResult>;
}

declare module "@/lib/observability/request-id" {
  export function getOrCreateRequestId(): string;
}

declare module "@/lib/security/authorize" {
  type Role = import("./contracts/organisations").OrganisationRole;
  export interface AuthorizationPrincipal {
    readonly kind: "browser_session" | "native_oauth";
    readonly subjectId: string;
    readonly sessionId: string;
    readonly organisationId?: string;
    readonly role?: Role;
  }
  export type AuthorizationDecision =
    | Readonly<{ allowed: true; principal: AuthorizationPrincipal }>
    | Readonly<{ allowed: false; reason: string }>;
  export function createAuthorizationPrincipal(
    input: AuthorizationPrincipal,
  ): AuthorizationPrincipal;
  export function authorizePermission(
    principal: AuthorizationPrincipal,
    permission: string,
  ): AuthorizationDecision;
  export function authorizeObject(
    principal: AuthorizationPrincipal,
    permission: string,
    context: Readonly<{
      organisationId?: string;
      invitedSubjectId?: string;
    }>,
  ): AuthorizationDecision;
  export function authorizeMemberInvitation(
    principal: AuthorizationPrincipal,
    context: Readonly<{ organisationId: string; invitedRole: Role }>,
  ): AuthorizationDecision;
  export function authorizeMemberRemoval(
    principal: AuthorizationPrincipal,
    context: Readonly<{
      organisationId: string;
      targetRole: Role;
      targetSubjectId: string;
    }>,
  ): AuthorizationDecision;
  export function authorizeRoleAssignment(
    principal: AuthorizationPrincipal,
    context: Readonly<{
      organisationId: string;
      targetRole: Role;
      nextRole: Role;
      targetSubjectId: string;
    }>,
  ): AuthorizationDecision;
  export function requireAuthorization(decision: AuthorizationDecision): AuthorizationPrincipal;
}

declare module "@/lib/security/audit" {
  export interface SecurityAuditContext {
    readonly eventId: string;
    readonly requestId: string;
  }
  export interface SecurityAuditSink {
    emit(event: SecurityAuditContext): Promise<void>;
  }
  export function createAuditContext(
    input: Readonly<{
      eventId: string;
      requestId: string;
      event: string;
      outcome: "denied";
      reason: "conflict" | "object_denied" | "permission_denied";
      actorId: string;
      organisationId?: string;
      targetType?: "organisation";
      authenticationMethod: "session";
      occurredAt: Date;
    }>,
  ): SecurityAuditContext;
}

declare module "@/lib/security/rate-limit" {
  export interface AtomicRateLimitStore {
    consume(requests: readonly unknown[]): Promise<readonly unknown[]>;
  }
  export interface RateLimitSubjects {
    readonly network?: string;
    readonly account?: string;
    readonly principal?: string;
    readonly organisation?: string;
    readonly resource?: string;
  }
  export function consumeRateLimit(
    store: AtomicRateLimitStore,
    operation:
      "organisation.create" | "organisation.invitation.accept" | "organisation.invitation.manage",
    subjects: RateLimitSubjects,
  ): Promise<
    | Readonly<{ allowed: true; remaining: number }>
    | Readonly<{ allowed: false; retryAfterSeconds: number }>
  >;
}

declare module "@/features/licensing/public/get-organisation-licensing-links" {
  export function getOrganisationLicensingLinks(): Promise<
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
}
