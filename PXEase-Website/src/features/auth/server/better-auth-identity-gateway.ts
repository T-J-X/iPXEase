import "server-only";

// cspell:words Enrollment
import { isAPIError } from "better-auth/api";

import type {
  PasskeySummaryDto,
  ProfileDto,
  SecuritySummaryDto,
  SessionSummaryDto,
} from "../public/models";
import { AUTH_APP_NAME } from "./config";
import type {
  AuthGatewayFailure,
  AuthGatewayResult,
  AuthIdentityGateway,
  AuthRuntimePrincipal,
} from "./ports";
import type { BetterAuthRuntime } from "./better-auth-runtime";

interface BetterAuthSessionRecord {
  readonly id: string;
  readonly token: string;
  readonly createdAt: Date;
  readonly updatedAt: Date;
  readonly expiresAt: Date;
  readonly userAgent?: string | null | undefined;
}

export interface BetterAuthAccountProjection {
  readProfile(principal: AuthRuntimePrincipal): Promise<ProfileDto>;
  updateProfile(input: {
    readonly principal: AuthRuntimePrincipal;
    readonly displayName: string;
    readonly locale: string;
    readonly productUpdatesEnabled: boolean;
  }): Promise<ProfileDto>;
  readSecuritySummary(
    principal: AuthRuntimePrincipal,
  ): Promise<Omit<SecuritySummaryDto, "passkeys">>;
  /** Resolves the opaque Better Auth token without exposing it to a public DTO. */
  resolveSessionIdByToken(token: string): Promise<string | null>;
  /**
   * Resolves the challenge/session owner, decrypts the canonical TOTP secret,
   * and reports the exact accepted counter. Better Auth 1.7.2 verifies a ±1
   * window but returns only a boolean, which is insufficient for replay CAS.
   */
  matchTotpTimeStep(input: {
    readonly code: string;
    readonly headers: Headers;
    readonly now: Date;
  }): Promise<
    | Readonly<{ state: "accepted"; timeStep: number }>
    | Readonly<{ state: "invalid" }>
    | Readonly<{ state: "unavailable" }>
  >;
}

interface GatewaySuccess<Value> {
  readonly response: Value;
  readonly headers: Headers;
}

type PasswordSignInGatewayValue =
  | Readonly<{
      userId: string;
      sessionId: string;
      secondFactorRequired: false;
    }>
  | Readonly<{
      userId: null;
      sessionId: null;
      secondFactorRequired: true;
    }>;

function success<Value>(value: Value, headers: Headers = new Headers()): AuthGatewayResult<Value> {
  return Object.freeze({
    ok: true as const,
    value,
    setCookies: Object.freeze([...headers.getSetCookie()]),
  });
}

function failure<Value>(reason: AuthGatewayFailure): AuthGatewayResult<Value> {
  return Object.freeze({ ok: false as const, failure: reason });
}

function errorCode(error: unknown): string | null {
  if (!isAPIError(error) || typeof error.body !== "object" || error.body === null) return null;
  const code = (error.body as Readonly<{ code?: unknown }>).code;
  return typeof code === "string" && code.length <= 100 ? code : null;
}

function mapApiError(error: unknown): AuthGatewayFailure {
  if (!isAPIError(error)) return "dependency_unavailable";
  const code = errorCode(error);
  if (code === "USER_ALREADY_EXISTS" || code === "USER_ALREADY_EXISTS_USE_ANOTHER_EMAIL") {
    return "already_exists";
  }
  if (code === "PASSWORD_COMPROMISED") return "password_rejected";
  if (code === "EMAIL_NOT_VERIFIED") return "verification_required";
  if (
    code === "INVALID_EMAIL_OR_PASSWORD" ||
    code === "INVALID_PASSWORD" ||
    code === "INVALID_CODE" ||
    code === "INVALID_BACKUP_CODE"
  ) {
    return "invalid_credentials";
  }
  if (
    code === "INVALID_TOKEN" ||
    code === "TOKEN_EXPIRED" ||
    code === "INVALID_TWO_FACTOR_COOKIE" ||
    code === "SESSION_EXPIRED"
  ) {
    return "invalid_or_expired";
  }
  if (error.statusCode === 401) return "invalid_credentials";
  if (error.statusCode === 404) return "not_found_or_forbidden";
  if (error.statusCode === 409) return "conflict";
  if (error.statusCode === 429) return "rate_limited";
  if (error.statusCode === 502 || error.statusCode === 503 || error.statusCode === 504) {
    return "dependency_unavailable";
  }
  return error.statusCode >= 500 ? "internal" : "invalid_or_expired";
}

