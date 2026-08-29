import { fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import { homePageErrorContent } from "@/content/home";

import { HomeErrorRecovery } from "./HomeErrorRecovery";

const recoveryModule = "@/components/marketing/home/HomeErrorRecovery";

afterEach(() => {
  vi.doUnmock(recoveryModule);
  vi.resetModules();
});

describe("Home route recovery", () => {
  it("uses the real W03 recovery copy and reset contract", () => {
    const reset = vi.fn<() => void>();

    render(<HomeErrorRecovery reset={reset} />);

    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(
      homePageErrorContent.heading,
    );
    expect(screen.getByRole("alert")).toHaveTextContent(homePageErrorContent.body);
    fireEvent.click(screen.getByRole("button", { name: homePageErrorContent.retryLabel }));
    expect(reset).toHaveBeenCalledOnce();
    expect(screen.getByRole("link", { name: "Support" })).toHaveAttribute("href", "/support");
  });

  it("loads the canonical recovery view only after the error boundary renders", async () => {
    const { default: HomeError } = await import("@/app/(marketing)/(home)/error");
    const reset = vi.fn<() => void>();

    render(<HomeError error={new Error("bounded test failure")} reset={reset} />);

    expect(
      screen.getByRole("heading", { level: 1, name: "Preparing recovery options…" }),
    ).toBeVisible();
    fireEvent.click(await screen.findByRole("button", { name: homePageErrorContent.retryLabel }));
    expect(reset).toHaveBeenCalledOnce();
  });

  it("falls back to a bounded reload state when recovery code cannot load", async () => {
    vi.doMock(recoveryModule, () => Promise.reject(new Error("synthetic import failure")));
    const { default: HomeError } = await import("@/app/(marketing)/(home)/error");

    render(<HomeError error={new Error("bounded test failure")} reset={vi.fn<() => void>()} />);

    expect(
      await screen.findByRole("heading", {
        level: 1,
        name: "Recovery options could not load",
      }),
    ).toBeVisible();
    expect(screen.getByRole("alert")).toHaveTextContent("Reload the Home page to try again.");
    expect(screen.getByRole("button", { name: "Reload Home" })).toBeVisible();
    expect(document.querySelector("main#main-content")).not.toHaveAttribute("aria-busy");
  });
});
