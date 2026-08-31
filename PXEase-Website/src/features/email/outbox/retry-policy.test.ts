import { describe, expect, it } from "vitest";

import {
  EMAIL_MAX_DELIVERY_ATTEMPTS,
  EMAIL_RETRY_MAX_DELAY_MS,
  canRetryEmail,
  emailRetryDelayMs,
  isRetryableProviderFailure,
} from "./retry-policy";

describe("email retry policy", () => {
  it("uses bounded exponential backoff with deterministic jitter", () => {
    expect(emailRetryDelayMs(1, 0)).toBe(24_000);
    expect(emailRetryDelayMs(1, 0.5)).toBe(30_000);
    expect(emailRetryDelayMs(2, 1)).toBe(72_000);
    expect(emailRetryDelayMs(99, 1)).toBe(Math.round(EMAIL_RETRY_MAX_DELAY_MS * 1.2));
  });

  it.each([
    [0, 0.5, /positive integer/u],
    [1.5, 0.5, /positive integer/u],
    [1, Number.NaN, /between zero and one/u],
    [1, -0.01, /between zero and one/u],
    [1, 1.01, /between zero and one/u],
  ] satisfies readonly (readonly [number, number, RegExp])[])(
    "rejects invalid retry input before calculating a delay: %s/%s",
    (attempt, jitter, expectedError) => {
      expect(() => emailRetryDelayMs(attempt, jitter)).toThrow(expectedError);
    },
  );

  it("stops after the bounded attempt count", () => {
    expect(canRetryEmail(EMAIL_MAX_DELIVERY_ATTEMPTS - 1)).toBe(true);
    expect(canRetryEmail(EMAIL_MAX_DELIVERY_ATTEMPTS)).toBe(false);
  });

  it.each([
    ["application_error", null],
    ["rate_limit_exceeded", 429],
    ["provider_error", 503],
    ["provider_error", 408],
  ])("retries a transient provider failure: %s/%s", (code, status) => {
    expect(isRetryableProviderFailure(code, status)).toBe(true);
  });

  it.each([
    ["invalid_api_key", 401],
    ["validation_error", 422],
    ["monthly_quota_exceeded", 429 - 1],
  ])("does not loop on a permanent or operator failure: %s/%s", (code, status) => {
    expect(isRetryableProviderFailure(code, status)).toBe(false);
  });
});
