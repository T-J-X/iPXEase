/**
 * W13 consumes this policy when wiring Better Auth 1.7.2. It deliberately
 * contains no Better Auth import so W15 does not own auth runtime config.
 */
export const BETTER_AUTH_ORGANISATION_POLICY = {
  creatorRole: "owner",
  allowUnwrappedUserCreation: false,
  requireEmailVerificationOnInvitation: true,
  invitationExpiresInSeconds: 48 * 60 * 60,
  cancelPendingInvitationsOnReInvite: false,
  baseMemberLimit: 5,
  baseInvitationLimit: 5,
  teamsEnabled: false,
  dynamicRolesEnabled: false,
  deletionEnabled: false,
  publicHttpEndpoints: "deny-all",
  additionalFields: {},
  roles: {
    owner: {
      organization: ["update"],
      member: [],
      invitation: ["create", "cancel"],
    },
    admin: {
      organization: ["update"],
      member: [],
      invitation: ["create", "cancel"],
    },
    billing: {
      organization: [],
      member: [],
      invitation: [],
    },
    member: {
      organization: [],
      member: [],
      invitation: [],
    },
  },
} as const;

export type BetterAuthOrganisationPolicy = typeof BETTER_AUTH_ORGANISATION_POLICY;
