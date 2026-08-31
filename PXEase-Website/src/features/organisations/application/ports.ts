import type { AuditEvent } from "@/contracts/audit";
import type { AuthenticatedPrincipal, FreshAuthContext } from "@/contracts/auth";
import type { EmailIntent } from "@/contracts/email";
import type { OrganisationTransactionGateway } from "@/contracts/gateways/organisation-transaction";
import type {
  OrganisationAggregateVersion,
  OrganisationConsequenceRevision,
  OrganisationRole,
} from "@/contracts/organisations";
import type { OrganisationActorContext } from "@/features/auth/public/organisations";
import type { BillingResultWithInterruption } from "@/features/billing/public/billing-interruption";
import type { CreateCustomerPortalHandoffResult } from "@/features/billing/public/create-customer-portal-handoff";
import type { GetBillingHistoryInput } from "@/features/billing/public/get-billing-history";
import type {
  GetInvoiceHandoffInput,
  GetInvoiceHandoffResult,
} from "@/features/billing/public/get-invoice-handoff";
import type { GetOrganisationBillingProjectionResult } from "@/features/billing/public/get-organisation-billing-projection";

import type { OrganisationPermission } from "../domain/policy";
import type {
  AssignableOrganisationRole,
  OrganisationMemberRemovalImpact,
  OrganisationProblem,
} from "../public/types";

export type { OrganisationActorContext } from "@/features/auth/public/organisations";

export interface OrganisationSummaryRecord {
  readonly id: string;
  readonly name: string;
  readonly slug: string;
}

export interface OrganisationMemberRecord {
  readonly id: string;
  readonly userId: string;
  readonly displayName: string;
  readonly email: string;
  readonly role: OrganisationRole;
  readonly joinedAt: Date;
  readonly removalImpact?: OrganisationMemberRemovalImpact;
}

export interface OrganisationInvitationRecord {
  readonly id: string;
  readonly email: string;
  readonly role: AssignableOrganisationRole;
  readonly expiresAt: Date;
}

export interface OrganisationSnapshotRecord {
  readonly id: string;
  readonly name: string;
  readonly slug: string;
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
  readonly members: readonly OrganisationMemberRecord[];
  readonly invitations: readonly OrganisationInvitationRecord[];
  readonly limits: Readonly<{
    memberLimit: number;
    activeMacLimit: number;
  }>;
  readonly activeMacCount: number;
}

export type OrganisationGatewayFailureReason =
  | "conflict"
  | "expired"
  | "forbidden"
  | "invalid-state"
  | "limit-reached"
  | "not-found"
  | "recipient-mismatch"
  | "replayed"
  | "stale"
  | "unavailable";

export type OrganisationGatewayResult<T> =
  | Readonly<{ ok: true; value: T }>
  | Readonly<{
      ok: false;
      reason: OrganisationGatewayFailureReason;
      retryable?: boolean;
    }>;

export interface OrganisationAuditIntent {
  readonly action:
    | "organisation.created"
    | "organisation.selected"
    | "organisation.updated"
    | "organisation.invitation.sent"
    | "organisation.invitation.resent"
    | "organisation.invitation.revoked"
    | "organisation.invitation.accepted"
    | "organisation.member.role_changed"
    | "organisation.member.removed"
    | "organisation.ownership.transferred"
    | "organisation.deletion.blocked";
  readonly actorUserId: string;
  readonly organisationId?: string;
  readonly targetType: "organisation" | "invitation" | "member";
  readonly targetId?: string;
  readonly result: "success" | "blocked";
  readonly reasonCode: string;
  readonly requestId: string;
  readonly occurredAt: Date;
}

export type CanonicalOrganisationEmailKind = Extract<
  EmailIntent["kind"],
  | "organisation_invitation_accepted"
  | "organisation_invitation_created"
  | "organisation_invitation_revoked"
  | "organisation_member_removed"
  | "organisation_member_role_changed"
  | "organisation_ownership_transferred"
>;

interface OrganisationNotificationBase {
  /** The locked transaction resolves concrete recipients from live rows. */
  readonly recipientPolicy:
    | "affected-member"
    | "invitation-recipient"
    | "new-member"
    | "new-owner"
    | "previous-owner"
    | "removed-member";
  readonly organisationId?: string;
  readonly requestId: string;
  readonly occurredAt: Date;
}

export type OrganisationNotificationPolicy = Readonly<
  OrganisationNotificationBase & {
    contractState: "resolve-live-recipient-and-enqueue-canonical-intent";
    kind: CanonicalOrganisationEmailKind;
  }
>;

