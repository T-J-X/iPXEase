// cspell:words unstub
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { PasskeySetup } from "@/components/auth/PasskeySetup";
import { PasskeySignIn } from "@/components/auth/PasskeySignIn";
import { RecoveryCodeRevealHandoff } from "@/components/auth/RecoveryCodeReveal";
import { readTotpRecoveryHandoff } from "@/components/auth/recovery-code-handoff";
import type {
  ConfirmRecoveryCodesSavedResult,
  PasskeyClientOutcome,
} from "@/features/auth/public/contracts";
import type { RecoveryCodesClientOutcome } from "@/features/auth/public/recovery-code-response";
import type { RecoveryCodesRevealHandoffDto } from "@/features/auth/public/recovery-code-reveal-contract";
import { successActionResult } from "@/lib/security/safe-problem";

const navigation = vi.hoisted(() => ({ replace: vi.fn<(path: string) => void>() }));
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
const twoFactorActions = vi.hoisted(() => ({
  confirmRecoveryCodesSaved:
    vi.fn<typeof import("@/features/auth/public/two-factor").confirmRecoveryCodesSaved>(),
}));

vi.mock("next/navigation", () => ({
  useRouter: () => navigation,
}));
vi.mock("@/features/auth/public/passkeys.client", () => passkeyClient);
vi.mock("@/features/auth/public/recovery-codes.client", () => recoveryClient);
vi.mock("@/features/auth/public/two-factor", () => twoFactorActions);

const requestId = "request-passkey-recovery-0001";
const localStorageSetItem = vi.fn<(key: string, value: string) => void>();
const sessionStorageSetItem = vi.fn<(key: string, value: string) => void>();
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
const firstRecoveryCode = "IPX-A1B2-C3D4";
const recoveryCodes: readonly string[] = [
  firstRecoveryCode,
  "IPX-E5F6-G7H8",
  "IPX-J9K2-L3M4",
  "IPX-N5P6-Q7R8",
  "IPX-S9T2-U3V4",
  "IPX-W5X6-Y7Z8",
];

function setOnline(value: boolean) {
  Object.defineProperty(navigator, "onLine", {
    configurable: true,
    value,
  });
}

function setSecureContext(value: boolean) {
  Object.defineProperty(window, "isSecureContext", {
    configurable: true,
    value,
  });
}

