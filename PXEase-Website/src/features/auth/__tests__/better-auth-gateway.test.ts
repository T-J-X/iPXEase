/* oxlint-disable typescript/no-unsafe-type-assertion, typescript/no-unnecessary-type-assertion -- deliberately incomplete Better Auth protocol doubles */
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import { APIError } from "better-auth/api";

import { createBetterAuthIdentityGateway } from "../server/better-auth-identity-gateway";

vi.mock("server-only", () => ({}));

function projection() {
  return {
    async resolveSessionIdByToken(token: string) {
      return token === "raw_session_secret" ? "session_safe_id" : null;
    },
    async matchTotpTimeStep() {
      throw new Error("not used");
    },
    async readProfile() {
      throw new Error("not used");
    },
    async updateProfile() {
      throw new Error("not used");
    },
    async readSecuritySummary() {
      throw new Error("not used");
    },
  };
}

describe("Better Auth identity gateway", () => {
  test("handles the two-factor redirect without requiring Better Auth to expose a user", async () => {
    const auth = {
      api: {
        async signInEmail() {
          return {
            response: { twoFactorRedirect: true, twoFactorMethods: ["totp"] },
            headers: new Headers({
              "set-cookie":
                "__Host-ipxease.two_factor=value; Path=/; Secure; HttpOnly; SameSite=Lax",
            }),
          };
        },
      },
    } as never;
    const gateway = createBetterAuthIdentityGateway({
      auth,
      projection: projection() as never,
    });
    const result = await gateway.signInWithPassword({
      email: "person@example.com",
      password: "correct horse battery staple",
      headers: new Headers(),
    });

    assert.equal(result.ok, true);
    if (result.ok) {
      assert.deepEqual(result.value, {
        userId: null,
        sessionId: null,
        secondFactorRequired: true,
      });
      assert.equal(result.setCookies.length, 1);
    }
  });

  test("converts a raw session token to a safe internal ID and never returns the token", async () => {
    const auth = {
      api: {
        async signInEmail() {
          return {
            response: {
              token: "raw_session_secret",
              user: { id: "user_1" },
            },
            headers: new Headers(),
          };
        },
      },
    } as never;
    const gateway = createBetterAuthIdentityGateway({
      auth,
      projection: projection() as never,
    });
    const result = await gateway.signInWithPassword({
      email: "person@example.com",
      password: "correct horse battery staple",
      headers: new Headers(),
    });

    assert.equal(result.ok, true);
    if (result.ok) {
      assert.deepEqual(result.value, {
        userId: "user_1",
        sessionId: "session_safe_id",
        secondFactorRequired: false,
      });
      assert.equal(JSON.stringify(result).includes("raw_session_secret"), false);
    }
  });

  test("lists and revokes by safe session ID while keeping Better Auth tokens server-only", async () => {
    let revokedToken: string | null = null;
    const sessions = [
      {
        id: "session_safe_id",
        token: "raw_session_secret",
        createdAt: new Date("2026-08-29T10:00:00.000Z"),
        updatedAt: new Date("2026-08-29T11:00:00.000Z"),
        expiresAt: new Date("2026-09-05T10:00:00.000Z"),
        userAgent: "Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15",
      },
    ];
    const auth = {
      api: {
        async listSessions() {
          return { response: sessions, headers: new Headers() };
        },
        async revokeSession(value: { body: { token: string } }) {
          revokedToken = value.body.token;
          return { response: { status: true }, headers: new Headers() };
        },
      },
    } as never;
    const gateway = createBetterAuthIdentityGateway({
      auth,
      projection: projection() as never,
    });
    const listed = await gateway.listSessions({
      currentSessionId: "session_safe_id",
      headers: new Headers(),
    });

    assert.equal(listed.ok, true);
    if (listed.ok) {
      assert.equal(listed.value[0]?.id, "session_safe_id");
      assert.equal(listed.value[0]?.isCurrent, true);
      assert.equal(listed.value[0]?.browser, "Safari");
      assert.equal(JSON.stringify(listed.value).includes("raw_session_secret"), false);
    }

    const revoked = await gateway.revokeSession({
      sessionId: "session_safe_id",
      headers: new Headers(),
    });
    assert.equal(revoked.ok, true);
    assert.equal(revokedToken, "raw_session_secret");
  });

  test("maps Better Auth credential failures to a closed internal reason", async () => {
    const auth = {
      api: {
        async signInEmail() {
          throw APIError.from("UNAUTHORIZED", {
            code: "INVALID_EMAIL_OR_PASSWORD",
            message: "vendor detail must not escape",
          });
        },
      },
    } as never;
    const gateway = createBetterAuthIdentityGateway({
      auth,
      projection: projection() as never,
    });
    const result = await gateway.signInWithPassword({
      email: "person@example.com",
      password: "wrong password value",
      headers: new Headers(),
    });

    assert.deepEqual(result, { ok: false, failure: "invalid_credentials" });
    assert.equal(JSON.stringify(result).includes("vendor detail"), false);
  });

  test("maps the Better Auth compromised-password diagnostic to a closed validation reason", async () => {
    const auth = {
      api: {
        async signUpEmail() {
          throw APIError.from("BAD_REQUEST", {
            code: "PASSWORD_COMPROMISED",
            message: "credential appeared in a vendor breach corpus",
          });
        },
      },
    } as never;
    const gateway = createBetterAuthIdentityGateway({
      auth,
      projection: projection() as never,
    });
    const result = await gateway.registerWithPassword({
      name: "Person",
      email: "person@example.com",
      password: "correct horse battery staple",
      returnPath: "/account",
      headers: new Headers(),
    });

    assert.deepEqual(result, { ok: false, failure: "password_rejected" });
    assert.equal(JSON.stringify(result).includes("breach corpus"), false);
  });

  test("never resolves another user's session identifier to a revocation token", async () => {
    let revokeCalls = 0;
    const auth = {
      api: {
        async listSessions() {
          return {
            response: [
              {
                id: "session_user_1",
                token: "raw_user_1_token",
                createdAt: new Date("2026-08-29T10:00:00.000Z"),
                updatedAt: new Date("2026-08-29T11:00:00.000Z"),
                expiresAt: new Date("2026-09-05T10:00:00.000Z"),
              },
            ],
            headers: new Headers(),
          };
        },
        async revokeSession() {
          revokeCalls += 1;
          return { response: { status: true }, headers: new Headers() };
        },
      },
    } as never;
    const gateway = createBetterAuthIdentityGateway({
      auth,
      projection: projection() as never,
    });
    const result = await gateway.revokeSession({
      sessionId: "session_user_2",
      headers: new Headers(),
    });

    assert.deepEqual(result, { ok: false, failure: "not_found_or_forbidden" });
    assert.equal(revokeCalls, 0);
  });

  test("uses the exact server-matched TOTP counter for replay protection", async () => {
    let verifyCalls = 0;
    const auth = {
      api: {
        async verifyTOTP() {
          verifyCalls += 1;
          return {
            response: {
              token: "raw_session_secret",
              user: { id: "user_1" },
            },
            headers: new Headers(),
          };
        },
      },
    } as never;
    const gateway = createBetterAuthIdentityGateway({
      auth,
      projection: {
        ...projection(),
        async matchTotpTimeStep() {
          return { state: "accepted" as const, timeStep: 1_788_764_399 };
        },
      } as never,
    });
    const result = await gateway.verifyTotp({
      code: "123456",
      headers: new Headers(),
      trustDevice: false,
      now: new Date("2026-08-29T12:00:00.000Z"),
    });
    assert.equal(result.ok, true);
    if (result.ok) assert.equal(result.value.acceptedTimeStep, 1_788_764_399);
    assert.equal(verifyCalls, 1);

    const invalidGateway = createBetterAuthIdentityGateway({
      auth,
      projection: {
        ...projection(),
        async matchTotpTimeStep() {
          return { state: "invalid" as const };
        },
      } as never,
    });
    assert.deepEqual(
      await invalidGateway.verifyTotp({
        code: "654321",
        headers: new Headers(),
        trustDevice: false,
        now: new Date("2026-08-29T12:00:00.000Z"),
      }),
      { ok: false, failure: "invalid_credentials" },
    );
    assert.equal(verifyCalls, 1);
  });
});
