/* oxlint-disable typescript/no-unsafe-type-assertion -- deliberately branded, synthetic security fixtures */
// cspell:words Enrollment Enrollments Faccount
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import { createAuthApplication } from "../server/create-auth-application";
import type {
  AuthGatewayResult,
  AuthRuntimeDependencies,
  AuthRuntimePrincipal,
} from "../server/ports";

vi.mock("server-only", () => ({}));

const NOW = new Date("2026-08-29T12:00:00.000Z");
const REQUEST_ID = "01234567-89ab-4def-8abc-0123456789ab";
const NETWORK = "h1_network_abcdefghijklmnopqrstuvwxyz" as never;
const CREDENTIAL = "h1_credential_abcdefghijklmnopqrstuvw" as never;
const CHALLENGE = "h1_resource_abcdefghijklmnopqrstuvwxyz" as never;

function ok<Value>(value: Value, setCookies: readonly string[] = []): AuthGatewayResult<Value> {
  return { ok: true, value, setCookies };
}

function form(values: Readonly<Record<string, string>>): FormData {
  const data = new FormData();
  for (const [name, value] of Object.entries(values)) data.set(name, value);
  return data;
}

function principal(): AuthRuntimePrincipal {
  return {
    userId: "user_1",
    sessionId: "session_current",
    email: "person@example.com",
    emailVerified: true,
    displayName: "Person",
    activeOrganisationId: null,
    role: null,
    assurance: {
      primaryAuthenticatedAt: NOW.getTime(),
      mfaEnrolled: false,
      risk: "normal",
    },
    canonicalAssurance: {
      level: "aal1",
      methods: ["password"],
      authenticatedAt: NOW.toISOString(),
      freshUntil: new Date(NOW.getTime() + 15 * 60 * 1_000).toISOString(),
    } as unknown as AuthRuntimePrincipal["canonicalAssurance"],
  };
}

