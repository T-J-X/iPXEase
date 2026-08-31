# W24 security and privacy audit

<!-- cspell:words CycloneDX IPXEASE ipxease pagehide PRIV pseudonymize Semgrep tsgolint -->

## Audit status

| Field                     | Value                                                                                                                                                       |
| ------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Packet                    | W24                                                                                                                                                         |
| Status                    | `phase_b_complete_findings_and_open_gates`                                                                                                                  |
| Phase A planning baseline | `275b000c155a097966ef8503d9f633d9c84f308a` (`P0`)                                                                                                           |
| Integrated candidate      | `6570e80a1aa471feca71cd2551d391c11934be38` (`I1`)                                                                                                           |
| Candidate parent          | `f6231209451e0e00113f434c49472feb3f79bdac`                                                                                                                  |
| Candidate subject         | `fix: degrade unavailable account dependencies`                                                                                                             |
| Candidate checkout        | Fresh disposable detached checkout at exact `I1`; tracked source remained clean                                                                             |
| Environment               | Local macOS 27.0 build 26A5421a, arm64; production build/server; fake vendor mode; no credentials, production data, deployment, email send, or vendor write |
| Standard                  | OWASP ASVS 5.0 Level 2, with selected higher-assurance recovery, secret, organisation, licensing, release, and operations checks                            |
| Review date               | 29 August 2026, Europe/London                                                                                                                               |
| Sole writable report path | `PXEase-Website/docs/reviews/W24-SECURITY-PRIVACY.md` (filesystem traceability only)                                                                        |
| Critical/high findings    | None                                                                                                                                                        |
| Medium findings           | Five                                                                                                                                                        |
| Low findings              | One                                                                                                                                                         |
| Urgent secret disclosure  | None; no suspected real secret was displayed or retained                                                                                                    |
| Common A1 assembly        | Ready; the candidate itself is not launch-ready                                                                                                             |

The review is complete for the source, local build, synthetic unit/contract fixtures, and credential-free local HTTP/browser surface available at `I1`. It is not an approval of a production deployment. Authentication, database, vendor, multi-tenant, and release runtimes are deliberately not configured in this candidate, so their live controls remain open even where source and fixture tests pass.

## Candidate and environment binding

### Identity

- `git rev-parse HEAD` in the disposable checkout returned exactly `6570e80a1aa471feca71cd2551d391c11934be38`.
- `git status --short --branch` returned only `## HEAD (no branch)` before the audit and after all tracked-source checks. Generated dependencies, coverage, build, scanner, and SBOM output stayed in the disposable checkout or `/tmp` and did not alter tracked candidate files.
- `git diff --check` passed. `I1` was never merged or rebased into the P0-rooted W24 report branch.
- The exact `package-lock.json` SHA-256 is `0790d4280a5532b01ba58a66608334b5195e61ea710259bd9a98c83c19e564a1`.
- The reviewed local server was started with an empty inherited environment plus only a minimal path, temporary directory, `NODE_ENV=production`, `PORT`, and `IPXEASE_VENDOR_MODE=fake`. No credential-bearing environment variable was supplied.

### Tool and dependency identities

| Tool/component             | Observed identity                                                                                          |
| -------------------------- | ---------------------------------------------------------------------------------------------------------- |
| macOS                      | 27.0, build 26A5421a, arm64                                                                                |
| Git                        | 2.55.0                                                                                                     |
| ripgrep                    | 15.2.0                                                                                                     |
| Node.js                    | 26.8.1                                                                                                     |
| npm                        | 12.0.2, bootstrapped in the disposable directory because the host-global npm was not the candidate version |
| Next.js                    | 16.3.3                                                                                                     |
| React / React DOM          | 19.2.8 / 19.2.8                                                                                            |
| TypeScript                 | 7.0.2                                                                                                      |
| Oxlint / type-aware plugin | 1.80.0 / `oxlint-tsgolint` 7.0.2001                                                                        |
| Better Auth / `auth`       | 1.7.2 / 1.7.2                                                                                              |
| Tailwind CSS               | 4.3.3                                                                                                      |
| React Email                | 6.9.3                                                                                                      |
| Vitest                     | 4.1.11                                                                                                     |
| Playwright                 | 1.62.1                                                                                                     |
| cspell                     | 10.1.1                                                                                                     |
| markdownlint-cli2          | 0.23.2, markdownlint 0.41.1                                                                                |
| CycloneDX npm generator    | 6.0.1, specification 1.6 output                                                                            |

