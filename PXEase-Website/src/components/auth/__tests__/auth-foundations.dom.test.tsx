// cspell:words unstub
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import AccessDeniedPage from "@/app/(auth)/access-denied/page";
import AuthErrorBoundary from "@/app/(auth)/error";
import AuthLayout from "@/app/(auth)/layout";
import AuthLoading from "@/app/(auth)/loading";
import PasskeyManagementHandoffPage from "@/app/(auth)/passkey/manage/page";
import { AuthActionFeedback } from "@/components/auth/AuthActionFeedback";
import { AuthPendingButton } from "@/components/auth/AuthPendingButton";
import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import type { AuthActionView } from "@/components/auth/auth-action-view";
import { useAuthResultNavigation } from "@/components/auth/useAuthResultNavigation";
import { useOfflineAwareAuthView } from "@/components/auth/useOfflineAwareAuthView";

function setOnline(value: boolean) {
  Object.defineProperty(navigator, "onLine", {
    configurable: true,
    value,
  });
}

function OfflineHarness({ result }: { result: unknown }) {
  const { onSubmit, view } = useOfflineAwareAuthView(result);

  return (
    <form aria-label="Offline test form" onSubmit={onSubmit}>
      <output>{view.problem}</output>
      <button type="submit">Submit</button>
    </form>
  );
}

function NavigationHarness({ result }: { result: unknown }) {
  const path = useAuthResultNavigation(result);
  return <output>{path ?? "No destination"}</output>;
}

afterEach(() => {
  vi.unstubAllGlobals();
  setOnline(true);
});

