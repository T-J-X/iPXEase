import { act, cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

// cspell:words noarchive remask unstub

vi.mock("next/navigation", () => ({
  useRouter: () => ({ refresh: vi.fn<() => void>() }),
}));

vi.mock("@/features/auth/public/recovery-codes.client", () => ({
  revealRecoveryCodes: vi.fn<() => Promise<unknown>>(),
}));

vi.mock("@/features/auth/public/security", () => ({
  prepareRecoveryCodeRegeneration: vi.fn<() => Promise<unknown>>(),
}));

import { revealRecoveryCodes } from "@/features/auth/public/recovery-codes.client";
import { prepareRecoveryCodeRegeneration } from "@/features/auth/public/security";

import { LicenceSecretControls } from "../licence-secret-controls";
import { RecoveryCodesControl } from "../recovery-codes-control";
import { AccountCeremonyProvider } from "../account-ceremony-context";

const unresolved = () => undefined;

function deferred<T>() {
  let resolve: (value: T) => void = unresolved;
  const promise = new Promise<T>((resolvePromise) => {
    resolve = resolvePromise;
  });
  return { promise, resolve };
}

function secretHeaders() {
  return {
    "Cache-Control": "private, no-store, max-age=0, must-revalidate",
    "CDN-Cache-Control": "no-store",
    "Content-Type": "application/json",
    Expires: "0",
    Pragma: "no-cache",
    Vary: "Cookie, Authorization",
    "Vercel-CDN-Cache-Control": "no-store",
    "X-Robots-Tag": "noindex, nofollow, noarchive, nosnippet",
  };
}

function revealedResponse(value: string) {
  const revealedAt = new Date();
  return new Response(
    JSON.stringify({
      displayUntil: new Date(revealedAt.getTime() + 60_000).toISOString(),
      key: value,
      licenceId: "opaque-licence-reference",
      requestId: "synthetic-reveal-reference",
      revealedAt: revealedAt.toISOString(),
      state: "revealed",
    }),
    { headers: secretHeaders(), status: 200 },
  );
}

function AccountRoute({ showSecurity }: { readonly showSecurity: boolean }) {
  return (
    <AccountCeremonyProvider>
      {showSecurity ? <RecoveryCodesControl /> : <p>Another account route</p>}
    </AccountCeremonyProvider>
  );
}

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe("one-time secret lifecycle", () => {
  it("drops a licence reveal that resolves after the page is hidden", async () => {
    let visibility: DocumentVisibilityState = "visible";
    vi.spyOn(document, "visibilityState", "get").mockImplementation(() => visibility);
    const response = deferred<Response>();
    vi.stubGlobal(
      "fetch",
      vi.fn<typeof fetch>(() => response.promise),
    );

    render(<LicenceSecretControls maskedKey="MASK-••••-TAIL" />);
    fireEvent.click(screen.getByRole("button", { name: "Reveal full key" }));
    await waitFor(() => expect(fetch).toHaveBeenCalledOnce());

    visibility = "hidden";
    document.dispatchEvent(new Event("visibilitychange"));
    await act(async () => response.resolve(revealedResponse("secret-material")));

    expect(screen.queryByText("secret-material")).toBeNull();
    expect(screen.getByText("MASK-••••-TAIL")).toBeTruthy();
  });

  it("moves focus into and back out of a successful licence reveal", async () => {
    vi.spyOn(document, "visibilityState", "get").mockReturnValue("visible");
    vi.stubGlobal(
      "fetch",
      vi.fn<typeof fetch>(async () => revealedResponse("focused-secret-material")),
    );

    render(<LicenceSecretControls maskedKey="MASK-••••-TAIL" />);
    fireEvent.click(screen.getByRole("button", { name: "Reveal full key" }));

    const copyButton = await screen.findByRole("button", {
      name: "Copy full key",
    });
    await waitFor(() => expect(document.activeElement).toBe(copyButton));
    expect(
      screen.getAllByText("Full licence key revealed. Treat it like a password."),
    ).toHaveLength(1);
    fireEvent.click(screen.getByRole("button", { name: "Hide full key" }));
    await waitFor(() =>
      expect(document.activeElement).toBe(screen.getByRole("button", { name: "Reveal full key" })),
    );
  });

  it("restores licence focus after a background-triggered remask", async () => {
    let visibility: DocumentVisibilityState = "visible";
    vi.spyOn(document, "visibilityState", "get").mockImplementation(() => visibility);
    vi.stubGlobal(
      "fetch",
      vi.fn<typeof fetch>(async () => revealedResponse("backgrounded-secret-material")),
    );

    render(<LicenceSecretControls maskedKey="MASK-••••-TAIL" />);
    fireEvent.click(screen.getByRole("button", { name: "Reveal full key" }));
    const copyButton = await screen.findByRole("button", {
      name: "Copy full key",
    });
    await waitFor(() => expect(document.activeElement).toBe(copyButton));

    visibility = "hidden";
    document.dispatchEvent(new Event("visibilitychange"));
    visibility = "visible";
    document.dispatchEvent(new Event("visibilitychange"));

    await waitFor(() =>
      expect(document.activeElement).toBe(screen.getByRole("button", { name: "Reveal full key" })),
    );
  });

  it("fences a replacement reveal that resolves after hiding as outcome unknown", async () => {
    let visibility: DocumentVisibilityState = "visible";
    vi.spyOn(document, "visibilityState", "get").mockImplementation(() => visibility);
    vi.mocked(prepareRecoveryCodeRegeneration).mockResolvedValue({
      data: {
        endpoint: "/api/auth/recovery-codes/reveal",
        method: "POST",
        purpose: "rotation",
        purposeHeaderName: "x-ipxease-recovery-purpose",
        state: "ready",
      },
      requestId: "synthetic-recovery-preparation",
      state: "success",
    });
    const reveal = deferred<Awaited<ReturnType<typeof revealRecoveryCodes>>>();
    vi.mocked(revealRecoveryCodes).mockReturnValue(reveal.promise);

    render(<RecoveryCodesControl />);
    fireEvent.click(screen.getByRole("button", { name: "Generate replacement codes" }));
    await waitFor(() => expect(revealRecoveryCodes).toHaveBeenCalledOnce());

    visibility = "hidden";
    document.dispatchEvent(new Event("visibilitychange"));
    await act(async () =>
      reveal.resolve({
        purpose: "rotation",
        recoveryCodes: ["recovery-material-sentinel"],
        requestId: "synthetic-recovery-reveal",
        state: "revealed",
      }),
    );

    expect(screen.queryByText("recovery-material-sentinel")).toBeNull();
    expect(screen.getByText("Recovery-code outcome not confirmed")).toBeTruthy();
    expect(screen.getByText("synthetic-recovery-preparation")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Generate replacement codes" })).toBeDisabled();
  });

  it("retains the outcome fence across an account-route unmount and ignores late success", async () => {
    vi.spyOn(document, "visibilityState", "get").mockReturnValue("visible");
    vi.mocked(prepareRecoveryCodeRegeneration).mockResolvedValue({
      data: {
        endpoint: "/api/auth/recovery-codes/reveal",
        method: "POST",
        purpose: "rotation",
        purposeHeaderName: "x-ipxease-recovery-purpose",
        state: "ready",
      },
      requestId: "synthetic-route-recovery-preparation",
      state: "success",
    });
    const reveal = deferred<Awaited<ReturnType<typeof revealRecoveryCodes>>>();
    vi.mocked(revealRecoveryCodes).mockReturnValue(reveal.promise);
    const view = render(<AccountRoute showSecurity />);

    fireEvent.click(screen.getByRole("button", { name: "Generate replacement codes" }));
    await waitFor(() => expect(revealRecoveryCodes).toHaveBeenCalledOnce());
    view.rerender(<AccountRoute showSecurity={false} />);
    await act(async () =>
      reveal.resolve({
        purpose: "rotation",
        recoveryCodes: ["late-unmounted-recovery-material"],
        requestId: "synthetic-route-recovery-reveal",
        state: "revealed",
      }),
    );
    view.rerender(<AccountRoute showSecurity />);

    expect(screen.queryByText("late-unmounted-recovery-material")).toBeNull();
    expect(screen.getByText("Recovery-code outcome not confirmed")).toBeTruthy();
    expect(screen.getByText("synthetic-route-recovery-preparation")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Generate replacement codes" })).toBeDisabled();
  });

  it("restores recovery-code focus after background hiding", async () => {
    let visibility: DocumentVisibilityState = "visible";
    vi.spyOn(document, "visibilityState", "get").mockImplementation(() => visibility);
    vi.mocked(prepareRecoveryCodeRegeneration).mockResolvedValue({
      data: {
        endpoint: "/api/auth/recovery-codes/reveal",
        method: "POST",
        purpose: "rotation",
        purposeHeaderName: "x-ipxease-recovery-purpose",
        state: "ready",
      },
      requestId: "synthetic-recovery-preparation",
      state: "success",
    });
    vi.mocked(revealRecoveryCodes).mockResolvedValue({
      purpose: "rotation",
      recoveryCodes: ["backgrounded-recovery-material"],
      requestId: "synthetic-recovery-reveal",
      state: "revealed",
    });

    render(<RecoveryCodesControl />);
    fireEvent.click(screen.getByRole("button", { name: "Generate replacement codes" }));
    const copyButton = await screen.findByRole("button", {
      name: "Copy all recovery codes",
    });
    await waitFor(() => expect(document.activeElement).toBe(copyButton));

    visibility = "hidden";
    document.dispatchEvent(new Event("visibilitychange"));
    visibility = "visible";
    document.dispatchEvent(new Event("visibilitychange"));

    await waitFor(() =>
      expect(document.activeElement).toBe(
        screen.getByRole("button", { name: "Generate replacement codes" }),
      ),
    );
  });
});