async function invoke<Value>(
  operation: () => Promise<GatewaySuccess<Value>>,
): Promise<AuthGatewayResult<Value>> {
  try {
    const result = await operation();
    return success(result.response, result.headers);
  } catch (error) {
    return failure(mapApiError(error));
  }
}

function maskEmail(email: string): string {
  const separator = email.lastIndexOf("@");
  if (separator <= 0 || separator === email.length - 1) return "•••";
  const local = email.slice(0, separator);
  const domain = email.slice(separator + 1);
  return `${local.slice(0, 1)}${"•".repeat(Math.min(3, Math.max(1, local.length - 1)))}@${domain}`;
}

function browserName(userAgent: string): string {
  if (/Edg\//u.test(userAgent)) return "Microsoft Edge";
  if (/Firefox\//u.test(userAgent)) return "Firefox";
  if (/Chrome\//u.test(userAgent) && !/Chromium\//u.test(userAgent)) return "Google Chrome";
  if (/Safari\//u.test(userAgent) && !/Chrome\//u.test(userAgent)) return "Safari";
  return "Unknown browser";
}

function platformName(userAgent: string): string {
  if (/(?:iPhone|iPad|iPod)/u.test(userAgent)) return "iOS or iPadOS";
  if (/Android/u.test(userAgent)) return "Android";
  if (/Windows/u.test(userAgent)) return "Windows";
  if (/Macintosh|Mac OS X/u.test(userAgent)) return "macOS";
  if (/Linux/u.test(userAgent)) return "Linux";
  return "Unknown platform";
}

function sessionSummary(
  session: BetterAuthSessionRecord,
  currentSessionId: string,
): SessionSummaryDto {
  const userAgent = session.userAgent ?? "";
  const browser = browserName(userAgent);
  const platform = platformName(userAgent);
  const isCurrent = session.id === currentSessionId;
  return Object.freeze({
    id: session.id,
    label: isCurrent ? "This session" : `${browser} on ${platform}`,
    browser,
    platform,
    approximateLocation: null,
    firstSeenAt: session.createdAt.toISOString(),
    lastSeenAt: session.updatedAt.toISOString(),
    expiresAt: session.expiresAt.toISOString(),
    isCurrent,
  });
}

function passkeySummary(passkey: {
  readonly id: string;
  readonly name?: string | undefined;
  readonly createdAt: Date;
}): PasskeySummaryDto {
  return Object.freeze({
    id: passkey.id,
    name: passkey.name?.trim() || "Passkey",
    createdAt: passkey.createdAt.toISOString(),
    // Better Auth 1.7.2 does not persist a last-used timestamp.
    lastUsedAt: null,
  });
}

export function createBetterAuthIdentityGateway(input: {
  readonly auth: BetterAuthRuntime;
  readonly projection: BetterAuthAccountProjection;
}): AuthIdentityGateway {
  const { auth, projection } = input;

  async function rawSessions(
    headers: Headers,
  ): Promise<AuthGatewayResult<readonly BetterAuthSessionRecord[]>> {
    return invoke(async () => {
      const result = await auth.api.listSessions({
        headers,
        returnHeaders: true,
      });
      return { response: result.response, headers: result.headers };
    });
  }

  async function rawPasskeys(headers: Headers) {
    return invoke(async () => {
      const result = await auth.api.listPasskeys({
        headers,
        returnHeaders: true,
      });
      return { response: result.response, headers: result.headers };
    });
  }

  const gateway: AuthIdentityGateway = {
    registerWithPassword(registration) {
      return invoke(async () => {
        const result = await auth.api.signUpEmail({
          body: {
            name: registration.name,
            email: registration.email,
            password: registration.password,
            rememberMe: false,
          },
          headers: registration.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({
            userId: result.response.user.id,
            email: result.response.user.email,
          }),
          headers: result.headers,
        };
      });
    },

    signInWithPassword(credentials) {
      return invoke<PasswordSignInGatewayValue>(async () => {
        const result = await auth.api.signInEmail({
          body: {
            email: credentials.email,
            password: credentials.password,
            rememberMe: false,
          },
          headers: credentials.headers,
          returnHeaders: true,
        });
        const response = result.response as typeof result.response &
          Readonly<{
            twoFactorRedirect?: boolean;
            twoFactorMethods?: readonly string[];
            token?: string;
            user?: Readonly<{ id: string }>;
          }>;
        const secondFactorRequired = response.twoFactorRedirect === true;
        if (secondFactorRequired) {
          return {
            response: Object.freeze({
              userId: null,
              sessionId: null,
              secondFactorRequired: true as const,
            }),
            headers: result.headers,
          };
        }
        const userId = response.user?.id;
        if (typeof userId !== "string" || typeof response.token !== "string") {
          throw new Error("Better Auth omitted the authenticated identity");
        }
        const sessionId = await projection.resolveSessionIdByToken(response.token);
        if (sessionId === null) {
          throw new Error("Better Auth session identity could not be resolved");
        }
        return {
          response: Object.freeze({
            userId,
            sessionId,
            secondFactorRequired: false as const,
          }),
          headers: result.headers,
        };
      });
    },

    requestVerificationEmail(request) {
      return invoke(async () => {
        const result = await auth.api.sendVerificationEmail({
          body: { email: request.email },
          headers: request.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({ accepted: true as const }),
          headers: result.headers,
        };
      });
    },

    requestPasswordReset(request) {
      return invoke(async () => {
        const result = await auth.api.requestPasswordReset({
          body: { email: request.email, redirectTo: "/reset-password" },
          headers: request.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({ accepted: true as const }),
          headers: result.headers,
        };
      });
    },

    verifyEmailToken(verification) {
      return invoke(async () => {
        const result = await auth.api.verifyEmail({
          query: { token: verification.token },
          headers: verification.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({ verified: true as const }),
          headers: result.headers,
        };
      });
    },

    resetPassword(reset) {
      return invoke(async () => {
        const result = await auth.api.resetPassword({
          body: { token: reset.token, newPassword: reset.password },
          headers: reset.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({ completed: true as const }),
          headers: result.headers,
        };
      });
    },

    changePassword(change) {
      return invoke(async () => {
        const result = await auth.api.changePassword({
          body: {
            currentPassword: change.currentPassword,
            newPassword: change.newPassword,
            revokeOtherSessions: true,
          },
          headers: change.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({ changed: true as const }),
          headers: result.headers,
        };
      });
    },

    requestEmailChange(change) {
      return invoke(async () => {
        const result = await auth.api.changeEmail({
          body: { newEmail: change.newEmail },
          headers: change.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({
            maskedNewEmail: maskEmail(change.newEmail),
          }),
          headers: result.headers,
        };
      });
    },

    signOut(request) {
      return invoke(async () => {
        const result = await auth.api.signOut({
          body: { disableRedirect: true },
          headers: request.headers,
          returnHeaders: true,
        });
        if (!result.response.success) throw new Error("Better Auth did not revoke the session");
        return {
          response: Object.freeze({ signedOut: true as const }),
          headers: result.headers,
        };
      });
    },

    async verifyTotp(verification) {
      let matched;
      try {
        matched = await projection.matchTotpTimeStep({
          code: verification.code,
          headers: verification.headers,
          now: verification.now,
        });
      } catch {
        return failure("dependency_unavailable");
      }
      if (matched.state === "invalid") return failure("invalid_credentials");
      if (matched.state === "unavailable") return failure("dependency_unavailable");
      return invoke(async () => {
        const result = await auth.api.verifyTOTP({
          body: { code: verification.code, trustDevice: false },
          headers: verification.headers,
          returnHeaders: true,
        });
        const sessionId = await projection.resolveSessionIdByToken(result.response.token);
        if (sessionId === null)
          throw new Error("Better Auth session identity could not be resolved");
        return {
          response: Object.freeze({
            userId: result.response.user.id,
            sessionId,
            acceptedTimeStep: matched.timeStep,
          }),
          headers: result.headers,
        };
      });
    },

    verifyRecoveryCode(verification) {
      return invoke(async () => {
        const result = await auth.api.verifyBackupCode({
          body: {
            code: verification.code,
            disableSession: false,
            trustDevice: false,
          },
          headers: verification.headers,
          returnHeaders: true,
        });
        const sessionId =
          result.response.token === undefined
            ? null
            : await projection.resolveSessionIdByToken(result.response.token);
        if (sessionId === null)
          throw new Error("Better Auth session identity could not be resolved");
        return {
          response: Object.freeze({
            userId: result.response.user.id,
            sessionId,
          }),
          headers: result.headers,
        };
      });
    },

    beginTotpEnrollment(enrolment) {
      return invoke(async () => {
        const result = await auth.api.enableTwoFactor({
          body: {
            ...(enrolment.password === undefined ? {} : { password: enrolment.password }),
            method: "totp",
            issuer: AUTH_APP_NAME,
          },
          headers: enrolment.headers,
          returnHeaders: true,
        });
        if (result.response.method !== "totp") {
          throw new Error("Better Auth selected an unexpected second-factor method");
        }
        return {
          response: Object.freeze({
            provisioningUri: result.response.totpURI,
            recoveryCodes: Object.freeze([...result.response.backupCodes]),
          }),
          headers: result.headers,
        };
      });
    },

    disableTotp(disable) {
      return invoke(async () => {
        const result = await auth.api.disableTwoFactor({
          body: disable.password === undefined ? {} : { password: disable.password },
          headers: disable.headers,
          returnHeaders: true,
        });
        if (!result.response.status) throw new Error("Better Auth did not disable TOTP");
        return {
          response: Object.freeze({ disabled: true as const }),
          headers: result.headers,
        };
      });
    },

    regenerateRecoveryCodes(rotation) {
      return invoke(async () => {
        const result = await auth.api.generateBackupCodes({
          body: rotation.password === undefined ? {} : { password: rotation.password },
          headers: rotation.headers,
          returnHeaders: true,
        });
        if (!result.response.status) throw new Error("Better Auth did not rotate recovery codes");
        return {
          response: Object.freeze({
            recoveryCodes: Object.freeze([...result.response.backupCodes]),
          }),
          headers: result.headers,
        };
      });
    },

    async listSessions(request) {
      const result = await rawSessions(request.headers);
      return result.ok
        ? success(
            Object.freeze(
              result.value.map((session) => sessionSummary(session, request.currentSessionId)),
            ),
          )
        : failure(result.failure);
    },

    async revokeSession(revocation) {
      const sessions = await rawSessions(revocation.headers);
      if (!sessions.ok) return failure(sessions.failure);
      const target = sessions.value.find((session) => session.id === revocation.sessionId);
      if (target === undefined) return failure("not_found_or_forbidden");
      return invoke(async () => {
        const result = await auth.api.revokeSession({
          body: { token: target.token },
          headers: revocation.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({ revoked: result.response.status }),
          headers: result.headers,
        };
      });
    },

    async revokeOtherSessions(revocation) {
      const sessions = await rawSessions(revocation.headers);
      if (!sessions.ok) return failure(sessions.failure);
      const revokedCount = sessions.value.filter(
        (session) => session.id !== revocation.currentSessionId,
      ).length;
      return invoke(async () => {
        const result = await auth.api.revokeOtherSessions({
          headers: revocation.headers,
          returnHeaders: true,
        });
        if (!result.response.status) throw new Error("Better Auth did not revoke other sessions");
        return {
          response: Object.freeze({ revokedCount }),
          headers: result.headers,
        };
      });
    },

    async listPasskeys(request) {
      const result = await rawPasskeys(request.headers);
      return result.ok
        ? success(Object.freeze(result.value.map(passkeySummary)))
        : failure(result.failure);
    },

    renamePasskey(rename) {
      return invoke(async () => {
        const result = await auth.api.updatePasskey({
          body: { id: rename.passkeyId, name: rename.name },
          headers: rename.headers,
          returnHeaders: true,
        });
        return {
          response: passkeySummary(result.response.passkey),
          headers: result.headers,
        };
      });
    },

    deletePasskey(deletion) {
      return invoke(async () => {
        const result = await auth.api.deletePasskey({
          body: { id: deletion.passkeyId },
          headers: deletion.headers,
          returnHeaders: true,
        });
        return {
          response: Object.freeze({ deleted: result.response.status }),
          headers: result.headers,
        };
      });
    },

    readProfile(request) {
      return invoke(async () => ({
        response: await projection.readProfile(request.principal),
        headers: new Headers(),
      }));
    },

    updateProfile(update) {
      return invoke(async () => ({
        response: await projection.updateProfile(update),
        headers: new Headers(),
      }));
    },

    async readSecuritySummary(request) {
      try {
        const [summary, passkeys] = await Promise.all([
          projection.readSecuritySummary(request.principal),
          rawPasskeys(request.headers),
        ]);
        if (!passkeys.ok) return failure(passkeys.failure);
        return success(
          Object.freeze({
            ...summary,
            passkeys: Object.freeze(passkeys.value.map(passkeySummary)),
          }),
        );
      } catch {
        return failure("dependency_unavailable");
      }
    },
  };

  return Object.freeze(gateway);
}
