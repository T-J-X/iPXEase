/* oxlint-disable typescript/no-unsafe-type-assertion -- closed synthetic route ports model runtime boundary outcomes */
import assert from "node:assert/strict";
import { afterEach, describe, test, vi } from "vitest";

const routeState = vi.hoisted(() => ({
  runtime: null as unknown,
  application: null as unknown,
}));

vi.mock("server-only", () => ({}));
vi.mock("@/features/auth/server/better-auth-http-provider", () => ({
  async getBetterAuthHttpRuntime() {
    return routeState.runtime;
  },
}));
vi.mock("@/features/auth/server/application-provider", () => ({
  async getAuthApplication() {
    if (routeState.application === null) throw new Error("application unavailable");
    return routeState.application;
  },
}));

import { GET as authGet } from "@/app/api/auth/[...all]/route";
import { GET as resetActionGet } from "@/app/api/auth/action/reset-password/route";
import { GET as verifyActionGet } from "@/app/api/auth/action/verify-email/route";
import { POST as recoveryPost } from "@/app/api/auth/recovery-codes/reveal/route";
import { POST as recoveryStatusPost } from "@/app/api/auth/recovery-codes/reveal/status/route";

import {
  prepareRecoveryCodesRevealRequest,
  prepareRecoveryCodesRevealStatusRequest,
} from "../public/recovery-code-reveal.action";

const REQUEST_ID = "01234567-89ab-4def-8abc-0123456789ab";
const ALLOWED_HEADERS = {
  origin: "https://auth.test.invalid",
  "sec-fetch-site": "same-origin",
  "x-ipxease-mutation": "v1",
};

function passkeyRequest(): Request {
  return new Request("https://auth.test.invalid/api/auth/passkey/generate-authenticate-options", {
    headers: ALLOWED_HEADERS,
  });
}

function problem(state = "access_denied", status = 403) {
  return {
    state,
    requestId: REQUEST_ID,
    problem: {
      type: "https://pxease.com/problems/access_denied",
      title: "Request denied",
      status,
      code: "access_denied",
      requestId: REQUEST_ID,
    },
  };
}

afterEach(() => {
  routeState.runtime = null;
  routeState.application = null;
});

describe("configured authentication route runtime", () => {
  test("forwards an authorized passkey response with reviewed cookies and no-store headers", async () => {
    routeState.runtime = {
      async authorize() {
        return { allowed: true };
      },
      async handle() {
        return new Response("options", {
          status: 201,
          headers: {
            "set-cookie": "__Host-ipxease.session=value; Path=/; Secure; HttpOnly; SameSite=Lax",
            "x-vendor-header": "kept",
          },
        });
      },
    };
    const response = await authGet(passkeyRequest());
    assert.equal(response.status, 201);
    assert.equal(await response.text(), "options");
    assert.equal(response.headers.get("x-vendor-header"), "kept");
    assert.match(response.headers.get("set-cookie") ?? "", /^__Host-ipxease\.session=/u);
    assert.equal(
      response.headers.get("cache-control"),
      "private, no-store, max-age=0, must-revalidate",
    );
  });

  test("preserves only a closed authorization problem and catches handler failures", async () => {
    routeState.runtime = {
      async authorize() {
        return { allowed: false, result: problem("session_expired", 401) };
      },
      async handle() {
        throw new Error("must not handle");
      },
    };
    const denied = await authGet(passkeyRequest());
    assert.equal(denied.status, 401);
    assert.equal((await denied.json()).state, "session_expired");

    routeState.runtime = {
      async authorize() {
        return { allowed: true };
      },
      async handle() {
        throw new Error("private provider failure");
      },
    };
    const failed = await authGet(passkeyRequest());
    assert.equal(failed.status, 500);
    assert.equal((await failed.text()).includes("private provider failure"), false);
  });

  test("fails malformed request URLs before consulting the runtime", async () => {
    routeState.runtime = {
      async authorize() {
        throw new Error("must not authorize");
      },
    };
    const malformed = {
      url: "not a URL",
      method: "GET",
      headers: new Headers(ALLOWED_HEADERS),
    } as Request;
    const response = await authGet(malformed);
    assert.equal(response.status, 404);
  });
});

