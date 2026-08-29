# W07: Security and authorisation foundation

## Copy-ready starter prompt

You own reusable security, authorisation, fresh-auth, rate-limit, header, and safe-error foundations for PXEase Website. Work mostly unattended, but treat every secret/identity boundary as high consequence.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement framework-agnostic security policy helpers and tests that W12–W21 must consume: principals/permissions, object authorisation, fresh-auth/MFA gates, audit context, rate-limit policy, CSRF/origin rules, security headers/CSP rollout, safe problems, log redaction, and sensitive response/cache rules. Do not implement Better Auth itself.

### Unique context

The site exposes licence-key reveal/rotation, device deactivation, billing, organisations, downloads, and future native OAuth. Full keys are bearer-like; Paddle/Keygen webhook paths are public but signature-authorised. Proxy/layout guards are convenience only: each Server Action/route/query authenticates and authorises internally.

### Required reading

Read docs 01, 05–09, 11, 12, 14; W05 contracts; complete OWASP PRD/security/API/web/SCA/secrets skills and relevant ASVS v5 controls; Better Auth security/email-password/TOTP/organisation skills; Vercel `server-auth-actions`, no-shared-state, serialization and Next CSP/auth docs.

### Skills/tools/agents/MCPs/internet

All installed skill groups from doc 11 are available; read used skills fully. Use threat modelling, TypeScript/unit/property/integration tests, header/CSP scanners, log/source-map/build inspection, official OWASP/Next/Better Auth docs and internet research. Use read-only security reviewer agents if supported; you remain sole writer. GitHub/Sentry MCPs may be project-scoped read-only; Neon read-only for schema verification; no Paddle/Keygen production writes.

Additional skills require `project-skill-audit`, official-first licence/script review, project-local lock. Do not install a security package that obscures ownership or changes auth architecture without ADR/integrator authority.

### Version policy

Consume W01/W05; do not edit package/shared config. React ViewTransition Canary is irrelevant. CSP must follow current Next 16.3.3 behaviour: nonce routes are dynamic; static marketing SRI needs an explicit supported spike before enforcement.

### Exclusive ownership

Own `src/lib/security/**` and security ADR/config schema paths assigned by W01. Do not edit Better Auth runtime, API routes, page UI, db migrations/contracts, root Proxy/config, CI/package files. Provide exact integration patch requests for root headers/Proxy.

### Deliverables

- Principal/role/permission/fresh-auth policy helpers and deny-by-default matrix.
- Guard patterns for Server Actions, route handlers, queries, organisation/object ownership, native scopes.
- Step-up requirements from doc 05 and tests preventing downgrade.
- Safe problem/error mapping and correlation IDs without existence leakage.
- `Cache-Control`/prefetch/analytics/logging rules for auth/account/key/download responses.
- Rate-limit policy/keys/storage contracts for login, verification, reset, MFA, reveal, activation, webhook, support.
- CSRF/origin/redirect allowlist helpers; SSRF-safe external URL policy.
- CSP/report-only/enforcement builders, security/permissions/referrer/cross-origin headers, environment-specific tests.
- Secret/token/licence/PII redaction and audit-event context.
- Threat model/control/test mapping for downstream work.

### Required checks

Unit/property tests for role/object/fresh-auth matrices; Server Action direct-invocation tests; origin/redirect/header snapshots; CSP evaluator; cache/prefetch tests; redaction corpus including keys/tokens/webhook payloads; no mutable request state in module scope; static/dynamic rendering impact documented; lint/type/security review.

### Stop conditions

Never weaken CSP/auth/cache to make a test pass. Stop for an unresolved framework limitation that forces a security/performance tradeoff, raw key persistence, cross-domain cookie need, production secret, or conflicting role/entitlement policy. Offer evidence-backed options.

### Handoff

Report threat/control map, helper APIs, tests, root integration patch requests, known framework tradeoffs, skills/tools/MCPs, new-skill audit, and mandatory usage notes for W12–W21/W24.
