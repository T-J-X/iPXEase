// cspell:words Dpasskeys Enrollment Faccount Fsecurity Ftab
import { cleanup, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import ForgotPasswordPage from "@/app/(auth)/forgot-password/page";
import LoginPage from "@/app/(auth)/login/page";
import OAuthConsentPage from "@/app/(auth)/oauth/consent/page";
import OAuthResultPage from "@/app/(auth)/oauth/result/page";
import PasskeySetupPage from "@/app/(auth)/passkey/setup/page";
import RecoveryCodePage from "@/app/(auth)/recovery-code/page";
import RegisterPage from "@/app/(auth)/register/page";
import ResetPasswordPage from "@/app/(auth)/reset-password/page";
import SessionExpiredPage from "@/app/(auth)/session-expired/page";
import TwoFactorPage from "@/app/(auth)/two-factor/page";
import TwoFactorSetupPage from "@/app/(auth)/two-factor/setup/page";
import VerifyEmailPage from "@/app/(auth)/verify-email/page";
import type {
  EmailVerificationStateResult,
  OAuthConsentRequestResult,
  OAuthResult,
  PasskeySetupStateResult,
  PasswordResetStateResult,
  SecondFactorChallengeResult,
  TotpEnrollmentStateResult,
} from "@/features/auth/public/contracts";
import {
  createSafeProblem,
  problemActionResult,
  successActionResult,
} from "@/lib/security/safe-problem";

const emailActions = vi.hoisted(() => ({
  readEmailVerificationState:
    vi.fn<typeof import("@/features/auth/public/email-password").readEmailVerificationState>(),
  readPasswordResetState:
    vi.fn<typeof import("@/features/auth/public/email-password").readPasswordResetState>(),
  registerWithPassword:
    vi.fn<typeof import("@/features/auth/public/email-password").registerWithPassword>(),
  requestPasswordReset:
    vi.fn<typeof import("@/features/auth/public/email-password").requestPasswordReset>(),
  resendVerificationEmail:
    vi.fn<typeof import("@/features/auth/public/email-password").resendVerificationEmail>(),
  resetPassword: vi.fn<typeof import("@/features/auth/public/email-password").resetPassword>(),
  signInWithPassword:
    vi.fn<typeof import("@/features/auth/public/email-password").signInWithPassword>(),
}));
const twoFactorActions = vi.hoisted(() => ({
  beginTotpEnrollment:
    vi.fn<typeof import("@/features/auth/public/two-factor").beginTotpEnrollment>(),
  confirmRecoveryCodesSaved:
    vi.fn<typeof import("@/features/auth/public/two-factor").confirmRecoveryCodesSaved>(),
  confirmTotpEnrollment:
    vi.fn<typeof import("@/features/auth/public/two-factor").confirmTotpEnrollment>(),
  readSecondFactorChallenge:
    vi.fn<typeof import("@/features/auth/public/two-factor").readSecondFactorChallenge>(),
  readTotpEnrollmentState:
    vi.fn<typeof import("@/features/auth/public/two-factor").readTotpEnrollmentState>(),
  verifyRecoveryCode:
    vi.fn<typeof import("@/features/auth/public/two-factor").verifyRecoveryCode>(),
  verifyTotp: vi.fn<typeof import("@/features/auth/public/two-factor").verifyTotp>(),
}));
const passkeyActions = vi.hoisted(() => ({
  readPasskeySetupState:
    vi.fn<typeof import("@/features/auth/public/passkeys").readPasskeySetupState>(),
}));
const passkeyClient = vi.hoisted(() => ({
  createPasskey: vi.fn<typeof import("@/features/auth/public/passkeys.client").createPasskey>(),
  isConditionalPasskeyAvailable:
    vi.fn<typeof import("@/features/auth/public/passkeys.client").isConditionalPasskeyAvailable>(),
  signInWithPasskey:
    vi.fn<typeof import("@/features/auth/public/passkeys.client").signInWithPasskey>(),
}));
const recoveryClient = vi.hoisted(() => ({
  isExactHandoff:
    vi.fn<typeof import("@/features/auth/public/recovery-codes.client").isExactHandoff>(),
  revealRecoveryCodes:
    vi.fn<typeof import("@/features/auth/public/recovery-codes.client").revealRecoveryCodes>(),
}));
const oauthActions = vi.hoisted(() => ({
  readOAuthConsentRequest:
    vi.fn<typeof import("@/features/auth/public/oauth").readOAuthConsentRequest>(),
  readOAuthResult: vi.fn<typeof import("@/features/auth/public/oauth").readOAuthResult>(),
  submitOAuthConsent: vi.fn<typeof import("@/features/auth/public/oauth").submitOAuthConsent>(),
}));
const navigation = vi.hoisted(() => ({ replace: vi.fn<(path: string) => void>() }));

vi.mock("@/features/auth/public/email-password", () => emailActions);
vi.mock("@/features/auth/public/two-factor", () => twoFactorActions);
vi.mock("@/features/auth/public/passkeys", () => passkeyActions);
vi.mock("@/features/auth/public/passkeys.client", () => passkeyClient);
vi.mock("@/features/auth/public/recovery-codes.client", () => recoveryClient);
vi.mock("@/features/auth/public/oauth", () => oauthActions);
vi.mock("next/navigation", () => ({ useRouter: () => navigation }));

const requestId = "request-auth-page-0001";
const safeSearchParams = Promise.resolve({ returnTo: "/account/security?tab=passkeys#private" });

async function renderPage(page: Promise<React.ReactNode>) {
  cleanup();
  render(await page);
}

beforeEach(() => {
  emailActions.readEmailVerificationState.mockReset();
  emailActions.readPasswordResetState.mockReset();
  twoFactorActions.readSecondFactorChallenge.mockReset();
  twoFactorActions.readTotpEnrollmentState.mockReset();
  passkeyActions.readPasskeySetupState.mockReset();
  passkeyClient.isConditionalPasskeyAvailable.mockReset();
  recoveryClient.isExactHandoff.mockReset();
  oauthActions.readOAuthConsentRequest.mockReset();
  oauthActions.readOAuthResult.mockReset();
  navigation.replace.mockReset();
  passkeyClient.isConditionalPasskeyAvailable.mockResolvedValue(false);
  recoveryClient.isExactHandoff.mockReturnValue(false);
  Object.defineProperty(window, "isSecureContext", { configurable: true, value: false });
});

describe("public auth route composition", () => {
  it("preserves a W07-approved return path across login links and hidden fields", async () => {
    await renderPage(LoginPage({ searchParams: safeSearchParams }));

    expect(screen.getByRole("heading", { name: "Sign in calmly" })).toBeInTheDocument();
    expect(screen.getByDisplayValue("/account/security?tab=passkeys")).toHaveAttribute(
      "name",
      "returnTo",
    );
    expect(screen.getByRole("link", { name: "Forgot your password?" })).toHaveAttribute(
      "href",
      "/forgot-password?returnTo=%2Faccount%2Fsecurity%3Ftab%3Dpasskeys",
    );
    expect(screen.getByRole("link", { name: "Create an account" })).toHaveAttribute(
      "href",
      "/register?returnTo=%2Faccount%2Fsecurity%3Ftab%3Dpasskeys",
    );
    expect(document.body.innerHTML).not.toContain("#private");
  });

  it("renders registration and recovery routes with the same safe return contract", async () => {
    await renderPage(RegisterPage({ searchParams: safeSearchParams }));
    expect(
      screen.getByRole("heading", { name: "Create your IPXEase account" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Sign in" })).toHaveAttribute(
      "href",
      "/login?returnTo=%2Faccount%2Fsecurity%3Ftab%3Dpasskeys",
    );

    await renderPage(ForgotPasswordPage({ searchParams: safeSearchParams }));
    expect(screen.getByRole("heading", { name: "Recover password access" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Return to sign-in" })).toHaveAttribute(
      "href",
      "/login?returnTo=%2Faccount%2Fsecurity%3Ftab%3Dpasskeys",
    );
  });

  it("falls back safely when an expired-session return path is external", async () => {
    await renderPage(
      SessionExpiredPage({
        searchParams: Promise.resolve({ returnTo: "https://attacker.example/private" }),
      }),
    );

    expect(screen.getByRole("link", { name: "Sign in again" })).toHaveAttribute(
      "href",
      "/login?returnTo=%2Faccount",
    );
    expect(document.body).not.toHaveTextContent("attacker.example");
  });
});

describe("email ceremony route states", () => {
  it("renders ready and unavailable password-reset states", async () => {
    const ready: PasswordResetStateResult = successActionResult({ state: "ready" }, requestId);
    emailActions.readPasswordResetState.mockResolvedValue(ready);
    await renderPage(ResetPasswordPage({ searchParams: safeSearchParams }));
    expect(screen.getByLabelText("New password")).toBeInTheDocument();

    emailActions.readPasswordResetState.mockResolvedValue(
      problemActionResult(createSafeProblem("resource_unavailable", requestId)),
    );
    await renderPage(ResetPasswordPage({ searchParams: safeSearchParams }));
    expect(screen.getByRole("heading", { name: "Recovery step unavailable" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Start password recovery again" })).toHaveAttribute(
      "href",
      "/forgot-password?returnTo=%2Faccount%2Fsecurity%3Ftab%3Dpasskeys",
    );
  });

  it("renders verified, pending, and expired email states", async () => {
    const verified: EmailVerificationStateResult = successActionResult(
      { state: "verified", maskedEmail: "p•••@example.test" },
      requestId,
    );
    emailActions.readEmailVerificationState.mockResolvedValue(verified);
    await renderPage(VerifyEmailPage());
    expect(screen.getByRole("heading", { name: "Email verified" })).toBeInTheDocument();

    const pending: EmailVerificationStateResult = successActionResult(
      { state: "pending", maskedEmail: "p•••@example.test" },
      requestId,
    );
    emailActions.readEmailVerificationState.mockResolvedValue(pending);
    await renderPage(VerifyEmailPage());
    expect(screen.getByRole("heading", { name: "Check your inbox" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Send another verification email" })).toBeEnabled();

    const expired: EmailVerificationStateResult = successActionResult(
      { state: "expired", maskedEmail: null },
      requestId,
    );
    emailActions.readEmailVerificationState.mockResolvedValue(expired);
    await renderPage(VerifyEmailPage());
    expect(
      screen.getByRole("heading", { name: "Need another verification message?" }),
    ).toBeInTheDocument();
  });
});

describe("second-factor route branches", () => {
  it("selects every TOTP route outcome from the closed challenge DTO", async () => {
    const totp: SecondFactorChallengeResult = successActionResult(
      { state: "required", methods: ["totp", "recovery_code"], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(totp);
    await renderPage(TwoFactorPage({ searchParams: safeSearchParams }));
    expect(screen.getByLabelText("Authentication code")).toBeInTheDocument();

    const complete: SecondFactorChallengeResult = successActionResult(
      { state: "not_required", methods: [], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(complete);
    await renderPage(TwoFactorPage({ searchParams: safeSearchParams }));
    expect(
      screen.getByRole("heading", { name: "Security check already complete" }),
    ).toBeInTheDocument();

    const recoveryOnly: SecondFactorChallengeResult = successActionResult(
      { state: "required", methods: ["recovery_code"], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(recoveryOnly);
    await renderPage(TwoFactorPage({ searchParams: safeSearchParams }));
    expect(screen.getByRole("link", { name: "Use a recovery code" })).toBeInTheDocument();

    const expired: SecondFactorChallengeResult = successActionResult(
      { state: "expired", methods: [], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(expired);
    await renderPage(TwoFactorPage({ searchParams: safeSearchParams }));
    expect(screen.getByRole("heading", { name: "Security check expired" })).toBeInTheDocument();
  });

  it("selects every recovery-code route outcome from the same DTO", async () => {
    const recovery: SecondFactorChallengeResult = successActionResult(
      { state: "required", methods: ["recovery_code", "totp"], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(recovery);
    await renderPage(RecoveryCodePage({ searchParams: safeSearchParams }));
    expect(screen.getByLabelText("Recovery code")).toBeInTheDocument();

    const complete: SecondFactorChallengeResult = successActionResult(
      { state: "not_required", methods: [], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(complete);
    await renderPage(RecoveryCodePage({ searchParams: safeSearchParams }));
    expect(
      screen.getByRole("heading", { name: "Security check already complete" }),
    ).toBeInTheDocument();

    const totpOnly: SecondFactorChallengeResult = successActionResult(
      { state: "required", methods: ["totp"], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(totpOnly);
    await renderPage(RecoveryCodePage({ searchParams: safeSearchParams }));
    expect(screen.getByRole("link", { name: "Use an authentication code" })).toBeInTheDocument();

    const expired: SecondFactorChallengeResult = successActionResult(
      { state: "expired", methods: [], expiresAt: null },
      requestId,
    );
    twoFactorActions.readSecondFactorChallenge.mockResolvedValue(expired);
    await renderPage(RecoveryCodePage({ searchParams: safeSearchParams }));
    expect(screen.getByRole("heading", { name: "Recovery check expired" })).toBeInTheDocument();
  });
});

describe("security setup and OAuth routes", () => {
  it("renders ready and step-up TOTP setup states", async () => {
    const ready: TotpEnrollmentStateResult = successActionResult(
      { state: "ready", requiresPassword: true },
      requestId,
    );
    twoFactorActions.readTotpEnrollmentState.mockResolvedValue(ready);
    await renderPage(TwoFactorSetupPage());
    expect(screen.getByLabelText("Current password")).toBeInTheDocument();

    twoFactorActions.readTotpEnrollmentState.mockResolvedValue(
      problemActionResult(createSafeProblem("fresh_auth_required", requestId)),
    );
    await renderPage(TwoFactorSetupPage());
    expect(screen.getByRole("heading", { name: "Fresh sign-in required" })).toBeInTheDocument();
  });

  it("renders ready and step-up passkey setup states", async () => {
    const ready: PasskeySetupStateResult = successActionResult({ state: "ready" }, requestId);
    passkeyActions.readPasskeySetupState.mockResolvedValue(ready);
    await renderPage(PasskeySetupPage());
    expect(screen.getByLabelText("Passkey name")).toBeInTheDocument();

    passkeyActions.readPasskeySetupState.mockResolvedValue(
      problemActionResult(createSafeProblem("fresh_auth_required", requestId)),
    );
    await renderPage(PasskeySetupPage());
    expect(screen.getByRole("heading", { name: "Fresh sign-in required" })).toBeInTheDocument();
  });

  it("renders ready, authentication-required, and unavailable OAuth consent states", async () => {
    const ready: OAuthConsentRequestResult = successActionResult(
      {
        state: "ready",
        applicationName: "IPXEase for macOS",
        applicationDescription: "Connect this signed-in app.",
        accountLabel: "person@example.test",
        grantDurationLabel: "30 days",
        scopes: [
          {
            id: "account:read",
            label: "Read account details",
            description: "Read the account name.",
            required: true,
            selectedByDefault: true,
          },
        ],
      },
      requestId,
    );
    oauthActions.readOAuthConsentRequest.mockResolvedValue(ready);
    await renderPage(OAuthConsentPage());
    expect(screen.getByRole("button", { name: "Allow selected access" })).toBeEnabled();

    oauthActions.readOAuthConsentRequest.mockResolvedValue(
      problemActionResult(createSafeProblem("authentication_required", requestId)),
    );
    await renderPage(OAuthConsentPage());
    expect(screen.getByRole("heading", { name: "Sign in required" })).toBeInTheDocument();

    const disabled: OAuthConsentRequestResult = successActionResult(
      { state: "disabled" },
      requestId,
    );
    oauthActions.readOAuthConsentRequest.mockResolvedValue(disabled);
    await renderPage(OAuthConsentPage());
    expect(screen.getByRole("heading", { name: "App request unavailable" })).toBeInTheDocument();
  });

  it("renders the safe OAuth result route without a code or token", async () => {
    const result: OAuthResult = successActionResult({ state: "approved" }, requestId);
    oauthActions.readOAuthResult.mockResolvedValue(result);
    await renderPage(OAuthResultPage());

    expect(screen.getByRole("heading", { name: "App access approved" })).toBeInTheDocument();
    expect(document.body.innerHTML).not.toContain("token=");
    expect(document.body.innerHTML).not.toContain("code=");
  });
});
