import assert from "node:assert/strict";
import test from "node:test";

import { BillingError } from "../domain/errors";
import { billingProblem, readBoundedRequestText, readStrictJson } from "../server/http";

void test("strict JSON requires the media type and an object shape", async () => {
  const wrongType = new Request("https://ipxease.test/action", {
    method: "POST",
    body: "{}",
  });
  await assert.rejects(
    () => readStrictJson(wrongType, []),
    (error: unknown) => error instanceof BillingError && error.httpStatus === 415,
  );
  const array = new Request("https://ipxease.test/action", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: "[]",
  });
  await assert.rejects(() => readStrictJson(array, []), BillingError);
});

void test("bounded raw-body reader rejects oversized chunked requests", async () => {
  const request = new Request("https://ipxease.test/webhook", {
    method: "POST",
    body: "x".repeat(65),
  });
  await assert.rejects(
    () => readBoundedRequestText(request, 64),
    (error: unknown) => error instanceof BillingError && error.code === "payload_too_large",
  );
});

void test("problem responses do not expose exception messages or causes", async () => {
  const secret = "pdl_sdbx_api_key_never_expose";
  const response = billingProblem(new Error(`Vendor failed with ${secret}`));
  assert.equal(response.status, 503);
  assert.equal((await response.text()).includes(secret), false);
  assert.equal(response.headers.get("cache-control"), "private, no-store, max-age=0");
});

void test("W07 policy interruptions retain safe HTTP semantics", async () => {
  const fresh = billingProblem({ decision: { requirement: "fresh_auth" } });
  assert.equal(fresh.status, 401);
  assert.deepEqual(await fresh.json(), {
    type: "https://ipxease.app/problems/fresh_auth_required",
    title: "Authentication required",
    status: 401,
    retryable: false,
  });

  const denied = billingProblem({ reason: "organisation_mismatch" });
  assert.equal(denied.status, 403);
  const deniedBody: unknown = await denied.json();
  assert(
    typeof deniedBody === "object" &&
      deniedBody !== null &&
      "type" in deniedBody &&
      typeof deniedBody.type === "string",
  );
  assert.equal(deniedBody.type.endsWith("/access_denied"), true);
});
