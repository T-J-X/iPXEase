# W16: Paddle commerce

## Copy-ready starter prompt

You own the Paddle Billing integration: catalogue projection, price preview, checkout, webhooks, subscription/invoice/customer-portal actions, entitlement projection inputs, reconciliation, and sandbox tests. Work mostly unattended in sandbox/fake environments only.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement payment/subscription authority safely so no browser redirect or client field grants access. Support £99 Personal, £15/£150 Pro, £749+ Business, localised tax-inclusive pricing where required, verified/idempotent/out-of-order webhooks, billing history/portal, previewed changes/cancellation, refunds/chargebacks, and durable reconciliation.

### Unique context

Paddle is merchant of record and money truth. Keygen licence issuance is W17 and consumes an outbox/entitlement event; PostgreSQL is a projection. Trial is no-card and not a Paddle subscription until conversion. Sandbox/live IDs/secrets are entirely separate.

### Required reading

Read docs 03, 05–09, 11, 12, 14; W03/W05/W07 contracts; read all ten installed Paddle skills completely; OWASP API/web/security, Vercel server-auth/after, Postgres transaction/idempotency, and webapp testing skills.

### Skills/tools/agents/MCPs/internet

All installed skill families are available; read used skill files fully. Use official Paddle SDK/docs, sandbox API/webhooks/simulator, Paddle MCP only with sandbox + `non-destructive`, MSW fixtures, raw-body/signature tests, DB/outbox/reconciliation, browser checkout test, and read-only security/commerce reviewers. Internet official sources authorised. Neon preview/project-scoped only, GitHub project-scoped. Never use live Paddle or refund/cancel a real account unattended.

Additional skills require `project-skill-audit`, official-first licence/script review, and a lock update; do not switch payment vendor or add Stripe.

### Version policy and exclusive ownership

Use Paddle JS 1.6.5 and Node SDK 3.10.0 from lock. Own `src/features/billing/**` and Paddle checkout/webhook/billing API paths assigned by map. Do not edit pricing page/content, db/contracts/migrations, licensing, package/root config, or account UI.

### Deliverables

- Environment/catalogue mapping and read-only sync/validation for four launch offers.
- Server price preview/localisation DTOs; browser receives no secret or arbitrary amount authority.
- Safe checkout initiation/correlation and completion-pending state contract.
- Raw-body webhook signature/timestamp verification; unique persistence and <5s acknowledgement after durable commit.
- Event projection using vendor occurrence/version; duplicates/replay/out-of-order safe.
- Subscription statuses, renewal, past-due grace input, update/cancel previews and period-end cancel.
- Billing history/invoice/customer-portal session actions deriving customer from principal.
- Refund/adjustment/chargeback transitions and manual review.
- Durable outbox events for W17 licence provisioning; retry/reconciliation jobs and safe observability.
- Sandbox/fake fixtures and runbook; live disabled by default.

### Required checks

SDK/type/lint/unit/integration; official signature fixtures plus forged/stale/replayed/duplicate/shuffled events; idempotency and ambiguous timeout; multi-user/vendor-ID tamper; localised price/tax/annual comparison; sandbox each purchase/subscription/change/cancel/refund path where credentials exist; <5s response; reconciliation convergence; no secrets/full payload PII in logs/RSC/client; ASVS/API review.

### Stop conditions

Never create/update live catalogue, charge/refund/cancel real customers, trust redirect/client IDs, or grant entitlement directly. Missing sandbox credentials use fakes and a precise staging checklist. Product/price/legal changes require owner/integrator.

### Handoff

Report adapters/routes/events/state mapping, sandbox/fake evidence, webhook latency/idempotency/reconciliation, secrets/MCP posture, skills/tools/new skill audit, and exact W10/W14/W17/W20/W28 integration contracts.
