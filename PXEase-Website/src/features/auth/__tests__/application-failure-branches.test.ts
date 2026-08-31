/* oxlint-disable typescript/no-unsafe-type-assertion -- synthetic port failures exercise the closed security union */
// cspell:words enrollment enrollments
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import type { AuthGatewayFailure, AuthRuntimePrincipal } from "../server/ports";
import {
  COVERAGE_NOW,
  coverageForm,
  coveragePrincipal,
  createApplicationCoverageHarness,
  gatewaySuccess,
} from "../__fixtures__/application-coverage-harness";

vi.mock("server-only", () => ({}));

function gatewayFailure(failure: AuthGatewayFailure) {
  return Object.freeze({ ok: false as const, failure });
}

function recoveryRequest(purpose: "totp_enrolment" | "rotation") {
  return new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
    method: "POST",
    headers: {
      "x-ipxease-recovery-purpose": purpose,
      "x-ipxease-recovery-operation": "operation_reference_abcdefghijklmnopqrstuvwxyz123456",
    },
  });
}

describe("authentication application failure branches", () => {
  test("maps every closed gateway failure without vendor text", async () => {
    const variants = [
      ["invalid_credentials", "authentication_required"],
      ["invalid_or_expired", "session_expired"],
      ["verification_required", "authentication_required"],
      ["second_factor_required", "mfa_required"],
      ["password_rejected", "validation_error"],
      ["already_exists", "conflict"],
      ["not_found_or_forbidden", "access_denied"],
      ["conflict", "conflict"],
      ["rate_limited", "rate_limited"],
      ["dependency_unavailable", "error"],
      ["internal", "error"],
    ] as const;
    const results = await Promise.all(
      variants.map(async ([failure]) =>
        createApplicationCoverageHarness({
          identity: {
            async readProfile() {
              return gatewayFailure(failure);
            },
          },
        }).application.readProfile(),
      ),
    );
    assert.deepEqual(
      results.map((result) => result.state),
      variants.map(([, state]) => state),
    );
  });

  test("keeps invalid, consumed and failed action references generic", async () => {
    const request = new Request("https://auth.test.invalid/api/auth/action", {
      method: "GET",
    });
    const invalid = createApplicationCoverageHarness();
    assert.equal(
      (await invalid.application.consumeEmailVerificationReference(request, "short")).state,
      "unavailable",
    );
    assert.equal(
      (await invalid.application.exchangePasswordResetReference(request, "short")).state,
      "unavailable",
    );

    const consumed = createApplicationCoverageHarness();
    consumed.transaction.grants.consume = async () => ({
      state: "unavailable" as const,
    });
    consumed.transaction.grants.exchangeForBrowserCeremony = async () => ({
      state: "unavailable" as const,
    });
    assert.equal(
      (
        await consumed.application.consumeEmailVerificationReference(
          request,
          "reference_12345678901",
        )
      ).state,
      "unavailable",
    );
    assert.equal(
      (await consumed.application.exchangePasswordResetReference(request, "reference_12345678901"))
        .state,
      "unavailable",
    );

    const rejected = createApplicationCoverageHarness({
      identity: {
        async verifyEmailToken() {
          return gatewayFailure("invalid_or_expired");
        },
      },
    });
    assert.equal(
      (
        await rejected.application.consumeEmailVerificationReference(
          request,
          "reference_12345678901",
        )
      ).state,
      "unavailable",
    );
  });

  test("rejects invalid recovery purposes, replayed rotations and provider failures", async () => {
    const invalid = await createApplicationCoverageHarness().application.revealRecoveryCodes(
      new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
        method: "POST",
        headers: { "x-ipxease-recovery-purpose": "unknown" },
      }),
    );
    assert.equal(invalid.state, "error");

    const replayed = createApplicationCoverageHarness();
    replayed.dependencies.recoveryRevealOperations.claimAndComplete = async () => ({
      state: "status" as const,
      operation: { status: "completed_secret_lost" as const },
    });
    assert.equal(
      (await replayed.application.revealRecoveryCodes(recoveryRequest("rotation"))).state,
      "status",
    );

    const provider = createApplicationCoverageHarness();
    provider.dependencies.recoveryRevealOperations.claimAndComplete = async () => {
      throw new Error("transaction adapter unavailable");
    };
    assert.equal(
      (await provider.application.revealRecoveryCodes(recoveryRequest("rotation"))).state,
      "error",
    );
  });

  test("maps read-state and CSRF storage failures to unavailable results", async () => {
    const state = createApplicationCoverageHarness();
    state.dependencies.security.ceremonies.readEmailVerification = async () => {
      throw new Error("storage unavailable");
    };
    state.dependencies.security.ceremonies.readPasswordReset = async () => {
      throw new Error("storage unavailable");
    };
    state.dependencies.security.ceremonies.readSecondFactor = async () => {
      throw new Error("storage unavailable");
    };
    state.dependencies.csrf.issue = async () => {
      throw new Error("signer unavailable");
    };
    const results = await Promise.all([
      state.application.readEmailVerificationState(),
      state.application.readPasswordResetState(),
      state.application.readSecondFactorChallenge(),
      state.application.readBrowserMutationCsrfToken("licence_reveal"),
    ]);
    assert.equal(
      results.every((result) => result.state === "error"),
      true,
    );
  });

  test("applies every public mutation budget before its identity or ceremony operation", async () => {
    const state = createApplicationCoverageHarness({ rateLimitAllowed: false });
    const passwordChange = {
      currentPassword: "correct horse battery staple",
      password: "new correct horse battery staple",
      confirmPassword: "new correct horse battery staple",
    };
    const actionRequest = new Request(
      "https://auth.test.invalid/api/auth/action?token=reference_12345678901",
      { method: "GET" },
    );
    const outcomes = await Promise.all([
      state.application.registerWithPassword(
        coverageForm({
          name: "Person",
          email: "person@example.com",
          password: "correct horse battery staple",
          confirmPassword: "correct horse battery staple",
          acceptTerms: "accepted",
        }),
      ),
      state.application.signInWithPassword(
        coverageForm({
          email: "person@example.com",
          password: "correct horse battery staple",
        }),
      ),
      state.application.resendVerificationEmail(coverageForm({ email: "person@example.com" })),
      state.application.requestPasswordReset(coverageForm({ email: "person@example.com" })),
      state.application.resetPassword(coverageForm(passwordChange)),
      state.application.changePassword(coverageForm(passwordChange)),
      state.application.requestEmailChange(coverageForm({ email: "new@example.com" })),
      state.application.verifyTotp(coverageForm({ code: "123456" })),
      state.application.verifyRecoveryCode(coverageForm({ recoveryCode: "AAAA-BBBB-CCCC" })),
      state.application.beginTotpEnrollment(new FormData()),
      state.application.disableTotp(),
      state.application.prepareRecoveryCodeRegeneration(),
      state.application.updateProfile(coverageForm({ displayName: "Person", locale: "en-GB" })),
      state.application.preparePasskeyEnrollment("Laptop"),
      state.application.revokeSession(coverageForm({ sessionId: "session_current" })),
      state.application.revokeOtherSessions(),
      state.application.renamePasskey(coverageForm({ passkeyId: "passkey_1", name: "Renamed" })),
      state.application.deletePasskey(coverageForm({ passkeyId: "passkey_1" })),
      state.application.revealRecoveryCodes(recoveryRequest("rotation")),
    ]);
    assert.equal(
      outcomes.every((outcome) => ("state" in outcome ? outcome.state === "rate_limited" : false)),
      true,
    );
    const actionOutcomes = await Promise.all([
      state.application.consumeEmailVerificationReference(actionRequest, "reference_12345678901"),
      state.application.exchangePasswordResetReference(actionRequest, "reference_12345678901"),
    ]);
    assert.equal(
      actionOutcomes.every((outcome) => outcome.state === "unavailable"),
      true,
    );
  });

  test("requires recent primary and MFA evidence for sensitive operations", async () => {
    const stale = coveragePrincipal({
      assurance: {
        primaryAuthenticatedAt: Date.parse("2026-08-29T10:00:00.000Z"),
        mfaAuthenticatedAt: Date.parse("2026-08-29T10:00:00.000Z"),
        mfaEnrolled: true,
        risk: "normal",
      },
    });
    const missingMfa = coveragePrincipal({
      assurance: {
        primaryAuthenticatedAt: COVERAGE_NOW.getTime(),
        mfaEnrolled: true,
        risk: "normal",
      },
    });
    const [fresh, mfa] = await Promise.all([
      createApplicationCoverageHarness({
        principalResolution: { state: "authenticated", principal: stale },
      }).application.readPasskeySetupState(),
      createApplicationCoverageHarness({
        principalResolution: { state: "authenticated", principal: missingMfa },
      }).application.readPasskeySetupState(),
    ]);
    assert.equal(fresh.state, "fresh_auth_required");
    assert.equal(mfa.state, "mfa_required");
  });

  test("rejects malformed or expired fresh-auth proofs", async () => {
    const variants = [
      null,
      {
        verificationId: "bad",
        verifiedAt: COVERAGE_NOW.toISOString(),
        validUntil: new Date(COVERAGE_NOW.getTime() + 60_000).toISOString(),
        assurance: "aal2",
        methods: ["totp"],
      },
      {
        verificationId: "verification_123",
        verifiedAt: COVERAGE_NOW.toISOString(),
        validUntil: new Date(COVERAGE_NOW.getTime() + 60_000).toISOString(),
        assurance: "aal1",
        methods: ["password"],
      },
      {
        verificationId: "verification_123",
        verifiedAt: COVERAGE_NOW.toISOString(),
        validUntil: new Date(COVERAGE_NOW.getTime() - 1).toISOString(),
        assurance: "aal2",
        methods: ["totp"],
      },
    ] as const;
    const results = await Promise.all(
      variants.map(async (proof) => {
        const state = createApplicationCoverageHarness();
        state.dependencies.security.freshAuthProofs.resolve = async () => proof as never;
        return state.application.resolveCurrentOrganisationFreshAuth(
          "organisation.transfer_ownership",
        );
      }),
    );
    assert.equal(
      results.every((result) => result.state === "fresh_auth_required"),
      true,
    );
  });

  test("rejects malformed trusted network values", async () => {
    const values = [null, "", " 203.0.113.10", "203.0.113.10\n", "x".repeat(256)] as const;
    const results = await Promise.all(
      values.map(async (trustedNetworkAddress) =>
        createApplicationCoverageHarness({
          trustedNetworkAddress,
        }).application.resolveCurrentTrustedRequestNetwork(),
      ),
    );
    assert.equal(
      results.every((result) => result.state === "degraded"),
      true,
    );
  });

  test("fails sensitive identity mutations on contradictions and conflicts", async () => {
    const password = createApplicationCoverageHarness({
      identity: {
        async changePassword() {
          return gatewayFailure("password_rejected");
        },
      },
    });
    assert.equal(
      (
        await password.application.changePassword(
          coverageForm({
            currentPassword: "correct horse battery staple",
            password: "new correct horse battery staple",
            confirmPassword: "new correct horse battery staple",
          }),
        )
      ).state,
      "validation_error",
    );

    const account = createApplicationCoverageHarness({
      identity: {
        async signOut() {
          return gatewaySuccess({ signedOut: false }) as never;
        },
        async listSessions() {
          return gatewaySuccess([]);
        },
        async deletePasskey() {
          return gatewaySuccess({ deleted: false });
        },
        async disableTotp() {
          return gatewaySuccess({ disabled: false }) as never;
        },
      },
    });
    const outcomes = await Promise.all([
      account.application.signOut(),
      account.application.revokeSession(coverageForm({ sessionId: "session_unknown" })),
      account.application.deletePasskey(coverageForm({ passkeyId: "passkey_1" })),
      account.application.disableTotp(),
    ]);
    assert.equal(
      outcomes.every((result) => result.state === "conflict" || result.state === "access_denied"),
      true,
    );
  });

  test("rejects invalid TOTP setup and unavailable confirmation transitions", async () => {
    const invalidUri = createApplicationCoverageHarness({
      identity: {
        async beginTotpEnrollment() {
          return gatewaySuccess({
            provisioningUri: "https://invalid.example",
            recoveryCodes: [],
          });
        },
      },
    });
    assert.equal((await invalidUri.application.beginTotpEnrollment(new FormData())).state, "error");

    const nullSession = createApplicationCoverageHarness({
      identity: {
        async verifyTotp() {
          return gatewaySuccess({
            userId: "user_1",
            sessionId: null,
            acceptedTimeStep: 1,
          });
        },
      },
    });
    assert.equal(
      (await nullSession.application.confirmTotpEnrollment(coverageForm({ code: "123456" }))).state,
      "error",
    );

    const unavailable = createApplicationCoverageHarness();
    unavailable.transaction.totpEnrollments.markVerified = async () => ({
      state: "unavailable" as const,
    });
    unavailable.transaction.totpEnrollments.complete = async () => false;
    assert.equal(
      (await unavailable.application.confirmTotpEnrollment(coverageForm({ code: "123456" }))).state,
      "session_expired",
    );
    assert.equal(
      (await unavailable.application.confirmRecoveryCodesSaved()).state,
      "session_expired",
    );
  });

  test("rejects malformed canonical principal identities", async () => {
    const variants: readonly AuthRuntimePrincipal[] = [
      coveragePrincipal({ userId: "" }),
      coveragePrincipal({ sessionId: "" }),
      coveragePrincipal({ activeOrganisationId: "org_1", role: null }),
      coveragePrincipal({
        canonicalAssurance: {
          level: "aal2",
          methods: ["password", "unknown"],
          authenticatedAt: COVERAGE_NOW.toISOString(),
          freshUntil: COVERAGE_NOW.toISOString(),
        } as unknown as AuthRuntimePrincipal["canonicalAssurance"],
      }),
    ];
    const results = await Promise.all(
      variants.map(async (principal) =>
        createApplicationCoverageHarness({
          principalResolution: { state: "authenticated", principal },
        }).application.resolveCurrentAuthenticatedPrincipal(),
      ),
    );
    assert.equal(
      results.every((result) => result.state === "degraded"),
      true,
    );
  });
});
