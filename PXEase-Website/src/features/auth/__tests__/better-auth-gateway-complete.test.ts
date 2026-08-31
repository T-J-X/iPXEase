/* oxlint-disable typescript/no-unsafe-type-assertion -- deliberately protocol-shaped Better Auth doubles */
// cspell:words enrollment otpauth
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import { APIError } from "better-auth/api";

import { createBetterAuthIdentityGateway } from "../server/better-auth-identity-gateway";

vi.mock("server-only", () => ({}));

const NOW = new Date("2026-08-29T12:00:00.000Z");
const HEADERS = new Headers({
  "set-cookie": "__Host-ipxease.session=value; Path=/; Secure; HttpOnly; SameSite=Lax",
});
const CODES = [
  "AAAA-BBBB-CCCC",
  "DDDD-EEEE-FFFF",
  "GGGG-HHHH-IIII",
  "JJJJ-KKKK-LLLL",
  "MMMM-NNNN-OOOO",
  "PPPP-QQQQ-RRRR",
];

function session(id: string, token: string, userAgent?: string) {
  return {
    id,
    token,
    createdAt: NOW,
    updatedAt: NOW,
    expiresAt: new Date(NOW.getTime() + 60_000),
    userAgent,
  };
}

function completeGateway() {
  const sessions = [
    session("session_current", "token_current", "Mozilla/5.0 Macintosh Safari/605.1"),
    session("session_edge", "token_edge", "Mozilla/5.0 iPhone Edg/120"),
    session("session_firefox", "token_firefox", "Mozilla/5.0 Android Firefox/120"),
    session("session_chrome", "token_chrome", "Mozilla/5.0 Windows Chrome/120"),
    session("session_linux", "token_linux", "Mozilla/5.0 Linux Chromium/120"),
    session("session_unknown", "token_unknown"),
  ];
  const auth = {
    api: {
      async signUpEmail() {
        return {
          response: { user: { id: "user_1", email: "person@example.com" } },
          headers: HEADERS,
        };
      },
      async signInEmail() {
        return {
          response: { token: "token_current", user: { id: "user_1" } },
          headers: HEADERS,
        };
      },
      async sendVerificationEmail() {
        return { response: {}, headers: HEADERS };
      },
      async requestPasswordReset() {
        return { response: {}, headers: HEADERS };
      },
      async verifyEmail() {
        return { response: {}, headers: HEADERS };
      },
      async resetPassword() {
        return { response: {}, headers: HEADERS };
      },
      async changePassword() {
        return { response: {}, headers: HEADERS };
      },
      async changeEmail() {
        return { response: {}, headers: HEADERS };
      },
      async signOut() {
        return { response: { success: true }, headers: HEADERS };
      },
      async verifyTOTP() {
        return {
          response: { token: "token_current", user: { id: "user_1" } },
          headers: HEADERS,
        };
      },
      async verifyBackupCode() {
        return {
          response: { token: "token_current", user: { id: "user_1" } },
          headers: HEADERS,
        };
      },
      async enableTwoFactor() {
        return {
          response: {
            method: "totp",
            totpURI: "otpauth://totp/IPXEase?secret=ABCDEFGHIJKLMNOP",
            backupCodes: CODES,
          },
          headers: HEADERS,
        };
      },
      async disableTwoFactor() {
        return { response: { status: true }, headers: HEADERS };
      },
      async generateBackupCodes() {
        return {
          response: { status: true, backupCodes: CODES },
          headers: HEADERS,
        };
      },
      async listSessions() {
        return { response: sessions, headers: HEADERS };
      },
      async revokeSession() {
        return { response: { status: true }, headers: HEADERS };
      },
      async revokeOtherSessions() {
        return { response: { status: true }, headers: HEADERS };
      },
      async listPasskeys() {
        return {
          response: [
            { id: "passkey_named", name: "Laptop", createdAt: NOW },
            { id: "passkey_blank", name: " ", createdAt: NOW },
            { id: "passkey_default", createdAt: NOW },
          ],
          headers: HEADERS,
        };
      },
      async updatePasskey() {
        return {
          response: {
            passkey: { id: "passkey_named", name: "Renamed", createdAt: NOW },
          },
          headers: HEADERS,
        };
      },
      async deletePasskey() {
        return { response: { status: true }, headers: HEADERS };
      },
    },
  } as never;
  const profile = Object.freeze({
    displayName: "Person",
    maskedEmail: "p•••@example.com",
    locale: "en-GB",
    emailVerified: true,
    productUpdatesEnabled: false,
    securityNoticesRequired: true as const,
    createdAt: NOW.toISOString(),
    updatedAt: NOW.toISOString(),
  });
  const projection = {
    async resolveSessionIdByToken(token: string) {
      return sessions.find((value) => value.token === token)?.id ?? null;
    },
    async matchTotpTimeStep() {
      return { state: "accepted" as const, timeStep: 1_788_764_399 };
    },
    async readProfile() {
      return profile;
    },
    async updateProfile(input: {
      displayName: string;
      locale: string;
      productUpdatesEnabled: boolean;
    }) {
      return Object.freeze({
        ...profile,
        displayName: input.displayName,
        locale: input.locale,
        productUpdatesEnabled: input.productUpdatesEnabled,
      });
    },
    async readSecuritySummary() {
      return Object.freeze({
        passwordConfigured: true,
        totp: Object.freeze({ enabled: true, enrolledAt: NOW.toISOString() }),
        recoveryCodes: Object.freeze({
          remaining: 6,
          lastRegeneratedAt: NOW.toISOString(),
        }),
      });
    },
  } as never;
  return createBetterAuthIdentityGateway({ auth, projection });
}

