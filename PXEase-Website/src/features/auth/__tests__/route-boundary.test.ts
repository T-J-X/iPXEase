import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import { AUTH_RESPONSE_NO_STORE_POLICY } from "@/lib/security/cache-policy";

import { readAuthActionReference } from "@/features/auth/server/action-link-response";
import { GET as authGet, POST as authPost } from "@/app/api/auth/[...all]/route";
import { GET as resetActionGet } from "@/app/api/auth/action/reset-password/route";
import { GET as verifyActionGet } from "@/app/api/auth/action/verify-email/route";
import {
  GET as recoveryGet,
  POST as recoveryPost,
} from "@/app/api/auth/recovery-codes/reveal/route";

vi.mock("server-only", () => ({}));

function assertPrivateNoStore(response: Response): void {
  for (const [name, expected] of Object.entries(AUTH_RESPONSE_NO_STORE_POLICY.headers)) {
    assert.equal(response.headers.get(name), expected, name);
  }
  assert.equal(response.headers.get("referrer-policy"), "no-referrer");
  assert.equal(response.headers.get("x-content-type-options"), "nosniff");
}

describe("authentication route cache and exposure boundary", () => {
  test("accepts only W19's single static action-reference query", () => {
    const base = "https://auth.test.invalid/api/auth/action/verify-email";
    assert.equal(
      readAuthActionReference(new Request(`${base}?token=${"a".repeat(24)}`)),
      "a".repeat(24),
    );
    assert.equal(readAuthActionReference(new Request(`${base}?token=a&token=b`)), null);
    assert.equal(readAuthActionReference(new Request(`${base}?token=a&next=/account`)), null);
    assert.equal(readAuthActionReference(new Request(base)), null);
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- malformed URL evidence cannot be represented by the Request constructor
    assert.equal(readAuthActionReference({ url: "not a URL" } as Request), null);
  });

  test("denies raw identity and organisation endpoints with a closed no-store response", async () => {
    await Promise.all(
      ["/api/auth/sign-in/email", "/api/auth/organization/create"].map(async (path) => {
        const response = await authPost(
          new Request(`https://auth.test.invalid${path}`, {
            method: "POST",
          }),
        );
        assert.equal(response.status, 404);
        assertPrivateNoStore(response);
        const body = await response.text();
        assert.equal(body.includes("Better Auth"), false);
        assert.equal(body.includes("organization"), false);
      }),
    );
  });

  test("fails closed when an allowed passkey route has no integrated runtime", async () => {
    const response = await authGet(
      new Request("https://auth.test.invalid/api/auth/passkey/generate-authenticate-options", {
        headers: {
          "sec-fetch-site": "same-origin",
          "x-ipxease-mutation": "v1",
        },
      }),
    );
    assert.equal(response.status, 503);
    assertPrivateNoStore(response);
  });

  test("rejects prefetch and recovery-code GET requests before secret handling", async () => {
    const prefetch = await authGet(
      new Request("https://auth.test.invalid/api/auth/passkey/generate-authenticate-options", {
        headers: { purpose: "prefetch" },
      }),
    );
    assertPrivateNoStore(prefetch);
    assert.notEqual(prefetch.status, 200);

    const recovery = recoveryGet();
    assert.equal(recovery.status, 405);
    assert.equal(recovery.headers.get("allow"), "POST");
    assertPrivateNoStore(recovery);
  });

  test("does not consume email action references during a detected prefetch", async () => {
    const request = new Request(
      `https://auth.test.invalid/api/auth/action/reference?token=${"a".repeat(24)}`,
      { headers: { purpose: "prefetch" } },
    );
    const [verification, reset] = await Promise.all([
      verifyActionGet(request),
      resetActionGet(request),
    ]);

    assert.equal(verification.status, 303);
    assert.equal(verification.headers.get("location"), "/verify-email");
    assertPrivateNoStore(verification);
    assert.equal(reset.status, 303);
    assert.equal(reset.headers.get("location"), "/reset-password");
    assertPrivateNoStore(reset);
  });

  test("uses configured fail-closed handlers for valid action and recovery requests", async () => {
    const reference = "a".repeat(24);
    const [verification, reset, recovery] = await Promise.all([
      verifyActionGet(
        new Request(`https://auth.test.invalid/api/auth/action/verify-email?token=${reference}`),
      ),
      resetActionGet(
        new Request(`https://auth.test.invalid/api/auth/action/reset-password?token=${reference}`),
      ),
      recoveryPost(
        new Request("https://auth.test.invalid/api/auth/recovery-codes/reveal", {
          method: "POST",
          headers: { "x-ipxease-recovery-purpose": "rotation" },
        }),
      ),
    ]);

    assert.equal(verification.status, 303);
    assert.equal(verification.headers.get("location"), "/verify-email");
    assertPrivateNoStore(verification);
    assert.equal(reset.status, 303);
    assert.equal(reset.headers.get("location"), "/reset-password");
    assertPrivateNoStore(reset);
    assert.equal(recovery.status, 503);
    assertPrivateNoStore(recovery);
  });
});
