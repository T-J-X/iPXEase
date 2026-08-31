import assert from "node:assert/strict";
import test from "node:test";

import nextConfig from "../../next.config.mjs";

function matches(source, route) {
  if (source === "/:path*") {
    return true;
  }

  if (source.endsWith("/:path*")) {
    const prefix = source.slice(0, -"/:path*".length);
    return route === prefix || route.startsWith(`${prefix}/`);
  }

  return route === source;
}

async function getEffectiveHeaders(route) {
  const headers = new Map();
  const rules = await nextConfig.headers();

  for (const rule of rules) {
    if (!matches(rule.source, route)) {
      continue;
    }

    for (const header of rule.headers) {
      headers.set(header.key.toLowerCase(), header.value);
    }
  }

  return headers;
}

await test("ordinary public pages retain the public referrer policy", async () => {
  for (const route of ["/", "/download", "/release-notes/1.0.0", "/support"]) {
    const headers = await getEffectiveHeaders(route);
    assert.equal(headers.get("referrer-policy"), "strict-origin-when-cross-origin", route);
    assert.equal(headers.get("content-security-policy-report-only")?.includes("default-src"), true);
  }
});

await test("API and user-specific browser surfaces retain no-referrer", async () => {
  const sensitiveRoutes = [
    "/api/public/releases/current",
    "/api/releases/artifacts/release-id",
    "/api/releases/downloads",
    "/api/auth/session",
    "/api/billing/checkout",
    "/api/licensing/activations",
    "/api/support/contact",
    "/account",
    "/account/billing",
    "/checkout",
    "/forgot-password",
    "/login",
    "/oauth/consent",
    "/passkey/setup",
    "/recovery-code",
    "/register",
    "/reset-password/token",
    "/support/contact",
    "/two-factor",
    "/verify-email/token",
  ];

  for (const route of sensitiveRoutes) {
    const headers = await getEffectiveHeaders(route);
    assert.equal(headers.get("referrer-policy"), "no-referrer", route);
    assert.equal(headers.get("x-content-type-options"), "nosniff", route);
  }
});