The authoritative direct dependency versions match the owner-mandated stack. ESLint, `eslint-config-next`, `typescript-eslint`, and direct `@typescript-eslint/*` parser/plugin packages are absent from the exact lock.

### Environment differences and limitations

| Layer                   | Binding/result                                                                     |
| ----------------------- | ---------------------------------------------------------------------------------- |
| Source                  | Exact detached `I1`                                                                |
| Dependency graph        | Exact lock installed with Node 26.8.1 and npm 12.0.2                               |
| Build                   | Local Next.js 16.3.3 production build from exact `I1`                              |
| Browser/HTTP            | Local loopback production server from that build, Chromium 1.62.1, credential-free |
| Database                | No database URL, synthetic users, or organisation fixtures were connected          |
| Paddle/Keygen/Resend    | No credentials or sandbox connection; fake/unit fixtures only                      |
| Deployment/CDN/TLS      | No Vercel preview or production deployment supplied                                |
| Logs                    | Local server output only; no hosted logs, Sentry project, or analytics property    |
| Native/release artefact | No signed/notarised native candidate or object-store artefact supplied             |

## Scope and methodology

Phase A read the required architecture documents 01, 05–09, 11–13, and 15; W05, W07, and W13–W21 handoffs; the W24 workstream; threat/control sources; and the selected security skills and references in full. Phase B continued the frozen method and applied the available `review-swarm` lanes locally. No sub-agent interface was exposed, so reviewer independence remains an explicit open gate.

The source and build inventory contains 27 API route files, 39 page files, 16 Server Action files, and 223 test/spec files. Review covered:

- route, Server Action, RSC, prefetch, cache, origin, redirect, cookie, CSP, CORS, frame, source-map, browser storage, and error boundaries;
- registration, login, reset, passkey, TOTP, recovery, session, fresh-auth, MFA, and organisation contracts;
- principal, object, tenant, role, licence, device, invoice, download, and release authorisation paths;
- Paddle and Keygen raw-body, signature, freshness, environment, replay, duplicate, ordering, idempotency, retry, and reconciliation paths;
- secret/key/token propagation through source, build, HTML, RSC/client chunks, storage, logs, telemetry, email, and CI;
- outbound URL, redirect, TLS, DNS/private-address, body-bound, timeout, and fail-closed behaviour;
- dependency origin/integrity, lifecycle scripts, advisories, registry signatures, attestations, SBOM, action pinning, CI permissions, and preview lifecycle;
- privacy inventory, optional telemetry, support data, retention/deletion, audit, scheduler, and operational abuse boundaries.

No production exploit, denial of service, credential guessing, real email, vendor mutation, customer data access, or secret-value display was performed. Static proof was used for the shared download-rate defect instead of exhausting its counter.

## Evidence and reproducible commands

Evidence IDs below refer only to redacted observations in this report. Raw cookies, tokens, licence keys, signatures, payloads, personal data, and scanner matches are excluded.

