<!-- cspell:words HMAC -->

# W20 integration requests and C1 disposition

These requests preserve producer ownership. Phase A intentionally imports documented producer paths and does not add package, root-configuration, database, contract, or route-owner substitutes.

## C1 validation disposition

- W20 text scrubbing now consumes W07's canonical `@/lib/security/redact` implementation before applying its narrower telemetry allowlist and payment-data protections.
- Exact C1 provides W05's outbox contracts and database schema, but no `OutboxRepository` implementation, job dispatcher, or atomic scheduler nonce/lease store. The drain route therefore remains fail-closed with a generic `503` until those producers are composed on an integration baseline.
- Exact C1 provides W07's `SecurityAuditSink` contract and W05's audit schema, but no protected append-only sink implementation or composition seam. Production audit persistence and its outage policy remain a pre-launch integration gate; W20 does not substitute a process-local or log-only sink.

## Local client cleanup diagnostics

`reportClientDiagnostic` is a browser-local development and test seam for
allowlisted lifecycle diagnostics. It never reports to Sentry, analytics, a
network endpoint, browser storage, or the production runtime. The sole accepted
record is `boot_signal_cleanup_leak`, carrying only bounded counts for active
animations, client markers, and transient inline styles.

The supported manual workflow uses Chrome DevTools' documented
[`monitorEvents` utility](https://developer.chrome.com/docs/devtools/console/utilities/#monitorevents-function):

1. Start the local development server and open the Home route.
2. Before reproducing the mount/unmount cleanup, open DevTools Console and run
   `monitorEvents(window, "ipxease:client-diagnostic")`.
3. Reproduce the cleanup. Inspect the emitted `CustomEvent.detail`; it contains
   the fixed code and three counts, never a DOM identifier or arbitrary text.
4. Run `unmonitorEvents(window, "ipxease:client-diagnostic")` when finished.

Automated browser tooling must likewise register its listener before triggering
cleanup. A listener added after unmount cannot recover the intentionally
transient event.

## W01: dependency and root configuration

- Add exact runtime dependencies `@sentry/nextjs@10.72.0`, `@vercel/analytics@2.0.1`, and `@vercel/speed-insights@2.0.0` to the shared lock. Keep the owner-mandated Node 26.8.1, npm 12.0.2, Next 16.3.3, React/React DOM 19.2.8, and TypeScript 7.0.2 locks. Lint uses only `oxlint@1.80.0` plus `oxlint-tsgolint@7.0.2001`; do not add ESLint or typescript-eslint packages.
- After the owner chooses a Sentry project, region/data residency, DPA position, and production activation, initialise `createBrowserSentryOptions`, `createServerSentryOptions`, and `createEdgeSentryOptions` in the canonical Sentry/instrumentation files. Until then pass `approved: false` or do not initialise.
- Wrap the shared Next configuration with `createSafeSentryBuildOptions` only after a project-scoped auth token is available as a build secret. Never expose that token to browser code. Uploaded source maps must be deleted from public build output.
- Do not enable tracing, logs, metrics, session replay, automatic Vercel monitors, tunnel routing, request bodies, headers, cookies, query parameters, local variables, or source context.
- Mount `PublicTelemetry` only in the public route layout and only after the owner accepts Vercel’s privacy/residency terms. Sensitive and unknown routes remain excluded by the component’s second-line event filter. There is no session replay integration.

## W02, W05, and W07: canonical seams

- W20 re-exports W05’s `RequestId` brand from `@/contracts/shared`; W05 must retain that canonical export.
- Replace `getReadinessProbes()` with real required database/configuration probes and advisory durable-job probes. A vendor is healthy only after its real, bounded probe succeeds. The public response must remain aggregate and generic.
- Implement `SchedulerLeaseStore` with durable nonce replay storage and an atomic global lease. Implement `DurableJobDrainer` as a thin adapter to W05’s canonical outbox/reconciliation claim APIs; do not duplicate job or transition contracts.
- Supply the scheduler secret through W07’s validated server-only environment boundary. Use at least 32 random bytes, rotate through an owner-approved overlap procedure, and never expose it to client code or logs.
- Scheduler callers sign an empty `POST /api/internal/jobs/drain` body and send `x-ipxease-timestamp`, `x-ipxease-nonce`, and `x-ipxease-signature` (`v1=<HMAC-SHA-256>`). The durable nonce record and drain lease are one atomic W05 operation.
- At W07’s request boundary, generate a W20 request ID. Only pass `trustedUpstreamValue` when a configured authenticated proxy has replaced the public header.

## W13–W19 and W21 route owners

- W13 authentication: call `reportSafeError` with `component: "auth"` and generic reason codes; never pass credentials, session data, email, or callback query values. Use `RouteErrorState` in route-local boundaries.
- W14 account: use `RecoveryState` for degraded, session-expired, entitlement-expired, and action-required states. Cached/grace state must remain explicitly bounded.
- W15 organisations: classify authorization failures without organisation/member names or IDs in telemetry labels; new elevation fails closed.
- W16 commerce: guard new checkout with `readCapabilitySwitch("checkout", env)` and expose provisioning reconciliation state without claiming scheduler completion. Once W16 and runtime `BillingDependencies` are integrated, the durable dispatcher calls `processPaddleEvents` from `@/features/billing/jobs/process-paddle-events` and `reconcilePaddle` from `@/features/billing/jobs/reconcile-paddle`; W20 supplies the protected invocation identity and outer schedule, never an in-memory claim substitute. `validatePaddleCatalogue` from `@/features/billing/jobs/validate-paddle-catalogue` is read-only advisory evidence, not readiness proof for mutation paths.
- W17 licensing: independently guard new licence elevation with the licensing switch. Do not use the process-local circuit breaker as entitlement authority.
- W18 releases/downloads: guard new signed download issuance with the downloads switch and use the recalled state for blocked artifacts.
- W19 email: report only template family and safe outcome enums. Never pass rendered bodies, addresses, links, or provider payloads.
- W21 support: use the W20-generated canonical request ID directly in W05’s support command and report `support_submission_failed` with `routeClass: "support-sensitive"`. Do not mount public analytics on `/support/contact`.

Each route owner retains its own `error.tsx` and `loading.tsx`; import `RouteErrorState`, `LoadingState`, or `RecoveryState` rather than copying them.

## W28 release integration

- Run direct and no-JavaScript 404 checks, boundary retry/focus checks, fault injection, scheduler auth/replay/concurrency checks, the full redaction corpus, sensitive-route network assertions, axe, Lighthouse/CLS, and the alert tabletop against the integrated commit.
- Deploy no production alert, Sentry project, analytics switch, scheduler, feature flag, or credential from this branch. Alert definitions remain provider-neutral proposals until the owner approves routing and thresholds.
