// cspell:words Faccount unstub webauthn
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import {
  ForgotPasswordForm,
  PasswordLoginForm,
  RegisterForm,
  ResendVerificationForm,
  ResetPasswordForm,
} from "@/components/auth/EmailPasswordForms";
import { RecoveryCodeChallengeForm, TotpChallengeForm } from "@/components/auth/TwoFactorForms";
import type {
  GenericEmailRequestResult,
  PasswordSignInResult,
  RecoveryCodeVerificationResult,
} from "@/features/auth/public/contracts";
import {
  createSafeProblem,
  problemActionResult,
  successActionResult,
  validationActionResult,
} from "@/lib/security/safe-problem";

const emailActions = vi.hoisted(() => ({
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
  verifyRecoveryCode:
    vi.fn<typeof import("@/features/auth/public/two-factor").verifyRecoveryCode>(),
  verifyTotp: vi.fn<typeof import("@/features/auth/public/two-factor").verifyTotp>(),
}));

vi.mock("@/features/auth/public/email-password", () => emailActions);
vi.mock("@/features/auth/public/two-factor", () => twoFactorActions);

const requestId = "request-auth-form-0001";

function setOnline(value: boolean) {
  Object.defineProperty(navigator, "onLine", {
    configurable: true,
    value,
  });
}

function formForButton(name: string | RegExp) {
  const form = screen.getByRole("button", { name }).closest("form");
  if (!form) throw new Error("Expected submit button to belong to a form");
  return form;
}

beforeEach(() => {
  setOnline(true);
  emailActions.registerWithPassword.mockReset();
  emailActions.requestPasswordReset.mockReset();
  emailActions.resendVerificationEmail.mockReset();
  emailActions.resetPassword.mockReset();
  emailActions.signInWithPassword.mockReset();
  twoFactorActions.verifyRecoveryCode.mockReset();
  twoFactorActions.verifyTotp.mockReset();
});

afterEach(() => {
  vi.unstubAllGlobals();
  setOnline(true);
});

describe("email and password form semantics", () => {
  it("associates every registration control without duplicate IDs", () => {
    const { container } = render(<RegisterForm returnTo="/account?from=register" />);

    expect(screen.getByLabelText("Name")).toHaveAttribute("autocomplete", "name");
    expect(screen.getByLabelText("Email address")).toHaveAttribute("autocomplete", "username");
    expect(screen.getByLabelText("Email address")).toHaveAttribute("inputmode", "email");
    expect(screen.getByLabelText("Password")).toHaveAttribute("autocomplete", "new-password");
    expect(screen.getByLabelText("Confirm password")).toHaveAttribute(
      "autocomplete",
      "new-password",
    );
    expect(
      screen.getByRole("checkbox", { name: /I agree to the terms and privacy notice\./u }),
    ).toHaveAttribute("type", "checkbox");
    expect(container.querySelector('input[name="returnTo"]')).toHaveValue("/account?from=register");
    expect(screen.getByRole("link", { name: "website terms" })).toHaveAttribute(
      "href",
      "/legal/terms",
    );

    const ids = [...container.querySelectorAll("[id]")].map((element) => element.id);
    expect(new Set(ids).size).toBe(ids.length);
    const password = screen.getByLabelText("Password");
    const describedBy = password.getAttribute("aria-describedby");
    expect(describedBy).toBeTruthy();
    for (const id of describedBy?.split(" ") ?? []) {
      expect(document.getElementById(id)).toBeInTheDocument();
    }
  });

  it("supports password-manager login and reviewed recovery navigation", () => {
    render(
      <PasswordLoginForm
        forgotPasswordHref="/forgot-password?returnTo=%2Faccount"
        returnTo="/account"
      />,
    );

    expect(screen.getByLabelText("Email address")).toHaveAttribute(
      "autocomplete",
      "username webauthn",
    );
    expect(screen.getByLabelText("Password")).toHaveAttribute("autocomplete", "current-password");
    expect(screen.getByRole("button", { name: "Sign in with password" })).toBeEnabled();
    expect(screen.getByRole("link", { name: "Forgot your password?" })).toHaveAttribute(
      "href",
      "/forgot-password?returnTo=%2Faccount",
    );
  });

  it("renders recovery, resend, and reset controls with interoperable autocomplete", () => {
    const { rerender } = render(<ForgotPasswordForm returnTo="/account" />);
    expect(screen.getByLabelText("Email address")).toHaveAttribute("autocomplete", "email");
    expect(screen.getByRole("button", { name: "Send recovery instructions" })).toBeEnabled();

    rerender(<ResendVerificationForm />);
    expect(screen.getByRole("button", { name: "Send another verification email" })).toBeEnabled();

    rerender(<ResetPasswordForm returnTo="/account/security" />);
    expect(screen.getByLabelText("New password")).toHaveAttribute("autocomplete", "new-password");
    expect(screen.getByLabelText("Confirm new password")).toHaveAttribute(
      "autocomplete",
      "new-password",
    );
    expect(screen.getAllByRole("button", { name: "Show password" })).toHaveLength(2);
  });
});