function request() {
  return { headers: new Headers() };
}

describe("complete Better Auth gateway translations", () => {
  test("maps every identity operation to a closed gateway result", async () => {
    const gateway = completeGateway();
    const results = await Promise.all([
      gateway.registerWithPassword({
        name: "Person",
        email: "person@example.com",
        password: "correct horse battery staple",
        returnPath: "/account",
        ...request(),
      }),
      gateway.signInWithPassword({
        email: "person@example.com",
        password: "correct horse battery staple",
        ...request(),
      }),
      gateway.requestVerificationEmail({
        email: "person@example.com",
        ...request(),
      }),
      gateway.requestPasswordReset({
        email: "person@example.com",
        returnPath: "/account",
        ...request(),
      }),
      gateway.verifyEmailToken({ token: "verification_token", ...request() }),
      gateway.resetPassword({
        token: "reset_token",
        password: "new correct horse battery staple",
        ...request(),
      }),
      gateway.changePassword({
        currentPassword: "correct horse battery staple",
        newPassword: "new correct horse battery staple",
        ...request(),
      }),
      gateway.requestEmailChange({ newEmail: "new@example.com", ...request() }),
      gateway.signOut(request()),
      gateway.verifyTotp({
        code: "123456",
        trustDevice: false,
        now: NOW,
        ...request(),
      }),
      gateway.verifyRecoveryCode({
        code: "AAAA-BBBB-CCCC",
        trustDevice: false,
        ...request(),
      }),
      gateway.beginTotpEnrollment({
        password: "correct horse battery staple",
        ...request(),
      }),
      gateway.disableTotp(request()),
      gateway.regenerateRecoveryCodes(request()),
      gateway.listSessions({
        currentSessionId: "session_current",
        ...request(),
      }),
      gateway.revokeSession({ sessionId: "session_edge", ...request() }),
      gateway.revokeOtherSessions({
        currentSessionId: "session_current",
        ...request(),
      }),
      gateway.listPasskeys(request()),
      gateway.renamePasskey({
        passkeyId: "passkey_named",
        name: "Renamed",
        ...request(),
      }),
      gateway.deletePasskey({ passkeyId: "passkey_named", ...request() }),
      gateway.readProfile({ principal: {} as never }),
      gateway.updateProfile({
        principal: {} as never,
        displayName: "Updated",
        locale: "en-GB",
        productUpdatesEnabled: true,
      }),
      gateway.readSecuritySummary({ principal: {} as never, ...request() }),
    ]);
    assert.equal(
      results.every((result) => result.ok),
      true,
    );
    const emailChange = await gateway.requestEmailChange({
      newEmail: "new@example.com",
      ...request(),
    });
    assert.equal(emailChange?.ok, true);
    if (emailChange?.ok) assert.equal(emailChange.value.maskedNewEmail, "n••@example.com");

    const sessions = await gateway.listSessions({
      currentSessionId: "session_current",
      ...request(),
    });
    assert.equal(sessions.ok, true);
    if (sessions.ok) {
      assert.deepEqual(
        sessions.value.map((value) => [value.browser, value.platform]),
        [
          ["Safari", "macOS"],
          ["Microsoft Edge", "iOS or iPadOS"],
          ["Firefox", "Android"],
          ["Google Chrome", "Windows"],
          ["Unknown browser", "Linux"],
          ["Unknown browser", "Unknown platform"],
        ],
      );
    }
  });

  test("fails closed when Better Auth returns incomplete or contradictory success payloads", async () => {
    const invalidMethods = [
      ["signInEmail", { response: { user: { id: "user_1" } }, headers: new Headers() }],
      ["signOut", { response: { success: false }, headers: new Headers() }],
      ["enableTwoFactor", { response: { method: "sms" }, headers: new Headers() }],
      ["disableTwoFactor", { response: { status: false }, headers: new Headers() }],
      ["generateBackupCodes", { response: { status: false }, headers: new Headers() }],
      ["revokeOtherSessions", { response: { status: false }, headers: new Headers() }],
    ] as const;
    const states = await Promise.all(
      invalidMethods.map(async ([method, response]) => {
        const auth = {
          api: new Proxy(
            {},
            {
              get: (_target, property) =>
                property === method
                  ? async () => response
                  : async () => ({ response: [], headers: new Headers() }),
            },
          ),
        } as never;
        const projection = {
          async resolveSessionIdByToken() {
            return null;
          },
          async matchTotpTimeStep() {
            return { state: "accepted" as const, timeStep: 1 };
          },
        } as never;
        const gateway = createBetterAuthIdentityGateway({ auth, projection });
        if (method === "signInEmail") {
          return gateway.signInWithPassword({
            email: "person@example.com",
            password: "x",
            ...request(),
          });
        }
        if (method === "signOut") return gateway.signOut(request());
        if (method === "enableTwoFactor") return gateway.beginTotpEnrollment(request());
        if (method === "disableTwoFactor") return gateway.disableTotp(request());
        if (method === "generateBackupCodes") return gateway.regenerateRecoveryCodes(request());
        return gateway.revokeOtherSessions({
          currentSessionId: "session_current",
          ...request(),
        });
      }),
    );
    assert.equal(
      states.every((result) => !result.ok && result.failure === "dependency_unavailable"),
      true,
    );
  });

  test("maps vendor status and code variants without exposing their messages", async () => {
    const variants = [
      ["USER_ALREADY_EXISTS", "already_exists"],
      ["USER_ALREADY_EXISTS_USE_ANOTHER_EMAIL", "already_exists"],
      ["PASSWORD_COMPROMISED", "password_rejected"],
      ["EMAIL_NOT_VERIFIED", "verification_required"],
      ["INVALID_EMAIL_OR_PASSWORD", "invalid_credentials"],
      ["INVALID_PASSWORD", "invalid_credentials"],
      ["INVALID_CODE", "invalid_credentials"],
      ["INVALID_BACKUP_CODE", "invalid_credentials"],
      ["INVALID_TOKEN", "invalid_or_expired"],
      ["TOKEN_EXPIRED", "invalid_or_expired"],
      ["INVALID_TWO_FACTOR_COOKIE", "invalid_or_expired"],
      ["SESSION_EXPIRED", "invalid_or_expired"],
    ] as const;
    const results = await Promise.all(
      variants.map(async ([code]) => {
        const gateway = createBetterAuthIdentityGateway({
          auth: {
            api: {
              async signUpEmail() {
                throw APIError.from("BAD_REQUEST", {
                  code,
                  message: "private vendor detail",
                });
              },
            },
          } as never,
          projection: {} as never,
        });
        return gateway.registerWithPassword({
          name: "Person",
          email: "person@example.com",
          password: "correct horse battery staple",
          returnPath: "/account",
          ...request(),
        });
      }),
    );
    assert.deepEqual(
      results.map((result) => (result.ok ? "success" : result.failure)),
      variants.map(([, expected]) => expected),
    );
    assert.equal(JSON.stringify(results).includes("private vendor detail"), false);
  });

  test("maps unmapped vendor statuses to the closed dependency and authorization failures", async () => {
    const variants = [
      ["UNAUTHORIZED", "invalid_credentials"],
      ["NOT_FOUND", "not_found_or_forbidden"],
      ["CONFLICT", "conflict"],
      ["TOO_MANY_REQUESTS", "rate_limited"],
      ["BAD_GATEWAY", "dependency_unavailable"],
      ["SERVICE_UNAVAILABLE", "dependency_unavailable"],
      ["GATEWAY_TIMEOUT", "dependency_unavailable"],
      ["INTERNAL_SERVER_ERROR", "internal"],
      ["BAD_REQUEST", "invalid_or_expired"],
    ] as const;
    const results = await Promise.all(
      variants.map(async ([status]) => {
        const gateway = createBetterAuthIdentityGateway({
          auth: {
            api: {
              async signUpEmail() {
                throw APIError.from(status, {
                  code: "UNMAPPED_VENDOR_CODE",
                  message: "private vendor detail",
                });
              },
            },
          } as never,
          projection: {} as never,
        });
        return gateway.registerWithPassword({
          name: "Person",
          email: "person@example.com",
          password: "correct horse battery staple",
          returnPath: "/account",
          ...request(),
        });
      }),
    );
    assert.deepEqual(
      results.map((result) => (result.ok ? "success" : result.failure)),
      variants.map(([, expected]) => expected),
    );

    const nonApiGateway = createBetterAuthIdentityGateway({
      auth: {
        api: {
          async signUpEmail() {
            throw new Error("private dependency detail");
          },
        },
      } as never,
      projection: {} as never,
    });
    assert.deepEqual(
      await nonApiGateway.registerWithPassword({
        name: "Person",
        email: "person@example.com",
        password: "correct horse battery staple",
        returnPath: "/account",
        ...request(),
      }),
      { ok: false, failure: "dependency_unavailable" },
    );
  });

  test("fails closed when TOTP matching storage is unavailable", async () => {
    const auth = {
      api: {
        async verifyTOTP() {
          throw new Error("must not run");
        },
      },
    } as never;
    const unavailable = createBetterAuthIdentityGateway({
      auth,
      projection: {
        async matchTotpTimeStep() {
          return { state: "unavailable" as const };
        },
      } as never,
    });
    const throwing = createBetterAuthIdentityGateway({
      auth,
      projection: {
        async matchTotpTimeStep() {
          throw new Error("database unavailable");
        },
      } as never,
    });
    const input = {
      code: "123456",
      trustDevice: false as const,
      now: NOW,
      ...request(),
    };
    assert.deepEqual(await unavailable.verifyTotp(input), {
      ok: false,
      failure: "dependency_unavailable",
    });
    assert.deepEqual(await throwing.verifyTotp(input), {
      ok: false,
      failure: "dependency_unavailable",
    });
  });
});
