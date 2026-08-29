/* oxlint-disable typescript/no-unsafe-type-assertion -- the Better Auth runtime double implements only the handler boundary */
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import { IPXEASE_MUTATION_HEADER, IPXEASE_MUTATION_HEADER_VALUE } from "@/lib/security/origin";

import {
  createApplicationCoverageHarness,
  coveragePrincipal,
} from "../__fixtures__/application-coverage-harness";
import { createBetterAuthHttpRuntime } from "../server/better-auth-http-runtime";
import type { AllowedAuthEndpoint } from "../server/route-policy";

vi.mock("server-only", () => ({}));

const ENROL_ENDPOINT: AllowedAuthEndpoint = {
  method: "POST",
  path: "/passkey/verify-registration",
  purpose: "passkey_enrolment",
};
const AUTH_ENDPOINT: AllowedAuthEndpoint = {
  method: "GET",
  path: "/passkey/generate-authenticate-options",
  purpose: "passkey_authentication",
};

function request(
  method: "GET" | "POST" = "POST",
  url = "https://auth.test.invalid/api/auth/passkey",
) {
  return new Request(url, {
    method,
    headers: {
      origin: "https://auth.test.invalid",
      "sec-fetch-site": "same-origin",
      [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
      ...(method === "POST" ? { "content-type": "application/json" } : {}),
    },
    ...(method === "POST" ? { body: "{}" } : {}),
  });
}

function runtime(options: Parameters<typeof createApplicationCoverageHarness>[0] = {}) {
  const state = createApplicationCoverageHarness(options);
  state.ceremonyCookies.set("passkey_enrolment", "passkey_grant");
  const auth = {
    handler: vi.fn<(request: Request) => Promise<Response>>(
      async () => new Response("handled", { status: 201 }),
    ),
  };
  return {
    state,
    auth,
    runtime: createBetterAuthHttpRuntime({
      auth: auth as never,
      dependencies: state.dependencies,
      environment: {
        deployment: "test",
        baseURL: "https://auth.test.invalid",
        origin: "https://auth.test.invalid",
        rpID: "auth.test.invalid",
        trustedOrigins: ["https://auth.test.invalid"],
        secret: "s".repeat(64),
      },
    }),
  };
}

describe("complete Better Auth HTTP authorization", () => {
  test("authorizes an enrolled, fresh principal and forwards only after the grant check", async () => {
    const state = runtime();
    assert.deepEqual(await state.runtime.authorize(request(), ENROL_ENDPOINT), {
      allowed: true,
    });
    const response = await state.runtime.handle(request());
    assert.equal(response.status, 201);
    assert.equal(state.auth.handler.mock.calls.length, 1);
  });

  test("fails closed on transport, limiter and cross-host read faults", async () => {
    const unavailable = await runtime({
      transportFailure: true,
    }).runtime.authorize(request(), ENROL_ENDPOINT);
    assert.equal(unavailable.allowed, false);
    if (!unavailable.allowed) assert.equal(unavailable.result.state, "error");

    const limiter = await runtime({ rateLimitFailure: true }).runtime.authorize(
      request(),
      ENROL_ENDPOINT,
    );
    assert.equal(limiter.allowed, false);
    if (!limiter.allowed) assert.equal(limiter.result.state, "error");

    const throttled = await runtime({
      rateLimitAllowed: false,
    }).runtime.authorize(request(), ENROL_ENDPOINT);
    assert.equal(throttled.allowed, false);
    if (!throttled.allowed) assert.equal(throttled.result.state, "rate_limited");

    const crossHost = await runtime().runtime.authorize(
      request("GET", "https://attacker.invalid/api/auth/passkey"),
      AUTH_ENDPOINT,
    );
    assert.equal(crossHost.allowed, false);
  });

  test("requires a verified, internally consistent principal and live grant", async () => {
    const cases = [
      [{ state: "expired" as const }, "session_expired"],
      [{ state: "anonymous" as const }, "authentication_required"],
      [
        {
          state: "authenticated" as const,
          principal: coveragePrincipal({ emailVerified: false }),
        },
        "authentication_required",
      ],
      [
        {
          state: "authenticated" as const,
          principal: coveragePrincipal({
            activeOrganisationId: "org_1",
            role: null,
          }),
        },
        "error",
      ],
    ] as const;
    const outcomes = await Promise.all(
      cases.map(async ([principalResolution]) =>
        runtime({ principalResolution }).runtime.authorize(request(), ENROL_ENDPOINT),
      ),
    );
    assert.deepEqual(
      outcomes.map((outcome) => (outcome.allowed ? "allowed" : outcome.result.state)),
      cases.map(([, expected]) => expected),
    );

    const missing = runtime();
    missing.state.ceremonyCookies.delete("passkey_enrolment");
    const missingResult = await missing.runtime.authorize(request(), ENROL_ENDPOINT);
    assert.equal(missingResult.allowed, false);
    if (!missingResult.allowed) assert.equal(missingResult.result.state, "session_expired");

    const invalid = runtime();
    invalid.state.transaction.passkeyGrants.verify = async () => false;
    const invalidResult = await invalid.runtime.authorize(request(), ENROL_ENDPOINT);
    assert.equal(invalidResult.allowed, false);
    if (!invalidResult.allowed) assert.equal(invalidResult.result.state, "session_expired");
  });

  test("shortens passkey enrolment freshness under elevated risk", async () => {
    const stale = coveragePrincipal({
      assurance: {
        primaryAuthenticatedAt: Date.parse("2026-08-29T11:00:00.000Z"),
        mfaAuthenticatedAt: Date.parse("2026-08-29T11:00:00.000Z"),
        mfaEnrolled: true,
        risk: "elevated",
      },
    });
    const result = await runtime({
      principalResolution: { state: "authenticated", principal: stale },
    }).runtime.authorize(request(), ENROL_ENDPOINT);
    assert.equal(result.allowed, false);
    if (!result.allowed) assert.equal(result.result.state, "fresh_auth_required");
  });
});
