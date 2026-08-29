/** CSP construction and static evaluator for Next.js 16.3.3. */

export const CSP_ROUTE_CLASSES = Object.freeze([
  "static_marketing",
  "dynamic_auth",
  "dynamic_account",
  "checkout",
] as const);
export type CspRouteClass = (typeof CSP_ROUTE_CLASSES)[number];
export const CSP_MODES = Object.freeze(["report-only", "enforce"] as const);
export type CspMode = (typeof CSP_MODES)[number];
export const SECURITY_ENVIRONMENTS = Object.freeze([
  "development",
  "preview",
  "production",
] as const);
export type SecurityEnvironment = (typeof SECURITY_ENVIRONMENTS)[number];
export const CSP_REPORTING_GROUP = "csp-endpoint" as const;

export interface ContentSecurityPolicyOptions {
  readonly mode: CspMode;
  readonly routeClass: CspRouteClass;
  readonly environment: SecurityEnvironment;
  readonly nonce?: string;
  readonly connectOrigins?: readonly string[];
  readonly imageOrigins?: readonly string[];
  readonly fontOrigins?: readonly string[];
  readonly frameOrigins?: readonly string[];
  readonly formActionOrigins?: readonly string[];
  readonly reportingEndpoint?: string;
}

export interface BuiltContentSecurityPolicy {
  readonly headerName: "Content-Security-Policy" | "Content-Security-Policy-Report-Only";
  readonly value: string;
  readonly mode: CspMode;
  readonly routeClass: CspRouteClass;
  readonly environment: SecurityEnvironment;
  readonly requiresDynamicRendering: boolean;
  readonly reportingEndpoint?: string;
  readonly reportingGroup?: typeof CSP_REPORTING_GROUP;
}

const NONCE_PATTERN = /^[A-Za-z0-9+/_-]{22,64}={0,2}$/u;

export class ContentSecurityPolicyConfigurationError extends Error {
  override readonly name = "ContentSecurityPolicyConfigurationError";
}

export function isValidCspNonce(value: unknown): value is string {
  return typeof value === "string" && NONCE_PATTERN.test(value);
}

function base64Url(bytes: Uint8Array): string {
  const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
  let output = "";
  for (let index = 0; index < bytes.length; index += 3) {
    const first = bytes[index] ?? 0;
    const second = bytes[index + 1] ?? 0;
    const third = bytes[index + 2] ?? 0;
    const combined = (first << 16) | (second << 8) | third;
    output += alphabet[(combined >> 18) & 63];
    output += alphabet[(combined >> 12) & 63];
    if (index + 1 < bytes.length) output += alphabet[(combined >> 6) & 63];
    if (index + 2 < bytes.length) output += alphabet[combined & 63];
  }
  return output;
}

function hasAsciiControlOrSpace(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && (codePoint <= 0x20 || codePoint === 0x7f)) return true;
  }
  return false;
}

function hasUnsafeReportingCharacter(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (
      character === "\\" ||
      character === ";" ||
      /\s/u.test(character) ||
      (codePoint !== undefined && (codePoint <= 0x1f || codePoint === 0x7f))
    ) {
      return true;
    }
  }
  return false;
}

export function generateCspNonce(fill?: (bytes: Uint8Array<ArrayBuffer>) => void): string {
  const bytes = new Uint8Array(new ArrayBuffer(16));
  if (fill === undefined) globalThis.crypto.getRandomValues(bytes);
  else fill(bytes);
  const nonce = base64Url(bytes);
  if (!isValidCspNonce(nonce))
    throw new ContentSecurityPolicyConfigurationError("Nonce generation failed");
  return nonce;
}

