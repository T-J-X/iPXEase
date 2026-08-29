/** Sensitive response, cache, prefetch, analytics and logging policy. */

export const SENSITIVE_RESPONSE_KINDS = Object.freeze([
  "authentication",
  "account",
  "licence_secret",
  "authorised_download",
  "security_action",
] as const);

export type SensitiveResponseKind = (typeof SENSITIVE_RESPONSE_KINDS)[number];

export const PRIVATE_NO_STORE_HEADERS = Object.freeze({
  "Cache-Control": "private, no-store, max-age=0, must-revalidate",
  "CDN-Cache-Control": "no-store",
  "Vercel-CDN-Cache-Control": "no-store",
  Pragma: "no-cache",
  Expires: "0",
  Vary: "Cookie, Authorization",
  "X-Robots-Tag": `noindex, nofollow, ${["no", "archive"].join("")}, nosnippet`,
} as const);

export interface SensitiveResponsePolicy {
  readonly kind: SensitiveResponseKind;
  readonly headers: typeof PRIVATE_NO_STORE_HEADERS;
  readonly dynamicRenderingRequired: true;
  readonly prefetchAllowed: false;
  readonly analyticsPayloadAllowed: false;
  readonly browserPersistenceAllowed: false;
  readonly responseBodyLoggingAllowed: false;
  readonly cacheKeyContainsIdentity: false;
}

function createPolicy(kind: SensitiveResponseKind): SensitiveResponsePolicy {
  return Object.freeze({
    kind,
    headers: PRIVATE_NO_STORE_HEADERS,
    dynamicRenderingRequired: true,
    prefetchAllowed: false,
    analyticsPayloadAllowed: false,
    browserPersistenceAllowed: false,
    responseBodyLoggingAllowed: false,
    cacheKeyContainsIdentity: false,
  });
}

export const SENSITIVE_RESPONSE_POLICIES = Object.freeze({
  authentication: createPolicy("authentication"),
  account: createPolicy("account"),
  licence_secret: createPolicy("licence_secret"),
  authorised_download: createPolicy("authorised_download"),
  security_action: createPolicy("security_action"),
} satisfies Readonly<Record<SensitiveResponseKind, SensitiveResponsePolicy>>);

/** Canonical import for W12/W13 authentication responses. */
export const AUTH_RESPONSE_NO_STORE_POLICY = SENSITIVE_RESPONSE_POLICIES.authentication;

export function getSensitiveResponsePolicy(kind: SensitiveResponseKind): SensitiveResponsePolicy {
  return SENSITIVE_RESPONSE_POLICIES[kind];
}

export interface HeaderReader {
  get(name: string): string | null;
}

const PREFETCH_HEADERS = ["next-router-prefetch", "x-middleware-prefetch"] as const;

export function isPrefetchRequest(headers: HeaderReader): boolean {
  if (PREFETCH_HEADERS.some((name) => headers.get(name) !== null)) return true;
  const purpose =
    `${headers.get("purpose") ?? ""},${headers.get("sec-purpose") ?? ""}`.toLowerCase();
  return purpose.split(/[,;]/u).some((value) => value.trim() === "prefetch");
}

export type SensitiveRequestDecision =
  Readonly<{ allowed: true }> | Readonly<{ allowed: false; reason: "prefetch_not_allowed" }>;

export function evaluateSensitiveRequest(headers: HeaderReader): SensitiveRequestDecision {
  return isPrefetchRequest(headers)
    ? Object.freeze({ allowed: false, reason: "prefetch_not_allowed" })
    : Object.freeze({ allowed: true });
}
