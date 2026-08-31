/* oxlint-disable typescript/no-unsafe-type-assertion -- minimal principal DTO is a test-only unavailable-gateway input */
import assert from "node:assert/strict";
// cspell:words enrollment
import { describe, test, vi } from "vitest";

import {
  readEmailVerificationState,
  readPasswordResetState,
  registerWithPassword,
  requestPasswordReset,
  resendVerificationEmail,
  resetPassword,
  signInWithPassword,
  signOut,
} from "../public/email-password";
import { readOAuthConsentRequest, readOAuthResult, submitOAuthConsent } from "../public/oauth";
import { getOrganisationActorContext } from "../public/organisation-context";
import { betterAuthOrganisationGateway } from "../public/organisations";
import {
  preparePasskeyEnrollment,
  resolvePasskeyReturnPath,
} from "../public/passkey-enrolment.action";
import { readPasskeySetupState } from "../public/passkeys";
import { resolveCurrentAuthPrincipal } from "../public/principal";
import { readProfile, requestEmailChange, updateProfile } from "../public/profile";
import {
  prepareRecoveryCodesRevealRequest,
  prepareRecoveryCodesRevealStatusRequest,
} from "../public/recovery-code-reveal.action";
import {
  changePassword,
  deletePasskey,
  disableTotp,
  listPasskeys,
  prepareRecoveryCodeRegeneration,
  readSecuritySummary,
  renamePasskey,
} from "../public/security";
import { listSessions, revokeOtherSessions, revokeSession } from "../public/sessions";
import {
  resolveCurrentAuthenticatedPrincipal,
  resolveCurrentOrganisationFreshAuth,
  resolveCurrentTrustedRequestNetwork,
} from "../public/transaction-authority";
import {
  beginTotpEnrollment,
  confirmRecoveryCodesSaved,
  confirmTotpEnrollment,
  readSecondFactorChallenge,
  readTotpEnrollmentState,
  verifyRecoveryCode,
  verifyTotp,
} from "../public/two-factor";
import { coverageForm } from "../__fixtures__/application-coverage-harness";

vi.mock("server-only", () => ({}));

describe("configured public authentication facades", () => {
  test("all server-action wrappers preserve the closed unavailable envelope", async () => {
    const formData = coverageForm({
      name: "Person",
      email: "person@example.com",
      password: "correct horse battery staple",
      confirmPassword: "correct horse battery staple",
      currentPassword: "old correct horse battery staple",
      acceptTerms: "accepted",
      returnTo: "/account",
      code: "123456",
      recoveryCode: "AAAA-BBBB-CCCC",
      displayName: "Person",
      locale: "en-GB",
      productUpdatesEnabled: "enabled",
      passkeyId: "passkey_1",
      sessionId: "session_1",
      decision: "approved",
    });
    const results = await Promise.all([
      registerWithPassword(undefined, formData),
      signInWithPassword(undefined, formData),
      requestPasswordReset(undefined, formData),
      resetPassword(undefined, formData),
      resendVerificationEmail(undefined, formData),
      readEmailVerificationState(),
      readPasswordResetState(),
      signOut(),
      readSecondFactorChallenge(),
      verifyTotp(undefined, formData),
      verifyRecoveryCode(undefined, formData),
      readTotpEnrollmentState(),
      beginTotpEnrollment(undefined, formData),
      confirmTotpEnrollment(undefined, formData),
      confirmRecoveryCodesSaved(),
      readPasskeySetupState(),
      readProfile(),
      updateProfile(undefined, formData),
      requestEmailChange(undefined, formData),
      changePassword(undefined, formData),
      listSessions(),
      revokeSession(undefined, formData),
      revokeOtherSessions(),
      readSecuritySummary(),
      listPasskeys(),
      renamePasskey(undefined, formData),
      deletePasskey(undefined, formData),
      disableTotp(),
      prepareRecoveryCodeRegeneration(),
      readOAuthConsentRequest(),
      submitOAuthConsent(undefined, formData),
      readOAuthResult(),
    ]);
    assert.equal(
      results.every((result) => result.state === "error"),
      true,
    );
    assert.equal(new Set(results.map((result) => result.requestId)).size, results.length);
  });

  test("principal and transaction-authority wrappers fail closed without browser input", async () => {
    const [principal, canonical, fresh, network, actor] = await Promise.all([
      resolveCurrentAuthPrincipal(),
      resolveCurrentAuthenticatedPrincipal(),
      resolveCurrentOrganisationFreshAuth("organisation.transfer_ownership"),
      resolveCurrentTrustedRequestNetwork(),
      getOrganisationActorContext(),
    ]);
    assert.equal(principal.state, "degraded");
    assert.equal(canonical.state, "degraded");
    assert.equal(fresh.state, "degraded");
    assert.equal(network.state, "degraded");
    assert.equal(actor, null);
  });

  test("action helpers sanitize return paths and expose no production ceremony", async () => {
    assert.equal(await resolvePasskeyReturnPath("https://attacker.invalid/steal"), "/account");
    assert.equal((await preparePasskeyEnrollment("Laptop")).state, "error");
    assert.equal((await prepareRecoveryCodesRevealRequest("totp_enrolment")).state, "error");
    assert.equal((await prepareRecoveryCodesRevealStatusRequest()).state, "error");
  });

  test("organisation gateway remains unavailable across every browser-facing lifecycle", async () => {
    const actor = Object.freeze({ userId: "user_1" }) as never;
    const base = {
      actor,
      organisationId: "org_1",
      idempotencyKey: "idempotency_1",
      audit: Object.freeze({}),
      notification: Object.freeze({}),
    };
    const results = await Promise.all([
      betterAuthOrganisationGateway.listForCurrentUser(actor),
      betterAuthOrganisationGateway.getForMember(actor, "org_1"),
      betterAuthOrganisationGateway.canCreate(actor),
      betterAuthOrganisationGateway.createForCurrentUser({
        ...base,
        name: "Example",
        slug: "example",
      } as never),
      betterAuthOrganisationGateway.setActive(base as never),
      betterAuthOrganisationGateway.update({
        ...base,
        name: "Updated",
      } as never),
      betterAuthOrganisationGateway.invite({
        ...base,
        email: "person@example.com",
        role: "member",
      } as never),
      betterAuthOrganisationGateway.resendInvitation({
        ...base,
        invitationId: "invitation_1",
      } as never),
      betterAuthOrganisationGateway.revokeInvitation({
        ...base,
        invitationId: "invitation_1",
      } as never),
      betterAuthOrganisationGateway.acceptInvitation({
        ...base,
        invitationReference: "reference_12345678901",
      } as never),
    ]);
    assert.equal(
      results.every((result) => !result.ok && result.reason === "unavailable"),
      true,
    );
  });
});