| Evidence ID               | Scope                                                      | Safe result                                                                            |
| ------------------------- | ---------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| `W24-I1-BASE-001-SRC`     | Commit, parent, detached state, source diff                | Exact `I1`; no tracked candidate change                                                |
| `W24-I1-BASE-002-BUILD`   | Exact install/static/build/toolchain                       | PASS                                                                                   |
| `W24-I1-SURF-001-SRC`     | Route/page/Action/external-call inventory                  | 27 / 39 / 16; reconciled with build                                                    |
| `W24-I1-AUTHZ-001-TEST`   | Authn/authz/tenant/fresh-auth fixture corpus               | PASS at source/unit level; live actor matrix OPEN                                      |
| `W24-I1-WEB-001-HTTP`     | Credential-free route/method/origin/prefetch/header matrix | CSP and licence-reveal findings confirmed; other tested routes failed closed           |
| `W24-I1-WEB-002-BROWSER`  | Chromium DOM/network/storage/header sample                 | No external origin, cookie, local-storage, or session-storage use; enforced CSP absent |
| `W24-I1-PADDLE-001-TEST`  | Signature/raw-body/replay/order/idempotency fixtures       | PASS at unit level; sandbox/runtime OPEN                                               |
| `W24-I1-KEYGEN-001-TEST`  | Signature/SSRF/replay/idempotency/outage fixtures          | PASS at unit level; sandbox/runtime OPEN                                               |
| `W24-I1-REL-001-TEST`     | Manifest/grant/object/range/recall fixtures                | PASS at unit level; live artefact/runtime OPEN                                         |
| `W24-I1-SECRET-001-SRC`   | Foundation source scan                                     | PASS: 1,055 text files, zero hits                                                      |
| `W24-I1-SECRET-002-BUILD` | Foundation and stronger build scans                        | PASS: 1,307/1,302 text files, zero hits                                                |
| `W24-I1-SECRET-003-SRC`   | Release-workflow scanner against current tree              | FAIL: 35 synthetic test assignments in 12 files; zero production-source hits           |
| `W24-I1-SCA-001-DOC`      | npm audit/outdated/signatures/attestations/SBOM            | PASS                                                                                   |
| `W24-I1-PRIV-001-SRC`     | Telemetry, legal, retention, deletion, scheduler           | Telemetry off; legal/retention/deletion/runtime gates OPEN                             |

Commands actually run, with exact Node/npm paths selected in the disposable checkout, included:

```text
git rev-parse HEAD
git show -s --format='%H%n%P%n%cd%n%s' --date=iso-strict HEAD
git status --short --branch
git diff --check
npm ci
npm run check:static
npm run test:unit
npm run test:integration
npm run test:contract
npm run test:foundation
npm run test:coverage
npm run build
npm run bundle:assert
npm run security:secrets
npm run security:secrets:build
npm run security:sca
npm audit --audit-level=low
npm audit signatures
npm outdated --json
node scripts/quality/scan-secrets.mjs --path . --output /tmp/ipxease-w24-source-secret-scan.json
node scripts/quality/scan-secrets.mjs --path .next --output /tmp/ipxease-w24-build-secret-scan.json
cyclonedx-npm --output-file /tmp/ipxease-w24-sbom.cdx.json --output-format JSON --output-reproducible --spec-version 1.6 --validate
node scripts/quality/verify-sbom.mjs --sbom /tmp/ipxease-w24-sbom.cdx.json --output /tmp/ipxease-w24-sbom-verification.json
rg -n <review patterns> src tests scripts .github next.config.mjs
node --input-type=module <redacted local HTTP and Chromium matrix drivers>
```

The HTTP/browser drivers printed only route aliases, methods, status codes, byte counts, selected security headers, storage key counts, and external origin counts. They did not print response bodies, cookie values, input values, or secrets.

### Automated gate results

| Gate                                                                 | Result                                                                        |
| -------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| Exact install                                                        | PASS; 1,284 packages installed                                                |
| Format / Markdown / spelling / type-aware Oxlint / strict TypeScript | PASS                                                                          |
| Unit                                                                 | PASS; 205 files passed, one skipped; 2,199 tests passed, one intentional skip |
| Integration                                                          | PASS; 4 files, 12 tests                                                       |
| Contract                                                             | PASS; 3 files, 7 tests                                                        |
| Foundation                                                           | PASS; 5 tests                                                                 |
| Coverage                                                             | PASS; 91.54% statements, 87.84% branches, 96.53% functions, 93.35% lines      |
| Next production build                                                | PASS; Next.js 16.3.3                                                          |
| Route-aware bundle assertion                                         | PASS; 473 JavaScript files, 10,696,136 bytes                                  |
| Public browser source maps                                           | PASS; zero `.map` files under `.next/static`                                  |
| Source/build foundation secret scan                                  | PASS                                                                          |
| Release-workflow current-tree secret scan                            | FAIL; finding W24-M-003                                                       |
| npm audit / project SCA                                              | PASS; zero vulnerabilities at every severity                                  |
| npm outdated                                                         | PASS; empty result                                                            |
| Registry signatures                                                  | PASS; 1,284 verified signatures and 379 verified attestations                 |
| CycloneDX 1.6 SBOM verification                                      | PASS; 1,057 components, zero failures, zero metadata warnings                 |
| GitHub Action references                                             | PASS; every external action is pinned to a 40-character commit                |

