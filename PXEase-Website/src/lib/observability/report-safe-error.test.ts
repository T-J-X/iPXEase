import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

// cspell:words unstub

const mocks = vi.hoisted(() => ({
  captureException: vi.fn<(error: unknown, context?: unknown) => string>(),
}));

vi.mock("@sentry/nextjs", () => ({ captureException: mocks.captureException }));

import { reportSafeError } from "./report-safe-error";

describe("safe error reporting", () => {
  beforeEach(() => mocks.captureException.mockReset());
  afterEach(() => vi.unstubAllGlobals());

  it("never forwards the raw exception", () => {
    const raw = new Error("Bearer private-token customer@example.com");
    const report = reportSafeError(raw, {
      code: "support_submission_failed",
      component: "support",
      routeClass: "support-sensitive",
    });

    expect(report.reference).toMatch(/^[A-Za-z0-9_-]{6,64}$/);
    expect(mocks.captureException).toHaveBeenCalledOnce();
    const serialized = JSON.stringify(mocks.captureException.mock.calls[0]);
    expect(serialized).not.toContain("private-token");
    expect(serialized).not.toContain("customer@example.com");
    expect(mocks.captureException.mock.calls[0]?.[0]).not.toBe(raw);
    expect(mocks.captureException.mock.calls[0]?.[0]).toMatchObject({
      name: "IPXEaseSafeError",
      message: "IPXEase safe failure: support_submission_failed",
    });
    expect(mocks.captureException.mock.calls[0]?.[1]).toMatchObject({
      tags: {
        "ipxease.component": "support",
        "ipxease.error_code": "support_submission_failed",
        "ipxease.route_class": "support-sensitive",
      },
    });
  });

  it("does not compound the failure when a random ID source is unavailable", () => {
    vi.stubGlobal("crypto", undefined);
    expect(
      reportSafeError(new Error("original failure"), {
        code: "internal_failure",
        component: "ui",
      }).reference,
    ).toBe("report_unavailable");
  });
});