function makePasskeysAvailable() {
  setSecureContext(true);
  vi.stubGlobal("PublicKeyCredential", function PublicKeyCredential() {});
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

function formForButton(name: string | RegExp) {
  const form = screen.getByRole("button", { name }).closest("form");
  if (!form) throw new Error("Expected submit button to belong to a form");
  return form;
}

beforeEach(() => {
  navigation.replace.mockReset();
  passkeyClient.createPasskey.mockReset();
  passkeyClient.isConditionalPasskeyAvailable.mockReset();
  passkeyClient.signInWithPasskey.mockReset();
  recoveryClient.isExactHandoff.mockReset();
  recoveryClient.revealRecoveryCodes.mockReset();
  twoFactorActions.confirmRecoveryCodesSaved.mockReset();
  passkeyClient.isConditionalPasskeyAvailable.mockResolvedValue(false);
  recoveryClient.isExactHandoff.mockImplementation((value) => value === handoff);
  setOnline(true);
  setSecureContext(false);
  localStorageSetItem.mockReset();
  sessionStorageSetItem.mockReset();
  installStorageSpies();
});

afterEach(() => {
  vi.unstubAllGlobals();
  setOnline(true);
  setSecureContext(false);
});

describe("passkey sign-in", () => {
  it("keeps password fallback available when WebAuthn is unavailable", async () => {
    render(<PasskeySignIn returnTo="/account" />);

    expect(
      await screen.findByText(
        "Passkeys aren’t available in this browser context. Password sign-in still works below.",
      ),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue with a passkey" })).toBeDisabled();
    expect(passkeyClient.isConditionalPasskeyAvailable).not.toHaveBeenCalled();
  });

  it("offers the explicit control when conditional mediation is unavailable", async () => {
    makePasskeysAvailable();
    render(<PasskeySignIn returnTo="/account" />);

    await waitFor(() => {
      expect(passkeyClient.isConditionalPasskeyAvailable).toHaveBeenCalledTimes(1);
    });
    expect(screen.getByRole("button", { name: "Continue with a passkey" })).toBeEnabled();
    expect(passkeyClient.signInWithPasskey).not.toHaveBeenCalled();
  });

  it("uses a conditional passkey result only for its reviewed destination", async () => {
    makePasskeysAvailable();
    passkeyClient.isConditionalPasskeyAvailable.mockResolvedValue(true);
    const result: PasskeyClientOutcome = {
      state: "success",
      navigation: { kind: "internal", path: "/account?from=passkey" },
    };
    passkeyClient.signInWithPasskey.mockResolvedValue(result);
    render(<PasskeySignIn returnTo="/account" />);

    await waitFor(() => {
      expect(passkeyClient.signInWithPasskey).toHaveBeenCalledWith({
        mediation: "conditional",
        returnTo: "/account",
      });
      expect(navigation.replace).toHaveBeenCalledWith("/account?from=passkey");
    });
  });

  it("blocks an explicit passkey attempt while offline", async () => {
    makePasskeysAvailable();
    render(<PasskeySignIn returnTo="/account" />);
    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Continue with a passkey" })).toBeEnabled();
    });
    setOnline(false);

    fireEvent.click(screen.getByRole("button", { name: "Continue with a passkey" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("You appear to be offline.");
    expect(passkeyClient.signInWithPasskey).not.toHaveBeenCalled();
  });

  it("renders cancellation safely and permits another explicit attempt", async () => {
    makePasskeysAvailable();
    passkeyClient.signInWithPasskey.mockResolvedValue({ state: "cancelled" });
    render(<PasskeySignIn returnTo="/account" />);
    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Continue with a passkey" })).toBeEnabled();
    });

    fireEvent.click(screen.getByRole("button", { name: "Continue with a passkey" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("The secure prompt was closed.");
    expect(passkeyClient.signInWithPasskey).toHaveBeenCalledWith({
      mediation: "required",
      returnTo: "/account",
    });
    expect(screen.getByRole("button", { name: "Continue with a passkey" })).toBeEnabled();
  });

  it("handles an explicit client exception without exposing it", async () => {
    makePasskeysAvailable();
    passkeyClient.signInWithPasskey.mockRejectedValue(new Error("private WebAuthn failure"));
    render(<PasskeySignIn returnTo="/account" />);
    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Continue with a passkey" })).toBeEnabled();
    });

    fireEvent.click(screen.getByRole("button", { name: "Continue with a passkey" }));

    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("We couldn’t complete that action safely.");
    expect(alert).not.toHaveTextContent("private WebAuthn failure");
  });

  it("announces explicit success and navigates once", async () => {
    makePasskeysAvailable();
    passkeyClient.signInWithPasskey.mockResolvedValue({
      state: "success",
      navigation: { kind: "internal", path: "/account/security" },
    });
    render(<PasskeySignIn returnTo="/account/security" />);
    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Continue with a passkey" })).toBeEnabled();
    });

    fireEvent.click(screen.getByRole("button", { name: "Continue with a passkey" }));

    await waitFor(() => {
      expect(navigation.replace).toHaveBeenCalledWith("/account/security");
    });
    expect(screen.getByText("Signed in. Continuing to your account…")).toBeInTheDocument();
  });
});

