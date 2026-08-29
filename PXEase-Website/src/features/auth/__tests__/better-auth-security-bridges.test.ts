/* oxlint-disable typescript/no-unsafe-type-assertion -- deliberately branded, synthetic ceremony fixtures */
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import { IPXEASE_MUTATION_HEADER, IPXEASE_MUTATION_HEADER_VALUE } from "@/lib/security/origin";

import {
  createBetterAuthPasskeySecurityBridge,
  createBetterAuthSessionSecurityBridge,
} from "../server/better-auth-security-bridges";
import type { AuthRuntimeDependencies } from "../server/ports";

vi.mock("server-only", () => ({}));

const NOW = new Date("2026-08-29T12:00:00.000Z");
const REQUEST_ID = "01234567-89ab-4def-8abc-0123456789ab";
const NETWORK = "h1_network_abcdefghijklmnopqrstuvwxyz" as never;
const CREDENTIAL = "h1_credential_abcdefghijklmnopqrstuvw" as never;
const ENVIRONMENT = {
  deployment: "test" as const,
  baseURL: "https://auth.test.invalid",
  origin: "https://auth.test.invalid",
  rpID: "auth.test.invalid",
  trustedOrigins: ["https://auth.test.invalid"],
  secret: "s".repeat(64),
};

function passkeyRequest(): Request {
  return new Request("https://auth.test.invalid/api/auth/passkey/verify-registration", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      origin: "https://auth.test.invalid",
      "sec-fetch-site": "same-origin",
      [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
    },
    body: "{}",
  });
}

function authenticatedPrincipal(sessionId = "session_existing") {
  return {
    userId: "user_1",
    sessionId,
    email: "person@example.com",
    emailVerified: true,
    displayName: "Person",
    activeOrganisationId: null,
    role: null,
    assurance: {
      primaryAuthenticatedAt: NOW.getTime(),
      mfaEnrolled: false,
      risk: "normal" as const,
    },
  };
}

function dependencies(existingSessionId = "session_existing") {
  const events: string[] = [];
  let consumeCalls = 0;
  let ceremonyCleared = false;
  const transaction = {
    passkeyGrants: {
      async consume(input: Readonly<{ userId: string; sessionId: string }>) {
        events.push("grant-consumed");
        consumeCalls += 1;
        return input.userId === "user_1" && input.sessionId === "session_existing";
      },
    },
    assurance: {
      async recordPrimaryAuthentication(input: Readonly<{ method: string; sessionId: string }>) {
        events.push(`assurance:${input.method}:${input.sessionId}`);
      },
    },
  };
  const value = {
    transport: {
      async read(request: Request) {
        return {
          requestId: REQUEST_ID,
          method: request.method,
          headers: request.headers,
          csrf: { mechanism: "same_origin_custom_header", verified: true },
          now: NOW,
          networkSubject: NETWORK,
          trustedNetworkAddress: "203.0.113.10" as never,
          credentialSubject: CREDENTIAL,
        };
      },
    },
    principals: {
      async resolve() {
        return {
          state: "authenticated" as const,
          principal: authenticatedPrincipal(existingSessionId),
        };
      },
    },
    cookies: {
      async readOpaqueCeremonyCookie() {
        return "grant_1";
      },
      async clearCeremonyCookie() {
        events.push("ceremony-cleared");
        ceremonyCleared = true;
      },
    },
    security: {
      ceremonies: {},
      async transaction<Value>(work: (input: typeof transaction) => Promise<Value>) {
        return work(transaction);
      },
    },
    ids: {
      async create() {
        return "audit_event_1";
      },
    },
    audit: {
      async emit() {
        events.push("audit");
      },
    },
  } as unknown as AuthRuntimeDependencies;
  return {
    value,
    transaction,
    events,
    getConsumeCalls: () => consumeCalls,
    wasCeremonyCleared: () => ceremonyCleared,
  };
}

