// cspell:words Miyuki
// Synthetic React Email preview data. Never import this module in production.
import { createEmailLinkBuilder } from "../src/features/email/links/safe-email-links";
import type {
  EmailTemplateId,
  EmailTemplatePayloads,
  EmailTemplateRequest,
} from "../src/features/email/templates/template-types";

const previewNow = new Date("2026-08-29T09:00:00.000Z");
const previewOrigin = "https://preview.ipxease.example.invalid";
const previewToken = "preview_only_token_0123456789abcdef0123456789abcdef";

const links = createEmailLinkBuilder({
  canonicalOrigin: previewOrigin,
  allowedOrigins: [previewOrigin],
  actionPaths: {
    verify_email: "/auth/verify-email",
    reset_password: "/auth/reset-password",
    confirm_email_change: "/auth/confirm-email-change",
    accept_organisation_invitation: "/account/organisation/invitations/accept",
    manage_billing: "/account/billing/manage",
    download_release: "/account/downloads/authorise",
    confirm_marketing_opt_in: "/email/preferences/confirm",
  },
  navigationPaths: {
    account_billing: "/account/billing",
    account_devices: "/account/devices",
    account_downloads: "/account/downloads",
    account_licences: "/account/licences",
    account_organisation: "/account/organisation",
    account_security: "/account/security",
    marketing_preferences: "/account/email-preferences",
    release_notes: "/release-notes/current",
    support: "/support",
  },
});

const action = (purpose: Parameters<typeof links.action>[0]["purpose"], lifetimeMs: number) =>
  links.action({
    purpose,
    token: previewToken,
    singleUse: true,
    issuedAt: previewNow,
    now: previewNow,
    expiresAt: new Date(previewNow.getTime() + lifetimeMs),
  });

const security = {
  recipientDisplayName: "Miyuki García",
  occurredAtLabel: "29 August 2026 at 10:00 BST",
  securityUrl: links.navigation("account_security"),
  supportUrl: links.navigation("support"),
} as const;

const account = {
  recipientDisplayName: "Miyuki García",
  accountUrl: links.navigation("account_licences"),
} as const;

export const PREVIEW_PAYLOADS = {
  email_verification_requested: {
    recipientDisplayName: "Miyuki García",
    actionUrl: action("verify_email", 24 * 60 * 60 * 1_000),
    expiresAtLabel: "30 August 2026 at 10:00 BST",
  },
  password_reset_requested: {
    recipientDisplayName: "Miyuki García",
    actionUrl: action("reset_password", 30 * 60 * 1_000),
    expiresAtLabel: "29 August 2026 at 10:30 BST",
  },
  password_reset_completed: security,
  password_changed: security,
  email_change_requested: {
    recipientDisplayName: "Miyuki García",
    actionUrl: action("confirm_email_change", 30 * 60 * 1_000),
    expiresAtLabel: "29 August 2026 at 10:30 BST",
  },
  email_changed: security,
  passkey_added: security,
  passkey_removed: security,
  mfa_enabled: security,
  mfa_disabled: security,
  recovery_codes_regenerated: security,
  recovery_code_used: security,
  suspicious_sign_in: security,
  sessions_revoked: security,
  organisation_invitation_created: {
    recipientDisplayName: "Miyuki García",
    actionUrl: action("accept_organisation_invitation", 7 * 24 * 60 * 60 * 1_000),
    expiresAtLabel: "5 September 2026 at 10:00 BST",
  },
  organisation_invitation_accepted: account,
  organisation_invitation_revoked: account,
  organisation_member_role_changed: {
    recipientDisplayName: "Miyuki García",
    occurredAtLabel: "29 August 2026 at 10:00 BST",
    reviewUrl: links.navigation("account_organisation"),
    supportUrl: links.navigation("support"),
  },
  organisation_member_removed: {
    recipientDisplayName: "Miyuki García",
    occurredAtLabel: "29 August 2026 at 10:00 BST",
    reviewUrl: links.navigation("account_security"),
    supportUrl: links.navigation("support"),
  },
  organisation_ownership_transferred: {
    recipientDisplayName: "Miyuki García",
    occurredAtLabel: "29 August 2026 at 10:00 BST",
    recipientRole: "new_owner",
    reviewUrl: links.navigation("account_organisation"),
    supportUrl: links.navigation("support"),
  },
  purchase_confirmed: {
    recipientDisplayName: "Miyuki García",
    billingUrl: links.navigation("account_billing"),
    occurredAtLabel: "29 August 2026 at 10:00 BST",
    offerLabel: "IPXEase Personal annual subscription",
    totalLabel: "£120.00 including applicable tax",
  },
  licence_provisioning_delayed: {
    ...account,
    supportUrl: links.navigation("support"),
  },
  licence_provisioned: account,
  subscription_renewal_upcoming: {
    recipientDisplayName: "Miyuki García",
    accountUrl: links.navigation("account_billing"),
    renewalDateLabel: "29 August 2027",
  },
  subscription_renewed: {
    recipientDisplayName: "Miyuki García",
    billingUrl: links.navigation("account_billing"),
    occurredAtLabel: "29 August 2026 at 10:00 BST",
    totalLabel: "£120.00 including applicable tax",
  },
  subscription_past_due: {
    recipientDisplayName: "Miyuki García",
    accountUrl: links.navigation("account_billing"),
  },
  subscription_cancellation_scheduled: {
    recipientDisplayName: "Miyuki García",
    accountUrl: links.navigation("account_billing"),
    accessUntilLabel: "29 August 2027 at 23:59 BST",
  },
  subscription_cancelled: {
    recipientDisplayName: "Miyuki García",
    accountUrl: links.navigation("account_billing"),
  },
  refund_processed: {
    recipientDisplayName: "Miyuki García",
    billingUrl: links.navigation("account_billing"),
    occurredAtLabel: "29 August 2026 at 10:00 BST",
    amountLabel: "£120.00",
  },
  licence_rotated: account,
  licence_revoked: {
    ...account,
    supportUrl: links.navigation("support"),
  },
  device_activated: security,
  device_deactivated: security,
  release_available: {
    recipientDisplayName: "Miyuki García",
    releaseNotesUrl: links.navigation("release_notes"),
    versionLabel: "IPXEase 1.4.0",
  },
  download_ready: {
    recipientDisplayName: "Miyuki García",
    actionUrl: action("download_release", 10 * 60 * 1_000),
    expiresAtLabel: "29 August 2026 at 10:10 BST",
    versionLabel: "IPXEase 1.4.0",
  },
  release_recalled: {
    recipientDisplayName: "Miyuki García",
    downloadsUrl: links.navigation("account_downloads"),
    supportUrl: links.navigation("support"),
    versionLabel: "IPXEase 1.3.9",
  },
  support_request_acknowledged: {
    recipientDisplayName: "Miyuki García",
    supportReference: "SUPPORT-2026-0042",
    supportUrl: links.navigation("support"),
  },
  marketing_double_opt_in_requested: {
    recipientDisplayName: "Miyuki García",
    actionUrl: action("confirm_marketing_opt_in", 24 * 60 * 60 * 1_000),
    expiresAtLabel: "30 August 2026 at 10:00 BST",
    preferencesUrl: links.navigation("marketing_preferences"),
  },
  marketing_preference_confirmed: {
    recipientDisplayName: "Miyuki García",
    preferencesUrl: links.navigation("marketing_preferences"),
  },
} as const satisfies Readonly<EmailTemplatePayloads>;

