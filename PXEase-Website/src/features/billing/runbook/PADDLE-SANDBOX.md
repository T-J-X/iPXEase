# Paddle sandbox runbook

Version freeze: 29 August 2026, Europe/London. Use Paddle Node SDK 3.10.0 and Paddle JS 1.6.5.
Never use prereleases or mix sandbox and live identifiers.

## Fail-closed environment

The server reads:

- `PADDLE_ENVIRONMENT=sandbox` (sandbox is also the default)
- `PADDLE_SANDBOX_API_KEY`
- `PADDLE_SANDBOX_WEBHOOK_SECRET`

Live uses separate `PADDLE_LIVE_API_KEY` and `PADDLE_LIVE_WEBHOOK_SECRET` values and remains
disabled unless both `PADDLE_ENVIRONMENT=live` and `IPXEASE_PADDLE_LIVE_ENABLED=true` are set.
Do not enable that switch during unattended work. Client tokens, API keys, webhook secrets, raw
payloads, portal URLs, invoice URLs, customer IDs, and full transaction objects must not enter
logs, React Server Component payloads, analytics, or browser storage.

W03 projects four environment-specific price IDs into `LaunchCatalogue`:

- Personal, one-time
- Pro, monthly
- Pro, annual
- Business, annual with a `from` qualifier

Sandbox and live IDs are never reused. Run `validatePaddleCatalogue` to read all four prices and
check completeness, uniqueness, active status, base amount/currency, and billing cadence. The
validator never mutates Paddle objects.

## Webhook destination

Configure the sandbox notification destination as:

`https://<preview-host>/api/webhooks/paddle`

Subscribe at minimum to transaction completed/paid/payment-failed/past-due/updated,
subscription created/activated/updated/past-due/resumed/canceled, and adjustment created/updated.
Use the destination's sandbox secret only. The request handler must receive the exact raw body and
`Paddle-Signature` header. A 2xx response means a unique durable receipt exists, not that licensing
has completed. Alert when `billing.webhook_ingress_ms` approaches 5,000 ms.

## Sandbox path matrix

With project-scoped sandbox credentials, execute and retain synthetic-account evidence for:

1. Read-only four-offer catalogue validation.
2. GB and at least one non-GB localized price preview, including tax disclosure and Pro annual
   comparison.
3. Personal checkout and completed transaction; confirm UI remains pending until webhook
   projection and licensing outbox consumption.
4. Pro monthly and annual checkout; confirm customer/subscription ownership derives from the
   authenticated principal.
5. Plan-change preview, one-use preview token, full-item replacement, payment-failure
   `prevent_change`, and resulting webhook convergence.
6. Period-end cancellation preview and action; confirm the exact access-end date and
   `cancel_scheduled` projection.
7. Sandbox full and partial refund plus chargeback/chargeback-warning simulation; confirm
   `refunded`, `manual_review`, and `chargeback_hold` as applicable.
8. Customer portal, billing history, and invoice handoffs; attempt a second account's local
   reference and confirm not-found/denied behaviour.
9. Forged, stale, raw-body-mutated, replayed, duplicate, and shuffled webhook delivery.
10. Ambiguous checkout timeout and missing-webhook candidates; run reconciliation until a second
    run is a no-op. A completed one-time transaction may reach only `paid_provisioning`, never
    direct active access.

Use Paddle's sandbox simulator and sandbox API only. A refund/cancel test must target a clearly
synthetic sandbox customer created for this matrix. If credentials are absent, run the fake suite
and leave every sandbox item pending rather than claiming it passed.

## Operational checks

- Receipt uniqueness key: provider + environment + Paddle event ID.
- Event-ID reuse with a different body digest: durable manual review plus a 2xx acknowledgement to
  prevent retry amplification.
- Projection ordering: per Paddle resource updated/version cursor, then occurrence, then event ID;
  account-level transition guards prevent cross-resource state regression.
- Projection update + monotonic revision + entitlement outbox insertion: one W05 transaction.
- Mutation idempotency is application-durable because the official Paddle methods expose no
  per-request idempotency option: reserve/consume once, record reconciliation before the call, and
  never blindly retry an ambiguous mutation. Checkout `custom_data` carries only the opaque
  server-generated correlation used for webhook and new-customer reconciliation.
- Worker claim: bounded `FOR UPDATE SKIP LOCKED`; exponential retry; manual review after 12 failed
  projection attempts.
- Reconciliation: vendor reads happen before the database convergence transaction; schedule at
  least nightly and include ambiguous operations/webhook gaps.
- Portal/invoice/checkout URLs: HTTPS and the W00 purpose-specific allowlist only. This permits the
  canonical first-party default payment link, Paddle portal hosts, and Paddle's dedicated invoice
  S3 host without accepting arbitrary HTTPS redirects; responses are private/no-store.
- Telemetry attributes: event type, environment, operation, counts, and timings only. Never log
  raw payloads, secrets, customer identifiers, URLs, email, addresses, or payment details.

## Credential-free Phase A evidence

The fake suite uses synthetic `sandbox`-labelled IDs and the official Paddle signature construction
(`HMAC-SHA256(timestamp + ":" + rawBody)`). It covers localized/base money math, annual comparison,
checkout idempotency and concurrent retries, strict browser input, ambiguous outcomes, raw-body
verification, duplicate/replay/shuffle behaviour, multi-account identifier conflict, refund and
chargeback transitions, preview-token binding/expiry, portal/history/invoice scoping, and
reconciliation convergence. It is evidence for feature logic only, not evidence that a sandbox
tenant, notification destination, browser checkout, or W05 database adapter has been integrated.