function normalizeSourceOrigins(origins: readonly string[] | undefined): readonly string[] {
  if (origins === undefined) return Object.freeze([]);
  const values = origins.map((origin) => {
    if (origin !== origin.trim() || hasAsciiControlOrSpace(origin)) {
      throw new ContentSecurityPolicyConfigurationError(
        "CSP origins must be exact and whitespace-free",
      );
    }
    try {
      const parsed = new URL(origin);
      if (
        parsed.protocol !== "https:" ||
        parsed.username !== "" ||
        parsed.password !== "" ||
        parsed.hostname.includes("*") ||
        parsed.pathname !== "/" ||
        parsed.search !== "" ||
        parsed.hash !== ""
      ) {
        throw new Error("not an exact HTTPS origin");
      }
      return parsed.origin;
    } catch {
      throw new ContentSecurityPolicyConfigurationError("CSP origins must be exact HTTPS origins");
    }
  });
  if (new Set(values).size !== values.length) {
    throw new ContentSecurityPolicyConfigurationError("CSP origins must be unique");
  }
  return Object.freeze(values);
}

function directive(name: string, values: readonly string[]): string {
  return values.length === 0 ? name : `${name} ${values.join(" ")}`;
}

function normalizeReportingEndpoint(value: string | undefined): string | undefined {
  if (value === undefined) return undefined;
  if (
    value !== value.trim() ||
    value.length > 1_024 ||
    hasUnsafeReportingCharacter(value) ||
    !value.startsWith("/") ||
    value.startsWith("//")
  ) {
    throw new ContentSecurityPolicyConfigurationError(
      "CSP reporting endpoint must be a safe same-origin path",
    );
  }
  try {
    const parsed = new URL(value, "https://reporting.invalid");
    if (parsed.origin !== "https://reporting.invalid" || parsed.hash !== "")
      throw new Error("not same-origin");
    return `${parsed.pathname}${parsed.search}`;
  } catch {
    throw new ContentSecurityPolicyConfigurationError(
      "CSP reporting endpoint must be a safe same-origin path",
    );
  }
}

/**
 * Enforced static marketing CSP is intentionally blocked. Next.js App Router
 * SRI remains experimental in 16.3.3; an approved spike/ADR must change this
 * policy before static enforcement is enabled.
 */