describe("passkey setup", () => {
  it("explains the unavailable secure-context state", () => {
    render(<PasskeySetup />);

    expect(screen.getByRole("button", { name: "Add passkey" })).toBeDisabled();
    expect(screen.getByText(/This browser context can’t create a passkey/u)).toHaveAttribute(
      "aria-live",
      "polite",
    );
  });

  it("focuses a locally validated empty name without invoking W13", async () => {
    makePasskeysAvailable();
    render(<PasskeySetup />);

    fireEvent.submit(formForButton("Add passkey"));

    await waitFor(() => {
      expect(screen.getByLabelText("Passkey name")).toHaveFocus();
    });
    expect(screen.getByLabelText("Passkey name")).toHaveAccessibleErrorMessage(
      "Give this passkey a recognisable name.",
    );
    expect(passkeyClient.createPasskey).not.toHaveBeenCalled();
  });

  it("trims the passkey name and follows the typed success destination", async () => {
    makePasskeysAvailable();
    const replace = vi.fn<(path: string) => void>();
    vi.stubGlobal("location", { replace });
    passkeyClient.createPasskey.mockResolvedValue({
      state: "success",
      navigation: { kind: "internal", path: "/account/security" },
    });
    render(<PasskeySetup />);
    fireEvent.change(screen.getByLabelText("Passkey name"), {
      target: { value: "  MacBook Touch ID  " },
    });

    fireEvent.submit(formForButton("Add passkey"));

    await waitFor(() => {
      expect(passkeyClient.createPasskey).toHaveBeenCalledWith({ name: "MacBook Touch ID" });
      expect(replace).toHaveBeenCalledWith("/account/security");
    });
    expect(screen.getByText("Passkey added. Returning to account security…")).toBeInTheDocument();
  });

  it("renders a stable rate-limit outcome", async () => {
    makePasskeysAvailable();
    passkeyClient.createPasskey.mockResolvedValue({ state: "rate_limited" });
    render(<PasskeySetup />);
    fireEvent.change(screen.getByLabelText("Passkey name"), {
      target: { value: "Security key" },
    });

    fireEvent.submit(formForButton("Add passkey"));

    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Too many attempts. Wait a moment, then try again.",
    );
  });

  it("distinguishes an offline exception from an unknown failure", async () => {
    makePasskeysAvailable();
    setOnline(false);
    passkeyClient.createPasskey.mockRejectedValue(new Error("private failure"));
    render(<PasskeySetup />);
    fireEvent.change(screen.getByLabelText("Passkey name"), {
      target: { value: "Security key" },
    });

    fireEvent.submit(formForButton("Add passkey"));

    expect(await screen.findByRole("alert")).toHaveTextContent("You appear to be offline.");
  });
});

