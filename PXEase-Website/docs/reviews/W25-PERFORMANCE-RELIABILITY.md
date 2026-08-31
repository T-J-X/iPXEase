# W25 performance and reliability audit

<!-- cspell:words arm64 autovacuum backoff bodyBytes cgroup Chromium clickability cooldown CrUX Cumulative diskimage distro dotenv dtos EventTiming FCP gzip GSAP HTMLImageElement idempotency idempotent ingress IPXEASE KiB lighthouserc longtask macOS medians MiB MQL nomodule NOJS overcounts oxlint Paddle percentile Playwright Postgres presigner presigning pseudonymize qldnwsds Resend RSC smaxage SQLSTATE SSEKMS tsgolint Turbopack unfetched unmount WOFF WebPageTest -->

## Audit control

| Field                          | Value                                                                      |
| ------------------------------ | -------------------------------------------------------------------------- |
| Packet                         | W25                                                                        |
| Status                         | `phase_b_complete_ready_for_a1`                                            |
| Release decision               | **BLOCK**                                                                  |
| Planning baseline              | `275b000c155a097966ef8503d9f633d9c84f308a`                                 |
| Immutable integrated candidate | `6570e80a1aa471feca71cd2551d391c11934be38`                                 |
| Candidate tree                 | `dc66f99a492dd24e9c742614b54ff9e533ce45ee`                                 |
| Candidate checkout             | Fresh detached disposable worktree at the exact candidate commit           |
| Candidate mutation             | None; source worktree remained clean                                       |
| Report branch                  | `codex/website-w25-performance-reliability` (task-coordination identifier) |
| Audit date                     | 29 August 2026, Europe/London                                              |
| Canonical product/app name     | `IPXEase`                                                                  |
| Authority                      | Read-only audit; this report is W25's only writable repository path        |

`PASS` means the named check ran under the recorded conditions and met the stated
contract. `FAIL` means it ran and did not. `OPEN` means representative evidence was
unavailable or the candidate cannot exercise the path. A local synthetic pass is not
a production-capacity or field-telemetry claim.

## Decision summary

The candidate is not ready to release. Five high-severity launch blockers remain:

1. The production server composition root is absent. Billing, licensing,
   authentication and release/download seams are left uninstalled or return constant
   `null`; this fails independently of credentials and makes the principal operational
   paths unavailable.
2. Paddle webhook ingress measures the five-second acknowledgement budget only after
   awaited work settles. It has no deadline, cancellation or commit fence, so a
   never-settling verifier or receipt write can hold the request forever and late work
   can contradict a returned timeout.
3. The frozen simulated-mobile Lighthouse profile repeatedly misses the inherited
   tighter lab LCP gates on every measured marketing route and on the account route.
   The public field objective is not proven because no CrUX/RUM population exists.
4. Recovery-code regeneration can consume and rotate the one-time server ceremony
   without a client deadline; backgrounding or unmounting deliberately discards a late
   success, leaving the old codes invalid and the replacement set unseen.
5. Keygen webhook ingress performs the bounded one-megabyte body read, signature check
   and JSON/schema work before rate limiting. Invalid signatures exit without consuming
   any limiter, leaving a public resource-amplification path.

Current Chromium cold initial JavaScript **passes** the 153,600-byte public-route
target. A deterministic gzip-9 manifest method overcounts an unfetched legacy
`nomodule` polyfill; that is an accounting/enforcement defect, not a current-browser
transfer failure. The 45,442-byte gzip-9 Home Boot Signal/GSAP chunk is lazy,
Home-only and explicitly excluded from initial-route totals.

## Candidate, environment and profiles

### Identity and dependency lock

| Evidence                    | Result                                                             |
| --------------------------- | ------------------------------------------------------------------ |
| `git rev-parse HEAD`        | `6570e80a1aa471feca71cd2551d391c11934be38`                         |
| `git rev-parse HEAD^{tree}` | `dc66f99a492dd24e9c742614b54ff9e533ce45ee`                         |
| `package.json` SHA-256      | `2b5377668257113015ed203e9fc1b3d12b76e64285630c89a0a3034953b9a12d` |
| `package-lock.json` SHA-256 | `0790d4280a5532b01ba58a66608334b5195e61ea710259bd9a98c83c19e564a1` |
| Lock freshness check        | `npm outdated --json` returned `{}` on 29 August 2026              |
| SCA                         | PASS, zero findings                                                |

The exact owner-mandated shared stack was present: Node.js 26.8.1, npm 12.0.2,
Next.js 16.3.3, React/React DOM 19.2.8, Tailwind CSS 4.3.3, TypeScript 7.0.2,
`oxlint` 1.80.0, `oxlint-tsgolint` 7.0.2001, `better-auth`/`auth` 1.7.2,
`react-email` 6.9.3 and `server-only` 0.0.1. ESLint and direct TypeScript-ESLint
packages were intentionally absent. No dependency was changed.

### Host and runtime binding

| Dimension                   | Value                                                                               |
| --------------------------- | ----------------------------------------------------------------------------------- |
| Host                        | macOS 27.0 build 26A5421a, arm64                                                    |
| Browser                     | Playwright 1.62.1, Chromium 151.0.7922.34                                           |
| Lighthouse                  | 13.4.1                                                                              |
| Server                      | Local production build, loopback HTTP                                               |
| Vendor mode                 | `IPXEASE_VENDOR_MODE=fake`                                                          |
| Deployment environment      | `test`                                                                              |
| Data classification         | synthetic-only                                                                      |
| Credentials/external writes | None; no email, vendor, storage, deployment or production-data writes               |
| Cache state                 | New browser context per cold run; cache disabled during transfer and trace sampling |

### Performance profiles

Two Lighthouse profiles were deliberately kept separate:

- **Frozen simulated mobile:** Lighthouse navigation with simulated slow mobile,
  inherited by the Phase A method and used for the lab budget decision.