describe("two-factor form semantics", () => {
  it("supports paste-friendly one-time codes and the recovery route", () => {
    const { rerender } = render(
      <TotpChallengeForm alternateHref="/recovery-code" returnTo="/account" />,
    );
    const totp = screen.getByLabelText("Authentication code");
    expect(totp).toHaveAttribute("autocomplete", "one-time-code");
    expect(totp).toHaveAttribute("inputmode", "numeric");
    expect(screen.getByRole("link", { name: "Use a recovery code" })).toHaveAttribute(
      "href",
      "/recovery-code",
    );

    rerender(<RecoveryCodeChallengeForm alternateHref="/two-factor" returnTo="/account" />);
    const recoveryCode = screen.getByLabelText("Recovery code");
    expect(recoveryCode).toHaveAttribute("autocomplete", "off");
    expect(recoveryCode).toHaveAttribute("inputmode", "text");
    expect(screen.getByRole("link", { name: "Use an authentication code" })).toHaveAttribute(
      "href",
      "/two-factor",
    );
  });
});

describe("real React action-state behavior through frozen W13 signatures", () => {
  it("renders generic enumeration-safe success from password recovery", async () => {
    emailActions.requestPasswordReset.mockResolvedValue(
      successActionResult({ accepted: true }, requestId),
    );
    render(<ForgotPasswordForm returnTo="/account" />);
    fireEvent.change(screen.getByLabelText("Email address"), {
      target: { value: "person@example.test" },
    });

    fireEvent.submit(formForButton("Send recovery instructions"));

    await waitFor(() => {
      expect(emailActions.requestPasswordReset).toHaveBeenCalledTimes(1);
      expect(
        screen.getByText(
          "If an account can use that address, we’ve sent password recovery instructions.",
        ),
      ).toBeInTheDocument();
    });
    expect(document.body).not.toHaveTextContent("person@example.test");
  });

  it("maps stable validation codes to associated reviewed field copy", async () => {
    emailActions.registerWithPassword.mockResolvedValue(
      validationActionResult(createSafeProblem("validation_failed", requestId), {
        acceptTerms: ["required"],
        email: ["invalid"],
        password: ["too_short"],
      }),
    );
    render(<RegisterForm returnTo="/account" />);

    fireEvent.submit(formForButton("Create account"));

    await waitFor(() => {
      expect(screen.getByLabelText("Email address")).toHaveFocus();
    });
    expect(screen.getByLabelText("Email address")).toHaveAccessibleErrorMessage(
      "Enter an email address in the format name@example.com.",
    );
    expect(screen.getByLabelText("Password")).toHaveAccessibleErrorMessage(
      "Use at least 12 characters.",
    );
    expect(
      screen.getByRole("checkbox", { name: /I agree to the terms and privacy notice\./u }),
    ).toHaveAccessibleErrorMessage("Confirm the terms and privacy notice to continue.");
  });

  it("shows pending state once and resolves the action without duplicate submission", async () => {
    const deferred = Promise.withResolvers<GenericEmailRequestResult>();
    emailActions.requestPasswordReset.mockReturnValue(deferred.promise);
    render(<ForgotPasswordForm returnTo="/account" />);
    fireEvent.change(screen.getByLabelText("Email address"), {
      target: { value: "person@example.test" },
    });

    fireEvent.submit(formForButton("Send recovery instructions"));

    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Sending instructions…" })).toBeDisabled();
    });
    expect(formForButton("Sending instructions…")).toHaveAttribute("aria-busy", "true");
    expect(emailActions.requestPasswordReset).toHaveBeenCalledTimes(1);

    await act(async () => {
      deferred.resolve(successActionResult({ accepted: true }, requestId));
      await deferred.promise;
    });
    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Send recovery instructions" })).toBeEnabled();
    });
    expect(emailActions.requestPasswordReset).toHaveBeenCalledTimes(1);
  });

  it("blocks offline form submission before the W13 action is called", async () => {
    setOnline(false);
    render(<ForgotPasswordForm returnTo="/account" />);
    const form = formForButton("Send recovery instructions");
    const event = new Event("submit", { bubbles: true, cancelable: true });

    fireEvent(form, event);

    expect(event.defaultPrevented).toBe(true);
    expect(emailActions.requestPasswordReset).not.toHaveBeenCalled();
    expect(await screen.findByRole("alert")).toHaveTextContent("You appear to be offline.");
  });

  it("navigates only to the W13-returned internal login destination", async () => {
    const replace = vi.fn<(path: string) => void>();
    vi.stubGlobal("location", { replace });
    const result: PasswordSignInResult = successActionResult(
      {
        completed: true,
        secondFactorRequired: false,
        navigation: { kind: "internal", path: "/account?from=login" },
      },
      requestId,
    );
    emailActions.signInWithPassword.mockResolvedValue(result);
    render(<PasswordLoginForm forgotPasswordHref="/forgot-password" returnTo="/account" />);

    fireEvent.submit(formForButton("Sign in with password"));

    await waitFor(() => {
      expect(replace).toHaveBeenCalledWith("/account?from=login");
    });
    expect(screen.getByText("Signed in. Continuing to your account…")).toBeInTheDocument();
  });

  it("renders reviewed retry copy from a stable password-reset problem", async () => {
    emailActions.resetPassword.mockResolvedValue(
      problemActionResult(createSafeProblem("rate_limited", requestId, { retryAfterSeconds: 61 })),
    );
    render(<ResetPasswordForm returnTo="/account" />);

    fireEvent.submit(formForButton("Change password"));

    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Too many attempts. Try again in 61 seconds.",
    );
  });

  it("renders a challenge without exposing server detail", async () => {
    twoFactorActions.verifyTotp.mockResolvedValue(
      problemActionResult(createSafeProblem("mfa_required", requestId)),
    );
    render(<TotpChallengeForm alternateHref="/recovery-code" returnTo="/account" />);

    fireEvent.submit(formForButton("Continue"));

    expect(await screen.findByRole("alert")).toHaveTextContent(
      "One more security check is required.",
    );
  });

  it("accepts a recovery-code result and follows its approved destination", async () => {
    const replace = vi.fn<(path: string) => void>();
    vi.stubGlobal("location", { replace });
    const result: RecoveryCodeVerificationResult = successActionResult(
      {
        completed: true,
        replacementRequired: true,
        navigation: { kind: "internal", path: "/account/security" },
      },
      requestId,
    );
    twoFactorActions.verifyRecoveryCode.mockResolvedValue(result);
    render(<RecoveryCodeChallengeForm alternateHref="/two-factor" returnTo="/account" />);

    fireEvent.submit(formForButton("Continue"));

    await waitFor(() => {
      expect(replace).toHaveBeenCalledWith("/account/security");
    });
    expect(screen.getByText("Recovery code accepted. Continuing…")).toBeInTheDocument();
  });
});
