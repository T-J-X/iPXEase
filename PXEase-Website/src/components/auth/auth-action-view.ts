import type { SafeFieldErrorCode } from "@/lib/security/safe-problem";

export const authFieldNames = [
  "name",
  "email",
  "password",
  "confirmPassword",
  "code",
  "recoveryCode",
  "acceptTerms",
  "savedRecoveryCodes",
] as const;

export type AuthFieldName = (typeof authFieldNames)[number];

export type AuthActionView = {
  status: "idle" | "success" | "error" | "challenge";
  problem:
    | "none"
    | "validation"
    | "authentication"
    | "expired"
    | "rate-limited"
    | "challenge-required"
    | "session-expired"
    | "fresh-auth"
    | "access-denied"
    | "offline"
    | "cancelled"
    | "unavailable"
    | "unknown";
  fieldErrors: Partial<Record<AuthFieldName, string>>;
  retryAfterSeconds?: number;
};

const genericFieldIssueCopy: Record<SafeFieldErrorCode, string> = {
  required: "Complete this field.",
  invalid: "Check this value and try again.",
  too_short: "Enter the complete value.",
  too_long: "Shorten this value and try again.",
  mismatch: "Enter matching values.",
  already_used: "This one-time value can’t be used. Use another.",
  unsupported: "This value can’t be used here. Choose another.",
};

const fieldIssueOverrides: Partial<
  Record<AuthFieldName, Partial<Record<SafeFieldErrorCode, string>>>
> = {
  name: {
    invalid: "Enter the name you want to use for this account.",
    too_long: "Use no more than 100 characters.",
  },
  email: {
    invalid: "Enter an email address in the format name@example.com.",
    too_long: "Use an email address with no more than 254 characters.",
  },
  password: {
    too_short: "Use at least 12 characters.",
    too_long: "Use no more than 256 characters.",
    unsupported: "Choose a password that hasn’t appeared in a known data breach.",
  },
  confirmPassword: {
    mismatch: "Enter the same new password in both fields.",
  },
  code: {
    invalid: "Enter the complete current code and try again.",
    too_short: "Enter the complete current code.",
  },
  recoveryCode: {
    already_used: "That recovery code can’t be used. Use another.",
    invalid: "Enter a complete saved recovery code and try again.",
    too_short: "Enter the complete saved recovery code.",
  },
  acceptTerms: {
    required: "Confirm the terms and privacy notice to continue.",
  },
  savedRecoveryCodes: {
    required: "Confirm that you saved the recovery codes before continuing.",
  },
};

const problemCodes: Record<string, AuthActionView["problem"]> = {
  invalid_request: "unknown",
  validation_failed: "validation",
  authentication_required: "authentication",
  session_expired: "session-expired",
  fresh_auth_required: "fresh-auth",
  mfa_required: "challenge-required",
  access_denied: "access-denied",
  resource_unavailable: "access-denied",
  rate_limited: "rate-limited",
  temporarily_unavailable: "unavailable",
  internal_error: "unknown",
  conflict: "unknown",
};

const actionStates: Record<string, AuthActionView["problem"]> = {
  validation_error: "validation",
  authentication_required: "authentication",
  session_expired: "session-expired",
  fresh_auth_required: "fresh-auth",
  mfa_required: "challenge-required",
  access_denied: "access-denied",
  rate_limited: "rate-limited",
  conflict: "unknown",
  cancelled: "cancelled",
  unavailable: "unavailable",
  error: "unknown",
};

const fieldErrorCodeSet = new Set<string>(Object.keys(genericFieldIssueCopy));
const retryAfterSecondsFormatter = new Intl.NumberFormat("en-GB");