- **Applied DevTools mobile:** the same nominal network/CPU values applied through
  Chromium DevTools, retained as a sensitivity check. It is not averaged with the
  simulated result.

Runtime observations used fresh Chromium contexts, a 390-by-844 mobile viewport,
network/CPU throttling matching the applied profile, `PerformanceObserver` for LCP,
CLS and long tasks, and repeated route visits. Wide-motion checks used 1440-by-1200.
Memory navigation checks ran with forced garbage collection only to make directionality
easier to compare; they are not production heap-size claims.

Official current guidance reviewed for interpretation included Chrome Core Web
Vitals/Lighthouse, Next.js 16 App Router and bundle guidance, React 19 rendering,
GSAP ScrollTrigger cleanup, PostgreSQL/Neon pooling, Paddle webhook and sync guidance,
and the installed web-quality and review methodology. WebPageTest and hosted preview
telemetry were unavailable, so no external synthetic or real-user result is claimed.

## Methodology and evidence scope

The audit combined:

- deterministic production builds and build-output/route-manifest inspection;
- browser-observed response-body and encoded-transfer bytes by route;
- repeated Lighthouse runs, browser performance entries, long tasks, CLS and runtime
  error capture;
- no-JavaScript, reduced-motion, absent-observer and failed-lazy-chunk fault checks;
- navigation/unmount cycles with DOM node, event-listener, heap and ScrollTrigger
  counts;
- cache/header inspection and bounded serial/concurrent endpoint probes;
- source tracing of runtime composition, request deadlines, retries, leases,
  idempotency, reconciliation, database pool limits and readiness;
- injected never-settling adapters and focused synthetic fault/unit suites; and
- read-only lock/version, secret, SCA and build-tool compatibility checks.

W00 supplied the integrated green-gate totals for the same candidate: 2,199 unit tests
plus one intentional skip, integration 12/12, contract 7/7, foundation 5/5, stock
coverage 91.53% statements / 87.84% branches / 96.49% functions / 93.35% lines,
Next build, route isolation, browser accessibility/keyboard 21 passes plus one expected
no-JavaScript skip, source/build secret scans and SCA zero. W25 did not rerun or
relabel those programme totals. W25 independently ran 66 focused files / 992 tests,
all passing, including 13 fault-oriented files / 251 tests.

## Build, route bundles and assets

### Build and route isolation

The normal Next.js 16.3.3 Turbopack production build passed repeatedly in about 2.8
seconds and generated all 30 static pages. GSAP/ScrollTrigger was absent from non-Home
initial routes. The Home motion implementation remained a single separately requested
lazy chunk.

### Current-browser cold initial transfer

`bodyBytes` is decoded response body size. `transferBytes` includes observed HTTP
transfer overhead. Byte variance was zero across repeated cold contexts.

| Route       | Runs | Initial JS bodyBytes | Initial JS transferBytes | Route CSS transferBytes | 153,600-byte target       |
| ----------- | ---: | -------------------: | -----------------------: | ----------------------: | ------------------------- |
| `/`         |    5 |              145,492 |                  148,192 |                  23,990 | PASS                      |
| `/product`  |    5 |              149,222 |                  151,922 |                  28,048 | PASS                      |
| `/workflow` |    5 |              149,227 |                  151,927 |                  28,048 | PASS                      |
| `/pricing`  |    5 |              143,633 |                  146,033 |                  26,534 | PASS                      |
| `/business` |    3 |              143,646 |                  146,046 |                  26,534 | PASS                      |
| `/security` |    3 |              147,969 |                  150,669 |                  25,793 | PASS                      |
| `/support`  |    3 |              147,978 |                  150,678 |                  25,793 | PASS                      |
| `/download` |    3 |              143,343 |                  145,743 |                  23,990 | PASS                      |
| `/account`  |    5 |              145,252 |                  147,952 |                  23,990 | Not a public-route budget |
| `/login`    |    3 |              172,884 |                  176,484 |                  23,990 | Not a public-route budget |

Observed content encoding did not push any public route over the target. No initial
font or image request was present. Product and workflow have only 1,678 and 1,673 bytes
of transfer headroom respectively, so the pass should stay continuously enforced.

### Deterministic manifest accounting contrast

The Phase A gzip-9 union of route-manifest files produced these exact cold-initial
totals:

| Route       | gzip-9 manifest bytes | 153,600 target | 184,320 hard review |
| ----------- | --------------------: | -------------- | ------------------- |
| `/`         |               184,782 | Over           | Over by 462         |
| `/product`  |               188,510 | Over           | Over by 4,190       |
| `/workflow` |               188,516 | Over           | Over by 4,196       |
| `/pricing`  |               182,924 | Over           | Under               |
| `/business` |               182,937 | Over           | Under               |
| `/security` |               187,260 | Over           | Over by 2,940       |
| `/support`  |               187,269 | Over           | Over by 2,949       |

The discrepancy is the legacy `static/chunks/0cz1d0mv5g_q7.js` polyfill: 112,594 raw
bytes / 39,373 gzip-9 bytes. It appears in HTML as a `nomodule` script, is included by
the manifest union, and was not requested by Chromium 151. Removing its 39,373 bytes
from the manifest accounting reconciles the result directionally with the measured
current-browser pass. This is finding W25-009: the policy tool must model current and
legacy browser costs explicitly and enforce both thresholds rather than presenting an
overcount as current-browser initial JavaScript.

### Lazy Home Boot Signal

The Home-only lazy chunk `static/chunks/0qldnwsds7qog.js` measured 118,077 raw bytes,
45,442 gzip-9 bytes, 45,579 browser body bytes and 45,879 transfer bytes. It was not
requested during cold initial route capture and is excluded from every initial total
above. It loaded only after the Home narrative became eligible. No auth, account or
other marketing route requested GSAP.

