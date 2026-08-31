import type { OrganisationMemberLicensingImpact } from "./licensing";

/** Compile-only W05 organisation contract double. Never imported by production. */
type Brand<Name extends string> = string & { readonly __brand: Name };

export type RequestId = Brand<"RequestId">;
export type AuditEventId = Brand<"AuditEventId">;
export type UserId = Brand<"UserId">;
export type SessionId = Brand<"SessionId">;
export type OrganizationId = Brand<"OrganizationId">;
export type IsoDateTime = Brand<"IsoDateTime">;

export type OrganisationRole = "owner" | "admin" | "billing" | "member";
export interface OrganisationRateLimitActorContext {
  readonly userId: string;
  readonly email: string;
  readonly activeOrganisationId: string | null;
}
export type OrganisationAggregateVersion = string & {
  readonly __organisationAggregateVersion: true;
};
export type OrganisationConsequenceRevision = string & {
  readonly __organisationConsequenceRevision: true;
};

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
  readonly assurance: Readonly<{
    level: "aal1" | "aal2" | "phishing_resistant";
    methods: readonly ("password" | "totp" | "passkey" | "recovery_code")[];
    authenticatedAt: IsoDateTime;
    lastStepUpAt?: IsoDateTime;
    freshUntil: IsoDateTime;
  }>;
}

export interface FreshAuthContext {
  readonly verificationId: string;
  readonly verifiedAt: IsoDateTime;
  readonly validUntil: IsoDateTime;
  readonly assurance: "aal1" | "aal2" | "phishing_resistant";
  readonly methods: readonly ("password" | "totp" | "passkey" | "recovery_code")[];
}

export interface AuditEvent {
  readonly id: AuditEventId;
  readonly occurredAt: IsoDateTime;
  readonly requestId: RequestId;
  readonly actor: Readonly<{
    kind: "user";
    userId: UserId;
    sessionId?: SessionId;
    activeOrganizationId?: OrganizationId;
  }>;
  readonly action: string;
  readonly target: Readonly<{ type: string; opaqueId?: string }>;
  readonly outcome: "succeeded" | "denied" | "failed" | "pending";
  readonly reasonCode?: string;
}

export type ProblemCode =
  | "invalid_request"
  | "unauthenticated"
  | "email_verification_required"
  | "forbidden"
  | "not_found"
  | "conflict"
  | "rate_limited"
  | "state_transition_rejected"
  | "provider_unavailable"
  | "temporarily_unavailable"
  | "manual_review_required"
  | "internal_error";

export type ActionResult<Value> =
  | Readonly<{ status: "succeeded"; data: Value }>
  | Readonly<{
      status: "accepted";
      operationId: string;
      acceptedAt: IsoDateTime;
    }>
  | Readonly<{ status: "step_up_required"; stepUp: unknown }>
  | Readonly<{
      status: "failed";
      problem: Readonly<{ code: ProblemCode }>;
    }>;

export interface OrganisationMemberDto {
  readonly memberId: string;
  readonly displayName: string;
  readonly maskedEmail: string;
  readonly role: OrganisationRole;
  readonly joinedAt: IsoDateTime;
  readonly isCurrentPrincipal: boolean;
}

export interface ChangeOrganisationRoleCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly memberId: string;
  readonly role: Exclude<OrganisationRole, "owner">;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly expectedConsequenceRevision: OrganisationConsequenceRevision;
  readonly requestId: RequestId;
}

export interface RemoveOrganisationMemberCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly memberId: string;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly expectedConsequenceRevision: OrganisationConsequenceRevision;
  readonly requestId: RequestId;
}

export interface TransferOrganisationOwnershipCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly successorMemberId: string;
  readonly freshAuth: FreshAuthContext;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly expectedConsequenceRevision: OrganisationConsequenceRevision;
  readonly requestId: RequestId;
}

export interface OrganisationTransactionGateway {
  changeMemberRole(
    input: Readonly<{
      command: ChangeOrganisationRoleCommand;
      auditEvent: AuditEvent;
    }>,
  ): Promise<
    ActionResult<
      Readonly<{
        member: OrganisationMemberDto;
        aggregateVersion: OrganisationAggregateVersion;
        consequenceRevision: OrganisationConsequenceRevision;
      }>
    >
  >;
  removeMember(
    input: Readonly<{
      command: RemoveOrganisationMemberCommand;
      auditEvent: AuditEvent;
      licensingImpact: OrganisationMemberLicensingImpact;
    }>,
  ): Promise<
    ActionResult<
      Readonly<{
        removedMemberId: string;
        aggregateVersion: OrganisationAggregateVersion;
        consequenceRevision: OrganisationConsequenceRevision;
        removedAt: IsoDateTime;
        licensing: Readonly<{
          contract: string;
          previousRevision: string;
          resultingRevision: string;
          releasedAssignmentCount: number;
          queuedDeviceDeactivationCount: number;
        }>;
      }>
    >
  >;
  transferOwnership(
    input: Readonly<{
      command: TransferOrganisationOwnershipCommand;
      auditEvent: AuditEvent;
    }>,
  ): Promise<
    ActionResult<
      Readonly<{
        transferredAt: IsoDateTime;
        aggregateVersion: OrganisationAggregateVersion;
        consequenceRevision: OrganisationConsequenceRevision;
      }>
    >
  >;
  requestDeletion(input: unknown): Promise<ActionResult<unknown>>;
  acceptInvitationWithMemberLimit(input: unknown): Promise<ActionResult<unknown>>;
}
