import assert from "node:assert/strict";
import nodeTest from "node:test";

import {
  AUTH_RESPONSE_NO_STORE_POLICY,
  PRIVATE_NO_STORE_HEADERS,
  SENSITIVE_RESPONSE_KINDS,
  evaluateSensitiveRequest,
  getSensitiveResponsePolicy,
  type HeaderReader,
} from "../cache-policy.js";
import {
  SAFE_PROBLEM_CODES,
  SAFE_PROBLEM_DEFINITIONS,
  createSafeProblem,
  mapSecurityFailure,
  problemActionResult,
  problemToActionState,
  resolveRequestId,
  successActionResult,
  validationActionResult,
} from "../safe-problem.js";

function test(name: string, body: () => void | Promise<void>): void {
  void nodeTest(name, body);
}

const REQUEST_ID = "request_01K42_test_safe";

function headers(values: Readonly<Record<string, string>>): HeaderReader {
  const normalized = new Map(
    Object.entries(values).map(([key, value]) => [key.toLowerCase(), value]),
  );
  return { get: (name) => normalized.get(name.toLowerCase()) ?? null };
}

test("safe problems expose only allowlisted copy and a correlation ID", () => {
  for (const code of SAFE_PROBLEM_CODES) {
    const problem = createSafeProblem(code, REQUEST_ID);
    assert.equal(problem.code, code);
    assert.equal(problem.type, `https://pxease.com/problems/${code}`);
    assert.equal(problem.requestId, REQUEST_ID);
    assert.equal(JSON.stringify(problem).includes("stack"), false);
    assert.equal(JSON.stringify(problem).includes("database"), false);
    assert.equal(Object.isFrozen(SAFE_PROBLEM_DEFINITIONS[code]), true);
  }
  assert.equal(Object.isFrozen(SAFE_PROBLEM_CODES), true);
  assert.throws(() => createSafeProblem("internal_error", "bad\r\nid"));
  assert.equal(
    resolveRequestId("bad\r\nid", () => REQUEST_ID),
    REQUEST_ID,
  );
  assert.equal(
    resolveRequestId("external_safe_id", () => REQUEST_ID),
    REQUEST_ID,
  );
  assert.equal(
    resolveRequestId("external_safe_id", () => "unused_safe_id", "trusted"),
    "external_safe_id",
  );
});

test("not-found and object-forbidden failures share one public problem and render state", () => {
  const problem = mapSecurityFailure("object_not_found_or_forbidden", REQUEST_ID);
  assert.equal(problem.code, "resource_unavailable");
  assert.equal(problemToActionState(problem), "access_denied");
  assert.deepEqual(problemActionResult(problem), {
    state: "access_denied",
    requestId: REQUEST_ID,
    problem,
  });
});

test("session, step-up, retry and validation states are explicit", () => {
  assert.equal(
    problemToActionState(mapSecurityFailure("session_expired", REQUEST_ID)),
    "session_expired",
  );
  assert.equal(
    problemToActionState(mapSecurityFailure("fresh_auth_required", REQUEST_ID)),
    "fresh_auth_required",
  );
  assert.equal(
    problemToActionState(mapSecurityFailure("mfa_required", REQUEST_ID)),
    "mfa_required",
  );
  const limited = mapSecurityFailure("rate_limited", REQUEST_ID, {
    retryAfterSeconds: 2.1,
  });
  assert.equal(limited.retryAfterSeconds, 3);
  assert.equal(problemActionResult(limited).state, "rate_limited");
  const validation = createSafeProblem("validation_failed", REQUEST_ID);
  assert.deepEqual(validationActionResult(validation, { email: ["invalid"] }), {
    state: "validation_error",
    requestId: REQUEST_ID,
    problem: validation,
    fieldErrors: { email: ["invalid"] },
  });
  const maliciousFields = { valid: ["invalid"] as const };
  Object.defineProperty(maliciousFields, "__proto__", {
    enumerable: true,
    value: ["invalid"],
  });
  assert.throws(() => validationActionResult(validation, maliciousFields), /field name/u);
  assert.throws(() =>
    createSafeProblem("rate_limited", REQUEST_ID, {
      retryAfterSeconds: Number.NaN,
    }),
  );
  assert.deepEqual(successActionResult({ saved: true }, REQUEST_ID), {
    state: "success",
    requestId: REQUEST_ID,
    data: { saved: true },
  });
});

test("every sensitive response class is dynamic, private, no-store and never prefetched/logged", () => {
  for (const kind of SENSITIVE_RESPONSE_KINDS) {
    const policy = getSensitiveResponsePolicy(kind);
    assert.equal(policy.dynamicRenderingRequired, true);
    assert.equal(policy.prefetchAllowed, false);
    assert.equal(policy.analyticsPayloadAllowed, false);
    assert.equal(policy.browserPersistenceAllowed, false);
    assert.equal(policy.responseBodyLoggingAllowed, false);
    assert.match(policy.headers["Cache-Control"], /\bno-store\b/u);
    assert.equal(policy.headers["CDN-Cache-Control"], "no-store");
    assert.equal(policy.headers["Vercel-CDN-Cache-Control"], "no-store");
  }
  assert.equal(AUTH_RESPONSE_NO_STORE_POLICY, getSensitiveResponsePolicy("authentication"));
  assert.equal(PRIVATE_NO_STORE_HEADERS["X-Robots-Tag"].includes(["no", "archive"].join("")), true);
});

test("Next and browser prefetch signals fail closed for sensitive handlers", () => {
  for (const signal of [
    { "next-router-prefetch": "1" },
    { "x-middleware-prefetch": "1" },
    { purpose: "prefetch" },
    { "sec-purpose": "prefetch" },
    { "sec-purpose": "prefetch;prerender" },
  ]) {
    assert.deepEqual(evaluateSensitiveRequest(headers(signal)), {
      allowed: false,
      reason: "prefetch_not_allowed",
    });
  }
  assert.deepEqual(evaluateSensitiveRequest(headers({})), { allowed: true });
});
