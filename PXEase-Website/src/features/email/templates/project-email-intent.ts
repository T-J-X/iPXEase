import type { EmailIntent } from "@/contracts/email";

import type { EmailLinkBuilder } from "../links/safe-email-links";
import type { RenderedEmail } from "../model/delivery";
import { renderEmail } from "../render/render-email";
import type { EmailTemplateRequest } from "./template-types";

const EMAIL_DATE_TIME_FORMATTER = new Intl.DateTimeFormat("en-GB", {
  day: "numeric",
  month: "long",
  year: "numeric",
  hour: "2-digit",
  minute: "2-digit",
  hour12: false,
  timeZone: "Europe/London",
  timeZoneName: "short",
});

export interface ResolvedEmailActionReference {
  /** Secret value is used only to build the outgoing link and must never be logged. */
  readonly token: string;
  readonly issuedAt: Date;
}

export interface EmailActionReferenceResolver {
  resolve(reference: EmailActionReference): Promise<ResolvedEmailActionReference>;
}

export interface EmailIntentRendererDependencies {
  readonly actions: EmailActionReferenceResolver;
  readonly clock: { now(): Date };
  readonly links: EmailLinkBuilder;
}

export type RenderEmailIntent = (intent: EmailIntent) => Promise<RenderedEmail>;

export function createEmailIntentRenderer(
  dependencies: EmailIntentRendererDependencies,
): RenderEmailIntent {
  return async (intent) => renderEmail(await projectEmailIntent(intent, dependencies));
}

export async function projectEmailIntent(
  intent: EmailIntent,
  dependencies: EmailIntentRendererDependencies,
): Promise<EmailTemplateRequest> {
  const recipient =
    intent.recipient.displayName === undefined
      ? {}
      : { recipientDisplayName: intent.recipient.displayName };
  const account = (destination: Parameters<EmailLinkBuilder["navigation"]>[0]) => ({
    ...recipient,
    accountUrl: dependencies.links.navigation(destination),
  });
  const security = {
    ...recipient,
    occurredAtLabel: formatEmailDateTime(intent.occurredAt),
    securityUrl: dependencies.links.navigation("account_security"),
    supportUrl: dependencies.links.navigation("support"),
  };
  const organisationSecurity = (destination: Parameters<EmailLinkBuilder["navigation"]>[0]) => ({
    ...recipient,
    occurredAtLabel: formatEmailDateTime(intent.occurredAt),
    reviewUrl: dependencies.links.navigation(destination),
    supportUrl: dependencies.links.navigation("support"),
  });

  switch (intent.kind) {
    case "verification_requested":
      return {
        templateId: "email_verification_requested",
        payload: {
          ...recipient,
          ...(await actionPayload(intent.action, "verify_email", dependencies)),
        },
      };
    case "password_reset_requested":
      return {
        templateId: "password_reset_requested",
        payload: {
          ...recipient,
          ...(await actionPayload(intent.action, "reset_password", dependencies)),
        },
      };
    case "password_reset_completed":
      return { templateId: "password_reset_completed", payload: security };
    case "password_changed":
      return { templateId: "password_changed", payload: security };
    case "email_change_requested":
      return {
        templateId: "email_change_requested",
        payload: {
          ...recipient,
          ...(await actionPayload(intent.action, "confirm_email_change", dependencies)),
        },
      };
    case "email_change_completed":
      return { templateId: "email_changed", payload: security };
    case "passkey_added":
      return { templateId: "passkey_added", payload: security };
    case "passkey_removed":
      return { templateId: "passkey_removed", payload: security };
    case "mfa_enabled":
      return { templateId: "mfa_enabled", payload: security };
    case "mfa_disabled":
      return { templateId: "mfa_disabled", payload: security };
    case "recovery_codes_regenerated":
      return { templateId: "recovery_codes_regenerated", payload: security };
    case "recovery_code_used":
      return { templateId: "recovery_code_used", payload: security };
    case "suspicious_sign_in":
      return { templateId: "suspicious_sign_in", payload: security };
    case "sessions_revoked":
      return { templateId: "sessions_revoked", payload: security };
    case "organisation_invitation_created":
      return {
        templateId: "organisation_invitation_created",
        payload: {
          ...recipient,
          ...(await actionPayload(intent.action, "accept_organisation_invitation", dependencies)),
        },
      };
    case "organisation_invitation_accepted":
      return {
        templateId: "organisation_invitation_accepted",
        payload: account("account_organisation"),
      };
    case "organisation_invitation_revoked":
      return {
        templateId: "organisation_invitation_revoked",
        payload: account("account_organisation"),
      };
    case "organisation_member_role_changed":
      return {
        templateId: "organisation_member_role_changed",
        payload: organisationSecurity("account_organisation"),
      };
    case "organisation_member_removed":
      return {
        templateId: "organisation_member_removed",
        payload: organisationSecurity("account_security"),
      };
    case "organisation_ownership_transferred":
      return {
        templateId: "organisation_ownership_transferred",
        payload: {
          ...organisationSecurity("account_organisation"),
          recipientRole: intent.presentation.recipientRole,
        },
      };
    case "purchase_confirmed":
      return {
        templateId: "purchase_confirmed",
        payload: {
          ...recipient,
          billingUrl: dependencies.links.navigation("account_billing"),
          occurredAtLabel: formatEmailDateTime(intent.occurredAt),
          offerLabel: intent.presentation.planName,
          totalLabel: intent.presentation.totalDisplay,
        },
      };
    case "provisioning_delayed":
      return {
        templateId: "licence_provisioning_delayed",
        payload: {
          ...account("account_licences"),
          supportUrl: dependencies.links.navigation("support"),
        },
      };
    case "provisioning_completed":
      return {
        templateId: "licence_provisioned",
        payload: account("account_licences"),
      };
    case "renewal_upcoming":
      return {
        templateId: "subscription_renewal_upcoming",
        payload: {
          ...account("account_billing"),
          renewalDateLabel: intent.presentation.renewalDate,
        },
      };
    case "renewal_completed":
      return {
        templateId: "subscription_renewed",
        payload: {
          ...recipient,
          billingUrl: dependencies.links.navigation("account_billing"),
          occurredAtLabel: formatEmailDateTime(intent.occurredAt),
          totalLabel: intent.presentation.totalDisplay,
        },
      };
    case "past_due":
      return {
        templateId: "subscription_past_due",
        payload: account("account_billing"),
      };
    case "cancellation_scheduled":
      return {
        templateId: "subscription_cancellation_scheduled",
        payload: {
          ...account("account_billing"),
          accessUntilLabel: intent.presentation.accessEndsOn,
        },
      };
    case "cancellation_completed":
      return {
        templateId: "subscription_cancelled",
        payload: account("account_billing"),
      };
    case "refund":
      return {
        templateId: "refund_processed",
        payload: {
          ...recipient,
          billingUrl: dependencies.links.navigation("account_billing"),
          occurredAtLabel: formatEmailDateTime(intent.occurredAt),
          amountLabel: intent.presentation.amountDisplay,
        },
      };
    case "licence_rotated":
      return { templateId: "licence_rotated", payload: account("account_licences") };
    case "licence_revoked":
      return {
        templateId: "licence_revoked",
        payload: {
          ...account("account_licences"),
          supportUrl: dependencies.links.navigation("support"),
        },
      };
    case "device_activated":
      return { templateId: "device_activated", payload: security };
    case "device_deactivated":
      return { templateId: "device_deactivated", payload: security };
    case "release_available":
      return {
        templateId: "release_available",
        payload: {
          ...recipient,
          releaseNotesUrl: dependencies.links.navigation("release_notes"),
          versionLabel: intent.presentation.version,
        },
      };
    case "download_ready":
      return {
        templateId: "download_ready",
        payload: {
          ...recipient,
          versionLabel: intent.presentation.version,
          ...(await actionPayload(intent.action, "download_release", dependencies)),
        },
      };
    case "release_recalled":
      return {
        templateId: "release_recalled",
        payload: {
          ...recipient,
          downloadsUrl: dependencies.links.navigation("account_downloads"),
          supportUrl: dependencies.links.navigation("support"),
          versionLabel: intent.presentation.version,
        },
      };
    case "support_acknowledgement":
      return {
        templateId: "support_request_acknowledged",
        payload: {
          ...recipient,
          supportReference: intent.presentation.supportReference,
          supportUrl: dependencies.links.navigation("support"),
        },
      };
    case "marketing_double_opt_in":
      return {
        templateId: "marketing_double_opt_in_requested",
        payload: {
          ...recipient,
          preferencesUrl: dependencies.links.navigation("marketing_preferences"),
          ...(await actionPayload(intent.action, "confirm_marketing_opt_in", dependencies)),
        },
      };
    case "marketing_preference_confirmation":
      return {
        templateId: "marketing_preference_confirmed",
        payload: {
          ...recipient,
          preferencesUrl: dependencies.links.navigation("marketing_preferences"),
        },
      };
    default:
      return assertNever(intent);
  }
}

