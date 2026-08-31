import type { AssignableOrganisationRole } from "../public/types";

export const ORGANISATION_PERMISSIONS = {
  create: "organisation:create",
  select: "organisation:read",
  view: "organisation:read",
  update: "organisation:update",
  invite: "members:invite",
  removeMember: "members:remove",
  changeRole: "members:role:update",
  readPrivateMemberFields: "members:private:read",
  viewInvitations: "members:private:read",
  readInvitation: "invitation:read",
  acceptInvitation: "invitation:accept",
  viewBilling: "billing:read",
  manageBilling: "billing:manage",
  viewLicence: "licence:read",
  manageDevices: "device:deactivate",
  transferOwnership: "organisation:transfer",
  deleteOrganisation: "organisation:delete",
} as const;

export type OrganisationPermission =
  (typeof ORGANISATION_PERMISSIONS)[keyof typeof ORGANISATION_PERMISSIONS];

export const ASSIGNABLE_ORGANISATION_ROLES = [
  "admin",
  "billing",
  "member",
] as const satisfies readonly AssignableOrganisationRole[];

export function isAssignableOrganisationRole(value: string): value is AssignableOrganisationRole {
  return ASSIGNABLE_ORGANISATION_ROLES.some((role) => role === value);
}

export const ORGANISATION_MEMBER_LIMIT_FLOOR = 1;
export const ORGANISATION_MEMBER_LIMIT_CEILING = 10_000;
export const ORGANISATION_ACTIVE_MAC_LIMIT_FLOOR = 0;
export const ORGANISATION_ACTIVE_MAC_LIMIT_CEILING = 100_000;

export const ORGANISATION_DELETION_UNAVAILABLE_REASON =
  "Organisation deletion is disabled until billing, licence, device, retention, and recovery consequences have an approved policy.";

export const ORGANISATION_GENERIC_ACTION_MESSAGE =
  "We could not complete that organisation action. Check your access and try again.";

export const INVITATION_GENERIC_ACTION_MESSAGE =
  "This invitation is unavailable. It may have expired, already been used, or belong to another account.";