describe("Better Auth passkey security bridges", () => {
  test("consumes the fresh-auth enrolment grant only for a UV-verified matching principal", async () => {
    const state = dependencies();
    const bridge = createBetterAuthPasskeySecurityBridge({
      dependencies: state.value,
      environment: ENVIRONMENT,
    });
    const result = await bridge.authorizeRegistration({
      userId: "user_1",
      name: "Office Touch ID",
      userVerified: true,
      request: passkeyRequest(),
    });
    assert.deepEqual(result, { allowed: true, name: "Office Touch ID" });
    assert.equal(state.getConsumeCalls(), 1);
    assert.equal(state.wasCeremonyCleared(), true);

    const denied = await bridge.authorizeRegistration({
      userId: "user_1",
      name: "Office Touch ID",
      userVerified: false,
      request: passkeyRequest(),
    });
    assert.deepEqual(denied, { allowed: false });
    assert.equal(state.getConsumeCalls(), 1);
  });

  test("rejects tampered names before consuming the one-time grant", async () => {
    const state = dependencies();
    const bridge = createBetterAuthPasskeySecurityBridge({
      dependencies: state.value,
      environment: ENVIRONMENT,
    });
    const result = await bridge.authorizeRegistration({
      userId: "user_1",
      name: "x".repeat(200),
      userVerified: true,
      request: passkeyRequest(),
    });
    assert.deepEqual(result, { allowed: false });
    assert.equal(state.getConsumeCalls(), 0);
  });

  test("accepts an unnamed credential and closes each principal or grant denial", async () => {
    const allowed = dependencies();
    const allowedBridge = createBetterAuthPasskeySecurityBridge({
      dependencies: allowed.value,
      environment: ENVIRONMENT,
    });
    assert.deepEqual(
      await allowedBridge.authorizeRegistration({
        userId: "user_1",
        name: null,
        userVerified: true,
        request: passkeyRequest(),
      }),
      { allowed: true },
    );

    const principalVariants = [
      { state: "anonymous" as const },
      {
        state: "authenticated" as const,
        principal: {
          ...authenticatedPrincipal(),
          emailVerified: false,
        },
      },
      {
        state: "authenticated" as const,
        principal: {
          ...authenticatedPrincipal(),
          userId: "user_other",
        },
      },
      {
        state: "authenticated" as const,
        principal: {
          ...authenticatedPrincipal(),
          activeOrganisationId: "organisation_1",
          role: null,
        },
      },
      {
        state: "authenticated" as const,
        principal: {
          ...authenticatedPrincipal(),
          assurance: {
            primaryAuthenticatedAt: NOW.getTime() - 60 * 60 * 1_000,
            mfaEnrolled: false,
            risk: "normal" as const,
          },
        },
      },
    ];
    const principalOutcomes = await Promise.all(
      principalVariants.map(async (resolution) => {
        const state = dependencies();
        Object.assign(state.value.principals, {
          async resolve() {
            return resolution;
          },
        });
        const bridge = createBetterAuthPasskeySecurityBridge({
          dependencies: state.value,
          environment: ENVIRONMENT,
        });
        return bridge.authorizeRegistration({
          userId: "user_1",
          name: null,
          userVerified: true,
          request: passkeyRequest(),
        });
      }),
    );
    assert.equal(
      principalOutcomes.every((outcome) => !outcome.allowed),
      true,
    );

    const missingGrant = dependencies();
    Object.assign(missingGrant.value.cookies, {
      async readOpaqueCeremonyCookie() {
        return null;
      },
    });
    const unconsumedGrant = dependencies();
    Object.assign(unconsumedGrant.transaction.passkeyGrants, {
      async consume() {
        return false;
      },
    });
    const throwing = dependencies();
    Object.assign(throwing.value.principals, {
      async resolve() {
        throw new Error("identity unavailable");
      },
    });
    const grantOutcomes = await Promise.all(
      [missingGrant, unconsumedGrant, throwing].map(async (state) => {
        const bridge = createBetterAuthPasskeySecurityBridge({
          dependencies: state.value,
          environment: ENVIRONMENT,
        });
        return bridge.authorizeRegistration({
          userId: "user_1",
          name: null,
          userVerified: true,
          request: passkeyRequest(),
        });
      }),
    );
    assert.equal(
      grantOutcomes.every((outcome) => !outcome.allowed),
      true,
    );
  });

  test("authenticates only UV-verified bounded credentials over verified POST transport", async () => {
    const state = dependencies();
    const bridge = createBetterAuthPasskeySecurityBridge({
      dependencies: state.value,
      environment: ENVIRONMENT,
    });
    assert.equal(
      await bridge.authorizeAuthentication({
        credentialId: "credential_123456789",
        userVerified: true,
        request: passkeyRequest(),
      }),
      true,
    );
    assert.equal(
      await bridge.authorizeAuthentication({
        credentialId: "credential_123456789",
        userVerified: false,
        request: passkeyRequest(),
      }),
      false,
    );
    assert.equal(
      await bridge.authorizeAuthentication({
        credentialId: "short",
        userVerified: true,
        request: passkeyRequest(),
      }),
      false,
    );
    assert.equal(
      await bridge.authorizeAuthentication({
        credentialId: "credential_123456789",
        userVerified: true,
      }),
      false,
    );
    assert.equal(
      await bridge.authorizeAuthentication({
        credentialId: "credential_123456789",
        userVerified: true,
        request: new Request("https://auth.test.invalid", { method: "GET" }),
      }),
      false,
    );
    assert.deepEqual(
      await bridge.authorizeRegistration({
        userId: "user_1",
        name: null,
        userVerified: true,
      }),
      { allowed: false },
    );

    Object.assign(state.value.transport, {
      async read() {
        throw new Error("transport unavailable");
      },
    });
    assert.equal(
      await bridge.authorizeAuthentication({
        credentialId: "credential_123456789",
        userVerified: true,
        request: passkeyRequest(),
      }),
      false,
    );
  });

  test("records passkey assurance and audit for a newly rotated session", async () => {
    const state = dependencies("session_previous");
    const bridge = createBetterAuthSessionSecurityBridge({
      dependencies: state.value,
      environment: ENVIRONMENT,
    });
    await bridge.sessionCreated({
      sessionId: "session_new",
      userId: "user_1",
      createdAt: NOW,
      authPath: "/passkey/verify-authentication",
      request: passkeyRequest(),
    });
    assert.deepEqual(state.events, ["assurance:passkey:session_new", "audit"]);
  });

  test("fails closed if passkey authentication reuses the presented session ID", async () => {
    const state = dependencies("session_same");
    const bridge = createBetterAuthSessionSecurityBridge({
      dependencies: state.value,
      environment: ENVIRONMENT,
    });
    await assert.rejects(() =>
      bridge.sessionCreated({
        sessionId: "session_same",
        userId: "user_1",
        createdAt: NOW,
        authPath: "/passkey/verify-authentication",
        request: passkeyRequest(),
      }),
    );
    assert.deepEqual(state.events, []);
  });

  test("ignores unrelated sessions and rejects missing passkey request evidence", async () => {
    const state = dependencies("session_previous");
    const bridge = createBetterAuthSessionSecurityBridge({
      dependencies: state.value,
      environment: ENVIRONMENT,
    });
    await bridge.sessionCreated({
      sessionId: "session_new",
      userId: "user_1",
      createdAt: NOW,
      authPath: "/sign-in/email",
    });
    assert.deepEqual(state.events, []);
    await assert.rejects(() =>
      bridge.sessionCreated({
        sessionId: "session_new",
        userId: "user_1",
        createdAt: NOW,
        authPath: "/passkey/verify-authentication",
      }),
    );
  });
});
