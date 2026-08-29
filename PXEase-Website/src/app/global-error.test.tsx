// @vitest-environment jsdom

import { fireEvent, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  captureException: vi.fn<(error: unknown, context?: unknown) => string>(),
}));

vi.mock("@sentry/nextjs", () => ({ captureException: mocks.captureException }));

import GlobalError from "./global-error";

describe("global error boundary", () => {
  beforeEach(() => mocks.captureException.mockReset());

  it("uses the Next.js reset contract for recovery", () => {
    const reset = vi.fn<() => void>();

    render(<GlobalError error={new Error("private failure")} reset={reset} />, {
      // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- React supports a Document root for Next's reserved HTML boundary.
      container: document as unknown as HTMLElement,
    });

    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(reset).toHaveBeenCalledOnce();
  });
});
