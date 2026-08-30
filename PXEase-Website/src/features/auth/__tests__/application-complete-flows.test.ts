/* oxlint-disable typescript/no-unsafe-type-assertion -- synthetic failure variants exercise closed port mappings */
// cspell:words enrollment enrollments
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import type { AuthRuntimePrincipal } from "../server/ports";
import {
  COVERAGE_CODES,
  COVERAGE_NOW,
  coverageForm,
  coveragePrincipal,
  createApplicationCoverageHarness,
  gatewaySuccess,
} from "../__fixtures__/application-coverage-harness";

vi.mock("server-only", () => ({}));

const RECOVERY_OPERATION_REFERENCE = "operation_reference_abcdefghijklmnopqrstuvwxyz123456";

const ACTION_REQUEST = new Request(
  "https://auth.test.invalid/api/auth/action?token=reference_123",
  {
    method: "GET",
  },
);

function assertSuccess(value: Readonly<{ state: string }>): asserts value is Readonly<{
  state: "success";
  requestId: string;
  data: unknown;
}> {
  assert.equal(value.state, "success");
}

describe("complete authentication application flows", () => {
  test("resolves only server-derived principal, fresh-auth, network and CSRF facts", async () => {
    const state = createApplicationCoverageHarness();

    assert.equal((await state.application.resolveCurrentPrincipal()).state, "authenticated");
    assert.equal(
      (await state.application.resolveCurrentAuthenticatedPrincipal()).state,
      "authenticated",
    );
    assert.equal(
      (
        await state.application.resolveCurrentOrganisationFreshAuth(
          "organisation.transfer_ownership",
        )
      ).state,
      "verified",
    );
    assert.equal(
      (await state.application.resolveCurrentOrganisationFreshAuth("organisation.delete")).state,
      "verified",
    );
    assert.equal((await state.application.resolveCurrentTrustedRequestNetwork()).state, "resolved");
    assert.equal((await state.application.resolveOrganisationActorContext())?.userId, "user_1");

    const csrf = await state.application.readBrowserMutationCsrfToken("licence_reveal");
    assertSuccess(csrf);
    const verified = await state.application.verifyBrowserMutationCsrf(
      new Request("https://auth.test.invalid/account/licence/reveal", {
        method: "POST",
      }),
      "licence_reveal",
    );
    assert.equal(verified.allowed, true);
    assert.equal(state.reviewedCookies.length, 1);
  });

  test("consumes purpose-bound action references before exposing clean destinations", async () => {
    const state = createApplicationCoverageHarness();
    assert.deepEqual(
      await state.application.consumeEmailVerificationReference(
        ACTION_REQUEST,
        "reference_12345678901",
      ),
      { state: "accepted", destination: "/verify-email" },
    );
    assert.deepEqual(
      await state.application.exchangePasswordResetReference(
        ACTION_REQUEST,
        "reference_12345678901",
      ),
      { state: "accepted", destination: "/reset-password" },
    );
    assert.equal(state.events.includes("grant-consume"), true);
    assert.equal(state.events.includes("grant-exchange"), true);
  });

  test("executes registration, password, email-request and sign-out success paths", async () => {
    const state = createApplicationCoverageHarness();
    const registration = await state.application.registerWithPassword(
      coverageForm({
        name: "Person",
        email: "person@example.com",
        password: "correct horse battery staple",
        confirmPassword: "correct horse battery staple",
        acceptTerms: "accepted",
        returnTo: "/account",
      }),
    );
    assertSuccess(registration);

    const signIn = await state.application.signInWithPassword(
      coverageForm({
        email: "person@example.com",
        password: "correct horse battery staple",
        returnTo: "/account",
      }),
    );
    assertSuccess(signIn);
    if (signIn.state === "success") assert.equal(signIn.data.navigation.path, "/account");

    assertSuccess(
      await state.application.requestPasswordReset(
        coverageForm({ email: "person@example.com", returnTo: "/account" }),
      ),
    );
    assertSuccess(
      await state.application.resendVerificationEmail(
        coverageForm({ email: "person@example.com" }),
      ),
    );
    assertSuccess(
      await state.application.resetPassword(
        coverageForm({
          password: "new correct horse battery staple",
          confirmPassword: "new correct horse battery staple",
          returnTo: "/account",
        }),
      ),
    );
    assertSuccess(await state.application.signOut());
    assert.equal(state.events.includes("primary-assurance"), true);
    assert.equal(state.events.includes("session-rotation"), true);
  });

  test("binds password sign-in to a server-held second-factor challenge", async () => {
    const state = createApplicationCoverageHarness({
      identity: {
        async signInWithPassword() {
          return gatewaySuccess(
            {
              userId: null,
              sessionId: null,
              secondFactorRequired: true as const,
            },
            ["__Host-ipxease.two_factor=challenge_raw; Path=/; Secure; HttpOnly; SameSite=Lax"],
          );
        },
      },
    });
    const result = await state.application.signInWithPassword(
      coverageForm({
        email: "person@example.com",
        password: "correct horse battery staple",
        returnTo: "/account/security",
      }),
    );
    assertSuccess(result);
    if (result.state === "success") {
      assert.equal(result.data.secondFactorRequired, true);
      assert.equal(result.data.navigation.path, "/two-factor");
    }
    assert.equal(state.events.includes("second-factor-create"), true);
  });

  test("completes TOTP and recovery-code ceremonies with one-time state", async () => {
    const totpState = createApplicationCoverageHarness();
    assertSuccess(await totpState.application.readSecondFactorChallenge());
    const totp = await totpState.application.verifyTotp(coverageForm({ code: "123456" }));
    assertSuccess(totp);
    if (totp.state === "success") assert.equal(totp.data.navigation.path, "/account");
    assert.equal(totpState.ceremonyCookies.has("second_factor"), false);

    const recoveryState = createApplicationCoverageHarness();
    const recovery = await recoveryState.application.verifyRecoveryCode(
      coverageForm({ recoveryCode: "AAAA-BBBB-CCCC" }),
    );
    assertSuccess(recovery);
    if (recovery.state === "success") assert.equal(recovery.data.replacementRequired, true);
    assert.equal(recoveryState.events.includes("session-rotation"), true);
  });

  test("keeps TOTP provisioning and recovery-code reveal in separate phases", async () => {
    const state = createApplicationCoverageHarness();
    assertSuccess(await state.application.readTotpEnrollmentState());
    const begun = await state.application.beginTotpEnrollment(
      coverageForm({ password: "correct horse battery staple" }),
    );
    assertSuccess(begun);
    if (begun.state === "success") {
      assert.equal(begun.data.manualKey, "ABCDEFGHIJKLMNOP");
      assert.equal("recoveryCodes" in begun.data, false);
    }

    const confirmed = await state.application.confirmTotpEnrollment(
      coverageForm({ code: "123456" }),
    );
    assertSuccess(confirmed);
    if (confirmed.state === "success") assert.equal(confirmed.data.purpose, "totp_enrolment");

    const reveal = await state.application.revealRecoveryCodes(
      new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
        method: "POST",
        headers: {
          "x-ipxease-recovery-purpose": "totp_enrolment",
          "x-ipxease-recovery-operation": RECOVERY_OPERATION_REFERENCE,
        },
      }),
    );
    assert.equal(reveal.state, "revealed");
    if (reveal.state === "revealed") assert.deepEqual(reveal.recoveryCodes, COVERAGE_CODES);

    assertSuccess(await state.application.confirmRecoveryCodesSaved());
    assert.equal(state.ceremonyCookies.has("totp_enrolment"), false);
  });

  test("executes principal-scoped profile, session, passkey and recovery rotation paths", async () => {
    const state = createApplicationCoverageHarness();
    assertSuccess(await state.application.readPasskeySetupState());
    assertSuccess(await state.application.preparePasskeyEnrollment("Laptop key"));
    assertSuccess(await state.application.readProfile());
    assertSuccess(
      await state.application.updateProfile(
        coverageForm({
          displayName: "Updated Person",
          locale: "en-GB",
          productUpdatesEnabled: "enabled",
        }),
      ),
    );
    assert.equal(
      (await state.application.requestEmailChange(coverageForm({ email: "new@example.com" })))
        .state,
      "error",
    );
    assertSuccess(
      await state.application.changePassword(
        coverageForm({
          currentPassword: "correct horse battery staple",
          password: "new correct horse battery staple",
          confirmPassword: "new correct horse battery staple",
        }),
      ),
    );
    assertSuccess(await state.application.listSessions());
    assertSuccess(
      await state.application.revokeSession(coverageForm({ sessionId: "session_current" })),
    );
    assertSuccess(await state.application.revokeOtherSessions());
    assertSuccess(await state.application.readSecuritySummary());
    assertSuccess(await state.application.listPasskeys());
    assertSuccess(
      await state.application.renamePasskey(
        coverageForm({ passkeyId: "passkey_1", name: "Renamed laptop" }),
      ),
    );
    assertSuccess(await state.application.deletePasskey(coverageForm({ passkeyId: "passkey_1" })));
    assertSuccess(await state.application.disableTotp());
    const rotation = await state.application.prepareRecoveryCodeRegeneration();
    assertSuccess(rotation);
    const revealed = await state.application.revealRecoveryCodes(
      new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
        method: "POST",
        headers: {
          "x-ipxease-recovery-purpose": "rotation",
          "x-ipxease-recovery-operation": RECOVERY_OPERATION_REFERENCE,
        },
      }),
    );
    assert.equal(revealed.state, "revealed");
  });

  test("keeps OAuth provider behavior closed while disabled", async () => {
    const state = createApplicationCoverageHarness();
    const consent = await state.application.readOAuthConsentRequest();
    const result = await state.application.readOAuthResult();
    assertSuccess(consent);
    assertSuccess(result);
    if (consent.state === "success") assert.deepEqual(consent.data, { state: "disabled" });
    if (result.state === "success") assert.deepEqual(result.data, { state: "disabled" });
    assert.equal((await state.application.submitOAuthConsent(new FormData())).state, "error");
  });
});