## Finding register

### Critical findings

None.

### High findings

None.

### Medium findings

#### W24-M-001: Sensitive routes receive report-only CSP instead of the canonical enforced nonce policy

- **Severity/confidence:** Medium / high.
- **Location/endpoints:** `next.config.mjs:19`, `next.config.mjs:33`, `next.config.mjs:38`, and `next.config.mjs:124`; observed on `/login`, `/account`, `/account/licence`, `/support/contact`, and API responses. The unused canonical contract is `src/lib/security/INTEGRATION.md:20` and the builder is `src/lib/security/headers.ts:49`.
- **Attack precondition:** A separate HTML/script injection, compromised first-party dependency, or unsafe rendered content must exist. This audit did not find a practical injection primitive.
- **Reproduction/evidence:** Build and start exact `I1`, then request a dynamic auth/account route. `W24-I1-WEB-001-HTTP` and `W24-I1-WEB-002-BROWSER` observed `Content-Security-Policy-Report-Only`, no `Content-Security-Policy`, and the same global policy on public and sensitive routes. Source search found no production call to `buildContentSecurityPolicy` or `buildSecurityHeaders`; the local duplicate also permits `style-src 'unsafe-inline'` and has no reporting destination when `CSP_REPORT_URI` is absent.
- **Impact:** CSP cannot block an otherwise viable XSS on the highest-value routes, no per-request nonce is forwarded to Next, and report-only violations are unobserved by default. This removes a required ASVS Level 2 defence layer but is not, by itself, an XSS exploit.
- **Fix:** Apply the W07 canonical route-class builders at the root request boundary. Generate one CSPRNG nonce per dynamic auth/account/checkout request, forward and return the same enforced policy, keep static marketing report-only, remove the local policy copy and `unsafe-inline`, and configure the bounded same-origin reporting endpoint before relying on report-only rollout evidence.
- **Mapping:** ASVS 5 V3 and V13; CWE-693.
- **Launch effect:** Block enforcement-sensitive auth/account/checkout launch until fixed and browser-tested.

#### W24-M-002: Anonymous requests consume a release-wide download transfer budget before authentication

- **Severity/confidence:** Medium / high.
- **Location/endpoint:** `/api/releases/artifacts/[releaseId]`; `src/features/releases/http/artifact-download-handler.ts:220`, with authentication only at line 235; `src/features/releases/server/configured-download-handlers.ts:165`; policy at `src/lib/security/rate-limit.ts:168`. The required grant-scoped key is documented at `src/lib/security/INTEGRATION.md:58`.
- **Attack precondition:** Know a public release identifier and send repeated unauthenticated GET or HEAD requests. The identifier is intended to be public. No denial-of-service attempt was made.
- **Reproduction/evidence:** The complete source path in `W24-I1-REL-001-TEST` passes `releaseId` into `pseudonymizeRateLimitSubject("resource", resource)` before principal resolution, entitlement checks, cookie parsing, or grant validation. The resource counter is 600 requests per minute and is shared by every customer requesting that release.
- **Impact:** One abusive client, or distributed clients within their network budgets, can exhaust the release-wide resource counter and cause authorised customer GET, HEAD, and Range requests to receive rate-limit denials.
- **Fix:** Read the strict same-origin grant cookie before consuming the resource dimension and derive that dimension from a keyed digest or stable identifier of the signed grant, never the shared release/artefact identifier. Missing or malformed grants should fail without consuming an authorised customer's resource budget; retain network and global dimensions.
- **Mapping:** ASVS 5 V2, V4, and V8; CWE-770.
- **Launch effect:** Block customer artefact transfer until the keying and regression tests are corrected.

