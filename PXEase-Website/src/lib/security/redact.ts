/** Bounded secret/token/licence/PII redaction for logs and error metadata. */
// cspell:ignore licen uninspectable

export const REDACTION_MARKERS = Object.freeze({
  secret: "[REDACTED]",
  email: "[REDACTED_EMAIL]",
  truncated: "[TRUNCATED]",
  circular: "[CIRCULAR]",
  uninspectable: "[UNINSPECTABLE]",
} as const);

const SENSITIVE_KEY =
  /(?:authorization|cookie|password|passphrase|secret|token|api[_-]?key|licen[cs]e[_-]?key|recovery[_-]?code|totp|otp|signature|webhook|email|ip[_-]?address|user[_-]?agent|machine[_-]?(?:id|fingerprint))/iu;
const AUTHORIZATION = /\b(?:Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+/giu;
const JWT = /\beyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\b/gu;
const EMAIL = /\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/giu;
const IPV6_CANDIDATE =
  /(?<![A-Za-z0-9])\[?(?:[A-F0-9]{0,4}:){2,7}[A-F0-9]{0,4}(?:%[A-Za-z0-9_.-]+)?\]?(?![A-Za-z0-9])/giu;
const IPV4 = /\b(?:\d{1,3}\.){3}\d{1,3}\b/gu;
const COMMON_SECRET =
  /\b(?:sk|pk|rk|key|token|secret|ipxease)[_-](?:live|test|prod|dev)?[_-]?[A-Za-z0-9_-]{12,}\b/giu;
const LICENCE_LIKE = /\b[A-Z0-9]{4,}(?:-[A-Z0-9]{4,}){2,}\b/giu;
const SENSITIVE_QUERY =
  /([?&](?:token|key|secret|signature|code|email|license|licence)=[^&#\s]*)/giu;

export interface RedactionOptions {
  readonly maxDepth?: number;
  readonly maxEntries?: number;
  readonly maxStringLength?: number;
}

function boundedInteger(candidate: number | undefined, fallback: number, maximum: number): number {
  return candidate === undefined || !Number.isFinite(candidate)
    ? fallback
    : Math.max(1, Math.min(maximum, Math.floor(candidate)));
}

function isUnknownArray(value: unknown): value is unknown[] {
  return Array.isArray(value);
}

function neutralizeUnsafeLogCharacters(value: string): string {
  const characters: string[] = [];
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (character === "\r" || character === "\n" || codePoint === 0x2028 || codePoint === 0x2029) {
      characters.push(" ");
    } else if (codePoint !== undefined && (codePoint <= 0x1f || codePoint === 0x7f)) {
      characters.push("?");
    } else {
      characters.push(character);
    }
  }
  return characters.join("");
}

function isIpv6Address(candidate: string): boolean {
  const bracketed = candidate.startsWith("[") || candidate.endsWith("]");
  if (bracketed && !(candidate.startsWith("[") && candidate.endsWith("]"))) return false;
  const withoutBrackets = bracketed ? candidate.slice(1, -1) : candidate;
  const address = withoutBrackets.split("%", 1)[0] ?? "";
  if (address.includes("::")) {
    if (address.indexOf("::") !== address.lastIndexOf("::")) return false;
    const [left = "", right = ""] = address.split("::", 2);
    const groups = [...left.split(":"), ...right.split(":")].filter((group) => group !== "");
    return groups.length < 8 && groups.every((group) => /^[A-F0-9]{1,4}$/iu.test(group));
  }
  const groups = address.split(":");
  return groups.length === 8 && groups.every((group) => /^[A-F0-9]{1,4}$/iu.test(group));
}

export function redactText(value: string, maxStringLength = 4_096): string {
  const boundedLength = Number.isFinite(maxStringLength)
    ? Math.max(1, Math.min(65_536, Math.floor(maxStringLength)))
    : 4_096;
  const processingLimit = boundedLength + 4_096;
  const inputWasTruncated = value.length > processingLimit;
  const singleLine = neutralizeUnsafeLogCharacters(value.slice(0, processingLimit));
  const redacted = singleLine
    .replace(AUTHORIZATION, REDACTION_MARKERS.secret)
    .replace(JWT, REDACTION_MARKERS.secret)
    .replace(EMAIL, REDACTION_MARKERS.email)
    .replace(IPV6_CANDIDATE, (candidate) =>
      isIpv6Address(candidate) ? REDACTION_MARKERS.secret : candidate,
    )
    .replace(IPV4, REDACTION_MARKERS.secret)
    .replace(COMMON_SECRET, REDACTION_MARKERS.secret)
    .replace(LICENCE_LIKE, REDACTION_MARKERS.secret)
    .replace(
      SENSITIVE_QUERY,
      (match) => `${match.slice(0, match.indexOf("=") + 1)}${REDACTION_MARKERS.secret}`,
    );
  return !inputWasTruncated && redacted.length <= boundedLength
    ? redacted
    : `${redacted.slice(0, boundedLength)}${REDACTION_MARKERS.truncated}`;
}

export function redactForLogging(value: unknown, options: RedactionOptions = {}): unknown {
  const maxDepth = boundedInteger(options.maxDepth, 6, 20);
  const maxEntries = boundedInteger(options.maxEntries, 100, 1_000);
  const maxStringLength = boundedInteger(options.maxStringLength, 4_096, 65_536);
  const seen = new WeakSet<object>();

  function visit(current: unknown, depth: number): unknown {
    if (typeof current === "string") return redactText(current, maxStringLength);
    if (current === null || typeof current === "number" || typeof current === "boolean")
      return current;
    if (typeof current === "bigint") return current.toString();
    if (current === undefined) return undefined;
    if (typeof current !== "object") return `[${typeof current}]`;
    if (depth >= maxDepth) return REDACTION_MARKERS.truncated;
    if (seen.has(current)) return REDACTION_MARKERS.circular;
    seen.add(current);

    if (current instanceof Date)
      return Number.isNaN(current.getTime()) ? "[INVALID_DATE]" : current.toISOString();
    if (current instanceof Error) {
      return Object.freeze({
        name: redactText(current.name, 100),
        message: "[SAFE_ERROR_MESSAGE_OMITTED]",
      });
    }
    if (isUnknownArray(current)) {
      try {
        return Object.freeze(current.slice(0, maxEntries).map((entry) => visit(entry, depth + 1)));
      } catch {
        return REDACTION_MARKERS.uninspectable;
      }
    }

    let keys: string[];
    try {
      keys = Object.keys(current).slice(0, maxEntries);
    } catch {
      return REDACTION_MARKERS.uninspectable;
    }
    const output: Record<string, unknown> = {};
    Object.setPrototypeOf(output, null);
    for (const key of keys) {
      const safeKey = redactText(key, 200);
      if (SENSITIVE_KEY.test(key)) {
        output[safeKey] = REDACTION_MARKERS.secret;
        continue;
      }
      let entry: unknown;
      try {
        entry = Reflect.get(current, key);
      } catch {
        return REDACTION_MARKERS.uninspectable;
      }
      output[safeKey] = visit(entry, depth + 1);
    }
    return Object.freeze(output);
  }

  return visit(value, 0);
}
