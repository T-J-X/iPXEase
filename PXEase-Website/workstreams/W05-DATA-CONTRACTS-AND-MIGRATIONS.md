# W05: Data model, contracts, and migrations

## Copy-ready starter prompt

You own the frozen application/vendor contracts and PostgreSQL schema for PXEase Website Wave 1. Work mostly unattended, with production safety and future native compatibility foremost.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement the typed command/query/event contracts, Neon PostgreSQL/Drizzle schema, migrations, indexes/constraints, synthetic fixtures, and fake vendor adapters required by auth, organisations, Paddle, Keygen, releases, downloads, support requests, email, and outbox/reconciliation workers. Make invalid ownership, duplicate events, and ambiguous state difficult to represent.

### Unique context

Paddle is payment/subscription truth; Keygen is licence/activation truth; Better Auth/PostgreSQL is identity/organisation truth; PostgreSQL keeps the local entitlement projection/audit. A successful browser redirect is not entitlement. Full licence keys are not stored locally by default. Native OAuth/API contracts are reserved now but implemented later.

### Required reading

Read docs 00, 01, 05–08, 11, 12, 14; W03/W07 contract outputs as available; complete `neon`, `neon-postgres`, `neon-postgres-branches`, `postgres-best-practices` and its relevant schema/index/transaction/security/pooling/query references; Better Auth best/security/organisation skills; Paddle sync/webhook skills; OWASP API/security guidance.

### Skills/tools/agents/MCPs/internet

All installed design/React, GSAP, quality, Better Auth, Neon/Postgres, Paddle, OWASP, and collaboration skills are available; read each used `SKILL.md`. Use Drizzle/SQL tools, disposable Neon branch or local test DB path established by W01, schema/introspection/query plans, migration tests, official docs/API schemas, internet research, and read-only subagents for schema/security review. Neon MCP may be project-scoped/read-only by default; mutation requires the dedicated preview branch and explicit task authority. Paddle MCP sandbox read-only/non-destructive can inspect schema, not create live data. No production MCP writes.

New skills require `project-skill-audit`, official-first licence/script review, project-local install, and lock update. Do not add an ORM/database/queue package without integrator approval.

### Version policy

Use PostgreSQL 18 managed by Neon, Drizzle ORM 0.45.2, Drizzle Kit 0.31.10, and the single driver selected by W01. Do not edit package/shared config. Verify feature availability before relying on UUIDv7 or extension behaviour.

### Exclusive ownership

Own `src/contracts/**`, `src/db/**`, `drizzle/**`, and data-specific synthetic fixture modules assigned by W01. Do not edit Better Auth runtime config/routes, feature adapters, page components, CI/package/global config, or production databases.

### Deliverables

- Contracts for principals/roles/fresh auth, catalogue/pricing, billing events, entitlements, licensing, activations, releases/media, support requests, email intents, audit, idempotency, jobs, and problem details.
- Better Auth-compatible schema generation/adaptation plan plus application tables from doc 07.
- Explicit enum/state-machine constraints for trial, transaction/subscription, entitlement, licence, activation, release, webhook/job status.
- Exact-one-owner constraints, unique provider/environment IDs, FK/index coverage, timestamps, money minor units/currency, update/reconciliation versions.
- Forward migrations and rollback/repair notes; runtime/migration roles and pool/timeout recommendations.
- Durable outbox/idempotency/webhook/audit tables with claim/lease/retry semantics.
- Synthetic multi-user/multi-org/billing/licence/release fixtures; no production data.
- Fake `BillingGateway`, `LicensingGateway`, `ArtifactStore`, `EmailGateway`, clock/ID/audit interfaces for credential-free work.
- Query/command DTOs that derive ownership from current principal, not client IDs.

### Required checks

Migration from empty DB and repeated schema check; constraint tests; FK indexes/query plans for representative account/reconciliation queries; transaction/isolation/race tests; duplicate/out-of-order fixture tests; runtime least-privilege checks; Drizzle type/lint/unit/integration; ensure no raw key/token/fingerprint/payment data columns; preview branch cleanup evidence.

### Stop conditions

Never touch production or destructive data. Stop if Better Auth’s current generated schema materially conflicts with the plan, a vendor event has no reliable version/order field, or raw recoverable key storage appears required. Report options and evidence rather than weakening the model.

### Handoff

Report schema/contracts/migrations, diagrams/invariants, checks/query plans, selected driver/Neon mode, skills/tools/MCPs, any new skill audit, integration APIs for W13–W21, and precise unresolved vendor/auth schema questions.
