/** Trusted browser origin, CSRF evidence, redirect and outbound URL policy. */

export const CSRF_MECHANISMS = Object.freeze([
  "better_auth",
  "next_server_action",
  "same_origin_custom_header",
  "synchronizer_token",
  "signed_double_submit",
] as const);

export type CsrfMechanism = (typeof CSRF_MECHANISMS)[number];

export const IPXEASE_MUTATION_HEADER = "x-ipxease-mutation";
export const IPXEASE_MUTATION_HEADER_VALUE = "v1";

export interface OriginHeaderReader {
  get(name: string): string | null;
}

export interface CsrfEvidence {
  readonly mechanism: CsrfMechanism;
  /** Set only by the server-side adapter after verification. */
  readonly verified: boolean;
}

/**
 * CSRF evidence for same-origin JSON fetch routes. The non-simple custom header
 * forces a cross-origin caller through CORS preflight; the endpoint must not
 * grant cross-origin CORS and must still call verifyBrowserMutation.
 */
export function verifySameOriginMutationIntent(headers: OriginHeaderReader): CsrfEvidence {
  const contentType = headers.get("content-type")?.split(";", 1)[0]?.trim().toLowerCase();
  return Object.freeze({
    mechanism: "same_origin_custom_header",
    verified:
      headers.get(IPXEASE_MUTATION_HEADER) === IPXEASE_MUTATION_HEADER_VALUE &&
      contentType === "application/json",
  });
}

export type OriginDecision =
  | Readonly<{ allowed: true; origin: string; csrfMechanism: CsrfMechanism }>
  | Readonly<{
      allowed: false;
      reason:
        | "unsafe_method_required"
        | "origin_missing"
        | "origin_malformed"
        | "origin_denied"
        | "fetch_metadata_missing"
        | "cross_site_fetch"
        | "csrf_unverified";
    }>;

const SAFE_METHODS: ReadonlySet<string> = new Set(["GET", "HEAD", "OPTIONS", "TRACE"]);

function hasControlCharacters(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && (codePoint <= 0x1f || codePoint === 0x7f)) return true;
  }
  return false;
}

export interface TrustedOriginOptions {
  readonly allowHttpLocalhost?: boolean;
}

function isLocalDevelopmentHost(hostname: string): boolean {
  const normalized =
    hostname.startsWith("[") && hostname.endsWith("]") ? hostname.slice(1, -1) : hostname;
  return normalized === "localhost" || normalized === "127.0.0.1" || normalized === "::1";
}

function parseExactHttpOrigin(value: string, options: TrustedOriginOptions = {}): string | null {
  if (value !== value.trim() || hasControlCharacters(value)) return null;
  try {
    const parsed = new URL(value);
    if (
      (parsed.protocol !== "https:" &&
        !(
          options.allowHttpLocalhost &&
          parsed.protocol === "http:" &&
          isLocalDevelopmentHost(parsed.hostname)
        )) ||
      parsed.username !== "" ||
      parsed.password !== "" ||
      parsed.hostname.includes("*") ||
      parsed.pathname !== "/" ||
      parsed.search !== "" ||
      parsed.hash !== ""
    ) {
      return null;
    }
    return parsed.origin;
  } catch {
    return null;
  }
}

export function normalizeTrustedOrigins(
  origins: readonly string[],
  options: TrustedOriginOptions = {},
): readonly string[] {
  const normalized = origins.map((origin) => {
    const value = parseExactHttpOrigin(origin, options);
    if (value === null)
      throw new Error(
        "Trusted origins must be exact HTTPS origins (or explicit local HTTP in development)",
      );
    return value;
  });
  if (new Set(normalized).size !== normalized.length)
    throw new Error("Trusted origins must be unique");
  return Object.freeze(normalized);
}

export function validateTrustedOrigin(
  candidate: unknown,
  trustedOrigins: readonly string[],
  options: TrustedOriginOptions = {},
): string | null {
  if (typeof candidate !== "string") return null;
  const origin = parseExactHttpOrigin(candidate, options);
  if (origin === null) return null;
  const allowed = normalizeTrustedOrigins(trustedOrigins, options);
  return allowed.includes(origin) ? origin : null;
}

function requestOrigin(headers: OriginHeaderReader): {
  value: string | null;
  malformed: boolean;
} {
  const origin = headers.get("origin");
  if (origin === null) return { value: null, malformed: false };
  return {
    value: origin,
    malformed: origin !== origin.trim() || hasControlCharacters(origin),
  };
}

