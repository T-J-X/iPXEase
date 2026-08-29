# Data, API, and event contracts

## Database platform

Use Neon-managed PostgreSQL 18 (current patch managed by Neon) and Drizzle ORM.

- Runtime uses a pooled connection string.
- Migrations and administrative checks use a direct connection string.
- Each pull request receives an ephemeral Neon branch with schema/migrations and synthetic fixtures, never a copy of production personal data by default.
- Production migrations are forward-only, reviewed, separately authorised, observable, and have a rollback/repair plan.
- All timestamps use `timestamptz`; money is stored in vendor minor units/currency, never floating point.
- Prefer UUIDv7 where PostgreSQL/runtime support is accepted; external vendor IDs retain their exact strings.

## Schema groups

### Identity

Better Auth-owned tables for users, accounts, sessions, verification, passkeys, TOTP/recovery, OAuth grants/clients, organisations, members, roles, and invitations. Generate/adapt schema through the official integration; do not hand-edit framework tables without documented need.

### Customer and catalogue projection

- `customer_profiles`
- `billing_customers`
- `catalog_products`
- `catalog_prices`
- `transactions`
- `subscriptions`
- `subscription_items`
- `entitlements`
- `consent_records`
- `support_requests`

### Licensing and devices

- `licenses`
- `license_entitlements`
- `license_activations`
- `device_labels`
- `license_reconciliation_runs`

### Releases/content

- `releases`
- `release_artifacts`
- `release_eligibility`
- `claim_evidence` only if the typed build-time ledger later needs runtime approval; otherwise keep claims in source.

### Reliability/security

- `webhook_events`
- `outbox_jobs`
- `idempotency_keys`
- `audit_events`
- `rate_limit_buckets`
- `security_notifications`

## Core invariants

- A user email is normalised according to the auth framework but original display semantics are preserved where appropriate.
- External IDs are unique together with environment/provider.
- A licence has exactly one owner type: user or organisation.
- Personal plan membership cannot silently grant business organisation rights.
- Entitlement rows refer to a known catalogue version and source event.
- Every foreign key used in joins/deletes has an appropriate index.
- Unique constraints enforce one projection per vendor object/event, not application code alone.
- Deletions use explicit policy: restrict, soft-delete/status, or cascade only when the ownership lifecycle proves it safe.
- Audit events are append-only through application roles.
- Support requests store only the fields needed to route and answer the request, carry retention/deletion state, and never become an account-existence oracle.

## Example licence record

```text
id                        uuid primary key
owner_user_id             uuid null
owner_organisation_id     uuid null
environment               enum/tested text
keygen_license_id         text not null
keygen_policy_id          text not null
catalog_product_id        uuid not null
entitlement_id            uuid not null
status                    constrained text
masked_prefix             text null
masked_suffix             text null
activation_limit          integer not null check >= 0
issued_at                 timestamptz
expires_at                timestamptz null
updates_through           timestamptz null
vendor_version_at         timestamptz
last_reconciled_at        timestamptz
created_at / updated_at   timestamptz
```

A check constraint enforces exactly one owner. Raw licence keys are absent.

## Application boundaries

### Commands

- `StartTrial`
- `CreateCheckout`
- `ProjectPaddleEvent`
- `ProvisionLicence`
- `RevealLicenceKey`
- `DeactivateDevice`
- `ChangeSubscription`
- `CancelSubscription`
- `InviteOrganisationMember`
- `PublishRelease`
- `SubmitSupportRequest`

Commands validate input, authenticate, authorise, check state/fresh-auth policy, execute within a transaction where local atomicity matters, append audit/outbox records, and return a minimal result DTO.

### Queries

- `GetPublicPricing`
- `GetReleaseManifest`
- `GetAccountOverview`
- `GetLicenceSummary`
- `GetDevices`
- `GetBillingSummary`
- `GetOrganisationMembers`

Queries accept a current principal/context rather than arbitrary owner IDs. They return purpose-built immutable DTOs.

## Public route/API inventory