function harness(
  input: Readonly<{
    identity?: Readonly<Record<string, unknown>>;
    principalState?: "authenticated" | "anonymous" | "expired";
    runtimePrincipal?: AuthRuntimePrincipal;
    freshAuthProof?: Readonly<{
      verificationId: string;
      verifiedAt: string;
      validUntil: string;
      assurance: "aal1" | "aal2" | "phishing_resistant";
      methods: readonly ("password" | "totp" | "passkey" | "recovery_code")[];
    }> | null;
    trustedNetworkAddress?: string | null;
    transportHeaders?: HeadersInit;
    reserveTotp?: boolean;
  }> = {},
) {
  const events: string[] = [];
  const ceremonyCookies = new Map<string, string>();
  const reviewedCookies: string[][] = [];
  let credentialSubject = CREDENTIAL;
  let secondFactor: Readonly<{
    challengeSubject: unknown;
    returnPath: string;
    expiresAt: Date;
  }> | null = null;
  let revokedSessionId: string | null = null;
  let mfaSessionId: string | null = null;
  let reservedTotpStep: number | null = null;
  let freshAuthReason: string | null = null;
  let verifiedEnrollmentSessions: Readonly<{
    ceremonySessionId: string;
    authenticatedSessionId: string;
  }> | null = null;
  let updateProfileCalls = 0;

  const defaultIdentity = new Proxy(
    { ...input.identity },
    {
      get(target, property) {
        if (Reflect.has(target, property)) return Reflect.get(target, property);
        if (property === "updateProfile") {
          return async () => {
            updateProfileCalls += 1;
            throw new Error("Unexpected profile mutation");
          };
        }
        return async () => {
          throw new Error(`Unexpected identity call: ${String(property)}`);
        };
      },
    },
  );
  const identity = defaultIdentity;

  const transaction = {
    secondFactorCeremonies: {
      async create(value: typeof secondFactor) {
        assert.notEqual(value, null);
        secondFactor = value;
        return { ceremonyId: "ceremony_2fa" };
      },
      async completeTotp(value: { ceremonyId: string; challengeSubject: unknown; userId: string }) {
        assert.equal(value.ceremonyId, "ceremony_2fa");
        assert.equal(value.challengeSubject, CHALLENGE);
        assert.equal(value.userId, "user_1");
        return secondFactor === null
          ? { state: "unavailable" as const }
          : {
              state: "completed" as const,
              returnPath: secondFactor.returnPath,
            };
      },
      async markRecoveryUsed() {
        return { state: "replacement_required" as const };
      },
    },
    totpReplay: {
      async reserveAcceptedStep(value: { timeStep: number }) {
        events.push("totp-replay");
        reservedTotpStep = value.timeStep;
        return input.reserveTotp ?? true;
      },
    },
    totpEnrollments: {
      async markVerified(value: { sessionId: string; authenticatedSessionId: string }) {
        verifiedEnrollmentSessions = Object.freeze({
          ceremonySessionId: value.sessionId,
          authenticatedSessionId: value.authenticatedSessionId,
        });
        return { state: "verified" as const };
      },
    },
    assurance: {
      async recordPrimaryAuthentication(value: { sessionId: string }) {
        events.push("primary-assurance");
        assert.equal(value.sessionId, "session_1");
      },
      async recordMfaAuthentication(value: { sessionId: string }) {
        events.push("mfa-assurance");
        mfaSessionId = value.sessionId;
      },
      async rotateSessionAfterSensitiveChange() {
        events.push("session-rotation");
      },
    },
  };

  const dependencies = {
    rateLimits: {
      async consume(requests: readonly { key: string; max: number }[]) {
        events.push("rate-limit");
        return requests.map((request) => ({
          key: request.key,
          allowed: true,
          remaining: request.max - 1,
          retryAfterSeconds: null,
        }));
      },
    },
    audit: {
      async emit() {
        events.push("audit");
      },
    },
    ids: {
      async create() {
        return "audit_event_1";
      },
    },
    transport: {
      async read() {
        events.push("transport");
        const headers = new Headers({
          origin: "https://auth.test.invalid",
          "sec-fetch-site": "same-origin",
        });
        for (const [name, value] of new Headers(input.transportHeaders)) {
          headers.set(name, value);
        }
        return {
          requestId: REQUEST_ID,
          method: "POST",
          headers,
          csrf: { mechanism: "next_server_action", verified: true },
          now: NOW,
          networkSubject: NETWORK,
          trustedNetworkAddress: (input.trustedNetworkAddress === undefined
            ? "203.0.113.10"
            : input.trustedNetworkAddress) as never,
          credentialSubject,
        };
      },
    },
    subjects: {
      async forAccount() {
        return "h1_account_abcdefghijklmnopqrstuvwxyz" as never;
      },
      async forPrincipal() {
        return "h1_principal_abcdefghijklmnopqrstuvwxyz" as never;
      },
      async forResource() {
        return "h1_resource_abcdefghijklmnopqrstuvwxyz" as never;
      },
    },
    enumerationTiming: {
      start() {
        events.push("timing-start");
        return 0;
      },
      async complete() {
        events.push("timing-complete");
      },
    },
    principals: {
      async resolve() {
        events.push("principal");
        if (input.principalState === "anonymous") return { state: "anonymous" as const };
        if (input.principalState === "expired") return { state: "expired" as const };
        return {
          state: "authenticated" as const,
          principal: input.runtimePrincipal ?? principal(),
        };
      },
    },
    identity,
    cookies: {
      async writeReviewed(values: readonly string[]) {
        events.push("write-cookies");
        reviewedCookies.push([...values]);
        if (values.some((value) => value.startsWith("__Host-ipxease.two_factor="))) {
          credentialSubject = CHALLENGE;
        }
      },
      async setOpaqueCeremonyCookie(value: { name: string; value: string }) {
        ceremonyCookies.set(value.name, value.value);
      },
      async readOpaqueCeremonyCookie(name: string) {
        return ceremonyCookies.get(name) ?? null;
      },
      async clearCeremonyCookie(name: string) {
        ceremonyCookies.delete(name);
      },
    },
    security: {
      async transaction<Value>(work: (value: typeof transaction) => Promise<Value>) {
        events.push("transaction");
        return work(transaction);
      },
      ceremonies: {},
      freshAuthProofs: {
        async resolve(value: { reason: string }) {
          freshAuthReason = value.reason;
          return input.freshAuthProof ?? null;
        },
      },
    },
    database: {},
    betterAuthRateLimit: {},
    csrf: {},
    recoveryRevealOperations: {
      async create(value: { expiresAt: Date }) {
        events.push("recovery-reveal-create");
        return {
          state: "created" as const,
          operationReference: "r".repeat(43),
          expiresAt: value.expiresAt,
        };
      },
      async claimAndComplete() {
        return { state: "unavailable" as const };
      },
      async getStatus() {
        return { status: "not_found" as const };
      },
    },
  } as unknown as AuthRuntimeDependencies;

  const application = createAuthApplication(dependencies, {
    deployment: "test",
    baseURL: "https://auth.test.invalid",
    origin: "https://auth.test.invalid",
    rpID: "auth.test.invalid",
    trustedOrigins: ["https://auth.test.invalid"],
    secret: "s".repeat(64),
  });

  return {
    application,
    events,
    ceremonyCookies,
    reviewedCookies,
    getSecondFactor: () => secondFactor,
    getRevokedSessionId: () => revokedSessionId,
    setRevokedSessionId: (value: string) => {
      revokedSessionId = value;
    },
    getMfaSessionId: () => mfaSessionId,
    getReservedTotpStep: () => reservedTotpStep,
    getFreshAuthReason: () => freshAuthReason,
    getVerifiedEnrollmentSessions: () => verifiedEnrollmentSessions,
    getUpdateProfileCalls: () => updateProfileCalls,
  };
}

