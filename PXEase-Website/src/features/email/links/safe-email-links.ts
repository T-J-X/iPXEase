import type { SafeEmailUrl } from "../model/delivery";

export const EMAIL_ACTION_MAX_AGE_MS = {
  verify_email: 24 * 60 * 60 * 1_000,
  reset_password: 30 * 60 * 1_000,
  confirm_email_change: 30 * 60 * 1_000,
  accept_organisation_invitation: 7 * 24 * 60 * 60 * 1_000,
  manage_billing: 30 * 60 * 1_000,
  download_release: 10 * 60 * 1_000,
  confirm_marketing_opt_in: 24 * 60 * 60 * 1_000,
} as const;

export type EmailActionPurpose = keyof typeof EMAIL_ACTION_MAX_AGE_MS;

const EMAIL_ACTION_PURPOSES = [
  "verify_email",
  "reset_password",
  "confirm_email_change",
  "accept_organisation_invitation",
  "manage_billing",
  "download_release",
  "confirm_marketing_opt_in",
] as const satisfies readonly EmailActionPurpose[];

export type EmailNavigationDestination =
  | "account_billing"
  | "account_devices"
  | "account_downloads"
  | "account_licences"
  | "account_organisation"
  | "account_security"
  | "marketing_preferences"
  | "release_notes"
  | "support";

export interface EmailLinkPolicy {
  readonly canonicalOrigin: string;
  readonly allowedOrigins: readonly string[];
  readonly actionPaths: Readonly<Record<EmailActionPurpose, string>>;
  readonly navigationPaths: Readonly<Record<EmailNavigationDestination, string>>;
}

export interface BuildEmailActionLinkInput {
  readonly expiresAt: Date;
  readonly issuedAt: Date;
  readonly now: Date;
  readonly purpose: EmailActionPurpose;
  readonly singleUse: true;
  readonly token: string;
}

export interface EmailLinkBuilder {
  action(input: BuildEmailActionLinkInput): SafeEmailUrl;
  navigation(destination: EmailNavigationDestination): SafeEmailUrl;
  assertAllowed(url: string): asserts url is SafeEmailUrl;
  redact(url: string): string;
}

export function createEmailLinkBuilder(policy: EmailLinkPolicy): EmailLinkBuilder {
  const canonicalOrigin = normaliseAllowedOrigin(policy.canonicalOrigin);
  const allowedOrigins = new Set(policy.allowedOrigins.map(normaliseAllowedOrigin));

  if (!allowedOrigins.has(canonicalOrigin)) {
    throw new EmailLinkPolicyError("The canonical email origin is not allowlisted.");
  }

  const actionPaths = validatePaths(policy.actionPaths, canonicalOrigin);
  const navigationPaths = validatePaths(policy.navigationPaths, canonicalOrigin);
  const navigationPathSet = new Set(Object.values(navigationPaths));

  if (Object.values(actionPaths).some((path) => navigationPathSet.has(path))) {
    throw new EmailLinkPolicyError("Action and navigation paths must not overlap.");
  }

  function assertAllowed(value: string): asserts value is SafeEmailUrl {
    const url = parseUrl(value);
    if (!allowedOrigins.has(url.origin)) {
      throw new EmailLinkPolicyError("Email URL origin is not allowlisted.");
    }

    if (url.username.length > 0 || url.password.length > 0 || url.hash.length > 0) {
      throw new EmailLinkPolicyError("Email URL contains forbidden credentials or a fragment.");
    }

    const actionPurpose = purposeForPath(actionPaths, url.pathname);
    if (actionPurpose !== undefined) {
      const keys = [...url.searchParams.keys()];
      if (
        keys.length !== 1 ||
        keys[0] !== "token" ||
        !isValidToken(url.searchParams.get("token"))
      ) {
        throw new EmailLinkPolicyError("Email action URL has an invalid query.");
      }
      return;
    }

    const isNavigationPath = Object.values(navigationPaths).includes(url.pathname);
    if (!isNavigationPath || url.search.length > 0) {
      throw new EmailLinkPolicyError("Email navigation URL is not allowlisted.");
    }
  }

  return {
    action(input) {
      assertActionLifetime(input);

      if (!isValidToken(input.token)) {
        throw new EmailLinkPolicyError("Email action token has an invalid format.");
      }

      const url = new URL(actionPaths[input.purpose], canonicalOrigin);
      url.searchParams.set("token", input.token);
      const value = url.toString();
      assertAllowed(value);
      return value;
    },
    navigation(destination) {
      const value = new URL(navigationPaths[destination], canonicalOrigin).toString();
      assertAllowed(value);
      return value;
    },
    assertAllowed,
    redact(value) {
      const url = parseUrl(value);
      if (url.search.length > 0) {
        url.search = "?[redacted]";
      }
      return url.toString();
    },
  };
}

