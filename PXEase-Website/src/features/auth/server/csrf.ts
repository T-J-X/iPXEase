import type { CsrfEvidence } from "@/lib/security/origin";
import type { OpaqueRateLimitSubject } from "@/lib/security/rate-limit";

import { AUTH_COOKIE_PREFIX } from "./config";
import type { AuthCsrfPurpose, AuthCsrfTokenManager } from "./ports";

export const AUTH_CSRF_FIELD_NAME = "csrfToken";
export const AUTH_CSRF_HEADER_NAME = "x-ipxease-csrf";
export const AUTH_CSRF_COOKIE_NAME = `${AUTH_COOKIE_PREFIX}.csrf`;
export const AUTH_CSRF_TOKEN_SECONDS = 10 * 60;

const TOKEN_VERSION = "v1";
const MAX_TOKEN_LENGTH = 512;
const MAX_FORM_LENGTH = 8_192;
const BASE64URL = /^[A-Za-z0-9_-]+$/u;

function encodeBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/u, "");
}

function decodeBase64Url(value: string): Uint8Array | null {
  if (!BASE64URL.test(value)) return null;
  try {
    const normalized = value.replaceAll("-", "+").replaceAll("_", "/");
    const padded = normalized.padEnd(Math.ceil(normalized.length / 4) * 4, "=");
    const binary = atob(padded);
    return Uint8Array.from(binary, (character) => character.charCodeAt(0));
  } catch {
    return null;
  }
}

function constantTimeEqual(left: string, right: string): boolean {
  const leftBytes = new TextEncoder().encode(left);
  const rightBytes = new TextEncoder().encode(right);
  const length = Math.max(leftBytes.length, rightBytes.length);
  let difference = leftBytes.length ^ rightBytes.length;
  for (let index = 0; index < length; index += 1) {
    difference |= (leftBytes[index] ?? 0) ^ (rightBytes[index] ?? 0);
  }
  return difference === 0;
}

function readCookie(headers: Headers, name: string): string | null {
  const source = headers.get("cookie");
  if (source === null || source.length > 16_384) return null;
  for (const entry of source.split(";")) {
    const separator = entry.indexOf("=");
    if (separator < 1 || entry.slice(0, separator).trim() !== name) continue;
    try {
      return decodeURIComponent(entry.slice(separator + 1).trim());
    } catch {
      return null;
    }
  }
  return null;
}

async function readPresentedToken(request: Request): Promise<string | null> {
  const header = request.headers.get(AUTH_CSRF_HEADER_NAME);
  if (header !== null) return header.length <= MAX_TOKEN_LENGTH ? header : null;

  const contentType = request.headers.get("content-type")?.split(";", 1)[0]?.trim().toLowerCase();
  if (contentType !== "application/x-www-form-urlencoded") return null;
  const contentLength = Number(request.headers.get("content-length") ?? "0");
  if (!Number.isFinite(contentLength) || contentLength < 0 || contentLength > MAX_FORM_LENGTH) {
    return null;
  }
  try {
    const body = await request.clone().text();
    if (body.length > MAX_FORM_LENGTH) return null;
    const value = new URLSearchParams(body).get(AUTH_CSRF_FIELD_NAME);
    return value !== null && value.length <= MAX_TOKEN_LENGTH ? value : null;
  } catch {
    return null;
  }
}

async function importHmacKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
}

function macInput(
  purpose: AuthCsrfPurpose,
  credentialSubject: OpaqueRateLimitSubject,
  expiresAtSeconds: number,
  nonce: string,
): Uint8Array<ArrayBuffer> {
  return new TextEncoder().encode(
    `ipxease:csrf:${TOKEN_VERSION}\0${purpose}\0${credentialSubject}\0${expiresAtSeconds}\0${nonce}`,
  );
}

async function signToken(
  key: CryptoKey,
  purpose: AuthCsrfPurpose,
  credentialSubject: OpaqueRateLimitSubject,
  expiresAtSeconds: number,
  nonce: string,
): Promise<string> {
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    macInput(purpose, credentialSubject, expiresAtSeconds, nonce),
  );
  return encodeBase64Url(new Uint8Array(signature));
}

function deniedEvidence(): CsrfEvidence {
  return Object.freeze({ mechanism: "signed_double_submit", verified: false });
}

export function createSignedDoubleSubmitCsrfManager(
  secret: string,
  randomBytes: (length: number) => Uint8Array = (length) =>
    crypto.getRandomValues(new Uint8Array(length)),
): AuthCsrfTokenManager {
  if (new TextEncoder().encode(secret).byteLength < 32) {
    throw new Error("CSRF signing requires at least 32 secret bytes");
  }

  const manager: AuthCsrfTokenManager = {
    async issue({ purpose, credentialSubject, now }) {
      const expiresAtSeconds = Math.floor(now.getTime() / 1_000) + AUTH_CSRF_TOKEN_SECONDS;
      const nonce = encodeBase64Url(randomBytes(32));
      const key = await importHmacKey(secret);
      const signature = await signToken(key, purpose, credentialSubject, expiresAtSeconds, nonce);
      const token = `${TOKEN_VERSION}.${expiresAtSeconds}.${nonce}.${signature}`;
      const expiresAt = new Date(expiresAtSeconds * 1_000);
      const setCookie = `${AUTH_CSRF_COOKIE_NAME}=${encodeURIComponent(token)}; Path=/; Max-Age=${AUTH_CSRF_TOKEN_SECONDS}; Secure; HttpOnly; SameSite=Strict`;
      return Object.freeze({ token, expiresAt, setCookie });
    },

    async verify({ purpose, credentialSubject, request, now }) {
      const presented = await readPresentedToken(request);
      const cookie = readCookie(request.headers, AUTH_CSRF_COOKIE_NAME);
      if (presented === null || cookie === null || !constantTimeEqual(presented, cookie)) {
        return deniedEvidence();
      }

      const parts = presented.split(".");
      if (parts.length !== 4 || parts[0] !== TOKEN_VERSION) return deniedEvidence();
      const expiresAtSeconds = Number(parts[1]);
      const nonce = parts[2] ?? "";
      const signature = parts[3] ?? "";
      const nowSeconds = Math.floor(now.getTime() / 1_000);
      if (
        !Number.isSafeInteger(expiresAtSeconds) ||
        expiresAtSeconds < nowSeconds ||
        expiresAtSeconds > nowSeconds + AUTH_CSRF_TOKEN_SECONDS ||
        decodeBase64Url(nonce)?.byteLength !== 32 ||
        decodeBase64Url(signature)?.byteLength !== 32
      ) {
        return deniedEvidence();
      }

      const expected = await signToken(
        await importHmacKey(secret),
        purpose,
        credentialSubject,
        expiresAtSeconds,
        nonce,
      );
      return Object.freeze({
        mechanism: "signed_double_submit" as const,
        verified: constantTimeEqual(signature, expected),
      });
    },
  };
  return Object.freeze(manager);
}
