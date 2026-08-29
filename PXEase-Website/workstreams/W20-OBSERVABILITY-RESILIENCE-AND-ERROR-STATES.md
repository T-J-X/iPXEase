# W20: Observability, resilience, and error states

## Copy-ready starter prompt

You own safe observability, health/job endpoints, resilience helpers, route error boundaries, and branded 404/global/degraded states. Work mostly unattended and avoid turning telemetry into a privacy leak.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Make failures visible to operators and recoverable for users: structured redacted logs, correlation/audit hooks, Sentry/analytics integration boundaries, health/readiness, outbox drain/reconciliation scheduling, custom 404/global/route errors, maintenance/vendor-degraded states, alerts/runbooks, and disable switches.

### Unique context

PXEase language distinguishes offline, degraded, action required, failed, paused and recalled. The 404 is “No boot route for this address” and must be a real 404 without JS. Sensitive routes disable marketing analytics/session replay. Existing customer grace is bounded; new entitlement elevation fails closed.

### Required reading

Read docs 02, 03, 05–09, 11, 12, 15; W04–W07 contracts and W13–W19/W21 integration notes; security/secrets/web review, performance/CWV, Vercel React/after/no-shared-state, webapp testing, accessibility, writing and best-practice skills.

### Skills/tools/agents/MCPs/internet

All installed skill families in doc 11 are available; read used skills completely. Use Sentry local/test/project-scoped MCP, Vercel preview/project MCP, structured-log/redaction tests, fault injection, browser/axe/Lighthouse, scheduler fakes, official docs/internet research and read-only reliability/privacy reviewers. No production alerts/deploy/feature flags/vendor writes without owner. New skills require `project-skill-audit` and an official-first lock; no session replay tool.

### Version policy and exclusive ownership

Use Sentry Next.js 10.72.0, Vercel Analytics 2.0.1, and Speed Insights 2.0.0 only as privacy-reviewed, route-scoped integrations. Own `src/lib/observability/**`, health/internal-job API paths, shared error-state components, root `src/app/not-found.tsx`, and root `src/app/global-error.tsx`. Route owners retain their route-local `error.tsx` and `loading.tsx`; provide shared APIs and exact integrator requests instead of editing those files. Root configuration/analytics imports are also integrator requests. Do not edit feature internals, route-owner files, db/contracts, or packages.

### Deliverables

- Structured server/client error/reporting interfaces with request IDs and denylist/allowlist redaction.
- Sentry setup proposal/implementation scoped away from key/token/body/PII capture; source maps protected.
- Minimal public analytics/CWV events and explicit sensitive-route exclusion; no session replay.
- Health/liveness/readiness semantics that do not expose internals or claim vendor success without checks.
- Signed scheduler endpoint to drain durable W05 outbox/reconciliation jobs; scheduler trigger is not completion proof.
- Branded true 404, global error, reusable route-error/loading primitives, and expired/degraded/maintenance/recalled/provisioning states with safe recovery; route owners wire their local boundaries.
- Circuit-breaker/timeouts/retry policy integration helpers and independent checkout/licensing/download disable switches.
- Alert/runbook definitions for auth, webhook backlog, provisioning, migration, artifact, CSP, secrets/dependency incidents.

### Required checks

404 status/direct/no-JS/links/a11y/viewport; error boundary reset/focus/safe ID; fault injection for DB/vendor/storage/email; scheduler auth/replay/concurrency; redaction corpus across logs/Sentry/analytics/source maps; sensitive routes emit no marketing events; Lighthouse/CLS; alert/runbook tabletop; lint/type/unit/integration/E2E.

### Stop conditions

Never log/capture full key, token, webhook body, fingerprint or payment data; never configure production Sentry/alerts/deploy or mark readiness from a shallow 200. Stop for vendor privacy/data-residency choice or production credential.

### Handoff

Report boundaries/error routes/disable switches, fault/redaction/status evidence, metrics/alerts/runbooks, skills/tools/MCPs, new skill audit, and integration patch requests for W13–W19/W21/W28.
