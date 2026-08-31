import type { IsoDateTime, OrganizationId, PageRequest, PageResult, RequestId } from "./shared";
import type { AuthenticatedPrincipal, FreshAuthContext } from "./auth";
import type { ActionResult } from "./problem";

export const ORGANISATION_ROLES = ["owner", "admin", "billing", "member"] as const;
export type OrganisationRole = (typeof ORGANISATION_ROLES)[number];

/** Minimal structural actor shape required by W05 rate-limit subject derivation. */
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

export const ORGANISATION_PERMISSIONS = [
  "organisation:read",
  "organisation:update",
  "organisation:delete",
  "organisation:transfer",
  "members:read",
  "members:invite",
  "members:remove",
  "members:change_role",
  "billing:read",
  "billing:manage",
  "licences:read",
  "licences:manage",
  "devices:read",
  "devices:manage",
] as const;
export type OrganisationPermission = (typeof ORGANISATION_PERMISSIONS)[number];

export interface ActiveOrganisationDto {
  readonly id: OrganizationId;
  readonly displayName: string;
  readonly slug: string;
  readonly role: OrganisationRole;
  readonly permissions: readonly OrganisationPermission[];
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
}

export interface OrganisationMemberDto {
  readonly memberId: string;
  readonly displayName: string;
  readonly maskedEmail: string;
  readonly role: OrganisationRole;
  readonly joinedAt: IsoDateTime;
  readonly isCurrentPrincipal: boolean;
}

export interface GetOrganisationMembersQuery extends PageRequest {
  readonly principal: AuthenticatedPrincipal;
}

export type OrganisationMembersResult = PageResult<OrganisationMemberDto>;

export interface InviteOrganisationMemberCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly email: string;
  readonly role: Exclude<OrganisationRole, "owner">;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly requestId: RequestId;
}

export interface InvitationCreatedDto {
  readonly invitationId: string;
  readonly maskedEmail: string;
  readonly role: Exclude<OrganisationRole, "owner">;
  readonly expiresAt: IsoDateTime;
}

export type InviteOrganisationMemberResult = ActionResult<InvitationCreatedDto>;

export interface ChangeOrganisationRoleCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly memberId: string;
  readonly role: Exclude<OrganisationRole, "owner">;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly expectedConsequenceRevision: OrganisationConsequenceRevision;
  readonly requestId: RequestId;
}

export type ChangeOrganisationRoleResult = ActionResult<{
  readonly member: OrganisationMemberDto;
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
}>;

export interface RemoveOrganisationMemberCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly memberId: string;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly expectedConsequenceRevision: OrganisationConsequenceRevision;
  readonly requestId: RequestId;
}

export type RemoveOrganisationMemberResult = ActionResult<{
  readonly removedMemberId: string;
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
  readonly removedAt: IsoDateTime;
}>;

export interface TransferOrganisationOwnershipCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly successorMemberId: string;
  readonly freshAuth: FreshAuthContext;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly expectedConsequenceRevision: OrganisationConsequenceRevision;
  readonly requestId: RequestId;
}

export type TransferOrganisationOwnershipResult = ActionResult<{
  readonly transferredAt: IsoDateTime;
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
}>;

export interface RequestOrganisationDeletionCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly freshAuth: FreshAuthContext;
  readonly expectedAggregateVersion: OrganisationAggregateVersion;
  readonly expectedConsequenceRevision: OrganisationConsequenceRevision;
  readonly requestId: RequestId;
}

export type RequestOrganisationDeletionResult = ActionResult<{
  readonly disposition: "scheduled" | "blocked";
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
  readonly reasonCode?: string;
}>;

/** Internal acceptance input; the transaction derives organisation from invitation. */
export interface AcceptOrganisationInvitationCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly invitationId: string;
  readonly memberId: string;
  readonly requestId: RequestId;
}

export type AcceptOrganisationInvitationResult = ActionResult<{
  readonly disposition: "accepted" | "already_accepted";
  readonly member: OrganisationMemberDto;
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
}>;
