// @vitest-environment node
// cspell:words IPXEASE nosniff
// oxlint-disable vitest/require-mock-type-parameters -- The hoisted route double is exercised through the typed module boundary.
// oxlint-disable no-await-in-loop -- Sequential requests verify that every malformed body independently avoids key retrieval.

import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";

const revealMock = vi.hoisted(() => vi.fn());

vi.mock("server-only", () => ({}));
vi.mock("../server/licensing-runtime", () => ({
  getPrincipalLicensingApplication: () => ({
    revealLicenceKey: revealMock,
  }),
}));

import { getSensitiveResponsePolicy } from "@/lib/security/cache-policy";
import { mapSecurityFailure } from "@/lib/security/safe-problem";

import { TEST_ONLY_RAW_LICENCE_KEY } from "../__fixtures__/keygen";
import {
  IPXEASE_MUTATION_HEADER,
  IPXEASE_MUTATION_HEADER_VALUE,
  LICENCE_REVEAL_ROUTE,
} from "../public/reveal-licence-key-http-contract";
import { handleLicenceRevealRequest } from "../server/licence-reveal-route";
import { installLicensingHttpRuntime } from "../server/licensing-http-runtime";

const REQUEST_ID = "request_reveal_route_000001";

beforeAll(() => {
  installLicensingHttpRuntime({
    trustedOrigins: ["https://app.ipxease.test"],
    allowHttpLocalhost: false,
    getRequestId: async () => REQUEST_ID,
  });
});

beforeEach(() => {
  revealMock.mockReset();
  revealMock.mockResolvedValue({
    state: "revealed",
    requestId: REQUEST_ID,
    licenceId: "licence_local_0001",
    key: TEST_ONLY_RAW_LICENCE_KEY,
    revealedAt: "2026-08-29T12:00:00.000Z",
    displayUntil: "2026-08-29T12:01:00.000Z",
    responsePolicy: getSensitiveResponsePolicy("licence_secret"),
  });
});

function revealRequest(
  overrides: Readonly<{
    body?: string;
    origin?: string;
    mutationHeader?: string | null;
    contentType?: string;
    fetchSite?: string | null;
  }> = {},
): Request {
  const headers = new Headers({
    "Content-Type": overrides.contentType ?? "application/json",
    Origin: overrides.origin ?? "https://app.ipxease.test",
  });
  if (overrides.mutationHeader !== null) {
    headers.set(IPXEASE_MUTATION_HEADER, overrides.mutationHeader ?? IPXEASE_MUTATION_HEADER_VALUE);
  }
  if (overrides.fetchSite !== null) {
    headers.set("Sec-Fetch-Site", overrides.fetchSite ?? "same-origin");
  }
  return new Request(`https://app.ipxease.test${LICENCE_REVEAL_ROUTE}`, {
    method: "POST",
    headers,
    body: overrides.body ?? "{}",
  });
}

describe("dedicated licence reveal route", () => {
  it("returns the ephemeral key under the full private no-store policy", async () => {
    const response = await handleLicenceRevealRequest(revealRequest());
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      state: "revealed",
      key: TEST_ONLY_RAW_LICENCE_KEY,
      displayUntil: "2026-08-29T12:01:00.000Z",
    });
    expect(response.headers.get("cache-control")).toContain("private, no-store");
    expect(response.headers.get("cdn-cache-control")).toBe("no-store");
    expect(response.headers.get("access-control-allow-origin")).toBeNull();
    expect(response.headers.get("x-content-type-options")).toBe("nosniff");
  });

  it.each([
    ["missing custom header", { mutationHeader: null }],
    ["wrong custom header", { mutationHeader: "wrong" }],
    ["cross-site fetch", { fetchSite: "cross-site" }],
    ["cross-origin request", { origin: "https://attacker.invalid" }],
    ["non-JSON content", { contentType: "text/plain" }],
  ] as const)("rejects %s before calling the reveal service", async (_label, overrides) => {
    const response = await handleLicenceRevealRequest(revealRequest(overrides));
    expect(response.status).toBeGreaterThanOrEqual(400);
    expect(revealMock).not.toHaveBeenCalled();
    expect(response.headers.get("cache-control")).toContain("no-store");
  });

  it("requires an exact empty JSON object", async () => {
    for (const body of ["", "null", "[]", '{"principal":"user_1"}']) {
      revealMock.mockClear();
      const response = await handleLicenceRevealRequest(revealRequest({ body }));
      expect(response.status).toBeGreaterThanOrEqual(400);
      expect(revealMock).not.toHaveBeenCalled();
    }
  });

  it("preserves typed step-up interruptions without secret data", async () => {
    revealMock.mockResolvedValueOnce({
      state: "mfa_required",
      requestId: REQUEST_ID,
      problem: mapSecurityFailure("mfa_required", REQUEST_ID),
    });
    const response = await handleLicenceRevealRequest(revealRequest());
    expect(response.status).toBe(401);
    const body = await response.text();
    expect(JSON.parse(body)).toMatchObject({
      state: "mfa_required",
      problem: { code: "mfa_required" },
    });
    expect(body).not.toContain(TEST_ONLY_RAW_LICENCE_KEY);
  });

  it("rejects a declared oversized request without reading the service", async () => {
    const request = revealRequest();
    request.headers.set("Content-Length", "1025");
    const response = await handleLicenceRevealRequest(request);
    expect(response.status).toBeGreaterThanOrEqual(400);
    expect(revealMock).not.toHaveBeenCalled();
  });
});
