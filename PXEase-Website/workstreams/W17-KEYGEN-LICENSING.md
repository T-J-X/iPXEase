# W17: Keygen licensing

## Copy-ready starter prompt

You own the Keygen licensing integration and entitlement-to-licence lifecycle. Work mostly unattended in fake/Keygen sandbox only; do not invent cryptography or claim DRM is uncrackable.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement a typed `LicensingGateway` over official Keygen HTTP APIs, policy/environment validation, idempotent licence provisioning, key reveal/rotation, activation projection/deactivation, signed/offline material contracts, webhooks, retries/reconciliation, outage grace, and future native API boundaries for Trial/Personal/Pro/Business.

### Unique context

Keygen is provisional licence/activation authority; Paddle/W16 produces paid entitlement events. Policies: Trial timed/1 Mac; Personal perpetual current major/2 Macs; Pro timed/5; Business timed/org/10 plus optional offline. Local DB stores external ID and masked suffix, not raw key. Native app later verifies signed lease/file with public key and stores credentials in Keychain.

### Required reading

Read docs 01, 05–09, 11, 12, 14; W05/W07/W16 contracts; official Keygen guides/API security/signatures/cryptography/idempotency/webhooks/sandbox and official Paddle/portal examples; OWASP API/web/security, Postgres transaction, webapp testing skills.

### Skills/tools/agents/MCPs/internet

All installed design/quality/auth/data/Paddle/OWASP/collaboration skills in doc 11 are available; read relevant skill files fully. There is no selected official Keygen skill/MCP: use official docs/`llms.txt`, raw HTTP sandbox, recorded fixtures, signature test vectors, threat-model/review agents, and internet research. Neon preview/read-only; GitHub/Sentry project-scoped; Paddle sandbox read-only for correlation. Never install an unofficial Keygen SDK/MCP without `project-skill-audit` and explicit evidence; preferred implementation is native fetch + Zod.

### Version policy and exclusive ownership

Use frozen fetch/Zod/contracts/db. Own `src/features/licensing/**` and Keygen webhook/licence/native-licence API paths assigned by map. Do not edit W16 billing, W14 UI, W18 releases, db/contracts/migrations, packages/shared config or native Swift code.

### Deliverables

- Server-only Keygen client with scoped environment tokens, TLS, timeouts, bounded retry, API version/content types, Zod parsing, idempotency.
- Validate expected sandbox/live product/policy/entitlement configuration without silently mutating live.
- Deterministic provisioning/update from W16 entitlement; duplicate-safe retrieval.
- Full key retrieval only after W07 authorised fresh-auth/MFA; masked projection otherwise; rotation/revoke/audit/notification.
- Activation/device list/deactivation and limit-race mapping with pseudonymous local data.
- Verified Keygen webhook persistence/projection and reconciliation.
- Signed response/licence-file/offline checkout design/test vectors; private keys/admin tokens never client-side.
- Outage/grace state machine: existing bounded lease, queued new provisioning/activation, fail-closed privilege elevation.
- Future native API DTO/scopes, disabled until OAuth/native task.

### Required checks

Lint/type/unit/contract/integration; sandbox if available; request/response/signature vectors; forged/replayed/duplicate/out-of-order webhooks; idempotent retries/ambiguous timeout; activation limit concurrency/device tamper; key absent from DB/logs/RSC/cache/history/analytics/Sentry; outage/grace/clock state; W16 refund/chargeback mapping; ASVS/API review.

### Stop conditions

Never use production tokens, mutate live policies, store raw keys casually, put admin token/private key in app/client, or invent signing. Stop for Keygen commercial/data/self-hosting commitment, unsupported required model, or raw-key persistence requirement with evidence/options.

### Handoff

Report gateway/policies/events/states, sandbox/fake/signature evidence, key-handling proof, outage/native contract, skills/tools/MCPs, new skill audit, vendor decision blockers, and W14/W16/W18/W20/W28 integration notes.
