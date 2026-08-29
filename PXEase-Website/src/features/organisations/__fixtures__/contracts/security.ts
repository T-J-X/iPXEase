/** Compile-only W07 public contract doubles. Never imported by production code. */
import type { OrganisationRole } from "./organisations";

export interface AuthorizationPrincipal {
  readonly kind: "browser_session" | "native_oauth";
  readonly subjectId: string;
  readonly sessionId: string;
  readonly organisationId?: string;
  readonly role?: OrganisationRole;
}

export type AuthorizationDecision =
  | Readonly<{ allowed: true; principal: AuthorizationPrincipal }>
  | Readonly<{ allowed: false; reason: string }>;

export declare function createAuthorizationPrincipal(
  input: AuthorizationPrincipal,
): AuthorizationPrincipal;

export declare function authorizePermission(
  principal: AuthorizationPrincipal,
  permission: string,
): AuthorizationDecision;

export declare function authorizeObject(
  principal: AuthorizationPrincipal,
  permission: string,
  context: Readonly<{
    organisationId?: string;
    invitedSubjectId?: string;
  }>,
): AuthorizationDecision;

export declare function authorizeMemberInvitation(
  principal: AuthorizationPrincipal,
  context: Readonly<{ organisationId: string; invitedRole: OrganisationRole }>,
): AuthorizationDecision;

export declare function authorizeMemberRemoval(
  principal: AuthorizationPrincipal,
  context: Readonly<{
    organisationId: string;
    targetRole: OrganisationRole;
    targetSubjectId: string;
  }>,
): AuthorizationDecision;

export declare function authorizeRoleAssignment(
  principal: AuthorizationPrincipal,
  context: Readonly<{
    organisationId: string;
    targetRole: OrganisationRole;
    nextRole: OrganisationRole;
    targetSubjectId: string;
  }>,
): AuthorizationDecision;

export declare function requireAuthorization(
  decision: AuthorizationDecision,
): AuthorizationPrincipal;

export interface SecurityAuditContext {
  readonly eventId: string;
  readonly requestId: string;
}

export interface SecurityAuditSink {
  emit(event: SecurityAuditContext): Promise<void>;
}

export declare function createAuditContext(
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

export declare function consumeRateLimit(
  store: AtomicRateLimitStore,
  operation:
    "organisation.create" | "organisation.invitation.accept" | "organisation.invitation.manage",
  subjects: RateLimitSubjects,
): Promise<
  | Readonly<{ allowed: true; remaining: number }>
  | Readonly<{ allowed: false; retryAfterSeconds: number }>
>;

export interface AuthenticationAssurance {
  readonly primaryAuthenticatedAt: number;
  readonly mfaAuthenticatedAt?: number;
  readonly mfaEnrolled: boolean;
  readonly risk: "normal" | "elevated";
}

export type OrganisationMfaEnrolmentDecision =
  Readonly<{ allowed: true }> | Readonly<{ allowed: false; requirement: "mfa_enrolment" }>;

export type StepUpDecision =
  | Readonly<{ allowed: true }>
  | Readonly<{
      allowed: false;
      requirement: "fresh_auth" | "mfa";
      maxAgeSeconds: number;
    }>;

export declare function evaluateOrganisationMfaEnrolment(
  permission: string,
  mfaEnrolled: boolean,
): OrganisationMfaEnrolmentDecision;

export declare function evaluateStepUp(
  operation:
    "billing.change_subscription" | "organisation.delete" | "organisation.transfer_ownership",
  assurance: AuthenticationAssurance,
  now?: number,
): StepUpDecision;

export declare function requireStepUp(decision: StepUpDecision): void;

export interface SafeProblem {
  readonly type: string;
  readonly title: string;
  readonly status: number;
  readonly detail: string;
  readonly code: string;
  readonly requestId: string;
  readonly retryAfterSeconds?: number;
}

export type SecurityFailure =
  | "dependency_unavailable"
  | "forbidden"
  | "fresh_auth_required"
  | "internal"
  | "invalid_request"
  | "mfa_required"
  | "object_not_found_or_forbidden"
  | "rate_limited"
  | "conflict"
  | "session_expired"
  | "validation_failed"
  | "unauthenticated";

export type SecurityActionResult<Data> =
  | Readonly<{ state: "success"; requestId: string; data: Data }>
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
      requestId: string;
      problem: SafeProblem;
    }>;

export declare function mapSecurityFailure(
  failure: SecurityFailure,
  requestId: string,
): SafeProblem;

export declare function problemActionResult<Data = never>(
  problem: SafeProblem,
): SecurityActionResult<Data>;

export declare function successActionResult<Data>(
  data: Data,
  requestId: string,
): SecurityActionResult<Data>;
