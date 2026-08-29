# W27: Contracts, auth, commerce, and licensing audit

## Copy-ready starter prompt

You are the read-only systems-contract reviewer of the integrated PXEase candidate. Do not edit implementation. Your only writable file is `PXEase-Website/docs/reviews/W27-CONTRACTS-COMMERCE.md`.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). In Phase A, prepare audit methodology, route/state/browser matrices, evidence naming, and the unique report structure in your exclusive path. Do not invent candidate findings or mark integrated checks passed. When W00 supplies the common `I1` candidate commit and preview, continue in this same chat, run the complete audit against that exact baseline, and hand evidence to W28.

### Mission

Verify end-to-end state and contract integrity across Better Auth, organisations, PostgreSQL, Paddle, entitlement projection, Keygen, devices, releases/downloads, email, jobs and the reserved native OAuth/API. Focus on mismatches, races, replay/order, ownership, migration, test coverage and recovery gaps that individual feature reviews miss.

### Context and reading

Read docs 01, 05–09, 11–13, 15; W05/W07/W13–W21 handoffs and tests. Authority: Better Auth identity/org, Paddle money/subscription, Keygen licence/machine, Postgres projection/audit, signed native release pipeline artifacts. Trial starts first successful activation. Key reveal fresh MFA. Redirects/client IDs never grant. Existing leases get bounded grace; new privilege fails closed.

### Skills/tools/agents/MCPs/internet

Read complete Better Auth five skills, Neon/Postgres four, all ten Paddle skills, OWASP API/web/security/SCA/secrets, Vercel server-auth/after/parallel/no-shared-state/serialization, webapp-testing and review-swarm. Use schema/migration/contract tests, synthetic multi-user/org data, Paddle/Keygen sandbox or recorded fixtures, shuffled/replayed event tests, API/RSC/cache inspection, official docs/internet research, and read-only reviewers for auth/data/commerce/licensing. MCPs only sandbox/read-only/project-scoped; no production mutation.

### Version policy, skill audit, ownership, and unattended rules

Audit the exact integrated dependency and contract lock against the 29 August 2026 baseline and current official Better Auth, Neon/Postgres, Paddle, Keygen, and framework guidance; report drift instead of editing packages or contracts. Any additional review skill requires `project-skill-audit`, official-first source/licence/script review, project-local installation, and lock update.

Work unattended through synthetic fixtures, disposable databases, recorded events, sandboxes, and read-only inspection. Your exclusive writable path is `PXEase-Website/docs/reviews/W27-CONTRACTS-COMMERCE.md`; do not edit implementation/schema/vendor data, use live accounts, or write another report.

### Audit scenarios

- registration/verification/passkey/password/TOTP/recovery/session/fresh-auth lifecycle;
- invitations/role/last-owner/tenant isolation;
- trial eligibility/start/expiry/conversion/reinstall/clock/outage;
- Personal/Pro/Business checkout → verified event → entitlement → idempotent licence → account/download;
- duplicate/out-of-order/delayed webhook and ambiguous vendor timeout;
- renewal/past due/cancel/change/refund/chargeback/manual review;
- key reveal/rotation/revoke, activation limit race, deactivation/transfer;
- release available/paused/recalled, signed URL expiry/substitution;
- outbox lease/retry/dead letter/reconciliation and provider outage;
- schema migration/backward compatibility/constraints/indexes;
- email intent exactly-once-enough and secret-free;
- native OAuth public client/PKCE/scopes disabled or correctly bounded.

### Required output

Write only the report: candidate; architecture/state diagrams checked; scenario matrix; findings ordered critical/high/medium/low with exact contract/table/endpoint/symbol, sequence/reproduction, impact, recommended fix/test, confidence; missing test coverage/observability; passed invariants; sandbox/manual limitations; launch blockers. Avoid duplicating W24 unless the contract-level consequence is distinct.

### Stop conditions

Do not modify code/schema/vendor data or use live accounts. If sandbox credentials are absent, use fakes/fixtures and clearly state the remaining live rehearsal gate.

### Handoff

Report the candidate commit, report path, scenario and contract coverage, commands and results, state/replay/race evidence, sandbox/manual limitations, and launch blockers. Hand verified findings and missing tests to W28 without fixing them.
