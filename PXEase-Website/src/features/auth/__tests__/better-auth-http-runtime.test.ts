/* oxlint-disable typescript/no-unsafe-type-assertion -- deliberately branded, synthetic request-boundary fixtures */
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import { IPXEASE_MUTATION_HEADER, IPXEASE_MUTATION_HEADER_VALUE } from "@/lib/security/origin";

import { createBetterAuthHttpRuntime } from "../server/better-auth-http-runtime";
import type { AuthRuntimeDependencies } from "../server/ports";
import type { AllowedAuthEndpoint } from "../server/route-policy";

vi.mock("server-only", () => ({}));

const REQUEST_ID = "01234567-89ab-4def-8abc-0123456789ab";
const NETWORK = "h1_network_abcdefghijklmnopqrstuvwxyz" as never;
const CREDENTIAL = "h1_credential_abcdefghijklmnopqrstuvw" as never;

const AUTHENTICATE_ENDPOINT: AllowedAuthEndpoint = {
  method: "POST",
  path: "/passkey/verify-authentication",
  purpose: "passkey_authentication",
};

function runtimeHarness() {
  const rateLimitKeys: string[] = [];
  const dependencies = {
    transport: {
      async read(request: Request) {
        return {
          requestId: REQUEST_ID,
          method: request.method,
          headers: request.headers,
          csrf: { mechanism: "better_auth", verified: false },
          now: new Date("2026-08-29T12:00:00.000Z"),
          networkSubject: NETWORK,
          trustedNetworkAddress: "203.0.113.10" as never,
          credentialSubject: CREDENTIAL,
        };
      },
    },
    rateLimits: {
      async consume(requests: readonly { key: string; max: number }[]) {
        rateLimitKeys.push(...requests.map((request) => request.key));
        return requests.map((request) => ({
          key: request.key,
          allowed: true,
          remaining: request.max - 1,
          retryAfterSeconds: null,
        }));
      },
    },
  } as unknown as AuthRuntimeDependencies;
  const runtime = createBetterAuthHttpRuntime({
    auth: { handler: async () => new Response(null, { status: 204 }) } as never,
    dependencies,
    environment: {
      deployment: "test",
      baseURL: "https://auth.test.invalid",
      origin: "https://auth.test.invalid",
      rpID: "auth.test.invalid",
      trustedOrigins: ["https://auth.test.invalid"],
      secret: "s".repeat(64),
    },
  });
  return { runtime, rateLimitKeys };
}

function postRequest(overrides: Readonly<Record<string, string>> = {}): Request {
  return new Request("https://auth.test.invalid/api/auth/passkey/verify-authentication", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      origin: "https://auth.test.invalid",
      "sec-fetch-site": "same-origin",
      [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
      ...overrides,
    },
    body: "{}",
  });
}

describe("Better Auth passkey HTTP guard", () => {
  test("requires W07 custom-header CSRF, exact Origin and same-origin Fetch Metadata", async () => {
    const state = runtimeHarness();
    assert.deepEqual(await state.runtime.authorize(postRequest(), AUTHENTICATE_ENDPOINT), {
      allowed: true,
    });
    assert.equal(
      state.rateLimitKeys.some((key) => key.includes(":auth.passkey.authenticate:global:all")),
      true,
    );

    await Promise.all(
      [
        new Request("https://auth.test.invalid/api/auth/passkey/verify-authentication", {
          method: "POST",
          headers: {
            "content-type": "application/json",
            "sec-fetch-site": "same-origin",
            [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
          },
          body: "{}",
        }),
        postRequest({ [IPXEASE_MUTATION_HEADER]: "wrong" }),
        postRequest({ origin: "https://attacker.invalid" }),
        postRequest({ "sec-fetch-site": "cross-site" }),
        postRequest({ "content-type": "text/plain" }),
      ].map(async (request) => {
        const result = await state.runtime.authorize(request, AUTHENTICATE_ENDPOINT);
        assert.equal(result.allowed, false);
        if (!result.allowed) assert.equal(result.result.state, "access_denied");
      }),
    );
  });

  test("requires same-origin fetch metadata and the facade header on challenge reads", async () => {
    const endpoint: AllowedAuthEndpoint = {
      method: "GET",
      path: "/passkey/generate-authenticate-options",
      purpose: "passkey_authentication",
    };
    const state = runtimeHarness();
    const accepted = new Request(
      "https://auth.test.invalid/api/auth/passkey/generate-authenticate-options",
      {
        headers: {
          "sec-fetch-site": "same-origin",
          [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
        },
      },
    );
    assert.equal((await state.runtime.authorize(accepted, endpoint)).allowed, true);

    const missingMetadata = new Request(accepted.url, {
      headers: { [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE },
    });
    assert.equal((await state.runtime.authorize(missingMetadata, endpoint)).allowed, false);
  });
});
