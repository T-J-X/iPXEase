import type { EmailAction, EmailCopy, EmailDetail, SafeEmailUrl } from "../model/delivery";
import { optionalRecipientName, safeInlineText } from "../security/presentation-values";
import type {
  EmailTemplateId,
  EmailTemplatePayloads,
  EmailTemplateRequest,
} from "./template-types";

type TemplateBuilder<TemplateId extends EmailTemplateId> = (
  payload: EmailTemplatePayloads[TemplateId],
) => EmailCopy;

type TemplateBuilders = {
  readonly [TemplateId in EmailTemplateId]: TemplateBuilder<TemplateId>;
};

const templates = {
  email_verification_requested: (payload) =>
    actionEmail(payload, {
      subject: "Confirm your email for IPXEase",
      preheader: "Confirm this email address to finish setting up your IPXEase account.",
      heading: "Confirm your email",
      paragraphs: [
        "Use the secure link below to confirm this email address.",
        "If you did not start this request, you can ignore this message.",
      ],
      actionLabel: "Confirm email address",
    }),
  password_reset_requested: (payload) =>
    actionEmail(payload, {
      subject: "Reset your IPXEase password",
      preheader: "Use this time-limited link to set a new IPXEase password.",
      heading: "Reset your password",
      paragraphs: [
        "Use the secure link below to choose a new password.",
        "The link works once. If you did not request it, you can ignore this message and your password will stay unchanged.",
      ],
      actionLabel: "Reset password",
    }),
  password_reset_completed: (payload) =>
    securityEmail(payload, {
      subject: "Your IPXEase password was reset",
      preheader: "Review this completed security change if you did not make it.",
      heading: "Password reset completed",
      paragraphs: [
        "The password for your IPXEase account was reset.",
        "If this was you, no action is needed. If not, review your account security now and contact support.",
      ],
    }),
  password_changed: (payload) =>
    securityEmail(payload, {
      subject: "Your IPXEase password changed",
      preheader: "Review this security change if you did not make it.",
      heading: "Password changed",
      paragraphs: [
        "The password for your IPXEase account changed.",
        "If this was you, no action is needed. If not, review your account security now and contact support.",
      ],
    }),
  email_change_requested: (payload) =>
    actionEmail(payload, {
      subject: "Confirm your new IPXEase email",
      preheader: "Use this time-limited link to confirm an email address change.",
      heading: "Confirm the email change",
      paragraphs: [
        "Use the secure link below to confirm this email address for your IPXEase account.",
        "If you did not request this change, do not use the link. Review your account security instead.",
      ],
      actionLabel: "Confirm email change",
    }),
  email_changed: (payload) =>
    securityEmail(payload, {
      subject: "Your IPXEase email changed",
      preheader: "Review this account change if you did not make it.",
      heading: "Email address changed",
      paragraphs: [
        "The email address used by your IPXEase account changed.",
        "If this was you, no action is needed. If not, review your account security now and contact support.",
      ],
    }),
  passkey_added: (payload) =>
    securityEmail(
      payload,
      securityCopy("A passkey was added", "A passkey was added to your IPXEase account."),
    ),
  passkey_removed: (payload) =>
    securityEmail(
      payload,
      securityCopy("A passkey was removed", "A passkey was removed from your IPXEase account."),
    ),
  mfa_enabled: (payload) =>
    securityEmail(
      payload,
      securityCopy(
        "Two-step verification is on",
        "Two-step verification was enabled for your IPXEase account.",
      ),
    ),
  mfa_disabled: (payload) =>
    securityEmail(
      payload,
      securityCopy(
        "Two-step verification is off",
        "Two-step verification was disabled for your IPXEase account.",
      ),
    ),
  recovery_codes_regenerated: (payload) =>
    securityEmail(payload, {
      ...securityCopy(
        "Recovery codes were replaced",
        "A new set of recovery codes was created for your IPXEase account.",
      ),
      preheader:
        "Previous recovery codes no longer work. This email does not contain the new codes.",
    }),
  recovery_code_used: (payload) =>
    securityEmail(payload, {
      ...securityCopy(
        "A recovery code was used",
        "A one-time recovery code was used to access your IPXEase account.",
      ),
      preheader: "Review this sign-in if you did not use a recovery code.",
    }),
  suspicious_sign_in: (payload) =>
    securityEmail(payload, {
      subject: "Review an IPXEase sign-in",
      preheader: "Review recent account activity and secure your account if needed.",
      heading: "Review this sign-in",
      paragraphs: [
        "IPXEase noticed a sign-in that may need your attention. This message does not include location, network or device details.",
        "If this was you, no action is needed. If not, review your account security now and contact support.",
      ],
    }),
  sessions_revoked: (payload) =>
    securityEmail(payload, {
      subject: "IPXEase sessions were signed out",
      preheader: "Review this security action if you did not make it.",
      heading: "Sessions signed out",
      paragraphs: [
        "One or more IPXEase sessions were signed out.",
        "If this was you, no action is needed. If not, review your account security now and contact support.",
      ],
    }),
  organisation_invitation_created: (payload) =>
    actionEmail(payload, {
      subject: "You have an IPXEase organisation invitation",
      preheader: "Sign in to review a time-limited organisation invitation.",
      heading: "Review your invitation",
      paragraphs: [
        "You have been invited to an IPXEase organisation. Sign in before accepting so IPXEase can apply the right account controls.",
        "Private organisation details are available only after you sign in. If you were not expecting this, ignore the invitation.",
      ],
      actionLabel: "Review invitation",
    }),
  organisation_invitation_accepted: (payload) =>
    accountEmail(payload, {
      subject: "IPXEase organisation invitation accepted",
      preheader: "An organisation membership change was completed.",
      heading: "Invitation accepted",
      paragraphs: [
        "An organisation invitation was accepted.",
        "Sign in to IPXEase to review the membership. Private organisation details are not included in this message.",
      ],
      actionLabel: "Review organisation",
    }),
  organisation_invitation_revoked: (payload) =>
    accountEmail(payload, {
      subject: "IPXEase organisation invitation withdrawn",
      preheader: "An organisation invitation is no longer available.",
      heading: "Invitation withdrawn",
      paragraphs: [
        "An organisation invitation was withdrawn or expired.",
        "Sign in to IPXEase if you need to review your current organisation access.",
      ],
      actionLabel: "Review organisation access",
    }),
  organisation_member_role_changed: (payload) =>
    organisationSecurityEmail(
      payload,
      {
        subject: "Your IPXEase organisation role changed",
        preheader: "Review this organisation access change if you did not expect it.",
        heading: "Organisation role changed",
        paragraphs: [
          "Your role in an IPXEase organisation changed.",
          "Sign in to review your current access. The organisation name and role are not included in this message.",
        ],
      },
      "Review organisation access",
    ),
  organisation_member_removed: (payload) =>
    organisationSecurityEmail(
      payload,
      {
        subject: "Your IPXEase organisation access changed",
        preheader: "Review this completed organisation access change if you did not expect it.",
        heading: "Organisation access removed",
        paragraphs: [
          "Your account was removed from an IPXEase organisation.",
          "If you did not expect this, review your account security now and contact support. Private organisation details are not included in this message.",
        ],
      },
      "Review account security",
    ),
  organisation_ownership_transferred: (payload) =>
    organisationSecurityEmail(
      payload,
      {
        subject: "IPXEase organisation ownership changed",
        preheader: "Review this completed ownership change if you did not expect it.",
        heading: "Organisation ownership changed",
        paragraphs: [
          payload.recipientRole === "new_owner"
            ? "Your account became the owner of an IPXEase organisation."
            : "Your account is no longer the owner of an IPXEase organisation.",
          "Sign in to review your current access. The organisation name is not included in this message.",
        ],
      },
      "Review organisation access",
    ),
  purchase_confirmed: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "IPXEase purchase confirmed",
      preheader: "Payment was confirmed. Licence provisioning is handled separately.",
      heading: "Purchase confirmed",
      paragraphs: [
        "Payment was confirmed. This message is not proof that a licence or download is ready.",
        "IPXEase will send a separate update when provisioning completes.",
      ],
    }),
    details: compactDetails([
      ["Offer", payload.offerLabel],
      ["Total", payload.totalLabel],
      ["Confirmed", payload.occurredAtLabel],
    ]),
    primaryAction: action("Review billing", payload.billingUrl),
  }),
  licence_provisioning_delayed: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "Your IPXEase licence is still being prepared",
      preheader: "Payment is recorded, but licence provisioning needs more time.",
      heading: "Provisioning is taking longer",
      paragraphs: [
        "Your purchase is recorded, but IPXEase has not finished provisioning the licence.",
        "Do not purchase again. Review your account for status or contact support if the delay continues.",
      ],
    }),
    primaryAction: action("Review licence status", payload.accountUrl),
    secondaryAction: action("Contact IPXEase support", payload.supportUrl),
  }),
  licence_provisioned: (payload) =>
    accountEmail(payload, {
      subject: "Your IPXEase licence is ready",
      preheader: "Sign in to view your licence and eligible downloads securely.",
      heading: "Licence ready",
      paragraphs: [
        "Your IPXEase licence is ready.",
        "For security, the licence key is not included in this message. Sign in to view licence and download details.",
      ],
      actionLabel: "View licence",
    }),
  subscription_renewal_upcoming: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "Your IPXEase renewal is coming up",
      preheader: "Review the renewal date and billing settings in your account.",
      heading: "Renewal coming up",
      paragraphs: [
        "Your IPXEase subscription is scheduled to renew.",
        "Review billing settings in your account. Payment method details are not included in this message.",
      ],
    }),
    details: compactDetails([["Renewal date", payload.renewalDateLabel]]),
    primaryAction: action("Review billing", payload.accountUrl),
  }),
  subscription_renewed: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "Your IPXEase subscription renewed",
      preheader: "Your renewal was confirmed.",
      heading: "Subscription renewed",
      paragraphs: ["Your IPXEase subscription renewal was confirmed."],
    }),
    details: compactDetails([
      ["Total", payload.totalLabel],
      ["Confirmed", payload.occurredAtLabel],
    ]),
    primaryAction: action("Review billing", payload.billingUrl),
  }),
  subscription_past_due: (payload) =>
    accountEmail(payload, {
      subject: "Action needed for IPXEase billing",
      preheader: "Review billing to avoid an interruption after any applicable grace period.",
      heading: "Review your billing",
      paragraphs: [
        "IPXEase could not confirm the latest subscription payment.",
        "Review billing in your account. This message does not include payment method details or ask you to send payment information by email.",
      ],
      actionLabel: "Review billing",
    }),
  subscription_cancellation_scheduled: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "IPXEase cancellation scheduled",
      preheader: "Your subscription remains active until the shown access date.",
      heading: "Cancellation scheduled",
      paragraphs: [
        "Your IPXEase subscription is scheduled to end. It has not ended yet.",
        "Review billing if you need to change the cancellation before the access period ends.",
      ],
    }),
    details: compactDetails([["Access scheduled until", payload.accessUntilLabel]]),
    primaryAction: action("Review billing", payload.accountUrl),
  }),
  subscription_cancelled: (payload) =>
    accountEmail(payload, {
      subject: "Your IPXEase subscription ended",
      preheader: "Your scheduled subscription cancellation is complete.",
      heading: "Subscription ended",
      paragraphs: [
        "Your IPXEase subscription has ended.",
        "Sign in to review current access and billing history.",
      ],
      actionLabel: "Review account",
    }),
  refund_processed: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "Your IPXEase refund was processed",
      preheader: "A refund was recorded. Bank processing time may still apply.",
      heading: "Refund processed",
      paragraphs: [
        "IPXEase recorded a refund. Your bank or payment provider may need additional time to show it.",
        "Payment method details are not included in this message.",
      ],
    }),
    details: compactDetails([
      ["Amount", payload.amountLabel],
      ["Processed", payload.occurredAtLabel],
    ]),
    primaryAction: action("Review billing history", payload.billingUrl),
  }),
  licence_rotated: (payload) =>
    accountEmail(payload, {
      subject: "Your IPXEase licence changed",
      preheader: "A licence rotation completed. The replacement key is not in this email.",
      heading: "Licence rotated",
      paragraphs: [
        "Your IPXEase licence was rotated and the previous key no longer works.",
        "For security, no licence key is included. Sign in to review the current licence.",
      ],
      actionLabel: "Review licence",
    }),
  licence_revoked: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "Your IPXEase licence access changed",
      preheader: "Sign in to review the current licence state.",
      heading: "Licence access changed",
      paragraphs: [
        "An IPXEase licence is no longer available for use.",
        "Sign in to review the current status. Contact support if you think this is incorrect.",
      ],
    }),
    primaryAction: action("Review licence", payload.accountUrl),
    secondaryAction: action("Contact IPXEase support", payload.supportUrl),
  }),
  device_activated: (payload) =>
    securityEmail(payload, {
      subject: "A device was activated for IPXEase",
      preheader: "Review this licence activity if you did not make it.",
      heading: "Device activated",
      paragraphs: [
        "A device activation was added to your IPXEase licence. Device names and identifiers are not included in this message.",
        "If this was you, no action is needed. If not, review your account security now and contact support.",
      ],
    }),
  device_deactivated: (payload) =>
    securityEmail(payload, {
      subject: "An IPXEase device was deactivated",
      preheader: "Review this licence activity if you did not make it.",
      heading: "Device deactivated",
      paragraphs: [
        "A device activation was removed from your IPXEase licence. Device names and identifiers are not included in this message.",
        "If this was you, no action is needed. If not, review your account security now and contact support.",
      ],
    }),
  release_available: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "An IPXEase release is available",
      preheader: "Review the approved release notes before downloading.",
      heading: "Release available",
      paragraphs: [
        "An approved IPXEase release is available for eligible accounts.",
        "Release notes contain the supported version and evidence. This message does not grant download access by itself.",
      ],
    }),
    details: compactDetails([["Version", payload.versionLabel]]),
    primaryAction: action("Read release notes", payload.releaseNotesUrl),
  }),
  download_ready: (payload) => ({
    ...actionEmail(payload, {
      subject: "Your IPXEase download is ready",
      preheader: "Use this short-lived link to continue to an authorised download.",
      heading: "Download ready",
      paragraphs: [
        "Use the secure link below to continue. IPXEase will check your current entitlement before serving the file.",
        "The link works once and expires shortly. Do not forward this message.",
      ],
      actionLabel: "Download IPXEase",
    }),
    details: compactDetails([["Version", payload.versionLabel]]),
  }),
  release_recalled: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "An IPXEase release was withdrawn",
      preheader: "Stop using the withdrawn release and review current download guidance.",
      heading: "Release withdrawn",
      paragraphs: [
        "An IPXEase release was withdrawn and is no longer available for download.",
        "Review your downloads for current guidance. Contact support if you need help.",
      ],
    }),
    details: compactDetails([["Version", payload.versionLabel]]),
    primaryAction: action("Review downloads", payload.downloadsUrl),
    secondaryAction: action("Contact IPXEase support", payload.supportUrl),
  }),
  support_request_acknowledged: (payload) => ({
    ...baseCopy(payload, {
      category: "essential",
      subject: "IPXEase received your support request",
      preheader: "Keep this reference if you need to follow up.",
      heading: "Support request received",
      paragraphs: [
        "IPXEase received your support request. The submitted message and account details are not repeated here.",
        "Keep the reference below if you need to follow up.",
      ],
    }),
    details: compactDetails([["Reference", payload.supportReference]]),
    primaryAction: action("Visit IPXEase support", payload.supportUrl),
  }),
  marketing_double_opt_in_requested: (payload) => ({
    ...actionEmail(payload, {
      category: "marketing",
      subject: "Confirm IPXEase product updates",
      preheader: "Confirm that you want optional IPXEase product email.",
      heading: "Confirm product updates",
      paragraphs: [
        "Confirm that you want optional IPXEase product and release updates.",
        "This choice does not affect essential account, security, billing, licence or support messages.",
      ],
      actionLabel: "Confirm product updates",
    }),
    secondaryAction: action("Manage email preferences", payload.preferencesUrl),
  }),
  marketing_preference_confirmed: (payload) => ({
    ...baseCopy(payload, {
      category: "marketing",
      subject: "Your IPXEase email preference changed",
      preheader: "Review or change optional product email preferences at any time.",
      heading: "Email preference updated",
      paragraphs: [
        "Your optional IPXEase product email preference was updated.",
        "Essential account, security, billing, licence and support messages are managed separately.",
      ],
    }),
    primaryAction: action("Manage email preferences", payload.preferencesUrl),
  }),
} satisfies TemplateBuilders;

