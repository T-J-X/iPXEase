/* oxlint-disable typescript/no-unsafe-type-assertion -- synthetic branded subjects stay inside this security test */
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import type { OpaqueRateLimitSubject } from "@/lib/security/rate-limit";

import { isRecoveryCodesRevealHttpResult } from "../public/recovery-code-reveal-contract";
import {
  AUTH_CSRF_COOKIE_NAME,
  AUTH_CSRF_FIELD_NAME,
  AUTH_CSRF_HEADER_NAME,
  AUTH_CSRF_TOKEN_SECONDS,
  createSignedDoubleSubmitCsrfManager,
} from "../server/csrf";

vi.mock("server-only", () => ({}));

const NOW = new Date("2026-08-29T12:00:00.000Z");
const SUBJECT = "h1_credential_abcdefghijklmnopqrstuvwxyz" as OpaqueRateLimitSubject;
const SECRET = "k".repeat(64);

function manager() {
  return createSignedDoubleSubmitCsrfManager(SECRET, (length) => new Uint8Array(length).fill(7));
}

function csrfRequest(token: string, cookie = token, extra: HeadersInit = {}): Request {
  return new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
    method: "POST",
    headers: {
      cookie: `${AUTH_CSRF_COOKIE_NAME}=${encodeURIComponent(cookie)}`,
      [AUTH_CSRF_HEADER_NAME]: token,
      ...Object.fromEntries(new Headers(extra)),
    },
  });
}

async function verify(request: Request) {
  return manager().verify({
    purpose: "recovery_codes_reveal:rotation",
    credentialSubject: SUBJECT,
    request,
    now: NOW,
  });
}

describe("recovery-code HTTP result boundary", () => {
  test("accepts only revealed codes or a correlated closed problem envelope", () => {
    const codes = ["AAAA-BBBB-CCCC", "DDDD-EEEE-FFFF"];
    const revealed = {
      state: "revealed",
      requestId: "01234567-89ab-4def-8abc-0123456789ab",
      purpose: "rotation",
      recoveryCodes: codes,
    };
    const problem = {
      state: "error",
      requestId: "01234567-89ab-4def-8abc-0123456789ab",
      problem: { code: "temporarily_unavailable" },
    };
    assert.equal(isRecoveryCodesRevealHttpResult(revealed), true);
    assert.equal(isRecoveryCodesRevealHttpResult(problem), true);
    for (const status of [
      "not_started",
      "pending",
      "completed_secret_lost",
      "failed",
      "expired",
      "not_found",
    ]) {
      assert.equal(
        isRecoveryCodesRevealHttpResult({
          state: "status",
          requestId: "01234567-89ab-4def-8abc-0123456789ab",
          operation: {
            status,
            purpose: "rotation",
            expiresAt: "2026-08-29T12:15:00.000Z",
          },
        }),
        true,
      );
    }

    for (const value of [
      null,
      {},
      {
        state: "revealed",
        requestId: 1,
        purpose: "rotation",
        recoveryCodes: codes,
      },
      {
        state: "revealed",
        requestId: "request",
        purpose: "other",
        recoveryCodes: codes,
      },
      {
        state: "revealed",
        requestId: "request",
        purpose: "rotation",
        recoveryCodes: null,
      },
      {
        state: "revealed",
        requestId: "request",
        purpose: "rotation",
        recoveryCodes: [1],
      },
      { state: "error", requestId: 1, problem: {} },
      { state: "error", requestId: "request", problem: null },
      { state: "error", requestId: "request", problem: "private detail" },
      { state: "status", requestId: "request", operation: null },
      {
        state: "status",
        requestId: "request",
        operation: { status: "unknown" },
      },
      {
        state: "status",
        requestId: "request",
        operation: { status: "pending", purpose: "unknown" },
      },
      {
        state: "status",
        requestId: "request",
        operation: { status: "pending", expiresAt: 123 },
      },
    ]) {
      assert.equal(isRecoveryCodesRevealHttpResult(value), false);
    }
  });
});

