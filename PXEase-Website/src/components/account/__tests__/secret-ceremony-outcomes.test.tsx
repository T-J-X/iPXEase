import { act, cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

// cspell:words Faccount Fsecurity noarchive nosnippet unstub

import {
  createSafeProblem,
  type SafeProblemCode,
  type SecurityActionState,
} from "@/lib/security/safe-problem";

const mocks = vi.hoisted(() => ({
  prepareRecoveryCodeRegeneration: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  readRecoveryCodesRevealStatus: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  refresh: vi.fn<() => void>(),
  revealRecoveryCodes: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
}));

vi.mock("next/navigation", () => ({
  useRouter: () => ({ refresh: mocks.refresh }),
}));
vi.mock("@/features/auth/public/recovery-codes.client", () => ({
  readRecoveryCodesRevealStatus: mocks.readRecoveryCodesRevealStatus,
  revealRecoveryCodes: mocks.revealRecoveryCodes,
}));
vi.mock("@/features/auth/public/security", () => ({
  prepareRecoveryCodeRegeneration: mocks.prepareRecoveryCodeRegeneration,
}));

import { LicenceSecretControls } from "../licence-secret-controls";
import { RecoveryCodesControl } from "../recovery-codes-control";
import { AccountCeremonyProvider } from "../account-ceremony-context";

function secretHeaders(): Headers {
  return new Headers({
    "Cache-Control": "private, no-store, max-age=0, must-revalidate",
    "CDN-Cache-Control": "no-store",
    "Content-Type": "application/json",
    Expires: "0",
    Pragma: "no-cache",
    Vary: "Cookie, Authorization",
    "Vercel-CDN-Cache-Control": "no-store",
    "X-Robots-Tag": "noindex, nofollow, noarchive, nosnippet",
  });
}

function licenceFailureResponse(
  state: Exclude<SecurityActionState, "success">,
  code: SafeProblemCode,
): Response {
  const problem = createSafeProblem(code, "licence-failure-0001");
  return new Response(
    JSON.stringify({
      problem,
      requestId: problem.requestId,
      state,
    }),
    { headers: secretHeaders(), status: problem.status },
  );
}

function recoveryHandoff() {
  return {
    data: {
      endpoint: "/api/auth/recovery-codes/reveal",
      expiresAt: "2030-01-15T10:35:00.000Z",
      method: "POST",
      operationHeaderName: "x-ipxease-recovery-operation",
      operationReference: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
      purpose: "rotation",
      purposeHeaderName: "x-ipxease-recovery-purpose",
      state: "ready",
      statusEndpoint: "/api/auth/recovery-codes/reveal/status",
      statusMethod: "POST",
    },
    requestId: "recovery-handoff-0001",
    state: "success",
  };
}

beforeEach(() => {
  vi.resetAllMocks();
  vi.spyOn(document, "visibilityState", "get").mockReturnValue("visible");
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe("licence reveal ceremony outcomes", () => {
  it.each([
    ["fresh_auth_required", "fresh_auth_required", "Authenticate again before revealing the key."],
    [
      "mfa_required",
      "mfa_required",
      "Complete multi-factor authentication before revealing the key.",
    ],
    ["authentication_required", "authentication_required", "Your secure session ended."],
    ["session_expired", "session_expired", "Your secure session ended."],
    ["access_denied", "access_denied", "The licence key is unavailable to this account."],
    ["rate_limited", "rate_limited", "Too many reveal requests were made."],
    ["conflict", "conflict", "The licence changed before the reveal completed."],
    ["validation_error", "validation_failed", "The reveal request was rejected safely."],
    ["error", "temporarily_unavailable", "The secure reveal service is temporarily unavailable."],
  ] as const)("renders reviewed %s copy and retains only the mask", async (state, code, copy) => {
    vi.stubGlobal(
      "fetch",
      vi.fn<typeof fetch>(async () => licenceFailureResponse(state, code)),
    );
    render(<LicenceSecretControls maskedKey="MASK-••••-TAIL" />);

    fireEvent.click(screen.getByRole("button", { name: "Reveal full key" }));
    expect(await screen.findByText(new RegExp(copy, "u"))).toBeTruthy();
    expect(screen.getByText("MASK-••••-TAIL")).toBeTruthy();
    expect(document.body.textContent).not.toContain("raw-licence-material");
  });

  it("sends the frozen same-origin mutation envelope and supports a fresh retry", async () => {
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(licenceFailureResponse("rate_limited", "rate_limited"))
      .mockResolvedValueOnce(licenceFailureResponse("access_denied", "access_denied"));
    vi.stubGlobal("fetch", fetchMock);
    render(<LicenceSecretControls maskedKey="MASK-••••-TAIL" />);

    const revealButton = screen.getByRole("button", { name: "Reveal full key" });
    fireEvent.click(revealButton);
    await screen.findByText(/Too many reveal requests/u);
    await waitFor(() => expect(revealButton).toBeEnabled());
    fireEvent.click(revealButton);
    await screen.findByText(/unavailable to this account/u);

    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock).toHaveBeenLastCalledWith(
      "/api/licensing/reveal",
      expect.objectContaining({
        body: "{}",
        cache: "no-store",
        credentials: "same-origin",
        method: "POST",
        redirect: "manual",
      }),
    );
  });
});

describe("recovery-code replacement ceremony outcomes", () => {
  it("renders W13 preparation step-up without calling the one-time reveal", async () => {
    const problem = createSafeProblem("mfa_required", "recovery-prepare-mfa-0001");
    mocks.prepareRecoveryCodeRegeneration.mockResolvedValue({
      problem,
      requestId: problem.requestId,
      state: "mfa_required",
    });
    render(<RecoveryCodesControl />);

    fireEvent.click(screen.getByRole("button", { name: "Generate replacement codes" }));
    expect(await screen.findByRole("link", { name: "Confirm identity" })).toHaveAttribute(
      "href",
      "/two-factor?returnTo=%2Faccount%2Fsecurity",
    );
    expect(mocks.revealRecoveryCodes).not.toHaveBeenCalled();
  });

  it.each([
    ["fresh_auth_required", "Sign in again, then start a new replacement ceremony."],
    [
      "mfa_required",
      "Complete multi-factor authentication, then start a new replacement ceremony.",
    ],
    ["authentication_required", "Your secure session ended"],
    ["session_expired", "Your secure session ended"],
    ["rate_limited", "Too many recovery requests were made."],
    ["unavailable", "The one-time display did not complete safely."],
    ["error", "The one-time display did not complete safely."],
  ] as const)("renders correlated reveal state %s without retaining codes", async (state, copy) => {
    mocks.prepareRecoveryCodeRegeneration.mockResolvedValue(recoveryHandoff());
    mocks.revealRecoveryCodes.mockResolvedValue({
      requestId: "recovery-result-0001",
      state,
    });
    render(<RecoveryCodesControl />);

    fireEvent.click(screen.getByRole("button", { name: "Generate replacement codes" }));
    expect(await screen.findByText(new RegExp(copy, "u"))).toBeTruthy();
    expect(screen.getByText("recovery-result-0001")).toBeTruthy();
    expect(document.body.textContent).not.toContain("raw-recovery-material");
  });

  it("honours a producer-fenced ambiguous outcome without offering another reveal", async () => {
    mocks.prepareRecoveryCodeRegeneration.mockResolvedValueOnce(recoveryHandoff());
    mocks.revealRecoveryCodes.mockResolvedValueOnce({
      operationReference: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
      state: "outcome_unknown",
    });
    render(<RecoveryCodesControl />);
    const generateButton = screen.getByRole("button", {
      name: "Generate replacement codes",
    });
    fireEvent.click(generateButton);
    expect(await screen.findByText("Recovery-code outcome not confirmed")).toBeTruthy();
    expect(screen.getByText("recovery-handoff-0001")).toBeTruthy();
    expect(generateButton).toBeDisabled();
  });

  it("allows a fresh ceremony only when W13 confirms cancellation before dispatch", async () => {
    mocks.prepareRecoveryCodeRegeneration.mockResolvedValueOnce(recoveryHandoff());
    mocks.revealRecoveryCodes.mockResolvedValueOnce({
      operationReference: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
      state: "cancelled_before_dispatch",
    });
    render(<RecoveryCodesControl />);
    const generateButton = screen.getByRole("button", {
      name: "Generate replacement codes",
    });
    fireEvent.click(generateButton);

    await waitFor(() => expect(generateButton).toBeEnabled());
    expect(screen.queryByText("Recovery-code outcome not confirmed")).toBeNull();
    expect(
      screen.getByText("Recovery-code generation stopped before replacement began."),
    ).toBeTruthy();
  });

  it("keeps a pre-dispatch preparation exception retryable", async () => {
    mocks.prepareRecoveryCodeRegeneration.mockRejectedValueOnce(new Error("private detail"));
    render(<RecoveryCodesControl />);
    const generateButton = screen.getByRole("button", {
      name: "Generate replacement codes",
    });
    fireEvent.click(generateButton);
    expect(await screen.findByText(/one-time display did not complete safely/u)).toBeTruthy();
    await waitFor(() => expect(generateButton).toBeEnabled());
  });

  it("fences a reveal exception after a valid handoff", async () => {
    mocks.prepareRecoveryCodeRegeneration.mockResolvedValue(recoveryHandoff());
    mocks.revealRecoveryCodes.mockRejectedValue(new Error("private one-time detail"));
    render(<RecoveryCodesControl />);
    const generateButton = screen.getByRole("button", {
      name: "Generate replacement codes",
    });
    fireEvent.click(generateButton);
    expect(await screen.findByText("Recovery-code outcome not confirmed")).toBeTruthy();
    expect(generateButton).toBeDisabled();
  });

  it("bounds a stalled pre-dispatch preparation without consuming the ceremony", async () => {
    vi.useFakeTimers();
    try {
      mocks.prepareRecoveryCodeRegeneration.mockReturnValue(new Promise(() => undefined));
      render(<RecoveryCodesControl />);
      const generateButton = screen.getByRole("button", {
        name: "Generate replacement codes",
      });
      fireEvent.click(generateButton);

      await act(async () => vi.advanceTimersByTimeAsync(15_000));

      expect(screen.getByText(/one-time display did not complete safely/u)).toBeTruthy();
      expect(generateButton).toBeEnabled();
      expect(mocks.revealRecoveryCodes).not.toHaveBeenCalled();
    } finally {
      vi.useRealTimers();
    }
  });

  it("passes W13 an abort signal and the bounded reveal deadline", async () => {
    mocks.prepareRecoveryCodeRegeneration.mockResolvedValue(recoveryHandoff());
    mocks.revealRecoveryCodes.mockResolvedValue({
      operationReference: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
      state: "outcome_unknown",
    });
    render(
      <AccountCeremonyProvider>
        <RecoveryCodesControl />
      </AccountCeremonyProvider>,
    );
    const generateButton = screen.getByRole("button", {
      name: "Generate replacement codes",
    });
    fireEvent.click(generateButton);

    await waitFor(() => expect(mocks.revealRecoveryCodes).toHaveBeenCalledOnce());
    expect(mocks.revealRecoveryCodes).toHaveBeenCalledWith(
      recoveryHandoff().data,
      expect.objectContaining({
        deadlineMilliseconds: 15_000,
        signal: expect.any(AbortSignal),
      }),
    );
    expect(await screen.findByText("Recovery-code outcome not confirmed")).toBeTruthy();
  });

  it.each([
    ["not_started", "Replacement not started"],
    ["pending", "Replacement still pending"],
    ["completed_secret_lost", "Replacement completed without a retained copy"],
    ["failed", "Replacement failed"],
    ["expired", "Replacement status expired"],
    ["not_found", "Replacement status unavailable"],
  ] as const)(
    "shows the manual W05 %s operation status without retrying reveal",
    async (status, title) => {
      mocks.prepareRecoveryCodeRegeneration.mockResolvedValue(recoveryHandoff());
      mocks.revealRecoveryCodes.mockResolvedValue({
        operationReference: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
        state: "outcome_unknown",
      });
      mocks.readRecoveryCodesRevealStatus.mockResolvedValue({
        operation: { purpose: "rotation", status },
        requestId: `recovery-status-${status}`,
        state: "status",
      });
      render(
        <AccountCeremonyProvider>
          <RecoveryCodesControl />
        </AccountCeremonyProvider>,
      );
      const generateButton = screen.getByRole("button", {
        name: "Generate replacement codes",
      });
      fireEvent.click(generateButton);
      await screen.findByText("Recovery-code outcome not confirmed");

      expect(mocks.readRecoveryCodesRevealStatus).not.toHaveBeenCalled();
      fireEvent.click(screen.getByRole("button", { name: "Check operation status" }));

      expect(await screen.findByText(title)).toBeTruthy();
      expect(mocks.readRecoveryCodesRevealStatus).toHaveBeenCalledWith(
        recoveryHandoff().data,
        expect.objectContaining({
          deadlineMilliseconds: 15_000,
          signal: expect.any(AbortSignal),
        }),
      );
      expect(mocks.revealRecoveryCodes).toHaveBeenCalledOnce();
      expect(generateButton).toBeDisabled();
    },
  );

  it("shows unique replacement codes once, then hides and refreshes after acknowledgement", async () => {
    mocks.prepareRecoveryCodeRegeneration.mockResolvedValue(recoveryHandoff());
    mocks.revealRecoveryCodes.mockResolvedValue({
      purpose: "rotation",
      recoveryCodes: ["recovery-alpha", "recovery-beta"],
      requestId: "recovery-revealed-0001",
      state: "revealed",
    });
    render(<RecoveryCodesControl />);
    fireEvent.click(screen.getByRole("button", { name: "Generate replacement codes" }));

    expect(await screen.findByText("recovery-alpha")).toBeTruthy();
    expect(screen.getByText("recovery-beta")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "I have saved the codes" }));
    await waitFor(() => expect(screen.queryByText("recovery-alpha")).toBeNull());
    expect(screen.getByRole("button", { name: "Generate replacement codes" })).toBeTruthy();
    expect(mocks.refresh).toHaveBeenCalledOnce();
  });
});