#### W24-M-003: The CI and release current-tree secret gate fails on committed synthetic tests

- **Severity/confidence:** Medium / high.
- **Location:** `.github/workflows/ci-fast.yml:180`, `.github/workflows/ci-release.yml:54`, and `scripts/quality/scan-secrets.mjs:70`.
- **Attack precondition:** None. Any supply-chain or release-evidence run at exact `I1` reaches the command after installation/build.
- **Reproduction/evidence:** `node scripts/quality/scan-secrets.mjs --path . --output /tmp/ipxease-w24-source-secret-scan.json` exited 1 with 35 `assigned-secret` findings across 12 test/fixture files. Safe classification found all 35 under tests or fixtures, zero in production source, and no suspected real secret. The workflow runs this exact command, while the separately named foundation source/build scanners pass.
- **Impact:** The published supply-chain and release workflows cannot reproduce a green current-tree secret gate. This invalidates that part of the integrated-gate claim and creates pressure to bypass the scanner during release; it is not evidence of secret disclosure.
- **Fix:** Establish a narrow, reviewed synthetic-placeholder convention recognised by the scanner, or refactor those test values to its accepted placeholder form. Keep production paths strict, add scanner self-tests proving real production assignments still fail, and rerun both workflows unchanged.
- **Mapping:** ASVS 5 V13 and V15.
- **Launch effect:** Block release-evidence acceptance until the exact workflow command passes without suppressing production coverage.

#### W24-M-004: Uninstalled licence-reveal composition throws before safe cache, error, and audit controls

- **Severity/confidence:** Medium / high.
- **Location/endpoint:** `POST /api/licensing/reveal`; `src/app/api/licensing/reveal/route.ts:6`, `src/features/licensing/server/licence-reveal-route.ts:21`, and `src/features/licensing/server/licensing-http-runtime.ts:22`.
- **Attack precondition:** Any network caller can send a POST while the licensing HTTP runtime is uninstalled; authentication and origin checks are not reached.
- **Reproduction/evidence:** In the exact local production build, a same-origin empty-JSON POST returned an empty 500 response with no route-local `Cache-Control`. Local server output recorded an internal stack for the uninstalled runtime. Adjacent auth, billing, Keygen, release, native, scheduler, and readiness surfaces returned controlled no-store 404/503 responses. No secret or stack was returned to the client.
- **Impact:** The bearer-like key-reveal boundary is unavailable, emits no safe request reference or security audit decision, lacks its required private no-store response policy, and creates unauthenticated exception/log noise. No key exposure was observed.
- **Fix:** Make unavailable composition an explicit result or catch it at the route boundary before dereferencing the runtime. Return the canonical typed 503 problem with the complete licence-secret no-store/referrer/robots/CDN policy and a safe request ID; emit only a classified redacted operational event when a sink exists. Add an actual uninstalled-route regression test rather than mocking the delegate.
- **Mapping:** ASVS 5 V3, V4, and V16; CWE-703.
- **Launch effect:** Block enabling licence reveal until fixed and tested through the built route.

#### W24-M-005: Browser CI validates a synthetic fixture, not the integrated website candidate

- **Severity/confidence:** Medium / high.
- **Location:** `tests/foundation/config/playwright.config.ts:6` and line 55; fixture declaration at `tests/foundation/fixtures/site/server.mjs:48`; CI invocations at `.github/workflows/ci-fast.yml:144`, `.github/workflows/ci-full.yml:100`, and `.github/workflows/ci-full.yml:138`; limitation documented at `tests/foundation/README.md:157`.
- **Attack precondition:** A security, cache, redirect, secret-serialization, or CSP regression exists on an actual Next route. CI then runs normally.
- **Reproduction/evidence:** No CI job sets `PLAYWRIGHT_BASE_URL`, so Playwright starts the synthetic fixture. Its page explicitly says it does not stand in for a product route. The fixture-only checks passed while the independent live-candidate browser matrix immediately observed W24-M-001. Existing fixture specs also assert fixture-specific headings and `__quality__` routes, so merely pointing them at the candidate is insufficient.
- **Impact:** The reported multi-engine Axe/keyboard/visual results cannot detect security or privacy regressions in integrated auth, account, RSC, prefetch, cache, header, or error behaviour.
- **Fix:** Build and start the exact candidate in CI, set the test base URL to that process, and add product-route security/browser assertions with fake vendors and synthetic identities. Retain the fixture only as a browser-installation/harness proof and label its evidence separately.
- **Mapping:** ASVS 5 V3, V4, and V15.
- **Launch effect:** Block treating browser CI as candidate evidence until an integrated suite runs.