| Method/path                              | Authentication                 | Purpose                                                  |
| ---------------------------------------- | ------------------------------ | -------------------------------------------------------- |
| `GET /api/public/pricing`                | none                           | reviewed/localised active price projection; cacheable    |
| `GET /api/public/releases/current`       | none                           | current approved release manifest                        |
| `POST /api/support/contact`              | optional authenticated context | validated, rate-limited support request and email intent |
| `POST /api/webhooks/paddle`              | Paddle signature               | persist billing event                                    |
| `POST /api/webhooks/keygen`              | Keygen signature               | persist licensing event                                  |
| `POST /api/internal/jobs/drain`          | signed scheduler/service auth  | claim and process outbox jobs                            |
| `GET /api/native/v1/me`                  | OAuth scope `account:read`     | minimal native identity/entitlement context              |
| `GET /api/native/v1/licence`             | OAuth scope `licence:read`     | authorised masked/current licence state                  |
| `POST /api/native/v1/activations`        | OAuth scope `licence:activate` | begin/record activation through licensing adapter        |
| `DELETE /api/native/v1/activations/[id]` | OAuth scope `device:manage`    | deactivate owned/authorised machine                      |

Native endpoints are deferred but reserved/versioned now. Browser account mutations may use Server Actions; they obey the same public-endpoint security contract.

## Error contract

Internal errors use stable reason codes, correlation IDs, and safe messages:

```ts
interface ProblemDetails {
  type: string;
  title: string;
  status: number;
  code: string;
  detail?: string;
  instance?: string;
  requestId: string;
}
```

- Do not expose stack traces, SQL, vendor payloads, tokens, existence-sensitive reasons, or internal object IDs.
- Validation errors identify safe fields; authentication errors remain generic when needed.
- The server marks retryable errors explicitly and may expose a safe retry action to the UI.
- Native API versioning and error codes are contract-tested before app integration.

## Idempotency

Every externally retried command has an idempotency key scoped to actor/action/resource/environment. Store request hash, status, result reference, and expiry. Reusing a key with a different request is rejected.

Webhook uniqueness uses provider + environment + event ID. Provisioning uses the source purchase/subscription item as a deterministic key. Scheduled workers claim rows with `FOR UPDATE SKIP LOCKED`, bounded batches, lease/heartbeat, exponential backoff with jitter, and a manual-review state.

## Event ordering

Paddle and Keygen events can arrive late or out of order:

- Persist reception and occurrence timestamps separately.
- Apply an event only if its authoritative version/occurrence is newer for fields it owns, unless it represents a terminal correction.
- Never order by local arrival time alone.
- Reconciliation can supersede event projections with a recorded reason/source snapshot.
- Tests shuffle, duplicate, replay, and delay fixture events.

## Transactions and outbox

Local state transition and its outbox/audit intent commit in one PostgreSQL transaction. Vendor API calls do not run inside a long database transaction.

Typical flow:

1. transaction validates/project state and inserts `outbox_jobs`;
2. worker claims job;
3. worker calls vendor with idempotency key and timeout;
4. transaction records result and next local state;
5. retry or reconciliation handles ambiguous timeout.

## Database security

- Separate migration/admin and runtime credentials.
- Runtime role has only required schema/table operations; no role creation, extension administration, or database ownership.
- Preview/staging/production projects and credentials are separate.
- TLS verification is required.
- Statement/lock timeouts and bounded pool sizes prevent runaway serverless connection storms.
- Row-level security is not the sole application authorisation layer. Evaluate it as defence in depth only after policies and operational roles are testable.
- Backups/PITR, restoration drills, and deletion/retention procedures are documented before production data.

## Test fixtures

Synthetic fixtures cover:

- two unrelated personal users;
- two organisations with every role;
- active, trial, expired, past-due, cancelled, refunded, chargeback, provisioning, and manual-review entitlements;
- activation at/under/over limits;
- delayed and duplicated vendor events;
- available, paused, and recalled releases;
- anonymous and authenticated support requests, duplicate/rate-limited/provider-degraded states, and retention expiry;
- long names, international email domains, DST boundaries, leap dates, and 30% copy expansion.

Fixtures contain no real customer or production vendor identifiers.
