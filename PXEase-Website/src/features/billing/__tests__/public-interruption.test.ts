import assert from "node:assert/strict";
import test from "node:test";

import { BillingError } from "../domain/errors";
import {
  captureBillingInterruption,
  toBillingInterruption,
} from "../public/billing-interruption";

test("public interruption adapter exposes only allowlisted control states", async () => {
  assert.deepEqual(
    await captureBillingInterruption(async () => {
      throw new BillingError(
        "authentication_required",
        "private session detail",
      );
    }),
    { state: "interrupted", failure: "unauthenticated" },
  );
  assert.deepEqual(
    toBillingInterruption({ code: "mfa_required", message: "private" }),
    {
      state: "interrupted",
      failure: "mfa_required",
    },
  );
  assert.deepEqual(
    toBillingInterruption({ decision: { requirement: "fresh_auth" } }),
    {
      state: "interrupted",
      failure: "fresh_auth_required",
    },
  );
  assert.deepEqual(toBillingInterruption({ reason: "organisation_mismatch" }), {
    state: "interrupted",
    failure: "forbidden",
  });
  assert.deepEqual(
    toBillingInterruption({ reason: "object_relationship_denied" }),
    {
      state: "interrupted",
      failure: "object_not_found_or_forbidden",
    },
  );
  assert.equal(
    toBillingInterruption({ code: "vendor_unavailable", message: "private" }),
    null,
  );
});

test("unknown failures remain server-side failures", async () => {
  const failure = new Error("private failure");
  await assert.rejects(
    () => captureBillingInterruption(async () => Promise.reject(failure)),
    failure,
  );
});