### Low findings

#### W24-L-001: One flag enables HSTS for all subdomains without the required subdomain audit proof

- **Severity/confidence:** Low / high.
- **Location:** `next.config.mjs:72`; canonical guard at `src/lib/security/headers.ts:29`.
- **Attack precondition:** A deployer sets `IPXEASE_ENABLE_HSTS=true` while any affected subdomain is not HTTPS-only.
- **Reproduction/evidence:** The local header copy always emits `max-age=31536000; includeSubDomains` for that single flag. The canonical builder requires separate `confirmedHttpsOnly` and `confirmedSubdomainsHttpsOnly` evidence. HSTS was not enabled in the audited local environment.
- **Impact:** Browsers can be instructed to force HTTPS for an unaudited subdomain for one year, causing avoidable availability or compatibility failure. No active deployment impact was demonstrated.
- **Fix:** Remove the duplicate flag path and use the validated canonical builder with separate HTTPS-only and subdomain-audit approvals. Keep preload separately blocked.
- **Mapping:** ASVS 5 V12 and V13; CWE-16.
- **Launch effect:** Resolve before enabling production HSTS; it does not block the credential-free local candidate by itself.

## Passed controls

The following passes are limited to the recorded `I1` source/build/fake environment:

- Exact dependency lock, registry origins, integrity metadata, direct version policy, action commit pinning, npm advisory state, signatures, attestations, and CycloneDX verification passed. No vulnerable or stale package was reported on 29 August 2026.
- The installed graph contains no direct Git dependency and permits only the reviewed package lifecycle scripts declared by the lock policy. The release SBOM verifier found no missing component metadata warning.
- Foundation source and build secret scans passed, the stronger build scan found zero high-confidence hit, browser source maps were absent, and no production-source hit was found while classifying W24-M-003.
- Login, account, support-contact, auth callback, recovery-code, billing, release, native, webhook, health, and scheduler sample responses were inspected. Sensitive pages were private/no-store; prefetch to `/account` was rejected no-store; native routes returned empty private 404 responses; no cross-origin CORS grant was observed.
- The auth, billing, release, Keygen webhook, native, scheduler, and readiness seams that were not configured failed closed with controlled 404/503 responses. W24-M-004 is the sole reproduced unhandled API composition path.
- Chromium visits to `/`, `/login`, `/account`, `/account/licence`, and `/support/contact` produced no external-origin request and no local-storage, session-storage, or JavaScript-readable cookie entry. Telemetry and Sentry are not mounted or initialised in production source.
- Structured logging uses an allowlisted record, Sentry options default off with collection disabled, and event scrubbing reconstructs an allowlisted event rather than forwarding raw errors, request data, user data, breadcrumbs, or arbitrary extras.
- React structured-data serialization escapes HTML-significant characters. No other production `dangerouslySetInnerHTML`, `eval`, `new Function`, `document.write`, or caller-controlled server fetch was found.
- Keygen is the only production server fetch path. Source and fixtures enforce an exact API origin/path family, disabled redirects, bounded timeout/body, DNS/public-address validation, TLS, omitted credentials, and signed response verification.
- Paddle and Keygen webhook source/fixtures use bounded raw bytes, signature freshness and environment binding, body digests, duplicate/conflict handling, durable receipts, and asynchronous projection/reconciliation. Live vendor behaviour remains open.
- Source/fixture authorisation derives principals server-side and rechecks tenant membership, role, object ownership/assignment, entitlement, fresh authentication, MFA, origin, prefetch, rate, and audit boundaries. No client role/owner/entitlement authority or direct action-to-database shortcut was found. Live malicious multi-user evidence remains open.
- Full licence and recovery material is absent from initial props and build scans. Client reveal controls use immediate ephemeral state, bounded response reads, no-store fetches, strict response-policy checks, visibility/pagehide masking, no persistence, and explicit clipboard interaction.
- Release fixtures bind manifest, public state, entitlement, user/organisation/session grant scope, object key/version, digest, size, content type, HEAD/Range reservations, pause/recall, and audit. The grant token is HttpOnly and omitted from action/RSC data.
- Native OAuth/API routes remain disabled with private no-store 404 responses. No embedded client secret or enabled public-client path was found.