/**
 * Browser cookie mutations require both an exact trusted origin and verified
 * CSRF evidence. Native bearer and signed-webhook routes use their own guards.
 */
export function verifyBrowserMutation(
  input: Readonly<{
    method: string;
    headers: OriginHeaderReader;
    trustedOrigins: readonly string[];
    csrf: CsrfEvidence;
    allowHttpLocalhost?: boolean;
  }>,
): OriginDecision {
  if (SAFE_METHODS.has(input.method.toUpperCase())) {
    return Object.freeze({ allowed: false, reason: "unsafe_method_required" });
  }

  const fetchSite = input.headers.get("sec-fetch-site");
  if (fetchSite === null)
    return Object.freeze({ allowed: false, reason: "fetch_metadata_missing" });
  if (fetchSite.toLowerCase() !== "same-origin")
    return Object.freeze({ allowed: false, reason: "cross_site_fetch" });

  const candidate = requestOrigin(input.headers);
  if (candidate.malformed) return Object.freeze({ allowed: false, reason: "origin_malformed" });
  if (candidate.value === null) return Object.freeze({ allowed: false, reason: "origin_missing" });
  const origin = validateTrustedOrigin(
    candidate.value,
    input.trustedOrigins,
    input.allowHttpLocalhost === undefined ? {} : { allowHttpLocalhost: input.allowHttpLocalhost },
  );
  if (origin === null) return Object.freeze({ allowed: false, reason: "origin_denied" });
  if (!input.csrf.verified || !CSRF_MECHANISMS.includes(input.csrf.mechanism)) {
    return Object.freeze({ allowed: false, reason: "csrf_unverified" });
  }

  return Object.freeze({
    allowed: true,
    origin,
    csrfMechanism: input.csrf.mechanism,
  });
}

export interface ReturnPathOptions {
  readonly expectedOrigin?: string;
  readonly fallback?: string;
  readonly allowedPathPrefixes?: readonly string[];
}

export const AUTH_RETURN_PATH_PREFIXES = Object.freeze([
  "/account",
  "/download",
  "/oauth/consent",
  "/passkey/setup",
  "/two-factor/setup",
] as const);

export const AUTH_RETURN_PATH_FALLBACK = "/account";

const ENCODED_SEPARATOR_OR_CONTROL = /%(?:0[0-9a-f]|1[0-9a-f]|2f|5c|7f)/iu;

function pathMatchesPrefix(pathname: string, prefix: string): boolean {
  return pathname === prefix || pathname.startsWith(prefix.endsWith("/") ? prefix : `${prefix}/`);
}

