// cspell:words changeme pxease
import type { BetterAuthOptions } from "better-auth";

export const AUTH_BASE_PATH = "/api/auth";
export const AUTH_APP_NAME = "IPXEase";
export const AUTH_COOKIE_PREFIX = "__Host-ipxease";

export const AUTH_SESSION_SECONDS = 7 * 24 * 60 * 60;
export const AUTH_SESSION_UPDATE_SECONDS = 24 * 60 * 60;
export const AUTH_FRESH_SECONDS = 15 * 60;
export const EMAIL_VERIFICATION_SECONDS = 60 * 60;
export const PASSWORD_RESET_SECONDS = 30 * 60;
export const PASSKEY_ENROLMENT_GRANT_SECONDS = 5 * 60;
export const TOTP_ENROLMENT_SECONDS = 10 * 60;
export const SECOND_FACTOR_CEREMONY_SECONDS = 10 * 60;

const MINIMUM_SECRET_BYTES = 32;
const FORBIDDEN_SECRET_FRAGMENTS = [
  "better-auth-secret",
  "change-me",
  "changeme",
  "example",
  "placeholder",
  "secret-123",
] as const;

const EXACT_HOST = /^[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?$/u;

export type AuthDeploymentEnvironment = "test" | "sandbox" | "production";

export interface AuthEnvironment {
  readonly deployment: AuthDeploymentEnvironment;
  readonly baseURL: string;
  readonly origin: string;
  readonly rpID: string;
  readonly trustedOrigins: readonly string[];
  readonly secret: string;
}

export type AuthEnvironmentSource = Readonly<Record<string, string | undefined>>;

function requireValue(source: AuthEnvironmentSource, name: string): string {
  const value = source[name];
  if (value === undefined || value.trim() === "") {
    throw new Error(`${name} is required`);
  }
  if (value !== value.trim()) throw new Error(`${name} must not contain surrounding whitespace`);
  return value;
}

function parseDeployment(value: string | undefined): AuthDeploymentEnvironment {
  if (value === "test" || value === "sandbox" || value === "production") return value;
  throw new Error("IPXEASE_DEPLOYMENT_ENVIRONMENT must be test, sandbox, or production");
}

function parseBaseURL(value: string, deployment: AuthDeploymentEnvironment): URL {
  let parsed: URL;
  try {
    parsed = new URL(value);
  } catch {
    throw new Error("BETTER_AUTH_URL must be an absolute HTTPS URL");
  }

  if (
    parsed.protocol !== "https:" ||
    parsed.username !== "" ||
    parsed.password !== "" ||
    parsed.pathname !== "/" ||
    parsed.search !== "" ||
    parsed.hash !== "" ||
    !EXACT_HOST.test(parsed.hostname)
  ) {
    throw new Error(
      "BETTER_AUTH_URL must be one exact HTTPS origin without credentials, path, query, or fragment",
    );
  }

  if (deployment === "production" && parsed.hostname !== "pxease.com") {
    throw new Error("Production authentication must use the canonical pxease.com host");
  }
  if (deployment === "production" && parsed.port !== "") {
    throw new Error("Production authentication must use the canonical HTTPS port");
  }

  return parsed;
}

function validateSecret(secret: string): string {
  if (new TextEncoder().encode(secret).byteLength < MINIMUM_SECRET_BYTES) {
    throw new Error(`BETTER_AUTH_SECRET must contain at least ${MINIMUM_SECRET_BYTES} bytes`);
  }
  const lower = secret.toLowerCase();
  if (FORBIDDEN_SECRET_FRAGMENTS.some((fragment) => lower.includes(fragment))) {
    throw new Error("BETTER_AUTH_SECRET appears to be a placeholder");
  }
  return secret;
}

function parseTrustedOrigins(value: string | undefined, expectedOrigin: string): readonly string[] {
  if (value === undefined || value === "") return Object.freeze([expectedOrigin]);

  const origins = value.split(",").map((entry) => entry.trim());
  if (origins.some((entry) => entry === "")) {
    throw new Error("BETTER_AUTH_TRUSTED_ORIGINS contains an empty origin");
  }

  const normalized = origins.map((origin) => {
    let parsed: URL;
    try {
      parsed = new URL(origin);
    } catch {
      throw new Error("BETTER_AUTH_TRUSTED_ORIGINS must contain exact HTTPS origins");
    }
    if (
      parsed.protocol !== "https:" ||
      parsed.username !== "" ||
      parsed.password !== "" ||
      parsed.pathname !== "/" ||
      parsed.search !== "" ||
      parsed.hash !== ""
    ) {
      throw new Error("BETTER_AUTH_TRUSTED_ORIGINS must contain exact HTTPS origins");
    }
    return parsed.origin;
  });

  if (new Set(normalized).size !== normalized.length) {
    throw new Error("BETTER_AUTH_TRUSTED_ORIGINS must not contain duplicates");
  }

  // Account cookies are intentionally host-only. A second application origin
  // would require a reviewed architecture change rather than CORS expansion.
  if (normalized.length !== 1 || normalized[0] !== expectedOrigin) {
    throw new Error("Authentication accepts only its same-host canonical origin");
  }

  return Object.freeze(normalized);
}

export function readAuthEnvironment(source: AuthEnvironmentSource): AuthEnvironment {
  const deployment = parseDeployment(source.IPXEASE_DEPLOYMENT_ENVIRONMENT);
  const base = parseBaseURL(requireValue(source, "BETTER_AUTH_URL"), deployment);
  const rpID = source.BETTER_AUTH_RP_ID ?? base.hostname;

  if (!EXACT_HOST.test(rpID) || (deployment === "production" && rpID !== "pxease.com")) {
    throw new Error("BETTER_AUTH_RP_ID must be the reviewed relying-party host");
  }
  if (base.hostname !== rpID && !base.hostname.endsWith(`.${rpID}`)) {
    throw new Error("BETTER_AUTH_RP_ID must be the base host or its registrable parent");
  }

  return Object.freeze({
    deployment,
    baseURL: base.origin,
    origin: base.origin,
    rpID,
    trustedOrigins: parseTrustedOrigins(source.BETTER_AUTH_TRUSTED_ORIGINS, base.origin),
    secret: validateSecret(requireValue(source, "BETTER_AUTH_SECRET")),
  });
}

/**
 * Better Auth prepends `__Secure-` whenever `useSecureCookies` is true. The
 * false value below is therefore deliberate: Secure is still mandatory in the
 * default attributes, while the prefix remains the syntactically valid
 * `__Host-ipxease.*` for core and plugin-generated cookies.
 */
export const HOST_ONLY_COOKIE_OPTIONS = Object.freeze({
  useSecureCookies: false,
  cookiePrefix: AUTH_COOKIE_PREFIX,
  defaultCookieAttributes: Object.freeze({
    secure: true,
    httpOnly: true,
    sameSite: "lax" as const,
    path: "/",
  }),
  crossSubDomainCookies: Object.freeze({ enabled: false }),
  disableCSRFCheck: false,
  disableOriginCheck: false,
} satisfies NonNullable<BetterAuthOptions["advanced"]>);

export const SESSION_OPTIONS = Object.freeze({
  expiresIn: AUTH_SESSION_SECONDS,
  updateAge: AUTH_SESSION_UPDATE_SECONDS,
  freshAge: AUTH_FRESH_SECONDS,
  cookieCache: Object.freeze({ enabled: false }),
} satisfies NonNullable<BetterAuthOptions["session"]>);
