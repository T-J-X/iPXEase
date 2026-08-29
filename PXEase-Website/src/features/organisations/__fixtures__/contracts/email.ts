/** Compile-only W05 email-intent double. Never imported by production code. */
export interface EmailIntent {
  readonly kind:
    | "organisation_invitation_accepted"
    | "organisation_invitation_created"
    | "organisation_invitation_revoked"
    | "organisation_member_removed"
    | "organisation_member_role_changed"
    | "organisation_ownership_transferred";
}