### Fonts and hero media

The installed font packages contain the intended variable subsets at 30,092 and
23,128 bytes (53,220 bytes combined, below the 110 KiB budget), but no source import
or emitted WOFF/WOFF2 asset wires them into the production build. Chromium reported
only local fallback faces and transferred zero font bytes. CLS remained zero, but the
refined typography is absent rather than proven within budget; see W25-010.

Marketing above-fold imagery is CSS/vector/UI composition in this candidate. No hero
image request was emitted, so the 250 KiB transfer budget passes as zero transfer but
does not validate a future photographic asset or crop.

## Core Web Vitals and interaction evidence

### Frozen simulated-mobile Lighthouse

Each cell lists the three exact LCP runs, median and range. CLS was 0 in every run.

| Route       | LCP runs (ms)                | Median (ms) | Range (ms) | TBT median (ms) | Inherited lab gate | Result |
| ----------- | ---------------------------- | ----------: | ---------: | --------------: | ------------------ | ------ |
| `/`         | 2470.569, 2469.476, 2475.237 |    2470.569 |      5.761 |          13.691 | marketing <1800 ms | FAIL   |
| `/product`  | 2480.634, 2473.792, 2469.876 |    2473.792 |     10.758 |           7.500 | marketing <1800 ms | FAIL   |
| `/workflow` | 2457.556, 2306.021, 2472.590 |    2457.556 |    166.569 |           1.000 | marketing <1800 ms | FAIL   |
| `/pricing`  | 2467.609, 2456.399, 2465.665 |    2465.665 |     11.210 |          12.000 | marketing <1800 ms | FAIL   |
| `/account`  | 2314.396, 2312.592, 2300.301 |    2312.592 |     14.095 |           8.102 | account <2200 ms   | FAIL   |

Marketing medians remain under the 2.5-second field objective, but lab results cannot
substitute for p75 field LCP. Workflow's 166.569 ms spread is retained as uncertain
variance rather than cherry-picked away.

### Applied DevTools sensitivity profile

| Route      | LCP runs (ms)                | Median (ms) | Range (ms) | TBT median (ms) | CLS |
| ---------- | ---------------------------- | ----------: | ---------: | --------------: | --: |
| `/`        | 1675.167, 1571.950, 1593.256 |    1593.256 |    103.217 |          20.452 |   0 |
| `/account` | 1601.222, 1620.838, 1604.268 |    1604.268 |     19.616 |          16.586 |   0 |

These runs pass the tighter LCP gates and demonstrate profile sensitivity. They do not
cancel the frozen simulated-profile failure. The highest-value next step is to reduce
critical render delay and then repeat both profiles on a production-like preview,
retaining server timing and LCP element attribution.

### Browser runtime samples

Five applied-profile samples per route produced:

| Route       | LCP median (ms) | LCP range (ms) | CLS | Maximum long-task median (ms) | Maximum long-task range (ms) |
| ----------- | --------------: | -------------: | --: | ----------------------------: | ---------------------------: |
| `/`         |            1552 |      1532–1572 |   0 |                            68 |                       64–120 |
| `/product`  |            1480 |      1476–1508 |   0 |                            70 |    retained in raw trace set |
| `/workflow` |            1504 |      1472–1516 |   0 |                            72 |    retained in raw trace set |
| `/pricing`  |            1460 |      1448–1512 |   0 |                            74 |    retained in raw trace set |
| `/account`  |            1552 |      1540–1568 |   0 |                            59 |    retained in raw trace set |

No page/runtime exception occurred. Mobile menu interactions emitted no `EventTiming`
entry at or above the browser's 16 ms diagnostic threshold; this is recorded as
`<16 ms`, not as zero and not as field INP. Authenticated form and entitlement action
INP remain OPEN because the production composition is unavailable.

No CrUX or project RUM population was available. Field p75 LCP, INP and CLS therefore
remain OPEN, even though synthetic CLS and lab responsiveness were good.

## Rendering, degradation and navigation lifetime

### No JavaScript and animation faults

At 320-by-568 and 1440-by-900, the nine expected-200 routes plus a true 404 rendered
visible, scrollable content with zero horizontal overflow when JavaScript was disabled.
The account route rendered its bounded degraded state rather than a blank shell.

The Home narrative also remained complete under each fault:

| Fault                              | Result                                                                             |
| ---------------------------------- | ---------------------------------------------------------------------------------- |
| `prefers-reduced-motion: reduce`   | PASS; static final state, four product stages visible, lazy GSAP chunk absent      |
| `IntersectionObserver` unavailable | PASS; static final state, four stages visible, lazy chunk absent                   |
| Lazy motion chunk aborted          | PASS; static content retained; only expected resource-load console errors          |
| Wide eligible viewport             | PASS; lazy chunk requested, `wide` mode, exactly one owned pin, all stages visible |

No trigger-created product field was blank in these cases.

### Account ceremony and failed-action lifetime

Recovery-code replacement has no caller-owned deadline or abort signal. The UI marks a
ceremony active, awaits preparation and the one-time reveal, then uses a version check
to discard a result after backgrounding or unmounting
(`src/components/account/recovery-codes-control.tsx:55-65`, `:87-93` and `:125-192`).
The client fetch itself has no signal or deadline
(`src/features/auth/public/recovery-codes.client.ts:35-80`). The server consumes the
ceremony and calls the identity provider to regenerate codes before the HTTP response
is delivered (`src/features/auth/server/create-auth-application.ts:1194-1212`).

The integrated regression test deliberately proves the late-result branch: begin the
reveal, background the page, resolve new codes, and assert that the replacement value
is absent while the Generate button returns. The test passes, but the behaviour is the
reliability defect W25-011: the previous set may already be invalid while no definitive
replacement outcome remains in the UI.

