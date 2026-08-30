import { describe, expect, it } from "vitest";

import {
  createRequestId,
  isRequestId,
  parseRequestId,
  requestIdResponseHeaders,
  resolveRequestId,
  toPublicErrorReference,
} from "./request-id";

const UUID = "018f47a2-9b5d-7cc1-8b6a-4b3c2d1e0f99";

describe("request IDs", () => {
  it("returns W05's branded type only after UUID validation", () => {
    expect(parseRequestId(UUID)).toBe(UUID);
    expect(isRequestId(UUID)).toBe(true);
    expect(parseRequestId("customer@example.com")).toBeUndefined();
  });

  it("generates a validated UUID", () => {
    expect(createRequestId(() => UUID)).toBe(UUID);
    expect(() => createRequestId(() => "not-opaque")).toThrow(/invalid UUID/);
  });

  it("accepts only an explicitly trusted valid upstream value", () => {
    expect(resolveRequestId({ trustedUpstreamValue: UUID }).source).toBe("trusted-upstream");
    expect(
      resolveRequestId({
        trustedUpstreamValue: "attacker-selected-value",
        randomUUID: () => UUID,
      }),
    ).toEqual({ requestId: UUID, source: "generated" });
  });

  it("composes response policy without giving up request ID authority", () => {
    const requestId = createRequestId(() => UUID);
    const headers = requestIdResponseHeaders(requestId, {
      "cache-control": "no-store, max-age=0",
      "x-request-id": "attacker-selected-value",
    });

    expect(headers.get("cache-control")).toBe("no-store, max-age=0");
    expect(headers.get("x-request-id")).toBe(UUID);
  });

  it("allows only compact opaque public references", () => {
    expect(toPublicErrorReference("abc_123-XYZ")).toBe("abc_123-XYZ");
    expect(toPublicErrorReference("token=secret value")).toBeUndefined();
  });
});
