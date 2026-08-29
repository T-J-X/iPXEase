import assert from "node:assert/strict";
import nodeTest from "node:test";

import {
  ContentSecurityPolicyConfigurationError,
  buildContentSecurityPolicy,
  evaluateContentSecurityPolicy,
  generateCspNonce,
} from "../csp.js";
import { buildSecurityHeaders } from "../headers.js";

function test(name: string, body: () => void | Promise<void>): void {
  void nodeTest(name, body);
}

const NONCE = "AAAAAAAAAAAAAAAAAAAAAA";

test("nonce generation is 128-bit base64url and deterministic under an injected source", () => {
  assert.equal(
    generateCspNonce((bytes) => bytes.fill(0)),
    NONCE,
  );
  assert.notEqual(generateCspNonce(), generateCspNonce());
});

test("production account CSP snapshot is nonce-based, strict and evaluator-clean", () => {
  const csp = buildContentSecurityPolicy({
    mode: "enforce",
    routeClass: "dynamic_account",
    environment: "production",
    nonce: NONCE,
    reportingEndpoint: "/api/security/csp-report",
  });
  assert.equal(csp.headerName, "Content-Security-Policy");
  assert.equal(csp.requiresDynamicRendering, true);
  assert.equal(
    csp.value,
    [
      "default-src 'self'",
      "base-uri 'none'",
      "object-src 'none'",
      "frame-ancestors 'none'",
      `script-src 'self' 'nonce-${NONCE}' 'strict-dynamic'`,
      `style-src 'self' 'nonce-${NONCE}'`,
      "img-src 'self' data: blob:",
      "font-src 'self'",
      "connect-src 'self'",
      "frame-src 'none'",
      "form-action 'self'",
      "manifest-src 'self'",
      "media-src 'self'",
      "worker-src 'self' blob:",
      "upgrade-insecure-requests",
      "report-uri /api/security/csp-report",
      "report-to csp-endpoint",
    ].join("; "),
  );
  assert.deepEqual(evaluateContentSecurityPolicy(csp.value, "production"), []);
  assert.equal(csp.value.includes("unsafe-inline"), false);
  assert.equal(csp.value.includes("unsafe-eval"), false);
});

test("static enforcement, missing nonce, wildcard origins and injected report groups fail closed", () => {
  assert.throws(
    () =>
      buildContentSecurityPolicy({
        mode: "enforce",
        routeClass: "static_marketing",
        environment: "production",
      }),
    ContentSecurityPolicyConfigurationError,
  );
  assert.throws(
    () =>
      buildContentSecurityPolicy({
        mode: "enforce",
        routeClass: "dynamic_auth",
        environment: "production",
      }),
    /nonce/u,
  );
  assert.throws(
    () =>
      buildContentSecurityPolicy({
        mode: "report-only",
        routeClass: "static_marketing",
        environment: "production",
        connectOrigins: ["https://*.example.com"],
        reportingEndpoint: "/api/security/csp-report",
      }),
    /exact HTTPS origins/u,
  );
  assert.throws(
    () =>
      buildContentSecurityPolicy({
        mode: "report-only",
        routeClass: "static_marketing",
        environment: "production",
        reportingEndpoint: "/safe; script-src *",
      }),
    /reporting endpoint/u,
  );
  assert.throws(
    () =>
      buildContentSecurityPolicy({
        mode: "report-only",
        routeClass: "static_marketing",
        environment: "production",
      }),
    /requires a reporting endpoint/u,
  );
  assert.throws(
    () =>
      buildContentSecurityPolicy({
        mode: "report-only",
        routeClass: "static_marketing",
        environment: "development",
        nonce: NONCE,
      }),
    /cannot use a per-request nonce/u,
  );
});

