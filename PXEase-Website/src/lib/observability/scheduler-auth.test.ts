import { describe, expect, it } from "vitest";

import {
  createSchedulerSignature,
  verifySchedulerRequest,
} from "./scheduler-auth";

const SECRET = "0123456789abcdef0123456789abcdef";
const NONCE = "scheduler_nonce_1234567890";
const TIMESTAMP = 1_787_997_600;

function signedHeaders(
  overrides: Partial<{
    nonce: string;
    signature: string;
    timestamp: string;
  }> = {},
) {
  const signature = createSchedulerSignature({
    body: "",
    method: "POST",
    nonce: NONCE,
    path: "/api/internal/jobs/drain",
    secret: SECRET,
    timestamp: TIMESTAMP,
  });
  return {
    nonce: NONCE,
    signature,
    timestamp: String(TIMESTAMP),
    ...overrides,
  };
}

describe("scheduler authentication", () => {
  it("accepts a current correctly signed request", () => {
    expect(
      verifySchedulerRequest({
        body: "",
        headers: signedHeaders(),
        method: "POST",
        now: TIMESTAMP,
        path: "/api/internal/jobs/drain",
        secret: SECRET,
      }),
    ).toMatchObject({ authorized: true, timestamp: TIMESTAMP });
  });

  it.each([
    { label: "stale", now: TIMESTAMP + 301, headers: signedHeaders() },
    {
      label: "tampered",
      now: TIMESTAMP,
      headers: signedHeaders({ signature: `v1=${"0".repeat(64)}` }),
    },
    {
      label: "bad nonce",
      now: TIMESTAMP,
      headers: signedHeaders({ nonce: "short" }),
    },
  ])("rejects a $label request", ({ headers, now }) => {
    expect(
      verifySchedulerRequest({
        body: "",
        headers,
        method: "POST",
        now,
        path: "/api/internal/jobs/drain",
        secret: SECRET,
      }).authorized,
    ).toBe(false);
  });

  it("rejects bodies and weak secrets", () => {
    expect(
      verifySchedulerRequest({
        body: "{}",
        headers: signedHeaders(),
        method: "POST",
        now: TIMESTAMP,
        path: "/api/internal/jobs/drain",
        secret: "weak",
      }),
    ).toEqual({ authorized: false, reason: "misconfigured" });

    expect(
      verifySchedulerRequest({
        body: "{}",
        headers: signedHeaders(),
        method: "POST",
        now: TIMESTAMP,
        path: "/api/internal/jobs/drain",
        secret: SECRET,
      }),
    ).toEqual({ authorized: false, reason: "invalid-input" });
  });
});