The shared account action form also calls `router.refresh()` for every ordinary error
and conflict (`src/components/account/account-action-form.tsx:87-99`). On billing this
reissues profile plus four parallel dependency reads. The integrated test explicitly
expects two refreshes for one conflict and one unavailable result. This is W25-014;
failed requests should not automatically amplify an outage unless the producer marks
the result as requiring authoritative reconciliation.

### Navigation listener retention

Twelve forced-GC Home → product → Home cycles at 1440-by-1200 produced:

- initial Home: heap 3.17 MiB, 922 nodes, 338 listeners, one owned pin;
- after the first cycle: 380 listeners;
- cycles 2–12: exactly five additional listeners per cycle;
- final Home: heap 5.53 MiB, 930 nodes, 435 listeners, one owned pin.

DOM nodes and ScrollTrigger pin count remained stable, but browser-retained listeners
did not. A product ↔ workflow control stabilized at 350/358 listeners after its first
navigation. The source creates one GSAP match-media context with five media conditions
and calls `media.revert()` on cleanup. The exact +5 slope strongly attributes the
retention to those media-query listeners; see W25-004. Heap growth alone is not used
as the finding because forced-GC heap samples are noisy.

## Server rendering, cache and endpoint evidence

Static marketing assets returned immutable cache headers and repeat requests changed
from cache miss to HIT. Pricing, business, authentication and account responses were
private/no-store. The true 404 was no-store. No account DTO/RSC secret was found in
captured payloads, but representative authenticated data was unavailable.

Serial results are ten requests; concurrent results are one burst of twenty loopback
requests. These are responsiveness checks only, not load tests or capacity evidence.

| Endpoint/path                  | Status | Serial median / p95 / range (ms) | Concurrent-20 p95 (ms) | Interpretation                |
| ------------------------------ | -----: | -------------------------------- | ---------------------: | ----------------------------- |
| `/api/health/live`             |    200 | 2.6 / 25.3 / 2.2–25.3            |                   11.8 | Process live                  |
| `/api/health/ready`            |    503 | 2.3 / 3.1 / 2.0–3.1              |                   11.0 | No database, correctly closed |
| `/api/public/pricing`          |    503 | 2.1 / 2.8 / 1.9–2.8              |                    8.5 | Billing runtime absent        |
| `/api/public/releases/current` |    200 | 1.9 / 2.9 / 0.6–2.9              |                    6.2 | Bounded prelaunch response    |
| `/api/webhooks/keygen`         |    503 | 2.1 / 6.6 / 2.0–6.6              |                    6.3 | Licensing runtime absent      |
| `/api/webhooks/paddle`         |    503 | 1.9 / 3.7 / 1.8–3.7              |                    7.8 | Billing dependencies absent   |
| release download path          |    503 | 1.9 / 4.1 / 1.8–4.1              |                    9.2 | Release runtime absent        |
| internal scheduler drain       |    503 | 2.1 / 7.2 / 1.8–7.2              |                    6.8 | Runtime dependencies absent   |

The fast 503s show bounded local failure handling, not operational readiness. Server
waterfall, account RSC serialization and cache correctness with a real principal remain
OPEN because the candidate never composes those dependencies.

## Database, jobs, webhooks and fault classification

### Database and capacity

Static configuration is bounded: the shared PostgreSQL client uses pool maxima of 5
runtime, 3 worker and 1 migration connection; prepared statements are disabled for
transaction-pool compatibility; connect timeout is 10 s; non-migration statement,
lock and idle-transaction limits are 15 s, 3 s and 10 s. Schema/index and transaction
tests passed.

No representative PostgreSQL/Neon database or production-scale synthetic dataset was
authorised. Query plans, index selectivity, lock waits, pool queue time, autovacuum,
lease contention and throughput are OPEN. No capacity claim is made from unit fakes or
loopback endpoint latency.

### Production composition failure

The runtime seam is missing independently of credentials:

- `src/features/auth/server/application-provider.ts:15-17` always returns `null` and
  supplies a degraded proxy;
- `src/features/releases/server/release-runtime.ts:45-55` documents future integration
  but always returns `null`;
- billing installers exist in `src/features/billing/server/runtime.ts:20-49` and
  `server-dependencies.ts:9-23`, but repository-wide caller search found only the
  installer helper and tests, never a production composition invocation;
- licensing installers at `src/features/licensing/server/licensing-runtime.ts:12-25`
  and `licensing-http-runtime.ts:12-24` likewise have test-only callers.

The endpoint results above reproduce the consequence without secrets. Readiness checks
only the database (`src/lib/observability/readiness-checks.server.ts:30-41`), so a
reachable database could make readiness green while commerce, licensing and release
delivery remain uninstalled. This is W25-001.

### Paddle webhook deadline

`src/features/billing/application/webhook-ingress.ts:26-45` starts a timer, awaits
signature verification and durable receipt recording without a deadline or signal,
then records budget telemetry after completion. The route at
`src/app/api/webhooks/paddle/route.ts:13-29` adds no deadline.

A deterministic injected receipt repository whose `recordWebhookReceipt()` returns a
never-settling promise left `ingestPaddleWebhook()` pending beyond the five-second
contract. The same is true for a never-settling verifier. Post-hoc
`billing.webhook_ack_budget_exceeded` telemetry cannot enforce the deadline because it
is unreachable while the await is pending. This is W25-002.

The remediation must combine a caller-owned deadline with cooperative cancellation and
a transaction/commit fence. Returning a timeout while an unfenced receipt write later
commits could cause Paddle to retry after the application has already accepted the
event, contradicting the returned failure. A bounded timeout without late-write
fencing is insufficient.

### Keygen ingress amplification and durable backoff