describe("auth shell and static route foundations", () => {
  it("provides the labelled auth workspace, evidence path, and optional footer", () => {
    const view = render(
      <AuthShell
        eyebrow="ACCOUNT / TEST"
        footer={<p>Need another route?</p>}
        introduction="A calm introduction."
        title="Secure account test"
      >
        <p>Form content</p>
      </AuthShell>,
    );

    expect(screen.getByRole("main")).toHaveAttribute("id", "main-content");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Secure account test");
    expect(screen.getByRole("link", { name: "IPXEase home" })).toHaveAttribute("href", "/");
    expect(
      screen.getByRole("heading", { name: "Choose the route that works for you" }),
    ).toBeInTheDocument();
    expect(screen.getAllByRole("listitem")).toHaveLength(3);
    expect(screen.getByText("Need another route?")).toBeInTheDocument();
    expect(
      screen.getByText("Account actions don’t start IPXEase or change your network."),
    ).toBeInTheDocument();

    view.rerender(
      <AuthShell eyebrow="ACCOUNT / TEST" introduction="A calm introduction." title="No footer">
        <p>Form content</p>
      </AuthShell>,
    );
    expect(screen.queryByText("Need another route?")).not.toBeInTheDocument();
  });

  it("renders the reusable route state with an associated heading and action", () => {
    render(
      <AuthRouteState
        actionHref="/account"
        actionLabel="Return safely"
        detail="No protected data was changed."
        title="Action unavailable"
      />,
    );

    expect(screen.getByRole("region", { name: "Action unavailable" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Return safely" })).toHaveAttribute("href", "/account");
  });

  it("executes static auth routes and preserves layout children", () => {
    const layoutChild = <p>Layout child</p>;
    const { rerender } = render(AuthLayout({ children: layoutChild }));
    expect(screen.getByText("Layout child")).toBeInTheDocument();

    rerender(<AuthLoading />);
    expect(screen.getByRole("heading", { name: "One moment" })).toBeInTheDocument();
    expect(screen.getByText("Loading account access…")).toHaveAttribute("aria-live", "polite");

    rerender(<AccessDeniedPage />);
    expect(screen.getByRole("heading", { name: "Access isn’t available" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Return to your account" })).toHaveAttribute(
      "href",
      "/account",
    );

    rerender(<PasskeyManagementHandoffPage />);
    expect(screen.getByRole("heading", { name: "Manage your passkeys" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Open account security" })).toHaveAttribute(
      "href",
      "/account/security",
    );
  });

  it("keeps error details private and invokes only the reviewed reset action", () => {
    const reset = vi.fn<() => void>();
    render(<AuthErrorBoundary error={new Error("private diagnostic")} reset={reset} />);

    expect(screen.getByRole("alert")).not.toHaveTextContent("private diagnostic");
    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(reset).toHaveBeenCalledTimes(1);
    expect(screen.getByRole("link", { name: "Return to sign-in" })).toHaveAttribute(
      "href",
      "/login",
    );
  });
});

describe("auth action feedback", () => {
  it("announces success and reserves stable space while idle", () => {
    const success: AuthActionView = {
      status: "success",
      problem: "none",
      fieldErrors: {},
    };
    const idle: AuthActionView = {
      status: "idle",
      problem: "none",
      fieldErrors: {},
    };
    const { rerender } = render(
      <AuthActionFeedback successMessage="Secure step completed." view={success} />,
    );
    expect(screen.getByText("Secure step completed.")).toHaveAttribute("aria-live", "polite");

    rerender(<AuthActionFeedback successMessage="Unused" view={idle} />);
    expect(screen.queryByText("Secure step completed.")).not.toBeInTheDocument();
    expect(document.querySelector('[aria-hidden="true"]')).toBeInTheDocument();
  });

  it("links reviewed field errors and focuses the first invalid control", async () => {
    const validation: AuthActionView = {
      status: "error",
      problem: "validation",
      fieldErrors: {
        email: "Enter an email address in the format name@example.com.",
        password: "Use at least 12 characters.",
      },
    };
    render(
      <>
        <label htmlFor="email">Email</label>
        <input id="email" />
        <AuthActionFeedback successMessage="Unused" view={validation} />
      </>,
    );

    await waitFor(() => {
      expect(screen.getByLabelText("Email")).toHaveFocus();
    });
    expect(
      screen.getByRole("link", {
        name: "Enter an email address in the format name@example.com.",
      }),
    ).toHaveAttribute("href", "#email");
    expect(screen.getByRole("link", { name: "Use at least 12 characters." })).toHaveAttribute(
      "href",
      "#password",
    );
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });

  it("focuses a generic alert when there is no safe field target", async () => {
    const unavailable: AuthActionView = {
      status: "error",
      problem: "unavailable",
      fieldErrors: {},
    };
    render(<AuthActionFeedback successMessage="Unused" view={unavailable} />);

    const alert = screen.getByRole("alert");
    await waitFor(() => {
      expect(alert).toHaveFocus();
    });
    expect(alert).toHaveTextContent(
      "Account access is temporarily unavailable. Your details weren’t changed.",
    );
  });

  it("does not move focus while the action remains pending", () => {
    const challenge: AuthActionView = {
      status: "challenge",
      problem: "challenge-required",
      fieldErrors: {},
    };
    render(<AuthActionFeedback pending successMessage="Unused" view={challenge} />);
    expect(screen.getByRole("alert")).not.toHaveFocus();
  });

  it("selects both pending-button appearances", () => {
    render(
      <>
        <AuthPendingButton pendingLabel="Saving…">Save</AuthPendingButton>
        <AuthPendingButton appearance="secondary" pendingLabel="Checking…">
          Check
        </AuthPendingButton>
      </>,
    );

    expect(screen.getByRole("button", { name: "Save" })).toHaveAttribute("type", "submit");
    expect(screen.getByRole("button", { name: "Check" })).toHaveAttribute("type", "submit");
  });
});

describe("offline and navigation hooks", () => {
  it("tracks browser connectivity and blocks only offline submissions", () => {
    setOnline(true);
    const { rerender } = render(<OfflineHarness result={undefined} />);
    expect(screen.getByText("none")).toBeInTheDocument();

    act(() => {
      window.dispatchEvent(new Event("offline"));
    });
    expect(screen.getByText("offline")).toBeInTheDocument();

    rerender(<OfflineHarness result={{ state: "success", data: { completed: true } }} />);
    expect(screen.getByText("none")).toBeInTheDocument();

    act(() => {
      window.dispatchEvent(new Event("online"));
    });
    expect(screen.getByText("none")).toBeInTheDocument();

    setOnline(false);
    const form = screen.getByRole("form", { name: "Offline test form" });
    const offlineSubmit = new Event("submit", { bubbles: true, cancelable: true });
    fireEvent(form, offlineSubmit);
    expect(offlineSubmit.defaultPrevented).toBe(true);
    expect(screen.getByText("offline")).toBeInTheDocument();

    setOnline(true);
    const onlineSubmit = new Event("submit", { bubbles: true, cancelable: true });
    fireEvent(form, onlineSubmit);
    expect(onlineSubmit.defaultPrevented).toBe(false);
    expect(screen.getByText("none")).toBeInTheDocument();
  });

  it("replaces only a validated internal navigation destination", async () => {
    const replace = vi.fn<(path: string) => void>();
    vi.stubGlobal("location", { replace });
    const result = {
      state: "success",
      data: {
        navigation: { kind: "internal", path: "/account?from=auth" },
      },
    };
    const { rerender } = render(<NavigationHarness result={result} />);

    await waitFor(() => {
      expect(replace).toHaveBeenCalledWith("/account?from=auth");
    });
    expect(screen.getByText("/account?from=auth")).toBeInTheDocument();

    rerender(<NavigationHarness result={{ state: "success", data: {} }} />);
    expect(screen.getByText("No destination")).toBeInTheDocument();
    expect(replace).toHaveBeenCalledTimes(1);
  });
});
