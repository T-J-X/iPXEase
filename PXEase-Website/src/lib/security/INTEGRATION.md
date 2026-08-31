# W07 Phase B integration requests

<!-- cspell:ignore COEP HMAC -->

Phase A does not edit root Proxy, Next config, package/lock files, shared environment validation, Better Auth runtime or routes. The owning workstreams should apply these requests after W00 names the Phase B baseline.

## 1. W13 Better Auth/session adapter

1. Set Better Auth 1.7.2 `session.freshAge` explicitly to `FRESH_AUTH_WINDOW_SECONDS` (900). Do not set it to zero and do not rely on the one-day default.
2. Keep Better Auth CSRF and origin checks enabled. Never use `disableCSRFCheck` or `disableOriginCheck`; use exact production `trustedOrigins` without wildcards.
3. Configure trusted proxy/IP headers only for the actual Vercel/proxy path. The deployment origin must not be directly reachable with spoofable forwarding headers.
4. Implement Better Auth custom rate storage with its current atomic `consume(key, rule)` shape. Also call W07 `consumeRateLimit` around server-side `auth.api` flows because those calls bypass Better Auth's client limiter.
5. Build `AuthorizationPrincipal` only after backend session verification. For an organisation operation, load and supply the current tenant-scoped membership/role. For a personal-account operation, omit both organisation and role and supply explicit owner/assignment object context. Do this inside each action/route/query, not once in a layout; never synthesize a personal organisation.
6. After the user authenticates again and after security changes, rotate the backend session/token, record server-side primary/MFA timestamps, and revoke affected sessions according to docs 05/07. Cookie-cache data cannot be the sole source for high-consequence checks.
7. Bind MFA evidence to the current session and latest primary authentication. Required-MFA operations fail until a factor is enrolled and verified.
8. Use `sanitizeAuthReturnPath`; do not keep a second auth route allowlist.

Ordinary cookie-authenticated JSON routes that are not Better Auth endpoints or Next Server Actions call `verifySameOriginMutationIntent(request.headers)` and pass its result to `verifyBrowserMutation`. The browser sends `Content-Type: application/json` plus `X-IPXEase-Mutation: v1`. This header is not a secret; protection comes from its non-simple CORS preflight requirement together with an exact Origin and required `Sec-Fetch-Site: same-origin`. Root/route configuration must not grant cross-origin CORS or accept simple form content types for these endpoints.

## 2. Root Proxy/header integration request

For every request class, call `buildContentSecurityPolicy` and `buildSecurityHeaders` with environment-validated exact sources.

- **Dynamic auth/account/checkout:** generate one CSPRNG nonce per request, put the same CSP value on the forwarded request headers (so Next can extract/apply the nonce) and the response, and force dynamic rendering. Never memoize a nonce.
- **Static marketing:** use report-only CSP. `buildContentSecurityPolicy` intentionally rejects enforcement until an approved Next.js App Router SRI spike/ADR proves a supported production path.
- **Development:** `unsafe-eval` is allowed only in development policy. `unsafe-inline` is never emitted.
- **Production HSTS:** add only after W00/W08 confirm all affected hosts are HTTPS-only. `includeSubDomains` also requires `confirmedSubdomainsHttpsOnly: true` after a full subdomain audit. Preload is blocked pending a separate ADR and domain audit.
- **Cross-origin:** retain COOP/CORP defaults but run Better Auth OAuth and Paddle checkout compatibility tests. COEP is intentionally omitted.
- **Permissions policy:** payment is disabled outside checkout routes. Checkout leaves the browser's payment default available so W16 can prove Paddle/Payment Request behaviour without a global wildcard; the embedded checkout must still use its reviewed iframe delegation and browser test.
- **Reporting:** W20 owns a same-origin CSP report endpoint and retention/redaction policy. Pass only its reviewed relative path to `buildContentSecurityPolicy`; `buildSecurityHeaders` derives the matching `Reporting-Endpoints` group from the built policy. Preview/production report-only mode fails closed without that endpoint. Do not collect full page URLs, form data or secrets.

Proxy matchers may skip static assets and speculative prefetch for performance, but they must not be treated as an authentication or authorisation boundary. Sensitive handlers still call `evaluateSensitiveRequest` and their internal guards.

## 3. Shared environment/config schema request

W01/W08 should own a validated schema for:

- one canonical production application origin and explicit preview/development origins;
- exact CSP connect/image/font/frame/form-action origins per environment;
- CSP mode/rollout class and same-origin reporting endpoint;
- explicit HSTS HTTPS-only/include-subdomains readiness flags;
- exact Paddle/Keygen API origins and outbound path prefixes;
- trusted proxy/IP-header configuration and the HMAC key version used to derive pseudonymous rate/audit network keys.