Keygen's 4.5-second overall webhook timer correctly bounds a never-settling persistence
fake and passes its focused test. It does not bound request frequency before expensive
verification. `src/features/licensing/webhooks/keygen-webhook-route.ts:73-123` reads the
body and verifies/parses it; only lines 135-153 consume the rate limit. Invalid
signatures return at line 123. The integrated forged-signature test explicitly asserts
that the rate-limit store was not called. Repeating maximum-size invalid requests from
one network identity therefore repeats the body/crypto path without source-level
throttling; this is W25-012.

The outbound HTTP layer preserves a vendor `Retry-After` value
(`src/features/licensing/server/keygen/http-client.ts:294-297`), but activation,
provisioning and terminal-event handlers collapse every recoverable failure to a queue
reason without carrying a not-before time. A 429 with `Retry-After: 600` can therefore
be queued on the scheduler's ordinary short delay and hammer the constrained provider.
This is W25-013.

### Other outbound deadlines

The Paddle SDK adapter, Resend transport and S3 artifact operations do not receive
caller-owned deadlines or abort signals:

- Paddle SDK calls begin at `src/features/billing/server/paddle-gateway.ts:184`;
- Resend send awaits at `src/features/email/providers/resend-email-gateway.ts:109-132`;
- S3 sends/signing await at `src/features/releases/storage/s3-release-artifact-store.ts:341`,
  `:365`, `:433` and `:481`.

Injected never-settling Paddle fetch and email transport calls remained pending. S3 has
the same static no-signal shape but could not be exercised without credentials. These
paths have retry/idempotency classification in surrounding code, but retry policy does
not bound an individual attempt. They are separately attributed as W25-005, W25-006
and W25-007; the missing production composition prevented stronger end-to-end runtime
evidence.

Keygen's HTTP client still exposes bounded per-request behaviour. Duplicate, shuffled
and out-of-order synthetic event suites, lease/retry/manual-review terminal-state
suites, and range/hash/expiry release tests passed. They prove application logic under
fakes, not durable production operation. Credentialed webhook/job/download and
reconciliation evidence remains OPEN.

### Fault matrix

| Scenario                                    | Evidence                                            | Result                                                          |
| ------------------------------------------- | --------------------------------------------------- | --------------------------------------------------------------- |
| Database absent                             | readiness 503; dependent routes fail closed         | PASS for bounded local classification; production recovery OPEN |
| Production applications absent              | constant-null/uninstalled source plus endpoint 503s | FAIL, W25-001                                                   |
| Paddle verification/receipt never settles   | deterministic injected pending promise              | FAIL, W25-002                                                   |
| Recovery-code reveal resolves after hiding  | integrated deferred-result regression test          | FAIL, W25-011                                                   |
| Invalid Keygen signature flood              | verification precedes limiter; limiter-call test    | FAIL, W25-012                                                   |
| Keygen 429 durable handoff                  | `Retry-After` is dropped from queue input           | FAIL, W25-013                                                   |
| Paddle SDK request never settles            | injected fetch remains pending                      | FAIL, W25-005                                                   |
| Resend transport never settles              | injected transport remains pending                  | FAIL, W25-006                                                   |
| S3 outage/slow request                      | static no-signal trace; no credentialed fault       | OPEN, W25-007                                                   |
| Duplicate/out-of-order vendor events        | focused synthetic suites                            | PASS under fakes; durable replay OPEN                           |
| Retry/dead-letter/manual review             | focused synthetic suites                            | PASS under fakes; worker operation OPEN                         |
| Download range/resume/hash/expiry           | focused release suites                              | PASS under fakes; storage transfer OPEN                         |
| Observer/reduced-motion/lazy import failure | browser fault injection                             | PASS                                                            |
| Navigation cancellation/unmount             | listener-count cycles                               | FAIL, W25-004                                                   |
| Failed account action                       | error/conflict regression test triggers refresh     | FAIL, W25-014                                                   |

No flaky retry is marked green. The only notable run variance is the simulated
workflow LCP range; its raw values remain in the report.

## Deployment, rollback and observability

Alert proposals and runbooks exist, but no approved alert routing, scheduler execution,
restore rehearsal, migration rehearsal, rollback proof or production disable-switch
exercise was available. Capability switches appear in tests but were not shown wired
through a production composition root. These items remain OPEN.

Readiness is too narrow while the server composition is absent. A reviewed lazy server
composition root should instantiate bounded database/vendor/storage/email adapters
without an in-memory production fallback, expose required dependency readiness, and be
validated in a disposable credentialed environment before launch.

## Budget adjudication

| Contract                                   | Result                     | Evidence                                                          |
| ------------------------------------------ | -------------------------- | ----------------------------------------------------------------- |
| Field p75 LCP ≤2.5 s                       | OPEN                       | No CrUX/RUM population; simulated marketing medians 2.458–2.474 s |
| Field p75 INP ≤200 ms                      | OPEN                       | No field data; menu diagnostic `<16 ms` only                      |
| Field p75 CLS ≤0.1                         | OPEN                       | No field data; all synthetic samples 0                            |
| Marketing lab LCP <1.8 s                   | FAIL                       | Frozen simulated medians 2.458–2.474 s                            |
| Account lab LCP <2.2 s                     | FAIL                       | Frozen simulated median 2.313 s                                   |
| Navigation/form lab INP <150 ms            | OPEN                       | Navigation diagnostic good; representative forms unavailable      |
| Lab CLS <0.05                              | PASS                       | 0 in all measured runs                                            |
| Public initial JS ≤153,600 bytes target    | PASS                       | Current Chromium transfer 145,743–151,927 bytes                   |
| Public initial JS 184,320-byte hard review | PASS in current Chromium   | Manifest overcount breaches some routes; see W25-009              |
| Route CSS ≤60 KiB                          | PASS                       | 23,990–28,048 transfer bytes                                      |
| Critical fonts ≤110 KiB                    | OPEN                       | Intended files total 53,220 bytes but are not wired               |
| Mobile hero ≤250 KiB                       | PASS for current candidate | No hero image request                                             |
| GSAP only in lazy Home narrative           | PASS                       | Separate 45,442-byte gzip-9 chunk; route isolation retained       |
| Account private/no-store/minimal RSC       | PARTIAL/OPEN               | Headers pass; real authenticated DTO unavailable                  |
| Paddle durable acknowledgement <5 s        | FAIL                       | No enforced deadline; deterministic pending proof                 |
| Recovery-code one-time delivery            | FAIL                       | Late success is discarded after the server can rotate codes       |
| Keygen pre-verification abuse bound        | FAIL                       | Invalid signatures bypass the application rate limiter            |
| Keygen durable `Retry-After`               | FAIL                       | Queue handoffs discard the provider not-before duration           |
| Durable Postgres outbox/reconciliation     | OPEN                       | Logic tests pass; production store/composition absent             |
| Download range/resume/hash/expiry          | OPEN end-to-end            | Synthetic logic passes; release runtime/storage absent            |

