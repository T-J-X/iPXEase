# IPXEase database migrations

<!-- cspell:words SQLSTATE -->

This directory is the forward-only PostgreSQL 18 migration history generated
with Drizzle Kit 0.31.10 from Drizzle ORM 0.45.2 schema definitions.

## Apply and seed

W01 owns `package.json`. Its integration scripts are frozen as:

- `npm run db:migrate`: run `src/db/commands/migrate.ts` against the direct
  `DATABASE_URL` and this directory.
- `npm run db:seed:synthetic`: run `src/db/commands/seed-synthetic.ts` against a
  disposable database. It refuses to run unless
  `IPXEASE_DATA_CLASSIFICATION=synthetic-only`.

Runtime and workers use Neon's pooled URL. Migrations use its direct URL and a
single connection. Prepared statements remain disabled for transaction-pool
compatibility.

## Migration intent

- `0000_wave1_data_contracts.sql` creates the Better Auth 1.7.2-compatible
  tables and IPXEase application, projection, release, audit, idempotency,
  webhook, and outbox tables.
- `0001_runtime_hardening.sql` validates evidence detail shapes, makes audit
  and release histories append-only, enforces monotonic catalogue revisions,
  and rejects publication without complete artifact evidence and two distinct
  manifest-digest-bound approvals.
- `0002_contract_reliability_hardening.sql` binds activation idempotency keys to
  secret-free durable payloads, adds Keygen retry-token uniqueness, operation-
  keyed email intents, and the entitlement current-major projection.
- `0003_recovery_reveal_and_licensing_retry.sql` adds the secret-free,
  principal/session-bound recovery reveal state machine and prevents queued
  activation work from being reclaimed before its trusted bounded retry time.

The publication transaction must insert its audit event, transition, catalogue
revision, and current-head compare-and-set in one transaction. Use `SERIALIZABLE`
for publication/rollback and retry only SQLSTATE `40001` with a bounded attempt
count. Ordinary projection handlers use `READ COMMITTED`, lock only the named
aggregate row, compare provider `updated_at` plus projection version, and commit
the projection and outbox rows together.

## Rollback and repair

Production rollback is a new forward migration or a catalogue revision that
points to a previously validated predecessor. Do not delete migration journal
rows, catalogue revisions, release transitions, or audit events.

- Before application traffic, a failed empty-database preview migration may be
  discarded by deleting the disposable preview branch.
- After traffic, repair with a reviewed forward migration. Prefer `NOT VALID`
  plus `VALIDATE CONSTRAINT` for large new constraints and concurrent indexes
  where transaction boundaries permit.
- `0002` deliberately stops if any pre-contract licensing operation receipt or
  duplicate Keygen idempotency digest exists. Quarantine those rows, reconcile
  against Keygen using redacted identifiers, and approve a one-off repair
  migration; never invent the missing activation payload or discard a conflict.
- `0003` gives existing operation receipts an immediately available timestamp;
  only later queued transitions may move it forward. Never repair a pending
  recovery reveal to completed: after its locked lease-expiry check it may only
  become failed, because one-time codes and TOTP reveals are not replayable.
- A bad release is recalled and the current pointer advances to the validated
  predecessor in the same audited transaction. Immutable object versions and
  their evidence remain retained.
- Never weaken a constraint to make malformed provider history fit. Quarantine
  the event, reconcile from provider truth, and append the corrective audit.

## Roles, pools, and timeouts

Provision role membership outside this migration after W01 names the Neon
roles. Recommended separation:

- migration role: direct connection, schema owner, one connection, no app use;
- runtime role: pooled connection, DML only, no schema creation, no update or
  delete on append-only tables;
- worker role: pooled connection, claim/update only its webhook, outbox,
  reconciliation, and email queues plus required projection tables;
- read-only diagnostics role: redacted views only, never Better Auth secrets or
  normalized webhook payloads.

Per process, cap runtime at five connections, workers at three, and migrations
at one. Start with `statement_timeout=15s`, `lock_timeout=3s`, and
`idle_in_transaction_session_timeout=10s` for runtime/worker roles. Migration
statements may use a reviewed larger statement timeout but retain a short lock
timeout. Recalculate global connection demand before increasing any pool.

Validate grants in the disposable Neon branch with `information_schema` and
attempted-denial tests. Role/grant and query-plan checks are integration gates,
not Phase A passes, until W01/W06 supplies the named preview baseline.