/**
 * W13 implements this with Better Auth's server API. The public Better Auth
 * organization routes remain unavailable to browsers so these methods cannot
 * be bypassed by direct endpoint calls. Every mutating method commits its
 * audit and notification policy with the identity change or fails as a unit.
 * The transaction resolves the live recipient, constructs the canonical W05
 * `EmailIntent`, and enqueues it only through `@/features/email/public`.
 * Invitation acceptance also locks the organisation/member-limit boundary;
 * Better Auth's invitation replay guard alone is not sufficient for concurrent
 * entitlement enforcement.
 */
export interface BetterAuthOrganisationGateway {
  listForCurrentUser(
    actor: OrganisationActorContext,
  ): Promise<OrganisationGatewayResult<readonly OrganisationSummaryRecord[]>>;
  getForMember(
    actor: OrganisationActorContext,
    organisationId: string,
  ): Promise<OrganisationGatewayResult<OrganisationSnapshotRecord>>;
  canCreate(
    actor: OrganisationActorContext,
  ): Promise<OrganisationGatewayResult<{ allowed: boolean }>>;
  createForCurrentUser(input: {
    actor: OrganisationActorContext;
    name: string;
    slug: string;
    idempotencyKey: string;
    audit: OrganisationAuditIntent;
  }): Promise<OrganisationGatewayResult<OrganisationSummaryRecord>>;
  setActive(input: {
    actor: OrganisationActorContext;
    organisationId: string;
    audit: OrganisationAuditIntent;
  }): Promise<OrganisationGatewayResult<OrganisationSummaryRecord>>;
  update(input: {
    actor: OrganisationActorContext;
    organisationId: string;
    name: string;
    expectedAggregateVersion: OrganisationAggregateVersion;
    idempotencyKey: string;
    audit: OrganisationAuditIntent;
  }): Promise<OrganisationGatewayResult<OrganisationSnapshotRecord>>;
  invite(input: {
    actor: OrganisationActorContext;
    organisationId: string;
    email: string;
    role: AssignableOrganisationRole;
    idempotencyKey: string;
    audit: OrganisationAuditIntent;
    notification: OrganisationNotificationPolicy;
  }): Promise<OrganisationGatewayResult<{ invitationId: string }>>;
  resendInvitation(input: {
    actor: OrganisationActorContext;
    organisationId: string;
    invitationId: string;
    idempotencyKey: string;
    audit: OrganisationAuditIntent;
    notification: OrganisationNotificationPolicy;
  }): Promise<OrganisationGatewayResult<{ invitationId: string }>>;
  revokeInvitation(input: {
    actor: OrganisationActorContext;
    organisationId: string;
    invitationId: string;
    idempotencyKey: string;
    audit: OrganisationAuditIntent;
    notification: OrganisationNotificationPolicy;
  }): Promise<OrganisationGatewayResult<void>>;
  /**
   * Atomically consumes the untrusted purpose-bound action reference before
   * resolving a persisted invitation. After verified account/email binding,
   * builds a personal W07 principal and authorises `invitation:read` plus
   * `invitation:accept` against the server-resolved invited subject. Expiry,
   * replay, member limit, audit, and outbox state then commit in the same
   * locked transaction.
   */
  acceptInvitation(input: {
    actor: OrganisationActorContext;
    invitationReference: string;
    idempotencyKey: string;
    /** W13 derives every persisted target only after live identity binding. */
    audit: Omit<OrganisationAuditIntent, "organisationId" | "targetId">;
    notification: Omit<OrganisationNotificationPolicy, "organisationId">;
  }): Promise<
    OrganisationGatewayResult<{
      organisationId: string;
      organisationName: string;
    }>
  >;
}

/**
 * Converts W13's live actor into W05's branded command context. The principal
 * and fresh-auth proof are resolved only from server-owned session state.
 */
export interface OrganisationTransactionAuthority {
  resolvePrincipal(): Promise<
    | Readonly<{ ok: true; value: AuthenticatedPrincipal }>
    | Readonly<{
        ok: false;
        reason: "authentication" | "unavailable" | "verification";
      }>
  >;
  resolveFreshAuth(input: {
    operation: "organisation.delete" | "organisation.transfer_ownership";
  }): Promise<
    | Readonly<{
        ok: true;
        value: Readonly<{
          principal: AuthenticatedPrincipal;
          freshAuth: FreshAuthContext;
        }>;
      }>
    | Readonly<{
        ok: false;
        reason: "authentication" | "fresh-auth" | "mfa" | "unavailable" | "verification";
      }>
  >;
  createAuditEvent(input: {
    principal: AuthenticatedPrincipal;
    audit: OrganisationAuditIntent;
  }): AuditEvent;
}