## ASVS 5 Level 2 coverage

| ASVS chapter                            | Status        | Evidence/limit                                                                                          |
| --------------------------------------- | ------------- | ------------------------------------------------------------------------------------------------------- |
| V1 Encoding and Sanitization            | PASS          | Source patterns, React/JSON/email/log validation, complete tests                                        |
| V2 Validation and Business Logic        | PARTIAL       | Source/fixture state machines pass; live DB/vendor/race matrix OPEN; W24-M-002                          |
| V3 Web Frontend Security                | FAIL          | Live headers/cache/storage sampled; W24-M-001 and W24-M-005                                             |
| V4 API and Web Service                  | PARTIAL       | Complete route inventory and credential-free matrix; live actor/vendor APIs OPEN; W24-M-004             |
| V5 File Handling                        | PARTIAL       | Release artefact source/fixtures pass; signed object-store candidate OPEN                               |
| V6 Authentication                       | OPEN          | Better Auth source/fixtures pass; installed registration/login/passkey/TOTP flow unavailable            |
| V7 Session Management                   | OPEN          | Rotation/revocation/freshness source/fixtures pass; concurrent real sessions unavailable                |
| V8 Authorization                        | OPEN          | Source and malicious fixture tests pass; connected U-A/U-B and O-A/O-B matrix unavailable               |
| V9 Self-contained Tokens                | PARTIAL       | Purpose/type/expiry tests pass; deployed token/cookie lifecycle OPEN                                    |
| V10 OAuth and OIDC                      | PASS disabled | Native public-client path is fail-closed; enabled PKCE/OIDC evidence remains a future gate              |
| V11 Cryptography                        | PARTIAL       | CSPRNG/digest/signature source and vectors pass; production key custody/rotation OPEN                   |
| V12 Secure Communication                | OPEN          | Outbound client policy reviewed; deployment TLS/HSTS/vendor network evidence unavailable; W24-L-001     |
| V13 Configuration                       | FAIL          | Exact local config reviewed; W24-M-001, W24-M-003, and W24-L-001; hosted controls OPEN                  |
| V14 Data Protection                     | OPEN          | Local propagation/telemetry checks pass; legal, retention, deletion, backup and processor evidence OPEN |
| V15 Secure Coding and Architecture      | FAIL          | SCA/SBOM/action pins pass; W24-M-003 and W24-M-005                                                      |
| V16 Security Logging and Error Handling | PARTIAL       | Redaction/fault fixtures pass; hosted sink/retention OPEN; W24-M-004                                    |
| V17 WebRTC                              | N/A verified  | No WebRTC surface or dependency found                                                                   |

## Residual, manual, privacy, and vendor risks

