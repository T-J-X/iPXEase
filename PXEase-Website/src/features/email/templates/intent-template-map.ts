import type { EmailIntent } from "@/contracts/email";

import type { EmailTemplateId } from "./template-types";

/**
 * This exhaustive map deliberately depends on W05's canonical discriminant.
 * C1 must fail type checking if a producer and a template drift apart.
 */
export const EMAIL_TEMPLATE_BY_INTENT = {
  verification_requested: "email_verification_requested",
  password_reset_requested: "password_reset_requested",
  password_reset_completed: "password_reset_completed",
  password_changed: "password_changed",
  email_change_requested: "email_change_requested",
  email_change_completed: "email_changed",
  passkey_added: "passkey_added",
  passkey_removed: "passkey_removed",
  mfa_enabled: "mfa_enabled",
  mfa_disabled: "mfa_disabled",
  recovery_codes_regenerated: "recovery_codes_regenerated",
  recovery_code_used: "recovery_code_used",
  suspicious_sign_in: "suspicious_sign_in",
  sessions_revoked: "sessions_revoked",
  organisation_invitation_created: "organisation_invitation_created",
  organisation_invitation_accepted: "organisation_invitation_accepted",
  organisation_invitation_revoked: "organisation_invitation_revoked",
  organisation_member_role_changed: "organisation_member_role_changed",
  organisation_member_removed: "organisation_member_removed",
  organisation_ownership_transferred: "organisation_ownership_transferred",
  purchase_confirmed: "purchase_confirmed",
  provisioning_delayed: "licence_provisioning_delayed",
  provisioning_completed: "licence_provisioned",
  renewal_upcoming: "subscription_renewal_upcoming",
  renewal_completed: "subscription_renewed",
  past_due: "subscription_past_due",
  cancellation_scheduled: "subscription_cancellation_scheduled",
  cancellation_completed: "subscription_cancelled",
  refund: "refund_processed",
  licence_rotated: "licence_rotated",
  licence_revoked: "licence_revoked",
  device_activated: "device_activated",
  device_deactivated: "device_deactivated",
  release_available: "release_available",
  download_ready: "download_ready",
  release_recalled: "release_recalled",
  support_acknowledgement: "support_request_acknowledged",
  marketing_double_opt_in: "marketing_double_opt_in_requested",
  marketing_preference_confirmation: "marketing_preference_confirmed",
} as const satisfies Readonly<Record<EmailIntent["kind"], EmailTemplateId>>;

export function templateIdForIntent(intent: EmailIntent): EmailTemplateId {
  return EMAIL_TEMPLATE_BY_INTENT[intent.kind];
}