export function buildContentSecurityPolicy(
  options: ContentSecurityPolicyOptions,
): BuiltContentSecurityPolicy {
  if (!CSP_MODES.includes(options.mode)) {
    throw new ContentSecurityPolicyConfigurationError("CSP mode is invalid");
  }
  if (!CSP_ROUTE_CLASSES.includes(options.routeClass)) {
    throw new ContentSecurityPolicyConfigurationError("CSP route class is invalid");
  }
  if (!SECURITY_ENVIRONMENTS.includes(options.environment)) {
    throw new ContentSecurityPolicyConfigurationError("CSP environment is invalid");
  }
  if (options.mode === "enforce" && options.routeClass === "static_marketing") {
    throw new ContentSecurityPolicyConfigurationError(
      "Static marketing CSP enforcement requires an approved Next.js SRI spike",
    );
  }

  const dynamic = options.routeClass !== "static_marketing";
  if (!dynamic && options.nonce !== undefined) {
    throw new ContentSecurityPolicyConfigurationError(
      "Static marketing policy cannot use a per-request nonce",
    );
  }
  if (dynamic && !isValidCspNonce(options.nonce)) {
    throw new ContentSecurityPolicyConfigurationError("Dynamic routes require a per-request nonce");
  }
  if (options.nonce !== undefined && !isValidCspNonce(options.nonce)) {
    throw new ContentSecurityPolicyConfigurationError("CSP nonce is malformed");
  }
  const reportingEndpoint = normalizeReportingEndpoint(options.reportingEndpoint);
  if (
    options.mode === "report-only" &&
    options.environment !== "development" &&
    reportingEndpoint === undefined
  ) {
    throw new ContentSecurityPolicyConfigurationError(
      "Preview and production report-only CSP requires a reporting endpoint",
    );
  }

  const connectOrigins = normalizeSourceOrigins(options.connectOrigins);
  const imageOrigins = normalizeSourceOrigins(options.imageOrigins);
  const fontOrigins = normalizeSourceOrigins(options.fontOrigins);
  const frameOrigins = normalizeSourceOrigins(options.frameOrigins);
  const formActionOrigins = normalizeSourceOrigins(options.formActionOrigins);
  const nonceSource = options.nonce === undefined ? [] : [`'nonce-${options.nonce}'`];
  const scriptSources = [
    "'self'",
    ...nonceSource,
    ...(options.nonce === undefined ? [] : ["'strict-dynamic'"]),
    ...(options.environment === "development" ? ["'unsafe-eval'"] : []),
  ];

  const directives = [
    directive("default-src", ["'self'"]),
    directive("base-uri", ["'none'"]),
    directive("object-src", ["'none'"]),
    directive("frame-ancestors", ["'none'"]),
    directive("script-src", scriptSources),
    directive("style-src", ["'self'", ...nonceSource]),
    directive("img-src", ["'self'", "data:", "blob:", ...imageOrigins]),
    directive("font-src", ["'self'", ...fontOrigins]),
    directive("connect-src", ["'self'", ...connectOrigins]),
    directive("frame-src", frameOrigins.length === 0 ? ["'none'"] : frameOrigins),
    directive("form-action", ["'self'", ...formActionOrigins]),
    directive("manifest-src", ["'self'"]),
    directive("media-src", ["'self'"]),
    directive("worker-src", ["'self'", "blob:"]),
    ...(options.environment === "production" ? ["upgrade-insecure-requests"] : []),
    ...(reportingEndpoint === undefined
      ? []
      : [
          directive("report-uri", [reportingEndpoint]),
          directive("report-to", [CSP_REPORTING_GROUP]),
        ]),
  ];
  const value = directives.join("; ");
  if (/['"]unsafe-inline['"]/u.test(value)) {
    throw new ContentSecurityPolicyConfigurationError("unsafe-inline is prohibited");
  }

  return Object.freeze({
    headerName:
      options.mode === "enforce"
        ? "Content-Security-Policy"
        : "Content-Security-Policy-Report-Only",
    value,
    mode: options.mode,
    routeClass: options.routeClass,
    environment: options.environment,
    requiresDynamicRendering: dynamic,
    ...(reportingEndpoint === undefined
      ? {}
      : { reportingEndpoint, reportingGroup: CSP_REPORTING_GROUP }),
  });
}

export const CSP_EVALUATOR_FINDINGS = Object.freeze([
  "missing_default_src",
  "missing_object_src_none",
  "missing_frame_ancestors_none",
  "missing_base_uri_none",
  "unsafe_inline",
  "unsafe_eval_outside_development",
  "wildcard_source",
] as const);
export type CspEvaluatorFinding = (typeof CSP_EVALUATOR_FINDINGS)[number];

export function evaluateContentSecurityPolicy(
  value: string,
  environment: SecurityEnvironment,
): readonly CspEvaluatorFinding[] {
  const findings: CspEvaluatorFinding[] = [];
  if (!/(?:^|;)\s*default-src\s/u.test(value)) findings.push("missing_default_src");
  if (!/(?:^|;)\s*object-src\s+'none'(?:;|$)/u.test(value))
    findings.push("missing_object_src_none");
  if (!/(?:^|;)\s*frame-ancestors\s+'none'(?:;|$)/u.test(value))
    findings.push("missing_frame_ancestors_none");
  if (!/(?:^|;)\s*base-uri\s+'none'(?:;|$)/u.test(value)) findings.push("missing_base_uri_none");
  if (/['"]unsafe-inline['"]/u.test(value)) findings.push("unsafe_inline");
  if (environment !== "development" && /['"]unsafe-eval['"]/u.test(value)) {
    findings.push("unsafe_eval_outside_development");
  }
  if (/(?:^|\s)\*(?:\s|;|$)/u.test(value)) findings.push("wildcard_source");
  return Object.freeze(findings);
}
