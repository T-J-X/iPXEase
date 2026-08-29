import { describe, expect, it } from "vitest";

import {
  REDACTION_MARKER,
  redactText,
  scrubUnknown,
  stripUrlDetails,
} from "./redaction";

const jwtShapedSample = [
  "eyJhbGciOiJIUzI1NiJ9",
  "eyJzdWIiOiIxMjM0NTY3ODkwIn0",
  "signature123456",
].join(".");

describe("telemetry redaction", () => {
  it.each([
    "Bearer abc.def-ghi_123",
    "sk_live_1234567890abcdef",
    jwtShapedSample,
    "4111 1111 1111 1111",
    "operator@example.com",
  ])("removes a sensitive string corpus", (sample) => {
    const output = redactText(`failure ${sample}`);
    expect(output).toContain(REDACTION_MARKER);
    expect(output).not.toContain(sample);
  });

  it("neutralizes log injection and bounds output", () => {
    const output = redactText(`first\nsecond\r${"x".repeat(500)}`);
    expect(output).not.toMatch(/[\r\n]/);
    expect(output.length).toBeLessThan(300);
  });

  it("deny-lists sensitive fields before recursively scrubbing", () => {
    const output = scrubUnknown(
      {
        status: "failed",
        authorization: "Bearer do-not-copy",
        nested: { email: "person@example.com", count: 2, arbitrary: "drop me" },
      },
      { allowlist: new Set(["status", "nested", "count"]) },
    );
    expect(output).toEqual({
      status: "failed",
      authorization: REDACTION_MARKER,
      nested: { email: REDACTION_MARKER, count: 2 },
    });
  });

  it("removes query strings and fragments from URLs", () => {
    expect(
      stripUrlDetails("https://example.test/account?token=secret#section"),
    ).toBe("/account");
  });
});
