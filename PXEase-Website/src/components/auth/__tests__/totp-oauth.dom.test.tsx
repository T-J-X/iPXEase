// cspell:words DPEHPK EHPK Enrollment JBSW JBSWY otpauth unstub
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { OAuthConsentForm } from "@/components/auth/OAuthConsentForm";
import { OAuthResult } from "@/components/auth/OAuthResult";
import { TotpEnrollment } from "@/components/auth/TotpEnrollment";
import type { OAuthConsentView } from "@/components/auth/oauth-view";
import type {
  BeginTotpEnrollmentResult,
  ConfirmTotpEnrollmentResult,
  OAuthConsentActionResult,
} from "@/features/auth/public/contracts";
import type { RecoveryCodesRevealHandoffDto } from "@/features/auth/public/recovery-code-reveal-contract";
import {
  createSafeProblem,
  problemActionResult,
  successActionResult,
} from "@/lib/security/safe-problem";

const twoFactorActions = vi.hoisted(() => ({
  beginTotpEnrollment:
    vi.fn<typeof import("@/features/auth/public/two-factor").beginTotpEnrollment>(),
  confirmRecoveryCodesSaved:
    vi.fn<typeof import("@/features/auth/public/two-factor").confirmRecoveryCodesSaved>(),
  confirmTotpEnrollment:
    vi.fn<typeof import("@/features/auth/public/two-factor").confirmTotpEnrollment>(),
}));
const recoveryClient = vi.hoisted(() => ({
  isExactHandoff:
    vi.fn<typeof import("@/features/auth/public/recovery-codes.client").isExactHandoff>(),
  revealRecoveryCodes:
    vi.fn<typeof import("@/features/auth/public/recovery-codes.client").revealRecoveryCodes>(),
}));
const oauthActions = vi.hoisted(() => ({
  submitOAuthConsent: vi.fn<typeof import("@/features/auth/public/oauth").submitOAuthConsent>(),
}));

vi.mock("@/features/auth/public/two-factor", () => twoFactorActions);
vi.mock("@/features/auth/public/recovery-codes.client", () => recoveryClient);
vi.mock("@/features/auth/public/oauth", () => oauthActions);

const requestId = "request-totp-oauth-0001";
const localStorageSetItem = vi.fn<(key: string, value: string) => void>();
const sessionStorageSetItem = vi.fn<(key: string, value: string) => void>();
const setupMaterial = {
  provisioningUri: "otpauth://totp/IPXEase:person?secret=JBSWY3DPEHPK3PXP&issuer=IPXEase",
  manualKey: "JBSW Y3DP EHPK 3PXP",
};
const handoff: RecoveryCodesRevealHandoffDto = {
  state: "ready",
  endpoint: "/api/auth/recovery-codes/reveal",
  method: "POST",
  statusEndpoint: "/api/auth/recovery-codes/reveal/status",
  statusMethod: "POST",
  purposeHeaderName: "x-ipxease-recovery-purpose",
  operationHeaderName: "x-ipxease-recovery-operation",
  purpose: "totp_enrolment",
  operationReference: "operation-reference-auth-recovery-00000001",
  expiresAt: "2026-08-29T12:15:00.000Z",
};

type ReadyConsent = Extract<OAuthConsentView, { state: "ready" }>;

const readyConsent: ReadyConsent = {
  state: "ready",
  accountLabel: "person@example.test",
  applicationDescription: "Connect the signed-in native app.",
  applicationName: "IPXEase for macOS",
  grantDurationLabel: "30 days",
  scopes: [
    {
      id: "account:read",
      label: "Read account details",
      description: "Read the account name and licence status.",
      required: true,
      selectedByDefault: true,
    },
    {
      id: "devices:manage",
      label: "Manage devices",
      description: "Register and remove this account’s devices.",
      required: false,
      selectedByDefault: false,
    },
    {
      id: "updates:read",
      label: "Read update access",
      description: "Check which downloads this account can use.",
      required: false,
      selectedByDefault: true,
    },
  ],
};

