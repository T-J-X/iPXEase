import assert from "node:assert/strict";
import nodeTest from "node:test";

import {
  RATE_LIMIT_OPERATIONS,
  RATE_LIMIT_POLICIES,
  RateLimitStoreError,
  asOpaqueRateLimitSubject,
  buildRateLimitRequests,
  consumeRateLimit,
  type AtomicRateLimitStore,
  type RateLimitCounterResult,
  type RateLimitRequest,
} from "../rate-limit.js";

function test(name: string, body: () => void | Promise<void>): void {
  void nodeTest(name, body);
}

const NETWORK = asOpaqueRateLimitSubject(`h1_${"n".repeat(24)}`);
const ACCOUNT = asOpaqueRateLimitSubject(`h1_${"a".repeat(24)}`);
const PRINCIPAL = asOpaqueRateLimitSubject(`h1_${"p".repeat(24)}`);
const ORGANISATION = asOpaqueRateLimitSubject(`h1_${"o".repeat(24)}`);
const RESOURCE = asOpaqueRateLimitSubject(`h1_${"r".repeat(24)}`);

const ALL_SUBJECTS = Object.freeze({
  network: NETWORK,
  account: ACCOUNT,
  principal: PRINCIPAL,
  organisation: ORGANISATION,
  resource: RESOURCE,
  provider: "paddle" as const,
});

test("every operation has positive, bounded distributed rules and pseudonymous keys", () => {
  assert.deepEqual(Object.keys(RATE_LIMIT_POLICIES).toSorted(), RATE_LIMIT_OPERATIONS.toSorted());
  for (const operation of RATE_LIMIT_OPERATIONS) {
    const requests = buildRateLimitRequests(operation, ALL_SUBJECTS);
    assert.ok(requests.length > 0, operation);
    for (const request of requests) {
      assert.ok(request.max > 0);
      assert.ok(request.windowSeconds > 0);
      assert.equal(request.key.includes("@"), false);
      assert.equal(request.key.includes("127.0.0.1"), false);
      assert.equal(request.key.startsWith(`ipxease:v1:${operation}:`), true);
    }
  }
});

test("raw email, IP, token and short identifiers cannot become rate-limit subjects", () => {
  for (const value of [
    "person@example.com",
    "127.0.0.1",
    "raw-token",
    "short",
    `h1_${"x".repeat(19)}`,
  ]) {
    assert.throws(() => asOpaqueRateLimitSubject(value), value);
  }
  const malformedNetwork = { network: NETWORK, account: ACCOUNT };
  Object.defineProperty(malformedNetwork, "network", {
    value: "person@example.com",
  });
  assert.throws(() => buildRateLimitRequests("auth.login", malformedNetwork), /Invalid network/u);
  const malformedProvider = { network: NETWORK, provider: "paddle" as const };
  Object.defineProperty(malformedProvider, "provider", { value: "untrusted" });
  assert.throws(() => buildRateLimitRequests("webhook.paddle", malformedProvider), /allowlisted/u);
});

test("missing dimensions fail closed before storage", () => {
  assert.throws(
    () => buildRateLimitRequests("auth.login", { network: NETWORK }),
    /Missing account/u,
  );
  assert.throws(
    () => buildRateLimitRequests("licence.reveal", { principal: PRINCIPAL }),
    /Missing organisation/u,
  );
  assert.throws(
    () =>
      buildRateLimitRequests("auth.email_change", {
        principal: PRINCIPAL,
        account: ACCOUNT,
        resource: RESOURCE,
      }),
    /Missing network/u,
  );
});

test("consume sends one atomic batch and returns the strictest remaining count", async () => {
  let calls = 0;
  let received: readonly RateLimitRequest[] = [];
  const store: AtomicRateLimitStore = {
    async consume(requests) {
      calls += 1;
      received = requests;
      return requests.map((request, index) => ({
        key: request.key,
        allowed: true,
        remaining: 9 - index,
        retryAfterSeconds: null,
      }));
    },
  };
  assert.deepEqual(await consumeRateLimit(store, "auth.login", ALL_SUBJECTS), {
    allowed: true,
    remaining: 7,
  });
  assert.equal(calls, 1);
  assert.equal(received.length, 3);
});

test("denial returns a rounded retry and malformed storage output fails closed", async () => {
  const deniedStore: AtomicRateLimitStore = {
    async consume(requests): Promise<readonly RateLimitCounterResult[]> {
      return requests.map((request, index) => ({
        key: request.key,
        allowed: index !== 0,
        remaining: 0,
        retryAfterSeconds: index === 0 ? 12.1 : null,
      }));
    },
  };
  assert.deepEqual(await consumeRateLimit(deniedStore, "support.submit", ALL_SUBJECTS), {
    allowed: false,
    retryAfterSeconds: 13,
  });

  const malformedStore: AtomicRateLimitStore = {
    async consume() {
      return [];
    },
  };
  await assert.rejects(
    () => consumeRateLimit(malformedStore, "support.submit", ALL_SUBJECTS),
    RateLimitStoreError,
  );

  const nonFiniteStore: AtomicRateLimitStore = {
    async consume(requests) {
      return requests.map((request) => ({
        key: request.key,
        allowed: true,
        remaining: Number.NaN,
        retryAfterSeconds: null,
      }));
    },
  };
  await assert.rejects(
    () => consumeRateLimit(nonFiniteStore, "support.submit", ALL_SUBJECTS),
    RateLimitStoreError,
  );
});