- The production auth application and Better Auth HTTP runtime are not installed. Registration/login/recovery/session endpoints therefore cannot prove enumeration parity, live rate storage, cookie rotation, concurrent revocation, passkey downgrade resistance, or fresh-MFA behaviour.
- Billing, licensing, release, organisation infrastructure, scheduler drainer, and support delivery are absent or unavailable. A connected synthetic database and actors `U-A`, `U-B`, `O-A`, and `O-B` were not supplied, so the complete live BOLA/tenant/race matrix is OPEN despite passing source/fixture controls.
- The Keygen and Paddle fixtures are comprehensive, but official sandbox signatures, raw-body delivery, duplicate/reordered events, ambiguous timeout, catalogue drift, reconciliation, and vendor-account/environment binding require authorised sandbox evidence.
- The candidate's privacy notice is still draft at `src/content/legal.ts:62`; Better Auth account deletion is disabled at `src/features/auth/server/better-auth-runtime.ts:217`; retention job kinds exist in `src/db/schema/operations.ts:97`, but no cleanup handler is implemented and scheduler dependencies return `null` at `src/lib/observability/scheduler-dependencies.server.ts:3`. Account export, deletion propagation, audit access, data retention, legal basis, processor/DPA, backup/PITR, and restore evidence are launch gates.
- Sentry and public analytics are off, which prevents current leakage. Any future activation requires owner privacy/data-residency approval, route-scoped mounting, hosted event inspection, source-map custody, and retention/deletion evidence.
- Production Vercel/Neon permissions, preview protection/noindex, environment scopes, log access, CDN cache behaviour, TLS, secret stores, database roles/RLS posture, encryption, backup retention, and cleanup were not available for read-only verification.
- Real Safari/macOS/iOS passkey, cookie, download, history, browser-chrome, and clipboard behaviour; Firefox/WebKit parity; physical keyboard/VoiceOver; and no-JavaScript product-route behaviour require manual evidence. The local browser sample used Chromium only.
- Release signing, notarisation, appcast, malware scanning, immutable object/version retention, signed URL delivery, pause/recall propagation, and installed-app identity require the native/release pipeline and a non-production artefact.
- The local host did not provide TruffleHog, Gitleaks, OSV Scanner, Semgrep, or ZAP. Current source/build and npm advisory checks were reproduced; the supplied Git-history scan was not independently rerun. No finding is inferred from tool absence.
- An independent read-only reviewer remains required. The available review-swarm method was applied through four local lenses, but reviewer independence is not claimed.

## Launch blockers and decision

The candidate is **not launch-ready**. Required blockers are:

1. Remediate and regression-test W24-M-001 through W24-M-005. Resolve W24-L-001 before production HSTS is enabled.
2. Install and bind the production auth, organisation, billing, licensing, release, support, audit, rate-limit, scheduler, database, and vendor adapters without weakening their fail-closed contracts; readiness must then become healthy.
3. Run the complete synthetic multi-user/multi-organisation direct route and Server Action matrix, including stale sessions, role changes, object swaps, fresh-auth/MFA, rate-store outage, audit outage, prefetch, origin, and CORS cases.
4. Complete Paddle and Keygen authorised sandbox fixtures and reconciliation; complete signed artefact/object-store/download/pause/recall evidence.
5. Approve privacy/legal terms and implement/test retention, deletion/export, backup/restore, processor, audit-access, and support/admin controls.
6. Run integrated candidate browser checks on Chromium, Firefox, WebKit, real Safari/macOS/iOS, and no-JavaScript paths; verify preview/CDN/TLS/source-map/log/telemetry controls.
7. Obtain an independent read-only review and rerun affected W24 evidence on the exact remediation candidate.

No P0/P1, critical/high issue, suspected real secret, production exposure, or candidate-invalidating identity mismatch was found. No urgent disclosure was required. The report is ready for common A1 assembly and W28 remediation intake, with medium findings ordered: enforced CSP, grant-scoped transfer throttling, reproducible secret-scan CI, safe licence-reveal composition, and integrated browser CI.

## Handoff

- **Candidate:** `6570e80a1aa471feca71cd2551d391c11934be38` in a clean detached disposable checkout.
- **Report:** `PXEase-Website/docs/reviews/W24-SECURITY-PRIVACY.md` on the P0-rooted W24 report branch only.
- **Evidence posture:** Safe source/build/fake/local commands; no production or vendor writes; no secret values retained.
- **Findings:** Zero critical, zero high, five medium, one low.
- **Passed controls:** Exact static/test/build/bundle/SCA/SBOM/signature/source-build secret gates plus the source/fixture and credential-free runtime controls listed above.
- **Urgent disclosure:** None.
- **Residual gates:** Live auth/database/tenant/vendor/release/deployment/privacy/manual/independent evidence remains OPEN.
- **A1/W28:** Ready for assembly and remediation intake; not a launch approval.