describe("configured action and recovery routes", () => {
  test("uses only server-returned clean action destinations", async () => {
    routeState.application = {
      async consumeEmailVerificationReference() {
        return { state: "accepted", destination: "/verify-email" };
      },
      async exchangePasswordResetReference() {
        return { state: "accepted", destination: "/reset-password" };
      },
    };
    const reference = "a".repeat(24);
    const [verification, reset] = await Promise.all([
      verifyActionGet(
        new Request(`https://auth.test.invalid/api/auth/action/verify-email?token=${reference}`),
      ),
      resetActionGet(
        new Request(`https://auth.test.invalid/api/auth/action/reset-password?token=${reference}`),
      ),
    ]);
    assert.equal(verification.headers.get("location"), "/verify-email");
    assert.equal(reset.headers.get("location"), "/reset-password");

    routeState.application = null;
    const [verificationFallback, resetFallback] = await Promise.all([
      verifyActionGet(
        new Request(`https://auth.test.invalid/api/auth/action/verify-email?token=${reference}`),
      ),
      resetActionGet(
        new Request(`https://auth.test.invalid/api/auth/action/reset-password?token=${reference}`),
      ),
    ]);
    assert.equal(verificationFallback.headers.get("location"), "/verify-email");
    assert.equal(resetFallback.headers.get("location"), "/reset-password");

    const [missingVerification, missingReset] = await Promise.all([
      verifyActionGet(new Request("https://auth.test.invalid/api/auth/action/verify-email")),
      resetActionGet(new Request("https://auth.test.invalid/api/auth/action/reset-password")),
    ]);
    assert.equal(missingVerification.headers.get("location"), "/verify-email");
    assert.equal(missingReset.headers.get("location"), "/reset-password");
  });

  test("returns revealed or correlated problem JSON and catches application failure", async () => {
    routeState.application = {
      async revealRecoveryCodes() {
        return {
          state: "revealed",
          requestId: REQUEST_ID,
          purpose: "rotation",
          recoveryCodes: ["AAAA-BBBB-CCCC"],
        };
      },
    };
    const request = new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
      method: "POST",
      headers: ALLOWED_HEADERS,
    });
    const revealed = await recoveryPost(request);
    assert.equal(revealed.status, 200);
    assert.equal((await revealed.json()).state, "revealed");

    routeState.application = {
      async revealRecoveryCodes() {
        return problem("session_expired", 401);
      },
    };
    const denied = await recoveryPost(request);
    assert.equal(denied.status, 401);
    assert.equal((await denied.json()).requestId, REQUEST_ID);

    routeState.application = null;
    const failed = await recoveryPost(request);
    assert.equal(failed.status, 503);

    const prefetch = await recoveryPost(
      new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
        method: "POST",
        headers: { purpose: "prefetch" },
      }),
    );
    assert.equal(prefetch.status, 403);

    routeState.application = {
      async readRecoveryCodesRevealStatus() {
        return {
          state: "status",
          requestId: REQUEST_ID,
          operation: { status: "completed_secret_lost", purpose: "rotation" },
        };
      },
    };
    const statusResponse = await recoveryStatusPost(request);
    assert.equal(statusResponse.status, 200);
    assert.equal((await statusResponse.json()).operation.status, "completed_secret_lost");

    routeState.application = null;
    assert.equal((await recoveryStatusPost(request)).status, 503);
    assert.equal(
      (
        await recoveryStatusPost(
          new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal/status", {
            method: "POST",
            headers: { purpose: "prefetch" },
          }),
        )
      ).status,
      403,
    );
  });

  test("validates reveal purposes before asking the application to issue CSRF material", async () => {
    routeState.application = {
      async readBrowserMutationCsrfToken(purpose: string) {
        return { state: "success", requestId: REQUEST_ID, data: { purpose } };
      },
    };
    assert.equal((await prepareRecoveryCodesRevealRequest("rotation")).state, "success");
    assert.equal((await prepareRecoveryCodesRevealStatusRequest()).state, "success");
    await assert.rejects(() => prepareRecoveryCodesRevealRequest("invalid" as never));
  });
});
