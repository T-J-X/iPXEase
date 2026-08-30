/* oxlint-disable typescript/no-unsafe-type-assertion -- deliberately branded, synthetic boundary fixtures */
// cspell:words Fgenerate otpauth pwned pxease
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import {
  hasRecoverySecretResponsePolicy,
  parseRecoveryCodesRevealResponse,
  readRecoveryCodesProblem,
  RECOVERY_SECRET_RESPONSE_HEADERS,
} from "../public/recovery-code-response";
import {
  AUTH_COOKIE_PREFIX,
  AUTH_FRESH_SECONDS,
  HOST_ONLY_COOKIE_OPTIONS,
  readAuthEnvironment,
  SESSION_OPTIONS,
} from "../server/config";
import {
  AUTH_CSRF_COOKIE_NAME,
  AUTH_CSRF_HEADER_NAME,
  createSignedDoubleSubmitCsrfManager,
} from "../server/csrf";
import { readReviewedAuthCookieValue, reviewAuthSetCookie } from "../server/cookie-policy";
import { createBetterAuthOptions } from "../server/better-auth-runtime";
import { createAuthEnumerationTimingPolicy } from "../server/enumeration-timing";
import { authorizeBetterAuthHttpRequest, isOrganisationHttpPath } from "../server/route-policy";
import {
  isOpaqueActionReference,
  isSafeRecoveryCodeSet,
  manualKeyFromProvisioningUri,
  normalizeEmail,
  validateRegistration,
  validateTotpForm,
} from "../server/validation";

vi.mock("server-only", () => ({}));

const REQUEST_ID = "01234567-89ab-4def-8abc-0123456789ab";
const SUBJECT = "h1_abcdefghijklmnopqrstuvwxyz0123456789" as never;