export function buildEmailCopy(request: EmailTemplateRequest): EmailCopy {
  switch (request.templateId) {
    case "email_verification_requested":
      return templates.email_verification_requested(request.payload);
    case "password_reset_requested":
      return templates.password_reset_requested(request.payload);
    case "password_reset_completed":
      return templates.password_reset_completed(request.payload);
    case "password_changed":
      return templates.password_changed(request.payload);
    case "email_change_requested":
      return templates.email_change_requested(request.payload);
    case "email_changed":
      return templates.email_changed(request.payload);
    case "passkey_added":
      return templates.passkey_added(request.payload);
    case "passkey_removed":
      return templates.passkey_removed(request.payload);
    case "mfa_enabled":
      return templates.mfa_enabled(request.payload);
    case "mfa_disabled":
      return templates.mfa_disabled(request.payload);
    case "recovery_codes_regenerated":
      return templates.recovery_codes_regenerated(request.payload);
    case "recovery_code_used":
      return templates.recovery_code_used(request.payload);
    case "suspicious_sign_in":
      return templates.suspicious_sign_in(request.payload);
    case "sessions_revoked":
      return templates.sessions_revoked(request.payload);
    case "organisation_invitation_created":
      return templates.organisation_invitation_created(request.payload);
    case "organisation_invitation_accepted":
      return templates.organisation_invitation_accepted(request.payload);
    case "organisation_invitation_revoked":
      return templates.organisation_invitation_revoked(request.payload);
    case "organisation_member_role_changed":
      return templates.organisation_member_role_changed(request.payload);
    case "organisation_member_removed":
      return templates.organisation_member_removed(request.payload);
    case "organisation_ownership_transferred":
      return templates.organisation_ownership_transferred(request.payload);
    case "purchase_confirmed":
      return templates.purchase_confirmed(request.payload);
    case "licence_provisioning_delayed":
      return templates.licence_provisioning_delayed(request.payload);
    case "licence_provisioned":
      return templates.licence_provisioned(request.payload);
    case "subscription_renewal_upcoming":
      return templates.subscription_renewal_upcoming(request.payload);
    case "subscription_renewed":
      return templates.subscription_renewed(request.payload);
    case "subscription_past_due":
      return templates.subscription_past_due(request.payload);
    case "subscription_cancellation_scheduled":
      return templates.subscription_cancellation_scheduled(request.payload);
    case "subscription_cancelled":
      return templates.subscription_cancelled(request.payload);
    case "refund_processed":
      return templates.refund_processed(request.payload);
    case "licence_rotated":
      return templates.licence_rotated(request.payload);
    case "licence_revoked":
      return templates.licence_revoked(request.payload);
    case "device_activated":
      return templates.device_activated(request.payload);
    case "device_deactivated":
      return templates.device_deactivated(request.payload);
    case "release_available":
      return templates.release_available(request.payload);
    case "download_ready":
      return templates.download_ready(request.payload);
    case "release_recalled":
      return templates.release_recalled(request.payload);
    case "support_request_acknowledged":
      return templates.support_request_acknowledged(request.payload);
    case "marketing_double_opt_in_requested":
      return templates.marketing_double_opt_in_requested(request.payload);
    case "marketing_preference_confirmed":
      return templates.marketing_preference_confirmed(request.payload);
    default:
      return assertNever(request);
  }
}