describe("authentication application fail-closed invariants", () => {
  test("maps transport, limiter, prefetch and CSRF faults to closed states", async () => {
    assert.equal(
      (
        await createApplicationCoverageHarness({
          transportFailure: true,
        }).application.readProfile()
      ).state,
      "error",
    );
    assert.equal(
      (
        await createApplicationCoverageHarness({
          rateLimitFailure: true,
        }).application.signOut()
      ).state,
      "error",
    );
    assert.equal(
      (
        await createApplicationCoverageHarness({
          rateLimitAllowed: false,
        }).application.signOut()
      ).state,
      "rate_limited",
    );
    assert.equal(
      (
        await createApplicationCoverageHarness({
          prefetch: true,
        }).application.readProfile()
      ).state,
      "access_denied",
    );
    const csrf = await createApplicationCoverageHarness({
      csrfVerified: false,
    }).application.verifyBrowserMutationCsrf(
      new Request("https://auth.test.invalid/account/licence/reveal", {
        method: "POST",
      }),
      "licence_reveal",
    );
    assert.equal(csrf.allowed, false);
  });

  test("distinguishes anonymous, expired, unverified and inconsistent principals", async () => {
    assert.equal(
      (
        await createApplicationCoverageHarness({
          principalResolution: { state: "anonymous" },
        }).application.resolveCurrentPrincipal()
      ).state,
      "anonymous",
    );
    assert.equal(
      (
        await createApplicationCoverageHarness({
          principalResolution: { state: "expired" },
        }).application.resolveCurrentAuthenticatedPrincipal()
      ).state,
      "expired",
    );
    const unverified = coveragePrincipal({ emailVerified: false });
    assert.equal(
      (
        await createApplicationCoverageHarness({
          principalResolution: {
            state: "authenticated",
            principal: unverified,
          },
        }).application.resolveCurrentPrincipal()
      ).state,
      "verification_required",
    );
    const inconsistent = coveragePrincipal({
      activeOrganisationId: "org_1",
      role: null,
    });
    assert.equal(
      (
        await createApplicationCoverageHarness({
          principalResolution: {
            state: "authenticated",
            principal: inconsistent,
          },
        }).application.resolveCurrentPrincipal()
      ).state,
      "degraded",
    );
  });

  test("rejects malformed fields before identity mutations", async () => {
    const state = createApplicationCoverageHarness();
    const results = await Promise.all([
      state.application.registerWithPassword(new FormData()),
      state.application.signInWithPassword(new FormData()),
      state.application.requestPasswordReset(new FormData()),
      state.application.resendVerificationEmail(new FormData()),
      state.application.resetPassword(new FormData()),
      state.application.verifyTotp(new FormData()),
      state.application.verifyRecoveryCode(new FormData()),
      state.application.updateProfile(new FormData()),
      state.application.changePassword(new FormData()),
      state.application.revokeSession(new FormData()),
      state.application.renamePasskey(new FormData()),
      state.application.deletePasskey(new FormData()),
      state.application.preparePasskeyEnrollment(""),
    ]);
    assert.equal(
      results.every((result) => result.state === "validation_error"),
      true,
    );
  });

  test("invalidates missing, replayed or unsafe ceremony material", async () => {
    const missing = createApplicationCoverageHarness();
    missing.ceremonyCookies.clear();
    assert.equal(
      (await missing.application.verifyTotp(coverageForm({ code: "123456" }))).state,
      "session_expired",
    );
    assert.equal((await missing.application.confirmRecoveryCodesSaved()).state, "session_expired");

    const replayed = createApplicationCoverageHarness();
    replayed.transaction.totpReplay.reserveAcceptedStep = async () => false;
    assert.equal(
      (await replayed.application.verifyTotp(coverageForm({ code: "123456" }))).state,
      "authentication_required",
    );

    const unsafe = createApplicationCoverageHarness();
    unsafe.dependencies.recoveryRevealOperations.claimAndComplete = async () => ({
      state: "revealed" as const,
      recoveryCodes: ["duplicate", "duplicate", "x", "y", "z", "q"],
    });
    assert.equal(
      (
        await unsafe.application.revealRecoveryCodes(
          new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
            method: "POST",
            headers: {
              "x-ipxease-recovery-purpose": "totp_enrolment",
              "x-ipxease-recovery-operation": RECOVERY_OPERATION_REFERENCE,
            },
          }),
        )
      ).state,
      "error",
    );
  });

  test("revokes newly issued MFA sessions when atomic ceremony persistence fails", async () => {
    let revokedSession: string | null = null;
    const state = createApplicationCoverageHarness({
      transactionFailure: true,
      identity: {
        async revokeSession(input) {
          revokedSession = input.sessionId;
          return gatewaySuccess({ revoked: true });
        },
      },
    });
    assert.equal(
      (await state.application.verifyTotp(coverageForm({ code: "123456" }))).state,
      "error",
    );
    assert.equal(revokedSession, "session_mfa");
  });

  test("shortens or rejects malformed canonical assurance instead of trusting it", async () => {
    const malformed = coveragePrincipal({
      canonicalAssurance: {
        level: "aal2",
        methods: [] as never,
        authenticatedAt: "not-a-date" as never,
        freshUntil: COVERAGE_NOW.toISOString(),
      } as unknown as AuthRuntimePrincipal["canonicalAssurance"],
    });
    const result = await createApplicationCoverageHarness({
      principalResolution: { state: "authenticated", principal: malformed },
    }).application.resolveCurrentAuthenticatedPrincipal();
    assert.equal(result.state, "degraded");
  });
});