describe("authentication environment and cookie boundary", () => {
  test("accepts one exact same-host HTTPS origin and a strong secret", () => {
    const environment = readAuthEnvironment({
      IPXEASE_DEPLOYMENT_ENVIRONMENT: "test",
      BETTER_AUTH_URL: "https://auth.test.invalid",
      BETTER_AUTH_RP_ID: "auth.test.invalid",
      BETTER_AUTH_TRUSTED_ORIGINS: "https://auth.test.invalid",
      BETTER_AUTH_SECRET: "s".repeat(64),
    });

    assert.equal(environment.origin, "https://auth.test.invalid");
    assert.deepEqual(environment.trustedOrigins, [environment.origin]);
    assert.equal(environment.rpID, "auth.test.invalid");
  });

  test("rejects insecure, cross-origin, placeholder, and wrong production hosts", () => {
    const baseline = {
      IPXEASE_DEPLOYMENT_ENVIRONMENT: "test",
      BETTER_AUTH_URL: "https://auth.test.invalid",
      BETTER_AUTH_RP_ID: "auth.test.invalid",
      BETTER_AUTH_SECRET: "s".repeat(64),
    } as const;

    assert.throws(() =>
      readAuthEnvironment({
        ...baseline,
        BETTER_AUTH_URL: "http://auth.test.invalid",
      }),
    );
    assert.throws(() =>
      readAuthEnvironment({
        ...baseline,
        BETTER_AUTH_TRUSTED_ORIGINS: "https://auth.test.invalid,https://other.test.invalid",
      }),
    );
    assert.throws(() =>
      readAuthEnvironment({
        ...baseline,
        BETTER_AUTH_SECRET: "change-me-example-secret",
      }),
    );
    assert.throws(() =>
      readAuthEnvironment({
        ...baseline,
        IPXEASE_DEPLOYMENT_ENVIRONMENT: "production",
      }),
    );
    assert.throws(() =>
      readAuthEnvironment({
        ...baseline,
        IPXEASE_DEPLOYMENT_ENVIRONMENT: "production",
        BETTER_AUTH_URL: "https://pxease.com:8443",
        BETTER_AUTH_RP_ID: "pxease.com",
      }),
    );
  });

  test("rejects malformed environment components independently and supports reviewed defaults", () => {
    const baseline = {
      IPXEASE_DEPLOYMENT_ENVIRONMENT: "test",
      BETTER_AUTH_URL: "https://auth.test.invalid",
      BETTER_AUTH_SECRET: "s".repeat(64),
    } as const;
    const accepted = readAuthEnvironment(baseline);
    assert.equal(accepted.rpID, "auth.test.invalid");
    assert.deepEqual(accepted.trustedOrigins, ["https://auth.test.invalid"]);

    const invalidSources = [
      { ...baseline, BETTER_AUTH_URL: undefined },
      { ...baseline, BETTER_AUTH_URL: " https://auth.test.invalid" },
      { ...baseline, IPXEASE_DEPLOYMENT_ENVIRONMENT: "preview" },
      { ...baseline, BETTER_AUTH_URL: "not a URL" },
      { ...baseline, BETTER_AUTH_URL: "https://user@auth.test.invalid" },
      { ...baseline, BETTER_AUTH_URL: "https://auth.test.invalid/path" },
      { ...baseline, BETTER_AUTH_URL: "https://auth.test.invalid?query=1" },
      { ...baseline, BETTER_AUTH_URL: "https://auth.test.invalid#fragment" },
      { ...baseline, BETTER_AUTH_RP_ID: "invalid host!" },
      { ...baseline, BETTER_AUTH_RP_ID: "other.test.invalid" },
      {
        ...baseline,
        IPXEASE_DEPLOYMENT_ENVIRONMENT: "production",
        BETTER_AUTH_URL: "https://pxease.com",
        BETTER_AUTH_RP_ID: "other.example",
      },
      { ...baseline, BETTER_AUTH_SECRET: "s".repeat(31) },
      {
        ...baseline,
        BETTER_AUTH_TRUSTED_ORIGINS: "https://auth.test.invalid,",
      },
      { ...baseline, BETTER_AUTH_TRUSTED_ORIGINS: "not a URL" },
      { ...baseline, BETTER_AUTH_TRUSTED_ORIGINS: "http://auth.test.invalid" },
      {
        ...baseline,
        BETTER_AUTH_TRUSTED_ORIGINS: "https://auth.test.invalid,https://auth.test.invalid",
      },
    ];
    for (const source of invalidSources) assert.throws(() => readAuthEnvironment(source));
  });

  test("freezes the reviewed host-only cookie and fresh-session policy", () => {
    assert.equal(AUTH_COOKIE_PREFIX, "__Host-ipxease");
    assert.equal(HOST_ONLY_COOKIE_OPTIONS.useSecureCookies, false);
    assert.deepEqual(HOST_ONLY_COOKIE_OPTIONS.defaultCookieAttributes, {
      secure: true,
      httpOnly: true,
      sameSite: "lax",
      path: "/",
    });
    assert.equal("database" in HOST_ONLY_COOKIE_OPTIONS, false);
    assert.equal(SESSION_OPTIONS.freshAge, AUTH_FRESH_SECONDS);
    assert.equal(SESSION_OPTIONS.cookieCache.enabled, false);
  });

  test("rejects unknown, script-readable, cross-domain, or weak cookies", () => {
    const valid = `${AUTH_COOKIE_PREFIX}.session_token=value; Path=/; Secure; HttpOnly; SameSite=Lax`;
    assert.equal(reviewAuthSetCookie(valid).name, `${AUTH_COOKIE_PREFIX}.session_token`);
    assert.throws(() => reviewAuthSetCookie("other=value; Path=/; Secure; HttpOnly; SameSite=Lax"));
    assert.throws(() =>
      reviewAuthSetCookie(`${AUTH_COOKIE_PREFIX}.x=value; Path=/; Secure; SameSite=Lax`),
    );
    assert.throws(() =>
      reviewAuthSetCookie(`${AUTH_COOKIE_PREFIX}.x=value; Path=/; Secure; HttpOnly; SameSite=None`),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value; Path=/; Domain=pxease.com; Secure; HttpOnly; SameSite=Lax`,
      ),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value; Path=/; Path=/account; Secure; HttpOnly; SameSite=Lax`,
      ),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value; Path=/; Secure; HttpOnly; SameSite=Lax; SameSite=None`,
      ),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value; Path=/; Secure; HttpOnly; SameSite=Lax; Partitioned`,
      ),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value; Path=/; Max-Age=9999999; Secure; HttpOnly; SameSite=Lax`,
      ),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value; Path=/; Max-Age=60; Max-Age=120; Secure; HttpOnly; SameSite=Lax`,
      ),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value; Path=/; Expires=not-a-date; Secure; HttpOnly; SameSite=Lax`,
      ),
    );
    assert.throws(() =>
      reviewAuthSetCookie(
        `${AUTH_COOKIE_PREFIX}.x=value\r\nSet-Cookie: injected=value; Path=/; Secure; HttpOnly; SameSite=Lax`,
      ),
    );
  });

  test("accepts only bounded optional attributes and one exact ceremony cookie", () => {
    const name = `${AUTH_COOKIE_PREFIX}.ceremony`;
    const valid = `${name}=opaque; Path=/; Max-Age=0; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Priority=High; Secure; HttpOnly; SameSite=Strict`;
    assert.equal(reviewAuthSetCookie(valid).name, name);
    assert.equal(readReviewedAuthCookieValue([valid], name), "opaque");
    assert.equal(readReviewedAuthCookieValue([], name), null);
    assert.equal(readReviewedAuthCookieValue([valid, valid], name), null);
    assert.equal(
      readReviewedAuthCookieValue([`${name}=; Path=/; Secure; HttpOnly; SameSite=Lax`], name),
      null,
    );
    assert.equal(
      readReviewedAuthCookieValue(
        [`${name}=${"x".repeat(4_097)}; Path=/; Secure; HttpOnly; SameSite=Lax`],
        name,
      ),
      null,
    );

    for (const serialized of [
      `${AUTH_COOKIE_PREFIX}.missing-separator`,
      `${AUTH_COOKIE_PREFIX}.bad name=value; Path=/; Secure; HttpOnly; SameSite=Lax`,
      `${name}=value; Path=/; Max-Age=01; Secure; HttpOnly; SameSite=Lax`,
      `${name}=value; Path=/; Expires=; Secure; HttpOnly; SameSite=Lax`,
      `${name}=value; Path=/; Expires=${"x".repeat(65)}; Secure; HttpOnly; SameSite=Lax`,
      `${name}=value; Path=/; Priority=Low; Priority=High; Secure; HttpOnly; SameSite=Lax`,
      "x".repeat(8_193),
    ]) {
      assert.throws(() => reviewAuthSetCookie(serialized));
    }
  });
});

describe("deny-by-default Better Auth HTTP surface", () => {
  test("wires the reviewed Better Auth plugins without mounting OAuth", () => {
    const options = createBetterAuthOptions({
      environment: readAuthEnvironment({
        IPXEASE_DEPLOYMENT_ENVIRONMENT: "test",
        BETTER_AUTH_URL: "https://auth.test.invalid",
        BETTER_AUTH_RP_ID: "auth.test.invalid",
        BETTER_AUTH_TRUSTED_ORIGINS: "https://auth.test.invalid",
        BETTER_AUTH_SECRET: "s".repeat(64),
      }),
      database: {} as never,
      rateLimit: {} as never,
      notifications: {} as never,
      passkeys: {} as never,
      sessions: {} as never,
      organisations: {} as never,
      now: () => new Date("2026-08-29T12:00:00.000Z"),
    });
    const plugins = options.plugins ?? [];
    const pluginIds = plugins.map((plugin) => plugin.id);
    assert.deepEqual(pluginIds, ["have-i-been-pwned", "two-factor", "passkey", "organization"]);
    assert.equal(
      pluginIds.some((id) => id.includes("oauth")),
      false,
    );
    assert.equal(options.emailAndPassword?.requireEmailVerification, true);
    assert.equal(options.emailAndPassword?.revokeSessionsOnPasswordReset, true);
    assert.deepEqual(options.disabledPaths, [
      "/sign-up/email",
      "/sign-in/email",
      "/send-verification-email",
      "/verify-email",
      "/request-password-reset",
      "/reset-password",
      "/change-password",
      "/change-email",
      "/update-user",
      "/delete-user",
      "/list-sessions",
      "/revoke-session",
      "/revoke-sessions",
      "/revoke-other-sessions",
      "/passkey/list-user-passkeys",
      "/passkey/delete-passkey",
      "/passkey/update-passkey",
      "/two-factor/enable",
      "/two-factor/disable",
      "/two-factor/get-totp-uri",
      "/two-factor/verify-totp",
      "/two-factor/verify-backup-code",
      "/two-factor/generate-backup-codes",
    ]);
  });

  test("allows only the four reviewed passkey protocol endpoints", () => {
    const allowed = [
      ["GET", "/api/auth/passkey/generate-authenticate-options"],
      ["POST", "/api/auth/passkey/verify-authentication"],
      ["GET", "/api/auth/passkey/generate-register-options"],
      ["POST", "/api/auth/passkey/verify-registration"],
    ] as const;
    for (const [method, path] of allowed) {
      assert.equal(authorizeBetterAuthHttpRequest(method, path).allowed, true);
    }
  });

  test("denies direct identity, session, organisation, method, and encoded path bypasses", () => {
    for (const [method, path] of [
      ["POST", "/api/auth/sign-in/email"],
      ["GET", "/api/auth/list-sessions"],
      ["POST", "/api/auth/organization/create"],
      ["DELETE", "/api/auth/passkey/delete-passkey"],
      ["GET", "/api/auth/passkey%2Fgenerate-authenticate-options"],
      ["GET", "/outside/api/auth/passkey/generate-authenticate-options"],
    ] as const) {
      assert.equal(authorizeBetterAuthHttpRequest(method, path).allowed, false);
    }
    assert.equal(isOrganisationHttpPath("/api/auth/organization/invite-member"), true);
  });
});

describe("signed double-submit CSRF", () => {
  const now = new Date("2026-08-29T12:00:00.000Z");
  const manager = createSignedDoubleSubmitCsrfManager("k".repeat(64), (length) =>
    new Uint8Array(length).fill(7),
  );

  test("binds the header and HttpOnly cookie to purpose, credential, and expiry", async () => {
    const issued = await manager.issue({
      purpose: "recovery_codes_reveal:totp_enrolment",
      credentialSubject: SUBJECT,
      now,
    });
    const cookie = issued.setCookie.split(";", 1)[0];
    assert.match(issued.setCookie, /; Secure; HttpOnly; SameSite=Strict$/u);
    assert.ok(cookie?.startsWith(`${AUTH_CSRF_COOKIE_NAME}=`));

    const request = new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
      method: "POST",
      headers: {
        cookie: cookie ?? "",
        [AUTH_CSRF_HEADER_NAME]: issued.token,
      },
    });
    assert.deepEqual(
      await manager.verify({
        purpose: "recovery_codes_reveal:totp_enrolment",
        credentialSubject: SUBJECT,
        request,
        now,
      }),
      { mechanism: "signed_double_submit", verified: true },
    );
    assert.equal(
      (
        await manager.verify({
          purpose: "licence_reveal",
          credentialSubject: SUBJECT,
          request,
          now,
        })
      ).verified,
      false,
    );
    assert.equal(
      (
        await manager.verify({
          purpose: "recovery_codes_reveal:totp_enrolment",
          credentialSubject: "h1_other_abcdefghijklmnopqrstuvwxyz" as never,
          request,
          now,
        })
      ).verified,
      false,
    );
    assert.equal(
      (
        await manager.verify({
          purpose: "recovery_codes_reveal:totp_enrolment",
          credentialSubject: SUBJECT,
          request,
          now: new Date(issued.expiresAt.getTime() + 1_000),
        })
      ).verified,
      false,
    );
  });

  test("rejects a mismatched or tampered presented value", async () => {
    const issued = await manager.issue({
      purpose: "recovery_codes_reveal:totp_enrolment",
      credentialSubject: SUBJECT,
      now,
    });
    const request = new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
      method: "POST",
      headers: {
        cookie: issued.setCookie.split(";", 1)[0] ?? "",
        [AUTH_CSRF_HEADER_NAME]: `${issued.token}x`,
      },
    });
    assert.equal(
      (
        await manager.verify({
          purpose: "recovery_codes_reveal:totp_enrolment",
          credentialSubject: SUBJECT,
          request,
          now,
        })
      ).verified,
      false,
    );
  });
});

describe("closed validation and secret-response parsing", () => {
  test("normalizes identity input while keeping password validation generic", () => {
    assert.equal(normalizeEmail("Person@Example.COM"), "person@example.com");
    assert.equal(normalizeEmail(" person@example.com"), null);

    const form = new FormData();
    form.set("name", " Person ");
    form.set("email", "Person@Example.COM");
    form.set("password", "short");
    form.set("confirmPassword", "different");
    const result = validateRegistration(form);
    assert.equal(result.valid, false);
    if (!result.valid) {
      assert.deepEqual(result.fieldErrors.password, ["too_short"]);
      assert.deepEqual(result.fieldErrors.confirmPassword, ["mismatch"]);
      assert.deepEqual(result.fieldErrors.acceptTerms, ["required"]);
    }
  });

  test("accepts only exact TOTP, action-reference, provisioning, and recovery formats", () => {
    const totp = new FormData();
    totp.set("code", "123-456");
    assert.deepEqual(validateTotpForm(totp), {
      valid: true,
      value: { code: "123456" },
    });
    assert.equal(isOpaqueActionReference("A".repeat(20)), true);
    assert.equal(isOpaqueActionReference("short"), false);
    assert.equal(
      manualKeyFromProvisioningUri("otpauth://totp/IPXEase:user?secret=ABCDEFGHIJKLMNOP"),
      "ABCDEFGHIJKLMNOP",
    );
    assert.throws(() =>
      manualKeyFromProvisioningUri("https://example.invalid/?secret=ABCDEFGHIJKLMNOP"),
    );
    assert.equal(
      isSafeRecoveryCodeSet([
        "AAAAA-BBBBB",
        "CCCCC-DDDDD",
        "EEEEE-FFFFF",
        "GGGGG-HHHHH",
        "IIIII-JJJJJ",
        "KKKKK-LLLLL",
      ]),
      true,
    );
  });

  test("accepts required Vary fields plus valid Next router cache-key fields", () => {
    const acceptedVaryValues = [
      "Cookie, Authorization",
      "cookie, AUTHORIZATION",
      "rsc, next-router-state-tree, next-router-prefetch, next-router-segment-prefetch, Cookie, Authorization",
      "Cookie, Authorization, x-valid_cache-key",
      "Cookie, Cookie, Authorization",
    ];
    for (const vary of acceptedVaryValues) {
      const headers = new Headers({ ...RECOVERY_SECRET_RESPONSE_HEADERS, Vary: vary });
      assert.equal(hasRecoverySecretResponsePolicy(headers), true, vary);
    }

    const combined = new Headers(RECOVERY_SECRET_RESPONSE_HEADERS);
    combined.delete("Vary");
    combined.append("Vary", "RSC, Next-Router-State-Tree");
    combined.append("Vary", "Cookie, Authorization");
    assert.equal(hasRecoverySecretResponsePolicy(combined), true);
  });

  test("rejects missing, empty, wildcard, incomplete, or malformed Vary fields", () => {
    const rejectedVaryValues = [
      "",
      "   ",
      "*",
      "Cookie",
      "Authorization",
      "Cookie,",
      ",Cookie, Authorization",
      "Cookie,,Authorization",
      "Cookie, Authorization, *",
      "Cookie, Authorization, Next Router",
      "Cookie; Authorization",
      'Cookie, Authorization, "RSC"',
    ];
    for (const vary of rejectedVaryValues) {
      const headers = new Headers({ ...RECOVERY_SECRET_RESPONSE_HEADERS, Vary: vary });
      assert.equal(hasRecoverySecretResponsePolicy(headers), false, JSON.stringify(vary));
    }

    const missing = new Headers(RECOVERY_SECRET_RESPONSE_HEADERS);
    missing.delete("Vary");
    assert.equal(hasRecoverySecretResponsePolicy(missing), false);
  });

  test("keeps every non-Vary recovery-secret response header exact", () => {
    for (const [name, expected] of Object.entries(RECOVERY_SECRET_RESPONSE_HEADERS)) {
      if (name === "Vary") continue;
      const missing = new Headers(RECOVERY_SECRET_RESPONSE_HEADERS);
      missing.delete(name);
      assert.equal(hasRecoverySecretResponsePolicy(missing), false, `missing ${name}`);

      const changed = new Headers(RECOVERY_SECRET_RESPONSE_HEADERS);
      changed.set(name, `${expected}, changed`);
      assert.equal(hasRecoverySecretResponsePolicy(changed), false, `changed ${name}`);
    }
  });

  test("returns codes only for bounded, unique, purpose-bound, correlated responses", () => {
    const valid = {
      state: "revealed",
      requestId: REQUEST_ID,
      purpose: "totp_enrolment",
      recoveryCodes: [
        "AAAAA-BBBBB",
        "CCCCC-DDDDD",
        "EEEEE-FFFFF",
        "GGGGG-HHHHH",
        "IIIII-JJJJJ",
        "KKKKK-LLLLL",
      ],
    } as const;
    assert.deepEqual(parseRecoveryCodesRevealResponse(valid, "totp_enrolment"), {
      state: "revealed",
      requestId: REQUEST_ID,
      purpose: "totp_enrolment",
      recoveryCodes: [...valid.recoveryCodes],
    });
    assert.equal(parseRecoveryCodesRevealResponse(valid, "rotation").state, "error");
    assert.equal(
      parseRecoveryCodesRevealResponse(
        {
          ...valid,
          recoveryCodes: ["AAAAA-BBBBB", "AAAAA-BBBBB"],
        },
        "totp_enrolment",
      ).state,
      "error",
    );

    assert.deepEqual(
      readRecoveryCodesProblem({
        state: "session_expired",
        requestId: REQUEST_ID,
        problem: { requestId: REQUEST_ID },
      }),
      { state: "session_expired", requestId: REQUEST_ID },
    );
    assert.equal(
      readRecoveryCodesProblem({
        state: "session_expired",
        requestId: REQUEST_ID,
        problem: { requestId: "11234567-89ab-4def-8abc-0123456789ab" },
      }).state,
      "error",
    );
  });
});

describe("account-enumeration timing policy", () => {
  test("pads every outcome to the same monotonic minimum without shared state", async () => {
    let now = 1_000;
    const delays: number[] = [];
    const policy = createAuthEnumerationTimingPolicy({
      minimumDurationMs: 500,
      now: () => now,
      async delay(milliseconds) {
        delays.push(milliseconds);
      },
    });
    const startedAt = policy.start();
    now += 125;
    await policy.complete({ operation: "password_reset_request", startedAt });
    assert.deepEqual(delays, [375]);

    now += 1_000;
    await policy.complete({
      operation: "verification_request",
      startedAt: now - 600,
    });
    assert.deepEqual(delays, [375]);
  });

  test("fails closed when the monotonic clock moves backwards", async () => {
    const policy = createAuthEnumerationTimingPolicy({
      minimumDurationMs: 500,
      now: () => 10,
      async delay() {},
    });
    await assert.rejects(() => policy.complete({ operation: "login", startedAt: 20 }));
  });
});
