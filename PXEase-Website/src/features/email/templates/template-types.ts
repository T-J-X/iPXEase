import type { SafeEmailUrl } from "../model/delivery";

interface BaseTemplatePayload {
  readonly recipientDisplayName?: string;
}

interface TimedActionPayload extends BaseTemplatePayload {
  readonly actionUrl: SafeEmailUrl;
  readonly expiresAtLabel: string;
}

interface AccountPayload extends BaseTemplatePayload {
  readonly accountUrl: SafeEmailUrl;
}

interface SecurityNotificationPayload extends BaseTemplatePayload {
  readonly occurredAtLabel: string;
  readonly securityUrl: SafeEmailUrl;
  readonly supportUrl: SafeEmailUrl;
}

interface OrganisationSecurityNotificationPayload extends BaseTemplatePayload {
  readonly occurredAtLabel: string;
  readonly reviewUrl: SafeEmailUrl;
  readonly supportUrl: SafeEmailUrl;
}

interface BillingNotificationPayload extends BaseTemplatePayload {
  readonly billingUrl: SafeEmailUrl;
  readonly occurredAtLabel: string;
}

export interface EmailTemplatePayloads {
  readonly email_verification_requested: TimedActionPayload;
  readonly password_reset_requested: TimedActionPayload;
  readonly password_reset_completed: SecurityNotificationPayload;
  readonly password_changed: SecurityNotificationPayload;
  readonly email_change_requested: TimedActionPayload;
  readonly email_changed: SecurityNotificationPayload;
  readonly passkey_added: SecurityNotificationPayload;
  readonly passkey_removed: SecurityNotificationPayload;
  readonly mfa_enabled: SecurityNotificationPayload;
  readonly mfa_disabled: SecurityNotificationPayload;
  readonly recovery_codes_regenerated: SecurityNotificationPayload;
  readonly recovery_code_used: SecurityNotificationPayload;
  readonly suspicious_sign_in: SecurityNotificationPayload;
  readonly sessions_revoked: SecurityNotificationPayload;
  readonly organisation_invitation_created: TimedActionPayload;
  readonly organisation_invitation_accepted: AccountPayload;
  readonly organisation_invitation_revoked: AccountPayload;
  readonly organisation_member_role_changed: OrganisationSecurityNotificationPayload;
  readonly organisation_member_removed: OrganisationSecurityNotificationPayload;
  readonly organisation_ownership_transferred: OrganisationSecurityNotificationPayload & {
    readonly recipientRole: "previous_owner" | "new_owner";
  };
  readonly purchase_confirmed: BillingNotificationPayload & {
    readonly offerLabel: string;
    readonly totalLabel?: string;
  };
  readonly licence_provisioning_delayed: AccountPayload & {
    readonly supportUrl: SafeEmailUrl;
  };
  readonly licence_provisioned: AccountPayload;
  readonly subscription_renewal_upcoming: AccountPayload & {
    readonly renewalDateLabel: string;
  };
  readonly subscription_renewed: BillingNotificationPayload & {
    readonly totalLabel?: string;
  };
  readonly subscription_past_due: AccountPayload;
  readonly subscription_cancellation_scheduled: AccountPayload & {
    readonly accessUntilLabel: string;
  };
  readonly subscription_cancelled: AccountPayload;
  readonly refund_processed: BillingNotificationPayload & {
    readonly amountLabel?: string;
  };
  readonly licence_rotated: AccountPayload;
  readonly licence_revoked: AccountPayload & {
    readonly supportUrl: SafeEmailUrl;
  };
  readonly device_activated: SecurityNotificationPayload;
  readonly device_deactivated: SecurityNotificationPayload;
  readonly release_available: BaseTemplatePayload & {
    readonly releaseNotesUrl: SafeEmailUrl;
    readonly versionLabel: string;
  };
  readonly download_ready: TimedActionPayload & {
    readonly versionLabel: string;
  };
  readonly release_recalled: BaseTemplatePayload & {
    readonly downloadsUrl: SafeEmailUrl;
    readonly supportUrl: SafeEmailUrl;
    readonly versionLabel: string;
  };
  readonly support_request_acknowledged: BaseTemplatePayload & {
    readonly supportReference: string;
    readonly supportUrl: SafeEmailUrl;
  };
  readonly marketing_double_opt_in_requested: TimedActionPayload & {
    readonly preferencesUrl: SafeEmailUrl;
  };
  readonly marketing_preference_confirmed: BaseTemplatePayload & {
    readonly preferencesUrl: SafeEmailUrl;
  };
}

export type EmailTemplateId = keyof EmailTemplatePayloads;

export type EmailTemplateRequest = {
  readonly [TemplateId in EmailTemplateId]: {
    readonly templateId: TemplateId;
    readonly payload: EmailTemplatePayloads[TemplateId];
  };
}[EmailTemplateId];

export const EMAIL_TEMPLATE_IDS = [
  "email_verification_requested",
  "password_reset_requested",
  "password_reset_completed",
  "password_changed",
  "email_change_requested",
  "email_changed",
  "passkey_added",
  "passkey_removed",
  "mfa_enabled",
  "mfa_disabled",
  "recovery_codes_regenerated",
  "recovery_code_used",
  "suspicious_sign_in",
  "sessions_revoked",
  "organisation_invitation_created",
  "organisation_invitation_accepted",
  "organisation_invitation_revoked",
  "organisation_member_role_changed",
  "organisation_member_removed",
  "organisation_ownership_transferred",
  "purchase_confirmed",
  "licence_provisioning_delayed",
  "licence_provisioned",
  "subscription_renewal_upcoming",
  "subscription_renewed",
  "subscription_past_due",
  "subscription_cancellation_scheduled",
  "subscription_cancelled",
  "refund_processed",
  "licence_rotated",
  "licence_revoked",
  "device_activated",
  "device_deactivated",
  "release_available",
  "download_ready",
  "release_recalled",
  "support_request_acknowledged",
  "marketing_double_opt_in_requested",
  "marketing_preference_confirmed",
] as const satisfies readonly EmailTemplateId[];