Origin arrays reject wildcards, credentials, paths, query, fragments and non-HTTPS values. Local HTTP is available only through the explicit `allowHttpLocalhost` development option. Secrets remain in the deployment secret store; none belong in client-exposed environment variables.

## 4. Sensitive route/action response request

Authentication, account, key reveal/rotation, device, billing, organisation mutation and signed-download handlers must:

1. reject prefetch through `evaluateSensitiveRequest`;
2. return all fields from the selected W07 response policy, including CDN/Vercel no-store headers;
3. opt into dynamic rendering and avoid `use cache`/cache tags for identity, entitlement, signed URL or secret data;
4. keep response bodies out of logging, analytics, replay/session-capture and Sentry breadcrumbs;
5. serialize only minimal DTO fields; never include a full key/recovery code/token in RSC props or `SecurityActionResult.data`;
6. map errors through `mapSecurityFailure` and the stable action/field states.

Public immutable download artefacts may retain content-addressed caching. The authenticated entitlement decision and signed-link response remain no-store. W18 consumes `download.issue` when creating a link/grant and `download.artifact_transfer` for each GET, HEAD and Range request; a Range request never bypasses signature, expiry, entitlement/grant, method or rate checks.

For `download.artifact_transfer`, derive the `resource` limiter subject from the signed grant identifier. Do not key that counter by the shared release/artefact hash, which would let one abusive client exhaust the budget for every authorised customer.

## 5. Distributed rate-limit adapter request

W08/W13/W20 should provide one shared `AtomicRateLimitStore` implementation. `consume(requests)` must check and increment the complete list in one transaction/script, return results in request order, use server time, set TTLs atomically, and fail closed on malformed/unavailable storage. No in-memory fallback is allowed in production/serverless deployments.

Derive account/email/network/resource subjects with a versioned HMAC and pass them through `asOpaqueRateLimitSubject`; do not put raw email, IP, licence, token or machine identity in a key. IPv6 network derivation must normalize representations and use an abuse-reviewed prefix (Better Auth defaults to `/64`). W20 should monitor denials and storage failures without logging key material.

## 6. Outbound connector request

Paddle/Keygen/vendor connectors call `validateExternalUrl`, resolve immediately, then call `validateResolvedExternalAddresses` with a reviewed IPv4/IPv6 public-address classifier. Use `OUTBOUND_REQUEST_REQUIREMENTS`: omit credentials, disable redirects, apply strict timeouts/body limits and revalidate any future approved redirect target. Pin exact API origins/path families; never accept a caller URL or broad wildcard.

Paddle checkout and customer-portal browser navigation uses `validateExternalHandoffUrl` with separate `paddle.checkout` and `paddle.portal` exact-origin/path policies from validated environment config. A valid URL for one purpose is not accepted for the other. This browser-handoff approval never authorises a server-side fetch.

## 7. Audit/logging request

W20 supplies `SecurityAuditSink` with protected append-only retention and access controls. Consumers construct events with `createAuditContext`; raw IP, email, User-Agent, full key, token, webhook payload and arbitrary errors are not accepted fields. Supplemental diagnostics pass through `redactForLogging`. Request IDs are generated server-side unless a trusted proxy boundary explicitly validates and marks an incoming ID as trusted.

The pre-launch decision for audit-sink outage behaviour must cover each high-consequence mutation. It cannot silently discard events.

## 8. CSP rollout and rendering impact

1. Start report-only in preview and production; collect/redact W20 reports and remove unexpected first-party violations.
2. Enforce nonce CSP on dynamic authentication/account routes after auth, OAuth and checkout browser tests pass.
3. Keep marketing report-only while static. A nonce would make it dynamic and remove static optimisation, ISR/PPR and CDN benefits.
4. Do not enable static enforcement through experimental SRI without an approved, current Next.js support spike and ADR.
5. Run a header/CSP scanner against preview and inspect the built HTML/RSC output. Never weaken directives to make a scanner/test green.

W20's public CSP report handler consumes `security.csp_report` using a pseudonymous network subject, enforces a small reviewed content type/body limit before parsing, applies retention/redaction, and never reflects submitted report fields.

## 9. Phase B checks currently pending

The P0 checkout contains no shared application/package/test/lint/build baseline. After W00 provides the named baseline, W07 must run W01's exact Node 26.8.1/npm 12.0.2 commands for TypeScript 7.0.2, oxlint 1.80.0 + oxlint-tsgolint 7.0.2001, unit/integration tests and Next 16.3.3 build. It must also inspect generated headers, static/dynamic routes, RSC/action payloads, source maps and logs. Isolated Phase A checks are recorded in the commit handoff and are not substitutes for those integrated gates.