## Findings ordered by severity

### W25-001 — P1 / high: production server composition is absent

- **Location:** auth application provider lines 15–17; release runtime lines 45–55;
  billing and licensing installer seams listed above; readiness lines 30–41.
- **Reproduction:** build/start the exact candidate with fake vendor mode and no
  credentials; call public pricing, Paddle/Keygen webhook, download and job-drain
  endpoints. The principal paths return 503 while release/auth return prelaunch or
  degraded states. Repository-wide installer-call search finds no production caller.
- **Measured impact:** commerce, entitlement, webhook persistence, account authority,
  release download and background work cannot operate. Database-only readiness could
  misreport a partially composed process as ready.
- **Recommended fix:** one reviewed lazy server composition root, using the shared pool
  and bounded production adapters, with no in-memory production fallback. Add required
  readiness probes and disposable credentialed webhook/job/download/reconciliation
  evidence.
- **Confidence:** High. The constant-null/uninstalled source and runtime 503s agree;
  credentials cannot change whether installers are called.

### W25-002 — P1 / high: Paddle's five-second acknowledgement is telemetry, not a deadline

- **Location:** `src/features/billing/application/webhook-ingress.ts:26-45` and
  `src/app/api/webhooks/paddle/route.ts:13-29`.
- **Reproduction:** inject a verifier or `recordWebhookReceipt()` promise that never
  settles; `ingestPaddleWebhook()` remains pending and never reaches the over-budget
  metric or response.
- **Measured impact:** a vendor/database stall can consume request resources without
  bound, miss Paddle's acknowledgement contract and amplify retries. Late unfenced
  persistence could commit after a timeout response and contradict it.
- **Recommended fix:** impose a deadline below five seconds at the ingress owner, pass
  cooperative cancellation through verification/storage, fence the transaction/commit
  against expiration, and test never-settling plus late-settling dependencies.
- **Confidence:** High. Deterministic never-settling proof; W00 independently confirmed
  launch-blocking severity.

### W25-003 — P1 / high: frozen simulated-mobile lab LCP gates fail

- **Location:** initial render path for `/`, `/product`, `/workflow`, `/pricing` and
  `/account`; exact measurements are in the Lighthouse table.
- **Reproduction:** run three cold Lighthouse 13.4.1 navigations per route with the
  frozen simulated-mobile profile on the production build.
- **Measured impact:** marketing medians are 2.458–2.474 s against <1.8 s; account is
  2.313 s against <2.2 s. Applied DevTools runs pass, so the result is profile-sensitive,
  but the inherited frozen gate is not met.
- **Recommended fix:** retain current bundle isolation, profile the LCP element and
  critical render path, remove shared render delay before micro-optimising, and repeat
  both profiles on a production-like preview with server timing.
- **Confidence:** High for the lab-gate failure; Medium for field impact because no
  representative RUM exists.

### W25-011 — P1 / high: recovery-code rotation can complete after the reveal is discarded

- **Location:** `src/components/account/recovery-codes-control.tsx:55-65`, `:87-93`
  and `:125-192`; `src/features/auth/public/recovery-codes.client.ts:35-80`;
  `src/features/auth/server/create-auth-application.ts:1194-1212`.
- **Reproduction:** start replacement, background or unmount while the reveal is
  pending, then resolve the one-time response. The integrated deferred-result test
  passes while asserting that the returned code is absent and Generate is offered
  again. A never-settling fetch has no deadline.
- **Measured impact:** the server transaction consumes the ceremony and regenerates
  codes before response delivery, so old recovery codes can be invalid while the new
  one-time values are silently discarded. The person is left with an outcome-unknown
  recovery state and must rotate again if their authenticated ceremony is still usable.
- **Recommended fix:** give the reveal a bounded caller deadline and explicit
  outcome-unknown terminal state; coordinate a recoverable operation-status or
  delivery-acknowledgement protocol so hide/unmount cannot turn a committed rotation
  back into idle. Never retry the mutation blindly.
- **Confidence:** High for the deterministic client discard and server ordering; Medium
  for provider commit timing under a real network loss.

### W25-012 — P1 / high: invalid Keygen webhooks bypass rate limiting before expensive work

- **Location:** `src/features/licensing/webhooks/keygen-webhook-route.ts:73-123` versus
  `:135-153`.
- **Reproduction:** repeatedly POST maximum-size bodies with an invalid signature from
  one network identity. Each request reads/verifies/parses and returns 400 before
  `consumeRateLimit`; the integrated forged-signature test asserts zero limiter calls.
- **Measured impact:** unauthenticated traffic can repeatedly allocate the bounded
  body and consume signature/JSON CPU without an application request-rate bound,
  starving valid webhook acknowledgement.
- **Recommended fix:** add a cheap network-scoped pre-auth limiter before body/signature
  processing and retain the verified-provider limiter after verification. Test that
  invalid traffic becomes bounded without allowing it to exhaust the provider bucket.