function assertNever(value: never): never {
  throw new Error(`Unsupported email template request: ${String(value)}`);
}

interface StaticCopy {
  readonly category?: "essential" | "marketing";
  readonly subject: string;
  readonly preheader: string;
  readonly heading: string;
  readonly paragraphs: readonly string[];
  readonly actionLabel?: string;
}

function baseCopy(
  payload: { readonly recipientDisplayName?: string },
  copy: StaticCopy & { readonly category: "essential" | "marketing" },
): EmailCopy {
  return {
    category: copy.category,
    subject: copy.subject,
    preheader: copy.preheader,
    heading: copy.heading,
    greeting: greeting(payload.recipientDisplayName),
    paragraphs: copy.paragraphs,
  };
}

function actionEmail(
  payload: {
    readonly actionUrl: SafeEmailUrl;
    readonly expiresAtLabel: string;
    readonly recipientDisplayName?: string;
  },
  copy: StaticCopy & { readonly actionLabel: string },
): EmailCopy {
  return {
    ...baseCopy(payload, { ...copy, category: copy.category ?? "essential" }),
    details: compactDetails([["Link expires", payload.expiresAtLabel]]),
    primaryAction: action(copy.actionLabel, payload.actionUrl, payload.expiresAtLabel),
  };
}

function accountEmail(
  payload: { readonly accountUrl: SafeEmailUrl; readonly recipientDisplayName?: string },
  copy: StaticCopy & { readonly actionLabel: string },
): EmailCopy {
  return {
    ...baseCopy(payload, { ...copy, category: copy.category ?? "essential" }),
    primaryAction: action(copy.actionLabel, payload.accountUrl),
  };
}

