# W19 integration contract

Phase A is intentionally isolated from missing producer code. Production imports canonical W05 contracts; no W05 source is copied into this subtree.

## Public consumer seam

Consumers import from `@/features/email/public/enqueue-email-intent` or its `@/features/email/public` barrel:

- `enqueueEmailIntent`
- `createEmailIntentEnqueuer`
- `EnqueueEmailIntent`
- `EnqueueEmailIntentResult`
- `EmailIntentOutbox`
- canonical `EmailIntent`, re-exported from `@/contracts/email`

The feature transaction appends an intent through this boundary. A direct Resend call is never a fallback. `@/features/email/__fixtures__/fake-email-outbox` is test-only.

## Canonical assumptions for C1

W05 remains authoritative for the `EmailIntent` discriminated union, outbox jobs/statuses and `EmailGateway`. The exhaustive map currently expects the `kind` discriminant and all 39 frozen keys in `templates/intent-template-map.ts`. C1 type checking must fail if the contract differs; W19 will adapt its mapper rather than retain a second type.

The generic `EmailOutboxState<Job>` adapter deliberately does not define a job row. Its W05 binding must:

- claim and commit a lease before returning a job, atomically advancing W05's stored attempt from its zero-based queued value;
- expose the resulting 1-based current delivery attempt, plus canonical optional expiry, recipient and opaque dedupe values;
- persist sent provider ID, retry schedule, expiry, suppression and permanent failure in short transactions; and
- keep the provider call outside those transactions.

The Phase A `EmailDeliveryTransport` is the rendered-message transport used by the worker. C1 must bind or replace it with W05's canonical `EmailGateway` without changing consumer production imports. The Resend implementation is isolated under `providers` and must remain server-only.

## Producer notes

- W13 emits identity and security intents only after generic public responses and local auth state are secured. Tokens are purpose-bound and consumption remains W13-owned.
- W15 emits organisation invitation, role-change, removal and ownership-transfer intents. W19 omits organisation names and exact role labels from rendered email even when the canonical presentation carries them for other trusted consumers.
- W16 supplies provider-projected, preformatted offer/total/date labels. W19 never calculates price, tax or entitlement from a redirect.
- W17 never supplies a full licence key, fingerprint or device identifier.
- W18 supplies only approved release identity and a separately authorised, short-lived download action.
- W21 supplies an opaque public support reference, never the submitted message or private request context.

## Phase B checks

The named C1 baseline is required before claiming full type, lint, React render, snapshots, client preview or integrated outbox checks. W01's exact shared stack is Node 26.8.1, npm 12.0.2, Next.js 16.3.3, React/React DOM 19.2.8, Tailwind CSS 4.3.3, TypeScript 7.0.2, oxlint 1.80.0, oxlint-tsgolint 7.0.2001, Better Auth/auth 1.7.2 and React Email 6.9.3. Email-specific approved versions are Resend 6.25.0 and React Email render 2.1.0; React Email 6.9.3 supplies the consolidated component surface because components 1.0.12 is deprecated. Vitest is 4.1.11. ESLint, eslint-config-next, typescript-eslint and direct `@typescript-eslint/*` packages are intentionally absent from the authoritative stack.

W01 owns package manifests, lock files and shared scripts. Phase A commit `fdd2744acad4ef48983089aa6a5b0e9b795065c2` supplies `email:dev` as `email dev --dir emails` and `email:export` as `email export --dir emails --outDir .artifacts/emails`; neither script sends or fetches a package. W00's named F1 integration baseline is still required; W19 must not merge W01 directly.