export type OrganisationAuthorizationTarget =
  | Readonly<{
      kind: "invitation";
      organisationId: string;
      invitedRole: AssignableOrganisationRole;
    }>
  | Readonly<{
      kind: "member-removal";
      organisationId: string;
      targetRole: OrganisationRole;
      targetSubjectId: string;
    }>
  | Readonly<{
      kind: "role-assignment";
      organisationId: string;
      targetRole: OrganisationRole;
      nextRole: AssignableOrganisationRole;
      targetSubjectId: string;
    }>;

export type OrganisationAuthorizationResult =
  | Readonly<{ allowed: true }>
  | Readonly<{
      allowed: false;
      reason: "object_denied" | "permission_denied";
    }>;

export interface OrganisationAuthorizer {
  /** Builds a W07 principal only after a subject-scoped live membership reload. */
  can(input: {
    actor: OrganisationActorContext;
    permission: OrganisationPermission;
    organisationId?: string;
    target?: OrganisationAuthorizationTarget;
  }): Promise<OrganisationAuthorizationResult>;
}

export interface OrganisationStepUp {
  requireMfaEnrolment(input: {
    actor: OrganisationActorContext;
    permission: OrganisationPermission;
  }): Promise<boolean>;
  requireFreshMfa(input: {
    actor: OrganisationActorContext;
    operation:
      "billing.change_subscription" | "organisation.delete" | "organisation.transfer_ownership";
  }): Promise<
    Readonly<{ allowed: true }> | Readonly<{ allowed: false; requirement: "fresh_auth" | "mfa" }>
  >;
}

export type OrganisationDeniedAuditEvent =
  | "organisation.create"
  | "organisation.delete"
  | "organisation.invitation_read"
  | "organisation.member_change"
  | "organisation.ownership_transfer"
  | "organisation.private_read"
  | "organisation.role_change"
  | "organisation.select"
  | "organisation.update";

export interface OrganisationSecurityAudit {
  /** Never receives an unverified organisation/member/invitation identifier. */
  emitDenied(input: {
    actor: OrganisationActorContext;
    event: OrganisationDeniedAuditEvent;
    reason: "object_denied" | "permission_denied";
    requestId: string;
  }): Promise<void>;
  emitPolicyBlocked(input: {
    actor: OrganisationActorContext;
    event: "organisation.delete";
    requestId: string;
  }): Promise<void>;
}

export interface OrganisationRateLimiter {
  /** The adapter converts every supplied resource to a pseudonymous key. */
  consume(input: {
    actor: OrganisationActorContext;
    operation:
      "organisation.create" | "organisation.invitation.accept" | "organisation.invitation.manage";
    organisationId?: string;
    resource?: Readonly<
      { kind: "invitation"; reference: string } | { kind: "recipient"; email: string }
    >;
  }): Promise<boolean>;
}

export interface OrganisationLicensingLinksGateway {
  resolve(actor: OrganisationActorContext): Promise<
    OrganisationGatewayResult<
      Readonly<{
        organisationId: string;
        licence?: "/account/licence";
        devices?: "/account/devices";
      }>
    >
  >;
}

export interface OrganisationBillingGateway {
  getProjection(
    input?: GetBillingHistoryInput,
  ): Promise<BillingResultWithInterruption<GetOrganisationBillingProjectionResult>>;
  getInvoiceHandoff(
    input: GetInvoiceHandoffInput,
  ): Promise<BillingResultWithInterruption<GetInvoiceHandoffResult>>;
  createCustomerPortalHandoff(): Promise<
    BillingResultWithInterruption<CreateCustomerPortalHandoffResult>
  >;
}

export interface OrganisationSafeProblemFactory {
  create(input: {
    requestId: string;
    code: string;
    title: string;
    status: number;
    detail: string;
    retryable?: boolean;
    fieldErrors?: Readonly<Record<string, readonly string[]>>;
  }): OrganisationProblem;
}

export interface OrganisationClock {
  now(): Date;
}

export interface OrganisationServiceDependencies {
  readonly identity: BetterAuthOrganisationGateway;
  readonly transactions: OrganisationTransactionGateway;
  readonly transactionAuthority: OrganisationTransactionAuthority;
  readonly authorizer: OrganisationAuthorizer;
  readonly stepUp: OrganisationStepUp;
  readonly securityAudit: OrganisationSecurityAudit;
  readonly rateLimiter: OrganisationRateLimiter;
  readonly billing: OrganisationBillingGateway;
  readonly licensingLinks: OrganisationLicensingLinksGateway;
  readonly problems: OrganisationSafeProblemFactory;
  readonly clock: OrganisationClock;
}