async function actionPayload(
  reference: EmailIntent["action"],
  expectedPurpose: EmailActionReference["purpose"],
  dependencies: EmailIntentRendererDependencies,
) {
  if (reference === undefined || reference.purpose !== expectedPurpose) {
    throw new EmailIntentProjectionError("Required purpose-bound action reference is missing.");
  }

  const expiresAt = parseIsoDate(reference.expiresAt, "action expiry");
  const resolved = await dependencies.actions.resolve(reference);
  return {
    actionUrl: dependencies.links.action({
      purpose: reference.purpose,
      token: resolved.token,
      singleUse: true,
      issuedAt: resolved.issuedAt,
      expiresAt,
      now: dependencies.clock.now(),
    }),
    expiresAtLabel: formatEmailDateTime(reference.expiresAt),
  };
}

type EmailActionReference = NonNullable<EmailIntent["action"]>;

function formatEmailDateTime(value: string): string {
  return EMAIL_DATE_TIME_FORMATTER.format(parseIsoDate(value, "email timestamp"));
}

function parseIsoDate(value: string, field: string): Date {
  const parsed = new Date(value);
  if (!Number.isFinite(parsed.getTime()) || parsed.toISOString() !== value) {
    throw new EmailIntentProjectionError(`${field} is not a canonical ISO timestamp.`);
  }
  return parsed;
}

function assertNever(value: never): never {
  throw new EmailIntentProjectionError(`Unsupported email intent: ${String(value)}`);
}

export class EmailIntentProjectionError extends Error {
  readonly code = "invalid_email_intent_projection";

  constructor(message: string) {
    super(message);
    this.name = "EmailIntentProjectionError";
  }
}