export function previewRequest<TemplateId extends EmailTemplateId>(
  templateId: TemplateId,
): { readonly templateId: TemplateId; readonly payload: EmailTemplatePayloads[TemplateId] } {
  return {
    templateId,
    payload: PREVIEW_PAYLOADS[templateId],
  };
}

export function allPreviewRequests(): readonly EmailTemplateRequest[] {
  return [
    previewRequest("email_verification_requested"),
    previewRequest("password_reset_requested"),
    previewRequest("password_reset_completed"),
    previewRequest("password_changed"),
    previewRequest("email_change_requested"),
    previewRequest("email_changed"),
    previewRequest("passkey_added"),
    previewRequest("passkey_removed"),
    previewRequest("mfa_enabled"),
    previewRequest("mfa_disabled"),
    previewRequest("recovery_codes_regenerated"),
    previewRequest("recovery_code_used"),
    previewRequest("suspicious_sign_in"),
    previewRequest("sessions_revoked"),
    previewRequest("organisation_invitation_created"),
    previewRequest("organisation_invitation_accepted"),
    previewRequest("organisation_invitation_revoked"),
    previewRequest("organisation_member_role_changed"),
    previewRequest("organisation_member_removed"),
    previewRequest("organisation_ownership_transferred"),
    previewRequest("purchase_confirmed"),
    previewRequest("licence_provisioning_delayed"),
    previewRequest("licence_provisioned"),
    previewRequest("subscription_renewal_upcoming"),
    previewRequest("subscription_renewed"),
    previewRequest("subscription_past_due"),
    previewRequest("subscription_cancellation_scheduled"),
    previewRequest("subscription_cancelled"),
    previewRequest("refund_processed"),
    previewRequest("licence_rotated"),
    previewRequest("licence_revoked"),
    previewRequest("device_activated"),
    previewRequest("device_deactivated"),
    previewRequest("release_available"),
    previewRequest("download_ready"),
    previewRequest("release_recalled"),
    previewRequest("support_request_acknowledged"),
    previewRequest("marketing_double_opt_in_requested"),
    previewRequest("marketing_preference_confirmed"),
  ];
}
