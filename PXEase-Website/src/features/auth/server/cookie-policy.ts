// cspell:words httponly
import { AUTH_COOKIE_PREFIX, AUTH_SESSION_SECONDS } from "./config";

export interface ReviewedSetCookie {
  readonly name: string;
  readonly serialized: string;
}

function attributes(serialized: string): readonly string[] {
  return serialized
    .split(";")
    .slice(1)
    .map((part) => part.trim().toLowerCase());
}

function hasAsciiControlCharacters(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && (codePoint <= 0x1f || codePoint === 0x7f)) return true;
  }
  return false;
}

function hasOnlyReviewedAttributes(parts: readonly string[]): boolean {
  return parts.every(
    (part) =>
      part === "secure" ||
      part === "httponly" ||
      part.startsWith("path=") ||
      part.startsWith("samesite=") ||
      part.startsWith("max-age=") ||
      part.startsWith("expires=") ||
      part === "priority=low" ||
      part === "priority=medium" ||
      part === "priority=high",
  );
}

function hasValidOptionalAttributes(parts: readonly string[]): boolean {
  const maxAges = parts.filter((part) => part.startsWith("max-age="));
  const expires = parts.filter((part) => part.startsWith("expires="));
  const priorities = parts.filter((part) => part.startsWith("priority="));
  if (maxAges.length > 1 || expires.length > 1 || priorities.length > 1) return false;

  if (maxAges[0] !== undefined) {
    const value = maxAges[0].slice("max-age=".length);
    if (!/^(?:0|[1-9][0-9]{0,6})$/u.test(value) || Number(value) > AUTH_SESSION_SECONDS) {
      return false;
    }
  }

  if (expires[0] !== undefined) {
    const value = expires[0].slice("expires=".length);
    if (value.length === 0 || value.length > 64 || !Number.isFinite(Date.parse(value))) {
      return false;
    }
  }

  return true;
}

/**
 * Reviews Better Auth output before a Server Action writes it. Unknown,
 * cross-domain, JS-readable, or non-Secure cookies fail closed.
 */
export function reviewAuthSetCookie(serialized: string): ReviewedSetCookie {
  if (serialized.length > 8_192 || hasAsciiControlCharacters(serialized)) {
    throw new Error("Invalid Set-Cookie value");
  }
  const firstSeparator = serialized.indexOf(";");
  const pair = (firstSeparator === -1 ? serialized : serialized.slice(0, firstSeparator)).trim();
  const equals = pair.indexOf("=");
  if (equals <= 0) throw new Error("Invalid Set-Cookie value");

  const name = pair.slice(0, equals);
  if (
    !name.startsWith(`${AUTH_COOKIE_PREFIX}.`) ||
    !/^[A-Za-z0-9._-]+$/u.test(name.slice(AUTH_COOKIE_PREFIX.length + 1))
  ) {
    throw new Error("Refusing to write a cookie outside the IPXEase host-only namespace");
  }

  const parts = attributes(serialized);
  const secure = parts.filter((part) => part === "secure");
  const httpOnly = parts.filter((part) => part === "httponly");
  const paths = parts.filter((part) => part.startsWith("path="));
  const sameSites = parts.filter((part) => part.startsWith("samesite="));

  if (
    secure.length !== 1 ||
    httpOnly.length !== 1 ||
    paths.length !== 1 ||
    paths[0] !== "path=/" ||
    sameSites.length !== 1 ||
    (sameSites[0] !== "samesite=lax" && sameSites[0] !== "samesite=strict") ||
    !hasOnlyReviewedAttributes(parts) ||
    !hasValidOptionalAttributes(parts)
  ) {
    throw new Error("Refusing to write a cookie that violates host-only authentication policy");
  }

  return Object.freeze({ name, serialized });
}

export function reviewAuthSetCookies(values: readonly string[]): readonly ReviewedSetCookie[] {
  return Object.freeze(values.map(reviewAuthSetCookie));
}

/**
 * Reads one exact, already reviewed cookie value for server-side ceremony
 * binding. The raw value is never returned through a public DTO or log.
 */
export function readReviewedAuthCookieValue(
  values: readonly string[],
  name: string,
): string | null {
  const matches = reviewAuthSetCookies(values).filter((cookie) => cookie.name === name);
  if (matches.length !== 1) return null;
  const serialized = matches[0]?.serialized;
  if (serialized === undefined) return null;
  const pair = serialized.slice(0, serialized.indexOf(";")).trim();
  const separator = pair.indexOf("=");
  const value = separator < 1 ? "" : pair.slice(separator + 1);
  return value.length > 0 && value.length <= 4_096 ? value : null;
}
