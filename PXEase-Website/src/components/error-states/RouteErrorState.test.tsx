// @vitest-environment jsdom

import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  captureException: vi.fn<(error: unknown, context?: unknown) => string>(),
}));

vi.mock("@sentry/nextjs", () => ({ captureException: mocks.captureException }));

import GlobalError from "@/app/global-error";

import { LoadingState } from "./LoadingState";
import { RecoveryState } from "./RecoveryState";
import { RouteErrorState } from "./RouteErrorState";

describe("route recovery components", () => {
  beforeEach(() => mocks.captureException.mockReset());

  it("focuses the safe heading, reports once, and invokes retry", async () => {
    const retry = vi.fn<() => void>();
    const firstError = new Error("Bearer secret customer@example.com");
    const view = render(
      <RouteErrorState
        component="support"
        error={firstError}
        errorCode="support_submission_failed"
        retry={retry}
        routeClass="support-sensitive"
      />,
    );

    const heading = screen.getByRole("heading", { level: 1 });
    await waitFor(() => expect(document.activeElement).toBe(heading));
    expect(screen.queryByText(/Bearer secret|customer@example\.com/)).toBeNull();
    expect(mocks.captureException).toHaveBeenCalledOnce();

    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(retry).toHaveBeenCalledOnce();

    view.rerender(
      <RouteErrorState
        component="support"
        error={firstError}
        errorCode="support_submission_failed"
        retry={retry}
        routeClass="unknown"
      />,
    );
    expect(mocks.captureException).toHaveBeenCalledOnce();

    const nextError = Object.assign(new Error("second private error"), {
      digest: "digest_02",
    });
    view.rerender(
      <RouteErrorState
        component="support"
        error={nextError}
        errorCode="support_submission_failed"
        retry={retry}
        routeClass="support-sensitive"
      />,
    );
    await waitFor(() => expect(mocks.captureException).toHaveBeenCalledTimes(2));
    expect(screen.getByText("Reference: digest_02")).not.toBeNull();
  });

  it("uses the required provisioning and recalled language", () => {
    const { rerender } = render(<RecoveryState kind="provisioning" />);
    expect(
      screen.getByRole("heading", {
        name: "Payment is confirmed; licence setup is still reconciling",
      }),
    ).not.toBeNull();

    rerender(<RecoveryState kind="recalled" />);
    expect(screen.getByRole("heading", { name: "This release is not available" })).not.toBeNull();
  });

  it("keeps forbidden recovery generic and directs the next action", () => {
    render(
      <RecoveryState
        kind="forbidden"
        primaryAction={{ label: "Return to account", href: "/account" }}
        secondaryAction={{ label: "Contact support", href: "/support" }}
      />,
    );

    expect(
      screen.getByRole("heading", { level: 1, name: "You cannot continue on this route" }),
    ).not.toBeNull();
    expect(screen.getByText("Access unavailable")).not.toBeNull();
    expect(screen.getByText("Access unavailable").getAttribute("data-state-tone")).toBe("info");
    expect(screen.getByRole("link", { name: "Return to account" })).not.toBeNull();
  });

  it("never renders an unsafe recovery URL", () => {
    render(
      <RecoveryState
        kind="failed"
        primaryAction={{ label: "Continue", href: "javascript:alert(1)" }}
      />,
    );
    expect(screen.getByRole("link", { name: "Continue" }).getAttribute("href")).toBe("/support");
  });

  it("renders a bounded reference with a secondary-only recovery action", () => {
    render(
      <RecoveryState
        kind="degraded"
        reference="ref_safe-01"
        secondaryAction={{ label: "Read support", href: "/support/licensing" }}
      />,
    );

    expect(screen.getByText("Reference: ref_safe-01")).not.toBeNull();
    expect(screen.getByText("Service degraded").getAttribute("data-state-tone")).toBe("warning");
    expect(screen.getByRole("link", { name: "Read support" }).getAttribute("href")).toBe(
      "/support/licensing",
    );
  });

  it("announces loading while reserving a stable region", () => {
    render(<LoadingState />);
    expect(screen.getByRole("status").getAttribute("aria-busy")).toBe("true");
  });

  it("focuses global recovery and keeps a no-JavaScript support route", async () => {
    const reset = vi.fn<() => void>();
    render(<GlobalError error={new Error("private global failure")} reset={reset} />, {
      // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- React supports a Document root for Next's reserved HTML boundary.
      container: document as unknown as HTMLElement,
    });

    const heading = screen.getByRole("heading", {
      level: 1,
      name: "This route stopped before completing",
    });
    await waitFor(() => expect(document.activeElement).toBe(heading));
    expect(screen.getByRole("link", { name: "Contact support" }).getAttribute("href")).toBe(
      "/support",
    );

    expect(screen.getByRole("button", { name: "Try again" })).not.toBeNull();
  });
});