test("development unsafe-eval is report-only and never carries into production", () => {
  const development = buildContentSecurityPolicy({
    mode: "report-only",
    routeClass: "dynamic_auth",
    environment: "development",
    nonce: NONCE,
  });
  assert.equal(development.value.includes("'unsafe-eval'"), true);
  assert.equal(
    evaluateContentSecurityPolicy(development.value, "development").includes(
      "unsafe_eval_outside_development",
    ),
    false,
  );
  assert.equal(
    evaluateContentSecurityPolicy(development.value, "production").includes(
      "unsafe_eval_outside_development",
    ),
    true,
  );
});

test("security headers vary by environment and sensitive route", () => {
  const csp = buildContentSecurityPolicy({
    mode: "enforce",
    routeClass: "dynamic_account",
    environment: "production",
    nonce: NONCE,
    reportingEndpoint: "/api/security/csp-report",
  });
  const production = buildSecurityHeaders({
    environment: "production",
    routeClass: "secret",
    csp,
    hsts: {
      confirmedHttpsOnly: true,
      includeSubDomains: true,
      confirmedSubdomainsHttpsOnly: true,
    },
  });
  assert.equal(production["Referrer-Policy"], "no-referrer");
  assert.equal(production["Strict-Transport-Security"], "max-age=31536000; includeSubDomains");
  assert.equal(production["Cross-Origin-Opener-Policy"], "same-origin");
  assert.equal(production["Cross-Origin-Resource-Policy"], "same-origin");
  assert.equal("Cross-Origin-Embedder-Policy" in production, false);
  assert.equal(production["Reporting-Endpoints"], 'csp-endpoint="/api/security/csp-report"');
  const productionPermissionsPolicy = production["Permissions-Policy"];
  if (productionPermissionsPolicy === undefined)
    throw new Error("Permissions-Policy header is required");
  assert.equal(productionPermissionsPolicy.includes("payment=()"), true);

  const previewCsp = buildContentSecurityPolicy({
    mode: "enforce",
    routeClass: "dynamic_account",
    environment: "preview",
    nonce: NONCE,
  });
  const preview = buildSecurityHeaders({
    environment: "preview",
    routeClass: "account",
    csp: previewCsp,
  });
  assert.equal("Strict-Transport-Security" in preview, false);
  assert.throws(
    () =>
      buildSecurityHeaders({
        environment: "production",
        routeClass: "account",
        csp,
        hsts: { confirmedHttpsOnly: false },
      }),
    /HTTPS-only/u,
  );
  assert.throws(
    () =>
      buildSecurityHeaders({
        environment: "production",
        routeClass: "account",
        csp,
        hsts: {
          confirmedHttpsOnly: true,
          includeSubDomains: true,
          confirmedSubdomainsHttpsOnly: true,
          preload: true,
        },
      }),
    /approved ADR/u,
  );
  assert.throws(
    () =>
      buildSecurityHeaders({
        environment: "production",
        routeClass: "account",
        csp,
        hsts: { confirmedHttpsOnly: true, includeSubDomains: true },
      }),
    /subdomain audit/u,
  );
  assert.throws(
    () =>
      buildSecurityHeaders({
        environment: "preview",
        routeClass: "account",
        csp: previewCsp,
        hsts: { confirmedHttpsOnly: true },
      }),
    /only for production/u,
  );
  assert.throws(
    () =>
      buildSecurityHeaders({
        environment: "preview",
        routeClass: "account",
        csp,
      }),
    /environments must match/u,
  );
  assert.throws(
    () =>
      buildSecurityHeaders({
        environment: "production",
        routeClass: "marketing",
        csp,
      }),
    /route classes must match/u,
  );

  const checkoutCsp = buildContentSecurityPolicy({
    mode: "enforce",
    routeClass: "checkout",
    environment: "production",
    nonce: NONCE,
  });
  const checkout = buildSecurityHeaders({
    environment: "production",
    routeClass: "checkout",
    csp: checkoutCsp,
  });
  const checkoutPermissionsPolicy = checkout["Permissions-Policy"];
  if (checkoutPermissionsPolicy === undefined)
    throw new Error("Permissions-Policy header is required");
  assert.equal(checkoutPermissionsPolicy.includes("payment=()"), false);
});