function assertActionLifetime(input: BuildEmailActionLinkInput): void {
  const issuedAt = input.issuedAt.getTime();
  const expiresAt = input.expiresAt.getTime();
  const now = input.now.getTime();

  if (![issuedAt, expiresAt, now].every(Number.isFinite)) {
    throw new EmailLinkPolicyError("Email action timestamps are invalid.");
  }

  if (issuedAt > now + 5 * 60 * 1_000 || expiresAt <= now || expiresAt <= issuedAt) {
    throw new EmailLinkPolicyError("Email action is not currently valid.");
  }

  if (expiresAt - issuedAt > EMAIL_ACTION_MAX_AGE_MS[input.purpose]) {
    throw new EmailLinkPolicyError("Email action lifetime exceeds its purpose policy.");
  }
}

function isValidToken(value: string | null): value is string {
  return (
    value !== null &&
    value.length >= 32 &&
    value.length <= 1_024 &&
    /^[A-Za-z0-9._~-]+={0,2}$/u.test(value)
  );
}

function normaliseAllowedOrigin(value: string): string {
  const url = parseUrl(value);
  if (
    url.protocol !== "https:" ||
    url.pathname !== "/" ||
    url.search.length > 0 ||
    url.hash.length > 0 ||
    url.username.length > 0 ||
    url.password.length > 0
  ) {
    throw new EmailLinkPolicyError("Email origins must be bare HTTPS origins.");
  }
  return url.origin;
}

function validatePaths<T extends string>(
  paths: Readonly<Record<T, string>>,
  origin: string,
): Readonly<Record<T, string>> {
  for (const path of Object.values<string>(paths)) {
    if (!/^\/[a-z0-9][a-z0-9/_-]*$/u.test(path)) {
      throw new EmailLinkPolicyError("Email link paths must be static absolute paths.");
    }

    if (/(?:^|\/)(?:click|redirect|track)(?:\/|$)/u.test(path)) {
      throw new EmailLinkPolicyError("Email links must not use analytics redirect paths.");
    }

    const parsed = new URL(path, origin);
    if (parsed.origin !== origin || parsed.pathname !== path || parsed.search || parsed.hash) {
      throw new EmailLinkPolicyError("Email link path is not canonical.");
    }
  }
  return paths;
}

function purposeForPath(
  paths: Readonly<Record<EmailActionPurpose, string>>,
  path: string,
): EmailActionPurpose | undefined {
  return EMAIL_ACTION_PURPOSES.find((purpose) => paths[purpose] === path);
}

function parseUrl(value: string): URL {
  try {
    const url = new URL(value);
    if (url.protocol !== "https:") {
      throw new EmailLinkPolicyError("Email URLs must use HTTPS.");
    }
    return url;
  } catch (error) {
    if (error instanceof EmailLinkPolicyError) {
      throw error;
    }
    throw new EmailLinkPolicyError("Email URL is invalid.");
  }
}

export class EmailLinkPolicyError extends Error {
  readonly code = "invalid_email_link";

  constructor(message: string) {
    super(message);
    this.name = "EmailLinkPolicyError";
  }
}