function isSafeFieldErrorCode(value: string): value is SafeFieldErrorCode {
  return fieldErrorCodeSet.has(value);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function normaliseFieldErrors(value: unknown): Partial<Record<AuthFieldName, string>> {
  if (!isRecord(value)) {
    return {};
  }

  const fieldErrors: Partial<Record<AuthFieldName, string>> = {};

  for (const field of authFieldNames) {
    const issue = value[field];
    const issueCode = Array.isArray(issue) ? issue[0] : issue;
    if (typeof issueCode !== "string") {
      continue;
    }

    if (!isSafeFieldErrorCode(issueCode)) {
      continue;
    }

    const copy = fieldIssueOverrides[field]?.[issueCode] ?? genericFieldIssueCopy[issueCode];
    if (copy) {
      fieldErrors[field] = copy;
    }
  }

  return fieldErrors;
}

function normaliseRetryAfter(value: unknown): number | undefined {
  if (typeof value !== "number" || !Number.isFinite(value)) {
    return undefined;
  }

  const seconds = Math.ceil(value);
  return seconds >= 1 && seconds <= 3_600 ? seconds : undefined;
}

/**
 * W13 action responses cross a trust boundary. This mapper accepts only the
 * closed display contract and deliberately ignores raw messages, URLs, tokens,
 * vendor payloads, and unknown fields.
 *
 * ASVS V13.4 / V16.5: unexpected and security-sensitive errors stay generic.
 * ASVS V6.3.8: authentication, registration, and recovery copy cannot reveal
 * whether an account or factor exists.
 */
export function normaliseAuthActionResult(value: unknown): AuthActionView {
  if (!isRecord(value)) {
    return { status: "idle", problem: "none", fieldErrors: {} };
  }

  if (value.state === "success") {
    return { status: "success", problem: "none", fieldErrors: {} };
  }

  const fieldErrors = normaliseFieldErrors(value.fieldErrors);
  const problemValue = isRecord(value.problem) ? value.problem : undefined;
  const problemCode = typeof problemValue?.code === "string" ? problemValue.code : undefined;
  const stateProblem = typeof value.state === "string" ? actionStates[value.state] : undefined;
  const problem =
    problemCode !== undefined
      ? (problemCodes[problemCode] ?? "unknown")
      : stateProblem !== undefined
        ? stateProblem
        : Object.keys(fieldErrors).length > 0
          ? "validation"
          : "unknown";
  const retryAfterSeconds = normaliseRetryAfter(
    problemValue?.retryAfterSeconds ?? value.retryAfterSeconds,
  );

  return {
    status:
      value.state === "mfa_required" || problem === "challenge-required" ? "challenge" : "error",
    problem,
    fieldErrors,
    ...(retryAfterSeconds === undefined ? {} : { retryAfterSeconds }),
  };
}

export function authProblemCopy(view: AuthActionView): string | undefined {
  switch (view.problem) {
    case "none":
      return undefined;
    case "validation":
      return "Check the highlighted fields and try again.";
    case "authentication":
      return "We couldn’t complete that sign-in. Check your details or try another sign-in method.";
    case "expired":
      return "This secure step is no longer valid. Start the recovery process again.";
    case "rate-limited":
      return view.retryAfterSeconds
        ? `Too many attempts. Try again in ${retryAfterSecondsFormatter.format(view.retryAfterSeconds)} seconds.`
        : "Too many attempts. Wait a moment, then try again.";
    case "challenge-required":
      return "One more security check is required. Complete it, then submit again.";
    case "session-expired":
      return "Your secure session ended. Sign in, then try the action again.";
    case "fresh-auth":
      return "Confirm your sign-in again before changing account security.";
    case "access-denied":
      return "You don’t have permission to complete this action.";
    case "offline":
      return "You appear to be offline. Reconnect, then try again.";
    case "cancelled":
      return "The secure prompt was closed. Try again or use another sign-in method.";
    case "unavailable":
      return "Account access is temporarily unavailable. Your details weren’t changed.";
    case "unknown":
      return "We couldn’t complete that action safely. Try again or use the recovery option on this page.";
    default:
      return undefined;
  }
}