describe("authentication application security orchestration", () => {
  test("collapses duplicate registration into the same generic success", async () => {
    let capturedReturnPath: string | null = null;
    const state = harness({
      identity: {
        async registerWithPassword(value: { returnPath: string }) {
          capturedReturnPath = value.returnPath;
          return { ok: false as const, failure: "already_exists" as const };
        },
      },
    });
    const result = await state.application.registerWithPassword(
      form({
        name: "Person",
        email: "person@example.com",
        password: "correct horse battery staple",
        confirmPassword: "correct horse battery staple",
        acceptTerms: "accepted",
        returnTo: "https://attacker.invalid/steal",
      }),
    );

    assert.equal(result.state, "success");
    if (result.state === "success") {
      assert.equal(result.data.verificationPending, true);
      assert.equal(result.data.navigation.path, "/verify-email?returnTo=%2Faccount");
    }
    assert.equal(capturedReturnPath, "/account");
    assert.deepEqual(state.events.slice(-1), ["audit"]);
  });

  test("returns only the allowlisted password issue for a compromised credential", async () => {
    const registration = harness({
      identity: {
        async registerWithPassword() {
          return { ok: false as const, failure: "password_rejected" as const };
        },
      },
    });
    const registrationResult = await registration.application.registerWithPassword(
      form({
        name: "Person",
        email: "person@example.com",
        password: "correct horse battery staple",
        confirmPassword: "correct horse battery staple",
        acceptTerms: "accepted",
      }),
    );
    assert.equal(registrationResult.state, "validation_error");
    if (registrationResult.state === "validation_error") {
      assert.deepEqual(registrationResult.fieldErrors, {
        password: ["invalid"],
      });
      assert.equal(JSON.stringify(registrationResult).includes("compromised"), false);
    }

    const change = harness({
      identity: {
        async changePassword() {
          return { ok: false as const, failure: "password_rejected" as const };
        },
      },
    });
    const changeResult = await change.application.changePassword(
      form({
        currentPassword: "existing password value",
        password: "correct horse battery staple",
        confirmPassword: "correct horse battery staple",
      }),
    );
    assert.equal(changeResult.state, "validation_error");
    if (changeResult.state === "validation_error") {
      assert.deepEqual(changeResult.fieldErrors, { password: ["invalid"] });
      assert.equal(JSON.stringify(changeResult).includes("compromised"), false);
    }
  });

  test("keeps the return path in a server-held second-factor ceremony", async () => {
    const state = harness({
      identity: {
        async signInWithPassword() {
          return ok(
            {
              userId: null,
              sessionId: null,
              secondFactorRequired: true as const,
            },
            ["__Host-ipxease.two_factor=value; Path=/; Secure; HttpOnly; SameSite=Lax"],
          );
        },
        async verifyTotp() {
          return ok(
            {
              userId: "user_1",
              sessionId: "session_mfa",
              acceptedTimeStep: 1_788_764_399,
            },
            ["__Host-ipxease.session_token=value; Path=/; Secure; HttpOnly; SameSite=Lax"],
          );
        },
      },
    });
    const signIn = await state.application.signInWithPassword(
      form({
        email: "person@example.com",
        password: "correct horse battery staple",
        returnTo: "/account/security?tab=sessions#discarded",
      }),
    );
    assert.equal(signIn.state, "success");
    if (signIn.state === "success") {
      assert.equal(signIn.data.secondFactorRequired, true);
      assert.equal(signIn.data.navigation.path, "/two-factor");
    }
    assert.deepEqual(state.getSecondFactor(), {
      challengeSubject: CHALLENGE,
      returnPath: "/account/security?tab=sessions",
      expiresAt: new Date("2026-08-29T12:10:00.000Z"),
    });
    assert.equal(state.ceremonyCookies.get("second_factor"), "ceremony_2fa");

    const verified = await state.application.verifyTotp(form({ code: "123456" }));
    assert.equal(verified.state, "success");
    if (verified.state === "success") {
      assert.equal(verified.data.navigation.path, "/account/security?tab=sessions");
    }
    assert.equal(state.getMfaSessionId(), "session_mfa");
    assert.equal(state.getReservedTotpStep(), 1_788_764_399);
    assert.equal(state.ceremonyCookies.has("second_factor"), false);
    assert.deepEqual(state.reviewedCookies.at(-1), [
      "__Host-ipxease.session_token=value; Path=/; Secure; HttpOnly; SameSite=Lax",
    ]);
  });

  test("revokes the newly created session when a TOTP step is replayed", async () => {
    let revoked: string | null = null;
    const state = harness({
      reserveTotp: false,
      identity: {
        async verifyTotp() {
          return ok(
            {
              userId: "user_1",
              sessionId: "session_replayed",
              acceptedTimeStep: 1_788_764_399,
            },
            ["__Host-ipxease.session_token=value; Path=/; Secure; HttpOnly; SameSite=Lax"],
          );
        },
        async revokeSession(value: { sessionId: string }) {
          revoked = value.sessionId;
          return ok({ revoked: true });
        },
      },
    });
    state.ceremonyCookies.set("second_factor", "ceremony_2fa");
    const result = await state.application.verifyTotp(form({ code: "123456" }));

    assert.equal(result.state, "authentication_required");
    assert.equal(revoked, "session_replayed");
    assert.equal(state.reviewedCookies.length, 0);
  });

  test("rejects direct profile mutation before the identity gateway when anonymous", async () => {
    const state = harness({ principalState: "anonymous" });
    const result = await state.application.updateProfile(
      form({
        displayName: "Person",
        locale: "en-GB",
        productUpdatesEnabled: "enabled",
      }),
    );

    assert.equal(result.state, "authentication_required");
    assert.equal(state.getUpdateProfileCalls(), 0);
    assert.deepEqual(state.events.slice(0, 3), ["transport", "rate-limit", "principal"]);
  });

  test("keeps email change fail-closed until the atomic two-address adapter exists", async () => {
    let emailChangeCalls = 0;
    const state = harness({
      identity: {
        async requestEmailChange() {
          emailChangeCalls += 1;
          return ok({ maskedNewEmail: "n***@example.com" });
        },
      },
    });

    const result = await state.application.requestEmailChange(
      form({ email: "new-address@example.com" }),
    );

    assert.equal(result.state, "error");
    assert.equal(emailChangeCalls, 0);
    assert.equal(state.events.includes("audit"), true, JSON.stringify(state.events));
  });

  test("maps an expired direct invocation to the closed session-expired state", async () => {
    const state = harness({ principalState: "expired" });
    const result = await state.application.updateProfile(
      form({
        displayName: "Person",
        locale: "en-GB",
      }),
    );
    assert.equal(result.state, "session_expired");
    assert.equal(state.getUpdateProfileCalls(), 0);
  });

  test("rejects a prefetched principal-scoped query before session acquisition", async () => {
    const state = harness({ transportHeaders: { purpose: "prefetch" } });
    const result = await state.application.readProfile();

    assert.equal(result.state, "access_denied");
    assert.deepEqual(state.events, ["transport"]);
  });

  test("adapts only the live server principal to W05 transaction authority", async () => {
    const runtimePrincipal: AuthRuntimePrincipal = {
      ...principal(),
      activeOrganisationId: "organisation_1",
      role: "owner",
    };
    const state = harness({ runtimePrincipal });
    const result = await state.application.resolveCurrentAuthenticatedPrincipal();

    assert.equal(result.state, "authenticated");
    if (result.state === "authenticated") {
      assert.equal(result.principal.requestId, REQUEST_ID);
      assert.equal(result.principal.userId, "user_1");
      assert.equal(result.principal.sessionId, "session_current");
      assert.deepEqual(result.principal.activeOrganisation, {
        id: "organisation_1",
        role: "owner",
      });
      assert.equal("email" in result.principal, false);
    }
  });

  test("resolves an organisation fresh-auth proof only after W07 MFA step-up", async () => {
    const runtimePrincipal: AuthRuntimePrincipal = {
      ...principal(),
      activeOrganisationId: "organisation_1",
      role: "owner",
      assurance: {
        primaryAuthenticatedAt: NOW.getTime(),
        mfaAuthenticatedAt: NOW.getTime(),
        mfaEnrolled: true,
        risk: "normal",
      },
      canonicalAssurance: {
        level: "aal2",
        methods: ["password", "totp"],
        authenticatedAt: NOW.toISOString(),
        lastStepUpAt: NOW.toISOString(),
        freshUntil: new Date(NOW.getTime() + 15 * 60 * 1_000).toISOString(),
      } as unknown as AuthRuntimePrincipal["canonicalAssurance"],
    };
    const state = harness({
      runtimePrincipal,
      freshAuthProof: {
        verificationId: "verification_event_1",
        verifiedAt: NOW.toISOString(),
        validUntil: new Date(NOW.getTime() + 15 * 60 * 1_000).toISOString(),
        assurance: "aal2",
        methods: ["password", "totp"],
      },
    });
    const result = await state.application.resolveCurrentOrganisationFreshAuth(
      "organisation.transfer_ownership",
    );

    assert.equal(result.state, "verified");
    if (result.state === "verified") {
      assert.equal(result.freshAuth.verificationId, "verification_event_1");
      assert.equal(result.principal.activeOrganisation?.role, "owner");
    }
    assert.equal(state.getFreshAuthReason(), "organisation_ownership_transfer");

    const missing = harness({ runtimePrincipal });
    const missingResult = await missing.application.resolveCurrentOrganisationFreshAuth(
      "organisation.transfer_ownership",
    );
    assert.equal(missingResult.state, "fresh_auth_required");
  });

  test("fails closed for an unknown organisation fresh-auth operation", async () => {
    const state = harness();
    const result = await state.application.resolveCurrentOrganisationFreshAuth(
      "organisation.unreviewed" as never,
    );

    assert.deepEqual(result, {
      state: "degraded",
      requestId: REQUEST_ID,
    });
    assert.deepEqual(state.events, ["transport"]);
  });

  test("binds verified TOTP enrolment to the Better Auth rotated session", async () => {
    const state = harness({
      identity: {
        async verifyTotp() {
          return ok(
            {
              userId: "user_1",
              sessionId: "session_rotated",
              acceptedTimeStep: 1_788_764_399,
            },
            ["__Host-ipxease.session_token=value; Path=/; Secure; HttpOnly; SameSite=Lax"],
          );
        },
      },
    });
    state.ceremonyCookies.set("totp_enrolment", "ceremony_totp");

    const result = await state.application.confirmTotpEnrollment(form({ code: "123456" }));

    assert.equal(result.state, "success");
    assert.equal(state.getMfaSessionId(), "session_rotated");
    assert.deepEqual(state.getVerifiedEnrollmentSessions(), {
      ceremonySessionId: "session_current",
      authenticatedSessionId: "session_rotated",
    });
    assert.deepEqual(state.reviewedCookies.at(-1), [
      "__Host-ipxease.session_token=value; Path=/; Secure; HttpOnly; SameSite=Lax",
    ]);
  });

  test("revokes the TOTP enrolment session when the accepted timestep is replayed", async () => {
    let revokedSessionId: string | null = null;
    const state = harness({
      reserveTotp: false,
      identity: {
        async verifyTotp() {
          return ok(
            {
              userId: "user_1",
              sessionId: "session_replayed_enrolment",
              acceptedTimeStep: 1_788_764_399,
            },
            ["__Host-ipxease.session_token=value; Path=/; Secure; HttpOnly; SameSite=Lax"],
          );
        },
        async revokeSession(value: { sessionId: string }) {
          revokedSessionId = value.sessionId;
          return ok({ revoked: true });
        },
      },
    });
    state.ceremonyCookies.set("totp_enrolment", "ceremony_totp");

    const result = await state.application.confirmTotpEnrollment(form({ code: "123456" }));

    assert.equal(result.state, "session_expired");
    assert.equal(revokedSessionId, "session_replayed_enrolment");
    assert.equal(state.reviewedCookies.length, 0);
  });

  test("returns only the trusted per-request network address for organisation limits", async () => {
    const state = harness({ trustedNetworkAddress: "203.0.113.10" });
    const result = await state.application.resolveCurrentTrustedRequestNetwork();
    assert.deepEqual(result, {
      state: "resolved",
      requestId: REQUEST_ID,
      networkAddress: "203.0.113.10",
    });

    const missing = harness({ trustedNetworkAddress: null });
    assert.equal(
      (await missing.application.resolveCurrentTrustedRequestNetwork()).state,
      "degraded",
    );
  });
});
