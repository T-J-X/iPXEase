import { describe, expect, it } from "vitest";

import { w13ActionResults } from "../__fixtures__/w13-action-results";
import { authProblemCopy, normaliseAuthActionResult } from "../auth-action-view";

describe("normaliseAuthActionResult", () => {
  it("starts idle for an absent action response", () => {
    expect(normaliseAuthActionResult(undefined)).toEqual({
      status: "idle",
      problem: "none",
      fieldErrors: {},
    });
  });

  it("accepts the closed W07/W13 success state", () => {
    expect(normaliseAuthActionResult(w13ActionResults.success)).toEqual({
      status: "success",
      problem: "none",
      fieldErrors: {},
    });
  });

  it("maps only allowlisted field issue codes", () => {
    expect(normaliseAuthActionResult(w13ActionResults.validation)).toEqual({
      status: "error",
      problem: "validation",
      fieldErrors: {
        email: "Enter an email address in the format name@example.com.",
        password: "Use at least 12 characters.",
      },
    });
  });

  it("discards producer details, vendor messages, tokens, and unknown fields", () => {
    const view = normaliseAuthActionResult(w13ActionResults.authenticationFailure);
    const renderedContract = JSON.stringify(view);

    expect(view.problem).toBe("authentication");
    expect(renderedContract).not.toContain("No user exists");
    expect(renderedContract).not.toContain("synthetic-token");
    expect(renderedContract).not.toContain("producer detail");
  });

  it("rounds and bounds retry guidance from the safe problem", () => {
    const view = normaliseAuthActionResult(w13ActionResults.rateLimited);

    expect(view.retryAfterSeconds).toBe(32);
    expect(authProblemCopy(view)).toBe("Too many attempts. Try again in 32 seconds.");
  });

  it("keeps en-GB grouping and fallback retry copy stable", () => {
    expect(
      authProblemCopy({
        status: "error",
        problem: "rate-limited",
        fieldErrors: {},
        retryAfterSeconds: 1_000,
      }),
    ).toBe("Too many attempts. Try again in 1,000 seconds.");
    expect(authProblemCopy({ status: "error", problem: "rate-limited", fieldErrors: {} })).toBe(
      "Too many attempts. Wait a moment, then try again.",
    );
  });

  it("fails closed for malformed or unknown responses", () => {
    const view = normaliseAuthActionResult({
      state: "vendor_specific_failure",
      message: "unsafe display message",
    });

    expect(view.problem).toBe("unknown");
    expect(authProblemCopy(view)).not.toContain("unsafe display message");
  });

  it("distinguishes fresh proof from an expired session", () => {
    const view = normaliseAuthActionResult({
      state: "fresh_auth_required",
      problem: { code: "fresh_auth_required" },
    });

    expect(view.problem).toBe("fresh-auth");
    expect(authProblemCopy(view)).toBe(
      "Confirm your sign-in again before changing account security.",
    );
  });
});