function formForButton(name: string | RegExp) {
  const form = screen.getByRole("button", { name }).closest("form");
  if (!form) throw new Error("Expected submit button to belong to a form");
  return form;
}

function installStorageSpies() {
  Object.defineProperty(window, "localStorage", {
    configurable: true,
    value: { setItem: localStorageSetItem },
  });
  Object.defineProperty(window, "sessionStorage", {
    configurable: true,
    value: { setItem: sessionStorageSetItem },
  });
}

beforeEach(() => {
  twoFactorActions.beginTotpEnrollment.mockReset();
  twoFactorActions.confirmRecoveryCodesSaved.mockReset();
  twoFactorActions.confirmTotpEnrollment.mockReset();
  recoveryClient.isExactHandoff.mockReset();
  recoveryClient.revealRecoveryCodes.mockReset();
  oauthActions.submitOAuthConsent.mockReset();
  recoveryClient.isExactHandoff.mockReturnValue(true);
  localStorageSetItem.mockReset();
  sessionStorageSetItem.mockReset();
  installStorageSpies();
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("TOTP enrolment lifecycle", () => {
  it("requires the current password only when the frozen state requests it", () => {
    const { rerender } = render(<TotpEnrollment requiresPassword />);
    expect(screen.getByLabelText("Current password")).toHaveAttribute(
      "autocomplete",
      "current-password",
    );

    rerender(<TotpEnrollment requiresPassword={false} />);
    expect(screen.queryByLabelText("Current password")).not.toBeInTheDocument();
    expect(
      screen.getByText("Your recent passkey verification will confirm this change."),
    ).toBeInTheDocument();
  });

  it("refreshes a history-restored setup page so ceremony material cannot reappear", () => {
    const reload = vi.fn<() => void>();
    vi.stubGlobal("location", { reload });
    render(<TotpEnrollment requiresPassword={false} />);
    const event = new Event("pageshow");
    Object.defineProperty(event, "persisted", { value: true });

    act(() => {
      window.dispatchEvent(event);
    });

    expect(reload).toHaveBeenCalledTimes(1);
  });

  it("renders QR and manual material only after the typed begin result", async () => {
    const result: BeginTotpEnrollmentResult = successActionResult(setupMaterial, requestId);
    twoFactorActions.beginTotpEnrollment.mockResolvedValue(result);
    render(<TotpEnrollment requiresPassword={false} />);

    fireEvent.submit(formForButton("Set up authenticator"));

    expect(await screen.findByTitle("IPXEase authenticator setup code")).toBeInTheDocument();
    expect(screen.getByText(setupMaterial.manualKey)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Copy setup key" })).toBeEnabled();
    expect(screen.getByLabelText("Authentication code")).toHaveAttribute(
      "autocomplete",
      "one-time-code",
    );
    expect(localStorageSetItem).not.toHaveBeenCalled();
    expect(sessionStorageSetItem).not.toHaveBeenCalled();
    expect(window.location.href).not.toContain(setupMaterial.manualKey);
  });

  it("moves from verified TOTP to the one-time recovery handoff", async () => {
    const beginResult: BeginTotpEnrollmentResult = successActionResult(setupMaterial, requestId);
    const confirmResult: ConfirmTotpEnrollmentResult = successActionResult(handoff, requestId);
    twoFactorActions.beginTotpEnrollment.mockResolvedValue(beginResult);
    twoFactorActions.confirmTotpEnrollment.mockResolvedValue(confirmResult);
    render(<TotpEnrollment requiresPassword={false} />);
    fireEvent.submit(formForButton("Set up authenticator"));
    expect(await screen.findByText(setupMaterial.manualKey)).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Authentication code"), {
      target: { value: "123456" },
    });

    fireEvent.submit(formForButton("Verify and continue"));

    expect(await screen.findByText("Reveal your recovery codes")).toBeInTheDocument();
    expect(screen.queryByText(setupMaterial.manualKey)).not.toBeInTheDocument();
  });

  it("renders reviewed failure copy without exposing rejected material", async () => {
    twoFactorActions.beginTotpEnrollment.mockResolvedValue(
      problemActionResult(createSafeProblem("fresh_auth_required", requestId)),
    );
    render(<TotpEnrollment requiresPassword />);

    fireEvent.submit(formForButton("Set up authenticator"));

    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Confirm your sign-in again before changing account security.",
    );
    expect(screen.queryByTitle("IPXEase authenticator setup code")).not.toBeInTheDocument();
  });
});