describe("one-time recovery-code lifecycle", () => {
  it("accepts only the exact typed TOTP handoff", () => {
    recoveryClient.isExactHandoff.mockImplementation((value) => value === handoff);
    expect(readTotpRecoveryHandoff(successActionResult(handoff, requestId))).toEqual(handoff);
    expect(
      readTotpRecoveryHandoff(successActionResult({ ...handoff, purpose: "rotation" }, requestId)),
    ).toBeUndefined();
    expect(readTotpRecoveryHandoff({ state: "error" })).toBeUndefined();
  });

  it("reveals once, avoids browser persistence, and clears on pagehide", async () => {
    const addEventListenerSpy = vi.spyOn(window, "addEventListener");
    const removeEventListenerSpy = vi.spyOn(window, "removeEventListener");
    const outcome: RecoveryCodesClientOutcome = {
      state: "revealed",
      requestId: "123e4567-e89b-42d3-a456-426614174000",
      purpose: "totp_enrolment",
      recoveryCodes,
    };
    recoveryClient.revealRecoveryCodes.mockResolvedValue(outcome);
    render(<RecoveryCodeRevealHandoff handoff={handoff} />);

    const reveal = screen.getByRole("button", { name: "Reveal recovery codes" });
    fireEvent.click(reveal);
    fireEvent.click(reveal);

    expect(await screen.findByText(firstRecoveryCode)).toBeInTheDocument();
    expect(recoveryClient.revealRecoveryCodes).toHaveBeenCalledTimes(1);
    expect(screen.getByRole("button", { name: "Copy all recovery codes" })).toBeEnabled();
    expect(localStorageSetItem).not.toHaveBeenCalled();
    expect(sessionStorageSetItem).not.toHaveBeenCalled();
    expect(window.location.href).not.toContain(firstRecoveryCode);
    const pageHideListeners = addEventListenerSpy.mock.calls.filter(
      ([eventName]) => eventName === "pagehide",
    );
    expect(pageHideListeners).toHaveLength(1);
    const pageHideListener = pageHideListeners[0]?.[1];
    if (!pageHideListener) throw new Error("Expected a pagehide listener");

    act(() => {
      window.dispatchEvent(new Event("pagehide"));
    });
    expect(screen.queryByText(firstRecoveryCode)).not.toBeInTheDocument();
    expect(screen.getByText("Recovery codes are no longer displayed")).toBeInTheDocument();
    expect(removeEventListenerSpy).toHaveBeenCalledWith("pagehide", pageHideListener);

    addEventListenerSpy.mockRestore();
    removeEventListenerSpy.mockRestore();
  });

  it("does not retry an in-flight one-time reveal", async () => {
    const deferred = Promise.withResolvers<RecoveryCodesClientOutcome>();
    recoveryClient.revealRecoveryCodes.mockReturnValue(deferred.promise);
    render(<RecoveryCodeRevealHandoff handoff={handoff} />);
    const reveal = screen.getByRole("button", { name: "Reveal recovery codes" });

    fireEvent.click(reveal);
    fireEvent.click(reveal);

    expect(recoveryClient.revealRecoveryCodes).toHaveBeenCalledTimes(1);
    expect(screen.getByRole("button", { name: "Revealing recovery codes…" })).toBeDisabled();
    await act(async () => {
      deferred.resolve({ state: "error" });
      await deferred.promise;
    });
    expect(await screen.findByText("Recovery codes weren’t displayed")).toBeInTheDocument();
  });

  it("offers a safe account-security recovery after a correlated failure", async () => {
    recoveryClient.revealRecoveryCodes.mockResolvedValue({
      state: "rate_limited",
      requestId: "123e4567-e89b-42d3-a456-426614174000",
    });
    render(<RecoveryCodeRevealHandoff handoff={handoff} />);

    fireEvent.click(screen.getByRole("button", { name: "Reveal recovery codes" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("Too many attempts.");
    expect(screen.getByRole("link", { name: "Open account security" })).toHaveAttribute(
      "href",
      "/account/security",
    );
  });

  it("fails closed after a reveal exception", async () => {
    recoveryClient.revealRecoveryCodes.mockRejectedValue(new Error("private response failure"));
    render(<RecoveryCodeRevealHandoff handoff={handoff} />);

    fireEvent.click(screen.getByRole("button", { name: "Reveal recovery codes" }));

    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Account access is temporarily unavailable.");
    expect(alert).not.toHaveTextContent("private response failure");
  });

  it("clears successful confirmation before leaving the route", async () => {
    const replace = vi.fn<(path: string) => void>();
    vi.stubGlobal("location", { replace });
    const revealOutcome: RecoveryCodesClientOutcome = {
      state: "revealed",
      requestId: "123e4567-e89b-42d3-a456-426614174000",
      purpose: "totp_enrolment",
      recoveryCodes,
    };
    const confirmation: ConfirmRecoveryCodesSavedResult = successActionResult(
      { completed: true },
      requestId,
    );
    recoveryClient.revealRecoveryCodes.mockResolvedValue(revealOutcome);
    twoFactorActions.confirmRecoveryCodesSaved.mockResolvedValue(confirmation);
    render(<RecoveryCodeRevealHandoff handoff={handoff} />);
    fireEvent.click(screen.getByRole("button", { name: "Reveal recovery codes" }));
    expect(await screen.findByText(firstRecoveryCode)).toBeInTheDocument();
    fireEvent.click(screen.getByLabelText("I saved these recovery codes somewhere secure."));

    fireEvent.submit(formForButton("Finish setup"));

    await waitFor(() => {
      expect(replace).toHaveBeenCalledWith("/account/security");
    });
    expect(screen.queryByText(firstRecoveryCode)).not.toBeInTheDocument();
  });
});
