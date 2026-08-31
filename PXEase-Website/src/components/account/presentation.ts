import { sanitizeReturnPath } from "@/lib/security/origin";

import type {
  AccountActionResult,
  AccountEntitlementState,
  IsoDateTime,
  StepUpRequirement,
} from "./types";

export type AccountTone = "neutral" | "positive" | "warning" | "danger";

export interface EntitlementPresentation {
  readonly label: string;
  readonly summary: string;
  readonly tone: AccountTone;
  readonly nextAction: string | null;
}

export function containsAsciiControlCharacter(value: string): boolean {
  for (let index = 0; index < value.length; index += 1) {
    const code = value.charCodeAt(index);
    if (code <= 0x1f || code === 0x7f) {
      return true;
    }
  }

  return false;
}

const ENTITLEMENT_PRESENTATIONS: Readonly<
  Record<AccountEntitlementState, EntitlementPresentation>
> = {
  pending_payment: {
    label: "Payment pending",
    summary: "Payment has not been confirmed. Access has not been granted.",
    tone: "neutral",
    nextAction: "Check the payment status before trying again.",
  },
  paid_provisioning: {
    label: "Licence provisioning",
    summary: "Payment is confirmed while licence setup is still reconciling.",
    tone: "warning",
    nextAction: "Refresh the status or contact support after the stated wait.",
  },
  trial: {
    label: "Trial",
    summary: "The trial clock starts with the first successful activation.",
    tone: "positive",
    nextAction: null,
  },
  active: {
    label: "Active",
    summary: "This account currently has an active IPXEase entitlement.",
    tone: "positive",
    nextAction: null,
  },
  past_due_grace: {
    label: "Payment needs attention",
    summary: "Existing access is in a bounded grace period.",
    tone: "warning",
    nextAction: "Review billing before the grace period ends.",
  },
  cancel_scheduled: {
    label: "Cancellation scheduled",
    summary: "Access remains available until the confirmed end date.",
    tone: "warning",
    nextAction: "Review billing if you want to change this decision.",
  },
  cancelled: {
    label: "Cancelled",
    summary: "This subscription is cancelled and no longer renews.",
    tone: "neutral",
    nextAction: "Review available plans to restore subscription access.",
  },
  expired: {
    label: "Expired",
    summary: "This entitlement is no longer active.",
    tone: "neutral",
    nextAction: "Review available plans or contact support if this is unexpected.",
  },
  refunded: {
    label: "Refunded",
    summary: "The authoritative billing projection records this purchase as refunded.",
    tone: "neutral",
    nextAction: "Contact support if the refund status is unexpected.",
  },
  chargeback_hold: {
    label: "Payment under review",
    summary: "New privileged actions are paused while the payment is reviewed.",
    tone: "warning",
    nextAction: "Contact support for the next safe step.",
  },
  revoked: {
    label: "Revoked",
    summary: "This entitlement cannot currently grant product access.",
    tone: "danger",
    nextAction: "Contact support if you believe this is an error.",
  },
  manual_review: {
    label: "Manual review",
    summary: "The account state needs review before access can change.",
    tone: "warning",
    nextAction: "Use the support reference shown with this account.",
  },
};

export function getEntitlementPresentation(
  state: AccountEntitlementState,
): EntitlementPresentation {
  return ENTITLEMENT_PRESENTATIONS[state];
}

/**
 * ASVS 14.2.6 defence in depth: W14 never renders a licence summary value as a
 * key unless the producer has already masked it. A malformed or accidentally
 * raw value fails closed to a generic unavailable label.
 */
export function getSafeMaskedSecret(maskedValue: string | null): string {
  if (maskedValue === null) {
    return "Key unavailable";
  }

  const value = maskedValue.trim();
  const hasMask = /[•*]/u.test(value);
  const hasControlCharacter = containsAsciiControlCharacter(value);

  if (!hasMask || hasControlCharacter || value.length > 64) {
    return "Key unavailable";
  }

  return value;
}

/**
 * A revealed value can only enter the DOM after the gated server action has
 * returned a bounded, printable value. This is defence in depth against a
 * malformed producer response, not a substitute for the W07 action gate.
 */
export function getSafeRevealedSecret(value: string | null): string | null {
  if (value === null || value.length === 0 || value.length > 256) {
    return null;
  }

  return containsAsciiControlCharacter(value) ? null : value;
}

export function getSafeInternalPath(path: string): string | null {
  // Adapt W07's canonical same-origin sanitizer to W14's nullable link API.
  const fallback = "/account";
  const safePath = sanitizeReturnPath(path, { fallback });

  return safePath === fallback && path !== fallback ? null : safePath;
}

export function describeStepUp(requirement: StepUpRequirement): string {
  switch (requirement) {
    case "fresh_auth":
      return "Confirm your identity again to continue.";
    case "mfa":
      return "Complete multi-factor authentication to continue.";
    case "fresh_auth_and_mfa":
      return "Confirm your identity and complete multi-factor authentication to continue.";
    default:
      return unreachable(requirement);
  }
}

export function getActionAnnouncement(result: AccountActionResult<unknown> | null): string {
  if (result === null) {
    return "";
  }

  return result.state === "success" ? "" : `${result.problem.title}. ${result.problem.detail}`;
}

function unreachable(value: never): never {
  throw new Error(`Unsupported account presentation state: ${String(value)}`);
}

export function formatAccountDateTime(value: IsoDateTime | null, locale = "en-GB"): string {
  if (value === null) {
    return "Not available";
  }

  const parsed = new Date(value);
  if (Number.isNaN(parsed.getTime())) {
    return "Not available";
  }

  return new Intl.DateTimeFormat(locale, {
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    month: "short",
    year: "numeric",
    timeZoneName: "short",
  }).format(parsed);
}

export function formatBytes(value: number, locale = "en-GB"): string {
  if (!Number.isFinite(value) || value < 0) {
    return "Size unavailable";
  }

  if (value < 1_000) {
    return `${new Intl.NumberFormat(locale).format(value)} bytes`;
  }

  const units = ["kB", "MB", "GB", "TB"] as const;
  let scaled = value / 1_000;
  let unitIndex = 0;

  while (scaled >= 1_000 && unitIndex < units.length - 1) {
    scaled /= 1_000;
    unitIndex += 1;
  }

  return `${new Intl.NumberFormat(locale, {
    maximumFractionDigits: scaled >= 10 ? 1 : 2,
  }).format(scaled)} ${units[unitIndex]}`;
}
