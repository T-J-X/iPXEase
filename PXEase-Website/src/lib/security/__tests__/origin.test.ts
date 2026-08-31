import assert from "node:assert/strict";
import nodeTest from "node:test";

import {
  AUTH_RETURN_PATH_FALLBACK,
  AUTH_RETURN_PATH_PREFIXES,
  IPXEASE_MUTATION_HEADER,
  IPXEASE_MUTATION_HEADER_VALUE,
  OUTBOUND_REQUEST_REQUIREMENTS,
  sanitizeAuthReturnPath,
  sanitizeReturnPath,
  validateExternalHandoffUrl,
  validateExternalUrl,
  validateResolvedExternalAddresses,
  verifyBrowserMutation,
  verifySameOriginMutationIntent,
  type OriginHeaderReader,
} from "../origin.js";

function test(name: string, body: () => void | Promise<void>): void {
  void nodeTest(name, body);
}

function headers(values: Readonly<Record<string, string>>): OriginHeaderReader {
  const normalized = new Map(
    Object.entries(values).map(([key, value]) => [key.toLowerCase(), value]),
  );
  return { get: (name) => normalized.get(name.toLowerCase()) ?? null };
}

test("return paths accept local destinations and exact same-origin absolutes", () => {
  assert.equal(
    sanitizeReturnPath("/account/security?from=email#totp"),
    "/account/security?from=email#totp",
  );
  assert.equal(
    sanitizeReturnPath("https://account.example/account", {
      expectedOrigin: "https://account.example",
    }),
    "/account",
  );
  assert.equal(
    sanitizeReturnPath("/account/keys", { allowedPathPrefixes: ["/account"] }),
    "/account/keys",
  );
  assert.equal(
    sanitizeReturnPath("/pricing", {
      allowedPathPrefixes: ["/account"],
      fallback: "/account",
    }),
    "/account",
  );
});

test("auth return paths use the frozen route allowlist, preserve query and strip fragments", () => {
  assert.deepEqual(AUTH_RETURN_PATH_PREFIXES, [
    "/account",
    "/download",
    "/oauth/consent",
    "/passkey/setup",
    "/two-factor/setup",
  ]);
  assert.equal(AUTH_RETURN_PATH_FALLBACK, "/account");
  assert.equal(
    sanitizeAuthReturnPath("/oauth/consent?request=opaque#client-fragment"),
    "/oauth/consent?request=opaque",
  );
  assert.equal(sanitizeAuthReturnPath("/admin"), "/account");
});

test("redirect confusion corpus fails closed", () => {
  let deeplyEncodedSeparator = "%2f";
  for (let pass = 0; pass < 9; pass += 1)
    deeplyEncodedSeparator = encodeURIComponent(deeplyEncodedSeparator);
  const encodedSlash = "%2f";
  const encodedBackslash = "%5c";
  const evilHost = "evil.example";
  const continueParameter = "continue";
  const malicious = [
    `//${evilHost}`,
    `https://${evilHost}/account`,
    `/\\${evilHost}`,
    `/${encodedBackslash}${evilHost}`,
    `/${encodedSlash}${evilHost}`,
    `/%25${encodedSlash.slice(1)}${evilHost}`,
    `/%25${encodedBackslash.slice(1)}${evilHost}`,
    "/account/%252e%252e/admin",
    `/account/%253f${continueParameter}=/admin`,
    `/${deeplyEncodedSeparator}${evilHost}`,
    `/account%0d%0aLocation:https://${evilHost}`,
    " javascript:alert(1)",
    "javascript:alert(1)",
    `https://account.example.${evilHost}/account`,
    "\u0000/account",
  ];
  for (const candidate of malicious) {
    assert.equal(
      sanitizeReturnPath(candidate, {
        expectedOrigin: "https://account.example",
        fallback: "/safe",
      }),
      "/safe",
      candidate,
    );
  }
});

test("trusted origins are HTTPS by default and local HTTP is an explicit development exception", () => {
  const localHeaders = headers({
    origin: "http://localhost:3000",
    "sec-fetch-site": "same-origin",
  });
  assert.equal(
    verifyBrowserMutation({
      method: "POST",
      headers: localHeaders,
      trustedOrigins: ["http://localhost:3000"],
      csrf: { mechanism: "next_server_action", verified: true },
    }).allowed,
    false,
  );
  assert.equal(
    verifyBrowserMutation({
      method: "POST",
      headers: localHeaders,
      trustedOrigins: ["http://localhost:3000"],
      csrf: { mechanism: "next_server_action", verified: true },
      allowHttpLocalhost: true,
    }).allowed,
    true,
  );
});

