// cspell:words licen

import {
  REDACTION_MARKERS as SECURITY_REDACTION_MARKERS,
  redactText as redactSecurityText,
} from "@/lib/security/redact";

const REDACTED = SECURITY_REDACTION_MARKERS.secret;
const TRUNCATED = SECURITY_REDACTION_MARKERS.truncated;
const MAX_STRING_LENGTH = 256;
const MAX_COLLECTION_ENTRIES = 32;
const MAX_DEPTH = 4;

const DENYLISTED_KEY =
  /(?:authorization|cookie|credential|password|passwd|secret|token|licen[cs]e.?key|fingerprint|payment|card|webhook.?body|request.?body|session|email|phone|address|full.?name|ip.?address)/i;

const ADDITIONAL_SECRET_PATTERNS = [
  /\b[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{8,}\b/g,
  /\b(?:\d[ -]*?){13,19}\b/g,
] as const;

export interface ScrubUnknownOptions {
  /** Object keys that may survive. Arbitrary-key telemetry is unsupported. */
  readonly allowlist: ReadonlySet<string>;
  readonly depth?: number;
}

export function isDenylistedTelemetryKey(key: string): boolean {
  return DENYLISTED_KEY.test(key);
}

export function redactText(value: string): string {
  let redacted = redactSecurityText(value, MAX_STRING_LENGTH).replaceAll(
    SECURITY_REDACTION_MARKERS.email,
    REDACTED,
  );

  for (const pattern of ADDITIONAL_SECRET_PATTERNS) {
    redacted = redacted.replace(pattern, REDACTED);
  }

  if (redacted.length > MAX_STRING_LENGTH) {
    const bounded = redacted.endsWith(TRUNCATED) ? redacted.slice(0, -TRUNCATED.length) : redacted;
    return `${bounded.slice(0, MAX_STRING_LENGTH)}${TRUNCATED}`;
  }

  return redacted;
}

export function stripUrlDetails(value: string): string {
  try {
    const url = new URL(value, "https://redaction.invalid");
    const path = url.pathname.replace(/\/{2,}/g, "/");
    return path.startsWith("/") ? path : "/";
  } catch {
    return "/";
  }
}

export function scrubUnknown(value: unknown, options: ScrubUnknownOptions): unknown {
  const depth = options.depth ?? 0;

  if (depth > MAX_DEPTH) {
    return TRUNCATED;
  }

  if (value === null || typeof value === "boolean" || typeof value === "number") {
    return value;
  }

  if (typeof value === "string") {
    return redactText(value);
  }

  if (Array.isArray(value)) {
    return value
      .slice(0, MAX_COLLECTION_ENTRIES)
      .map((entry) => scrubUnknown(entry, { ...options, depth: depth + 1 }));
  }

  if (typeof value !== "object") {
    return undefined;
  }

  const output: Record<string, unknown> = Object.create(null);

  for (const [key, entry] of Object.entries(value).slice(0, MAX_COLLECTION_ENTRIES)) {
    if (isDenylistedTelemetryKey(key)) {
      output[key] = REDACTED;
      continue;
    }

    if (!options.allowlist.has(key)) {
      continue;
    }

    output[key] = scrubUnknown(entry, { ...options, depth: depth + 1 });
  }

  return output;
}

export const REDACTION_MARKER = REDACTED;