- **Confidence:** High; control flow and the passing regression assertion agree.

### W25-004 — P2 / medium: Home navigation retains five media-query listeners per cycle

- **Location:** `src/components/motion/BootSignalMotionClient.tsx:183-188` and
  `:221-238`.
- **Reproduction:** at 1440-by-1200, navigate Home → product → Home twelve times,
  forcing GC between samples and counting browser event listeners.
- **Measured impact:** listeners rise from 380 after the first cycle to 435 after cycle
  twelve, exactly +5 per cycle; product/workflow control stabilizes. Long sessions can
  accumulate callbacks and memory despite stable DOM/pin counts.
- **Recommended fix:** ensure the GSAP match-media context removes its five native MQL
  listeners on unmount, add a repeated-navigation regression test, and verify zero
  slope with browser instrumentation.
- **Confidence:** High for retention and attribution; heap-cost growth is deliberately
  not quantified.

### W25-005 — P2 / medium: Paddle SDK attempts lack a caller-owned deadline

- **Location:** `src/features/billing/server/paddle-gateway.ts:184` and the subsequent
  Paddle SDK operations.
- **Reproduction:** inject a never-resolving SDK fetch; the gateway call remains
  pending because no caller deadline or abort signal reaches the SDK.
- **Measured impact:** a stalled Paddle read or mutation can occupy request/worker time
  beyond lease and shutdown budgets; ambiguous writes cannot be reconciled until the
  attempt returns.
- **Recommended fix:** define operation-specific deadlines at the application caller,
  propagate abort signals into the Paddle SDK, preserve idempotency and
  `ambiguous_vendor_result` classification, and fence late mutation results.
- **Confidence:** High for source and injected behaviour; end-to-end production impact
  remains unmeasured because the runtime is not composed.

### W25-006 — P2 / medium: Resend attempts lack a caller-owned deadline

- **Location:** `src/features/email/providers/resend-email-gateway.ts:109-132`.
- **Reproduction:** inject a never-resolving email transport; `send()` remains pending
  because neither the outbox caller nor transport owns a deadline/signal.
- **Measured impact:** a stalled provider can hold a worker beyond its lease and delay
  retry/dead-letter progress even though the provider idempotency key is present.
- **Recommended fix:** give the outbox attempt an operation deadline, propagate
  cancellation to Resend, and prevent a late result from completing an expired lease.
- **Confidence:** High for source and deterministic injected behaviour; credentialed
  provider timing remains OPEN.

### W25-007 — P2 / medium: S3 artifact operations lack caller-owned deadlines

- **Location:** `src/features/releases/storage/s3-release-artifact-store.ts:341`,
  `:365`, `:433` and `:481`.
- **Reproduction:** inspect each SDK send/signed-URL await; no operation-level abort
  signal or caller deadline is supplied. Credentialed runtime fault injection was not
  authorised.
- **Measured impact:** a storage stall can retain download/upload workers or requests
  beyond bounded leases and shutdown, preventing timely retry/failure classification.
- **Recommended fix:** set operation-specific caller deadlines, pass abort signals to
  AWS SDK commands/presigning, cancel upload streams, and fence late completion.
- **Confidence:** High for the missing control; Medium for runtime impact because no
  credentialed storage fault was available.

### W25-008 — P2 / medium: webpack bundle analysis is incompatible with the Home page export

- **Location:** `src/app/(marketing)/(home)/page.tsx:35`; analyzer command
  `scripts/foundation/run-bundle-analysis.mjs`.
- **Reproduction:** run `npm run bundle:analyze` on the exact candidate. Webpack writes
  analyzer HTML, then exits 1 during generated route type validation:
  `.next/types/app/(marketing)/(home)/page.ts(14,13): error TS2344`; property
  `HomeRoute` is incompatible with the index signature and `() => Element` is not
  assignable to `never`.
- **Measured impact:** the release bundle-analysis gate cannot complete, hiding route
  regressions even though the normal Turbopack production build passes.
- **Recommended fix:** avoid unsupported named page-module exports or update the
  analyzer path to the supported Next 16/Turbopack analysis flow; require a successful
  analyzer artifact in CI.
- **Confidence:** High; independently reproducible command failure with a passing
  regular Turbopack contrast.

### W25-009 — P2 / medium: bundle policy overcounts legacy bytes and does not enforce budgets

- **Location:** `scripts/foundation/assert-foundation-bundle.mjs:284-292` and
  `:421-436`; legacy polyfill chunk identified above.
- **Reproduction:** compare the script's gzip-9 route union with Chromium 151 cold
  requests. The union includes 39,373 gzip-9 bytes from an unfetched `nomodule` script.
- **Measured impact:** deterministic manifest totals incorrectly imply current-browser
  hard-budget breaches, while the highest actual public transfer is 151,927 bytes. The
  script prints route sizes but does not fail at either threshold, so future real
  regressions also remain unenforced.
- **Recommended fix:** report modern initial, legacy-only and lazy bytes separately;
  enforce 153,600 target/184,320 hard-review policy on the intended browser cohort;
  retain browser transfer smoke evidence.
- **Confidence:** High; byte identity and browser request absence were repeated with
  zero variance.

### W25-013 — P2 / medium: Keygen `Retry-After` is lost at durable queue handoff

- **Location:** preservation at `src/features/licensing/server/keygen/http-client.ts:294-297`;
  loss at `src/features/licensing/application/activation-lifecycle.ts:167-171`,
  `provision-entitlement.ts:196-201` and `process-billing-entitlement.ts:162-167`.
- **Reproduction:** return 429 with `Retry-After: 600` during activation, provisioning
  or a terminal entitlement action. The `KeygenRequestError` carries 600, but the queue
  receives only a generic vendor-unavailable reason.
- **Measured impact:** the durable scheduler cannot honour provider backoff and may
  retry on its shorter default cadence, amplifying rate limiting and delaying recovery.