test("browser mutation requires unsafe method, exact origin and server-verified CSRF evidence", () => {
  const trusted = ["https://account.example"];
  const goodHeaders = headers({
    origin: "https://account.example",
    "sec-fetch-site": "same-origin",
  });
  assert.deepEqual(
    verifyBrowserMutation({
      method: "POST",
      headers: goodHeaders,
      trustedOrigins: trusted,
      csrf: { mechanism: "next_server_action", verified: true },
    }),
    {
      allowed: true,
      origin: "https://account.example",
      csrfMechanism: "next_server_action",
    },
  );
  assert.deepEqual(
    verifyBrowserMutation({
      method: "POST",
      headers: goodHeaders,
      trustedOrigins: trusted,
      csrf: { mechanism: "next_server_action", verified: false },
    }),
    { allowed: false, reason: "csrf_unverified" },
  );
  assert.deepEqual(
    verifyBrowserMutation({
      method: "POST",
      headers: headers({ origin: "https://account.example" }),
      trustedOrigins: trusted,
      csrf: { mechanism: "next_server_action", verified: true },
    }),
    { allowed: false, reason: "fetch_metadata_missing" },
  );
  assert.deepEqual(
    verifyBrowserMutation({
      method: "POST",
      headers: headers({
        referer: "https://account.example/account",
        "sec-fetch-site": "same-origin",
      }),
      trustedOrigins: trusted,
      csrf: { mechanism: "next_server_action", verified: true },
    }),
    { allowed: false, reason: "origin_missing" },
  );
  assert.equal(
    verifyBrowserMutation({
      method: "POST",
      headers: headers({
        origin: "https://evil.example",
        "sec-fetch-site": "cross-site",
      }),
      trustedOrigins: trusted,
      csrf: { mechanism: "synchronizer_token", verified: true },
    }).allowed,
    false,
  );
  assert.equal(
    verifyBrowserMutation({
      method: "GET",
      headers: goodHeaders,
      trustedOrigins: trusted,
      csrf: { mechanism: "next_server_action", verified: true },
    }).allowed,
    false,
  );
});

test("ordinary same-origin JSON routes derive CSRF evidence from the canonical custom header", () => {
  const trusted = ["https://account.example"];
  const requestHeaders = headers({
    origin: "https://account.example",
    "sec-fetch-site": "same-origin",
    "content-type": "application/json; charset=utf-8",
    [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
  });
  assert.deepEqual(verifySameOriginMutationIntent(requestHeaders), {
    mechanism: "same_origin_custom_header",
    verified: true,
  });
  assert.equal(
    verifyBrowserMutation({
      method: "POST",
      headers: requestHeaders,
      trustedOrigins: trusted,
      csrf: verifySameOriginMutationIntent(requestHeaders),
    }).allowed,
    true,
  );
  assert.equal(
    verifySameOriginMutationIntent(
      headers({
        "content-type": "application/x-www-form-urlencoded",
        [IPXEASE_MUTATION_HEADER]: IPXEASE_MUTATION_HEADER_VALUE,
      }),
    ).verified,
    false,
  );
  assert.equal(
    verifySameOriginMutationIntent(headers({ "content-type": "application/json" })).verified,
    false,
  );
});

test("outbound URL policy is exact-origin, HTTPS, credential-free and redirect-free", () => {
  const policy = {
    allowedOrigins: ["https://api.keygen.sh"],
    allowedPathPrefixes: ["/v1"],
  } as const;
  assert.deepEqual(validateExternalUrl("https://api.keygen.sh/v1/accounts", policy), {
    allowed: true,
    url: "https://api.keygen.sh/v1/accounts",
    redirects: "manual",
  });
  for (const candidate of [
    "http://api.keygen.sh/v1/accounts",
    "https://user:pass@api.keygen.sh/v1/accounts",
    "https://127.0.0.1/v1/accounts",
    "https://api.keygen.sh.evil.example/v1/accounts",
    "https://api.keygen.sh/admin",
    "https://api.keygen.sh/v1/accounts#fragment",
    "https://api.keygen.sh/v1%2f..%2fadmin",
    "https://api.keygen.sh/v1/%252e%252e/admin",
  ]) {
    assert.equal(validateExternalUrl(candidate, policy).allowed, false, candidate);
  }
  assert.equal(
    validateResolvedExternalAddresses(["203.0.113.1"], () => true),
    true,
  );
  assert.equal(
    validateResolvedExternalAddresses(
      ["203.0.113.1", "127.0.0.1"],
      (value) => value !== "127.0.0.1",
    ),
    false,
  );
  assert.equal(
    validateResolvedExternalAddresses([], () => true),
    false,
  );
  assert.deepEqual(OUTBOUND_REQUEST_REQUIREMENTS, {
    redirect: "manual",
    credentials: "omit",
    validateEveryResolvedAddress: true,
    connectOnlyToValidatedAddresses: true,
    revalidateRedirectTargets: true,
  });
});

test("external checkout and portal handoffs remain bound to their reviewed purpose paths", () => {
  const checkoutPolicy = {
    purpose: "paddle.checkout",
    allowedOrigins: ["https://pay.example"],
    allowedPathPrefixes: ["/checkout"],
  } as const;
  assert.deepEqual(
    validateExternalHandoffUrl("https://pay.example/checkout/session?id=opaque", checkoutPolicy),
    {
      allowed: true,
      purpose: "paddle.checkout",
      url: "https://pay.example/checkout/session?id=opaque",
    },
  );
  assert.deepEqual(
    validateExternalHandoffUrl("https://pay.example/portal/session", checkoutPolicy),
    {
      allowed: false,
      purpose: "paddle.checkout",
      reason: "path_denied",
    },
  );
  const malformedPolicy = { ...checkoutPolicy };
  Object.defineProperty(malformedPolicy, "purpose", { value: "untrusted" });
  assert.throws(
    () => validateExternalHandoffUrl("https://pay.example/checkout/session", malformedPolicy),
    /purpose is not allowlisted/u,
  );
});