function hasPathTraversalSegment(value: string): boolean {
  const path = value.split(/[?#]/u, 1)[0] ?? "";
  return path.split("/").some((segment) => segment === "." || segment === "..");
}

function hasAmbiguousEncodedPath(pathname: string): boolean {
  let decoded = pathname;
  for (let pass = 0; pass < 8; pass += 1) {
    if (
      hasControlCharacters(decoded) ||
      decoded.includes("\\") ||
      ENCODED_SEPARATOR_OR_CONTROL.test(decoded) ||
      decoded.includes("?") ||
      decoded.includes("#") ||
      hasPathTraversalSegment(decoded)
    ) {
      return true;
    }
    try {
      const next = decodeURIComponent(decoded);
      if (next === decoded) return false;
      decoded = next;
    } catch {
      return true;
    }
  }
  return true;
}

function safeRelativePath(candidate: string, baseOrigin: string): string | null {
  if (
    candidate === "" ||
    candidate !== candidate.trim() ||
    hasControlCharacters(candidate) ||
    candidate.includes("\\") ||
    ENCODED_SEPARATOR_OR_CONTROL.test(candidate)
  ) {
    return null;
  }

  let decoded = candidate;
  let stabilized = false;
  for (let pass = 0; pass < 8; pass += 1) {
    if (
      hasControlCharacters(decoded) ||
      decoded.includes("\\") ||
      decoded.startsWith("//") ||
      ENCODED_SEPARATOR_OR_CONTROL.test(decoded)
    ) {
      return null;
    }
    try {
      const next = decodeURIComponent(decoded);
      if (next === decoded) {
        stabilized = true;
        break;
      }
      decoded = next;
    } catch {
      return null;
    }
  }
  if (
    !stabilized ||
    hasControlCharacters(decoded) ||
    decoded.includes("\\") ||
    ENCODED_SEPARATOR_OR_CONTROL.test(decoded) ||
    hasPathTraversalSegment(decoded)
  ) {
    return null;
  }

  try {
    const parsed = new URL(candidate, baseOrigin);
    if (parsed.origin !== baseOrigin || parsed.username !== "" || parsed.password !== "")
      return null;
    if (hasAmbiguousEncodedPath(parsed.pathname)) return null;
    const result = `${parsed.pathname}${parsed.search}${parsed.hash}`;
    if (!result.startsWith("/") || result.startsWith("//") || result.includes("\\")) return null;
    return result;
  } catch {
    return null;
  }
}

/**
 * Returns only a local path. Absolute values are accepted only when an exact
 * expectedOrigin is supplied and matches; protocol-relative and encoded
 * separator tricks fail closed to fallback.
 */
export function sanitizeReturnPath(candidate: unknown, options: ReturnPathOptions = {}): string {
  const expectedOrigin =
    options.expectedOrigin === undefined
      ? "https://return-path.invalid"
      : parseExactHttpOrigin(options.expectedOrigin, {
          allowHttpLocalhost: true,
        });
  if (expectedOrigin === null) throw new Error("expectedOrigin must be an exact origin");

  const fallbackCandidate = options.fallback ?? "/";
  const fallback = safeRelativePath(fallbackCandidate, expectedOrigin);
  if (fallback === null) throw new Error("fallback must be a safe same-origin path");
  if (typeof candidate !== "string") return fallback;

  const isAbsolute = /^[A-Za-z][A-Za-z0-9+.-]*:/u.test(candidate);
  if (isAbsolute && options.expectedOrigin === undefined) return fallback;
  const result = safeRelativePath(candidate, expectedOrigin);
  if (result === null) return fallback;

  const prefixes = options.allowedPathPrefixes;
  if (prefixes !== undefined) {
    const parsed = new URL(result, expectedOrigin);
    const safePrefixes = prefixes
      .map((prefix) => safeRelativePath(prefix, expectedOrigin))
      .filter((prefix): prefix is string => prefix !== null)
      .map((prefix) => new URL(prefix, expectedOrigin).pathname);
    if (safePrefixes.length !== prefixes.length)
      throw new Error("allowedPathPrefixes contains an unsafe path");
    if (!safePrefixes.some((prefix) => pathMatchesPrefix(parsed.pathname, prefix))) return fallback;
  }

  return result;
}

/** Auth continuation policy: fixed route owners, query preserved, fragment removed. */
export function sanitizeAuthReturnPath(candidate: unknown, expectedOrigin?: string): string {
  const result = sanitizeReturnPath(candidate, {
    ...(expectedOrigin === undefined ? {} : { expectedOrigin }),
    fallback: AUTH_RETURN_PATH_FALLBACK,
    allowedPathPrefixes: AUTH_RETURN_PATH_PREFIXES,
  });
  const baseOrigin = expectedOrigin ?? "https://return-path.invalid";
  const parsed = new URL(result, baseOrigin);
  return `${parsed.pathname}${parsed.search}`;
}

export interface ExternalUrlPolicy {
  readonly allowedOrigins: readonly string[];
  readonly allowedPathPrefixes?: readonly string[];
  readonly maxLength?: number;
}

export type ExternalUrlDenialReason =
  "invalid_url" | "origin_denied" | "host_denied" | "path_denied" | "url_too_long";

export type ExternalUrlDecision =
  | Readonly<{ allowed: true; url: string; redirects: "manual" }>
  | Readonly<{
      allowed: false;
      reason: ExternalUrlDenialReason;
    }>;

function isIpLiteral(hostname: string): boolean {
  const withoutBrackets =
    hostname.startsWith("[") && hostname.endsWith("]") ? hostname.slice(1, -1) : hostname;
  return withoutBrackets.includes(":") || /^\d{1,3}(?:\.\d{1,3}){3}$/u.test(withoutBrackets);
}

/** Lexical SSRF gate. The connector must also call validateResolvedExternalAddresses. */
export function validateExternalUrl(
  candidate: unknown,
  policy: ExternalUrlPolicy,
): ExternalUrlDecision {
  if (
    typeof candidate !== "string" ||
    candidate !== candidate.trim() ||
    hasControlCharacters(candidate) ||
    ENCODED_SEPARATOR_OR_CONTROL.test(candidate)
  ) {
    return Object.freeze({ allowed: false, reason: "invalid_url" });
  }
  if (candidate.length > (policy.maxLength ?? 2_048)) {
    return Object.freeze({ allowed: false, reason: "url_too_long" });
  }

  try {
    const parsed = new URL(candidate);
    if (
      parsed.protocol !== "https:" ||
      parsed.username !== "" ||
      parsed.password !== "" ||
      parsed.hash !== ""
    ) {
      return Object.freeze({ allowed: false, reason: "invalid_url" });
    }
    if (hasAmbiguousEncodedPath(parsed.pathname)) {
      return Object.freeze({ allowed: false, reason: "path_denied" });
    }
    const hostname = parsed.hostname.toLowerCase();
    if (
      hostname === "localhost" ||
      hostname.endsWith(".localhost") ||
      hostname.endsWith(".local") ||
      hostname.endsWith(".internal") ||
      isIpLiteral(hostname)
    ) {
      return Object.freeze({ allowed: false, reason: "host_denied" });
    }

    const allowedOrigins = normalizeTrustedOrigins(policy.allowedOrigins);
    if (!allowedOrigins.includes(parsed.origin))
      return Object.freeze({ allowed: false, reason: "origin_denied" });

    if (policy.allowedPathPrefixes !== undefined) {
      const normalizedPrefixes = policy.allowedPathPrefixes.map((prefix) => {
        if (
          prefix !== prefix.trim() ||
          !prefix.startsWith("/") ||
          prefix.startsWith("//") ||
          prefix.includes("\\") ||
          prefix.includes("?") ||
          prefix.includes("#") ||
          hasControlCharacters(prefix) ||
          ENCODED_SEPARATOR_OR_CONTROL.test(prefix)
        ) {
          throw new Error("External URL path prefixes must be canonical absolute paths");
        }
        const normalized = new URL(prefix, "https://external-path.invalid").pathname;
        if (normalized !== prefix)
          throw new Error("External URL path prefixes must be canonical absolute paths");
        return normalized;
      });
      const allowed = normalizedPrefixes.some((prefix) =>
        pathMatchesPrefix(parsed.pathname, prefix),
      );
      if (!allowed) return Object.freeze({ allowed: false, reason: "path_denied" });
    }

    return Object.freeze({
      allowed: true,
      url: parsed.toString(),
      redirects: "manual",
    });
  } catch {
    return Object.freeze({ allowed: false, reason: "invalid_url" });
  }
}

/**
 * DNS resolution must be performed by the connector immediately before the
 * connection. Every A/AAAA result must pass a platform-reviewed public-address
 * classifier; redirects remain disabled and each new URL requires revalidation.
 */
export function validateResolvedExternalAddresses(
  addresses: readonly string[],
  isPublicAddress: (address: string) => boolean,
): boolean {
  return addresses.length > 0 && addresses.every((address) => isPublicAddress(address));
}

export const OUTBOUND_REQUEST_REQUIREMENTS = Object.freeze({
  redirect: "manual" as const,
  credentials: "omit" as const,
  validateEveryResolvedAddress: true as const,
  connectOnlyToValidatedAddresses: true as const,
  revalidateRedirectTargets: true as const,
});

export const EXTERNAL_HANDOFF_PURPOSES = Object.freeze([
  "paddle.checkout",
  "paddle.portal",
] as const);
export type ExternalHandoffPurpose = (typeof EXTERNAL_HANDOFF_PURPOSES)[number];

export interface ExternalHandoffPolicy extends ExternalUrlPolicy {
  readonly purpose: ExternalHandoffPurpose;
}

export type ExternalHandoffDecision =
  | Readonly<{ allowed: true; purpose: ExternalHandoffPurpose; url: string }>
  | Readonly<{
      allowed: false;
      purpose: ExternalHandoffPurpose;
      reason: ExternalUrlDenialReason;
    }>;

/**
 * Browser navigation handoffs are bound to one reviewed purpose policy. This
 * is not an outbound fetch approval; server fetches still require DNS checks.
 */
export function validateExternalHandoffUrl(
  candidate: unknown,
  policy: ExternalHandoffPolicy,
): ExternalHandoffDecision {
  if (!EXTERNAL_HANDOFF_PURPOSES.includes(policy.purpose)) {
    throw new Error("External handoff purpose is not allowlisted");
  }
  const decision = validateExternalUrl(candidate, policy);
  return decision.allowed
    ? Object.freeze({
        allowed: true,
        purpose: policy.purpose,
        url: decision.url,
      })
    : Object.freeze({
        allowed: false,
        purpose: policy.purpose,
        reason: decision.reason,
      });
}