describe("OAuth consent and closed result UI", () => {
  it("labels required and optional scopes without preselecting extra access", () => {
    render(<OAuthConsentForm request={readyConsent} />);

    expect(screen.getByRole("heading", { name: "IPXEase for macOS" })).toBeInTheDocument();
    expect(screen.getByText(/Required for this connection/u)).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: /Manage devices/u })).not.toBeChecked();
    expect(screen.getByRole("checkbox", { name: /Read update access/u })).toBeChecked();
    expect(screen.getByText(/Your password, passkeys, authentication codes/u)).toBeInTheDocument();
  });

  it("supports an optional-only reviewed request", () => {
    const optionalOnly: ReadyConsent = {
      ...readyConsent,
      scopes: [
        {
          id: "devices:manage",
          label: "Manage devices",
          description: "Register and remove this account’s devices.",
          required: false,
          selectedByDefault: false,
        },
      ],
    };
    render(<OAuthConsentForm request={optionalOnly} />);

    expect(screen.queryByText(/Required for this connection/u)).not.toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: /Manage devices/u })).not.toBeChecked();
  });

  it("submits allow through the typed action and approved navigation", async () => {
    const replace = vi.fn<(path: string) => void>();
    vi.stubGlobal("location", { replace });
    const result: OAuthConsentActionResult = successActionResult(
      {
        state: "approved",
        navigation: { kind: "internal", path: "/oauth/result" },
      },
      requestId,
    );
    oauthActions.submitOAuthConsent.mockResolvedValue(result);
    render(<OAuthConsentForm request={readyConsent} />);

    fireEvent.click(screen.getByRole("button", { name: "Allow selected access" }));

    await waitFor(() => {
      expect(oauthActions.submitOAuthConsent).toHaveBeenCalledTimes(1);
      expect(replace).toHaveBeenCalledWith("/oauth/result");
    });
    expect(screen.getByText("Your choice was saved. Returning to the app…")).toBeInTheDocument();
  });

  it("shows the decision-specific pending state for cancellation", async () => {
    const replace = vi.fn<(path: string) => void>();
    vi.stubGlobal("location", { replace });
    const deferred = Promise.withResolvers<OAuthConsentActionResult>();
    oauthActions.submitOAuthConsent.mockReturnValue(deferred.promise);
    render(<OAuthConsentForm request={readyConsent} />);

    fireEvent.click(screen.getByRole("button", { name: "Cancel" }));

    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Cancelling…" })).toBeDisabled();
      expect(screen.getByRole("button", { name: "Allow selected access" })).toBeDisabled();
    });
    await act(async () => {
      deferred.resolve(
        successActionResult(
          {
            state: "cancelled",
            navigation: { kind: "internal", path: "/oauth/result" },
          },
          requestId,
        ),
      );
      await deferred.promise;
    });
  });

  it("renders every closed safe OAuth result", () => {
    const { rerender } = render(<OAuthResult result="approved" />);
    expect(screen.getByRole("heading", { name: "App access approved" })).toBeInTheDocument();

    rerender(<OAuthResult result="cancelled" />);
    expect(screen.getByRole("heading", { name: "App access cancelled" })).toBeInTheDocument();

    rerender(<OAuthResult result="expired" />);
    expect(screen.getByRole("heading", { name: "This app request expired" })).toBeInTheDocument();

    rerender(<OAuthResult result="unavailable" />);
    expect(screen.getByRole("heading", { name: "App sign-in is unavailable" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Open account security" })).toHaveAttribute(
      "href",
      "/account/security",
    );
  });
});