describe("signed double-submit CSRF malformed input boundary", () => {
  test("requires a strong signing secret and supports the form-field transport", async () => {
    assert.throws(() => createSignedDoubleSubmitCsrfManager("short"));
    const defaultRandomSource = createSignedDoubleSubmitCsrfManager(SECRET);
    assert.equal(
      (
        await defaultRandomSource.issue({
          purpose: "licence_reveal",
          credentialSubject: SUBJECT,
          now: NOW,
        })
      ).token.startsWith("v1."),
      true,
    );
    const csrf = manager();
    const issued = await csrf.issue({
      purpose: "recovery_codes_reveal:rotation",
      credentialSubject: SUBJECT,
      now: NOW,
    });
    const body = new URLSearchParams({
      [AUTH_CSRF_FIELD_NAME]: issued.token,
    }).toString();
    const request = new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
      method: "POST",
      headers: {
        cookie: `${AUTH_CSRF_COOKIE_NAME}=${encodeURIComponent(issued.token)}`,
        "content-type": "application/x-www-form-urlencoded; charset=utf-8",
        "content-length": String(body.length),
      },
      body,
    });
    assert.equal(
      (
        await csrf.verify({
          purpose: "recovery_codes_reveal:rotation",
          credentialSubject: SUBJECT,
          request,
          now: NOW,
        })
      ).verified,
      true,
    );
  });

  test("rejects missing, oversized, malformed and unreadable presentations", async () => {
    const requests = [
      new Request("https://auth.test.invalid", { method: "POST" }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: { [AUTH_CSRF_HEADER_NAME]: "x".repeat(513) },
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: {
          cookie: "x".repeat(16_385),
          [AUTH_CSRF_HEADER_NAME]: "token",
        },
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: {
          cookie: `${AUTH_CSRF_COOKIE_NAME}=%`,
          [AUTH_CSRF_HEADER_NAME]: "%",
        },
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: "{}",
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: {
          "content-type": "application/x-www-form-urlencoded",
          "content-length": "not-a-number",
        },
        body: "csrfToken=value",
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: {
          "content-type": "application/x-www-form-urlencoded",
          "content-length": "-1",
        },
        body: "csrfToken=value",
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: {
          "content-type": "application/x-www-form-urlencoded",
          "content-length": "8193",
        },
        body: "csrfToken=value",
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: { "content-type": "application/x-www-form-urlencoded" },
        body: `unused=${"x".repeat(8_193)}`,
      }),
      new Request("https://auth.test.invalid", {
        method: "POST",
        headers: { "content-type": "application/x-www-form-urlencoded" },
        body: "unused=value",
      }),
    ];
    const consumed = new Request("https://auth.test.invalid", {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: "csrfToken=value",
    });
    await consumed.text();
    requests.push(consumed);
    const outcomes = await Promise.all(requests.map(verify));
    assert.equal(
      outcomes.every((outcome) => !outcome.verified),
      true,
    );
  });

  test("rejects malformed token structure, timestamps, nonce and signatures", async () => {
    const issued = await manager().issue({
      purpose: "recovery_codes_reveal:rotation",
      credentialSubject: SUBJECT,
      now: NOW,
    });
    const [, expires, nonce, signature] = issued.token.split(".") as [
      string,
      string,
      string,
      string,
    ];
    const nowSeconds = Math.floor(NOW.getTime() / 1_000);
    const tokens = [
      "v1.too.few",
      `v2.${expires}.${nonce}.${signature}`,
      `v1.not-a-number.${nonce}.${signature}`,
      `v1.${nowSeconds - 1}.${nonce}.${signature}`,
      `v1.${nowSeconds + AUTH_CSRF_TOKEN_SECONDS + 1}.${nonce}.${signature}`,
      `v1.${expires}.!.${signature}`,
      `v1.${expires}.A.${signature}`,
      `v1.${expires}.${nonce}.!`,
      `v1.${expires}.${nonce}.A`,
    ];
    const outcomes = await Promise.all(tokens.map((token) => verify(csrfRequest(token))));
    assert.equal(
      outcomes.every((outcome) => !outcome.verified),
      true,
    );
  });

  test("ignores unrelated or structurally invalid cookies", async () => {
    const invalidCookies = [
      "flag; other=value",
      "other=value",
      `${AUTH_CSRF_COOKIE_NAME}=token; other=value`,
    ];
    const outcomes = await Promise.all(
      invalidCookies.map((cookie) =>
        verify(
          new Request("https://auth.test.invalid", {
            method: "POST",
            headers: { cookie, [AUTH_CSRF_HEADER_NAME]: "different" },
          }),
        ),
      ),
    );
    assert.equal(
      outcomes.every((outcome) => !outcome.verified),
      true,
    );
  });
});