- **Recommended fix:** carry a bounded `retryNotBefore`/`retryAfterSeconds` into every
  durable queue record, combine it with jitter and preserve the operation idempotency
  key.
- **Confidence:** High; the value is present at the boundary and absent from every
  queue interface/call.

### W25-014 — P2 / medium: ordinary account action failures trigger duplicate route reads

- **Location:** `src/components/account/account-action-form.tsx:87-99`; billing fan-out
  at `src/app/account/billing/page.tsx:29-43`.
- **Reproduction:** return one conflict and one temporarily-unavailable result from an
  account action. The integrated test expects two `router.refresh()` calls; each
  billing refresh reissues profile plus four dependency reads.
- **Measured impact:** failed mutations create immediate duplicate account/vendor I/O
  during the outage that caused the failure, while the stable view could have remained
  available.
- **Recommended fix:** make refresh intent explicit in the action result and refresh
  only success or documented ambiguous/partial outcomes. Retain context and honour
  retry/backoff for ordinary failures.
- **Confidence:** High; source and deterministic test expectation agree.

### W25-010 — P3 / low: intended production fonts are installed but not emitted

- **Location:** installed Fontsource packages versus absence of source imports and
  production WOFF/WOFF2 output.
- **Reproduction:** build and load public routes, inspect network entries and
  `document.fonts`; only local fallbacks appear and font transfer is zero.
- **Measured impact:** the candidate avoids font cost/CLS by not delivering the refined
  typography. The intended 53,220-byte subset budget has not been validated in situ.
- **Recommended fix:** if refined typography is still required, wire only the two
  intended variable subsets, preload only truly critical faces, retain metric-compatible
  fallbacks and repeat CLS/transfer tests.
- **Confidence:** High.

No measured micro-optimisation finding is raised beyond these user/operational impacts.

## Highest-value remediation order

1. Install one bounded production composition root and broaden readiness; then exercise
   billing, licensing, jobs and downloads in a disposable credentialed environment.
2. Make recovery-code rotation deadline-bounded and outcome-recoverable without
   retaining raw codes or blindly replaying the mutation.
3. Enforce Paddle ingress deadlines with cancellation and commit fencing; then bound
   Paddle SDK, Resend and S3 attempts without weakening idempotency.
4. Add cheap pre-verification Keygen throttling and preserve provider not-before times
   in durable queues.
5. Reduce frozen-profile LCP critical-path delay while preserving route isolation.
6. Fix GSAP match-media unmount cleanup and prove listener-count stability; stop
   refreshing account routes after ordinary failures.
7. Repair and enforce the modern/legacy-aware bundle analysis policy.
8. Wire the intended font subsets only if their product requirement remains.

## Commands and reproducibility

The material command set, always against the detached candidate unless noted, was:

```text
git rev-parse HEAD
git rev-parse 'HEAD^{tree}'
npm ci
npm ls --depth=0
npm outdated --json
npm run build
npm run bundle:assert
npm run bundle:analyze
npm run test:lighthouse
npm run security:sca
npm run security:secrets
npm run security:secrets:build
```

Focused Vitest invocations covered billing, licensing, releases, email, observability,
database and Home motion suites. Playwright/Chrome DevTools scripts used fresh contexts
for route transfer, LCP/CLS/long-task samples, no-JavaScript, motion faults, endpoint
latency and navigation lifetime. Synthetic never-settling promises were raced only by
the audit harness observation timer; candidate implementation was not changed.

A final exact-candidate targeted run covered the Keygen forged/stalled webhook and
account secret/action lifetime regressions: 3 files / 51 tests passed. The pass confirms
the implementation's deliberate late-code discard and failed-action refresh branches;
those behavioural assertions are evidence for W25-011, W25-012 and W25-014, not a green
reliability adjudication.

## Unavailable/manual evidence and capacity assumptions

- No production-like authenticated principal, billing history, licence/device set or
  account RSC payload: authenticated rendering/serialization/INP remains OPEN.
- No project CrUX/RUM: field CWV remains OPEN.
- No authorised WebPageTest or hosted preview: geographic/network variance remains
  OPEN.
- No credentialed Neon/Paddle/Keygen/Resend/S3 environment: query plans, pool pressure,
  webhook durability, reconciliation, provider cancellation and download transfer
  remain OPEN.
- No production data or production load test was used. Loopback 20-request bursts do
  not establish capacity.
- No deployment, migration, rollback, restore, scheduler, alert-routing or disable-
  switch rehearsal was authorised.

## Launch blockers and A1 handoff

Launch blockers are W25-001, W25-002, W25-003, W25-011 and W25-012. Medium findings
W25-004 through W25-009 plus W25-013 and W25-014 should be scheduled before release
qualification because they affect long-session stability, outage bounds, retry pressure
and the ability to enforce bundle policy. W25-010 is low.

W28 should consume:

- candidate `6570e80a1aa471feca71cd2551d391c11934be38` and this report at
  `docs/reviews/W25-PERFORMANCE-RELIABILITY.md`;
- exact current-browser transfer and deterministic manifest tables, keeping the lazy
  Home chunk separate;
- both non-interchangeable Lighthouse profiles and all repeated-run variance;
- constant-null/uninstalled composition traces and database-only readiness scope;
- never-settling Paddle ingress proof, plus the separate outbound-adapter deadline
  finding;
- recovery-code late-success discard/server-rotation ordering and Keygen's
  pre-verification limiter gap;
- lost Keygen durable `Retry-After` and failed-account-action refresh amplification;
- navigation listener slope, no-JavaScript/motion fault results and focused test totals;
  and
- every OPEN external/manual evidence item and the absence of a capacity claim.

The report is complete for common A1 assembly. A1 may aggregate it, but release remains
blocked until the five high findings are remediated and independently reverified.