function securityEmail(
  payload: {
    readonly occurredAtLabel: string;
    readonly recipientDisplayName?: string;
    readonly securityUrl: SafeEmailUrl;
    readonly supportUrl: SafeEmailUrl;
  },
  copy: StaticCopy,
): EmailCopy {
  return {
    ...baseCopy(payload, { ...copy, category: "essential" }),
    details: compactDetails([["Time", payload.occurredAtLabel]]),
    primaryAction: action("Review account security", payload.securityUrl),
    secondaryAction: action("Contact IPXEase support", payload.supportUrl),
  };
}

function organisationSecurityEmail(
  payload: {
    readonly occurredAtLabel: string;
    readonly recipientDisplayName?: string;
    readonly reviewUrl: SafeEmailUrl;
    readonly supportUrl: SafeEmailUrl;
  },
  copy: StaticCopy,
  actionLabel: string,
): EmailCopy {
  return {
    ...baseCopy(payload, { ...copy, category: "essential" }),
    details: compactDetails([["Time", payload.occurredAtLabel]]),
    primaryAction: action(actionLabel, payload.reviewUrl),
    secondaryAction: action("Contact IPXEase support", payload.supportUrl),
  };
}

function securityCopy(heading: string, eventSentence: string): StaticCopy {
  return {
    subject: `IPXEase security: ${heading.toLowerCase()}`,
    preheader: "Review this security change if you did not make it.",
    heading,
    paragraphs: [
      eventSentence,
      "If this was you, no action is needed. If not, review your account security now and contact support.",
    ],
  };
}

function greeting(displayName: string | undefined): string {
  const name = optionalRecipientName(displayName);
  return name === undefined ? "Hello," : `Hello ${name},`;
}

function action(label: string, url: SafeEmailUrl, expiresAtLabel?: string): EmailAction {
  return {
    label,
    url,
    ...(expiresAtLabel === undefined
      ? {}
      : { expiresAtLabel: safeInlineText(expiresAtLabel, "link expiry label", 80) }),
  };
}

function compactDetails(
  values: readonly (readonly [label: string, value: string | undefined])[],
): readonly EmailDetail[] {
  return values.flatMap(([label, value]) =>
    value === undefined
      ? []
      : [
          {
            label,
            value: safeInlineText(value, `${label.toLowerCase()} detail`, 160),
          },
        ],
  );
}
